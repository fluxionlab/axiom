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
