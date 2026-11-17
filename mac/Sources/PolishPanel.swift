import Cocoa

/// 润色建议小窗：浮在输入行上方，给当前这一句的建议表达。
///
/// 不用 `IMKCandidates`，也不进候选窗——候选窗只在有组合串时存在，
/// 而润色发生在句子已经上屏之后，两者的生命周期互斥。
final class PolishPanel: NSPanel {
    /// 单例：热键触发时即使没有活动的输入会话，也要能把状态显示出来
    static let shared = PolishPanel()

    private let titleLabel = NSTextField(labelWithString: "润色")
    private let bodyLabel = NSTextField(wrappingLabelWithString: "")
    private let hintLabel = NSTextField(labelWithString: "Tab 采纳    Esc 忽略")
    /// 面板当前展示的建议；采纳时按它校验替换范围
    private(set) var suggestion: PolishSuggestion?
    /// 无人处理时自动关掉：弹出去就不管的窗，用户不知道该怎么收
    private var autoHideTask: DispatchWorkItem?

    /// 卡片容器：把子视图（NSTextField label）的点击也收上来。
    /// 直接给 NSPanel 加 mouseDown 收不到——label 是 NSControl，会自己吃掉事件。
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
        // 不能抢焦点：输入法弹的窗一旦成为 key window，按键就进不来
        isMovable = false
        // 可点关闭：Esc 要到输入法持有焦点时才收得到，面板自身必须能被点掉
        ignoresMouseEvents = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]

        let card = ClickCard()
        card.onClick = { [weak self] in self?.hidePanel() }
        card.wantsLayer = true
        card.layer?.backgroundColor = Fang.surfaceHigh.cgColor
        card.layer?.borderColor = Fang.inkEdge.cgColor
        card.layer?.borderWidth = 1
        card.layer?.cornerRadius = Fang.radiusMD
        card.layer?.cornerCurve = .continuous

        titleLabel.font = Fang.font(Fang.Text.md, Fang.Weight.medium)
        titleLabel.textColor = Fang.inkTertiary
        // 标题里拼了模型返回的 note：必须能截断，否则长 note 会把面板撑到屏幕外
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.maximumNumberOfLines = 1

        bodyLabel.font = Fang.font(Fang.Text.lg, Fang.Weight.normal)
        bodyLabel.textColor = Fang.inkPrimary
        bodyLabel.preferredMaxLayoutWidth = Fang.widthMedium - Fang.space24 * 2

        hintLabel.font = Fang.font(Fang.Text.md, Fang.Weight.normal)
        hintLabel.textColor = Fang.inkTertiary

        let stack = NSStackView(views: [titleLabel, bodyLabel, hintLabel])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = Fang.space8
        stack.setCustomSpacing(Fang.space4, after: titleLabel)
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: Fang.space16),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: Fang.space16),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -Fang.space16),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -Fang.space16),
        ])
        contentView = card
    }

    /// 只有一种形态：标题 + 正文 + 一行提示。建议只是正文里的一种内容，
    /// 不再分 show / showNotice 两条路——分岔就是漏掉自动关闭、Esc 判错的来源。
    /// - Parameter suggestion: 非 nil 时 Tab 可采纳，正文就是要替换成的那句
    func show(title: String, body: NSAttributedString, hint: String,
              suggestion: PolishSuggestion?, near caret: NSRect) {
        self.suggestion = suggestion
        titleLabel.stringValue = title
        bodyLabel.attributedStringValue = body
        hintLabel.stringValue = hint
        // 拿不到位置就不显示：布局失败时用 hidePanel（它同时清 suggestion），
        // 绝不能 orderOut 之后又被无条件拉起来（否则停在 origin、显示旧文案）。
        guard layoutCard(above: caret) else {
            hidePanel()
            return
        }
        orderFrontRegardless()
        scheduleAutoHide()
    }

    /// 一段时间没人处理就自己关。Esc 要在输入法持有焦点时才收得到，
    /// 定时器是不依赖任何外部通道的兜底。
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
        orderOut(nil)
    }

    /// 返回是否真的把面板摆上了屏幕；false 表示没有可用插入点。
    private func layoutCard(above caret: NSRect) -> Bool {
        // 没有插入点就不显示：位置只有一个来源（这句话的句首），
        // 拿不到宁可不出窗，也不自己挑一个地方
        guard caret != .zero, let content = contentView else { return false }
        guard let screen = NSScreen.screens.first(where: {
            $0.frame.contains(NSPoint(x: caret.midX, y: caret.midY))
        }) ?? NSScreen.main else { return false }

        let vf = screen.visibleFrame
        var size = content.fittingSize
        size.width = max(size.width, Fang.widthCompact)
        size.height = max(size.height, Fang.space24 * 3)
        // 宽高都要有上限，否则长标题 / 长段落会把面板撑出屏幕
        size.width = min(size.width, vf.width - Fang.space16)
        size.height = min(size.height, vf.height - Fang.space16)
        setContentSize(size)

        var x = caret.minX
        var y = caret.maxY + Fang.space8
        // 输入行贴着屏幕顶端时翻到下方
        if y + size.height > vf.maxY {
            y = caret.minY - size.height - Fang.space8
        }
        // 双侧收敛：只往一侧夹会让面板被推到 visibleFrame 之外
        y = min(max(y, vf.minY + Fang.space4), vf.maxY - size.height - Fang.space4)
        x = min(max(x, vf.minX + Fang.space4), vf.maxX - size.width - Fang.space4)
        setFrameOrigin(NSPoint(x: x, y: y))
        return true
    }
}
