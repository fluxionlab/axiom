// A check of the payload that reads the row the payload names: it goes by the row as it is held.

///|
struct Token {
  owner : @m.Field[Token, @m.Id[User], @m.Link]
  used : @m.Field[Token, Bool, @m.Mutable]
}

///|
let token_pen : @m.Pen[Token] = @m.pen(@m.name("Token"), c => {
  owner: c.refers("owner_id", user.name),
  used: c.mutable("used", @m.bool),
})

///|
let token : @m.Entity[Token] = token_pen.entity()

///|
let no_token : @m.Refusal = @m.refusal("no_token", status=404)

///|
let used_up : @m.Refusal = @m.refusal("used_up", status=409)

///|
struct UseToken {
  token : @m.Field[UseToken, @m.Id[Token], @m.Found]
  key : @m.Field[UseToken, String, @m.Told]
}

///|
/// He uses his own token, once.
let use_token : @m.Interaction[UseToken, Unit, User] = @m.interaction(
  "UseToken",
  who=me,
  outcome=@m.done(),
  i => {
    token: i.arg_row(
      "token_id",
      token.name,
      whose=@m.mine((p, me) => p[token.f.owner].equals(me.id())),
    ),
    key: i.arg("key", @m.text(least=1, most=20)),
  },
  checks=i => {
    [@m.check(x => x[i.token.then(token.f.used)].negate(), or_refuse=used_up)]
  },
  once=@m.once_per(i => [i.key.col()]),
)

///|
fn use_token_rules(
  i : UseToken,
  _ : @m.Me[UseToken, User],
) -> Array[@m.Step[UseToken]] {
  [uses(e => @m.by_id(e[i.token]))]
}

///|
fn[V] uses(which : (@m.Event[Token, V]) -> @m.Target[Token, V]) -> @m.Step[V] {
  @m.at(token, which, (p, _) => {
    @m.always(token_pen.apply(p.set(token.f.used, @m.lit(true))))
  })
}

///|
struct Listed {
  token : @m.Field[Listed, @m.Id[Token], @m.Found]
}

///|
/// One line of a list, with the same check.
let listed : @m.Record[Listed] = @m.record(
  @m.anyone,
  i => {
    token: i.arg_row(
      "token_id",
      token.name,
      missing=no_token,
      on_its_own="whoever has them, the gate takes them",
    ),
  },
  checks=i => {
    [@m.check(x => x[i.token.then(token.f.used)].negate(), or_refuse=used_up)]
  },
)

///|
struct UseListed {
  lines : @m.Field[UseListed, Array[@m.Args[Listed]], @m.Told]
  first : @m.Field[UseListed, @m.Id[Token], @m.Told]
}

///|
/// The first of those that are listed is used, and none of them may have been used before.
let use_listed : @m.Interaction[UseListed, Unit, @m.System] = @m.interaction(
  "UseListed",
  who=@m.system,
  outcome=@m.done(),
  i => {
    lines: i.arg("lines", @m.list(listed.ty)),
    first: i.arg_id("first_id", token.name, @m.anyones()),
  },
)

///|
fn use_listed_rules(
  i : UseListed,
  _ : @m.Me[UseListed, @m.System],
) -> Array[@m.Step[UseListed]] {
  [uses(e => @m.by_id(e[i.first], missing=@m.refuse(no_token)))]
}

///|
struct UseOne {
  one : @m.Field[UseOne, @m.Id[Token], @m.Found]
  other : @m.Field[UseOne, @m.Id[Token], @m.Found]
}

///|
/// One of two is used, and neither may have been used before. The other is only looked at.
let use_one : @m.Interaction[UseOne, Unit, @m.System] = @m.interaction(
  "UseOne",
  who=@m.system,
  outcome=@m.done(),
  i => {
    let named = (item : String) => {
      i.arg_row(
        item,
        token.name,
        missing=no_token,
        on_its_own="whoever has them, the gate takes them",
      )
    }
    { one: named("one_id"), other: named("other_id"), }
  },
  checks=i => {
    [
      @m.check(x => x[i.one.then(token.f.used)].negate(), or_refuse=used_up),
      @m.check(x => x[i.other.then(token.f.used)].negate(), or_refuse=used_up),
    ]
  },
)

///|
fn use_one_rules(
  i : UseOne,
  _ : @m.Me[UseOne, @m.System],
) -> Array[@m.Step[UseOne]] {
  [uses(e => @m.by_id(e[i.one]))]
}

///|
struct OneToken {
  token : @m.Field[OneToken, @m.Id[Token], @m.Told]
}

///|
/// He says which version of it he has looked at.
let use_seen : @m.Interaction[OneToken, Unit, @m.System] = @m.interaction(
  "UseSeen",
  who=@m.system,
  outcome=@m.done(),
  i => { token: i.arg_id("token_id", token.name, @m.anyones(), seen=true), },
)

///|
fn use_seen_rules(
  i : OneToken,
  _ : @m.Me[OneToken, @m.System],
) -> Array[@m.Step[OneToken]] {
  [uses(e => @m.by_id(e[i.token], missing=@m.refuse(no_token)))]
}

///|
/// The same as a check, asked as what is needed.
let use_needed : @m.Interaction[OneToken, Unit, @m.System] = @m.interaction(
  "UseNeeded",
  who=@m.system,
  outcome=@m.done(),
  i => { token: i.arg_id("token_id", token.name, @m.anyones()), },
  needs=(i, _) => {
    [
      @m.need(
        token,
        e => @m.by_id(e[i.token], missing=@m.refuse(no_token)),
        (p, _) => p[token.f.used].negate(),
        or_refuse=used_up,
      ),
    ]
  },
)

///|
fn use_needed_rules(
  i : OneToken,
  _ : @m.Me[OneToken, @m.System],
) -> Array[@m.Step[OneToken]] {
  [uses(e => @m.by_id(e[i.token]))]
}

///|
struct Versions {
  id : @m.Field[Versions, @m.Id[Token], @m.Shown]
  version : @m.Field[Versions, @m.Version[Token], @m.Shown]
}

///|
let versions : @m.Query[Versions] = @m.query(
  "versions",
  of=token,
  under=[
    @m.grant(
      "token_open",
      of=token,
      to=@m.anyone,
      allows=(_, _) => @m.lit(true),
      shows=p => [p.owner.see()],
    ),
  ],
  at_most=10,
  q => { id: q.id(), version: q.version(), },
)

///|
/// That of the only one there is.
async fn version_now(
  t : @trial.Trial,
  by : @m.By[@m.System],
) -> @m.Version[Token] {
  t.app().ask(versions, by~, []).rows[0][versions.f.version]
}

///|
let tokens : @m.Module = @m.module_(
  "tokens",
  [
    user.part(),
    token.part(),
    use_token.part(),
    use_listed.part(),
    use_one.part(),
    use_seen.part(),
    use_needed.part(),
    versions.part(),
  ],
  wires=w => {
    w.when_asked(use_needed, use_needed_rules)
    w.when_asked(use_seen, use_seen_rules)
    w.when_asked(use_one, use_one_rules)
    w.when_asked(use_listed, use_listed_rules)
    w.when_asked(use_token, use_token_rules)
  },
)

///|
async fn with_tokens(name : String, f : async (@trial.Trial) -> Unit) -> Unit {
  let on = async fn(store : @app.Store) {
    let t = @trial.Trial::open([tokens], store~, starts_at=start)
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
async fn a_token(t : @trial.Trial, owner : @m.Id[User]) -> @m.Id[Token] {
  t.seed(token, [
    @trial.holds(token.f.owner, owner),
    @trial.holds(token.f.used, false),
  ])
}

///|
/// What comes of so many that are done at once, twenty times, each time with rows that are new.
async fn at_once(
  t : @trial.Trial,
  owner : @m.Id[User],
  many : Int32,
  f : async (Array[@m.Id[Token]], Int32) -> Unit,
) -> Map[String, Int32] {
  let said : Map[String, Int32] = Map([])
  for _ in 0..<20 {
    let two = [a_token(t, owner), a_token(t, owner)]
    let all = []
    @async.with_task_group(fn(group) {
      for n in 0..<many {
        group.spawn_bg(async fn() { all.push(code(() => f(two, n))) })
      }
    })
    all.sort()
    let k = all.join(", ")
    said[k] = said.get(k).unwrap_or(0) + 1
  }
  said
}

///|
async test "a check that reads the row it names is asked of the row as it is held: of three at once one goes through" {
  with_tokens("check_at_once", async fn(t) {
    let (ann, by) = a_member(t, "Ann")
    let mut key = 0
    let said = at_once(t, ann, 3, (two, _) => {
      key += 1
      ignore(
        t
        .app()
        .dispatch(use_token, by~, [
          use_token.f.token.to(two[0]),
          use_token.f.key.to("k\{key}"),
        ]),
      )
    })
    assert_eq(said, { "done, used_up, used_up": 20 })
  })
}

///|
async test "a row that is only looked at by a check stays as it was found: of two at once, each using what the other looks at, one goes through" {
  with_tokens("check_crosswise", async fn(t) {
    let (ann, _) = a_member(t, "Ann")
    let gate = t.door().system("the gate")
    let said = at_once(t, ann, 2, (two, n) => {
      ignore(
        t
        .app()
        .dispatch(use_one, by=gate, [
          use_one.f.one.to(two[n]),
          use_one.f.other.to(two[1 - n]),
        ]),
      )
    })
    assert_eq(said, { "done, used_up": 20 })
  })
}

///|
async test "so it is with a check in a record of the payload" {
  with_tokens("check_listed", async fn(t) {
    let (ann, _) = a_member(t, "Ann")
    let gate = t.door().system("the gate")
    let said = at_once(t, ann, 2, (two, n) => {
      ignore(
        t
        .app()
        .dispatch(use_listed, by=gate, [
          use_listed.f.lines.to(
            two.map(one => listed.of([listed.f.token.to(one)])),
          ),
          use_listed.f.first.to(two[n]),
        ]),
      )
    })
    assert_eq(said, { "done, used_up": 20 })
  })
}

///|
async test "a check that reads a row comes after whose it is and after what was done already" {
  with_tokens("check_after", async fn(t) {
    let (ann, by) = a_member(t, "Ann")
    let (_, ben) = a_member(t, "Ben")
    let one = a_token(t, ann)
    let use_it = async fn(by : @m.By[User], key : String) {
      let mut replayed = false
      let how = code(async fn() {
        replayed = t
          .app()
          .dispatch(use_token, by~, [
            use_token.f.token.to(one),
            use_token.f.key.to(key),
          ]).replayed
      })
      if replayed {
        "\{how} before"
      } else {
        how
      }
    }
    assert_eq(use_it(ben, "a"), "not_found")
    assert_eq(use_it(by, "a"), "done")
    assert_eq(use_it(by, "a"), "done before")
    assert_eq(use_it(by, "b"), "used_up")
    // Whoever it does not belong to is not told that it has been used.
    assert_eq(use_it(ben, "a"), "not_found")
  })
}

///|
/// What comes of `f` when another transaction has changed something it wants and has not committed yet:
/// `f` finds it as it was, waits for it, and only then does the other commit.
async fn while_it_changes(
  url : String,
  change : String,
  f : async () -> Unit,
) -> String {
  let other : &@driver.DatabaseDriver = @driver.PostgresDriver::open(
    url,
    max_connections=2,
  )
  let mut said = ""
  @async.with_task_group(async fn(group) {
    let tx = other.begin_transaction(ReadCommitted)
    ignore(tx.execute(change, []))
    group.spawn_bg(async fn() { said = code(f) })
    for _ in 0..<3000 {
      let rows = other.query(
        "SELECT 1 FROM pg_locks l JOIN pg_stat_activity a ON a.pid = l.pid WHERE NOT l.granted AND a.datname = current_database()",
        [],
      )
      if rows is [_, ..] {
        break
      }
      @async.sleep(10)
    } nobreak {
      fail("nobody waits for it")
    }
    other.commit(tx)
  })
  other.close()
  said
}

///|
async test "postgres: what a check has found before it could hold the row does not count" {
  @bench.on_postgres("check_waits", async fn(url) {
    let t = @trial.Trial::open(
      [tokens],
      store=@app.postgres(url),
      starts_at=start,
    )
    let (ann, by) = a_member(t, "Ann")
    let one = a_token(t, ann)
    let said = while_it_changes(url, "UPDATE \"Token\" SET \"used\" = true", () => {
      ignore(
        t
        .app()
        .dispatch(use_token, by~, [
          use_token.f.token.to(one),
          use_token.f.key.to("k"),
        ]),
      )
    })
    t.close()
    assert_eq(said, "used_up")
  })
}

///|
/// What the caller is told, and of which item.
async fn told_where(f : async () -> Unit) -> String {
  try f() catch {
    @m.Refused(code~, about=Some(b), ..) => "\{code}: \{b.field} \{b.rule}"
    @m.Refused(code~, ..) => code
    @app.Broken(what) => "broken: \{what}"
    error => "\{error}"
  } noraise {
    _ => "done"
  }
}

///|
async test "whoever does not say which version he has looked at, where that is asked, is told so and nothing is done" {
  with_tokens("version_untold", async fn(t) {
    let (ann, _) = a_member(t, "Ann")
    let gate = t.door().system("the gate")
    let one = a_token(t, ann)
    let app = t.app()
    let cells = [use_seen.f.token.to(one)]
    assert_eq(
      told_where(() => ignore(app.dispatch(use_seen, by=gate, cells))),
      "bad_value: seen.token_id required",
    )
    // The same within a transaction of the application.
    assert_eq(
      told_where(() => {
        app.transaction(by=gate, within=@m.seconds(5), async fn(tx) {
          ignore(tx.dispatch(use_seen, cells))
        })
      }),
      "bad_value: seen.token_id required",
    )
    guard t.row(token, one) is Some(row) else { fail("no token") }
    assert_false(row[token.f.used])
    assert_eq(
      told_where(() => {
        ignore(
          app.dispatch(use_seen, by=gate, cells, seen=[
            use_seen.f.token.looked_at(version_now(t, gate)),
          ]),
        )
      }),
      "done",
    )
  })
}

///|
async test "a version of an item that asks for none is an error of the application" {
  with_tokens("version_unasked", async fn(t) {
    let (ann, _) = a_member(t, "Ann")
    let gate = t.door().system("the gate")
    let one = a_token(t, ann)
    let said = told_where(() => {
      ignore(
        t
        .app()
        .dispatch(use_needed, by=gate, [use_needed.f.token.to(one)], seen=[
          use_needed.f.token.looked_at(version_now(t, gate)),
        ]),
      )
    })
    assert_eq(said, "broken: UseNeeded.token_id asks for no version (seen=)")
  })
}

///|
async test "postgres: the version he has looked at is compared with that of the row as it is held" {
  @bench.on_postgres("seen_waits", async fn(url) {
    let t = @trial.Trial::open(
      [tokens],
      store=@app.postgres(url),
      starts_at=start,
    )
    let (ann, _) = a_member(t, "Ann")
    let gate = t.door().system("the gate")
    let use_it = async fn(one : @m.Id[Token], version : @m.Version[Token]) {
      ignore(
        t
        .app()
        .dispatch(use_seen, by=gate, [use_seen.f.token.to(one)], seen=[
          use_seen.f.token.looked_at(version),
        ]),
      )
    }
    let one = a_token(t, ann)
    let first = version_now(t, gate)
    let said = while_it_changes(
      url,
      "UPDATE \"Token\" SET \"_version\" = \"_version\" + 1",
      () => use_it(one, first),
    )
    assert_eq(said, "stale_version")
    assert_eq(code(() => use_it(one, version_now(t, gate))), "done")
    t.close()
  })
}

///|
async test "postgres: what is needed is asked of the row as it is held" {
  @bench.on_postgres("need_waits", async fn(url) {
    let t = @trial.Trial::open(
      [tokens],
      store=@app.postgres(url),
      starts_at=start,
    )
    let (ann, _) = a_member(t, "Ann")
    let gate = t.door().system("the gate")
    let one = a_token(t, ann)
    let said = while_it_changes(url, "UPDATE \"Token\" SET \"used\" = true", () => {
      ignore(
        t.app().dispatch(use_needed, by=gate, [use_needed.f.token.to(one)]),
      )
    })
    t.close()
    assert_eq(said, "used_up")
  })
}

///|
struct UseInTime {
  token : @m.Field[UseInTime, @m.Id[Token], @m.Found]
  until : @m.Field[UseInTime, @m.Time, @m.Told]
  key : @m.Field[UseInTime, String, @m.Told]
}

///|
let past_it : @m.Refusal = @m.refusal("past_it", status=409)

///|
let use_in_time : @m.Interaction[UseInTime, Unit, User] = @m.interaction(
  "UseInTime",
  who=me,
  outcome=@m.done(),
  i => {
    token: i.arg_row(
      "token_id",
      token.name,
      whose=@m.mine((p, me) => p[token.f.owner].equals(me.id())),
    ),
    until: i.arg("until", @m.time),
    key: i.arg("key", @m.text(least=1, most=20)),
  },
  checks=i => [@m.check(x => x.now().less(x[i.until]), or_refuse=past_it)],
  once=@m.once_per(i => [i.key.col()]),
)

///|
fn use_in_time_rules(
  i : UseInTime,
  _ : @m.Me[UseInTime, User],
) -> Array[@m.Step[UseInTime]] {
  [uses(e => @m.by_id(e[i.token]))]
}

///|
async test "a check that goes by the time comes after whose it is and after what was done already" {
  let on = async fn(store : @app.Store) {
    let t = @trial.Trial::open(
      [
        @m.module_("in_time", [user.part(), token.part(), use_in_time.part()], wires=w => {
          w.when_asked(use_in_time, use_in_time_rules)
        }),
      ],
      store~,
      starts_at=start,
    )
    let (ann, by) = a_member(t, "Ann")
    let (_, ben) = a_member(t, "Ben")
    let one = a_token(t, ann)
    let until = start.plus(@m.minutes(5L))
    let use_it = async fn(by : @m.By[User], key : String) {
      let mut replayed = false
      let how = code(async fn() {
        replayed = t
          .app()
          .dispatch(use_in_time, by~, [
            use_in_time.f.token.to(one),
            use_in_time.f.until.to(until),
            use_in_time.f.key.to(key),
          ]).replayed
      })
      if replayed {
        "\{how} before"
      } else {
        how
      }
    }
    assert_eq(use_it(by, "a"), "done")
    t.pass(@m.minutes(10L))
    assert_eq(use_it(by, "a"), "done before")
    assert_eq(use_it(by, "b"), "past_it")
    assert_eq(use_it(ben, "c"), "not_found")
    t.close()
  }
  on(@app.sqlite(":memory:"))
  @bench.on_postgres("check_in_time", async fn(url) { on(@app.postgres(url)) })
}

///|
struct Bundle {
  lines : @m.Field[Bundle, Array[@m.Args[Listed]], @m.Told]
  one : @m.Field[Bundle, @m.Args[Listed], @m.Told]
}

///|
let bundle : @m.Record[Bundle] = @m.record(@m.anyone, i => {
  lines: i.arg("lines", @m.list(listed.ty)),
  one: i.arg("one", listed.ty),
})

///|
struct UseBundles {
  bundles : @m.Field[UseBundles, Array[@m.Args[Bundle]], @m.Told]
  first : @m.Field[UseBundles, @m.Id[Token], @m.Told]
}

///|
/// The same check, in a record that lies in a record of a list.
let use_bundles : @m.Interaction[UseBundles, Unit, @m.System] = @m.interaction(
  "UseBundles",
  who=@m.system,
  outcome=@m.done(),
  i => {
    bundles: i.arg("bundles", @m.list(bundle.ty)),
    first: i.arg_id("first_id", token.name, @m.anyones()),
  },
)

///|
fn use_bundles_rules(
  i : UseBundles,
  _ : @m.Me[UseBundles, @m.System],
) -> Array[@m.Step[UseBundles]] {
  [uses(e => @m.by_id(e[i.first], missing=@m.refuse(no_token)))]
}

///|
async test "so it is with a check in a record that lies in another record" {
  let on = async fn(store : @app.Store) {
    let t = @trial.Trial::open(
      [
        @m.module_("bundles", [user.part(), token.part(), use_bundles.part()], wires=w => {
          w.when_asked(use_bundles, use_bundles_rules)
        }),
      ],
      store~,
      starts_at=start,
    )
    let (ann, _) = a_member(t, "Ann")
    let gate = t.door().system("the gate")
    let of = (one : @m.Id[Token]) => listed.of([listed.f.token.to(one)])
    let use_first = async fn(
      in_list : @m.Id[Token],
      alone : @m.Id[Token],
      first : @m.Id[Token],
    ) {
      ignore(
        t
        .app()
        .dispatch(use_bundles, by=gate, [
          use_bundles.f.bundles.to([
            bundle.of([
              bundle.f.lines.to([of(in_list)]),
              bundle.f.one.to(of(alone)),
            ]),
          ]),
          use_bundles.f.first.to(first),
        ]),
      )
    }
    let (a, b, c) = (a_token(t, ann), a_token(t, ann), a_token(t, ann))
    assert_eq(code(() => use_first(a, b, c)), "done")
    assert_eq(code(() => use_first(c, b, a)), "used_up")
    assert_eq(code(() => use_first(b, c, a)), "used_up")
    let nowhere : @m.Id[Token] = @m.Id::parse("nowhere")
    assert_eq(code(() => use_first(nowhere, b, a)), "no_token")
    assert_eq(code(() => use_first(b, nowhere, a)), "no_token")
    // Each uses what the other only looks at, be it in the list or beside it.
    let listed = at_once(t, ann, 2, (two, n) => use_first(two[1 - n], b, two[n]))
    assert_eq(listed, { "done, used_up": 20 })
    let alone = at_once(t, ann, 2, (two, n) => use_first(b, two[1 - n], two[n]))
    assert_eq(alone, { "done, used_up": 20 })
    t.close()
  }
  on(@app.sqlite(":memory:"))
  @bench.on_postgres("check_bundled", async fn(url) { on(@app.postgres(url)) })
}
