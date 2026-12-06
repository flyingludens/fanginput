import Cocoa
import WebKit

/// 设置页（Web 版）：WKWebView 承载官方 @material/web 组件。
///
/// 为什么用 Web 而不是 SwiftUI 手写：
/// macOS 没有 MD 官方实现——Google 只出了桌面设计规范，iOS 库 2021 年归档，
/// Web 库在维护模式。用 SwiftUI/AppKit 手写 MD 只能"接近"（形状、状态层、
/// 动效、浮动标签都是自己仿的），永远拿不到官方组件的真实观感。
/// 唯一能拿到"真正的 MD"的路，是让官方 web component 自己渲染。
///
/// 边界：只有设置窗口（独立 `--settings` 进程）用 WebView。
/// 输入法本体（候选窗/润色浮层/输入控制器）必须保持原生 AppKit——
/// WKWebView/NSHostingView 在 IMKServer 进程里会把 controller 创建搞死。
@MainActor
final class SettingsWebView: NSObject {
    static let shared = SettingsWebView()

    private var window: NSWindow?
    private var webView: WKWebView?
    /// 强引用消息桥（不用 objc_setAssociatedObject，避免与 WebKit 双保留→过度释放）
    private var bridge: Bridge?
    private var ready = false
    /// 页面 didFinish（资源加载完）发生的标记：决定 present 时是立刻显示还是等加载完。
    private var pageLoaded = false
    /// 已请求显示、但页面还没就绪：didFinish/pushState 完成后补显示，避免空白窗。
    private var pendingShow = false
    /// 跨进程“唤起设置”通知的观察者。
    private var showObserver: NSObjectProtocol?
    /// 输入法识别到新应用时的观察者（刷新懒加载列表）。
    private var appsObserver: NSObjectProtocol?
    /// 正在跑的版本检查请求。页面点「取消」或窗口关掉时取消它。
    private var updateCheckTask: URLSessionDataTask?
    /// 版本检查的世代号：取消/重开都推进一格，过期回调据此丢弃。
    private var updateCheckGeneration = 0
    /// 最近一次查到的发布信息（带资产）。「下载并安装」用它，不接受页面传来的 URL。
    private var pendingRelease: UpdateCheck.Release?
    /// 正在下载的更新任务；点「取消」或关窗时取消它。
    private var updateStageTask: SelfUpdater.StagedTask?
    /// 下载并校验完、等用户核对指纹后确认安装的那一份。
    private var stagedUpdate: SelfUpdater.Staged?

    /// 预热：进程一启动就建好隐藏窗口并开始加载（不显示），登记单实例并监听唤起通知。
    /// 之后每次“打开设置”只是让它把窗口显示出来，不再重复冷启动与加载。
    func prewarm() {
        registerShowObserver()
        registerAppsObserver()
        SettingsInstance.registerCurrent()
        buildWindow()
        ModelEditorWindow.shared.prewarm()
    }

    /// 请求显示设置窗口：页面没好就记下 pendingShow，等 pushState 完成再显示。
    func present() {
        if window == nil { buildWindow() }
        pendingShow = true
        if pageLoaded { pushState { [weak self] in self?.showWindow() } }
    }

    private func showWindow() {
        pendingShow = false
        // macOS 14 起 NSApp.activate(ignoringOtherApps:) 不再保证抢到焦点，
        // 用 NSRunningApplication 的激活接口，再 makeKeyAndOrderFront 落到这个窗口。
        NSRunningApplication.current.activate(options: [.activateAllWindows])
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func registerShowObserver() {
        guard showObserver == nil else { return }
        showObserver = DistributedNotificationCenter.default.addObserver(
            forName: SettingsInstance.showNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.present() }
        }
    }

    private func registerAppsObserver() {
        guard appsObserver == nil else { return }
        appsObserver = DistributedNotificationCenter.default.addObserver(
            forName: AppSwitch.appsChanged, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    private func buildWindow() {
        let cfg = WKWebViewConfiguration()
        // 允许本地 file:// 页面加载同目录的 js/css
        cfg.preferences.setValue(true, forKey: "allowFileAccessFromFileURLs")
        cfg.setValue(true, forKey: "allowUniversalAccessFromFileURLs")

        let bridge = Bridge()
        bridge.owner = self
        cfg.userContentController.add(bridge, name: "dsh")
        self.bridge = bridge

        let web = WKWebView(frame: .zero, configuration: cfg)
        web.setValue(false, forKey: "drawsBackground")   // 透明底，窗口底色透上来
        web.navigationDelegate = self
        webView = web

        let size = AppKitTheme.Metrics.settingsWindowInit
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                         styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.title = "小方输入法"
        w.appearance = NSAppearance(named: .darkAqua)
        w.backgroundColor = Md.Color.surface
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isMovableByWindowBackground = true
        w.standardWindowButton(.closeButton)?.isHidden = true
        w.standardWindowButton(.miniaturizeButton)?.isHidden = true
        w.standardWindowButton(.zoomButton)?.isHidden = true
        w.minSize = AppKitTheme.Metrics.settingsWindowMin
        w.contentView = web
        w.center()
        // 不在这里 makeKeyAndOrderFront：先建好隐藏窗口把页面加载起来，
        // 等 present()/didFinish 后再显示，避免“窗口先出来、内容后到”的空白期。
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
        // 允许读取目录内的 js/css
        web.loadFileURL(index, allowingReadAccessTo: dir)
    }

    /// 页面脚本就绪后推初始状态
    fileprivate func pushState(_ completion: (() -> Void)? = nil) {
        ready = true
        // Prefs 在主线程一次性读好（与 UI 写同一线程，避免竞态）；词典行是文件 IO，挪到后台，
        // 不阻塞首帧；注入完成后再回调（用于“页面就绪后再显示窗口”）。
        let themeColor = Prefs.themeColor
        let prefs: [String: Any] = [
            "asciiPunct": Prefs.asciiPunct,
            "polishEnabled": Prefs.polishEnabled,
            "fuzzyPinyin": Prefs.fuzzyPinyin,
            "animations": Prefs.animationsEnabled,
        ]
        // 带上已保存的模型列表：外层列表按提供商展开这些模型，
        // 只给 model 一个值的话，拉取到的 13 个模型在列表里只剩当前那一个。
        let profiles = Prefs.modelProfiles.map { p -> [String: Any] in
            let saved = (p.models ?? []).filter { !$0.isEmpty }
            var models = saved
            if !p.model.isEmpty && !models.contains(p.model) { models.insert(p.model, at: 0) }
            // 每个模型带上自己的启用状态：列表一行一个模型、一行一个开关，
            // 开关管的是「这个模型可用」，与「这条配置整体是否启用」是两件事。
            let modelRows = models.map { m -> [String: Any] in
                ["model": m, "enabled": Prefs.isModelEnabled(p.id, m)]
            }
            return ["id": p.id, "name": p.name, "model": p.model,
                    "models": models, "modelRows": modelRows, "apiType": p.resolvedApiType]
        }
        let selectedID = Prefs.selectedProfileID as Any
        let disabledIDs = Array(Prefs.disabledProfileIDs)
        let englishSwitchKey = Prefs.englishSwitchKey
        let autoAppSwitchEnabled = Prefs.autoAppSwitchEnabled
        let knownApps = Prefs.knownApps.map { bundle, name -> [String: Any] in
            ["bundle": bundle, "name": name, "mode": Prefs.appMode(for: bundle)]
        }.sorted { ($0["name"] as? String ?? "") < ($1["name"] as? String ?? "") }
        let contextLength = Prefs.contextLength
        let appVersion = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.1"
        // 当前包的签名：给关于页显示，也给「确认安装」时和新包并排比对
        let appSignature = (try? SelfUpdater.signature(of: Bundle.main.bundleURL)) ?? .adhoc

        DispatchQueue.global(qos: .userInitiated).async {
            let dicts = self.dictionaryRows()
            let payload: [String: Any] = [
                "themeColor": themeColor,
                "prefs": prefs,
                "profiles": profiles,
                "selectedProfileID": selectedID,
                "disabledProfileIDs": disabledIDs,
                "englishSwitchKey": englishSwitchKey,
                "autoAppSwitchEnabled": autoAppSwitchEnabled,
                "knownApps": knownApps,
                "contextLength": contextLength,
                "appVersion": appVersion,
                "appSignature": [
                    "authority": appSignature.authority ?? "ad-hoc（无证书）",
                    "fingerprint": appSignature.fingerprint ?? "",
                    "short": appSignature.shortFingerprint ?? "ad-hoc",
                ],
                "dicts": dicts,
            ]
            guard let data = try? JSONSerialization.data(withJSONObject: payload),
                  let json = String(data: data, encoding: .utf8) else {
                DispatchQueue.main.async { completion?() }
                return
            }
            DispatchQueue.main.async {
                self.webView?.evaluateJavaScript("window.__setState(\(jsStringLiteral(json)))") { _, _ in
                    completion?()
                }
            }
        }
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
    /// 打开独立的模型配置窗口（不是设置页内弹窗）
    fileprivate func openEditor(profile: ModelProfile?) {
        ModelEditorWindow.shared.present(profile: profile) { [weak self] in
            self?.refresh()
        }
    }

    /// 校验失败时把错误写回字段（不插额外行）
    fileprivate func reportEditorError(_ json: String) {
        webView?.evaluateJavaScript("window.__setFieldError(\(jsStringLiteral(json)))")
    }

    /// 取消在下载/校验的安装任务，并丢弃已经备好的包。
    private func cancelInstall() {
        updateStageTask?.cancel()
        updateStageTask = nil
        if let staged = stagedUpdate {
            try? FileManager.default.removeItem(at: staged.workDir)
            stagedUpdate = nil
        }
    }

    /// 阶段 → 页面 payload。下载阶段带进度，页面据此显示百分比。
    private static func payload(for status: SelfUpdater.Status, version: String) -> [String: Any] {
        switch status {
        case .downloading(let fraction, let received, let total):
            return ["phase": "downloading", "version": version,
                    "fraction": fraction, "received": received, "total": total]
        case .verifying:
            return ["phase": "verifying", "version": version]
        case .installing:
            return ["phase": "installing", "version": version]
        }
    }

    /// 把安装阶段推给页面（下载中 / 校验中 / 已安装 / 失败）。
    private func pushUpdatePhase(_ payload: [String: Any]) {
        webView?.evaluateJavaScript("window.__setUpdateState(\(jsJSON(payload)))")
    }

    /// 取消在跑的版本检查，并让已排队的回调失效。
    private func cancelUpdateCheck() {
        updateCheckGeneration += 1
        updateCheckTask?.cancel()
        updateCheckTask = nil
    }

    /// 处理来自页面的命令
    fileprivate func handle(_ body: [String: Any]) {
        guard let cmd = body["cmd"] as? String else { return }
        switch cmd {
        case "close":
            // 只隐藏、不销毁：进程与 WKWebView 留着，下次打开直接复用（不再冷启动/重新加载）。
            cancelUpdateCheck()
            cancelInstall()
            window?.orderOut(nil)
            pendingShow = false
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
        case "openURL":
            if let str = body["url"] as? String, let u = URL(string: str), u.scheme == "https" {
                NSWorkspace.shared.open(u)
            }
        case "checkUpdate":
            // 版本检查：结果回推给关于页，页面据此显示「已是最新」或「有新版本」。
            // 上一次还没回来就再点一次：取消旧任务，旧回调按世代号丢弃，页面只认最后一次。
            cancelUpdateCheck()            // 顺带推进世代号，旧回调就此失效
            let generation = updateCheckGeneration
            let local = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.0"
            updateCheckTask = UpdateCheck.check { [weak self] result in
                guard let self, generation == self.updateCheckGeneration else { return }
                self.updateCheckTask = nil
                let payload: [String: Any]
                switch result {
                case .success(let rel):
                    self.pendingRelease = rel
                    // 有安装包且安装目录可写才给「下载并安装」；否则退回发布页
                    payload = ["local": local, "remote": rel.version,
                               "newer": UpdateCheck.isNewer(rel.version, than: local),
                               "url": rel.pageURL.absoluteString,
                               "canInstall": rel.installable != nil && SelfUpdater.canInstall()]
                case .failure(let err):
                    self.pendingRelease = nil
                    payload = ["local": local, "error": err.errorDescription ?? "检查失败"]
                }
                self.webView?.evaluateJavaScript(
                    "window.__setUpdateState(\(self.jsJSON(payload)))")
            }
        case "installUpdate":
            // 应用内安装：下载 → 校验 → 写助手 → 退出。页面上只报阶段，不做别的。
            guard let release = pendingRelease, let asset = release.installable else {
                pushUpdatePhase(["phase": "error", "error": "这个版本没有可下载的安装包"])
                return
            }
            guard SelfUpdater.canInstall() else {
                pushUpdatePhase(["phase": "error",
                                 "error": SelfUpdater.Failure.notWritable(SelfUpdater.installDir.path)
                                     .errorDescription ?? "安装位置不可写"])
                return
            }
            cancelInstall()
            updateStageTask = SelfUpdater.stage(
                version: release.version, asset: asset,
                status: { [weak self] status in
                    self?.pushUpdatePhase(Self.payload(for: status, version: release.version))
                }) { [weak self] result in
                    guard let self else { return }
                    self.updateStageTask = nil
                    switch result {
                    case .failure(let err):
                        self.pushUpdatePhase(["phase": "error",
                                              "error": err.errorDescription ?? "安装失败"])
                    case .success(let staged):
                        // 先不装：把新包与当前包的签名指纹并排给页面，用户核对后再点「确认安装」。
                        // 这是「让人验证指纹」的那一步，不是多余的确认。
                        self.stagedUpdate = staged
                        self.pushUpdatePhase([
                            "phase": "ready",
                            "version": staged.version,
                            "fingerprint": staged.signature.fingerprint ?? "",
                            "short": staged.signature.shortFingerprint ?? "ad-hoc",
                            "authority": staged.signature.authority ?? "ad-hoc（无证书）",
                            "currentShort": staged.previousSignature.shortFingerprint ?? "ad-hoc",
                            "currentFingerprint": staged.previousSignature.fingerprint ?? "",
                            "currentAuthority": staged.previousSignature.authority ?? "ad-hoc（无证书）",
                        ])
                    }
                }
        case "confirmInstall":
            // 用户在「ready」态核对过指纹，点确认才真正安装
            guard let staged = stagedUpdate else {
                pushUpdatePhase(["phase": "error", "error": "没有待安装的包"])
                return
            }
            stagedUpdate = nil
            // 系统级安装（/Library）会在这里弹出管理员授权，文案先说清楚，别让人以为卡住了
            let authorized = SelfUpdater.needsAuthorization
            pushUpdatePhase(["phase": "installing", "version": staged.version,
                             "authorizing": authorized])
            SelfUpdater.install(staged) { [weak self] result in
                guard let self else { return }
                switch result {
                case .success:
                    self.pushUpdatePhase(["phase": "installed", "version": staged.version])
                    // 系统级那份由 root 复制，本进程与输入法进程还在跑旧代码：
                    // 结束它们，让系统按新包重启（这步不需要 root）
                    if authorized {
                        SelfUpdater.restartRunningInputMethod()
                    }
                    // 助手在等本进程退出；给页面一点时间把「已安装」画出来
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { NSApp.terminate(nil) }
                case .failure(let err):
                    try? FileManager.default.removeItem(at: staged.workDir)
                    self.pushUpdatePhase(["phase": "error",
                                          "error": err.errorDescription ?? "安装失败"])
                }
            }
        case "cancelInstall":
            // 页面点「取消」：停掉下载、清临时目录，不回推状态（页面自己已经复位）
            cancelInstall()
        case "cancelUpdateCheck":
            // 页面点「取消」：停掉请求，不回推任何状态（页面自己已经把「检查中」清掉）
            cancelUpdateCheck()
        case "setSwitchKey":
            if let value = body["value"] as? String { Prefs.englishSwitchKey = value }
        case "setAutoAppSwitch":
            if let value = body["value"] as? Bool { Prefs.autoAppSwitchEnabled = value }
        case "setAppMode":
            guard let bundle = body["bundle"] as? String,
                  let value = body["value"] as? String else { return }
            Prefs.setAppMode(bundleID: bundle, mode: value)
        case "setContextLength":
            if let n = body["value"] as? Int { Prefs.contextLength = n }
        case "setThemeColor":
            // 主题色只在设置进程里持久化；输入法本体（候选条）在下次读取时按新值取强调色。
            if let hex = body["hex"] as? String { Prefs.themeColor = hex }
        case "selectModel":
            if let id = body["id"] as? String { Prefs.selectedProfileID = id }
        case "selectModelValue":
            // 顶部「当前模型」下拉选中某个模型：设定该配置的当前模型，并选中这条配置。
            guard let id = body["id"] as? String, let model = body["model"] as? String else { return }
            var list = Prefs.modelProfiles
            guard let i = list.firstIndex(where: { $0.id == id }) else { return }
            list[i].model = model
            Prefs.modelProfiles = list
            Prefs.selectedProfileID = id
            refresh()
        case "toggleModel":
            guard let id = body["id"] as? String, let v = body["value"] as? Bool else { return }
            Prefs.setProfileEnabled(id, v)
            refresh()
        case "toggleModelValue":
            // 列表一行一个模型：按「配置 id + 模型名」记开关
            guard let id = body["id"] as? String,
                  let model = body["model"] as? String,
                  let v = body["value"] as? Bool else { return }
            Prefs.setModelEnabled(id, model, v)
            refresh()
        case "newModel":
            openEditor(profile: nil)
        case "editModel":
            guard let id = body["id"] as? String,
                  let p = Prefs.modelProfiles.first(where: { $0.id == id }) else { return }
            openEditor(profile: p)
        case "closeEditor":
            refresh()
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
            DictImporter.importPanel()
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
            // 校验：错误写回对应字段（MD 行为——错误显示在字段内，不改变布局）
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
            // 模型列表就是编辑器里那一份——它来自拉取结果，拉取时已经只留文本模型，
            // 这里不再重复过滤。
            let models = ((p["models"] as? [String]) ?? []).filter { !$0.isEmpty }
            let profile = ModelProfile(id: id, name: name, endpoint: endpoint, model: model,
                                       models: models, apiType: apiType)
            if let i = list.firstIndex(where: { $0.id == id }) { list[i] = profile } else { list.append(profile) }
            Prefs.modelProfiles = list
            if let key = body["key"] as? String { Prefs.setAPIKey(key, for: id) }
            if Prefs.selectedProfileID == nil { Prefs.selectedProfileID = id }
            Prefs.setProfileEnabled(id, true)
            refresh()
        case "deleteModel":
            guard let id = body["id"] as? String else { return }
            var list = Prefs.modelProfiles
            list.removeAll { $0.id == id }
            Prefs.modelProfiles = list
            Prefs.setAPIKey("", for: id)
            Prefs.setProfileEnabled(id, false)
            if Prefs.selectedProfileID == id { Prefs.selectedProfileID = list.first?.id }
            refresh()
        default:
            NSLog("fanginput: 未知命令 \(cmd)")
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
            case .success(let models):
                self.webView?.evaluateJavaScript(
                    "window.__setModelOptions(\(self.jsJSON(models)))")
            case .failure(let err):
                self.reportEditorError("{\"endpoint\":\(self.jsEscape(err.localizedDescription))}")
            }
        }
    }

    private func jsJSON(_ value: Any) -> String {
        guard let d = try? JSONSerialization.data(withJSONObject: value),
              let s = String(data: d, encoding: .utf8) else { return "[]" }
        return s
    }

    private func jsEscape(_ s: String) -> String {
        guard let d = try? JSONSerialization.data(withJSONObject: [s]),
              let a = String(data: d, encoding: .utf8) else { return "\"\"" }
        return String(a.dropFirst().dropLast())
    }
}

extension SettingsWebView: WKNavigationDelegate {
    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { @MainActor in
            self.pageLoaded = true
            // 先把状态推进页面，注入完成后再显示窗口——这样窗口出现时已经是填好的内容。
            self.pushState {
                if self.pendingShow { self.showWindow() }
            }
        }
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
func jsStringLiteral(_ s: String) -> String {
    guard let data = try? JSONSerialization.data(withJSONObject: [s]),
          let arr = String(data: data, encoding: .utf8) else { return "\"\"" }
    // arr 形如 ["..."], 取中间那段
    return String(arr.dropFirst().dropLast())
}
