// What a value is called, and which row is meant, where only names are known.

///|
using @order {
  type At,
  type Coming,
  type Holding,
  type May,
  type Place,
  type Stand,
  is_any,
}

///|
/// The row that has this key when the layer begins, or the one that will have it. ANY where that hangs on whether one
/// that had it is still there, which is asked then.
fn World::row_with(
  self : World,
  entity : String,
  key : Int32,
  plan : @plan.KeyPlan,
  name : String,
  layer : Int32,
) -> @plan.RowKey {
  guard self.names.get(name) is Some(parts) else {
    return { entity, id: @order.ANY, }
  }
  // One that stands for others is the same whenever there is one: it is called by its key.
  let goes = self.may_have_gone(entity, layer) &&
    !self.program.plain.projects.contains(entity)
  let inside = (id : String) => {
    match plan.while_ {
      None => true
      Some((state, all)) =>
        match self.kid_of.get((id, "\{state}@\{layer}")) {
          Some(k) => {
            let s = self.find(k)
            s.has_prefix("=") && all.contains(s[1:].to_owned())
          }
          None => false
        }
    }
  }
  for id, of in self.rows {
    guard of == entity && self.find(id) == id && inside(id) else { continue }
    let mine = []
    for c in plan.columns {
      let tag = if self.steady(entity, c) { c } else { "\{c}@\{layer}" }
      if self.kid_of.get((id, tag)) is Some(k) {
        mine.push(self.find(k))
      }
    }
    if plan.pair {
      mine.sort()
    }
    if mine == self.found(if plan.pair { "pair " } else { "" }, parts) {
      if goes {
        let it = Stands(id, layer)
        match self.told_of(it) {
          Some(true) => ()
          Some(false) => continue
          None => {
            self.want(it)
            return { entity, id: @order.ANY, }
          }
        }
      }
      return { entity, id, }
    }
  }
  let (id, fresh) = self.term(
    "\{if plan.pair { "pair " } else { "" }}key \{entity}.\{key}\{if plan.while_ is None && !goes { "" } else { "@\{layer}" }}",
    parts,
  )
  let row = self.row(entity, id)
  self.is_one(id)
  if fresh {
    self.has_key(row, plan, parts, layer)
  }
  row
}

///|
/// Whether this dispatch has made the row, where that can be told: one that was there before it begins is not
/// new in any layer of it.
fn World::newborn(self : World, row : @plan.RowKey) -> Bool? {
  if is_any(row.id) {
    return None
  }
  if is_made_now(row.id) {
    return Some(true)
  }
  let at = self.find(row.id)
  match (self.born.get(at), self.latest.get(at)) {
    (Some(layer), _) => Some(layer >= 0)
    (None, Some(last)) if last < 0 => Some(false)
    _ => None
  }
}

///|
let nothing_so : @plan.Cells = Map([])

///|
/// The value as the layer has found it: what is worked out from the same comes to the same.
fn World::eval(
  self : World,
  ast : @plan.Ast,
  layer : Int32,
  stand : Stand,
  host : @plan.RowKey?,
  so~ : @plan.Cells = nothing_so,
) -> @plan.Value {
  let along = (start : @plan.RowKey, hops : Array[@plan.Hop], column : String) => {
    self.along(start, hops, column, layer)
  }
  match ast {
    Lit(v) => value_of(v).unwrap_or(Text("?lit \{to_text(ast)}"))
    IdOf(Host | Line | After) =>
      Text(host.map(h => self.find(h.id)).unwrap_or(@order.ANY))
    IdOf(Event | Was) => Text(self.find(stand.event.id()))
    MineId =>
      match self.me {
        [first, ..] => Text(self.find(first.2))
        [] => Text("?me")
      }
    Mine(path) =>
      match self.me.iter().find_first(l => l.0 == path.from) {
        Some(l) =>
          along({ entity: l.0, id: self.find(l.2), }, path.hops, path.column)
        None => Text("?me \{path.text()}")
      }
    Cell(Host | Line, { hops: [], column, .. }) if so.get(column) is Some(v) =>
      v
    Cell(Host | Line, { hops: [hop, .. rest], column, .. }) if so.get(hop.via)
      is Some(v) =>
      match v {
        Text(id) => along(self.row(hop.to, id), rest.to_owned(), column)
        v => v
      }
    Cell(row, path) => {
      let start = match row {
        Host | Line | After => host
        Event | Was =>
          match stand.event {
            Row(key) | Caused(key, _) | Kept(key, _) => Some(key)
            Given(_, _, cells) =>
              match path.hops {
                [] =>
                  return cells
                    .get(path.column)
                    .map(v => self.value(self.name(v)))
                    .unwrap_or(Text("?in \{path.column}"))
                [hop, .. rest] =>
                  match cells.get(hop.via) {
                    Some(Text(id)) =>
                      return along(
                        self.row(hop.to, id),
                        rest.to_owned(),
                        path.column,
                      )
                    _ => None
                  }
              }
          }
        Beside(_) => None
      }
      match start {
        Some(row) => along(row, path.hops, path.column)
        None => Text(@order.ANY)
      }
    }
    Apply(op, of) => {
      let parts = of.map(p => self.eval(p, layer, stand, host, so~))
      if op is If && parts is [cond, yes, no] {
        if cond is Bool(holds) {
          return if holds { yes } else { no }
        }
        // Either way it comes to the same.
        if yes == no && !(yes is Text(s) && is_any(s)) {
          return yes
        }
      }
      // What is not known comes to something, and two of them need not come to the same.
      if parts.iter().any(v => v is Text(s) && is_any(s)) {
        return Text(@order.ANY)
      }
      if !of.iter().any(p => @eval.scale(p) is Some(_)) &&
        worked_out(op, parts) is Some(value) {
        return value
      }
      self.value(self.term(head(ast), parts.map(v => self.name(v))).0)
    }
    Now | EvenLate(_) | Received | Setting(_, _) | Answer(_, _) | Claim(_, _) =>
      self.value(self.term(head(ast), []).0)
    // It hangs on more than the names of its parts tell: on which row it is said of, on the layer, on the
    // rows of a set. So it is not said to be the same as anything, nor to be another.
    IdOf(Beside(_))
    | Held(_)
    | IsLive(_, _)
    | Newborn(_)
    | HowMany(_)
    | Arg(_, _)
    | IfGiven(_, _)
    | Beside(_) => Text(@order.ANY)
  }
}

///|
/// Of values that are known the value is known: `1 + 1` is 2, and no key with 2 in it is the one with 1.
fn worked_out(op : @plan.Op, parts : Array[@plan.Value]) -> @plan.Value? {
  let all = []
  for v in parts {
    match v {
      Int(n) => all.push(@plan.Ast::Lit(Int(n)))
      Bool(b) => all.push(Lit(Bool(b)))
      Text(s) if !s.has_prefix("?") && !is_any(s) => all.push(Lit(Text(s)))
      _ => return None
    }
  }
  match (@eval.value(Apply(op, all), Nowhere::{ }) catch { _ => Null }) {
    Int(n) => Some(Int(n))
    Bool(b) => Some(Bool(b))
    _ => None
  }
}

///|
/// Where there is nothing to look at.
priv struct Nowhere {}

///|
let nowhere : @eval.Short = Wrong("only what is known without looking")

///|
impl @eval.View for Nowhere with fn id(_, _) {
  raise nowhere
}

///|
impl @eval.View for Nowhere with fn cell(_, _, _) {
  raise nowhere
}

///|
impl @eval.View for Nowhere with fn my_id(_) {
  raise nowhere
}

///|
impl @eval.View for Nowhere with fn mine(_, _) {
  raise nowhere
}

///|
impl @eval.View for Nowhere with fn claim(_, _) {
  raise nowhere
}

///|
impl @eval.View for Nowhere with fn is_live(_, _, _) {
  raise nowhere
}

///|
impl @eval.View for Nowhere with fn now(_) {
  raise nowhere
}

///|
impl @eval.View for Nowhere with fn digest(_, _, _) {
  raise nowhere
}

///|
impl @eval.View for Nowhere with fn received(_) {
  raise nowhere
}

///|
impl @eval.View for Nowhere with fn setting(_, _) {
  raise nowhere
}

///|
impl @eval.View for Nowhere with fn answer(_, _) {
  raise nowhere
}

///|
impl @eval.View for Nowhere with fn newborn(_, _) {
  raise nowhere
}

///|
impl @eval.View for Nowhere with fn how_many(_, _) {
  raise nowhere
}

///|
fn World::along(
  self : World,
  start : @plan.RowKey,
  hops : Array[@plan.Hop],
  column : String,
  layer : Int32,
) -> @plan.Value {
  let mut at = start
  for hop in hops {
    match self.cell(at, hop.via, layer) {
      Text(id) => at = self.row(hop.to, id)
      v => return v
    }
  }
  if self.program.plain.derived.get((at.entity, column))
    is Some({ formula: Lookup(path), .. }) {
    return self.along(at, path.hops, path.column, layer)
  }
  self.cell(at, column, layer)
}

///|
fn to_text(ast : @plan.Ast) -> String {
  @debug.to_string(ast)
}

///|
/// What is done with the parts.
fn head(ast : @plan.Ast) -> String {
  match ast {
    Apply(op, _) => @debug.to_string(op)
    Now => "now"
    Received => "received"
    EvenLate(_) => "now"
    Setting(name, _) => "setting \{name}"
    Answer(name, _) => "answer \{name}"
    Claim(name, _) => "claim \{name}"
    _ => to_text(ast)
  }
}

///|
/// One of those of a set as the layer finds it.
fn World::item(
  self : World,
  name : String,
  each : @plan.EachPlan,
  entity : String,
  anchor : String,
  layer : Int32,
) -> @plan.RowKey {
  let name = self.short("?item \{name}")
  let row = self.row(entity, name)
  self.let_(row, each.within, layer, Text(anchor))
  let last = if each.with_new == Some(false) { -1 } else { layer - 1 }
  let at = self.find(name)
  match self.latest.get(at) {
    Some(x) if x <= last => ()
    _ => self.latest[at] = last
  }
  self.is_there(row, layer)
  { entity, id: self.find(name), }
}
