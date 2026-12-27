// Whatever can be written down about another system can be worked out where it stands: in what is sent, in
// what is done when an answer comes, comes late or against another, and when a moment has come. Every kind
// of expression is tried in every place that takes one, and what comes of it is what it means.

///|
enum Presence {
  Here
  Left
}

///|
impl @m.Choice for Presence with fn text(self) {
  match self {
    Here => "here"
    Left => "left"
  }
}

///|
impl @m.State for Presence with fn next(self) {
  match self {
    Here => [Left]
    Left => []
  }
}

///|
enum Going {
  Idle
  Asked
  Unclear
  Went
  Stayed
}

///|
impl @m.Choice for Going with fn text(self) {
  match self {
    Idle => "idle"
    Asked => "asked"
    Unclear => "unclear"
    Went => "went"
    Stayed => "stayed"
  }
}

///|
impl @m.State for Going with fn next(self) {
  match self {
    Idle => [Asked]
    Asked => [Unclear, Went, Stayed]
    Unclear => [Went, Stayed]
    Went | Stayed => []
  }
}

///|
let start : @m.Time = @m.at_ms(1_750_000_000_000L)

///|
let has_left : @m.Refusal = @m.refusal("has_left")

///|
let moved_on : @m.Refusal = @m.refusal("moved_on")

///|
let not_there : @m.Refusal = @m.refusal("not_there")

///|
let not_new : @m.Refusal = @m.refusal("not_new")

///|
fn told_of(error : Error) -> String {
  match error {
    @app.Rejected(found) => found.map(f => "\{f}").join("\n")
    @app.Broken(why) => "broken: \{why}"
    @m.Refused(code~, ..) => code
    error => "\{error}"
  }
}

///|
struct Runner {
  name : @m.Field[Runner, @m.Personal[String], @m.Mutable]
  no : @m.Field[Runner, Int64, @m.Fixed]
  since : @m.Field[Runner, @m.Time, @m.Fixed]
  presence : @m.Field[Runner, Presence, @m.Staged]
}

///|
let runner_pen : @m.Pen[Runner] = @m.pen(@m.name("Runner"), c => {
  name: c.held_by_itself(
    c.mutable("name", @m.personal(@m.text(least=1, most=50))),
  ),
  no: c.col("no", @m.int),
  since: c.col("since", @m.time),
  presence: c.erases(c.state("presence", all=[Here, Left], born=[Here]), on=[
    Left,
  ]),
})

///|
let runner : @m.Entity[Runner] = runner_pen.entity()

///|
let most_runners : @m.Setting[Int64] = @m.setting("most_runners", @m.int)

///|
/// What is asked of him goes by his row, by the time and by a setting.
let runners : @m.Who[Runner] = @m.callers("runners", of=runner, live=me => {
  [
    (me[runner.f.presence].among([Here]), has_left),
    (
      me[runner.f.no].less(most_runners.now()) &
      me.now().at_least(me[runner.f.since]),
      has_left,
    ),
  ]
})

///|
/// Somebody who goes for a runner: he counts while the runner does.
struct Mate {
  runner : @m.Field[Mate, @m.Id[Runner], @m.Link]
}

///|
let mate_pen : @m.Pen[Mate] = @m.pen(@m.name("Mate"), c => {
  runner: c.refers("runner_id", runner.name),
})

///|
let mate : @m.Entity[Mate] = mate_pen.entity()

///|
let mates : @m.Who[Mate] = @m.acting(
  "mates",
  of=mate,
  through=mate.f.runner,
  as_=runners,
  live=_ => [],
)

///|
struct Errand {
  label : @m.Field[Errand, String, @m.Fixed]
  runner : @m.Field[Errand, @m.Id[Runner], @m.Link]
  gone : @m.Field[Errand, @m.Id[Runner], @m.Link]
  mate : @m.Field[Errand, @m.Id[Mate], @m.Link]
  gone_mate : @m.Field[Errand, @m.Id[Mate], @m.Link]
  made : @m.Field[Errand, @m.Time, @m.Fixed]
  n : @m.Field[Errand, Int64, @m.Mutable]
  /// What came of it, where a rule is tried on this row.
  flag : @m.Field[Errand, Bool?, @m.Mutable]
  state : @m.Field[Errand, Going, @m.Staged]
  legs : @m.Field[Errand, Int64, @m.Derived]
  runner_no : @m.Field[Errand, Int64, @m.Derived]
}

///|
let same_errand : @m.Refusal = @m.refusal("same_errand")

///|
let errand_pen : @m.Pen[Errand] = @m.pen(
  @m.name("Errand"),
  c => {
    label: c.col("label", @m.text(least=1, most=200)),
    runner: c.refers("runner_id", runner.name),
    gone: c.refers("gone_id", runner.name),
    mate: c.refers("mate_id", mate.name),
    gone_mate: c.refers("gone_mate_id", mate.name),
    made: c.col("made", @m.time),
    n: c.mutable("n", @m.int),
    flag: c.mutable("flag", @m.opt(@m.bool)),
    state: c.state("state", all=[Idle, Asked, Unclear, Went, Stayed], born=[
      Idle,
      Asked,
    ]),
    legs: c.derived("legs", @m.int),
    runner_no: c.derived("runner_no", @m.int),
  },
  keys=e => [@m.key([e.label.col()], or_refuse=same_errand)],
)

///|
let errand : @m.Entity[Errand] = errand_pen.entity()

///|
/// Two for each errand, one with `yes` and one without.
struct Leg {
  errand : @m.Field[Leg, @m.Id[Errand], @m.Link]
  runner : @m.Field[Leg, @m.Id[Runner], @m.Link]
  gone : @m.Field[Leg, @m.Id[Runner], @m.Link]
  yes : @m.Field[Leg, Bool, @m.Fixed]
}

///|
let leg_pen : @m.Pen[Leg] = @m.pen(@m.name("Leg"), c => {
  errand: c.refers("errand_id", errand.name),
  runner: c.refers("runner_id", runner.name),
  gone: c.refers("gone_id", runner.name),
  yes: c.col("yes", @m.bool),
})

///|
let leg : @m.Entity[Leg] = leg_pen.entity()

///|
/// What came of it, where a row is made.
struct Slip {
  label : @m.Field[Slip, String, @m.Fixed]
  flag : @m.Field[Slip, Bool, @m.Fixed]
}

///|
let slip_pen : @m.Pen[Slip] = @m.pen(
  @m.name("Slip"),
  c => {
    label: c.col("label", @m.text(least=1, most=200)),
    flag: c.col("flag", @m.bool),
  },
  keys=s => [@m.key([s.label.col()], or_refuse=same_errand)],
)

///|
let slip : @m.Entity[Slip] = slip_pen.entity()

///|
/// The name, the expression and what it is.
type Kinds[H, V] = Array[(String, @m.Expr[H, V, Bool], Bool)]

///|
let ready : @m.Condition[Errand] = @m.condition("ready", of=errand, e => {
  e[errand.f.n].equals(@m.lit(3L))
})

///|
let numbered_seven : @m.Condition[Runner] = @m.condition(
  "numbered_seven",
  of=runner,
  r => r[runner.f.no].equals(@m.lit(7L)),
)

///|
let runner_key : @m.DigestKey = @m.digest_key("runner")

///|
let here : @m.Zone = @m.zone("Asia/Shanghai")

///|
/// Those that speak of no row: everything that is made of values, whatever they are.
fn[H, V] of_nothing(now : @m.Expr[H, V, @m.Time]) -> Kinds[H, V] {
  let int = (n : Int64) => (@m.lit(n) : @m.Expr[H, V, Int64])
  let there = (x : Int64?) => {
    match x {
      Some(n) => @m.some(int(n))
      None => (@m.none() : @m.Expr[H, V, Int64?])
    }
  }
  [
    ("a literal", @m.lit(true), true),
    ("a setting", most_runners.now().equals(int(100L)), true),
    (
      "one of two",
      @m.choose(int(1L).less(int(2L)), int(1L), int(2L)).equals(int(2L)),
      false,
    ),
    ("sums", (int(3L) + int(4L) - int(1L)).equals(int(6L)), true),
    (
      "a product and a part of it",
      int(3L)
      .times(int(4L))
      .over(int(5L), round=Down, if_zero=int(0L))
      .equals(int(2L)),
      true,
    ),
    (
      "a time later, and how much",
      now.plus(@m.lit(@m.minutes(5))).since(now).less(@m.lit(@m.minutes(5))),
      false,
    ),
    (
      "a part of a text",
      @m.lit("an errand").contains(@m.lit("ERR")) &
      @m.lit("an errand").contains(@m.lit("run")).negate(),
      true,
    ),
    ("none", there(None).is_none() | there(Some(1L)).is_none(), true),
    ("known", there(Some(1L)).known(x => x.less(int(1L)), if_none=true), false),
    ("not known", there(None).known(x => x.less(int(1L)), if_none=true), true),
    ("or another", there(None).or(int(2L)).equals(int(2L)), true),
    (
      "a day and what is in it",
      now
      .date(@m.lit(here))
      .plus_days(int(1L))
      .at(now.minute_of_day(@m.lit(here)), @m.lit(here))
      .at_most(now),
      false,
    ),
    // It is a Sunday there.
    (
      "a day of the week",
      now.weekday(@m.lit(here)).among([Saturday, Sunday]),
      true,
    ),
  ]
}

///|
/// Those that speak of the errand a rule is about, or of the one a request is sent for.
fn[V] of_errand(h : @m.Host[Errand, V]) -> Kinds[Errand, V] {
  let f = errand.f
  [
    ("a column", h[f.n].equals(@m.lit(3L)), true),
    (
      "along a reference",
      h[f.runner.then(runner.f.no)].equals(@m.lit(7L)),
      true,
    ),
    ("looked up", h[f.runner_no].equals(@m.lit(7L)), true),
    ("counted", h[f.legs].equals(@m.lit(2L)), true),
    ("the id", h.id().equals(h.id()), true),
    ("still counts", runners.is_live(h[f.runner]), true),
    ("counts no longer", runners.is_live(h[f.gone]), false),
    ("counts through another", mates.is_live(h[f.mate]), true),
    ("no longer through another", mates.is_live(h[f.gone_mate]), false),
    (
      "counts, of one of two",
      runners.is_live(
        @m.choose(h[f.n].equals(@m.lit(3L)), h[f.runner], h[f.gone]),
      ),
      true,
    ),
    ("now", h.now().at_least(h[f.made]), true),
    (
      "now however late",
      h.now(even_late="any moment will do").at_least(h[f.made]),
      true,
    ),
    ("when it was received", h.received().at_least(h[f.made]), true),
    ("a condition with a name", h.holds(ready), true),
    ("one along a reference", h.holds_at(f.runner, numbered_seven), true),
    (
      "personal",
      h[f.runner.then(runner.f.name)].unless_erased(
        x => x.equals(@m.lit("Ann")),
        if_erased=false,
      ),
      true,
    ),
    ("in a state", h[f.state].among([Unclear]), false),
    (
      "personal, changed inside",
      h[f.runner.then(runner.f.name)]
      .inside(x => @m.choose(@m.lit(true), x, @m.lit("")))
      .unless_erased(x => x.equals(@m.lit("Ann")), if_erased=false),
      true,
    ),
    (
      "personal, or another",
      h[f.runner.then(runner.f.name)]
      .or_erased(@m.lit("nobody"))
      .equals(@m.lit("Ann")),
      true,
    ),
    (
      "a digest",
      h[f.runner.then(runner.f.name)]
      .digest(runner_key)
      .equals(h[f.runner.then(runner.f.name)].digest(runner_key)),
      true,
    ),
    ..of_nothing(h.now()),
  ]
}

///|
/// What an errand is made of, but for its label.
fn cells_of(who : Whom) -> Array[@trial.Holds[Errand]] {
  let f = errand.f
  [
    @trial.holds(f.runner, who.runner),
    @trial.holds(f.gone, who.gone),
    @trial.holds(f.mate, who.mate),
    @trial.holds(f.gone_mate, who.gone_mate),
    @trial.holds(f.made, start),
    @trial.holds(f.n, 3L),
    @trial.holds(f.flag, None),
    @trial.holds(f.state, Idle),
  ]
}

///|
struct Whom {
  runner : @m.Id[Runner]
  gone : @m.Id[Runner]
  mate : @m.Id[Mate]
  gone_mate : @m.Id[Mate]
}

///|
async fn who_goes(t : @trial.Trial) -> Whom {
  let one = async fn(name : String, no : Int64, presence : Presence) {
    t.seed(runner, [
      @trial.holds(runner.f.name, @m.Personal::of(name)),
      @trial.holds(runner.f.no, no),
      @trial.holds(runner.f.since, start),
      @trial.holds(runner.f.presence, presence),
    ])
  }
  let (here, gone) = (one("Ann", 7L, Here), one("Bea", 8L, Left))
  {
    runner: here,
    gone,
    mate: t.seed(mate, [@trial.holds(mate.f.runner, here)]),
    gone_mate: t.seed(mate, [@trial.holds(mate.f.runner, gone)]),
  }
}

///|
/// Makes an errand with two legs, and its request goes out.
struct SendOut {
  label : @m.Field[SendOut, String, @m.Told]
  runner : @m.Field[SendOut, @m.Id[Runner], @m.Told]
  gone : @m.Field[SendOut, @m.Id[Runner], @m.Told]
  mate : @m.Field[SendOut, @m.Id[Mate], @m.Told]
  gone_mate : @m.Field[SendOut, @m.Id[Mate], @m.Told]
}

///|
let send_out : @m.Interaction[SendOut, Unit, @m.System] = @m.interaction(
  "SendOut",
  who=@m.system,
  outcome=@m.done(),
  i => {
    label: i.arg("label", @m.text(least=1, most=200)),
    runner: i.arg_id("runner_id", runner.name, @m.anyones()),
    gone: i.arg_id("gone_id", runner.name, @m.anyones()),
    mate: i.arg_id(
      "mate_id",
      mate.name,
      @m.anyones().on_its_own(why="any will do"),
    ),
    gone_mate: i.arg_id(
      "gone_mate_id",
      mate.name,
      @m.anyones().on_its_own(why="any will do"),
    ),
  },
)

///|
fn send_out_rules(
  i : SendOut,
  _ : @m.Me[SendOut, @m.System],
) -> Array[@m.Step[SendOut]] {
  let f = errand.f
  [
    @m.at(
      errand,
      e => {
        errand_pen.or_born([f.label.matches(e[i.label])], [
          f.runner.from(e[i.runner]),
          f.gone.from(e[i.gone]),
          f.mate.from(e[i.mate]),
          f.gone_mate.from(e[i.gone_mate]),
          f.made.from(e.now()),
          f.n.from(@m.lit(3L)),
          f.flag.from(@m.none()),
          f.state.born(Asked),
        ])
      },
      (h, _) => {
        let one = (yes : Bool) => {
          leg_pen.born(_ => {
            [
              leg.f.errand.from(h.id()),
              leg.f.runner.from(h[f.runner]),
              leg.f.gone.from(h[f.gone]),
              leg.f.yes.from(@m.lit(yes)),
            ]
          })
        }
        @m.always(errand_pen.apply(one(true), more=[one(false)]))
      },
    ),
  ]
}

///|
async fn sent_out(
  t : @trial.Trial,
  label : String,
  who : Whom,
) -> @m.Id[Errand] {
  let i = send_out.f
  ignore(
    t
    .app()
    .dispatch(send_out, by=t.door().system("the desk"), [
      i.label.to(label),
      i.runner.to(who.runner),
      i.gone.to(who.gone),
      i.mate.to(who.mate),
      i.gone_mate.to(who.gone_mate),
    ]),
  )
  let mine = t
    .rows(errand)
    .filter(r => (r[errand.f.label] catch { _ => "" }) == label)
  guard mine is [one] else { fail("one errand \{label}") }
  one.id()
}

///|
/// What every process has to say: the row comes out of the state it was sent in.
fn[V] ends_in(h : @m.Host[Errand, V], to : Going) -> @m.Cases[Errand, V] {
  @m.always(errand_pen.apply(ended(h, to)))
}

///|
fn[V] ended(h : @m.Host[Errand, V], to : Going) -> @m.Effect[Errand, V] {
  h.moves(errand.f.state, from=[Asked, Unclear], to~, or_refuse=moved_on)
}

///|
struct Ran {
  runner : @m.Field[Ran, @m.Id[Runner], @m.Link]
  gone : @m.Field[Ran, @m.Id[Runner], @m.Link]
  yes : @m.Field[Ran, Bool, @m.Fixed]
}

///|
fn runs_errands(
  parts : Array[@m.Part],
  wires~ : (@m.Wiring) -> Unit = _ => (),
) -> Array[@m.Module] {
  [
    @m.module_(
      "errands",
      [
        runner.part(),
        mate.part(),
        errand.part(),
        leg.part(),
        slip.part(),
        most_runners.part(),
        send_out.part(),
        @m.unfinished_goes_to(@m.system).part(),
        ..parts,
      ],
      wires=w => {
        w.when_asked(send_out, send_out_rules)
        w.compute(errand.f.legs, @m.count(leg, by=leg.f.errand))
        w.compute(
          errand.f.runner_no,
          @m.lookup(errand.f.runner.then(runner.f.no)),
        )
        wires(w)
      },
    ),
  ]
}

///|
/// Each kind three times: kept with the request, read at each attempt, and with something taken out of
/// personal data, which is read at each attempt too.
fn sends_all(
  h : @m.Host[Errand, @m.Plain],
  kinds : Kinds[Errand, @m.Plain],
) -> (Array[@m.Sent[Errand]], Map[String, Json]) {
  let sends = []
  let means : Map[String, Json] = Map([])
  let say = (name : String, value : @m.Sent[Errand], means_ : Json) => {
    sends.push(value)
    means[name] = means_
  }
  for i, kind in kinds {
    let (about, ast, holds) = kind
    let bare = about.replace_all(old=" ", new="_").replace_all(old=",", new="")
    say(
      "\{bare}_\{i}_kept",
      ast.sent("\{bare}_\{i}_kept"),
      Json::boolean(holds),
    )
    say(
      "\{bare}_\{i}_anew",
      ast.sent("\{bare}_\{i}_anew", read_anew="as it is by then"),
      Json::boolean(holds),
    )
    say(
      "\{bare}_\{i}_taken",
      @m.choose(
        ast,
        h[errand.f.runner.then(runner.f.name)].or_erased(@m.lit("?")),
        @m.lit("nobody"),
      ).sent("\{bare}_\{i}_taken"),
      Json::string(if holds { "Ann" } else { "nobody" }),
    )
  }
  (sends, means)
}

///|
/// All that can be sent, each kind.
fn sends_every_kind() -> (@m.Process[Errand, Ran], Map[String, Json]) {
  let means = Ref(Map([]))
  let run = errand_pen.process(
    "Run",
    state=e => e.state,
    starts=[Asked],
    sends=h => {
      let (sends, all) = sends_all(h, of_errand(h))
      means.val = all
      sends
    },
    retry=@m.retry(times=5, within=@m.minutes(10)),
    receipt=c => {
      runner: c.refers("runner_id", runner.name),
      gone: c.refers("gone_id", runner.name),
      yes: c.col("yes", @m.bool),
    },
    completed=(_, h, _) => ends_in(h, Went),
    failed=(h, _) => ends_in(h, Stayed),
    unknown=Unclear,
    look_up=@m.never_look_up(why="nobody can be asked"),
    turned=@m.turned_only_recorded(why="nobody takes it back"),
  )
  (run, means.val)
}

///|
async test "whatever is sent, it is worked out when the request is made and when it is read anew" {
  let (run, means) = sends_every_kind()
  on_both_set("sent_kinds", runs_errands([run.part()]), async fn(t) {
    let who = who_goes(t)
    ignore(sent_out(t, "one", who))
    guard t.sent() is [one] else { fail("one request") }
    guard one.content is Object(sent) else { fail("no object") }
    let wrong = []
    for name, value in means {
      if sent.get(name) != Some(value) {
        wrong.push("\{name}: \{@debug.to_string(sent.get(name))}")
      }
    }
    assert_eq(wrong, [])
  })
}

///|
async fn on_both_set(
  name : String,
  modules : Array[@m.Module],
  f : async (@trial.Trial) -> Unit,
) -> Unit {
  assert_eq(@app.check_all(modules).map(f => "\{f}"), [])
  let on = async fn(store : @app.Store) {
    let trial = @trial.Trial::open(modules, store~, starts_at=start, settings=[
      most_runners.set_to(100L),
    ])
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
/// Those that a rule can say of an errand that was there before.
fn[V] of_host(h : @m.Host[Errand, V]) -> Kinds[Errand, V] {
  [..of_errand(h), ("made in this dispatch", h.newborn(), false)]
}

///|
/// Those that speak of what has caused the rule, whatever the rule is about.
fn[H, P] of_cause(
  e : @m.Event[H, @m.Answer[Errand, P]],
) -> Kinds[H, @m.Answer[Errand, P]] {
  [
    ("the row it is about", e.row().equals(e.row()), true),
    ("now, of what caused it", e.now(even_late="it is").less(e.now()), false),
    ("received, of what caused it", e.received().at_most(e.now()), true),
    ..of_nothing(e.now()),
  ]
}

///|
/// Those that speak of what the other side has answered.
fn[H] of_answer(
  e : @m.Event[H, @m.Answer[Errand, Ran]],
  f : Ran,
) -> Kinds[H, @m.Answer[Errand, Ran]] {
  [
    ("answered", e.answer(f.yes), true),
    ("who was answered counts", runners.is_live(e.answer(f.runner)), true),
    (
      "who was answered counts no longer",
      runners.is_live(e.answer(f.gone)),
      false,
    ),
    ..of_cause(e),
  ]
}

///|
/// The same of an answer that says it was not done.
fn[H] of_failure(
  e : @m.Event[H, @m.Answer[Errand, @m.Failure]],
) -> Kinds[H, @m.Answer[Errand, @m.Failure]] {
  [
    ("the code", e.answer(@m.failure.code).equals(@m.lit("no")), true),
    ..of_cause(e),
  ]
}

///|
/// What every rule that was tried should have come to, by the label of the row it writes.
type Means = Map[String, Bool]

///|
/// A rule for each kind of expression in each place of a rule that takes one. `targets`: the errands that
/// have to be there for it.
fn tried_everywhere(
  slot : String,
  means : Means,
  targets : Array[String],
  in_errand : (@m.Event[Errand, @m.Answer[Errand, @m.Due]]) -> Kinds[
    Errand,
    @m.Answer[Errand, @m.Due],
  ],
  in_leg : (@m.Event[Leg, @m.Answer[Errand, @m.Due]]) -> Kinds[
    Leg,
    @m.Answer[Errand, @m.Due],
  ],
  in_slip : (@m.Event[Slip, @m.Answer[Errand, @m.Due]]) -> Kinds[
    Slip,
    @m.Answer[Errand, @m.Due],
  ],
) -> Array[@m.Step[@m.Answer[Errand, @m.Due]]] {
  let f = errand.f
  let out : Array[@m.Step[@m.Answer[Errand, @m.Due]]] = []
  let slipped = (label : String, flag : @m.Expr[Errand, _, Bool]) => {
    slip_pen.born(_ => {
      [slip.f.label.from(@m.lit(label)), slip.f.flag.from(flag)]
    })
  }
  // About an errand of its own: the kinds of the host as well as of the cause.
  let mut n = 0
  ignore(
    @m.at(errand, _ => @m.own_row(), (h, e) => {
      n = of_host(h).length() + in_errand(e).length()
      @m.always(@m.skip())
    }),
  )
  let own = (
    at : String,
    i : Int32,
    does : (
      @m.Host[Errand, @m.Answer[Errand, @m.Due]],
      @m.Expr[Errand, @m.Answer[Errand, @m.Due], Bool],
      String,
    ) -> @m.Cases[Errand, @m.Answer[Errand, @m.Due]],
  ) => {
    let name = "\{slot}, \{at} \{i}"
    targets.push(name)
    // One row causes them all: each has a place of its own.
    let place = out.length()
    out.push(
      @m.at(
        errand,
        _ => {
          @m.by_key(
            [f.label.matches(@m.lit(name))],
            missing=@m.refuse(not_there),
          )
        },
        (h, e) => {
          let (about, ast, holds) = [..of_host(h), ..in_errand(e)][i]
          let label = "\{name}: \{about}"
          means[label] = holds
          errand_pen.in_turn(
            place~,
            slip_pen.in_turn(place~, does(h, ast, label)),
          )
        },
      ),
    )
  }
  for i in 0..<n {
    own("if", i, (_, x, label) => {
      @m.when(x, errand_pen.apply(slipped(label, @m.lit(true)))).otherwise(
        errand_pen.apply(slipped(label, @m.lit(false))),
      )
    })
    own("born", i, (_, x, label) => {
      @m.always(errand_pen.apply(slipped(label, x)))
    })
    // It is told by what the row that was set is born with.
    own("set", i, (h, x, label) => {
      @m.always(
        errand_pen.apply(h.set(f.flag, @m.some(x)), more=[
          slip_pen.born(after => {
            [
              slip.f.label.from(@m.lit(label)),
              slip.f.flag.from(after[f.flag].or(@m.lit(false))),
            ]
          }),
        ]),
      )
    })
  }
  // Before the row is found there is only the cause.
  ignore(
    @m.at(
      errand,
      e => {
        n = in_errand(e).length()
        @m.own_row()
      },
      (_, _) => @m.always(@m.skip()),
    ),
  )
  for i in 0..<n {
    let name = Ref("")
    let find = (
      at : String,
      find : (
        @m.Event[Errand, @m.Answer[Errand, @m.Due]],
        @m.Expr[Errand, @m.Answer[Errand, @m.Due], Bool],
        String,
      ) -> @m.Target[Errand, @m.Answer[Errand, @m.Due]],
      flag : (@m.Host[Errand, @m.Answer[Errand, @m.Due]]) -> @m.Expr[
        Errand,
        @m.Answer[Errand, @m.Due],
        Bool,
      ],
    ) => {
      let place = out.length()
      out.push(
        @m.at(
          errand,
          e => {
            let (about, ast, holds) = in_errand(e)[i]
            name.val = "\{slot}, \{at} \{i}: \{about}"
            means[name.val] = holds
            find(e, ast, name.val)
          },
          (h, _) => {
            errand_pen.in_turn(
              place~,
              slip_pen.in_turn(
                place~,
                @m.always(errand_pen.apply(slipped(name.val, flag(h)))),
              ),
            )
          },
        ),
      )
    }
    find(
      "by maybe",
      (e, x, label) => {
        @m.by_maybe(
          @m.choose(x, @m.some(e.row()), @m.none()),
          none=errand_pen.apply(slipped(label, x)),
        )
      },
      _ => @m.lit(true),
    )
    find("by id", (e, x, _) => @m.by_id(@m.choose(x, e.row(), e.row())), h => {
      h[f.n].equals(@m.lit(3L)) & @m.lit(means[name.val])
    })
    find(
      "by key",
      (_, x, _) => {
        @m.by_key(
          [
            f.label.matches(
              @m.choose(x, @m.lit("\{slot}, yes"), @m.lit("\{slot}, no")),
            ),
          ],
          missing=@m.refuse(not_there),
        )
      },
      h => h[f.label].equals(@m.lit("\{slot}, yes")),
    )
    find(
      "where there is none",
      (_, x, label) => {
        @m.by_key(
          [f.label.matches(@m.lit("there is none of this name"))],
          missing=errand_pen.apply(slipped(label, x)),
        )
      },
      _ => @m.lit(false),
    )
  }
  targets.append(["\{slot}, yes", "\{slot}, no"])
  // A row with a key, or a new one. By a key that goes by whether somebody counts any row might be meant, as far
  // as the declaration tells: such a one has its turn after all that make one, and each has its own.
  let or_born : Array[@m.Step[@m.Answer[Errand, @m.Due]]] = []
  ignore(
    @m.at(
      slip,
      e => {
        n = in_slip(e).length()
        slip_pen.or_born([slip.f.label.matches(@m.lit(""))], [])
      },
      (_, _) => @m.always(@m.skip()),
    ),
  )
  for i in 0..<n {
    or_born.push(
      @m.at(
        slip,
        e => {
          let (about, ast, holds) = in_slip(e)[i]
          let label = "\{slot}, or born \{i}: \{about}"
          means[label] = holds
          slip_pen.or_born(
            [slip.f.label.matches(@m.choose(ast, @m.lit(label), @m.lit(label)))],
            [slip.f.flag.from(ast)],
          )
        },
        // It is new, and says so.
        (h, _) => {
          slip_pen.in_turn(
            place=out.length() + i,
            @m.when(h.newborn(), @m.skip()).otherwise(@m.refuse(not_new)),
          )
        },
      ),
    )
  }
  // The two legs of an errand, one of which has `yes`.
  let mut m = 0
  ignore(
    @m.each(
      leg,
      within=leg.f.errand,
      of=e => {
        n = in_leg(e).length()
        e.row()
      },
      where_=(r, e) => {
        m = of_leg(r).length() + in_leg(e).length()
        @m.lit(true)
      },
      (_, _) => @m.always(@m.skip()),
    ),
  )
  let through = (
    at : String,
    i : Int32,
    of_ : (@m.Expr[Leg, @m.Answer[Errand, @m.Due], Bool]) -> @m.Expr[
      Leg,
      @m.Answer[Errand, @m.Due],
      Bool,
    ],
  ) => {
    let name = Ref("")
    @m.each(
      leg,
      within=leg.f.errand,
      of=e => {
        if at == "of which" {
          let (about, ast, holds) = in_leg(e)[i]
          name.val = "\{slot}, \{at} \{i}: \{about}"
          means[name.val] = holds
          @m.choose(ast, e.row(), e.row())
        } else {
          e.row()
        }
      },
      where_=(r, e) => {
        if at == "of which" {
          r[leg.f.yes].equals(@m.lit(means[name.val]))
        } else {
          let (about, ast, holds) = [..of_leg(r), ..in_leg(e)][i]
          name.val = "\{slot}, \{at} \{i}: \{about}"
          means[name.val] = holds
          of_(ast).equals(r[leg.f.yes])
        }
      },
      through=@m.any_order(why="each writes a row of its own"),
      door=@m.still_open(why="it is only a try"),
      (h, _) => {
        slip_pen.in_turn(
          @m.always(
            slip_pen.births(_ => {
              [
                slip.f.label.from(@m.lit(name.val)),
                slip.f.flag.from(h[leg.f.yes]),
              ]
            }),
          ),
        )
      },
    )
  }
  for i in 0..<n {
    out.push(through("of which", i, x => x))
  }
  for i in 0..<m {
    out.push(through("which", i, x => x))
  }
  // Which of two goes first: the last to write is the one whose value stays. What is due is one cause, and for one
  // cause two rules go by their places, whatever else they are told to go by; that has to be worked out all the same.
  let pairs : Array[@m.Step[@m.Answer[Errand, @m.Due]]] = []
  ignore(
    @m.at(
      errand,
      e => {
        n = in_errand(e).length()
        @m.own_row()
      },
      (_, _) => @m.always(@m.skip()),
    ),
  )
  for i in 0..<n {
    let name = "\{slot}, in turn \{i}"
    targets.push(name)
    let writes = (
      flag : Bool,
      place : Int32,
      by : (@m.Event[Errand, @m.Answer[Errand, @m.Due]]) -> @m.Expr[
        Errand,
        @m.Answer[Errand, @m.Due],
        Int64,
      ],
    ) => {
      @m.at(
        errand,
        (_ : @m.Event[Errand, @m.Answer[Errand, @m.Due]]) => {
          @m.by_key(
            [f.label.matches(@m.lit(name))],
            missing=@m.refuse(not_there),
          )
        },
        (h, e) => {
          errand_pen.in_turn(
            place~,
            by=[by(e).first_least()],
            @m.always(errand_pen.apply(h.set(f.flag, @m.some(@m.lit(flag))))),
          )
        },
      )
    }
    pairs.push(
      writes(false, out.length() + 2 * i, e => {
        let (_, ast, _) = in_errand(e)[i]
        means[name] = true
        @m.choose(ast, @m.lit(1L), @m.lit(3L))
      }),
    )
    pairs.push(writes(true, out.length() + 2 * i + 1, _ => @m.lit(2L)))
  }
  [..out, ..or_born, ..pairs]
}

///|
/// Those that speak of a row that is gone through with others.
fn[V] of_leg(r : @m.Raw[Leg, V]) -> Kinds[Leg, V] {
  [
    ("a column of it", r[leg.f.yes] | r[leg.f.yes].negate(), true),
    ("its id", r.id().equals(r.id()), true),
    ("whose runner counts", runners.is_live(r[leg.f.runner]), true),
    ("whose runner counts no longer", runners.is_live(r[leg.f.gone]), false),
    ("a condition of it", r.holds(of_a_ready_one), true),
  ]
}

///|
let of_a_ready_one : @m.Condition[Leg] = @m.condition(
  "of_a_ready_one",
  of=leg,
  l => l.holds_at(leg.f.errand, ready),
)

///|
/// Another rule takes the row out of the state it was sent in, while the request is out.
struct TakeAway {
  label : @m.Field[TakeAway, String, @m.Told]
}

///|
let take_away : @m.Interaction[TakeAway, Unit, @m.System] = @m.interaction(
  "TakeAway",
  who=@m.system,
  outcome=@m.done(),
  i => { label: i.arg("label", @m.text(least=1, most=200)), },
)

///|
fn take_away_rules(
  i : TakeAway,
  _ : @m.Me[TakeAway, @m.System],
) -> Array[@m.Step[TakeAway]] {
  [
    @m.at(
      errand,
      e => {
        @m.by_key(
          [errand.f.label.matches(e[i.label])],
          missing=@m.refuse(not_there),
        )
      },
      (h, _) => {
        @m.always(
          errand_pen.apply(
            h.moves(errand.f.state, from=[Asked], to=Stayed, or_refuse=moved_on),
          ),
        )
      },
    ),
  ]
}

///|
/// What an answer does to the row it was asked for, with each kind of expression in each place there is: it is
/// asked for by an arm, given to a row that is made, and set. `to`: the state it goes to besides.
fn[P] tried_on_its_own(
  slot : String,
  means : Means,
  h : @m.Host[Errand, @m.Answer[Errand, P]],
  told : Kinds[Errand, @m.Answer[Errand, P]],
  to : Going?,
) -> @m.Cases[Errand, @m.Answer[Errand, P]] {
  let f = errand.f
  let kinds = [..of_host(h), ..told]
  let ends = if to is Some(to) { [ended(h, to)] } else { [] }
  let slipped = (label : String, flag : @m.Expr[Errand, _, Bool]) => {
    means[label] = true
    slip_pen.born(_ => {
      [slip.f.label.from(@m.lit(label)), slip.f.flag.from(flag)]
    })
  }
  let done = (
    first : @m.Effect[Errand, @m.Answer[Errand, P]],
    more : Array[@m.Effect[Errand, @m.Answer[Errand, P]]],
  ) => errand_pen.apply(first, more=[..ends, ..more])
  // The first that does not hold as it should has an arm of its own, which says which it is.
  let mut arms : @m.Open[Errand, @m.Answer[Errand, P]]? = None
  // All of them in one value: there is one row to set it in.
  let mut all : @m.Expr[Errand, @m.Answer[Errand, P], Bool] = @m.lit(true)
  let born = []
  for i, kind in kinds {
    let (about, ast, holds) = kind
    let not_so = @m.choose(ast, @m.lit(!holds), @m.lit(holds))
    let then = done(
      slip_pen.born(_ => {
        [
          slip.f.label.from(@m.lit("\{slot}, if \{i}: \{about}")),
          slip.f.flag.from(@m.lit(!holds)),
        ]
      }),
      [],
    )
    arms = Some(
      match arms {
        None => @m.when(not_so, then)
        Some(arms) => arms.when(not_so, then)
      },
    )
    all = all & (if holds { ast } else { ast.negate() })
    let label = "\{slot}, born \{i}: \{about}"
    born.push(slipped(label, ast))
    means[label] = holds
  }
  guard arms is Some(arms) else { @m.always(@m.skip()) }
  let label = "\{slot}, set"
  means[label] = true
  arms.otherwise(
    done(
      h.set(f.flag, @m.some(all)),
      [
        slipped("\{slot}, if", @m.lit(true)),
        // It is told by what the row that was set is born with.
        slip_pen.born(after => {
          [
            slip.f.label.from(@m.lit(label)),
            slip.f.flag.from(after[f.flag].or(@m.lit(false))),
          ]
        }),
        ..born,
      ],
    ),
  )
}

///|
/// A process that is told of an answer by each kind in each place.
fn answered_every_kind() -> (@m.Process[Errand, Ran], Means) {
  let means : Means = Map([])
  let done = (
    slot : String,
    p : Ran,
    h : @m.Host[Errand, @m.Answer[Errand, Ran]],
    e : @m.Event[Errand, @m.Answer[Errand, Ran]],
    to : Going?,
  ) => tried_on_its_own(slot, means, h, of_answer(e, p), to)
  let not_done = (
    slot : String,
    h : @m.Host[Errand, @m.Answer[Errand, @m.Failure]],
    e : @m.Event[Errand, @m.Answer[Errand, @m.Failure]],
    to : Going?,
  ) => tried_on_its_own(slot, means, h, of_failure(e), to)
  let run = errand_pen.process(
    "Run",
    state=e => e.state,
    starts=[Asked],
    sends=_ => [],
    retry=@m.retry(times=5, within=@m.minutes(10)),
    receipt=c => {
      runner: c.refers("runner_id", runner.name),
      gone: c.refers("gone_id", runner.name),
      yes: c.col("yes", @m.bool),
    },
    completed=(p, h, e) => done("completed", p, h, e, Some(Went)),
    failed=(h, e) => not_done("failed", h, e, Some(Stayed)),
    unknown=Unclear,
    look_up=@m.never_look_up(why="nobody can be asked"),
    turned=@m.turned_does(
      completed=(p, h, e) => done("turned completed", p, h, e, None),
      failed=(h, e) => not_done("turned failed", h, e, None),
    ),
    late=@m.late_does(
      completed=(p, h, e) => done("late completed", p, h, e, None),
      failed=(h, e) => not_done("late failed", h, e, None),
    ),
  )
  (run, means)
}

///|
async test "whatever a rule is told by an answer, it is worked out in every place that takes it" {
  let (run, means) = answered_every_kind()
  on_both_set(
    "answered_kinds",
    runs_errands([run.part(), take_away.part()], wires=w => {
      w.when_asked(take_away, take_away_rules)
    }),
    async fn(t) {
      let who = who_goes(t)
      let completed = @m.Reply::Completed([
        run.f.runner.to(who.runner),
        run.f.gone.to(who.gone),
        run.f.yes.to(true),
      ])
      let failed = @m.Reply::Failed(code="no", message="")
      // Done and then taken back, not done and then done after all, and two that come late.
      let one = sent_out(t, "one", who)
      t.answers(run, one, completed)
      t.answers(run, one, failed)
      let two = sent_out(t, "two", who)
      t.answers(run, two, failed)
      t.answers(run, two, completed)
      for late in [("three", completed), ("four", failed)] {
        let id = sent_out(t, late.0, who)
        ignore(t.sent())
        ignore(
          t
          .app()
          .dispatch(take_away, by=t.door().system("the desk"), [
            take_away.f.label.to(late.0),
          ]),
        )
        t.answers(run, id, late.1)
      }
      came_to(t, means)
    },
  )
}

///|
/// An errand for each of these, with its two legs.
async fn seeded(t : @trial.Trial, targets : Array[String], who : Whom) -> Unit {
  for label in targets {
    let id = t.seed(
      errand,
      [@trial.holds(errand.f.label, label), ..cells_of(who)],
    )
    for yes in [true, false] {
      ignore(
        t.seed(leg, [
          @trial.holds(leg.f.errand, id),
          @trial.holds(leg.f.runner, who.runner),
          @trial.holds(leg.f.gone, who.gone),
          @trial.holds(leg.f.yes, yes),
        ]),
      )
    }
  }
}

///|
async fn came_to(t : @trial.Trial, means : Means) -> Unit {
  let came : Map[String, Bool?] = Map([])
  let wrong = []
  for row in t.rows(slip) {
    let label = row[slip.f.label]
    came[label] = Some(row[slip.f.flag])
    if !means.contains(label) {
      wrong.push("\{label}: nobody expects it")
    }
  }
  for row in t.rows(errand) {
    if !came.contains(row[errand.f.label]) && row[errand.f.flag] is Some(flag) {
      came[row[errand.f.label]] = Some(flag)
    }
  }
  assert_true(means.length() > 80)
  for label, holds in means {
    if came.get(label) != Some(Some(holds)) {
      wrong.push("\{label}: \{@debug.to_string(came.get(label))}")
    }
  }
  assert_eq(wrong, [])
}

///|
/// The runner leaves.
struct Leave {
  runner : @m.Field[Leave, @m.Id[Runner], @m.Told]
}

///|
let leave : @m.Interaction[Leave, Unit, @m.System] = @m.interaction(
  "Leave",
  who=@m.system,
  outcome=@m.done(),
  i => { runner: i.arg_id("runner_id", runner.name, @m.anyones()), },
)

///|
fn leave_rules(i : Leave, _ : @m.Me[Leave, @m.System]) -> Array[@m.Step[Leave]] {
  [
    @m.at(runner, e => @m.by_id(e[i.runner]), (r, _) => {
      @m.always(
        runner_pen.apply(
          r.moves(runner.f.presence, from=[Here], to=Left, or_refuse=moved_on),
        ),
      )
    }),
  ]
}

///|
async test "who counts when a request is made may count no longer when it is sent, and it says so where it is read anew" {
  let run = running(sends=h => {
    [
      runners.is_live(h[errand.f.runner]).sent("kept"),
      runners
      .is_live(h[errand.f.runner])
      .sent("anew", read_anew="he may have left"),
      mates.is_live(h[errand.f.mate]).sent("mate_kept"),
      mates
      .is_live(h[errand.f.mate])
      .sent("mate_anew", read_anew="he may have left"),
      h.received().sent("received", read_anew="as it is by then"),
      h.now().sent("now", read_anew="as it is by then"),
    ]
  })
  on_both_set(
    "left_meanwhile",
    runs_errands([run.part(), leave.part()], wires=w => {
      w.when_asked(leave, leave_rules)
    }),
    async fn(t) {
      let who = who_goes(t)
      ignore(sent_out(t, "one", who))
      ignore(
        t
        .app()
        .dispatch(leave, by=t.door().system("the desk"), [
          leave.f.runner.to(who.runner),
        ]),
      )
      guard t.sent() is [one] && one.content is Object(sent) else {
        fail("one request")
      }
      assert_eq(sent.get("kept"), Some(true))
      assert_eq(sent.get("anew"), Some(false))
      assert_eq(sent.get("mate_kept"), Some(true))
      assert_eq(sent.get("mate_anew"), Some(false))
      // Nothing is received by a request: it is the moment it is sent.
      assert_true(sent.get("received") is Some(_))
      assert_eq(sent.get("received"), sent.get("now"))
    },
  )
}

///|
/// A process of which only what it sends matters.
fn running(
  sends~ : (@m.Host[Errand, @m.Plain]) -> Array[@m.Sent[Errand]],
) -> @m.Process[Errand, Unit] {
  errand_pen.process(
    "Run",
    state=e => e.state,
    starts=[Asked],
    sends~,
    retry=@m.retry(times=5, within=@m.minutes(10)),
    receipt=_ => (),
    completed=(_, h, _) => ends_in(h, Went),
    failed=(h, _) => ends_in(h, Stayed),
    unknown=Unclear,
    look_up=@m.never_look_up(why="nobody can be asked"),
    turned=@m.turned_only_recorded(why="nobody takes it back"),
  )
}

///|
test "whether a row was made in this dispatch is not asked where a request is sent, for there is none" {
  let told = (sends : (@m.Host[Errand, @m.Plain]) -> Array[@m.Sent[Errand]]) => {
    @app.check_all(runs_errands([running(sends~).part()])).map(f => "\{f}")
  }
  let why = "asks whether a row was made in this dispatch (newborn), and it is read each time the request is sent, when there is none: ask it with a value that is kept with the request, or leave it out"
  let name = (h : @m.Host[Errand, @m.Plain]) => {
    h[errand.f.runner.then(runner.f.name)].or_erased(@m.lit("nobody"))
  }
  assert_eq(told(h => [h.newborn().sent("new")]), [])
  assert_eq(told(h => [h.newborn().sent("new", read_anew="each time")]), [
    "C62 Run.new: \{why}",
  ])
  // It is read each time for the name that is in it.
  assert_eq(
    told(h => [@m.choose(h.newborn(), name(h), @m.lit("?")).sent("new")]),
    ["C62 Run.new: \{why}"],
  )
}

///|
/// One more leg of an errand.
struct AddLeg {
  errand : @m.Field[AddLeg, @m.Id[Errand], @m.Told]
  runner : @m.Field[AddLeg, @m.Id[Runner], @m.Told]
  gone : @m.Field[AddLeg, @m.Id[Runner], @m.Told]
}

///|
let add_leg : @m.Interaction[AddLeg, Unit, @m.System] = @m.interaction(
  "AddLeg",
  who=@m.system,
  outcome=@m.done(),
  i => {
    errand: i.arg_id(
      "errand_id",
      errand.name,
      @m.anyones().on_its_own(why="any will do"),
    ),
    runner: i.arg_id("runner_id", runner.name, @m.anyones()),
    gone: i.arg_id("gone_id", runner.name, @m.anyones()),
  },
)

///|
fn add_leg_rules(
  i : AddLeg,
  _ : @m.Me[AddLeg, @m.System],
) -> Array[@m.Step[AddLeg]] {
  [
    @m.at(errand, e => @m.by_id(e[i.errand]), (h, e) => {
      @m.always(
        leg_pen.births(_ => {
          [
            leg.f.errand.from(h.id()),
            leg.f.runner.from(e[i.runner]),
            leg.f.gone.from(e[i.gone]),
            leg.f.yes.from(@m.lit(true)),
          ]
        }),
      )
    }),
  ]
}

///|
let door_shut : @m.Refusal = @m.refusal("door_shut")

///|
/// What can be asked of a leg that would come in, and of the errand it would come to.
fn at_the_door(
  e : @m.Event[Leg, Errand],
  r : @m.Raw[Leg, Errand],
) -> Kinds[Leg, Errand] {
  let f = errand.f
  [
    ("a column of the errand", e[f.n].equals(@m.lit(3L)), true),
    ("the errand counts", runners.is_live(e[f.runner]), true),
    ("the errand counts no longer", runners.is_live(e[f.gone]), false),
    ("the id of the errand", e.id().equals(e.id()), true),
    ("when it was received, at the door", e.received().at_most(e.now()), true),
    ..of_leg(r),
    ..of_nothing(e.now()),
  ]
}

///|
async test "whatever is asked of a row that would come in after an answer, it is worked out" {
  let mut n = 0
  let through = (
    cond : (@m.Event[Leg, Errand], @m.Raw[Leg, Errand]) -> @m.Expr[
      Leg,
      Errand,
      Bool,
    ],
  ) => {
    @m.each(
      leg,
      within=leg.f.errand,
      of=e => e.id(),
      where_=(_, _) => @m.lit(true),
      through=@m.any_order(why="nothing is done to them"),
      door=@m.closed(cond, or_refuse=door_shut),
      (_, _) => @m.always(@m.skip(why="it is only a try")),
    )
  }
  ignore(
    through((e, r) => {
      n = at_the_door(e, r).length()
      @m.lit(true)
    }),
  )
  let kinds : Array[(String, Bool)] = []
  let doors = Array::makei(n, i => {
    through((e, r) => {
      let (about, ast, holds) = at_the_door(e, r)[i]
      kinds.push((about, holds))
      e[errand.f.label].equals(@m.lit("door \{i}")) & ast
    })
  })
  let run = errand_pen.process(
    "Run",
    state=e => e.state,
    starts=[Asked],
    sends=_ => [],
    retry=@m.retry(times=5, within=@m.minutes(10)),
    receipt=_ => (),
    completed=(_, h, _) => ends_in(h, Went),
    failed=(h, _) => ends_in(h, Stayed),
    unknown=Unclear,
    look_up=@m.never_look_up(why="nobody can be asked"),
    turned=@m.turned_only_recorded(why="nobody takes it back"),
  )
  on_both_set(
    "at_the_door",
    runs_errands([run.part(), add_leg.part()], wires=w => {
      w.when_asked(add_leg, add_leg_rules)
      w.on(errand.f.state.enters(Went), doors)
    }),
    async fn(t) {
      let who = who_goes(t)
      let wrong = []
      for i, kind in kinds {
        let id = t.seed(
          errand,
          [@trial.holds(errand.f.label, "door \{i}"), ..cells_of(who)],
        )
        let f = add_leg.f
        let said = try
          t
          .app()
          .dispatch(add_leg, by=t.door().system("the desk"), [
            f.errand.to(id),
            f.runner.to(who.runner),
            f.gone.to(who.gone),
          ])
        catch {
          error => told_of(error)
        } noraise {
          _ => "done"
        }
        if said != (if kind.1 { "door_shut" } else { "done" }) {
          wrong.push("\{kind.0}: \{said}")
        }
      }
      assert_eq(wrong, [])
    },
  )
}

///|
/// What a timer waits for is not asked of one of two rows that a condition chooses between: neither is held
/// for it yet.
fn of_waiting(h : @m.Host[Errand, @m.Plain]) -> Kinds[Errand, @m.Plain] {
  of_errand(h).filter(kind => kind.0 != "counts, of one of two")
}

///|
/// Timers that ask each kind, and rules that are told by one what is due, each kind in each place.
fn due_every_kind() -> (
  Array[(@m.Timer[Errand], Array[@m.Step[@m.Answer[Errand, @m.Due]]])],
  Means,
  Array[String],
) {
  let means : Means = Map([])
  let targets = []
  let mut n = 0
  let going = (
    name : String,
    while_ : (@m.Host[Errand, @m.Plain]) -> @m.Expr[Errand, @m.Plain, Bool],
  ) => @m.timer(name, of=errand, at=e => e.made, while_~)
  ignore(
    going("count", h => {
      n = of_waiting(h).length()
      @m.lit(true)
    }),
  )
  let timers = Array::makei(n, i => {
    let label = "while \{i}"
    targets.push(label)
    (
      going("While\{i}", h => {
        means[label] = of_waiting(h)[i].2
        h[errand.f.label].equals(@m.lit(label)) & of_waiting(h)[i].1
      }),
      [
        @m.at(errand, _ => @m.own_row(), (h, _) => {
          @m.always(
            errand_pen.apply(h.set(errand.f.flag, @m.some(@m.lit(true)))),
          )
        }),
      ],
    )
  })
  targets.push("the moment")
  timers.push(
    (
      going("Due", h => h[errand.f.label].equals(@m.lit("the moment"))),
      tried_everywhere("due", means, targets, of_cause, of_cause, of_cause),
    ),
  )
  (timers, means, targets)
}

///|
async test "whatever a timer asks and its rules are told, it is worked out" {
  let (timers, means, targets) = due_every_kind()
  let run = running(sends=_ => [])
  on_both_set(
    "due_kinds",
    runs_errands([run.part(), ..timers.map(t => t.0.part())], wires=w => {
      timers.each(t => w.on(t.0.due(), t.1))
    }),
    async fn(t) {
      let who = who_goes(t)
      seeded(t, targets, who)
      t.pass(@m.minutes(1))
      // One that did not go off has left the errand as it was.
      let still = Map::from_iter(
        means
        .iter()
        .filter(m => m.0.has_prefix("while") && !m.1)
        .map(m => (m.0, ())),
      )
      for row in t.rows(errand) {
        if still.contains(row[errand.f.label]) {
          assert_true(row[errand.f.flag] is None)
        }
      }
      came_to(t, Map::from_iter(means.iter().filter(m => !still.contains(m.0))))
    },
  )
}

///|
struct Both {}

///|
/// Two errands are done at once.
let both_go : @m.Interaction[Both, Unit, @m.System] = @m.interaction(
  "BothGo",
  who=@m.system,
  outcome=@m.done(),
  _ => Both::{ },
)

///|
fn both_go_rules(_ : Both, _ : @m.Me[Both, @m.System]) -> Array[@m.Step[Both]] {
  ["first", "second"].mapi((place, label) => {
    @m.at(
      errand,
      _ => {
        @m.by_key(
          [errand.f.label.matches(@m.lit(label))],
          missing=@m.refuse(not_there),
        )
      },
      (h, _) => {
        errand_pen.in_turn(
          place~,
          @m.always(
            errand_pen.apply(
              h.moves(errand.f.state, from=[Idle], to=Went, or_refuse=moved_on),
            ),
          ),
        )
      },
    )
  })
}

///|
/// Those that speak of an errand that has caused a rule.
fn of_a_going(e : @m.Event[Errand, Errand]) -> Kinds[Errand, Errand] {
  let f = errand.f
  [
    ("a column", e[f.n].equals(@m.lit(3L)), true),
    ("the id", e.id().equals(e.id()), true),
    ("still counts", runners.is_live(e[f.runner]), true),
    ("counts no longer", runners.is_live(e[f.gone]), false),
    ("counts through another", mates.is_live(e[f.mate]), true),
    ("no longer through another", mates.is_live(e[f.gone_mate]), false),
    ("when it was received", e.received().at_least(e[f.made]), true),
    ..of_nothing(e.now()),
  ]
}

///|
/// One rule and two causes: where the expression holds the second goes last, and else the first. The last to
/// write is the one whose value stays.
async test "whatever the turns of two causes go by, it is worked out" {
  let means : Means = Map([])
  let targets = ["first", "second"]
  let modules = runs_errands([both_go.part()], wires=w => {
    w.when_asked(both_go, both_go_rules)
    let mut n = 1
    for i = 0; i < n; i = i + 1 {
      let label = "turn \{i}"
      targets.push(label)
      w.on(errand.f.state.enters(Went), [
        @m.at(
          errand,
          _ => {
            @m.by_key(
              [errand.f.label.matches(@m.lit(label))],
              missing=@m.refuse(not_there),
            )
          },
          (h, e) => {
            let kinds = of_a_going(e)
            n = kinds.length()
            let (_, ast, holds) = kinds[i]
            means[label] = holds
            let first = e[errand.f.label].equals(@m.lit("first"))
            let (one, three) = (@m.lit(1L), @m.lit(3L))
            let goes_by = @m.choose(
              ast,
              @m.choose(first, one, three),
              @m.choose(first, three, one),
            )
            errand_pen.in_turn(
              place=i,
              by=[goes_by.first_least()],
              @m.always(
                errand_pen.apply(
                  h.set(
                    errand.f.flag,
                    @m.some(e[errand.f.label].equals(@m.lit("second"))),
                  ),
                ),
              ),
            )
          },
        ),
      ])
    }
  })
  on_both_set("turn_kinds", modules, async fn(t) {
    seeded(t, targets, who_goes(t))
    ignore(t.app().dispatch(both_go, by=t.door().system("the desk"), []))
    let flags = Map(
      t.rows(errand).map(r => (r[errand.f.label], r[errand.f.flag])),
    )
    let wrong = means
      .iter()
      .filter(m => flags.get(m.0) != Some(Some(m.1)))
      .collect()
    @debug.assert_eq(wrong, [])
    assert_true(means.length() > 18)
  })
}

///|
/// Tells by the flag of the errand which way the answer went.
fn[V] flagged(h : @m.Host[Errand, V], flag : Bool) -> @m.Cases[Errand, V] {
  @m.always(errand_pen.apply(h.set(errand.f.flag, @m.some(@m.lit(flag)))))
}

///|
async test "not done and then done after all is taken back every time, though the clock stands still" {
  let run = errand_pen.process(
    "Run",
    state=e => e.state,
    starts=[Asked],
    sends=_ => [],
    retry=@m.retry(times=5, within=@m.minutes(10)),
    receipt=_ => (),
    completed=(_, h, _) => ends_in(h, Went),
    failed=(h, _) => ends_in(h, Stayed),
    unknown=Unclear,
    look_up=@m.never_look_up(why="nobody can be asked"),
    turned=@m.turned_does(completed=(_, h, _) => flagged(h, true)),
    late=@m.late_does(completed=(_, h, _) => flagged(h, false)),
  )
  on_both_set("taken_back", runs_errands([run.part()]), async fn(t) {
    let who = who_goes(t)
    for i in 0..<20 {
      let id = sent_out(t, "no \{i}", who)
      t.answers(run, id, Failed(code="no", message=""))
      t.answers(run, id, Completed([]))
    }
    assert_eq(
      t.rows(errand).map(r => r[errand.f.flag]),
      Array::make(20, Some(true)),
    )
  })
}
