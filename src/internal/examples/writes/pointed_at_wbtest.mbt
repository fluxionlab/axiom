// A rule that takes a row away, and another of its layer that lets something point at it. Whoever is first settles what is
// answered: that it is still referred to, or that it is not there. And two that each make what they have not found.

///|
struct Peg {
  row : @m.Field[Peg, Int64, @m.Fixed]
}

///|
let peg_pen : @m.Pen[Peg] = @m.pen(@m.name("Peg"), c => {
  row: c.col("row", @m.int),
})

///|
let peg : @m.Entity[Peg] = peg_pen.entity()

///|
struct Coat {
  peg : @m.Field[Coat, @m.Id[Peg]?, @m.Link]
}

///|
let coat_pen : @m.Pen[Coat] = @m.pen(@m.name("Coat"), c => {
  peg: c.refers_opt("peg_id", peg.name),
})

///|
let coat : @m.Entity[Coat] = coat_pen.entity()

///|
/// There is one of each row.
struct Plaque {
  row : @m.Field[Plaque, Int64, @m.Fixed]
}

///|
let plaque_pen : @m.Pen[Plaque] = @m.pen(
  @m.name("Plaque"),
  c => { row: c.col("row", @m.int), },
  keys=l => [@m.key([l.row.col()], or_refuse=@m.refusal("two_plaques"))],
)

///|
let plaque : @m.Entity[Plaque] = plaque_pen.entity()

///|
struct PutPeg {
  pegs : @m.Appends[PutPeg, Peg]
}

///|
let put_peg : @m.Interaction[PutPeg, Unit, @m.System] = @m.interaction(
  "PutPeg",
  who=@m.system,
  outcome=@m.done(),
  i => { pegs: i.appends_one(peg), },
  decide=(_, _, i) => [peg_pen.row(i.pegs, [peg.f.row.to(1L)])],
)

///|
struct Swap {
  peg : @m.Field[Swap, @m.Id[Peg], @m.Told]
}

///|
let swap : @m.Interaction[Swap, Unit, @m.System] = @m.interaction(
  "Swap",
  who=@m.system,
  outcome=@m.done(),
  i => { peg: i.arg_id("peg_id", peg.name, @m.anyones()), },
  decide=(_, _, _) => [],
)

///|
/// One takes the peg away, and the other hangs a coat on it, or on none. `takes` and `hangs`: the places that they are given.
fn taken_and_hung(
  takes : Int32?,
  hangs : Int32?,
  on_it~ : Bool = true,
) -> Array[@m.Module] {
  let parts = [peg.part(), coat.part(), put_peg.part(), swap.part()]
  [
    @m.module_("pegs", parts, wires=w => {
      w.when_asked(swap, (i, _) => {
        [
          @m.at(peg, e => @m.by_id(e[i.peg]), (p, _) => {
            let cases = @m.always(peg_pen.apply(p.remove()))
            match takes {
              None => cases
              Some(place) => peg_pen.in_turn(cases, place~)
            }
          }).as_read(coat),
          @m.at(peg, e => @m.by_id(e[i.peg]), (p, _) => {
            let cases = @m.always(
              coat_pen.births(_ => {
                [
                  coat.f.peg.from(
                    if on_it {
                      @m.some(p.id())
                    } else {
                      @m.none()
                    },
                  ),
                ]
              }),
            )
            match hangs {
              None => cases
              Some(place) => peg_pen.in_turn(cases, place~)
            }
          }).as_read(peg),
        ]
      })
    }),
  ]
}

///|
test "who takes a row away and who lets another point at it are told who is first, whatever is said of them" {
  let told = (takes, hangs) => {
    @app.check_all(taken_and_hung(takes, hangs)).map(f => "\{f}").join("\n")
  }
  inspect(
    told(None, None),
    content=(
      #|C73.who_is_first Swap#1 ; Swap#2: when Swap is asked, both have to do with which Peg there are, and one of them changes it. Nothing says which is first. Put the cases of both in in_turn(..) of the pen of Peg, the first with place=0 and the other with place=1: the other finds what the first has done
    ),
  )
  assert_eq(told(Some(0), Some(1)), "")
  assert_eq(told(Some(1), Some(0)), "")
  // A coat that hangs nowhere has nothing to do with the pegs.
  assert_eq(@app.check_all(taken_and_hung(None, None, on_it=false)).length(), 0)
}

///|
async test "what is answered is what whoever is first has left" {
  let on = async fn(store : @app.Store) {
    let answered = async fn(takes, hangs) {
      let trial = @trial.Trial::open(
        taken_and_hung(Some(takes), Some(hangs)),
        store~,
        starts_at=start,
      )
      let system = trial.door().system("the owner")
      let one = trial.app().dispatch(put_peg, by=system, []).born(peg)[0]
      let code = code(async fn() {
        ignore(trial.app().dispatch(swap, by=system, [swap.f.peg.to(one)]))
      })
      trial.close()
      code
    }
    assert_eq(answered(0, 1), "not_found")
    assert_eq(answered(1, 0), "still_referenced")
  }
  on(@app.sqlite(":memory:"))
  @bench.on_postgres("pointed_at", async fn(url) { on(@app.postgres(url)) })
}

///|
/// Two that each look for the plaque of a row, and make it where there is none. `places`: those that they are given.
fn two_that_label(places : (Int32, Int32)?) -> Array[@m.Module] {
  let parts = [peg.part(), plaque.part(), put_peg.part()]
  let puts_up = (place : Int32?) => {
    @m.at(
      plaque,
      e => {
        @m.by_key(
          [plaque.f.row.matches(e[peg.f.row])],
          missing=plaque_pen.births(_ => [plaque.f.row.from(e[peg.f.row])]),
        )
      },
      (_, _) => {
        let cases = @m.always(@m.skip(why="it is there"))
        match place {
          None => cases
          Some(place) => plaque_pen.in_turn(cases, place~)
        }
      },
    ).as_read(plaque)
  }
  [
    @m.module_("pegs", parts, wires=w => {
      w.on(peg.born(), [
        puts_up(places.map(both => both.0)),
        puts_up(places.map(both => both.1)),
      ])
    }),
  ]
}

///|
test "whoever makes what he has not found by its key is told who is first, whatever is said of him" {
  let told = places => {
    @app.check_all(two_that_label(places)).map(f => "\{f}").join("\n")
  }
  inspect(
    told(None),
    content=(
      #|C73.who_is_first pegs: Peg born#1 ; pegs: Peg born#2: when PutPeg is asked, both have to do with which Plaque there are, and one of them changes it. Nothing says which is first. Put the cases of both in in_turn(..) of the pen of Plaque, the first with place=0 and the other with place=1: the other finds what the first has done
    ),
  )
  assert_eq(told(Some((0, 1))), "")
}

///|
async test "the other one finds the plaque that the first has made" {
  let on = async fn(store : @app.Store) {
    let trial = @trial.Trial::open(
      two_that_label(Some((0, 1))),
      store~,
      starts_at=start,
    )
    let system = trial.door().system("the owner")
    ignore(trial.app().dispatch(put_peg, by=system, []))
    let rows = trial.under().env.driver.query(
      "SELECT \"row\" FROM \{@names.table("Plaque")}",
      [],
    )
    assert_eq(rows.length(), 1)
    trial.close()
  }
  on(@app.sqlite(":memory:"))
  @bench.on_postgres("pointed_at_2", async fn(url) { on(@app.postgres(url)) })
}
