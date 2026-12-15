///|
/// Seam: real OS child appends SIDE_EFFECT then sleeps.
async test "side_effect_sleep writes exactly one log line" {
  let dir = @native_tool.make_temp_dir(prefix="mtr-sleep-")
  defer ignore(@native_tool.remove_dir(dir))
  let log_path = @native_tool.join_path(dir, "side.log")
  @native_tool.run_side_effect_sleep(log_path, "t-ok", sleep_ms=200)
  let text = @native_tool.read_text_file(log_path)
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
  let after_recover = @native_tool.read_text_file(log_path)
  assert_eq(
    @recovery.probe_side_effect_log(after_recover, "t-kill"),
    @recovery.ConfirmedDone,
  )

  // Blind retry: dispatch again without probing → second side effect.
  @native_tool.run_side_effect_sleep(log_path, "t-kill", sleep_ms=100)
  let after_blind = @native_tool.read_text_file(log_path)
  assert_eq(
    @recovery.probe_side_effect_log(after_blind, "t-kill"),
    @recovery.StillUnknown,
  )
}
