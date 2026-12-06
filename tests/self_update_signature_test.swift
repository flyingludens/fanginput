// 自更新的签名策略与指纹比对：
//   · 哪些「当前包 → 新包」组合允许替换（写错就是永远收不到更新，或换进别人签的包）
//   · 指纹归一化（人能贴 `openssl`/`security` 的输出，带不带冒号都认）
import Foundation

var passed = 0
var failed: [String] = []

func check(_ cond: Bool, _ msg: String) {
    if cond { passed += 1 } else { failed.append(msg) }
}

let adhoc = SelfUpdater.Signature.adhoc
let teamA = SelfUpdater.Signature(identity: .team("24755ZUD99"),
                                  fingerprint: nil, authority: "Apple Development: A")
let teamB = SelfUpdater.Signature(identity: .team("OTHERTEAM1"),
                                  fingerprint: nil, authority: "Apple Development: B")

check(SelfUpdater.Signature.allowsReplacing(current: adhoc, with: adhoc), "ad-hoc → ad-hoc 允许")
check(SelfUpdater.Signature.allowsReplacing(current: adhoc, with: teamA),
      "ad-hoc → 有 Team 允许（本地 install.sh 装的包要能收到签名发布的更新）")
check(SelfUpdater.Signature.allowsReplacing(current: teamA, with: teamA), "同 Team 允许")
check(!SelfUpdater.Signature.allowsReplacing(current: teamA, with: teamB), "不同 Team 拒绝")
check(!SelfUpdater.Signature.allowsReplacing(current: teamA, with: adhoc), "有 Team → ad-hoc 拒绝（不能把身份丢掉）")

check(adhoc.described == "ad-hoc", "ad-hoc 的文案")
check(teamA.described == "Team 24755ZUD99", "Team 的文案带团队号")

// 指纹比对：忽略大小写、冒号、空格
check(SelfUpdater.Signature.sameFingerprint("AA:BB:CC", "aabbcc"), "大小写与冒号不影响比对")
check(SelfUpdater.Signature.sameFingerprint("AA BB CC", "AA:BB:CC"), "空格不影响比对")
check(!SelfUpdater.Signature.sameFingerprint("AA:BB", "AA:BC"), "不同指纹不相等")
check(!SelfUpdater.Signature.sameFingerprint(nil, nil), "两边都没有指纹不算相同（不能凭空调过）")
check(!SelfUpdater.Signature.sameFingerprint("", ""), "空串不算相同")

// 短指纹：前 4 组 + 后 2 组，完整值仍保留在 fingerprint 里
let long = "1A:2B:3C:4D:5E:6F:70:81:92:A3:B4:C5:D6:E7:F8:09:1A:2B:3C:4D:5E:6F:70:81:92:A3:B4:C5:D6:E7:F8:09"
let signed = SelfUpdater.Signature(identity: .team("X"), fingerprint: long, authority: "Apple Development: A")
check(signed.shortFingerprint == "1A:2B:3C:4D … F8:09", "短指纹是前 4 组 + 后 2 组（实际 \(signed.shortFingerprint ?? "nil")）")
check(signed.fingerprint == long, "完整指纹不被截断")
check(adhoc.shortFingerprint == nil, "ad-hoc 没有指纹")

if !failed.isEmpty {
    for f in failed { FileHandle.standardError.write("FAIL: \(f)\n".data(using: .utf8)!) }
    print("self update signature: \(passed)/\(passed + failed.count) pass, \(failed.count) failed")
    exit(1)
}
print("self update signature: \(passed)/\(passed) pass")
