import SwiftUI

/// M3 按钮变体
enum M3ButtonVariant { case filled, tonal, outlined, text }

/// 符合 Material 3 的按钮：40dp 高、pill 形状、label-large(14/500)、24dp/16dp 内边距、
/// state layer(hover 8% / pressed 12%)。filled=主色实心、outlined=描边、text=纯文字、tonal=次级实心。
struct M3Button: View {
    let title: String
    var variant: M3ButtonVariant = .filled
    var destructive: Bool = false
    var enabled: Bool = true
    var isDefault: Bool = false
    let action: () -> Void

    @State private var hovered = false
    @State private var pressed = false

    private var accentOrDanger: Color { destructive ? Theme.danger : Theme.accent }

    private var ink: Color {
        guard enabled else { return Theme.onSurface.opacity(0.38) }
        switch variant {
        case .filled: return .white
        case .tonal: return Theme.onSurface
        case .outlined, .text: return destructive ? Theme.danger : Theme.onSurface
        }
    }
    private var container: Color {
        switch variant {
        case .filled: return destructive ? Theme.danger : Theme.accent
        case .tonal: return Theme.surfaceContainerHighest
        case .outlined, .text: return .clear
        }
    }
    private var stateLayer: Color {
        guard enabled else { return .clear }
        switch variant {
        case .filled: return .white
        case .tonal: return Theme.onSurface
        case .outlined, .text: return destructive ? Theme.danger : Theme.onSurface
        }
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(ink)
                .padding(.horizontal, 16)
                .frame(height: 40)
                .background(container)
                .clipShape(Capsule())
                .overlay(
                    Group {
                        if variant == .outlined {
                            Capsule().stroke(enabled ? Theme.outline : Theme.outline.opacity(0.4),
                                             lineWidth: M3.Component.outlineWidth)
                        }
                    }
                )
                .overlay(
                    Capsule().fill(stateLayer.opacity(pressed ? 0.12 : (hovered ? 0.08 : 0)))
                )
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .disabled(!enabled)
        .onHover { hovered = $0 }
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in pressed = true }
                .onEnded { _ in pressed = false }
        )
        .modifier(DefaultActionIfNeeded(isDefault: isDefault))
    }
}

/// 给默认按钮挂 Enter 触发
private struct DefaultActionIfNeeded: ViewModifier {
    let isDefault: Bool
    func body(content: Content) -> some View {
        if isDefault { content.keyboardShortcut(.defaultAction) } else { content }
    }
}
