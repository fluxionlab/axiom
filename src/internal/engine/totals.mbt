///|
/// A row has changed, or come, or gone: the columns computed from it follow at once, so that no rule
/// ever sees one that is out of date, and what is landed is what they saw.
async fn Work::spread(
  self : Work,
  key : @plan.RowKey,
  was : @plan.Cells?,
  now : @plan.Cells?,
  by : Array[@land.Origin],
) -> Unit {
  self.comes_among(key, was, now)
  if was is None && now is Some(_) {
    self.gathers(key, by)
  }
  guard self.run.engine.index.sources.get(key.entity) is Some(all) else {
    return
  }
  let view = (cells : @plan.Cells?) => {
    match cells {
      Some(cells) => {
        let eyes : &@eval.View = self.eyes(line=Kept(key, cells))
        Some(eyes)
      }
      None => None
    }
  }
  for derived in all {
    let ty = self.ty_of(derived)
    match derived.formula {
      Count | Sum(_) => {
        let touches = self.ask(() => {
          self.quietly(() => {
            @derive.touched(
              derived,
              ty~,
              key,
              was=view(was),
              now=view(now),
              named=key => self.store.group_with(derived, key),
              _ => None,
            )
          })
        })
        for touch in touches {
          guard touch.becomes is Add(Int(by_how_much)) else { continue }
          for id in self.ask(() => self.store.hosts_in(derived, touch.host.id)) {
            guard self.ask(() => self.store.get({ ..touch.host, id, }))
              is Some(host) else {
              continue
            }
            guard host.cells.get(touch.column) is Some(Int(n)) else {
              raise @run.Stop::Broken(
                "\{derived.entity}.\{derived.column} is not a number",
              )
            }
            guard plus(n, by_how_much) is Some(sum) else {
              raise @run.Stop::Broken(too_large(derived))
            }
            self.comes_to(host, touch.column, Int(sum), by)
          }
        }
      }
      Latest(..) | Earliest(..) => {
        // Where nothing of the row has changed that it goes by, it is what it was.
        if was is Some(was) &&
          now is Some(now) &&
          derived.own_columns().iter().all(c => was.get(c) == now.get(c)) {
          continue
        }
        let group = (cells : @plan.Cells?) => {
          match cells {
            Some(cells) => self.ask(() => self.store.group_in(derived, cells))
            None => None
          }
        }
        let (left, come) = (group(was), group(now))
        let groups = []
        for of in [left, come] {
          if of is Some(of) && !groups.contains(of) {
            groups.push(of)
          }
        }
        for of in groups {
          let hosts = self.ask(() => self.store.hosts_in(derived, of))
          guard hosts is [_, ..] else { continue }
          for id in hosts {
            let at = Place::Cell(
              { entity: derived.entity, id, },
              derived.column,
            )
            if !self.ledger.lines.contains((at, key)) {
              self.ledger.lines[(at, key)] = match was {
                Some(cells) if left == Some(of) =>
                  self.unnoted(() => {
                    self.place_in_line(derived, Kept(key, cells))
                  })
                _ => None
              }
            }
          }
          let value = self.first_of(derived, ty, of)
          for id in hosts {
            if self.ask(() => self.store.get({ entity: derived.entity, id, }))
              is Some(host) {
              self.comes_to(host, derived.column, value, by)
            }
          }
        }
      }
      Lookup(_) => ()
    }
  }
}

///|
/// A row has come. What counts for it by its key may have been there before.
async fn Work::gathers(
  self : Work,
  key : @plan.RowKey,
  by : Array[@land.Origin],
) -> Unit {
  guard self.run.engine.index.gathers.get(key.entity) is Some(all) else {
    return
  }
  for one in all {
    let (_, derived) = one
    guard self.ask(() => self.store.group_of(derived, key.id)) is Some(of) else {
      continue
    }
    let ty = self.ty_of(derived)
    let value = match derived.formula {
      Count | Sum(_) =>
        self.ask(() => {
          self.quietly(() => {
            let mut sum = 0L
            for id in self.store.children(line_of(derived, of)) {
              let source : @plan.RowKey = { entity: derived.source, id, }
              // One that counts for itself has its turn like all others, as soon as this is done.
              guard source != key else { continue }
              for
                touch in @derive.touched(
                  derived,
                  ty~,
                  source,
                  was=None,
                  now=Some(self.eyes(line=Row(source))),
                  named=key => self.store.group_with(derived, key),
                  _ => None,
                ) {
                if touch.becomes is Add(Int(n)) {
                  guard plus(sum, n) is Some(more) else {
                    raise Wrong(too_large(derived))
                  }
                  sum = more
                }
              }
            }
            @plan.Value::Int(sum)
          })
        })
      _ => self.first_of(derived, ty, of)
    }
    // It is born with that: nobody has written it since.
    if self.ask(() => self.store.get(key)) is Some(host) &&
      host.cells.get(derived.column) != Some(value) {
      let cells = host.cells.copy()
      cells[derived.column] = value
      self.write(key, host, cells, by)
    }
  }
}

///|
/// What a column has that is taken from the first of these rows. All it could be taken from are read: which one it is
/// now cannot be told from a change alone. They are held by the lock of the host.
async fn Work::first_of(
  self : Work,
  derived : @plan.DerivedPlan,
  ty : @plan.TypePlan,
  of : String,
) -> @plan.Value {
  self.ask(() => {
    self.quietly(() => {
      let rows : Array[(String, &@eval.View)] = []
      for source in self.first_in_line(derived, of) {
        let line = At::Row({ entity: derived.source, id: source, })
        rows.push((source, self.eyes(line~)))
      }
      match @derive.pick(derived, ty~, rows) {
        Some((value, _)) => value
        None => Null
      }
    })
  })
}

///|
fn Work::ty_of(
  self : Work,
  d : @plan.DerivedPlan,
) -> @plan.TypePlan raise @run.Stop {
  guard self.program().entities
    .iter()
    .find_first(e => e.name == d.entity)
    .bind(e => e.column(d.column))
    is Some({ ty, .. }) else {
    raise Broken("there is no \{d.entity}.\{d.column}")
  }
  ty
}

///|
/// None where it is more than a number can be.
fn plus(n : Int64, by_how_much : Int64) -> Int64? {
  let sum = n + by_how_much
  if (n >= 0L) == (by_how_much >= 0L) && (sum >= 0L) != (n >= 0L) {
    None
  } else {
    Some(sum)
  }
}

///|
fn too_large(d : @plan.DerivedPlan) -> String {
  "\{d.entity}.\{d.column} has grown too large"
}

///|
async fn Work::comes_to(
  self : Work,
  host : @plan.Stored,
  column : String,
  value : @plan.Value,
  by : Array[@land.Origin],
) -> Unit {
  guard host.cells.get(column) is Some(before) && before != value else {
    return
  }
  let at = Place::Cell(host.key, column)
  if !self.ledger.totals.contains(at) {
    self.ledger.totals[at] = before
  }
  if self.root.root is Seed {
    let wanted = @hold.Wanted::new()
    self.want(wanted, host.key, Change, Row(Seed, 0))
    self.hold(wanted)
  }
  let cells = host.cells.copy()
  cells[column] = value
  self.write(host.key, host, cells, by)
}

///|
/// A turn is over: the totals that are other than before were written by it.
async fn Work::account(self : Work) -> Unit {
  let ledger = self.ledger
  let totals = ledger.totals.to_array()
  let lines = ledger.lines.to_array()
  ledger.totals.clear()
  ledger.lines.clear()
  guard ledger.turn is Some(turn) else { return }
  for one in totals {
    guard one.0 is Cell(row, column) &&
      self.ask(() => self.store.get(row)) is Some(now) &&
      now.cells.get(column) is Some(value) &&
      value != one.1 else {
      continue
    }
    ledger.put(
      one.0,
      if self.derived_at(one.0) is Some({ formula: Count | Sum(_), .. }) {
        Adds
      } else {
        Worked(value, false)
      },
      grows=true,
    )
  }
  for one in lines {
    let ((at, source), before) = one
    guard self.derived_at(at) is Some(derived) else { continue }
    let now = match self.ask(() => self.store.get(source)) {
      Some(_) => self.unnoted(() => self.place_in_line(derived, Row(source)))
      None => None
    }
    guard now != before else { continue }
    if !turn.wrote.contains(at) {
      turn.wrote[at] = Adds
    }
    turn.still.remove(at)
  }
}
