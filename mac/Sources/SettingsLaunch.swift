import Foundation

/// 「打开设置」时挑一个能跑的可执行文件。
///
/// 为什么需要兜底：pkg 把输入法装到 /Library 之后会删掉用户级副本，而还跑在
/// 用户级副本上的输入法进程没被重启——它的 `Bundle.main.executableURL` 指向一个
/// 已经被删掉的文件，`Process.run()` 直接抛错。原来的代码用 `try?` 吞了错误，
/// 表现就是「点设置没反应」。
enum SettingsLaunch {
    /// 候选可执行文件，按优先级：当前 bundle → 系统级安装 → 用户级安装。
    static func candidates(bundleExecutable: URL?, home: String = NSHomeDirectory()) -> [String] {
        var paths: [String] = []
        if let bundleExecutable { paths.append(bundleExecutable.path) }
        paths.append("/Library/Input Methods/fanginput.app/Contents/MacOS/fanginput")
        paths.append(URL(fileURLWithPath: home)
            .appendingPathComponent("Library/Input Methods/fanginput.app/Contents/MacOS/fanginput").path)
        return paths
    }

    /// 第一个真的能执行的文件。抽成纯函数是为了能测：
    /// 「本进程的包被删了」没法在测试里造，但挑选逻辑可以。
    static func pick(_ paths: [String],
                     isExecutable: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }) -> String? {
        paths.first(where: isExecutable)
    }
}
