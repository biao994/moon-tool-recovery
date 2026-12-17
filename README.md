# moon-tool-recovery

Tool-side UNKNOWN adjudication for Agents: when a tool was dispatched but the receipt is missing, probe the observable side effect first, then Skip / Retry / HumanQueue — instead of blind retry.

> Not generic durable execution. Journal is a minimal carrier (`intent_id` + status + side-effect fingerprint). For step replay use [`moonbitlang/workflow`](https://mooncakes.io/docs/moonbitlang/workflow). This library is an optional probe layer above it.

See also [docs/adr/0001-probe-vs-workflow.md](docs/adr/0001-probe-vs-workflow.md).

## Install / build

Requires [MoonBit CLI](https://www.moonbitlang.com/download/).

```bash
# After publish (planned):
# moon add biao994/moon-tool-recovery

# From a clone of this repo:
moon check --target js
moon build --target js
moon test --target js
```

CI (GitHub Actions) runs **fmt → check → build → test** on js, and **check → build → test** on native (`libssl-dev` on Ubuntu). Native `moon check` is `continue-on-error` because that step once failed immediately on runners; build and test are required.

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

## Minimal API example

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

Probe runs only on `Unknown`. Happy path never probes.

## Core idea

```
intent → DISPATCHED → DONE
                   ↘ UNKNOWN → probe → CONFIRMED_DONE | CONFIRMED_NOT_DONE | STILL_UNKNOWN
                                        Skip             Retry                HumanQueue
```

### A/B preliminary (20 tasks, in-process crash injection)

Crash points are injected in-process (not OS `kill -9`). C1–C4 × 5 each. **A** = blind redispatch; **B** = probe.

| Crash | Meaning |
|-------|---------|
| C1 | After intent, before dispatch |
| C2 | Dispatched, **before** side-effect append |
| C3 | Side effect done, receipt not written |
| C4 | Receipt seen, status not persisted |

| group | success | duplicate_side_effects | dispatch_count | probe CD/CN/SU | human_queue |
|---|---:|---:|---:|---|---:|
| A blind | 10 | 10 | 35 | 10/0/10 (50%) | 0 |
| B probe | 20 | 0 | 25 | 10/5/0 (0%) | 0 |

Reproduce: `moon run --target js examples/ab_eval`

Notes: Group A “probe” column is a post-hoc measurement of the final log, not probes run during the run. Group B counts a probe only when status was `Unknown` (C1 redispatches with `probe=None` and is not counted).

### How the demo creates Unknown (native)

1. Spawn PowerShell/sh: append one side-effect log line, then sleep  
2. Parent waits briefly, then `Process.cancel()`  
3. Mark journal `Unknown`, probe Trace → usually `ConfirmedDone` / `Skip`

**Trace read failure ≠ 0 lines.** An I/O / environment failure becomes `StillUnknown` → `HumanQueue` (no redispatch). Only when the parent directory is accessible and the log file is missing do we treat that as never-appended (`ConfirmedNotDone` / Retry). In-process empty string still means ConfirmedNotDone (C2).

Known limitation (backlog): an `intent_id` that is a proper prefix of another can make a half-written line look ambiguous.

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
