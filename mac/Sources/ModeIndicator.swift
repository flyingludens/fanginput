import Cocoa

/// 中/英切换的瞬时提示：随光标弹出一个小徽标（「中」/「英」），约 0.7s 自动消失。
/// 只做反馈——不抢焦点、不吃鼠标、不改变任何字符路径。
/// 尺寸/圆角/颜色/字体全部读令牌（Md.* / AppKitTheme.*），不写裸样式值。
final class ModeIndicator: NSPanel {
    static let shared = ModeIndicator()

    private let label = NSTextField(labelWithString: "")
    private let backdrop = NSView()
    private var hideTask: DispatchWorkItem?
    private var didPrewarm = false

    private init() {
        super.init(contentRect: .zero,
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        level = .popUpMenu
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        isMovable = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]

        backdrop.wantsLayer = true
        backdrop.layer?.backgroundColor = AppKitTheme.Semantic.surfaceHigh.cgColor
        backdrop.layer?.borderColor = Md.Color.outlineVariant.cgColor
        backdrop.layer?.borderWidth = AppKitTheme.Metrics.outlineWidth
        backdrop.layer?.cornerRadius = Md.Shape.medium
        backdrop.layer?.cornerCurve = .circular
        backdrop.layer?.masksToBounds = true
        contentView = backdrop

        label.font = AppKitTheme.font(Md.Typescale.labelLarge)
        label.textColor = Md.Color.onSurface
        label.alignment = .center
        backdrop.addSubview(label)
    }

    /// 首次激活时把窗口建出来，避免第一次切换中英时卡一下
    func prewarm() {
        guard !didPrewarm else { return }
        didPrewarm = true
        show(english: false, near: NSRect(x: -20000, y: -20000, width: 1, height: 1))
        orderOut(nil)
    }

    /// 在光标旁显示「中」或「英」。caret 为零矩形时（菜单切换、取不到插入点）落到鼠标处。
    func show(english: Bool, near caret: NSRect) {
        hideTask?.cancel()
        label.stringValue = english ? "英" : "中"
        label.sizeToFit()

        let paddingX = AppKitTheme.Metrics.spacing8
        let paddingY = AppKitTheme.Metrics.spacing4
        let size = NSSize(width: label.frame.width + paddingX * 2,
                          height: label.frame.height + paddingY * 2)
        label.frame.origin = NSPoint(x: paddingX, y: paddingY)

        var origin: NSPoint
        if caret == .zero {
            origin = NSEvent.mouseLocation
        } else {
            // 与候选框同一落点规则：默认在光标下方，下方放不下才翻到上方
            let screen = NSScreen.screens.first { $0.frame.contains(NSPoint(x: caret.midX, y: caret.midY)) } ?? NSScreen.main
            let minY = screen?.visibleFrame.minY ?? caret.minY
            let y = CandidatePanelPlacement.y(caret: caret, panelHeight: size.height,
                                              screenMinY: minY, gap: AppKitTheme.Metrics.spacing4)
            var x = caret.minX
            if let visible = screen?.visibleFrame {
                x = min(max(x, visible.minX), visible.maxX - size.width)
            }
            origin = NSPoint(x: x, y: y)
        }
        setFrame(NSRect(origin: origin, size: size), display: false)
        orderFrontRegardless()

        let task = DispatchWorkItem { [weak self] in self?.orderOut(nil) }
        hideTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7, execute: task)
    }
}
