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

    // MARK: - 尺寸（M3 官方值 + 桌面 compact 密度档）
    //
    // M3 各组件的「默认高度」是触屏档（文本字段/列表 56、按钮 40，目标尺寸 48–56）。
    // 那是给 Android 触屏的。Google 自己的 Web 桌面界面（Gmail/Drive/Console）用
    // M3 的 density scale 降档：每档 −4dp，height = 默认 + 4×档位。
    // 这里是桌面设置界面，取 compact 档：
    //   文本字段/下拉  56 → 40（密度 −4，官方 compact）
    //   按钮          40 → 36（密度 −1）
    //   列表行        56 → 48（密度 −2）
    // 开关轨道是图形尺寸（M3 规定图标/字形不随密度缩放），保持 52×32，只缩行高。
    // 触达目标仍 ≥44（macOS 指针），不因密度降到不可点。

    enum Metric {
        // ---- 控件高度（compact 密度档）----

        /// 按钮容器高：官方默认 40，桌面密度 −1 → 36
        static let buttonHeight: CGFloat = 36
        /// 文本字段 / 下拉容器高：官方默认 56，桌面密度 −4（compact）→ 40
        static let fieldHeight: CGFloat = 40
        /// 列表项单行：官方默认 56，密度 −2 → 48
        static let listItemHeight: CGFloat = 48
        /// 触达目标最小（macOS 指针 44；密度只缩视觉高，不动点击区）
        static let touchTarget: CGFloat = 44

        /// 开关轨道：图形尺寸，M3 规定不随密度缩放 → 52×32
        static let switchTrackWidth: CGFloat = 52
        static let switchTrackHeight: CGFloat = 32
        static let switchHandle: CGFloat = 16
        static let switchHandleSelected: CGFloat = 24
        static let switchInset: CGFloat = 4

        /// 文本字段左右内边距：官方 16（密度不改水平内边距）
        static let fieldPaddingH: CGFloat = 16
        /// 按钮左右内边距：官方 24，compact 可略收；保持 24（M3 不因密度改水平间距）
        static let buttonPaddingH: CGFloat = 24

        /// 表单字段标准宽（桌面表单常用）
        static let fieldWidth: CGFloat = 300
        /// 表单标签列宽（控件左对齐到其后）
        static let labelColumnWidth: CGFloat = 72
        /// 独立下拉/短字段宽
        static let controlWidth: CGFloat = 220

        /// 图标尺寸：官方 leading/trailing icon 24（不随密度变）
        static let iconSize: CGFloat = 24
        /// 描边宽：M3 outline 1px，聚焦 2px
        static let outlineWidth: CGFloat = 1
        static let outlineWidthFocused: CGFloat = 2

        /// 间距梯度（M3 spacing：4 基准）
        static let spacing2: CGFloat = 2
        static let spacing4: CGFloat = 4
        static let spacing8: CGFloat = 8
        static let spacing12: CGFloat = 12
        static let spacing16: CGFloat = 16
        static let spacing24: CGFloat = 24

        /// 状态层透明度（M3 state layer）：hover 8% / focus 10% / pressed 10%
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
