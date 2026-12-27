// One rule goes by what another of its layer changes, and it is said of it that it goes by what was there before.
// Then it does, in every way in which a rule may go by something, whichever of the two is written first; and it comes to
// the same as if it were said to come first. Where the other is said to come first it goes by what that has left.

///|
/// One way to go by something.
priv struct OldRead {
  name : String
  /// It changes what the other goes by.
  writes : (Int32?) -> @m.Step[Prune]
  reads : (Int32?) -> @m.Step[Prune]
  /// It says itself that it goes by what was there.
  old : (@m.Step[Prune]) -> @m.Step[Prune]
  /// What is there in the end where it goes by what was there, and where it comes after the other.
  before : String
  after : String
}

///|
/// The cap of its vine tells it.
fn caps_it(
  by : (@m.Host[Vine, Prune], @m.Event[Vine, Prune]) -> @m.Expr[
    Vine,
    Prune,
    Int64,
  ],
  place : Int32?,
) -> @m.Step[Prune] {
  @m.at(vine, e => @m.by_id(e[prune.f.vine]), (x, e) => {
    of_the_vines(place, @m.always(vine_pen.apply(x.set(vine.f.cap, by(x, e)))))
  })
}

///|
fn old_reads() -> Array[OldRead] {
  let f = prune.f
  [
    {
      name: "which rows of a set",
      writes: place => capped(f.vine, place),
      reads: place => under_the_cap(None, place),
      old: step => step.as_read(vine.f.cap),
      before: "10, 5 | 1 3 g, 3 1 g, 8 1 g | 1, 1, 1",
      after: "10, 5 | 1 3 g, 3 1 g, 8 3 g | 1, 1, 1",
    },
    {
      name: "the first of a set",
      writes: place => capped(f.vine, place),
      reads: place => under_the_cap(Some(1), place),
      old: step => step.as_read(vine.f.cap),
      before: "10, 5 | 1 3 g, 3 1 g, 8 1 g | 1, 1, 1",
      after: "10, 5 | 1 1 g, 3 1 g, 8 3 g | 1, 1, 1",
    },
    {
      // By the weight, and where that is the same by the number.
      name: "what the rows of a set stand in line by",
      writes: place => heavy(f.last, place),
      reads: place => {
        @m.each(
          grape,
          within=grape.f.vine,
          of=e => e[f.vine],
          if_none=None,
          where_=(_, _) => @m.lit(true),
          through=@m.only_first(1, by=grape.f.w.falling(), more=[
            grape.f.k.rising(),
          ]),
          (x, _) => of_the_vines(place, @m.always(grape_pen.apply(picked(x)))),
        )
      },
      old: step => step.as_read(grape.f.w),
      before: "5, 5 | 1 1 p, 3 1 g, 8 11 g | 3, 1, 1",
      after: "5, 5 | 1 1 g, 3 1 g, 8 11 p | 1, 1, 3",
    },
    {
      // Each grape of the vine gets one more cask.
      name: "that another row is there",
      writes: place => new_grape((_, e) => e[f.vine], place),
      reads: place => {
        @m.each(
          grape,
          within=grape.f.vine,
          of=e => e[f.vine],
          if_none=None,
          where_=(_, _) => @m.lit(true),
          through=@m.any_order(why="each on its own"),
          (x, _) => {
            of_the_vines(
              place,
              @m.always(
                grape_pen.apply(
                  cask_pen.born(_ => {
                    [cask.f.no.from(x[grape.f.k]), cask.f.n.from(@m.lit(7L))]
                  }),
                ),
              ),
            )
          },
        )
      },
      old: step => step.as_read(grape),
      before: "5, 5 | 1 1 g, 3 1 g, 8 1 g, 20 1 g | 1, 7, 1, 1, 7",
      after: "5, 5 | 1 1 g, 3 1 g, 8 1 g, 20 1 g | 1, 7, 1, 1, 7, 7",
    },
    {
      // Each light grape of the vine gets one more cask.
      name: "by which column the rows of a set are chosen",
      writes: place => heavy(f.last, place),
      reads: place => {
        @m.each(
          grape,
          within=grape.f.vine,
          of=e => e[f.vine],
          if_none=None,
          where_=(x, _) => x[grape.f.w].less(@m.lit(5L)),
          through=@m.any_order(why="each on its own"),
          (x, _) => {
            of_the_vines(
              place,
              @m.always(
                grape_pen.apply(
                  cask_pen.born(_ => {
                    [cask.f.no.from(x[grape.f.k]), cask.f.n.from(@m.lit(7L))]
                  }),
                ),
              ),
            )
          },
        )
      },
      old: step => step.as_read(grape.f.w),
      before: "5, 5 | 1 1 g, 3 1 g, 8 11 g | 1, 7, 1, 1, 7",
      after: "5, 5 | 1 1 g, 3 1 g, 8 11 g | 1, 7, 1, 1",
    },
    {
      name: "that a row has this key",
      writes: place => new_grape((_, e) => e[f.vine], place),
      reads: place => {
        @m.at(
          grape,
          e => {
            @m.by_key(
              [grape.f.vine.matches(e[f.vine]), grape.f.k.matches(@m.lit(20L))],
              missing=@m.skip(why="none"),
            )
          },
          (x, _) => of_the_vines(place, @m.always(grape_pen.apply(grown(x)))),
        )
      },
      old: step => step.as_read(grape),
      before: "5, 5 | 1 1 g, 3 1 g, 8 1 g, 20 1 g | 1, 1, 1",
      after: "5, 5 | 1 1 g, 3 1 g, 8 1 g, 20 3 g | 1, 1, 1",
    },
    {
      name: "which arm",
      writes: place => capped(f.vine, place),
      reads: place => or_picked(f.grape, low, place),
      old: step => step.as_read(vine.f.cap),
      before: "10, 5 | 1 3 g, 3 1 g, 8 1 g | 1, 1, 1",
      after: "10, 5 | 1 1 p, 3 1 g, 8 1 g | 3, 1, 1",
    },
    {
      name: "which row it is about",
      writes: place => capped(f.vine, place),
      reads: place => {
        @m.at(grape, e => @m.by_id(@m.choose(low_(e), e[f.grape], e[f.next])), (
          x,
          _,
        ) => of_the_vines(place, @m.always(grape_pen.apply(grown(x)))))
      },
      old: step => step.as_read(vine.f.cap),
      before: "10, 5 | 1 3 g, 3 1 g, 8 1 g | 1, 1, 1",
      after: "10, 5 | 1 1 g, 3 3 g, 8 1 g | 1, 1, 1",
    },
    {
      // The weight becomes 1, as it is, or 11 where the cap is 10; and heavy as it is then it goes on.
      name: "what it writes",
      writes: place => capped(f.vine, place),
      reads: place => {
        @m.at(grape, e => @m.by_id(e[f.grape]), (x, e) => {
          let cap = e[f.vine.then(vine.f.cap)]
          of_the_vines(
            place,
            @m.always(
              grape_pen.apply(
                x.moves(grape.f.st, from=[Green], to=Soft, or_refuse=no),
                more=[x.set(grape.f.w, cap + cap - @m.lit(9L))],
              ),
            ),
          )
        })
      },
      old: step => step.as_read(vine.f.cap),
      before: "10, 5 | 1 1 s, 3 1 g, 8 1 g | 1, 1, 1",
      after: "10, 5 | 1 11 p, 3 1 g, 8 1 g | 3, 1, 1",
    },
    {
      name: "what it writes into the row it makes, as its own row is afterwards",
      writes: place => heavy(f.grape, place),
      reads: place => {
        @m.at(grape, e => @m.by_id(e[f.grape]), (_, e) => {
          of_the_vines(
            place,
            @m.always(
              grape_pen.apply(
                grape_pen.born(after => {
                  [
                    grape.f.vine.from(e[f.vine]),
                    grape.f.cask.from(e[f.cask]),
                    grape.f.k.from(@m.lit(20L)),
                    grape.f.w.from(after[grape.f.w]),
                    grape.f.st.born(Green),
                  ]
                }),
              ),
            ),
          )
        })
      },
      old: step => step.as_read(grape.f.w),
      before: "5, 5 | 1 11 g, 3 1 g, 8 1 g, 20 1 g | 1, 1, 1",
      after: "5, 5 | 1 11 g, 3 1 g, 8 1 g, 20 11 p | 1, 1, 3",
    },
    {
      name: "whom something points at",
      writes: place => {
        @m.at(vine, e => @m.by_id(e[f.vine]), (x, e) => {
          of_the_vines(
            place,
            @m.always(vine_pen.apply(x.set(vine.f.pick, e[f.cask].pointer()))),
          )
        })
      },
      reads: place => {
        or_picked(
          f.grape,
          (_, e) => {
            e[f.vine.then(vine.f.pick)].points_at(e[f.grape.then(grape.f.cask)])
          },
          place,
        )
      },
      old: step => step.as_read(vine.f.pick),
      before: "5, 5 | 1 3 g, 3 1 g, 8 1 g | 1, 1, 1",
      after: "5, 5 | 1 1 p, 3 1 g, 8 1 g | 3, 1, 1",
    },
    {
      name: "what is computed of a row that is written",
      writes: place => heavy(f.last, place),
      reads: place => caps_it((x, _) => x[vine.f.load], place),
      old: step => step.as_read(vine.f.load),
      before: "2, 5 | 1 1 g, 3 1 g, 8 11 g | 1, 1, 1",
      after: "12, 5 | 1 1 g, 3 1 g, 8 11 g | 1, 1, 1",
    },
    {
      name: "what is computed of a row that is made",
      writes: place => new_grape((_, e) => e[f.vine], place),
      reads: place => caps_it((x, _) => x[vine.f.many], place),
      old: step => step.as_read(vine.f.many),
      before: "2, 5 | 1 1 g, 3 1 g, 8 1 g, 20 1 g | 1, 1, 1",
      after: "3, 5 | 1 1 g, 3 1 g, 8 1 g, 20 1 g | 1, 1, 1",
    },
    {
      name: "what is computed of a row that has come into a state",
      writes: place => {
        @m.at(grape, e => @m.by_id(e[f.grape]), (x, _) => {
          of_the_vines(place, @m.always(grape_pen.apply(picked(x))))
        })
      },
      reads: place => caps_it((x, _) => x[vine.f.picks], place),
      old: step => step.as_read(vine.f.picks),
      before: "0, 5 | 1 1 p, 3 1 g, 8 1 g | 3, 1, 1",
      after: "1, 5 | 1 1 p, 3 1 g, 8 1 g | 3, 1, 1",
    },
    {
      name: "the state of a row",
      writes: place => {
        @m.at(grape, e => @m.by_id(e[f.grape]), (x, _) => {
          of_the_vines(
            place,
            @m.always(
              grape_pen.apply(
                x.moves(grape.f.st, from=[Green], to=Fallen, or_refuse=no),
              ),
            ),
          )
        })
      },
      reads: place => {
        caps_it(
          (_, e) => {
            @m.choose(
              e[f.grape.then(grape.f.st)].among([Green]),
              @m.lit(7L),
              @m.lit(8L),
            )
          },
          place,
        )
      },
      old: step => step.as_read(grape.f.st),
      before: "7, 5 | 1 1 f, 3 1 g, 8 1 g | 1, 1, 1",
      after: "8, 5 | 1 1 f, 3 1 g, 8 1 g | 1, 1, 1",
    },
    {
      // It is changed by nobody, and nothing hangs on it.
      name: "what nobody changes",
      writes: place => heavy(f.next, place),
      reads: place => caps_it((x, _) => x[vine.f.many], place),
      old: step => step.as_read(vine.f.many),
      before: "2, 5 | 1 1 g, 3 11 g, 8 1 g | 1, 1, 1",
      after: "2, 5 | 1 1 g, 3 11 g, 8 1 g | 1, 1, 1",
    },
  ]
}

///|
/// In which way the two are told.
#derive(Debug)
priv enum OfTwo {
  /// Nothing says who is first: only that the one goes by what was there.
  NotSaid(reads_first~ : Bool)
  ReadsFirst
  WritesFirst
}

///|
fn[V] as_told(
  told : OfTwo,
  writes : (Int32?) -> @m.Step[V],
  reads : (Int32?) -> @m.Step[V],
  old : (@m.Step[V]) -> @m.Step[V],
) -> Array[@m.Step[V]] {
  match told {
    NotSaid(reads_first=true) => [old(reads(None)), writes(None)]
    NotSaid(reads_first=false) => [writes(None), old(reads(None))]
    ReadsFirst => [writes(Some(1)), reads(Some(0))]
    WritesFirst => [writes(Some(0)), reads(Some(1))]
  }
}

///|
let of_two : Array[OfTwo] = [
  NotSaid(reads_first=true),
  NotSaid(reads_first=false),
  ReadsFirst,
  WritesFirst,
]

///|
async fn as_it_was(
  name : String,
  before~ : String,
  after~ : String,
  module_ : (OfTwo) -> @m.Module,
) -> Unit {
  let cap = @kernel.Cap::mint()
  for told in of_two {
    on_both(
      "\{name}, \{@debug.to_string(told)}",
      if told is WritesFirst {
        after
      } else {
        before
      },
      async fn(store) {
        let t = opened_unsaid([module_(told)], store) catch {
          @app.Rejected(found) =>
            return "not opened: \{found.map(f => "\{f}").join("; ")}"
        }
        let there = planted(t)
        let stops = @bench.Stops::new(_ => false)
        let got = outcome(t, () => pruned(t, cap, there, stops.probe()), () => {
          stands(t)
        })
        let got = "\{got}\{held_late(t)}"
        t.close()
        got
      },
    )
  }
}

///|
async test "a rule that says so goes by what was there before, in every way it may go by something" {
  for one in old_reads() {
    as_it_was(one.name, before=one.before, after=one.after, told => {
      vines(as_told(told, one.writes, one.reads, one.old))
    })
  }
}

///|
/// Grape 1 gets soft, and by that heavy; and its vine gets as cap what it weighs.
async test "a rule that says so goes by what has caused it, as the layer has found that" {
  as_it_was(
    "what has caused it",
    before="1, 5 | 1 11 s, 3 1 g, 8 1 g | 1, 1, 1",
    after="11, 5 | 1 11 s, 3 1 g, 8 1 g | 1, 1, 1",
    told => {
      vines(
        [
          @m.at(grape, e => @m.by_id(e[prune.f.grape]), (x, _) => {
            @m.always(
              grape_pen.apply(
                x.moves(grape.f.st, from=[Green], to=Soft, or_refuse=no),
              ),
            )
          }),
        ],
        soft=as_told(
          told,
          place => {
            @m.at(grape, e => @m.by_id(e.id()), (x, _) => {
              of_the_vines(
                place,
                @m.always(grape_pen.apply(x.set(grape.f.w, @m.lit(11L)))),
              )
            })
          },
          place => {
            @m.at(vine, e => @m.by_id(e[grape.f.vine]), (x, e) => {
              of_the_vines(
                place,
                @m.always(vine_pen.apply(x.set(vine.f.cap, e[grape.f.w]))),
              )
            })
          },
          step => step.as_read(grape.f.w),
        ),
      )
    },
  )
}

///|
struct Lord {
  no : @m.Field[Lord, Int64, @m.Fixed]
}

///|
let lord_pen : @m.Pen[Lord] = @m.pen(@m.name("Lord"), c => {
  no: c.col("no", @m.int),
})

///|
let lord : @m.Entity[Lord] = lord_pen.entity()

///|
let a_lord : @m.Who[Lord] = @m.callers("lord", of=lord, never_stops="a try")

///|
struct Lid {
  n : @m.Field[Lid, Int64, @m.Mutable]
}

///|
let lid_pen : @m.Pen[Lid] = @m.pen(@m.name("Lid"), c => {
  n: c.mutable("n", @m.int),
})

///|
let lid : @m.Entity[Lid] = lid_pen.entity()

///|
struct Urn {
  lid : @m.Field[Urn, @m.Id[Lid], @m.Link]
  st : @m.Field[Urn, Ripe, @m.Staged]
}

///|
let urn_pen : @m.Pen[Urn] = @m.pen(@m.name("Urn"), c => {
  lid: c.refers("lid_id", lid.name),
  st: c.state("st", all=[Green, Soft, Picked, Fallen], born=[Green]),
})

///|
let urn : @m.Entity[Urn] = urn_pen.entity()

///|
struct Page {
  lord : @m.Field[Page, @m.Id[Lord], @m.Link]
  other : @m.Field[Page, @m.Id[Lord], @m.Link]
  urn : @m.Field[Page, @m.Id[Urn], @m.Link]
  st : @m.Field[Page, Ripe, @m.Staged]
}

///|
let page_pen : @m.Pen[Page] = @m.pen(@m.name("Page"), c => {
  lord: c.refers("lord_id", lord.name, on_remove=RemoveToo),
  other: c.refers("other_id", lord.name, on_remove=RemoveToo),
  urn: c.refers("urn_id", urn.name),
  st: c.state("st", all=[Green, Soft, Picked, Fallen], born=[Green]),
})

///|
let page : @m.Entity[Page] = page_pen.entity()

///|
struct Dismiss {
  page : @m.Field[Dismiss, @m.Id[Page], @m.Told]
}

///|
let dismiss : @m.Interaction[Dismiss, Unit, @m.System] = @m.interaction(
  "Dismiss",
  who=@m.system,
  outcome=@m.done(),
  i => { page: i.arg_id("page_id", page.name, @m.anyones()), },
)

///|
fn[H] by_the_lord(
  place : Int32?,
  cases : @m.Cases[H, Page],
) -> @m.Cases[H, Page] {
  match place {
    Some(place) => lord_pen.in_turn(place~, cases)
    None => cases
  }
}

///|
/// Somebody is gone, and it is asked whether he counts.
async test "a rule that says so goes by who was there before" {
  for told in of_two {
    let m = @m.module_(
      "pages",
      [lord.part(), lid.part(), urn.part(), page.part(), dismiss.part()],
      wires=w => {
        w.when_asked(dismiss, (i, _) => {
          [
            @m.at(page, e => @m.by_id(e[i.page], missing=@m.skip(why="gone")), (
              x,
              _,
            ) => {
              @m.always(
                page_pen.apply(
                  x.moves(page.f.st, from=[Green], to=Soft, or_refuse=no),
                ),
              )
            }),
          ]
        })
        w.on(
          page.f.st.enters(Soft),
          as_told(
            told,
            place => {
              @m.at(lord, e => @m.by_id(e[page.f.lord]), (x, _) => {
                by_the_lord(place, @m.always(lord_pen.apply(x.remove())))
              })
            },
            place => {
              @m.at(urn, e => @m.by_id(e[page.f.urn]), (x, e) => {
                by_the_lord(
                  place,
                  @m.when(
                    a_lord.is_live(e[page.f.lord]),
                    @m.skip(why="he is there"),
                  ).otherwise(
                    urn_pen.apply(
                      x.moves(urn.f.st, from=[Green], to=Soft, or_refuse=no),
                    ),
                  ),
                )
              })
            },
            step => step.as_read(lord).as_read(page),
          ),
        )
        w.on(urn.f.st.enters(Soft), [
          @m.at(lid, e => @m.by_id(e[urn.f.lid]), (x, _) => {
            @m.always(lid_pen.apply(x.set(lid.f.n, x[lid.f.n] + @m.lit(1L))))
          }),
        ])
      },
    )
    on_both(
      @debug.to_string(told),
      if told is WritesFirst {
        "1"
      } else {
        "0"
      },
      async fn(store) {
        let t = opened_unsaid([m], store) catch {
          @app.Rejected(found) =>
            return "not opened: \{found.map(f => "\{f}").join("; ")}"
        }
        let lords = [
          t.seed(lord, [@trial.holds(lord.f.no, 1L)]),
          t.seed(lord, [@trial.holds(lord.f.no, 2L)]),
        ]
        let its = t.seed(lid, [@trial.holds(lid.f.n, 0L)])
        let of = t.seed(urn, [
          @trial.holds(urn.f.lid, its),
          @trial.holds(urn.f.st, Green),
        ])
        let id = t.seed(page, [
          @trial.holds(page.f.lord, lords[0]),
          @trial.holds(page.f.other, lords[1]),
          @trial.holds(page.f.urn, of),
          @trial.holds(page.f.st, Green),
        ])
        let got = outcome(
          t,
          () => {
            ignore(
              t
              .app()
              .dispatch(dismiss, by=t.door().system("c"), [
                dismiss.f.page.to(id),
              ]),
            )
          },
          () => found(t, "SELECT \"n\" FROM \{@names.table("Lid")}"),
        )
        t.close()
        got
      },
    )
  }
}
