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
/// What comes of two of them, where there is no desk number 7 and where there is one that has 5. It has to be said who
/// is first; then `none` and `one` have what comes of it where `a` is, and where `b` is.
async fn of_seven(
  name : String,
  a : OfSeven,
  b : OfSeven,
  none~ : (String, String),
  one~ : (String, String),
) -> Unit {
  let orders : Array[(String, (Int32?, Int32?))] = [
    ("", (None, None)),
    (", the one first", (Some(0), Some(1))),
    (", the other first", (Some(1), Some(0))),
  ]
  for there in [false, true] {
    for round in [false, true] {
      for order in orders {
        let desk_pen = desks_with(false)
        let desk = desk_pen.entity()
        let m = @m.module_("desks", [desk.part(), sit.part()], wires=w => {
          w.when_asked(sit, (_, _) => {
            let rules = [
              a.step(desk_pen, order.1.0),
              b.step(desk_pen, order.1.1),
            ]
            if round {
              rules.rev_in_place()
            }
            rules
          })
        })
        let ends = if there { one } else { none }
        came(
          "\{name}\{if there { ", one there" } else { "" }}\{if round { ", listed the other way" } else { "" }}\{order.0}",
          match order.1.0 {
            None => "needs an order"
            Some(0) => ends.0
            Some(_) => ends.1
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
              t
              .app()
              .dispatch(sit, by=t.door().system("c"), [sit.f.desk.to(id)]),
            )
          },
        )
      }
    }
  }
}

///|
async test "two that make sure of one row, each in its own way" {
  let one = (way : Written, n : Int64, more : Int64?) => { way, n, more, }
  let same = (x : String) => (x, x)
  for ways in [(OrBorn, OrBorn), (ByKey, ByKey), (OrBorn, ByKey)] {
    of_seven(
      "born otherwise",
      one(ways.0, 0L, None),
      one(ways.1, 1L, None),
      none=("1 5, 7 0", "1 5, 7 1"),
      one=same("7 5"),
    )
    of_seven(
      "all alike, and nothing more",
      one(ways.0, 0L, None),
      one(ways.1, 0L, None),
      none=same("1 5, 7 0"),
      one=same("7 5"),
    )
  }
  // Both are done to the new one: 0 + 1 + 2.
  of_seven(
    "both go on with the new one",
    one(OrBorn, 0L, Some(1L)),
    one(OrBorn, 0L, Some(2L)),
    none=same("1 5, 7 3"),
    one=same("7 8"),
  )
  // One makes it, and the other finds it: 0 + 1, whoever is first.
  of_seven(
    "neither goes on, and both do the same",
    one(ByKey, 0L, Some(1L)),
    one(ByKey, 0L, Some(1L)),
    none=same("1 5, 7 1"),
    one=same("7 7"),
  )
  // Whoever is second does its own: 0 + 2 or 0 + 1.
  of_seven(
    "neither goes on, and they do not the same",
    one(ByKey, 0L, Some(1L)),
    one(ByKey, 0L, Some(2L)),
    none=("1 5, 7 2", "1 5, 7 1"),
    one=same("7 8"),
  )
  // The first makes it and does nothing more: 0; the other way about it is found, and 1 is added.
  of_seven(
    "neither goes on, and one of them does nothing",
    one(ByKey, 0L, Some(1L)),
    one(ByKey, 0L, None),
    none=("1 5, 7 0", "1 5, 7 1"),
    one=same("7 6"),
  )
  // One goes on with the new one, and the other does nothing to what it finds: 0 + 1, whoever is first.
  of_seven(
    "one goes on, and the other does nothing",
    one(OrBorn, 0L, Some(1L)),
    one(ByKey, 0L, None),
    none=same("1 5, 7 1"),
    one=same("7 6"),
  )
  // Now it is this one that does nothing: 0 + 1 if it is first, and 0 if the other is.
  of_seven(
    "one goes on and does nothing, and the other adds to what it finds",
    one(OrBorn, 0L, None),
    one(ByKey, 0L, Some(1L)),
    none=("1 5, 7 1", "1 5, 7 0"),
    one=same("7 6"),
  )
  // Both do the same to a row that they find, and yet it is 0 + 1 + 1 or 0 + 1.
  of_seven(
    "one goes on, and both do the same",
    one(OrBorn, 0L, Some(1L)),
    one(ByKey, 0L, Some(1L)),
    none=("1 5, 7 2", "1 5, 7 1"),
    one=same("7 7"),
  )
}

///|
async test "the one that is made need not have the key that was looked for" {
  let makes = (d_pen : @m.Pen[Desk], k : Int64, place : Int32?) => {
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
      (_, _ : @m.Event[Desk, Sit]) => {
        in_its_turn(d_pen, place, @m.always(@m.skip(why="there is one")))
      },
    )
  }
  let two = async fn(
    name : String,
    a : Int64,
    b : Int64,
    ab : String,
    ba : String,
  ) {
    desks(
      "\{name}, nothing said",
      "needs an order",
      false,
      asks="Sit#1 ; Sit#2: which Desk there are",
      (d, _) => [makes(d, a, None), makes(d, b, None)],
    )
    desks(name, ab, false, (d, _) => {
      [makes(d, a, Some(0)), makes(d, b, Some(1))]
    })
    desks("\{name}, turned", ba, false, (d, _) => {
      [makes(d, a, Some(1)), makes(d, b, Some(0))]
    })
  }
  // Each makes one of its own, and there are no two with one key.
  let both = "1 5 p, 8 8 p, 9 9 p"
  two("two others", 8L, 9L, both, both)
  // Two with one key, and not the one that was looked for: the key tells.
  two("two others with one key", 8L, 8L, "refused", "refused")
  // One makes the row that the other looks for. If it is first the other finds it, and makes none.
  two("one of the two", 7L, 8L, "1 5 p, 7 7 p", "1 5 p, 7 7 p, 8 8 p")
}

///|
async test "one rule that makes sure of a row, for two causes" {
  let f = stool.f
  // `least`: which of the causes is first, if that is said.
  let sure = (
    least : Bool?,
    n : (@m.Event[Stool, Push]) -> @m.Expr[Stool, Push, Int64],
  ) => {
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
      (x, e) => {
        let cases = @m.always(stool_pen.apply(x.set(f.m, x[f.m] + @m.lit(1L))))
        match least {
          None => cases
          Some(true) =>
            stool_pen.in_turn(by=[e[push_.f.by].first_least()], cases)
          Some(false) =>
            stool_pen.in_turn(by=[e[push_.f.by].first_greatest()], cases)
        }
      },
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
  for
    one in [
      (None, "needs an order"),
      (Some(true), "6 4 2"),
      (Some(false), "6 4 2"),
    ] {
    go("the cause has no say", one.1, sure(one.0, _ => @m.lit(4L)), [1L, 2L, 3L])
  }
  for
    one in [
      (None, "needs an order"),
      (Some(true), "6 1 1"),
      (Some(false), "6 2 1"),
    ] {
    go(
      "the cause tells what it is given",
      one.1,
      sure(one.0, e => e[push_.f.by]),
      [1L, 2L],
    )
  }
}

///|
/// Two rules about stool number 6 for each of two causes, or more of them. One of the four makes the stool, and it is the
/// same whichever does. An order is asked for all the same, and one place for all of them says none.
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
    for said in ["nothing said", "one place", "each a place", "turned"] {
      for many in [2, 3] {
        for causes in [1, 2, 3] {
          let place = (i : Int32) => {
            match said {
              "nothing said" => None
              "one place" => Some(0)
              "each a place" => Some(i)
              _ => Some(many - i)
            }
          }
          came(
            "\{one.0}, \{many} rules, \{causes} causes, \{said}",
            if said is ("nothing said" | "one place") {
              "needs an order"
            } else {
              "6 4 \{(many * causes).to_int64() - one.2}"
            },
            stools_module(Array::makei(many, i => (one.1)(place(i)))),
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
/// Whoever is second finds the desk that the first has made, and changes it: the new row is on record for the first, and
/// what has then been done to it for the second.
async test "what two that make sure of one row do to it is on record by the one that does it" {
  let desk_pen = desks_with(false)
  let desk = desk_pen.entity()
  let sure = { way: ByKey, n: 1L, more: Some(1L), }
  for places in [(0, 1), (1, 0)] {
    let m = @m.module_("desks", [desk.part(), sit.part()], wires=w => {
      w.when_asked(sit, (_, _) => {
        [
          sure.step(desk_pen, Some(places.0)),
          sure.step(desk_pen, Some(places.1)),
        ]
      })
    })
    let (first, second) = if places.0 == 0 { (1, 2) } else { (2, 1) }
    came(
      "both make it with 1, and add 1 where they find it",
      "1 5, 7 2 |  born - - [[\"seed\",0]],  born - - [[\"Sit#\{first}\",0]], n changed 1 2 [[\"Sit#\{second}\",0]]",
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
fn Plates::step(
  self : Plates,
  d_pen : @m.Pen[Desk],
  place : Int32?,
) -> @m.Step[Sit] {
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
      let cases = match self {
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
      in_its_turn(d_pen, place, cases)
    },
  )
}

///|
/// Which of several rules writes a plate may hang on which of them comes first. What is written is on record by the rule
/// that wrote it, and by no other.
async test "what is made along with a row is on record by the one that made it" {
  let desk_pen = desks_with(false)
  let desk = desk_pen.entity()
  // `plates_by`: which of them make one, by their turns.
  let go = async fn(
    name : String,
    plates : Plates,
    many : Int32,
    plates_by : Array[Int32],
  ) {
    let there = plates is WhenTaken
    for said in ["nothing said", "in turn", "turned"] {
      let place = (i : Int32) => {
        match said {
          "nothing said" => None
          "in turn" => Some(i)
          _ => Some(many - 1 - i)
        }
      }
      let by = (turn : Int32) => {
        "[[\"Sit#\{if said == "in turn" { turn } else { many + 1 - turn }}\",0]]"
      }
      let m = @m.module_("desks", [desk.part(), plate.part(), sit.part()], wires=w => {
        w.when_asked(sit, (_, _) => {
          Array::makei(many, i => plates.step(desk_pen, place(i)))
        })
      })
      let all = plates_by.map(turn => "Plate \{by(turn)}")
      all.sort()
      came(
        "\{name}, \{many} rules, \{said}",
        if said == "nothing said" {
          "needs an order"
        } else {
          ["Desk \{by(1)}, Desk [[\"seed\",0]]", ..all].join(", ")
        },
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
  }
  go("with the new desk", WhenMade, 2, [1])
  go("with the new desk", WhenMade, 3, [1])
  go("where there is a desk", WhenFound, 2, [2])
  go("where there is a desk", WhenFound, 3, [2, 3])
  go("where a desk is taken", WhenTaken, 2, [1])
  go("where a desk is taken", WhenTaken, 3, [1])
  go("in any case", Always, 2, [1, 2])
  go("in any case", Always, 3, [1, 2, 3])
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
