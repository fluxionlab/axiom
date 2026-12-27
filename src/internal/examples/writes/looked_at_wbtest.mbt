// The version of a row, from the page it is shown on to the dispatch that goes by it.

///|
struct Folio {
  owner : @m.Field[Folio, @m.Id[User], @m.Link]
  above : @m.Field[Folio, @m.Id[Folio]?, @m.Link]
  title : @m.Field[Folio, String, @m.Mutable]
  ribbons : @m.Field[Folio, Int64, @m.Derived]
}

///|
let folio_ : @m.Pen[Folio] = @m.pen(@m.name("Folio"), c => {
  owner: c.refers("owner_id", user.name),
  above: c.refers_opt("above_id", @m.name("Folio")),
  title: c.mutable("title", @m.text(least=1, most=50)),
  ribbons: c.derived("ribbons", @m.int),
})

///|
let folio : @m.Entity[Folio] = folio_.entity()

///|
let folio_own : @m.Grant[Folio] = @m.grant(
  "folio_own",
  of=folio,
  to=me,
  allows=(n, me) => n[folio.f.owner].equals(me.id()),
  shows=n => [n.owner.see(), n.above.see(), n.title.see(), n.ribbons.see()],
)

///|
struct Folios {
  id : @m.Field[Folios, @m.Id[Folio], @m.Shown]
  version : @m.Field[Folios, @m.Version[Folio], @m.Shown]
  above : @m.Field[Folios, @m.Version[Folio]?, @m.Shown]
  title : @m.Field[Folios, String, @m.Shown]
  ribbons : @m.Field[Folios, Int64, @m.Shown]
}

///|
/// His own, in the order they were made in.
let my_folios : @m.Query[Folios] = @m.query(
  "my_folios",
  of=folio,
  under=[folio_own],
  at_most=10,
  q => {
    id: q.id(),
    version: q.version(),
    above: q.version_of_opt("above_version", folio.f.above),
    title: q.shows("title", folio.f.title),
    ribbons: q.shows("ribbons", folio.f.ribbons),
  },
  order=(n, _, _) => @m.sorted([n[folio.f.title].asc()]),
)

///|
struct Ribbons {
  id : @m.Field[Ribbons, @m.Id[Ribbon], @m.Shown]
  folio : @m.Field[Ribbons, @m.Id[Folio], @m.Shown]
  folio_version : @m.Field[Ribbons, @m.Version[Folio], @m.Shown]
}

///|
/// Something put at a folio: its page brings the note along.
struct Ribbon {
  owner : @m.Field[Ribbon, @m.Id[User], @m.Link]
  folio : @m.Field[Ribbon, @m.Id[Folio], @m.Link]
}

///|
let ribbon_ : @m.Pen[Ribbon] = @m.pen(@m.name("Ribbon"), c => {
  owner: c.refers("owner_id", user.name),
  folio: c.refers("folio_id", folio.name),
})

///|
let ribbon : @m.Entity[Ribbon] = ribbon_.entity()

///|
let my_ribbons : @m.Query[Ribbons] = @m.query(
  "my_ribbons",
  of=ribbon,
  under=[
    @m.grant(
      "ribbon_own",
      of=ribbon,
      to=me,
      allows=(r, me) => r[ribbon.f.owner].equals(me.id()),
      shows=r => [r.owner.see(), r.folio.see()],
    ),
  ],
  at_most=10,
  q => {
    id: q.id(),
    folio: q.shows("folio", ribbon.f.folio),
    folio_version: q.version_of("folio_version", ribbon.f.folio),
  },
)

///|
struct Top {
  which : @m.Field[Top, @m.Id[Folio], @m.Given]
  version : @m.Field[Top, @m.Version[Folio], @m.Shown]
  above : @m.Field[Top, @m.Version[Folio]?, @m.Shown]
}

///|
let one_folio : @m.Query[Top] = @m.query(
  "one_folio",
  of=folio,
  under=[folio_own],
  at_most=1,
  q => {
    which: q.arg_id("which", folio.name),
    version: q.version(),
    above: q.version_of_opt("above_version", folio.f.above),
  },
  where_=(n, q, f) => n.id().equals(q[f.which]),
)

///|
/// Of a version it can be asked whether there is one.
let on_top : @m.Wait[Top] = @m.wait("on_top", on=one_folio, until=f => {
  f[one_folio.f.above].is_none()
})

///|
struct Retitle {
  folio : @m.Field[Retitle, @m.Id[Folio], @m.Told]
  title : @m.Field[Retitle, String, @m.Told]
}

///|
/// `seen`: he has to say which version of it he has looked at.
fn retitle(name : String, seen : Bool) -> @m.Interaction[Retitle, Unit, User] {
  @m.interaction(name, who=me, outcome=@m.done(), i => {
    folio: i.arg_id(
      "folio_id",
      folio.name,
      @m.mine((n, me) => n[folio.f.owner].equals(me.id())),
      seen~,
    ),
    title: i.arg("title", @m.text(least=1, most=50)),
  })
}

///|
fn retitle_rules(
  i : Retitle,
  _ : @m.Me[Retitle, User],
) -> Array[@m.Step[Retitle]] {
  [
    @m.at(folio, e => @m.by_id(e[i.folio]), (n, e) => {
      @m.always(folio_.apply(n.set(folio.f.title, e[i.title])))
    }),
  ]
}

///|
let retitled : @m.Interaction[Retitle, Unit, User] = retitle("Retitle", true)

///|
let retitled_unseen : @m.Interaction[Retitle, Unit, User] = retitle(
  "RetitleUnseen", false,
)

///|
struct WriteBelow {
  above : @m.Field[WriteBelow, @m.Id[Folio], @m.Told]
  title : @m.Field[WriteBelow, String, @m.Told]
  key : @m.Field[WriteBelow, String, @m.Told]
}

///|
/// A new one, below the one he has looked at, where a ribbon is put. Of that one only the number of its
/// ribbons changes, which is computed.
let write_below : @m.Interaction[WriteBelow, Unit, User] = @m.interaction(
  "WriteBelow",
  who=me,
  outcome=@m.done(),
  i => {
    above: i.arg_id(
      "above_id",
      folio.name,
      @m.mine((n, me) => n[folio.f.owner].equals(me.id())),
      seen=true,
    ),
    title: i.arg("title", @m.text(least=1, most=50)),
    key: i.arg("key", @m.text(least=1, most=20)),
  },
  once=@m.once_per(i => [i.key.col()]),
)

///|
fn write_below_rules(
  i : WriteBelow,
  me : @m.Me[WriteBelow, User],
) -> Array[@m.Step[WriteBelow]] {
  [
    @m.at(folio, e => @m.by_id(e[i.above]), (_, e) => {
      @m.always(
        folio_.births(_ => {
          [
            folio.f.owner.from(me.id()),
            folio.f.above.from(@m.some(e[i.above])),
            folio.f.title.from(e[i.title]),
          ]
        }),
      )
    }),
    @m.at(folio, e => @m.by_id(e[i.above]), (_, e) => {
      @m.always(
        ribbon_.births(_ => {
          [ribbon.f.owner.from(me.id()), ribbon.f.folio.from(e[i.above])]
        }),
      )
    }),
  ]
}

///|
let folios : @m.Module = @m.module_(
  "folios",
  [
    user.part(),
    folio.part(),
    ribbon.part(),
    my_folios.part(),
    one_folio.part(),
    on_top.part(),
    my_ribbons.part(),
    retitled.part(),
    retitled_unseen.part(),
    write_below.part(),
  ],
  wires=w => {
    w.when_asked(retitled, retitle_rules)
    w.when_asked(retitled_unseen, retitle_rules)
    w.when_asked(write_below, write_below_rules)
    w.compute(folio.f.ribbons, @m.count(ribbon, by=ribbon.f.folio))
  },
)

///|
async fn with_folios(name : String, f : async (@trial.Trial) -> Unit) -> Unit {
  let on = async fn(store : @app.Store) {
    let t = @trial.Trial::open([folios], store~, starts_at=start)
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
async fn a_folio(
  t : @trial.Trial,
  owner : @m.Id[User],
  title : String,
) -> @m.Id[Folio] {
  t.seed(folio, [
    @trial.holds(folio.f.owner, owner),
    @trial.holds(folio.f.above, None),
    @trial.holds(folio.f.title, title),
  ])
}

///|
/// The one with this title, as he is shown it now.
async fn shown(
  t : @trial.Trial,
  by : @m.By[User],
  title : String,
) -> @m.Got[Folios] {
  for row in t.app().ask(my_folios, by~, []).rows {
    if row[my_folios.f.title] == title {
      return row
    }
  }
  fail("no folio \{title}")
}

///|
async test "the version a query hands over is given back to the dispatch, and that of the dispatch to the next" {
  with_folios("version_round", async fn(t) {
    let (ann, by) = a_member(t, "Ann")
    let id = a_folio(t, ann, "a")
    let app = t.app()
    let r = retitled.f
    let first = shown(t, by, "a")[my_folios.f.version]
    let done = app.dispatch(retitled, by~, [r.folio.to(id), r.title.to("b")], seen=[
      r.folio.looked_at(first),
    ])
    guard done.version(folio, id) is Some(second) else { fail("no version") }
    assert_true(second == shown(t, by, "b")[my_folios.f.version])
    // Out to a page as text, and back.
    let back : @m.Version[Folio] = @m.Version::parse(second.text())
    let done = app.dispatch(retitled, by~, [r.folio.to(id), r.title.to("c")], seen=[
      r.folio.looked_at(back),
    ])
    assert_true(
      done.version(folio, id) == Some(shown(t, by, "c")[my_folios.f.version]),
    )
    for old in [first, second] {
      let said = code(() => {
        ignore(
          app.dispatch(retitled, by~, [r.folio.to(id), r.title.to("d")], seen=[
            r.folio.looked_at(old),
          ]),
        )
      })
      assert_eq(said, "stale_version")
    }
    ignore(shown(t, by, "c"))
  })
}

///|
async test "of two that have looked at the same version one goes through" {
  with_folios("version_race", async fn(t) {
    let (ann, by) = a_member(t, "Ann")
    let id = a_folio(t, ann, "a")
    let r = retitled.f
    for i in 0..<20 {
      let version = t.app().ask(my_folios, by~, []).rows[0][my_folios.f.version]
      let all = []
      @async.with_task_group(fn(group) {
        for n in 0..<2 {
          group.spawn_bg(async fn() {
            all.push(
              code(() => {
                ignore(
                  t
                  .app()
                  .dispatch(
                    retitled,
                    by~,
                    [r.folio.to(id), r.title.to("\{i} \{n}")],
                    seen=[r.folio.looked_at(version)],
                  ),
                )
              }),
            )
          })
        }
      })
      all.sort()
      assert_eq(all, ["done", "stale_version"])
    }
  })
}

///|
async test "the version of the row a reference leads to is that of this row" {
  with_folios("version_along", async fn(t) {
    let (ann, by) = a_member(t, "Ann")
    let id = a_folio(t, ann, "a")
    ignore(
      t.seed(ribbon, [
        @trial.holds(ribbon.f.owner, ann),
        @trial.holds(ribbon.f.folio, id),
      ]),
    )
    let app = t.app()
    let r = retitled.f
    let retitle_it = async fn(version : @m.Version[Folio], title : String) {
      code(() => {
        ignore(
          app.dispatch(retitled, by~, [r.folio.to(id), r.title.to(title)], seen=[
            r.folio.looked_at(version),
          ]),
        )
      })
    }
    let looked = async fn() {
      app.ask(my_ribbons, by~, []).rows[0][my_ribbons.f.folio_version]
    }
    let first = looked()
    assert_true(first == shown(t, by, "a")[my_folios.f.version])
    assert_eq(retitle_it(first, "b"), "done")
    assert_eq(retitle_it(first, "c"), "stale_version")
    assert_eq(retitle_it(looked(), "c"), "done")
    // Where there may be none.
    let w = write_below.f
    let top = shown(t, by, "c")
    assert_true(top[my_folios.f.above] is None)
    ignore(
      app.dispatch(
        write_below,
        by~,
        [w.above.to(id), w.title.to("d"), w.key.to("1")],
        seen=[w.above.looked_at(top[my_folios.f.version])],
      ),
    )
    let below = shown(t, by, "d")
    assert_true(below[my_folios.f.above] == Some(top[my_folios.f.version]))
    let wait_for = async fn(id : @m.Id[Folio]) {
      app.wait(on_top, by~, [one_folio.f.which.to(id)], within_ms=0L)
    }
    guard wait_for(id) is Ready(row) else { fail("it is on top") }
    assert_true(row[one_folio.f.version] == top[my_folios.f.version])
    guard wait_for(below[my_folios.f.id]) is NotYet(_) else {
      fail("it is not on top")
    }
  })
}

///|
async test "text that is no version, and the version of another row, are refused like any other value that will not do" {
  with_folios("version_bad", async fn(t) {
    let (ann, by) = a_member(t, "Ann")
    let id = a_folio(t, ann, "a")
    ignore(a_folio(t, ann, "b"))
    let r = retitled.f
    let said = async fn(version : @m.Version[Folio]) {
      told_where(() => {
        ignore(
          t
          .app()
          .dispatch(retitled, by~, [r.folio.to(id), r.title.to("c")], seen=[
            r.folio.looked_at(version),
          ]),
        )
      })
    }
    let good = shown(t, by, "a")[my_folios.f.version].text()
    guard good.strip_prefix("1.") is Some(raw) else { fail(good) }
    for
      text in [
        "",
        "1",
        "1.",
        ".\{raw}",
        raw.to_owned(),
        "x.\{raw}",
        "0.\{raw}",
        "-1.\{raw}",
        "01.\{raw}",
        "+1.\{raw}",
        " 1.\{raw}",
        "1_0.\{raw}",
        "99999999999.\{raw}",
        "\u{0}",
      ] {
      assert_eq(
        (text, said(@m.Version::parse(text))),
        (text, "bad_value: seen.folio_id version"),
      )
    }
    assert_eq(
      said(shown(t, by, "b")[my_folios.f.version]),
      "bad_value: seen.folio_id version_of_the_row",
    )
    assert_eq(said(@m.Version::parse("2.\{raw}")), "stale_version")
    assert_eq(said(@m.Version::parse(good)), "done")
  })
}

///|
async test "a dispatch tells the version of what it has made and of what was compared, and of nothing else" {
  with_folios("version_told", async fn(t) {
    let (ann, by) = a_member(t, "Ann")
    let id = a_folio(t, ann, "a")
    let app = t.app()
    let w = write_below.f
    let top = shown(t, by, "a")[my_folios.f.version]
    let write = async fn() {
      app.dispatch(
        write_below,
        by~,
        [w.above.to(id), w.title.to("b"), w.key.to("1")],
        seen=[w.above.looked_at(top)],
      )
    }
    let done = write()
    guard done.born(folio) is [made] else { fail("not one") }
    assert_true(
      done.version(folio, made) == Some(shown(t, by, "b")[my_folios.f.version]),
    )
    // Only the number of its ribbons has changed, and that makes no other version.
    assert_true(done.version(folio, id) == Some(top))
    let now = shown(t, by, "a")
    assert_true(now[my_folios.f.version] == top)
    assert_eq(now[my_folios.f.ribbons], 1L)
    // Done before: what the rows are like now is not told.
    let again = write()
    assert_true(again.replayed)
    assert_true(again.born(folio) == [made])
    assert_true(again.version(folio, made) is None)
    assert_true(again.version(folio, id) is None)
    // Written without a word of what he had looked at.
    let r = retitled_unseen.f
    let done = app.dispatch(retitled_unseen, by~, [
      r.folio.to(id),
      r.title.to("c"),
    ])
    assert_true(done.changed)
    assert_true(done.version(folio, id) is None)
    // Within a transaction it is that of this step.
    let r = retitled.f
    app.transaction(by~, within=@m.minutes(1), async fn(tx) {
      let mut version = tx.ask(my_folios, []).rows
        .iter()
        .find_first(f => (f[my_folios.f.title] catch { _ => "" }) == "c")
        .unwrap()[my_folios.f.version]
      for title in ["d", "e"] {
        let done = tx.dispatch(retitled, [r.folio.to(id), r.title.to(title)], seen=[
          r.folio.looked_at(version),
        ])
        version = done.version(folio, id).unwrap()
      }
    })
    ignore(shown(t, by, "e"))
  })
}

///|
struct OneGoes {
  kept : @m.Field[OneGoes, @m.Id[Folio], @m.Told]
  taken : @m.Field[OneGoes, @m.Id[Folio], @m.Told]
}

///|
/// Two he has looked at, and the second one goes.
let one_goes : @m.Interaction[OneGoes, Unit, User] = @m.interaction(
  "OneGoes",
  who=me,
  outcome=@m.done(),
  i => {
    let his = (item : String) => {
      i.arg_id(
        item,
        folio.name,
        @m.mine((n, me) => n[folio.f.owner].equals(me.id())),
        seen=true,
      )
    }
    { kept: his("kept_id"), taken: his("taken_id"), }
  },
)

///|
fn one_goes_rules(
  i : OneGoes,
  _ : @m.Me[OneGoes, User],
) -> Array[@m.Step[OneGoes]] {
  [
    @m.at(folio, e => @m.by_id(e[i.taken]), (n, _) => {
      @m.always(folio_.apply(n.remove()))
    }),
  ]
}

///|
async test "of one row one version can be looked at, of one item one is said, and of a row that has gone none is told" {
  let on = async fn(store : @app.Store) {
    let t = @trial.Trial::open(
      [
        @m.module_(
          "folios",
          [
            user.part(),
            folio.part(),
            ribbon.part(),
            retitled_unseen.part(),
            one_goes.part(),
          ],
          wires=w => {
            w.when_asked(retitled_unseen, retitle_rules)
            w.when_asked(one_goes, one_goes_rules)
            w.compute(folio.f.ribbons, @m.count(ribbon, by=ribbon.f.folio))
          },
        ),
      ],
      store~,
      starts_at=start,
    )
    let (ann, by) = a_member(t, "Ann")
    let (a, b) = (a_folio(t, ann, "a"), a_folio(t, ann, "b"))
    let i = one_goes.f
    let go = async fn(taken : @m.Id[Folio], seen : Array[@m.Looked[OneGoes]]) {
      told_where(() => {
        let done = t
          .app()
          .dispatch(one_goes, by~, [i.kept.to(a), i.taken.to(taken)], seen~)
        assert_true(done.version(folio, a) == Some(t.version(a, 1)))
        assert_true(done.version(folio, taken) is None)
      })
    }
    let (first, second) = (t.version(a, 1), t.version(a, 2))
    assert_eq(
      go(a, [i.kept.looked_at(first), i.taken.looked_at(second)]),
      "bad_value: seen.taken_id version",
    )
    // Either of the two may be the one that is over.
    assert_eq(
      go(a, [i.kept.looked_at(second), i.taken.looked_at(first)]),
      "bad_value: seen.taken_id version",
    )
    let twice = try {
      ignore(
        t
        .app()
        .dispatch(one_goes, by~, [i.kept.to(a), i.taken.to(b)], seen=[
          i.kept.looked_at(first),
          i.kept.looked_at(first),
          i.taken.looked_at(t.version(b, 1)),
        ]),
      )
      "done"
    } catch {
      @m.BadValue(what) => what
      error => told_of(error)
    }
    assert_eq(twice, "OneGoes: one version of kept_id")
    assert_eq(
      go(b, [i.kept.looked_at(first), i.taken.looked_at(t.version(b, 1))]),
      "done",
    )
    assert_true(t.row(folio, b) is None)
    t.close()
  }
  on(@app.sqlite(":memory:")) catch {
    error => fail("on SQLite: \{told_of(error)}")
  }
  @bench.on_postgres("version_of_two", async fn(url) { on(@app.postgres(url)) }) catch {
    error => fail("on PostgreSQL: \{told_of(error)}")
  }
}
