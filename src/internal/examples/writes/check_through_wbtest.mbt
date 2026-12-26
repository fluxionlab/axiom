// A check of the payload that reads the row the payload names: it goes by the row as it is held.

///|
struct Token {
  owner : @m.Field[Token, @m.Id[User], @m.Link]
  used : @m.Field[Token, Bool, @m.Mutable]
}

///|
let token : @m.Entity[Token] = @m.entity(@m.name("Token"), c => {
  owner: c.refers("owner_id", user.name),
  used: c.mutable("used", @m.bool),
})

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
  does=(i, _) => [uses(e => @m.by_id(e[i.token]))],
)

///|
fn[V] uses(which : (@m.Event[Token, V]) -> @m.Target[Token, V]) -> @m.Step[V] {
  @m.at(token, which, (p, _) => {
    @m.always(@m.apply(p.set(token.f.used, @m.lit(true))))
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
  does=(i, _) => [uses(e => @m.by_id(e[i.first], missing=@m.refuse(no_token)))],
)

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
  does=(i, _) => [uses(e => @m.by_id(e[i.one]))],
)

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
  does=(i, _) => [uses(e => @m.by_id(e[i.token], missing=@m.refuse(no_token)))],
)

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
  does=(i, _) => [uses(e => @m.by_id(e[i.token]))],
)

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
let tokens : @m.Module = @m.module_("tokens", [
  user.part(),
  token.part(),
  use_token.part(),
  use_listed.part(),
  use_one.part(),
  use_seen.part(),
  use_needed.part(),
  versions.part(),
])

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
