///|
#cfg(platform="windows")
pub fn join_path(dir : String, name : String) -> String {
  dir + "\\" + name
}

///|
#cfg(not(platform="windows"))
pub fn join_path(dir : String, name : String) -> String {
  dir + "/" + name
}

///|
/// Build the OS command that appends one SIDE_EFFECT line, then sleeps.
#cfg(platform="windows")
fn side_effect_cmd(
  log_path : String,
  intent_id : String,
  sleep_ms : Int32,
) -> (String, Array[String]) {
  let line = @recovery.side_effect_line(intent_id)
  let path_ps = log_path.replace_all(old="'", new="''")
  let line_ps = line.replace_all(old="'", new="''")
  let script = "Add-Content -LiteralPath '\{path_ps}' -Value '\{line_ps}'; Start-Sleep -Milliseconds \{sleep_ms}"
  ("powershell", ["-NoProfile", "-Command", script])
}

///|
#cfg(not(platform="windows"))
fn side_effect_cmd(
  log_path : String,
  intent_id : String,
  sleep_ms : Int32,
) -> (String, Array[String]) {
  let line = @recovery.side_effect_line(intent_id)
  let secs = sleep_ms / 1000
  let rem = sleep_ms % 1000
  let sleep_expr = if rem == 0 {
    "sleep \{secs}"
  } else {
    "sleep \{secs\}.\{rem}"
  }
  let script = "printf '%s\\n' '\{line}' >> '\{log_path}'; \{sleep_expr}"
  ("sh", ["-c", script])
}

///|
/// Read a UTF-8 text file via shell (avoids linking async/fs with process on Windows).
#cfg(platform="windows")
pub async fn read_text_file(path : String) -> String {
  let path_ps = path.replace_all(old="'", new="''")
  let script = "if (Test-Path -LiteralPath '\{path_ps}') { Get-Content -Raw -LiteralPath '\{path_ps}' } else { '' }"
  let result = @process.run(
    "powershell",
    ["-NoProfile", "-Command", script],
    stdout=Collect,
  )
  result.stdout_text().replace_all(old="\r\n", new="\n")
}

///|
#cfg(not(platform="windows"))
pub async fn read_text_file(path : String) -> String {
  let result = @process.run(
    "sh",
    ["-c", "cat '\{path}' 2>/dev/null || true"],
    stdout=Collect,
  )
  result.stdout_text()
}

///|
/// Create a unique temp directory for one test/demo run.
#cfg(platform="windows")
pub async fn make_temp_dir(prefix~ : String) -> String {
  let base = match @env.get_env_var("TEMP") {
    Some(t) => t
    None => "."
  }
  let dir = "\{base}\\\{prefix}\{@env.now()}"
  let path_ps = dir.replace_all(old="'", new="''")
  let _ = @process.run("powershell", [
    "-NoProfile",
    "-Command",
    "New-Item -ItemType Directory -Force -Path '\{path_ps}' | Out-Null",
  ])
  dir
}

///|
#cfg(not(platform="windows"))
pub async fn make_temp_dir(prefix~ : String) -> String {
  let base = match @env.get_env_var("TMPDIR") {
    Some(t) => t
    None => "/tmp"
  }
  let dir = "\{base}/\{prefix}\{@env.now()}"
  let _ = @process.run("sh", ["-c", "mkdir -p '\{dir}'"])
  dir
}

///|
#cfg(platform="windows")
pub async fn remove_dir(path : String) -> Unit {
  let path_ps = path.replace_all(old="'", new="''")
  let _ = @process.run("powershell", [
    "-NoProfile",
    "-Command",
    "Remove-Item -LiteralPath '\{path_ps}' -Recurse -Force -ErrorAction SilentlyContinue",
  ])
}

///|
#cfg(not(platform="windows"))
pub async fn remove_dir(path : String) -> Unit {
  let _ = @process.run("sh", ["-c", "rm -rf '\{path}'"])
}

///|
/// Run append-then-sleep to completion (happy path tool body).
pub async fn run_side_effect_sleep(
  log_path : String,
  intent_id : String,
  sleep_ms~ : Int32,
) -> Unit {
  let (program, args) = side_effect_cmd(log_path, intent_id, sleep_ms)
  let _ = @process.run(program, args)
}

///|
/// Spawn append-then-sleep in a task group (caller may cancel mid-sleep).
pub async fn spawn_side_effect_sleep(
  group : @async.TaskGroup,
  log_path : String,
  intent_id : String,
  sleep_ms~ : Int32,
) -> @process.Process {
  let (program, args) = side_effect_cmd(log_path, intent_id, sleep_ms)
  @process.spawn(group, program, args)
}

///|
/// Dispatch → kill during sleep → mark Unknown → probe reconcile.
pub async fn kill_mid_sleep_and_recover(
  log_path : String,
  intent_id : String,
  sleep_ms~ : Int32,
  kill_after_ms~ : Int32,
) -> @recovery.ReconcileOutcome {
  let entry = @recovery.record_intent(intent_id, "fp:\{intent_id}")
  let dispatched = @recovery.mark_dispatched(entry).unwrap()
  @async.with_task_group(group => {
    let child = spawn_side_effect_sleep(group, log_path, intent_id, sleep_ms~)
    @async.sleep(kill_after_ms)
    child.cancel()
    let _ = child.wait()
  })
  let unknown = @recovery.mark_unknown(dispatched).unwrap()
  let text = read_text_file(log_path)
  @recovery.reconcile_log(unknown, text).unwrap()
}
