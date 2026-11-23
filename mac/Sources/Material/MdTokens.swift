import Cocoa

/// ⚠️ 本文件由 tools/gen-swift-tokens.mjs 从 Google 官方 @material/web 的 scss 源自动生成。
/// 不要手改——改官方值请升级 npm 后重跑脚本。手改会在下次生成时被覆盖，也会破坏"单向来源"。
///
/// 这是 MD 官方基准令牌（AppKit 移植层 · 只读基准）。我的桌面定制放 AppKitTheme.swift。
/// 生成时间基准版本：@material/web tokens v0_192（见 fang-material-style node_modules）。
enum Md {

    // MARK: - 色彩角色（--md-sys-color-*，单一真源 tokens.json，含全部主题覆盖）
    enum Color {
        static let primary = hex(0xc6c6c6)   // = 主题色（primary 极暗时取浅色调保证可见）
        static let onPrimary = hex(0x1a1a1a)
        static let primaryContainer = hex(0x000000)   // = 主题色（primary 极暗时取浅色调保证可见）
        static let onPrimaryContainer = hex(0xf2f2f3)
        static let primaryFixed = hex(0xe2e2e2)
        static let primaryFixedDim = hex(0xc6c6c6)
        static let onPrimaryFixed = hex(0x1b1b1b)
        static let onPrimaryFixedVariant = hex(0x474747)
        static let secondary = hex(0xc6c6c6)
        static let onSecondary = hex(0x303030)
        static let secondaryContainer = hex(0x474747)
        static let onSecondaryContainer = hex(0xb5b5b5)
        static let tertiary = hex(0xc6c6c6)
        static let onTertiary = hex(0x303030)
        static let tertiaryContainer = hex(0x000000)
        static let onTertiaryContainer = hex(0x757575)
        static let error = hex(0xec1313)
        static let onError = hex(0xffffff)
        static let errorContainer = hex(0x93000a)
        static let onErrorContainer = hex(0xffdad6)
        static let background = hex(0x000000)
        static let onBackground = hex(0xf2f2f3)
        static let surface = hex(0x000000)
        static let onSurface = hex(0xf2f2f3)
        static let surfaceVariant = hex(0x4c4546)
        static let onSurfaceVariant = hex(0xb8b8bd)
        static let surfaceDim = hex(0x000000)
        static let surfaceBright = hex(0x2c2c2e)
        static let surfaceContainerLowest = hex(0x000000)
        static let surfaceContainerLow = hex(0x1c1c1e)
        static let surfaceContainer = hex(0x1c1c1e)
        static let surfaceContainerHigh = hex(0x2c2c2e)
        static let surfaceContainerHighest = hex(0x2c2c2e)
        static let outline = hex(0x8a8a8a)
        static let outlineVariant = hex(0x4a4a4a)
        static let inverseSurface = hex(0xe2e2e2)
        static let inverseOnSurface = hex(0x1c1c1e)
        static let inversePrimary = hex(0x5e5e5e)
        static let shadow = hex(0x000000)
        static let scrim = hex(0x000000)
        private static func hex(_ v: UInt32) -> NSColor {
            NSColor(srgbRed: CGFloat((v >> 16) & 0xff) / 255.0,
                    green: CGFloat((v >> 8) & 0xff) / 255.0,
                    blue: CGFloat(v & 0xff) / 255.0, alpha: 1)
        }
    }

    // MARK: - 形状（--md-sys-shape-corner-*，自动抽取）
    enum Shape {
        static let extraSmall: CGFloat = 4
        static let small: CGFloat = 8
        static let medium: CGFloat = 12
        static let large: CGFloat = 16
        static let extraLarge: CGFloat = 28
        static let full: CGFloat = 9999
    }

    // MARK: - 字阶（--md-sys-typescale-*，自动抽取；px 为 Web 值）
    struct TypeStyle {
        let px: CGFloat
        let linePx: CGFloat
        let weight: NSFont.Weight
    }
    enum Typescale {
        static let displayLarge = TypeStyle(px: 57, linePx: 64, weight: .regular)
        static let displayMedium = TypeStyle(px: 45, linePx: 52, weight: .regular)
        static let displaySmall = TypeStyle(px: 36, linePx: 44, weight: .regular)
        static let headlineLarge = TypeStyle(px: 32, linePx: 40, weight: .regular)
        static let headlineMedium = TypeStyle(px: 28, linePx: 36, weight: .regular)
        static let headlineSmall = TypeStyle(px: 24, linePx: 32, weight: .regular)
        static let titleLarge = TypeStyle(px: 22, linePx: 28, weight: .regular)
        static let titleMedium = TypeStyle(px: 16, linePx: 24, weight: .medium)
        static let titleSmall = TypeStyle(px: 14, linePx: 20, weight: .medium)
        static let bodyLarge = TypeStyle(px: 16, linePx: 24, weight: .regular)
        static let bodyMedium = TypeStyle(px: 14, linePx: 20, weight: .regular)
        static let bodySmall = TypeStyle(px: 12, linePx: 16, weight: .regular)
        static let labelLarge = TypeStyle(px: 14, linePx: 20, weight: .medium)
        static let labelMedium = TypeStyle(px: 12, linePx: 16, weight: .medium)
        static let labelSmall = TypeStyle(px: 11, linePx: 16, weight: .medium)
    }

    // MARK: - 间距（MD spacing scale，4 基准）
    enum Spacing {
        static let space2: CGFloat = 2
        static let space4: CGFloat = 4
        static let space8: CGFloat = 8
        static let space12: CGFloat = 12
        static let space16: CGFloat = 16
        static let space24: CGFloat = 24
    }

    // MARK: - 组件默认尺寸（@material/web 默认值，官方 0 密度档）
    enum Component {
        /// 按钮容器高：官方 --md-*-button-container-height = 40px
        static let buttonHeight: CGFloat = 40
        /// 文本字段：官方默认 56px（outlined 上下 padding 16 + 正文行高 24）
        static let fieldHeight: CGFloat = 56
        /// 列表项单行：官方 56px
        static let listItemHeight: CGFloat = 56
        /// 文本字段左右内边距：官方 16px
        static let fieldPaddingHorizontal: CGFloat = 16
        /// 按钮左右内边距：官方 24px
        static let buttonPaddingHorizontal: CGFloat = 24
        /// 图标尺寸：官方 24px
        static let iconSize: CGFloat = 24
        /// 描边宽：官方 1px，聚焦 3px
        static let outlineWidth: CGFloat = 1
        static let outlineWidthFocused: CGFloat = 3
        /// 开关轨道：官方 52×32，handle 16 / 选中 24
        static let switchTrackWidth: CGFloat = 52
        static let switchTrackHeight: CGFloat = 32
        static let switchHandle: CGFloat = 16
        static let switchHandleSelected: CGFloat = 24
        static let switchInset: CGFloat = 4

        // MARK: 按钮体系（官方 md-comp-*-button；spacing 见 tokens/_md-comp-*-button.scss）
        /// filled / tonal / outlined 按钮左右内边距：官方 leading/trailing-space = 24px
        static let buttonPaddingHorizontalFilled: CGFloat = 24
        /// text 按钮左右内边距：官方 leading/trailing-space = 12px
        static let buttonPaddingHorizontalText: CGFloat = 12
        /// 带前置图标时左侧内边距：官方 with-leading-icon-leading-space = 16px
        static let buttonWithIconPaddingHorizontal: CGFloat = 16
        /// 带前置图标时右侧内边距：官方 with-leading-icon-trailing-space = 24px
        static let buttonWithIconTrailingHorizontal: CGFloat = 24
        /// 按钮内图标尺寸：官方 with-icon-icon-size = 18px
        static let buttonIconSize: CGFloat = 18
        /// 图标按钮容器：官方 container-width/height = 40px
        static let iconButtonWidth: CGFloat = 40
        static let iconButtonHeight: CGFloat = 40
        /// 图标按钮内图标：官方 icon-size = 24px
        static let iconButtonIconSize: CGFloat = 24
        /// 按钮标签字阶：官方 label-large-size / line-height
        static let buttonLabelSize: CGFloat = 14
        static let buttonLabelLine: CGFloat = 20
    }

    // MARK: - 导航（官方 md-comp-navigation-drawer / -rail，自动抽取）
    enum Navigation {
        /// 抽屉宽：官方 container-width = 360px
        static let drawerWidth: CGFloat = 360
        /// 选中指示器高：官方 active-indicator-height = 56px
        static let activeIndicatorHeight: CGFloat = 56
        /// 选中指示器宽：官方 active-indicator-width = 336px
        static let activeIndicatorWidth: CGFloat = 336
        /// 导航图标：官方 icon-size = 24px
        static let iconSize: CGFloat = 24
        /// 导航栏（rail）宽：官方 container-width = 80px
        static let railWidth: CGFloat = 80
        /// 导航栏选中指示器：官方 56×32px
        static let railIndicatorWidth: CGFloat = 56
        static let railIndicatorHeight: CGFloat = 32
    }

    // MARK: - 分隔线（官方 md-comp-divider + md-comp-list 缩进）
    enum Divider {
        /// 线宽：官方 md-comp-divider.thickness = 1px
        static let thickness: CGFloat = 1
        /// 列表内分隔线左缩进：官方 divider-leading-space = 16px
        static let inset: CGFloat = 16
    }

    // MARK: - 密度档（MD density scale：height = 默认 + 4×档位）
    static let densityInterval: CGFloat = 4

    // MARK: - 状态层透明度（MD state layer，自动抽取）
    enum State {
        static let hover: CGFloat = 0.08
        static let focus: CGFloat = 0.12
        static let pressed: CGFloat = 0.12
    }

    // MARK: - 禁用态透明度（官方 md-comp-*-button 的 disabled-*-opacity）
    enum Disabled {
        /// 容器：on-surface @ 12%（官方 disabled-container-opacity）
        static let containerOpacity: CGFloat = 0.12
        /// 标签：on-surface @ 38%（官方 disabled-label-text-opacity）
        static let labelOpacity: CGFloat = 0.38
        /// 描边：on-surface @ 12%（官方 disabled-outline-opacity）
        static let outlineOpacity: CGFloat = 0.12
    }

    // MARK: - 阴影（官方 elevation 公式，双层 box-shadow：环境层 .3 / 键光层 .15）
    enum Elevation {
        struct Shadow {
            let y: CGFloat
            let blur: CGFloat
            let spread: CGFloat
            let alpha: CGFloat
        }
        enum level1 {
            static let ambient = Shadow(y: 1, blur: 2, spread: 0, alpha: 0.3)
            static let key = Shadow(y: 1, blur: 3, spread: 1, alpha: 0.15)
        }
        enum level2 {
            static let ambient = Shadow(y: 1, blur: 2, spread: 0, alpha: 0.3)
            static let key = Shadow(y: 2, blur: 6, spread: 2, alpha: 0.15)
        }
        enum level3 {
            static let ambient = Shadow(y: 1, blur: 3, spread: 0, alpha: 0.3)
            static let key = Shadow(y: 4, blur: 8, spread: 3, alpha: 0.15)
        }
    }
}
