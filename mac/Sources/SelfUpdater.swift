import Foundation

/// 应用内自更新：下载发布包里能就地安装的那一个，校验后用一份**脱离本进程**的
/// 助手脚本替换 `~/Library/Input Methods/fanginput.app`，再重新拉起输入法。
///
/// 为什么必须是脱离进程的助手：替换目标正是设置进程自己所在的 bundle。
/// 自己覆盖自己会在下一次读取磁盘时炸（代码段与资源都是映射中的文件），
/// 而且输入法本体进程还开着。所以只做三件事：下载、校验、写助手，然后退出。
///
/// 为什么用 zip 而不是 pkg/dmg：用户级安装目录（~/Library/Input Methods）不需要
/// 管理员权限；pkg 装的是 /Library，安装器要 root，做不到「点一下就完成」。
enum SelfUpdater {
    static let bundleID = "com.yg.inputmethod.fanginput"

    enum Failure: LocalizedError {
        case notWritable(String)
        case download(String)
        case unpack(String)
        case badBundle(String)
        case install(String)

        var errorDescription: String? {
            switch self {
            case .notWritable(let path): return "这个安装位置不能就地更新：\(path)"
            case .download(let m): return "下载失败：\(m)"
            case .unpack(let m): return "安装包解不开：\(m)"
            case .badBundle(let m): return "安装包校验不过：\(m)"
            case .install(let m): return "安装没完成：\(m)"
            }
        }
    }

    /// 要替换的 bundle：**正在运行的这一份**。
    /// 手动验证时用 `FANGINPUT_INSTALL_DIR` 指到一个临时目录，就不必拿真实安装目录做实验。
    static var installDir: URL {
        resolveInstallDir(env: ProcessInfo.processInfo.environment["FANGINPUT_INSTALL_DIR"],
                          bundleURL: Bundle.main.bundleURL,
                          home: NSHomeDirectory())
    }

    /// 目标解析。抽成纯函数是为了能测：直接写死用户级路径会在 pkg 系统级安装时
    /// 多装出一份 ~/Library 副本，系统级那份还留在原地，两个输入法进程抢同一个 session。
    static func resolveInstallDir(env: String?, bundleURL: URL?, home: String) -> URL {
        if let env, !env.isEmpty { return URL(fileURLWithPath: env) }
        let userPath = URL(fileURLWithPath: home).appendingPathComponent("Library/Input Methods/fanginput.app")
        let systemPath = URL(fileURLWithPath: "/Library/Input Methods/fanginput.app")
        if let bundleURL, bundleURL.pathExtension == "app" {
            let path = bundleURL.resolvingSymlinksInPath().path
            for candidate in [systemPath, userPath] where path == candidate.path {
                return candidate
            }
        }
        return userPath
    }

    static var installParent: URL { installDir.deletingLastPathComponent() }

    /// 能不能就地装：父目录得存在且可写。系统级安装（/Library/Input Methods）
    /// 要管理员，不在这里硬来，交回发布页。
    static func canInstall() -> Bool {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: installParent.path, isDirectory: &isDir), isDir.boolValue else {
            return false
        }
        return fm.isWritableFile(atPath: installParent.path)
    }

    /// 装好的那份当前版本（读不到就 nil）
    static var installedVersion: String? {
        Bundle(url: installDir)?.infoDictionary?["CFBundleShortVersionString"] as? String
    }

    /// 阶段回推给界面：下载（带进度）/ 校验 / 安装
    enum Status {
        case downloading(fraction: Double, received: Int64, total: Int64)
        case verifying
        case installing
    }

    /// 一份包的签名身份。
    enum Signature: Equatable {
        case adhoc
        case team(String)

        /// 新包能不能替换当前这份。
        ///
        /// - 两边都有 Team：必须同一个，防止换成别人签的包；
        /// - ad-hoc → 有 Team：**允许**。本项目日常 `install.sh` 装的是 ad-hoc 包，
        ///   发布产物却用本机证书签名；从「没有身份」升到「有身份」是加强，不是降级。
        ///   不放开这条，本地装的包永远收不到签名发布的更新。
        /// - 有 Team → ad-hoc：拒绝，等于把签名身份丢掉。
        static func allowsReplacing(current: Signature, with new: Signature) -> Bool {
            switch (current, new) {
            case (.team(let a), .team(let b)): return a == b
            case (.adhoc, _): return true
            case (.team, .adhoc): return false
            }
        }

        var described: String {
            switch self {
            case .adhoc: return "ad-hoc"
            case .team(let id): return "Team \(id)"
            }
        }
    }

    /// 一次下载的可取消句柄。取消后不再回调 completion——
    /// 页面自己已经把「下载中」清掉了，再回一条「已取消」只会画成失败。
    final class StagedTask {
        let workDir: URL
        fileprivate let downloader: Downloader
        private(set) var isCancelled = false

        init(workDir: URL, downloader: Downloader) {
            self.workDir = workDir
            self.downloader = downloader
        }

        func cancel() {
            isCancelled = true
            downloader.cancel()
            try? FileManager.default.removeItem(at: workDir)
        }
    }

    /// 下载并校验过、等着被装上的东西
    struct Staged {
        let version: String
        let newApp: URL      // 解压出来的 fanginput.app
        let workDir: URL     // 临时目录（助手装完自己删）
        let helper: URL
        let logURL: URL
    }

    // MARK: - 下载与校验

    /// 下载 → 解压 → 校验身份/版本/签名，全部通过才返回 Staged。
    /// 回调都在主线程；status 给界面用（下载带进度）。
    /// - Returns: 可取消句柄；安装目录不可写时返回 nil（此时 completion 已经带回失败）。
    @discardableResult
    static func stage(version: String, asset: UpdateCheck.Asset,
                      status: @escaping (Status) -> Void,
                      completion: @escaping (Result<Staged, Failure>) -> Void) -> StagedTask? {
        let fm = FileManager.default
        let finish: (Result<Staged, Failure>) -> Void = { r in
            DispatchQueue.main.async { completion(r) }
        }
        let report: (Status) -> Void = { s in DispatchQueue.main.async { status(s) } }

        guard canInstall() else {
            finish(.failure(.notWritable(installDir.path)))
            return nil
        }
        // 临时目录放在目标旁边：同一卷，最后那步替换才能用 mv 原子完成
        let work = installParent.appendingPathComponent(".fanginput-update-\(UUID().uuidString.prefix(8))")
        do {
            try fm.createDirectory(at: work, withIntermediateDirectories: true)
        } catch {
            finish(.failure(.install("建不了临时目录：\(error.localizedDescription)")))
            return nil
        }

        let zip = work.appendingPathComponent("update.zip")
        let downloader = Downloader(url: asset.url, destination: zip) { received, total in
            report(.downloading(fraction: total > 0 ? Double(received) / Double(total) : 0,
                                received: received, total: total))
        } onDone: { result in
            switch result {
            case .failure(let failure):
                finish(.failure(failure))
            case .success:
                report(.verifying)
                // 解压与校验不占主线程：zip 解包 + codesign 调用是同步阻塞的
                DispatchQueue.global(qos: .userInitiated).async {
                    verifyDownloaded(version: version, work: work, zip: zip, finish: finish)
                }
            }
        }
        let staged = StagedTask(workDir: work, downloader: downloader)
        downloader.start()
        return staged
    }

    /// 解压 → 校验身份/版本/签名。失败时保留临时目录（日志与包都还在，好排查）。
    private static func verifyDownloaded(version: String, work: URL, zip: URL,
                                         finish: @escaping (Result<Staged, Failure>) -> Void) {
        let fm = FileManager.default
        let unpacked = work.appendingPathComponent("unpacked")
        do {
            try fm.createDirectory(at: unpacked, withIntermediateDirectories: true)
            try run("/usr/bin/ditto", ["-x", "-k", zip.path, unpacked.path])
        } catch {
            finish(.failure(.unpack(error.localizedDescription)))
            return
        }
        guard let app = firstApp(in: unpacked) else {
            finish(.failure(.badBundle("包里没有 .app")))
            return
        }
        guard let bundle = Bundle(url: app),
              bundle.infoDictionary?["CFBundleIdentifier"] as? String == bundleID else {
            finish(.failure(.badBundle("包里的程序不是 fanginput")))
            return
        }
        let got = bundle.infoDictionary?["CFBundleShortVersionString"] as? String ?? "(无)"
        guard got == version else {
            finish(.failure(.badBundle("包里版本是 \(got)，不是要装的 \(version)")))
            return
        }
        do {
            try verifySignature(of: app)
        } catch let e as Failure {
            finish(.failure(e))
            return
        } catch {
            finish(.failure(.badBundle(error.localizedDescription)))
            return
        }
        try? fm.removeItem(at: zip)
        // 日志放在目标旁边而不是临时目录里：装完临时目录会删掉，
        // 失败时的日志恰恰是最需要的（重建后仍留在原地）。
        let log = installParent.appendingPathComponent(".fanginput-update.log")
        let helper = work.appendingPathComponent("apply.sh")
        finish(.success(Staged(version: version, newApp: app, workDir: work,
                               helper: helper, logURL: log)))
    }

    /// 把助手脚本落盘并后台执行。调用方紧接着就该退出（设置窗会关掉）。
    static func install(_ staged: Staged) throws {
        let script = helperScript(target: installDir.path,
                                  newApp: staged.newApp.path,
                                  work: staged.workDir.path,
                                  log: staged.logURL.path)
        try script.write(to: staged.helper, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755],
                                              ofItemAtPath: staged.helper.path)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [staged.helper.path]
        // 不接管道：助手要比本进程活得久，任何 pipe 都会随本进程退出而断
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
    }

    /// 助手脚本。单独抽成函数是为了能在测试里把同一份脚本拿来真跑一遍
    /// （tests/self_update_install_test.sh）。
    static func helperScript(target: String, newApp: String, work: String, log: String) -> String {
        let lsregister = "/System/Library/Frameworks/CoreServices.framework/Frameworks/"
            + "LaunchServices.framework/Support/lsregister"
        return """
        #!/bin/bash
        # 更新助手（由 fanginput 设置窗在退出前生成）。
        # 等旧进程退出 → 替换 bundle（失败回滚）→ 刷新 LaunchServices → 重新拉起。
        set -u
        TARGET=\(quote(target))
        NEW=\(quote(newApp))
        WORK=\(quote(work))
        LOG=\(quote(log))
        exec >>"$LOG" 2>&1
        echo "[update] start $(date)"
        # 等设置窗自己关掉；最多 10 秒，之后强制结束残留的输入法进程
        for _ in $(seq 1 100); do
          pgrep -f "$TARGET/Contents/MacOS/fanginput" >/dev/null || break
          sleep 0.1
        done
        pkill -f "$TARGET/Contents/MacOS/fanginput" 2>/dev/null || true
        sleep 0.3
        BACKUP="$TARGET.backup"
        rm -rf "$BACKUP"
        if ! mv "$TARGET" "$BACKUP"; then
          echo "[update] 旧包挪不动，放弃"
          exit 1
        fi
        if ditto "$NEW" "$TARGET"; then
          rm -rf "$BACKUP"
          echo "[update] installed $(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$TARGET/Contents/Info.plist" 2>/dev/null)"
        else
          echo "[update] 复制失败，回滚"
          rm -rf "$TARGET"
          mv "$BACKUP" "$TARGET"
          exit 1
        fi
        xattr -cr "$TARGET" 2>/dev/null || true
        [ -x \(quote(lsregister)) ] && \(quote(lsregister)) -f "$TARGET" 2>/dev/null || true
        open -g "$TARGET" 2>/dev/null || true
        rm -rf "$WORK"
        echo "[update] done $(date)"
        """
    }

    // MARK: - 下载

    /// 下载用的会话配置。测试把它换成带自定义 URLProtocol 的配置，
    /// 免得为了量进度真去连一次网（URLProtocol.registerClass 只对 shared session 生效）。
    static var downloadConfiguration: URLSessionConfiguration = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 60   // 下载比查询宽：慢网下可能要几十秒
        return config
    }()

    /// 带进度的下载器：URLSessionDownloadDelegate 拿字节数，完成后把文件搬到 destination。
    /// 取消时不回调 onDone（由 StagedTask 负责清场）。
    final class Downloader: NSObject, URLSessionDownloadDelegate {
        private let url: URL
        private let destination: URL
        private let onProgress: (Int64, Int64) -> Void
        private let onDone: (Result<Void, Failure>) -> Void
        private var session: URLSession?
        private var task: URLSessionDownloadTask?
        private var finished = false
        /// 上一次报出去的整数百分比。下载回调按包触发，1.7 MB 能到上千次；
        /// 每次都推给页面会让它整页重渲染，所以只在百分比真的变了才报。
        private var reportedPercent = -1

        init(url: URL, destination: URL,
                         onProgress: @escaping (Int64, Int64) -> Void,
                         onDone: @escaping (Result<Void, Failure>) -> Void) {
            self.url = url
            self.destination = destination
            self.onProgress = onProgress
            self.onDone = onDone
            super.init()
        }

        func start() {
            let queue = OperationQueue()
            queue.maxConcurrentOperationCount = 1
            let session = URLSession(configuration: SelfUpdater.downloadConfiguration,
                                     delegate: self, delegateQueue: queue)
            self.session = session
            var request = URLRequest(url: url)
            request.timeoutInterval = 60   // 下载比查询宽：Zip 可能在慢网下要几十秒
            let task = session.downloadTask(with: request)
            self.task = task
            task.resume()
        }

        func cancel() {
            finished = true
            task?.cancel()
            session?.invalidateAndCancel()
        }

        func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                        didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                        totalBytesExpectedToWrite: Int64) {
            guard !finished else { return }
            let percent = totalBytesExpectedToWrite > 0
                ? Int(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite) * 100)
                : -1
            guard percent != reportedPercent else { return }
            reportedPercent = percent
            onProgress(totalBytesWritten, totalBytesExpectedToWrite)
        }

        func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                        didFinishDownloadingTo location: URL) {
            guard !finished else { return }
            if let code = (downloadTask.response as? HTTPURLResponse)?.statusCode,
               !(200..<300).contains(code) {
                finish(.failure(.download("HTTP \(code)")))
                return
            }
            do {
                try? FileManager.default.removeItem(at: destination)
                try FileManager.default.moveItem(at: location, to: destination)
                finish(.success(()))
            } catch {
                finish(.failure(.download("临时文件搬不动：\(error.localizedDescription)")))
            }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            guard !finished else { return }
            let code = (error as NSError?)?.code
            if code == NSURLErrorCancelled { return }   // 取消不回调
            if let error {
                finish(.failure(.download(error.localizedDescription)))
            } else {
                finish(.success(()))
            }
        }

        private func finish(_ result: Result<Void, Failure>) {
            guard !finished else { return }
            finished = true
            session?.finishTasksAndInvalidate()
            onDone(result)
        }
    }

    // MARK: - 私有

    private static func quote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    @discardableResult
    private static func run(_ path: String, _ args: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = args
        let pipe = Pipe()
        process.standardError = pipe
        process.standardOutput = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let text = String(data: data, encoding: .utf8) ?? ""
        guard process.terminationStatus == 0 else {
            throw Failure.install(text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return text
    }

    private static func firstApp(in dir: URL) -> URL? {
        let contents = (try? FileManager.default.contentsOfDirectory(at: dir,
            includingPropertiesForKeys: nil)) ?? []
        return contents.first { $0.pathExtension == "app" }
    }

    /// 签名校验：签名必须完好，且签名身份的变更要过 `Signature.allowsReplacing`。
    ///
    /// 不做 Gatekeeper 校验（spctl）：本项目产物可能是 ad-hoc 或 Apple Development 签名，
    /// spctl 必然拒；这里要挡的是「换上一个身份不对的包」，不是「有没有公证」。
    private static func verifySignature(of app: URL) throws {
        _ = try run("/usr/bin/codesign", ["--verify", "--strict", "--deep", app.path])
        let newSignature = try signature(of: app)
        // 目标还不存在（全新安装）时没有可比对象，按 ad-hoc 处理
        let currentSignature = (try? signature(of: installDir)) ?? .adhoc
        guard Signature.allowsReplacing(current: currentSignature, with: newSignature) else {
            throw Failure.badBundle("签名身份不被接受（当前 \(currentSignature.described)，"
                                    + "新包 \(newSignature.described)）")
        }
    }

    /// 从 `codesign -dvvv` 的输出里读签名身份。
    private static func signature(of app: URL) throws -> Signature {
        let info = try run("/usr/bin/codesign", ["-dvvv", app.path])
        for line in info.split(separator: "\n") where line.hasPrefix("TeamIdentifier=") {
            let value = line.split(separator: "=", maxSplits: 1).last.map(String.init) ?? ""
            return value.isEmpty || value == "not set" ? .adhoc : .team(value)
        }
        if info.contains("Signature=adhoc") { return .adhoc }
        throw Failure.badBundle("读不出签名身份")
    }
}
