// What the examples here have in common. A layer is what one round of rules does, all of them caused
// by the round before. Every example says what has to be there afterwards, worked out by hand, and is
// done on both databases; the trial does every layer the other way round as well, and stops where
// that ends otherwise.

///|
let start : @m.Time = @m.at_ms(1_750_000_000_000L)

///|
/// A state for all of them. What it stands for is said by the example that uses it.
enum St {
  P
  H
  D
  Z
}

///|
impl @m.Choice for St with fn text(self) {
  match self {
    P => "p"
    H => "h"
    D => "d"
    Z => "z"
  }
}

///|
impl @m.State for St with fn next(self) {
  match self {
    P => [H, D]
    H => [D]
    D => [Z]
    Z => []
  }
}

///|
let all_st : Array[St] = [P, H, D, Z]

///|
fn St::of(text : String) -> St {
  match text {
    "p" => P
    "h" => H
    "d" => D
    _ => Z
  }
}

///|
let no : @m.Refusal = @m.refusal("NOT_FROM_THERE", status=409)

///|
/// `run` on a new database of each kind, and what has to come of it.
async fn on_both(
  name : String,
  expect : String,
  run : async (@app.Store) -> String,
) -> Unit {
  let has_to = (what : String, got : String) => {
    if got != expect {
      fail("\{name}, on \{what}\n  it is   \{got}\n  has to be \{expect}")
    }
  }
  has_to("SQLite", run(@app.sqlite(":memory:")))
  @bench.on_postgres("situations", async fn(url) {
    has_to("PostgreSQL", run(@app.postgres(url)))
  })
}

///|
/// Why the engine has stopped a dispatch, in a few words.
fn stopped_by(why : String) -> String {
  // What came of it the other way round is told in this one, and may be any of those below: that the two ways
  // differ is an error of the engine, whatever the other way has come to.
  if why.contains("ORDER-SHOWS") {
    "BROKEN \{why}"
  } else if why.contains("NEEDS-ORDER") {
    "needs an order"
  } else if why.contains("made by this very dispatch and is removed") {
    "made and removed"
  } else if why.contains("is not there") {
    "read of a row that is gone"
  } else {
    "BROKEN \{why}"
  }
}

///|
/// What came of a dispatch: what `rows` reads afterwards, or in a few words why nothing has.
async fn outcome(
  dispatch : async () -> Unit,
  rows : async () -> String,
) -> String {
  try {
    dispatch()
    rows()
  } catch {
    @app.Broken(why) => stopped_by(why)
    error =>
      if "\{error}".contains("Refused") {
        "refused"
      } else {
        "BROKEN \{error}"
      }
  }
}

///|
/// The rows a statement finds: columns by a blank, rows by a comma.
async fn found(trial : @trial.Trial, sql : String) -> String {
  trial.under().env.driver
  .query(sql, [])
  .map(r => {
    r.values
    .map(v => {
      match v {
        Int(n) => "\{n}"
        Text(s) => s
        Bool(b) => if b { "1" } else { "0" }
        Null => "-"
        _ => "?"
      }
    })
    .join(" ")
  })
  .join(", ")
}

///|
/// The rows that were not held when the first rule had its turn. Every row a rule comes to has to be
/// foreseen, and there have to be none. A key somebody has changed on the way can only be locked then.
fn held_late(trial : @trial.Trial) -> String {
  let late = trial.layer_notes().filter(n => n.has_prefix("held late: the row"))
  if late is [] {
    ""
  } else {
    "; BROKEN \{late.join(", ")}"
  }
}

///|
/// One dispatch on a new database. `tables`: which columns of which tables count, in this order.
async fn came(
  name : String,
  expect : String,
  m : @m.Module,
  tables : Array[(String, String)],
  go : async (@trial.Trial) -> Unit,
) -> Unit {
  on_both(name, expect, async fn(store) {
    let trial = @trial.Trial::open([m], store~, starts_at=start) catch {
      @app.Rejected(found) =>
        return "not opened: \{found.map(f => "\{f}").join("; ")}"
    }
    let got = outcome(() => go(trial), async fn() {
      let out = []
      for one in tables {
        out.push(
          found(
            trial,
            "SELECT \{one.1} FROM \{@names.table(one.0)} ORDER BY 1, 2",
          ),
        )
      }
      out.join(" | ")
    })
    let got = "\{got}\{held_late(trial)}"
    trial.close()
    got
  })
}

///|
/// Where it stands among the others that the same cause sets off, or nothing about it.
fn[H, V] at_place(
  step : @m.Step[V],
  place : Int32?,
  _ : @m.Entity[H],
) -> @m.Step[V] {
  match place {
    Some(place) => step.in_turn(place~, by=(_ : @m.Event[H, V]) => [])
    None => step
  }
}

///|
/// The words of an error of the engine have those in them of what the other way round has come to. It is told by
/// itself all the same: a rule that is let through one way and asked for an order the other way is no rule that
/// is asked for an order.
test "that the two ways round differ is an error, whatever the other way has come to" {
  for
    one in [
      (
        "NEEDS-ORDER a ; b meet in Hall 1.sum, and nothing says which of them is first",
        "needs an order",
      ),
      (
        "a: Hall 1 was made by this very dispatch and is removed", "made and removed",
      ),
      ("a: Hall 1 is not there", "read of a row that is gone"),
    ] {
    let (why, told) = one
    assert_eq(stopped_by(why), told)
    let why = "ORDER-SHOWS: the other way round it ends differently (it stops: \{why})"
    assert_eq(stopped_by(why), "BROKEN \{why}")
  }
}
