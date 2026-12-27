// Rows that are counted to the one that has the same in some columns, with nothing that refers to it: it may be made
// after them, and be gone before them.

///|
struct Sheet {
  who : @m.Field[Sheet, Int64, @m.Fixed]
  week : @m.Field[Sheet, Int64, @m.Fixed]
  entries : @m.Field[Sheet, Int64, @m.Derived]
  hours : @m.Field[Sheet, Int64, @m.Derived]
  last : @m.Field[Sheet, Int64?, @m.Derived]
}

///|
let sheet_pen : @m.Pen[Sheet] = @m.pen(
  @m.name("Sheet"),
  c => {
    who: c.col("who", @m.int),
    week: c.col("week", @m.int),
    entries: c.derived("entries", @m.int),
    hours: c.derived("hours", @m.int),
    last: c.derived("last", @m.opt(@m.int)),
  },
  keys=f => [@m.key([f.who.col(), f.week.col()], or_refuse=taken)],
)

///|
let sheet : @m.Entity[Sheet] = sheet_pen.entity()

///|
struct Entry {
  person : @m.Field[Entry, @m.Id[Person], @m.Link]
  who : @m.Field[Entry, Int64, @m.Mutable]
  /// Without one it is on no sheet.
  week : @m.Field[Entry, Int64?, @m.Mutable]
  hours : @m.Field[Entry, @m.Personal[Int64], @m.Mutable]
  no : @m.Field[Entry, Int64, @m.Fixed]
}

///|
let entry_pen : @m.Pen[Entry] = @m.pen(@m.name("Entry"), c => {
  let person = c.refers("person_id", person.name)
  {
    person,
    who: c.mutable("who", @m.int),
    week: c.mutable("week", @m.opt(@m.int)),
    hours: c.held_by(c.mutable("hours", @m.personal(@m.int)), person),
    no: c.col("no", @m.int),
  }
})

///|
let entry : @m.Entity[Entry] = entry_pen.entity()

///|
/// Where it is done. Nobody waits for another only because both are here.
struct Room {
  no : @m.Field[Room, Int64, @m.Fixed]
}

///|
let room_pen : @m.Pen[Room] = @m.pen(@m.name("Room"), c => {
  no: c.col("no", @m.int),
})

///|
let room : @m.Entity[Room] = room_pen.entity()

///|
struct Files {
  room : @m.Field[Files, @m.Id[Room], @m.Told]
  person : @m.Field[Files, @m.Id[Person], @m.Told]
  entry : @m.Field[Files, @m.Id[Entry], @m.Told]
  who : @m.Field[Files, Int64, @m.Told]
  week : @m.Field[Files, Int64?, @m.Told]
  hours : @m.Field[Files, @m.Personal[Int64], @m.Told]
  no : @m.Field[Files, Int64, @m.Told]
}

///|
fn files(
  name : String,
  does : (Files) -> Array[@m.Step[Files]],
) -> Ruled[Files] {
  let asked : @m.Interaction[Files, Unit, @m.System] = @m.interaction(
    name,
    who=@m.system,
    outcome=@m.done(),
    i => {
      let of = i.arg_id("person_id", person.name, @m.anyones())
      {
        room: i.arg_id("room_id", room.name, @m.anyones()),
        no: i.arg("no", @m.int),
        person: of,
        entry: i.arg_id(
          "entry_id",
          entry.name,
          @m.anyones().on_its_own(why="whoever files is told which"),
        ),
        who: i.arg("who", @m.int),
        week: i.arg("week", @m.opt(@m.int)),
        hours: i.held_by(i.arg("hours", @m.personal(@m.int)), of),
      }
    },
  )
  { asked, does, }
}

///|
fn of_new(e : @m.Event[Room, Files], i : Files) -> @m.Effect[Room, Files] {
  entry_pen.born(_ => {
    [
      entry.f.person.from(e[i.person]),
      entry.f.who.from(e[i.who]),
      entry.f.week.from(e[i.week]),
      entry.f.hours.from(e[i.hours]),
      entry.f.no.from(e[i.no]),
    ]
  })
}

///|
fn new_sheet(e : @m.Event[Room, Files], i : Files) -> @m.Effect[Room, Files] {
  sheet_pen.born(_ => {
    [sheet.f.who.from(e[i.who]), sheet.f.week.from(e[i.week].or(@m.lit(0L)))]
  })
}

///|
let filed : Array[Ruled[Files]] = {
  let here = (
    i : Files,
    place : Int32?,
    does : (@m.Event[Room, Files]) -> Array[@m.Effect[Room, Files]],
  ) => {
    @m.at(room, e => @m.by_id(e[i.room]), (_, e) => {
      let all = does(e)
      at_place(
        sheet_pen,
        place,
        @m.always(room_pen.apply(all[0], more=all[1:].to_owned())),
      )
    })
  }
  let that_sheet = (i : Files, e : @m.Event[Sheet, Files]) => {
    @m.by_key(
      [
        sheet.f.who.matches(e[i.who]),
        sheet.f.week.matches(e[i.week].or(@m.lit(0L))),
      ],
      missing=@m.refuse(taken),
    )
  }
  [
    files("Enters", i => [here(i, None, e => [of_new(e, i)])]),
    // Each of two rules enters one, in this week and in the next.
    files("EntersTwice", i => {
      let in_next = (e : @m.Event[Room, Files]) => {
        entry_pen.born(_ => {
          [
            entry.f.person.from(e[i.person]),
            entry.f.who.from(e[i.who]),
            entry.f.week.from(@m.some(e[i.week].or(@m.lit(0L)) + @m.lit(1L))),
            entry.f.hours.from(e[i.hours]),
            entry.f.no.from(e[i.no]),
          ]
        })
      }
      [here(i, None, e => [of_new(e, i)]), here(i, None, e => [in_next(e)])]
    }),
    files("EntersAndOpens", i => {
      [here(i, None, e => [of_new(e, i), new_sheet(e, i)])]
    }),
    files("OpensAndEnters", i => {
      [here(i, None, e => [new_sheet(e, i), of_new(e, i)])]
    }),
    // By two rules, of which one is said to be the first.
    files("OpensAndThenEnters", i => {
      [
        here(i, Some(0), e => [new_sheet(e, i)]),
        here(i, Some(1), e => [of_new(e, i)]),
      ]
    }),
    // By two rules, of which nothing says which is the first.
    files("OpensWhileItEnters", i => {
      [
        here(i, None, e => [new_sheet(e, i)]),
        here(i, None, e => [of_new(e, i)]),
      ]
    }),
    files("EntersWhileItOpens", i => {
      [
        here(i, None, e => [of_new(e, i)]),
        here(i, None, e => [new_sheet(e, i)]),
      ]
    }),
    files("Shuts", i => {
      [
        @m.at(sheet, e => that_sheet(i, e), (x, _) => {
          @m.always(sheet_pen.apply(x.remove()))
        }),
      ]
    }),
    files("Refiles", i => {
      [
        @m.at(entry, e => @m.by_id(e[i.entry]), (x, e) => {
          @m.always(
            entry_pen.apply(x.set(entry.f.who, e[i.who]), more=[
              x.set(entry.f.week, e[i.week]),
            ]),
          )
        }),
      ]
    }),
    files("Corrects", i => {
      [
        @m.at(entry, e => @m.by_id(e[i.entry]), (x, e) => {
          @m.always(entry_pen.apply(x.set(entry.f.hours, e[i.hours])))
        }),
      ]
    }),
    files("TearsUp", i => {
      [
        @m.at(entry, e => @m.by_id(e[i.entry]), (x, _) => {
          @m.always(entry_pen.apply(x.remove()))
        }),
      ]
    }),
    files("GoesHomeToo", i => {
      [
        @m.at(person, e => @m.by_id(e[i.person]), (x, _) => {
          @m.always(
            person_pen.apply(
              x.moves(person.f.presence, from=[Here], to=Left, or_refuse=taken),
            ),
          )
        }),
      ]
    }),
  ]
}

///|
struct Opens {
  room : @m.Field[Opens, @m.Id[Room], @m.Told]
  who : @m.Field[Opens, Int64, @m.Told]
  week : @m.Field[Opens, Int64, @m.Told]
}

///|
/// It is told of nobody, and so waits for nobody.
let opens : @m.Interaction[Opens, Unit, @m.System] = @m.interaction(
  "Opens",
  who=@m.system,
  outcome=@m.done(),
  i => {
    room: i.arg_id("room_id", room.name, @m.anyones()),
    who: i.arg("who", @m.int),
    week: i.arg("week", @m.int),
  },
)

///|
fn opens_rules(i : Opens, _ : @m.Me[Opens, @m.System]) -> Array[@m.Step[Opens]] {
  [
    @m.at(room, e => @m.by_id(e[i.room]), (_, e) => {
      @m.always(
        room_pen.apply(
          sheet_pen.born(_ => {
            [sheet.f.who.from(e[i.who]), sheet.f.week.from(e[i.week])]
          }),
        ),
      )
    }),
  ]
}

///|
let office : @m.Module = @m.module_(
  "office",
  [
    person.part(),
    room.part(),
    sheet.part(),
    entry.part(),
    opens.part(),
    ..filed.map(i => i.asked.part()),
  ],
  wires=w => {
    w.when_asked(opens, opens_rules)
    filed.each(i => i.wired(w))
    let f = entry.f
    let by = @m.alike(f.who.is_in(sheet.f.who), more=[
      f.week.maybe_is_in(sheet.f.week),
    ])
    let hours = (x : @m.Raw[Entry, @m.Plain]) => {
      x[f.hours].or_erased(@m.lit(0L))
    }
    w.compute(sheet.f.entries, @m.count(entry, by~))
    w.compute(sheet.f.hours, @m.sum(entry, by~, value=hours))
    w.compute(
      sheet.f.last,
      @m.latest(entry, by~, value=hours, order=x => x[f.no]),
    )
  },
)

///|
/// Somebody who has filed five hours in the first week.
priv struct Desk {
  t : @trial.Trial
  room : @m.Id[Room]
  he : @m.Id[Person]
  entry : @m.Id[Entry]
  /// The sheets of others are not his.
  who : Int64
}

///|
async fn desk(t : @trial.Trial, who : Int64, sheet_too~ : Bool) -> Desk {
  let he = t.seed(person, [
    @trial.holds(person.f.no, who),
    @trial.holds(person.f.presence, Here),
  ])
  if sheet_too {
    ignore(
      t.seed(sheet, [
        @trial.holds(sheet.f.who, who),
        @trial.holds(sheet.f.week, 1L),
      ]),
    )
  }
  let room = t.seed(room, [@trial.holds(room.f.no, who)])
  let entry = t.seed(entry, [
    @trial.holds(entry.f.no, 0L),
    @trial.holds(entry.f.person, he),
    @trial.holds(entry.f.who, who),
    @trial.holds(entry.f.week, Some(1L)),
    @trial.holds(entry.f.hours, @m.Personal::of(5L)),
  ])
  { t, room, he, entry, who, }
}

///|
/// What is done, in which week, and how many hours; the more there are, the later it is.
async fn Desk::by(
  self : Desk,
  engine : @engine.Engine,
  what : (String, Int64?, Int64),
) -> String {
  let cap = self.t.under().env.cap
  let cells : @plan.Cells = {
    "room_id": Text(self.room.text(cap)),
    "who": Int(self.who),
    "week": what.1.map_or(@plan.Value::Null, week => Int(week)),
  }
  if what.0 != opens.name {
    cells["person_id"] = Text(self.he.text(cap))
    cells["entry_id"] = Text(self.entry.text(cap))
    cells["hours"] = Int(what.2)
    cells["no"] = Int(what.2)
  }
  let cause : @run.Cause = Asked(
    interaction=what.0,
    by={
      kind: System,
      name: "system",
      id: "the office",
      claims: [],
      layers: [],
      until: None,
    },
    cells~,
    seen={},
  )
  ignore(@engine.dispatch(engine, cause)) catch {
    @run.Stop::Refused(why, ..) => return why.code
    error => raise error
  }
  "done"
}

///|
async fn Desk::does(
  self : Desk,
  what : String,
  week : Int64?,
  hours : Int64,
) -> String {
  self.by(self.t.under(), (what, week, hours))
}

///|
/// His sheets: the week, how many entries are on it, how many hours, and those of the last one.
async fn Desk::sheets(self : Desk) -> String {
  let mine = self.t.rows(sheet).filter(s => s[sheet.f.who] == self.who)
  let mine = mine.map(s => (s[sheet.f.week], s))
  mine.sort_by_key(s => s.0)
  mine
  .map(s => {
    let (week, s) = s
    "\{week}: \{s[sheet.f.entries]} \{s[sheet.f.hours]} \{s[sheet.f.last].map_or("-", n => "\{n}")}"
  })
  .join(", ")
}

///|
async test "a row is counted to the one that has the same, whichever of them was there first" {
  on_each("derived_alike", [office], async fn(t) {
    let d = desk(t, 1L, sheet_too=false)
    // Somebody else has the same week.
    let other = desk(t, 2L, sheet_too=true)
    assert_eq(d.sheets(), "")
    assert_eq(d.does("Enters", Some(1L), 3L), "done")
    assert_eq(d.does("Opens", Some(1L), 0L), "done")
    assert_eq(d.sheets(), "1: 2 8 3")
    assert_eq(d.does("Opens", Some(1L), 0L), "taken")
    assert_eq(d.does("Enters", Some(1L), 4L), "done")
    assert_eq(d.sheets(), "1: 3 12 4")
    // To where there is none, to where there is one, to none, and back.
    assert_eq(d.does("Refiles", Some(2L), 0L), "done")
    assert_eq(d.sheets(), "1: 2 7 4")
    assert_eq(d.does("Opens", Some(2L), 0L), "done")
    assert_eq(d.sheets(), "1: 2 7 4, 2: 1 5 5")
    assert_eq(d.does("Refiles", None, 0L), "done")
    assert_eq(d.sheets(), "1: 2 7 4, 2: 0 0 -")
    assert_eq(d.does("Refiles", Some(1L), 0L), "done")
    assert_eq(d.does("Corrects", None, 6L), "done")
    assert_eq(d.sheets(), "1: 3 13 4, 2: 0 0 -")
    // The entries stay when the sheet goes, and are on the next one.
    assert_eq(d.does("Shuts", Some(1L), 0L), "done")
    assert_eq(d.sheets(), "2: 0 0 -")
    assert_eq(d.does("TearsUp", None, 0L), "done")
    assert_eq(d.does("Opens", Some(1L), 0L), "done")
    assert_eq(d.sheets(), "1: 2 7 4, 2: 0 0 -")
    // Those without a week are on none.
    assert_eq(d.does("Enters", None, 9L), "done")
    assert_eq(d.sheets(), "1: 2 7 4, 2: 0 0 -")
    assert_eq(d.does("GoesHomeToo", None, 0L), "done")
    assert_eq(d.sheets(), "1: 2 0 0, 2: 0 0 -")
    assert_eq(other.sheets(), "1: 1 5 5")
  })
}

///|
async test "one that is made in the same dispatch counts, whether it is made before or after" {
  on_each("derived_alike_both", [office], async fn(t) {
    for
      i, name in [
        "EntersAndOpens", "OpensAndEnters", "OpensAndThenEnters", "OpensWhileItEnters",
        "EntersWhileItOpens",
      ] {
      let d = desk(t, i.to_int64(), sheet_too=false)
      assert_eq(d.does(name, Some(1L), 3L), "done")
      assert_eq((name, d.sheets()), (name, "1: 2 8 3"))
      // Where there is none but that one, whichever rule makes the sheet has by itself found nothing for it.
      let d = desk(t, 10L + i.to_int64(), sheet_too=false)
      assert_eq(d.does("TearsUp", None, 0L), "done")
      assert_eq((name, d.does(name, Some(1L), 3L)), (name, "done"))
      assert_eq((name, d.sheets()), (name, "1: 1 3 3"))
    }
  })
}

///|
/// Two at once: what each does, in which week, and with how many hours. `there`: there is a sheet for the first week.
priv struct Both {
  there : Bool
  first : (String, Int64?, Int64)
  second : (String, Int64?, Int64)
  waits : Bool
  /// It comes out as in neither order where nothing is held for what is counted.
  breaks : Bool
}

///|
let both : Array[Both] = {
  // The hours of the second are the later ones.
  let two = (
    there,
    first : (String, Int64),
    second : (String, Int64),
    waits,
    breaks,
  ) => Both::{
    there,
    first: (first.0, Some(first.1), 3L),
    second: (second.0, Some(second.1), 4L),
    waits,
    breaks,
  }
  [
    two(true, ("Enters", 1L), ("Enters", 1L), true, true),
    two(true, ("TearsUp", 1L), ("Enters", 1L), true, true),
    two(true, ("Refiles", 2L), ("Enters", 1L), true, true),
    // Here the last one is what the first has made in either order, and how many there are is only added to.
    two(true, ("Enters", 1L), ("Refiles", 2L), true, false),
    two(true, ("Enters", 1L), ("Corrects", 1L), true, false),
    two(true, ("Enters", 1L), ("Enters", 2L), false, false),
    // There is no sheet yet that could be held.
    two(false, ("Enters", 1L), ("Opens", 1L), true, true),
    two(false, ("Opens", 1L), ("Enters", 1L), true, true),
    two(false, ("Refiles", 2L), ("Opens", 2L), true, true),
    two(false, ("Opens", 2L), ("Refiles", 2L), true, true),
    two(false, ("Opens", 1L), ("Refiles", 2L), true, true),
    two(false, ("TearsUp", 1L), ("Opens", 1L), true, true),
    two(false, ("Corrects", 1L), ("Opens", 1L), true, true),
    two(false, ("GoesHomeToo", 1L), ("Opens", 1L), true, true),
    two(false, ("Opens", 1L), ("GoesHomeToo", 1L), true, true),
    two(false, ("Opens", 2L), ("Enters", 1L), false, false),
    // Of two rules that enter one each it is held for either.
    two(false, ("EntersTwice", 1L), ("Opens", 1L), true, true),
    two(false, ("EntersTwice", 1L), ("Opens", 2L), true, true),
  ]
}

///|
async test "whoever is counted and whoever makes the one it is counted to come one after the other" {
  @bench.on_postgres("derived_alike_at_once", async fn(url) {
    let t = @trial.Trial::open(
      [office],
      store=@app.postgres(url),
      starts_at=start,
    )
    let program = t.under().env.program
    let without = [
      ..program.keys_for(Counted),
      ..program.rows_for(Total),
      ..program.rows_for(TotalUp),
      ..program.rows_for(RemovedParent),
    ]
    let mut who = 0L
    let wrong = []
    for one in both {
      let new = async fn() {
        who += 1L
        desk(t, who, sheet_too=one.there)
      }
      let orders = []
      for turned in [false, true] {
        let d = new()
        let said = if turned {
          let b = d.by(t.under(), one.second)
          (d.by(t.under(), one.first), b)
        } else {
          let a = d.by(t.under(), one.first)
          (a, d.by(t.under(), one.second))
        }
        orders.push("\{said.0}, \{said.1}: \{d.sheets()}")
      }
      let d = new()
      let (a, b, waited) = two_at_once(t, e => d.by(e, one.first), e => {
        d.by(e, one.second)
      })
      let is_ = "\{a}, \{b}: \{d.sheets()}"
      let name = "\{@debug.to_string((one.there, one.first, one.second))}"
      if waited != one.waits {
        wrong.push(
          "\{name}: \{if waited { "it waited" } else { "nobody waited" }}",
        )
      }
      if !orders.contains(is_) {
        wrong.push(
          "\{name}: it is \{is_}, and the orders come to \{orders.join(" / ")}",
        )
      }
      let d = new()
      let (a, b) = two_without(t, without, e => d.by(e, one.first), e => {
        d.by(e, one.second)
      })
      let is_ = "\{a}, \{b}: \{d.sheets()}"
      if orders.contains(is_) == one.breaks {
        wrong.push("\{name}: without the locks it is \{is_}")
      }
    }
    t.close()
    guard wrong is [] else { fail(wrong.join("\n")) }
  })
}
