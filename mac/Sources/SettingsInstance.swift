import Foundation
import Darwin

/// 设置窗口单实例。
///
/// 原来每次“打开设置”都在输入法进程里 `Process().run()` 起一个新的 `--settings` 进程：
/// 冷启动 dyld + WebKit + WebContent 子进程，再解析/注册一整套组件 bundle——因此每次
/// 打开都要等一整套冷启动，且窗口先弹出后加载，先看到一段空白。
///
/// 现在改成：**一个常驻的 `--settings` 进程**持有预热好的 网页视图。输入法侧打开时先看
/// 有没有存活实例——有就发一条跨进程通知让它把窗口显示出来，没有才真正起进程。
/// 进程退出前会留下 pid 文件；这里用 pid + 可执行路径双重校验，避免 pid 复用误判。
enum SettingsInstance {
    /// 唤起已常驻设置窗口的通知名（跨进程，DistributedNotificationCenter）。
    static let showNotification = Notification.Name("com.yg.inputmethod.BestInput.showSettings")

    static var pidFileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        let dir = base.appendingPathComponent("BestInput", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("settings.pid")
    }

    /// 本进程登记为设置实例（写入自己的 pid）。
    static func registerCurrent() {
        try? "\(getpid())".write(to: pidFileURL, atomically: true, encoding: .utf8)
    }

    static func unregister() {
        try? FileManager.default.removeItem(at: pidFileURL)
    }

    /// 返回存活的设置进程 pid；用 `proc_pidpath` 确认可执行路径确实属于 BestInput，
    /// 防止「旧 pid 被别的进程复用」导致误判为“已运行”。
    static func runningPID() -> pid_t? {
        guard let raw = try? String(contentsOf: pidFileURL, encoding: .utf8),
              let pid = pid_t(raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              pid > 0 else { return nil }
        if kill(pid, 0) != 0 { return nil }   // 进程不存在
        var buffer = [CChar](repeating: 0, count: 4096)
        let len = buffer.withUnsafeMutableBytes { proc_pidpath(pid, $0.baseAddress, UInt32($0.count)) }
        guard len > 0 else { return nil }
        let path = String(cString: buffer)
        return (path.contains("fanginput") || path.contains("BestInput")) ? pid : nil
    }

    /// 唤起已常驻的设置进程（让它把窗口显示出来）。
    static func showExisting() {
        DistributedNotificationCenter.default().postNotificationName(
            showNotification, object: nil, userInfo: nil, deliverImmediately: true)
    }
}
