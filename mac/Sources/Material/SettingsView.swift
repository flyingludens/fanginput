import SwiftUI

/// 设置页（SwiftUI 版）。下拉是自绘 M3 select：菜单紧贴控件下方展开，无气泡箭头、非系统菜单。
struct SettingsView: View {
    @State private var asciiPunct = Prefs.asciiPunct
    @State private var polishEnabled = Prefs.polishEnabled
    @State private var selectedModelID: String? = Prefs.selectedProfile?.id
    @State private var status: String?
    @State private var modelMenuOpen = false

    private var modelName: [String: String] {
        Dictionary(uniqueKeysWithValues: Prefs.modelProfiles.map { ($0.id, $0.name) })
    }
    private var currentModelLabel: String {
        selectedModelID.flatMap { modelName[$0] } ?? "未配置"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Metric.sectionGap) {
                sectionBlock("输入") {
                    GroupCard {
                        ToggleRow(title: "半角标点", isOn: $asciiPunct)
                            .onChange(of: asciiPunct) { _, v in Prefs.asciiPunct = v }
                        Divider().overlay(Theme.outlineVariant.opacity(0.5))
                        ToggleRow(title: "润色建议", isOn: $polishEnabled)
                            .onChange(of: polishEnabled) { _, v in Prefs.polishEnabled = v }
                    }
                }

                sectionBlock("模型") {
                    GroupCard {
                        HStack(spacing: Theme.Metric.rowPaddingH) {
                            Text("当前模型").font(Theme.Font.body).foregroundStyle(Theme.onSurface)
                            Spacer(minLength: 0)
                            SelectTrigger(label: currentModelLabel, open: modelMenuOpen) {
                                modelMenuOpen.toggle()
                            }
                            .frame(width: Theme.Metric.dropdownWidth)
                            // 把控件的位置 anchor 上报，菜单据此定位在它正下方
                            .anchorPreference(key: SelectAnchorKey.self, value: .bounds) { $0 }
                        }
                        .padding(.horizontal, Theme.Metric.rowPaddingH)
                        .padding(.vertical, Theme.Metric.rowPaddingV)
                        .frame(minHeight: Theme.Metric.rowHeight)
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
        // 菜单画在滚动层之上、紧贴控件下方（无箭头）
        .overlayPreferenceValue(SelectAnchorKey.self) { anchor in
            GeometryReader { proxy in
                if modelMenuOpen, let anchor {
                    let r = proxy[anchor]
                    ZStack(alignment: .topLeading) {
                        // 透明遮罩：点菜单以外区域关闭
                        Color.black.opacity(0.001)
                            .contentShape(Rectangle())
                            .onTapGesture { modelMenuOpen = false }
                        SelectMenu(
                            options: Prefs.modelProfiles.map { Optional($0.id) },
                            label: { id in id.flatMap { modelName[$0] } ?? "未配置" },
                            selection: $selectedModelID,
                            onPick: { modelMenuOpen = false }
                        )
                        .frame(width: max(r.width, Theme.Metric.dropdownWidth))
                        .offset(x: r.minX, y: r.maxY + 4)
                    }
                }
            }
        }
        .onChange(of: selectedModelID) { _, v in Prefs.selectedProfileID = v }
    }

    @ViewBuilder
    private func sectionBlock<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(Theme.Font.smallStrong).foregroundStyle(Theme.onSurfaceVariant)
            content()
        }
    }
}

/// 上报下拉控件位置用
struct SelectAnchorKey: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}

/// 下拉触发控件：M3 select 外观——surface 井 + 描边 + 尾部下箭头
struct SelectTrigger: View {
    let label: String
    let open: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(label).font(Theme.Font.body).foregroundStyle(Theme.onSurface).lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "chevron.down")
                    .font(.system(size: Theme.Metric.selectChevron, weight: .semibold))
                    .foregroundStyle(Theme.onSurfaceVariant)
                    .rotationEffect(.degrees(open ? 180 : 0))
            }
            .padding(.horizontal, Theme.Metric.menuItemPaddingH)
            .frame(height: Theme.Metric.controlHeight)
            .background(Theme.surfaceContainerHigh)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Metric.selectCorner, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Metric.selectCorner, style: .continuous)
                .stroke(open ? Theme.accent : Theme.outline.opacity(0.6), lineWidth: M3.Component.outlineWidth))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
    }
}

/// 下拉菜单：紧贴控件下方的 M3 菜单面（surface-container-high + 圆角 + 阴影），选项 hover / 选中高亮 + 朱红勾
struct SelectMenu<Value: Hashable>: View {
    let options: [Value]
    let label: (Value) -> String
    @Binding var selection: Value
    let onPick: () -> Void
    @State private var hovered: Value?

    var body: some View {
        VStack(spacing: Theme.Metric.menuItemSpacing) {
            ForEach(options, id: \.self) { opt in
                Button {
                    selection = opt
                    onPick()
                } label: {
                    HStack(spacing: 8) {
                        Text(label(opt)).font(Theme.Font.body).foregroundStyle(Theme.onSurface).lineLimit(1)
                        Spacer(minLength: 8)
                        if opt == selection {
                            Image(systemName: "checkmark")
                                .font(.system(size: Theme.Metric.selectCheck, weight: .semibold))
                                .foregroundStyle(Theme.accent)
                        }
                    }
                    .padding(.horizontal, Theme.Metric.menuItemPaddingH)
                    .frame(height: Theme.Metric.menuItemHeight)
                    .background(opt == hovered ? Theme.surfaceContainerHighest
                                : (opt == selection ? Theme.surfaceContainerHighest.opacity(0.6) : Color.clear))
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Metric.menuItemCorner, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .onHover { hovered = $0 ? opt : (hovered == opt ? nil : hovered) }
            }
        }
        .padding(Theme.Metric.menuPadding)
        .background(Theme.surfaceContainerHigh)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Metric.menuCorner, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Metric.menuCorner, style: .continuous)
            .stroke(Theme.outlineVariant.opacity(0.8), lineWidth: M3.Component.outlineWidth))
        .shadow(color: .black.opacity(0.45), radius: 10, x: 0, y: 6)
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
                .tint(Theme.accent)
                .scaleEffect(0.75)
                .frame(width: 54 * 0.75, height: 24 * 0.75)
        }
        .padding(.horizontal, Theme.Metric.rowPaddingH)
        .padding(.vertical, Theme.Metric.rowPaddingV)
        .frame(minHeight: Theme.Metric.rowHeight)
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
            .padding(.vertical, Theme.Metric.rowPaddingV)
            .frame(minHeight: Theme.Metric.rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
