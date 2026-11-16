// bestinput_filter.h —— 接进 librime 的排序插件骨架
//
// 定位：插在 engine/filters 流水线里，拿到上游（script_translator）已经产出的候选，
// 用 proto/engine.py 里那套打分重排。不改解码、不改词典格式。
//
// 这是骨架，不是成品：结构、接入点、事件来源都按 librime 现有 API 对齐
// （Filter::Apply / Context::commit_notifier / Context::delete_notifier /
// RIME_REGISTER_MODULE），但还没有在本机编译过——首次落地时要补 CMake 目标与
// 上游头文件路径，并以 proto/test_engine.py 的行为为验收。

#ifndef RIME_BESTINPUT_FILTER_H_
#define RIME_BESTINPUT_FILTER_H_

#include <map>
#include <memory>
#include <string>
#include <utility>
#include <vector>

#include <rime/candidate.h>
#include <rime/common.h>
#include <rime/filter.h>
#include <rime/translation.h>

namespace rime {

class BestInputStore;  // 学习状态：慢层/快层计数、bigram、pin/demote/ban

// 重新排列后的候选序列。上游 Translation 是惰性的，这里只在需要时物化前 N 个，
// 避免「每键重排全部候选」——见 docs/03-性能基线.md 的瓶颈 #1。
class RankedTranslation : public Translation {
 public:
  RankedTranslation(an<Translation> upstream, std::vector<an<Candidate>> ranked)
      : ranked_(std::move(ranked)), exhausted_(ranked_.empty()) {}

  bool Next() override;
  an<Candidate> Peek() override;

 private:
  std::vector<an<Candidate>> ranked_;
  size_t cursor_ = 0;
  bool exhausted_ = false;
};

class BestInputFilter : public Filter {
 public:
  explicit BestInputFilter(const Ticket& ticket);

  an<Translation> Apply(an<Translation> translation,
                        CandidateList* candidates) override;

  // 配置入口：bestinput/switch_margin、bestinput/tau_days、bestinput/alpha ...
  void LoadConfig();

 private:
  // 分数 = 静态 + 个性化(慢/快) + 上下文 - 匹配惩罚；详见 docs/04-原型设计.md §2.1
  double Score(const an<Candidate>& candidate,
               const std::string& code,
               const std::string& scope,
               const std::string& prev_text);

  // 学习与干预
  void OnCommit(Context* ctx);
  void OnDelete(Context* ctx);
  std::string CurrentScope() const;  // 前端通过 RimeSetProperty 传 client/app_id

  std::shared_ptr<BestInputStore> store_;
  double switch_margin_ = 0.40;
  bool use_reversal_ = false;  // 回删即误选的启发式：默认关闭，理由见 .cc
  // (作用域, code) → (时间戳, 上一次展示的候选下标序)，用于换位阈值
  std::map<std::string, std::pair<double, std::vector<size_t>>> prev_order_;
  // 上一次上屏的 (code, text, 时间戳)，用于「回删改选 = 误选」判定；
  // code 在 commit 时刻从 ctx->input() 现取（commit_notifier 在输入被清空前触发）
  std::string last_code_;
  std::string last_text_;
  double last_commit_at_ = 0.0;
  bool wired_ = false;
};

}  // namespace rime

#endif  // RIME_BESTINPUT_FILTER_H_
