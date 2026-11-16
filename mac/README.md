# BestInput —— macOS 输入法原型

一个能真正装进系统、能打字的输入法。核心不是词库多大，是**候选排序和学习**按
`docs/04-原型设计.md` 里的模型重写了：没有证据不动、有证据才动、按 App 分开记、
顺序不随便跳。

## 现在能干什么

- 全拼输入整词：`bushu` → 部署 / 不熟 / 不输 / 步数 …
- **模糊音**：`zong` 出「中」，`lan` 出「男」，`zhangshi` 出「展示」
- **简拼**：`bs` → 不是 / 表示 / 不少 …；**简拼也认模糊音**：`ls` 里有「你是」「男生」
- 只有唯一候选的词**自动上屏**（省按键）；有多个候选的词绝不抢你的选择
- 空格选首选，数字 1–9 选其他；回车确认首选；ESC 取消
- 常用中文标点：`,`→， `.`→。 `?`→？ 等
- 按 App 分开学习：在终端里常打的词不会跑到微信里
- 学习状态存在本地，重启不丢；参数可改

## 装（三步）

```bash
cd mac
./install.sh          # 构建 + 安装 + 注册
```

装完会打印当前状态。然后：

1. **注销并重新登录。** 首次安装一个新的输入法，macOS 必须重新登录才会把它放进输入源列表
   —— 这不是本项目的 bug，Squirrel 也一样（[rime/squirrel#1132](https://github.com/rime/squirrel/issues/1132)）。
2. 系统设置 → 键盘 → 文字输入 → 输入源 → 编辑 → ＋ → 简体中文 → **BestInput**。
3. `Ctrl+空格`（或输入法菜单）切过去，开始打字。

状态随时可查：

```bash
~/Library/Input\ Methods/BestInput.app/Contents/MacOS/BestInput --check-source
# 0 = 已注册并启用；2 = 已注册但还没在系统设置里启用；1 = 还没注册（重新登录）
```

## 打字

| 操作 | 结果 |
|---|---|
| 敲 `bushu` | 候选：部署 / 不熟 / 不输 / 步数 … |
| 空格 | 上屏第一个 |
| 1–9 | 上屏对应候选 |
| 回车 | 上屏第一个 |
| ESC | 取消这次输入 |
| 打出词库没有的音 | 把字母原样上屏，不会把你卡住 |

### 模糊音与简拼：照抄 Rime，不自己发明

规则和折减值都不是我定的，来自 Rime 的拼写代数（`speller/algebra`）：

| 东西 | 依据 |
|---|---|
| 模糊规则 | `derive/^([zcs])h/$1/`（zh/ch/sh→z/c/s）、`derive/^([zcs])([^h])/$1h$2/`（反向）、`derive/^n/l/`、`derive/^l/n/` |
| 折减值 | librime 的 `kFuzzySpellingPenalty = kAbbreviationPenalty = log(0.5) ≈ -0.693`（`src/rime/algo/calculus.cc`） |
| 实现位置 | **编译期**给每个词码生成派生拼写写进索引，不是查询时猜（`tools/build_lexicon.py`） |

所以打 `zong` 第一个是「中」而不是「总」——因为「中」的词频高，折减 0.693 之后仍然领先。
这就是 Rime 开模糊音后的行为，不是 bug。想改成"精确永远优先"，把 `policy.json` 里的
`enableFuzzy` 关掉。

简拼（`bs` → 不是/表示）和简拼模糊（`ls` → 你是/男生）同理，各折减一次，累计两次。

韵母模糊（ang/an、eng/en、in/ing）的规则已经写在 `build_lexicon.py` 里，默认关着
（`ENABLE_FINAL = False`）——你要的是 z/zh、n/l，多开的每一组都会让候选更吵。

## 它怎么记你的词

- **两层**：一层记长期习惯（三周时间尺度），一层记最近几天（一天多）。所以你换了
  项目，几天就能跟上；平时怎么写还是怎么写。
- **按 App 分区**：学习记录的主键里带 App 的 bundle id。这是为了避免「专业词被日常词压死」。
- **顺序有惯性**：新候选要多领先一截才会顶掉当前首选，避免第 2 位第 3 位来回换。
- **一次选错不会毁掉一切**：单次误选需要连选几次才会真正改变排序。

看某个输入的分数明细（这是排查"它为什么排后面"的唯一靠谱办法）：

```bash
~/Library/Input\ Methods/BestInput.app/Contents/MacOS/BestInput --explain bushu
```

输出会列出每个候选的总分、静态权重、个性化增益、上下文增益、匹配度。

调参数：`~/Library/Application Support/BestInput/policy.json`（文件不存在时首次运行会生成）。
改完重启输入法生效：

```bash
killall BestInput
```

清空学习记录：删掉 `~/Library/Application Support/BestInput/learning.json`，然后 `killall BestInput`。

## 打不出中文？先跑这个

```bash
cd mac && ./diagnose.sh
```

它会打印：进程在不在、输入源是否 enabled/可选中、当前实际用的是哪个输入源、
`imklaunchagent` 最近有没有拒绝连接、以及输入法日志最后 20 行。整段贴出来就能定位。

最常见的一类：`imklaunchagent` 报
`Refusing connection name for bundle: unrecognized 'InputMethodConnectionName' value`。
这条意味着系统在登录时建立的 bundle 表里没有这个输入法——**换过 bundle id
之后必须重新登录一次**，重启 `imklaunchagent`、`TextInputMenuAgent`、直接写
`HIToolbox` 偏好都绕不过去（这是 macOS 的行为，Squirrel 也一样）。

## 出问题看哪里

```bash
tail -f ~/Library/Logs/BestInput.log
```

日志里有每次查询的输入串、候选数量、前几名和分数，以及每次上屏。反馈问题时把这行贴出来
就够定位了。

进程在不在：

```bash
pgrep -fl BestInput
```

## 现在还不行的

- **没有整句解码**。只能整词输入，「今天天气不错」要打 `jintian` `tianqi` `bucuo`。
- **没有混拼**：`bush` 能出「部署」（前缀补全），但 `bshu` 这种「首字母+全拼」混着打的不行。
- 韵母模糊（ang/an 等）默认关，要开得改 `tools/build_lexicon.py` 的 `ENABLE_FINAL` 再重建词库。
- **没有英文模式**，打英文要切回系统 ABC。
- **候选窗是系统自带的 IMKCandidates**，样式改不了，位置也由系统决定。
- 没有云词库、没有同步、没有皮肤、没有手写。

## 改代码

```
mac/
├── Sources/
│   ├── main.swift           启动、--selftest / --register / --explain 等命令
│   ├── InputController.swift  IMKit 胶水：按键 → 候选 → 上屏
│   ├── Engine.swift          查询、打分、排序、学习（核心）
│   ├── LearningStore.swift   两层计数、衰减、封顶、持久化
│   ├── Lexicon.swift         词库二分索引
│   ├── Register.swift        输入源注册/检查
│   └── SelfTest.swift        命令行自测
├── tools/build_lexicon.py   从 rime 词库编译 lexicon.bin
├── Resources/lexicon.bin    编译产物（21MB）
├── build.sh / install.sh
```

自测（不需要装进系统）：

```bash
./build.sh
./build/BestInput.app/Contents/MacOS/BestInput --selftest
```

重建词库（默认读 `/tmp/bestinput-research/rime-ice`）：

```bash
python3 tools/build_lexicon.py --rime-dir /path/to/rime-ice
```
