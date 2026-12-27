// A layer that has as many turns as there are rows, in the ways in which that comes about. That it comes to the same in
// service as in a test, where every two are looked at once more, is seen with thirty. How long it takes is told where it is
// asked for: `AXIOM_ROWS=30,100,300`, and `AXIOM_SHAPES="its own;one after"` for those of which the name has one of these in it.

///|
/// One way in which a layer comes to have many turns.
priv struct Shape {
  name : String
  /// The rules for each push.
  steps : (Bool) -> Array[@m.Step[Push]]
  /// One push for all stools, or one for each.
  one_push : Bool
  /// What comes of a stool's state having changed.
  adds_up : Bool
}

///|
/// Of each the rule that does nothing is the one with `false`: it is asked for the same, and passes everything by.
fn shapes() -> Array[Shape] {
  let f = stool.f
  let h = hall.f
  // The stool with this very number.
  let its_own = (busy : Bool, does : (SH, SE) -> @m.Then[Stool, Push]) => {
    @m.at(
      stool,
      e => {
        @m.by_key(
          [f.hall.matches(e[push_.f.hall]), f.k.matches(e[push_.f.nth])],
          missing=@m.skip(why="none"),
        )
      },
      (x, e) => {
        @m.when(x[f.n].less(@m.lit(if busy { 1L } else { 0L })), does(x, e)).otherwise(
          @m.skip(why="nothing to do"),
        )
      },
    )
  }
  let of_hall = (
    busy : Bool,
    does : (@m.Host[Hall, Push], @m.Event[Hall, Push]) -> @m.Then[Hall, Push],
  ) => {
    @m.at(hall, e => @m.by_id(e[push_.f.hall]), (x, e) => {
      @m.when(
        e[push_.f.nth].at_least(@m.lit(if busy { 0L } else { 1_000_000L })),
        does(x, e),
      ).otherwise(@m.skip(why="nothing to do"))
    })
  }
  // The same, one push after the other by their numbers.
  let of_hall_in_turn = (
    busy : Bool,
    does : (@m.Host[Hall, Push], @m.Event[Hall, Push]) -> @m.Then[Hall, Push],
  ) => {
    @m.at(hall, e => @m.by_id(e[push_.f.hall]), (x, e) => {
      hall_pen.in_turn(
        place=0,
        by=[e[push_.f.nth].first_least()],
        @m.when(
          e[push_.f.nth].at_least(@m.lit(if busy { 0L } else { 1_000_000L })),
          does(x, e),
        ).otherwise(@m.skip(why="nothing to do")),
      )
    })
  }
  let new_stool = (e : @m.Event[Hall, Push]) => {
    stool_pen.births(_ => {
      [
        f.hall.from(e[push_.f.hall]),
        f.k.from(e[push_.f.nth] + @m.lit(1_000_000L)),
        f.n.from(@m.lit(0L)),
        f.m.from(@m.lit(0L)),
        f.st.born(P),
      ]
    })
  }
  [
    {
      name: "a set, and each adds to the hall",
      steps: busy => {
        let one : R = {
          how: Each(None, false, false, false),
          cond: if busy {
            All
          } else {
            NLess(0L)
          },
          yes: { n: None, m: None, move_: 2, },
          other: None,
          place: None,
        }
        [one.step(false)]
      },
      one_push: true,
      adds_up: true,
    },
    {
      name: "each changes its own stool",
      steps: busy => {
        [its_own(busy, (x, _) => stool_pen.apply(x.set(f.m, @m.lit(5L))))]
      },
      one_push: false,
      adds_up: false,
    },
    {
      name: "all add to the hall",
      steps: busy => {
        [
          of_hall(busy, (x, _) => {
            hall_pen.apply(x.set(h.most, x[h.most] + @m.lit(1L)))
          }),
        ]
      },
      one_push: false,
      adds_up: false,
    },
    {
      name: "one after the other they write the hall",
      steps: busy => {
        [
          of_hall_in_turn(busy, (x, e) => {
            hall_pen.apply(
              x.set(
                h.most,
                @m.choose(
                  x[h.most].less(@m.lit(5L)),
                  x[h.most] + @m.lit(1L),
                  e[push_.f.nth],
                ),
              ),
            )
          }),
        ]
      },
      one_push: false,
      adds_up: false,
    },
    {
      name: "each makes a stool",
      steps: busy => [of_hall(busy, (_, e) => new_stool(e))],
      one_push: false,
      adds_up: false,
    },
    {
      name: "each finds one stool or makes it, one after the other",
      steps: busy => {
        [
          @m.at(
            stool,
            e => {
              stool_pen.or_born(
                [
                  f.hall.matches(e[push_.f.hall]),
                  f.k.matches(@m.lit(2_000_000L)),
                ],
                [f.n.from(@m.lit(0L)), f.m.from(@m.lit(0L)), f.st.born(P)],
              )
            },
            (x, e) => {
              stool_pen.in_turn(
                place=0,
                by=[e[push_.f.nth].first_least()],
                @m.when(
                  e[push_.f.nth].at_least(
                    @m.lit(if busy { 0L } else { 1_000_000L }),
                  ),
                  stool_pen.apply(x.set(f.m, x[f.m] + @m.lit(1L))),
                ).otherwise(@m.skip(why="nothing to do")),
              )
            },
          ),
        ]
      },
      one_push: false,
      adds_up: false,
    },
    {
      name: "each finds one stool or makes it",
      steps: busy => {
        [
          @m.at(
            stool,
            e => {
              stool_pen.or_born(
                [
                  f.hall.matches(e[push_.f.hall]),
                  f.k.matches(@m.lit(2_000_000L)),
                ],
                [f.n.from(@m.lit(0L)), f.m.from(@m.lit(0L)), f.st.born(P)],
              )
            },
            (x, e) => {
              @m.when(
                e[push_.f.nth].at_least(
                  @m.lit(if busy { 0L } else { 1_000_000L }),
                ),
                stool_pen.apply(x.set(f.m, x[f.m] + @m.lit(1L))),
              ).otherwise(@m.skip(why="nothing to do"))
            },
          ),
        ]
      },
      one_push: false,
      adds_up: false,
    },
    {
      name: "each makes a stool, and one after the other they write the hall",
      steps: busy => {
        [
          of_hall(busy, (_, e) => new_stool(e)),
          of_hall_in_turn(busy, (x, e) => {
            hall_pen.apply(
              x.set(
                h.most,
                @m.choose(
                  x[h.most].less(@m.lit(5L)),
                  x[h.most] + @m.lit(1L),
                  e[push_.f.nth],
                ),
              ),
            )
          }),
          its_own(busy, (x, _) => stool_pen.apply(x.set(f.m, @m.lit(5L)))),
        ]
      },
      one_push: false,
      adds_up: false,
    },
  ]
}

///|
/// How long the dispatch takes, and what comes of it. `service`: as it is in service, where nothing is done twice and
/// no two turns are looked at once more.
async fn Shape::takes(
  self : Shape,
  size : Int32,
  busy : Bool,
  service~ : Bool,
) -> (Int64, String) {
  let m = stools_module((self.steps)(busy), wires=w => {
    if self.adds_up {
      w.on(stool.f.st.enters(D), [
        @m.at(hall, e => @m.by_id(e[stool.f.hall]), (x, _) => {
          @m.always(
            hall_pen.apply(x.set(hall.f.most, x[hall.f.most] + @m.lit(1L))),
          )
        }),
      ])
    }
  })
  let cap = @kernel.Cap::for_what_is_unsaid()
  let (app, door) = @app.App::open_as(
    [m],
    cap,
    store=@app.sqlite(":memory:"),
    settings=[],
    post_commit=[],
    blobs=_ => None,
    digest_keys=_ => Map([]),
    clock=() => start.ms(),
    take_back=false,
    in_test=!service,
  )
  let engine = app.engine(cap)
  let seed = async fn(entity : String, id : String, cells : @plan.Cells) {
    @engine.seed(engine, { entity, id, }, cells)
  }
  seed("Hall", "hall", Map([("most", Int(0L))]))
  for i in 0..<size {
    seed(
      "Stool",
      "stool \{i}",
      Map([
        ("hall_id", Text("hall")),
        ("k", Int(i.to_int64())),
        ("n", Int(0L)),
        ("m", Int(0L)),
        ("st", Text("p")),
      ]),
    )
  }
  let from = @env.now()
  ignore(
    app.dispatch(push_all, by=door.system("c"), [
      push_all.f.hall.to(@m.Id::parse("hall")),
      push_all.f.by.to(
        Array::makei(if self.one_push { 1 } else { size }, i => i.to_int64()),
      ),
    ]),
  )
  let took = (@env.now() - from).reinterpret_as_int64()
  let told = engine.env.driver
    .query(
      "SELECT (SELECT \"most\" FROM \{@names.table("Hall")}), (SELECT count(*) FROM \{@names.table("Stool")}), (SELECT count(*) FROM \{@names.table("Stool")} WHERE \"m\" = 5 OR \"st\" = 'd')",
      [],
    )
    .map(row => {
      [0, 1, 2]
      .map(i => {
        match row.get_at(i) {
          Some(Int(n)) => "\{n}"
          _ => "?"
        }
      })
      .join(" ")
    })
    .join("; ")
  app.close()
  (took, told)
}

///|
async test "many turns in one layer" {
  let asked = @env.get_env_var("AXIOM_ROWS")
  let sizes = match asked {
    Some(s) => s.split(",").to_array().map(x => @string.parse_int(x))
    None => [30]
  }
  let names = @env.get_env_var("AXIOM_SHAPES").map(s => s.split(";").to_array())
  for shape in shapes() {
    guard names is None ||
      (names is Some(names) && names.iter().any(n => shape.name.contains(n))) else {
      continue
    }
    for size in sizes {
      let (served, a) = shape.takes(size, true, service=true)
      let (idle, _) = shape.takes(size, false, service=true)
      let tested = if size > 1000 {
        "not timed in a test"
      } else {
        let (tested, b) = shape.takes(size, true, service=false)
        @debug.assert_eq(a, b)
        "\{tested} ms in a test"
      }
      if asked is Some(_) {
        println(
          "\{shape.name}, \{size}: \{served} ms in service, \{idle} ms where nothing is done, \{tested} (\{a})",
        )
      }
    }
  }
}

///|
/// So many rows at once that each find the row with one key or make it: see `many_module`. `kinds`: how many kinds there
/// are of them, and so of the row that one of them makes.
async fn one_kiosk(
  does : With_it,
  size : Int32,
  kinds : Int32,
  service~ : Bool,
) -> (Int64, String) {
  let cap = @kernel.Cap::for_what_is_unsaid()
  let (app, door) = @app.App::open_as(
    [many_module(does)],
    cap,
    store=@app.sqlite(":memory:"),
    settings=[],
    post_commit=[],
    blobs=_ => None,
    digest_keys=_ => Map([]),
    clock=() => start.ms(),
    take_back=false,
    in_test=!service,
  )
  let engine = app.engine(cap)
  @engine.seed(
    engine,
    { entity: "Arcade", id: "arcade", },
    Map([("nr", Int(1L))]),
  )
  for i in 0..<size {
    @engine.seed(
      engine,
      { entity: "Patron", id: "patron \{i}", },
      Map([
        ("arcade_id", Text("arcade")),
        ("nr", Int(i.to_int64() + 1)),
        ("kind", Int((i % kinds).to_int64() + 1)),
        ("st", Text("p")),
      ]),
    )
  }
  let from = @env.now()
  ignore(
    app.dispatch(opens, by=door.system("c"), [
      opens.f.arcade.to(@m.Id::parse("arcade")),
    ]),
  )
  let took = (@env.now() - from).reinterpret_as_int64()
  let told = engine.env.driver
    .query(
      "SELECT count(*), sum(\"n\"), sum(\"code\") FROM \{@names.table("Kiosk")}",
      [],
    )
    .map(row => {
      [0, 1, 2]
      .map(i => {
        match row.get_at(i) {
          Some(Int(n)) => "\{n}"
          Some(other) => @debug.to_string(other)
          None => "?"
        }
      })
      .join(" ")
    })
    .join("; ")
  app.close()
  (took, told)
}

///|
async test "many that come to one row" {
  let asked = @env.get_env_var("AXIOM_ROWS")
  let sizes = match asked {
    Some(s) => s.split(",").to_array().map(x => @string.parse_int(x))
    None => [12]
  }
  let names = @env.get_env_var("AXIOM_SHAPES").map(s => s.split(";").to_array())
  for does in [Counts_, Takes_the_key_away, By_its_kind, Hands_it_on] {
    for size in sizes {
      for kinds in [1, 2, size] {
        let name = "each finds a kiosk or makes it, to \{does.t()}, \{size} of \{kinds} kinds"
        guard names is None ||
          (names is Some(names) && names.iter().any(n => name.contains(n))) else {
          continue
        }
        let (served, a) = one_kiosk(does, size, kinds, service=true)
        if size <= 100 {
          let (_, b) = one_kiosk(does, size, kinds, service=false)
          @debug.assert_eq(a, b)
        }
        if asked is Some(_) {
          println("\{name}: \{served} ms in service (\{a})")
        }
      }
    }
  }
}
