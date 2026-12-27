// Rules that make sure of a row: they take the one with a key, or make it. Whichever of the two ways it is
// written in, the same is asked of the author. In one way the new row goes through the arms as well, in the
// other it does not, and that tells which of them come to the same whoever is first.

///|
/// In which way it is written.
priv enum Written {
  OrBorn
  ByKey
}

///|
/// The desk number 7, or a new one with it that has `n`. `more`: what is added to the desk that is found, and,
/// where it is written with `or_born`, to a new one as well.
priv struct OfSeven {
  way : Written
  n : Int64
  more : Int64?
}

///|
fn OfSeven::step(
  self : OfSeven,
  d_pen : @m.Pen[Desk],
  place : Int32?,
) -> @m.Step[Sit] {
  let d = d_pen.entity()
  let f = d.f
  let key = [f.k.matches(@m.lit(7L))]
  @m.at(
    d,
    _ => {
      match self.way {
        OrBorn => d_pen.or_born(key, [f.n.from(@m.lit(self.n)), f.st.born(P)])
        ByKey =>
          @m.by_key(
            key,
            missing=d_pen.births(_ => {
              [f.st.born(P), f.k.from(@m.lit(7L)), f.n.from(@m.lit(self.n))]
            }),
          )
      }
    },
    (x, _) => {
      in_its_turn(
        d_pen,
        place,
        @m.always(
          match self.more {
            None => @m.skip(why="there is one")
            Some(more) => d_pen.apply(x.set(f.n, x[f.n] + @m.lit(more)))
          },
        ),
      )
    },
  )
}

///|
/// What comes of two of them: where there is no desk number 7, and where there is one that has 5.
async fn of_seven(
  name : String,
  a : OfSeven,
  b : OfSeven,
  none~ : String,
  one~ : String,
  place? : (Int32, Int32),
) -> Unit {
  for there in [false, true] {
    for round in [false, true] {
      let desk_pen = desks_with(false)
      let desk = desk_pen.entity()
      let m = @m.module_("desks", [desk.part(), sit.part()], wires=w => {
        w.when_asked(sit, (_, _) => {
          let rules = [
            a.step(desk_pen, place.map(p => p.0)),
            b.step(desk_pen, place.map(p => p.1)),
          ]
          if round {
            rules.rev_in_place()
          }
          rules
        })
      })
      came(
        "\{name}\{if there { ", one there" } else { "" }}\{if round { ", listed the other way" } else { "" }}",
        if there {
          one
        } else {
          none
        },
        m,
        [("Desk", "\"k\", \"n\"")],
        async fn(t) {
          let id = t.seed(desk, [
            @trial.holds(desk.f.k, if there { 7L } else { 1L }),
            @trial.holds(desk.f.n, 5L),
            @trial.holds(desk.f.st, P),
          ])
          ignore(
            t.app().dispatch(sit, by=t.door().system("c"), [sit.f.desk.to(id)]),
          )
        },
      )
    }
  }
}

///|
async test "two that make sure of one row, each in its own way" {
  let one = (way : Written, n : Int64, more : Int64?) => { way, n, more, }
  let unsaid = "needs an order"
  // What the new one has is another: that has to be said, in whichever way it is written.
  for ways in [(OrBorn, OrBorn), (ByKey, ByKey), (OrBorn, ByKey)] {
    of_seven(
      "born otherwise",
      one(ways.0, 0L, None),
      one(ways.1, 1L, None),
      none=unsaid,
      one=at_the_start("7 5"),
    )
    of_seven(
      "all alike, and nothing more",
      one(ways.0, 0L, None),
      one(ways.1, 0L, None),
      none="1 5, 7 0",
      one="7 5",
    )
  }
  // Both are done to the new one: 0 + 1 + 2.
  of_seven(
    "both go on with the new one",
    one(OrBorn, 0L, Some(1L)),
    one(OrBorn, 0L, Some(2L)),
    none="1 5, 7 3",
    one="7 8",
  )
  // One makes it, and the other finds it: 0 + 1, whoever is first.
  of_seven(
    "neither goes on, and both do the same",
    one(ByKey, 0L, Some(1L)),
    one(ByKey, 0L, Some(1L)),
    none="1 5, 7 1",
    one="7 7",
  )
  // Whoever is second does its own: 0 + 2 or 0 + 1.
  of_seven(
    "neither goes on, and they do not the same",
    one(ByKey, 0L, Some(1L)),
    one(ByKey, 0L, Some(2L)),
    none=unsaid,
    one=at_the_start("7 8"),
  )
  // The first makes it and does nothing more: 0; the other way about it is found, and 1 is added.
  of_seven(
    "neither goes on, and one of them does nothing",
    one(ByKey, 0L, Some(1L)),
    one(ByKey, 0L, None),
    none=unsaid,
    one=at_the_start("7 6"),
  )
  // One goes on with the new one, and the other does nothing to what it finds: 0 + 1, whoever is first.
  of_seven(
    "one goes on, and the other does nothing",
    one(OrBorn, 0L, Some(1L)),
    one(ByKey, 0L, None),
    none="1 5, 7 1",
    one="7 6",
  )
  // Now it is this one that does nothing: 0 + 1 if it is first, and 0 if the other is.
  of_seven(
    "one goes on and does nothing, and the other adds to what it finds",
    one(OrBorn, 0L, None),
    one(ByKey, 0L, Some(1L)),
    none=unsaid,
    one=at_the_start("7 6"),
  )
  // Both do the same to a row that they find, and yet it is 0 + 1 + 1 or 0 + 1.
  let both = (one(OrBorn, 0L, Some(1L)), one(ByKey, 0L, Some(1L)))
  of_seven(
    "one goes on, and both do the same",
    both.0,
    both.1,
    none=unsaid,
    one=at_the_start("7 7"),
  )
  of_seven(
    "one goes on, and both do the same, and it is first",
    both.0,
    both.1,
    none="1 5, 7 2",
    one="7 7",
    place=(0, 1),
  )
  of_seven(
    "one goes on, and both do the same, and it is second",
    both.0,
    both.1,
    none="1 5, 7 1",
    one="7 7",
    place=(1, 0),
  )
}

///|
async test "the one that is made need not have the key that was looked for" {
  let makes = (d_pen : @m.Pen[Desk], k : Int64) => {
    let d = d_pen.entity()
    @m.at(
      d,
      _ => {
        @m.by_key(
          [d.f.k.matches(@m.lit(7L))],
          missing=d_pen.births(_ => {
            [d.f.k.from(@m.lit(k)), d.f.n.from(@m.lit(k)), d.f.st.born(P)]
          }),
        )
      },
      (_, _ : @m.Event[Desk, Sit]) => @m.always(@m.skip(why="there is one")),
    )
  }
  // Each makes one of its own, and there are no two with one key.
  desks("two others", "1 5 p, 8 8 p, 9 9 p", false, (d, _) => {
    [makes(d, 8L), makes(d, 9L)]
  })
  // Two with one key, and not the one that was looked for: the key tells.
  desks("two others with one key", "refused", false, (d, _) => {
    [makes(d, 8L), makes(d, 8L)]
  })
  // One makes the row that the other looks for. But what the other makes has another key, so it only goes by
  // whether there is one, and that is told by the rows as they were found: there is none.
  desks("one of the two", "1 5 p, 7 7 p, 8 8 p", false, (d, _) => {
    [makes(d, 7L), makes(d, 8L)]
  })
}

///|
async test "one rule that makes sure of a row, for two causes" {
  let f = stool.f
  let sure = (n : (@m.Event[Stool, Push]) -> @m.Expr[Stool, Push, Int64]) => {
    @m.at(
      stool,
      e => {
        @m.by_key(
          [f.hall.matches(e[push_.f.hall]), f.k.matches(@m.lit(6L))],
          missing=stool_pen.births(_ => {
            [
              f.hall.from(e[push_.f.hall]),
              f.k.from(@m.lit(6L)),
              f.n.from(n(e)),
              f.m.from(@m.lit(0L)),
              f.st.born(P),
            ]
          }),
        )
      },
      (x, _) => @m.always(stool_pen.apply(x.set(f.m, x[f.m] + @m.lit(1L)))),
    )
  }
  let go = async fn(
    name : String,
    expect : String,
    step : @m.Step[Push],
    by : Array[Int64],
  ) {
    came(
      name,
      expect,
      stools_module([step]),
      [("Stool", "\"k\", \"n\", \"m\"")],
      async fn(t) {
        let id = t.seed(hall, [@trial.holds(hall.f.most, 0L)])
        pushed(t, id, by)
      },
    )
  }
  // The first makes it, and the two others find it.
  go("the cause has no say", "6 4 2", sure(_ => @m.lit(4L)), [1L, 2L, 3L])
  go(
    "the cause tells what it is given",
    "needs an order",
    sure(e => e[push_.f.by]),
    [1L, 2L],
  )
}

///|
/// Two rules about stool number 6 for each of two causes: the causes come one after the other, by their ids,
/// and of the two rules for one cause nothing says who is first. One of the four makes the stool.
async test "several rules that make sure of a row, for several causes" {
  let f = stool.f
  let key = (e : @m.Event[Stool, Push]) => {
    [f.hall.matches(e[push_.f.hall]), f.k.matches(@m.lit(6L))]
  }
  let adds = (place : Int32?) => {
    (x : @m.Host[Stool, Push], _ : @m.Event[Stool, Push]) => {
      in_its_turn(
        stool_pen,
        place,
        @m.always(stool_pen.apply(x.set(f.m, x[f.m] + @m.lit(1L)))),
      )
    }
  }
  let by_key = (place : Int32?) => {
    @m.at(
      stool,
      e => {
        @m.by_key(
          key(e),
          missing=stool_pen.births(_ => {
            [
              f.hall.from(e[push_.f.hall]),
              f.k.from(@m.lit(6L)),
              f.n.from(@m.lit(4L)),
              f.m.from(@m.lit(0L)),
              f.st.born(P),
            ]
          }),
        )
      },
      adds(place),
    )
  }
  let or_born = (place : Int32?) => {
    @m.at(
      stool,
      e => {
        stool_pen.or_born(key(e), [
          f.n.from(@m.lit(4L)),
          f.m.from(@m.lit(0L)),
          f.st.born(P),
        ])
      },
      adds(place),
    )
  }
  // With `or_born` the new one goes through the arms as well.
  for one in [("by its key", by_key, 1L), ("or born", or_born, 0L)] {
    for place in [None, Some(0)] {
      for many in [2, 3] {
        for causes in [1, 2, 3] {
          let said = if place is Some(_) { ", with a place" } else { "" }
          came(
            "\{one.0}, \{many} rules, \{causes} causes\{said}",
            "6 4 \{(many * causes).to_int64() - one.2}",
            stools_module(Array::makei(many, _ => (one.1)(place))),
            [("Stool", "\"k\", \"n\", \"m\"")],
            async fn(t) {
              let id = t.seed(hall, [@trial.holds(hall.f.most, 0L)])
              pushed(t, id, Array::makei(causes, i => i.to_int64()))
            },
          )
        }
      }
    }
  }
}

///|
/// Whoever is second finds the desk that the first has made, and changes it. Nothing says which of the two that
/// is, so each is on record for both: for the new row, and for what has then been done to it.
async test "what two that make sure of one row do to it is on record by both" {
  let desk_pen = desks_with(false)
  let desk = desk_pen.entity()
  let sure = { way: ByKey, n: 1L, more: Some(1L), }
  let m = @m.module_("desks", [desk.part(), sit.part()], wires=w => {
    w.when_asked(sit, (_, _) => {
      [sure.step(desk_pen, None), sure.step(desk_pen, None)]
    })
  })
  came(
    "both make it with 1, and add 1 where they find it",
    "1 5, 7 2 |  born - - [[\"seed\",0]],  born - - [[\"Sit#1\",0],[\"Sit#2\",0]], n changed 1 2 [[\"Sit#1\",0],[\"Sit#2\",0]]",
    m,
    [
      ("Desk", "\"k\", \"n\""),
      ("_Change_", "\"column\", \"what\", \"was\", \"now\", \"by\""),
    ],
    async fn(t) {
      let id = t.seed(desk, [
        @trial.holds(desk.f.k, 1L),
        @trial.holds(desk.f.n, 5L),
        @trial.holds(desk.f.st, P),
      ])
      ignore(
        t.app().dispatch(sit, by=t.door().system("c"), [sit.f.desk.to(id)]),
      )
    },
  )
}

///|
priv struct Plate {
  n : @m.Field[Plate, Int64, @m.Fixed]
}

///|
let plate_pen : @m.Pen[Plate] = @m.pen(@m.name("Plate"), c => {
  n: c.col("n", @m.int),
})

///|
let plate : @m.Entity[Plate] = plate_pen.entity()

///|
/// When a rule about desk number 7 writes a plate as well.
priv enum Plates {
  /// Where it makes the desk.
  WhenMade
  /// Where it finds one.
  WhenFound
  /// Whichever of the two it does.
  Always
  /// Where it brings a desk that is there into another state.
  WhenTaken
}

///|
fn Plates::step(self : Plates, d_pen : @m.Pen[Desk]) -> @m.Step[Sit] {
  let d = d_pen.entity()
  let f = d.f
  let new_desk = d_pen.born(_ => {
    [f.k.from(@m.lit(7L)), f.n.from(@m.lit(1L)), f.st.born(P)]
  })
  let a_plate = plate_pen.born(_ => [plate.f.n.from(@m.lit(3L))])
  @m.at(
    d,
    _ => {
      match self {
        Always =>
          d_pen.or_born([f.k.matches(@m.lit(7L))], [
            f.n.from(@m.lit(1L)),
            f.st.born(P),
          ])
        _ =>
          @m.by_key(
            [f.k.matches(@m.lit(7L))],
            missing=if self is WhenMade {
              d_pen.apply(new_desk, more=[a_plate])
            } else {
              d_pen.apply(new_desk)
            },
          )
      }
    },
    (x, _) => {
      match self {
        WhenMade => @m.always(@m.skip(why="there is one"))
        WhenFound | Always =>
          @m.always(d_pen.apply(x.set(f.k, @m.lit(7L)), more=[a_plate]))
        WhenTaken =>
          @m.when(
            x[f.st].among([P]),
            d_pen.apply(x.moves(f.st, from=[P], to=H, or_refuse=no), more=[
              a_plate,
            ]),
          ).otherwise(@m.skip(why="it is taken"))
      }
    },
  )
}

///|
/// Which of several rules writes a plate may hang on which of them comes first, and that nobody has said. Then
/// each that may have written it is on record for it. What a rule does whether it is the first or not is by it
/// alone.
async test "what is made along with a row is on record by all that would have made it" {
  let desk_pen = desks_with(false)
  let desk = desk_pen.entity()
  let by = (all : Array[Int32]) => {
    "[\{all.map(n => "[\"Sit#\{n}\",0]").join(",")}]"
  }
  let go = async fn(
    name : String,
    plates : Plates,
    many : Int32,
    desk_by : Array[Int32],
    plates_by : Array[Array[Int32]],
  ) {
    let there = plates is WhenTaken
    let m = @m.module_("desks", [desk.part(), plate.part(), sit.part()], wires=w => {
      w.when_asked(sit, (_, _) => Array::makei(many, _ => plates.step(desk_pen)))
    })
    came(
      "\{name}, \{many} rules",
      [
        "Desk \{by(desk_by)}, Desk [[\"seed\",0]]",
        ..plates_by.map(all => "Plate \{by(all)}"),
      ].join(", "),
      m,
      [("_Change_", "\"entity\", \"by\"")],
      async fn(t) {
        let id = t.seed(desk, [
          @trial.holds(desk.f.k, if there { 7L } else { 1L }),
          @trial.holds(desk.f.n, 5L),
          @trial.holds(desk.f.st, P),
        ])
        ignore(
          t.app().dispatch(sit, by=t.door().system("c"), [sit.f.desk.to(id)]),
        )
      },
    )
  }
  go("with the new desk", WhenMade, 2, [1, 2], [[1, 2]])
  go("with the new desk", WhenMade, 3, [1, 2, 3], [[1, 2, 3]])
  go("where there is a desk", WhenFound, 2, [1, 2], [[1, 2]])
  go("where there is a desk", WhenFound, 3, [1, 2, 3], [[1, 2, 3], [1, 2, 3]])
  go("where a desk is taken", WhenTaken, 2, [1, 2], [[1, 2]])
  go("where a desk is taken", WhenTaken, 3, [1, 2, 3], [[1, 2, 3]])
  go("in any case", Always, 2, [1, 2], [[1], [2]])
  go("in any case", Always, 3, [1, 2, 3], [[1], [2], [3]])
}

///|
/// The one makes the desk and then the plate, or takes the desk and then makes the plate; the other does it the
/// other way about. They are not written alike, so it has to be said who is first.
async test "two that make the same along with a row, but not in one order, are not alike" {
  let desk_pen = desks_with(false)
  let desk = desk_pen.entity()
  let f = desk.f
  let a_plate = plate_pen.born(_ => [plate.f.n.from(@m.lit(3L))])
  let make = (desk_first : Bool) => {
    let new_desk = desk_pen.born(_ => {
      [f.k.from(@m.lit(7L)), f.n.from(@m.lit(1L)), f.st.born(P)]
    })
    @m.at(
      desk,
      _ => {
        @m.by_key(
          [f.k.matches(@m.lit(7L))],
          missing=if desk_first {
            desk_pen.apply(new_desk, more=[a_plate])
          } else {
            desk_pen.apply(a_plate, more=[new_desk])
          },
        )
      },
      (_, _) => @m.always(@m.skip(why="there is one")),
    )
  }
  let take = (desk_first : Bool) => {
    @m.at(
      desk,
      _ => @m.by_key([f.k.matches(@m.lit(1L))], missing=@m.skip(why="none")),
      (x, _) => {
        let moves = x.moves(f.st, from=[P], to=H, or_refuse=no)
        @m.when(
          x[f.st].among([P]),
          if desk_first {
            desk_pen.apply(moves, more=[a_plate])
          } else {
            desk_pen.apply(a_plate, more=[moves])
          },
        ).otherwise(@m.skip(why="it is taken"))
      },
    )
  }
  for one in [("both make the desk", make), ("both take the desk", take)] {
    for desk_first in [true, false] {
      let m = @m.module_("desks", [desk.part(), plate.part(), sit.part()], wires=w => {
        w.when_asked(sit, (_, _) => [(one.1)(desk_first), (one.1)(!desk_first)])
      })
      came(one.0, "needs an order", m, [("Desk", "\"k\", \"n\"")], async fn(t) {
        let id = t.seed(desk, [
          @trial.holds(f.k, 1L),
          @trial.holds(f.n, 5L),
          @trial.holds(f.st, P),
        ])
        ignore(
          t.app().dispatch(sit, by=t.door().system("c"), [sit.f.desk.to(id)]),
        )
      })
    }
  }
}
