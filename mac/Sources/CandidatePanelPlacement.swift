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
}
