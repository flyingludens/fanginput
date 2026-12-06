import Cocoa

// 候选窗基准：只测「一次 show() 花多少」，不含引擎。
// 用法：panel <轮数> [--snapshot 目录]
let app = NSApplication.shared
app.setActivationPolicy(.accessory)

func now_us() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1000.0 }
/// 本进程吃掉的 CPU 时间。这台机器上别的进程会把 wall time 拉高 5~6 倍
/// （load average 动辄十几），同一份工作的 CPU 时间才是可比的口径。
func cpu_us() -> Double {
    var ts = timespec()
    clock_gettime(CLOCK_PROCESS_CPUTIME_ID, &ts)
    return Double(ts.tv_sec) * 1e6 + Double(ts.tv_nsec) / 1000.0
}

/// 一次测量：wall 与 cpu 各记一份
struct Sample { var wall: [Double] = []; var cpu: [Double] = [] }
func measure(_ s: inout Sample, _ body: () -> Void) {
    let w0 = now_us(), c0 = cpu_us()
    body()
    s.wall.append(now_us() - w0)
    s.cpu.append(cpu_us() - c0)
}

let words = ["你好", "你们", "拟人", "霓虹", "泥泞", "尼龙", "年度", "牛肉", "奶奶", "牛奶"]
func page(_ k: Int, n: Int = 6) -> [(index: Int, word: String)] {
    (0 ..< n).map { (k * n + $0, words[(k * n + $0) % words.count] + "\(k)") }
}

let args = CommandLine.arguments
let rounds = args.count > 1 ? Int(args[1])! : 300
let snapDir: String? = args.count > 2 && args[2] == "--snapshot" ? args[3] : nil

let panel = CandidatePanel()
panel.prewarm()
let caret = NSRect(x: 200, y: 300, width: 2, height: 18)

// ① 词变了：走完整重建（每键都会发生）
var t1 = Sample()
for k in 0 ..< rounds {
    measure(&t1) {
        panel.show(items: page(k), hint: "[ ] 展开全部", near: caret,
                   expanded: false, hasMore: true)
    }
}
// ② 词没变、光标动：只重排
var t2 = Sample()
let fixed = page(0)
for k in 0 ..< rounds {
    measure(&t2) {
        panel.show(items: fixed, hint: "[ ] 展开全部",
                   near: NSRect(x: 200 + CGFloat(k % 40), y: 300, width: 2, height: 18),
                   expanded: false, hasMore: true)
    }
}
// ③ 展开态重建 24 格
var t3 = Sample()
for k in 0 ..< rounds {
    measure(&t3) {
        panel.show(items: page(k, n: 24), hint: "[ ] 切换行", near: caret,
                   expanded: true, hasMore: true)
    }
}
// ④ 高亮移动
var t4 = Sample()
panel.show(items: page(0, n: 24), hint: "", near: caret, expanded: true, hasMore: true)
for k in 0 ..< rounds * 4 {
    measure(&t4) { panel.setHighlight(k % 24) }
}
// ⑤ 展开→收起（翻页键路径）
var t5 = Sample()
for k in 0 ..< rounds {
    panel.show(items: page(k, n: 24), hint: "", near: caret, expanded: true, hasMore: true)
    measure(&t5) {
        panel.show(items: page(k), hint: "", near: caret, expanded: false, hasMore: false)
    }
}

func report(_ name: String, _ sample: Sample) {
    for (tag, raw) in [("cpu", sample.cpu), ("wall", sample.wall)] {
        let s = raw.sorted()
        let p = { (q: Double) in s[min(s.count - 1, Int(q * Double(s.count)))] }
        let mean = s.reduce(0, +) / Double(s.count)
        print(String(format: "%-22@ %-4@ n=%4d p50=%.1fµs p90=%.1fµs p99=%.1fµs mean=%.1fµs",
                     name as NSString, tag as NSString, s.count, p(0.5), p(0.9), p(0.99), mean))
    }
}
report("重建·折叠 6 格", t1)
report("只重排·光标移动", t2)
report("重建·展开 24 格", t3)
report("高亮移动", t4)
report("展开→收起", t5)

// 几何与像素基线：同一份输入必须得到同样的框大小与同样的画面
func snapshot(_ name: String) {
    guard let dir = snapDir else { return }
    panel.display()
    guard let view = panel.contentView,
          let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
    view.cacheDisplay(in: view.bounds, to: rep)
    guard let data = rep.representation(using: .png, properties: [:]) else { return }
    try? data.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name))
}
for (n, exp, tag) in [(6, false, "fold6"), (24, true, "expand24"), (18, true, "expand18"), (4, false, "fold4")] {
    panel.show(items: page(0, n: n), hint: exp ? "[ ] 切换行" : "[ ] 展开全部",
               near: caret, expanded: exp, hasMore: true)
    panel.setHighlight(0)   // 控制器每次 show 之后都会调一次；基准里也照做，两版才在同一状态上比
    let f = panel.frame
    print(String(format: "GEOM n=%2d expanded=%@ frame=%.1fx%.1f content=%.0fx%.0f rows=%d",
                 n, exp ? "y" : "n", f.width, f.height,
                 panel.contentView?.frame.width ?? 0, panel.contentView?.frame.height ?? 0,
                 panel.count))
    snapshot("\(tag).png")
}
