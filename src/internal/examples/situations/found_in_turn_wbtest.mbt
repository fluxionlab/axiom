// Who finds what another of the same layer has done, where it is said which of them is first: one rule done twice about
// one row, two that make sure of one row, and two that do one and the same to one row. It has to be said of each, also
// where it comes to the same either way. The later one finds what the earlier one has left.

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
/// then, where each has its turn as they are listed. And for which orders the start asks where nothing is said.
async fn towed(
  name : String,
  expect : String,
  rules : Array[(Int32?) -> @m.Step[Tow]],
  one : Int32,
  other : Int32,
  asks~ : String,
) -> Unit {
  let said = rules.mapi((i, rule) => rule(Some(i)))
  tow_once(name, expect, said, one, other, "")
  let unsaid = rules.map(rule => rule(None))
  tow_once("\{name}, nothing said", "needs an order", unsaid, one, other, asks)
}

///|
async fn tow_once(
  name : String,
  expect : String,
  rules : Array[@m.Step[Tow]],
  one : Int32,
  other : Int32,
  asks : String,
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
      asks~,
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
    let late = held_late(t)
    t.close()
    "\{got}\{late}"
  })
}

///|
type OnTow = @m.Cases[Barge, Tow]

///|
/// The barge that is towed.
fn towed_one(
  cases : (@m.Host[Barge, Tow]) -> OnTow,
) -> (Int32?) -> @m.Step[Tow] {
  place => {
    @m.at(
      barge,
      e => @m.by_id(e[tow.f.barge], missing=@m.skip(why="it is gone")),
      (x, _) => in_its_turn(barge_pen, place, cases(x)),
    )
  }
}

///|
/// Barge 7, which is made where there is none.
fn barge_seven(
  cases : (@m.Host[Barge, Tow]) -> OnTow,
) -> (Int32?) -> @m.Step[Tow] {
  place => {
    @m.at(
      barge,
      _ => {
        barge_pen.or_born([barge.f.k.matches(@m.lit(7L))], [
          barge.f.kind.from(@m.lit(1L)),
          barge.f.n.from(@m.lit(5L)),
          barge.f.st.born(P),
        ])
      },
      (x, _) => in_its_turn(barge_pen, place, cases(x)),
    )
  }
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
async test "the same rule twice, two that make sure of one row, and one arm of two rules" {
  let doubled = towed_one(x => @m.always(doubles(x)))
  towed(
    "a rule in which nothing goes by the tow, twice about one barge",
    "1 20 p, 2 5 p",
    [doubled],
    1,
    1,
    asks="barges: Tow born#1 ; itself, for two causes: Barge.n",
  )
  towed(
    "about two barges",
    "1 10 p, 2 10 p",
    [doubled],
    1,
    2,
    asks="barges: Tow born#1 ; itself, for two causes: Barge.n",
  )
  let adds = (n : Int64) => {
    barge_seven(x => {
      @m.always(barge_pen.apply(x.set(barge.f.n, x[barge.f.n] + @m.lit(n))))
    })
  }
  towed(
    "two that make sure of barge 7 and add to it",
    "1 5 p, 2 5 p, 7 27 p",
    [adds(1L), adds(10L)],
    1,
    2,
    asks="barges: Tow born#1 ; itself, for two causes: which Barge there are, Barge.n | barges: Tow born#1 ; barges: Tow born#2: which Barge there are, Barge.n | barges: Tow born#2 ; itself, for two causes: which Barge there are, Barge.n",
  )
  towed(
    "two that let the barge go",
    "1 5 d, 2 5 d",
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
    asks="barges: Tow born#1 ; itself, for two causes: Barge.st | barges: Tow born#1 ; barges: Tow born#2: Barge.st | barges: Tow born#2 ; itself, for two causes: Barge.st",
  )
}

///|
async test "a rule that makes sure of a row twice, and lets it go once" {
  let seven_goes = barge_seven(x => {
    @m.when(x[barge.f.st].among([P]), lets_go(x)).otherwise(
      @m.skip(why="it has left"),
    )
  })
  towed(
    "it makes sure of barge 7 and lets it go",
    "1 5 p, 2 5 p, 7 5 d",
    [seven_goes],
    1,
    2,
    asks="barges: Tow born#1 ; itself, for two causes: which Barge there are, Barge.st",
  )
}

///|
/// The first rule lets go what is of kind 1 and holds what is of kind 2. The second only does the one, and the third the
/// other. So the first comes to one barge with the second and to the other with the third, and these two never do anything
/// to the same. All write the state, so that it has to be said of all three.
async test "a rule whose arms are of two kinds, and one rule for each of these" {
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
    "1 5 d, 2 5 h",
    [first, second, third],
    1,
    2,
    asks="barges: Tow born#1 ; itself, for two causes: Barge.st | barges: Tow born#1 ; barges: Tow born#2: Barge.st | barges: Tow born#1 ; barges: Tow born#3: Barge.st | barges: Tow born#2 ; itself, for two causes: Barge.st | barges: Tow born#2 ; barges: Tow born#3: Barge.st | barges: Tow born#3 ; itself, for two causes: Barge.st",
  )
  towed(
    "barge 1 alone: the third is done twice about it, and has nothing to do with the others",
    "1 5 d, 2 5 p",
    [first, second, third],
    1,
    1,
    asks="barges: Tow born#1 ; itself, for two causes: Barge.st | barges: Tow born#1 ; barges: Tow born#2: Barge.st | barges: Tow born#1 ; barges: Tow born#3: Barge.st | barges: Tow born#2 ; itself, for two causes: Barge.st | barges: Tow born#2 ; barges: Tow born#3: Barge.st | barges: Tow born#3 ; itself, for two causes: Barge.st",
  )
}
