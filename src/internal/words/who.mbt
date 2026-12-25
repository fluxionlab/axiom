///|
/// How a kind of caller is declared: the conditions under which he counts, each with its answer.
pub fn Teller::declared(self : Teller, who : @plan.WhoPlan) -> String {
  let of = who.of.map_or("", e => " of \{e.name}")
  let below = who.layer.map_or("", l => {
    ", \{l.through.text()} is \{self.used(l.as_)}"
  })
  let live = if who.live is [] {
    ""
  } else {
    " live: \{who.live.map(t => self.asked(t)).join("; ")}"
  }
  "\{told(who.name)}\{of}\{below}\{live}\{who.live.map(t => self.unclaimed(t)).join("")}"
}

///|
/// The narrower groups named in this use, each with its condition.
pub fn Teller::narrowed(self : Teller, who : @plan.WhoPlan) -> Array[String] {
  who.only.map(o => {
    "  \{told(o.name)}: \{self.asked(o.term)}\{self.unclaimed(o.term)}"
  })
}

///|
/// Who may, where he is used: his name, and what that place adds.
pub fn Teller::used(self : Teller, who : @plan.WhoPlan) -> String {
  let names = who.only.map(o => told(o.name))
  match who.waiver {
    None => {
      if names is [_, ..] {
        self.note(Only)
      }
      "\{told(who.name)}\{names.map(n => ", only \{n}").join("")}"
    }
    Some(w) => {
      self.note(Waived)
      let back = who.codes().filter(c => !w.codes.contains(c))
      let refused = if back is [] {
        ""
      } else {
        self.remark("still refused: \{back.map(told).join(", ")}")
      }
      let only = if names is [] {
        ""
      } else {
        self.remark("still only \{names.join(", ")}")
      }
      let waived = self.remark(
        "ALSO ONE WHO NO LONGER COUNTS: \{w.codes.map(told).join(", ")}, because \{@text.quoted(w.why)}",
      )
      "\{told(who.name)}\{waived}\{refused}\{only}"
    }
  }
}

///|
/// In which states he counts and what else can be told of it, one line each.
pub fn Teller::stops(
  self : Teller,
  who : @plan.WhoPlan,
  of : @plan.EntityPlan,
) -> Array[String] {
  let out = []
  if who.never_stops is Some(why) {
    self.note(AlwaysCounts)
    out.push("  always counts, because \{@text.quoted(why)}")
  } else if who.live is [] && who.layer is None && of.changing() is [] {
    self.note(AlwaysCounts)
    out.push("  always counts: nothing on his own row ever changes")
  }
  for c in of.columns {
    guard c.how is State(states) else { continue }
    if !who.asks_own(c.name) {
      if who.never_stops is None {
        // At the beginning of its own line, with the brackets of a remark.
        self.note(Remark)
        out.push(
          "  [\{c.name} is NOT ASKED: he counts in every one of \{states.all.map(told).join(", ")}]",
        )
      }
      continue
    }
    let out_of = states.all.filter(s => who.counts([(c.name, s)]) == Some(false))
    let still = states.all.filter(s => !out_of.contains(s))
    self.note(Stops)
    out.push(
      "  by \{c.name}: counts while \{some_of(still)}; NO LONGER COUNTS while \{some_of(out_of)}",
    )
  }
  out
}

///|
fn some_of(states : Array[String]) -> String {
  if states is [] {
    "none"
  } else {
    states.map(told).join(", ")
  }
}

///|
fn Teller::asked(self : Teller, t : @plan.TermPlan) -> String {
  "\{self.expr(t.cond)} else \{told(t.or_refuse.code)}"
}

///|
/// Where the credentials do not have a claim and the condition then holds, it checked nothing.
fn Teller::unclaimed(self : Teller, t : @plan.TermPlan) -> String {
  let claims : Array[String] = []
  t.cond.walk(x => {
    if x is Claim(name, _) && !claims.contains(name) {
      claims.push(name)
    }
  })
  let parts = flat(t.cond, And)
  claims
  .filter(name => {
    parts
    .iter()
    .any(part => {
      let mut asks = false
      part.walk(x => if x is Claim(n, _) && n == name { asks = true })
      asks &&
      part.settled(x => {
        if x is Claim(n, _) && n == name {
          Some(NoValue)
        } else {
          None
        }
      })
      is Some(Bool(true))
    })
  })
  .map(name => self.remark("passes even without claim \{told(name)}"))
  .join("")
}
