// Every place in which an expression, a kind of caller or the code of an answer can be written down. Whatever
// is told of conditions, of callers, of answers and of claims when an application is opened goes by this and looks for none by
// itself, so that nothing is passed over for standing in a rule, a timer or a policy.
//
// Every type there is in the plan of a module is taken apart here: a struct by the names of its fields, an
// enum by its constructors and what they hold. A field, a constructor or an argument that is added to any of
// them does not compile until it is said here whether an expression, a caller or an answer can stand in it.
// Those in which none can stand today are taken apart as well, at the end, for one may be able to tomorrow.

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
  /// What an author lets through, and why.
  let_through : Array[LetThrough]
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
  { expressions: [], callers: [], policies: [], refusals: [], let_through: [], }
}

///|
fn AllWritten::refused(
  self : AllWritten,
  refusal : RefusalPlan,
  at : Array[String],
  why : WhyRefused,
) -> Unit {
  let { code, } = refusal
  let one = { code, at, why, }
  if !self.refusals.contains(one) {
    self.refusals.push(one)
  }
}

///|
fn AllWritten::lets(
  self : AllWritten,
  at : Array[String],
  what : Let,
  why : String,
  at_type~ : Bool = false,
) -> Unit {
  let one = { at, what, why, at_type, }
  if !self.let_through.contains(one) {
    self.let_through.push(one)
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
  self.inside(ast, at)
}

///|
/// The callers, the policies and the records that an expression has in it. What it says of the rows is
/// looked at where it stands.
fn AllWritten::inside(self : AllWritten, ast : Ast, at : String) -> Unit {
  match ast {
    IsLive(who, _) => self.caller(who, [at])
    // It is declared nowhere else.
    Claim(name, ty) =>
      self.type_(ty, "claim \{name}", names=["claim", name], at_type=true)
    Beside(b) => {
      let { asked, entity: _, used: _, number: _, under, at, where_: _, } = b
      asked.taken_apart()
      at.iter().each(path => path.taken_apart())
      under.unwrap_or([]).each(p => self.policy(p))
    }
    // The types are those of the column, the argument, the setting or the answer that is declared.
    Cell(row, path) => {
      row.taken_apart()
      path.taken_apart()
    }
    Mine(path) => path.taken_apart()
    IdOf(row) | Newborn(row) => row.taken_apart()
    Lit(lit) => lit.taken_apart()
    Apply(op, _) => op.taken_apart()
    Held({ name: _, of: _, on, at, body: _, }) => {
      on.taken_apart()
      at.each(hop => hop.taken_apart())
    }
    HowMany({ entity: _, within: _, of: _, where_: _, }) => ()
    MineId
    | Now
    | Arg(_, _)
    | IfGiven(_, _)
    | Received
    | Setting(_, _)
    | Answer(_, _) => ()
    EvenLate(why) => self.lets([at], HoweverLate, why)
  }
  ast.parts().each(x => self.inside(x, at))
}

///|
/// A use of a kind of caller. What is asked of him stands in a place of its own, and is told by his name.
fn AllWritten::caller(
  self : AllWritten,
  who : WhoPlan,
  at : Array[String],
) -> Unit {
  // That he always counts is told with him.
  let { kind, name, of: _, live, never_stops: _, layer, only, waiver, } = who
  kind.taken_apart()
  if waiver is Some({ codes, why, }) {
    self.lets(at, NoLongerCounts(codes), why)
  }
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
    self.caller(as_, [name])
  }
}

///|
/// The records in a type, which is told by where it stands.
fn AllWritten::type_(
  self : AllWritten,
  ty : TypePlan,
  at : String,
  names~ : Array[String] = [at],
  at_type~ : Bool = false,
) -> Unit {
  match ty {
    Record({ who, items, checks, unfit, }) => {
      unfit.each(m => m.taken_apart())
      self.caller(who, names)
      self.items(items, names, Some(who), at_type~)
      self.checks(
        checks,
        Around::new(at, host=Given(RECORD), me=who),
        GivenUnfit,
      )
    }
    List(t) | Opt(t) | Edit(t) | Secret(t) | Personal(t, ..) =>
      self.type_(t, at, names~, at_type~)
    NotPersonal(t, why) => {
      self.lets(names, NotPersonal, why, at_type~)
      self.type_(t, at, names~, at_type~)
    }
    Points(to, why) => self.lets(names, PointsElsewhere(to), why, at_type~)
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
    | Id(_) => ()
  }
}

///|
/// Those of a payload, of a record or of an answer. `me`: who gives them.
fn AllWritten::items(
  self : AllWritten,
  items : Array[ItemPlan],
  within : Array[String],
  me : WhoPlan?,
  at_type~ : Bool = false,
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
      holder,
      owners,
    } = item
    let names = [..within, name]
    let at = names.join(".")
    if missing is Some(r) {
      self.refused(r, names, NotThere)
    }
    holder.iter().each(h => h.taken_apart())
    owners.each(o => o.taken_apart())
    if whose is Some(whose) {
      // That it is on its own is told with it.
      let { to, by, also, on_its_own: _, } = whose
      // What each way and each addition asks is in `ways`.
      match by {
        Code(path, _, _) => path.taken_apart()
        Anyones | His(_) => ()
      }
      for a in also {
        match a {
          Never(_) | Fits(_, _) => ()
        }
      }
      let around = Around::new(at, line=Entity(to), me?)
      whose.ways().each(way => self.add(way.1, around))
    }
    self.type_(ty, at, names~, at_type~)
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
  // What is `used` has to be the same as what is declared, which is told by itself.
  // Of which entities no record is kept is told by itself.
  let {
    name: module_,
    parts,
    wires,
    derived,
    said,
    unrecorded: _,
    used: _,
    unfit,
  } = m
  said.each(s => self.said(s))
  unfit.each(m => m.taken_apart())
  for part in parts {
    match part {
      Entity(e, limits) => {
        let { name, columns, projects, } = e
        for c in columns {
          let { name: column, ty, how, owners, group: _, } = c
          how.taken_apart()
          owners.each(o => o.taken_apart())
          self.type_(
            ty,
            "\{name}.\{column}",
            names=[name, column],
            at_type=true,
          )
        }
        match projects {
          // Its key is what they have in common, and nobody can be refused by it.
          Some(d) => {
            self.derived(d)
            self.limits({ ..limits, keys: [], })
          }
          None => self.limits(limits)
        }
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
        let { who, why, tries: _, apart: _, } = u
        match who {
          Some(who) => {
            self.caller(who, [module_])
            self.comes(who)
          }
          None => self.lets([module_], NobodyLooks, why)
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
          entity,
          same_as: _,
          contact: _,
          account: _,
          while_: _,
          on_behalf,
          never,
        } = c
        on_behalf.iter().each(why => self.lets([entity], SaidByAnother, why))
        never.iter().each(why => self.lets([entity], NeverSignsUp, why))
      }
    }
  }
  for w in wires {
    let { on, steps, } = w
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
    on_remove,
    sequences: _,
  } = limits
  on_remove.each((_, what) => what.taken_apart())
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
    once,
    outcome,
    appends: _,
    ones: _,
    reads,
    refuses,
    digests: _,
    steps,
    decides: _,
  } = ask
  once.iter().each(o => o.taken_apart())
  outcome.taken_apart()
  self.caller(who, [name])
  self.comes(who)
  refuses.each(r => self.refused(r, [name], Decided))
  self.items(items, [name], Some(who))
  self.checks(checks, Around::new(name, host=Given(name), me=who), GivenUnfit)
  for n in needs {
    let { entity, find, cond, or_refuse, as_read, } = n
    as_read.iter().each(why => self.lets([name], AsBefore(entity, []), why))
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
        as_read~,
        may_grow~,
      ) => {
        as_read.each(c => self.lets([name], AsBefore(entity, [c.0]), c.1))
        may_grow.iter().each(why => self.lets([name], MayGrow(entity), why))
        if where_ is Some(x) {
          let line : RowOf = Entity(entity)
          self.add(x, Around::new(name, event=Given(name), line~, me=who))
        }
      }
      One(entity~, key=_, columns=_, as_read~) =>
        as_read.each(c => self.lets([name], AsBefore(entity, [c.0]), c.1))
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
    look_up,
    receipt,
    checks,
    completed,
    failed,
    turned,
    late,
  } = p
  if look_up is Never(why) {
    self.lets([name], NeverAsked, why)
  }
  look_up.taken_apart()
  for s in sends {
    // What is read when it is sent is told by itself.
    let { name: sent, ty, value, anew: _, } = s
    let at = "\{name}.\{sent}"
    self.add(value, Around::new(at, host=Entity(entity)))
    self.type_(ty, at, names=[name, sent])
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
    OnlyRecorded(why) => self.lets([name], OnlyKeptWhereTurned, why)
  }
  match late {
    Rules(completed~, failed~) => {
      steps(completed)
      steps(failed)
    }
    // Told by itself.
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
    let { name, entity, host, arms, turns, } = s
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
          order,
          order_from: _,
          take,
          with_new: _,
          shut,
        } = each
        if missing is Some(r) {
          self.refused(r, [name], NoAnchor(anchor))
        }
        if if_none is Some(r) {
          self.refused(r, [name], NoneOf(entity))
        }
        match (order, take) {
          (AnyOrder(why), Some(few)) =>
            self.lets([name], AnyFew(entity, few), why)
          (AnyOrder(why), None) => self.lets([name], AnyOrder(entity), why)
          (By(_) | Unsaid, _) => ()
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
          // Told by itself.
          StillOpen(_) | Unsaid => ()
        }
      }
    }
    for arm in arms {
      let { if_, then, } = arm
      match if_ {
        When(cond) => self.add(cond, about)
        Judged(key, a, b, called=_) => {
          key.taken_apart()
          self.add(a, about)
          self.add(b, about)
        }
        Always | Otherwise => ()
      }
      self.then(then, about)
    }
    for turn in turns {
      let { pen: _, line, } = turn
      let { place: _, by, } = line
      by.each(b => self.add(b.of, before))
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
    let { column, value, left_out, over, } = c
    left_out.each(x => self.lets([around.at], NotCopied(x.0), x.1))
    if over is Some({ why, }) {
      let of = match around.host {
        Entity(entity) => entity
        Given(_) | Nothing => ""
      }
      self.lets([around.at], WrittenOver(of, column), why.unwrap_or(""))
    }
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
          Remove => ()
        }
      }
    Refuse(r) => self.refused(r, [around.at], RuleSays)
    Skip(why) => self.lets([around.at], Skipped, why.unwrap_or(""))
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
  self.caller(who, [name])
  let around = Around::new(name, line=Entity(entity), me=who)
  self.add(where_, around)
  for s in shows {
    let { path, even_if_hidden, } = s
    even_if_hidden
    .iter()
    .each(why => self.lets([name], ShownThoughHidden(path.text()), why))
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
    self.type_(ty, "\{name}.\{arg}", names=[name, arg])
    visible_by.unwrap_or([]).each(p => self.policy(p))
  }
  for s in shows {
    let { name: show, what, } = s
    let around = { ..around, at: "\{name}.\{show}", }
    match what {
      Told(value, ty) => {
        self.add(value, around)
        self.type_(ty, around.at, names=[name, show])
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

// In what follows neither an expression nor a caller can stand.

///|
fn Mistake::taken_apart(self : Mistake) -> Unit {
  let { kind, at: _, what: _, } = self
  match kind {
    GivenElsewhere
    | FoundByNoKey
    | ReadByNoKey
    | HeldByNoKey
    | ValueNotOfItsType
    | NothingPersonalInGroup
    | NoAnswerWhereNone
    | AnswerNeverGiven
    | NotForAGroup
    | OwnerInsideGroup
    | ReferenceThatChanges
    | RowNamedByGroup
    | AnswerCheckedElsewhere
    | TurnGivenTwice
    | DueNowhere => ()
  }
}

///|
fn AllWritten::said(self : AllWritten, said : SaidPlan) -> Unit {
  let { rule, as_read, } = said
  for one in as_read {
    let { entity, column, why, } = one
    let what : Let = match column {
      Some(column) => AsBefore(entity, [column])
      None => RowsAsBefore(entity)
    }
    self.lets([rule], what, why.unwrap_or(""))
  }
}

///|
fn WhoKind::taken_apart(self : WhoKind) -> Unit {
  match self {
    Anyone | Account | System | Outside => ()
  }
}

///|
/// The type is that of the column it leads to.
fn Path::taken_apart(self : Path) -> Unit {
  let { from: _, hops, column: _, ty: _, } = self
  hops.each(hop => hop.taken_apart())
}

///|
fn Hop::taken_apart(self : Hop) -> Unit {
  let { via: _, to: _, maybe: _, now: _, } = self
}

///|
fn Row::taken_apart(self : Row) -> Unit {
  match self {
    Host | Event | Was | After | Line | Beside(_) => ()
  }
}

///|
/// The type is that of what it is given to or compared with.
fn Lit::taken_apart(self : Lit) -> Unit {
  match self {
    Of(_, value) => value.taken_apart()
    NoValue
    | Text(_)
    | Int(_)
    | Bool(_)
    | Span(_)
    | Decimal(_, _)
    | Choice(_)
    | Empty
    | Forever => ()
  }
}

///|
fn Value::taken_apart(self : Value) -> Unit {
  match self {
    // Each of them is one of these.
    Many(_) | One(_) => ()
    Null | Text(_) | Int(_) | Real(_) | Bool(_) | Floats(_) | Gone => ()
  }
}

///|
/// What it goes by are the parts of the expression.
fn Op::taken_apart(self : Op) -> Unit {
  match self {
    Over(Down | Up | HalfEven) => ()
    Add
    | Sub
    | Times
    | Later
    | Since
    | Less
    | AtMost
    | Equal
    | In
    | Contains
    | And
    | Or
    | Not
    | IsNone
    | Known(_)
    | UnlessErased(_)
    | There
    | Opened
    | Inside
    | OrElse
    | OrErased
    | OrHidden
    | OrKeep
    | If
    | Digest(_)
    | DateOf
    | WeekdayOf
    | MinuteOfDay
    | MomentOf
    | DaysAfter => ()
  }
}

///|
fn Asked::taken_apart(self : Asked) -> Unit {
  match self {
    There | HowMany => ()
  }
}

///|
fn How::taken_apart(self : How) -> Unit {
  match self {
    State({ all: _, born: _, next: _, erases: _, said_erases: _, }) => ()
    Kept(Ok(value)) => value.taken_apart()
    Kept(Err(_)) | Fixed | Link | Mutable | Caller(_) | Sequence | Derived => ()
  }
}

///|
fn OwnerPlan::taken_apart(self : OwnerPlan) -> Unit {
  let { path, to: _, shared: _, once: _, } = self
  path.taken_apart()
}

///|
fn HolderPlan::taken_apart(self : HolderPlan) -> Unit {
  let { to: _, key: _, by: _, } = self
}

///|
fn OnRemove::taken_apart(self : OnRemove) -> Unit {
  match self {
    Refuse | RemoveToo => ()
  }
}

///|
fn OncePlan::taken_apart(self : OncePlan) -> Unit {
  match self {
    PerCaller(_) | Reported(_, sent_as=_) => ()
  }
}

///|
fn OutcomePlan::taken_apart(self : OutcomePlan) -> Unit {
  match self {
    StateOf(entity=_, column=_)
    | StateOrNumber(entity=_, column=_)
    | Done(ignoring=_) => ()
  }
}

///|
fn LookUpPlan::taken_apart(self : LookUpPlan) -> Unit {
  match self {
    Every(_) | Never(_) => ()
  }
}

///|
fn CodeKey::taken_apart(self : CodeKey) -> Unit {
  match self {
    Decide(_) | Judge(_, _) => ()
  }
}
