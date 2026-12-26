///|
/// Whoever asks is held, layer by layer, before it is asked under the locks whether he may: what is
/// found then has to stay so until the commit. Asked in service too, as for the rows that are
/// written: a lock missing from the plan would otherwise show only now and then, as something done
/// for somebody who was not let in any more.
fn Work::caller_is_held(self : Work, by : @plan.ByPlan) -> Unit raise @run.Stop {
  guard self.dry is None else { return }
  let held = self.run.held
  for layer in by.layers {
    let row : @plan.RowKey = { entity: layer.of, id: layer.id, }
    // One that is not there is not let in either.
    guard held.row(row) is Some(_) || held.missed(row) else {
      raise Broken(
        "whether \{by.name} may is asked of a \{layer.of} that is not held",
      )
    }
  }
}
