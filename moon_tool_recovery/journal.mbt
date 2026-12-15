///|
/// Record an intent before dispatch. Happy path starts here.
pub fn record_intent(intent_id : String, fingerprint : String) -> JournalEntry {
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
