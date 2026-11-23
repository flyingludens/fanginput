#include "core/Keysym.h"

namespace fang {
namespace {
// 标准 Windows VK 数值（不引 windows.h，保证 mac 上可编译/单测）
constexpr int VK_BACK = 0x08, VK_TAB = 0x09, VK_RETURN = 0x0D, VK_ESCAPE = 0x1B;
constexpr int VK_SPACE = 0x20;
constexpr int VK_LEFT = 0x25, VK_UP = 0x26, VK_RIGHT = 0x27, VK_DOWN = 0x28;
constexpr int VK_0 = 0x30, VK_9 = 0x39;
constexpr int VK_A = 0x41, VK_Z = 0x5A;
constexpr int VK_OEM_1 = 0xBA, VK_OEM_PLUS = 0xBB, VK_OEM_COMMA = 0xBC, VK_OEM_MINUS = 0xBD;
constexpr int VK_OEM_PERIOD = 0xBE, VK_OEM_2 = 0xBF, VK_OEM_3 = 0xC0;
constexpr int VK_OEM_4 = 0xDB, VK_OEM_5 = 0xDC, VK_OEM_6 = 0xDD, VK_OEM_7 = 0xDE;

// X11 keysym 里非打印键
constexpr uint32_t XK_BackSpace = 0xFF08, XK_Tab = 0xFF09, XK_Return = 0xFF0D, XK_Escape = 0xFF1B;
constexpr uint32_t XK_Left = 0xFF51, XK_Up = 0xFF52, XK_Right = 0xFF53, XK_Down = 0xFF54;
}  // namespace

uint32_t VkToKeysym(int vk, bool shift) {
  // 字母：拼音输入统一给小写 keysym（大写由英文直通/上屏处理）
  if (vk >= VK_A && vk <= VK_Z) return static_cast<uint32_t>('a' + (vk - VK_A));
  // 数字（shift 后为上排符号）
  if (vk >= VK_0 && vk <= VK_9) {
    static const char* shifted = ")!@#$%^&*(";
    int n = vk - VK_0;
    return shift ? static_cast<uint32_t>(shifted[n]) : static_cast<uint32_t>('0' + n);
  }
  switch (vk) {
    case VK_SPACE: return ' ';
    case VK_BACK: return XK_BackSpace;
    case VK_TAB: return XK_Tab;
    case VK_RETURN: return XK_Return;
    case VK_ESCAPE: return XK_Escape;
    case VK_LEFT: return XK_Left;
    case VK_UP: return XK_Up;
    case VK_RIGHT: return XK_Right;
    case VK_DOWN: return XK_Down;
    // 标点（未 shift / shift）
    case VK_OEM_1: return shift ? ':' : ';';
    case VK_OEM_PLUS: return shift ? '+' : '=';
    case VK_OEM_COMMA: return shift ? '<' : ',';
    case VK_OEM_MINUS: return shift ? '_' : '-';
    case VK_OEM_PERIOD: return shift ? '>' : '.';
    case VK_OEM_2: return shift ? '?' : '/';
    case VK_OEM_3: return shift ? '~' : '`';
    case VK_OEM_4: return shift ? '{' : '[';
    case VK_OEM_5: return shift ? '|' : '\\';
    case VK_OEM_6: return shift ? '}' : ']';
    case VK_OEM_7: return shift ? '"' : '\'';
    default: return 0;
  }
}

}  // namespace fang
