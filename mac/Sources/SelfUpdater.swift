import CryptoKit
import Foundation
import Security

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

    /// 能不能就地装：目标目录存在（用户级没有就建），系统级那份需要管理员授权，
    /// 但**仍然可以装**——授权弹窗由系统弹，用户自己点同意。
    static func canInstall() -> Bool { canInstall(in: installParent) }

    /// 需要管理员授权（目标目录不可写，例如 pkg 装的 /Library/Input Methods）
    static var needsAuthorization: Bool { needsAuthorization(in: installParent) }

    /// 纯判断，不产生副作用：存在就能装（可写直装、不可写走授权）；
    /// 不存在时看上一级能不能建。
    static func canInstall(in parent: URL, fileManager: FileManager = .default) -> Bool {
        if fileManager.fileExists(atPath: parent.path) { return true }
        return fileManager.isWritableFile(atPath: parent.deletingLastPathComponent().path)
    }

    static func needsAuthorization(in parent: URL, fileManager: FileManager = .default) -> Bool {
        if fileManager.fileExists(atPath: parent.path) {
            return !fileManager.isWritableFile(atPath: parent.path)
        }
        return !fileManager.isWritableFile(atPath: parent.deletingLastPathComponent().path)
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

    /// 一份包的签名信息。
    ///
    /// `identity` 决定「能不能换」，`fingerprint` 给人核对——更新时页面会把当前包与
    /// 新包的指纹都列出来，点「确认安装」之前你能自己比一遍。
    struct Signature: Equatable {
        enum Identity: Equatable {
            case adhoc
            case team(String)
        }

        let identity: Identity
        /// 叶子证书的 SHA-256（大写、冒号分隔）。ad-hoc 没有证书，为 nil。
        let fingerprint: String?
        /// 叶子证书的 CN，例如 `Apple Development: … (A7JVYY775Y)`。
        let authority: String?

        static let adhoc = Signature(identity: .adhoc, fingerprint: nil, authority: nil)

        /// 新包能不能替换当前这份。
        ///
        /// - 两边都有 Team：必须同一个，防止换成别人签的包；
        /// - ad-hoc → 有 Team：**允许**。本项目日常 `install.sh` 装的是 ad-hoc 包，
        ///   发布产物却用本机证书签名；从「没有身份」升到「有身份」是加强，不是降级。
        /// - 有 Team → ad-hoc：拒绝，等于把签名身份丢掉。
        static func allowsReplacing(current: Signature, with new: Signature) -> Bool {
            switch (current.identity, new.identity) {
            case (.team(let a), .team(let b)): return a == b
            case (.adhoc, _): return true
            case (.team, .adhoc): return false
            }
        }

        /// 指纹比对：忽略大小写与冒号/空格，方便人把 `security` 或 `openssl` 的输出贴进来。
        static func sameFingerprint(_ a: String?, _ b: String?) -> Bool {
            func normalize(_ s: String?) -> String {
                (s ?? "").uppercased().filter { $0.isHexDigit }
            }
            let x = normalize(a), y = normalize(b)
            return !x.isEmpty && x == y
        }

        /// 给人看的短指纹：前 4 组 + 后 2 组，完整值放 title 里
        var shortFingerprint: String? {
            guard let fingerprint else { return nil }
            let parts = fingerprint.split(separator: ":")
            guard parts.count > 8 else { return fingerprint }
            return "\(parts.prefix(4).joined(separator: ":")) … \(parts.suffix(2).joined(separator: ":"))"
        }

        var described: String {
            switch identity {
            case .adhoc: return "ad-hoc"
            case .team(let id): return "Team \(id)"
            }
        }
    }

    /// 钉住的指纹（可选）：设了它就只接受指纹完全一致的新包。
    /// 给人一条「我知道正确指纹是多少」的路，而不只是信任团队号。
    static var pinnedFingerprint: String? {
        let raw = ProcessInfo.processInfo.environment["FANGINPUT_UPDATE_FINGERPRINT"] ?? ""
        return raw.isEmpty ? nil : raw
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
        /// 新包的签名信息（校验通过才会走到这里）
        let signature: Signature
        /// 当前装着的这份的签名信息，供页面并排显示
        let previousSignature: Signature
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
        // 暂存目录的位置分两种：
        //  · 可写目标：放在目标旁边，同一卷，最后那步替换能用 mv 原子完成；
        //  · 需要授权（/Library）：目标目录本身不可写，建不了工作目录，
        //    放到系统临时目录，由 root 脚本用 ditto 复制过去（不需要同卷）。
        let authorized = needsAuthorization
        let stagingParent = authorized ? fm.temporaryDirectory : installParent
        if !authorized {
            try? fm.createDirectory(at: installParent, withIntermediateDirectories: true)
        }
        let work = stagingParent.appendingPathComponent(".fanginput-update-\(UUID().uuidString.prefix(8))")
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
        let newSignature: Signature
        do {
            newSignature = try verifySignature(of: app)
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
        let previous = (try? signature(of: installDir)) ?? .adhoc
        finish(.success(Staged(version: version, newApp: app, workDir: work,
                               helper: helper, logURL: log,
                               signature: newSignature, previousSignature: previous)))
    }

    /// 安装。
    ///
    /// - 目标目录可写（用户级安装）：写一份脱离本进程的助手，退出后由它替换并重启；
    /// - 目标目录不可写（pkg 装的 /Library）：走系统的管理员授权弹窗
    ///   （`do shell script … with administrator privileges`），由用户自己点同意。
    ///   权限本来就是用户的，这里只负责把弹窗调出来，不替他决定。
    static func install(_ staged: Staged,
                        completion: @escaping (Result<Void, Failure>) -> Void) {
        if needsAuthorization {
            installAuthorized(staged, completion: completion)
        } else {
            do {
                try installDetached(staged)
                completion(.success(()))
            } catch {
                completion(.failure(.install("启动更新助手失败：\(error.localizedDescription)")))
            }
        }
    }

    /// 结束正在运行的那份输入法进程，让系统按新包重新拉起。
    /// 授权安装（root 复制）之后必须做：进程还映射着旧代码。
    static func restartRunningInputMethod() {
        let target = installDir.path + "/Contents/MacOS/fanginput"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
        process.arguments = ["-f", target]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
    }

    /// 可写目标：写助手脚本并后台执行。调用方紧接着就该退出（设置窗会关掉）。
    static func installDetached(_ staged: Staged) throws {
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

    /// 不可写目标：写一份**只做替换**的脚本（不等待本进程退出，避免和 osascript 互等），
    /// 用 osascript 调出系统授权弹窗以 root 执行。成功后由调用方重启输入法。
    private static func installAuthorized(_ staged: Staged,
                                          completion: @escaping (Result<Void, Failure>) -> Void) {
        let scriptPath = staged.workDir.appendingPathComponent("apply-privileged.sh")
        let script = privilegedScript(target: installDir.path,
                                      newApp: staged.newApp.path,
                                      work: staged.workDir.path)
        do {
            try script.write(to: scriptPath, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755],
                                                  ofItemAtPath: scriptPath.path)
        } catch {
            completion(.failure(.install("写授权脚本失败：\(error.localizedDescription)")))
            return
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", appleScript(for: scriptPath.path)]
        let pipe = Pipe()
        process.standardError = pipe
        process.standardOutput = pipe
        process.terminationHandler = { finished in
            let output = String(data: pipe.fileHandleForReading.readDataToEndOfFile(),
                                encoding: .utf8) ?? ""
            DispatchQueue.main.async {
                if finished.terminationStatus == 0 {
                    completion(.success(()))
                } else {
                    // 用户点了「取消」也是非零（AppleScript 错误 -128）
                    let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
                    completion(.failure(.install(trimmed.isEmpty
                        ? "没有获得管理员授权，更新未执行"
                        : "授权失败：\(trimmed)")))
                }
            }
        }
        do {
            try process.run()
        } catch {
            completion(.failure(.install("调不出授权弹窗：\(error.localizedDescription)")))
        }
    }

    /// AppleScript 一行：把脚本路径交给系统以管理员身份执行。
    /// 路径里可能有空格，交给 shell 时要单引号包起来。
    static func appleScript(for scriptPath: String) -> String {
        let escaped = scriptPath.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "do shell script \"'/bin/sh \\\"\(escaped)\\\"'\" with administrator privileges"
    }

    /// 以 root 执行的替换脚本。与助手不同：**不**等待本进程退出（osascript 会等它返回，
    /// 而本进程要等 osascript，互相等就死锁），只做「替换 + 回滚 + 清临时目录」。
    static func privilegedScript(target: String, newApp: String, work: String) -> String {
        """
        #!/bin/sh
        set -u
        TARGET=\(quote(target))
        NEW=\(quote(newApp))
        WORK=\(quote(work))
        BACKUP="$TARGET.backup"
        rm -rf "$BACKUP"
        if ! mv "$TARGET" "$BACKUP"; then
          echo "旧包挪不动"
          exit 1
        fi
        if /usr/bin/ditto "$NEW" "$TARGET"; then
          rm -rf "$BACKUP"
        else
          echo "复制失败，回滚"
          rm -rf "$TARGET"
          mv "$BACKUP" "$TARGET"
          exit 1
        fi
        xattr -cr "$TARGET" 2>/dev/null || true
        /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$TARGET" 2>/dev/null || true
        rm -rf "$WORK"
        exit 0
        """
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

    /// 签名校验：签名必须完好；身份变更要过 `Signature.allowsReplacing`；
    /// 如果钉了指纹（`FANGINPUT_UPDATE_FINGERPRINT`），指纹必须一致。
    ///
    /// 不做 Gatekeeper 校验（spctl）：本项目产物可能是 ad-hoc 或 Apple Development 签名，
    /// spctl 必然拒；这里要挡的是「换上一个身份/指纹不对的包」，不是「有没有公证」。
    @discardableResult
    private static func verifySignature(of app: URL) throws -> Signature {
        _ = try run("/usr/bin/codesign", ["--verify", "--strict", "--deep", app.path])
        let newSignature = try signature(of: app)
        // 目标还不存在（全新安装）时没有可比对象，按 ad-hoc 处理
        let currentSignature = (try? signature(of: installDir)) ?? .adhoc
        guard Signature.allowsReplacing(current: currentSignature, with: newSignature) else {
            throw Failure.badBundle("签名身份不被接受（当前 \(currentSignature.described)，"
                                    + "新包 \(newSignature.described)）")
        }
        if let pinned = pinnedFingerprint {
            guard Signature.sameFingerprint(pinned, newSignature.fingerprint) else {
                throw Failure.badBundle("指纹与钉住的值不一致（钉住 \(pinned)，"
                                        + "新包 \(newSignature.fingerprint ?? "ad-hoc，无证书指纹")）")
            }
        }
        return newSignature
    }

    /// 读签名信息。用 Security 框架而不是解析 `codesign -dvvv`：
    /// 只有从证书本体能算出 SHA-256 指纹，文本输出里没有。
    static func signature(of app: URL) throws -> Signature {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess,
              let code else {
            throw Failure.badBundle("读不出代码签名：\(app.path)")
        }
        var information: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSSigningInformation)
        guard SecCodeCopySigningInformation(code, flags, &information) == errSecSuccess,
              let dict = information as? [String: Any] else {
            throw Failure.badBundle("读不出签名信息：\(app.path)")
        }
        let team = dict[kSecCodeInfoTeamIdentifier as String] as? String
        let certificates = dict[kSecCodeInfoCertificates as String] as? [SecCertificate] ?? []
        guard let leaf = certificates.first else {
            // ad-hoc 签名：签名有效，但没有证书，也就没有指纹
            return .adhoc
        }
        let der = SecCertificateCopyData(leaf) as Data
        let fingerprint = SHA256.hash(data: der)
            .map { String(format: "%02X", $0) }
            .joined(separator: ":")
        let authority = SecCertificateCopySubjectSummary(leaf) as String?
        return Signature(identity: team.map { .team($0) } ?? .adhoc,
                         fingerprint: fingerprint, authority: authority)
    }
}
