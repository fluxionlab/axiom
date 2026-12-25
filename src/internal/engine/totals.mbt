///|
/// A row has changed, or come, or gone: the columns computed from it follow at once, so that no rule
/// ever sees one that is out of date, and what is landed is what they saw.
async fn Work::spread(
  self : Work,
  key : @plan.RowKey,
  was : @plan.Cells?,
  now : @plan.Cells?,
  by : @land.Origin,
) -> Unit {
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
    guard self.program().entities
      .iter()
      .find_first(e => e.name == derived.entity)
      .bind(e => e.column(derived.column))
      is Some({ ty, .. }) else {
      raise @run.Stop::Broken("there is no \{derived.entity}.\{derived.column}")
    }
    match derived.formula {
      Count | Sum(_) => {
        let touches = self.ask(() => {
          self.quietly(() => {
            @derive.touched(derived, ty~, key, was=view(was), now=view(now), _ => {
              None
            })
          })
        })
        for touch in touches {
          guard touch.becomes is Add(Int(by_how_much)) &&
            self.ask(() => self.store.get(touch.host)) is Some(host) else {
            continue
          }
          guard host.cells.get(touch.column) is Some(Int(n)) else {
            raise @run.Stop::Broken(
              "\{derived.entity}.\{derived.column} is not a number",
            )
          }
          let sum = n + by_how_much
          if (n >= 0L) == (by_how_much >= 0L) && (sum >= 0L) != (n >= 0L) {
            raise @run.Stop::Broken(
              "\{derived.entity}.\{derived.column} has grown too large",
            )
          }
          self.comes_to(host, touch.column, Int(sum), by)
        }
      }
      Latest(..) | Earliest(..) => {
        let hosts = []
        for cells in [was, now] {
          if cells is Some(cells) &&
            cells.get(derived.by) is Some(Text(host)) &&
            !hosts.contains(host) {
            hosts.push(host)
          }
        }
        for id in hosts {
          // All rows it could be taken from are read: which one is the last now cannot be told
          // from the change alone. They are held by the lock of the host.
          let value = self.ask(() => {
            self.quietly(() => {
              let rows : Array[(String, &@eval.View)] = []
              for
                source in self.store.children({
                  entity: derived.source,
                  column: derived.by,
                  of: id,
                }) {
                let line = At::Row({ entity: derived.source, id: source, })
                rows.push((source, self.eyes(line~)))
              }
              match @derive.pick(derived, ty~, rows) {
                Some((value, _)) => value
                None => Null
              }
            })
          })
          if self.ask(() => self.store.get({ entity: derived.entity, id, }))
            is Some(host) {
            self.comes_to(host, derived.column, value, by)
          }
        }
      }
      Lookup(_) => ()
    }
  }
}

///|
async fn Work::comes_to(
  self : Work,
  host : @plan.Stored,
  column : String,
  value : @plan.Value,
  by : @land.Origin,
) -> Unit {
  guard host.cells.get(column) != Some(value) else { return }
  if self.root.root is Seed {
    let wanted = @hold.Wanted::new()
    self.want(wanted, host.key, Change, Row(Seed, 0))
    self.hold(wanted)
  }
  let cells = host.cells.copy()
  cells[column] = value
  self.write(host.key, host, cells, by)
}
