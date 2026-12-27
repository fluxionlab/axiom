// What has happened to a row has happened, whoever takes the row away before its turn comes: the rules that go by it
// are done all the same, as long as they do something to another row.

///|
priv struct Depot {
  n : @m.Field[Depot, Int64, @m.Mutable]
}

///|
let depot_pen : @m.Pen[Depot] = @m.pen(@m.name("Depot"), c => {
  n: c.mutable("n", @m.int),
})

///|
let depot : @m.Entity[Depot] = depot_pen.entity()

///|
priv struct Parcel {
  depot : @m.Field[Parcel, @m.Id[Depot], @m.Link]
  k : @m.Field[Parcel, Int64, @m.Fixed]
  n : @m.Field[Parcel, Int64, @m.Mutable]
  state : @m.Field[Parcel, St, @m.Staged]
}

///|
let parcel_pen : @m.Pen[Parcel] = @m.pen(
  @m.name("Parcel"),
  c => {
    depot: c.refers("depot_id", depot.name),
    k: c.col("k", @m.int),
    n: c.mutable("n", @m.int),
    state: c.state("state", all=[Open, Shut], born=[Open]),
  },
  keys=c => [@m.key([c.depot.col(), c.k.col()], or_refuse=bad)],
)

///|
let parcel : @m.Entity[Parcel] = parcel_pen.entity()

///|
priv struct Shuts {
  one : @m.Field[Shuts, @m.Id[Parcel], @m.Found]
  /// The depot of that parcel.
  depot : @m.Field[Shuts, @m.Id[Depot], @m.Found]
}

///|
let shuts : @m.Interaction[Shuts, Unit, @m.System] = @m.interaction(
  "Shuts",
  who=@m.system,
  outcome=@m.done(),
  i => {
    one: i.arg_row(
      "one",
      parcel.name,
      missing=gone,
      on_its_own="for this example",
    ),
    depot: i.arg_row(
      "depot",
      depot.name,
      missing=gone,
      on_its_own="for this example",
    ),
  },
)

///|
type OnShut = @m.Event[Parcel, Parcel]

///|
/// One is shut, and is taken away after that where `taken`; `does` goes by its being shut.
fn shut_module(taken : Bool, does : Array[@m.Step[Parcel]]) -> @m.Module {
  let f = parcel.f
  @m.module_("depots", [depot.part(), parcel.part(), shuts.part()], wires=w => {
    w.when_asked(shuts, (i, _) => {
      let one = (
        then : (@m.Host[Parcel, Shuts]) -> @m.Effect[Parcel, Shuts],
        turn : (@m.Cases[Parcel, Shuts]) -> @m.Cases[Parcel, Shuts],
      ) => {
        @m.at(parcel, e => @m.by_id(e[i.one]), (x, _) => {
          turn(@m.always(parcel_pen.apply(then(x))))
        })
      }
      let shuts = (x : @m.Host[Parcel, Shuts]) => {
        x.moves(f.state, from=[Open], to=Shut)
      }
      if taken {
        [one(shuts, in_parcel_turn(0)), one(x => x.remove(), in_parcel_turn(1))]
      } else {
        [one(shuts, cases => cases)]
      }
    })
    w.on(f.state.enters(Shut), does)
  })
}

///|
/// What is said of the two that go by its being shut.
fn when_shut(taken : Bool, does : Array[@m.Step[Parcel]]) -> String raise {
  tells_of_the_second_layer(shut_module(taken, does))
}

///|
/// What is said of the first two of the second layer.
fn tells_of_the_second_layer(
  m : @m.Module,
  asked~ : String = "Shuts",
) -> String raise {
  let all = Rules::of(@check.program([m.plan(@kernel.Cap::mint())]))
  guard all.iter().find_first(r => r.root().contains(asked)) is Some(rules) &&
    rules.layers() is [_, [i, j, ..], ..] else {
    fail("no two rules that go by it")
  }
  tells(rules.pair(i, j))
}

///|
/// Makes sure there is one with the number of the one that was shut, and says `n` where it makes it.
fn made_sure_of(n : Int64, place? : Int32) -> @m.Step[Parcel] {
  let f = parcel.f
  @m.at(
    parcel,
    (e : OnShut) => {
      parcel_pen.or_born([f.depot.matches(e[f.depot]), f.k.matches(e[f.k])], [
        f.n.from(@m.lit(n)),
        f.state.born(Open),
      ])
    },
    (_, _) => {
      in_its_turn(parcel_pen, place, @m.always(@m.skip(why="there is one")))
    },
  )
}

///|
fn depot_says(
  n : (OnDepot) -> @m.Expr[Depot, Parcel, Int64],
  place? : Int32,
) -> @m.Step[Parcel] {
  @m.at(depot, e => @m.by_id(e[parcel.f.depot]), (x, e) => {
    in_its_turn(
      depot_pen,
      place,
      @m.always(depot_pen.apply(x.set(depot.f.n, n(e)))),
    )
  })
}

///|
type OnDepot = @m.Event[Depot, Parcel]

///|
test "two rules that go by a row say their order whether or not it is still there" {
  let both = [depot_says(_ => @m.lit(1L)), depot_says(_ => @m.lit(2L))]
  inspect(when_shut(false, both), content="say which is first: Depot.n")
  inspect(when_shut(true, both), content="say which is first: Depot.n")
}

///|
test "a row that was taken away after something happened to it has left its key to whoever goes by that" {
  let both = [made_sure_of(1L), made_sure_of(2L)]
  inspect(
    when_shut(false, both),
    content="say which is first: which Parcel there are",
  )
  inspect(
    when_shut(true, both),
    content="say which is first: which Parcel there are",
  )
}

///|
let of_depots : Array[(String, String)] = [
  ("Depot", "\"n\", 0"),
  ("Parcel", "\"k\", \"n\", \"state\""),
]

///|
/// The parcel 7 stands in a depot that says 0, and is shut.
async fn shuts_seven(t : @trial.Trial) -> Unit {
  let at = t.seed(depot, [@trial.holds(depot.f.n, 0L)])
  let one = t.seed(parcel, [
    @trial.holds(parcel.f.depot, at),
    @trial.holds(parcel.f.k, 7L),
    @trial.holds(parcel.f.n, 0L),
    @trial.holds(parcel.f.state, Open),
  ])
  ignore(
    t
    .app()
    .dispatch(shuts, by=t.door().system("c"), [
      shuts.f.one.to(one),
      shuts.f.depot.to(at),
    ]),
  )
}

///|
async test "two that go by a row that is shut are both done, and neither where it is taken away at once" {
  for taken in [false, true] {
    for places in orders {
      ends(
        "taken away \{taken}",
        if taken {
          // Taken away before the layer is over, it has not come to be shut, and nobody is caused.
          by_order(places, "0 0 | ", "0 0 | ")
        } else {
          by_order(places, "2 0 | 7 0 shut", "1 0 | 7 0 shut")
        },
        shut_module(taken, [
          depot_says(_ => @m.lit(1L), place?=places.0),
          depot_says(_ => @m.lit(2L), place?=places.1),
        ]),
        of_depots,
        shuts_seven,
      )
    }
  }
}

///|
async test "two that make sure of the row that has caused them find it, and neither makes one where it is taken away at once" {
  for taken in [false, true] {
    let left = if taken { "0 0 | " } else { "0 0 | 7 0 shut" }
    for places in orders {
      ends(
        "taken away \{taken}",
        by_order(places, left, left),
        shut_module(taken, [
          made_sure_of(1L, place?=places.0),
          made_sure_of(2L, place?=places.1),
        ]),
        of_depots,
        shuts_seven,
      )
    }
  }
}

///|
/// One takes away the row that has caused it, and of two that come after it whoever is first makes another with its number.
async test "whoever is first makes one with the key of the row that has caused it, once that is gone" {
  let removes : @m.Step[Parcel] = @m.at(parcel, e => @m.by_id(e.id()), (
    x,
    _ : OnShut,
  ) => parcel_pen.in_turn(place=0, @m.always(parcel_pen.apply(x.remove()))))
  for places in orders {
    let later = (place : Int32?) => place.map(place => place + 1)
    ends(
      "it is taken away by another that it has caused",
      by_order(places, "0 0 | 7 1 open", "0 0 | 7 2 open"),
      shut_module(false, [
        removes,
        made_sure_of(1L, place?=later(places.0)),
        made_sure_of(2L, place?=later(places.1)),
      ]),
      of_depots,
      shuts_seven,
    )
  }
}

///|
/// The two go by a parcel that is born and by one that is shut. The one of the payload
/// is taken away, another is born with its key, and whoever has the key then is shut.
fn another_has_the_key(
  born : @m.Step[Parcel],
  shut : @m.Step[Parcel],
) -> @m.Module {
  let f = parcel.f
  @m.module_("depots", [depot.part(), parcel.part(), shuts.part()], wires=w => {
    w.when_asked(shuts, (i, _) => {
      [
        @m.at(parcel, e => @m.by_id(e[i.one]), (x, _) => {
          parcel_pen.in_turn(place=0, @m.always(parcel_pen.apply(x.remove())))
        }),
        @m.at(
          parcel,
          e => {
            parcel_pen.or_born(
              [f.depot.matches(e[i.depot]), f.k.matches(@m.lit(7L))],
              [f.n.from(@m.lit(0L)), f.state.born(Open)],
            )
          },
          (_, _) => {
            parcel_pen.in_turn(place=1, @m.always(@m.skip(why="there is one")))
          },
        ),
        @m.at(
          parcel,
          e => {
            @m.by_key(
              [f.depot.matches(e[i.depot]), f.k.matches(@m.lit(7L))],
              missing=@m.skip(why="there is none"),
            )
          },
          (x, _) => {
            parcel_pen.in_turn(
              place=2,
              @m.always(
                parcel_pen.apply(x.moves(f.state, from=[Open], to=Shut)),
              ),
            )
          },
        ),
      ]
    })
    w.on(parcel.born(), [born])
    w.on(f.state.enters(Shut), [shut])
  })
}

///|
/// The one that has caused it says this.
fn says_itself(n : Int64, place? : Int32) -> @m.Step[Parcel] {
  @m.at(parcel, e => @m.by_id(e.id()), (x, _ : OnShut) => {
    in_its_turn(
      parcel_pen,
      place,
      @m.always(parcel_pen.apply(x.set(parcel.f.n, @m.lit(n)))),
    )
  })
}

///|
test "one that is born with the key of a row taken away is the one that is found by it then" {
  inspect(
    tells_of_the_second_layer(
      another_has_the_key(says_itself(1L), says_itself(2L)),
    ),
    content="say which is first: Parcel.n",
  )
  inspect(
    tells_of_the_second_layer(
      another_has_the_key(
        depot_says(_ => @m.lit(1L)),
        depot_says(_ => @m.lit(2L)),
      ),
    ),
    content="say which is first: Depot.n",
  )
}

///|
async test "what is born with the key of a row taken away is shut, and the two that go by that meet in it" {
  for places in orders {
    ends(
      "both write it",
      by_order(places, "0 0 | 7 2 shut", "0 0 | 7 1 shut"),
      another_has_the_key(
        says_itself(1L, place?=places.0),
        says_itself(2L, place?=places.1),
      ),
      of_depots,
      shuts_seven,
    )
    ends(
      "both write the depot",
      by_order(places, "2 0 | 7 0 shut", "1 0 | 7 0 shut"),
      another_has_the_key(
        depot_says(_ => @m.lit(1L), place?=places.0),
        depot_says(_ => @m.lit(2L), place?=places.1),
      ),
      of_depots,
      shuts_seven,
    )
  }
}

///|
/// What is said of one that takes the row away and one that goes by the same thing having happened to it and tells the
/// depot this.
fn taken_and_told(
  n : (OnDepot) -> @m.Expr[Depot, Parcel, Int64],
) -> String raise {
  let takes = @m.at(parcel, e => @m.by_id(e.id()), (x, _ : OnShut) => {
    @m.always(parcel_pen.apply(x.remove()))
  })
  when_shut(false, [takes, depot_says(n)])
}

///|
test "whoever tells of a row that another takes away says its order" {
  let f = parcel.f
  inspect(
    taken_and_told(_ => @m.lit(1L)),
    content="say which is first: which Parcel there are",
  )
  inspect(
    taken_and_told(e => e[f.k]),
    content="say which is first: which Parcel there are",
  )
  inspect(
    taken_and_told(e => e.was(f.n)),
    content="say which is first: which Parcel there are",
  )
  // What it is now is told only where it is still there.
  inspect(
    taken_and_told(e => e[f.n]),
    content="say which is first: which Parcel there are",
  )
}
