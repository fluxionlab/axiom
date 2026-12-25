///|
/// Computes a `T`. `H` is the row it is about and `V` the declaration it is written in, so what
/// belongs to one declaration cannot be used in another.
pub struct Expr[H, V, T] {
  priv ast : Ast
}

///|
priv enum Ast {
  Cell(@plan.Row, @plan.Path)
  IdOf(@plan.Row)
  Mine(@plan.Path)
  MineId
  Same(Ast, Ast)
  Held(@plan.Row, String, Ast)
}

///|
/// `V` where nothing caused the condition: a limit, a named condition, when a caller still counts.
pub struct Plain {
  priv unit : Unit
}

///|
/// `V` where rows are read: a policy, and whose row a payload names.
pub struct Reader {
  priv unit : Unit
}

///|
/// The row a rule, a limit or a named condition is about, as it is under its lock.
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
/// The same row where many are filtered at once: only what is stored in it can be asked.
pub struct Raw[H, V] {
  priv unit : Unit
}

///|
#alias("_[_]")
pub fn[H, V, T, K : Stored] Raw::at(
  _self : Raw[H, V],
  f : Field[H, T, K],
) -> Expr[H, V, T] {
  { ast: Cell(Host, f.path()), }
}

///|
pub fn[H, V] Raw::id(_self : Raw[H, V]) -> Expr[H, V, Id[H]] {
  { ast: IdOf(Host), }
}

///|
/// The row that caused the rule, as it is now.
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
pub fn[H, V, T] Event::was(
  _self : Event[H, V],
  f : Field[V, T, Mutable],
) -> Expr[H, V, T] {
  { ast: Cell(Was, f.path()), }
}

///|
pub fn[H, V] Event::id(_self : Event[H, V]) -> Expr[H, V, Id[V]] {
  { ast: IdOf(Event), }
}

///|
/// The host after the change. Only what a rule gives birth to can ask it.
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
/// The caller: a row of `U`. The same type in a rule, a policy and in when he still counts, so it
/// never asks what a changeable reference points at now.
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
/// Values that are always there and can be told equal.
pub trait Same {}

///|
pub impl Same for String

///|
pub impl Same for Bool

///|
pub impl[E] Same for Id[E]

///|
pub fn[H, V, T : Same] Expr::equals(
  self : Expr[H, V, T],
  other : Expr[H, V, T],
) -> Expr[H, V, Bool] {
  { ast: Same(self.ast, other.ast), }
}

///|
/// A condition with a name, about one row and the rows it refers to. It is written once and used in
/// rules, limits, policies and queries alike, so it does not ask what a changeable reference points at
/// now. A filter over many rows may use it only when it asks stored columns; that is checked when the
/// application is opened.
pub struct Condition[E] {
  priv name : String
  priv of : String
  priv body : Ast
}

///|
pub fn[E] condition(
  name : String,
  of~ : Entity[E],
  when : (Host[E, Plain]) -> Expr[E, Plain, Bool],
) -> Condition[E] {
  { name, of: of.name.raw, body: when({ unit: (), }).ast, }
}

///|
pub fn[H, V] Host::holds(
  _self : Host[H, V],
  c : Condition[H],
) -> Expr[H, V, Bool] {
  { ast: Held(Host, c.name, c.body), }
}

///|
pub fn[E, V] Line::holds(
  _self : Line[E, V],
  c : Condition[E],
) -> Expr[E, V, Bool] {
  { ast: Held(Line, c.name, c.body), }
}
