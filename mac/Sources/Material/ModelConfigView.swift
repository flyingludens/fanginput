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
                        ForEach(Array(profiles.enumerated()), id: \.element.id) { idx, p in
                            if idx > 0 { Divider().overlay(Theme.outlineVariant.opacity(Theme.Metric.dividerOpacity)) }
                            SelectRowView(
                                title: p.name,
                                tag: p.id == selectedID ? "默认" : nil
                            ) { openEditor(p) }
                        }
                        if !profiles.isEmpty { Divider().overlay(Theme.outlineVariant.opacity(Theme.Metric.dividerOpacity)) }
                        NavRow(title: "＋ 添加模型") { openNew() }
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

/// 选择行：标题 + 可选"默认"标签
struct SelectRowView: View {
    let title: String
    let tag: String?
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack {
                Text(title).font(Theme.Font.body).foregroundStyle(Theme.onSurface)
                Spacer()
                if let tag {
                    Text(tag).font(Theme.Font.small).foregroundStyle(Theme.onSurfaceVariant)
                }
            }
            .padding(.horizontal, Theme.Metric.rowPaddingH)
            .frame(height: Theme.Metric.rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
