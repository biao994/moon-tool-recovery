# ADR 0001: Probe adjudication vs `moonbitlang/workflow`

## Status

Accepted

## Context

Agents need two different recovery stories:

1. **Step / call replay** — “this workflow step already finished; do not pay again.”
2. **Tool side-effect uncertainty** — “we dispatched a tool, got no receipt; did the side effect happen?”

`moonbitlang/workflow` journals agent **call outcomes** and replays finished work. Its docs note that durability covers calls/outcomes, not arbitrary external side effects.

## Decision

`moon-tool-recovery` is a thin **probe layer** for a single tool dispatch:

- Minimal journal: `intent_id` + status + side-effect fingerprint (not a durable workflow log).
- On `Unknown` only: run a tool-specific probe → Skip / Retry / HumanQueue.
- Do **not** implement generic durable execution or step replay.

Use `workflow` when you need program resume across steps. Use this library when a single non-idempotent tool may have run with a missing receipt.

## Consequences

- Clear boundary for competition / ecosystem review (not a duplicate of `workflow`).
- Callers must supply an observable side-effect (e.g. append log); tools without a probe degrade to `StillUnknown` → human.
- Durable on-disk journal remains optional and out of scope for the first slice.
