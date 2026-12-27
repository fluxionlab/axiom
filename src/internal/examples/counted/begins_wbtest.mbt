// Whatever comes from outside, or comes about by itself, and then goes through many rows: a report, an answer, one
// that takes back the answer before it, a timer. Together with everything that can hang on each of these rows. How
// many statements it takes must not go by how many rows there are.

///|
/// What it begins with.
#derive(Eq, @debug.Debug)
priv enum Struck {
  /// Another system tells of something.
  Report
  /// The moment of a bell has come.
  Moment
  /// The other side has done what a bell asked for, or has not, or says so after it had said it had.
  Answer
  Refusal
  TakenBack
}

///|
/// What is done to the many then.
#derive(Eq, @debug.Debug)
priv enum DoesTo {
  /// One rule goes through all of them and changes a number, or their state, or takes them away, or makes them point
  /// at another row.
  Changes
  Enters
  Removes
  Points
  /// For each rope: a knell is made, or made sure of, or all knells below it are changed.
  Makes
  Sure
  Below
  /// For each rope: something is asked for, or whoever has it leaves.
  Calls
  Quits
}

///|
/// How far away what tells is: it is not asked at all, or stands in the row itself, or one or two rows up.
#derive(Eq, @debug.Debug)
priv enum Up {
  Not
  Own
  One
  Two
}

///|
#derive(Eq, @debug.Debug)
priv enum Of {
  Nobody
  Somebody
  /// Somebody who was erased before.
  Gone
}

///|
#derive(Eq, @debug.Debug)
priv struct Peal {
  by : Struck
  does_to : DoesTo
  /// Which of them it goes through is told by that.
  among : Up
  /// Whether it is shut to more is told by that.
  door : Up
  /// A timer of each of them waits as long as that says so.
  waits : Up
  check : Bool
  body : Of
  /// Whether something is told by them: how many a bell has, and the latest of a rope.
  told : Bool
}

///|
struct Bell {
  due : @m.Field[Bell, @m.Time?, @m.Mutable]
  total : @m.Field[Bell, Int64, @m.Derived]
  state : @m.Field[Bell, PrintState, @m.Staged]
  /// Done once the other side has said something else after its answer.
  after : @m.Field[Bell, Phase, @m.Staged]
}

///|
let bell_pen : @m.Pen[Bell] = @m.pen(@m.name("Bell"), c => {
  due: c.mutable("due", @m.opt(@m.time)),
  total: c.derived("total", @m.int),
  state: c.state("state", all=[Asked, Unclear, Printed, Failed], born=[
    Asked,
    Unclear,
  ]),
  after: c.state("after", all=[Open, Done, Ended], born=[Open]),
})

///|
let bell : @m.Entity[Bell] = bell_pen.entity()

///|
struct Beam {
  level : @m.Field[Beam, Int64, @m.Mutable]
}

///|
let beam_pen : @m.Pen[Beam] = @m.pen(@m.name("Beam"), c => {
  level: c.mutable("level", @m.int),
})

///|
let beam : @m.Entity[Beam] = beam_pen.entity()

///|
struct Rope {
  bell : @m.Field[Rope, @m.Id[Bell], @m.Link]
  beam : @m.Field[Rope, @m.Id[Beam], @m.Link]
  owner : @m.Field[Rope, @m.Id[Patron], @m.Link]
  level : @m.Field[Rope, Int64, @m.Mutable]
  due : @m.Field[Rope, @m.Time, @m.Fixed]
  last : @m.Field[Rope, Int64?, @m.Derived]
  state : @m.Field[Rope, Phase, @m.Staged]
}

///|
let rope_pen : @m.Pen[Rope] = @m.pen(@m.name("Rope"), c => {
  bell: c.refers("bell_id", bell.name),
  beam: c.refers("beam_id", beam.name),
  owner: c.refers("owner_id", patron.name),
  level: c.mutable("level", @m.int),
  due: c.col("due", @m.time),
  last: c.derived("last", @m.opt(@m.int)),
  state: c.state("state", all=[Open, Done, Ended], born=[Open]),
})

///|
let rope : @m.Entity[Rope] = rope_pen.entity()

///|
struct Knell {
  bell : @m.Field[Knell, @m.Id[Bell], @m.Link]
  rope : @m.Field[Knell, @m.Id[Rope], @m.Link]
  k : @m.Field[Knell, Int64, @m.Fixed]
  n : @m.Field[Knell, Int64, @m.Kept]
  due : @m.Field[Knell, @m.Time, @m.Fixed]
  body : @m.Field[Knell, @m.Personal[String], @m.Fixed]?
  seen : @m.Field[Knell, Int64, @m.Derived]
  now : @m.Field[Knell, @m.Points[Rope]?, @m.Kept]
  state : @m.Field[Knell, Phase, @m.Staged]
}

///|
fn Peal::knells(self : Peal) -> @m.Pen[Knell] {
  @m.pen(
    @m.name("Knell"),
    c => {
      let on = c.refers("rope_id", rope.name)
      {
        bell: c.refers("bell_id", bell.name),
        rope: on,
        k: c.col("k", @m.int),
        n: c.kept("n", @m.int, starts=1L),
        due: c.col("due", @m.time),
        body: if self.body is Nobody {
          None
        } else {
          Some(
            c.held_by(
              c.col("body", @m.personal(@m.text(least=1, most=200))),
              on.then(rope.f.owner),
            ),
          )
        },
        seen: c.derived("seen", @m.int),
        now: c.kept(
          "now_id",
          @m.opt(@m.points_to(rope.name, why="it is moved about")),
          starts=None,
        ),
        state: c.state("state", all=[Open, Done, Ended], born=[Open]),
      }
    },
    keys=c => [@m.key([c.rope.col(), c.k.col()], replays=true, or_refuse=over)],
    checks=c => {
      if self.check {
        [@m.check(h => h[c.seen].at_most(@m.lit(9L)), or_refuse=full)]
      } else {
        []
      }
    },
  )
}

///|
struct Call {
  rope : @m.Field[Call, @m.Id[Rope], @m.Link]
  state : @m.Field[Call, PrintState, @m.Staged]
}

///|
let call_pen : @m.Pen[Call] = @m.pen(@m.name("Call"), c => {
  rope: c.refers("rope_id", rope.name),
  state: c.state("state", all=[Asked, Unclear, Printed, Failed], born=[Asked]),
})

///|
let call : @m.Entity[Call] = call_pen.entity()

///|
fn[V] call_ends(x : @m.Host[Call, V], to : PrintState) -> @m.Cases[Call, V] {
  @m.always(
    call_pen.apply(
      x.moves(call.f.state, from=[Asked, Unclear], to~, or_refuse=over),
    ),
  )
}

///|
let crier : @m.Process[Call, Receipt] = call_pen.process(
  "Crier",
  state=x => x.state,
  starts=[Asked],
  sends=x => [x[call.f.rope.then(rope.f.level)].sent("level")],
  retry=@m.retry(times=5, within=@m.minutes(10)),
  receipt=c => { link: c.col("link", @m.text(least=1, most=200)), },
  completed=(_, x, _) => call_ends(x, Printed),
  failed=(x, _) => call_ends(x, Failed),
  unknown=Unclear,
  look_up=@m.look_up_every(@m.minutes(5)),
  turned=@m.turned_only_recorded(why="somebody looks after the crier"),
)

///|
/// What holds of every knell there is. Over a reference it is asked by a condition that has a name.
fn[V] Up::of_knell(
  self : Up,
  knell : @m.Entity[Knell],
  x : @m.Raw[Knell, V],
) -> @m.Expr[Knell, V, Bool] {
  match self {
    Not => @m.lit(true)
    Own => x[knell.f.k].at_least(@m.lit(0L))
    One =>
      x.holds(
        @m.condition("on_a_rope", of=knell, x => {
          x[knell.f.rope.then(rope.f.level)].at_least(@m.lit(0L))
        }),
      )
    Two =>
      x.holds(
        @m.condition("at_a_beam", of=knell, x => {
          x[knell.f.rope.then(rope.f.beam).then(beam.f.level)].at_least(
            @m.lit(0L),
          )
        }),
      )
  }
}

///|
struct Hangs {
  many : @m.Field[Hangs, Int64, @m.Told]
  state : @m.Field[Hangs, PrintState, @m.Told]
  due : @m.Field[Hangs, @m.Time?, @m.Told]
  bells : @m.Appends[Hangs, Bell]
  beams : @m.Appends[Hangs, Beam]
  patrons : @m.Appends[Hangs, Patron]
  ropes : @m.Appends[Hangs, Rope]
  knells : @m.Appends[Hangs, Knell]
}

///|
/// A bell with so many ropes, each of somebody else and at a beam of its own, and a knell on each.
fn hangs(pen : @m.Pen[Knell]) -> @m.Interaction[Hangs, Unit, @m.System] {
  let knell = pen.entity()
  @m.interaction(
    "Hangs",
    who=@m.system,
    outcome=@m.done(),
    i => {
      many: i.arg("many", @m.int),
      state: i.arg("state", @m.one_of([Asked, Unclear])),
      due: i.arg("due", @m.opt(@m.time)),
      bells: i.appends(bell),
      beams: i.appends(beam),
      patrons: i.appends(patron),
      ropes: i.appends(rope),
      knells: i.appends(knell),
    },
    decide=(ctx, args, i) => {
      let at = bell_pen.numbered(ctx, i.bells, [
        bell.f.state.born(args[i.state]),
        bell.f.due.to(args[i.due]),
        bell.f.after.born(Open),
      ])
      let out = [at.row()]
      for _ in 0L..<args[i.many] {
        let s = beam_pen.numbered(ctx, i.beams, [beam.f.level.to(1L)])
        let p = patron_pen.numbered(ctx, i.patrons, [
          patron.f.name.to(@m.Personal::of("Bea")),
          patron.f.state.born(Open),
        ])
        let r = rope_pen.numbered(ctx, i.ropes, [
          rope.f.bell.to(at.id()),
          rope.f.beam.to(s.id()),
          rope.f.owner.to(p.id()),
          rope.f.level.to(1L),
          rope.f.due.to(@m.at_ms(1_900_000_000_000L)),
          rope.f.state.born(Open),
        ])
        let cells = [
          knell.f.bell.to(at.id()),
          knell.f.rope.to(r.id()),
          knell.f.k.to(1L),
          knell.f.due.to(@m.at_ms(1_900_000_000_000L)),
          knell.f.state.born(Open),
        ]
        if knell.f.body is Some(body) {
          cells.push(body.to(@m.Personal::of("a word")))
        }
        out.append([s.row(), p.row(), r.row(), pen.row(i.knells, cells)])
      }
      out
    },
  )
}

///|
struct Tolls {
  bell : @m.Field[Tolls, @m.Id[Bell], @m.Told]
}

///|
let tolls : @m.Interaction[Tolls, Unit, @m.System] = @m.interaction(
  "Tolls",
  who=@m.system,
  outcome=@m.done(),
  i => { bell: i.arg_id("bell_id", bell.name, @m.anyones()), },
  once=@m.reported(i => [i.bell.col()]),
)

///|
/// The one rule that goes through the many.
fn[V] Peal::rings(
  self : Peal,
  pen : @m.Pen[Knell],
  of_knell : (@m.Event[Knell, V]) -> @m.Expr[Knell, V, @m.Id[Bell]],
  of_rope : (@m.Event[Rope, V]) -> @m.Expr[Rope, V, @m.Id[Bell]],
  missing? : @m.Refusal,
) -> @m.Step[V] {
  let knell = pen.entity()
  let through = (does : (@m.Host[Knell, V]) -> @m.Cases[Knell, V]) => {
    @m.each(
      knell,
      within=knell.f.bell,
      of=of_knell,
      missing?,
      where_=(x, _) => self.among.of_knell(knell, x),
      (x, _) => does(x),
    )
  }
  match self.does_to {
    Changes =>
      through(x => {
        @m.always(pen.apply(x.set(knell.f.n, x[knell.f.n] + @m.lit(1L))))
      })
    Enters => through(x => goes(pen, x, knell.f.state, Done))
    Removes => through(x => @m.always(pen.apply(x.remove())))
    Points =>
      through(x => {
        @m.always(
          pen.apply(x.set(knell.f.now, @m.some(x[knell.f.rope].pointer()))),
        )
      })
    Makes | Sure | Below | Calls | Quits =>
      @m.each(
        rope,
        within=rope.f.bell,
        of=of_rope,
        missing?,
        where_=(r, _) => r[rope.f.state].among([Open]),
        (r, _) => goes(rope_pen, r, rope.f.state, Done),
      )
  }
}

///|
/// What is done for each rope that has been pulled.
fn Peal::pulled(self : Peal, pen : @m.Pen[Knell]) -> Array[@m.Step[Rope]] {
  let knell = pen.entity()
  let one_more = (x : @m.Host[Knell, Rope]) => {
    pen.in_turn(
      @m.always(pen.apply(x.set(knell.f.n, x[knell.f.n] + @m.lit(1L)))),
    )
  }
  match self.does_to {
    Changes | Enters | Removes | Points => []
    Makes =>
      [
        @m.at(rope, _ => @m.own_row(), (r, _) => {
          pen.in_turn(
            @m.always(
              pen.births(h => {
                let cells = [
                  knell.f.bell.from(h[rope.f.bell]),
                  knell.f.rope.from(r.id()),
                  knell.f.k.from(@m.lit(3L)),
                  knell.f.due.from(h[rope.f.due]),
                  knell.f.state.born(Open),
                ]
                if knell.f.body is Some(body) {
                  cells.push(body.from(r[rope.f.owner.then(patron.f.name)]))
                }
                cells
              }),
            ),
          )
        }),
      ]
    Sure =>
      [
        @m.at(
          knell,
          e => {
            @m.by_key(
              [knell.f.rope.matches(e.id()), knell.f.k.matches(@m.lit(1L))],
              missing=@m.refuse(not_found),
            )
          },
          (x, _) => one_more(x),
        ),
      ]
    Below =>
      [
        @m.each(
          knell,
          within=knell.f.rope,
          of=e => e.id(),
          where_=(x, _) => self.among.of_knell(knell, x),
          (x, _) => one_more(x),
        ),
      ]
    Calls =>
      [
        @m.at(rope, _ => @m.own_row(), (r, _) => {
          @m.always(
            call_pen.births(_ => {
              [call.f.rope.from(r.id()), call.f.state.born(Asked)]
            }),
          )
        }),
      ]
    Quits =>
      [
        @m.at(patron, e => @m.by_id(e[rope.f.owner]), (p, _) => {
          patron_pen.in_turn(goes(patron_pen, p, patron.f.state, Done))
        }),
      ]
  }
}

///|
fn[V] bell_goes(b : @m.Host[Bell, V], to : PrintState) -> @m.Cases[Bell, V] {
  @m.always(
    bell_pen.apply(
      b.moves(bell.f.state, from=[Asked, Unclear], to~, or_refuse=over),
    ),
  )
}

///|
/// Another system does what a bell asks for. What is done to the many hangs on what becomes of the bell.
fn Peal::ringer(self : Peal) -> @m.Process[Bell, Receipt] {
  bell_pen.process(
    "Ringer",
    state=b => b.state,
    starts=[Asked],
    sends=b => [b[bell.f.total].sent("total")],
    retry=@m.retry(times=5, within=@m.minutes(10)),
    receipt=c => { link: c.col("link", @m.text(least=1, most=200)), },
    completed=(_, b, _) => bell_goes(b, Printed),
    failed=(b, _) => bell_goes(b, Failed),
    unknown=Unclear,
    look_up=@m.look_up_every(@m.minutes(5)),
    turned=if self.by is TakenBack {
      @m.turned_does(completed=(_, b, _) => {
        goes(bell_pen, b, bell.f.after, Done)
      })
    } else {
      @m.turned_only_recorded(why="somebody looks after the ringer")
    },
  )
}

///|
let bell_tolls : @m.Timer[Bell] = @m.timer(
  "BellTolls",
  of=bell,
  at=b => b.due,
  while_=b => b[bell.f.state].among([Unclear]),
)

///|
/// `knell`: whose moment it is.
fn Peal::knell_fades(self : Peal, knell : @m.Entity[Knell]) -> @m.Timer[Knell] {
  @m.timer("KnellFades", of=knell, at=x => x.due, while_=x => {
    let level = match self.waits {
      One => x[knell.f.rope.then(rope.f.level)]
      Two => x[knell.f.rope.then(rope.f.beam).then(beam.f.level)]
      _ => x[knell.f.k]
    }
    level.at_least(@m.lit(0L)) & x[knell.f.state].among([Open])
  })
}

///|
/// Everything that can hang on a row, whichever of it there is.
fn Peal::parts(self : Peal, pen : @m.Pen[Knell]) -> Array[@m.Part] {
  let knell = pen.entity()
  let out = [
    bell.part(),
    beam.part(),
    patron.part(),
    rope.part(),
    knell.part(),
    call.part(),
    crier.part(),
    self.ringer().part(),
    hangs(pen).part(),
    tolls.part(),
    leaves.part(),
    @m.unfinished_goes_to(@m.system).part(),
  ]
  if self.by is Moment {
    out.push(bell_tolls.part())
  }
  if !(self.waits is Not) {
    out.push(self.knell_fades(knell).part())
  }
  out
}

///|
fn Peal::module_(self : Peal, pen : @m.Pen[Knell]) -> @m.Module {
  let knell = pen.entity()
  @m.module_("peal", self.parts(pen), wires=w => {
    w.compute(knell.f.seen, @m.lookup(knell.f.rope.then(rope.f.level)))
    w.compute(
      bell.f.total,
      @m.count(knell, by=knell.f.bell, where_=x => {
        if self.told {
          x[knell.f.state].among([Open])
        } else {
          @m.lit(true)
        }
      }),
    )
    w.compute(
      rope.f.last,
      @m.latest(knell, by=knell.f.rope, value=x => x[knell.f.n], order=x => {
        x[knell.f.k]
      }),
    )
    let rings_it = () => self.rings(pen, e => e.id(), e => e.id())
    match self.by {
      Report => ()
      Moment =>
        w.on(bell_tolls.due(), [
          @m.at(bell, _ => @m.own_row(), (b, _) => bell_goes(b, Printed)),
          self.rings(pen, e => e.row(), e => e.row()),
        ])
      Answer => w.on(bell.f.state.enters(Printed), [rings_it()])
      Refusal => w.on(bell.f.state.enters(Failed), [rings_it()])
      TakenBack => w.on(bell.f.after.enters(Done), [rings_it()])
    }
    if !(self.waits is Not) {
      w.on(self.knell_fades(knell).due(), [
        @m.at(knell, _ => @m.own_row(), (x, _) => {
          goes(pen, x, knell.f.state, Ended)
        }),
      ])
    }
    w.when_asked(leaves, (i, _) => {
      [
        @m.at(
          patron,
          e => @m.by_id(e[i.patron], missing=@m.refuse(not_found)),
          (x, _) => goes(patron_pen, x, patron.f.state, Done),
        ),
      ]
    })
    w.when_asked(tolls, (i, _) => {
      if self.by is Report {
        [self.rings(pen, e => e[i.bell], e => e[i.bell], missing=not_found)]
      } else {
        []
      }
    })
    let steps = self.pulled(pen)
    if !steps.is_empty() {
      w.on(rope.f.state.enters(Done), steps)
    }
    if !(self.door is Not) {
      // Never shut; whether it is has to be told of every rope a knell comes to.
      w.on(rope.f.state.enters(Ended), [
        @m.each(
          knell,
          within=knell.f.rope,
          of=e => e.id(),
          where_=(x, _) => x[knell.f.state].among([Open]),
          door=@m.closed(
            (r, _) => {
              let level = match self.door {
                Two => r[rope.f.beam.then(beam.f.level)]
                _ => r[rope.f.level]
              }
              level.at_least(@m.lit(9L)) | r[rope.f.state].among([Ended])
            },
            or_refuse=over,
          ),
          (x, _) => goes(pen, x, knell.f.state, Ended),
        ),
      ])
    }
  })
}

///|
/// All there are.
fn all_peals() -> Array[Peal] {
  let out = []
  for by in [Struck::Report, Moment, Answer, Refusal, TakenBack] {
    for
      does_to in [
        DoesTo::Changes,
        Enters,
        Removes,
        Points,
        Makes,
        Sure,
        Below,
        Calls,
        Quits,
      ] {
      for among in [Up::Not, Own, One, Two] {
        // Only where a rule goes through the knells.
        guard among is Not || !(does_to is (Makes | Sure | Calls | Quits)) else {
          continue
        }
        for door in [Up::Not, One, Two] {
          for waits in [Up::Not, Own, One, Two] {
            for check in [false, true] {
              for body in [Of::Nobody, Somebody, Gone] {
                // Nobody leaves twice.
                guard !(does_to is Quits && body is Gone) else { continue }
                for told in [false, true] {
                  out.push({
                    by,
                    does_to,
                    among,
                    door,
                    waits,
                    check,
                    body,
                    told,
                  })
                }
              }
            }
          }
        }
      }
    }
  }
  out
}

///|
/// How much hangs on the rows beside what is done to them.
fn Peal::weight(self : Peal) -> Int32 {
  [
    !(self.among is Not),
    !(self.door is Not),
    !(self.waits is Not),
    self.check,
    !(self.body is Nobody),
    self.told,
  ]
  .iter()
  .filter(on => on)
  .count()
}

///|
/// What it sends when it is about so many rows.
async fn Peal::sends(
  self : Peal,
  under : &@driver.DatabaseDriver,
  amounts : Array[Int32],
) -> Array[(Int32, Array[Sent])] {
  let pen = self.knells()
  let yard = Yard::open(under, self.module_(pen), [
    at_once(crier),
    self
    .ringer()
    .handled_by(
      fn(_) {
        if self.by is Answer {
          Completed([printer.f.link.to("at the counter")])
        } else {
          Failed(code="broken", message="")
        }
      },
      look_up=fn(_) { Accepted },
    ),
  ])
  let system = yard.door.system("the yard")
  let hangs = hangs(pen)
  let out = []
  for many in amounts {
    let asks = self.by is (Answer | Refusal | TakenBack)
    let born = yard.does(hangs, system, [
        hangs.f.many.to(many.to_int64()),
        hangs.f.state.to(if asks { Asked } else { Unclear }),
        hangs.f.due.to(
          if self.by is Moment {
            Some(@m.at_ms(1_750_000_000_000L))
          } else {
            None
          },
        ),
      ]).born
    let of = (entity : String) => {
      born.iter().filter(r => r.entity == entity).map(r => r.id).collect()
    }
    if self.body is Gone {
      for id in of("Patron") {
        ignore(
          yard.does(leaves, system, [leaves.f.patron.to(@m.Id::parse(id))]),
        )
      }
    }
    let halt = @run.Halt::new()
    let by = yard.door.system("another system").plan(yard.cap)
    if self.by is TakenBack {
      ignore(yard.worker.deliver_round(halt))
    }
    out.push(
      (
        many,
        yard.watched.during(() => {
          match self.by {
            Report => {
              let heard = @outside.receive(
                yard.engine,
                Reported(
                  interaction=tolls.name,
                  by~,
                  cells=tolls.payload(
                    [tolls.f.bell.to(@m.Id::parse(of("Bell")[0]))],
                    yard.cap,
                  ),
                ),
              )
              assert_true(heard is Done(_), msg=@debug.to_string(heard))
            }
            Moment =>
              assert_true(yard.worker.due_round(halt).did == 1, msg="no moment")
            Answer | Refusal =>
              assert_true(
                yard.worker.deliver_round(halt).did == 1,
                msg="no answer",
              )
            TakenBack => {
              let key = yard.watched.under.query(
                "SELECT \"their_key\" FROM \"_Received_\" WHERE \"host_id\" = '\{of("Bell")[0]}'",
                [],
              )
              guard key is [row] && row.get_at(0) is Some(Text(key)) else {
                fail("nothing was answered")
              }
              let heard = @outside.receive(
                yard.engine,
                Answered(
                  process="Ringer",
                  by~,
                  key~,
                  Completed({ "link": Text("after all") }),
                ),
              )
              assert_true(heard is Done(_), msg=@debug.to_string(heard))
            }
          }
        }),
      ),
    )
    // What was asked for goes out before the next.
    yard.all_printed()
  }
  out
}

///|
/// `AXIOM_PEALS`: `n/m`, every m-th of all there are from the n-th on; otherwise those where no more than one
/// thing hangs on the rows.
async test "whatever comes from outside, it takes as many statements for one row as for twelve" {
  let all = all_peals()
  let part = @env.get_env_var("AXIOM_PEALS")
  let some = match part {
    Some(part) => {
      guard part.split("/").to_array() is [n, m] else { fail("n/m") }
      let (n, m) = (@string.parse_int(n), @string.parse_int(m))
      n.until(all.length(), step=m).map(i => all[i]).collect()
    }
    None => all.filter(one => one.weight() <= 1)
  }
  let uneven = []
  let goes = async fn(
    one : Peal,
    under : &@driver.DatabaseDriver,
    amounts : Array[Int32],
  ) {
    let sent = one.sends(under, amounts) catch {
      @run.Stop::Refused(why, at~, ..) =>
        fail("\{@debug.to_string(one)}: \{why.code} \{at}")
      @run.Stop::Broken(why) => fail("\{@debug.to_string(one)}: \{why}")
      error => fail("\{@debug.to_string(one)}: \{error}")
    }
    under.close()
    if told_apart(sent) is Some(why) {
      uneven.push(
        "\{@debug.to_string(under.dialect())} \{@debug.to_string(one)} \{why}",
      )
    }
  }
  for one in some {
    goes(one, @driver.SqliteDriver::open_memory(), [1, 4, 12])
  }
  // Each on a database of its own, which takes long there: one of so many.
  let step = match @env.get_env_var("AXIOM_PEALS_ON_POSTGRES") {
    Some(step) => @string.parse_int(step)
    None => 13
  }
  for i in (0).until(some.length(), step~) {
    @bench.on_postgres("counted", async fn(url) {
      goes(some[i], @driver.PostgresDriver::open(url, max_connections=4), [
        1, 12,
      ])
    })
  }
  if part is Some(_) {
    println(
      "PEALS \{some.length()} of \{all.length()}, uneven \{uneven.length()}",
    )
    for one in uneven {
      println("UNEVEN \{one}")
    }
  }
  assert_true(
    uneven.is_empty(),
    msg="\{uneven.length()} of \{some.length()}:\n\{uneven[:uneven.length().min(5)].to_owned().join("\n")}",
  )
}

///|
/// The statements of which there is one more for every few of so many further rows. The smallest part is two
/// hundred rows, and several places may send what looks the same here.
fn one_by_one(
  few : Array[Sent],
  many : Array[Sent],
  further : Int32,
) -> String? {
  let count = (all : Array[Sent]) => {
    let out : Map[String, Int32] = Map([])
    for one in all {
      // However many values are listed in it, it is the same statement.
      let sql = one.sql
        .split("(")
        .map(part => {
          match part.find(")") {
            Some(end) => part[end:].to_owned()
            None => part.to_owned()
          }
        })
      let sql = sql.join("()").split(", ()").join("")
      out[sql] = out.get(sql).unwrap_or(0) + 1
    }
    out
  }
  let had = count(few)
  let out = []
  for sql, n in count(many) {
    let more = n - had.get(sql).unwrap_or(0)
    if more * 20 > further {
      let short = if sql.length() > 200 { sql[:200].to_owned() } else { sql }
      out.push("\{more} x \{short}")
    }
  }
  if out.is_empty() {
    None
  } else {
    Some(out.join(" | "))
  }
}

///|
/// As many at once as a statement has room for, and no fewer because there are more. `AXIOM_PEALS`: as above.
async test "whatever comes from outside, very many rows are dealt with in parts" {
  let all = all_peals()
  let some = match @env.get_env_var("AXIOM_PEALS") {
    Some(part) => {
      guard part.split("/").to_array() is [n, m] else { fail("n/m") }
      let (n, m) = (@string.parse_int(n), @string.parse_int(m))
      n.until(all.length(), step=m * 20).map(i => all[i]).collect()
    }
    None =>
      all.filter(one => {
        (one.by is Moment && one.weight() == 0) ||
        (
          one.weight() == 6 &&
          one.among is Two &&
          one.door is Two &&
          one.waits is Two &&
          one.body is Somebody &&
          one.by is Report
        )
      })
  }
  let wrong = []
  let goes = async fn(one : Peal, under : &@driver.DatabaseDriver) {
    let sent = one.sends(under, [300, 900]) catch {
      error => fail("\{@debug.to_string(one)}: \{error}")
    }
    under.close()
    if one_by_one(sent[0].1, sent[1].1, 600) is Some(why) {
      wrong.push(
        "\{@debug.to_string(under.dialect())} \{@debug.to_string(one)} \{why}",
      )
    }
  }
  for one in some {
    goes(one, @driver.SqliteDriver::open_memory())
    @bench.on_postgres("counted", async fn(url) {
      goes(one, @driver.PostgresDriver::open(url, max_connections=4))
    })
  }
  assert_true(wrong.is_empty(), msg="\{wrong.length()}:\n\{wrong.join("\n")}")
}
