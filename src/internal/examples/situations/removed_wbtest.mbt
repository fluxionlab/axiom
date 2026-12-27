// A row goes while another rule makes one that refers to it.

///|
struct Tag {
  way : @m.Field[Tag, @m.Id[Way], @m.Link]
  k : @m.Field[Tag, Int64, @m.Mutable]
}

///|
async test "a row goes while another is made that refers to it" {
  let f = way.f
  for on_remove in [@m.Refuse, @m.RemoveToo] {
    let how = if on_remove is @m.Refuse { "refuse" } else { "goes too" }
    let tag_pen : @m.Pen[Tag] = @m.pen(@m.name("Tag"), c => {
      way: c.refers("way_id", way.name, on_remove~),
      k: c.mutable("k", @m.int),
    })
    let tag : @m.Entity[Tag] = tag_pen.entity()
    // They meet in the way, and in the tag where that goes along with it.
    let turn = (place : Int32?, cases : @m.Cases[Way, Go]) => {
      in_its_turn(way_pen, place, in_its_turn(tag_pen, place, cases))
    }
    let gone = (i : Go, place : Int32?) => {
      @m.at(way, e => @m.by_id(e[i.way], missing=@m.skip(why="gone")), (x, _) => {
        turn(place, @m.always(way_pen.apply(x.remove())))
      })
    }
    let tagged = (i : Go, place : Int32?) => {
      @m.at(way, e => @m.by_id(e[i.way], missing=@m.skip(why="gone")), (x, _) => {
        turn(
          place,
          @m.always(
            tag_pen.births(_ => {
              [tag.f.way.from(x.id()), tag.f.k.from(@m.lit(1L))]
            }),
          ),
        )
      })
    }
    let one = async fn(
      name : String,
      expect : String,
      seeded : Bool,
      asks : String,
      rules : (Go) -> Array[@m.Step[Go]],
    ) {
      let m = @m.module_("refs", [way.part(), go.part(), tag.part()], wires=w => {
        w.when_asked(go, (i, _) => rules(i))
      })
      came(
        "\{how}: \{name}",
        expect,
        m,
        [("Way", "\"st\", \"n\""), ("Tag", "\"k\", \"k\"")],
        asks~,
        async fn(t) {
          let id = t.seed(way, [
            @trial.holds(f.n, 0L),
            @trial.holds(f.m, 0L),
            @trial.holds(f.st, P),
          ])
          if seeded {
            ignore(
              t.seed(tag, [
                @trial.holds(tag.f.way, id),
                @trial.holds(tag.f.k, 5L),
              ]),
            )
          }
          ignore(
            t.app().dispatch(go, by=t.door().system("c"), [go.f.way.to(id)]),
          )
        },
      )
    }
    one("it goes, then it would be tagged", " | ", false, "", i => {
      [gone(i, Some(0)), tagged(i, Some(1))]
    })
    one(
      "it is tagged, then it goes",
      if on_remove is @m.Refuse {
        "refused"
      } else {
        "made and removed"
      },
      false,
      "",
      i => [gone(i, Some(1)), tagged(i, Some(0))],
    )
    one(
      "nothing is said",
      "needs an order",
      false,
      if on_remove is @m.Refuse {
        "Go#1 ; Go#2: which Way there are"
      } else {
        "Go#1 ; Go#2: which Way there are, which Tag there are"
      },
      i => [gone(i, None), tagged(i, None)],
    )
  }
}

///|
/// A row that is named may have been removed by an earlier dispatch, and whoever names it cannot know.
/// What was said to be done then is done.
async test "a row that is named has been removed long before" {
  let desk_pen = desks_with(true)
  let desk = desk_pen.entity()
  let f = desk.f
  let take = (i : Sit) => {
    @m.at(desk, e => @m.by_id(e[i.desk], missing=@m.skip(why="gone")), (x, _) => {
      @m.always(desk_pen.apply(x.remove()))
    })
  }
  let count = (i : Sit, missing : @m.Then[Desk, Sit]) => {
    @m.at(desk, e => @m.by_id(e[i.desk], missing~), (x, _) => {
      @m.always(desk_pen.apply(x.set(f.n, x[f.n] + @m.lit(1L))))
    })
  }
  let another : @m.Then[Desk, Sit] = desk_pen.births(_ => {
    [f.k.from(@m.lit(7L)), f.n.from(@m.lit(0L)), f.st.born(P)]
  })
  let removal = @m.interaction("Take", who=@m.system, outcome=@m.done(), i => {
    ({ desk: i.arg_id("desk_id", desk.name, @m.anyones()), } : Sit)
  })
  for
    one in [
      (@m.skip(why="gone"), "nothing is done", ""),
      (another, "another is made", "7 0 p"),
      (@m.refuse(no), "it is refused", "refused"),
    ] {
    on_both(one.1, one.2, async fn(store) {
      let m = @m.module_("desks", [desk.part(), sit.part(), removal.part()], wires=w => {
        w.when_asked(removal, (i, _) => [take(i)])
        w.when_asked(sit, (i, _) => [count(i, one.0)])
      })
      let t = @trial.Trial::open([m], store~, starts_at=start)
      let id = t.seed(desk, [
        @trial.holds(f.k, 1L),
        @trial.holds(f.n, 5L),
        @trial.holds(f.st, P),
      ])
      let by = t.door().system("c")
      ignore(t.app().dispatch(removal, by~, [removal.f.desk.to(id)]))
      let got = outcome(
        t,
        () => ignore(t.app().dispatch(sit, by~, [sit.f.desk.to(id)])),
        () => {
          found(
            t,
            "SELECT \"k\", \"n\", \"st\" FROM \{@names.table("Desk")} ORDER BY 1",
          )
        },
      )
      let got = "\{got}\{held_late(t)}"
      t.close()
      got
    })
  }
}

///|
/// One before removes the row, or takes the number away by which it is found, and so another is made. Its
/// number is held from the start, as is all that is foretold.
async test "one before takes a row away, and another is made where there is none" {
  let another = (d_pen : @m.Pen[Desk]) => {
    let d = d_pen.entity()
    (
      d_pen.births(_ => {
        [d.f.k.from(@m.lit(7L)), d.f.n.from(@m.lit(0L)), d.f.st.born(P)]
      }) : @m.Then[Desk, Sit])
  }
  let at = (
    d_pen : @m.Pen[Desk],
    find : (@m.Event[Desk, Sit]) -> @m.Target[Desk, Sit],
    place : Int32,
    does : (@m.Host[Desk, Sit]) -> @m.Effect[Desk, Sit],
  ) => {
    let d = d_pen.entity()
    @m.at(d, find, (x, _) => {
      in_its_turn(d_pen, Some(place), @m.always(d_pen.apply(does(x))))
    })
  }
  let count = (d_pen : @m.Pen[Desk], x : @m.Host[Desk, Sit]) => {
    let d = d_pen.entity()
    x.set(d.f.n, x[d.f.n] + @m.lit(1L))
  }
  let by_number = (d_pen : @m.Pen[Desk]) => {
    let d = d_pen.entity()
    @m.by_key([d.f.k.matches(@m.lit(1L))], missing=another(d_pen))
  }
  desks("it is removed, and is looked for by its id", "7 0 p", false, (d, i) => {
    [
      at(d, e => @m.by_id(e[i.desk]), 0, x => x.remove()),
      at(d, e => @m.by_id(e[i.desk], missing=another(d)), 1, x => count(d, x)),
    ]
  })
  desks("it is removed, and is looked for by its number", "7 0 p", false, (d, i) => {
    [
      at(d, e => @m.by_id(e[i.desk]), 0, x => x.remove()),
      at(d, _ => by_number(d), 1, x => count(d, x)),
    ]
  })
  desks("it has another number by then", "2 5 p, 7 0 p", false, (d, i) => {
    [
      at(d, e => @m.by_id(e[i.desk]), 0, x => x.set(d.entity().f.k, @m.lit(2L))),
      at(d, _ => by_number(d), 1, x => count(d, x)),
    ]
  })
  desks("the other way round it is still there", "", false, (d, i) => {
    [
      at(d, e => @m.by_id(e[i.desk]), 1, x => x.remove()),
      at(d, _ => by_number(d), 0, x => count(d, x)),
    ]
  })
}

///|
/// The row that is there from the start is gone when it is looked for, so another is made; and what the new one
/// causes is about a third row, which nobody has named. That row is held before anything is done.
async test "what is caused by a row made where one before has taken the row away is told as well" {
  for by_id in [true, false] {
    let name = "looked for by its \{if by_id { "id" } else { "number" }}"
    let desk_pen = desks_with(false)
    let desk = desk_pen.entity()
    let f = desk.f
    let m = @m.module_("desks", [desk.part(), sit.part()], wires=w => {
      w.when_asked(sit, (i, _) => {
        let missing : @m.Then[Desk, Sit] = desk_pen.births(_ => {
          [f.k.from(@m.lit(7L)), f.n.from(@m.lit(0L)), f.st.born(P)]
        })
        [
          @m.at(desk, e => @m.by_id(e[i.desk]), (x, _) => {
            in_its_turn(
              desk_pen,
              Some(0),
              @m.always(desk_pen.apply(x.remove())),
            )
          }),
          @m.at(
            desk,
            e => {
              if by_id {
                @m.by_id(e[i.desk], missing~)
              } else {
                @m.by_key([f.k.matches(@m.lit(1L))], missing~)
              }
            },
            (_, _) => {
              in_its_turn(
                desk_pen,
                Some(1),
                @m.always(@m.skip(why="it is still there")),
              )
            },
          ),
        ]
      })
      w.on(desk.born(), [
        @m.at(
          desk,
          _ => {
            @m.by_key(
              [f.k.matches(@m.lit(3L))],
              missing=@m.skip(why="there is no third"),
            )
          },
          (x, _) => @m.always(desk_pen.apply(x.set(f.n, x[f.n] + @m.lit(1L)))),
        ),
      ])
    })
    came(name, "3 6 p, 7 0 p", m, [("Desk", "\"k\", \"n\", \"st\"")], async fn(
      t,
    ) {
      let seeds = async fn(k : Int64) {
        t.seed(desk, [
          @trial.holds(f.k, k),
          @trial.holds(f.n, 5L),
          @trial.holds(f.st, P),
        ])
      }
      ignore(seeds(3L))
      let one = seeds(1L)
      ignore(
        t.app().dispatch(sit, by=t.door().system("c"), [sit.f.desk.to(one)]),
      )
    })
  }
}

///|
/// Two rules remove one row, and what points at it goes too: each does all of that, and it is done once.
async test "two remove one row with all that goes along" {
  let f = way.f
  let tag_pen : @m.Pen[Tag] = @m.pen(@m.name("Tag"), c => {
    way: c.refers("way_id", way.name, on_remove=@m.RemoveToo),
    k: c.mutable("k", @m.int),
  })
  let tag : @m.Entity[Tag] = tag_pen.entity()
  for places in [(None, None), (Some(0), Some(1)), (Some(1), Some(0))] {
    let gone = (i : Go, place : Int32?) => {
      @m.at(way, e => @m.by_id(e[i.way], missing=@m.skip(why="gone")), (x, _) => {
        in_its_turn(
          tag_pen,
          place,
          in_its_turn(way_pen, place, @m.always(way_pen.apply(x.remove()))),
        )
      })
    }
    let m = @m.module_("refs", [way.part(), go.part(), tag.part()], wires=w => {
      w.when_asked(go, (i, _) => [gone(i, places.0), gone(i, places.1)])
    })
    let said = places.0 is Some(_)
    came(
      if said {
        "both remove it"
      } else {
        "both remove it, nothing said"
      },
      if said {
        " | "
      } else {
        "needs an order"
      },
      m,
      [("Way", "\"st\", \"n\""), ("Tag", "\"k\", \"k\"")],
      asks=if said {
        ""
      } else {
        "Go#1 ; Go#2: which Way there are, which Tag there are"
      },
      async fn(t) {
        let id = t.seed(way, [
          @trial.holds(f.n, 0L),
          @trial.holds(f.m, 0L),
          @trial.holds(f.st, P),
        ])
        for k in [5L, 6L] {
          ignore(
            t.seed(tag, [@trial.holds(tag.f.way, id), @trial.holds(tag.f.k, k)]),
          )
        }
        ignore(t.app().dispatch(go, by=t.door().system("c"), [go.f.way.to(id)]))
      },
    )
  }
}

///|
struct Clear {
  one : @m.Field[Clear, @m.Id[Hall], @m.Told]
  two : @m.Field[Clear, @m.Id[Hall], @m.Told]
}

///|
/// Two rules each take the stools of a hall away as long as few of them are held, and how many are held goes
/// by the stools. In two halls neither has anything to do with the other: a stool that is removed is of
/// the hall it has always been of. That there are two is not told by the columns.
async test "two remove the rows of two hosts, going by a total of the host" {
  let clear = @m.interaction("Clear", who=@m.system, outcome=@m.done(), i => {
    (
      {
        one: i.arg_id("one_id", hall.name, @m.anyones()),
        two: i.arg_id("two_id", hall.name, @m.anyones()),
      } : Clear)
  })
  let of = (which : @m.Field[Clear, @m.Id[Hall], @m.Told], place : Int32?) => {
    @m.each(
      stool,
      within=stool.f.hall,
      of=e => e[which],
      where_=(_, _) => @m.lit(true),
      rows=@m.OnlyOld,
      through=stool_pen.rows_in_turn(by=[stool.f.k.rising()]),
      (x, _) => {
        in_its_turn(
          stool_pen,
          place,
          @m.when(
            x[stool.f.hall.then(hall.f.held)].less(@m.lit(2L)),
            stool_pen.apply(x.remove()),
          ).otherwise(@m.skip(why="many are held")),
        )
      },
    )
  }
  let unsaid = "needs an order"
  for
    one in [
      ("of two halls", true, true, "3 7 p"),
      ("of one hall", false, true, "2 7 h, 3 7 p"),
      ("of two halls, nothing said", true, false, unsaid),
      ("of one hall, nothing said", false, false, unsaid),
    ] {
    let m = stools_module([], more=[clear.part()], wires=w => {
      w.when_asked(clear, (i, _) => {
        if one.2 {
          [of(i.one, Some(0)), of(i.two, Some(1))]
        } else {
          [of(i.one, None), of(i.two, None)]
        }
      })
    })
    let asks = if one.2 {
      ""
    } else {
      "Clear#1 ; Clear#2: which Stool there are, Hall.held"
    }
    came(one.0, one.3, m, [("Stool", "\"k\", \"n\", \"st\"")], asks~, async fn(
      t,
    ) {
      let halls = []
      for _ in 0..<3 {
        halls.push(t.seed(hall, [@trial.holds(hall.f.most, 0L)]))
      }
      for i, st in [P, H, P] {
        ignore(
          t.seed(stool, [
            @trial.holds(stool.f.hall, halls[i]),
            @trial.holds(stool.f.k, i.to_int64() + 1L),
            @trial.holds(stool.f.n, 7L),
            @trial.holds(stool.f.m, 0L),
            @trial.holds(stool.f.st, st),
          ]),
        )
      }
      ignore(
        t
        .app()
        .dispatch(clear, by=t.door().system("c"), [
          clear.f.one.to(halls[0]),
          clear.f.two.to(halls[if one.1 { 1 } else { 0 }]),
        ]),
      )
    })
  }
}

///|
/// Two causes, and for each the stool with one number is made and removed. What one of them does to the new
/// stool is told of this stool, and not of any there may be: another one is made beside it.
async test "a stool is made and removed twice, and another is made" {
  let make = (k : Int64, move_ : Int32, place : Int32?) => {
    how: OrMake(k),
    cond: All,
    yes: { n: Some(Lit(1L)), m: None, move_, },
    other: None,
    place,
  }
  for places in [(None, None), (Some(0), Some(1)), (Some(1), Some(0))] {
    let (a, b) = places
    // Whoever removes what this dispatch has made is refused.
    let expect = if a is None { "needs an order" } else { "refused" }
    for
      rules in [
        [make(7L, 0, a), make(6L, 3, b)],
        [make(6L, 3, b), make(7L, 0, a)],
      ] {
      on_both("made, and removed", expect, store => {
        engine_does(store, rules, false, [4L, 2L], [], 3L, false)
      })
    }
  }
}

///|
/// Each takes a stool as long as none is held. Which are held is asked in the condition of the total, or by a
/// condition with a name that is said there of the row: it is the same.
async test "two go by a total and move it, whose condition has a name" {
  let take = (k : Int64) => {
    how: ByK(k, false),
    cond: Held(1L),
    yes: { n: None, m: None, move_: 1, },
    other: None,
    place: None,
  }
  for named in [false, true] {
    let m = stools_module([take(1L), take(3L)].map(r => r.step(false)), named~)
    came("named: \{named}", "needs an order", m, [("Stool", "\"k\", \"st\"")], async fn(
      t,
    ) {
      let id = t.seed(hall, [@trial.holds(hall.f.most, 0L)])
      for k in [1L, 3L] {
        ignore(
          t.seed(stool, [
            @trial.holds(stool.f.hall, id),
            @trial.holds(stool.f.k, k),
            @trial.holds(stool.f.n, 0L),
            @trial.holds(stool.f.m, 0L),
            @trial.holds(stool.f.st, P),
          ]),
        )
      }
      pushed(t, id, [1L])
    })
  }
}
