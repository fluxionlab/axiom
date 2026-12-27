// Two rules of which nothing says who is first. A box has things in it, and a few rules touch both.

///|
fn same(a : @plan.Ast, b : @plan.Ast) -> @plan.Ast {
  Apply(Equal, [a, b])
}

///|
fn plus(a : @plan.Ast, b : @plan.Ast) -> @plan.Ast {
  Apply(Add, [a, b])
}

///|
fn number(n : Int64) -> @plan.Ast {
  Lit(Int(n))
}

///|
let yes : @plan.Ast = Lit(Bool(true))

///|
/// Of the row the rule is about, of a box or of a thing in it.
fn of_box(column : String) -> @plan.Ast {
  cell(Host, "Box", column, Int)
}

///|
fn of_thing(column : String) -> @plan.Ast {
  cell(Host, "Thing", column, Int)
}

///|
/// Of a thing in the set that is gone through, where it is asked which are.
fn of_line(column : String) -> @plan.Ast {
  cell(Line, "Thing", column, Int)
}

///|
/// Of the thing that has caused the rule.
fn of_new(column : String) -> @plan.Ast {
  cell(Event, "Thing", column, Int)
}

///|
let its_box : @plan.Ast = cell(Event, "Thing", "box", Id("Box"))

///|
let the_box : @plan.Ast = cell(Event, "Go", "box", Id("Box"))

///|
fn told(name : String) -> @plan.Ast {
  cell(Event, "Go", name, Int)
}

///|
let box : @plan.EntityPlan = {
  name: "Box",
  columns: [
    column("sum", Int, Mutable),
    column("note", Int, Mutable),
    state("state", ["Open", "Full", "Shut"], ["Open"], [
      ("Open", ["Full", "Shut"]),
      ("Full", ["Shut"]),
    ]),
    column("things", Int, Derived),
    column("total", Int, Derived),
    column("last", Opt(Int), Derived),
    column("ready", Int, Derived),
    column("best", Opt(Int), Derived),
  ],
  projects: None,
}

///|
let thing : @plan.EntityPlan = {
  name: "Thing",
  columns: [
    column("box", Id("Box"), Link),
    column("kind", Int, Fixed),
    column("n", Int, Fixed),
    column("m", Int, Mutable),
    column("at", Int, Fixed),
    column("k", Int, Kept(Ok(Int(0L)))),
    state("state", ["New", "Done"], ["New"], [("New", ["Done"])]),
  ],
  projects: None,
}

///|
let tag : @plan.EntityPlan = {
  name: "Tag",
  columns: [
    column("box", Id("Box"), Link),
    column("name", Int, Fixed),
    column("n", Int, Mutable),
  ],
  projects: None,
}

///|
fn in_boxes(column : String, formula : @plan.FormulaPlan) -> @plan.DerivedPlan {
  {
    entity: "Box",
    column,
    formula,
    source: "Thing",
    by: Refers("box"),
    where_: yes,
  }
}

///|
/// Two columns have to be right, and two rules may each see to one.
let both : @plan.Ast = Apply(And, [
  same(cell(Line, "Thing", "m", Int), number(9L)),
  same(cell(Line, "Thing", "k", Int), number(9L)),
])

///|
fn new_thing(
  box : @plan.Ast,
  n : @plan.Ast,
  kind~ : Int64 = 0L,
  m~ : Int64 = 0L,
  at~ : Int64 = 0L,
) -> @plan.EffectPlan {
  Born(entity="Thing", [
    put("box", box),
    put("kind", number(kind)),
    put("n", n),
    put("m", number(m)),
    put("at", number(at)),
    put("state", Lit(Choice("New"))),
  ])
}

///|
/// The box that was named.
let named : @plan.HostPlan = At(
  ById(the_box, missing=Some(Refuse(refusal("not_found")))),
)

///|
/// The box of the thing that has caused it.
let around : @plan.HostPlan = At(
  ById(its_box, missing=Some(Refuse(refusal("not_found")))),
)

///|
fn things(
  where_ : @plan.Ast,
  of~ : @plan.Ast = the_box,
  order~ : @plan.OrderedPlan = Unsaid,
  with_new? : Bool,
  take? : Int32,
) -> @plan.HostPlan {
  Each({
    within: "box",
    anchor: "Box",
    of,
    missing: Some(refusal("not_found")),
    if_none: None,
    where_,
    order,
    order_from: None,
    take,
    with_new,
    shut: Unsaid,
  })
}

///|
/// It says where it stands among all that meet, and where two stand there, which column of what has
/// caused them tells.
fn stands(
  step : @plan.StepPlan,
  place : Int32,
  by~ : Array[@plan.InOrder[@plan.Ast]] = [],
) -> @plan.StepPlan {
  { ..step, turns: turns_at(place, by~), }
}

///|
/// Everything that can come of a dispatch, and all of it held before anything is done: more than an
/// application would hold, so that nothing here hangs on the locks.
fn held_all(program : @plan.Program, root : @plan.RootKey) -> @plan.RootPlan {
  let first : @plan.HappensPlan = Asked
  let nodes : Array[@plan.NodePlan] = [node("Go", first)]
  let rows : Array[@plan.LockPlan] = [
    lock("User", Layer(0), Share, Caller),
    lock("Box", Item("box"), Change, Mine),
    lock("Thing", Within(line=1, "box"), Strong, Host),
  ]
  let keys : Array[@plan.KeyLockPlan] = []
  if program.ask("Go") is Some(ask) {
    for effect, entity in ask.appends {
      let from : @plan.FromPlan = {
        node: 0,
        rule: "Go",
        step: 0,
        branch: Decided,
        effect,
      }
      nodes.push(node(entity, Born, from~))
      nodes.push(node(entity, Enters(column="state", state="New"), from~))
    }
  }
  let mut n = 0
  while n < nodes.length() {
    let one = nodes[n]
    if one.happens is Born &&
      program.limits_of(one.entity) is Some(limits) &&
      program.entity(one.entity) is Some(entity) {
      for i, key in limits.keys {
        keys.push({
          key: Of(
            entity=one.entity,
            key=i,
            key.columns.map(c => {
              put(c, cell(Event, one.entity, c, entity.column(c).unwrap().ty))
            }),
          ),
          why: Gained,
          node: n,
          when: Node(n),
          at: "the test",
        })
      }
    }
    if one.happens is Born && program.entity(one.entity) is Some(entity) {
      for c in entity.columns {
        if c.ty.points_to() is Some(to) {
          rows.push(
            lock(
              to,
              Told(node=n, cell(Event, one.entity, c.name, c.ty)),
              Change,
              Total,
              when=Node(n),
            ),
          )
        }
      }
    }
    for i, step in program.caused_by(root, one) {
      rows.push(
        lock(
          step.entity,
          Hosts(node=n, rule=step.name),
          Change,
          Host,
          when=Node(n),
        ),
      )
      for each in step.branches() {
        let (branch, then) = each
        guard then is Apply(effects) else { continue }
        let add = (effect, entity, happens) => {
          nodes.push(
            node(
              entity,
              happens,
              from=step.from(node=n, step=i, branch~, effect~),
            ),
          )
        }
        if then.change() is Some(effect) {
          add(effect, step.entity, @plan.HappensPlan::Changed([]))
        }
        for effect, what in effects {
          match what {
            Moves(column~, to~, ..) =>
              add(effect, step.entity, Enters(column~, state=to))
            Born(entity~, cells) => {
              add(effect, entity, Born)
              for c in cells {
                if c.value is Lit(Choice(state)) {
                  add(effect, entity, Enters(column=c.column, state~))
                }
              }
            }
            Remove => add(effect, step.entity, Removed)
            _ => ()
          }
        }
      }
    }
    n += 1
  }
  { root, nodes, rows, keys, }
}

///|
fn boxes(
  steps : Array[@plan.StepPlan],
  wires~ : Array[@plan.WirePlan] = [],
  checks~ : Array[@plan.CheckPlan] = [],
  gates~ : Array[@plan.GatePlan] = [],
  thing_gates~ : Array[@plan.GatePlan] = [],
  reads~ : Array[@plan.GuardedPlan] = [],
  needs~ : Array[@plan.NeedPlan] = [],
) -> @plan.Program {
  let go : @plan.AskPlan = {
    ..pay_out,
    name: "Go",
    items: [
      { ..pay_out.items[0], name: "box", ty: Id("Box"), whose: None, },
      item("x", Int),
      item("y", Int),
    ],
    checks: [],
    once: None,
    outcome: Done(ignoring=[]),
    appends: if reads is [] {
      []
    } else {
      ["Thing"]
    },
    reads,
    needs,
    decides: !(reads is []),
    steps,
  }
  let program = {
    ..@plan.Program::empty(),
    entities: [user, box, thing, tag],
    limits: [
      limits("User"),
      limits("Box", checks~, gates~),
      limits("Thing", gates=thing_gates),
      limits("Tag", keys=[
        {
          columns: ["box", "name"],
          while_: None,
          or_refuse: refusal("taken"),
          replays: false,
          gives_back: [],
          pair: false,
          itself: None,
        },
      ]),
    ],
    derived: [
      in_boxes("things", Count),
      in_boxes("total", Sum(cell(Line, "Thing", "m", Int))),
      { ..in_boxes("ready", Count), where_: both, },
      {
        ..in_boxes(
          "best",
          Latest(
            value=cell(Line, "Thing", "n", Int),
            by=cell(Line, "Thing", "at", Int),
          ),
        ),
        where_: both,
      },
      in_boxes(
        "last",
        Latest(
          value=cell(Line, "Thing", "n", Int),
          by=cell(Line, "Thing", "at", Int),
        ),
      ),
    ],
    asks: [go],
    wires,
    fingerprint: "boxes",
  }
  whole(program)
}

///|
/// What comes of it: the word it ends with, the box, and the things by their ids.
async fn goes_all(
  program : @plan.Program,
  codes~ : @code.Codes = Map([]),
  things~ : Array[(Int64, Int64)] = [],
) -> (String, @plan.Cells, Array[(String, @plan.Cells)]) {
  let mut out = ("", @plan.Cells::from_array([]), [])
  @trial.on_sqlite(program, codes, async fn(bench) {
    plainly(async fn() {
      bench.seed([
        people[0],
        (
          "Box",
          "b1",
          Map([("sum", Int(0L)), ("note", Int(0L)), ("state", Text("Open"))]),
        ),
      ])
      for i, one in things {
        bench.seed([
          (
            "Thing",
            "t\{i}",
            Map([
              ("box", Text("b1")),
              ("kind", Int(0L)),
              ("n", Int(one.0)),
              ("m", Int(one.1)),
              ("at", Int(i.to_int64())),
              ("state", Text("New")),
            ]),
          ),
        ])
      }
      let how = end_of(
        bench.engine,
        Asked(
          interaction="Go",
          by=by_user("ann"),
          cells=Map([("box", Text("b1")), ("x", Int(2L)), ("y", Int(3L))]),
          seen=Map([]),
        ),
      )
      let things = bench.table("Thing").map(t => (t.key.id, t.cells))
      things.sort_by((a, b) => a.0.compare(b.0))
      out = (how, bench.table("Box")[0].cells, things)
    })
  })
  out
}

///|
async fn goes(
  program : @plan.Program,
  codes~ : @code.Codes = Map([]),
  things~ : Array[(Int64, Int64)] = [],
) -> (String, @plan.Cells) {
  let (how, box, _) = goes_all(program, codes~, things~)
  (how, box)
}

///|
async fn stops_at(program : @plan.Program, says : String) -> Unit {
  let (how, _) = goes(program, things=[(5L, 5L), (6L, 6L)])
  guard how.contains(says) else { fail("it ends with \{how}") }
}

///|
async fn goes_through(program : @plan.Program) -> @plan.Cells {
  let (how, box) = goes(program, things=[(5L, 5L), (6L, 6L)])
  assert_eq(how, "done")
  box
}

///|
fn sets(name : String, column : String, value : @plan.Ast) -> @plan.StepPlan {
  step(name, "Box", named, [Set(put(column, value))])
}

///|
/// Neither says that it is first, and nothing is done, whichever of the two is listed first.
async fn need_order(
  a : @plan.StepPlan,
  b : @plan.StepPlan,
  wires~ : Array[@plan.WirePlan] = [],
) -> Unit {
  for two in [[a, b], [b, a]] {
    stops_at(
      boxes(two, wires~),
      "NEEDS-ORDER \{two[0].name} ; \{two[1].name}: nothing says which of them is first, or they are put in one place where nothing tells them apart",
    )
  }
}

///|
/// A column of the box after these two, whichever is listed first: with `a` said to be before `b`, and
/// with `b` before `a`.
async fn in_both_orders(
  a : @plan.StepPlan,
  b : @plan.StepPlan,
  column : String,
  wires~ : Array[@plan.WirePlan] = [],
) -> (Int64, Int64) {
  let ends = async fn(places : (Int32, Int32)) {
    let (a, b) = (stands(a, places.0), stands(b, places.1))
    let one = goes_through(boxes([a, b], wires~)).get(column)
    assert_eq(goes_through(boxes([b, a], wires~)).get(column), one)
    guard one is Some(Int(n)) else { fail("it is a number") }
    n
  }
  (ends((0, 1)), ends((1, 0)))
}

///|
/// A column of the box after these two, that have nothing to do with each other and of which nothing is said: the same
/// whichever is listed first.
async fn unsaid(
  a : @plan.StepPlan,
  b : @plan.StepPlan,
  column : String,
) -> Int64 {
  let one = goes_through(boxes([a, b])).get(column)
  assert_eq(goes_through(boxes([b, a])).get(column), one)
  guard one is Some(Int(n)) else { fail("it is a number") }
  n
}

///|
fn on_new(steps : Array[@plan.StepPlan]) -> @plan.WirePlan {
  { on: Born("Thing"), steps, }
}

///|
fn on_done(steps : Array[@plan.StepPlan]) -> @plan.WirePlan {
  { on: Enters(entity="Thing", column="state", state="Done"), steps, }
}

///|
let done_with : @plan.EffectPlan = Moves(
  column="state",
  from=["New"],
  to="Done",
  or_refuse=Some(refusal("done")),
)

///|
/// Adds up the numbers of the things that are done with, so that it can be seen which they are.
let adds_done : @plan.WirePlan = on_done([
  stands(
    step("counts", "Box", around, [
      Set(put("sum", plus(of_box("sum"), of_new("n")))),
    ]),
    0,
  ),
])

///|
async test "two write one cell" {
  // Both add to it: it comes to the same, and is asked for all the same.
  let a = sets("a", "sum", plus(of_box("sum"), told("x")))
  let b = sets("b", "sum", plus(told("y"), of_box("sum")))
  need_order(a, b)
  assert_eq(in_both_orders(a, b, "sum"), (5L, 5L))
  // Both write what is said in the payload, and it is the same.
  let a = sets("a", "sum", told("x"))
  let b = sets("b", "sum", told("x"))
  need_order(a, b)
  assert_eq(in_both_orders(a, b, "sum"), (2L, 2L))
  let a = sets("a", "note", told("x"))
  let b = sets("b", "note", plus(told("y"), number(1L)))
  need_order(a, b)
  // Both have to say so, and not one of them.
  need_order(stands(a, 0), b)
  need_order(a, stands(b, 1))
  assert_eq(in_both_orders(a, b, "note"), (4L, 2L))
}

///|
/// A column that never changes is the same whoever is first. Where two rules both write it into one cell of its row, it is
/// asked for all the same, as it is where one of them writes something else.
async test "two write into one cell what never changes of its own row" {
  let writes = (name : String, value : @plan.Ast) => {
    step(name, "Thing", things(yes), [Set(put("m", value))])
  }
  let (a, b) = (writes("a", of_thing("n")), writes("b", of_thing("n")))
  assert_eq(in_both_orders(a, b, "total"), (11L, 11L))
  for
    two in [
      (of_thing("n"), of_thing("n")),
      (of_thing("n"), of_thing("kind")),
      (of_thing("n"), number(5L)),
      // This one does change.
      (of_thing("k"), of_thing("k")),
    ] {
    need_order(writes("a", two.0), writes("b", two.1))
  }
}

///|
async test "one writes what the other asks" {
  let asks = sets("b", "note", of_box("sum"))
  let adds = sets("a", "sum", plus(of_box("sum"), told("x")))
  need_order(adds, asks)
  assert_eq(in_both_orders(adds, asks, "note"), (2L, 0L))
  // Written, and still what it was.
  let same_again = sets("a", "sum", number(0L))
  need_order(same_again, asks)
  assert_eq(in_both_orders(same_again, asks, "note"), (0L, 0L))
}

///|
async test "one asks a total the other makes greater" {
  let asks = sets("b", "note", of_box("things"))
  let adds = step("a", "Box", named, [new_thing(the_box, told("x"))])
  need_order(adds, asks)
  assert_eq(in_both_orders(adds, asks, "note"), (3L, 2L))
}

///|
async test "two that make a total greater only together" {
  let first : @plan.Ast = same(of_line("n"), number(5L))
  let begins = [
    stands(step("e2", "Box", named, [new_thing(the_box, number(1L))]), 0),
    stands(step("e1", "Thing", things(first), [done_with]), 1),
  ]
  let a = step("a", "Thing", At(OwnRow), [Set(put("m", number(9L)))])
  let asks = (column : String, ty : @plan.TypePlan) => {
    let value = cell(Host, "Box", column, ty)
    let value : @plan.Ast = if ty is Opt(_) {
      Apply(OrElse, [value, number(0L)])
    } else {
      value
    }
    step("c", "Box", around, [Set(put("note", value))])
  }
  let b = step("b", "Thing", things(first, of=its_box), [
    Set(put("k", number(9L))),
  ])
  // `a` and `c` follow from the one, and `b` from the other: all three are in one layer.
  let all = (a, b : @plan.StepPlan, c : @plan.StepPlan) => {
    boxes(begins, wires=[on_done([a, c]), on_new([b])])
  }
  let ends = async fn(a, b, c) { goes_through(all(a, b, c)).get("note") }
  for one in [(asks("ready", Int), 1L), (asks("best", Opt(Int)), 5L)] {
    let (c, both) = one
    // Each of the two may be what it has waited for, so it has to be said of both.
    stops_at(all(a, b, c), "NEEDS-ORDER")
    stops_at(all(stands(a, 0), b, stands(c, 1)), "NEEDS-ORDER b ; c")
    stops_at(all(a, stands(b, 0), stands(c, 1)), "NEEDS-ORDER a ; c")
    // After both of them.
    assert_eq(ends(stands(a, 0), stands(b, 1), stands(c, 2)), Some(Int(both)))
    assert_eq(ends(stands(a, 1), stands(b, 0), stands(c, 2)), Some(Int(both)))
    // Between them.
    assert_eq(ends(stands(a, 0), stands(b, 2), stands(c, 1)), Some(Int(0L)))
  }
}

///|
async test "one goes through a set the other adds to" {
  let all = step("a", "Thing", things(yes, with_new=true), [
    Set(put("m", plus(of_thing("m"), number(1L)))),
  ])
  let adds = step("b", "Box", named, [new_thing(the_box, told("x"))])
  need_order(all, adds)
  assert_eq(in_both_orders(adds, all, "total"), (14L, 13L))
  // Nothing said of the new ones: they are among them.
  let unsaid_of_new = step("a", "Thing", things(yes), [
    Set(put("m", plus(of_thing("m"), number(1L)))),
  ])
  need_order(unsaid_of_new, adds)
  assert_eq(in_both_orders(adds, unsaid_of_new, "total"), (14L, 13L))
  // It leaves the new ones out.
  let old = step("a", "Thing", things(yes, with_new=false), [
    Set(put("m", plus(of_thing("m"), number(1L)))),
  ])
  assert_eq(unsaid(adds, old, "total"), 13L)
  assert_eq(in_both_orders(adds, old, "total"), (13L, 13L))
  // The new one has a kind it does not go through, and never will have another.
  let kind = step(
    "a",
    "Thing",
    things(same(of_line("kind"), number(7L)), with_new=true),
    [Set(put("m", plus(of_thing("m"), number(1L))))],
  )
  need_order(kind, adds)
  assert_eq(in_both_orders(kind, adds, "total"), (11L, 11L))
  // The new one fits when it is born, and by the end it does not: what fills it comes a layer later.
  let empty = step(
    "a",
    "Thing",
    things(same(of_line("m"), number(0L)), with_new=true),
    [done_with],
  )
  let fills = step("f", "Thing", At(OwnRow), [Set(put("m", number(1L)))])
  let wires = [on_new([fills]), adds_done]
  need_order(empty, adds, wires~)
  assert_eq(in_both_orders(adds, empty, "sum", wires~), (2L, 0L))
  assert_eq(in_both_orders(adds, empty, "total", wires~), (12L, 12L))
}

///|
/// A new row is in the set for a rule that comes after the one that makes it, and not for one that comes
/// before. What is said of their places tells this, and not which of them is listed first.
async test "whether a new row is in the set is told by the places of the two" {
  let at_place = (step : @plan.StepPlan, place : Int32) => {
    ({ ..step, turns: turns_at(place), } : @plan.StepPlan)
  }
  let all = step("a", "Thing", things(yes, with_new=true), [
    Set(put("m", plus(of_thing("m"), number(1L)))),
  ])
  let adds = step("b", "Box", named, [new_thing(the_box, told("x"))])
  let after = [at_place(adds, 0), at_place(all, 1)]
  let before = [at_place(all, 0), at_place(adds, 1)]
  for two in [after, after.rev()] {
    assert_eq(goes_through(boxes(two)).get("total"), Some(Int(14L)))
  }
  for two in [before, before.rev()] {
    assert_eq(goes_through(boxes(two)).get("total"), Some(Int(13L)))
  }
}

///|
async test "one goes through a set the other brings a row into" {
  let some = step(
    "a",
    "Thing",
    things(same(of_line("m"), number(9L)), with_new=true),
    [done_with],
  )
  let brings = step("b", "Thing", things(same(of_line("n"), number(5L))), [
    Set(put("m", number(9L))),
  ])
  let wires = [adds_done]
  need_order(some, brings, wires~)
  assert_eq(in_both_orders(brings, some, "sum", wires~), (5L, 0L))
  // To remove a row is to write all of it, so these two meet in the row that is brought in.
  let removes = (where_ : @plan.Ast) => {
    step("a", "Thing", things(where_), [Remove])
  }
  need_order(removes(same(of_line("m"), number(9L))), brings)
  assert_eq(
    in_both_orders(brings, removes(same(of_line("m"), number(9L))), "things"),
    (1L, 2L),
  )
  // What never changes keeps it out, and it is asked for all the same.
  let never = removes(
    Apply(And, [
      same(of_line("kind"), of_line("n")),
      same(of_line("m"), number(9L)),
    ]),
  )
  need_order(never, brings)
  assert_eq(in_both_orders(never, brings, "things"), (2L, 2L))
  // Only the first of them is meant, and the other makes one of those that did not fit fit.
  let first = step(
    "a",
    "Thing",
    things(
      same(of_line("m"), number(6L)),
      order=By([{ of: "n", rising: true, }]),
      take=1,
    ),
    [done_with],
  )
  let same_as = step("b", "Thing", things(same(of_line("n"), number(5L))), [
    Set(put("m", number(6L))),
  ])
  need_order(first, same_as, wires~)
  assert_eq(in_both_orders(same_as, first, "sum", wires~), (5L, 6L))
  // Whatever it is given, it does not fit.
  let other = step("b", "Thing", things(same(of_line("n"), number(5L))), [
    Set(put("m", number(8L))),
  ])
  need_order(some, other, wires~)
  assert_eq(in_both_orders(other, some, "sum", wires~), (0L, 0L))
}

///|
async test "one goes through a set the other takes a row from" {
  let all = step("a", "Thing", things(yes), [done_with])
  let takes = step("b", "Thing", things(same(of_line("n"), number(5L))), [
    Remove,
  ])
  need_order(takes, all)
  // Gone is gone, whoever was first; what is gone has come into no state.
  assert_eq(in_both_orders(all, takes, "things"), (1L, 1L))
  assert_eq(in_both_orders(all, takes, "sum", wires=[adds_done]), (6L, 6L))
  // Only the first of them is meant: it is another one when the first is gone.
  let first = step(
    "a",
    "Thing",
    things(yes, order=By([{ of: "n", rising: true, }]), take=1),
    [done_with],
  )
  need_order(takes, first)
  assert_eq(in_both_orders(takes, first, "sum", wires=[adds_done]), (6L, 0L))
  // The one that is taken is of a kind it does not go through.
  let others = step("a", "Thing", things(same(of_line("n"), number(6L))), [
    done_with,
  ])
  need_order(takes, others, wires=[adds_done])
  assert_eq(in_both_orders(takes, others, "sum", wires=[adds_done]), (6L, 6L))
}

///|
fn tagged(name : String, n : @plan.Ast) -> @plan.StepPlan {
  step(
    name,
    "Tag",
    At(
      OrBorn(key=0, [put("box", the_box), put("name", number(1L))], rest=[
        put("n", n),
      ]),
    ),
    [Set(put("n", plus(cell(Host, "Tag", "n", Int), number(1L))))],
  )
}

///|
async test "two would make one row" {
  let (a, b) = (tagged("a", number(0L)), tagged("b", number(0L)))
  need_order(a, b)
  assert_eq(in_both_orders(a, b, "sum"), (0L, 0L))
  // Each would make it its own way.
  need_order(a, tagged("b", number(4L)))
  // What comes of the new row is done a layer later. Whoever comes after the rule that makes it does not
  // for that come after what follows from it, and it is the same whichever of the two makes it.
  let its_box : @plan.HostPlan = At(
    ById(
      cell(Event, "Tag", "box", Id("Box")),
      missing=Some(Refuse(refusal("not_found"))),
    ),
  )
  let counts = step("w", "Box", its_box, [
    Set(put("sum", plus(of_box("sum"), number(1L)))),
  ])
  let of_it = (steps : Array[@plan.StepPlan]) => @plan.WirePlan::{
    on: Born("Tag"),
    steps,
  }
  let asks = sets("c", "note", of_box("sum"))
  for
    steps in [
      [a, asks],
      [stands(a, 0), stands(asks, 1)],
      [stands(a, 0), asks, stands(b, 1)],
      [stands(b, 0), asks, stands(a, 1)],
      [stands(a, 0), stands(asks, 2), stands(b, 1)],
    ] {
    let box = goes_through(boxes(steps, wires=[of_it([counts])]))
    assert_eq(box.get("note"), Some(Int(0L)))
    assert_eq(box.get("sum"), Some(Int(1L)))
  }
  // Whoever is to find it stands beside what follows from the row, and after it.
  let beside = step("c", "Box", its_box, [Set(put("note", of_box("sum")))])
  for steps in [[a], [stands(a, 0), stands(b, 1)], [stands(b, 0), stands(a, 1)]] {
    let wires = [of_it([stands(counts, 0), stands(beside, 1)])]
    assert_eq(goes_through(boxes(steps, wires~)).get("note"), Some(Int(1L)))
  }
}

///|
async test "two put a row first in one line" {
  let adds = (name : String, n : Int64, at : Int64) => {
    step(name, "Box", named, [new_thing(the_box, number(n), at~)])
  }
  let new_ones = (all : Array[(String, @plan.Cells)]) => {
    all.filter(t => t.0 != "t0" && t.0 != "t1")
  }
  let ends = async fn(steps : Array[@plan.StepPlan]) {
    let (how, box, all) = goes_all(boxes(steps), things=[(5L, 5L), (6L, 6L)])
    assert_eq(how, "done")
    guard new_ones(all) is [one, other] else { fail("there are two") }
    (box, one, other)
  }
  // Where both are at one place, the greater id is the last.
  for
    steps in [
      [adds("a", 1L, 9L), adds("b", 2L, 9L)],
      [adds("b", 2L, 9L), adds("a", 1L, 9L)],
    ] {
    let (box, _, greater) = ends(steps)
    assert_eq(box.get("last"), greater.1.get("n"))
  }
  assert_eq(unsaid(adds("a", 1L, 9L), adds("b", 2L, 8L), "last"), 1L)
  ignore(goes_through(boxes([adds("a", 1L, 9L), adds("b", 1L, 9L)])))
  // The first in a line where both stand at one place is the one with the lesser id.
  let first_by = (by : String) => {
    stands(
      step(
        "c",
        "Thing",
        things(
          yes,
          order=By([{ of: by, rising: true, }]),
          with_new=true,
          take=1,
        ),
        [done_with],
      ),
      2,
    )
  }
  for turned in [false, true] {
    let (a, b) = (stands(adds("a", 1L, -8L), 0), stands(adds("b", 1L, -9L), 1))
    let two = if turned { [b, a] } else { [a, b] }
    let is_done = (t : (String, @plan.Cells)) => {
      t.1.get("state") == Some(Text("Done"))
    }
    let (_, lesser, greater) = ends([..two, first_by("n")])
    assert_eq((is_done(lesser), is_done(greater)), (true, false))
    let (_, one, other) = ends([..two, first_by("at")])
    for t in [one, other] {
      assert_eq(is_done(t), t.1.get("at") == Some(Int(-9L)))
    }
  }
  // The one asks which is the last, and the other puts one there that is.
  let asks = step("b", "Box", named, [
    Set(
      put(
        "note",
        Apply(OrElse, [cell(Host, "Box", "last", Opt(Int)), number(0L)]),
      ),
    ),
  ])
  need_order(adds("a", 1L, 9L), asks)
  assert_eq(in_both_orders(adds("a", 1L, 9L), asks, "note"), (1L, 6L))
  // This one is not the last.
  need_order(adds("a", 1L, -9L), asks)
  assert_eq(in_both_orders(adds("a", 1L, -9L), asks, "note"), (6L, 6L))
}

///|
async test "one rule for each of several that came at once" {
  let two = step("a", "Box", named, [
    new_thing(the_box, number(1L)),
    new_thing(the_box, number(2L)),
  ])
  let ends = async fn(rule : @plan.StepPlan) {
    goes_through(boxes([two], wires=[on_new([rule])]))
  }
  // Only the last would count, and nothing says which it is.
  let writes = step("w", "Box", around, [Set(put("note", of_new("n")))])
  stops_at(boxes([two], wires=[on_new([writes])]), "NEEDS-ORDER w ; itself")
  let in_line = (up : Bool) => {
    stands(writes, 0, by=[{ of: of_new("n"), rising: up, }])
  }
  assert_eq(ends(in_line(true)).get("note"), Some(Int(2L)))
  assert_eq(ends(in_line(false)).get("note"), Some(Int(1L)))
  // Each of them finds both that have come, and what the one before it has written.
  let sees = step("s", "Box", around, [
    Set(put("sum", plus(of_box("sum"), of_box("things")))),
  ])
  stops_at(boxes([two], wires=[on_new([sees])]), "NEEDS-ORDER s ; itself")
  let sees = stands(sees, 0)
  assert_eq(ends(sees).get("sum"), Some(Int(8L)))
  // It goes on only if there are enough, and both count.
  let refuses = (enough : Int64) => @plan.StepPlan::{
    ..sees,
    arms: [
      {
        if_: When(Apply(Less, [of_box("things"), number(enough)])),
        then: Refuse(refusal("too_few")),
      },
      {
        if_: Otherwise,
        then: Apply([Set(put("sum", plus(of_box("sum"), of_new("n"))))]),
      },
    ],
  }
  assert_eq(ends(refuses(4L)).get("sum"), Some(Int(3L)))
  stops_at(boxes([two], wires=[on_new([refuses(5L)])]), "too_few")
}

///|
async test "said to go in any order" {
  let each = (order : @plan.OrderedPlan) => {
    step("each", "Thing", things(yes, order~), [done_with])
  }
  let writes = (value : @plan.Ast) => {
    step("w", "Box", around, [Set(put("note", value))])
  }
  // The other way round it would end differently. In which order a set is gone through says nothing of
  // what follows from its rows.
  let grows = writes(plus(plus(of_box("note"), of_box("note")), of_new("n")))
  let orders : Array[@plan.OrderedPlan] = [
    AnyOrder("it is all one"),
    Unsaid,
    By([{ of: "n", rising: true, }]),
    By([{ of: "n", rising: false, }]),
  ]
  for order in orders {
    stops_at(
      boxes([each(order)], wires=[on_done([grows])]),
      "NEEDS-ORDER w ; itself",
    )
    // The rule that follows says it itself.
    for one in [(true, 16L), (false, 17L)] {
      let (up, note) = one
      let in_line = stands(grows, 0, by=[{ of: of_new("n"), rising: up, }])
      assert_eq(
        goes_through(boxes([each(order)], wires=[on_done([in_line])])).get(
          "note",
        ),
        Some(Int(note)),
      )
    }
    // Added up it is all one, and is asked for all the same.
    let adds = writes(plus(of_box("note"), of_new("n")))
    stops_at(
      boxes([each(order)], wires=[on_done([adds])]),
      "NEEDS-ORDER w ; itself",
    )
    for up in [true, false] {
      let in_line = stands(adds, 0, by=[{ of: of_new("n"), rising: up, }])
      assert_eq(
        goes_through(boxes([each(order)], wires=[on_done([in_line])])).get(
          "note",
        ),
        Some(Int(11L)),
      )
    }
  }
}

///|
async test "one brings a row into a state, and another has just taken what that asks for" {
  let fills = step("fills", "Box", named, [
    Moves(
      column="state",
      from=["Open"],
      to="Full",
      or_refuse=Some(refusal("shut")),
    ),
  ])
  let ends = step("ends", "Thing", things(yes), [done_with])
  let gate : @plan.GatePlan = {
    column: "state",
    state: "Full",
    cond: same(of_box("things"), number(7L)),
    or_refuse: refusal("not_enough"),
  }
  // A total: there it may truly be so.
  let (how, _) = goes(boxes([fills, ends], gates=[gate]))
  assert_eq(how, "not_enough")
}

///|
async test "one brings a row into a state for which another has just taken the ground" {
  let shuts = step("shuts", "Box", named, [
    Moves(
      column="state",
      from=["Open"],
      to="Shut",
      or_refuse=Some(refusal("shut")),
    ),
  ])
  let ends = step("ends", "Thing", things(yes), [done_with])
  let gate : @plan.GatePlan = {
    column: "state",
    state: "Done",
    cond: same(
      cell(Host, "Thing", "state", OneOf(["Open", "Full", "Shut"]), hops=[
        { via: "box", to: "Box", maybe: false, now: false, },
      ]),
      Lit(Choice("Open")),
    ),
    or_refuse: refusal("not_open"),
  }
  // What a state asks for is asked when the layer is done, so it is the same whoever was first.
  for
    two in [
      [shuts, ends],
      [ends, shuts],
      [stands(shuts, 0), stands(ends, 1)],
      [stands(shuts, 1), stands(ends, 0)],
    ] {
    let (how, box, all) = goes_all(boxes(two, thing_gates=[gate]), things=[
      (5L, 5L),
      (6L, 6L),
    ])
    assert_eq(how, "not_open")
    assert_eq(box.get("state"), Some(Text("Open")))
    assert_eq(all.map(t => t.1.get("state")), [
      Some(Text("New")),
      Some(Text("New")),
    ])
  }
  // Nothing taken from it: they come into it.
  let (how, _) = goes(boxes([ends], thing_gates=[gate]), things=[(5L, 5L)])
  assert_eq(how, "done")
}

///|
/// Reads this column of the box, and puts one more thing of the same size into it.
fn goes_by_box(
  column : String,
  as_read~ : Array[(String, String)] = [],
) -> (Array[@plan.GuardedPlan], @code.Codes) {
  (
    [One(entity="Box", key=None, columns=[column], as_read~)],
    Map::from_array([
      (
        Decide("Go"),
        @code.Code::Decide(async fn(port, told) {
          guard told["box"] is Text(id) &&
            port.one(0, id) is Some(row) &&
            row.cells.get(column) is Some(Int(n)) else {
            fail("there is no box")
          }
          [
            Append(
              entity="Thing",
              id=None,
              Map::from_array([
                ("box", told["box"]),
                ("kind", Int(0L)),
                ("n", Int(0L)),
                ("m", Int(n)),
                ("at", Int(100L)),
                ("state", Text("New")),
              ]),
            ),
          ]
        }),
      ),
    ]),
  )
}

///|
async test "a decision goes by a number that it makes another itself" {
  let ends = async fn(program : @plan.Program, codes : @code.Codes) -> String {
    goes(program, codes~, things=[(5L, 5L), (6L, 6L)]).0
  }
  let (reads, codes) = goes_by_box("total")
  let how = ends(boxes([], reads~), codes)
  assert_true(how.contains("it went by Box b1.total"))
  assert_true(how.contains("nothing that refuses asks for it"))
  // A check asks for it at the end.
  let check = (most : Int64) => @plan.CheckPlan::{
    cond: Apply(AtMost, [of_box("total"), number(most)]),
    or_refuse: refusal("too_much"),
  }
  assert_eq(ends(boxes([], reads~, checks=[check(22L)]), codes), "done")
  assert_eq(ends(boxes([], reads~, checks=[check(21L)]), codes), "too_much")
  // That two totals are equal bounds neither.
  let even : @plan.CheckPlan = {
    cond: same(of_box("total"), of_box("total")),
    or_refuse: refusal("even"),
  }
  assert_true(ends(boxes([], reads~, checks=[even]), codes).contains("went by"))
  // It means the number from before.
  let (reads, codes) = goes_by_box("total", as_read=[("total", "as it was")])
  assert_eq(ends(boxes([], reads~), codes), "done")
  // It goes by another one, which stays what it was.
  let (reads, codes) = goes_by_box("sum")
  assert_eq(ends(boxes([], reads~), codes), "done")
  // A rule changes that one afterwards.
  let adds = sets("a", "sum", plus(of_box("sum"), told("x")))
  assert_true(ends(boxes([adds], reads~), codes).contains("a has changed that"))
}

///|
/// The decision asks which thing of the box is the last one, and hands over two more, at these places
/// in the line. What it ends with, the things by their ids, and what the box then has as the last.
async fn two_next(
  name : String,
  places : (Int64, Int64),
  keys~ : Array[@plan.KeyPlan],
) -> Array[(String, Array[(String, @plan.Value)], @plan.Value)] {
  let codes : @code.Codes = Map::from_array([
    (
      @plan.CodeKey::Decide("Go"),
      @code.Code::Decide(async fn(port, told) {
        guard told["box"] is Text(id) else { fail("there is no box") }
        ignore(port.one(0, id))
        [(1L, places.0), (2L, places.1)].map(one => {
          @code.Given::Append(
            entity="Thing",
            id=None,
            Map::from_array([
              ("box", told["box"]),
              ("kind", Int(0L)),
              ("n", Int(one.0)),
              ("m", Int(0L)),
              ("at", Int(one.1)),
              ("state", Text("New")),
            ]),
          )
        })
      }),
    ),
  ])
  let program = boxes([], reads=[
    One(entity="Box", key=None, columns=["last"], as_read=[("last", "it is")]),
  ])
  let program = whole({
    ..program,
    limits: program.limits.map(l => {
      if l.entity == "Thing" {
        { ..l, keys, }
      } else {
        l
      }
    }),
  })
  let out = []
  @trial.on_both(name, program, codes, async fn(bench) {
    plainly(async fn() {
      bench.seed([
        people[0],
        (
          "Box",
          "b1",
          Map([("sum", Int(0L)), ("note", Int(0L)), ("state", Text("Open"))]),
        ),
      ])
      let how = end_of(
        bench.engine,
        Asked(
          interaction="Go",
          by=by_user("ann"),
          cells=Map([("box", Text("b1")), ("x", Int(2L)), ("y", Int(3L))]),
          seen=Map([]),
        ),
      )
      let things = bench.table("Thing").map(t => (t.key.id, t.cells["n"]))
      things.sort_by((a, b) => a.0.compare(b.0))
      out.push((how, things, bench.table("Box")[0].cells["last"]))
    })
  })
  out
}

///|
async test "a decision hands over two rows at one place in the line: the greater id is the last" {
  for places in [(7L, 7L), (7L, 8L)] {
    let ends = two_next("two_last_\{places.1}", places, keys=[])
    // On SQLite, and on PostgreSQL.
    assert_eq(ends.length(), 2)
    for end in ends {
      let (how, things, last) = end
      assert_eq(how, "done")
      guard things is [_, (_, greater)] else {
        fail("there are \{things.length()} things")
      }
      assert_eq(last, if places.0 == places.1 { greater } else { Int(2L) })
    }
  }
}

///|
async test "where no two may have one place in the line, a key says so and refuses" {
  let one_each : @plan.KeyPlan = {
    columns: ["box", "at"],
    while_: None,
    or_refuse: refusal("place_taken"),
    replays: false,
    gives_back: [],
    pair: false,
    itself: None,
  }
  let tied = two_next("two_places_tied", (7L, 7L), keys=[one_each])
  assert_eq(tied.map(e => e.0), ["place_taken", "place_taken"])
  assert_eq(tied.map(e => e.1.length()), [0, 0])
  let apart = two_next("two_places_apart", (7L, 8L), keys=[one_each])
  assert_eq(apart.map(e => (e.0, e.2)), [("done", Int(2L)), ("done", Int(2L))])
}

///|
async test "what is needed before, and is another afterwards" {
  let need = (as_read : String?) => @plan.NeedPlan::{
    entity: "Box",
    find: ById(the_box, missing=Some(Refuse(refusal("not_found")))),
    cond: Apply(AtMost, [told("x"), plus(number(2L), of_box("sum"))]),
    or_refuse: refusal("too_little"),
    as_read,
  }
  let takes = sets("a", "sum", Apply(Sub, [of_box("sum"), told("x")]))
  let program = (as_read : String?) => boxes([takes], needs=[need(as_read)])
  stops_at(program(None), "it went by Box b1.sum, and then a has changed that")
  assert_eq(goes_through(program(Some("as it was"))).get("sum"), Some(Int(-2L)))
}

///|
async test "a decision goes by a set, and one more comes into it" {
  let reads : Array[@plan.GuardedPlan] = [
    All(
      entity="Thing",
      within="box",
      where_=None,
      may_leave_out=[],
      order=[],
      columns=["n"],
      as_read=[],
      may_grow=None,
    ),
  ]
  let codes : @code.Codes = Map::from_array([
    (
      Decide("Go"),
      @code.Code::Decide(async fn(port, told) {
        guard told["box"] is Text(id) else { fail("there is no box") }
        ignore(port.all(0, id, except=None))
        []
      }),
    ),
  ])
  let adds = step("a", "Box", named, [new_thing(the_box, told("x"))])
  let how = goes(boxes([adds], reads~), codes~).0
  assert_true(how.contains("it went by all Thing of b1, and then a has added"))
  let check : @plan.CheckPlan = {
    cond: Apply(AtMost, [of_box("things"), number(9L)]),
    or_refuse: refusal("too_many"),
  }
  assert_eq(goes(boxes([adds], reads~, checks=[check]), codes~).0, "done")
  assert_eq(goes(boxes([], reads~), codes~).0, "done")
}
