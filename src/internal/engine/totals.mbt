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
  guard self.run.engine.index.facts.sources.get(key.entity) is Some(all) else {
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
  // One that is there from now on because of this row has it among its own already.
  let new = []
  for derived in all {
    if stays(derived, was, now) {
      continue
    }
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
          let hosts = self
            .ask(() => self.store.hosts_in(derived, touch.host.id))
            .filter(id => !new.contains(id))
          if self.projects(derived) &&
            self.comes_or_goes(derived, touch.host.id, hosts, by_how_much, by)
            is Some(id) {
            new.push(id)
            continue
          }
          for id in hosts {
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
        // It is not looked for where the row is in no line, or stands in it as before.
        let groups = self.ask(() => {
          self.quietly(() => {
            @derive.lines_moved(derived, ty~, was=view(was), now=view(now), named=key => {
              self.store.group_with(derived, key)
            })
          })
        })
        let left = match was {
          Some(cells) if groups is [_, ..] =>
            self.ask(() => self.store.group_in(derived, cells))
          _ => None
        }
        for of in groups {
          let hosts = self
            .ask(() => self.store.hosts_in(derived, of))
            .filter(id => !new.contains(id))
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
/// Whether the row with this column is there as long as this counts any.
fn Work::projects(self : Work, d : @plan.DerivedPlan) -> Bool {
  self.run.engine.index.facts.projects.get(d.entity) is Some(one) &&
  one.column == d.column
}

///|
/// The first of a group has come, or the last has gone: with it comes or goes the row that stands for them. Gives
/// back its id where it has done either. That causes no rule, so nothing is put into the queue. It has the same id
/// each time, for its key tells it: where it goes and comes again in one dispatch, it has only changed.
async fn Work::comes_or_goes(
  self : Work,
  d : @plan.DerivedPlan,
  of : String,
  hosts : Array[String],
  by_how_much : Int64,
  by : Array[@land.Origin],
) -> String? {
  let store = self.store
  let key : @plan.RowKey = { entity: d.entity, id: id_of_group(of), }
  self.ledger.stands_for[key] = (of, self.key_of_stand(d, of))
  match hosts {
    [] => {
      guard by_how_much > 0L else {
        raise @run.Stop::Broken(
          "there is no \{d.entity} for a \{d.source} that goes",
        )
      }
      if self.root.root is Seed {
        let wanted = @hold.Wanted::new()
        self.want_key(wanted, of, Key(Seed, 0))
        self.hold(wanted)
      }
      let cells = self.cells_of_group(d, of, by_how_much)
      let row = match store.base.get(key) {
        Some(Some(was)) => { ..was, cells, }
        _ => {
          store.base[key] = None
          for one in self.run.engine.index.gathers.get(d.entity).unwrap_or([]) {
            if has_none_before(d, one.1) {
              let set = line_of(
                one.1,
                self.ask(() => store.group_with(one.1, cells)),
              )
              if !store.sets.contains(set) {
                store.sets[set] = []
              }
            }
          }
          @plan.Stored::{ key, cells, version: 1, event: self.event, }
        }
      }
      let at = Place::Cell(key, d.column)
      if !self.ledger.totals.contains(at) {
        self.ledger.totals[at] = Int(0L)
      }
      self.puts(key, Some(row))
      self.say_who(key, None, by)
      self.say_who(key, Some(d.column), by)
      self.spread(key, None, Some(cells), by)
      Some(key.id)
    }
    [id] => {
      guard self.ask(() => store.get(key)) is Some(row) && id == key.id else {
        raise @run.Stop::Broken(
          "two \{d.entity} stand for the same \{d.source}",
        )
      }
      guard row.cells.get(d.column) == Some(Int(-by_how_much)) else {
        return None
      }
      self.puts(key, None)
      self.say_who(key, None, by)
      // Should it come again, whatever is computed there begins anew.
      for column, value in row.cells {
        let at = Place::Cell(key, column)
        guard self.derived_at(at) is Some(_) else { continue }
        if !self.ledger.totals.contains(at) {
          self.ledger.totals[at] = value
        }
        self.say_who(key, Some(column), by)
      }
      self.spread(key, Some(row.cells), None, by)
      Some(id)
    }
    _ =>
      raise @run.Stop::Broken("two \{d.entity} stand for the same \{d.source}")
  }
}

///|
/// What the row that stands for a group begins with.
async fn Work::cells_of_group(
  self : Work,
  d : @plan.DerivedPlan,
  of : String,
  many : Int64,
) -> @plan.Cells {
  let key = self.key_of_stand(d, of)
  let cells : @plan.Cells = Map([])
  for column in self.entity(d.entity).columns {
    if column.name == d.column {
      cells[column.name] = Int(many)
    } else if key.get(column.name) is Some(value) {
      cells[column.name] = value
    } else if self.of_none(d.entity, column.name) is Some(value) {
      cells[column.name] = value
    }
  }
  cells
}

///|
/// The key of the row that stands for a group: what all of these have in common.
fn Work::key_of_stand(
  self : Work,
  d : @plan.DerivedPlan,
  of : String,
) -> @plan.Cells raise @run.Stop {
  guard d.by is Alike(pairs) &&
    self.store.alike.get(line_of(d, of)) is Some(have) else {
    raise Broken("\{d.entity}.\{d.column} has no such group")
  }
  let out : @plan.Cells = Map([])
  for pair in pairs {
    out[pair.1] = have.get(pair.0).unwrap_or(Null)
  }
  out
}

///|
/// The id of the row that stands for a group. It is told by the key alone, so whoever makes it makes the same one.
fn id_of_group(of : String) -> String {
  @digest.sha256_hex("row of \{of}")[:32].to_owned()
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
    // How many there are it was made with.
    guard !self.projects(derived) else { continue }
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
      host.cells.get(derived.column) is Some(before) &&
      before != value {
      // Where the rules of a layer are put together none may have found any of these: they were made beside it.
      let at = Place::Cell(key, derived.column)
      if by is [] && !self.ledger.totals.contains(at) {
        self.ledger.totals[at] = before
      }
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
  self.ask(() => self.quietly(() => self.taken_from_line(derived, ty~, of)))
}

///|
/// What the column of the host of this group is, as its line stands now.
fn Work::taken_from_line(
  self : Work,
  derived : @plan.DerivedPlan,
  ty~ : @plan.TypePlan,
  of : String,
) -> @plan.Value raise @eval.Short {
  let rows : Array[(String, &@eval.View)] = []
  for source in self.first_in_line(derived, of) {
    let line = At::Row({ entity: derived.source, id: source, })
    rows.push((source, self.eyes(line~)))
  }
  match @derive.pick(derived, ty~, rows) {
    Some((value, _)) => value
    None => Null
  }
}

///|
/// All of these rows are about to be written, and it is no rule whose turn it is that writes them: so nobody has
/// foreseen it. What is told anew from them is read for all of them at once. It is told on a side where they are all
/// written already, and nothing of it counts: each is told in its turn when it is written.
async fn Work::spread_ahead(
  self : Work,
  all : Array[(@plan.RowKey, @plan.Stored, @plan.Cells)],
) -> Unit {
  guard all.length() > 1 else { return }
  let then = self.fork(self.store.now.copy())
  for one in all {
    let (key, row, cells) = one
    then.puts(key, Some({ ..row, cells, }))
  }
  then.read_ahead(all, one => {
    then.goes_up(one.0, Some(one.1.cells), Some(one.2))
  })
}

///|
/// Goes over whatever is told anew where this row was that and is this. What another may still change is left
/// alone: a total and what stands in a line are read once their host is held.
fn Work::goes_up(
  self : Work,
  key : @plan.RowKey,
  was : @plan.Cells?,
  now : @plan.Cells?,
) -> Unit raise @eval.Short {
  guard self.facts().sources.get(key.entity) is Some(all) else { return }
  let view = (cells : @plan.Cells?) => {
    match cells {
      Some(cells) => {
        let eyes : &@eval.View = self.eyes(line=Kept(key, cells))
        Some(eyes)
      }
      None => None
    }
  }
  let is_held = (host : @plan.RowKey) => {
    self.dry is Some(_) ||
    (self.run.held.row(host) is Some(has) && has.at_least(Change))
  }
  each_as_far(all, derived => {
    guard !stays(derived, was, now) &&
      self.program().entity(derived.entity) is Some(plan) &&
      plan.column(derived.column) is Some({ ty, .. }) else {
      return
    }
    let named = (key : @plan.Cells) => self.store.group_with(derived, key)
    match derived.formula {
      Count | Sum(_) => {
        let groups = match (was, now) {
          // Whether a new one counts may go by its id, which it has only when it comes.
          (None, Some(cells)) if key.id == "" =>
            match self.store.group_in(derived, cells) {
              Some(of) => [of]
              None => []
            }
          _ =>
            @derive.touched(
              derived,
              ty~,
              key,
              was=view(was),
              now=view(now),
              named~,
              _ => None,
            ).map(touch => touch.host.id)
        }
        each_as_far(groups, of => {
          let hosts = self.store.hosts_in(derived, of)
          if hosts is [] {
            self.stands_anew(derived, of)
          }
          each_as_far(hosts, id => {
            let host = @plan.RowKey::{ entity: derived.entity, id, }
            if is_held(host) {
              ignore(self.store.get(host))
            }
          })
        })
      }
      Latest(..) | Earliest(..) =>
        each_as_far(
          @derive.lines_moved(
            derived,
            ty~,
            was=view(was),
            now=view(now),
            named~,
          ),
          of => {
            let hosts = self.store
              .hosts_in(derived, of)
              .map(id => @plan.RowKey::{ entity: derived.entity, id, })
              .filter(is_held)
            each_as_far([true, false], line => {
              if line && hosts is [_, ..] {
                ignore(self.taken_from_line(derived, ty~, of))
              } else if !line {
                each_as_far(hosts, host => ignore(self.store.get(host)))
              }
            })
          },
        )
      Lookup(_) => ()
    }
  })
}

///|
/// Reads what the row that stands for this group begins with, where it is only now that there is one.
fn Work::stands_anew(
  self : Work,
  d : @plan.DerivedPlan,
  of : String,
) -> Unit raise @eval.Short {
  guard self.store.alike.get(line_of(d, of)) is Some(cells) else { return }
  each_as_far(self.lines_begun(d, cells).keys().collect(), at => {
    let one = self.program().derived[at.0]
    if one.formula is (Latest(..) | Earliest(..)) {
      ignore(self.first_in_line(one, at.1))
    } else {
      ignore(self.store.children(line_of(one, at.1)))
    }
  })
}

///|
/// Nothing of the row has changed that the column goes by, so it is what it was.
fn stays(
  derived : @plan.DerivedPlan,
  was : @plan.Cells?,
  now : @plan.Cells?,
) -> Bool {
  was is Some(was) &&
  now is Some(now) &&
  derived.own_columns().iter().all(c => was.get(c) == now.get(c))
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
/// A turn is over, or the erasing: the totals that are other than before were written by it.
async fn Work::account(self : Work) -> Unit {
  let ledger = self.ledger
  let totals = ledger.totals.to_array()
  let lines = ledger.lines.to_array()
  ledger.totals.clear()
  ledger.lines.clear()
  for one in totals {
    guard one.0 is Cell(row, column) else { continue }
    let now = self.ask(() => self.store.get(row))
    if self.derived_at(one.0) is Some(d) && self.projects(d) {
      let before = one.1 is Int(n) && n > 0L
      let there = now is Some(_)
      // Several may bring it about, or keep it there: whoever is first, it comes to the same.
      if before != there {
        ledger.put(There(row), Adds)
        if self.program().key_of_group(d) is Some(nth) &&
          ledger.stands_for.get(row) is Some((name, _)) {
          ledger.put(Key(row.entity, nth, name), Adds)
        }
        ledger.put(one.0, Adds, grows=true)
        continue
      }
    }
    guard now is Some(now) &&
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
  guard ledger.turn is Some(turn) else { return }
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
