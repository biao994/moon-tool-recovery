///|
/// Intent lifecycle for one tool dispatch.
#derive(Eq, Debug)
pub(all) enum IntentStatus {
  Recorded
  Dispatched
  Done
  Unknown
}

///|
/// Probe outcome when status is Unknown. Only then may reconcile decide.
#derive(Eq, Debug)
pub(all) enum ProbeResult {
  ConfirmedDone
  ConfirmedNotDone
  StillUnknown
}

///|
/// What the caller should do after reconcile.
#derive(Eq, Debug)
pub(all) enum Decision {
  Skip
  Retry
  HumanQueue
}

///|
/// Minimal journal row: identity, status, expected side-effect fingerprint.
#derive(Eq, Debug)
pub(all) struct JournalEntry {
  intent_id : String
  status : IntentStatus
  fingerprint : String
}

///|
#derive(Eq, Debug)
pub(all) enum TransitionError {
  InvalidStatus(IntentStatus)
}
