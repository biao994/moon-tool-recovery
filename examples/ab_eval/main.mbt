///|
/// Print the preliminary A/B table (in-process crash injection, 20 tasks).
fn main {
  let tasks = @recovery.default_eval_tasks()
  let a = @recovery.run_group_a(tasks)
  let b = @recovery.run_group_b(tasks)
  println("moon-tool-recovery A/B preliminary (n=\{tasks.length()})")
  println("A = blind redispatch on UNKNOWN; B = probe reconcile")
  println(@recovery.ab_table_markdown(a, b))
}
