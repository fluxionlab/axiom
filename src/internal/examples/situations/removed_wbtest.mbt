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
    let tag : @m.Entity[Tag] = @m.entity(@m.name("Tag"), c => {
      way: c.refers("way_id", way.name, on_remove~),
      k: c.mutable("k", @m.int),
    })
    let gone = (i : Go, place : Int32?) => {
      at_place(
        @m.at(way, e => @m.by_id(e[i.way], missing=@m.skip(why="gone")), (x, _) => {
          @m.always(@m.apply(x.remove()))
        }),
        place,
        way,
      )
    }
    let tagged = (i : Go, place : Int32?) => {
      at_place(
        @m.at(way, e => @m.by_id(e[i.way], missing=@m.skip(why="gone")), (x, _) => {
          @m.always(
            @m.apply(
              @m.born(tag, _ => {
                [tag.f.way.from(x.id()), tag.f.k.from(@m.lit(1L))]
              }),
            ),
          )
        }),
        place,
        way,
      )
    }
    let one = async fn(
      name : String,
      expect : String,
      seeded : Bool,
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
    one("it goes, then it would be tagged", " | ", false, i => {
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
      i => [gone(i, Some(1)), tagged(i, Some(0))],
    )
    // As with a key: each is right by itself, and what they come to together is refused by the reference.
    one(
      "nothing is said",
      if on_remove is @m.Refuse {
        "refused"
      } else {
        "needs an order"
      },
      false,
      i => [gone(i, None), tagged(i, None)],
    )
  }
}

///|
/// A row that is named may have been removed by an earlier dispatch, and whoever names it cannot know.
/// What was said to be done then is done.
async test "a row that is named has been removed long before" {
  let desk = desks_with(true)
  let f = desk.f
  let take = (i : Sit) => {
    @m.at(desk, e => @m.by_id(e[i.desk], missing=@m.skip(why="gone")), (x, _) => {
      @m.always(@m.apply(x.remove()))
    })
  }
  let count = (i : Sit, missing : @m.Then[Desk, Sit]) => {
    @m.at(desk, e => @m.by_id(e[i.desk], missing~), (x, _) => {
      @m.always(@m.apply(x.set(f.n, x[f.n] + @m.lit(1L))))
    })
  }
  let another : @m.Then[Desk, Sit] = @m.apply(
    @m.born(desk, _ => {
      [f.k.from(@m.lit(7L)), f.n.from(@m.lit(0L)), f.st.born(P)]
    }),
  )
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
  let another = (d : @m.Entity[Desk]) => {
    (
      @m.apply(
        @m.born(d, _ => {
          [d.f.k.from(@m.lit(7L)), d.f.n.from(@m.lit(0L)), d.f.st.born(P)]
        }),
      ) : @m.Then[Desk, Sit])
  }
  let at = (
    d : @m.Entity[Desk],
    find : (@m.Event[Desk, Sit]) -> @m.Target[Desk, Sit],
    place : Int32,
    does : (@m.Host[Desk, Sit]) -> @m.Effect[Desk, Sit],
  ) => {
    at_place(
      @m.at(d, find, (x, _) => @m.always(@m.apply(does(x)))),
      Some(place),
      d,
    )
  }
  let count = (d : @m.Entity[Desk], x : @m.Host[Desk, Sit]) => {
    x.set(d.f.n, x[d.f.n] + @m.lit(1L))
  }
  let by_number = (d : @m.Entity[Desk]) => {
    @m.by_key([d.f.k.matches(@m.lit(1L))], missing=another(d))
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
      at(d, e => @m.by_id(e[i.desk]), 0, x => x.set(d.f.k, @m.lit(2L))),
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
/// Two rules remove one row, and what points at it goes too: each does all of that, and it is done once.
async test "two remove one row with all that goes along" {
  let f = way.f
  let tag : @m.Entity[Tag] = @m.entity(@m.name("Tag"), c => {
    way: c.refers("way_id", way.name, on_remove=@m.RemoveToo),
    k: c.mutable("k", @m.int),
  })
  for places in [(None, None), (Some(0), Some(1)), (Some(1), Some(0))] {
    let gone = (i : Go, place : Int32?) => {
      at_place(
        @m.at(way, e => @m.by_id(e[i.way], missing=@m.skip(why="gone")), (x, _) => {
          @m.always(@m.apply(x.remove()))
        }),
        place,
        way,
      )
    }
    let m = @m.module_("refs", [way.part(), go.part(), tag.part()], wires=w => {
      w.when_asked(go, (i, _) => [gone(i, places.0), gone(i, places.1)])
    })
    came(
      "both remove it",
      " | ",
      m,
      [("Way", "\"st\", \"n\""), ("Tag", "\"k\", \"k\"")],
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
