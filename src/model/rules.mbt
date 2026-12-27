///|
/// Something an arm of a rule does. `H` is the row the rule is about and `V` the one that caused it.
pub struct Effect[H, V] {
  /// Several where a whole group is written.
  priv plans : Array[@plan.EffectPlan]
  priv bag : Bag
}

///|
/// That what has become of a column since its new value was read is to be lost.
pub struct Over {
  priv why : String?
}

///|
/// Said where a column is set to a value that was read from it earlier in the same dispatch and carried
/// here by another row: whatever others have made of it in between is written over, and is meant to be.
/// To say why is better.
pub fn over_what_came_between(why? : String) -> Over {
  { why, }
}

///|
/// Changes a column. Everything on the right is computed before anything is changed.
pub fn[H, V, T, K : Settable] Host::set(
  _self : Host[H, V],
  f : Field[H, T, K],
  to : Expr[H, V, T],
  over? : Over,
) -> Effect[H, V] {
  let overs = match over {
    Some({ why, }) => [@plan.OverPlan::{ column: f.name, why, }]
    None => []
  }
  {
    plans: [Set({ column: f.name, value: to.ast, even_if: [], })],
    bag: { ..Bag::empty(), overs, },
  }
}

///|
/// Changes it where the payload says so.
pub fn[H, V, T, K : Settable] Host::set_if_given(
  _self : Host[H, V],
  f : Field[H, T, K],
  to : Expr[H, V, Edit[T]],
) -> Effect[H, V] {
  {
    plans: [SetIfGiven({ column: f.name, value: to.ast, even_if: [], })],
    bag: Bag::empty(),
  }
}

///|
/// Moves it to another state. Where it is in none of `from`, the answer is `or_refuse`; that may be left
/// out where a condition above has asked for one of them already.
pub fn[H, V, S : State] Host::moves(
  _self : Host[H, V],
  f : Field[H, S, Staged],
  from~ : Array[S],
  to~ : S,
  or_refuse? : Refusal,
) -> Effect[H, V] {
  {
    plans: [
      Moves(
        column=f.name,
        from=from.map(s => Choice::text(s)),
        to=Choice::text(to),
        or_refuse=or_refuse.map(r => r.plan),
      ),
    ],
    bag: Bag::empty(),
  }
}

///|
/// Removes it. Where a row still refers to it, the answer is `still_referenced`.
pub fn[H, V] Host::remove(_self : Host[H, V]) -> Effect[H, V] {
  { plans: [Remove], bag: Bag::empty(), }
}

///|
/// Writes the version the decision handed over. Which one it was made from is for the kernel to see to.
pub fn[H, V] Host::rewrite(
  _self : Host[H, V],
  version : Rewrites[V, H],
) -> Effect[H, V] {
  { plans: [Rewrite(version.columns)], bag: Bag::empty(), }
}

///|
/// Makes a row. `cells` sees the host as it is after the change.
pub fn[H, V, E] born(
  entity : Entity[E],
  cells : (After[H, V]) -> Array[Cell[H, V, E]],
) -> Effect[H, V] {
  let (plans, bag) = plans_of(entity.plan.name, cells({ unit: (), }))
  {
    plans: [Born(entity=entity.plan.name, plans)],
    bag: { ..bag, used: [entity.plan], },
  }
}

///|
/// What becomes of it in one arm: something is done, all is refused, or nothing has to be done and why.
pub struct Then[H, V] {
  priv plan : @plan.ThenPlan
  priv bag : Bag
}

///|
pub fn[H, V] apply(
  first : Effect[H, V],
  more~ : Array[Effect[H, V]] = [],
) -> Then[H, V] {
  let all = [first, ..more]
  {
    plan: Apply(all.map(e => e.plans).flatten()),
    bag: Bag::all(all.map(e => e.bag)),
  }
}

///|
pub fn[H, V] refuse(with_ : Refusal) -> Then[H, V] {
  { plan: Refuse(with_.plan), bag: Bag::empty(), }
}

///|
/// Nothing has to be done.
pub fn[H, V] skip(why? : String) -> Then[H, V] {
  { plan: Skip(why), bag: Bag::empty(), }
}

///|
/// Arms that still want their `otherwise`.
pub struct Open[H, V] {
  priv arms : Array[@plan.ArmPlan]
  /// What the application judges itself, by the place of the arm.
  priv judges : Map[Int32, @code.Code]
  priv bag : Bag
}

///|
/// Arms for every case. The first that holds is the one that is done.
pub struct Cases[H, V] {
  priv arms : Array[@plan.ArmPlan]
  priv judges : Map[Int32, @code.Code]
  priv bag : Bag
}

///|
pub fn[H, V] always(then : Then[H, V]) -> Cases[H, V] {
  { arms: [{ if_: Always, then: then.plan, }], judges: Map([]), bag: then.bag, }
}

///|
pub fn[H, V] when(cond : Expr[H, V, Bool], then : Then[H, V]) -> Open[H, V] {
  Open::none().when(cond, then)
}

///|
fn[H, V] Open::none() -> Open[H, V] {
  { arms: [], judges: Map([]), bag: Bag::empty(), }
}

///|
pub fn[H, V] Open::when(
  self : Open[H, V],
  cond : Expr[H, V, Bool],
  then : Then[H, V],
) -> Open[H, V] {
  {
    ..self,
    arms: [..self.arms, { if_: When(cond.ast), then: then.plan, }],
    bag: Bag::all([self.bag, then.bag]),
  }
}

///|
/// A judgement the application makes itself, of these two values and nothing else. The listing tells
/// its name, for what it does cannot be told.
pub fn[H, V, A, B, K : InRule, L : InEvent] when_judged(
  name : String,
  a : Field[H, A, K],
  b : Field[V, B, L],
  judge : (A, B) -> Bool,
  then : Then[H, V],
) -> Open[H, V] {
  Open::none().when_judged(name, a, b, judge, then)
}

///|
pub fn[H, V, A, B, K : InRule, L : InEvent] Open::when_judged(
  self : Open[H, V],
  name : String,
  a : Field[H, A, K],
  b : Field[V, B, L],
  judge : (A, B) -> Bool,
  then : Then[H, V],
) -> Open[H, V] {
  let place = self.arms.length()
  let judges = self.judges.copy()
  judges[place] = Judge((x, y) => judge((a.ty.dec)(x), (b.ty.dec)(y)))
  // The name of the rule is not known before the whole is put together: see `Step::named`.
  let if_ : @plan.GuardPlan = Judged(
    Judge("", place),
    Cell(Host, a.path()),
    Cell(Event, b.path()),
    called=name,
  )
  {
    arms: [..self.arms, { if_, then: then.plan, }],
    judges,
    bag: Bag::all([self.bag, then.bag]),
  }
}

///|
pub fn[H, V] Open::otherwise(
  self : Open[H, V],
  then : Then[H, V],
) -> Cases[H, V] {
  {
    arms: [..self.arms, { if_: Otherwise, then: then.plan, }],
    judges: self.judges,
    bag: Bag::all([self.bag, then.bag]),
  }
}

///|
/// How the row a rule is about is found, and what becomes of it where there is none.
pub struct Target[H, V] {
  priv find : (@plan.LimitsPlan) -> (@plan.FindPlan, Bag)
}

///|
/// `missing`: what is done where there is no such row. It may be left out where the row is there for
/// certain: the one that caused this, who calls, one a reference leads to, or one whose id in the payload
/// was looked for already.
pub fn[H, V] by_id(
  id : Expr[H, V, Id[H]],
  missing? : Then[H, V],
) -> Target[H, V] {
  {
    find: _ => {
      (
        ById(id.ast, missing=missing.map(m => m.plan)),
        missing.map_or(Bag::empty(), m => m.bag),
      )
    },
  }
}

///|
/// There may be no id. That is one thing, and that the row is gone is another.
pub fn[H, V] by_maybe(
  id : Expr[H, V, Id[H]?],
  none~ : Then[H, V],
  missing? : Then[H, V],
) -> Target[H, V] {
  {
    find: _ => {
      (
        ByMaybe(id.ast, none=none.plan, missing=missing.map(m => m.plan)),
        Bag::all([none.bag, missing.map_or(Bag::empty(), m => m.bag)]),
      )
    },
  }
}

///|
/// By all the columns of a key that holds in every state.
pub fn[H, V] by_key(
  key : Array[Match[H, V, H]],
  missing~ : Then[H, V],
) -> Target[H, V] {
  keyed(key, None, missing)
}

///|
/// By a key that holds in these states only: the row that is in one of them now.
pub fn[H, V] by_key_while(
  key : Array[Match[H, V, H]],
  states : InStates[H],
  missing~ : Then[H, V],
) -> Target[H, V] {
  keyed(key, Some(states.plan()), missing)
}

///|
fn[H, V] keyed(
  key : Array[Match[H, V, H]],
  while_ : (String, Array[String])?,
  missing : Then[H, V],
) -> Target[H, V] {
  {
    find: limits => {
      let (place, bag) = limits.found(key, while_)
      (
        ByKey(key=place, key.map(m => m.plan), missing=missing.plan),
        Bag::all([bag, missing.bag]),
      )
    },
  }
}

///|
/// The row with this key, or a new one with the key and `rest`. The arms are gone through either way;
/// `newborn` tells which it was.
pub fn[H, V] or_born(
  key : Array[Match[H, V, H]],
  rest : Array[Cell[H, V, H]],
) -> Target[H, V] {
  {
    find: limits => {
      let (place, bag) = limits.found(key, None)
      let (rest, more) = plans_of(limits.entity, rest)
      (OrBorn(key=place, key.map(m => m.plan), rest~), Bag::all([bag, more]))
    },
  }
}

///|
/// The place of the key with the columns that are matched.
fn[H, V, E] @plan.LimitsPlan::found(
  self : @plan.LimitsPlan,
  key : Array[Match[H, V, E]],
  while_ : (String, Array[String])?,
) -> (Int32, Bag) {
  let columns = key.map(m => m.plan.column)
  let place = self.key_of(columns, while_)
  let unfit = []
  if place < 0 {
    let during = match while_ {
      Some((column, states)) => " while \{column} is \{states.join(" or ")}"
      None => ""
    }
    unfit.push(
      (
        @plan.MistakeKind::FoundByNoKey,
        "a \{self.entity} is looked for by (\{columns.join(", ")})\{during}, which is not one of its keys",
      ),
    )
  }
  (place, { ..Bag::empty(), unfit, })
}

///|
/// What an answer of another system, or a moment that has come, brings with it: `E` is the row it is
/// about and `P` what it tells.
#warnings("-unused_field")
pub struct Answer[E, P] {
  priv unit : Unit
}

///|
/// The row that caused this: the one the answer or the timer is about, or the one that was made or has
/// come into a state.
pub fn[H, V] own_row() -> Target[H, V] {
  { find: _ => (OwnRow, Bag::empty()), }
}

///|
/// A column of the answer.
pub fn[H, E, P, T, K : Stored] Event::answer(
  _self : Event[H, Answer[E, P]],
  f : Field[P, T, K],
) -> Expr[H, Answer[E, P], T] {
  { ast: Answer(f.name, f.ty.plan), }
}

///|
/// The id of the row the answer is about.
pub fn[H, E, P] Event::row(
  _self : Event[H, Answer[E, P]],
) -> Expr[H, Answer[E, P], Id[E]] {
  { ast: IdOf(Event), }
}

///|
/// One rule. It does something only where it is put into the `does` of an interaction, of a process or
/// of a timer, or wired to a cause in a module.
///
/// All rules one layer of a dispatch causes read the rows as they were when it was done, columns that are
/// computed no less than those that are given: none sees what another beside it does. What they cause in
/// turn reads the latest, with every total brought up to date.
pub struct Step[V] {
  priv plan : @plan.StepPlan
  priv judges : Map[Int32, @code.Code]
  priv bag : Bag
}

///|
/// One thing by which it is told which goes first.
#warnings("-unused_field")
pub struct InTurn[H, V] {
  priv ast : @plan.Ast
  priv up : Bool
}

///|
pub fn[H, V, T : Ordered] Expr::first_least(
  self : Expr[H, V, T],
) -> InTurn[H, V] {
  { ast: self.ast, up: true, }
}

///|
pub fn[H, V, T : Ordered] Expr::first_greatest(
  self : Expr[H, V, T],
) -> InTurn[H, V] {
  { ast: self.ast, up: false, }
}

///|
/// Which goes first where several meet in one row in the same layer: by `place`, and among those of
/// the same place by what has caused each.
pub fn[H, V] Step::in_turn(
  self : Step[V],
  place~ : Int32 = 0,
  by~ : (Event[H, V]) -> Array[InTurn[H, V]] = _ => [],
) -> Step[V] {
  let by = by({ unit: (), }).map(t => (t.ast, t.up))
  { ..self, plan: { ..self.plan, line: Some({ place, by, }), }, }
}

///|
/// About one row: it is found and locked, and the first arm that holds is done.
pub fn[H, V] at(
  entity : Entity[H],
  find : (Event[H, V]) -> Target[H, V],
  cases : (Host[H, V], Event[H, V]) -> Cases[H, V],
) -> Step[V] {
  let (find, bag) = (find({ unit: (), }).find)(entity.limits)
  let cases = cases({ unit: (), }, { unit: (), })
  step(entity, At(find), cases, bag)
}

///|
fn[H, V] step(
  entity : Entity[H],
  host : @plan.HostPlan,
  cases : Cases[H, V],
  bag : Bag,
) -> Step[V] {
  let bag = Bag::all([{ ..Bag::empty(), used: [entity.plan], }, bag, cases.bag])
  {
    plan: {
      name: "",
      entity: entity.plan.name,
      host,
      arms: cases.arms,
      // Of several pens none can be told as the one: the plan has all of them beside the rule.
      line: if bag.turns is [one] {
        Some(one.line)
      } else {
        None
      },
    },
    judges: cases.judges,
    bag,
  }
}

///|
/// Which of many rows comes first.
pub struct RowOrder[E] {
  priv column : String
  priv up : Bool
}

///|
pub fn[E, T : Ordered, K : Stored] Field::rising(
  self : Field[E, T, K],
) -> RowOrder[E] {
  { column: self.name, up: true, }
}

///|
pub fn[E, T : Ordered, K : Stored] Field::falling(
  self : Field[E, T, K],
) -> RowOrder[E] {
  { column: self.name, up: false, }
}

///|
/// In which order `each` goes through its rows, or that it makes no difference, and whether it goes
/// through all of them.
pub struct Through[H] {
  priv order : @plan.OrderedPlan
  priv take : Int32?
  priv bag : Bag
}

///|
fn[H] ordered(
  first : RowOrder[H],
  more : Array[RowOrder[H]],
) -> @plan.OrderedPlan {
  By([first, ..more].map(o => (o.column, o.up)))
}

///|
/// It comes to the same whichever is first, and why.
pub fn[H] any_order(why~ : String) -> Through[H] {
  { order: AnyOrder(why), take: None, bag: Bag::empty(), }
}

///|
/// Only so many of them: those that come first by these columns, and each in its turn by them.
pub fn[H] only_first(
  count : Int32,
  by~ : RowOrder[H],
  more~ : Array[RowOrder[H]] = [],
) -> Through[H] {
  { order: ordered(by, more), take: Some(count), bag: Bag::empty(), }
}

///|
/// Only so many of them, whichever they are, and why that will do.
pub fn[H] any_few(count : Int32, why~ : String) -> Through[H] {
  { order: AnyOrder(why), take: Some(count), bag: Bag::empty(), }
}

///|
/// Whether the rows made in this very dispatch count.
pub(all) enum Rows {
  OnlyOld
  WithNew
}

///|
/// Whether rows may still come in after a sweep. Where it is not said, they may. `A` is the anchor and `H`
/// a row of the set.
pub struct Shut[H, A] {
  priv plan : @plan.ShutPlan
}

///|
/// While this holds none may, whichever rule or decision would bring it in: the first is the anchor as
/// it is then, the second the row that would come in.
///
/// Whether a row comes in is asked when that row is written. So what chooses the rows, `where_`, goes by the
/// columns the row is given itself: written out, or asked as whether the row itself still counts as somebody.
/// An application is not opened in which it goes by anything that changes without the row, such as whether
/// somebody else still counts, a column that is computed, what time it is, or a setting.
pub fn[H, A] closed(
  cond : (Event[H, A], Raw[H, A]) -> Expr[H, A, Bool],
  or_refuse~ : Refusal,
) -> Shut[H, A] {
  { plan: Closed(cond({ unit: (), }, { row: Host, }).ast, or_refuse.plan), }
}

///|
/// Only those that are there now are gone through; others may come in later, and why.
pub fn[H, A] still_open(why~ : String) -> Shut[H, A] {
  { plan: StillOpen(why), }
}

///|
/// About every row that points at one, the anchor, and for which `where_` holds. The anchor is locked,
/// then each row goes through the arms by itself. With `order_by` they do so one after the other, and
/// each is asked whether it fits when its turn comes; without it all read the same, and two of them that
/// meet end the dispatch. What they cause is done when all are through, in the next layer.
///
/// `missing`: as with `by_id`, about the anchor. `if_none`: refused where no row fits; else nothing is
/// done.
///
/// `through`: which goes first, where one row has a bearing on the next. The pen of what they meet in says
/// it with `rows_in_turn`; `any_order` says why it makes no difference which of them are taken, and does not
/// say who is first of two rows that meet; `only_first` and `any_few` that not all of them are gone through.
/// `rows`: whether those made in this dispatch count; where it is not said they do. `door`: whether others
/// may come in later; where it is not said they may, after all of this dispatch is done.
///
/// `order_by`, `any_order` and `take` say what `through` says, are read only where that is not given, and go
/// away as soon as nothing says it with them any more.
pub fn[H, V, A, K : Groups] each(
  entity : Entity[H],
  within~ : Field[H, Id[A], K],
  of~ : (Event[H, V]) -> Expr[H, V, Id[A]],
  missing? : Refusal,
  if_none~ : Refusal? = None,
  where_~ : (Raw[H, V], Event[H, V]) -> Expr[H, V, Bool],
  through? : Through[H],
  order_by~ : Array[RowOrder[H]] = [],
  any_order? : String,
  take? : Int32,
  rows? : Rows,
  door? : Shut[H, A],
  cases : (Host[H, V], Event[H, V]) -> Cases[H, V],
) -> Step[V] {
  let e : Event[H, V] = { unit: (), }
  let through : Through[H]? = match (through, order_by, any_order) {
    (Some(_), _, _) => through
    (None, [first, .. more], _) =>
      Some({ order: ordered(first, more.to_owned()), take, bag: Bag::empty(), })
    (None, [], Some(why)) =>
      Some({ order: AnyOrder(why), take, bag: Bag::empty(), })
    (None, [], None) => Some({ order: Unsaid, take, bag: Bag::empty(), })
  }
  let plan : @plan.EachPlan = {
    within: within.name,
    anchor: within.ty.plan.points_to().unwrap_or(""),
    of: of(e).ast,
    missing: missing.map(r => r.plan),
    if_none: if_none.map(r => r.plan),
    where_: where_({ row: Line, }, e).ast,
    order: through.map_or(Unsaid, t => t.order),
    take: through.bind(t => t.take),
    with_new: rows.map(r => r is WithNew),
    shut: door.map_or(Unsaid, d => d.plan),
  }
  step(
    entity,
    Each(plan),
    cases({ unit: (), }, e),
    through.map_or(Bag::empty(), t => t.bag),
  )
}

///|
/// What the rules of one part or module bring with them, gathered while each is given its name.
priv struct Gathered {
  codes : @code.Codes
  used : Array[(String, @plan.EntityPlan)]
  unfit : Array[@plan.Mistake]
  /// The entities that are declared here, and whose pens wrote.
  owns : Array[(String, Mark)]
  signed : Array[(String, String, Mark)]
  said : Array[@plan.SaidPlan]
  /// The entities of which no record is kept, and why.
  unrecorded : Array[(String, String?)]
}

///|
fn Gathered::new() -> Gathered {
  {
    codes: Map([]),
    used: [],
    unfit: [],
    owns: [],
    signed: [],
    said: [],
    unrecorded: [],
  }
}

///|
fn Gathered::add(self : Gathered, at : String, bag : Bag) -> Unit {
  self.used.append(bag.used.map(e => (at, e)))
  bag.unfit.each(u => self.wrong(u.0, at, u.1))
  self.signed.append(bag.signed.map(x => (at, x.0, x.1)))
}

///|
/// What is wrong already, and where.
fn Gathered::wrong(
  self : Gathered,
  kind : @plan.MistakeKind,
  at : String,
  what : String,
) -> Unit {
  self.unfit.push({ kind, at, what, })
}

///|
/// The rules of one list, each named after what causes them and its place: `Book#1`. `before`: how many
/// there are already with this cause.
fn[V] Gathered::steps(
  self : Gathered,
  cause : String,
  steps : Array[Step[V]],
  before~ : Int32 = 0,
) -> Array[@plan.StepPlan] {
  steps.mapi((i, s) => {
    let name = "\{cause}#\{before + i + 1}"
    self.add(name, s.bag)
    if s.bag.turns is [_, ..] || s.bag.overs is [_, ..] {
      self.said.push({ rule: name, turns: s.bag.turns, overs: s.bag.overs, })
    }
    for place, judge in s.judges {
      self.codes[Judge(name, place)] = judge
    }
    let arms = s.plan.arms.map(arm => {
      match arm.if_ {
        Judged(Judge(_, place), a, b, called~) =>
          { ..arm, if_: Judged(Judge(name, place), a, b, called~), }
        _ => arm
      }
    })
    { ..s.plan, name, arms, }
  })
}
