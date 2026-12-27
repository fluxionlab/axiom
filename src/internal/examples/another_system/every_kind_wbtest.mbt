// That no kind of expression and no place is left out of what is tried is read off the declarations
// themselves: every kind and every place is said by its name, so that one that is added does not compile
// until it is said here whether it can be written about another system.

///|
/// What a kind is called, and why it cannot be written about another system, where it cannot.
fn kind_of(ast : @plan.Ast) -> (String, String?) {
  let nobody = Some("nobody calls")
  let query = Some("only a query or a payload has it")
  match ast {
    Cell(_, _) => ("a column", None)
    IdOf(_) => ("an id", None)
    Mine(_) => ("a column of the caller", nobody)
    MineId => ("the caller", nobody)
    Claim(_, _) => ("a claim", nobody)
    IsLive(_, _) => ("still counts", None)
    Lit(_) => ("a literal", None)
    Now => ("now", None)
    EvenLate(_) => ("now, however late", None)
    Received => ("received", None)
    Held(_) => ("a condition with a name", None)
    Arg(_, _) => ("an argument", query)
    IfGiven(_, _) => ("where it is given", query)
    Beside(_) => ("another table", query)
    Setting(_, _) => ("a setting", None)
    Answer(_, _) => ("answered", None)
    Newborn(_) => ("newborn", None)
    HowMany(_) => ("how many", Some("nothing makes one"))
    Apply(op, _) =>
      match op {
        Add => ("plus", None)
        Sub => ("minus", None)
        Times => ("times", None)
        Over(_) => ("over", None)
        Later => ("later", None)
        Since => ("since", None)
        Less => ("less", None)
        AtMost => ("at most", None)
        Equal => ("equal", None)
        In => ("in", None)
        Contains => ("contains", None)
        And => ("and", None)
        Or => ("or", None)
        Not => ("not", None)
        IsNone => ("is none", None)
        Known(_) => ("known", None)
        There => ("there", None)
        UnlessErased(_) => ("unless erased", None)
        Opened => ("opened", None)
        Inside => ("inside", None)
        OrElse => ("or else", None)
        OrErased => ("or erased", None)
        OrHidden => ("or hidden", query)
        OrKeep => ("or keep", query)
        If => ("if", None)
        Digest(_) => ("digest", None)
        DateOf => ("date", None)
        WeekdayOf => ("weekday", None)
        MinuteOfDay => ("minute of day", None)
        MomentOf => ("moment", None)
        DaysAfter => ("days after", None)
      }
  }
}

///|
/// One of each.
fn one_of_each() -> Array[@plan.Ast] {
  let x : @plan.Ast = Now
  let path : @plan.Path = { from: "", hops: [], column: "", ty: Int, }
  let ops : Array[@plan.Op] = [
    Add,
    Sub,
    Times,
    Over(Down),
    Later,
    Since,
    Less,
    AtMost,
    Equal,
    In,
    Contains,
    And,
    Or,
    Not,
    IsNone,
    Known(true),
    There,
    UnlessErased(true),
    Opened,
    Inside,
    OrElse,
    OrErased,
    OrHidden,
    OrKeep,
    If,
    Digest(""),
    DateOf,
    WeekdayOf,
    MinuteOfDay,
    MomentOf,
    DaysAfter,
  ]
  [
    Cell(Host, path),
    IdOf(Host),
    Mine(path),
    MineId,
    Claim("", Int),
    Lit(NoValue),
    Now,
    EvenLate(""),
    Received,
    Held({ name: "", of: "", on: Host, at: [], body: x, }),
    Arg("", Int),
    IfGiven("", x),
    Setting("", Int),
    Answer("", Int),
    Newborn(Host),
    ..ops.map(op => @plan.Ast::Apply(op, [])),
  ]
}

///|
/// The kinds that can be written about another system, but for these.
fn kinds_but(but : Array[String]) -> Array[String] {
  let out = one_of_each()
    .map(kind_of)
    .filter(k => k.1 is None && !but.contains(k.0))
    .map(k => k.0)
  // It takes a kind of caller, which nobody can make out of nothing here.
  out.push("still counts")
  out.filter(k => !but.contains(k))
}

///|
/// Where an expression stands in a rule.
priv struct Stands {
  place : String
  /// Whether the row the rule is about is there to be asked.
  found : Bool
  ast : @plan.Ast
}

///|
/// Every place of a rule, each by its name.
fn places_of(step : @plan.StepPlan) -> Array[Stands] {
  let out = []
  let cells = (place : String, found : Bool, all : Array[@plan.CellPlan]) => {
    all.each(c => out.push({ place, found, ast: c.value, }))
  }
  let then = (place : String, found : Bool, then : @plan.ThenPlan) => {
    match then {
      Apply(effects) =>
        for effect in effects {
          match effect {
            Set(c) => cells("\{place}set", found, [c])
            SetIfGiven(c) => cells("\{place}set if given", found, [c])
            Born(entity=_, all) => cells("\{place}born", found, all)
            Moves(column=_, from=_, to=_, or_refuse=_) | Remove | Rewrite(_) =>
              ()
          }
        }
      Refuse(_) | Skip(_) => ()
    }
  }
  let before = (place : String, ast : @plan.Ast) => {
    out.push({ place, found: false, ast, })
  }
  match step.host {
    At(find) =>
      match find {
        ById(id, missing~) => {
          before("by id", id)
          if missing is Some(m) {
            then("by id, missing: ", false, m)
          }
        }
        ByMaybe(id, none~, missing~) => {
          before("by maybe", id)
          then("by maybe, none: ", false, none)
          if missing is Some(m) {
            then("by maybe, missing: ", false, m)
          }
        }
        ByKey(key=_, all, missing~) => {
          cells("by key", false, all)
          then("by key, missing: ", false, missing)
        }
        OrBorn(key=_, all, rest~) => {
          cells("or born, its key", false, all)
          cells("or born, the rest", false, rest)
        }
        OwnRow => ()
      }
    Each(each) => {
      before("each, of", each.of)
      // A row that is gone through is there, but it is not the one that was found.
      before("each, where", each.where_)
      if each.shut is Closed(cond, _) {
        before("each, closed", cond)
      }
    }
  }
  for arm in step.arms {
    match arm.if_ {
      When(cond) => out.push({ place: "if", found: true, ast: cond, })
      Judged(_, a, b, called=_) => {
        out.push({ place: "judged", found: true, ast: a, })
        out.push({ place: "judged", found: true, ast: b, })
      }
      Always | Otherwise => ()
    }
    then("", true, arm.then)
  }
  for turn in step.turns {
    turn.line.by.each(by => before("in turn", by.0))
  }
  out
}

///|
fn process_of(p : @m.Part) -> @plan.ProcessPlan raise {
  let plan = @m.module_("m", [p]).plan(@kernel.Cap::mint())
  guard plan.parts is [Process(process)] else { fail("a process") }
  process
}

///|
/// What is done when each of these timers is due.
fn steps_when_due(
  timers : Array[(@m.Timer[Errand], Array[@m.Step[@m.Answer[Errand, @m.Due]]])],
) -> Array[@plan.StepPlan] raise {
  let out = []
  let module_ = @m.module_("m", timers.map(t => t.0.part()), wires=w => {
    timers.each(t => w.on(t.0.due(), t.1))
  })
  for part in module_.plan(@kernel.Cap::mint()).parts {
    guard part is Timer(timer) else { fail("a timer") }
    out.append(timer.steps)
  }
  out
}

///|
fn kinds_in(asts : Array[@plan.Ast]) -> Map[String, Unit] {
  let out = Map([])
  asts.each(ast => ast.walk(x => out[kind_of(x).0] = ()))
  out
}

///|
fn lacks(
  at : String,
  asts : Array[@plan.Ast],
  want : Array[String],
  out : Array[String],
) -> Unit {
  let had = kinds_in(asts)
  for kind in want {
    if !had.contains(kind) {
      out.push("\{at}: \{kind}")
    }
  }
}

///|
/// Personal data is only had of a row here: neither answer has any.
let of_a_row : Array[String] = [
  "a column", "a condition with a name", "unless erased", "opened", "inside", "or erased",
  "digest", "newborn",
]

///|
test "every kind of expression is tried in every place that takes one" {
  let missing = []
  let (sends, _) = sends_every_kind()
  let sends = process_of(sends.part()).sends
  let kept = sends.filter(s => s.name.has_suffix("_kept")).map(s => s.value)
  let anew = sends.filter(s => s.anew is Some(_)).map(s => s.value)
  // Nothing is answered yet. Whether the row is new can be asked where it is kept, and the place where it
  // cannot is refused.
  lacks("kept", kept, kinds_but(["answered", "newborn"]), missing)
  lacks("read anew", anew, kinds_but(["answered", "newborn"]), missing)
  let (run, _) = answered_every_kind()
  let p = process_of(run.part())
  guard p.turned is Rules(completed=turned_completed, failed=turned_failed) &&
    p.late is Rules(completed=late_completed, failed=late_failed) else {
    fail("each has rules")
  }
  let places = [
    "if", "set", "born", "by id", "by maybe", "by maybe, none: born", "by key", "by key, missing: born",
    "or born, its key", "or born, the rest", "each, of", "each, where", "in turn",
  ]
  // The others, and why they are not tried in these.
  let others = [
    // Only a payload tells whether something is given.
    "set if given",
    // It compares with a column of what caused the rule, and an answer has none to be compared.
     "judged",
    // An id that is had of a row or of an answer leads somewhere, so nothing comes to them.
     "by id, missing: born", "by maybe, missing: born",
    // It has a test of its own: what causes the rule is not there.
     "each, closed",
  ]
  // An answer is told to the row it was asked for alone, which nobody has to look for; what is due is told to any
  // row. Nobody has answered then.
  let own = ["if", "set", "born"]
  // A failure names nobody.
  let nobody = ["still counts"]
  let (timers, _, _) = due_every_kind()
  let due = steps_when_due(timers)
  for
    slot in [
      ("due", due, places, ["answered", "still counts"]),
      ("completed", p.completed, own, []),
      ("failed", p.failed, own, nobody),
      ("turned completed", turned_completed, own, []),
      ("turned failed", turned_failed, own, nobody),
      ("late completed", late_completed, own, []),
      ("late failed", late_failed, own, nobody),
    ] {
    let stands = slot.1.map(places_of).flatten()
    for s in stands {
      if !places.contains(s.place) && !others.contains(s.place) {
        missing.push("\{slot.0}: nobody has heard of \{s.place}")
      }
    }
    for s in stands {
      if !slot.2.contains(s.place) && !others.contains(s.place) {
        missing.push("\{slot.0}: nobody tries \{s.place} there")
      }
    }
    for place in slot.2 {
      let here = stands.filter(s => s.place == place)
      let but = if here.iter().any(s => s.found) {
        slot.3.filter(k => k != "still counts")
      } else if place == "each, where" {
        [
          ..of_a_row.filter(k => {
            k != "a column" && k != "a condition with a name"
          }),
          ..slot.3.filter(k => k != "still counts"),
        ]
      } else {
        [..of_a_row, ..slot.3]
      }
      lacks(
        "\{slot.0}, \{place}",
        here.map(s => s.ast),
        kinds_but(but),
        missing,
      )
    }
  }
  assert_eq(missing, [])
}
