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
    private let contentStack = NSStackView()
    /// 卡片的外层容器。比卡片四周各大出 bounceInset，给弹簧回弹留空间。
    private let container = NSView()
    private(set) var suggestion: PolishSuggestion?
    private var autoHideTask: DispatchWorkItem?
    private var isHiding = false
    private var stackTop: NSLayoutConstraint!
    private var stackBottom: NSLayoutConstraint!
    private var cardWidth: NSLayoutConstraint!
    private var cardHeight: NSLayoutConstraint!

    /// 弹簧回弹时卡片最多放大到 1.036 倍（阻尼比 0.355、过冲 30%）。
    /// 这里按最长边留足余量：内容再长，单边超出量也不会超过这个值。
    private let bounceInset: CGFloat = 8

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
        // 弹簧回弹会把卡片放大到约 1.036 倍，窗口按 1.0 倍算尺寸就会在回弹瞬间
        // 被窗口边界裁掉——表现是气泡上边缘的红框在弹跳时被削掉一截。
        // 所以卡片不直接当 contentView，外面套一层留足余量的容器。
        container.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(card)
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

        let stack = contentStack
        [titleLabel, bodyLabel, hintLabel].forEach { stack.addArrangedSubview($0) }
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
        // 卡片尺寸由内容（stack 的四条边）定，这里只把它在容器里居中；
        // 容器尺寸 = 卡片 + 四周 bounceInset，在 layoutCard 里 setContentSize。
        cardWidth = card.widthAnchor.constraint(equalToConstant: 0)
        cardHeight = card.heightAnchor.constraint(equalToConstant: 0)
        cardWidth.priority = .defaultHigh
        cardHeight.priority = .defaultHigh
        NSLayoutConstraint.activate([
            cardWidth, cardHeight,
            card.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            card.centerYAnchor.constraint(equalTo: container.centerYAnchor),
        ])
        contentView = container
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
        guard caret != .zero, contentView != nil else { return nil }
        guard let screen = NSScreen.screens.first(where: {
            $0.frame.contains(NSPoint(x: caret.midX, y: caret.midY))
        }) ?? NSScreen.main else { return nil }

        let vf = screen.visibleFrame
        // size 是卡片本身的尺寸；窗口要再大出一圈，回弹才不会被边界裁掉。
        // 不能量 card.fittingSize——它的宽高约束此刻是 0，量出来是 0。
        // 从内容 stack 反推：宽度 = stack + 左右 pad，高度 = stack + 上下 pad + 箭头。
        let contentSize = contentStack.fittingSize
        var size = NSSize(width: contentSize.width + pad * 2,
                          height: contentSize.height + pad * 2 + arrowH)
        size.width = max(size.width, AppKitTheme.Metrics.controlWidth)
        size.height = max(size.height, AppKitTheme.Metrics.spacing24 * 3)
        let inset = bounceInset
        size.width = min(size.width, vf.width - AppKitTheme.Metrics.spacing16 - inset * 2)
        size.height = min(size.height, vf.height - AppKitTheme.Metrics.spacing16 - inset * 2)
        let windowSize = NSSize(width: size.width + inset * 2, height: size.height + inset * 2)
        cardWidth.constant = size.width
        cardHeight.constant = size.height
        setContentSize(windowSize)

        // 落点与箭头方向交给纯函数，便于单测（见 CandidatePanelPlacement.bubbleWindowY）
        let placed = CandidatePanelPlacement.bubbleWindowY(
            caret: caret, cardSize: size, visible: vf, inset: inset,
            gap: AppKitTheme.Metrics.spacing16, margin: AppKitTheme.Metrics.spacing4)
        setArrow(down: placed.arrowDown)
        // 窗口 x 让箭头中心对准光标：箭头中心在窗口内是 inset + arrowCenterX
        let margin = AppKitTheme.Metrics.spacing4
        var x = caret.minX - arrowCenterX - inset
        x = min(max(x, vf.minX + margin), vf.maxX - windowSize.width - margin)
        return NSPoint(x: x, y: placed.y)
    }
}
