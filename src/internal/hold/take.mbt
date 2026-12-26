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
/// The same with one statement for all that stand one after the other, are of one kind, and are wanted
/// as strongly. They are locked in the order they are given back in, which is that of the rows.
async fn take_rows(
  held : Held,
  rows : Array[(@plan.RowKey, @plan.Strength, Array[@plan.Spot])],
  postgres : Bool,
  columns : ((String) -> String)?,
  got : ((String, @driver.SqlRow) -> Unit raise @run.Stop)?,
) -> Unit raise @run.Stop {
  let mut from = 0
  while from < rows.length() {
    let (first, strength, _) = rows[from]
    let waits = held.may_wait(Row(first))
    let mut to = from + 1
    while to < rows.length() &&
          to - from < 1000 &&
          rows[to].0.entity == first.entity &&
          rows[to].1 == strength &&
          held.may_wait(Row(rows[to].0)) == waits {
      to += 1
    }
    let some = rows[from:to].to_owned()
    from = to
    let marks = some
      .mapi((i, _) => held.tx.dialect().placeholder(i + 1))
      .join(", ")
    let id = "t.\{@names.column("id")}"
    // Under the weakest lock another may change all but the key.
    let what = if postgres &&
      !(strength is KeyShare) &&
      columns is Some(columns) {
      columns(first.entity)
    } else {
      id
    }
    let lock = if postgres {
      " ORDER BY \{id} COLLATE \"C\"" +
      lock_of(strength) +
      (if waits { "" } else { " NOWAIT" })
    } else {
      ""
    }
    let found = ask(
      held,
      "one of \{some.length()} rows of \{first.entity}",
      "SELECT \{what} FROM \{@names.table(first.entity)} t WHERE \{id} IN (\{marks})\{lock}",
      some.map(x => @driver.SqlValue::Text(x.0.id)),
    )
    let there : Map[String, Unit] = Map([])
    for row in found {
      if row.get_at(0) is Some(Text(id)) {
        there[id] = ()
      }
      if what != id && got is Some(got) {
        got(first.entity, row)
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
    let (waited, tried) = (
      wanted.filter(w => held.may_wait(place(w.0))),
      wanted.filter(w => !held.may_wait(place(w.0))),
    )
    for one in [(tried, true), (waited, false)] {
      let (all, only_tried) = one
      for some in all.chunks(1000) {
        several(
          held,
          "one of \{some.length()} keys",
          only_tried,
          "",
          "k",
          "(VALUES \{some.mapi((i, _) => "($\{i + 1}::bigint)").join(", ")}) v(k)",
          some.map(w => @driver.SqlValue::Int(w.0)),
        )
        for one in some {
          let (number, name, places) = one
          held.keys[number] = ()
          held.reach(place(number))
          held.taken.push(Key(name, places))
        }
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
    let mut from = 0
    while from < doors.length() {
      let alone = doors[from].1.0
      let waits = (i : Int32) => held.may_wait(Door(doors[i].0.0, doors[i].0.1))
      let only_tried = !waits(from)
      let mut to = from + 1
      while to < doors.length() &&
            doors[to].1.0 == alone &&
            waits(to) != only_tried &&
            to - from < 1000 {
        to += 1
      }
      let some = doors[from:to].to_owned()
      from = to
      let values : Array[@driver.SqlValue] = []
      let marks = some
        .map(d => {
          values.push(Int(d.0.0.to_int64()))
          values.push(Int(d.0.1.to_int64()))
          "($\{values.length() - 1}::int, $\{values.length()}::int)"
        })
        .join(", ")
      several(
        held,
        "one of \{some.length()} doors",
        only_tried,
        if alone {
          ""
        } else {
          "_shared"
        },
        "a, b",
        "(VALUES \{marks}) v(a, b)",
        values,
      )
      for d in some {
        held.doors[d.0] = alone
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
/// Many of them with one statement: waited for in this order, or tried once where they come before one
/// that is held already.
async fn several(
  held : Held,
  what : String,
  only_tried : Bool,
  shared : String,
  number : String,
  among : String,
  values : Array[@driver.SqlValue],
) -> Unit raise @run.Stop {
  let how = if only_tried { "pg_try_advisory" } else { "pg_advisory" }
  let got = ask(
    held,
    what,
    "SELECT \{how}_xact_lock\{shared}(\{number}) FROM \{among}",
    values,
  )
  guard !only_tried || got.iter().all(row => row.get_at(0) is Some(Bool(true))) else {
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
