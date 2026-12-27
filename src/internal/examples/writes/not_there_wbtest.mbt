// The payload names a row that is not there, or that somebody takes away meanwhile.

///|
struct Stub {
  owner : @m.Field[Stub, @m.Id[User], @m.Link]
  punched : @m.Field[Stub, Bool, @m.Mutable]
}

///|
let stub_pen : @m.Pen[Stub] = @m.pen(@m.name("Stub"), c => {
  owner: c.refers("owner_id", user.name),
  punched: c.mutable("punched", @m.bool),
})

///|
let stub : @m.Entity[Stub] = stub_pen.entity()

///|
let no_stub : @m.Refusal = @m.refusal("no_stub", status=404)

///|
let punched_already : @m.Refusal = @m.refusal("punched_already", status=409)

///|
struct OneStub[K] {
  stub : @m.Field[OneStub[K], @m.Id[Stub], K]
}

///|
/// Anybody's, read through by a check and said what is answered where it is not there.
let punch : @m.Interaction[OneStub[@m.Found], Unit, @m.System] = @m.interaction(
  "Punch",
  who=@m.system,
  outcome=@m.done(),
  i => { stub: i.arg_row("stub_id", stub.name, missing=no_stub), },
  checks=i => {
    [
      @m.check(
        x => x[i.stub.then(stub.f.punched)].negate(),
        or_refuse=punched_already,
      ),
    ]
  },
)

///|
fn punch_rules(
  i : OneStub[@m.Found],
  _ : @m.Me[OneStub[@m.Found], @m.System],
) -> Array[@m.Step[OneStub[@m.Found]]] {
  [punches(e => @m.by_id(e[i.stub]))]
}

///|
/// Anybody's, and nobody says anything of what is answered where it is not there.
let punch_any : @m.Interaction[OneStub[@m.Told], Unit, @m.System] = @m.interaction(
  "PunchAny",
  who=@m.system,
  outcome=@m.done(),
  i => { stub: i.arg_id("stub_id", stub.name, @m.anyones()), },
)

///|
fn punch_any_rules(
  i : OneStub[@m.Told],
  _ : @m.Me[OneStub[@m.Told], @m.System],
) -> Array[@m.Step[OneStub[@m.Told]]] {
  [punches(e => @m.by_id(e[i.stub]))]
}

///|
/// The rule says it.
let punch_said : @m.Interaction[OneStub[@m.Told], Unit, @m.System] = @m.interaction(
  "PunchSaid",
  who=@m.system,
  outcome=@m.done(),
  i => { stub: i.arg_id("stub_id", stub.name, @m.anyones()), },
)

///|
fn punch_said_rules(
  i : OneStub[@m.Told],
  _ : @m.Me[OneStub[@m.Told], @m.System],
) -> Array[@m.Step[OneStub[@m.Told]]] {
  [punches(e => @m.by_id(e[i.stub], missing=@m.refuse(no_stub)))]
}

///|
/// His own.
let punch_own : @m.Interaction[OneStub[@m.Found], Unit, User] = @m.interaction(
  "PunchOwn",
  who=me,
  outcome=@m.done(),
  i => {
    stub: i.arg_row(
      "stub_id",
      stub.name,
      whose=@m.mine((c, me) => c[stub.f.owner].equals(me.id())),
    ),
  },
  checks=i => {
    [
      @m.check(
        x => x[i.stub.then(stub.f.punched)].negate(),
        or_refuse=punched_already,
      ),
    ]
  },
)

///|
fn punch_own_rules(
  i : OneStub[@m.Found],
  _ : @m.Me[OneStub[@m.Found], User],
) -> Array[@m.Step[OneStub[@m.Found]]] {
  [punches(e => @m.by_id(e[i.stub]))]
}

///|
let one_stub : @m.Record[OneStub[@m.Found]] = @m.record(@m.anyone, i => {
  stub: i.arg_row(
    "stub_id",
    stub.name,
    missing=no_stub,
    on_its_own="whoever has them",
  ),
})

///|
struct Stubs {
  stubs : @m.Field[Stubs, Array[@m.Args[OneStub[@m.Found]]], @m.Told]
}

///|
/// Several, and nothing is done with them.
let look_at : @m.Interaction[Stubs, Unit, @m.System] = @m.interaction(
  "LookAt",
  who=@m.system,
  outcome=@m.done(),
  i => { stubs: i.arg("stubs", @m.list(one_stub.ty), only_noted=true), },
)

///|
struct MaybeStub {
  stub : @m.Field[MaybeStub, @m.Id[Stub]?, @m.Told]
}

///|
/// It need not be given.
let punch_maybe : @m.Interaction[MaybeStub, Unit, @m.System] = @m.interaction(
  "PunchMaybe",
  who=@m.system,
  outcome=@m.done(),
  i => { stub: i.arg_id_opt("stub_id", stub.name, @m.anyones()), },
)

///|
fn punch_maybe_rules(
  i : MaybeStub,
  _ : @m.Me[MaybeStub, @m.System],
) -> Array[@m.Step[MaybeStub]] {
  [punches(e => @m.by_maybe(e[i.stub], none=@m.skip(why="none is given")))]
}

///|
let take_away : @m.Interaction[OneStub[@m.Told], Unit, @m.System] = @m.interaction(
  "TakeAway",
  who=@m.system,
  outcome=@m.done(),
  i => { stub: i.arg_id("stub_id", stub.name, @m.anyones()), },
)

///|
fn take_away_rules(
  i : OneStub[@m.Told],
  _ : @m.Me[OneStub[@m.Told], @m.System],
) -> Array[@m.Step[OneStub[@m.Told]]] {
  [
    @m.at(stub, e => @m.by_id(e[i.stub], missing=@m.refuse(no_stub)), (c, _) => {
      @m.always(stub_pen.apply(c.remove()))
    }),
  ]
}

///|
fn[V] punches(which : (@m.Event[Stub, V]) -> @m.Target[Stub, V]) -> @m.Step[V] {
  @m.at(stub, which, (c, _) => {
    @m.always(stub_pen.apply(c.set(stub.f.punched, @m.lit(true))))
  })
}

///|
let stubs_ : @m.Module = @m.module_(
  "stubs",
  [
    user.part(),
    stub.part(),
    punch.part(),
    punch_any.part(),
    punch_said.part(),
    punch_own.part(),
    look_at.part(),
    punch_maybe.part(),
    take_away.part(),
  ],
  wires=w => {
    w.when_asked(take_away, take_away_rules)
    w.when_asked(punch_maybe, punch_maybe_rules)
    w.when_asked(punch_own, punch_own_rules)
    w.when_asked(punch_said, punch_said_rules)
    w.when_asked(punch_any, punch_any_rules)
    w.when_asked(punch, punch_rules)
  },
)

///|
async fn with_stubs(name : String, f : async (@trial.Trial) -> Unit) -> Unit {
  let on = async fn(store : @app.Store) {
    let t = @trial.Trial::open([stubs_], store~, starts_at=start)
    f(t)
    t.close()
  }
  on(@app.sqlite(":memory:")) catch {
    error => fail("on SQLite: \{told_of(error)}")
  }
  @bench.on_postgres(name, async fn(url) { on(@app.postgres(url)) }) catch {
    error => fail("on PostgreSQL: \{told_of(error)}")
  }
}

///|
async fn a_stub(t : @trial.Trial, owner : @m.Id[User]) -> @m.Id[Stub] {
  t.seed(stub, [
    @trial.holds(stub.f.owner, owner),
    @trial.holds(stub.f.punched, false),
  ])
}

///|
/// All the caller is told, and not the code alone.
async fn all_told(f : async () -> Unit) -> String {
  f() catch {
    error => return @debug.to_string(error)
  }
  "done"
}

///|
async test "anybody's row that is not there has the answer that was given for it" {
  with_stubs("not_there", async fn(t) {
    let (ann, _) = a_member(t, "Ann")
    let gate = t.door().system("the gate")
    let one = a_stub(t, ann)
    let none : @m.Id[Stub] = @m.Id::parse("nowhere")
    let with_ = async fn(
      what : @m.Interaction[OneStub[@m.Found], Unit, @m.System],
      id : @m.Id[Stub],
    ) {
      code(() => ignore(t.app().dispatch(what, by=gate, [what.f.stub.to(id)])))
    }
    assert_eq(with_(punch, none), "no_stub")
    assert_eq(with_(punch, one), "done")
    assert_eq(with_(punch, one), "punched_already")
    // In a record, and of several.
    let look = async fn(ids : Array[@m.Id[Stub]]) {
      code(() => {
        ignore(
          t
          .app()
          .dispatch(look_at, by=gate, [
            look_at.f.stubs.to(
              ids.map(id => one_stub.of([one_stub.f.stub.to(id)])),
            ),
          ]),
        )
      })
    }
    assert_eq(look([]), "done")
    assert_eq(look([one, a_stub(t, ann)]), "done")
    assert_eq(look([one, none]), "no_stub")
  })
}

///|
async test "where nobody says what is answered it is not_found, and where a rule says it, that" {
  with_stubs("nothing_said", async fn(t) {
    let (ann, _) = a_member(t, "Ann")
    let gate = t.door().system("the gate")
    let none : @m.Id[Stub] = @m.Id::parse("nowhere")
    let with_ = async fn(
      what : @m.Interaction[OneStub[@m.Told], Unit, @m.System],
      id : @m.Id[Stub],
    ) {
      code(() => ignore(t.app().dispatch(what, by=gate, [what.f.stub.to(id)])))
    }
    assert_eq(with_(punch_any, none), "not_found")
    assert_eq(with_(punch_any, a_stub(t, ann)), "done")
    assert_eq(with_(punch_said, none), "no_stub")
    let maybe = async fn(id : @m.Id[Stub]?) {
      code(() => {
        ignore(
          t.app().dispatch(punch_maybe, by=gate, [punch_maybe.f.stub.to(id)]),
        )
      })
    }
    assert_eq(maybe(None), "done")
    assert_eq(maybe(Some(none)), "not_found")
  })
}

///|
async test "nobody can tell from the answer whether there is a row that is not his" {
  with_stubs("not_his", async fn(t) {
    let (ann, _) = a_member(t, "Ann")
    let (_, ben) = a_member(t, "Ben")
    let used = a_stub(t, ann)
    let gate = t.door().system("the gate")
    ignore(t.app().dispatch(punch, by=gate, [punch.f.stub.to(used)]))
    let told = []
    for id in [@m.Id::parse("nowhere"), a_stub(t, ann), used] {
      told.push(
        all_told(() => {
          ignore(t.app().dispatch(punch_own, by=ben, [punch_own.f.stub.to(id)]))
        }),
      )
    }
    assert_eq(told, [told[0], told[0], told[0]])
    assert_true(told[0].contains("not_found"))
  })
}

///|
async test "a row that is taken away while it is asked for is there or is not, and nothing goes wrong" {
  with_stubs("taken_away", async fn(t) {
    let (ann, _) = a_member(t, "Ann")
    let gate = t.door().system("the gate")
    for _ in 0..<20 {
      let one = a_stub(t, ann)
      let (used, taken) = (Ref(""), Ref(""))
      @async.with_task_group(fn(group) {
        group.spawn_bg(async fn() {
          taken.val = code(() => {
            ignore(
              t.app().dispatch(take_away, by=gate, [take_away.f.stub.to(one)]),
            )
          })
        })
        group.spawn_bg(async fn() {
          used.val = code(() => {
            ignore(t.app().dispatch(punch, by=gate, [punch.f.stub.to(one)]))
          })
        })
      })
      assert_eq(taken.val, "done")
      assert_true(used.val is ("done" | "no_stub"), msg=used.val)
    }
  })
}

///|
async test "postgres: a row that was there when it was looked for, and is gone once it can be held" {
  @bench.on_postgres("gone_by_then", async fn(url) {
    let t = @trial.Trial::open(
      [stubs_],
      store=@app.postgres(url),
      starts_at=start,
    )
    let (ann, _) = a_member(t, "Ann")
    let gate = t.door().system("the gate")
    let one = a_stub(t, ann)
    let said = while_it_changes(url, "DELETE FROM \"Stub\"", () => {
      ignore(t.app().dispatch(punch, by=gate, [punch.f.stub.to(one)]))
    })
    t.close()
    assert_eq(said, "no_stub")
  })
}
