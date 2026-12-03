// fanginput_store.cc —— 打分与学习状态的实现
//
// 与 proto/engine.py 一一对应；Python 那边的 14 条断言是这个文件的行为规格。
// 这个文件只依赖标准库，可以单独编译（见文件末尾注释的验证命令）。

#include "fanginput_store.h"

#include <algorithm>
#include <cmath>

namespace rime {
namespace {

constexpr double kEps = 1e-12;

inline double Clip(double x, double lo, double hi) {
  return x < lo ? lo : (x > hi ? hi : x);
}

inline std::string Key(const std::string& a, const std::string& b) { return a + '\t' + b; }
inline std::string Key(const std::string& a, const std::string& b, const std::string& c) {
  return a + '\t' + b + '\t' + c;
}

}  // namespace

// ---------------------------------------------------------------- Track

void FangInputStore::Track::Add(const std::string& scope, const std::string& code,
                                const std::string& text, double now) {
  const std::string key = Key(scope, code, text);
  auto it = counts.find(key);
  if (it == counts.end()) {
    counts.emplace(key, Decayed{1.0, now});
    // 新候选的首个证据同样计入总量，否则封顶会被顶穿：operator[] 对新键给出
    // 零值计数，Add 后正好等于 emplace(1.0, now)，对旧键则是「衰减 + 补加」。
    auto& sum = sums[Key(scope, code)];
    sum.Add(now, cfg.tau);
    return;
  }
  it->second.Add(now, cfg.tau);

  const std::string sum_key = Key(scope, code);
  auto& sum = sums[sum_key];
  const double total = sum.Add(now, cfg.tau);
  if (cfg.cap > 0 && total > cfg.cap) {
    // 封顶在写入侧做：把这个 (作用域, code) 的桶内所有条目按比例压回去。
    // 桶内条目数 = 该 code 的候选数，通常 < 10，代价可忽略。
    const double factor = cfg.cap / total;
    const std::string prefix = Key(scope, code) + '\t';
    for (auto& kv : counts) {
      if (kv.first.compare(0, prefix.size(), prefix) == 0) {
        kv.second.Scale(factor, now, cfg.tau);
      }
    }
    sum.acc = cfg.cap;
    sum.t = now;
  }
}

void FangInputStore::Track::CountsFor(const std::string& scope, const std::string& code,
                                      const std::vector<std::string>& texts, double now,
                                      std::vector<double>* out, double* total) const {
  out->assign(texts.size(), 0.0);
  *total = 0.0;
  for (size_t i = 0; i < texts.size(); ++i) {
    auto it = counts.find(Key(scope, code, texts[i]));
    if (it == counts.end()) continue;
    const double v = it->second.Read(now, cfg.tau);
    (*out)[i] = v;
    *total += v;
  }
}

// ---------------------------------------------------------------- ScoreAll

std::vector<double> FangInputStore::ScoreAll(const std::string& scope,
                                             const std::string& code,
                                             const std::vector<std::string>& texts,
                                             const std::vector<double>& static_logp,
                                             const std::string& prev_text,
                                             double now) const {
  const size_t n = texts.size();
  std::vector<double> score(n, 0.0);
  if (n == 0) return score;

  // p0：候选集内 softmax，避免跨 code 的概率尺度差异
  const double max_lp = *std::max_element(static_logp.begin(), static_logp.end());
  std::vector<double> p0(n, 0.0);
  double z = 0.0;
  for (size_t i = 0; i < n; ++i) {
    p0[i] = std::exp(static_logp[i] - max_lp);
    z += p0[i];
  }
  for (double& v : p0) v /= z;

  // 两层个性化
  std::vector<double> n_slow, n_fast;
  double total_slow = 0.0, total_fast = 0.0;
  slow_.CountsFor(scope, code, texts, now, &n_slow, &total_slow);
  fast_.CountsFor(scope, code, texts, now, &n_fast, &total_fast);

  std::vector<double> pre(n, 0.0);
  for (size_t i = 0; i < n; ++i) {
    const double ln_p0 = std::log(std::max(p0[i], kEps));
    double gain = 0.0;
    for (int k = 0; k < 2; ++k) {
      const Track& tr = k == 0 ? slow_ : fast_;
      const double cnt = k == 0 ? n_slow[i] : n_fast[i];
      const double tot = k == 0 ? total_slow : total_fast;
      const double p_user = (cnt + tr.cfg.alpha * p0[i]) / (tot + tr.cfg.alpha);
      const double g = std::log(std::max(p_user, kEps)) - ln_p0;
      gain += tr.cfg.weight * Clip(g, -p_.max_drop, p_.max_gain);
    }
    pre[i] = static_logp[i] + gain;
    score[i] = pre[i];
  }

  // 上下文：只在「单字证据分不出高下」时说话（gate）
  double lam = 0.0;
  if (!prev_text.empty()) {
    std::vector<double> n_ctx;
    double total_ctx = 0.0;
    n_ctx.assign(n, 0.0);
    for (size_t i = 0; i < n; ++i) {
      auto it = bigram_.find(Key(scope, prev_text, texts[i]));
      if (it == bigram_.end()) continue;
      n_ctx[i] = it->second.Read(now, p_.tau_bigram);
      total_ctx += n_ctx[i];
    }
    // 分母只在候选集内求和：用全库总量会把「上词之后更可能轮到别的 code」的
    // 常识混进来，反而稀释信号（这个 bug 是 proto/context_case.py 抓出来的）。
    if (total_ctx > 0) {
      lam = total_ctx / (total_ctx + p_.beta);
      std::vector<double> sorted_pre = pre;
      std::sort(sorted_pre.begin(), sorted_pre.end(), std::greater<double>());
      const double gap = sorted_pre.size() > 1 ? sorted_pre[0] - sorted_pre[1] : 99.0;
      const double gate =
          1.0 / (1.0 + std::exp((gap - p_.ctx_gate_gap) / std::max(p_.ctx_gate_temp, 1e-6)));
      lam *= gate;
      if (lam > 0.05) {
        for (size_t i = 0; i < n; ++i) {
          const double ln_p0 = std::log(std::max(p0[i], kEps));
          const double p_ctx = (n_ctx[i] + p_.beta * p0[i]) / (total_ctx + p_.beta);
          score[i] += Clip(lam * (std::log(std::max(p_ctx, kEps)) - ln_p0), 0.0, p_.max_ctx_gain);
        }
      }
    }
  }

  // 显式干预：ban 直接退出排序（用 -inf 表示），pin/demote 由调用方按 Override 处理
  for (size_t i = 0; i < n; ++i) {
    switch (GetOverride(code, texts[i])) {
      case Override::kBan:
        score[i] = -1e18;
        break;
      case Override::kPin:
        score[i] = 1e18;
        break;
      case Override::kDemote:
        score[i] -= 6.0;
        break;
      case Override::kNone:
        break;
    }
  }
  return score;
}

// ---------------------------------------------------------------- 观测

void FangInputStore::ObserveCommit(const std::string& scope, const std::string& code,
                                   const std::string& text, const std::string& prev_text,
                                   double now) {
  slow_.Add(scope, code, text, now);
  fast_.Add(scope, code, text, now);
  if (!prev_text.empty()) {
    const std::string key = Key(scope, prev_text, text);
    auto it = bigram_.find(key);
    if (it == bigram_.end()) {
      bigram_.emplace(key, Decayed{1.0, now});
    } else {
      it->second.Add(now, p_.tau_bigram);
    }
  }
}

void FangInputStore::ObserveReversal(const std::string& scope, const std::string& code,
                                     const std::string& text, double now, double factor) {
  // 乘因子而不是减一：一次误判压不垮长期习惯，连续两次就能翻过来。
  for (Track* tr : {&slow_, &fast_}) {
    auto it = tr->counts.find(Key(scope, code, text));
    if (it != tr->counts.end()) {
      it->second.Add(now, tr->cfg.tau, -factor);
    }
  }
}

void FangInputStore::SetOverride(const std::string& code, const std::string& text,
                                 Override kind) {
  const std::string key = Key(code, text);
  if (kind == Override::kNone) {
    overrides_.erase(key);
  } else {
    overrides_[key] = kind;
  }
}

FangInputStore::Override FangInputStore::GetOverride(const std::string& code,
                                                    const std::string& text) const {
  auto it = overrides_.find(Key(code, text));
  return it == overrides_.end() ? Override::kNone : it->second;
}

size_t FangInputStore::Prune(double now, double threshold) {
  // 指数衰减只是渐近回退，不清理会留下永远存在的一点点证据。
  size_t removed = 0;
  for (Track* tr : {&slow_, &fast_}) {
    for (auto it = tr->counts.begin(); it != tr->counts.end();) {
      if (it->second.Read(now, tr->cfg.tau) < threshold) {
        it = tr->counts.erase(it);
        ++removed;
      } else {
        ++it;
      }
    }
    // 桶里已经没有活计数的 (scope, code)，把 sums 一起清掉，只清 counts 会留尾巴。
    for (auto it = tr->sums.begin(); it != tr->sums.end();) {
      const std::string prefix = it->first + '\t';
      bool alive = false;
      for (const auto& kv : tr->counts) {
        if (kv.first.compare(0, prefix.size(), prefix) == 0) { alive = true; break; }
      }
      if (alive) {
        ++it;
      } else {
        it = tr->sums.erase(it);
      }
    }
  }
  for (auto it = bigram_.begin(); it != bigram_.end();) {
    if (it->second.Read(now, p_.tau_bigram) < threshold) {
      it = bigram_.erase(it);
    } else {
      ++it;
    }
  }
  return removed;
}

double FangInputStore::EvidenceTotal(const std::string& scope, const std::string& code,
                                     double now, bool fast_track) const {
  const Track* tr = fast_track ? &fast_ : &slow_;
  double total = 0.0;
  const std::string prefix = Key(scope, code) + '\t';
  for (const auto& kv : tr->counts) {
    if (kv.first.compare(0, prefix.size(), prefix) == 0) {
      total += kv.second.Read(now, tr->cfg.tau);
    }
  }
  return total;
}

}  // namespace rime
