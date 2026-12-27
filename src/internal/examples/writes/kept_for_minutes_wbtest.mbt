// Whoever asks for a stall gets it kept for so many minutes. The key of the row that keeps it says that the same thing
// told again is the same row, and that anything else under that key is refused: whoever makes the row, and whatever of
// it goes by the moment.

///|
struct Stall {
  open : @m.Field[Stall, Bool, @m.Mutable]
}

///|
let stall_pen : @m.Pen[Stall] = @m.pen(@m.name("Stall"), c => {
  open: c.mutable("open", @m.bool),
})

///|
let stall : @m.Entity[Stall] = stall_pen.entity()

///|
/// That somebody has asked: another row each time.
struct Plea {
  stall : @m.Field[Plea, @m.Id[Stall], @m.Link]
  number : @m.Field[Plea, Int64, @m.Fixed]
  span : @m.Field[Plea, @m.Span, @m.Fixed]
}

///|
let plea_pen : @m.Pen[Plea] = @m.pen(@m.name("Plea"), c => {
  stall: c.refers("stall_id", stall.name),
  number: c.col("number", @m.int),
  span: c.col("span", @m.span),
})

///|
let plea : @m.Entity[Plea] = plea_pen.entity()

///|
struct Kept {
  stall : @m.Field[Kept, @m.Id[Stall], @m.Link]
  number : @m.Field[Kept, Int64, @m.Fixed]
  until : @m.Field[Kept, @m.Time, @m.Mutable]
  /// The plea it is for, where a plea has caused it.
  plea : @m.Field[Kept, @m.Id[Plea]?, @m.Link]
}

///|
let kept_already : @m.Refusal = @m.refusal("kept_already")

///|
let kept_pen : @m.Pen[Kept] = @m.pen(
  @m.name("Kept"),
  c => {
    stall: c.refers("stall_id", stall.name),
    number: c.col("number", @m.int),
    until: c.mutable("until", @m.time),
    plea: c.refers_opt("plea_id", plea.name),
  },
  keys=k => {
    [
      @m.key(
        [k.stall.col(), k.number.col()],
        replays=true,
        or_refuse=kept_already,
      ),
    ]
  },
)

///|
let kept_ : @m.Entity[Kept] = kept_pen.entity()

///|
/// It is kept when its day has come, or when another system has said for how long.
struct Bargain {
  stall : @m.Field[Bargain, @m.Id[Stall], @m.Link]
  number : @m.Field[Bargain, Int64, @m.Fixed]
  span : @m.Field[Bargain, @m.Span, @m.Fixed]
  day : @m.Field[Bargain, @m.Time, @m.Fixed]
  state : @m.Field[Bargain, RefundState, @m.Staged]
}

///|
let bargain_pen : @m.Pen[Bargain] = @m.pen(@m.name("Bargain"), c => {
  stall: c.refers("stall_id", stall.name),
  number: c.col("number", @m.int),
  span: c.col("span", @m.span),
  day: c.col("day", @m.time),
  state: c.state("state", all=[Asking, Unclear, Sent, Refused], born=[Asking]),
})

///|
let bargain : @m.Entity[Bargain] = bargain_pen.entity()

///|
struct HowLong {
  span : @m.Field[HowLong, @m.Span, @m.Fixed]
}

///|
/// What is done of a bargain, whatever has come of it: it is kept from when that was received, or is done.
fn[P] keeps_of_bargain(
  b : @m.Host[Bargain, @m.Answer[Bargain, P]],
  e : @m.Event[Bargain, @m.Answer[Bargain, P]],
  received : Bool,
  span : @m.Expr[Bargain, @m.Answer[Bargain, P], @m.Span],
) -> @m.Cases[Bargain, @m.Answer[Bargain, P]] {
  let from = if received { e.received() } else { e.now() }
  @m.always(
    bargain_pen.apply(
      b.moves(
        bargain.f.state,
        from=[Asking, Unclear],
        to=Sent,
        or_refuse=moved_on,
      ),
      more=[
        kept_pen.born(_ => {
          [
            kept_.f.stall.from(b[bargain.f.stall]),
            kept_.f.number.from(b[bargain.f.number]),
            kept_.f.until.from(from.plus(span)),
            kept_.f.plea.from(@m.none()),
          ]
        }),
      ],
    ),
  )
}

///|
let day_comes : @m.Timer[Bargain] = @m.timer(
  "DayComes",
  of=bargain,
  at=b => b.day,
  while_=b => b[bargain.f.state].among([Asking]),
)

///|
fn asks_how_long(received : Bool) -> @m.Process[Bargain, HowLong] {
  bargain_pen.process(
    "AsksHowLong",
    state=b => b.state,
    starts=[Asking],
    sends=_ => [],
    retry=@m.retry(times=5, within=@m.minutes(10)),
    receipt=c => { span: c.col("span", @m.span), },
    completed=(p, b, e) => keeps_of_bargain(b, e, received, e.answer(p.span)),
    failed=(b, _) => {
      @m.always(
        bargain_pen.apply(
          b.moves(
            bargain.f.state,
            from=[Asking, Unclear],
            to=Refused,
            or_refuse=moved_on,
          ),
        ),
      )
    },
    unknown=Unclear,
    look_up=@m.look_up_every(@m.minutes(5)),
    turned=@m.turned_does(),
    late=@m.late_does(),
  )
}

///|
struct Keeps {
  stall : @m.Field[Keeps, @m.Id[Stall], @m.Told]
  number : @m.Field[Keeps, Int64, @m.Told]
  span : @m.Field[Keeps, @m.Span, @m.Told]
  /// Only where it is the decision that hands it over.
  rows : @m.Appends[Keeps, Kept]?
  pleas : @m.Appends[Keeps, Plea]
  bargains : @m.Appends[Keeps, Bargain]
}

///|
#derive(Eq)
priv enum MadeBy {
  /// The decision hands the row over.
  TheDecision
  /// A rule makes it, of what was asked.
  TheRule
  /// The decision hands over a plea, and a rule makes the row of that.
  ThePlea
  /// The decision hands over a bargain. Its day comes, and a rule about that makes the row.
  TheDay
  /// The same, and a rule about what another system answers makes it.
  TheAnswer
}

///|
fn name_of(by : MadeBy) -> String {
  match by {
    TheDecision => "the decision"
    TheRule => "a rule"
    ThePlea => "a rule about another row"
    TheDay => "a rule about its day"
    TheAnswer => "a rule about an answer"
  }
}

///|
/// `received`: it is kept for so long from when that was received, and not from when it is done.
fn keeps_by(
  by : MadeBy,
  received : Bool,
) -> @m.Interaction[Keeps, Unit, @m.System] {
  @m.interaction(
    "Keeps",
    who=@m.system,
    outcome=@m.done(),
    i => {
      stall: i.arg_id("stall_id", stall.name, @m.anyones()),
      number: i.arg("number", @m.int),
      span: i.arg("span", @m.span),
      rows: if by is TheDecision {
        Some(i.appends(kept_))
      } else {
        None
      },
      pleas: i.appends(plea),
      bargains: i.appends(bargain),
    },
    decide=(ctx, args, i) => {
      match by {
        TheRule => []
        TheDay | TheAnswer =>
          [
            bargain_pen.row(i.bargains, [
              bargain.f.stall.to(args[i.stall]),
              bargain.f.number.to(args[i.number]),
              bargain.f.span.to(args[i.span]),
              bargain.f.day.to(ctx.now().plus(@m.minutes(3))),
              bargain.f.state.born(Asking),
            ]),
          ]
        ThePlea =>
          [
            plea_pen.row(i.pleas, [
              plea.f.stall.to(args[i.stall]),
              plea.f.number.to(args[i.number]),
              plea.f.span.to(args[i.span]),
            ]),
          ]
        TheDecision => {
          guard i.rows is Some(rows) else { return [] }
          let from = if received { ctx.received() } else { ctx.now() }
          [
            kept_pen.row(rows, [
              kept_.f.stall.to(args[i.stall]),
              kept_.f.number.to(args[i.number]),
              kept_.f.until.to(from.plus(args[i.span])),
              kept_.f.plea.to(None),
            ]),
          ]
        }
      }
    },
  )
}

///|
/// What is told of the first, of the same a minute later, and of the same key with other minutes; and for how many
/// minutes the one row is kept.
async fn kept_three_times(
  by : MadeBy,
  received~ : Bool = false,
) -> Array[String] {
  let keeps = keeps_by(by, received)
  let asks_how_long = asks_how_long(received)
  let parts = [
    stall.part(),
    plea.part(),
    bargain.part(),
    kept_.part(),
    keeps.part(),
  ]
  match by {
    TheDay => parts.push(day_comes.part())
    TheAnswer =>
      parts.append([
        asks_how_long.part(),
        @m.unfinished_goes_to(@m.system).part(),
      ])
    _ => ()
  }
  let modules = [
    @m.module_("stalls", parts, wires=w => {
      if by is TheDay {
        w.on(day_comes.due(), [
          @m.at(bargain, _ => @m.own_row(), (b, e) => {
            keeps_of_bargain(b, e, received, b[bargain.f.span])
          }),
        ])
      }
      if by is TheRule {
        w.when_asked(keeps, (i, _) => {
          [
            @m.at(stall, e => @m.by_id(e[i.stall]), (s, e) => {
              let from = if received { e.received() } else { e.now() }
              @m.always(
                kept_pen.births(_ => {
                  [
                    kept_.f.stall.from(s.id()),
                    kept_.f.number.from(e[i.number]),
                    kept_.f.until.from(from.plus(e[i.span])),
                    kept_.f.plea.from(@m.none()),
                  ]
                }),
              )
            }),
          ]
        })
      }
      w.on(plea.born(), [
        @m.at(stall, e => @m.by_id(e[plea.f.stall]), (s, e) => {
          let from = if received { e.received() } else { e.now() }
          kept_pen.in_turn(
            by=[e[plea.f.number].first_least()],
            @m.always(
              kept_pen.births(_ => {
                [
                  kept_.f.stall.from(s.id()),
                  kept_.f.number.from(e[plea.f.number]),
                  kept_.f.until.from(from.plus(e[plea.f.span])),
                  kept_.f.plea.from(@m.some(e.id())),
                ]
              }),
            ),
          )
        }),
      ])
    }),
  ]
  let got = []
  on_new("stalls", modules, async fn(t) {
    let door = t.door().system("the clerk")
    let one = t.seed(stall, [@trial.holds(stall.f.open, true)])
    let mut since = start
    let asks = async fn(minutes : Int64) {
      let mut its : @m.Id[Bargain]? = None
      let said = said_by(() => {
        let done = t
          .app()
          .dispatch(keeps, by=door, [
            keeps.f.stall.to(one),
            keeps.f.number.to(1L),
            keeps.f.span.to(@m.minutes(minutes)),
          ])
        its = done.born(bargain).get(0)
      })
      guard said == "done" && its is Some(id) else { return said }
      let said = said_by(() => {
        if by is TheAnswer {
          t.answers(
            asks_how_long,
            id,
            Completed([asks_how_long.f.span.to(@m.minutes(minutes))]),
          )
        } else {
          t.pass(@m.minutes(3))
        }
      })
      let kept = t.row(bargain, id).unwrap()[bargain.f.state] is Sent
      if said == "done" && !kept {
        "not kept"
      } else {
        said
      }
    }
    let first = asks(10L)
    if by is TheDay {
      since = since.plus(@m.minutes(3))
    }
    t.pass(@m.minutes(1))
    let same = asks(10L)
    t.pass(@m.minutes(1))
    let other = asks(30L)
    let rows = t.rows(kept_)
    got.push(
      "\{first}, \{same}, \{other}: \{rows.length()} for \{rows[0][kept_.f.until].since(since).ms() / 60000L}",
    )
  })
  got
}

///|
/// It is kept from when it is done, or from when it was received: that is another moment when it is told again, and
/// says nothing by itself. What the minutes come to by the moment of the first does.
async test "the same key and other minutes: whoever makes the row, it is refused" {
  for received in [false, true] {
    for by in [TheDecision, TheRule, ThePlea, TheDay, TheAnswer] {
      for got in kept_three_times(by, received~) {
        assert_eq(
          "\{name_of(by)} \{received}: \{got}",
          "\{name_of(by)} \{received}: done, done, \{if by is TheDay { "not kept" } else { "kept_already" }}: 1 for 10",
        )
      }
    }
  }
}
