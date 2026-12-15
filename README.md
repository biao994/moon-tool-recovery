# moon-tool-recovery

Agent **tool-side UNKNOWN adjudication**: when a tool was dispatched but the receipt is missing, do **not** blind-retry. Probe the real side effect, then Skip / Retry / HumanQueue.

> Not generic durable execution. Journal is a minimal carrier (`intent_id` + status + side-effect fingerprint). For step replay use [`moonbitlang/workflow`](https://mooncakes.io). This library is an optional probe layer above it.

## Install / build

Requires [MoonBit CLI](https://www.moonbitlang.com/download/) (`moon` ≥ current nightly with `moon.mod`).

```bash
moon check --target js
moon test --target js
moon run --target js examples/kill_resume
```

Module: `biao994/moon-tool-recovery`  
Package: `biao994/moon-tool-recovery/moon_tool_recovery` (directory `moon_tool_recovery/`)

Local native builds need a system C compiler (`gcc`/`clang`). CI and the default preferred target use **js** so the core state machine + probe tests run without a C toolchain.

## Core idea

```
intent → DISPATCHED → DONE
                   ↘ UNKNOWN → probe → CONFIRMED_DONE | CONFIRMED_NOT_DONE | STILL_UNKNOWN
                                        Skip             Retry                HumanQueue
```

Probe runs **only** on `Unknown`. Happy path never probes.

First tool model: append-only side-effect log (`SIDE_EFFECT <intent_id>`). Zero / one / many / half-written lines map to the three probe states.

Current vertical slice simulates `side_effect_sleep` in-process (append log + crash points C1–C4). Real `@process.spawn` / native kill→resume and the 20-task A/B table are next milestones.

## Relation to nearby projects

| Project | Role | Ours |
|---------|------|------|
| `moonbitlang/workflow` | Durable execution / step replay | We do **not** replace this |
| `vectie/moonclaw` | Turn/operation recovery, `outcome_unknown` to agent | We package probe three-state as a reusable library |
| `liying-han/moonresilience` | Retry / circuit breaker | Adjacent, not UNKNOWN+probe |
| `vectie/moongate` | Routing / usage | Not recovery |
| `icyaaaww/moonguard` | File-plan preview | Not generic tool UNKNOWN |

## Example

`examples/kill_resume` simulates **C3** (side effect done, receipt not persisted): recovery skips; blind retry double-writes.

## License

MIT
