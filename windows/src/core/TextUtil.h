#pragma once
#include <string>

namespace fang {

// 上屏时把全角标点换成半角（对齐 mac 的 halfWidthPunctuation）。
std::string HalfWidthPunctuation(const std::string& utf8);

// 数字键策略（对齐 mac digitAction）：
//   有候选时，仅当前行的 1..columns 参与选词；n<=columns 且落点存在→Pick，越界→Swallow；
//   超出 columns 或没有候选→Pass（交引擎打声调/普通字符）。
enum class DigitAction { Pick, Swallow, Pass };
DigitAction DigitActionFor(int n, int candidateCount, bool expanded, int highlight, int columns);

// 若为 Pick，返回要选的全局下标；否则 -1。
int DigitPickIndex(int n, int candidateCount, bool expanded, int highlight, int columns);

}  // namespace fang
