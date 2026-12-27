// Rows that are there as long as others are: read by a rule, gone through, counted in turn, and all that at once.

///|
struct Crew {
  no : @m.Field[Crew, Int64, @m.Fixed]
  /// On how many days any of them is there, and what these come to together.
  days : @m.Field[Crew, Int64, @m.Derived]
  sum : @m.Field[Crew, Int64, @m.Derived]
}

///|
let crew_pen : @m.Pen[Crew] = @m.pen(@m.name("Crew"), c => {
  no: c.col("no", @m.int),
  days: c.derived("days", @m.int),
  sum: c.derived("sum", @m.int),
})

///|
let crew : @m.Entity[Crew] = crew_pen.entity()

///|
struct Shift {
  crew : @m.Field[Shift, @m.Id[Crew], @m.Link]
  /// On none as long as nobody has said when.
  day : @m.Field[Shift, Int64?, @m.Mutable]
  hours : @m.Field[Shift, Int64, @m.Mutable]
}

///|
let shift_pen : @m.Pen[Shift] = @m.pen(@m.name("Shift"), c => {
  crew: c.refers("crew_id", crew.name, on_remove=RemoveToo),
  day: c.mutable("day", @m.opt(@m.int)),
  hours: c.mutable("hours", @m.int),
})

///|
let shift : @m.Entity[Shift] = shift_pen.entity()

///|
struct Day {
  crew : @m.Field[Day, @m.Id[Crew], @m.Link]
  day : @m.Field[Day, Int64, @m.Fixed]
  shifts : @m.Field[Day, Int64, @m.Derived]
  hours : @m.Field[Day, Int64, @m.Derived]
  /// How often it was seen, be it before there was such a day; and how many shifts of the crew have as many hours as
  /// the number of the day, on whichever day they are.
  seen : @m.Field[Day, Int64, @m.Derived]
  as_long : @m.Field[Day, Int64, @m.Derived]
}

///|
let day : @m.Entity[Day] = @m.projection(
  @m.name("Day"),
  of=shift,
  many="shifts",
  (g, shifts) => {
    crew: g.by_ref("crew_id", shift.f.crew),
    day: g.maybe_by("day", shift.f.day),
    shifts,
    hours: g.derived("hours", @m.int),
    seen: g.derived("seen", @m.int),
    as_long: g.derived("as_long", @m.int),
  },
)

///|
/// What somebody has seen of a day.
struct Seen_ {
  crew : @m.Field[Seen_, @m.Id[Crew], @m.Link]
  day : @m.Field[Seen_, Int64, @m.Fixed]
  hours : @m.Field[Seen_, Int64, @m.Fixed]
}

///|
let seen__pen : @m.Pen[Seen_] = @m.pen(@m.name("Seen"), c => {
  crew: c.refers("crew_id", crew.name, on_remove=RemoveToo),
  day: c.col("day", @m.int),
  hours: c.col("hours", @m.int),
})

///|
let seen_ : @m.Entity[Seen_] = seen__pen.entity()

///|
/// Of a crew. Each says no more than it needs, for whoever is told of a row waits where that is changed.
struct Plans {
  crew : @m.Field[Plans, @m.Id[Crew], @m.Told]
  day : @m.Field[Plans, Int64, @m.Told]
  hours : @m.Field[Plans, Int64, @m.Told]
}

///|
/// Of one shift.
struct Alters {
  shift : @m.Field[Alters, @m.Id[Shift], @m.Found]
  day : @m.Field[Alters, Int64, @m.Told]
  hours : @m.Field[Alters, Int64, @m.Told]
}

///|
fn[V] shift_of(
  x : @m.Expr[Crew, V, @m.Id[Crew]],
  day : @m.Expr[Crew, V, Int64],
  hours : @m.Expr[Crew, V, Int64],
) -> @m.Then[Crew, V] {
  shift_pen.births(_ => {
    [
      shift.f.crew.from(x),
      shift.f.day.from(@m.some(day)),
      shift.f.hours.from(hours),
    ]
  })
}

///|
let altered : Array[Ruled[Alters]] = {
  let one = (name, does : (Alters) -> Array[@m.Step[Alters]]) => {
    let asked : @m.Interaction[Alters, Unit, @m.System] = @m.interaction(
      name,
      who=@m.system,
      outcome=@m.done(),
      i => {
        shift: i.arg_row("shift_id", shift.name, missing=taken),
        day: i.arg("day", @m.int),
        hours: i.arg("hours", @m.int),
      },
    )
    Ruled::{ asked, does, }
  }
  let it = (
    i : Alters,
    place : Int32?,
    does : (@m.Host[Shift, Alters], @m.Event[Shift, Alters]) -> @m.Effect[
      Shift,
      Alters,
    ],
  ) => {
    @m.at(shift, e => @m.by_id(e[i.shift]), (x, e) => {
      at_place(shift_pen, place, @m.always(shift_pen.apply(does(x, e))))
    })
  }
  [
    one("Drops", i => [it(i, None, (x, _) => x.remove())]),
    // The last of a day goes while another comes.
    one("Swaps", i => {
      [
        @m.at(crew, e => @m.by_id(e[i.shift.then(shift.f.crew)]), (x, e) => {
          shift_pen.in_turn(
            place=0,
            @m.always(shift_of(x.id(), e[i.day], e[i.hours])),
          )
        }),
        it(i, Some(1), (x, _) => x.remove()),
      ]
    }),
    // By the turn of the second there is one day more, and by that it goes.
    one("AddsAndDropsWhereTwo", i => {
      [
        @m.at(crew, e => @m.by_id(e[i.shift.then(shift.f.crew)]), (x, e) => {
          shift_pen.in_turn(
            place=0,
            @m.always(shift_of(x.id(), e[i.day], e[i.hours])),
          )
        }),
        @m.at(shift, e => @m.by_id(e[i.shift]), (x, _) => {
          shift_pen.in_turn(
            place=1,
            @m.when(
              x[shift.f.crew.then(crew.f.days)].more(@m.lit(1L)),
              shift_pen.apply(x.remove()),
            ).otherwise(@m.skip()),
          )
        }),
      ]
    }),
    one("Puts", i => {
      [it(i, None, (x, e) => x.set(shift.f.day, @m.some(e[i.day])))]
    }),
    one("PutsOff", i => [it(i, None, (x, _) => x.set(shift.f.day, @m.none()))]),
    one("Corrects", i => {
      [it(i, None, (x, e) => x.set(shift.f.hours, e[i.hours]))]
    }),
  ]
}

///|
let planned : Array[Ruled[Plans]] = {
  let one = (name, does : (Plans) -> Array[@m.Step[Plans]]) => {
    let asked : @m.Interaction[Plans, Unit, @m.System] = @m.interaction(
      name,
      who=@m.system,
      outcome=@m.done(),
      i => Plans::{
        crew: i.arg_id("crew_id", crew.name, @m.anyones()),
        day: i.arg("day", @m.int),
        hours: i.arg("hours", @m.int),
      },
    )
    Ruled::{ asked, does, }
  }
  let sees = (x : @m.Host[Day, Plans]) => {
    seen__pen.births(_ => {
      [
        seen_.f.crew.from(x[day.f.crew]),
        seen_.f.day.from(x[day.f.day]),
        seen_.f.hours.from(x[day.f.hours]),
      ]
    })
  }
  let adds = (i : Plans, place : Int32?) => {
    @m.at(crew, e => @m.by_id(e[i.crew]), (x, e) => {
      at_place(
        shift_pen,
        place,
        @m.always(shift_of(x.id(), e[i.day], e[i.hours])),
      )
    })
  }
  let that_day = (i : Plans, e : @m.Event[Day, Plans]) => {
    @m.by_key(
      [day.f.crew.matches(e[i.crew]), day.f.day.matches(e[i.day])],
      missing=@m.skip(),
    )
  }
  [
    one("Adds", i => [adds(i, None)]),
    // That somebody has looked is written down whether there is one or not.
    one("Looks", i => {
      [
        @m.at(day, e => that_day(i, e), (x, _) => @m.always(sees(x))),
        @m.at(crew, e => @m.by_id(e[i.crew]), (x, e) => {
          @m.always(
            crew_pen.apply(
              seen__pen.born(_ => {
                [
                  seen_.f.crew.from(x.id()),
                  seen_.f.day.from(e[i.day]),
                  seen_.f.hours.from(@m.lit(0L)),
                ]
              }),
            ),
          )
        }),
      ]
    }),
    // Both begin with what is there, and which of them does its work first is said.
    one("AddsAndLooks", i => {
      [
        adds(i, Some(0)),
        @m.at(day, e => that_day(i, e), (x, _) => {
          shift_pen.in_turn(place=1, @m.always(sees(x)))
        }),
      ]
    }),
    one("LooksThrough", i => {
      [
        @m.each(
          day,
          within=day.f.crew,
          of=e => e[i.crew],
          missing=taken,
          where_=(_, _) => @m.lit(true),
          (x, _) => @m.always(sees(x)),
        ),
      ]
    }),
    one("LooksHowMany", i => {
      [
        @m.at(crew, e => @m.by_id(e[i.crew]), (x, _) => {
          @m.always(
            crew_pen.apply(
              seen__pen.born(_ => {
                [
                  seen_.f.crew.from(x.id()),
                  seen_.f.day.from(x[crew.f.days]),
                  seen_.f.hours.from(x[crew.f.sum]),
                ]
              }),
            ),
          )
        }),
      ]
    }),
    one("Disbands", i => {
      [
        @m.at(crew, e => @m.by_id(e[i.crew]), (x, _) => {
          @m.always(crew_pen.apply(x.remove()))
        }),
      ]
    }),
  ]
}

///|
/// A crew is made, and shifts for it: by the decision, or by a rule in the layer after.
struct Founds {
  no : @m.Field[Founds, Int64, @m.Told]
  many : @m.Field[Founds, Int64, @m.Told]
  crew : @m.Appends[Founds, Crew]
  shifts : @m.Appends[Founds, Shift]
}

///|
let founds : @m.Interaction[Founds, Unit, @m.System] = @m.interaction(
  "Founds",
  who=@m.system,
  outcome=@m.done(),
  i => {
    no: i.arg("no", @m.int),
    many: i.arg("many", @m.int),
    crew: i.appends(crew),
    shifts: i.appends(shift),
  },
  decide=(ctx, args, i) => {
    let mine = crew_pen.numbered(ctx, i.crew, [crew.f.no.to(args[i.no])])
    let out = [mine.row()]
    for n in 0L..<args[i.many] {
      out.push(
        shift_pen.row(i.shifts, [
          shift.f.crew.to(mine.id()),
          shift.f.day.to(Some(n / 2L)),
          shift.f.hours.to(1L),
        ]),
      )
    }
    out
  },
)

///|
let crews : @m.Module = @m.module_(
  "crews",
  [
    crew.part(),
    shift.part(),
    day.part(),
    seen_.part(),
    founds.part(),
    days.part(),
    ..planned.map(i => i.asked.part()),
    ..altered.map(i => i.asked.part()),
  ],
  wires=w => {
    planned.each(i => i.wired(w))
    altered.each(i => i.wired(w))
    // Whoever is made with a number beyond a hundred is there for one shift more.
    w.on(crew.born(), [
      @m.at(crew, _ => @m.own_row(), (x, _) => {
        @m.when(
          x[crew.f.no].more(@m.lit(100L)),
          shift_of(x.id(), @m.lit(9L), @m.lit(2L)),
        ).otherwise(@m.skip())
      }),
    ])
    w.compute(
      day.f.hours,
      @m.sum(
        shift,
        by=@m.alike(shift.f.crew.is_in(day.f.crew), more=[
          shift.f.day.maybe_is_in(day.f.day),
        ]),
        value=x => x[shift.f.hours],
      ),
    )
    w.compute(
      day.f.seen,
      @m.count(
        seen_,
        by=@m.alike(seen_.f.crew.is_in(day.f.crew), more=[
          seen_.f.day.is_in(day.f.day),
        ]),
      ),
    )
    w.compute(
      day.f.as_long,
      @m.count(
        shift,
        by=@m.alike(shift.f.crew.is_in(day.f.crew), more=[
          shift.f.hours.is_in(day.f.day),
        ]),
      ),
    )
    w.compute(crew.f.days, @m.count(day, by=day.f.crew))
    w.compute(crew.f.sum, @m.sum(day, by=day.f.crew, value=x => x[day.f.day]))
  },
)

///|
struct Days {
  day : @m.Field[Days, Int64, @m.Shown]
  hours : @m.Field[Days, Int64, @m.Shown]
}

///|
/// It is asked for as any other row is.
let days : @m.Query[Days] = {
  let all = @m.grant(
    "all",
    of=day,
    to=@m.anyone,
    allows=(d, _) => d[day.f.shifts].more(@m.lit(1L)),
    shows=f => [f.day.see(), f.hours.see()],
  )
  @m.query("Days", of=day, under=[all], at_most=200, q => {
    day: q.shows("day", day.f.day),
    hours: q.shows("hours", day.f.hours),
  })
}

///|
/// A crew with one shift, of five hours on the first day.
priv struct Rota {
  t : @trial.Trial
  crew : @m.Id[Crew]
  shift : @m.Id[Shift]
}

///|
async fn rota(t : @trial.Trial, no : Int64) -> Rota {
  let mine = t.seed(crew, [@trial.holds(crew.f.no, no)])
  let one = t.seed(shift, [
    @trial.holds(shift.f.crew, mine),
    @trial.holds(shift.f.day, Some(1L)),
    @trial.holds(shift.f.hours, 5L),
  ])
  { t, crew: mine, shift: one, }
}

///|
/// What is done, on which day, and how many hours.
async fn Rota::by(
  self : Rota,
  engine : @engine.Engine,
  what : (String, Int64, Int64),
) -> String {
  let cap = self.t.under().env.cap
  let cells : @plan.Cells = { "day": Int(what.1), "hours": Int(what.2) }
  if altered.iter().any(i => i.asked.name == what.0) {
    cells["shift_id"] = Text(self.shift.text(cap))
  } else {
    cells["crew_id"] = Text(self.crew.text(cap))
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
async fn Rota::does(self : Rota, what : String, day : Int64, n : Int64) -> Unit {
  assert_eq(self.by(self.t.under(), (what, day, n)), "done")
}

///|
/// The days there are, with how many shifts and hours; what the crew has of them; and what was seen.
async fn Rota::rows(self : Rota) -> String {
  // What others tell of a day is as it comes of counting them.
  for d in self.t.rows(day) {
    let (its, no) = (d[day.f.crew], d[day.f.day])
    let seen = self.t
      .rows(seen_)
      .filter(s => s[seen_.f.crew] == its && s[seen_.f.day] == no)
      .length()
    let as_long = self.t
      .rows(shift)
      .filter(s => s[shift.f.crew] == its && s[shift.f.hours] == no)
      .length()
    assert_eq(
      "\{no}: \{d[day.f.seen]} \{d[day.f.as_long]}",
      "\{no}: \{seen} \{as_long}",
    )
  }
  let days = self.t
    .rows(day)
    .filter(d => d[day.f.crew] == self.crew)
    .map(d => "\{d[day.f.day]}: \{d[day.f.shifts]} \{d[day.f.hours]}")
  days.sort()
  let of = match self.t.row(crew, self.crew) {
    Some(c) => "\{c[crew.f.days]} \{c[crew.f.sum]}"
    None => "gone"
  }
  let seen = self.t
    .rows(seen_)
    .filter(s => s[seen_.f.crew] == self.crew)
    .map(s => "\{s[seen_.f.day]}: \{s[seen_.f.hours]}")
  seen.sort()
  "\{days.join(", ")} | \{of} | \{seen.join(", ")}"
}

///|
/// The id of the only day there is of this crew.
async fn Rota::only_day(self : Rota) -> String {
  let all = self.t.rows(day).filter(d => d[day.f.crew] == self.crew)
  guard all is [one] else { fail("\{all.length()} days") }
  one.id().text(self.t.under().env.cap)
}

///|
async test "it is there with the first and gone with the last, and the next one is the same again" {
  on_each("derived_stands", [crews], async fn(t) {
    let r = rota(t, 1L)
    let other = rota(t, 2L)
    assert_eq(r.rows(), "1: 1 5 | 1 1 | ")
    let first = r.only_day()
    r.does("Adds", 1L, 3L)
    assert_eq(r.rows(), "1: 2 8 | 1 1 | ")
    r.does("Adds", 2L, 4L)
    assert_eq(r.rows(), "1: 2 8, 2: 1 4 | 2 3 | ")
    // From one day to another, to one of which there is none yet, and to none at all.
    r.does("Puts", 2L, 0L)
    assert_eq(r.rows(), "1: 1 3, 2: 2 9 | 2 3 | ")
    r.does("Puts", 7L, 0L)
    assert_eq(r.rows(), "1: 1 3, 2: 1 4, 7: 1 5 | 3 10 | ")
    r.does("PutsOff", 0L, 0L)
    assert_eq(r.rows(), "1: 1 3, 2: 1 4 | 2 3 | ")
    r.does("Corrects", 0L, 6L)
    assert_eq(r.rows(), "1: 1 3, 2: 1 4 | 2 3 | ")
    // The only one goes, and is there again by the same id.
    assert_true(first != other.only_day())
    other.does("PutsOff", 0L, 0L)
    assert_eq(other.rows(), " | 0 0 | ")
    other.does("Puts", 1L, 0L)
    assert_eq(other.rows(), "1: 1 5 | 1 1 | ")
    let id = other.only_day()
    other.does("Swaps", 1L, 9L)
    assert_eq(other.rows(), "1: 1 9 | 1 1 | ")
    assert_eq(other.only_day(), id)
    // With the crew all shifts go, and all days with them.
    r.does("Disbands", 0L, 0L)
    assert_eq(r.rows(), " | gone | ")
    assert_eq(t.rows(day).length(), 1)
  })
}

///|
async test "a rule finds it by its key and among those of a set, also one that this very dispatch has made" {
  on_each("derived_stands_seen", [crews], async fn(t) {
    let r = rota(t, 1L)
    r.does("Looks", 1L, 0L)
    // There is none, and so there is nothing to see.
    r.does("Looks", 2L, 0L)
    assert_eq(r.rows(), "1: 1 5 | 1 1 | 1: 0, 1: 5, 2: 0")
    r.does("AddsAndLooks", 2L, 4L)
    assert_eq(r.rows(), "1: 1 5, 2: 1 4 | 2 3 | 1: 0, 1: 5, 2: 0, 2: 4")
    r.does("LooksThrough", 0L, 0L)
    assert_eq(
      r.rows(),
      "1: 1 5, 2: 1 4 | 2 3 | 1: 0, 1: 5, 1: 5, 2: 0, 2: 4, 2: 4",
    )
    r.does("LooksHowMany", 0L, 0L)
    assert_eq(
      r.rows(),
      "1: 1 5, 2: 1 4 | 2 3 | 1: 0, 1: 5, 1: 5, 2: 0, 2: 3, 2: 4, 2: 4",
    )
    // A shift of another day has as many hours as this one is called, and was there before it.
    r.does("Adds", 4L, 1L)
    assert_eq(
      r.rows(),
      "1: 1 5, 2: 1 4, 4: 1 1 | 3 7 | 1: 0, 1: 5, 1: 5, 2: 0, 2: 3, 2: 4, 2: 4",
    )
  })
}

///|
async test "a rule that comes later goes by how many there are by then" {
  on_each("derived_stands_by_then", [crews], async fn(t) {
    let r = rota(t, 1L)
    r.does("AddsAndDropsWhereTwo", 1L, 3L)
    assert_eq(r.rows(), "1: 2 8 | 1 1 | ")
    r.does("AddsAndDropsWhereTwo", 2L, 4L)
    assert_eq(r.rows(), "1: 1 3, 2: 1 4 | 2 3 | ")
    // That there may be one more by then is known from the start, and what goes is held with all the rest.
    assert_eq(t.under().layer_notes().filter(n => n.has_prefix("held late")), [])
  })
}

///|
async test "it is made along with those it points at, and is asked for as any other" {
  on_each("derived_stands_new", [crews], async fn(t) {
    let system = t.door().system("the office")
    let page = async fn() {
      let page = t
        .app()
        .ask(
          days,
          by=t.door().visitor(until=start.plus(@m.days(1)), claims=[]),
          [],
        )
      let out = page.rows.map(r => (r[days.f.day], r[days.f.hours]))
      out.sort()
      out
    }
    for no in [5L, 105L] {
      ignore(
        t
        .app()
        .dispatch(founds, by=system, [founds.f.no.to(no), founds.f.many.to(3L)]),
      )
      let crews = t.rows(crew).filter(c => c[crew.f.no] == no)
      guard crews is [mine] else { fail("one crew") }
      let its = t
        .rows(day)
        .filter(d => d[day.f.crew] == mine.id())
        .map(d => (d[day.f.day], d[day.f.shifts], d[day.f.hours]))
      its.sort()
      if no == 5L {
        assert_eq(its, [(0L, 2L, 2L), (1L, 1L, 1L)])
        assert_eq((mine[crew.f.days], mine[crew.f.sum]), (2L, 1L))
        assert_eq(page(), [(0L, 2L)])
      } else {
        assert_eq(its, [(0L, 2L, 2L), (1L, 1L, 1L), (9L, 1L, 2L)])
        assert_eq((mine[crew.f.days], mine[crew.f.sum]), (3L, 10L))
        assert_eq(page(), [(0L, 2L), (0L, 2L)])
      }
    }
  })
}

///|
/// Two at once: what each does, on which day, and with how many hours.
priv struct Pair {
  first : (String, Int64, Int64)
  second : (String, Int64, Int64)
  waits : Bool
  /// Where nothing is held for what is computed, it comes out as in neither order, or not at all. Not tried where one of them only
  /// looks: it then sees what there was before.
  breaks : Bool
}

///|
let pairs_ : Array[Pair] = {
  let two = (first : (String, Int64), second : (String, Int64), waits, breaks) => Pair::{
    first: (first.0, first.1, 3L),
    second: (second.0, second.1, 4L),
    waits,
    breaks,
  }
  [
    // The last goes while one comes.
    two(("Drops", 1L), ("Adds", 1L), true, true),
    two(("Adds", 1L), ("Drops", 1L), true, true),
    two(("PutsOff", 1L), ("Adds", 1L), true, true),
    // Both would be the first.
    two(("Adds", 2L), ("Adds", 2L), true, true),
    two(("Puts", 2L), ("Adds", 2L), true, true),
    // Whoever looks finds it as it is before the other or after.
    two(("Looks", 1L), ("Drops", 1L), true, false),
    two(("Drops", 1L), ("Looks", 1L), true, false),
    two(("Looks", 2L), ("Adds", 2L), true, false),
    two(("Adds", 2L), ("Looks", 2L), true, false),
    two(("LooksThrough", 0L), ("Adds", 2L), true, false),
    two(("Adds", 2L), ("LooksThrough", 0L), true, false),
    two(("Drops", 1L), ("LooksThrough", 0L), true, false),
    two(("LooksThrough", 0L), ("Drops", 1L), true, false),
    two(("Adds", 2L), ("LooksHowMany", 0L), true, false),
    two(("Drops", 1L), ("LooksHowMany", 0L), true, false),
    two(("Adds", 2L), ("Disbands", 0L), true, false),
    two(("Disbands", 0L), ("Adds", 1L), true, false),
  ]
}

///|
async test "whoever is the first or the last and whoever goes by what is there come one after the other" {
  @bench.on_postgres("derived_stands_at_once", async fn(url) {
    let t = @trial.Trial::open(
      [crews],
      store=@app.postgres(url),
      starts_at=start,
    )
    let program = t.under().env.program
    let without = [
      ..program.keys_for(Counted),
      ..program.rows_for(Total),
      ..program.rows_for(TotalUp),
      ..program.rows_for(RemovedParent),
      // Somebody goes through all days of a crew, and the crew is asked whether it is there.
      ..program.rows_for(SweepEnter),
      ..program.rows_for(HostAsked),
    ]
    let mut no = 0L
    let wrong = []
    let end = async fn(
      said : async () -> (String, String),
      r : Rota,
    ) -> String {
      try {
        let (a, b) = said()
        "\{a}, \{b}: \{r.rows()}"
      } catch {
        // Two would be one row, and the database has only one.
        @run.Stop::Broken(_) => "stopped"
        error => raise error
      }
    }
    for one in pairs_ {
      let new = async fn() {
        no += 1L
        rota(t, no)
      }
      let orders = []
      for turned in [false, true] {
        let r = new()
        orders.push(
          end(
            () => {
              if turned {
                let b = r.by(t.under(), one.second)
                (r.by(t.under(), one.first), b)
              } else {
                let a = r.by(t.under(), one.first)
                (a, r.by(t.under(), one.second))
              }
            },
            r,
          ),
        )
      }
      let name = @debug.to_string((one.first, one.second))
      let r = new()
      let mut waited = false
      let is_ = end(
        () => {
          let (a, b, w) = two_at_once(t, e => r.by(e, one.first), e => {
            r.by(e, one.second)
          })
          waited = w
          (a, b)
        },
        r,
      )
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
      guard one.breaks else { continue }
      let r = new()
      let is_ = end(
        () => {
          two_without(t, without, e => r.by(e, one.first), e => {
            r.by(e, one.second)
          })
        },
        r,
      )
      if orders.contains(is_) {
        wrong.push(
          "\{name}: without the locks it is \{is_}, and the orders come to \{orders.join(" / ")}",
        )
      }
    }
    t.close()
    guard wrong is [] else { fail(wrong.join("\n")) }
  })
}
