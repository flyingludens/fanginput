import Cocoa
import QuartzCore

/// 润色 / 续写建议小窗：以 tooltip 形态浮在输入行上方——紧凑圆角气泡 + 阴影，
/// 进场淡入、轻微上浮并微缩放，退场淡出。润色与续写共用这一个面板。
final class PolishPanel: NSPanel {
    static let shared = PolishPanel()

    private let titleLabel = NSTextField(labelWithString: "润色")
    private let bodyLabel = NSTextField(wrappingLabelWithString: "")
    private let hintLabel = NSTextField(labelWithString: "Tab 采纳    Esc 忽略")
    private let card = ClickCard()
    private(set) var suggestion: PolishSuggestion?
    private var autoHideTask: DispatchWorkItem?
    private var isHiding = false

    /// 卡片容器：把子视图（NSTextField label）的点击也收上来。
    private final class ClickCard: NSView {
        var onClick: (() -> Void)?
        override func mouseDown(with event: NSEvent) { onClick?() }
        override func hitTest(_ point: NSPoint) -> NSView? {
            guard super.hitTest(point) != nil else { return nil }
            return self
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

        // tooltip 形态：紧凑圆角气泡 + 发丝描边 + 阴影（阴影由面板 hasShadow 提供）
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

        let pad = FangStyle.Metric.spacing12
        let stack = NSStackView(views: [titleLabel, bodyLabel, hintLabel])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = FangStyle.Metric.spacing8
        stack.setCustomSpacing(FangStyle.Metric.spacing4, after: titleLabel)
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: pad),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: pad),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -pad),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -pad),
        ])
        contentView = card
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
        // 进场：从目标位置略低处淡入 + 上浮 + 微缩放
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
        // 退场：淡出后收起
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

    /// 返回目标位置（不直接设定，交给调用方动画）；nil 表示没有可用插入点。
    private func layoutCard(above caret: NSRect) -> NSPoint? {
        guard caret != .zero, let content = contentView else { return nil }
        guard let screen = NSScreen.screens.first(where: {
            $0.frame.contains(NSPoint(x: caret.midX, y: caret.midY))
        }) ?? NSScreen.main else { return nil }

        let vf = screen.visibleFrame
        var size = content.fittingSize
        size.width = max(size.width, FangStyle.Metric.controlWidth)
        size.height = max(size.height, FangStyle.Metric.spacing24 * 3)
        size.width = min(size.width, vf.width - FangStyle.Metric.spacing16)
        size.height = min(size.height, vf.height - FangStyle.Metric.spacing16)
        setContentSize(size)

        var x = caret.minX
        var y = caret.maxY + FangStyle.Metric.spacing8
        if y + size.height > vf.maxY {
            y = caret.minY - size.height - FangStyle.Metric.spacing8
        }
        y = min(max(y, vf.minY + FangStyle.Metric.spacing4), vf.maxY - size.height - FangStyle.Metric.spacing4)
        x = min(max(x, vf.minX + FangStyle.Metric.spacing4), vf.maxX - size.width - FangStyle.Metric.spacing4)
        return NSPoint(x: x, y: y)
    }
}
