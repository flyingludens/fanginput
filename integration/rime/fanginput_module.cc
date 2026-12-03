// 插件注册：librime 用 RIME_REGISTER_MODULE 声明模块，
// 用 Registry 把组件名与实现绑上（librime-lua 的 src/modules.cc 是同构范例）。
//
// 配置侧只需要一行：engine/filters 里加 fanginput_ranker。

#include <rime/common.h>
#include <rime/registry.h>

#include "fanginput_filter.h"

using namespace rime;

static void rime_fanginput_initialize() {
  Registry& r = Registry::instance();
  r.Register("fanginput_ranker", new Component<FangInputFilter>);
}

static void rime_fanginput_finalize() {}

RIME_REGISTER_MODULE(fanginput)
