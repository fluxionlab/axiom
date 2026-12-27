///|
/// The rows that an interaction makes itself and that may come out in more than one state, where whoever asks is told
/// only that it is done. What other rules make of it afterwards is not of this: he may look at the row for that.
fn state_untold(modules : Array[@plan.ModulePlan]) -> Array[Array[String]] {
  let program = @check.declared_in(modules)
  let out = []
  for ask in program.asks {
    guard ask.outcome is Done else { continue }
    for e in program.entities {
      for c in e.columns {
        guard c.how is State(states) else { continue }
        let may : Array[String] = []
        let add = (s : String) => if !may.contains(s) { may.push(s) }
        // Which one it is stands in the code of the decision.
        if ask.appends.contains(e.name) {
          states.born.each(add)
        }
        for one in program.caused() {
          guard one.ask is Some(by) && by.name == ask.name else { continue }
          for arm in one.step.arms {
            guard arm.then is Apply(effects) else { continue }
            for effect in effects {
              guard effect is Born(entity~, cells) && entity == e.name else {
                continue
              }
              match cells.iter().find_first(x => x.column == c.name) {
                Some({ value: Lit(Choice(s)), .. }) => add(s)
                _ => states.born.each(add)
              }
            }
          }
        }
        if may.length() > 1 {
          out.push([
            "\{@words.told(ask.name)}: a \{@words.told(e.name)}, with \{@words.told(c.name)} = \{may.map(@words.told).join(" or ")}",
          ])
        }
      }
    }
  }
  out
}
