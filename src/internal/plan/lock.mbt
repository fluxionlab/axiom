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
  /// What a decision reads: one row, or one of a set.
  Read
  ReadOf
  ReadAnchor
  ReadEnter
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
  /// It has a timer that goes by a row above, and that one is written: once it has nothing to wait for it forgets
  /// that the timer has gone off.
  Waits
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
  /// Found by a key of the entity, of which each column has what the rows had by another line have in one of
  /// theirs: that one first, then the column of the key.
  KeyedAs(line~ : Int32, key~ : Int32, Array[(String, String)])
  /// Along a reference of the rows had by another line.
  Along(line~ : Int32, Hop)
  /// Along a reference of all the rows that the rows of that line were chosen from by a condition: whoever
  /// writes the row it leads to may bring one in that was left out, and does not come by the anchor of the set.
  Through(line~ : Int32, Hop)
  /// All that point with this column at the rows had by another line.
  Within(line~ : Int32, String)
  /// What was received and is being done: a row of the kernel's own table, not of an entity.
  Received
  /// The rows the decision asks for by the read with this number, and for a set its anchor.
  Read(Int32)
  ReadAnchor(Int32)
  /// What the item with this name has to go with or to be tied to by a row that is found by neither its
  /// id nor a reference: the rows of this entity that `whose` has told the answer hangs on.
  Tied(String)
  /// The rows of the node themselves.
  Row(node~ : Int32)
  /// The rows the rule with this name is about when a row of the node causes it: found as its
  /// `HostPlan` says, only those of a sweep that its filter lets through.
  Hosts(node~ : Int32, rule~ : String)
}

///|
/// When the ids can be known.
#derive(Eq, Debug)
pub(all) enum When {
  /// Before anything is locked, in this round of reading: everything that is asked in one round
  /// hangs only on what the rounds before have brought.
  Round(Int32)
  /// Before anything is locked too, but only known once the decision has been tried. Where it is not
  /// tried, or asks for others when it is run for good, the dispatch begins again knowing them.
  Rehearsed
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
#derive(Eq, Hash, Debug)
pub(all) enum KeyWhy {
  /// A row comes to have it: born, changed, or come into the states in which it holds.
  Gained
  /// A row gives it up: removed, along with another too, changed, erased, or out of those states.
  GivenUp
  /// A row is looked for by it, be it to say that there is none.
  LookedFor
  /// A row counts for the one that has it: born, changed, gone, or come from another. Whether there is one or not,
  /// nobody makes it, takes it away or counts for it meanwhile.
  Counted
  /// The same thing asked again by the same caller, and the same report from outside.
  Once
  Reported
}

///|
#derive(Eq, Debug)
pub(all) enum KeyedPlan {
  /// The key at this place in the keys of the entity.
  Of(entity~ : String, key~ : Int32, Array[CellPlan])
  /// The same, told from the rows had by a line: see `Reach::KeyedAs`.
  As(entity~ : String, key~ : Int32, line~ : Int32, Array[(String, String)])
  /// The key of `OncePlan`.
  Once
}

///|
/// One key that is locked.
#derive(Eq, Debug)
pub(all) struct KeyLockPlan {
  key : KeyedPlan
  why : KeyWhy
  node : Int32
  when : When
  /// The declaration it comes from.
  at : String
}

///|
/// One place in the list of what is held. A test takes it away and has to turn red; an error of a
/// lock names it.
#derive(Eq, Hash, Debug)
pub(all) enum Spot {
  /// The place in `RootPlan::rows`.
  Row(RootKey, Int32)
  /// The place in `RootPlan::keys`.
  Key(RootKey, Int32)
  /// The doors before the rows of this entity.
  Doors(String)
  /// No place in either: what had to be held was not foreseen, and was found out only when somebody went
  /// by it.
  NotForeseen
  /// Those among whom the rows of this entity do not overlap: the place in `LimitsPlan::aparts`.
  Apart(String, Int32)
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
/// go by this one tree; the parent comes before the child. Whether two nodes are one event is told
/// by `from`, `entity` and `happens` together, and never by the entity, the state or a name alone:
/// one branch can bring a new row into a state and move its own row into the same one.
#derive(Eq, Debug)
pub(all) struct NodePlan {
  entity : String
  happens : HappensPlan
  /// None for the root.
  from : FromPlan?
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
  /// The opposite of what was answered before. Every process has both, be it for the row alone.
  TurnedCompleted(String)
  TurnedFailed(String)
  /// All attempts are used up, and nothing is known of it: the row goes to `ProcessPlan::unknown`.
  Unknown(String)
  /// The answer has no rules left that could be done.
  Nowhere(String)
  Due(String)
  /// Rows a test puts there. It has no `RootPlan`.
  Seed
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

///|
/// The places at which rows are held for this reason, over all the roots.
pub fn Program::rows_for(self : Program, why : Why) -> Array[Spot] {
  let out : Array[Spot] = []
  for root in self.roots {
    for i, line in root.rows {
      if line.why == why {
        out.push(Row(root.root, i))
      }
    }
  }
  out
}

///|
pub fn Program::keys_for(self : Program, why : KeyWhy) -> Array[Spot] {
  let out : Array[Spot] = []
  for root in self.roots {
    for i, line in root.keys {
      if line.why == why {
        out.push(Key(root.root, i))
      }
    }
  }
  out
}

///|
/// The node on whose rows this line hangs, be it by way of other lines. None where it hangs on what
/// the decision asks for, or on what `whose` finds.
pub fn node_of(rows : Array[LockPlan], line : Int32) -> Int32? {
  match rows[line].reach {
    Layer(_) | Item(_) | Cause | Received => Some(0)
    Told(node~, _)
    | Keyed(node~, key=_, _)
    | Row(node~)
    | Hosts(node~, rule=_) => Some(node)
    Along(line~, _)
    | Through(line~, _)
    | Within(line~, _)
    | KeyedAs(line~, key=_, _) => node_of(rows, line)
    Read(_) | ReadAnchor(_) | Tied(_) => None
  }
}
