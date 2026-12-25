///|
/// What one transaction holds. It has no public way to add to it but `take`, and it begins empty.
pub struct Held {
  priv tx : &@driver.TransactionConn
  priv rows : Map[@plan.RowKey, @plan.Strength]
  /// Of the doors, whether it is held alone.
  priv doors : Map[(Int32, Int32), Bool]
  priv keys : Map[Int64, Unit]
  /// Rows that were not there when they were to be locked.
  priv missed : Map[@plan.RowKey, Unit]
  /// Everything that was asked for, got or not.
  priv asked : Wanted
  /// In the order they were taken.
  priv taken : Array[Taken]
  /// The last of all that is held, in the one order.
  priv mut top : Place?
}

///|
pub fn Held::none(tx : &@driver.TransactionConn) -> Held {
  {
    tx,
    rows: Map([]),
    doors: Map([]),
    keys: Map([]),
    missed: Map([]),
    asked: Wanted::new(),
    taken: [],
    top: None,
  }
}

///|
pub fn Held::row(self : Held, row : @plan.RowKey) -> @plan.Strength? {
  self.rows.get(row)
}

///|
/// `name` as `@names.key_lock` gives it.
pub fn Held::key(self : Held, name : String) -> Bool {
  self.keys.contains(number_of(name))
}

///|
/// Whether the row was not there when it was to be locked. Somebody may have put it there since:
/// whoever sees it when he reads again has to `take` it again.
pub fn Held::missed(self : Held, row : @plan.RowKey) -> Bool {
  self.missed.contains(row)
}

///|
/// The transaction the locks were taken in. `land` writes through this one and no other.
pub fn Held::tx(self : Held) -> &@driver.TransactionConn {
  self.tx
}

///|
#derive(Eq, Debug)
pub(all) enum Taken {
  Row(@plan.RowKey, @plan.Strength, Array[@plan.Why])
  Key(String)
}

///|
/// Every lock that was taken, in that order. For the general test.
pub fn Held::taken(self : Held) -> Array[Taken] {
  self.taken.copy()
}

///|
/// How many were taken. Whoever has asked what time it is and finds more afterwards has to ask
/// again: somebody with a later time may have been first.
pub fn Held::count(self : Held) -> Int32 {
  self.taken.length()
}

///|
/// What an attempt that came to nothing already knew it needs. The next one takes all of it at the
/// start. It outlives the transaction, and it is no statement about what is held.
pub fn Held::known(self : Held) -> Wanted {
  let out = Wanted::new()
  out.also(self.asked)
  out
}

///|
/// What is to be held: for each row all the reasons, and how strongly for each. The strongest is
/// taken, at once.
pub struct Wanted {
  priv rows : Map[@plan.RowKey, Map[@plan.Why, @plan.Strength]]
  priv keys : Map[String, Unit]
  priv firsts : Map[String, Unit]
}

///|
pub fn Wanted::new() -> Wanted {
  { rows: Map([]), keys: Map([]), firsts: Map([]), }
}

///|
pub fn Wanted::row(
  self : Wanted,
  row : @plan.RowKey,
  strength : @plan.Strength,
  why : @plan.Why,
) -> Unit {
  let whys = match self.rows.get(row) {
    Some(whys) => whys
    None => {
      let whys : Map[@plan.Why, @plan.Strength] = Map([])
      self.rows[row] = whys
      whys
    }
  }
  whys[why] = match whys.get(why) {
    Some(before) => before.stronger(strength)
    None => strength
  }
}

///|
pub fn Wanted::key(self : Wanted, name : String) -> Unit {
  self.keys[name] = ()
}

///|
/// A key that is locked before everything else, the doors too: that of the same thing asked twice.
/// Whether it was done already is known before any row is.
pub fn Wanted::first(self : Wanted, name : String) -> Unit {
  self.firsts[name] = ()
}

///|
/// Everything the other wants as well.
pub fn Wanted::also(self : Wanted, other : Wanted) -> Unit {
  for row, whys in other.rows {
    for why, strength in whys {
      self.row(row, strength, why)
    }
  }
  for name, _ in other.keys {
    self.key(name)
  }
  for name, _ in other.firsts {
    self.first(name)
  }
}
