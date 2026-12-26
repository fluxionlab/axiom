// How data gets out: a query under policies, and waiting for the one row of it.

///|
/// An argument of a query.
#warnings("-unused_field")
pub struct Given {
  priv unit : Unit
}

///|
/// Something a query hands over.
#warnings("-unused_field")
pub struct Shown {
  priv unit : Unit
}

///|
/// `until` of a wait asks what the query hands over.
pub impl Readable for Shown

///|
/// Whether he may see it. Not seeing it is not the same as its being empty, so what is done then is
/// written.
#derive(Eq, Debug)
pub(all) enum Visible[T] {
  Visible(T)
  Hidden
}

///|
/// Declares what a query is given and what it hands over. It is had only while the query is
/// declared.
pub struct Wants[Q, E] {
  priv of : String
  priv query : String
  priv args : Array[@plan.ArgPlan]
  priv shows : Array[@plan.ShowPlan]
}

///|
fn[Q, E, T] Wants::give(
  self : Wants[Q, E],
  name : String,
  ty : Type[T],
  visible_by : Array[@plan.PolicyPlan]?,
) -> Field[Q, T, Given] {
  self.args.push({ name, ty: ty.plan, visible_by, })
  { of: self.query, hops: [], name, ty, kept: None, once: false, }
}

///|
/// An argument. One that may be left out has the type `opt(…)`, and leaving it out is said.
pub fn[Q, E, T] Wants::arg(
  self : Wants[Q, E],
  name : String,
  ty : Type[T],
) -> Field[Q, T, Given] {
  self.give(name, ty, None)
}

///|
fn[R] plans(under : Array[Grant[R]]?) -> Array[@plan.PolicyPlan]? {
  under.map(all => all.map(g => g.plan))
}

///|
/// The id of a row. Anybody's, as the rows that come back go by the policies of the query. With
/// `visible_by`, a row he sees by none of these is answered with `not_found`, so that it can be told
/// from a page with nothing on it.
pub fn[Q, E, R] Wants::arg_id(
  self : Wants[Q, E],
  name : String,
  to : Name[R],
  visible_by? : Array[Grant[R]],
) -> Field[Q, Id[R], Given] {
  self.give(name, id_type(to.raw), plans(visible_by))
}

///|
/// The same where it may be left out.
pub fn[Q, E, R] Wants::arg_id_opt(
  self : Wants[Q, E],
  name : String,
  to : Name[R],
  visible_by? : Array[Grant[R]],
) -> Field[Q, Id[R]?, Given] {
  self.give(name, opt(id_type(to.raw)), plans(visible_by))
}

///|
/// Several ids, to fetch once more what was fetched before.
pub fn[Q, E, R] Wants::arg_ids(
  self : Wants[Q, E],
  name : String,
  to : Name[R],
  visible_by? : Array[Grant[R]],
) -> Field[Q, Array[Id[R]], Given] {
  self.give(name, list(id_type(to.raw)), plans(visible_by))
}

///|
fn[Q, E, T] Wants::show(
  self : Wants[Q, E],
  name : String,
  ty : Type[T],
  what : @plan.ShowWhat,
) -> Field[Q, T, Shown] {
  self.shows.push({ name, what, })
  { of: self.query, hops: [], name, ty, kept: None, once: false, }
}

///|
/// The id of the row, under the name `id`.
pub fn[Q, E] Wants::id(self : Wants[Q, E]) -> Field[Q, Id[E], Shown] {
  self.show("id", id_type(self.of), Id)
}

///|
/// Which version of the row it is, under the name `version`: for a dispatch that is only to go through as
/// long as nobody else has written the row.
pub fn[Q, E] Wants::version(self : Wants[Q, E]) -> Field[Q, Version[E], Shown] {
  self.show("version", version_type(), Version(None))
}

///|
/// The same of the row this reference leads to, one step or several from the row. Every policy of the
/// query has to show the reference.
pub fn[Q, E, R, K : Readable] Wants::version_of(
  self : Wants[Q, E],
  name : String,
  f : Field[E, Id[R], K],
) -> Field[Q, Version[R], Shown] {
  self.show(name, version_type(), Version(Some(f.path())))
}

///|
/// The same where there may be no such row.
pub fn[Q, E, R, K : Readable] Wants::version_of_opt(
  self : Wants[Q, E],
  name : String,
  f : Field[E, Id[R]?, K],
) -> Field[Q, Version[R]?, Shown] {
  self.show(name, opt(version_type()), Version(Some(f.path())))
}

///|
/// A column. Every policy of the query has to show it.
pub fn[Q, E, T, K : Readable] Wants::shows(
  self : Wants[Q, E],
  name : String,
  f : Field[E, T, K],
) -> Field[Q, T, Shown] {
  self.show(name, f.ty, Column(f.path(), if_visible=false))
}

///|
/// A column only some of the policies show: it is `Visible(value)` or `Hidden`.
pub fn[Q, E, T, K : Readable] Wants::shows_if_visible(
  self : Wants[Q, E],
  name : String,
  f : Field[E, T, K],
) -> Field[Q, Visible[T], Shown] {
  self.show(name, visible(f.ty), Column(f.path(), if_visible=true))
}

///|
fn[T] visible(t : Type[T]) -> Type[Visible[T]] {
  {
    plan: t.plan,
    enc: v => {
      match v {
        Visible(x) => Many([(t.enc)(x)])
        Hidden => Many([])
      }
    },
    dec: v => {
      match v {
        Many([x]) => Visible((t.dec)(x))
        Many([]) => Hidden
        _ => raise BadValue("a value he may see or not")
      }
    },
  }
}

///|
/// The arguments, in the condition and the order of a query.
#warnings("-unused_field")
pub struct QueryArgs[E, Q] {
  priv unit : Unit
}

///|
#alias("_[_]")
pub fn[E, Q, T] QueryArgs::at(
  _self : QueryArgs[E, Q],
  f : Field[Q, T, Given],
) -> Expr[E, Q, T] {
  { ast: Arg(f.name, f.ty.plan), }
}

///|
/// The condition where the argument is given. Where it is left out the condition counts as not
/// written, be it under `&`, `|` or `negate`.
pub fn[E, Q, T] QueryArgs::if_given(
  _self : QueryArgs[E, Q],
  f : Field[Q, T?, Given],
  then : (Expr[E, Q, T]) -> Expr[E, Q, Bool],
) -> Expr[E, Q, Bool] {
  { ast: IfGiven(f.name, then({ ast: Arg(f.name, f.ty.plan), }).ast), }
}

///|
/// The id is one of those in the argument.
pub fn[E, Q, R] Expr::in_list(
  self : Expr[E, Q, Id[R]],
  all : Expr[E, Q, Array[Id[R]]],
) -> Expr[E, Q, Bool] {
  two(In, self, all)
}

///|
/// A column only some of the policies show, to filter or to order by: in a row where he may not see
/// it, it counts as `hidden`.
pub fn[E, Q, T, K : Readable] Line::visible_or(
  _self : Line[E, Q],
  f : Field[E, T, K],
  hidden~ : Expr[E, Q, T],
) -> Expr[E, Q, T] {
  { ast: Apply(OrHidden, [Cell(Line, f.path()), hidden.ast]), }
}

///|
/// One of the things rows are ordered by.
pub struct Sort[E, V] {
  priv plan : @plan.SortPlan
}

///|
pub fn[E, V, T : Same] Expr::asc(self : Expr[E, V, T]) -> Sort[E, V] {
  { plan: { by: self.ast, desc: false, }, }
}

///|
pub fn[E, V, T : Same] Expr::desc(self : Expr[E, V, T]) -> Sort[E, V] {
  { plan: { by: self.ast, desc: true, }, }
}

///|
/// In which order the rows come.
pub struct Order[E, V] {
  priv plan : @plan.OrderPlan
}

///|
/// Rows that are alike in all of these come in the order of their ids.
pub fn[E, V] sorted(by : Array[Sort[E, V]]) -> Order[E, V] {
  { plan: Sorted(by.map(s => s.plan)), }
}

///|
/// The caller chooses among orders that are declared. `all` lists every value the argument can have.
pub fn[E, Q, C : Choice] QueryArgs::choose(
  _self : QueryArgs[E, Q],
  f : Field[Q, C, Given],
  all~ : Array[C],
  each : (C) -> Array[Sort[E, Q]],
) -> Order[E, Q] {
  { plan: Chosen(f.name, all.map(c => (c.text(), each(c).map(s => s.plan)))), }
}

///|
/// The rows nearest to a point come first. `may_miss`: found by an index, which may leave out some
/// that are nearer. Not there yet: an application that says it does not open.
pub fn[E, V] nearest(
  column : Expr[E, V, Vector],
  to~ : Expr[E, V, Vector],
  may_miss~ : Bool = false,
) -> Order[E, V] {
  { plan: Nearest(column.ast, to=to.ast, may_miss~), }
}

///|
/// A query. There is no other way data gets out.
pub struct Query[Q] {
  name : String
  f : Q
  priv plan : @plan.QueryPlan
}

///|
/// `under`: the policies it goes by. What the caller might see by others does not count here.
/// `at_most`: how many rows it hands over at a time.
///
/// What the rows are chosen and ordered by, a constant condition too, can be told from what comes back.
/// So every policy has to show those columns as well, or the application is not opened. Where only some
/// rows are for him, as those that are not deleted, `allows` of the policy says so; `visible_or` says what
/// counts where he may not see the column. What hangs on an argument that may be left out, or on the order
/// he chooses, is asked once he gives it: `filter_not_allowed` where he does not see the column.
///
/// Under a policy that shows nothing it hands over no rows: it has no shows and is only counted.
pub fn[Q, E] query(
  name : String,
  of~ : Entity[E],
  under~ : Array[Grant[E]],
  at_most~ : Int32,
  wants : (Wants[Q, E]) -> Q,
  where_~ : (Line[E, Q], QueryArgs[E, Q], Q) -> Expr[E, Q, Bool] = (_, _, _) => {
    lit(true)
  },
  order~ : (Line[E, Q], QueryArgs[E, Q], Q) -> Order[E, Q] = (_, _, _) => {
    sorted([])
  },
) -> Query[Q] {
  let w : Wants[Q, E] = { of: of.name.raw, query: name, args: [], shows: [], }
  let f = wants(w)
  let line : Line[E, Q] = { unit: (), }
  let args : QueryArgs[E, Q] = { unit: (), }
  {
    name,
    f,
    plan: {
      name,
      entity: of.name.raw,
      under: under.map(g => g.plan),
      // Copies: whoever kept the `Wants` cannot change what was declared.
      args: w.args.copy(),
      shows: w.shows.copy(),
      where_: where_(line, args, f).ast,
      order: order(line, args, f).plan,
      at_most,
      on_record: false,
    },
  }
}

///|
/// Every row it hands over is put on record, not only the columns that are always.
pub fn[Q] Query::on_record(self : Query[Q]) -> Query[Q] {
  { ..self, plan: { ..self.plan, on_record: true, }, }
}

///|
/// A query that is in no module cannot be asked.
pub fn[Q] Query::part(self : Query[Q]) -> Part {
  Part::of(Query(self.plan), Gathered::new())
}

///|
/// What it says, with the types taken off. Only a package of the framework can ask.
pub fn[Q] Query::plan(self : Query[Q], _cap : @kernel.Cap) -> @plan.QueryPlan {
  self.plan
}

///|
/// A row a query has handed over. Only what the query shows can be had from it.
pub struct Got[Q] {
  priv query : String
  priv values : Map[String, @plan.Value]
}

///|
/// Two queries may hand over the same `Q`. What is shown by one is not looked for in a row of the
/// other: that is an error, and never an empty value.
#alias("_[_]")
pub fn[Q, T] Got::at(self : Got[Q], f : Field[Q, T, Shown]) -> T raise BadValue {
  guard f.of == self.query && self.values.get(f.name) is Some(v) else {
    raise BadValue("\{f.name} of \{self.query}, not of \{f.of}")
  }
  (f.ty.dec)(v)
}

///|
/// A row as it was read: the values by the names of the shows, and those that only some may see in a
/// list, which is empty where he may not. Only a package of the framework can make one.
pub fn[Q] Query::got(
  self : Query[Q],
  values : Map[String, @plan.Value],
  _cap : @kernel.Cap,
) -> Got[Q] {
  { query: self.name, values, }
}

///|
/// Waiting for the one row of a query to come to something.
pub struct Wait[Q] {
  name : String
  query : Query[Q]
  priv plan : @plan.WaitPlan
}

///|
/// `until` asks what the query hands over, and nothing else: he cannot wait for what he may not see.
pub fn[Q] wait(
  name : String,
  on~ : Query[Q],
  until~ : (Line[Q, Q]) -> Expr[Q, Q, Bool],
) -> Wait[Q] {
  {
    name,
    query: on,
    plan: { name, query: on.plan, until: until({ unit: (), }).ast, },
  }
}

///|
/// The query it waits on is a part of its own.
pub fn[Q] Wait::part(self : Wait[Q]) -> Part {
  Part::of(Wait(self.plan), Gathered::new())
}

///|
/// What it says, with the types taken off. Only a package of the framework can ask.
pub fn[Q] Wait::plan(self : Wait[Q], _cap : @kernel.Cap) -> @plan.WaitPlan {
  self.plan
}

///|
/// How a wait has ended. All three are to be expected.
pub(all) enum Waited[Q] {
  Ready(Got[Q])
  /// The time is up; the row as it was last seen.
  NotYet(Got[Q])
  /// There is no such row, or he does not see it.
  NotThere
}
