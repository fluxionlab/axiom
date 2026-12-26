///|
/// Takes what is wanted and not held yet: the firsts, then the doors, then the keys, then the rows,
/// each in its one order. A row that is not there is not held; the caller sees that when it reads
/// again.
///
/// What comes after the last of those held is waited for. What comes before it is tried once
/// without waiting; not got, it raises `Again`, and `wanted` is by then part of what `known` gives.
///
/// On SQLite the transaction holds the whole database from its first statement: nothing is locked
/// here, only whether the rows are there is asked. It is written down all the same, as strongly as
/// it was wanted, so that a lock missing from the plan is found on both databases.
///
/// `columns` names what of a row of this entity is to be read with the lock, the id first, and `got`
/// is told of each that is there and held so that nobody else can change it. Such a row is as it is
/// until the end, so it need not be read again when the last lock is there.
pub async fn take(
  env : @run.Env,
  held : Held,
  wanted : Wanted,
  columns? : (String) -> String,
  got? : (String, @driver.SqlRow) -> Unit raise @run.Stop,
) -> Unit raise @run.Stop {
  held.asked.also(wanted)
  let left_out = (spot : @plan.Spot) => {
    env.probe is Some(probe) && (probe.leaves_out)(spot)
  }
  let rows = []
  for row, spots in wanted.rows {
    let mut strength : @plan.Strength? = None
    let places = []
    for spot, one in spots {
      if left_out(spot) {
        continue
      }
      places.push(spot)
      strength = match strength {
        Some(before) => Some(before.stronger(one))
        None => Some(one)
      }
    }
    if strength is Some(strength) &&
      !(held.rows.get(row) is Some(have) && have.at_least(strength)) {
      rows.push((row, strength, places))
    }
  }
  rows.sort_by((a, b) => {
    if a.0.before(b.0) {
      -1
    } else if b.0.before(a.0) {
      1
    } else {
      0
    }
  })
  let postgres = held.tx.dialect() is Postgres
  if postgres && held.schema is None {
    let found = ask(held, "the schema", "SELECT current_schema()", [])
    guard found is [row] && row.get_at(0) is Some(Text(schema)) else {
      raise Broken("the session has no schema")
    }
    held.schema = Some(schema)
  }
  take_keys(env, held, wanted.firsts, n => First(n), left_out)
  if postgres {
    take_doors(env, held, rows, left_out)
  }
  take_keys(env, held, wanted.keys, n => Key(n), left_out)
  if env.probe is None {
    take_rows(held, rows, postgres, columns, got)
    return
  }
  for one in rows {
    let (row, strength, places) = one
    passes(env, BeforeRow(row, strength, places))
    let place : Place = Row(row)
    let lock = if postgres {
      lock_of(strength) + (if held.may_wait(place) { "" } else { " NOWAIT" })
    } else {
      ""
    }
    let sql = "SELECT \{@names.column("id")} FROM \{@names.table(row.entity)} WHERE \{@names.column("id")} = \{held.tx.dialect().placeholder(1)}\{lock}"
    let found = ask(held, "the row \{row.entity} \{row.id}", sql, [Text(row.id)])
    if found is [] {
      held.missed[row] = ()
      continue
    }
    held.missed.remove(row)
    held.rows[row] = strength
    held.reach(place)
    held.taken.push(Row(row, strength, places))
    passes(env, AfterRow(row, strength, places))
  }
}

///|
/// The same with one statement for all of one entity, however strongly each of them is wanted. It goes
/// from one to the next in the order of `rows`, and locks each before it comes to the one after it.
///
/// A thousand go together, and what is left in the next statement: a statement is given 65535 values at
/// most on PostgreSQL. So it is one more for every further thousand rows of an entity; one more for
/// every further thousand doors, of which a row has two at most; and one for every further thousand keys.
async fn take_rows(
  held : Held,
  rows : Array[(@plan.RowKey, @plan.Strength, Array[@plan.Spot])],
  postgres : Bool,
  columns : ((String) -> String)?,
  got : ((String, @driver.SqlRow) -> Unit raise @run.Stop)?,
) -> Unit raise @run.Stop {
  let mut from = 0
  while from < rows.length() {
    let entity = rows[from].0.entity
    let mut to = from + 1
    while to < rows.length() && to - from < 1000 && rows[to].0.entity == entity {
      to += 1
    }
    let some = rows[from:to].to_owned()
    from = to
    let there : Map[String, Unit] = Map([])
    let what = "one of \{some.length()} rows of \{entity}"
    if postgres {
      // Under the weakest lock another may change all but the key, and what is read with it may be old.
      let read : Map[String, Unit] = Map([])
      let mut wanted = "t.\{@names.column("id")}"
      if columns is Some(columns) {
        for one in some {
          if !(one.1 is KeyShare) {
            read[one.0.id] = ()
          }
        }
        if !read.is_empty() {
          wanted = columns(entity)
        }
      }
      let (sql, values) = locking(held, entity, some, wanted)
      for row in ask(held, what, sql, values) {
        guard row.get_at(0) is Some(Text(id)) else { continue }
        there[id] = ()
        if read.contains(id) && got is Some(got) {
          got(entity, row)
        }
      }
    } else {
      let id = @names.column("id")
      let marks = some
        .mapi((i, _) => held.tx.dialect().placeholder(i + 1))
        .join(", ")
      let sql = "SELECT \{id} FROM \{@names.table(entity)} WHERE \{id} IN (\{marks})"
      for row in ask(held, what, sql, some.map(x => Text(x.0.id))) {
        if row.get_at(0) is Some(Text(id)) {
          there[id] = ()
        }
      }
    }
    for one in some {
      let (row, strength, places) = one
      if !there.contains(row.id) {
        held.missed[row] = ()
        continue
      }
      held.missed.remove(row)
      held.rows[row] = strength
      held.reach(Row(row))
      held.taken.push(Row(row, strength, places))
    }
  }
}

///|
/// The statement that locks these rows of one entity, and what it is given. A statement has one lock for
/// all it finds, so there is a query for each kind that occurs, and each row goes through its own. What a
/// `LATERAL` is asked for is done row by row in the order of the values: it cannot be joined another way.
fn locking(
  held : Held,
  entity : String,
  rows : Array[(@plan.RowKey, @plan.Strength, Array[@plan.Spot])],
  what : String,
) -> (String, Array[@driver.SqlValue]) {
  let kinds : Map[Int32, String] = Map([])
  let values : Array[@driver.SqlValue] = []
  let numbers = rows.map(one => {
    let (row, strength, _) = one
    let waits = held.may_wait(Row(row))
    let number = strength_number(strength) * 2 + (if waits { 0 } else { 1 })
    kinds[number] = lock_of(strength) + (if waits { "" } else { " NOWAIT" })
    number
  })
  let one_kind = kinds.length() == 1
  let lines = rows.mapi((i, one) => {
    values.push(Text(one.0.id))
    let id = "$\{values.length()}::text"
    if one_kind {
      "(\{id})"
    } else {
      values.push(Int(numbers[i].to_int64()))
      "(\{id}, $\{values.length()}::int)"
    }
  })
  // The same text whatever row comes first.
  let numbered = kinds.to_array()
  numbered.sort_by((a, b) => a.0.compare(b.0))
  let queries = numbered.map(kind => {
    let (number, lock) = kind
    let of_kind = if one_kind { "" } else { " AND w.how = \{number}" }
    "SELECT * FROM (SELECT \{what} FROM \{@names.table(entity)} t WHERE t.\{@names.column("id")} = w.id\{of_kind}\{lock}) l\{number}"
  })
  let names = if one_kind { "id" } else { "id, how" }
  (
    "SELECT x.* FROM (VALUES \{lines.join(", ")}) w(\{names}) CROSS JOIN LATERAL (\{queries.join(" UNION ALL ")}) x",
    values,
  )
}

///|
fn strength_number(strength : @plan.Strength) -> Int32 {
  match strength {
    KeyShare => 0
    Share => 1
    Change => 2
    Strong => 3
  }
}

///|
fn lock_of(strength : @plan.Strength) -> String {
  match strength {
    KeyShare => " FOR KEY SHARE"
    Share => " FOR SHARE"
    Change => " FOR NO KEY UPDATE"
    Strong => " FOR UPDATE"
  }
}

///|
fn Held::may_wait(self : Held, place : Place) -> Bool {
  match self.top {
    Some(top) => top.before(place)
    None => true
  }
}

///|
fn Held::reach(self : Held, place : Place) -> Unit {
  if self.may_wait(place) {
    self.top = Some(place)
  }
}

///|
async fn take_keys(
  env : @run.Env,
  held : Held,
  names : Map[String, Map[@plan.Spot, Unit]],
  place : (Int64) -> Place,
  left_out : (@plan.Spot) -> Bool,
) -> Unit raise @run.Stop {
  let wanted = []
  for name, spots in names {
    let number = number_of(held.where_(), name)
    let places = spots.keys().filter(s => !left_out(s)).collect()
    if !held.keys.contains(number) && places is [_, ..] {
      wanted.push((number, name, places))
    }
  }
  wanted.sort_by((a, b) => a.0.compare(b.0))
  if env.probe is None && held.tx.dialect() is Postgres && wanted is [_, _, ..] {
    // Those that are tried come first: what is held already is after them.
    let waits = (one : (Int64, String, Array[@plan.Spot])) => {
      held.may_wait(place(one.0))
    }
    let all = [
      ..wanted.filter(w => !waits(w)).map(w => (w, false)),
      ..wanted.filter(waits).map(w => (w, true)),
    ]
    for some in all.chunks(1000) {
      let values : Array[@driver.SqlValue] = []
      let marks = some
        .map(w => {
          values.push(Int(w.0.0))
          values.push(Bool(w.1))
          let n = values.length()
          "($\{n - 1}::bigint, $\{n}::bool)"
        })
        .join(", ")
      several(
        held,
        "one of \{some.length()} keys",
        waited_or_tried("", "k"),
        "(VALUES \{marks}) v(k, waits)",
        values,
      )
      for one in some {
        let (number, name, places) = one.0
        held.keys[number] = ()
        held.reach(place(number))
        held.taken.push(Key(name, places))
      }
    }
    return
  }
  for one in wanted {
    let (number, name, places) = one
    if held.keys.contains(number) {
      continue
    }
    passes(env, BeforeKey(name, places))
    if held.tx.dialect() is Postgres {
      advisory(held, place(number), "the key \{name}", "", "$1::bigint", [
        Int(number),
      ])
    }
    held.keys[number] = ()
    held.reach(place(number))
    held.taken.push(Key(name, places))
    passes(env, AfterKey(name, places))
  }
}

///|
/// Whoever wants a weak lock passes the door together with others like him, whoever wants a strong
/// one alone. Without it the weak ones who come later join those who are there already, and the
/// strong one waits for ever.
///
/// Doors with one number are one door, passed alone if any of them is: sorting is not enough, two
/// dispatches would take it in different ways one after the other.
async fn take_doors(
  env : @run.Env,
  held : Held,
  rows : Array[(@plan.RowKey, @plan.Strength, Array[@plan.Spot])],
  left_out : (@plan.Spot) -> Bool,
) -> Unit raise @run.Stop {
  let wanted : Map[(Int32, Int32), (Bool, @plan.RowKey)] = Map([])
  for one in rows {
    let (row, strength, _) = one
    guard env.program.doors.iter().find_first(d => d.entity == row.entity)
      is Some(plan) &&
      !left_out(Doors(row.entity)) else {
      continue
    }
    let through = (which : String, alone : Bool) => {
      let door = (
        small_number("\{held.where_()} \{which} \{row.entity}"),
        small_number(row.id),
      )
      let before = wanted.get(door) is Some((true, _))
      wanted[door] = (alone || before, row)
    }
    if plan.key && strength is (KeyShare | Strong) {
      through("key", strength is Strong)
    }
    if plan.share && !(strength is KeyShare) {
      through("share", !(strength is Share))
    }
  }
  let doors = wanted
    .to_array()
    .filter(d => {
      match held.doors.get(d.0) {
        Some(alone) => d.1.0 && !alone
        None => true
      }
    })
  doors.sort_by((a, b) => a.0.compare(b.0))
  if env.probe is None {
    // As with the keys, those that are tried come first.
    let waits = (d : ((Int32, Int32), (Bool, @plan.RowKey))) => {
      held.may_wait(Door(d.0.0, d.0.1))
    }
    let all = [
      ..doors.filter(d => !waits(d)).map(d => (d, false)),
      ..doors.filter(waits).map(d => (d, true)),
    ]
    for some in all.chunks(1000) {
      let values : Array[@driver.SqlValue] = []
      let marks = some
        .map(one => {
          let (d, waits) = one
          values.push(Int(d.0.0.to_int64()))
          values.push(Int(d.0.1.to_int64()))
          values.push(Bool(d.1.0))
          values.push(Bool(waits))
          let n = values.length()
          "($\{n - 3}::int, $\{n - 2}::int, $\{n - 1}::bool, $\{n}::bool)"
        })
        .join(", ")
      several(
        held,
        "one of \{some.length()} doors",
        "CASE WHEN alone THEN \{waited_or_tried("", "a, b")} ELSE \{waited_or_tried("_shared", "a, b")} END",
        "(VALUES \{marks}) v(a, b, alone, waits)",
        values,
      )
      for one in some {
        let (d, _) = one
        held.doors[d.0] = d.1.0
        held.reach(Door(d.0.0, d.0.1))
      }
    }
    return
  }
  for one in doors {
    let ((which, number), (alone, row)) = one
    passes(env, BeforeDoor(row))
    advisory(
      held,
      Door(which, number),
      "the door of \{row.entity} \{row.id}",
      if alone {
        ""
      } else {
        "_shared"
      },
      "$1::int, $2::int",
      [Int(which.to_int64()), Int(number.to_int64())],
    )
    held.doors[(which, number)] = alone
    held.reach(Door(which, number))
    passes(env, AfterDoor(row))
  }
}

///|
/// Takes the lock of this number: waits for it where the line says so, and else tries it once. True where it is had.
fn waited_or_tried(shared : String, number : String) -> String {
  "CASE WHEN waits THEN pg_advisory_xact_lock\{shared}(\{number}) IS NOT NULL ELSE pg_try_advisory_xact_lock\{shared}(\{number}) END"
}

///|
/// Many of them with one statement, in this order: those tried once, as they come before one that is held already,
/// and those waited for. Where one that was tried is not had the others are waited for all the same, and in the
/// one order, before it is told.
async fn several(
  held : Held,
  what : String,
  lock : String,
  among : String,
  values : Array[@driver.SqlValue],
) -> Unit raise @run.Stop {
  let got = ask(held, what, "SELECT \{lock} FROM \{among}", values)
  guard got.iter().all(row => row.get_at(0) is Some(Bool(true))) else {
    raise Again("\{what} is held by another")
  }
}

///|
async fn advisory(
  held : Held,
  place : Place,
  what : String,
  shared : String,
  number : String,
  values : Array[@driver.SqlValue],
) -> Unit raise @run.Stop {
  if held.may_wait(place) {
    ignore(
      ask(
        held,
        what,
        "SELECT pg_advisory_xact_lock\{shared}(\{number})",
        values,
      ),
    )
    return
  }
  let got = ask(
    held,
    what,
    "SELECT pg_try_advisory_xact_lock\{shared}(\{number})",
    values,
  )
  guard got is [row] && row.get_at(0) is Some(Bool(true)) else {
    raise Again("\{what} is held by another")
  }
}

///|
async fn ask(
  held : Held,
  what : String,
  sql : String,
  values : Array[@driver.SqlValue],
) -> Array[@driver.SqlRow] raise @run.Stop {
  held.tx.query(sql, values) catch {
    RetryableConflict(sqlstate=Some("55P03"), ..) =>
      raise Again("\{what} is held by another")
    error => raise @run.stop_of(error)
  }
}

///|
/// Tells the test beside it, if there is one, where the dispatch stands.
async fn passes(env : @run.Env, point : @run.Point) -> Unit raise @run.Stop {
  guard env.probe is Some(probe) else { return }
  (probe.at)(point) catch {
    error => raise @run.Stop::from(error, at="the test beside the dispatch")
  }
}
