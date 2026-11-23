import Cocoa

/// AppKit 自绘控件里仍被业务代码复用的少量布局原语。
///
/// 历史上这里是一整套手写 Material 控件（MdSwitch/MdTextField/MdDropdown/MdListRow）
/// 与旧的 SwiftUI 设置页配套；设置页已改为 Web 实现，那些控件成为死代码已删除。
/// 仅保留候选面板还在用的发丝分隔线。
enum MdUI {
    /// 发丝分隔线（outline-variant 半透明，1px）。
    static func hairline() -> NSView {
        let v = NSView()
        v.wantsLayer = true
        v.layer?.backgroundColor = Md.Color.outlineVariant.withAlphaComponent(0.5).cgColor
        v.translatesAutoresizingMaskIntoConstraints = false
        v.heightAnchor.constraint(equalToConstant: AppKitTheme.Metrics.outlineWidth).isActive = true
        return v
    }
}
