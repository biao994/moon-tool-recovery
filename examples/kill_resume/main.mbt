///|
/// Real OS demo: spawn append-then-sleep, kill mid-sleep, probe, skip redispatch.
async fn main {
  println("moon-tool-recovery example: real kill → resume")
  let dir = @native_tool.make_temp_dir(prefix="mtr-demo-")
  defer ignore(@native_tool.remove_dir(dir))
  let log_path = @native_tool.join_path(dir, "side.log")

  let outcome = @native_tool.kill_mid_sleep_and_recover(
    log_path,
    "demo-1",
    sleep_ms=5000,
    kill_after_ms=800,
  )
  println("after kill+probe: decision=Skip expected")
  match outcome.decision {
    @recovery.HumanQueue => {
      println(
        "HumanQueue: Trace unreadable — do not treat as FAIL (no redispatch)",
      )
      @env.exit(0)
    }
    @recovery.Skip => ()
    @recovery.Retry => {
      println("FAIL: expected Skip (or HumanQueue on read failure)")
      @env.exit(1)
    }
  }
  guard outcome.probe is @recovery.ConfirmedDone else {
    println("FAIL: expected ConfirmedDone")
    @env.exit(1)
  }
  match @native_tool.read_text_file(log_path) {
    @native_tool.Text(text) => {
      println("log after recover: \{text}")
      guard @recovery.probe_side_effect_log(text, "demo-1")
        is @recovery.ConfirmedDone else {
        println("FAIL: side effect not exactly once")
        @env.exit(1)
      }
    }
    @native_tool.Missing | @native_tool.Unavailable => {
      println(
        "HumanQueue path: post-recover Trace unreadable — OK, no redispatch",
      )
      @env.exit(0)
    }
  }

  // Show what blind retry would do
  @native_tool.run_side_effect_sleep(log_path, "demo-1", sleep_ms=100)
  match @native_tool.read_text_file(log_path) {
    @native_tool.Text(blind) => {
      println("blind retry would produce: \{blind}")
      guard @recovery.probe_side_effect_log(blind, "demo-1")
        is @recovery.StillUnknown else {
        println("FAIL: blind retry should double-write")
        @env.exit(1)
      }
      println("OK: probe skipped redispatch; blind retry double-wrote")
    }
    @native_tool.Missing | @native_tool.Unavailable => {
      println("FAIL: expected Text after blind retry write")
      @env.exit(1)
    }
  }
}
