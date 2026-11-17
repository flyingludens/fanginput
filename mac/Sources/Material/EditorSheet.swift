import SwiftUI

/// 编辑模型弹窗（SwiftUI sheet）。字段 + 预设 + 测试连接 + 拉取模型 + 保存/取消/删除。
struct EditorSheet: View {
    let target: ModelConfigView.EditTarget
    let onSave: (ModelProfile, String) -> Void
    let onDelete: (() -> Void)?

    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var endpoint: String
    @State private var key: String
    @State private var model: String
    @State private var provider = 0
    @State private var status: String?
    @State private var busy = false
    @State private var providerMenuOpen = false

    init(target: ModelConfigView.EditTarget,
         onSave: @escaping (ModelProfile, String) -> Void,
         onDelete: (() -> Void)?) {
        self.target = target
        self.onSave = onSave
        self.onDelete = onDelete
        let p = target.profile
        _name = State(initialValue: p?.name ?? "")
        _endpoint = State(initialValue: p?.endpoint ?? "https://api.openai.com/v1/chat/completions")
        _key = State(initialValue: target.key)
        _model = State(initialValue: p?.model ?? "gpt-4o-mini")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Metric.spacing16) {
            GroupCard {
                FieldRow(label: "提供商") {
                    SelectTrigger(label: provider == 0 ? "OpenAI 兼容" : "自定义", open: providerMenuOpen) {
                        providerMenuOpen.toggle()
                    }
                    .frame(width: Theme.Metric.menuMinWidth)
                    .anchorPreference(key: SelectAnchorKey.self, value: .bounds) { $0 }
                }
                fieldDivider
                FieldRow(label: "端点") { TextField("", text: $endpoint).m3Field() }
                fieldDivider
                FieldRow(label: "密钥") { SecureField("", text: $key).m3Field() }
                fieldDivider
                FieldRow(label: "模型") { TextField("", text: $model).m3Field() }
            }

            if let status {
                Text(status).font(Theme.Font.small).foregroundStyle(Theme.onSurfaceVariant)
            }

            HStack(spacing: Theme.Metric.spacing8) {
                M3Button(title: "拉取模型", variant: .text, enabled: !busy) { fetchModels() }
                M3Button(title: "测试连接", variant: .text, enabled: !busy) { testConnection() }
                if let onDelete {
                    M3Button(title: "删除", variant: .text, destructive: true) { onDelete(); dismiss() }
                }
                Spacer()
                M3Button(title: "取消", variant: .text) { dismiss() }
                M3Button(title: "保存", variant: .filled, isDefault: true) { save() }
            }
        }
        .padding(Theme.Metric.panelPadding)
        .frame(width: Theme.Metric.editorContentWidth)
        .background(Theme.surface)
        .overlayPreferenceValue(SelectAnchorKey.self) { anchor in
            GeometryReader { proxy in
                if providerMenuOpen, let anchor {
                    let r = proxy[anchor]
                    ZStack(alignment: .topLeading) {
                        Color.black.opacity(Theme.Metric.hitTestOpacity)
                            .contentShape(Rectangle())
                            .onTapGesture { providerMenuOpen = false }
                        SelectMenu(
                            options: [0, 1],
                            label: { $0 == 0 ? "OpenAI 兼容" : "自定义" },
                            selection: Binding(get: { provider }, set: { v in provider = v; if v == 0 { applyPreset() } }),
                            onPick: { providerMenuOpen = false }
                        )
                        .frame(width: max(r.width, Theme.Metric.menuMinWidth))
                        .offset(x: r.minX, y: r.maxY + Theme.Metric.spacing4)
                    }
                }
            }
        }
    }

    private var fieldDivider: some View { M3Divider() }

    private func applyPreset() {
        if endpoint.trimmingCharacters(in: .whitespaces).isEmpty {
            endpoint = "https://api.openai.com/v1/chat/completions"
        }
        if model.trimmingCharacters(in: .whitespaces).isEmpty { model = "gpt-4o-mini" }
        if name.trimmingCharacters(in: .whitespaces).isEmpty { name = model }
    }

    private func save() {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let e = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { status = "请填写名称"; return }
        guard !e.isEmpty else { status = "请填写端点"; return }
        let profile = ModelProfile(id: target.id, name: n, endpoint: e,
                                   model: model.trimmingCharacters(in: .whitespaces).isEmpty ? "gpt-4o-mini" : model)
        onSave(profile, key.trimmingCharacters(in: .whitespacesAndNewlines))
        dismiss()
    }

    private func endpointURL() -> URL? {
        let raw = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: raw), url.scheme == "https", url.host != nil else { return nil }
        return url
    }

    private func testConnection() {
        guard let url = endpointURL() else { status = "端点是空的或不是合法 https"; return }
        let k = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !k.isEmpty else { status = "密钥为空"; return }
        let m = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !m.isEmpty else { status = "模型为空"; return }
        busy = true; status = "测试中…"
        ModelNet.testConnection(url: url, key: k, model: m) { result in
            busy = false; status = result
        }
    }

    private func fetchModels() {
        guard let url = endpointURL() else { status = "端点是空的或不是合法 https"; return }
        let k = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !k.isEmpty else { status = "密钥为空"; return }
        busy = true; status = "拉取模型列表…"
        ModelNet.fetchModels(url: url, key: k) { result in
            busy = false
            switch result {
            case .success(let first):
                model = first
                if name.trimmingCharacters(in: .whitespaces).isEmpty { name = first }
                status = "已填入第一个模型（可手动改）"
            case .failure(let err):
                status = err.localizedDescription
            }
        }
    }
}

/// 字段行：固定标签列 + 控件。
/// 标签色与行高跟设置页的行完全一致（onSurface + rowHeight），否则两处看起来不是一套界面。
struct FieldRow<Content: View>: View {
    let label: String
    @ViewBuilder var content: Content
    var body: some View {
        HStack(spacing: Theme.Metric.spacing8) {
            Text(label).font(Theme.Font.body).foregroundStyle(Theme.onSurface)
                .frame(width: Theme.Metric.fieldLabelWidth, alignment: .leading)
            content
        }
        .padding(.horizontal, Theme.Metric.rowPaddingH)
        .padding(.vertical, Theme.Metric.rowPaddingV)
        .frame(minHeight: Theme.Metric.rowHeight)
    }
}

/// 模型网络请求（从原 ModelConfigWindow 抽出，供 SwiftUI 视图调用）
enum ModelNet {
    static func testConnection(url: URL, key: String, model: String,
                               completion: @escaping (String) -> Void) {
        var req = URLRequest(url: url)
        req.httpMethod = "POST"; req.timeoutInterval = 10
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        let body: [String: Any] = [
            "model": model,
            "messages": [["role": "user", "content": "ping"]],
            "max_tokens": 1,
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        let started = Date()
        URLSession.shared.dataTask(with: req) { _, response, error in
            let ms = Int(Date().timeIntervalSince(started) * 1000)
            DispatchQueue.main.async {
                if let error { completion("连接失败：\(error.localizedDescription)") }
                else if let code = (response as? HTTPURLResponse)?.statusCode {
                    completion((200..<300).contains(code) ? "连接成功 · \(ms)ms" : "连接失败：HTTP \(code)")
                } else { completion("连接失败") }
            }
        }.resume()
    }

    static func fetchModels(url: URL, key: String,
                            completion: @escaping (Result<String, Error>) -> Void) {
        var base = url.absoluteString
        if let r = base.range(of: "/chat/completions") { base = String(base[..<r.lowerBound]) }
        guard let modelsURL = URL(string: base + "/models") else {
            completion(.failure(NSError(domain: "", code: -1, userInfo: [NSLocalizedDescriptionKey: "无法推导 /models 地址"])))
            return
        }
        var req = URLRequest(url: modelsURL)
        req.timeoutInterval = 10
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        URLSession.shared.dataTask(with: req) { data, response, error in
            DispatchQueue.main.async {
                if let error { completion(.failure(error)); return }
                if let code = (response as? HTTPURLResponse)?.statusCode, !(200..<300).contains(code) {
                    completion(.failure(NSError(domain: "", code: code, userInfo: [NSLocalizedDescriptionKey: "拉取失败：HTTP \(code)"]))); return
                }
                guard let data,
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let list = obj["data"] as? [[String: Any]],
                      let first = list.compactMap({ $0["id"] as? String }).first else {
                    completion(.failure(NSError(domain: "", code: -1, userInfo: [NSLocalizedDescriptionKey: "没有取到模型"]))); return
                }
                completion(.success(first))
            }
        }.resume()
    }
}

/// 与设置页一致的字段外观：surfaceContainerHigh + 圆角 + 细描边（无系统 roundedBorder）
extension View {
    func m3Field() -> some View {
        self
            .textFieldStyle(.plain)
            .font(Theme.Font.body)
            .foregroundStyle(Theme.onSurface)
            .padding(.horizontal, Theme.Metric.fieldInnerPaddingH)
            .frame(height: Theme.Metric.controlHeight)
            .background(Theme.surfaceContainerHigh)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Metric.selectCorner, style: .circular))
            .overlay(RoundedRectangle(cornerRadius: Theme.Metric.selectCorner, style: .circular)
                .stroke(Theme.fieldOutline, lineWidth: Theme.Metric.hairlineWidth))
    }
}
