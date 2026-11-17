import Cocoa

/// ⚠️ 本文件由 tools/gen-m3-tokens.mjs 从 Google 官方 @material/web 的 scss 源自动生成。
/// 不要手改——改官方值请升级 npm 后重跑脚本。手改会在下次生成时被覆盖，也会破坏"单向来源"。
///
/// 这是 M3 官方基准令牌（AppKit 移植层 · 只读基准）。我的桌面定制放 FangStyle.swift。
/// 生成时间基准版本：@material/web tokens v0_192（见 fang-material-style node_modules）。
enum M3 {

    // MARK: - 色彩角色（--md-sys-color-*，官方算法从种子 #c3272b 生成）
    enum Color {
        static let primary = hex(0xffb3ad)
        static let onPrimary = hex(0x68000a)
        static let primaryContainer = hex(0xc3272b)   // = 用户朱红本体
        static let onPrimaryContainer = hex(0xffddda)
        static let secondaryContainer = hex(0x812c29)
        static let onSecondaryContainer = hex(0xff9e97)
        static let surface = hex(0x000000)
        static let onSurface = hex(0xf2f2f3)
        static let surfaceContainerLowest = hex(0x000000)
        static let surfaceContainerLow = hex(0x1c1c1e)
        static let surfaceContainer = hex(0x1c1c1e)
        static let surfaceContainerHigh = hex(0x2c2c2e)
        static let surfaceContainerHighest = hex(0x2c2c2e)
        static let onSurfaceVariant = hex(0xb8b8bd)
        static let outline = hex(0xaa8986)
        static let outlineVariant = hex(0x5b403e)
        static let error = hex(0xec1313)
        static let onError = hex(0xffffff)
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
        static let titleLarge = TypeStyle(px: 22, linePx: 28, weight: .regular)
        static let titleMedium = TypeStyle(px: 16, linePx: 24, weight: .regular)
        static let titleSmall = TypeStyle(px: 14, linePx: 20, weight: .regular)
        static let bodyLarge = TypeStyle(px: 16, linePx: 24, weight: .regular)
        static let bodyMedium = TypeStyle(px: 14, linePx: 20, weight: .regular)
        static let bodySmall = TypeStyle(px: 12, linePx: 16, weight: .regular)
        static let labelLarge = TypeStyle(px: 14, linePx: 20, weight: .regular)
        static let labelMedium = TypeStyle(px: 12, linePx: 16, weight: .regular)
        static let labelSmall = TypeStyle(px: 11, linePx: 16, weight: .regular)
    }

    // MARK: - 间距（M3 spacing scale，4 基准）
    enum Spacing {
        static let s2: CGFloat = 2
        static let s4: CGFloat = 4
        static let s8: CGFloat = 8
        static let s12: CGFloat = 12
        static let s16: CGFloat = 16
        static let s24: CGFloat = 24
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
        static let fieldPaddingH: CGFloat = 16
        /// 按钮左右内边距：官方 24px
        static let buttonPaddingH: CGFloat = 24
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
    }

    // MARK: - 密度档（M3 density scale：height = 默认 + 4×档位）
    static let densityInterval: CGFloat = 4

    // MARK: - 状态层透明度（M3 state layer，自动抽取）
    enum State {
        static let hover: CGFloat = 0.08
        static let focus: CGFloat = 0.12
        static let pressed: CGFloat = 0.12
    }
}
