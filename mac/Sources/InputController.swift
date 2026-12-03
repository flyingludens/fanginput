import Cocoa
import InputMethodKit

/// 跨进程通知：输入法识别到新应用时，让设置页刷新懒加载列表。
enum AppSwitch {
    static let appsChanged = Notification.Name("com.yg.inputmethod.BestInput.appsChanged")
}

enum AppState {
    static var server: IMKServer?
    /// 当前激活的输入控制器。全局热键要在任意应用里触发，只能从这里拿。
    static weak var activeController: BestInputController?
    static let hotKey = HotKey()
    /// 建议是异步回来的，全局递增以作废过期请求
    static var polishGeneration = 0
    /// 英文直通模式：开启后按键不经 rime，直接上屏原字符（不切输入法就能打英文）。
    /// 放在 AppState 上是为了跨输入框/跨应用保持，直到再按一次切换键。
    static var englishMode = false
}

/// IMKit 胶水层。
///
/// 这里不实现任何输入法逻辑：按键原样转成 X11 keysym 交给 librime，
/// 候选、预编辑串、翻页、用户词典、模糊音、简拼、整句 N-best 全部由引擎给。
/// 本文件只负责三件事：把按键送进去、把 marked text 显示出来、把上屏文本插进客户端。
@objc(BestInputController)
final class BestInputController: IMKInputController {
    private let candidatePanel = CandidatePanel()
    private var candidates: [String] = []
    /// 显示下标 → rime 下标（用户词频重排后，选择仍要落到正确的候选）
    private var candidateRimeIndex: [Int] = []
    private var lastPreedit = ""
    private var lastRawCandidates: [String] = []
    private var caretCacheKey = ""
    private var caretCache: NSRect = .zero
    private var lastPanelWords: [String] = []
    private var lastPanelExpanded = false
    private var lastPanelHighlight = 0
    private var lastPanelHint = ""
    private var lastPanelHasMore = false
    private var lastPanelCaret: NSRect = .zero
    /// 展开期间收集到的全部候选。展开后按键刷新不重复收集（每按一次键就
    /// 把引擎翻一遍，太贵）；收起时清空，下次展开重新收集
    private var expandedCache: [String] = []
    private var highlight = 0
    private var expanded = false

    // 中英切换键的“轻点”检测：记录切换键按下时刻，期间若按了别的键就不算轻点。
    private var switchPressAt: TimeInterval?
    private var switchBusy = false
    /// Control+Shift 组合键：两边都按下后，期间没按别的键，松开时切一次
    private var comboDown = false
    private var comboUsed = false

    private var client: IMKTextInput? { self.client() }

    // 润色：当前待采纳的建议。句子在按快捷键的那一刻现读，不攒缓冲——
    // 攒缓冲要拦在 flushCommit 里，多一次对象消息就可能把上屏路径带崩
    // （2026-11-17 SIGBUS at flushCommit），而且跨控制器/跨输入法都对不上。
    /// 有建议时面板自己持有；控制器不再维护第二份状态（两份状态必然分叉）
    private var pendingSuggestion: PolishSuggestion? { PolishPanel.shared.suggestion }
    /// 采纳时替换/插入的范围（润色=选区，续写=光标处的空范围）
    private var pendingRange: NSRange?
    /// 续写展示用的下文（光标之后的文字，半透明显示）
    private var pendingAfter = ""
    private var polishGeneration: Int {
        get { AppState.polishGeneration }
        set { AppState.polishGeneration = newValue }
    }

    // X11 keysym
    private enum Key {
        static let backspace: UInt16 = 0xFF08
        static let returnKey: UInt16 = 0xFF0D
        static let escape: UInt16 = 0xFF1B
        static let pageUp: UInt16 = 0xFF55
        static let pageDown: UInt16 = 0xFF56
    }

    // MARK: - 按键

    /// 必须显式声明要接收哪些事件，否则 IMKit 默认只送 keyDown，`handle` 里的
    /// `.flagsChanged` 分支永远不触发——修饰键（Shift/Control）轻点就识别不到，
    /// 中英切换失效。Squirrel / fcitx5-macos / WindInput 都返回 keyDown|flagsChanged。
    override func recognizedEvents(_ sender: Any!) -> Int {
        if Log.verbose { Log.write("recognizedEvents -> keyDown|flagsChanged") }
        return Int(NSEvent.EventTypeMask.keyDown.rawValue | NSEvent.EventTypeMask.flagsChanged.rawValue)
    }

    /// 拦截所有按键事件，只做一件事：识别「中英切换键被单独轻点」。
    /// 返回 false 交给 IMKit 继续走正常上屏；不改任何字符处理路径。
    /// - Shift/Control 按下记时刻；期间按了别的键（keyDown）就不算轻点；抬起时 0.4s 内则切换。
    override func handle(_ event: NSEvent!, client sender: Any!) -> Bool {
        guard let event else { return false }
        if Log.verbose { Log.write("evt=\(event.type.rawValue) kc=\(event.keyCode) flags=\(event.modifierFlags.rawValue)") }
        if event.type == .keyDown {
            AppState.activeController = self
            switchBusy = true
            // 组合键期间按了别的键：取消这次切换，别抢 Ctrl+Shift+字母 这类快捷键
            if comboDown { comboUsed = true }
            // 含 ⌘/⌃/⌥ 的组合键交给宿主（菜单/快捷键），输入法不碰
            if !event.modifierFlags.intersection([.command, .control, .option]).isEmpty { return false }
            return forward(event.characters)
        }
        guard event.type == .flagsChanged else { return super.handle(event, client: sender) }
        // 只在切换键的 flagsChanged 上做“轻点”判定；其余一律交回默认处理，
        // 绝不吞事件——默认路由负责把按键送到 inputText/上屏路径。
        // Control+Shift 组合键：只认 Control/Shift 的 flagsChanged；
        // 其它修饰键参与（⌘/⌥/CapsLock）就取消，避免误切。
        if Prefs.englishSwitchKey == "control+shift" {
            let comboKeys: Set<UInt16> = [56, 60, 59, 62]
            if !comboKeys.contains(event.keyCode) {
                if comboDown { comboUsed = true }
                return super.handle(event, client: sender)
            }
            let flags = event.modifierFlags
            let ctrl = flags.contains(.control)
            let shift = flags.contains(.shift)
            let both = ctrl && shift
            if both {
                if !comboDown {
                    comboDown = true
                    comboUsed = flags.contains(.command) || flags.contains(.option)
                }
                if flags.contains(.command) || flags.contains(.option) { comboUsed = true }
            } else if comboDown && (!ctrl || !shift) {
                comboDown = false
                if !comboUsed && !flags.contains(.command) && !flags.contains(.option) {
                    toggleEnglishMode()
                }
                comboUsed = false
            }
            if Log.verbose {
                Log.write("combo kc=\(event.keyCode) ctrl=\(ctrl) shift=\(shift) down=\(comboDown) used=\(comboUsed)")
            }
            return super.handle(event, client: sender)
        }

        let mod: NSEvent.ModifierFlags
        let codes: Set<UInt16>
        switch Prefs.englishSwitchKey {
        case "control": mod = .control; codes = [59, 62]
        case "none": return super.handle(event, client: sender)
        default: mod = .shift; codes = [56, 60]
        }
        if Log.verbose { Log.write("flagsChanged kc=\(event.keyCode) inCodes=\(codes.contains(event.keyCode)) hasMod=\(event.modifierFlags.contains(mod))") }
        if codes.contains(event.keyCode) {
            if event.modifierFlags.contains(mod) {
                switchPressAt = ProcessInfo.processInfo.systemUptime
                switchBusy = false
            } else {
                let quick = switchPressAt.map { ProcessInfo.processInfo.systemUptime - $0 < 0.4 } ?? false
                if !switchBusy && quick { toggleEnglishMode() }
                switchPressAt = nil
            }
        }
        return super.handle(event, client: sender)
    }

    /// 切换中/英直通模式。打开时清空当前组合串，避免半截拼音残留在英文输入里。
    private func toggleEnglishMode() {
        setEnglishMode(!AppState.englishMode, showBadge: true)
    }

    private func setEnglishMode(_ enabled: Bool, showBadge: Bool) {
        guard AppState.englishMode != enabled else { return }
        AppState.englishMode = enabled
        if enabled {
            RimeBridge.shared().clearComposition()
            candidates = []
            expandedCache = []
            expanded = false
            highlight = 0
            candidatePanel.hidePanel()
        }
        refresh()
        if showBadge {
            // 随光标弹「中/英」徽标做反馈（0.7s 自动消失，不抢焦点）
            ModeIndicator.shared.show(english: AppState.englishMode, near: caretRect())
        }
        Log.write("english mode = \(AppState.englishMode)")
    }

    /// 识别当前激活的应用；懒加载记录，启用总开关时按应用模式切中英文。
    private func applyAppMode(for sender: Any!) {
        guard let client = sender as? IMKTextInput else { return }
        let bundle = client.bundleIdentifier()
            ?? NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            ?? ""
        guard !bundle.isEmpty, !bundle.hasPrefix("com.yg.inputmethod") else { return }

        let appName = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first?.localizedName
            ?? bundle
        if Prefs.recordApp(bundleID: bundle, name: appName) {
            DistributedNotificationCenter.default().postNotificationName(
                AppSwitch.appsChanged, object: nil, userInfo: nil, deliverImmediately: true)
        }

        guard Prefs.autoAppSwitchEnabled else { return }
        let english = Prefs.appMode(for: bundle) == "en"
        if Log.verbose { Log.write("app switch bundle=\(bundle) mode=\(english ? "en" : "zh")") }
        setEnglishMode(english, showBadge: false)
    }

    @objc private func toggleEnglishFromMenu(_ sender: Any!) {
        toggleEnglishMode()
    }

    // MARK: - 数字键策略

    /// 数字键该怎么处理。抽成纯函数是为了能列表自检（见 `--check-keys`）：
    /// 窗口里的按键行为没法自动测，但「选哪个、要不要吞」是纯数据变换。
    enum DigitAction: Equatable {
        case pick(Int)   // 选当前页第 idx 个
        case swallow     // 吃掉，不给引擎
        case pass        // 交给引擎（声调，或者没有候选时当普通字符）
    }

    /// - Parameters:
    ///   - n: 按下的数字，0 记为 10
    ///   - columns: 一行几个候选。数字只在「当前行」内有效，不跨行。
    ///     1–6 选当前行的词；7 / 8 / 9 / 0 不参与选词，放行给引擎打声调（¹ ² ³ ⁴）。
    ///     前端拦住 n > columns，所以「按 7 选到屏幕外那个词」不会发生——
    ///     选词只在本行的 1–6 里，与声调互不影响。
    static func digitAction(for n: Int, candidateCount: Int, expanded: Bool,
                            highlight: Int, columns: Int) -> DigitAction {
        guard candidateCount > 0 else { return .pass }
        let columns = max(1, columns)
        guard n <= columns else { return .pass }
        let rowStart = expanded ? (highlight / columns) * columns : 0
        let idx = rowStart + n - 1
        return idx < candidateCount ? .pick(idx) : .swallow
    }

    private func forward(_ raw: String?) -> Bool {
        guard let string = raw, let scalar = string.unicodeScalars.first else { return false }

        // 英文直通：不经 rime，把键入的字符原样上屏（大写/符号也由系统给的 string 决定）。
        // 控制键/功能键（退格、回车、Esc、方向键）交还宿主自己处理——英文模式没有组合串。
        if AppState.englishMode {
            let v = scalar.value
            if v < 0x20 || v == 0x7F || (0xF700 ... 0xF8FF).contains(v) { return false }
            client?.insertText(string, replacementRange: NSRange(location: NSNotFound, length: 0))
            return true
        }

        // 数字选「当前行」的第 n 个。必须在前端算好再调引擎：
        // 直接把 1-9 丢给 librime，它按**整页**序号选（一页 24 时按 7 就是第二行第一个），
        // 而界面一行只有 6 个 —— 折叠态下会选中一个屏幕上根本没画的候选。
        if (0x30 ... 0x39).contains(scalar.value) {
            let n = scalar.value == 0x30 ? 10 : Int(scalar.value - 0x30)
            let action = Self.digitAction(for: n, candidateCount: candidates.count,
                                          expanded: expanded, highlight: highlight,
                                          columns: candidatePanel.columns)
            switch action {
            case .pick(let idx):
                pickCandidate(at: idx)
                flushCommit()
                // 选词后必须作废展开缓存并收起：只消费掉部分组合串时，下一轮若继续用
                // 旧候选列表的全局下标 selectCandidate，会选中屏幕上没画出来的词。
                expandedCache = []
                expanded = false
                highlight = 0
                refresh()
                return true
            case .swallow:
                return true
            case .pass:
                break
            }
        }
        // 控制字符必须在**同一条路径**上交给 librime。之前它们落到默认分支，
        // 被当成普通 keysym 发过去，librime 不认，于是：
        //   系统删掉了 marked text，librime 的组合串还在 → 再打字时旧字符又冒出来。
        switch scalar.value {
        case 0x08, 0x7F:
            // 无组合串时彻底放手：不给 rime、不碰客户端字段。此前每次退格都会
            // 走一次 refresh() → setMarkedText("")，在 Finder 重命名这类带原文
            // 的字段里搅乱插入点，退格看起来像失灵
            guard RimeBridge.shared().hasComposition() else { return false }
            return send(UInt32(Key.backspace))   // backspace / delete
        case 0x0D, 0x03:
            guard RimeBridge.shared().hasComposition() else { return false }
            return send(UInt32(Key.returnKey))   // return / enter
        case 0x09:
            // Tab 只在有建议时被吃掉，其余情况照旧交给宿主（切换焦点）
            guard pendingSuggestion != nil else { return false }
            acceptSuggestion()
            return true
        case 0x1B:
            if PolishPanel.shared.isVisible {
                dismissSuggestion()
                return true
            }
            guard RimeBridge.shared().hasComposition() else { return false }
            return send(UInt32(Key.escape))      // esc
        // [ ] 在当前页内上下移动高亮，不会自己翻页；翻页是 Page Up/Down 的事。
        // 没有候选时不吃这两个键：返回 false，让它们作为普通字符正常上屏
        case 0xF700: return moveHighlight(-1)   // ↑
        case 0xF701: return moveHighlight(+1)   // ↓
        case 0xF702: return moveWithinRow(-1)   // ←
        case 0xF703: return moveWithinRow(+1)   // →
        case 0xF72C: return send(UInt32(Key.pageUp))    // Page Up
        case 0xF72D: return send(UInt32(Key.pageDown))  // Page Down
        case 0x20:
            // 展开态下方向键只移动前端高亮，rime 内部仍指向第一格；空格若交给 rime 会选错。
            // 有组合串时由前端按当前高亮选词；无组合串则当普通空格放行。
            guard RimeBridge.shared().hasComposition(), !candidates.isEmpty else { break }
            let pick = min(max(0, highlight), candidates.count - 1)
            pickCandidate(at: pick)
            flushCommit()
            expandedCache = []
            expanded = false
            highlight = 0
            refresh()
            return true
        case 0x5B:
            guard !candidates.isEmpty else { return false }
            return moveHighlight(-1)
        case 0x5D:
            guard !candidates.isEmpty else { return false }
            return moveHighlight(+1)
        default:
            // 只有输入新字符才收起并回到第一行；翻页、移动高亮不收起
            expanded = false
            expandedCache = []
            highlight = 0
            if PolishPanel.shared.isVisible { dismissSuggestion() }
        }
        return send(scalar.value)
    }

    @discardableResult
    private func send(_ keysym: UInt32) -> Bool {
        // 超过 BMP 的码点（emoji / 扩展区汉字）截成 16 位会变成不相干的键，交还宿主原样插入
        guard keysym <= 0xFFFF else { return false }
        let consumed = RimeBridge.shared().processKey(keysym, modifiers: 0)
        flushCommit()
        // Rime 会把 '/' 这类「符号前缀」留成回显组合串：preedit 与唯一候选都是该符号，
        // 于是弹出一个只有 "/" 的候选框。符号就是符号，直接上屏，别走候选。
        if commitRawSymbolEcho() { return true }
        refresh()
        if Log.verbose {
            Log.write("key=\(keysym) consumed=\(consumed) comp=\(RimeBridge.shared().hasComposition())")
        }
        return consumed
    }

    /// 若当前组合串只是某个非字母数字符号的回显（preedit 只有 1 个符号、且唯一候选等于它），
    /// 直接把该符号上屏并清空组合串。返回是否已处理。
    private func commitRawSymbolEcho() -> Bool {
        let preedit = RimeBridge.shared().preedit()
        guard preedit.unicodeScalars.count == 1,
              let scalar = preedit.unicodeScalars.first,
              !CharacterSet.alphanumerics.contains(scalar) else { return false }
        let candidates = RimeBridge.shared().candidates()
        guard candidates.count == 1, candidates[0] == preedit else { return false }
        client?.insertText(preedit, replacementRange: NSRange(location: NSNotFound, length: 0))
        RimeBridge.shared().clearComposition()
        self.candidates = []
        candidatePanel.hidePanel()
        return true
    }

    /// 是否对客户端设过 marked text：只有设过才需要清，
    /// 避免对带原文的字段反复空写 marked text
    private var markedTextActive = false

    // MARK: - 显示

    private func flushCommit() {
        if let text = RimeBridge.shared().takeCommit(), !text.isEmpty {
            let out = Prefs.asciiPunct ? Self.halfWidthPunctuation(text) : text
            // 上屏原文含用户隐私：只有 BESTINPUT_DEBUG=1 才记录，且只记长度
            if Log.verbose { Log.write("commit: n=\((out as NSString).length)") }
            client?.insertText(out, replacementRange: NSRange(location: NSNotFound, length: 0))
            UserWords.shared.record(out)
            lastRawCandidates = []
        }
    }

    // MARK: - 润色建议

    /// 热键的动作：现读光标前的内容，切出最后一句，要一次建议，窗开在句首。
    /// 每一步失败都弹窗说明原因——静默 return 会让人分不清是热键没到还是没内容。
    func requestPolish() {
        // 再按一次收起。热键走 Carbon，不经过 IMK——输入法通道坏掉时这是唯一
        // 还能用的关闭方式（Esc 与「继续打字」都依赖输入法事件）
        if PolishPanel.shared.isVisible {
            dismissSuggestion()
            PolishPanel.shared.hidePanel()
            return
        }
        Log.write("polish: 触发 enabled=\(Prefs.polishEnabled)")

        guard Prefs.polishEnabled else {
            PolishPanel.shared.show(title: "润色未开启", body: plain("在设置里勾选「润色建议」"),
                                    hint: "Esc 关闭", suggestion: nil, near: caretRect())
            return
        }
        guard let client else {
            PolishPanel.shared.show(title: "小方还没接管这里",
                                    body: plain("在输入框里点一下，切到小方输入法再按一次"),
                                    hint: "Esc 关闭", suggestion: nil, near: caretRect())
            return
        }
        // 有选区就润色选中的内容，没选区就顺着光标续写（续写要读光标前一大段上下文，不是只读最后一句）
        let selection = client.selectedRange()
        let isRewrite = selection.length > 0
        let anchor: NSRect
        let modelBefore: String
        if isRewrite {
            guard let cap = Self.selection(in: client, range: selection) else {
                PolishPanel.shared.show(title: "这里读不到文字",
                                        body: plain("把光标放进一个输入框再按一次"),
                                        hint: "Esc 关闭", suggestion: nil, near: caretRect())
                return
            }
            anchor = cap.startRect
            modelBefore = cap.text
        } else {
            guard let ctx = Self.contextBeforeCaret(in: client, limit: Prefs.contextLength) else {
                PolishPanel.shared.show(title: "这里读不到文字",
                                        body: plain("把光标放进一个输入框再按一次"),
                                        hint: "Esc 关闭", suggestion: nil, near: caretRect())
                return
            }
            anchor = Self.caretAnchor(in: client, at: selection.location)
            modelBefore = ctx
        }
        let payloadLength = (modelBefore as NSString).length
        Log.write("polish: \(isRewrite ? "润色" : "续写") 读到 \(payloadLength) 字")
        guard payloadLength >= 2 else {
            PolishPanel.shared.show(title: "内容太短",
                                    body: plain(isRewrite ? "选中至少两个字" : "先在前面打几个字"),
                                    hint: "Esc 关闭", suggestion: nil, near: caretRect())
            return
        }

        polishGeneration += 1
        let generation = polishGeneration

        let mode: PolishMode = isRewrite ? .rewrite : .continueWriting
        let polisher = PolishService.preferred
        pendingRange = isRewrite ? selection : NSRange(location: selection.location, length: 0)
        pendingAfter = isRewrite ? "" : Self.textAfterCaret(in: client)

        // 先占位：模型要几秒，中间不给反馈等于让用户以为没生效
        PolishPanel.shared.show(title: "\(polisher.name) · \(mode.verb)中",
                                body: plain(isRewrite ? modelBefore : String(modelBefore.suffix(80))),
                                hint: "Esc 取消",
                                suggestion: nil, near: anchor)

        polisher.suggest(mode: mode, selected: isRewrite ? modelBefore : nil,
                         before: modelBefore, after: pendingAfter) { [weak self] suggestion in
            DispatchQueue.main.async {
                guard let self, generation == self.polishGeneration else { return }
                guard let suggestion else {
                    PolishPanel.shared.show(title: "没有取到建议",
                                            body: self.plain("这一句已足够好，或请求失败"),
                                            hint: "Esc 关闭", suggestion: nil, near: anchor)
                    return
                }
                PolishPanel.shared.show(title: "\(suggestion.mode.verb) · \(suggestion.note)",
                                        body: self.render(suggestion),
                                        hint: "Tab 采纳    Esc 忽略",
                                        suggestion: suggestion, near: anchor)
            }
        }
    }

    /// 从宿主应用里读光标前的一段文字，切出最后一句，并算出它在屏幕上的句首位置。
    ///
    /// 只在按下热键时读一次：输入法每次上屏都去读宿主文档，跨进程取文本一旦卡住
    /// 就是整机输入法卡死；用户主动要建议，才值得承担这一次读取。
    /// 选区内容与它的起始位置
    static func selection(in client: IMKTextInput, range: NSRange) -> (text: String, startRect: NSRect)? {
        guard let attributed = client.attributedSubstring(from: range), attributed.length > 0 else {
            return nil
        }
        let caret = caretRectFromClient(client)
        // 选区起点拿不到精确矩形，用当前插入点代替；跨行时由面板按屏幕边界收敛
        return (attributed.string, NSRect(x: caret.minX, y: caret.minY,
                                          width: 2, height: caret.height))
    }

    /// 光标之前的一大段文字，作为续写/润色的上下文（不只最后一句）。默认最多 400 字。
    static func contextBeforeCaret(in client: IMKTextInput, limit: Int = 400) -> String? {
        let selection = client.selectedRange()
        guard selection.location != NSNotFound, selection.location > 0 else { return nil }
        let end = selection.location
        let start = max(0, end - limit)
        let range = NSRange(location: start, length: end - start)
        guard let attributed = client.attributedSubstring(from: range) else { return nil }
        let text = attributed.string
        return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text
    }

    /// 取光标在屏幕上的矩形。末尾时零长度 firstRect 常返回 (0,0)（导致气泡跑到屏幕左上角），
    /// 所以优先取「光标前一个字符」的矩形（末尾也有效），再退回零长度 firstRect、attributes。
    /// 全程做有效性校验：原点 (0,0)、高度<=0、不在任何屏幕上的都视为无效。
    static func caretAnchor(in client: IMKTextInput, at location: Int) -> NSRect {
        func plausible(_ r: NSRect) -> Bool {
            guard r.height > 0 else { return false }
            guard !(r.origin == .zero) else { return false }
            return NSScreen.screens.contains { $0.frame.intersects(r) }
        }
        if location > 0 {
            var actual = NSRange()
            let r = client.firstRect(forCharacterRange: NSRange(location: location - 1, length: 1), actualRange: &actual)
            if plausible(r) {
                // 末字符矩形的右缘 + 同高 = 光标处
                return NSRect(x: r.maxX + 1, y: r.minY, width: 2, height: r.height)
            }
        }
        var actual = NSRange()
        let fr = client.firstRect(forCharacterRange: NSRange(location: location, length: 0), actualRange: &actual)
        if plausible(fr) { return fr }
        let a = caretRectFromClient(client)
        return plausible(a) ? a : .zero
    }

    /// 光标之后的一小段文字，只用于展示（续写时半透明显示下文）
    static func textAfterCaret(in client: IMKTextInput, limit: Int = 40) -> String {
        let selection = client.selectedRange()
        guard selection.location != NSNotFound else { return "" }
        let range = NSRange(location: selection.location, length: limit)
        guard let attributed = client.attributedSubstring(from: range) else { return "" }
        return attributed.string
    }

    static func currentSentence(in client: IMKTextInput) -> (text: String, startRect: NSRect)? {
        let selection = client.selectedRange()
        guard selection.location != NSNotFound, selection.location > 0 else { return nil }
        let window = 240
        let start = max(0, selection.location - window)
        let range = NSRange(location: start, length: selection.location - start)
        guard let attributed = client.attributedSubstring(from: range), attributed.length > 0 else {
            return nil
        }
        let raw = attributed.string as NSString
        guard raw.length > 0 else { return nil }

        // 从句尾往回找句末标点，切出最后一句
        let enders: Set<unichar> = [0x3002, 0xFF01, 0xFF1F, 0xFF1B, 0x000A, 0x2E, 0x21, 0x3F]
        var cut = 0
        var i = raw.length - 1
        while i >= 0 {
            if enders.contains(raw.character(at: i)) {
                cut = i + 1
                break
            }
            i -= 1
        }
        let sentence = raw.substring(from: cut)
        guard !sentence.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }

        // 句首位置 = 光标 x − **这一句**的宽度（不是句子之前所有文字的宽度）。
        // 句子跨行时按单行量出来的宽度会偏大，由面板按屏幕边界收敛。
        var caret = caretRectFromClient(client)
        if caret == .zero {
            var actual = NSRange()
            let fr = client.firstRect(forCharacterRange: NSRange(location: selection.location, length: 0), actualRange: &actual)
            if fr != .zero { caret = fr }
        }
        let sentenceRange = NSRange(location: cut, length: raw.length - cut)
        let sentenceAttr = attributed.attributedSubstring(from: sentenceRange)
        let x = caret.minX - sentenceAttr.size().width
        let rect = NSRect(x: x, y: caret.minY, width: 2, height: caret.height)
        return (sentence, rect)
    }

    private static func caretRectFromClient(_ client: IMKTextInput) -> NSRect {
        var rect = NSRect.zero
        client.attributes(forCharacterIndex: 0, lineHeightRectangle: &rect)
        // 取不到插入点就返回零矩形：调用方据此不弹窗，而不是自己找个位置
        return rect
    }

    /// 采纳。润色替换选区，续写插入到光标处。
    /// 替换前把范围里的内容读回来比对——光标被鼠标挪过、或在别处编辑过时，
    /// 同一段偏移已经不再是那段文字。
    private func acceptSuggestion() {
        guard let s = pendingSuggestion, let range = pendingRange, let client else {
            // 状态不一致时也要收起面板：否则 Tab 会被 forward() 吞掉、面板还挂着
            dismissSuggestion()
            return
        }
        defer { dismissSuggestion() }

        switch s.mode {
        case .rewrite:
            guard let actual = client.attributedSubstring(from: range)?.string,
                  actual == s.original else {
                Log.write("polish: 选区已变，放弃替换")
                return
            }
            client.insertText(s.replacement, replacementRange: range)
        case .continueWriting:
            // 用请求时记下的 pendingRange（光标处空范围），而不是现取 selectedRange()
            let loc = range.location != NSNotFound ? range.location : client.selectedRange().location
            guard loc != NSNotFound else { return }
            client.insertText(s.replacement, replacementRange: NSRange(location: loc, length: 0))
        }
        Log.write("polish: 采纳 \(s.mode.verb)")
    }

    // MARK: - 渲染

    private func plain(_ text: String) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [
            .font: AppKitTheme.fontRaw(Md.Typescale.bodyLarge),
            .foregroundColor: Md.Color.onSurface,
        ])
    }

    /// 润色出 diff（删的带走删除线，加的高亮）；续写把上下文压成半透明
    private func render(_ suggestion: PolishSuggestion) -> NSAttributedString {
        let font = AppKitTheme.fontRaw(Md.Typescale.bodyLarge)
        let out = NSMutableAttributedString()

        switch suggestion.mode {
        case .rewrite:
            // 中文逐字 diff 交错起来读不成句，改成两行对照：
            // 上行原文（删掉的标红划线），下行新文（加上的标朱红）
            let steps = Self.diff(suggestion.original, suggestion.replacement)
            let oldFont = AppKitTheme.fontRaw(Md.Typescale.bodyMedium)
            // 两行之间要拉开：段后间距给第一行，换行符上的 before 不生效
            let oldStyle = NSMutableParagraphStyle()
            oldStyle.paragraphSpacing = AppKitTheme.Metrics.spacing4
            for step in steps {
                switch step {
                case .same(let text):
                    out.append(NSAttributedString(string: text, attributes: [
                        .font: oldFont, .foregroundColor: Md.Color.onSurfaceVariant,
                        .paragraphStyle: oldStyle,
                    ]))
                case .removed(let text):
                    out.append(NSAttributedString(string: text, attributes: [
                        .font: oldFont,
                        .foregroundColor: AppKitTheme.Semantic.dangerDim,
                        .strikethroughStyle: NSUnderlineStyle.single.rawValue,
                        .paragraphStyle: oldStyle,
                    ]))
                case .inserted:
                    break
                }
            }
            out.append(NSAttributedString(string: "\n", attributes: [.font: oldFont]))
            for step in steps {
                switch step {
                case .same(let text):
                    // 与原文相同的内容 → 灰色（subdue），只有新增部分才是正常色以突出 diff
                    out.append(NSAttributedString(string: text, attributes: [
                        .font: font, .foregroundColor: Md.Color.onSurfaceVariant,
                    ]))
                case .removed:
                    break
                case .inserted(let text):
                    out.append(NSAttributedString(string: text, attributes: [
                        .font: font, .foregroundColor: Md.Color.onSurface,
                    ]))
                }
            }
        case .continueWriting:
            // 上下文只留几个字：这里是提示「接在哪」，不是让人重读全文
            let tail = String(suggestion.original.suffix(6))
            let head = String(pendingAfter.prefix(6))
            if !tail.isEmpty {
                out.append(NSAttributedString(string: "…\(tail)", attributes: [
                    .font: font, .foregroundColor: AppKitTheme.Semantic.inkFaint,
                ]))
            }
            out.append(NSAttributedString(string: suggestion.replacement, attributes: [
                .font: font, .foregroundColor: Md.Color.onSurface,
            ]))
            if !head.isEmpty {
                out.append(NSAttributedString(string: "\(head)…", attributes: [
                    .font: font, .foregroundColor: AppKitTheme.Semantic.inkFaint,
                ]))
            }
        }
        return out
    }

    enum DiffStep {
        case same(String), removed(String), inserted(String)
    }

    /// 字级 LCS diff。只用于展示，长度上限压在 300 字以内，避免 O(n²) 拖慢面板
    static func diff(_ old: String, _ new: String) -> [DiffStep] {
        let a = Array(old.prefix(300))
        let b = Array(new.prefix(300))
        var table = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        if !a.isEmpty, !b.isEmpty {
            for i in stride(from: a.count - 1, through: 0, by: -1) {
                for j in stride(from: b.count - 1, through: 0, by: -1) {
                    table[i][j] = a[i] == b[j] ? table[i + 1][j + 1] + 1
                                               : max(table[i + 1][j], table[i][j + 1])
                }
            }
        }
        var steps: [DiffStep] = []
        var i = 0, j = 0
        func push(_ step: DiffStep) {
            switch step {
            case .same(let t):
                if case .same(let prev) = steps.last { steps[steps.count - 1] = .same(prev + t) }
                else { steps.append(step) }
            case .removed(let t):
                if case .removed(let prev) = steps.last { steps[steps.count - 1] = .removed(prev + t) }
                else { steps.append(step) }
            case .inserted(let t):
                if case .inserted(let prev) = steps.last { steps[steps.count - 1] = .inserted(prev + t) }
                else { steps.append(step) }
            }
        }
        while i < a.count, j < b.count {
            if a[i] == b[j] {
                push(.same(String(a[i]))); i += 1; j += 1
            } else if table[i + 1][j] >= table[i][j + 1] {
                push(.removed(String(a[i]))); i += 1
            } else {
                push(.inserted(String(b[j]))); j += 1
            }
        }
        while i < a.count { push(.removed(String(a[i]))); i += 1 }
        while j < b.count { push(.inserted(String(b[j]))); j += 1 }
        return steps
    }

    private func dismissSuggestion() {
        polishGeneration += 1
        PolishPanel.shared.hidePanel()
    }

    /// 全角标点转半角。只转标点本身，词里的汉字与字母不动。
    static func halfWidthPunctuation(_ text: String) -> String {
        let map: [Character: Character] = [
            "，": ",", "。": ".", "、": ",", "；": ";", "：": ":",
            "？": "?", "！": "!", "“": "\"", "”": "\"", "「": "\"", "」": "\"",
            "‘": "'", "’": "'",
            "（": "(", "）": ")", "【": "[", "】": "]", "《": "<", "》": ">",
        ]
        return String(text.map { map[$0] ?? $0 })
    }

    private func refresh() {
        // 一次 get_context 取齐 preedit / 候选 / 页码，避免刷新时 5~6 次 context 深拷贝
        let snap = RimeBridge.shared().snapshot()
        let preedit = (snap["preedit"] as? String) ?? ""

        if preedit.isEmpty {
            // 只在真的设过 marked text 时才清。带原文的字段（Finder 重命名）
            // 里反复 setMarkedText("") 会搅乱字段自己的插入点/选区
            if markedTextActive {
                client?.setMarkedText("", selectionRange: NSRange(location: 0, length: 0),
                                      replacementRange: NSRange(location: NSNotFound, length: 0))
                markedTextActive = false
            }
            lastPreedit = ""
            candidates = []
            candidateRimeIndex = []
            lastRawCandidates = []
            lastPanelWords = []
            candidatePanel.hidePanel()
            return
        }
        markedTextActive = true
        if lastPreedit != preedit {
            client?.setMarkedText(preedit,
                                  selectionRange: NSRange(location: (preedit as NSString).length, length: 0),
                                  replacementRange: NSRange(location: NSNotFound, length: 0))
            lastPreedit = preedit
        }
        // 展开：把引擎里的候选全部取出来，放进一个 4 行的滚动视口；
        // 折叠：只显示当前页。翻页键不属于这里——展开后的滚动由 [ ] 顺带完成。
        if expanded {
            if expandedCache.isEmpty { expandedCache = gatherAllCandidates() }
            updateCandidates(expandedCache)
        } else {
            expandedCache = []
            updateCandidates((snap["candidates"] as? [String]) ?? [])
        }
        updatePanel(snapshot: snap)
        // 按键级明细含用户输入原文，默认关（隐私）；抓现场时 BESTINPUT_DEBUG=1
        if Log.verbose {
            Log.write("query: preedit=\(preedit) n=\(candidates.count) top=\(candidates.prefix(5))")
        }
    }

    /// 展开时把引擎的候选全部取出来。向后逐页翻，翻完回到第一页，
    /// 引擎的翻页状态不受影响（选中之后还能接着翻）。
    private func gatherAllCandidates() -> [String] {
        let first = RimeBridge.shared().candidates()
        guard !first.isEmpty else { return [] }
        var all = first
        var advanced = 0
        var pages = 0
        while !RimeBridge.shared().isLastPage() {
            // 硬上限 + 页内容去重：引擎翻页状态不推进时，这里会主线程死循环、无界增长
            guard pages < 32 else { break }
            guard RimeBridge.shared().processKey(UInt32(Key.pageDown), modifiers: 0) else { break }
            let next = RimeBridge.shared().candidates()
            guard !next.isEmpty, next != Array(all.suffix(next.count)) else { break }
            all += next
            advanced += 1
            pages += 1
        }
        for _ in 0 ..< advanced {
            RimeBridge.shared().processKey(UInt32(Key.pageUp), modifiers: 0)
        }
        return all
    }

    /// 选候选。展开态用的是跨页拼接后的全局序号，折叠态只有当前页，
    /// 两者在 librime 里是两个不同的接口，混用会选中没画出来的词。
    private func pickCandidate(at index: Int) {
        // index 是显示下标；映射回 rime 下标再选，避免重排后选错词
        let rimeIndex = candidateRimeIndex.indices.contains(index) ? candidateRimeIndex[index] : index
        if expanded {
            _ = RimeBridge.shared().selectCandidate(UInt(max(0, rimeIndex)))
        } else {
            _ = RimeBridge.shared().selectCandidate(onCurrentPage: UInt(max(0, rimeIndex)))
        }
    }

    /// 按用户词频稳定重排候选：出现过的词按次数降序靠前，其余保持 rime 原序。
    /// 同时写 candidateRimeIndex（显示下标 → rime 下标），选择路径靠它映射回去。
    /// 候选没变就复用上一次的重排结果，避免逐键重复排序
    private func updateCandidates(_ raw: [String]) {
        guard raw != lastRawCandidates else { return }
        lastRawCandidates = raw
        candidates = applyBoost(raw)
    }

    private func applyBoost(_ base: [String]) -> [String] {
        candidateRimeIndex = Array(base.indices)
        guard !base.isEmpty else { return base }
        let counts = UserWords.shared.snapshotCounts()
        guard !counts.isEmpty else { return base }
        // 没有候选命中用户词就不排序，避免每键白排一次
        var matched = false
        for word in base where counts[word] != nil { matched = true; break }
        guard matched else { return base }
        let ordered = base.enumerated().sorted { a, b in
            let ca = counts[a.element] ?? 0
            let cb = counts[b.element] ?? 0
            if ca != cb { return ca > cb }
            return a.offset < b.offset
        }
        candidateRimeIndex = ordered.map { $0.offset }
        return ordered.map { $0.element }
    }

    private func moveWithinRow(_ delta: Int) -> Bool {
        guard !candidates.isEmpty, expanded else { return false }
        let next = highlight + delta
        guard next >= 0, next < candidates.count else { return true }
        highlight = next
        candidatePanel.setHighlight(highlight)
        return true
    }

    private func moveHighlight(_ delta: Int) -> Bool {
        // 没有候选时放行（返回 false）：方向键是系统级导航键，不能因为
        // 没有组合串就被输入法吃掉。与 forward() 里 [ ] 的守卫同一语义。
        guard !candidates.isEmpty else { return false }
        // 第一次按 [ ] 是展开整个面板，之后才是行间移动
        if !expanded {
            expanded = true
            highlight = 0
            expandedCache = gatherAllCandidates()
            candidates = expandedCache
            updatePanel()
            return true
        }
        // 一次跨一整行。移到视口最后一行后再按 ]，面板自己会顺势向下滚动
        // （setHighlight 里对高亮行做了 scrollToVisible），不用额外的翻页键。
        let step = delta * max(1, candidatePanel.columns)
        let next = highlight + step
        if next >= 0, next < candidates.count {
            highlight = next
            candidatePanel.setHighlight(highlight)
        }
        return true
    }

    private func updatePanel(snapshot: [String: Any]? = nil) {
        guard !candidates.isEmpty else {
            candidatePanel.hidePanel()
            return
        }
        let snap = snapshot ?? RimeBridge.shared().snapshot()
        let items = candidates.enumerated().map { (index: $0.offset, word: $0.element) }
        let page = ((snap["pageNo"] as? Int) ?? 0) + 1
        let isLast = (snap["isLastPage"] as? Bool) ?? true
        let hasMore = !isLast || candidates.count > candidatePanel.columns
        let hint: String
        if expanded {
            hint = "[ ] 切换行    数字选当前行    到第 4 行继续按 ] 滚动"
        } else if hasMore {
            hint = "[ ] 展开全部"
        } else if page > 1 {
            hint = "第 \(page) 页"
        } else {
            hint = ""
        }
        highlight = min(highlight, max(0, items.count - 1))
        // 拿不到插入点（零矩形）时不要画到主屏左下角
        let caret = caretRect()
        guard caret != .zero else {
            candidatePanel.hidePanel()
            lastPanelWords = []
            return
        }
        let words = items.map { $0.word }
        if candidatePanel.isVisible,
           words == lastPanelWords,
           expanded == lastPanelExpanded,
           highlight == lastPanelHighlight,
           hint == lastPanelHint,
           hasMore == lastPanelHasMore,
           caret == lastPanelCaret {
            return
        }
        lastPanelWords = words
        lastPanelExpanded = expanded
        lastPanelHighlight = highlight
        lastPanelHint = hint
        lastPanelHasMore = hasMore
        lastPanelCaret = caret
        candidatePanel.show(items: items, hint: hint, near: caret,
                            expanded: expanded, hasMore: hasMore)
        candidatePanel.setHighlight(highlight)
    }

    private func caretRect() -> NSRect {
        // 同一 preedit 内复用：光标随文本变化，preedit 变了自然失效
        if caretCacheKey == lastPreedit, caretCache != .zero { return caretCache }
        var rect = NSRect.zero
        if let client {
            client.attributes(forCharacterIndex: 0, lineHeightRectangle: &rect)
        }
        caretCacheKey = lastPreedit
        caretCache = rect
        // 取不到插入点就返回零矩形：调用方据此不弹窗，而不是自己找个位置
        return rect
    }

    override func cancelComposition() {
        RimeBridge.shared().clearComposition()
        candidates = []
        expandedCache = []
        expanded = false
        highlight = 0
        candidatePanel.hidePanel()
        // 与 refresh() 同一套语义：只在真的设过 marked text 时才清，并复位标志；
        // 无条件 setMarkedText("") 会绕过守卫、搅乱 Finder 重命名这类带原文字段的插入点。
        if markedTextActive {
            client?.setMarkedText("", selectionRange: NSRange(location: 0, length: 0),
                                  replacementRange: NSRange(location: NSNotFound, length: 0))
            markedTextActive = false
        }
    }

    /// 声明输入模式。系统只有认到「输入模式」才会用 tsInputModeMenuIconFileKey 那张图，
    /// 否则一直退回方法级的 tsInputMethodIconFileKey（尺寸小一半）。
    override func modes(_ sender: Any!) -> [AnyHashable: Any]! {
        return [
            "com.yg.inputmethod.BestInput.mode": [
                "TISIntendedLanguage": "zh-Hans",
                "tsInputModePrimaryInScriptKey": true,
                "tsInputModeMenuIconFileKey": "InputMethodIcon.tiff",
                "tsInputModeAlternateMenuIconFileKey": "InputMethodIcon.tiff",
            ],
        ]
    }

    /// 输入法菜单（点菜单栏的输入法图标时展开），加一个「设置…」入口
    override func menu() -> NSMenu! {
        let menu = NSMenu()
        // showPreferences: 是 IMKStateSetting 的官方入口，系统会在输入法菜单里认它
        let item = NSMenuItem(title: "小方输入法 设置…", action: #selector(showPreferences(_:)), keyEquivalent: ",")
        item.target = self
        menu.addItem(item)
        // 中英切换的菜单兜底：切换键没设好/禁用了也能手动切
        let toggle = NSMenuItem(title: AppState.englishMode ? "切换到中文（当前：英文）" : "切换到英文（当前：中文）",
                                action: #selector(toggleEnglishFromMenu(_:)), keyEquivalent: "")
        toggle.target = self
        menu.addItem(toggle)
        return menu
    }

    override func showPreferences(_ sender: Any!) {
        openSettings()
    }

    /// 设置窗口开在**独立进程**里，不在输入法进程里建 UI。
    /// 在输入法进程里直接 present（MainActor.assumeIsolated + NSApp 切策略）会
    /// EXC_BAD_ACCESS（指针认证失败），代价是整台机器的输入法当场失效——
    /// 2026-11-17 的事故：点设置 → 输入法进程崩溃。
    ///
    /// 但不必每次都新起进程：设置进程是常驻的（`--settings` 预热好 网页视图）。
    /// 有存活实例就发通知让它显示窗口（秒开），没有才真正起一个进程。
    @objc func openSettings() {
        if SettingsInstance.runningPID() != nil {
            SettingsInstance.showExisting()
            return
        }
        guard let exe = Bundle.main.executableURL else { return }
        let p = Process()
        p.executableURL = exe
        p.arguments = ["--settings"]
        try? p.run()
    }

    override func activateServer(_ sender: Any!) {
        super.activateServer(sender)
        AppState.activeController = self
        lastPreedit = ""
        comboDown = false
        comboUsed = false
        lastRawCandidates = []
        caretCacheKey = ""
        lastPanelWords = []
        applyAppMode(for: sender)
        candidatePanel.onPick = { [weak self] idx in
            guard let self else { return }
            self.pickCandidate(at: idx)
            self.flushCommit()
            self.refresh()
        }
        // 首次激活就把候选框/徽标窗口和引擎上下文预热，别把开销留到第一个字符
        candidatePanel.prewarm()
        ModeIndicator.shared.prewarm()
        _ = RimeBridge.shared().snapshot()
        RimeBridge.shared().clearComposition()
        refresh()
    }

    override func deactivateServer(_ sender: Any!) {
        comboDown = false
        comboUsed = false
        dismissSuggestion()
        RimeBridge.shared().clearComposition()
        refresh()
        super.deactivateServer(sender)
    }
}
