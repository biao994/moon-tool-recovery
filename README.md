# moon-tool-recovery

Turn tool-side `UNKNOWN` into an actionable decision.

English | [简体中文](https://github.com/biao994/moon-tool-recovery/blob/master/README.zh-CN.md)

An Agent may call a tool, the tool may already have written its side effect, and the receipt may never come back. Blind retry can write twice. Giving up can skip work that never happened. This library records that uncertainty as `UNKNOWN`, looks at an observable side-effect log, then chooses `Skip`, `Retry`, or `HumanQueue`. The library returns that decision; the caller skips the redispatch, retries the tool, or hands the case to a person.

The caller must be able to observe that side effect. The demo contract is one complete log line: `SIDE_EFFECT <intent_id>` plus a newline. If the tool leaves no queryable trace, the probe can only return `StillUnknown`, and the decision is `HumanQueue`.

This is not generic durable execution. The journal only keeps `intent_id`, status, and a side-effect fingerprint. For step replay across a workflow, use [`moonbitlang/workflow`](https://mooncakes.io/docs/moonbitlang/workflow). This library is an optional probe layer above that. See also [docs/adr/0001-probe-vs-workflow.md](docs/adr/0001-probe-vs-workflow.md).

## Use in a project

Requires the [MoonBit CLI](https://www.moonbitlang.com/download/). Published on mooncakes.io: [`biao994/moon-tool-recovery`](https://mooncakes.io/docs/biao994/moon-tool-recovery).

1. Add the module:

```bash
moon add biao994/moon-tool-recovery
```

2. Import the core package in the calling package's `moon.pkg`. Keep any imports you already have. With no custom alias, the default alias is the last path segment, `moon_tool_recovery`:

```moonbit
import {
  "biao994/moon-tool-recovery/moon_tool_recovery",
}
```

3. Call the API. Happy path: record intent, mark dispatched, mark done after a clear receipt. Probe runs only after the dispatch is marked `Unknown`:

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

`native_tool` is optional. Import `"biao994/moon-tool-recovery/native_tool"` only when you need the real process helpers, and build with `--target native`.

The in-repo examples use the alias `@recovery`. That is local to those packages. The snippet above matches the default alias used in this README.

## Try the demos

Clone the repository first. These commands run from the repo root.

```bash
# In-process A/B table (js)
moon run --target js examples/ab_eval

# Real OS process: spawn, cancel mid-sleep, probe (native)
moon run --target native examples/kill_resume
```

The native demo needs a C toolchain. On Windows, install MSVC (“Desktop development with C++”) and use *Developer PowerShell for VS*, or run `vcvars64.bat`. On Linux, native builds that use `async/process` also need OpenSSL development files (`libssl-dev` on Ubuntu). More detail is in [Develop this module](#develop-this-module).

### What the A/B demo shows

Crash points are injected in-process, not by OS `kill -9`. C1–C4 run 5 times each. **A** redispatches blindly. **B** probes first.

| Crash | Meaning |
|-------|---------|
| C1 | After intent, before dispatch (redispatch without probe, unless the log is truncated residue) |
| C2 | Dispatched, **before** side-effect append |
| C3 | Side effect done, receipt not written |
| C4 | Receipt seen, status not persisted |

| group | success | duplicate_side_effects | dispatch_count | probe CD/CN/SU | human_queue |
|---|---:|---:|---:|---|---:|
| A blind | 10 | 10 | 35 | 10/0/10 (50%) | 0 |
| B probe | 20 | 0 | 25 | 10/5/0 (0%) | 0 |

Group A’s “probe” column is a post-hoc measurement of the final log, not probes run during the run. Group B counts a probe only when status was `Unknown` (C1 redispatches with `probe=None` and is not counted).

### How the native demo creates Unknown

1. Spawn PowerShell/sh: append one side-effect log line, then sleep
2. Parent waits briefly, then `Process.cancel()`
3. Mark journal `Unknown`, probe the log → usually `ConfirmedDone` / `Skip`

A log read failure is not treated as zero lines. An I/O or environment failure becomes `StillUnknown` → `HumanQueue` (no redispatch). Only when the parent directory is accessible and the log file is missing do we treat that as never-appended (`ConfirmedNotDone` / `Retry`). An in-process empty string still means `ConfirmedNotDone` (C2).

## Core idea

```
intent → DISPATCHED → DONE
                   ↘ UNKNOWN → probe → CONFIRMED_DONE | CONFIRMED_NOT_DONE | STILL_UNKNOWN
                                        Skip             Retry                HumanQueue
```

Probe runs only on `Unknown`. The happy path never probes. C1 (`Recorded`) still skips probe and redispatches, unless the log is a truncated residue — then recovery goes `HumanQueue` and does not append (`probe=None`, because C1 never probes).

## Packages

| Package | Targets | Role |
|---------|---------|------|
| `moon_tool_recovery/` | `+native+js+wasm-gc` | Journal + probe + reconcile + in-process A/B eval |
| `native_tool/` | `native` | `@process` `side_effect_sleep` + cancel mid-sleep |
| `examples/ab_eval/` | `+js+native+wasm-gc` | Prints the A/B table |
| `examples/kill_resume/` | `native` | Cancel a real child process, then probe |

## Develop this module

```bash
moon check --target js
moon build --target js
moon test --target js
moon test --target native
```

CI (GitHub Actions) runs **fmt → check → build → test** on js, and **check → build → test** on native (`libssl-dev` on Ubuntu). Native `moon check` is `continue-on-error` because that step once failed immediately on runners; build and test are required.

**Windows native:** install MSVC (“Desktop development with C++”), use *Developer PowerShell for VS*, or run `vcvars64.bat` in that shell.

## Side-effect log contract

Line format stays `SIDE_EFFECT <intent_id>`. A **complete record** is that line plus a terminating newline (`\n` or `\r\n`). Probe never treats a missing newline as “done” or “not done”.

| Log text | Probe id | Result | Why |
|----------|----------|--------|-----|
| *(empty log)* | `1` | `ConfirmedNotDone` | C2: nothing written yet |
| `SIDE_EFFECT 1\n` | `1` | `ConfirmedDone` | one complete record |
| `SIDE_EFFECT 1` (no newline) | `1` | `StillUnknown` | truncated last write |
| `SIDE_EFFECT 12` truncated from intent 12 | `1` | `StillUnknown` | must not count as done for intent 1 |
| `SIDE_EFFECT 1\n` | `12` | `ConfirmedNotDone` | other intent’s complete line is ignored |
| `SIDE_EFFECT 12\n` | `1` | `ConfirmedNotDone` | prefix ids are not half-writes of each other |
| `SIDE_EFFECT other\nnoise\n` | `1` | `StillUnknown` | terminated dirty line |
| `SIDE_EFFECT 1SIDE_EFFECT 2\n` | `1` | `StillUnknown` | glued records |
| `SIDE_EFFECT 1SIDE_EFFEC\n` | `1` | `StillUnknown` | glued truncated marker |
| `SIDE_EFFECT a \n` | `a` | `StillUnknown` | trailing space is not a clean id |
| `SIDE_EFFECT 1\n\n` | `1` | `ConfirmedDone` | blank lines carry no record |
| two complete `SIDE_EFFECT 1\n` lines | `1` | `StillUnknown` | duplicate / ambiguous |
| `SIDE_EFFECT 1\n` after truncated `SIDE_EFFECT 12` got a newline | `1` | `ConfirmedDone` | residual: newline already present; see below |

Parse rules, in order:

1. Normalize `\r\n` to `\n`. Strip a leftover trailing `\r` on each line.
2. Non-empty log that does not end with `\n` → whole log `StillUnknown`.
3. Blank lines are ignored.
4. Every other terminated line must parse as `SIDE_EFFECT <id>` with a non-empty id, no spaces/tabs, and no embedded full or truncated `SIDE_EFFECT` marker (truncated marker suffix length ≥ 5, e.g. `SIDE_`). Otherwise the whole log is `StillUnknown`.
5. Same id counts; a different clean id is ignored. 0 / 1 / 2+ matches → `ConfirmedNotDone` / `ConfirmedDone` / `StillUnknown`.

`count_side_effect_lines` uses the same complete-line scan. Unclean logs count as 0 so A/B success cannot look true on a dirty file.

### Append and recovery on a residue

- In-process `append_side_effect` refuses a non-empty log that does not end with newline: it returns the residue unchanged and does **not** insert a newline to “repair” it.
- `simulate_side_effect_sleep(..., crash=None)` and `blind_retry_once` on that residue stay `Unknown` with `receipt=false`. They do not mark `Done` for a write that never landed.
- `AfterReceipt` on the same residue also stays `Unknown` with `receipt=false` (the write never landed, so there is no observed receipt).
- `recover_once`: `Unknown` + truncated log → probe `StillUnknown` → `HumanQueue`. C1 `Recorded` + truncated log → `HumanQueue` without probing and without appending.
- Native `run_side_effect_sleep` / `spawn_side_effect_sleep`: if the on-disk log is truncated or unreadable, the child only sleeps and does not append. Both functions return `Unit`, so callers cannot tell write vs skip from the return value; they should probe afterwards. Missing or empty files may still be appended.

### `intent_id` rules

`record_intent` abort (does not return) when the id is empty, contains space/tab/control characters, or embeds `SIDE_EFFECT` / a truncated marker suffix of length ≥ 5. That keeps a recorded id from writing a line that probe can never parse.

### Residual risk

The current format cannot tell these apart from a real complete record:

- truncated `SIDE_EFFECT 12` later given a newline → looks like `SIDE_EFFECT 1\n`
- short glue such as `SIDE_EFFECT 1S\n` → looks like intent `1S`

Those need an external newline, a crafted log, or a second marker cut to fewer than five characters. Normal append refuses to continue a truncated residue. Length prefixes / checksums would be later hardening.

### Native I/O notes

Avoid linking `async/fs` with `async/process` in one binary; file helpers go through the shell.

Complete native writes:

- Windows: `Add-Content` writes the line plus CRLF.
- Unix: `printf '%s\n' ... >>` writes the line plus `\n`. Single quotes in the path or id are escaped.

`powershell -Command` appends **one** extra CRLF to captured stdout. `read_text_file` strips that sentinel before returning `Text`. After the strip, a complete file still ends with its own newline; a truncated file still has none. Probe then normalizes `\r\n`.

Tests seed a truncated residue with `write_text_raw` (`Set-Content -NoNewline` / `printf '%s'`), not with the append path.

### Promise to test

| Promise | Test |
|---------|------|
| Rejection counterexample: `SIDE_EFFECT 1` is not done for `1` | `probe: truncated SIDE_EFFECT 12 as SIDE_EFFECT 1 is still unknown for 1` |
| Prefix ids on a shared log | `probe: complete SIDE_EFFECT 1 does not block intent 12` |
| Other complete id is not this intent | `probe: complete SIDE_EFFECT 12 does not count as intent 1` |
| Dirty terminated line | `probe: terminated unparseable line is still unknown` |
| Blank lines ignored | `probe: blank lines do not hide a complete record` |
| CRLF | `probe: CRLF-terminated complete line is confirmed done` |
| Count ignores truncated residue | `count: truncated complete-looking line is not a complete match` |
| Glued records / truncated marker | `probe: glued truncated residue and next record is still unknown` |
| Glued truncated marker without space | `probe: glued truncated marker without trailing space is still unknown` |
| Trailing space in id | `probe: trailing space on id is still unknown not confirmed not done` |
| Half-written own line | `probe: half-written line -> still unknown` |
| C2 empty log | `C2 mid_tool before append: probe ConfirmedNotDone then redispatch` |
| Refuse append on residue | `append_side_effect refuses truncated log instead of completing it` |
| Simulate on residue does not mark Done | `simulate on truncated log does not mark Done or claim a receipt` |
| Blind retry on residue stays Unknown | `blind_retry_once on truncated log stays Unknown` |
| Unknown + residue → human | `recover_once: truncated log goes HumanQueue, not Skip or Retry` |
| C1 + residue → human, no probe | `C1 recover on truncated log goes HumanQueue instead of redispatch` |
| Native refuse append | `append refuses truncated log already on disk` |
| Residual: newline-completed residue | `probe: truncated residue completed with newline looks done for 1` |
| Read failure → human | `side effect present then unreadable log goes human not retry` |
| Missing file → retry | `never-written log under accessible parent -> Retry, not HumanQueue` |

This slice does **not** add length prefixes, checksums, fingerprint matching, an on-disk journal, or a wired human-queue. Those stay later hardening.

## Relation to nearby projects

| Project | Role | Ours |
|---------|------|------|
| `moonbitlang/workflow` | Durable execution / step replay | We do not replace this |
| `vectie/moonclaw` | Turn/operation recovery, `outcome_unknown` to agent | We package probe three-state as a reusable library |
| `liying-han/moonresilience` | Retry / circuit breaker | Adjacent, not UNKNOWN+probe |
| `vectie/moongate` | Routing / usage | Not recovery |
| `icyaaaww/moonguard` | File-plan preview | Not generic tool UNKNOWN |

## Later hardening

- Optional durable journal on disk
- Length prefixes / checksums for the residual log cases above

## Demo recording

A short kill→resume recording is still planned: cancel the child process, probe the log, and skip redispatch. Until that clip is published, reproduce the same path with `moon run --target native examples/kill_resume`.

## License

MIT
