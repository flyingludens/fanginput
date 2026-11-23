// 跨平台核心单测：可在 mac / Windows 上同样编译运行。
#include <cstdint>
#include <cstdio>
#include <string>

#include "core/Keysym.h"
#include "core/TextUtil.h"

static int g_fail = 0;
#define CHECK(cond, msg)                                                    \
  do {                                                                      \
    if (!(cond)) {                                                          \
      std::printf("FAIL  %s\n", msg);                                       \
      ++g_fail;                                                             \
    } else {                                                                \
      std::printf("PASS  %s\n", msg);                                       \
    }                                                                       \
  } while (0)

int main() {
  using namespace fang;

  // 半角标点
  CHECK(HalfWidthPunctuation("你好，世界！") == "你好,世界!", "半角标点：，！→ ,!");
  CHECK(HalfWidthPunctuation("（测试）：") == "(测试):", "半角标点：（）：→ ():");
  CHECK(HalfWidthPunctuation("abc") == "abc", "半角标点：无全角不改动");

  // 数字键策略
  CHECK(DigitActionFor(1, 0, false, 0, 6) == DigitAction::Pass, "无候选→Pass");
  CHECK(DigitPickIndex(1, 3, false, 0, 6) == 0, "折叠 n=1 → 选 idx0");
  CHECK(DigitPickIndex(3, 3, false, 0, 6) == 2, "折叠 n=3 → 选 idx2");
  CHECK(DigitActionFor(4, 3, false, 0, 6) == DigitAction::Swallow, "折叠 n=4 越界→Swallow");
  CHECK(DigitActionFor(7, 10, false, 0, 6) == DigitAction::Pass, "n>columns → Pass(声调)");
  CHECK(DigitPickIndex(1, 10, true, 6, 6) == 6, "展开 highlight=6 n=1 → 选下一行 idx6");
  CHECK(DigitActionFor(5, 10, true, 6, 6) == DigitAction::Swallow, "展开 idx 越界→Swallow");

  // keysym 映射
  CHECK(VkToKeysym(0x41, false) == static_cast<uint32_t>('a'), "VK_A → 'a'");
  CHECK(VkToKeysym(0x31, true) == static_cast<uint32_t>('!'), "VK_1 shift → '!'");
  CHECK(VkToKeysym(0x08, false) == 0xFF08u, "VK_BACK → XK_BackSpace");
  CHECK(VkToKeysym(0x70, false) == 0u, "VK_F1(未映射) → 0");

  if (g_fail == 0) {
    std::printf("\n核心单测全部通过\n");
    return 0;
  }
  std::printf("\n核心单测失败：%d\n", g_fail);
  return 1;
}
