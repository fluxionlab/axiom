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
    (Record(record), One(given)) =>
      for item in record.items {
        if given.get(item.name) is Some(v) {
          blobs_in(item.ty, v, out)
        }
      }
    _ => ()
  }
}

///|
/// A large object some row points at anew is there, and not being taken away, and stays so until this
/// transaction is over.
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
      "SELECT \"key\" FROM \{blob} WHERE \"key\" IN (\{part.0}) AND \"taken\" = 0\{shared}",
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
  self.change_kernel(
    Blob,
    "\"ask_at\" = \{self.whole(1)}",
    [Int(now)],
    "key",
    let_go.keys().collect(),
  )
  !let_go.is_empty()
}

///|
/// What of an `Env` large objects need.
priv struct Keeping {
  cap : @kernel.Cap
  driver : &@driver.DatabaseDriver
  blobs : &@run.BlobStore?
  clock : () -> Int64
}

///|
/// How long one may be there that no row points at, in milliseconds: longer than anybody takes to
/// fill in a form.
const Day : Int64 = 86400000L

///|
/// After this long a store that has failed is asked again, in milliseconds.
const Soon : Int64 = 60000L

///|
/// How many are looked at in one round.
const AtOnce : Int32 = 50

///|
/// A transaction of its own.
async fn[T] Tables::alone(
  self : Tables,
  keeping : Keeping,
  f : async (Writer) -> T,
) -> T raise @run.Stop {
  @driver.with_transaction(keeping.cap, keeping.driver, tx => {
    f({ tables: self, tx, })
  }) catch {
    @run.Stop::Refused(why, at~, about~) => raise Refused(why, at~, about~)
    @run.Stop::Again(why) => raise Again(why)
    @run.Stop::Broken(why) => raise Broken(why)
    @run.Stop::Outdated => raise Outdated
    // Only beginning and committing are not told by the writer already.
    _ => raise Again("the transaction could not be begun or committed")
  }
}

///|
fn Keeping::store(self : Keeping) -> &@run.BlobStore raise @run.Stop {
  match self.blobs {
    Some(store) => store
    None =>
      raise Broken(
        "the application was opened without a store for large objects",
      )
  }
}

///|
async fn Tables::put_blob(
  self : Tables,
  keeping : Keeping,
  new_id : () -> String,
  by : Owner?,
  media : String,
  body : Bytes,
) -> @plan.Value raise @run.Stop {
  let store = keeping.store()
  let key = new_id()
  let size = body.length().to_int64()
  let now = (keeping.clock)()
  // First of all it is written down, so that whatever comes to be in the store is taken away again.
  self.alone(keeping, async fn(w) {
    let _ = w.add(Blob, [
      ("key", Text(key)),
      ("by_who", maybe(by.map(o => o.kind))),
      ("by_id", maybe(by.map(o => o.id))),
      ("media", Text(media)),
      ("size", Int(size)),
      ("digest", Text(@digest.sha256_hex_of(body))),
      ("made_at", Int(now)),
      ("ask_at", Int(now + Day)),
      ("taken", Int(0L)),
    ])
  })
  store.put(key, body) catch {
    // What the store says may have anything in it.
    _ => raise Again("the store of large objects failed")
  }
  Many([Text(key), Int(size), Text(media)])
}

///|
async fn Writer::blobs_are_his(
  self : Writer,
  by : Owner?,
  keys : Array[String],
) -> Bool raise @run.Stop {
  let asked : Map[String, Unit] = Map([])
  for key in keys {
    asked[key] = ()
  }
  let blob = @names.kernel_table(Blob)
  let mut his = 0
  for part in self.parts(asked.keys().collect(), 3) {
    let (whose, sent) : (String, Array[@driver.SqlValue]) = match by {
      Some(o) =>
        (
          "\"by_who\" = \{self.word(1)} AND \"by_id\" = \{self.word(2)}",
          [Text(o.kind), Text(o.id)],
        )
      // The first two parameters have to stand somewhere.
      None =>
        (
          "\"by_who\" IS NULL AND \{self.word(1)} = \{self.word(2)}",
          [Text(""), Text("")],
        )
    }
    his += self
      .ids(
        "SELECT \"key\" FROM \{blob} WHERE \{whose} AND \"taken\" = 0 AND \"key\" IN (\{part.0})",
        [..sent, ..part.1],
      )
      .length()
  }
  his == asked.length()
}

///|
async fn Tables::blob_body(
  self : Tables,
  keeping : Keeping,
  key : String,
) -> Bytes? raise @run.Stop {
  let there = self.alone(keeping, async fn(w) {
    w.ids(
      "SELECT \"key\" FROM \{@names.kernel_table(Blob)} WHERE \"key\" = \{w.word(1)} AND \"taken\" = 0",
      [Text(key)],
    )
  })
  if there.is_empty() {
    return None
  }
  keeping.store().get(key) catch {
    _ => raise Again("the store of large objects failed")
  }
}

///|
async fn Tables::blob_round(
  self : Tables,
  keeping : Keeping,
  halt : @run.Halt,
) -> @run.Round raise @run.Stop {
  let blob = @names.kernel_table(Blob)
  let now = (keeping.clock)()
  let next_at = self.next_blob(keeping)
  if next_at is None || (next_at is Some(at) && at > now) {
    return { did: 0, more: false, next_at, }
  }
  let due = self.alone(keeping, async fn(w) {
    w.ids(
      "SELECT \"key\" FROM \{blob} WHERE \"ask_at\" <= \{w.whole(1)} ORDER BY \"ask_at\", \"key\" LIMIT \{AtOnce}",
      [Int(now)],
    )
  })
  let mut did = 0
  for key in due {
    if halt.asked() {
      break
    }
    // Whoever makes a row point at it shares its row here, so it is one or the other.
    let take = self.alone(keeping, async fn(w) {
      // A version that is not the current one may not know of the column that has it.
      self.current_in(w.tx)
      w.take_blob(key, now)
    })
    if !take {
      continue
    }
    keeping.store().delete(key) catch {
      _ => {
        self.alone(keeping, async fn(w) {
          let _ = w.execute(
            "UPDATE \{blob} SET \"ask_at\" = \{w.whole(1)} WHERE \"key\" = \{w.word(2)}",
            [Int(now + Soon), Text(key)],
          )
        })
        continue
      }
    }
    self.alone(keeping, async fn(w) {
      let _ = w.execute("DELETE FROM \{blob} WHERE \"key\" = \{w.word(1)}", [
        Text(key),
      ])
    })
    did += 1
  }
  let next_at = self.next_blob(keeping)
  { did, more: next_at is Some(at) && at <= now, next_at, }
}

///|
/// When the first of them is to be looked at.
async fn Tables::next_blob(
  self : Tables,
  keeping : Keeping,
) -> Int64? raise @run.Stop {
  let rows = keeping.driver.query(
    "SELECT MIN(\"ask_at\") FROM \{@names.kernel_table(Blob)}",
    [],
  ) catch {
    err => raise self.stop_of(err)
  }
  match rows {
    [row] if row.get_at(0) is Some(Int(at)) => Some(at)
    _ => None
  }
}

///|
/// Whether it is to be deleted: marked so already, or marked now since nothing points at it.
async fn Writer::take_blob(
  self : Writer,
  key : String,
  now : Int64,
) -> Bool raise @run.Stop {
  let blob = @names.kernel_table(Blob)
  let lock = match self.tables.dialect {
    Postgres => " FOR UPDATE"
    Sqlite => ""
  }
  let rows = self.query(
    "SELECT \"taken\" FROM \{blob} WHERE \"key\" = \{self.word(1)} AND \"ask_at\" <= \{self.whole(2)}\{lock}",
    [Text(key), Int(now)],
  )
  guard rows is [row] else { return false }
  if row.get_at(0) is Some(Int(1L)) {
    return true
  }
  let set = match self.points_at_blob(key) {
    // It is asked again when the row lets go of it.
    Some(InRow) => "\"ask_at\" = NULL"
    // Nobody says when a request, or what was received, is over.
    Some(UnderWay) => "\"ask_at\" = \{now + Day}"
    None => "\"taken\" = 1"
  }
  let _ = self.execute(
    "UPDATE \{blob} SET \{set} WHERE \"key\" = \{self.word(1)}",
    [Text(key)],
  )
  set == "\"taken\" = 1"
}

///|
/// What still points at a large object.
priv enum Holder {
  InRow
  UnderWay
}

///|
/// Whether a row has it, or a request, or something received that may still be done. Nobody can guess
/// a key, so wherever it stands in the text of a column it is this one.
async fn Writer::points_at_blob(
  self : Writer,
  key : String,
) -> Holder? raise @run.Stop {
  let within = (column : String) => {
    match self.tables.dialect {
      Postgres => "strpos(\{column}, \{self.word(1)}) > 0"
      Sqlite => "instr(\{column}, \{self.word(1)}) > 0"
    }
  }
  let still = under_way
  let received = @names.kernel_table(Received)
  let open = "(r.\"conclusion\" IS NULL OR r.\"conclusion\" NOT IN ('done', 'closed'))"
  let under_way = [
    "\{@names.kernel_table(Request)} WHERE \{within("\"content\"")} AND \{still}",
    "\{received} r WHERE \{open} AND \{within("r.\"cells\"")}",
    "\{received} r JOIN \{@names.kernel_table(Personal)} p ON p.\"of\" = 'Received' AND p.\"of_id\" = r.\"id\" WHERE \{open} AND \{within("p.\"value\"")}",
  ]
  let places = []
  for t in self.tables.tables {
    for c in t.columns {
      let mut has = false
      c.ty.walk(ty => if ty is Blob { has = true })
      if has {
        places.push(
          "\{@names.table(t.name)} WHERE \{within(@names.column(c.name))}",
        )
      }
    }
  }
  for one in [(places, InRow), (under_way, UnderWay)] {
    for place in one.0 {
      if !self.query("SELECT 1 FROM \{place} LIMIT 1", [Text(key)]).is_empty() {
        return Some(one.1)
      }
    }
  }
  None
}
