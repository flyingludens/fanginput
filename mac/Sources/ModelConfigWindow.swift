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
    private var editName: FangField?
    private var editEndpoint: FangField?
    private var editKey: FangField?
    private var editModel: FangField?
    private var editProvider: FangDropdown?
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
        content.widthAnchor.constraint(equalToConstant: 440).isActive = true
        content.heightAnchor.constraint(equalToConstant: 480).isActive = true
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: NSSize(width: 440, height: 480)),
                         styleMask: [.titled, .closable, .resizable],
                         backing: .buffered, defer: false)
        w.title = "模型配置"
        w.appearance = NSAppearance(named: .darkAqua)
        w.backgroundColor = Fang.bg
        w.contentView = content
        w.minSize = NSSize(width: 440, height: 480)
        w.center()
        w.makeKeyAndOrderFront(nil)
        window = w
        reload()
    }

    // MARK: - 构建（列表页）

    private func build() -> NSView {
        let page = NSView()
        page.wantsLayer = true
        page.layer?.backgroundColor = Fang.bg.cgColor

        listStack = NSStackView()
        listStack.orientation = .vertical
        listStack.alignment = .leading
        listStack.spacing = 0
        listStack.translatesAutoresizingMaskIntoConstraints = false
        let listCard = FangUI.groupCardContaining(listStack)

        statusLabel = NSTextField(labelWithString: "")
        statusLabel.font = Fang.font(Fang.Text.sm, Fang.Weight.normal)
        statusLabel.textColor = Fang.inkTertiary
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.isHidden = true

        let listHeader = FangUI.sectionTitle("已配置的模型")
        let column = NSStackView(views: [listHeader, listCard, statusLabel])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = Fang.space24
        column.setCustomSpacing(Fang.space8, after: listHeader)
        column.translatesAutoresizingMaskIntoConstraints = false
        page.addSubview(column)

        let gutter = Fang.frameGutter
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
            let row = FangUI.selectRow(profile.name, tag: tag, selected: false,
                                       target: self, action: #selector(pickRow(_:)))
            row.tag = index
            rows.append(row)
        }
        rows.append(FangUI.navRow("＋ 添加模型", target: self, action: #selector(addProfile)))
        for (i, row) in rows.enumerated() {
            if i > 0 {
                let line = Fang.hairline()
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

    @objc private func pickRow(_ sender: FangRow) {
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

        editName = FangField(secure: false)
        editEndpoint = FangField(secure: false)
        editKey = FangField(secure: true)
        editModel = FangField(secure: false)
        editProvider = FangDropdown(frame: .zero)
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

        let cancelButton = PillButton(title: "取消", target: self, action: #selector(cancelEdit))
        let saveButton = PillButton(title: "保存", target: self, action: #selector(saveProfile), primary: true)
        let testButton = PillButton(title: "测试连接", target: self, action: #selector(testConnection))
        let fetchButton = PillButton(title: "拉取模型", target: self, action: #selector(fetchModels))
        let actions = FangUI.actionsRow([fetchButton, testButton, cancelButton, saveButton])

        // 成熟表单规范：单列表单所有字段统一宽度（PatternFly/Apple 一致性原则）。
        // 统一取 wide(320)：端点 URL 完整显示，其余字段同宽对齐。
        let form = FangUI.groupCard([
            FangUI.fieldRow("提供商", control: editProvider!, width: Fang.fieldWidthWide),
            FangUI.fieldRow("端点", control: editEndpoint!, width: Fang.fieldWidthWide),
            FangUI.fieldRow("密钥", control: editKey!, width: Fang.fieldWidthWide),
            FangUI.fieldRow("模型", control: editModel!, width: Fang.fieldWidthWide),
        ])

        let title = NSTextField(labelWithString: isNew ? "添加模型" : "编辑模型")
        title.font = Fang.font(Fang.Text.lg, Fang.Weight.strong)
        title.textColor = Fang.inkPrimary

        // 按钮组在表单卡之外（Apple：控件与按钮间留 12pt），右对齐，按钮间距 12
        let column = NSStackView(views: [title, form, actions])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = Fang.space12
        column.setCustomSpacing(Fang.space12, after: form)
        column.translatesAutoresizingMaskIntoConstraints = false

        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: NSSize(width: 560, height: 320)),
                            styleMask: [.titled, .closable, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.title = ""
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.backgroundColor = Fang.bg
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        column.translatesAutoresizingMaskIntoConstraints = false
        // 表单卡必须有宽度锚，否则行宽循环依赖会塌到最小值
        form.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true

        // 内容容器：四周 16 内边距，标题不贴角、卡片不顶边
        let container = NSView()
        container.wantsLayer = true
        container.layer?.backgroundColor = Fang.bg.cgColor
        container.translatesAutoresizingMaskIntoConstraints = true
        container.frame = NSRect(origin: .zero, size: NSSize(width: 470, height: 400))
        container.autoresizingMask = [.width, .height]
        container.addSubview(column)
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: container.topAnchor, constant: Fang.space24),
            column.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: Fang.space24),
            column.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -Fang.space24),
        ])

        panel.contentView = container
        panel.setContentSize(NSSize(width: 470, height: column.fittingSize.height + Fang.space24 * 2))
        editPanel = panel

        // 居中于主窗口
        if let main = window, let screen = main.screen ?? NSScreen.main {
            let vf = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: vf.midX - 235, y: vf.midY - 160))
        }
        panel.orderFrontRegardless()
    }

    private func closeEditor() {
        editPanel?.orderOut(nil)
        editPanel = nil
        editName = nil
        editEndpoint = nil
        editKey = nil
        editModel = nil
        editProvider = nil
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

    @objc private func saveProfile() {
        func trimmed(_ box: FangField?) -> String {
            (box?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let name = trimmed(editName)
        let endpoint = trimmed(editEndpoint)
        let model = trimmed(editModel)
        let key = trimmed(editKey)
        guard !name.isEmpty, !endpoint.isEmpty else {
            showStatus("名称和端点不能为空")
            return
        }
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
