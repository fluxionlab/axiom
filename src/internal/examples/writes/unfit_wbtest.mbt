// What is found wrong while something is declared, in every place it can be written down in on its way to
// whoever opens the application. Each of these opened once, or would have.

///|
/// What is declared here for its mistakes alone has nothing to hand on.
struct Any_ {
  unit : Unit
}

///|
fn[I] nothing(_ : I) -> Any_ {
  { unit: (), }
}

///|
struct Chest {
  mine : @m.Field[Chest, @m.Id[User], @m.Stamped]
  n : @m.Field[Chest, Int64, @m.Mutable]
  day : @m.Field[Chest, @m.Time?, @m.Mutable]
}

///|
let chest_pen : @m.Pen[Chest] = @m.pen(@m.name("Chest"), c => {
  mine: c.caller("mine", user.name),
  n: c.mutable("n", @m.int),
  day: c.mutable("day", @m.opt(@m.time)),
})

///|
let chest : @m.Entity[Chest] = chest_pen.entity()

///|
let no_chest : @m.Refusal = @m.refusal("no_chest", status=404)

///|
struct Where {
  chest : @m.Field[Where, @m.Id[Chest], @m.Link]
  note : @m.Field[Where, Int64, @m.Fixed]
}

///|
/// Names a row, and nothing in it is personal.
let where_ : @m.Group[Where] = @m.group("Where", c => {
  chest: c.refers("chest_id", chest.name),
  note: c.col("note", @m.int),
})

///|
/// A column that belongs to one entity.
let counted : @m.Group[Any_] = @m.group("Counted", c => {
  nothing(c.mutable("n", @m.int))
})

///|
/// Says itself whose it is.
let owned : @m.Group[Any_] = @m.group("Owned", c => {
  let by = c.refers("by_id", user.name)
  let text = c.col("text", @m.personal(@m.text(least=0, most=9)))
  nothing(c.held_by(text, by))
})

///|
/// A group within a group, and that one is wrong.
let around : @m.Group[Any_] = @m.group("Around", c => {
  let at : @m.Placed[Any_, Any_, @m.Fixed] = c.group("at", owned)
  nothing(at)
})

///|
fn asked(items : (@m.Asks[Any_, User]) -> Any_) -> @m.Part {
  taking(items).part()
}

///|
fn taking(
  items : (@m.Asks[Any_, User]) -> Any_,
) -> @m.Interaction[Any_, Unit, User] {
  @m.interaction("Take", who=me, outcome=@m.done(), items)
}

///|
fn holding(columns : (@m.Columns[Any_]) -> Any_) -> @m.Part {
  @m.pen(@m.name("Holder"), columns).entity().part()
}

///|
/// Read through, and nobody says what to answer where it is not there.
fn[U] read_through(i : @m.Asks[Any_, U]) -> Any_ {
  nothing(i.arg_row("chest", chest.name))
}

///|
fn[U] in_a_group(i : @m.Asks[Any_, U]) -> Any_ {
  let at : @m.Placed[Any_, Where, @m.Told] = i.group("at", where_)
  nothing(at)
}

///|
fn[U] nobodys(i : @m.Asks[Any_, U]) -> Any_ {
  let at : @m.Placed[Any_, Any_, @m.Told] = i.group("n", plain)
  nothing(at.held_by_itself())
}

///|
fn by_no_key(i : @m.Asks[Any_, User]) -> Any_ {
  nothing(i.protects(chest, c => [c.n.col()], by=c => [c.n.col()]))
}

///|
let plain : @m.Group[Any_] = @m.group("Plain", c => nothing(c.col("n", @m.int)))

///|
let line : @m.Record[Any_] = @m.record(@m.anyone, read_through)

///|
enum Going {
  Asked
  Unclear_
  Went
  Stayed
}

///|
impl @m.Choice for Going with fn text(self) {
  match self {
    Asked => "asked"
    Unclear_ => "unclear"
    Went => "went"
    Stayed => "stayed"
  }
}

///|
impl @m.State for Going with fn next(self) {
  match self {
    Asked => [Unclear_, Went, Stayed]
    Unclear_ => [Went, Stayed]
    Went | Stayed => []
  }
}

///|
struct Crate {
  going : @m.Field[Crate, Going, @m.Staged]
}

///|
let crate_pen : @m.Pen[Crate] = @m.pen(@m.name("Crate"), c => {
  going: c.state("going", all=[Going::Asked, Unclear_, Went, Stayed], born=[
    Asked,
  ]),
})

///|
let crate : @m.Entity[Crate] = crate_pen.entity()

///|
struct Label {
  word : @m.Field[Label, String, @m.Fixed]
}

///|
let label_pen : @m.Pen[Label] = @m.pen(@m.name("Label"), c => {
  word: c.col("word", public_(@m.text(least=0, most=3))),
})

///|
let label : @m.Entity[Label] = label_pen.entity()

///|
struct Pattern {
  n : @m.Field[Pattern, Int64, @m.Fixed]
}

///|
/// Two groups may be declared with the same columns, and are two all the same.
fn pattern(name : String) -> @m.Group[Pattern] {
  @m.group(name, c => { n: c.col("n", @m.int), })
}

///|
struct Tray {
  first : @m.Placed[Tray, Pattern, @m.Fixed]
  now : @m.Placed[Tray, Pattern, @m.Mutable]
}

///|
let tray_pen : @m.Pen[Tray] = @m.pen(@m.name("Tray"), c => {
  first: c.group("first", pattern("Shelf")),
  now: c.mutable_group("now", pattern("Table")),
})

///|
let tray : @m.Entity[Tray] = tray_pen.entity()

///|
/// Makes a row of a word its column does not take.
fn[H, V] long_word() -> @m.Effect[H, V] {
  label_pen.born(_ => [label.f.word.to("far too long")])
}

///|
fn[E, V] too_long(host : @m.Entity[E]) -> @m.Step[V] {
  @m.at(host, _ => @m.own_row(), (_, _) => {
    @m.always(label_pen.births(_ => [label.f.word.to("far too long")]))
  })
}

///|
fn[V] goes(
  p : @m.Host[Crate, V],
  to : Going,
  more~ : Array[@m.Effect[Crate, V]] = [],
) -> @m.Cases[Crate, V] {
  @m.always(
    crate_pen.apply(
      p.moves(crate.f.going, from=[Asked, Unclear_], to~, or_refuse=moved_on),
      more~,
    ),
  )
}

///|
fn send(
  receipt : (@m.Receipt[Any_]) -> Any_,
  more~ : Array[@m.Effect[Crate, @m.Answer[Crate, Any_]]] = [],
) -> @m.Part {
  crate_pen
  .process(
    "Send",
    state=p => p.going,
    starts=[Asked],
    sends=_ => [],
    retry=@m.retry(times=5, within=@m.minutes(10)),
    receipt~,
    completed=(_, p, _) => goes(p, Went, more~),
    failed=(p, _) => goes(p, Stayed),
    unknown=Unclear_,
    look_up=@m.look_up_every(@m.minutes(5)),
    turned=@m.turned_only_recorded(why="nobody takes it back"),
  )
  .part()
}

///|
/// Whoever may ask once his credentials say what `ty` is.
fn[T] saying(ty : @m.Type[T]) -> @m.Who[User] {
  let claimed = @m.claim("line", ty)
  @m.callers("sayer", of=user, live=me => {
    [(me.claim(claimed).known(_ => @m.lit(true), if_none=false), moved_on)]
  })
}

///|
struct Looks {
  id : @m.Field[Looks, @m.Id[Chest], @m.Shown]
}

///|
/// The chests of whoever asks, or of `to`.
fn looking(
  more : (@m.Wants[Looks, Chest]) -> Unit,
  to~ : @m.Who[User] = me,
) -> @m.Query[Looks] {
  let own = @m.grant(
    "own",
    of=chest,
    to~,
    allows=(c, me) => c[chest.f.mine].equals(me.id()),
    shows=c => [c.n.see()],
  )
  @m.query("Look", of=chest, under=[own], at_most=1, q => {
    more(q)
    { id: q.id(), }
  })
}

///|
/// A payload the clock can give, and rules for it that stand elsewhere.
fn wired(held : Bool) -> Array[@m.Module] {
  let opened = ringing("times", _ => [])
  [
    @m.module_("wiring", [bell.part()], wires=w => {
      w.when_asked(opened, (i, _) => [notes(i)])
    }),
    ..if held {
      [@m.module_("holding", [opened.part()])]
    } else {
      []
    },
  ]
}

///|
/// This is done when a chest is due, and `held` says which parts there are of the timer.
fn lapsing(
  held : (@m.Timer[Chest]) -> Array[@m.Part],
  does : @m.Step[@m.Answer[Chest, @m.Due]],
) -> Array[@m.Module] {
  let lapse = @m.timer("Lapse", of=chest, at=c => c.day, while_=_ => {
    @m.lit(true)
  })
  [
    @m.module_("m", [user.part(), chest.part(), label.part(), ..held(lapse)], wires=w => {
      w.on(lapse.due(), [does])
    }),
  ]
}

///|
/// A rule on every new chest asks whether the one whose it is counts.
fn whether_he_counts(who : @m.Who[User]) -> Array[@m.Module] {
  [
    @m.module_("m", [user.part(), chest.part()], wires=w => {
      w.on(chest.born(), [
        @m.at(chest, _ => @m.own_row(), (h, _) => {
          @m.when(who.is_live(h[chest.f.mine]), @m.skip(why="he counts")).otherwise(
            @m.skip(why="he does not"),
          )
        }),
      ])
    }),
  ]
}

///|
fn by_his_credentials(who : String, claim : String) -> Array[String] {
  [
    "C40 \{who}: live= asks claim \{claim}, which cannot be asked for somebody else: is_live cannot be used",
  ]
}

///|
/// What is wrong, by what is told of it and the modules it is in.
fn unfit() -> Array[(String, Array[@m.Module], Array[String])] {
  let one = (part : @m.Part) => {
    [@m.module_("m", [user.part(), chest.part(), part])]
  }
  // Where there is something outside, that nobody looks at what came to nothing is said too.
  let going = (part : @m.Part) => {
    [
      @m.module_("m", [
        user.part(),
        chest.part(),
        crate.part(),
        label.part(),
        part,
        @m.unfinished_only_kept(why="nobody looks").part(),
      ]),
    ]
  }
  let wires = (wires : (@m.Wiring) -> Unit) => {
    [@m.module_("m", [user.part(), crate.part(), label.part()], wires~)]
  }
  let no_answer = (at : String) => {
    [
      "C30 \{at}.chest: is read through, and nobody says what to answer when that Chest is not there: missing=..",
    ]
  }
  let names_a_row = (at : String) => {
    [
      "C60 \{at}.at: Where.chest_id names a row, and a payload says whose that row has to be: take it out of the group and ask for it with arg_id(..) or arg_row(..)",
    ]
  }
  let for_one_entity = (at : String) => {
    "C60 \{at}: a group holds plain columns and references, col(..) and refers(..): states, stamps, counted and computed columns belong to one entity, and whether a column may change is said where the group is placed, group(..) or mutable_group(..)"
  }
  let not_for_a_group = [for_one_entity("Counted.n")]
  let says_whose = "C60 Owned.text: whose it is is said where the group is placed, group(..).held_by(..), and not in the group"
  let nobodys_words = (at : String) => {
    ["C18 \{at}.n: is said to be somebody's, and nothing in Plain is personal"]
  }
  let too_long_words = (at : String) => {
    [
      "C3 \{at}: Label.word is given a value that is not text of at most 3 characters",
    ]
  }
  let of_no_key = (at : String) => {
    ["C2 \{at}: it reads a Chest by (n), which is not one of its keys"]
  }
  let elsewhere = [
    "C1 Ring: module wiring gives it rules, and it is no part of that module: they would never be done. Give them with when_asked in the module that holds it",
  ]
  [
    // ---- a module
    ("rules for an interaction of another module", wired(true), elsewhere),
    ("rules for an interaction of no module", wired(false), elsewhere),
    // ---- a payload, and records wherever a type can stand
    ("a payload", one(asked(read_through)), no_answer("Take")),
    (
      "a record in a payload",
      one(asked(i => nothing(i.arg("line", line.ty)))),
      no_answer("Take.line"),
    ),
    (
      "a list of records",
      one(asked(i => nothing(i.arg("lines", @m.list(line.ty))))),
      no_answer("Take.lines"),
    ),
    (
      "a record that may be left out",
      one(asked(i => nothing(i.arg("line", @m.opt(line.ty))))),
      no_answer("Take.line"),
    ),
    (
      "a record in a record",
      one(
        asked(i => {
          let outer : @m.Record[Any_] = @m.record(@m.anyone, i => {
            nothing(i.arg("inner", @m.list(line.ty)))
          })
          nothing(i.arg("line", outer.ty))
        }),
      ),
      no_answer("Take.line.inner"),
    ),
    (
      "a column of a record",
      one(holding(c => nothing(c.col("line", line.ty)))),
      no_answer("Holder.line"),
    ),
    (
      "a record in a group",
      one(
        holding(c => {
          let kept : @m.Group[Any_] = @m.group("Lined", c => {
            nothing(c.col("line", line.ty))
          })
          let at : @m.Placed[Any_, Any_, @m.Fixed] = c.group("at", kept)
          nothing(at)
        }),
      ),
      no_answer("Holder.at_line"),
    ),
    (
      "a record in an answer",
      going(send(c => nothing(c.col("line", line.ty)))),
      no_answer("Send.line"),
    ),
    (
      "a setting that is a record",
      one(@m.setting("lines", line.ty).part()),
      no_answer("lines"),
    ),
    (
      "a record a query is given",
      one(looking(q => ignore(q.arg("line", line.ty))).part()),
      no_answer("Look.line"),
    ),
    (
      "a claim that is a record",
      one(
        {
          let act : @m.Interaction[Any_, Unit, User] = @m.interaction(
            "Say",
            who=saying(line.ty),
            outcome=@m.done(),
            nothing,
          )
          act.part()
        },
      ),
      no_answer("claim line"),
    ),
    (
      "a claim only a query asks for",
      one(looking(_ => (), to=saying(line.ty)).part()),
      no_answer("claim line"),
    ),
    (
      "a claim of whoever sees what came to nothing",
      [
        @m.module_("m", [
          user.part(),
          chest.part(),
          crate.part(),
          label.part(),
          send(c => nothing(c.col("n", @m.int))),
          @m.unfinished_goes_to(saying(line.ty)).part(),
        ]),
      ],
      no_answer("claim line"),
    ),
    (
      "a claim only a rule asks for",
      whether_he_counts(saying(line.ty)),
      [..no_answer("claim line"), ..by_his_credentials("sayer", "line")],
    ),
    // ---- whether somebody counts who goes by what his credentials say
    (
      "a rule asks whether he counts",
      whether_he_counts(saying(@m.bool)),
      by_his_credentials("sayer", "line"),
    ),
    // ---- the other mistakes of a payload, in the interaction and in a record
    (
      "an answer that is never given",
      one(
        asked(i => {
          nothing(
            i.arg_row(
              "chest",
              chest.name,
              whose=@m.mine((c, me) => c[chest.f.mine].equals(me.id())),
              missing=no_chest,
            ),
          )
        }),
      ),
      [
        "C30 Take.chest: missing=no_chest is never the answer: whether the Chest is there is asked together with whose it is, and both are answered not_found. Leave missing= out; it is for anyones()",
      ],
    ),
    ("a row looked for by no key", one(asked(by_no_key)), of_no_key("Take")),
    ("a row that a group names", one(asked(in_a_group)), names_a_row("Take")),
    (
      "a row that a group names in a record",
      one(
        asked(i => {
          let r : @m.Record[Any_] = @m.record(@m.anyone, in_a_group)
          nothing(i.arg("line", r.ty))
        }),
      ),
      names_a_row("Take.line"),
    ),
    (
      "nothing personal in a payload",
      one(asked(nobodys)),
      nobodys_words("Take"),
    ),
    (
      "nothing personal in a record",
      one(
        asked(i => {
          let r : @m.Record[Any_] = @m.record(@m.anyone, nobodys)
          nothing(i.arg("line", r.ty))
        }),
      ),
      nobodys_words("Take.line"),
    ),
    // ---- groups, wherever one can be placed
    (
      "a reference that would change",
      one(
        holding(c => {
          let at : @m.Placed[Any_, Where, @m.Mutable] = c.mutable_group(
            "at", where_,
          )
          nothing(at)
        }),
      ),
      [
        "C60 Holder.at: Where.chest_id is a reference, and a reference never changes: place the group with group(..), or take the reference out of it",
      ],
    ),
    (
      "nothing personal in an entity",
      one(
        holding(c => {
          let at : @m.Placed[Any_, Any_, @m.Fixed] = c.group("n", plain)
          nothing(at.held_by_itself())
        }),
      ),
      nobodys_words("Holder"),
    ),
    (
      "a column that belongs to one entity, in an entity",
      one(
        holding(c => {
          let at : @m.Placed[Any_, Any_, @m.Fixed] = c.group("at", counted)
          nothing(at)
        }),
      ),
      not_for_a_group,
    ),
    (
      "the same in a payload",
      one(
        asked(i => {
          let at : @m.Placed[Any_, Any_, @m.Told] = i.group("at", counted)
          nothing(at)
        }),
      ),
      not_for_a_group,
    ),
    (
      "the same in a record",
      one(
        asked(i => {
          let r : @m.Record[Any_] = @m.record(@m.anyone, i => {
            let at : @m.Placed[Any_, Any_, @m.Told] = i.group("at", counted)
            nothing(at)
          })
          nothing(i.arg("line", r.ty))
        }),
      ),
      not_for_a_group,
    ),
    (
      "the same in an answer",
      going(
        send(c => {
          let at : @m.Placed[Any_, Any_, @m.Fixed] = c.group("at", counted)
          nothing(at)
        }),
      ),
      not_for_a_group,
    ),
    (
      "a group that says whose it is",
      one(
        holding(c => {
          let at : @m.Placed[Any_, Any_, @m.Fixed] = c.group("at", owned)
          nothing(at.held_by_itself())
        }),
      ),
      [says_whose],
    ),
    (
      "a group in a group",
      one(
        holding(c => {
          let at : @m.Placed[Any_, Any_, @m.Fixed] = c.group("at", around)
          nothing(at.held_by_itself())
        }),
      ),
      [
        says_whose,
        for_one_entity("Around.at_by_id"),
        for_one_entity("Around.at_text"),
      ],
    ),
    // ---- rules, wherever some can stand
    (
      "a rule of an interaction",
      {
        let take = taking(nothing)
        [
          @m.module_(
            "m",
            [user.part(), chest.part(), label.part(), take.part()],
            wires=w => {
              w.when_asked(take, (_, me) => {
                [
                  @m.at(
                    user,
                    _ => @m.by_id(me.id(), missing=@m.refuse(no_chest)),
                    (_, _) => {
                      @m.always(
                        label_pen.births(_ => [label.f.word.to("far too long")]),
                      )
                    },
                  ),
                ]
              })
            },
          ),
        ]
      },
      too_long_words("Take#1"),
    ),
    (
      "a rule of a timer",
      lapsing(lapse => [lapse.part()], too_long(chest)),
      too_long_words("m: Lapse due#1"),
    ),
    (
      "a rule of an answer",
      going(send(c => nothing(c.col("n", @m.int)), more=[long_word()])),
      too_long_words("Send completed#1"),
    ),
    (
      "a whole group written over one that is there",
      [
        @m.module_("m", [tray.part()], wires=w => {
          w.on(tray.born(), [
            @m.at(tray, _ => @m.own_row(), (h, e) => {
              @m.always(
                tray_pen.apply(h.takes(tray.f.now, e.whole(tray.f.first))),
              )
            }),
          ])
        }),
      ],
      [
        "C3 m: Tray born#1: Tray.now_n is given a value that is not of the group Table, but of Shelf",
      ],
    ),
    (
      "a rule of a birth",
      wires(w => w.on(crate.born(), [too_long(crate)])),
      too_long_words("m: Crate born#1"),
    ),
  ]
}

///|
/// All of them are tried, so that one run shows each that is not told.
test "whatever is wrong where it is declared is told, wherever it was written down" {
  let wrong = []
  for one in unfit() {
    let (about, modules, words) = one
    let said = @app.check_all(modules).map(f => "\{f}")
    for word in words {
      if !said.contains(word) {
        wrong.push("\{about}: not told\n  \{word}\nbut\n  \{said.join("\n  ")}")
      }
    }
    for word in said {
      if !words.contains(word) {
        wrong.push("\{about}: told besides\n  \{word}")
      }
    }
  }
  if wrong is [_, ..] {
    fail(wrong.join("\n"))
  }
}

///|
async test "none of them is opened" {
  let opened = []
  let on = async fn(
    store : @app.Store,
    at : String,
    one : (String, Array[@m.Module], Array[String]),
  ) {
    let (about, modules, words) = one
    let said = code(async fn() {
      @trial.Trial::open(modules, store~, starts_at=start).close()
    })
    if words.iter().any(word => !said.contains(word)) {
      opened.push("\{at}, \{about}: \{said}")
    }
  }
  // Each has a database of its own, so that one that is opened is not held up by what another left there.
  for n, one in unfit() {
    on(@app.sqlite(":memory:"), "SQLite", one)
    @bench.on_postgres("unfit_\{n}", async fn(url) {
      on(@app.postgres(url), "PostgreSQL", one)
    })
  }
  if opened is [_, ..] {
    fail(opened.join("\n"))
  }
}

///|
struct Unlisted {
  by : @m.Field[Unlisted, @m.Id[User], @m.Link]
  on : @m.Field[Unlisted, Bool, @m.Mutable]
  at : @m.Field[Unlisted, @m.Time, @m.Mutable]
}

///|
/// It is in no module of what follows.
let unlisted_pen : @m.Pen[Unlisted] = @m.pen(@m.name("Unlisted"), c => {
  by: c.refers("by_id", user.name),
  on: c.mutable("on", @m.bool),
  at: c.mutable("at", @m.time),
})

///|
let unlisted : @m.Entity[Unlisted] = unlisted_pen.entity()

///|
priv struct SeenUnlisted {
  id : @m.Field[SeenUnlisted, @m.Id[Unlisted], @m.Shown]
}

///|
struct Finds {
  it : @m.Field[Finds, @m.Id[Unlisted], @m.Told]
}

///|
/// By nothing else than this the entity is spoken of, so it is told of each or it is not told.
test "an entity in no module is told of whatever speaks of its rows" {
  let tell = (parts : Array[@m.Part], wires : (@m.Wiring) -> Unit) => {
    let kept = @m.unfinished_only_kept(why="nobody looks").part()
    let all = [user.part(), crate.part(), kept, ..parts]
    @app.check_all([@m.module_("m", all, wires~)]).map(f => "\{f}").join(" / ")
  }
  let by = (who : String) => {
    "C2 Unlisted: this entity is in no module, and is used by \{who}: list its part in one"
  }
  let f = unlisted.f
  let sees = @m.grant(
    "sees",
    of=unlisted,
    to=@m.anyone,
    allows=(r, _) => r[f.on],
    shows=u => [u.on.see()],
  )
  let all : @m.Query[SeenUnlisted] = @m.query(
    "All",
    of=unlisted,
    under=[sees],
    at_most=2,
    q => { id: q.id(), },
  )
  assert_eq(tell([all.part()], _ => ()), by("sees, All"))
  let late = @m.timer("Late", of=unlisted, at=l => l.at, while_=h => h[f.on])
  assert_eq(
    tell([late.part()], w => {
      w.on(late.due(), [
        @m.at(unlisted, _ => @m.own_row(), (_, _) => {
          @m.always(@m.skip(why="so"))
        }),
      ])
    }),
    by("Late, m: Late due#1"),
  )
  assert_eq(
    tell([], w => {
      w.on(unlisted.born(), [
        @m.at(user, e => @m.by_id(e[f.by]), (_, _) => {
          @m.always(@m.skip(why="so"))
        }),
      ])
    }),
    by("m: Unlisted born#1"),
  )
  let finds : @m.Interaction[Finds, Unit, @m.Anyone] = @m.interaction(
    "Find",
    who=@m.anyone,
    outcome=@m.done(),
    i => { it: i.arg_id("it", unlisted.name, @m.anyones()), },
    needs=(i, _) => {
      [
        @m.need(
          unlisted,
          e => @m.by_id(e[i.it]),
          (h, _) => h[f.on],
          or_refuse=moved_on,
        ),
      ]
    },
  )
  assert_eq(tell([finds.part()], _ => ()), by("Find, Find.it"))
}
