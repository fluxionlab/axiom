// Who finds what another of the same layer has done, though nothing says which of the two is first. There are three
// reasons for it, each a kind that a rule is of by the way it is written, and a dispatch has them from the check at the
// start: one rule done twice about one row, two that make sure of one row, and two that may do one and the same arm to
// one row. What each of them stands on is told in `internal/order/table.mbt`. Here are the rules that are of more
// than one kind, and the one whose arms are of two.

///|
priv struct Barge {
  k : @m.Field[Barge, Int64, @m.Fixed]
  kind : @m.Field[Barge, Int64, @m.Fixed]
  n : @m.Field[Barge, Int64, @m.Mutable]
  st : @m.Field[Barge, St, @m.Staged]
}

///|
let barge_pen : @m.Pen[Barge] = @m.pen(
  @m.name("Barge"),
  c => {
    k: c.col("k", @m.int),
    kind: c.col("kind", @m.int),
    n: c.mutable("n", @m.int),
    st: c.state("st", all=all_st, born=[P]),
  },
  keys=c => [@m.key([c.k.col()], or_refuse=no)],
)

///|
let barge : @m.Entity[Barge] = barge_pen.entity()

///|
priv struct Tow {
  barge : @m.Field[Tow, @m.Id[Barge], @m.Link]
}

///|
let tow_pen : @m.Pen[Tow] = @m.pen(@m.name("Tow"), c => {
  barge: c.refers("barge_id", barge.name, on_remove=RemoveToo),
})

///|
let tow : @m.Entity[Tow] = tow_pen.entity()

///|
priv struct Towing {
  one : @m.Field[Towing, @m.Id[Barge], @m.Told]
  other : @m.Field[Towing, @m.Id[Barge], @m.Told]
  tows : @m.Appends[Towing, Tow]
}

///|
/// Two tows at once, at one barge or at two.
let towing : @m.Interaction[Towing, Unit, @m.System] = @m.interaction(
  "Towing",
  who=@m.system,
  outcome=@m.done(),
  i => {
    one: i.arg_id("one_id", barge.name, @m.anyones()),
    other: i.arg_id(
      "other_id",
      barge.name,
      @m.anyones().on_its_own(why="for this example"),
    ),
    tows: i.appends(tow),
  },
  decide=(_, args, i) => {
    [
      tow_pen.row(i.tows, [tow.f.barge.to(args[i.one])]),
      tow_pen.row(i.tows, [tow.f.barge.to(args[i.other])]),
    ]
  },
)

///|
/// There are a barge 1 of kind 1 and a barge 2 of kind 2, both waiting and with 5, and these are towed. What there is
/// then, and which rule has found that others had been there before it.
async fn towed(
  name : String,
  expect : String,
  rules : Array[@m.Step[Tow]],
  one : Int32,
  other : Int32,
) -> Unit {
  let m = @m.module_("barges", [barge.part(), tow.part(), towing.part()], wires=w => {
    w.on(tow.born(), rules)
  })
  on_both(name, expect, async fn(store) {
    let t = opened_unsaid([m], store)
    let ids = []
    for k in [1L, 2L] {
      ids.push(
        t.seed(barge, [
          @trial.holds(barge.f.k, k),
          @trial.holds(barge.f.kind, k),
          @trial.holds(barge.f.n, 5L),
          @trial.holds(barge.f.st, P),
        ]),
      )
    }
    let got = outcome(
      t,
      () => {
        ignore(
          t
          .app()
          .dispatch(towing, by=t.door().system("c"), [
            towing.f.one.to(ids[one - 1]),
            towing.f.other.to(ids[other - 1]),
          ]),
        )
      },
      () => {
        found(
          t,
          "SELECT \"k\", \"n\", \"st\" FROM \{@names.table("Barge")} ORDER BY 1",
        )
      },
    )
    // Each layer is done once more the other way round, and tells the same again.
    let after : Map[String, Unit] = Map([])
    for note in t.layer_notes() {
      if note.has_prefix("after ") {
        after[note] = ()
      }
    }
    let after = after.keys().collect()
    after.sort()
    let late = held_late(t)
    t.close()
    "\{got}\{late}; \{after.join(", ")}"
  })
}

///|
type OnTow = @m.Cases[Barge, Tow]

///|
/// The barge that is towed.
fn towed_one(cases : (@m.Host[Barge, Tow]) -> OnTow) -> @m.Step[Tow] {
  @m.at(
    barge,
    e => @m.by_id(e[tow.f.barge], missing=@m.skip(why="it is gone")),
    (x, _) => cases(x),
  )
}

///|
/// Barge 7, which is made where there is none.
fn barge_seven(cases : (@m.Host[Barge, Tow]) -> OnTow) -> @m.Step[Tow] {
  @m.at(
    barge,
    _ => {
      barge_pen.or_born([barge.f.k.matches(@m.lit(7L))], [
        barge.f.kind.from(@m.lit(1L)),
        barge.f.n.from(@m.lit(5L)),
        barge.f.st.born(P),
      ])
    },
    (x, _) => cases(x),
  )
}

///|
fn lets_go(x : @m.Host[Barge, Tow]) -> @m.Then[Barge, Tow] {
  barge_pen.apply(x.moves(barge.f.st, from=[P], to=D, or_refuse=no))
}

///|
fn doubles(x : @m.Host[Barge, Tow]) -> @m.Then[Barge, Tow] {
  barge_pen.apply(x.set(barge.f.n, x[barge.f.n] + x[barge.f.n]))
}

///|
async test "one kind each: the same rule twice, two that make sure of one row, and one arm of two rules" {
  let doubled = towed_one(x => @m.always(doubles(x)))
  towed(
    "a rule in which nothing goes by the tow, twice about one barge",
    "1 20 p, 2 5 p; after 1 others: barges: Tow born#1",
    [doubled],
    1,
    1,
  )
  towed("about two barges", "1 10 p, 2 10 p; ", [doubled], 1, 2)
  let adds = (n : Int64) => {
    barge_seven(x => {
      @m.always(barge_pen.apply(x.set(barge.f.n, x[barge.f.n] + @m.lit(n))))
    })
  }
  towed(
    "two that make sure of barge 7 and add to it",
    "1 5 p, 2 5 p, 7 27 p; after 1 others: barges: Tow born#1, after 1 others: barges: Tow born#2, after 2 others: barges: Tow born#1, after 2 others: barges: Tow born#2, after 3 others: barges: Tow born#1, after 3 others: barges: Tow born#2",
    [adds(1L), adds(10L)],
    1,
    2,
  )
  towed(
    "two that let the barge go",
    "1 5 d, 2 5 d; after 1 others: barges: Tow born#1, after 1 others: barges: Tow born#2",
    [
      towed_one(x => @m.always(lets_go(x))),
      towed_one(x => {
        @m.when(x[barge.f.n].at_least(@m.lit(1L)), lets_go(x)).otherwise(
          @m.skip(why="nothing on it"),
        )
      }),
    ],
    1,
    2,
  )
}

///|
/// The later one finds the earlier one, and no more than that: it is no more often done for there being three reasons.
async test "a rule that is of all three kinds is done as if it were of one" {
  let seven_goes = barge_seven(x => {
    @m.when(x[barge.f.st].among([P]), lets_go(x)).otherwise(
      @m.skip(why="it has left"),
    )
  })
  towed(
    "it makes sure of barge 7 and lets it go",
    "1 5 p, 2 5 p, 7 5 d; after 1 others: barges: Tow born#1",
    [seven_goes],
    1,
    2,
  )
}

///|
/// The first rule lets go what is of kind 1 and holds what is of kind 2. The second only does the one, and the third the
/// other. So the first belongs together with the second at barge 1 and with the third at barge 2, and these two never:
/// they are about no barge of one kind.
async test "a rule whose arms are of two kinds belongs together with another by each of them" {
  let of_kind = (x : @m.Host[Barge, Tow], kind : Int64) => {
    x[barge.f.kind].equals(@m.lit(kind))
  }
  let holds = (x : @m.Host[Barge, Tow]) => {
    barge_pen.apply(x.moves(barge.f.st, from=[P], to=H, or_refuse=no))
  }
  let not_it = @m.skip(why="of another kind")
  let first = towed_one(x => {
    @m.when(of_kind(x, 1L), lets_go(x))
    .when(of_kind(x, 2L), holds(x))
    .otherwise(not_it)
  })
  let second = towed_one(x => {
    @m.when(of_kind(x, 1L), lets_go(x)).otherwise(not_it)
  })
  let third = towed_one(x => @m.when(of_kind(x, 2L), holds(x)).otherwise(not_it))
  towed(
    "barge 1 and barge 2",
    "1 5 d, 2 5 h; after 1 others: barges: Tow born#1, after 1 others: barges: Tow born#2, after 1 others: barges: Tow born#3",
    [first, second, third],
    1,
    2,
  )
  towed(
    "barge 1 alone: the third is done twice about it, and has nothing to do with the others",
    "1 5 d, 2 5 p; after 1 others: barges: Tow born#1, after 1 others: barges: Tow born#2, after 1 others: barges: Tow born#3, after 2 others: barges: Tow born#1, after 2 others: barges: Tow born#2, after 3 others: barges: Tow born#1, after 3 others: barges: Tow born#2",
    [first, second, third],
    1,
    1,
  )
}
