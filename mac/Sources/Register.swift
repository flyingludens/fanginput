import Carbon
import Foundation

/// 输入法注册相关的命令行入口。安装脚本调这几个：
///   fanginput --register          把当前 bundle 交给 TIS 注册，并尽量启用
///   fanginput --check-source      查注册表里有没有它、是否已启用（退出码 0/1/2）
enum InputSource {
    /// 与 Info.plist 的 CFBundleIdentifier 同源；硬编码副本曾在改名后让 --check-source 恒失败。
    static var id: String { Bundle.main.bundleIdentifier ?? "com.yg.inputmethod.fanginput" }

    /// 能真正被选中的输入源 ID。
    ///
    /// Info.plist 在 ComponentInputModeDict 里声明了输入模式后，TIS 里会有两条记录：
    /// 父条目 `com.yg.inputmethod.fanginput`（不可选中）和模式条目 `...fanginput.mode`
    /// （可选中）。TISSelectInputSource 对父条目返回成功但什么都不发生，所以选之前要
    /// 先找模式条目。改 Info.plist 的 tsInputModeListKey 键名时这里要同步。
    static let modeID = "com.yg.inputmethod.fanginput.mode"

    static func register(bundleURL: URL) -> OSStatus {
        TISRegisterInputSource(bundleURL as CFURL)
    }

    static func find() -> TISInputSource? { lookup(id) }

    /// 可选中、真正能接管按键的那条（模式条目）。取不到就退回父条目。
    static func findMode() -> TISInputSource? { lookup(modeID) ?? find() }

    private static func lookup(_ want: String) -> TISInputSource? {
        // TISCreateInputSourceList 返回 Unmanaged<CFArray>!：创建失败会返回 NULL，
        // 隐式解包 + as! 会直接崩，而 --check-source 是安装/诊断脚本依赖的入口。
        guard let cf = TISCreateInputSourceList(nil, true)?.takeRetainedValue(),
              let list = cf as? [TISInputSource] else { return nil }
        for s in list {
            guard let p = TISGetInputSourceProperty(s, kTISPropertyInputSourceID) else { continue }
            if let v = Unmanaged<AnyObject>.fromOpaque(p).takeUnretainedValue() as? String, v == want {
                return s
            }
        }
        return nil
    }

    @discardableResult
    static func enable(_ s: TISInputSource) -> Bool {
        let st = TISEnableInputSource(s)
        return st == noErr
    }

    /// 启用父条目（`Keyboard Input Method` 那条）。
    ///
    /// 系统设置 → 输入源 →「添加」列表是按父条目列的：HIToolbox 的
    /// AppleEnabledInputSources 里每个输入法有一条 `InputSourceKind = "Keyboard Input Method"`
    /// 的父记录，只有 mode 记录时设置里看不到它（--check-source 仍报 0，但设置面板和
    /// 输入法菜单都不显示）。SCIM 就是两条都在。所以注册时两条都要启用。
    @discardableResult
    static func enableParent() -> Bool {
        guard let s = find() else { return false }
        return enable(s)
    }

    /// 把输入源设为当前输入法。注册/重装之后系统可能把它从「当前使用的输入源」
    /// 列表里摘掉，这时切过去敲字只会出英文——重新选一次即可。
    @discardableResult
    static func select(_ s: TISInputSource) -> Bool {
        TISSelectInputSource(s) == noErr
    }

    static func isEnabled(_ s: TISInputSource) -> Bool {
        guard let p = TISGetInputSourceProperty(s, kTISPropertyInputSourceIsEnabled) else { return false }
        return (Unmanaged<AnyObject>.fromOpaque(p).takeUnretainedValue() as? Bool) ?? false
    }

    static func isSelected(_ s: TISInputSource) -> Bool {
        guard let p = TISGetInputSourceProperty(s, kTISPropertyInputSourceIsSelected) else { return false }
        return (Unmanaged<AnyObject>.fromOpaque(p).takeUnretainedValue() as? Bool) ?? false
    }

    /// 退出码：0 已注册且已启用；2 已注册未启用；1 根本没注册。
    static func check(verbose: Bool = true) -> Int32 {
        guard let s = find() else {
            if verbose { print("未注册：本次登录会话看不到 \(id)") }
            return 1
        }
        if isEnabled(s) {
            if verbose { print("已注册并已启用：\(id)") }
            return 0
        }
        if verbose { print("已注册但未启用：\(id)") }
        return 2
    }
}
