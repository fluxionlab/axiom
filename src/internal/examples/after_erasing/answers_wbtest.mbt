// What another system answers may be somebody's in every way it can be said whose it is; and whatever becomes of the
// answer, nothing of it is left once he is erased.

///|
struct Words_ {
  text : @m.Field[Words_, @m.Personal[String], @m.Fixed]
  more : @m.Field[Words_, @m.Personal[String?], @m.Fixed]
}

///|
let in_words : @m.Group[Words_] = @m.group("Words", c => {
  text: c.col("text", words),
  more: c.col("more", may_words),
})

///|
struct Heard {
  who : @m.Field[Heard, @m.Id[Guest], @m.Link]
  about : @m.Field[Heard, @m.Id[Note], @m.Link]
  says : @m.Field[Heard, @m.Personal[String], @m.Fixed]
  pin : @m.Field[Heard, @m.Personal[@m.Secret[String]], @m.Fixed]
  group : @m.Placed[Heard, Words_, @m.Fixed]
  refused : @m.Field[Heard, Bool, @m.Fixed]
}

///|
#derive(Debug)
priv enum Whose {
  /// The answer names him, in an item of this name.
  Named(String)
  /// It names a row, in an item of this name, and that is his.
  ThroughARow(String)
  /// The row it was sent for names him.
  TheHosts
  /// It was sent for himself.
  Himself
  /// One item is of whom it names, and a group of him the row is of that it names.
  OfTwo
}

///|
fn[E] heard(
  c : @m.Receipt[E, Heard],
  whose : Whose,
  of_host : (
    @m.Field[Heard, @m.Personal[String], @m.Fixed],
    @m.Placed[Heard, Words_, @m.Fixed],
  ) -> (
    @m.Field[Heard, @m.Personal[String], @m.Fixed],
    @m.Placed[Heard, Words_, @m.Fixed],
  ),
) -> Heard {
  let who = c.refers(
    if whose is Named(name) {
      name
    } else {
      "who_id"
    },
    guest.name,
  )
  let about = c.refers(
    if whose is ThroughARow(name) {
      name
    } else {
      "about_id"
    },
    note.name,
  )
  let says = c.col("says", words)
  let (says, group) = match whose {
    Named(_) => (c.held_by(says, who), c.group("group", in_words).held_by(who))
    ThroughARow(_) => {
      let his = about.then(note.f.guest)
      (c.held_by(says, his), c.group("group", in_words).held_by(his))
    }
    TheHosts | Himself => of_host(says, c.group("group", in_words))
    OfTwo =>
      (
        c.held_by(says, who),
        c.group("group", in_words).held_by(about.then(note.f.guest)),
      )
  }
  {
    who,
    about,
    says,
    pin: match whose {
      ThroughARow(_) => c.held_by(c.col("pin", pin), about.then(note.f.guest))
      _ => c.held_by(c.col("pin", pin), who)
    },
    group,
    refused: c.col("refused", @m.bool),
  }
}

///|
/// The process, and what becomes of an answer to it.
priv struct Asked {
  part : @m.Part
  answer : async (@trial.Trial, @m.Id[Note], @m.Id[Guest], @m.Reply[Heard]) -> Unit
  /// Whatever version is there now.
  told : async (@trial.Trial, @m.Id[Note], @m.Id[Guest], @m.Reply[Heard]) -> Unit
  f : Heard
}

///|
fn asked(whose : Whose, name~ : String = "AsksOfNote") -> Asked {
  if whose is Himself {
    let of_him : @m.Process[Guest, Heard] = guest_pen.process(
      "AsksGuest",
      state=g => g.going,
      starts=[Asking],
      sends=g => [g[guest.f.going].sent("going")],
      retry=@m.retry(times=3, within=@m.minutes(5)),
      receipt=c => {
        heard(c, whose, (says, group) => {
          (c.held_by_itself(says), group.held_by_itself())
        })
      },
      completed=(r, g, e) => {
        @m.when(e.answer(r.refused), @m.refuse(not_yet)).otherwise(
          guest_pen.apply(
            g.moves(
              guest.f.going,
              from=[Asking, Unclear],
              to=Went,
              or_refuse=gone,
            ),
          ),
        )
      },
      failed=(g, _) => {
        @m.always(
          guest_pen.apply(
            g.moves(
              guest.f.going,
              from=[Asking, Unclear],
              to=Stayed,
              or_refuse=gone,
            ),
          ),
        )
      },
      unknown=Unclear,
      look_up=@m.never_look_up(why="for this example"),
      turned=@m.turned_only_recorded(why="for this example"),
    )
    return {
      part: of_him.part(),
      f: of_him.f,
      answer: (t, _, who, reply) => t.answers(of_him, who, reply),
      told: (t, _, who, reply) => {
        t
        .app()
        .answered(
          of_him,
          by=t.door().system("the other side"),
          key="9.AsksGuest.5.Guest.\{who.text(@kernel.Cap::mint())}",
          reply,
        )
      },
    }
  }
  let of_note : @m.Process[Note, Heard] = note_pen.process(
    name,
    state=n => n.going,
    starts=[Asking],
    sends=n => [n[note.f.nr].sent("nr")],
    retry=@m.retry(times=3, within=@m.minutes(5)),
    receipt=c => {
      heard(c, whose, (says, group) => {
        (
          c.held_by_host(says, note.f.guest),
          c.group_held_by_host(group, note.f.guest),
        )
      })
    },
    completed=(r, n, e) => {
      @m.when(e.answer(r.refused), @m.refuse(not_yet)).otherwise(
        note_pen.apply(
          n.moves(note.f.going, from=[Asking, Unclear], to=Went, or_refuse=gone),
        ),
      )
    },
    failed=(n, _) => {
      @m.when(n[note.f.nr].at_least(@m.lit(100L)), @m.refuse(not_yet)).otherwise(
        note_pen.apply(
          n.moves(
            note.f.going,
            from=[Asking, Unclear],
            to=Stayed,
            or_refuse=gone,
          ),
        ),
      )
    },
    unknown=Unclear,
    look_up=@m.never_look_up(why="for this example"),
    turned=@m.turned_only_recorded(why="for this example"),
  )
  {
    part: of_note.part(),
    f: of_note.f,
    answer: (t, one, _, reply) => t.answers(of_note, one, reply),
    told: (t, one, _, reply) => {
      t
      .app()
      .answered(
        of_note,
        by=t.door().system("the other side"),
        key="10.AsksOfNote.4.Note.\{one.text(@kernel.Cap::mint())}",
        reply,
      )
    },
  }
}

///|
struct Arrives {
  digests : @m.Digests[Arrives]
  name : @m.Field[Arrives, @m.Personal[String], @m.Told]
  guests : @m.Appends[Arrives, Guest]
}

///|
/// For one that is seeded nothing is sent.
let arrives : @m.Interaction[Arrives, Unit, @m.System] = @m.interaction(
  "Arrives",
  who=@m.system,
  outcome=@m.done(),
  i => {
    digests: i.digests(@m.digest_key("told")),
    name: i.arg("name", words, only_noted=true),
    guests: i.appends(guest),
  },
  decide=(_, _, i) => {
    [
      guest_pen.row(i.guests, [
        guest.f.name.to(@m.Personal::of(Some("name"))),
        guest.f.presence.born(Presence::Here),
        guest.f.going.born(Asking),
      ]),
    ]
  },
)

///|
struct CallsOff {
  note : @m.Field[CallsOff, @m.Id[Note], @m.Told]
  guest : @m.Field[CallsOff, @m.Id[Guest], @m.Told]
}

///|
/// Nobody waits for the answer any more.
let calls_off : @m.Interaction[CallsOff, Unit, @m.System] = @m.interaction(
  "CallsOff",
  who=@m.system,
  outcome=@m.done(),
  i => {
    note: i.arg_id("note_id", note.name, @m.anyones()),
    guest: i.arg_id(
      "guest_id",
      guest.name,
      @m.anyones().on_its_own(why="for this example"),
    ),
  },
)

///|
fn calls_off_rules(
  i : CallsOff,
  _ : @m.Me[CallsOff, @m.System],
) -> Array[@m.Step[CallsOff]] {
  [
    @m.at(note, e => @m.by_id(e[i.note], missing=@m.refuse(gone)), (n, _) => {
      @m.always(
        note_pen.apply(
          n.moves(
            note.f.going,
            from=[Asking, Unclear],
            to=Stayed,
            or_refuse=gone,
          ),
        ),
      )
    }),
    @m.at(guest, e => @m.by_id(e[i.guest], missing=@m.refuse(gone)), (g, _) => {
      @m.always(
        guest_pen.apply(
          g.moves(
            guest.f.going,
            from=[Asking, Unclear],
            to=Stayed,
            or_refuse=gone,
          ),
        ),
      )
    }),
  ]
}

///|
fn asks_only(of : Asked) -> @m.Module {
  @m.module_(
    "asks",
    [
      guest.part(),
      note.part(),
      arrives.part(),
      takes.part(),
      leaves.part(),
      calls_off.part(),
      of.part,
      @m.unfinished_goes_to(@m.system).part(),
    ],
    wires=w => {
      w.when_asked(leaves, leaves_rules)
      w.when_asked(calls_off, calls_off_rules)
      w.compute(guest.f.latest, latest_note())
      w.compute(note.f.copied, name_of_him())
    },
  )
}

///|
/// What becomes of an answer.
#derive(Debug, Eq)
priv enum Fate {
  /// A rule refuses it.
  Refused
  /// Nobody waits for it any more, and it is not said what is to become of it then.
  Late
  /// Before it, it was said to have failed.
  Turned
  /// The other side has said something else before, and that is not done yet.
  Otherwise
  /// The other side says it once more.
  Again
  /// He is erased before it comes.
  Afterwards
  /// A version that was replaced has put it down, and it is refused once the new one comes to it.
  Older
  /// The same, and he is erased between the two.
  Between
}

///|
/// What is told of each. Until he is erased it is kept, but for what is only put on record, and for what comes after.
let fates : Array[(Fate, Array[String], Bool)] = [
  (Refused, ["not_yet"], true),
  (Late, ["done"], true),
  (Turned, ["done", "done"], false),
  (Otherwise, ["not_yet", "kept_for_review"], true),
  (Again, ["not_yet", "not_yet"], true),
  (Afterwards, ["not_yet"], false),
  (Older, ["kept_waiting", "not_yet"], true),
  (Between, ["kept_waiting", "not_yet"], false),
]

///|
async fn an_answer(
  store : @app.Store,
  whose : Whose,
  fate : Fate,
) -> (Array[String], Array[String], Array[String]) {
  let of = asked(whose)
  let t = opened(store, asks_only(of))
  let by = t.door().system("the desk")
  let him = t
    .app()
    .dispatch(arrives, by~, [arrives.f.name.to(@m.Personal::of("name"))])
    .born(guest)[0]
  let one = t
    .app()
    .dispatch(takes, by~, [
      takes.f.guest.to(him),
      takes.f.nr.to(1L),
      takes.f.fixed.to(@m.Personal::of("fixed")),
      takes.f.lines.to([]),
      takes.f.noted.to(@m.Personal::of(None)),
    ])
    .born(note)[0]
  let answer = (word : String, refused : Bool) => {
    let cells = [
      of.f.who.to(him),
      of.f.about.to(one),
      of.f.says.to(@m.Personal::of(word)),
      of.f.pin.to(@m.Personal::of(@m.Secret::of("\{word}-pin"))),
      of.f.refused.to(refused),
      of.f.group.col(in_words.f.text).to(@m.Personal::of("\{word}-text")),
      of.f.group.col(in_words.f.more).to(@m.Personal::of(Some("\{word}-more"))),
    ]
    @m.Reply::Completed(cells)
  }
  let hears = async fn(reply : @m.Reply[Heard]) {
    told(() => (of.answer)(t, one, him, reply))
  }
  let said = []
  match fate {
    Refused => said.push(hears(answer("w-a", true)))
    Late => {
      ignore(
        t
        .app()
        .dispatch(calls_off, by~, [
          calls_off.f.note.to(one),
          calls_off.f.guest.to(him),
        ]),
      )
      said.push(hears(answer("w-a", false)))
    }
    Turned => {
      said.push(hears(Failed(code="no", message="w-message")))
      said.push(hears(answer("w-a", false)))
    }
    Otherwise => {
      said.push(hears(answer("w-a", true)))
      said.push(hears(answer("w-b", false)))
    }
    Again => {
      said.push(hears(answer("w-a", true)))
      said.push(hears(answer("w-a", true)))
    }
    Afterwards => {
      erased(t, him)
      said.push(hears(answer("w-a", true)))
    }
    Older | Between => {
      let current = async fn(is_it : Bool) {
        ignore(
          t.under().env.driver.query(
            "UPDATE \"_Engine_\" SET \"fingerprint\" = \{if is_it { "substr(\"fingerprint\", 7)" } else { "'other ' || \"fingerprint\"" }} WHERE \"current\" = 1 RETURNING 1",
            [],
          ),
        )
      }
      // It is sent.
      t.pass(@m.minutes(0))
      current(false)
      said.push(told(() => (of.told)(t, one, him, answer("w-a", true))))
      current(true)
      if fate is Between {
        erased(t, him)
      }
      t.pass(@m.minutes(1))
      said.push(t.app().unfinished(by~).map(one => one.why).join(", "))
    }
  }
  let before = places(t, "w-")
  if fate is Late {
    // Nothing is to be done with it any more, and so its secret is not there.
    assert_eq(places(t, "-pin"), [])
  }
  if !(fate is (Afterwards | Between)) {
    erased(t, him)
  }
  let after = places(t, "w-")
  t.close()
  (said, before, after)
}

///|
let every_way : Array[Whose] = [
  Named("who_id"),
  Named("id"),
  ThroughARow("about_id"),
  ThroughARow("id"),
  TheHosts,
  Himself,
]

///|
async fn all_answers(
  store : async (async (@app.Store) -> Unit) -> Unit,
) -> Unit {
  for whose in every_way {
    for one in fates {
      let (fate, tells, kept) = one
      store(async fn(store) {
        let what = "\{@debug.to_string(whose)}, \{@debug.to_string(fate)}"
        let (said, before, after) = an_answer(store, whose, fate)
        assert_eq((what, said), (what, tells))
        assert_eq(
          (what, before),
          (what, if kept { ["_Personal_.value"] } else { [] }),
        )
        assert_eq((what, after), (what, []))
      })
    }
  }
}

///|
async test "sqlite: nothing of an answer is left once he is erased whose it is" {
  all_answers(run => run(@app.sqlite(":memory:")))
}

///|
async test "postgres: nothing of an answer is left once he is erased whose it is" {
  all_answers(run => {
    @bench.on_postgres("answers_of_his", async fn(url) {
      run(@app.postgres(url))
    })
  })
}

///|
/// A guest, and a note of his that is asked about.
async fn asked_about(
  t : @trial.Trial,
  nr : Int64,
) -> (@m.Id[Guest], @m.Id[Note]) {
  let by = t.door().system("the desk")
  let him = somebody(t, "name")
  let one = t
    .app()
    .dispatch(takes, by~, [
      takes.f.guest.to(him),
      takes.f.nr.to(nr),
      takes.f.fixed.to(@m.Personal::of("fixed \{nr}")),
      takes.f.lines.to([]),
      takes.f.noted.to(@m.Personal::of(None)),
    ])
    .born(note)[0]
  (him, one)
}

///|
async fn one_of_two(store : @app.Store) -> Unit {
  let of = asked(OfTwo)
  let t = opened(store, asks_only(of))
  let ann = somebody(t, "name")
  let (bob, his_note) = asked_about(t, 1L)
  assert_eq(
    told(() => {
      (of.answer)(
        t,
        his_note,
        ann,
        Completed([
          of.f.who.to(ann),
          of.f.about.to(his_note),
          of.f.says.to(@m.Personal::of("w-of-ann")),
          of.f.pin.to(@m.Personal::of(@m.Secret::of("w-pin-of-ann"))),
          of.f.group.col(in_words.f.text).to(@m.Personal::of("w-of-bob")),
          of.f.group.col(in_words.f.more).to(his("w-more-of-bob")),
          of.f.refused.to(true),
        ]),
      )
    }),
    "not_yet",
  )
  erased(t, ann)
  assert_eq(places(t, "w-of-ann"), [])
  assert_eq(places(t, "w-pin-of-ann"), [])
  assert_eq(places(t, "w-of-bob"), ["_Personal_.value"])
  assert_eq(places(t, "w-more-of-bob"), ["_Personal_.value"])
  erased(t, bob)
  assert_eq(places(t, "w-"), [])
  t.close()
}

///|
async test "sqlite: of an answer that is of two people only what is his goes with the one" {
  one_of_two(@app.sqlite(":memory:"))
}

///|
async test "postgres: of an answer that is of two people only what is his goes with the one" {
  @bench.on_postgres("answer_of_two", async fn(url) {
    one_of_two(@app.postgres(url))
  })
}

///|
/// What is sent is a number and no more.
async fn message_of_whom(store : @app.Store) -> Unit {
  let of = asked(TheHosts)
  let t = opened(store, asks_only(of))
  let (him, one) = asked_about(t, 100L)
  assert_eq(
    told(() => {
      (of.answer)(t, one, him, Failed(code="no", message="w-he is not in"))
    }),
    "not_yet",
  )
  assert_eq(places(t, "w-"), ["_Personal_.value"])
  erased(t, him)
  assert_eq(places(t, "w-"), [])
  t.close()
}

///|
async test "sqlite: what is said of a failure is of whom the row is of, whatever was sent" {
  message_of_whom(@app.sqlite(":memory:"))
}

///|
async test "postgres: what is said of a failure is of whom the row is of, whatever was sent" {
  @bench.on_postgres("message_of_whom", async fn(url) {
    message_of_whom(@app.postgres(url))
  })
}
