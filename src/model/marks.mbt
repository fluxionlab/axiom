// The third parameter of `Field[E, T, K]` says how the column gets its value. What may be done with
// a column follows from it, and the compiler refuses the rest.

///|
/// `col`: given at birth, never changed.
#warnings("-unused_field")
pub struct Fixed {
  priv unit : Unit
}

///|
/// `refers`: points at a row of another entity. Given at birth, never changed, so it can be walked.
#warnings("-unused_field")
pub struct Link {
  priv unit : Unit
}

///|
/// `mutable`: given at birth, changed by rules.
#warnings("-unused_field")
pub struct Mutable {
  priv unit : Unit
}

///|
/// `kept`: born with the value its declaration says, changed by rules.
#warnings("-unused_field")
pub struct Kept {
  priv unit : Unit
}

///|
/// `state`: born in one of the states named for it, then moved along the graph of states by rules.
#warnings("-unused_field")
pub struct Staged {
  priv unit : Unit
}

///|
/// `caller`, `sequence`: written by the kernel at birth. No one gives it, no one changes it.
#warnings("-unused_field")
pub struct Stamped {
  priv unit : Unit
}

///|
/// Computed by the kernel from other rows.
#warnings("-unused_field")
pub struct Derived {
  priv unit : Unit
}

///|
/// Reached along references none of which can change. `L` is the mark of the last column.
#warnings("-unused_field")
pub struct Walked[L] {
  priv unit : Unit
}

///|
/// Reached along a reference that can change: it tells what the reference points at now. A read asks it as it is.
/// A rule goes by a column that is looked up along it, which stands among those of its row where it can be seen.
#warnings("-unused_field")
pub struct WalkedNow {
  priv unit : Unit
}

///|
/// A reference that may be absent, taken only where it is there. It ties a row to another or groups
/// rows; it has no value to be read. `K` is the mark of the reference itself.
#warnings("-unused_field")
pub struct Present[K] {
  priv unit : Unit
}

///|
/// A reference that can change, taken where it is there. It tells to which row one is counted now, and nothing else:
/// neither whose the row is nor through which rows a rule goes.
#warnings("-unused_field")
pub struct Pointed {
  priv unit : Unit
}

///|
/// Columns that have to be the same as those of a key of another row. It tells to which row one is counted, and
/// nothing else.
#warnings("-unused_field")
pub struct Alike {
  priv pairs : Array[(String, String)]
}

///|
/// A reference written once: empty until it is filled in, and never changed after that. Only
/// `shared_with` takes it.
#warnings("-unused_field")
pub struct Once {
  priv unit : Unit
}

///|
/// An item of a payload or of a record.
#warnings("-unused_field")
pub struct Told {
  priv unit : Unit
}

///|
/// The id of a row named by a payload, with the answer where there is none: from it one can walk on.
#warnings("-unused_field")
pub struct Found {
  priv unit : Unit
}

///|
/// The id of a row named by a payload, with the way it was found to belong to the caller.
#warnings("-unused_field")
pub struct Way[P] {
  priv options : Array[P]
}

///|
/// Can be walked with `then`: it is there from birth and never points elsewhere.
pub trait Anchor {}

///|
pub impl Anchor for Link

///|
pub impl Anchor for Stamped

///|
pub impl Anchor for Found

///|
pub impl[L : Anchor] Anchor for Walked[L]

///|
/// Says whose a row is, for `held_by`.
pub trait Ties {}

///|
pub impl Ties for Link

///|
pub impl Ties for Stamped

///|
pub impl[L : Anchor] Ties for Walked[L]

///|
pub impl[K] Ties for Present[K]

///|
/// Says whose an item of a payload is, for `held_by` there: an item that names him, or a row he is told
/// from.
pub trait NamesHim {}

///|
pub impl NamesHim for Told

///|
pub impl NamesHim for Found

///|
pub impl[L : Anchor] NamesHim for Walked[L]

///|
/// Says who else may see a value, for `shared_with`.
pub trait Shares {}

///|
pub impl Shares for Link

///|
pub impl Shares for Stamped

///|
pub impl[L : Anchor] Shares for Walked[L]

///|
pub impl[K] Shares for Present[K]

///|
pub impl Shares for Once

///|
/// Groups the rows of an entity: a reference of the row itself, not one reached from it.
pub trait Groups {}

///|
pub impl Groups for Link

///|
pub impl Groups for Stamped

///|
pub impl[K : Groups] Groups for Present[K]

///|
/// Tells to which row one is counted, for what is computed of many rows: whatever groups them, or where they point
/// now.
pub trait Belongs {
  fn alike(Self) -> Array[(String, String)] = _
}

///|
impl Belongs with fn alike(_) {
  []
}

///|
pub impl Belongs for Link

///|
pub impl Belongs for Stamped

///|
pub impl[K : Groups] Belongs for Present[K]

///|
pub impl Belongs for Pointed

///|
pub impl Belongs for Alike with fn alike(self) {
  self.pairs
}

///|
/// Is there from birth and never becomes another, and is given to the row itself.
pub trait Lasting {}

///|
pub impl Lasting for Fixed

///|
pub impl Lasting for Link

///|
pub impl Lasting for Stamped

///|
/// A column of a row further up, for `lookup`.
pub trait FurtherUp {}

///|
pub impl[L] FurtherUp for Walked[L]

///|
pub impl FurtherUp for WalkedNow

///|
/// Says as whom a row acts, for `acting`: a reference of the row itself that is always there.
pub trait Behind {}

///|
pub impl Behind for Link

///|
pub impl Behind for Stamped

///|
/// Given by whoever makes the row.
pub trait AtBirth {}

///|
pub impl AtBirth for Fixed

///|
pub impl AtBirth for Link

///|
pub impl AtBirth for Mutable

///|
pub impl AtBirth for Told

///|
pub impl[P] AtBirth for Way[P]

///|
pub impl AtBirth for Given

///|
pub impl AtBirth for Found

///|
/// A column of the row itself, not one reached from it.
pub trait Own {}

///|
pub impl Own for Fixed

///|
pub impl Own for Link

///|
pub impl Own for Mutable

///|
pub impl Own for Kept

///|
pub impl Own for Staged

///|
pub impl Own for Stamped

///|
pub impl Own for Derived

///|
pub impl Own for Told

///|
pub impl[P] Own for Way[P]

///|
pub impl Own for Found

///|
/// Kept in the row as it was written, not computed. Filters over many rows ask only these.
pub trait Stored {}

///|
pub impl Stored for Fixed

///|
pub impl Stored for Link

///|
pub impl Stored for Mutable

///|
pub impl Stored for Kept

///|
pub impl Stored for Staged

///|
pub impl Stored for Stamped

///|
/// Can be read under a lock and stays what it was read to be until the end of the transaction.
pub trait InRule {}

///|
pub impl InRule for Fixed

///|
pub impl InRule for Link

///|
pub impl InRule for Mutable

///|
pub impl InRule for Kept

///|
pub impl InRule for Staged

///|
pub impl InRule for Stamped

///|
pub impl InRule for Derived

///|
pub impl InRule for Told

///|
pub impl[P] InRule for Way[P]

///|
pub impl InRule for Found

///|
pub impl[L : InRule] InRule for Walked[L]

///|
/// Can be asked of the row that caused a rule.
pub trait InEvent {}

///|
pub impl InEvent for Fixed

///|
pub impl InEvent for Link

///|
pub impl InEvent for Mutable

///|
pub impl InEvent for Kept

///|
pub impl InEvent for Staged

///|
pub impl InEvent for Stamped

///|
pub impl InEvent for Told

///|
pub impl[P] InEvent for Way[P]

///|
pub impl InEvent for Found

///|
pub impl[L : Stored] InEvent for Walked[L]

///|
/// Has a value a policy or a query can read.
pub trait Readable {}

///|
pub impl Readable for Fixed

///|
pub impl Readable for Link

///|
pub impl Readable for Mutable

///|
pub impl Readable for Kept

///|
pub impl Readable for Staged

///|
pub impl Readable for Stamped

///|
pub impl Readable for Derived

///|
pub impl Readable for Told

///|
pub impl[P] Readable for Way[P]

///|
pub impl Readable for Found

///|
pub impl[L : InRule] Readable for Walked[L]

///|
pub impl Readable for WalkedNow

///|
/// An item of a payload.
pub trait InPayload {}

///|
pub impl InPayload for Told

///|
pub impl[P] InPayload for Way[P]

///|
pub impl InPayload for Found

///|
/// Changed by rules.
pub trait Settable {}

///|
pub impl Settable for Mutable

///|
pub impl Settable for Kept
