import Foundation

/// 日志写到 ~/Library/Logs/BestInput.log。
///
/// 必须同步写：之前用异步队列，进程退出或句柄竞争时整段丢失，
/// 排查时就变成了"日志空 = 代码没跑"，把方向带偏。这点 IO 的开销远小于误判的代价。
///
/// 隐私与体积：日志内容含用户输入的中文。按键级明细（preedit、候选）默认不记，
/// 只在 BESTINPUT_DEBUG=1 时打开（读环境变量而不是配置文件，是为了临时抓一次
/// 现场不用改配置重启两轮）；默认记录的上屏行也一样敏感，反馈问题时只贴需要的行。
/// 文件超过 1MB 自动滚动到 .log.1，避免常年打字把日志养成几百 MB。
enum Log {
    static let url: URL = {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("BestInput.log")
    }()

    static let verbose = ProcessInfo.processInfo.environment["BESTINPUT_DEBUG"] == "1"

    private static let maxBytes = 1_000_000

    private static let stamp: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        // 日志按 1MB 滚动、通常会跨多天：只有时间戳无法判断是哪一天。
        f.formatOptions = [.withFullDate, .withTime, .withColonSeparatorInTime,
                           .withDashSeparatorInDate, .withSpaceBetweenDateAndTime]
        return f
    }()

    private static let lock = NSLock()

    static func write(_ message: String) {
        lock.lock()
        defer { lock.unlock() }
        rotateIfNeeded()
        let line = "[\(stamp.string(from: Date()))] \(message)\n"
        guard let data = line.data(using: .utf8) else { return }
        ensureFile()
        // 用 throwing 的 write(contentsOf:)：FileHandle.write(_:) 是非 throwing 的
        // ObjC -writeData: 映射，磁盘满/句柄失效时抛 NSException、try? 捕获不到会崩进程。
        guard let h = try? FileHandle(forWritingTo: url) else { return }
        do {
            try h.seekToEnd()
            try h.write(contentsOf: data)
            try h.close()
        } catch {
            try? h.close()
        }
    }

    /// 日志含用户输入的中文，创建即 0600，避免同机其它账户可读；
    /// 统一保证文件存在后再 append（覆盖写会截断历史日志）。
    private static func ensureFile() {
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) {
            fm.createFile(atPath: url.path, contents: nil,
                          attributes: [.posixPermissions: 0o600])
        } else {
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        }
    }

    /// 只在持锁时调用。
    private static func rotateIfNeeded() {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? Int, size > maxBytes else { return }
        let old = url.deletingPathExtension().appendingPathExtension("log.1")
        try? FileManager.default.removeItem(at: old)
        try? FileManager.default.moveItem(at: url, to: old)
    }
}

/// RimeBridge.mm（ObjC 侧）写同一份日志的桥。顶层函数不能标 @objc，借用一个类。
/// @objc(...) 钉死运行时名：否则 Swift 生成带模块前缀的符号，ObjC 侧对不上。
@objc(ObjCLogBridge)
final class ObjCLogBridge: NSObject {
    @objc static func write(_ message: String) {
        Log.write(message)
    }
}
