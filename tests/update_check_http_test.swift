// 版本检查的**网络路径**测试：不联网，用 URLProtocol 桩把 URLSession 截下来。
// 覆盖：请求形状、releases→tags 兜底、状态码/坏响应/网络错误的映射、缓存、取消、回调线程。
//
// 与 update_check_test.swift 的分工：那个测纯解析（版本比较、tags/release 解析），
// 这个测「在线」那一段——check() 真发请求、真走 URLSession、真在主线程回调。
//
// 跑法：见 run-tests.sh（单文件 main + 被测源文件）
import Foundation

// MARK: - 桩

final class StubURLProtocol: URLProtocol {
    struct Reply {
        var status: Int = 200
        var body: Data = Data()
        var error: Error?
        /// 延迟多少秒再回，用来测「取消」：立刻回就没机会取消了
        var delay: TimeInterval = 0
    }
    /// 按 URL 分派（releases 404 / tags 200 这种要分别给）；nil 时用 defaultReply
    static var handler: ((URLRequest) -> Reply)?
    static var defaultReply = Reply()
    /// 本用例收到的请求（每个用例清零）
    static var requests: [URLRequest] = []
    /// 累计请求数（不清零，用来验缓存）
    static var totalRequests = 0

    private var stopped = false

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        StubURLProtocol.requests.append(request)
        StubURLProtocol.totalRequests += 1
        let reply = StubURLProtocol.handler?(request) ?? StubURLProtocol.defaultReply
        let deliver = { [weak self] in
            guard let self, !self.stopped else { return }
            if let error = reply.error {
                self.client?.urlProtocol(self, didFailWithError: error)
                return
            }
            let response = HTTPURLResponse(url: self.request.url!, statusCode: reply.status,
                                           httpVersion: "HTTP/1.1", headerFields: nil)!
            self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            self.client?.urlProtocol(self, didLoad: reply.body)
            self.client?.urlProtocolDidFinishLoading(self)
        }
        if reply.delay > 0 {
            DispatchQueue.global().asyncAfter(deadline: .now() + reply.delay, execute: deliver)
        } else {
            deliver()
        }
    }

    override func stopLoading() { stopped = true }
}

URLProtocol.registerClass(StubURLProtocol.self)

// MARK: - 造响应

func json(_ s: String) -> Data { Data(s.utf8) }

func releaseJSON(version: String, assetName: String? = nil, assetURL: String = "https://example.com/a.zip",
                 assets: Bool = true) -> Data {
    var assetList = ""
    if assets, let name = assetName {
        assetList = #"{"name":"\#(name)","browser_download_url":"\#(assetURL)","size":1234}"#
    }
    let body = #"{"tag_name":"v\#(version)","html_url":"https://github.com/flyingludens/fanginput/releases/tag/v\#(version)","assets":[\#(assetList)]}"#
    return json(body)
}

func tagsJSON(_ tags: [String]) -> Data {
    json("[" + tags.map { #"{"name":"\#($0)"}"# }.joined(separator: ",") + "]")
}

// MARK: - 断言骨架

var passed = 0
var failed: [String] = []

func check(_ cond: Bool, _ msg: String) {
    if cond { passed += 1 } else { failed.append(msg) }
}

/// 转主线程 runloop（check() 的回调投在 main queue 上，锁住主线程会死锁）
func pump(_ seconds: TimeInterval) {
    let deadline = Date().addingTimeInterval(seconds)
    while Date() < deadline {
        RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
    }
}

/// 跑一次 check()，转 runloop 等回调。
/// - keepCache: 不清缓存（验缓存用）；- keepRequests: 不清上一轮记下的请求
@discardableResult
func runCheck(_ reply: StubURLProtocol.Reply, handler: ((URLRequest) -> StubURLProtocol.Reply)? = nil,
              keepCache: Bool = false, keepRequests: Bool = false)
    -> (Result<UpdateCheck.Release, UpdateCheck.CheckError>?, Bool) {
    if !keepRequests { StubURLProtocol.requests = [] }
    if !keepCache {
        UpdateCheck.resetCache()
        UpdateCheck.clock = { Date() }
        UpdateCheck.cacheTTL = 600
    }
    StubURLProtocol.defaultReply = reply
    StubURLProtocol.handler = handler
    var outcome: Result<UpdateCheck.Release, UpdateCheck.CheckError>?
    var onMain = false
    var done = false
    UpdateCheck.check { result in
        outcome = result
        onMain = Thread.isMainThread
        done = true
    }
    let deadline = Date().addingTimeInterval(5)
    while !done, Date() < deadline {
        RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
    }
    return (outcome, onMain)
}

// MARK: - ① 正常：releases/latest + zip 资产

let okReply = StubURLProtocol.Reply(body: releaseJSON(version: "0.2.0", assetName: "fanginput-0.2.0.zip"))
let first = runCheck(okReply)
if case .success(let rel)? = first.0 {
    check(rel.version == "0.2.0", "解析出 tag_name 的版本 0.2.0")
    check(rel.pageURL.absoluteString.hasSuffix("/tag/v0.2.0"), "发布页地址取 html_url")
    check(rel.installable?.name == "fanginput-0.2.0.zip", "挑得出 zip 资产（自更新用）")
    check(UpdateCheck.isNewer(rel.version, than: "0.1.0"), "本地 0.1.0 时判定 0.2.0 为新版本")
} else {
    failed.append("正常 release 响应应当成功")
}

// MARK: - ② 请求形状：先问 releases/latest

if let req = StubURLProtocol.requests.first {
    check(req.url == UpdateCheck.releasesAPIURL, "第一次请求打到 releases/latest")
    check(req.value(forHTTPHeaderField: "Accept") == "application/vnd.github+json",
          "Accept 头是 GitHub 推荐的 application/vnd.github+json")
    check(req.timeoutInterval == 10, "超时 10 秒")
    check(req.httpMethod == nil || req.httpMethod == "GET", "是 GET")
} else {
    failed.append("应当发出请求")
}
check(StubURLProtocol.requests.count == 1, "有 Release 时一次请求就够")

// MARK: - ③ 没有 Release（404）→ 退回 tags，只报版本、没有安装包

let fallback = runCheck(.init(status: 200, body: Data()), handler: { req in
    if req.url == UpdateCheck.releasesAPIURL {
        return .init(status: 404, body: Data())
    }
    return .init(body: tagsJSON(["v0.1.0", "v0.9.0"]))
})
if case .success(let rel)? = fallback.0 {
    check(rel.version == "0.9.0", "兜底走 tags，取版本最大的")
    check(rel.installable == nil, "兜底路径没有安装包，只能回发布页")
} else {
    failed.append("404 应当退回 tags 而不是失败")
}
check(StubURLProtocol.requests.count == 2, "兜底会发两次请求（releases 一次、tags 一次）")

// MARK: - ④ 有 Release 但没有资产 → 成功但不可安装

if case .success(let rel)? = runCheck(.init(body: releaseJSON(version: "0.3.0", assets: false))).0 {
    check(rel.installable == nil, "没有资产时不提供就地安装")
} else {
    failed.append("无资产的 Release 仍应成功")
}

// MARK: - ⑤ 403（限流）→ 不兜底，给能指导下一步的文案

if case .failure(let err)? = runCheck(.init(status: 403, body: json(#"{"message":"rate limit"}"#))).0 {
    check(err == .http(403), "403 归为 http(403)")
    check(err.errorDescription?.hasPrefix("请求太频繁") == true, "403 文案提示限流")
    check(err.errorDescription?.contains("代理") == true, "403 文案点出代理共享出口这条常见原因")
} else {
    failed.append("403 应当失败")
}
check(StubURLProtocol.requests.count == 1, "403 不触发 tags 兜底")

// MARK: - ⑥ 坏 JSON / 500 → malformed / http(500)

if case .failure(let err)? = runCheck(.init(body: json("<html>not json</html>"))).0 {
    check(err == .malformed, "坏 JSON 归为 malformed")
} else {
    failed.append("坏 JSON 应当失败")
}
if case .failure(let err)? = runCheck(.init(status: 500, body: Data())).0 {
    check(err == .http(500), "500 归为 http(500)")
    check(err.errorDescription == "请求失败：HTTP 500", "500 文案带状态码")
} else {
    failed.append("500 应当失败")
}

// MARK: - ⑦ 网络错误 / 超时 → network(...)

let offline = runCheck(.init(error: URLError(.notConnectedToInternet)))
if case .failure(let err)? = offline.0 {
    if case .network(let msg) = err {
        check(!msg.isEmpty, "网络错误带系统给的原因")
        check(err.errorDescription?.hasPrefix("网络错误：") == true, "网络错误文案前缀")
    } else {
        failed.append("断网应当是 .network，不是 \(err)")
    }
} else {
    failed.append("断网应当失败")
}
let timedOut = runCheck(.init(error: URLError(.timedOut)))
if case .failure(let err)? = timedOut.0, case .network = err {
    check(err.errorDescription?.hasPrefix("网络错误：") == true, "超时归类为网络错误")
} else {
    failed.append("超时应当是 .network")
}

// MARK: - ⑧ 回调在主线程（WebView 回推要求）

check(offline.1, "completion 在主线程回调")

// MARK: - ⑨ 版本相同 → 「已是最新」

if case .success(let rel)? = runCheck(.init(body: releaseJSON(version: "0.1.0"))).0 {
    check(!UpdateCheck.isNewer(rel.version, than: "0.1.0"), "远端 0.1.0 与本地相同，不算新版本")
}

// MARK: - ⑩ 缓存：10 分钟内连查两次只打一次网络

var fakeNow = Date(timeIntervalSince1970: 1_000_000)
UpdateCheck.clock = { fakeNow }
UpdateCheck.cacheTTL = 600
UpdateCheck.resetCache()
let releaseReply = StubURLProtocol.Reply(body: releaseJSON(version: "0.2.0", assetName: "fanginput-0.2.0.zip"))
StubURLProtocol.defaultReply = releaseReply
StubURLProtocol.handler = nil

var cacheResults: [String] = []
func cachedCheck() {
    var finished = false
    var version: String?
    UpdateCheck.check { result in
        if case .success(let rel) = result { version = rel.version }
        finished = true
    }
    let deadline = Date().addingTimeInterval(2)
    while !finished, Date() < deadline {
        RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
    }
    cacheResults.append(version ?? "nil")
}
let before = StubURLProtocol.totalRequests
cachedCheck()
let afterFirst = StubURLProtocol.totalRequests
cachedCheck()
let afterSecond = StubURLProtocol.totalRequests
check(afterFirst - before == 1, "第一次检查打一次网络")
check(afterSecond == afterFirst, "10 分钟内的第二次检查走缓存，不再打网络")
check(cacheResults == ["0.2.0", "0.2.0"], "缓存命中时仍然回调同一个版本")
fakeNow = fakeNow.addingTimeInterval(601)
cachedCheck()
check(StubURLProtocol.totalRequests == afterSecond + 1, "过了 10 分钟缓存失效，重新请求")

// MARK: - ⑪ 取消：任务停掉、不回调，之后还能重新查

UpdateCheck.resetCache()
StubURLProtocol.handler = nil
StubURLProtocol.defaultReply = .init(body: releaseJSON(version: "0.3.0"), delay: 0.3)
let beforeCancel = StubURLProtocol.totalRequests
var cancelledCallback = false
let task = UpdateCheck.check { _ in cancelledCallback = true }
pump(0.05)
task?.cancel()
pump(0.6)
check(!cancelledCallback, "取消后不再回调 completion（否则页面会画成失败）")
check(StubURLProtocol.totalRequests == beforeCancel + 1, "取消的那次确实发出去过")

UpdateCheck.resetCache()
if case .success(let rel)? = runCheck(.init(body: releaseJSON(version: "0.3.0"))).0 {
    check(rel.version == "0.3.0", "取消之后重新检查仍然正常")
} else {
    failed.append("取消之后重新检查应当成功")
}

// MARK: - 汇总

if !failed.isEmpty {
    for f in failed { FileHandle.standardError.write("FAIL: \(f)\n".data(using: .utf8)!) }
    print("update check (http): \(passed)/\(passed + failed.count) pass, \(failed.count) failed")
    exit(1)
}
print("update check (http): \(passed)/\(passed) pass")
