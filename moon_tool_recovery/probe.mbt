///|
/// Format one append-log side-effect line for an intent.
pub fn side_effect_line(intent_id : String) -> String {
  "SIDE_EFFECT \{intent_id}"
}

///|
/// Parse a terminated `SIDE_EFFECT <intent_id>` line.
/// Empty remainder, or residue glued to the next record, fails.
fn parse_side_effect_id(line : StringView) -> String? {
  let line = match line.strip_suffix("\r") {
    Some(stripped) => stripped
    None => line
  }
  match line.strip_prefix("SIDE_EFFECT ") {
    Some(id) =>
      // Empty remainder, or residue glued to the next `SIDE_EFFECT ` record.
      if id.is_empty() || id.contains("SIDE_EFFECT ") {
        None
      } else {
        Some(id.to_owned())
      }
    None => None
  }
}

///|
fn normalize_log_newlines(log_text : String) -> String {
  log_text.replace_all(old="\r\n", new="\n")
}

///|
/// Non-empty log that does not end with a newline is a truncated last write.
pub fn side_effect_log_is_truncated(log_text : String) -> Bool {
  let normalized = normalize_log_newlines(log_text)
  !normalized.is_empty() && !normalized.has_suffix("\n")
}

///|
/// Scan complete SIDE_EFFECT lines. None means the log is truncated or
/// contains a terminated line that cannot be parsed.
fn scan_complete_side_effect_matches(
  log_text : String,
  intent_id : String,
) -> Int32? {
  let log_text = normalize_log_newlines(log_text)
  if log_text.is_empty() {
    return Some(0)
  }
  // Non-empty log that does not end with newline is a truncated last write.
  if !log_text.has_suffix("\n") {
    return None
  }
  let body = log_text[:log_text.length() - 1].to_owned()
  let mut matches = 0
  for line in body.split("\n") {
    // Blank lines carry no record; skip them instead of treating the log as dirty.
    let without_cr = match line.strip_suffix("\r") {
      Some(stripped) => stripped
      None => line
    }
    if without_cr.is_empty() {
      continue
    }
    match parse_side_effect_id(line) {
      Some(id) => if id == intent_id { matches = matches + 1 }
      None => return None
    }
  }
  Some(matches)
}

///|
/// Probe an append-style side-effect log.
///
/// - empty log → ConfirmedNotDone
/// - non-empty log that does not end with newline → StillUnknown (truncated)
/// - 0 complete lines for intent → ConfirmedNotDone
/// - 1 complete line → ConfirmedDone
/// - 2+ complete lines → StillUnknown (ambiguity / double write)
/// - blank lines are ignored
/// - terminated non-blank line that is not `SIDE_EFFECT <id>` → StillUnknown
pub fn probe_side_effect_log(
  log_text : String,
  intent_id : String,
) -> ProbeResult {
  match scan_complete_side_effect_matches(log_text, intent_id) {
    None => StillUnknown
    Some(0) => ConfirmedNotDone
    Some(1) => ConfirmedDone
    Some(_) => StillUnknown
  }
}

///|
/// Count complete SIDE_EFFECT lines for an intent (for A/B metrics).
/// Unclean logs (truncated / unparseable) count as 0 so they cannot look successful.
pub fn count_side_effect_lines(log_text : String, intent_id : String) -> Int32 {
  match scan_complete_side_effect_matches(log_text, intent_id) {
    Some(n) => n
    None => 0
  }
}
