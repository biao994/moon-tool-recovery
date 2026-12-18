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
#cfg(not(platform="windows"))
fn posix_single_quote(s : String) -> String {
  "'" + s.replace_all(old="'", new="'\\''") + "'"
}

///|
/// Write exact text with no extra newline. Used to seed truncated residues.
#cfg(platform="windows")
pub async fn write_text_raw(path : String, text : String) -> Unit {
  let path_ps = path.replace_all(old="'", new="''")
  let text_ps = text.replace_all(old="'", new="''")
  let _ = @process.run("powershell", [
    "-NoProfile",
    "-Command",
    "Set-Content -LiteralPath '\{path_ps}' -Value '\{text_ps}' -NoNewline",
  ])
}

///|
#cfg(not(platform="windows"))
pub async fn write_text_raw(path : String, text : String) -> Unit {
  let script = "printf '%s' \{posix_single_quote(text)} > \{posix_single_quote(path)}"
  let _ = @process.run("sh", ["-c", script])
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
    "sleep \{secs}.\{rem}"
  }
  let script = "printf '%s\\n' \{posix_single_quote(line)} >> \{posix_single_quote(log_path)}; \{sleep_expr}"
  ("sh", ["-c", script])
}

///|
/// Three-state Trace read: success (incl. empty file), missing under an
/// accessible parent, or environment/read failure. Do not collapse errors to "".
#derive(Eq, Debug)
pub(all) enum ReadTextResult {
  Text(String)
  Missing
  Unavailable
}

///|
/// Map shell exit codes from the read scripts below.
/// 0 = content (may be empty); 3 = parent ok + file absent; else Unavailable.
fn classify_read_exit(exit_code : Int32, stdout : String) -> ReadTextResult {
  match exit_code {
    0 => Text(stdout)
    3 => Missing
    _ => Unavailable
  }
}

///|
/// Read a UTF-8 text file via shell (avoids linking async/fs with process on Windows).
/// Scripts must distinguish missing vs failure — `cat` exit 1 alone is ambiguous.
#cfg(platform="windows")
pub async fn read_text_file(path : String) -> ReadTextResult {
  let path_ps = path.replace_all(old="'", new="''")
  // Exit 3 only when parent exists/accessible and the leaf is absent.
  // Directory / unreadable / bad parent → non-0/3 → Unavailable (human, no redispatch).
  // Stop-on-error: never force exit 0 after a failed Get-Content (would look like empty log).
  let script = "$ErrorActionPreference = 'Stop'; $p = '\{path_ps}'; try { $parent = Split-Path -LiteralPath $p } catch { exit 4 }; if ([string]::IsNullOrEmpty($parent) -or -not (Test-Path -LiteralPath $parent)) { exit 4 }; if (-not (Test-Path -LiteralPath $p)) { exit 3 }; try { $item = Get-Item -LiteralPath $p } catch { exit 6 }; if ($item.PSIsContainer) { exit 5 }; try { Get-Content -Raw -LiteralPath $p } catch { exit 6 }; exit 0"
  let result = @process.run(
    "powershell",
    ["-NoProfile", "-Command", script],
    stdout=Collect,
  )
  // `powershell -Command` appends one CRLF to stdout. Strip that sentinel so a
  // truncated file without newline is not mistaken for a complete record.
  let raw = result.stdout_text()
  let without_ps_nl = if raw.has_suffix("\r\n") {
    raw[:raw.length() - 2].to_owned()
  } else if raw.has_suffix("\n") {
    raw[:raw.length() - 1].to_owned()
  } else {
    raw
  }
  let text = without_ps_nl.replace_all(old="\r\n", new="\n")
  classify_read_exit(result.exit_code, text)
}

///|
#cfg(not(platform="windows"))
pub async fn read_text_file(path : String) -> ReadTextResult {
  // Exit 3: parent dir accessible and file does not exist.
  // Other non-zero: is-dir / unreadable / parent gone / cat I/O error → Unavailable.
  // Do not append `; exit 0` — that would mask mid-read failures as Text("").
  let script = "p=\{posix_single_quote(path)}; parent=$(dirname -- \"$p\"); if [ -z \"$parent\" ] || [ ! -d \"$parent\" ] || [ ! -x \"$parent\" ]; then exit 4; fi; if [ ! -e \"$p\" ]; then exit 3; fi; if [ -d \"$p\" ]; then exit 5; fi; if [ ! -r \"$p\" ]; then exit 6; fi; cat -- \"$p\""
  let result = @process.run("sh", ["-c", script], stdout=Collect)
  classify_read_exit(result.exit_code, result.stdout_text())
}

///|
/// Replace an existing file with an empty directory at the same path.
/// Used by native tests to make the *same* Trace path unreadable without ACL hacks.
#cfg(platform="windows")
pub async fn replace_file_with_dir(path : String) -> Unit {
  let path_ps = path.replace_all(old="'", new="''")
  let _ = @process.run("powershell", [
    "-NoProfile",
    "-Command",
    "Remove-Item -LiteralPath '\{path_ps}' -Force; New-Item -ItemType Directory -Path '\{path_ps}' | Out-Null",
  ])
}

///|
#cfg(not(platform="windows"))
pub async fn replace_file_with_dir(path : String) -> Unit {
  let q = posix_single_quote(path)
  let _ = @process.run("sh", ["-c", "rm -f \{q} && mkdir \{q}"])
}

///|
/// Create a unique temp directory for one test/demo run.
/// Known gap (backlog): shell mkdir failure is still swallowed; callers cannot
/// tell Unavailable the way `read_text_file` can.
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
  let _ = @process.run("sh", ["-c", "mkdir -p \{posix_single_quote(dir)}"])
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
  let _ = @process.run("sh", ["-c", "rm -rf \{posix_single_quote(path)}"])
}

///|
/// True when the on-disk log is a truncated residue or unreadable.
/// Missing / empty / newline-terminated files may be appended.
async fn log_blocks_append(log_path : String) -> Bool {
  match read_text_file(log_path) {
    Missing => false
    Unavailable => true
    Text(text) => @recovery.side_effect_log_is_truncated(text)
  }
}

///|
#cfg(platform="windows")
fn sleep_only_cmd(sleep_ms : Int32) -> (String, Array[String]) {
  (
    "powershell",
    ["-NoProfile", "-Command", "Start-Sleep -Milliseconds \{sleep_ms}"],
  )
}

///|
#cfg(not(platform="windows"))
fn sleep_only_cmd(sleep_ms : Int32) -> (String, Array[String]) {
  let secs = sleep_ms / 1000
  let rem = sleep_ms % 1000
  let sleep_expr = if rem == 0 {
    "sleep \{secs}"
  } else {
    "sleep \{secs}.\{rem}"
  }
  ("sh", ["-c", sleep_expr])
}

///|
/// Run append-then-sleep to completion (happy path tool body).
/// Refuses to write when the log is a truncated residue (does not complete it).
pub async fn run_side_effect_sleep(
  log_path : String,
  intent_id : String,
  sleep_ms~ : Int32,
) -> Unit {
  let (program, args) = if log_blocks_append(log_path) {
    sleep_only_cmd(sleep_ms)
  } else {
    side_effect_cmd(log_path, intent_id, sleep_ms)
  }
  let _ = @process.run(program, args)
}

///|
/// Spawn append-then-sleep in a task group (caller may cancel mid-sleep).
/// Truncated residue: sleep only, do not append.
pub async fn spawn_side_effect_sleep(
  group : @async.TaskGroup,
  log_path : String,
  intent_id : String,
  sleep_ms~ : Int32,
) -> @process.Process {
  let (program, args) = if log_blocks_append(log_path) {
    sleep_only_cmd(sleep_ms)
  } else {
    side_effect_cmd(log_path, intent_id, sleep_ms)
  }
  @process.spawn(group, program, args)
}

///|
/// After Unknown: read Trace with three-state I/O, then reconcile.
/// Missing → ConfirmedNotDone (never appended under an accessible parent).
/// Unavailable → StillUnknown → HumanQueue (do not redispatch).
/// Text → reconcile_log as usual.
///
/// Missing/Unavailable deliberately call `reconcile` with an explicit probe,
/// bypassing `reconcile_log`: empty-string probing must stay "ConfirmedNotDone"
/// for in-process C2, but Trace *read failure* is not an empty log.
pub async fn probe_after_unknown(
  entry : @recovery.JournalEntry,
  log_path : String,
) -> @recovery.ReconcileOutcome {
  match read_text_file(log_path) {
    Text(text) => @recovery.reconcile_log(entry, text).unwrap()
    Missing => @recovery.reconcile(entry, @recovery.ConfirmedNotDone).unwrap()
    Unavailable => @recovery.reconcile(entry, @recovery.StillUnknown).unwrap()
  }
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
  probe_after_unknown(unknown, log_path)
}
