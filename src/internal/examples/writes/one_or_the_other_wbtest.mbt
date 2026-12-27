// Whether somebody counts, where which of two he is hangs on something else. Whoever it may come to is held
// before it is asked, in every place that can ask it and however the id is told.

///|
struct Porter {
  open : @m.Field[Porter, Bool, @m.Mutable]
}

///|
let porter_row_pen : @m.Pen[Porter] = @m.pen(@m.name("Porter"), c => {
  open: c.mutable("open", @m.bool),
})

///|
let porter_row : @m.Entity[Porter] = porter_row_pen.entity()

///|
let porter : @m.Who[Porter] = @m.callers("porter", of=porter_row, live=me => {
  [(me[porter_row.f.open], shut_)]
})

///|
/// Two of them, and perhaps a third.
struct Pointing[E] {
  first : @m.Field[E, Bool, @m.Mutable]
  a : @m.Field[E, @m.Id[Porter], @m.Link]
  b : @m.Field[E, @m.Id[Porter], @m.Link]
  c : @m.Field[E, @m.Id[Porter]?, @m.Link]
}

///|
fn[E] pointing(c : @m.Columns[E]) -> Pointing[E] {
  {
    first: c.mutable("first", @m.bool),
    a: c.refers("a_id", porter_row.name),
    b: c.refers("b_id", porter_row.name),
    c: c.refers_opt("c_id", porter_row.name),
  }
}

///|
/// Somebody who counts while one of them does.
struct Helper {
  to : Pointing[Helper]
}

///|
let helper_row_pen : @m.Pen[Helper] = @m.pen(@m.name("Helper"), c => {
  to: pointing(c),
})

///|
let helper_row : @m.Entity[Helper] = helper_row_pen.entity()

///|
/// The same, who acts for one of them.
struct Stand {
  by : @m.Field[Stand, @m.Id[Porter], @m.Link]
  to : Pointing[Stand]
}

///|
let stand_row_pen : @m.Pen[Stand] = @m.pen(@m.name("Stand"), c => {
  by: c.refers("by_id", porter_row.name),
  to: pointing(c),
})

///|
let stand_row : @m.Entity[Stand] = stand_row_pen.entity()

///|
enum Fetching {
  Out
  Lost_
  Back
}

///|
impl @m.Choice for Fetching with fn text(self) {
  match self {
    Out => "out"
    Lost_ => "lost"
    Back => "back"
  }
}

///|
impl @m.State for Fetching with fn next(self) {
  match self {
    Out => [Lost_, Back]
    Lost_ => [Back]
    Back => []
  }
}

///|
struct Trunk {
  to : Pointing[Trunk]
  day : @m.Field[Trunk, @m.Time, @m.Fixed]
  said : @m.Field[Trunk, String, @m.Mutable]
  fetching : @m.Field[Trunk, Fetching, @m.Staged]
}

///|
let trunk_row_pen : @m.Pen[Trunk] = @m.pen(@m.name("Trunk"), c => {
  to: pointing(c),
  day: c.col("day", @m.time),
  said: c.mutable("said", public_(@m.text(least=0, most=20))),
  fetching: c.state("fetching", all=[Out, Lost_, Back], born=[Out]),
})

///|
let trunk_row : @m.Entity[Trunk] = trunk_row_pen.entity()

///|
let not_so : @m.Refusal = @m.refusal("not_so", status=409)

///|
/// Everything that tells which of them it is.
struct Porters_[H, V] {
  first : @m.Expr[H, V, Bool]
  a : @m.Expr[H, V, @m.Id[Porter]]
  b : @m.Expr[H, V, @m.Id[Porter]]
  c : @m.Expr[H, V, @m.Id[Porter]?]
}

///|
/// The ways an id can be this or that.
enum Told_ {
  OneOfTwo
  OrAnother
  WhereThereIs
  Nested
}

///|
let each_told : Array[(String, Told_)] = [
  ("one of two", OneOfTwo),
  ("or another", OrAnother),
  ("where there is one", WhereThereIs),
  ("one of two, or another", Nested),
]

///|
fn[H, V] Told_::asks(self : Told_, w : Porters_[H, V]) -> @m.Expr[H, V, Bool] {
  match self {
    OneOfTwo => porter.is_live(@m.choose(w.first, w.a, w.b))
    OrAnother => porter.is_live(w.c.or(w.a))
    WhereThereIs => w.c.known(x => porter.is_live(x), if_none=true)
    Nested => porter.is_live(@m.choose(w.first, w.c.or(w.a), w.b))
  }
}

///|
/// The rows it is asked with: `a` counts and `b` does not, and `c` is one of them or nobody.
struct Hands {
  a : @m.Id[Porter]
  b : @m.Id[Porter]
  c : @m.Id[Porter]?
  /// Whether it comes to `a`, or to `b`.
  counts : Bool
}

///|
fn[E] Hands::holds(self : Hands, to : Pointing[E]) -> Array[@trial.Holds[E]] {
  [
    @trial.holds(to.first, self.counts),
    @trial.holds(to.a, self.a),
    @trial.holds(to.b, self.b),
    @trial.holds(to.c, self.c),
  ]
}

///|
async fn Hands::trunk(self : Hands, t : @trial.Trial) -> @m.Id[Trunk] {
  t.seed(
    trunk_row,
    [
      ..self.holds(trunk_row.f.to),
      @trial.holds(trunk_row.f.day, start.plus(@m.minutes(1))),
      @trial.holds(trunk_row.f.said, ""),
      @trial.holds(trunk_row.f.fetching, Out),
    ],
  )
}

///|
/// A place that can ask it: what has to be declared for it, and wired, and how it is asked there. It says whether it
/// held. Where there is a decision, it looks around in it: all is held by then.
struct Placed_ {
  at : String
  asking : (Told_, async () -> Unit) -> (
    Array[@m.Part],
    (@m.Wiring) -> Unit,
    async (@trial.Trial, Hands) -> Bool,
  )
}

///|
async fn lets_through(f : async () -> Unit, or_ : String) -> Bool {
  match code(f) {
    "done" => true
    code if code == or_ => false
    code => fail(code)
  }
}

///|
struct Lift {
  trunk : @m.Field[Lift, @m.Id[Trunk], @m.Told]
}

///|
struct Pick {
  first : @m.Field[Pick, Bool, @m.Told]
  a : @m.Field[Pick, @m.Id[Porter], @m.Told]
  b : @m.Field[Pick, @m.Id[Porter], @m.Told]
  c : @m.Field[Pick, @m.Id[Porter]?, @m.Told]
}

///|
struct Send {
  first : @m.Field[Send, Bool, @m.Told]
  a : @m.Field[Send, @m.Id[Porter], @m.Told]
  b : @m.Field[Send, @m.Id[Porter], @m.Told]
  rows : @m.Appends[Send, Trunk]
}

///|
let fetch_it : @m.Interaction[Send, Unit, @m.Anyone] = @m.interaction(
  "Send",
  who=@m.anyone,
  outcome=@m.done(),
  i => {
    first: i.arg("first", @m.bool),
    a: i.arg_id("a_id", porter_row.name, @m.anyones()),
    b: i.arg_id("b_id", porter_row.name, @m.anyones()),
    rows: i.appends(trunk_row),
  },
  decide=(_, args, i) => {
    let to = trunk_row.f.to
    [
      trunk_row_pen.row(i.rows, [
        to.first.to(args[i.first]),
        to.a.to(args[i.a]),
        to.b.to(args[i.b]),
        to.c.to(None),
        trunk_row.f.day.to(start),
        trunk_row.f.said.to(""),
        trunk_row.f.fetching.born(Out),
      ]),
    ]
  },
)

///|
struct Found_ {
  who : @m.Field[Found_, @m.Id[Porter], @m.Fixed]
  other : @m.Field[Found_, @m.Id[Porter]?, @m.Fixed]
}

///|
let every_place : Array[Placed_] = [
  {
    at: "while a timer waits",
    asking: (told, _) => {
      let to = trunk_row.f.to
      let timer = @m.timer("Stays", of=trunk_row, at=t => t.day, while_=t => {
        told.asks({ first: t[to.first], a: t[to.a], b: t[to.b], c: t[to.c], })
      })
      (
        [timer.part()],
        w => {
          w.on(timer.due(), [
            @m.at(trunk_row, _ => @m.own_row(), (t, _) => {
              @m.always(
                trunk_row_pen.apply(t.set(trunk_row.f.said, @m.lit("gone off"))),
              )
            }),
          ])
        },
        async fn(t, hands) {
          ignore(hands.trunk(t))
          t.pass(@m.minutes(2))
          t.rows(trunk_row)[0][trunk_row.f.said] == "gone off"
        },
      )
    },
  },
  {
    at: "what has to hold before",
    asking: (told, looks) => {
      let to = trunk_row.f.to
      let lift : @m.Interaction[Lift, Unit, @m.Anyone] = @m.interaction(
        "Lift",
        who=@m.anyone,
        outcome=@m.done(),
        i => { trunk: i.arg_id("trunk_id", trunk_row.name, @m.anyones()), },
        needs=(i, _) => {
          [
            @m.need(
              trunk_row,
              e => @m.by_id(e[i.trunk], missing=@m.refuse(off)),
              (t, _) => {
                told.asks({
                  first: t[to.first],
                  a: t[to.a],
                  b: t[to.b],
                  c: t[to.c],
                })
              },
              or_refuse=not_so,
            ),
          ]
        },
        decide=async fn(_, _, _) {
          looks()
          []
        },
      )
      (
        [lift.part()],
        _ => (),
        async fn(t, hands) {
          let trunk = hands.trunk(t)
          lets_through(
            () => {
              ignore(
                t
                .app()
                .dispatch(lift, by=@m.not_signed_in, [lift.f.trunk.to(trunk)]),
              )
            },
            "not_so",
          )
        },
      )
    },
  },
  {
    at: "what is given",
    asking: (told, looks) => {
      let pick : @m.Interaction[Pick, Unit, @m.Anyone] = @m.interaction(
        "Pick",
        who=@m.anyone,
        outcome=@m.done(),
        i => {
          first: i.arg("first", @m.bool),
          a: i.arg_id("a_id", porter_row.name, @m.anyones()),
          b: i.arg_id("b_id", porter_row.name, @m.anyones()),
          c: i.arg_id_opt("c_id", porter_row.name, @m.anyones()),
        },
        checks=i => {
          [
            @m.check(
              e => {
                told.asks({
                  first: e[i.first],
                  a: e[i.a],
                  b: e[i.b],
                  c: e[i.c],
                })
              },
              or_refuse=not_so,
            ),
          ]
        },
        decide=async fn(_, _, _) {
          looks()
          []
        },
      )
      (
        [pick.part()],
        _ => (),
        async fn(t, hands) {
          lets_through(
            () => {
              ignore(
                t
                .app()
                .dispatch(pick, by=@m.not_signed_in, [
                  pick.f.first.to(hands.counts),
                  pick.f.a.to(hands.a),
                  pick.f.b.to(hands.b),
                  pick.f.c.to(hands.c),
                ]),
              )
            },
            "not_so",
          )
        },
      )
    },
  },
  {
    at: "whether the caller counts",
    asking: (told, looks) => {
      let to = helper_row.f.to
      let helper = @m.callers("helper", of=helper_row, live=me => {
        [
          (
            told.asks({
              first: me[to.first],
              a: me[to.a],
              b: me[to.b],
              c: me[to.c],
            }),
            not_so,
          ),
        ]
      })
      let come : @m.Interaction[Any_, Unit, Helper] = @m.interaction(
        "Come",
        who=helper,
        outcome=@m.done(),
        nothing,
        decide=async fn(_, _, _) {
          looks()
          []
        },
      )
      (
        [come.part()],
        _ => (),
        async fn(t, hands) {
          let id = t.seed(helper_row, hands.holds(to))
          let by = t.door().signed_in(helper, id, until=start.plus(@m.days(1)))
          lets_through(() => ignore(t.app().dispatch(come, by~, [])), "not_so")
        },
      )
    },
  },
  {
    at: "whether he may act for another",
    asking: (told, looks) => {
      let to = stand_row.f.to
      let stand = @m.acting(
        "stand",
        of=stand_row,
        through=stand_row.f.by,
        as_=porter,
        live=me => {
          [
            (
              told.asks({
                first: me[to.first],
                a: me[to.a],
                b: me[to.b],
                c: me[to.c],
              }),
              not_so,
            ),
          ]
        },
      )
      let come : @m.Interaction[Any_, Unit, Stand] = @m.interaction(
        "Come",
        who=stand,
        outcome=@m.done(),
        nothing,
        decide=async fn(_, _, _) {
          looks()
          []
        },
      )
      (
        [come.part()],
        _ => (),
        async fn(t, hands) {
          let id = t.seed(
            stand_row,
            [@trial.holds(stand_row.f.by, hands.a), ..hands.holds(to)],
          )
          let by = t
            .door()
            .signed_in(porter, hands.a, until=start.plus(@m.days(1)))
            .acting(stand, id)
          lets_through(() => ignore(t.app().dispatch(come, by~, [])), "not_so")
        },
      )
    },
  },
  {
    at: "whose row it is",
    asking: (told, looks) => {
      let to = trunk_row.f.to
      let lift : @m.Interaction[Lift, Unit, Porter] = @m.interaction(
        "Lift",
        who=porter,
        outcome=@m.done(),
        i => {
          trunk: i.arg_id(
            "trunk_id",
            trunk_row.name,
            @m.mine((t, me) => {
              t[to.a].equals(me.id()) &
              told.asks({
                first: t[to.first],
                a: t[to.a],
                b: t[to.b],
                c: t[to.c],
              })
            }),
          ),
        },
        decide=async fn(_, _, _) {
          looks()
          []
        },
      )
      (
        [lift.part()],
        _ => (),
        async fn(t, hands) {
          let trunk = hands.trunk(t)
          let by = t
            .door()
            .signed_in(porter, hands.a, until=start.plus(@m.days(1)))
          lets_through(
            () => ignore(t.app().dispatch(lift, by~, [lift.f.trunk.to(trunk)])),
            "not_found",
          )
        },
      )
    },
  },
  {
    at: "what the other side answers",
    asking: (told, _) => {
      let to = trunk_row.f.to
      let fetch : @m.Process[Trunk, Found_] = trunk_row_pen.process(
        "Fetch",
        state=t => t.fetching,
        starts=[Out],
        sends=_ => [],
        retry=@m.retry(times=5, within=@m.minutes(10)),
        receipt=c => {
          who: c.refers("who_id", porter_row.name),
          other: c.refers_opt("other_id", porter_row.name),
        },
        completed=(p, t, e) => {
          let back = t.moves(
            trunk_row.f.fetching,
            from=[Out, Lost_],
            to=Back,
            or_refuse=not_so,
          )
          let says = told.asks({
            first: t[to.first],
            a: e.answer(p.who),
            b: t[to.b],
            c: e.answer(p.other),
          })
          @m.when(
            says,
            trunk_row_pen.apply(back, more=[
              t.set(trunk_row.f.said, @m.lit("counts")),
            ]),
          ).otherwise(trunk_row_pen.apply(back))
        },
        failed=(t, _) => {
          @m.always(
            trunk_row_pen.apply(
              t.moves(
                trunk_row.f.fetching,
                from=[Out, Lost_],
                to=Back,
                or_refuse=not_so,
              ),
            ),
          )
        },
        unknown=Lost_,
        look_up=@m.never_look_up(why="nobody can be asked"),
        turned=@m.turned_only_recorded(why="nobody goes by it"),
      )
      (
        [fetch.part(), fetch_it.part()],
        _ => (),
        async fn(t, hands) {
          let trunk = t
            .app()
            .dispatch(fetch_it, by=@m.not_signed_in, [
              fetch_it.f.first.to(hands.counts),
              fetch_it.f.a.to(hands.a),
              fetch_it.f.b.to(hands.b),
            ])
            .born(trunk_row)[0]
          t.answers(
            fetch,
            trunk,
            Completed([fetch.f.who.to(hands.a), fetch.f.other.to(hands.c)]),
          )
          t.rows(trunk_row)[0][trunk_row.f.said] == "counts"
        },
      )
    },
  },
]

///|
/// Every place with every way to tell the id: where he counts, told by the one or by the other, and where he
/// does not. All of them are tried, so that one run shows each that goes wrong.
async test "whoever it may come to is held, wherever it is asked whether he counts" {
  let wrong = []
  let tried = async fn(
    store : @app.Store,
    place : Placed_,
    told : Told_,
    counts : Bool,
    third : Bool,
  ) {
    let opened : Ref[@trial.Trial?] = Ref(None)
    let free : Ref[Array[String]?] = Ref(None)
    // Whom somebody else could change now.
    let looks = async fn() {
      guard opened.val is Some(t) else { return }
      let driver = t.under().env.driver
      guard driver.dialect() is Postgres else { return }
      free.val = Some(
        driver
        .query("SELECT \"id\" FROM \"Porter\" FOR NO KEY UPDATE SKIP LOCKED", [])
        .map(row => if row.get_at(0) is Some(Text(id)) { id } else { "" }),
      )
    }
    let (parts, wires, asked) = (place.asking)(told, looks)
    let modules = [
      @m.module_(
        "m",
        [
          porter_row.part(),
          helper_row.part(),
          stand_row.part(),
          trunk_row.part(),
          ..parts,
        ],
        wires~,
      ),
    ]
    let t = @trial.Trial::open(modules, store~, starts_at=start)
    opened.val = Some(t)
    let one = async fn(open) {
      t.seed(porter_row, [@trial.holds(porter_row.f.open, open)])
    }
    let (a, b) = (one(true), one(false))
    let c = if third { Some(if counts { a } else { b }) } else { None }
    let found = asked(t, { a, b, c, counts, })
    let ends = t.loose_ends().unlocked
    t.close()
    if found != counts {
      fail("it is \{found}")
    }
    if ends is [_, ..] {
      fail(ends.join(", "))
    }
    if counts &&
      (third || !(told is WhereThereIs)) &&
      free.val is Some(free) &&
      free.contains(a.text(@kernel.Cap::mint())) {
      fail("he counts, and somebody else could change that before it is done")
    }
  }
  for p, place in every_place {
    for k, told in each_told {
      for n, how in [(true, false), (true, true), (false, true)] {
        let on = async fn(store, on) {
          tried(store, place, told.1, how.0, how.1) catch {
            error =>
              wrong.push(
                "\{on}, \{place.at}, \{told.0}, \{n}: \{told_of(error)}",
              )
          }
        }
        on(@app.sqlite(":memory:"), "SQLite")
        @bench.on_postgres("one_or_other_\{p}_\{k}_\{n}", async fn(url) {
          on(@app.postgres(url), "PostgreSQL")
        })
      }
    }
  }
  if wrong is [_, ..] {
    fail(wrong.join("\n"))
  }
}

///|
struct Leaving {
  porter : @m.Field[Leaving, @m.Id[Porter], @m.Told]
}

///|
/// Afterwards he counts no longer.
let goes_away : @m.Interaction[Leaving, Unit, @m.System] = @m.interaction(
  "Leaves",
  who=@m.system,
  outcome=@m.done(),
  i => {
    porter: i.arg_id(
      "porter_id",
      porter_row.name,
      @m.anyones().on_its_own(why="he goes himself"),
    ),
  },
)

///|
fn goes_away_rules(
  i : Leaving,
  _ : @m.Me[Leaving, @m.System],
) -> Array[@m.Step[Leaving]] {
  [
    @m.at(porter_row, e => @m.by_id(e[i.porter]), (p, _) => {
      @m.always(porter_row_pen.apply(p.set(porter_row.f.open, @m.lit(false))))
    }),
  ]
}

///|
/// He is asked about and counts; then another connection makes him count no longer; then what he was asked
/// for is written. The other has to wait until that is done: on SQLite for the whole dispatch, on PostgreSQL
/// for his row. Here nothing else would tell, for the database is asked in one go, before the engine works
/// anything out.
async test "whoever counts when he is asked about still does when it is done, though another says he does not meanwhile" {
  let wrong = []
  let tried = async fn(store : @app.Store, place : Placed_, told : Told_) {
    let going : Ref[async () -> Unit] = Ref(() => ())
    let (parts, wires, asked) = (place.asking)(told, () => (going.val)())
    let t = @trial.Trial::open(
      [
        @m.module_(
          "m",
          [
            porter_row.part(),
            helper_row.part(),
            stand_row.part(),
            trunk_row.part(),
            goes_away.part(),
            ..parts,
          ],
          wires=w => {
            w.when_asked(goes_away, goes_away_rules)
            wires(w)
          },
        ),
      ],
      store~,
      starts_at=start,
    )
    let one = async fn(open) {
      t.seed(porter_row, [@trial.holds(porter_row.f.open, open)])
    }
    let (a, b, c) = (one(true), one(false), one(true))
    let hands = { a, b, c: Some(c), counts: true, }
    // Whom it comes to. `a` is the caller himself in some places, and is held as such.
    let he = if told is OneOfTwo { a } else { c }
    let order = []
    let mut counted = false
    @async.with_task_group(async fn(group) {
      going.val = async fn() {
        // A trial decides everything twice, to see that it comes to the same.
        going.val = () => ()
        group.spawn_bg(async fn() {
          ignore(
            t
            .app()
            .dispatch(goes_away, by=t.door().system("the clerk"), [
              goes_away.f.porter.to(he),
            ]),
          )
          order.push("he left")
        })
        // Time enough for the other, if it need not wait.
        for _ in 0..<30 {
          if order is [_, ..] {
            break
          }
          @async.sleep(10)
        }
        order.push("it is about to be written")
      }
      counted = asked(t, hands)
    })
    let open = t.row(porter_row, he).unwrap()[porter_row.f.open]
    t.close()
    assert_eq(order, ["it is about to be written", "he left"])
    assert_eq((counted, open), (true, false))
  }
  for p, place in every_place {
    guard [
      "whether the caller counts", "whether he may act for another", "whose row it is",
    ].contains(place.at) else {
      continue
    }
    for k, told in each_told {
      let on = async fn(store, on) {
        tried(store, place, told.1) catch {
          error =>
            wrong.push("\{on}, \{place.at}, \{told.0}: \{told_of(error)}")
        }
      }
      on(@app.sqlite(":memory:"), "SQLite")
      @bench.on_postgres("leaves_meanwhile_\{p}_\{k}", async fn(url) {
        on(@app.postgres(url), "PostgreSQL")
      })
    }
  }
  if wrong is [_, ..] {
    fail(wrong.join("\n"))
  }
}
