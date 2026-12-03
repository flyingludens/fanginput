import Cocoa
import WebKit

/// 独立的模型配置窗口（Web 版）。
///
/// 为什么独立窗口而不是设置页内弹窗：
/// 模型配置要填端点/密钥/模型、要跑连接测试与拉取列表，是一个完整的编辑任务，
/// 不是一次确认动作。MD 的 md-dialog 是给「简短确认/快速选择」用的，
/// 塞一个五字段表单 + 四个动作进去会撑爆弹窗，也会让设置页的列表被遮住。
///
/// 与 SettingsWebView 共用同一份 Web 资源（dist/），只是页面进入 `editor-window`
/// 模式——整页只有表单与动作行，没有侧栏和列表。
///
/// 进程：跑在 `--model-config` 的独立进程里（与 --settings 分开），
/// 互不干扰；输入法本体仍是原生 AppKit，不在此列。
@MainActor
final class ModelEditorWindow: NSObject {
    static let shared = ModelEditorWindow()

    private var window: NSWindow?
    private var webView: WKWebView?
    /// 强引用消息桥（不用 objc_setAssociatedObject，避免与 WebKit 双保留→过度释放）
    private var bridge: ModelEditorBridge?
    private var ready = false
    /// 页面没就绪时点了“配置新模型”：先记下，didFinish 后再显示，避免空白窗。
    private var pendingShow = false
    private var pendingProfile: ModelProfile??
    private var onDone: (() -> Void)?

    /// 打开窗口。profile 为 nil 表示新建。
    func present(profile: ModelProfile?, onDone: (() -> Void)? = nil) {
        self.onDone = onDone
        self.pendingProfile = .some(profile)
        pendingShow = true
        if window == nil { buildWindow() }
        if ready {
            showWindow()
            pushEditor()
        }
    }

    /// 设置进程启动时预热：建好隐藏窗口并开始加载，点击时不再冷启动/加载。
    func prewarm() {
        if window == nil { buildWindow() }
    }

    private func showWindow() {
        pendingShow = false
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func buildWindow() {
        let cfg = WKWebViewConfiguration()
        cfg.preferences.setValue(true, forKey: "allowFileAccessFromFileURLs")
        cfg.setValue(true, forKey: "allowUniversalAccessFromFileURLs")

        let bridge = ModelEditorBridge()
        bridge.owner = self
        cfg.userContentController.add(bridge, name: "dsh")
        self.bridge = bridge

        let web = WKWebView(frame: .zero, configuration: cfg)
        web.setValue(false, forKey: "drawsBackground")
        web.navigationDelegate = self
        webView = web

        let size = NSSize(width: AppKitTheme.Metrics.configWindowInit.width,
                          height: AppKitTheme.Metrics.configWindowInit.height)
        // 无标题栏窗口：不要系统标题栏与红绿灯，标题由内容区顶部自己画。
        // 关窗靠内容区的「取消」按钮（无系统关闭按钮）。
        // .borderless 窗口默认不成为 key window，而 WKWebView 在非 key 窗口里
        // 不更新 CSS :hover —— 表现为"整个页面的悬停反馈全部失效"。
        // 用 .titled + 隐藏标题栏（视觉上是无标题栏），窗口才能正常 key。
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                         styleMask: [.titled, .resizable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.standardWindowButton(.closeButton)?.isHidden = true
        w.standardWindowButton(.miniaturizeButton)?.isHidden = true
        w.standardWindowButton(.zoomButton)?.isHidden = true
        w.title = "配置模型"
        w.appearance = NSAppearance(named: .darkAqua)
        // 无边框窗口默认是直角，圆角要自己画：
        // 背景透明 + 内容视图裁圆角，窗口才有 MD 的圆角观感。
        w.backgroundColor = .clear
        w.isOpaque = false
        w.hasShadow = true
        w.isMovableByWindowBackground = true
        w.minSize = AppKitTheme.Metrics.configWindowMin
        w.contentView = web
        w.center()
        window = w

        load()
    }

    private func load() {
        guard let web = webView else { return }
        guard let dir = Bundle.main.resourceURL?.appendingPathComponent("web"),
              let index = URL(string: "index.html", relativeTo: dir) else {
            NSLog("fanginput: 找不到 web 资源目录")
            return
        }
        web.loadFileURL(index, allowingReadAccessTo: dir)
    }

    /// 页面就绪后推编辑状态
    fileprivate func pushEditor() {
        guard let some = pendingProfile else { return }
        let p = some
        let st: [String: Any] = [
            "mode": "editor-window",
            "themeColor": Prefs.themeColor,
            "editor": [
                "id": p?.id ?? UUID().uuidString,
                "isNew": p == nil,
                "apiType": p?.resolvedApiType ?? "openai",
                "name": p?.name ?? "",
                "endpoint": p?.endpoint ?? "https://api.openai.com/v1/chat/completions",
                "key": p.map { Prefs.apiKey(for: $0.id) } ?? "",
                "model": p?.model ?? "gpt-4o-mini",
                "modelOptions": {
                    let saved = (p?.models ?? []).filter { !$0.isEmpty }
                    if saved.isEmpty { return [p?.model ?? "gpt-4o-mini"] }
                    var list = saved
                    if let cur = p?.model, !cur.isEmpty, !list.contains(cur) { list.insert(cur, at: 0) }
                    return list
                }(),
            ],
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: st),
              let json = String(data: data, encoding: .utf8) else { return }
        webView?.evaluateJavaScript("window.__setState(\(jsStringLiteral(json)))")
    }

    fileprivate func reportEditorError(_ json: String) {
        webView?.evaluateJavaScript("window.__setFieldError(\(jsStringLiteral(json)))")
    }

    fileprivate func setModelValue(_ v: String) {
        webView?.evaluateJavaScript("window.__setModelValue(\(jsStringLiteral(v)))")
    }

    fileprivate func setModelStatus(_ text: String, ok: Bool) {
        webView?.evaluateJavaScript(
            "window.__setEditorStatus(\(jsStringLiteral(text)), \(ok))")
    }

    fileprivate func setModelOptions(_ list: [String]) {
        guard let data = try? JSONSerialization.data(withJSONObject: list),
              let json = String(data: data, encoding: .utf8) else { return }
        webView?.evaluateJavaScript("window.__setModelOptions(\(json))")
    }

    fileprivate func close() {
        // 与设置窗一致：只隐藏、复用窗口与 WebView，绝不在消息回调的 Swift 并发 Task 里销毁 WKWebView。
        // 销毁 WKWebView 会在主线程任务执行器的 autorelease 池里对 WebKit 内部对象过度释放 → EXC_BAD_ACCESS。
        window?.orderOut(nil)
        let done = onDone
        onDone = nil
        done?()
    }

    // MARK: - 命令处理

    fileprivate func handle(_ body: [String: Any]) {
        guard let cmd = body["cmd"] as? String else { return }
        switch cmd {
        case "closeEditor":
            close()

        case "saveModel":
            guard let p = body["profile"] as? [String: Any],
                  let id = p["id"] as? String,
                  let name = p["name"] as? String,
                  let endpoint = p["endpoint"] as? String,
                  let model = p["model"] as? String else { return }

            var errors: [String: String] = [:]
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
            let apiType = (p["apiType"] as? String) ?? "openai"
            let models = ((p["models"] as? [String]) ?? []).filter { !$0.isEmpty }
            let profile = ModelProfile(id: id, name: name, endpoint: ep, model: model,
                                       models: models, apiType: apiType)
            if let i = list.firstIndex(where: { $0.id == id }) { list[i] = profile } else { list.append(profile) }
            Prefs.modelProfiles = list
            if let key = body["key"] as? String { Prefs.setAPIKey(key, for: id) }
            if Prefs.selectedProfileID == nil { Prefs.selectedProfileID = id }
            Prefs.setProfileEnabled(id, true)
            close()

        case "deleteModel":
            guard let id = body["id"] as? String else { return }
            var list = Prefs.modelProfiles
            list.removeAll { $0.id == id }
            Prefs.modelProfiles = list
            Prefs.setAPIKey("", for: id)
            Prefs.setProfileEnabled(id, false)
            if Prefs.selectedProfileID == id { Prefs.selectedProfileID = list.first?.id }
            close()

        case "testConnection":
            guard let ep = body["endpoint"] as? String,
                  let key = body["key"] as? String,
                  let model = body["model"] as? String else { return }
            testConnection(endpoint: ep, key: key, model: model)

        case "fetchModels":
            guard let ep = body["endpoint"] as? String,
                  let key = body["key"] as? String else { return }
            fetchModels(endpoint: ep, key: key)

        default:
            NSLog("fanginput: 模型窗口收到未知命令 \(cmd)")
        }
    }

    private func testConnection(endpoint: String, key: String, model: String) {
        guard let url = URL(string: endpoint), url.scheme == "https", url.host != nil else {
            reportEditorError("{\"endpoint\":\"端点需是合法的 https 地址\"}")
            setModelStatus("端点需是合法的 https 地址", ok: false)
            return
        }
        guard !key.trimmingCharacters(in: .whitespaces).isEmpty else {
            reportEditorError("{\"key\":\"密钥为空\"}")
            setModelStatus("密钥为空", ok: false)
            return
        }
        ModelNet.testConnection(url: url, key: key, model: model) { result in
            let ok = result.hasPrefix("连接成功")
            if ok { self.reportEditorError("{}") }
            else { self.reportEditorError("{\"endpoint\":\(jsStringLiteral(result))}") }
            self.setModelStatus(result, ok: ok)
        }
    }

    private func fetchModels(endpoint: String, key: String) {
        guard let url = URL(string: endpoint), url.scheme == "https", url.host != nil else {
            reportEditorError("{\"endpoint\":\"端点需是合法的 https 地址\"}")
            return
        }
        ModelNet.fetchModels(url: url, key: key) { result in
            switch result {
            case .success(let models):
                self.setModelOptions(models)
                self.setModelStatus("已拉取 \(models.count) 个模型", ok: true)
            case .failure(let err):
                self.reportEditorError("{\"endpoint\":\(jsStringLiteral(err.localizedDescription))}")
                self.setModelStatus("拉取失败：\(err.localizedDescription)", ok: false)
            }
        }
    }
}

extension ModelEditorWindow: WKNavigationDelegate {
    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { @MainActor in
            self.ready = true
            self.pushEditor()
            if self.pendingShow { self.showWindow() }
        }
    }
}

private final class ModelEditorBridge: NSObject, WKScriptMessageHandler {
    weak var owner: ModelEditorWindow?

    nonisolated func userContentController(_ controller: WKUserContentController,
                                          didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any] else { return }
        Task { @MainActor in owner?.handle(body) }
    }
}
