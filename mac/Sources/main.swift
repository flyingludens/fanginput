import Cocoa
import InputMethodKit

/// 启动入口。IMKServer 必须在 NSApplication 起来之后、在 applicationDidFinishLaunching
/// 里创建——在 main 里先 new 一个 server 再 run app，NSConnection 没有主 runloop，
/// imklaunchagent 会以 "Refusing connection name" 拒绝连接，按键全部漏给应用。
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var server: IMKServer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let connName = Bundle.main.infoDictionary?["InputMethodConnectionName"] as? String
            ?? "com.yg.inputmethod.BestInput_Connection"
        let bundleID = Bundle.main.bundleIdentifier ?? "com.yg.inputmethod.BestInput"

        server = IMKServer(name: connName, bundleIdentifier: bundleID)
        AppState.server = server
        Log.write("server created: \(connName) ok=\(server != nil)")

        // 引擎是 librime，配置在 ~/Library/Rime
        let t0 = Date()
        RimeBridge.shared().setup()
        Log.write(String(format: "librime setup %.0f ms ready=%@",
                         Date().timeIntervalSince(t0) * 1000,
                         RimeBridge.shared().isReady() ? "yes" : "no"))
    }
}

// MARK: - 数字键策略自检

if CommandLine.arguments.contains("--check-keys") {
    typealias A = BestInputController.DigitAction
    var failures = 0

    func expect(_ label: String, _ got: A, _ want: A) {
        if got != want {
            print("FAIL \(label): got \(got) want \(want)")
            failures += 1
        } else {
            print("ok   \(label): \(got)")
        }
    }

    func action(_ n: Int, _ count: Int, _ expanded: Bool, _ highlight: Int, _ toneKeys: Bool) -> A {
        BestInputController.digitAction(for: n, candidateCount: count, expanded: expanded,
                                        highlight: highlight, columns: RimeConfig.columns,
                                        toneKeys: toneKeys)
    }

    print("— 一页 4 行 24 个、折叠（只画第一行）—")
    for n in 1 ... 6 { expect("按 \(n)", action(n, 24, false, 0, false), .pick(n - 1)) }
    for n in 7 ... 10 { expect("按 \(n % 10)", action(n, 24, false, 0, false), .swallow) }

    print("— 同上、展开且高亮在第 2 行（index 6）—")
    for n in 1 ... 6 { expect("按 \(n)", action(n, 24, true, 6, false), .pick(5 + n)) }
    for n in 7 ... 10 { expect("按 \(n % 10)", action(n, 24, true, 6, false), .swallow) }

    print("— 一页 6 个（声调模式）、折叠 —")
    for n in 1 ... 6 { expect("按 \(n)", action(n, 6, false, 0, true), .pick(n - 1)) }
    for n in 7 ... 10 { expect("按 \(n % 10)", action(n, 6, false, 0, true), .pass) }

    print("— 边界 —")
    expect("无候选按 1", action(1, 0, false, 0, false), .pass)
    expect("只有 3 个候选按 5", action(5, 3, false, 0, false), .swallow)
    expect("只有 4 个候选按 4", action(4, 4, false, 0, false), .pick(3))

    print(failures == 0 ? "\n全部通过" : "\n\(failures) 项不符")
    exit(failures == 0 ? 0 : 1)
}

// MARK: - 命令行

if CommandLine.arguments.contains("--deploy") {
    // 全量重建部署：用运行时同源的引擎，产物格式必然与加载方一致。
    // 不要用 brew 的 rime_deployer——它是另一份 librime，prism 格式可能是
    // 4.0 而本运行时要 5.0，重建出的产物会被拒收（「只能输入英文」事故）。
    RimeBridge.shared().redeploy()
    print("redeploy done, ready=\(RimeBridge.shared().isReady())")
    fflush(stdout)
    // librime 的全局 Service 在 exit 时析构会崩（Filter 的 shared_ptr 重复释放）
    _exit(0)
}

if let i = CommandLine.arguments.firstIndex(of: "--rime-test") {
    let probe = (i + 1 < CommandLine.arguments.count) ? CommandLine.arguments[i + 1] : "bushu"
    RimeBridge.shared().setup()
    for ch in probe {
        _ = RimeBridge.shared().processKey(UInt16(ch.asciiValue ?? 0), modifiers: 0)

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

if let i = CommandLine.arguments.firstIndex(of: "--import-dict"),
   i + 1 < CommandLine.arguments.count {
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
    let url = Bundle.main.bundleURL
    print("TISRegisterInputSource(\(url.path)) = \(InputSource.register(bundleURL: url))")
    if let s = InputSource.find() {
        print("enable = \(InputSource.enable(s)) enabled = \(InputSource.isEnabled(s))")
    } else {
        print("注册后仍查不到：新 bundle id 需要重新登录一次")
    }
    exit(0)
}

if CommandLine.arguments.contains("--check-source") {
    exit(InputSource.check())
}

if CommandLine.arguments.contains("--settings") {
    let app = NSApplication.shared
    app.setActivationPolicy(.regular)
    app.activate(ignoringOtherApps: true)
    DispatchQueue.main.async { MainActor.assumeIsolated { SettingsWindow.shared.present() } }
    app.run()
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
