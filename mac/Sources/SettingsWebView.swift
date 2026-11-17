import Cocoa
import WebKit

/// 设置页（Web 版）：WKWebView 承载官方 @material/web 组件。
///
/// 为什么用 Web 而不是 SwiftUI 手写：
/// macOS 没有 M3 官方实现——Google 只出了桌面设计规范，iOS 库 2021 年归档，
/// Web 库在维护模式。用 SwiftUI/AppKit 手写 M3 只能"接近"（形状、状态层、
/// 动效、浮动标签都是自己仿的），永远拿不到官方组件的真实观感。
/// 唯一能拿到"真正的 M3"的路，是让官方 web component 自己渲染。
///
/// 边界：只有设置窗口（独立 `--settings` 进程）用 WebView。
/// 输入法本体（候选窗/润色浮层/输入控制器）必须保持原生 AppKit——
/// WKWebView/NSHostingView 在 IMKServer 进程里会把 controller 创建搞死。
@MainActor
final class SettingsWebView: NSObject {
    static let shared = SettingsWebView()

    private var window: NSWindow?
    private var webView: WKWebView?
    private var ready = false

    func present() {
        if let w = window { w.makeKeyAndOrderFront(nil); return }
        buildWindow()
    }

    private func buildWindow() {
        let cfg = WKWebViewConfiguration()
        // 允许本地 file:// 页面加载同目录的 js/css
        cfg.preferences.setValue(true, forKey: "allowFileAccessFromFileURLs")
        cfg.setValue(true, forKey: "allowUniversalAccessFromFileURLs")

        let bridge = Bridge()
        bridge.owner = self
        cfg.userContentController.add(bridge, name: "dsh")
        objc_setAssociatedObject(cfg.userContentController, "bridge", bridge, .OBJC_ASSOCIATION_RETAIN)

        let web = WKWebView(frame: .zero, configuration: cfg)
        web.setValue(false, forKey: "drawsBackground")   // 透明底，窗口底色透上来
        web.navigationDelegate = self
        webView = web

        let size = FangStyle.Metric.settingsWindowInit
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                         styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.title = "小方输入法"
        w.appearance = NSAppearance(named: .darkAqua)
        w.backgroundColor = M3.Color.surface
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isMovableByWindowBackground = true
        w.standardWindowButton(.closeButton)?.isHidden = true
        w.standardWindowButton(.miniaturizeButton)?.isHidden = true
        w.standardWindowButton(.zoomButton)?.isHidden = true
        w.minSize = FangStyle.Metric.settingsWindowMin
        w.contentView = web
        w.center()
        w.makeKeyAndOrderFront(nil)
        window = w

        load()
    }

    private func load() {
        guard let web = webView else { return }
        guard let dir = Bundle.main.resourceURL?.appendingPathComponent("web"),
              let index = URL(string: "index.html", relativeTo: dir) else {
            NSLog("BestInput: 找不到 web 资源目录")
            return
        }
        // 允许读取目录内的 js/css
        web.loadFileURL(index, allowingReadAccessTo: dir)
    }

    /// 页面脚本就绪后推初始状态
    fileprivate func pushState() {
        ready = true
        let payload: [String: Any] = [
            "prefs": [
                "asciiPunct": Prefs.asciiPunct,
                "polishEnabled": Prefs.polishEnabled,
                "fuzzyPinyin": Prefs.fuzzyPinyin,
                "animations": Prefs.animationsEnabled,
            ],
            "profiles": Prefs.modelProfiles.map { ["id": $0.id, "name": $0.name, "model": $0.model] },
            "selectedProfileID": Prefs.selectedProfileID as Any,
            "disabledProfileIDs": Array(Prefs.disabledProfileIDs),
            "dicts": dictionaryRows(),
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let json = String(data: data, encoding: .utf8) else { return }
        webView?.evaluateJavaScript("window.__setState(\(jsStringLiteral(json)))")
    }

    /// 重新推状态（改完配置后刷新列表）
    fileprivate func refresh() {
        guard ready else { return }
        pushState()
    }

    private func dictionaryRows() -> [[String: Any]] {
        let imported = Set(RimeConfig.importedDictionaries())
        let local = RimeConfig.localDictionaryFiles()
        let online = RimeConfig.onlineDictionaries()
        var rows: [String: [String: Any]] = [:]
        func title(_ n: String) -> String {
            let known = ["zi": "字表", "jichu": "基础词库", "cuoyin": "错音错字", "duoyin": "多音词库",
                         "diming": "地名", "mingren": "名人", "yiren": "艺人",
                         "yixue": "医学", "huaxue": "化学", "yaopin": "药品",
                         "wuzhong": "物种多样性", "taifeng": "台风表", "fangyan": "方言", "shici": "更多诗词"]
            return known[n] ?? n
        }
        for n in imported {
            rows[n] = ["id": n, "title": title(n), "enabled": true, "online": false, "installed": true]
        }
        for n in local where rows[n] == nil {
            rows[n] = ["id": n, "title": title(n), "enabled": false, "online": false, "installed": true]
        }
        for (n, t) in online where rows[n] == nil {
            let present = RimeConfig.dictFileExists(n)
            rows[n] = ["id": n, "title": t, "enabled": false, "online": !present, "installed": present]
        }
        return rows.values.sorted { ($0["title"] as? String ?? "") < ($1["title"] as? String ?? "") }
    }

    /// 打开模型编辑页（Web 版，全部用官方组件）
    fileprivate func openEditor(profile: ModelProfile?) {
        let st: [String: Any] = [
            "mode": "editor",
            "editor": [
                "id": profile?.id ?? UUID().uuidString,
                "isNew": profile == nil,
                "provider": "openai",
                "name": profile?.name ?? "",
                "endpoint": profile?.endpoint ?? "https://api.openai.com/v1/chat/completions",
                "key": profile.map { Prefs.apiKey(for: $0.id) } ?? "",
                "model": profile?.model ?? "gpt-4o-mini",
            ],
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: st),
              let json = String(data: data, encoding: .utf8) else { return }
        webView?.evaluateJavaScript("window.__patchState(\(jsStringLiteral(json)))")
    }

    /// 关掉编辑页，回到列表
    fileprivate func closeEditor() {
        webView?.evaluateJavaScript("window.__patchState(\"{\\\"mode\\\":\\\"list\\\"}\")")
        refresh()
    }

    /// 校验失败时把错误写回字段（不插额外行）
    fileprivate func reportEditorError(_ json: String) {
        webView?.evaluateJavaScript("window.__setFieldError(\(jsStringLiteral(json)))")
    }

    /// 处理来自页面的命令
    fileprivate func handle(_ body: [String: Any]) {
        guard let cmd = body["cmd"] as? String else { return }
        switch cmd {
        case "close":
            window?.close()
            window = nil
            webView = nil
            ready = false
        case "setPref":
            guard let key = body["key"] as? String, let value = body["value"] as? Bool else { return }
            switch key {
            case "asciiPunct": Prefs.asciiPunct = value
            case "polishEnabled": Prefs.polishEnabled = value
            case "animations": Prefs.animationsEnabled = value
            case "fuzzyPinyin":
                Prefs.fuzzyPinyin = value
                RimeConfig.setFuzzyPinyin(value)
                RimeConfig.redeploy { _ in }
            default: break
            }
        case "selectModel":
            if let id = body["id"] as? String { Prefs.selectedProfileID = id }
        case "toggleModel":
            guard let id = body["id"] as? String, let v = body["value"] as? Bool else { return }
            Prefs.setProfileEnabled(id, v)
            refresh()
        case "newModel":
            openEditor(profile: nil)
        case "editModel":
            guard let id = body["id"] as? String,
                  let p = Prefs.modelProfiles.first(where: { $0.id == id }) else { return }
            openEditor(profile: p)
        case "closeEditor":
            closeEditor()
        case "testConnection":
            guard let ep = body["endpoint"] as? String,
                  let key = body["key"] as? String,
                  let model = body["model"] as? String else { return }
            testConnection(endpoint: ep, key: key, model: model)
        case "fetchModels":
            guard let ep = body["endpoint"] as? String,
                  let key = body["key"] as? String else { return }
            fetchModels(endpoint: ep, key: key)
        case "importDict":
            SettingsWindow.shared.doImportDict()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.refresh() }
        case "toggleDict":
            guard let id = body["id"] as? String, let v = body["value"] as? Bool else { return }
            RimeConfig.setDictionary(id, enabled: v)
            RimeConfig.redeploy { _ in }
            refresh()
        case "saveModel":
            guard let p = body["profile"] as? [String: Any],
                  let id = p["id"] as? String,
                  let name = p["name"] as? String,
                  let endpoint = p["endpoint"] as? String,
                  let model = p["model"] as? String else { return }
            // 校验：错误写回对应字段（M3 行为——错误显示在字段内，不改变布局）
            var errors: [String: String] = [:]
            if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                errors["name"] = "请填写名称"
            }
            let ep = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
            if ep.isEmpty {
                errors["endpoint"] = "请填写端点"
            } else if !(ep.hasPrefix("https://") && URL(string: ep)?.host != nil) {
                errors["endpoint"] = "端点需是合法的 https 地址"
            }
            if model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                errors["model"] = "请填写模型"
            }
            if !errors.isEmpty {
                if let d = try? JSONSerialization.data(withJSONObject: errors),
                   let j = String(data: d, encoding: .utf8) {
                    reportEditorError(j)
                }
                return
            }
            var list = Prefs.modelProfiles
            let profile = ModelProfile(id: id, name: name, endpoint: endpoint, model: model)
            if let i = list.firstIndex(where: { $0.id == id }) { list[i] = profile } else { list.append(profile) }
            Prefs.modelProfiles = list
            if let key = body["key"] as? String { Prefs.setAPIKey(key, for: id) }
            if Prefs.selectedProfileID == nil { Prefs.selectedProfileID = id }
            Prefs.setProfileEnabled(id, true)
            closeEditor()
        case "deleteModel":
            guard let id = body["id"] as? String else { return }
            var list = Prefs.modelProfiles
            list.removeAll { $0.id == id }
            Prefs.modelProfiles = list
            Prefs.setAPIKey("", for: id)
            Prefs.setProfileEnabled(id, false)
            if Prefs.selectedProfileID == id { Prefs.selectedProfileID = list.first?.id }
            closeEditor()
        default:
            NSLog("BestInput: 未知命令 \(cmd)")
        }
    }

    /// 测试连接（结果写回字段的错误/支持文本，不插行）
    private func testConnection(endpoint: String, key: String, model: String) {
        guard let url = URL(string: endpoint), url.scheme == "https", url.host != nil else {
            reportEditorError("{\"endpoint\":\"端点需是合法的 https 地址\"}")
            return
        }
        guard !key.trimmingCharacters(in: .whitespaces).isEmpty else {
            reportEditorError("{\"key\":\"密钥为空\"}")
            return
        }
        ModelNet.testConnection(url: url, key: key, model: model) { result in
            if !result.hasPrefix("连接成功") {
                self.reportEditorError("{\"endpoint\":\(self.jsEscape(result))}")
            } else {
                self.reportEditorError("{}")
            }
        }
    }

    private func fetchModels(endpoint: String, key: String) {
        guard let url = URL(string: endpoint), url.scheme == "https", url.host != nil else {
            reportEditorError("{\"endpoint\":\"端点需是合法的 https 地址\"}")
            return
        }
        ModelNet.fetchModels(url: url, key: key) { result in
            switch result {
            case .success(let first):
                self.webView?.evaluateJavaScript(
                    "window.__setModelValue(\(self.jsEscape(first)))")
            case .failure(let err):
                self.reportEditorError("{\"endpoint\":\(self.jsEscape(err.localizedDescription))}")
            }
        }
    }

    private func jsEscape(_ s: String) -> String {
        guard let d = try? JSONSerialization.data(withJSONObject: [s]),
              let a = String(data: d, encoding: .utf8) else { return "\"\"" }
        return String(a.dropFirst().dropLast())
    }
}

extension SettingsWebView: WKNavigationDelegate {
    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { @MainActor in self.pushState() }
    }
}

/// WKScriptMessageHandler 桥
private final class Bridge: NSObject, WKScriptMessageHandler {
    weak var owner: SettingsWebView?

    nonisolated func userContentController(_ controller: WKUserContentController,
                                          didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any] else { return }
        Task { @MainActor in owner?.handle(body) }
    }
}

/// 把 JSON 字符串安全嵌进 JS 调用
private func jsStringLiteral(_ s: String) -> String {
    guard let data = try? JSONSerialization.data(withJSONObject: [s]),
          let arr = String(data: data, encoding: .utf8) else { return "\"\"" }
    // arr 形如 ["..."], 取中间那段
    return String(arr.dropFirst().dropLast())
}
