///|
/// Something an expression asks of a row.
#derive(Debug)
pub(all) enum Asking {
  /// A column, or the id. `None` is the caller's own row.
  Column(Row?, ReadPlan)
  /// Whether there is a row in another table: 1 where there has to be one, -1 where there must be
  /// none, 0 where neither can be told.
  Row(BesidePlan, Int32)
  /// Whether somebody still counts, and the way to him.
  Live(WhoPlan, Ast)
  /// How many rows there are in a set. `Line` in what is asked next is a row of it.
  Set(SetPlan)
}

///|
/// A column read, or the id of the row where `path` is `None`.
#derive(Debug)
pub(all) struct ReadPlan {
  /// The entity of the row the reading begins at; empty where there is no such row.
  from : String
  /// It begins at no row: `from` is the name of a payload, a record or a query.
  given : Bool
  /// The references walked before `path` begins, where a condition with a name is said of the row they
  /// lead to.
  before : Array[Hop]
  path : Path?
}

///|
/// The entity whose columns `path` tells of.
pub fn ReadPlan::of(self : ReadPlan) -> String {
  self.before.last().map_or(self.from, h => h.to)
}

///|
/// Every reference walked.
pub fn ReadPlan::hops(self : ReadPlan) -> Array[Hop] {
  [..self.before, ..self.path.map_or([], p => p.hops)]
}

///|
/// What an expression asks, in the order it is written. `line` is the entity of `Line` in it and
/// `me` that of the caller's row.
pub fn Ast::look(
  self : Ast,
  line~ : String,
  me~ : String,
  visit : (Asking) -> Unit,
) -> Unit {
  self.look_in(Map([(Line, Entity(line))]), Map([]), me, 1, visit)
}

///|
/// `rows`: what each row is. `moved`: in the body of a condition with a name, the row it
/// is said of and the references that lead from there.
fn Ast::look_in(
  self : Ast,
  rows : Map[Row, RowOf],
  moved : Map[Row, (Row, Array[Hop])],
  me : String,
  side : Int32,
  visit : (Asking) -> Unit,
) -> Unit {
  let column = (row : Row, path : Path?) => {
    let (at, before) = moved.get(row).unwrap_or((row, []))
    let (from, given) = match rows.get(at) {
      Some(Entity(name)) => (name, false)
      Some(Given(name)) => (name, true)
      Some(Nothing) | None => ("", false)
    }
    visit(Column(Some(at), { from, given, before, path, }))
  }
  let sub = (x : Ast, side : Int32) => x.look_in(rows, moved, me, side, visit)
  match self {
    Cell(row, path) => column(row, Some(path))
    IdOf(row) => column(row, None)
    Mine(path) =>
      visit(
        Column(None, { from: me, given: false, before: [], path: Some(path), }),
      )
    MineId =>
      visit(Column(None, { from: me, given: false, before: [], path: None, }))
    Claim(_, _)
    | Lit(_)
    | Now
    | Arg(_, _)
    | EvenLate(_)
    | Received
    | Setting(_, _)
    | Answer(_, _)
    | Newborn(_) => ()
    IsLive(who, id) => {
      visit(Live(who, id))
      sub(id, 0)
    }
    Held(h) => {
      let (at, before) = moved.get(h.on).unwrap_or((h.on, []))
      let inside : Map[Row, (Row, Array[Hop])] = Map([
        (Host, (at, [..before, ..h.at])),
      ])
      h.body.look_in(rows, inside, me, side, visit)
    }
    IfGiven(_, x) => sub(x, side)
    Beside(b) => {
      let side = if b.asked is There { side } else { 0 }
      visit(Row(b, side))
      let inside = rows.copy()
      inside[Beside(b.number)] = Entity(b.entity)
      b.where_.look_in(inside, moved, me, side, visit)
    }
    HowMany(set) => {
      sub(set.of, 0)
      visit(Set(set))
      set.where_.look_in(
        Map([(Line, Entity(set.entity))]),
        Map([]),
        me,
        0,
        visit,
      )
    }
    Apply(And | Or, parts) => parts.each(p => sub(p, side))
    Apply(Not, [a]) => sub(a, -side)
    Apply(Known(_) | UnlessErased(_), [a, b]) => {
      sub(a, 0)
      sub(b, side)
    }
    Apply(If, [c, a, b]) => {
      sub(c, 0)
      sub(a, side)
      sub(b, side)
    }
    Apply(_, parts) => parts.each(p => sub(p, 0))
  }
}
