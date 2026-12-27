///|
/// The row an item of a payload names: whose it has to be, and what is locked to tell.
pub fn Teller::named(
  self : Teller,
  n : @plan.NamedPlan,
  entity : (String) -> @plan.EntityPlan?,
  keys : (String) -> Array[@plan.KeyPlan],
) -> Array[String] {
  let each = if n.many { "each " } else { "" }
  let head = "  \{item(n.names)}: \{each}\{n.whose.to}"
  let alone = n.whose.on_its_own.map_or("", why => {
    ", on its own \{because(why)}"
  })
  if !n.whose.looks() {
    self.note(Anyones)
    let missing = n.item.missing.map_or("", r => ", not there: \{told(r.code)}")
    return ["\{head}, anyone's\{missing}\{alone}"]
  }
  let whose = match n.whose.by {
    Anyones => {
      self.note(Anyones)
      "anyone's"
    }
    His(_) => {
      self.note(HisOwn)
      "his own"
    }
    Code(column, given, _) => {
      self.note(Condition)
      "whoever holds the code: \{column.text()} = $\{told(given)}"
    }
  }
  let out = ["\{head}, \{whose}, else not_found\{alone}"]
  if n.whose.by is His(ways) {
    for way in ways {
      out.append(self.lay(way.1, "    by \{told(way.0)}"))
    }
  }
  for a in n.whose.also {
    match a {
      Never(his) => out.append(self.lay(his, "    never"))
      Fits(given, there) =>
        out.append(self.lay(there, "    fits $\{told(given)}"))
    }
  }
  self.note(Locks)
  out.push("    locks: \{self.locks(n.locks(entity, keys)).join("; ")}")
  out
}

///|
/// Where an item stands in the payload. A name with a dot in it is not to pass for an item of a
/// record.
pub fn item(names : Array[String]) -> String {
  names
  .map(name => if name.contains(".") { @text.quoted(name) } else { told(name) })
  .join(".")
}

///|
fn Teller::locks(
  self : Teller,
  locks : Array[@plan.NamedLock],
) -> Array[String] {
  let rows = []
  let sets = []
  for lock in locks {
    match lock {
      Rows(of, how) => rows.push("\{of} \{strength(how)}")
      Found(of, by) => {
        self.note(FoundBy)
        sets.push("\{of} found by (\{by.join(", ")}), still that one")
      }
      OneOf(of) =>
        sets.push("\{of} one matching row, lowest id, still that one")
      NoneOf(set) => {
        let looks_at = set.looks_at.map(c => {
          if c.derived {
            self.note(Remark)
            "\{c.column} [derived: whoever keeps it up to date locks the anchor row first too]"
          } else {
            c.column
          }
        })
        sets.push(
          "guards the set \{set.of} within \{set.within}, anchor \{set.anchor}, looks at \{looks_at.join(", ")}",
        )
      }
    }
  }
  rows.sort_by(@plan.by_letters)
  sets.sort_by(@plan.by_letters)
  [..sets, ..rows]
}

///|
/// A condition in lines, one for each thing that has to hold, so that what was changed is one line.
/// Only what is too long for a line and leaves a choice is taken apart further.
fn Teller::lay(self : Teller, x : @plan.Ast, label : String) -> Array[String] {
  let x = x.numbered()
  match flat(x, And) {
    [one] if flat(one, Or) is [_] => ["\{label}: \{self.expr(one)}"]
    all => {
      let left = label.length() - label.trim_start().length()
      let out = ["\{label}:"]
      for one in all {
        self.lay_one(one, "\{" ".repeat(left)}  - ", out)
      }
      out
    }
  }
}

///|
fn Teller::lay_one(
  self : Teller,
  x : @plan.Ast,
  before : String,
  out : Array[String],
) -> Unit {
  let said = self.expr(x)
  let deeper = "\{" ".repeat(before.length())}- "
  let long = said.length() > 72
  match (flat(x, Or), flat(x, And)) {
    ([_, _, ..] as any, _) if long => {
      out.push("\{before}any of:")
      any.each(one => self.lay_one(one, deeper, out))
    }
    (_, [_, _, ..] as all) if long => {
      out.push("\{before}all of:")
      all.each(one => self.lay_one(one, deeper, out))
    }
    ([_, _, ..], _) | (_, [_, _, ..]) if x is Apply(And | Or, _) =>
      // The brackets around several joined by one word.
      out.push("\{before}\{said[1:said.length() - 1]}")
    _ => out.push("\{before}\{said}")
  }
}

///|
/// How strongly a row is held.
fn strength(how : @plan.Strength) -> String {
  match how {
    KeyShare => "key share"
    Share => "share"
    Change => "change"
    Strong => "strong"
  }
}
