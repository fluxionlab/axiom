///|
/// The id of a row of `E`. Ids of different entities are of different types.
#derive(Debug)
pub struct Id[E] {
  priv raw : String
}

///|
pub impl[E] Eq for Id[E] with fn equal(a, b) {
  a.raw == b.raw
}

///|
/// The id that came as text, in a message or in credentials. Whether there is such a row is asked of
/// the database when it is used.
pub fn[E] Id::parse(raw : String) -> Id[E] {
  { raw, }
}

///|
/// To be sent along with a page or a message, and taken back by `parse`, or where it stands in the JSON of a payload.
pub fn[E] Id::text(self : Id[E]) -> String {
  self.raw
}

///|
/// Which version of which row of `E` somebody has looked at. A query hands it over (`version`), and a
/// dispatch is given it back (`looked_at`). It is another one as soon as somebody has written the row; what
/// the framework computes in it is not counted, so a total may have changed and the version be the same.
#derive(Debug)
pub struct Version[E] {
  priv raw : String
}

///|
pub impl[E] Eq for Version[E] with fn equal(a, b) {
  a.raw == b.raw
}

///|
/// To be sent along with a page, and taken back by `parse`. The id of the row is in it.
pub fn[E] Version::text(self : Version[E]) -> String {
  self.raw
}

///|
/// What came back as text. Text that is none, and that of another row than the one it is given for, is
/// refused as `bad_value` by the dispatch it is given to.
pub fn[E] Version::parse(raw : String) -> Version[E] {
  { raw, }
}

///|
/// The id of a row of `R`, kept in a column that can change. It is a value only: it cannot be walked
/// with `then`, and it does not say whose the row is.
#derive(Debug)
pub struct Points[R] {
  priv raw : String
}

///|
pub impl[E] Eq for Points[E] with fn equal(a, b) {
  a.raw == b.raw
}

///|
/// To be sent along with a page. In the JSON of a payload it is taken back.
pub fn[E] Points::text(self : Points[E]) -> String {
  self.raw
}

///|
pub fn[E] Id::pointer(self : Id[E]) -> Points[E] {
  { raw: self.raw, }
}

///|
/// A value a column or an item of a payload does not take.
pub(all) suberror BadValue {
  /// What it has to be. It never repeats the value: that may be personal data or a secret.
  BadValue(String)
}

///|
/// The type of a column or of an item of a payload. Every value is read and written through it.
pub struct Type[T] {
  priv plan : @plan.TypePlan
  priv enc : (T) -> @plan.Value raise BadValue
  priv dec : (@plan.Value) -> T raise BadValue
}

///|
/// Text of `least` to `most` characters, counted as code points. Where at least one is asked for,
/// blank text is none.
pub fn text(least~ : Int32, most~ : Int32) -> Type[String] {
  let check = (s : String) => {
    if s.contains("\u{0}") {
      raise BadValue("text without the character NUL")
    }
    if @text.has_half_pair(s) {
      raise BadValue("text without half of a surrogate pair")
    }
    let n = s.iter().count()
    if n > most {
      raise BadValue("text of at most \{most} characters")
    }
    if n < least {
      raise BadValue("text of at least \{least} characters")
    }
    if least > 0 && @text.is_blank(s) {
      raise BadValue("text with something in it that is seen")
    }
    s
  }
  {
    plan: Text(least, most),
    enc: s => Text(check(s)),
    dec: v => if v is Text(s) { check(s) } else { raise BadValue("text") },
  }
}

///|
pub let int : Type[Int64] = {
  plan: Int,
  enc: n => Int(n),
  dec: v => if v is Int(n) { n } else { raise BadValue("an integer") },
}

///|
pub let bool : Type[Bool] = {
  plan: Bool,
  enc: b => Bool(b),
  dec: v => if v is Bool(b) { b } else { raise BadValue("true or false") },
}

///|
/// A moment, in milliseconds.
#derive(Eq, Compare, Debug)
pub struct Time {
  priv ms : Int64
}

///|
/// A length of time.
#derive(Eq, Compare, Debug)
pub struct Span {
  priv ms : Int64
}

///|
pub fn at_ms(ms : Int64) -> Time {
  { ms, }
}

///|
pub fn Time::ms(self : Time) -> Int64 {
  self.ms
}

///|
pub fn Span::ms(self : Span) -> Int64 {
  self.ms
}

///|
/// `n` times `unit` milliseconds; what is beyond an `Int64` stops at its end.
fn long(n : Int64, unit : Int64) -> Span {
  let top = 9223372036854775807L
  if n > top / unit {
    { ms: top, }
  } else if n < -top / unit {
    { ms: -top, }
  } else {
    { ms: n * unit, }
  }
}

///|
pub fn seconds(n : Int64) -> Span {
  long(n, 1000L)
}

///|
pub fn minutes(n : Int64) -> Span {
  long(n, 60_000L)
}

///|
pub fn hours(n : Int64) -> Span {
  long(n, 3_600_000L)
}

///|
pub fn days(n : Int64) -> Span {
  long(n, 86_400_000L)
}

///|
pub let time : Type[Time] = {
  plan: Time,
  enc: t => Int(t.ms),
  dec: v => if v is Int(ms) { { ms, } } else { raise BadValue("a moment") },
}

///|
pub let span : Type[Span] = {
  plan: Span,
  enc: t => Int(t.ms),
  dec: v => {
    if v is Int(ms) {
      { ms, }
    } else {
      raise BadValue("a length of time")
    }
  },
}

///|
/// A number with a fixed count of digits after the point. It never goes through a `Double`.
#derive(Debug)
pub struct Decimal {
  priv units : Int64
  priv scale : Int32
}

///|
/// `units(1250, scale=2)` is 12.50.
pub fn units(n : Int64, scale~ : Int32) -> Decimal {
  { units: n, scale, }
}

///|
/// The number without its point: 1250 of 12.50.
pub fn Decimal::units(self : Decimal) -> Int64 {
  self.units
}

///|
/// How many digits are after the point.
pub fn Decimal::scale(self : Decimal) -> Int32 {
  self.scale
}

///|
/// A number of `precision` digits, `scale` of them after the point.
pub fn decimal(precision : Int32, scale : Int32) -> Type[Decimal] {
  let wanted = "a number of \{precision} digits, \{scale} of them after the point"
  let fits = (n : Int64) => {
    let digits = n.to_string().trim_start(chars="-").length()
    if digits > precision {
      raise BadValue(wanted)
    }
    n
  }
  {
    plan: Decimal(precision, scale),
    enc: d => {
      if d.scale != scale {
        raise BadValue(wanted)
      }
      Int(fits(d.units))
    },
    dec: v => {
      if v is Int(n) {
        { units: fits(n), scale, }
      } else {
        raise BadValue(wanted)
      }
    },
  }
}

///|
/// JSON, kept and handed on as it is. No rule and no filter looks inside.
pub let json : Type[Json] = {
  plan: Json,
  enc: j => Text(@text.json_text(sound(j))),
  dec: v => {
    guard v is Text(s) else { raise BadValue("JSON") }
    sound(@text.parse_json(s) catch { _ => raise BadValue("JSON") })
  },
}

///|
/// JSON that can be written and reads back as it is.
fn sound(j : Json) -> Json raise BadValue {
  if @text.json_is_too_deep(j) {
    raise BadValue("JSON of at most \{@text.MAX_JSON_DEPTH} levels")
  }
  if @text.json_has_half_pair(j) {
    raise BadValue("JSON without half of a surrogate pair")
  }
  if has_nan_or_infinity(j) {
    raise BadValue("JSON without NaN and infinity")
  }
  j
}

///|
/// NaN or infinity. A number written with more than a `Double` holds is neither: its text is kept.
fn has_nan_or_infinity(j : Json) -> Bool {
  match j {
    Number(n, repr~) => @text.number_text(n, repr).has_prefix("\"")
    Array(all) => all.iter().any(has_nan_or_infinity)
    Object(all) => all.values().any(has_nan_or_infinity)
    _ => false
  }
}

///|
/// A large object. The row keeps where it is, how large and of what kind; the content is fetched
/// apart.
#derive(Eq, Debug)
pub struct Blob {
  priv key : String
  size : Int64
  media : String
}

///|
/// As the JSON of a payload takes it back: `key`, `size` and `media`. Whoever has it has not what is in it, and only he
/// who has handed the object in can name it in a dispatch. What somebody has handed in who was not signed in, anybody
/// can name who is not signed in either and has this: show it to nobody else.
pub fn Blob::to_json(self : Blob) -> Json {
  {
    "key": Json::string(self.key),
    "size": @text.json_of_int(self.size),
    "media": Json::string(self.media),
  }
}

///|
pub let blob : Type[Blob] = {
  plan: Blob,
  enc: b => Many([Text(b.key), Int(b.size), Text(b.media)]),
  dec: v => {
    if v is Many([Text(key), Int(size), Text(media)]) {
      { key, size, media, }
    } else {
      raise BadValue("a large object")
    }
  },
}

///|
/// Numbers to look for the nearest by. How near two are is told by the angle between them.
#derive(Eq, Debug)
pub struct Vector {
  priv at : Array[Double]
}

///|
pub fn Vector::new(at : Array[Double]) -> Vector {
  { at: at.copy(), }
}

///|
/// Its numbers, as the JSON of a payload takes them back.
pub fn Vector::to_json(self : Vector) -> Json {
  Json::array(self.at.map(x => Json::number(x)))
}

///|
/// On PostgreSQL it takes the extension `vector`, which is made when the application is opened.
pub fn vector(dimensions : Int32) -> Type[Vector] {
  // All zeros has no direction, so there is no angle to it.
  let fits = (at : Array[Double]) => {
    if at.length() != dimensions ||
      at.iter().any(x => x.is_nan() || x.is_inf()) ||
      at.iter().all(x => x == 0.0) {
      raise BadValue("\{dimensions} numbers, not all of them zero")
    }
    at
  }
  {
    plan: Vector(dimensions),
    enc: v => Floats(fits(v.at)),
    dec: v => {
      if v is Floats(at) {
        { at: fits(at), }
      } else {
        raise BadValue("\{dimensions} numbers")
      }
    },
  }
}

///|
/// Something with a fixed set of values. `text` is what each is stored as.
pub(open) trait Choice {
  fn text(Self) -> String
}

///|
/// A state. Besides its value it says which states it goes on to.
pub(open) trait State: Choice {
  fn next(Self) -> Array[Self]
}

///|
fn[C : Choice] choice(all : Array[C], plan : @plan.TypePlan) -> Type[C] {
  // A copy: whoever wrote the list cannot change what was declared.
  let all = all.copy()
  let wanted = "one of \{all.map(c => c.text()).join(", ")}"
  {
    plan,
    enc: c => {
      if !all.iter().any(x => x.text() == c.text()) {
        raise BadValue(wanted)
      }
      Text(c.text())
    },
    dec: v => {
      for c in all {
        if v == Text(c.text()) {
          return c
        }
      }
      raise BadValue(wanted)
    },
  }
}

///|
pub fn[C : Choice] one_of(all : Array[C]) -> Type[C] {
  choice(all, OneOf(all.map(c => c.text())))
}

///|
pub fn[T] opt(t : Type[T]) -> Type[T?] {
  {
    plan: Opt(t.plan),
    enc: v => if v is Some(x) { (t.enc)(x) } else { Null },
    dec: v => if v is Null { None } else { Some((t.dec)(v)) },
  }
}

///|
pub fn[T] list(t : Type[T]) -> Type[Array[T]] {
  {
    plan: List(t.plan),
    enc: xs => {
      let out = []
      for x in xs {
        out.push((t.enc)(x))
      }
      Many(out)
    },
    dec: v => {
      guard v is Many(xs) else { raise BadValue("a list") }
      let out = []
      for x in xs {
        out.push((t.dec)(x))
      }
      out
    },
  }
}

///|
/// What an item of a payload says a column shall become. Not given, it stays; `To(None)` empties it.
#derive(Eq, Debug)
pub(all) enum Edit[T] {
  Keep
  To(T)
}

///|
pub fn[T] edit(t : Type[T]) -> Type[Edit[T]] {
  {
    plan: Edit(t.plan),
    enc: v => {
      match v {
        Keep => One(Map([]))
        To(x) => One(Map([("to", (t.enc)(x))]))
      }
    },
    dec: v => {
      guard v is One(m) else { raise BadValue("a change") }
      match m.get("to") {
        Some(x) => To((t.dec)(x))
        None => Keep
      }
    },
  }
}

///|
fn[R] id_type(to : String) -> Type[Id[R]] {
  {
    plan: Id(to),
    enc: id => Text(id.raw),
    dec: v => if v is Text(raw) { { raw, } } else { raise BadValue("an id") },
  }
}

///|
fn[R] version_type() -> Type[Version[R]] {
  {
    plan: Text(1, 1000),
    enc: v => Text(v.raw),
    dec: v => {
      if v is Text(raw) {
        { raw, }
      } else {
        raise BadValue("a version")
      }
    },
  }
}

///|
/// A reference that can change. `why`: why the change is not a new row, which would leave a trace.
pub fn[R] points_to(to : Name[R], why~ : String = "") -> Type[Points[R]] {
  {
    plan: Points(to.raw, why),
    enc: p => Text(p.raw),
    dec: v => if v is Text(raw) { { raw, } } else { raise BadValue("an id") },
  }
}

///|
/// A secret value. Printing it gives `***`; `expose` is written where it is needed.
pub struct Secret[T] {
  priv value : T
}

///|
pub fn[T] Secret::of(value : T) -> Secret[T] {
  { value, }
}

///|
pub fn[T] Secret::expose(self : Secret[T]) -> T {
  self.value
}

///|
pub impl[T] Show for Secret[T] with fn output(_self, logger) {
  logger.write_string("***")
}

///|
pub impl[T] @debug.Debug for Secret[T] with fn to_repr(_self) {
  @debug.Repr::string("***")
}

///|
/// Not in a result, an event or an error unless it is asked for by name.
pub fn[T] secret(t : Type[T]) -> Type[Secret[T]] {
  {
    plan: Secret(t.plan),
    enc: v => (t.enc)(v.value),
    dec: v => { value: (t.dec)(v), },
  }
}

///|
/// Personal data. What was there reads as `Erased` after the person is erased, which is neither empty text nor
/// `Known(None)`. Only erasing makes it: an application can take `Erased` apart, not make one.
#derive(Eq)
pub enum Personal[T] {
  Known(T)
  Erased
}

///|
pub fn[T] Personal::of(value : T) -> Personal[T] {
  Known(value)
}

///|
/// Changes it without taking it out: what is erased stays erased, and `change` is not called.
pub fn[T, U] Personal::inside(
  self : Personal[T],
  change : (T) -> U raise?,
) -> Personal[U] raise? {
  match self {
    Known(x) => Known(change(x))
    Erased => Erased
  }
}

///|
pub impl[T] @debug.Debug for Personal[T] with fn to_repr(self) {
  @debug.Repr::string(if self is Erased { "<erased>" } else { "<personal>" })
}

///|
fn[T] personal_as(t : Type[T], on_record : Bool) -> Type[Personal[T]] {
  {
    plan: Personal(t.plan, on_record~),
    enc: v => if v is Known(x) { (t.enc)(x) } else { Gone },
    dec: v => if v is Gone { Erased } else { Known((t.dec)(v)) },
  }
}

///|
/// Personal data that may be absent, as it is told of another row: none where there is no row or no value
/// in it, `Some(Erased)` where there was one and it is erased. It is stored as what it is made from.
fn[T] apart(t : Type[Personal[T?]]) -> Type[Personal[T]?] {
  {
    plan: t.plan.apart(),
    enc: v => {
      (t.enc)(
        match v {
          None => Known(None)
          Some(Known(x)) => Known(Some(x))
          Some(Erased) => Erased
        },
      )
    },
    dec: v => {
      match (t.dec)(v) {
        Known(None) => None
        Known(Some(x)) => Some(Known(x))
        Erased => Some(Erased)
      }
    },
  }
}

///|
/// Data about a person, erased with him. It is the outermost word: `personal(opt(text(…)))`. A
/// column has to say whose it is, with `held_by`.
///
/// Where it may be empty, what was there reads as `Erased` once he is erased, and what was empty still reads as
/// `Known(None)`: to rules, decisions and queries alike. So whoever may see it can still tell whether anything was there.
/// Whoever may not see it can tell nothing.
pub fn[T] personal(t : Type[T]) -> Type[Personal[T]] {
  personal_as(t, false)
}

///|
/// Personal data of which every look is put on record: who saw which row.
pub fn[T] on_record(t : Type[T]) -> Type[Personal[T]] {
  personal_as(t, true)
}

///|
/// Free text that is not about a person, and why. Free text says either this or `personal`.
pub fn[T] not_personal(t : Type[T], why~ : String = "") -> Type[T] {
  { ..t, plan: NotPersonal(t.plan, why), }
}

///|
/// The key a digest is made with. Its value is given when the application is opened: a digest
/// without a key can be undone by trying every telephone number.
pub struct DigestKey {
  priv name : String
}

///|
pub fn digest_key(name : String) -> DigestKey {
  { name, }
}
