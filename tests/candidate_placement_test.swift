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

// --- 动画：从上边缘展开的变换 ---
// 顶边（本地 y = +h/2）在任意 scale 下变换后必须不动：s·h/2 + ty == h/2
let panelH: CGFloat = 60
for s in [CGFloat(0), 0.3, 0.9, 1.0] {
    let t = CandidatePanelPlacement.topAnchoredTransform(scaleY: s, height: panelH)
    let topAfter = s * (panelH / 2) + t.m42
    check(abs(topAfter - panelH / 2) < 0.001, "s=\(s)：顶边应固定不动")
}
check(CandidatePanelPlacement.topAnchoredTransform(scaleY: 0, height: panelH).m22 == 0,
      "s=0：Y 缩放到 0（压到顶边一条线）")
check(CandidatePanelPlacement.topAnchoredTransform(scaleY: 1, height: panelH).m42 == 0,
      "s=1：位移归零（identity）")
print("top-anchored transform: 6/6 pass")
