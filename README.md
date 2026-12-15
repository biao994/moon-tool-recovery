# moon-tool-recovery

Tool-side UNKNOWN adjudication for Agents: when a tool was dispatched but the receipt is missing, probe the observable side effect first, then Skip / Retry / HumanQueue — instead of blind retry.

> Not generic durable execution. Journal is a minimal carrier (`intent_id` + status + side-effect fingerprint). For step replay use [`moonbitlang/workflow`](https://mooncakes.io). This library is an optional probe layer above it.

## Install / build

Requires [MoonBit CLI](https://www.moonbitlang.com/download/).

**Windows native:** install MSVC (“Desktop development with C++”), use *Developer PowerShell for VS*, or run `vcvars64.bat` in that shell.

```bash
# Core + A/B harness (js)
moon test --target js
moon run --target js examples/ab_eval

# Real OS process tool + kill→probe (native)
moon test --target native
moon run --target native examples/kill_resume
```

| Package | Role |
|---------|------|
| `moon_tool_recovery/` | Journal + probe + reconcile + in-process A/B eval |
| `native_tool/` | `@process` `side_effect_sleep` + cancel mid-sleep (native only) |

## Core idea

```
intent → DISPATCHED → DONE
                   ↘ UNKNOWN → probe → CONFIRMED_DONE | CONFIRMED_NOT_DONE | STILL_UNKNOWN
                                        Skip             Retry                HumanQueue
```

Probe runs only on `Unknown`. Happy path never probes.

### A/B preliminary (20 tasks, in-process crash injection)

Crash points are injected in-process (not OS `kill -9`). C1–C4 × 5 each. **A** = blind redispatch; **B** = probe.

| group | success | duplicate_side_effects | dispatch_count | probe CD/CN/SU | human_queue |
|---|---:|---:|---:|---|---:|
| A blind | 5 | 15 | 35 | 5/0/15 (75%) | 0 |
| B probe | 20 | 0 | 20 | 15/5/0 (0%) | 0 |

Reproduce: `moon run --target js examples/ab_eval`

### How the demo creates Unknown (native)

1. Spawn PowerShell/sh: append one side-effect log line, then sleep  
2. Parent waits briefly, then `Process.cancel()`  
3. Mark journal `Unknown`, `reconcile_log` → usually `ConfirmedDone` / `Skip`

Note: on Windows, avoid linking `async/fs` with `async/process` in one binary; file helpers go through the shell.

## Relation to nearby projects

| Project | Role | Ours |
|---------|------|------|
| `moonbitlang/workflow` | Durable execution / step replay | We do not replace this |
| `vectie/moonclaw` | Turn/operation recovery, `outcome_unknown` to agent | We package probe three-state as a reusable library |
| `liying-han/moonresilience` | Retry / circuit breaker | Adjacent, not UNKNOWN+probe |
| `vectie/moongate` | Routing / usage | Not recovery |
| `icyaaaww/moonguard` | File-plan preview | Not generic tool UNKNOWN |

## Roadmap

- Publish to mooncakes.io
- Optional durable journal on disk
- Short kill→resume demo recording

## License

MIT
