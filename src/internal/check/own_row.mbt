// What a total counts by and what is checked of a row are worked out when that row is written, and what comes
// of it is kept. Whether a row comes in behind a door that is shut is asked when it is written, too. So they may
// go only by what cannot be another without the row being written again. What that is, is said here of every
// kind of expression, one by one; whatever is not among it is refused.

///|
/// A total and the rows it is of, a check of the rows of an entity, or the rows behind a door that is shut.
priv enum Kept {
  Total
  Check
  Door
}

///|
/// The row a part of an expression speaks of, as seen from the one that is written.
priv enum SeenAs {
  Itself
  /// The one these references lead to.
  Above(Array[@plan.Hop])
  /// What has caused the rule.
  Cause
  Another
}

///|
/// Something that may be another without the row being written.
priv enum Outside {
  /// What the application is given when it is opened.
  Opened(String)
  /// What it asks, and when that is another.
  Asks(String, String)
  /// The same of a column of a row above: which column.
  AsksAbove(String, String)
  /// What the cause says: which column or item of it.
  AsksCause(String)
}

///|
/// All a kept expression goes by that is not the row's own.
priv struct Own {
  world : World
  kept : Kept
  /// The entity of the row.
  of : String
  found : Array[Outside]
}

///|
fn SeenAs::along(self : SeenAs, hops : Array[@plan.Hop]) -> SeenAs {
  match self {
    Itself => if hops is [] { Itself } else { Above(hops) }
    Above(all) => Above([..all, ..hops])
    Cause => Cause
    Another => Another
  }
}

///|
fn Own::asks(self : Own, what : String, changes : String) -> Unit {
  self.found.push(Asks("asks \{what}", changes))
}

///|
/// Nothing but the birth of its row gives this column its value.
fn World::stays(self : World, entity : String, column : String) -> Bool {
  guard self.column(entity, column) is Some({ how, ty, .. }) else {
    // That it is not there is told of elsewhere.
    return true
  }
  // What is personal is erased one day.
  !ty.any_personal() &&
  (match how {
    Fixed | Link | Caller(_) | Sequence => true
    Tail(of, _) => self.stays(entity, of)
    Mutable | Kept(_) | State(_) | Derived => false
  })
}

///|
/// This column of the row.
fn Own::column(self : Own, row : SeenAs, column : String) -> Unit {
  let that = "when that one changes"
  match row {
    Itself =>
      // A check is asked again when what is computed of its row is another; a total and a door do not see it.
      if self.kept is (Total | Door) &&
        self.world.column(self.of, column) is Some({ how: Derived, .. }) {
        self.asks("\{self.of}.\{column}, which is computed itself", that)
      }
    Above([first, ..] as hops) => {
      let stays = self.kept is Check &&
        hops
        .mapi((i, hop) => {
          let next = hops.get(i + 1).map_or(column, h => h.via)
          self.world.stays(hop.to, next)
        })
        .all(x => x)
      if !stays {
        let of = "\{hops.last().map_or(first.to, h => h.to)}.\{column}"
        self.found.push(
          AsksAbove(
            "asks \{of} of the row \{self.of}.\{first.via} refers to",
            of,
          ),
        )
      }
    }
    Cause => self.found.push(AsksCause(column))
    Above([]) | Another =>
      self.asks("\{column} of a row that is not its own", that)
  }
}

///|
/// The id of the row: where a reference leads to it, that is a column of the row before.
fn Own::id(self : Own, row : SeenAs) -> Unit {
  match row {
    Itself | Above([_]) => ()
    Above([.. before, last]) => self.column(Above(before.to_owned()), last.via)
    Cause => self.column(Cause, "the id")
    Above([]) | Another => self.column(Another, "the id")
  }
}

///|
/// `host` and `line` are the rows it speaks of, `me` is the one of whoever is asked about.
fn Own::go(
  self : Own,
  x : @plan.Ast,
  host~ : SeenAs,
  line~ : SeenAs,
  me~ : SeenAs,
) -> Unit {
  let at = (row : @plan.Row) => {
    match row {
      // Nothing changes the row while it is asked, so after it is as now.
      Host | After => host
      Line => line
      Event | Was => Cause
      Beside(_) => Another
    }
  }
  let into = (x : @plan.Ast) => self.go(x, host~, line~, me~)
  match x {
    Lit(_) => ()
    Cell(row, path) => self.column(at(row).along(path.hops), path.column)
    IdOf(row) => self.id(at(row))
    Mine(path) =>
      if me is Another {
        self.asks("who is calling", "when somebody else does")
      } else {
        self.column(me.along(path.hops), path.column)
      }
    MineId =>
      if me is Another {
        self.asks("who is calling", "when somebody else does")
      } else {
        self.id(me)
      }
    Claim(_, _) =>
      self.asks("what the caller has with him", "when somebody else does")
    Held(h) =>
      self.go(h.body, host=at(h.on).along(h.at), line=Another, me=Another)
    IsLive(who, id) => self.live(who, id, host~, line~, me~)
    Now | EvenLate(_) => self.asks("what time it is", "as time goes by")
    Received =>
      self.asks(
        "when what is done was received", "when something else is received",
      )
    Newborn(_) =>
      self.asks(
        "whether the row was made in this dispatch", "once the dispatch is over",
      )
    Setting(name, _) => self.found.push(Opened("the setting \{name}"))
    Answer(name, _) =>
      self.asks("\{name} of an answer", "when there is another")
    Arg(name, _) =>
      self.asks("\{name}, which is given", "when another is given")
    IfGiven(name, part) => {
      self.asks("whether \{name} is given", "when it is not")
      into(part)
    }
    Beside(b) =>
      self.asks("the rows of \{b.entity}", "when one of them changes")
    HowMany(set) =>
      self.asks(
        "how many rows of \{set.entity} there are",
        "when one more comes",
      )
    Apply(op, parts) => {
      match op {
        // These say the same of the same whenever they are asked.
        Add
        | Sub
        | Times
        | Over(_)
        | Later
        | Since
        | Less
        | AtMost
        | Equal
        | In
        | Contains
        | And
        | Or
        | Not
        | IsNone
        | Known(_)
        | UnlessErased(_)
        | There
        | Opened
        | Inside
        | OrElse
        | OrErased
        | If
        | DateOf
        | WeekdayOf
        | MinuteOfDay
        | MomentOf
        | DaysAfter => ()
        Digest(key) => self.found.push(Opened("the digest key \{key}"))
        OrHidden => self.asks("what the caller sees", "when somebody else asks")
        OrKeep => self.asks("what a payload says", "when another is given")
      }
      parts.each(into)
    }
  }
}

///|
/// Whether somebody still counts goes by all that is asked of him. That is the row's own only where the row is
/// himself and there is nobody below him.
fn Own::live(
  self : Own,
  who : @plan.WhoPlan,
  id : @plan.Ast,
  host~ : SeenAs,
  line~ : SeenAs,
  me~ : SeenAs,
) -> Unit {
  let him = match id {
    IdOf(Host) => host
    IdOf(Line) => line
    MineId => me
    _ => Another
  }
  let his_own = him is Itself &&
    who.layer is None &&
    who.of is Some({ name, .. }) &&
    name == self.of
  if !his_own {
    self.go(id, host~, line~, me~)
    self.asks("whether \{who.name} still counts", "when he no longer does")
  }
  let inside = { ..self, found: [], }
  for term in who.counted_by() {
    inside.go(
      term.cond,
      host=Another,
      line=Another,
      me=if his_own { Itself } else { Another },
    )
  }
  for one in inside.found {
    // Of somebody else it is said already that he may no longer count; what is given at the opening
    // changes without any row.
    if his_own || one is Opened(_) {
      self.found.push(one)
    }
  }
}

///|
/// What each total, each check of a row and each door that is shut goes by that is not the row's own: where it is
/// written, which of them it is, the entity of the row, and all there is of it, each once.
fn World::kept_by_others(
  self : World,
) -> Array[(String, Kept, String, Array[Outside])] {
  let out = []
  let add = (at : String, kept : Kept, of : String, asked : Array[@plan.Ast]) => {
    let own = { world: self, kept, of, found: [], }
    for x in asked {
      match kept {
        Total | Door => own.go(x, host=Another, line=Itself, me=Another)
        Check => own.go(x, host=Itself, line=Another, me=Another)
      }
    }
    out.push((at, kept, of, own.found))
  }
  for d in self.program.derived {
    let asked = match d.formula {
      Count => [d.where_]
      Sum(value) => [d.where_, value]
      Latest(value~, by~) | Earliest(value~, by~) => [d.where_, value, by]
      // It is made of the way it walks and kept nowhere.
      Lookup(_) => continue
    }
    add("\{d.entity}.\{d.column}", Total, d.source, asked)
  }
  for l in self.program.limits {
    for c in l.checks {
      add(l.entity, Check, l.entity, [c.cond])
    }
  }
  self.program.steps(step => {
    if step.host is Each({ shut: Closed(_, _), .. } as each) {
      add(step.name, Door, step.entity, each.of_each_row())
    }
  })
  out
}

///|
/// The setting may be another the next time the application is opened. What was computed by it and is
/// kept stays as it was, and so do the rows a check was asked of; and others are behind a door that is shut,
/// though nobody has written them.
let by_setting : Rule = {
  id: "C72.kept_by_a_setting",
  code: "C72",
  run: w => {
    let out = []
    for one in w.kept_by_others() {
      let (at, kept, _, found) = one
      let names = found.filter_map(x => {
        if x is Opened(name) {
          Some(name)
        } else {
          None
        }
      })
      if names is [_, ..] {
        let (what, instead) = match kept {
          Total =>
            (
              "it is computed, and", "keep the value in a column of the row, or ask for it in the rule or the decision that uses the total",
            )
          Door =>
            (
              "which rows it goes through, and shuts the door behind,", "choose them by columns of the row itself, or say with door=still_open(..) that others may come in",
            )
          Check =>
            (
              "a check of its rows", "ask for it in the checks of the interaction, or in the rule that writes the row",
            )
        }
        out.push(
          (
            at,
            "\{what} goes by \{listed(names)}, which may be another the next time the application is opened, and what is stored already would stay as it is: \{instead}",
          ),
        )
      }
    }
    out
  },
}

///|
/// Every other thing that may be another while the row stays as it is.
let own_row : Rule = {
  id: "C8.not_of_the_row",
  code: "C8",
  run: w => {
    let out = []
    for one in w.kept_by_others() {
      let (at, kept, of, found) = one
      let said = []
      // The type of a total and of a check leaves no cause to speak of.
      let causes = []
      for x in found {
        if x is AsksCause(name) && !causes.contains(name) {
          causes.push(name)
        }
      }
      if causes is [_, ..] {
        out.push(
          (
            at,
            "chooses the \{of} it goes through by a condition that asks one thing of the \{of} and of what causes the rule at once (\{listed(causes)}), and shuts the door behind them. Whether one more comes in is asked when that \{of} is written, and what the rule was caused by is not known then: keep what it is compared with in a column of the \{of} itself, or say with door=still_open(..) that others may come in",
          ),
        )
      }
      for x in found {
        let (asks, changes, above) = match x {
          Asks(asks, changes) => (asks, changes, None)
          AsksAbove(asks, of) => (asks, "when that one changes", Some(of))
          Opened(_) | AsksCause(_) => continue
        }
        if said.contains(asks) {
          continue
        }
        said.push(asks)
        out.push(
          (
            at,
            match kept {
              Total =>
                "\{asks}, and is not computed anew \{changes}: it can only go by columns \{of} is given itself"
              Door =>
                "chooses the \{of} it goes through by a condition that \{asks}, and shuts the door behind them. Whether one more comes in is asked when that \{of} is written, and not \{changes}: choose them by columns \{of} is given itself, or say with door=still_open(..) that others may come in"
              Check => {
                let ever = match above {
                  Some(column) =>
                    "; if ever after, ask it as well in each rule that changes \{column}"
                  None => ""
                }
                "a check of its rows \{asks}. A check holds at any time, and no row is asked again \{changes}. If it only has to hold when the row is written, ask it in the rule that writes it: when(.., ..).otherwise(refuse(..))\{ever}"
              }
            },
          ),
        )
      }
    }
    out
  },
}
