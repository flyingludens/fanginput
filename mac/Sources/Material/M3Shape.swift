import SwiftUI

/// 圆弧圆角矩形：显式用 addArc 画四段 1/4 圆，不依赖 SwiftUI 的 Capsule / RoundedRectangle。
///
/// 为什么自己画：
/// - `RoundedRectangle(cornerRadius:style:)` 的 `.continuous` 是 Apple 的超椭圆（squircle），
///   `.circular` 虽然名义上是圆弧，但形状仍由系统路径生成，观感不可控。
/// - M3 的 `border-radius` 来自 CSS，是**纯圆弧**（1/4 圆 + 直边）。
/// - 自己画路径，形状完全可预测：改半径就是改半径，不会引入任何系统曲线。
///
/// 半径给 height/2 时退化成胶囊（M3 按钮的 corner-full）。
struct M3CornerShape: Shape {
    /// 圆角半径。实际使用时会夹到 min(radius, 短边/2)，避免半径超过半高时路径自交。
    var radius: CGFloat

    func path(in rect: CGRect) -> Path {
        let r = min(radius, min(rect.width, rect.height) / 2)
        var p = Path()

        // 上边（左 → 右）
        p.move(to: CGPoint(x: rect.minX + r, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - r, y: rect.minY))

        // 右上角：-90° → 0°
        p.addArc(center: CGPoint(x: rect.maxX - r, y: rect.minY + r),
                 radius: r,
                 startAngle: .degrees(-90), endAngle: .degrees(0),
                 clockwise: false)

        // 右边（上 → 下）
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))

        // 右下角：0° → 90°
        p.addArc(center: CGPoint(x: rect.maxX - r, y: rect.maxY - r),
                 radius: r,
                 startAngle: .degrees(0), endAngle: .degrees(90),
                 clockwise: false)

        // 下边（右 → 左）
        p.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))

        // 左下角：90° → 180°
        p.addArc(center: CGPoint(x: rect.minX + r, y: rect.maxY - r),
                 radius: r,
                 startAngle: .degrees(90), endAngle: .degrees(180),
                 clockwise: false)

        // 左边（下 → 上）
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))

        // 左上角：180° → 270°
        p.addArc(center: CGPoint(x: rect.minX + r, y: rect.minY + r),
                 radius: r,
                 startAngle: .degrees(180), endAngle: .degrees(270),
                 clockwise: false)

        p.closeSubpath()
        return p
    }
}
