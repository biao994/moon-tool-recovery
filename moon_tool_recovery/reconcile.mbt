///|
/// Result of probing an Unknown journal entry.
#derive(Eq, Debug)
pub(all) struct ReconcileOutcome {
  entry : JournalEntry
  decision : Decision
  probe : ProbeResult
}

///|
/// Apply an already-obtained probe result. Only valid when status is Unknown —
/// happy path must never call this (and therefore never pay for probe).
pub fn reconcile(
  entry : JournalEntry,
  probe : ProbeResult,
) -> Result[ReconcileOutcome, TransitionError] {
  match entry.status {
    Unknown => {
      let decision = match probe {
        ConfirmedDone => Skip
        ConfirmedNotDone => Retry
        StillUnknown => HumanQueue
      }
      let next_status = match probe {
        ConfirmedDone => Done
        ConfirmedNotDone | StillUnknown => Unknown
      }
      Ok({ entry: { ..entry, status: next_status, }, decision, probe, })
    }
    other => Err(InvalidStatus(other))
  }
}

///|
/// Probe the side-effect log and reconcile. Invokes probe only for Unknown.
pub fn reconcile_log(
  entry : JournalEntry,
  log_text : String,
) -> Result[ReconcileOutcome, TransitionError] {
  match entry.status {
    Unknown => {
      let probe = probe_side_effect_log(log_text, entry.intent_id)
      reconcile(entry, probe)
    }
    other => Err(InvalidStatus(other))
  }
}
