// The whole way, with nothing put in the place of anything: from what somebody asks for, through
// what is sent, received and falls due, to the rows it leaves.

///|
fn refusal(code : String, status~ : Int32 = 409) -> @plan.RefusalPlan {
  { code, status, }
}

///|
let words : @plan.TypePlan = NotPersonal(Text(0, 200), "a word of the example")

///|
fn column(
  name : String,
  ty : @plan.TypePlan,
  how : @plan.How,
  owners~ : Array[@plan.OwnerPlan] = [],
) -> @plan.ColumnPlan {
  { name, ty, how, owners, group: None, }
}

///|
fn state(
  all : Array[String],
  born : Array[String],
  next : Array[(String, Array[String])],
) -> @plan.ColumnPlan {
  column(
    "state",
    OneOf(all),
    State({ all, born, next, erases: [], said_erases: true, }),
  )
}

///|
fn cell(
  row : @plan.Row,
  from : String,
  column : String,
  ty : @plan.TypePlan,
  hops~ : Array[@plan.Hop] = [],
) -> @plan.Ast {
  Cell(row, { from, hops, column, ty, })
}

///|
fn put(column : String, value : @plan.Ast) -> @plan.CellPlan {
  { column, value, even_if: [], }
}

///|
fn item(name : String, ty : @plan.TypePlan) -> @plan.ItemPlan {
  {
    name,
    ty,
    whose: None,
    seen: false,
    missing: None,
    repeats: false,
    only_noted: false,
    holder: None,
    owners: [],
  }
}

///|
fn step(
  name : String,
  entity : String,
  host : @plan.HostPlan,
  effects : Array[@plan.EffectPlan],
) -> @plan.StepPlan {
  {
    name,
    entity,
    host,
    arms: [{ if_: Always, then: Apply(effects), }],
    line: None,
  }
}

///|
fn moves(from : Array[String], to : String) -> @plan.EffectPlan {
  Moves(column="state", from~, to~, or_refuse=Some(refusal("gone_on")))
}

///|
let user : @plan.EntityPlan = {
  name: "User",
  columns: [
    column("name", Personal(Text(1, 100), false), Mutable, owners=[
      {
        path: { from: "User", hops: [], column: "id", ty: Id("User"), },
        to: "User",
        shared: false,
        once: true,
      },
    ]),
    column("account", Secret(Text(1, 100)), Mutable),
    state(["Active", "Stopped"], ["Active"], [
      ("Active", ["Stopped"]),
      ("Stopped", ["Active"]),
    ]),
  ],
  projects: None,
}

///|
let payout : @plan.EntityPlan = {
  name: "Payout",
  columns: [
    column("owner", Id("User"), Link),
    column("amount", Decimal(18, 2), Fixed),
    state(["Asking", "Sent", "Refused", "Unclear"], ["Asking"], [
      ("Asking", ["Sent", "Refused", "Unclear"]),
      ("Unclear", ["Sent", "Refused"]),
      ("Refused", ["Sent"]),
      ("Sent", ["Refused"]),
    ]),
    column("reference", Opt(words), Kept(Ok(Null))),
  ],
  projects: None,
}

///|
/// A place that is held until a moment, and of which somebody is reminded before.
let place : @plan.EntityPlan = {
  name: "Place",
  columns: [
    state(["Open", "Taken", "Lapsed"], ["Open"], [("Open", ["Taken", "Lapsed"])]),
    column("until", Time, Mutable),
    column("reminds", Opt(Time), Mutable),
  ],
  projects: None,
}

///|
let reminder : @plan.EntityPlan = {
  name: "Reminder",
  columns: [column("place", Id("Place"), Link)],
  projects: None,
}

///|
let anybody : @plan.WhoPlan = {
  kind: Account,
  name: "user",
  of: Some(user),
  live: [
    {
      cond: Apply(Equal, [
        Mine({
          from: "User",
          hops: [],
          column: "state",
          ty: OneOf(["Active", "Stopped"]),
        }),
        Lit(Choice("Active")),
      ]),
      or_refuse: refusal("stopped", status=403),
    },
  ],
  never_stops: None,
  layer: None,
  only: [],
  waiver: None,
}

///|
let bank : @plan.WhoPlan = {
  kind: Outside,
  name: "bank",
  of: None,
  live: [],
  never_stops: None,
  layer: None,
  only: [],
  waiver: None,
}

///|
fn by_user(id : String) -> @plan.ByPlan {
  {
    kind: Account,
    name: "user",
    id,
    claims: [],
    layers: [
      {
        hung: true,
        name: "user",
        of: "User",
        id,
        through: None,
        gone: refusal("not_allowed", status=403),
      },
    ],
    until: None,
  }
}

///|
let by_bank : @plan.ByPlan = {
  kind: Outside,
  name: "bank",
  id: "bank",
  claims: [],
  layers: [],
  until: None,
}

///|
fn ask(
  name : String,
  who : @plan.WhoPlan,
  items : Array[@plan.ItemPlan],
) -> @plan.AskPlan {
  {
    name,
    who,
    items,
    checks: [],
    needs: [],
    once: None,
    outcome: Done(ignoring=[]),
    appends: [],
    ones: [],
    reads: [],
    rewrites: [],
    refuses: [],
    digests: [],
    steps: [],
    decides: false,
  }
}

///|
let pay_out : @plan.AskPlan = {
  ..ask("PayOut", anybody, [item("amount", Decimal(18, 2))]),
  outcome: StateOf(entity="Payout", column="state"),
  appends: ["Payout"],
  decides: true,
}

///|
/// The bank reports that a place was paid for.
let deposited : @plan.AskPlan = {
  ..ask("Deposited", bank, [item("number", words), item("place", Id("Place"))]),
  once: Some(Reported(["number"], sent_as=[])),
  steps: [
    step(
      "take",
      "Place",
      At(
        ById(
          cell(Event, "Deposited", "place", Id("Place")),
          missing=Some(Refuse(refusal("not_found", status=404))),
        ),
      ),
      [moves(["Open"], "Taken")],
    ),
  ],
}

///|
fn sent(from : Array[String]) -> @plan.StepPlan {
  step("sent", "Payout", At(OwnRow), [
    moves(from, "Sent"),
    Set(put("reference", cell(Event, "SendPayout", "reference", words))),
  ])
}

///|
let taken_back : @plan.StepPlan = step("taken_back", "Payout", At(OwnRow), [
  moves(["Sent"], "Refused"),
])

///|
let send_payout : @plan.ProcessPlan = {
  name: "SendPayout",
  entity: "Payout",
  column: "state",
  starts: ["Asking"],
  sends: [
    {
      name: "amount",
      ty: Decimal(18, 2),
      value: cell(Host, "Payout", "amount", Decimal(18, 2)),
      anew: None,
    },
    {
      name: "to",
      ty: Personal(Text(1, 100), false),
      value: cell(Host, "Payout", "name", Personal(Text(1, 100), false), hops=[
        { via: "owner", to: "User", maybe: false, now: false, },
      ]),
      anew: Some("his name as it is then"),
    },
    {
      name: "account",
      ty: Secret(Text(1, 100)),
      value: cell(Host, "Payout", "account", Secret(Text(1, 100)), hops=[
        { via: "owner", to: "User", maybe: false, now: false, },
      ]),
      anew: Some("it is never written down"),
    },
  ],
  times: 2,
  within: 60_000L,
  unknown: "Unclear",
  look_up: Every(30_000L),
  receipt: [item("reference", words)],
  checks: [],
  completed: [sent(["Asking", "Unclear"])],
  failed: [
    step("refused", "Payout", At(OwnRow), [
      moves(["Asking", "Unclear"], "Refused"),
    ]),
  ],
  turned: Rules(completed=[sent(["Refused"])], failed=[taken_back]),
  late: OnlyRecorded("the example leaves it to somebody"),
}

///|
let open_places : @plan.Ast = Apply(Equal, [
  cell(Host, "Place", "state", OneOf(["Open", "Taken", "Lapsed"])),
  Lit(Choice("Open")),
])

///|
fn node(
  entity : String,
  happens : @plan.HappensPlan,
  from? : @plan.FromPlan,
) -> @plan.NodePlan {
  { entity, happens, from, }
}

///|
fn lock(
  entity : String,
  reach : @plan.Reach,
  strength : @plan.Strength,
  why : @plan.Why,
) -> @plan.LockPlan {
  { entity, reach, strength, why, when: Round(0), at: "the test", }
}

///|
/// What the only rule of a cause does, which is about the row itself.
fn own_row(
  root : @plan.RootKey,
  happens : @plan.HappensPlan,
  entity : String,
  rule : @plan.StepPlan,
  columns : Array[String],
  state : String,
  why : @plan.Why,
) -> @plan.RootPlan {
  let from = rule.from(node=0, step=0, branch=Arm(0), effect=0)
  {
    root,
    nodes: [
      node(entity, happens),
      node(entity, Changed(columns), from~),
      node(entity, Enters(column="state", state~), from~),
    ],
    rows: [lock(entity, Cause, Change, why)],
    keys: [],
  }
}

///|
/// An answer for which there is no rule.
fn nothing_to_do(root : @plan.RootKey) -> @plan.RootPlan {
  {
    root,
    nodes: [node("Payout", Answered)],
    rows: [lock("Payout", Cause, KeyShare, AnsweredLate)],
    keys: [],
  }
}

///|
/// The locks are written by hand here, so that this stands by itself.
let roots : Array[@plan.RootPlan] = {
  let handed_over : @plan.FromPlan = {
    node: 0,
    rule: "PayOut",
    step: 0,
    branch: Decided,
    effect: 0,
  }
  let take = deposited.steps[0]
  let taken = take.from(node=0, step=0, branch=Arm(0), effect=0)
  let answer = (root, rule, columns, state) => {
    own_row(root, Answered, "Payout", rule, columns, state, Answered)
  }
  [
    {
      root: Asked("PayOut"),
      nodes: [
        node("PayOut", Asked),
        node("Payout", Born, from=handed_over),
        node("Payout", Enters(column="state", state="Asking"), from=handed_over),
      ],
      rows: [lock("User", Layer(0), Share, Caller)],
      keys: [],
    },
    {
      root: Asked("Deposited"),
      nodes: [
        node("Deposited", Asked),
        node("Place", Changed(["state"]), from=taken),
        node("Place", Enters(column="state", state="Taken"), from=taken),
      ],
      rows: [lock("Place", Hosts(node=0, rule="take"), Change, Host)],
      keys: [
        { key: Once, why: Reported, node: 0, when: Round(0), at: "the test", },
      ],
    },
    answer(
      Completed("SendPayout"),
      send_payout.completed[0],
      ["state", "reference"],
      "Sent",
    ),
    answer(Failed("SendPayout"), send_payout.failed[0], ["state"], "Refused"),
    answer(Unknown("SendPayout"), send_payout.lost(), ["state"], "Unclear"),
    answer(
      TurnedCompleted("SendPayout"),
      sent(["Refused"]),
      ["state", "reference"],
      "Sent",
    ),
    answer(TurnedFailed("SendPayout"), taken_back, ["state"], "Refused"),
    nothing_to_do(Nowhere("SendPayout")),
    own_row(Due("Lapse"), Due, "Place", lapse, ["state"], "Lapsed", Due),
    {
      root: Due("Remind"),
      nodes: [
        node("Place", Due),
        node(
          "Reminder",
          Born,
          from=remind.from(node=0, step=0, branch=Arm(0), effect=0),
        ),
      ],
      rows: [lock("Place", Cause, Change, Due)],
      keys: [],
    },
  ]
}

///|
let lapse : @plan.StepPlan = step("lapse", "Place", At(OwnRow), [
  moves(["Open"], "Lapsed"),
])

///|
let remind : @plan.StepPlan = step("remind", "Place", At(OwnRow), [
  Born(entity="Reminder", [put("place", IdOf(Host))]),
])

///|
let application : @plan.Program = {
  let program : @plan.Program = {
    ..@plan.Program::empty(),
    entities: [user, payout, place, reminder],
    limits: ["User", "Payout", "Place", "Reminder"].map(entity => @plan.LimitsPlan::{
      entity,
      keys: [],
      gates: [],
      checks: [],
      aparts: [],
      one_of: [],
      on_remove: Map([]),
      sequences: [],
    }),
    asks: [pay_out, deposited],
    processes: [send_payout],
    timers: [
      {
        name: "Lapse",
        entity: "Place",
        at: "until",
        while_: open_places,
        steps: [lapse],
      },
      {
        name: "Remind",
        entity: "Place",
        at: "reminds",
        while_: open_places,
        steps: [remind],
      },
    ],
    unfinished: Some({ who: Some(anybody), why: "", tries: 2, apart: 60_000L, }),
    fingerprint: "outside",
  }
  { ..program, roots, }
}

///|
let codes : @code.Codes = Map::from_array([
  (
    Decide("PayOut"),
    @code.Code::Decide((ctx, told) => {
      ignore(ctx)
      [
        Append(
          entity="Payout",
          id=None,
          Map::from_array([
            ("owner", Text("ann")),
            ("amount", told["amount"]),
            ("state", Text("Asking")),
          ]),
        ),
      ]
    }),
  ),
])

///|
/// Both databases, and an error in words.
async fn on_both(name : String, f : async (@trial.Bench) -> Unit) -> Unit {
  @trial.on_both("outside_real_\{name}", application, codes, async fn(bench) {
    bench.seed([
      (
        "User",
        "ann",
        {
          "name": Text("Ann"),
          "account": Text("secret-Ann"),
          "state": Text("Active"),
        },
      ),
      (
        "User",
        "cat",
        {
          "name": Text("Cat"),
          "account": Text("secret-Cat"),
          "state": Text("Stopped"),
        },
      ),
    ])
    f(bench)
  }) catch {
    @trial.On(dialect, @run.Stop::Broken(why)) =>
      fail("on \{@debug.to_string(dialect)}: broken: \{why}")
    err => fail(@debug.to_string(err))
  }
}

///|
async fn pays_out(bench : @trial.Bench, amount : Int64) -> @plan.RowKey {
  let done = @engine.dispatch(
    bench.engine,
    Asked(
      interaction="PayOut",
      by=by_user("ann"),
      cells={ "amount": Int(amount) },
      seen=Map([]),
    ),
  )
  guard done.result is Some((row, _)) else { fail("no payout") }
  row
}

///|
/// The bank as this side sees it.
priv struct Bank {
  sent : Array[String]
  keys : Array[String]
  replies : Array[@code.Reply]
  answers : Array[@code.Reply]
}

///|
suberror Away

///|
fn Bank::new(replies~ : Array[@code.Reply] = []) -> Bank {
  { sent: [], keys: [], replies, answers: [], }
}

///|
fn Bank::worker(
  self : Bank,
  engine : @engine.Engine,
  name~ : String = "one",
) -> @outside.Worker raise {
  @outside.Worker::new(engine, name~, [
    {
      process: "SendPayout",
      send: it => {
        self.sent.push("\{it.attempt} \{@text.json_text(it.content)}")
        self.keys.push(it.key)
        if self.replies.is_empty() {
          raise Away
        }
        self.replies.remove(0)
      },
      look_up: Some(_ => {
        if self.answers.is_empty() {
          raise Away
        }
        self.answers.remove(0)
      }),
    },
  ])
}

///|
fn done_with(reference : String) -> @code.Reply {
  Completed({ "reference": Text(reference) })
}

///|
async fn state_of(bench : @trial.Bench, row : @plan.RowKey) -> String {
  match bench.table(row.entity).iter().find_first(r => r.key == row) {
    Some({ cells: { "state": Text(state), .. }, .. }) => state
    _ => "gone"
  }
}

///|
async fn left(bench : @trial.Bench) -> Array[String] {
  @outside.leftovers(bench.engine, by=by_user("ann")).map(l => {
    "\{l.at} \{l.why}"
  })
}

///|
async test "real: a payout is sent, and the answer is done" {
  on_both("sent", async fn(bench) {
    let bank = Bank::new(replies=[done_with("b7")])
    let one = bank.worker(bench.engine)
    let row = pays_out(bench, 1250L)
    assert_eq(one.deliver_round(@run.Halt::new()).did, 1)
    assert_eq(bank.sent, [
      "1 {\"amount\":\"12.50\",\"to\":\"Ann\",\"account\":\"secret-Ann\"}",
    ])
    assert_eq(state_of(bench, row), "Sent")
    assert_eq(bench.table("Payout")[0].cells.get("reference"), Some(Text("b7")))
    // The same letter once more changes nothing.
    let again = @outside.receive(
      bench.engine,
      Answered(
        process="SendPayout",
        by=by_bank,
        key=bank.keys[0],
        done_with("b7"),
      ),
    )
    assert_true(again is Done({ replayed: true, .. }))
    assert_eq(left(bench), [])
  })
}

///|
async test "real: when all attempts are used up it is unclear, and looked up" {
  on_both("unclear", async fn(bench) {
    let bank = Bank::new()
    let one = bank.worker(bench.engine)
    let row = pays_out(bench, 1250L)
    let round = async fn() { one.deliver_round(@run.Halt::new()).did }
    assert_eq(round(), 1)
    bench.clock.pass(30_000L)
    assert_eq(round(), 1)
    assert_eq(round(), 1)
    assert_eq(state_of(bench, row), "Unclear")
    bank.answers.push(done_with("b7"))
    bench.clock.pass(30_000L)
    assert_eq(round(), 1)
    assert_eq(bank.sent.length(), 2)
    assert_eq(state_of(bench, row), "Sent")
  })
}

///|
async test "real: the bank takes back that it has failed" {
  on_both("turned", async fn(bench) {
    let bank = Bank::new(replies=[Failed(code="no", message="Ann is not known")])
    let one = bank.worker(bench.engine)
    let row = pays_out(bench, 1250L)
    assert_eq(one.deliver_round(@run.Halt::new()).did, 1)
    assert_eq(state_of(bench, row), "Refused")
    bench.clock.pass(1L)
    let told = async fn(reply : @code.Reply) {
      @outside.receive(
        bench.engine,
        Answered(process="SendPayout", by=by_bank, key=bank.keys[0], reply),
      )
    }
    assert_true(told(done_with("b7")) is Done(_))
    assert_eq(state_of(bench, row), "Sent")
    assert_eq(left(bench), ["SendPayout turned"])
    // The old letter once more is not a change of mind.
    bench.clock.pass(1L)
    assert_true(
      told(Failed(code="no", message="Ann is not known")) is Refused(_),
    )
    assert_eq(state_of(bench, row), "Sent")
  })
}

///|
/// Tells one answer after the other about the only payout, and where the row stands after each. Words
/// that begin with "to" are somebody of the application who moves the row by hand.
async fn tells(
  name : String,
  all : Array[String],
  leaves : Array[String],
) -> Unit {
  on_both(name, async fn(bench) {
    let out = []
    let row = pays_out(bench, 1250L)
    for one in all {
      bench.clock.pass(1L)
      if one is [.. "to ", .. state] {
        sql(bench, "UPDATE \"Payout\" SET \"state\" = '\{state}'")
        continue
      }
      let reply = if one is [.. "sent ", .. reference] {
        done_with(reference.to_owned())
      } else {
        @code.Reply::Failed(code=one, message="")
      }
      let heard = @outside.receive(
        bench.engine,
        Answered(
          process="SendPayout",
          by=by_bank,
          key=@outside.request_key("SendPayout", row),
          reply,
        ),
      )
      let word = match heard {
        Done({ replayed: true, .. }) => "before"
        Done(_) => "done"
        Refused(why) => why.code
        Waiting => "waiting"
      }
      out.push("\{word}, \{state_of(bench, row)}")
    }
    out.push(left(bench).join(", "))
    assert_eq(out, leaves)
  })
}

///|
async test "real: failed twice, and somebody has said it was sent" {
  tells("moved_1", ["no", "to Sent", "never"], [
    "done, Refused", "done, Refused", "SendPayout turned",
  ])
}

///|
async test "real: taken back, and somebody has said it was sent all the same" {
  tells("moved_2", ["sent a", "no", "to Sent", "never"], [
    "done, Sent", "done, Refused", "done, Refused", "SendPayout turned",
  ])
}

///|
async test "real: sent twice is left to somebody" {
  tells("moved_3", ["sent a", "sent b"], [
    "done, Sent", "kept_for_review, Sent", "SendPayout differs",
  ])
}

///|
async test "real: sent twice, and somebody has said it was not" {
  tells("moved_4", ["sent a", "to Refused", "sent b"], [
    "done, Sent", "done, Sent", "SendPayout turned",
  ])
}

///|
async test "real: while the row waits for an answer once more, any answer is the one it waits for" {
  tells("moved_6", ["no", "to Asking", "never"], [
    "done, Refused", "done, Refused", "",
  ])
}

///|
async test "real: the same where nobody knew what had become of it" {
  tells("moved_7", ["sent a", "to Unclear", "sent b"], [
    "done, Sent", "done, Sent", "",
  ])
}

///|
async test "real: word for word the same is an old letter, wherever the row stands" {
  tells("moved_5", ["sent a", "to Refused", "sent a"], [
    "done, Sent", "before, Refused", "",
  ])
}

///|
async test "real: timers go off once for each moment, after what came before" {
  on_both("timers", async fn(bench) {
    let start = bench.clock.clock()()
    let one = Bank::new().worker(bench.engine)
    let due = async fn() { one.due_round(@run.Halt::new()).did }
    bench.seed([
      (
        "Place",
        "a",
        {
          "state": Text("Open"),
          "until": Int(start + 1000L),
          "reminds": Int(start + 500L),
        },
      ),
      (
        "Place",
        "b",
        { "state": Text("Open"), "until": Int(start + 1000L), "reminds": Null },
      ),
    ])
    assert_eq(due(), 0)
    bench.clock.pass(500L)
    assert_eq(due(), 1)
    // It leaves the place as it is, and does not go off again.
    assert_eq(due(), 0)
    assert_eq(due(), 0)
    assert_eq(bench.table("Reminder").length(), 1)
    // Paid for before its moment; the other is not.
    let paid = @outside.receive(
      bench.engine,
      Reported(interaction="Deposited", by=by_bank, cells={
        "number": Text("7"),
        "place": Text("a"),
      }),
    )
    assert_true(paid is Done(_))
    bench.clock.pass(500L)
    assert_eq(due(), 1)
    assert_eq(state_of(bench, { entity: "Place", id: "a", }), "Taken")
    assert_eq(state_of(bench, { entity: "Place", id: "b", }), "Lapsed")
    // Too late for the other.
    bench.clock.pass(1L)
    let late = @outside.receive(
      bench.engine,
      Reported(interaction="Deposited", by=by_bank, cells={
        "number": Text("8"),
        "place": Text("b"),
      }),
    )
    assert_true(late is Refused({ code: "gone_on", .. }))
    assert_eq(left(bench), ["Deposited gone_on"])
  })
}

///|
async fn sql(bench : @trial.Bench, text : String) -> Unit {
  ignore(bench.engine.env.driver.execute(text, []))
}

///|
async test "real: an answer for a row that is gone, or has gone on, ends, and what comes after it is done" {
  on_both("nowhere", async fn(bench) {
    let bank = Bank::new(replies=[Accepted, Accepted, Accepted])
    let one = bank.worker(bench.engine)
    let gone = pays_out(bench, 100L)
    let past = pays_out(bench, 200L)
    let there = pays_out(bench, 300L)
    assert_eq(one.deliver_round(@run.Halt::new()).did, 3)
    sql(bench, "DELETE FROM \"Payout\" WHERE \"id\" = '\{gone.id}'")
    sql(
      bench,
      "UPDATE \"Payout\" SET \"state\" = 'Refused' WHERE \"id\" = '\{past.id}'",
    )
    for row in [gone, past] {
      let heard = @outside.receive(
        bench.engine,
        Answered(
          process="SendPayout",
          by=by_bank,
          key=@outside.request_key("SendPayout", row),
          done_with("b7"),
        ),
      )
      assert_true(heard is Done({ nowhere: true, .. }))
      bench.clock.pass(1L)
    }
    // That it is on record is enough for the one that has gone on.
    assert_eq(left(bench), ["SendPayout nowhere"])
    assert_eq(state_of(bench, past), "Refused")
    let heard = @outside.receive(
      bench.engine,
      Answered(
        process="SendPayout",
        by=by_bank,
        key=@outside.request_key("SendPayout", there),
        done_with("b8"),
      ),
    )
    assert_true(heard is Done({ nowhere: false, .. }))
    assert_eq(state_of(bench, there), "Sent")
    assert_eq(one.received_round(@run.Halt::new()).did, 0)
  })
}

///|
async test "real: a step the database refuses is counted, and given up in the end" {
  on_both("poisoned", async fn(bench) {
    let one = Bank::new().worker(bench.engine)
    let due = async fn() { one.due_round(@run.Halt::new()).did }
    let now = bench.clock.clock()()
    bench.seed([
      (
        "Place",
        "a",
        { "state": Text("Open"), "until": Int(now + 1L), "reminds": Int(now) },
      ),
    ])
    // Nothing of its transaction can be used any more after that.
    sql(bench, "ALTER TABLE \"Reminder\" RENAME TO \"Elsewhere\"")
    bench.clock.pass(1L)
    assert_eq(due(), 0)
    assert_eq(left(bench), [])
    bench.clock.pass(60_000L)
    // The other timer does not wait for it any longer.
    assert_eq(due(), 2)
    assert_eq(left(bench), ["Remind gave_up"])
    assert_eq(state_of(bench, { entity: "Place", id: "a", }), "Lapsed")
  })
}

///|
async test "real: a moment put off right before the row is held does not count any more" {
  in_words(() => {
    @trial.on_postgres("outside_real_put_off", async fn(url) {
      let bench = @trial.Bench::postgres(
        url~,
        schema="axiom_test_put_off",
        application,
        codes,
      )
      let now = bench.clock.clock()()
      bench.seed([
        (
          "Place",
          "a",
          { "state": Text("Open"), "until": Int(now), "reminds": Null },
        ),
      ])
      let stops = @trial.Stops::new(point => point is BeforeRow(_, _, _))
      let one = Bank::new().worker(bench.engine.probed(stops.probe()))
      @async.with_task_group(async fn(group) {
        let round = group.spawn(() => one.due_round(@run.Halt::new()))
        ignore(stops.reached())
        sql(bench, "UPDATE \"Place\" SET \"until\" = \{now + 1000L}")
        stops.let_go()
        assert_eq(round.wait().did, 0)
      })
      assert_eq(state_of(bench, { entity: "Place", id: "a", }), "Open")
      bench.clock.pass(1000L)
      let round = Bank::new().worker(bench.engine).due_round(@run.Halt::new())
      assert_eq(round.did, 1)
      assert_eq(state_of(bench, { entity: "Place", id: "a", }), "Lapsed")
      bench.close()
    })
  })
}

///|
async test "real: a timer that goes off right before the row is held does not go off once more" {
  in_words(() => {
    @trial.on_postgres("outside_real_at_once", async fn(url) {
      let bench = @trial.Bench::postgres(
        url~,
        schema="axiom_test_at_once",
        application,
        codes,
      )
      let now = bench.clock.clock()()
      bench.seed([
        (
          "Place",
          "a",
          {
            "state": Text("Open"),
            "until": Int(now + 1000L),
            "reminds": Int(now),
          },
        ),
      ])
      let stops = @trial.Stops::new(point => point is BeforeRow(_, _, _))
      let one = Bank::new().worker(bench.engine.probed(stops.probe()))
      let two = Bank::new().worker(bench.engine)
      @async.with_task_group(async fn(group) {
        let round = group.spawn(() => one.due_round(@run.Halt::new()))
        ignore(stops.reached())
        assert_eq(two.due_round(@run.Halt::new()).did, 1)
        stops.let_go()
        assert_eq(round.wait().did, 0)
      })
      // The row is as it was, and only that it went off tells the second.
      assert_eq(bench.table("Reminder").length(), 1)
      bench.close()
    })
  })
}

///|
async test "real: only those who were named and still count see what is left" {
  on_both("who", async fn(bench) {
    let mut why = ""
    let _ = @outside.leftovers(bench.engine, by=by_user("cat")) catch {
      @run.Stop::Refused(plan, ..) => {
        why = plan.code
        []
      }
      err => raise err
    }
    assert_eq(why, "stopped")
  })
}

///|
async fn in_words(f : async () -> Unit) -> Unit {
  f() catch {
    @run.Stop::Broken(why) => fail("broken: \{why}")
    err => raise err
  }
}

///|
async test "real: what is due and what is to be sent next door is not touched" {
  in_words(() => {
    @trial.on_postgres("outside_real_next_door", async fn(url) {
      let open = async fn(schema) {
        let bench = @trial.Bench::postgres(url~, schema~, application, codes)
        bench.seed([
          (
            "User",
            "ann",
            {
              "name": Text("Ann"),
              "account": Text("secret-Ann"),
              "state": Text("Active"),
            },
          ),
          (
            "Place",
            "a",
            { "state": Text("Open"), "until": Int(1L), "reminds": Null },
          ),
        ])
        ignore(pays_out(bench, 100L))
        bench
      }
      let here = open("axiom_test_here")
      let there = open("axiom_test_there")
      let bank = Bank::new(replies=[done_with("b7"), done_with("b7")])
      let one = bank.worker(here.engine)
      let halt = @run.Halt::new()
      assert_eq(one.due_round(halt).did, 1)
      assert_eq(one.deliver_round(halt).did, 1)
      assert_eq(state_of(here, { entity: "Place", id: "a", }), "Lapsed")
      assert_eq(state_of(there, { entity: "Place", id: "a", }), "Open")
      assert_eq(
        there.table("Payout")[0].cells.get("state"),
        Some(Text("Asking")),
      )
      assert_eq(bank.sent.length(), 1)
      there.close()
      here.close()
    })
  })
}

///|
async test "real: two processes on one PostgreSQL send everything once" {
  in_words(() => {
    @trial.on_postgres("outside_real_two", async fn(url) {
      let schema = "axiom_test_two"
      let first = @trial.Bench::postgres(url~, schema~, application, codes)
      // Another process has its own connections and its own engine.
      let mark = if url.contains("?") { "&" } else { "?" }
      let driver = @driver.PostgresDriver::open(
        "\{url}\{mark}options=-csearch_path%3D\{schema}",
        max_connections=4,
      )
      let second = @engine.Engine::open(
        @run.Env::new(
          first.engine.env.cap,
          driver,
          application,
          clock=first.clock.clock(),
          blobs=None,
          settings=Map([]),
          digest_keys=Map([]),
          in_test=true,
        ),
        codes,
        post_commit=[],
        take_back=false,
        table=@meet.judged(application).table,
      )
      first.seed([
        (
          "User",
          "ann",
          {
            "name": Text("Ann"),
            "account": Text("secret-Ann"),
            "state": Text("Active"),
          },
        ),
      ])
      for i in 0..<20 {
        ignore(pays_out(first, 100L + i.to_int64()))
      }
      let now = first.clock.clock()()
      first.seed([
        (
          "Place",
          "a",
          { "state": Text("Open"), "until": Int(now + 1L), "reminds": Int(now) },
        ),
      ])
      first.clock.pass(1L)
      let halt = @run.Halt::new()
      let banks = [first.engine, second].map(engine => {
        let bank = Bank::new(replies=Array::make(20, done_with("b7")))
        (bank, engine)
      })
      @async.with_task_group(async fn(group) {
        for i, one in banks {
          let worker = one.0.worker(one.1, name="process \{i}")
          group.spawn_bg(() => worker.run(halt))
        }
        for _ in 0..<500 {
          let sent = first
            .table("Payout")
            .iter()
            .filter(r => r.cells.get("state") == Some(Text("Sent")))
            .count()
          if sent == 20 &&
            state_of(first, { entity: "Place", id: "a", }) == "Lapsed" {
            break
          }
          @async.sleep(20)
        }
        @async.sleep(200)
        halt.ask()
      })
      assert_true(
        first
        .table("Payout")
        .iter()
        .all(r => r.cells.get("state") == Some(Text("Sent"))),
      )
      let keys = banks.map(b => b.0.keys).flatten()
      assert_eq(keys.length(), 20)
      assert_eq(Map::from_array(keys.map(k => (k, ()))).length(), 20)
      assert_eq(first.table("Reminder").length(), 1)
      (driver : &@driver.DatabaseDriver).close()
      first.close()
    })
  })
}

///|
/// Every cell of the framework's own tables, in one text.
async fn all_kept(bench : @trial.Bench) -> String {
  let out = StringBuilder()
  for table in ["_Request_", "_Received_", "_Personal_", "_Trouble_", "_Event_"] {
    for row in bench.engine.env.driver.query("SELECT * FROM \"\{table}\"", []) {
      out.write_string(@debug.to_string(row.values))
    }
  }
  out.to_string()
}

///|
async test "real: a secret is sent, and is nowhere else" {
  on_both("secret", async fn(bench) {
    let bank = Bank::new()
    let one = bank.worker(bench.engine)
    ignore(pays_out(bench, 1250L))
    assert_eq(one.deliver_round(@run.Halt::new()).did, 1)
    assert_true(bank.sent[0].contains("secret-Ann"))
    bank.replies.push(done_with("b7"))
    bench.clock.pass(30_000L)
    assert_eq(one.deliver_round(@run.Halt::new()).did, 1)
    assert_true(bank.sent[1].contains("secret-Ann"))
    let kept = all_kept(bench)
    assert_true(kept.contains("b7"))
    assert_true(!kept.contains("secret-Ann"))
  })
}

///|
/// The same answer from the handler, looked up, and by itself.
async fn each_way(
  reply : @code.Reply,
  name : String,
  fits : (String) -> Bool,
) -> Unit {
  on_both(name, async fn(bench) {
    let seen = []
    for way in 0..<3 {
      let bank = Bank::new()
      let one = bank.worker(bench.engine)
      let row = pays_out(bench, 1250L)
      let round = async fn() { one.deliver_round(@run.Halt::new()).did }
      match way {
        0 => {
          bank.replies.push(reply)
          assert_eq(round(), 1)
        }
        1 => {
          bank.replies.push(Accepted)
          bank.answers.push(reply)
          assert_eq(round(), 1)
          bench.clock.pass(30_000L)
          assert_eq(round(), 1)
        }
        _ => {
          bank.replies.push(Accepted)
          assert_eq(round(), 1)
          ignore(
            @outside.receive(
              bench.engine,
              Answered(
                process="SendPayout",
                by=by_bank,
                key=@outside.request_key("SendPayout", row),
                reply,
              ),
            ),
          ) catch {
            @run.Stop::Broken(_) => ()
            err => raise err
          }
        }
      }
      let text = StringBuilder()
      for
        query in [
          "SELECT \"state\", \"reference\" FROM \"Payout\" WHERE \"id\" = '\{row.id}'",
          "SELECT \"step\" = 'answered', \"holder\" FROM \"_Request_\" WHERE \"host_id\" = '\{row.id}'",
          "SELECT \"cause\", \"conclusion\", \"cells\" FROM \"_Received_\" WHERE \"host_id\" = '\{row.id}'",
        ] {
        for found in bench.engine.env.driver.query(query, []) {
          text.write_string(@debug.to_string(found.values))
        }
        text.write_string("| ")
      }
      seen.push(text.to_string())
      // Nothing of this one is left for the next.
      sql(bench, "DELETE FROM \"_Request_\"")
    }
    assert_eq(seen[0], seen[1])
    assert_eq(seen[0], seen[2])
    assert_true(fits(seen[0]))
  })
}

///|
async test "real: whichever way an answer comes, it leaves the same" {
  each_way(done_with("b7"), "ways", text => {
    text.contains("Sent") && text.contains("b7")
  })
}

///|
async test "real: one that is not as declared is not received, whichever way it comes" {
  each_way(Completed({ "reference": Int(1L) }), "wrong_ways", text => {
    text.contains("Asking") && !text.contains("Completed")
  })
}
