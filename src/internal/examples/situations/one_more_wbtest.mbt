// A decision looks at the crates of a dock that are done, and what follows from it brings one more among them. That
// has to be counted once more after it has come in, by something that refuses, or the dispatch stops. What becomes
// of that where a crate that was to come in is gone before its turn, where the one that has come in is gone again,
// where it causes rules itself, and where the number of one that is gone is given to another.

///|
struct Dock {
  n : @m.Field[Dock, Int64, @m.Mutable]
  /// How many crates are done, what they weigh, and how many of them are heavy.
  done : @m.Field[Dock, Int64, @m.Derived]
  weight : @m.Field[Dock, Int64, @m.Derived]
  heavy : @m.Field[Dock, Int64, @m.Derived]
}

///|
/// What is asked of a dock.
type OfDock = (Dock) -> @m.Check[Dock]

///|
fn at_most(
  total : (Dock) -> @m.Field[Dock, Int64, @m.Derived],
  most : Int64,
) -> OfDock {
  d => @m.check(x => x[total(d)].at_most(@m.lit(most)), or_refuse=no)
}

///|
fn dock_(asks : Array[OfDock]) -> @m.Pen[Dock] {
  @m.pen(
    @m.name("Dock"),
    c => {
      n: c.mutable("n", @m.int),
      done: c.derived("done", @m.int),
      weight: c.derived("weight", @m.int),
      heavy: c.derived("heavy", @m.int),
    },
    checks=d => asks.map(ask => ask(d)),
  )
}

///|
let dock_pen : @m.Pen[Dock] = dock_([])

///|
let dock : @m.Entity[Dock] = dock_pen.entity()

///|
struct Crate {
  dock : @m.Field[Crate, @m.Id[Dock], @m.Link]
  on : @m.Field[Crate, @m.Id[Crate]?, @m.Link]
  k : @m.Field[Crate, Int64, @m.Fixed]
  n : @m.Field[Crate, Int64, @m.Mutable]
  st : @m.Field[Crate, St, @m.Staged]
}

///|
let crate_name : @m.Name[Crate] = @m.name("Crate")

///|
/// One that stands on another goes along with it.
let crate__pen : @m.Pen[Crate] = @m.pen(
  crate_name,
  c => {
    dock: c.refers("dock_id", dock.name),
    on: c.refers_opt("on_id", crate_name, on_remove=@m.RemoveToo),
    k: c.col("k", @m.int),
    n: c.mutable("n", @m.int),
    st: c.state("st", all=all_st, born=[P, D]),
  },
  keys=c => [@m.key([c.dock.col(), c.k.col()], or_refuse=no)],
)

///|
let crate_ : @m.Entity[Crate] = crate__pen.entity()

///|
struct Inspect {
  dock : @m.Field[Inspect, @m.Id[Dock], @m.Told]
  one : @m.Field[Inspect, @m.Id[Crate], @m.Found]
  done : @m.ProtectsSet[Inspect, Crate, Dock]
}

///|
/// It looks at all crates of the dock that are done, and lets everything through.
let inspect : @m.Interaction[Inspect, Unit, @m.System] = @m.interaction(
  "Inspect",
  who=@m.system,
  outcome=@m.done(),
  i => {
    dock: i.arg_id("dock_id", dock.name, @m.anyones()),
    one: i.arg_row("one", crate_name, missing=no, on_its_own="an example"),
    done: i.protects_set(
      crate_,
      within=c => c.dock,
      where_=(c, _) => c[crate_.f.st].among([D]),
      c => [c.k.col()],
    ),
  },
  decide=(ctx, args, i) => {
    ignore(ctx.all(i.done, args[i.dock]))
    []
  },
)

///|
/// There are crates 1, 2 and so on in these states, and the last stands on the first if `stacked`. The caller names
/// the first. What comes of it: number, n and state of each crate that is left, and the n of the dock; or which
/// crate has come in and not been counted; or the message.
async fn inspected(
  name : String,
  expect : String,
  crates : Array[St],
  stacked~ : Bool = false,
  asks~ : Array[OfDock] = [],
  weigh~ : Array[Int64] = [],
  wires : (@m.Wiring) -> Unit,
) -> Unit {
  let f = crate_.f
  // What a rule writes into a dock it writes with the pen of the one that is declared here.
  let its = if asks is [] { dock } else { dock_(asks).entity() }
  let mod = @m.module_("docks", [its.part(), crate_.part(), inspect.part()], wires=w => {
    let d = dock.f
    w.compute(
      d.done,
      @m.count(crate_, by=f.dock, where_=x => x[f.st].among([D])),
    )
    w.compute(
      d.weight,
      @m.sum(crate_, by=f.dock, value=x => x[f.n], where_=x => {
        x[f.st].among([D])
      }),
    )
    w.compute(
      d.heavy,
      @m.count(crate_, by=f.dock, where_=x => {
        x[f.st].among([D]) & x[f.n].at_least(@m.lit(5L))
      }),
    )
    wires(w)
  })
  on_both(name, expect, async fn(store) {
    let t = @trial.Trial::open([mod], store~, starts_at=start, numbered=true)
    let here = t.seed(dock, [@trial.holds(dock.f.n, 0L)])
    let ids : Array[@m.Id[Crate]] = []
    for i, st in crates {
      ids.push(
        t.seed(crate_, [
          @trial.holds(f.dock, here),
          @trial.holds(
            f.on,
            if stacked && i == crates.length() - 1 {
              Some(ids[0])
            } else {
              None
            },
          ),
          @trial.holds(f.k, (i + 1).to_int64()),
          @trial.holds(f.n, weigh.get(i).unwrap_or(0L)),
          @trial.holds(f.st, st),
        ]),
      )
    }
    let out = try {
      ignore(
        t
        .app()
        .dispatch(inspect, by=t.door().system("c"), [
          inspect.f.dock.to(here),
          inspect.f.one.to(ids[0]),
        ]),
      )
      let left = found(
        t,
        "SELECT \"k\", \"n\", \"st\" FROM \{@names.table("Crate")} ORDER BY 1",
      )
      "\{left} | \{found(t, "SELECT \"n\" FROM \{@names.table("Dock")}")}"
    } catch {
      @app.Broken(why) =>
        match why.find("it went by all Crate of ") {
          Some(at) => {
            guard why[at:].find(" has added ") is Some(from) else { why }
            let from = at + from + 11
            let id = why[from:from + why[from:].find(";").unwrap()]
            let old = found(
              t,
              "SELECT \"k\" FROM \{@names.table("Crate")} WHERE \"id\" = '\{id}'",
            )
            "stops: \{if old == "" { "a new one" } else { "crate \{old}" }}"
          }
          None => why
        }
      @m.Refused(code~, ..) => "refused: \{code}"
      error => "\{error}"
    }
    t.close()
    "\{out}\{held_late(t)}"
  })
}

///|
type OfCrate = (@m.Host[Crate, Inspect], @m.Event[Crate, Inspect]) -> @m.Cases[
  Crate,
  Inspect,
]

///|
/// Goes through all crates of the dock, by their numbers.
fn each_crate(i : Inspect, cases : OfCrate, place? : Int32) -> @m.Step[Inspect] {
  let f = crate_.f
  @m.each(
    crate_,
    within=f.dock,
    of=e => e[i.dock],
    where_=(_, _) => @m.lit(true),
    through=crate__pen.rows_in_turn(by=[f.k.rising()]),
    (x, e) => in_its_turn(crate__pen, place, cases(x, e)),
  )
}

///|
fn[V] finishes(x : @m.Host[Crate, V]) -> @m.Then[Crate, V] {
  crate__pen.apply(x.moves(crate_.f.st, from=[P], to=D, or_refuse=no))
}

///|
/// The first crate goes and takes the third along, which stands on it. Only what still has a turn comes in.
async test "one more: a crate that is gone when its turn has come does not come in" {
  let f = crate_.f
  let goes = async fn(
    name : String,
    expect : String,
    stacked : Bool,
    asks : Array[OfDock],
    second : Bool,
  ) {
    inspected(name, expect, [P, P, P], stacked~, asks~, w => {
      w.when_asked(inspect, (i, _) => {
        [
          each_crate(i, (x, _) => {
            @m.when(x[f.k].less(@m.lit(2L)), crate__pen.apply(x.remove()))
            .when(
              x[f.k].less(@m.lit(3L)),
              if second {
                finishes(x)
              } else {
                @m.skip(why="it is not to be done")
              },
            )
            .otherwise(finishes(x))
          }),
        ]
      })
    })
  }
  goes("only the one that is gone was to come in", "2 0 p | 0", true, [], false)
  goes("it is not gone", "stops: crate 3", false, [], false)
  goes("the second comes in", "stops: crate 2", true, [], true)
  goes("and is counted", "2 0 d | 0", true, [at_most(d => d.done, 1L)], true)
  goes(
    "and is one too many",
    "refused: NOT_FROM_THERE",
    true,
    [at_most(d => d.done, 0L)],
    true,
  )
}

///|
/// The first crate comes in, and that causes two rules: the first removes it, the second is `second`.
async test "one more: the crate that has come in is gone when the rule it has caused comes to its turn" {
  let f = crate_.f
  let goes = async fn(
    name : String,
    expect : String,
    removed : Bool,
    second : @m.Step[Crate]?,
  ) {
    inspected(name, expect, [P, P], w => {
      w.when_asked(inspect, (i, _) => {
        [
          @m.at(crate_, e => @m.by_id(e[i.one]), (x, _) => {
            @m.always(finishes(x))
          }),
        ]
      })
      let steps : Array[@m.Step[Crate]] = []
      if removed {
        steps.push(
          @m.at(crate_, _ => @m.own_row(), (x, _) => {
            in_its_turn(
              crate__pen,
              Some(0),
              @m.always(crate__pen.apply(x.remove())),
            )
          }),
        )
      }
      if second is Some(second) {
        steps.push(second)
      }
      if !(steps is []) {
        w.on(f.st.enters(D), steps)
      }
    })
  }
  let of_dock = @m.at(dock, e => @m.by_id(e[f.dock]), (x, e) => {
    // It meets the first in the crate, and itself in the dock where another crate has caused it.
    crate__pen.in_turn(
      place=1,
      dock_pen.in_turn(
        place=1,
        @m.always(dock_pen.apply(x.set(dock.f.n, e.was(f.n) + @m.lit(7L)))),
      ),
    )
  })
  let of_itself = @m.at(crate_, _ => @m.own_row(), (x, _) => {
    in_its_turn(
      crate__pen,
      Some(1),
      @m.always(crate__pen.apply(x.set(f.n, @m.lit(9L)))),
    )
  })
  goes("it stays", "stops: crate 1", false, None)
  // Then there is none more among those the decision has gone by.
  goes("it is gone", "2 0 p | 0", true, None)
  goes(
    "a rule about the dock is done all the same",
    "2 0 p | 7",
    true,
    Some(of_dock),
  )
  goes(
    "a rule about the crate itself cannot be done, and says so before anything is counted",
    "docks: Crate.st enters d#2: the Crate that caused it is gone by the time the rule comes to it (a rule about another row reads what stood in it then with `was`)",
    true,
    Some(of_itself),
  )
}

///|
/// A new crate is not done yet, and what it causes itself finishes it.
async test "one more: a new crate comes in by the rule it has caused itself" {
  let f = crate_.f
  let goes = async fn(name : String, expect : String, asks : Array[OfDock]) {
    inspected(name, expect, [P], asks~, w => {
      w.when_asked(inspect, (i, _) => {
        [
          @m.at(dock, e => @m.by_id(e[i.dock]), (_, e) => {
            @m.always(
              crate__pen.births(_ => {
                [
                  f.dock.from(e[i.dock]),
                  f.on.from(@m.none()),
                  f.k.from(@m.lit(5L)),
                  f.n.from(@m.lit(0L)),
                  f.st.born(P),
                ]
              }),
            )
          }),
        ]
      })
      w.on(crate_.born(), [
        @m.at(crate_, _ => @m.own_row(), (x, _) => @m.always(finishes(x))),
      ])
    })
  }
  goes("nothing counts it", "stops: a new one", [])
  goes("it is counted", "1 0 p, 5 0 d | 0", [at_most(d => d.done, 1L)])
  goes("it is one too many", "refused: NOT_FROM_THERE", [
    at_most(d => d.done, 0L),
  ])
}

///|
/// The decision has seen crate 1. That is removed, and another is made with its number: it is another crate all the
/// same, and the decision has not seen that one.
async test "one more: another crate has the number of one that was there" {
  let f = crate_.f
  let goes = async fn(
    name : String,
    expect : String,
    makers : Int32,
    first : St,
    asks : Array[OfDock],
  ) {
    inspected(name, expect, [first], asks~, w => {
      w.when_asked(inspect, (i, _) => {
        let makes = (place : Int32) => {
          @m.at(
            crate_,
            e => {
              crate__pen.or_born(
                [f.dock.matches(e[i.dock]), f.k.matches(@m.lit(1L))],
                [f.on.from(@m.none()), f.n.from(@m.lit(0L)), f.st.born(D)],
              )
            },
            (x, _) => {
              in_its_turn(
                crate__pen,
                Some(place),
                @m.always(
                  crate__pen.apply(x.set(f.n, @m.lit(place.to_int64()))),
                ),
              )
            },
          )
        }
        [
          @m.at(crate_, e => @m.by_id(e[i.one]), (x, _) => {
            in_its_turn(
              crate__pen,
              Some(0),
              @m.always(crate__pen.apply(x.remove())),
            )
          }),
          ..Array::makei(makers, n => makes(n + 1)),
        ]
      })
    })
  }
  goes("it is only removed", " | 0", 0, D, [])
  goes("one more, and one less", "stops: a new one", 1, D, [])
  goes("it is counted", "1 1 d | 0", 1, D, [at_most(d => d.done, 1L)])
  // Two rules find or make it: the first makes it, and the second finds that one.
  goes("two rules, one crate", "stops: a new one", 2, D, [])
  goes("two rules, one crate, counted", "1 2 d | 0", 2, D, [
    at_most(d => d.done, 1L),
  ])
  goes("the one before was not done", "stops: a new one", 2, P, [])
}

///|
/// The first crate goes, and another comes in with the number 9 that weighs `comes`.
async fn swapped(
  name : String,
  expect : String,
  asks : Array[OfDock],
  weighs~ : Int64,
  comes~ : Int64,
) -> Unit {
  let f = crate_.f
  inspected(name, expect, [D], asks~, weigh=[weighs], w => {
    w.when_asked(inspect, (i, _) => {
      [
        @m.at(crate_, e => @m.by_id(e[i.one]), (x, _) => {
          in_its_turn(
            crate__pen,
            Some(0),
            @m.always(crate__pen.apply(x.remove())),
          )
        }),
        @m.at(dock, e => @m.by_id(e[i.dock]), (_, e) => {
          in_its_turn(
            crate__pen,
            Some(1),
            @m.always(
              crate__pen.births(_ => {
                [
                  f.dock.from(e[i.dock]),
                  f.on.from(@m.none()),
                  f.k.from(@m.lit(9L)),
                  f.n.from(@m.lit(comes)),
                  f.st.born(D),
                ]
              }),
            ),
          )
        }),
      ]
    })
  })
}

///|
/// One goes and one comes, so there are as many as before. What is asked of the dock is asked all the same, and of
/// how it is with the new one: that lets through only what holds then, and only where the new one is counted.
async test "one more and one less: what is asked is asked of how it is then" {
  let done = at_most(d => d.done, 1L)
  swapped("as many", "9 7 d | 0", [done], weighs=7L, comes=7L)
  swapped("nothing is asked", "stops: a new one", [], weighs=7L, comes=7L)
  // As many, and the new one is too heavy.
  let light = at_most(d => d.weight, 7L)
  swapped(
    "it weighs more",
    "refused: NOT_FROM_THERE",
    [done, light],
    weighs=7L,
    comes=8L,
  )
  swapped("it weighs less", "9 6 d | 0", [done, light], weighs=7L, comes=6L)
  // As many heavy ones. The new one is counted among them, or there is none of them before and after.
  let heavy = at_most(d => d.heavy, 1L)
  swapped("both are heavy", "9 7 d | 0", [heavy], weighs=7L, comes=7L)
  swapped("neither is heavy", "stops: a new one", [heavy], weighs=1L, comes=1L)
}

///|
/// That a rule removes a row the decision has gone by is what the rule says, as where it writes another value over
/// one: two have signed, so it is done, and the signatures are taken in. Nobody has to count them again. What is
/// asked of the rows that are left is asked all the same, and of how it is when they are gone.
async test "one less: a rule removes what the decision has gone by" {
  let f = crate_.f
  // The first makes up for the second.
  let goes = async fn(
    name : String,
    expect : String,
    all : Bool,
    asks : Array[OfDock],
  ) {
    inspected(name, expect, [D, D, P], asks~, weigh=[-2L, 2L, 0L], w => {
      w.when_asked(inspect, (i, _) => {
        [
          each_crate(i, (x, _) => {
            let last = if all { 3L } else { 2L }
            @m.when(x[f.k].less(@m.lit(last)), crate__pen.apply(x.remove())).otherwise(
              @m.skip(why="it stays"),
            )
          }),
        ]
      })
    })
  }
  goes("nothing is asked", "2 2 d, 3 0 p | 0", false, [])
  goes("both are gone", "3 0 p | 0", true, [])
  goes("the one that is left may weigh that", "2 2 d, 3 0 p | 0", false, [
    at_most(d => d.weight, 2L),
  ])
  let even = at_most(d => d.weight, 0L)
  goes("it may not", "refused: NOT_FROM_THERE", false, [even])
  goes("there is none left that weighs anything", "3 0 p | 0", true, [even])
}
