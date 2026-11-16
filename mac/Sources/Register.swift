import Carbon
import Foundation

/// 输入法注册相关的命令行入口。安装脚本调这几个：
///   BestInput --register          把当前 bundle 交给 TIS 注册，并尽量启用
///   BestInput --check-source      查注册表里有没有它、是否已启用（退出码 0/1/2）
enum InputSource {
    static let id = "com.yg.inputmethod.BestInput"

    static func register(bundleURL: URL) -> OSStatus {
        TISRegisterInputSource(bundleURL as CFURL)
    }

    static func find() -> TISInputSource? {
        let list = TISCreateInputSourceList(nil, true).takeRetainedValue() as! [TISInputSource]
        for s in list {
            guard let p = TISGetInputSourceProperty(s, kTISPropertyInputSourceID) else { continue }
            if let v = Unmanaged<AnyObject>.fromOpaque(p).takeUnretainedValue() as? String, v == id {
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

    static func isEnabled(_ s: TISInputSource) -> Bool {
        guard let p = TISGetInputSourceProperty(s, kTISPropertyInputSourceIsEnabled) else { return false }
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
