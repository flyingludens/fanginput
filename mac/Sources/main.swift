import Carbon
import Cocoa
import InputMethodKit

/// 启动入口。IMKServer 必须在 NSApplication 起来之后、在 applicationDidFinishLaunching
/// 里创建——在 main 里先 new 一个 server 再 run app，NSConnection 没有主 runloop，
/// imklaunchagent 会以 "Refusing connection name" 拒绝连接，按键全部漏给应用。
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var server: IMKServer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let connName = Bundle.main.infoDictionary?["InputMethodConnectionName"] as? String
            ?? "com.yg.inputmethod.fanginput_Connection"
        let bundleID = Bundle.main.bundleIdentifier ?? "com.yg.inputmethod.fanginput"

        server = IMKServer(name: connName, bundleIdentifier: bundleID)
        AppState.server = server
        Log.write("server created: \(connName) ok=\(server != nil)")

        // 引擎是 librime，配置在 ~/Library/Rime。
        // 这里保持主线程同步初始化：librime 的 session API 非线程安全，且 IMK 要在接受
        // 按键前就绪，后台初始化会让 processKey 跨线程访问 session。真正的长耗时只在
        // 首次安装编译词典、或部署产物不同源时自愈重建（日志里有 deployment heal）。
        let t0 = Date()
        RimeBridge.shared().setup()
        Log.write(String(format: "librime setup %.0f ms ready=%@",
                         Date().timeIntervalSince(t0) * 1000,
                         RimeBridge.shared().isReady() ? "yes" : "no"))

        // Cmd+; 触发润色。含 Command 的键到不了 IMK，只能向系统注册热键。
        let ok = AppState.hotKey.register(keyCode: UInt32(kVK_ANSI_Semicolon),
                                          modifiers: [UInt32(cmdKey)]) {
            // 没有活动会话就没有「这句话」，也就没有句首可锚——只记日志，
            // 不开窗。位置不能凭空造。
            if let controller = AppState.activeController {
                controller.requestPolish()
            } else {
                Log.write("polish: 热键触发但没有活动控制器（不弹窗）")
            }
        }
        Log.write("hotkey Cmd+; register=\(ok)")
    }
}

// MARK: - 数字键策略自检

if CommandLine.arguments.contains("--check-keys") {
    typealias A = FangInputController.DigitAction
    var failures = 0

    func expect(_ label: String, _ got: A, _ want: A) {
        if got != want {
            print("FAIL \(label): got \(got) want \(want)")
            failures += 1
        } else {
            print("ok   \(label): \(got)")
        }
    }

    func action(_ n: Int, _ count: Int, _ expanded: Bool, _ highlight: Int) -> A {
        FangInputController.digitAction(for: n, candidateCount: count, expanded: expanded,
                                        highlight: highlight, columns: RimeConfig.columns)
    }

    print("— 折叠（只画一行 6 个）—")
    for n in 1 ... 6 { expect("按 \(n)", action(n, 6, false, 0), .pick(n - 1)) }
    for n in 7 ... 10 { expect("按 \(n % 10) 打声调", action(n, 6, false, 0), .pass) }

    print("— 展开、高亮在第 2 行（index 6）—")
    for n in 1 ... 6 { expect("按 \(n)", action(n, 24, true, 6), .pick(5 + n)) }
    for n in 7 ... 10 { expect("按 \(n % 10) 打声调", action(n, 24, true, 6), .pass) }

    print("— 边界 —")
    expect("无候选按 1", action(1, 0, false, 0), .pass)
    expect("只有 3 个候选按 5", action(5, 3, false, 0), .swallow)
    expect("只有 4 个候选按 4", action(4, 4, false, 0), .pick(3))

    let punctIn = "你好，世界。「引号」"
    let punctOut = Punctuation.halfWidth(punctIn)
    let punctWant = "你好,世界.\"引号\""
    if punctOut == punctWant {
        print("ok   半角标点: \(punctIn) → \(punctOut)")
    } else {
        print("FAIL 半角标点: got \(punctOut) want \(punctWant)")
        failures += 1
    }

    print(failures == 0 ? "\n全部通过" : "\n\(failures) 项不符")
    exit(failures == 0 ? 0 : 1)
}

// MARK: - 命令行

if CommandLine.arguments.contains("--check-update") {
    // 手动验证版本检查：跑一次 tags 请求，把桥上会推给关于页的那份 payload 打出来。
    // 配合 FANGINPUT_UPDATE_URL 指向本地假接口就能离线看「有新版本」长什么样。
    setvbuf(stdout, nil, _IONBF, 0)
    let local = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.0"
    var payload: [String: Any] = [:]
    var ok = false
    var done = false
    UpdateCheck.check { result in
        switch result {
        case .success(let rel):
            payload = ["local": local, "remote": rel.version,
                       "newer": UpdateCheck.isNewer(rel.version, than: local),
                       "url": rel.pageURL.absoluteString,
                       "canInstall": rel.installable != nil && SelfUpdater.canInstall()]
            ok = true
        case .failure(let err):
            payload = ["local": local, "error": err.errorDescription ?? "检查失败"]
        }
        done = true
    }
    // completion 投在主队列上：这里必须转 runloop，不能锁主线程等信号量（会死锁）
    let deadline = Date().addingTimeInterval(15)
    while !done, Date() < deadline {
        RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02))
    }
    let json = (try? JSONSerialization.data(withJSONObject: payload,
                options: [.sortedKeys, .withoutEscapingSlashes]))
        .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    print(done ? json : #"{"error":"15s 内没有回调"}"#)
    exit(ok ? 0 : 1)
}

if CommandLine.arguments.contains("--deploy") {
    // 全量重建部署：用运行时同源的引擎，产物格式必然与加载方一致。
    // 不要用 brew 的 rime_deployer——它是另一份 librime，prism 格式可能是
    // 4.0 而本运行时要 5.0，重建出的产物会被拒收（「只能输入英文」事故）。
    RimeBridge.shared().redeploy()
    let ready = RimeBridge.shared().isReady()
    print("redeploy done, ready=\(ready)")
    fflush(stdout)
    // librime 的全局 Service 在 exit 时析构会崩（Filter 的 shared_ptr 重复释放）
    // 用 ready 决定退出码：SettingsWindow.redeploy() 靠 terminationStatus 判成败，
    // 恒返回 0 会让「部署失败」分支永远走不到。
    _exit(ready ? 0 : 1)
}

if let i = CommandLine.arguments.firstIndex(of: "--rime-test") {
    let probe = (i + 1 < CommandLine.arguments.count) ? CommandLine.arguments[i + 1] : "bushu"
    RimeBridge.shared().setup()
    for ch in probe {
        _ = RimeBridge.shared().processKey(UInt32(ch.asciiValue ?? 0), modifiers: 0)

    }
    print("preedit:", RimeBridge.shared().preedit())
    let firstPage = RimeBridge.shared().candidates()
    print("candidates:", firstPage)
    // 试一下 ] 是翻页还是选末字
    print("page:", RimeBridge.shared().pageNo(), "isLast:", RimeBridge.shared().isLastPage())
    let consumed = RimeBridge.shared().processKey(0x5D, modifiers: 0)
    print("after ]: consumed=\(consumed) preedit=[\(RimeBridge.shared().preedit())] page=\(RimeBridge.shared().pageNo()) commit=\(RimeBridge.shared().takeCommit() ?? "-")")
    _ = RimeBridge.shared().processKey(0x5D, modifiers: 0)
    print("after ]] :", RimeBridge.shared().candidates())
    _ = RimeBridge.shared().processKey(0x5B, modifiers: 0)
    print("after [ :", RimeBridge.shared().candidates())
    // 模拟退格到空
    for _ in 0 ..< probe.count {
        _ = RimeBridge.shared().processKey(0xFF08, modifiers: 0)
    }
    print("after backspaces → preedit:[\(RimeBridge.shared().preedit())] cands:\(RimeBridge.shared().candidates().count) hasComposition:\(RimeBridge.shared().hasComposition())")
    // 不提交：--rime-test 是探针，commit 会写进真实用户词典（用户的学习状态）。
    // 清空组合串结束，保证探针无副作用。
    RimeBridge.shared().clearComposition()
    print("after clear → preedit:[\(RimeBridge.shared().preedit())]")
    fflush(stdout)
    // librime 的全局 Service 在 exit 时析构会崩（Filter 的 shared_ptr 重复释放）
    _exit(0)
}

if let i = CommandLine.arguments.firstIndex(of: "--page-test") {
    // 候选项展开是一屏 4 行：一页几个候选由 page_size 决定，声调键开着时只有 6 个，
    // 所以展开必须向后多取几页拼一屏。这里把每页实际内容与回位结果打出来核对。
    let probe = (i + 1 < CommandLine.arguments.count) ? CommandLine.arguments[i + 1] : "shi"
    RimeBridge.shared().setup()
    for ch in probe {
        _ = RimeBridge.shared().processKey(UInt32(ch.asciiValue ?? 0), modifiers: 0)
    }
    print("page_size=\(RimeConfig.pageSize()) 行数=\(RimeConfig.rowsPerPage)")
    let first = RimeBridge.shared().candidates()
    print("第 1 页 \(first.count) 个: \(Array(first.prefix(6)))")
    var advanced = 0
    while advanced < RimeConfig.rowsPerPage - 1, !RimeBridge.shared().isLastPage() {
        _ = RimeBridge.shared().processKey(0xFF56, modifiers: 0)
        let next = RimeBridge.shared().candidates()
        if next.isEmpty { break }
        print("第 \(advanced + 2) 页 \(next.count) 个: \(Array(next.prefix(6)))")
        advanced += 1
    }
    let gathered = first.count * (advanced + 1)
    for _ in 0 ..< advanced {
        _ = RimeBridge.shared().processKey(0xFF55, modifiers: 0)
    }
    print("聚合 \(advanced + 1) 页 = 约 \(gathered) 个；回位后 pageNo=\(RimeBridge.shared().pageNo()) 当页 \(RimeBridge.shared().candidates().count) 个")
    RimeBridge.shared().clearComposition()
    fflush(stdout)
    _exit(0)
}

if let i = CommandLine.arguments.firstIndex(of: "--polish-llm-test") {
    let arg = (i + 1 < CommandLine.arguments.count) ? CommandLine.arguments[i + 1]
        : "这个这个方案其实吧我觉得挺好的，就是说还要再想想。"
    guard let llm = LLMPolisher.fromDefaults() else {
        print("没有配置模型：先在 设置 → 配置模型 里添加一条")
        exit(1)
    }
    print("模型：\(llm.model)  端点：\(llm.endpoint.absoluteString)")
    print("原句：\(arg)")
    let group = DispatchGroup()
    group.enter()
    let started = Date()
    var produced = false
    llm.suggest(mode: .rewrite, selected: arg, before: arg, after: "") { outcome in
        let spent = Date().timeIntervalSince(started)
        switch outcome {
        case .suggestion(let suggestion):
            produced = true
            print(String(format: "耗时：%.1f 秒", spent))
            print("建议：\(suggestion.replacement)")
        case .nothingToChange:
            print(String(format: "耗时：%.1f 秒（原句已够好，无改动）", spent))
        case .failed(let reason):
            print(String(format: "耗时：%.1f 秒（请求失败：%@）", spent, reason))
        }
        group.leave()
    }
    // 留余量：请求超时 15s，等待 25s，避免超时回调来不及执行就被当成成功
    let finished = group.wait(timeout: .now() + 25)
    exit(finished == .success && produced ? 0 : 1)
}

if let i = CommandLine.arguments.firstIndex(of: "--continue-test") {
    let arg = (i + 1 < CommandLine.arguments.count) ? CommandLine.arguments[i + 1]
        : "这个方案整体可以，不过还有几个问题要处理。"
    // 第二个参数是光标之后的文字；给了它就是要「衔接」而不是「往下写」
    let after = (i + 2 < CommandLine.arguments.count) ? CommandLine.arguments[i + 2] : ""
    guard let llm = LLMPolisher.fromDefaults() else {
        print("没有配置模型")
        exit(1)
    }
    print("光标前：\(arg)")
    if !after.isEmpty { print("光标后：\(after)") }
    let group = DispatchGroup()
    group.enter()
    let started = Date()
    var produced = false
    llm.suggest(mode: .continueWriting, selected: nil, before: arg, after: after) { outcome in
        let spent = Date().timeIntervalSince(started)
        switch outcome {
        case .suggestion(let suggestion):
            produced = true
            print(String(format: "耗时：%.1f 秒", spent))
            print("续写：\(suggestion.replacement)")
        case .nothingToChange:
            print(String(format: "耗时：%.1f 秒（没有可续写的内容）", spent))
        case .failed(let reason):
            print(String(format: "耗时：%.1f 秒（请求失败：%@）", spent, reason))
        }
        group.leave()
    }
    let finished = group.wait(timeout: .now() + 25)
    exit(finished == .success && produced ? 0 : 1)
}

if let i = CommandLine.arguments.firstIndex(of: "--polish-test") {
    // 规则后端的自检：把入参跑一遍，有建议就打印改写与理由
    let text = (i + 1 < CommandLine.arguments.count) ? CommandLine.arguments[i + 1]
        : "这个这个方案其实吧我觉得挺好的，就是说还要再想想。"
    if let s = RulePolisher.apply(text, mode: .rewrite) {
        print("原句：\(s.original)")
        print("建议：\(s.replacement)")
        print("理由：\(s.note)")
    } else {
        print("原句：\(text)")
        print("建议：（无）")
    }
    fflush(stdout)
    _exit(0)
}

if CommandLine.arguments.contains("--preview-polish") {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    DispatchQueue.main.async {
        MainActor.assumeIsolated {
            let old = "这个这个方案其实吧我觉得挺好的，就是说还要再想想。"
            let new = "这个方案整体可行，仍需进一步斟酌。"
            let font = AppKitTheme.fontRaw(Md.Typescale.bodyLarge)
            let body = NSMutableAttributedString()
            let steps = FangInputController.diff(old, new)
            let oldFont = AppKitTheme.fontRaw(Md.Typescale.bodyMedium)
            let oldStyle = NSMutableParagraphStyle()
            oldStyle.paragraphSpacing = AppKitTheme.Metrics.spacing4
            for step in steps {
                switch step {
                case .same(let t):
                    body.append(NSAttributedString(string: t, attributes: [
                        .font: oldFont, .foregroundColor: Md.Color.onSurfaceVariant,
                        .paragraphStyle: oldStyle]))
                case .removed(let t):
                    body.append(NSAttributedString(string: t, attributes: [
                        .font: oldFont, .foregroundColor: AppKitTheme.Semantic.dangerDim,
                        .strikethroughStyle: NSUnderlineStyle.single.rawValue,
                        .paragraphStyle: oldStyle]))
                case .inserted:
                    break
                }
            }
            body.append(NSAttributedString(string: "\n", attributes: [.font: oldFont]))
            for step in steps {
                switch step {
                case .same(let t):
                    body.append(NSAttributedString(string: t, attributes: [
                        .font: font, .foregroundColor: Md.Color.onSurfaceVariant]))
                case .removed:
                    break
                case .inserted(let t):
                    body.append(NSAttributedString(string: t, attributes: [
                        .font: font, .foregroundColor: Md.Color.onSurface]))
                }
            }
            let panel = PolishPanel()
            panel.show(title: "润色 · 模型改写",
                       body: body,
                       hint: "Tab 采纳    Esc 忽略",
                       suggestion: PolishSuggestion(mode: .rewrite,
                                                    original: "这个这个方案其实吧我觉得挺好的，就是说还要再想想。",
                                                    replacement: "这个方案我觉得挺好的，还要再想想。",
                                                    note: "去掉口语填充「其实吧」· 重复了「这个」"),
                       near: NSRect(x: 420, y: 600, width: 2, height: 20))
        }
    }
    app.run()
}

if CommandLine.arguments.contains("--preview-continue") {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    DispatchQueue.main.async {
        MainActor.assumeIsolated {
            let font = AppKitTheme.fontRaw(Md.Typescale.bodyLarge)
            let body = NSMutableAttributedString()
            body.append(NSAttributedString(string: "…个问题要处理。", attributes: [
                .font: font, .foregroundColor: AppKitTheme.Semantic.inkFaint]))
            body.append(NSAttributedString(string: "比如接口文档的更新以及异常回滚机制，这两块需要补充具体说明。", attributes: [
                .font: font, .foregroundColor: Md.Color.onSurface]))
            body.append(NSAttributedString(string: "处理完之后…", attributes: [
                .font: font, .foregroundColor: AppKitTheme.Semantic.inkFaint]))
            let panel = PolishPanel()
            panel.show(title: "续写 · 模型续写", body: body,
                       hint: "Tab 采纳    Esc 忽略",
                       suggestion: PolishSuggestion(mode: .continueWriting,
                                                    original: "这个方案整体可以，不过还有几个问题要处理。",
                                                    replacement: "首先，接口超时策略需要细化，其次异常回滚机制也要明确。",
                                                    note: "模型续写"),
                       near: NSRect(x: 420, y: 500, width: 2, height: 20))
        }
    }
    app.run()
}

if let i = CommandLine.arguments.firstIndex(of: "--preview-candidates") {
    setvbuf(stdout, nil, _IONBF, 0)   // 之后要进 runloop，输出得立刻可见
    // 真实数据预览：跑 rime 取某个输入的全部候选，按展开态画出来
    let input = (i + 1 < CommandLine.arguments.count) ? CommandLine.arguments[i + 1] : "de"
    RimeBridge.shared().setup()
    for ch in input {
        _ = RimeBridge.shared().processKey(UInt32(ch.asciiValue ?? 0), modifiers: 0)
    }
    var all = RimeBridge.shared().candidates()
    var advanced = 0
    while !RimeBridge.shared().isLastPage() {
        _ = RimeBridge.shared().processKey(0xFF56, modifiers: 0)
        let next = RimeBridge.shared().candidates()
        if next.isEmpty { break }
        print("第 \(advanced + 2) 页 pageNo=\(RimeBridge.shared().pageNo()): \(next)")
        all += next
        advanced += 1
    }
    for _ in 0 ..< advanced {
        _ = RimeBridge.shared().processKey(0xFF55, modifiers: 0)
    }
    print("共 \(all.count) 个候选：\(all)")

    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    DispatchQueue.main.async {
        MainActor.assumeIsolated {
            let panel = CandidatePanel()
            panel.show(items: all.enumerated().map { (index: $0.offset, word: $0.element) },
                       hint: "[ ] 切换行    数字选当前行",
                       near: NSRect(x: 200, y: 600, width: 2, height: 20),
                       expanded: true, hasMore: false)
        }
    }
    app.run()
}

if CommandLine.arguments.contains("--preview-panel") {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let words = ["是", "时", "十", "事", "拾", "使", "市", "式", "视", "饰", "史", "诗",
                 "世", "实", "师", "食", "试", "适", "示", "始", "识", "士", "势", "失"]
    DispatchQueue.main.async {
        MainActor.assumeIsolated {
            let panel = CandidatePanel()
            panel.show(items: words.enumerated().map { (index: $0.offset, word: $0.element) },
                       hint: "[ ] 切换行    数字选当前行前 6 个",
                       near: NSRect(x: 300, y: 500, width: 2, height: 20),
                       expanded: true, hasMore: true)
        }
    }
    app.run()
}

if let i = CommandLine.arguments.firstIndex(of: "--dump-native") {
    // 运行期样式快照:把真实原生组件(候选窗 + 润色浮层)建起来,布局后 dump 成 JSON,
    // 供 standards-audit-mcp 的 audit_snapshot 审查。写完即退,不进入常驻。
    setvbuf(stdout, nil, _IONBF, 0)
    let out = (i + 1 < CommandLine.arguments.count) ? CommandLine.arguments[i + 1] : "/tmp/fd-native-snapshot.json"
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    DispatchQueue.main.async {
        MainActor.assumeIsolated {
            let words = ["是", "时", "十", "事", "拾", "使", "市", "式"]
            let cand = CandidatePanel()
            cand.show(items: words.enumerated().map { (index: $0.offset, word: $0.element) },
                      hint: "[ ] 切换行    数字选当前行",
                      near: NSRect(x: 300, y: 500, width: 2, height: 20),
                      expanded: true, hasMore: true)
            let polish = PolishPanel()
            let body = NSMutableAttributedString(
                string: "样式快照取样文本",
                attributes: [.font: AppKitTheme.fontRaw(Md.Typescale.bodyLarge),
                             .foregroundColor: Md.Color.onSurface])
            polish.show(title: "润色 · 快照", body: body, hint: "Tab 采纳    Esc 忽略",
                        suggestion: PolishSuggestion(mode: .rewrite, original: "原", replacement: "改", note: ""),
                        near: NSRect(x: 420, y: 500, width: 2, height: 20))
        }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
        let ok = StyleSnapshot.writeAll(to: out)
        FileHandle.standardError.write("[style-snapshot] \(out) ok=\(ok)\n".data(using: .utf8)!)
        _exit(ok ? 0 : 1)
    }
    app.run()
    exit(0)
}

if CommandLine.arguments.contains("--option-test") {
    setvbuf(stdout, nil, _IONBF, 0)   // 崩了也要看到崩之前打到哪一步
    RimeBridge.shared().setup()
    // 自检会改动运行时选项，结束前必须还原，避免 save_options 时写回用户真实配置
    let s2tBefore = RimeBridge.shared().getOption("s2t")
    let emojiBefore = RimeBridge.shared().getOption("emoji")
    let asciiBefore = RimeBridge.shared().getOption("ascii_punct")
    func type(_ text: String) -> [String] {
        RimeBridge.shared().clearComposition()
        for ch in text {
            _ = RimeBridge.shared().processKey(UInt32(ch.asciiValue ?? 0), modifiers: 0)
        }
        return RimeBridge.shared().candidates()
    }
    print("s2t 初始 = \(RimeBridge.shared().getOption("s2t"))")
    print("简体 hanzi:", Array(type("hanzi").prefix(3)))
    RimeBridge.shared().setOption("s2t", value: true)
    print("繁体 hanzi:", Array(type("hanzi").prefix(3)))
    RimeBridge.shared().setOption("s2t", value: false)
    print("emoji 初始 = \(RimeBridge.shared().getOption("emoji"))")
    print("表情 笑:", Array(type("xiao").prefix(4)))
    RimeBridge.shared().setOption("emoji", value: true)
    print("开表情 xiao:", Array(type("xiao").prefix(4)))
    print("ascii_punct 初始 = \(RimeBridge.shared().getOption("ascii_punct"))")
    RimeBridge.shared().clearComposition()
    _ = RimeBridge.shared().processKey(0x2C, modifiers: 0)
    print("逗号:", RimeBridge.shared().takeCommit() ?? "(未上屏)")
    print("set ascii_punct 前")
    RimeBridge.shared().setOption("ascii_punct", value: true)
    print("set ascii_punct 后 get=\(RimeBridge.shared().getOption("ascii_punct"))")
    RimeBridge.shared().clearComposition()
    _ = RimeBridge.shared().processKey(0x2C, modifiers: 0)
    print("英标逗号:", RimeBridge.shared().takeCommit() ?? "(未上屏)")
    // 还原探测前的选项值
    RimeBridge.shared().setOption("s2t", value: s2tBefore)
    RimeBridge.shared().setOption("emoji", value: emojiBefore)
    RimeBridge.shared().setOption("ascii_punct", value: asciiBefore)
    RimeBridge.shared().clearComposition()
    fflush(stdout)
    _exit(0)
}

if CommandLine.arguments.contains("--import-dict") {
    guard let i = CommandLine.arguments.firstIndex(of: "--import-dict"),
          i + 1 < CommandLine.arguments.count else {
        print("用法: --import-dict <词库文件路径>")
        exit(1)
    }
    let path = CommandLine.arguments[i + 1]
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    MainActor.assumeIsolated {
        do {
            let name = try RimeConfig.importDictionary(from: URL(fileURLWithPath: path))
            print("已导入: \(name)")
        } catch {
            print("失败: \(error.localizedDescription)")
        }
    }
    exit(0)
}

if CommandLine.arguments.contains("--register") {
    // 候选窗只有一套布局：一页 6 个，数字 1–6 选当前行，7/8/9/0 打声调。
    // 配置里是别的值（比如一页 24 个会让引擎拿 7–0 去选第 7–10 个，界面根本画不到
    // 那些位置）时在这里校正并重新部署一次。
    let fixed = RimeConfig.columns
    let current = RimeConfig.pageSize()
    if current != fixed {
        RimeConfig.setPageSize(fixed)
        print("page_size: \(current) → \(fixed)，重新部署…")
        RimeBridge.shared().redeploy()
    }
    let url = Bundle.main.bundleURL
    print("TISRegisterInputSource(\(url.path)) = \(InputSource.register(bundleURL: url))")
    // 父条目和模式条目都要启用：系统设置的「添加」列表按父条目列输入法，
    // 只启用模式条目时设置面板和菜单里都看不到它。
    print("enable parent = \(InputSource.enableParent())")
    if let s = InputSource.findMode() {
        print("enable = \(InputSource.enable(s)) enabled = \(InputSource.isEnabled(s))")
    } else {
        print("注册后仍查不到：新 bundle id 需要重新登录一次")
    }
    exit(0)
}

if CommandLine.arguments.contains("--check-source") {
    exit(InputSource.check())
}

if CommandLine.arguments.contains("--activate") {
    // 选模式条目：父条目不可选中，选它返回成功但不会真的切过去。
    guard let s = InputSource.findMode() else {
        print("未注册：先跑 --register")
        exit(1)
    }
    InputSource.enableParent()
    InputSource.enable(s)
    print("select = \(InputSource.select(s))")
    exit(InputSource.isSelected(s) ? 0 : 2)
}

if CommandLine.arguments.contains("--model-config") {
    let app = NSApplication.shared
    app.setActivationPolicy(.regular)
    app.activate(ignoringOtherApps: true)
    DispatchQueue.main.async { MainActor.assumeIsolated { ModelEditorWindow.shared.present(profile: nil) } }
    app.run()
    exit(0)
}

if CommandLine.arguments.contains("--model-config-edit") {
    let app = NSApplication.shared
    app.setActivationPolicy(.regular)
    app.activate(ignoringOtherApps: true)
    DispatchQueue.main.async { MainActor.assumeIsolated { ModelEditorWindow.shared.present(profile: nil) } }
    app.run()
    exit(0)
}

if CommandLine.arguments.contains("--settings") {
    let app = NSApplication.shared
    // 常驻的设置进程：先预热（建好隐藏窗口并开始加载），真正显示时再抢焦点。
    // 不再一进来就 activate——避免“进程刚起、页面还没画”就弹一个空窗口到前台。
    app.setActivationPolicy(.regular)
    DispatchQueue.main.async { MainActor.assumeIsolated {
        SettingsWebView.shared.prewarm()
        SettingsWebView.shared.present()
    } }
    app.run()
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
