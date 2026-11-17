import Cocoa
import SwiftUI

/// 候选窗（SwiftUI 版）。NSPanel 壳负责层级/非激活/定位，内部 NSHostingView(CandidateView)。
/// 一格多列网格：一行 columns(=6) 个候选，1–6 选当前行；折叠一行，展开 4 行滚动。
final class CandidatePanel: NSPanel {
    private var visibleRows: CGFloat { CGFloat(RimeConfig.rowsPerPage) }
    private let model = CandidateModel()
    private var hosting: NSHostingView<CandidateView>!
    private let hintPanel = NSPanel(contentRect: .zero,
                                    styleMask: [.borderless, .nonactivatingPanel],
                                    backing: .buffered, defer: false)
    private var hintHosting: NSHostingView<AnyView>!

    var columns = 6
    private(set) var expanded = false
    private(set) var highlighted = 0
    private var currentHint = ""
    private var renderedCount = 0
    private var items: [(index: Int, word: String)] = []
    var onPick: ((Int) -> Void)?

    init() {
        super.init(contentRect: .zero,
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        level = .popUpMenu
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        isMovable = false

        hosting = NSHostingView(rootView: CandidateView(model: model))
        hosting.translatesAutoresizingMaskIntoConstraints = false
        contentView = hosting

        hintPanel.level = .popUpMenu
        hintPanel.isOpaque = false
        hintPanel.backgroundColor = .clear
        hintPanel.hasShadow = false
        hintPanel.hidesOnDeactivate = false
        hintPanel.ignoresMouseEvents = true
        hintPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
    }

    deinit { hintPanel.orderOut(nil) }

    func show(items: [(index: Int, word: String)], hint: String, near caret: NSRect,
              expanded: Bool, hasMore: Bool) {
        self.items = items
        self.expanded = expanded
        self.currentHint = hint

        let visibleCount = expanded ? items.count : min(columns, items.count)
        renderedCount = visibleCount
        let font = NSFont.systemFont(ofSize: FangStyle.candidateTextSize, weight: .regular)
        let smallFont = NSFont.systemFont(ofSize: 11, weight: .regular)
        let numberWidth = ("\(columns) " as NSString).size(withAttributes: [.font: smallFont]).width
        let pad: CGFloat = FangStyle.Metric.candidatePadding
        func wordWidth(_ w: String) -> CGFloat { (w as NSString).size(withAttributes: [.font: font]).width }
        func ownWidth(_ w: String) -> CGFloat { wordWidth(w) + numberWidth + pad * 2 }

        var widest: CGFloat = 0
        if expanded { for n in 0..<visibleCount { widest = max(widest, wordWidth(items[n].word)) } }
        let aligned = widest + numberWidth + pad * 2

        var cellWidths: [CGFloat] = []
        for n in 0..<visibleCount { cellWidths.append(expanded ? aligned : ownWidth(items[n].word)) }

        var rowSpans: [[Int]] = []
        var s = 0
        while s < visibleCount {
            let e = min(s + columns, visibleCount)
            rowSpans.append(Array(s..<e))
            s = e
        }
        let gap: CGFloat = 4
        let rowHeight = FangStyle.Metric.candidateRowHeight
        var maxRowWidth: CGFloat = 0
        for row in rowSpans {
            let w = row.reduce(CGFloat(0)) { $0 + cellWidths[$1] } + CGFloat(max(0, row.count - 1)) * gap
            maxRowWidth = max(maxRowWidth, w)
        }
        let contentWidth = maxRowWidth + pad * 2
        let rowCount = CGFloat(max(1, rowSpans.count))
        var contentHeight = rowCount * rowHeight + (rowCount - 1) * gap + pad * 2
        if expanded {
            let cap = visibleRows * rowHeight + (visibleRows - 1) * gap + pad * 2
            contentHeight = min(contentHeight, cap)
        }

        // 塞进 model（SwiftUI 重绘）
        model.items = items
        model.columns = columns
        model.expanded = expanded
        model.hasMore = hasMore
        model.cellWidths = cellWidths
        model.numberWidth = numberWidth
        model.rowSpans = rowSpans
        model.highlighted = 0
        highlighted = 0

        setContentSize(NSSize(width: contentWidth, height: contentHeight))
        place(above: caret, size: NSSize(width: contentWidth, height: contentHeight))
        orderFrontRegardless()
    }

    func setHighlight(_ index: Int) {
        guard renderedCount > 0 else { return }
        highlighted = min(max(index, 0), renderedCount - 1)
        model.highlighted = highlighted
    }

    var count: Int { renderedCount }
    var highlightedGlobalIndex: Int? {
        guard highlighted < items.count else { return nil }
        return items[highlighted].index
    }

    func hidePanel() {
        orderOut(nil)
        hintPanel.orderOut(nil)
    }

    private func place(above caret: NSRect, size: NSSize) {
        guard let screen = NSScreen.screens.first(where: {
            $0.frame.contains(NSPoint(x: caret.midX, y: caret.midY))
        }) ?? NSScreen.main else {
            hintPanel.orderOut(nil)
            return
        }
        var x = caret.minX
        var y = caret.minY - size.height - 4
        if y < screen.visibleFrame.minY { y = caret.maxY + 4 }
        let maxX = screen.visibleFrame.maxX - size.width
        if x > maxX { x = maxX }
        if x < screen.visibleFrame.minX { x = screen.visibleFrame.minX }
        setFrameOrigin(NSPoint(x: x, y: y))

        // 提示条（SwiftUI 小字）贴在候选框上边缘外侧、靠右
        if currentHint.isEmpty {
            hintPanel.orderOut(nil)
        } else {
            let hv = AnyView(
                Text(currentHint)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.onSurfaceVariant)
                    .padding(.horizontal, 2)
            )
            if hintHosting == nil { hintHosting = NSHostingView(rootView: hv); hintPanel.contentView = hintHosting }
            else { hintHosting.rootView = hv }
            let hs = hintHosting.fittingSize
            hintPanel.setContentSize(hs)
            let hintX = x + size.width - hs.width
            hintPanel.setFrameOrigin(NSPoint(x: hintX, y: y + size.height + 3))
            hintPanel.orderFrontRegardless()
        }
    }
}
