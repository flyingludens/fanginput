import Cocoa

// 面板基准测试的最小桩：只提供 CandidatePanel 读的几项，其他一律最小实现。
enum Prefs {
    static var animationsEnabled = false   // 基准只测重建/布局，不测动画
    static var asciiPunct = false
}
enum RimeConfig {
    static let rowsPerPage = 4
    static let columns = 6
}

extension Prefs {
    static var themeColor: String { "000000" }
}
