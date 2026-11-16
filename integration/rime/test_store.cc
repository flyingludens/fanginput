// C++ 核心的行为冒烟测试：与 proto/test_engine.py 的关键断言对齐
#include <cassert>
#include <cmath>
#include <cstdio>
#include <string>
#include <vector>
#include "bestinput_store.h"

using rime::BestInputStore;

static std::vector<size_t> Ranked(const std::vector<double>& s) {
  std::vector<size_t> idx(s.size());
  for (size_t i = 0; i < s.size(); ++i) idx[i] = i;
  std::stable_sort(idx.begin(), idx.end(), [&](size_t a, size_t b) { return s[a] > s[b]; });
  return idx;
}

int main() {
  const std::vector<std::string> texts = {"甲", "乙", "丙"};
  const std::vector<double> static_logp = {std::log(0.5), std::log(0.3), std::log(0.2)};

  // 1) 没有证据时，排序与静态同序
  {
    BestInputStore st;
    auto s = st.ScoreAll("app", "c", texts, static_logp, "", 1000.0);
    auto order = Ranked(s);
    assert(order[0] == 0 && order[1] == 1 && order[2] == 2);
  }

  // 2) 两次上屏把第三位顶到首位
  {
    BestInputStore st;
    double t = 1000.0;
    st.ObserveCommit("app", "c", "丙", "", t);
    st.ObserveCommit("app", "c", "丙", "", t + 30);
    auto s = st.ScoreAll("app", "c", texts, static_logp, "", t + 31);
    auto order = Ranked(s);
    printf("两次上屏后首位: %s\n", texts[order[0]].c_str());
    assert(order[0] == 2);
  }

  // 3) 作用域隔离
  {
    BestInputStore st;
    double t = 1000.0;
    for (int i = 0; i < 5; ++i) st.ObserveCommit("work", "c", "丙", "", t + i * 30);
    auto a = Ranked(st.ScoreAll("work", "c", texts, static_logp, "", t + 200));
    auto b = Ranked(st.ScoreAll("life", "c", texts, static_logp, "", t + 200));
    assert(a[0] == 2);
    assert(b[0] == 0);
  }

  // 4) 长间隔衰减后让位给静态第一
  {
    BestInputStore st;
    double t = 1000.0;
    for (int i = 0; i < 10; ++i) st.ObserveCommit("app", "c", "丙", "", t + i * 30);
    const double day = 86400.0;
    auto s = st.ScoreAll("app", "c", texts, static_logp, "", t + 40 * day);
    assert(Ranked(s)[0] == 0);
    printf("40 天后首位: %s\n", texts[Ranked(s)[0]].c_str());
  }

  // 5) pin / ban
  {
    BestInputStore st;
    st.SetOverride("c", "丙", BestInputStore::Override::kPin);
    auto s = st.ScoreAll("app", "c", texts, static_logp, "", 1000.0);
    assert(Ranked(s)[0] == 2);
    st.SetOverride("c", "丙", BestInputStore::Override::kNone);
    st.SetOverride("c", "甲", BestInputStore::Override::kBan);
    s = st.ScoreAll("app", "c", texts, static_logp, "", 1000.0);
    assert(Ranked(s)[0] == 1);
  }

  // 6) 回删信号降低证据
  {
    BestInputStore st;
    double t = 1000.0;
    st.ObserveCommit("app", "c", "丙", "", t);
    auto before = st.ScoreAll("app", "c", texts, static_logp, "", t + 1)[2];
    st.ObserveReversal("app", "c", "丙", t + 2);
    auto after = st.ScoreAll("app", "c", texts, static_logp, "", t + 3)[2];
    assert(after < before);
    printf("回删前 %.3f → 回删后 %.3f\n", before, after);
  }

  printf("C++ 核心 6 条断言全部通过\n");
  return 0;
}
