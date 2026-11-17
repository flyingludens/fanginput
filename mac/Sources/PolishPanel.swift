import Cocoa
import SwiftUI

/// 润色浮层数据模型。
@MainActor
final class PolishModel: ObservableObject {
    @Published var title: String = ""
    @Published var body: AttributedString = AttributedString()
    @Published var hint: String = ""
}

/// 润色浮层视图：标题 + 富文本正文(diff 着色) + 提示。点卡片关闭。
struct PolishView: View {
    @ObservedObject var model: PolishModel
    let onTap: () -> Void
    private let width: CGFloat = 300

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(model.title)
                .font(.system(size: 14))
                .foregroundStyle(Theme.onSurfaceVariant)
                .lineLimit(1)
            Text(model.body)
                .font(.system(size: 16))
                .foregroundStyle(Theme.onSurface)
                .fixedSize(horizontal: false, vertical: true)
            Text(model.hint)
                .font(.system(size: 12))
                .foregroundStyle(Theme.onSurfaceVariant)
        }
        .padding(16)
        .frame(width: width, alignment: .leading)
        .background(Theme.surfaceContainerHigh)
        .clipShape(RoundedRectangle(cornerRadius: M3.Shape.medium, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: M3.Shape.medium, style: .continuous)
            .stroke(Theme.outlineVariant, lineWidth: 1))
        .contentShape(Rectangle())
        .onTapGesture { onTap() }
    }
}

/// 润色浮层（SwiftUI 版）：NSPanel 壳 + NSHostingView(PolishView)。
final class PolishPanel: NSPanel {
    static let shared = PolishPanel()
    private let model = PolishModel()
    private var hosting: NSHostingView<PolishView>!
    private(set) var suggestion: PolishSuggestion?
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
        isMovable = false
        ignoresMouseEvents = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        hosting = NSHostingView(rootView: PolishView(model: model, onTap: { [weak self] in self?.hidePanel() }))
        contentView = hosting
    }

    func show(title: String, body: NSAttributedString, hint: String,
              suggestion: PolishSuggestion?, near caret: NSRect) {
        self.suggestion = suggestion
        model.title = title
        model.body = AttributedString(body)
        model.hint = hint
        guard layoutCard(above: caret) else {
            hidePanel()
            return
        }
        orderFrontRegardless()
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
        orderOut(nil)
    }

    private func layoutCard(above caret: NSRect) -> Bool {
        guard caret != .zero, let content = contentView else { return false }
        guard let screen = NSScreen.screens.first(where: {
            $0.frame.contains(NSPoint(x: caret.midX, y: caret.midY))
        }) ?? NSScreen.main else { return false }
        let vf = screen.visibleFrame
        content.layoutSubtreeIfNeeded()
        var size = content.fittingSize
        size.width = min(max(size.width, FangStyle.Metric.controlWidth), vf.width - 16)
        size.height = min(max(size.height, 24 * 3), vf.height - 16)
        setContentSize(size)
        var x = caret.minX
        var y = caret.maxY + 8
        if y + size.height > vf.maxY { y = caret.minY - size.height - 8 }
        y = min(max(y, vf.minY + 4), vf.maxY - size.height - 4)
        x = min(max(x, vf.minX + 4), vf.maxX - size.width - 4)
        setFrameOrigin(NSPoint(x: x, y: y))
        return true
    }
}
