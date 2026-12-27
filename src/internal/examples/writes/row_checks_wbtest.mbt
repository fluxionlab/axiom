// What always holds of a row is judged by the kernel before and by the database at the end: the two
// have to say the same of every row.

///|
struct Sheet {
  a : @m.Field[Sheet, Int64, @m.Mutable]
  b : @m.Field[Sheet, Int64, @m.Mutable]
  c : @m.Field[Sheet, Int64?, @m.Mutable]
  d : @m.Field[Sheet, Int64?, @m.Mutable]
  on : @m.Field[Sheet, Bool, @m.Mutable]
  word : @m.Field[Sheet, String, @m.Mutable]
  far : @m.Field[Sheet, @m.Time?, @m.Mutable]
  near : @m.Field[Sheet, @m.Time, @m.Mutable]
  fine : @m.Field[Sheet, @m.Decimal, @m.Mutable]
  rough : @m.Field[Sheet, @m.Decimal, @m.Mutable]
  line : @m.Field[Sheet, LineState, @m.Mutable]
}

///|
fn nth(n : Int32) -> @m.Refusal {
  @m.refusal("CHECK_\{n}", status=409)
}

///|
let sheet_pen : @m.Pen[Sheet] = @m.pen(
  @m.name("Sheet"),
  c => {
    a: c.mutable("a", @m.int),
    b: c.mutable("b", @m.int),
    c: c.mutable("c", @m.opt(@m.int)),
    d: c.mutable("d", @m.opt(@m.int)),
    on: c.mutable("on", @m.bool),
    word: c.mutable("word", @m.text(least=0, most=20)),
    far: c.mutable("far", @m.opt(@m.time)),
    near: c.mutable("near", @m.time),
    fine: c.mutable("fine", @m.decimal(18, 2)),
    rough: c.mutable("rough", @m.decimal(18, 2)),
    line: c.mutable("line", @m.one_of([Shown, Hidden])),
  },
  checks=f => {
    let n = @m.lit(0L)
    [
      @m.check(
        x => (x[f.a] + x[f.b].times(@m.lit(3L))).at_least(@m.lit(-9L)),
        or_refuse=nth(0),
      ),
      @m.check(
        x => x[f.c].is_none() | x[f.c].or(n).less(x[f.a] - x[f.b] + @m.lit(6L)),
        or_refuse=nth(1),
      ),
      @m.check(
        x => x[f.d].known(d => d.at_least(x[f.b]), if_none=true),
        or_refuse=nth(2),
      ),
      @m.check(
        x => x[f.d].known(d => d.less(@m.lit(4L)), if_none=false) | x[f.on],
        or_refuse=nth(3),
      ),
      @m.check(
        x => (x[f.on] & x[f.word].equals(@m.lit("it's"))).negate(),
        or_refuse=nth(4),
      ),
      @m.check(
        x => x[f.far].or(@m.forever()).at_least(x[f.near]),
        or_refuse=nth(5),
      ),
      @m.check(
        x => x[f.fine].at_most(x[f.rough] + x[f.rough]),
        or_refuse=nth(6),
      ),
      @m.check(
        x => x[f.line].among([Shown]) | x[f.a].equals(x[f.b]).negate(),
        or_refuse=nth(7),
      ),
    ]
  },
)

///|
let sheet : @m.Entity[Sheet] = sheet_pen.entity()

///|
struct Fill {
  a : @m.Field[Fill, Int64, @m.Told]
  b : @m.Field[Fill, Int64, @m.Told]
  c : @m.Field[Fill, Int64?, @m.Told]
  d : @m.Field[Fill, Int64?, @m.Told]
  on : @m.Field[Fill, Bool, @m.Told]
  word : @m.Field[Fill, String, @m.Told]
  far : @m.Field[Fill, @m.Time?, @m.Told]
  near : @m.Field[Fill, @m.Time, @m.Told]
  fine : @m.Field[Fill, @m.Decimal, @m.Told]
  rough : @m.Field[Fill, @m.Decimal, @m.Told]
  line : @m.Field[Fill, LineState, @m.Told]
  sheets : @m.Appends[Fill, Sheet]
}

///|
let fill : @m.Interaction[Fill, Unit, @m.System] = @m.interaction(
  "Fill",
  who=@m.system,
  outcome=@m.done(),
  i => {
    a: i.arg("a", @m.int),
    b: i.arg("b", @m.int),
    c: i.arg("c", @m.opt(@m.int)),
    d: i.arg("d", @m.opt(@m.int)),
    on: i.arg("on", @m.bool),
    word: i.arg("word", @m.text(least=0, most=20)),
    far: i.arg("far", @m.opt(@m.time)),
    near: i.arg("near", @m.time),
    fine: i.arg("fine", @m.decimal(18, 2)),
    rough: i.arg("rough", @m.decimal(18, 2)),
    line: i.arg("line", @m.one_of([Shown, Hidden])),
    sheets: i.appends(sheet),
  },
  decide=(_, x, i) => {
    let f = sheet.f
    [
      sheet_pen.row(i.sheets, [
        f.a.to(x[i.a]),
        f.b.to(x[i.b]),
        f.c.to(x[i.c]),
        f.d.to(x[i.d]),
        f.on.to(x[i.on]),
        f.word.to(x[i.word]),
        f.far.to(x[i.far]),
        f.near.to(x[i.near]),
        f.fine.to(x[i.fine]),
        f.rough.to(x[i.rough]),
        f.line.to(x[i.line]),
      ]),
    ]
  },
)

///|
let sheets : @m.Module = @m.module_("sheets", [sheet.part(), fill.part()])

///|
async test "the kernel and the database say the same of what always holds of a row" {
  let on = async fn(store : @app.Store) -> Map[String, Int32] {
    let trial = @trial.Trial::open([sheets], store~, starts_at=start)
    let app = trial.app()
    let system = trial.door().system("the clerk")
    let driver = trial.under().env.driver
    let postgres = driver.dialect() is Postgres
    let mut x = 20261225U
    let next = (n : Int32) => {
      x = x * 1664525U + 1013904223U
      ((x >> 16) % n.reinterpret_as_uint()).reinterpret_as_int()
    }
    let f = fill.f
    let whole = (from : Int32, to : Int32) => {
      (from + next(to - from + 1)).to_int64()
    }
    let maybe = (n : Int64) => if next(3) == 0 { None } else { Some(n) }
    let said : Map[String, Int32] = Map([])
    let at = (n : Int64) => @m.at_ms(1_700_000_000_000L + n)
    let fill_ = async fn(
      all : Array[@m.Cell[@m.Plain, @m.Plain, Fill]],
    ) -> String {
      try {
        ignore(app.dispatch(fill, by=system, all))
        "ok"
      } catch {
        error => told_of(error)
      }
    }
    // One that is all right, to be changed behind the back of the kernel.
    let fine = fill_([
      f.a.to(0L),
      f.b.to(0L),
      f.c.to(None),
      f.d.to(None),
      f.on.to(true),
      f.word.to(""),
      f.far.to(None),
      f.near.to(at(0L)),
      f.fine.to(@m.units(0L, scale=2)),
      f.rough.to(@m.units(0L, scale=2)),
      f.line.to(Shown),
    ])
    assert_eq(fine, "ok")
    let first = driver.query("SELECT \"id\" FROM \"Sheet\"", [])[0]
      .get_at(0)
      .unwrap()
    for _ in 0..<1500 {
      let (a, b, c, d) = (
        whole(-6, 6),
        whole(-6, 6),
        maybe(whole(-6, 9)),
        maybe(whole(-6, 6)),
      )
      let (on, word) = (next(2) == 0, if next(2) == 0 { "it's" } else { "" })
      let (far, near) = (maybe(whole(0, 3)), whole(0, 3))
      let (fine, rough) = (whole(-50, 50), whole(-50, 50))
      let line = if next(2) == 0 { LineState::Shown } else { Hidden }
      let kernel = fill_([
        f.a.to(a),
        f.b.to(b),
        f.c.to(c),
        f.d.to(d),
        f.on.to(on),
        f.word.to(word),
        f.far.to(far.map(at)),
        f.near.to(at(near)),
        f.fine.to(@m.units(fine, scale=2)),
        f.rough.to(@m.units(rough, scale=2)),
        f.line.to(line),
      ])
      let int = (n : Int64) => n.to_string()
      let or_null = (n : Int64?) => n.map(int).unwrap_or("NULL")
      let time = (n : Int64) => (1_700_000_000_000L + n).to_string()
      let flag = if postgres { on.to_string() } else if on { "1" } else { "0" }
      let database = try {
        ignore(
          driver.execute(
            "UPDATE \"Sheet\" SET \"a\" = \{a}, \"b\" = \{b}, \"c\" = \{or_null(c)}, \"d\" = \{or_null(d)}, \"on\" = \{flag}, \"word\" = '\{word.replace_all(old="'", new="''")}', \"far\" = \{far.map(time).unwrap_or("NULL")}, \"near\" = \{time(near)}, \"fine\" = \{fine}, \"rough\" = \{rough}, \"line\" = '\{@m.Choice::text(line)}' WHERE \"id\" = \{if postgres { "$1" } else { "?1" }}",
            [first],
          ),
        )
        "ok"
      } catch {
        error =>
          match trial.under().tables.stop_of(error) {
            @run.Refused(why, ..) => why.code
            _ => "another thing"
          }
      }
      assert_eq(database, kernel)
      said[kernel] = said.get(kernel).unwrap_or(0) + 1
    }
    trial.close()
    said
  }
  let lite = on(@app.sqlite(":memory:"))
  println("SAID \{lite.to_array().map(x => "\{x.0}=\{x.1}").join(" ")}")
  assert_eq(lite.length(), 9)
  @bench.on_postgres("row_checks", async fn(url) {
    assert_eq(on(@app.postgres(url)).length(), 9)
  })
}
