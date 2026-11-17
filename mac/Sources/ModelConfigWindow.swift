import Cocoa

/// 模型配置页（独立窗口）：新增 / 编辑 / 删除模型配置。
/// 端点与密钥只在这一页出现——设置主页只显示当前选中的模型。
@MainActor
final class ModelConfigWindow: NSObject {
    static let shared = ModelConfigWindow()

    private var window: NSWindow?
    private var profilePopup: NSPopUpButton!
    private var nameField: NSTextField!
    private var endpointField: NSTextField!
    private var keyField: NSTextField!
    private var modelField: NSTextField!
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
        content.layoutSubtreeIfNeeded()
        let height = max(content.fittingSize.height, Fang.space24 * 6)
        let size = NSSize(width: Fang.widthMedium, height: height)
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                         styleMask: [.titled, .closable, .resizable],
                         backing: .buffered, defer: false)
        w.title = "模型配置"
        w.minSize = NSSize(width: Fang.widthCompact, height: height)
        w.appearance = NSAppearance(named: .darkAqua)
        w.backgroundColor = Fang.bg
        w.contentView = content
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

        profilePopup = NSPopUpButton(frame: .zero, pullsDown: false)
        profilePopup.font = Fang.font(Fang.Text.md, Fang.Weight.normal)
        profilePopup.translatesAutoresizingMaskIntoConstraints = false
        profilePopup.target = self
        profilePopup.action = #selector(profileChanged(_:))

        let addButton = PillButton(title: "新增", target: self, action: #selector(addProfile))
        let delButton = PillButton(title: "删除", target: self, action: #selector(deleteProfile))
        for b in [addButton, delButton] {
            b.translatesAutoresizingMaskIntoConstraints = false
            b.heightAnchor.constraint(equalToConstant: Fang.btnHeightSM).isActive = true
        }
        let pickerRow = NSView()
        pickerRow.translatesAutoresizingMaskIntoConstraints = false
        [profilePopup, addButton, delButton].forEach { pickerRow.addSubview($0) }
        NSLayoutConstraint.activate([
            pickerRow.heightAnchor.constraint(equalToConstant: Fang.rowHeight),
            profilePopup.leadingAnchor.constraint(equalTo: pickerRow.leadingAnchor),
            profilePopup.centerYAnchor.constraint(equalTo: pickerRow.centerYAnchor),
            profilePopup.widthAnchor.constraint(equalToConstant: Fang.fieldWidth),
            delButton.trailingAnchor.constraint(equalTo: pickerRow.trailingAnchor),
            delButton.centerYAnchor.constraint(equalTo: pickerRow.centerYAnchor),
            addButton.trailingAnchor.constraint(equalTo: delButton.leadingAnchor,
                                                constant: -Fang.space8),
            addButton.centerYAnchor.constraint(equalTo: pickerRow.centerYAnchor),
        ])

        nameField = makeField(secure: false)
        endpointField = makeField(secure: false)
        keyField = makeField(secure: true)
        modelField = makeField(secure: false)
        let fields = rowsContainer([
            fieldRow("名称", field: nameField),
            fieldRow("端点", field: endpointField),
            fieldRow("密钥", field: keyField),
            fieldRow("模型", field: modelField),
        ])

        let saveButton = PillButton(title: "保存", target: self, action: #selector(saveProfile))
        saveButton.translatesAutoresizingMaskIntoConstraints = false
        saveButton.heightAnchor.constraint(equalToConstant: Fang.btnHeightSM).isActive = true
        let actions = NSStackView(views: [saveButton])
        actions.orientation = .horizontal
        actions.alignment = .trailing
        actions.translatesAutoresizingMaskIntoConstraints = false

        statusLabel = NSTextField(labelWithString: "")
        statusLabel.font = Fang.font(Fang.Text.sm, Fang.Weight.normal)
        statusLabel.textColor = Fang.inkTertiary
        statusLabel.isHidden = true
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        let title = sectionTitle("模型配置")
        let column = NSStackView(views: [title, pickerRow, fields, actions, statusLabel])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = Fang.sectionGap
        column.setCustomSpacing(Fang.space8, after: title)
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
            actions.trailingAnchor.constraint(equalTo: column.trailingAnchor),
            statusLabel.widthAnchor.constraint(equalTo: column.widthAnchor),
        ])
        return page
    }

    private func sectionTitle(_ text: String) -> NSTextField {
        let l = NSTextField(labelWithString: text)
        l.font = Fang.font(Fang.Text.sm, Fang.Weight.medium)
        l.textColor = Fang.inkTertiary
        return l
    }

    private func makeField(secure: Bool) -> NSTextField {
        let f: NSTextField = secure ? NSSecureTextField() : NSTextField()
        f.font = Fang.font(Fang.Text.md, Fang.Weight.normal)
        f.textColor = Fang.inkPrimary
        f.backgroundColor = Fang.surfaceHigh
        f.drawsBackground = true
        f.isBordered = false
        f.focusRingType = .none
        f.wantsLayer = true
        f.layer?.cornerRadius = Fang.radiusSM
        f.translatesAutoresizingMaskIntoConstraints = false
        f.heightAnchor.constraint(equalToConstant: Fang.btnHeightSM).isActive = true
        return f
    }

    /// 行：标签在左、输入框固定宽 240 靠右（不撑满整行）
    private func fieldRow(_ title: String, field: NSTextField) -> NSView {
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false
        let label = NSTextField(labelWithString: title)
        label.font = Fang.font(Fang.Text.md, Fang.Weight.normal)
        label.textColor = Fang.inkSecondary
        label.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(label)
        row.addSubview(field)
        NSLayoutConstraint.activate([
            row.heightAnchor.constraint(equalToConstant: Fang.rowHeight),
            label.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            label.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            field.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            field.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            field.widthAnchor.constraint(equalToConstant: Fang.fieldWidth),
        ])
        return row
    }

    /// 行组：无外层卡片，仅行间发丝线
    private func rowsContainer(_ rows: [NSView]) -> NSView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        for (i, row) in rows.enumerated() {
            if i > 0 {
                let line = Fang.hairline()
                stack.addArrangedSubview(line)
                line.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            }
            stack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        return stack
    }

    // MARK: - 数据

    private func reload() {
        let list = Prefs.modelProfiles
        profilePopup.removeAllItems()
        if list.isEmpty {
            profilePopup.addItem(withTitle: "（无配置）")
            editingID = nil
        } else {
            list.forEach { profilePopup.addItem(withTitle: $0.name) }
            let target = editingID.flatMap { id in
                list.firstIndex(where: { $0.id == id })
            } ?? 0
            profilePopup.selectItem(at: target)
            editingID = list[target].id
        }
        isNew = false
        loadFields(for: editingID)
    }

    private func loadFields(for id: String?) {
        guard let id, let p = Prefs.modelProfiles.first(where: { $0.id == id }) else {
            nameField?.stringValue = ""
            endpointField?.stringValue = ""
            keyField?.stringValue = ""
            modelField?.stringValue = ""
            return
        }
        nameField?.stringValue = p.name
        endpointField?.stringValue = p.endpoint
        keyField?.stringValue = Prefs.apiKey(for: p.id)
        modelField?.stringValue = p.model
    }

    // MARK: - 动作

    @objc private func profileChanged(_ sender: NSPopUpButton) {
        let list = Prefs.modelProfiles
        let idx = sender.indexOfSelectedItem
        guard idx >= 0, idx < list.count else { return }
        editingID = list[idx].id
        isNew = false
        loadFields(for: editingID)
    }

    @objc private func addProfile() {
        editingID = UUID().uuidString
        isNew = true
        nameField.stringValue = ""
        endpointField.stringValue = ""
        keyField.stringValue = ""
        modelField.stringValue = ""
        statusLabel.isHidden = false
        statusLabel.stringValue = "填写后点保存新增一条配置"
        window?.makeFirstResponder(nameField)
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
        func trimmed(_ f: NSTextField) -> String {
            f.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let name = trimmed(nameField)
        let endpoint = trimmed(endpointField)
        let model = trimmed(modelField)
        let key = trimmed(keyField)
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
