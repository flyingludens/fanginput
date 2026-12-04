// 润色请求结果区分测试：守的约束是「请求失败」与「这句已经够好」必须是两种不同的
// 结果，界面上要各给各的话。原先两者都是 nil，用户看到「这一句已足够好，或请求失败」，
// 分不清该换一句还是该查网络。
//
// 跑法见 run-tests.sh：起一个本地 HTTP 服务端扮演 OpenAI 兼容接口，逐种响应喂进去，
// 断言拿到的是 .nothingToChange 还是 .failed(原因)。
import Foundation

var checked = 0
func check(_ cond: Bool, _ msg: String) {
    checked += 1
    if !cond { FileHandle.standardError.write("FAIL: \(msg)\n".data(using: .utf8)!); exit(1) }
}

// MARK: - 本地假服务端

/// 按路径决定返回什么：/ok 正常、/same 原样返回、/401 未授权、/429 限流、/bad 非法 JSON
final class StubServer {
    let port: UInt16
    private let socketFD: Int32
    private var thread: Thread?

    init() {
        // 让内核挑一个空闲端口：绑 0 再读回实际端口，避免固定端口被占
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        socketFD = fd
        // 全部用局部变量：闭包里引用 self 的属性会被判成捕获 self，
        // 而这时 port 还没赋值，编译不过。
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        listen(fd, 16)
        var bound = sockaddr_in()
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &bound) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                getsockname(fd, $0, &len)
            }
        }
        port = UInt16(bigEndian: bound.sin_port)
    }

    /// 构造之后再起线程：init 里捕获 self 时还有属性没赋值，Swift 不允许。
    func start() {
        let t = Thread { [weak self] in self?.serve() }
        t.stackSize = 512 * 1024
        thread = t
        t.start()
    }

    deinit { close(socketFD) }

    private func serve() {
        while true {
            let client = accept(socketFD, nil, nil)
            if client < 0 { return }
            handle(client)
            close(client)
        }
    }

    private func handle(_ fd: Int32) {
        // 读完请求头就够了：body 内容不影响路由
        var buffer = [UInt8](repeating: 0, count: 8192)
        var total = 0
        while total < buffer.count {
            let n = read(fd, &buffer[total], buffer.count - total)
            if n <= 0 { break }
            total += n
            if let s = String(bytes: buffer[0 ..< total], encoding: .utf8), s.contains("\r\n\r\n") {
                break
            }
        }
        let head = String(bytes: buffer[0 ..< total], encoding: .utf8) ?? ""
        let path = head.split(separator: " ").dropFirst().first.map(String.init) ?? "/"

        let (status, body): (Int, String)
        switch path {
        case "/ok":
            status = 200
            body = #"{"choices":[{"message":{"content":"改好的句子"}}]}"#
        case "/same":
            // 模型把原句原样返回 = 它认为已经够好
            status = 200
            body = #"{"choices":[{"message":{"content":"原句"}}]}"#
        case "/401":
            status = 401
            body = #"{"error":"bad key"}"#
        case "/429":
            status = 429
            body = #"{"error":"rate limited"}"#
        case "/bad":
            status = 200
            body = #"{"unexpected":true}"#
        default:
            status = 404
            body = "{}"
        }

        let reason = status == 200 ? "OK" : "ERR"
        let resp = "HTTP/1.1 \(status) \(reason)\r\n"
            + "Content-Type: application/json\r\n"
            + "Content-Length: \(body.utf8.count)\r\n"
            + "Connection: close\r\n\r\n" + body
        _ = resp.withCString { write(fd, $0, strlen($0)) }
    }
}

// MARK: - 断言

let server = StubServer()
server.start()
let base = "http://127.0.0.1:\(server.port)"

/// 同步跑一次 suggest，把结果转成可比较的字符串
func run(_ path: String, selected: String = "原句") -> String {
    guard let url = URL(string: base + path) else { return "bad url" }
    let llm = LLMPolisher(endpoint: url, apiKey: "k", model: "m")
    var out = "timeout"
    let group = DispatchGroup()
    group.enter()
    llm.suggest(mode: .rewrite, selected: selected, before: selected, after: "") { outcome in
        switch outcome {
        case .suggestion(let s): out = "suggestion:\(s.replacement)"
        case .nothingToChange: out = "nothingToChange"
        case .failed(let r): out = "failed:\(r)"
        }
        group.leave()
    }
    _ = group.wait(timeout: .now() + 10)
    return out
}

// 1) 正常改写
check(run("/ok") == "suggestion:改好的句子", "200 + 有内容 → suggestion")

// 2) 模型原样返回：这是「没得改」，不是失败
check(run("/same") == "nothingToChange", "200 + 原样返回 → nothingToChange")

// 3) 各类失败要各自带原因，且不能落进 nothingToChange
let e401 = run("/401")
check(e401.hasPrefix("failed:"), "401 应是 failed，实际 \(e401)")
check(e401.contains("401"), "401 的原因里应带状态码，实际 \(e401)")

let e429 = run("/429")
check(e429.hasPrefix("failed:"), "429 应是 failed，实际 \(e429)")
check(e429.contains("限流"), "429 的原因应说明限流，实际 \(e429)")

let e404 = run("/nope")
check(e404.hasPrefix("failed:"), "404 应是 failed，实际 \(e404)")

// 4) 响应格式不对：failed 而不是「已够好」
let ebad = run("/bad")
check(ebad.hasPrefix("failed:"), "解析失败应是 failed，实际 \(ebad)")
check(ebad != "nothingToChange", "解析失败不能报成已够好")

// 5) 连不上：failed
let deadURL = URL(string: "http://127.0.0.1:1/x")!
let dead = LLMPolisher(endpoint: deadURL, apiKey: "k", model: "m")
var deadOut = "timeout"
let g2 = DispatchGroup()
g2.enter()
dead.suggest(mode: .rewrite, selected: "原句", before: "原句", after: "") { outcome in
    switch outcome {
    case .suggestion: deadOut = "suggestion"
    case .nothingToChange: deadOut = "nothingToChange"
    case .failed(let r): deadOut = "failed:\(r)"
    }
    g2.leave()
}
_ = g2.wait(timeout: .now() + 10)
check(deadOut.hasPrefix("failed:"), "连不上应是 failed，实际 \(deadOut)")

// 6) 规则后端：没命中 = nothingToChange，命中 = suggestion
let rule = RulePolisher()
var ruleNoHit = "timeout"
let g3 = DispatchGroup()
g3.enter()
rule.suggest(mode: .rewrite, selected: "这句话没问题。", before: "", after: "") { o in
    if case .nothingToChange = o { ruleNoHit = "nothingToChange" } else { ruleNoHit = "other" }
    g3.leave()
}
_ = g3.wait(timeout: .now() + 5)
check(ruleNoHit == "nothingToChange", "规则没命中 → nothingToChange")

var ruleHit = "timeout"
let g4 = DispatchGroup()
g4.enter()
rule.suggest(mode: .rewrite, selected: "就是说这个东西", before: "", after: "") { o in
    if case .suggestion = o { ruleHit = "suggestion" } else { ruleHit = "other" }
    g4.leave()
}
_ = g4.wait(timeout: .now() + 5)
check(ruleHit == "suggestion", "规则命中 → suggestion")

// 7) 规则后端做不了续写：nothingToChange，不是失败
var ruleCont = "timeout"
let g5 = DispatchGroup()
g5.enter()
rule.suggest(mode: .continueWriting, selected: nil, before: "前文", after: "") { o in
    if case .nothingToChange = o { ruleCont = "nothingToChange" } else { ruleCont = "other" }
    g5.leave()
}
_ = g5.wait(timeout: .now() + 5)
check(ruleCont == "nothingToChange", "规则不做续写 → nothingToChange")

print("polish outcome: \(checked) pass")
