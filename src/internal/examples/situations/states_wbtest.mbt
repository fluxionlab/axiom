// A state that is reached more than once in one dispatch: by the same transition, by another one, in
// a later layer, or only on the way to a further one within a layer.

///|
struct Way {
  n : @m.Field[Way, Int64, @m.Mutable]
  m : @m.Field[Way, Int64, @m.Mutable]
  st : @m.Field[Way, St, @m.Staged]
}

///|
let way_pen : @m.Pen[Way] = @m.pen(@m.name("Way"), c => {
  n: c.mutable("n", @m.int),
  m: c.mutable("m", @m.int),
  st: c.state("st", all=all_st, born=[P]),
})

///|
let way : @m.Entity[Way] = way_pen.entity()

///|
struct Go {
  way : @m.Field[Go, @m.Id[Way], @m.Told]
}

///|
let go : @m.Interaction[Go, Unit, @m.System] = @m.interaction(
  "Go",
  who=@m.system,
  outcome=@m.done(),
  i => { way: i.arg_id("way_id", way.name, @m.anyones()), },
)

///|
async fn goes(
  name : String,
  expect : String,
  rules : (Go) -> Array[@m.Step[Go]],
  then : Array[(St, @m.Step[Way])],
  asks~ : String = "",
) -> Unit {
  let m = @m.module_("way", [way.part(), go.part()], wires=w => {
    w.when_asked(go, (i, _) => rules(i))
    for one in then {
      w.on(way.f.st.enters(one.0), [one.1])
    }
  })
  came(name, expect, m, [("Way", "\"st\", \"n\", \"m\"")], asks~, async fn(t) {
    let id = t.seed(way, [
      @trial.holds(way.f.n, 0L),
      @trial.holds(way.f.m, 0L),
      @trial.holds(way.f.st, P),
    ])
    ignore(t.app().dispatch(go, by=t.door().system("c"), [go.f.way.to(id)]))
  })
}

///|
async test "a state reached by the same transition, by another one, and once more in a later layer" {
  let f = way.f
  let on = (
    i : Go,
    place : Int32?,
    with_ : (@m.Host[Way, Go]) -> Array[@m.Effect[Way, Go]],
  ) => {
    @m.at(way, e => @m.by_id(e[i.way]), (x, _) => {
      in_its_turn(
        way_pen,
        place,
        @m.always(
          way_pen.apply(
            x.moves(f.st, from=[P], to=D, or_refuse=no),
            more=with_(x),
          ),
        ),
      )
    })
  }
  goes(
    "the same transition twice, told another value: the first stays",
    "d 1 0",
    i => {
      [
        on(i, Some(0), x => [x.set(f.n, @m.lit(1L))]),
        on(i, Some(1), x => [x.set(f.n, @m.lit(2L))]),
      ]
    },
    [],
  )
  goes(
    "two transitions into one state that write other things: the second is not let through",
    "refused",
    i => {
      [
        on(i, Some(0), x => [x.set(f.n, @m.lit(1L))]),
        on(i, Some(1), x => [x.set(f.m, @m.lit(2L))]),
      ]
    },
    [],
  )
  goes(
    "the same, nothing is said",
    "needs an order",
    i => {
      [
        on(i, None, x => [x.set(f.n, @m.lit(1L))]),
        on(i, None, x => [x.set(f.m, @m.lit(2L))]),
      ]
    },
    [],
  )
  goes(
    "the same transition twice, one after the other",
    "d 1 0",
    i => {
      [
        on(i, Some(0), x => [x.set(f.n, @m.lit(1L))]),
        on(i, Some(1), x => [x.set(f.n, @m.lit(1L))]),
      ]
    },
    [],
  )
  goes(
    "the same transition twice, nothing is said",
    "needs an order",
    i => {
      [
        on(i, None, x => [x.set(f.n, @m.lit(1L))]),
        on(i, None, x => [x.set(f.n, @m.lit(1L))]),
      ]
    },
    [],
    asks="Go#1 ; Go#2: Way.st, Way.n",
  )
}

///|
struct Clock {
  way : @m.Field[Clock, @m.Id[Way], @m.Link]
  st : @m.Field[Clock, St, @m.Staged]
}

///|
struct Strike {
  clock : @m.Field[Strike, @m.Id[Clock], @m.Told]
}

///|
async test "there in the first layer, back in the second, there again in the third" {
  let clock_pen : @m.Pen[Clock] = @m.pen(@m.name("Clock"), c => {
    way: c.refers("way_id", way.name),
    st: c.state("st", all=all_st, born=[P]),
  })
  let clock : @m.Entity[Clock] = clock_pen.entity()
  let strike : @m.Interaction[Strike, Unit, @m.System] = @m.interaction(
    "Strike",
    who=@m.system,
    outcome=@m.done(),
    i => { clock: i.arg_id("clock_id", clock.name, @m.anyones()), },
  )
  let (of_way, of_clock) = (way.f, clock.f)
  let m = @m.module_(
    "clock",
    [way.part(), go.part(), clock.part(), strike.part()],
    wires=w => {
      w.when_asked(strike, (i, _) => {
        [
          @m.at(clock, e => @m.by_id(e[i.clock]), (x, _) => {
            @m.always(
              clock_pen.apply(
                x.moves(of_clock.st, from=[P], to=H, or_refuse=no),
              ),
            )
          }),
        ]
      })
      let turn = (from : St, to : St) => {
        @m.at(way, e => @m.by_id(e[of_clock.way]), (x, _) => {
          @m.always(
            way_pen.apply(x.moves(of_way.st, from=[from], to~, or_refuse=no)),
          )
        })
      }
      w.on(of_clock.st.enters(H), [turn(P, H)])
      w.on(of_clock.st.enters(H), [
        @m.at(clock, e => @m.by_id(e.id()), (x, _) => {
          @m.always(
            clock_pen.apply(x.moves(of_clock.st, from=[H], to=D, or_refuse=no)),
          )
        }),
      ])
      w.on(of_clock.st.enters(D), [turn(H, P)])
      w.on(of_way.st.enters(P), [
        @m.at(way, e => @m.by_id(e.id()), (x, _) => {
          @m.always(way_pen.apply(x.set(of_way.m, @m.lit(1L))))
        }),
      ])
      w.on(of_way.st.enters(H), [
        @m.at(way, e => @m.by_id(e.id()), (x, _) => {
          @m.always(way_pen.apply(x.set(of_way.n, x[of_way.n] + @m.lit(1L))))
        }),
      ])
    },
  )
  came(
    "there and back over two layers: both have happened",
    "p 1 1",
    m,
    [("Way", "\"st\", \"n\", \"m\"")],
    async fn(t) {
      let id = t.seed(way, [
        @trial.holds(of_way.n, 0L),
        @trial.holds(of_way.m, 0L),
        @trial.holds(of_way.st, P),
      ])
      let c = t.seed(clock, [
        @trial.holds(of_clock.way, id),
        @trial.holds(of_clock.st, P),
      ])
      ignore(
        t
        .app()
        .dispatch(strike, by=t.door().system("c"), [strike.f.clock.to(c)]),
      )
    },
  )
}

///|
let gate_no : @m.Refusal = @m.refusal("GATE")

///|
fn gated_way(gated : Bool) -> @m.Pen[Way] {
  @m.pen(
    @m.name("Way"),
    c => {
      n: c.mutable("n", @m.int),
      m: c.mutable("m", @m.int),
      st: c.state("st", all=all_st, born=[P]),
    },
    gates=c => {
      if gated {
        [@m.gate(c.st, H, x => x[c.n].less(@m.lit(5L)), or_refuse=gate_no)]
      } else {
        []
      }
    },
  )
}

///|
struct Mark {
  way : @m.Field[Mark, @m.Id[Way], @m.Link]
  what : @m.Field[Mark, Int64, @m.Fixed]
}

///|
async fn passes(
  name : String,
  expect : String,
  gated : Bool,
  one_layer : Bool,
) -> Unit {
  let way_pen = gated_way(gated)
  let way = way_pen.entity()
  let mark_pen : @m.Pen[Mark] = @m.pen(@m.name("Mark"), c => {
    way: c.refers("way_id", way.name),
    what: c.col("what", @m.int),
  })
  let mark : @m.Entity[Mark] = mark_pen.entity()
  let m = @m.module_("way", [way.part(), mark.part(), go.part()], wires=w => {
    let first = (i : Go) => {
      @m.at(way, e => @m.by_id(e[i.way]), (x, _) => {
        in_its_turn(
          way_pen,
          Some(0),
          @m.always(
            way_pen.apply(x.moves(way.f.st, from=[P], to=H, or_refuse=no)),
          ),
        )
      })
    }
    let then = (i : Go) => {
      @m.at(way, e => @m.by_id(e[i.way]), (x, _) => {
        in_its_turn(
          way_pen,
          Some(1),
          @m.always(
            way_pen.apply(x.moves(way.f.st, from=[H], to=D, or_refuse=no), more=[
              x.set(way.f.n, @m.lit(9L)),
            ]),
          ),
        )
      })
    }
    if one_layer {
      w.when_asked(go, (i, _) => [first(i), then(i)])
    } else {
      w.when_asked(go, (i, _) => [first(i)])
    }
    let marks = (n : Int64) => {
      @m.at(way, e => @m.by_id(e.id()), (x, _) => {
        @m.always(
          mark_pen.births(_ => {
            [mark.f.way.from(x.id()), mark.f.what.from(@m.lit(n))]
          }),
        )
      })
    }
    w.on(way.f.st.enters(H), [marks(1L)])
    w.on(way.f.st.enters(D), [marks(2L)])
  })
  came(name, expect, m, [("Way", "\"st\", \"n\""), ("Mark", "\"what\", 1")], async fn(
    t,
  ) {
    let id = t.seed(way, [
      @trial.holds(way.f.n, 0L),
      @trial.holds(way.f.m, 0L),
      @trial.holds(way.f.st, P),
    ])
    ignore(t.app().dispatch(go, by=t.door().system("c"), [go.f.way.to(id)]))
  })
}

///|
async test "through a state within one layer" {
  passes("H then D in one layer: what do they cause", "d 9 | 2 1", false, true)
  passes(
    "the same, H has a gate that no longer holds when the layer ends", "d 9 | 2 1",
    true, true,
  )
}
