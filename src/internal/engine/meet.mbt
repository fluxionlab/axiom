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
/// Whether nothing says which of two rows of this dispatch was made first.
fn Work::unsaid(self : Work, a : @plan.RowKey, b : @plan.RowKey) -> Bool {
  guard self.made.get(a) is Some(p) &&
    self.made.get(b) is Some(q) &&
    p.layer == q.layer else {
    return false
  }
  match (p.call, q.call) {
    (Some(p), Some(q)) => !p.is_(q) && p.first(q) is None
    (None, None) => false
    _ => true
  }
}

///|
/// How the rows stand in the line a column is taken from: the order, the row, and the value.
async fn Work::line(
  self : Work,
  d : @plan.DerivedPlan,
  host : String,
) -> Array[(@plan.Value, @plan.RowKey, @plan.Value)] {
  let out = []
  let ids = self.ask(() => self.store.in_line(d, host))
  for id in ids {
    let row : @plan.RowKey = { entity: d.source, id, }
    if self.place_in_line(d, Row(row)) is Some((by, value)) {
      out.push((by, row, value))
    }
  }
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

///|
fn first_ones(
  d : @plan.DerivedPlan,
  rows : Array[(@plan.Value, @plan.RowKey, @plan.Value)],
) -> Array[(@plan.Value, @plan.RowKey, @plan.Value)] {
  rows.filter(x => {
    rows
    .iter()
    .all(y => {
      let c = @eval.compare(y.0, x.0) catch { _ => 0 }
      if d.formula is Latest(..) {
        c <= 0
      } else {
        c >= 0
      }
    })
  })
}

///|
/// Several rows made here stand first, they would give different values, and nobody has said which
/// of them was made first: so nobody can say which is taken.
fn Work::split(
  self : Work,
  d : @plan.DerivedPlan,
  rows : Array[(@plan.Value, @plan.RowKey, @plan.Value)],
) -> Unit raise @run.Stop {
  let by = match d.formula {
    Latest(by~, ..) | Earliest(by~, ..) => by
    _ => return
  }
  // Counted numbers: which of two in no order has got the greater one says nothing.
  let counted = match self.program().limits_of(d.source) {
    Some(limits) => limits.sequences.iter().any(s => asks_line(by, s.0))
    None => false
  }
  for x in first_ones(d, rows) {
    for y in rows {
      guard x.1 != y.1 &&
        (x.0 == y.0 || counted) &&
        x.2 != y.2 &&
        (
          self.unsaid(x.1, y.1) ||
          // Of two the decision has handed over the place in its list would tell, which nobody has
          // written down as an order.
          (
            x.0 == y.0 &&
            self.made.get(x.1) is Some({ call: None, .. }) &&
            self.made.get(y.1) is Some({ call: None, .. })
          )
        ) else {
        continue
      }
      raise Broken(
        "\{d.entity}.\{d.column}: \{x.1.id} and \{y.1.id} are both the \{if d.formula is Latest(..) { "latest" } else { "earliest" }}, made by this dispatch, and differ: nothing says which of the two counts",
      )
    }
  }
}

///|
/// The columns taken from one of several rows, wherever this dispatch has made one of those.
async fn Work::no_ties(self : Work) -> Unit {
  for _, all in self.run.engine.index.sources {
    for d in all {
      guard d.formula is (Latest(..) | Earliest(..)) else { continue }
      let by = match d.formula {
        Latest(by~, ..) | Earliest(by~, ..) => by
        _ => continue
      }
      let hosts : Map[String, Unit] = Map([])
      for row, made in self.made {
        if row.entity == d.source && made.birth.get(d.by) is Some(Text(up)) {
          hosts[up] = ()
        }
      }
      for host, _ in hosts {
        let rows = self.unnoted(() => self.line(d, host))
        // The decision has gone by this column, and has put two rows there that both stand first:
        // most likely it has numbered both as the next one.
        let at = Place::Cell({ entity: d.entity, id: host, }, d.column)
        if self.ledger.bases.iter().any(b => b.at == at) && !self.by_time(d, by) {
          for x in first_ones(d, rows) {
            for y in rows {
              if x.1 != y.1 &&
                x.0 == y.0 &&
                self.made.contains(x.1) &&
                self.made.contains(y.1) {
                raise @run.Stop::Broken(
                  "it went by \{at.text()}, and \{x.1.id} and \{y.1.id}, made because of it, are both the \{if d.formula is Latest(..) { "latest" } else { "earliest" }}",
                )
              }
            }
          }
        }
        self.split(d, rows)
      }
    }
  }
}

///|
/// Whether the order is a moment: all rows of one dispatch are born at the same one.
fn Work::by_time(self : Work, d : @plan.DerivedPlan, by : @plan.Ast) -> Bool {
  let mut out = false
  guard self.program().entity(d.source) is Some(source) else { return false }
  by.walk(x => {
    if x is Cell(Line, { hops: [], column, .. }) &&
      source.column(column) is Some(c) &&
      c.ty.bare() is Time {
      out = true
    }
  })
  out
}

///|
/// Two rows of a set that stand at the same place of its order, made here by two turns in no order:
/// only the ids would tell which comes first, and which has got the lesser one hangs on who was
/// first.
async fn Work::no_equals(
  self : Work,
  entity : String,
  by : Array[(String, Bool)],
  ids : Array[String],
  rule : String,
) -> Unit {
  let made = ids.filter(id => self.made.contains({ entity, id, }))
  for i, a in made {
    for b in made[i + 1:] {
      guard self.unsaid({ entity, id: a, }, { entity, id: b, }) else {
        continue
      }
      let same = self.unnoted(() => {
        self.unwatched(() => {
          self.ask(() => {
            let eyes = self.eyes()
            by
            .iter()
            .all(o => {
              eyes.read(Row({ entity, id: a, }), o.0) ==
              eyes.read(Row({ entity, id: b, }), o.0)
            })
          })
        })
      })
      if same {
        raise @run.Stop::Broken(
          "\{rule} goes through \{a} and \{b} by \{by.map(o => o.0).join(", ")}, where the two are equal; both were made by this dispatch, and nothing says which was made first: add a column to the order that tells them apart, or say which of the two goes first",
        )
      }
    }
  }
}
