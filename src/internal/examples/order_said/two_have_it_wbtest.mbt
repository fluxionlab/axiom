// Two rows may have one key for a while: whoever makes a row, or gives it a number, does not ask who has that number.
// It has to be right only when all is done, so that the one may still go, or give it up. Whoever looks for the row by
// the key meets then whoever takes either of the two away.

///|
/// It may open again, so that what holds a number may let it go and take it once more.
priv enum Trade {
  In
  On
  Out
}

///|
impl @m.Choice for Trade with fn text(self) {
  match self {
    In => "in"
    On => "on"
    Out => "out"
  }
}

///|
impl @m.State for Trade with fn next(self) {
  match self {
    In => [On, Out]
    On => [Out, In]
    Out => [In]
  }
}

///|
priv struct Kiosk {
  depot : @m.Field[Kiosk, @m.Id[Depot], @m.Link]
  k : @m.Field[Kiosk, Int64, @m.Fixed]
  m : @m.Field[Kiosk, Int64, @m.Mutable]
  n : @m.Field[Kiosk, Int64, @m.Mutable]
  st : @m.Field[Kiosk, Trade, @m.Staged]
}

///|
let kiosk_pen : @m.Pen[Kiosk] = @m.pen(
  @m.name("Kiosk"),
  c => {
    depot: c.refers("depot_id", depot.name),
    k: c.col("k", @m.int),
    m: c.mutable("m", @m.int),
    n: c.mutable("n", @m.int),
    st: c.state("st", all=[In, On, Out], born=[In]),
  },
  keys=c => {
    [
      @m.key([c.depot.col(), c.k.col()], or_refuse=no_kiosk),
      @m.key(
        [c.depot.col(), c.m.col()],
        while_=c.st.in_([In, On]),
        or_refuse=no_kiosk,
      ),
    ]
  },
)

///|
let kiosk : @m.Entity[Kiosk] = kiosk_pen.entity()

///|
let no_kiosk : @m.Refusal = @m.refusal("no_kiosk")

///|
priv struct Moves_in {
  one : @m.Field[Moves_in, @m.Id[Kiosk], @m.Found]
  depot : @m.Field[Moves_in, @m.Id[Depot], @m.Found]
  k : @m.Field[Moves_in, Int64, @m.Told]
}

///|
let moves_in : @m.Interaction[Moves_in, Unit, @m.System] = @m.interaction(
  "MovesIn",
  who=@m.system,
  outcome=@m.done(),
  i => {
    one: i.arg_row(
      "one",
      kiosk.name,
      missing=no_kiosk,
      on_its_own="for this example",
    ),
    depot: i.arg_row(
      "depot",
      depot.name,
      missing=no_kiosk,
      on_its_own="for this example",
    ),
    k: i.arg("k", @m.int),
  },
)

///|
/// The first one is opened, and a new one is made with the number that is told, which may be the number that the first
/// one has. Then `one` goes by the new one, and `other` by the first.
fn moving_in(
  one : @m.Step[Kiosk],
  other : @m.Step[Kiosk],
  in_turn~ : Bool = false,
  new~ : (Int32?) -> @m.Step[Moves_in] = the_one_that_is_made,
) -> @m.Module {
  let f = kiosk.f
  @m.module_("kiosks", [depot.part(), kiosk.part(), moves_in.part()], wires=w => {
    w.when_asked(moves_in, (i, _) => {
      [
        @m.at(kiosk, e => @m.by_id(e[i.one]), (x, _) => {
          in_its_turn(
            kiosk_pen,
            if in_turn {
              Some(0)
            } else {
              None
            },
            @m.always(
              kiosk_pen.apply(
                x.moves(f.st, from=[In], to=On, or_refuse=no_kiosk),
              ),
            ),
          )
        }),
        new(if in_turn { Some(1) } else { None }),
      ]
    })
    w.on(kiosk.born(), [one])
    w.on(f.st.enters(On), [other])
  })
}

///|
fn when_it_moves_in(
  one : @m.Step[Kiosk],
  other : @m.Step[Kiosk],
  in_turn~ : Bool = false,
  new~ : (Int32?) -> @m.Step[Moves_in] = the_one_that_is_made,
) -> String raise {
  tells_of_the_second_layer(
    moving_in(one, other, in_turn~, new~),
    asked="MovesIn",
  )
}

///|
/// Found by its number for good, or made.
fn the_one_that_is_made(place : Int32?) -> @m.Step[Moves_in] {
  let f = kiosk.f
  let i = moves_in.f
  @m.at(
    kiosk,
    e => {
      kiosk_pen.or_born([f.depot.matches(e[i.depot]), f.k.matches(e[i.k])], [
        f.m.from(e[i.k]),
        f.n.from(@m.lit(0L)),
        f.st.born(In),
      ])
    },
    (_, _) => {
      in_its_turn(kiosk_pen, place, @m.always(@m.skip(why="there is one")))
    },
  )
}

///|
/// Made without having looked whether there is one: there may be one with the same number for good.
fn the_one_that_is_born(place : Int32?) -> @m.Step[Moves_in] {
  let f = kiosk.f
  let i = moves_in.f
  @m.at(depot, e => @m.by_id(e[i.depot]), (x, e) => {
    in_its_turn(
      kiosk_pen,
      place,
      @m.always(
        kiosk_pen.births(_ => {
          [
            f.depot.from(x.id()),
            f.k.from(e[i.k]),
            f.m.from(@m.lit(0L)),
            f.n.from(@m.lit(0L)),
            f.st.born(In),
          ]
        }),
      ),
    )
  })
}

///|
/// The one that is new.
fn the_new_one(
  then : (@m.Host[Kiosk, Kiosk]) -> @m.Effect[Kiosk, Kiosk],
  place? : Int32,
) -> @m.Step[Kiosk] {
  @m.at(
    kiosk,
    (e : @m.Event[Kiosk, Kiosk]) => {
      @m.by_id(e.id(), missing=@m.skip(why="it is gone"))
    },
    (x, _) => in_its_turn(kiosk_pen, place, @m.always(kiosk_pen.apply(then(x)))),
  )
}

///|
/// The one that has this number now.
fn the_one_with(
  m : (@m.Event[Kiosk, Kiosk]) -> @m.Expr[Kiosk, Kiosk, Int64],
  n : Int64,
  place? : Int32,
) -> @m.Step[Kiosk] {
  let f = kiosk.f
  @m.at(
    kiosk,
    (e : @m.Event[Kiosk, Kiosk]) => {
      @m.by_key_while(
        [f.depot.matches(e[f.depot]), f.m.matches(m(e))],
        f.st.in_([In, On]),
        missing=@m.skip(why="there is none"),
      )
    },
    (x, _) => {
      in_its_turn(
        kiosk_pen,
        place,
        @m.always(kiosk_pen.apply(x.set(f.n, @m.lit(n)))),
      )
    },
  )
}

///|
test "who looks for a row by a number that two may have meets who takes one of them away" {
  let f = kiosk.f
  let had = the_one_with(e => e.was(f.m), 2L)
  let has = the_one_with(e => e[f.m], 2L)
  let removed = the_new_one(x => x.remove())
  let out = []
  for in_turn in [false, true] {
    for by in [had, has] {
      out.push(when_it_moves_in(removed, by, in_turn~))
      out.push(
        when_it_moves_in(the_new_one(x => x.set(f.n, @m.lit(1L))), by, in_turn~),
      )
      out.push(
        when_it_moves_in(the_new_one(x => x.set(f.m, @m.lit(9L))), by, in_turn~),
      )
    }
  }
  // To write into another key of it takes nothing from whoever looks: it finds what was there when all of this began.
  inspect(
    out.join("\n"),
    content=(
      #|say which is first: which Kiosk there are
      #|say which is first: Kiosk.n
      #|say which is first: Kiosk.m
      #|say which is first: which Kiosk there are
      #|say which is first: Kiosk.n
      #|say which is first: Kiosk.m
      #|say which is first: which Kiosk there are
      #|say which is first: Kiosk.n
      #|say which is first: Kiosk.m
      #|say which is first: which Kiosk there are
      #|say which is first: Kiosk.n
      #|say which is first: Kiosk.m
    ),
  )
}

///|
test "two may have one number for good until all is done" {
  let f = kiosk.f
  let by_its_number_for_good = @m.at(
    kiosk,
    (e : @m.Event[Kiosk, Kiosk]) => {
      @m.by_key(
        [f.depot.matches(e[f.depot]), f.k.matches(e[f.k])],
        missing=@m.skip(why="there is none"),
      )
    },
    (x, _) => @m.always(kiosk_pen.apply(x.set(f.n, @m.lit(2L)))),
  )
  let removed = the_new_one(x => x.remove())
  // Where it is made only if there is none with this number, there is never a second one.
  inspect(
    when_it_moves_in(removed, by_its_number_for_good),
    content="say which is first: which Kiosk there are",
  )
  inspect(
    when_it_moves_in(removed, by_its_number_for_good, new=the_one_that_is_born),
    content="say which is first: which Kiosk there are",
  )
}

///|
/// The first one is opened again, so that it has its number once more, and one is made that has this number.
fn opening_again(
  from : Array[Trade],
  places~ : (Int32?, Int32?) = (None, None),
) -> @m.Module {
  let f = kiosk.f
  @m.module_("kiosks", [depot.part(), kiosk.part(), moves_in.part()], wires=w => {
    w.when_asked(moves_in, (i, _) => {
      [
        @m.at(kiosk, e => @m.by_id(e[i.one]), (x, _) => {
          in_its_turn(
            kiosk_pen,
            places.0,
            @m.when(
              x[f.st].among(from),
              kiosk_pen.apply(x.moves(f.st, from~, to=In)),
            ).otherwise(@m.skip(why="it is another")),
          )
        }),
        @m.at(
          kiosk,
          e => {
            kiosk_pen.or_born(
              [f.depot.matches(e[i.depot]), f.k.matches(e[i.k])],
              [f.m.from(e[i.k]), f.n.from(@m.lit(0L)), f.st.born(In)],
            )
          },
          (_, _) => {
            in_its_turn(
              kiosk_pen,
              places.1,
              @m.always(@m.skip(why="there is one")),
            )
          },
        ),
      ]
    })
  })
}

///|
fn opens_again(from : Array[Trade]) -> String raise {
  let m = opening_again(from)
  let all = Rules::of(@check.program([m.plan(@kernel.Cap::mint())]))
  guard all is [rules, ..] else { fail("no rules") }
  tells(rules.pair(0, 1))
}

///|
test "who comes to have a number by the state it goes to meets who makes sure of one with that number" {
  inspect(opens_again([Out]), content="nothing to say")
  inspect(opens_again([On, Out]), content="nothing to say")
  // It has had the number all the time.
  inspect(opens_again([On]), content="nothing to say")
}

///|
fn letting_go(places : (Int32?, Int32?)) -> @m.Module {
  let f = kiosk.f
  @m.module_("kiosks", [depot.part(), kiosk.part(), moves_in.part()], wires=w => {
    w.when_asked(moves_in, (i, _) => {
      [
        @m.at(kiosk, e => @m.by_id(e[i.one]), (x, _) => {
          @m.always(
            kiosk_pen.apply(
              x.moves(f.st, from=[In, On], to=Out, or_refuse=no_kiosk),
            ),
          )
        }),
      ]
    })
    w.on(f.st.enters(Out), [
      the_new_one(x => x.set(f.n, @m.lit(1L)), place?=places.0),
      the_one_with(e => e[f.m], 2L, place?=places.1),
    ])
  })
}

///|
test "who has let its number go is not the one that has it now" {
  inspect(
    tells_of_the_second_layer(letting_go((None, None)), asked="MovesIn"),
    content="say which is first: Kiosk.n",
  )
}

///|
fn both_find(places : (Int32?, Int32?)) -> @m.Module {
  let f = kiosk.f
  @m.module_("kiosks", [depot.part(), kiosk.part(), moves_in.part()], wires=w => {
    w.when_asked(moves_in, (i, _) => {
      [
        @m.at(kiosk, e => @m.by_id(e[i.one]), (x, _) => {
          kiosk_pen.in_turn(
            place=0,
            @m.always(
              kiosk_pen.apply(
                x.moves(f.st, from=[In, On], to=Out, or_refuse=no_kiosk),
              ),
            ),
          )
        }),
        the_one_that_is_born(Some(1)),
      ]
    })
    w.on(f.st.enters(Out), [
      @m.at(
        kiosk,
        (e : @m.Event[Kiosk, Kiosk]) => {
          @m.by_key(
            [f.depot.matches(e[f.depot]), f.k.matches(e[f.k])],
            missing=@m.skip(why="there is none"),
          )
        },
        (x, _) => {
          in_its_turn(
            kiosk_pen,
            places.0,
            @m.always(kiosk_pen.apply(x.remove())),
          )
        },
      ),
      the_one_with(e => e[f.m], 2L, place?=places.1),
    ])
  })
}

///|
test "neither has been caused by the one that both find" {
  inspect(
    tells_of_the_second_layer(both_find((None, None)), asked="MovesIn"),
    content="say which is first: which Kiosk there are",
  )
}

///|
test "who goes by the new one finds the first one as well" {
  let f = kiosk.f
  // The new one looks for whoever has its number, and that may be the first; the first writes itself.
  let itself = the_new_one(x => x.set(f.n, @m.lit(1L)))
  for in_turn in [false, true] {
    for by in [the_one_with(e => e.was(f.m), 2L), the_one_with(e => e[f.m], 2L)] {
      inspect(
        when_it_moves_in(by, itself, in_turn~),
        content="say which is first: Kiosk.n",
      )
    }
  }
}

///|
/// There is a kiosk 1 whose other number is 5, in this state. Then the kiosk with the number `k` moves in. What is left: the
/// number for good, the other number, what it says, and its state.
async fn one_moves_in(
  name : String,
  expect : String,
  m : @m.Module,
  k~ : Int64,
  st~ : Trade = In,
) -> Unit {
  let f = kiosk.f
  ends(name, expect, m, [("Kiosk", "\"k\", \"m\", \"n\", \"st\"")], async fn(
    t,
  ) {
    let at = t.seed(depot, [@trial.holds(depot.f.n, 0L)])
    let one = t.seed(kiosk, [
      @trial.holds(f.depot, at),
      @trial.holds(f.k, 1L),
      @trial.holds(f.m, 5L),
      @trial.holds(f.n, 0L),
      @trial.holds(f.st, st),
    ])
    let i = moves_in.f
    ignore(
      t
      .app()
      .dispatch(moves_in, by=t.door().system("c"), [
        i.one.to(one),
        i.depot.to(at),
        i.k.to(k),
      ]),
    )
  })
}

///|
const MADE_AND_REMOVED : String = "stops: kiosks: Kiosk born#1: a Kiosk was made by this very dispatch and is removed again"

///|
/// The new one gets 5 as well, which the first has. One of the two that go by them does something to the new one, and the
/// other tells the one that has the 5. As long as two have it, whoever looks for the one is refused by the key.
async test "of two that have one number for a while the one is found that is left" {
  let f = kiosk.f
  for places in orders {
    for now in [false, true] {
      let by = (place : Int32?) => {
        the_one_with(e => if now { e[f.m] } else { e.was(f.m) }, 2L, place?)
      }
      let does : Array[
        (
          String,
          (@m.Host[Kiosk, Kiosk]) -> @m.Effect[Kiosk, Kiosk],
          String,
          String,
        ),
      ] = [
        ("it is removed", x => x.remove(), MADE_AND_REMOVED, "refused"),
        ("it says 1", x => x.set(f.n, @m.lit(1L)), "refused", "refused"),
        (
          "it gets another number",
          x => x.set(f.m, @m.lit(9L)),
          "1 5 2 on, 5 9 0 in",
          "refused",
        ),
      ]
      for one in does {
        one_moves_in(
          "\{one.0}, now \{now}",
          by_order(places, one.2, one.3),
          moving_in(
            the_new_one(one.1, place?=places.0),
            by(places.1),
            in_turn=true,
          ),
          k=5L,
        )
      }
    }
  }
}

///|
/// The new one has the very number for good that the first has. It may not go again, and until then two have it.
async test "of two that have one number for good for a while the one is found that is left" {
  let f = kiosk.f
  for places in orders {
    let by_its_number_for_good = @m.at(
      kiosk,
      (e : @m.Event[Kiosk, Kiosk]) => {
        @m.by_key(
          [f.depot.matches(e[f.depot]), f.k.matches(e[f.k])],
          missing=@m.skip(why="there is none"),
        )
      },
      (x, _) => {
        in_its_turn(
          kiosk_pen,
          places.1,
          @m.always(kiosk_pen.apply(x.set(f.n, @m.lit(2L)))),
        )
      },
    )
    one_moves_in(
      "it is born and removed",
      by_order(places, MADE_AND_REMOVED, "refused"),
      moving_in(
        the_new_one(x => x.remove(), place?=places.0),
        by_its_number_for_good,
        in_turn=true,
        new=the_one_that_is_born,
      ),
      k=1L,
    )
  }
}

///|
/// The first opens again and has its 5 once more, and one is made that has 5 as well: whoever is first, there are two with
/// one number in the end. With another number both are there.
async test "who comes to have a number by the state it goes to, and one that is made with that number" {
  let nothing_said : (Int32?, Int32?) = (None, None)
  for places in [nothing_said, (Some(0), Some(1)), (Some(1), Some(0))] {
    for from in [[Out], [On, Out]] {
      one_moves_in(
        "both have a 5",
        "refused",
        opening_again(from, places~),
        k=5L,
        st=Out,
      )
      one_moves_in(
        "one has a 6",
        "1 5 0 in, 6 6 0 in",
        opening_again(from, places~),
        k=6L,
        st=Out,
      )
    }
  }
}

///|
async test "one lets its number go, and nobody has it then" {
  // The one that looks for whoever has it finds none, whether it is first or last.
  for places in orders {
    one_moves_in(
      "it lets go",
      by_order(places, "1 5 1 out", "1 5 1 out"),
      letting_go(places),
      k=6L,
    )
  }
}

///|
/// Whoever comes after that goes by what stood in the one that is gone.
const WHO_IS_GONE : String = "stops: kiosks: Kiosk.st enters out#2: it reads m of what has caused it, and Kiosk 49b884ad66dc1eeb0e6d30871fc220e3 is not there any more; what stood there then is read with `was`"

///|
/// The first lets its 5 go, and one is born. One removes the one that has the number for good which the first has, and the
/// other looks for the 5.
async test "one that has not caused the two is removed by the one and looked for by the other" {
  for places in orders {
    one_moves_in(
      "it has the same number for good",
      by_order(places, "refused", "refused"),
      both_find(places),
      k=1L,
    )
    one_moves_in(
      "it has another",
      by_order(places, WHO_IS_GONE, "2 0 0 in"),
      both_find(places),
      k=2L,
    )
  }
}

///|
async test "who goes by the new one tells the one that has its number, and that one tells itself" {
  let f = kiosk.f
  for places in orders {
    for now in [false, true] {
      let m = moving_in(
        the_one_with(
          e => if now { e[f.m] } else { e.was(f.m) },
          2L,
          place?=places.0,
        ),
        the_new_one(x => x.set(f.n, @m.lit(1L)), place?=places.1),
        in_turn=true,
      )
      one_moves_in(
        "now \{now}",
        by_order(places, "1 5 1 on, 6 6 2 in", "1 5 1 on, 6 6 2 in"),
        m,
        k=6L,
      )
      one_moves_in(
        "now \{now}, and both have a 5",
        by_order(places, "refused", "refused"),
        m,
        k=5L,
      )
    }
  }
}
