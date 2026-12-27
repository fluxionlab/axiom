// Who asks for a row and is told only that it is done does not know in which state it was made, where it can be made in
// more than one: the listing of the application tells of it.

///|
priv enum Lid {
  Shut
  Ajar
  Gone_missing
}

///|
impl @m.Choice for Lid with fn text(self) {
  match self {
    Shut => "shut"
    Ajar => "ajar"
    Gone_missing => "gone_missing"
  }
}

///|
impl @m.State for Lid with fn next(self) {
  match self {
    Shut | Ajar => [Gone_missing]
    Gone_missing => []
  }
}

///|
priv struct Jar {
  size : @m.Field[Jar, Int64, @m.Fixed]
  lid : @m.Field[Jar, Lid, @m.Staged]
}

///|
let jar_pen : @m.Pen[Jar] = @m.pen(@m.name("Jar"), c => {
  size: c.col("size", @m.int),
  lid: c.state("lid", all=[Shut, Ajar, Gone_missing], born=[Shut, Ajar]),
})

///|
let jar : @m.Entity[Jar] = jar_pen.entity()

///|
priv struct Row_of {
  jars : @m.Field[Row_of, Int64, @m.Mutable]
}

///|
/// Where the jars stand that rules make.
let row_pen : @m.Pen[Row_of] = @m.pen(@m.name("Row"), c => {
  jars: c.mutable("jars", @m.int),
})

///|
let row_of : @m.Entity[Row_of] = row_pen.entity()

///|
priv struct Fills {
  size : @m.Field[Fills, Int64, @m.Told]
  jars : @m.Appends[Fills, Jar]
}

///|
fn[S] fills(
  name : String,
  outcome : @m.Outcome[S],
) -> @m.Interaction[Fills, S, @m.System] {
  @m.interaction(
    name,
    who=@m.system,
    outcome~,
    i => { size: i.arg("size", @m.int), jars: i.appends(jar), },
    decide=(_, a, i) => {
      [
        jar_pen.row(i.jars, [
          jar.f.size.to(a[i.size]),
          jar.f.lid.born(if a[i.size] > 5L { Shut } else { Ajar }),
        ]),
      ]
    },
  )
}

///|
priv struct Adds {
  row : @m.Field[Adds, @m.Id[Row_of], @m.Told]
}

///|
fn adds(name : String) -> @m.Interaction[Adds, Unit, @m.System] {
  @m.interaction(name, who=@m.system, outcome=@m.done(), i => {
    row: i.arg_id("row", row_of.name, @m.anyones()),
  })
}

///|
test "that a row is made in one of several states, and he who asks is not told in which, stands in the listing" {
  let quietly = fills("FillsQuietly", @m.done())
  let and_tells = fills("FillsAndTells", jar.outcome(j => j.lid))
  let (always_shut, by_number) = (adds("AddsShut"), adds("AddsByNumber"))
  let jars = @m.module_(
    "jars",
    [
      jar.part(),
      row_of.part(),
      quietly.part(),
      and_tells.part(),
      always_shut.part(),
      by_number.part(),
    ],
    wires=w => {
      let makes = (lid : Lid) => {
        jar_pen.births(_ => [jar.f.size.from(@m.lit(1L)), jar.f.lid.born(lid)])
      }
      w.when_asked(always_shut, (i, _) => {
        [
          @m.at(row_of, e => @m.by_id(e[i.row]), (_, _) => {
            @m.always(makes(Shut))
          }),
        ]
      })
      w.when_asked(by_number, (i, _) => {
        [
          @m.at(row_of, e => @m.by_id(e[i.row]), (r, _) => {
            @m.when(r[row_of.f.jars].less(@m.lit(3L)), makes(Shut)).otherwise(
              makes(Ajar),
            )
          }),
        ]
      })
    },
  )
  assert_eq(
    told_under(
      "made in one state or another, and whoever asks is not told in which",
      [jars],
    ),
    [
      "AddsByNumber: a Jar, with lid = shut or ajar", "FillsQuietly: a Jar, with lid = shut or ajar",
    ],
  )
}
