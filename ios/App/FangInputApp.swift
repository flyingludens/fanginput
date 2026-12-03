import SwiftUI

@main
struct FangInputApp: App {
    var body: some Scene {
        WindowGroup { ContentView() }
    }
}

struct ContentView: View {
    @State private var settings = SharedSettings.load()

    var body: some View {
        Form {
            Section("键盘布局") {
                Picker("布局", selection: $settings.t9Enabled) {
                    Text("全键 QWERTY").tag(false)
                    Text("九键 T9").tag(true)
                }
                .pickerStyle(.segmented)
                .onChange(of: settings.t9Enabled) { _ in persist() }
                Text("切换后回到输入框即可生效，无需重启。九键：数字键对应字母，候选随按键渐进更新。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("输入") {
                Toggle("模糊音（zh↔z、n↔l）", isOn: $settings.fuzzyEnabled)
                    .onChange(of: settings.fuzzyEnabled) { _ in persist() }
                Text("关掉后精确拼写永远优先。九键/全键也可以直接在键盘底行的「九」「全」键上切换。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("反馈") {
                Toggle("按键震动", isOn: $settings.hapticsEnabled)
                    .onChange(of: settings.hapticsEnabled) { _ in persist() }
                Text("iOS 限制：震动需要在本键盘的设置里打开「允许完全访问」才生效（键盘离线不联网，开了也只是解锁触感与长按光标移动）。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("启用键盘") {
                step("1", "设置 → 通用 → 键盘 → 键盘 → 添加新键盘…")
                step("2", "第三方键盘 → 小方键盘")
                step("3", "地球键长按切到它：候选栏点词上屏，空格上屏首选，回车上屏原文")
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    Label("打开系统设置", systemImage: "gear")
                }
            }

            Section("关于") {
                LabeledContent("引擎", value: "纯 Swift 离线引擎")
                LabeledContent("词库", value: "rime-ice/万象编译，8 万词条内嵌")
                Text("词库离线、学习数据只存本机沙盒，不上传任何内容；不需要「允许完全访问」。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func persist() {
        SharedSettings.save(settings)
    }

    private func step(_ n: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(n)
                .font(.caption.bold())
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(.blue, in: Circle())
            Text(text)
        }
    }
}
