"""上下文项的定向实验：当单字偏好在各候选间完全打平时，bigram 能不能救回来。

世界设定：每个 code 三个候选，静态权重与用户偏好都相等；
用户选哪个完全由「上一个词的搭配类别」决定（跟在前缀词后面 → 选对应候选）。
这种情况下单字统计学不到任何东西，只有上下文项能提供信息。

运行：python3 proto/context_case.py
"""

from __future__ import annotations

import math
import random
import statistics

from engine import Candidate, LearningStore, Policy, Ranker

CODES = [f"c{i:03d}" for i in range(40)]
CANDS = {c: [Candidate(f"{c}-{k}", c, math.log(1 / 3)) for k in range(3)] for c in CODES}


def run(use_context: bool, events: int = 4000, seed: int = 7):
    rng = random.Random(seed)
    pol = Policy(use_context=use_context)
    rk = Ranker(LearningStore(pol), pol)
    t = 1_700_000_000.0
    prev_kind = 0
    hits = 0
    warm = 0
    for i in range(events):
        t += 25.0
        code = rng.choice(CODES)
        target = CANDS[code][prev_kind]
        prev_text = f"w{prev_kind}"
        order = [s.cand.text for s in rk.rank(CANDS[code], t, prev_text, "app")]
        if i >= events // 2:  # 只看后半段，避开冷启动
            warm += 1
            hits += order[0] == target.text
        rk.on_commit(code, target.text, t, prev_text, "app")
        prev_kind = (prev_kind + 1) % 3
    return hits / warm


for ctx in (False, True):
    vals = [run(ctx, seed=s) for s in (7, 11, 13)]
    print(f"{'有上下文' if ctx else '无上下文'}: 后半段首选命中 {statistics.mean(vals)*100:5.1f}%")
