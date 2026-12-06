// 自更新的签名身份策略：哪些「当前包 → 新包」组合允许替换。
// 这条策略决定本地 ad-hoc 装的包能不能收到签名发布的更新，写错了就是永远收不到。
import Foundation

var passed = 0
var failed: [String] = []

func check(_ cond: Bool, _ msg: String) {
    if cond { passed += 1 } else { failed.append(msg) }
}

let adhoc = SelfUpdater.Signature.adhoc
let teamA = SelfUpdater.Signature.team("24755ZUD99")
let teamB = SelfUpdater.Signature.team("OTHERTEAM1")

check(SelfUpdater.Signature.allowsReplacing(current: adhoc, with: adhoc), "ad-hoc → ad-hoc 允许")
check(SelfUpdater.Signature.allowsReplacing(current: adhoc, with: teamA),
      "ad-hoc → 有 Team 允许（本地 install.sh 装的包要能收到签名发布的更新）")
check(SelfUpdater.Signature.allowsReplacing(current: teamA, with: teamA), "同 Team 允许")
check(!SelfUpdater.Signature.allowsReplacing(current: teamA, with: teamB), "不同 Team 拒绝")
check(!SelfUpdater.Signature.allowsReplacing(current: teamA, with: adhoc), "有 Team → ad-hoc 拒绝（不能把身份丢掉）")

check(adhoc.described == "ad-hoc", "ad-hoc 的文案")
check(teamA.described == "Team 24755ZUD99", "Team 的文案带团队号")

if !failed.isEmpty {
    for f in failed { FileHandle.standardError.write("FAIL: \(f)\n".data(using: .utf8)!) }
    print("self update signature: \(passed)/\(passed + failed.count) pass, \(failed.count) failed")
    exit(1)
}
print("self update signature: \(passed)/\(passed) pass")
