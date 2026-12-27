///|
/// The ids a line of the plan comes to, for these rows of its node; where one is only foretold, its
/// name. What cannot be told is an error; whoever only guesses passes over it.
fn Work::reach(
  self : Work,
  line : Int32,
  stands : Array[Stand],
  hint : Bool,
) -> Array[String] raise @eval.Short {
  let lock = self.root.rows[line]
  let out : Array[String] = []
  let cells_of = (node : Int32, stand : Stand, cells, eyes) => {
    let unsure = self.unsure_at(node, stand)
    self.cells_told(lock.entity, cells, eyes, unsure, guess=true)
  }
  // One that fails does not keep the others from being found, and from being read.
  let each = (f : (Stand, Eyes) -> Unit raise @eval.Short) => {
    let mut bad : @eval.Short? = None
    for stand in stands {
      f(stand, self.eyes(event=stand.event, was?=stand.was, hint=true)) catch {
        error => if !(error is Wrong(_)) || !hint { bad = Some(error) }
      }
    }
    if bad is Some(bad) {
      raise bad
    }
  }
  match lock.reach {
    Layer(n) =>
      if self.by is Some(by) && by.layers.get(n) is Some(layer) {
        out.push(layer.id)
      }
    Item(name) =>
      if self.start is Given(_, _, cells) {
        ids_in(
          One(cells),
          name.split(".").map(x => x.to_owned()).to_array(),
          out,
        )
      }
    Cause => out.push(self.start.id())
    Told(node~, ast) =>
      each((stand, eyes) => {
        let unsure = self.unsure_at(node, stand)
        for id in unsure.tell(ast, eyes, x => @eval.value(x, eyes)).values {
          ids_in(id, [], out)
        }
      })
    Keyed(node~, key~, cells) =>
      each((stand, eyes) => {
        each_as_far(cells_of(node, stand, cells, eyes), of => {
          out.append(self.keyed_now(lock.entity, key, of))
        })
      })
    KeyedAs(line~, key~, pairs) =>
      each_as_far(self.keys_as(line, pairs, stands, hint), of => {
        out.append(self.keyed_now(lock.entity, key, of))
      })
    Along(line~, hop) => {
      let entity = self.root.rows[line].entity
      if self.root.rows[line].reach is Hosts(node~, rule~) &&
        self.run.engine.index.steps.get(rule) is Some(step) {
        each((stand, _) => {
          for host in self.hosts(node, step, stand).0 {
            if host.row is Given(_, _, cells) && cells.get(hop.via) is Some(id) {
              ids_in(id, [], out)
            }
          }
        })
      }
      let mut bad : @eval.Short? = None
      for id in self.reach(line, stands, hint) {
        let eyes = self.eyes(hint=true)
        try {
          if eyes.there({ entity, id, }) {
            ids_in(eyes.read(eyes.row({ entity, id, }), hop.via), [], out)
          }
        } catch {
          error => if !(error is Wrong(_)) || !hint { bad = Some(error) }
        }
      }
      if bad is Some(bad) {
        raise bad
      }
    }
    Through(line~, hop) => {
      let mut bad : @eval.Short? = None
      let eyes = self.eyes(hint=true)
      each_as_far(self.chosen_from(line, each), at => {
        ids_in(eyes.read(at, hop.via), [], out)
      }) catch {
        error => if !(error is Wrong(_)) || !hint { bad = Some(error) }
      }
      if bad is Some(bad) {
        raise bad
      }
    }
    Within(line~, column) => {
      let mut bad : @eval.Short? = None
      for of in self.reach(line, stands, hint) {
        if is_foretold(of) {
          continue
        }
        out.append(self.store.children({ entity: lock.entity, column, of, })) catch {
          error => bad = Some(error)
        }
      }
      if bad is Some(bad) {
        raise bad
      }
    }
    Received => ()
    Tied(item) =>
      for row in self.tied.get(item).unwrap_or([]) {
        if row.entity == lock.entity {
          out.push(row.id)
        }
      }
    Read(n) => out.append(self.asked(n, false))
    ReadAnchor(n) => out.append(self.asked(n, true))
    Row(node=_) =>
      for stand in stands {
        let id = stand.event.id()
        if !(stand.event is Given(_, _, _)) || is_foretold(id) {
          out.push(id)
        }
      }
    Hosts(node~, rule~) => {
      guard self.run.engine.index.steps.get(rule) is Some(step) else {
        raise Wrong("there is no rule \{rule}")
      }
      each((stand, _) => {
        for host in self.hosts(node, step, stand).0 {
          if host.row is Row(_) || is_foretold(host.row.id()) {
            out.push(host.row.id())
          }
        }
      })
    }
  }
  out
}

///|
/// The rows a line with a condition was chosen from, those it goes by more than themselves for.
fn Work::chosen_from(
  self : Work,
  line : Int32,
  each : ((Stand, Eyes) -> Unit raise @eval.Short) -> Unit raise @eval.Short,
) -> Array[At] raise @eval.Short {
  let entity = self.root.rows[line].entity
  match self.root.rows[line].reach {
    Read(n) =>
      match self.chosen.get(n) {
        Some(ids) => ids.keys().map(id => At::Row({ entity, id, })).collect()
        None => []
      }
    Hosts(node~, rule~) => {
      guard self.run.engine.index.steps.get(rule) is Some(step) else {
        raise Wrong("there is no rule \{rule}")
      }
      let out = []
      each((stand, _) => out.append(self.hosts(node, step, stand).2))
      out
    }
    _ => raise Wrong("line \{line} chooses from no rows")
  }
}

///|
fn Work::asked(self : Work, read : Int32, anchor : Bool) -> Array[String] {
  match self.read.get((read, anchor)) {
    Some(ids) => ids.keys().collect()
    None => []
  }
}

///|
/// The ids that stand in a value, or in the item of it with this name.
fn ids_in(
  value : @plan.Value,
  names : Array[String],
  out : Array[String],
) -> Unit {
  match (value, names) {
    (Many(values), _) => values.each(v => ids_in(v, names, out))
    (One(cells), [name, .. rest]) =>
      if cells.get(name) is Some(value) {
        ids_in(value, rest.to_owned(), out)
      }
    // What a column is to become.
    (One(cells), []) =>
      if cells.get("to") is Some(value) {
        ids_in(value, [], out)
      }
    (Text(id), []) => out.push(id)
    _ => ()
  }
}

///|
/// The name of the key a line speaks of, for each of these rows. A row that keeps its key neither
/// gains nor gives up any.
fn Work::keys_at(
  self : Work,
  line : @plan.KeyLockPlan,
  stands : Array[Stand],
  hint : Bool,
) -> Array[String] raise @eval.Short {
  if line.key is As(entity~, key~, line~, pairs) {
    let plan = self.store.key_plan(entity, key)
    return self
      .keys_as(line, pairs, stands, hint)
      .filter_map(of => @names.key_lock(entity, key, plan, of))
  }
  // A key a decision asks for is known when it asks: see `one_by`.
  guard line.key is Of(entity~, key~, cells) && !(line.when is Rehearsed) else {
    return []
  }
  let plan = self.store.key_plan(entity, key)
  let out = []
  let mut bad : @eval.Short? = None
  for stand in stands {
    let eyes = self.eyes(event=stand.event, was?=stand.was, hint=true)
    try {
      if line.why is (Gained | GivenUp) &&
        stand.was is Some(was) &&
        cells_of(stand.event) is Some(now) &&
        cells_of(was) is Some(was) &&
        now != was &&
        plan.holds_in(now) == plan.holds_in(was) &&
        @names.key_lock(entity, key, plan, now) ==
        @names.key_lock(entity, key, plan, was) {
        continue
      }
      let unsure = self.unsure_at(line.node, stand)
      for of in self.cells_told(entity, cells, eyes, unsure, guess=true) {
        // Nobody else has a key in which a row stands that is still to be born.
        if !self.leads_to_foretold(entity, of) &&
          @names.key_lock(entity, key, plan, of) is Some(name) {
          out.push(name)
        }
      }
    } catch {
      error => if !(error is Wrong(_)) || !hint { bad = Some(error) }
    }
  }
  if bad is Some(bad) {
    raise bad
  }
  out
}

///|
/// What the rows had by this line have in these columns, each named as in the key: see `Reach::KeyedAs`.
fn Work::keys_as(
  self : Work,
  line : Int32,
  pairs : Array[(String, String)],
  stands : Array[Stand],
  hint : Bool,
) -> Array[@plan.Cells] raise @eval.Short {
  let entity = self.root.rows[line].entity
  let out = []
  let mut bad : @eval.Short? = None
  for id in self.reach(line, stands, hint) {
    let row = self.store.get({ entity, id, }) catch {
      error => {
        bad = Some(error)
        continue
      }
    }
    guard row is Some(row) else { continue }
    let of : @plan.Cells = Map([])
    for pair in pairs {
      of[pair.1] = row.cells.get(pair.0).unwrap_or(Null)
    }
    if !out.contains(of) {
      out.push(of)
    }
  }
  if bad is Some(bad) {
    raise bad
  }
  out
}

///|
/// The rows there are that have this key now.
fn Work::keyed_now(
  self : Work,
  entity : String,
  key : Int32,
  of : @plan.Cells,
) -> Array[String] raise @eval.Short {
  if self.leads_to_foretold(entity, of) {
    []
  } else {
    self.store.with_key(entity, key, of)
  }
}

///|
/// Whether one of these columns points at a row that is only foretold.
fn Work::leads_to_foretold(
  self : Work,
  entity : String,
  cells : @plan.Cells,
) -> Bool {
  guard self.program().entity(entity) is Some(plan) else { return false }
  cells
  .iter()
  .any(cell => {
    cell.1 is Text(id) &&
    is_foretold(id) &&
    plan.column(cell.0) is Some(column) &&
    column.ty.points_to() is Some(_)
  })
}

///|
fn cells_of(at : At) -> @plan.Cells? {
  match at {
    Kept(_, cells) | Given(_, _, cells) => Some(cells)
    Caused(_, cells) => Some(cells)
    Row(_) => None
  }
}

///|
/// Adds the row to what is wanted, unless it is held so strongly already, or a test wants it left
/// out here.
fn Work::want(
  self : Work,
  wanted : @hold.Wanted,
  row : @plan.RowKey,
  strength : @plan.Strength,
  spot : @plan.Spot,
) -> Unit {
  guard !self.made.contains(row) && !self.left_out(spot) else { return }
  // It was made here because the first of its group has come, and that one's key is held: nobody else makes it.
  if self.run.engine.index.facts.projects.contains(row.entity) &&
    self.store.base.get(row) is Some(None) &&
    self.store.now.get(row) is Some(Some(_)) {
    return
  }
  if self.dry is None {
    let held = self.run.held
    if self.run.engine.env.in_test {
      self.when_told_of(row, spot)
    }
    if held.row(row) is Some(has) && has.at_least(strength) {
      return
    }
    // It was looked for and not there. If it has come since, it has to be taken after all.
    if held.missed(row) && !(self.store.base.get(row) is Some(Some(_))) {
      return
    }
  }
  wanted.row(row, strength, spot)
}

///|
/// Notes the rows a line tells of only when a rule has its turn, though another line has had them held from
/// the start. Those that are held by then for the first time are noted by `hold_late`.
fn Work::when_told_of(
  self : Work,
  row : @plan.RowKey,
  spot : @plan.Spot,
) -> Unit {
  guard !self.told_of.contains((row, spot)) else { return }
  self.told_of[(row, spot)] = ()
  if self.settled && self.run.held.row(row) is Some(_) {
    self.run.engine.note(
      "told of late: the row \{row.entity} \{row.id} by \{at_line(spot)}",
    )
  }
}

///|
fn Work::want_key(
  self : Work,
  wanted : @hold.Wanted,
  name : String,
  spot : @plan.Spot,
) -> Unit {
  guard !self.left_out(spot) else { return }
  guard self.dry is Some(_) || !self.run.held.key(name) else { return }
  wanted.key(name, spot)
}

///|
fn Work::left_out(self : Work, spot : @plan.Spot) -> Bool {
  match self.run.engine.env.probe {
    Some(probe) => (probe.leaves_out)(spot)
    None => false
  }
}

///|
/// The rule whose hosts a line starts from, where it starts from any.
fn Work::rule_of(self : Work, line : Int32) -> String? {
  for at = line {
    match self.root.rows[at].reach {
      Hosts(rule~, ..) => break Some(rule)
      Along(line~, _)
      | Through(line~, _)
      | Within(line~, _)
      | KeyedAs(line~, key=_, _) => continue line
      _ => break None
    }
  }
}

///|
/// Whether a line speaks of the row a rule is about, or of one walked to from there.
fn Work::is_of_rules(self : Work, line : Int32) -> Bool {
  for at = line {
    let lock = self.root.rows[at]
    if lock.why is (Host | HostAsked | FoundByKey | Sweep) {
      break true
    }
    match lock.reach {
      Along(line~, _)
      | Through(line~, _)
      | Within(line~, _)
      | KeyedAs(line~, key=_, _) => continue line
      _ => break false
    }
  }
}

///|
/// Everything the lines say of these rows that is not held yet. `stands` has the rows of each node.
/// `rule`: it is the turn of this one, and which rows another is about, or by which key it looks for them, is not
/// to be told from what this one finds. `now_only`: without what only the rules need that this causes. `born`: this
/// row is only now being made, so nobody else has it, and it is not looked for.
fn Work::collect(
  self : Work,
  stands : (Int32) -> Array[Stand],
  hint~ : Bool,
  only? : Int32,
  rule? : String,
  now_only~ : Bool = false,
  born? : @plan.RowKey,
) -> @hold.Wanted raise @eval.Short {
  let wanted = @hold.Wanted::new()
  let mut bad : @eval.Short? = None
  let here = (node : Int32?) => {
    match (node, only) {
      (_, None) => true
      (Some(node), Some(only)) => node == only
      (None, Some(only)) => only == on_reads
    }
  }
  for i, lock in self.root.rows {
    let node = self.root.node_of(i)
    guard here(node) else { continue }
    if rule is Some(rule) && self.rule_of(i) is Some(other) && other != rule {
      continue
    }
    if now_only && self.is_of_rules(i) {
      continue
    }
    let rows = match node {
      Some(node) => stands(node)
      None => []
    }
    let ids = self.reach(i, rows, hint) catch {
      error => {
        if !hint || !(error is Wrong(_)) {
          bad = Some(error)
        }
        continue
      }
    }
    for id in ids {
      if is_foretold(id) || born == Some({ entity: lock.entity, id, }) {
        continue
      }
      self.want(
        wanted,
        { entity: lock.entity, id, },
        lock.strength,
        Row(self.root.root, i),
      )
    }
  }
  for i, line in self.root.keys {
    guard here(Some(line.node)) && !(now_only && line.why is LookedFor) else {
      continue
    }
    if rule is Some(rule) && line.why is LookedFor && line.at != rule {
      continue
    }
    let names = self.keys_at(line, stands(line.node), hint) catch {
      error => {
        if !hint || !(error is Wrong(_)) {
          bad = Some(error)
        }
        continue
      }
    }
    for name in names {
      self.want_key(wanted, name, Key(self.root.root, i))
    }
  }
  if bad is Some(bad) {
    raise bad
  }
  wanted
}

///|
/// So many times it may turn out, once all is held, that more is needed.
let most_rounds : Int32 = 20

///|
/// Holds all that can be told from the start, in one go, and reads it again. This is the one place
/// where what was read before the locks is forgotten: from here on every row, set and key is read by
/// a statement that began after the last lock was given. What that brings to light is locked too,
/// and then all is read once more.
async fn Work::settle(self : Work, start : Stand) -> Unit {
  let env = self.run.engine.env
  let mut first = true
  for _ in 0..<most_rounds {
    let wanted = self.guess([(0, start)])
    if first {
      wanted.also(self.run.memory.known)
      first = false
    }
    guard wanted.weight() > 0 else {
      self.settled = true
      tell(env, Held)
      return
    }
    if self.dry is Some(dry) {
      dry.also(wanted)
      self.settled = true
      return
    }
    self.take(wanted)
    self.store.forget()
    for row, stored in self.locked {
      self.store.base[row] = Some(stored)
    }
  }
  raise @run.Stop::Again("there was always more to hold")
}

///|
async fn Work::take(self : Work, wanted : @hold.Wanted) -> Unit {
  let tables = self.store.tables
  @hold.take(
    self.run.engine.env,
    self.run.held,
    wanted,
    columns=entity => tables.columns(entity, "t"),
    got=(entity, row) => {
      let stored = tables.read(entity, row)
      self.locked[stored.key] = stored
    },
  )
}

///|
/// Everything that can be told from these, each at its node, and is not held yet.
async fn Work::guess(self : Work, from : Array[(Int32, Stand)]) -> @hold.Wanted {
  self.ask(() => {
    let stands = self.foreseen(from)
    let wanted = self.collect(node => stands[node], hint=true)
    if !self.store.lacks.is_empty() {
      raise @eval.Short::NotRead(Host, [])
    }
    wanted
  })
}

///|
/// A layer begins, and by now more can be told of what follows than at the start: what is not held of that
/// is taken all at once, whichever of these has caused it. Row by row it would take a statement for each, and
/// they would be taken in no order.
async fn Work::hold_ahead(self : Work, events : Array[Happened]) -> Unit {
  guard !(self.root.root is Seed) && !self.once_more() else { return }
  let from = events.map(event => (event.node, event.stand(self)))
  for _ in 0..<most_rounds {
    let wanted = {
      self.quiet += 1
      self.ledger.mute += 1
      defer {
        self.quiet -= 1
        self.ledger.mute -= 1
      }
      self.guess(from)
    }
    guard wanted.weight() > 0 else { return }
    self.hold_late(wanted)
    guard self.dry is None else { return }
  }
}

///|
/// Holds what the lines say of a row that has just come about, or of one a rule is now to be done
/// for, `rule`. It was foreseen as a rule, and is held; what was not is taken now. Among the lines are
/// those of other rules, which may go by a row that is gone by now, and those of arms that are not
/// taken; so what cannot be told is passed over. Where the rule needs it itself, the rule will say so.
/// Within a layer the rules that a new row causes are not done yet: what those need is held when the next
/// one begins, for all of them at once.
async fn Work::hold_for(
  self : Work,
  node : Int32,
  stand : Stand,
  rule? : String,
  born? : @plan.RowKey,
) -> Unit {
  if self.root.root is Seed {
    return self.hold_keys(stand)
  }
  if self.once_more() {
    return
  }
  // What another may do that is not told of this one's turn is done, or comes after it.
  let on = match rule {
    Some(rule) => self.since_then(node, rule)
    None => self
  }
  let wanted = on.ask(() => {
    on.collect(
      _ => [stand],
      hint=true,
      only=node,
      rule?,
      now_only=rule is None && self.ops is Some(_),
      born?,
    )
  })
  self.same_moment(on)
  self.hold_late(wanted)
}

///|
/// Holds what was not foreseen at the start. In a test each of these is noted: there are few reasons for which
/// that is right.
async fn Work::hold_late(self : Work, wanted : @hold.Wanted) -> Unit {
  let before = self.run.held.taken().length()
  self.hold(wanted)
  guard self.run.engine.env.in_test else { return }
  for one in self.run.held.taken()[before:] {
    let what = match one {
      Row(row, _, spots) =>
        "the row \{row.entity} \{row.id} by \{spots.map(at_line).join(", ")}"
      Key(name, _) => "the key \{name}"
    }
    self.run.engine.note("held late: \{what}")
  }
}

///|
/// The line of what a dispatch holds, in words a test finds it by again.
fn at_line(spot : @plan.Spot) -> String {
  match spot {
    Row(root, i) => "line \{i} of \{@debug.to_string(root)}"
    _ => "no line"
  }
}

///|
async fn Work::hold(self : Work, wanted : @hold.Wanted) -> Unit {
  guard wanted.weight() > 0 else { return }
  if self.dry is Some(dry) {
    dry.also(wanted)
    return
  }
  let before = self.run.held.taken().length()
  self.take(wanted)
  guard self.tx().dialect() is Postgres else { return }
  self.make_sure(self.run.held.taken()[before:].to_owned())
  self.take_now()
}

///|
/// What was read before these were held has to be the same now.
async fn Work::make_sure(self : Work, taken : Array[@hold.Taken]) -> Unit {
  let store = self.store
  let fresh = { ..Store::new(store.tables, store.program), alike: store.alike, }
  let again = (of : String) => {
    for set, _ in store.sets {
      if set.of == of {
        fresh.lacks.sets[set] = ()
      }
    }
    for at, first in store.firsts {
      if at.1 == of {
        fresh.lacks.firsts[at] = first.0
      }
    }
  }
  for one in taken {
    match one {
      Row(row, _, _) => {
        if self.store.base.contains(row) {
          match self.locked.get(row) {
            Some(stored) => fresh.base[row] = Some(stored)
            None => fresh.lacks.rows[row] = ()
          }
        }
        again(row.id)
      }
      Key(name, _) => {
        if store.asked_keys.get(name) is Some(key) {
          fresh.lacks.keys[name] = key
        }
        again(name)
      }
    }
  }
  if !fresh.lacks.is_empty() {
    fresh.fetch(self.tx())
  }
  let mut same = true
  for row, now in fresh.base {
    if self.store.base.get(row) is Some(then) && then != now {
      same = false
    }
  }
  for set, ids in fresh.sets {
    same = same && self.store.sets.get(set) == Some(ids)
  }
  for at, first in fresh.firsts {
    same = same && self.store.firsts.get(at) == Some(first)
  }
  for name, ids in fresh.keyed {
    same = same && self.store.keyed.get(name) == Some(ids)
  }
  guard same else {
    raise Anew("what was read before it was held has changed since")
  }
}

///|
/// A row a test puts there has no plan: its keys are held, whatever they are, and each row above it
/// when a total of that one changes.
async fn Work::hold_keys(self : Work, stand : Stand) -> Unit {
  guard stand.event is Kept(key, cells) &&
    self.program().limits_of(key.entity) is Some(limits) else {
    return
  }
  let wanted = @hold.Wanted::new()
  for i, plan in limits.keys {
    if @names.key_lock(key.entity, i, plan, cells) is Some(name) {
      self.want_key(wanted, name, Key(Seed, i))
    }
  }
  self.hold(wanted)
}
