import SwiftUI

/// M3 按钮变体。取值全部对齐官方 @material/web（tokens v0_192），经 M3Tokens.swift 落地。
enum M3ButtonVariant { case filled, tonal, outlined, text }

/// 符合 Material 3 规范的按钮：
/// - 容器高 40dp、完全圆角（pill）、标签字阶 label-large（14/500，行高 20）
/// - 左右内边距按变体：filled/tonal/outlined = 24dp、text = 12dp（官方 leading/trailing-space）
/// - 状态层：hover 8% / focus 12% / pressed 12%（官方 md-sys-state）
/// - hover 抬升：filled/tonal 用 elevation level1（官方 hover-container-elevation）
/// - 禁用态：容器 onSurface@12%、标签 onSurface@38%（官方 disabled-* 值）
/// - 色彩角色：filled 容器=primary(本主题用朱红容器)、标签=on-accent；tonal 容器=secondaryContainer、
///   标签=onSecondaryContainer；outlined 标签=primary；text 标签=onSurface。
struct M3Button: View {
    let title: String
    var variant: M3ButtonVariant = .filled
    var destructive: Bool = false
    var enabled: Bool = true
    var isDefault: Bool = false
    let action: () -> Void

    @State private var hovered = false
    @State private var pressed = false
    @FocusState private var focused: Bool

    /// 填充型变体用「容器色 + 容器上的墨色」这一对（本主题容器用朱红）。
    private var pair: (container: Color, onContainer: Color) {
        if destructive { return (Theme.danger, Theme.dangerDim) }
        switch variant {
        case .filled: return (Theme.accent, Theme.onAccent)
        case .tonal: return (Theme.secondaryContainer, Theme.onSecondaryContainer)
        case .outlined, .text: return (.clear, Theme.onSurface)
        }
    }

    private var labelColor: Color {
        if !enabled { return Theme.onSurface.opacity(M3.Disabled.labelOpacity) }
        if destructive { return Theme.dangerDim }
        switch variant {
        case .filled: return pair.onContainer
        case .tonal: return Theme.onSecondaryContainer
        case .outlined: return Theme.primary       // 官方 outlined 标签 = primary
        case .text: return Theme.onSurface          // 官方 text 标签 = onSurface
        }
    }

    private var outlineColor: Color {
        guard variant == .outlined else { return .clear }
        return enabled ? Theme.outline : Theme.onSurface.opacity(M3.Disabled.outlineOpacity)  // 官方 disabled-outline-opacity
    }

    private var stateLayerColor: Color {
        if !enabled { return .clear }
        if destructive { return Theme.dangerDim }
        switch variant {
        case .filled: return pair.onContainer          // 官方 hover-state-layer-color = on-primary
        case .tonal: return Theme.onSecondaryContainer
        case .outlined: return Theme.primary           // 官方 outlined 状态层 = primary
        case .text: return Theme.onSurface
        }
    }

    private var stateLayerOpacity: CGFloat {
        if pressed { return M3.State.pressed }
        if focused { return M3.State.focus }
        if hovered { return M3.State.hover }
        return 0
    }

    /// filled/tonal 的 hover 抬升：官方 elevation level1（环境层 .3 + 键光层 .15）。
    private var hoverElevation: M3.Elevation.Shadow? {
        guard hovered, enabled, variant == .filled || variant == .tonal else { return nil }
        return M3.Elevation.level1.ambient
    }

    private var paddingH: CGFloat {
        variant == .text ? M3.Component.buttonPaddingHText : M3.Component.buttonPaddingHFilled
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: M3.Component.buttonLabelSize, weight: .medium))
                .foregroundStyle(labelColor)
                .padding(.horizontal, paddingH)
                .frame(height: M3.Component.buttonHeight)
                .background(
                    Capsule().fill(
                        enabled ? pair.container : Theme.onSurface.opacity(M3.Disabled.containerOpacity)
                    )
                )
                .clipShape(Capsule())
                .overlay(
                    Capsule().stroke(outlineColor, lineWidth: M3.Component.outlineWidth)
                )
                .overlay(
                    Capsule().fill(stateLayerColor.opacity(stateLayerOpacity))
                )
                .modifier(ButtonElevation(elevation: hoverElevation))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .disabled(!enabled)
        .focused($focused)
        .onHover { hovered = $0 }
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in pressed = true }
                .onEnded { _ in pressed = false }
        )
        .modifier(DefaultActionIfNeeded(isDefault: isDefault))
    }
}

/// hover 时给按钮加官方 elevation（两层 box-shadow：环境层 .3 + 键光层 .15）。
/// SwiftUI 的 .shadow 不显式暴露 spread，此处按官方 y/blur 落地。
private struct ButtonElevation: ViewModifier {
    let elevation: M3.Elevation.Shadow?
    func body(content: Content) -> some View {
        if let e = elevation {
            content
                .shadow(color: .black.opacity(e.alpha), radius: e.blur, x: 0, y: e.y)
                .shadow(color: .black.opacity(M3.Elevation.level1.key.alpha),
                        radius: M3.Elevation.level1.key.blur,
                        x: 0, y: M3.Elevation.level1.key.y)
        } else { content }
    }
}

/// 给默认按钮挂 Enter 触发
private struct DefaultActionIfNeeded: ViewModifier {
    let isDefault: Bool
    func body(content: Content) -> some View {
        if isDefault { content.keyboardShortcut(.defaultAction) } else { content }
    }
}
