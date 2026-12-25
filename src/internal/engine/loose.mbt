// What a test has left open: asked at its end, and kept only where the application is open for one.

///|
/// What the decisions that have run to their end have done, by the name of the interaction.
priv struct Tally {
  /// The items each has taken.
  taken : Map[String, Map[String, Unit]]
  /// Those that have had something personal in hand and handed over a row.
  personal : Map[String, Unit]
  /// The keys each has made digests with.
  digested : Map[String, Map[String, Unit]]
  /// The kinds of rows that were asked for and not held.
  unlocked : Map[String, Unit]
}

///|
fn Tally::new() -> Tally {
  { taken: Map([]), personal: Map([]), digested: Map([]), unlocked: Map([]), }
}

///|
/// A decision has run to its end, under its locks.
fn Work::tally(
  self : Work,
  asking : Asking,
  cells : @plan.Cells,
  given : Array[@code.Given],
) -> Unit {
  let engine = self.run.engine
  guard engine.env.in_test && self.dry is None && !asking.to_compare else {
    return
  }
  let (tally, name) = (engine.tally, asking.ask.name)
  let taken = tally.taken.get_or_init(name, () => Map([]))
  asking.taken.each((item, _) => taken[item] = ())
  let digested = tally.digested.get_or_init(name, () => Map([]))
  asking.digested.each((key, _) => digested[key] = ())
  if given is [_, ..] &&
    (
      asking.personal ||
      asking.ask.items
      .iter()
      .any(item => {
        asking.taken.contains(item.name) &&
        item.ty.any_personal() &&
        !(cells.get(item.name).unwrap_or(Null) is Null)
      })
    ) {
    tally.personal[name] = ()
  }
}

///|
/// What was declared and never used, and the rows that were read or written and were not held. The first
/// is told of the interactions whose decision has run at least once: of the others nothing is known. Of
/// a record that a decision has taken it is not told which of its items it has looked at.
pub fn Engine::loose_ends(self : Engine) -> (Array[String], Array[String]) {
  let out = []
  for ask in self.env.program.asks {
    guard ask.decides && self.tally.taken.get(ask.name) is Some(taken) else {
      continue
    }
    let made = self.tally.digested.get(ask.name).unwrap_or(Map([]))
    for key in ask.digests {
      if self.tally.personal.contains(ask.name) && !made.contains(key) {
        out.push(
          "\{ask.name} asks to make digests with \{key}, and its decision has had something personal in hand and never made one: if it has a way of its own to hide what is personal, nobody can tell; use ctx.digest(..), or leave it out",
        )
      }
    }
    let used = used_by_rules(ask)
    let sent_as = match ask.once {
      Some(Reported(_, sent_as~)) => sent_as
      _ => []
    }
    for item in ask.items {
      let took = taken.contains(item.name)
      if !took && !item.only_noted && !used.contains(item.name) {
        out.push(
          "\{ask.name} asks for \{item.name}, and its decision has run and never taken it: use it, or say only_noted=true",
        )
      }
      if took && sent_as.contains(item.name) {
        out.push(
          "\{ask.name}: \{item.name} belongs to one letter only, sent_as=, and yet the decision takes it: the same thing sent again may say something else there, and nobody would be told",
        )
      }
      if took && item.only_noted {
        out.push(
          "\{ask.name}: \{item.name} is said to be only noted, and yet the decision takes it",
        )
      }
    }
  }
  (out, self.tally.unlocked.keys().collect())
}

///|
/// The items something else than the decision goes by: a rule, a condition, what tells whose a row is,
/// what makes two the same.
fn used_by_rules(ask : @plan.AskPlan) -> Map[String, Unit] {
  let used : Map[String, Unit] = Map([])
  let see = (x : @plan.Ast) => {
    x.walk(part => {
      match part {
        Cell(_, path) if path.from == ask.name =>
          used[match path.hops {
            [first, ..] => first.via
            [] => path.column
          }] = ()
        Arg(name, _) => used[name] = ()
        _ => ()
      }
    })
  }
  ask.steps.each(s => s.expressions(see))
  ask.checks.each(c => see(c.cond))
  for n in ask.needs {
    n.find.expressions(see)
    see(n.cond)
  }
  for r in ask.reads {
    if r is All(where_=Some(x), ..) {
      see(x)
    }
  }
  match ask.once {
    Some(PerCaller(names)) => names.each(n => used[n] = ())
    // What belongs to one letter only stays with what was received.
    Some(Reported(names, sent_as~)) => {
      names.each(n => used[n] = ())
      sent_as.each(n => used[n] = ())
    }
    None => ()
  }
  for item in ask.items {
    if item.whose is Some(whose) {
      whose.ways().each(w => see(w.1))
      for also in whose.also {
        if also is Fits(name, _) {
          used[name] = ()
        }
      }
    }
  }
  used
}
