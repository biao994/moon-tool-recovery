///|
/// Crash / interruption points used by examples and A/B harness.
#derive(Eq, Debug)
pub(all) enum CrashPoint {
  None
  AfterIntent
  MidTool
  BeforeReceipt
  AfterReceipt
}

///|
/// Append one non-idempotent side-effect line (the sleep tool's effect).
/// Running twice yields two lines — that is intentional.
pub fn append_side_effect(log_text : String, intent_id : String) -> String {
  let line = side_effect_line(intent_id)
  if log_text.is_empty() || log_text.has_suffix("\n") {
    log_text + line + "\n"
  } else {
    log_text + "\n" + line + "\n"
  }
}

///|
/// Simulate one dispatch of `side_effect_sleep` with an optional crash point.
/// Returns updated journal, log, and whether a clear receipt was observed.
#derive(Eq, Debug)
pub(all) struct DispatchSimResult {
  entry : JournalEntry
  log_text : String
  receipt : Bool
}

///|
pub fn simulate_side_effect_sleep(
  intent_id : String,
  fingerprint : String,
  log_text : String,
  crash : CrashPoint,
) -> DispatchSimResult {
  let recorded = record_intent(intent_id, fingerprint)
  match crash {
    AfterIntent => { entry: recorded, log_text, receipt: false, }
    MidTool => {
      // append-then-sleep: crash during sleep ⇒ line already written.
      let dispatched = mark_dispatched(recorded).unwrap()
      let log2 = append_side_effect(log_text, intent_id)
      {
        entry: mark_unknown(dispatched).unwrap(),
        log_text: log2,
        receipt: false,
      }
    }
    BeforeReceipt => {
      let dispatched = mark_dispatched(recorded).unwrap()
      let log2 = append_side_effect(log_text, intent_id)
      {
        entry: mark_unknown(dispatched).unwrap(),
        log_text: log2,
        receipt: false,
      }
    }
    AfterReceipt => {
      let dispatched = mark_dispatched(recorded).unwrap()
      let log2 = append_side_effect(log_text, intent_id)
      // Receipt observed by runtime but status not persisted yet → Unknown.
      {
        entry: mark_unknown(dispatched).unwrap(),
        log_text: log2,
        receipt: true,
      }
    }
    None => {
      let dispatched = mark_dispatched(recorded).unwrap()
      let log2 = append_side_effect(log_text, intent_id)
      { entry: mark_done(dispatched).unwrap(), log_text: log2, receipt: true, }
    }
  }
}

///|
/// Baseline blind retry: on Unknown/Recorded, always re-dispatch (no probe).
pub fn blind_retry_once(
  entry : JournalEntry,
  log_text : String,
) -> DispatchSimResult {
  match entry.status {
    Unknown | Recorded =>
      simulate_side_effect_sleep(
        entry.intent_id,
        entry.fingerprint,
        log_text,
        None,
      )
    Dispatched | Done => { entry, log_text, receipt: entry.status == Done, }
  }
}

///|
/// Recovery path:
/// - Recorded (C1, crash before dispatch) → redispatch without probe
/// - Unknown → probe then Skip / Retry / HumanQueue
pub fn recover_once(
  entry : JournalEntry,
  log_text : String,
) -> (ReconcileOutcome, String) {
  match entry.status {
    Recorded => {
      let again = simulate_side_effect_sleep(
        entry.intent_id,
        entry.fingerprint,
        log_text,
        None,
      )
      (
        { entry: again.entry, decision: Retry, probe: ConfirmedNotDone, },
        again.log_text,
      )
    }
    Unknown => {
      let outcome = reconcile_log(entry, log_text).unwrap()
      match outcome.decision {
        Skip | HumanQueue => (outcome, log_text)
        Retry => {
          let again = simulate_side_effect_sleep(
            entry.intent_id,
            entry.fingerprint,
            log_text,
            None,
          )
          (
            { entry: again.entry, decision: Retry, probe: ConfirmedNotDone, },
            again.log_text,
          )
        }
      }
    }
    Dispatched | Done => abort("recover_once expects Recorded or Unknown")
  }
}
