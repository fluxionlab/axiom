// An answer can tell of rows of ours. One that tells of a row that is not there writes nothing, and somebody is told of
// it, whatever the rules would have done with it.

///|
struct Dock {
  calls : @m.Field[Dock, Int64, @m.Derived]
}

///|
let dock_pen : @m.Pen[Dock] = @m.pen(@m.name("Dock"), c => {
  calls: c.derived("calls", @m.int),
})

///|
let dock : @m.Entity[Dock] = dock_pen.entity()

///|
struct Van {
  state : @m.Field[Van, RefundState, @m.Staged]
}

///|
let van_pen : @m.Pen[Van] = @m.pen(@m.name("Van"), c => {
  state: c.state("state", all=[Asking, Unclear, Sent, Refused], born=[Asking]),
})

///|
let van : @m.Entity[Van] = van_pen.entity()

///|
struct Berth {
  van : @m.Field[Berth, @m.Id[Van], @m.Link]
  dock : @m.Field[Berth, @m.Id[Dock], @m.Link]
}

///|
let berth_pen : @m.Pen[Berth] = @m.pen(@m.name("Berth"), c => {
  van: c.refers("van_id", van.name),
  dock: c.refers("dock_id", dock.name),
})

///|
let berth : @m.Entity[Berth] = berth_pen.entity()

///|
struct Passes {
  dock : @m.Field[Passes, @m.Id[Dock], @m.Told]
}

///|
let passes : @m.Record[Passes] = @m.record(@m.anyone, i => {
  dock: i.arg_id("dock_id", dock.name, @m.anyones()),
})

///|
struct Driven {
  dock : @m.Field[Driven, @m.Id[Dock], @m.Fixed]
  spare : @m.Field[Driven, @m.Id[Dock]?, @m.Fixed]
  passes : @m.Field[Driven, Array[@m.Args[Passes]], @m.Fixed]
}

///|
fn berths(
  p : Driven,
  r : @m.Host[Van, @m.Answer[Van, Driven]],
  e : @m.Event[Van, @m.Answer[Van, Driven]],
) -> @m.Then[Van, @m.Answer[Van, Driven]] {
  berth_pen.births(_ => {
    [berth.f.van.from(r.id()), berth.f.dock.from(e.answer(p.dock))]
  })
}

///|
let drive : @m.Process[Van, Driven] = van_pen.process(
  "Drive",
  state=v => v.state,
  starts=[Asking],
  sends=_ => [],
  retry=@m.retry(times=5, within=@m.minutes(10)),
  receipt=c => {
    dock: c.refers("dock_id", dock.name),
    spare: c.refers_opt("spare_id", dock.name),
    passes: c.col("passes", @m.list(passes.ty)),
  },
  completed=(p, r, e) => {
    @m.always(
      van_pen.apply(
        r.moves(
          van.f.state,
          from=[Asking, Unclear],
          to=Sent,
          or_refuse=moved_on,
        ),
        more=[
          berth_pen.born(_ => {
            [berth.f.van.from(r.id()), berth.f.dock.from(e.answer(p.dock))]
          }),
        ],
      ),
    )
  },
  failed=(r, _) => {
    @m.always(
      van_pen.apply(
        r.moves(
          van.f.state,
          from=[Asking, Unclear],
          to=Refused,
          or_refuse=moved_on,
        ),
      ),
    )
  },
  unknown=Unclear,
  look_up=@m.look_up_every(@m.minutes(5)),
  turned=@m.turned_does(completed=(p, r, e) => @m.always(berths(p, r, e))),
  late=@m.late_does(completed=(p, r, e) => @m.always(berths(p, r, e))),
)

///|
struct SendsVan {
  vans : @m.Appends[SendsVan, Van]
}

///|
let sends_van : @m.Interaction[SendsVan, Unit, @m.System] = @m.interaction(
  "SendsVan",
  who=@m.system,
  outcome=@m.done(),
  i => { vans: i.appends(van), },
  decide=(_, _, i) => [van_pen.row(i.vans, [van.f.state.born(Asking)])],
)

///|
struct ShutsDock {
  dock : @m.Field[ShutsDock, @m.Id[Dock], @m.Told]
}

///|
let shuts_dock : @m.Interaction[ShutsDock, Unit, @m.System] = @m.interaction(
  "ShutsDock",
  who=@m.system,
  outcome=@m.done(),
  i => { dock: i.arg_id("dock_id", dock.name, @m.anyones()), },
)

///|
struct Recalls {
  van : @m.Field[Recalls, @m.Id[Van], @m.Told]
}

///|
let recalls : @m.Interaction[Recalls, Unit, @m.System] = @m.interaction(
  "Recalls",
  who=@m.system,
  outcome=@m.done(),
  i => { van: i.arg_id("van_id", van.name, @m.anyones()), },
)

///|
let docks : Array[@m.Module] = [
  @m.module_(
    "docks",
    [
      dock.part(),
      van.part(),
      berth.part(),
      sends_van.part(),
      shuts_dock.part(),
      recalls.part(),
      drive.part(),
      @m.unfinished_goes_to(@m.system).part(),
    ],
    wires=w => {
      w.compute(dock.f.calls, @m.count(berth, by=berth.f.dock))
      w.when_asked(shuts_dock, (i, _) => {
        [
          @m.at(dock, e => @m.by_id(e[i.dock], missing=@m.refuse(moved_on)), (
            d,
            _,
          ) => @m.always(dock_pen.apply(d.remove()))),
        ]
      })
      w.when_asked(recalls, (i, _) => {
        [
          @m.at(van, e => @m.by_id(e[i.van], missing=@m.refuse(moved_on)), (
            v,
            _,
          ) => {
            @m.always(
              van_pen.apply(
                v.moves(
                  van.f.state,
                  from=[Asking, Unclear],
                  to=Refused,
                  or_refuse=moved_on,
                ),
              ),
            )
          }),
        ]
      })
    },
  ),
]

///|
async fn on_docks(name : String, run : async (@trial.Trial) -> Unit) -> Unit {
  let on = async fn(store : @app.Store) {
    let t = @trial.Trial::open(docks, store~, starts_at=start)
    run(t)
    t.close()
  }
  on(@app.sqlite(":memory:"))
  @bench.on_postgres(name, async fn(url) { on(@app.postgres(url)) })
}

///|
fn drives(
  to : @m.Id[Dock],
  spare? : @m.Id[Dock],
  by~ : Array[@m.Id[Dock]] = [],
) -> @m.Reply[Driven] {
  Completed([
    drive.f.dock.to(to),
    drive.f.spare.to(spare),
    drive.f.passes.to(by.map(d => passes.of([passes.f.dock.to(d)]))),
  ])
}

///|
async test "an answer that tells of a row that is not there writes nothing and is left for somebody" {
  on_docks("answers_refer", async fn(t) {
    let system = t.door().system("the yard")
    let one = t.seed(dock, [])
    let closed = t.seed(dock, [])
    ignore(
      t.app().dispatch(shuts_dock, by=system, [shuts_dock.f.dock.to(closed)]),
    )
    assert_true(t.row(dock, closed) is None)
    let other = t.seed(van, [@trial.holds(van.f.state, Refused)])
    let nowhere : Array[@m.Id[Dock]] = [
      // There never was one, there is none any more, and it is the id of something else.
      @m.Id::parse("01890a5d-ac96-774b-bcce-b302099a8057"),
      closed,
      @m.Id::parse(other.text(@kernel.Cap::mint())),
    ]
    for id in nowhere {
      let answers = [
        drives(id),
        drives(one, spare=id),
        drives(one, by=[one, id]),
      ]
      for answer in answers {
        for way in ["in time", "late", "turned"] {
          let v = t.app().dispatch(sends_van, by=system, []).born(van)[0]
          let stays = match way {
            "late" => {
              ignore(
                t.app().dispatch(recalls, by=system, [recalls.f.van.to(v)]),
              )
              "refused"
            }
            "turned" => {
              t.answers(drive, v, Failed(code="full", message=""))
              "refused"
            }
            _ => "asking"
          }
          assert_eq(said_by(() => t.answers(drive, v, answer)), "not_found")
          assert_eq(@m.Choice::text(t.row(van, v).unwrap()[van.f.state]), stays)
          let all = t.app().unfinished(by=system)
          guard all is [left] else {
            fail("\{way}: left over is \{all.map(l => l.why).join(", ")}")
          }
          assert_eq((left.at, left.why), ("Drive", "not_found"))
          // It is not there the second time either.
          assert_eq(
            said_by(() => t.app().try_again(by=system, left)),
            "not_found",
          )
          for left in t.app().unfinished(by=system) {
            t.app().close_leftover(by=system, left, why="settled")
          }
        }
      }
    }
    assert_eq(t.rows(berth).length(), 0)
    let v = t.app().dispatch(sends_van, by=system, []).born(van)[0]
    t.answers(drive, v, drives(one, spare=one, by=[one]))
    assert_eq(t.row(dock, one).unwrap()[dock.f.calls], 1L)
    assert_true(t.app().unfinished(by=system) is [])
  })
}
