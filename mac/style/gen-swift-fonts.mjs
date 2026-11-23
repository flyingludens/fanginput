#!/usr/bin/env node
// 生成 app 的 SwiftUI 字号枚举（app 专属，已从样式库搬来本仓）。
// 真源 mac/style/fonts.json → mac/Sources/Material/SwiftUIThemeFonts.swift。
import { readFileSync, writeFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import { dirname, join } from 'node:path'
const HERE = dirname(fileURLToPath(import.meta.url))
const fonts = JSON.parse(readFileSync(join(HERE, 'fonts.json'), 'utf8'))
const WEIGHTS = new Set(['regular', 'medium', 'semibold', 'bold'])
const lines = ['import SwiftUI', '', '/// ⚠️ 本文件由 mac/style/gen-swift-fonts.mjs 从 mac/style/fonts.json 自动生成，勿手改。', 'enum SwiftUIThemeFonts {']
for (const [name, f] of Object.entries(fonts)) {
  if (name === '_doc' || !f) continue
  if (typeof f.size !== 'number') throw new Error(`fonts.${name} 缺 size`)
  const w = WEIGHTS.has(f.weight) ? f.weight : 'regular'
  lines.push(`    static let ${name} = SwiftUI.Font.system(size: ${f.size}, weight: .${w})`)
}
lines.push('}', '')
writeFileSync(join(HERE, '..', 'Sources', 'Material', 'SwiftUIThemeFonts.swift'), lines.join('\n'))
console.log('已生成 SwiftUIThemeFonts.swift')
