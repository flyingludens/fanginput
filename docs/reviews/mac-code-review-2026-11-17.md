# macOS 端代码 & UI 审查报告

- 日期：2026-11-17
- 范围：`mac/Sources/` 全部 13 个文件（Swift + ObjC++，约 3.3k 行）
- 工具：Alibaba **open-code-review**（`ocr` v1.13.10），全文件扫描 `ocr scan --path mac/Sources`
  - 说明：本机 `~/.opencodereview/config.json` 不存在，`ocr` 自身没有配置 provider；本次用环境变量把 OCR 指向本机 magpie 网关（`http://127.0.0.1:3425/v1`，model `auto/deepseek-v4.1-flash`，`OCR_USE_ANTHROPIC=false`）完成审查。要固定下来可跑 `ocr config provider`。
- 结果：13 个文件、57 条意见；`ocr` 退出码 0
- 另外：`./build.sh` 实际编译通过，有 1 条编译告警（见下）

> 结论先行：最该先修的是 **4 类会导致「用户以为成功、其实没生效」或「整机输入法崩溃/卡死」的问题**：
> 设置页重新部署死锁、所有状态提示看不见、日志写入崩溃、librime 初始化失败后永久不可用。UI 层另有 4 处窗口/布局/交互缺陷。

---

## 一、High（14 条，优先修）

### 1. 设置页「重新部署」会死锁，永远停在「正在重新部署…」
`mac/Sources/SettingsWindow.swift:208`
先 `waitUntilExit()` 再 `readDataToEndOfFile()`：librime 编译词典的日志很容易超过管道缓冲区（~64KB），子进程卡在 write、父进程卡在 wait，`completion` 永不回调，后台线程也被永久占用。
> 改成先把管道读完（`readabilityHandler` 或先读后等），再 `waitUntilExit()`。

### 2. 设置页所有状态反馈都看不见（UI）
`mac/Sources/SettingsWindow.swift:395`
`statusLabel` 从创建到被 `save()/importDict()/deploy()` 反复赋值，但 `build()` 里从没把它 `addSubview` 进任何视图。所以「已保存 / 已导入 / 正在重新部署 / 导入失败」对用户完全不可见——**导入词库失败时窗口毫无反馈**。
> 在 `build()` 的 `column` 末尾（actions 之后）加一行 `statusLabel`，默认 `isHidden = true`。

### 3. 日志写入可能把输入法进程打崩
`mac/Sources/Log.swift:39`
`FileHandle.write(_:)` 是非 throwing 的 ObjC `-writeData:` 映射，磁盘满/句柄失效时以 NSException 抛出，Swift 的 `try?` 捕获不到 → 进程崩溃。日志是非关键路径，不该有崩溃风险。
> 改用 `try? h.write(contentsOf: data)`（throwing 版本）。

### 4. 日志兜底分支会把历史日志截断
`mac/Sources/Log.swift:42`
`data.write(to: url)` 是覆盖写。只要 `FileHandle(forWritingTo:)` 因权限/占用/只读等失败，已有日志被截成一行——恰好是最需要日志的时候丢历史。
> 兜底里先 `createFile` 确保存在（带 `0o600`），再统一走 append。

### 5. librime 初始化失败后实例永久不可用
`mac/Sources/RimeBridge.mm:65`
`_initialized = YES` 在 `initialize` 之前就置了，且 `initialize` 的 Bool 返回值被忽略。一旦初始化/维护失败（user_data_dir 不可写、部署器缺失），实例停在 `initialized=YES, ready=NO`，后续 `setup`（含 `redeploy` 里的 `[self setup]`）直接 return，无法重试。
> `_initialized = YES` 移到初始化成功之后，并检查 `initialize` 返回值。

### 6. 自愈逻辑会删掉「真实用户」的 prism
`mac/Sources/RimeBridge.mm:118`
`build` 目录硬编码 `~/Library/Rime/build`，但 `setup` 支持 `BESTINPUT_RIME_DIR` 覆盖。开启覆盖时，自愈删的是真实用户目录的 `*.prism.bin`、重建的却是覆盖副本 → 真实配置被破坏、自愈对目标无效。
> 在 setup 里保存解析后的数据目录，自愈用同一路径拼 `build`。

### 7. TIS 注册列表可能强解包崩溃
`mac/Sources/Register.swift:15`
`TISCreateInputSourceList(nil, true).takeRetainedValue() as! [TISInputSource]` 在返回 NULL 时隐式解包崩溃、桥接失败 `as!` 也崩。`--check-source` 是安装/诊断脚本依赖的入口，崩溃会以非预期码中断安装。
> 改成 `guard let arr = ...?.takeRetainedValue(), let list = arr as? [TISInputSource] else { return nil }`。

### 8. 润色窗「拿不到位置」时仍会弹出来（UI）
`mac/Sources/PolishPanel.swift:77`
`layoutCard` 拿不到插入点只是 `orderOut(nil)`，但 `show()` 紧接着无条件 `orderFrontRegardless()`，把刚收起的窗又拉起来——首次触发停在 origin(.zero) 左下角、显示旧文案；且 `orderOut` 没清 `suggestion`，`pendingSuggestion` 仍非 nil，Tab 会被吞掉并在**过期的 `pendingRange`** 上执行替换。
> `layoutCard` 返回成功与否，失败走 `hidePanel()`（同时清 suggestion）后直接 return。

### 9. 候选窗布局提前 return 会错位并留下孤儿提示条（UI）
`mac/Sources/CandidatePanel.swift:216`
`setContentSize(padded)` 之后才 guard 取屏幕，取不到直接 return：窗口尺寸变了但 origin 没更新、`hintPanel` 也没收。`caretRect()` 在拿不到 client attributes 时返回零矩形，这条路径可达。
> 提前返回时至少 `hintPanel.orderOut(nil)` 并让窗口落回主屏可见区。

### 10. 候选收集循环无页数上限，可能主线程死循环
`mac/Sources/InputController.swift:571`（`gatherAllCandidates`，以及 `main.swift:324` 的收集循环）
只靠 `isLastPage()` + `processKey(pageDown)` 推进，没有上限。一旦引擎翻页状态不推进，就在主线程无限追加同一页 → 整机输入法卡死 + 无界内存（同 2026-11-17 事故级别）。
> 两处都加硬上限（如 `pages < 32`），并在页内容未变化时 break。

### 11. keysym 被截断成 16 位，emoji/扩展区汉字打不出来
`mac/Sources/RimeBridge.h:20` + `mac/Sources/InputController.swift:170`
接口声明 `uint16_t keycode`，调用方用 `UInt16(truncatingIfNeeded:)` 迁就：😀(U+1F600)→0xF600、𠀀(U+20000)→0x0000，引擎收到不相干的键。
> 参数放宽到 `uint32_t`，调用方在 `keysym > 0xFFFF` 时直接 `return false` 交还宿主。

### 12. 润色端点校验缺失 + 密钥明文（安全）
`mac/Sources/PolishEngine.swift:156`
`URL(string:)` 对缺 scheme 的串也返回非 nil（相对 URL），`http://` 同样通过 → Bearer token 可能被发到任意/明文地址；key 未 trim，粘贴带换行就拼出非法 header；key 明文存 UserDefaults。
> 强制 `https` + `host` 非空、trim key；长期把 key 移到 Keychain。

### 13. `page_size:` 读写都命中被注释掉的行
`mac/Sources/SettingsWindow.swift:41`
`# page_size: 5` 这类注释行既会被 `parsedPageSize` 当成实际配置（界面显示 5、引擎实际 24），写回时 `contains("page_size:")` 也会命中并把注释项改成生效的顶层配置，静默改用户配置。
> 读取/写入前都先 `trim` 并排除 `#` 开头行。

### 14. 导入词库按钮可能强解包崩溃
`mac/Sources/SettingsWindow.swift:681`
`UTType(filenameExtension: "yaml")!`：yaml 不是系统默认声明的类型，没装声明该扩展名的应用时返回 nil → 点「导入词库…」直接崩；后面 `.compactMap{ $0 }` 说明本意是要处理可选值。
> 用 `?? .plainText` 兜底。

---

## 二、Medium（按文件归类，建议排期修）

**RimeBridge（引擎边界）**
- `RimeBridge.h:32` 候选下标 `NSInteger` 但实现 `(size_t)index`，-1 会变 `SIZE_MAX` → librime 越界读。改 `NSUInteger` 或负值提前返回。
- `RimeBridge.h:8` 单例 + 单一 `_session` 非线程安全，`redeploy` 会 `destroy/create_session`，未声明线程约束 → 设置页重部署与按键并发有崩溃风险。约定主线程调用或内部串行化。
- `RimeBridge.h:23` `candidates/comments/preedit/pageSize/pageNo/isLastPage` 各调一次 `get_context`+`free_context`，一次刷新 5~6 次完整 context 深拷贝。提供一次性快照接口。
- `RimeBridge.h:16` 缺 `finalize/shutdown`，`setup/initialize/maintenance` 占的全局状态无法干净重建。
- `RimeBridge.mm:164` `stringWithUTF8String:` 对非法 UTF-8 返回 nil，`addObject:nil` 抛 `NSInvalidArgumentException`；`comments` 还需保留占位串与候选一一对应。

**Log / 隐私**
- `Log.swift:16` 日志按默认 umask（0644）创建，注释自己承认含用户输入中文，同机其他账户可读。
- `InputController.swift:217` 上屏文本 `Log.write("commit: \(out)")` 无条件落盘；本文件其它敏感路径都被 `Log.verbose` 挡住，这是唯一漏口。

**HotKey**
- `HotKey.swift:19` `register` 非幂等：每次 `InstallEventHandler` 覆盖 `handlerRef`，旧 handler 泄漏且 `passUnretained` 悬空 → 重复触发 / use-after-free。
- `HotKey.swift:38` 注册部分失败不回滚，残留 handler/action。

**PolishPanel / PolishEngine（UI + 网络）**
- `PolishPanel.swift:92` 点关闭其实收不到：铺满的 `NSTextField` label 会吃掉 `mouseDown`，只有 16pt 边距能关。
- `PolishPanel.swift:123` 只往一侧夹 y，贴合屏幕顶/底会越界；高度无上限、无滚动，长段落撑出屏幕。
- `PolishPanel.swift:111` 宽度只有下限没有上限，`note` 很长时单行标题把宽度撑到屏幕外。
- `PolishEngine.swift:233` 续写把带 `【光标前/后】` 脚手架标记的 `payload` 赋给 `original`，渲染时 `suffix(6)` 取到的是下文，同一段文字在 diff 里出现两次。
- `PolishEngine.swift:138` 文案写「换掉一处」，实际把所有后续「然后」都换成「接着」。
- `PolishEngine.swift:209` `try?` 把序列化失败压成 nil，空 body 照发。
- `PolishEngine.swift:212` 丢弃 `error` 与 HTTP 状态码，401/429/超时全部退化成同一个 nil，用户无法区分配置错还是网络问题。

**InputController（状态/交互）**
- `InputController.swift:666` `cancelComposition()` 无条件 `setMarkedText("")`，绕过 `markedTextActive` 守卫且不复位标志，守卫失效。
- `InputController.swift:384` 续写采纳没用请求时记下的 `pendingRange`，现取 `selectedRange()`；无选区时可能是 `NSNotFound` → 非法替换范围。
- `InputController.swift:110` 展开态选词后没清 `expandedCache/expanded`，若只消费部分组合串，下一轮用**过期候选列表**的全局下标去 `selectCandidate` → 选中没画出来的词。
- `InputController.swift:372` `defer { dismissSuggestion() }` 在 guard 之后，guard 失败时面板不关、Tab 已被吞。
- `InputController.swift:657` 注释说「返回零矩形调用方据此不弹窗」，但 `updatePanel`/`requestPolish` 都没判断，零矩形会命中主屏 → 候选窗画到左下角。

**CandidatePanel（布局）**
- `CandidatePanel.swift:174` `setContentSize` 后立刻读 `scrollView.contentSize`，此时未跑 layout pass（首显为 0 高度）→ 滚动条判断恒 true。
- `CandidatePanel.swift:80` 关掉横向滚动、`stack` 宽度钉死 `clip.width`，legacy 纵向滚动条一出现 `clip.width < contentWidth`，末列被裁 + AutoLayout 冲突。
- `CandidatePanel.swift:114` 序号列宽硬编码 `"6 "`，`columns` 可改；且初始标题用全局序号、`setHighlight` 用 `(i%columns)+1`，两处编号来源不一致。

**SettingsWindow（导入）**
- `SettingsWindow.swift:183` `write()` 内部 `try?` 但返回 true：磁盘只读时告知「导入成功、正在部署」，实际没挂上（正是想避免的静默无效）；缩进固定两空格，4 空格/制表符的词典会插错层级。
- `SettingsWindow.swift:245` 密钥明文写 UserDefaults（`~/Library/Preferences/*.plist`）。
- `SettingsWindow.swift:264` **`CheckControl` 定义了两份**：文件级（~266 行）与 `SettingsWindow` 内嵌套（~590 行）完全相同，外层成死代码；合并 `pillButton` 前还残留 PillButton 文档注释——合并冲突残留，建议删嵌套那份。

**main.swift（CLI/启动）**
- `main.swift:95` `--deploy` 恒退出 0，`redeploy()` 靠 `terminationStatus` 判失败的分支永远走不到 → 设置页显示「部署完成」但可能 `ready=no`。
- `main.swift:175` `--polish-llm-test` 等 `group.wait(+15s)` 与请求超时 15s 持平，超时回调常赶不上，失败也被当成功 `exit(0)`。
- `main.swift:385` `--option-test` 探测后不还原 `emoji/ascii_punct/s2t`，若 `save_options` 打开会把用户真实输入行为改掉。
- `main.swift:21` `setup()` 含 `start_maintenance` + 自愈全量重建，在 `applicationDidFinishLaunching` 主线程同步跑，首次安装/自愈时表现为启动后「卡死」。

---

## 三、Low（抄送，随手可修）

- `Log.swift:26` 时间戳无日期，1MB 滚动跨天无法定位。
- `Register.swift:8` 硬编码 bundle id 与 `Info.plist` 重复，改名后 `--check-source` 恒失败。
- `FangTokens.swift:124` `cardShadow` 注释说「三层」实际一层，且对 `wantsLayer` 视图无效、全仓无调用（死代码）。
- `FangTokens.swift:135` `hairline()` 承诺「1 点高」但不设高度，两个调用方各自补约束。
- `HotKey.swift:6` 未标 `@MainActor`，`InstallEventHandler` 要求主 runloop、回调里改 UI。
- `PolishEngine.swift:183` 注释「超时 10 秒」实际 15 秒。
- `InputController.swift:170` `UInt16(truncatingIfNeeded:)` 截断（与 High#11 同源）。
- `InputController.swift:28` `pageHighlights` 声明后从未读写（「每页记住高亮」未实现）；`CandidatePanel.swift:192` `notify` 参数 `_ = notify` 空实现。
- `CandidatePanel.swift:93` `hintPanel` 是独立窗口非 childWindow，异常路径会留孤儿浮窗。
- `SettingsWindow.swift:149` 注释说支持空格分隔，实际只切 Tab/逗号。
- `main.swift:402` `--import-dict` 缺参数时 if 被跳过，继续走到 `app.run()` 把 CLI 当输入法启动。

---

## 四、UI / 交互问题专列（对应上面条目的用户可见表现）

| 现象 | 位置 | 根因 |
|---|---|---|
| 设置页改了配置/导入词库，没有任何提示 | `SettingsWindow.swift:395` | `statusLabel` 从未加入视图树 |
| 点「导入词库…」偶发闪退 | `SettingsWindow.swift:681` | `UTType(filenameExtension:"yaml")!` 强解包 nil |
| 重新部署一直转圈、卡在「正在重新部署…」 | `SettingsWindow.swift:208` | 先 wait 后读管道死锁 |
| 润色窗首次触发跑到屏幕左下角、显示旧内容 | `PolishPanel.swift:77` | `orderOut` 后又被 `orderFrontRegardless` |
| 润色窗怎么点文字都关不掉 | `PolishPanel.swift:92` | 子 `NSTextField` 吃掉 `mouseDown` |
| 长标题/长段落时润色窗超出屏幕、无法滚动 | `PolishPanel.swift:111,123` | 宽高无上限、单侧夹取 |
| 候选窗滚动条该出不出/不该出却出 | `CandidatePanel.swift:174` | 布局前读 `contentSize` |
| 候选窗末列被滚动条裁掉 | `CandidatePanel.swift:80` | 宽度钉死 + legacy 滚动条占宽 |
| 候选窗偶发错位、提示条滞留 | `CandidatePanel.swift:216` | 提前 return 未复位 origin/hintPanel |
| 设置页缺「打开配置目录/打开日志/重新部署/重启输入法」 | `SettingsWindow.swift` build() | README:73 与实现漂移（当前只有勾选项+模型三项+导入词库） |
| 按 Command+; 在部分应用无反应 | `main.swift:28` `HotKey.swift:19` | `[cmdKey, optionKey]` 是两次独立注册（Cmd+; 与 Option+; 两个热键）；Cmd+; 常被应用菜单快捷键截获 |

---

## 五、编译结果

```
$ cd mac && ./build.sh
Sources/CandidatePanel.swift:131:21: warning: initialization of immutable value 'column' was never used ...
built: build/FangInput.app        # 退出码 0
```

`s` 只有这 1 条告警（`CandidatePanel` 里未使用的 `column`），其余问题都是运行期/交互缺陷，编译不报。

---

## 六、建议修复顺序

1. **先堵崩溃/卡死**：`Log.swift`（3/4）、`Register.swift`（7）、`SettingsWindow.swift:208`（1）、`SettingsWindow.swift:681`（14）、`RimeBridge.mm` nil addObject。
2. **再堵「假成功」**：`RimeBridge.mm` init 状态（5）、`SettingsWindow.write` 返回真（Medium）、`main.swift --deploy` 退出码、`PolishEngine` 丢弃 error/status。
3. **UI 可见性/窗口生命周期**：`statusLabel` 入视图（2）、`PolishPanel` show/hide 语义（8、Medium×3）、`CandidatePanel` 布局（9、Medium×3）。
4. **引擎边界正确性**：keysym 宽度（11）、候选下标有符号（Medium）、线程契约、context 快照。
5. **隐私**：commit 日志门控、日志 0600、key 进 Keychain、endpoint 强制 https。
6. **死代码/注释漂移**：重复 `CheckControl`、`pageHighlights`、`notify`、`cardShadow`、若干注释。

---

## 七、修复记录（2026-11-17 全量落地）

上列 High / Medium / Low 已全部处理，`mac/Sources` 13 个文件 + `mac/build.sh` 均有改动，共约 +470 / −190 行。

**验证**

```
$ cd mac && ./build.sh
built: build/FangInput.app          # 退出码 0，0 warning

$ ./build/FangInput.app/Contents/MacOS/FangInput --check-keys
全部通过                             # 退出码 0
```

**逐项对照**

| 组 | 处理 |
|---|---|
| 崩溃/卡死 | `Log.swift` 改 throwing `write(contentsOf:)` + append 兜底 + 0600；`Register.swift` TIS 列表安全解析；`SettingsWindow.swift` 先读管道再 `waitUntilExit`；`UTType` 强解包用 `.plainText` 兜底；`RimeBridge.mm` 候选/注释 `stringWithUTF8String` nil 兜底；`InputController` 分页收集加上限 32 页 + 页内容去重 |
| 假成功 | `RimeBridge.setup` 只在 `ready` 时置 `_initialized`；`RimeConfig.write` 返回 Bool 并据此判失败；`main.swift --deploy` 按 `isReady()` 决定退出码；`PolishEngine` 处理 error / HTTP 状态码 / 序列化失败并写日志 |
| 引擎边界 | `processKey` keysym 改 `uint32_t`（Swift 侧 `>0xFFFF` 直接放行 emoji/扩展汉字）；`selectCandidate*` 改 `NSUInteger`；新增 `snapshot` 单次取 context；新增 `shutdown`；`RimeBridge` 加递归锁 + 主线程线程契约注释 |
| UI/窗口 | `SettingsWindow.statusLabel` 加入视图树（所有保存/导入/部署反馈可见）；`PolishPanel` `layoutCard` 返回成功再 `orderFront`，失败走 `hidePanel`；点击用 `ClickCard.hitTest` 收口，点文字也能关；宽高双向夹取；`CandidatePanel` overlay 滚动条 + 宽度 `>=`、布局后再判滚动条、`hintPanel` deinit/提前返回收掉、序号按 `columns` 算 |
| 状态/隐私 | `InputController` 选词后清 `expandedCache/expanded`、续写用 `pendingRange`、`cancelComposition` 走 `markedTextActive` 守卫、commit 日志按 `Log.verbose` 门控；`Log` 0600 + 全日期；`Prefs.polishAPIKey` 迁到 Keychain（含旧 UserDefaults 值迁移）；`PolishEngine` endpoint 强制 `https` + host + trim |
| 死代码/注释 | 删除 `SettingsWindow` 内重复的嵌套 `CheckControl`；删 `InputController.pageHighlights`；删 `CandidatePanel.setHighlight(notify:)` 与 `Fang.cardShadow`；`Fang.hairline()` 自带 1pt 高度；`PolishEngine` 超时/替换数注释对齐；`convertPlainText` 真正支持空格分隔 |

**两处保留的决定（非遗漏）**

1. `main.swift` 的 `RimeBridge.setup()` 仍在主线程同步执行：librime session API 非线程安全，IMK 需在接受按键前就绪，后台初始化会让 `processKey` 跨线程访问 session。已在代码与 `RimeBridge.h` 写明线程契约；长耗时只发生在首次编译 / 自愈重建。
2. `PolishEngine` 端点现在必须是 `https`（安全要求）。若要用本机 `http://` 端点做联调，会被判为“未配置模型”而回落到本地规则——这是有意的收紧，需要时再单独放行。
