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
  // Truncated residue must stay truncated: completing it would revive the
  // `SIDE_EFFECT 12` → `SIDE_EFFECT 1` false ConfirmedDone.
  if side_effect_log_is_truncated(log_text) {
    return log_text
  }
  let line = side_effect_line(intent_id)
  log_text + line + "\n"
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
      // C2: dispatched, crash before side effect → Unknown with no log line.
      let dispatched = mark_dispatched(recorded).unwrap()
      { entry: mark_unknown(dispatched).unwrap(), log_text, receipt: false, }
    }
    BeforeReceipt => {
      // C3: side effect done, receipt not written → Unknown with line present.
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
      let refused = side_effect_log_is_truncated(log_text)
      let log2 = append_side_effect(log_text, intent_id)
      // Receipt observed by runtime but status not persisted yet → Unknown.
      // Truncated residue: append refused, so there is no new receipt.
      {
        entry: mark_unknown(dispatched).unwrap(),
        log_text: log2,
        receipt: !refused,
      }
    }
    None => {
      let dispatched = mark_dispatched(recorded).unwrap()
      let refused = side_effect_log_is_truncated(log_text)
      let log2 = append_side_effect(log_text, intent_id)
      if refused {
        // Append refused: do not claim Done / receipt for a write that never landed.
        {
          entry: mark_unknown(dispatched).unwrap(),
          log_text: log2,
          receipt: false,
        }
      } else {
        {
          entry: mark_done(dispatched).unwrap(),
          log_text: log2,
          receipt: true,
        }
      }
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
/// Result of one recovery attempt. `probe` is set only when status was Unknown
/// and a real probe ran — Recorded redispatches without probing.
#derive(Eq, Debug)
pub(all) struct RecoverOnceResult {
  entry : JournalEntry
  decision : Decision
  probe : ProbeResult?
  log_text : String
}

///|
/// Recovery path:
/// - Recorded (C1, crash before dispatch) → redispatch without probe
/// - Unknown → probe then Skip / Retry / HumanQueue
/// Truncated residue is HumanQueue (no redispatch onto a fragment).
pub fn recover_once(
  entry : JournalEntry,
  log_text : String,
) -> RecoverOnceResult {
  match entry.status {
    Recorded => {
      // C1 skips probe, but must not redispatch onto a truncated residue.
      if side_effect_log_is_truncated(log_text) {
        return { entry, decision: HumanQueue, probe: None, log_text, }
      }
      let again = simulate_side_effect_sleep(
        entry.intent_id,
        entry.fingerprint,
        log_text,
        None,
      )
      {
        entry: again.entry,
        decision: Retry,
        probe: None,
        log_text: again.log_text,
      }
    }
    Unknown => {
      let outcome = reconcile_log(entry, log_text).unwrap()
      match outcome.decision {
        Skip | HumanQueue =>
          {
            entry: outcome.entry,
            decision: outcome.decision,
            probe: Some(outcome.probe),
            log_text,
          }
        Retry => {
          let again = simulate_side_effect_sleep(
            entry.intent_id,
            entry.fingerprint,
            log_text,
            None,
          )
          {
            entry: again.entry,
            decision: Retry,
            probe: Some(outcome.probe),
            log_text: again.log_text,
          }
        }
      }
    }
    Dispatched | Done => abort("recover_once expects Recorded or Unknown")
  }
}
