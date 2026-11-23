# best-input 组件清点（当前）

日期：2026-11-23
判据：按 STYLE_SPEC「在不在库里」——在 fang-material-style 库里的是**资产**，在 best-input 项目里的是**项目局部**。

> 设置页与模型编辑窗已从 SwiftUI 自绘改为 **WKWebView + Web 组件**；历史上那批 `M3*` SwiftUI/AppKit 自绘控件（`M3Button` / `M3Switch` / `M3TextField` / `M3Dropdown` / `GroupCard` / `ToggleRow` / `SelectTrigger` …，原 `SettingsView.swift` / `EditorSheet.swift` / `ModelConfigView.swift`）**已整体删除**，对应文件已不存在。

## 一、库资产：`<fd-*>` 缺口组件（fang-material-style `src/fd/`，10 个）

官方 `md-*` 已实现的（button / text-field / switch / select / dialog / list / menu / tabs / icon-button …）**不包装、直接用**；下面只列官方没有、由本库补的通用件：

| 元素 | 是什么 |
|---|---|
| `<fd-segmented>` | 分段按钮 |
| `<fd-drawer>` | 右侧抽屉（side sheet） |
| `<fd-appbar>` | 顶部标题行（top app bar） |
| `<fd-statusbar>` | 底部状态条 |
| `<fd-card>` | 分组卡片 |
| `<fd-section>` | 分区容器 |
| `<fd-row>` | 设置行 / 标签 + 控件 |
| `<fd-actions>` | 动作行（按钮组） |
| `<fd-note>` | 空状态 / 说明块 |
| `<fd-state>` | 探活状态点 |

这些是**跨项目资产**，与官方 `md-*` 同级，进 fang-material-style 库。

## 二、best-input 设计层文件（`mac/Sources/Material/`，6 个）

| 文件 | 性质 | 角色 |
|---|---|---|
| `MdTokens.swift` | 生成 | MD 令牌 `MD.*`（Color/Typescale/Shape/Component/Spacing/State） |
| `FangLayout.swift` | 生成 | 布局令牌 `Fang.Layout.*` |
| `SwiftUIThemeFonts.swift` | 生成 | SwiftUI 字号固定预设（7 档） |
| `AppKitTheme.swift` | 手写 | AppKit 门面：Density / Metrics / Semantic / 字号转换器 / `ThemeAccent` |
| `SwiftUITheme.swift` | 手写 | SwiftUI 门面：Color / Font / Layout |
| `MaterialControls.swift` | 手写 | AppKit 原语，现仅 `MdUI.hairline()`（发丝分隔线） |

## 三、原生 AppKit（项目局部）

- **`MaterialControls.swift`**：只剩 `MdUI.hairline()`。历史上的 `M3Switch` / `M3TextField` / `M3ListRow` / `M3Dropdown` 等 MD 观感控件已删除（设置页转 Web 后成死代码）。
- **业务面板**（用 `Md.*` / `AppKitTheme` / `MdUI.hairline` 拼装，属项目业务，不是通用组件）：
  - `CandidatePanel.swift` — 候选窗（`NSPanel`），候选行、编码提示、发丝分隔线。
  - `PolishPanel.swift` — 润色浮层（`NSPanel`）。
  - `ModelEditorWindow.swift` — 模型编辑窗，内嵌 `WKWebView` 承载 Web 表单。
- 其余（`InputController`、`HotKey`、`PolishEngine` 等）是输入法业务逻辑，非样式组件。

## 四、Web 设置页 / 模型窗（WKWebView，项目局部）

- **宿主**：`SettingsWebView.swift` / `ModelEditorWindow.swift`（`WKWebView` + `WKScriptMessageHandler` 消息桥）。
- **页面**：`mac/web/fang-app.js` + `index.html`。用**官方 `md-*`**（`md-outlined-text-field` / `md-switch` / `md-filled-button` / `md-text-button` / `md-icon-button` / `md-icon` / `md-outlined-select` / `md-filled-select` 等）搭控件，用**库的 `fd-*` 布局组件/类**（`fd-row` / `fd-sidebar` / `fd-card` / `fd-detail-*` / `fd-select` 等）搭骨架与行。
- 页面内容（输入/模型/词库/关于等 pane）是业务数据，留项目。

## 五、边界说明

- 通用缺口件进库 `<fd-*>`（跨项目复用）；best-input 的业务面板、页面内容留项目。
- 原生（AppKit/SwiftUI）与 Web 两套实现语义对齐、实现独立（平台不同），不互相 import。
- 官方组件只经 `md-*` 消费，不重复造；自创件一律 `fd-*` / `--fd-*`，不与官方命名混用。
