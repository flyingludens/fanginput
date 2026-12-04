# fanginput

简体中文 · [English](README.md)

[![npm](https://img.shields.io/npm/v/fanginput)](https://www.npmjs.com/package/fanginput)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

一款把词频学习当成显式模型、而不是写死公式的 macOS 输入法。

Rime 选词不错，但学得慢，遗忘节奏也看不见。fanginput 保留 librime 做引擎，替换打分这一层：证据按 `(应用, 编码)` 封顶，衰减用墙钟而不是用户词典写入次数，挑战者要多领先一截才能顶掉你已经有肌肉记忆的在位候选。

9000 次上屏的合成基准上，五种子，所有方案喂同一条事件流：首选命中 49.5%，Rime 现公式 38.7%；MRR 0.714 对 0.635。

## 目录

- [安装](#安装)
- [用法](#用法)
- [不支持的](#不支持的)
- [开发](#开发)
- [参与](#参与)
- [许可](#许可)

## 安装

前置条件：

- macOS 14 及以上，Apple Silicon。构建目标是 `arm64-apple-macosx14.0`，当前构建脚本不支持 Intel 机器。
- `~/Library/Rime` 下要有一套方案。引擎需要 `~/Library/Rime/default.yaml` 才会出候选，本仓库不分发方案——fanginput 按 [万象](https://github.com/amzxyz/rime-wanxiang) 布局开发与测试。没有方案时，输入法能注册、能切换，但打不出字。

只想拿现成安装包，走 npm：

```console
$ npx fanginput
```

它会运行包内的 `fanginput.pkg`，装到 `/Library/Input Methods`，需要管理员密码。

要改代码就从源码装：

```console
$ cd mac
$ ./install.sh
```

脚本构建 bundle、复制到 `~/Library/Input Methods/fanginput.app`、清除隔离属性并注册输入源。`./package.sh` 产出 npm 包里那对 `fanginput.pkg` 和 `fanginput.dmg`。

验证安装：

```console
$ ls ~/Library/Input\ Methods/fanginput.app/Contents/MacOS/
fanginput
$ tail -3 ~/Library/Logs/fanginput.log
[2026-12-03 04:06:07] server created: com.yg.inputmethod.fanginput_Connection ok=true
[2026-12-03 04:06:07] librime setup 361 ms ready=yes
[2026-12-03 04:06:07] hotkey Cmd+; register=true
```

`ready=yes` 表示引擎已加载。然后打开 系统设置 → 键盘 → 文字输入 → 输入源 → 编辑 → `+` → 简体中文 → 小方输入法。

## 用法

打拼音，候选面板出现在光标旁。空格上屏高亮候选，数字键按位置选。

| 操作 | 默认键 |
| --- | --- |
| 切换中／英 | 轻点 `Control` 再轻点 `Shift`（是轻点，不是按住） |
| 打开设置 | `Cmd` + `;`，或菜单栏图标 |
| 下／上一个候选 | `=` / `-`，或方向键 |
| 翻页 | 有更多候选时按 `.` |

设置窗口分输入、快捷键、自适应中英文、上下文、外观、模型、词库、关于。

### 模型

模型页配置 OpenAI 兼容端点，用于润色建议与续写。每个配置存自己的端点，密钥放登录钥匙串。拉取模型列表时只留文本模型——图像、视频、嵌入、语音、重排这些在进入下拉框之前就被丢掉，保存的也只有过滤后的列表。

### 词库

学到的词频存在 `~/Library/Rime/*.userdb`，与 librime 自己存放的位置相同，由 librime 自己维护。词库页可以添加词库、启用或停用已安装的词库。

## 不支持的

- **只支持 Apple Silicon。** `mac/build.sh` 写死 arm64 目标。要出 Intel 版得改成 universal 目标，并准备一份 universal 的 librime。
- **不分发方案。** 你自己提供 `~/Library/Rime`，没有它就没有候选。
- **librime 不是系统依赖。** `mac/build.sh` 链接 `mac/vendor/librime.dylib`，这份带 octagram 语法模型插件。Homebrew 那份没有，所以必须用随仓库的副本。
- **Windows 与 iOS 没有成品。** `windows/` 和 `ios/` 是脚手架，目前都构建不出能用的输入法。
- **没有签名证书。** bundle 用 ad-hoc 签名。更新之后 macOS 可能重新询问输入源权限。

## 开发

```console
$ cd mac && ./build.sh          # 构建 build/fanginput.app
$ node --test --test-force-exit tests/architecture.test.js
$ swift tests/candidate_placement_test.swift
```

`mac/build.sh` 把 `mac/web/` 原样拷进 bundle。Web 资源来自 [fang-material-style](https://github.com/flyingludens/fang-material-style) 样式库：`md-runtime.js` 和 `fd-runtime.js` 在那边生成，`fd-app.js`、`fd-styles.css`、`index.html` 在本仓库里改。

改样式要跑样式库的全量检查：

```console
$ cd ../fang-material-style && npm run check
```

调试日志默认关闭。启动二进制时设 `FANGINPUT_DEBUG=1` 才会记录每个按键与查询：

```console
$ FANGINPUT_DEBUG=1 ~/Library/Input\ Methods/fanginput.app/Contents/MacOS/fanginput
```

## 参与

缺陷和设计问题开 issue；修复和测试欢迎提 PR。提交前先跑上面的测试命令。细节见 [CONTRIBUTING.md](CONTRIBUTING.md)。

安全问题见 [SECURITY.md](SECURITY.md)。

## 许可

MIT © 2026 flyingludens。见 [LICENSE](LICENSE)。
