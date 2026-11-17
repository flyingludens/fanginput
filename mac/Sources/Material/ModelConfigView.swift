import SwiftUI

/// 模型配置页（SwiftUI 版）：列表 + 编辑 sheet。主题朱红、系统字号、原生控件。
struct ModelConfigView: View {
    var autoEditNew: Bool = false
    @State private var profiles: [ModelProfile] = Prefs.modelProfiles
    @State private var selectedID: String? = Prefs.selectedProfileID
    @State private var editing: EditTarget?
    @State private var status: String?

    struct EditTarget: Identifiable {
        let id: String            // profile id，新增时为空串生成的临时 id 用 UUID
        let isNew: Bool
        var profile: ModelProfile?
        var key: String
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Metric.sectionGap) {
                VStack(alignment: .leading, spacing: Theme.Metric.spacing8) {
                    Text("已配置的模型").font(Theme.Font.smallStrong).foregroundStyle(Theme.onSurfaceVariant)
                    GroupCard {
                        NavRow(title: "配置新模型") { openNew() }
                        ForEach(profiles) { p in
                            M3Divider()
                            SelectRowView(
                                title: p.name.isEmpty ? p.model : p.name,
                                tag: p.id == selectedID ? "默认" : nil,
                                enabled: Prefs.isProfileEnabled(p.id),
                                onToggle: { on in Prefs.setProfileEnabled(p.id, on); refresh() }
                            ) { openEditor(p) }
                        }
                    }
                }
                if let status {
                    Text(status).font(Theme.Font.small).foregroundStyle(Theme.onSurfaceVariant)
                }
            }
            .padding(Theme.Metric.sectionGap)
        }
        .background(Theme.surface)
        .onAppear { if autoEditNew && editing == nil { openNew() } }
        .sheet(item: $editing) { target in
            EditorSheet(target: target, onSave: { profile, key in save(profile, key: key) },
                        onDelete: target.isNew ? nil : { delete(target.id) })
        }
    }

    private func refresh() {
        profiles = Prefs.modelProfiles
        selectedID = Prefs.selectedProfileID ?? profiles.first?.id
    }

    private func openEditor(_ p: ModelProfile) {
        editing = EditTarget(id: p.id, isNew: false, profile: p, key: Prefs.apiKey(for: p.id))
    }
    private func openNew() {
        let preset = ModelProfile(id: UUID().uuidString, name: "",
                                  endpoint: "https://api.openai.com/v1/chat/completions",
                                  model: "gpt-4o-mini")
        editing = EditTarget(id: preset.id, isNew: true, profile: preset, key: "")
    }
    private func save(_ p: ModelProfile, key: String) {
        var list = Prefs.modelProfiles
        if let i = list.firstIndex(where: { $0.id == p.id }) { list[i] = p } else { list.append(p) }
        Prefs.modelProfiles = list
        Prefs.setAPIKey(key, for: p.id)
        if Prefs.selectedProfileID == nil { Prefs.selectedProfileID = p.id }
        profiles = list
        selectedID = Prefs.selectedProfileID
        status = "已保存"
    }
    private func delete(_ id: String) {
        var list = Prefs.modelProfiles
        list.removeAll { $0.id == id }
        Prefs.modelProfiles = list
        Prefs.setAPIKey("", for: id)
        if Prefs.selectedProfileID == id { Prefs.selectedProfileID = list.first?.id }
        profiles = list
        selectedID = Prefs.selectedProfileID
        status = "已删除"
    }
}

/// 选择行：标题 + 可选"默认"标签 + 启用开关；点击行进入编辑
struct SelectRowView: View {
    let title: String
    let tag: String?
    var enabled: Bool = true
    var onToggle: ((Bool) -> Void)? = nil
    let action: () -> Void
    @State private var hoverSwitch = false
    @State private var hoverRow = false

    var body: some View {
        HStack(spacing: Theme.Metric.spacing8) {
            Button(action: action) {
                HStack(spacing: Theme.Metric.spacing8) {
                    Text(title).font(Theme.Font.body)
                        .foregroundStyle(enabled ? Theme.onSurface : Theme.onSurfaceVariant)
                        .lineLimit(1)
                    if let tag {
                        Text(tag).font(Theme.Font.small).foregroundStyle(Theme.onSurfaceVariant)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()

            if let onToggle {
                Toggle("", isOn: Binding(get: { enabled }, set: { onToggle($0) }))
                    .labelsHidden().toggleStyle(.switch).tint(Theme.accent)
                    .scaleEffect(Theme.Metric.nativeSwitchScale)
                    .frame(width: Theme.Metric.nativeSwitchW * Theme.Metric.nativeSwitchScale,
                           height: Theme.Metric.nativeSwitchH * Theme.Metric.nativeSwitchScale)
                    .padding(Theme.Metric.switchHaloPadding)
                    .background(Capsule().fill(Theme.onSurface.opacity(hoverSwitch ? Theme.Metric.switchHaloOpacity : 0)))
                    .onHover { hoverSwitch = $0 }
            }
        }
        .padding(.horizontal, Theme.Metric.rowPaddingH)
        .padding(.vertical, Theme.Metric.rowPaddingV)
        .frame(minHeight: Theme.Metric.rowHeight)
        .background(Theme.onSurface.opacity(hoverRow ? M3.State.hover : 0))
        .contentShape(Rectangle())
        .onHover { hoverRow = $0 }
    }
}
