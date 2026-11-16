// iOS App 图标：纯黑满幅背景（无边框无圆角，系统自己上遮罩）+ 篆体「方」。
// 字体与画法沿用 mac/tools/make_icon.swift 的设计（字体 OFL 1.1，随仓库分发）。
import AppKit
import CoreText

let otf = URL(fileURLWithPath: "assets/fonts/Chine-Culture-Xiaozhuan.otf")
CTFontManagerRegisterFontsForURL(otf as CFURL, .process, nil)
let family = "ChineCulture-Xiaozhuan"

let size: CGFloat = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024,
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = NSSize(width: size, height: size)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

NSColor.black.setFill()
NSRect(x: 0, y: 0, width: size, height: size).fill()

guard let font = NSFont(name: family, size: size * 0.74) else {
    fputs("字体注册失败：\(family)\n", stderr); exit(1)
}
let str = NSAttributedString(string: "方", attributes: [
    .font: font,
    .foregroundColor: NSColor(calibratedWhite: 0.97, alpha: 1),
])
let bounds = str.size()
str.draw(at: NSPoint(x: (size - bounds.width) / 2,
                     y: (size - bounds.height) / 2 + size * 0.02))
NSGraphicsContext.restoreGraphicsState()
let png = rep.representation(using: .png, properties: [:])!
let out = "ios/App/Assets.xcassets/AppIcon.appiconset/icon1024.png"
try! png.write(to: URL(fileURLWithPath: out))
print("written: \(out)")
