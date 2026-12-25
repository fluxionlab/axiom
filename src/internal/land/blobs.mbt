///|
/// The keys of the large objects in a value.
fn blobs_in(
  ty : @plan.TypePlan,
  value : @plan.Value,
  out : Map[String, Unit],
) -> Unit {
  match (ty.bare(), value) {
    (Blob, Many([Text(key), ..])) => out[key] = ()
    (List(t), Many(all)) =>
      for v in all {
        blobs_in(t, v, out)
      }
    (Record(cells), One(given)) =>
      for cell in cells {
        if given.get(cell.0) is Some(v) {
          blobs_in(cell.1, v, out)
        }
      }
    _ => ()
  }
}

///|
/// A large object some row points at anew is there, and stays there until this transaction is over.
/// One a row does not point at any more is to be asked about: another row may still have it.
/// Whether any was told of.
async fn Writer::blobs_told(
  self : Writer,
  rows : Array[Turned],
  now : Int64,
) -> Bool raise @run.Stop {
  let anew : Map[String, (String, String)] = Map([])
  let let_go : Map[String, Unit] = Map([])
  for r in rows {
    for c in r.changed {
      let had : Map[String, Unit] = Map([])
      let has : Map[String, Unit] = Map([])
      if r.was is Some(was) {
        blobs_in(c.ty, was[c.name], had)
      }
      if r.now is Some(cells) {
        blobs_in(c.ty, cells[c.name], has)
      }
      for key, _ in has {
        if !had.contains(key) {
          anew[key] = (r.key.entity, c.name)
        }
      }
      for key, _ in had {
        if !has.contains(key) {
          let_go[key] = ()
        }
      }
    }
  }
  if anew.is_empty() && let_go.is_empty() {
    return false
  }
  let blob = @names.kernel_table(Blob)
  let shared = match self.tables.dialect {
    Postgres => " ORDER BY \"key\" FOR KEY SHARE"
    Sqlite => ""
  }
  let there : Map[String, Unit] = Map([])
  for part in self.parts(anew.keys().collect(), 1) {
    let found = self.ids(
      "SELECT \"key\" FROM \{blob} WHERE \"key\" IN (\{part.0})\{shared}",
      part.1,
    )
    for key in found {
      there[key] = ()
    }
  }
  for key, at in anew {
    if !there.contains(key) {
      raise not_found(at.0, at.1)
    }
  }
  let gone = let_go.keys().collect()
  gone.sort()
  for part in self.parts(gone, 2) {
    let _ = self.execute(
      "UPDATE \{blob} SET \"ask_at\" = \{self.whole(1)} WHERE \"key\" IN (\{part.0})",
      [Int(now), ..part.1],
    )
  }
  true
}
