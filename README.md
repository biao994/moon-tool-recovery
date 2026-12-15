# moon-tool-recovery

Agent **tool-side UNKNOWN adjudication**: when a tool was dispatched but the receipt is missing, do **not** blind-retry. Probe the real side effect, then Skip / Retry / HumanQueue.

> Not generic durable execution. Journal is a minimal carrier (`intent_id` + status + side-effect fingerprint). For step replay use [`moonbitlang/workflow`](https://mooncakes.io). This library is an optional probe layer above it.

## Install / build

Requires [MoonBit CLI](https://www.moonbitlang.com/download/).

**Windows native:** install MSVC (“Desktop development with C++”), use *Developer PowerShell for VS*, or run `vcvars64.bat` in that shell.

```bash
# Core state machine / probe (any backend)
moon test --target js -p biao994/moon-tool-recovery/moon_tool_recovery

# Real OS process tool + kill→probe (native)
moon test --target native
moon run --target native examples/kill_resume
```

| Package | Role |
|---------|------|
| `moon_tool_recovery/` | Journal + probe + reconcile (js/native) |
| `native_tool/` | `@process` `side_effect_sleep` + kill mid-sleep (native only) |

## Core idea

```
intent → DISPATCHED → DONE
                   ↘ UNKNOWN → probe → CONFIRMED_DONE | CONFIRMED_NOT_DONE | STILL_UNKNOWN
                                        Skip             Retry                HumanQueue
```

Probe runs **only** on `Unknown`. Happy path never probes.

First tool: append-only side-effect log (`SIDE_EFFECT <intent_id>`), then sleep. Kill during sleep → probe sees the line → Skip. Blind retry double-writes.

### How we manufacture UNKNOWN (native)

1. Spawn PowerShell/sh: append log line, then sleep several seconds  
2. Parent waits briefly, then `Process.cancel()`  
3. Mark journal `Unknown`, `reconcile_log` → usually `ConfirmedDone` / `Skip`

Note: on Windows, this package avoids linking `async/fs` together with `async/process` in one binary (toolchain load crash); file helpers go through the shell.

## Relation to nearby projects

| Project | Role | Ours |
|---------|------|------|
| `moonbitlang/workflow` | Durable execution / step replay | We do **not** replace this |
| `vectie/moonclaw` | Turn/operation recovery, `outcome_unknown` to agent | We package probe three-state as a reusable library |
| `liying-han/moonresilience` | Retry / circuit breaker | Adjacent, not UNKNOWN+probe |
| `vectie/moongate` | Routing / usage | Not recovery |
| `icyaaaww/moonguard` | File-plan preview | Not generic tool UNKNOWN |

## Next

- A/B 20-task table (`eval/`)
- mooncakes.io publish + demo video

## License

MIT
