import Cocoa
import SwiftUI

/// 模型配置页（SwiftUI 版）：独立窗口，NSHostingView 承载 ModelConfigView（列表 + 编辑 sheet）。
/// 界面全在 SwiftUI，这里只做窗口壳与对外入口（present / presentEditorForDebug）。
@MainActor
final class ModelConfigWindow: NSObject {
    static let shared = ModelConfigWindow()
    private var window: NSWindow?

    func present() {
        if let w = window {
            w.makeKeyAndOrderFront(nil)
            return
        }
        let host = NSHostingView(rootView: ModelConfigView())
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: FangStyle.Metric.configWindowInit),
                         styleMask: [.titled, .closable, .resizable],
                         backing: .buffered, defer: false)
        w.title = "模型配置"
        w.appearance = NSAppearance(named: .darkAqua)
        w.backgroundColor = M3.Color.surface
        w.contentView = host
        w.minSize = FangStyle.Metric.configWindowMin
        w.center()
        w.makeKeyAndOrderFront(nil)
        window = w
    }

    /// 调试入口：--model-config-edit 直接打开配置页（列表）——SwiftUI 版 sheet 需手动点添加
    func presentEditorForDebug() { present() }
}
