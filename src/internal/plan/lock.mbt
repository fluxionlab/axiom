///|
/// How strongly a row is held, the weakest first. On PostgreSQL `FOR KEY SHARE`, `FOR SHARE`,
/// `FOR NO KEY UPDATE`, `FOR UPDATE`.
#derive(Eq, Hash, Debug)
pub(all) enum Strength {
  KeyShare
  Share
  Change
  Strong
}

///|
fn Strength::rank(self : Strength) -> Int32 {
  match self {
    KeyShare => 0
    Share => 1
    Change => 2
    Strong => 3
  }
}

///|
/// The needs of one row are met by the strongest of them, taken at once.
pub fn Strength::stronger(self : Strength, other : Strength) -> Strength {
  if self.rank() < other.rank() {
    other
  } else {
    self
  }
}

///|
pub fn Strength::at_least(self : Strength, other : Strength) -> Bool {
  self.rank() >= other.rank()
}

///|
/// Why a row is held. Each is one line of the table of locks; a test takes one away by it and has
/// to turn red.
#derive(Eq, Hash, Debug)
pub(all) enum Why {
  /// The row of the caller, of every layer.
  Caller
  /// The rows walked to when it is asked whether he still counts.
  CallerUp
  /// A payload names it, and whose it is hangs on it; the rows walked to for that.
  Mine
  MineUp
  /// It was asked that there is no such row: the anchor of those that could be.
  NoneAnchor
  /// A row comes into, leaves or changes within such a set.
  NoneEnter
  GoesWith
  GoesWithOther
  WhoKnows
  Seen
  /// Only whether it is there.
  Present
  Needs
  NeedsUp
  /// The row a rule is about, to change it or only to ask.
  Host
  HostAsked
  /// Found by a key of which a column can change.
  FoundByKey
  /// Walked to by a condition, a value or a filter.
  Up
  /// The anchor of a sweep, and a row that comes into what is swept.
  Sweep
  SweepEnter
  /// What a decision reads.
  Read
  ReadAnchor
  ReadEnter
  Rewrite
  /// The row a total is kept in, and those above whose totals hang on that one.
  Total
  TotalUp
  GateBirth
  GateMove
  /// The row above, of which a limit asks a column.
  LimitUp
  /// The parent within which numbers are counted.
  Numbered
  /// A new reference points at it, and somebody may take the strongest lock on it.
  PointedAt
  /// Personal data of his is written.
  Owner
  /// Whom it erases, and the rows with something of his.
  Erased
  ErasedOf
  /// Removed; removed along with it; another parent of one that is.
  Removed
  RemovedToo
  RemovedParent
  /// What a row points at that gives up its key to another of the same dispatch.
  GivesUpKey
  /// The row handed back because its key was there already.
  Again
  /// The row an answer is about, with rules for it and with none.
  Answered
  AnsweredLate
  Due
  DueUp
  /// Walked to by what is sent to the other side.
  SentUp
  /// What was received and is being done.
  Received
}

///|
/// Where the ids of the rows come from.
#derive(Eq, Debug)
pub(all) enum Reach {
  /// The row of this layer of the caller, 0 being the one who signed in.
  Layer(Int32)
  /// The item of the payload with this name.
  Item(String)
  /// The row the answer or the timer names.
  Cause
  /// The id this comes to, for the row of the node: there it is `Event`.
  Told(node~ : Int32, Ast)
  /// Found by a key of the entity, the cells told from the row of the node.
  Keyed(node~ : Int32, key~ : Int32, Array[CellPlan])
  /// Along a reference of the rows had by another line.
  Along(line~ : Int32, Hop)
  /// All that point with this column at the rows had by another line.
  Within(line~ : Int32, String)
  /// The rows of the node themselves.
  Row(node~ : Int32)
}

///|
/// When the ids can be known.
#derive(Eq, Debug)
pub(all) enum When {
  /// Before anything is locked, in this round of reading: everything that is asked in one round
  /// hangs only on what the rounds before have brought.
  Round(Int32)
  /// Not until the row of this node is born or found in the course of the dispatch.
  Node(Int32)
}

///|
/// One line of what a dispatch holds.
#derive(Eq, Debug)
pub(all) struct LockPlan {
  entity : String
  reach : Reach
  strength : Strength
  why : Why
  when : When
  /// The declaration it comes from, for the listing and for errors.
  at : String
}

///|
/// One key that is locked: gained, given up, or looked for.
#derive(Eq, Debug)
pub(all) struct KeyLockPlan {
  entity : String
  key : Int32
  cells : Array[CellPlan]
  node : Int32
  when : When
  at : String
}

///|
#derive(Eq, Debug)
pub(all) enum HappensPlan {
  Asked
  Answered
  Due
  Born
  Enters(column~ : String, state~ : String)
  Changed(Array[String])
  Removed
}

///|
/// What can happen in a dispatch, and what brought it about. The checks, the locks and the listing
/// go by this one tree; the parent comes before the child.
#derive(Eq, Debug)
pub(all) struct NodePlan {
  entity : String
  happens : HappensPlan
  /// The node that caused it and the rule that did it; none for the root.
  from : (Int32, String)?
}

///|
/// What a dispatch can start from.
#derive(Eq, Hash, Debug)
pub(all) enum RootKey {
  Asked(String)
  Completed(String)
  Failed(String)
  LateCompleted(String)
  LateFailed(String)
  /// The answer has no rules left that could be done.
  Nowhere(String)
  Due(String)
}

///|
/// Everything one kind of dispatch can do and has to hold.
#derive(Eq, Debug)
pub(all) struct RootPlan {
  root : RootKey
  nodes : Array[NodePlan]
  rows : Array[LockPlan]
  keys : Array[KeyLockPlan]
}

///|
/// Which of the two doors stand before the rows of an entity. A door is only there where one side
/// could be kept waiting for ever.
#derive(Eq, Debug)
pub(all) struct DoorPlan {
  entity : String
  /// Between `KeyShare` and `Strong`.
  key : Bool
  /// Between `Share` and `Change` or `Strong`.
  share : Bool
}
