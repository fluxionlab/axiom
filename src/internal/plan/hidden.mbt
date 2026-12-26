///|
/// What of an application is somebody's or a secret, whatever its type says. The kernel keeps none of it
/// besides the row: not in the record of what has changed, not among what a row was born with, not in a
/// request that waits to be sent. All three ask here.
///
/// A type tells of personal data and of secrets. It does not tell of what a rule or a formula has taken out
/// of personal data with `or_erased` and put into a plain column, or sends as a plain value. In the row that
/// goes when he is erased, if it is computed, or a rule may see to it; anywhere else it would stay. A digest
/// is no such thing: it is made to stay.
pub struct Hidden {
  priv columns : Map[(String, String), Unit]
}

///|
pub fn Program::hidden(self : Program) -> Hidden {
  let written : Array[((String, String), Ast)] = []
  self.steps(step => {
    // Not only the arms: a rule writes too where it finds no row, or makes the one it is about.
    for branch in step.branches() {
      match branch.1 {
        Refuse(_) | Skip(_) => ()
        Apply(effects) =>
          for effect in effects {
            match effect {
              Set(c) | SetIfGiven(c) =>
                written.push(((step.entity, c.column), c.value))
              Born(entity~, cells) =>
                for c in cells {
                  written.push(((entity, c.column), c.value))
                }
              // The state is said in so many words; what the application's own code hands over has only
              // its type to tell what it is.
              Moves(column=_, from=_, to=_, or_refuse=_)
              | Remove
              | Rewrite(_) => ()
            }
          }
      }
    }
  })
  for d in self.derived {
    if d.formula.takes() is Some(value) {
      written.push(((d.entity, d.column), value))
    }
  }
  let out : Hidden = { columns: Map([]), }
  // Until nothing is added: one may be written with what is in another.
  let mut size = -1
  while size < out.columns.length() {
    size = out.columns.length()
    for one in written {
      if out.takes_out(one.1) {
        out.columns[one.0] = ()
      }
    }
  }
  out
}

///|
/// What the value of the column is made of, told of the row it is computed from; none where it only
/// counts them.
pub fn FormulaPlan::takes(self : FormulaPlan) -> Ast? {
  match self {
    Count => None
    Sum(value) | Latest(value~, by=_) | Earliest(value~, by=_) => Some(value)
    Lookup(path) => Some(Cell(Line, path))
  }
}

///|
/// The entity whose column is at the end of it.
pub fn Path::ends_in(self : Path) -> String {
  match self.hops {
    [.., last] => last.to
    [] => self.from
  }
}

///|
/// Something in it was taken out of personal data, here or before it came into a column, or in what tells
/// whether somebody still counts.
pub fn Hidden::takes_out(self : Hidden, value : Ast) -> Bool {
  let mut out = false
  value.walk(part => {
    match part {
      Apply(OrErased, _) => out = true
      Cell(_, path) | Mine(path) => if self.goes_along(path) { out = true }
      IsLive(who, _) =>
        for layer in who.counted_by_layer() {
          if layer.1.iter().any(t => self.takes_out(t.cond)) ||
            (layer.0.layer is Some(l) && self.goes_along(l.through)) {
            out = true
          }
        }
      _ => ()
    }
  })
  out
}

///|
/// The column at the end of it is such a one, or a reference on the way: which row it leads to tells as much.
fn Hidden::goes_along(self : Hidden, path : Path) -> Bool {
  let mut entity = path.from
  for hop in path.hops {
    if self.columns.contains((entity, hop.via)) {
      return true
    }
    entity = hop.to
  }
  self.columns.contains((entity, path.column))
}

///|
fn TypePlan::hidden(self : TypePlan) -> Bool {
  self.any_personal() || self.secret()
}

///|
pub fn Hidden::column(
  self : Hidden,
  entity : String,
  column : ColumnPlan,
) -> Bool {
  column.ty.hidden() || self.columns.contains((entity, column.name))
}

///|
/// The same of one thing that is sent to the other side.
pub fn Hidden::sent(self : Hidden, one : SentPlan) -> Bool {
  one.ty.hidden() || self.takes_out(one.value)
}

///|
/// Whether it is read at each attempt, and not kept with the request: two attempts may differ.
pub fn Hidden::read_anew(self : Hidden, one : SentPlan) -> Bool {
  one.anew is Some(_) || self.sent(one)
}
