// What an expression of a rule will come to when the rule has its turn, as far as that can be told
// before anything is done. Which rows are held hangs on it, so what may have changed by then is never
// taken for what it is now: where it is one or the other, both are held.

///|
/// What may have changed by the turn of a rule.
priv struct Unsure {
  /// The entity of the row the rule is about.
  entity : String
  /// What those may change that have their turn before it.
  changes : @plan.Changes
  /// What is foretold to be written by then into the row it is about.
  host : Turning
  /// The same of the row that causes it, where it is not what the row is taken to have.
  event : Turning
}

///|
fn Unsure::is_in(self : Unsure, ast : @plan.Ast) -> Bool {
  self.changes.turn(ast, self.entity, own=false, event=false) ||
  asks_turned(ast, self.entity, self.host) ||
  asks_turned(ast, "", self.event, of_event=true)
}

///|
/// What an expression may come to.
priv struct Told {
  values : Array[@plan.Value]
  /// With `false` it may come to something else as well.
  sure : Bool
}

///|
/// `value` takes it as it is now.
fn Unsure::tell(
  self : Unsure,
  ast : @plan.Ast,
  eyes : Eyes,
  value : (@plan.Ast) -> @plan.Value raise @eval.Short,
) -> Told raise @eval.Short {
  match ast {
    Apply(If, [cond, yes, no]) if !self.is_in(cond) =>
      self.tell(if @eval.holds(cond, eyes) { yes } else { no }, eyes, value)
    Apply(If, [_, yes, no]) => {
      let values = []
      let mut sure = true
      let mut bad : @eval.Short? = None
      for one in [yes, no] {
        try {
          let told = self.tell(one, eyes, value)
          sure = sure && told.sure
          for v in told.values {
            if !values.contains(v) {
              values.push(v)
            }
          }
        } catch {
          Wrong(_) => sure = false
          error => bad = Some(error)
        }
      }
      if bad is Some(bad) {
        raise bad
      }
      { values, sure, }
    }
    _ => { values: [value(ast)], sure: !self.is_in(ast), }
  }
}

///|
/// What these columns may come to be together: more than one of them where a reference or a state is one
/// or the other. What cannot be told is left out; with `guess` it is taken as it is now.
fn Work::cells_told(
  self : Work,
  entity : String,
  cells : Array[@plan.CellPlan],
  eyes : Eyes,
  unsure : Unsure,
  guess~ : Bool,
) -> Array[@plan.Cells] raise @eval.Short {
  let mut out : Array[@plan.Cells] = [Map([])]
  for cell in cells {
    guard self.program().entity(entity) is Some(plan) &&
      plan.column(cell.column) is Some(column) else {
      raise Wrong("\{entity} has no column \{cell.column}")
    }
    let told = unsure.tell(cell.value, eyes, ast => {
      @eval.value_for(ast, column.ty, eyes)
    }) catch {
      error => if guess { raise error } else { continue }
    }
    let leads = column.ty.points_to() is Some(_) || column.how is State(_)
    guard guess || leads || (told.sure && told.values.length() == 1) else {
      continue
    }
    guard told.values is [_, ..] else {
      if guess {
        raise Wrong("it cannot be told what \{entity}.\{cell.column} will be")
      }
      continue
    }
    let more = []
    for row in out {
      for value in told.values {
        let row = row.copy()
        row[cell.column] = value
        more.push(row)
      }
    }
    out = more
  }
  out
}

///|
/// Whether it is told for certain what these columns come to be, be it one value or one of several.
fn Work::is_told(
  self : Work,
  entity : String,
  cells : Array[@plan.CellPlan],
  eyes : Eyes,
  unsure : Unsure,
) -> Bool raise @eval.Short {
  for cell in cells {
    guard self.program().entity(entity) is Some(plan) &&
      plan.column(cell.column) is Some(column) else {
      raise Wrong("\{entity} has no column \{cell.column}")
    }
    let told = unsure.tell(cell.value, eyes, ast => {
      @eval.value_for(ast, column.ty, eyes)
    })
    if !told.sure {
      return false
    }
  }
  true
}

///|
/// What may have changed when this rule has its turn, that is caused by the node.
fn Work::unsure_for(
  self : Work,
  node : Int32,
  step : @plan.StepPlan,
  stand : Stand,
  host? : At,
) -> Unsure {
  {
    entity: step.entity,
    changes: self.firm_for(node, step).changes,
    host: host.map_or(Map([]), at => self.turning_of(node, step, stand, at)),
    event: other_than(
      self.turning_of(node, step, stand, stand.event),
      stand.event,
    ),
  }
}

///|
/// What may have changed when any of the rules has its turn that the node causes.
fn Work::unsure_at(self : Work, node : Int32, stand : Stand) -> Unsure {
  let layer = self.root.layer_of(node)
  {
    entity: "",
    changes: self.firm_at(node).changes,
    host: Map([]),
    event: other_than(
      self.turning_by(stand.event, t => t.layer <= layer),
      stand.event,
    ),
  }
}

///|
/// Those of the columns that may come to be something else than the row is taken to have.
fn other_than(turning : Turning, at : At) -> Turning {
  guard at is (Kept(_, cells) | Caused(_, cells) | Given(_, _, cells)) else {
    return turning
  }
  let out : Turning = Map([])
  for column, all in turning {
    if all.iter().any(t => t.value is None || t.value != cells.get(column)) {
      out[column] = all
    }
  }
  out
}
