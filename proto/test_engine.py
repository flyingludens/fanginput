"""engine.py 的行为断言。运行：python3 proto/test_engine.py

这些断言对应 docs/04-原型设计.md 里承诺的性质，改实现时先跑这个。
"""

from __future__ import annotations

import math
import unittest

from engine import (
    Candidate,
    LearningStore,
    Policy,
    Ranker,
    RimeBaseline,
    StaticBaseline,
    _rime_formula_d,
    _rime_formula_p,
)

DAY = 86400.0
C3 = [
    Candidate("甲", "c", math.log(0.50)),
    Candidate("乙", "c", math.log(0.30)),
    Candidate("丙", "c", math.log(0.20)),
]


def order(ranker: Ranker, cands=C3, now=1000.0, prev=None, scope="app") -> list[str]:
    return [s.cand.text for s in ranker.rank(cands, now, prev, scope)]


class TestRanker(unittest.TestCase):
    def setUp(self) -> None:
        self.policy = Policy()
        self.ranker = Ranker(LearningStore(self.policy), self.policy)

    def test_no_evidence_keeps_static_order(self) -> None:
        self.assertEqual(order(self.ranker), ["甲", "乙", "丙"])

    def test_learning_reaches_top_in_two_picks(self) -> None:
        t = 1000.0
        for k in range(2):
            t += 30
            order(self.ranker)
            self.ranker.on_commit("c", "丙", t, None, "app")
        self.assertEqual(order(self.ranker, now=t + 1)[0], "丙")

    def test_scope_isolation(self) -> None:
        t = 1000.0
        for _ in range(6):
            t += 30
            self.ranker.on_commit("c", "丙", t, None, "work")
        self.assertEqual(order(self.ranker, now=t + 1, scope="work")[0], "丙")
        self.assertEqual(order(self.ranker, now=t + 1, scope="life"), ["甲", "乙", "丙"])

    def test_cap_covers_first_evidence_of_new_candidate(self) -> None:
        # 封顶是「总证据」的上限：同一 (scope, code) 下新候选的首个证据也必须计入总量。
        # regression：曾因 sums 漏记新条目，一个 code 的实际证据能超出 max_evidence。
        pol = Policy(max_evidence=24.0)
        rk = Ranker(LearningStore(pol), pol)
        t = 1000.0
        for _ in range(23):
            t += 30
            rk.on_commit("c", "甲", t, None, "app")
        rk.on_commit("c", "乙", t + 30, None, "app")
        rk.on_commit("c", "甲", t + 60, None, "app")
        total = sum(e.read(t + 61, pol.tau_user) for e in rk.store.slow.counts.values())
        self.assertLessEqual(total, 24.0 + 0.01)

    def test_decay_returns_to_static(self) -> None:
        t = 1000.0
        for _ in range(10):
            t += 30
            self.ranker.on_commit("c", "丙", t, None, "app")
        self.assertEqual(order(self.ranker, now=t + 1)[0], "丙")
        # 两个时间常数之后，个性化已经弱到让位给静态第一，但指数衰减只是渐近回退，
        # 所以「丙」还会压在「乙」上面；要彻底回到静态序需要几十个时间常数。
        self.assertEqual(order(self.ranker, now=t + 40 * DAY)[0], "甲")
        self.assertEqual(order(self.ranker, now=t + 400 * DAY), ["甲", "乙", "丙"])

    def test_reversal_reduces_evidence_when_enabled(self) -> None:
        # 默认关闭（实测负收益），但机制本身要能工作——开启后证据必须下降。
        pol = Policy(use_reversal=True)
        rk = Ranker(LearningStore(pol), pol)
        t = 1000.0
        rk.on_commit("c", "丙", t, None, "app")
        before = rk.store.slow.counts[("app", "c", "丙")].acc
        rk.on_delete_after_commit(t + 1.0)
        after = rk.store.slow.counts[("app", "c", "丙")].acc
        self.assertLess(after, before)

    def test_reversal_off_by_default(self) -> None:
        t = 1000.0
        self.ranker.on_commit("c", "丙", t, None, "app")
        before = self.ranker.store.slow.counts[("app", "c", "丙")].acc
        self.ranker.on_delete_after_commit(t + 1.0)
        self.assertEqual(self.ranker.store.slow.counts[("app", "c", "丙")].acc, before)

    def test_pin_ban_demote(self) -> None:
        st = self.ranker.store
        st.set_override("c", "丙", "pin")
        self.assertEqual(order(self.ranker)[0], "丙")
        st.set_override("c", "丙", None)
        st.set_override("c", "甲", "ban")
        self.assertNotIn("甲", order(self.ranker))
        st.set_override("c", "甲", None)
        st.set_override("c", "甲", "demote")
        self.assertEqual(order(self.ranker)[-1], "甲")

    def test_margin_blocks_tiny_advantage(self) -> None:
        pol = Policy(switch_margin=10.0)  # 阈值极大：任何挑战都翻不动
        rk = Ranker(LearningStore(pol), pol)
        t = 1000.0
        order(rk, now=t)
        rk.on_commit("c", "丙", t + 1, None, "app")
        self.assertEqual(order(rk, now=t + 2)[0], "甲")

    def test_context_speaks_only_when_unigram_ties(self) -> None:
        tie = [
            Candidate("一", "d", math.log(1 / 3)),
            Candidate("二", "d", math.log(1 / 3)),
            Candidate("三", "d", math.log(1 / 3)),
        ]
        pol = Policy()
        rk = Ranker(LearningStore(pol), pol)
        t = 2000.0
        for _ in range(10):
            t += 30
            rk.on_commit("d", "三", t, "上词", "app")
        self.assertEqual(order(rk, cands=tie, now=t + 1, prev="上词")[0], "三")

        # 单字证据已经一边倒时，上下文不再插嘴
        rk2 = Ranker(LearningStore(pol), pol)
        for _ in range(10):
            t += 30
            rk2.on_commit("c", "甲", t, "上词", "app")
        base = order(rk2, now=t + 1, prev=None)
        with_ctx = order(rk2, now=t + 1, prev="上词")
        self.assertEqual(base, with_ctx)


class TestRimeFormula(unittest.TestCase):
    """对照实现必须与 librime 的公式逐点一致，否则对照实验没有意义。"""

    def test_formula_d_matches_source(self) -> None:
        self.assertAlmostEqual(_rime_formula_d(0.0, 300.0, 1.0, 100.0), math.exp(-200 / 200.0))

    def test_formula_p_reference_points(self) -> None:
        # 单个词、tick=1000、只上屏一次：p = 0.5*1/kM
        km = 1 / (1 - math.exp(-0.005))
        self.assertAlmostEqual(_rime_formula_p(0.0, 1 / 1000, 1000.0, 1.0), 0.5 / km, places=9)

    def test_rime_needs_about_133_picks(self) -> None:
        rk = RimeBaseline()
        for _ in range(133):
            rk.rank(C3, 0.0)
            rk.on_commit("c", "丙", 0.0)
        w = rk.weight("c", "丙", C3[2].static_logp)
        self.assertLess(w, math.log(0.50))  # 仍压不过静态第一
        self.assertGreater(w, C3[2].static_logp)

    def test_static_baseline_never_moves(self) -> None:
        st = StaticBaseline()
        for _ in range(50):
            st.on_commit("c", "丙", 0.0)
        self.assertEqual([s.cand.text for s in st.rank(C3)], ["甲", "乙", "丙"])


if __name__ == "__main__":
    unittest.main(verbosity=2)
