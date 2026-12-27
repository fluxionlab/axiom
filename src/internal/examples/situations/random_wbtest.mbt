// What the checks with random rules have in common. Each seed makes rules of its own; what they come
// to is worked out by hand, in every order that is not said against, and compared with what the
// engine has done. Without parameters each check does a few, always the same ones.
//
// `AXIOM_RANDOM_MANY`: how many seeds each check does. `AXIOM_RANDOM_FIRST`: the first of them.
// `AXIOM_RANDOM_ON=pg`: on PostgreSQL. Where any of them is given, what came of them is printed too.

///|
/// The same numbers for the same seed, wherever it is run. Seeds that follow each other have nothing to do with
/// each other (SplitMix64: `at` goes on by one constant, and every number is mixed out of it).
struct Dice {
  mut at : UInt64
}

///|
fn mixed(n : UInt64) -> UInt64 {
  let n = (n ^ (n >> 30)) * 0xBF58476D1CE4E5B9UL
  let n = (n ^ (n >> 27)) * 0x94D049BB133111EBUL
  n ^ (n >> 31)
}

///|
fn Dice::new(seed : Int32, apart : UInt64) -> Dice {
  { at: mixed(mixed(seed.to_uint64()) + apart), }
}

///|
/// One of the first `n` numbers, from 0 on.
fn Dice::roll(self : Dice, n : Int32) -> Int32 {
  self.at = self.at + 0x9E3779B97F4A7C15UL
  (mixed(self.at) % n.to_uint64()).to_int()
}

///|
priv struct Tries {
  name : String
  first : Int32
  many : Int32
  on_pg : Bool
  /// Whether one of the parameters is given.
  told : Bool
  tally : Map[String, Int32]
  wrong : Array[String]
}

///|
fn Tries::new(name : String) -> Tries raise {
  let number = (name : String, otherwise : Int32) => {
    match @env.get_env_var(name) {
      Some(text) => (@string.parse_int(text), true)
      None => (otherwise, false)
    }
  }
  let (first, a) = number("AXIOM_RANDOM_FIRST", 1)
  let (many, b) = number("AXIOM_RANDOM_MANY", 60)
  let on_pg = @env.get_env_var("AXIOM_RANDOM_ON") is Some("pg")
  {
    name,
    first,
    many,
    on_pg,
    told: a || b || on_pg,
    tally: Map([]),
    wrong: [],
  }
}

///|
fn Tries::note(self : Tries, what : String) -> Unit {
  self.tally[what] = self.tally.get(what).unwrap_or(0) + 1
}

///|
/// This seed came to something else than it has to.
fn Tries::differs(self : Tries, what : String) -> Unit {
  self.wrong.push(what)
  if self.told {
    println("WRONG \{self.name} \{what}")
  }
}

///|
async fn Tries::on(
  self : Tries,
  run : async (@app.Store) -> (String, Bool),
) -> (String, Bool) {
  guard self.on_pg else { return run(@app.sqlite(":memory:")) }
  let mut out = ("", false)
  @bench.on_postgres("random", async fn(url) { out = run(@app.postgres(url)) })
  out
}

///|
/// Opens what a seed has made up. Where the application is refused, the check says for what: all that the rules
/// are made up of can be declared, and a seed that is not opened has compared nothing.
async fn opened(modules : Array[@m.Module], store : @app.Store) -> @trial.Trial {
  opened_unsaid(modules, store) catch {
    @app.Rejected(found) =>
      fail("not opened: \{found.map(f => "\{f}").join("; ")}")
  }
}

///|
/// It stopped, for this reason or for that, and nothing of it was written.
fn nothing_done(end : String) -> Bool {
  end is ("refused" | "made and removed" | "read of a row that is gone")
}

///|
/// Whether a rule may go by what was there before another changed it, though nobody has said so of it. Once
/// that has to be said, whatever is let through without it comes to what one of the orders comes to, and
/// this is `false`.
const OLD_READS_GO_UNSAID : Bool = true

///|
/// Compares one seed. `got`: what the engine came to, and whether a rule has gone by what was there
/// before another changed it, of which nothing was said. `hand`: what the orders come to that are not
/// said against. `said`: of every rule it is said where it stands. `together`: what `put_together` says
/// that has to come of it where a rule has gone by what was; empty if it does not tell. `asks`: why an order
/// has to be asked for (`has_to_ask`). Says what became of it.
fn Tries::compare(
  self : Tries,
  got : (String, Bool),
  hand : Array[String],
  said~ : Bool,
  may_ask~ : Bool = false,
  together? : Array[String],
  asks? : Array[String],
  show : String,
) -> String {
  let (got, old) = got
  let at_start = got.has_suffix(ONLY_AT_THE_START)
  let got = of_the_dispatch(got)
  let kind = if said { "all said" } else if old { "old read" } else { "free" }
  let end = if got.contains("BROKEN") {
    "broken"
  } else if got == "needs an order" || nothing_done(got) {
    got
  } else {
    "done"
  }
  self.note("\{kind}: \{end}")
  if at_start {
    self.note("the start asks for an order, and this dispatch does not")
  }
  // How much of it has been compared with one answer only, told apart from the rest.
  let sum = (what : String) => {
    if end is ("done" | "needs an order") {
      self.note(
        "in all: \{if end == "done" { what } else { "an order is asked for" }}",
      )
    } else {
      self.note("in all: refused, \{what}")
    }
  }
  let tell = (why : String) => {
    self.differs(
      "\{show}\n  \{why}\n  got     \{got}\n  by hand \{@debug.to_string(hand)}",
    )
  }
  if asks is Some(all) {
    for why in all {
      self.note("has to ask: \{why}")
      if got != "needs an order" && end != "broken" {
        tell("no order is asked for: \{why}")
      }
    }
  }
  match end {
    "broken" => tell("the engine has stopped by itself")
    "needs an order" => {
      sum("")
      if said && !may_ask {
        tell("an order is asked for though all is said")
      }
      if hand.length() == 1 {
        self.note("needs an order, though all come to the same this time")
      }
    }
    _ =>
      // Whoever goes by what was there has said so by leaving the order out. It is one of the orders no
      // longer, but each does what it does by what it sees, and that is all that comes of it.
      if old && OLD_READS_GO_UNSAID {
        match together {
          Some([_, ..] as all) => {
            self.note("old read, and compared")
            sum(
              if all is [_] {
                "compared with one answer"
              } else {
                "compared with several, of which one is meant"
              },
            )
            if !all.contains(got) && !(all.contains("refused") && end != "done") {
              self.differs(
                "\{show}\n  it is not what each does by what it sees\n  got     \{got}\n  by hand \{@debug.to_string(all)}",
              )
            }
          }
          _ => {
            self.note("old read, and not compared")
            sum("not compared")
          }
        }
      } else {
        sum("compared with one answer")
        if hand.length() > 1 &&
          nothing_done(got) &&
          hand.iter().all(nothing_done) {
          // Which of the reasons is told may hang on the row that a set begins with.
          if !hand.contains(got) {
            tell("it stops for another reason than by hand")
          }
        } else if hand.length() != 1 {
          tell("the orders do not come to the same, and none was asked for")
        } else if hand[0] != got {
          tell("it is not what comes of it by hand")
        }
      }
  }
  "\{kind}: \{end}"
}

///|
/// The seeds, one after the other. Each is counted when it has been gone through and the next is asked for, so
/// that a check that stops on the way cannot be taken for one that has found nothing.
fn Tries::seeds(self : Tries) -> Iter[Int32] {
  let mut seed = self.first
  Iter(() => {
    if seed > self.first {
      self.note("seeds gone through")
    }
    guard seed < self.first + self.many else { return None }
    seed += 1
    Some(seed - 1)
  })
}

///|
/// `has_to`: what has to have come about at least once, so that the check has compared anything.
fn Tries::ends(self : Tries, has_to : Array[String]) -> Unit raise {
  if self.told {
    for what, n in self.tally {
      println("TALLY \{self.name} \{what} = \{n}")
    }
  }
  let through = self.tally.get("seeds gone through").unwrap_or(0)
  guard through == self.many else {
    fail("\{self.name}: of \{self.many} seeds \{through} were gone through")
  }
  guard self.wrong is [] else {
    fail(
      "\{self.name}: \{self.wrong.length()} of \{self.many} seeds from \{self.first} on are wrong\n\{self.wrong[:if self.wrong.length() < 5 { self.wrong.length() } else { 5 }].to_owned().join("\n")}",
    )
  }
  guard self.many >= 60 else { return }
  for what in has_to {
    guard self.tally.contains(what) else {
      fail("\{self.name}: of \{self.many} seeds none was \{what}")
    }
  }
}

///|
/// Everything that comes of an order in which each comes after those that `late(j, i)` says have to
/// come before it. `does`: what one order comes to.
fn every_order(
  many : Int32,
  before : (Int32, Int32) -> Bool,
  does : (Array[Int32]) -> String,
) -> Array[String] {
  let out : Map[String, Unit] = Map([])
  let line : Array[Int32] = []
  let used = Array::make(many, false)
  fn go() {
    if line.length() == many {
      out[does(line)] = ()
      return
    }
    for i in 0..<many {
      guard !used[i] else { continue }
      let mut late = false
      for j in 0..<many {
        if !used[j] && j != i && before(j, i) {
          late = true
        }
      }
      guard !late else { continue }
      used[i] = true
      line.push(i)
      go()
      ignore(line.pop())
      used[i] = false
    }
  }
  go()
  out.keys().collect()
}

///|
#derive(Eq)
priv enum Cell_ {
  N(Int64)
  T(String)
}

///|
/// The rows by hand: what each cell holds, by the name of the row and its own. That a row is there is a
/// cell as well. `born`: with what a new one was born, where it has been changed since. `keys`: which row
/// has which key. `totals`: what is told by many rows, by its name.
priv struct Rows_ {
  cells : Map[String, Cell_]
  born : Map[String, Cell_]
  keys : Map[String, String]
  totals : Map[String, Int64]
}

///|
/// What a rule is, as it is written, when these have been done before it. `rule`: two causes of one rule
/// have the same. `alike`: what has caused it has no say in what it does. `set`: the set it goes through,
/// where new rows are in it as well. `takes`: it takes the row with this key, or makes it where there is none;
/// and whether its arms are gone through for the one it has made as well. `reads`: the totals it reads.
#derive(Eq)
priv struct Kind_ {
  rule : Int32
  alike : Bool
  set : String?
  takes : (String, Bool)?
  reads : Array[String]
}

///|
/// Those for which `of` holds, in the order that is said of them; `None` where it is not said of all.
fn in_one_line(
  many : Int32,
  before : (Int32, Int32) -> Bool,
  of : (Int32) -> Bool,
) -> Array[Int32]? {
  let line = Array::makei(many, j => j).filter(of)
  // Each after as many as come before it.
  let many_before = (i : Int32) => line.filter(j => before(j, i)).length()
  line.sort_by((a, b) => many_before(a).compare(many_before(b)))
  for a in 0..<line.length() {
    for b in (a + 1)..<line.length() {
      guard before(line[a], line[b]) else { return None }
    }
  }
  Some(line)
}

///|
/// Whether as much is done from `x` to `y` as from `u` to `v`: the same cells have come to the same, or have got
/// as much more.
fn same_change(x : Rows_, y : Rows_, u : Rows_, v : Rows_) -> Bool {
  let names : Map[String, Unit] = Map([])
  for one in [x, y, u, v] {
    for name, _ in one.cells {
      names[name] = ()
    }
  }
  names
  .keys()
  .all(name => {
    let (a, b) = (x.cells.get(name), y.cells.get(name))
    let (c, d) = (u.cells.get(name), v.cells.get(name))
    if a == b || c == d {
      return a == b && c == d
    }
    b == d ||
    (
      (a, b, c, d) is (Some(N(a)), Some(N(b)), Some(N(c)), Some(N(d))) &&
      b - a == d - c
    )
  })
}

///|
/// Why two of these rules have to say who is first, told by hand: by what each of them does to the rows, and
/// by what is written in it. Nothing of what the engine judges by is asked. It tells only where they do meet
/// with these rows; that they may meet with others is for the engine to say as well.
fn has_to_ask(
  many : Int32,
  before : (Int32, Int32) -> Bool,
  kind : (Int32, Array[Int32]) -> Kind_,
  after : (Array[Int32]) -> Rows_?,
) -> Array[String] {
  let out : Map[String, Unit] = Map([])
  let row_of = (name : String) => {
    match name.rev_find(" ") {
      Some(at) => name[:at].to_owned()
      None => name
    }
  }
  // The cells of these rows that are not the same in both.
  let differs = (x : Rows_, y : Rows_, of : (String) -> Bool) => {
    let rows : Map[String, Unit] = Map([])
    for one in [(x, y), (y, x)] {
      for name, cell in one.0.cells {
        if !name.has_suffix(" by") &&
          of(row_of(name)) &&
          one.1.cells.get(name) != Some(cell) {
          rows[row_of(name)] = ()
        }
      }
    }
    rows
  }
  let has = (x : Rows_, row : String) => x.cells.contains("\{row} st")
  let all = (_ : String) => true
  for a in 0..<many {
    for b in (a + 1)..<many {
      guard !before(a, b) && !before(b, a) else { continue }
      guard in_one_line(many, before, j => {
          j != a && j != b && (before(j, a) || before(j, b))
        })
        is Some(line) else {
        continue
      }
      let done = (more : Array[Int32]) => {
        let line = line.copy()
        line.append(more)
        after(line)
      }
      guard done([]) is Some(start) else { continue }
      let (kind_a, kind_b) = (kind(a, line), kind(b, line))
      // One of the two finds nothing of those that are only before the other. Where it would do something else
      // for them, it cannot be told in this way.
      let as_if_alone = (i : Int32, kind_i : Kind_) => {
        guard in_one_line(many, before, j => j != i && before(j, i))
          is Some(own) else {
          return false
        }
        if own.length() == line.length() {
          return true
        }
        guard kind(i, own) == kind_i &&
          after(own) is Some(saw) &&
          after([..own, i]) is Some(left) &&
          done([i]) is Some(there) else {
          return false
        }
        same_change(saw, left, start, there)
      }
      guard as_if_alone(a, kind_a) && as_if_alone(b, kind_b) else { continue }
      let same_rule = kind_a.rule == kind_b.rule
      // What one says must differ from the other only if it is asked of both orders.
      let (ab, ba) = (done([a, b]), done([b, a]))
      let same = match (ab, ba) {
        (None, None) => true
        (Some(ab), Some(ba)) => differs(ab, ba, all).is_empty()
        _ => false
      }
      if done([a]) is Some(a_) && done([b]) is Some(b_) {
        let (by_a, by_b) = (differs(start, a_, all), differs(start, b_, all))
        let both = by_a.keys().filter(row => by_b.contains(row)).to_array()
        if same_rule && both is [_, ..] && !same {
          out["one rule, two causes, one row: it is not the same whoever is first"] = ()
        }
        if !same_rule || !kind_a.alike {
          for
            one in [(kind_a, kind_b, a_, ab, b_), (kind_b, kind_a, b_, ba, a_)] {
            let (its, other, left, then, alone) = one
            // 1. One gives or takes away a key, and the other takes the row with it or makes it.
            if other.takes is Some((key, goes_on)) &&
              start.keys.get(key) != left.keys.get(key) {
              if !(its.takes is Some((k, _)) && k == key) {
                out["one takes or makes the row whose key another gives or takes away"] = ()
              } else if start.keys.get(key) is None &&
                left.keys.get(key) is Some(row) &&
                alone.keys.get(key) == Some(row) {
                let its_goes_on = its.takes is Some((_, true))
                let born = (x : Rows_) => {
                  let out = []
                  for name, cell in x.born {
                    if row_of(name) == row {
                      out.push((name, cell))
                    }
                  }
                  out
                }
                if born(left) != born(alone) {
                  out["both make the row, and not alike"] = ()
                } else if !(goes_on && its_goes_on) &&
                  ab is Some(ab) &&
                  ba is Some(ba) &&
                  !differs(ab, ba, r => r == row).is_empty() {
                  out["both make the row, and what is done to it after that is not alike"] = ()
                }
              }
            }
            // 2. One makes a row that is in the set of the other, which does something to it. Which set that
            // is may hang on what the first changes; then the other goes by what was there.
            let (first, second) = if physical_equal(left, a_) {
              (a, b)
            } else {
              (b, a)
            }
            let line = [..line, first]
            if other.set is Some(_) &&
              kind(second, line).set == other.set &&
              then is Some(then) {
              let new = (row : String) => has(left, row) && !has(start, row)
              if !differs(left, then, new).is_empty() {
                out["one makes a row that falls into the set of another"] = ()
              }
            }
          }
          // 3. Both add to a total that one of them reads.
          for name, was in start.totals {
            if a_.totals.get(name) != Some(was) &&
              b_.totals.get(name) != Some(was) &&
              (kind_a.reads.contains(name) || kind_b.reads.contains(name)) {
              out["both add to a total that one of them reads"] = ()
            }
          }
          // 4. Both bring a row to the same state or remove it, and it is not the same who is first.
          if !same {
            for row in both {
              let state = "\{row} st"
              if start.cells.get(state) is Some(was) &&
                a_.cells.get(state) == b_.cells.get(state) &&
                a_.cells.get(state) != Some(was) {
                out["both bring a row to one state, and it is not the same whoever is first"] = ()
              }
            }
          }
        }
      }
    }
  }
  out.keys().collect()
}

///|
/// What comes of the rules if each goes by what was there when the layer began and by what those have done
/// that are said to come before it, and nobody by what the others do. `after`: the rows once these have been
/// done, one after the other; `None` where one of them refuses. The answer: every one of these outcomes may
/// be meant, for it cannot be seen whether two that leave the same have both added or both set it. `None`
/// where one of them refuses, or where two make a row with one key: a cell "by" says who has made it, where
/// it is not found by others that would make it as well. Empty where nothing can be told.
fn put_together(
  many : Int32,
  before : (Int32, Int32) -> Bool,
  after : (Array[Int32]) -> Rows_?,
) -> Array[Map[String, Cell_]]? {
  put_together_of(Array::makei(many, i => i), before, after)
}

///|
/// Those that come before one, in an order that leaves what they leave where none of them sees another of whom
/// nothing is said: that is what this one finds. `None` where one of them refuses, `Some(None)` where there is no
/// such order.
fn left_by(
  these : Array[Int32],
  before : (Int32, Int32) -> Bool,
  after : (Array[Int32]) -> Rows_?,
) -> Array[Int32]?? {
  if in_one_line(these.length(), (a, b) => before(these[a], these[b]), _ => true)
    is Some(line) {
    return Some(Some(line.map(i => these[i])))
  }
  let all = []
  ignore(
    every_order(these.length(), (a, b) => before(these[a], these[b]), line => {
      all.push(line.map(i => these[i]))
      ""
    }),
  )
  guard put_together_of(these, before, after) is Some(at_once) else {
    return None
  }
  let left = all.map(line => after(line).map(rows => rows.cells))
  // Of several that it may be, it is the one that they come to whoever is first.
  let it = match at_once {
    [it] => it
    [_, ..] =>
      match left[0] {
        Some(it) if at_once.contains(it) && left.iter().all(x => x == Some(it)) =>
          it
        _ => return Some(None)
      }
    [] => return Some(None)
  }
  match left.search_by(x => x == Some(it)) {
    Some(at) => Some(Some(all[at]))
    None => Some(None)
  }
}

///|
/// Each after all those that are said to come before it.
fn[A] as_said(all : Array[A], before : (A, A) -> Bool) -> Array[A] {
  let left = all.copy()
  let out = []
  while left is [_, ..] {
    let next = left
      .search_by(x => !left.iter().any(y => before(y, x)))
      .unwrap_or(0)
    out.push(left.remove(next))
  }
  out
}

///|
fn put_together_of(
  these : Array[Int32],
  before : (Int32, Int32) -> Bool,
  after : (Array[Int32]) -> Rows_?,
) -> Array[Map[String, Cell_]]? {
  let start = after([])
  guard start is Some(start) else { return None }
  let found : Map[Int32, Array[Int32]] = Map([])
  // Of each rule and each cell it changes: what it saw, and what it leaves.
  let changes : Map[String, Array[(Int32, Cell_?, Cell_?)]] = Map([])
  let mut told = true
  for i in these {
    guard left_by(these.filter(j => j != i && before(j, i)), before, after)
      is Some(line) else {
      return None
    }
    guard line is Some(line) else {
      told = false
      continue
    }
    guard after(line) is Some(saw) else { return None }
    guard after([..line, i]) is Some(left) else { return None }
    found[i] = line
    let names : Map[String, Unit] = Map([])
    for name, _ in saw.cells {
      names[name] = ()
    }
    for name, _ in left.cells {
      names[name] = ()
    }
    for name, _ in names {
      let was = saw.cells.get(name)
      let is_ = left.cells.get(name)
      let was = if was is None { left.born.get(name) } else { was }
      if saw.cells.get(name) != is_ {
        changes.get_or_init(name, () => []).push((i, was, is_))
      }
    }
  }
  guard told else { return Some([]) }
  // Two that each make a row of their own with one key are refused, whatever else is not told.
  for name, all in changes {
    if name.has_suffix(" by") &&
      all
      .iter()
      .any(x => {
        all
        .iter()
        .any(y => {
          x.0 != y.0 && !before(x.0, y.0) && !before(y.0, x.0) && x.2 != y.2
        })
      }) {
      return None
    }
  }
  let mut out = [start.cells]
  for name, all in changes {
    // They are listed as they are declared, and that need not be the order that is said.
    let all = as_said(all, (a, b) => before(a.0, b.0))
    let last = all[all.length() - 1]
    let mut in_line = true
    for a in 0..<all.length() {
      for b in (a + 1)..<all.length() {
        if !before(all[a].0, all[b].0) {
          in_line = false
        }
      }
    }
    let may : Array[Cell_?] = []
    if in_line {
      may.push(last.2)
    } else {
      // Where one that comes after another adds to what that has left, they add.
      let adds = all
        .iter()
        .any(x => {
          all
          .iter()
          .any(y => {
            x.0 != y.0 &&
            found[x.0] == found[y.0] &&
            after([..found[x.0], x.0, y.0]) is Some(both) &&
            (x.1, x.2, y.2, both.cells.get(name))
            is (Some(N(was)), Some(N(one)), Some(N(other)), Some(N(two))) &&
            one == other &&
            one != was &&
            two == one + other - was
          })
        })
      if !adds && all.iter().all(x => x.2 == last.2) {
        may.push(last.2)
      }
      // Whoever has added has added to what the others have.
      let base = match start.cells.get(name) {
        None => all[0].1
        some => some
      }
      if base is Some(N(base)) &&
        all.iter().all(x => x.1 is Some(N(_)) && x.2 is Some(N(_))) {
        let sum = all.fold(init=base, (sum, x) => {
          guard x.1 is Some(N(was)) && x.2 is Some(N(is_)) else { sum }
          sum + is_ - was
        })
        if !may.contains(Some(N(sum))) {
          may.push(Some(N(sum)))
        }
      }
    }
    guard may is [_, ..] && out.length() * may.length() <= 64 else {
      return Some([])
    }
    let next = []
    for cells in out {
      for value in may {
        let cells = cells.copy()
        match value {
          Some(value) => cells[name] = value
          None => cells.remove(name)
        }
        next.push(cells)
      }
    }
    out = next
  }
  Some(out)
}
