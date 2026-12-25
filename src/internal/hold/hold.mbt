///|
/// What one transaction holds. It has no public way to add to it but `take`, and it begins empty.
pub struct Held {
  priv tx : &@driver.TransactionConn
  priv rows : Map[@plan.RowKey, @plan.Strength]
  priv keys : Map[String, Unit]
  /// In the order they were taken.
  priv taken : Array[Taken]
}

///|
pub fn Held::none(tx : &@driver.TransactionConn) -> Held {
  { tx, rows: Map([]), keys: Map([]), taken: [], }
}

///|
pub fn Held::row(self : Held, row : @plan.RowKey) -> @plan.Strength? {
  self.rows.get(row)
}

///|
/// `name` as `@names.key_lock` gives it.
pub fn Held::key(self : Held, name : String) -> Bool {
  self.keys.contains(name)
}

///|
/// The transaction the locks were taken in. `land` writes through this one and no other.
pub fn Held::tx(self : Held) -> &@driver.TransactionConn {
  self.tx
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
/// What is to be held. A row that several places ask for is taken once, as strongly as the
/// strongest of them asks; which place asks for what is kept, so that one can be left out.
pub struct Wanted {
  priv rows : Map[@plan.RowKey, Array[(@plan.Strength, @plan.Spot)]]
  priv keys : Map[String, Array[@plan.Spot]]
}

///|
pub fn Wanted::new() -> Wanted {
  { rows: Map([]), keys: Map([]), }
}

///|
pub fn Wanted::row(
  self : Wanted,
  row : @plan.RowKey,
  strength : @plan.Strength,
  spot : @plan.Spot,
) -> Unit {
  abort("not written yet")
}

///|
pub fn Wanted::key(self : Wanted, name : String, spot : @plan.Spot) -> Unit {
  abort("not written yet")
}

///|
/// What an attempt that came to nothing already knew it needs. The next one takes all of it at the
/// start. It outlives the transaction, and it is no statement about what is held.
pub fn Held::known(self : Held) -> Wanted {
  abort("not written yet")
}

///|
/// Takes what is wanted and not held yet: the doors, then the keys, then the rows, each in its one
/// order. A row that is not there is not held; the caller sees that when it reads again.
///
/// What comes after the last of those held is waited for. What comes before it is tried once
/// without waiting; not got, it raises `Again`, and `wanted` is by then part of what `known` gives.
///
/// On SQLite the transaction holds the whole database from its first statement: nothing is locked
/// here, only whether the rows are there is asked. It is written down all the same, as strongly as
/// it was wanted, so that a lock missing from the plan is found on both databases.
pub async fn take(
  env : @run.Env,
  held : Held,
  wanted : Wanted,
) -> Unit raise @run.Stop {
  raise Broken("not written yet")
}
