// 自更新的两个可直接验证的部件：
//   · helper 脚本本体（由 shell 测试拿它真跑一遍，验替换与回滚）
//   · 安装位置解析（FANGINPUT_INSTALL_DIR 覆盖、可写判断）
//
// 用法（run-tests.sh 会这么调）：
//   helper <target> <newApp> <work> <log>   打印助手脚本
//   where                                   打印 安装目录 / 可写 / 已装版本
import Foundation

let args = Array(CommandLine.arguments.dropFirst())
switch args.first {
case "helper":
    guard args.count == 5 else {
        FileHandle.standardError.write("usage: helper <target> <newApp> <work> <log>\n".data(using: .utf8)!)
        exit(2)
    }
    print(SelfUpdater.helperScript(target: args[1], newApp: args[2], work: args[3], log: args[4]),
          terminator: "")
case "where":
    let version = SelfUpdater.installedVersion ?? "-"
    print("\(SelfUpdater.installDir.path)|\(SelfUpdater.canInstall())|\(version)")
default:
    FileHandle.standardError.write("usage: helper|where\n".data(using: .utf8)!)
    exit(2)
}
