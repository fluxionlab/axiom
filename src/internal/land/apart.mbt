// Rows that do not overlap. PostgreSQL has a constraint for it; on SQLite the rows that were written
// are asked about in one statement, which is as good there, as no other transaction writes meanwhile.
// Either is asked when all of a dispatch is written, so that two rows may change places in it.
//
// One dispatch may break several at once. Which of them it is told follows from what is declared, and from
// nothing else: first whether any row ends before it begins, then whether any two overlap, each by the
// order of the entities and of what they declare.

///|
/// Which rows count, as the index has it.
fn apart_counts(apart : @plan.ApartPlan, before : String) -> String {
  let out = apart.columns.map(c => "\{before}\{@names.column(c)} IS NOT NULL")
  if apart.while_ is Some(one) {
    out.push(among(one, before))
  }
  out.join(" AND ")
}

///|
/// A row that ends before it begins lasts no time that could be told. The constraint of PostgreSQL would
/// stop at it without a name, and SQLite would pass it over.
fn apart_order(t : Table, place : Int32, apart : @plan.ApartPlan) -> String {
  let (from, until) = (@names.column(apart.from), @names.column(apart.until))
  "CONSTRAINT \{@names.apart_order(t.name, place)} CHECK (NOT (\{apart_counts(apart, "")} AND \{from} IS NOT NULL AND \{until} IS NOT NULL AND \{from} > \{until}))"
}

///|
/// A range without a bound has no end there, and an empty one overlaps with none.
fn apart_constraint(
  t : Table,
  place : Int32,
  apart : @plan.ApartPlan,
) -> String {
  let same = apart.columns.map(c => "\{@names.column(c)} WITH =").join(", ")
  "CONSTRAINT \{@names.apart(t.name, place)} EXCLUDE USING gist (\{same}, int8range(\{@names.column(apart.from)}, \{@names.column(apart.until)}, '[)') WITH &&) WHERE (\{apart_counts(apart, "")}) DEFERRABLE INITIALLY DEFERRED"
}

///|
fn apart_index(t : Table, place : Int32, apart : @plan.ApartPlan) -> String {
  let columns = [..apart.columns, apart.from].map(@names.column).join(", ")
  "CREATE INDEX \{@names.apart(t.name, place)} ON \{@names.table(t.name)} (\{columns}) WHERE \{apart_counts(apart, "")}"
}

///|
/// The rows `a`, whose ids are listed, that overlap with another one.
fn apart_overlaps(
  t : Table,
  apart : @plan.ApartPlan,
  listed : String,
) -> String {
  let (from, until) = (@names.column(apart.from), @names.column(apart.until))
  let same = apart.columns.map(c => {
    "b.\{@names.column(c)} = a.\{@names.column(c)}"
  })
  let lasts = row => {
    "(\{row}.\{from} IS NULL OR \{row}.\{until} IS NULL OR \{row}.\{from} < \{row}.\{until})"
  }
  let begins_before_the_end = (one, other) => {
    "(\{one}.\{from} IS NULL OR \{other}.\{until} IS NULL OR \{one}.\{from} < \{other}.\{until})"
  }
  let all = [
    ..same,
    "b.\"id\" <> a.\"id\"",
    apart_counts(apart, "a."),
    apart_counts(apart, "b."),
    lasts("a"),
    lasts("b"),
    begins_before_the_end("a", "b"),
    begins_before_the_end("b", "a"),
  ]
  // In this order: from the few that were written to those with the same values, by the index.
  "SELECT a.\"id\" FROM \{@names.table(t.name)} a CROSS JOIN \{@names.table(t.name)} b WHERE a.\"id\" IN (\{listed}) AND \{all.join(" AND ")} LIMIT 1"
}

///|
/// Adds what has to be held before these are written, and tells whether there is any. The constraint is
/// kept without it as well, but two that come at once could each wait for the other to be over, and
/// PostgreSQL finds that out only after a second. Whoever leaves is among them as well, or two that
/// change over from one room to the other would wait in a circle.
pub fn Tables::wants_apart(
  self : Tables,
  writes : Array[Write],
  into : @hold.Wanted,
) -> Bool {
  let mut any = false
  for w in writes {
    let (key, was, now) = match w {
      Born(key, now~, ..) => (key, None, Some(now))
      Changed(key, was~, now~, ..) => (key, Some(was), Some(now))
      Removed(key, was~, ..) => (key, Some(was), None)
    }
    guard self.tables.iter().find_first(t => t.name == key.entity) is Some(t) else {
      continue
    }
    for i, apart in t.aparts {
      if was is Some(was) &&
        now is Some(now) &&
        apart.asks().iter().all(c => was.get(c) == now.get(c)) {
        continue
      }
      for cells in [was, now] {
        if cells is Some(cells) &&
          @names.apart_lock(t.name, i, apart, cells) is Some(name) {
          into.key(name, Apart(t.name, i))
          any = true
        }
      }
    }
  }
  any
}

///|
/// The columns that say whether a row overlaps with another.
fn @plan.ApartPlan::asks(self : @plan.ApartPlan) -> Array[String] {
  let out = [..self.columns, self.from, self.until]
  if self.while_ is Some((column, _)) {
    out.push(column)
  }
  out
}

///|
/// The database has a check for it, and stops at whatever row comes first: the ids of new rows are drawn, so
/// that would be another one each time.
fn Tables::none_backwards(
  self : Tables,
  rows : Array[Turned],
) -> Unit raise @run.Stop {
  for t in self.tables {
    for i, apart in t.aparts {
      for r in rows {
        if r.table.name == t.name &&
          r.now is Some(now) &&
          (now.get(apart.from), now.get(apart.until))
          is (Some(Int(from)), Some(Int(until))) &&
          from > until &&
          @names.apart_lock(t.name, i, apart, now) is Some(_) {
          raise refused_by_apart(t.name, apart)
        }
      }
    }
  }
}

///|
/// Looks whether anything that was written, and counts, overlaps with something else. SQLite is asked for
/// each constraint that may be broken. PostgreSQL has them looked at one after the other; left to
/// itself it would go by the order in which the rows were written.
async fn Writer::stay_apart(
  self : Writer,
  rows : Array[Turned],
) -> Unit raise @run.Stop {
  for t in self.tables.tables {
    for i, apart in t.aparts {
      let asks = apart.asks()
      let ids = rows
        .filter(r => {
          r.table.name == t.name &&
          r.now is Some(now) &&
          @names.apart_lock(t.name, i, apart, now) is Some(_) &&
          (r.was is None || r.changed.iter().any(c => asks.contains(c.name)))
        })
        .map(r => r.key.id)
      if ids.is_empty() {
        continue
      }
      match self.tables.dialect {
        Sqlite =>
          for part in self.parts(ids, 1) {
            if self.ids(apart_overlaps(t, apart, part.0), part.1) is [_, ..] {
              raise refused_by_apart(t.name, apart)
            }
          }
        Postgres => {
          let _ = self.execute(
            "SET CONSTRAINTS \{@names.apart(t.name, i)} IMMEDIATE",
            [],
          )
        }
      }
    }
  }
}

///|
fn refused_by_apart(entity : String, apart : @plan.ApartPlan) -> @run.Stop {
  Refused(
    apart.or_refuse,
    at="\{entity}.apart(\{apart.columns.join(", ")})",
    about=None,
  )
}

///|
fn Tables::apart_out_of_order(self : Tables, told : String?) -> @run.Stop? {
  guard told is Some(told) else { return None }
  for t in self.tables {
    for i, apart in t.aparts {
      if told == bare(@names.apart_order(t.name, i)) {
        return Some(refused_by_apart(t.name, apart))
      }
    }
  }
  None
}

///|
/// The first line of the text has the constraint, in the quotes of the language of the database; those
/// after it may have values. A name can stand within a longer one, so the longest is the one.
fn Tables::apart_that_broke(self : Tables, message : String) -> @run.Stop? {
  let first = message.split("\n").next().map_or("", l => l.to_owned())
  let mut longest = 0
  let mut found = None
  for t in self.tables {
    for i, apart in t.aparts {
      let name = bare(@names.apart(t.name, i))
      if name.length() > longest && first.contains(name) {
        longest = name.length()
        found = Some(refused_by_apart(t.name, apart))
      }
    }
  }
  found
}

///|
/// PostgreSQL keeps text and numbers in such a constraint only with an extension of its own. Whoever
/// makes one while another does is told that it is there already, so they take turns, whatever schema
/// each has.
async fn Tables::what_keeps_apart(
  self : Tables,
  tx : &@driver.TransactionConn,
) -> Unit {
  guard self.dialect is Postgres &&
    self.tables.iter().any(t => t.aparts is [_, ..]) else {
    return
  }
  let there = async fn() {
    tx.query("SELECT 1 FROM pg_extension WHERE extname = 'btree_gist'", [])
    is [_, ..]
  }
  if there() {
    return
  }
  let _ = tx.query("SELECT pg_advisory_xact_lock(1635279215)", [])
  let _ = tx.execute("CREATE EXTENSION IF NOT EXISTS btree_gist", []) catch {
    @driver.DriverError::QueryFailed(message~, ..) =>
      raise NotOpened(
        "rows that do not overlap (apart=) need the extension btree_gist, which could not be made: \{message}. Have somebody who may do so run CREATE EXTENSION btree_gist in this database",
      )
    err => raise err
  }
}
