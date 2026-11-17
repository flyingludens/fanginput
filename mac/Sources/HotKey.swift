import Carbon
import Cocoa

/// 全局热键。含 Command 的组合键到不了输入法：IMK 的按键通道在系统那一层就被
/// 菜单/快捷键处理掉了，所以只能自己向系统注册一个热键来收。
///
/// 线程约定：`InstallEventHandler`/`RegisterEventHotKey` 要求装在带主 runloop 的线程
/// （实际是主线程），回调里的 action 也会操作窗口/UI。因此只能在主线程调用 `register`。
final class HotKey {
    private var hotKeyRefs: [EventHotKeyRef] = []
    private var handlerRef: EventHandlerRef?
    private var action: (() -> Void)?

    deinit {
        unregister()
    }

    /// 移除已安装的 handler 和所有热键。注册前先调用，避免重复 InstallEventHandler
    /// 覆盖 handlerRef 造成 handler 泄漏 / 重复触发 / 悬空指针。
    private func unregister() {
        for ref in hotKeyRefs { UnregisterEventHotKey(ref) }
        hotKeyRefs.removeAll()
        if let handlerRef { RemoveEventHandler(handlerRef) }
        handlerRef = nil
    }

    /// 一位或多位组合，任一命中都触发。应用菜单的快捷键会先于热键生效
    /// （TextEdit 的 Cmd+; 是「检查拼写」），所以留一个不常用的备选。
    @discardableResult
    func register(keyCode: UInt32, modifiers: [UInt32], action: @escaping () -> Void) -> Bool {
        assert(Thread.isMainThread, "HotKey.register 必须在主线程调用")
        // 幂等：重复调用时先清掉旧的 handler / 热键，否则旧 handler 会累积。
        unregister()
        self.action = action

        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                 eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, _, userData in
            guard let userData else { return noErr }
            let hotKey = Unmanaged<HotKey>.fromOpaque(userData).takeUnretainedValue()
            hotKey.action?()
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handlerRef)
        guard status == noErr else {
            handlerRef = nil
            self.action = nil
            return false
        }

        var any = false
        for (index, modifier) in modifiers.enumerated() {
            let id = EventHotKeyID(signature: OSType(0x42495450), id: UInt32(index + 1))  // 'BITP'
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(keyCode, modifier, id,
                                             GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref {
                hotKeyRefs.append(ref)
                any = true
            }
        }
        // 全部失败时回滚，避免留下“半初始化”状态（handler 持有 action 强引用）。
        if !any {
            unregister()
            self.action = nil
        }
        return any
    }
}
