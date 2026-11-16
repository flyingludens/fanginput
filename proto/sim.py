"""合成用户流上的对照实验：静态词库 / Rime 现有公式 / 本原型排序层 / 完整信息上界。

运行：python3 proto/sim.py                  # 3 个随机种子
      python3 proto/sim.py --seeds 1 2 3 4 5 --events 3000

这是**合成基准**：世界、用户偏好、搭配结构都是显式造出来的，所以能算出
「完全知道用户偏好与上下文时」的上界，也就能看清每种方案离上界多远。
绝对数值不可外推到真机；可外推的是同一事件流下各策略的相对差距。
"""

from __future__ import annotations

import argparse
import json
import math
import random
import statistics
from dataclasses import dataclass
from pathlib import Path
from typing import Dict, List, Optional, Sequence, Tuple

from engine import (
    Candidate,
    LearningStore,
    Policy,
    Ranker,
    RimeBaseline,
    Scored,
    StaticBaseline,
)

DAY = 86400.0


# ---------------------------------------------------------------- 合成世界


@dataclass
class Word:
    text: str
    code: str
    kind: int  # 搭配类别：跟在同类别的词后面时出现概率更高
    static_logp: float
    mode_pref: Dict[str, float]


@dataclass
class World:
    codes: Dict[str, List[Word]]

    def candidates(self, code: str) -> List[Candidate]:
        return [Candidate(text=w.text, code=code, static_logp=w.static_logp) for w in self.codes[code]]

    def true_weights(self, code: str, mode: str, prev_kind: Optional[int]) -> List[float]:
        ws = []
        for w in self.codes[code]:
            m = w.static_logp + math.log(w.mode_pref[mode])
            if prev_kind is not None and w.kind == prev_kind:
                m += math.log(3.0)
            ws.append(m)
        return ws


def build_world(seed: int, n_codes: int = 140) -> World:
    rng = random.Random(seed)
    codes: Dict[str, List[Word]] = {}
    zipf = [0.46, 0.27, 0.17, 0.10]
    for i in range(n_codes):
        code = f"c{i:03d}"
        k = rng.choice([2, 3, 3, 4, 5])
        raw = [zipf[j] if j < len(zipf) else 0.08 for j in range(k)]
        s = sum(raw)
        words = []
        for j in range(k):
            pref = {"A": 4.0 if j == 1 else 1.0, "B": 4.0 if j == 2 else 1.0}
            words.append(
                Word(f"{code}-{j}", code, j % 3, math.log(raw[j] / s), pref)
            )
        codes[code] = words
    return World(codes)


def sample_target(
    world: World, code: str, mode: str, prev_kind: Optional[int], rng: random.Random
) -> Word:
    ws = world.true_weights(code, mode, prev_kind)
    m = max(ws)
    probs = [math.exp(x - m) for x in ws]
    s = sum(probs)
    r = rng.random() * s
    acc = 0.0
    for w, p in zip(world.codes[code], probs):
        acc += p
        if r <= acc:
            return w
    return world.codes[code][-1]


class OracleRanker:
    """完整信息上界：直接按真实生成概率排序。任何可学方案都不可能超过它。"""

    def __init__(self, world: World) -> None:
        self.world = world
        self.mode = "A"
        self.prev_kind: Optional[int] = None

    def rank(self, cands: Sequence[Candidate], now: float, prev_text=None, scope: str = "default"):
        code = cands[0].code
        ws = self.world.true_weights(code, self.mode, self.prev_kind)
        scored = [Scored(c, w, c.static_logp) for c, w in zip(cands, ws)]
        scored.sort(key=lambda s: -s.score)
        return scored

    def on_commit(self, *a, **kw) -> None:
        return


# ---------------------------------------------------------------- 事件


def keystroke_cost(rank: int) -> int:
    """排第 rank（0 基）：首选敲空格 1 键；前 9 个敲 1 个数字；再往后翻页。"""
    if rank == 0:
        return 1
    if rank <= 8:
        return 2
    return 2 + (rank - 8 + 8) // 9


@dataclass
class Phase:
    name: str
    events: int
    mode: str
    scope: str
    gap_before: float = 0.0
    error_rate: float = 0.0


DEFAULT_PHASES = [
    Phase("①工作App-新装", 2500, "A", "work"),
    Phase("②生活App-同一个人", 2500, "B", "life"),
    Phase("③回工作App(隔45天)", 1500, "A", "work", gap_before=45 * DAY),
    Phase("④工作App-换场景(同一App内)", 1500, "B", "work"),
    Phase("⑤误选注入-工作App", 1000, "A", "work", error_rate=0.10),
]


@dataclass
class EventResult:
    phase: str
    code: str
    target: str
    rank: int
    cost: int
    wrong: bool
    top1: str
    prev_kind: Optional[int] = None


class Runner:
    def __init__(self, world: World, ranker, seed: int) -> None:
        self.world = world
        self.ranker = ranker
        self.rng = random.Random(seed)
        self.t = 1_700_000_000.0
        self.prev_word: Optional[Word] = None

    def run(self, phases: Sequence[Phase]) -> List[EventResult]:
        out: List[EventResult] = []
        codes = list(self.world.codes)
        for ph in phases:
            if ph.gap_before:
                self.t += ph.gap_before
            if isinstance(self.ranker, OracleRanker):
                self.ranker.mode = ph.mode
            for _ in range(ph.events):
                self.t += self.rng.expovariate(1 / 25.0)  # 平均 25 秒一次上屏
                code = self.rng.choice(codes)
                prev_kind = self.prev_word.kind if self.prev_word else None
                target = sample_target(self.world, code, ph.mode, prev_kind, self.rng)
                cands = self.world.candidates(code)
                prev_text = self.prev_word.text if self.prev_word else None
                if isinstance(self.ranker, OracleRanker):
                    self.ranker.prev_kind = prev_kind

                order = [s.cand.text for s in self.ranker.rank(cands, self.t, prev_text, ph.scope)]
                rank = order.index(target.text)
                cost = keystroke_cost(rank)
                wrong = False

                if ph.error_rate and len(order) > 1 and self.rng.random() < ph.error_rate:
                    alt = self.world.codes[code][1]
                    if alt.text != target.text:
                        wrong = True
                        cost += 2  # 回删
                        self.ranker.on_commit(code, alt.text, self.t, prev_text, ph.scope)
                        if hasattr(self.ranker, "on_delete_after_commit"):
                            self.ranker.on_delete_after_commit(self.t)
                        self.t += 3.0
                        order2 = [
                            s.cand.text for s in self.ranker.rank(cands, self.t, prev_text, ph.scope)
                        ]
                        rank = order2.index(target.text)
                        cost += keystroke_cost(rank)

                self.ranker.on_commit(code, target.text, self.t, prev_text, ph.scope)
                self.prev_word = target
                out.append(
                    EventResult(ph.name, code, target.text, rank, cost, wrong, order[0], prev_kind)
                )
        return out


# ---------------------------------------------------------------- 指标


def summarize(rs: Sequence[EventResult]) -> Dict[str, float]:
    n = len(rs)
    if not n:
        return {"events": 0, "top1": float("nan"), "mrr": float("nan"), "keys": float("nan")}
    top1 = sum(1 for r in rs if r.rank == 0) / n
    mrr = sum(1.0 / (r.rank + 1) for r in rs) / n
    keys = sum(r.cost for r in rs) / n
    return {"events": n, "top1": top1, "mrr": mrr, "keys": keys}


def churn(rs: Sequence[EventResult]) -> float:
    """上下文相同、code 相同时，首选却变了的比例。

    只统计「本该稳定」的情形：上下文不同时顺序变了是正确行为，不该算抖动。
    """
    by_code: Dict[Tuple[str, str, Optional[int]], List[str]] = {}
    for r in rs:
        by_code.setdefault((r.phase, r.code, r.prev_kind), []).append(r.top1)
    flips = total = 0
    for seq in by_code.values():
        for a, b in zip(seq, seq[1:]):
            total += 1
            flips += a != b
    return flips / total if total else 0.0


def adaptation(rs: Sequence[EventResult], ceiling: float, ratio: float = 0.9) -> Optional[int]:
    """滚动 100 次首选命中率首次达到「上界 × ratio」所需事件数。"""
    if not rs or math.isnan(ceiling):
        return None
    need = ceiling * ratio
    win = 100
    hits = 0
    for i, r in enumerate(rs):
        hits += r.rank == 0
        if i >= win:
            hits -= rs[i - win].rank == 0
        if i >= win and hits / win >= need:
            return i + 1
    return None


def recovery(rs: Sequence[EventResult]) -> Optional[float]:
    """误选之后，目标词重新回到首所需要多少次上屏。"""
    waits: List[int] = []
    pending: Dict[str, int] = {}
    for i, r in enumerate(rs):
        if r.wrong:
            pending[r.code] = i
        if r.code in pending and r.rank == 0:
            waits.append(i - pending.pop(r.code))
    return statistics.mean(waits) if waits else None


# ---------------------------------------------------------------- 装配


def build_rankers():
    def ours(**kw):
        pol = Policy(**kw)
        return Ranker(LearningStore(pol), pol)

    return {
        "静态词库(不学习)": StaticBaseline(),
        "Rime 现公式": RimeBaseline(),
        "本原型": ours(),
        "本原型-无上下文": ours(use_context=False),
        "本原型-无迟滞": ours(switch_margin=0.0),
        "本原型-回撤开启": ours(use_reversal=True),
    }


class NoScope(Ranker):
    """消融：把作用域抹平成单一全局，验证「按 App 分区」贡献多少。"""

    def rank(self, cands, now, prev_text=None, scope="default"):
        return super().rank(cands, now, prev_text, "global")

    def on_commit(self, code, text, now, prev_text=None, scope="default"):
        return super().on_commit(code, text, now, prev_text, "global")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--seeds", type=int, nargs="*", default=[1, 2, 3])
    ap.add_argument("--events", type=int, default=0, help="缩放各阶段事件数（0=默认）")
    ap.add_argument("--out", default=str(Path(__file__).resolve().parent / "out"))
    args = ap.parse_args()

    phases = DEFAULT_PHASES
    if args.events:
        scale = args.events / DEFAULT_PHASES[0].events
        phases = [
            Phase(p.name, max(200, int(p.events * scale)), p.mode, p.scope, p.gap_before, p.error_rate)
            for p in DEFAULT_PHASES
        ]

    per_seed: List[Dict] = []
    for seed in args.seeds:
        world = build_world(seed)
        rankers = build_rankers()
        pol = Policy()
        rankers["本原型-无作用域"] = NoScope(LearningStore(pol), pol)
        rankers["完整信息上界"] = OracleRanker(world)

        played: Dict[str, List[EventResult]] = {}
        for name, rk in rankers.items():
            played[name] = Runner(world, rk, seed * 7919).run(phases)  # 同一事件流，配对比较

        ceiling = {
            p.name: summarize([r for r in played["完整信息上界"] if r.phase == p.name])["top1"]
            for p in phases
        }
        same_app = phases[3]
        for name, results in played.items():
            per_seed.append(
                {
                    "seed": seed,
                    "ranker": name,
                    "overall": summarize(results),
                    "phases": {
                        p.name: summarize([r for r in results if r.phase == p.name]) for p in phases
                    },
                    "churn": churn([r for r in results if r.phase in (phases[0].name, phases[1].name)]),
                    "adapt_same_app": adaptation(
                        [r for r in results if r.phase == same_app.name], ceiling[same_app.name]
                    ),
                    "recovery": recovery([r for r in results if r.phase == phases[4].name]),
                }
            )

    order = [
        "完整信息上界",
        "本原型",
        "本原型-无上下文",
        "本原型-无迟滞",
        "本原型-回撤开启",
        "本原型-无作用域",
        "Rime 现公式",
        "静态词库(不学习)",
    ]

    def agg(name: str, key: str):
        vals = []
        for x in per_seed:
            if x["ranker"] != name:
                continue
            v = x["overall"][key] if key in ("top1", "mrr", "keys") else x[key]
            if v is not None:
                vals.append(v)
        return statistics.mean(vals) if vals else None

    lines: List[str] = []
    lines.append(f"seeds={args.seeds} 每阶段上屏次数={[p.events for p in phases]}")
    head = f"{'方案':<18}{'首选命中':>9}{'MRR':>8}{'击键/词':>9}{'稳态抖动':>9}"
    lines.append(head)
    lines.append("-" * 55)
    for name in order:
        lines.append(
            f"{name:<18}{agg(name,'top1')*100:>8.1f}%{agg(name,'mrr'):>8.3f}"
            f"{agg(name,'keys'):>9.3f}{agg(name,'churn')*100:>8.1f}%"
        )

    lines.append("")
    lines.append("分段首选命中率")
    lines.append(f"{'方案':<18}" + "".join(f"{p.name:>26}" for p in phases))
    for name in order:
        cells = []
        for p in phases:
            vals = [x["phases"][p.name]["top1"] for x in per_seed if x["ranker"] == name]
            cells.append(f"{statistics.mean(vals)*100:>25.1f}%")
        lines.append(f"{name:<18}" + "".join(cells))

    report = "\n".join(lines)
    print(report)
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    (out / "sim-report.md").write_text(report + "\n", encoding="utf-8")
    (out / "sim-raw.json").write_text(json.dumps(per_seed, ensure_ascii=False, indent=2), encoding="utf-8")


if __name__ == "__main__":
    main()
