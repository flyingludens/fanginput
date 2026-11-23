#pragma once
#include <cstdint>

namespace fang {

// Windows 虚拟键码（VK_*）→ X11 keysym（librime 的 rime_process_key 吃 XK_ keysym）。
// 无法映射返回 0（调用方应把该键交还宿主）。
// shift 用于把标点/数字映射到 shift 后的字符。
uint32_t VkToKeysym(int vk, bool shift);

}  // namespace fang
