/**
 * Swift 侧令牌边界校验：保证"值来自官方源"这条链路不断。
 *
 * 守三件事：
 *  1) MdTokens.swift 与生成器输出一致（防止手改生成文件、或官方值变了忘了重跑）。
 *  2) 定制层（AppKitTheme.swift / SwiftUITheme.swift）里每个定值都带 /// 说明——允许定制，
 *     但必须写清"是什么、为什么官方没有"。没有注释的裸值 = 没留痕的漂移点。
 *  3) 其余视图/控制器代码只许引用 MD.* / AppKitTheme.* / SwiftUITheme.*；确实必须写死的，
 *     在 swift-token-registry.mjs 登记理由。
 *
 * 为什么需要它：MD 在 macOS 没有官方实现（Google 只出规范，iOS 库 2021 年归档），
 * 这套 AppKit 移植层是手写的。手写就会漂——今天 `lineWidth: 1`，明天官方改 1.5，
 * 没人知道。校验器把"漂"变成一条报错。
 *
 * 用法：node tools/check-swift-tokens.mjs
 *      MD_NO_REGISTRY=1 node tools/check-swift-tokens.mjs   （忽略登记表，列出全部违规）
 */
import { readFileSync, readdirSync, statSync, mkdtempSync } from 'node:fs'
import { join, relative } from 'node:path'
import { tmpdir } from 'node:os'
import { execFileSync } from 'node:child_process'
import { findSwiftSources, ROOT } from './swift-paths.mjs'
import { REGISTRY as FULL_REGISTRY } from './swift-token-registry.mjs'

const REGISTRY = process.env.MD_NO_REGISTRY ? [] : FULL_REGISTRY

let ok = true
const fail = (m) => { console.log('FAIL  ' + m); ok = false }
const pass = (m) => console.log('PASS  ' + m)
const warn = (m) => console.log('WARN  ' + m)

const SRC = findSwiftSources()

/** 生成文件：裸值就是它的本职，不扫描。 */
const GENERATED = new Set(['Material/MdTokens.swift', 'Material/SwiftUIThemeFonts.swift', 'Material/FdLayout.swift'])
/** 定制层：允许定值，但每个数值必须有 /// 说明。 */
const CUSTOMIZATION = new Set(['Material/AppKitTheme.swift', 'Material/SwiftUITheme.swift'])
/** 归档的旧实现，不编译也不扫描。 */
const SKIP_DIRS = new Set(['_legacy_fang'])

function swiftFiles(dir, out = []) {
  if (!dir) return out
  for (const name of readdirSync(dir)) {
    const p = join(dir, name)
    if (statSync(p).isDirectory()) {
      if (SKIP_DIRS.has(name)) continue
      swiftFiles(p, out)
    } else if (p.endsWith('.swift')) {
      out.push(p)
    }
  }
  return out
}

/** 去掉注释做扫描（注释里的数字不该报错）。行号保持不变。 */
function stripComments(src) {
  return src.replace(/\/\*[\s\S]*?\*\//g, (m) => m.replace(/[^\n]/g, ' '))
            .replace(/\/\/[^\n]*/g, '')
}

// ---------------------------------------------------------------------------
// 1) 生成文件同步性：重跑生成器到临时路径，逐字节比对
// ---------------------------------------------------------------------------
const tmp = mkdtempSync(join(tmpdir(), 'm3tok-'))
const tmpOut = join(tmp, 'MdTokens.swift')
try {
  execFileSync(process.execPath, [join(ROOT, 'tools/gen-swift-tokens.mjs')], {
    env: { ...process.env, MD_OUT: tmpOut },
    stdio: 'pipe',
  })
  const live = readFileSync(join(ROOT, 'dist/swift/MdTokens.swift'), 'utf8')
  const fresh = readFileSync(tmpOut, 'utf8')
  if (live === fresh) {
    pass('MdTokens.swift 与官方源生成结果一致（无手改、未过期）')
  } else {
    const liveLines = live.split('\n')
    const freshLines = fresh.split('\n')
    const diffs = []
    for (let i = 0; i < Math.max(liveLines.length, freshLines.length); i++) {
      if (liveLines[i] !== freshLines[i]) {
        diffs.push(`  第 ${i + 1} 行\n    当前: ${liveLines[i] ?? '(缺行)'}\n    应为: ${freshLines[i] ?? '(缺行)'}`)
      }
      if (diffs.length >= 5) break
    }
    fail('MdTokens.swift 与生成器输出不一致（被手改，或官方值已变但没重跑）：\n' + diffs.join('\n') +
         '\n  修法：node tools/gen-swift-tokens.mjs')
  }
} catch (e) {
  fail('无法重跑生成器做同步校验：' + (e.stderr?.toString() || e.message))
}

// ---------------------------------------------------------------------------
// 2) 会承载样式数值的调用位置
// ---------------------------------------------------------------------------
const STYLE_SITES = [
  /\.frame\(([^)]*)\)/g,
  /\.padding\(([^)]*)\)/g,
  /\.cornerRadius\(([^)]*)\)/g,
  /\.shadow\(([^)]*)\)/g,
  /\.offset\(([^)]*)\)/g,
  /\.scaleEffect\(([^)]*)\)/g,
  /\.spacing\(([^)]*)\)/g,
  /\blineWidth:\s*([^,)\n]+)/g,
  /\bradius:\s*([^,)\n]+)/g,
  /\bspacing:\s*([^,)\n]+)/g,
  /\b(width|height|minHeight|minWidth|maxWidth):\s*([0-9][^,)\n]*)/g,
]

/** 颜色字面量：MD 的颜色必须走令牌，任何直接构造都算裸值。 */
const COLOR_SITES = [
  /NSColor\(srgbRed:[^)]*\)/g,
  /NSColor\(red:[^)]*\)/g,
  /NSColor\(calibratedRed:[^)]*\)/g,
  /Color\(red:[^)]*\)/g,
  /Color\(white:[^)]*\)/g,
  /\bNSColor\.(white|black|gray|lightGray|darkGray)\b/g,
  /\bColor\.(white|black|gray)\b/g,
]

/**
 * 字号：必须走 SwiftUITheme.Font.*（SwiftUI）或 AppKitTheme.font/fontRaw（AppKit）。
 * 为什么要单列一条：MD 的字阶是 Web px（label-large=14），macOS 正文是 13pt。
 * 直接写 .system(size: MD.Component.buttonLabelSize) 会绕过 AppKitTheme.pt 的映射，
 * 让那个控件比同屏其它文字大一号——这正是"按钮文字比标签大"那次返工的成因。
 * 唯一合法的字号来源：SwiftUITheme.Font（已含映射结果）与 AppKitTheme.font/fontRaw。
 */
const FONT_SITES = [
  /\.system\(size:\s*([^,)\n]+)/g,
  /\.font\(([^)]*size:[^)]*)\)/g,
]

/**
 * 分隔线：必须用 MdDivider（官方 md-comp-divider：outline-variant + 1px + 左右 16 缩进）。
 * 裸 Divider() 会拿到系统默认样式（半透明、无缩进），与卡片内容对不齐，
 * 且颜色跟其它描边不成一套——这是"分割线颜色不统一"那次返工的成因。
 */
const DIVIDER_SITES = [/\bDivider\(\)/g]

/** 参数里挑出裸数字。0 不报（无样式含义）。 */
function bareNumbers(argText) {
  const out = []
  for (const m of argText.matchAll(/(?<![\w.$])(\d+(?:\.\d+)?)(?![\w.])/g)) {
    if (Number(m[1]) === 0) continue
    out.push(m[1])
  }
  return out
}

// ---------------------------------------------------------------------------
// 3) 扫描
// ---------------------------------------------------------------------------
const files = swiftFiles(SRC)
const violations = []      // 非定制层：未登记裸值
const undocumented = []    // 定制层：数值常量缺说明
const registryHits = new Map(REGISTRY.map((r) => [r, 0]))

for (const path of files) {
  const rel = relative(SRC, path)
  if (GENERATED.has(rel)) continue

  const raw = readFileSync(path, 'utf8')
  const rawLines = raw.split('\n')
  const srcLines = stripComments(raw).split('\n')

  if (CUSTOMIZATION.has(rel)) {
    // 定制层：找 `static ... = 数字` 或 `= CGSize(...)` 这类定值，检查上方有没有 /// 说明。
    for (let i = 0; i < rawLines.length; i++) {
      const line = rawLines[i]
      const isConst = /^\s*(static\s+(let|var)\s+\w+\s*(:\s*[\w.]+)?\s*=)/.test(line)
      if (!isConst) continue
      // 值里得有裸数字（引用 MD.* 的不算定值）
      const rhs = line.slice(line.indexOf('=') + 1)
      if (!/\d/.test(rhs)) continue
      if (/Md\.|AppKitTheme\.|SwiftUITheme\./.test(rhs) && !/=\s*[\d.]+\s*$/.test(rhs) && !/CGSize\(/.test(rhs)) continue
      // 向上找最近的注释行（跳过空行）
      let j = i - 1
      while (j >= 0 && rawLines[j].trim() === '') j--
      const above = j >= 0 ? rawLines[j].trim() : ''
      if (above.startsWith('///') || above.startsWith('//')) continue
      undocumented.push({ rel, line: i + 1, text: line.trim() })
    }
    continue
  }

  // 其他文件：裸值必须登记
  for (let i = 0; i < srcLines.length; i++) {
    const line = srcLines[i]
    const lineText = rawLines[i]
    const record = (snippet) => {
      const hit = REGISTRY.find((r) => r.file === rel && lineText.includes(r.pattern))
      if (hit) { registryHits.set(hit, registryHits.get(hit) + 1); return }
      violations.push({ rel, line: i + 1, snippet: snippet.trim(), text: lineText.trim() })
    }
    for (const re of STYLE_SITES) {
      re.lastIndex = 0
      for (const m of line.matchAll(re)) {
        const arg = m[2] !== undefined ? m[2] : m[1]
        if (arg === undefined) continue
        const nums = bareNumbers(arg)
        if (nums.length) record(`${m[0]}  → 裸值 ${nums.join(', ')}`)
      }
    }
    for (const re of COLOR_SITES) {
      re.lastIndex = 0
      for (const m of line.matchAll(re)) record(`${m[0]}  → 直接构造颜色`)
    }
    for (const re of FONT_SITES) {
      re.lastIndex = 0
      for (const m of line.matchAll(re)) {
        const arg = m[1]
        // 合法来源一：文本字号走 SwiftUITheme.Font.* / AppKitTheme.font / AppKitTheme.fontRaw
        if (/SwiftUITheme\.Font\.|AppKitTheme\.font/.test(arg)) continue
        // 合法来源二：图标尺寸（chevron/checkmark/gear 等）不是文本字阶，走 Metric.* 或 MD.Component.icon*
        // ——图标大小取决于所在控件，与正文行高无关，套 px→pt 的文本映射反而错。
        if (/SwiftUITheme\.Layout\.|AppKitTheme\.Metrics\./.test(arg)) continue
        if (/Md\.Component\.icon|Md\.Navigation\.icon/.test(arg)) continue
        // 剩下的才是违规：直接吃 MD 的 Web 文本 px，或裸数字
        if (/Md\./.test(arg)) {
          record(`${m[0]}  → 直接用 MD 的 Web 文本 px，绕过 AppKitTheme.pt 映射`)
        } else {
          record(`${m[0]}  → 裸字号`)
        }
      }
    }
    for (const re of DIVIDER_SITES) {
      re.lastIndex = 0
      for (const m of line.matchAll(re)) record(`${m[0]}  → 裸 Divider，应使用 MdDivider`)
    }
  }
}

if (violations.length === 0) {
  pass(`业务代码无未登记裸样式值（扫描 ${files.length} 个文件，登记 ${REGISTRY.length} 条）`)
} else {
  fail(`发现 ${violations.length} 处未登记的裸样式值：`)
  for (const v of violations) {
    console.log(`  ${v.rel}:${v.line}`)
    console.log(`    ${v.snippet}`)
    console.log(`    源码: ${v.text}`)
  }
  console.log('\n  两种修法：')
  console.log('   1) 引用令牌：MD.Spacing.s16 / SwiftUITheme.Layout.spacing16 / SwiftUITheme.accent …')
  console.log('   2) MD 确实没有该角色时，在 tools/swift-token-registry.mjs 登记「是什么/为什么/值从哪来」')
}

if (undocumented.length === 0) {
  pass('定制层（AppKitTheme/SwiftUITheme）每个定值都带说明')
} else {
  fail(`定制层有 ${undocumented.length} 处定值缺说明（必须有 /// 写清是什么、为什么官方没有）：`)
  for (const u of undocumented) console.log(`  ${u.rel}:${u.line}  ${u.text}`)
}

// 登记表里没被命中的条目：值改了或代码删了，留痕过期，提示清理。
const stale = [...registryHits.entries()].filter(([, n]) => n === 0).map(([r]) => r)
if (stale.length) {
  warn(`登记表有 ${stale.length} 条未命中（值已改或代码已删，建议清理）：`)
  for (const r of stale) console.log(`  ${r.file}  ←  "${r.pattern}"`)
}

console.log(ok ? '\nSwift 令牌边界校验通过' : '\nSwift 令牌边界校验失败')
process.exit(ok ? 0 : 1)
