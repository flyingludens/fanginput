#include "core/TextUtil.h"

#include <algorithm>
#include <cstring>
#include <vector>

namespace fang {
namespace {
struct Punct { const char* from; const char* to; };

// 常见全角标点 → 半角。UTF-8 多字节直接按字节序列匹配替换。
const Punct kPuncts[] = {
    {"\xEF\xBC\x8C", ","},   // ，
    {"\xE3\x80\x82", "."},   // 。
    {"\xEF\xBC\x81", "!"},   // ！
    {"\xEF\xBC\x9F", "?"},   // ？
    {"\xEF\xBC\x9B", ";"},   // ；
    {"\xEF\xBC\x9A", ":"},   // ：
    {"\xE3\x80\x81", ","},   // 、
    {"\xEF\xBC\x88", "("},   // （
    {"\xEF\xBC\x89", ")"},   // ）
    {"\xE3\x80\x90", "["},   // 【
    {"\xE3\x80\x91", "]"},   // 】
    {"\xE3\x80\x8A", "<"},   // 《
    {"\xE3\x80\x8B", ">"},   // 》
    {"\xE2\x80\x9C", "\""},  // “
    {"\xE2\x80\x9D", "\""},  // ”
    {"\xE2\x80\x98", "'"},   // ‘
    {"\xE2\x80\x99", "'"},   // ’
    {"\xE2\x80\xA6", "..."}, // …
    {"\xE2\x80\x94", "-"},   // —
    {"\xEF\xBD\x9E", "~"},   // ～
};
}  // namespace

std::string HalfWidthPunctuation(const std::string& utf8) {
  std::string out;
  out.reserve(utf8.size());
  size_t i = 0;
  while (i < utf8.size()) {
    bool matched = false;
    for (const auto& p : kPuncts) {
      size_t n = std::strlen(p.from);
      if (utf8.compare(i, n, p.from) == 0) {
        out += p.to;
        i += n;
        matched = true;
        break;
      }
    }
    if (!matched) out.push_back(utf8[i++]);
  }
  return out;
}

int DigitPickIndex(int n, int candidateCount, bool expanded, int highlight, int columns) {
  if (candidateCount <= 0) return -1;         // Pass
  columns = std::max(1, columns);
  if (n > columns) return -1;                 // Pass
  int rowStart = expanded ? (highlight / columns) * columns : 0;
  int idx = rowStart + n - 1;
  return idx < candidateCount ? idx : -2;     // -2 表示 Swallow（越界的当前行数字）
}

DigitAction DigitActionFor(int n, int candidateCount, bool expanded, int highlight, int columns) {
  int idx = DigitPickIndex(n, candidateCount, expanded, highlight, columns);
  if (idx >= 0) return DigitAction::Pick;
  if (idx == -2) return DigitAction::Swallow;
  return DigitAction::Pass;
}

}  // namespace fang
