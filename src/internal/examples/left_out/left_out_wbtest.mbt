// What the check at the start is told of a rule is held against what the rule really does, in every dispatch. Here each
// thing that is told is left out once, or told of the wrong rows, one at a time and for every way in which a rule can go by
// something or change something. A dispatch that comes to it has to end there, and nothing of it is stored. Where it goes
// through all the same, the rows have to tell that it has not come to it: nothing there is changed, or nothing hangs on
// what stands there.

///|
let start : @m.Time = @m.at_ms(1_750_000_000_000L)

///|
let no : @m.Refusal = @m.refusal("no")

///|
enum St {
  P
  H
  D
}

///|
impl @m.Choice for St with fn text(self) {
  match self {
    P => "p"
    H => "h"
    D => "d"
  }
}

///|
impl @m.State for St with fn next(self) {
  match self {
    P => [H, D]
    H => [D]
    D => []
  }
}

///|
/// Somebody who may count, and what he acts through.
struct Hand {
  on : @m.Field[Hand, Bool, @m.Mutable]
}

///|
let hand_pen : @m.Pen[Hand] = @m.pen(@m.name("Hand"), c => {
  on: c.mutable("on", @m.bool),
})

///|
let hand : @m.Entity[Hand] = hand_pen.entity()

///|
struct Badge {
  hand : @m.Field[Badge, @m.Id[Hand], @m.Link]
  good : @m.Field[Badge, Bool, @m.Mutable]
}

///|
let badge_pen : @m.Pen[Badge] = @m.pen(@m.name("Badge"), c => {
  hand: c.refers("hand_id", hand.name),
  good: c.mutable("good", @m.bool),
})

///|
let badge : @m.Entity[Badge] = badge_pen.entity()

///|
let a_hand : @m.Who[Hand] = @m.callers("hand", of=hand, live=me => {
  [(me[hand.f.on], no)]
})

///|
let with_a_badge : @m.Who[Badge] = @m.acting(
  "badge",
  of=badge,
  through=badge.f.hand,
  as_=a_hand,
  live=me => [(me[badge.f.good], no)],
)

///|
struct Barn {
  no : @m.Field[Barn, Int64, @m.Fixed]
  cap : @m.Field[Barn, Int64, @m.Mutable]
  best : @m.Field[Barn, @m.Points[Bale]?, @m.Mutable]
  load : @m.Field[Barn, Int64, @m.Derived]
  many : @m.Field[Barn, Int64, @m.Derived]
  newest : @m.Field[Barn, Int64?, @m.Derived]
  oldest : @m.Field[Barn, Int64?, @m.Derived]
}

///|
let bale_name : @m.Name[Bale] = @m.name("Bale")

///|
let barn_pen : @m.Pen[Barn] = @m.pen(
  @m.name("Barn"),
  c => {
    no: c.col("no", @m.int),
    cap: c.mutable("cap", @m.int),
    best: c.mutable("best", @m.opt(@m.points_to(bale_name, why="a try"))),
    load: c.derived("load", @m.int),
    many: c.derived("many", @m.int),
    newest: c.derived("newest", @m.opt(@m.int)),
    oldest: c.derived("oldest", @m.opt(@m.int)),
  },
  keys=b => [@m.key([b.no.col()], or_refuse=no)],
)

///|
let barn : @m.Entity[Barn] = barn_pen.entity()

///|
struct Bale {
  barn : @m.Field[Bale, @m.Id[Barn], @m.Link]
  no : @m.Field[Bale, Int64, @m.Fixed]
  nr : @m.Field[Bale, Int64, @m.Stamped]
  w : @m.Field[Bale, Int64, @m.Mutable]
  at : @m.Field[Bale, Int64, @m.Mutable]
  st : @m.Field[Bale, St, @m.Staged]
  room : @m.Field[Bale, Int64, @m.Derived]
}

///|
let bale_pen : @m.Pen[Bale] = @m.pen(
  bale_name,
  c => {
    let barn_ = c.refers("barn_id", barn.name, on_remove=RemoveToo)
    {
      barn: barn_,
      no: c.col("no", @m.int),
      nr: c.sequence("nr", within=[barn_.col()]),
      w: c.mutable("w", @m.int),
      at: c.mutable("at", @m.int),
      st: c.state("st", all=[P, H, D], born=[P]),
      room: c.derived("room", @m.int),
    }
  },
  keys=b => {
    [
      @m.key([b.barn.col(), b.no.col()], or_refuse=no),
      @m.key([b.barn.col(), b.at.col()], while_=b.st.in_([P, H]), or_refuse=no),
    ]
  },
)

///|
let bale : @m.Entity[Bale] = bale_pen.entity()

///|
/// There is one for all bales of a barn that have the same weight.
struct Size {
  barn : @m.Field[Size, @m.Id[Barn], @m.Link]
  w : @m.Field[Size, Int64, @m.Fixed]
  bales : @m.Field[Size, Int64, @m.Derived]
}

///|
let size : @m.Entity[Size] = @m.projection(
  @m.name("Size"),
  of=bale,
  many="bales",
  (g, bales) => {
    barn: g.by_ref("barn_id", bale.f.barn),
    w: g.by("w", bale.f.w),
    bales,
  },
)

///|
/// It is there once however often it is told.
struct Label {
  bale : @m.Field[Label, @m.Id[Bale], @m.Link]
  no : @m.Field[Label, Int64, @m.Fixed]
}

///|
let label_pen : @m.Pen[Label] = @m.pen(
  @m.name("Label"),
  c => {
    bale: c.refers("bale_id", bale.name, on_remove=RemoveToo),
    no: c.col("no", @m.int),
  },
  keys=t => [@m.key([t.bale.col(), t.no.col()], replays=true, or_refuse=no)],
)

///|
let label : @m.Entity[Label] = label_pen.entity()

///|
/// What causes the rules.
struct Call {
  barn : @m.Field[Call, @m.Id[Barn], @m.Link]
  bale : @m.Field[Call, @m.Id[Bale], @m.Link]
  maybe : @m.Field[Call, @m.Id[Bale]?, @m.Link]
  hand : @m.Field[Call, @m.Id[Hand], @m.Link]
  badge : @m.Field[Call, @m.Id[Badge], @m.Link]
  n : @m.Field[Call, Int64, @m.Mutable]
}

///|
let call_pen : @m.Pen[Call] = @m.pen(@m.name("Call"), c => {
  barn: c.refers("barn_id", barn.name, on_remove=RemoveToo),
  bale: c.refers("bale_id", bale.name, on_remove=RemoveToo),
  maybe: c.refers_opt("maybe_id", bale.name, on_remove=RemoveToo),
  hand: c.refers("hand_id", hand.name),
  badge: c.refers("badge_id", badge.name),
  n: c.mutable("n", @m.int),
})

///|
let call : @m.Entity[Call] = call_pen.entity()

///|
struct CallIt {
  barn : @m.Field[CallIt, @m.Id[Barn], @m.Told]
  bale : @m.Field[CallIt, @m.Id[Bale], @m.Told]
  maybe : @m.Field[CallIt, @m.Id[Bale]?, @m.Told]
  hand : @m.Field[CallIt, @m.Id[Hand], @m.Told]
  badge : @m.Field[CallIt, @m.Id[Badge], @m.Told]
  calls : @m.Appends[CallIt, Call]
}

///|
let call_it : @m.Interaction[CallIt, Unit, @m.System] = @m.interaction(
  "CallIt",
  who=@m.system,
  outcome=@m.done(),
  i => {
    barn: i.arg_id("barn_id", barn.name, @m.anyones().on_its_own(why="a try")),
    bale: i.arg_id("bale_id", bale.name, @m.anyones().on_its_own(why="a try")),
    maybe: i.arg_id_opt(
      "maybe_id",
      bale.name,
      @m.anyones().on_its_own(why="a try"),
    ),
    hand: i.arg_id("hand_id", hand.name, @m.anyones().on_its_own(why="a try")),
    badge: i.arg_id(
      "badge_id",
      badge.name,
      @m.anyones().on_its_own(why="a try"),
    ),
    calls: i.appends_one(call),
  },
  decide=(_, args, i) => {
    let f = call.f
    [
      call_pen.row(i.calls, [
        f.barn.to(args[i.barn]),
        f.bale.to(args[i.bale]),
        f.maybe.to(args[i.maybe]),
        f.hand.to(args[i.hand]),
        f.badge.to(args[i.badge]),
        f.n.to(2L),
      ]),
    ]
  },
)

///|
let full : @m.Condition[Barn] = @m.condition("full", of=barn, x => {
  x[barn.f.cap].less(x[barn.f.load])
})

///|
type Barns = @m.Host[Barn, Call]

///|
type Bales = @m.Host[Bale, Call]

///|
/// The cap of the barn becomes this.
fn capped_by(
  by : (Barns, @m.Event[Barn, Call]) -> @m.Expr[Barn, Call, Int64],
) -> @m.Step[Call] {
  @m.at(barn, e => @m.by_id(e[call.f.barn]), (x, e) => {
    @m.always(barn_pen.apply(x.set(barn.f.cap, by(x, e))))
  })
}

///|
/// The bale that is found in this way gets one heavier.
fn found_by(
  by : (@m.Event[Bale, Call]) -> @m.Target[Bale, Call],
) -> @m.Step[Call] {
  @m.at(bale, by, (x, _) => @m.always(bale_pen.apply(heavier(x))))
}

///|
async fn found(t : @trial.Trial, sql : String) -> String {
  @debug.to_string(t.under().env.driver.query(sql, []).map(r => r.values))
}

///|
fn heavier(x : Bales) -> @m.Effect[Bale, Call] {
  x.set(bale.f.w, x[bale.f.w] + @m.lit(1L))
}

///|
/// The heavy bales of the barn are done.
fn of_the_barn(through : @m.Through[Bale], rows? : @m.Rows) -> @m.Step[Call] {
  @m.each(
    bale,
    within=bale.f.barn,
    of=e => e[call.f.barn],
    if_none=None,
    where_=(x, e) => x[bale.f.w].more(e[call.f.n]),
    through~,
    rows?,
    (x, _) => {
      @m.always(
        bale_pen.apply(x.moves(bale.f.st, from=[P], to=D, or_refuse=no)),
      )
    },
  )
}

///|
fn yes_or_no(
  holds : (Barns, @m.Event[Barn, Call]) -> @m.Expr[Barn, Call, Bool],
) -> @m.Step[Call] {
  capped_by((x, e) => @m.choose(holds(x, e), @m.lit(1L), @m.lit(2L)))
}

///|
/// Each way by itself.
fn every_way() -> Array[(String, @m.Step[Call])] {
  let f = call.f
  let skip = () => @m.skip(why="none")
  [
    ("what has caused it", capped_by((_, e) => e[f.n])),
    ("its own row", capped_by((x, _) => x[barn.f.cap] + @m.lit(1L))),
    (
      "a row that what has caused it points at",
      capped_by((_, e) => e[f.bale.then(bale.f.w)]),
    ),
    (
      "along two references",
      of_the_label((x, _) => {
        @m.when(
          x[label.f.bale.then(bale.f.barn.then(barn.f.cap))].less(@m.lit(3L)),
          label_pen.apply(x.remove()),
        ).otherwise(@m.skip(why="none"))
      }),
    ),
    (
      "by an id that is chosen",
      found_by(e => {
        @m.by_id(
          @m.choose(
            e[f.barn.then(barn.f.cap)].less(@m.lit(2L)),
            e[f.bale],
            e[f.maybe].or(e[f.bale]),
          ),
          missing=skip(),
        )
      }),
    ),
    ("by an id", found_by(e => @m.by_id(e[f.bale]))),
    (
      "by an id that may be none",
      found_by(e => @m.by_maybe(e[f.maybe], none=skip(), missing=skip())),
    ),
    (
      "by a key",
      found_by(e => {
        @m.by_key(
          [bale.f.barn.matches(e[f.barn]), bale.f.no.matches(@m.lit(1L))],
          missing=skip(),
        )
      }),
    ),
    (
      "by a key that nobody has",
      found_by(e => {
        @m.by_key(
          [bale.f.barn.matches(e[f.barn]), bale.f.no.matches(@m.lit(77L))],
          missing=skip(),
        )
      }),
    ),
    (
      "by a key that holds in some states",
      found_by(e => {
        @m.by_key_while(
          [bale.f.barn.matches(e[f.barn]), bale.f.at.matches(@m.lit(10L))],
          bale.f.st.in_([P, H]),
          missing=skip(),
        )
      }),
    ),
    ("makes sure of a row that is there", found_by(e => sure_of(e, 1L))),
    ("makes sure of a row that is not", found_by(e => sure_of(e, 5L))),
    ("a set", of_the_barn(@m.any_order(why="each on its own"))),
    (
      "a set of those that were there",
      of_the_barn(@m.any_order(why="each on its own"), rows=OnlyOld),
    ),
    (
      "the first of a set",
      of_the_barn(@m.only_first(1, by=bale.f.at.falling())),
    ),
    (
      "a set of rows that stand for others",
      @m.each(
        size,
        within=size.f.barn,
        of=e => e[f.barn],
        if_none=None,
        where_=(x, _) => x[size.f.w].more(@m.lit(0L)),
        through=label_pen.rows_in_turn(),
        (x, e) => {
          @m.always(
            label_pen.births(_ => {
              [
                label.f.bale.from(e[f.bale]),
                label.f.no.from(x[size.f.w] + x[size.f.bales]),
              ]
            }),
          )
        },
      ),
    ),
    ("a sum", capped_by((x, _) => x[barn.f.load])),
    ("how many", capped_by((x, _) => x[barn.f.many])),
    ("the last", capped_by((x, _) => x[barn.f.newest].or(@m.lit(0L)))),
    ("the first", capped_by((x, _) => x[barn.f.oldest].or(@m.lit(0L)))),
    ("what stands in the row above", found_by_room()),
    ("a condition", yes_or_no((x, _) => x.holds(full))),
    (
      "a condition of the row above",
      @m.at(call, _ => @m.own_row(), (x, _) => {
        @m.when(
          x.holds_at(call.f.barn, full),
          call_pen.apply(x.set(call.f.n, @m.lit(7L))),
        ).otherwise(@m.skip(why="none"))
      }),
    ),
    ("whether somebody counts", yes_or_no((_, e) => a_hand.is_live(e[f.hand]))),
    (
      "whether somebody counts through another",
      yes_or_no((_, e) => with_a_badge.is_live(e[f.badge])),
    ),
    (
      "what is judged by the application",
      @m.at(barn, e => @m.by_id(e[f.barn]), (x, _) => {
        @m.when_judged(
          "alike",
          barn.f.cap,
          f.n,
          (a, b) => a == b,
          barn_pen.apply(x.set(barn.f.cap, @m.lit(1L))),
        ).otherwise(barn_pen.apply(x.set(barn.f.cap, @m.lit(2L))))
      }),
    ),
    (
      "a state",
      @m.at(bale, e => @m.by_id(e[f.bale]), (x, _) => {
        @m.always(
          bale_pen.apply(x.moves(bale.f.st, from=[P], to=D, or_refuse=no)),
        )
      }),
    ),
    (
      "a pointer",
      @m.at(barn, e => @m.by_id(e[f.barn]), (x, e) => {
        @m.always(
          barn_pen.apply(x.set(barn.f.best, @m.some(e[f.bale].pointer()))),
        )
      }),
    ),
    (
      "a new row with a number",
      @m.at(barn, e => @m.by_id(e[f.barn]), (x, _) => {
        @m.always(
          bale_pen.births(_ => {
            [
              bale.f.barn.from(x.id()),
              bale.f.no.from(@m.lit(9L)),
              bale.f.w.from(@m.lit(1L)),
              bale.f.at.from(@m.lit(90L)),
              bale.f.st.born(P),
            ]
          }),
        )
      }),
    ),
    ("a new row that is told again", labelled(1L)),
    ("a new row that is told for the first time", labelled(5L)),
    (
      "a new row by what its maker is afterwards",
      @m.at(bale, e => @m.by_id(e[f.bale]), (x, _) => {
        @m.always(
          bale_pen.apply(heavier(x), more=[
            label_pen.born(after => {
              [label.f.bale.from(x.id()), label.f.no.from(after[bale.f.w])]
            }),
          ]),
        )
      }),
    ),
    (
      "a row that is removed",
      of_the_label((x, _) => @m.always(label_pen.apply(x.remove()))),
    ),
    (
      "a row that is removed with one that hangs on it",
      @m.at(
        bale,
        e => {
          @m.by_key(
            [bale.f.barn.matches(e[f.barn]), bale.f.no.matches(@m.lit(2L))],
            missing=skip(),
          )
        },
        (x, _) => @m.always(bale_pen.apply(x.remove())),
      ),
    ),
    (
      "a row that is removed with all that hang on it",
      @m.at(
        barn,
        _ => {
          @m.by_key(
            [barn.f.no.matches(@m.lit(3L))],
            missing=@m.skip(why="none"),
          )
        },
        (x, _) => @m.always(barn_pen.apply(x.remove())),
      ),
    ),
    (
      "the row that has caused it",
      @m.at(call, _ => @m.own_row(), (x, _) => {
        @m.always(call_pen.apply(x.set(f.n, x[f.n] + @m.lit(1L))))
      }),
    ),
  ]
}

///|
fn sure_of(e : @m.Event[Bale, Call], no : Int64) -> @m.Target[Bale, Call] {
  bale_pen.or_born(
    [bale.f.barn.matches(e[call.f.barn]), bale.f.no.matches(@m.lit(no))],
    [bale.f.w.from(@m.lit(1L)), bale.f.at.from(@m.lit(90L)), bale.f.st.born(P)],
  )
}

///|
fn found_by_room() -> @m.Step[Call] {
  @m.at(bale, e => @m.by_id(e[call.f.bale]), (x, _) => {
    @m.always(bale_pen.apply(x.set(bale.f.w, x[bale.f.room])))
  })
}

///|
fn of_the_label(
  cases : (@m.Host[Label, Call], @m.Event[Label, Call]) -> @m.Cases[Label, Call],
) -> @m.Step[Call] {
  @m.at(
    label,
    e => {
      @m.by_key(
        [label.f.bale.matches(e[call.f.bale]), label.f.no.matches(@m.lit(1L))],
        missing=@m.skip(why="none"),
      )
    },
    cases,
  )
}

///|
fn labelled(no : Int64) -> @m.Step[Call] {
  @m.at(bale, e => @m.by_id(e[call.f.bale]), (x, _) => {
    @m.always(
      label_pen.births(_ => {
        [label.f.bale.from(x.id()), label.f.no.from(@m.lit(no))]
      }),
    )
  })
}

///|
fn barns(rule : @m.Step[Call]) -> @m.Module {
  @m.module_(
    "barns",
    [
      hand.part(),
      badge.part(),
      barn.part(),
      bale.part(),
      size.part(),
      label.part(),
      call.part(),
      call_it.part(),
    ],
    wires=w => {
      let b = barn.f
      let in_ = bale.f.barn
      let waits = (x : @m.Raw[Bale, @m.Plain]) => x[bale.f.st].among([P, H])
      w.compute(
        b.load,
        @m.sum(bale, by=in_, value=x => x[bale.f.w], where_=waits),
      )
      w.compute(b.many, @m.count(bale, by=in_))
      w.compute(
        b.newest,
        @m.latest(bale, by=in_, value=x => x[bale.f.w], order=x => x[bale.f.at]),
      )
      w.compute(
        b.oldest,
        @m.earliest(bale, by=in_, value=x => x[bale.f.w], order=x => {
          x[bale.f.at]
        }),
      )
      w.compute(bale.f.room, @m.lookup(in_.then(b.cap)))
      w.on(call.born(), [rule])
    },
  )
}

///|
/// Three barns: in the first two bales, of the weights 3 and 4, the first with a label; one in the second; and one with a
/// label in the third, for which it has been called before. Then it is called for the first bale.
///
/// `empty`: it is called for a fourth barn, in which there is nothing, and what may be none is none.
/// `otherwise`: in all rows there are, something else stands in this column: a hundred more, or another state. Or it is
/// called for the second bale. Gives what stood there before and what does afterwards.
async fn called(
  t : @trial.Trial,
  empty~ : Bool,
  otherwise? : (String, String),
) -> (Map[Where, @driver.SqlValue], Map[Where, @driver.SqlValue]) {
  let run = t.under().env.driver
  ignore(run.execute("UPDATE \{@names.table("Barn")} SET \"best\" = NULL", []))
  for one in ["Call", "Label", "Bale", "Size", "Barn", "Badge", "Hand"] {
    ignore(run.execute("DELETE FROM \{@names.table(one)}", []))
  }
  let somebody = t.seed(hand, [@trial.holds(hand.f.on, true)])
  let his = t.seed(badge, [
    @trial.holds(badge.f.hand, somebody),
    @trial.holds(badge.f.good, true),
  ])
  let barns = []
  for no in [1L, 2L, 3L, 4L] {
    barns.push(
      t.seed(barn, [
        @trial.holds(barn.f.no, no),
        @trial.holds(barn.f.cap, 2L),
        @trial.holds(barn.f.best, None),
      ]),
    )
  }
  let bales = []
  for i, one in [(0, 1L, 3L), (0, 2L, 4L), (1, 1L, 5L), (2, 1L, 6L)] {
    let (on, no, w) = one
    bales.push(
      t.seed(bale, [
        @trial.holds(bale.f.barn, barns[on]),
        @trial.holds(bale.f.no, no),
        @trial.holds(bale.f.nr, no),
        @trial.holds(bale.f.w, w),
        @trial.holds(bale.f.at, (i.to_int64() + 1L) * 10L),
        @trial.holds(bale.f.st, P),
      ]),
    )
  }
  for on in [bales[0], bales[1], bales[3]] {
    ignore(
      t.seed(label, [
        @trial.holds(label.f.bale, on),
        @trial.holds(label.f.no, 1L),
      ]),
    )
  }
  let f = call.f
  ignore(
    t.seed(call, [
      @trial.holds(f.barn, barns[2]),
      @trial.holds(f.bale, bales[3]),
      @trial.holds(f.maybe, None),
      @trial.holds(f.hand, somebody),
      @trial.holds(f.badge, his),
      @trial.holds(f.n, 1L),
    ]),
  )
  let of_another = otherwise is Some(("Call", "bale_id"))
  if otherwise is Some((entity, column)) && !of_another {
    let to = if column == "st" { "'h'" } else { "\"\{column}\" + 100" }
    ignore(
      run.execute("UPDATE \{@names.table(entity)} SET \"\{column}\" = \{to}", []),
    )
  }
  let before = stands(t)
  let f = call_it.f
  ignore(
    t
    .app()
    .dispatch(call_it, by=t.door().system("c"), [
      f.barn.to(barns[if empty { 3 } else { 0 }]),
      f.bale.to(bales[if of_another { 1 } else { 0 }]),
      f.maybe.to(if empty { None } else { Some(bales[2]) }),
      f.hand.to(somebody),
      f.badge.to(his),
    ]),
  )
  (before, stands(t))
}

///|
/// A cell: of which entity, which row by its numbers, and which column. The numbers of a row stand there by themselves too.
#derive(Eq, Hash)
priv struct Where {
  entity : String
  row : String
  column : String
}

///|
/// All that a rule may change here.
async fn stands(t : @trial.Trial) -> Map[Where, @driver.SqlValue] {
  let of = @names.table
  let out = Map([])
  for
    one in [
      (
        "Barn",
        ["cap", "load", "many", "newest", "oldest"],
        "SELECT CAST(x.\"no\" AS TEXT), x.\"cap\", x.\"load\", x.\"many\", x.\"newest\", x.\"oldest\" FROM \{of("Barn")} x",
      ),
      (
        "Bale",
        ["nr", "w", "at", "st"],
        "SELECT CAST(b.\"no\" AS TEXT) || ' ' || CAST(x.\"no\" AS TEXT), x.\"nr\", x.\"w\", x.\"at\", x.\"st\" FROM \{of("Bale")} x JOIN \{of("Barn")} b ON b.\"id\" = x.\"barn_id\"",
      ),
      // One that is a hundred heavier is the same one here.
      (
        "Size",
        ["w", "bales"],
        "SELECT CAST(b.\"no\" AS TEXT) || ' ' || CAST(x.\"w\" % 100 AS TEXT), x.\"w\", x.\"bales\" FROM \{of("Size")} x JOIN \{of("Barn")} b ON b.\"id\" = x.\"barn_id\"",
      ),
      (
        "Label",
        [],
        "SELECT CAST(b.\"no\" AS TEXT) || ' ' || CAST(y.\"no\" AS TEXT) || ' ' || CAST(x.\"no\" AS TEXT) FROM \{of("Label")} x JOIN \{of("Bale")} y ON y.\"id\" = x.\"bale_id\" JOIN \{of("Barn")} b ON b.\"id\" = y.\"barn_id\"",
      ),
      (
        "Call",
        ["n"],
        "SELECT CAST(b.\"no\" AS TEXT), x.\"n\" FROM \{of("Call")} x JOIN \{of("Barn")} b ON b.\"id\" = x.\"barn_id\"",
      ),
    ] {
    let (entity, columns, sql) = one
    for found in t.under().env.driver.query(sql, []) {
      guard found.values[0] is Text(row) else {
        fail("\{entity}: a row without its numbers")
      }
      out[{ entity, row, column: "", }] = found.values[0]
      for i, column in columns {
        out[{ entity, row, column, }] = found.values[i + 1]
      }
    }
  }
  out
}

///|
/// Whether a dispatch in which this was not told of has not come to it, by the rows alone.
async fn not_come_to(
  t : @trial.Trial,
  by_hand : @trial.Trial,
  empty~ : Bool,
  what : Told,
) -> Bool {
  let sent = t.under().sent().length()
  let (before, after) = called(t, empty~)
  let same = (entity, column) => {
    before
    .iter()
    .all(one => {
      let (at, value) = one
      at.entity != entity ||
      at.column != column ||
      !after.contains({ ..at, column: "", }) ||
      after.get(at) == Some(value)
    })
  }
  let rows = (entity : String, among : Map[Where, @driver.SqlValue]) => {
    among.keys().filter(at => at.entity == entity && at.column == "").collect()
  }
  // No rule has sent for any of them.
  if what is GoesBy(kind) &&
    !t.under().sent()[sent:]
    .iter()
    .any(one => one.layer > 0 && one.sql.contains(@names.table(kind.entity()))) {
    return true
  }
  let computed = ["load", "many", "newest", "oldest", "bales"]
  match what {
    // A row that is there still has in it what it had. What is written into one that has come is nobody else's yet.
    Changes(Cell(entity, column), ..) | Moves(entity, column) =>
      same(entity, column)
    Changes(There(entity), comes~, goes~) =>
      (!comes || rows(entity, after).all(at => before.contains(at))) &&
      (!goes || rows(entity, before).all(at => after.contains(at)))
    Changes(Next(entity, _), ..) =>
      rows(entity, after).all(at => before.contains(at))
    // Whatever stood there, the rule writes the same. What is computed is not written by it.
    GoesBy(Cell(entity, column)) => {
      // Where any other reference leads somewhere else, more than this column is otherwise.
      guard (entity, column) == ("Call", "bale_id") ||
        before.keys().any(at => at.entity == entity && at.column == column) else {
        return false
      }
      let (_, otherwise) = called(by_hand, empty~, otherwise=(entity, column))
      after.length() == otherwise.length() &&
      after
      .iter()
      .all(one => {
        let (at, value) = one
        guard !computed.contains(at.column) else { return true }
        let value = if at.entity == entity &&
          at.column == column &&
          before.contains(at) {
          match value {
            Int(n) => @driver.SqlValue::Int(n + 100L)
            Text("p") => Text("h")
            _ => return false
          }
        } else {
          value
        }
        otherwise.get(at) == Some(value)
      })
    }
    // Here each dispatch comes to these.
    GoesBy(_) | TakesSome => false
  }
}

///|
/// What is told of a rule.
priv enum Told {
  GoesBy(@plan.Kind)
  /// Of which rows there are: whether one may come, or go.
  Changes(@plan.Kind, comes~ : Bool, goes~ : Bool)
  Moves(String, String)
  TakesSome
}

///|
/// One thing that is told otherwise than it is, and how it is told right again.
priv struct Wrong {
  name : String
  what : Told
  breaks : () -> Unit
  mends : () -> Unit
}

///|
/// All that is told of this rule, each left out by itself, or told of fewer rows than it is so of.
fn each_wrong(program : @plan.Program, told : @order.Told) -> Array[Wrong] {
  let out : Array[Wrong] = []
  let { touches, moves, own_row: _, } = told
  // `kept` is asked for only at the start, of a value that is written; no dispatch goes by it.
  let { asks, does, takes, as_read: _, kept: _, } = touches
  let without = (so : Bool, what : Told, name : String, set : (Bool) -> Unit) => {
    if so {
      out.push({ name, what, breaks: () => set(false), mends: () => set(true), })
    }
  }
  let looked_up = (entity, column) => {
    program.derived.any(d => {
      d.entity == entity && d.column == column && d.formula is Lookup(_)
    })
  }
  for kind, one in asks.copy() {
    // What only a computed column goes by. Whoever changes any of it moves that column, and is held against that.
    guard one.said else { continue }
    match kind {
      // The next number is only given, and nobody goes by it.
      Next(_, _) => continue
      // It is stored nowhere, so nobody writes it. What it is looked up by is told as well, and is left out below.
      Cell(entity, column) if looked_up(entity, column) => continue
      _ => ()
    }
    let name = "goes by \{kind.text()}"
    let what = GoesBy(kind)
    out.push({
      name,
      what,
      breaks: () => asks.remove(kind),
      mends: () => asks[kind] = one,
    })
    // What else is in it tells of whom an order is asked, and no dispatch goes by it.
    let {
      own,
      cause,
      other,
      which,
      makes_sure: _,
      points: _,
      said: _,
      through: _,
    } = one
    // Where it may be of any other row, nothing hangs on whether it may be of these.
    without(own && !other, what, "\{name}: of its own row", yes => one.own = yes)
    without(cause && !other, what, "\{name}: of the one that has caused it", yes => {
      one.cause = yes
    })
    without(other, what, "\{name}: of another", yes => one.other = yes)
    without(which, what, "\{name}: of those that are not known", yes => {
      one.which = yes
    })
  }
  for kind, one in does.copy() {
    let name = "changes \{kind.text()}"
    let { comes, goes, along, stands, } = one
    let what = Changes(
      kind,
      comes=comes || stands,
      goes=goes || along || stands,
    )
    out.push({
      name,
      what,
      breaks: () => does.remove(kind),
      mends: () => does[kind] = one,
    })
    without(comes, what, "\{name}: one comes", yes => one.comes = yes)
    without(goes, what, "\{name}: its own goes", yes => one.goes = yes)
    without(along, what, "\{name}: others go along", yes => one.along = yes)
    without(stands, what, "\{name}: as those do for which they stand", yes => {
      one.stands = yes
    })
  }
  without(takes, TakesSome, "takes some only", yes => touches.takes = yes)
  for column, _ in moves.copy() {
    out.push({
      name: "moves \{column.0}.\{column.1}",
      what: Moves(column.0, column.1),
      breaks: () => moves.remove(column),
      mends: () => moves[column] = (),
    })
  }
  out
}

///|
async fn goes_through(name : String, t : @trial.Trial, empty~ : Bool) -> Unit {
  ignore(called(t, empty~)) catch {
    @app.Broken(why) => fail("\{name}: \{why}")
    error => raise error
  }
}

///|
/// How many of all were seen, and where a dispatch has not come to what was left out.
async fn each_left_out(empty~ : Bool) -> (String, Array[String]) {
  let silent = []
  let mut in_all = 0
  let mut seen = 0
  let ways = every_way()
  if !empty {
    // Where nothing else can be chosen, what is asked first is asked of the very row that is found.
    let f = call.f
    ways.push(
      (
        "by an id that is chosen by one of its kind",
        found_by(e => {
          @m.by_id(
            @m.choose(
              e[f.bale.then(bale.f.w)].less(@m.lit(3L)),
              e[f.bale],
              e[f.maybe].or(e[f.bale]),
            ),
            missing=@m.skip(why="none"),
          )
        }),
      ),
    )
  }
  for one in ways {
    let (name, rule) = one
    let opened = async fn(both_ways : Bool) {
      @trial.Trial::open(
        [barns(rule)],
        store=@app.sqlite(":memory:"),
        starts_at=start,
        both_ways~,
      ) catch {
        @app.Rejected(found) =>
          fail("\{name}: not opened: \{found.map(f => "\{f}").join("; ")}")
      }
    }
    let t = opened(true)
    // Where something else is put into a column by hand, what is computed from it is not right any more, and that would
    // be told of the dispatch.
    let by_hand = opened(false)
    let its = "barns: Call born#1"
    guard t.under().table.told(its) is Some(told) else {
      fail("\{name}: nothing is told of \{its}")
    }
    goes_through(name, t, empty~)
    for wrong in each_wrong(t.under().env.program, told) {
      in_all += 1
      (wrong.breaks)()
      let ended = Ok(called(t, empty~)) catch { error => Err(error) }
      (wrong.mends)()
      match ended {
        Ok(_) => {
          silent.push("\{name}; \{wrong.name}")
          assert_true(
            not_come_to(t, by_hand, empty~, wrong.what),
            msg="\{name}; \{wrong.name}: it has come to it, and is let through",
          )
        }
        Err(@app.Broken(why)) if why.contains("NOT-FORESEEN \{its}") => {
          seen += 1
          let left = found(t, "SELECT count(*) FROM \{@names.table("Call")}")
          assert_eq(
            left,
            "[[Int(1)]]",
            msg="\{name}; \{wrong.name}: something is stored",
          )
        }
        Err(error) => fail("\{name}; \{wrong.name}: \{error}")
      }
    }
    // Told right again, it goes through.
    goes_through(name, t, empty~)
    t.close()
    by_hand.close()
  }
  ("\{seen} of \{in_all} seen", silent)
}

///|
async test "whatever is left out of what is told of a rule, a dispatch that comes to it ends" {
  let (seen, silent) = each_left_out(empty=false)
  inspect(
    seen,
    content=(
      #|583 of 620 seen
    ),
  )
  debug_inspect(
    silent,
    content=(
      #|[
      #|  "by an id that is chosen; goes by Call.bale_id",
      #|  "by an id that is chosen; goes by Call.bale_id: of the one that has caused it",
      #|  "by an id that is chosen; moves Size.bales",
      #|  "by an id that may be none; moves Size.bales",
      #|  "by a key that nobody has; goes by Bale.w",
      #|  "by a key that nobody has; goes by Bale.w: of its own row",
      #|  "by a key that nobody has; changes Bale.w",
      #|  "by a key that nobody has; changes which Size there are",
      #|  "by a key that nobody has; changes which Size there are: as those do for which they stand",
      #|  "by a key that nobody has; moves Size.bales",
      #|  "by a key that nobody has; moves Barn.load",
      #|  "by a key that nobody has; moves Barn.newest",
      #|  "by a key that nobody has; moves Barn.oldest",
      #|  "makes sure of a row that is there; goes by which Barn there are",
      #|  "makes sure of a row that is there; goes by which Barn there are: of another",
      #|  "makes sure of a row that is there; changes which Bale there are",
      #|  "makes sure of a row that is there; changes which Bale there are: one comes",
      #|  "makes sure of a row that is there; changes the next number of Bale.nr",
      #|  "makes sure of a row that is there; moves Barn.many",
      #|  "makes sure of a row that is not; goes by Bale.w",
      #|  "makes sure of a row that is not; goes by Bale.w: of its own row",
      #|  "makes sure of a row that is not; changes Bale.w",
      #|  "makes sure of a row that is not; moves Size.bales",
      #|  "a set of rows that stand for others; goes by which Bale there are: of those that are not known",
      #|  "what stands in the row above; moves Size.bales",
      #|  "a new row with a number; moves Size.bales",
      #|  "a new row that is told again; changes which Label there are",
      #|  "a new row that is told again; changes which Label there are: one comes",
      #|  "a row that is removed with one that hangs on it; changes which Call there are",
      #|  "a row that is removed with one that hangs on it; changes which Call there are: others go along",
      #|  "a row that is removed with one that hangs on it; moves Size.bales",
      #|  "a row that is removed with all that hang on it; moves Size.bales",
      #|  "a row that is removed with all that hang on it; moves Barn.load",
      #|  "a row that is removed with all that hang on it; moves Barn.many",
      #|  "a row that is removed with all that hang on it; moves Barn.newest",
      #|  "a row that is removed with all that hang on it; moves Barn.oldest",
      #|  "by an id that is chosen by one of its kind; moves Size.bales",
      #|]
    ),
  )
}

///|
async test "whoever has looked for what is not there has gone by that as well" {
  let (seen, _) = each_left_out(empty=true)
  inspect(
    seen,
    content=(
      #|481 of 603 seen
    ),
  )
}
