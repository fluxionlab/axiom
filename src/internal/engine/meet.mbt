///|
/// Whether it asks for this column of the line, or goes on from there.
fn asks_line(ast : @plan.Ast, column : String) -> Bool {
  let mut out = false
  ast.walk(x => {
    if x is Cell(Line, path) {
      let first = match path.hops {
        [hop, ..] => hop.via
        [] => path.column
      }
      if first == column {
        out = true
      }
    }
  })
  out
}

///|
/// Where one row stands, and what would be taken from it. None where it is not in the line.
async fn Work::place_in_line(
  self : Work,
  d : @plan.DerivedPlan,
  row : At,
) -> (@plan.Value, @plan.Value)? {
  let (value, by) = match d.formula {
    Latest(value~, by~) | Earliest(value~, by~) => (value, by)
    _ => return None
  }
  let eyes = self.eyes(line=row)
  self.unwatched(() => {
    self.ask(() => {
      guard @eval.holds(d.where_, eyes) else { return None }
      match @eval.value(by, eyes) {
        Null | Gone => None
        at => Some((at, @eval.value(value, eyes)))
      }
    })
  })
}
