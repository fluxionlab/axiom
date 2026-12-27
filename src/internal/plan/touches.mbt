// What a rule goes by and what it changes, by the columns that are declared. **It is told here and nowhere else**: the
// check that asks which of two rules is first goes by it, and so does the dispatch, which holds against it what each rule
// has really read and written.
//
// All that a rule can ask comes down to columns, and to which rows there are: a computed column to those it is computed
// from, a key to its columns, a set to the reference that makes it and to all that is asked of its rows, a state to its
// column, and whether somebody still counts to what that asks of him and of those he acts for.
//
// Every kind of expression, of host and of effect is written out here, and every plan is taken apart field by field. So
// whoever adds one is not let through by the compiler until it has been said what the new one goes by.

///|
/// What two rules may both have to do with, whichever row it is of.
#derive(Eq, Hash, Debug)
pub(all) enum Kind {
  /// Which rows of the entity there are.
  There(String)
  Cell(String, String)
  /// The number that the next row is given in this column. Every birth goes by it and changes it.
  Next(String, String)
}

///|
/// In words.
pub fn Kind::text(self : Kind) -> String {
  match self {
    There(entity) => "which \{entity} there are"
    Cell(entity, column) => "\{entity}.\{column}"
    Next(entity, column) => "the next number of \{entity}.\{column}"
  }
}

///|
/// As it is given to `as_read`: a column, or an entity where it is which of its rows there are.
pub fn Kind::read_by(self : Kind) -> String {
  match self {
    There(entity) => entity
    Cell(entity, column) | Next(entity, column) => "\{entity}.\{column}"
  }
}

///|
/// Of which rows something is asked. More than one of these may be so.
pub(all) struct Asks {
  /// Of the row that the rule is about.
  mut own : Bool
  /// Of the one that has caused it.
  mut cause : Bool
  /// Of any other.
  mut other : Bool
  /// Not of one row that is known by its id: which there are has been asked, by a key, a set or a number of rows. So a new
  /// one matters.
  mut which : Bool
  /// It cannot leave out what the others have made: it makes the one with that key where there is none, and there would be
  /// two then.
  mut makes_sure : Bool
  /// It lets another row point at it, so that it has to be there still.
  mut points : Bool
  /// The rule itself says it; else it is only asked by computed columns, by these.
  mut said : Bool
  through : Array[Kind]
}

///|
/// What is done.
pub(all) struct Does {
  /// A row may come to be.
  mut comes : Bool
  /// The row that the rule is about is taken away.
  mut goes : Bool
  /// Others are taken away along with it.
  mut along : Bool
  /// Such a row is there as long as any are that it stands for, and these change. No rule does that by itself: who is
  /// first of two that both do so makes no difference.
  mut stands : Bool
}

///|
/// Where the row is any other but these, it is told only if any other may be asked.
pub fn Asks::may_be_of(self : Asks, own~ : Bool, cause~ : Bool) -> Bool {
  self.other || (self.own && own) || (self.cause && cause)
}

///|
pub(all) struct Touches {
  asks : Map[Kind, Asks]
  /// Of a column: it is written into the row that the rule is about. No rule writes into another.
  does : Map[Kind, Does]
  /// What it goes by as that was when it caused this. Nobody can change it any more, and so it meets nobody.
  kept : Array[(String, String)]
  /// Of a set only so many rows have their turns.
  mut takes : Bool
  /// Of these it is said that the rule goes by what was there before, whoever changes it: see `Touches::minds`.
  as_read : Array[Kind]
}

///|
fn Touches::none() -> Touches {
  { asks: Map([]), does: Map([]), kept: [], takes: false, as_read: [], }
}

///|
/// Which row it is.
priv enum Whose {
  Own
  Cause
  Other
  /// None of the rows as they are now: what stood there when it caused this stays what it was.
  Kept
}

///|
/// The rows an expression speaks of, and of which entity each is where that is told here. Else the way that leads on from
/// it says it.
priv struct Spoken {
  host : (String, Whose)
  line : (String, Whose)
  event : String
}

///|
priv struct Looking {
  program : Program
  out : Touches
  /// The computed columns that are looked into just now, the first one first.
  into : Array[Kind]
  /// Those that have been: each with what was asked of it.
  been : Map[(String, String, Int32), Unit]
}

///|
/// What this rule goes by and what it changes. `event`: the entity of what causes it, or the name of an interaction.
pub fn Program::touches(
  self : Program,
  step : StepPlan,
  event : String,
) -> Touches {
  let look : Looking = {
    program: self,
    out: Touches::none(),
    into: [],
    been: Map([]),
  }
  // `line`: when its turn comes is told when the layer begins, before anybody has done anything. So whoever changes what
  // that goes by does not meet it there.
  let { name: _, entity, host, arms, turns: _, } = step
  // Before the row is found nothing can be asked of it.
  let nobody : Spoken = { host: ("", Other), line: ("", Other), event, }
  let about = { ..nobody, host: (entity, Own), }
  match host {
    At(find) => look.find(find, entity, nobody)
    Each(each) => look.each(each, entity, nobody)
  }
  for arm in arms {
    let { if_, then, } = arm
    match if_ {
      When(cond) => look.reads(cond, about)
      Judged(_, a, b, called=_) => {
        look.reads(a, about)
        look.reads(b, about)
      }
      Always | Otherwise => ()
    }
    look.then(then, entity, about)
  }
  look.stand_for_these()
  for one in self.said {
    let { rule, as_read, } = one
    if rule == step.name {
      for one in as_read {
        let { entity, column, why: _, } = one
        look.out.as_read.push(
          match column {
            Some(column) => Cell(entity, column)
            None => There(entity)
          },
        )
      }
    }
  }
  look.out
}

///|
/// What a decision hands over, as if a rule had made it.
pub fn Program::handed(self : Program, ask : AskPlan) -> Touches {
  let look : Looking = {
    program: self,
    out: Touches::none(),
    into: [],
    been: Map([]),
  }
  // What is asked before and in the decision is over when the first rule has its turn.
  let {
    appends,
    name: _,
    who: _,
    items: _,
    checks: _,
    needs: _,
    once: _,
    outcome: _,
    ones: _,
    reads: _,
    refuses: _,
    digests: _,
    steps: _,
    decides: _,
  } = ask
  appends.each(entity => look.comes(entity))
  look.stand_for_these()
  look.out
}

///|
/// What a computed column goes by, down to what is stored. Whoever changes any of it moves the column.
pub fn Program::goes_by(self : Program, derived : DerivedPlan) -> Touches {
  let look : Looking = {
    program: self,
    out: Touches::none(),
    into: [],
    been: Map([]),
  }
  look.computed(derived, Other)
  look.out
}

///|
/// The rows that stand for others come with the first of these and go with the last, and there may be some that stand for
/// them in turn.
fn Looking::stand_for_these(self : Looking) -> Unit {
  let left = self.program.entities.filter(one => one.projects is Some(_))
  for ;; {
    let moved = self.program.moved_by(self.out)
    let before = left.length()
    left.retain(one => {
      guard one.projects is Some(derived) &&
        moved.contains((one.name, derived.column)) else {
        return true
      }
      self.does(There(one.name)).stands = true
      false
    })
    if left.length() == before {
      break
    }
  }
}

///|
fn Looking::asks(self : Looking, kind : Kind) -> Asks {
  let asks = self.out.asks.get_or_init(kind, () => {
    own: false,
    cause: false,
    other: false,
    which: false,
    makes_sure: false,
    points: false,
    said: false,
    through: [],
  })
  match self.into {
    [] => asks.said = true
    [first, ..] => if !asks.through.contains(first) { asks.through.push(first) }
  }
  asks
}

///|
fn Looking::does(self : Looking, kind : Kind) -> Does {
  self.out.does.get_or_init(kind, () => {
    comes: false,
    goes: false,
    along: false,
    stands: false,
  })
}

///|
/// A row that is known by its id: whether it is there.
fn Looking::there(self : Looking, entity : String, whose : Whose) -> Unit {
  let asks = self.asks(There(entity))
  match whose {
    Own => asks.own = true
    Cause => asks.cause = true
    Other => asks.other = true
    Kept => ()
  }
}

///|
/// Which rows there are.
fn Looking::which(self : Looking, entity : String) -> Unit {
  let asks = self.asks(There(entity))
  asks.other = true
  asks.which = true
}

///|
fn Looking::cell(
  self : Looking,
  entity : String,
  column : String,
  whose : Whose,
) -> Unit {
  // The id is no column, and never changes.
  guard column != "id" else { return }
  let derived = self.program.derived
    .iter()
    .find_first(d => d.entity == entity && d.column == column)
  if !(whose is Kept) {
    self.there(entity, whose)
    let asks = self.asks(Cell(entity, column))
    match whose {
      Own => asks.own = true
      Cause => asks.cause = true
      Other => asks.other = true
      Kept => ()
    }
  } else if !self.out.kept.contains((entity, column)) {
    self.out.kept.push((entity, column))
  }
  guard derived is Some(derived) else { return }
  let as_ = match whose {
    Own => 0
    Cause => 1
    Other => 2
    Kept => 3
  }
  // Which computed column has led here is told by the first of them, and each of these is looked into by itself.
  let first = match self.into {
    [Cell(e, c), ..] => "\{e}.\{c}"
    _ => ""
  }
  let been = ("\{entity}.\{column}", first, as_)
  guard !self.been.contains(been) else { return }
  self.been[been] = ()
  self.into.push(Cell(entity, column))
  self.computed(derived, whose)
  ignore(self.into.pop())
}

///|
/// What a computed column goes by.
fn Looking::computed(
  self : Looking,
  derived : DerivedPlan,
  whose : Whose,
) -> Unit {
  let { entity, column: _, formula, source, by, where_, } = derived
  let line : Spoken = { host: ("", Other), line: (source, Other), event: "", }
  let of_rows = () => {
    self.which(source)
    by.columns().each(column => self.cell(source, column, Other))
    // Whose they are is told by what stands in the key of the row that has the column.
    if by is Alike(pairs) {
      pairs.each(pair => self.cell(entity, pair.1, whose))
    }
    self.reads(where_, line)
  }
  match formula {
    // Not stored: the row above is read whenever it is asked for, also where what stood in this one is long past.
    Lookup(path) => self.way((entity, whose), path)
    Count => if !(whose is Kept) { of_rows() }
    Sum(value) =>
      if !(whose is Kept) {
        of_rows()
        self.reads(value, line)
      }
    Latest(value~, by=last) | Earliest(value~, by=last) =>
      if !(whose is Kept) {
        of_rows()
        self.reads(value, line)
        self.reads(last, line)
      }
  }
}

///|
/// Along these references, and the row they lead to.
fn Looking::walk(
  self : Looking,
  from : (String, Whose),
  hops : Array[Hop],
) -> (String, Whose) {
  let mut at = from
  for hop in hops {
    let { via, to, maybe: _, now: _, } = hop
    self.cell(at.0, via, at.1)
    self.there(to, Other)
    at = (to, Other)
  }
  at
}

///|
fn Looking::way(self : Looking, from : (String, Whose), path : Path) -> Unit {
  let { from: entity, hops, column, ty: _, } = path
  let from = if from.0 == "" { (entity, from.1) } else { from }
  let at = self.walk(from, hops)
  self.cell(at.0, column, at.1)
}

///|
fn Spoken::row(self : Spoken, row : Row) -> (String, Whose) {
  match row {
    // The host once it is changed is the same row.
    Host | After => self.host
    Line => self.line
    Event => (self.event, Cause)
    Was => (self.event, Kept)
    Beside(_) => ("", Other)
  }
}

///|
/// Everything this asks.
fn Looking::reads(self : Looking, ast : Ast, of : Spoken) -> Unit {
  match ast {
    Cell(row, path) => {
      // What the other side has answered goes by the name of its receipt, and is no column of a row.
      let answered = row is Event &&
        of.event != "" &&
        path.from != "" &&
        path.from != of.event
      let from = if answered { (path.from, Whose::Kept) } else { of.row(row) }
      self.way(from, path)
    }
    Mine(path) => self.way(("", Other), path)
    Held(held) => {
      let { name: _, of: entity, on, at, body, } = held
      let to = self.walk(of.row(on), at)
      let to = if to.0 == "" { (entity, to.1) } else { to }
      self.reads(body, { ..of, host: to, })
    }
    IsLive(who, id) => {
      self.reads(id, of)
      let full = ast.in_full()
      if full != ast {
        // It is the very row that is asked about, by what that asks of it.
        if (who.of, id) is (Some(entity), IdOf(row)) {
          self.there(entity.name, of.row(row).1)
        }
        self.reads(full, of)
      } else {
        self.counts(who)
      }
    }
    HowMany(set) => {
      let { entity, within, of: anchor, where_, } = set
      self.reads(anchor, of)
      self.which(entity)
      self.cell(entity, within, Other)
      self.reads(where_, { ..of, line: (entity, Other), })
    }
    // No rule can say it. Should one ever, all rows of the other table count.
    Beside(beside) => {
      let { asked: _, entity, used: _, number: _, under: _, at, where_, } = beside
      self.which(entity)
      if at is Some(path) {
        self.way(of.line, path)
      }
      self.reads(where_, of)
    }
    IfGiven(_, then) => self.reads(then, of)
    Apply(_, parts) => parts.each(part => self.reads(part, of))
    // Which row it is, whether this dispatch has made it, and what is one for the whole dispatch.
    IdOf(_)
    | Newborn(_)
    | MineId
    | Claim(_, _)
    | Lit(_)
    | Now
    | EvenLate(_)
    | Received
    | Setting(_, _)
    | Answer(_, _)
    | Arg(_, _) => ()
  }
}

///|
/// What is asked to tell whether he still counts, and all those he acts through.
fn Looking::counts(self : Looking, who : WhoPlan) -> Unit {
  for layer in who.counted_by_layer() {
    let (who, terms) = layer
    guard who.of is Some(entity) else { return }
    self.there(entity.name, Other)
    let of : Spoken = { host: ("", Other), line: ("", Other), event: "", }
    for term in terms {
      let { cond, or_refuse: _, } = term
      self.reads(cond, of)
    }
    if who.layer is Some({ through, as_: _, }) {
      self.way((entity.name, Other), through)
    }
  }
}

///|
/// Whichever row has a key: which rows there are, and what stands in its columns.
fn Looking::keyed(self : Looking, entity : String, key : Int32) -> Unit {
  self.which(entity)
  guard self.program.limits_of(entity) is Some(limits) &&
    limits.keys.get(key) is Some(plan) else {
    return
  }
  let {
    columns,
    while_,
    or_refuse: _,
    replays: _,
    gives_back: _,
    pair: _,
    itself: _,
  } = plan
  columns.each(column => self.cell(entity, column, Other))
  if while_ is Some((state, _)) {
    self.cell(entity, state, Other)
  }
}

///|
fn Looking::values(
  self : Looking,
  cells : Array[CellPlan],
  of : Spoken,
) -> Unit {
  for cell in cells {
    let { column: _, value, left_out: _, over: _, } = cell
    self.reads(value, of)
  }
}

///|
/// Those that these references lead to: they have to be there when it is written.
fn Looking::points(
  self : Looking,
  entity : String,
  cells : Array[CellPlan],
  of : Spoken,
) -> Unit {
  guard self.program.entity(entity) is Some(plan) else { return }
  for cell in cells {
    guard plan.column(cell.column) is Some(column) &&
      column.ty.points_to() is Some(to) else {
      continue
    }
    let whose = match cell.value {
      // It leads nowhere.
      Lit(NoValue) => continue
      IdOf(Event | Was) => Whose::Cause
      IdOf(row) => of.row(row).1
      _ => Other
    }
    self.pointed_at(to, whose)
  }
}

///|
fn Looking::pointed_at(self : Looking, to : String, whose : Whose) -> Unit {
  self.there(to, whose)
  self.asks(There(to)).points = true
}

///|
/// A new row leads as well to where the kernel lets it: to whoever has called, or to what it says where nothing is given.
fn Looking::points_from_birth(
  self : Looking,
  entity : String,
  cells : Array[CellPlan],
  of : Spoken,
) -> Unit {
  self.points(entity, cells, of)
  guard self.program.entity(entity) is Some(plan) else { return }
  for column in plan.columns {
    guard column.ty.points_to() is Some(to) &&
      !cells.iter().any(cell => cell.column == column.name) else {
      continue
    }
    match column.how {
      Caller(_) => self.pointed_at(to, Other)
      Kept(Ok(value)) => if !(value is Null) { self.pointed_at(to, Other) }
      Kept(Err(_)) | Fixed | Link | Mutable | State(_) | Sequence | Derived =>
        ()
    }
  }
}

///|
fn Looking::find(
  self : Looking,
  find : FindPlan,
  entity : String,
  nobody : Spoken,
) -> Unit {
  match find {
    OwnRow => self.there(entity, Own)
    ById(id, missing~) => {
      self.reads(id, nobody)
      self.there(entity, Own)
      if missing is Some(then) {
        self.then(then, entity, nobody)
      }
    }
    ByMaybe(id, none~, missing~) => {
      self.reads(id, nobody)
      self.there(entity, Own)
      self.then(none, entity, nobody)
      if missing is Some(then) {
        self.then(then, entity, nobody)
      }
    }
    ByKey(key~, cells, missing~) => {
      self.values(cells, nobody)
      self.keyed(entity, key)
      if missing is Apply(effects) &&
        effects.iter().any(one => one is Born(entity=born, _) && born == entity) {
        self.asks(There(entity)).makes_sure = true
      }
      self.then(missing, entity, nobody)
    }
    OrBorn(key~, cells, rest~) => {
      self.values(cells, nobody)
      self.keyed(entity, key)
      self.asks(There(entity)).makes_sure = true
      self.values(rest, nobody)
      self.points_from_birth(entity, [..cells, ..rest], nobody)
      self.comes(entity)
    }
  }
}

///|
fn Looking::each(
  self : Looking,
  each : EachPlan,
  entity : String,
  nobody : Spoken,
) -> Unit {
  // `shut`: whether a row has come in behind the door is asked of all that a layer has done, when it is over.
  let {
    within,
    anchor,
    of,
    missing: _,
    if_none: _,
    where_,
    order,
    order_from: _,
    take,
    with_new,
    shut: _,
  } = each
  self.reads(of, nobody)
  self.there(anchor, Other)
  self.there(entity, Own)
  // Of those that were there before the dispatch no new one is any.
  if with_new != Some(false) {
    self.asks(There(entity)).which = true
  }
  self.cell(entity, within, Own)
  self.reads(where_, { ..nobody, line: (entity, Own), })
  match order {
    By(columns) =>
      for column in columns {
        self.cell(entity, column.of, Own)
      }
    AnyOrder(_) | Unsaid => ()
  }
  if take is Some(_) {
    self.out.takes = true
  }
}

///|
fn Looking::then(
  self : Looking,
  then : ThenPlan,
  entity : String,
  of : Spoken,
) -> Unit {
  match then {
    Apply(effects) =>
      for effect in effects {
        match effect {
          Set(cell) | SetIfGiven(cell) => {
            self.values([cell], of)
            self.points(entity, [cell], of)
            self.writes(entity, cell.column)
          }
          // Whether it may be moved on from where it is, is asked as well.
          Moves(column~, from=_, to=_, or_refuse=_) => {
            self.cell(entity, column, Own)
            self.writes(entity, column)
          }
          Born(entity~, cells) => {
            self.values(cells, of)
            self.points_from_birth(entity, cells, of)
            self.comes(entity)
          }
          Remove => self.goes(entity)
        }
      }
    Refuse(_) | Skip(_) => ()
  }
}

///|
/// A new row. Two with one key are refused when all is done, and not by whoever is first; but where it is said that the
/// one that is there already is taken for it, that one is looked for.
fn Looking::comes(self : Looking, entity : String) -> Unit {
  self.does(There(entity)).comes = true
  if self.program.limits_of(entity) is Some(limits) {
    for i, key in limits.keys {
      if key.replays {
        self.keyed(entity, i)
      }
    }
    for one in limits.sequences {
      ignore(self.asks(Next(entity, one.0)))
      ignore(self.does(Next(entity, one.0)))
    }
  }
}

///|
/// It is written into the row that the rule is about. A state that erases somebody does so when all layers are over, and
/// not in its own: no rule finds that.
fn Looking::writes(self : Looking, entity : String, column : String) -> Unit {
  self.there(entity, Own)
  ignore(self.does(Cell(entity, column)))
}

///|
/// It is taken away, and with it all that point at it by a reference that says so, whichever these are.
fn Looking::goes(self : Looking, entity : String) -> Unit {
  self.there(entity, Own)
  self.does(There(entity)).goes = true
  let all = [entity]
  for i = 0; i < all.length(); i = i + 1 {
    for one in self.program.pointing_at(all[i]) {
      let { entity, column, too, } = one
      guard too else { continue }
      self.which(entity)
      self.cell(entity, column, Other)
      self.does(There(entity)).along = true
      if !all.contains(entity) {
        all.push(entity)
      }
    }
  }
}

///|
/// Where the two have to do with each other: one of them changes what the other goes by, or both change it. Nothing is
/// worked out of whether it is one row they mean, or whether both ever do it at once.
///
/// A new row is nothing to one that makes another, but where both are given a number: see also `Does::changes`.
pub fn Touches::meets(self : Touches, other : Touches) -> Array[Kind] {
  let out = []
  let look = (one : Touches, other : Touches) => {
    for kind, does in one.does {
      if other.does.get(kind) is Some(others) && does.clash(kind, others) {
        add(out, kind)
      }
      other
      .goes_by_what(kind, does)
      .each(at => if other.minds(at, does) { add(out, at) })
    }
  }
  look(self, other)
  look(other, self)
  out
}

///|
/// Where it goes by what is changed there, as it is told.
fn Touches::goes_by_what(
  self : Touches,
  kind : Kind,
  does : Does,
) -> Array[Kind] {
  if self.asks.get(kind) is Some(asks) && does.changes(kind, asks) {
    asks.told(kind)
  } else {
    []
  }
}

///|
/// Whether it matters to it who is first there. Not where it is said that it goes by what was there before. But a row that it
/// writes into, takes away or points at has to be there still, and whoever makes sure of a row has to find the one that is
/// there.
fn Touches::minds(self : Touches, at : Kind, does : Does) -> Bool {
  !self.as_read.contains(at) ||
  (does.comes && self.asks.get(at) is Some({ makes_sure: true, .. })) ||
  ((does.goes || does.along) && self.asks.get(at) is Some({ points: true, .. })) ||
  (
    at is There(entity) &&
    (does.goes || does.along || does.stands) &&
    self.does
    .iter()
    .any(one => one.0.entity() == entity && (one.0 is Cell(_, _) || one.1.goes))
  )
}

///|
/// The same rule, if it were said of it that it goes by what was there before in all of these.
pub fn Touches::reading(self : Touches, at : Array[Kind]) -> Touches {
  { ..self, as_read: [..self.as_read, ..at], }
}

///|
/// Where it goes by what was there before the other one has changed it, as it is said of it.
pub fn Touches::as_it_was(self : Touches, other : Touches) -> Array[Kind] {
  let out = []
  for kind, does in other.does {
    self
    .goes_by_what(kind, does)
    .each(at => if !self.minds(at, does) { add(out, at) })
  }
  out
}

///|
/// What is told of where it is asked: what the rule itself has written down, and the computed columns that go by it.
fn Asks::told(self : Asks, kind : Kind) -> Array[Kind] {
  if self.said {
    [kind, ..self.through]
  } else {
    self.through
  }
}

///|
fn add(out : Array[Kind], kind : Kind) -> Unit {
  if !out.contains(kind) {
    out.push(kind)
  }
}

///|
/// Both change it, whoever goes by it.
fn Does::clash(self : Does, kind : Kind, other : Does) -> Bool {
  match kind {
    Cell(_, _) | Next(_, _) => true
    There(_) => (self.goes || self.along) && (other.goes || other.along)
  }
}

///|
/// Whether they do not only read there what the other changes: both change it, or a row that the one makes may be among
/// those that the other goes through or looks for.
pub fn Touches::clash(self : Touches, other : Touches, kind : Kind) -> Bool {
  let comes = (one : Touches, other : Touches) => {
    kind is There(_) &&
    one.does.get(kind) is Some({ comes: true, .. }) &&
    other.asks.get(kind) is Some({ which: true, said: true, .. })
  }
  let both = self.does.get(kind) is Some(does) &&
    other.does.get(kind) is Some(others) &&
    does.clash(kind, others)
  both || comes(self, other) || comes(other, self)
}

///|
/// What both go by.
pub fn Touches::both_ask(self : Touches, other : Touches) -> Array[Kind] {
  self.asks.keys().filter(kind => other.asks.contains(kind)).collect()
}

///|
/// Whether what is done here changes what is asked there.
fn Does::changes(self : Does, kind : Kind, asks : Asks) -> Bool {
  match kind {
    Cell(_, _) => true
    // Only a birth is given one, and that is something it does.
    Next(_, _) => false
    // A new row is nothing to whoever knows his own by its id: the engine gives a row its id when it is born, there is no
    // way to declare one, and so no other rule of the layer can have it.
    There(_) =>
      (self.comes && asks.which) || self.goes || self.along || self.stands
  }
}

///|
/// Where two turns of one rule have to do with each other, that has them for two causes. `own_row`: each time it is about
/// the row that has caused it. Then nothing has to be said as long as it writes into no other, and of what it changes
/// itself asks no other row.
pub fn Touches::meets_itself(self : Touches, own_row~ : Bool) -> Array[Kind] {
  self.turns_meet(asks => !own_row || asks.other, own_row).0
}

///|
/// Where one of them goes by what was there before another has changed it, as it is said of the rule.
pub fn Touches::itself_as_it_was(
  self : Touches,
  own_row~ : Bool,
) -> Array[Kind] {
  self.turns_meet(asks => !own_row || asks.other, own_row).1
}

///|
/// The same of two rows of the set a rule goes through: each writes into itself. A row that goes by nothing but itself comes
/// to the same whichever is first, also where the rule changes what it was picked by. Not so where only the first few are
/// taken, or where one takes others along that may be of the set.
pub fn Touches::rows_meet(self : Touches) -> Array[Kind] {
  if self.takes {
    return self.does.keys().collect()
  }
  self.turns_meet(asks => asks.other || asks.cause, true).0
}

///|
/// The same as `itself_as_it_was`, of two rows of its set.
pub fn Touches::rows_as_they_were(self : Touches) -> Array[Kind] {
  self.turns_meet(asks => asks.other || asks.cause, true).1
}

///|
/// Where they meet, and where they would if it were not said that what was there before is gone by.
fn Touches::turns_meet(
  self : Touches,
  of_another : (Asks) -> Bool,
  own : Bool,
) -> (Array[Kind], Array[Kind]) {
  let out = []
  let as_it_was = []
  for kind, does in self.does {
    let writes = match kind {
      Cell(_, _) => !own
      Next(_, _) => true
      There(_) => does.along || (does.goes && !own)
    }
    if writes {
      add(out, kind)
    }
    guard self.asks.get(kind) is Some(asks) else { continue }
    let asked = match kind {
      Cell(_, _) => of_another(asks)
      Next(_, _) => false
      There(_) =>
        (does.comes && asks.which) ||
        does.stands ||
        (does.goes && of_another(asks))
    }
    if asked {
      asks
      .told(kind)
      .each(at => add(if self.minds(at, does) { out } else { as_it_was }, at))
    }
  }
  (out, as_it_was)
}

///|
/// The computed columns that may become something else by what it does, those that go by others of them included. What a
/// column goes by is what the rules are told that ask for it, and nothing else.
pub fn Program::moved_by(
  self : Program,
  touches : Touches,
) -> Map[(String, String), Unit] {
  let out : Map[(String, String), Unit] = Map([])
  for derived in self.derived {
    // It is not stored, and nobody writes it.
    guard !(derived.formula is Lookup(_)) else { continue }
    let by = self.goes_by(derived)
    if touches.moves(by) is [_, ..] {
      out[(derived.entity, derived.column)] = ()
    }
  }
  out
}

///|
/// What is changed here of all that is gone by there.
pub fn Touches::moves(self : Touches, by : Touches) -> Array[Kind] {
  let out = []
  for kind, does in self.does {
    if by.asks.get(kind) is Some(asks) && does.changes(kind, asks) {
      out.push(kind)
    }
  }
  out
}

///|
/// Of which entity it is.
pub fn Kind::entity(self : Kind) -> String {
  match self {
    There(entity) | Cell(entity, _) | Next(entity, _) => entity
  }
}
