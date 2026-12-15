///|
/// One A/B harness task: isolated intent + injected crash point (in-process).
#derive(Eq, Debug)
pub(all) struct EvalTask {
  id : String
  crash : CrashPoint
}

///|
/// Aggregate metrics for one group (A or B).
#derive(Eq, Debug)
pub(all) struct EvalMetrics {
  success : Int32
  duplicate_side_effects : Int32
  dispatch_count : Int32
  confirmed_done : Int32
  confirmed_not_done : Int32
  still_unknown : Int32
  human_queue : Int32
  task_count : Int32
}

///|
fn empty_metrics(task_count : Int32) -> EvalMetrics {
  {
    success: 0,
    duplicate_side_effects: 0,
    dispatch_count: 0,
    confirmed_done: 0,
    confirmed_not_done: 0,
    still_unknown: 0,
    human_queue: 0,
    task_count,
  }
}

///|
fn crash_label(crash : CrashPoint) -> String {
  match crash {
    AfterIntent => "C1"
    MidTool => "C2"
    BeforeReceipt => "C3"
    AfterReceipt => "C4"
    None => "OK"
  }
}

///|
fn first_dispatch_cost(crash : CrashPoint) -> Int32 {
  match crash {
    AfterIntent => 0
    MidTool | BeforeReceipt | AfterReceipt | None => 1
  }
}

///|
/// Build the locked 20-task set: C1–C4 × 5, isolated intent ids.
pub fn default_eval_tasks() -> Array[EvalTask] {
  let crashes = [AfterIntent, MidTool, BeforeReceipt, AfterReceipt]
  let tasks : Array[EvalTask] = []
  let mut i = 0
  while i < 4 {
    let crash = crashes[i]
    let mut j = 0
    while j < 5 {
      let n = j + 1
      tasks.push({ id: "\{crash_label(crash)}-\{n}", crash, })
      j = j + 1
    }
    i = i + 1
  }
  tasks
}

///|
fn record_probe(metrics : EvalMetrics, probe : ProbeResult) -> EvalMetrics {
  match probe {
    ConfirmedDone => { ..metrics, confirmed_done: metrics.confirmed_done + 1, }
    ConfirmedNotDone =>
      { ..metrics, confirmed_not_done: metrics.confirmed_not_done + 1, }
    StillUnknown => { ..metrics, still_unknown: metrics.still_unknown + 1, }
  }
}

///|
fn finalize_task(
  metrics : EvalMetrics,
  intent_id : String,
  log_text : String,
  final_entry : JournalEntry,
  dispatches : Int32,
  human~ : Bool,
) -> EvalMetrics {
  let lines = count_side_effect_lines(log_text, intent_id)
  let success_add = if final_entry.status == Done && lines == 1 { 1 } else { 0 }
  let dup_add = if lines > 1 { 1 } else { 0 }
  let human_add = if human { 1 } else { 0 }
  {
    ..metrics,
    success: metrics.success + success_add,
    duplicate_side_effects: metrics.duplicate_side_effects + dup_add,
    dispatch_count: metrics.dispatch_count + dispatches,
    human_queue: metrics.human_queue + human_add,
  }
}

///|
/// Group A (baseline): on Unknown/Recorded, blind redispatch — no probe.
pub fn run_group_a(tasks : Array[EvalTask]) -> EvalMetrics {
  let mut metrics = empty_metrics(tasks.length())
  for task in tasks {
    let crashed = simulate_side_effect_sleep(
      task.id,
      "fp:\{task.id}",
      "",
      task.crash,
    )
    let mut dispatches = first_dispatch_cost(task.crash)
    let after = match crashed.entry.status {
      Unknown | Recorded => {
        dispatches = dispatches + 1
        blind_retry_once(crashed.entry, crashed.log_text)
      }
      Dispatched | Done => crashed
    }
    let probe = probe_side_effect_log(after.log_text, task.id)
    metrics = record_probe(metrics, probe)
    metrics = finalize_task(
      metrics,
      task.id,
      after.log_text,
      after.entry,
      dispatches,
      human=false,
    )
  }
  metrics
}

///|
/// Group B: on Unknown, probe then Skip / Retry / HumanQueue.
pub fn run_group_b(tasks : Array[EvalTask]) -> EvalMetrics {
  let mut metrics = empty_metrics(tasks.length())
  for task in tasks {
    let crashed = simulate_side_effect_sleep(
      task.id,
      "fp:\{task.id}",
      "",
      task.crash,
    )
    let mut dispatches = first_dispatch_cost(task.crash)
    match crashed.entry.status {
      Done => {
        let probe = probe_side_effect_log(crashed.log_text, task.id)
        metrics = record_probe(metrics, probe)
        metrics = finalize_task(
          metrics,
          task.id,
          crashed.log_text,
          crashed.entry,
          dispatches,
          human=false,
        )
      }
      Recorded | Unknown => {
        let outcome = recover_once(crashed.entry, crashed.log_text)
        match outcome.decision {
          Retry => dispatches = dispatches + 1
          Skip | HumanQueue => ()
        }
        // Only count a probe when one actually ran (Unknown path).
        match outcome.probe {
          Some(probe) => metrics = record_probe(metrics, probe)
          None => ()
        }
        metrics = finalize_task(
          metrics,
          task.id,
          outcome.log_text,
          outcome.entry,
          dispatches,
          human=outcome.decision == HumanQueue,
        )
      }
      Dispatched => abort("eval unexpected Dispatched without receipt")
    }
  }
  metrics
}

///|
/// Markdown summary for README / demo output.
pub fn metrics_markdown(label : String, m : EvalMetrics) -> String {
  let still_pct = if m.task_count == 0 {
    0
  } else {
    m.still_unknown * 100 / m.task_count
  }
  "| \{label} | \{m.success} | \{m.duplicate_side_effects} | \{m.dispatch_count} | \{m.confirmed_done}/\{m.confirmed_not_done}/\{m.still_unknown} (\{still_pct}%) | \{m.human_queue} |"
}

///|
pub fn ab_table_markdown(a : EvalMetrics, b : EvalMetrics) -> String {
  let header = "| group | success | duplicate_side_effects | dispatch_count | probe CD/CN/SU | human_queue |\n|---|---:|---:|---:|---|---:|"
  "\{header}\n\{metrics_markdown("A blind", a)}\n\{metrics_markdown("B probe", b)}\n"
}
