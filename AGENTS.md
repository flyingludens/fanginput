# fang-input 项目规则

本项目的样式唯一真源是 **fang-material-style**（MD 官方底座 + 朱红主题配色）。

## 样式来源

- **Web 设置页 / 模型配置窗**：`WKWebView` 加载 app 内 `Contents/Resources/web/`，内容来自**本仓 `mac/web/`**（`mac/build.sh` 拷贝）。按"官方 md- / 自创 fang-"分工：`md-runtime.js`（官方组件注册）、`fang-runtime.js`（fang 主题+布局令牌注入）为构建产物，由 `fang-material-style` 的 `tools/build-web-bundle.mjs` 生成；`md-styles.css`（官方组件覆盖层）、`fang-styles.css`（自创样式层）、`fang-app.js`、`index.html`、`fang-icon.png` 是手维护源码，直接改 `mac/web/`。
- **SwiftUI / AppKit 层**：`mac/Sources/Material/` 下手写的 MD 移植层（SwiftUI 没有官方 MD 实现）。`MdTokens.swift` 由 fang-material-style 的 `gen-swift-tokens.mjs` 从官方源生成，**勿手改**；`SwiftUITheme.swift` / `AppKitTheme.swift` 是本项目的定制层，每个定值要带「是什么、为什么官方没有」的注释。

## 强制性规范

改任何样式前读 `~/Projects/fang-material-style/STYLE_SPEC.md`——MD 总则 + 通用纪律（一处定义、库不认识宿主、弹层只用官方件、自造件登记、写完跑检查）逐条遵守。在库内还是本项目里改，规范同一份。

## 验证

改完样式跑样式库的全量检查（它会扫到本项目的 Swift 源码）：

```bash
cd ~/Projects/fang-material-style && npm run check
```

- `check:swift` — MdTokens.swift 与官方源一致、定制层定值有说明、业务代码无未登记裸值。定位本项目源码失败时用 `BEST_INPUT_SOURCES=~/Documents/Projects/best-input/mac/Sources` 指定。
- `check:style` — Web 产物遵守 STYLE_SPEC，规则数只增不减。

Swift 侧确实要写死一个令牌里没有的值，先在 `~/Projects/fang-material-style/tools/swift-token-registry.mjs` 登记理由，再写代码——不绕过检查。

## 边界

- 不手改生成的 `MdTokens.swift`、不直接改 `Resources/web/` 里的 dist 产物。
- 不混用 fang-style（旧克制型系统）与 fang-material-style（MD 底座）的控件实现；本项目当前统一走 MD 底座。
