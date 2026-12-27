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
let no_kiosk : @m.Refusal = @m.refusal("no_kiosk", status=409)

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
fn when_it_moves_in(
  one : @m.Step[Kiosk],
  other : @m.Step[Kiosk],
  in_turn~ : Bool = false,
  new~ : (Int32?) -> @m.Step[Moves_in] = the_one_that_is_made,
) -> String raise {
  let f = kiosk.f
  let m = @m.module_("kiosks", [depot.part(), kiosk.part(), moves_in.part()], wires=w => {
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
  let all = @meet.Rules::of(@check.program([m.plan(@kernel.Cap::mint())]))
  guard all.iter().find_first(r => r.root().contains("MovesIn")) is Some(rules) &&
    rules.layers() is [_, [i, j], ..] else {
    fail("no two rules that go by it")
  }
  tells(rules.pair(i, j))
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
) -> @m.Step[Kiosk] {
  @m.at(
    kiosk,
    (e : @m.Event[Kiosk, Kiosk]) => {
      @m.by_id(e.id(), missing=@m.skip(why="it is gone"))
    },
    (x, _) => @m.always(kiosk_pen.apply(then(x))),
  )
}

///|
/// The one that has this number now.
fn the_one_with(
  m : (@m.Event[Kiosk, Kiosk]) -> @m.Expr[Kiosk, Kiosk, Int64],
  n : Int64,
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
    (x, _) => @m.always(kiosk_pen.apply(x.set(f.n, @m.lit(n)))),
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
      #|say which is first
      #|say which is first
      #|nothing to say
      #|say which is first
      #|say which is first
      #|nothing to say
      #|say which is first
      #|say which is first
      #|nothing to say
      #|say which is first
      #|say which is first
      #|nothing to say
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
    content="nothing to say",
  )
  inspect(
    when_it_moves_in(removed, by_its_number_for_good, new=the_one_that_is_born),
    content="say which is first",
  )
}

///|
/// The first one is opened again, so that it has its number once more, and one is made that has this number.
fn opens_again(from : Array[Trade]) -> String raise {
  let f = kiosk.f
  let m = @m.module_("kiosks", [depot.part(), kiosk.part(), moves_in.part()], wires=w => {
    w.when_asked(moves_in, (i, _) => {
      [
        @m.at(kiosk, e => @m.by_id(e[i.one]), (x, _) => {
          @m.when(
            x[f.st].among(from),
            kiosk_pen.apply(x.moves(f.st, from~, to=In)),
          ).otherwise(@m.skip(why="it is another"))
        }),
        @m.at(
          kiosk,
          e => {
            kiosk_pen.or_born(
              [f.depot.matches(e[i.depot]), f.k.matches(e[i.k])],
              [f.m.from(e[i.k]), f.n.from(@m.lit(0L)), f.st.born(In)],
            )
          },
          (_, _) => @m.always(@m.skip(why="there is one")),
        ),
      ]
    })
  })
  let all = @meet.Rules::of(@check.program([m.plan(@kernel.Cap::mint())]))
  guard all is [rules, ..] else { fail("no rules") }
  tells(rules.pair(0, 1))
}

///|
test "who comes to have a number by the state it goes to meets who makes sure of one with that number" {
  inspect(opens_again([Out]), content="say which is first")
  inspect(opens_again([On, Out]), content="say which is first")
  // It has had the number all the time.
  inspect(opens_again([On]), content="nothing to say")
}

///|
test "who has let its number go is not the one that has it now" {
  let f = kiosk.f
  let m = @m.module_("kiosks", [depot.part(), kiosk.part(), moves_in.part()], wires=w => {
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
      the_new_one(x => x.set(f.n, @m.lit(1L))),
      the_one_with(e => e[f.m], 2L),
    ])
  })
  let all = @meet.Rules::of(@check.program([m.plan(@kernel.Cap::mint())]))
  guard all.iter().find_first(r => r.root().contains("MovesIn")) is Some(rules) &&
    rules.layers() is [_, [i, j], ..] else {
    fail("no two rules that go by it")
  }
  inspect(tells(rules.pair(i, j)), content="nothing to say")
}

///|
test "neither has been caused by the one that both find" {
  let f = kiosk.f
  let m = @m.module_("kiosks", [depot.part(), kiosk.part(), moves_in.part()], wires=w => {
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
        (x, _) => @m.always(kiosk_pen.apply(x.remove())),
      ),
      the_one_with(e => e[f.m], 2L),
    ])
  })
  let all = @meet.Rules::of(@check.program([m.plan(@kernel.Cap::mint())]))
  guard all.iter().find_first(r => r.root().contains("MovesIn")) is Some(rules) &&
    rules.layers() is [_, [i, j], ..] else {
    fail("no two rules that go by it")
  }
  inspect(tells(rules.pair(i, j)), content="say which is first")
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
        content="say which is first",
      )
    }
  }
}
