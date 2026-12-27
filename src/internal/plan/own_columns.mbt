// Which columns of one row an expression goes by. Whoever holds a row, asks something again because a column has
// changed, or tells which rule has made something so, asks here, and nowhere else.

///|
/// The columns of this very row that it goes by, each once: whichever way they are asked, be it in a condition
/// with a name, or by whether the row itself still counts as somebody. Of a way to another row it is the
/// reference it begins with. What is asked of the other row is not among them, and neither is the id: a row
/// has the same as long as it is there.
pub fn Ast::own_columns(self : Ast, row : Row) -> Array[String] {
  let out : Array[String] = []
  self.each_own(Some(row), column => {
    if !out.contains(column) {
      out.push(column)
    }
  })
  out
}

///|
/// Whether this column is one of them.
pub fn Ast::goes_by_own(self : Ast, row : Row, column : String) -> Bool {
  let mut out = false
  self.each_own(Some(row), one => if one == column { out = true })
  out
}

///|
/// The same of whether somebody counts, on this layer: the columns of his own row, what `only` asks and the
/// reference to him he acts for included.
pub fn WhoPlan::own_columns(self : WhoPlan) -> Array[String] {
  let out : Array[String] = []
  self.each_own(column => if !out.contains(column) { out.push(column) })
  out
}

///|
/// The columns of a row it is computed from that a computed column goes by: to which row they belong, whether it
/// counts, what is taken from it and what tells where it stands. As long as none of them is another, neither is what
/// comes of it.
pub fn DerivedPlan::own_columns(self : DerivedPlan) -> Array[String] {
  let out = [self.by, ..self.where_.own_columns(Line)]
  match self.formula {
    Count | Lookup(_) => ()
    Sum(value) => out.append(value.own_columns(Line))
    Latest(value~, by~) | Earliest(value~, by~) => {
      out.append(value.own_columns(Line))
      out.append(by.own_columns(Line))
    }
  }
  out
}

///|
/// `row`: none for the row of him who is asked about, or who calls. Every kind of expression is written here,
/// so that a new one cannot be passed over.
fn Ast::each_own(self : Ast, row : Row?, visit : (String) -> Unit) -> Unit {
  match self {
    Cell(of, path) => if row == Some(of) { visit(path.first_column()) }
    Mine(path) => if row is None { visit(path.first_column()) }
    // The body is about `Host`, whichever row it is said of.
    Held({ on, at, body, .. }) =>
      if row == Some(on) {
        match at {
          [hop, ..] => visit(hop.via)
          [] => body.each_own(Some(Host), visit)
        }
      }
    IsLive(who, id) => {
      id.each_own(row, visit)
      if id.may_be_id_of(row) {
        who.each_own(visit)
      }
    }
    Apply(_, parts) => parts.each(x => x.each_own(row, visit))
    IfGiven(_, x) => x.each_own(row, visit)
    Beside({ where_, .. }) => where_.each_own(row, visit)
    HowMany({ of, where_, .. }) => {
      of.each_own(row, visit)
      where_.each_own(row, visit)
    }
    IdOf(_)
    | MineId
    | Newborn(_)
    | Claim(_, _)
    | Lit(_)
    | Now
    | EvenLate(_)
    | Received
    | Setting(_, _)
    | Answer(_, _)
    | Arg(_, _) => ()
  }
}

///|
/// What he acts for others by is a column of his; what is asked of them is of their rows.
fn WhoPlan::each_own(self : WhoPlan, visit : (String) -> Unit) -> Unit {
  self.terms().each(t => t.cond.each_own(None, visit))
  if self.layer is Some({ through, .. }) {
    visit(through.first_column())
  }
}

///|
/// Whether it may come to the id of this row, as the row itself says it. Where it is one of two, it may. That a
/// reference points back at the row it stands in cannot be told from here.
fn Ast::may_be_id_of(self : Ast, row : Row?) -> Bool {
  match self {
    IdOf(of) => row == Some(of)
    MineId => row is None
    Apply(_, parts) => parts.iter().any(x => x.may_be_id_of(row))
    IfGiven(_, x) => x.may_be_id_of(row)
    Cell(_, _)
    | Mine(_)
    | Held(_)
    | IsLive(_, _)
    | Beside(_)
    | HowMany(_)
    | Newborn(_)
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
/// The column of the row it starts from.
pub fn Path::first_column(self : Path) -> String {
  match self.hops {
    [hop, ..] => hop.via
    [] => self.column
  }
}
