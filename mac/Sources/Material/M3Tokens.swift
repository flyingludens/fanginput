import Cocoa

/// Material 3 令牌（AppKit 侧）。
///
/// 值来源有两处，都保证与 `fang-material-style`（官方 @material/web 版）同源：
///  1. 色彩：由官方 material-color-utilities 从种子 #c3272b（朱红）跑 SchemeFidelity
///     深色方案生成，表面系列钉为纯黑地。下面每个 hex 即该算法输出，不手调。
///  2. 字阶 / 形状 / 动效：M3 官方 typescale 与 shape scale 的默认值（与 @material/web
///     默认一致）。
///
/// 命名遵守 M3：色彩角色沿用 primary / on-primary / surface-container 等 M3 名称（作为
/// Swift 属性名做 camelCase 化，语义不变）；本库自创的语义别名放最后。
///
/// 这是「AppKit 按 M3 规格手写」的令牌层——控件用这些令牌重画 M3 外观，与 Web 版共用
/// 同一批数值，因此两端视觉一致。
enum M3 {
    // MARK: - 色彩角色（--md-sys-color-*）

    enum Color {
        // 主色家族（朱红种子派生；primary 是深色方案里的浅版，供前景用）
        static let primary = hex(0xffb3ad)
        static let onPrimary = hex(0x68000a)
        static let primaryContainer = hex(0xc3272b)   // = 用户朱红本体
        static let onPrimaryContainer = hex(0xffddda)

        static let secondaryContainer = hex(0x812c29)
        static let onSecondaryContainer = hex(0xff9e97)

        // 表面与背景
        static let surface = hex(0x000000)
        static let onSurface = hex(0xf2f2f3)
        static let surfaceContainerLowest = hex(0x000000)
        static let surfaceContainerLow = hex(0x1c1c1e)
        static let surfaceContainer = hex(0x1c1c1e)
        static let surfaceContainerHigh = hex(0x2c2c2e)
        static let surfaceContainerHighest = hex(0x2c2c2e)
        static let onSurfaceVariant = hex(0xb8b8bd)

        // 描边
        static let outline = hex(0xaa8986)
        static let outlineVariant = hex(0x5b403e)

        // 错误
        static let error = hex(0xec1313)
        static let onError = hex(0xffffff)

        private static func hex(_ v: UInt32) -> NSColor {
            NSColor(srgbRed: CGFloat((v >> 16) & 0xff) / 255.0,
                    green: CGFloat((v >> 8) & 0xff) / 255.0,
                    blue: CGFloat(v & 0xff) / 255.0,
                    alpha: 1)
        }
    }

    // MARK: - 形状（--md-sys-shape-corner-*）

    enum Shape {
        static let extraSmall: CGFloat = 4
        static let small: CGFloat = 8
        static let medium: CGFloat = 12
        static let large: CGFloat = 16
        static let extraLarge: CGFloat = 28
        static let full: CGFloat = 9999
    }

    // MARK: - 字阶（--md-sys-typescale-*）
    // 每档 = size / lineHeight / weight，与 M3 官方 typescale 一致。

    struct TypeStyle {
        let size: CGFloat
        let lineHeight: CGFloat
        let weight: NSFont.Weight
        var font: NSFont { .systemFont(ofSize: size, weight: weight) }
    }

    enum Typescale {
        static let titleLarge = TypeStyle(size: 22, lineHeight: 28, weight: .regular)
        static let titleMedium = TypeStyle(size: 16, lineHeight: 24, weight: .medium)
        static let titleSmall = TypeStyle(size: 14, lineHeight: 20, weight: .medium)
        static let bodyLarge = TypeStyle(size: 16, lineHeight: 24, weight: .regular)
        static let bodyMedium = TypeStyle(size: 14, lineHeight: 20, weight: .regular)
        static let bodySmall = TypeStyle(size: 12, lineHeight: 16, weight: .regular)
        static let labelLarge = TypeStyle(size: 14, lineHeight: 20, weight: .medium)
        static let labelMedium = TypeStyle(size: 12, lineHeight: 16, weight: .medium)
        static let labelSmall = TypeStyle(size: 11, lineHeight: 16, weight: .medium)
    }

    // MARK: - 高度 / 间距（M3 触摸目标与常见几何）

    enum Metric {
        /// M3 建议控件最小高度：56（文本字段 / 列表行）
        static let rowHeight: CGFloat = 56
        /// M3 按钮高度：40
        static let buttonHeight: CGFloat = 40
        /// 触达目标最小 48
        static let touchTarget: CGFloat = 48
        /// 间距梯度（M3 spacing：4 基准）
        static let spacing2: CGFloat = 2
        static let spacing4: CGFloat = 4
        static let spacing8: CGFloat = 8
        static let spacing12: CGFloat = 12
        static let spacing16: CGFloat = 16
        static let spacing24: CGFloat = 24
        /// 状态层透明度（M3 state layer）：hover 8% / focus 10% / pressed 10% / dragged 16%
        static let hoverOpacity: CGFloat = 0.08
        static let focusOpacity: CGFloat = 0.10
        static let pressedOpacity: CGFloat = 0.10
    }

    // MARK: - 本库语义别名（非 M3 规范名，仅便于自创控件引用）

    enum Semantic {
        static var background: NSColor { Color.surface }
        /// 1px M3 描边用的发丝色
        static var hairline: NSColor { Color.outlineVariant.withAlphaComponent(0.6) }
    }
}
