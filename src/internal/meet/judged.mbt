// What the check comes to for a whole application, before it is opened.

///|
pub struct Judged {
  /// Of which two it has to be said which is first. Where there is one, the application is not opened.
  asked : Array[Meeting]
  /// Which two may be alike in all that the order goes by, so that ids tell it.
  ties : Array[Meeting]
  /// The ways on which a rule comes back to itself: what causes it, and the rules by their names, the first one also the
  /// last. Whether it ever goes round is told by what is stored.
  round : Array[(String, Array[String])]
  /// Of these more comes than can be looked through, so that nothing is known of them.
  too_many : Array[String]
  /// What some pens have said of an order and decides nothing, by the rule and the pen.
  idle : Array[Idle]
  /// What a dispatch goes by.
  table : @order.Table
}

///|
/// What a pen has said of when a rule has its turn, or in which order the rows of its set have theirs, and nothing goes by
/// it.
pub struct Idle {
  rule : String
  pen : String
  /// It is said of the rows of its set.
  rows : Bool
  /// They do meet others, in what this pen has no say in; else nothing that has to do with it has anything from this pen.
  no_say : Bool
}

///|
/// What has been said by the pens, and whether anything goes by it.
priv struct Heard {
  /// By the rule, the pen, and whether it is of the rows of its set: whether it decides anything, and whether there is
  /// anything there which it could.
  of : Map[(String, String, Bool), (Bool, Bool)]
}

///|
fn Heard::add(
  self : Heard,
  rule : String,
  pen : String,
  rows : Bool,
  decides : Bool,
  meets : Bool,
) -> Unit {
  let (before, met) = self.of
    .get((rule, pen, rows))
    .unwrap_or((false, false))
  self.of[(rule, pen, rows)] = (before || decides, met || meets)
}

///|
/// Hears what is said of the rules of one tree.
fn Heard::take(self : Heard, rules : Rules) -> Unit {
  let judge = rules.judge
  for l, layer in rules.layers() {
    for d in layer {
      let step = judge.tree.doings[d].step()
      for turn in step.turns {
        self.add(step.name, turn.pen, false, false, false)
      }
      if step.host is Each({ order_from: Some(pens), .. }) {
        let kinds = judge.shared_by_rows(d)
        for pen in pens {
          let decides = kinds
            .iter()
            .any(kind => judge.program.plain.has_a_say(pen, kind))
          self.add(step.name, pen, true, decides, !(kinds is []))
        }
      }
    }
    guard judge.said[l] is Some(said) else { continue }
    for two, between in said.between {
      for pen in between.pens {
        self.add(two.0, pen, false, between.count.contains(pen), true)
      }
    }
  }
}

///|
fn Heard::idle(self : Heard) -> Array[Idle] {
  let out = []
  for by, found in self.of {
    let (rule, pen, rows) = by
    let (decides, no_say) = found
    if !decides && pen != @plan.ANYBODY {
      out.push(Idle::{ rule, pen, rows, no_say, })
    }
  }
  out
}

///|
/// Goes through all rules, and each two of one layer. Nothing is opened for it and nothing dispatched.
pub fn judged(program : @plan.Program) -> Judged {
  let asked = []
  let ties = []
  let round = []
  let too_many = []
  // The same rules may come of several roots, and one rule may stand at several places of one tree: whoever reads it
  // needs to be told once.
  let told : Map[(String, Int32), Meeting] = Map([])
  let heard : Heard = { of: Map([]), }
  let seats : Map[@plan.RootKey, Array[@order.Seats]] = Map([])
  let tell = (one : Meeting) => {
    let key = (one.who(), one.why.kind())
    if told.get(key) is Some(before) {
      if !before.roots.contains(one.roots[0]) {
        before.roots.push(one.roots[0])
      }
      return
    }
    told[key] = one
    if one.is_only_listed() {
      ties.push(one)
    } else {
      asked.push(one)
    }
  }
  for rules in Rules::of(program) {
    let tree = rules.judge.tree
    if tree.too_many {
      too_many.push(rules.root())
      continue
    }
    seats[tree.root] = rules.judge.said.map(said => {
      said.map_or(@order.Seats::none(), said => said.seats)
    })
    heard.take(rules)
    for way in tree.endless {
      round.push((rules.root(), way))
    }
    for l, layer in rules.layers() {
      rules.against(l).each(tell)
      for x, i in layer {
        rules.alone(i).each(tell)
        for j in layer[x:] {
          if rules.pair(i, j) is Some(one) {
            tell(one)
          }
        }
      }
    }
  }
  let table = @order.Table::of(
    program,
    asked=asked.map(one => one.two()),
    seats~,
  )
  { asked, ties, round, too_many, idle: heard.idle(), table, }
}

///|
/// What a dispatch begins with, in words.
fn said(root : @plan.RootKey) -> String {
  match root {
    Asked(name) => "\{name} is asked"
    Completed(name) => "\{name} is completed"
    Failed(name) => "\{name} has failed"
    LateCompleted(name) => "\{name} is completed late"
    LateFailed(name) => "\{name} has failed, told late"
    TurnedCompleted(name) => "\{name} is completed after all"
    TurnedFailed(name) => "\{name} has failed after all"
    Unknown(name) => "nothing is known of \{name}"
    Nowhere(name) => "an answer to \{name} that no rule takes"
    Due(name) => "\{name} is due"
    Seed => "rows that a test puts there"
  }
}
