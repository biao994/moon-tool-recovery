///|
/// Seam: real OS child appends SIDE_EFFECT then sleeps.
async test "side_effect_sleep writes exactly one log line" {
  let dir = @native_tool.make_temp_dir(prefix="mtr-sleep-")
  defer ignore(@native_tool.remove_dir(dir))
  let log_path = @native_tool.join_path(dir, "side.log")
  @native_tool.run_side_effect_sleep(log_path, "t-ok", sleep_ms=200)
  guard @native_tool.read_text_file(log_path) is Text(text) else {
    fail("expected Text after successful write")
  }
  assert_eq(text, "SIDE_EFFECT t-ok\n")
  assert_eq(
    @recovery.probe_side_effect_log(text, "t-ok"),
    @recovery.ConfirmedDone,
  )
}

///|
/// Seam: kill after append during sleep → UNKNOWN → probe Skip (no double write).
async test "kill mid-sleep then probe skips; blind retry doubles" {
  let dir = @native_tool.make_temp_dir(prefix="mtr-kill-")
  defer ignore(@native_tool.remove_dir(dir))
  let log_path = @native_tool.join_path(dir, "side.log")
  let outcome = @native_tool.kill_mid_sleep_and_recover(
    log_path,
    "t-kill",
    sleep_ms=5000,
    kill_after_ms=800,
  )
  assert_eq(outcome.decision, @recovery.Skip)
  assert_eq(outcome.probe, @recovery.ConfirmedDone)
  assert_eq(outcome.entry.status, @recovery.Done)
  guard @native_tool.read_text_file(log_path) is Text(after_recover) else {
    fail("expected Text after recover")
  }
  assert_eq(
    @recovery.probe_side_effect_log(after_recover, "t-kill"),
    @recovery.ConfirmedDone,
  )

  // Blind retry: dispatch again without probing → second side effect.
  @native_tool.run_side_effect_sleep(log_path, "t-kill", sleep_ms=100)
  guard @native_tool.read_text_file(log_path) is Text(after_blind) else {
    fail("expected Text after blind retry")
  }
  assert_eq(
    @recovery.probe_side_effect_log(after_blind, "t-kill"),
    @recovery.StillUnknown,
  )
}

///|
/// Seam: side effect already written on log_path, then that *same* path becomes
/// unreadable (file replaced by a directory) → StillUnknown / HumanQueue.
/// Do not use "file missing" as the unread case (that is ConfirmedNotDone).
async test "side effect present then unreadable log goes human not retry" {
  let dir = @native_tool.make_temp_dir(prefix="mtr-unavail-")
  defer ignore(@native_tool.remove_dir(dir))
  let log_path = @native_tool.join_path(dir, "side.log")
  @native_tool.run_side_effect_sleep(log_path, "t-unavail", sleep_ms=200)
  @native_tool.replace_file_with_dir(log_path)
  let entry = @recovery.record_intent("t-unavail", "fp:t-unavail")
  let dispatched = @recovery.mark_dispatched(entry).unwrap()
  let unknown = @recovery.mark_unknown(dispatched).unwrap()
  let outcome = @native_tool.probe_after_unknown(unknown, log_path)
  assert_eq(outcome.probe, @recovery.StillUnknown)
  assert_eq(outcome.decision, @recovery.HumanQueue)
  assert_eq(outcome.entry.status, @recovery.Unknown)
}

///|
/// Seam: truncated residue on disk must not be completed or glued to a new line.
async test "append refuses truncated log already on disk" {
  let dir = @native_tool.make_temp_dir(prefix="mtr-trunc-")
  defer ignore(@native_tool.remove_dir(dir))
  let log_path = @native_tool.join_path(dir, "side.log")
  @native_tool.write_text_raw(log_path, "SIDE_EFFECT 12")
  @native_tool.run_side_effect_sleep(log_path, "1", sleep_ms=50)
  guard @native_tool.read_text_file(log_path) is Text(text) else {
    fail("expected Text after refused append")
  }
  assert_eq(text, "SIDE_EFFECT 12")
  assert_eq(@recovery.probe_side_effect_log(text, "1"), @recovery.StillUnknown)
}

///|
/// Seam: parent accessible + leaf absent → Missing → ConfirmedNotDone / Retry
/// (never appended). Must not become HumanQueue or collapse to Text("").
async test "never-written log under accessible parent -> Retry, not HumanQueue" {
  let dir = @native_tool.make_temp_dir(prefix="mtr-missing-")
  defer ignore(@native_tool.remove_dir(dir))
  let log_path = @native_tool.join_path(dir, "never-written.log")
  let entry = @recovery.record_intent("t-missing", "fp:t-missing")
  let dispatched = @recovery.mark_dispatched(entry).unwrap()
  let unknown = @recovery.mark_unknown(dispatched).unwrap()
  let outcome = @native_tool.probe_after_unknown(unknown, log_path)
  assert_eq(outcome.probe, @recovery.ConfirmedNotDone)
  assert_eq(outcome.decision, @recovery.Retry)
  assert_eq(outcome.entry.status, @recovery.Unknown)
}
