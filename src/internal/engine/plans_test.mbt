// A small application written out as a plan, with what it holds: an order out of which money is paid.
// The plan of the locks is written by hand here, so that the engine is proved against it alone.

///|
fn refusal(code : String) -> @plan.RefusalPlan {
  { code, }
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
  name : String,
  all : Array[String],
  born : Array[String],
  next : Array[(String, Array[String])],
  erases~ : Array[String] = [],
) -> @plan.ColumnPlan {
  column(
    name,
    OneOf(all),
    State({ all, born, next, erases, said_erases: true, }),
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
  { column, value, left_out: [], over: None, }
}

///|
fn cells(all : Array[(String, @plan.Value)]) -> @plan.Cells {
  Map::from_array(all)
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
    turns: [],
  }
}

///|
fn lock(
  entity : String,
  reach : @plan.Reach,
  strength : @plan.Strength,
  why : @plan.Why,
  when~ : @plan.When = Round(0),
) -> @plan.LockPlan {
  { entity, reach, strength, why, when, at: "the test", }
}

///|
fn node(
  entity : String,
  happens : @plan.HappensPlan,
  from? : @plan.FromPlan,
) -> @plan.NodePlan {
  { entity, happens, from, }
}

///|
/// What the first arm of the first rule of this node does.
fn by(node : Int32, rule : String, effect~ : Int32 = 0) -> @plan.FromPlan {
  { node, rule, step: 0, branch: Arm(0), effect, }
}

///|
let handed_over : @plan.FromPlan = {
  node: 0,
  rule: "PayOut",
  step: 0,
  branch: Decided,
  effect: 0,
}

///|
/// With what it holds, as the declarations tell it.
fn whole(program : @plan.Program) -> @plan.Program {
  let roots = @locks.roots(program)
  { ..program, roots, doors: @locks.doors(roots), }
}

///|
fn limits(
  entity : String,
  keys~ : Array[@plan.KeyPlan] = [],
  gates~ : Array[@plan.GatePlan] = [],
  checks~ : Array[@plan.CheckPlan] = [],
  on_remove~ : Map[String, @plan.OnRemove] = Map([]),
) -> @plan.LimitsPlan {
  {
    entity,
    keys,
    gates,
    checks,
    aparts: [],
    one_of: [],
    on_remove,
    sequences: [],
  }
}

///|
let user : @plan.EntityPlan = {
  name: "User",
  columns: [
    column("name", Personal(Text(1, 100), on_record=false), Mutable, owners=[
      {
        path: { from: "User", hops: [], column: "id", ty: Id("User"), },
        to: "User",
        shared: false,
        once: true,
      },
    ]),
    state("standing", ["Active", "Stopped"], ["Active"], [
      ("Active", ["Stopped"]),
      ("Stopped", ["Active"]),
    ]),
  ],
  projects: None,
}

///|
let order : @plan.EntityPlan = {
  name: "Order",
  columns: [
    column("owner", Id("User"), Link),
    column("amount", Int, Mutable),
    column("paid_out", Int, Derived),
    column("sent", Int, Kept(Ok(Int(0L)))),
  ],
  projects: None,
}

///|
let payout : @plan.EntityPlan = {
  name: "Payout",
  columns: [
    column("order", Id("Order"), Link),
    column("amount", Int, Fixed),
    state("state", ["Asking", "Sent", "Refused", "Unclear"], ["Asking"], [
      ("Asking", ["Sent", "Refused", "Unclear"]),
      ("Unclear", ["Sent", "Refused"]),
    ]),
    column("reference", Opt(words), Kept(Ok(Null))),
  ],
  projects: None,
}

///|
let entry : @plan.EntityPlan = {
  name: "Entry",
  columns: [
    column("order", Id("Order"), Link),
    column("before", Int, Fixed),
    column("after", Int, Fixed),
  ],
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
          column: "standing",
          ty: OneOf(["Active", "Stopped"]),
        }),
        Lit(Choice("Active")),
      ]),
      or_refuse: refusal("stopped"),
    },
  ],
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
        gone: refusal("not_allowed"),
      },
    ],
    until: None,
  }
}

///|
let pay_out : @plan.AskPlan = {
  name: "PayOut",
  who: anybody,
  items: [
    {
      name: "order",
      ty: Id("Order"),
      whose: Some({
        to: "Order",
        by: His([
          (
            "owner",
            Apply(Equal, [cell(Line, "Order", "owner", Id("User")), MineId]),
          ),
        ]),
        also: [],
        on_its_own: None,
      }),
      seen: false,
      missing: None,
      repeats: false,
      only_noted: false,
      holder: None,
      owners: [],
    },
    item("amount", Int),
    item("key", words),
  ],
  checks: [
    {
      cond: Apply(Less, [Lit(Int(0L)), cell(Event, "PayOut", "amount", Int)]),
      or_refuse: refusal("nothing_to_pay"),
    },
  ],
  needs: [],
  once: Some(PerCaller(["key"])),
  outcome: StateOf(entity="Payout", column="state"),
  appends: ["Payout"],
  ones: [],
  reads: [],
  refuses: [],
  digests: [],
  steps: [],
  decides: true,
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
let send_payout : @plan.ProcessPlan = {
  name: "SendPayout",
  entity: "Payout",
  column: "state",
  starts: ["Asking"],
  sends: [
    {
      name: "amount",
      ty: Int,
      value: cell(Host, "Payout", "amount", Int),
      anew: None,
    },
    {
      name: "to",
      ty: Personal(Text(1, 100), on_record=false),
      value: cell(
        Host,
        "Payout",
        "name",
        Personal(Text(1, 100), on_record=false),
        hops=[
          { via: "order", to: "Order", maybe: false, now: false, },
          { via: "owner", to: "User", maybe: false, now: false, },
        ],
      ),
      anew: Some("his name as it is then"),
    },
  ],
  times: 3,
  within: 60_000L,
  unknown: "Unclear",
  look_up: Never("the example has nobody to ask"),
  receipt: [item("reference", words)],
  checks: [],
  completed: [
    step("sent", "Payout", At(OwnRow), [
      Moves(
        column="state",
        from=["Asking", "Unclear"],
        to="Sent",
        or_refuse=Some(refusal("not_waiting")),
      ),
      Set(put("reference", cell(Event, "SendPayout", "reference", words))),
    ]),
  ],
  failed: [
    step("refused", "Payout", At(OwnRow), [
      Moves(
        column="state",
        from=["Asking", "Unclear"],
        to="Refused",
        or_refuse=Some(refusal("not_waiting")),
      ),
    ]),
  ],
  turned: OnlyRecorded("the example leaves it to somebody"),
  late: OnlyRecorded("the example leaves it to somebody"),
}

///|
/// What sending a payout does to the order: a sum it keeps by itself, and a line that says what it
/// was before and after.
let note_sent : @plan.StepPlan = step(
  "note_sent",
  "Order",
  At(
    ById(
      cell(Event, "Payout", "order", Id("Order")),
      missing=Some(Refuse(refusal("not_found"))),
    ),
  ),
  [
    Set(
      put(
        "sent",
        Apply(Add, [
          cell(Host, "Order", "sent", Int),
          cell(Event, "Payout", "amount", Int),
        ]),
      ),
    ),
    Born(entity="Entry", [
      put("order", IdOf(Host)),
      put("before", cell(Host, "Order", "sent", Int)),
      put("after", cell(After, "Order", "sent", Int)),
    ]),
  ],
)

///|
let the_order : @plan.Ast = cell(Event, "Payout", "order", Id("Order"))

///|
/// Everything `PayOut` holds.
let pay_out_root : @plan.RootPlan = {
  root: Asked("PayOut"),
  nodes: [
    node("PayOut", Asked),
    node("Payout", Born, from=handed_over),
    node("Payout", Enters(column="state", state="Asking"), from=handed_over),
  ],
  rows: [
    lock("User", Layer(0), Share, Caller),
    lock("Order", Item("order"), KeyShare, Mine),
    lock("Order", Item("order"), Change, Total),
    lock("Order", Told(node=1, the_order), Change, Total, when=Node(1)),
  ],
  keys: [{ key: Once, why: Once, node: 0, when: Round(0), at: "the test", }],
}

///|
fn answer_plan(
  root : @plan.RootKey,
  rule : String,
  state : String,
  more : Bool,
) -> @plan.RootPlan {
  let nodes = [
    node("Payout", Answered),
    node("Payout", Changed(["state", "reference"]), from=by(0, rule)),
    node("Payout", Enters(column="state", state~), from=by(0, rule)),
  ]
  let rows = [lock("Payout", Cause, Change, Answered)]
  if more {
    nodes.push(node("Order", Changed(["sent"]), from=by(2, "note_sent")))
    nodes.push(node("Entry", Born, from=by(2, "note_sent", effect=1)))
    rows.push(lock("Order", Hosts(node=2, rule="note_sent"), Change, Host))
  }
  { root, nodes, rows, keys: [], }
}

///|
fn nowhere_plan(root : @plan.RootKey) -> @plan.RootPlan {
  {
    root,
    nodes: [node("Payout", Answered)],
    rows: [lock("Payout", Cause, KeyShare, AnsweredLate)],
    keys: [],
  }
}

///|
let payments : @plan.Program = whole({
  ..@plan.Program::empty(),
  entities: [user, order, payout, entry],
  limits: [
    limits("User"),
    limits("Order", checks=[
      {
        cond: Apply(AtMost, [
          cell(Host, "Order", "paid_out", Int),
          cell(Host, "Order", "amount", Int),
        ]),
        or_refuse: refusal("more_than_there_is"),
      },
    ]),
    limits("Payout"),
    limits("Entry"),
  ],
  derived: [
    {
      entity: "Order",
      column: "paid_out",
      formula: Sum(cell(Line, "Payout", "amount", Int)),
      source: "Payout",
      by: Refers("order"),
      where_: Lit(Bool(true)),
    },
  ],
  asks: [pay_out],
  wires: [
    {
      on: Enters(entity="Payout", column="state", state="Sent"),
      steps: [note_sent],
    },
  ],
  processes: [send_payout],
  fingerprint: "payments",
})

///|
let payments_codes : @code.Codes = Map::from_array([
  (
    Decide("PayOut"),
    @code.Code::Decide(async fn(_, told) {
      [
        Append(
          entity="Payout",
          id=None,
          Map::from_array([
            ("order", told["order"]),
            ("amount", told["amount"]),
            ("state", Text("Asking")),
          ]),
        ),
      ]
    }),
  ),
])

///|
/// An error in words, as the test would otherwise only tell its kind.
async fn plainly(f : async () -> Unit) -> Unit {
  f() catch {
    @run.Stop::Refused(plan, at~, about~) =>
      fail("refused with \{plan.code} at \{at} \{@debug.to_string(about)}")
    @run.Stop::Broken(why) => fail("broken: \{why}")
    @run.Stop::Again(why) => fail("again: \{why}")
    @trial.On::On(on, error) => fail("on \{@debug.to_string(on)}: \{error}")
    error => raise error
  }
}

///|
/// The owners of all that is here say the same of when it comes.
fn turns_at(
  place : Int32,
  by~ : Array[@plan.InOrder[@plan.Ast]] = [],
) -> Array[@plan.TurnPlan] {
  [
    "Thing", "Box", "Payout", "Crate", "Slip", "Safe", "User", "Tag", "Part", "Note",
    "Copy", "Order", "Card", "Tree", "Shelf", "Pass", "Memo", "Leaf", "Entry", "Branch",
    "Book",
  ].map(pen => { pen, line: { place, by, }, })
}
