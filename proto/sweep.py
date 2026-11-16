"""参数扫描：把设计里的三个旋钮（快层权重、证据上限、换位阈值）扫出来，
看它们各自换来了什么、代价是什么。

运行：python3 proto/sweep.py [--seeds 1 2 3 4 5]
输出：proto/out/sweep.md
"""

from __future__ import annotations

import argparse
import statistics
import sys
from pathlib import Path
from typing import Dict, List, Sequence, Tuple

from engine import LearningStore, Policy, Ranker, RimeBaseline
from sim import DEFAULT_PHASES, EventResult, Runner, build_world, churn, summarize


def steady_churn(rs: Sequence[EventResult], skip: float = 0.4) -> float:
    """只统计学习稳定之后的抖动：丢掉每个 code 前 40% 的事件。"""
    keep = []
    n = len(rs)
    for i, r in enumerate(rs):
        if i >= n * skip:
            keep.append(r)
    return churn(keep)


def run_config(seeds: Sequence[int], **kw) -> Dict[str, float]:
    tops, ph4, churns, adapts = [], [], [], []
    for seed in seeds:
        world = build_world(seed)
        pol = Policy(**kw)
        r = Ranker(LearningStore(pol), pol)
        res = Runner(world, r, seed * 7919).run(DEFAULT_PHASES)
        tops.append(summarize(res)["top1"])
        ph4.append(summarize([x for x in res if x.phase == DEFAULT_PHASES[3].name])["top1"])
        # 只在前两个阶段衡量稳定性（后两个阶段本来就该变）
        churns.append(steady_churn([x for x in res if x.phase in (DEFAULT_PHASES[0].name, DEFAULT_PHASES[1].name)]))
        # 切到新作用域后稳定下来要多久
        seg = [x for x in res if x.phase == DEFAULT_PHASES[1].name]
        hits = 0
        adapt = None
        for i, x in enumerate(seg):
            hits += x.rank == 0
            if i >= 100:
                hits -= seg[i - 100].rank == 0
            if i >= 100 and hits / 100 >= 0.5:
                adapt = i + 1
                break
        adapts.append(adapt or len(seg))
    return {
        "top1": statistics.mean(tops),
        "phase4": statistics.mean(ph4),
        "churn": statistics.mean(churns),
        "adapt": statistics.mean(adapts),
    }


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--seeds", type=int, nargs="*", default=[1, 2, 3, 4, 5])
    args = ap.parse_args()

    rows: List[Tuple[str, Dict[str, float]]] = []
    for wf in (0.0, 0.35, 0.45, 0.60):
        for cap in (12.0, 24.0, 48.0):
            kw = dict(w_fast=wf, w_slow=1.0 - wf, max_evidence=cap, max_evidence_fast=min(4.0, cap))
            rows.append((f"快层={wf:.2f} 上限={cap:.0f}", run_config(args.seeds, **kw)))

    base = dict()
    for margin in (0.0, 0.18, 0.40, 0.80):
        kw = dict(switch_margin=margin)
        rows.append((f"换位阈值={margin:.2f}", run_config(args.seeds, **kw)))

    # Rime 与静态作参照
    for name, factory in (("Rime 现公式", lambda: RimeBaseline()),):
        tops, ph4, churns = [], [], []
        for seed in args.seeds:
            world = build_world(seed)
            res = Runner(world, factory(), seed * 7919).run(DEFAULT_PHASES)
            tops.append(summarize(res)["top1"])
            ph4.append(summarize([x for x in res if x.phase == DEFAULT_PHASES[3].name])["top1"])
            churns.append(steady_churn([x for x in res if x.phase in (DEFAULT_PHASES[0].name, DEFAULT_PHASES[1].name)]))
        rows.append(
            (name, {"top1": statistics.mean(tops), "phase4": statistics.mean(ph4), "churn": statistics.mean(churns), "adapt": float("nan")})
        )

    lines = [
        f"seeds={args.seeds}",
        f"{'配置':<22}{'整体首选':>9}{'同App换场景':>12}{'稳态抖动':>9}{'新作用域稳定(次)':>16}",
        "-" * 70,
    ]
    for name, m in rows:
        lines.append(
            f"{name:<22}{m['top1']*100:>8.1f}%{m['phase4']*100:>11.1f}%{m['churn']*100:>8.1f}%{m['adapt']:>16.0f}"
        )
    out = "\n".join(lines)
    print(out)
    p = Path(__file__).resolve().parent / "out"
    p.mkdir(parents=True, exist_ok=True)
    (p / "sweep.md").write_text(out + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
