// One rule is done for several rows, and one row is refused for one thing and another for another. Which of
// them is told follows from what is declared, and not from the order of the rows: that goes by their ids, or
// by nothing. The arms of a rule, what a state asks, what follows from a state, the doors of a set, and
// what refers to what: each by the order it is written down in.

///|
enum BaleState {
  Waiting
  Loaded
  Shipped
}

///|
impl @m.Choice for BaleState with fn text(self) {
  match self {
    Waiting => "waiting"
    Loaded => "loaded"
    Shipped => "shipped"
  }
}

///|
impl @m.State for BaleState with fn next(self) {
  match self {
    Waiting => [Loaded, Shipped]
    Loaded | Shipped => []
  }
}

///|
struct Quay {
  shut : @m.Field[Quay, Bool, @m.Fixed]
}

///|
let quay_pen : @m.Pen[Quay] = @m.pen(@m.name("Quay"), c => {
  shut: c.col("shut", @m.bool),
})

///|
let quay : @m.Entity[Quay] = quay_pen.entity()

///|
struct Bale {
  quay : @m.Field[Bale, @m.Id[Quay], @m.Link]
  kind : @m.Field[Bale, Int64, @m.Fixed]
  beside : @m.Field[Bale, @m.Id[Bale]?, @m.Link]
  state : @m.Field[Bale, BaleState, @m.Staged]
}

///|
fn bale_no(what : String) -> @m.Refusal {
  @m.refusal(what)
}

///|
/// The kinds of bales, each refused for something else.
const Plain : Int64 = 0L

///|
const Leaks : Int64 = 1L

///|
const Smells : Int64 = 2L

///|
const NotToShip : Int64 = 3L

///|
const NotToLoad : Int64 = 4L

///|
const TurnsBackShipped : Int64 = 5L

///|
const TurnsBackLoaded : Int64 = 6L

///|
const PointsNowhere : Int64 = 7L

///|
const Goes : Int64 = 8L

///|
let bale__pen : @m.Pen[Bale] = @m.pen(
  @m.name("Bale"),
  c => {
    quay: c.refers("quay_id", quay.name),
    kind: c.col("kind", @m.int),
    beside: c.refers_opt("beside_id", @m.name("Bale")),
    state: c.state("state", all=[Waiting, Loaded, Shipped], born=[Waiting]),
  },
  gates=c => {
    [
      @m.gate(
        c.state,
        Shipped,
        h => h[c.kind].equals(@m.lit(NotToShip)).negate(),
        or_refuse=bale_no("not_to_ship"),
      ),
      @m.gate(
        c.state,
        Loaded,
        h => h[c.kind].equals(@m.lit(NotToLoad)).negate(),
        or_refuse=bale_no("not_to_load"),
      ),
    ]
  },
)

///|
let bale_ : @m.Entity[Bale] = bale__pen.entity()

///|
struct Barge {
  quay : @m.Field[Barge, @m.Id[Quay], @m.Link]
  state : @m.Field[Barge, BaleState, @m.Staged]
}

///|
let barge_pen : @m.Pen[Barge] = @m.pen(@m.name("Barge"), c => {
  quay: c.refers("quay_id", quay.name),
  state: c.state("state", all=[Waiting, Loaded, Shipped], born=[Waiting]),
})

///|
let barge : @m.Entity[Barge] = barge_pen.entity()

///|
struct Clear {
  quay : @m.Field[Clear, @m.Id[Quay], @m.Told]
  nowhere : @m.Field[Clear, @m.Id[Bale], @m.Told]
}

///|
let clear : @m.Interaction[Clear, Unit, @m.System] = @m.interaction(
  "Clear",
  who=@m.system,
  outcome=@m.done(),
  i => {
    quay: i.arg_id("quay_id", quay.name, @m.anyones()),
    nowhere: i.arg_id(
      "nowhere_id",
      bale_.name,
      @m.anyones().on_its_own(why="there is none"),
    ),
  },
)

///|
fn clear_rules(i : Clear, _ : @m.Me[Clear, @m.System]) -> Array[@m.Step[Clear]] {
  let of_kind = (h : @m.Host[Bale, Clear], kind : Int64) => {
    h[bale_.f.kind].equals(@m.lit(kind))
  }
  let to = (h : @m.Host[Bale, Clear], state : BaleState) => {
    bale__pen.apply(
      h.moves(
        bale_.f.state,
        from=[Waiting],
        to=state,
        or_refuse=bale_no("not_waiting"),
      ),
    )
  }
  [
    @m.each(
      bale_,
      within=bale_.f.quay,
      of=e => e[i.quay],
      where_=(c, _) => {
        c[bale_.f.state].among([Waiting]) &
        c[bale_.f.kind].equals(@m.lit(PointsNowhere)).negate()
      },
      // What is put beside them is none of theirs.
      rows=OnlyOld,
      door=@m.closed(
        (q, _) => q[quay.f.shut],
        or_refuse=bale_no("no_more_bales"),
      ),
      (c, _) => {
        bale__pen.in_turn(
          @m.when(of_kind(c, Smells), @m.refuse(bale_no("smells")))
          .when(of_kind(c, Leaks), @m.refuse(bale_no("leaks")))
          .when(of_kind(c, Goes), bale__pen.apply(c.remove()))
          .when(
            of_kind(c, NotToShip) | of_kind(c, TurnsBackShipped),
            to(c, Shipped),
          )
          .otherwise(to(c, Loaded)),
          place=0,
        )
      },
    ),
    // What is put beside one that goes finds that it is gone.
    @m.each(
      bale_,
      within=bale_.f.quay,
      of=e => e[i.quay],
      where_=(c, _) => {
        c[bale_.f.state].among([Waiting]) &
        c[bale_.f.kind].equals(@m.lit(PointsNowhere))
      },
      rows=OnlyOld,
      (_, e) => {
        bale__pen.in_turn(
          @m.always(
            bale__pen.births(_ => {
              [
                bale_.f.quay.from(e[i.quay]),
                bale_.f.kind.from(@m.lit(Plain)),
                bale_.f.beside.from(@m.some(e[i.nowhere])),
                bale_.f.state.born(Waiting),
              ]
            }),
          ),
          place=1,
        )
      },
    ),
    @m.each(
      barge,
      within=barge.f.quay,
      of=e => e[i.quay],
      where_=(b, _) => b[barge.f.state].among([Waiting]),
      door=@m.closed(
        (q, _) => q[quay.f.shut],
        or_refuse=bale_no("no_more_barges"),
      ),
      (b, _) => {
        @m.always(
          barge_pen.apply(
            b.moves(
              barge.f.state,
              from=[Waiting],
              to=Loaded,
              or_refuse=bale_no("not_waiting"),
            ),
          ),
        )
      },
    ),
  ]
}

///|
struct Comes {
  quay : @m.Field[Comes, @m.Id[Quay], @m.Told]
}

///|
/// The barge is made first, and what is asked of the bales is written down first.
let comes : @m.Interaction[Comes, Unit, @m.System] = @m.interaction(
  "Comes",
  who=@m.system,
  outcome=@m.done(),
  i => { quay: i.arg_id("quay_id", quay.name, @m.anyones()), },
)

///|
fn comes_rules(i : Comes, _ : @m.Me[Comes, @m.System]) -> Array[@m.Step[Comes]] {
  [
    @m.at(
      quay,
      e => @m.by_id(e[i.quay], missing=@m.refuse(bale_no("no_quay"))),
      (_, e) => {
        @m.always(
          quay_pen.apply(
            barge_pen.born(_ => {
              [barge.f.quay.from(e[i.quay]), barge.f.state.born(Waiting)]
            }),
            more=[
              bale__pen.born(_ => {
                [
                  bale_.f.quay.from(e[i.quay]),
                  bale_.f.kind.from(@m.lit(Plain)),
                  bale_.f.beside.from(@m.none()),
                  bale_.f.state.born(Waiting),
                ]
              }),
            ],
          ),
        )
      },
    ),
  ]
}

///|
let harbour : @m.Module = @m.module_(
  "harbour",
  [quay.part(), bale_.part(), barge.part(), clear.part(), comes.part()],
  wires=w => {
    w.when_asked(comes, comes_rules)
    w.when_asked(clear, clear_rules)
    let back = (kind : Int64, what : String) => {
      @m.at(bale_, _ => @m.own_row(), (c, _) => {
        @m.when(c[bale_.f.kind].equals(@m.lit(kind)), @m.refuse(bale_no(what))).otherwise(
          @m.skip(why="it may go"),
        )
      })
    }
    w.on(bale_.f.state.enters(Shipped), [
      back(TurnsBackShipped, "turned_back_shipped"),
    ])
    w.on(bale_.f.state.enters(Loaded), [
      back(TurnsBackLoaded, "turned_back_loaded"),
    ])
  },
)

///|
async test "of several rows that are refused, each for something else, what is declared says which is told" {
  on_new("several_refused", [harbour], async fn(t) {
    let by = t.door().system("the harbour master")
    let put = async fn(at : @m.Id[Quay], kind : Int64, beside : @m.Id[Bale]?) {
      t.seed(bale_, [
        @trial.holds(bale_.f.quay, at),
        @trial.holds(bale_.f.kind, kind),
        @trial.holds(bale_.f.beside, beside),
        @trial.holds(bale_.f.state, Waiting),
      ])
    }
    let cases = [
      ("the arms of one rule", Leaks, Smells, "smells"),
      ("what each state asks", NotToLoad, NotToShip, "not_to_ship"),
      (
        "what follows from each state",
        TurnsBackLoaded,
        TurnsBackShipped,
        "turned_back_shipped",
      ),
      ("what refers and what is referred to", Goes, PointsNowhere, "not_found"),
      ("an arm, and what a state asks", NotToShip, Leaks, "leaks"),
      (
        "what a state asks, and what follows",
        TurnsBackShipped,
        NotToLoad,
        "not_to_load",
      ),
      ("a row that is referred to, and an arm", Goes, Smells, "smells"),
    ]
    for case in cases {
      let (what, one, other, code) = case
      for round in 0..<10 {
        let at = t.seed(quay, [@trial.holds(quay.f.shut, false)])
        let elsewhere = t.seed(quay, [@trial.holds(quay.f.shut, false)])
        // The rows of a table are often found in the order they were put there.
        for kind in (if round % 2 == 0 { [one, other] } else { [other, one] }) {
          let id = put(at, kind, None)
          if kind == Goes {
            ignore(put(elsewhere, Plain, Some(id)))
          }
        }
        let told = said_by(() => {
          ignore(
            t
            .app()
            .dispatch(clear, by~, [
              clear.f.quay.to(at),
              clear.f.nowhere.to(@m.Id::parse("nowhere")),
            ]),
          )
        })
        assert_eq((what, round, told), (what, round, code))
      }
    }
    // Behind either of two doors.
    let at = t.seed(quay, [@trial.holds(quay.f.shut, true)])
    for round in 0..<10 {
      let told = said_by(() => {
        ignore(t.app().dispatch(comes, by~, [comes.f.quay.to(at)]))
      })
      assert_eq((round, told), (round, "no_more_bales"))
    }
  })
}
