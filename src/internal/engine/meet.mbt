///|
/// Whether it asks for this column of the line, or goes on from there.
fn asks_line(ast : @plan.Ast, column : String) -> Bool {
  ast.goes_by_own(Line, column)
}

///|
/// Where one row stands, and what would be taken from it. None where it is not in the line. A number that is too large
/// to be told is told as nothing: only where it is taken, that is an error.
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
        at =>
          Some(
            (
              at,
              @eval.value(value, eyes) catch {
                Wrong(_) => Null
                error => raise error
              },
            ),
          )
      }
    })
  })
}
