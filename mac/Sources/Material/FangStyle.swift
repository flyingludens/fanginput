import Cocoa

/// 我的样式层（fang 桌面端定制）。
///
/// 【这一层才是"我的样式"】——所有在 M3 官方基准之上的定制都放这里，包括：
///  - 桌面密度档（compact）：把官方默认高度按 M3 density scale 降档
///  - 字号的 px→pt 折算（Web CSS px 到 macOS pt 的观感对齐）
///  - 表单几何（字段宽、标签列宽、控件宽）
///  - 窗口初始几何
///  - 语义别名（把 M3 角色映射成我习惯用的名字）
///
/// 铁律：这里的一切**引用 `M3.*` 基准令牌**，不重复官方数值。要降档就写
/// `M3.Component.fieldHeight + M3.densityInterval * Float(-4)` 这种，让"官方基准 + 我的偏移"
/// 在代码里一眼可读；官方值改了，这里自动跟着走，不会分叉。
enum FangStyle {

    // MARK: - 桌面密度档（M3 density scale：height = 默认 + 4×档位）

    enum Density {
        /// 文本字段/下拉：密度 −4（compact，56 → 40）
        static let fieldStep: CGFloat = -4
        /// 按钮：密度 −1（40 → 36）
        static let buttonStep: CGFloat = -1
        /// 列表行：密度 −2（56 → 48）
        static let listStep: CGFloat = -2
    }

    // MARK: - 控件高度（官方基准 + 我的密度偏移）

    enum Metric {
        static var buttonHeight: CGFloat {
            M3.Component.buttonHeight + M3.densityInterval * Density.buttonStep
        }
        static var fieldHeight: CGFloat {
            M3.Component.fieldHeight + M3.densityInterval * Density.fieldStep
        }
        static var listItemHeight: CGFloat {
            M3.Component.listItemHeight + M3.densityInterval * Density.listStep
        }
        /// 触达目标最小（macOS 指针 44；密度只缩视觉高，不动点击区）
        static let touchTarget: CGFloat = 44

        // 开关：图形尺寸，直接引用官方基准（不随密度缩放）
        static var switchTrackWidth: CGFloat { M3.Component.switchTrackWidth }
        static var switchTrackHeight: CGFloat { M3.Component.switchTrackHeight }
        static var switchHandle: CGFloat { M3.Component.switchHandle }
        static var switchHandleSelected: CGFloat { M3.Component.switchHandleSelected }
        static var switchInset: CGFloat { M3.Component.switchInset }

        // 内边距 / 图标 / 描边：引用官方基准
        static var fieldPaddingH: CGFloat { M3.Component.fieldPaddingH }
        static var buttonPaddingH: CGFloat { M3.Component.buttonPaddingH }
        static var iconSize: CGFloat { M3.Component.iconSize }
        static var outlineWidth: CGFloat { M3.Component.outlineWidth }
        static var outlineWidthFocused: CGFloat { M3.Component.outlineWidthFocused }

        // 间距：引用官方 spacing scale
        static var spacing2: CGFloat { M3.Spacing.s2 }
        static var spacing4: CGFloat { M3.Spacing.s4 }
        static var spacing8: CGFloat { M3.Spacing.s8 }
        static var spacing12: CGFloat { M3.Spacing.s12 }
        static var spacing16: CGFloat { M3.Spacing.s16 }
        static var spacing24: CGFloat { M3.Spacing.s24 }

        // ---- 候选条几何（我的定制：输入法候选条是紧凑浮层，不套设置页的列表行高）----
        /// 候选行高：输入法候选条专用（16pt 字配 34 行高，上下有呼吸；26 太挤、48 太空）
        static let candidateRowHeight: CGFloat = 34
        /// 候选条内边距
        static let candidatePadding: CGFloat = 8

        // ---- 表单几何（我的定制，M3 无规定值）----
        /// 表单字段标准宽
        static let fieldWidth: CGFloat = 300
        /// 表单标签列宽（控件左对齐到其后）
        static let labelColumnWidth: CGFloat = 72
        /// 独立下拉/短字段宽
        static let controlWidth: CGFloat = 220

        // ---- 窗口初始几何（我的定制，可调整窗口的默认/最小尺寸）----
        static let settingsWindowInit = CGSize(width: 440, height: 420)
        static let settingsWindowMin = CGSize(width: 360, height: 300)
        static let configWindowInit = CGSize(width: 440, height: 480)
        static let configWindowMin = CGSize(width: 440, height: 480)
        static let editorPanelWidth: CGFloat = 470
        static let editorPanelMinHeight: CGFloat = 320

        // 状态层透明度：引用官方基准
        static var hoverOpacity: CGFloat { M3.State.hover }
        static var focusOpacity: CGFloat { M3.State.focus }
        static var pressedOpacity: CGFloat { M3.State.pressed }
    }

    // MARK: - 字体（M3 px 折算到 macOS pt）

    /// CSS px = 1 Cocoa pt（W3C/Apple：Mac 上 1 CSS px 映射为 1 point，163dpi 基线一致）。
    /// 不做任何缩放——M3 的 16px 就是 16pt，之前 ×0.82 是错缩。
    static let pxToPt: CGFloat = 1.0

    /// 便捷：M3 字阶 → 我折算后的 NSFont
    static func font(_ ts: M3.TypeStyle) -> NSFont {
        .systemFont(ofSize: ts.px, weight: ts.weight)
    }

    // MARK: - 语义别名（把 M3 角色映射成我惯用的名字，引用不重定义值）

    enum Semantic {
        static var background: NSColor { M3.Color.surface }
        static var surfaceHigh: NSColor { M3.Color.surfaceContainerHigh }
        static var accent: NSColor { M3.Color.primary }
        static var onAccent: NSColor { M3.Color.onPrimary }
        static var danger: NSColor { M3.Color.error }
        /// 增量/成功绿：M3 无标准 success 角色，本项目语义色（偏暗绿，纯黑底可读）
        static var positive: NSColor { NSColor(srgbRed: 0.1804, green: 0.6275, blue: 0.2627, alpha: 1) }
        static var inkFaint: NSColor { M3.Color.onSurfaceVariant.withAlphaComponent(0.45) }
        static var hairline: NSColor { M3.Color.outlineVariant.withAlphaComponent(0.6) }
    }
}
