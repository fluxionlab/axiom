// What a reference that can change points at now: looked up by a rule, by a check and by whoever reads, while it is
// moved and while the row it points at changes.

///|
struct Dock {
  level : @m.Field[Dock, Int64, @m.Mutable]
  keeper : @m.Field[Dock, @m.Id[Person], @m.Link]
  word : @m.Field[Dock, @m.Personal[String], @m.Mutable]
  /// Either may be empty.
  mark : @m.Field[Dock, Int64?, @m.Mutable]
  nick : @m.Field[Dock, @m.Personal[String?], @m.Mutable]
  /// How many boats lie here, and how deep they go.
  boats : @m.Field[Dock, Int64, @m.Derived]
  depth : @m.Field[Dock, Int64, @m.Derived]
}

///|
let dock_name : @m.Name[Dock] = @m.name("Dock")

///|
let dock_pen : @m.Pen[Dock] = @m.pen(dock_name, c => {
  let keeper = c.refers("keeper_id", person.name)
  {
    level: c.mutable("level", @m.int),
    keeper,
    word: c.held_by(
      c.mutable("word", @m.personal(@m.text(least=1, most=9))),
      keeper,
    ),
    mark: c.mutable("mark", @m.opt(@m.int)),
    nick: c.held_by(
      c.mutable("nick", @m.personal(@m.opt(@m.text(least=1, most=9)))),
      keeper,
    ),
    boats: c.derived("boats", @m.int),
    depth: c.derived("depth", @m.int),
  }
})

///|
let dock : @m.Entity[Dock] = dock_pen.entity()

///|
struct Boat {
  /// Where it lies, and where it lay before, if anywhere.
  now : @m.Field[Boat, @m.Points[Dock], @m.Mutable]
  before : @m.Field[Boat, @m.Points[Dock]?, @m.Kept]
  depth : @m.Field[Boat, Int64, @m.Mutable]
  /// It always lies somewhere, and so there always is a level. Where it lay before there may be none.
  level : @m.Field[Boat, Int64, @m.Derived]
  level_before : @m.Field[Boat, Int64?, @m.Derived]
  word : @m.Field[Boat, @m.Personal[String], @m.Derived]
  mark_before : @m.Field[Boat, Int64?, @m.Derived]
  nick_before : @m.Field[Boat, @m.Personal[String]?, @m.Derived]
  seen : @m.Field[Boat, Int64, @m.Kept]
  phase : @m.Field[Boat, Phase, @m.Staged]
}

///|
let too_deep : @m.Refusal = @m.refusal("too_deep")

///|
/// `bound`: it never goes deeper than the water is where it lies.
fn boat_of(bound : Bool) -> @m.Pen[Boat] {
  @m.pen(
    @m.name("Boat"),
    c => {
      now: c.mutable("now_id", @m.points_to(dock.name, why="it sails")),
      before: c.kept(
        "before_id",
        @m.opt(@m.points_to(dock.name, why="it sails")),
        starts=None,
      ),
      depth: c.mutable("depth", @m.int),
      level: c.derived("level", @m.int),
      level_before: c.derived("level_before", @m.opt(@m.int)),
      word: c.derived("word", @m.personal(@m.text(least=1, most=9))),
      mark_before: c.derived("mark_before", @m.opt(@m.int)),
      nick_before: c.derived(
        "nick_before",
        @m.opt(@m.personal(@m.text(least=1, most=9))),
      ),
      seen: c.kept("seen", @m.int, starts=-1L),
      phase: c.state("phase", all=[In, Out], born=[In]),
    },
    checks=f => {
      if bound {
        [@m.check(x => x[f.depth].at_most(x[f.level]), or_refuse=too_deep)]
      } else {
        []
      }
    },
  )
}

///|
struct Moors {
  boat : @m.Field[Moors, @m.Id[Boat], @m.Told]
  dock : @m.Field[Moors, @m.Id[Dock], @m.Told]
  n : @m.Field[Moors, Int64, @m.Told]
}

///|
/// What can be done to boats and docks. `bound`: a boat never goes deeper than the water is, and the docks count
/// those that lie there. Without it they count those that lay there before, and only whoever looks how deep it is
/// goes by the dock.
priv struct Harbour {
  boat : @m.Entity[Boat]
  all : Array[Ruled[Moors]]
  levels : @m.Query[Depths]
  module_ : @m.Module
}

///|
struct Depths {
  level : @m.Field[Depths, Int64, @m.Shown]
  before : @m.Field[Depths, Int64?, @m.Shown]
  word : @m.Field[Depths, @m.Personal[String], @m.Shown]
  mark : @m.Field[Depths, Int64?, @m.Shown]
  nick : @m.Field[Depths, @m.Personal[String]?, @m.Shown]
}

///|
fn Harbour::new(bound : Bool) -> Harbour {
  let boat_pen = boat_of(bound)
  let boat = boat_pen.entity()
  let f = boat.f
  let on_a_boat = (name : String, does : (Moors) -> Array[@m.Step[Moors]]) => {
    let asked : @m.Interaction[Moors, Unit, @m.System] = @m.interaction(
      name,
      who=@m.system,
      outcome=@m.done(),
      i => {
        boat: i.arg_id("boat_id", boat.name, @m.anyones()),
        dock: i.arg_id(
          "dock_id",
          dock.name,
          @m.anyones().on_its_own(why="it need not lie there"),
        ),
        n: i.arg("n", @m.int),
      },
    )
    Ruled::{ asked, does, }
  }
  let the_boat = (
    i : Moors,
    place : Int32?,
    does : (@m.Host[Boat, Moors], @m.Event[Boat, Moors]) -> Array[
      @m.Effect[Boat, Moors],
    ],
  ) => {
    @m.at(boat, e => @m.by_id(e[i.boat]), (x, e) => {
      let all = does(x, e)
      at_place(
        boat_pen,
        place,
        @m.always(boat_pen.apply(all[0], more=all[1:].to_owned())),
      )
    })
  }
  let the_dock = (
    i : Moors,
    place : Int32?,
    does : (@m.Host[Dock, Moors], @m.Event[Dock, Moors]) -> @m.Effect[
      Dock,
      Moors,
    ],
  ) => {
    @m.at(dock, e => @m.by_id(e[i.dock]), (x, e) => {
      at_place(boat_pen, place, @m.always(dock_pen.apply(does(x, e))))
    })
  }
  let there = (i : Moors, x : @m.Host[Boat, Moors], e : @m.Event[Boat, Moors]) => {
    x.set(f.now, e[i.dock].pointer())
  }
  let all = [
    on_a_boat("Sails", i => [the_boat(i, None, (x, e) => [there(i, x, e)])]),
    // It keeps in mind where it was.
    on_a_boat("SailsOn", i => {
      [
        the_boat(i, None, (x, e) => {
          [there(i, x, e), x.set(f.before, @m.some(x[f.now]))]
        }),
      ]
    }),
    // In the layer after it sees how deep it is there.
    on_a_boat("SailsAndLooks", i => {
      [
        the_boat(i, None, (x, e) => {
          [there(i, x, e), x.moves(f.phase, from=[In], to=Out, or_refuse=taken)]
        }),
      ]
    }),
    on_a_boat("Looks", i => {
      [the_boat(i, None, (x, _) => [x.set(f.seen, x[f.level])])]
    }),
    // The one moves it and the other looks: whichever is said to be first is, wherever it is written.
    ..[("LooksOnceItHasSailed", 0, 1), ("LooksBeforeItSails", 1, 0)].map(w => {
      on_a_boat(w.0, i => {
        [
          the_boat(i, Some(w.1), (x, e) => [there(i, x, e)]),
          the_boat(i, Some(w.2), (x, _) => [x.set(f.seen, x[f.level])]),
        ]
      })
    }),
    // So with what it is about where it lies.
    ..[("LooksOnceItHasFallen", 1), ("LooksBeforeItFalls", -1)].map(w => {
      on_a_boat(w.0, i => {
        [
          the_boat(i, Some(w.1), (x, _) => [x.set(f.seen, x[f.level])]),
          the_dock(i, Some(0), (x, e) => x.set(dock.f.level, e[i.n])),
        ]
      })
    }),
    on_a_boat("Loads", i => {
      [the_boat(i, None, (x, e) => [x.set(f.depth, e[i.n])])]
    }),
    on_a_boat("Falls", i => {
      [the_dock(i, None, (x, e) => x.set(dock.f.level, e[i.n]))]
    }),
    on_a_boat("IsMarked", i => {
      [the_dock(i, None, (x, e) => x.set(dock.f.mark, @m.some(e[i.n])))]
    }),
    on_a_boat("IsUnmarked", i => {
      [the_dock(i, None, (x, _) => x.set(dock.f.mark, @m.none()))]
    }),
    on_a_boat("LosesItsNick", i => {
      [the_dock(i, None, (x, _) => x.set(dock.f.nick, @m.none().as_personal()))]
    }),
    on_a_boat("IsTakenDown", i => [the_dock(i, None, (x, _) => x.remove())]),
  ]
  let levels : @m.Query[Depths] = @m.query(
    "Levels",
    of=boat,
    under=[
      @m.grant("all", of=boat, to=@m.anyone, allows=(_, _) => @m.lit(true), shows=f => {
        [
          f.level.see(),
          f.level_before.see(),
          f.word.see(),
          f.mark_before.see(),
          f.nick_before.see(),
        ]
      }),
    ],
    at_most=9,
    q => {
      level: q.shows("level", f.level),
      before: q.shows("before", f.level_before),
      word: q.shows("word", f.word),
      mark: q.shows("mark", f.mark_before),
      nick: q.shows("nick", f.nick_before),
    },
  )
  let module_ = @m.module_(
    "harbour",
    [
      person.part(),
      dock.part(),
      boat.part(),
      goes_home.part(),
      levels.part(),
      ..all.map(i => i.asked.part()),
    ],
    wires=w => {
      w.when_asked(goes_home, goes_home_rules)
      all.each(i => i.wired(w))
      w.on(f.phase.enters(Out), [
        @m.at(boat, _ => @m.own_row(), (x, _) => {
          @m.always(boat_pen.apply(x.set(f.seen, x[f.level])))
        }),
      ])
      let by = if bound { f.now.pointed() } else { f.before.maybe_pointed() }
      w.compute(dock.f.boats, @m.count(boat, by~))
      w.compute(dock.f.depth, @m.sum(boat, by~, value=x => x[f.depth]))
      w.compute(f.level, @m.lookup(f.now.now_then(dock.f.level)))
      w.compute(f.word, @m.lookup(f.now.now_then(dock.f.word)))
      w.compute(
        f.level_before,
        @m.lookup(f.before.maybe_now_then(dock.f.level)),
      )
      w.compute(
        f.mark_before,
        @m.lookup(f.before.maybe_now_then_opt(dock.f.mark)),
      )
      w.compute(
        f.nick_before,
        @m.lookup(f.before.maybe_now_then_personal_opt(dock.f.nick)),
      )
    },
  )
  { boat, all, levels, module_, }
}

///|
struct GoesHome {
  person : @m.Field[GoesHome, @m.Id[Person], @m.Told]
}

///|
let goes_home : @m.Interaction[GoesHome, Unit, @m.System] = @m.interaction(
  "GoesHome",
  who=@m.system,
  outcome=@m.done(),
  i => { person: i.arg_id("person_id", person.name, @m.anyones()), },
)

///|
fn goes_home_rules(
  i : GoesHome,
  _ : @m.Me[GoesHome, @m.System],
) -> Array[@m.Step[GoesHome]] {
  [
    @m.at(person, e => @m.by_id(e[i.person]), (x, _) => {
      @m.always(
        person_pen.apply(
          x.moves(person.f.presence, from=[Here], to=Left, or_refuse=taken),
        ),
      )
    }),
  ]
}

///|
/// Two docks and a boat that lies at the first one.
priv struct Shore {
  its : Harbour
  t : @trial.Trial
  one : @m.Id[Dock]
  other : @m.Id[Dock]
  boat : @m.Id[Boat]
  keeper : @m.Id[Person]
}

///|
/// The one is five deep and the other nine, and the boat goes three deep.
async fn Harbour::shore(self : Harbour, t : @trial.Trial) -> Shore {
  let keeper = t.seed(person, [
    @trial.holds(person.f.no, 0L),
    @trial.holds(person.f.presence, Here),
  ])
  let at = async fn(level : Int64, mark : Int64?, nick : String?) {
    t.seed(dock, [
      @trial.holds(dock.f.level, level),
      @trial.holds(dock.f.keeper, keeper),
      @trial.holds(dock.f.word, @m.Personal::of("deep\{level}")),
      @trial.holds(dock.f.mark, mark),
      @trial.holds(dock.f.nick, @m.Personal::of(nick)),
    ])
  }
  let one = at(5L, Some(1L), Some("old"))
  let other = at(9L, None, None)
  let f = self.boat.f
  let boat = t.seed(self.boat, [
    @trial.holds(f.now, one.pointer()),
    @trial.holds(f.depth, 3L),
    @trial.holds(f.phase, In),
  ])
  { its: self, t, one, other, boat, keeper, }
}

///|
async fn Shore::does(
  self : Shore,
  name : String,
  dock : @m.Id[Dock],
  n : Int64,
) -> String {
  let what = self.its.all.iter().find_first(i => i.asked.name == name).unwrap().asked
  end_of(() => {
    ignore(
      self.t
      .app()
      .dispatch(what, by=self.t.door().system("the harbour"), [
        what.f.boat.to(self.boat),
        what.f.dock.to(dock),
        what.f.n.to(n),
      ]),
    )
  })
}

///|
/// What there is of the docks, and what the boat has seen.
async fn Shore::rows(self : Shore) -> String {
  let docks = []
  for id in [self.one, self.other] {
    docks.push(
      match self.t.row(dock, id) {
        Some(d) =>
          "\{d[dock.f.level]} deep \{d[dock.f.boats]}/\{d[dock.f.depth]}"
        None => "gone"
      },
    )
  }
  let is_ = self.t.row(self.its.boat, self.boat).unwrap()
  let at = if is_[self.its.boat.f.now] == self.one.pointer() {
    "the one"
  } else {
    "the other"
  }
  "\{docks.join(", ")}, at \{at}, seen \{is_[self.its.boat.f.seen]}"
}

///|
/// The same, and what a read is shown of the only boat there is.
async fn Shore::is_(self : Shore) -> String {
  let page = self.t
    .app()
    .ask(
      self.its.levels,
      by=self.t.door().visitor(until=start.plus(@m.days(1)), claims=[]),
      [],
    )
  let q = self.its.levels.f
  let shown = page.rows.map(r => {
    let word = match r[q.word] {
      Known(word) => word
      Erased => "erased"
    }
    "\{r[q.level]} \{r[q.before].map_or("-", n => "\{n}")} \{word}"
  })
  "\{self.rows()}, shown \{shown.join("; ")}"
}

///|
async test "what is looked up goes by where it points now, and so does what is counted there" {
  let its = Harbour::new(true)
  on_each("derived_harbour", [its.module_], async fn(t) {
    let s = its.shore(t)
    assert_eq(
      s.is_(),
      "5 deep 1/3, 9 deep 0/0, at the one, seen -1, shown 5 - deep5",
    )
    assert_eq(s.does("Looks", s.one, 0L), "done")
    assert_eq(s.does("SailsOn", s.other, 0L), "done")
    assert_eq(
      s.is_(),
      "5 deep 0/0, 9 deep 1/3, at the other, seen 5, shown 9 5 deep9",
    )
    // It is asked again wherever the one or the other changes: where it lies, how deep it goes, how deep it is.
    assert_eq(s.does("Loads", s.one, 7L), "done")
    assert_eq(s.does("Loads", s.one, 10L), "too_deep")
    assert_eq(s.does("Falls", s.other, 6L), "too_deep")
    assert_eq(s.does("Falls", s.one, 6L), "done")
    assert_eq(s.does("Sails", s.one, 0L), "too_deep")
    assert_eq(
      s.is_(),
      "6 deep 0/0, 9 deep 1/7, at the other, seen 5, shown 9 6 deep9",
    )
    assert_eq(s.does("Falls", s.one, 8L), "done")
    // What it sees in the layer after it was moved is where it was moved to.
    assert_eq(s.does("SailsAndLooks", s.one, 0L), "done")
    assert_eq(
      s.is_(),
      "8 deep 1/7, 9 deep 0/0, at the one, seen 8, shown 8 8 deep5",
    )
  })
}

///|
/// What a read is shown of the mark and the nick of where the boat lay before.
async fn Shore::before(self : Shore) -> String {
  let page = self.t
    .app()
    .ask(
      self.its.levels,
      by=self.t.door().visitor(until=start.plus(@m.days(1)), claims=[]),
      [],
    )
  let q = self.its.levels.f
  let shown = page.rows.map(r => {
    let nick = match r[q.nick] {
      Some(Known(nick)) => nick
      Some(Erased) => "erased"
      None => "-"
    }
    "\{r[q.mark].map_or("-", n => "\{n}")} \{nick}"
  })
  shown.join("; ")
}

///|
async test "where it points at none, and where what is there is empty, there is no value either way" {
  let its = Harbour::new(true)
  on_each("derived_harbour_empty", [its.module_], async fn(t) {
    let s = its.shore(t)
    // It lay nowhere before.
    assert_eq(s.before(), "- -")
    assert_eq(s.does("SailsOn", s.other, 0L), "done")
    assert_eq(s.before(), "1 old")
    // It goes with the row there, and that one may come to have none.
    assert_eq(s.does("IsMarked", s.one, 7L), "done")
    assert_eq(s.before(), "7 old")
    assert_eq(s.does("IsUnmarked", s.one, 0L), "done")
    assert_eq(s.before(), "- old")
    assert_eq(s.does("LosesItsNick", s.one, 0L), "done")
    assert_eq(s.before(), "- -")
    // It lay at the other one, which has never had either.
    assert_eq(s.does("SailsOn", s.one, 0L), "done")
    assert_eq(s.before(), "- -")
    assert_eq(s.does("IsMarked", s.other, 3L), "done")
    assert_eq(s.before(), "3 -")
  })
  // Of whoever is erased it is told that there was something, and only where there was.
  on_each("derived_harbour_empty_gone", [its.module_], async fn(t) {
    for had in [true, false] {
      let s = its.shore(t)
      let (from, to) = if had { (s.one, s.other) } else { (s.other, s.one) }
      if !had {
        assert_eq(s.does("Sails", from, 0L), "done")
      }
      assert_eq(s.does("SailsOn", to, 0L), "done")
      ignore(
        t
        .app()
        .dispatch(goes_home, by=t.door().system("the harbour"), [
          goes_home.f.person.to(s.keeper),
        ]),
      )
      let all = s.before().split("; ").map(x => x.to_owned()).collect()
      assert_true(
        all.contains(if had { "1 erased" } else { "- -" }),
        msg=all.join("; "),
      )
    }
  })
}

///|
async test "a row that is pointed at is not removed, and of whoever is erased nothing is looked up" {
  let its = Harbour::new(true)
  on_each("derived_harbour_gone", [its.module_], async fn(t) {
    let s = its.shore(t)
    assert_eq(s.does("IsTakenDown", s.one, 0L), "still_referenced")
    assert_eq(s.does("Sails", s.other, 0L), "done")
    // Nothing points at it any more.
    assert_eq(s.does("IsTakenDown", s.one, 0L), "done")
    assert_eq(
      s.is_(),
      "gone, 9 deep 1/3, at the other, seen -1, shown 9 - deep9",
    )
    ignore(
      t
      .app()
      .dispatch(goes_home, by=t.door().system("the harbour"), [
        goes_home.f.person.to(s.keeper),
      ]),
    )
    assert_eq(
      s.is_(),
      "gone, 9 deep 1/3, at the other, seen -1, shown 9 - erased",
    )
  })
}

///|
async test "whoever looks before it is moved sees what there was, and whoever looks after it what there is" {
  let its = Harbour::new(true)
  on_each("derived_harbour_order", [its.module_], async fn(t) {
    for one in [("LooksBeforeItSails", 5), ("LooksOnceItHasSailed", 9)] {
      let s = its.shore(t)
      assert_eq(s.does(one.0, s.other, 0L), "done")
      assert_eq(s.rows(), "5 deep 0/0, 9 deep 1/3, at the other, seen \{one.1}")
    }
    for one in [("LooksBeforeItFalls", 5), ("LooksOnceItHasFallen", 4)] {
      let s = its.shore(t)
      assert_eq(s.does(one.0, s.one, 4L), "done")
      assert_eq(s.rows(), "4 deep 1/3, 9 deep 0/0, at the one, seen \{one.1}")
    }
  })
}

///|
fn Shore::cause(self : Shore, what : (String, Bool, Int64)) -> @run.Cause {
  let cap = self.t.under().env.cap
  Asked(
    interaction=what.0,
    by={
      kind: System,
      name: "system",
      id: "the harbour",
      claims: [],
      layers: [],
      until: None,
    },
    cells={
      "boat_id": Text(self.boat.text()),
      "dock_id": Text((if what.1 { self.other } else { self.one }).text()),
      "n": Int(what.2),
    },
    seen={},
  )
}

///|
async fn Shore::by(
  self : Shore,
  engine : @engine.Engine,
  what : (String, Bool, Int64),
) -> String {
  ignore(@engine.dispatch(engine, self.cause(what))) catch {
    @run.Stop::Refused(why, ..) => return why.code
    error => raise error
  }
  "done"
}

///|
/// Two at once: what each does, told by its name, whether it is about the other dock, and with what number. `waits`:
/// the second cannot go on before the first is over.
priv struct AtOnce {
  bound : Bool
  first : (String, Bool, Int64)
  second : (String, Bool, Int64)
  waits : Bool
}

///|
let at_once : Array[AtOnce] = [
  // Without anything that counts. Whoever looks holds the boat and the dock it lies at.
  {
    bound: false,
    first: ("Looks", false, 0L),
    second: ("Sails", true, 0L),
    waits: true,
  },
  {
    bound: false,
    first: ("Sails", true, 0L),
    second: ("Looks", false, 0L),
    waits: true,
  },
  {
    bound: false,
    first: ("Looks", false, 0L),
    second: ("Falls", false, 1L),
    waits: true,
  },
  {
    bound: false,
    first: ("Falls", false, 1L),
    second: ("Looks", false, 0L),
    waits: true,
  },
  {
    bound: false,
    first: ("Looks", false, 0L),
    second: ("Falls", true, 1L),
    waits: false,
  },
  // Whoever only moves it holds neither the dock it leaves nor the one it comes to.
  {
    bound: false,
    first: ("Sails", true, 0L),
    second: ("Falls", false, 1L),
    waits: false,
  },
  {
    bound: false,
    first: ("Sails", true, 0L),
    second: ("Falls", true, 1L),
    waits: false,
  },
  // Whoever looks after it was moved holds the one it has come to, and not the other.
  {
    bound: false,
    first: ("SailsAndLooks", true, 0L),
    second: ("Falls", true, 1L),
    waits: true,
  },
  {
    bound: false,
    first: ("Falls", true, 1L),
    second: ("SailsAndLooks", true, 0L),
    waits: true,
  },
  // Where it lay has been held as well: what it reads later is held beforehand as far as it can be told by
  // what there is.
  {
    bound: false,
    first: ("SailsAndLooks", true, 0L),
    second: ("Falls", false, 1L),
    waits: true,
  },
  // Where they are counted, and it never goes deeper than it may, both docks are held.
  {
    bound: true,
    first: ("Sails", true, 0L),
    second: ("Falls", true, 1L),
    waits: true,
  },
  {
    bound: true,
    first: ("Falls", true, 1L),
    second: ("Sails", true, 0L),
    waits: true,
  },
  {
    bound: true,
    first: ("Loads", false, 5L),
    second: ("Falls", false, 4L),
    waits: true,
  },
  {
    bound: true,
    first: ("Falls", false, 4L),
    second: ("Loads", false, 5L),
    waits: true,
  },
]

///|
/// Stays until one has come as far as it has to, or waits for a lock another has. True where it waits: how long
/// anything takes says nothing of that.
async fn waits_or(t : @trial.Trial, is_there : () -> Bool) -> Bool {
  let driver = t.under().env.driver
  for ;; {
    if is_there() {
      return false
    }
    let waiting = driver.query(
      "SELECT 1 FROM pg_locks l JOIN pg_stat_activity a ON a.pid = l.pid WHERE NOT l.granted AND a.datname = current_database()",
      [],
    )
    if waiting is [_, ..] {
      return true
    }
    @async.sleep(10)
  }
}

///|
/// Two at once, each on a connection of its own. The first stops before it writes anything until the second has come
/// as far as it can. What each says, and whether the second waited for the first.
async fn two_at_once(
  t : @trial.Trial,
  first : async (@engine.Engine) -> String,
  second : async (@engine.Engine) -> String,
) -> (String, String, Bool) {
  let one = @bench.Stops::new(p => p is BeforeLanding)
  let other = @bench.Stops::new(_ => false)
  let mut waited = false
  let said = ["", ""]
  @async.with_timeout(60_000, () => {
    @async.with_task_group(async fn(group) {
      let a = group.spawn(() => first(t.under().probed(one.probe())))
      ignore(one.reached())
      let b = group.spawn(() => second(t.under().probed(other.probe())))
      waited = waits_or(t, () => {
        other.seen().iter().any(p => p is BeforeLanding)
      })
      one.let_go()
      said[0] = a.wait()
      said[1] = b.wait()
    })
  })
  (said[0], said[1], waited)
}

///|
/// The same, where nothing is held at these places: both work out everything before either writes.
async fn two_without(
  t : @trial.Trial,
  without : Array[@plan.Spot],
  first : async (@engine.Engine) -> String,
  second : async (@engine.Engine) -> String,
) -> (String, String) {
  let one = @bench.Stops::new(p => p is BeforeLanding)
  let other = @bench.Stops::new(p => p is BeforeLanding)
  let said = ["", ""]
  @async.with_timeout(60_000, () => {
    @async.with_task_group(async fn(group) {
      let a = group.spawn(() => {
        first(t.under().probed(one.probe(without~, unchecked=true)))
      })
      ignore(one.reached())
      let mut over = false
      let b = group.spawn(() => {
        defer {
          over = true
        }
        second(t.under().probed(other.probe(without~, unchecked=true)))
      })
      ignore(other.reached())
      other.let_go()
      // Where both write the same row, the second waits for the first now, with all of it worked out.
      ignore(waits_or(t, () => over))
      one.let_go()
      said[0] = a.wait()
      said[1] = b.wait()
    })
  })
  (said[0], said[1])
}

///|
async test "whoever looks where it lies and whoever moves it, or changes what is there, come one after the other" {
  for bound in [false, true] {
    @bench.on_postgres("derived_at_once_\{bound}", async fn(url) {
      let its = Harbour::new(bound)
      let t = @trial.Trial::open(
        [its.module_],
        store=@app.postgres(url),
        starts_at=start,
      )
      let wrong = []
      for one in at_once {
        guard one.bound == bound else { continue }
        // The one after the other, and the other way round.
        let orders = []
        for turned in [false, true] {
          let s = its.shore(t)
          let said = if turned {
            let b = s.by(t.under(), one.second)
            (s.by(t.under(), one.first), b)
          } else {
            let a = s.by(t.under(), one.first)
            (a, s.by(t.under(), one.second))
          }
          orders.push("\{said.0}, \{said.1}: \{s.rows()}")
        }
        let s = its.shore(t)
        let (a, b, waited) = two_at_once(t, e => s.by(e, one.first), e => {
          s.by(e, one.second)
        })
        let is_ = "\{a}, \{b}: \{s.rows()}"
        let name = "\{one.first.0} \{one.first.1} and \{one.second.0} \{one.second.1}"
        if waited != one.waits {
          wrong.push(
            "\{name}: \{if waited { "it waited" } else { "nobody waited" }}",
          )
        }
        if !orders.contains(is_) {
          wrong.push(
            "\{name}: it is \{is_}, and the orders come to \{orders.join(" / ")}",
          )
        }
        if bound {
          // Neither holds a dock for what is looked up or counted there.
          let program = t.under().env.program
          let s = its.shore(t)
          let (a, b) = two_without(
            t,
            [..program.rows_for(LimitUp), ..program.rows_for(Total)],
            e => s.by(e, one.first),
            e => s.by(e, one.second),
          )
          if orders.contains("\{a}, \{b}: \{s.rows()}") {
            wrong.push("\{name}: nothing goes wrong without the locks")
          }
        }
      }
      t.close()
      assert_eq(wrong, [])
    })
  }
}
