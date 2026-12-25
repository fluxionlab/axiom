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
  /// Where the session finds its tables. The numbers of advisory locks are those of the whole
  /// database, so two applications in two schemas of one would otherwise wait for each other.
  priv mut schema : String?
}

///|
/// `schema`: that of the session, for whoever knows it already; else `take` asks for it.
pub fn Held::none(tx : &@driver.TransactionConn, schema? : String) -> Held {
  {
    tx,
    rows: Map([]),
    doors: Map([]),
    keys: Map([]),
    missed: Map([]),
    asked: Wanted::new(),
    taken: [],
    top: None,
    schema,
  }
}

///|
pub fn Held::row(self : Held, row : @plan.RowKey) -> @plan.Strength? {
  self.rows.get(row)
}

///|
/// `name` as `@names.key_lock` gives it.
pub fn Held::key(self : Held, name : String) -> Bool {
  self.keys.contains(number_of(self.where_(), name))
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
fn Held::where_(self : Held) -> String {
  self.schema.unwrap_or("")
}

///|
#derive(Eq, Debug)
pub(all) enum Taken {
  Row(@plan.RowKey, @plan.Strength, Array[@plan.Spot])
  Key(String, Array[@plan.Spot])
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
/// What is to be held. A row that several places ask for is taken once, as strongly as the
/// strongest of them asks; which place asks for what is kept, so that one can be left out.
pub struct Wanted {
  priv rows : Map[@plan.RowKey, Map[@plan.Spot, @plan.Strength]]
  priv keys : Map[String, Map[@plan.Spot, Unit]]
  priv firsts : Map[String, Map[@plan.Spot, Unit]]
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
  spot : @plan.Spot,
) -> Unit {
  let spots = self.rows.get_or_init(row, () => Map([]))
  spots[spot] = match spots.get(spot) {
    Some(before) => before.stronger(strength)
    None => strength
  }
}

///|
/// `name` as `@names.key_lock` gives it.
pub fn Wanted::key(self : Wanted, name : String, spot : @plan.Spot) -> Unit {
  self.keys.get_or_init(name, () => Map([]))[spot] = ()
}

///|
/// A key that is locked before everything else, the doors too: that of the same thing asked twice.
/// Whether it was done already is known before any row is.
pub fn Wanted::first(self : Wanted, name : String, spot : @plan.Spot) -> Unit {
  self.firsts.get_or_init(name, () => Map([]))[spot] = ()
}

///|
/// Everything the other wants as well.
pub fn Wanted::also(self : Wanted, other : Wanted) -> Unit {
  for row, spots in other.rows {
    for spot, strength in spots {
      self.row(row, strength, spot)
    }
  }
  for name, spots in other.keys {
    for spot, _ in spots {
      self.key(name, spot)
    }
  }
  for name, spots in other.firsts {
    for spot, _ in spots {
      self.first(name, spot)
    }
  }
}

///|
/// Grows with every row, every key and every greater strength, whoever asks for them.
pub fn Wanted::weight(self : Wanted) -> Int32 {
  let mut out = self.keys.length() + self.firsts.length()
  for _, spots in self.rows {
    let mut most : @plan.Strength = KeyShare
    for _, strength in spots {
      most = most.stronger(strength)
    }
    out += match most {
      KeyShare => 1
      Share => 2
      Change => 3
      Strong => 4
    }
  }
  out
}
