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

// --- 气泡窗落点与箭头方向（PolishPanel 用的那个） ---
// 守的约束：窗口不越出可见区；箭头方向与实际位置一致。
let visible = CGRect(x: 0, y: 0, width: 1440, height: 800)
let inset: CGFloat = 8
let gap: CGFloat = 16
let margin: CGFloat = 4
let card = CGSize(width: 300, height: 120)

// 1) 中部光标：气泡在光标上方，箭头朝下
let midCaret = CGRect(x: 600, y: 400, width: 2, height: 18)
let midPlace = CandidatePanelPlacement.bubbleWindowY(
    caret: midCaret, cardSize: card, visible: visible, inset: inset, gap: gap, margin: margin)
check(midPlace.arrowDown, "中部光标：箭头应朝下（气泡在上）")
check(midPlace.y + card.height + inset <= visible.maxY, "中部光标：窗口顶不应越出可见区")

// 2) 顶部光标：放不下，翻到光标下方，箭头朝上
let topCaret = CGRect(x: 600, y: 760, width: 2, height: 18)
let topPlace = CandidatePanelPlacement.bubbleWindowY(
    caret: topCaret, cardSize: card, visible: visible, inset: inset, gap: gap, margin: margin)
check(!topPlace.arrowDown, "顶部光标：箭头应朝上（气泡在下）")
check(topPlace.y + card.height + inset <= visible.maxY,
      "顶部光标：窗口顶不应越出可见区，实际 \(topPlace.y + card.height + inset) > \(visible.maxY)")

// 3) 底部光标：气泡在上，窗口底不应越出
let lowCaret = CGRect(x: 600, y: 5, width: 2, height: 18)
let lowPlace = CandidatePanelPlacement.bubbleWindowY(
    caret: lowCaret, cardSize: card, visible: visible, inset: inset, gap: gap, margin: margin)
check(lowPlace.y >= visible.minY, "底部光标：窗口底不应越出可见区")

// 4) 卡片比可见区还高：完整可见不可能，但窗口底必须留在可见区内，
//    不能整块被推到屏幕外。这是上下界颠倒时的兜底路径。
let tall = CGSize(width: 300, height: 900)
for caretY in [CGFloat(5), 400, 790] {
    let c = CGRect(x: 600, y: caretY, width: 2, height: 18)
    let pl = CandidatePanelPlacement.bubbleWindowY(
        caret: c, cardSize: tall, visible: visible, inset: inset, gap: gap, margin: margin)
    check(pl.y >= visible.minY, "超大卡片 caretY=\(caretY)：窗口底越界，整块跑出屏幕")
}

// 5) 箭头方向必须与最终位置一致。遍历一串光标高度，凡是气泡整体在光标上方
//    就必须朝下，整体在下方就必须朝上。夹取改不了这个关系（实测穷举 0..800
//    无翻转用例），但断言它，将来改夹取参数时能挡住回归。
for caretY in stride(from: CGFloat(0), through: 790, by: 10) {
    let c = CGRect(x: 600, y: caretY, width: 2, height: 18)
    let pl = CandidatePanelPlacement.bubbleWindowY(
        caret: c, cardSize: card, visible: visible, inset: inset, gap: gap, margin: margin)
    let bubbleBottom = pl.y + inset
    let bubbleTop = bubbleBottom + card.height
    if bubbleTop <= c.minY {
        check(!pl.arrowDown, "caretY=\(caretY)：气泡在光标下方，箭头必须朝上")
    } else if bubbleBottom >= c.maxY {
        check(pl.arrowDown, "caretY=\(caretY)：气泡在光标上方，箭头必须朝下")
    }
}

print("candidate placement: 追加 7 条气泡窗断言")
