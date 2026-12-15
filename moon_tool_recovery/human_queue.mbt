///|
/// In-memory human review queue for STILL_UNKNOWN cases.
#derive(Eq, Debug)
pub(all) struct HumanQueueState {
  items : Array[JournalEntry]
}

///|
pub fn empty_human_queue() -> HumanQueueState {
  { items: [], }
}

///|
/// Enqueue only when decision is HumanQueue.
pub fn enqueue_human(
  queue : HumanQueueState,
  outcome : ReconcileOutcome,
) -> HumanQueueState {
  match outcome.decision {
    HumanQueue => {
      let items = queue.items.copy()
      items.push(outcome.entry)
      { items, }
    }
    Skip | Retry => queue
  }
}

///|
pub fn human_queue_len(queue : HumanQueueState) -> Int32 {
  queue.items.length()
}
