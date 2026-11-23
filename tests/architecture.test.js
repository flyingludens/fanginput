/**
 * 架构测试：守 AGENTS.md 里写明的架构决定，检查源码/产物是否偏离。
 *
 * 每条测试对应 AGENTS.md 的一句决定，测试名标出出处。
 * 判据全是静态写法（名字/路径/集合/一致性），不测运行时状态。
 *
 * 用法：node --test --test-force-exit tests/architecture.test.js
 */
import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync, readdirSync, statSync, existsSync } from 'node:fs'
import { join } from 'node:path'

const ROOT = new URL('..', import.meta.url).pathname
const SRC = join(ROOT, 'mac/Sources')
const WEB = join(ROOT, 'mac/build/BestInput.app/Contents/Resources/web')
const STYLE_DIST = join(process.env.HOME, 'Projects/fang-material-style/dist')

function walk(dir, out = []) {
  if (!existsSync(dir)) return out
  for (const name of readdirSync(dir)) {
    const p = join(dir, name)
    if (statSync(p).isDirectory()) walk(p, out)
    else out.push(p)
  }
  return out
}
const swiftFiles = (d = SRC) => walk(d).filter((f) => f.endsWith('.swift'))
const rel = (p) => p.replace(ROOT, '')

// 出处：AGENTS.md「WKWebView 加载 mac/Resources/web/… 输入法本体仍是原生 AppKit」
// 架构决定：WKWebView 只在设置窗/模型窗，输入法本体（候选/润色/控制器）保持原生。
test('WebKit 只在设置窗与模型窗，不进输入法本体（AGENTS.md 样式来源）', () => {
  const allowed = new Set(['SettingsWebView.swift', 'ModelEditorWindow.swift'])
  for (const f of swiftFiles()) {
    const text = readFileSync(f, 'utf8')
    if (/import WebKit|\bWKWebView\b/.test(text)) {
      assert.ok(allowed.has(f.split('/').pop()), `${rel(f)} 用了 WebKit——输入法本体必须原生`)
    }
  }
})

// 出处：AGENTS.md「不混用 fang-style（旧克制型系统）与 fang-material-style（MD 底座）」
// 架构决定：新代码不出现旧库的令牌/类名。
test('源码与 Web 产物无 fang-style 旧令牌/类名（AGENTS.md 边界）', () => {
  const OLD = /--fang-(?:space|radius|font-size|ink|padding)-|\bfang-shell\b|\bfang-page\b|\bfang-dropdown\b/
  const files = [...swiftFiles().filter((f) => !f.includes('_legacy_fang')), ...walk(WEB)]
  for (const f of files) {
    const text = readFileSync(f, 'utf8')
    assert.ok(!OLD.test(text), `${rel(f)} 出现 fang-style 旧标识——本项目统一走 MD 底座`)
  }
})

// 出处：AGENTS.md「_legacy_fang 是归档的旧实现」（不编译不引用）
// 架构决定：活跃代码不引用归档目录里的类型。
test('活跃代码不引用 _legacy_fang 归档类型（AGENTS.md 边界）', () => {
  const legacyTypes = ['FangTokens', 'FangUI', 'FangDropdown']
  for (const f of swiftFiles().filter((p) => !p.includes('_legacy_fang'))) {
    const text = readFileSync(f, 'utf8')
    for (const t of legacyTypes) {
      assert.ok(!new RegExp(`\\b${t}\\b`).test(text), `${rel(f)} 引用了归档类型 ${t}`)
    }
  }
})

// 出处：AGENTS.md「Web 内容由样式库 dist 构建拷贝而来，不在本仓直接改 dist 产物」
// 架构决定：构建产物里的 web 资源必须与样式库 dist 逐字节一致。
test('web 产物与 fang-material-style/dist 一致（AGENTS.md 样式来源）', () => {
  const files = ['md-runtime.js', 'fang-runtime.js', 'fang-theme.css', 'fang-layout.css', 'md-styles.css', 'fang-styles.css']
  for (const f of files) {
    const a = join(WEB, f)
    const b = join(STYLE_DIST, f)
    assert.ok(existsSync(a), `缺构建产物 ${f}——先跑 mac/build.sh`)
    assert.ok(existsSync(b), `缺样式库源 ${f}`)
    assert.equal(
      readFileSync(a, 'utf8'), readFileSync(b, 'utf8'),
      `${f} 与样式库 dist 不一致——改样式去 fang-material-style，别直接改产物`
    )
  }
})

// 出处：生成 Swift（MdTokens/FangLayout/SwiftUIThemeFonts）单一真源在库 dist/swift，app 构建期拉取。
// 架构决定：本仓的生成 Swift 是构建产物，必须与库 dist/swift 逐字节一致——防止影子副本静默漂移。
test('生成 Swift 与 fang-material-style/dist/swift 一致（防影子副本漂移）', () => {
  const files = ['MdTokens.swift', 'FangLayout.swift', 'SwiftUIThemeFonts.swift']
  for (const f of files) {
    const a = join(SRC, 'Material', f)
    const b = join(STYLE_DIST, 'swift', f)
    assert.ok(existsSync(a), `缺生成 Swift ${f}——先跑 mac/build.sh（从 dist/swift 拉取）`)
    assert.ok(existsSync(b), `缺样式库生成物 dist/swift/${f}`)
    assert.equal(readFileSync(a, 'utf8'), readFileSync(b, 'utf8'), `${f} 与 dist/swift 不一致——改令牌去样式库生成，别手改`)
  }
})
