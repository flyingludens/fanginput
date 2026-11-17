import SwiftUI

/// 设置页（SwiftUI 版）。主题朱红、正文 13、行高 32、开关小号。
struct SettingsView: View {
    @State private var asciiPunct = Prefs.asciiPunct
    @State private var polishEnabled = Prefs.polishEnabled
    @State private var selectedModelID: String? = Prefs.selectedProfile?.id
    @State private var status: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Metric.sectionGap) {
                section("输入") {
                    GroupCard {
                        ToggleRow(title: "半角标点", isOn: $asciiPunct)
                            .onChange(of: asciiPunct) { _, v in Prefs.asciiPunct = v }
                        Divider().overlay(Theme.outlineVariant.opacity(0.5))
                        ToggleRow(title: "润色建议", isOn: $polishEnabled)
                            .onChange(of: polishEnabled) { _, v in Prefs.polishEnabled = v }
                    }
                }

                section("模型") {
                    GroupCard {
                        HStack {
                            Text("当前模型").font(Theme.Font.body).foregroundStyle(Theme.onSurface)
                            Spacer()
                            Picker("", selection: $selectedModelID) {
                                ForEach(Prefs.modelProfiles) { p in
                                    Text(p.name).tag(Optional(p.id))
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            .frame(width: Theme.Metric.rowPaddingH + 180)
                            .onChange(of: selectedModelID) { _, v in Prefs.selectedProfileID = v }
                        }
                        .padding(.horizontal, Theme.Metric.rowPaddingH)
                        .frame(height: Theme.Metric.rowHeight)
                    }
                }

                GroupCard {
                    NavRow(title: "配置模型…") { ModelConfigWindow.shared.present() }
                    Divider().overlay(Theme.outlineVariant.opacity(0.5))
                    NavRow(title: "导入词库…") { SettingsWindow.shared.doImportDict() }
                }

                if let status {
                    Text(status).font(Theme.Font.small).foregroundStyle(Theme.onSurfaceVariant)
                }
            }
            .padding(Theme.Metric.sectionGap)
        }
        .background(Theme.surface)
    }

    @ViewBuilder
    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(Theme.Font.smallStrong).foregroundStyle(Theme.onSurfaceVariant)
            content()
        }
    }
}

/// 分组卡：surface-container 底 + outline 描边 + 圆角
struct GroupCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) { content }
            .background(Theme.surfaceContainer)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Metric.cornerRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Metric.cornerRadius, style: .continuous)
                .stroke(Theme.outlineVariant.opacity(0.6), lineWidth: 1))
    }
}

/// 开关行：小号原生 Toggle(.switch) + 朱红 tint
struct ToggleRow: View {
    let title: String
    @Binding var isOn: Bool
    var body: some View {
        HStack {
            Text(title).font(Theme.Font.body).foregroundStyle(Theme.onSurface)
            Spacer()
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(Theme.accent)           // 朱红
                // macOS 的 switch 固定 54×24、controlSize 不生效；缩放到 ~40×18，
                // 接近系统设置里的小开关观感（仍是系统控件渲染，非自绘）
                .scaleEffect(0.75)
                .frame(width: 54 * 0.75, height: 24 * 0.75)
        }
        .padding(.horizontal, Theme.Metric.rowPaddingH)
        .frame(height: Theme.Metric.rowHeight)
    }
}

/// 导航行：标题 + ›
struct NavRow: View {
    let title: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack {
                Text(title).font(Theme.Font.body).foregroundStyle(Theme.onSurface)
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.onSurfaceVariant)
            }
            .padding(.horizontal, Theme.Metric.rowPaddingH)
            .frame(height: Theme.Metric.rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
