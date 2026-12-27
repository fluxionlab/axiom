// A crate may stand in another crate, and goes along when that one is removed. So whoever removes one may remove any
// that are in it, and an order has to be said to whoever does something to one of those. Beside each of them stands the
// same with crates that do not go along.

///|
struct Yard {
  n : @m.Field[Yard, Int64, @m.Mutable]
}

///|
let yard_pen : @m.Pen[Yard] = @m.pen(@m.name("Yard"), c => {
  n: c.mutable("n", @m.int),
})

///|
let yard : @m.Entity[Yard] = yard_pen.entity()

///|
struct Crate {
  yard : @m.Field[Crate, @m.Id[Yard], @m.Link]
  inside : @m.Field[Crate, @m.Id[Crate]?, @m.Link]
  k : @m.Field[Crate, Int64, @m.Fixed]
  n : @m.Field[Crate, Int64, @m.Mutable]
}

///|
let crate_name : @m.Name[Crate] = @m.name("Crate")

///|
let no_crate : @m.Refusal = @m.refusal("no_crate", status=404)

///|
fn crates(go_along : Bool) -> @m.Pen[Crate] {
  @m.pen(
    crate_name,
    c => {
      yard: c.refers("yard_id", yard.name),
      inside: c.refers_opt(
        "inside_id",
        crate_name,
        on_remove=if go_along { @m.RemoveToo } else { @m.Refuse },
      ),
      k: c.col("k", @m.int),
      n: c.mutable("n", @m.int),
    },
    keys=c => {
      [
        @m.key([c.yard.col(), c.k.col()], or_refuse=no_crate),
        @m.key([c.inside.col(), c.k.col()], or_refuse=no_crate),
      ]
    },
  )
}

///|
/// Made fast to three crates, and goes along with each of them.
struct Rope {
  a : @m.Field[Rope, @m.Id[Crate], @m.Link]
  b : @m.Field[Rope, @m.Id[Crate], @m.Link]
  c : @m.Field[Rope, @m.Id[Crate], @m.Link]
  n : @m.Field[Rope, Int64, @m.Mutable]
}

///|
let rope_name : @m.Name[Rope] = @m.name("Rope")

///|
fn ropes(go_along : Bool) -> @m.Pen[Rope] {
  let on_remove = if go_along { @m.RemoveToo } else { @m.Refuse }
  @m.pen(
    rope_name,
    c => {
      a: c.refers("a_id", crate_name, on_remove~),
      b: c.refers("b_id", crate_name, on_remove~),
      c: c.refers("c_id", crate_name, on_remove~),
      n: c.mutable("n", @m.int),
    },
    keys=c => [@m.key([c.a.col(), c.b.col(), c.c.col()], or_refuse=no_crate)],
  )
}

///|
struct Haul {
  yard : @m.Field[Haul, @m.Id[Yard], @m.Found]
  one : @m.Field[Haul, @m.Id[Crate], @m.Found]
  rope : @m.Field[Haul, @m.Id[Rope], @m.Found]
  /// Three crates, and none of them twice.
  a : @m.Field[Haul, @m.Id[Crate], @m.Found]
  b : @m.Field[Haul, @m.Id[Crate], @m.Found]
  c : @m.Field[Haul, @m.Id[Crate], @m.Found]
}

///|
/// What is told of the first two of these, or of the rows of the only one, with crates that go along and with others.
fn hauled(
  does : (@m.Pen[Crate], Haul) -> Array[@m.Step[Haul]],
  rope_pen~ : @m.Pen[Rope] = ropes(false),
) -> String raise {
  let of = (go_along : Bool) => {
    let crate_pen = crates(go_along)
    let crate = crate_pen.entity()
    let rope = rope_pen.entity()
    let haul : @m.Interaction[Haul, Unit, @m.System] = @m.interaction(
      "Haul",
      who=@m.system,
      outcome=@m.done(),
      i => {
        let why = "for this example"
        {
          yard: i.arg_row("yard", yard.name, missing=no_crate, on_its_own=why),
          one: i.arg_row("one", crate_name, missing=no_crate, on_its_own=why),
          rope: i.arg_row("rope", rope_name, missing=no_crate, on_its_own=why),
          a: i.arg_row("a", crate_name, missing=no_crate, on_its_own=why),
          b: i.arg_row("b", crate_name, missing=no_crate, on_its_own=why),
          c: i.arg_row("c", crate_name, missing=no_crate, on_its_own=why),
        }
      },
      checks=i => {
        let two = (one, other) => {
          @m.check(
            x => @m.choose(x[one].equals(x[other]), @m.lit(false), @m.lit(true)),
            or_refuse=no_crate,
          )
        }
        [two(i.a, i.b), two(i.b, i.c), two(i.a, i.c)]
      },
    )
    let m = @m.module_(
      "yards",
      [yard.part(), crate.part(), rope.part(), haul.part()],
      wires=w => w.when_asked(haul, (i, _) => does(crate_pen, i)),
    )
    let all = @meet.Rules::of(@check.program([m.plan(@kernel.Cap::mint())]))
    guard all is [rules, ..] else { fail("no rules") }
    // One by itself: two rows of its set.
    if rules.layers()[0].length() == 1 {
      tells(rules.alone(0).get(0))
    } else {
      tells(rules.pair(0, 1))
    }
  }
  "\{of(true)}; or else \{of(false)}"
}

///|
/// `place`: whose turn it is among those that meet in a crate.
fn numbered(
  crate_pen : @m.Pen[Crate],
  i : Haul,
  k : Int64,
  does : (@m.Host[Crate, Haul]) -> @m.Effect[Crate, Haul],
  place? : Int32,
) -> @m.Step[Haul] {
  let crate = crate_pen.entity()
  let f = crate.f
  @m.at(
    crate,
    e => {
      @m.by_key(
        [f.yard.matches(e[i.yard]), f.k.matches(@m.lit(k))],
        missing=@m.skip(why="there is none"),
      )
    },
    (x, _) => in_its_turn(crate_pen, place, @m.always(crate_pen.apply(does(x)))),
  )
}

///|
test "a set whose rows are removed says their order where one may be in another" {
  let all_go = (in_order : Bool) => {
    (crate_pen : @m.Pen[Crate], i : Haul) => {
      let crate = crate_pen.entity()
      [
        @m.each(
          crate,
          within=crate.f.yard,
          of=(e : @m.Event[Crate, Haul]) => e[i.yard],
          where_=(_, _) => @m.lit(true),
          through=if in_order {
            crate_pen.rows_in_turn(crate.f.k.rising())
          } else {
            @m.any_order(why="each on its own")
          },
          (x, _) => @m.always(crate_pen.apply(x.remove())),
        ),
      ]
    }
  }
  inspect(
    hauled(all_go(false)),
    content="say which is first; or else nothing to say",
  )
  inspect(
    hauled(all_go(true)),
    content="nothing to say; or else nothing to say",
  )
}

///|
test "a rule that finds one by its key says its order to whoever removes the one it may be in" {
  let removes = (crate : @m.Pen[Crate], i, place) => {
    numbered(crate, i, 1L, x => x.remove(), place?)
  }
  let writes = (crate : @m.Pen[Crate], i, place) => {
    let n = crate.entity().f.n
    numbered(crate, i, 3L, x => x.set(n, @m.lit(5L)), place?)
  }
  inspect(
    hauled((crate, i) => [removes(crate, i, None), writes(crate, i, None)]),
    content="say which is first; or else nothing to say",
  )
  inspect(
    hauled((crate, i) => [removes(crate, i, Some(0)), writes(crate, i, Some(1))]),
    content="nothing to say; or else nothing to say",
  )
  inspect(
    hauled((crate, i) => [removes(crate, i, Some(1)), writes(crate, i, Some(0))]),
    content="nothing to say; or else nothing to say",
  )
  // It leaves its number as well, and somebody makes one with that.
  let makes = (crate_pen : @m.Pen[Crate], i : Haul) => {
    let crate = crate_pen.entity()
    let f = crate.f
    @m.at(
      crate,
      e => {
        crate_pen.or_born(
          [f.yard.matches(e[i.yard]), f.k.matches(@m.lit(3L))],
          [f.inside.from(@m.none()), f.n.from(@m.lit(0L))],
        )
      },
      (_, _) => @m.always(@m.skip(why="it is there")),
    )
  }
  inspect(
    hauled((crate, i) => [removes(crate, i, None), makes(crate, i)]),
    content="say which is first; or else nothing to say",
  )
}

///|
test "a rule that comes to one by a reference says its order to whoever removes the one it is in" {
  let at = (crate_pen : @m.Pen[Crate], i : Haul, ups : Int32, does) => {
    let crate = crate_pen.entity()
    let up = crate.f.inside
    let none = @m.skip(why="it is in none")
    let then = (x : @m.Host[Crate, Haul], _) => {
      @m.always(crate_pen.apply(does(x)))
    }
    match ups {
      0 => @m.at(crate, e => @m.by_id(e[i.one]), then)
      1 => @m.at(crate, e => @m.by_maybe(e[i.one.then(up)], none~), then)
      _ =>
        @m.at(
          crate,
          e => @m.by_maybe(e[i.one.then(up).maybe_then_opt(up)], none~),
          then,
        )
    }
  }
  let removes = (x : @m.Host[Crate, Haul]) => x.remove()
  let writes = (crate : @m.Pen[Crate]) => {
    let n = crate.entity().f.n
    (x : @m.Host[Crate, Haul]) => x.set(n, @m.lit(5L))
  }
  // The one it is in is removed, or the one that one is in.
  for ups in [1, 2] {
    inspect(
      hauled((crate, i) => {
        [at(crate, i, ups, removes), at(crate, i, 0, writes(crate))]
      }),
      content="say which is first; or else nothing to say",
    )
  }
  // None takes the one along that it is in, nor another that is in that one. An order is asked for all the same: all
  // that go along further down than the first are one name for *any* crate. Whoever has met it says the order.
  for ups in [1, 2] {
    inspect(
      hauled((crate, i) => {
        [at(crate, i, 0, removes), at(crate, i, ups, writes(crate))]
      }),
      content="say which is first; or else nothing to say",
    )
  }
  // Two that stand in one, told apart by their numbers.
  let beside = (crate_pen : @m.Pen[Crate], i : Haul, k : Int64, does) => {
    let crate = crate_pen.entity()
    let f = crate.f
    @m.at(
      crate,
      e => {
        @m.by_key(
          [f.inside.matches(@m.some(e[i.one])), f.k.matches(@m.lit(k))],
          missing=@m.skip(why="there is none"),
        )
      },
      (x, _) => @m.always(crate_pen.apply(does(x))),
    )
  }
  inspect(
    hauled((crate, i) => {
      [beside(crate, i, 1L, removes), beside(crate, i, 2L, writes(crate))]
    }),
    content="say which is first; or else nothing to say",
  )
}

///|
test "whatever goes along goes with each that it points at, near or far" {
  let rope_pen = ropes(true)
  let rope = rope_pen.entity()
  let writes = (i : Haul) => {
    @m.at(rope, e => @m.by_id(e[i.rope]), (x, _) => {
      @m.always(rope_pen.apply(x.set(rope.f.n, @m.lit(5L))))
    })
  }
  for to in [rope.f.a, rope.f.b, rope.f.c] {
    // The crate itself is removed, or the one that one is in, or the one after that.
    let near = (crate_pen : @m.Pen[Crate], i : Haul) => {
      let crate = crate_pen.entity()
      @m.at(crate, e => @m.by_id(e[i.rope.then(to)]), (x, _) => {
        @m.always(crate_pen.apply(x.remove()))
      })
    }
    let far = (crate_pen : @m.Pen[Crate], i : Haul) => {
      let crate = crate_pen.entity()
      @m.at(
        crate,
        e => {
          @m.by_maybe(
            e[i.rope.then(to).then(crate.f.inside)],
            none=@m.skip(why="it is in none"),
          )
        },
        (x, _) => @m.always(crate_pen.apply(x.remove())),
      )
    }
    inspect(
      hauled((crate, i) => [near(crate, i), writes(i)], rope_pen~),
      content="say which is first; or else say which is first",
    )
    inspect(
      hauled((crate, i) => [far(crate, i), writes(i)], rope_pen~),
      content="say which is first; or else say which is first",
    )
  }
}

///|
test "a rule that goes through some says its order to whoever removes one they may be in" {
  let removes = (crate, i) => numbered(crate, i, 1L, x => x.remove())
  let goes_through = (crate_pen : @m.Pen[Crate], i : Haul) => {
    let crate = crate_pen.entity()
    @m.each(
      crate,
      within=crate.f.yard,
      of=(e : @m.Event[Crate, Haul]) => e[i.yard],
      where_=(x, _) => x[crate.f.k].at_least(@m.lit(2L)),
      through=@m.any_order(why="each on its own"),
      (x, _) => @m.always(crate_pen.apply(x.set(crate.f.n, @m.lit(5L)))),
    )
  }
  inspect(
    hauled((crate, i) => [removes(crate, i), goes_through(crate, i)]),
    content="say which is first; or else nothing to say",
  )
}

///|
test "one that is made fast to three different crates goes along with each of them" {
  let rope_pen = ropes(true)
  let rope = rope_pen.entity()
  for of in [(i : Haul) => i.a, i => i.b, i => i.c] {
    inspect(
      hauled(
        (crate_pen, i) => {
          let crate = crate_pen.entity()
          [
            @m.at(crate, e => @m.by_id(e[of(i)]), (x, _) => {
              @m.always(crate_pen.apply(x.remove()))
            }),
            @m.at(
              rope,
              e => {
                @m.by_key(
                  [
                    rope.f.a.matches(e[i.a]),
                    rope.f.b.matches(e[i.b]),
                    rope.f.c.matches(e[i.c]),
                  ],
                  missing=@m.skip(why="there is none"),
                )
              },
              (x, _) => @m.always(rope_pen.apply(x.set(rope.f.n, @m.lit(5L)))),
            ),
          ]
        },
        rope_pen~,
      ),
      content="say which is first; or else say which is first",
    )
  }
}

///|
test "a new one goes along only with the one that it is put into" {
  // One is removed, and whatever is in it goes along, however deep. `into`: what the new one is put into.
  let beside = (
    into : (Haul, @m.Event[Yard, Haul]) -> @m.Expr[Yard, Haul, @m.Id[Crate]?],
  ) => {
    hauled((crate_pen, i) => {
      let crate = crate_pen.entity()
      let f = crate.f
      [
        @m.at(crate, e => @m.by_id(e[i.a]), (x, _) => {
          @m.always(crate_pen.apply(x.remove()))
        }),
        @m.at(yard, e => @m.by_id(e[i.yard]), (_, e) => {
          @m.always(
            crate_pen.births(_ => {
              [
                f.yard.from(e[i.yard]),
                f.inside.from(into(i, e)),
                f.k.from(@m.lit(9L)),
                f.n.from(@m.lit(0L)),
              ]
            }),
          )
        }),
      ]
    })
  }
  inspect(
    beside((_, _) => @m.none()),
    content="nothing to say; or else nothing to say",
  )
  // Into one that may be in the one that goes.
  inspect(
    beside((i, e) => @m.some(e[i.b])),
    content="say which is first; or else nothing to say",
  )
}
