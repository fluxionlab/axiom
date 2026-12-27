// A name is taken out of personal data and put on a badge, whose title is a plain column, or sent as a
// plain value. It stands on the badge and goes out, and is kept nowhere else.

///|
struct Badge {
  whose : @m.Field[Badge, @m.Id[User], @m.Link]
  title : @m.Field[Badge, String, @m.Mutable]
  n : @m.Field[Badge, Int64, @m.Kept]
}

///|
/// `replays`: whoever makes it once more is given the one there is, so it keeps what it was born with.
fn badge_pen_of(replays : Bool) -> @m.Pen[Badge] {
  @m.pen(
    @m.name("Badge"),
    c => {
      whose: c.refers("whose", user.name),
      title: c.mutable("title", @m.text(least=0, most=200)),
      n: c.kept("n", @m.int, starts=0L),
    },
    keys=k => [@m.key([k.whose.col()], or_refuse=paired, replays~)],
  )
}

///|
struct PrintBadge {
  who : @m.Field[PrintBadge, @m.Id[User], @m.Found]
}

///|
struct BlankBadge {
  badge : @m.Field[BlankBadge, @m.Id[Badge], @m.Told]
}

///|
type Printing = @m.Interaction[PrintBadge, Unit, @m.System]

///|
type Blanking = @m.Interaction[BlankBadge, Unit, @m.System]

///|
fn badges(
  way : String,
  replays : Bool,
) -> (Array[@m.Module], @m.Entity[Badge], Printing, Blanking) {
  let pen = badge_pen_of(replays)
  let badge = pen.entity()
  let print : Printing = @m.interaction(
    "PrintBadge",
    who=@m.system,
    outcome=@m.done(),
    i => {
      who: i.arg_row("who", user.name, whose=@m.anyones(), missing=no_chest),
    },
  )
  let blank : Blanking = @m.interaction(
    "BlankBadge",
    who=@m.system,
    outcome=@m.done(),
    i => { badge: i.arg_id("badge", badge.name, @m.anyones()), },
  )
  (
    [
      @m.module_(
        "badges",
        [user.part(), badge.part(), print.part(), blank.part()],
        wires=w => {
          w.when_asked(print, (i, _) => {
            let counts = (h : @m.Host[Badge, PrintBadge]) => {
              @m.always(pen.apply(h.set(badge.f.n, h[badge.f.n] + @m.lit(1L))))
            }
            match way {
              "or_born" =>
                [
                  @m.at(
                    badge,
                    e => {
                      pen.or_born([badge.f.whose.matches(e[i.who])], [
                        badge.f.title.from(
                          e[i.who.then(user.f.name)].or_erased(@m.lit("?")),
                        ),
                      ])
                    },
                    (h, _) => counts(h),
                  ),
                ]
              "nobody" =>
                [
                  @m.at(
                    badge,
                    e => {
                      @m.by_maybe(
                        @m.none(),
                        none=pen.births(_ => {
                          [
                            badge.f.whose.from(e[i.who]),
                            badge.f.title.from(
                              e[i.who.then(user.f.name)].or_erased(@m.lit("?")),
                            ),
                          ]
                        }),
                        missing=@m.refuse(no_chest),
                      )
                    },
                    (h, _) => counts(h),
                  ),
                ]
              "missing" =>
                [
                  @m.at(
                    badge,
                    e => {
                      @m.by_key(
                        [badge.f.whose.matches(e[i.who])],
                        missing=pen.births(_ => {
                          [
                            badge.f.whose.from(e[i.who]),
                            badge.f.title.from(
                              e[i.who.then(user.f.name)].or_erased(@m.lit("?")),
                            ),
                          ]
                        }),
                      )
                    },
                    (h, _) => counts(h),
                  ),
                ]
              _ =>
                [
                  @m.at(
                    user,
                    e => @m.by_id(e[i.who], missing=@m.refuse(no_chest)),
                    (_, e) => {
                      @m.always(
                        pen.births(_ => {
                          [
                            badge.f.whose.from(e[i.who]),
                            badge.f.title.from(
                              e[i.who.then(user.f.name)].or_erased(@m.lit("?")),
                            ),
                          ]
                        }),
                      )
                    },
                  ),
                ]
            }
          })
          w.when_asked(blank, (i, _) => {
            [
              @m.at(
                badge,
                e => @m.by_id(e[i.badge], missing=@m.refuse(no_chest)),
                (h, _) => {
                  @m.always(pen.apply(h.set(badge.f.title, @m.lit("a badge"))))
                },
              ),
            ]
          })
        },
      ),
    ],
    badge,
    print,
    blank,
  )
}

///|
async fn on_both_with(
  name : String,
  modules : Array[@m.Module],
  f : async (@trial.Trial) -> Unit,
) -> Unit {
  assert_eq(@app.check_all(modules).map(f => "\{f}"), [])
  let on = async fn(store : @app.Store) {
    let trial = @trial.Trial::open(modules, store~, starts_at=start)
    f(trial)
    trial.close()
  }
  on(@app.sqlite(":memory:")) catch {
    error => fail("\{name} on SQLite: \{told_of(error)}")
  }
  @bench.on_postgres(name, async fn(url) { on(@app.postgres(url)) }) catch {
    error => fail("\{name} on PostgreSQL: \{told_of(error)}")
  }
}

///|
/// All that is in this table.
async fn all_in(t : @trial.Trial, table : String) -> String {
  t.under().env.driver
  .query("SELECT * FROM \{table}", [])
  .map(r => @debug.to_string(r.values))
  .join("\n")
}

///|
async test "a badge has the name of him it is for, and what is on record of it has not" {
  for way in ["arm", "or_born", "nobody", "missing"] {
    for replays in [false, true] {
      let (modules, badge, print, blank) = badges(way, replays)
      on_both_with("badges_\{way}_\{replays}", modules, async fn(t) {
        let who = t.seed(user, [
          @trial.holds(user.f.name, @m.Personal::of("Barnaby")),
        ])
        let by = t.door().system("the printer")
        ignore(t.app().dispatch(print, by~, [print.f.who.to(who)]))
        guard t.rows(badge) is [one] else { fail("one badge") }
        assert_eq(one[badge.f.title], "Barnaby")
        let born_as = t.under().env.driver
          .query("SELECT * FROM \"Badge\"", [])
          .map(r => @debug.to_string(r.get("_born_as")))
          .join("")
        assert_eq(born_as.contains("Text"), replays, msg=born_as)
        assert_false(born_as.contains("Barnaby"))
        ignore(t.app().dispatch(blank, by~, [blank.f.badge.to(one.id())]))
        let changes = all_in(t, @names.kernel_table(Change))
        // That it has changed is there.
        assert_true(changes.contains("title"), msg=changes)
        assert_false(changes.contains("Barnaby"))
        // Not what it became either: who reads it would know that it was a name before.
        assert_false(changes.contains("a badge"))
      })
    }
  }
}

///|
struct Letter {
  whose : @m.Field[Letter, @m.Id[User], @m.Link]
  going : @m.Field[Letter, Going, @m.Staged]
}

///|
struct WriteLetter {
  who : @m.Field[WriteLetter, @m.Id[User], @m.Found]
}

///|
struct Stamp {
  no : @m.Field[Stamp, Int64, @m.Fixed]
}

///|
async test "a name that is sent as a plain value goes out, and the request does not have it" {
  let letter_pen : @m.Pen[Letter] = @m.pen(@m.name("Letter"), c => {
    whose: c.refers("whose", user.name),
    going: c.state("going", all=[Going::Asked, Unclear_, Went, Stayed], born=[
      Asked,
    ]),
  })
  let letter : @m.Entity[Letter] = letter_pen.entity()
  let post = letter_pen.process(
    "Post",
    state=p => p.going,
    starts=[Asked],
    sends=h => {
      [
        h[letter.f.whose.then(user.f.name)].or_erased(@m.lit("?")).sent("to"),
        @m.lit(3L).sent("copies"),
      ]
    },
    retry=@m.retry(times=5, within=@m.minutes(10)),
    receipt=c => ({ no: c.col("no", @m.int), } : Stamp),
    completed=(_, p, _) => {
      @m.always(
        letter_pen.apply(
          p.moves(
            letter.f.going,
            from=[Asked, Unclear_],
            to=Went,
            or_refuse=moved_on,
          ),
        ),
      )
    },
    failed=(p, _) => {
      @m.always(
        letter_pen.apply(
          p.moves(
            letter.f.going,
            from=[Asked, Unclear_],
            to=Stayed,
            or_refuse=moved_on,
          ),
        ),
      )
    },
    unknown=Unclear_,
    look_up=@m.look_up_every(@m.minutes(5)),
    turned=@m.turned_only_recorded(why="nobody takes a letter back"),
  )
  let write : @m.Interaction[WriteLetter, Unit, @m.System] = @m.interaction(
    "WriteLetter",
    who=@m.system,
    outcome=@m.done(),
    i => {
      who: i.arg_row("who", user.name, whose=@m.anyones(), missing=no_chest),
    },
  )
  let modules = [
    @m.module_(
      "letters",
      [user.part(), letter.part(), write.part(), post.part()],
      wires=w => {
        w.when_asked(write, (i, _) => {
          [
            @m.at(user, e => @m.by_id(e[i.who]), (_, e) => {
              @m.always(
                letter_pen.births(_ => {
                  [letter.f.whose.from(e[i.who]), letter.f.going.born(Asked)]
                }),
              )
            }),
          ]
        })
      },
    ),
  ]
  let listing = @app.listing(modules)
  assert_true(
    listing.contains(
      "Post, to: read when it is sent, at each attempt, so two attempts may differ",
    ),
    msg=listing,
  )
  assert_false(listing.contains("Post, copies: read when it is sent"))
  on_both_with("letters", modules, async fn(t) {
    let who = t.seed(user, [
      @trial.holds(user.f.name, @m.Personal::of("Barnaby")),
    ])
    ignore(
      t
      .app()
      .dispatch(write, by=t.door().system("the clerk"), [write.f.who.to(who)]),
    )
    let request = all_in(t, @names.kernel_table(Request))
    assert_true(request.contains("copies"), msg=request)
    assert_false(request.contains("Barnaby"))
    guard t.sent() is [one] else { fail("one letter") }
    assert_eq(@text.json_text(one.content), "{\"to\":\"Barnaby\",\"copies\":3}")
    assert_false(all_in(t, @names.kernel_table(Request)).contains("Barnaby"))
  })
}
