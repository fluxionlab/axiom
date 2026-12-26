///|
/// Which way a division that does not come out even goes. An application names it, so it is not the
/// type of the plan: that one cannot be had outside the framework.
pub(all) enum Round {
  Down
  Up
  HalfEven
}

///|
fn Round::plan(self : Round) -> @plan.Round {
  match self {
    Down => Down
    Up => Up
    HalfEven => HalfEven
  }
}

///|
/// Values that can be written into a declaration.
pub trait Literal {
  fn literal(Self) -> @plan.Lit
}

///|
pub impl Literal for String with fn literal(self) {
  Text(self)
}

///|
pub impl Literal for Int64 with fn literal(self) {
  Int(self)
}

///|
pub impl Literal for Bool with fn literal(self) {
  Bool(self)
}

///|
pub impl Literal for Span with fn literal(self) {
  Span(self.ms)
}

///|
pub impl Literal for Decimal with fn literal(self) {
  Decimal(self.units, self.scale)
}

///|
/// What cannot be written as JSON is told when the application is opened.
pub impl Literal for Json with fn literal(self) {
  match json.told(self) {
    Ok(value) => Of(Json, value)
    Err(wanted) =>
      @plan.Lit::no_json(
        wanted~,
        looks=@text.json_text(@text.json_to_tell(self)),
      )
  }
}

///|
pub fn[H, V, T : Literal] lit(value : T) -> Expr[H, V, T] {
  { ast: Lit(value.literal()), }
}

///|
/// The same as `lit`, for a number with digits after the point.
pub fn[H, V] amount(value : Decimal) -> Expr[H, V, Decimal] {
  lit(value)
}

///|
/// One of the values of a choice.
pub fn[H, V, C : Choice] named(value : C) -> Expr[H, V, C] {
  { ast: Lit(Choice(value.text())), }
}

///|
/// Later than any moment. Where no end is written means there is none, say `.or(forever())`.
pub fn[H, V] forever() -> Expr[H, V, Time] {
  { ast: Lit(Forever), }
}

///|
pub fn[H, V, T] none() -> Expr[H, V, T?] {
  { ast: Lit(NoValue), }
}

///|
/// A value that is there, for a column that may be empty.
pub fn[H, V, T] some(value : Expr[H, V, T]) -> Expr[H, V, T?] {
  { ast: value.ast, }
}

///|
/// A list with nothing in it.
pub fn[H, V, T] empty() -> Expr[H, V, Array[T]] {
  { ast: Lit(Empty), }
}

///|
/// Can be added and taken away.
pub trait Amount {}

///|
pub impl Amount for Int64

///|
pub impl Amount for Decimal

///|
pub impl Amount for Span

///|
/// One is less than another. An optional value is not: say first what counts where there is none.
pub trait Ordered {}

///|
pub impl Ordered for Int64

///|
pub impl Ordered for Decimal

///|
pub impl Ordered for Span

///|
pub impl Ordered for Time

///|
/// Two of them are the same or not. For states and choices there are `among` and `same_choice`.
pub trait Same {}

///|
pub impl Same for String

///|
pub impl Same for Int64

///|
pub impl Same for Bool

///|
pub impl Same for Decimal

///|
pub impl Same for Span

///|
pub impl Same for Time

///|
pub impl[E] Same for Id[E]

///|
pub impl[T : Same] Same for Secret[T]

///|
fn[H, V, A, B, C] two(
  op : @plan.Op,
  a : Expr[H, V, A],
  b : Expr[H, V, B],
) -> Expr[H, V, C] {
  { ast: Apply(op, [a.ast, b.ast]), }
}

///|
pub impl[H, V, T : Amount] Add for Expr[H, V, T] with fn add(a, b) {
  two(Add, a, b)
}

///|
pub impl[H, V, T : Amount] Sub for Expr[H, V, T] with fn sub(a, b) {
  two(Sub, a, b)
}

///|
pub fn[H, V, T : Amount] Expr::times(
  self : Expr[H, V, T],
  n : Expr[H, V, Int64],
) -> Expr[H, V, T] {
  two(Times, self, n)
}

///|
/// Divides by a whole number. Which way it is rounded and what it is where `n` is zero have no
/// default.
pub fn[H, V, T : Amount] Expr::over(
  self : Expr[H, V, T],
  n : Expr[H, V, Int64],
  round~ : Round,
  if_zero~ : Expr[H, V, T],
) -> Expr[H, V, T] {
  { ast: Apply(Over(round.plan()), [self.ast, n.ast, if_zero.ast]), }
}

///|
pub fn[H, V] Expr::plus(
  self : Expr[H, V, Time],
  by : Expr[H, V, Span],
) -> Expr[H, V, Time] {
  two(Later, self, by)
}

///|
pub fn[H, V] Expr::since(
  self : Expr[H, V, Time],
  earlier : Expr[H, V, Time],
) -> Expr[H, V, Span] {
  two(Since, self, earlier)
}

///|
pub fn[H, V, T : Ordered] Expr::less(
  self : Expr[H, V, T],
  than : Expr[H, V, T],
) -> Expr[H, V, Bool] {
  two(Less, self, than)
}

///|
pub fn[H, V, T : Ordered] Expr::more(
  self : Expr[H, V, T],
  than : Expr[H, V, T],
) -> Expr[H, V, Bool] {
  two(Less, than, self)
}

///|
pub fn[H, V, T : Ordered] Expr::at_most(
  self : Expr[H, V, T],
  than : Expr[H, V, T],
) -> Expr[H, V, Bool] {
  two(AtMost, self, than)
}

///|
pub fn[H, V, T : Ordered] Expr::at_least(
  self : Expr[H, V, T],
  than : Expr[H, V, T],
) -> Expr[H, V, Bool] {
  two(AtMost, than, self)
}

///|
pub fn[H, V, T : Same] Expr::equals(
  self : Expr[H, V, T],
  other : Expr[H, V, T],
) -> Expr[H, V, Bool] {
  two(Equal, self, other)
}

///|
pub fn[H, V, C : Choice] Expr::same_choice(
  self : Expr[H, V, C],
  other : Expr[H, V, C],
) -> Expr[H, V, Bool] {
  two(Equal, self, other)
}

///|
pub fn[H, V, C : Choice] Expr::among(
  self : Expr[H, V, C],
  choices : Array[C],
) -> Expr[H, V, Bool] {
  {
    ast: Apply(
      In,
      [
        self.ast,
        ..choices.map(c => @plan.Ast::Lit(@plan.Lit::Choice(c.text()))),
      ],
    ),
  }
}

///|
/// The text has this in it. For the letters A to Z, capital or not makes no difference.
pub fn[H, V] Expr::contains(
  self : Expr[H, V, String],
  part : Expr[H, V, String],
) -> Expr[H, V, Bool] {
  two(Contains, self, part)
}

///|
/// The id of a row, for a column that can change.
pub fn[H, V, E] Expr::pointer(
  self : Expr[H, V, Id[E]],
) -> Expr[H, V, Points[E]] {
  { ast: self.ast, }
}

///|
/// The same of an id that may be absent: where it is, the column is emptied.
pub fn[H, V, E] Expr::pointer_opt(
  self : Expr[H, V, Id[E]?],
) -> Expr[H, V, Points[E]?] {
  { ast: self.ast, }
}

///|
/// Whether a changeable reference points at this row now.
pub fn[H, V, E] Expr::points_at(
  self : Expr[H, V, Points[E]],
  row : Expr[H, V, Id[E]],
) -> Expr[H, V, Bool] {
  two(Equal, self, row)
}

///|
pub fn[H, V] Expr::negate(self : Expr[H, V, Bool]) -> Expr[H, V, Bool] {
  { ast: Apply(Not, [self.ast]), }
}

///|
pub impl[H, V] BitAnd for Expr[H, V, Bool] with fn land(a, b) {
  two(And, a, b)
}

///|
pub impl[H, V] BitOr for Expr[H, V, Bool] with fn lor(a, b) {
  two(Or, a, b)
}

///|
pub fn[H, V, T] Expr::is_none(self : Expr[H, V, T?]) -> Expr[H, V, Bool] {
  { ast: Apply(IsNone, [self.ast]), }
}

///|
/// Asks an optional value: the condition where there is one, `if_none` where there is not. Both are
/// written, so a condition is only ever true or false.
pub fn[H, V, T] Expr::known(
  self : Expr[H, V, T?],
  judge : (Expr[H, V, T]) -> Expr[H, V, Bool],
  if_none~ : Bool,
) -> Expr[H, V, Bool] {
  let inner = judge({ ast: Apply(There, [self.ast]), })
  { ast: Apply(Known(if_none), [self.ast, inner.ast]), }
}

///|
/// The value, or `other` where there is none.
pub fn[H, V, T] Expr::or(
  self : Expr[H, V, T?],
  other : Expr[H, V, T],
) -> Expr[H, V, T] {
  { ast: Apply(OrElse, [self.ast, other.ast]), }
}

///|
/// Asks personal data: the condition while it is there, `if_erased` after it was erased.
pub fn[H, V, T] Expr::unless_erased(
  self : Expr[H, V, Personal[T]],
  judge : (Expr[H, V, T]) -> Expr[H, V, Bool],
  if_erased~ : Bool,
) -> Expr[H, V, Bool] {
  let inner = judge({ ast: Apply(Opened, [self.ast]), })
  { ast: Apply(UnlessErased(if_erased), [self.ast, inner.ast]), }
}

///|
/// The value, or `other` after it was erased.
pub fn[H, V, T] Expr::or_erased(
  self : Expr[H, V, Personal[T]],
  other : Expr[H, V, T],
) -> Expr[H, V, T] {
  { ast: Apply(OrErased, [self.ast, other.ast]), }
}

///|
/// Changes personal data without taking it out: what is erased stays erased, and `change` is not asked.
/// `r[mail].inside(m => some(m))` goes into a column that may be empty.
pub fn[H, V, T, U] Expr::inside(
  self : Expr[H, V, Personal[T]],
  change : (Expr[H, V, T]) -> Expr[H, V, U],
) -> Expr[H, V, Personal[U]] {
  let inner = change({ ast: Apply(Opened, [self.ast]), })
  { ast: Apply(Inside, [self.ast, inner.ast]), }
}

///|
/// For a column of personal data, a value that is not anybody's: `none().as_personal()` empties it. What
/// was somebody's before stays his, whatever it is called.
pub fn[H, V, T] Expr::as_personal(
  self : Expr[H, V, T],
) -> Expr[H, V, Personal[T]] {
  { ast: self.ast, }
}

///|
/// What a payload says a column shall become, or `now` where it says nothing.
pub fn[H, V, T] Expr::or_keep(
  self : Expr[H, V, Edit[T]],
  now : Expr[H, V, T],
) -> Expr[H, V, T] {
  { ast: Apply(OrKeep, [self.ast, now.ast]), }
}

///|
pub fn[H, V, T] choose(
  condition : Expr[H, V, Bool],
  yes : Expr[H, V, T],
  no : Expr[H, V, T],
) -> Expr[H, V, T] {
  { ast: Apply(If, [condition.ast, yes.ast, no.ast]), }
}

///|
/// Text a digest can be made of: personal, secret or both.
pub trait Digested {
  /// The text as it is; erased where it is.
  fn hidden(Self) -> Personal[String]
}

///|
pub impl[T : Textual] Digested for Personal[T] with fn hidden(self) {
  self.inside(x => x.letters())
}

///|
pub impl[T : Textual] Digested for Secret[T] with fn hidden(self) {
  Known(Textual::letters(self))
}

///|
/// The same where there may be none.
pub trait DigestedOpt {
  /// The text as it is; erased where it is.
  fn hidden_opt(Self) -> Personal[String?]
}

///|
pub impl[T : TextualOpt] DigestedOpt for Personal[T] with fn hidden_opt(self) {
  self.inside(x => x.letters_opt())
}

///|
pub impl[T : Digested] DigestedOpt for T? with fn hidden_opt(self) {
  match self {
    Some(x) => x.hidden().inside(s => Some(s))
    None => Known(None)
  }
}

///|
/// A digest of what is personal or secret. It cannot be undone, may be kept in a plain column, and stays
/// after the person is erased. Where the data is erased already there is none, and the dispatch ends.
pub fn[H, V, T : Digested] Expr::digest(
  self : Expr[H, V, T],
  key : DigestKey,
) -> Expr[H, V, String] {
  { ast: Apply(Digest(key.name), [self.ast]), }
}

///|
/// The same of what may be absent. Of none there is none: it is not the digest of blank text.
pub fn[H, V, T : DigestedOpt] Expr::digest_opt(
  self : Expr[H, V, T],
  key : DigestKey,
) -> Expr[H, V, String?] {
  { ast: Apply(Digest(key.name), [self.ast]), }
}
