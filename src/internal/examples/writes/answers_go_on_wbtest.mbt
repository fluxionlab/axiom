// What somebody outside answers with is told to the row that has asked, and to no other. What is to become of others goes
// on from there: the row keeps what it was told, comes into a state, and the rules of that state find the others by an
// id, by a key and one after the other. The same holds of an answer that comes late, and of one that says the opposite.

///|
enum Weighs {
  Asked
  Unsure
  Weighed
  Void
  CalledOff
  TooLate
}

///|
impl @m.Choice for Weighs with fn text(self) {
  match self {
    Asked => "asked"
    Unsure => "unsure"
    Weighed => "weighed"
    Void => "void"
    CalledOff => "called_off"
    TooLate => "too_late"
  }
}

///|
impl @m.State for Weighs with fn next(self) {
  match self {
    Asked => [Unsure, Weighed, Void, CalledOff]
    Unsure => [Weighed, Void, CalledOff]
    Weighed => [Void]
    Void => [Weighed]
    CalledOff => [TooLate]
    TooLate => []
  }
}

///|
struct Shelf {
  no : @m.Field[Shelf, Int64, @m.Fixed]
  load : @m.Field[Shelf, Int64, @m.Kept]
  wasted : @m.Field[Shelf, Int64, @m.Kept]
}

///|
let no_shelf : @m.Refusal = @m.refusal("no_shelf", status=404)

///|
let shelf_pen : @m.Pen[Shelf] = @m.pen(
  @m.name("Shelf"),
  c => {
    no: c.col("no", @m.int),
    load: c.kept("load", @m.int, starts=0),
    wasted: c.kept("wasted", @m.int, starts=0),
  },
  keys=s => {
    [@m.key([s.no.col()], or_refuse=@m.refusal("shelf_taken", status=409))]
  },
)

///|
let shelf : @m.Entity[Shelf] = shelf_pen.entity()

///|
struct Crated {
  grams : @m.Field[Crated, Int64, @m.Kept]
}

///|
let crated_pen : @m.Pen[Crated] = @m.pen(@m.name("Crated"), c => {
  grams: c.kept("grams", @m.int, starts=0),
})

///|
let crated : @m.Entity[Crated] = crated_pen.entity()

///|
struct Sticker {
  crated : @m.Field[Sticker, @m.Id[Crated], @m.Link]
  says : @m.Field[Sticker, Int64, @m.Kept]
}

///|
let sticker_pen : @m.Pen[Sticker] = @m.pen(@m.name("Sticker"), c => {
  crated: c.refers("crated_id", crated.name),
  says: c.kept("says", @m.int, starts=0),
})

///|
let sticker : @m.Entity[Sticker] = sticker_pen.entity()

///|
struct Weighing {
  crated : @m.Field[Weighing, @m.Id[Crated], @m.Link]
  state : @m.Field[Weighing, Weighs, @m.Staged]
  grams : @m.Field[Weighing, Int64, @m.Kept]
  shelf : @m.Field[Weighing, Int64, @m.Kept]
}

///|
let weighing_pen : @m.Pen[Weighing] = @m.pen(@m.name("Weighing"), c => {
  crated: c.refers("crated_id", crated.name),
  state: c.state(
    "state",
    all=[Asked, Unsure, Weighed, Void, CalledOff, TooLate],
    born=[Asked],
  ),
  grams: c.kept("grams", @m.int, starts=0),
  shelf: c.kept("shelf", @m.int, starts=0),
})

///|
let weighing : @m.Entity[Weighing] = weighing_pen.entity()

///|
struct Told {
  grams : @m.Field[Told, Int64, @m.Fixed]
  shelf : @m.Field[Told, Int64, @m.Fixed]
}

///|
/// The weighing keeps what it was told, and that is all there is to an answer.
fn[P] weighed_out(
  h : @m.Host[Weighing, @m.Answer[Weighing, P]],
  from~ : Array[Weighs],
  to~ : Weighs,
  more~ : Array[@m.Effect[Weighing, @m.Answer[Weighing, P]]] = [],
) -> @m.Cases[Weighing, @m.Answer[Weighing, P]] {
  @m.always(
    weighing_pen.apply(
      h.moves(weighing.f.state, from~, to~, or_refuse=moved_on),
      more~,
    ),
  )
}

///|
fn keeps_told(
  p : Told,
  h : @m.Host[Weighing, @m.Answer[Weighing, Told]],
  e : @m.Event[Weighing, @m.Answer[Weighing, Told]],
) -> Array[@m.Effect[Weighing, @m.Answer[Weighing, Told]]] {
  [
    h.set(weighing.f.grams, e.answer(p.grams)),
    h.set(weighing.f.shelf, e.answer(p.shelf)),
  ]
}

///|
let weigh : @m.Process[Weighing, Told] = weighing_pen.process(
  "Weigh",
  state=w => w.state,
  starts=[Asked],
  sends=_ => [],
  retry=@m.retry(times=5, within=@m.minutes(10)),
  receipt=c => { grams: c.col("grams", @m.int), shelf: c.col("shelf", @m.int), },
  completed=(p, h, e) => {
    weighed_out(h, from=[Asked, Unsure], to=Weighed, more=keeps_told(p, h, e))
  },
  failed=(h, _) => weighed_out(h, from=[Asked, Unsure], to=Void),
  unknown=Unsure,
  look_up=@m.look_up_every(@m.minutes(5)),
  turned=@m.turned_does(
    completed=(p, h, e) => {
      weighed_out(h, from=[Void], to=Weighed, more=keeps_told(p, h, e))
    },
    failed=(h, _) => weighed_out(h, from=[Weighed], to=Void),
  ),
  late=@m.late_does(completed=(p, h, e) => {
    weighed_out(h, from=[CalledOff], to=TooLate, more=keeps_told(p, h, e))
  }),
)

///|
struct AsksWeight {
  crated : @m.Field[AsksWeight, @m.Id[Crated], @m.Told]
  made : @m.Appends[AsksWeight, Weighing]
}

///|
let asks_weight : @m.Interaction[AsksWeight, Unit, @m.System] = @m.interaction(
  "AsksWeight",
  who=@m.system,
  outcome=@m.done(),
  i => {
    crated: i.arg_id("crated_id", crated.name, @m.anyones()),
    made: i.appends(weighing),
  },
  decide=(_, args, i) => {
    [
      weighing_pen.row(i.made, [
        weighing.f.crated.to(args[i.crated]),
        weighing.f.state.born(Asked),
      ]),
    ]
  },
)

///|
struct CallsOff {
  weighing : @m.Field[CallsOff, @m.Id[Weighing], @m.Told]
}

///|
let calls_off : @m.Interaction[CallsOff, Unit, @m.System] = @m.interaction(
  "CallsOff",
  who=@m.system,
  outcome=@m.done(),
  i => { weighing: i.arg_id("weighing_id", weighing.name, @m.anyones()), },
)

///|
/// The shelf the weighing tells of, by its number.
fn at_shelf(
  does : (@m.Host[Shelf, Weighing], @m.Event[Shelf, Weighing]) -> @m.Effect[
    Shelf,
    Weighing,
  ],
) -> @m.Step[Weighing] {
  @m.at(
    shelf,
    e => {
      @m.by_key(
        [shelf.f.no.matches(e[weighing.f.shelf])],
        missing=@m.refuse(no_shelf),
      )
    },
    (s, e) => @m.always(shelf_pen.apply(does(s, e))),
  )
}

///|
let weigh_house : Array[@m.Module] = [
  @m.module_(
    "yard",
    [
      shelf.part(),
      crated.part(),
      sticker.part(),
      weighing.part(),
      asks_weight.part(),
      calls_off.part(),
      weigh.part(),
      @m.unfinished_goes_to(@m.system).part(),
    ],
    wires=w => {
      w.when_asked(calls_off, (i, _) => {
        [
          @m.at(
            weighing,
            e => @m.by_id(e[i.weighing], missing=@m.refuse(moved_on)),
            (h, _) => {
              @m.always(
                weighing_pen.apply(
                  h.moves(
                    weighing.f.state,
                    from=[Asked, Unsure],
                    to=CalledOff,
                    or_refuse=moved_on,
                  ),
                ),
              )
            },
          ),
        ]
      })
      w.on(weighing.f.state.enters(Weighed), [
        @m.at(crated, e => @m.by_id(e[weighing.f.crated]), (c, e) => {
          @m.always(
            crated_pen.apply(c.set(crated.f.grams, e[weighing.f.grams])),
          )
        }),
        @m.each(
          sticker,
          within=sticker.f.crated,
          of=e => e[weighing.f.crated],
          where_=(_, _) => @m.lit(true),
          door=@m.still_open(why="a new one is written with what is known then"),
          (s, e) => {
            @m.always(
              sticker_pen.apply(s.set(sticker.f.says, e[weighing.f.grams])),
            )
          },
        ),
        at_shelf((s, e) => {
          s.set(shelf.f.load, s[shelf.f.load] + e[weighing.f.grams])
        }),
      ])
      w.on(weighing.f.state.enters(Void), [
        at_shelf((s, e) => {
          s.set(shelf.f.load, s[shelf.f.load] - e[weighing.f.grams])
        }),
      ])
      w.on(weighing.f.state.enters(TooLate), [
        at_shelf((s, e) => {
          s.set(shelf.f.wasted, s[shelf.f.wasted] + e[weighing.f.grams])
        }),
      ])
    },
  ),
]

///|
/// The shelves by what they bear and what was wasted on them, what each crate weighs, and what its stickers say.
async fn in_the_house(
  t : @trial.Trial,
) -> (Array[(Int64, Int64)], Array[Int64], Array[Int64]) {
  let shelves = t
    .rows(shelf)
    .map(s => (s[shelf.f.no], (s[shelf.f.load], s[shelf.f.wasted])))
  shelves.sort_by_key(s => s.0)
  (
    shelves.map(s => s.1),
    t.rows(crated).map(c => c[crated.f.grams]),
    t.rows(sticker).map(s => s[sticker.f.says]),
  )
}

///|
fn told(grams : Int64, shelf : Int64) -> @m.Reply[Told] {
  Completed([weigh.f.grams.to(grams), weigh.f.shelf.to(shelf)])
}

///|
async test "an answer goes on to other rows by the state its own row comes into" {
  let on = async fn(store : @app.Store) {
    let t = @trial.Trial::open(weigh_house, store~, starts_at=start)
    let system = t.door().system("the yard")
    for no in 1L..<=2L {
      ignore(t.seed(shelf, [@trial.holds(shelf.f.no, no)]))
    }
    let c = t.seed(crated, [])
    for _ in 0..<2 {
      ignore(t.seed(sticker, [@trial.holds(sticker.f.crated, c)]))
    }
    let asks = async fn() {
      t
      .app()
      .dispatch(asks_weight, by=system, [asks_weight.f.crated.to(c)])
      .born(weighing)[0]
    }
    // In time: to the crate by its id, to a shelf by its number, and to every sticker of the crate.
    let one = asks()
    t.answers(weigh, one, told(7L, 2L))
    assert_eq(in_the_house(t), ([(0L, 0L), (7L, 0L)], [7L], [7L, 7L]))
    // It says the opposite after all, and then once more, and something else.
    t.answers(weigh, one, Failed(code="broken", message=""))
    assert_eq(in_the_house(t), ([(0L, 0L), (0L, 0L)], [7L], [7L, 7L]))
    t.answers(weigh, one, told(5L, 1L))
    assert_eq(in_the_house(t), ([(5L, 0L), (0L, 0L)], [5L], [5L, 5L]))
    // The row has gone on meanwhile: what comes then is late.
    let two = asks()
    ignore(
      t.app().dispatch(calls_off, by=system, [calls_off.f.weighing.to(two)]),
    )
    t.answers(weigh, two, told(3L, 2L))
    assert_eq(in_the_house(t), ([(5L, 0L), (0L, 3L)], [5L], [5L, 5L]))
    // Only that it has said the opposite is left for somebody to look at, whatever came of it.
    assert_eq(t.app().unfinished(by=system).map(l => (l.at, l.why)), [
      ("Weigh", "turned"),
    ])
    // One of the others cannot be: nothing of it is written, to its own row either.
    let three = asks()
    assert_eq(said_by(() => t.answers(weigh, three, told(9L, 8L))), "no_shelf")
    assert_eq(in_the_house(t), ([(5L, 0L), (0L, 3L)], [5L], [5L, 5L]))
    let row = t.row(weighing, three).unwrap()
    assert_eq(
      (@m.Choice::text(row[weighing.f.state]), row[weighing.f.grams]),
      ("asked", 0L),
    )
    t.close()
  }
  on(@app.sqlite(":memory:"))
  @bench.on_postgres("answers_go_on", async fn(url) { on(@app.postgres(url)) })
}
