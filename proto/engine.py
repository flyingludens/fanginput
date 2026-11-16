"""候选排序与个性化学习核心（可运行原型）。

只依赖标准库。这个文件是 docs/04-原型设计.md §2 的代码形态：proto/sim.py 用它
在合成用户流上对照 Rime 现公式，proto/test_engine.py 把设计里的每条规则变成断言。

打分（nats）：
  score(w) = log p_static(w)
           + Σ_k v_k · clip(log p_user,k(w) - log p_static(w))    # 慢/快两层个性化
           + λ(ctx) · (log p_ctx(w|h) - log p_static(w))           # 上下文
           - match_penalty(w)                                      # 匹配质量
  排序后再叠一层换位阈值（迟滞），最后应用 pin / demote / ban。

与 Rime 的差别集中在五点（对应文档里的问题 P1–P5）：
  1. 时间基用秒，不用「用户词典写次数」：遗忘速度不随打字量漂移。
  2. 先验强度 alpha 是显式的等效上屏次数；Rime 的 d/kM 把 200 次上屏压成 1 个单位。
  3. 慢/快两层：慢层是长期习惯，快层是当天的偏好漂移。
  4. 证据按作用域（App）分区，并有有效上限，避免一个场景永久绑架另一个场景。
  5. 有上下文项与误选回撤；Rime 内建排序两者皆无。
"""

from __future__ import annotations

import math
from dataclasses import dataclass, field
from typing import Dict, List, Optional, Sequence, Set, Tuple

DAY = 86400.0


# ---------------------------------------------------------------- 候选项


@dataclass(frozen=True)
class Candidate:
    """一个候选词。static_logp 是词库权重（log 概率），同 code 内可直接比较。"""

    text: str
    code: str  # 规范化音节串：全拼/简拼/模糊音共用同一 code
    static_logp: float
    fuzzy: bool = False  # 由模糊音派生（非用户原样拼写）
    abbrev: bool = False  # 由简拼派生
    match_ratio: float = 1.0  # 全码匹配长度占比，对应 librime 的 quality_len


# ---------------------------------------------------------------- 计数器


class DecayedCounter:
    """指数衰减累加器。acc 是「截至 t 的衰减后总量」，读时惰性衰减。"""

    __slots__ = ("acc", "t")

    def __init__(self, acc: float = 0.0, t: float = 0.0) -> None:
        self.acc = acc
        self.t = t

    def read(self, now: float, tau: float) -> float:
        if tau <= 0:
            return self.acc
        return self.acc * math.exp(-max(0.0, now - self.t) / tau)

    def add(self, now: float, tau: float, weight: float = 1.0) -> float:
        cur = self.read(now, tau)
        # 负 weight 表示「打折」（误选纠偏）：乘以 |weight|，计数不会变负
        self.acc = max(0.0, cur * (-weight)) if weight < 0 else cur + weight
        self.t = now
        return self.acc

    def scale(self, factor: float, now: float, tau: float) -> None:
        self.acc = self.read(now, tau) * factor
        self.t = now

    def __repr__(self) -> str:  # pragma: no cover
        return f"DecayedCounter({self.acc:.3f}@{self.t:.0f})"


def _clip(x: float, lo: float, hi: float) -> float:
    return lo if x < lo else hi if x > hi else x


# ---------------------------------------------------------------- 策略


@dataclass
class Policy:
    """排序策略。每个字段都能映射成界面上的一个「学习强度 / 稳定性」选项。"""

    # 慢层：长期习惯
    tau_user: float = 21 * DAY
    alpha: float = 3.0
    max_evidence: float = 24.0
    w_slow: float = 0.55

    # 快层：当天/本次会话的偏好漂移
    tau_fast: float = 1.2 * DAY
    alpha_fast: float = 1.5
    max_evidence_fast: float = 4.0
    w_fast: float = 0.45

    # 上下文
    tau_bigram: float = 45 * DAY
    beta: float = 2.0
    max_ctx_gain: float = 2.0
    # 门控：单字证据领先超过这个值（nats）时上下文项关掉。实测在主世界与歧义世界
    # 都没有可测收益（见 docs/04-原型设计.md §2.4），默认等价于关闭，保留为配置项。
    ctx_gate_gap: float = 99.0
    ctx_gate_temp: float = 0.3  # 门控的软化宽度

    # 修正幅度上限（nats）
    max_user_gain: float = 3.5
    max_user_drop: float = 2.5

    # 匹配质量
    penalty_abbrev: float = 0.35
    penalty_fuzzy: float = 0.60

    # 稳定性
    switch_margin: float = 0.40  # 推翻在位者所需优势；越大越稳，代价是最佳候选偶尔排在后面
    prev_order_ttl: float = 12 * 3600.0  # 12 小时：同一个 code 的展示顺序在这个窗口内保持稳定

    use_context: bool = True
    use_user: bool = True
    # 回删即判误选的启发式：实测是负收益（见 docs/04-原型设计.md §2.6），默认关闭。
    # 用户删除的理由太多（改错别字、改主意），误判率高于误选率；单次误选本来就被
    # switch_margin 挡住了。要启用必须先加「同一 code 被重新输入且换了候选」这个条件。
    use_reversal: bool = False


class _Track:
    """一层学习记录（慢层或快层）。"""

    __slots__ = ("tau", "alpha", "cap", "weight", "counts", "sums", "bucket")

    def __init__(self, tau: float, alpha: float, cap: float, weight: float) -> None:
        self.tau = tau
        self.alpha = alpha
        self.cap = cap
        self.weight = weight
        self.counts: Dict[Tuple[str, str, str], DecayedCounter] = {}
        self.sums: Dict[Tuple[str, str], DecayedCounter] = {}
        self.bucket: Dict[Tuple[str, str], Set[str]] = {}

    def add(self, scope: str, code: str, text: str, now: float, weight: float = 1.0) -> None:
        key = (scope, code, text)
        c = self.counts.get(key)
        if c is None:
            self.counts[key] = DecayedCounter(max(0.0, weight), now)
            self.bucket.setdefault((scope, code), set()).add(text)
            # 新候选的首个证据同样计入总量，否则封顶会被顶穿：桶里每来一个
            # 新词，sums 就漏记一次，实际总量能超出 cap（曾到 24.x/24）。
            s = self.sums.get((scope, code))
            if s is None:
                s = DecayedCounter()
                self.sums[(scope, code)] = s
            s.add(now, self.tau, weight)
            return
        c.add(now, self.tau, weight)
        if weight < 0:
            return  # 打折不改变总证据量，避免分母被拉低后其他词被平白抬高
        sk = (scope, code)
        s = self.sums[sk]
        total = s.add(now, self.tau)
        if self.cap > 0 and total > self.cap:
            factor = self.cap / total
            for t in self.bucket.get(sk, ()):
                e = self.counts.get((scope, code, t))
                if e is not None:
                    e.scale(factor, now, self.tau)
            s.acc, s.t = self.cap, now

    def counts_for(
        self, scope: str, cands: Sequence[Candidate], now: float
    ) -> Tuple[Dict[str, float], float]:
        out: Dict[str, float] = {}
        total = 0.0
        for c in cands:
            e = self.counts.get((scope, c.code, c.text))
            v = e.read(now, self.tau) if e else 0.0
            out[c.text] = v
            total += v
        return out, total

    def wipe(self, scope: Optional[str]) -> None:
        if scope is None:
            self.counts.clear()
            self.sums.clear()
            self.bucket.clear()
            return
        for d in (self.counts, self.sums, self.bucket):
            for k in [k for k in d if k[0] == scope]:
                del d[k]


# ---------------------------------------------------------------- 学习库


class LearningStore:
    """全部学习状态。作用域（scope）可以是 App、前台窗口类别、或输入语言。"""

    def __init__(self, policy: Optional[Policy] = None) -> None:
        p = policy or Policy()
        self.slow = _Track(p.tau_user, p.alpha, p.max_evidence, p.w_slow)
        self.fast = _Track(p.tau_fast, p.alpha_fast, p.max_evidence_fast, p.w_fast)
        self.bigram: Dict[Tuple[str, str, str], DecayedCounter] = {}
        self.tau_bigram = p.tau_bigram
        # pin / demote / ban 与学习状态解耦：清空学习不会丢用户的显式意图
        self.override: Dict[Tuple[str, str], str] = {}
        self.pin_seq: Dict[Tuple[str, str], int] = {}
        self._pin_tick = 0

    # --- 观测

    def observe_commit(
        self, scope: str, code: str, text: str, ctx: Optional[str], now: float
    ) -> None:
        self.slow.add(scope, code, text, now)
        self.fast.add(scope, code, text, now)
        if ctx:
            bk = (scope, ctx, text)
            b = self.bigram.get(bk)
            if b is None:
                self.bigram[bk] = DecayedCounter(1.0, now)
            else:
                b.add(now, self.tau_bigram)

    def observe_reversal(self, scope: str, code: str, text: str, now: float, factor: float = 0.4) -> None:
        """上屏后极短窗口内回删 → 上一次上屏判为误选，两层一起打折。

        乘因子而非减一：一次误判压不垮长期习惯，连续两次就能翻过来。
        Rime 没有这个信号，误选只能等半衰期（138 次更新事件）自然消化。
        """
        for tr in (self.slow, self.fast):
            e = tr.counts.get((scope, code, text))
            if e is not None:
                e.add(now, tr.tau, -factor)

    # --- 读取

    def user_counts(
        self, scope: str, cands: Sequence[Candidate], now: float
    ) -> List[Tuple[Dict[str, float], float]]:
        return [tr.counts_for(scope, cands, now) for tr in (self.slow, self.fast)]

    def bigram_counts(
        self, scope: str, cands: Sequence[Candidate], prev: Optional[str], now: float
    ) -> Tuple[Dict[str, float], float]:
        if not prev:
            return {}, 0.0
        out: Dict[str, float] = {}
        for c in cands:
            b = self.bigram.get((scope, prev, c.text))
            if b is not None:
                out[c.text] = b.read(now, self.tau_bigram)
        # 分母只在当前候选集内取：我们是在「这个 code 的候选里」排序，
        # 用全库总量会把「上文之后更可能轮到别的 code」的常识混进来，反而稀释信号。
        return out, sum(out.values())

    # --- 显式干预

    def set_override(self, code: str, text: str, kind: Optional[str]) -> None:
        key = (code, text)
        if kind is None:
            self.override.pop(key, None)
            self.pin_seq.pop(key, None)
            return
        if kind not in ("pin", "demote", "ban"):
            raise ValueError(kind)
        self.override[key] = kind
        if kind == "pin":
            self._pin_tick += 1
            self.pin_seq[key] = self._pin_tick

    def forget(self, scope: Optional[str] = None) -> None:
        """清空学习记录；pin/ban 是用户显式意图，不随之消失。"""
        self.slow.wipe(scope)
        self.fast.wipe(scope)
        for k in [k for k in self.bigram if scope is None or k[0] == scope]:
            del self.bigram[k]


# ---------------------------------------------------------------- 排序器


@dataclass
class Scored:
    cand: Candidate
    score: float
    base: float
    user: float = 0.0
    ctx: float = 0.0
    match: float = 0.0
    pinned: bool = False
    demoted: bool = False


class Ranker:
    def __init__(self, store: LearningStore, policy: Optional[Policy] = None) -> None:
        self.store = store
        self.policy = policy or Policy()
        self._prev_order: Dict[Tuple[str, str], Tuple[float, List[str]]] = {}
        self._last_commit: Optional[Tuple[float, str, str, str]] = None

    # --- 打分

    def score(
        self,
        cands: Sequence[Candidate],
        now: float,
        prev_text: Optional[str] = None,
        scope: str = "default",
    ) -> List[Scored]:
        p = self.policy
        if not cands:
            return []

        # 只在当前候选集内部归一，避免跨 code 的概率尺度差异
        m = max(c.static_logp for c in cands)
        w = [math.exp(c.static_logp - m) for c in cands]
        z = sum(w)
        p0 = {c.text: wi / z for c, wi in zip(cands, w)}
        logp0 = {t: math.log(v) if v > 0 else -30.0 for t, v in p0.items()}

        tracks = []
        if p.use_user:
            for tr, (counts, total) in zip(
                (self.store.slow, self.store.fast), self.store.user_counts(scope, cands, now)
            ):
                tracks.append((tr, counts, total))

        ctx, ctx_total = ({}, 0.0)
        if p.use_context and prev_text:
            ctx, ctx_total = self.store.bigram_counts(scope, cands, prev_text, now)
        lam_ctx = ctx_total / (ctx_total + p.beta) if ctx_total > 0 else 0.0

        # 第一遍：静态 + 个性化，得到「单字证据」下的序
        pref: List[Tuple[Candidate, float]] = []
        for c in cands:
            gain = 0.0
            for tr, counts, total in tracks:
                n = counts.get(c.text, 0.0)
                p_user = (n + tr.alpha * p0[c.text]) / (total + tr.alpha)
                g = math.log(max(p_user, 1e-12)) - logp0[c.text]
                gain += tr.weight * _clip(g, -p.max_user_drop, p.max_user_gain)
            pref.append((c, c.static_logp + gain))

        # 上下文只在「单字证据分不出高下」时才说话：
        # 已经有一个明显领先者时，bigram 再插嘴只会制造无谓的抖动。
        ordered = sorted(pref, key=lambda x: -x[1])
        gap = (ordered[0][1] - ordered[1][1]) if len(ordered) > 1 else 99.0
        gate = 1.0 / (1.0 + math.exp((gap - p.ctx_gate_gap) / max(p.ctx_gate_temp, 1e-6)))
        lam_ctx *= gate

        out: List[Scored] = []
        for c, pre in pref:
            base = c.static_logp
            gain = pre - base

            cg = 0.0
            if lam_ctx > 0:
                p_ctx = (ctx.get(c.text, 0.0) + p.beta * p0[c.text]) / (ctx_total + p.beta)
                cg = _clip(lam_ctx * (math.log(p_ctx) - logp0[c.text]), 0.0, p.max_ctx_gain)

            pen = 0.0
            if c.abbrev:
                pen += p.penalty_abbrev
            if c.fuzzy:
                pen += p.penalty_fuzzy
            pen += (1.0 - c.match_ratio) * 0.5

            out.append(Scored(c, base + gain + cg - pen, base, gain, cg, -pen))

        kept: List[Scored] = []
        for s in out:
            kind = self.store.override.get((s.cand.code, s.cand.text))
            if kind == "ban":
                continue
            if kind == "pin":
                s.pinned = True
                s.score = float("inf")
            elif kind == "demote":
                s.demoted = True
                s.score -= 6.0
            kept.append(s)
        return kept

    # --- 排序

    def rank(
        self,
        cands: Sequence[Candidate],
        now: float,
        prev_text: Optional[str] = None,
        scope: str = "default",
    ) -> List[Scored]:
        scored = self.score(cands, now, prev_text, scope)
        if not scored:
            return []
        scored.sort(key=lambda s: (-s.score, s.cand.text))

        key = (scope, cands[0].code)
        prev = self._remembered_order(key, now)
        if prev:
            scored = self._apply_margin(scored, prev)

        self._prev_order[key] = (now, [s.cand.text for s in scored])
        return scored

    def _remembered_order(self, key: Tuple[str, str], now: float) -> List[str]:
        hit = self._prev_order.get(key)
        if not hit:
            return []
        t, order = hit
        return [] if now - t > self.policy.prev_order_ttl else order

    def _apply_margin(self, scored: List[Scored], prev: List[str]) -> List[Scored]:
        """选择排序 + 换位阈值：后来者要多出 margin 才算赢。

        输入法要的「迟滞」：肌肉记忆讨厌第 2 位和第 3 位反复互换。
        """
        margin = self.policy.switch_margin
        if margin <= 0:
            return scored
        prev_pos = {t: i for i, t in enumerate(prev)}
        pinned = sorted(
            [s for s in scored if s.pinned],
            key=lambda s: self.store.pin_seq.get((s.cand.code, s.cand.text), 0),
        )
        rest = [s for s in scored if not s.pinned]
        rest.sort(key=lambda s: (prev_pos.get(s.cand.text, len(prev)), -s.score))

        out: List[Scored] = []
        pool = rest[:]
        while pool:
            head = pool.pop(0)
            idx = None
            for i, s in enumerate(pool):
                if s.score > head.score + margin:
                    idx = i
                    break
            if idx is None:
                out.append(head)
            else:
                out.append(pool.pop(idx))
                pool.insert(0, head)  # 被压下去者留队首，继续与剩余者比较
        return pinned + out

    # --- 上屏反馈

    def on_commit(
        self,
        code: str,
        text: str,
        now: float,
        prev_text: Optional[str] = None,
        scope: str = "default",
    ) -> None:
        self.store.observe_commit(scope, code, text, prev_text, now)
        self._last_commit = (now, scope, code, text)

    def on_delete_after_commit(self, now: float, window: float = 6.0) -> None:
        if not self._last_commit or not self.policy.use_reversal:
            return
        t, scope, code, text = self._last_commit
        if now - t <= window:
            self.store.observe_reversal(scope, code, text, now)
        self._last_commit = None


# ---------------------------------------------------------------- 基线


def _rime_formula_d(d: float, t: float, da: float, ta: float) -> float:
    return d + da * math.exp((ta - t) / 200.0)


def _rime_formula_p(s: float, u: float, t: float, d: float) -> float:
    k_m = 1.0 / (1.0 - math.exp(-0.005))
    m = s - (s - u) * math.pow(1.0 - math.exp(-t / 10000.0), 10)
    if d < 20:
        return m + (0.5 - m) * (d / k_m)
    return m + (1.0 - m) * (math.pow(4.0, d / k_m) - 1.0) / 3.0


class RimeBaseline:
    """复刻 librime 的 src/rime/dict/user_dictionary.cc 与 src/rime/algo/dynamics.h。

    tick 每写一次用户词典 +1；weight = log(formula_p(0, commits/tick, tick, dee_present))；
    排序纯按 weight 降序：无上下文、无作用域、无误选回撤。
    """

    def __init__(self) -> None:
        self.tick = 1
        self.entries: Dict[Tuple[str, str], Tuple[float, int, int]] = {}

    def on_commit(self, code: str, text: str, now: float = 0.0, prev_text=None, scope: str = "default") -> None:
        dee, commits, t = self.entries.get((code, text), (0.0, 0, self.tick))
        self.tick += 1
        dee = _rime_formula_d(0.0, float(self.tick), dee, float(t)) + 1.0
        self.entries[(code, text)] = (dee, commits + 1, self.tick)

    def weight(self, code: str, text: str, static_logp: float) -> float:
        e = self.entries.get((code, text))
        if e is None:
            return static_logp
        dee, commits, t = e
        present = self.tick + 1
        dee_present = _rime_formula_d(0.0, float(present), dee, float(t))
        p = _rime_formula_p(0.0, commits / present, float(present), dee_present)
        return math.log(max(p, 1e-12))

    def rank(self, cands: Sequence[Candidate], now: float = 0.0, prev_text=None, scope: str = "default"):
        scored = [Scored(c, self.weight(c.code, c.text, c.static_logp), c.static_logp) for c in cands]
        scored.sort(key=lambda s: -s.score)
        return scored


class StaticBaseline:
    """纯静态词库：不学习、不调频。完全不个性化的参照。"""

    def rank(self, cands: Sequence[Candidate], now: float = 0.0, prev_text=None, scope: str = "default"):
        scored = [Scored(c, c.static_logp, c.static_logp) for c in cands]
        scored.sort(key=lambda s: -s.score)
        return scored

    def on_commit(self, code: str, text: str, now: float = 0.0, prev_text=None, scope: str = "default") -> None:
        return
