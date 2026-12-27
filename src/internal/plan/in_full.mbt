// Whoever tells from a condition what can be told before anything is done has to see what `is_live` asks of the
// very row. Here it is written out, so that the two are told alike.

///|
/// The same, with what it asks of a row at hand by whether that still counts written out as conditions of its
/// columns. It comes to the same wherever that row is there: of the host of a rule, and of a line of a set, it is.
/// Of the row that is the cause this is not so, for it may have changed since, or be gone. What cannot be written
/// as a condition of that row stays asked of who he is, and so does all that is asked of those he acts for.
pub fn Ast::in_full(self : Ast) -> Ast {
  match self {
    IsLive(who, IdOf(Host | Line as row)) if who.of is Some(of) => {
      let mut all : Ast? = None
      let rest = []
      for term in who.terms() {
        match term.cond.of_row(row, of.name) {
          Some(cond) => {
            let cond = cond.in_full()
            all = Some(
              match all {
                Some(before) => Apply(And, [before, cond])
                None => cond
              },
            )
          }
          None => rest.push(term)
        }
      }
      if who.layer is None && rest is [] {
        return all.unwrap_or(Lit(Bool(true)))
      }
      let still : Ast = IsLive({ ..who, live: rest, only: [], }, IdOf(row))
      match all {
        Some(before) => Apply(And, [before, still])
        None => still
      }
    }
    Apply(op, parts) => Apply(op, parts.map(x => x.in_full()))
    IfGiven(name, x) => IfGiven(name, x.in_full())
    // What stands within these is about other rows.
    Held(_) | Beside(_) | HowMany(_) => self
    IsLive(_, _)
    | Cell(_, _)
    | IdOf(_)
    | Mine(_)
    | MineId
    | Claim(_, _)
    | Lit(_)
    | Now
    | Arg(_, _)
    | EvenLate(_)
    | Received
    | Setting(_, _)
    | Answer(_, _)
    | Newborn(_) => self
  }
}

///|
/// What is asked of whoever has the row of this entity, said of `row`; none where it asks more than what stands
/// there, or on a way that begins there. A claim is of him who calls, and not of him who is asked about.
fn Ast::of_row(self : Ast, row : Row, entity : String) -> Ast? {
  match self {
    Mine(path) => if path.from == entity { Some(Cell(row, path)) } else { None }
    MineId => Some(IdOf(row))
    IsLive(who, MineId) => Some(IsLive(who, IdOf(row)))
    Lit(_) | Now | Setting(_, _) => Some(self)
    Apply(op, parts) => {
      let out = []
      for part in parts {
        guard part.of_row(row, entity) is Some(x) else { return None }
        out.push(x)
      }
      Some(Apply(op, out))
    }
    IsLive(_, _)
    | Cell(_, _)
    | IdOf(_)
    | Claim(_, _)
    | Held(_)
    | Beside(_)
    | HowMany(_)
    | IfGiven(_, _)
    | Arg(_, _)
    | EvenLate(_)
    | Received
    | Answer(_, _)
    | Newborn(_) => None
  }
}

///|
/// The same, with every choice left out of which both sides are one: whichever it is, it comes to that. Whoever works
/// the value out still reads what the choice goes by; this only tells what the value is.
pub fn Ast::either_way(self : Ast) -> Ast {
  match self {
    Apply(If, [cond, yes, no]) => {
      let yes = yes.either_way()
      let no = no.either_way()
      if yes == no {
        yes
      } else {
        Apply(If, [cond.either_way(), yes, no])
      }
    }
    Apply(op, parts) => Apply(op, parts.map(x => x.either_way()))
    x => x
  }
}
