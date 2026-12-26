///|
/// What was declared and this version of the framework neither checks nor tells yet: where, and what it
/// is. What it does not do either, and refuses to be opened with, is `Program::undone`.
///
/// Every field is taken apart by its name, so that one that is added later does not compile until it is
/// said here how it stands.
pub fn ModulePlan::unbuilt(self : ModulePlan) -> Array[(String, String)] {
  let { name, parts, wires, derived, audits, used: _, unfit: _, } = self
  let out : Array[(String, String)] = []
  for part in parts {
    match part {
      Entity(e, limits) => {
        e.unbuilt(out)
        limits.unbuilt(out)
      }
      Interaction(ask) => ask.unbuilt(out)
      Process(p) => out.push((p.name, "a process"))
      Timer(t) => out.push((t.name, "a timer"))
      Setting(s) => out.push((s.name, "a setting"))
      Query(q) => out.push((q.name, "a query"))
      Wait(w) => out.push((w.name, "a wait"))
      Unfinished(_) =>
        out.push((name, "where goes what could not be done (unfinished_..)"))
      Contact(c) =>
        out.push((c.entity, "somebody without an account (contact)"))
    }
  }
  if wires is [_, ..] {
    out.push((name, "rules wired to what happens to a row (on)"))
  }
  for d in derived {
    out.push(
      ("\{d.entity}.\{d.column}", "how a derived column is computed (compute)"),
    )
  }
  if audits is [_, ..] {
    out.push((name, "the record of every dispatch (each_dispatch)"))
  }
  out
}

///|
fn EntityPlan::unbuilt(
  self : EntityPlan,
  out : Array[(String, String)],
) -> Unit {
  for c in self.columns {
    match c.how {
      Sequence =>
        out.push(
          (
            "\{self.name}.\{c.name}",
            "a number counted within a group (sequence)",
          ),
        )
      Fixed
      | Link
      | Mutable
      | Kept(_)
      | State(_)
      | Caller(_)
      | Derived
      | Tail(_, _) => ()
    }
  }
}

///|
fn LimitsPlan::unbuilt(
  self : LimitsPlan,
  out : Array[(String, String)],
) -> Unit {
  // The numbers are told of at their columns.
  // The listing tells the rows that do not overlap.
  let {
    entity,
    keys,
    gates,
    checks,
    aparts: _,
    one_of,
    on_remove,
    sequences: _,
  } = self
  let say = (yes : Bool, what : String) => if yes { out.push((entity, what)) }
  for k in keys {
    let {
      columns: _,
      or_refuse: _,
      while_,
      replays,
      gives_back,
      pair,
      itself: _,
    } = k
    say(while_ is Some(_), "a key that holds in some states only (while_=)")
    say(replays, "a key by which a row is handed back (replays=)")
    say(gives_back is [_, ..], "columns that are handed back (gives_back=)")
    say(pair, "a key of two columns in any order (pair_key)")
  }
  say(
    gates is [_, ..],
    "what has to hold when a row comes into a state (gates=)",
  )
  say(checks is [_, ..], "what holds among its columns (checks=)")
  say(one_of is [_, ..], "references of which one is there (points_to_one)")
  say(
    !on_remove.is_empty(),
    "rows removed with the one they refer to (on_remove=)",
  )
}

///|
fn AskPlan::unbuilt(self : AskPlan, out : Array[(String, String)]) -> Unit {
  let {
    name,
    who,
    items: _,
    checks,
    needs,
    once,
    outcome,
    appends: _,
    reads,
    rewrites,
    refuses,
    digests,
    steps,
    decides,
  } = self
  let say = (yes : Bool, what : String) => if yes { out.push((name, what)) }
  // Those a record is given by, and those `is_live` asks about, are asked too.
  for w in [..who.needed(), ..self.needed()] {
    for t in w.terms() {
      t.cond.unbuilt(w.name, out)
    }
  }
  for p in self.placed() {
    if p.item.whose is Some(whose) {
      for way in whose.ways() {
        way.1.unbuilt("\{name}.\{p.at}", out)
      }
    }
    // Of what is reported it is told.
    let {
      name: _,
      ty,
      whose: _,
      repeats: _,
      missing: _,
      seen,
      only_noted,
      holder: _,
      owners,
    } = p.item
    let say = (yes : Bool, what : String) => {
      if yes {
        out.push(("\{name}.\{p.at}", what))
      }
    }
    say(seen, "the version the caller has looked at (seen=)")
    say(only_noted, "an item that is only noted (only_noted=)")
    say(
      owners is [_, ..] && !(once is Some(Reported(_, ..))),
      "whose personal data it is (held_by)",
    )
    let mut checked = false
    ty.walk(t => if t is Record({ checks: [_, ..], .. }) { checked = true })
    say(checked, "what holds among the items of a record (checks=)")
  }
  say(checks is [_, ..], "what holds among what is given (checks=)")
  say(needs is [_, ..], "what has to hold before anything is done (needs=)")
  say(once is Some(_), "that the same thing is done once (once=)")
  say(!(outcome is Done(ignoring=[])), "what the caller is told (outcome=)")
  say(reads is [_, ..], "rows its decision reads (protects)")
  say(rewrites is [_, ..], "a row written as a whole (rewrites)")
  say(refuses is [_, ..], "what its decision refuses with (refuses)")
  say(digests is [_, ..], "digests its decision makes (digests)")
  say(decides, "a decision (decide=)")
  say(steps is [_, ..], "rules (does=)")
}

///|
/// What a condition may ask that nothing answers yet. The parts of a condition with a name are among
/// them.
fn Ast::unbuilt(self : Ast, at : String, out : Array[(String, String)]) -> Unit {
  self.walk(x => {
    let what = match x {
      Setting(_, _) => "a setting"
      Received => "when it was received (received)"
      EvenLate(_) => "the moment it is done, however late (even_late=)"
      Newborn(_) => "whether a row was made in this dispatch (newborn)"
      Answer(_, _) => "a column of an answer (answer)"
      HowMany(_) => "how many rows there are"
      Apply(DateOf | WeekdayOf | MinuteOfDay | MomentOf | DaysAfter, _) =>
        "the day or the time of day in a time zone (date, weekday, minute_of_day, at, plus_days)"
      Cell(_, _)
      | IdOf(_)
      | Mine(_)
      | MineId
      | Claim(_, _)
      | IsLive(_, _)
      | Lit(_)
      | Now
      | Held(_)
      | Apply(_, _)
      | Arg(_, _)
      | IfGiven(_, _)
      | Beside(_) => return
    }
    if !out.contains((at, what)) {
      out.push((at, what))
    }
  })
}
