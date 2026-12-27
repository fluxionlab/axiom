// A set is gone through in order, and one of its rows takes another of them along. What is asked of the one that
// has gone is never asked, so it comes to the same whether a rule writes it out or asks whether the row still
// counts, and whether it wants a yes or a no. Of the row that is the cause it is asked all the same.

///|
struct Loft {
  k : @m.Field[Loft, Int64, @m.Fixed]
  many : @m.Field[Loft, Int64, @m.Derived]
  many_asked : @m.Field[Loft, Int64, @m.Derived]
  all : @m.Field[Loft, Int64, @m.Derived]
  all_asked : @m.Field[Loft, Int64, @m.Derived]
}

///|
let loft_pen : @m.Pen[Loft] = @m.pen(@m.name("Loft"), c => {
  k: c.col("k", @m.int),
  many: c.derived("many", @m.int),
  many_asked: c.derived("many_asked", @m.int),
  all: c.derived("all", @m.int),
  all_asked: c.derived("all_asked", @m.int),
})

///|
let loft : @m.Entity[Loft] = loft_pen.entity()

///|
/// It goes with the one it is in, and with the one it is tied to.
struct Hamper {
  loft : @m.Field[Hamper, @m.Id[Loft], @m.Link]
  inside : @m.Field[Hamper, @m.Id[Hamper]?, @m.Link]
  tied : @m.Field[Hamper, @m.Id[Hamper]?, @m.Link]
  k : @m.Field[Hamper, Int64, @m.Fixed]
  n : @m.Field[Hamper, Int64, @m.Mutable]
  st : @m.Field[Hamper, St, @m.Staged]
}

///|
let hamper_name : @m.Name[Hamper] = @m.name("Hamper")

///|
let hamper_pen : @m.Pen[Hamper] = @m.pen(hamper_name, c => {
  loft: c.refers("loft_id", loft.name),
  inside: c.refers_opt("inside_id", hamper_name, on_remove=@m.RemoveToo),
  tied: c.refers_opt("tied_id", hamper_name, on_remove=@m.RemoveToo),
  k: c.col("k", @m.int),
  n: c.mutable("n", @m.int),
  st: c.state("st", all=all_st, born=[P]),
})

///|
let hamper : @m.Entity[Hamper] = hamper_pen.entity()

///|
struct Docket {
  loft : @m.Field[Docket, @m.Id[Loft], @m.Link]
  says : @m.Field[Docket, Int64, @m.Fixed]
}

///|
let docket_pen : @m.Pen[Docket] = @m.pen(@m.name("Docket"), c => {
  loft: c.refers("loft_id", loft.name),
  says: c.col("says", @m.int),
})

///|
let docket : @m.Entity[Docket] = docket_pen.entity()

///|
struct InLoft {
  loft : @m.Field[InLoft, @m.Id[Loft], @m.Told]
  named : @m.Field[InLoft, @m.Id[Hamper], @m.Found]
}

///|
/// How it is asked that its number is less than five.
#derive(Eq, Debug)
priv enum AskedHow {
  NotAtAll
  Written
  Counts
  /// That it is not five or more.
  WrittenNo
  /// That it is not one of those with five or more.
  CountsNo
}

///|
fn hampers(small : Bool) -> @m.Who[Hamper] {
  let five = @m.lit(5L)
  @m.callers("hamper", of=hamper, never_stops="for this example").only(
    if small {
      "small"
    } else {
      "great"
    },
    me => {
      let n = me[hamper.f.n]
      if small {
        n.less(five)
      } else {
        n.at_least(five)
      }
    },
    or_refuse=no,
  )
}

///|
fn[H, V] AskedHow::of(
  self : AskedHow,
  n : () -> @m.Expr[H, V, Int64],
  id : @m.Expr[H, V, @m.Id[Hamper]],
) -> @m.Expr[H, V, Bool] {
  match self {
    NotAtAll => @m.lit(true)
    Written => n().less(@m.lit(5L))
    Counts => hampers(true).is_live(id)
    WrittenNo => n().at_least(@m.lit(5L)).negate()
    CountsNo => hampers(false).is_live(id).negate()
  }
}

///|
fn in_loft(name : String) -> @m.Interaction[InLoft, Unit, @m.System] {
  @m.interaction(name, who=@m.system, outcome=@m.done(), i => {
    loft: i.arg_id("loft_id", loft.name, @m.anyones()),
    named: i.arg_row(
      "named",
      hamper_name,
      missing=no,
      on_its_own="for this example",
    ),
  })
}

///|
fn totals(w : @m.Wiring) -> Unit {
  let by = hamper.f.loft
  let small = (how : AskedHow) => {
    (x : @m.Raw[Hamper, @m.Plain]) => {
      if how is Written {
        x[hamper.f.n].less(@m.lit(5L))
      } else {
        hampers(true).is_live(x.id())
      }
    }
  }
  let value = (x : @m.Raw[Hamper, @m.Plain]) => x[hamper.f.n]
  w.compute(loft.f.many, @m.count(hamper, by~, where_=small(Written)))
  w.compute(loft.f.many_asked, @m.count(hamper, by~, where_=small(Counts)))
  w.compute(loft.f.all, @m.sum(hamper, by~, value~, where_=small(Written)))
  w.compute(loft.f.all_asked, @m.sum(hamper, by~, value~, where_=small(Counts)))
}

///|
/// A loft with these, each with its number and the places of what it is in and what it is tied to.
async fn lofts_of(
  t : @trial.Trial,
  k : Int64,
  them : Array[(Int64, Int32?, Int32?)],
) -> (@m.Id[Loft], Array[@m.Id[Hamper]]) {
  let f = hamper.f
  let here = t.seed(loft, [@trial.holds(loft.f.k, k)])
  let ids : Array[@m.Id[Hamper]] = []
  for i, one in them {
    let (n, inside, tied) = one
    ids.push(
      t.seed(hamper, [
        @trial.holds(f.loft, here),
        @trial.holds(f.inside, inside.map(at => ids[at])),
        @trial.holds(f.tied, tied.map(at => ids[at])),
        @trial.holds(f.k, i.to_int64() + 1L),
        @trial.holds(f.n, n),
        @trial.holds(f.st, P),
      ]),
    )
  }
  (here, ids)
}

///|
/// The hampers of this loft with their numbers, what the dockets say, and the totals: how many and how much, each
/// written out and asked.
async fn of_loft(t : @trial.Trial, k : Int64) -> String {
  let at = "\"loft_id\" = (SELECT \"id\" FROM \{@names.table("Loft")} WHERE \"k\" = \{k})"
  let hampers = found(
    t,
    "SELECT \"k\", \"n\" FROM \{@names.table("Hamper")} WHERE \{at} ORDER BY 1",
  )
  let dockets = found(
    t,
    "SELECT \"says\" FROM \{@names.table("Docket")} WHERE \{at} ORDER BY 1",
  )
  let totals = found(
    t,
    "SELECT \"many\", \"many_asked\", \"all\", \"all_asked\" FROM \{@names.table("Loft")} WHERE \"k\" = \{k}",
  )
  "\{hampers} | \{dockets} | \{totals}"
}

///|
async test "a row that has gone along with one before it is not asked, however that is said" {
  let f = hamper.f
  let cases = []
  for what in 0..<3 {
    for how in [AskedHow::NotAtAll, Written, Counts, WrittenNo, CountsNo] {
      cases.push((what, how, in_loft("Go\{cases.length()}")))
    }
  }
  let parts = [loft.part(), hamper.part(), docket.part()]
  for case in cases {
    parts.push(case.2.part())
  }
  let mod = @m.module_("lofts", parts, wires=w => {
    totals(w)
    for case in cases {
      let (what, how, ask) = case
      w.when_asked(ask, (i, _) => {
        [
          @m.each(
            hamper,
            within=f.loft,
            of=e => e[i.loft],
            where_=(x, _) => how.of(() => x[f.n], x.id()),
            through=if what == 2 {
              @m.only_first(2, by=f.k.rising())
            } else {
              hamper_pen.rows_in_turn(by=[f.k.rising()])
            },
            (x, e) => {
              let first = x[f.k].less(@m.lit(2L))
              match what {
                0 => @m.always(hamper_pen.apply(x.remove()))
                1 =>
                  @m.when(
                    e[i.named.then(f.n)].at_least(@m.lit(4L)),
                    docket_pen.births(_ => {
                      [
                        docket.f.loft.from(e[i.loft]),
                        docket.f.says.from(@m.lit(7L)),
                      ]
                    }),
                  )
                  .when(first, hamper_pen.apply(x.remove()))
                  .otherwise(hamper_pen.apply(x.set(f.n, @m.lit(4L))))
                _ =>
                  @m.when(first, hamper_pen.apply(x.remove()))
                  .when(
                    x[f.k].less(@m.lit(3L)),
                    @m.skip(why="it is the second"),
                  )
                  .otherwise(hamper_pen.apply(x.set(f.n, @m.lit(4L))))
              }
            },
          ),
        ]
      })
    }
  })
  // All are removed; no docket is made for the third, which was in the first; of the first two that are left to
  // be taken the second was in the first, so the other is the third.
  let wanted = ["|  | 0 0 0 0", "2 4 |  | 1 1 4 4", "3 4 |  | 1 1 4 4"]
  on_both(
    "one that has gone along",
    cases.map(c => "\{@debug.to_string(c.1)}: \{wanted[c.0]}").join("\n"),
    async fn(store) {
      let t = @trial.Trial::open([mod], store~, starts_at=start) catch {
        @app.Rejected(found) =>
          return "not opened: \{found.map(f => "\{f}").join("; ")}"
      }
      let out = []
      for n, case in cases {
        let (what, how, ask) = case
        let k = n.to_int64()
        let (here, ids) = lofts_of(t, k, [
          (0L, None, None),
          (0L, if what == 2 { Some(0) } else { None }, None),
          (0L, if what == 2 { None } else { Some(0) }, None),
        ])
        let got = outcome(
          t,
          () => {
            ignore(
              t
              .app()
              .dispatch(ask, by=t.door().system("c"), [
                ask.f.loft.to(here),
                ask.f.named.to(ids[1]),
              ]),
            )
          },
          () => of_loft(t, k),
        )
        out.push("\{@debug.to_string(how)}: \{got.trim()}")
      }
      t.close()
      out.join("\n")
    },
  )
}

///|
/// A total that asks whether the row itself still counts takes each of those that go along away once, by however
/// many ways it is come to, and one that did not count not at all.
async test "what goes along is taken out of a total once, however that is said" {
  let f = hamper.f
  let one = in_loft("RemoveOne")
  let all = in_loft("RemoveAll")
  let mod = @m.module_(
    "lofts",
    [loft.part(), hamper.part(), docket.part(), one.part(), all.part()],
    wires=w => {
      totals(w)
      w.when_asked(one, (i, _) => {
        [
          @m.at(hamper, e => @m.by_id(e[i.named]), (x, _) => {
            @m.always(hamper_pen.apply(x.remove()))
          }),
        ]
      })
      w.when_asked(all, (i, _) => {
        [
          @m.each(
            hamper,
            within=f.loft,
            of=e => e[i.loft],
            where_=(x, _) => hampers(true).is_live(x.id()),
            through=hamper_pen.rows_in_turn(by=[f.k.rising()]),
            (x, _) => @m.always(hamper_pen.apply(x.remove())),
          ),
        ]
      })
    },
  )
  // What each is in, and what it is tied to.
  let shapes : Array[(String, Array[(Int64, Int32?, Int32?)], String, String)] = [
    (
      "in it and tied to it",
      [(1L, None, None), (2L, Some(0), Some(0)), (3L, None, None)],
      "3 3 |  | 1 1 3 3",
      "|  | 0 0 0 0",
    ),
    (
      "in it, and tied to one that is in it",
      [
        (1L, None, None),
        (2L, Some(0), None),
        (3L, Some(0), Some(1)),
        (4L, None, None),
      ],
      "4 4 |  | 1 1 4 4",
      "|  | 0 0 0 0",
    ),
    (
      "one of them did not count, and what is in that one did",
      [
        (1L, None, None),
        (9L, Some(0), None),
        (3L, Some(1), None),
        (4L, None, None),
      ],
      "4 4 |  | 1 1 4 4",
      "|  | 0 0 0 0",
    ),
    (
      "one that does not count stays",
      [(1L, None, None), (2L, Some(0), None), (9L, None, None)],
      "3 9 |  | 0 0 0 0",
      "3 9 |  | 0 0 0 0",
    ),
  ]
  on_both(
    "what goes along",
    shapes.map(s => "\{s.0}: \{s.2}; \{s.3}").join("\n"),
    async fn(store) {
      let t = @trial.Trial::open([mod], store~, starts_at=start) catch {
        @app.Rejected(found) =>
          return "not opened: \{found.map(f => "\{f}").join("; ")}"
      }
      let out = []
      for n, shape in shapes {
        let got = []
        for m, ask in [one, all] {
          let k = (n * 2 + m).to_int64()
          let (here, ids) = lofts_of(t, k, shape.1)
          got.push(
            outcome(
              t,
              () => {
                ignore(
                  t
                  .app()
                  .dispatch(ask, by=t.door().system("c"), [
                    ask.f.loft.to(here),
                    ask.f.named.to(ids[0]),
                  ]),
                )
              },
              () => of_loft(t, k),
            )
            .trim()
            .to_owned(),
          )
        }
        out.push("\{shape.0}: \{got.join("; ")}")
      }
      t.close()
      out.join("\n")
    },
  )
}

///|
/// The hamper whose state has changed is removed by the first rule, and the second asks this of it.
async fn of_a_cause_that_is_gone(
  hows : Array[AskedHow],
  expect : String,
) -> Unit {
  let f = hamper.f
  let ask = in_loft("Drop")
  let mod = @m.module_(
    "lofts",
    [loft.part(), hamper.part(), docket.part(), ask.part()],
    wires=w => {
      totals(w)
      w.when_asked(ask, (i, _) => {
        [
          @m.at(hamper, e => @m.by_id(e[i.named]), (x, _) => {
            @m.always(
              hamper_pen.apply(x.moves(f.st, from=[P], to=D, or_refuse=no)),
            )
          }),
        ]
      })
      w.on(f.st.enters(D), [
        @m.at(hamper, _ => @m.own_row(), (x, _ : @m.Event[Hamper, Hamper]) => {
          hamper_pen.in_turn(place=0, @m.always(hamper_pen.apply(x.remove())))
        }),
      ])
      for n, how in hows {
        w.on(f.st.enters(D), [
          @m.at(loft, e => @m.by_id(e[f.loft]), (x, e : @m.Event[Loft, Hamper]) => {
            hamper_pen.in_turn(
              place=n + 1,
              @m.when(
                how.of(() => e[f.n], e.id()),
                docket_pen.births(_ => {
                  [
                    docket.f.loft.from(x.id()),
                    docket.f.says.from(@m.lit(n.to_int64())),
                  ]
                }),
              ).otherwise(@m.skip(why="it does not hold")),
            )
          }),
        ])
      }
    },
  )
  on_both("a cause that is gone", expect, async fn(store) {
    let t = @trial.Trial::open([mod], store~, starts_at=start) catch {
      @app.Rejected(found) =>
        return "not opened: \{found.map(f => "\{f}").join("; ")}"
    }
    let (here, ids) = lofts_of(t, 1L, [(0L, None, None), (3L, None, None)])
    let got = outcome(
      t,
      () => {
        ignore(
          t
          .app()
          .dispatch(ask, by=t.door().system("c"), [
            ask.f.loft.to(here),
            ask.f.named.to(ids[0]),
          ]),
        )
      },
      () => of_loft(t, 1L),
    )
    t.close()
    got
  })
}

///|
/// Here the two ways differ, and are meant to. What has caused something has been, whether or not the row is
/// still there. Who is no longer there no longer counts, so that can be told, and the no of it holds: only the
/// second of these makes a docket.
async test "whether the cause still counts is no once it is gone" {
  of_a_cause_that_is_gone([Counts, CountsNo], "2 3 | 1 | 1 1 3 3")
}

///|
/// What a column of it holds now cannot be read once it is gone, neither for a yes nor for a no.
async test "a column of the cause cannot be read once it is gone" {
  of_a_cause_that_is_gone([Written], "read of a row that is gone")
  of_a_cause_that_is_gone([WrittenNo], "read of a row that is gone")
}
