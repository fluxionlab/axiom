// In one dispatch something is refused, and something else cannot be done at all: a row that this very dispatch has
// made is removed again. The declaration is wrong there, and that is not to be hidden behind a refusal, which a caller
// takes for an answer: it stops, whichever is listed first, whichever row comes first, and in either direction. Only
// what is said to come after one that refuses is not done any more, and so it cannot stop anything.

///|
struct Rack {
  nr : @m.Field[Rack, Int64, @m.Fixed]
}

///|
let rack_pen : @m.Pen[Rack] = @m.pen(
  @m.name("Rack"),
  c => { nr: c.col("nr", @m.int), },
  keys=c => [@m.key([c.nr.col()], or_refuse=no)],
)

///|
let rack : @m.Entity[Rack] = rack_pen.entity()

///|
struct Reel {
  rack : @m.Field[Reel, @m.Id[Rack], @m.Link]
  k : @m.Field[Reel, Int64, @m.Fixed]
  st : @m.Field[Reel, St, @m.Staged]
}

///|
let reel_pen : @m.Pen[Reel] = @m.pen(
  @m.name("Reel"),
  c => {
    rack: c.refers("rack_id", rack.name),
    k: c.col("k", @m.int),
    st: c.state("st", all=all_st, born=[P, H]),
  },
  keys=c => [@m.key([c.k.col()], or_refuse=no)],
)

///|
let reel : @m.Entity[Reel] = reel_pen.entity()

///|
struct Wind {
  rack : @m.Field[Wind, @m.Id[Rack], @m.Told]
}

///|
let wind : @m.Interaction[Wind, Unit, @m.System] = @m.interaction(
  "Wind",
  who=@m.system,
  outcome=@m.done(),
  i => { rack: i.arg_id("rack_id", rack.name, @m.anyones()), },
)

///|
let tangled : @m.Refusal = @m.refusal("TANGLED")

///|
/// The first reel is there, and it is refused.
fn refuses(place? : Int32) -> @m.Step[Wind] {
  @m.at(
    reel,
    _ => @m.by_key([reel.f.k.matches(@m.lit(1L))], missing=@m.refuse(no)),
    (_, _) => in_its_turn(reel_pen, place, @m.always(@m.refuse(tangled))),
  )
}

///|
/// A reel that is not there is made, and is removed as if it had been found.
fn cannot_be_done(i : Wind, place? : Int32) -> @m.Step[Wind] {
  let f = reel.f
  @m.at(
    reel,
    e => {
      reel_pen.or_born([f.k.matches(@m.lit(9L))], [
        f.rack.from(e[i.rack]),
        f.st.born(P),
      ])
    },
    (x, _) => {
      in_its_turn(reel_pen, place, @m.always(reel_pen.apply(x.remove())))
    },
  )
}

///|
/// What the caller is told on a rack with these reels.
async fn told_on_a_rack(
  name : String,
  expect : String,
  reels : Array[Int64],
  wires : (@m.Wiring) -> Unit,
) -> Unit {
  let m = @m.module_("reels", [rack.part(), reel.part(), wind.part()], wires~)
  for both_ways in [true, false] {
    on_both("\{name}, both ways \{both_ways}", expect, async fn(store) {
      let t = @trial.Trial::open(
        [m],
        store~,
        starts_at=start,
        numbered=true,
        both_ways~,
      ) catch {
        @app.Rejected(found) =>
          // It says of which two, and that neither is said to be first.
          return if found
            .iter()
            .all(f => {
              "\{f}".contains("which Reel there are") &&
              "\{f}".contains("Nothing says which is first")
            }) {
            "needs an order"
          } else {
            "not opened: \{found.map(f => "\{f}").join("; ")}"
          }
      }
      let id = t.seed(rack, [@trial.holds(rack.f.nr, 1L)])
      for k in reels {
        ignore(
          t.seed(reel, [
            @trial.holds(reel.f.rack, id),
            @trial.holds(reel.f.k, k),
            @trial.holds(reel.f.st, P),
          ]),
        )
      }
      let table = "SELECT \"k\", \"st\" FROM \{@names.table("Reel")} ORDER BY 1"
      let before = found(t, table)
      let got = try {
        ignore(
          t.app().dispatch(wind, by=t.door().system("c"), [wind.f.rack.to(id)]),
        )
        "done"
      } catch {
        @m.Refused(code~, ..) => code
        @app.Broken(why) => stopped_by(why)
        error => "\{error}"
      }
      assert_eq(found(t, table), before)
      t.close()
      got
    })
  }
}

///|
/// Which of the two is told hangs on who is first, so that has to be said.
async test "of two rules one is refused and the other cannot be done: it is not opened, whichever is listed first" {
  for listed in [false, true] {
    told_on_a_rack("refused first \{listed}", "needs an order", [1L], w => {
      w.when_asked(wind, (i, _) => {
        if listed {
          [refuses(), cannot_be_done(i)]
        } else {
          [cannot_be_done(i), refuses()]
        }
      })
    })
  }
}

///|
/// The rule makes a reel for each that has come to the state, and has another arm for each.
async test "one rule is refused for one cause and cannot be done for the other: it stops with what comes first" {
  let f = reel.f
  // By which of the two causes is first; and it is not opened where that is not said.
  for
    turn in [
      (Some(true), "TANGLED"),
      (Some(false), "made and removed"),
      (None, "needs an order"),
    ] {
    for reels in [[1L, 2L], [2L, 1L]] {
      for listed in [false, true] {
        told_on_a_rack(
          "reels \{reels.map(k => k.to_string()).join(" ")}, refused first \{listed}, turn \{@debug.to_string(turn.0)}",
          turn.1,
          reels,
          w => {
            w.when_asked(wind, (i, _) => {
              [
                @m.each(
                  reel,
                  within=f.rack,
                  of=e => e[i.rack],
                  where_=(_, _) => @m.lit(true),
                  (x, _) => {
                    @m.always(
                      reel_pen.apply(
                        x.moves(f.st, from=[P], to=D, or_refuse=no),
                      ),
                    )
                  },
                ),
              ]
            })
            w.on(f.st.enters(D), [
              @m.at(
                reel,
                e => {
                  reel_pen.or_born([f.k.matches(e[f.k] + @m.lit(10L))], [
                    f.rack.from(e[f.rack]),
                    f.st.born(P),
                  ])
                },
                (x, e) => {
                  let cases = if listed {
                    @m.when(e[f.k].equals(@m.lit(1L)), @m.refuse(tangled)).otherwise(
                      reel_pen.apply(x.remove()),
                    )
                  } else {
                    @m.when(
                      e[f.k].equals(@m.lit(2L)),
                      reel_pen.apply(x.remove()),
                    ).otherwise(@m.refuse(tangled))
                  }
                  match turn.0 {
                    Some(true) =>
                      reel_pen.in_turn(by=[e[f.k].first_least()], cases)
                    Some(false) =>
                      reel_pen.in_turn(by=[e[f.k].first_greatest()], cases)
                    None => cases
                  }
                },
              ),
            ])
          },
        )
      }
    }
  }
}

///|
async test "what is said to come after one that is refused is not done, and stops nothing" {
  for listed in [false, true] {
    for ends_first in [false, true] {
      told_on_a_rack(
        "refused first in the list \{listed}, stops before it \{ends_first}",
        if ends_first {
          "made and removed"
        } else {
          "TANGLED"
        },
        [1L],
        w => {
          w.when_asked(wind, (i, _) => {
            let (no, ends) = if ends_first { (2, 1) } else { (1, 2) }
            if listed {
              [refuses(place=no), cannot_be_done(i, place=ends)]
            } else {
              [cannot_be_done(i, place=ends), refuses(place=no)]
            }
          })
        },
      )
    }
  }
}

///|
/// One reel has been there and is refused, another is made first, which causes the rule: it goes through both, and what
/// has just been made is removed.
async test "one set has a row that is refused and one that cannot be done: it stops, unless the refused one is said to be first" {
  let f = reel.f
  let orders : Array[(String, @m.Through[Reel], String)] = [
    ("in no order", @m.any_order(why="each by itself"), "needs an order"),
    (
      "the refused one first",
      reel_pen.rows_in_turn(by=[f.k.rising()]),
      "TANGLED",
    ),
    (
      "the refused one last",
      reel_pen.rows_in_turn(by=[f.k.falling()]),
      "made and removed",
    ),
  ]
  for order in orders {
    for listed in [false, true] {
      told_on_a_rack(
        "\{order.0}, refused in the first arm \{listed}",
        order.2,
        [1L],
        w => {
          w.when_asked(wind, (i, _) => {
            [
              @m.at(
                reel,
                e => {
                  reel_pen.or_born([f.k.matches(@m.lit(9L))], [
                    f.rack.from(e[i.rack]),
                    f.st.born(P),
                  ])
                },
                (_, _) => @m.always(@m.skip(why="it is made")),
              ),
            ]
          })
          w.on(reel.born(), [
            @m.each(
              reel,
              within=f.rack,
              of=e => e[f.rack],
              where_=(_, _) => @m.lit(true),
              through=order.1,
              (x, _) => {
                if listed {
                  @m.when(x[f.k].equals(@m.lit(1L)), @m.refuse(tangled)).otherwise(
                    reel_pen.apply(x.remove()),
                  )
                } else {
                  @m.when(x[f.k].equals(@m.lit(9L)), reel_pen.apply(x.remove())).otherwise(
                    @m.refuse(tangled),
                  )
                }
              },
            ),
          ])
        },
      )
    }
  }
}
