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

    /// 从上边缘往下展开的变换：scaleY(s) 后把内容下移 (1-s)·h/2，
    /// 顶边始终固定在原位，底边从顶边往下长出来。
    /// 用 transform 组合实现，不动 CALayer 的 anchorPoint（layer-backed view 改锚点会与布局打架）。
    static func topAnchoredTransform(scaleY s: CGFloat, height h: CGFloat) -> CATransform3D {
        var t = CATransform3DIdentity
        t.m22 = s
        t.m42 = (1 - s) * h / 2
        return t
    }
}
