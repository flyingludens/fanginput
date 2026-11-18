# best-input 项目规则

本项目的样式唯一真源是 **fang-material-style**（M3 官方底座 + 朱红主题配色）。

## 样式来源

- **Web 设置页 / 模型配置窗**：`WKWebView` 加载 `mac/Resources/web/`，内容由 `~/Projects/fang-material-style/dist` 构建拷贝而来（见 `mac/build.sh`）。改 Web 样式在 fang-material-style 里改，重跑它的 build-web-bundle，再重编本项目——不在本仓直接改 dist 产物。
- **SwiftUI / AppKit 层**：`mac/Sources/Material/` 下手写的 M3 移植层（SwiftUI 没有官方 M3 实现）。`M3Tokens.swift` 由 fang-material-style 的 `gen-m3-tokens.mjs` 从官方源生成，**勿手改**；`Theme.swift` / `FangStyle.swift` 是本项目的定制层，每个定值要带「是什么、为什么官方没有」的注释。

## 强制性规范

改任何样式前读 `~/Projects/fang-material-style/STYLE_SPEC.md`——M3 总则 + 通用纪律（一处定义、库不认识宿主、弹层只用官方件、自造件登记、写完跑检查）逐条遵守。在库内还是本项目里改，规范同一份。

## 验证

改完样式跑样式库的全量检查（它会扫到本项目的 Swift 源码）：

```bash
cd ~/Projects/fang-material-style && npm run check
```

- `check:swift` — M3Tokens.swift 与官方源一致、定制层定值有说明、业务代码无未登记裸值。定位本项目源码失败时用 `BEST_INPUT_SOURCES=~/Documents/Projects/best-input/mac/Sources` 指定。
- `check:style` — Web 产物遵守 STYLE_SPEC，规则数只增不减。

Swift 侧确实要写死一个令牌里没有的值，先在 `~/Projects/fang-material-style/tools/swift-token-registry.mjs` 登记理由，再写代码——不绕过检查。

## 边界

- 不手改生成的 `M3Tokens.swift`、不直接改 `Resources/web/` 里的 dist 产物。
- 不混用 fang-style（旧克制型系统）与 fang-material-style（M3 底座）的控件实现；本项目当前统一走 M3 底座。
