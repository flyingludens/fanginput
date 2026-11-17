import SwiftUI

/// 鼠标停留反馈：hovered 时在控件上叠一层 8% 顶色状态层（M3 state layer）。
private struct HoverLayer: ViewModifier {
    var radius: CGFloat
    @State private var on = false
    func body(content: Content) -> some View {
        content
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .circular)
                    .fill(Theme.onSurface.opacity(on ? M3.State.hover : 0))
                    .allowsHitTesting(false)
            )
            .onHover { on = $0 }
    }
}
extension View {
    func hoverLayer(_ radius: CGFloat = 0) -> some View { modifier(HoverLayer(radius: radius)) }
}

// MARK: - 侧边栏分区

/// 设置页的左侧导航分区。详情页按它切换。
enum SettingsSection: String, CaseIterable, Identifiable {
    case input, model, dictionary

    var id: String { rawValue }

    /// 侧边栏文字
    var title: String {
        switch self {
        case .input: return "输入"
        case .model: return "模型"
        case .dictionary: return "词库"
        }
    }

    /// 侧边栏图标（SF Symbols，对应 M3 导航项 leading icon）
    var symbol: String {
        switch self {
        case .input: return "keyboard"
        case .model: return "cpu"
        case .dictionary: return "character.book.closed"
        }
    }

    /// 详情页标题（比侧栏文字更完整）
    var detailTitle: String {
        switch self {
        case .input: return "输入"
        case .model: return "模型"
        case .dictionary: return "词库"
        }
    }
}

/// 设置页：左侧边栏导航 + 右侧详情页（M3 navigation drawer 的桌面形态）。
///
/// 布局取官方 navigation-drawer 的分工：抽屉管"去哪"，详情管"这一页有什么"。
/// 桌面不套 360px 触屏抽屉宽度，按文字宽度定 200（见 FangStyle.Metric.sidebarWidth）。
struct SettingsView: View {
    /// 窗口关闭回调（无标题栏窗口自己管关闭）
    var onClose: (() -> Void)? = nil
    @State private var section: SettingsSection = .input

    var body: some View {
        HStack(spacing: 0) {
            Sidebar(selection: $section)
            // 侧栏与详情之间的竖向分隔：1px 竖线（不能用 M3Divider——那是列表横向分隔，
            // 在 HStack 里会按矩形占宽，把详情区挤掉一半）
            Rectangle()
                .fill(Theme.divider)
                .frame(width: M3.Divider.thickness)
            DetailPane(section: section, onClose: onClose)
        }
        .background(Theme.surface)
    }
}

/// 侧边栏：标题 + 分区列表。选中项 = M3 active indicator（朱红胶囊 + 白字）。
private struct Sidebar: View {
    @Binding var selection: SettingsSection

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Metric.spacing4) {
            Text("小方输入法")
                .font(Theme.Font.smallStrong)
                .foregroundStyle(Theme.onSurfaceVariant)
                .padding(.horizontal, Theme.Metric.rowPaddingH)
                .padding(.top, Theme.Metric.spacing16)
                .padding(.bottom, Theme.Metric.spacing8)

            ForEach(SettingsSection.allCases) { item in
                SidebarItem(
                    title: item.title,
                    symbol: item.symbol,
                    selected: selection == item
                ) { selection = item }
            }
            Spacer(minLength: 0)
        }
        .frame(width: FangStyle.Metric.sidebarWidth, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.surfaceContainerLow)
    }
}

/// 侧边栏单项：M3 navigation drawer item。
/// 选中 = secondary-container 底（本主题朱红）+ on-secondary-container 墨色；
/// 未选中 = on-surface-variant 墨色，hover 叠 8% 状态层。
private struct SidebarItem: View {
    let title: String
    let symbol: String
    let selected: Bool
    let action: () -> Void
    @State private var hovered = false

    /// 墨色：选中用 on-secondary-container，未选中用 on-surface-variant（官方 inactive-label-text-color）
    private var ink: Color { selected ? Theme.onSecondaryContainer : Theme.onSurfaceVariant }
    /// 底色：选中是官方 active-indicator-color = secondary-container，不是 primary
    private var fill: Color {
        if selected { return Theme.secondaryContainer }
        return Theme.onSurface.opacity(hovered ? M3.State.hover : 0)
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Metric.spacing12) {
                Image(systemName: symbol)
                    .font(.system(size: FangStyle.Metric.navIconSize, weight: .medium))
                    .foregroundStyle(ink)
                    .frame(width: FangStyle.Metric.navIconSize)
                Text(title)
                    .font(selected ? Theme.Font.bodyMedium : Theme.Font.body)
                    .foregroundStyle(ink)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Theme.Metric.menuItemPaddingH)
            .frame(height: FangStyle.Metric.navItemHeight)
            .background(fill)
            .clipShape(Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { hovered = $0 }
        .padding(.horizontal, FangStyle.Metric.navItemInset)
    }
}

/// 右侧详情页：只承载当前分区的设置项，页头写分区名。
private struct DetailPane: View {
    let section: SettingsSection
    var onClose: (() -> Void)?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Metric.sectionGap) {
                // 页头：标题 + 右上角圆形关闭按钮（无标题栏窗口的唯一关闭入口）
                HStack(spacing: Theme.Metric.spacing8) {
                    Text(section.detailTitle)
                        .font(Theme.Font.title)
                        .foregroundStyle(Theme.onSurface)
                    Spacer(minLength: 0)
                    if let onClose {
                        WindowCloseButton(action: onClose)
                    }
                }

                switch section {
                case .input: InputPane()
                case .model: ModelPane()
                case .dictionary: DictionaryPane()
                }
            }
            .padding(Theme.Metric.sectionGap)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.never)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.surface)
    }
}

/// 圆形关闭按钮：M3 standard icon button 的形状（40×40 圆形 + 完全圆角状态层），
/// 图标用 xmark，墨色 on-surface-variant，hover/pressed 叠 8%/12% 状态层。
/// 不用 filled 变体——关闭是次要动作，实心朱红圆会跟"保存"抢注意力。
private struct WindowCloseButton: View {
    let action: () -> Void
    @State private var hovered = false
    @State private var pressed = false

    private var stateOpacity: CGFloat {
        if pressed { return M3.State.pressed }
        if hovered { return M3.State.hover }
        return 0
    }

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().fill(Theme.onSurfaceVariant.opacity(stateOpacity))
                Image(systemName: "xmark")
                    .font(.system(size: M3.Component.iconButtonIconSize * 0.6, weight: .medium))
                    .foregroundStyle(Theme.onSurfaceVariant)
            }
            .frame(width: M3.Component.iconButtonWidth, height: M3.Component.iconButtonHeight)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { hovered = $0 }
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in pressed = true }
                .onEnded { _ in pressed = false }
        )
        .help("关闭")
    }
}

// MARK: - 各详情页

/// 输入页：四个开关
private struct InputPane: View {
    @State private var asciiPunct = Prefs.asciiPunct
    @State private var polishEnabled = Prefs.polishEnabled
    @State private var fuzzyPinyin = Prefs.fuzzyPinyin
    @State private var animations = Prefs.animationsEnabled
    @State private var status: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Metric.sectionGap) {
            GroupCard {
                ToggleRow(title: "半角标点", isOn: $asciiPunct)
                    .onChange(of: asciiPunct) { _, v in Prefs.asciiPunct = v }
                fieldDivider
                ToggleRow(title: "润色建议", isOn: $polishEnabled)
                    .onChange(of: polishEnabled) { _, v in Prefs.polishEnabled = v }
                fieldDivider
                ToggleRow(title: "模糊音", isOn: $fuzzyPinyin)
                    .onChange(of: fuzzyPinyin) { _, v in
                        Prefs.fuzzyPinyin = v
                        RimeConfig.setFuzzyPinyin(v)
                        RimeConfig.redeploy { msg in status = msg }
                    }
                fieldDivider
                ToggleRow(title: "动画", isOn: $animations)
                    .onChange(of: animations) { _, v in Prefs.animationsEnabled = v }
            }
            if let status {
                Text(status).font(Theme.Font.small).foregroundStyle(Theme.onSurfaceVariant)
            }
        }
    }
}

/// 模型页：当前模型下拉 + 「配置新模型」入口 + 已配置模型列表（各带开关）。
/// 开关关掉 = 该模型停用（保留配置，只是不参与选择），见 Prefs.setProfileEnabled。
private struct ModelPane: View {
    @State private var selectedModelID: String? = Prefs.selectedProfile?.id
    @State private var modelMenuOpen = false
    @State private var profiles: [ModelProfile] = Prefs.modelProfiles
    @State private var editing: ModelConfigView.EditTarget?
    @State private var status: String?

    private var modelName: [String: String] {
        Dictionary(uniqueKeysWithValues: Prefs.modelProfiles.map { ($0.id, $0.name) })
    }
    private var currentModelLabel: String {
        selectedModelID.flatMap { modelName[$0] } ?? "未配置"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Metric.sectionGap) {
            // 「当前模型」是选择器，单独一块
            GroupCard {
                HStack(spacing: Theme.Metric.rowPaddingH) {
                    Text("当前模型").font(Theme.Font.body).foregroundStyle(Theme.onSurface)
                    Spacer(minLength: Theme.Metric.spacing8)
                    SelectTrigger(label: currentModelLabel, open: modelMenuOpen) {
                        modelMenuOpen.toggle()
                    }
                    .frame(width: Theme.Metric.dropdownWidth)
                    .anchorPreference(key: SelectAnchorKey.self, value: .bounds) { $0 }
                }
                .padding(.horizontal, Theme.Metric.rowPaddingH)
                .padding(.vertical, Theme.Metric.rowPaddingV)
                .frame(minHeight: Theme.Metric.rowHeight)
            }

            // 「已配置模型」是一个列表域：新建入口与各模型行同属一类，行样式一致
            GroupCard {
                ModelRow(
                    title: "配置新模型",
                    isDefault: false,
                    enabled: nil,
                    onToggle: nil,
                    onSelect: nil
                ) { openNew() }

                ForEach(profiles) { p in
                    M3Divider()
                    ModelRow(
                        title: p.name.isEmpty ? p.model : p.name,
                        isDefault: p.id == selectedModelID,
                        enabled: Prefs.isProfileEnabled(p.id),
                        onToggle: { on in
                            Prefs.setProfileEnabled(p.id, on)
                            reload()
                        },
                        onSelect: {
                            selectedModelID = p.id
                            Prefs.selectedProfileID = p.id
                        }
                    ) { openEditor(p) }
                }
            }

            if let status {
                Text(status).font(Theme.Font.small).foregroundStyle(Theme.onSurfaceVariant)
            }
        }
        .overlayPreferenceValue(SelectAnchorKey.self) { anchor in
            GeometryReader { proxy in
                if modelMenuOpen, let anchor {
                    let r = proxy[anchor]
                    ZStack(alignment: .topLeading) {
                        Color.black.opacity(Theme.Metric.hitTestOpacity)
                            .contentShape(Rectangle())
                            .onTapGesture { modelMenuOpen = false }
                        SelectMenu(
                            options: profiles.filter { Prefs.isProfileEnabled($0.id) }.map { Optional($0.id) },
                            label: { id in id.flatMap { modelName[$0] } ?? "未配置" },
                            selection: $selectedModelID,
                            onPick: { modelMenuOpen = false }
                        )
                        .frame(width: max(r.width, Theme.Metric.dropdownWidth))
                        .offset(x: r.minX, y: r.maxY + Theme.Metric.spacing4)
                    }
                }
            }
        }
        .onChange(of: selectedModelID) { _, v in Prefs.selectedProfileID = v }
        .onAppear { reload() }
        .sheet(item: $editing) { target in
            EditorSheet(
                target: target,
                onSave: { profile, key in save(profile, key: key) },
                onDelete: target.isNew ? nil : { delete(target.id) }
            )
        }
    }

    private func reload() {
        profiles = Prefs.modelProfiles
        selectedModelID = Prefs.selectedProfileID ?? profiles.first?.id
    }

    private func openEditor(_ p: ModelProfile) {
        editing = ModelConfigView.EditTarget(
            id: p.id, isNew: false, profile: p, key: Prefs.apiKey(for: p.id)
        )
    }

    private func openNew() {
        let preset = ModelProfile(id: UUID().uuidString, name: "",
                                  endpoint: "https://api.openai.com/v1/chat/completions",
                                  model: "gpt-4o-mini")
        editing = ModelConfigView.EditTarget(id: preset.id, isNew: true, profile: preset, key: "")
    }

    private func save(_ p: ModelProfile, key: String) {
        var list = Prefs.modelProfiles
        if let i = list.firstIndex(where: { $0.id == p.id }) { list[i] = p } else { list.append(p) }
        Prefs.modelProfiles = list
        Prefs.setAPIKey(key, for: p.id)
        if Prefs.selectedProfileID == nil { Prefs.selectedProfileID = p.id }
        Prefs.setProfileEnabled(p.id, true)   // 新建/保存后默认启用
        reload()
        status = "已保存"
    }

    private func delete(_ id: String) {
        var list = Prefs.modelProfiles
        list.removeAll { $0.id == id }
        Prefs.modelProfiles = list
        Prefs.setAPIKey("", for: id)
        Prefs.setProfileEnabled(id, false)
        if Prefs.selectedProfileID == id { Prefs.selectedProfileID = list.first?.id }
        reload()
        status = "已删除"
    }
}

/// 模型列表行：所有行共用同一样式（标题 + 默认标签 + 尾部开关/箭头）。
/// 「配置新模型」也是这一行：enabled 传 nil 就不画开关，改画尾部箭头。
private struct ModelRow: View {
    let title: String
    let isDefault: Bool
    /// nil = 这一行不是可开关的模型（如"配置新模型"），尾部画箭头
    let enabled: Bool?
    let onToggle: ((Bool) -> Void)?
    /// nil = 这一行不可被选为当前模型
    let onSelect: (() -> Void)?
    let action: () -> Void

    @State private var hoverSwitch = false
    @State private var hoverRow = false

    private var ink: Color {
        if let enabled, !enabled { return Theme.onSurfaceVariant }
        return Theme.onSurface
    }

    var body: some View {
        HStack(spacing: Theme.Metric.spacing8) {
            Button(action: onSelect ?? action) {
                HStack(spacing: Theme.Metric.spacing8) {
                    Text(title).font(Theme.Font.body).foregroundStyle(ink).lineLimit(1)
                    if isDefault {
                        Text("默认").font(Theme.Font.small).foregroundStyle(Theme.onSurfaceVariant)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()

            if let enabled, let onToggle {
                Toggle("", isOn: Binding(get: { enabled }, set: { onToggle($0) }))
                    .labelsHidden().toggleStyle(.switch).tint(Theme.accent)
                    .scaleEffect(Theme.Metric.nativeSwitchScale)
                    .frame(width: Theme.Metric.nativeSwitchW * Theme.Metric.nativeSwitchScale,
                           height: Theme.Metric.nativeSwitchH * Theme.Metric.nativeSwitchScale)
                    .padding(Theme.Metric.switchHaloPadding)
                    .background(Capsule().fill(Theme.onSurface.opacity(hoverSwitch ? Theme.Metric.switchHaloOpacity : 0)))
                    .onHover { hoverSwitch = $0 }
            } else {
                Image(systemName: "chevron.right")
                    .font(.system(size: Theme.Metric.navChevron, weight: .semibold))
                    .foregroundStyle(Theme.onSurfaceVariant)
            }
        }
        .padding(.horizontal, Theme.Metric.rowPaddingH)
        .padding(.vertical, Theme.Metric.rowPaddingV)
        .frame(minHeight: Theme.Metric.rowHeight)
        .background(Theme.onSurface.opacity(hoverRow ? M3.State.hover : 0))
        .contentShape(Rectangle())
        .onHover { hoverRow = $0 }
        .onTapGesture { action() }
    }
}

/// 词库页：添加 + 已导入/本地/在线词库，各带开关
private struct DictionaryPane: View {
    @State private var items: [DictRowModel] = []
    @State private var status: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Metric.sectionGap) {
            GroupCard {
                NavRow(title: "＋ 添加词库") {
                    SettingsWindow.shared.doImportDict()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { reload() }
                }
                ForEach(items) { item in
                    fieldDivider
                    DictToggleRow(item: item, onToggle: { on in toggle(item, on) })
                }
            }
            if let status {
                Text(status).font(Theme.Font.small).foregroundStyle(Theme.onSurfaceVariant)
            }
        }
        .onAppear { reload() }
    }

    private func reload() {
        let imported = Set(RimeConfig.importedDictionaries())
        let local = RimeConfig.localDictionaryFiles()
        let online = RimeConfig.onlineDictionaries()
        var map: [String: DictRowModel] = [:]
        for n in imported {
            map[n] = DictRowModel(id: n, title: titleFor(n), installed: true, enabled: true, online: false)
        }
        for n in local where map[n] == nil {
            map[n] = DictRowModel(id: n, title: titleFor(n), installed: true, enabled: false, online: false)
        }
        for (n, t) in online {
            if map[n] == nil {
                let present = RimeConfig.dictFileExists(n)
                map[n] = DictRowModel(id: n, title: t, installed: present, enabled: false, online: !present)
            }
        }
        items = map.values.sorted { $0.title < $1.title }
    }

    private func titleFor(_ n: String) -> String {
        let known = ["zi": "字表", "jichu": "基础词库", "cuoyin": "错音错字", "duoyin": "多音词库",
                     "diming": "地名", "mingren": "名人", "yiren": "艺人",
                     "yixue": "医学", "huaxue": "化学", "yaopin": "药品",
                     "wuzhong": "物种多样性", "taifeng": "台风表", "fangyan": "方言", "shici": "更多诗词"]
        return known[n] ?? n
    }

    private func toggle(_ item: DictRowModel, _ on: Bool) {
        if on, item.online, !item.installed {
            status = "下载 \(item.title)…"
            RimeConfig.downloadDictionary(item.id) { ok, msg in
                status = msg
                if ok {
                    RimeConfig.setDictionary(item.id, enabled: true)
                    RimeConfig.redeploy { m in status = m }
                    reload()
                }
            }
        } else {
            RimeConfig.setDictionary(item.id, enabled: on)
            RimeConfig.redeploy { m in status = m }
            reload()
        }
    }
}

/// 卡片内的分隔线（与设置页一致）
private var fieldDivider: some View { M3Divider() }

// MARK: - 可复用控件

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
            HStack(spacing: Theme.Metric.spacing8) {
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
            .clipShape(RoundedRectangle(cornerRadius: Theme.Metric.selectCorner, style: .circular))
            .overlay(RoundedRectangle(cornerRadius: Theme.Metric.selectCorner, style: .circular)
                .stroke(open ? Theme.fieldOutlineFocused : Theme.fieldOutline,
                        lineWidth: Theme.Metric.hairlineWidth))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .hoverLayer(Theme.Metric.selectCorner)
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
                    HStack(spacing: Theme.Metric.spacing8) {
                        Text(label(opt)).font(Theme.Font.body).foregroundStyle(Theme.onSurface).lineLimit(1)
                        Spacer(minLength: Theme.Metric.spacing8)
                        if opt == selection {
                            Image(systemName: "checkmark")
                                .font(.system(size: Theme.Metric.selectCheck, weight: .semibold))
                                .foregroundStyle(Theme.accent)
                        }
                    }
                    .padding(.horizontal, Theme.Metric.menuItemPaddingH)
                    .frame(height: Theme.Metric.menuItemHeight)
                    .background(opt == hovered ? Theme.surfaceContainerHighest
                                : (opt == selection ? Theme.surfaceContainerHighest.opacity(Theme.Metric.borderOpacity) : Color.clear))
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Metric.menuItemCorner, style: .circular))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .onHover { hovered = $0 ? opt : (hovered == opt ? nil : hovered) }
            }
        }
        .padding(Theme.Metric.menuPadding)
        .background(Theme.surfaceContainerHigh)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Metric.menuCorner, style: .circular))
        .overlay(RoundedRectangle(cornerRadius: Theme.Metric.menuCorner, style: .circular)
            .stroke(Theme.cardOutline, lineWidth: Theme.Metric.hairlineWidth))
        .modifier(MenuElevation())
    }
}

/// 菜单浮层阴影：官方 md-comp-menu 的 container-elevation = level2。
/// M3 的 elevation 是双层 box-shadow（环境层 + 键光层），SwiftUI 的 .shadow 不带 spread，
/// 这里按 M3.Elevation.level2 的 y/blur 落两层，量级与官方一致。
struct MenuElevation: ViewModifier {
    func body(content: Content) -> some View {
        let a = M3.Elevation.level2.ambient
        let k = M3.Elevation.level2.key
        content
            .shadow(color: .black.opacity(a.alpha), radius: a.blur, x: 0, y: a.y)
            .shadow(color: .black.opacity(k.alpha), radius: k.blur, x: 0, y: k.y)
    }
}

/// M3 列表分隔线：官方 md-comp-divider —— 线宽 1px，左右各缩进 16px
/// （md-comp-list.divider-leading/trailing-space），与卡片内容对齐。
///
/// 只用于**横向**列表分隔。竖线请直接用 1px 宽 Rectangle：
/// 本组件内部是 Rectangle，在 HStack 里会按矩形抢占宽度，把相邻区域挤掉。
struct M3Divider: View {
    var body: some View {
        Rectangle()
            .fill(Theme.divider)
            .frame(height: M3.Divider.thickness)
            .padding(.horizontal, M3.Divider.inset)
    }
}

/// 分组卡：surface-container 底 + outline 描边 + 圆角
struct GroupCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) { content }
            .background(Theme.surfaceContainer)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Metric.cornerRadius, style: .circular))
            .overlay(RoundedRectangle(cornerRadius: Theme.Metric.cornerRadius, style: .circular)
                .stroke(Theme.cardOutline, lineWidth: Theme.Metric.hairlineWidth))
    }
}

/// 开关行：小号原生 Toggle(.switch) + 朱红 tint
struct ToggleRow: View {
    let title: String
    @Binding var isOn: Bool
    @State private var hoverSwitch = false
    var body: some View {
        HStack {
            Text(title).font(Theme.Font.body).foregroundStyle(Theme.onSurface)
            Spacer()
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(Theme.accent)
                .scaleEffect(Theme.Metric.nativeSwitchScale)
                .frame(width: Theme.Metric.nativeSwitchW * Theme.Metric.nativeSwitchScale,
                    height: Theme.Metric.nativeSwitchH * Theme.Metric.nativeSwitchScale)
                .padding(Theme.Metric.switchHaloPadding)
                .background(Capsule().fill(Theme.onSurface.opacity(hoverSwitch ? Theme.Metric.switchHaloOpacity : 0)))
                .onHover { hoverSwitch = $0 }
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
                Image(systemName: "chevron.right").font(.system(size: Theme.Metric.navChevron, weight: .semibold))
                    .foregroundStyle(Theme.onSurfaceVariant)
            }
            .padding(.horizontal, Theme.Metric.rowPaddingH)
            .padding(.vertical, Theme.Metric.rowPaddingV)
            .frame(minHeight: Theme.Metric.rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverLayer()
    }
}

/// 词库条目
struct DictRowModel: Identifiable {
    let id: String          // 词库名（文件名去扩展名）
    let title: String
    var installed: Bool     // 本地已有文件
    var enabled: Bool       // 已在 import_tables 生效
    let online: Bool        // 需下载
}

/// 词库开关行
struct DictToggleRow: View {
    let item: DictRowModel
    let onToggle: (Bool) -> Void
    @State private var hoverSwitch = false
    var body: some View {
        HStack {
            Text(item.title).font(Theme.Font.body).foregroundStyle(Theme.onSurface)
            if item.online && !item.installed {
                Text("需下载").font(Theme.Font.small).foregroundStyle(Theme.onSurfaceVariant)
            }
            Spacer()
            Toggle("", isOn: Binding(get: { item.enabled }, set: { onToggle($0) }))
                .labelsHidden().toggleStyle(.switch).tint(Theme.accent)
                .scaleEffect(Theme.Metric.nativeSwitchScale).frame(width: Theme.Metric.nativeSwitchW * Theme.Metric.nativeSwitchScale,
                    height: Theme.Metric.nativeSwitchH * Theme.Metric.nativeSwitchScale)
                .padding(Theme.Metric.switchHaloPadding)
                .background(Capsule().fill(Theme.onSurface.opacity(hoverSwitch ? Theme.Metric.switchHaloOpacity : 0)))
                .onHover { hoverSwitch = $0 }
        }
        .padding(.horizontal, Theme.Metric.rowPaddingH)
        .padding(.vertical, Theme.Metric.rowPaddingV)
        .frame(minHeight: Theme.Metric.rowHeight)
    }
}
