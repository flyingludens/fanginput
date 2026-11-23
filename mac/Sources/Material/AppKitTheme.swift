import Cocoa

/// 我的样式层（fang 桌面端定制）。
///
/// 【这一层才是"我的样式"】——所有在 MD 官方基准之上的定制都放这里，包括：
///  - 桌面密度档（compact）：把官方默认高度按 MD density scale 降档
///  - 字号的 px→pt 折算（Web CSS px 到 macOS pt 的观感对齐）
///  - 表单几何（字段宽、标签列宽、控件宽）
///  - 窗口初始几何
///  - 语义别名（把 MD 角色映射成我习惯用的名字）
///
/// 铁律：这里的一切**引用 `Md.*` 基准令牌**，不重复官方数值。要降档就写
/// `Md.Component.fieldHeight + Md.densityInterval * Float(-4)` 这种，让"官方基准 + 我的偏移"
/// 在代码里一眼可读；官方值改了，这里自动跟着走，不会分叉。
enum AppKitTheme {

    // MARK: - 桌面密度档（MD density scale：height = 默认 + 4×档位）

    enum Density {
        /// 文本字段/下拉：密度 −4（compact，56 → 40）
        static let fieldStep: CGFloat = -4
        /// 按钮：密度 −1（40 → 36）
        static let buttonStep: CGFloat = -1
        /// 列表行：密度 −2（56 → 48）
        static let listStep: CGFloat = -2
        /// 导航项：密度 −4（官方 active-indicator 56 → 40，macOS 侧边栏行高）
        static let navStep: CGFloat = -4
    }

    // MARK: - 控件高度（官方基准 + 我的密度偏移）

    enum Metrics {
        // 控件高度：读布局令牌（= MD 基准 + 官方 density 偏移，Web/Swift 同源，不再各算一遍）
        static var buttonHeight: CGFloat { Fang.Layout.buttonHeight }
        static var fieldHeight: CGFloat { Fang.Layout.fieldHeight }
        static var listItemHeight: CGFloat { Fang.Layout.listItemHeight }
        /// 触达目标最小（macOS 指针 44，读布局令牌；密度只缩视觉高，不动点击区）
        static let touchTarget: CGFloat = Fang.Layout.hitTarget

        // 开关：自绘小号（原生 NSSwitch 54×24 尺寸/颜色不可定制，且偏大）。
        // 轨道 32×18、滑块 14、内缩 2——比系统开关明显小，主题朱红。
        /// 开关轨道宽 32（官方 52 的比例缩小版）
        static let switchTrackWidth: CGFloat = 32
        /// 开关轨道高 18（官方 32 的比例缩小版，宽高比与官方一致）
        static let switchTrackHeight: CGFloat = 18
        static var switchTrackSize: NSSize { NSSize(width: switchTrackWidth, height: switchTrackHeight) }
        /// 开关滑块直径 14（官方 16，随轨道等比缩）
        static let switchKnobDiameter: CGFloat = 14
        /// 开关滑块内缩 2（官方 4，随轨道等比缩）
        static let switchKnobInset: CGFloat = 2

        // 内边距 / 图标 / 描边：引用官方基准
        static var fieldPaddingHorizontal: CGFloat { Md.Component.fieldPaddingHorizontal }
        static var buttonPaddingHorizontal: CGFloat { Md.Component.buttonPaddingHorizontal }
        static var iconSize: CGFloat { Md.Component.iconSize }
        static var outlineWidth: CGFloat { Md.Component.outlineWidth }
        static var outlineWidthFocused: CGFloat { Md.Component.outlineWidthFocused }

        // 间距：引用官方 spacing scale
        static var spacing2: CGFloat { Md.Spacing.space2 }
        static var spacing4: CGFloat { Md.Spacing.space4 }
        static var spacing8: CGFloat { Md.Spacing.space8 }
        static var spacing12: CGFloat { Md.Spacing.space12 }
        static var spacing16: CGFloat { Md.Spacing.space16 }
        static var spacing24: CGFloat { Md.Spacing.space24 }

        // ---- 侧边栏导航（MD navigation drawer + 桌面密度档）----
        /// 导航项高：官方 active-indicator-height 56 按 density −4 降到 40（读布局令牌）
        static var navItemHeight: CGFloat { Fang.Layout.navItemHeight }
        /// 侧边栏宽：MD 无桌面侧栏，读布局令牌（macOS 按文字宽度定 200）
        static let sidebarWidth: CGFloat = Fang.Layout.sidebarWidth
        /// 导航项左右内缩（=space-8，读布局令牌）
        static let navItemInset: CGFloat = Fang.Layout.space8
        /// 导航图标：桌面取 18（读布局令牌 icon-lg）
        static let navIconSize: CGFloat = Fang.Layout.iconLarge

        // ---- 设置页几何（我的定制：macOS 设置界面行高比 MD Web 列表紧凑）----
        /// 设置页行高：macOS 设置行（字号 13 配 32 行高，读布局令牌）
        static let settingsRowHeight: CGFloat = Fang.Layout.settingsRowHeight
        /// 设置页/导航行尾部箭头图标（比 MD 的 24 小，配 13pt 正文）
        static let settingsIconSize: CGFloat = 16

        // ---- 候选条几何（我的定制：输入法候选条是紧凑浮层，不套设置页的列表行高）----
        /// 候选行高：输入法候选条专用（16pt 字配 34 行高，上下有呼吸；26 太挤、48 太空）
        static let candidateRowHeight: CGFloat = 34
        /// 候选条内边距
        static let candidatePadding: CGFloat = 8

        // ---- 表单几何（我的定制，MD 无规定值）----
        /// 表单字段标准宽（读布局令牌）
        static let fieldWidth: CGFloat = Fang.Layout.fieldWidth   // 同表单统一，按最长预期输入（端点 URL）定
        /// 表单标签列宽（控件左对齐到其后）
        static let labelColumnWidth: CGFloat = 72
        /// 独立下拉/短字段宽
        static let controlWidth: CGFloat = 220

        // MARK: 窗口几何（MD 无此类别，属桌面定制）
        //
        // MD 的 token 只有六类：color / elevation / motion / shape / state / typescale，
        // 没有窗口尺寸——它的目标平台是自适应屏幕，窗口由宿主 OS 管理。
        // 所以窗口几何必须自己定，但定法要有推导关系，不能四个数字各写各的。

        /// 窗口内容区页边距：所有窗口统一（MD spacing 24）
        static let windowPadding: CGFloat = Md.Spacing.space24

        /// 窗口圆角：无边框窗口要自己裁圆角（系统标题栏窗口自带）。
        /// 取 MD shape large（16）——比 extra-large 28 收敛，符合桌面窗口观感。
        static let windowCorner: CGFloat = Md.Shape.large

        /// 设置窗口：侧栏宽 + 详情最小宽 + 页边距×2
        static var settingsWindowInit: CGSize {
            CGSize(width: sidebarWidth + detailMinWidth + windowPadding * 2, height: 460)
        }
        static var settingsWindowMin: CGSize {
            CGSize(width: sidebarWidth + detailMinWidth + windowPadding * 2, height: 360)
        }
        /// 详情区最小宽：设置页卡片宽度基准（读布局令牌）
        static let detailMinWidth: CGFloat = Fang.Layout.settingsContentWidth

        /// 模型配置窗口：标签列 + 字段列 + 列间距 + 页边距×2
        static var configWindowInit: CGSize {
            let formWidth = fieldLabelColumnWidth + fieldWidth + Md.Spacing.space16
            return CGSize(width: formWidth + windowPadding * 2, height: 400)
        }
        static var configWindowMin: CGSize {
            CGSize(width: configWindowInit.width, height: 360)
        }
        /// 表单标签列宽（"提供商"/"端点"这类短标签）
        static let fieldLabelColumnWidth: CGFloat = 56

        /// 模型编辑面板（旧 SwiftUI sheet 用，保留兼容）
        static var editorPanelWidth: CGFloat { configWindowInit.width }
        static var editorPanelMinHeight: CGFloat { 320 }

        // 状态层透明度：引用官方基准
        static var hoverOpacity: CGFloat { Md.State.hover }
        static var focusOpacity: CGFloat { Md.State.focus }
        static var pressedOpacity: CGFloat { Md.State.pressed }
    }

    // MARK: - 字体（MD 字阶 → macOS 系统字号映射）

    // MD 的字阶是「触屏/Web」尺度：body-large 16px 在 Material 体系成立，但搬到 macOS
    // 系统级界面就偏大——macOS 正文是 13pt、小字 11pt（NSFont.systemFontSize /
    // smallSystemFontSize）。所以这里不是把 MD px 原样给 pt，而是**按角色映射到 macOS
    // 的系统字号**，得到"读起来像 macOS 设置界面"的观感；字重沿用 MD 的 role 意图。

    /// MD 字阶 role → macOS 字号。只映射角色，不缩放数值——用户看到的字号是 macOS 的。
    static func font(_ ts: Md.TypeStyle) -> NSFont {
        .systemFont(ofSize: pt(for: ts.px), weight: ts.weight)
    }

    /// 把 MD 的 px 值映射成 macOS 设置界面合理字号。
    /// MD 的常见档：16(body-large)/14(body-medium,label-large)/12(body-small)/11(label-small)。
    /// macOS 对应：16→13(正文)、14→13(控件标签也是正文级)、12→11(小字)、11→11。
    static func pt(for mdpx: CGFloat) -> CGFloat {
        switch mdpx {
        case ..<12: return 11            // label-small 11 → 11
        case 12..<14: return 11          // body-small / label-medium 12 → 11（辅助小字）
        case 14..<16: return 13          // body-medium / label-large 14 → 13（正文/控件标签）
        default: return 13               // body-large 16 及以上 → 13（正文，macOS 系统正文字号）
        }
    }

    /// 输入法候选条/润色浮层专用：这类是"阅读型大字号"，不套设置页的 13pt 缩放，
    /// 直接用 MD px（候选字要足够大可辨认）。候选正文 16、序号 12。
    static func fontRaw(_ ts: Md.TypeStyle) -> NSFont {
        .systemFont(ofSize: ts.px, weight: ts.weight)
    }

    /// 候选词正文字号：比 body-large(16) 再大一档，中文选字要看得清。
    static let candidateTextSize: CGFloat = 18

    // MARK: - 语义别名（把 MD 角色映射成我惯用的名字，引用不重定义值）

    enum Semantic {
        static var background: NSColor { Md.Color.surface }
        static var surfaceHigh: NSColor { Md.Color.surfaceContainerHigh }
        /// 强调色 = 当前主题色本体（设置里可改，默认纯黑）。不再钉死 primaryContainer。
        static var accent: NSColor { ThemeAccent.fill }
        static var onAccent: NSColor { ThemeAccent.onFill }
        static var danger: NSColor { Md.Color.error }
        /// 暗红：diff 删除项用（比 error 的亮红更沉，近黑底上不刺眼）
        static var dangerDim: NSColor { NSColor(srgbRed: 0.65, green: 0.12, blue: 0.12, alpha: 1) }
        /// 增量/成功绿：MD 无标准 success 角色，本项目语义色（偏暗绿，纯黑底可读）
        static var positive: NSColor { NSColor(srgbRed: 0.1804, green: 0.6275, blue: 0.2627, alpha: 1) }
        static var inkFaint: NSColor { Md.Color.onSurfaceVariant.withAlphaComponent(0.45) }
        static var hairline: NSColor { Md.Color.outlineVariant.withAlphaComponent(0.6) }
    }
}

/// 运行时主题强调色：从持久化的主题色（`Prefs.themeColor`，默认纯黑）现算，
/// 供候选条选中高亮、开关等强调处使用。MD 令牌是构建期按默认种子烘死的静态值，
/// 无法在运行时改；这里按所选主题色实时算出「填充色 + 该填充上的墨色」。
/// 选色只管强调色，地色/墨色/危险色仍走 MD 固定角色。
enum ThemeAccent {
    /// 主题色 hex（#RRGGBB），默认纯黑；设置里可改。
    static var hex: String { Prefs.themeColor }
    /// 强调填充色 = 主题色本体（黑就是黑，不做提亮——选中候选条是深色面板上的暗条，可读）。
    static var fill: NSColor { NSColor(fangHex: hex) ?? NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1) }
    /// 强调色上的文字/图标色：按填充相对亮度取深墨或浅墨，保证可读。
    static var onFill: NSColor {
        guard let c = NSColor(fangHex: hex)?.usingColorSpace(.sRGB) else { return Md.Color.onSurface }
        func lin(_ v: CGFloat) -> CGFloat { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        let l = 0.2126 * lin(c.redComponent) + 0.7152 * lin(c.greenComponent) + 0.0722 * lin(c.blueComponent)
        // 亮填充配近黑墨；暗填充配浅墨（onSurface = #f2f2f3，纯黑底上可读）。
        return l > 0.5 ? NSColor(srgbRed: 0.1, green: 0.1, blue: 0.1, alpha: 1) : Md.Color.onSurface
    }
}

extension NSColor {
    /// 从 `#RRGGBB` / `RRGGBB` 构造 sRGB 颜色；格式不对返回 nil。
    convenience init?(fangHex: String) {
        var s = fangHex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(srgbRed: CGFloat((v >> 16) & 0xff) / 255.0,
                  green: CGFloat((v >> 8) & 0xff) / 255.0,
                  blue: CGFloat(v & 0xff) / 255.0, alpha: 1)
    }
}
