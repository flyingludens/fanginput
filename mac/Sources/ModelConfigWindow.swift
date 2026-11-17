import Cocoa

/// 模型配置页（独立窗口）：新增 / 编辑 / 删除模型配置。
/// 端点与密钥只在这一页出现——设置主页只显示当前选中的模型。
@MainActor
final class ModelConfigWindow: NSObject {
    static let shared = ModelConfigWindow()

    private var window: NSWindow?
    private var profileDropdown: FangDropdown!
    private var nameBox: FangField!
    private var endpointBox: FangField!
    private var keyBox: FangField!
    private var modelBox: FangField!
    private var statusLabel: NSTextField!
    /// 正在编辑的配置 id；isNew 表示这条还没保存
    private var editingID: String?
    private var isNew = false

    func present() {
        if let w = window {
            w.makeKeyAndOrderFront(nil)
            reload()
            return
        }
        let content = build()
        let width = Fang.modelConfigWindowWidth
        let scroll = FangUI.scrollView(document: content)
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 400),
                         styleMask: [.titled, .closable, .resizable],
                         backing: .buffered, defer: false)
        w.title = "模型配置"
        w.appearance = NSAppearance(named: .darkAqua)
        w.backgroundColor = Fang.bg
        w.contentView = scroll
        scroll.layoutSubtreeIfNeeded()
        let needed = content.fittingSize.height
        let screenH = (w.screen ?? NSScreen.main)?.visibleFrame.height ?? 900
        let height = min(max(needed, Fang.space24 * 6), screenH - 160)
        w.setContentSize(NSSize(width: width, height: height))
        w.minSize = NSSize(width: width, height: Fang.space24 * 6)
        w.center()
        w.makeKeyAndOrderFront(nil)
        window = w
        reload()
    }

    // MARK: - 构建

    private func build() -> NSView {
        let page = NSView()
        page.wantsLayer = true
        page.layer?.backgroundColor = Fang.bg.cgColor

        // 配置选择行：下拉（自绘）+ 新增 / 删除
        profileDropdown = FangDropdown(frame: .zero)
        profileDropdown.translatesAutoresizingMaskIntoConstraints = false
        profileDropdown.placeholder = "（无配置）"
        profileDropdown.onSelect = { [weak self] idx in self?.profileChanged(at: idx) }

        let addButton = PillButton(title: "新增", target: self, action: #selector(addProfile))
        let delButton = PillButton(title: "删除", target: self, action: #selector(deleteProfile))
        for button in [addButton, delButton] {
            button.translatesAutoresizingMaskIntoConstraints = false
            button.heightAnchor.constraint(equalToConstant: Fang.btnHeightSM).isActive = true
        }
        let pickerRow = NSView()
        pickerRow.translatesAutoresizingMaskIntoConstraints = false
        [profileDropdown, addButton, delButton].forEach { pickerRow.addSubview($0) }
        NSLayoutConstraint.activate([
            pickerRow.heightAnchor.constraint(equalToConstant: Fang.rowHeight),
            profileDropdown.leadingAnchor.constraint(equalTo: pickerRow.leadingAnchor),
            profileDropdown.centerYAnchor.constraint(equalTo: pickerRow.centerYAnchor),
            profileDropdown.widthAnchor.constraint(equalToConstant: Fang.fieldWidthWide),
            profileDropdown.heightAnchor.constraint(equalToConstant: Fang.btnHeightSM),
            delButton.trailingAnchor.constraint(equalTo: pickerRow.trailingAnchor),
            delButton.centerYAnchor.constraint(equalTo: pickerRow.centerYAnchor),
            addButton.trailingAnchor.constraint(equalTo: delButton.leadingAnchor,
                                                constant: -Fang.space8),
            addButton.centerYAnchor.constraint(equalTo: pickerRow.centerYAnchor),
        ])

        nameBox = FangField(secure: false)
        endpointBox = FangField(secure: false)
        keyBox = FangField(secure: true)
        modelBox = FangField(secure: false)
        let fields = FangUI.rowsContainer([
            FangUI.fieldRow("名称", control: nameBox, width: Fang.fieldWidthWide),
            FangUI.fieldRow("端点", control: endpointBox, width: Fang.fieldWidthWide),
            FangUI.fieldRow("密钥", control: keyBox, width: Fang.fieldWidthWide),
            FangUI.fieldRow("模型", control: modelBox, width: Fang.fieldWidthWide),
        ])

        let saveButton = PillButton(title: "保存", target: self, action: #selector(saveProfile))
        let actions = FangUI.actionsRow([saveButton])

        statusLabel = NSTextField(labelWithString: "")
        statusLabel.font = Fang.font(Fang.Text.sm, Fang.Weight.normal)
        statusLabel.textColor = Fang.inkTertiary
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.isHidden = true
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        let column = NSStackView(views: [pickerRow, fields, actions, statusLabel])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = Fang.sectionGap
        column.translatesAutoresizingMaskIntoConstraints = false
        page.addSubview(column)

        let fill = column.widthAnchor.constraint(equalTo: page.widthAnchor,
                                                 constant: -Fang.frameGutter * 2)
        fill.priority = .defaultHigh
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: page.topAnchor, constant: Fang.frameGutter),
            column.leadingAnchor.constraint(equalTo: page.leadingAnchor, constant: Fang.frameGutter),
            fill,
            column.widthAnchor.constraint(lessThanOrEqualToConstant: Fang.formMaxWidth),
            pickerRow.widthAnchor.constraint(equalTo: column.widthAnchor),
            fields.widthAnchor.constraint(equalTo: column.widthAnchor),
            actions.widthAnchor.constraint(equalTo: column.widthAnchor),
            statusLabel.widthAnchor.constraint(equalTo: column.widthAnchor),
            column.bottomAnchor.constraint(equalTo: page.bottomAnchor, constant: -Fang.frameGutter),
        ])
        return page
    }

    // MARK: - 数据

    private func reload() {
        let list = Prefs.modelProfiles
        profileDropdown.items = list.map { $0.name }
        profileDropdown.placeholder = "（无配置）"
        if list.isEmpty {
            profileDropdown.selectedIndex = 0
            editingID = nil
        } else {
            let target = editingID.flatMap { id in
                list.firstIndex(where: { $0.id == id })
            } ?? 0
            profileDropdown.selectedIndex = target
            editingID = list[target].id
        }
        isNew = false
        loadFields(for: editingID)
    }

    private func loadFields(for id: String?) {
        guard let id, let profile = Prefs.modelProfiles.first(where: { $0.id == id }) else {
            nameBox?.stringValue = ""
            endpointBox?.stringValue = ""
            keyBox?.stringValue = ""
            modelBox?.stringValue = ""
            return
        }
        nameBox?.stringValue = profile.name
        endpointBox?.stringValue = profile.endpoint
        keyBox?.stringValue = Prefs.apiKey(for: profile.id)
        modelBox?.stringValue = profile.model
    }

    // MARK: - 动作

    private func profileChanged(at idx: Int) {
        let list = Prefs.modelProfiles
        guard idx >= 0, idx < list.count else { return }
        editingID = list[idx].id
        isNew = false
        loadFields(for: editingID)
    }

    @objc private func addProfile() {
        editingID = UUID().uuidString
        isNew = true
        nameBox.stringValue = ""
        endpointBox.stringValue = ""
        keyBox.stringValue = ""
        modelBox.stringValue = ""
        statusLabel.isHidden = false
        statusLabel.stringValue = "填写后点保存新增一条配置"
        window?.makeFirstResponder(nameBox.field)
    }

    @objc private func deleteProfile() {
        guard !isNew, let id = editingID else { return }
        var list = Prefs.modelProfiles
        list.removeAll { $0.id == id }
        Prefs.modelProfiles = list
        Prefs.setAPIKey("", for: id)
        if Prefs.selectedProfileID == id { Prefs.selectedProfileID = list.first?.id }
        editingID = list.first?.id
        isNew = false
        reload()
        statusLabel.isHidden = false
        statusLabel.stringValue = "已删除"
    }

    @objc private func saveProfile() {
        func trimmed(_ box: FangField) -> String {
            box.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let name = trimmed(nameBox)
        let endpoint = trimmed(endpointBox)
        let model = trimmed(modelBox)
        let key = trimmed(keyBox)
        guard !name.isEmpty, !endpoint.isEmpty else {
            statusLabel.isHidden = false
            statusLabel.stringValue = "名称和端点不能为空"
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
        editingID = id
        isNew = false
        reload()
        statusLabel.isHidden = false
        statusLabel.stringValue = "已保存"
    }
}
