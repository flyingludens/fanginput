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

        let card = NSView()
        card.wantsLayer = true
        card.layer?.backgroundColor = Fang.surfaceHigh.cgColor
        card.layer?.borderColor = Fang.inkEdge.cgColor
        card.layer?.borderWidth = 1
        card.layer?.cornerRadius = Fang.radiusMD
        card.layer?.cornerCurve = .continuous

        titleLabel.font = Fang.font(Fang.Text.md, Fang.Weight.medium)
        titleLabel.textColor = Fang.inkTertiary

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

    func show(_ suggestion: PolishSuggestion, near caret: NSRect) {
        self.suggestion = suggestion
        titleLabel.stringValue = "润色 · \(suggestion.note)"
        bodyLabel.stringValue = suggestion.polished
        hintLabel.stringValue = "Tab 采纳    Esc 忽略"
        hintLabel.isHidden = false
        layoutCard(above: caret)
        orderFrontRegardless()
        scheduleAutoHide()
    }

    /// 一段时间没人动就自己关：Esc 在输入法失焦时收不到，得有一条兜底路径
    private func scheduleAutoHide() {
        autoHideTask?.cancel()
        let task = DispatchWorkItem { [weak self] in self?.hidePanel() }
        autoHideTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: task)
    }

    /// 无建议时也显示：调试期用它区分「热键没生效」和「生效了但没有内容」
    func showNotice(_ title: String, detail: String, near caret: NSRect) {
        suggestion = nil
        titleLabel.stringValue = title
        bodyLabel.stringValue = detail
        hintLabel.stringValue = ""
        hintLabel.isHidden = true
        layoutCard(above: caret)
        orderFrontRegardless()
        scheduleAutoHide()
    }

    /// 点面板任意位置即关闭
    override func mouseDown(with event: NSEvent) {
        hidePanel()
    }

    func hidePanel() {
        autoHideTask?.cancel()
        autoHideTask = nil
        suggestion = nil
        orderOut(nil)
    }

    private func layoutCard(above caret: NSRect) {
        // 没有插入点就不显示：位置只有一个来源（这句话的句首），
        // 拿不到宁可不出窗，也不自己挑一个地方
        guard caret != .zero, let content = contentView else {
            orderOut(nil)
            return
        }
        var size = content.fittingSize
        size.width = max(size.width, Fang.widthCompact)
        size.height = max(size.height, Fang.space24 * 3)
        setContentSize(size)

        let screen = NSScreen.screens.first(where: {
            $0.frame.contains(NSPoint(x: caret.midX, y: caret.midY))
        }) ?? NSScreen.main
        guard let screen else { return }

        var x = caret.minX
        var y = caret.maxY + Fang.space8
        // 输入行贴着屏幕顶端时翻到下方
        if y + size.height > screen.visibleFrame.maxY {
            y = caret.minY - size.height - Fang.space8
        }
        let maxX = screen.visibleFrame.maxX - size.width
        if x > maxX { x = maxX }
        if x < screen.visibleFrame.minX { x = screen.visibleFrame.minX }
        setFrameOrigin(NSPoint(x: x, y: y))
    }
}
