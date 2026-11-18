// 候选窗定位回归测试：直接测生产函数 CandidatePanelPlacement.y。
// 跑法：swiftc -o /tmp/candidate_test tests/candidate_placement_test.swift mac/Sources/CandidatePanelPlacement.swift -framework AppKit && /tmp/candidate_test
import AppKit

func check(_ cond: Bool, _ msg: String) {
    if !cond { FileHandle.standardError.write("FAIL: \(msg)\n".data(using: .utf8)!); exit(1) }
}

let h: CGFloat = 60
// 中部光标：默认落在光标下方（y < caret.minY）
let mid = CGRect(x: 100, y: 400, width: 2, height: 18)
check(CandidatePanelPlacement.y(caret: mid, panelHeight: h, screenMinY: 0) < mid.minY,
      "中部光标：候选窗应在光标下方")
// 底部光标：下方空间不够，翻到上方（y > caret.maxY）
let low = CGRect(x: 100, y: 30, width: 2, height: 18)
check(CandidatePanelPlacement.y(caret: low, panelHeight: h, screenMinY: 0) > low.maxY,
      "底部光标：候选窗应翻到光标上方")
// 临界：恰好差 1px 也要翻
let edge = CGRect(x: 100, y: 63, width: 2, height: 18)
check(CandidatePanelPlacement.y(caret: edge, panelHeight: h, screenMinY: 0) > edge.maxY,
      "空间差1px：候选窗应翻到上方")

print("candidate placement: 3/3 pass")

// --- 动画：从上边缘展开的窗口 frame ---
// 顶边 y+height 在任意 scale 下必须恒定。
let target = CGRect(x: 100, y: 300, width: 300, height: 60)
for s in [CGFloat(0.01), 0.3, 0.9, 1.0] {
    let f = CandidatePanelPlacement.topAnchoredFrame(target: target, scale: s)
    check(abs(f.maxY - target.maxY) < 0.001, "s=\(s)：顶边应固定")
    check(abs(f.height - target.height * s) < 0.001, "s=\(s)：高度应为 h·s")
}
check(CandidatePanelPlacement.topAnchoredFrame(target: target, scale: 1).equalTo(target),
      "s=1：frame 等于目标")
print("top-anchored frame: 9/9 pass")
