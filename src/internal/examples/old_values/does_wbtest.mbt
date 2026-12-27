///|
/// The rules as they are written, for whoever has to look at them.
fn Set::show(self : Set) -> String {
  let val = (v : Val) => {
    let col = (c : Int32) => ["a", "b", "slips"][c]
    match v {
      K(k) => "\{k}"
      Col(c) => col(c)
      Less(c, k) => "\{col(c)}-\{k}"
      Twice(c) => "2\{col(c)}"
      Given => "given"
    }
  }
  let col = (c : Int32) => ["a", "b", "slips"][c]
  let src = (s : Src) => {
    match s {
      C(c) => col(c)
      N(k) => "\{k}"
      G => "given"
      L => "limit"
      M => "minute"
    }
  }
  let rule = (r : R) => {
    let put = (put : Put) => {
      match put {
        Sets(c, v) => "\{col(c)}:=\{val(v)} "
        Adds(c, v) => "\{col(c)}+=\{val(v)} "
      }
    }
    let out = [
      match r.if_ {
        Always => ""
        Above(x, y) => "if \{src(x)}>\{src(y)} "
        NotAbove(x, y) => "if \{src(x)}<=\{src(y)} "
      },
      r.puts().map(put).join(""),
      r.slip.map_or("", v => "slip(\{val(v)}) "),
      r.place.map_or("", p => "@\{p} "),
      if r.as_read is [] {
        ""
      } else {
        "as_read(\{r.as_read.map(col).join(",")}) "
      },
      if r.over is [] {
        ""
      } else {
        "over(\{r.over.map(col).join(",")})"
      },
    ]
    out.join("").trim().to_owned()
  }
  "\{if self.one { "one" } else { "many" }}\{if self.reads { ", decision reads a" } else { "" }} | \{self.start.map(rule).join("; ")} | \{self.first.map(rule).join("; ")} | \{self.then.map(rule).join("; ")}"
}

///|
/// Of which rules the check at the start wants it said that a value is put back over what has come in between: as `those`
/// tells it.
fn Set::told_back(self : Set) -> String {
  let out = []
  for one in @app.check_all([self.made().module_]) {
    if one.check == "C75.puts_back_what_it_read" {
      out.push(
        one.at
        .replace(old="m: Spent born#", new="spent#")
        .replace(old="m: Slip born#", new="slip#")
        .replace(old="Spend#", new="ask#")
        .replace(old=", which sets Purse.", new=" "),
      )
    }
  }
  out.sort()
  out.join(", ")
}

///|
/// What the engine makes of it. `unsaid`: it is opened, though something has to be said that is not.
async fn does(
  set : Set,
  all : Array[Data],
  unsaid~ : Bool = false,
) -> Array[String] {
  let made = set.made()
  let trial = @trial.Trial::open_as(
    [made.module_],
    if unsaid {
      @kernel.Cap::for_what_is_unsaid()
    } else {
      @kernel.Cap::mint()
    },
    store=@app.sqlite(":memory:"),
    starts_at=@m.at_ms(1_750_000_000_000L),
    // One setting for all that is tried with it open.
    settings=[limit.set_to(all[0].limit)],
  ) catch {
    @app.Rejected(found) =>
      fail(
        "not opened: \{set.show()}\n  \{found.map(f => "\{f}").join("\n  ")}",
      )
  }
  // It begins at this minute of the day in Tokyo.
  let mut minute = (1_750_000_000_000L / 60000L + 540L) % 1440L
  let system = trial.door().system("the owner")
  let app = trial.app()
  let out = []
  for data in all {
    let ids = []
    for p in data.purses {
      let f = made.open.f
      ids.push(
        app
        .dispatch(made.open, by=system, [f.a.to(p.0), f.b.to(p.1)])
        .born(made.purse)[0],
      )
    }
    trial.pass(@m.minutes((data.minute - minute + 1440L) % 1440L))
    minute = data.minute
    assert_eq(data.limit, all[0].limit)
    let f = made.spend.f
    let end = try {
      ignore(
        app.dispatch(made.spend, by=system, [
          f.one.to(ids[0]),
          f.two.to(ids[1]),
          f.rows.to(data.rows.map(r => r.0.to_int64() * 1000L + r.1)),
          f.by.to(data.by),
        ]),
      )
      None
    } catch {
      e => Some("STOPPED \{e}")
    }
    let driver = trial.under().env.driver
    let number = (v : @driver.SqlValue?) => {
      match v {
        Some(Int(n)) => n
        _ => -999999L
      }
    }
    // The last two that were made.
    let table = @names.table
    let rows = driver.query(
      "SELECT \"a\", \"b\", (SELECT group_concat(s.\"given\") FROM \{table("Slip")} s WHERE s.\"purse_id\" = p.\"id\") FROM \{table("Purse")} p ORDER BY p.rowid DESC LIMIT 2",
      [],
    )
    let purses = []
    let slips = []
    for n in 0..<2 {
      let row = rows[1 - n]
      purses.push("\{number(row.get_at(0))},\{number(row.get_at(1))}")
      match row.get_at(2) {
        Some(Text(all)) =>
          all.split(",").each(x => slips.push("\{n}:\{x.to_owned()}"))
        Some(Int(x)) => slips.push("\{n}:\{x}")
        _ => ()
      }
    }
    slips.sort()
    out.push(
      match end {
        Some(why) => why
        None => "\{purses.join(" ")} | \{slips.join(" ")}"
      },
    )
  }
  trial.close()
  out
}
