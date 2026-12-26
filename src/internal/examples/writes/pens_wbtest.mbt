// Only what declares an entity can write its rows. Another pen for the same entity can be made by anybody;
// nothing can be done with it.

///|
struct Jar {
  label : @m.Field[Jar, Int64, @m.Fixed]
  filled : @m.Field[Jar, Int64, @m.Kept]
  opened_on : @m.Field[Jar, @m.Date?, @m.Kept]
}

///|
fn jar_columns(c : @m.Columns[Jar]) -> Jar {
  {
    label: c.col("label", @m.int),
    filled: c.kept("filled", @m.int, starts=0L),
    opened_on: c.kept("opened_on", @m.opt(@m.date), starts=None),
  }
}

///|
fn jar_keys(j : Jar) -> Array[@m.Key[Jar]] {
  [@m.key([j.label.col()], or_refuse=slot_closed)]
}

///|
let jar_pen : @m.Pen[Jar] = @m.pen(@m.name("Jar"), jar_columns, keys=jar_keys)

///|
let jar : @m.Entity[Jar] = jar_pen.entity()

///|
/// Says to the letter what the real one says.
let false_pen : @m.Pen[Jar] = @m.pen(@m.name("Jar"), jar_columns, keys=jar_keys)

///|
struct PutUp {
  label : @m.Field[PutUp, Int64, @m.Told]
  jars : @m.Appends[PutUp, Jar]
}

///|
fn put_up_with(
  pen : @m.Pen[Jar],
  numbered : Bool,
) -> @m.Interaction[PutUp, Unit, @m.System] {
  @m.interaction(
    "PutUp",
    who=@m.system,
    outcome=@m.done(),
    i => { label: i.arg("label", @m.int), jars: i.appends_one(jar), },
    decide=(ctx, args, i) => {
      let cells = [jar.f.label.to(args[i.label])]
      if numbered {
        [pen.numbered(ctx, i.jars, cells).row()]
      } else {
        [pen.row(i.jars, cells)]
      }
    },
    does=(_, _) => [],
  )
}

///|
let put_up : @m.Interaction[PutUp, Unit, @m.System] = put_up_with(
  jar_pen, false,
)

///|
fn jars(
  wires : (@m.Wiring) -> Unit,
  put_up~ : @m.Interaction[PutUp, Unit, @m.System] = put_up,
) -> Array[@m.Module] {
  [@m.module_("jars", [jar.part(), put_up.part()], wires~)]
}

///|
/// Fills a jar, and notes the day in Tokyo on which that was, and the next one.
fn fills(pen : @m.Pen[Jar]) -> @m.Step[Jar] {
  @m.at(jar, _ => @m.own_row(), (j, e) => {
    @m.always(
      pen.apply(j.set(jar.f.filled, @m.lit(1L)), more=[
        j.set(
          jar.f.opened_on,
          @m.some(
            e.now().date(@m.lit(@m.zone("Asia/Tokyo"))).plus_days(@m.lit(1L)),
          ),
        ),
      ]),
    )
  })
}

///|
async test "a pen that is not the one of the entity writes nothing" {
  let real = jars(w => w.on(jar.born(), [fills(jar_pen)]))
  assert_eq(@app.check_all(real).map(f => "\{f.check} \{f.at}"), [])
  let forged : Array[(String, Array[@m.Module])] = [
    ("jars: Jar born#1", jars(w => w.on(jar.born(), [fills(false_pen)]))),
    (
      "jars: Jar born#1",
      jars(w => {
        w.on(jar.born(), [
          @m.at(jar, _ => @m.own_row(), (_, _) => {
            @m.always(false_pen.births(_ => [jar.f.label.from(@m.lit(7L))]))
          }),
        ])
      }),
    ),
    (
      "jars: Jar born#1",
      jars(w => {
        w.on(jar.born(), [
          @m.at(
            jar,
            _ => false_pen.or_born([jar.f.label.matches(@m.lit(7L))], []),
            (j, _) => @m.always(jar_pen.apply(j.set(jar.f.filled, @m.lit(2L)))),
          ),
        ])
      }),
    ),
    ("each_dispatch", jars(w => false_pen.each_dispatch(w, _ => []))),
  ]
  for i, one in forged {
    let found = @app.check_all(one.1).filter(f => f.check == "C33.forged_pen")
    assert_eq(found.map(f => "\{i} \{f.at}"), ["\{i} \{one.0}"])
  }
}

///|
async test "nor does a decision with it, and the real one writes" {
  let on = async fn(store : @app.Store) {
    for numbered in [false, true] {
      for real in [true, false] {
        let put = put_up_with(if real { jar_pen } else { false_pen }, numbered)
        let trial = @trial.Trial::open(
          jars(put_up=put, w => w.on(jar.born(), [fills(jar_pen)])),
          store~,
          starts_at=start,
        )
        let how = try {
          ignore(
            trial
            .app()
            .dispatch(put, by=trial.door().system("the cook"), [
              put.f.label.to(if numbered { 1L } else { 2L }),
            ]),
          )
          "done"
        } catch {
          error => told_of(error)
        }
        let engine = trial.under()
        let rows = engine.env.driver.query(
          "SELECT \{engine.tables.columns("Jar", "t")} FROM \{@names.table("Jar")} t",
          [],
        )
        if real {
          assert_eq(how, "done")
          let row = engine.tables.read("Jar", rows[rows.length() - 1])
          assert_eq(row.cells["filled"], Int(1L))
          // It starts six minutes past midnight of the 16th in Tokyo, still the 15th in London.
          assert_eq(
            row.cells["opened_on"],
            Int(@m.Date::of(2025, 6, 17).unwrap().number()),
          )
        } else {
          assert_eq(
            how, "broken: the decision of PutUp: a row of Jar is written with a pen that is not its own: only what declares it can",
          )
        }
        trial.close()
      }
    }
  }
  on(@app.sqlite(":memory:"))
}
