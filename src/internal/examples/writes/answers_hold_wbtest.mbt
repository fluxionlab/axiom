// What the other side answers with is held to all that is declared of it: the checks that come with a
// group and those of a record. An answer that does not hold writes nothing, by whichever way it comes, and
// somebody is told of it.

///|
struct Weighed {
  grams : @m.Field[Weighed, Int64, @m.Fixed]
}

///|
let no_weight : @m.Refusal = @m.refusal("no_weight", status=422)

///|
let weighed : @m.Group[Weighed] = @m.group(
  "Weighed",
  c => { grams: c.col("grams", @m.int), },
  checks=w => {
    [@m.check(h => h[w.grams].at_least(@m.lit(1)), or_refuse=no_weight)]
  },
)

///|
struct Stop {
  from : @m.Field[Stop, Int64, @m.Told]
  to : @m.Field[Stop, Int64, @m.Told]
}

///|
let backwards : @m.Refusal = @m.refusal("backwards", status=422)

///|
let too_far : @m.Refusal = @m.refusal("too_far", status=422)

///|
/// The second goes by the time as well, though that never lets anything through: of an answer it is asked
/// all the same.
let stop_ : @m.Record[Stop] = @m.record(
  @m.anyone,
  i => { from: i.arg("from", @m.int), to: i.arg("to", @m.int), },
  checks=s => {
    [
      @m.check(x => x[s.from].less(x[s.to]), or_refuse=backwards),
      @m.check(
        x => x[s.to].at_most(@m.lit(100)) | x.now().less(x.now()),
        or_refuse=too_far,
      ),
    ]
  },
)

///|
struct Barrel {
  state : @m.Field[Barrel, RefundState, @m.Staged]
  grams : @m.Field[Barrel, Int64, @m.Mutable]
  mark : @m.Field[Barrel, String, @m.Mutable]
}

///|
let barrel : @m.Entity[Barrel] = @m.entity(@m.name("Barrel"), c => {
  state: c.state("state", all=[Asking, Unclear, Sent, Refused], born=[Asking]),
  grams: c.mutable("grams", @m.int),
  mark: c.mutable("mark", @m.text(least=0, most=200)),
})

///|
struct Post {
  barrels : @m.Appends[Post, Barrel]
}

///|
let post : @m.Interaction[Post, Unit, @m.System] = @m.interaction(
  "Post",
  who=@m.system,
  outcome=@m.done(),
  i => { barrels: i.appends(barrel), },
  decide=(_, _, i) => {
    [
      i.barrels.row([
        barrel.f.state.born(Asking),
        barrel.f.grams.to(0L),
        barrel.f.mark.to(""),
      ]),
    ]
  },
  does=(_, _) => [],
)

///|
struct CallBack {
  barrel : @m.Field[CallBack, @m.Id[Barrel], @m.Told]
}

///|
let call_back : @m.Interaction[CallBack, Unit, @m.System] = @m.interaction(
  "CallBack",
  who=@m.system,
  outcome=@m.done(),
  i => { barrel: i.arg_id("barrel_id", barrel.name, @m.anyones()), },
  does=(i, _) => {
    [
      @m.at(barrel, e => @m.by_id(e[i.barrel], missing=@m.refuse(moved_on)), (
        p,
        _,
      ) => {
        @m.always(
          @m.apply(
            p.moves(
              barrel.f.state,
              from=[Asking, Unclear],
              to=Refused,
              or_refuse=moved_on,
            ),
          ),
        )
      }),
    ]
  },
)

///|
struct Carried {
  load : @m.Placed[Carried, Weighed, @m.Fixed]
  stops : @m.Field[Carried, Array[@m.Args[Stop]], @m.Fixed]
  mark : @m.Field[Carried, String, @m.Fixed]
}

///|
/// What is written of an answer that comes when the row has gone on, or against one that was done.
fn weighs(p : Carried) -> Array[@m.Step[@m.Answer[Barrel, Carried]]] {
  [
    @m.at(barrel, _ => @m.own_row(), (r, e) => {
      @m.always(
        @m.apply(r.set(barrel.f.grams, e.answer(p.load.col(weighed.f.grams))), more=[
          r.set(barrel.f.mark, e.answer(p.mark)),
        ]),
      )
    }),
  ]
}

///|
/// `late` may be left out: nobody has said then what becomes of an answer that comes when the row has gone on.
fn carries(late? : @m.Late[Barrel, Carried]) -> @m.Process[Barrel, Carried] {
  @m.process(
    "Carry",
    of=barrel,
    state=p => p.state,
    starts=[Asking],
    sends=_ => [],
    retry=@m.retry(times=5, within=@m.minutes(10)),
    receipt=c => {
      load: c.group("load", weighed),
      stops: c.col("stops", @m.list(stop_.ty)),
      mark: c.col("mark", @m.text(least=1, most=5)),
    },
    completed=p => {
      [
        @m.at(barrel, _ => @m.own_row(), (r, e) => {
          @m.always(
            @m.apply(
              r.moves(
                barrel.f.state,
                from=[Asking, Unclear],
                to=Sent,
                or_refuse=moved_on,
              ),
              more=[
                r.set(barrel.f.grams, e.answer(p.load.col(weighed.f.grams))),
                r.set(barrel.f.mark, e.answer(p.mark)),
              ],
            ),
          )
        }),
      ]
    },
    failed=[
      @m.at(barrel, _ => @m.own_row(), (r, _) => {
        @m.always(
          @m.apply(
            r.moves(
              barrel.f.state,
              from=[Asking, Unclear],
              to=Refused,
              or_refuse=moved_on,
            ),
          ),
        )
      }),
    ],
    unknown=Unclear,
    look_up=@m.look_up_every(@m.minutes(5)),
    turned=@m.turned_does(completed=weighs, failed=[]),
    late?,
  )
}

///|
let carry : @m.Process[Barrel, Carried] = carries(
  late=@m.late_does(completed=weighs, failed=[]),
)

///|
let carry_unsaid : @m.Process[Barrel, Carried] = carries()

///|
fn carriers(by : @m.Process[Barrel, Carried]) -> Array[@m.Module] {
  [
    @m.module_("carriers", [
      barrel.part(),
      post.part(),
      call_back.part(),
      by.part(),
      @m.unfinished_goes_to(@m.system).part(),
    ]),
  ]
}

///|
fn carried(grams~ : Int64 = 5L, to~ : Int64 = 2L) -> @m.Reply[Carried] {
  Completed([
    carry.f.load.col(weighed.f.grams).to(grams),
    carry.f.stops.to([
      stop_.of([stop_.f.from.to(0L), stop_.f.to.to(1L)]),
      stop_.of([stop_.f.from.to(1L), stop_.f.to.to(to)]),
    ]),
    carry.f.mark.to("ok"),
  ])
}

///|
/// Everything one of these can be that is wrong, and what is told of it.
let wrong_answers : Array[(@m.Reply[Carried], String)] = [
  (carried(grams=-5L), "no_weight"),
  (carried(to=0L), "backwards"),
  (carried(to=101L), "too_far"),
]

///|
async fn posted(t : @trial.Trial) -> @m.Id[Barrel] {
  t.app().dispatch(post, by=t.door().system("the shop"), []).born(barrel)[0]
}

///|
/// The state, the weight and the mark of it.
async fn stands(
  t : @trial.Trial,
  id : @m.Id[Barrel],
) -> (String, Int64, String) {
  let row = t.row(barrel, id).unwrap()
  (
    @m.Choice::text(row[barrel.f.state]),
    row[barrel.f.grams],
    row[barrel.f.mark],
  )
}

///|
async fn left_over(t : @trial.Trial) -> Array[@app.Leftover] {
  t.app().unfinished(by=t.door().system("the shop"))
}

///|
async fn on_carriers(
  name : String,
  run : async (@trial.Trial) -> Unit,
  by~ : @m.Process[Barrel, Carried] = carry,
) -> Unit {
  let on = async fn(store : @app.Store) {
    let t = @trial.Trial::open(carriers(by), store~, starts_at=start)
    run(t)
    t.close()
  }
  on(@app.sqlite(":memory:"))
  @bench.on_postgres(name, async fn(url) { on(@app.postgres(url)) })
}

///|
async test "an answer in which a check does not hold writes nothing and is left for somebody" {
  on_carriers("answers_hold", async fn(t) {
    for one in wrong_answers {
      let (answer, why) = one
      let id = posted(t)
      assert_eq(said_by(() => t.answers(carry, id, answer)), why)
      assert_eq(stands(t, id), ("asking", 0L, ""))
      guard left_over(t) is [left] else { fail("nobody would know") }
      assert_eq((left.at, left.why), ("Carry", why))
      // It is no better the second time.
      let system = t.door().system("the shop")
      assert_eq(said_by(() => t.app().try_again(by=system, left)), why)
      assert_eq(stands(t, id), ("asking", 0L, ""))
      t.app().close_leftover(by=system, left_over(t)[0], why="settled")
    }
    let id = posted(t)
    t.answers(carry, id, carried())
    assert_eq(stands(t, id), ("sent", 5L, "ok"))
    assert_true(left_over(t) is [])
  })
}

///|
async test "an answer that comes when the row has gone on, and nobody has said what for, is left for somebody" {
  on_carriers(by=carry_unsaid, "answers_unsaid", async fn(t) {
    let system = t.door().system("the shop")
    let answers : Array[@m.Reply[Carried]] = [
      carried(),
      Failed(code="full", message=""),
    ]
    for answer in answers {
      let id = posted(t)
      ignore(
        t.app().dispatch(call_back, by=system, [call_back.f.barrel.to(id)]),
      )
      t.answers(carry_unsaid, id, answer)
      assert_eq(stands(t, id), ("refused", 0L, ""))
      guard left_over(t) is [left] else { fail("nobody would know") }
      assert_eq((left.at, left.why), ("Carry", "nowhere"))
      t.app().close_leftover(by=system, left, why="settled")
    }
    assert_true(left_over(t) is [])
  })
}

///|
async test "an answer that comes late, or against another, is held to the same" {
  on_carriers("answers_hold_late", async fn(t) {
    let system = t.door().system("the shop")
    for one in wrong_answers {
      let (answer, why) = one
      let late = posted(t)
      ignore(
        t.app().dispatch(call_back, by=system, [call_back.f.barrel.to(late)]),
      )
      assert_eq(said_by(() => t.answers(carry, late, answer)), why)
      assert_eq(stands(t, late), ("refused", 0L, ""))
      let turned = posted(t)
      t.answers(carry, turned, Failed(code="full", message=""))
      assert_eq(said_by(() => t.answers(carry, turned, answer)), why)
      assert_eq(stands(t, turned), ("refused", 0L, ""))
    }
    assert_eq(left_over(t).length(), 2 * wrong_answers.length())
    let late = posted(t)
    ignore(
      t.app().dispatch(call_back, by=system, [call_back.f.barrel.to(late)]),
    )
    t.answers(carry, late, carried())
    assert_eq(stands(t, late), ("refused", 5L, "ok"))
  })
}

///|
/// With the loops of an application in service, whose clock is put forward by hand.
async fn handled(store : @app.Store) -> Unit {
  let now = Ref(start)
  let (app, door) = @app.App::open(carriers(carry), store~, clock=() => now.val)
  let system = door.system("the shop")
  for one in wrong_answers {
    let (answer, why) = one
    for asked_after in [false, true] {
      let sent = Ref(false)
      let handler = carry.handled_by(
        fn(_) {
          sent.val = true
          if asked_after {
            Accepted
          } else {
            answer
          }
        },
        look_up=fn(_) { answer },
      )
      ignore(app.dispatch(post, by=system, []))
      let halt = @app.Halt::new()
      @async.with_task_group(async fn(group) {
        group.spawn_bg(() => {
          app.run_loops(name="carrier", handlers=[handler], halt~)
        })
        defer halt.ask()
        // It takes some forty turns. How long a turn takes is up to what else this process has to do.
        let mut turns = 0
        while app.unfinished(by=system) is [] {
          turns += 1
          assert_true(turns <= 400, msg="\{why}: it is not left to anybody")
          if sent.val {
            now.val = now.val.plus(@m.minutes(1))
          }
          @async.sleep(50)
        }
      })
      guard app.unfinished(by=system) is [left] else { fail("told twice") }
      assert_eq(left.why, why)
      let driver = app.engine(@kernel.Cap::mint()).env.driver
      assert_eq(
        driver
        .query(
          "SELECT 1 FROM \{@names.table("Barrel")} WHERE \{@names.column("grams")} <> 0 OR \{@names.column("state")} = 'sent'",
          [],
        )
        .length(),
        0,
      )
      app.close_leftover(by=system, left, why="settled")
    }
  }
  app.close()
}

///|
async test "sqlite: what a handler comes back with, or finds out, is held to the same" {
  handled(@app.sqlite(":memory:"))
}

///|
async test "postgres: what a handler comes back with, or finds out, is held to the same" {
  @bench.on_postgres("answers_hold_sent", async fn(url) {
    handled(@app.postgres(url))
  })
}
