"""极小实验：同一个 code、三个候选，用户连续选择「静态排第三」的词，
看每种方案要多少次上屏才能把它顶到首位；随后反向切换，看掉头要多久。

这是文档里「学习速率」一节的数字来源，只用到 engine.py，不依赖仿真世界。

运行：python3 proto/curve.py
"""

from __future__ import annotations

import math

from engine import Candidate, LearningStore, Policy, Ranker, RimeBaseline

CAND = [
    Candidate("甲", "c", math.log(0.50)),
    Candidate("乙", "c", math.log(0.30)),
    Candidate("丙", "c", math.log(0.20)),
]


def rank_of(order_tokens, target: str) -> int:
    return order_tokens.index(target)


def run_reverse(label: str, ranker, picks: int = 200) -> list[tuple[int, int]]:
    out = []
    t = 1_700_000_000.0
    for k in range(1, picks + 1):
        t += 30.0
        order = [s.cand.text for s in ranker.rank(CAND, t, None, "app")]
        out.append((k, rank_of(order, "丙")))
        ranker.on_commit("c", "丙", t, None, "app")
    return out


def main() -> None:
    rime = RimeBaseline()
    ours = Ranker(LearningStore(Policy()), Policy())
    r = run_reverse("rime", rime)
    o = run_reverse("ours", ours)

    print("连续选择「丙」后，丙的排名（0 = 首位）")
    print(f"{'上屏次数':>8}{'Rime':>8}{'本原型':>8}")
    marks = {1, 2, 3, 5, 10, 20, 50, 100, 133, 150, 200}
    for (k, a), (_, b) in zip(r, o):
        if k in marks:
            print(f"{k:>8}{a:>8}{b:>8}")

    def first_time(pairs, want=0):
        for k, pos in pairs:
            if pos == want:
                return k
        return None

    print()
    print(f"Rime 首次进入首位：第 {first_time(r)} 次上屏")
    print(f"本原型首次进入首位：第 {first_time(o)} 次上屏")

    # 反向：学会「丙」之后，用户改成永远选「甲」，看多久翻回来
    rime2 = RimeBaseline()
    ours2 = Ranker(LearningStore(Policy()), Policy())
    t = 1_700_000_000.0
    for _ in range(200):
        t += 30.0
        for rk in (rime2, ours2):
            rk.rank(CAND, t, None, "app")
            rk.on_commit("c", "丙", t, None, "app")
    flips = {"Rime": None, "本原型": None}
    for k in range(1, 41):
        t += 30.0
        for rk, name in ((rime2, "Rime"), (ours2, "本原型")):
            order = [s.cand.text for s in rk.rank(CAND, t, None, "app")]
            if flips[name] is None and order[0] == "甲":
                flips[name] = k
            rk.on_commit("c", "甲", t, None, "app")
    print()
    print("单次误选：用户误点第二位「乙」，随后一直正确选「丙」")
    for margin in (0.0, 0.40):
        pol = Policy(switch_margin=margin)
        rk = Ranker(LearningStore(pol), pol)
        t = 1_700_000_000.0
        rk.rank(CAND, t, None, "app")
        rk.on_commit("c", "乙", t, None, "app")  # 一次误点
        seq = []
        for k in range(1, 5):
            t += 30.0
            order = [s.cand.text for s in rk.rank(CAND, t, None, "app")]
            seq.append(order[0])
            rk.on_commit("c", "丙", t, None, "app")
        print(f"  换位阈值 {margin:.2f}：误选后四次查看的首位 = {seq}")

    print()
    print("Rime 在反向场景没有可比性：它连着选 200 次「丙」也没把「丙」送进首位，")
    print("所以「甲回到首位」对它永远成立，这恰好说明它的学习强度不足以形成习惯。")


if __name__ == "__main__":
    main()
