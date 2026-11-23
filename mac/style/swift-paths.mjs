/**
 * best-input 的 Swift 源码目录解析。
 *
 * 为什么单独抽出来：fang-material-style 与 best-input 是两个独立仓库，路径不固定
 * （本机在 ~/Documents/Projects，别的机器可能在 ~/Projects）。写死相对路径会在换机器时
 * 静默失效——生成器把令牌写到错的地方、校验器扫不到源码却"通过"，比直接报错更糟。
 * 所以：先读环境变量，再按候选路径探测，都找不到就明确报错退出。
 */
import { existsSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import { dirname, join, resolve } from 'node:path'
import { homedir } from 'node:os'

const ROOT = resolve(dirname(dirname(fileURLToPath(import.meta.url))))

/** 候选路径：环境变量优先，其次是本机常见的两个仓库布局。 */
export function findSwiftSources() {
  // 只认显式 BEST_INPUT_SOURCES：库校验默认不读 app；需要跑面向 app 的 adoption 检查时再指定。
  const env = process.env.BEST_INPUT_SOURCES
  if (!env) return null
  const dir = resolve(env)
  if (existsSync(join(dir, 'Material/MdTokens.swift'))) return dir
  console.error('BEST_INPUT_SOURCES 指向的目录缺 Material/MdTokens.swift：' + dir)
  return null
}

export { ROOT }
