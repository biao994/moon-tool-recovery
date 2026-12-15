///|
/// Minimal demo: crash after side effect but before receipt, then recover with probe.
fn main {
  println("moon-tool-recovery example: kill → resume (simulated)")
  let crashed = @recovery.simulate_side_effect_sleep(
    "demo-1",
    "fp:demo-1",
    "",
    @recovery.BeforeReceipt,
  )
  println("after crash: status=Unknown log=\{crashed.log_text}")
  assert_eq(crashed.entry.status, @recovery.Unknown)

  let (recovered, log_after) = @recovery.recover_once(
    crashed.entry,
    crashed.log_text,
  )
  assert_eq(recovered.decision, @recovery.Skip)
  assert_eq(recovered.probe, @recovery.ConfirmedDone)
  assert_eq(recovered.entry.status, @recovery.Done)
  println("after probe: decision=Skip status=Done probe=ConfirmedDone")
  println("side-effect lines still exactly once: \{log_after}")

  let blind = @recovery.blind_retry_once(crashed.entry, crashed.log_text)
  println("blind retry would produce: \{blind.log_text}")
}
