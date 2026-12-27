// Which cells there are, what is set up for each, and how it is told that what the column is about has come about.

///|
let all_kinds_there_are : Array[Kind] = [
  Count,
  Sum,
  Latest,
  Earliest,
  Lookup,
  Stands,
  Turned,
  Key,
  Finds,
  Gate,
  Check,
  Apart,
  OneOf,
  OnRemove,
  Sequence,
  All,
  One,
  Closed,
  Sweep,
  Enters,
  Born,
  Timer,
  Process,
  Query,
]

///|
/// Each way, by each thing that can be told that way.
let all_columns : Array[(Way, Array[Tells])] = [
  (Stays, [State, Itself, Above, Who]),
  (Starts, [State, Itself, Above, Who, Word]),
  (Stops, [State, Itself, Above, Who, Word]),
  (NoKey, [State]),
  (SameKey, [State]),
  (NewForOld, [State, Itself]),
  (NewForRemoved, [State]),
  (Removed, [State]),
  (BornWith, [State]),
  (BothStay, [State, Itself]),
  (BothStart, [State, Itself]),
  (OneThenOther, [State]),
  (SecondArm, [State]),
  (ErasedBefore, [Word]),
  (ErasedWithin, [Word]),
  (ErasedAfter, [Word]),
  (Nested, [State]),
  (TwoWays, [State]),
  (ChangedThenRead, [State]),
  (ReadThenChanged, [State]),
  (WhenDue, [State]),
  (WhenAnswered, [State]),
  (EachCauses, [State, Itself]),
  (EachMakes, [State]),
  (EachAsks, [State]),
  (EachTwice, [State]),
  (EachAnew, [State]),
  (TakesAll, [State]),
]

///|
/// Why there is nothing to be told of the kind but by its own state: no condition of the application can be written
/// there.
fn Kind::no_condition(self : Kind) -> String? {
  match self {
    Key | Finds | Apart =>
      Some("its type takes states of the row and no condition")
    OneOf | OnRemove | Sequence =>
      Some("it holds of every row, and takes no condition")
    One => Some("the rows are named by their ids")
    Enters | Born | Process =>
      Some("a state or a birth sets it off, and no condition")
    Gate => None
    Count
    | Sum
    | Latest
    | Earliest
    | Lookup
    | Stands
    | Turned
    | Check
    | All
    | Closed
    | Sweep
    | Timer
    | Query => None
  }
}

///|
/// How many of a shelf come to count, or enter a state.
fn Cell::comes_in(self : Cell) -> Bool {
  match self.way {
    Starts
    | NewForOld
    | NewForRemoved
    | BothStart
    | OneThenOther
    | SecondArm
    | NoKey
    | BornWith
    | WhenDue
    | WhenAnswered
    | EachCauses
    | EachMakes
    | EachAsks
    | EachTwice
    | EachAnew => true
    // They are erased only when they have come in.
    ErasedAfter => true
    // What is written of somebody who is gone is gone, and counts for nothing.
    ErasedBefore => false
    // Whoever is erased in the same dispatch is as if erased in one after it: at the door it still counts.
    ErasedWithin => self.kind is Closed
    Stays | Stops | SameKey | Removed | BothStay => false
    Nested | TwoWays | ChangedThenRead | ReadThenChanged | TakesAll => false
  }
}

///|
/// Whether there is a way in which the change breaks what the kind keeps.
fn Cell::breaks(self : Cell) -> Bool {
  match self.kind {
    All | Closed => self.comes_in()
    Key =>
      self.way
      is (Starts
      | SameKey
      | BornWith
      | BothStart
      | OneThenOther
      | SecondArm
      | WhenDue
      | WhenAnswered
      | EachCauses
      | EachMakes
      | EachAsks
      | EachTwice
      | EachAnew)
    Apart =>
      self.way
      is (Starts
      | BornWith
      | BothStart
      | OneThenOther
      | SecondArm
      | WhenDue
      | WhenAnswered
      | EachCauses
      | EachMakes
      | EachAsks
      | EachTwice
      | EachAnew)
    Check =>
      match self.way {
        ErasedBefore | ErasedWithin => true
        ChangedThenRead => true
        // Whoever has the word may have a great number.
        Starts | ErasedAfter => !(self.tells is Word)
        _ => self.comes_in()
      }
    Gate =>
      match self.way {
        ErasedBefore => true
        _ => self.comes_in() && self.tells is (State | Itself)
      }
    Lookup =>
      match self.way {
        ErasedBefore | ErasedWithin | ChangedThenRead | ReadThenChanged => true
        // The new one stands where the one stands that has made it.
        EachMakes | EachAsks | EachTwice | EachAnew => false
        Starts | ErasedAfter => !(self.tells is (Who | Word))
        _ => self.comes_in()
      }
    _ => false
  }
}

///|
/// Whether it can be done without breaking anything: a row that comes into a set that has been gone by, or is closed,
/// cannot.
fn Cell::keeps(self : Cell) -> Bool {
  !(self.kind is (All | Closed) && self.comes_in())
}

///|
priv enum Slot {
  /// It is tried.
  Tried(Cell)
  /// It cannot be written, and why.
  Unwritten(Cell, String)
}

///|
fn all_cells() -> Array[Slot] {
  let out = []
  for kind in all_kinds_there_are {
    for column in all_columns {
      let (way, by) = column
      for tells in by {
        let cell = { kind, tells, way, bad: false, one: false, deep: false, }
        if kind.no_condition() is Some(why) && !(tells is State) {
          out.push(Unwritten(cell, why))
          continue
        }
        if kind is Finds && way is NewForOld {
          out.push(
            Unwritten(
              cell, "a row is found or made by a key that holds in every state, so the old one keeps its place",
            ),
          )
          continue
        }
        if kind is Finds && way is BornWith {
          out.push(
            Unwritten(
              cell, "whoever asks cannot name a shelf that is not there yet",
            ),
          )
          continue
        }
        if kind is All && way is (WhenDue | WhenAnswered) {
          out.push(
            Unwritten(
              cell, "what a decision has gone by holds for its own dispatch, and this is another",
            ),
          )
          continue
        }
        let of_one = tells is (Above | Who | Word) && cell.not_to_open() is None
        for one in (if of_one { [false, true] } else { [false] }) {
          if cell.keeps() {
            out.push(Tried({ ..cell, one, }))
          }
          if cell.breaks() {
            out.push(Tried({ ..cell, bad: true, one, }))
          }
        }
        // On one shelf everything is of one already; and what is not opened is not opened there either.
        if cell.not_to_open() is None {
          let cell = { ..cell, deep: true, }
          if cell.keeps() {
            out.push(Tried(cell))
          }
          if cell.breaks() {
            out.push(Tried({ ..cell, bad: true, }))
          }
        }
      }
    }
  }
  out
}

///|
/// A box as it is stored.
priv struct Seen {
  id : String
  tag : Int64
  role : Int64
  shelf : String?
  k : Int64
  n : Int64
  state : String
  word : @plan.Value?
  level : Int64
  faults : Int64
  nr : Int64?
  sides : Int32
  counts : Bool
}

///|
priv struct Snap {
  boxes : Map[Int64, Seen]
  shelves : Array[@plan.Stored]
  notes : Array[(Int64, Int64)]
  labels : Array[Int64]
  /// Of the kinds that have them.
  places : Array[@plan.Stored]
  marks : Array[@plan.Stored]
  pairs : Array[@plan.Stored]
}

///|
fn int_of(cells : @plan.Cells, name : String) -> Int64 {
  if cells.get(name) is Some(Int(n)) {
    n
  } else {
    abort("\{name} is no number")
  }
}

///|
fn text_of(cells : @plan.Cells, name : String) -> String? {
  if cells.get(name) is Some(Text(s)) {
    Some(s)
  } else {
    None
  }
}

///|
/// What is stored is read over a connection of its own, and whether a box counts is worked out from it here.
async fn Bench::snap(self : Bench) -> Snap {
  let levels = Map([])
  for row in self.rows("Tray") {
    levels[row.key.id] = int_of(row.cells, "level")
  }
  let faults = Map([])
  for row in self.rows("Keeper") {
    faults[row.key.id] = int_of(row.cells, "faults")
  }
  let boxes = Map([])
  for row in self.rows("Box") {
    let c = row.cells
    let level = levels[text_of(c, "tray_id").unwrap()]
    let of_keeper = faults[text_of(c, "keeper_id").unwrap()]
    let state = text_of(c, "state").unwrap()
    let word = c.get("word")
    let one = {
      id: row.key.id,
      tag: int_of(c, "tag"),
      role: int_of(c, "role"),
      shelf: text_of(c, "shelf_id"),
      k: int_of(c, "k"),
      n: int_of(c, "n"),
      state,
      word,
      level,
      faults: of_keeper,
      nr: if c.get("nr") is Some(Int(n)) {
        Some(n)
      } else {
        None
      },
      sides: ["on_yard", "on_tray"]
      .iter()
      .filter(s => text_of(c, s) is Some(_))
      .count(),
      counts: match self.cell.tells {
        State | Itself => state != "shut"
        Above => level >= 1L
        Who => of_keeper < 3L
        Word => word is Some(Text(w)) && w == counts_as
      },
    }
    boxes[one.tag] = one
  }
  {
    boxes,
    shelves: self.rows("Shelf"),
    notes: self
    .rows("Note")
    .map(r => (int_of(r.cells, "says"), int_of(r.cells, "of"))),
    labels: if self.cell.kind is OnRemove {
      self.rows("Label").map(r => int_of(r.cells, "of"))
    } else {
      []
    },
    places: if self.cell.kind is Stands {
      self.rows("Place")
    } else {
      []
    },
    marks: if self.cell.kind is Stands {
      self.rows("Mark")
    } else {
      []
    },
    pairs: if self.cell.kind is Turned {
      self.rows("Pair")
    } else {
      []
    },
  }
}

///|
/// How many boxes of each shelf this has to come about with.
fn Cell::each_shelf(self : Cell) -> Int32 {
  match (self.tells, self.way) {
    (State | Itself, Starts | Stops) => 1
    (_, BothStart | OneThenOther | SecondArm) => 1
    (_, NoKey | TwoWays | WhenDue | WhenAnswered) => 3
    (_, EachMakes | EachAsks | EachTwice | EachAnew | TakesAll) => 1
    // Everything on the shelf goes by the same tray, or by the same keeper.
    (Above | Who, _) => 3
    // What is gone is written over what is gone: only the new box tells that it was done.
    (_, ErasedBefore) => 1
    _ => 2
  }
}

///|
/// How many of those are there once for a shelf, however many boxes are on it: what a rule bears for each shelf.
fn Cell::once_a_shelf(self : Cell) -> Int32 {
  match self.way {
    NoKey | NewForOld | NewForRemoved | BornWith => 1
    ErasedBefore | ErasedWithin | ErasedAfter | WhenDue | WhenAnswered => 1
    Stays | Starts | Stops | SameKey | Removed => 0
    BothStay | BothStart | OneThenOther | SecondArm => 0
    Nested | TwoWays | ChangedThenRead | ReadThenChanged => 0
    EachCauses | EachMakes | EachAsks | EachTwice | EachAnew | TakesAll => 0
  }
}

///|
/// How many boxes this has to come about with, where there is so many times as much.
fn Cell::to_come(self : Cell, many : Int32) -> Int32 {
  if self.deep {
    many * (self.each_shelf() - self.once_a_shelf()) + self.once_a_shelf()
  } else {
    many * self.each_shelf()
  }
}

///|
/// How many more there are than those of each shelf.
fn Cell::beside(self : Cell) -> Int32 {
  if self.way is TakesAll {
    1
  } else {
    0
  }
}

///|
/// Of how many boxes that has come about which the column is about, worked out from what was stored before and is
/// now. A cell in which this is not what it should be has shown nothing.
fn Cell::came_about(self : Cell, before : Snap, after : Snap) -> Int32 {
  let mut out = 0
  let tags = Map([])
  for tag, _ in before.boxes {
    tags[tag] = ()
  }
  for tag, _ in after.boxes {
    tags[tag] = ()
  }
  for tag, _ in tags {
    let so = match (before.boxes.get(tag), after.boxes.get(tag)) {
      (Some(a), Some(b)) =>
        match self.way {
          Stays =>
            a.counts &&
            b.counts &&
            (a.state != b.state || a.level != b.level || a.faults != b.faults)
          Starts => !a.counts && b.counts
          Stops => a.counts && !b.counts
          NoKey => a.shelf is None && a.state != b.state
          SameKey => a.k + 1L == b.k
          NewForOld => a.counts && !b.counts
          BothStay => a.n != b.n && a.state != b.state && a.counts && b.counts
          BothStart | OneThenOther | SecondArm =>
            a.n != b.n && !a.counts && b.counts
          ErasedWithin | ErasedAfter => a.role == 3L && b.word is Some(Gone)
          ChangedThenRead => a.n != b.n && b.n == b.level && a.level != b.level
          ReadThenChanged => a.n != b.n && b.n == a.level && a.level != b.level
          NewForRemoved
          | Removed
          | BornWith
          | Nested
          | TwoWays
          | ErasedBefore
          | EachMakes
          | EachAsks
          | EachTwice
          | TakesAll => false
          EachAnew => a.role == 3L && b.role == 5L
          WhenDue | WhenAnswered => a.counts != b.counts
          EachCauses => !a.counts && b.counts
        }
      (None, Some(b)) =>
        match self.way {
          NoKey => b.shelf is None
          NewForOld
          | NewForRemoved
          | WhenDue
          | WhenAnswered
          | EachCauses
          | EachMakes
          | EachAsks
          | EachTwice
          | EachAnew => b.role == 5L
          BornWith =>
            b.shelf is Some(on) &&
            !before.shelves.iter().any(s => s.key.id == on)
          ErasedBefore | ErasedWithin | ErasedAfter => b.word is Some(Gone)
          _ => false
        }
      (Some(_), None) =>
        self.way is (NewForRemoved | Removed | Nested | TwoWays | TakesAll)
      (None, None) => false
    }
    if so {
      out += 1
    }
  }
  out
}

///|
fn tags_of(boxes : Iter[Seen]) -> Array[Int64] {
  let out = boxes.map(b => b.tag).collect()
  out.sort()
  out
}

///|
fn Snap::who_says(self : Snap, says : Int64) -> Array[Int64] {
  let out = self.notes.iter().filter(n => n.0 == says).map(n => n.1).collect()
  out.sort()
  out
}

///|
/// What is not as it has to be by the rows that are stored now. `sent`: the boxes the other side was told of;
/// `listed`: those the query shows.
fn Cell::wrong(
  self : Cell,
  before : Snap,
  after : Snap,
  sent : Array[Int64],
  listed : Array[Int64],
) -> Array[String] {
  let out = []
  let same = (what : String, kept : String, comes_to : String) => {
    if kept != comes_to {
      out.push("\{what}: there is \{kept}, and it comes to \{comes_to}")
    }
  }
  let show = (all : Array[Int64]) => "[\{all.map(n => "\{n}").join(" ")}]"
  let counted = after.boxes.values().filter(b => b.counts).collect()
  let all = after.boxes.values().collect()
  let small = (b : Seen, number : Int64) => {
    number <= 9L || (if self.tells is Word { b.counts } else { !b.counts })
  }
  match self.kind {
    Count | Sum | Latest | Earliest =>
      for shelf in after.shelves {
        let on = counted.filter(b => b.shelf == Some(shelf.key.id))
        let kept = match
          shelf.cells.get(
            if self.kind is (Count | Sum) {
              "many"
            } else {
              "one"
            },
          ) {
          Some(Int(n)) => "\{n}"
          Some(Null) | None => "none"
          Some(_) => "something else"
        }
        on.sort_by((a, b) => a.k.compare(b.k))
        let comes_to = match self.kind {
          Count => "\{on.length()}"
          Sum => "\{on.iter().fold(init=0L, (s, b) => s + b.n)}"
          Latest => on.last().map(b => "\{b.n}").unwrap_or("none")
          _ => on.get(0).map(b => "\{b.n}").unwrap_or("none")
        }
        same("shelf \{int_of(shelf.cells, "nr")}", kept, comes_to)
      }
    Stands => {
      let come : Map[String, (Int32, Int64)] = Map([])
      for b in counted {
        guard b.shelf is Some(on) else { continue }
        let at = "\{on} \{b.k}"
        let (many, worth) = come.get(at).unwrap_or((0, 0L))
        come[at] = (many + 1, worth + b.n)
      }
      for p in after.places {
        let on = text_of(p.cells, "shelf_id")
        let k = int_of(p.cells, "k")
        let at = "\{on.unwrap_or("none")} \{k}"
        let of = name => int_of(p.cells, name)
        guard come.get(at) is Some((many, worth)) else {
          out.push(
            "a place \{k} stands with \{of("boxes")} boxes, and there is none",
          )
          continue
        }
        come.remove(at)
        let marks = after.marks
          .iter()
          .filter(m => {
            text_of(m.cells, "shelf_id") == on && int_of(m.cells, "k") == k
          })
          .count()
        let as_much = all.iter().filter(b => b.shelf == on && b.n == k).count()
        same(
          "place \{k}",
          "\{of("boxes")} boxes worth \{of("worth")}, \{of("marks")} marks, \{of("as_much")} worth as much",
          "\{many} boxes worth \{worth}, \{marks} marks, \{as_much} worth as much",
        )
      }
      for at, _ in come {
        out.push("no place stands for \{at.split(" ").last().unwrap_or("")}")
      }
      if !(self.way is BornWith) {
        // By then, it was as it is now; or as it was before, where the rest came about only afterwards.
        let then = match self.way {
          WhenDue
          | WhenAnswered
          | EachCauses
          | EachMakes
          | EachAsks
          | EachTwice
          | EachAnew => before
          _ => after
        }
        let first = then.shelves
          .iter()
          .find_first(s => int_of(s.cells, "nr") == 1L)
          .map(s => s.key.id)
        let there = then.boxes
          .values()
          .any(b => {
            b.shelf == first &&
            b.k == 1L &&
            (match (self.tells, self.way) {
              // While the rules are done a word is what was given.
              (Word, ErasedWithin | ErasedAfter) => true
              _ => b.counts
            })
          })
        same(
          "the place with the first number was found",
          "\{after.who_says(was_found).length()}",
          if there {
            "1"
          } else {
            "0"
          },
        )
      }
    }
    Turned =>
      for p in after.pairs {
        let on = text_of(p.cells, "shelf_id")
        let of = name => int_of(p.cells, name)
        let (a, b) = (of("a"), of("b"))
        let has = (k, n) => {
          counted
          .iter()
          .filter(x => x.shelf == on && x.k == k && x.n == n)
          .count()
        }
        same(
          "pair \{a} and \{b}",
          "\{of("alike")} alike, \{of("turned")} turned",
          "\{has(a, b)} alike, \{has(b, a)} turned",
        )
      }
    Lookup =>
      for b in all {
        if !small(b, b.level) {
          out.push("box \{b.tag} is stored with a level of \{b.level}")
        }
      }
    Check =>
      for b in all {
        if !small(b, b.n) {
          out.push("box \{b.tag} is stored with \{b.n}")
        }
      }
    Gate =>
      for b in all {
        let was = before.boxes.get(b.tag).map(a => a.state)
        let small = b.n <= 9L || (self.tells is Word && b.counts)
        if b.state != "shut" && was != Some(b.state) && !small {
          out.push("box \{b.tag} has come to be \{b.state} with \{b.n}")
        }
      }
    Key | Apart => {
      // Two overlap here just where they begin at the same time, and that goes by the role unless it is meant to break.
      let there = Map([])
      for b in counted {
        guard b.shelf is Some(shelf) else { continue }
        let at = if self.kind is Key {
          b.k
        } else {
          self.slot(b.role) + b.tag / next_boxes * next_slots
        }
        let key = "\{shelf} \{at}"
        if there.get(key) is Some(other) {
          out.push("boxes \{other} and \{b.tag} are at the same place")
        }
        there[key] = b.tag
      }
    }
    Finds => {
      // On the first shelf there is one with the first number in the end, and it is the one that was found or made.
      let first = after.shelves
        .iter()
        .find_first(s => int_of(s.cells, "nr") == 1L)
        .map(s => s.key.id)
      same(
        "those that were found by the first number",
        show(after.who_says(was_found)),
        show(tags_of(all.iter().filter(b => b.shelf == first && b.k == 1L))),
      )
      same("how many were found", "\{after.who_says(was_found).length()}", "1")
    }
    Sequence => {
      let there = Map([])
      for b in all {
        let key = "\{b.shelf.unwrap_or("none")} \{b.nr.map(n => "\{n}").unwrap_or("none")}"
        if b.shelf is Some(_) && (b.nr is None || there.get(key) is Some(_)) {
          out.push("box \{b.tag} has the number of another, or none: \{key}")
        }
        there[key] = b.tag
      }
    }
    OneOf =>
      for b in all {
        same("box \{b.tag} points at", "\{b.sides}", "1")
      }
    OnRemove => {
      let has = after.labels.copy()
      has.sort()
      same(
        "labels",
        show(has),
        show(
          tags_of(
            all
            .iter()
            .filter(b => {
              before.labels.contains(b.tag) &&
              before.boxes.get(b.tag).map(a => a.id) == Some(b.id)
            }),
          ),
        ),
      )
    }
    All => {
      let seen = after.who_says(1L)
      for b in counted {
        // What the decision hands over itself is no news to it.
        let its_own = self.way is BornWith && b.role == 1L
        if !its_own && !seen.contains(b.tag) {
          out.push("box \{b.tag} counts, and the decision has not seen it")
        }
      }
    }
    One =>
      for b in before.boxes.values() {
        if self.asks_for(b) {
          same(
            "box \{b.tag} as it was seen",
            show(
              after.notes
              .iter()
              .filter(x => x.1 == b.tag && x.0 >= as_seen)
              .map(x => x.0 - as_seen)
              .collect(),
            ),
            show([b.n]),
          )
        }
      }
    Closed => {
      let had = after.who_says(was_closed)
      for b in counted {
        if !had.contains(b.tag) {
          out.push("box \{b.tag} has come in after it was closed")
        }
      }
    }
    Sweep =>
      same(
        "those the last rule went through",
        show(after.who_says(swept)),
        // While the rules are done a word is what was given, whether or not it is kept.
        show(
          tags_of(
            match self.way {
              // Those that were there have lost theirs before.
              ErasedBefore => all.iter().filter(b => b.role is (3L | 5L))
              ErasedWithin | ErasedAfter => all.iter()
              // It is done before a timer, before an answer, and before what those cause that are changed beside it.
              WhenDue
              | WhenAnswered
              | EachCauses
              | EachMakes
              | EachAsks
              | EachTwice
              | EachAnew => before.boxes.values().filter(b => b.counts)
              _ => counted.iter()
            },
          ),
        ),
      )
    Enters =>
      same(
        "those that were seen to be opened",
        show(after.who_says(entered)),
        show(
          tags_of(
            all
            .iter()
            .filter(b => {
              b.state == "open" &&
              before.boxes.get(b.tag).map(a => a.state) != Some("open")
            }),
          ),
        ),
      )
    Born =>
      same(
        "those that were seen to be born",
        show(after.who_says(was_born)),
        show(
          tags_of(
            all
            .iter()
            .filter(b => before.boxes.get(b.tag).map(a => a.id) != Some(b.id)),
          ),
        ),
      )
    Timer =>
      same(
        "those that rang",
        show(after.who_says(rang)),
        show(tags_of(counted.iter())),
      )
    Process =>
      same(
        "those the other side was told of",
        show(sent),
        show(
          tags_of(
            counted
            .iter()
            .filter(b => {
              // It is sent for once, when it comes in from where nothing was asked.
              before.boxes.get(b.tag).map(a => a.state) != Some(b.state)
            }),
          ),
        ),
      )
    Query =>
      same("those that are shown", show(listed), show(tags_of(counted.iter())))
  }
  if self.way is Nested && !(self.kind is One) {
    same(
      "those that had their turn",
      show(after.who_says(had_its_turn)),
      show(tags_of(before.boxes.values().filter(b => b.role == 1L))),
    )
  }
  out
}

///|
/// So much greater are the tags of the same boxes when they are there once more on the same shelf,
let next_boxes : Int64 = 10_000L

///|
/// their numbers on the shelf,
let next_k : Int64 = 100L

///|
/// and their places in time.
let next_slots : Int64 = 20L

///|
/// What is told apart by its number where it matters which of them it was: not where the number has to be small.
fn Cell::next_n(self : Cell) -> Int64 {
  if self.kind is (Sum | Latest | Earliest | One) {
    10L
  } else {
    0L
  }
}

///|
/// Where on its shelf a box lies in time: apart from every other, unless they are meant to meet.
fn Cell::slot(self : Cell, role : Int64) -> Int64 {
  if self.bad && role != 2L {
    1L
  } else {
    role
  }
}

///|
/// The boxes that are named to the decision.
fn Cell::asks_for(self : Cell, _b : Seen) -> Bool {
  self.kind is One
}
