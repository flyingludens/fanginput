// fanginput_filter.cc —— 排序插件骨架实现
//
// 只写「接入」与「流程」，不重复实现算法：打分、衰减、封顶、门控的语义以
// proto/engine.py 为准（那边有 14 条断言），这里是把同一套逻辑翻成 C++。
//
// 待办（首次编译前必须补齐）：
//   1. FangInputStore 的落盘（append-only log + 快照），见 docs/04-原型设计.md §3；
//   2. 配置读取（fanginput/* 命名空间）；
//   3. 与前端约定 client/app_id 属性名。

#include <rime/engine.h>
#include <rime/context.h>
#include <rime/gear/translator_commons.h>

#include "fanginput_filter.h"
#include "fanginput_store.h"

namespace rime {

namespace {
constexpr double kPrevOrderTtl = 12 * 3600.0;  // 展示顺序记忆的有效期
}

// ---------------------------------------------------------------- RankedTranslation

bool RankedTranslation::Next() {
  if (cursor_ + 1 < ranked_.size()) {
    ++cursor_;
    return true;
  }
  cursor_ = ranked_.size();
  exhausted_ = true;
  return false;
}

an<Candidate> RankedTranslation::Peek() {
  if (cursor_ >= ranked_.size()) {
    exhausted_ = true;
    return nullptr;
  }
  return ranked_[cursor_];
}

// ---------------------------------------------------------------- FangInputFilter

FangInputFilter::FangInputFilter(const Ticket& ticket) : Filter(ticket) {
  LoadConfig();
  store_ = std::make_shared<FangInputStore>();

  // 学习事件来自 Context 的通知器，而不是自己攒按键流：
  //   engine.cc:142 把 commit_notifier 接到 OnCommit/OnSelect 上，
  //   插件同样订阅即可拿到「上屏了什么」，delete_notifier 用来识别误选回删。
  if (engine_ && engine_->context()) {
    Context* ctx = engine_->context();
    ctx->commit_notifier().connect([this](Context* c) { OnCommit(c); });
    ctx->delete_notifier().connect([this](Context* c) { OnDelete(c); });
    wired_ = true;
  }
}

void FangInputFilter::LoadConfig() {
  // 默认值来自 docs/04-原型设计.md §2 的参数表；用户侧的「学习强度」三档
  // 就是这三组预设：保守 / 标准 / 激进。
  switch_margin_ = 0.40;
  // alpha_ = 3.0; w_fast_ = 0.45; tau_days_ = 21; ...
}

std::string FangInputFilter::CurrentScope() const {
  if (!engine_ || !engine_->context()) {
    return "default";
  }
  // 前端在会话开始时 RimeSetProperty(session, "client/app_id", "com.foo.bar")
  std::string app = engine_->context()->get_property("client/app_id");
  return app.empty() ? "default" : app;
}

an<Translation> FangInputFilter::Apply(an<Translation> translation,
                                       CandidateList* candidates) {
  if (!translation || !store_) {
    return translation;
  }

  // 1) 只物化前 K 个：候选列表通常是惰性生成的，贪心取到 K 就停，
  //    代价与「候选总数」脱钩（对比：librime#1214 的全量解码 54ms）。
  constexpr int kMaterialize = 32;
  std::vector<an<Candidate>> pool;
  while (!translation->exhausted() && pool.size() < kMaterialize) {
    auto cand = translation->Peek();
    if (!cand) break;
    pool.push_back(cand);
    translation->Next();
  }

  // 2) code 与上下文：code 取当前段的输入（多段输入时整行 input 会把别的段的
  //    音节混进来）；prev 取 commit_history 的最近一条非 thru 记录
  Context* ctx = engine_ ? engine_->context() : nullptr;
  std::string code;
  if (ctx) {
    code = !ctx->composition().empty() ? ctx->composition().back().input : ctx->input();
  }
  std::string prev;
  if (ctx) {
    const auto& history = ctx->commit_history();
    for (auto it = history.rbegin(); it != history.rend(); ++it) {
      if (it->type == "thru") continue;
      prev = it->text;
      break;
    }
  }

  // 3) 打分：p0 与门控都要候选集内信息，所以整批算，不逐条算
  const std::string scope = CurrentScope();
  std::vector<std::string> texts;
  std::vector<double> static_logp;
  texts.reserve(pool.size());
  static_logp.reserve(pool.size());
  for (const auto& cand : pool) {
    texts.push_back(cand->text());
    // librime 的 Candidate 不直接暴露词库权重：拼音候选是 Phrase，取 entry().weight()。
    // 简繁转换（simplifier）会把候选包成 ShadowCandidate，真正的权重在 wrapped 里，
    // 不剥一层的话权重全是 0、p0 退化为均匀分布；uniquifier 混进的 SimpleCandidate
    // 拿不到权重，也只能按 0 处理——首次落地时要真机验证这条路径的候选构成。
    an<Candidate> inner = cand;
    if (auto shadow = As<ShadowCandidate>(cand)) {
      inner = shadow->wrapped();
    }
    double w = 0.0;
    if (auto phrase = As<Phrase>(inner)) {
      w = phrase->weight();
    }
    static_logp.push_back(w);
  }
  const double now = static_cast<double>(time(nullptr));
  const std::vector<double> scores =
      store_->ScoreAll(scope, code, texts, static_logp, prev, now);

  // 4) 稳定排序 + 换位阈值：在位者先站住，挑战者要多出 margin 才顶得上去。
  //    margin 的语义与 proto/engine.py 的 _apply_margin 一致。
  // 记忆表只增不减会一直吃内存：先清掉过 TTL 的条目。
  for (auto it = prev_order_.begin(); it != prev_order_.end();) {
    if (now - it->second.first > kPrevOrderTtl) {
      it = prev_order_.erase(it);
    } else {
      ++it;
    }
  }
  std::vector<size_t> order(pool.size());
  for (size_t i = 0; i < order.size(); ++i) order[i] = i;
  const std::string key = scope + "\t" + code;
  const std::vector<size_t>* remembered = nullptr;
  auto hit = prev_order_.find(key);
  if (hit != prev_order_.end() && now - hit->second.first <= kPrevOrderTtl) {
    remembered = &hit->second.second;
  }
  std::stable_sort(order.begin(), order.end(), [&](size_t a, size_t b) {
    return scores[a] > scores[b];
  });
  if (remembered && !remembered->empty()) {
    for (size_t i = 0; i < order.size(); ++i) {
      for (size_t j = i + 1; j < order.size(); ++j) {
        if (scores[order[j]] > scores[order[i]] + switch_margin_) {
          std::swap(order[i], order[j]);
          break;
        }
      }
    }
  }

  std::vector<an<Candidate>> ranked;
  ranked.reserve(pool.size());
  for (size_t idx : order) ranked.push_back(pool[idx]);
  prev_order_[key] = {now, order};

  return New<RankedTranslation>(translation, std::move(ranked));
}

void FangInputFilter::OnCommit(Context* ctx) {
  if (!ctx || !store_) return;
  const std::string text = ctx->GetCommitText();
  if (text.empty()) return;

  const std::string scope = CurrentScope();
  // code 取提交时刻的输入串：commit_notifier 在输入被清空之前触发（engine.cc 的
  // commit 路径）。整句一次上屏时这是整句的串，学习粒度是骨架级近似——落地时按
  // segment 拆词，这是与 proto/engine.py 的「按 code 学习」对齐的最后一公里。
  const std::string code = ctx->input();
  store_->ObserveCommit(scope, code, text, last_text_);

  last_code_ = code;
  last_text_ = text;
  last_commit_at_ = static_cast<double>(time(nullptr));
}

void FangInputFilter::OnDelete(Context* ctx) {
  if (!store_ || last_text_.empty()) return;
  // 注意：这条启发式默认关闭（use_reversal=false）。实测在带换位阈值的配置下是负收益，
  // 见 docs/04-原型设计.md §2.6。要启用必须换成更强条件——「同一 code 在窗口内被重新
  // 输入且换了候选」，而不是只要回删就算误选。
  if (!use_reversal_) return;
  const double now = static_cast<double>(time(nullptr));
  if (now - last_commit_at_ <= 6.0) {
    store_->ObserveReversal(CurrentScope(), last_code_, last_text_);
    last_text_.clear();
  }
}

}  // namespace rime
