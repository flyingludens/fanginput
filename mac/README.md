# 小方输入法（fanginput）—— macOS 前端

一个能真正装进系统、能打字的输入法前端。引擎是 **librime 1.17**（vendored，
`mac/vendor/`，带 octagram 语法模型插件），方案配置是 **万象**（在 `~/Library/Rime`，
不随本仓库分发）。本仓库自己写的部分：IMKit 胶水、自绘候选窗、设置页、
安装与排查脚本。

**边界要先说清**：本项目的核心主张——个性化排序/学习模型（`proto/engine.py`，α=3、
按 App 分区、换位阈值）——**还没有接进这个前端**。前端现在跑的是 librime 原生
用户词典学习；模型的接入点是 `integration/rime/` 的插件骨架（尚未编译，见那边的注释）。

## 现在能干什么

- 全拼/简拼/模糊音、整词与整句（这些能力来自万象方案，不在本仓库）
- **自绘候选窗**：一行 6 个；`[` `]` 展开全部/行间移动；数字选当前行的前 6 个；
  PageUp/PageDown 翻页；点候选直接上屏
- **声调键开关**：一页 6 个（7/8/9/0 打声调）vs 一页 4 行 24 个，设置页一键切换
- 常用中文标点：`,`→， `.`→。 `?`→？ 等
- **词库导入**：`.dict.yaml` 或纯文本（词 Tab 拼音 Tab 权重，拼音可留空），
  自动挂进**当前活方案**的 import_tables
- 学习状态由 librime 用户词典管理，重启不丢；随方案重部署生效

## 装（两步）

```bash
cd mac && ./install.sh      # 构建 + 安装 + 注册
```

前置条件（install.sh 会检查缺了哪个并明说）：

1. `~/Library/Rime` 有一套方案配置。缺它：装完能注册、能切换，但打不出中文。
2. 构建时需要 `brew install librime`（拿 `rime_api.h` 头文件）。**运行和部署都不依赖
   brew 的 librime**——引擎用包内自带的 dylib，「重新部署」也用同一个引擎（见下），
   因为不同版本的 librime 写出的 prism 格式可能不兼容（见排查一节的「只能输入英文」）。

然后：

1. **注销并重新登录。** 首次安装一个新的 bundle id，macOS 必须重新登录才会把它
   放进输入源列表——不是本项目的 bug，Squirrel 也一样
   （[rime/squirrel#1132](https://github.com/rime/squirrel/issues/1132)）。
2. 系统设置 → 键盘 → 文字输入 → 输入源 → 编辑 → ＋ → 简体中文 → **小方输入法**。
3. `Ctrl+空格`（或输入法菜单）切过去，开始打字。

状态随时可查：

```bash
~/Library/Input\ Methods/fanginput.app/Contents/MacOS/fanginput --check-source
# 0 = 已注册并启用；2 = 已注册但还没在系统设置里启用；1 = 还没注册（重新登录）
```

## 打字

| 操作 | 结果 |
|---|---|
| 敲拼音 | 候选窗出现在光标下方，第一行画前 6 个 |
| 空格 / 回车 | 上屏第一候选 |
| 1–6 | 上屏当前行对应候选（只在当前行内生效，不跨行） |
| `[` / `]` | 第一次按展开全部候选，之后在行间移动 |
| ↑ ↓ ← → | 展开态下移动高亮；无组合串时原样放行给应用 |
| PageUp / PageDown | 翻页 |
| 7/8/9/0 | 声调键开启时打声调；关闭时 7–0 不做候选选择 |
| ESC | 取消本次输入 |
| 打不出候选的音 | 字母原样上屏，不会卡住 |

数字只选「当前行」是在前端算好再调引擎的：librime 按**整页**序号选，而界面一行只有
6 个——直接转发会选中一个屏幕上没画的候选（见 `InputController.digitAction`，
有 `--check-keys` 自测守住这个语义）。

## 设置窗口（输入法菜单 → 设置…）

- 声调键开关（改 `default.yaml` 的 `page_size`，6 ↔ 24）
- 导入词库（挂进活方案的词典；挂接失败会报错说明，不再静默）
- 打开配置目录 / 打开日志 / 重新部署 / 重启输入法
- 「重新部署」完成后，运行中的会话要等输入法重启才换上新配置——窗口提示里写了

## 命令行入口

| 命令 | 用途 |
|---|---|
| `--register` | 把当前 bundle 交给 TIS 注册并尽量启用 |
| `--check-source` | 查注册状态（退出码 0/1/2，安装脚本用它判断是否要重登） |
| `--settings` | 打开设置窗口 |
| `--import-dict <文件>` | 导入词库（与设置页同一实现） |
| `--rime-test <拼音>` | 引擎探针：打印 preedit/候选/翻页行为；**不提交**，不写用户词典 |
| `--deploy` | 全量重建部署。必须用它而不是 brew 的 rime_deployer：只有运行时自己编译，产物格式才保证匹配 |
| `--check-keys` | 数字键策略自测（纯函数断言，改键位逻辑先跑它） |

## 出问题看哪里

```bash
cd mac && ./diagnose.sh
```

它打印：进程在不在、输入源 enabled/可选中、当前实际用的输入源、`imklaunchagent`
最近有没有拒绝连接、日志最后 20 行。

最常见的一类：`imklaunchagent` 报 `Refusing connection name for bundle`——系统在登录时
建立的 bundle 表里没有这个输入法，**换过 bundle id 之后必须重新登录一次**，重启
`imklaunchagent`、直接写 `HIToolbox` 偏好都绕不过去（macOS 的行为，Squirrel 也一样）。

**「只能输入英文」**（拼音原样上屏）：引擎 ready、组合串正常，但一个候选都出不来，
空格把原始拼音整串提交。根因是部署产物与运行时格式不同源——brew 的 rime_deployer
写 `Rime::Prism/4.0`，本项目自编译的 librime（post-1.17，带 octagram）要 `5.0`，
加载时直接拒收；而部署器按 mtime/校验和判定产物「最新」，永远不会自动重编
（2026-11-16 事故）。输入法启动时会自动探测并自愈（删掉外来 prism、用自带引擎
重建，日志里找 `deployment heal`）；也可以手动跑一次 `--deploy`。
教训只有一条：**给这个输入法重建部署，用 `--deploy`，别用 brew 的 rime_deployer。**

## 日志与隐私

日志在 `~/Library/Logs/fanginput.log`：默认记**上屏与错误**；每次按键的 preedit 与候选
明细只在 `FANGINPUT_DEBUG=1` 时记录（抓现场用，平时关）。文件超 1MB 自动滚动到
`.log.1`。日志内容含你打过的中文——反馈问题时只贴需要的行，别整份公开。

## 构建

```bash
cd mac && ./build.sh
./build/fanginput.app/Contents/MacOS/fanginput --check-keys
```

build.sh 做的事：`RimeBridge.mm` 用 clang++ 编译（`-target` 与 swiftc 对齐，不然每次
构建都有「object file 更新」警告）→ swiftc 编全部 Swift 并链接 `vendor/librime.dylib`
→ **把 `librime.1.dylib` 拷进 `Contents/Frameworks/`**，rpath 用
`@executable_path/../Frameworks`——装到 `~/Library/Input Methods` 之后不依赖源码目录
的位置（此前 rpath 是 vendor/ 的绝对路径，项目一改名输入法就起不来）→ ad-hoc 签名。

vendor 里的三份 dylib 是同一个文件（符号链接去重）；librime 自身的依赖
（yaml-cpp/leveldb/opencc/lua）走 `/opt/homebrew/lib` 的 rpath 解析。

## 改代码

```
mac/
├── Sources/
│   ├── main.swift             启动、IMKServer 创建时机、全部命令行入口
│   ├── InputController.swift  IMKit 胶水：按键 → keysym → librime → 候选/上屏
│   ├── CandidatePanel.swift   自绘候选窗（NSPanel，一列多行，行内高亮）
│   ├── SettingsWindow.swift   设置窗口 + RimeConfig（yaml 读写、导入、部署）
│   ├── RimeBridge.{h,mm}      librime C API 的 ObjC 包装（单例）
│   ├── Register.swift         TIS 注册/启用/状态检查
│   └── Log.swift              同步日志 + 滚动
├── Resources/                 Info.plist（IMK 连接名/输入模式）、图标、entitlements
├── vendor/                    librime 1.17.0.dylib（自编译，含 octagram）
├── build.sh / install.sh / diagnose.sh
└── tools/make_icon.swift      生成 Resources 里的图标
```

引擎初始化的一个坑写在 `main.swift` 顶注释里：IMKServer 必须在
`applicationDidFinishLaunching` 里创建——在 main 里先建 server 再 run app，
NSConnection 没有主 runloop，`imklaunchagent` 会以 "Refusing connection name"
拒绝连接，现象是切得过去、按键全部漏给应用。

`RimeBridge` 的 `shared_data_dir` 与 `user_data_dir` 都指向 `~/Library/Rime`
（万象的布局就是数据混放）；换机器要先装好方案配置，这是「装」一节的前置条件。

## 现在还不行的

- **排序/学习模型未接入**。打字的调频来自 librime 原生用户词典 + 万象自己的
  Lua 脚本；本仓库的模型在 `proto/`，接入骨架在 `integration/rime/`。
- 没有云词库、没有同步、没有皮肤。
- 候选窗样式由本前端固定；想改布局要动 `CandidatePanel.swift`。
- 换机器不可复现的部分只有一处：`~/Library/Rime` 的方案配置要自己装。
