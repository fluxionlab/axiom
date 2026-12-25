///|
/// Something an expression asks of a row.
#derive(Debug)
pub(all) enum Asked {
  /// A column, or the id. `None` is the caller's own row.
  Column(Row?, ReadPlan)
  /// Whether there is a row in another table: 1 where there has to be one, -1 where there must be
  /// none, 0 where neither can be told.
  Row(HasPlan, Int32)
  /// Whether somebody still counts, and the way to him.
  Live(WhoPlan, Ast)
}

///|
/// A column read, or the id of the row where `path` is `None`.
#derive(Debug)
pub(all) struct ReadPlan {
  /// The entity of the row the reading begins at.
  from : String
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
  visit : (Asked) -> Unit,
) -> Unit {
  self.look_in(Map([(Line, line)]), Map([]), me, 1, visit)
}

///|
/// `rows`: of which entity each row is. `moved`: in the body of a condition with a name, the row it
/// is said of and the references that lead from there.
fn Ast::look_in(
  self : Ast,
  rows : Map[Row, String],
  moved : Map[Row, (Row, Array[Hop])],
  me : String,
  side : Int32,
  visit : (Asked) -> Unit,
) -> Unit {
  let column = (row : Row, path : Path?) => {
    let (at, before) = moved.get(row).unwrap_or((row, []))
    visit(Column(Some(at), { from: rows.get(at).unwrap_or(""), before, path, }))
  }
  let sub = (x : Ast, side : Int32) => x.look_in(rows, moved, me, side, visit)
  match self {
    Cell(row, path) => column(row, Some(path))
    IdOf(row) => column(row, None)
    Mine(path) =>
      visit(Column(None, { from: me, before: [], path: Some(path), }))
    MineId => visit(Column(None, { from: me, before: [], path: None, }))
    Claim(_, _) | Lit(_) | Now | Arg(_) => ()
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
    Has(h) => {
      visit(Row(h, side))
      let inside = rows.copy()
      inside[Beside(h.row)] = h.of
      h.cond.look_in(inside, moved, me, side, visit)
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
