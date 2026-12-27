// What stands in a row that is reached along references any of which may be absent: asked wherever a
// condition can be written, and shown by a query. Each such reference makes the value one that may be
// absent, once more or not, as it is written.

///|
struct Rung {
  title : @m.Field[Rung, String, @m.Fixed]
  note : @m.Field[Rung, String?, @m.Mutable]
  who : @m.Field[Rung, @m.Id[User], @m.Link]
  /// Personal, and there may be none.
  nick : @m.Field[Rung, @m.Personal[String?], @m.Fixed]
  up : @m.Field[Rung, @m.Id[Rung]?, @m.Link]
  /// The same row as `up`, as one that is moved.
  next : @m.Field[Rung, @m.Points[Rung]?, @m.Mutable]
  /// What a rule found two rows up.
  found : @m.Field[Rung, String, @m.Mutable]
  at : @m.Field[Rung, @m.Time, @m.Mutable]
  going : @m.Field[Rung, Going, @m.Staged]
}

///|
/// `most`: how long a title may be, for one that is had in hand and is not the one declared.
fn rung_of(
  most~ : Int32 = 9,
  checks~ : (Rung) -> Array[@m.Check[Rung]] = _ => [],
  gates~ : (Rung) -> Array[@m.Gate[Rung]] = _ => [],
) -> @m.Pen[Rung] {
  let short = public_(@m.text(least=0, most=9))
  @m.pen(
    @m.name("Rung"),
    c => {
      let who = c.refers("who_id", user.name)
      {
        title: c.col("title", public_(@m.text(least=0, most~))),
        note: c.mutable("note", @m.opt(short)),
        who,
        nick: c.held_by(
          c.col("nick", @m.personal(@m.opt(@m.text(least=0, most=9)))),
          who,
        ),
        up: c.refers_opt("up_id", @m.name("Rung")),
        next: c.mutable(
          "next_id",
          @m.opt(@m.points_to(@m.name("Rung"), why="it is moved")),
        ),
        found: c.mutable("found", short),
        at: c.mutable("at", @m.time),
        going: c.state("going", all=[Going::Asked, Unclear_, Went, Stayed], born=[
          Asked,
        ]),
      }
    },
    checks~,
    gates~,
  )
}

///|
let rung_pen : @m.Pen[Rung] = rung_of()

///|
let rung : @m.Entity[Rung] = rung_pen.entity()

///|
struct Far[T] {
  title : @m.Field[Far[T], String, @m.Shown]
  what : @m.Field[Far[T], T, @m.Shown]
}

///|
/// a -> b -> c -> d, of which only c has a note and only d a nick; d has nothing above it.
async fn ladder(t : @trial.Trial) -> Array[@m.Id[Rung]] {
  let all : Array[@m.Id[Rung]] = []
  for title in ["d", "c", "b", "a"] {
    let above = all.last()
    let who = t.seed(user, [
      @trial.holds(user.f.name, @m.Personal::of("of \{title}")),
    ])
    all.push(
      t.seed(rung, [
        @trial.holds(rung.f.title, title),
        @trial.holds(rung.f.note, if title == "c" { Some("low") } else { None }),
        @trial.holds(rung.f.who, who),
        @trial.holds(
          rung.f.nick,
          @m.Personal::of(if title == "d" { Some("dee") } else { None }),
        ),
        @trial.holds(rung.f.up, above),
        @trial.holds(rung.f.next, above.map(id => id.pointer())),
        @trial.holds(rung.f.found, ""),
        @trial.holds(rung.f.at, start),
        @trial.holds(rung.f.going, Going::Asked),
      ]),
    )
  }
  all
}

///|
fn by_title(rows : Array[(String, String)]) -> String {
  rows.sort_by((a, b) => a.0.compare(b.0))
  rows.map(r => "\{r.0}: \{r.1}").join(", ")
}

///|
/// What the query shows of each.
async fn[T] shown_of(
  store : @app.Store,
  q : @m.Query[Far[T]],
  tell : (T) -> String,
) -> String {
  let t = @trial.Trial::open(
    [@m.module_("m", [user.part(), rung.part(), q.part()])],
    store~,
    starts_at=start,
  )
  ignore(ladder(t))
  let rows = t.app().ask(q, by=@m.not_signed_in, []).rows
  t.close()
  by_title(rows.map(r => (r[q.f.title], tell(r[q.f.what]))))
}

///|
fn[T, K : @m.Readable] shows_far(
  f : @m.Field[Rung, T, K],
  tell : (T) -> String,
) -> async (@app.Store) -> String {
  let all = @m.grant(
    "all",
    of=rung,
    to=@m.anyone,
    allows=(_, _) => @m.lit(true),
    shows=_ => [rung.f.title.see(), f.see()],
  )
  let q : @m.Query[Far[T]] = @m.query("Far", of=rung, under=[all], at_most=9, q => {
    title: q.shows("title", rung.f.title),
    what: q.shows("what", f),
  })
  store => shown_of(store, q, tell)
}

///|
/// Only the rows that this is asked of, by the policy or by the query itself.
fn asks_far(
  sees : Array[@m.See[Rung]],
  allows~ : (@m.Line[Rung, @m.Reader]) -> @m.Expr[Rung, @m.Reader, Bool] = _ => {
    @m.lit(true)
  },
  where_~ : (@m.Line[Rung, Far[String]]) -> @m.Expr[Rung, Far[String], Bool] = _ => {
    @m.lit(true)
  },
) -> async (@app.Store) -> String {
  let all = @m.grant("all", of=rung, to=@m.anyone, allows=(r, _) => allows(r), shows=_ => {
    [rung.f.title.see(), ..sees]
  })
  let q : @m.Query[Far[String]] = @m.query(
    "Far",
    of=rung,
    under=[all],
    at_most=9,
    q => {
      title: q.shows("title", rung.f.title),
      what: q.shows("what", rung.f.title),
    },
    where_=(r, _, _) => where_(r),
  )
  store => shown_of(store, q, x => x)
}

///|
fn maybe(x : String?) -> String {
  x.unwrap_or("-")
}

///|
fn twice(x : String??) -> String {
  maybe(x.unwrap_or(None))
}

///|
fn known(x : @m.Personal[String]) -> String {
  if x is Known(x) {
    x
  } else {
    "erased"
  }
}

///|
let far_ways : Array[(String, async (@app.Store) -> String, String)] = {
  let f = rung.f
  let two = f.up.maybe_then(f.up.maybe_then(f.title))
  let moved = f.next.maybe_now_then(f.next.maybe_now_then(f.title))
  let is_c_or_d = "a: c, b: d, c: -, d: -"
  [
    (
      "one",
      shows_far(f.up.maybe_then(f.title), maybe),
      "a: b, b: c, c: d, d: -",
    ),
    ("two", shows_far(two, twice), is_c_or_d),
    ("two that are moved", shows_far(moved, twice), is_c_or_d),
    (
      "a moved one, then one that is not",
      shows_far(f.next.maybe_now_then(f.up.maybe_then(f.title)), twice),
      is_c_or_d,
    ),
    (
      "two, as one that may be absent",
      shows_far(f.up.maybe_then_opt(f.up.maybe_then(f.title)), maybe),
      is_c_or_d,
    ),
    (
      "three",
      shows_far(f.up.maybe_then(two), x => twice(x.unwrap_or(None))),
      "a: d, b: -, c: -, d: -",
    ),
    (
      "two to one that may be empty",
      shows_far(f.up.maybe_then(f.up.maybe_then(f.note)), x => {
        twice(x.unwrap_or(None))
      }),
      "a: low, b: -, c: -, d: -",
    ),
    (
      "two to a reference",
      shows_far(f.up.maybe_then(f.up.maybe_then(f.up)), x => {
        if x.unwrap_or(None).unwrap_or(None) is Some(_) {
          "some"
        } else {
          "-"
        }
      }),
      "a: some, b: -, c: -, d: -",
    ),
    (
      "two, then one that is always there, to something personal",
      shows_far(f.up.maybe_then(f.up.maybe_then(f.who.then(user.f.name))), x => {
        maybe(x.unwrap_or(None).map(known))
      }),
      "a: of c, b: of d, c: -, d: -",
    ),
    (
      "two to something personal that may be empty",
      shows_far(f.up.maybe_then(f.up.maybe_then_personal_opt(f.nick)), x => {
        maybe(x.unwrap_or(None).map(known))
      }),
      "a: -, b: dee, c: -, d: -",
    ),
    (
      "a query goes by two",
      asks_far([two.see()], where_=r => {
        r[two].known(
          x => x.known(y => y.equals(@m.lit("d")), if_none=false),
          if_none=false,
        )
      }),
      "b: b",
    ),
    (
      "a query goes by there being none two up",
      asks_far([moved.see()], where_=r => r[moved].is_none()),
      "c: c, d: d",
    ),
    (
      "a policy goes by two",
      asks_far([], allows=r => {
        r[moved].known(
          x => x.known(y => y.equals(@m.lit("c")), if_none=false),
          if_none=false,
        )
      }),
      "a: a",
    ),
  ]
}

///|
struct Look_ {
  rung : @m.Field[Look_, @m.Id[Rung], @m.Told]
}

///|
let far_two : @m.Field[Rung, String??, @m.Walked[@m.Walked[@m.Fixed]]] = {
  let f = rung.f
  f.up.maybe_then(f.up.maybe_then(f.title))
}

///|
/// A rule goes by the row two up from its own, and writes down what stands in it.
async fn told_by_rules(store : @app.Store) -> String {
  let f = rung.f
  let look : @m.Interaction[Look_, Unit, @m.Anyone] = @m.interaction(
    "Look",
    who=@m.anyone,
    outcome=@m.done(),
    i => { rung: i.arg_id("rung_id", rung.name, @m.anyones()), },
  )
  let t = @trial.Trial::open(
    [
      @m.module_("m", [user.part(), rung.part(), look.part()], wires=w => {
        w.when_asked(look, (i, _) => {
          [
            @m.at(rung, e => @m.by_id(e[i.rung]), (h, _) => {
              @m.when(
                h[far_two].known(
                  x => x.known(y => y.equals(@m.lit("c")), if_none=false),
                  if_none=false,
                ),
                rung_pen.apply(h.set(f.found, @m.lit("it is c"))),
              )
              .when(
                h[far_two].is_none(),
                rung_pen.apply(h.set(f.found, @m.lit("none"))),
              )
              .otherwise(
                rung_pen.apply(
                  h.set(f.found, h[far_two].or(@m.none()).or(@m.lit("?"))),
                ),
              )
            }),
          ]
        })
      }),
    ],
    store~,
    starts_at=start,
  )
  for id in ladder(t) {
    ignore(t.app().dispatch(look, by=@m.not_signed_in, [look.f.rung.to(id)]))
  }
  let said = by_title(t.rows(rung).map(r => (r[f.title], r[f.found])))
  t.close()
  said
}

///|
async test "a column along references any of which may be absent is read as it is" {
  let wrong = []
  let ways = [
    ..far_ways,
    ("a rule", told_by_rules, "a: it is c, b: d, c: none, d: none"),
  ]
  let tried = async fn(store : @app.Store, at : String, nth : Int32) {
    let (about, ask, wanted) = ways[nth]
    let said = ask(store) catch { error => told_of(error) }
    if said != wanted {
      wrong.push("\{at}, \{about}:\n  \{said}\nand not\n  \{wanted}")
    }
  }
  for nth in 0..<ways.length() {
    tried(@app.sqlite(":memory:"), "SQLite", nth)
    @bench.on_postgres("far_rows_\{nth}", async fn(url) {
      tried(@app.postgres(url), "PostgreSQL", nth)
    })
  }
  if wrong is [_, ..] {
    fail(wrong.join("\n"))
  }
}

///|
/// The rung as another module has it in hand by mistake: its titles may be longer.
let other_rung : @m.Entity[Rung] = rung_of(most=20).entity()

///|
struct Hook {
  up : @m.Field[Hook, @m.Id[Rung]?, @m.Link]
  far : @m.Field[Hook, String?, @m.Derived]
}

///|
/// The title of the row two up, by each kind of reference, in every place an application can write a
/// condition or a column in. It is taken from `f`, the rung as it is had in hand there.
fn asked_far(f : Rung) -> Array[(String, Array[@m.Module])] {
  let two = f.up.maybe_then(f.up.maybe_then(f.title))
  let moved = f.next.maybe_now_then(f.next.maybe_now_then(f.title))
  let own = rung.f
  let holding = (parts : Array[@m.Part], wires : (@m.Wiring) -> Unit) => {
    let kept = @m.unfinished_only_kept(why="nobody looks").part()
    [@m.module_("m", [user.part(), kept, ..parts], wires~)]
  }
  let with_ = (parts : Array[@m.Part]) => {
    holding([rung.part(), ..parts], _ => ())
  }
  let policy = (
    sees : Array[@m.See[Rung]],
    allows : (@m.Line[Rung, @m.Reader]) -> @m.Expr[Rung, @m.Reader, Bool],
  ) => {
    @m.grant("all", of=rung, to=@m.anyone, allows=(r, _) => allows(r), shows=_ => {
      [own.title.see(), ..sees]
    })
  }
  let asks = (
    under : @m.Grant[Rung],
    where_ : (@m.Line[Rung, Far[String]]) -> @m.Expr[Rung, Far[String], Bool],
  ) => {
    let q : @m.Query[Far[String]] = @m.query(
      "Far",
      of=rung,
      under=[under],
      at_most=9,
      q => {
        title: q.shows("title", own.title),
        what: q.shows("what", own.title),
      },
      where_=(r, _, _) => where_(r),
    )
    with_([q.part()])
  }
  let shows = (under : @m.Grant[Rung]) => {
    let q : @m.Query[Far[String??]] = @m.query(
      "Far",
      of=rung,
      under=[under],
      at_most=9,
      q => { title: q.shows("title", own.title), what: q.shows("what", two), },
    )
    with_([q.part()])
  }
  let born = (step : @m.Step[Rung]) => {
    holding([rung.part()], w => w.on(rung.born(), [step]))
  }
  let need : @m.Interaction[Look_, Unit, @m.Anyone] = @m.interaction(
    "Look",
    who=@m.anyone,
    outcome=@m.done(),
    i => { rung: i.arg_id("rung_id", rung.name, @m.anyones()), },
    needs=(i, _) => {
      [
        @m.need(
          rung,
          e => @m.by_id(e[i.rung]),
          (h, _) => h[two].is_none(),
          or_refuse=moved_on,
        ),
      ]
    },
  )
  let who = @m.callers("rung", of=rung, never_stops="it stays").only(
    "far",
    me => me[two].is_none(),
    or_refuse=moved_on,
  )
  let comes : @m.Interaction[Any_, Unit, Rung] = @m.interaction(
    "Come",
    who~,
    outcome=@m.done(),
    nothing,
  )
  let hook_pen : @m.Pen[Hook] = @m.pen(@m.name("Hook"), c => {
    up: c.refers_opt("up_id", rung.name),
    far: c.derived("far", @m.opt(public_(@m.text(least=0, most=9)))),
  })
  let hook : @m.Entity[Hook] = hook_pen.entity()
  let late = @m.timer("Late", of=rung, at=r => r.at, while_=h => {
    h[two].is_none()
  })
  let sent = rung_pen.process(
    "Send",
    state=r => r.going,
    starts=[Asked],
    sends=h => [h[two].sent("two")],
    retry=@m.retry(times=2, within=@m.minutes(1)),
    receipt=c => nothing(c.col("n", @m.int)),
    completed=(_, _, _) => @m.always(@m.skip(why="it is only sent")),
    failed=(_, _) => @m.always(@m.skip(why="it is only sent")),
    unknown=Unclear_,
    look_up=@m.look_up_every(@m.minutes(5)),
    turned=@m.turned_only_recorded(why="it is enough"),
  )
  [
    (
      "a check",
      holding(
        [
          rung_of(checks=_ => {
            [@m.check(h => h[two].is_none(), or_refuse=moved_on)]
          })
          .entity()
          .part(),
        ],
        _ => (),
      ),
    ),
    (
      "a gate",
      holding(
        [
          rung_of(gates=l => {
            [@m.gate(l.going, Went, h => h[two].is_none(), or_refuse=moved_on)]
          })
          .entity()
          .part(),
        ],
        _ => (),
      ),
    ),
    (
      "when",
      born(
        @m.at(rung, _ => @m.own_row(), (h, _) => {
          @m.when(
            h[two].is_none(),
            rung_pen.apply(h.set(own.found, @m.lit("none"))),
          ).otherwise(@m.skip(why="there is"))
        }),
      ),
    ),
    (
      "a column that is set",
      born(
        @m.at(rung, _ => @m.own_row(), (h, _) => {
          @m.always(rung_pen.apply(h.set(own.note, h[two].or(@m.none()))))
        }),
      ),
    ),
    (
      "while a timer runs",
      holding([rung.part(), late.part()], w => {
        w.on(late.due(), [
          @m.at(rung, _ => @m.own_row(), (_, _) => {
            @m.always(@m.skip(why="it is only told"))
          }),
        ])
      }),
    ),
    ("what is needed", with_([need.part()])),
    ("who asks", with_([comes.part()])),
    ("what is sent", with_([sent.part()])),
    ("a policy", asks(policy([], r => r[two].is_none()), _ => @m.lit(true))),
    (
      "a policy, by those that are moved",
      asks(policy([], r => r[moved].is_none()), _ => @m.lit(true)),
    ),
    (
      "what a policy shows",
      asks(policy([two.see(), moved.see()], _ => @m.lit(true)), _ => {
        @m.lit(true)
      }),
    ),
    (
      "what a query goes by",
      asks(
        policy([own.up.maybe_then(own.up.maybe_then(own.title)).see()], _ => {
          @m.lit(true)
        }),
        r => r[two].is_none(),
      ),
    ),
    (
      "what a query shows",
      shows(
        policy([own.up.maybe_then(own.up.maybe_then(own.title)).see()], _ => {
          @m.lit(true)
        }),
      ),
    ),
    (
      "what is looked up",
      holding([rung.part(), hook.part()], w => {
        w.compute(
          hook.f.far,
          @m.lookup(hook.f.up.maybe_then_opt(f.up.maybe_then(f.title))),
        )
      }),
    ),
  ]
}

///|
test "a column along two references that may be absent can be asked wherever a column can" {
  let wrong = []
  for place in asked_far(rung.f) {
    let said = @app.check_all(place.1).map(f => "\{f}")
    if said is [_, ..] {
      wrong.push("\{place.0}: \{said.join(" / ")}")
    }
  }
  // Had in hand with a longer title it is another column than the one declared.
  for place in asked_far(other_rung.f) {
    let said = @app.check_all(place.1).map(f => "\{f}")
    if !said.iter().any(x => x.contains(": Rung.title is not as declared")) {
      wrong.push("\{place.0}, of another type: \{said.join(" / ")}")
    }
  }
  if wrong is [_, ..] {
    fail("\{wrong.length()}:\n\{wrong.join("\n")}")
  }
}
