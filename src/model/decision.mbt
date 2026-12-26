///|
/// Something a decision hands over: a row to be made, or a whole new version of one.
pub struct NewRow[I] {
  priv given : @code.Given
}

///|
/// A row to be made. Every column that is given at birth has to be here.
pub fn[I, E] Appends::row(
  self : Appends[I, E],
  cells : Array[Cell[Plain, Plain, E]],
) -> NewRow[I] raise {
  { given: Append(entity=self.entity, id=None, values_of(self.entity, cells)), }
}

///|
/// A row to be made whose id is known already, so that others handed over with it can refer to it.
pub struct Numbered[I, E] {
  priv id : String
  priv given : @code.Given
}

///|
pub fn[I, E] Numbered::id(self : Numbered[I, E]) -> Id[E] {
  { raw: self.id, }
}

///|
/// This is what is handed over. An id that was taken and whose row is not ends the dispatch.
pub fn[I, E] Numbered::row(self : Numbered[I, E]) -> NewRow[I] {
  { given: self.given, }
}

///|
/// The payload is had as `args[i.price]`.
#alias("_[_]")
pub fn[I, T, K : InPayload] Args::at(
  self : Args[I],
  f : Field[I, T, K],
) -> T raise {
  if self.wrong is Some(wanted) {
    raise @code.Misused("this is not \{wanted}")
  }
  if self.port is Some(port) {
    port.took(f.name)
  }
  (f.ty.dec)(self.values.get(f.name).unwrap_or(Null))
}

///|
/// Personal data that has only just been given cannot have been erased.
pub fn[I, T, K : InPayload] Args::given(
  self : Args[I],
  f : Field[I, Personal[T], K],
) -> T raise {
  guard self.at(f) is Known(x) else {
    raise @code.Misused("\{f.of}.\{f.name} is erased")
  }
  x
}

///|
/// A row a decision has read. It has the columns that were declared for it and no others.
pub struct Row[E] {
  priv entity : String
  priv stored : @plan.Stored
  priv columns : Array[String]
}

///|
#alias("_[_]")
pub fn[E, T, K : Own] Row::at(self : Row[E], f : Field[E, T, K]) -> T raise {
  (f.ty.dec)(self.stored_in(f.name))
}

///|
fn[E] Row::stored_in(self : Row[E], column : String) -> @plan.Value raise {
  guard self.columns.contains(column) &&
    self.stored.cells.get(column) is Some(v) else {
    raise @code.Misused(
      "\{self.entity}.\{column} is not among the columns that were declared to be read",
    )
  }
  v
}

///|
pub fn[E] Row::id(self : Row[E]) -> Id[E] {
  { raw: self.stored.key.id, }
}

///|
/// All a decision can do. It reads what was declared, refuses with what was declared, and asks what time
/// it is and who calls. It writes nothing: it hands over rows.
pub struct Ctx[I, U] {
  priv port : &@code.Port
  /// The entity of the caller, where he has a row.
  priv me : String?
}

///|
/// Who calls.
pub fn[I, U] Ctx::me(self : Ctx[I, U]) -> Id[U] raise {
  guard self.me is Some(entity) else {
    raise @code.Misused("whoever calls this has no row of his own")
  }
  { raw: self.port.caller(entity), }
}

///|
/// Whom he acts as, further down: the person behind a member of a team.
pub fn[I, U, V] Ctx::caller(self : Ctx[I, U], who : Who[V]) -> Id[V] raise {
  guard who.plan.of is Some(entity) else {
    raise @code.Misused("\{who.plan.name} has no row of his own")
  }
  { raw: self.port.caller(entity.name), }
}

///|
/// Each question goes to the database for itself. Whoever wants several asks with `many`: that takes the same few
/// statements however many there are.
pub async fn[I, U, E] Ctx::one(
  self : Ctx[I, U],
  what : Protects[I, E],
  id : Id[E],
) -> Row[E]? {
  self.port.one(what.place, id.raw).map(stored => what.row(stored))
}

///|
/// By the key named in `by`.
pub async fn[I, U, E] Ctx::one_by(
  self : Ctx[I, U],
  what : Protects[I, E],
  key : Array[Match[Plain, Plain, E]],
) -> Row[E]? {
  let cells : Array[Cell[Plain, Plain, E]] = key.map(m => {
    plan: m.plan,
    value: m.value,
  })
  let cells = values_of(what.entity, cells)
  self.port.one_by(what.place, cells).map(stored => what.row(stored))
}

///|
/// In the order of `ids`, with none where there is no such row.
/// All of them are asked for at once.
pub async fn[I, U, E] Ctx::many(
  self : Ctx[I, U],
  what : Protects[I, E],
  ids : Array[Id[E]],
) -> Array[Row[E]?] {
  self.port
  .many(what.place, ids.map(id => id.raw))
  .map(found => found.map(stored => what.row(stored)))
}

///|
/// Only a package of the framework can ask: a whole row as it is stored, for a test to look at.
pub fn[E] Entity::row(
  self : Entity[E],
  stored : @plan.Stored,
  _cap : @kernel.Cap,
) -> Row[E] {
  let plan = self.plan
  { entity: plan.name, stored, columns: stored.cells.keys().collect(), }
}

///|
fn[I, E] Protects::row(self : Protects[I, E], stored : @plan.Stored) -> Row[E] {
  { entity: self.entity, stored, columns: self.columns, }
}

///|
/// The rows for which this column is that id are left out.
pub struct Without[E] {
  priv column : String
  priv id : String
}

///|
pub fn[E, B, K : Groups] without(
  column : Field[E, Id[B], K],
  id : Id[B],
) -> Without[E] {
  { column: column.name, id: id.raw, }
}

///|
/// All that point at this one. A row the decision leaves out by itself counts as one it went by; one
/// that is left out with `except` does not.
pub async fn[I, U, E, A] Ctx::all(
  self : Ctx[I, U],
  what : ProtectsSet[I, E, A],
  anchor : Id[A],
  except? : Without[E],
) -> Array[Row[E]] {
  self.port
  .all(what.place, anchor.raw, except=except.map(w => (w.column, w.id)))
  .map(stored => { entity: what.entity, stored, columns: what.columns, })
}

///|
/// The version that is there now, for `version`.
pub async fn[I, U, E] Ctx::old(
  self : Ctx[I, U],
  what : Rewrites[I, E],
  id : Id[E],
) -> Row[E]? {
  self.port
  .old(what.place, id.raw)
  .map(stored => { entity: what.entity, stored, columns: what.columns, })
}

///|
/// A whole new version of the row `old`. Which version it was made from goes with `old`.
pub fn[I, E] Rewrites::version(
  self : Rewrites[I, E],
  old : Row[E],
  cells : Array[Rewritten[E]],
) -> NewRow[I] raise {
  let values = values_of(self.entity, cells.map(c => c.cell))
  for column in self.columns {
    guard values.contains(column) else {
      raise @code.Misused(
        "a new version of a \{self.entity} is handed over without \{column}",
      )
    }
  }
  for column, _ in values {
    guard self.columns.contains(column) else {
      raise @code.Misused(
        "\{self.entity}.\{column} is not part of the version that was declared",
      )
    }
  }
  {
    given: Version(
      rewrite=self.place,
      id=old.stored.key.id,
      version=old.stored.version,
      values,
    ),
  }
}

///|
/// The moment it is done.
pub fn[I, U] Ctx::now(self : Ctx[I, U]) -> Time raise {
  at_ms(self.port.now())
}

///|
/// The moment what is being done was received. Where nothing was, it is `now`.
pub fn[I, U] Ctx::received(self : Ctx[I, U]) -> Time raise {
  at_ms(self.port.received())
}

///|
/// Refuses: `raise ctx.refuse(i.too_late)`.
pub fn[I, U] Ctx::refuse(_self : Ctx[I, U], with_ : Refuses[I]) -> Error {
  @code.Declined(with_.plan)
}

///|
/// The digest a rule makes of the same data with the same key.
pub fn[I, U, T : Digested] Ctx::digest(
  self : Ctx[I, U],
  key : Digests[I],
  of : T,
) -> String raise {
  guard of.hidden() is Known(text) else { raise erased_already() }
  self.port.digest(key.name, text)
}

///|
/// The same of what may be absent. Of none there is none: it is not the digest of blank text.
pub fn[I, U, T : DigestedOpt] Ctx::digest_opt(
  self : Ctx[I, U],
  key : Digests[I],
  of : T,
) -> String? raise {
  guard of.hidden_opt() is Known(text) else { raise erased_already() }
  text.map(text => self.port.digest(key.name, text))
}

///|
fn erased_already() -> Error {
  @code.Misused("a digest is asked of personal data that is erased")
}

///|
/// A code nobody can guess. However often the decision is run in one dispatch, it is the same each time;
/// one the decision makes up by itself is not.
pub fn[I, U] Ctx::random_code(
  self : Ctx[I, U],
  length~ : Int32,
  among~ : String = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789",
) -> String raise {
  self.port.random_code(length~, among~)
}

///|
/// The value the application was given when it was opened.
pub fn[I, U, T] Ctx::setting(self : Ctx[I, U], what : Setting[T]) -> T raise {
  (what.ty.dec)(self.port.setting(what.name))
}

///|
/// A row to be made, its id taken beforehand.
pub fn[I, U, E] Ctx::numbered(
  self : Ctx[I, U],
  into : Appends[I, E],
  cells : Array[Cell[Plain, Plain, E]],
) -> Numbered[I, E] raise {
  let values = values_of(into.entity, cells)
  let id = self.port.number(into.entity)
  { id, given: Append(entity=into.entity, id=Some(id), values), }
}
