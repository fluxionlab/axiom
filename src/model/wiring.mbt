///|
/// How a derived column of `E` is computed.
///
/// Except by `lookup` it is worked out when one of the rows it is computed from is written, and kept. So it goes
/// by the columns those rows are given themselves and by values that are written there, and by nothing else that
/// may be another without them: an application is not opened in which it goes by what time it is, a setting,
/// another row, or whether somebody else still counts. Whether a row still counts that is somebody itself is
/// its own, as long as that goes by its own columns.
pub struct Formula[E, T, K] {
  priv formula : @plan.FormulaPlan
  priv source : String
  priv by : @plan.GroupPlan
  priv where_ : @plan.Ast
  /// The entity of the rows it is computed from, as it was in hand.
  priv used : Array[@plan.EntityPlan]
}

///|
fn[E, R, T, K : Belongs] formula(
  of : Entity[R],
  by : Field[R, Id[E], K],
  where_ : (Raw[R, Plain]) -> Expr[R, Plain, Bool],
  formula : @plan.FormulaPlan,
) -> Formula[E, T, Derived] {
  {
    formula,
    source: of.plan.name,
    by: match by.kept {
      Some(kept) => Alike(Belongs::alike(kept))
      None => Refers(by.name)
    },
    where_: where_({ row: Line, }).ast,
    used: [of.plan],
  }
}

///|
/// One column of a row of `R` that has to be the same as one of a row of `E`.
pub struct SameAs[R, E] {
  priv from : String
  priv to : String
}

///|
/// This column is the same as that one of the row it is counted to.
pub fn[R, E, T, K : Stored, L : Lasting] Field::is_in(
  self : Field[R, T, K],
  column : Field[E, T, L],
) -> SameAs[R, E] {
  { from: self.name, to: column.name, }
}

///|
/// The same where this one may be empty. As long as it is, the row is counted to none.
pub fn[R, E, T, K : Stored, L : Lasting] Field::maybe_is_in(
  self : Field[R, T?, K],
  column : Field[E, T, L],
) -> SameAs[R, E] {
  { from: self.name, to: column.name, }
}

///|
/// To which row one is counted where nothing refers to it: to the one that has the same in all these columns. In
/// that one they are a key, `@m.key([..])` without `while_`, and never change; so there is one at the most, and none
/// may be there. One that is made later begins with all that are there by then.
pub fn[R, E] alike(
  first : SameAs[R, E],
  more~ : Array[SameAs[R, E]] = [],
) -> Field[R, Id[E], Alike] {
  {
    of: "",
    hops: [],
    name: first.from,
    ty: id_type(""),
    kept: Some({ pairs: [first, ..more].map(p => (p.from, p.to)), }),
    once: false,
  }
}

///|
/// How many rows of `of` point at this one.
pub fn[E, R, K : Belongs] count(
  of : Entity[R],
  by~ : Field[R, Id[E], K],
  where_~ : (Raw[R, Plain]) -> Expr[R, Plain, Bool] = _ => lit(true),
) -> Formula[E, Int64, Derived] {
  formula(of, by, where_, Count)
}

///|
/// What this comes to for each of the rows that point at this one, added up. Where the numbers go beyond the
/// largest that can be kept, be it for one row or all together, the whole dispatch ends and nothing is written. To
/// refuse it instead, bound what comes in by the `checks` of the interaction: those of an entity are asked once
/// everything has been added up.
pub fn[E, R, T : Amount, K : Belongs] sum(
  of : Entity[R],
  by~ : Field[R, Id[E], K],
  value~ : (Raw[R, Plain]) -> Expr[R, Plain, T],
  where_~ : (Raw[R, Plain]) -> Expr[R, Plain, Bool] = _ => lit(true),
) -> Formula[E, T, Derived] {
  formula(of, by, where_, Sum(value({ row: Line, }).ast))
}

///|
/// `value` of the row that points at this one and has the greatest `order`, the greatest id where two
/// have the same; none where there is no row. With the same column in both it is the maximum.
pub fn[E, R, T, O : Ordered, K : Belongs] latest(
  of : Entity[R],
  by~ : Field[R, Id[E], K],
  value~ : (Raw[R, Plain]) -> Expr[R, Plain, T],
  order~ : (Raw[R, Plain]) -> Expr[R, Plain, O],
  where_~ : (Raw[R, Plain]) -> Expr[R, Plain, Bool] = _ => lit(true),
) -> Formula[E, T?, Derived] {
  let r : Raw[R, Plain] = { row: Line, }
  formula(of, by, where_, Latest(value=value(r).ast, by=order(r).ast))
}

///|
/// The same of the row with the least `order`.
pub fn[E, R, T, O : Ordered, K : Belongs] earliest(
  of : Entity[R],
  by~ : Field[R, Id[E], K],
  value~ : (Raw[R, Plain]) -> Expr[R, Plain, T],
  order~ : (Raw[R, Plain]) -> Expr[R, Plain, O],
  where_~ : (Raw[R, Plain]) -> Expr[R, Plain, Bool] = _ => lit(true),
) -> Formula[E, T?, Derived] {
  let r : Raw[R, Plain] = { row: Line, }
  formula(of, by, where_, Earliest(value=value(r).ast, by=order(r).ast))
}

///|
/// The same as `latest` of a value that may be absent. No row and no value count as one: to tell them apart, count
/// the rows in another column.
pub fn[E, R, T, O : Ordered, K : Belongs] latest_opt(
  of : Entity[R],
  by~ : Field[R, Id[E], K],
  value~ : (Raw[R, Plain]) -> Expr[R, Plain, T?],
  order~ : (Raw[R, Plain]) -> Expr[R, Plain, O],
  where_~ : (Raw[R, Plain]) -> Expr[R, Plain, Bool] = _ => lit(true),
) -> Formula[E, T?, Derived] {
  let r : Raw[R, Plain] = { row: Line, }
  formula(of, by, where_, Latest(value=value(r).ast, by=order(r).ast))
}

///|
/// The same of personal data that may be absent. `Some(Erased)` is a value that was there and is erased.
pub fn[E, R, T, O : Ordered, K : Belongs] latest_personal_opt(
  of : Entity[R],
  by~ : Field[R, Id[E], K],
  value~ : (Raw[R, Plain]) -> Expr[R, Plain, Personal[T?]],
  order~ : (Raw[R, Plain]) -> Expr[R, Plain, O],
  where_~ : (Raw[R, Plain]) -> Expr[R, Plain, Bool] = _ => lit(true),
) -> Formula[E, Personal[T]?, Derived] {
  let r : Raw[R, Plain] = { row: Line, }
  formula(of, by, where_, Latest(value=value(r).ast, by=order(r).ast))
}

///|
/// The same as `earliest` of a value that may be absent. No row and no value count as one: to tell them apart, count
/// the rows in another column.
pub fn[E, R, T, O : Ordered, K : Belongs] earliest_opt(
  of : Entity[R],
  by~ : Field[R, Id[E], K],
  value~ : (Raw[R, Plain]) -> Expr[R, Plain, T?],
  order~ : (Raw[R, Plain]) -> Expr[R, Plain, O],
  where_~ : (Raw[R, Plain]) -> Expr[R, Plain, Bool] = _ => lit(true),
) -> Formula[E, T?, Derived] {
  let r : Raw[R, Plain] = { row: Line, }
  formula(of, by, where_, Earliest(value=value(r).ast, by=order(r).ast))
}

///|
/// The same of personal data that may be absent. `Some(Erased)` is a value that was there and is erased.
pub fn[E, R, T, O : Ordered, K : Belongs] earliest_personal_opt(
  of : Entity[R],
  by~ : Field[R, Id[E], K],
  value~ : (Raw[R, Plain]) -> Expr[R, Plain, Personal[T?]],
  order~ : (Raw[R, Plain]) -> Expr[R, Plain, O],
  where_~ : (Raw[R, Plain]) -> Expr[R, Plain, Bool] = _ => lit(true),
) -> Formula[E, Personal[T]?, Derived] {
  let r : Raw[R, Plain] = { row: Line, }
  formula(of, by, where_, Earliest(value=value(r).ast, by=order(r).ast))
}

///|
/// The column of a row further up, along references of which some may be moved: then it is that of the row they
/// point at now. It is not kept: whoever asks for it reads it there.
pub fn[E, T, L : FurtherUp] lookup(
  from : Field[E, T, L],
) -> Formula[E, T, Derived] {
  {
    formula: Lookup(from.path()),
    source: from.hops.last().map_or("", h => h.to),
    by: Refers(from.hops.get(0).map_or("", h => h.via)),
    where_: Lit(Bool(true)),
    used: [],
  }
}

///|
/// What causes rules. `V` is the row that does.
#warnings("-unused_field")
pub struct Source[V] {
  priv what : What
}

///|
priv enum What {
  /// Something happens to a row in a dispatch.
  Row(@plan.SourcePlan)
  /// A moment comes, and begins one.
  Due(@plan.TimerPlan)
}

///|
/// A row is made.
pub fn[E] Entity::born(self : Entity[E]) -> Source[E] {
  { what: Row(Born(self.plan.name)), }
}

///|
/// A row comes into this state, be it that it is born in it.
pub fn[E, S : State] Field::enters(
  self : Field[E, S, Staged],
  state : S,
) -> Source[E] {
  {
    what: Row(
      Enters(entity=self.of, column=self.name, state=Choice::text(state)),
    ),
  }
}

///|
/// One dispatch that has changed something and is over.
pub struct Dispatched {
  /// The interaction, the process or the timer.
  what : String
  who : String
  at : Time
  priv told : @code.Told
}

///|
/// What has become of one row in it.
pub struct Change {
  entity : String
  row : String
  /// `born`, `changed` or `removed`.
  what : String
  /// The rules that put it there or took it away; none where it was only changed.
  by : Array[String]
  /// The columns that have become something else. Of a new row only those that did after its birth: the
  /// others stand in the row. Of one that was removed all of them, as they were last.
  cells : Map[String, ChangedCell]
}

///|
pub struct ChangedCell {
  /// The rules that did it.
  by : Array[String]
  /// Of personal data, of what a rule or a formula takes out of it with `or_erased`, and of secrets it is
  /// only on record that they have changed: both values are none.
  hidden : Bool
  before : Json
  after : Json
}

///|
/// Made from what the engine tells. Only a package of the framework can.
pub fn Dispatched::of(told : @code.Told, _cap : @kernel.Cap) -> Dispatched {
  { what: told.what, who: told.who, at: at_ms(told.at), told, }
}

///|
/// Reads from the database what it has done, by the record that is kept of it. Rows of an entity that
/// says it keeps none (`Pen::unrecorded`) are not among them.
pub async fn Dispatched::changes(self : Dispatched) -> Array[Change] {
  (self.told.changes)().map(c => {
    entity: c.row.entity,
    row: c.row.id,
    what: match c.what {
      Born => "born"
      Changed => "changed"
      Removed => "removed"
    },
    by: c.by,
    cells: Map::from_iter(
      c.cells
      .iter()
      .map(cell => {
        (
          cell.column,
          ChangedCell::{
            by: cell.by,
            hidden: cell.hidden,
            before: as_json(cell.was),
            after: as_json(cell.now),
          },
        )
      }),
    ),
  })
}

///|
/// A whole number keeps all its digits.
fn as_json(v : @plan.Value) -> Json {
  match v {
    Null | Gone => Json::null()
    Text(s) => Json::string(s)
    Int(n) => Json::number(n.to_double(), repr=n.to_string())
    Real(n) => Json::number(n)
    Bool(b) => Json::boolean(b)
    Many(all) => Json::array(all.map(as_json))
    One(all) =>
      Json::object(Map::from_iter(all.iter().map(x => (x.0, as_json(x.1)))))
    Floats(all) => Json::array(all.map(n => Json::number(n)))
  }
}

///|
/// Says, while a module is declared, what causes which rules and how derived columns are computed.
pub struct Wiring {
  priv name : String
  priv wires : Array[@plan.WirePlan]
  priv derived : Array[@plan.DerivedPlan]
  /// The rules of an interaction, by its name.
  priv asked : Array[(String, Array[@plan.StepPlan])]
  /// The rules of a moment, with the timer it is of as it was in hand.
  priv due : Array[(@plan.TimerPlan, Array[@plan.StepPlan])]
  priv gathered : Gathered
}

///|
/// These rules are done whenever somebody asks for this and it goes through. The interaction says who may
/// and what he gives; what comes of it is told by the entities.
pub fn[I, S, U] Wiring::when_asked(
  self : Wiring,
  interaction : Interaction[I, S, U],
  rules : (I, Me[I, U]) -> Array[Step[I]],
) -> Unit {
  let name = interaction.name
  let mut before = 0
  for one in self.asked {
    if one.0 == name {
      before += one.1.length()
    }
  }
  self.asked.push(
    (
      name,
      self.gathered.steps(name, rules(interaction.f, { unit: (), }), before~),
    ),
  )
}

///|
/// These rules are done whenever `source` happens. Any module may say it of any source, so what happens
/// need not know what comes of it.
pub fn[V] Wiring::on(
  self : Wiring,
  source : Source[V],
  steps : Array[Step[V]],
) -> Unit {
  let mut before = 0
  match source.what {
    Row(plan) => {
      for w in self.wires {
        if w.on == plan {
          before += w.steps.length()
        }
      }
      let cause = match plan {
        Born(entity) => "\{entity} born"
        Enters(entity~, column~, state~) =>
          "\{entity}.\{column} enters \{state}"
      }
      self.wires.push({
        on: plan,
        steps: self.gathered.steps("\{self.name}: \{cause}", steps, before~),
      })
    }
    Due(timer) => {
      for one in self.due {
        if one.0.name == timer.name {
          before += one.1.length()
        }
      }
      let cause = "\{self.name}: \{timer.name} due"
      self.due.push((timer, self.gathered.steps(cause, steps, before~)))
    }
  }
}

///|
/// How a derived column is computed; each is told once.
pub fn[E, T, K] Wiring::compute(
  self : Wiring,
  column : Field[E, T, K],
  formula : Formula[E, T, K],
) -> Unit {
  self.gathered.add("\{column.of}.\{column.name}", {
    ..Bag::empty(),
    used: formula.used,
  })
  self.derived.push({
    entity: column.of,
    column: column.name,
    formula: formula.formula,
    source: formula.source,
    by: formula.by,
    where_: formula.where_,
  })
}
