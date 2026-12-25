///|
let by : @plan.ByPlan = @m.not_signed_in.plan(cap)

///|
async fn asks(
  bench : @trial.Bench,
  interaction : String,
  cells : @plan.Cells,
) -> String {
  let cause = @run.Cause::Asked(interaction~, by~, cells~, seen=Map([]))
  try @engine.dispatch(bench.engine, cause) catch {
    @run.Stop::Refused(plan, ..) => plan.code
    e => raise e
  } noraise {
    _ => "done"
  }
}

///|
/// What has been written down since the last time, in order.
async fn new_hits(
  bench : @trial.Bench,
  m : Made,
  names : Names,
  had : Map[String, Unit],
) -> Array[String] {
  let out = []
  for row in bench.table(names.hit) {
    if !had.contains(row.key.id) {
      had[row.key.id] = ()
      guard row.cells["what"] is Text(what) else { fail("no text") }
      out.push(what)
    }
  }
  out.sort()
  out
}

///|
/// What is there and should not be, and what is not there and should be.
fn against(
  got : Array[String],
  want : Array[String],
  out : Array[String],
) -> Unit {
  for one in got {
    if !want.contains(one) {
      out.push("held, and should not: \{one}")
    }
  }
  for one in want {
    if got.filter(x => x == one).length() != 1 {
      out.push("did not hold once: \{one}")
    }
  }
}

///|
async fn under(
  names : Names,
  f : async (@plan.Program, @code.Codes, async (@trial.Bench) -> Unit) -> Unit,
) -> Array[String] {
  let m = made(names)
  let found = @app.check_all([m.module_])
  guard found is [] else { fail(found.map(f => "\{f}").join("\n")) }
  let program = {
    ..@check.program([m.module_.plan(cap)]),
    queries: m.reads.map(r => r.1.plan(cap)),
  }
  let out : Array[String] = []
  f(program, m.module_.codes(cap), async fn(bench) {
    let above = (title : String, n : Int64, up : @plan.Value) => {
      Map::from_array([
        ("title", @plan.Value::Text(title)),
        ("n", Int(n)),
        (names.up, up),
      ])
    }
    bench.seed([
      (names.shelf, "s0", above("top", 4, Null)),
      (names.shelf, "s1", above("low", 3, Text("s0"))),
      (names.shelf, "s2", above("apart", 5, Null)),
      (names.box, "b1", above("right", 2, Text("s1"))),
      (names.box, "b2", above("left", 9, Text("s2"))),
    ])
    let p = m.put.f
    let doc : Json = {
      "id": "s1",
      "n": 2,
      "kind": "json",
      "title": "json",
      "source": { "id": "s1" },
    }
    let puts = async fn(
      up : String,
      over : String,
      kind : String,
      text : String,
      n : Int64,
      price : Int64,
      on : Bool,
      note : String?,
    ) -> String {
      asks(
        bench,
        "Put",
        m.put.payload(
          [
            p.up.to(@m.Id::parse(up)),
            p.over.to(@m.Id::parse(over)),
            p.mode.to(kind),
            p.given.to(note),
            p.text.to(text),
            p.doc.to(doc),
            p.n.to(n),
            p.price.to(@m.units(price, scale=2)),
            p.on.to(on),
          ],
          cap,
        ),
      )
    }
    let had : Map[String, Unit] = Map([])
    assert_eq(puts("b1", "b2", "paid", "zzz", 7, 1000, true, None), "done")
    against(new_hits(bench, m, names, had), m.when_put, out)
    // The box it is in, and not the other one.
    assert_eq(
      bench
      .table(names.box)
      .map(row => "\{row.key.id} \{row.cells["touched"] == Bool(true)}"),
      ["b1 true", "b2 false"],
    )
    let first = bench.table(names.item)[0]
    assert_eq(asks(bench, "Sweep", { "a_box": Text("b1") }), "done")
    against(new_hits(bench, m, names, had), m.when_swept, out)
    guard first.cells["due"] is Int(at) else { fail("no moment") }
    ignore(
      @engine.dispatch(bench.engine, Due(timer="Due", host=first.key, at~)),
    )
    against(new_hits(bench, m, names, had), m.when_due, out)
    for read in m.reads {
      let n = @read.count(
        bench.engine.env,
        bench.engine.tables,
        by,
        read.1.plan(cap),
        {},
      )
      if (n == 1) != read.2 {
        out.push("\{read.0}: \{n}")
      }
    }
    // Neither paid nor above a hundred.
    assert_eq(puts("b1", "b2", "free", "", 1, 100, true, None), "bad")
    assert_eq(puts("b1", "b1", "paid", "s1", 1, 100, false, Some("x")), "done")
    assert_eq(puts("b2", "b1", "free", "", 200, 600, true, Some("y")), "done")
    let told = bench
      .table(names.box)
      .map(row => {
        let c = row.cells
        let show = (column : String) => {
          match c[column] {
            Int(n) => "\{n}"
            Bool(b) => "\{b}"
            _ => "none"
          }
        }
        "\{row.key.id}: \{["paid", "off", "not_x", "large", "greatest"].map(show).join(" ")}"
      })
    assert_eq(told, ["b1: 2 1 1 7 7", "b2: 0 0 1 200 200"])
    let numbers = bench
      .table(names.item)
      .map(row => {
        guard row.cells[names.up] is Text(up) &&
          row.cells["no"] is Int(no) &&
          row.cells["n"] is Int(n) else {
          fail("no number")
        }
        "\{n} in \{up}: \{no}"
      })
    numbers.sort()
    assert_eq(numbers, ["1 in b1: 2", "7 in b1: 1", "200 in b2: 1"])
    let of = (n : Int64) => {
      bench
      .table(names.item)
      .iter()
      .find_first(r => r.cells["n"] == Int(n))
      .unwrap().key.id
    }
    // It may be shut where n of its box is 2 and n of the shelf is 3.
    assert_eq(asks(bench, "Shut", { "one": Text(of(200L)) }), "not_so")
    assert_eq(asks(bench, "Shut", { "one": Text(of(7L)) }), "done")
  })
  out
}

///|
/// What went wrong, in words.
fn told(e : Error) -> String {
  match e {
    @trial.On::On(Sqlite, e) => "on SQLite, \{told(e)}"
    @trial.On::On(Postgres, e) => "on PostgreSQL, \{told(e)}"
    @run.Stop::Broken(why) => "broken: \{why}"
    @run.Stop::Refused(plan, ..) => "refused: \{plan.code}"
    Failure(why) => why
    e => "\{e}"
  }
}

///|
async test "each condition says what it says, whatever its columns are called" {
  let wrong = []
  for names in [plainly, ..otherwise] {
    let out = under(names, (program, codes, g) => {
      @trial.on_both("names_of_conditions", program, codes, g)
    }) catch {
      e => [told(e)]
    }
    if !out.is_empty() {
      wrong.push(
        "a reference \{names.up}, another \{names.over}, JSON \{names.doc}:\n\{out.join("\n")}",
      )
    }
  }
  if !wrong.is_empty() {
    fail(wrong.join("\n"))
  }
}
