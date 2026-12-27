// Random rules about the books on two shelves. The other checks are about what rules do to each other;
// this one is about every way of finding a row, of picking those of a set and of taking a value, where
// what tells which it is, or how much, may be changed by a rule before it.

///|
/// One seed: the rules, and what there is before.
#derive(Debug)
priv struct Case {
  ones : Array[OnShelf]
  /// What each book does that is taken.
  after : (Finds_then, Does_then)?
  turn : Turn_
  /// On which shelf, the number, n, m, the state, and the book it leads to. The first two are named.
  books : Array[(Int32, Int64, Int64, Int64, String, Int32?)]
  most : Array[Int64]
  by : Int64
  edit : Int64?
  few : Bool
}

///|
fn Dice::q(self : Dice) -> Q {
  let small = (n : Int32) => self.roll(n).to_int64()
  match self.roll(6) {
    0 | 1 => MostIs(1L + small(5))
    2 | 3 => OneHas(1L + small(4))
    4 => MineIs(1L + small(5))
    _ => ByIs(1L + small(4))
  }
}

///|
fn Dice::which(self : Dice) -> WhichBook {
  match self.roll(5) {
    0 => One
    1 => Two
    _ => Either(self.q())
  }
}

///|
fn Dice::at_shelf(self : Dice) -> AtShelf {
  if self.roll(3) == 0 {
    Here
  } else {
    Of(self.which())
  }
}

///|
fn Dice::val(self : Dice) -> Val {
  let small = (n : Int32) => self.roll(n).to_int64()
  match self.roll(14) {
    13 => FirstOf
    0 => ByIt
    1 => KOf
    2 => OtherOne
    3 => MostOf
    4 => SumOf
    5 => LastOf
    6 => LimOf
    7 => Add_(1L + small(2))
    8 => NOfOne
    9 => MostOfHere
    10 => If_(self.q())
    _ => Is_(small(4))
  }
}

///|
fn Dice::asks(self : Dice) -> Asks_ {
  let small = (n : Int32) => self.roll(n).to_int64()
  match self.roll(24) {
    0 | 1 => NIs(1L + small(4))
    2 => MIs(1L + small(3))
    3 => Free
    4 => KUnder
    5 => KUnderLim
    6 | 7 => Told(self.q())
    8 => SumIs(1L + small(10))
    9 => HeldIs(small(3))
    10 => LastIs(1L + small(4))
    11 | 12 => Open_(self.at_shelf(), 1L + small(3))
    13 => Small
    14 => Roomy
    15 => JustMade
    16 | 17 => Judged_(self.roll(2) == 0)
    _ => Any_
  }
}

///|
fn Dice::num(self : Dice) -> Num {
  match self.roll(6) {
    0 => AsMost
    1 => AsOne
    // The last two are those that the first rule makes.
    _ => Nr([1L, 2L, 3L, 1L, 2L, 3L, 7L, 7L, 20L, 1_001L][self.roll(10)])
  }
}

///|
/// `said`: 0 each has a place of its own, 1 some have one, 2 none has.
fn Dice::rule(self : Dice, nth : Int32, said : Int32) -> OnShelf {
  let finds = match self.roll(14) {
    0 | 1 => The(self.which(), self.roll(4) == 0)
    2 => Next(self.which(), self.roll(3) == 0)
    3 | 4 => With(self.at_shelf(), self.num(), self.roll(3) == 0)
    5 => Sure(self.at_shelf(), self.num(), self.val())
    6 | 7 | 8 => Shelf_(self.at_shelf(), self.val())
    _ => {
      let order = match self.roll(6) {
        0 => AnyOrder
        1 | 2 => ByN(self.roll(2) == 0)
        _ => ByNumber(self.roll(2) == 0)
      }
      let take = if !(order is AnyOrder) && self.roll(4) == 0 {
        Some(1 + self.roll(2))
      } else {
        None
      }
      All_(self.at_shelf(), order, take, self.roll(5) == 0, self.roll(5) == 0)
    }
  }
  let move_ = match self.roll(6) {
    0 | 1 => 1
    2 => 2
    3 => if self.roll(2) == 0 { 3 } else { 0 }
    _ => 0
  }
  let n = if self.roll(3) != 0 { Some(self.val()) } else { None }
  let m = if self.roll(3) == 0 { Some(self.val()) } else { None }
  let edit = self.roll(6) == 0
  let deed : Deed_ = if move_ == 0 && n is None && m is None && !edit {
    { n: Some(Add_(1L)), m: None, edit: false, move_: 0, }
  } else {
    { n, m, edit, move_, }
  }
  let new_ : New_book? = if self.roll(5) < 2 {
    Some({
      on: if self.roll(3) == 0 {
        None
      } else {
        Some(self.at_shelf())
      },
      n: if self.roll(2) == 0 {
        None
      } else {
        Some(self.val())
      },
      leads: match self.roll(4) {
        0 => ToFirst
        1 => ToHost
        _ => Nowhere
      },
    })
  } else {
    None
  }
  let place = match said {
    0 => Some(nth)
    1 => if self.roll(3) != 0 { Some(self.roll(2)) } else { None }
    _ => None
  }
  { finds, asks: self.asks(), deed, new_, place, }
}

///|
fn Dice::case(self : Dice, said : Int32) -> Case {
  let small = (n : Int32) => self.roll(n).to_int64()
  let ones = Array::makei(1 + self.roll(3), i => self.rule(i, said))
  // What is chosen by is changed first, often enough.
  if ones.length() >= 2 && self.roll(3) == 0 {
    let first = ones[0]
    ones[0] = if self.roll(2) == 0 {
      { ..first, finds: Shelf_(Here, Is_(small(6))), }
    } else {
      {
        ..first,
        finds: The(One, false),
        asks: Any_,
        deed: { ..first.deed, n: Some(Is_(small(5))), },
      }
    }
  }
  let count = 2 + self.roll(3)
  let books = Array::makei(count, i => {
    let nr = match i {
      0 => 1 + self.roll(4) / 3
      1 => 1 + self.roll(4).min(1)
      _ => 1 + self.roll(2)
    }
    let next = if self.roll(2) == 0 { Some(self.roll(count)) } else { None }
    (
      nr,
      1L + i.to_int64(),
      small(5),
      small(3),
      ["p", "p", "p", "h"][self.roll(4)],
      next,
    )
  })
  let after = if self.roll(2) == 0 {
    let finds = match self.roll(6) {
      0 => NextNumber
      1 => Led
      2 => Itself
      3 => ItsNumber
      _ => {
        let up = self.roll(2) == 0
        Lesser(if self.roll(2) == 0 { ByN(up) } else { ByNumber(up) })
      }
    }
    Some((finds, [Drop, Drop, AddIts, TellWas, TellSum, Another][self.roll(6)]))
  } else {
    None
  }
  let turn = if after is None {
    ByShelf
  } else {
    match self.roll(6) {
      0 | 1 => Unsaid
      2 | 3 => ByShelf
      4 => ByWhatItHas(self.roll(2) == 0)
      _ => ByItsNumber(self.roll(2) == 0)
    }
  }
  {
    ones,
    after,
    turn,
    books,
    most: [small(6), small(6)],
    by: 1L + small(4),
    edit: if self.roll(2) == 0 {
      Some(small(4))
    } else {
      None
    },
    few: self.roll(2) == 0,
  }
}

///|
/// Two of the rules are about one shelf: one goes through its books, and the other makes one there and changes
/// it at once. So whether the new book is one of those may be told by what is done to it after its birth.
fn Dice::changed_at_once(self : Dice, case : Case) -> Case {
  let small = (n : Int32) => self.roll(n).to_int64()
  let ones = case.ones.copy()
  if ones.length() < 2 {
    ones.push(self.rule(1, if ones[0].place is None { 2 } else { 0 }))
  }
  let first = self.roll(2)
  let at = self.at_shelf()
  let (order, take, has_one) = match ones[first].finds {
    All_(_, order, take, _, has_one) => (order, take, has_one)
    _ => (ByNumber(self.roll(2) == 0), None, false)
  }
  ones[first] = {
    ..ones[first],
    finds: All_(at, order, take, false, has_one),
    asks: match self.roll(6) {
      0 => MIs(1L + small(3))
      1 => Free
      _ => NIs(1L + small(3))
    },
  }
  let deed = ones[1 - first].deed
  ones[1 - first] = {
    ..ones[1 - first],
    finds: Sure(at, Nr(7L), Is_(small(4))),
    asks: Any_,
    deed: {
      ..deed,
      n: Some(if self.roll(4) == 0 { self.val() } else { Is_(small(4)) }),
      move_: if deed.move_ == 3 {
        0
      } else {
        deed.move_
      },
    },
  }
  { ..case, ones, }
}

///|
/// The same rules, called with the same, and the numbers that rules change are others.
fn Dice::other_numbers(self : Dice, case : Case) -> Case {
  let small = (n : Int32) => self.roll(n).to_int64()
  {
    ..case,
    books: case.books.map(b => (b.0, b.1, small(5), small(3), b.4, b.5)),
    most: [small(6), small(6)],
  }
}

///|
fn Case::laid(
  self : Case,
  would~ : Bool = false,
  apart~ : Bool = false,
) -> Shelves {
  {
    after: self.after,
    turn: self.turn,
    books: self.books.map(b => {
      nr: b.0,
      k: b.1,
      next: b.5,
      n: b.2,
      first_n: b.2,
      m: b.3,
      st: b.4,
      was: b.4,
      here: "",
      gone: false,
    }),
    most: self.most.copy(),
    by: self.by,
    edit: self.edit,
    few: self.few,
    met: [],
    would,
    apart,
  }
}

///|
/// What each rule comes upon and finds out about it, if it were the only one, and what it would do to those
/// for which its condition does not hold.
fn Case::each_alone(self : Case, set : Bool) -> String {
  self.ones
  .mapi((i, one) => {
    let w = self.laid(would=true)
    let end = try w.does(one, i, set, false) catch {
      Stops(why) => why
    } noraise {
      _ => "through"
    }
    "\{w.met.join(", ")}, \{end}"
  })
  .join("; ")
}

///|
/// Which rows, shelves and numbers of books the rules speak of, where that is told by the numbers there are: as it
/// is when nobody has done anything, and as each finds it whose place is said. What a condition comes to is not
/// among it, and neither is what is written. So two that speak of the same are to have one answer to whether an
/// order has to be said.
fn Case::speaks_of(self : Case, set : Bool) -> String {
  let out = []
  let part = (name : String, of : () -> Int64 raise Stops) => {
    out.push(
      try of() catch {
        Stops(why) => "\{name} \{why}"
      } noraise {
        n => "\{name} \{n}"
      },
    )
  }
  let named = (i : Int32, w : Shelves) => {
    let one = self.ones[i]
    let shelf = (on : AtShelf) => part("\{i} shelf", () => w.at(on).to_int64())
    match one.finds {
      The(which, _) | Next(which, _) =>
        part("\{i} book", () => w.which(which).to_int64())
      With(on, num, _) | Sure(on, num, _) => {
        shelf(on)
        part("\{i} number", () => w.num(num))
      }
      All_(on, _, _, _, _) | Shelf_(on, _) => shelf(on)
    }
    if one.asks is Open_(on, _) {
      shelf(on)
    }
    if one.new_ is Some({ on: Some(on), .. }) {
      shelf(on)
    }
  }
  for i, _ in self.ones {
    named(i, self.laid())
  }
  let line = Array::makei(self.ones.length(), i => i).filter(i => {
    self.ones[i].place is Some(_)
  })
  line.sort_by_key(i => self.ones[i].place)
  let w = self.laid()
  for i in line {
    named(i, w)
    try w.does(self.ones[i], i, set, false) catch {
      Stops(why) => {
        out.push(why)
        break
      }
    } noraise {
      _ => ()
    }
  }
  out.join(", ")
}

///|
/// Every order that is not said against, and what comes of each.
fn Case::by_hand(self : Case, set : Bool) -> Array[String] {
  let out : Map[String, Unit] = Map([])
  let left = Ref(3000)
  for turned in [false, true] {
    let ends = every_order(
      self.ones.length(),
      (a, b) => {
        self.ones[a].place is Some(p) && self.ones[b].place is Some(q) && p < q
      },
      line => {
        let w = self.laid()
        try {
          for i in line {
            w.does(self.ones[i], i, set, turned)
          }
          w.ends(out, left)
          ""
        } catch {
          Stops(why) => why
        }
      },
    )
    for end in ends {
      if end != "" {
        out[end] = ()
      }
    }
  }
  out.keys().collect()
}

///|
/// The rows as cells. A book is known by its shelf and its number, which never change.
fn Shelves::rows(self : Shelves) -> Rows_ {
  let name = (at : Int32) => "\{self.books[at].nr}.\{self.books[at].k}"
  let cells : Map[String, Cell_] = Map([])
  let born : Map[String, Cell_] = Map([])
  for at, b in self.books {
    guard !b.gone else { continue }
    let its = name(at)
    cells["\{its} n"] = N(b.n)
    cells["\{its} m"] = N(b.m)
    cells["\{its} st"] = T(b.st)
    cells["\{its} next"] = T(
      match b.next {
        Some(at) => name(at)
        None => ""
      },
    )
    if b.was == "" {
      born["\{its} n"] = N(b.first_n)
      born["\{its} m"] = N(0L)
      born["\{its} st"] = T("p")
    }
  }
  for i, n in self.most {
    cells["most \{i}"] = N(n)
  }
  let keys : Map[String, String] = Map([])
  for b in self.there() {
    keys["\{b.nr}.\{b.k}"] = "\{b.nr}.\{b.k}"
  }
  let totals : Map[String, Int64] = Map([])
  for nr in 1..<=2 {
    totals["sum \{nr}"] = self.sum(nr)
    totals["held \{nr}"] = self.held(nr)
    totals["last \{nr}"] = self.last(nr)
    totals["first \{nr}"] = self.first(nr)
  }
  { cells, born, keys, totals, }
}

///|
/// Whether it makes the book itself, and then does nothing to it: by what is written out as given to the new one,
/// whatever the rows and the payload say, the condition does not hold. Who makes sure of a book asks that of a new
/// one as well.
fn OnShelf::leaves_its_own_alone(
  self : OnShelf,
  w : Shelves,
) -> Bool raise Stops {
  guard self.finds is Sure(on, num, Is_(n)) else { return false }
  let (nr, k) = (w.at(on), w.num(num))
  guard !w.there().any(b => b.nr == nr && b.k == k) else { return false }
  match self.asks {
    NIs(most) => n >= most
    Small => n >= 2L
    MIs(most) => 0L >= most
    _ => false
  }
}

///|
/// What such a rule is where the rows are these.
fn OnShelf::kind(self : OnShelf, i : Int32, w : Shelves) -> Kind_ {
  let reads = []
  // The shelf of what it is about.
  let nr = Some(
    match self.finds {
      The(which, _) => w.book(w.which(which)).nr
      Next(which, _) =>
        match w.book(w.which(which)).next {
          Some(at) => w.book(at).nr
          None => 0
        }
      With(on, _, _) | Sure(on, _, _) | All_(on, _, _, _, _) | Shelf_(on, _) =>
        w.at(on)
    },
  ) catch {
    Stops(_) => None
  }
  let alone = self.leaves_its_own_alone(w) catch { Stops(_) => false }
  if nr is Some(nr) && !alone {
    let value = (v : Val?) => {
      match v {
        Some(SumOf) => reads.push("sum \{nr}")
        Some(LastOf) => reads.push("last \{nr}")
        Some(FirstOf) => reads.push("first \{nr}")
        _ => ()
      }
    }
    if self.finds is Shelf_(_, v) {
      value(Some(v))
    } else {
      // One that is removed is not written.
      if self.deed.move_ != 3 {
        value(self.deed.n)
        // Where the payload says what is written, nothing is worked out.
        if !self.deed.edit {
          value(self.deed.m)
        }
      }
      match self.asks {
        SumIs(_) | Judged_(true) => reads.push("sum \{nr}")
        HeldIs(_) => reads.push("held \{nr}")
        LastIs(_) => reads.push("last \{nr}")
        Open_(on, _) => {
          let nr = w.at(on) catch { Stops(_) => 0 }
          reads.push("held \{nr}")
        }
        _ => ()
      }
    }
    // Neither does it make another then.
    if self.new_ is Some(new) &&
      (self.finds is Shelf_(_, _) || self.deed.move_ != 3) {
      value(new.n)
    }
  }
  {
    rule: i,
    alike: false,
    set: if self.finds is All_(_, _, _, false, _) {
      nr.map(nr => "\{nr}")
    } else {
      None
    },
    takes: match self.finds {
      Sure(on, num, _) =>
        Some(("\{w.at(on)}.\{w.num(num)}", true)) catch {
          Stops(_) => None
        }
      _ => None
    },
    reads,
  }
}

///|
/// Why an order has to be asked for.
fn Case::asks(self : Case, set : Bool) -> Array[String] {
  let after = (line : Array[Int32]) => {
    let w = self.laid()
    try {
      for i in line {
        w.does(self.ones[i], i, set, false)
      }
      if w.twice() {
        None
      } else {
        Some(w)
      }
    } catch {
      Stops(_) => None
    }
  }
  has_to_ask(
    self.ones.length(),
    (a, b) => {
      self.ones[a].place is Some(p) && self.ones[b].place is Some(q) && p < q
    },
    (i, line) => self.ones[i].kind(i, after(line).unwrap_or(self.laid())),
    line => after(line).map(w => w.rows()),
  )
}

///|
/// The same back again: what the first layer has come to, and nothing of the next is done yet.
fn Case::shelves_of(self : Case, cells : Map[String, Cell_]) -> Shelves {
  self.laid().with_cells(cells)
}

///|
/// These shelves with this in the cells: which state each book was in when the layer began is still known.
fn Shelves::with_cells(self : Shelves, cells : Map[String, Cell_]) -> Shelves {
  let w = self.copy()
  let at : Map[String, Int32] = Map([])
  for i, b in w.books {
    at["\{b.nr}.\{b.k}"] = i
  }
  for name, _ in cells {
    if name.strip_suffix(" st") is Some(row) && !at.contains(row.to_owned()) {
      let parts = row.split(".").map(x => x.to_owned()).to_array()
      at[row.to_owned()] = w.books.length()
      w.books.push({
        nr: @string.parse_int(parts[0]) catch {
          _ => abort("no shelf")
        },
        k: @string.parse_int64(parts[1]) catch {
          _ => abort("no number")
        },
        next: None,
        n: 0L,
        first_n: 0L,
        m: 0L,
        st: "p",
        was: "",
        here: "",
        gone: false,
      })
    }
  }
  for row, i in at {
    let b = w.books[i]
    guard cells.get("\{row} st") is Some(T(st)) &&
      cells.get("\{row} n") is Some(N(n)) &&
      cells.get("\{row} m") is Some(N(m)) &&
      cells.get("\{row} next") is Some(T(next)) else {
      b.gone = true
      continue
    }
    w.books[i] = { ..b, st, n, m, next: at.get(next), }
  }
  for i in 0..<w.most.length() {
    if cells.get("most \{i}") is Some(N(n)) {
      w.most[i] = n
    }
  }
  w
}

///|
/// The layers that follow, where in these as well nobody sees what the others do of whom nothing is said. False
/// where that is not told.
fn Shelves::ends_at_once(
  self : Shelves,
  out : Map[String, Unit],
  left : Ref[Int32],
) -> Bool {
  guard self.follows() is Some((first, last)) else {
    self.ends(out, left)
    return true
  }
  let steps = [..first, ..last]
  let said = !(self.turn is Unsaid)
  let all = put_together(
    steps.length(),
    (a, b) => a < b && (said || b < first.length()),
    line => {
      let w = self.copy()
      try {
        for i in line {
          steps[i](w)
        }
        if w.twice() {
          None
        } else {
          Some(w.rows())
        }
      } catch {
        Stops(_) => None
      }
    },
  )
  match all {
    None => {
      out["refused"] = ()
      true
    }
    Some([]) => false
    Some(all) =>
      all.iter().all(cells => self.with_cells(cells).ends_at_once(out, left))
  }
}

///|
/// What comes of it where nobody sees what the others do of whom nothing is said. Empty: that is not told.
/// `later`: one of the rules about what the first of them have done has gone by what was as well.
fn Case::together(self : Case, set : Bool, later : Bool) -> Array[String] {
  let out : Map[String, Unit] = Map([])
  let left = Ref(3000)
  for turned in [false, true] {
    let mut twice = false
    let all = put_together(
      self.ones.length(),
      (a, b) => {
        self.ones[a].place is Some(p) && self.ones[b].place is Some(q) && p < q
      },
      line => {
        let w = self.laid(apart=true)
        try {
          for i in line {
            w.does(self.ones[i], i, set, turned)
          }
          if w.twice() {
            twice = true
            None
          } else {
            Some(w.rows())
          }
        } catch {
          Stops(_) => None
        }
      },
    )
    match all {
      None => {
        // Of two with one number it is not told here whether another stops before that is refused.
        guard !twice || self.by_hand(set) == ["refused"] else { return [] }
        out["refused"] = ()
      }
      Some(all) => {
        guard all is [_, ..] else { return [] }
        for cells in all {
          let w = self.shelves_of(cells)
          if later {
            guard w.ends_at_once(out, left) else { return [] }
          } else {
            w.ends(out, left)
          }
        }
      }
    }
  }
  if out.contains(TOO_MANY) {
    []
  } else {
    out.keys().collect()
  }
}

///|
/// `later`: is set where one of the rules about what the first of them have done has gone by what was. `many`: it is
/// done for many copies at once as well.
async fn Case::by_engine(
  self : Case,
  store : @app.Store,
  set : Bool,
  later? : Ref[Bool],
  tries? : Tries,
  many~ : Bool = true,
) -> (String, Bool) {
  let f = book.f
  let modules = [
    shelves_module(self.ones, self.after, turn=self.turn, set~, few=self.few),
  ]
  let trial = opened(modules, store)
  let shelves = []
  for i, most in self.most {
    shelves.push(
      trial.seed(shelf, [
        @trial.holds(shelf.f.nr, i.to_int64() + 1L),
        @trial.holds(shelf.f.most, most),
      ]),
    )
  }
  let ids : Array[@m.Id[Book]] = []
  // One leads only to those that are there before it.
  for b in self.books {
    ids.push(
      trial.seed(book, [
        @trial.holds(f.shelf, shelves[b.0 - 1]),
        @trial.holds(f.next, b.5.bind(at => ids.get(at))),
        @trial.holds(f.k, b.1),
        @trial.holds(f.n, b.2),
        @trial.holds(f.m, b.3),
        @trial.holds(f.st, St::of(b.4)),
      ]),
    )
  }
  let who = trial.seed(tidier, [@trial.holds(tidier.f.shelf, shelves[1])])
  let by = trial.door().signed_in(who_tidies, who, until=start.plus(@m.days(1)))
  let got = outcome(
    trial,
    () => {
      let cells = [
        tidy.f.here.to(shelves[0]),
        tidy.f.one.to(ids[0]),
        tidy.f.two.to(ids[1]),
        tidy.f.by.to(self.by),
        tidy.f.edit.to(
          match self.edit {
            Some(n) => To(n)
            None => Keep
          },
        ),
      ]
      if many {
        dispatch(trial, modules, tidy, by~, tries?, cells)
      } else {
        ignore(trial.app().dispatch(tidy, by~, cells))
      }
    },
    async fn() {
      let books = found(
        trial,
        "SELECT s.\"nr\", b.\"k\", b.\"n\", b.\"m\", b.\"st\" FROM \{@names.table("Book")} b JOIN \{@names.table("Shelf")} s ON s.\"id\" = b.\"shelf_id\" ORDER BY 1, 2",
      )
      "\{books} | \{found(trial, "SELECT \"most\" FROM \{@names.table("Shelf")} ORDER BY \"nr\"")}"
    },
  )
  let notes = trial.layer_notes().filter(n => n.contains("goes by what was"))
  let old = notes is [_, ..]
  if later is Some(later) {
    later.val = notes.any(n => !n.contains("goes by what was: \{tidy.name}#"))
  }
  let late = held_late(trial, tries?)
  trial.close()
  ("\{got}\{late}", old)
}

///|
fn OnShelf::chooses(self : OnShelf) -> (Bool, Bool, Bool) {
  let host = match self.finds {
    The(Either(_), _) | Next(Either(_), _) | Shelf_(Of(Either(_)), _) => true
    With(Of(Either(_)), _, _) | Sure(Of(Either(_)), _, _) => true
    _ => false
  }
  let anchor = self.finds is All_(Of(Either(_)), _, _, _, _)
  let made = self.new_ is Some({ on: Some(Of(Either(_))), .. })
  (host, anchor, made)
}

///|
/// The same, but that whoever makes sure of a book does nothing to it.
fn Case::born_and_left(self : Case) -> Case {
  let ones = self.ones.map(one => {
    if one.finds is Sure(_, _, _) {
      { ..one, deed: { n: None, m: None, edit: false, move_: 0, }, }
    } else {
      one
    }
  })
  { ..self, ones, }
}

///|
/// Compares one of these, by the arm and by the set. `with_others`: the same with other numbers, where it is
/// to be compared with that as well. `many`: see `by_engine`.
async fn Case::goes_through(
  case : Case,
  tries : Tries,
  name : String,
  said : Int32,
  with_others : (Bool) -> Case?,
  many~ : Bool = true,
) -> Unit {
  let any = case.ones.any(one => one.finds is All_(_, AnyOrder, _, _, _))
  for set in [false, true] {
    let later = Ref(false)
    let got = tries.on(store => {
      case.by_engine(store, set, later~, tries~, many~)
    })
    let show = "\{name} \{if set { "by the set" } else { "by the arm" }} \{@debug.to_string(case)}"
    let hand = case.by_hand(set)
    if hand.contains(TOO_MANY) {
      tries.note("not compared, for there are too many orders")
      continue
    }
    let asks = case.asks(set)
    let falls = "one makes a row that falls into the set of another"
    if asks.contains(falls) &&
      case.ones.any(one => one.finds is Sure(_, _, _)) &&
      !case.born_and_left().asks(set).contains(falls) {
      tries.note(
        "one makes a row that falls into the set of another only by what is done to it at once",
      )
    }
    let end = tries.compare(
      got,
      hand,
      said=said == 0 && !(case.turn is Unsaid),
      may_ask=any,
      together=case.together(set, later.val),
      asks~,
      show,
    )
    // Whether two have to say who is first is told by what they may do, and not by the numbers there
    // happen to be: with others, where they speak of the same rows, it is no other answer, whatever their
    // conditions come to. Which rows there are for those that one that is taken causes hangs on more than that.
    if said > 0 &&
      !(case.after is Some(_) && case.turn is Unsaid) &&
      with_others(set) is Some(other) {
      let hand = other.by_hand(set)
      tries.note("asked once more with other numbers")
      if hand.contains(TOO_MANY) {
        tries.note(
          "with other numbers, not compared, for there are too many orders",
        )
        continue
      }
      let later = Ref(false)
      let its = tries.on(store => {
        other.by_engine(store, set, later~, tries~, many~)
      })
      let show = "\{name} with other numbers \{@debug.to_string(other)}"
      ignore(
        tries.compare(
          its,
          hand,
          said=false,
          may_ask=any,
          together=other.together(set, later.val),
          asks=other.asks(set),
          show,
        ),
      )
      let asks = got.0 == "needs an order"
      let alike = asks == (its.0 == "needs an order")
      if case.speaks_of(set) != other.speaks_of(set) {
        tries.note(
          "with other numbers they speak of others\{if alike { "" } else { ", and the answer is another" }}",
        )
      } else if case.after is Some(_) &&
        case.each_alone(set) != other.each_alone(set) {
        tries.note(
          "with other numbers they do something else to the same, and cause other things\{if alike { "" } else { ", and the answer is another" }}",
        )
      } else {
        if !alike {
          tries.differs(
            "\{show}\n  with the numbers of the seed \{@debug.to_string((case.books, case.most))}\n  it comes to \{got.0}, and with these to \{its.0}, though they speak of the same rows",
          )
        }
        tries.note(
          if asks {
            "with other numbers they speak of the same, needs an order"
          } else {
            "with other numbers they speak of the same, needs none"
          },
        )
      }
    }
    if case.after is Some(_) {
      let how = match case.turn {
        Unsaid => ", whenever it likes"
        ByShelf => ""
        ByWhatItHas(_) | ByItsNumber(_) => ", by what changes"
      }
      tries.note("one that is taken does more\{how}, \{end}")
    }
    if said == 0 && set {
      for one in case.ones {
        let (host, anchor, made) = one.chooses()
        if host {
          tries.note("one row or the other, \{end}")
        }
        if anchor {
          tries.note("one set or the other, \{end}")
        }
        if made {
          tries.note("made in one or the other, \{end}")
        }
      }
    }
  }
}

///|
async test "whichever way a row, a set or a value is found, it is by what those before have done" {
  let tries = Tries::new("shelves")
  let only_said = @env.get_env_var("AXIOM_RANDOM_SAID") is Some(_)
  for seed in tries.seeds() {
    let dice = Dice::new(seed, 71UL)
    let said = if only_said || dice.roll(2) == 0 { 0 } else { 1 + dice.roll(2) }
    let apart = Dice::new(seed, 72UL)
    let case = if apart.roll(8) == 0 {
      tries.note("a new one is changed at once by the rule that makes it")
      apart.changed_at_once(dice.case(said))
    } else {
      dice.case(said)
    }
    // One leads only to those that are there before it.
    for i, b in case.books {
      if b.5 is Some(at) && at >= i {
        case.books[i] = (b.0, b.1, b.2, b.3, b.4, None)
      }
    }
    case.goes_through(tries, "\{seed}", said, set => {
      if set == (seed % 2 == 0) {
        Some(dice.other_numbers(case))
      } else {
        None
      }
    })
  }
  tries.ends([
    "all said: done", "all said: refused", "free: done", "free: needs an order",
    "one row or the other, all said: done", "one set or the other, all said: done",
    "made in one or the other, all said: done", "one that is taken does more, all said: done",
    "with other numbers they speak of the same, needs an order", "with other numbers they speak of the same, needs none",
    "one that is taken does more, whenever it likes, free: done", "one that is taken does more, by what changes, all said: done",
  ])
}
