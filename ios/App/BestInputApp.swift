import SwiftUI

@main
struct BestInputApp: App {
    var body: some Scene {
        WindowGroup { ContentView() }
    }
}

struct ContentView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("小方输入法")
                .font(.title.bold())
            Text("iOS 键盘扩展 · 词库来自本机编译的 rime-ice/万象词库（8 万词条，内嵌离线）")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 10) {
                step("1", "设置 → 通用 → 键盘 → 键盘 → 添加新键盘…")
                step("2", "选择「小方输入法」")
                step("3", "切到它（地球键长按），开始打拼音：候选栏点词上屏，空格上屏首选，回车上屏原文")
            }
            .padding()
            .background(.secondary.opacity(0.15), in: RoundedRectangle(cornerRadius: 10))

            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            } label: {
                Label("打开系统设置", systemImage: "gear")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .padding(.top, 6)

            Text("说明：不需要「允许完全访问」——词库内嵌、学习数据只存在键盘自己的沙盒里，不上传任何内容。没有整句解码，先打词组。")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding()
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
