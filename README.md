# fang-input（小方输入法）：一套把「词频调不顺」当主要问题来解的输入法

当前输入法的两个病灶在这份方案里被拆成两件不同的事：**性能**是一组可测量的工程预算，
**词频**是一个被写死的算法模型。前者靠结构解决（增量解码、候选集内归一、异步落盘），
后者靠换模型解决（贝叶斯收缩 + 双时间尺度 + 门控上下文 + 换位阈值 + 显式干预）。

## 三个交付

| 问题 | 结论 | 文档 |
|---|---|---|
| 选哪个开源基准 | **librime**（BSD-3，五端都有前端，排序是插件点）；不做 fork，不做新引擎 | [01-选型](docs/01-选型.md) |
| 主流输入法的调频到底怎么做的、用户在骂什么 | 九家产品的机制对照 + Rime 源码级剖析（133 次上屏才动一次的原因）+ 六个结构性问题 | [02-词频调研](docs/02-词频调研.md) |
| 原型的模型与实现 | 打分公式、存储结构、性能预算、交互设计、librime 接入点 | [04-原型设计](docs/04-原型设计.md) |

性能基线与硬指标单独一篇：[03-性能基线](docs/03-性能基线.md)。

## 原型的核心主张

1. **学习强度要显式**。Rime 把 200 次上屏压成 1 个单位（`d/200.5`），于是「反复选同一个字
   最多升到第三位」。本原型用 Dirichlet 先验强度 `α=3`：没有证据时与静态序完全一致，
   第 3 次查看就到首位。
2. **时间基要用墙钟**。Rime 的半衰期是 138.6 次「用户词典写入事件」，打字量直接改变遗忘速度。
3. **证据要有上限和作用域**。单个 `(App, code)` 的证据封顶 24 次；换一个 App 就是另一套偏好，
   「专业词被日常词压死」由此变成结构问题而不是算法运气。
4. **上下文只在歧义时有用**。定向实验里 33% → 84%；强偏好场景里没有收益。
   门控（单字证据明确时关掉上下文）实测既无收益也无损失，默认关闭。
5. **换位要有代价**。挑战者要多领先 0.40 nats 才能顶掉在位者，肌肉记忆才不会被打断。
6. **误选交给迟滞，不要交给启发式**。换位阈值把单次误点的代价限制在 3–4 次查看；
   「回删即误选」这个朴素信号实测是负收益，默认关闭（§2.6 有数字）。

## 合成基准上的结果

9000 次上屏、140 个 code、五个阶段（新装 / 另一个 App / 隔 45 天回来 / 同 App 换场景 / 误选注入），
五种子取均值，所有方案跑**同一条事件流**（配对比较）：

| 方案 | 首选命中 | MRR | 击键/词 | 稳态抖动 |
|---|---|---|---|---|
| 完整信息上界 | 68.3% | 0.822 | 1.328 | 0.0% |
| **本原型** | **49.5%** | **0.714** | **1.516** | **10.9%** |
| Rime 现公式 | 38.7% | 0.635 | 1.625 | 31.7% |
| 静态词库（不学习） | 29.3% | 0.607 | 1.717 | 0.0% |

补上「静态 → 上界」这段差距的 52%。**这是合成数据，绝对数值不可外推到真机**；
可外推的是同一事件流下三种策略的相对差距，以及 §6.4 那张参数权衡表。

## macOS 原型

`mac/` 下是一个能装进系统、能真正打字的输入法，规格见 [`mac/README.md`](mac/README.md)：

```bash
cd mac && ./install.sh      # 构建 + 安装 + 注册 + 选中输入源；全新 bundle id 首次要注销重登
```

候选窗操作（这些是键位约定，不是设置项，设置页里不摆）：

| 键 | 作用 |
|---|---|
| 数字 1–6 | 选**当前行**的第 1–6 个候选 |
| 7 / 8 / 9 / 0 | 打声调 ¹ ² ³ ⁴（`shi7` 只出一声字） |
| `[` `]` | 展开候选；已展开时在行间上下移动 |
| Page Up / Down | 翻页 |
| 空格 / 回车 | 上屏首选 / 上屏原文 |

### 润色建议（原型）

设置页勾选「润色建议」后，打字过程中按 **Command+;**（或 **Option+;**，见下）在**这句话的句首**上方弹出小窗，
给出当前这句的建议表达：**Tab 采纳**（把原句替换成建议）、**Esc 忽略**、继续打字自动收起。

不自动触发：句末自动弹会打断思路，什么时候要建议由你决定。热键走 Carbon 全局注册，
不走输入法的按键通道——含 Command 的组合键在到达输入法之前就被系统处理掉了。
它会占用这两个组合（其它应用也收不到）。

注册了 **Command+;** 与 **Option+;** 两位：应用自己的菜单快捷键会先于全局热键生效，
比如 TextEdit 的 Cmd+; 是「检查拼写」，在那些应用里用 Option+; 替代。

后端有两个，按配置自动选：

- **本地规则**（默认，不联网）：去口语填充词（就是说 / 其实吧 / 那个…）、相邻重复
  （这个这个）、重复的连接词（然后…然后→接着），几条规则链式跑，理由显示在窗标题上。
- **OpenAI 兼容接口**：填了就改用它，10 秒超时，失败时面板如实说「没有取到改写」。
  等待期间面板先显示「模型 · 改写中」和原句，不让人对着空白等。

```bash
defaults write com.yg.inputmethod.BestInput polishEndpoint -string "https://apihub.agnes-ai.com/v1/chat/completions"
defaults write com.yg.inputmethod.BestInput polishAPIKey   -string "sk-..."
defaults write com.yg.inputmethod.BestInput polishModel    -string "agnes-3.0-flash"
```

模型后端可单独测，不必真机打字：

```bash
mac/build/BestInput.app/Contents/MacOS/BestInput --polish-llm-test "这个这个方案其实吧我觉得挺好的。"
# 耗时：1.2 秒
# 建议：这个方案整体不错，但仍需进一步思考。
```

只把**这一句**送去改写，不读宿主应用的文档内容——跨进程取文本在部分应用里会卡住
输入法，而输入法卡死是整机级故障。采纳前的替换范围会把内容读回来比对，光标被鼠标
挪过、或在别处编辑过时放弃替换。

自检：`mac/build/BestInput.app/Contents/MacOS/BestInput --polish-test "这个这个方案其实吧挺好。"`

## 怎么跑

```bash
cd proto
python3 test_engine.py            # 14 条行为断言
python3 sim.py --seeds 1 2 3 4 5  # 主对照实验，结果写 proto/out/
python3 sweep.py                  # 参数 Pareto 曲线
python3 curve.py                  # 学习曲线：Rime 133 次 vs 本原型 2 次
python3 context_case.py           # 上下文定向实验：33% → 83%
```

librime 插件骨架与冒烟测试：

```bash
cd integration/rime
clang++ -std=c++17 -Wall -Wextra -I. bestinput_store.cc test_store.cc -o test_store && ./test_store
```

`bestinput_store.cc` 只依赖标准库，可以独立编译；`bestinput_filter.cc` 需要 librime 头文件，
尚未在本机编译过（接入点、事件来源都按现有 API 对齐，首次落地时补 CMake 与上源头文件路径）。

## 目录

```
docs/            01 选型 · 02 词频调研 · 03 性能基线 · 04 原型设计
proto/           engine.py（模型）· sim.py（基准）· sweep.py · curve.py · context_case.py
                 test_engine.py · out/（实验结果）
integration/rime/ 插件骨架：filter / store / module / schema patch / CMake
```

## 还没解决的

- macOS 前端目前跑的是 librime 原生用户词典学习；本项目的排序/学习模型
  （`proto/` + `integration/rime/` 插件骨架）**尚未接进前端**。
- 同一个 App 内的偏好漂移只有 23.5%（Rime 是 37.2%）：慢层封顶与稳定性直接冲突，
  可能需要「显式场景标签」而不是纯算法猜。
- 上下文项在强偏好场景里无收益，只在歧义时有用。
- 多设备同步的证据合并没设计。
- 真机延迟、内存、部署耗时全部待测（预算见 03 文档）。

## iOS 版本（ios/）

iPhone 键盘扩展，**与 mac 端同一个 librime 引擎**（同一份 post-1.17 源码快照交叉编译成
`ios/vendor/librime.a`，lua 与 octagram 插件静态并入）。九键不是另写一套，而是 librime
的 `wanxiang_t9` 方案，与全键共用一份词表。

数据由 `tools/build_ios_rime_data.py` 从 `~/Library/Rime` 组装，再用**同源**
`rime_deployer` 预编译 prism/table，产物随包发到设备（`ios/Resources/rime-data`，168MB）。

**设备端不跑部署。** 这一步单进程要 +98MB（13MB → 99MB），超掉键盘扩展的内存预算，
表现就是「引擎启动中…」之后整个扩展被系统杀掉、键盘退回上一个输入法（2026-11-16 实测）。
所以 `RimeBridge` 只 `initialize` + `create_session`：

| 阶段 | 物理内存 |
|---|---|
| initialize 后（未输入） | 1 MB |
| 首屏输入 `bushu` | 13 MB |
| 连续多轮输入 | 17 MB |
| 若误跑一次部署 | 99–105 MB |

只读的词典数据直接从扩展 bundle 映射，可写目录（词频 userdb、日志）落
`Documents/rime`，两处分开——不用把 168MB 拷进沙盒。测量脚本
`tools/probe_rime_footprint.c`（`./build/probe <shared> <user> no-maintenance`）。

```bash
cd ios && ./install.sh        # 生成工程 → 真机构建 → 安装到已配对的 iPhone
```

前置：Xcode 登录 Apple ID（免费团队即可）、`brew install xcodegen`、设备开启开发者模式。
首次或数据变动后 `./install.sh` 会自动组装并预编译词库。免费签名 7 天过期，到期重跑即可。

启用：设置 → 通用 → 键盘 → 键盘 → 添加新键盘 → 小方输入法。打拼音：候选栏点词上屏、
空格上屏首选、回车上屏原文、底行「九/全」切九键、「中/英」切英文。
震动反馈需在该键盘上打开「允许完全访问」。

已知折扣：语法模型（407MB gram）未随包，整句语法降级、词组不受影响；模糊音开关在
librime 下需要 schema 级切换，当前是空操作。

## 许可证

MIT License，见 [LICENSE](LICENSE)。

本项目基于 [librime](https://github.com/rime/librime)（BSD-3-Clause）等开源组件构建；
各第三方组件的许可证以各自仓库为准。
