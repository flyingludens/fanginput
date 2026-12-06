// 「打开设置」的可执行文件挑选，以及自更新目标目录的解析。
// 这两个逻辑守的是同一类故障：包被换掉/删掉后，程序还在按旧路径找东西。
import Foundation

var passed = 0
var failed: [String] = []

func check(_ cond: Bool, _ msg: String) {
    if cond { passed += 1 } else { failed.append(msg) }
}

// --- SettingsLaunch.pick：跳过不存在的，取第一个能跑的

let home = "/Users/example"
let system = "/Library/Input Methods/fanginput.app/Contents/MacOS/fanginput"
let user = "/Users/example/Library/Input Methods/fanginput.app/Contents/MacOS/fanginput"
let bundle = "/Users/example/Library/Input Methods/fanginput.app/Contents/MacOS/fanginput"

let candidates = SettingsLaunch.candidates(bundleExecutable: URL(fileURLWithPath: bundle), home: home)
check(candidates.count == 3, "候选有三条：当前 bundle、系统级、用户级")
check(candidates[0] == bundle, "第一条是当前 bundle 的可执行文件")
check(candidates[1] == system, "第二条是系统级安装位置")
check(candidates[2] == user, "第三条是用户级安装位置")

check(SettingsLaunch.pick(candidates) { $0 == bundle } == bundle, "当前 bundle 能跑就用它")
check(SettingsLaunch.pick(candidates) { $0 == system } == system,
      "当前 bundle 被删（pkg 装了系统级）时退到 /Library")
check(SettingsLaunch.pick(candidates) { $0 == user } == user, "系统级也没有时退到用户级")
check(SettingsLaunch.pick(candidates) { _ in false } == nil, "一个都没有时返回 nil（调用方记日志）")

// --- SelfUpdater.resolveInstallDir：更新目标就是正在运行的那一份

let sysApp = URL(fileURLWithPath: "/Library/Input Methods/fanginput.app")
let userApp = URL(fileURLWithPath: "\(home)/Library/Input Methods/fanginput.app")
let buildApp = URL(fileURLWithPath: "\(home)/Documents/Projects/best-input/mac/build/fanginput.app")

check(SelfUpdater.resolveInstallDir(env: "/tmp/fake.app", bundleURL: sysApp, home: home).path == "/tmp/fake.app",
      "FANGINPUT_INSTALL_DIR 优先（手动验证用）")
check(SelfUpdater.resolveInstallDir(env: nil, bundleURL: sysApp, home: home).path == sysApp.path,
      "系统级安装 → 就地更新 /Library")
check(SelfUpdater.resolveInstallDir(env: nil, bundleURL: userApp, home: home).path == userApp.path,
      "用户级安装 → 就地更新 ~/Library")
check(SelfUpdater.resolveInstallDir(env: nil, bundleURL: buildApp, home: home).path == userApp.path,
      "从构建目录跑的副本不作为更新目标，回落到用户级安装位置")
check(SelfUpdater.resolveInstallDir(env: nil, bundleURL: nil, home: home).path == userApp.path,
      "没有 bundle（命令行工具）时回落到用户级安装位置")
check(SelfUpdater.resolveInstallDir(env: "", bundleURL: nil, home: home).path == userApp.path,
      "空的环境变量等于没设")

if !failed.isEmpty {
    for f in failed { FileHandle.standardError.write("FAIL: \(f)\n".data(using: .utf8)!) }
    print("settings launch: \(passed)/\(passed + failed.count) pass, \(failed.count) failed")
    exit(1)
}
print("settings launch: \(passed)/\(passed) pass")
