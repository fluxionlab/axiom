// The one place where JSON from outside becomes the values of a declaration: what a caller gives an
// interaction, what another system reports, and what it answers. Only the form is looked at; whether
// a row is there and whose it is, is asked where the dispatch is done.

///|
/// What will not do: where it stands, and what it has to be. The value is never in it, as it may be
/// personal data or a secret and this goes to the log.
#derive(Eq, Debug)
pub(all) suberror Unfit {
  Unfit(field~ : String, rule~ : String, limit~ : Int32?)
}

///|
/// The values of these items. One that need not be given and is not is the same as one given as null.
/// Of one that says what a column is to become, not to give it leaves the column, and null empties it.
pub fn read(
  items : Array[@plan.ItemPlan],
  told : Json,
) -> @plan.Cells raise Unfit {
  record(items, told, "")
}

///|
/// The same for values that are there already: what need not be given and is not, is told as null.
pub fn filled(
  items : Array[@plan.ItemPlan],
  cells : @plan.Cells,
) -> @plan.Cells {
  let out = cells.copy()
  for item in items {
    match out.get(item.name) {
      Some(value) => out[item.name] = filled_value(item.ty, value)
      None => if absent(item.ty) is Some(value) { out[item.name] = value }
    }
  }
  out
}

///|
fn filled_value(ty : @plan.TypePlan, value : @plan.Value) -> @plan.Value {
  match (ty, value) {
    (Secret(ty) | Personal(ty, ..) | NotPersonal(ty, _) | Opt(ty), _) =>
      filled_value(ty, value)
    (Edit(ty), One(cells)) if cells.get("to") is Some(to) =>
      One({ "to": filled_value(ty, to) })
    (List(ty), Many(all)) => Many(all.map(v => filled_value(ty, v)))
    (Record(record), One(cells)) => One(filled(record.items, cells))
    _ => value
  }
}

///|
/// What it is when nothing is said of it; None where something has to be.
fn absent(ty : @plan.TypePlan) -> @plan.Value? {
  match ty {
    Opt(_) => Some(Null)
    Edit(_) => Some(One(Map([])))
    Secret(ty) | Personal(ty, ..) | NotPersonal(ty, _) => absent(ty)
    _ => None
  }
}

///|
fn[T] unfit(field : String, rule : String, limit? : Int32) -> T raise Unfit {
  raise Unfit(field~, rule~, limit~)
}

///|
fn record(
  items : Array[@plan.ItemPlan],
  told : Json,
  at : String,
) -> @plan.Cells raise Unfit {
  guard told is Object(told) else { unfit(at, "record") }
  let place = (name : String) => if at == "" { name } else { "\{at}.\{name}" }
  for name, _ in told {
    if !items.iter().any(i => i.name == name) {
      unfit(place(shown(name)), "unknown")
    }
  }
  let out : @plan.Cells = Map([])
  for item in items {
    out[item.name] = match told.get(item.name) {
      Some(value) => one(item.ty, value, place(item.name))
      None =>
        match absent(item.ty) {
          Some(value) => value
          None => unfit(place(item.name), "required")
        }
    }
  }
  out
}

///|
/// A name nobody declared, short enough for a line of a log.
fn shown(name : String) -> String {
  let out = StringBuilder()
  for i, c in @text.without_half_pairs(name) {
    if i == 100 {
      break
    }
    out.write_char(if c < ' ' { ' ' } else { c })
  }
  out.to_string()
}

///|
fn one(
  ty : @plan.TypePlan,
  told : Json,
  at : String,
) -> @plan.Value raise Unfit {
  match (ty, told) {
    (Opt(_), Null) => Null
    (Opt(ty) | Secret(ty) | Personal(ty, ..) | NotPersonal(ty, _), _) =>
      one(ty, told, at)
    (Edit(ty), _) => One({ "to": one(ty, told, at) })
    // Null is a value of JSON as any other.
    (Json, _) => {
      if @text.json_is_too_deep(told) {
        unfit(at, "levels", limit=@text.MAX_JSON_DEPTH)
      }
      if @text.json_has_half_pair(told) {
        unfit(at, "characters")
      }
      if not_a_number(told) {
        unfit(at, "number")
      }
      Text(@text.json_text(told))
    }
    (_, Null) => unfit(at, "required")
    (Text(least, most), String(s)) => Text(text(s, least, most, at))
    (Text(_, _), _) => unfit(at, "text")
    (Id(_) | Points(_, _), String(s)) => Text(sound(s, at))
    (Id(_) | Points(_, _), _) => unfit(at, "id")
    (OneOf(names), String(s)) if names.contains(s) => Text(s)
    (OneOf(_), _) => unfit(at, "one_of")
    (Bool, True) => Bool(true)
    (Bool, False) => Bool(false)
    (Bool, _) => unfit(at, "bool")
    (Int | Time | Span, Number(n, repr~)) =>
      match whole(@text.number_text(n, repr), 0) {
        // Another number may have been written, and nobody can tell any more.
        Some(_) if @text.may_be_rounded(n, repr) => unfit(at, "exact")
        Some(n) => Int(n)
        None => unfit(at, "integer")
      }
    (Int | Time | Span, _) => unfit(at, "integer")
    // Many a writer of JSON would round it as a number, so it is taken as a text too.
    (Decimal(digits, after), String(s)) => Int(decimal(s, digits, after, at))
    (Decimal(digits, after), Number(n, repr~)) => {
      let n = if @text.may_be_rounded(n, repr) {
        unfit(at, "exact")
      } else {
        decimal(@text.number_text(n, repr), digits, after, at)
      }
      Int(n)
    }
    (Decimal(_, _), _) => unfit(at, "decimal")
    (List(ty), Array(all)) => {
      let out = []
      for i, v in all {
        out.push(one(ty, v, "\{at}[\{i}]"))
      }
      Many(out)
    }
    (List(_), _) => unfit(at, "list")
    (Record(record_), _) => One(record(record_.items, told, at))
    (Vector(n), Array(all)) => {
      guard all.length() == n else { unfit(at, "length", limit=n) }
      let out = []
      for v in all {
        guard v is Number(x, ..) && !x.is_nan() && !x.is_inf() else {
          unfit(at, "number")
        }
        out.push(x)
      }
      if out.iter().all(x => x == 0.0) {
        unfit(at, "not_all_zero")
      }
      Floats(out)
    }
    (Vector(n), _) => unfit(at, "length", limit=n)
    // As it was told to whoever handed it in.
    (
      Blob,
      Object(
        {
          "key": String(key),
          "size": Number(n, repr~),
          "media": String(media),
          ..
        } as all,
      ),
    ) if all.length() == 3 =>
      match whole(@text.number_text(n, repr), 0) {
        Some(size) =>
          Many([Text(sound(key, at)), Int(size), Text(sound(media, at))])
        None => unfit(at, "blob")
      }
    (Blob, _) => unfit(at, "blob")
    (Date, String(s)) if day(s) is Some(day) => Int(day)
    (Date, _) => unfit(at, "date")
    (Zone, String(s)) if @calendar.is_zone(s) => Text(s)
    (Zone, _) => unfit(at, "zone")
  }
}

///|
/// The day a text as 2026-03-08 is; None where it is written otherwise, or there is no such day.
fn day(s : String) -> Int64? {
  guard s.length() == 10 && s[4] == '-' && s[7] == '-' else { return None }
  let numbers = [0, 0, 0]
  let mut n = 0
  for i in 0..<10 {
    if i == 4 || i == 7 {
      n += 1
      continue
    }
    guard s[i] is ('0'..<='9') else { return None }
    numbers[n] = numbers[n] * 10 + (s[i].to_int() - '0')
  }
  @calendar.day_of_civil(numbers[0], numbers[1], numbers[2])
}

///|
/// Text a database takes.
fn sound(s : String, at : String) -> String raise Unfit {
  if s.contains("\u{0}") || @text.has_half_pair(s) {
    unfit(at, "characters")
  }
  s
}

///|
fn text(
  s : String,
  least : Int32,
  most : Int32,
  at : String,
) -> String raise Unfit {
  let n = sound(s, at).iter().count()
  if n < least {
    unfit(at, "at_least", limit=least)
  }
  if n > most {
    unfit(at, "at_most", limit=most)
  }
  if least > 0 && @text.is_blank(s) {
    unfit(at, "not_blank")
  }
  s
}

///|
/// The number without its point; nothing is cut off or rounded.
fn decimal(
  s : String,
  digits : Int32,
  after : Int32,
  at : String,
) -> Int64 raise Unfit {
  guard @text.number_of_text(s) is Some((_, _, shift)) else {
    unfit(at, "decimal")
  }
  guard whole(s, after) is Some(n) else {
    if shift + after.to_int64() < 0L {
      unfit(at, "digits_after", limit=after)
    }
    unfit(at, "digits", limit=digits)
  }
  let mut left = digits
  let mut rest = n
  while rest != 0L && left > 0 {
    rest = rest / 10L
    left -= 1
  }
  if rest != 0L {
    unfit(at, "digits", limit=digits)
  }
  n
}

///|
/// The number that is written there times ten for each of `places`, if that is an integer of 64 bits.
fn whole(written : String, places : Int32) -> Int64? {
  guard @text.number_of_text(written) is Some((negative, digits, shift)) else {
    return None
  }
  if digits == "0" {
    return Some(0L)
  }
  let zeros = shift + places.to_int64()
  guard zeros >= 0L && digits.length().to_int64() + zeros <= 19L else {
    return None
  }
  let all = (if negative { "-" } else { "" }) +
    digits +
    "0".repeat(zeros.to_int())
  Some(@string.parse_int64(all)) catch {
    _ => None
  }
}

///|
/// NaN or infinity somewhere in it, which no JSON can write.
fn not_a_number(told : Json) -> Bool {
  match told {
    Number(n, repr~) => @text.number_text(n, repr).has_prefix("\"")
    Array(all) => all.iter().any(not_a_number)
    Object(all) => all.values().any(not_a_number)
    _ => false
  }
}
