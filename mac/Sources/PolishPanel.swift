import Cocoa
import QuartzCore

/// 润色 / 续写建议 tooltip：气泡与箭头一次性绘制成一个整体（无接缝），
/// MD emphasized 动效进场/退场，箭头始终指向触发处（续写=光标位）。
final class PolishPanel: NSPanel {
    static let shared = PolishPanel()

    private let titleLabel = NSTextField(labelWithString: "润色")
    private let bodyLabel = NSTextField(wrappingLabelWithString: "")
    private let hintLabel = NSTextField(labelWithString: "Tab 采纳    Esc 忽略")
    private let card = BubbleCard()
    private(set) var suggestion: PolishSuggestion?
    private var autoHideTask: DispatchWorkItem?
    private var isHiding = false
    private var stackTop: NSLayoutConstraint!
    private var stackBottom: NSLayoutConstraint!

    private let pad = AppKitTheme.Metrics.spacing12
    private let arrowW: CGFloat = 16
    private let arrowH: CGFloat = 8
    /// 箭头中心距气泡左缘的距离（定位窗口 x 时用，使箭头对准光标）
    private let arrowCenterX: CGFloat = 28

    /// 气泡卡片：自绘「圆角矩形 + 箭头」为一个整体轮廓。
    private final class BubbleCard: NSView {
        var arrowDown = true { didSet { needsDisplay = true } }
        var arrowW: CGFloat = 16
        var arrowH: CGFloat = 8
        var arrowCenterX: CGFloat = 28
        var onClick: (() -> Void)?

        override func mouseDown(with event: NSEvent) { onClick?() }
        override func hitTest(_ point: NSPoint) -> NSView? {
            // 点击落在气泡/箭头范围内都算点中（用于点掉关闭）
            return super.hitTest(point) != nil ? self : nil
        }

        override func draw(_ dirtyRect: NSRect) {
            let fill = AppKitTheme.Semantic.surfaceHigh
            let stroke = AppKitTheme.Semantic.accent   // 边框用当前主题色
            // 气泡矩形（把箭头占的那条边让出来）
            let b: NSRect = arrowDown
                ? NSRect(x: 0, y: arrowH, width: bounds.width, height: bounds.height - arrowH)
                : NSRect(x: 0, y: 0, width: bounds.width, height: bounds.height - arrowH)
            let radius = Md.Shape.medium
            let bubble = NSBezierPath(roundedRect: b, xRadius: radius, yRadius: radius)

            // 1) 气泡底
            fill.setFill(); bubble.fill()

            // 2) 箭头三角（与气泡同色）
            let cx = min(max(arrowCenterX, radius + arrowW / 2 + 1), b.maxX - radius - arrowW / 2 - 1)
            let baseY = arrowDown ? b.minY : b.maxY
            let apexY: CGFloat = arrowDown ? 0 : bounds.height
            let tri = NSBezierPath()
            tri.move(to: NSPoint(x: cx - arrowW / 2, y: baseY))
            tri.line(to: NSPoint(x: cx + arrowW / 2, y: baseY))
            tri.line(to: NSPoint(x: cx, y: apexY))
            tri.close()
            fill.setFill(); tri.fill()

            // 3) 气泡描边（整圈）
            stroke.setStroke(); bubble.lineWidth = AppKitTheme.Metrics.outlineWidth; bubble.stroke()

            // 4) 抹掉箭头根部那一段气泡边线，让内外连成一体
            fill.setFill()
            let ey = arrowDown ? b.minY - 0.75 : b.maxY - 0.25
            NSRect(x: cx - arrowW / 2 + 0.5, y: ey, width: arrowW - 1, height: 1).fill()

            // 5) 只描箭头两条斜边（接着气泡边线走）
            stroke.setStroke()
            let edge = NSBezierPath()
            edge.lineWidth = AppKitTheme.Metrics.outlineWidth
            edge.move(to: NSPoint(x: cx - arrowW / 2, y: baseY))
            edge.line(to: NSPoint(x: cx, y: apexY))
            edge.line(to: NSPoint(x: cx + arrowW / 2, y: baseY))
            edge.stroke()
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
        card.layer?.masksToBounds = false
        card.translatesAutoresizingMaskIntoConstraints = false
        card.arrowW = arrowW
        card.arrowH = arrowH
        card.arrowCenterX = arrowCenterX

        titleLabel.font = AppKitTheme.fontRaw(Md.Typescale.bodySmall)
        titleLabel.textColor = Md.Color.onSurfaceVariant
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.maximumNumberOfLines = 1

        bodyLabel.font = AppKitTheme.fontRaw(Md.Typescale.bodyLarge)
        bodyLabel.textColor = Md.Color.onSurface
        bodyLabel.preferredMaxLayoutWidth = 460   // 放宽容器宽度，能不跨行就不跨行

        // 系统提示文字：regular（不加粗）+ 比 onSurfaceVariant 更深的灰
        hintLabel.font = NSFont.systemFont(ofSize: Md.Typescale.labelSmall.px, weight: .regular)
        hintLabel.textColor = Md.Color.outline

        let stack = NSStackView(views: [titleLabel, bodyLabel, hintLabel])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = AppKitTheme.Metrics.spacing8
        stack.setCustomSpacing(AppKitTheme.Metrics.spacing4, after: titleLabel)
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)
        stackTop = stack.topAnchor.constraint(equalTo: card.topAnchor, constant: pad)
        stackBottom = stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -(arrowH + pad))
        NSLayoutConstraint.activate([
            stackTop, stackBottom,
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: pad),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -pad),
        ])
        contentView = card
    }

    /// 箭头朝下（气泡在上）/朝上（气泡在下），并同步标签内边距。
    private func setArrow(down: Bool) {
        card.arrowDown = down
        stackTop.constant = down ? pad : (arrowH + pad)
        stackBottom.constant = down ? -(arrowH + pad) : -pad
    }

    func show(title: String, body: NSAttributedString, hint: String,
              suggestion: PolishSuggestion?, near caret: NSRect) {
        self.suggestion = suggestion
        titleLabel.stringValue = title
        // 正文行距：在原有 attributed 内容上补段落样式，保留字体/颜色
        let bodyText = NSMutableAttributedString(attributedString: body)
        if bodyText.length > 0 {
            let para = NSMutableParagraphStyle()
            para.lineSpacing = AppKitTheme.Metrics.spacing4
            bodyText.addAttribute(.paragraphStyle, value: para,
                                  range: NSRange(location: 0, length: bodyText.length))
        }
        bodyLabel.attributedStringValue = bodyText
        hintLabel.stringValue = hint
        guard let target = layoutCard(above: caret) else {
            hidePanel()
            return
        }
        isHiding = false
        if !Prefs.animationsEnabled {
            alphaValue = 1
            setFrameOrigin(target)
            orderFrontRegardless()
            scheduleAutoHide()
            return
        }
        alphaValue = 0
        setFrameOrigin(NSPoint(x: target.x, y: target.y - 8))
        orderFrontRegardless()
        card.layer?.transform = CATransform3DMakeScale(0.88, 0.88, 1)
        // 透明度淡入 + 位置上浮（emphasized decelerate）
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.2
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.05, 0.7, 0.1, 1.0)
            animator().alphaValue = 1
            animator().setFrameOrigin(target)
        }
        // 缩放用弹簧（低阻尼 → 有回弹）
        let spring = CASpringAnimation(keyPath: "transform.scale")
        spring.fromValue = 0.88
        spring.toValue = 1.0
        spring.mass = 1.0
        spring.stiffness = 240
        spring.damping = 11
        spring.initialVelocity = 0
        spring.duration = spring.settlingDuration
        card.layer?.add(spring, forKey: "md-spring")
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
        if !Prefs.animationsEnabled { orderOut(nil); alphaValue = 0; isHiding = false; return }
        isHiding = true
        // MD emphasized-accelerate 退场
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.15
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.3, 0.0, 0.8, 0.15)
            animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            self?.orderOut(nil)
            self?.alphaValue = 0
            self?.isHiding = false
        })
    }

    /// 返回目标位置；nil 表示没有可用插入点。箭头正对 caret。
    private func layoutCard(above caret: NSRect) -> NSPoint? {
        guard caret != .zero, let content = contentView else { return nil }
        guard let screen = NSScreen.screens.first(where: {
            $0.frame.contains(NSPoint(x: caret.midX, y: caret.midY))
        }) ?? NSScreen.main else { return nil }

        let vf = screen.visibleFrame
        var size = content.fittingSize
        size.width = max(size.width, AppKitTheme.Metrics.controlWidth)
        size.height = max(size.height, AppKitTheme.Metrics.spacing24 * 3)
        size.width = min(size.width, vf.width - AppKitTheme.Metrics.spacing16)
        size.height = min(size.height, vf.height - AppKitTheme.Metrics.spacing16)
        setContentSize(size)

        // 先按「箭头朝下、气泡在光标上方」算位置
        var y = caret.maxY + AppKitTheme.Metrics.spacing16
        var below = false
        if y + size.height > vf.maxY {
            y = caret.minY - size.height - AppKitTheme.Metrics.spacing16
            below = true
        }
        setArrow(down: !below)
        y = min(max(y, vf.minY + AppKitTheme.Metrics.spacing4), vf.maxY - size.height - AppKitTheme.Metrics.spacing4)
        // 窗口 x 让箭头中心对准光标：箭头中心在窗口内是 arrowCenterX
        var x = caret.minX - arrowCenterX
        x = min(max(x, vf.minX + AppKitTheme.Metrics.spacing4), vf.maxX - size.width - AppKitTheme.Metrics.spacing4)
        return NSPoint(x: x, y: y)
    }
}
