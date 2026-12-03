// fanginput_store.h —— 学习状态与打分
//
// 语义以 proto/engine.py 为准（那里有 14 条断言），这里是同一套逻辑的 C++ 形态：
//   p0        = 候选集内 softmax(static_logp)
//   p_user,k  = (n_k + α_k·p0) / (N_k + α_k)              k ∈ {slow, fast}
//   p_ctx     = (n_ctx + β·p0) / (N_ctx + β)              分母只在候选集内求和
//   gate      = σ((θ − gap)/τ)                            gap = 仅静态+个性化的前两名分差
//   score     = ln p0 + Σ v_k·clip(ln p_user,k − ln p0) + λ_ctx·gate·clip(ln p_ctx − ln p0) − 惩罚
//
// 四个必须保留的性质：
//   1. 没有证据时分数与静态权重单调同序（关掉学习 = 原生行为）；
//   2. 衰减按墙钟，不按事件数；
//   3. 单个 (作用域, code) 的证据总量封顶，超出按比例压缩；
//   4. pin / demote / ban 与学习状态分开存，清空学习不会丢用户的显式意图。

#ifndef RIME_FANGINPUT_STORE_H_
#define RIME_FANGINPUT_STORE_H_

#include <cmath>
#include <cstdint>
#include <string>
#include <unordered_map>
#include <vector>

namespace rime {

struct Decayed {
  double acc = 0.0;
  double t = 0.0;

  double Read(double now, double tau) const {
    if (tau <= 0) return acc;
    return acc * std::exp(-std::max(0.0, now - t) / tau);
  }
  double Add(double now, double tau, double weight = 1.0) {
    const double cur = Read(now, tau);
    acc = weight < 0 ? std::max(0.0, cur * (-weight)) : cur + weight;
    t = now;
    return acc;
  }
  void Scale(double factor, double now, double tau) {
    acc = Read(now, tau) * factor;
    t = now;
  }
};

struct TrackConfig {
  double tau = 21 * 86400.0;  // 慢层 21 天；快层 1.2 天
  double alpha = 3.0;
  double cap = 24.0;
  double weight = 0.55;
};

class FangInputStore {
 public:
  struct Params {
    TrackConfig slow;
    TrackConfig fast{1.2 * 86400.0, 1.5, 4.0, 0.45};
    double tau_bigram = 45 * 86400.0;
    double beta = 2.0;
    double max_ctx_gain = 2.0;
    double max_gain = 3.5;
    double max_drop = 2.5;
    double ctx_gate_gap = 99.0;  // 等价于关闭：门控实测无收益，见设计文档 §2.4
    double ctx_gate_temp = 0.3;
  };

  enum class Override { kNone, kPin, kDemote, kBan };

  FangInputStore() {
    // Track 的 cfg 必须从 Params 里取：默认构造的 TrackConfig 是慢层参数，
    // 用错会让快层退化成慢层（编译能过，行为静默改变）。
    slow_.cfg = p_.slow;
    fast_.cfg = p_.fast;
  }

  // 一次性给整个候选集打分：p0 与 gate 都需要集合内信息，逐条打分做不到。
  // static_logp 与 pool 等长，来自 Phrase::weight()。
  std::vector<double> ScoreAll(const std::string& scope,
                               const std::string& code,
                               const std::vector<std::string>& texts,
                               const std::vector<double>& static_logp,
                               const std::string& prev_text,
                               double now) const;

  void ObserveCommit(const std::string& scope,
                     const std::string& code,
                     const std::string& text,
                     const std::string& prev_text,
                     double now);

  void ObserveReversal(const std::string& scope,
                       const std::string& code,
                       const std::string& text,
                       double now,
                       double factor = 0.4);

  void SetOverride(const std::string& code, const std::string& text, Override kind);
  Override GetOverride(const std::string& code, const std::string& text) const;

  // 指数衰减只是渐近回退：启动时调一次，把证据已经蒸发掉的条目删掉。
  // 顺带清理 sums 与 bigram，只清 counts 会留尾巴。
  size_t Prune(double now, double threshold = 0.05);

  // 调试/验收：某 (scope, code) 桶内单层的当前证据总量（已按 τ 衰减）。
  // 封顶按层各自做（慢层 24 / 快层 4），验收就按层查；合起来的总量没有语义。
  double EvidenceTotal(const std::string& scope, const std::string& code, double now,
                       bool fast_track = false) const;

 private:
  struct Track {
    TrackConfig cfg;
    std::unordered_map<std::string, Decayed> counts;  // key = scope \t code \t text
    std::unordered_map<std::string, Decayed> sums;    // key = scope \t code
    void Add(const std::string& scope, const std::string& code,
             const std::string& text, double now);
    void CountsFor(const std::string& scope, const std::string& code,
                   const std::vector<std::string>& texts, double now,
                   std::vector<double>* out, double* total) const;
  };

  Params p_;
  Track slow_, fast_;
  std::unordered_map<std::string, Decayed> bigram_;  // scope \t prev \t text
  std::unordered_map<std::string, Override> overrides_;  // code \t text
};

}  // namespace rime

#endif  // RIME_FANGINPUT_STORE_H_
