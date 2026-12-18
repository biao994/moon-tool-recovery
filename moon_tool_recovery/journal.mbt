///|
fn intent_id_is_valid(intent_id : String) -> Bool {
  if intent_id.is_empty() ||
    id_has_space_or_tab(intent_id[:]) ||
    id_contains_glued_marker(intent_id[:]) {
    return false
  }
  for c in intent_id {
    if c.is_control() {
      return false
    }
  }
  true
}

///|
/// Record an intent before dispatch. Happy path starts here.
/// Empty ids, whitespace, control characters, and ids embedding `SIDE_EFFECT` are rejected.
pub fn record_intent(intent_id : String, fingerprint : String) -> JournalEntry {
  if !intent_id_is_valid(intent_id) {
    abort(
      "intent_id must be non-empty, contain no whitespace or control characters, and must not embed 'SIDE_EFFECT'",
    )
  }
  { intent_id, status: Recorded, fingerprint, }
}

///|
/// Mark intent as dispatched. Only valid from Recorded.
pub fn mark_dispatched(
  entry : JournalEntry,
) -> Result[JournalEntry, TransitionError] {
  match entry.status {
    Recorded => Ok({ ..entry, status: Dispatched, })
    other => Err(InvalidStatus(other))
  }
}

///|
/// Mark dispatch as done after a clear receipt. Only valid from Dispatched.
pub fn mark_done(entry : JournalEntry) -> Result[JournalEntry, TransitionError] {
  match entry.status {
    Dispatched => Ok({ ..entry, status: Done, })
    other => Err(InvalidStatus(other))
  }
}

///|
/// Mark dispatch as unknown (timeout / crash / missing receipt). Only from Dispatched.
pub fn mark_unknown(
  entry : JournalEntry,
) -> Result[JournalEntry, TransitionError] {
  match entry.status {
    Dispatched => Ok({ ..entry, status: Unknown, })
    other => Err(InvalidStatus(other))
  }
}
