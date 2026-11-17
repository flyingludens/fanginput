import Cocoa
import QuartzCore

/// 润色 / 续写建议小窗：tooltip 形态——紧凑圆角气泡 + 指向文字的箭头 + 阴影，
/// 进场淡入、上浮、微缩放，退场淡出。润色与续写共用。
final class PolishPanel: NSPanel {
    static let shared = PolishPanel()

    private let titleLabel = NSTextField(labelWithString: "润色")
    private let bodyLabel = NSTextField(wrappingLabelWithString: "")
    private let hintLabel = NSTextField(labelWithString: "Tab 采纳    Esc 忽略")
    private let card = ClickCard()
    private let tail = TailView()
    private let container = NSView()
    private(set) var suggestion: PolishSuggestion?
    private var autoHideTask: DispatchWorkItem?
    private var isHiding = false
    private var tailDownConstraints: [NSLayoutConstraint] = []
    private var tailUpConstraints: [NSLayoutConstraint] = []

    /// 卡片容器：把子视图（NSTextField label）的点击也收上来。
    private final class ClickCard: NSView {
        var onClick: (() -> Void)?
        override func mouseDown(with event: NSEvent) { onClick?() }
        override func hitTest(_ point: NSPoint) -> NSView? {
            guard super.hitTest(point) != nil else { return nil }
            return self
        }
    }

    /// tooltip 箭头：向下（气泡在文字上方）或向上（翻到文字下方）
    private final class TailView: NSView {
        var pointsUp = false { didSet { needsDisplay = true } }
        var fill: NSColor = .clear { didSet { needsDisplay = true } }
        override func draw(_ dirtyRect: NSRect) {
            let p = NSBezierPath()
            if pointsUp {
                p.move(to: NSPoint(x: bounds.minX, y: bounds.minY))
                p.line(to: NSPoint(x: bounds.maxX, y: bounds.minY))
                p.line(to: NSPoint(x: bounds.midX, y: bounds.maxY))
            } else {
                p.move(to: NSPoint(x: bounds.minX, y: bounds.maxY))
                p.line(to: NSPoint(x: bounds.maxX, y: bounds.maxY))
                p.line(to: NSPoint(x: bounds.midX, y: bounds.minY))
            }
            p.close()
            fill.setFill()
            p.fill()
        }
    }

    init() {
        super.init(contentRect: .zero,
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        level = .popUpMenu
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isMovable = false
        ignoresMouseEvents = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        alphaValue = 0

        card.onClick = { [weak self] in self?.hidePanel() }
        card.wantsLayer = true
        card.layer?.backgroundColor = FangStyle.Semantic.surfaceHigh.cgColor
        card.layer?.borderColor = M3.Color.outlineVariant.cgColor
        card.layer?.borderWidth = M3.Component.outlineWidth
        card.layer?.cornerRadius = M3.Shape.medium
        card.layer?.cornerCurve = .continuous
        card.layer?.masksToBounds = false

        titleLabel.font = FangStyle.fontRaw(M3.Typescale.titleSmall)
        titleLabel.textColor = M3.Color.onSurfaceVariant
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.maximumNumberOfLines = 1

        bodyLabel.font = FangStyle.fontRaw(M3.Typescale.bodyLarge)
        bodyLabel.textColor = M3.Color.onSurface
        bodyLabel.preferredMaxLayoutWidth = FangStyle.Metric.fieldWidth - FangStyle.Metric.spacing24 * 2

        hintLabel.font = FangStyle.fontRaw(M3.Typescale.bodyMedium)
        hintLabel.textColor = M3.Color.onSurfaceVariant

        // 气泡内部行距收紧：标题-正文-提示之间用 s4 / s2
        let stack = NSStackView(views: [titleLabel, bodyLabel, hintLabel])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = FangStyle.Metric.spacing4
        stack.setCustomSpacing(FangStyle.Metric.spacing2, after: titleLabel)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let pad = FangStyle.Metric.spacing12
        card.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: pad),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: pad),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -pad),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -pad),
        ])

        // 箭头
        tail.fill = FangStyle.Semantic.surfaceHigh
        tail.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(card)
        container.addSubview(tail)

        NSLayoutConstraint.activate([
            card.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            card.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            tail.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 22),
            tail.widthAnchor.constraint(equalToConstant: 16),
            tail.heightAnchor.constraint(equalToConstant: 8),
        ])
        tailDownConstraints = [
            card.topAnchor.constraint(equalTo: container.topAnchor),
            card.bottomAnchor.constraint(equalTo: tail.topAnchor),
            tail.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ]
        tailUpConstraints = [
            tail.topAnchor.constraint(equalTo: container.topAnchor),
            tail.bottomAnchor.constraint(equalTo: card.topAnchor),
            card.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ]
        NSLayoutConstraint.activate(tailDownConstraints)
        contentView = container
    }

    /// 切换箭头方向（down=true 气泡在上文字在下，箭头朝下）
    private func setArrowDown(_ down: Bool) {
        NSLayoutConstraint.deactivate(down ? tailUpConstraints : tailDownConstraints)
        NSLayoutConstraint.activate(down ? tailDownConstraints : tailUpConstraints)
        tail.pointsUp = !down
    }

    func show(title: String, body: NSAttributedString, hint: String,
              suggestion: PolishSuggestion?, near caret: NSRect) {
        self.suggestion = suggestion
        titleLabel.stringValue = title
        bodyLabel.attributedStringValue = body
        hintLabel.stringValue = hint
        guard let target = layoutCard(above: caret) else {
            hidePanel()
            return
        }
        isHiding = false
        alphaValue = 0
        setFrameOrigin(NSPoint(x: target.x, y: target.y - 6))
        orderFrontRegardless()
        card.layer?.transform = CATransform3DMakeScale(0.96, 0.96, 1)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.16
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            animator().alphaValue = 1
            animator().setFrameOrigin(target)
        }
        let scale = CABasicAnimation(keyPath: "transform.scale")
        scale.fromValue = 0.96
        scale.toValue = 1.0
        scale.duration = 0.16
        scale.timingFunction = CAMediaTimingFunction(name: .easeOut)
        card.layer?.add(scale, forKey: "pop-in")
        card.layer?.transform = CATransform3DIdentity
        scheduleAutoHide()
    }

    private func scheduleAutoHide() {
        autoHideTask?.cancel()
        let task = DispatchWorkItem { [weak self] in self?.hidePanel() }
        autoHideTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: task)
    }

    func hidePanel() {
        autoHideTask?.cancel()
        autoHideTask = nil
        suggestion = nil
        guard isVisible, !isHiding else { if !isVisible { orderOut(nil) }; return }
        isHiding = true
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.12
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            self?.orderOut(nil)
            self?.alphaValue = 0
            self?.isHiding = false
        })
    }

    /// 返回目标位置；nil 表示没有可用插入点。
    private func layoutCard(above caret: NSRect) -> NSPoint? {
        guard caret != .zero, let content = contentView else { return nil }
        guard let screen = NSScreen.screens.first(where: {
            $0.frame.contains(NSPoint(x: caret.midX, y: caret.midY))
        }) ?? NSScreen.main else { return nil }

        let vf = screen.visibleFrame
        content.layoutSubtreeIfNeeded()
        var size = content.fittingSize
        size.width = max(size.width, FangStyle.Metric.controlWidth)
        size.height = max(size.height, FangStyle.Metric.spacing24 * 3)
        size.width = min(size.width, vf.width - FangStyle.Metric.spacing16)
        size.height = min(size.height, vf.height - FangStyle.Metric.spacing16)
        setContentSize(size)

        var x = caret.minX
        var y = caret.maxY + FangStyle.Metric.spacing8
        var below = false
        if y + size.height > vf.maxY {
            y = caret.minY - size.height - FangStyle.Metric.spacing8
            below = true
        }
        setArrowDown(!below)
        y = min(max(y, vf.minY + FangStyle.Metric.spacing4), vf.maxY - size.height - FangStyle.Metric.spacing4)
        x = min(max(x, vf.minX + FangStyle.Metric.spacing4), vf.maxX - size.width - FangStyle.Metric.spacing4)
        return NSPoint(x: x, y: y)
    }
}
