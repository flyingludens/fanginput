# 05 · Windows 移植方案 + 目录/接口设计（fang-input）

> 本轮只做**方案与接口设计**，不落实现代码。目标：在 Windows 上做一个**全新平台壳**，
> 复用能复用的（librime 引擎、`mac/web` 设置页），重写不能复用的（输入法外壳、候选窗、设置宿主）。
>
> 关键约束：现有 `mac/`（Swift + InputMethodKit）、`ios/`（扩展）代码**无法在 Windows 运行**。
> 我在 macOS 环境、无 MSVC/Windows SDK，**不能在此编译/运行验证 Windows 产物**；下文给出可在 Windows 侧编译验证的工程结构。

---

## 0. 范围与平台
- 目标系统：Windows 10 1809+ / Windows 11，x64（后续可加 arm64）。
- 输入框架：**TSF（Text Services Framework）**——现代 Windows 输入法首选，可进 Win10/11 语言栏、与系统组合/候选生态协作。
- 引擎：**复用 librime**（与 mac/iOS 同源，读同一套 Rime 方案与词库）。
- 设置页：**复用 `mac/web/`** 那一套 HTML/JS/CSS，Windows 用 **WebView2** 承载，注入一个 shim 让现有 `app.js` 不改一行即可工作。
- MVP 定义：能注册到语言栏、切换中/英、打拼音出候选、选词/翻页上屏、打开设置并保存偏好。

## 1. 复用矩阵（哪些搬，哪些重写）
| 资产 | 处理 | 说明 |
|---|---|---|
| librime（`rime_api.h`） | **复用** | 跨平台 C API；Windows 侧用 MSVC 编译或用 vcpkg 提供 |
| Rime 方案/词库（`%APPDATA%\Rime`） | **复用** | 与 mac 的 `~/Library/Rime` 同格式，用户自备方案 |
| `mac/web/`（md-runtime.js / fang-runtime.js / md-styles.css / fang-styles.css / fang-app.js / fang-icon.png / index.html） | **复用** | 设置页 UI；WebView2 加载 + 桥接 shim |
| `Mac/Sources/InputController.swift`（候选/翻页/数字选词/中英切换逻辑） | **移植参考** | 逻辑照搬成 C++，接口层换成 TSF |
| `RimeBridge.mm`（librime 封装） | **移植参考** | 写成 `RimeEngine`（C++），接口语义保持一致 |
| `CandidatePanel.swift`（原生候选窗 UI） | **重写** | Windows 用分层窗口（Layered Window）+ Direct2D/GDI 画候选 |
| `SettingsWebView.swift`（WKWebView 宿主 + 消息桥） | **重写** | Windows 用 WebView2 宿主 exe；**保持同一套 cmd 协议** |
| `Prefs`（UserDefaults） | **重写** | Windows 用 `%APPDATA%\fang-input\config.json`（键名与 mac 完全一致） |
| 全局热键（Carbon） | **重写** | 用 `RegisterHotKey`（润色热键）|
| 润色/大模型、词库下载 | **二期** | 依赖网络与模型；MVP 不含 |

## 2. 总体架构
```
┌─────────────────────────────┐        ┌───────────────────────────────┐
│ 宿主应用 (Notepad/Edge/Word) │        │ SettingsHost.exe (WebView2)    │
│  ┌───────────────────────┐  │        │  ┌─────────────────────────┐   │
│  │ fang-input TSF DLL     │  │        │  │ WebView2 加载 mac/web    │   │
│  │  · TextService(COM)    │  │        │  │  · fang-app.js / md-styles.css / fang-styles.css / …   │   │
│  │  · KeyEventSink        │  │        │  │  · webkit shim → postMsg │   │
│  │  · Composition/Edit    │  │        │  └───────────┬─────────────┘   │
│  │  · RimeEngine(librime) │  │        │              │ cmd 协议         │
│  │  · CandidateWindow     │  │        │              写 Prefs / 触发部署 │
│  └───────────┬───────────┘  │        └──────────────┼───────────────┘
│              │ processKey                       │ 共享
└──────────────┼──────────────────────────────────┼──────────────────
               ▼                                   ▼
        librime（每宿主进程一个 session）    %APPDATA%\fang-input\config.json
                                             %APPDATA%\Rime（方案/词库）
```
**关键差异（与 mac 最大不同）**：mac 的输入法本体是**单一 IMK 进程**；TSF DLL 会被**加载进每一个宿主应用进程**。因此：
- 每个宿主进程各有一个 rime session（共享同一份 userdb，需文件锁/或后续做“共享引擎服务”）。
- “设置改完要重载/部署”要跨进程生效：设置进程改 `config.json` 后，IME 在下次激活/每次按键前按 mtime 重读 Prefs；部署（改 schema/词库）由设置进程调用 `rime_deployer`，各宿主进程在检测到部署产物 mtime 变化后重建 session。
- （可选二期）做**共享引擎服务**（单独进程托管 session + 命名管道 IPC），以避免每进程重复载入词典的内存开销；MVP 先“每进程一个 session”以降低复杂度。

## 3. `windows/` 目录与文件规划
```
windows/
├─ CMakeLists.txt                # 顶层：TSF DLL + SettingsHost.exe + 公共库
├─ README.md                     # 构建/注册/安装/调试步骤（Windows 侧）
├─ third_party/
│  └─ librime/                   # 由 vcpkg 或源码构建（不重复提交 mac 的 dylib/a）
├─ src/
│  ├─ core/                       # 跨进程共享的“纯逻辑”层（无 UI、无 TSF）
│  │  ├─ Prefs.h/.cpp             # 读写 config.json，键名与 mac 一致
│  │  ├─ Paths.h/.cpp             # %APPDATA%\fang-input、%APPDATA%\Rime
│  │  ├─ Keysym.h/.cpp            # VK → X11 keysym 映射（rime 需要 keysym）
│  │  └─ TextUtil.h/.cpp          # 半角标点转换、数字键策略（照搬 mac 纯函数）
│  ├─ engine/
│  │  ├─ RimeEngine.h/.cpp        # 封装 rime_api（见 §4.1）
│  │  └─ RimeSession.cpp
│  ├─ tsf/                        # TSF 文本服务（COM）
│  │  ├─ dllmain.cpp
│  │  ├─ ClassFactory.h/.cpp
│  │  ├─ TextService.h/.cpp       # ITfTextInputProcessorEx / ThreadMgrEventSink / KeyEventSink / CompositionSink
│  │  ├─ EditSession.h/.cpp       # ITfEditSession：组合串/上屏都在编辑会话里做
│  │  ├─ DisplayAttribute.h/.cpp  # ITfDisplayAttributeProvider（预编辑下划线/颜色）
│  │  ├─ Register.cpp             # 注册/反注册 TSF（CLSID/LangID/Profile/Category）
│  │  └─ fang-input.def
│  ├─ ui/
│  │  ├─ CandidateWindow.h/.cpp   # 分层窗口候选条（见 §4.3）
│  │  └─ Theme.h/.cpp             # 主题色/令牌（对应 mac 的 FangStyle/Theme）
│  └─ host/
│     ├─ SettingsHostMain.cpp     # WebView2 宿主：加载 ../../mac/web
│     ├─ WebView2Bridge.h/.cpp    # JS↔C++ 消息桥，实现与 mac 相同的 cmd 协议（见 §4.4）
│     └─ resource.rc / app.manifest
├─ shell/
│  ├─ build.ps1                   # cmake -G "Visual Studio 17 2022" + 构建
│  ├─ register.ps1                # regsvr32 / TSF 注册 + 语言栏启用
│  ├─ unregister.ps1
│  └─ install.ps1                 # 拷贝到 %LOCALAPPDATA%\fang-input + 注册 + 启动设置宿主
├─ assets/
│  ├─ icon.ico / icon.png
│  └─ fang-input.rgs (可选 resource)
└─ tests/
   ├─ core_tests.cpp             # 纯函数（数字键、半角标点、keysym 映射）单测
   └─ prefs_tests.cpp            # Prefs 读写/默认/坏值回落
```
> `mac/web/` 仍作为设置页唯一源码；Windows 打包时把 `mac/web/` 目录一并拷到 `SettingsHost.exe` 旁（或资源里），WebView2 用 `SetVirtualHostNameToFolderMapping("app.local", "../web")` 加载。

## 4. 关键接口设计

### 4.1 引擎层 `RimeEngine`（照 `RimeBridge` 语义，C++）
```cpp
class RimeEngine {
public:
  static RimeEngine& Instance();
  bool Setup();                          // rime setup + create session；失败返回 false
  void Shutdown();
  bool Ready() const;

  // 与 mac -processKey:modifiers: 等价：keysym 为 X11 keysym（超 16 位用 uint32 原值）
  bool ProcessKey(uint32_t keysym, uint32_t modifiers);
  std::string Preedit() const;
  bool HasComposition() const;
  bool SelectCandidate(int index);       // 当前页/全局下标语义与 mac 对齐
  void ClearComposition();
  std::optional<std::string> TakeCommit();
  void SetOption(const std::string& name, bool value);
  bool GetOption(const std::string& name) const;

  struct Snapshot {                    // 一次 get_context 取齐（避免多帧不一致）
    std::string preedit;
    std::vector<std::string> candidates;
    std::vector<std::string> comments;
    int pageNo = 0; bool isLastPage = true; int pageSize = 0; bool hasComposition = false;
  };
  Snapshot GetSnapshot() const;
};
```
- 线程契约：**所有调用限定在 TSF 主线程/单个 COM 单元**（librime session 非线程安全，同 mac）。
- keysym：参考 Weasel 的 VK→XK 映射表，落到 `core/Keysym`。

### 4.2 TSF COM 接口清单（`tsf/TextService`）
必须实现/注册的接口与职责：
- `ITfTextInputProcessorEx` —— 生命周期：`Activate`/`Deactivate`/`ActivateEx`；激活时向 ThreadMgr 建议 sink。
- `ITfThreadMgrEventSink` —— `OnSetFocus`/`OnPushContext`…：跟踪焦点 document/context，切换时清空组合串。
- `ITfKeyEventSink` —— `OnTestKeyDown/OnKeyDown/OnTestKeyUp/OnKeyUp`：按键主入口。
  - `OnTestKeyDown`：决定是否**吃掉**该键（返回 `*pfEaten`），映射到 `RimeEngine::ProcessKey` 预判。
  - `OnKeyDown`：真正处理；需要写组合串/上屏时**发起编辑会话**（`ITfContext::RequestEditSession`）。
  - Shift 轻点切中英：在 `OnKeyDown/OnKeyUp` 跟踪 `VK_SHIFT` 的按下/抬起，未夹其他键且 <400ms 视为轻点 → 切 `AppMode::English`（同 mac `handle` 逻辑）。
- `ITfCompositionSink` —— `OnCompositionTerminated`：系统打断组合时清 rime composition。
- `ITfDisplayAttributeProvider`（可选）—— 给预编辑串定义下划线/颜色属性（MD/主题色）。
- `ITfFunctionProvider`（可选）—— 输入法菜单项（“设置…”“切换到英文”）。
- 注册：`ITfInputProcessorProfiles::Register` + `ITfCategoryMgr` 注册 `GUID_TFCAT_TIP_KEYBOARD` / `TFCAT_TIPCAP_*`（IME、UIElement、Composition…），LangID `0x0804`（zh-CN）。

### 4.3 组合串 / 上屏 / 候选窗
- **组合串（preedit）**：`OnKeyDown` 里请求 `ITfEditSession` → `ITfContextComposition::StartComposition` 拿 `ITfComposition` → `ITfRange::SetText(preedit)`，并设显示属性（下划线）。
- **上屏**：`TakeCommit()` 有文本时，在编辑会话里 `ITfRange::SetText(commit)` 覆盖组合 range，再 `ITfComposition::EndComposition`。
- **候选窗定位**：用 `ITfContextView::GetTextExt(ec, compositionRange, &rect, &clipped)` 得到组合串屏幕矩形 → 候选窗贴其下方；处理高 DPI（`GetDpiForWindow`）与多显示器（`MonitorFromPoint`）。
- `CandidateWindow` 接口：
```cpp
class CandidateWindow {
public:
  void Show(const std::vector<std::string>& cands, const std::vector<std::string>& comments,
            int pageNo, int pageSize, bool lastPage, const RECT& anchorRect, const Theme& theme);
  void Hide();
  bool Visible() const;
  // 点击选词 → 回调 TextService：SelectCandidate(globalIndex) + 上屏
  std::function<void(int)> OnPick;
};
```
- 画法：分层窗口（`WS_EX_LAYERED|WS_EX_TOOLWINDOW|WS_EX_NOACTIVATE`），Direct2D 或 GDI+ 画圆角底 + 候选；**不抢焦点**（同 mac 候选窗）。

### 4.4 设置页复用（WebView2）—— 协议对齐（重点）
目标：`mac/web/app.js` **零改动**在 Windows 跑。它现在通过 `window.webkit.messageHandlers.dsh.postMessage(cmd)` 发给 Swift，并暴露 `window.__setState/__patchState/__setFieldError/__setModelValue/__fangApplyTheme`。
- **注入 shim**（WebView2 `AddScriptToExecuteOnDocumentCreated`）：
```js
// 让 app.js 的 send() 走 WebView2
window.webkit = { messageHandlers: { dsh: { postMessage: (o) => window.chrome.webview.postMessage(o) } } }
```
- **宿主接收**：`WebView2Bridge` 监听 `chrome.webview` 消息 → 按 mac `SettingsWebView.handle` 的 **同一套 cmd** 分发：
  `close / setPref / setThemeColor / selectModel / toggleModel / newModel / editModel / closeEditor / deleteModel / saveModel / testConnection / fetchModels / importDict / toggleDict / setSwitchKey / setContextLength / openURL`。
  其中 `openURL` → `ShellExecuteW`；`importDict` → `IFileOpenDialog`；`setPref(fuzzyPinyin)`/`toggleDict` → 调 `rime_deployer` 后在 Prefs 打部署标记。
- **宿主推送状态**：加载完成（`NavigationCompleted`）后，读 Prefs 组 JSON，`ExecuteScript(L"window.__setState(" + json + L")")`，字段与 mac `pushState` 完全一致：`themeColor / prefs{asciiPunct,polishEnabled,fuzzyPinyin,animations} / profiles / selectedProfileID / disabledProfileIDs / englishSwitchKey / contextLength / appVersion / dicts`。
- **WebView2 运行时**：依赖 Evergreen Runtime（安装包附 bootstrapper 或缺则提示安装）。

### 4.5 Prefs 存储（键名与 mac 一致）
`%APPDATA%\fang-input\config.json`：
```json
{
  "asciiPunct": false, "polishEnabled": true, "fuzzyPinyin": false, "animationsEnabled": true,
  "themeColor": "#000000", "englishSwitchKey": "shift", "contextLength": 400,
  "modelProfiles": [], "selectedModelProfile": null, "disabledModelProfileIDs": [],
  "modelAPIKeys": {}
}
```
- 读端给默认、忽略未知、补齐缺失；写端原子写（临时文件 + `MoveFileEx` 替换）。
- IME 与 SettingsHost 各自进程读同一文件；IME 在激活/按键前按 mtime 变更重读。

## 5. 与 mac 的行为对齐清单（MVP→二期）
| 能力 | mac 现状 | Windows MVP | 二期 |
|---|---|---|---|
| 拼音候选/选词/翻页 | ✅ | ✅（引擎照搬） | |
| 数字键选词/声调策略 | ✅ | ✅（`TextUtil` 纯函数照搬 + 单测） | |
| 中英切换（Shift 轻点） | ✅ | ✅（KeySink 轻点检测） | |
| 半角标点 | ✅ | ✅（上屏转换） | |
| 模糊音 | 半实现（需 schema） | 同 mac（写 custom.yaml + 部署） | |
| 主题色 | ✅（候选高亮+设置页） | ✅（Theme + WebView2 applyTheme） | |
| 动画 | ✅ | 候选窗淡入淡出（可关） | |
| 设置页全部面板 | ✅ | ✅（复用 mac/web） | |
| 润色/续写（大模型） | ✅（Cmd+;） | ❌ | ✅（RegisterHotKey + 网络） |
| 词库导入/在线下载 | 部分 | 本地导入 | 在线下载 |
| 全局热键 | ✅ | 润色热键（二期） | |

## 6. 构建与分发
- 工具链：Visual Studio 2022（MSVC v143）、CMake ≥3.25、WebView2 SDK。
- librime：`vcpkg install librime`（或按 Weasel 的方式源码构建）；产物随 DLL 分发。
- `shell/build.ps1`：`cmake -B build -G "Visual Studio 17 2022" -A x64 && cmake --build build --config Release`。
- 注册/安装：per-user 安装到 `%LOCALAPPDATA%\fang-input`；`register.ps1` 注册 TSF profile 并在语言栏启用；需要管理员仅用于全机安装（可选）。
- 签名：EV/OV 证书签名 DLL 与 exe；WebView2 Evergreen Runtime 缺失时引导安装。

## 7. 里程碑
1. **M1 骨架**：TSF DLL 能注册、进语言栏、切换；`RimeEngine` 打通，能打拼音并把 preedit/上屏跑通（候选先用简单窗口或日志）。
2. **M2 候选窗**：分层窗口候选条 + 定位 + 翻页 + 数字选词 + 主题色。
3. **MD 设置页**：WebView2 宿主 + shim + 全 cmd 协议 + Prefs 读写；`mac/web` 不改即可用。
4. **M4 行为对齐**：中英切换、半角标点、模糊音、动画开关。
5. **M5 打磨/分发**：高 DPI/多屏、安装注册脚本、签名、README。

## 8. 风险与未知
- **每进程一个 rime session**：内存与 userdb 并发写；需文件锁，后续可上“共享引擎服务 + 命名管道”。
- **TSF 复杂度**：编辑会话、组合终止、焦点切换、语言栏注册，坑多；建议先照微软 SampleIME 骨架。
- **librime Windows 构建**：需带所需插件（octagram 语法模型）编译，和 mac 同源。
- **高 DPI / 多显示器**：候选窗坐标换算易错。
- **架构**：x64 先做；arm64/x86 需要各自 DLL 与 librime 构建。
- **WebView2 Runtime**：非系统内置（Win11 常带），需检测/引导。
- **无法在本机验证**：我在 macOS，所有 Windows 产物需在 Windows 上编译/联调。

## 9. 测试与验收
- 纯逻辑单测（`windows/tests`）：数字键策略、半角标点、VK→keysym、Prefs 读写（缺文件/坏 JSON/默认回落）。
- 集成手测清单（Windows）：记事本/Edge/Word/Windows Terminal 打拼音出候选、选词、翻页、中英切换、半角、设置往返、高 DPI 200%、多屏、注销重登后仍可用。
- 与 mac 行为逐条对照（§5 表）。

## 10. 本轮不做（明确边界）
- 不产出可在 Windows 编译的完整实现（仅方案+目录+接口）；不在此环境编译验证。
- 不做润色/大模型、在线词库、安装签名（列为二期）。
- 不重复提交 apple 的 librime 二进制；Windows 用其自身构建。
```
```

---

### 附 · 下一步（评审通过后 M1 的落地顺序）
1) 用微软 SampleIME 起一个能注册的 TSF 骨架（`tsf/`）→ 2) 接 `RimeEngine`（`engine/`）+ `core/Keysym` → 3) 打通“打拼音→preedit→上屏” → 4) `CandidateWindow` → 5) `SettingsHost` + WebView2 shim 复用 `mac/web` → 6) 对齐中英切换/半角 → 7) 安装注册脚本。
