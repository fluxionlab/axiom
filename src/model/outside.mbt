///|
/// The other side says plainly that it was not done. What it would have given is not there.
pub struct Failure {
  code : Field[Failure, String, Fixed]
  message : Field[Failure, String, Fixed]
}

///|
pub let failure : Failure = {
  let c : Columns[Failure] = Columns::new("failure")
  {
    code: c.col("code", text(least=0, most=200)),
    message: c.col("message", text(least=0, most=2000)),
  }
}

///|
/// A moment has come. It brings nothing with it.
#warnings("-unused_field")
pub struct Due {
  priv unit : Unit
}

///|
/// How often another system is asked before it counts as not known what became of it.
pub struct Retry {
  priv times : Int32
  priv within : Span
}

///|
/// `times` attempts in all, spread over `within`.
pub fn retry(times~ : Int32, within~ : Span) -> Retry {
  { times, within, }
}

///|
/// How the kernel goes on asking once it is not known what became of it.
pub struct LookUp {
  priv plan : @plan.LookUpPlan
}

///|
pub fn look_up_every(every : Span) -> LookUp {
  { plan: Every(every.ms), }
}

///|
/// The other side cannot be asked: it tells, or somebody settles it.
pub fn never_look_up(why~ : String = "") -> LookUp {
  { plan: Never(why), }
}

///|
/// One thing that is sent to the other side.
pub struct Sent[E] {
  /// From the entity of the row it is told of.
  priv plan : (String) -> @plan.SentPlan
}

///|
/// It is taken when the request is made and kept with it, so every attempt sends the same. Personal
/// data, what was taken out of it with `or_erased`, and secrets are not kept, and are read each time. What
/// stands in for somebody who was erased is sent only if nothing was sent before that. `read_anew`: why
/// another value is to be read each time too, so that two attempts may differ.
pub fn[E, T] Expr::sent(
  self : Expr[E, Plain, T],
  name : String,
  read_anew? : String,
) -> Sent[E] {
  {
    plan: entity => {
      name,
      // Only `none()` does not tell, and that is the same of every type.
      ty: self.ast.type_of(_ => entity).unwrap_or(Opt(Bool)),
      value: self.ast,
      anew: read_anew,
    },
  }
}

///|
/// What is done where the answer comes and the row has gone on meanwhile.
pub struct Late[E, P] {
  priv make : (String, Entity[E], P, Gathered) -> @plan.LatePlan
}

///|
/// The rules of one way an answer can come: none, or the one that says what becomes of the row it is about.
fn[E, P] Gathered::answered(
  self : Gathered,
  of : Entity[E],
  cause : String,
  cases : ((Host[E, Answer[E, P]], Event[E, Answer[E, P]]) -> Cases[
    E,
    Answer[E, P],
  ])?,
) -> Array[@plan.StepPlan] {
  self.steps(
    cause,
    match cases {
      Some(cases) => [at(of, _ => own_row(), cases)]
      None => []
    },
  )
}

///|
/// One of the two may be left out: that one is only recorded.
pub fn[E, P] late_does(
  completed? : (P, Host[E, Answer[E, P]], Event[E, Answer[E, P]]) -> Cases[
    E,
    Answer[E, P],
  ],
  failed? : (Host[E, Answer[E, Failure]], Event[E, Answer[E, Failure]]) -> Cases[
    E,
    Answer[E, Failure],
  ],
) -> Late[E, P] {
  {
    make: (name, of, p, into) => {
      Rules(
        completed=into.answered(
          of,
          "\{name} late completed",
          completed.map(does => (h, e) => does(p, h, e)),
        ),
        failed=into.answered(of, "\{name} late failed", failed),
      )
    },
  }
}

///|
pub fn[E, P] late_only_recorded(why~ : String = "") -> Late[E, P] {
  { make: (_, _, _, _) => OnlyRecorded(why), }
}

///|
/// What is done where the other side says the opposite of what it said before.
pub struct Turned[E, P] {
  priv make : (String, Entity[E], P, Gathered) -> @plan.TurnedPlan
}

///|
/// `completed`: it had said that it was not done, and now says that it is; `failed` the other way
/// round. One of them may be left out: that way it is only recorded. They are about the row that sent
/// the request, in whatever state it is by now, and neither may refuse, for it has happened. Somebody is
/// to look at it all the same.
pub fn[E, P] turned_does(
  completed? : (P, Host[E, Answer[E, P]], Event[E, Answer[E, P]]) -> Cases[
    E,
    Answer[E, P],
  ],
  failed? : (Host[E, Answer[E, Failure]], Event[E, Answer[E, Failure]]) -> Cases[
    E,
    Answer[E, Failure],
  ],
) -> Turned[E, P] {
  {
    make: (name, of, p, into) => {
      Rules(
        completed=into.answered(
          of,
          "\{name} turned completed",
          completed.map(does => (h, e) => does(p, h, e)),
        ),
        failed=into.answered(of, "\{name} turned failed", failed),
      )
    },
  }
}

///|
pub fn[E, P] turned_only_recorded(why~ : String = "") -> Turned[E, P] {
  { make: (_, _, _, _) => OnlyRecorded(why), }
}

///|
/// Something another system does for a row of `E`: the request goes out when the row comes into one of
/// `starts`. `f` holds the columns of what it answers with.
pub struct Process[E, P] {
  name : String
  f : P
  priv plan : @plan.ProcessPlan
  priv gathered : Gathered
}

///|
/// Says what another system answers with, a name and a type for each: a plain value, a group of them, or the
/// id of a row of ours. `E` is the row the request is sent for.
/// Whatever only a row of ours can have, a state, a stamp, a number in turn, what is counted, is not to
/// be had here.
pub struct Receipt[E, P] {
  /// The row that is sent for.
  priv host : Entity[E]
  priv columns : Columns[P]
}

///|
pub fn[E, P, T] Receipt::col(
  self : Receipt[E, P],
  name : String,
  ty : Type[T],
) -> Field[P, T, Fixed] {
  self.columns.col(name, ty)
}

///|
/// Its columns are named as those of a group in an entity are: `to_city`, after the name it has here.
pub fn[E, P, G] Receipt::group(
  self : Receipt[E, P],
  name : String,
  of : Group[G],
) -> Placed[P, G, Fixed] {
  let placed = self.columns.group(name, of)
  // Said to be held by itself, it is of the row that is sent for: an answer is nobody.
  let answer = itself(placed.of)
  {
    ..placed,
    own: (column, owner) => {
      (placed.own)(
        column,
        if owner == answer {
          itself(self.host.plan.name)
        } else {
          owner
        },
      )
    },
  }
}

///|
/// Whose the personal data in this item are, by what the answer says itself: another item, which refers to him, or
/// what that one leads to. An item that has such data has to be somebody's: an answer is kept until its rules are
/// done, longer where they cannot be done, and erasing him clears it there too.
pub fn[E, P, T : OfSomebody, U, K : Ties] Receipt::held_by(
  self : Receipt[E, P],
  what : Field[P, T, Fixed],
  who : Field[P, Id[U], K],
) -> Field[P, T, Fixed] {
  self.columns.held_by(what, who)
}

///|
/// The same where the answer does not say who that is: it is told by the row the request was sent for.
pub fn[E, P, T : OfSomebody, U, K : Ties] Receipt::held_by_host(
  self : Receipt[E, P],
  what : Field[P, T, Fixed],
  who : Field[E, Id[U], K],
) -> Field[P, T, Fixed] {
  self.columns.owned(what, who.owner(shared=false, once=false))
}

///|
/// The same of a whole group.
pub fn[E, P, G, U, K : Ties] Receipt::group_held_by_host(
  _ : Receipt[E, P],
  what : Placed[P, G, Fixed],
  who : Field[E, Id[U], K],
) -> Placed[P, G, Fixed] {
  what.owned(who.owner(shared=false, once=false))
}

///|
/// The row the request was sent for is that person.
pub fn[E, P, T : OfSomebody] Receipt::held_by_itself(
  self : Receipt[E, P],
  what : Field[P, T, Fixed],
) -> Field[P, T, Fixed] {
  self.columns.owned(what, itself(self.host.plan.name))
}

///|
/// The id of a row of ours, which it was sent and tells again. An answer with one that leads nowhere, for there never was
/// such a row, it has been taken away, or it is one of another entity, writes nothing: it stands among what is unfinished
/// with `not_found`.
pub fn[E, P, R] Receipt::refers(
  self : Receipt[E, P],
  name : String,
  to : Name[R],
) -> Field[P, Id[R], Link] {
  self.columns.add(name, id_type(to.raw), Link)
}

///|
/// The same where it may leave it out.
pub fn[E, P, R] Receipt::refers_opt(
  self : Receipt[E, P],
  name : String,
  to : Name[R],
) -> Field[P, Id[R]?, Link] {
  self.columns.add(name, opt(id_type(to.raw)), Link)
}

///|
/// Something another system does for a row, and it moves the state of that row, so only the pen can say it.
/// Each way it can come back has its place, and none can be left out: it was done, it was plainly not
/// done, it is not known, and the other side takes back what it said. `late`: what becomes of an answer
/// that comes when another rule has taken the row away while the request was out. Where it is not said the
/// row stays as it is, and the answer stands among what is unfinished until somebody has looked at it.
///
/// What holds in a group or a record of `receipt` is asked of every answer, early, late or against another.
/// One in which it does not hold writes nothing: it stands among what is unfinished with the code of the
/// check, and the row stays where it was.
///
/// Every one of them says what becomes of the row that sent the request, and of no other: what is to be
/// done to another is caused by the state this one comes into, `on(f.state.enters(..), ..)`.
///
/// The key every attempt is sent with is the process and the row, so what was refused is not sent again
/// for the same row: that takes a new one.
pub fn[E, S : State, P] Pen::process(
  self : Pen[E],
  name : String,
  state~ : (E) -> Field[E, S, Staged],
  starts~ : Array[S],
  sends~ : (Host[E, Plain]) -> Array[Sent[E]],
  retry~ : Retry,
  receipt~ : (Receipt[E, P]) -> P,
  completed~ : (P, Host[E, Answer[E, P]], Event[E, Answer[E, P]]) -> Cases[
    E,
    Answer[E, P],
  ],
  failed~ : (Host[E, Answer[E, Failure]], Event[E, Answer[E, Failure]]) -> Cases[
    E,
    Answer[E, Failure],
  ],
  unknown~ : S,
  look_up~ : LookUp,
  turned~ : Turned[E, P],
  late? : Late[E, P],
) -> Process[E, P] {
  let of = self.entity
  asked_outside(
    name,
    of,
    self.signs(Bag::empty()),
    state(of.f).name,
    starts.map(s => Choice::text(s)),
    sends({ unit: (), }),
    retry,
    c => receipt({ host: of, columns: c, }),
    completed=(f, into) => {
      into.answered(of, "\{name} completed", Some((h, e) => completed(f, h, e)))
    },
    failed=into => into.answered(of, "\{name} failed", Some(failed)),
    unknown=Choice::text(unknown),
    look_up,
    turned,
    late,
  )
}

///|
fn[E, P] asked_outside(
  name : String,
  of : Entity[E],
  bag : Bag,
  column : String,
  starts : Array[String],
  sends : Array[Sent[E]],
  retry : Retry,
  receipt : (Columns[P]) -> P,
  completed~ : (P, Gathered) -> Array[@plan.StepPlan],
  failed~ : (Gathered) -> Array[@plan.StepPlan],
  unknown~ : String,
  look_up : LookUp,
  turned : Turned[E, P],
  late : Late[E, P]?,
) -> Process[E, P] {
  let c : Columns[P] = Columns::new(name)
  let f = receipt(c)
  let into = Gathered::new()
  into.add(name, bag)
  into.unfit.append(c.gathered.unfit)
  // An answer is looked at by itself: nothing else is held for it.
  let checks = c.checks.copy()
  for column in c.columns {
    column.ty.walk(ty => {
      if ty is Record(record) {
        checks.append(record.checks)
      }
    })
  }
  for check in checks {
    let mut elsewhere = false
    check.cond.walk(x => {
      if x is (Cell(_, { hops: [_, ..], .. }) | IsLive(_, _) | HowMany(_)) {
        elsewhere = true
      }
    })
    if elsewhere {
      into.wrong(
        AnswerCheckedElsewhere,
        name,
        "a check of a group or a record in its receipt goes through a reference to another row, and what is asked of an answer is asked of the answer alone: ask it in a rule, or take the check out",
      )
    }
  }
  let plan : @plan.ProcessPlan = {
    name,
    entity: of.plan.name,
    column,
    starts,
    sends: sends.map(s => (s.plan)(of.plan.name)),
    times: retry.times,
    within: retry.within.ms,
    unknown,
    look_up: look_up.plan,
    receipt: c.columns.map(c => {
      name: c.name,
      ty: c.ty,
      whose: None,
      repeats: false,
      missing: None,
      seen: false,
      only_noted: false,
      holder: None,
      owners: c.owners,
    }),
    checks: c.checks,
    completed: completed(f, into),
    failed: failed(into),
    turned: (turned.make)(name, of, f, into),
    late: match late {
      Some(late) => (late.make)(name, of, f, into)
      None => Unsaid
    },
  }
  { name, f, plan, gathered: into, }
}

///|
pub fn[E, P] Process::part(self : Process[E, P]) -> Part {
  Part::of(Process(self.plan), self.gathered)
}

///|
/// A column that can say when something falls due. Where it may be empty, empty is never.
pub trait Moment {}

///|
pub impl Moment for Time

///|
pub impl[T : Moment] Moment for T?

///|
/// A moment that comes for a row of `E`.
pub struct Timer[E] {
  priv plan : @plan.TimerPlan
  priv gathered : Gathered
}

///|
/// It comes when the time in `at` is there and `while_` holds. Both are asked again under the lock. It comes once for a
/// time; and once more where `while_` has not held for a while and holds again, whichever row that hangs on. What is
/// done then is said in the wires of a module, with `on(timer.due(), ..)`; an application in which nobody
/// says it is not opened.
pub fn[E, T : Moment, K : Stored] timer(
  name : String,
  of~ : Entity[E],
  at~ : (E) -> Field[E, T, K],
  while_~ : (Host[E, Plain]) -> Expr[E, Plain, Bool],
) -> Timer[E] {
  let into = Gathered::new()
  into.used.push((name, of.plan))
  {
    plan: {
      name,
      entity: of.plan.name,
      at: at(of.f).name,
      while_: while_({ unit: (), }).ast,
      steps: [],
    },
    gathered: into,
  }
}

///|
pub fn[E] Timer::part(self : Timer[E]) -> Part {
  Part::of(Timer(self.plan), self.gathered)
}

///|
/// The moment has come: `own_row()` is the row it has come for.
pub fn[E] Timer::due(self : Timer[E]) -> Source[Answer[E, Due]] {
  { what: Due(self.plan), }
}

///|
/// Where goes what was received, or was to be done outside, and could not be done.
pub struct Unfinished {
  priv plan : @plan.UnfinishedPlan
}

///|
/// Somebody of this kind looks at it, after `tries` attempts `apart` from each other.
pub fn[U] unfinished_goes_to(
  who : Who[U],
  tries~ : Int32 = 3,
  apart~ : Span = minutes(1L),
) -> Unfinished {
  { plan: { who: Some(who.plan), why: "", tries, apart: apart.ms, }, }
}

///|
/// Nobody does. It is kept, and why that is enough.
pub fn unfinished_only_kept(
  why~ : String = "",
  tries~ : Int32 = 3,
  apart~ : Span = minutes(1L),
) -> Unfinished {
  { plan: { who: None, why, tries, apart: apart.ms, }, }
}

///|
pub fn Unfinished::part(self : Unfinished) -> Part {
  Part::of(Unfinished(self.plan), Gathered::new())
}

///|
/// A value that is given when the application is opened: a threshold, a switch.
pub struct Setting[T] {
  priv name : String
  priv ty : Type[T]
}

///|
pub fn[T] setting(name : String, ty : Type[T]) -> Setting[T] {
  { name, ty, }
}

///|
pub fn[T] Setting::part(self : Setting[T]) -> Part {
  Part::of(Setting({ name: self.name, ty: self.ty.plan, }), Gathered::new())
}

///|
/// What it is now. It is asked at the moment something is done. An application in which a derived column
/// or a check of the rows goes by it is not opened: what is stored already would no longer be true once
/// it is another.
pub fn[H, V, T] Setting::now(self : Setting[T]) -> Expr[H, V, T] {
  { ast: Setting(self.name, self.ty.plan), }
}

///|
/// The value of a setting, for opening the application.
pub struct SetTo {
  priv name : String
  priv value : Result[@plan.Value, String]
}

///|
pub fn[T] Setting::set_to(self : Setting[T], value : T) -> SetTo {
  { name: self.name, value: self.ty.told(value), }
}

///|
/// Its name, and its value or what the type takes. Only a package of the framework can ask.
pub fn SetTo::plan(
  self : SetTo,
  _cap : @kernel.Cap,
) -> (String, Result[@plan.Value, String]) {
  (self.name, self.value)
}

///|
/// One attempt at something another system is to do.
pub struct Sending {
  /// The same at every attempt, and when it is asked what became of it: the other side tells by it that
  /// it is one and the same.
  key : String
  /// From 1 on.
  attempt : Int32
  /// Personal data and secrets stand in it as they are. It is not to be written to a log.
  content : Json
}

///|
/// What the other side says. That it is not known is told by raising, never by `Failed`: it may have
/// been done.
pub(all) enum Reply[P] {
  Completed(Array[Cell[Plain, Plain, P]])
  Failed(code~ : String, message~ : String)
  /// It has it, and tells later what became of it.
  Accepted
}

///|
/// Who does what a process asks for.
pub struct Handler {
  priv code : @code.Handler
}

///|
/// `look_up` is given exactly where the process says `look_up_every`.
pub fn[E, P] Process::handled_by(
  self : Process[E, P],
  send : async (Sending) -> Reply[P],
  look_up? : async (String) -> Reply[P],
) -> Handler {
  let name = self.name
  {
    code: {
      process: name,
      send: async fn(s) {
        send({ key: s.key, attempt: s.attempt, content: s.content, }).code(name)
      },
      look_up: look_up.map(ask => async fn(key) { ask(key).code(name) }),
    },
  }
}

///|
/// The same with its types taken off. Only a package of the framework can ask.
pub fn[P] Reply::plan(
  self : Reply[P],
  process : String,
  _cap : @kernel.Cap,
) -> @code.Reply raise {
  self.code(process)
}

///|
fn[P] Reply::code(self : Reply[P], process : String) -> @code.Reply raise {
  match self {
    Completed(cells) => Completed(values_of(process, cells))
    Failed(code~, message~) => Failed(code~, message~)
    Accepted => Accepted
  }
}

///|
pub fn Handler::code(self : Handler, _cap : @kernel.Cap) -> @code.Handler {
  self.code
}
