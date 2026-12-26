///|
fn star_step(host : HostPlan, arms : Array[ArmPlan]) -> StepPlan {
  {
    name: "shine",
    entity: "Star",
    host,
    arms,
    after_above: false,
    counts_all: None,
    line: None,
  }
}

///|
let refusal : RefusalPlan = { code: "no", status: 409, }

///|
let to_lit : EffectPlan = Moves(
  column="state",
  from=["Dark"],
  to="Lit",
  or_refuse=Some(refusal),
)

///|
let new_star : EffectPlan = Born(entity="Star", [
  { column: "state", value: Lit(Text("Lit")), even_if: [], },
])

///|
let set_size : EffectPlan = Set({
  column: "size",
  value: Lit(Int(1L)),
  even_if: [],
})

///|
/// The tree of one rule, as whoever computes it goes about it: by `caused_by`, `branches` and the
/// places of the effects.
fn tree(program : Program, root : RootKey) -> RootPlan {
  let nodes : Array[NodePlan] = [
    { entity: "Star", happens: Asked, from: None, },
  ]
  for at, step in program.caused_by(root, nodes[0]) {
    for one in step.branches() {
      let (branch, then) = one
      let from = (effect : Int32) => {
        Some(step.from(node=0, step=at, branch~, effect~))
      }
      if then.change() is Some(n) {
        nodes.push({
          entity: "Star",
          happens: Changed(["state"]),
          from: from(n),
        })
      }
      guard then is Apply(effects) else { continue }
      for i, effect in effects {
        match effect {
          Born(entity~, _) => {
            nodes.push({ entity, happens: Born, from: from(i), })
            nodes.push({
              entity,
              happens: Enters(column="state", state="Lit"),
              from: from(i),
            })
          }
          Moves(column~, to~, ..) =>
            nodes.push({
              entity: "Star",
              happens: Enters(column~, state=to),
              from: from(i),
            })
          _ => ()
        }
      }
    }
  }
  { root, nodes, rows: [], keys: [], }
}

///|
fn astray(
  root : RootPlan,
  from : FromPlan,
  entity : String,
  happens : HappensPlan,
) -> String {
  try root.child(from, entity, happens) catch {
    Astray(why) =>
      if why.contains("more than once") {
        "more than one"
      } else {
        "none"
      }
  } noraise {
    _ => "found"
  }
}

///|
fn asking(steps : Array[StepPlan]) -> Program {
  {
    ..Program::empty(),
    timers: [
      {
        name: "dusk",
        entity: "Star",
        at: "at",
        while_: Lit(Bool(true)),
        steps,
      },
    ],
  }
}

///|
test "a new row and the row of the rule that come into one state are two events, whichever is first" {
  for effects in [[new_star, to_lit], [to_lit, new_star]] {
    let step = star_step(At(OwnRow), [{ if_: Always, then: Apply(effects), }])
    let root = tree(asking([step]), Due("dusk"))
    let from = (effect : Int32) => {
      step.from(node=0, step=0, branch=Arm(0), effect~)
    }
    let lit : HappensPlan = Enters(column="state", state="Lit")
    let born = effects.search(new_star).unwrap()
    let moved = effects.search(to_lit).unwrap()
    let a = root.child(from(born), "Star", lit)
    let b = root.child(from(moved), "Star", lit)
    assert_true(a != b)
    assert_eq(root.nodes[a].from.unwrap().effect, born)
    assert_eq(root.nodes[b].from.unwrap().effect, moved)
    // The new row is born by the same effect; the other one is changed by the other.
    assert_eq(root.child(from(born), "Star", Born), a - 1)
    ignore(root.child(from(moved), "Star", Changed([])))
    assert_eq(astray(root, from(born), "Star", Changed([])), "none")
  }
}

///|
test "none and more than one are both an error, and no first one is taken" {
  let step = star_step(At(OwnRow), [{ if_: Always, then: Apply([to_lit]), }])
  let root = tree(asking([step]), Due("dusk"))
  let from = step.from(node=0, step=0, branch=Arm(0), effect=0)
  let lit : HappensPlan = Enters(column="state", state="Lit")
  let n = root.child(from, "Star", lit)
  assert_eq(astray(root, { ..from, branch: Missing, }, "Star", lit), "none")
  assert_eq(astray(root, { ..from, step: 1, }, "Star", lit), "none")
  assert_eq(astray(root, { ..from, node: 1, }, "Star", lit), "none")
  assert_eq(astray(root, from, "Slot", lit), "none")
  let twice = { ..root, nodes: [..root.nodes, root.nodes[n]], }
  assert_eq(astray(twice, from, "Star", lit), "more than one")
}

///|
test "every branch has a name of its own, and one change the number of its first effect" {
  let skip : ThenPlan = Skip(Some("it is gone"))
  let arms : Array[ArmPlan] = [
    { if_: When(Lit(Bool(true))), then: Apply([new_star, set_size, to_lit]), },
    { if_: Otherwise, then: skip, },
  ]
  let names = (find : FindPlan) => {
    star_step(At(find), arms).branches().map(b => b.0)
  }
  debug_inspect(
    names(ByMaybe(Now, none=skip, missing=Some(skip))),
    content="[Nobody, Missing, Arm(0), Arm(1)]",
  )
  // Where it is not said what is done without the row, there is no branch for it.
  debug_inspect(
    names(ByMaybe(Now, none=skip, missing=None)),
    content=(
      #|[Nobody, Arm(0), Arm(1)]
    ),
  )
  debug_inspect(
    names(ById(Now, missing=None)),
    content=(
      #|[Arm(0), Arm(1)]
    ),
  )
  debug_inspect(
    names(OrBorn(key=0, [], rest=[])),
    content="[Newborn, Arm(0), Arm(1)]",
  )
  debug_inspect(names(OwnRow), content="[Arm(0), Arm(1)]")
  debug_inspect(arms[0].then.change(), content="Some(1)")
  debug_inspect(arms[1].then.change(), content="None")
}

///|
test "the rules of a cause are counted over all that hear it, and a record causes none" {
  let step = star_step(At(OwnRow), [])
  let on : SourcePlan = Enters(entity="Star", column="state", state="Lit")
  let program = {
    ..Program::empty(),
    audits: ["Trace"],
    wires: [
      { on, steps: [{ ..step, name: "a", }], after: [], },
      { on: Born("Star"), steps: [{ ..step, name: "b", }], after: [], },
      { on, steps: [{ ..step, name: "c", }], after: [], },
    ],
  }
  let lit : NodePlan = {
    entity: "Star",
    happens: Enters(column="state", state="Lit"),
    from: Some(step.from(node=0, step=0, branch=Arm(0), effect=0)),
  }
  let names = (node : NodePlan) => {
    program.caused_by(Due("dusk"), node).map(s => s.name)
  }
  debug_inspect(names(lit), content="[\"a\", \"c\"]")
  debug_inspect(names({ ..lit, happens: Born, }), content="[\"b\"]")
  debug_inspect(names({ ..lit, happens: Changed(["state"]), }), content="[]")
  debug_inspect(
    names({ ..lit, from: program.recorded("Trace"), }),
    content="[]",
  )
  assert_true(program.recorded("Star") is None)
}
