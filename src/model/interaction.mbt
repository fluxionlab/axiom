///|
/// Declares what an interaction takes and what its decision may do, or the items of a record. It is
/// had only while that is declared. `U` is the entity of the caller.
pub struct Asks[I, U] {
  priv of : String
  priv takes : Array[@plan.ItemPlan]
  priv appends : Array[String]
  /// Those of them it makes one row of at most.
  priv ones : Array[String]
  priv reads : Array[@plan.GuardedPlan]
  priv rewrites : Array[@plan.RewritePlan]
  priv refuses : Array[@plan.RefusalPlan]
  priv digests : Array[String]
  /// Those that came with groups of columns.
  priv checks : Array[@plan.CheckPlan]
  priv gathered : Gathered
}

///|
fn[I, U] Asks::new(of : String) -> Asks[I, U] {
  {
    of,
    takes: [],
    appends: [],
    ones: [],
    reads: [],
    rewrites: [],
    refuses: [],
    digests: [],
    checks: [],
    gathered: Gathered::new(),
  }
}

///|
fn[I, U, T, K] Asks::add(
  self : Asks[I, U],
  name : String,
  ty : Type[T],
  whose? : @plan.WhosePlan,
  repeats~ : Bool = false,
  missing? : @plan.RefusalPlan,
  seen~ : Bool = false,
  only_noted~ : Bool = false,
  kept? : K,
) -> Field[I, T, K] {
  self.takes.push({
    name,
    ty: ty.plan,
    whose,
    repeats,
    missing,
    seen,
    only_noted,
    holder: None,
    owners: [],
  })
  { of: self.of, hops: [], name, ty, kept, once: false, }
}

///|
/// A value the caller gives. One that names a row is an `arg_id`. `only_noted`: it is kept with what was
/// done and nothing goes by it.
pub fn[I, U, T] Asks::arg(
  self : Asks[I, U],
  name : String,
  ty : Type[T],
  only_noted~ : Bool = false,
) -> Field[I, T, Told] {
  self.add(name, ty, only_noted~)
}

///|
fn[I, U] Asks::change(
  self : Asks[I, U],
  name : String,
  how : (@plan.ItemPlan) -> @plan.ItemPlan,
) -> Unit {
  for i, item in self.takes {
    if item.name == name {
      self.takes[i] = how(item)
    }
  }
}

///|
/// Whose the personal data in this item are, those of a record or a list in it included: `who` is another item, or what it leads to. Of what was
/// `reported` it is put down together with it, so that erasing him clears it, though it was refused or
/// is not done yet. Where there is no such row it is of nobody known, and is told of among what is
/// unfinished.
pub fn[I, U, T, P, K : NamesHim] Asks::held_by(
  self : Asks[I, U],
  what : Field[I, T, Told],
  who : Field[I, Id[P], K],
) -> Field[I, T, Told] {
  let owner = who.owner(shared=false, once=false)
  self.change(what.name, i => { ..i, owners: [..i.owners, owner], })
  what
}

///|
/// The same for something `reported` that does not say who he is: he is the one with this key, as
/// `by=c => [c.phone.told_by(phone)]`. `while_` where the key holds in some states only. Who that is is
/// told when the report comes, and once more when it is done.
pub fn[I, U, T, P] Asks::held_by_one(
  self : Asks[I, U],
  what : Field[I, T, Told],
  entity : Entity[P],
  by~ : (P) -> Array[ToldBy[P, I]],
  while_? : (P) -> InStates[P],
) -> Field[I, T, Told] {
  let by = by(entity.f).map(b => (b.column, b.item))
  let columns = by.map(b => b.0)
  let key = entity.limits.key_of(columns, while_.map(w => w(entity.f).plan()))
  if key < 0 {
    self.gathered.wrong(
      HeldByNoKey,
      "\{self.of}.\{what.name}",
      "is held by the \{entity.plan.name} with (\{columns.join(", ")}), which is not one of its keys: more than one could have the same",
    )
  }
  self.gathered.used.push((self.of, entity.plan))
  let holder : @plan.HolderPlan = { to: entity.plan.name, key, by, }
  self.change(what.name, i => { ..i, holder: Some(holder), })
  what
}

///|
/// A column of a key and the item of a payload it has to be the same as.
pub struct ToldBy[E, I] {
  priv column : String
  priv item : String
}

///|
/// For `held_by_one`: the row in which this column is what was given in that item.
pub fn[E, I, T, K : Stored] Field::told_by(
  self : Field[E, T, K],
  item : Field[I, T, Told],
) -> ToldBy[E, I] {
  { column: self.name, item: item.name, }
}

///|
/// Names a row of another entity, and says whose it has to be. `seen`: the caller tells which version of
/// it he has looked at, with `looked_at`, or is refused with `bad_value`; where it is another by now, the
/// answer is `stale_version`.
pub fn[I, U, R, K] Asks::arg_id(
  self : Asks[I, U],
  name : String,
  to : Name[R],
  whose : Whose[I, R, U, K],
  seen~ : Bool = false,
) -> Field[I, Id[R], K] {
  self.add(name, id_type(to.raw), whose=whose.plan(to), seen~, kept?=whose.kept)
}

///|
/// The same where he may leave it out.
pub fn[I, U, R, K] Asks::arg_id_opt(
  self : Asks[I, U],
  name : String,
  to : Name[R],
  whose : Whose[I, R, U, K],
) -> Field[I, Id[R]?, K] {
  self.add(name, opt(id_type(to.raw)), whose=whose.plan(to), kept?=whose.kept)
}

///|
/// Names several rows. Each has to do, or nothing is done. The same one given twice is refused,
/// unless `may_repeat` says that it may be.
pub fn[I, U, R, K] Asks::arg_ids(
  self : Asks[I, U],
  name : String,
  to : Name[R],
  whose : Whose[I, R, U, K],
  may_repeat~ : Bool = false,
) -> Field[I, Array[Id[R]], K] {
  self.add(
    name,
    list(id_type(to.raw)),
    whose=whose.plan(to),
    repeats=may_repeat,
    kept?=whose.kept,
  )
}

///|
/// Names a row one can walk on from: what it refers to is there too. `whose` as with `arg_id`: where
/// there is none, and where it is not his, the answer is `not_found`. Where it is left out it is
/// anybody's, and `missing` is the answer where there is none. Which of several ways tied him to it is
/// not told here, so they are written as one `mine`.
pub fn[I, U, R] Asks::arg_row(
  self : Asks[I, U],
  name : String,
  to : Name[R],
  whose? : Whose[I, R, U, Told],
  missing? : Refusal,
  on_its_own? : String,
  seen~ : Bool = false,
) -> Field[I, Id[R], Found] {
  let at = "\{self.of}.\{name}"
  let plan : @plan.WhosePlan = match whose {
    None => { to: to.raw, by: Anyones, also: [], on_its_own, }
    Some(whose) => {
      let plan = whose.plan(to)
      if missing is Some(r) && plan.looks() {
        self.gathered.wrong(
          AnswerNeverGiven,
          at,
          "missing=\{r.plan.code} is never the answer: whether the \{to.raw} is there is asked together with whose it is, and both are answered not_found. Leave missing= out; it is for anyones()",
        )
      }
      if on_its_own is Some(_) {
        { ..plan, on_its_own, }
      } else {
        plan
      }
    }
  }
  if missing is None && !plan.looks() {
    self.gathered.wrong(
      NoAnswerWhereNone,
      at,
      "is read through, and nobody says what to answer when that \{to.raw} is not there: missing=..",
    )
  }
  self.add(
    name,
    id_type(to.raw),
    whose=plan,
    missing?=missing.map(r => r.plan),
    seen~,
  )
}

///|
/// The decision makes one row of this entity at most, and that is held to: rules that begin with it are
/// done once, so none of them can meet itself.
pub fn[I, U, E] Asks::appends_one(
  self : Asks[I, U],
  entity : Entity[E],
) -> Appends[I, E] {
  self.ones.push(entity.plan.name)
  self.appends(entity)
}

///|
/// The decision may make rows of this entity.
pub struct Appends[I, E] {
  priv entity : String
  priv mark : Mark
}

///|
pub fn[I, U, E] Asks::appends(
  self : Asks[I, U],
  entity : Entity[E],
) -> Appends[I, E] {
  self.appends.push(entity.plan.name)
  self.gathered.used.push((self.of, entity.plan))
  { entity: entity.plan.name, mark: entity.mark, }
}

///|
/// One of the columns of `E`, where the value it had when it was read is the one that is meant even if
/// this very dispatch goes on to change it, and why.
pub fn[E, T, K : Own] Field::as_read(
  self : Field[E, T, K],
  why~ : String,
) -> Col[E] {
  { name: self.name, as_read: Some(why), }
}

///|
/// The decision may read a row of this entity, these columns of it. From then until the dispatch is
/// over neither the row changes, nor that there is none.
pub struct Protects[I, E] {
  /// The place in `AskPlan::reads`.
  priv place : Int32
  priv entity : String
  priv columns : Array[String]
}

///|
fn[E] as_read_of(columns : Array[Col[E]]) -> Array[(String, String)] {
  columns.filter_map(c => c.as_read.map(why => (c.name, why)))
}

///|
/// `by`: it is looked for by this key, with `one_by`, and not by its id; `while_` where the key holds in
/// some states only.
///
/// A column may be worked out from other rows, and the dispatch may add one more of them. Where a rule adds it, and
/// what was read is another by that, the dispatch stops, unless something that refuses has asked for it since. Where the
/// decision hands it over itself, it knows of it, and it depends on what it has read:
///
/// - `count` and `sum`: it stops all the same. A decision that has found room for one could hand over three. The
///   entity has to say how much it holds, with a check: that asks once more, and lets in what there is room for.
/// - `latest` and `earliest`: nothing is said, also where the row it hands over is that one now.
/// - all the rows, by `protects_set`: nothing is said either. How many there may be is for the entity to say here too.
pub fn[I, U, E] Asks::protects(
  self : Asks[I, U],
  entity : Entity[E],
  columns : (E) -> Array[Col[E]],
  by? : (E) -> Array[Col[E]],
  while_? : (E) -> InStates[E],
) -> Protects[I, E] {
  let columns = columns(entity.f)
  let key = by.map(by => {
    let by = by(entity.f).map(c => c.name)
    let place = entity.limits.key_of(by, while_.map(w => w(entity.f).plan()))
    if place < 0 {
      self.gathered.wrong(
        ReadByNoKey,
        self.of,
        "it reads a \{entity.plan.name} by (\{by.join(", ")}), which is not one of its keys",
      )
    }
    place
  })
  let place = self.reads.length()
  self.reads.push(
    One(
      entity=entity.plan.name,
      key~,
      columns=columns.map(c => c.name),
      as_read=as_read_of(columns),
    ),
  )
  self.gathered.used.push((self.of, entity.plan))
  { place, entity: entity.plan.name, columns: columns.map(c => c.name), }
}

///|
/// All the rows that point at one, the anchor. From when they are read until the dispatch is over no other
/// dispatch lets one come in, leave or change. Where a rule of this one adds one, or changes one by what it
/// was, something that refuses has to ask after that for a count or a sum that counts that very one, or the
/// dispatch stops: one that leaves it out says nothing of it.
pub struct ProtectsSet[I, E, A] {
  priv place : Int32
  priv entity : String
  priv columns : Array[String]
}

///|
/// `where_`: only the rows for which this holds are locked and handed over; the others still cannot come
/// to be such. `may_leave_out`: the columns `except` can leave a row out by. `order_by`: the order they
/// come in, the id last. `may_grow`: what follows from the decision may add one more of them, and why that
/// is right, as where the decision has found room for just that row. What the decision hands over itself it knows of,
/// and nothing is said of it: see `protects`.
pub fn[I, U, E, A, K : Groups] Asks::protects_set(
  self : Asks[I, U],
  entity : Entity[E],
  within~ : (E) -> Field[E, Id[A], K],
  where_? : (Raw[E, I], Event[E, I]) -> Expr[E, I, Bool],
  may_leave_out~ : (E) -> Array[Col[E]] = _ => [],
  order_by~ : (E) -> Array[RowOrder[E]] = _ => [],
  may_grow? : String,
  columns : (E) -> Array[Col[E]],
) -> ProtectsSet[I, E, A] {
  let columns = columns(entity.f)
  let place = self.reads.length()
  self.reads.push(
    All(
      entity=entity.plan.name,
      within=within(entity.f).name,
      where_=where_.map(w => w({ row: Line, }, { unit: (), }).ast),
      may_leave_out=may_leave_out(entity.f).map(c => c.name),
      order=order_by(entity.f).map(o => (o.column, o.up)),
      columns=columns.map(c => c.name),
      as_read=as_read_of(columns),
      may_grow~,
    ),
  )
  self.gathered.used.push((self.of, entity.plan))
  { place, entity: entity.plan.name, columns: columns.map(c => c.name), }
}

///|
/// The decision reads the old version of a row and hands over a new one, which a rule writes with
/// `rewrite`.
pub struct Rewrites[I, E] {
  /// The place in `AskPlan::rewrites`.
  priv place : Int32
  priv entity : String
  priv columns : Array[String]
  priv mark : Mark
}

///|
/// These columns make the version: all of them are handed over. `blind`: why the caller cannot tell
/// which version he has looked at.
pub fn[I, U, E] Asks::rewrites(
  self : Asks[I, U],
  entity : Entity[E],
  columns : (E) -> Array[Col[E]],
  blind? : String,
) -> Rewrites[I, E] {
  let columns = columns(entity.f).map(c => c.name)
  let place = self.rewrites.length()
  self.rewrites.push({ entity: entity.plan.name, columns, blind, })
  self.gathered.used.push((self.of, entity.plan))
  { place, entity: entity.plan.name, columns, mark: entity.mark, }
}

///|
/// The decision may refuse with this.
pub struct Refuses[I] {
  priv plan : @plan.RefusalPlan
}

///|
pub fn[I, U] Asks::refuses(self : Asks[I, U], with_ : Refusal) -> Refuses[I] {
  self.refuses.push(with_.plan)
  { plan: with_.plan, }
}

///|
/// The decision may make digests with this key.
pub struct Digests[I] {
  priv name : String
}

///|
pub fn[I, U] Asks::digests(self : Asks[I, U], key : DigestKey) -> Digests[I] {
  self.digests.push(key.name)
  { name: key.name, }
}

///|
/// Several values told as one: a line of an order. `f` holds its items and `ty` is its type.
pub struct Record[L] {
  f : L
  ty : Type[Args[L]]
}

///|
/// The values of a record.
pub struct Args[L] {
  priv values : @plan.Cells
  /// Where these are the payload of a decision: what it looks at is noted there.
  priv port : &@code.Port?
  /// What it has to be, where it was made in code and is not.
  priv wrong : String?
}

///|
/// `who` may give it: whose the rows are that it names is asked of him. Where no item asks that, say
/// `anyone`, and it can be used everywhere. `checks`: what holds among its items.
pub fn[L, U] record(
  who : Who[U],
  items : (Asks[L, U]) -> L,
  checks~ : (L) -> Array[Check[L]] = _ => [],
) -> Record[L] {
  let a : Asks[L, U] = Asks::new(@plan.RECORD)
  let f = items(a)
  {
    f,
    ty: {
      plan: Record({
        who: who.plan,
        items: a.takes.copy(),
        checks: [..a.checks, ..checks(f).map(c => c.plan)],
        unfit: a.gathered.unfit.copy(),
      }),
      enc: args => {
        if args.wrong is Some(wanted) {
          raise BadValue(wanted)
        }
        One(args.values)
      },
      dec: v => {
        if v is One(values) {
          { values, port: None, wrong: None, }
        } else {
          raise BadValue("a record")
        }
      },
    },
  }
}

///|
/// The same thing asked twice is done once.
pub struct OnceFor[I] {
  priv make : (I) -> @plan.OncePlan
}

///|
/// The same caller with the same values here: the second time he has the answer of the first. Another
/// payload with them is refused as `replay_mismatch`.
pub fn[I] once_per(columns : (I) -> Array[Col[I]]) -> OnceFor[I] {
  { make: i => PerCaller(columns(i).map(c => c.name)), }
}

///|
/// Something that has happened outside and is told of. That it was received is kept first, and stays
/// where it could not be done. `columns` tell which thing it was, not which message. `sent_as`: what
/// belongs to the message alone and may differ when it is sent again; everything else has to be the
/// same, or somebody has to look at both.
///
/// What is received first is done first, as far as the clocks tell: two that are received in the same
/// moment, or by two machines whose clocks differ, may be done the other way round. Where it matters which
/// of them happened first, let them say when it happened, and have the rules ask that.
pub fn[I] reported(
  columns : (I) -> Array[Col[I]],
  sent_as~ : (I) -> Array[Col[I]] = _ => [],
) -> OnceFor[I] {
  {
    make: i => {
      Reported(columns(i).map(c => c.name), sent_as=sent_as(i).map(c => c.name))
    },
  }
}

///|
/// What has to hold of a row before anything is done.
pub struct Need[I] {
  priv plan : @plan.NeedPlan
  priv bag : Bag
}

///|
/// It is found and locked as a rule finds its own. `as_read`: this very dispatch may go on to change
/// what was asked, and why the value from before is the one that is meant.
pub fn[H, I] need(
  entity : Entity[H],
  find : (Event[H, I]) -> Target[H, I],
  cond : (Host[H, I], Event[H, I]) -> Expr[H, I, Bool],
  or_refuse~ : Refusal,
  as_read? : String,
) -> Need[I] {
  let (find, bag) = (find({ unit: (), }).find)(entity.limits)
  {
    plan: {
      entity: entity.plan.name,
      find,
      cond: cond({ unit: (), }, { unit: (), }).ast,
      or_refuse: or_refuse.plan,
      as_read,
    },
    bag: { ..bag, used: [entity.plan, ..bag.used], },
  }
}

///|
/// What the caller is told once it is done.
pub struct Outcome[S] {
  priv plan : @plan.OutcomePlan
  priv dec : (@plan.Value?) -> S raise BadValue
  priv used : Array[@plan.EntityPlan]
}

///|
/// The state of the one row it has made.
pub fn[E, S : State] Entity::outcome(
  self : Entity[E],
  column : (E) -> Field[E, S, Staged],
) -> Outcome[S] {
  let f = column(self.f)
  {
    plan: StateOf(entity=self.plan.name, column=f.name),
    dec: v => {
      guard v is Some(v) else { raise BadValue("a state") }
      (f.ty.dec)(v)
    },
    used: [self.plan],
  }
}

///|
/// The state of a row, or that only its id can be told.
pub(all) enum OrNumber[S] {
  Told(S)
  OnlyNumber
}

///|
/// The same where the row may have been there before, for its key `replays`. Then its state is told only
/// to somebody who may see it, and only where nothing was written.
pub fn[E, S : State] Entity::outcome_or_number(
  self : Entity[E],
  column : (E) -> Field[E, S, Staged],
) -> Outcome[OrNumber[S]] {
  let f = column(self.f)
  {
    plan: StateOrNumber(entity=self.plan.name, column=f.name),
    dec: v => if v is Some(v) { Told((f.ty.dec)(v)) } else { OnlyNumber },
    used: [self.plan],
  }
}

///|
/// A state the caller need not be told of.
pub struct Ignored {
  priv entity : String
  priv column : String
}

///|
pub fn[E, S : State] Field::ignored(self : Field[E, S, Staged]) -> Ignored {
  { entity: self.of, column: self.name, }
}

///|
/// That it is done, and nothing else. Where it makes a row that can be born in more than one state, that
/// one is named in `ignoring`.
pub fn done(ignoring~ : Array[Ignored] = []) -> Outcome[Unit] {
  {
    plan: Done(ignoring=ignoring.map(i => (i.entity, i.column))),
    dec: _ => (),
    used: [],
  }
}

///|
/// Something a caller of one kind can ask to be done. `S` is what he is told once it is.
pub struct Interaction[I, S, U] {
  name : String
  /// What `asks` declared.
  f : I
  priv plan : @plan.AskPlan
  priv gathered : Gathered
  priv dec : (@plan.Value?) -> S raise BadValue
}

///|
/// `checks` hold among what is given. `needs` hold of rows before anything is done. `decide` hands over
/// new rows, from what it has declared to read; it may be run several times, so it does nothing to the
/// world outside. `does`: the rules, which have what was given as `Event` and who calls as the second.
pub fn[I, S, U] interaction(
  name : String,
  who~ : Who[U],
  outcome~ : Outcome[S],
  asks : (Asks[I, U]) -> I,
  once? : OnceFor[I],
  checks~ : (I) -> Array[Check[I]] = _ => [],
  needs~ : (I, Me[I, U]) -> Array[Need[I]] = (_, _) => [],
  decide? : async (Ctx[I, U], Args[I], I) -> Array[NewRow[I]],
  does~ : (I, Me[I, U]) -> Array[Step[I]] = (_, _) => [],
) -> Interaction[I, S, U] {
  let a : Asks[I, U] = Asks::new(name)
  let i = asks(a)
  let into = a.gathered
  into.used.append(outcome.used.map(e => (name, e)))
  let needs = needs(i, { unit: (), })
  needs.each(n => into.add(name, n.bag))
  if decide is Some(decide) {
    let me = who.plan.of.map(e => e.name)
    let ones = a.ones.copy()
    into.codes[Decide(name)] = Decide(async fn(port, values) {
      let given = decide(
        { port, me, },
        { values, port: Some(port), wrong: None, },
        i,
      ).map(r => r.given)
      for one in ones {
        let mut n = 0
        for g in given {
          if g is Append(_, entity~, ..) && entity == one {
            n += 1
          }
        }
        if n > 1 {
          raise @code.Misused(
            "it says it makes one \{one} at most, and hands over \{n}",
          )
        }
      }
      given
    })
  }
  let plan : @plan.AskPlan = {
    name,
    who: who.plan,
    // Copies: whoever kept the `Asks` cannot change what was declared.
    items: a.takes.copy(),
    checks: [..a.checks, ..checks(i).map(c => c.plan)],
    needs: needs.map(n => n.plan),
    once: once.map(o => (o.make)(i)),
    outcome: outcome.plan,
    appends: a.appends.copy(),
    ones: a.ones.copy(),
    reads: a.reads.copy(),
    rewrites: a.rewrites.copy(),
    refuses: a.refuses.copy(),
    digests: a.digests.copy(),
    steps: into.steps(name, does(i, { unit: (), })),
    decides: decide is Some(_),
  }
  { name, f: i, plan, gathered: into, dec: outcome.dec, }
}

///|
pub fn[I, S, U] Interaction::part(self : Interaction[I, S, U]) -> Part {
  Part::of(Interaction(self.plan), self.gathered)
}

///|
/// The payload with its types taken off. Only a package of the framework can ask.
pub fn[I, S, U] Interaction::payload(
  self : Interaction[I, S, U],
  cells : Array[Cell[Plain, Plain, I]],
  _cap : @kernel.Cap,
) -> @plan.Cells raise {
  values_of(self.name, cells)
}

///|
/// What the caller is told, from the state of the row; none where only its id may be told. Only a package
/// of the framework can ask.
pub fn[I, S, U] Interaction::told(
  self : Interaction[I, S, U],
  state : @plan.Value?,
  _cap : @kernel.Cap,
) -> S raise BadValue {
  (self.dec)(state)
}

///|
/// Which version of a row he names he has looked at.
pub struct Looked[I] {
  priv item : String
  priv version : String
}

///|
/// The row this item names was looked at in this version. The item has to ask for it, by `seen=true`.
pub fn[I, R, K] Field::looked_at(
  self : Field[I, Id[R], K],
  version : Version[R],
) -> Looked[I] {
  { item: self.path().text(), version: version.raw, }
}

///|
/// The versions by the names of the items. Only a package of the framework can ask.
pub fn[I, S, U] Interaction::looked(
  self : Interaction[I, S, U],
  all : Array[Looked[I]],
  _cap : @kernel.Cap,
) -> Map[String, String] raise BadValue {
  let out : Map[String, String] = Map([])
  for one in all {
    guard !out.contains(one.item) else {
      raise BadValue("\{self.name}: one version of \{one.item}")
    }
    out[one.item] = one.version
  }
  out
}

///|
/// What it says, with the types taken off: whoever is handed an interaction sees by it whether it is the
/// one a module holds. Only a package of the framework can ask.
pub fn[I, S, U] Interaction::plan(
  self : Interaction[I, S, U],
  _cap : @kernel.Cap,
) -> @plan.AskPlan {
  self.plan
}
