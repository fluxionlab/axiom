///|
/// Why there is no value.
#derive(Eq, Debug)
pub(all) suberror Short {
  /// The row at the end of these references was not read: the caller has to fetch what `needed`
  /// names before it asks. An error of the kernel.
  NotRead(@plan.Row, Array[@plan.Hop])
  /// The parts do not go together, or what they come to cannot be kept: a number that is too large,
  /// the digest of what has been erased.
  Wrong(String)
}

///|
/// The rows an expression speaks of, as whoever asks has them in hand.
pub(open) trait View {
  /// The id of the row; `NotRead` where there is no such row here.
  fn id(Self, @plan.Row) -> String raise Short
  /// The value at the end of the path. `Null` where a reference on the way is absent.
  fn cell(Self, @plan.Row, @plan.Path) -> @plan.Value raise Short
  fn my_id(Self) -> String raise Short
  fn mine(Self, @plan.Path) -> @plan.Value raise Short
  fn claim(Self, String) -> @plan.Value raise Short
  fn is_live(Self, @plan.WhoPlan, String) -> Bool raise Short
  /// Milliseconds. The one moment of the dispatch.
  fn now(Self) -> Int64 raise Short
  /// The digest of the text with the key of this name.
  fn digest(Self, String, String) -> String raise Short
  /// The moment what is being done was received.
  fn received(Self) -> Int64 raise Short
  fn setting(Self, String) -> @plan.Value raise Short
  /// A column of what the other side has answered.
  fn answer(Self, String) -> @plan.Value raise Short
  /// Whether the row was born in this dispatch.
  fn newborn(Self, @plan.Row) -> Bool raise Short
  /// How many rows there are in the set. Whoever has not counted them says `Wrong`.
  fn how_many(Self, @plan.SetPlan) -> Int64 raise Short
}

///|
/// What it comes to. A decimal is the number without its point, with as many digits after it as
/// `scale` says; to write it into a column ask `value_for`.
///
/// `Arg`, `IfGiven`, `Beside` and `OrHidden` belong to queries and policies and are worked out by the
/// database: here each is `Wrong`, which ends in `Broken`, and never a value.
pub fn value(x : @plan.Ast, view : &View) -> @plan.Value raise Short {
  match x {
    Lit(v) => literal(v)
    Cell(row, path) => view.cell(row, path)
    IdOf(row) => Text(view.id(row))
    Mine(path) => view.mine(path)
    MineId => Text(view.my_id())
    Claim(name, _) => view.claim(name)
    IsLive(who, id) => Bool(view.is_live(who, text(value(id, view))))
    // The words that say it is meant however late are for the checks and the listing.
    Now | EvenLate(_) => Int(view.now())
    Received => Int(view.received())
    Setting(name, _) => view.setting(name)
    Answer(name, _) => view.answer(name)
    Newborn(row) => Bool(view.newborn(row))
    HowMany(set) => Int(view.how_many(set))
    Held(h) => value(h.body, Told::{ view, on: h.on, at: h.at, })
    Apply(op, parts) => apply(op, parts, view)
    Arg(_, _) | IfGiven(_, _) | Beside(_) => raise Wrong(of_a_query)
  }
}

///|
/// The same of a condition. Only `true` holds: neither no value nor an erased one does.
pub fn holds(x : @plan.Ast, view : &View) -> Bool raise Short {
  value(x, view) == Bool(true)
}

///|
/// The same for a column of this type: a decimal gets as many digits after its point as the column
/// has. Where one that is not zero would be lost it is `Wrong`.
pub fn value_for(
  x : @plan.Ast,
  ty : @plan.TypePlan,
  view : &View,
) -> @plan.Value raise Short {
  let v = value(x, view)
  guard (v, scale(x), digits(ty)) is (Int(n), Some(has), Some(wants)) else {
    return v
  }
  if wants >= has {
    return Int(widened(n, wants - has))
  }
  let unit = widened(1L, has - wants)
  guard n % unit == 0L else {
    raise Wrong(
      "\{has} digits after the point do not go into a column of \{wants}",
    )
  }
  Int(n / unit)
}

///|
/// How many digits after the point the number it comes to has; none where it is no decimal. What only
/// a query has is told too, for the statement it is printed as.
pub fn scale(x : @plan.Ast) -> Int32? {
  match x {
    Cell(_, path) | Mine(path) => digits(path.ty)
    Claim(_, ty) | Arg(_, ty) | Setting(_, ty) | Answer(_, ty) => digits(ty)
    Lit(Decimal(_, n)) => Some(n)
    Lit(Of(ty, _)) => digits(ty)
    Apply(Times | There | Opened, [a, ..]) => scale(a)
    Apply(Add | Sub | OrElse | OrErased | OrKeep | OrHidden, [a, b])
    | Apply(Over(_), [a, _, b])
    | Apply(If, [_, a, b]) => wider(scale(a), scale(b))
    Apply(Inside, [_, b]) => scale(b)
    _ => None
  }
}

///|
fn digits(ty : @plan.TypePlan) -> Int32? {
  if ty.bare() is Decimal(_, n) {
    Some(n)
  } else {
    None
  }
}

///|
fn wider(a : Int32?, b : Int32?) -> Int32? {
  match (a, b) {
    (Some(x), Some(y)) => Some(if x < y { y } else { x })
    (None, y) => y
    (x, None) => x
  }
}

///|
/// The value with this many digits after its point, which are never fewer than it has.
fn at(x : @plan.Ast, to : Int32?, view : &View) -> @plan.Value raise Short {
  raised(value(x, view), scale(x), to)
}

///|
fn raised(
  v : @plan.Value,
  has : Int32?,
  to : Int32?,
) -> @plan.Value raise Short {
  if (v, has, to) is (Int(n), Some(has), Some(to)) {
    Int(widened(n, to - has))
  } else {
    v
  }
}

///|
fn widened(n : Int64, by : Int32) -> Int64 raise Short {
  let mut out = n
  for _ in 0..<by {
    out = times(out, 10L)
  }
  out
}

///|
/// Two values that are added or compared, with the same number of digits after the point.
fn both(
  a : @plan.Ast,
  b : @plan.Ast,
  view : &View,
) -> (@plan.Value, @plan.Value) raise Short {
  let to = wider(scale(a), scale(b))
  (at(a, to, view), at(b, to, view))
}

///|
fn numbers(
  a : @plan.Ast,
  b : @plan.Ast,
  view : &View,
) -> (Int64, Int64) raise Short {
  let (x, y) = both(a, b, view)
  (number(x), number(y))
}

///|
/// What the calendar has no answer to ends the dispatch, as a number that is too large does.
fn[T] day(answer : () -> T raise @calendar.NoAnswer) -> T raise Short {
  answer() catch {
    NoAnswer(why) => raise Wrong(why)
  }
}

///|
fn apply(
  op : @plan.Op,
  parts : Array[@plan.Ast],
  view : &View,
) -> @plan.Value raise Short {
  match (op, parts) {
    (And, _) => {
      for x in parts {
        if !holds(x, view) {
          return Bool(false)
        }
      }
      Bool(true)
    }
    (Or, _) => {
      for x in parts {
        if holds(x, view) {
          return Bool(true)
        }
      }
      Bool(false)
    }
    (Not, [a]) => Bool(!holds(a, view))
    (Equal, [a, b]) => {
      let (x, y) = both(a, b, view)
      Bool(same(x, y))
    }
    (In, [a, .. all]) => {
      let (x, has) = (value(a, view), scale(a))
      for one in all {
        let to = wider(has, scale(one))
        if same(raised(x, has, to), at(one, to, view)) {
          return Bool(true)
        }
      }
      Bool(false)
    }
    (Less, [a, b]) => {
      let (x, y) = numbers(a, b, view)
      Bool(x < y)
    }
    (AtMost, [a, b]) => {
      let (x, y) = numbers(a, b, view)
      Bool(x <= y)
    }
    (Contains, [a, b]) => {
      let (all, part) = (text(value(a, view)), text(value(b, view)))
      Bool(small(all).contains(small(part)))
    }
    (Add, [a, b]) => {
      let (x, y) = numbers(a, b, view)
      Int(plus(x, y))
    }
    (Sub, [a, b]) => {
      let (x, y) = numbers(a, b, view)
      Int(minus(x, y))
    }
    (Times, [a, n]) =>
      Int(times(number(value(a, view)), number(value(n, view))))
    (Over(round), [a, n, zero]) => {
      let to = wider(scale(a), scale(zero))
      let by = number(value(n, view))
      if by == 0L {
        at(zero, to, view)
      } else {
        // It is rounded to the digits of what is divided, not to those of the other value.
        raised(Int(over(number(value(a, view)), by, round)), scale(a), to)
      }
    }
    (Later, [a, b]) => {
      let (x, y) = (number(value(a, view)), number(value(b, view)))
      Int(later(x, y))
    }
    (Since, [a, b]) => {
      let (x, y) = (number(value(a, view)), number(value(b, view)))
      if y < 0L && x > forever + y {
        Int(forever)
      } else {
        Int(minus(x, y))
      }
    }
    (IsNone, [a]) => Bool(value(a, view) is Null)
    (Known(if_none), [a, b]) =>
      if value(a, view) is Null {
        Bool(if_none)
      } else {
        Bool(holds(b, view))
      }
    (UnlessErased(if_erased), [a, b]) =>
      if value(a, view) is Gone {
        Bool(if_erased)
      } else {
        Bool(holds(b, view))
      }
    (There | Opened, [a]) => value(a, view)
    (OrElse, [a, b]) => {
      let to = wider(scale(a), scale(b))
      match at(a, to, view) {
        Null => at(b, to, view)
        v => v
      }
    }
    (OrErased, [a, b]) => {
      let to = wider(scale(a), scale(b))
      match at(a, to, view) {
        Gone => at(b, to, view)
        v => v
      }
    }
    (OrKeep, [a, b]) => {
      let to = wider(scale(a), scale(b))
      match value(a, view) {
        One(given) =>
          match given.get("to") {
            Some(v) => raised(v, scale(a), to)
            None => at(b, to, view)
          }
        _ => raise Wrong("a change of a column is expected")
      }
    }
    (If, [c, a, b]) => {
      let to = wider(scale(a), scale(b))
      if holds(c, view) {
        at(a, to, view)
      } else {
        at(b, to, view)
      }
    }
    // What is erased stays so, and what it would become is not asked.
    (Inside, [a, b]) =>
      if value(a, view) is Gone {
        Gone
      } else {
        value(b, view)
      }
    (Digest(key), [a]) =>
      match value(a, view) {
        Gone => raise Wrong("there is no digest of what has been erased")
        Null => Null
        v => Text(view.digest(key, text(v)))
      }
    (OrHidden, _) => raise Wrong(of_a_query)
    // What is absent has no day, and what is erased none either.
    (DateOf | WeekdayOf | MinuteOfDay | MomentOf | DaysAfter, [a, ..]) if value(
        a, view,
      )
      is (Null | Gone as none) => none
    (DateOf, [a, zone]) => {
      let (at, zone) = (number(value(a, view)), text(value(zone, view)))
      Int(day(() => @calendar.date(at, zone)))
    }
    (WeekdayOf, [a, zone]) => {
      let (at, zone) = (number(value(a, view)), text(value(zone, view)))
      Text(@calendar.weekdays[day(() => @calendar.weekday_at(at, zone))])
    }
    (MinuteOfDay, [a, zone]) => {
      let (at, zone) = (number(value(a, view)), text(value(zone, view)))
      Int(day(() => @calendar.minute_of_day(at, zone)))
    }
    (MomentOf, [a, minute, zone]) => {
      let (of, minute) = (number(value(a, view)), number(value(minute, view)))
      let zone = text(value(zone, view))
      Int(day(() => @calendar.moment(of, minute, zone)))
    }
    (DaysAfter, [a, n]) => {
      let (of, n) = (number(value(a, view)), number(value(n, view)))
      Int(day(() => @calendar.plus_days(of, n)))
    }
    (
      Not
      | Equal
      | In
      | Less
      | AtMost
      | Contains
      | Add
      | Sub
      | Times
      | Over(_)
      | Later
      | Since
      | IsNone
      | Known(_)
      | UnlessErased(_)
      | There
      | Opened
      | OrElse
      | OrErased
      | OrKeep
      | Inside
      | If
      | Digest(_)
      | DateOf
      | WeekdayOf
      | MinuteOfDay
      | MomentOf
      | DaysAfter,
      _,
    ) => raise Wrong("an operation with the wrong number of parts")
  }
}

///|
let of_a_query : String = "only the database works out what a query asks"

///|
fn literal(v : @plan.Lit) -> @plan.Value {
  match v {
    NoValue => Null
    Empty => Many([])
    Text(s) | Choice(s) => Text(s)
    Int(n) | Span(n) | Decimal(n, _) => Int(n)
    Bool(b) => Bool(b)
    Forever => Int(forever)
    Of(_, v) => v
  }
}

///|
fn text(v : @plan.Value) -> String raise Short {
  guard v is Text(s) else { raise Wrong("a text or an id is expected") }
  s
}

///|
fn number(v : @plan.Value) -> Int64 raise Short {
  guard v is Int(n) else { raise Wrong("a number is expected") }
  n
}

///|
/// Whether two values that are there are the same. What is not there, or not any more, has to be
/// asked about first.
fn same(a : @plan.Value, b : @plan.Value) -> Bool raise Short {
  match (a, b) {
    (Text(x), Text(y)) => x == y
    (Int(x), Int(y)) => x == y
    (Bool(x), Bool(y)) => x == y
    _ => raise Wrong("two values that cannot be compared")
  }
}

///|
/// For the letters A to Z alone, as both databases have it.
fn small(s : String) -> String {
  let out = StringBuilder()
  for c in s {
    out.write_char(
      if c is ('A'..<='Z') {
        (c.to_int() + 32).unsafe_to_char()
      } else {
        c
      },
    )
  }
  out.to_string()
}

///|
/// Which of two comes first: `Null` before everything, texts by their code points.
pub fn compare(a : @plan.Value, b : @plan.Value) -> Int32 raise Short {
  match (a, b) {
    (Null, Null) => 0
    (Null, _) => -1
    (_, Null) => 1
    (Int(x), Int(y)) => x.compare(y)
    (Bool(x), Bool(y)) => x.compare(y)
    (Text(x), Text(y)) => by_points(x, y)
    _ => raise Wrong("two values that cannot be put in order")
  }
}

///|
/// The order of the code points, which is that of the bytes in UTF-8 and so that of both databases.
/// The halves of a pair stand for a point beyond every single unit.
fn by_points(a : String, b : String) -> Int32 {
  let place = (unit : Int32) => {
    if unit is (0xD800..<=0xDFFF) {
      unit + 0x10000
    } else {
      unit
    }
  }
  let least = if a.length() < b.length() { a.length() } else { b.length() }
  for i in 0..<least {
    let order = place(a.code_unit_at(i).to_int()).compare(
      place(b.code_unit_at(i).to_int()),
    )
    if order != 0 {
      return order
    }
  }
  a.length().compare(b.length())
}

///|
/// A condition with a name: its `Host` is the row the references `at` lead to from `on`.
priv struct Told {
  view : &View
  on : @plan.Row
  at : Array[@plan.Hop]
}

///|
impl View for Told with fn id(self, row) {
  guard row is Host else { return self.view.id(row) }
  guard self.at is [.. before, last] else { return self.view.id(self.on) }
  let path : @plan.Path = {
    from: "",
    hops: before.to_owned(),
    column: last.via,
    ty: Id(last.to),
  }
  guard self.view.cell(self.on, path) is Text(id) else {
    raise Wrong("the reference \{last.via} leads nowhere")
  }
  id
}

///|
impl View for Told with fn cell(self, row, path) {
  if row is Host {
    self.view.cell(self.on, { ..path, hops: [..self.at, ..path.hops], })
  } else {
    self.view.cell(row, path)
  }
}

///|
impl View for Told with fn my_id(self) {
  self.view.my_id()
}

///|
impl View for Told with fn mine(self, path) {
  self.view.mine(path)
}

///|
impl View for Told with fn claim(self, name) {
  self.view.claim(name)
}

///|
impl View for Told with fn is_live(self, who, id) {
  self.view.is_live(who, id)
}

///|
impl View for Told with fn now(self) {
  self.view.now()
}

///|
impl View for Told with fn digest(self, key, text) {
  self.view.digest(key, text)
}

///|
impl View for Told with fn received(self) {
  self.view.received()
}

///|
impl View for Told with fn setting(self, name) {
  self.view.setting(name)
}

///|
impl View for Told with fn answer(self, name) {
  self.view.answer(name)
}

///|
impl View for Told with fn newborn(self, row) {
  match (row, self.at) {
    (Host, []) => self.view.newborn(self.on)
    (Host, _) => raise Wrong("whether a row walked to is new is not asked")
    _ => self.view.newborn(row)
  }
}

///|
impl View for Told with fn how_many(self, set) {
  self.view.how_many(set)
}
