import SwiftUI

/// 鼠标停留反馈：hovered 时在控件上叠一层 8% 顶色状态层（M3 state layer）。
private struct HoverLayer: ViewModifier {
    var radius: CGFloat
    @State private var on = false
    func body(content: Content) -> some View {
        content
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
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
    @State private var section: SettingsSection = .input

    var body: some View {
        HStack(spacing: 0) {
            Sidebar(selection: $section)
            Divider().overlay(Theme.outlineVariant.opacity(Theme.Metric.dividerOpacity))
            DetailPane(section: section)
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

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Metric.sectionGap) {
                Text(section.detailTitle)
                    .font(Theme.Font.title)
                    .foregroundStyle(Theme.onSurface)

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

/// 模型页：当前模型下拉 + 配置模型入口
private struct ModelPane: View {
    @State private var selectedModelID: String? = Prefs.selectedProfile?.id
    @State private var modelMenuOpen = false

    private var modelName: [String: String] {
        Dictionary(uniqueKeysWithValues: Prefs.modelProfiles.map { ($0.id, $0.name) })
    }
    private var currentModelLabel: String {
        selectedModelID.flatMap { modelName[$0] } ?? "未配置"
    }

    var body: some View {
        HStack(spacing: Theme.Metric.rowPaddingH) {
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
            .frame(maxWidth: .infinity)

            M3IconButton(systemName: "gearshape", help: "配置模型") {
                ModelConfigWindow.shared.present()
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
                            options: Prefs.modelProfiles.map { Optional($0.id) },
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
private var fieldDivider: some View {
    Divider().overlay(Theme.outlineVariant.opacity(Theme.Metric.dividerOpacity))
}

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
            .clipShape(RoundedRectangle(cornerRadius: Theme.Metric.selectCorner, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Metric.selectCorner, style: .continuous)
                .stroke(open ? Theme.accent : Theme.outline.opacity(Theme.Metric.borderOpacity), lineWidth: M3.Component.outlineWidth))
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
            .stroke(Theme.outlineVariant.opacity(Theme.Metric.menuBorderOpacity), lineWidth: M3.Component.outlineWidth))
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

/// 分组卡：surface-container 底 + outline 描边 + 圆角
struct GroupCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) { content }
            .background(Theme.surfaceContainer)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Metric.cornerRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Metric.cornerRadius, style: .continuous)
                .stroke(Theme.outlineVariant.opacity(Theme.Metric.borderOpacity), lineWidth: M3.Component.outlineWidth))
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

/// M3 filled icon button：容器 40×40 圆形、容器色主色、图标 24dp 用容器墨色；
/// 状态层 hover 8% / focus 12% / pressed 12%（官方 md-comp-filled-icon-button + md-sys-state）。
struct M3IconButton: View {
    let systemName: String
    var help: String = ""
    let action: () -> Void
    @State private var hovered = false
    @State private var pressed = false
    @FocusState private var focused: Bool

    private var stateLayerOpacity: CGFloat {
        if pressed { return M3.State.pressed }
        if focused { return M3.State.focus }
        if hovered { return M3.State.hover }
        return 0
    }

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().fill(Theme.accent)
                Circle().fill(Theme.onAccent.opacity(stateLayerOpacity))  // 官方状态层 = on-primary
                Image(systemName: systemName)
                    .font(.system(size: M3.Component.iconButtonIconSize))
                    .foregroundStyle(Theme.onAccent)
            }
            .frame(width: M3.Component.iconButtonWidth, height: M3.Component.iconButtonHeight)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .focused($focused)
        .onHover { hovered = $0 }
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in pressed = true }
                .onEnded { _ in pressed = false }
        )
        .help(help)
    }
}
