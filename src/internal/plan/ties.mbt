///|
/// What it always comes to where the condition is `truth`: some equality that then has to hold, as
/// `leaf` takes it, given both ways round. `None` where there is a way without one. A named row that
/// is his, a row that fits another, the set a row is missing from: all of them are asked here, each
/// with the equalities it takes.
///
/// `both`: one of the two holds, and it cannot be told which.
pub fn[T] Ast::forces(
  self : Ast,
  truth : Bool,
  leaf : (Ast, Ast) -> T?,
  both : (T, T) -> T?,
  beside~ : (BesidePlan) -> T? = _ => None,
) -> T? {
  let sub = (x : Ast, truth : Bool) => x.forces(truth, leaf, both, beside~)
  let every = (a : T?, b : T?) => {
    match (a, b) {
      (Some(x), Some(y)) => both(x, y)
      _ => None
    }
  }
  let either = (a : T?, b : T?) => if a is Some(_) { a } else { b }
  match self {
    Apply(Not, [a]) => sub(a, !truth)
    Apply(And, [a, b]) =>
      if truth {
        either(sub(a, true), sub(b, true))
      } else {
        every(sub(a, false), sub(b, false))
      }
    Apply(Or, [a, b]) =>
      if truth {
        every(sub(a, true), sub(b, true))
      } else {
        either(sub(a, false), sub(b, false))
      }
    // Where there is no value it comes to `missing`: only the other answer is one of the condition.
    Apply(Known(missing) | UnlessErased(missing), [_, b]) =>
      if truth == missing {
        None
      } else {
        sub(b, truth)
      }
    Apply(If, [c, a, b]) =>
      every(
        either(sub(c, true), sub(a, truth)),
        either(sub(c, false), sub(b, truth)),
      )
    Apply(Equal, [a, b]) =>
      if truth {
        let (a, b) = (a.value(), b.value())
        either(leaf(a, b), leaf(b, a))
      } else {
        None
      }
    Beside(h) => if truth && h.asked is There { beside(h) } else { None }
    // It is about one row and those it refers to: no other row and nobody who calls is in it.
    Held(_) => None
    Apply(_, _)
    | Cell(_, _)
    | IdOf(_)
    | Mine(_)
    | MineId
    | Claim(_, _)
    | IsLive(_, _)
    | Lit(_)
    | Now
    | Arg(_, _)
    // Left out, it says nothing.
    | IfGiven(_, _)
    | EvenLate(_)
    | Received
    | Setting(_, _)
    | Answer(_, _)
    | Newborn(_)
    | HowMany(_) => None
  }
}

///|
/// The value itself, where the condition is only asked when there is one.
fn Ast::value(self : Ast) -> Ast {
  match self {
    Apply(There | Opened, [a]) => a.value()
    x => x
  }
}

///|
/// Something of this row is in it.
pub fn Ast::mentions(self : Ast, row : Row) -> Bool {
  let mut hit = false
  self.walk(x => {
    match x {
      Cell(r, _) | IdOf(r) | Held({ on: r, .. }) => if r == row { hit = true }
      _ => ()
    }
  })
  hit
}

///|
/// It has to be `truth` that this row is tied to who is calling: an id on it, or on a row that is
/// tied to it in turn, is the same as his own, or as one that stands on his own row.
pub fn Ast::ties(self : Ast, truth : Bool, row : Row) -> Bool {
  self.forces(
    truth,
    (a, b) => {
      let his = b is MineId || (b is Mine(p) && p.ty.points_to() is Some(_))
      let its = match a {
        Cell(r, _) | IdOf(r) => r == row
        _ => false
      }
      if his && its {
        Some(())
      } else {
        None
      }
    },
    (_, _) => Some(()),
    beside=h => {
      if h.linked(row) && h.where_.ties(true, Beside(h.number)) {
        Some(())
      } else {
        None
      }
    },
  )
  is Some(_)
}

///|
/// The row it looks for has to be the same in something as `outer`.
pub fn BesidePlan::linked(self : BesidePlan, outer : Row) -> Bool {
  let row : Row = Beside(self.number)
  self.where_.forces(
    true,
    (a, b) => {
      if a.mentions(row) && !b.mentions(row) && b.mentions(outer) {
        Some(())
      } else {
        None
      }
    },
    (_, _) => Some(()),
  )
  is Some(_)
}

///|
/// Within which set there is to be none: the column of the row looked for that groups it, and the
/// entity of the anchor row it points at. That row is what can be locked; the one that is not there
/// cannot.
pub fn BesidePlan::batch(self : BesidePlan) -> (String, String)? {
  self.within().map(w => (w.0, w.1))
}

///|
/// The same, with what tells the id of the anchor row.
pub fn BesidePlan::within(self : BesidePlan) -> (String, String, Ast)? {
  let row : Row = Beside(self.number)
  self.where_.forces(
    true,
    (a, b) => {
      if a is Cell(r, path) &&
        r == row &&
        path.hops is [] &&
        !b.mentions(row) &&
        path.ty.points_to() is Some(to) {
        Some((path.column, to, b))
      } else {
        None
      }
    },
    // Two sets, and it cannot be told which one.
    (_, _) => None,
  )
}

///|
/// What the id of the row looked for has to be, where that is said.
pub fn BesidePlan::its_id(self : BesidePlan) -> Ast? {
  let row : Row = Beside(self.number)
  self.where_.forces(
    true,
    (a, b) => if a == IdOf(row) && !b.mentions(row) { Some(b) } else { None },
    (_, _) => None,
  )
}

///|
/// Of whom it asks whether he still counts, the first.
pub fn BesidePlan::asks_who_counts(self : BesidePlan) -> String? {
  let mut out : String? = None
  self.where_.walk(x => {
    if x is IsLive(who, _) && out is None {
      out = Some(who.name)
    }
  })
  out
}

///|
/// It asks only the columns of the row looked for, not a row one step further, nor another table, nor
/// whether somebody still counts.
pub fn BesidePlan::own_only(self : BesidePlan) -> Bool {
  let row : Row = Beside(self.number)
  let mut only = true
  self.where_.look(line="", me="", x => {
    match x {
      Column(Some(r), read) =>
        if r == row && read.hops() is [_, ..] {
          only = false
        }
      Column(None, _) => ()
      Row(_, _) | Live(_, _) | Set(_) => only = false
    }
  })
  only
}

///|
/// The columns of the row looked for that have to be the same as something given from outside; `id`
/// where its id is.
pub fn BesidePlan::same_columns(self : BesidePlan) -> Array[String] {
  let row : Row = Beside(self.number)
  let out = []
  fn go(x : Ast) -> Unit {
    match x {
      Apply(And, parts) => parts.each(go)
      Apply(Known(false) | UnlessErased(false), [_, b]) => go(b)
      Apply(Equal, [a, b]) => {
        let (a, b) = (a.value(), b.value())
        for pair in [(a, b), (b, a)] {
          if !pair.1.mentions(row) {
            match pair.0 {
              Cell(r, path) if r == row && path.hops is [] =>
                out.push(path.column)
              IdOf(r) if r == row => out.push("id")
              _ => ()
            }
          }
        }
      }
      _ => ()
    }
  }

  go(self.where_)
  out
}
