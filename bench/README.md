# bench —— 每键延迟基准

两个基准，一个入口：

```bash
./bench/run.sh 60        # 60 = 每趟轮数，默认 80
```

## 目录

| 路径 | 量什么 | 怎么量 |
|---|---|---|
| `engine/main.cc` | librime 每键成本（`process_key`、`get_context`、`get_commit`），以及「每次按键取几次上下文」的差额 | 直接驱动 `mac/vendor/librime.dylib`；数据用 clonefile 克隆的 `~/Library/Rime` 副本 |
| `panel/main.swift` | 候选窗 `show()` / `setHighlight()` 的成本 | 把 `HEAD` 版与工作区的 `CandidatePanel.swift` 各编一份，交替跑 3 趟取 p50 中位数 |
| `stub.swift` | 候选窗基准的最小依赖桩（`Prefs` / `RimeConfig`） | — |

## 为什么这样量

- **交替跑**：这台机器 load average 常在 10 以上，wall time 能差 5 倍。先跑完改前再跑改后，
  等于把负载差算进结论。改前/改后交替 3 趟，取各趟 p50 的中位数。
- **两个口径**：`wall`（用户感知）与 `cpu`（同一份工作的可比口径）。看倍数用 CPU。
- **数据副本**：引擎基准必须用 `~/Library/Rime` 的副本，否则会和正在运行的输入法抢
  userdb 的 leveldb 锁。
- **像素基线**：`bench/baseline/*.png` 是改前渲染的候选窗。`panel` 基准带
  `--snapshot <目录>` 会重画同样四组候选（6 折叠 / 24 展开 / 18 展开 / 4 折叠），
  改渲染后可以逐像素比对，同时打印 `GEOM` 行核对框大小。

## 当前数字与结论

见 `docs/03-性能基线.md` §6。要点：引擎 `process_key` p50 527 µs（空闲）是地板；
我们这层从 ~7.9 ms 降到 ~1.2 ms；端到端 100× 不存在，6~9× 存在。
