import Cocoa
import QuartzCore

/// 候选窗。一格多列的网格：一行 columns(=6) 个候选，1–6 选当前行的第几个；
/// 折叠时一行，展开时 4 行滚动视口。
///
/// 没用 IMKCandidates：它的三种面板都是固定 9 行/5 列网格，做不了「行间切换 + 高亮」。
///
/// 排布不用 NSStackView + Auto Layout：候选每按一个键就换一批，约束求解
/// （fittingSize + layoutSubtreeIfNeeded）要 3~8 ms，丢弃重建 24 个 NSButton 还要
/// 10~20 ms——一帧只有 16 ms，这条路径一度比引擎本身慢一个数量级。
/// 这里改成「按钮池复用 + 手摆 frame」：换词只改 attributedTitle 与 frame，
/// 面板尺寸由格宽累加直接算出，不再向布局引擎问尺寸。
/// 实测见 bench/panel：折叠 6 格 7.4 ms → 0.1 ms，展开 24 格 28 ms → 0.3 ms。
final class CandidatePanel: NSPanel {
    /// 展开后视口固定 4 行。内容多于 4 行时靠滚动，滚动由 [ ] 移到
    /// 视口末行后顺带触发（setHighlight 里的 scrollToVisible）。
    private var visibleRows: CGFloat { CGFloat(RimeConfig.rowsPerPage) }

    /// 一行候选里的一个格子。带三个「上次画的是什么」，一样的就不重画：
    /// 换标题要排一次字形，24 格里通常只有一小半真的变了。
    private final class RowButton: NSButton {
        var drawnWord = ""
        var drawnNumber = 0
        var drawnHighlight = false
    }

    /// 提示条：独立的小窗口，浮在候选框上方，不属于候选框内部
    private let hintPanel = NSPanel(contentRect: .zero,
                                    styleMask: [.borderless, .nonactivatingPanel],
                                    backing: .buffered, defer: false)
    private let hintLabel = NSTextField(labelWithString: "")
    private let backdrop = NSView()
    private let scrollView = NSScrollView()
    /// 手摆 frame 的内容容器（flipped：行从上往下长，y 直接累加）
    private let doc = FlippedView()
    private var buttons: [RowButton] = []
    private var dividers: [NSView] = []
    private let ellipsis = NSTextField(labelWithString: "…")
    /// 当前画出来的按钮，按显示顺序（高亮与滚动按下标走）
    private var rows: [RowButton] = []
    private var rowTexts: [String] = []
    private var items: [(index: Int, word: String)] = []
    private var visToken = 0
    private var isHiding = false
    /// 每行几个候选（网格列数）
    var columns = 6
    /// 展开状态：收起时只显示一行，按 [ ] 才展开成多行网格
    private(set) var expanded = false
    private(set) var highlighted = 0
    private var currentHint = ""
    private var didPrewarm = false
    private var prewarming = false
    private var lastHasMore = false
    /// 上次排布用的展开态：对齐方式随它变，变了才重设一遍
    private var layoutExpanded: Bool?
    /// 词宽缓存。同一个词在整个输入过程里会反复出现在候选里，字形只量一次。
    private var wordWidthCache: [String: CGFloat] = [:]
    /// 序号列宽（"6 " 的宽度），列数变了才重算
    private var numberWidthFor: (columns: Int, value: CGFloat) = (0, 0)
    /// 当前内容需要多大（手算，不用 fittingSize）
    private var fitSize = NSSize.zero
    private var ellipsisCachedSize = NSSize.zero
    private static let candidateFont = NSFont.systemFont(ofSize: AppKitTheme.candidateTextSize, weight: .regular)
    private static let smallFontRaw = AppKitTheme.fontRaw(Md.Typescale.bodySmall)
    var onPick: ((Int) -> Void)?

    init() {
        super.init(contentRect: .zero,
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered,
                   defer: false)
        level = .popUpMenu
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        isMovable = false

        backdrop.wantsLayer = true
        backdrop.layer?.backgroundColor = AppKitTheme.Semantic.surfaceHigh.cgColor
        backdrop.layer?.borderColor = Md.Color.outlineVariant.cgColor
        backdrop.layer?.borderWidth = 1
        backdrop.layer?.cornerRadius = Md.Shape.medium
        backdrop.layer?.cornerCurve = .circular
        backdrop.layer?.masksToBounds = true

        // 展开后内容可能超过一屏：用滚动视图兜住，视口固定 4 行高
        scrollView.drawsBackground = false
        // 纵向滚动条常显；横向不要（内容宽度是算好的，不会溢出）
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = false
        // overlay 滚动条浮在内容之上、不占内容宽度：用 legacy 常显条会吃掉 clip 宽度，
        // 让钉死宽度的网格末列被裁掉
        scrollView.scrollerStyle = .overlay
        scrollView.horizontalScrollElasticity = .none
        scrollView.verticalScrollElasticity = .automatic
        scrollView.documentView = doc
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        backdrop.addSubview(scrollView)
        let pad = AppKitTheme.Metrics.spacing8
        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: backdrop.leadingAnchor, constant: pad),
            scrollView.trailingAnchor.constraint(equalTo: backdrop.trailingAnchor, constant: -pad),
            scrollView.topAnchor.constraint(equalTo: backdrop.topAnchor, constant: pad),
            scrollView.bottomAnchor.constraint(equalTo: backdrop.bottomAnchor, constant: -pad),
        ])
        ellipsis.font = Self.candidateFont
        ellipsis.textColor = Md.Color.onSurfaceVariant
        doc.addSubview(ellipsis)
        contentView = backdrop

        hintPanel.level = .popUpMenu
        hintPanel.isOpaque = false
        hintPanel.backgroundColor = .clear
        hintPanel.hasShadow = false
        hintPanel.hidesOnDeactivate = false
        hintPanel.ignoresMouseEvents = true
        hintPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        hintLabel.font = Self.smallFontRaw
        hintLabel.textColor = Md.Color.onSurfaceVariant
        hintPanel.contentView = hintLabel
    }

    deinit {
        hintPanel.orderOut(nil)
    }

    func show(items: [(index: Int, word: String)], hint: String, near caret: NSRect,
              expanded: Bool, hasMore: Bool) {
        let previousFrame = frame
        let previousExpanded = expanded
        let words = items.map { $0.word }
        let sameWords = rowTexts == words
        let sameExpanded = self.expanded == expanded
        let sameHint = currentHint == hint
        self.items = items
        self.expanded = expanded
        self.currentHint = hint

        // 已完全可见且候选词没变：不重建、不重排，只按新光标挪位置
        if isVisible, !isHiding, alphaValue > 0.99,
           sameWords, sameExpanded, sameHint, hasMore == lastHasMore, !rowTexts.isEmpty {
            layout(near: caret)
            return
        }

        lastHasMore = hasMore
        rebuild(words: words, hasMore: hasMore)
        layout(near: caret)

        // 预热：只把窗口/图层/字体建出来，不显示、不动画
        if prewarming {
            alphaValue = 0
            orderFrontRegardless()
            return
        }

        // 弹出/展开动画恢复；只有 alpha≈1 才算“真可见”，否则一律播——
        // 预热和淡出后窗口可能 isVisible 为真但 alpha 还是 0，旧判断会误判成“已可见”而不播。
        visToken += 1
        let targetFrame = self.frame
        let fullyVisible = isVisible && !isHiding && alphaValue > 0.99
        let resizing = fullyVisible && previousExpanded != expanded
        if !Prefs.animationsEnabled {
            isHiding = false
            alphaValue = 1
            contentView?.layer?.removeAllAnimations()
            contentView?.layer?.transform = CATransform3DIdentity
            orderFrontRegardless()
        } else if resizing {
            isHiding = false
            setFrame(previousFrame, display: false)
            alphaValue = 1
            contentView?.layer?.removeAllAnimations()
            contentView?.layer?.transform = CATransform3DIdentity
            orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.22
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                animator().setFrame(targetFrame, display: true)
            }
        } else if fullyVisible {
            alphaValue = 1
            contentView?.layer?.removeAllAnimations()
            contentView?.layer?.transform = CATransform3DIdentity
            orderFrontRegardless()
        } else {
            isHiding = false
            alphaValue = 0
            contentView?.layer?.removeAllAnimations()
            contentView?.layer?.transform = CATransform3DIdentity
            let start = CandidatePanelPlacement.topAnchoredFrame(target: targetFrame, scale: 0.01)
            setFrame(start, display: false)
            orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.3
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 1.5, 0.4, 1.0)
                animator().setFrame(targetFrame, display: true)
                animator().alphaValue = 1
            }
        }
    }

    func setHighlight(_ index: Int) {
        guard !rows.isEmpty else { return }
        let next = min(max(index, 0), rows.count - 1)
        // 旧下标要按当前行数夹一遍：展开 24 行后收起成 6 行时它可能已经越界
        let previous = min(max(highlighted, 0), rows.count - 1)
        // 只动换掉的两格：24 格全量重排要 110 µs，逐键移动高亮吃不消
        if previous != next {
            paint(rows[previous], highlighted: false)
        }
        highlighted = next
        paint(rows[next], highlighted: true)
        // 高亮走出视口时把视口滚过去，否则按 [ ] 到第 5 行就看不见选中项了
        if expanded, highlighted < rows.count {
            rows[highlighted].scrollToVisible(rows[highlighted].bounds)
        }
    }

    var count: Int { rows.count }
    var highlightedGlobalIndex: Int? {
        guard highlighted < items.count else { return nil }
        return items[highlighted].index
    }

    /// 首次激活输入法时调用：把窗口、图层、字体、布局一次性建好，避免第一个键才付这笔开销
    func prewarm() {
        guard !didPrewarm else { return }
        didPrewarm = true
        prewarming = true
        show(items: [(0, "预")], hint: "", near: NSRect(x: -20000, y: -20000, width: 1, height: 1),
             expanded: false, hasMore: false)
        prewarming = false
        orderOut(nil)
    }

    func hidePanel() {
        hintPanel.orderOut(nil)
        if !Prefs.animationsEnabled { orderOut(nil); alphaValue = 1; isHiding = false; return }
        guard isVisible, !isHiding else { if !isVisible { orderOut(nil) }; return }
        isHiding = true
        visToken += 1
        let token = visToken
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.14
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.3, 0.0, 0.8, 0.15)
            animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            guard let self, self.visToken == token else { return }
            self.orderOut(nil)
            self.alphaValue = 1
            self.isHiding = false
        })
    }

    // MARK: - 排布（手算几何，不经过布局引擎）

    /// 换一批候选：复用按钮池，只改真正变了的东西（标题/宽度/frame）。
    private func rebuild(words: [String], hasMore: Bool) {
        let gap = AppKitTheme.Metrics.spacing4
        let rowH = AppKitTheme.Metrics.candidateRowHeight
        let outline = AppKitTheme.Metrics.outlineWidth
        let limit = expanded ? words.count : min(columns, words.count)
        let lines = (limit + columns - 1) / columns
        highlighted = min(highlighted, max(0, limit - 1))

        ensureButtons(limit)
        ensureDividers(max(0, lines - 1))

        // 宽度规则按状态分：
        // - 收起态（一行）：每格只占自己那个词的宽，短项就窄，不被同屏最长的词撑宽。
        // - 展开态（多行网格）：列要能上下对齐，全表统一取最宽词的格宽，短词补到同宽，
        //   否则第二列起就参差不齐、扫读时竖线是断的。
        let numberW = numberWidth()
        let extra = numberW + AppKitTheme.Metrics.spacing8 * 2
        var widths = [CGFloat](repeating: 0, count: limit)
        var widest: CGFloat = 0
        for i in 0 ..< limit {
            widths[i] = wordWidth(words[i]) + extra
            widest = max(widest, widths[i])
        }
        if expanded { for i in 0 ..< limit { widths[i] = widest } }

        let align: NSTextAlignment = expanded ? .left : .center
        if layoutExpanded != expanded {
            for button in buttons { button.alignment = align }
            layoutExpanded = expanded
        }

        var rowIndex = 0
        var y: CGFloat = 0
        var maxWidth: CGFloat = 0
        for line in 0 ..< lines {
            var x: CGFloat = 0
            let cells = min(columns, limit - line * columns)
            for column in 0 ..< cells {
                let button = buttons[rowIndex]
                button.tag = rowIndex
                setTitle(button, number: column + 1, word: words[rowIndex],
                         highlighted: rowIndex == highlighted)
                button.frame = NSRect(x: x, y: y, width: widths[rowIndex], height: rowH)
                x += widths[rowIndex] + gap
                rowIndex += 1
            }
            var lineWidth = x - gap
            // 省略号放在最后一行的末尾（最右），表示还有更多
            if !expanded, hasMore, line == lines - 1 {
                let size = ellipsisSize()
                ellipsis.isHidden = false
                ellipsis.frame = NSRect(x: x, y: y + (rowH - size.height) / 2,
                                        width: size.width, height: size.height)
                lineWidth += gap + size.width
            } else if line == lines - 1 {
                ellipsis.isHidden = true
            }
            maxWidth = max(maxWidth, lineWidth)
            y += rowH
            if line < lines - 1 {
                let divider = dividers[line]
                divider.isHidden = false
                divider.frame = NSRect(x: 0, y: y + gap, width: lineWidth, height: outline)
                y += gap + outline + gap
            }
        }
        // 池里没用到的格子/分隔线收起来（隐藏的 arranged/子视图不占位，也不重画）
        for i in rowIndex ..< buttons.count { buttons[i].isHidden = true }
        for i in max(0, lines - 1) ..< dividers.count { dividers[i].isHidden = true }
        rows = Array(buttons[0 ..< rowIndex])
        rowTexts = words
        doc.frame = NSRect(x: 0, y: 0, width: maxWidth, height: y)
        fitSize = doc.frame.size
    }

    private func ensureButtons(_ count: Int) {
        while buttons.count < count {
            let button = RowButton(title: "", target: self, action: #selector(pick(_:)))
            button.isBordered = false
            button.bezelStyle = .inline
            button.wantsLayer = true
            button.layer?.cornerRadius = Md.Shape.extraSmall
            button.font = Self.candidateFont
            button.lineBreakMode = .byClipping
            button.autoresizingMask = []
            doc.addSubview(button)
            buttons.append(button)
        }
        for i in 0 ..< count { buttons[i].isHidden = false }
    }

    private func ensureDividers(_ count: Int) {
        while dividers.count < count {
            let view = NSView()
            view.wantsLayer = true
            view.layer?.backgroundColor = Md.Color.outlineVariant.withAlphaComponent(0.5).cgColor
            view.autoresizingMask = []
            doc.addSubview(view)
            dividers.append(view)
        }
        for i in 0 ..< count { dividers[i].isHidden = false }
    }

    /// 省略号的固有尺寸只跟字体有关，量一次就够（每次 sizeToFit 要排一遍字形）
    private func ellipsisSize() -> NSSize {
        if ellipsisCachedSize.width > 0 { return ellipsisCachedSize }
        // 按字形量，不用 sizeToFit：NSTextField 的 sizeToFit 会把 18pt 的「…」
        // 报成 18 宽（含内边距），旧栈布局实际占的是字形宽 13.9——差 4px 就是整框宽了 4px
        ellipsisCachedSize = ("…" as NSString).size(withAttributes: [.font: Self.candidateFont])
        return ellipsisCachedSize
    }

    /// 序号列宽只跟列数有关，量一次就够
    private func numberWidth() -> CGFloat {
        if numberWidthFor.columns == columns { return numberWidthFor.value }
        let width = ("\(columns) " as NSString).size(withAttributes: [.font: Self.smallFontRaw]).width
        numberWidthFor = (columns, width)
        return width
    }

    /// 词宽量一次缓存住：同一个词在候选里会反复出现，字形排列是这条路径上最贵的单项
    private func wordWidth(_ word: String) -> CGFloat {
        if let cached = wordWidthCache[word] { return cached }
        let width = (word as NSString).size(withAttributes: [.font: Self.candidateFont]).width
        if wordWidthCache.count > 512 { wordWidthCache.removeAll(keepingCapacity: true) }
        wordWidthCache[word] = width
        return width
    }

    private func setTitle(_ button: RowButton, number: Int, word: String, highlighted: Bool) {
        guard button.drawnWord != word
            || button.drawnNumber != number
            || button.drawnHighlight != highlighted else { return }
        let highlightChanged = button.drawnHighlight != highlighted
        button.drawnWord = word
        button.drawnNumber = number
        button.drawnHighlight = highlighted
        button.attributedTitle = Self.rowTitle(number: number, word: word, highlighted: highlighted)
        if highlightChanged {
            button.layer?.backgroundColor = highlighted ? AppKitTheme.Semantic.accent.cgColor
                                                        : NSColor.clear.cgColor
        }
    }

    /// 只改高亮：底色 + 标题的颜色，不碰几何
    private func paint(_ button: RowButton, highlighted: Bool) {
        setTitle(button, number: button.drawnNumber, word: button.drawnWord, highlighted: highlighted)
    }

    private func layout(near caret: NSRect) {
        let rowH = AppKitTheme.Metrics.candidateRowHeight + AppKitTheme.Metrics.spacing4   // 行高 + 行距
        let maxHeight = rowH * visibleRows + 12
        let height = expanded ? min(fitSize.height, maxHeight) : fitSize.height
        let inset = AppKitTheme.Metrics.spacing16         // 左右/上下各 8
        let padded = NSSize(width: fitSize.width + inset, height: height + inset)
        // 有滚动条只在内容真的超出视口时给：卡在 4 行以内就别摆个滚不动的条
        let scrolls = expanded && fitSize.height > maxHeight
        if scrollView.hasVerticalScroller != scrolls {
            scrollView.hasVerticalScroller = scrolls
        }
        // 尺寸没变就不动窗口：resize 一次要 40~90 µs。
        // 强制重排整棵子树要 430~540 µs（滚动视图 + 约束求解），只在
        // 「高度变了（展开/收起）」或「首显」时做——纯宽度变化时视口高度没动，
        // 滚动定位不受影响，交给下一次显示周期自己排。
        let heightChanged = frame.size.height != padded.height
        if frame.size != padded {
            setContentSize(padded)
            if heightChanged || !isVisible {
                backdrop.layoutSubtreeIfNeeded()
            }
        }

        guard let screen = NSScreen.screens.first(where: {
            $0.frame.contains(NSPoint(x: caret.midX, y: caret.midY))
        }) ?? NSScreen.main else {
            // 尺寸已经改过：至少把提示条收掉，别留下孤儿浮窗
            hintPanel.orderOut(nil)
            return
        }

        var x = caret.minX
        // 默认落在光标下方（从上往下展开）；下方空间不够才翻到上方。
        let y = CandidatePanelPlacement.y(caret: caret, panelHeight: padded.height,
                                          screenMinY: screen.visibleFrame.minY)
        let placedBelow = y < caret.minY
        let maxX = screen.visibleFrame.maxX - padded.width
        if x > maxX { x = maxX }
        if x < screen.visibleFrame.minX { x = screen.visibleFrame.minX }
        if frame.origin != NSPoint(x: x, y: y) {
            setFrameOrigin(NSPoint(x: x, y: y))
        }

        // 提示条贴在候选框上边缘外侧
        if currentHint.isEmpty {
            hintPanel.orderOut(nil)
        } else {
            if hintLabel.stringValue != currentHint {
                hintLabel.stringValue = currentHint
                hintLabel.sizeToFit()
                hintPanel.setContentSize(hintLabel.fittingSize)
            }
            let size = hintPanel.frame.size
            // 贴右侧、远离光标的那一侧：候选窗在光标下方时贴底边，翻到上方时贴顶边——
            // 贴靠近光标的一侧会压住正在输入的位置。
            let hintX = x + padded.width - size.width
            let hintY = placedBelow ? (y - size.height - 3) : (y + padded.height + 3)
            let origin = NSPoint(x: hintX, y: hintY)
            if hintPanel.frame.origin != origin { hintPanel.setFrameOrigin(origin) }
            // orderFront 每次都是一次窗口服务器往返；已经在前台就别再举手
            if !hintPanel.isVisible { hintPanel.orderFrontRegardless() }
        }
    }

    /// 序号用小号灰字，候选正文用大号字；高亮时两者都转白
    private static func rowTitle(number: Int, word: String, highlighted: Bool) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let numberColor = highlighted ? AppKitTheme.Semantic.onAccent : Md.Color.onSurfaceVariant
        let wordColor = highlighted ? AppKitTheme.Semantic.onAccent : Md.Color.onSurface
        result.append(NSAttributedString(string: "\(number)  ", attributes: [
            .font: AppKitTheme.fontRaw(Md.Typescale.bodySmall),
            .foregroundColor: numberColor,
        ]))
        result.append(NSAttributedString(string: word, attributes: [
            .font: NSFont.systemFont(ofSize: AppKitTheme.candidateTextSize, weight: .regular),
            .foregroundColor: wordColor,
        ]))
        return result
    }

    @objc private func pick(_ sender: NSButton) {
        guard sender.tag < items.count else { return }
        onPick?(items[sender.tag].index)
    }
}

/// 内容容器用 flipped 坐标：行从上往下长，y 直接累加，不用反着算
private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
