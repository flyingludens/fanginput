import AppKit

/// 候选窗的纵向落点决策（纯函数，便于测试）。
///
/// 期望：弹窗默认从光标**下方**出现（从上往下展开的观感），
/// 下方空间不够时才翻到光标上方。
///
/// macOS 坐标原点在左下：y 越小越靠下。`below = caret.minY - height - gap`
/// 就是"贴在光标底部下方"，`below >= screenMinY` 表示放得下。
enum CandidatePanelPlacement {
    static func y(caret: CGRect, panelHeight: CGFloat, screenMinY: CGFloat,
                  gap: CGFloat = 4) -> CGFloat {
        let below = caret.minY - panelHeight - gap
        return below >= screenMinY ? below : caret.maxY + gap
    }

    /// 从上边缘往下展开的窗口 frame：顶边 (y+h) 固定，高度压到 s·h，
    /// 于是 y' = y + h·(1-s)。动画作用在 NSWindow.frame 上（AppKit 管理），
    /// 不动 layer.transform——layer-backed view 的 transform 会被布局重置。
    static func topAnchoredFrame(target: CGRect, scale s: CGFloat) -> CGRect {
        let h = target.height * s
        return CGRect(x: target.minX, y: target.maxY - h, width: target.width, height: h)
    }

    /// 气泡窗的最终落点与箭头方向（纯函数，便于测试）。
    ///
    /// 窗口比卡片四周各大 `inset`，卡片在窗口内居中。夹取必须按**窗口**尺寸算，
    /// 按卡片尺寸算会让窗口顶越过可见区上沿。箭头方向要按夹取**之后**的位置定，
    /// 否则夹取把气泡从光标上方翻到下方时，箭头会指反。
    ///
    /// - Returns: 窗口原点的 y，以及箭头是否朝下（气泡在光标上方）。
    static func bubbleWindowY(caret: CGRect, cardSize: CGSize, visible: CGRect,
                              inset: CGFloat, gap: CGFloat, margin: CGFloat)
        -> (y: CGFloat, arrowDown: Bool) {
        var y = caret.maxY + gap
        if y + cardSize.height > visible.maxY {
            y = caret.minY - cardSize.height - gap
        }
        let lo = visible.minY + margin + inset
        let hi = visible.maxY - cardSize.height - margin - inset
        // 卡片比可见区还高时 hi < lo，夹取的上下界颠倒，min(max(...)) 会把窗口
        // 推到屏幕外。这时放弃「完整可见」，贴住可见区底边，让顶部的溢出由
        // 窗口系统裁掉——总比整块跑到屏幕外强。
        y = hi >= lo ? min(max(y, lo), hi) : lo
        return (y - inset, y >= caret.minY)
    }

}
