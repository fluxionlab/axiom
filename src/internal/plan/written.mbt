// Every place in which an expression, a kind of caller or the code of an answer can be written down. Whatever is told of
// conditions, of callers and of claims when an application is opened goes by this and looks for none by
// itself, so that nothing is passed over for standing in a rule, a timer or a policy.
//
// Everything a module can hold is taken apart by the names of its fields, and every kind of expression, of
// type and of cause is said by its name. One that is added does not compile until it is said here whether an
// expression, a caller or an answer can stand in it.

///|
/// What a row in an expression is, where the expression stands.
#derive(Eq, Debug)
pub(all) enum RowOf {
  /// A row of this entity.
  Entity(String)
  /// No row: what is given under this name. The items of a payload or of a record, or what a query hands
  /// over.
  Given(String)
  /// There is none here.
  Nothing
}

///|
/// An expression, and what the rows in it are where it stands. `Was` is what `Event` is and `After` what
/// `Host` is.
#derive(Debug)
pub(all) struct WrittenPlan {
  at : String
  ast : Ast
  host : RowOf
  event : RowOf
  line : RowOf
  /// Whom `me` speaks of; none where nobody is asked.
  me : WhoPlan?
}

///|
/// All that is written down in an application.
#derive(Debug)
pub(all) struct AllWritten {
  /// Each once for each place, those by which another expression asks included: what `is_live` asks of
  /// somebody, and the policies another table is seen by.
  expressions : Array[WrittenPlan]
  /// Every use of a kind of caller, the layers below included.
  callers : Array[WhoPlan]
  /// Those the queries go by, and those that anything asked goes by in turn, each once.
  policies : Array[PolicyPlan]
  /// Every code the application gives as an answer, each time it is written down.
  refusals : Array[RefusedPlan]
}

///|
/// A code, where it is the answer, and to what.
#derive(Eq, Debug)
pub(all) struct RefusedPlan {
  code : String
  /// The name it is known by; of what is given, that of whatever it is given to and of each item on the way.
  at : Array[String]
  why : WhyRefused
}

///|
/// What an answer is given to. The rows are told by their entity.
#derive(Eq, Debug, @quickcheck.Arbitrary)
pub(all) enum WhyRefused {
  /// He comes himself, and does not count here.
  NotCounted
  /// The same, where only a row of his that is gone, or leads to somebody else, is answered with it.
  NoRowOfHis
  /// He is not of this group.
  NotOf(String)
  /// The row that is named is not there.
  NotThere
  /// Something that is given does not hold.
  GivenUnfit
  /// What is needed of a row of this entity does not hold.
  Needed(String)
  /// The decision says so.
  Decided
  /// Another row has these columns the same, while it is in one of the states.
  Taken(Array[String], (String, Array[String])?)
  /// A row that is to be a pair of two has the same twice.
  PairOfOne(Array[String])
  /// What has to hold where a row comes into this state does not.
  Gate(String, String)
  /// What has to hold of every row does not.
  RowUnfit
  /// It overlaps with another.
  Overlaps(Array[String])
  /// A rule says so, in one of its branches.
  RuleSays
  /// Rows that belong to one are gone through, and that one is not there.
  NoAnchor(String)
  /// There is none to go through.
  NoneOf(String)
  /// The row is in none of the states it is moved from.
  NotIn(String, Array[String])
  /// A row comes in where that is shut.
  Shut(String)
}

///|
fn AllWritten::empty() -> AllWritten {
  { expressions: [], callers: [], policies: [], refusals: [], }
}

///|
fn AllWritten::refused(
  self : AllWritten,
  refusal : RefusalPlan,
  at : Array[String],
  why : WhyRefused,
) -> Unit {
  let one = { code: refusal.code, at, why, }
  if !self.refusals.contains(one) {
    self.refusals.push(one)
  }
}

///|
/// Somebody comes himself, and is told why he may not. Where another asks about him, he is told nothing.
fn AllWritten::comes(self : AllWritten, who : WhoPlan) -> Unit {
  for layer in who.layers() {
    let asked = layer.asked()
    for t in layer.live {
      if asked.contains(t) {
        self.refused(t.or_refuse, [layer.name], NotCounted)
      }
    }
    // Whose row is gone is told by the first, also where that code is let through here.
    if layer.of is Some(_) &&
      layer.live is [first, ..] &&
      !asked.contains(first) {
      self.refused(first.or_refuse, [layer.name], NoRowOfHis)
    }
    for o in layer.only {
      self.refused(o.term.or_refuse, [layer.name], NotOf(o.name))
    }
  }
}

///|
pub fn all_written(modules : Array[ModulePlan]) -> AllWritten {
  let all : AllWritten = AllWritten::empty()
  modules.each(m => all.module_(m))
  all
}

///|
/// All that is written down in one interaction, its rules included.
pub fn AskPlan::written(self : AskPlan) -> AllWritten {
  let all : AllWritten = AllWritten::empty()
  all.ask(self)
  all
}

///|
/// What an expression asks, as `Ast::look` tells it.
pub fn WrittenPlan::look(self : WrittenPlan, visit : (Asking) -> Unit) -> Unit {
  let { at: _, ast, host, event, line, me, } = self
  let rows : Map[Row, RowOf] = Map([
    (Host, host),
    (After, host),
    (Event, event),
    (Was, event),
    (Line, line),
  ])
  let of = me.bind(who => who.of).map_or("", e => e.name)
  ast.look_in(rows, Map([]), of, 1, visit)
}

///|
/// What the rows are, and who `me` is, for all that stands together.
priv struct Around {
  at : String
  host : RowOf
  event : RowOf
  line : RowOf
  me : WhoPlan?
}

///|
fn Around::new(
  at : String,
  host~ : RowOf = Nothing,
  event~ : RowOf = Nothing,
  line~ : RowOf = Nothing,
  me? : WhoPlan,
) -> Around {
  { at, host, event, line, me, }
}

///|
fn AllWritten::add(self : AllWritten, ast : Ast, around : Around) -> Unit {
  let { at, host, event, line, me, } = around
  self.expressions.push({ at, ast, host, event, line, me, })
  self.inside(ast)
}

///|
/// The callers, the policies and the records that an expression has in it. What it says of the rows is
/// looked at where it stands.
fn AllWritten::inside(self : AllWritten, ast : Ast) -> Unit {
  match ast {
    IsLive(who, _) => self.caller(who)
    // It is declared nowhere else.
    Claim(name, ty) => self.type_(ty, "claim \{name}")
    Beside(b) => {
      let { asked: _, entity: _, used: _, number: _, under, at: _, where_: _, } = b
      under.unwrap_or([]).each(p => self.policy(p))
    }
    // The types are those of the column, the argument, the setting or the answer that is declared.
    Cell(_, _)
    | IdOf(_)
    | Mine(_)
    | MineId
    | Lit(_)
    | Now
    | Apply(_, _)
    | Held(_)
    | Arg(_, _)
    | IfGiven(_, _)
    | EvenLate(_)
    | Received
    | Setting(_, _)
    | Answer(_, _)
    | Newborn(_)
    | HowMany(_) => ()
  }
  ast.parts().each(x => self.inside(x))
}

///|
/// A use of a kind of caller. What is asked of him stands in a place of its own, and is told by his name.
fn AllWritten::caller(self : AllWritten, who : WhoPlan) -> Unit {
  let { kind: _, name, of: _, live, never_stops: _, layer, only, waiver: _, } = who
  self.callers.push(who)
  let around = Around::new(name, me=who)
  let term = (t : TermPlan) => {
    // The answer is told by `comes`: here he may only be asked about.
    let { cond, or_refuse: _, } = t
    self.add(cond, around)
  }
  live.each(term)
  for one in only {
    let { name: _, term: t, } = one
    term(t)
  }
  if layer is Some({ through, as_, }) {
    self.add(Mine(through), around)
    self.caller(as_)
  }
}

///|
/// The records in a type, which is told by where it stands.
fn AllWritten::type_(
  self : AllWritten,
  ty : TypePlan,
  at : String,
  names~ : Array[String] = [at],
) -> Unit {
  match ty {
    Record({ who, items, checks, unfit: _, }) => {
      self.caller(who)
      self.items(items, names, Some(who))
      self.checks(
        checks,
        Around::new(at, host=Given(RECORD), me=who),
        GivenUnfit,
      )
    }
    List(t)
    | Opt(t)
    | Edit(t)
    | Secret(t)
    | Personal(t, _)
    | NotPersonal(t, _) => self.type_(t, at, names~)
    Text(_, _)
    | Int
    | Bool
    | Time
    | Span
    | Decimal(_, _)
    | Json
    | Blob
    | Vector(_)
    | Date
    | Zone
    | OneOf(_)
    | Id(_)
    | Points(_, _) => ()
  }
}

///|
/// Those of a payload, of a record or of an answer. `me`: who gives them.
fn AllWritten::items(
  self : AllWritten,
  items : Array[ItemPlan],
  within : Array[String],
  me : WhoPlan?,
) -> Unit {
  for item in items {
    let {
      name,
      ty,
      whose,
      repeats: _,
      missing,
      seen: _,
      only_noted: _,
      holder: _,
      owners: _,
    } = item
    let names = [..within, name]
    let at = names.join(".")
    if missing is Some(r) {
      self.refused(r, names, NotThere)
    }
    if whose is Some(whose) {
      // What each way and each addition asks is in `ways`.
      let { to, by: _, also: _, on_its_own: _, } = whose
      let around = Around::new(at, line=Entity(to), me?)
      whose.ways().each(way => self.add(way.1, around))
    }
    self.type_(ty, at, names~)
  }
}

///|
fn AllWritten::checks(
  self : AllWritten,
  checks : Array[CheckPlan],
  around : Around,
  why : WhyRefused,
) -> Unit {
  for c in checks {
    let { cond, or_refuse, } = c
    self.refused(or_refuse, [around.at], why)
    self.add(cond, around)
  }
}

///|
fn AllWritten::module_(self : AllWritten, m : ModulePlan) -> Unit {
  let { name: _, parts, wires, derived, unrecorded: _, used: _, unfit: _, } = m
  for part in parts {
    match part {
      Entity(e, limits) => {
        let { name, columns, } = e
        for c in columns {
          let { name: column, ty, how: _, owners: _, group: _, } = c
          self.type_(ty, "\{name}.\{column}")
        }
        self.limits(limits)
      }
      Interaction(ask) => self.ask(ask)
      Process(p) => self.process(p)
      Timer(t) => {
        let { name, entity, at: _, while_, steps, } = t
        self.add(while_, Around::new(name, host=Entity(entity)))
        self.steps(steps, Entity(entity), None)
      }
      Setting(s) => {
        let { name, ty, } = s
        self.type_(ty, name)
      }
      Unfinished(u) => {
        let { who, why: _, tries: _, apart: _, } = u
        if who is Some(who) {
          self.caller(who)
          self.comes(who)
        }
      }
      Query(q) => self.query(q)
      Wait(w) => {
        let { name, query, until, } = w
        self.query(query)
        self.add(until, Around::new(name, line=Given(query.name)))
      }
      Contact(c) => {
        let {
          entity: _,
          same_as: _,
          contact: _,
          account: _,
          while_: _,
          on_behalf: _,
          never: _,
        } = c
      }
    }
  }
  for w in wires {
    let { on, steps, after: _, } = w
    let event = match on {
      Born(entity) => entity
      Enters(entity~, column=_, state=_) => entity
    }
    self.steps(steps, Entity(event), None)
  }
  derived.each(d => self.derived(d))
}

///|
fn AllWritten::limits(self : AllWritten, limits : LimitsPlan) -> Unit {
  let {
    entity,
    keys,
    gates,
    checks,
    aparts,
    one_of: _,
    on_remove: _,
    sequences: _,
  } = limits
  let around = Around::new(entity, host=Entity(entity))
  for g in gates {
    let { column, state, cond, or_refuse, } = g
    self.refused(or_refuse, [entity], Gate(column, state))
    self.add(cond, around)
  }
  self.checks(checks, around, RowUnfit)
  for k in keys {
    let {
      columns,
      while_,
      or_refuse,
      replays: _,
      gives_back: _,
      pair: _,
      itself,
    } = k
    self.refused(or_refuse, [entity], Taken(columns, while_))
    if itself is Some(r) {
      self.refused(r, [entity], PairOfOne(columns))
    }
  }
  for a in aparts {
    let { columns, from: _, until: _, while_: _, or_refuse, } = a
    self.refused(or_refuse, [entity], Overlaps(columns))
  }
}

///|
fn AllWritten::derived(self : AllWritten, d : DerivedPlan) -> Unit {
  let { entity, column, formula, source, by: _, where_, } = d
  let around = Around::new("\{entity}.\{column}", line=Entity(source))
  match formula {
    Count => ()
    // It is read there each time, and starts from the row that has the column.
    Lookup(path) =>
      self.add(Cell(Host, path), { ..around, host: Entity(entity), })
    Sum(value) => self.add(value, around)
    Latest(value~, by~) | Earliest(value~, by~) => {
      self.add(value, around)
      self.add(by, around)
    }
  }
  self.add(where_, around)
}

///|
fn AllWritten::ask(self : AllWritten, ask : AskPlan) -> Unit {
  let {
    name,
    who,
    items,
    checks,
    needs,
    once: _,
    outcome: _,
    appends: _,
    reads,
    rewrites: _,
    refuses,
    digests: _,
    steps,
    decides: _,
  } = ask
  self.caller(who)
  self.comes(who)
  refuses.each(r => self.refused(r, [name], Decided))
  self.items(items, [name], Some(who))
  self.checks(checks, Around::new(name, host=Given(name), me=who), GivenUnfit)
  for n in needs {
    let { entity, find, cond, or_refuse, as_read: _, } = n
    self.refused(or_refuse, [name], Needed(entity))
    let around = Around::new(name, event=Given(name), me=who)
    self.find(find, around)
    self.add(cond, { ..around, host: Entity(entity), })
  }
  for r in reads {
    match r {
      All(
        entity~,
        within=_,
        where_~,
        may_leave_out=_,
        order=_,
        columns=_,
        as_read=_,
        may_grow=_,
      ) =>
        if where_ is Some(x) {
          let line : RowOf = Entity(entity)
          self.add(x, Around::new(name, event=Given(name), line~, me=who))
        }
      One(entity=_, key=_, columns=_, as_read=_)
      | Peek(entity=_, columns=_, why=_) => ()
    }
  }
  self.steps(steps, Given(name), Some(who))
}

///|
fn AllWritten::process(self : AllWritten, p : ProcessPlan) -> Unit {
  let {
    name,
    entity,
    column: _,
    starts: _,
    sends,
    times: _,
    within: _,
    unknown: _,
    look_up: _,
    receipt,
    checks,
    completed,
    failed,
    turned,
    late,
  } = p
  for s in sends {
    let { name: sent, ty, value, anew: _, } = s
    let at = "\{name}.\{sent}"
    self.add(value, Around::new(at, host=Entity(entity)))
    self.type_(ty, at)
  }
  self.items(receipt, [name], None)
  self.checks(checks, Around::new(name, host=Given(name)), GivenUnfit)
  let steps = (all : Array[StepPlan]) => self.steps(all, Entity(entity), None)
  steps(completed)
  steps(failed)
  match turned {
    Rules(completed~, failed~) => {
      steps(completed)
      steps(failed)
    }
    OnlyRecorded(_) => ()
  }
  match late {
    Rules(completed~, failed~) => {
      steps(completed)
      steps(failed)
    }
    OnlyRecorded(_) | Unsaid => ()
  }
}

///|
/// `event`: what causes them.
fn AllWritten::steps(
  self : AllWritten,
  steps : Array[StepPlan],
  event : RowOf,
  me : WhoPlan?,
) -> Unit {
  for s in steps {
    let { name, entity, host, arms, after_above: _, counts_all: _, line, } = s
    // Before the row is found nothing can be asked of it.
    let before = Around::new(name, event~, me?)
    let about = { ..before, host: RowOf::Entity(entity), }
    match host {
      At(find) => self.find(find, before)
      Each(each) => {
        let {
          within: _,
          anchor,
          of,
          missing,
          if_none,
          where_,
          order: _,
          take: _,
          with_new: _,
          shut,
        } = each
        if missing is Some(r) {
          self.refused(r, [name], NoAnchor(anchor))
        }
        if if_none is Some(r) {
          self.refused(r, [name], NoneOf(entity))
        }
        self.add(of, before)
        self.add(where_, { ..before, line: Entity(entity), })
        match shut {
          // Asked of a row that would come in, whatever brings it: what causes the rule is not there.
          Closed(cond, r) => {
            self.refused(r, [name], Shut(entity))
            self.add(
              cond,
              Around::new(name, host=Entity(entity), event=Entity(anchor)),
            )
          }
          StillOpen(_) | Unsaid => ()
        }
      }
    }
    for arm in arms {
      let { if_, then, } = arm
      match if_ {
        When(cond) => self.add(cond, about)
        Judged(_, a, b, called=_) => {
          self.add(a, about)
          self.add(b, about)
        }
        Always | Otherwise => ()
      }
      self.then(then, about)
    }
    if line is Some({ place: _, by, }) {
      by.each(b => self.add(b.0, before))
    }
  }
}

///|
fn AllWritten::cells(
  self : AllWritten,
  cells : Array[CellPlan],
  around : Around,
) -> Unit {
  for c in cells {
    let { column: _, value, even_if: _, } = c
    self.add(value, around)
  }
}

///|
fn AllWritten::find(
  self : AllWritten,
  find : FindPlan,
  around : Around,
) -> Unit {
  match find {
    ById(id, missing~) => {
      self.add(id, around)
      if missing is Some(then) {
        self.then(then, around)
      }
    }
    ByMaybe(id, none~, missing~) => {
      self.add(id, around)
      self.then(none, around)
      if missing is Some(then) {
        self.then(then, around)
      }
    }
    ByKey(key=_, by, missing~) => {
      self.cells(by, around)
      self.then(missing, around)
    }
    OrBorn(key=_, by, rest~) => {
      self.cells(by, around)
      self.cells(rest, around)
    }
    OwnRow => ()
  }
}

///|
fn AllWritten::then(
  self : AllWritten,
  then : ThenPlan,
  around : Around,
) -> Unit {
  match then {
    Apply(effects) =>
      for e in effects {
        match e {
          Set(cell) | SetIfGiven(cell) => self.cells([cell], around)
          Born(entity=_, cells) => self.cells(cells, around)
          Moves(column~, from~, to=_, or_refuse~) =>
            if or_refuse is Some(r) {
              self.refused(r, [around.at], NotIn(column, from))
            }
          Remove | Rewrite(_) => ()
        }
      }
    Refuse(r) => self.refused(r, [around.at], RuleSays)
    Skip(_) => ()
  }
}

///|
/// Each once, wherever it is gone by.
fn AllWritten::policy(self : AllWritten, p : PolicyPlan) -> Unit {
  if self.policies.contains(p) {
    return
  }
  self.policies.push(p)
  let { name, entity, who, where_, shows, only_by, only_to_exclude: _, } = p
  self.caller(who)
  let around = Around::new(name, line=Entity(entity), me=who)
  self.add(where_, around)
  for s in shows {
    let { path, even_if_hidden: _, } = s
    self.add(Cell(Line, path), around)
  }
  only_by.each(path => self.add(Cell(Line, path), around))
}

///|
fn AllWritten::query(self : AllWritten, q : QueryPlan) -> Unit {
  let {
    name,
    entity,
    under,
    args,
    shows,
    where_,
    order,
    at_most: _,
    on_record: _,
  } = q
  let around = Around::new(name, line=Entity(entity))
  under.each(p => self.policy(p))
  for a in args {
    let { name: arg, ty, visible_by, } = a
    self.type_(ty, "\{name}.\{arg}")
    visible_by.unwrap_or([]).each(p => self.policy(p))
  }
  for s in shows {
    let { name: show, what, } = s
    let around = { ..around, at: "\{name}.\{show}", }
    match what {
      Told(value, ty) => {
        self.add(value, around)
        self.type_(ty, around.at)
      }
      Column(path, if_visible=_) | Version(Some(path)) =>
        self.add(Cell(Line, path), around)
      Id | Version(None) => ()
    }
  }
  self.add(where_, around)
  let sorts = (all : Array[SortPlan]) => {
    for s in all {
      let { by, desc: _, } = s
      self.add(by, around)
    }
  }
  match order {
    Sorted(all) => sorts(all)
    Chosen(_, ways) => ways.each(w => sorts(w.1))
    Nearest(by, to~, may_miss=_) => {
      self.add(by, around)
      self.add(to, around)
    }
  }
}
