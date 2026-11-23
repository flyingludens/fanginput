import Cocoa

/// 运行时样式快照:把 NSView 树 dump 成与 standards-audit-mcp 引擎同构的 JSON。
///
/// 只取运行期能拿到的真值:字号、字重、文字色、layer 背景色、圆角、frame 尺寸。
/// 局限(诚实标注):SwiftUI 渲染进 NSHostingView 的内部视图不逐元素暴露字体/颜色,
/// 这部分取不到——SwiftUI 区域仍以源码/声明令牌为准。AppKit 视图(候选窗、润色浮层、
/// 原生设置面板)能取到真实值。
enum StyleSnapshot {

  /// NSColor → "rgb(r, g, b)" / "rgba(r, g, b, a)";非 sRGB 先转空间。
  static func rgb(_ color: NSColor?) -> String? {
    guard let color = color, let s = color.usingColorSpace(.sRGB) else { return nil }
    let r = Int((s.redComponent * 255).rounded())
    let g = Int((s.greenComponent * 255).rounded())
    let b = Int((s.blueComponent * 255).rounded())
    let a = s.alphaComponent
    if a < 0.999 {
      return "rgba(\(r), \(g), \(b), \(String(format: "%.3f", a)))"
    }
    return "rgb(\(r), \(g), \(b))"
  }

  /// NSFont 的字重 trait(约 −1..1)映射到 MD 字重档 400/500/600/700。
  static func weight(_ font: NSFont?) -> Int? {
    guard let font = font,
          let traits = font.fontDescriptor.object(forKey: .traits) as? [NSFontDescriptor.TraitKey: Any],
          let w = traits[.weight] as? CGFloat else { return nil }
    switch w {
    case ..<0.1: return 400
    case ..<0.27: return 500
    case ..<0.36: return 600
    default: return 700
    }
  }

  static func font(of view: NSView) -> NSFont? {
    if let t = view as? NSTextField { return t.font }
    if let b = view as? NSButton { return b.font }
    if let tv = view as? NSTextView { return tv.font }
    if let t = view as? NSText { return t.font }
    return nil
  }

  static func text(of view: NSView) -> String? {
    if let t = view as? NSTextField { return t.stringValue }
    if let b = view as? NSButton { return b.title }
    if let tv = view as? NSTextView { return tv.string }
    if let t = view as? NSText { return t.string }
    return nil
  }

  static func textColor(of view: NSView) -> NSColor? {
    if let t = view as? NSTextField { return t.textColor }
    if let b = view as? NSButton { return b.contentTintColor }
    if let tv = view as? NSTextView { return tv.textColor }
    return nil
  }

  /// 单个视图 → 一个节点。只有取到字体才写 fontSize/fontWeight;只有 layer 有背景才写颜色。
  static func node(_ view: NSView, path: String) -> [String: Any] {
    let f = font(of: view)
    let txt = text(of: view) ?? ""
    var styles: [String: Any] = [:]
    if let f = f {
      styles["fontSize"] = "\(Int(f.pointSize.rounded()))px"
      if let w = weight(f) { styles["fontWeight"] = "\(w)" }
    }
    if let c = rgb(textColor(of: view)) { styles["color"] = c }
    if let layer = view.layer, let bg = layer.backgroundColor {
      if let s = rgb(NSColor(cgColor: bg)) { styles["backgroundColor"] = s }
    }
    if let layer = view.layer, layer.cornerRadius > 0 {
      styles["borderRadius"] = "\(Int(layer.cornerRadius.rounded()))px"
    }
    styles["overflow"] = "visible" // AppKit 无 CSS overflow;框确定性交由 frame + clipsToBounds 判
    let cls = String(describing: type(of: view))
    return [
      "tag": cls,
      "classes": [cls],
      "path": path,
      "rect": ["w": Int(view.frame.width.rounded()), "h": Int(view.frame.height.rounded())],
      "hasText": !txt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      "styles": styles,
    ]
  }

  static func walk(_ view: NSView, prefix: String, into nodes: inout [[String: Any]]) {
    let p = prefix + " > " + String(describing: type(of: view))
    nodes.append(node(view, path: p))
    for sub in view.subviews { walk(sub, prefix: p, into: &nodes) }
  }

  static func dump(windows: [NSWindow]) -> [String: Any] {
    var nodes: [[String: Any]] = []
    for w in windows {
      guard let cv = w.contentView else { continue }
      walk(cv, prefix: "window(\(w.title))", into: &nodes)
    }
    return ["url": "native://app", "title": "native", "count": nodes.count, "nodes": nodes]
  }

  /// dump 当前所有窗口并写文件。返回是否成功。
  @discardableResult
  static func writeAll(to path: String) -> Bool {
    let snap = dump(windows: NSApplication.shared.windows)
    guard let data = try? JSONSerialization.data(withJSONObject: snap, options: [.prettyPrinted, .sortedKeys]) else {
      return false
    }
    do {
      try data.write(to: URL(fileURLWithPath: path))
      return true
    } catch {
      return false
    }
  }
}
