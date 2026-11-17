import SwiftUI

/// SwiftUI 主题：色值取自 M3Tokens（朱红 #c3272b 种子经官方算法生成），
/// 字号按 macOS 系统字号（正文 13 / 小字 11），不裸用 M3 触屏字阶。
enum Theme {
    // 色（引用 M3 算法输出的色值；SwiftUI Color 从 NSColor 转，保持同源）
    static let surface = Color(nsColor: M3.Color.surface)
    static let surfaceContainer = Color(nsColor: M3.Color.surfaceContainer)
    static let surfaceContainerHigh = Color(nsColor: M3.Color.surfaceContainerHigh)
    static let surfaceContainerHighest = Color(nsColor: M3.Color.surfaceContainerHighest)
    static let onSurface = Color(nsColor: M3.Color.onSurface)
    static let onSurfaceVariant = Color(nsColor: M3.Color.onSurfaceVariant)
    static let outline = Color(nsColor: M3.Color.outline)
    static let outlineVariant = Color(nsColor: M3.Color.outlineVariant)
    /// 主题强调色 = 朱红本体（primaryContainer 是 #c3272b，深色方案里 primary 是浅粉，不用于此）
    static let accent = Color(nsColor: M3.Color.primaryContainer)
    static let danger = Color(nsColor: M3.Color.error)

    // 字号（macOS 系统字号体系）
    enum Font {
        static let body = SwiftUI.Font.system(size: 13)
        static let bodyMedium = SwiftUI.Font.system(size: 13, weight: .medium)
        static let small = SwiftUI.Font.system(size: 11)
        static let smallStrong = SwiftUI.Font.system(size: 11, weight: .semibold)
        /// 候选词大字号
        static let candidate = SwiftUI.Font.system(size: 18)
        static let candidateNumber = SwiftUI.Font.system(size: 11)
    }

    // 几何（尺寸读 M3 间距刻度，不写裸值）
    enum Metric {
        static let rowHeight: CGFloat = 32
        /// 行水平内边距：M3 spacing s16（比原 s12 更宽松）
        static let rowPaddingH: CGFloat = M3.Spacing.s16
        /// 行竖直内边距：M3 spacing s8，行高作最小高，内容上下留白
        static let rowPaddingV: CGFloat = M3.Spacing.s8
        static let cornerRadius: CGFloat = 12
        static let sectionGap: CGFloat = 20
        /// 设置页内容固定宽度（窗口 440 − 两侧 gutter 20×2）。卡片按此固定，不随展开/滚动条变化。
        static let settingsContentWidth: CGFloat = 400

        // 下拉选择器（全部读 M3 间距/形状令牌，不散落裸值）
        /// 触发控件高：与行内控件对齐
        static let controlHeight: CGFloat = 30
        /// 菜单项高（比触发控件略高，便于点选）
        static let menuItemHeight: CGFloat = 32
        /// 菜单项左右内边距：M3 spacing s12
        static let menuItemPaddingH: CGFloat = M3.Spacing.s12
        /// 菜单容器内边距：M3 spacing s4
        static let menuPadding: CGFloat = M3.Spacing.s4
        /// 菜单项之间间距：M3 spacing s2
        static let menuItemSpacing: CGFloat = M3.Spacing.s2
        /// 触发控件圆角：M3 shape small=8
        static let selectCorner: CGFloat = M3.Shape.small
        /// 菜单容器圆角：M3 shape medium=12
        static let menuCorner: CGFloat = M3.Shape.medium
        /// 菜单项圆角：M3 shape extra-small=4
        static let menuItemCorner: CGFloat = M3.Shape.extraSmall
        /// 下拉控件最小宽
        static let dropdownWidth: CGFloat = 180
        /// 箭头图标尺寸
        static let selectChevron: CGFloat = 10
        /// 选中勾图标尺寸
        static let selectCheck: CGFloat = 11
    }
}
