// What a dispatch has to know of the rules beforehand, and what the check at the start tells it once and for all: which of
// them have to find what another of their layer has done, though nothing says which of the two is first.
//
// That two need no order is told by the check at the start, for every row there could be. A dispatch does not ask again.
// But in three of the five cases of `unsaid.mbt` it only holds where the later one finds what the earlier one has done,
// and whether they are about one row this time only the dispatch knows. So the table has the rules by **kinds**, and
// two turns belong together where they are of one kind and about one row:
//
// * `Twice`, the second case: one rule, in which nothing goes by what has caused it, done twice about one row, key or
//   set.
// * `Sure`, the fourth case: both make sure of the row with one key, and would give it the same.
// * `Arm`, the third case: both may do one and the same arm to one row, which moves it on or removes it.
//
// The first and the fifth case need nothing: there both do what they do whatever the other has done.
//
// **A rule may be of several kinds**, and two turns may be of more than one together. Then they belong together all the
// same, and no more than that: whoever comes later finds all that the earlier one has done, whichever kind it is for.
// That the rest of what they do goes well together is no question of this table, for else an order would be asked for.
//
// **Each arm is of a kind of its own.** Two rules belong together by one arm where both may do that arm to one row,
// whatever their other arms are.
//
// Each kind is a relation that goes both ways and holds on through a third, so that one number tells it: every
// condition is either asked of one rule by itself, or whether something is the same of both.

///|
/// It is worked out when the application is opened, and never changes.
pub struct Table {
  priv kinds : Map[String, Kinds]
  /// Of which two rules the check at the start asks which is first. In service there are none, for no such application is
  /// opened. None: it has not been asked.
  priv asked : Array[(String, String)]?
  /// Of whatever a dispatch begins with, layer by layer, who is said to come first.
  priv seats : Map[@plan.RootKey, Array[Seats]]
}

///|
/// Which kinds a rule is of.
priv struct Kinds {
  twice : Bool
  sure : Int32?
  arms : Array[(Array[@plan.EffectPlan], Int32)]
}

///|
/// `asked` and `seats`: see `Table`.
pub fn Table::of(
  program : @plan.Program,
  asked? : Array[(String, String)],
  seats~ : Map[@plan.RootKey, Array[Seats]] = Map([]),
) -> Table {
  let facts = Facts::new(program)
  let rules = rules_of(program)
  let sure : Array[Rule] = []
  let arms : Array[(Rule, Array[@plan.EffectPlan])] = []
  let kinds : Map[String, Kinds] = Map([])
  for rule in rules {
    let of_arms = []
    for branch in rule.step.branches() {
      guard branch.1 is Apply(effects) else { continue }
      if number_in(arms, (rule, effects), (x, y) => {
          facts.arm_alike(x.0, x.1, y.0, y.1)
        })
        is Some(n) {
        of_arms.push((effects, n))
      }
    }
    kinds[rule.step.name] = {
      twice: same_rule_twice(rule, rule),
      sure: number_in(sure, rule, (x, y) => !(facts.sure_alike(x, y) is No)),
      arms: of_arms,
    }
  }
  { kinds, asked: asked.map(all => all.copy()), seats, }
}

///|
/// Who is said to come first in this layer, the first being 0.
pub fn Table::seats(self : Table, root : @plan.RootKey, layer : Int32) -> Seats {
  match self.seats.get(root) {
    Some(all) if layer < all.length() => all[layer]
    _ => Seats::none()
  }
}

///|
/// The number of the first that is like it; a new one where there is none, and nothing where it is not even like itself.
fn[T] number_in(all : Array[T], one : T, alike : (T, T) -> Bool) -> Int32? {
  guard alike(one, one) else { return None }
  match all.search_by(other => alike(other, one)) {
    Some(i) => Some(i)
    None => {
      all.push(one)
      Some(all.length() - 1)
    }
  }
}

///|
/// Every rule there is, and whether a payload causes it.
fn rules_of(program : @plan.Program) -> Array[Rule] {
  let out : Array[Rule] = []
  program.steps(step => {
    let payload = program.asks
      .iter()
      .any(ask => ask.steps.iter().any(s => physical_equal(s, step)))
    out.push({ step, payload, })
  })
  out
}

///|
/// By which two turns belong together.
#derive(Eq, Hash)
priv enum Lot {
  Twice(String, Place)
  Sure(Int32, Place)
  Arm(Int32, @plan.RowKey)
}

///|
/// The turns of one layer that belong together, each lot by itself. A turn may be in several. `rules`: the names, and
/// `mays`: what each may do.
pub fn Table::lots(
  self : Table,
  ground : &Ground,
  rules : Array[String],
  mays : Array[May],
) -> Array[Array[Int32]] {
  let lots : Map[Lot, Array[Int32]] = Map([])
  for i, may in mays {
    guard self.kinds.get(rules[i]) is Some(kinds) else { continue }
    let put = (lot : Lot) => {
      let all = lots.get_or_init(lot, () => [])
      if all.last() != Some(i) {
        all.push(i)
      }
    }
    // Of a name that does not tell which one it is nobody knows whether it is the same as another.
    if may.about is Some(about) && are_one(ground, about, about) {
      if kinds.twice {
        put(Twice(rules[i], about))
      }
      if kinds.sure is Some(n) && may.makes_sure() {
        put(Sure(n, about))
      }
    }
    guard kinds.arms is [_, ..] else { continue }
    for _, all in may.does {
      for one in all {
        guard one.row is Some(row) && one_row(ground, row, row) else {
          continue
        }
        for kind in kinds.arms {
          if physical_equal(kind.0, one.arm) {
            put(Arm(kind.1, row))
          }
        }
      }
    }
  }
  lots.values().filter(all => all.length() > 1).collect()
}

///|
/// Whether the check at the start has asked which of the two is first, or has not been asked itself.
pub fn Table::asks_of(self : Table, a : String, b : String) -> Bool {
  match self.asked {
    Some(asked) => asked.contains((a, b)) || asked.contains((b, a))
    None => true
  }
}

///|
/// Whether it asks for any order at all.
pub fn Table::asks(self : Table) -> Bool {
  self.asked is Some([_, ..])
}
