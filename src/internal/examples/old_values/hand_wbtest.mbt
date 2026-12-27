// The same rules done by hand. Every value knows out of which changes it has come: each change of a cell has a
// number of its own, a cell knows which changes are in what stands there, and whatever is worked out of cells
// has in it all that they have. So where a value is put into a cell, it can be told whether it was read from
// that very cell, and which changes made since are lost by that.

///|
/// A number, and the changes that are in it.
#derive(Debug)
priv struct Num {
  n : Int64
  of : Array[Int32]
}

///|
fn Num::with_(self : Num, n : Int64, other : Array[Int32]) -> Num {
  let of = self.of.copy()
  for x in other {
    if !of.contains(x) {
      of.push(x)
    }
  }
  { n, of, }
}

///|
/// What one rule does for one cause. `at`: the purse and the column.
priv enum Change {
  Sets_((Int32, Int32), Num)
  Adds_((Int32, Int32), Num)
}

///|
priv struct Did {
  /// Its own number, of which every change it makes is.
  id : Int32
  changes : Array[Change]
  slip : (Int32, Num)?
}

///|
/// Something has been put over changes that were made after it was read. `by`: the rule, and of which part it is: 0 `start`, 1 `first`, 2 `then`.
#derive(Eq, Debug)
priv struct Lost {
  part : Int32
  rule : Int32
  column : Int32
}

///|
priv struct Hand {
  set : Set
  /// The setting and the minute.
  limit : Int64
  minute : Int64
  mut next : Int32
  /// Which cell each change is of.
  cell_of : Map[Int32, (Int32, Int32)]
  lost : Array[Lost]
}

///|
/// Two purses, each with its two numbers and how many slips it has.
type Cells = Array[Array[Num]]

///|
fn Hand::change(self : Hand, at : (Int32, Int32)) -> Int32 {
  self.next += 1
  self.cell_of[self.next] = at
  self.next
}

///|
fn copy_of(cells : Cells) -> Cells {
  cells.map(p => p.copy())
}

///|
/// What a rule does that sees these cells; None where its condition does not hold.
fn Hand::does(
  self : Hand,
  r : R,
  cells : Cells,
  purse : Int32,
  given : Num,
) -> Did? {
  let col = (c : Int32) => cells[purse][c]
  let val = (v : Val) => {
    match v {
      K(k) => { n: k, of: [], }
      Col(c) => col(c)
      Less(c, k) => { ..col(c), n: col(c).n - k, }
      Twice(c) => { ..col(c), n: col(c).n * 2L, }
      Given => given
    }
  }
  let src = (s : Src) => {
    match s {
      C(c) => col(c).n
      N(k) => k
      G => given.n
      L => self.limit
      M => self.minute
    }
  }
  let holds = match r.if_ {
    Always => true
    Above(x, y) => src(x) > src(y)
    NotAbove(x, y) => src(x) <= src(y)
  }
  guard holds else { return None }
  let changes = r
    .puts()
    .map(put => {
      match put {
        Sets(c, Less(d, k)) if c == d => Adds_((purse, c), { n: -k, of: [], })
        Sets(c, v) => Sets_((purse, c), val(v))
        Adds(c, v) => Adds_((purse, c), val(v))
      }
    })
  Some({ id: 0, changes, slip: r.slip.map(v => (purse, val(v))), })
}

///|
/// Writes down what has been done. `lose`: whether it is told what is lost by it.
fn Hand::put(
  self : Hand,
  cells : Cells,
  ids : Array[Int32],
  did : Did,
  lose : ((Int32) -> Unit)?,
) -> Unit {
  let mut n = 0
  let id = (at : (Int32, Int32)) => {
    if n == ids.length() {
      ids.push(self.change(at))
    }
    n += 1
    ids[n - 1]
  }
  for one in did.changes {
    match one {
      Sets_(at, v) => {
        let was = cells[at.0][at.1]
        let mine = (x : Int32) => self.cell_of.get(x) == Some(at)
        if v.of.iter().any(mine) &&
          was.of.iter().any(x => mine(x) && !v.of.contains(x)) &&
          lose is Some(lose) {
          lose(at.1)
        }
        cells[at.0][at.1] = v.with_(v.n, [id(at)])
      }
      Adds_(at, v) => {
        let was = cells[at.0][at.1]
        cells[at.0][at.1] = was.with_(was.n + v.n, [..v.of, id(at)])
      }
    }
  }
  if did.slip is Some((purse, _)) {
    let was = cells[purse][2]
    cells[purse][2] = was.with_(was.n + 1L, [id((purse, 2))])
  }
}

///|
/// One cause of one rule.
priv struct Call_ {
  rule : Int32
  /// Which row has caused it, and where that one stands among all by its id.
  cause : Int32
  rank : Int32
  r : R
  purse : Int32
  given : Num
}

///|
fn calls(
  rules : Array[R],
  causes : Array[Cause],
  ranks : Array[Int32],
) -> Array[Call_] {
  let out = []
  for cause in causes {
    for i, r in rules {
      out.push({
        rule: i,
        cause: cause.nth,
        rank: ranks[cause.nth],
        r,
        purse: cause.purse,
        given: cause.given,
      })
    }
  }
  out
}

///|
/// A row that causes rules. `nth`: which one it is, whatever is done first.
priv struct Cause {
  nth : Int32
  purse : Int32
  given : Num
}

///|
/// How the rows stand by their ids, which nobody knows beforehand: the rows that are handed over, and the slips
/// that may come of them.
priv struct Ids {
  rows : Array[Int32]
  slips : Array[Int32]
}

///|
fn in_every_way(many : Int32) -> Array[Array[Int32]] {
  let mut out : Array[Array[Int32]] = [[]]
  for n in 0..<many {
    let next = []
    for one in out {
      for at in 0..<(n + 1) {
        let more = one.copy()
        more.insert(at, n)
        next.push(more)
      }
    }
    out = next
  }
  out
}

///|
/// Whether two of these may stand in one place, for two rows.
fn may_tie(rules : Array[R]) -> Bool {
  rules.iter().any(a => a.place is Some(_))
}

///|
fn Set::ids(self : Set, data : Data) -> Array[Ids] {
  let rows = data.rows.length()
  let slips = rows * self.first.length()
  let out = []
  let line = (many : Int32) => Array::makei(many, i => i)
  for a in (if may_tie(self.first) { in_every_way(rows) } else { [line(rows)] }) {
    for
      b in (if may_tie(self.then) {
        in_every_way(slips)
      } else {
        [line(slips)]
      }) {
      out.push({ rows: a, slips: b, })
    }
  }
  out
}

///|
fn said_before(a : Call_, b : Call_) -> Bool {
  a.r.place is Some(p) &&
  b.r.place is Some(q) &&
  (p < q || (p == q && a.rank < b.rank))
}

///|
/// Whether what has caused it has a say in what it does. Where it has none, one rule that is done to one purse
/// for two causes is one thing done twice: the second finds what the first has left.
fn R::by_cause(self : R) -> Bool {
  self.if_ is (Above(G, _) | Above(_, G) | NotAbove(G, _) | NotAbove(_, G)) ||
  self.puts().iter().any(p => p is (Sets(_, Given) | Adds(_, Given))) ||
  self.slip is Some(Given)
}

///|
/// Whether the second finds what the first has done, the first being the earlier of the two in the list.
fn finds(all : Array[Call_], a : Int32, b : Int32) -> Bool {
  let (x, y) = (all[a], all[b])
  said_before(x, y) ||
  (a != b && x.rule == y.rule && x.purse == y.purse && !x.r.by_cause())
}

///|
/// One layer, each going by what was there when it began and by what those have done that are said to come
/// before it. `turned`: those of which nothing is said are put together the other way round.
fn Hand::layer(
  self : Hand,
  cells : Cells,
  all : Array[Call_],
  part : Int32,
  turned : Bool,
) -> (Cells, Array[Cause]) {
  let start = copy_of(cells)
  let line = Array::makei(all.length(), i => i)
  let place = (i : Int32) => all[i].r.place.unwrap_or(-1)
  if turned {
    line.rev_in_place()
  }
  line.sort_by((a, b) => {
    let rank = (i : Int32) => if place(i) < 0 { 0 } else { all[i].rank }
    match
      (match place(a).compare(place(b)) {
        0 => rank(a).compare(rank(b))
        c => c
      }) {
      0 => {
        let c = line_of(a, b)
        if turned {
          -c
        } else {
          c
        }
      }
      c => c
    }
  })
  let did : Array[Did?] = Array::make(all.length(), None)
  let ids : Array[Array[Int32]] = Array::makei(all.length(), _ => [])
  for i in line {
    let sees = copy_of(start)
    for j in line {
      if j == i {
        break
      }
      if finds(all, j, i) && did[j] is Some(d) {
        self.put(sees, ids[j], d, None)
      }
    }
    did[i] = self.does(all[i].r, sees, all[i].purse, all[i].given)
  }
  let out = copy_of(start)
  let slips = []
  for i in line {
    guard did[i] is Some(d) else { continue }
    self.put(
      out,
      ids[i],
      d,
      Some(column => self.lost.push({ part, rule: all[i].rule, column, })),
    )
    if d.slip is Some(s) {
      slips.push(self.slip(all[i], s, all, slips))
    }
  }
  (out, slips)
}

///|
/// Which slip it is hangs on the rule and what has caused it, and not on who was first. Of one thing done twice it
/// is the first or the second of them, whichever cause that was. `all`: whoever has a turn in this layer. `made`:
/// what has come of it so far.
fn Hand::slip(
  self : Hand,
  by : Call_,
  s : (Int32, Num),
  all : Array[Call_],
  made : Array[Cause],
) -> Cause {
  let of = (cause : Int32) => cause * self.set.first.length() + by.rule
  let cause = if by.r.place is None && !by.r.by_cause() {
    let same = all.filter(x => x.rule == by.rule && x.purse == by.purse)
    let mut n = 0
    while made.iter().any(m => m.nth == of(same[n].cause)) {
      n += 1
    }
    same[n].cause
  } else {
    by.cause
  }
  { nth: of(cause), purse: s.0, given: s.1, }
}

///|
fn line_of(a : Int32, b : Int32) -> Int32 {
  a.compare(b)
}

///|
/// The data of one dispatch: what the two purses begin with, and what is spent of which.
#derive(Debug)
priv struct Data {
  purses : Array[(Int64, Int64)]
  /// So many slips there are already. The engine is tried only with none.
  slips : Array[Int64]
  rows : Array[(Int32, Int64)]
  /// What the rules of the interaction itself are given, the setting and the minute of the day.
  by : Int64
  limit : Int64
  minute : Int64
}

///|
fn Hand::new(set : Set, data : Data) -> Hand {
  {
    set,
    limit: data.limit,
    minute: data.minute,
    next: 0,
    cell_of: Map([]),
    lost: [],
  }
}

///|
/// What the rules of the interaction itself are caused by.
fn Data::asked(self : Data) -> Array[Cause] {
  [{ nth: 0, purse: 0, given: { n: self.by, of: [], }, }]
}

///|
fn Hand::begins(self : Hand, data : Data) -> (Cells, Array[Cause]) {
  let cells : Cells = data.purses.mapi((p, two) => {
    [two.0, two.1, data.slips[p]].mapi((c, n) => {
      n,
      of: [self.change((p, c))],
    })
  })
  let left = data.purses.map(p => p.0)
  let causes = data.rows.mapi((nth, row) => {
    let (p, much) = row
    left[p] = left[p] - much
    if self.set.reads {
      // Whatever it hands over may be made of all that it has read.
      let of = [..cells[0][0].of, ..cells[1][0].of]
      Cause::{ nth, purse: p, given: { n: left[p], of, }, }
    } else {
      { nth, purse: p, given: { n: much, of: [], }, }
    }
  })
  (cells, causes)
}

///|
fn told(cells : Cells, slips : Array[Cause]) -> String {
  let slips = slips.map(s => "\{s.purse}:\{s.given.n}")
  slips.sort()
  "\{cells.map(p => "\{p[0].n},\{p[1].n}").join(" ")} | \{slips.join(" ")}"
}

///|
/// What comes of it if each goes by what the layer has found and what is said to come before, and what is lost.
/// None where it hangs on how those are put together of which nothing is said.
fn by_hand(set : Set, data : Data, ids : Ids) -> (String?, Array[Lost]) {
  let out : Array[String] = []
  let lost : Array[Lost] = []
  for way in 0..<(if set.start is [_, _, ..] { 8 } else { 4 }) {
    let hand = Hand::new(set, data)
    let (cells, causes) = hand.begins(data)
    let (cells, _) = hand.layer(
      cells,
      calls(set.start, data.asked(), [0]),
      0,
      (way & 4) != 0,
    )
    let (cells, slips) = hand.layer(
      cells,
      calls(set.first, causes, ids.rows),
      1,
      (way & 1) != 0,
    )
    let (cells, _) = hand.layer(
      cells,
      calls(set.then, slips, ids.slips),
      2,
      (way & 2) != 0,
    )
    let end = told(cells, slips)
    if !out.contains(end) {
      out.push(end)
    }
    for one in hand.lost {
      if !lost.contains(one) {
        lost.push(one)
      }
    }
  }
  (if out is [one] { Some(one) } else { None }, lost)
}

///|
/// What comes of it if they are done one after the other, in so many of the orders that are not said against.
fn in_orders(
  set : Set,
  data : Data,
  ids : Ids,
  dice : Dice,
  many : Int32,
) -> Array[String] {
  let out : Array[String] = []
  for _ in 0..<many {
    let hand = Hand::new(set, data)
    let (cells, causes) = hand.begins(data)
    let one_by_one = (all : Array[Call_]) => {
      let slips = []
      let left = all.copy()
      while left is [_, ..] {
        let free = left.filter(x => !left.iter().any(y => said_before(y, x)))
        let one = free[dice.roll(free.length())]
        left.remove_by(x => physical_equal(x, one))
        if hand.does(one.r, cells, one.purse, one.given) is Some(d) {
          hand.put(cells, [], d, None)
          if d.slip is Some(s) {
            slips.push(hand.slip(one, s, all, slips))
          }
        }
      }
      slips
    }
    ignore(one_by_one(calls(set.start, data.asked(), [0])))
    let slips = one_by_one(calls(set.first, causes, ids.rows))
    ignore(one_by_one(calls(set.then, slips, ids.slips)))
    let end = told(cells, slips)
    if !out.contains(end) {
      out.push(end)
    }
  }
  out
}
