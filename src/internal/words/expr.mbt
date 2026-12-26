///|
/// A condition or a value, in words.
pub fn Teller::expr(self : Teller, x : @plan.Ast) -> String {
  match x {
    Cell(row, path) => "\{row_name(row)}\{path.text()}"
    IdOf(row) => "\{row_name(row)}id"
    Mine(path) => {
      self.note(Condition)
      "me.\{path.text()}"
    }
    MineId => {
      self.note(Condition)
      "me.id"
    }
    Claim(name, _) => {
      self.note(Condition)
      "me.claim(\{told(name)})"
    }
    IsLive(who, id) =>
      if who.only is [] {
        "\{told(who.name)}.is_live(\{self.expr(id)})"
      } else {
        "(\{self.used(who)}).is_live(\{self.expr(id)})"
      }
    Lit(v) => lit(v)
    Now => "now"
    Held(h) => {
      let at = h.at.map(hop => hop.via).join(".")
      if at == "" {
        // Of a row of another table which one it is has to be told.
        let row = row_name(h.on)
        if h.on is Beside(_) {
          "\{row[:row.length() - 1]} is <\{told(h.name)}>"
        } else {
          "is <\{told(h.name)}>"
        }
      } else {
        "\{row_name(h.on)}\{at} is <\{told(h.name)}>"
      }
    }
    Apply(op, parts) => self.apply(x, op, parts)
    Arg(name, _) => {
      self.note(Condition)
      "$\{told(name)}"
    }
    IfGiven(name, y) => "if given $\{told(name)}: \{self.expr(y)}"
    Beside(b) => self.beside(b)
    EvenLate(why) =>
      "now (HOWEVER LATE IT IS DONE, because \{@text.quoted(why)})"
    Received => "when it was received"
    Setting(name, _) => "setting \{told(name)}"
    Answer(name, _) => "answer.\{told(name)}"
    Newborn(row) => {
      let row = row_name(row)
      "\{row[:row.length() - 1]} is newborn"
    }
    HowMany(set) =>
      "how many \{set.entity} whose \{set.within} is \{self.expr(set.of)}: \{self.expr(set.where_)}"
  }
}

///|
/// What there is in another table.
fn Teller::beside(self : Teller, b : @plan.BesidePlan) -> String {
  let by = b.under.unwrap_or([]).map(p => told(p.name)).join(", ")
  if b.at is Some(path) {
    return "\{path.text()} is visible under \{by}"
  }
  let what = match b.asked {
    There => "has"
    HowMany => "count"
  }
  let under = if b.under is None { "" } else { " under \{by}" }
  "\{what}(\{b.entity} x\{b.number}\{under}: \{self.expr(b.where_)})"
}

///|
fn Teller::apply(
  self : Teller,
  x : @plan.Ast,
  op : @plan.Op,
  parts : Array[@plan.Ast],
) -> String {
  match (op, parts) {
    (And, _) => "(\{flat(x, And).map(y => self.expr(y)).join(" and ")})"
    (Or, _) => "(\{flat(x, Or).map(y => self.expr(y)).join(" or ")})"
    (Not, [Apply(IsNone, [a])]) => "\{self.expr(a)} is some"
    (Not, [Apply(Equal, [a, b])]) => "\{self.expr(a)} != \{self.expr(b)}"
    (Not, [Apply(In, [a, .. all])]) =>
      "\{self.expr(a)} not in (\{all.iter().map(y => self.expr(y)).join(", ")})"
    (Not, [Apply(Not, [a])]) => self.expr(a)
    (Not, [a]) => {
      let said = self.expr(a)
      // What counts where there is no value is told at the end of what is turned around, so it stays
      // inside the brackets.
      if said.has_suffix(": yes)") || said.has_suffix(": no)") {
        "not (\{said})"
      } else {
        "not \{said}"
      }
    }
    (IsNone, [a]) => "\{self.expr(a)} is none"
    (In, [a, .. all]) =>
      "\{self.expr(a)} in (\{all.iter().map(y => self.expr(y)).join(", ")})"
    (Equal, [a, b]) => "\{self.expr(a)} = \{self.expr(b)}"
    (Less, [a, b]) => "\{self.expr(a)} < \{self.expr(b)}"
    (AtMost, [a, b]) => "\{self.expr(a)} <= \{self.expr(b)}"
    (Contains, [a, b]) => "\{self.expr(a)} contains \{self.expr(b)}"
    (Add | Later, [a, b]) => "\{self.expr(a)} + \{self.term(b)}"
    (Sub | Since, [a, b]) => "\{self.expr(a)} - \{self.term(b)}"
    (Times, [a, b]) => "\{self.term(a)} times \{self.term(b)}"
    (Over(round), [a, n, zero]) => {
      let way = match round {
        Down => "down"
        Up => "up"
        HalfEven => "half even"
      }
      "\{self.term(a)} over \{self.term(n)} (\{way}, if zero: \{self.expr(zero)})"
    }
    (Known(if_none), [a, b]) =>
      if needs(b, a) && !(b is Apply(Known(other), _) && other != if_none) {
        self.note(IfNone)
        answered(self.expr(b), lacks(a), if_none)
      } else if if_none {
        "(\{self.expr(a)} is none or \{self.expr(b)})"
      } else {
        "(\{self.expr(a)} is some and \{self.expr(b)})"
      }
    (UnlessErased(if_erased), [_, b]) => {
      self.note(IfErased)
      answered(self.expr(b), "erased", if_erased)
    }
    (There | Opened, [a]) => self.expr(a)
    // What is erased stays so: that needs no word where the value goes into a column of the same person.
    (Inside, [_, b]) => self.expr(b)
    (OrElse, [a, b]) => {
      self.note(IfNone)
      "\{self.expr(a)} (if none: \{self.expr(b)})"
    }
    (OrErased, [a, b]) => "\{self.expr(a)} (if erased: \{self.expr(b)})"
    (OrHidden, [a, b]) => "\{self.expr(a)} (if hidden: \{self.expr(b)})"
    (OrKeep, [a, b]) => "\{self.expr(a)} (if not given: \{self.expr(b)})"
    (If, [c, a, b]) =>
      "(if \{self.expr(c)} then \{self.expr(a)} else \{self.expr(b)})"
    (DateOf, [a, zone]) => "the date of \{self.expr(a)} in \{self.expr(zone)}"
    (WeekdayOf, [a, zone]) =>
      "the weekday of \{self.expr(a)} in \{self.expr(zone)}"
    (MinuteOfDay, [a, zone]) =>
      "the minute of day of \{self.expr(a)} in \{self.expr(zone)}"
    (MomentOf, [day, minute, zone]) =>
      "the moment \{self.expr(day)}, minute \{self.expr(minute)} in \{self.expr(zone)}"
    (DaysAfter, [day, n]) =>
      "the day \{self.term(n)} days after \{self.expr(day)}"
    (Digest(key), [a]) => "digest of \{self.expr(a)} with key \{told(key)}"
    _ => abort("an operation with the wrong number of parts")
  }
}

///|
/// The number in brackets where a sum stands in a sum.
fn Teller::term(self : Teller, x : @plan.Ast) -> String {
  if x is Apply(Add | Sub | Later | Since | Times | Over(_), _) {
    "(\{self.expr(x)})"
  } else {
    self.expr(x)
  }
}

///|
fn row_name(row : @plan.Row) -> String {
  match row {
    Host => "host."
    Event => "event."
    Was => "event.was."
    After => "after."
    Line => ""
    Beside(n) => "x\{n}."
  }
}

///|
/// The parts joined by the same word, in one row. A condition on an optional value that asks several
/// things of it is told as several, each with what counts where there is none.
fn flat(x : @plan.Ast, op : @plan.Op) -> Array[@plan.Ast] {
  match x {
    Apply(Known(false), [a, b]) if op is And && needs(b, a) =>
      flat(b, And).map(y => {
        if needs(y, a) {
          Apply(Known(false), [a, y])
        } else {
          y
        }
      })
    Apply(o, parts) if o == op => parts.map(y => flat(y, op)).flatten()
    _ => [x]
  }
}

///|
/// The condition compares the value of `a` itself, so that it is asked needs no words of its own.
fn needs(x : @plan.Ast, a : @plan.Ast) -> Bool {
  let there : @plan.Ast = Apply(There, [a])
  match x {
    Apply(Equal | Less | AtMost | Contains, parts) => parts.contains(there)
    Apply(In, [y, ..]) => y == there
    Apply(And, parts) => parts.iter().any(y => needs(y, a))
    Apply(Or, parts) => parts.iter().all(y => needs(y, a))
    Apply(Known(false), [_, y]) => needs(y, a)
    y => y == there
  }
}

///|
/// What is not there where an optional value has none: the column itself, or a reference on the way.
fn lacks(x : @plan.Ast) -> String {
  let (path, row) = match x {
    Mine(path) => (path, "me.")
    Cell(row, path) => (path, row_name(row))
    _ => return "none"
  }
  let out = []
  for i, hop in path.hops {
    if hop.maybe {
      let to_here = [..path.hops[:i].iter().map(h => h.via), hop.via]
      out.push("\{row}\{to_here.join(".")}")
    }
  }
  if out is [] {
    // Only the value itself can be missing: there is nothing to tell apart.
    return "none"
  }
  if path.ty.nullable() {
    out.push("\{row}\{path.text()}")
  }
  "\{out.join(", ")} none"
}

///|
/// The sentence and, at its end, what counts where the value is not there. The same is said once,
/// and where several have one answer they are told together.
fn answered(said : String, lacking : String, yes : Bool) -> String {
  let end = if yes { ": yes)" } else { ": no)" }
  if said.has_suffix(end) && said.rev_find(" (if ") is Some(i) {
    let what = said[i + 5:said.length() - end.length()].to_owned()
    if !what.contains(": ") && !what.contains(")") {
      let all = what.split(" or ").map(s => s.to_owned()).collect()
      return if all.contains(lacking) {
        said
      } else {
        "\{said[:i]} (if \{what} or \{lacking}\{end}"
      }
    }
  }
  "\{said} (if \{lacking}\{end}"
}

///|
fn lit(v : @plan.Lit) -> String {
  match v {
    NoValue => "none"
    Text(s) | Choice(s) => @text.quoted(s, quote='\'')
    Int(n) => n.to_string()
    Bool(b) => b.to_string()
    Span(ms) => span(ms)
    Decimal(units, scale) => decimal(units, scale)
    Empty => "[]"
    Forever => "forever"
    Of(ty, v) => {
      // Wherever in it such a thing stands, the listing repeats none of it.
      let mut kept_back : String? = None
      ty.walk(t => {
        match t {
          Secret(_) => kept_back = Some("a secret")
          Personal(_, _) =>
            if kept_back is None {
              kept_back = Some("personal data")
            }
          _ => ()
        }
      })
      match (kept_back, ty, v) {
        (Some(what), _, _) => "\{what} written in the code"
        (None, Time, Int(ms)) => "the moment \{ms}ms"
        (None, Date, Int(day)) => @calendar.day_text(day)
        (None, Zone, Text(name)) =>
          if @calendar.other_name_of(name) is Some(zone) {
            "\{@text.quoted(name, quote='\'')} (another name of \{zone})"
          } else {
            @text.quoted(name, quote='\'')
          }
        (None, _, v) => value(v)
      }
    }
  }
}

///|
fn value(v : @plan.Value) -> String {
  match v {
    Null => "none"
    Text(s) => @text.quoted(s, quote='\'')
    Int(n) => n.to_string()
    Real(n) => n.to_string()
    Bool(b) => b.to_string()
    Many(all) => "[\{all.map(value).join(", ")}]"
    One(all) => {
      let parts = all
        .iter()
        .map(x => "\{@text.quoted(x.0, quote='\'')}: \{value(x.1)}")
        .collect()
      "{\{parts.join(", ")}}"
    }
    Floats(all) => "\{all.length()} numbers"
    Gone => "erased"
  }
}

///|
/// `1d12h`, `30s`.
fn span(ms : Int64) -> String {
  if ms < 0L {
    // The smallest number has no opposite.
    return if ms == -ms { "\{ms}ms" } else { "-\{span(-ms)}" }
  }
  let out = StringBuilder()
  let mut left = ms
  for
    unit in [
      (86400000L, "d"),
      (3600000L, "h"),
      (60000L, "m"),
      (1000L, "s"),
      (1L, "ms"),
    ] {
    if left >= unit.0 {
      out.write_string("\{left / unit.0}\{unit.1}")
      left = left % unit.0
    }
  }
  if ms == 0L {
    "0s"
  } else {
    out.to_string()
  }
}

///|
fn decimal(units : Int64, scale : Int32) -> String {
  let text = units.to_string()
  let (sign, digits) = match text.strip_prefix("-") {
    Some(rest) => ("-", rest.to_owned())
    None => ("", text)
  }
  if scale <= 0 {
    return text
  }
  let digits = digits.pad_start(scale + 1, '0')
  let point = digits.length() - scale
  "\{sign}\{digits[:point]}.\{digits[point:]}"
}
