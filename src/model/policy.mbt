// Who may see what. There is no default that lets anything through: what no policy shows is not
// seen, and a query names the policies it goes by.

///|
/// A column a policy shows.
pub struct See[E] {
  priv plan : @plan.SeePlan
}

///|
/// Shows this column: one of the row itself, or one its references lead to. The policies of the
/// entity over there do not come along by themselves.
pub fn[E, T, K : Readable] Field::see(self : Field[E, T, K]) -> See[E] {
  { plan: { path: self.path(), even_if_hidden: None, }, }
}

///|
/// The policies over there go by the state of that row, and here it is shown whatever that is, for
/// this reason. After its owner was erased it is gone here too.
pub fn[E] See::even_if_hidden(self : See[E], why~ : String) -> See[E] {
  { plan: { ..self.plan, even_if_hidden: Some(why), }, }
}

///|
/// A policy: who, which rows, which columns of them.
pub struct Grant[E] {
  priv plan : @plan.PolicyPlan
}

///|
/// `allows` is always written, also where everybody may see every row. `shows` may be empty: then the
/// rows can be counted and none is handed over.
///
/// `only_by`: for whoever has the value already, as when somebody is looked for by his telephone
/// number. A query under this policy has to ask that each of these is equal to an argument.
pub fn[E, U] grant(
  name : String,
  of~ : Entity[E],
  to~ : Who[U],
  allows~ : (Line[E, Reader], Me[Reader, U]) -> Expr[E, Reader, Bool],
  shows~ : (E) -> Array[See[E]],
  only_by~ : (E) -> Array[See[E]] = _ => [],
) -> Grant[E] {
  {
    plan: {
      name,
      entity: of.name.raw,
      who: to.plan,
      where_: allows({ unit: (), }, { unit: (), }).ast,
      shows: shows(of.f).map(s => s.plan),
      only_by: only_by(of.f).map(s => s.plan.path),
      only_to_exclude: false,
    },
  }
}

///|
/// It is there to leave rows out, as those of somebody who has blocked the caller: it stands only in
/// a `has_visible` that is negated, and nothing is seen by it.
pub fn[E] Grant::only_to_exclude(self : Grant[E]) -> Grant[E] {
  { plan: { ..self.plan, only_to_exclude: true, }, }
}

///|
/// What it says, with the types taken off. Only a package of the framework can ask.
pub fn[E] Grant::plan(self : Grant[E], _cap : @kernel.Cap) -> @plan.PolicyPlan {
  self.plan
}

///|
/// A row of another table, inside the condition by which it is looked for.
pub struct Other[E, V, R] {
  priv number : Int32
}

///|
#alias("_[_]")
pub fn[E, V, R, T, K : Readable] Other::at(
  self : Other[E, V, R],
  f : Field[R, T, K],
) -> Expr[E, V, T] {
  { ast: Cell(Beside(self.number), f.path()), }
}

///|
pub fn[E, V, R] Other::id(self : Other[E, V, R]) -> Expr[E, V, Id[R]] {
  { ast: IdOf(Beside(self.number)), }
}

///|
pub fn[E, V, R] Other::holds(
  self : Other[E, V, R],
  c : Condition[R],
) -> Expr[E, V, Bool] {
  { ast: c.on(Beside(self.number), []), }
}

///|
fn[E, V, R] beside(
  asked : @plan.Asked,
  entity : String,
  under : Array[Grant[R]]?,
  at : @plan.Path?,
  where_ : (Other[E, V, R]) -> Expr[E, V, Bool],
) -> @plan.Ast {
  // Asked once to see how deep it goes, so that no row in there has the number of this one.
  let mut number = 0
  where_({ number, }).ast.walk(x => {
    if x is Beside(b) && b.number >= number {
      number = b.number + 1
    }
  })
  Beside({
    asked,
    entity,
    number,
    under: under.map(all => all.map(g => g.plan)),
    at,
    where_: where_({ number, }).ast,
  })
}

///|
/// Whether there is such a row in another table. Only a policy has it: it is itself the ground on
/// which something is seen, so no other policy stands above what it reads.
pub fn[E, R] Line::has(
  _self : Line[E, Reader],
  of : Entity[R],
  where_ : (Other[E, Reader, R]) -> Expr[E, Reader, Bool],
) -> Expr[E, Reader, Bool] {
  { ast: beside(There, of.name.raw, None, None, where_), }
}

///|
/// The entity all of these are about.
fn[R] of_all(under : Array[Grant[R]]) -> String {
  match under {
    [first, ..] => first.plan.entity
    [] => ""
  }
}

///|
/// Whether there is such a row in another table that the caller sees by one of these policies.
pub fn[E, V, R] Line::has_visible(
  _self : Line[E, V],
  under : Array[Grant[R]],
  where_ : (Other[E, V, R]) -> Expr[E, V, Bool],
) -> Expr[E, V, Bool] {
  { ast: beside(There, of_all(under), Some(under), None, where_), }
}

///|
/// How many such rows the caller sees by these policies.
pub fn[E, V, R] Line::count_visible(
  _self : Line[E, V],
  under : Array[Grant[R]],
  where_ : (Other[E, V, R]) -> Expr[E, V, Bool],
) -> Expr[E, V, Int64] {
  { ast: beside(HowMany, of_all(under), Some(under), None, where_), }
}

///|
/// Whether the caller sees the row this reference points at, by one of these policies. Pointing at
/// none counts as not seeing it. It is how a policy goes along with those of the other entity: a
/// `has_visible` written by hand might be about another row.
pub fn[E, V, T : Refers, K : Readable, R] Line::visible_at(
  _self : Line[E, V],
  link : Field[E, T, K],
  under : Array[Grant[R]],
) -> Expr[E, V, Bool] {
  let path = link.path()
  let entity = path.ty.points_to().unwrap_or("")
  let same : (Other[E, V, R]) -> Expr[E, V, Bool] = x => {
    ast: Apply(Equal, [x.id().ast, Cell(Line, path)]),
  }
  { ast: beside(There, entity, Some(under), Some(path), same), }
}
