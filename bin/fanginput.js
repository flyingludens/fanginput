#!/usr/bin/env node
// 安装小方输入法：把 app 放进 ~/Library/Input Methods 并注册输入源。
//
// npm 装不了 macOS 输入法本身——它要落在固定目录、要被系统注册。
// 所以这个包里带的是构建好的 .pkg/.dmg，这个脚本负责调用安装器。
'use strict'

const { existsSync } = require('node:fs')
const { join } = require('node:path')
const { spawnSync } = require('node:child_process')

const pkgRoot = join(__dirname, '..')
const dist = join(pkgRoot, 'mac', 'dist')

function findArtifact(ext) {
  const { readdirSync } = require('node:fs')
  if (!existsSync(dist)) return null
  const hit = readdirSync(dist).find((f) => f.startsWith('fanginput') && f.endsWith(ext))
  return hit ? join(dist, hit) : null
}

function main() {
  if (process.platform !== 'darwin') {
    console.error('小方输入法只支持 macOS。')
    process.exit(1)
  }

  const pkg = findArtifact('.pkg')
  if (pkg) {
    console.log(`安装包：${pkg}`)
    console.log('需要管理员密码，安装到 /Library/Input Methods。')
    const r = spawnSync('sudo', ['installer', '-pkg', pkg, '-target', '/'], { stdio: 'inherit' })
    process.exit(r.status ?? 1)
  }

  const dmg = findArtifact('.dmg')
  if (dmg) {
    console.log(`没有找到 .pkg，改为打开磁盘映像：${dmg}`)
    console.log('把 fanginput.app 拖进「Input Methods」文件夹，再按提示注册输入源。')
    const r = spawnSync('open', [dmg], { stdio: 'inherit' })
    process.exit(r.status ?? 0)
  }

  console.error('这个包里没有安装产物（mac/dist 下没有 fanginput.pkg 或 fanginput.dmg）。')
  console.error('从源码安装：git clone https://github.com/flyingludens/fanginput && cd fanginput/mac && ./install.sh')
  process.exit(1)
}

main()
