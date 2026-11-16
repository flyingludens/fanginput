// 插件注册：librime 用 RIME_REGISTER_MODULE 声明模块，
// 用 Registry 把组件名与实现绑上（librime-lua 的 src/modules.cc 是同构范例）。
//
// 配置侧只需要一行：engine/filters 里加 bestinput_ranker。

#include <rime/common.h>
#include <rime/registry.h>

#include "bestinput_filter.h"

using namespace rime;

static void rime_bestinput_initialize() {
  Registry& r = Registry::instance();
  r.Register("bestinput_ranker", new Component<BestInputFilter>);
}

static void rime_bestinput_finalize() {}

RIME_REGISTER_MODULE(bestinput)
