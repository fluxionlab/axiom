///|
/// Computes a `T`. `H` is the row it is about and `V` the declaration it is written in, so what
/// belongs to one declaration cannot be used in another.
pub struct Expr[H, V, T] {
  priv ast : @plan.Ast
}

///|
/// `V` where nothing caused the condition: a limit, and when a caller still counts.
#warnings("-unused_field")
pub struct Plain {
  priv unit : Unit
}

///|
/// `V` inside a condition with a name. No other handle has it, so neither the caller nor a row of
/// another declaration can be brought in.
#warnings("-unused_field")
pub struct Named {
  priv unit : Unit
}

///|
/// `V` where rows are read: a policy, and whose row a payload names.
#warnings("-unused_field")
pub struct Reader {
  priv unit : Unit
}

///|
/// The row a rule, a limit or a named condition is about, as it is under its lock.
#warnings("-unused_field")
pub struct Host[H, V] {
  priv unit : Unit
}

///|
#alias("_[_]")
pub fn[H, V, T, K : InRule] Host::at(
  _self : Host[H, V],
  f : Field[H, T, K],
) -> Expr[H, V, T] {
  { ast: Cell(Host, f.path()), }
}

///|
pub fn[H, V] Host::id(_self : Host[H, V]) -> Expr[H, V, Id[H]] {
  { ast: IdOf(Host), }
}

///|
/// The moment it is done, the same everywhere in one dispatch. Where another system tells of what has
/// happened, some time may have gone by since: there use `received`, or say with `even_late` why the
/// moment it is done is the one that counts.
pub fn[H, V] Host::now(
  _self : Host[H, V],
  even_late? : String,
) -> Expr[H, V, Time] {
  { ast: moment(even_late), }
}

///|
fn moment(even_late : String?) -> @plan.Ast {
  match even_late {
    Some(why) => EvenLate(why)
    None => Now
  }
}

///|
/// The moment what is being done was received. Where nothing was, it is `now`.
pub fn[H, V] Host::received(_self : Host[H, V]) -> Expr[H, V, Time] {
  { ast: Received, }
}

///|
/// It was made in this very dispatch, as where `or_born` found none.
pub fn[H, V] Host::newborn(_self : Host[H, V]) -> Expr[H, V, Bool] {
  { ast: Newborn(Host), }
}

///|
/// The same row where many are filtered at once. What is computed in it can be asked as what is given.
pub struct Raw[H, V] {
  /// `Line`, or `Host` where the row is one that would come into a set.
  priv row : @plan.Row
}

///|
#alias("_[_]")
pub fn[H, V, T, K : Stored] Raw::at(
  self : Raw[H, V],
  f : Field[H, T, K],
) -> Expr[H, V, T] {
  { ast: Cell(self.row, f.path()), }
}

///|
pub fn[H, V] Raw::id(self : Raw[H, V]) -> Expr[H, V, Id[H]] {
  { ast: IdOf(self.row), }
}

///|
pub fn[H, V] Raw::holds(self : Raw[H, V], c : Condition[H]) -> Expr[H, V, Bool] {
  { ast: c.on(self.row, []), }
}

///|
/// The row that caused the rule, as it is now.
#warnings("-unused_field")
pub struct Event[H, V] {
  priv unit : Unit
}

///|
#alias("_[_]")
pub fn[H, V, T, K : InEvent] Event::at(
  _self : Event[H, V],
  f : Field[V, T, K],
) -> Expr[H, V, T] {
  { ast: Cell(Event, f.path()), }
}

///|
/// What a column held when the row caused the rule. Other rules may have changed it since.
pub fn[H, V, T, K : Settable] Event::was(
  _self : Event[H, V],
  f : Field[V, T, K],
) -> Expr[H, V, T] {
  { ast: Cell(Was, f.path()), }
}

///|
pub fn[H, V] Event::id(_self : Event[H, V]) -> Expr[H, V, Id[V]] {
  { ast: IdOf(Event), }
}

///|
/// As `Host::now`.
pub fn[H, V] Event::now(
  _self : Event[H, V],
  even_late? : String,
) -> Expr[H, V, Time] {
  { ast: moment(even_late), }
}

///|
pub fn[H, V] Event::received(_self : Event[H, V]) -> Expr[H, V, Time] {
  { ast: Received, }
}

///|
/// The host after the change. Only what a rule gives birth to can ask it.
#warnings("-unused_field")
pub struct After[H, V] {
  priv unit : Unit
}

///|
#alias("_[_]")
pub fn[H, V, T, K : Stored] After::at(
  _self : After[H, V],
  f : Field[H, T, K],
) -> Expr[H, V, T] {
  { ast: Cell(After, f.path()), }
}

///|
/// A row that is read: by a policy, by a query, or to tell whose the row is that a payload names.
/// Unlike `Host`, it can ask what a changeable reference points at now.
#warnings("-unused_field")
pub struct Line[E, V] {
  priv unit : Unit
}

///|
#alias("_[_]")
pub fn[E, V, T, K : Readable] Line::at(
  _self : Line[E, V],
  f : Field[E, T, K],
) -> Expr[E, V, T] {
  { ast: Cell(Line, f.path()), }
}

///|
pub fn[E, V] Line::id(_self : Line[E, V]) -> Expr[E, V, Id[E]] {
  { ast: IdOf(Line), }
}

///|
pub fn[E, V] Line::now(_self : Line[E, V]) -> Expr[E, V, Time] {
  { ast: Now, }
}

///|
/// There is such a row in another table: `row.has(block, b => ..)`. Whether it is about this row is
/// for the condition to say. `where_` may be called more than once. Every row there counts, also one the
/// caller may not see, so only a policy can say it: a query says `has_visible`.
pub fn[E, R] Line::has(
  _self : Line[E, Reader],
  of : Entity[R],
  where_ : (Other[E, Reader, R]) -> Expr[E, Reader, Bool],
) -> Expr[E, Reader, Bool] {
  { ast: beside(of.name.raw, Some(of.plan), row => where_({ row, }).ast), }
}

///|
/// The number of the row has to differ from every one inside the condition, and those are not known
/// before the condition is there: the first time round tells how many there are.
fn beside(
  of : String,
  used : @plan.EntityPlan?,
  where_ : (@plan.Row) -> @plan.Ast,
) -> @plan.Ast {
  let number = where_(Beside(0)).highest() + 1
  Beside({
    asked: There,
    entity: of,
    used,
    number,
    under: None,
    at: None,
    where_: where_(Beside(number)),
  })
}

///|
/// The row of another table that `has` looks for, or the one another item of the payload names.
pub struct Other[E, V, R] {
  priv row : @plan.Row
}

///|
#alias("_[_]")
pub fn[E, V, R, T, K : Readable] Other::at(
  self : Other[E, V, R],
  f : Field[R, T, K],
) -> Expr[E, V, T] {
  { ast: Cell(self.row, f.path()), }
}

///|
pub fn[E, V, R] Other::id(self : Other[E, V, R]) -> Expr[E, V, Id[R]] {
  { ast: IdOf(self.row), }
}

///|
pub fn[E, V, R] Other::holds(
  self : Other[E, V, R],
  c : Condition[R],
) -> Expr[E, V, Bool] {
  { ast: c.on(self.row, []), }
}

///|
pub fn[E, V, R, S, K : Anchor] Other::holds_at(
  self : Other[E, V, R],
  link : Field[R, Id[S], K],
  c : Condition[S],
) -> Expr[E, V, Bool] {
  { ast: c.on(self.row, link.up()), }
}

///|
/// The caller: a row of `U`. The same type in a rule, a policy and in when he still counts, so it
/// never asks what a changeable reference points at now.
#warnings("-unused_field")
pub struct Me[V, U] {
  priv unit : Unit
}

///|
#alias("_[_]")
pub fn[H, V, U, T, K : InRule] Me::at(
  _self : Me[V, U],
  f : Field[U, T, K],
) -> Expr[H, V, T] {
  { ast: Mine(f.path()), }
}

///|
pub fn[H, V, U] Me::id(_self : Me[V, U]) -> Expr[H, V, Id[U]] {
  { ast: MineId, }
}

///|
pub fn[H, V, U] Me::now(_self : Me[V, U]) -> Expr[H, V, Time] {
  { ast: Now, }
}

///|
/// What his credentials say of him; none where they do not say it.
pub fn[H, V, U, T] Me::claim(_self : Me[V, U], c : Claim[T]) -> Expr[H, V, T?] {
  { ast: Claim(c.name, c.ty.plan), }
}

///|
/// A condition with a name, about one row and the rows it refers to. It is written once and used in
/// rules, limits, policies and queries alike, so it does not ask what a changeable reference points at
/// now. A filter over many rows uses it as well, computed columns and those along a fixed reference
/// included: who changes any of them waits for it, or it for him.
pub struct Condition[E] {
  priv name : String
  priv of : String
  priv body : @plan.Ast
}

///|
pub fn[E] condition(
  name : String,
  of~ : Entity[E],
  when : (Host[E, Named]) -> Expr[E, Named, Bool],
) -> Condition[E] {
  { name, of: of.name.raw, body: when({ unit: (), }).ast, }
}

///|
pub fn[H, V] Host::holds(
  _self : Host[H, V],
  c : Condition[H],
) -> Expr[H, V, Bool] {
  { ast: c.on(Host, []), }
}

///|
pub fn[E, V] Line::holds(
  _self : Line[E, V],
  c : Condition[E],
) -> Expr[E, V, Bool] {
  { ast: c.on(Line, []), }
}

///|
/// The condition said of the row a reference points at.
pub fn[H, V, R, K : Anchor] Host::holds_at(
  _self : Host[H, V],
  link : Field[H, Id[R], K],
  c : Condition[R],
) -> Expr[H, V, Bool] {
  { ast: c.on(Host, link.up()), }
}

///|
pub fn[E, V, R, K : Anchor] Line::holds_at(
  _self : Line[E, V],
  link : Field[E, Id[R], K],
  c : Condition[R],
) -> Expr[E, V, Bool] {
  { ast: c.on(Line, link.up()), }
}

///|
fn[E] Condition::on(
  self : Condition[E],
  row : @plan.Row,
  at : Array[@plan.Hop],
) -> @plan.Ast {
  Held({ name: self.name, of: self.of, on: row, at, body: self.body, })
}
