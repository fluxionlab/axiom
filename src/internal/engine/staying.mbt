// Which rows a rule may come to change is asked before anything is done, so that they are held. Then
// only that may keep a row out, or a branch, which nobody turns before the rule has its turn.

///|
/// What is as firm at the turn of a rule as it was when the locks were taken.
priv struct Firm {
  /// Of a set, those parts of what it asks.
  where_ : Array[@plan.Ast]
  /// Of each arm, whether what it asks is.
  arms : Array[Bool]
  /// What those may change that have their turn before it.
  changes : @plan.Changes
}

///|
/// Of every node of what is dispatched, and every rule it causes: what nobody turns before the rule
/// has its turn.
///
/// Before it has its turn come all rules of the layers before its own. Of its own layer, where it says its
/// place, those come that say theirs, unless theirs is the greater: at the same place it is what `by` gives
/// for each cause that tells which is first, and that is not known here. And in any case the rule itself comes
/// before it, for the row before this one, or for another cause and the same set. Only what the dispatch
/// begins with is one cause: a rule that is about one row has one turn then, and does nothing before it. One
/// that makes its row and goes on with it has made it by then, and has not written anything into it yet.
///
/// Whoever has written a row holds it, and what it is foretold to write is known (`Work::turning`), so here
/// only that counts which stands elsewhere. More may be taken for turned than is: whether somebody counts is
/// asked of his row by itself, though it be the one that is chosen. Then more rows are locked than had to be,
/// and never one less.
fn firm(
  program : @plan.Program,
  root : @plan.RootPlan,
) -> Map[(Int32, String), Firm] {
  let all = []
  let born = []
  for n, node in root.nodes {
    let layer = root.layer_of(n)
    for step in program.caused_by(root.root, node) {
      all.push((n, layer, step))
    }
    if node.from is Some({ branch: Decided, .. }) {
      born.push(node.entity)
    }
  }
  let out = Map([])
  // Most have nobody beside them who goes before.
  let known : Map[(Int32, Int32?, String), @plan.Changes] = Map([])
  for one in all {
    let (n, layer, step) = one
    let place = step.line.map(l => l.place)
    let one_turn = n == 0 && step.host is At(_)
    let changes = known.get_or_init((layer, place, step.name), () => {
      let before = []
      for other in all {
        let (_, at, by) = other
        if at < layer ||
          (
            at == layer &&
            (if by.name == step.name {
              !one_turn
            } else {
              (by.line, place) is (Some(line), Some(place)) &&
              line.place <= place
            })
          ) {
          before.push(by)
        }
      }
      let born = if layer > 0 { born.copy() } else { [] }
      if one_turn && step.host is At(OrBorn(_, ..)) {
        born.push(step.entity)
      }
      @plan.Changes::by(program, before, born)
    })
    let stays = (ast : @plan.Ast) => !changes.turn(ast, step.entity, own=false)
    out[(n, step.name)] = {
      where_: match step.host {
        Each(each) => parts(each.where_).filter(stays)
        At(_) => []
      },
      arms: step.arms.map(arm => {
        match arm.if_ {
          When(cond) => stays(cond)
          Always | Otherwise | Judged(_, _, _, ..) => true
        }
      }),
      changes,
    }
  }
  // Before any rule of a node, and for the last of them, are all of the layers up to its own.
  for n, _ in root.nodes {
    let layer = root.layer_of(n)
    let before = all.filter(one => one.1 <= layer).map(one => one.2)
    out[(n, "")] = {
      where_: [],
      arms: [],
      changes: @plan.Changes::by(program, before, born),
    }
  }
  out
}

///|
/// In which layer the rules are done that this node causes, the first being 0.
fn @plan.RootPlan::layer_of(self : @plan.RootPlan, node : Int32) -> Int32 {
  for n = node, layer = 0 {
    match self.nodes[n].from {
      None => break layer
      Some({ branch: Decided, .. }) => break layer + 1
      Some(from) => continue from.node, layer + 1
    }
  }
}

///|
/// What is firm for this rule when the node causes it.
fn Work::firm_for(self : Work, node : Int32, step : @plan.StepPlan) -> Firm {
  self
  .firms()
  .get((node, step.name))
  .unwrap_or_else(() => {
    where_: [],
    arms: step.arms.map(_ => false),
    changes: self.firm_at(node).changes,
  })
}

///|
/// What may change before any of the rules has its turn that the node causes.
fn Work::firm_at(self : Work, node : Int32) -> Firm {
  self.firms().get((node, "")).unwrap()
}

///|
fn Work::firms(self : Work) -> Map[(Int32, String), Firm] {
  self.run.engine.index.firm.get_or_init(self.root.root, () => {
    firm(self.program(), self.root)
  })
}
