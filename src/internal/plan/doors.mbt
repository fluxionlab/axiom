///|
/// What has to hold all together, taken apart.
pub fn Ast::all_of(self : Ast) -> Array[Ast] {
  match self {
    Apply(And, xs) => xs.iter().flat_map(x => x.all_of().iter()).collect()
    _ => [self]
  }
}

///|
/// What chooses the rows and hangs on each of them alone: what is asked again of a row that is written, to tell
/// whether it comes in among them. What the sweep is caused by is the same for all of it, and is not known then.
pub fn EachPlan::of_the_row(self : EachPlan) -> Array[Ast] {
  self.where_.all_of().filter(part => !part.speaks_of_more())
}

///|
/// What chooses the rows and says anything of each of them. For a door that is shut it has to be the same as
/// `of_the_row`: what says something of the row and of the cause at once cannot be asked again.
pub fn EachPlan::of_each_row(self : EachPlan) -> Array[Ast] {
  self.where_
  .all_of()
  .filter(part => part.speaks_of_line() || !part.speaks_of_more())
}

///|
fn Ast::speaks_of_line(self : Ast) -> Bool {
  match self {
    Cell(Line, _) | IdOf(Line) | Newborn(Line) | Held({ on: Line, .. }) => true
    // The line of what is counted is another.
    HowMany({ of, .. }) => of.speaks_of_line()
    _ => self.parts().iter().any(x => x.speaks_of_line())
  }
}

///|
/// Whether it hangs on anything but the row itself.
fn Ast::speaks_of_more(self : Ast) -> Bool {
  let mut out = false
  self.walk(x => {
    match x {
      Cell(Event | Was | After, _)
      | IdOf(Event | Was | After)
      | Held({ on: Event | Was | After, .. })
      | Mine(_)
      | MineId
      | Claim(_, _)
      | Answer(_, _)
      | HowMany(_) => out = true
      _ => ()
    }
  })
  out
}
