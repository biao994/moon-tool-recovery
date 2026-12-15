///|
/// Format one append-log side-effect line for an intent.
pub fn side_effect_line(intent_id : String) -> String {
  "SIDE_EFFECT \{intent_id}"
}

///|
/// Probe an append-style side-effect log.
///
/// - 0 exact lines for intent → ConfirmedNotDone
/// - 1 exact line → ConfirmedDone
/// - 2+ exact lines → StillUnknown (ambiguity / double write)
/// - a proper prefix of the expected line → StillUnknown (half-written)
pub fn probe_side_effect_log(
  log_text : String,
  intent_id : String,
) -> ProbeResult {
  let expected = side_effect_line(intent_id)
  let mut matches = 0
  for line in log_text.split("\n") {
    if line.is_empty() {
      continue
    }
    if line == expected {
      matches = matches + 1
      continue
    }
    // Half-written: non-empty proper prefix of the expected line.
    if expected.has_prefix(line) {
      return StillUnknown
    }
  }
  match matches {
    0 => ConfirmedNotDone
    1 => ConfirmedDone
    _ => StillUnknown
  }
}

///|
/// Count exact SIDE_EFFECT lines for an intent (for A/B metrics).
pub fn count_side_effect_lines(log_text : String, intent_id : String) -> Int32 {
  let expected = side_effect_line(intent_id)
  let mut matches = 0
  for line in log_text.split("\n") {
    if line == expected {
      matches = matches + 1
    }
  }
  matches
}
