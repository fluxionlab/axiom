///|
/// How strongly a row is locked while it is only looked at.
#derive(Eq, Debug)
pub(all) enum Strength {
  /// Nothing but that it is there, and what never changes, was asked.
  KeyShare
  /// Something that may change was asked.
  Share
}

///|
/// What is held until the commit because the answer to whose a row is went by it.
#derive(Eq, Debug)
pub(all) enum LockPlan {
  /// Every row of this entity that was looked at.
  Rows(String, Strength)
  /// The row of this entity these columns lead to: that it is still the same one is asked again under
  /// the lock.
  Found(String, Array[String])
  /// One of the rows of this entity that fit, the one with the lowest id; asked again in the same way.
  OneOf(String)
  /// That there is none.
  NoneOf(SetPlan)
}

///|
/// A set in which there has to be none that fits. The anchor row stands for all of them: whoever
/// asks holds it shared, so whoever brings a row into the set has to take it more strongly.
#derive(Eq, Debug)
pub(all) struct SetPlan {
  /// The entity of the rows in the set.
  of : String
  /// The column that groups them, and the entity of the row it points at.
  within : String
  anchor : String
  /// The columns that decide whether one fits, and whether each is derived.
  looks_at : Array[(String, Bool)]
}

///|
/// The rows that are locked to tell whose the named row is. A row of which only what never changes
/// was asked is held so that it stays there; any other is shared, and so is one with personal data
/// that was asked, for erasing changes it, and every row on the way to somebody who has to count.
///
/// His own row is held by every interaction so that it stays there; it is in the list only where
/// something was asked of it that may change.
pub fn NamedPlan::locks(
  self : NamedPlan,
  entity : (String) -> EntityPlan?,
) -> Array[LockPlan] {
  let me = self.who.of.map_or("", e => e.name)
  let rows : Map[String, Strength] = Map([(self.whose.to, KeyShare)])
  let out : Array[LockPlan] = []
  let hold = (of : String, share : Bool) => {
    if share || !rows.contains(of) {
      rows[of] = if share { Share } else { KeyShare }
    }
  }
  let add = (lock : LockPlan) => if !out.contains(lock) { out.push(lock) }
  let changes = (of : String, column : String) => {
    match entity(of).bind(e => e.column(column)) {
      Some(c) => !(c.how is (Fixed | Link | Caller(_))) || c.ty.personal()
      None => true
    }
  }
  for way in self.whose.ways() {
    // Of each number the last one met is the one the columns that follow are in.
    let missing : Map[Row, Bool] = Map([])
    way.1.look(line=self.whose.to, me~, x => {
      match x {
        Column(row, read) => {
          if row is Some(r) && missing.get(r) is Some(true) {
            return
          }
          let mut at = read.from
          let mut own = row is None
          for hop in read.hops() {
            if hop.now || !own {
              hold(at, hop.now)
            }
            at = hop.to
            own = false
          }
          let share = read.path is Some(p) && changes(at, p.column)
          if share || !own {
            hold(at, share)
          }
        }
        Row(h, side) => {
          missing[Beside(h.row)] = side < 0
          if side < 0 {
            guard h.batch() is Some((within, anchor)) else { return }
            hold(anchor, true)
            let looks_at : Array[(String, Bool)] = []
            h.cond.look(line="", me="", y => {
              if y is Column(Some(Beside(n)), { path: Some(p), .. }) &&
                n == h.row &&
                !looks_at.iter().any(c => c.0 == p.column) {
                looks_at.push(
                  (
                    p.column,
                    entity(h.of).bind(e => e.column(p.column))
                    is Some({ how: Derived | Tail(_, _), .. }),
                  ),
                )
              }
            })
            looks_at.sort_by((a, b) => by_letters(a.0, b.0))
            add(NoneOf({ of: h.of, within, anchor, looks_at, }))
          } else {
            let by = h.found_by()
            if by.contains("id") {
              return
            }
            let keys = entity(h.of).map_or([], e => e.keys)
            match
              keys
              .iter()
              .find_first(k => k.columns.iter().all(c => by.contains(c))) {
              Some(key) => add(Found(h.of, key.columns))
              None => add(OneOf(h.of))
            }
          }
        }
        Live(who, id) => {
          who.shares(hold)
          id.look(line=self.whose.to, me~, y => {
            if y is Column(_, read) {
              read.hops().each(hop => hold(hop.to, true))
            }
          })
        }
      }
    })
  }
  for row in rows {
    out.push(Rows(row.0, row.1))
  }
  out
}

///|
/// The rows looked at to tell whether somebody counts.
fn WhoPlan::shares(self : WhoPlan, hold : (String, Bool) -> Unit) -> Unit {
  for layer in self.layers() {
    if layer.of is Some(of) {
      hold(of.name, true)
    }
    if layer.layer is Some(l) {
      l.through.hops.each(hop => hold(hop.to, true))
    }
  }
  for t in self.counted_by() {
    t.cond.look(line="", me="", x => {
      match x {
        Column(_, read) => read.hops().each(hop => hold(hop.to, true))
        Live(other, _) => other.shares(hold)
        Row(_, _) => ()
      }
    })
  }
}

///|
/// `String` compares by length first; a reader looks for a name by its letters.
pub fn by_letters(a : String, b : String) -> Int32 {
  let mut i = 0
  while i < a.length() && i < b.length() {
    let order = a.code_unit_at(i).compare(b.code_unit_at(i))
    if order != 0 {
      return order
    }
    i += 1
  }
  a.length().compare(b.length())
}
