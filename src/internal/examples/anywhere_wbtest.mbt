// Whatever is wrong with a condition, with a kind of caller or with a claim is told wherever it is written
// down. Here each of them is put into every place there is, one at a time.

///|
let tables : @plan.EntityPlan = plain_entity("Table", [
  ("n", Int),
  ("on_id", Id("Table")),
  ("up_id", Opt(Id("Table"))),
  ("now_id", Opt(Points("Table", "it is moved"))),
  ("opt", Opt(Int)),
  ("his", Personal(Int, false)),
  ("his_opt", Personal(Opt(Int), true)),
])

///|
let dishes : @plan.EntityPlan = plain_entity("Dish", [
  ("n", Int),
  ("table_id", Id("Table")),
])

///|
/// Who calls.
let waiters : @plan.EntityPlan = plain_entity("Waiter", [
  ("n", Int),
  ("table_id", Id("Table")),
])

///|
fn plain_entity(
  name : String,
  columns : Array[(String, @plan.TypePlan)],
) -> @plan.EntityPlan {
  {
    name,
    columns: columns.map(c => {
      name: c.0,
      ty: c.1,
      how: Fixed,
      owners: [],
      group: None,
    }),
  }
}

///|
let refused_so : @plan.RefusalPlan = { code: "no", status: 409, }

///|
let holds_always : @plan.Ast = Lit(Bool(true))

///|
fn some_who(name : String, of : @plan.EntityPlan) -> @plan.WhoPlan {
  {
    kind: Account,
    name,
    of: Some(of),
    live: [],
    never_stops: Some("he has no end"),
    layer: None,
    only: [],
    waiver: None,
  }
}

///|
let nobody : @plan.WhoPlan = {
  ..some_who("anyone", waiters),
  kind: Anyone,
  of: None,
  never_stops: None,
}

///|
let waiter : @plan.WhoPlan = some_who("waiter", waiters)

///|
fn no_limits(entity : String) -> @plan.LimitsPlan {
  {
    entity,
    keys: [],
    gates: [],
    checks: [],
    aparts: [],
    one_of: [],
    on_remove: Map([]),
    sequences: [],
  }
}

///|
fn bare_ask(who : @plan.WhoPlan) -> @plan.AskPlan {
  {
    name: "Do",
    who,
    items: [],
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
fn item(ty : @plan.TypePlan, whose? : @plan.WhosePlan) -> @plan.ItemPlan {
  {
    name: "it",
    ty,
    whose,
    repeats: false,
    missing: None,
    seen: false,
    only_noted: false,
    holder: None,
    owners: [],
  }
}

///|
fn whose_is(
  by : @plan.PickPlan,
  also : Array[@plan.AlsoPlan],
) -> @plan.WhosePlan {
  { to: "Table", by, also, on_its_own: None, }
}

///|
fn bare_process() -> @plan.ProcessPlan {
  {
    name: "Send",
    entity: "Dish",
    column: "n",
    starts: [],
    sends: [],
    times: 1,
    within: 1L,
    unknown: "",
    look_up: Never("it cannot be asked"),
    receipt: [],
    checks: [],
    completed: [],
    failed: [],
    turned: OnlyRecorded("it is enough"),
    late: Unsaid,
  }
}

///|
fn bare_query() -> @plan.QueryPlan {
  {
    name: "Look",
    entity: "Table",
    under: [],
    args: [],
    shows: [],
    where_: holds_always,
    order: Sorted([]),
    at_most: 1,
    on_record: false,
  }
}

///|
fn bare_policy(who : @plan.WhoPlan) -> @plan.PolicyPlan {
  {
    name: "sees",
    entity: "Table",
    who,
    where_: holds_always,
    shows: [],
    only_by: [],
    only_to_exclude: false,
  }
}

///|
/// Everything that has to be there, and besides it one thing.
fn holding_all(
  parts : Array[@plan.PartPlan],
  wires~ : Array[@plan.WirePlan] = [],
  derived~ : Array[@plan.DerivedPlan] = [],
  limits~ : @plan.LimitsPlan = no_limits("Table"),
) -> Array[@plan.ModulePlan] {
  [
    {
      name: "m",
      parts: [
        Entity(tables, limits),
        Entity(dishes, no_limits("Dish")),
        Entity(waiters, no_limits("Waiter")),
        ..parts,
      ],
      wires,
      derived,
      unrecorded: [],
      used: [],
      unfit: [],
    },
  ]
}

///|
/// A place to write an expression in: what the rows are there, and whose the row of the caller is.
priv struct PlaceFor {
  about : String
  /// The entity of each, or the name of what is given.
  rows : Array[(@plan.Row, String)]
  me : String?
  put : (@plan.Ast) -> Array[@plan.ModulePlan]
}

///|
fn place_for(
  about : String,
  rows : Array[(@plan.Row, String)],
  put : (@plan.Ast) -> Array[@plan.ModulePlan],
  me? : String,
) -> PlaceFor {
  { about, rows, me, put, }
}

///|
/// Where one can be written in a rule about a `Table`: before the row is found, and then.
fn slots_of_a_step() -> Array[
  (String, Array[(@plan.Row, String)], Bool, (@plan.Ast) -> @plan.StepPlan),
] {
  let step = (host : @plan.HostPlan, arms : Array[@plan.ArmPlan]) => @plan.StepPlan::{
    name: "Rule#1",
    entity: "Table",
    host,
    arms,
    line: None,
    turns: [],
  }
  let found : @plan.HostPlan = At(ById(Lit(NoValue), missing=None))
  let then = (does : @plan.ThenPlan) => @plan.ArmPlan::{
    if_: Always,
    then: does,
  }
  let cell = (x : @plan.Ast) => @plan.CellPlan::{
    column: "n",
    value: x,
    even_if: [],
    over: None,
  }
  let sets = (x : @plan.Ast) => @plan.ThenPlan::Apply([Set(cell(x))])
  let all = (of : @plan.Ast, where_ : @plan.Ast, shut : @plan.ShutPlan) => {
    @plan.HostPlan::Each({
      within: "table_id",
      anchor: "Dish",
      of,
      missing: None,
      if_none: None,
      where_,
      order: Unsaid,
      order_from: None,
      take: None,
      with_new: None,
      shut,
    })
  }
  let t = holds_always
  let skip : @plan.ThenPlan = Skip(None)
  let about : Array[(@plan.Row, String)] = [(Host, "Table"), (After, "Table")]
  [
    (
      "the id it is found by",
      [],
      true,
      x => step(At(ById(x, missing=None)), []),
    ),
    (
      "what is done where it is missing",
      [],
      true,
      x => step(At(ById(t, missing=Some(sets(x)))), []),
    ),
    (
      "an id that may be none",
      [],
      true,
      x => step(At(ByMaybe(x, none=skip, missing=None)), []),
    ),
    (
      "what is done where there is no id",
      [],
      true,
      x => step(At(ByMaybe(t, none=sets(x), missing=None)), []),
    ),
    (
      "what is done where the one with that id is missing",
      [],
      true,
      x => step(At(ByMaybe(t, none=skip, missing=Some(sets(x)))), []),
    ),
    (
      "a key",
      [],
      true,
      x => step(At(ByKey(key=0, [cell(x)], missing=skip)), []),
    ),
    (
      "what is done where no row has the key",
      [],
      true,
      x => step(At(ByKey(key=0, [], missing=sets(x))), []),
    ),
    (
      "the key of one that may be new",
      [],
      true,
      x => step(At(OrBorn(key=0, [cell(x)], rest=[])), []),
    ),
    (
      "the rest of a new one",
      [],
      true,
      x => step(At(OrBorn(key=0, [], rest=[cell(x)])), []),
    ),
    ("the anchor of a set", [], true, x => step(all(x, t, Unsaid), [])),
    (
      "which rows of a set",
      [(Line, "Table")],
      true,
      x => step(all(t, x, Unsaid), []),
    ),
    (
      "whether one may still come into a set",
      [..about, (Event, "Dish"), (Was, "Dish")],
      false,
      x => step(all(t, t, Closed(x, refused_so)), []),
    ),
    ("when", about, true, x => step(found, [{ if_: When(x), then: skip, }])),
    (
      "the first of two that are judged",
      about,
      true,
      x => {
        step(found, [
          { if_: Judged(Judge("Rule#1", 0), x, t, called="like"), then: skip, },
        ])
      },
    ),
    (
      "the second of two that are judged",
      about,
      true,
      x => {
        step(found, [
          { if_: Judged(Judge("Rule#1", 0), t, x, called="like"), then: skip, },
        ])
      },
    ),
    ("a column that is set", about, true, x => step(found, [then(sets(x))])),
    (
      "a column that is set where it is given",
      about,
      true,
      x => step(found, [then(Apply([SetIfGiven(cell(x))]))]),
    ),
    (
      "a column of a row that is born",
      about,
      true,
      x => step(found, [then(Apply([Born(entity="Dish", [cell(x)])]))]),
    ),
    (
      "which goes first",
      [],
      true,
      x => { ..step(found, []), line: Some({ place: 0, by: [(x, true)], }), },
    ),
    (
      "which goes first, from a pen",
      [],
      true,
      x => {
        ..step(found, []),
        turns: [{ pen: "Dish", line: { place: 0, by: [(x, true)], }, }],
      },
    ),
  ]
}

///|
/// Whatever can cause rules, with what `Event` is in them.
fn causes() -> Array[
  (String, String, String?, (@plan.StepPlan) -> Array[@plan.ModulePlan]),
] {
  let process = (p : @plan.ProcessPlan) => holding_all([Process(p)])
  let p = bare_process()
  [
    (
      "an interaction",
      "Do",
      Some("Waiter"),
      s => holding_all([Interaction({ ..bare_ask(waiter), steps: [s], })]),
    ),
    (
      "a birth",
      "Dish",
      None,
      s => holding_all([], wires=[{ on: Born("Dish"), steps: [s], after: [], }]),
    ),
    (
      "a state",
      "Dish",
      None,
      s => {
        let on : @plan.SourcePlan = Enters(
          entity="Dish",
          column="n",
          state="on",
        )
        holding_all([], wires=[{ on, steps: [s], after: [], }])
      },
    ),
    (
      "a timer",
      "Dish",
      None,
      s => {
        holding_all([
          Timer({
            name: "Lapse",
            entity: "Dish",
            at: "n",
            while_: holds_always,
            steps: [s],
          }),
        ])
      },
    ),
    ("an answer", "Dish", None, s => process({ ..p, completed: [s], })),
    ("a failure", "Dish", None, s => process({ ..p, failed: [s], })),
    (
      "a late answer",
      "Dish",
      None,
      s => process({ ..p, late: Rules(completed=[s], failed=[]), }),
    ),
    (
      "a late failure",
      "Dish",
      None,
      s => process({ ..p, late: Rules(completed=[], failed=[s]), }),
    ),
    (
      "an answer that is turned",
      "Dish",
      None,
      s => process({ ..p, turned: Rules(completed=[s], failed=[]), }),
    ),
    (
      "a failure that is turned",
      "Dish",
      None,
      s => process({ ..p, turned: Rules(completed=[], failed=[s]), }),
    ),
  ]
}

///|
/// Wherever a type is written down, and `who` it is that gives what is of it.
fn typed_places() -> Array[
  (String, (@plan.TypePlan) -> Array[@plan.ModulePlan]),
] {
  let ask = bare_ask(waiter)
  let p = bare_process()
  let q = bare_query()
  [
    (
      "a payload",
      ty => holding_all([Interaction({ ..ask, items: [item(ty)], })]),
    ),
    (
      "a column",
      ty => {
        holding_all([
          Entity(plain_entity("Kept", [("it", ty)]), no_limits("Kept")),
        ])
      },
    ),
    ("an answer", ty => holding_all([Process({ ..p, receipt: [item(ty)], })])),
    (
      "what is sent",
      ty => {
        let sent : @plan.SentPlan = { name: "it", ty, value: t_, anew: None, }
        holding_all([Process({ ..p, sends: [sent], })])
      },
    ),
    ("a setting", ty => holding_all([Setting({ name: "it", ty, })])),
    (
      "what a query is given",
      ty => {
        holding_all([
          Query({ ..q, args: [{ name: "it", ty, visible_by: None, }], }),
        ])
      },
    ),
    (
      "what a query works out",
      ty => {
        holding_all([
          Query({ ..q, shows: [{ name: "it", what: Told(t_, ty), }], }),
        ])
      },
    ),
    ("a claim", ty => holding_all([Query({ ..q, where_: Claim("it", ty), })])),
    (
      "a list",
      ty => holding_all([Interaction({ ..ask, items: [item(List(Opt(ty)))], })]),
    ),
    (
      "what is changed",
      ty => {
        holding_all([Interaction({ ..ask, items: [item(Edit(Secret(ty)))], })])
      },
    ),
    (
      "what is personal",
      ty => {
        holding_all([
          Interaction({ ..ask, items: [item(Personal(ty, false))], }),
        ])
      },
    ),
    (
      "what is not personal",
      ty => {
        holding_all([
          Interaction({ ..ask, items: [item(NotPersonal(ty, "so"))], }),
        ])
      },
    ),
    (
      "a record in a record",
      ty => {
        let outer = some_record(waiter, items=[item(ty)])
        holding_all([Interaction({ ..ask, items: [item(outer)], })])
      },
    ),
  ]
}

///|
let t_ : @plan.Ast = holds_always

///|
fn some_record(
  who : @plan.WhoPlan,
  items~ : Array[@plan.ItemPlan] = [],
  checks~ : Array[@plan.CheckPlan] = [],
) -> @plan.TypePlan {
  Record({ who, items, checks, unfit: [], })
}

///|
fn places_for() -> Array[PlaceFor] {
  let t = holds_always
  let ask = bare_ask(waiter)
  let check = (x : @plan.Ast) => @plan.CheckPlan::{
    cond: x,
    or_refuse: refused_so,
  }
  let own : Array[(@plan.Row, String)] = [(Host, "Table"), (After, "Table")]
  let line : Array[(@plan.Row, String)] = [(Line, "Table")]
  let dish : Array[(@plan.Row, String)] = [(Line, "Dish")]
  let given : Array[(@plan.Row, String)] = [(Event, "Do"), (Was, "Do")]
  let computed = (
    about : String,
    of : (@plan.Ast) -> (@plan.FormulaPlan, @plan.Ast),
  ) => {
    place_for("a computed column, \{about}", dish, x => {
      let (formula, where_) = of(x)
      holding_all([], derived=[
        {
          entity: "Table",
          column: "n",
          formula,
          source: "Dish",
          by: "table_id",
          where_,
        },
      ])
    })
  }
  let out = [
    place_for("what holds when a row comes into a state", own, x => {
      let gate : @plan.GatePlan = {
        column: "n",
        state: "on",
        cond: x,
        or_refuse: refused_so,
      }
      holding_all([], limits={ ..no_limits("Table"), gates: [gate], })
    }),
    place_for("what always holds of a row", own, x => {
      holding_all([], limits={ ..no_limits("Table"), checks: [check(x)], })
    }),
    computed("which rows", x => (Count, x)),
    computed("what is added up", x => (Sum(x), t)),
    computed("the value of the last", x => (Latest(value=x, by=t), t)),
    computed("which is the last", x => (Latest(value=t, by=x), t)),
    computed("the value of the first", x => (Earliest(value=x, by=t), t)),
    computed("which is the first", x => (Earliest(value=t, by=x), t)),
    place_for(
      "what holds in a payload",
      [(Host, "Do"), (After, "Do")],
      x => holding_all([Interaction({ ..ask, checks: [check(x)], })]),
      me="Waiter",
    ),
    place_for("what holds in an answer", [(Host, "Send"), (After, "Send")], x => {
      holding_all([Process({ ..bare_process(), checks: [check(x)], })])
    }),
    place_for(
      "the rows a decision goes by",
      [..given, (Line, "Dish")],
      x => {
        let read : @plan.GuardedPlan = All(
          entity="Dish",
          within="table_id",
          where_=Some(x),
          may_leave_out=[],
          order=[],
          columns=[],
          as_read=[],
          may_grow=None,
        )
        holding_all([Interaction({ ..ask, reads: [read], })])
      },
      me="Waiter",
    ),
    place_for(
      "what has to hold before the decision",
      [..own, ..given],
      x => {
        let need : @plan.NeedPlan = {
          entity: "Table",
          find: OwnRow,
          cond: x,
          or_refuse: refused_so,
          as_read: None,
        }
        holding_all([Interaction({ ..ask, needs: [need], })])
      },
      me="Waiter",
    ),
    place_for("what is sent", [(Host, "Dish"), (After, "Dish")], x => {
      let sent : @plan.SentPlan = { name: "it", ty: Int, value: x, anew: None, }
      holding_all([Process({ ..bare_process(), sends: [sent], })])
    }),
    place_for("while a timer runs", [(Host, "Dish"), (After, "Dish")], x => {
      holding_all([
        Timer({ name: "Lapse", entity: "Dish", at: "n", while_: x, steps: [], }),
      ])
    }),
  ]
  // ---- the row a decision asks for is found as a rule finds its own
  for slot in slots_of_a_step() {
    let (about, rows, _, make) = slot
    if rows is [] &&
      make(t).host is At(_) &&
      make(t).line is None &&
      make(t).turns is [] {
      out.push(
        place_for(
          "before the decision, \{about}",
          given,
          x => {
            guard make(x).host is At(find) else { [] }
            let need : @plan.NeedPlan = {
              entity: "Table",
              find,
              cond: t,
              or_refuse: refused_so,
              as_read: None,
            }
            holding_all([Interaction({ ..ask, needs: [need], })])
          },
          me="Waiter",
        ),
      )
    }
  }
  // ---- whose the row is that is named
  let ways : Array[(String, (@plan.Ast) -> @plan.WhosePlan)] = [
    ("his", x => whose_is(His([("mine", x)]), [])),
    ("never his own", x => whose_is(Anyones, [Never(x)])),
    ("fits another", x => whose_is(Anyones, [Fits("other", x)])),
  ]
  for way in ways {
    let (about, whose) = way
    out.push(
      place_for(
        "whose a row is, \{about}",
        line,
        x => {
          let named = item(Id("Table"), whose=whose(x))
          holding_all([Interaction({ ..ask, items: [named], })])
        },
        me="Waiter",
      ),
    )
    for place in typed_places() {
      out.push(
        place_for(
          "whose a row is, \{about}, in a record in \{place.0}",
          line,
          x => {
            let named = item(Id("Table"), whose=whose(x))
            (place.1)(some_record(some_who("cook", dishes), items=[named]))
          },
          me="Dish",
        ),
      )
    }
  }
  for place in typed_places() {
    out.push(
      place_for(
        "what holds in a record in \{place.0}",
        [(Host, "record"), (After, "record")],
        x => (place.1)(some_record(some_who("cook", dishes), checks=[check(x)])),
        me="Dish",
      ),
    )
  }
  // ---- rules
  for cause in causes() {
    let (by, event, me, held) = cause
    for slot in slots_of_a_step() {
      let (about, rows, caused, make) = slot
      let rows = if caused {
        [..rows, (Event, event), (Was, event)]
      } else {
        rows
      }
      out.push(
        place_for(
          "a rule of \{by}, \{about}",
          rows,
          x => held(make(x)),
          me?=if caused { me } else { None },
        ),
      )
    }
  }
  // ---- what is read
  let queries : Array[(String, (@plan.Ast) -> @plan.QueryPlan)] = [
    ("which rows", x => { ..bare_query(), where_: x, }),
    (
      "what is worked out",
      x => { ..bare_query(), shows: [{ name: "it", what: Told(x, Int), }], },
    ),
    (
      "the order",
      x => { ..bare_query(), order: Sorted([{ by: x, desc: false, }]), },
    ),
    (
      "an order that is chosen",
      x => {
        let ways = [("a", [@plan.SortPlan::{ by: x, desc: true, }])]
        { ..bare_query(), order: Chosen("it", ways), }
      },
    ),
    (
      "the nearest",
      x => { ..bare_query(), order: Nearest(x, to=t, may_miss=false), },
    ),
    (
      "nearest to what",
      x => { ..bare_query(), order: Nearest(t, to=x, may_miss=false), },
    ),
  ]
  for one in queries {
    let (about, make) = one
    out.push(
      place_for("a query, \{about}", line, x => holding_all([Query(make(x))])),
    )
    out.push(
      place_for("the query of a wait, \{about}", line, x => {
        holding_all([Wait({ name: "Until", query: make(x), until: t, })])
      }),
    )
  }
  out.push(
    place_for("until when is waited", [(Line, "Look")], x => {
      holding_all([Wait({ name: "Until", query: bare_query(), until: x, })])
    }),
  )
  for place in policed() {
    out.push(
      place_for(
        "a policy \{place.0}",
        line,
        x => (place.1)({ ..bare_policy(waiter), where_: x, }),
        me="Waiter",
      ),
    )
  }
  // ---- when somebody counts
  let term = (x : @plan.Ast) => @plan.TermPlan::{
    cond: x,
    or_refuse: refused_so,
  }
  for place in called() {
    out.push(
      place_for(
        "when he still counts, of \{place.0}",
        [],
        x => (place.1)({ ..waiter, never_stops: None, live: [term(x)], }),
        me="Waiter",
      ),
    )
    out.push(
      place_for(
        "only some, of \{place.0}",
        [],
        x => (place.1)({ ..waiter, only: [{ name: "few", term: term(x), }], }),
        me="Waiter",
      ),
    )
  }
  out
}

///|
/// Wherever a policy is gone by.
fn policed() -> Array[(String, (@plan.PolicyPlan) -> Array[@plan.ModulePlan])] {
  let q = bare_query()
  let t = holds_always
  let seen = (p : @plan.PolicyPlan) => {
    @plan.Ast::Beside({
      asked: There,
      entity: "Table",
      used: None,
      number: 0,
      under: Some([p]),
      at: None,
      where_: t,
    })
  }
  [
    ("of a query", p => holding_all([Query({ ..q, under: [p], })])),
    (
      "of an id a query is given",
      p => {
        let arg : @plan.ArgPlan = {
          name: "it",
          ty: Id("Table"),
          visible_by: Some([p]),
        }
        holding_all([Query({ ..q, args: [arg], })])
      },
    ),
    (
      "another table is seen by",
      p => holding_all([Query({ ..q, where_: seen(p), })]),
    ),
    (
      "another policy goes by",
      p => {
        let over = { ..bare_policy(nobody), name: "over", where_: seen(p), }
        holding_all([Query({ ..q, under: [over], })])
      },
    ),
    (
      "whose a row is goes by",
      p => {
        let named = item(
          Id("Table"),
          whose=whose_is(His([("mine", seen(p))]), []),
        )
        holding_all([Interaction({ ..bare_ask(waiter), items: [named], })])
      },
    ),
  ]
}

///|
/// A rule that goes by this.
fn asked_about(x : @plan.Ast) -> Array[@plan.ModulePlan] {
  let when = slots_of_a_step().iter().find_first(s => s.0 == "when").unwrap()
  (causes()[1].3)((when.3)(x))
}

///|
/// Wherever a kind of caller is named and not asked about. The first is where he calls himself.
fn called() -> Array[(String, (@plan.WhoPlan) -> Array[@plan.ModulePlan])] {
  let out : Array[(String, (@plan.WhoPlan) -> Array[@plan.ModulePlan])] = [
    ("who asks", who => holding_all([Interaction(bare_ask(who))])),
    (
      "one who acts for him",
      who => {
        let over = {
          ..some_who("over", dishes),
          layer: Some({
            through: {
              from: "Dish",
              hops: [],
              column: "table_id",
              ty: Id("Table"),
            },
            as_: who,
          }),
        }
        holding_all([Interaction(bare_ask(over))])
      },
    ),
    (
      "who sees what came to nothing",
      who => {
        holding_all([
          Unfinished({ who: Some(who), why: "", tries: 1, apart: 1L, }),
        ])
      },
    ),
    ("whom a rule asks about", who => asked_about(IsLive(who, Lit(NoValue)))),
    (
      "whom a part of a condition asks about",
      who => asked_about(Apply(Not, [IsLive(who, Lit(NoValue))])),
    ),
  ]
  for place in policed() {
    out.push(("a policy \{place.0}", who => (place.1)(bare_policy(who))))
  }
  for place in typed_places() {
    out.push(("a record in \{place.0}", who => (place.1)(some_record(who))))
  }
  out
}

///|
fn told_of(modules : Array[@plan.ModulePlan]) -> Array[String] {
  @check.findings(modules).map(f => "\{f.check} \{f.at}: \{f.what}")
}

///|
fn without(all : Array[String], these : Array[String]) -> Array[String] {
  all.filter(x => !these.contains(x))
}

///|
/// An expression that cannot stand anywhere, with what is said of it. `beside`: what it is at odds with.
priv struct Mistaken {
  about : String
  ast : @plan.Ast
  beside : Array[@plan.PartPlan]
  told : String
}

///|
fn mistaken_ones() -> Array[Mistaken] {
  let t = holds_always
  let named = (body : @plan.Ast) => {
    @plan.Ast::Held({ name: "busy", of: "Table", on: Host, at: [], body, })
  }
  let elsewhere = (x : @plan.Ast) => {
    [
      @plan.PartPlan::Query({
        ..bare_query(),
        name: "First",
        entity: "Table",
        where_: x,
      }),
    ]
  }
  let sure : @plan.WhoPlan = {
    ..some_who("sure", waiters),
    never_stops: None,
    live: [{ cond: Claim("second", Bool), or_refuse: refused_so, }],
  }
  let another = (entity : String, used : @plan.EntityPlan?) => {
    @plan.Ast::Beside({
      asked: There,
      entity,
      used,
      number: 0,
      under: None,
      at: None,
      where_: t,
    })
  }
  [
    {
      about: "asks whether somebody counts who goes by his credentials",
      ast: IsLive(sure, Lit(NoValue)),
      beside: [],
      told: "C40 sure: live= asks claim second, which cannot be asked for somebody else: is_live cannot be used",
    },
    {
      about: "lets through who does not count, of somebody else",
      ast: IsLive(
        { ..waiter, waiver: Some({ codes: ["no"], why: "so", }), },
        Lit(NoValue),
      ),
      beside: [],
      told: "is_live is asked of waiter with even_if_not_live",
    },
    {
      about: "a second condition of one name",
      ast: named(Lit(Bool(false))),
      beside: elsewhere(named(t)),
      told: "C2 busy: two different conditions have this name: rename one",
    },
    {
      about: "a condition that asks another table",
      ast: named(IsLive(waiter, Lit(NoValue))),
      beside: [],
      told: "C2 condition busy: asks another table",
    },
    {
      about: "a claim of another type",
      ast: Claim("level", Int),
      beside: elsewhere(Claim("level", Bool)),
      told: "C2 claim level: is declared with two different types or marks",
    },
    {
      about: "a claim of a type nothing fits",
      ast: Claim("level", Decimal(0, 0)),
      beside: [],
      told: "C2 claim level: decimal(0, 0) cannot be kept",
    },
    {
      about: "another table that is in no module",
      ast: another("Gone", None),
      beside: [],
      told: "C2 Gone: this entity is in no module",
    },
    {
      about: "a set of a table that is in no module",
      ast: HowMany({ entity: "Gone", within: "table_id", of: t, where_: t, }),
      beside: [],
      told: "C2 Gone: this entity is in no module",
    },
    {
      about: "another table in another shape",
      ast: another("Table", Some(plain_entity("Table", [("n", Bool)]))),
      beside: [],
      told: "C2 Table: this entity is declared in two shapes",
    },
  ]
}

///|
test "what is wrong with an expression is told wherever it is written down" {
  let wrong = []
  for s in places_for() {
    let usual = told_of((s.put)(holds_always))
    for bad in mistaken_ones() {
      // By itself in another module what it is at odds with is no mistake.
      let beside = (modules : Array[@plan.ModulePlan]) => {
        [
          ..modules,
          {
            name: "n",
            parts: bad.beside,
            wires: [],
            derived: [],
            unrecorded: [],
            used: [],
            unfit: [],
          },
        ]
      }
      let said = without(told_of(beside((s.put)(bad.ast))), usual)
      if !said.iter().any(x => x.contains(bad.told)) {
        wrong.push("\{s.about}, \{bad.about}: \{said.join(" / ")}")
      }
      if told_of(beside((s.put)(holds_always)))
        .iter()
        .any(x => x.contains(bad.told)) {
        wrong.push("\{s.about}, \{bad.about}: told without it")
      }
    }
  }
  if wrong is [_, ..] {
    fail("\{wrong.length()}:\n\{wrong.join("\n")}")
  }
}

///|
/// Where a column is written by itself, with the entity it is of.
fn columns_alone() -> Array[
  (String, String, (@plan.Path) -> Array[@plan.ModulePlan]),
] {
  let q = bare_query()
  let p = bare_policy(nobody)
  [
    (
      "a column that is looked up",
      "Dish",
      path => {
        holding_all([], derived=[
          {
            entity: "Dish",
            column: "n",
            formula: Lookup(path),
            source: "Table",
            by: "table_id",
            where_: holds_always,
          },
        ])
      },
    ),
    (
      "a column a query shows",
      "Table",
      path => {
        let shown : @plan.ShowPlan = {
          name: "it",
          what: Column(path, if_visible=false),
        }
        holding_all([Query({ ..q, shows: [shown], })])
      },
    ),
    (
      "a column a policy shows",
      "Table",
      path => {
        let shown : @plan.SeePlan = { path, even_if_hidden: None, }
        holding_all([Query({ ..q, under: [{ ..p, shows: [shown], }], })])
      },
    ),
    (
      "a column a policy goes by",
      "Table",
      path => holding_all([Query({ ..q, under: [{ ..p, only_by: [path], }], })]),
    ),
    (
      "the column by which somebody acts for another",
      "Dish",
      path => {
        let over = {
          ..some_who("over", dishes),
          layer: Some({ through: path, as_: nobody, }),
        }
        holding_all([Interaction(bare_ask(over))])
      },
    ),
  ]
}

///|
/// Each row is what it is there: its own columns are let through, one that is not as declared is told, and
/// so is a row there is none of.
test "a column is looked for in the row that is there" {
  let wrong = []
  let n = (from : String, ty : @plan.TypePlan) => @plan.Path::{
    from,
    hops: [],
    column: "n",
    ty,
  }
  // From an item of what is given a reference leads to a row, and the item itself is no column.
  let path = (from : String, ty : @plan.TypePlan) => {
    if ["Table", "Dish", "Waiter"].contains(from) {
      n(from, ty)
    } else {
      let hop : @plan.Hop = {
        via: "it",
        to: "Table",
        maybe: false,
        now: false,
      }
      { ..n(from, ty), hops: [hop], }
    }
  }
  for s in places_for() {
    let usual = told_of((s.put)(holds_always))
    let asks : Array[(String, String?, (@plan.Path) -> @plan.Ast)] = [
      ..[@plan.Row::Host, Event, Was, After, Line].map(row => {
        (
          "\{@debug.render(@debug.Repr(row))}",
          s.rows.iter().find_first(r => r.0 == row).map(r => r.1),
          p => @plan.Ast::Cell(row, p),
        )
      }),
      ("the caller", s.me, p => @plan.Ast::Mine(p)),
    ]
    for one in asks {
      let (row, is_, ask) = one
      let said = (p : @plan.Path) => without(told_of((s.put)(ask(p))), usual)
      match is_ {
        Some(name) => {
          let right = said(path(name, Int))
          if right is [_, ..] {
            wrong.push("\{s.about}, \{row}: \{right.join(" / ")}")
          }
          let entity = if path(name, Int).hops is [] { name } else { "Table" }
          if !said(path(name, Bool))
            .iter()
            .any(x => x.contains(": \{entity}.n is not as declared")) {
            wrong.push("\{s.about}, \{row}: a column of another type")
          }
          if !said(n("Other", Int))
            .iter()
            .any(x => x.contains(": Other.n is used on \{name}, and")) {
            wrong.push("\{s.about}, \{row}: a column of another entity")
          }
        }
        None =>
          if !said(n("Table", Int))
            .iter()
            .any(x => {
              x.contains(
                ": Table.n is used where there is no row to read it of",
              )
            }) {
            wrong.push("\{s.about}, \{row}: there is no such row")
          }
      }
    }
  }
  for one in columns_alone() {
    let (about, entity, put) = one
    let told = (p : @plan.Path, what : String) => {
      told_of(put(p)).iter().any(x => x.contains(what))
    }
    if told(n(entity, Int), "\{entity}.n is") {
      wrong.push("\{about}: told of what is right")
    }
    if !told(n(entity, Bool), ": \{entity}.n is not as declared") {
      wrong.push("\{about}: a column of another type")
    }
    if !told(n("Other", Int), ": Other.n is used on \{entity}, and") {
      wrong.push("\{about}: a column of another entity")
    }
  }
  if wrong is [_, ..] {
    fail("\{wrong.length()}:\n\{wrong.join("\n")}")
  }
}

///|
/// One step along a reference, as each of the ways to write it makes it.
#derive(Eq, Debug)
priv enum Step_ {
  Then
  MaybeThen
  MaybeThenOpt
  MaybeThenPersonalOpt
  NowThen
}

///|
/// The value beyond this step, as it is told before it; none where it cannot be written so.
fn Step_::makes(self : Step_, ty : @plan.TypePlan) -> @plan.TypePlan? {
  match (self, ty) {
    (Then, _) => Some(ty)
    (MaybeThen | NowThen, _) => Some(Opt(ty))
    (MaybeThenOpt, Opt(_)) => Some(ty)
    (MaybeThenPersonalOpt, Personal(Opt(t), on_record)) =>
      Some(Opt(Personal(t, on_record)))
    _ => None
  }
}

///|
fn Step_::hop(self : Step_) -> @plan.Hop {
  {
    via: match self {
      Then => "on_id"
      NowThen => "now_id"
      _ => "up_id"
    },
    to: "Table",
    maybe: !(self is Then),
    now: self is NowThen,
  }
}

///|
/// The column of a `Table` these steps lead to, had in hand with this type.
fn beyond(
  steps : Array[Step_],
  column : String,
  ty : @plan.TypePlan,
) -> @plan.Path? {
  let mut told = ty
  for step in steps.rev() {
    guard step.makes(told) is Some(next) else { return None }
    told = next
  }
  Some({ from: "Table", hops: steps.map(s => s.hop()), column, ty: told, })
}

///|
/// Each reference on the way that may be absent makes the value one that may be, once more or not as it is
/// written. However many there are, the column is as declared; and one of another type is told by its name.
test "a column is found along references any number of which may be absent" {
  let wrong = []
  // Every way of up to three steps, to every column.
  let mut ways : Array[Array[Step_]] = [[]]
  let all = [[]]
  for _ in 0..<3 {
    ways = ways
      .map(way => {
        [Step_::Then, MaybeThen, MaybeThenOpt, MaybeThenPersonalOpt, NowThen].map(step => {
            [..way, step]
          },
        )
      })
      .flatten()
    all.append(ways)
  }
  let q = bare_query()
  let asked = (path : @plan.Path) => {
    told_of(holding_all([Query({ ..q, where_: Cell(Line, path), })])).filter(x => {
      x.contains("is not as declared")
    })
  }
  let mut tried = 0
  for c in tables.columns {
    for way in all {
      if beyond(way, c.name, c.ty) is Some(path) {
        tried += 1
        if asked(path) is [_, ..] {
          wrong.push("\{c.name}, \{@debug.render(@debug.Repr(way))}: told")
        }
      }
      // Had in hand as something else.
      for other in ([Bool, Secret(c.ty), List(c.ty)] : Array[@plan.TypePlan]) {
        guard beyond(way, c.name, other) is Some(path) else { continue }
        if !asked(path).iter().any(x => x.contains(": Table.\{c.name} is not")) {
          wrong.push(
            "\{c.name}, \{@debug.render(@debug.Repr(way))}: let through as \{@debug.render(@debug.Repr(other))}",
          )
        }
      }
    }
  }
  // Beyond one that may be absent nothing is always there.
  for way in all {
    if beyond(way, "n", Int) is Some({ ty: Opt(_), .. } as path) &&
      asked({ ..path, ty: Int, }) is [] {
      wrong.push("n, \{@debug.render(@debug.Repr(way))}: said to be there")
    }
  }
  // To each of the three that are always there 58, to each of the four that may be empty 85.
  @debug.assert_eq(tried, 3 * 58 + 4 * 85)
  // Wherever it can be written down.
  let far : Array[Array[Step_]] = [
    [MaybeThen, MaybeThen],
    [NowThen, NowThen],
    [NowThen, Then, MaybeThen, MaybeThen],
  ]
  let told = (all : Array[@plan.ModulePlan]) => {
    told_of(all).filter(x => x.contains("Table.n is not as declared"))
  }
  for way in far {
    let right = beyond(way, "n", Int).unwrap()
    let other = beyond(way, "n", Bool).unwrap()
    for s in places_for() {
      for row in s.rows {
        guard row.1 == "Table" else { continue }
        if told((s.put)(Cell(row.0, right))) is [_, ..] {
          wrong.push("\{s.about}: told of what is right")
        }
        if told((s.put)(Cell(row.0, other))) is [] {
          wrong.push("\{s.about}: a column of another type")
        }
      }
    }
    for one in columns_alone() {
      let (about, entity, put) = one
      guard entity == "Table" else { continue }
      if told(put(right)) is [_, ..] {
        wrong.push("\{about}: told of what is right")
      }
      if told(put(other)) is [] {
        wrong.push("\{about}: a column of another type")
      }
    }
  }
  if wrong is [_, ..] {
    fail("\{wrong.length()}:\n\{wrong.join("\n")}")
  }
}

///|
/// Whatever is wrong with who asks in an example is as wrong where he is only named: the examples are gone
/// through once more, each caller put into every place there is instead of the interaction.
test "what is wrong with a kind of caller is told wherever he is named" {
  let cap = @kernel.Cap::mint()
  let wrong = []
  let heard : Array[String] = []
  for placed in placed() {
    let plans = @m.plans_of_modules([..placed.1, ..placed.0.modules], cap)
    let rest = plans.map(m => {
      ..m,
      parts: m.parts.filter(p => !(p is Interaction(_))),
    })
    let who_ask = (modules : Array[@m.Module]) => {
      let whos : Array[@plan.WhoPlan] = []
      for m in @m.plans_of_modules(modules, cap) {
        for part in m.parts {
          if part is Interaction(ask) && !whos.contains(ask.who) {
            whos.push(ask.who)
          }
        }
      }
      whos
    }
    let whos = who_ask(placed.0.modules)
    guard called() is [asks, .. others] else { fail("nobody calls") }
    let alone : Array[@plan.WhoPlan?] = [
      None,
      ..whos.map(who => Some(who)),
      ..who_ask(placed.1).map(who => Some(who)),
    ]
    for who in whos {
      // By himself, and next to each of the others that ask in this example: two can be at odds.
      for other in alone {
        let next_to = match other {
          Some(other) =>
            holding_all([Interaction({ ..bare_ask(other), name: "Go", })])
          None => []
        }
        let rest = [..rest, ..next_to]
        let with_him = [..rest, ..(asks.1)(who)]
        let without_him = [..rest, ..(asks.1)(nobody)]
        let him = without(told_of(with_him), told_of(without_him))
        if him is [] {
          continue
        }
        for
          id in without(
            @check.only_told_by_one(with_him),
            @check.only_told_by_one(without_him),
          ) {
          if !heard.contains(id) {
            heard.push(id)
          }
        }
        for place in others {
          let said = told_of([..rest, ..(place.1)(who)])
          for x in without(him, said) {
            wrong.push("\{placed.0.id}, \{place.0}: not told \{x}")
          }
        }
      }
    }
  }
  if wrong is [_, ..] {
    fail("\{wrong.length()}:\n\{wrong.join("\n")}")
  }
  // Which of the checks this has gone through.
  heard.sort()
  @debug.assert_eq(heard, [
    "C2.no_decimal", "C2.asked_differs", "C2.edit_in_column", "C2.claim_two_types",
    "C2.column_of_other", "C2.entity_unlisted", "C2.only_name_twice", "C35.live_and_never",
    "C35.waives_nothing", "C35.waives_unknown", "C35.when_no_longer", "C40.live_asks_claim",
    "C2.caller_name_twice", "C2.entity_two_shapes", "C35.never_yet_erased", "C35.live_always_holds",
    "C35.waives_for_another", "C35.erased_still_counts", "C41.claim_personal_inside",
    "C38.two_kinds_on_one_table", "C41.claim_personal_and_not", "C35.waives_nothing_no_codes",
    "C35.waives_unknown_no_codes", "C37.empty_reason.never_stops", "C37.empty_reason.even_if_not_live",
    "C37.empty_reason.not_personal_claim",
  ])
}
