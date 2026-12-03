import Foundation

/// 全角标点转半角。
///
/// 键盘布局是拼音布局时，`,` 这类键给的 characters 直接是全角「，」。中文上屏时按
/// 设置里的半角开关决定要不要转（Prefs.asciiPunct）；英文模式则一律转——英文里没有
/// 全角标点的使用场景。
enum Punctuation {
    private static let map: [Character: Character] = [
        "，": ",", "。": ".", "、": ",", "；": ";", "：": ":",
        "？": "?", "！": "!", "“": "\"", "”": "\"", "「": "\"", "」": "\"",
        "‘": "'", "’": "'",
        "（": "(", "）": ")", "【": "[", "】": "]", "《": "<", "》": ">",
    ]

    /// 只转标点本身，词里的汉字与字母不动。
    static func halfWidth(_ text: String) -> String {
        String(text.map { map[$0] ?? $0 })
    }
}
