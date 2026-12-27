// The rows of the table are the kinds of thing a declaration can hang on a row, the columns are the ways in which
// rows change that have been known to go wrong. Every cell is one declaration, which is opened, and one dispatch. What
// each kind has to come to is worked out here over the rows as they are stored, and not asked of the engine.

///|
/// A row counts while it is `Open` or `Held`.
enum Phase {
  Open
  Held
  Shut
}

///|
impl @m.Choice for Phase with fn text(self) {
  match self {
    Open => "open"
    Held => "held"
    Shut => "shut"
  }
}

///|
impl @m.State for Phase with fn next(self) {
  match self {
    Shut => [Open]
    Open => [Held, Shut]
    Held => [Shut]
  }
}

///|
let not_found : @m.Refusal = @m.refusal("not_found")

///|
/// Not from where it is: no example is to come to this one.
let not_from_there : @m.Refusal = @m.refusal("not_from_there")

///|
/// What every rule that keeps something from being stored refuses with.
let kept_out : @m.Refusal = @m.refusal("kept_out")

///|
/// What a yard has asked for elsewhere, or its bell for.
enum Call {
  Quiet
  Asked
  Over
}

///|
impl @m.Choice for Call with fn text(self) {
  match self {
    Quiet => "quiet"
    Asked => "asked"
    Over => "over"
  }
}

///|
impl @m.State for Call with fn next(self) {
  match self {
    Quiet => [Asked, Over]
    Asked => [Over]
    Over => []
  }
}

///|
struct Yard {
  closed : @m.Field[Yard, Bool, @m.Mutable]
  bell : @m.Field[Yard, @m.Time, @m.Mutable]
  call : @m.Field[Yard, Call, @m.Staged]
}

///|
let yard_pen : @m.Pen[Yard] = @m.pen(@m.name("Yard"), c => {
  closed: c.mutable("closed", @m.bool),
  bell: c.mutable("bell", @m.time),
  call: c.state("call", all=[Quiet, Asked, Over], born=[Quiet]),
})

///|
let yard : @m.Entity[Yard] = yard_pen.entity()

///|
enum Stand {
  Here
  Gone
}

///|
impl @m.Choice for Stand with fn text(self) {
  match self {
    Here => "here"
    Gone => "gone"
  }
}

///|
impl @m.State for Stand with fn next(self) {
  match self {
    Here => [Gone]
    Gone => []
  }
}

///|
struct Keeper {
  yard : @m.Field[Keeper, @m.Id[Yard], @m.Link]
  faults : @m.Field[Keeper, Int64, @m.Mutable]
  stand : @m.Field[Keeper, Stand, @m.Staged]
}

///|
let keeper_pen : @m.Pen[Keeper] = @m.pen(@m.name("Keeper"), c => {
  yard: c.refers("yard_id", yard.name),
  faults: c.mutable("faults", @m.int),
  stand: c.state("stand", all=[Here, Gone], born=[Here]),
})

///|
let keeper : @m.Entity[Keeper] = keeper_pen.entity()

///|
/// The same, where something personal is held by him.
let known_keeper_pen : @m.Pen[Keeper] = @m.pen(@m.name("Keeper"), c => {
  yard: c.refers("yard_id", yard.name),
  faults: c.mutable("faults", @m.int),
  stand: c.erases(c.state("stand", all=[Here, Gone], born=[Here]), on=[Gone]),
})

///|
let known_keeper : @m.Entity[Keeper] = known_keeper_pen.entity()

///|
/// He counts as long as he has fewer than three faults.
let keepers : @m.Who[Keeper] = @m.callers("keeper", of=keeper, live=me => {
  [(me[keeper.f.faults].less(@m.lit(3L)), kept_out)]
})

///|
struct Tray {
  yard : @m.Field[Tray, @m.Id[Yard], @m.Link]
  level : @m.Field[Tray, Int64, @m.Mutable]
}

///|
let tray_pen : @m.Pen[Tray] = @m.pen(@m.name("Tray"), c => {
  yard: c.refers("yard_id", yard.name),
  level: c.mutable("level", @m.int),
})

///|
let tray : @m.Entity[Tray] = tray_pen.entity()

///|
/// `value` is there only for a kind that computes one.
struct Shelf {
  yard : @m.Field[Shelf, @m.Id[Yard], @m.Link]
  nr : @m.Field[Shelf, Int64, @m.Fixed]
  tray : @m.Field[Shelf, @m.Id[Tray], @m.Link]
  /// On which those stand that come in.
  spare : @m.Field[Shelf, @m.Id[Tray], @m.Link]
  keeper : @m.Field[Shelf, @m.Id[Keeper], @m.Link]
  many : @m.Field[Shelf, Int64, @m.Derived]?
  one : @m.Field[Shelf, Int64?, @m.Derived]?
}

///|
/// Boxes stand on a shelf, or on none. `tag` tells each apart from every other, for ever; `role` is what the box is
/// there for, the same on every shelf.
struct Box {
  yard : @m.Field[Box, @m.Id[Yard], @m.Link]
  shelf : @m.Field[Box, @m.Id[Shelf]?, @m.Link]
  tray : @m.Field[Box, @m.Id[Tray], @m.Link]
  keeper : @m.Field[Box, @m.Id[Keeper], @m.Link]
  under : @m.Field[Box, @m.Id[Box]?, @m.Link]
  beside : @m.Field[Box, @m.Id[Box]?, @m.Link]
  tag : @m.Field[Box, Int64, @m.Fixed]
  role : @m.Field[Box, Int64, @m.Fixed]
  k : @m.Field[Box, Int64, @m.Mutable]
  n : @m.Field[Box, Int64, @m.Mutable]
  state : @m.Field[Box, Phase, @m.Staged]
  word : @m.Field[Box, @m.Personal[String], @m.Mutable]?
  due : @m.Field[Box, @m.Time, @m.Mutable]?
  begins : @m.Field[Box, @m.Time, @m.Mutable]?
  ends : @m.Field[Box, @m.Time, @m.Mutable]?
  seen : @m.Field[Box, Int64, @m.Derived]?
  nr : @m.Field[Box, Int64, @m.Stamped]?
  sides : (
    @m.OneOf[Box],
    @m.Field[Box, @m.Id[Yard]?, @m.Picked],
    @m.Field[Box, @m.Id[Tray]?, @m.Picked],
  )?
}

///|
/// What somebody or something has done about a box, told by the tag of the box. It stays when the box goes.
struct Note {
  yard : @m.Field[Note, @m.Id[Yard], @m.Link]
  of : @m.Field[Note, Int64, @m.Fixed]
  says : @m.Field[Note, Int64, @m.Fixed]
}

///|
let note_pen : @m.Pen[Note] = @m.pen(@m.name("Note"), c => {
  yard: c.refers("yard_id", yard.name),
  of: c.col("of", @m.int),
  says: c.col("says", @m.int),
})

///|
let note : @m.Entity[Note] = note_pen.entity()

///|
/// It goes along with its box.
struct Label {
  box : @m.Field[Label, @m.Id[Box], @m.Link]
  of : @m.Field[Label, Int64, @m.Fixed]
}

///|
/// There is one for all boxes of a shelf that count and have the same number, as long as there is one of them.
struct Place {
  shelf : @m.Field[Place, @m.Id[Shelf], @m.Link]
  k : @m.Field[Place, Int64, @m.Fixed]
  boxes : @m.Field[Place, Int64, @m.Derived]
  /// What these come to together.
  worth : @m.Field[Place, Int64, @m.Derived]
  /// Of others, which may be there before it: marks with this number, and boxes that are worth as much as the number is.
  marks : @m.Field[Place, Int64, @m.Derived]
  as_much : @m.Field[Place, Int64, @m.Derived]
}

///|
/// It goes by itself, whether there is such a place or not.
struct Mark {
  shelf : @m.Field[Mark, @m.Id[Shelf], @m.Link]
  k : @m.Field[Mark, Int64, @m.Fixed]
}

///|
/// Boxes with these two numbers, and those with the two the other way round.
struct Pair {
  shelf : @m.Field[Pair, @m.Id[Shelf], @m.Link]
  a : @m.Field[Pair, Int64, @m.Fixed]
  b : @m.Field[Pair, Int64, @m.Fixed]
  alike_ : @m.Field[Pair, Int64, @m.Derived]
  turned : @m.Field[Pair, Int64, @m.Derived]
}

///|
/// What tells that a box counts.
#derive(Eq, @debug.Debug)
priv enum Tells {
  /// Its own state, written out.
  State
  /// The same, asked as whether the very box still counts as somebody.
  Itself
  /// A column of the row above.
  Above
  /// Whether somebody else still counts.
  Who
  /// What is somebody's, and gone when he is erased.
  Word
}

///|
/// How the rows change. Everything here is done to every shelf of the yard by one dispatch.
#derive(Eq, @debug.Debug)
priv enum Way {
  /// The columns it is told by change, and it still counts.
  Stays
  Starts
  Stops
  /// Those with no shelf change, and one more is born with none.
  NoKey
  /// All of a shelf go one further, so that two have the same key for a while.
  SameKey
  /// The last one stops counting, and a new one is born with its key.
  NewForOld
  /// The same, where the last one is removed.
  NewForRemoved
  Removed
  /// The shelf is born in this very dispatch, one box with it and one by a rule.
  BornWith
  /// One rule writes a number and the state at once.
  BothStay
  BothStart
  /// The number is written by one rule and the state by the next.
  OneThenOther
  /// One rule that writes the number the first time and the state the second, by what it finds.
  SecondArm
  /// The one whose it is was erased before, in the same dispatch, or is erased afterwards.
  ErasedBefore
  ErasedWithin
  ErasedAfter
  /// The boxes of a shelf are gone through in order, and the first takes the second along.
  Nested
  /// The one that goes takes another along by two ways.
  TwoWays
  /// One rule changes what another one reads: changed first, and read first.
  ChangedThenRead
  ReadThenChanged
  /// It is not asked for, but a timer of the yard brings all of it about at once: one comes, one goes, one is born.
  WhenDue
  /// The same, with the answer of another system.
  WhenAnswered
  /// One box of each shelf enters a state, and each of them has rules that go through the boxes under it and bear one.
  EachCauses
  /// Two boxes of each shelf enter a state, and for both a rule finds the same new one by its key, or makes it.
  EachMakes
  /// The same, where the application itself judges whether anything is to be done to it.
  EachAsks
  /// The same, where two rules do so for each of the two, one after the other.
  EachTwice
  /// The first of the two takes away the one there was with that key, and the second makes another with it.
  EachAnew
  /// One single box goes, and takes one along from every shelf.
  TakesAll
}

///|
#derive(Eq, @debug.Debug)
priv enum Kind {
  Count
  Sum
  Latest
  Earliest
  Lookup
  /// Rows that are there as long as others are, and what is kept on them of others that may have come first.
  Stands
  /// Two counts by the same two columns, one of them the other way round.
  Turned
  Key
  /// The last rule finds the row with a key, or makes one.
  Finds
  Gate
  Check
  Apart
  OneOf
  OnRemove
  Sequence
  /// A decision has gone by all boxes that count.
  All
  /// A decision has gone by single boxes.
  One
  /// A set that was gone through and closed after.
  Closed
  /// A rule goes through all that count, when the others are done.
  Sweep
  Enters
  Born
  Timer
  Process
  Query
}

///|
priv struct Cell {
  kind : Kind
  tells : Tells
  way : Way
  /// What comes in is what the kind has to keep out.
  bad : Bool
  /// All shelves go by the same tray and the same keeper, so that one that changes is told of every box there is.
  one : Bool
  /// There is one shelf, and what there is more of is the boxes on it, with all that is below them.
  deep : Bool
}

///|
impl Show for Cell with fn output(self, logger) {
  logger.write_string(
    "\{@debug.to_string(self.kind)} x \{@debug.to_string(self.way)} by \{@debug.to_string(self.tells)}\{if self.one { " of one" } else { "" }}\{if self.deep { " on one shelf" } else { "" }}\{if self.bad { ", kept out" } else { "" }}",
  )
}
