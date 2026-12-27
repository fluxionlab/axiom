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
/// Before it has its turn come all rules of the layers before its own. Of its own layer, where it is said when it comes,
/// those come of which that is said too, unless they come after it: where both stand at one place it is what they go by
/// that tells which is first, and that is not known here. And in any case the rule itself comes
/// before it, for the row before this one, or for another cause and the same set. Only what the dispatch
/// begins with is one cause: a rule that is about one row has one turn then, and does nothing before it. One
/// that makes its row and goes on with it has made it by then, and has not written anything into it yet.
///
/// Whoever has written a row holds it, and what it is foretold to write is known (`Work::turning`), so here
/// only that counts which stands elsewhere. More may be taken for turned than is: whether somebody counts is
/// asked of his row by itself, though it be the one that is chosen. Then more rows are locked than had to be,
/// and never one less.
///
/// `since`: all is done by now that comes before this rule of this layer. Then it is told of that rule and of what it
/// causes, and of no other.
fn firm(
  program : @plan.Program,
  root : @plan.RootPlan,
  table : @order.Table,
  since? : (Int32, String),
) -> Map[(Int32, String), Firm] {
  // Those that stand at one place with it may have their turn after it.
  let is_done = (at : Int32, by : @plan.StepPlan) => {
    guard since is Some((layer, rule)) else { return false }
    let seats = table.seats(root.root, layer)
    at < layer ||
    (
      at == layer &&
      seats.may_find(rule, by.name) &&
      !seats.may_find(by.name, rule)
    )
  }
  let all = []
  let born = []
  for n, node in root.nodes {
    let layer = root.layer_of(n)
    for step in program.caused_by(root.root, node) {
      if !is_done(layer, step) {
        all.push((n, layer, step))
      }
    }
    // What the decision has handed over is there when the first layer after it begins.
    if node.from is Some({ branch: Decided, .. }) && since is None {
      born.push(node.entity)
    }
  }
  let out = Map([])
  let known : Map[(Int32, String), @plan.Changes] = Map([])
  for one in all {
    let (n, layer, step) = one
    if since is Some(of) && of != (layer, step.name) {
      continue
    }
    let seats = table.seats(root.root, layer)
    let one_turn = n == 0 && step.host is At(_)
    let changes = known.get_or_init((layer, step.name), () => {
      let before = []
      for other in all {
        let (_, at, by) = other
        if at < layer ||
          (
            at == layer &&
            (if by.name == step.name {
              !one_turn
            } else {
              seats.may_find(step.name, by.name)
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
    if since is Some(of) && (layer < of.0 || layer > of.0 + 1) {
      continue
    }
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
  .firm_of(node, step.name)
  .unwrap_or_else(() => {
    where_: [],
    arms: step.arms.map(_ => false),
    changes: self.firm_at(node).changes,
  })
}

///|
/// What may change before any of the rules has its turn that the node causes.
fn Work::firm_at(self : Work, node : Int32) -> Firm {
  self.firm_of(node, "").unwrap()
}

///|
/// `rule`: none, for what the node causes, whichever it is.
fn Work::firm_of(self : Work, node : Int32, rule : String) -> Firm? {
  if self.since is Some((layer, name)) {
    let index = self.run.engine.index
    let now = index.firm_since.get_or_init((self.root.root, layer, name), () => {
      firm(
        self.program(),
        self.root,
        self.run.engine.table,
        since=(layer, name),
      )
    })
    if now.get((node, rule)) is Some(firm) {
      return Some(firm)
    }
  }
  self.firms().get((node, rule))
}

///|
fn Work::firms(self : Work) -> Map[(Int32, String), Firm] {
  self.run.engine.index.firm.get_or_init(self.root.root, () => {
    firm(self.program(), self.root, self.run.engine.table)
  })
}
