import Cocoa

/// fang-style 的数值刻度与配色。
///
/// 出处：`~/standards/3-ui/fang-style-STYLE_SPEC.md`（本项目在 AGENTS.md 里引用它）。
/// 规矩只有一条：界面代码里不写裸数字——长度、尺寸、间距、圆角、字号一律读这里的值；
/// 刻度里没有的量，先在这里补一条带注释的令牌再使用。
///
/// 这是**深色固定色板**：地色纯黑是决定，不是跟随系统主题。窗口统一设 darkAqua，
/// 颜色全部读常量，不读系统语义色——语义色会让同一块界面在换主题时变色。
enum Fang {

    // MARK: - 间距（4 基准，按值命名）

    static let space2: CGFloat = 2
    static let space4: CGFloat = 4
    static let space8: CGFloat = 8
    static let space12: CGFloat = 12
    static let space16: CGFloat = 16
    static let space24: CGFloat = 24
    /// 标题行与标准页的侧边留白。同一个数保证分隔线端点与正文左缘对齐。
    static let frameGutter: CGFloat = 28

    // MARK: - 圆角

    static let radiusXS: CGFloat = 4
    static let radiusSM: CGFloat = 8
    static let radiusMD: CGFloat = 12
    static let radiusLG: CGFloat = 16
    static let radiusPanel: CGFloat = 28

    // MARK: - 字号 / 行高（尺寸和行高是一个决定，必须成对用）

    enum Text {
        static let sm: CGFloat = 12
        static let smLine: CGFloat = 18
        static let md: CGFloat = 13
        static let mdLine: CGFloat = 20
        static let lg: CGFloat = 16
        static let lgLine: CGFloat = 24
        static let xl: CGFloat = 20
        static let xlLine: CGFloat = 28
    }

    enum Weight {
        static let normal = NSFont.Weight.regular
        static let medium = NSFont.Weight.medium
        static let strong = NSFont.Weight.semibold
    }

    // MARK: - 图标档（行内小记号 → 小动作 → 控件 → 标题行）

    static let icon12: CGFloat = 12
    static let icon14: CGFloat = 14
    static let icon16: CGFloat = 16
    static let icon18: CGFloat = 18

    // MARK: - 高度梯子（按钮与行是两架梯子，不通用）

    static let btnHeightLG: CGFloat = 36
    static let btnHeightSM: CGFloat = 26
    static let rowHeight: CGFloat = 34
    static let rowHeightCompact: CGFloat = 26
    /// 分区之间的固定间距
    static let sectionGap: CGFloat = 24
    /// 设置窗默认宽度：够放下「标签 + 240 字段/开关 + 两侧 gutter」，比 compact 更紧凑
    static let settingsWindowWidth: CGFloat = 420
    /// 模型配置窗默认宽度：字段较宽（320），并排得下“新增/删除”
    static let modelConfigWindowWidth: CGFloat = 520
    // 开关几何（与 fang-style 的 --fang-switch-* 对齐）：轨道 36×20、内核 16、内缩 2
    static let switchWidth: CGFloat = 36
    static let switchHeight: CGFloat = 20
    static let switchKnob: CGFloat = 16
    static let switchInset: CGFloat = 2

    // MARK: - 宽度档（取角色不传像素）

    static let widthNarrow: CGFloat = 340
    static let widthCompact: CGFloat = 440
    static let widthMedium: CGFloat = 620
    /// 表单控件固定宽度：输入框默认 240，短值 120；配置页字段略宽（320）以容纳 URL
    static let fieldWidth: CGFloat = 240
    static let fieldWidthShort: CGFloat = 120
    static let fieldWidthWide: CGFloat = 320
    static let fieldWidthNarrow: CGFloat = 160
    /// 表单标签列宽：控件统一从 12+该值 处起笔，整列对齐
    static let labelColumnWidth: CGFloat = 64
    /// 表单最大内容宽度：宽窗口也不横铺。
    static let formMaxWidth: CGFloat = 620

    // MARK: - 配色：地色与表面

    /// 页面地色。纯黑是决定，不是沿用系统基色。
    static let bg = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)                 // #000
    static let layer1 = NSColor(srgbRed: 0.1098, green: 0.1098, blue: 0.1176, alpha: 1)  // #1c1c1e
    static let layer2 = NSColor(srgbRed: 0.1725, green: 0.1725, blue: 0.1804, alpha: 1)  // #2c2c2e
    /// layer1 向 bg 调 72%：卡片、侧栏、菜单、气泡
    static let surface = NSColor(srgbRed: 0.0784, green: 0.0784, blue: 0.0863, alpha: 1)  // #141416
    /// layer2 向 bg 调 72%：输入框、选中胶囊、弹窗体
    static let surfaceHigh = NSColor(srgbRed: 0.1255, green: 0.1255, blue: 0.1294, alpha: 1)  // #202021

    // MARK: - 配色：墨色三档

    static let inkPrimary = NSColor(srgbRed: 0.9490, green: 0.9490, blue: 0.9529, alpha: 1)   // #f2f2f3
    static let inkSecondary = NSColor(srgbRed: 0.7216, green: 0.7216, blue: 0.7412, alpha: 1) // #b8b8bd
    static let inkTertiary = NSColor(srgbRed: 0.5569, green: 0.5569, blue: 0.5765, alpha: 1)  // #8e8e93

    // MARK: - 墨色浓度四档（描边与分隔从这里取，不写 rgba）

    /// 几乎不在场的记号
    static let inkWhisper = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.03)
    /// 内部分隔线
    static let inkHair = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.08)
    /// 一切可见边框
    static let inkEdge = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.14)
    /// 仍要读得出的占位字形
    static let inkFaint = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.45)

    // MARK: - 强调与危险

    /// 朱红。焦点环、选中态、卡片描边、主按钮。库自己的颜色，不读系统强调色。
    static let accent = NSColor(srgbRed: 0.7647, green: 0.1529, blue: 0.1686, alpha: 1)      // #c3272b
    static let onAccent = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
    static let danger = NSColor(srgbRed: 0.9255, green: 0.0745, blue: 0.0745, alpha: 1)      // #ec1313
    /// 增量（diff 里新增的文字）。fang-style 原色板只有强调与危险两色，
    /// 润色的「改好了」需要第三种语义色。取偏暗的绿 #2ea043：系统绿 #30d158
    /// 在纯黑底上太扎眼，盖过正文本身。
    static let positive = NSColor(srgbRed: 0.1804, green: 0.6275, blue: 0.2627, alpha: 1)   // #2ea043

    // MARK: - 状态填充三档（墨色混进 surface）

    /// 指针在它上面
    static let hoverFill = NSColor(srgbRed: 0.9490, green: 0.9490, blue: 0.9529, alpha: 0.09)
    /// 按下
    static let activeFill = NSColor(srgbRed: 0.9490, green: 0.9490, blue: 0.9529, alpha: 0.14)
    /// 就开的是它
    static let selectedFill = NSColor(srgbRed: 0.9490, green: 0.9490, blue: 0.9529, alpha: 0.18)

    /// 焦点环：主墨色 45%。不读系统焦点色——有的主题把它设成透明。
    static let focusInk = NSColor(srgbRed: 0.9490, green: 0.9490, blue: 0.9529, alpha: 0.45)

    // MARK: - 分隔线

    /// 内部分隔线：1 点高、读 ink-hair 档。不用 NSBox.separator——它取系统色，
    /// 换主题会变，且不在色板里。
    static func hairline() -> NSView {
        let v = NSView()
        v.wantsLayer = true
        v.layer?.backgroundColor = inkHair.cgColor
        v.translatesAutoresizingMaskIntoConstraints = false
        // 高度由令牌自带，调用方不用再各自补 1pt，漏写会得到 0 高（不可见）
        v.heightAnchor.constraint(equalToConstant: 1).isActive = true
        return v
    }

    // MARK: - 字体（全应用只在这里造字体）

    static func font(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
        .systemFont(ofSize: size, weight: weight)
    }
}
