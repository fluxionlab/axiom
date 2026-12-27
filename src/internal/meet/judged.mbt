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
  /// What a dispatch goes by.
  table : @order.Table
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
  { asked, ties, round, too_many, table, }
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
