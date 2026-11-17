import Cocoa
import SwiftUI

/// 模型配置页（SwiftUI 版）：独立窗口，NSHostingView 承载 ModelConfigView（列表 + 编辑 sheet）。
/// 界面全在 SwiftUI，这里只做窗口壳与对外入口（present / presentEditorForDebug）。
@MainActor
final class ModelConfigWindow: NSObject {
    static let shared = ModelConfigWindow()
    private var window: NSWindow?

    func present() { present(autoEditNew: false) }

    func presentEditorForDebug() { present(autoEditNew: true) }

    /// 以 sheet 形式弹出「新建 / 编辑某个模型」，完成后回调（供 Web 设置页刷新列表）。
    func presentEditor(profile: ModelProfile?, onDone: @escaping () -> Void) {
        let target: ModelConfigView.EditTarget
        if let p = profile {
            target = ModelConfigView.EditTarget(id: p.id, isNew: false, profile: p,
                                                key: Prefs.apiKey(for: p.id))
        } else {
            let preset = ModelProfile(id: UUID().uuidString, name: "",
                                      endpoint: "https://api.openai.com/v1/chat/completions",
                                      model: "gpt-4o-mini")
            target = ModelConfigView.EditTarget(id: preset.id, isNew: true, profile: preset, key: "")
        }
        guard let host = NSApp.keyWindow ?? window ?? NSApp.mainWindow else { return }
        let sheet = NSWindow(contentRect: NSRect(origin: .zero,
                                                 size: NSSize(width: Theme.Metric.editorContentWidth,
                                                              height: FangStyle.Metric.editorPanelMinHeight)),
                             styleMask: [.titled, .fullSizeContentView],
                             backing: .buffered, defer: false)
        sheet.titlebarAppearsTransparent = true
        sheet.titleVisibility = NSWindow.TitleVisibility.hidden
        sheet.appearance = NSAppearance(named: .darkAqua)
        sheet.backgroundColor = M3.Color.surface
        sheet.contentView = NSHostingView(rootView: EditorSheet(
            target: target,
            onSave: { p, key in
                var list = Prefs.modelProfiles
                if let i = list.firstIndex(where: { $0.id == p.id }) { list[i] = p } else { list.append(p) }
                Prefs.modelProfiles = list
                Prefs.setAPIKey(key, for: p.id)
                if Prefs.selectedProfileID == nil { Prefs.selectedProfileID = p.id }
                Prefs.setProfileEnabled(p.id, true)
                onDone()
            },
            onDelete: target.isNew ? nil : {
                var list = Prefs.modelProfiles
                list.removeAll { $0.id == target.id }
                Prefs.modelProfiles = list
                Prefs.setAPIKey("", for: target.id)
                Prefs.setProfileEnabled(target.id, false)
                if Prefs.selectedProfileID == target.id { Prefs.selectedProfileID = list.first?.id }
                onDone()
            }
        ))
        host.beginSheet(sheet)
    }

    private func present(autoEditNew: Bool) {
        if let w = window {
            w.makeKeyAndOrderFront(nil)
            return
        }
        let host = NSHostingView(rootView: ModelConfigView(autoEditNew: autoEditNew))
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

}
