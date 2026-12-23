# moon-tool-recovery

把工具调用后的 `UNKNOWN` 收成可执行的裁决。

[English](https://github.com/biao994/moon-tool-recovery/blob/master/README.md) | 简体中文

Agent 调用了一个工具，工具可能已经写下副作用，回执却没有回来。盲目重试可能写两次；直接放弃又可能漏掉其实没做成的工作。这个库把这种不确定记成 `UNKNOWN`，先查看可观察的副作用日志，再裁决 `Skip`、`Retry` 或 `HumanQueue`（人工队列）。库给出裁决；跳过重派、重试工具、找人处理由调用方做。

调用方必须能观察到这次副作用。演示约定是一行完整日志：`SIDE_EFFECT <intent_id>` 加换行。如果工具没有留下可查询的痕迹，probe 只能返回 `StillUnknown`，裁决就是 `HumanQueue`。

这不是通用的持久化执行。journal 只保存 `intent_id`、状态和副作用 fingerprint。跨步骤重放请用 [`moonbitlang/workflow`](https://mooncakes.io/docs/moonbitlang/workflow)。本库是它上面可选的一层 probe。边界说明见 [docs/adr/0001-probe-vs-workflow.md](docs/adr/0001-probe-vs-workflow.md)。

## 在项目里使用

需要 [MoonBit CLI](https://www.moonbitlang.com/download/)。已发布到 mooncakes.io：[`biao994/moon-tool-recovery`](https://mooncakes.io/docs/biao994/moon-tool-recovery)。

1. 添加模块：

```bash
moon add biao994/moon-tool-recovery
```

2. 在调用方的 `moon.pkg` 里 import 核心包，并保留你已有的 import。不写自定义别名时，默认别名是路径最后一段 `moon_tool_recovery`：

```moonbit
import {
  "biao994/moon-tool-recovery/moon_tool_recovery",
}
```

3. 调用 API。正常路径是：记录 intent、标记已派出、收到明确回执后标记完成。只有把这次派出标成 `Unknown` 之后，才会 probe：

```moonbit
// Record → dispatch → (timeout) mark Unknown → probe log → decide
let entry = @moon_tool_recovery.record_intent("order-1", "fp:order-1")
let dispatched = @moon_tool_recovery.mark_dispatched(entry).unwrap()
let unknown = @moon_tool_recovery.mark_unknown(dispatched).unwrap()
let log = "SIDE_EFFECT order-1\n" // observable side-effect log
let outcome = @moon_tool_recovery.reconcile_log(unknown, log).unwrap()
// outcome.decision is Skip | Retry | HumanQueue
// outcome.probe is ConfirmedDone | ConfirmedNotDone | StillUnknown
```

`native_tool` 是可选的。只有需要真实进程辅助函数时，才 import `"biao994/moon-tool-recovery/native_tool"`，并用 `--target native` 构建。

仓库里的示例使用别名 `@recovery`，那是示例包自己的写法。上面这段和本文默认别名一致。

## 运行示例

先 clone 本仓库，下面的命令在仓库根目录执行。

```bash
# 进程内 A/B 对照表（js）
moon run --target js examples/ab_eval

# 真实进程：拉起子进程、睡眠中取消、再 probe（native）
moon run --target native examples/kill_resume
```

native 示例需要 C 工具链。Windows 请安装 MSVC（“使用 C++ 的桌面开发”），并使用 *Developer PowerShell for VS*，或先运行 `vcvars64.bat`。Linux 上如果 native 构建用到 `async/process`，还需要 OpenSSL 开发文件（Ubuntu 上是 `libssl-dev`）。更多说明见 [开发本模块](#开发本模块)。

### A/B 示例在说明什么

崩溃点是进程内注入的，不是操作系统级 `kill -9`。C1–C4 各跑 5 次。**A** 是盲目重派，**B** 是先 probe。

| 崩溃点 | 含义 |
|--------|------|
| C1 | 已记录 intent，尚未派出（不 probe 直接重派；若日志已是截断残片，则进 `HumanQueue`） |
| C2 | 已派出，副作用**尚未**追加 |
| C3 | 副作用已完成，回执未写回 |
| C4 | 已看到回执，状态未持久化 |

| 组别 | success | duplicate_side_effects | dispatch_count | probe CD/CN/SU | human_queue |
|---|---:|---:|---:|---|---:|
| A 盲目重派 | 10 | 10 | 35 | 10/0/10 (50%) | 0 |
| B 先 probe | 20 | 0 | 25 | 10/5/0 (0%) | 0 |

A 组的 probe 列是对最终日志的事后统计，运行过程中并没有 probe。B 组只在状态为 `Unknown` 时计数（C1 重派时 `probe=None`，不计入）。

### native 示例如何制造 Unknown

1. 拉起 PowerShell/sh：追加一行副作用日志，然后 sleep
2. 父进程稍等片刻，再 `Process.cancel()`
3. 把 journal 标成 `Unknown`，probe 日志 → 通常是 `ConfirmedDone` / `Skip`

读日志失败不会被当成 0 行。I/O 或环境失败会变成 `StillUnknown` → `HumanQueue`，不会重派。只有父目录可访问、并且日志文件确实不存在时，才视为从未追加（`ConfirmedNotDone` / `Retry`）。进程内空字符串仍然表示 `ConfirmedNotDone`（C2）。

## 核心流程

```
intent → DISPATCHED → DONE
                   ↘ UNKNOWN → probe → CONFIRMED_DONE | CONFIRMED_NOT_DONE | STILL_UNKNOWN
                                        Skip             Retry                HumanQueue
```

只有 `Unknown` 才会 probe。正常完成路径不会 probe。C1（`Recorded`）仍然跳过 probe 并重派；如果日志已经是截断残片，则进入 `HumanQueue`，并且不追加（`probe=None`，因为 C1 从不 probe）。

## 包一览

| 包 | 目标 | 作用 |
|----|------|------|
| `moon_tool_recovery/` | `+native+js+wasm-gc` | journal、probe、裁决、进程内 A/B 评估 |
| `native_tool/` | `native` | `@process` 版 `side_effect_sleep`，以及睡眠中取消 |
| `examples/ab_eval/` | `+js+native+wasm-gc` | 打印 A/B 表 |
| `examples/kill_resume/` | `native` | 取消真实子进程后再 probe |

## 开发本模块

```bash
moon check --target js
moon build --target js
moon test --target js
moon test --target native
```

CI（GitHub Actions）在 js 上跑 **fmt → check → build → test**，在 native 上跑 **check → build → test**（Ubuntu 需要 `libssl-dev`）。native 的 `moon check` 目前是 `continue-on-error`，因为这一步曾经在 runner 上立刻失败；build 和 test 仍然是必须通过的门禁。

**Windows native：** 安装 MSVC（“使用 C++ 的桌面开发”），使用 *Developer PowerShell for VS*，或在该 shell 中运行 `vcvars64.bat`。

## 副作用日志约定

行格式保持 `SIDE_EFFECT <intent_id>`。一条**完整记录**是这一行再加上结束换行（`\n` 或 `\r\n`）。缺少换行时，probe 不会把它判成“已完成”或“未完成”。

完整判定表只维护在英文 README，避免中英两份各改一边：[Side-effect log contract](https://github.com/biao994/moon-tool-recovery/blob/master/README.md#side-effect-log-contract)。承诺和测试名的对照也只放在英文版：[Promise to test](https://github.com/biao994/moon-tool-recovery/blob/master/README.md#promise-to-test)。

解析规则按下面的顺序执行：

1. 把 `\r\n` 归一成 `\n`。去掉每一行末尾残留的 `\r`。
2. 日志非空且不以 `\n` 结尾 → 整份日志为 `StillUnknown`。
3. 空行忽略。
4. 其余已结束的行必须能解析成 `SIDE_EFFECT <id>`：id 非空，不含空格/Tab，也不能嵌入完整或截断的 `SIDE_EFFECT` 标记（截断后缀长度 ≥ 5，例如 `SIDE_`）。否则整份日志为 `StillUnknown`。
5. 相同 id 计数；其他干净的 id 忽略。匹配 0 / 1 / 2 次及以上 → `ConfirmedNotDone` / `ConfirmedDone` / `StillUnknown`。

`count_side_effect_lines` 使用同一套完整行扫描。不干净的日志计为 0，避免 A/B 在脏文件上显示成功。

### 残片上的追加与恢复

- 进程内 `append_side_effect` 遇到非空且不以换行结束的日志时，原样返回残片，**不会**补一个换行去“修好”它。
- 同一残片上，`simulate_side_effect_sleep(..., crash=None)` 和 `blind_retry_once` 保持 `Unknown` 且 `receipt=false`。没有真正落地的写入，不会标成 `Done`。
- 同一残片上的 `AfterReceipt` 也保持 `Unknown` 且 `receipt=false`（写入没有落地，因此看不到回执）。
- `recover_once`：`Unknown` + 截断日志 → probe `StillUnknown` → `HumanQueue`。C1 的 `Recorded` + 截断日志 → 不 probe、不追加，直接 `HumanQueue`。
- native 的 `run_side_effect_sleep` / `spawn_side_effect_sleep`：如果磁盘日志已截断或不可读，子进程只 sleep、不追加。两个函数都返回 `Unit`，调用方不能从返回值区分“写了”还是“跳过了”，之后应再 probe。文件缺失或为空时仍可能追加。

### `intent_id` 规则

`record_intent` 在 id 为空、含空格/Tab/控制字符，或嵌入 `SIDE_EFFECT` / 长度 ≥ 5 的截断标记后缀时会 abort（不返回）。这样记录下来的 id 不会写出一行 probe 永远解析不了的日志。

### 残余风险

当前格式无法把下面两种情况和真正的完整记录区分开：

- 截断的 `SIDE_EFFECT 12` 后来被补上换行 → 看起来像 `SIDE_EFFECT 1\n`
- 很短的粘连，例如 `SIDE_EFFECT 1S\n` → 看起来像 intent `1S`

这些情况需要外部补上换行、人为构造日志，或把第二个标记截到不足五个字符。正常追加会拒绝在截断残片后续写。长度前缀 / 校验和属于后续加固。

### Native I/O 说明

不要在同一个二进制里同时链接 `async/fs` 和 `async/process`；文件辅助函数走 shell。

完整的 native 写入：

- Windows：`Add-Content` 写入该行并加上 CRLF。
- Unix：`printf '%s\n' ... >>` 写入该行并加上 `\n`。路径或 id 中的单引号会转义。

`powershell -Command` 会在捕获的 stdout 后再追加 **一个** CRLF。`read_text_file` 在返回 `Text` 前去掉这个哨兵。去掉之后，完整文件仍以自己的换行结束；截断文件仍然没有换行。probe 随后再归一 `\r\n`。

测试用 `write_text_raw`（`Set-Content -NoNewline` / `printf '%s'`）种下截断残片，不走追加入口。

本切片**不**加入长度前缀、校验和、fingerprint 匹配、落盘 journal，也没有接上 `HumanQueue`。这些留作后续加固。

## 和附近项目的关系

| 项目 | 角色 | 本库 |
|------|------|------|
| `moonbitlang/workflow` | 持久化执行 / 步骤重放 | 不替代它 |
| `vectie/moonclaw` | 回合/操作恢复，把 `outcome_unknown` 交给 agent | 把 probe 三态做成可复用库 |
| `liying-han/moonresilience` | 重试 / 熔断 | 相邻能力，不是 UNKNOWN+probe |
| `vectie/moongate` | 路由 / 用量 | 不是 recovery |
| `icyaaaww/moonguard` | 文件计划预览 | 不是通用工具 UNKNOWN |

## 后续加固

- 可选的落盘 journal
- 为上面的残余日志情况增加长度前缀 / 校验和

## 演示录像

计划补一段很短的 kill→resume 录像：取消子进程、probe 日志、跳过重派。录像发布前，可用 `moon run --target native examples/kill_resume` 复现同一条路径。

## License

MIT
