// A decision looks at the crates of a dock that are done, and what follows from it brings one more among them. That
// has to be counted once more after it has come in, by something that refuses, or the dispatch stops. What becomes
// of that where a crate that was to come in is gone before its turn, where the one that has come in is gone again,
// where it causes rules itself, and where the number of one that is gone is given to another.

///|
struct Dock {
  n : @m.Field[Dock, Int64, @m.Mutable]
  done : @m.Field[Dock, Int64, @m.Derived]
}

///|
/// `most`: how many may be done, where that is asked.
fn dock_(most? : Int64) -> @m.Entity[Dock] {
  @m.entity(
    @m.name("Dock"),
    c => { n: c.mutable("n", @m.int), done: c.derived("done", @m.int), },
    checks=b => {
      match most {
        Some(most) =>
          [@m.check(x => x[b.done].at_most(@m.lit(most)), or_refuse=no)]
        None => []
      }
    },
  )
}

///|
let dock : @m.Entity[Dock] = dock_()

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
let crate_ : @m.Entity[Crate] = @m.entity(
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
  does=(_, _) => [],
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
  most? : Int64,
  wires : (@m.Wiring) -> Unit,
) -> Unit {
  let f = crate_.f
  let mod = @m.module_(
    "docks",
    [dock_(most?).part(), crate_.part(), inspect.part()],
    wires=w => {
      w.compute(
        dock.f.done,
        @m.count(crate_, by=f.dock, where_=x => x[f.st].among([D])),
      )
      wires(w)
    },
  )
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
          @trial.holds(f.n, 0L),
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
  at_place(
    @m.each(
      crate_,
      within=f.dock,
      of=e => e[i.dock],
      where_=(_, _) => @m.lit(true),
      order_by=[f.k.rising()],
      cases,
    ),
    place,
    crate_,
  )
}

///|
fn[V] finishes(x : @m.Host[Crate, V]) -> @m.Then[Crate, V] {
  @m.apply(x.moves(crate_.f.st, from=[P], to=D, or_refuse=no))
}

///|
/// The first crate goes and takes the third along, which stands on it. Only what still has a turn comes in.
async test "one more: a crate that is gone when its turn has come does not come in" {
  let f = crate_.f
  let goes = async fn(
    name : String,
    expect : String,
    stacked : Bool,
    most : Int64?,
    second : Bool,
  ) {
    inspected(name, expect, [P, P, P], stacked~, most?, w => {
      w.when_asked(inspect, (i, _) => {
        [
          each_crate(i, (x, _) => {
            @m.when(x[f.k].less(@m.lit(2L)), @m.apply(x.remove()))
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
  goes(
    "only the one that is gone was to come in",
    "2 0 p | 0",
    true,
    None,
    false,
  )
  goes("it is not gone", "stops: crate 3", false, None, false)
  goes("the second comes in", "stops: crate 2", true, None, true)
  goes("and is counted", "2 0 d | 0", true, Some(1L), true)
  goes("and is one too many", "refused: NOT_FROM_THERE", true, Some(0L), true)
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
          at_place(
            @m.at(crate_, _ => @m.own_row(), (x, _) => {
              @m.always(@m.apply(x.remove()))
            }),
            Some(0),
            crate_,
          ),
        )
      }
      if second is Some(second) {
        steps.push(at_place(second, Some(1), crate_))
      }
      if !(steps is []) {
        w.on(f.st.enters(D), steps)
      }
    })
  }
  let of_dock = @m.at(dock, e => @m.by_id(e[f.dock]), (x, e) => {
    @m.always(@m.apply(x.set(dock.f.n, e.was(f.n) + @m.lit(7L))))
  })
  let of_itself = @m.at(crate_, _ => @m.own_row(), (x, _) => {
    @m.always(@m.apply(x.set(f.n, @m.lit(9L))))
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
  let goes = async fn(name : String, expect : String, most : Int64?) {
    inspected(name, expect, [P], most?, w => {
      w.when_asked(inspect, (i, _) => {
        [
          @m.at(dock, e => @m.by_id(e[i.dock]), (_, e) => {
            @m.always(
              @m.apply(
                @m.born(crate_, _ => {
                  [
                    f.dock.from(e[i.dock]),
                    f.on.from(@m.none()),
                    f.k.from(@m.lit(5L)),
                    f.n.from(@m.lit(0L)),
                    f.st.born(P),
                  ]
                }),
              ),
            )
          }),
        ]
      })
      w.on(crate_.born(), [
        @m.at(crate_, _ => @m.own_row(), (x, _) => @m.always(finishes(x))),
      ])
    })
  }
  goes("nothing counts it", "stops: a new one", None)
  goes("it is counted", "1 0 p, 5 0 d | 0", Some(1L))
  goes("it is one too many", "refused: NOT_FROM_THERE", Some(0L))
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
    most : Int64?,
  ) {
    inspected(name, expect, [first], most?, w => {
      w.when_asked(inspect, (i, _) => {
        let makes = (place : Int32) => {
          at_place(
            @m.at(
              crate_,
              e => {
                @m.or_born(
                  [f.dock.matches(e[i.dock]), f.k.matches(@m.lit(1L))],
                  [f.on.from(@m.none()), f.n.from(@m.lit(0L)), f.st.born(D)],
                )
              },
              (x, _) => {
                @m.always(@m.apply(x.set(f.n, @m.lit(place.to_int64()))))
              },
            ),
            Some(place),
            crate_,
          )
        }
        [
          at_place(
            @m.at(crate_, e => @m.by_id(e[i.one]), (x, _) => {
              @m.always(@m.apply(x.remove()))
            }),
            Some(0),
            crate_,
          ),
          ..Array::makei(makers, n => makes(n + 1)),
        ]
      })
    })
  }
  goes("it is only removed", " | 0", 0, D, None)
  goes("one more, and one less", "stops: a new one", 1, D, None)
  goes("it is counted", "1 1 d | 0", 1, D, Some(1L))
  // Two rules find or make it: the first makes it, and the second finds that one.
  goes("two rules, one crate", "stops: a new one", 2, D, None)
  goes("two rules, one crate, counted", "1 2 d | 0", 2, D, Some(1L))
  goes("the one before was not done", "stops: a new one", 2, P, None)
}
