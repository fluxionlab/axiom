///|
/// Whether it asks for this column of the line, or goes on from there.
fn asks_line(ast : @plan.Ast, column : String) -> Bool {
  asks_of(ast, Line, column)
}

///|
/// The same of this row. Every kind is written here, so that a new one cannot be passed over.
fn asks_of(ast : @plan.Ast, row : @plan.Row, column : String) -> Bool {
  match ast {
    Cell(r, { hops: [hop, ..], .. }) => r == row && hop.via == column
    Cell(r, path) => r == row && path.column == column
    // A condition with a name is written about `Host`, whichever row it is said of.
    Held({ on, at: [hop, ..], .. }) => on == row && hop.via == column
    Held({ on, body, .. }) => on == row && asks_of(body, Host, column)
    Apply(_, _) | IsLive(_, _) | IfGiven(_, _) | Beside(_) | HowMany(_) =>
      ast.parts().iter().any(x => asks_of(x, row, column))
    // Which row it is never changes, and the others are of no row, or of whoever calls.
    IdOf(_)
    | Newborn(_)
    | Mine(_)
    | MineId
    | Claim(_, _)
    | Lit(_)
    | Now
    | EvenLate(_)
    | Received
    | Setting(_, _)
    | Answer(_, _)
    | Arg(_, _) => false
  }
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
