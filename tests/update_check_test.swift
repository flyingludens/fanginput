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

// tags 列表按 commit 时间倒序，不按版本号：必须取版本最大的那条，不能取第一条
if let r = parse(#"[{"name":"v0.1.0"},{"name":"v0.9.0"}]"#) {
    check(r.version == "0.9.0", "乱序 tags 取版本最大的（0.9.0 在第二条）")
} else {
    failed.append("乱序 tags 应当能解析")
}
if let r = parse(#"[{"name":"v0.9.0"},{"name":"v0.10.0"}]"#) {
    check(r.version == "0.10.0", "乱序 tags 按数值比较（0.10.0 > 0.9.0）")
} else {
    failed.append("乱序 tags 应当能解析")
}
if let r = parse(#"[{"name":"v0.2.0"},{"name":"nightly"},{"name":"v0.1.0"}]"#) {
    check(r.version == "0.2.0", "非版本 tag（nightly）不抢版本号")
} else {
    failed.append("含非版本 tag 的列表应当能解析")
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

// --- parseRelease：解析 releases/latest ---

func parseRelease(_ json: String) -> UpdateCheck.Release? {
    try? UpdateCheck.parseRelease(Data(json.utf8))
}

// 正常：带 zip 资产
let release = """
{"tag_name":"v0.2.0","html_url":"https://github.com/flyingludens/fanginput/releases/tag/v0.2.0",
 "assets":[{"name":"fanginput-0.2.0.zip","browser_download_url":"https://example.com/a.zip","size":1234}]}
"""
if let r = parseRelease(release) {
    check(r.version == "0.2.0", "releases：tag_name 去掉 v 前缀")
    check(r.pageURL.absoluteString.hasSuffix("/tag/v0.2.0"), "releases：html_url 作为发布页")
    check(r.assets.count == 1, "releases：解析出一条资产")
    check(r.installable?.name == "fanginput-0.2.0.zip", "releases：installable 选中 zip")
    check(r.installable?.size == 1234, "releases：资产大小解析正确")
} else {
    failed.append("正常 release 应能解析")
}

// 没有资产：能报版本，但不能就地装
if let r = parseRelease(#"{"tag_name":"v0.3.0"}"#) {
    check(r.installable == nil, "没有资产时 installable 为 nil")
    check(r.pageURL == UpdateCheck.releasesPageURL, "缺 html_url 时退回发布页")
} else {
    failed.append("无资产的 release 应能解析")
}

// 多资产：优先带 fanginput 的 zip，别挑到源码包
if let r = parseRelease("""
{"tag_name":"v0.4.0","assets":[
 {"name":"source.zip","browser_download_url":"https://example.com/s.zip","size":1},
 {"name":"fanginput-0.4.0.zip","browser_download_url":"https://example.com/f.zip","size":2}]}
""") {
    check(r.installable?.name == "fanginput-0.4.0.zip", "多资产时优先 fanginput 的 zip")
} else {
    failed.append("多资产 release 应能解析")
}

// 只有非 zip 资产：不可就地装
if let r = parseRelease(#"{"tag_name":"v0.5.0","assets":[{"name":"fanginput.pkg","browser_download_url":"https://example.com/f.pkg","size":3}]}"#) {
    check(r.installable == nil, "只有 pkg 时不提供就地安装")
} else {
    failed.append("pkg-only release 应能解析")
}

// 缺 tag_name / 坏 JSON
for (json, label) in [(#"{"assets":[]}"#, "缺 tag_name"), ("not json", "非 JSON")] {
    do {
        _ = try UpdateCheck.parseRelease(Data(json.utf8))
        failed.append("releases \(label) 应抛错")
    } catch let e as UpdateCheck.CheckError {
        check(e == (label == "缺 tag_name" ? .noRelease : .malformed), "releases \(label) 错误分类")
    } catch {
        failed.append("releases \(label) 抛了非 CheckError")
    }
}

// --- 汇总 ---

if !failed.isEmpty {
    for f in failed { FileHandle.standardError.write("FAIL: \(f)\n".data(using: .utf8)!) }
    print("update check: \(passed)/\(passed + failed.count) pass, \(failed.count) failed")
    exit(1)
}
print("update check: \(passed)/\(passed) pass")
