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
  },
)

///|
type OnShut = @m.Event[Parcel, Parcel]

///|
/// One is shut, and is taken away after that where `taken`; and this is what is said of the two that go by its being
/// shut.
fn when_shut(taken : Bool, does : Array[@m.Step[Parcel]]) -> String raise {
  let f = parcel.f
  let m = @m.module_("depots", [depot.part(), parcel.part(), shuts.part()], wires=w => {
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
        [one(shuts, at_place(0)), one(x => x.remove(), at_place(1))]
      } else {
        [one(shuts, cases => cases)]
      }
    })
    w.on(f.state.enters(Shut), does)
  })
  let all = @meet.Rules::of(@check.program([m.plan(@kernel.Cap::mint())]))
  guard all.iter().find_first(r => r.root().contains("Shuts")) is Some(rules) &&
    rules.layers() is [_, [i, j, ..], ..] else {
    fail("no two rules that go by it")
  }
  tells(rules.pair(i, j))
}

///|
/// Makes sure there is one with the number of the one that was shut, and says `n` where it makes it.
fn made_sure_of(n : Int64) -> @m.Step[Parcel] {
  let f = parcel.f
  @m.at(
    parcel,
    (e : OnShut) => {
      parcel_pen.or_born([f.depot.matches(e[f.depot]), f.k.matches(e[f.k])], [
        f.n.from(@m.lit(n)),
      ])
    },
    (_, _) => @m.always(@m.skip(why="there is one")),
  )
}

///|
fn depot_says(
  n : (OnDepot) -> @m.Expr[Depot, Parcel, Int64],
) -> @m.Step[Parcel] {
  @m.at(depot, e => @m.by_id(e[parcel.f.depot]), (x, e) => {
    @m.always(depot_pen.apply(x.set(depot.f.n, n(e))))
  })
}

///|
type OnDepot = @m.Event[Depot, Parcel]

///|
test "two rules that go by a row say their order whether or not it is still there" {
  let both = [depot_says(_ => @m.lit(1L)), depot_says(_ => @m.lit(2L))]
  inspect(when_shut(false, both), content="say which is first")
  inspect(when_shut(true, both), content="say which is first")
}

///|
test "a row that was taken away after something happened to it has left its key to whoever goes by that" {
  let both = [made_sure_of(1L), made_sure_of(2L)]
  inspect(when_shut(false, both), content="nothing to say")
  inspect(when_shut(true, both), content="say which is first")
}

///|
/// What is said of the two `does`, which go by a parcel that is born and by one that is shut. The one of the payload
/// is taken away, another is born with its key, and whoever has the key then is shut.
fn when_another_has_the_key(
  born : @m.Step[Parcel],
  shut : @m.Step[Parcel],
) -> String raise {
  let f = parcel.f
  let m = @m.module_("depots", [depot.part(), parcel.part(), shuts.part()], wires=w => {
    w.when_asked(shuts, (i, _) => {
      let depot_of = i.one.then(f.depot)
      [
        @m.at(parcel, e => @m.by_id(e[i.one]), (x, _) => {
          parcel_pen.in_turn(place=0, @m.always(parcel_pen.apply(x.remove())))
        }),
        @m.at(
          parcel,
          e => {
            parcel_pen.or_born(
              [f.depot.matches(e[depot_of]), f.k.matches(e[i.one.then(f.k)])],
              [f.n.from(@m.lit(0L))],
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
              [f.depot.matches(e[depot_of]), f.k.matches(e[i.one.then(f.k)])],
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
  let all = @meet.Rules::of(@check.program([m.plan(@kernel.Cap::mint())]))
  guard all.iter().find_first(r => r.root().contains("Shuts")) is Some(rules) &&
    rules.layers() is [_, [i, j], ..] else {
    fail("no two rules that go by it")
  }
  tells(rules.pair(i, j))
}

///|
test "one that is born with the key of a row taken away is the one that is found by it then" {
  let own = (n : Int64) => {
    @m.at(parcel, e => @m.by_id(e.id()), (x, _ : OnShut) => {
      @m.always(parcel_pen.apply(x.set(parcel.f.n, @m.lit(n))))
    })
  }
  inspect(
    when_another_has_the_key(own(1L), own(2L)),
    content="say which is first",
  )
  inspect(
    when_another_has_the_key(
      depot_says(_ => @m.lit(1L)),
      depot_says(_ => @m.lit(2L)),
    ),
    content="say which is first",
  )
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
test "what is told of a row that another takes away is told in any order as far as it cannot change" {
  let f = parcel.f
  inspect(taken_and_told(_ => @m.lit(1L)), content="nothing to say")
  inspect(taken_and_told(e => e[f.k]), content="nothing to say")
  inspect(taken_and_told(e => e.was(f.n)), content="nothing to say")
  // Where nothing says who is first, "now" is when the layer began: it was there.
  inspect(taken_and_told(e => e[f.n]), content="nothing to say")
}
