import SwiftUI

/// SwiftUI 主题：色值取自 M3Tokens（朱红 #c3272b 种子经官方算法生成），
/// 字号按 macOS 系统字号（正文 13 / 小字 11），不裸用 M3 触屏字阶。
enum Theme {
    // 色（引用 M3 算法输出的色值；SwiftUI Color 从 NSColor 转，保持同源）
    static let surface = Color(nsColor: M3.Color.surface)
    static let surfaceContainer = Color(nsColor: M3.Color.surfaceContainer)
    /// 侧边栏底色：官方 navigation-drawer 标准容器用 surface，这里降一档做视觉分区
    static let surfaceContainerLow = Color(nsColor: M3.Color.surfaceContainerLow)
    static let surfaceContainerHigh = Color(nsColor: M3.Color.surfaceContainerHigh)
    static let surfaceContainerHighest = Color(nsColor: M3.Color.surfaceContainerHighest)
    static let onSurface = Color(nsColor: M3.Color.onSurface)
    static let onSurfaceVariant = Color(nsColor: M3.Color.onSurfaceVariant)
    static let outline = Color(nsColor: M3.Color.outline)
    static let outlineVariant = Color(nsColor: M3.Color.outlineVariant)
    /// 主题强调色 = 朱红本体（primaryContainer 是 #c3272b，深色方案里 primary 是浅粉，不用于此）
    static let accent = Color(nsColor: M3.Color.primaryContainer)
    /// 朱红容器上的墨色（官方 on-primary-container = #ffddda）——实心按钮/图标按钮的标签用它
    static let onAccent = Color(nsColor: M3.Color.onPrimaryContainer)
    /// 官方 primary（outlined 按钮标签、状态层用它，M3 的 outlined 文字不是纯白）
    static let primary = Color(nsColor: M3.Color.primary)
    /// tonal 按钮容器/墨色（官方 secondary-container 角色）
    static let secondaryContainer = Color(nsColor: M3.Color.secondaryContainer)
    static let onSecondaryContainer = Color(nsColor: M3.Color.onSecondaryContainer)
    static let danger = Color(nsColor: M3.Color.error)
    /// 危险文字的次级色（删除等 diff，比 error 稍暗，来自 FangStyle 语义层）
    static let dangerDim = Color(nsColor: FangStyle.Semantic.dangerDim)
    /// 输入控件（文本框/下拉）的默认描边：白色细线。
    /// 不用 M3 的 outline 角色——本主题下它是粉棕 #aa8986，用户指定要白线。
    /// 基色取 onSurface（近白 #f2f2f3），降到 55% 保留"细框"的观感而不抢文字。
    static let fieldOutline = onSurface.opacity(0.55)
    /// 控件聚焦时的描边：白色更实（M3 的 focus 用 primary，本主题会变粉，故不用）
    static let fieldOutlineFocused = onSurface.opacity(0.85)
    /// 卡片/容器描边：同一族白色，更淡（只做分区提示，不抢视线）
    static let cardOutline = onSurface.opacity(0.16)
    /// 列表内分隔线：结构照官方 md-comp-divider（1px、左右 16 缩进），颜色覆盖成白色族。
    ///
    /// 为什么覆盖：官方 divider 的默认色是 outline-variant，而本主题（朱红种子 + 纯黑底）
    /// 算出来的 outline-variant 是 #5b403e——粉棕色。官方值是可覆盖的令牌，不是必须照抄的常量；
    /// 用户要求"所有框线统一白色"，故这里用与卡片描边同族的白，只提一档透明度让分隔可见。
    static let divider = onSurface.opacity(0.20)

    // 字号（macOS 系统字号体系）
    enum Font {
        /// 正文：macOS 系统正文字号（等价 FangStyle.pt 对 body-large/body-medium 的映射）
        static let body = SwiftUI.Font.system(size: 13)
        /// 正文加粗：用于强调标签
        static let bodyMedium = SwiftUI.Font.system(size: 13, weight: .medium)
        /// 辅助小字：macOS 系统小字号（等价 FangStyle.pt 对 body-small 的映射）
        static let small = SwiftUI.Font.system(size: 11)
        /// 辅助小字加粗
        static let smallStrong = SwiftUI.Font.system(size: 11, weight: .semibold)
        /// 候选词大字号
        static let candidate = SwiftUI.Font.system(size: 18)
        /// 候选序号：比候选正文小一档，形成层级
        static let candidateNumber = SwiftUI.Font.system(size: 11)
        /// 页头标题：详情页分区名（M3 title-large 的角色，桌面取 15 配正文 13）
        static let title = SwiftUI.Font.system(size: 15, weight: .semibold)
        /// 按钮标签：M3 label-large 角色（14px/500），经 FangStyle.pt 映射到 macOS 13pt。
        /// 不直接用 M3.Component.buttonLabelSize(14)——那会让按钮比同屏其它文字大一号。
        static let buttonLabel = SwiftUI.Font.system(size: FangStyle.pt(for: M3.Component.buttonLabelSize),
                                                     weight: .medium)
    }

    // 几何（尺寸读 M3 间距刻度，不写裸值）
    enum Metric {
        /// 设置页行高 32：M3 列表项官方 56 是触屏尺度，macOS 设置行约 32
        static let rowHeight: CGFloat = 32
        /// 行水平内边距：M3 spacing s16（比原 s12 更宽松）
        static let rowPaddingH: CGFloat = M3.Spacing.s16
        /// 行竖直内边距：M3 spacing s8，行高作最小高，内容上下留白
        static let rowPaddingV: CGFloat = M3.Spacing.s8
        /// 卡片圆角 12：M3 shape medium（官方卡片用 large=16，桌面视觉偏大）
        static let cornerRadius: CGFloat = 12
        /// 分区间距 20：M3 spacing scale 无 20，取 16 与 24 之间的观感值
        static let sectionGap: CGFloat = 20
        /// 设置页内容固定宽度（窗口 440 − 两侧 gutter 20×2）。卡片按此固定，不随展开/滚动条变化。
        static let settingsContentWidth: CGFloat = 400

        // 间距：直接引用官方 spacing scale，供 SwiftUI 视图写 spacing/padding
        static let spacing2: CGFloat = M3.Spacing.s2
        static let spacing4: CGFloat = M3.Spacing.s4
        static let spacing8: CGFloat = M3.Spacing.s8
        static let spacing12: CGFloat = M3.Spacing.s12
        static let spacing16: CGFloat = M3.Spacing.s16
        static let spacing24: CGFloat = M3.Spacing.s24

        /// 控件/卡片描边宽度：0.5pt = 2x 屏上的 1 物理像素，真正的"细线"。
        /// 不用 M3.Component.outlineWidth（1pt）——它在 Retina 上渲染成 2px，肉眼偏粗。
        static let hairlineWidth: CGFloat = 0.5

        /// 控件描边的透明度
        static let borderOpacity: CGFloat = 0.6
        /// 不可见点击遮罩的透明度：给"点外部关闭"提供命中区，不是视觉值
        static let hitTestOpacity: CGFloat = 0.001

        // 编辑面板几何（M3 无面板概念，见登记表）
        static let panelPadding: CGFloat = 20
        /// 编辑面板内容宽：与配置窗口同宽
        static let editorContentWidth: CGFloat = 440
        /// 表单标签列宽（"提供商"/"端点"这类短标签）
        static let fieldLabelWidth: CGFloat = 56
        /// 字段内水平内边距
        static let fieldInnerPaddingH: CGFloat = 10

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
        /// 菜单最小宽（比触发字段窄时不再收缩，避免文字挤断）
        static let menuMinWidth: CGFloat = 200
        /// 箭头图标尺寸
        static let selectChevron: CGFloat = 10
        /// 选中勾图标尺寸
        static let selectCheck: CGFloat = 11
        /// 尾部 chevron（导航行）
        static let navChevron: CGFloat = 12

        // 原生开关缩放（系统 NSSwitch 54×24，缩到与本页行高协调）
        static let nativeSwitchScale: CGFloat = 0.75
        /// 原生 NSSwitch 宽 54：这是 macOS 系统开关尺寸，不是 M3 的 52
        static let nativeSwitchW: CGFloat = 54
        /// 原生 NSSwitch 高 24：macOS 系统开关尺寸
        static let nativeSwitchH: CGFloat = 24
        /// 开关 hover 光晕内边距
        static let switchHaloPadding: CGFloat = 4
        /// 开关 hover 光晕透明度
        static let switchHaloOpacity: CGFloat = 0.10
    }
}
