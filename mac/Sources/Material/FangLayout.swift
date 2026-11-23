import Cocoa

/// ⚠️ 本文件由 tools/gen-layout.mjs 从 tokens/fang/layout-tokens.json 自动生成，勿手改。
/// 布局令牌（桌面骨架/密度）——与 Web 侧 src/layout/layout.generated.js 同源。
/// 三类来源：scale 刻度 / derived 由 MD 真源按 density 派生 / custom MD 无对应角色。
enum Fang {
    enum Layout {
        /// 间距刻度 4px 基准的最细一步
        static let space2: CGFloat = 2
        /// 间距刻度
        static let space4: CGFloat = 4
        /// 间距刻度（控件内/行内默认步）
        static let space8: CGFloat = 8
        /// 间距刻度
        static let space12: CGFloat = 12
        /// 间距刻度（行水平内边距）
        static let space16: CGFloat = 16
        /// 间距刻度（窗口留白）
        static let space24: CGFloat = 24
        /// 图标刻度：行内小记号（下拉箭头）
        static let iconExtraSmall: CGFloat = 12
        /// 图标刻度：菜单选中勾
        static let iconSmall: CGFloat = 14
        /// 图标刻度：控件图标
        static let iconMd: CGFloat = 16
        /// 图标刻度：导航/标题行
        static let iconLarge: CGFloat = 18
        /// MD 无桌面侧栏；macOS 设置侧栏按文字宽度定 200
        static let sidebarWidth: CGFloat = 200
        /// 侧栏竖向内边距（=space-16）
        static let sidebarPaddingVertical: CGFloat = 16
        /// 侧栏横向内边距（=space-8）
        static let sidebarPaddingHorizontal: CGFloat = 8
        /// MD 导航指示器 56 按 density −4 降到 40
        static let navItemHeight: CGFloat = 40
        /// MD 无桌面页面留白；macOS 设置取 20
        static let detailGutter: CGFloat = 20
        /// MD spacing 无 20 档，取 16 与 24 之间观感值
        static let sectionGap: CGFloat = 20
        /// macOS 指针命中最小 44
        static let hitTarget: CGFloat = 44
        /// 窗口内容留白（=space-24）
        static let windowPadding: CGFloat = 24
        /// MD shape large=16，桌面窗口圆角
        static let windowCorner: CGFloat = 16
        /// MD 无状态条；一行小字加两侧内边距的高度
        static let statusBarHeight: CGFloat = 30
        /// 按最长预期输入（端点 URL）定，同一表单统一
        static let fieldWidth: CGFloat = 320
        /// 桌面紧凑菜单项高（比触发控件略高便于点选）
        static let menuItemHeight: CGFloat = 32
        /// 菜单容器内边距（=space-4）
        static let menuPadding: CGFloat = 4
        /// 设置页内容固定宽（窗口 − 两侧留白）
        static let settingsContentWidth: CGFloat = 400
        /// macOS 设置行高 32（MD 列表 56 为触屏尺度）
        static let settingsRowHeight: CGFloat = 32
        /// MD 按钮 40 按 density −1 降到 36（Web/Swift 统一，修掉此前 Web 40 / Swift 36 的漂移）
        static let buttonHeight: CGFloat = 36
        /// MD 字段 56 按 density −4 降到 40
        static let fieldHeight: CGFloat = 40
        /// MD 列表项 56 按 density −2 降到 48
        static let listItemHeight: CGFloat = 48
    }
}
