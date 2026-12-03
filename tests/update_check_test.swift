// 版本检查的纯逻辑回归测试：版本比较与响应解析。
// 跑法：swiftc -o /tmp/update_test tests/update_check_test.swift mac/Sources/UpdateCheck.swift && /tmp/update_test
import Foundation

var passed = 0
var failed: [String] = []

func check(_ cond: Bool, _ msg: String) {
    if cond { passed += 1 } else { failed.append(msg) }
}

// --- isNewer：点分版本比较 ---

// 主版本号推进
check(UpdateCheck.isNewer("0.2.0", than: "0.1.0"), "0.2.0 比 0.1.0 新")
check(!UpdateCheck.isNewer("0.1.0", than: "0.2.0"), "0.1.0 不比 0.2.0 新")

// 缺段补 0：0.1 与 0.1.0 相等
check(!UpdateCheck.isNewer("0.1.0", than: "0.1"), "0.1.0 与 0.1 相等")
check(!UpdateCheck.isNewer("0.1", than: "0.1.0"), "0.1 与 0.1.0 相等")

// 段数不同时按数值比，不按字符串比（"0.10" > "0.9"）
check(UpdateCheck.isNewer("0.10", than: "0.9"), "0.10 比 0.9 新（数值比较，不是字符串）")
check(!UpdateCheck.isNewer("0.9", than: "0.10"), "0.9 不比 0.10 新")

// 相同版本
check(!UpdateCheck.isNewer("0.1", than: "0.1"), "同版本不算新")

// 预发布后缀不参与比较
check(!UpdateCheck.isNewer("0.2.0-beta", than: "0.2.0"), "预发布后缀不影响比较")
check(UpdateCheck.isNewer("0.3.0-beta", than: "0.2.0"), "0.3.0-beta 比 0.2.0 新")

// 多位数字
check(UpdateCheck.isNewer("1.0.0", than: "0.99.99"), "1.0.0 比 0.99.99 新")

// --- parseTags：解析 GitHub tags 列表 ---

func parse(_ json: String) -> UpdateCheck.Release? {
    try? UpdateCheck.parseTags(Data(json.utf8))
}

// 正常响应：取第一条，v 前缀去掉
let normal = """
[{"name":"v0.2.0","commit":{"sha":"abc"}},{"name":"v0.1.0","commit":{"sha":"def"}}]
"""
if let r = parse(normal) {
    check(r.version == "0.2.0", "取列表第一条，v 前缀被去掉")
    check(r.pageURL == UpdateCheck.releasesPageURL, "页面地址是发布页")
} else {
    failed.append("正常响应应能解析")
}

// tag 没有 v 前缀时保持原样
if let r = parse(#"[{"name":"0.3.0"}]"#) {
    check(r.version == "0.3.0", "无 v 前缀时版本号保持原样")
} else {
    failed.append("无 v 前缀的响应应能解析")
}

// 空列表：没有发布版本，要给专门的错误而不是「无法解析」
do {
    _ = try UpdateCheck.parseTags(Data("[]".utf8))
    failed.append("空列表应抛 noRelease")
} catch let e as UpdateCheck.CheckError {
    check(e == .noRelease, "空列表抛 noRelease")
    check(e.errorDescription == "还没有已发布的版本", "noRelease 的文案是「还没有已发布的版本」")
} catch {
    failed.append("空列表抛了非 CheckError")
}

// 缺 name 也归为没有版本
do {
    _ = try UpdateCheck.parseTags(Data(#"[{"commit":{"sha":"abc"}}]"#.utf8))
    failed.append("缺 name 应抛 noRelease")
} catch let e as UpdateCheck.CheckError {
    check(e == .noRelease, "缺 name 抛 noRelease")
} catch {
    failed.append("缺 name 抛了非 CheckError")
}

// 空 name 与缺 name 同义：这条 tag 没有可用版本号，归为「没有版本」
do {
    _ = try UpdateCheck.parseTags(Data(#"[{"name":""}]"#.utf8))
    failed.append("空 name 应抛错")
} catch let e as UpdateCheck.CheckError {
    check(e == .noRelease, "空 name 抛 noRelease")
} catch {
    failed.append("空 name 抛了非 CheckError")
}

// 坏形状一律 malformed
for (json, label) in [("not json", "非 JSON"), ("{}", "顶层是对象")] {
    do {
        _ = try UpdateCheck.parseTags(Data(json.utf8))
        failed.append("\(label) 应抛错")
    } catch let e as UpdateCheck.CheckError {
        check(e == .malformed, "\(label) 抛 malformed")
    } catch {
        failed.append("\(label) 抛了非 CheckError")
    }
}

// --- 汇总 ---

if !failed.isEmpty {
    for f in failed { FileHandle.standardError.write("FAIL: \(f)\n".data(using: .utf8)!) }
    print("update check: \(passed)/\(passed + failed.count) pass, \(failed.count) failed")
    exit(1)
}
print("update check: \(passed)/\(passed) pass")
