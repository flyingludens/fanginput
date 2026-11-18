import Cocoa
import QuartzCore

/// 候选窗。一格多列的网格：一行 columns(=6) 个候选，1–6 选当前行的第几个；
/// 折叠时一行，展开时 4 行滚动视口。
///
/// 没用 IMKCandidates：它的三种面板都是固定 9 行/5 列网格，做不了「行间切换 + 高亮」。
final class CandidatePanel: NSPanel {
    /// 展开后视口固定 4 行。内容多于 4 行时靠滚动，滚动由 [ ] 移到
    /// 视口末行后顺带触发（setHighlight 里的 scrollToVisible）。
    private var visibleRows: CGFloat { CGFloat(RimeConfig.rowsPerPage) }
    /// 提示条：独立的小窗口，浮在候选框上方，不属于候选框内部
    private let hintPanel = NSPanel(contentRect: .zero,
                                    styleMask: [.borderless, .nonactivatingPanel],
                                    backing: .buffered, defer: false)
    private let hintLabel = NSTextField(labelWithString: "")
    private let backdrop = NSView()
    private let scrollView = NSScrollView()
    private let stack = NSStackView()
    private var rows: [NSButton] = []
    private var visToken = 0
    private var isHiding = false
    /// 每行几个候选（网格列数）
    var columns = 6
    /// 展开状态：收起时只显示一行，按 [ ] 才展开成多行网格
    private(set) var expanded = false
    private(set) var highlighted = 0
    private var currentHint = ""
    /// 每行候选的正文，重建高亮时要用
    private var rowTexts: [String] = []
    private var items: [(index: Int, word: String)] = []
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
        backdrop.layer?.backgroundColor = FangStyle.Semantic.surfaceHigh.cgColor
        backdrop.layer?.borderColor = M3.Color.outlineVariant.cgColor
        backdrop.layer?.borderWidth = 1
        backdrop.layer?.cornerRadius = M3.Shape.medium
        backdrop.layer?.cornerCurve = .circular
        backdrop.layer?.masksToBounds = true

        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = FangStyle.Metric.spacing4
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)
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
        scrollView.documentView = stack
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        backdrop.addSubview(scrollView)
        let pad = FangStyle.Metric.spacing8
        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: backdrop.leadingAnchor, constant: pad),
            scrollView.trailingAnchor.constraint(equalTo: backdrop.trailingAnchor, constant: -pad),
            scrollView.topAnchor.constraint(equalTo: backdrop.topAnchor, constant: pad),
            scrollView.bottomAnchor.constraint(equalTo: backdrop.bottomAnchor, constant: -pad),
        ])
        stack.translatesAutoresizingMaskIntoConstraints = false
        let clip = scrollView.contentView
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
            stack.topAnchor.constraint(equalTo: clip.topAnchor),
            // greaterThanOrEqual：内容宽度已算死，滚动条占宽也不能反过来把 stack 挤压
            stack.widthAnchor.constraint(greaterThanOrEqualTo: clip.widthAnchor),
        ])
        contentView = backdrop

        hintPanel.level = .popUpMenu
        hintPanel.isOpaque = false
        hintPanel.backgroundColor = .clear
        hintPanel.hasShadow = false
        hintPanel.hidesOnDeactivate = false
        hintPanel.ignoresMouseEvents = true
        hintPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        hintLabel.font = FangStyle.fontRaw(M3.Typescale.bodySmall)
        hintLabel.textColor = M3.Color.onSurfaceVariant
        hintPanel.contentView = hintLabel
    }

    deinit {
        hintPanel.orderOut(nil)
    }

    func show(items: [(index: Int, word: String)], hint: String, near caret: NSRect,
              expanded: Bool, hasMore: Bool) {
        self.items = items
        self.expanded = expanded
        self.currentHint = hint

        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        rows.removeAll()
        rowTexts.removeAll()

        // 收起画一行；展开画全部候选，超出视口靠滚动
        let limit = expanded ? items.count : min(columns, items.count)
        let font = NSFont.systemFont(ofSize: FangStyle.candidateTextSize, weight: .regular)

        // 宽度规则按状态分：
        // - 收起态（一行）：每格只占自己那个词的宽（词宽 + 序号宽 + 内边距），短项就窄，
        //   不被同屏最长的词撑宽。
        // - 展开态（多行网格）：列要能上下对齐，全表统一取最宽词的格宽，短词补到同宽，
        //   否则每个短词各占各的宽，第二列起就参差不齐、扫读时竖线是断的。
        let smallFont = FangStyle.fontRaw(M3.Typescale.bodySmall)
        let numberWidth = ("\(columns) " as NSString).size(withAttributes: [.font: smallFont]).width
        func ownWidth(for word: String) -> CGFloat {
            let wordWidth = (word as NSString).size(withAttributes: [.font: font]).width
            return wordWidth + numberWidth + FangStyle.Metric.spacing8 * 2
        }
        var widestWord: CGFloat = 0
        if expanded {
            for n in 0 ..< limit {
                widestWord = max(widestWord,
                                 (items[n].word as NSString).size(withAttributes: [.font: font]).width)
            }
        }
        let alignedCellWidth = widestWord + numberWidth + FangStyle.Metric.spacing8 * 2
        func cellWidth(for word: String) -> CGFloat {
            expanded ? alignedCellWidth : ownWidth(for: word)
        }
        var start = 0
        while start < limit {
            let end = min(start + columns, limit)
            let line = NSStackView()
            line.orientation = .horizontal
            line.spacing = FangStyle.Metric.spacing4
            var contentWidth: CGFloat = 0
            for n in start ..< end {
                let item = items[n]
                let row = NSButton(title: "", target: self, action: #selector(pick(_:)))
                row.tag = n
                row.isBordered = false
                row.bezelStyle = .inline
                row.alignment = expanded ? .left : .center
                row.font = font
                row.wantsLayer = true
                row.layer?.cornerRadius = M3.Shape.extraSmall
                row.translatesAutoresizingMaskIntoConstraints = false
                let w = cellWidth(for: item.word)
                contentWidth += w + (n > start ? FangStyle.Metric.spacing4 : 0)
                row.widthAnchor.constraint(equalToConstant: w).isActive = true
                row.lineBreakMode = .byClipping
                // 高度给够，高亮块的上下留白才一致
                row.heightAnchor.constraint(equalToConstant: FangStyle.Metric.candidateRowHeight).isActive = true
                row.attributedTitle = Self.rowTitle(number: n % columns + 1, word: item.word,
                                                    highlighted: false)
                line.addArrangedSubview(row)
                rows.append(row)
                rowTexts.append(item.word)
            }
            stack.addArrangedSubview(line)
            start = end
            if start < limit {
                let divider = M3UI.hairline()
                divider.translatesAutoresizingMaskIntoConstraints = false
                divider.widthAnchor.constraint(equalToConstant: contentWidth).isActive = true
                stack.addArrangedSubview(divider)
            }
        }

        // 省略号放在最后一行的末尾（最右），表示还有更多
        if hasMore, !expanded, let lastLine = stack.arrangedSubviews.last as? NSStackView {
            let ellipsis = NSTextField(labelWithString: "…")
            ellipsis.font = NSFont.systemFont(ofSize: FangStyle.candidateTextSize, weight: .regular)
            ellipsis.textColor = M3.Color.onSurfaceVariant
            ellipsis.translatesAutoresizingMaskIntoConstraints = false
            lastLine.addArrangedSubview(ellipsis)
        }

        setHighlight(0)
        layout(near: caret)
        // 内容超出视口才给滚动条；卡在 4 行以内就别摆个滚不动的条。
        // 必须在 setContentSize 之后强制跑一遍 layout，否则 contentSize 还是旧值（首显为 0）。
        backdrop.layoutSubtreeIfNeeded()
        scrollView.hasVerticalScroller = expanded && stack.fittingSize.height > scrollView.contentSize.height

        // 弹出用弹簧动效；逐键更新内容(已可见)不再重播、也不动 alpha，避免掐断淡入
        visToken += 1
        if (isVisible && !isHiding) || !Prefs.animationsEnabled {
            if !Prefs.animationsEnabled { isHiding = false }
            alphaValue = 1
            contentView?.layer?.removeAllAnimations()
            contentView?.layer?.transform = CATransform3DIdentity
            orderFrontRegardless()
        } else {
            isHiding = false
            alphaValue = 0
            let h = contentView?.frame.height ?? stack.fittingSize.height
            let from = CandidatePanelPlacement.topAnchoredTransform(scaleY: 0.01, height: h)
            let to = CandidatePanelPlacement.topAnchoredTransform(scaleY: 1, height: h)
            contentView?.layer?.removeAllAnimations()
            contentView?.layer?.transform = from
            orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.2
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.05, 0.7, 0.1, 1.0)
                animator().alphaValue = 1
            }
            // 整体 transform 弹簧：从顶边展开（scaleY 0.01→1 + 位移补偿），不是中心缩放。
            // 用两条独立弹簧分别驱动 scale.y 与 translation.y——
            // 单用 "transform" 整体动画时 CoreAnimation 会做矩阵分解，m42 的补偿被吸收、
            // 退化成中心缩放（看起来像从矩形中间向上下两边展开）。标量的两条 keyPath 不分解。
            let spring = CASpringAnimation(keyPath: "transform.scale.y")
            spring.fromValue = 0.01; spring.toValue = 1.0
            spring.mass = 1.0; spring.stiffness = 260; spring.damping = 12
            spring.duration = spring.settlingDuration
            contentView?.layer?.add(spring, forKey: "m3-in-scale")

            let shift = CASpringAnimation(keyPath: "transform.translation.y")
            shift.fromValue = from.m42; shift.toValue = 0.0
            shift.mass = 1.0; shift.stiffness = 260; shift.damping = 12
            shift.duration = shift.settlingDuration
            contentView?.layer?.add(shift, forKey: "m3-in-shift")
            contentView?.layer?.transform = to
        }
    }

    func setHighlight(_ index: Int) {
        guard !rows.isEmpty else { return }
        highlighted = min(max(index, 0), rows.count - 1)
        for (i, row) in rows.enumerated() {
            let isOn = i == highlighted
            row.layer?.backgroundColor = isOn ? FangStyle.Semantic.accent.cgColor : NSColor.clear.cgColor
            let number = (i % max(1, columns)) + 1
            let word = i < rowTexts.count ? rowTexts[i] : ""
            row.attributedTitle = Self.rowTitle(number: number, word: word, highlighted: isOn)
        }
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

    private func layout(near caret: NSRect) {
        let size = stack.fittingSize
        let rowHeight = FangStyle.Metric.candidateRowHeight + FangStyle.Metric.spacing4   // 行高 + 行距
        let rowsShown: CGFloat = expanded ? visibleRows : 1
        let maxHeight = rowHeight * rowsShown + 12
        let height = expanded ? min(size.height, maxHeight) : size.height
        let inset = FangStyle.Metric.spacing16         // 左右/上下各 8
        let padded = NSSize(width: size.width + inset, height: height + inset)
        setContentSize(padded)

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
        setFrameOrigin(NSPoint(x: x, y: y))

        // 提示条贴在候选框上边缘外侧
        if currentHint.isEmpty {
            hintPanel.orderOut(nil)
        } else {
            hintLabel.stringValue = currentHint
            hintLabel.sizeToFit()
            let size = hintLabel.fittingSize
            hintPanel.setContentSize(size)
            // 贴右侧、远离光标的那一侧：候选窗在光标下方时贴底边，翻到上方时贴顶边——
            // 贴靠近光标的一侧会压住正在输入的位置。
            let hintX = x + padded.width - size.width
            let hintY = placedBelow ? (y - size.height - 3) : (y + padded.height + 3)
            hintPanel.setFrameOrigin(NSPoint(x: hintX, y: hintY))
            hintPanel.orderFrontRegardless()
        }
    }

    /// 序号用小号灰字，候选正文用大号字；高亮时两者都转白
    private static func rowTitle(number: Int, word: String, highlighted: Bool) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let numberColor = highlighted ? FangStyle.Semantic.onAccent : M3.Color.onSurfaceVariant
        let wordColor = highlighted ? FangStyle.Semantic.onAccent : M3.Color.onSurface
        result.append(NSAttributedString(string: "\(number)  ", attributes: [
            .font: FangStyle.fontRaw(M3.Typescale.bodySmall),
            .foregroundColor: numberColor,
        ]))
        result.append(NSAttributedString(string: word, attributes: [
            .font: NSFont.systemFont(ofSize: FangStyle.candidateTextSize, weight: .regular),
            .foregroundColor: wordColor,
        ]))
        return result
    }

    @objc private func pick(_ sender: NSButton) {
        guard sender.tag < items.count else { return }
        onPick?(items[sender.tag].index)
    }
}
