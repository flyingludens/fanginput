import Carbon
import Cocoa

/// 全局热键。含 Command 的组合键到不了输入法：IMK 的按键通道在系统那一层就被
/// 菜单/快捷键处理掉了，所以只能自己向系统注册一个热键来收。
final class HotKey {
    private var hotKeyRefs: [EventHotKeyRef] = []
    private var handlerRef: EventHandlerRef?
    private var action: (() -> Void)?

    deinit {
        for ref in hotKeyRefs { UnregisterEventHotKey(ref) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
    }

    /// 一位或多位组合，任一命中都触发。应用菜单的快捷键会先于热键生效
    /// （TextEdit 的 Cmd+; 是「检查拼写」），所以留一个不常用的备选。
    @discardableResult
    func register(keyCode: UInt32, modifiers: [UInt32], action: @escaping () -> Void) -> Bool {
        self.action = action

        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                 eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, _, userData in
            guard let userData else { return noErr }
            let hotKey = Unmanaged<HotKey>.fromOpaque(userData).takeUnretainedValue()
            hotKey.action?()
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handlerRef)
        guard status == noErr else { return false }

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
        return any
    }
}
