import AppKit
import CoreText

// 用《小篆》字体把「方」渲染成图标。字体 OFL 1.1，可商用可修改。
// 字体已入库 assets/fonts/（此前默认 /tmp 会被系统清掉——2026-11-16 字体丢失事故）
let otfPath = CommandLine.arguments.count > 1
    ? CommandLine.arguments[1]
    : URL(fileURLWithPath: (#filePath as NSString).deletingLastPathComponent)
        .appendingPathComponent("../../assets/fonts/Chine-Culture-Xiaozhuan.otf").path
let outDir = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "build/icon.iconset"

let url = URL(fileURLWithPath: otfPath)
CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)

let family = "ChineCulture-Xiaozhuan"
try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

func render(width: CGFloat, height: CGFloat, dark: Bool) -> Data? {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil,
                               pixelsWide: Int(width), pixelsHigh: Int(height),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: width, height: height)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    // 跟系统输入法图标一致：几乎撑满、圆角约为边长的 22%、中性灰底深色字，
    // 不做投影、不留大边距——那套是 App 图标（Dock）的规格，放进输入法列表会显得突兀。
    let inset = min(width, height) * 0.02
    let rect = NSRect(x: inset, y: inset, width: width - inset * 2, height: height - inset * 2)
    let radius = min(rect.width, rect.height) * 0.2237
    let bg = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    // 系统输入法列表里的图标是浅色方块 + 深色字；Dock 那张保持深底白字
    let bgColor = dark
        ? NSColor(calibratedRed: 0.10, green: 0.10, blue: 0.11, alpha: 1)
        : NSColor(calibratedWhite: 0.92, alpha: 1)
    bgColor.setFill()
    bg.fill()

    // 篆体「方」
    guard let font = NSFont(name: family, size: min(width, height) * 0.74) else { return nil }
    let attrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: dark
            ? NSColor(calibratedWhite: 0.97, alpha: 1)
            : NSColor(calibratedRed: 0.10, green: 0.10, blue: 0.11, alpha: 1),
    ]
    let str = NSAttributedString(string: "方", attributes: attrs)
    let bounds = str.size()
    str.draw(at: NSPoint(x: (width - bounds.width) / 2,
                         y: (height - bounds.height) / 2 + min(width, height) * 0.02))

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

// iconset 需要的尺寸
let variants: [(Int, String)] = [
    (16, "icon_16x16.png"), (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"), (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"), (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"), (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"), (1024, "icon_512x512@2x.png"),
]
for (px, name) in variants {
    if let data = render(width: CGFloat(px), height: CGFloat(px), dark: true) {
        try? data.write(to: URL(fileURLWithPath: outDir).appendingPathComponent(name))
    } else {
        print("渲染失败: \(name)（字体名可能不对）")
    }
}
print("已生成 \(outDir)")

// 系统设置/菜单栏里显示的是 tsInputMethodIconFileKey 指向的图，它是个长矩形，不是正方形。
// 比例参照系统输入法图标（约 1.45:1）。
let listIconPath = CommandLine.arguments.count > 3 ? CommandLine.arguments[3] : "build/InputMethodIcon.png"
// 1x 和 2x 各出一张：菜单里按点显示，Retina 屏上只有 1x 那张就会被拉大，看着糊。
// 系统输入法图标的实测规格（/System/Library/Input Methods/SCIM.app 里的 pinyin.tiff）：
//   16x16 @72dpi  +  32x32 @144dpi，正方形。照它来。
// 菜单里那个格子是 4:3 的扁矩形（实测「拼」约 25x19pt），不是正方形
if let d1 = render(width: 24, height: 18, dark: true) {
    try? d1.write(to: URL(fileURLWithPath: "build/icon1x.png"))
}
if let d2 = render(width: 48, height: 36, dark: true) {
    try? d2.write(to: URL(fileURLWithPath: "build/icon2x.png"))
}
print("已生成 1x/2x 源图")


/// 菜单栏专用：模板图（纯黑 + 透明），系统会按明暗模式自己上色。
/// 菜单栏那个格子是 16pt 正方形，和系统设置列表的扁矩形不是一回事。
func renderTemplate(width: CGFloat, height: CGFloat) -> Data? {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil,
                               pixelsWide: Int(width), pixelsHigh: Int(height),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: width, height: height)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    guard let font = NSFont(name: family, size: min(width, height) * 0.92) else { return nil }
    let str = NSAttributedString(string: "方", attributes: [
        .font: font,
        .foregroundColor: NSColor.black,
    ])
    let b = str.size()
    str.draw(at: NSPoint(x: (width - b.width) / 2, y: (height - b.height) / 2))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

if let m1 = renderTemplate(width: 16, height: 16) {
    try? m1.write(to: URL(fileURLWithPath: "build/menu1x.png"))
}
if let m2 = renderTemplate(width: 32, height: 32) {
    try? m2.write(to: URL(fileURLWithPath: "build/menu2x.png"))
}
print("已生成菜单栏模板图")


/// 系统给的格子是正方形，但里面的色块是扁的——所以画布要方，内容要扁。
/// 之前把画布直接做成扁矩形，系统会把它拉回方形，看起来又变回方块。
func renderPadded(canvas: CGFloat, height canvasH: CGFloat = 0, contentHeightRatio: CGFloat = 1.0) -> Data? {
    let ch = canvasH > 0 ? canvasH : canvas
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil,
                               pixelsWide: Int(canvas), pixelsHigh: Int(ch),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: canvas, height: ch)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let h: CGFloat = ch * contentHeightRatio
    let inset: CGFloat = 0
    let boxWidth: CGFloat = canvas
    let boxY: CGFloat = (ch - h) / 2
    let rect = NSRect(x: inset, y: boxY, width: boxWidth, height: h)
    let radius = h * 0.2237
    let bg = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    NSColor(calibratedRed: 0.10, green: 0.10, blue: 0.11, alpha: 1).setFill()
    bg.fill()

    guard let font = NSFont(name: family, size: h * 0.74) else { return nil }
    let str = NSAttributedString(string: "方", attributes: [
        .font: font,
        .foregroundColor: NSColor(calibratedWhite: 0.97, alpha: 1),
    ])
    let b = str.size()
    str.draw(at: NSPoint(x: (canvas - b.width) / 2, y: (ch - b.height) / 2))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

if let c1 = renderPadded(canvas: 22, height: 17) {
    try? c1.write(to: URL(fileURLWithPath: "build/icon1x.png"))
}
if let c2 = renderPadded(canvas: 44, height: 34) {
    try? c2.write(to: URL(fileURLWithPath: "build/icon2x.png"))
}
print("已生成正方画布 / 扁内容")
