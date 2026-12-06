// 自更新下载器：进度回调与取消。不联网，用 URLProtocol 桩分块喂数据。
//
// 跑法：见 run-tests.sh（单文件 main + 被测源文件）
import Foundation

// MARK: - 分块投喂的桩

final class TrickleProtocol: URLProtocol {
    /// 每一块多少字节、每块之间停多久
    static var chunkSize = 100
    static var chunkCount = 4
    static var pause: TimeInterval = 0.02
    static var status = 200

    private var stopped = false

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let total = TrickleProtocol.chunkSize * TrickleProtocol.chunkCount
        let response = HTTPURLResponse(url: request.url!, statusCode: TrickleProtocol.status,
                                       httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Length": "\(total)"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        DispatchQueue.global().async { [weak self] in
            guard let self else { return }
            for _ in 0 ..< TrickleProtocol.chunkCount {
                if self.stopped { return }
                self.client?.urlProtocol(self, didLoad: Data(repeating: 0x41, count: TrickleProtocol.chunkSize))
                Thread.sleep(forTimeInterval: TrickleProtocol.pause)
            }
            if !self.stopped { self.client?.urlProtocolDidFinishLoading(self) }
        }
    }

    override func stopLoading() { stopped = true }
}

URLProtocol.registerClass(TrickleProtocol.self)
// Downloader 用的是自定义 session：URLProtocol.registerClass 对它不生效，
// 得把桩类挂到会话配置上（SelfUpdater 为此留了 downloadConfiguration 这个缝）。
SelfUpdater.downloadConfiguration.protocolClasses = [TrickleProtocol.self]

// MARK: - 断言骨架

var passed = 0
var failed: [String] = []

func check(_ cond: Bool, _ msg: String) {
    if cond { passed += 1 } else { failed.append(msg) }
}

func pump(_ seconds: TimeInterval) {
    let deadline = Date().addingTimeInterval(seconds)
    while Date() < deadline {
        RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
    }
}

let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
    .appendingPathComponent("selfupdate-test-\(UUID().uuidString.prefix(8))")
try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: tmp) }

func makeDownloader(name: String,
                    onProgress: @escaping (Int64, Int64) -> Void,
                    onDone: @escaping (Result<Void, SelfUpdater.Failure>) -> Void) -> SelfUpdater.Downloader {
    SelfUpdater.Downloader(url: URL(string: "https://example.com/a.zip")!,
                           destination: tmp.appendingPathComponent(name),
                           onProgress: onProgress, onDone: onDone)
}

// MARK: - ① 进度：分块到达，最后到 100%

var samples: [(Int64, Int64)] = []
var firstDone: Result<Void, SelfUpdater.Failure>?
TrickleProtocol.chunkSize = 100
TrickleProtocol.chunkCount = 4
TrickleProtocol.pause = 0.02
TrickleProtocol.status = 200
let d1 = makeDownloader(name: "a.zip", onProgress: { got, total in samples.append((got, total)) },
                        onDone: { firstDone = $0 })
d1.start()
let deadline1 = Date().addingTimeInterval(5)
while firstDone == nil, Date() < deadline1 {
    RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
}
if case .success? = firstDone {
    // 桩把数据一次灌进 URLProtocol，系统可能合并成一次 didWriteData；
    // 真实网络按包回调。这里断言的是回调本身带对字节数与总量。
    check(samples.count >= 1, "至少有一次进度回调")
    check(samples.first?.1 == 400, "首次回调就已知总大小（Content-Length）")
    check(samples.last?.0 == 400, "最后一次已收字节 = 400")
    check(samples.last?.1 == 400, "总字节 = Content-Length 400")
    let fractions = samples.map { $0.1 > 0 ? Double($0.0) / Double($0.1) : 0 }
    check(fractions.allSatisfy { $0 >= 0 && $0 <= 1 }, "进度比例都在 0…1 之间")
    check(zip(fractions, fractions.dropFirst()).allSatisfy { $0 <= $1 }, "进度只增不减")
    check(fractions.last == 1.0, "进度最终到 100%")
    let file = tmp.appendingPathComponent("a.zip")
    let size = ((try? FileManager.default.attributesOfItem(atPath: file.path))?[.size] as? Int64) ?? -1
    check(size == 400, "落盘文件大小 = 400（实际 \(size)）")
} else {
    failed.append("正常下载应当成功，实际 \(String(describing: firstDone))")
}

// MARK: - ② 取消：不再回调，可重复取消

var cancelledCallback = false
TrickleProtocol.pause = 0.1
TrickleProtocol.chunkCount = 10
let d2 = makeDownloader(name: "b.zip", onProgress: { _, _ in }, onDone: { _ in cancelledCallback = true })
d2.start()
pump(0.15)
d2.cancel()
d2.cancel()          // 重复取消不该崩
pump(1.5)
check(!cancelledCallback, "取消后不再回调 onDone")
check(!FileManager.default.fileExists(atPath: tmp.appendingPathComponent("b.zip").path),
      "取消后目标文件不存在")

// MARK: - ③ StagedTask.cancel 清掉临时目录

let work = tmp.appendingPathComponent("workdir")
try? FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
let d3 = makeDownloader(name: "c.zip", onProgress: { _, _ in }, onDone: { _ in })
let staged = SelfUpdater.StagedTask(workDir: work, downloader: d3)
check(FileManager.default.fileExists(atPath: work.path), "取消前临时目录存在")
staged.cancel()
check(!FileManager.default.fileExists(atPath: work.path), "取消后临时目录被清掉")
check(staged.isCancelled, "StagedTask 记录已取消")

// MARK: - ④ HTTP 失败：带状态码的错误

var httpFailure: SelfUpdater.Failure?
TrickleProtocol.pause = 0
TrickleProtocol.chunkCount = 1
TrickleProtocol.status = 500
let d4 = makeDownloader(name: "d.zip", onProgress: { _, _ in }, onDone: { result in
    if case .failure(let e) = result { httpFailure = e }
})
d4.start()
let deadline4 = Date().addingTimeInterval(3)
while httpFailure == nil, Date() < deadline4 {
    RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
}
if case .download(let m)? = httpFailure {
    check(m.contains("500"), "HTTP 500 的错误信息带状态码（\(m)）")
} else {
    failed.append("500 应当归类为 download 失败")
}

// MARK: - 汇总

if !failed.isEmpty {
    for f in failed { FileHandle.standardError.write("FAIL: \(f)\n".data(using: .utf8)!) }
    print("self update download: \(passed)/\(passed + failed.count) pass, \(failed.count) failed")
    exit(1)
}
print("self update download: \(passed)/\(passed) pass")
