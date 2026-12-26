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
}

///|
let tag : @plan.EntityPlan = {
  name: "Tag",
  columns: [
    column("box", Id("Box"), Link),
    column("name", Int, Fixed),
    column("n", Int, Mutable),
  ],
}

///|
fn in_boxes(column : String, formula : @plan.FormulaPlan) -> @plan.DerivedPlan {
  { entity: "Box", column, formula, source: "Thing", by: "box", where_: yes, }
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
  ById(the_box, missing=Some(Refuse(refusal("not_found", status=404)))),
)

///|
/// The box of the thing that has caused it.
let around : @plan.HostPlan = At(
  ById(its_box, missing=Some(Refuse(refusal("not_found", status=404)))),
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
    missing: Some(refusal("not_found", status=404)),
    if_none: None,
    where_,
    order,
    take,
    with_new,
    shut: Unsaid,
  })
}

///|
fn last(step : @plan.StepPlan) -> @plan.StepPlan {
  { ..step, after_above: true, }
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
/// What comes of it: the word it ends with, the box, and the bench to look further.
async fn goes(
  program : @plan.Program,
  codes~ : @code.Codes = Map([]),
  things~ : Array[(Int64, Int64)] = [],
) -> (String, @plan.Cells) {
  let mut out = ("", @plan.Cells::from_array([]))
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
      out = (how, bench.table("Box")[0].cells)
    })
  })
  out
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
async test "two write one cell" {
  // Both add to it: whichever is first.
  let box = goes_through(
    boxes([
      sets("a", "sum", plus(of_box("sum"), told("x"))),
      sets("b", "sum", plus(told("y"), of_box("sum"))),
    ]),
  )
  assert_eq(box.get("sum"), Some(Int(5L)))
  // Both write what is said in the payload, and it is the same.
  ignore(
    goes_through(
      boxes([sets("a", "sum", told("x")), sets("b", "sum", told("x"))]),
    ),
  )
  let two = [
    sets("a", "note", told("x")),
    sets("b", "note", plus(told("y"), number(1L))),
  ]
  stops_at(boxes(two), "neither a nor b comes first, and both write")
  // It is the later one that has to say so.
  stops_at(boxes([last(two[0]), two[1]]), "neither a nor b comes first")
  let box = goes_through(boxes([two[0], last(two[1])]))
  assert_eq(box.get("note"), Some(Int(4L)))
}

///|
/// A column that never changes is the same whoever is first. So two rules may both write it into one cell of its
/// row, where it is the same column. Where one of them writes something else, they may not.
async test "two write into one cell what never changes of its own row" {
  let writes = (name : String, value : @plan.Ast) => {
    step(name, "Thing", things(yes), [Set(put("m", value))])
  }
  ignore(
    goes_through(
      boxes([writes("a", of_thing("n")), writes("b", of_thing("n"))]),
    ),
  )
  for
    two in [
      (of_thing("n"), of_thing("kind")),
      (of_thing("n"), number(5L)),
      // This one does change.
      (of_thing("k"), of_thing("k")),
    ] {
    let both = [writes("a", two.0), writes("b", two.1)]
    stops_at(boxes(both), "NEEDS-ORDER a ; b meet in Thing t0.m, Thing t1.m")
    stops_at(
      boxes(both.rev()),
      "NEEDS-ORDER b ; a meet in Thing t0.m, Thing t1.m",
    )
  }
}

///|
async test "one writes what the other asks" {
  let asks = sets("b", "note", of_box("sum"))
  let adds = sets("a", "sum", plus(of_box("sum"), told("x")))
  stops_at(boxes([adds, asks]), "one changes, the other asks Box b1.sum")
  stops_at(boxes([asks, adds]), "one changes, the other asks Box b1.sum")
  assert_eq(goes_through(boxes([adds, last(asks)])).get("note"), Some(Int(2L)))
  assert_eq(goes_through(boxes([asks, last(adds)])).get("note"), Some(Int(0L)))
  // Written, and still what it was.
  ignore(goes_through(boxes([sets("a", "sum", number(0L)), asks])))
}

///|
async test "one asks a total the other makes greater" {
  let asks = sets("b", "note", of_box("things"))
  let adds = step("a", "Box", named, [new_thing(the_box, told("x"))])
  stops_at(boxes([adds, asks]), "the other asks Box b1.things")
  stops_at(boxes([asks, adds]), "the other asks Box b1.things")
  assert_eq(goes_through(boxes([adds, last(asks)])).get("note"), Some(Int(3L)))
}

///|
async test "two that make a total greater only together" {
  let first : @plan.Ast = same(of_thing("n"), number(5L))
  let begins = [
    step("e2", "Box", named, [new_thing(the_box, number(1L))]),
    step("e1", "Thing", things(first), [
      Moves(
        column="state",
        from=["New"],
        to="Done",
        or_refuse=Some(refusal("done")),
      ),
    ]),
  ]
  let a = step("a", "Thing", At(OwnRow), [Set(put("m", number(9L)))])
  let asks = (column : String, ty : @plan.TypePlan) => {
    let value = cell(Host, "Box", column, ty)
    let value : @plan.Ast = if ty is Opt(_) {
      Apply(OrElse, [value, number(0L)])
    } else {
      value
    }
    last(step("c", "Box", around, [Set(put("note", value))]))
  }
  let b = step("b", "Thing", things(first, of=its_box), [
    Set(put("k", number(9L))),
  ])
  let with_ = (c : @plan.StepPlan, b : Array[@plan.StepPlan]) => {
    boxes(begins, wires=[
      {
        on: Enters(entity="Thing", column="state", state="Done"),
        steps: [a, c],
        after: [],
      },
      { on: Born("Thing"), steps: b, after: [], },
    ])
  }
  // `c` comes after `a`, which makes it greater here. Had `b` been the last, it would have been `b`.
  stops_at(with_(asks("ready", Int), [b]), "the other asks Box b1.ready")
  stops_at(with_(asks("best", Opt(Int)), [b]), "the other asks Box b1.best")
  assert_eq(
    goes_through(with_(asks("ready", Int), [])).get("note"),
    Some(Int(0L)),
  )
}

///|
async test "one goes through a set the other adds to" {
  let all = step("a", "Thing", things(yes, with_new=true), [
    Set(put("m", plus(of_thing("m"), number(1L)))),
  ])
  let adds = step("b", "Box", named, [new_thing(the_box, told("x"))])
  stops_at(boxes([all, adds]), "the other adds")
  stops_at(boxes([adds, all]), "the other adds")
  assert_eq(goes_through(boxes([adds, last(all)])).get("total"), Some(Int(14L)))
  assert_eq(goes_through(boxes([all, last(adds)])).get("total"), Some(Int(13L)))
  // It leaves the new ones out.
  let old = step("a", "Thing", things(yes, with_new=false), [
    Set(put("m", plus(of_thing("m"), number(1L)))),
  ])
  ignore(goes_through(boxes([adds, old])))
  // The new one has a kind it does not go through, and never will have another.
  let kind = step(
    "a",
    "Thing",
    things(same(of_thing("kind"), number(7L)), with_new=true),
    [Set(put("m", plus(of_thing("m"), number(1L))))],
  )
  ignore(goes_through(boxes([kind, adds])))
  // The new one fits when it is born, and by the end it does not.
  let empty = step(
    "a",
    "Thing",
    things(same(of_thing("m"), number(0L)), with_new=true),
    [
      Moves(
        column="state",
        from=["New"],
        to="Done",
        or_refuse=Some(refusal("done")),
      ),
    ],
  )
  let fills = step("f", "Thing", At(OwnRow), [Set(put("m", number(1L)))])
  stops_at(boxes([empty, adds], wires=[on_new([fills])]), "the other adds")
}

///|
/// A new row is in the set for a rule that comes after the one that makes it, and not for one that comes
/// before. What is said of their places tells this, and not which of them is listed first.
async test "whether a new row is in the set is told by the places of the two" {
  let at_place = (step : @plan.StepPlan, place : Int32) => {
    ({ ..step, line: Some({ place, by: [], }), } : @plan.StepPlan)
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
    things(same(of_thing("m"), number(9L)), with_new=true),
    [
      Moves(
        column="state",
        from=["New"],
        to="Done",
        or_refuse=Some(refusal("done")),
      ),
    ],
  )
  let brings = step("b", "Thing", things(same(of_thing("n"), number(5L))), [
    Set(put("m", number(9L))),
  ])
  stops_at(boxes([some, brings]), "one changes, the other asks Thing t0.m")
  stops_at(boxes([brings, some]), "one changes, the other asks Thing t0.m")
  ignore(goes_through(boxes([brings, last(some)])))
  // What never changes keeps it out, so that the rest is not asked for.
  let never = step(
    "a",
    "Thing",
    things(
      Apply(And, [
        same(of_thing("kind"), of_thing("n")),
        same(of_thing("m"), number(9L)),
      ]),
    ),
    [Remove],
  )
  ignore(goes_through(boxes([never, brings])))
  // Only the first of them is meant, and the other makes one of those that did not fit fit.
  let first = step(
    "a",
    "Thing",
    things(same(of_thing("m"), number(6L)), order=By([("n", true)]), take=1),
    [
      Moves(
        column="state",
        from=["New"],
        to="Done",
        or_refuse=Some(refusal("done")),
      ),
    ],
  )
  let same_as = step("b", "Thing", things(same(of_thing("n"), number(5L))), [
    Set(put("m", number(6L))),
  ])
  stops_at(boxes([first, same_as]), "one changes, the other asks Thing t0.m")
  // Whatever it is given, it does not fit.
  let other = step("b", "Thing", things(same(of_thing("n"), number(5L))), [
    Set(put("m", number(8L))),
  ])
  ignore(goes_through(boxes([some, other])))
}

///|
async test "one goes through a set the other takes a row from" {
  let all = step("a", "Thing", things(yes), [
    Moves(
      column="state",
      from=["New"],
      to="Done",
      or_refuse=Some(refusal("done")),
    ),
  ])
  let takes = step("b", "Thing", things(same(of_thing("n"), number(5L))), [
    Remove,
  ])
  let text = "neither a nor b comes first"
  stops_at(boxes([takes, all]), text)
  stops_at(boxes([all, takes]), text)
  ignore(goes_through(boxes([all, last(takes)])))
  // The one that is taken is of a kind it does not go through.
  let others = step("a", "Thing", things(same(of_thing("n"), number(6L))), [
    Moves(
      column="state",
      from=["New"],
      to="Done",
      or_refuse=Some(refusal("done")),
    ),
  ])
  ignore(goes_through(boxes([takes, others])))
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
  ignore(
    goes_through(boxes([tagged("a", number(0L)), tagged("b", number(0L))])),
  )
  stops_at(
    boxes([tagged("a", number(0L)), tagged("b", number(4L))]),
    "each would make it its own way",
  )
  // What comes of the new row comes before `c` where `a` makes it, and after it where `b` does.
  let of_it : @plan.WirePlan = {
    on: Born("Tag"),
    steps: [
      step(
        "w",
        "Box",
        At(
          ById(
            cell(Event, "Tag", "box", Id("Box")),
            missing=Some(Refuse(refusal("not_found", status=404))),
          ),
        ),
        [Set(put("sum", plus(of_box("sum"), number(1L))))],
      ),
    ],
    after: [],
  }
  let asks = last(sets("c", "note", of_box("sum")))
  let (a, b) = (tagged("a", number(0L)), tagged("b", number(0L)))
  assert_eq(
    goes_through(boxes([a, asks], wires=[of_it])).get("note"),
    Some(Int(1L)),
  )
  stops_at(
    boxes([a, asks, b], wires=[of_it]),
    "one changes, the other asks Box b1.sum",
  )
}

///|
async test "two put a row first in one line" {
  let adds = (name : String, n : Int64, at : Int64) => {
    step(name, "Box", named, [new_thing(the_box, number(n), at~)])
  }
  stops_at(boxes([adds("a", 1L, 9L), adds("b", 2L, 9L)]), "are both the latest")
  assert_eq(
    goes_through(boxes([adds("a", 1L, 9L), adds("b", 2L, 8L)])).get("last"),
    Some(Int(1L)),
  )
  ignore(goes_through(boxes([adds("a", 1L, 9L), adds("b", 1L, 9L)])))
  // They are gone through by a number that is the same in both.
  let in_line = (by : String) => {
    last(
      step("c", "Thing", things(yes, order=By([(by, true)]), with_new=true), [
        Moves(
          column="state",
          from=["New"],
          to="Done",
          or_refuse=Some(refusal("done")),
        ),
      ]),
    )
  }
  let two = (by : String) => {
    boxes([adds("a", 1L, 8L), adds("b", 1L, 9L), in_line(by)])
  }
  stops_at(two("n"), "where the two are equal")
  ignore(goes_through(two("at")))
  // The one asks which is the last, and the other puts one there that is.
  let asks = step("b", "Box", named, [
    Set(
      put(
        "note",
        Apply(OrElse, [cell(Host, "Box", "last", Opt(Int)), number(0L)]),
      ),
    ),
  ])
  stops_at(boxes([adds("a", 1L, 9L), asks]), "the other asks Box b1.last")
  // This one is not the last.
  stops_at(boxes([adds("a", 1L, -9L), asks]), "the other asks Box b1.last")
}

///|
fn on_new(steps : Array[@plan.StepPlan]) -> @plan.WirePlan {
  { on: Born("Thing"), steps, after: [], }
}

///|
async test "one rule for each of several that came at once" {
  let two = step("a", "Box", named, [
    new_thing(the_box, number(1L)),
    new_thing(the_box, number(2L)),
  ])
  // Only the last would count.
  let writes = step("w", "Box", around, [Set(put("note", of_new("n")))])
  stops_at(boxes([two], wires=[on_new([writes])]), "only the last would count")
  // The first of them already sees both.
  let sees = step("s", "Box", around, [
    Set(put("sum", plus(of_box("sum"), of_box("things")))),
  ])
  stops_at(
    boxes([two], wires=[on_new([sees])]),
    "the first of several sees them all",
  )
  let meant = { ..sees, counts_all: Some("both together"), }
  assert_eq(
    goes_through(boxes([two], wires=[on_new([meant])])).get("sum"),
    Some(Int(8L)),
  )
  // Nothing hangs on the total but whether it goes on: then all of them are meant.
  let refuses : @plan.StepPlan = {
    ..sees,
    arms: [
      {
        if_: When(Apply(Less, [of_box("things"), number(4L)])),
        then: Refuse(refusal("too_few")),
      },
      {
        if_: Otherwise,
        then: Apply([Set(put("sum", plus(of_box("sum"), of_new("n"))))]),
      },
    ],
  }
  assert_eq(
    goes_through(boxes([two], wires=[on_new([refuses])])).get("sum"),
    Some(Int(3L)),
  )
}

///|
async test "said to go in any order" {
  let done : @plan.EffectPlan = Moves(
    column="state",
    from=["New"],
    to="Done",
    or_refuse=Some(refusal("done")),
  )
  let each = step(
    "each",
    "Thing",
    things(yes, order=AnyOrder("it is all one")),
    [done],
  )
  let when_done = (value : @plan.Ast) => @plan.WirePlan::{
    on: Enters(entity="Thing", column="state", state="Done"),
    steps: [step("w", "Box", around, [Set(put("note", value))])],
    after: [],
  }
  stops_at(
    boxes([each], wires=[
      when_done(plus(plus(of_box("note"), of_box("note")), of_new("n"))),
    ]),
    "the other way round it ends differently",
  )
  // Of nothing said, and of an order.
  let grows = when_done(plus(plus(of_box("note"), of_box("note")), of_new("n")))
  let by = (order : @plan.OrderedPlan) => {
    boxes([step("each", "Thing", things(yes, order~), [done])], wires=[grows])
  }
  stops_at(by(Unsaid), "w runs twice, for Thing t0 and for Thing t1; neither")
  stops_at(by(Unsaid), "give the set an order=")
  assert_eq(goes_through(by(By([("n", true)]))).get("note"), Some(Int(16L)))
  assert_eq(goes_through(by(By([("n", false)]))).get("note"), Some(Int(17L)))
  assert_eq(
    goes_through(
      boxes([each], wires=[when_done(plus(of_box("note"), of_new("n")))]),
    ).get("note"),
    Some(Int(11L)),
  )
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
  let ends = step("ends", "Thing", things(yes), [
    Moves(
      column="state",
      from=["New"],
      to="Done",
      or_refuse=Some(refusal("done")),
    ),
  ])
  let gate : @plan.GatePlan = {
    column: "state",
    state: "Full",
    cond: same(of_box("things"), number(7L)),
    or_refuse: refusal("not_enough"),
  }
  // A total: there it may truly be so.
  let (how, _) = goes(boxes([fills, last(ends)], gates=[gate]))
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
  let ends = step("ends", "Thing", things(yes), [
    Moves(
      column="state",
      from=["New"],
      to="Done",
      or_refuse=Some(refusal("done")),
    ),
  ])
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
  stops_at(
    boxes([shuts, last(ends)], thing_gates=[gate]),
    "shuts has just changed Box b1.state, which that state asks for",
  )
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
    find: ById(the_box, missing=Some(Refuse(refusal("not_found", status=404)))),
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

///|
/// It says where it stands among all that meet.
fn stands(step : @plan.StepPlan, place : Int32) -> @plan.StepPlan {
  { ..step, line: Some({ place, by: [], }), }
}

///|
async test "in layers: one goes through a set the other adds to" {
  let all = step("a", "Thing", things(yes, with_new=true), [
    Set(put("m", plus(of_thing("m"), number(1L)))),
  ])
  let adds = step("b", "Box", named, [new_thing(the_box, told("x"))])
  stops_at(boxes([all, adds]), "NEEDS-ORDER")
  stops_at(boxes([adds, all]), "NEEDS-ORDER")
  for turned in [false, true] {
    let two = (a : @plan.StepPlan, b : @plan.StepPlan) => {
      boxes(if turned { [b, a] } else { [a, b] })
    }
    assert_eq(
      goes_through(two(stands(adds, 0), stands(all, 1))).get("total"),
      Some(Int(14L)),
    )
    assert_eq(
      goes_through(two(stands(all, 0), stands(adds, 1))).get("total"),
      Some(Int(13L)),
    )
  }
  let old = step("a", "Thing", things(yes, with_new=false), [
    Set(put("m", plus(of_thing("m"), number(1L)))),
  ])
  ignore(goes_through(boxes([adds, old])))
  let kind = step(
    "a",
    "Thing",
    things(same(of_thing("kind"), number(7L)), with_new=true),
    [Set(put("m", plus(of_thing("m"), number(1L))))],
  )
  ignore(goes_through(boxes([kind, adds])))
}
