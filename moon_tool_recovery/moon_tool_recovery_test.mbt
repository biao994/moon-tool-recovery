///|
test "happy path: recorded -> dispatched -> done" {
  let entry = @moon_tool_recovery.record_intent(
    "intent-1", "fp:append:intent-1",
  )
  assert_eq(entry.status, @moon_tool_recovery.Recorded)
  let dispatched = @moon_tool_recovery.mark_dispatched(entry).unwrap()
  assert_eq(dispatched.status, @moon_tool_recovery.Dispatched)
  let done = @moon_tool_recovery.mark_done(dispatched).unwrap()
  assert_eq(done.status, @moon_tool_recovery.Done)
  assert_eq(done.intent_id, "intent-1")
  assert_eq(done.fingerprint, "fp:append:intent-1")
}

///|
test "dispatched timeout becomes unknown" {
  let entry = @moon_tool_recovery.record_intent(
    "intent-2", "fp:append:intent-2",
  )
  let dispatched = @moon_tool_recovery.mark_dispatched(entry).unwrap()
  let unknown = @moon_tool_recovery.mark_unknown(dispatched).unwrap()
  assert_eq(unknown.status, @moon_tool_recovery.Unknown)
}

///|
test "cannot mark done without dispatch" {
  let entry = @moon_tool_recovery.record_intent("intent-3", "fp:x")
  assert_true(@moon_tool_recovery.mark_done(entry) is Err(_))
}

///|
test "cannot mark unknown from recorded" {
  let entry = @moon_tool_recovery.record_intent("intent-4", "fp:x")
  assert_true(@moon_tool_recovery.mark_unknown(entry) is Err(_))
}

///|
test "probe: zero matching lines -> confirmed not done" {
  let result = @moon_tool_recovery.probe_side_effect_log("", "intent-a")
  assert_eq(result, @moon_tool_recovery.ConfirmedNotDone)
}

///|
test "probe: one aligned line -> confirmed done" {
  let log = "SIDE_EFFECT intent-a\n"
  let result = @moon_tool_recovery.probe_side_effect_log(log, "intent-a")
  assert_eq(result, @moon_tool_recovery.ConfirmedDone)
}

///|
test "probe: two matching lines -> still unknown" {
  let log = "SIDE_EFFECT intent-a\nSIDE_EFFECT intent-a\n"
  let result = @moon_tool_recovery.probe_side_effect_log(log, "intent-a")
  assert_eq(result, @moon_tool_recovery.StillUnknown)
}

///|
test "probe: half-written line -> still unknown" {
  let log = "SIDE_EFFECT inten"
  let result = @moon_tool_recovery.probe_side_effect_log(log, "intent-a")
  assert_eq(result, @moon_tool_recovery.StillUnknown)
}

///|
test "probe: unrelated lines do not count" {
  let log = "SIDE_EFFECT other\nnoise\n"
  let result = @moon_tool_recovery.probe_side_effect_log(log, "intent-a")
  assert_eq(result, @moon_tool_recovery.ConfirmedNotDone)
}

///|
test "reconcile: confirmed done -> skip and mark done" {
  let entry = unknown_entry("r1")
  let outcome = @moon_tool_recovery.reconcile(
    entry,
    @moon_tool_recovery.ConfirmedDone,
  ).unwrap()
  assert_eq(outcome.decision, @moon_tool_recovery.Skip)
  assert_eq(outcome.entry.status, @moon_tool_recovery.Done)
}

///|
test "reconcile: confirmed not done -> retry stays unknown until redispatch" {
  let entry = unknown_entry("r2")
  let outcome = @moon_tool_recovery.reconcile(
    entry,
    @moon_tool_recovery.ConfirmedNotDone,
  ).unwrap()
  assert_eq(outcome.decision, @moon_tool_recovery.Retry)
  assert_eq(outcome.entry.status, @moon_tool_recovery.Unknown)
}

///|
test "reconcile: still unknown -> human queue" {
  let entry = unknown_entry("r3")
  let outcome = @moon_tool_recovery.reconcile(
    entry,
    @moon_tool_recovery.StillUnknown,
  ).unwrap()
  assert_eq(outcome.decision, @moon_tool_recovery.HumanQueue)
  assert_eq(outcome.entry.status, @moon_tool_recovery.Unknown)
}

///|
test "reconcile refuses non-unknown without probe" {
  let entry = @moon_tool_recovery.record_intent("r4", "fp")
  let dispatched = @moon_tool_recovery.mark_dispatched(entry).unwrap()
  assert_true(
    @moon_tool_recovery.reconcile(dispatched, @moon_tool_recovery.ConfirmedDone)
    is Err(_),
  )
}

///|
test "reconcile_log probes only on unknown" {
  let entry = unknown_entry("r5")
  let log = "SIDE_EFFECT r5\n"
  let outcome = @moon_tool_recovery.reconcile_log(entry, log).unwrap()
  assert_eq(outcome.probe, @moon_tool_recovery.ConfirmedDone)
  assert_eq(outcome.decision, @moon_tool_recovery.Skip)
}

///|
fn unknown_entry(id : String) -> @moon_tool_recovery.JournalEntry {
  let entry = @moon_tool_recovery.record_intent(id, "fp:\{id}")
  let dispatched = @moon_tool_recovery.mark_dispatched(entry).unwrap()
  @moon_tool_recovery.mark_unknown(dispatched).unwrap()
}

///|
test "append_side_effect is non-idempotent" {
  let once = @moon_tool_recovery.append_side_effect("", "x")
  let twice = @moon_tool_recovery.append_side_effect(once, "x")
  assert_eq(
    @moon_tool_recovery.probe_side_effect_log(once, "x"),
    @moon_tool_recovery.ConfirmedDone,
  )
  assert_eq(
    @moon_tool_recovery.probe_side_effect_log(twice, "x"),
    @moon_tool_recovery.StillUnknown,
  )
}

///|
test "C3 before_receipt: probe skips blind double-write" {
  let crashed = @moon_tool_recovery.simulate_side_effect_sleep(
    "c3",
    "fp:c3",
    "",
    @moon_tool_recovery.BeforeReceipt,
  )
  assert_eq(crashed.entry.status, @moon_tool_recovery.Unknown)
  let recovered = @moon_tool_recovery.recover_once(
    crashed.entry,
    crashed.log_text,
  )
  assert_eq(recovered.decision, @moon_tool_recovery.Skip)
  assert_eq(recovered.probe, Some(@moon_tool_recovery.ConfirmedDone))
  assert_eq(
    @moon_tool_recovery.probe_side_effect_log(recovered.log_text, "c3"),
    @moon_tool_recovery.ConfirmedDone,
  )
  let blind = @moon_tool_recovery.blind_retry_once(
    crashed.entry,
    crashed.log_text,
  )
  assert_eq(
    @moon_tool_recovery.probe_side_effect_log(blind.log_text, "c3"),
    @moon_tool_recovery.StillUnknown,
  )
}

///|
test "C4 after_receipt: probe skips; status stays Done without redispatch" {
  let crashed = @moon_tool_recovery.simulate_side_effect_sleep(
    "c4",
    "fp:c4",
    "",
    @moon_tool_recovery.AfterReceipt,
  )
  assert_eq(crashed.entry.status, @moon_tool_recovery.Unknown)
  assert_true(crashed.receipt)
  let recovered = @moon_tool_recovery.recover_once(
    crashed.entry,
    crashed.log_text,
  )
  assert_eq(recovered.decision, @moon_tool_recovery.Skip)
  assert_eq(recovered.probe, Some(@moon_tool_recovery.ConfirmedDone))
  assert_eq(recovered.entry.status, @moon_tool_recovery.Done)
  assert_eq(
    @moon_tool_recovery.probe_side_effect_log(recovered.log_text, "c4"),
    @moon_tool_recovery.ConfirmedDone,
  )
}

///|
test "human queue receives still-unknown" {
  let entry = unknown_entry("hq")
  let outcome = @moon_tool_recovery.reconcile(
    entry,
    @moon_tool_recovery.StillUnknown,
  ).unwrap()
  let queue = @moon_tool_recovery.enqueue_human(
    @moon_tool_recovery.empty_human_queue(),
    outcome,
  )
  assert_eq(@moon_tool_recovery.human_queue_len(queue), 1)
}

///|
test "C1 after_intent: recover redispatches without probe" {
  let crashed = @moon_tool_recovery.simulate_side_effect_sleep(
    "c1",
    "fp:c1",
    "",
    @moon_tool_recovery.AfterIntent,
  )
  assert_eq(crashed.entry.status, @moon_tool_recovery.Recorded)
  let recovered = @moon_tool_recovery.recover_once(
    crashed.entry,
    crashed.log_text,
  )
  assert_eq(recovered.decision, @moon_tool_recovery.Retry)
  assert_true(recovered.probe is None)
  assert_eq(recovered.entry.status, @moon_tool_recovery.Done)
  assert_eq(
    @moon_tool_recovery.probe_side_effect_log(recovered.log_text, "c1"),
    @moon_tool_recovery.ConfirmedDone,
  )
}

///|
test "C2 mid_tool before append: probe ConfirmedNotDone then redispatch" {
  let crashed = @moon_tool_recovery.simulate_side_effect_sleep(
    "c2",
    "fp:c2",
    "",
    @moon_tool_recovery.MidTool,
  )
  assert_eq(crashed.entry.status, @moon_tool_recovery.Unknown)
  assert_eq(
    @moon_tool_recovery.probe_side_effect_log(crashed.log_text, "c2"),
    @moon_tool_recovery.ConfirmedNotDone,
  )
  let recovered = @moon_tool_recovery.recover_once(
    crashed.entry,
    crashed.log_text,
  )
  assert_eq(recovered.decision, @moon_tool_recovery.Retry)
  assert_eq(recovered.probe, Some(@moon_tool_recovery.ConfirmedNotDone))
  assert_eq(
    @moon_tool_recovery.probe_side_effect_log(recovered.log_text, "c2"),
    @moon_tool_recovery.ConfirmedDone,
  )
}

///|
test "default eval tasks are 20 = C1-C4 x5" {
  let tasks = @moon_tool_recovery.default_eval_tasks()
  assert_eq(tasks.length(), 20)
  assert_eq(tasks[0].id, "C1-1")
  assert_eq(tasks[5].id, "C2-1")
  assert_eq(tasks[10].id, "C3-1")
  assert_eq(tasks[15].id, "C4-1")
  assert_eq(tasks[19].id, "C4-5")
}

///|
test "A/B preliminary: B duplicates 0; A duplicates on C3/C4 > 0" {
  let tasks = @moon_tool_recovery.default_eval_tasks()
  let a = @moon_tool_recovery.run_group_a(tasks)
  let b = @moon_tool_recovery.run_group_b(tasks)
  assert_eq(a.task_count, 20)
  assert_eq(b.task_count, 20)
  assert_eq(b.duplicate_side_effects, 0)
  assert_eq(b.success, 20)
  assert_eq(b.confirmed_done, 10)
  assert_eq(b.confirmed_not_done, 5)
  // C1 redispatches with probe=None — not counted in probe columns
  assert_eq(a.success, 10)
  // C3+C4 = 10 tasks; blind retry after append doubles each
  assert_eq(a.duplicate_side_effects, 10)
  assert_true(b.still_unknown * 100 / b.task_count <= 10)
  assert_true(b.dispatch_count < a.dispatch_count)
}
