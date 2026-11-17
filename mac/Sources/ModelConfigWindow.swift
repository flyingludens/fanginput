import Cocoa

/// 模型配置页（独立窗口）：列表是主体；点某一行或「添加模型」弹出编辑弹窗（模态卡片），
/// 保存/取消后回到列表。编辑表单不常驻——没有编辑动作时页面只有列表。
@MainActor
final class ModelConfigWindow: NSObject {
    static let shared = ModelConfigWindow()

    private var window: NSWindow?
    private var listStack: NSStackView!
    private var statusLabel: NSTextField!
    /// 编辑弹窗及其控件（弹窗打开期间持有）
    private var editPanel: NSPanel?
    private var editName: M3TextField?
    private var editEndpoint: M3TextField?
    private var editKey: M3TextField?
    private var editModel: M3TextField?
    private var editProvider: M3Dropdown?
    private var editError: NSTextField?
    private var editingID: String?
    private var isNew = false

    func present() {
        if let w = window {
            w.makeKeyAndOrderFront(nil)
            reload()
            return
        }
        let content = build()
        content.translatesAutoresizingMaskIntoConstraints = false
        content.widthAnchor.constraint(equalToConstant: FangStyle.Metric.configWindowInit.width).isActive = true
        content.heightAnchor.constraint(equalToConstant: FangStyle.Metric.configWindowInit.height).isActive = true
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: FangStyle.Metric.configWindowInit),
                         styleMask: [.titled, .closable, .resizable],
                         backing: .buffered, defer: false)
        w.title = "模型配置"
        w.appearance = NSAppearance(named: .darkAqua)
        w.backgroundColor = M3.Color.surface
        w.contentView = content
        w.minSize = FangStyle.Metric.configWindowMin
        w.center()
        w.makeKeyAndOrderFront(nil)
        window = w
        reload()
    }

    // MARK: - 构建（列表页）

    private func build() -> NSView {
        let page = NSView()
        page.wantsLayer = true
        page.layer?.backgroundColor = M3.Color.surface.cgColor

        listStack = NSStackView()
        listStack.orientation = .vertical
        listStack.alignment = .leading
        listStack.spacing = 0
        listStack.translatesAutoresizingMaskIntoConstraints = false
        let listCard = M3UI.groupCardContaining(listStack)

        statusLabel = NSTextField(labelWithString: "")
        statusLabel.font = FangStyle.font(M3.Typescale.bodySmall)
        statusLabel.textColor = M3.Color.onSurfaceVariant
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.isHidden = true

        let listHeader = M3UI.sectionTitle("已配置的模型")
        let column = NSStackView(views: [listHeader, listCard, statusLabel])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = FangStyle.Metric.spacing24
        column.setCustomSpacing(FangStyle.Metric.spacing8, after: listHeader)
        column.translatesAutoresizingMaskIntoConstraints = false
        page.addSubview(column)

        let gutter = FangStyle.Metric.spacing24
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: page.topAnchor, constant: gutter),
            column.leadingAnchor.constraint(equalTo: page.leadingAnchor, constant: gutter),
            column.trailingAnchor.constraint(equalTo: page.trailingAnchor, constant: -gutter),
            column.bottomAnchor.constraint(equalTo: page.bottomAnchor, constant: -gutter),
            listCard.widthAnchor.constraint(equalTo: column.widthAnchor),
            statusLabel.widthAnchor.constraint(equalTo: column.widthAnchor),
        ])
        return page
    }

    // MARK: - 列表

    private func rebuildList() {
        listStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let list = Prefs.modelProfiles
        var rows: [NSView] = []
        for (index, profile) in list.enumerated() {
            let tag = profile.id == Prefs.selectedProfileID ? "默认" : ""
            let row = M3UI.selectRow(profile.name, tag: tag, selected: false,
                                       target: self, action: #selector(pickRow(_:)))
            row.tag = index
            rows.append(row)
        }
        rows.append(M3UI.listRow("＋ 添加模型", chevron: true, target: self, action: #selector(addProfile)))
        for (i, row) in rows.enumerated() {
            if i > 0 {
                let line = M3UI.hairline()
                listStack.addArrangedSubview(line)
                line.widthAnchor.constraint(equalTo: listStack.widthAnchor).isActive = true
            }
            listStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: listStack.widthAnchor).isActive = true
        }
    }

    private func reload() {
        rebuildList()
    }

    private func showStatus(_ text: String) {
        statusLabel.isHidden = false
        statusLabel.stringValue = text
    }

    @objc private func pickRow(_ sender: M3ListRow) {
        let list = Prefs.modelProfiles
        guard sender.tag >= 0, sender.tag < list.count else { return }
        openEditor(profileID: list[sender.tag].id)
    }

    @objc private func addProfile() {
        openEditor(profileID: nil)
    }

    /// 调试入口：--model-config-edit 直接打开编辑弹窗
    func presentEditorForDebug() {
        present()
        openEditor(profileID: nil)
    }

    // MARK: - 编辑弹窗（模态卡片）

    private func openEditor(profileID: String?) {
        guard editPanel == nil else { return }
        editingID = profileID
        isNew = profileID == nil

        editName = M3TextField(placeholder: "名称")
        editEndpoint = M3TextField(placeholder: "https://…/chat/completions")
        editKey = M3TextField(placeholder: "API Key", secure: true)
        editModel = M3TextField(placeholder: "gpt-4o-mini")
        editProvider = M3Dropdown(frame: .zero)
        editProvider?.items = ["OpenAI 兼容", "自定义"]
        editProvider?.selectedIndex = 0
        editProvider?.onSelect = { [weak self] idx in self?.applyPreset(idx) }

        if let id = profileID, let profile = Prefs.modelProfiles.first(where: { $0.id == id }) {
            editName?.stringValue = profile.name
            editEndpoint?.stringValue = profile.endpoint
            editKey?.stringValue = Prefs.apiKey(for: profile.id)
            editModel?.stringValue = profile.model
        } else {
            applyPreset(0)
        }

        let cancelButton = M3Button(title: "取消", variant: .text, target: self, action: #selector(cancelEdit))
        let saveButton = M3Button(title: "保存", variant: .filled, target: self, action: #selector(saveProfile))
        let testButton = M3Button(title: "测试连接", variant: .outlined, target: self, action: #selector(testConnection))
        let fetchButton = M3Button(title: "拉取模型", variant: .outlined, target: self, action: #selector(fetchModels))
        let actions = M3UI.actionsRow([fetchButton, testButton, cancelButton, saveButton])

        // 成熟表单规范：单列表单所有字段统一宽度（PatternFly/Apple 一致性原则）。
        // 统一取 wide(320)：端点 URL 完整显示，其余字段同宽对齐。
        let form = M3UI.groupCard([
            M3UI.fieldRow("提供商", control: editProvider!),
            M3UI.fieldRow("端点", control: editEndpoint!),
            M3UI.fieldRow("密钥", control: editKey!),
            M3UI.fieldRow("模型", control: editModel!),
        ])

        // 内联错误：固定占位（用 visibility 而非隐藏），出现时不把按钮往下挤，避免鼠标点空
        let error = NSTextField(labelWithString: "")
        error.font = FangStyle.font(M3.Typescale.bodySmall)
        error.textColor = M3.Color.error
        error.lineBreakMode = .byTruncatingTail
        error.translatesAutoresizingMaskIntoConstraints = false
        error.isHidden = true
        editError = error

        // 标题进窗口标题栏，不占内容区（规范：对话框用标题栏命名，内容区只放字段）
        // 按钮组在表单卡之外（Apple：控件与按钮间留 12pt），右对齐，按钮间距 12
        let column = NSStackView(views: [form, error, actions])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = FangStyle.Metric.spacing12
        column.setCustomSpacing(FangStyle.Metric.spacing12, after: form)
        column.setCustomSpacing(FangStyle.Metric.spacing12, after: error)
        column.translatesAutoresizingMaskIntoConstraints = false
        error.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true

        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: NSSize(width: FangStyle.Metric.editorPanelWidth, height: FangStyle.Metric.editorPanelMinHeight)),
                            styleMask: [.titled, .closable],
                            backing: .buffered, defer: false)
        panel.title = isNew ? "添加模型" : "编辑模型"
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.backgroundColor = M3.Color.surface
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        column.translatesAutoresizingMaskIntoConstraints = false
        // 表单卡必须有宽度锚，否则行宽循环依赖会塌到最小值
        form.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true

        // 内容容器：四周 16 内边距，标题不贴角、卡片不顶边
        // 用能响应 Esc 的容器：Esc 走 cancelOperation，等价于「取消」
        let container = EscClosingView()
        container.onCancel = { [weak self] in self?.cancelEdit() }
        container.wantsLayer = true
        container.layer?.backgroundColor = M3.Color.surface.cgColor
        container.translatesAutoresizingMaskIntoConstraints = true
        container.frame = NSRect(origin: .zero, size: NSSize(width: FangStyle.Metric.editorPanelWidth, height: 400))
        container.autoresizingMask = [.width, .height]
        container.addSubview(column)
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: container.topAnchor, constant: FangStyle.Metric.spacing24),
            column.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: FangStyle.Metric.spacing24),
            column.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -FangStyle.Metric.spacing24),
        ])

        panel.contentView = container
        panel.setContentSize(NSSize(width: FangStyle.Metric.editorPanelWidth, height: column.fittingSize.height + FangStyle.Metric.spacing24 * 2))
        editPanel = panel

        // 居中于主窗口
        if let main = window, let screen = main.screen ?? NSScreen.main {
            let vf = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: vf.midX - FangStyle.Metric.editorPanelWidth / 2, y: vf.midY - 160))
        }
        // 打开即获得焦点：面板成 key window，首字段（名称）进编辑态，用户可立即打字
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        if let first = editName { panel.makeFirstResponder(first.field) }
    }

    private func closeEditor() {
        editPanel?.orderOut(nil)
        editPanel = nil
        editName = nil
        editEndpoint = nil
        editKey = nil
        editModel = nil
        editProvider = nil
        editError = nil
        reload()
    }

    private func applyPreset(_ index: Int) {
        guard index == 0 else { return }  // 0 = OpenAI 兼容
        if editEndpoint?.stringValue.trimmingCharacters(in: .whitespaces).isEmpty == true {
            editEndpoint?.stringValue = "https://api.openai.com/v1/chat/completions"
        }
        if editModel?.stringValue.trimmingCharacters(in: .whitespaces).isEmpty == true {
            editModel?.stringValue = "gpt-4o-mini"
        }
        if editName?.stringValue.trimmingCharacters(in: .whitespaces).isEmpty == true {
            editName?.stringValue = editModel?.stringValue ?? ""
        }
    }

    @objc private func cancelEdit() { closeEditor() }

    /// 弹窗内错误：显示一行红字并把焦点移到出错字段（若给了就是它）
    private func showEditorError(_ text: String, focus: M3TextField?) {
        editError?.stringValue = text
        editError?.isHidden = false
        if let focus, let panel = editPanel {
            panel.makeFirstResponder(focus.field)
        }
    }

    private func hideEditorError() {
        editError?.isHidden = true
        editError?.stringValue = ""
    }

    @objc private func saveProfile() {
        func trimmed(_ box: M3TextField?) -> String {
            (box?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let name = trimmed(editName)
        let endpoint = trimmed(editEndpoint)
        let model = trimmed(editModel)
        let key = trimmed(editKey)
        // 提交时校验：哪个先空就聚焦哪个（规范：move focus to the first invalid field），
        // 错误显示在弹窗内、不靠列表页那行看不见的 status
        if name.isEmpty {
            showEditorError("请填写名称", focus: editName)
            return
        }
        if endpoint.isEmpty {
            showEditorError("请填写端点", focus: editEndpoint)
            return
        }
        hideEditorError()
        var list = Prefs.modelProfiles
        let id = editingID ?? UUID().uuidString
        let profile = ModelProfile(id: id, name: name, endpoint: endpoint,
                                   model: model.isEmpty ? "gpt-4o-mini" : model)
        if let idx = list.firstIndex(where: { $0.id == id }) {
            list[idx] = profile
        } else {
            list.append(profile)
        }
        Prefs.modelProfiles = list
        Prefs.setAPIKey(key, for: id)
        if Prefs.selectedProfileID == nil { Prefs.selectedProfileID = id }
        editingID = nil
        isNew = false
        closeEditor()
        showStatus("已保存")
    }

    @objc private func deleteProfile() {
        guard !isNew, let id = editingID else { return }
        var list = Prefs.modelProfiles
        list.removeAll { $0.id == id }
        Prefs.modelProfiles = list
        Prefs.setAPIKey("", for: id)
        if Prefs.selectedProfileID == id { Prefs.selectedProfileID = list.first?.id }
        closeEditor()
        showStatus("已删除")
    }

    @objc private func setCurrent() {
        guard !isNew, let id = editingID else { return }
        Prefs.selectedProfileID = id
        closeEditor()
        showStatus("已设为默认模型")
    }

    // MARK: - 连接测试 / 拉取模型

    private func endpointURL() -> URL? {
        let raw = (editEndpoint?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: raw), url.scheme == "https", url.host != nil else { return nil }
        return url
    }

    @objc private func testConnection() {
        guard let url = endpointURL() else { showStatus("端点是空的或不是合法 https"); return }
        let key = (editKey?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { showStatus("密钥为空"); return }
        let model = (editModel?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !model.isEmpty else { showStatus("模型为空"); return }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 10
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        let body: [String: Any] = [
            "model": model,
            "messages": [["role": "user", "content": "ping"]],
            "max_tokens": 1,
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        showStatus("测试中…")
        let started = Date()
        URLSession.shared.dataTask(with: req) { [weak self] _, response, error in
            let ms = Int(Date().timeIntervalSince(started) * 1000)
            DispatchQueue.main.async {
                if let error {
                    self?.showStatus("连接失败：\(error.localizedDescription)")
                } else if let code = (response as? HTTPURLResponse)?.statusCode {
                    self?.showStatus((200 ..< 300).contains(code)
                                     ? "连接成功 · \(ms)ms"
                                     : "连接失败：HTTP \(code)")
                } else {
                    self?.showStatus("连接失败")
                }
            }
        }.resume()
    }

    @objc private func fetchModels() {
        guard let url = endpointURL() else { showStatus("端点是空的或不是合法 https"); return }
        let key = (editKey?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { showStatus("密钥为空"); return }
        var base = url.absoluteString
        if let range = base.range(of: "/chat/completions") {
            base = String(base[..<range.lowerBound])
        }
        guard let modelsURL = URL(string: base + "/models") else { showStatus("无法推导 /models 地址"); return }

        var req = URLRequest(url: modelsURL)
        req.timeoutInterval = 10
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        showStatus("拉取模型列表…")
        URLSession.shared.dataTask(with: req) { [weak self] data, response, error in
            DispatchQueue.main.async {
                guard let self else { return }
                if let error {
                    self.showStatus("拉取失败：\(error.localizedDescription)")
                    return
                }
                if let code = (response as? HTTPURLResponse)?.statusCode, !(200 ..< 300).contains(code) {
                    self.showStatus("拉取失败：HTTP \(code)")
                    return
                }
                guard let data,
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let list = obj["data"] as? [[String: Any]] else {
                    self.showStatus("拉取失败：返回格式不认识")
                    return
                }
                let ids = list.compactMap { $0["id"] as? String }
                guard let first = ids.first else {
                    self.showStatus("没有取到模型")
                    return
                }
                self.editModel?.stringValue = first
                if (self.editName?.stringValue ?? "").trimmingCharacters(in: .whitespaces).isEmpty {
                    self.editName?.stringValue = first
                }
                self.showStatus("取到 \(ids.count) 个模型，已填入第一个（可手动改）")
            }
        }.resume()
    }
}

/// 编辑弹窗的内容容器：接管 Esc（cancelOperation）触发取消，其余键交回默认链。
/// 不这么做的话，NSPanel 没挂 cancel action，Esc 不会关闭窗口。
private final class EscClosingView: NSView {
    var onCancel: (() -> Void)?
    override func cancelOperation(_ sender: Any?) { onCancel?() }
}
