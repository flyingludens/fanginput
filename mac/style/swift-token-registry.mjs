/**
 * Swift 侧"手写值"登记表。
 *
 * 分三层，规则不同：
 *   1. MdTokens.swift —— 官方值的落地处，自动生成，裸值就是它的本职，不检查。
 *   2. AppKitTheme.swift / SwiftUITheme.swift —— 我的定制层，允许定值，但**每个数值必须带 /// 说明**
 *      （由 check-swift-tokens.mjs 强制，不需要在这里登记）。
 *   3. 其余视图/控制器代码 —— 只许引用 MD.* / AppKitTheme.* / SwiftUITheme.*，不许写裸值。
 *      确实必须写死的（MD 没有这个角色、或根本不是样式），在下面登记理由。
 *
 * 登记不是审批，是留痕：下次有人想改这个值时，先看到当初为什么这么定。
 *
 * 每条：{ file（相对 Sources/）, pattern（源码子串）, reason }
 */
export const REGISTRY = [
  // ---- 自定义语义色：MD 色彩体系里没有对应角色 ----

  // ---- 输入法浮层：MD 无对应组件 ----
  {
    file: 'PolishPanel.swift',
    pattern: 'arrowW - 1, height: 1',
    reason: '气泡箭头轮廓：用 1px 细条画尖角，MD 无 tooltip 箭头规格。',
  },
  {
    file: 'InputController.swift',
    pattern: 'width: 2, height: caret.height',
    reason:
      '插入点矩形宽 2。这是交给 IMKit 的 firstRect，只用来定位浮层锚点，' +
      '不是 UI 尺寸，MD 无对应概念。',
  },
  {
    file: 'InputController.swift',
    pattern: 'width: 2, height: r.height',
    reason: '同上（选区起点的等效矩形）。',
  },

  // ---- 测试夹具：假坐标，不是样式 ----
  {
    file: 'main.swift',
    pattern: 'NSRect(x: 420, y: 600, width: 2, height: 20)',
    reason: '--preview-* 自检用的假光标矩形，只验证浮层定位，不参与视觉。',
  },
  {
    file: 'main.swift',
    pattern: 'NSRect(x: 420, y: 500, width: 2, height: 20)',
    reason: '同上。',
  },
  {
    file: 'main.swift',
    pattern: 'NSRect(x: 200, y: 600, width: 2, height: 20)',
    reason: '同上。',
  },
  {
    file: 'main.swift',
    pattern: 'NSRect(x: 300, y: 500, width: 2, height: 20)',
    reason: '同上。',
  },

  // ---- 工具函数 ----
  {
    file: 'Material/MaterialControls.swift',
    pattern: 'b.redComponent + (t.redComponent - b.redComponent) * opacity',
    reason: '颜色混合工具：按比例插值两个已有颜色，结果不落在任何 MD 角色上，无令牌可引。',
  },

  // ---- 不可见命中层 ----
  {
    file: 'Material/SettingsView.swift',
    pattern: 'Color.black.opacity(SwiftUITheme.Layout.hitTestOpacity)',
    reason: '菜单外点关闭的透明遮罩：必须能被点击命中，故用近透明黑；不参与视觉呈现。',
  },
  {
    file: 'Material/EditorSheet.swift',
    pattern: 'Color.black.opacity(SwiftUITheme.Layout.hitTestOpacity)',
    reason: '同上。',
  },

  // ---- SwiftUITheme 门面里的字号常量（值来自 AppKitTheme.pt(for:) 的映射结果）----
]
