// What comes of it when the rules are done and not only looked at.

///|
/// Which of the two is first, if that is said.
let orders : Array[(Int32?, Int32?)] = [
  (None, None),
  (Some(0), Some(1)),
  (Some(1), Some(0)),
]

///|
/// The application is opened on both databases and asked; and what these tables then say (`reads`: a table and its
/// columns) has to be `expect`. Every layer is done the other way round as well.
async fn ends(
  name : String,
  expect : String,
  m : @m.Module,
  reads : Array[(String, String)],
  asks : async (@trial.Trial) -> Unit,
) -> Unit {
  let run = async fn(store : @app.Store) {
    let t = @trial.Trial::open(
      [m],
      store~,
      starts_at=@m.at_ms(1_750_000_000_000L),
    ) catch {
      @app.Rejected(found) =>
        return if found
          .iter()
          .all(one => "\{one}".contains("Nothing says which is first")) {
          "needs an order"
        } else {
          "not opened: \{found.map(one => "\{one}").join("; ")}"
        }
    }
    let got = try {
      asks(t)
      let out = []
      for one in reads {
        out.push(rows_of(t, one.0, one.1))
      }
      out.join(" | ")
    } catch {
      @m.Refused(..) => "refused"
      @app.Broken(why) | @run.Broken(why) => {
        // Which row it is, is told by its id, and that is another every time.
        let words = why
          .split(" ")
          .map(word => if word.length() == 32 { "ID" } else { word.to_owned() })
          .collect()
        "stops: \{words.join(" ")}"
      }
      error => "stops: \{error}"
    }
    t.close()
    got
  }
  let has_to = (what : String, got : String) => {
    if got != expect {
      fail("\{name}, on \{what}\n  it is   \{got}\n  has to be \{expect}")
    }
  }
  has_to("SQLite", run(@app.sqlite(":memory:")))
  @bench.on_postgres("order_said", async fn(url) {
    has_to("PostgreSQL", run(@app.postgres(url)))
  })
}

///|
/// The columns of a row by a blank, and the rows by a comma.
async fn rows_of(t : @trial.Trial, table : String, columns : String) -> String {
  t.under().env.driver
  .query("SELECT \{columns} FROM \{@names.table(table)} ORDER BY 1, 2", [])
  .map(row => {
    row.values
    .map(v => {
      match v {
        Int(n) => "\{n}"
        Text(s) => s
        Null => "-"
        _ => "?"
      }
    })
    .join(" ")
  })
  .join(", ")
}

///|
/// What is expected of these three: nothing said, the one first, and the other first.
fn by_order(
  order : (Int32?, Int32?),
  one_first : String,
  other_first : String,
) -> String {
  match order.0 {
    None => "needs an order"
    Some(0) => one_first
    Some(_) => other_first
  }
}
