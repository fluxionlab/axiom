// Random rules over three levels, a house, its two flats and the lamps at them: totals of totals, the
// greatest, columns looked up, references followed, and rows that are numbered when they are made.

///|
struct House {
  max : @m.Field[House, Int64, @m.Mutable]
  peak : @m.Field[House, Int64?, @m.Derived]
}

///|
let house_pen : @m.Pen[House] = @m.pen(@m.name("House"), c => {
  max: c.mutable("max", @m.int),
  peak: c.derived("peak", @m.opt(@m.int)),
})

///|
let house : @m.Entity[House] = house_pen.entity()

///|
struct Flat {
  house : @m.Field[Flat, @m.Id[House], @m.Link]
  lim : @m.Field[Flat, Int64, @m.Mutable]
  nr : @m.Field[Flat, Int64, @m.Fixed]
  cnt : @m.Field[Flat, Int64, @m.Derived]
  sum : @m.Field[Flat, Int64, @m.Derived]
  top : @m.Field[Flat, Int64?, @m.Derived]
}

///|
let flat_pen : @m.Pen[Flat] = @m.pen(@m.name("Flat"), c => {
  house: c.refers("house_id", house.name),
  lim: c.mutable("lim", @m.int),
  nr: c.col("nr", @m.int),
  cnt: c.derived("cnt", @m.int),
  sum: c.derived("sum", @m.int),
  top: c.derived("top", @m.opt(@m.int)),
})

///|
let flat : @m.Entity[Flat] = flat_pen.entity()

///|
struct Lamp {
  flat : @m.Field[Lamp, @m.Id[Flat], @m.Link]
  k : @m.Field[Lamp, Int64, @m.Mutable]
  n : @m.Field[Lamp, Int64, @m.Mutable]
  st : @m.Field[Lamp, St, @m.Staged]
  lim : @m.Field[Lamp, Int64, @m.Derived]
  cnt : @m.Field[Lamp, Int64, @m.Derived]
  /// Which one of its flat.
  no : @m.Field[Lamp, Int64, @m.Stamped]
}

///|
let lamp_pen : @m.Pen[Lamp] = @m.pen(
  @m.name("Lamp"),
  c => {
    let flat = c.refers("flat_id", flat.name)
    {
      flat,
      k: c.mutable("k", @m.int),
      n: c.mutable("n", @m.int),
      st: c.state("st", all=all_st, born=[P]),
      lim: c.derived("lim", @m.int),
      cnt: c.derived("cnt", @m.int),
      no: c.sequence("no", within=[flat.col()]),
    }
  },
  keys=c => [@m.key([c.k.col()], or_refuse=no)],
)

///|
let lamp : @m.Entity[Lamp] = lamp_pen.entity()

///|
struct Call {
  house : @m.Field[Call, @m.Id[House], @m.Told]
  a : @m.Field[Call, @m.Id[Flat], @m.Told]
  b : @m.Field[Call, @m.Id[Flat], @m.Told]
  s : @m.Field[Call, @m.Id[Lamp], @m.Told]
  t : @m.Field[Call, @m.Id[Lamp], @m.Told]
  u : @m.Field[Call, @m.Id[Lamp], @m.Told]
}

///|
let ask_all : @m.Interaction[Call, Unit, @m.System] = @m.interaction(
  "Call",
  who=@m.system,
  outcome=@m.done(),
  i => {
    house: i.arg_id("house_id", house.name, @m.anyones()),
    a: i.arg_id("a_id", flat.name, @m.anyones().on_its_own(why="any")),
    b: i.arg_id("b_id", flat.name, @m.anyones().on_its_own(why="any")),
    s: i.arg_id("s_id", lamp.name, @m.anyones().on_its_own(why="any")),
    t: i.arg_id("t_id", lamp.name, @m.anyones().on_its_own(why="any")),
    u: i.arg_id("u_id", lamp.name, @m.anyones().on_its_own(why="any")),
  },
)

///|
/// Which row or rows: the house, a flat, a lamp, all lamps of a flat (one after the other, or all of
/// them alike), a new lamp in a flat, the lamp with this k.
#derive(Eq)
priv enum Where {
  House_
  Flat_(Int32)
  Lamp_(Int32)
  Lamps_(Int32, Bool)
  NewAt(Int32)
  WithK(Int64)
}

///|
/// What to write: a number, one more, or what is read there.
#derive(Eq)
priv enum What {
  Is(Int64)
  OneUp
  ReadOf(Int32)
}

///|
priv struct OnLevel {
  where_ : Where
  asks : (Int32, Int64)?
  what : What
  move_ : Int32
  to_k : Int64
  place : Int32?
}

///|
let level_names : Array[Array[String]] = [
  ["max", "peak"],
  ["lim", "sum", "cnt", "top", "house.max", "house.peak"],
  [
    "n", "lim*", "cnt*", "flat.lim", "flat.sum", "flat.house.max", "flat.house.peak",
  ],
]

///|
fn Where::level(self : Where) -> Int32 {
  match self {
    House_ => 0
    Flat_(_) | NewAt(_) => 1
    _ => 2
  }
}

///|
fn OnLevel::t(self : OnLevel) -> String {
  let l = self.where_.level()
  let on = match self.where_ {
    House_ => "house"
    Flat_(i) => "flat \{i}"
    Lamp_(i) => "lamp \{i}"
    Lamps_(i, turns) => "lamps of \{i}\{if turns { " in turn" } else { "" }}"
    NewAt(i) => "new at \{i}"
    WithK(k) => "the lamp with k=\{k}"
  }
  "\{on} \{match self.asks { Some((i, x)) => "\{level_names[l][i]}<\{x}"; None => "all" }} ? " +
  (if self.move_ == 1 {
    "take"
  } else if self.move_ == 2 {
    "drop"
  } else if self.move_ == 3 {
    "gone"
  } else if self.move_ == 4 {
    "k:=\{self.to_k}"
  } else {
    match self.what {
      Is(x) => ":=\{x}"
      OneUp => "+1"
      ReadOf(i) => ":=\{level_names[l][i]}"
    }
  }) +
  (if self.place is Some(p) { " @\{p}" } else { "" })
}

///|
/// Of which level the rows are that it writes: a new lamp is one of the lamps.
fn OnLevel::writes(self : OnLevel) -> Int32 {
  match self.where_ {
    House_ => 0
    Flat_(_) => 1
    _ => 2
  }
}

///|
/// By the rows of which levels it goes. A total goes by the rows it is of, and what is looked up by those it is looked up
/// from.
fn OnLevel::goes_by(self : OnLevel) -> Array[Int32] {
  let of = [[0, 1], [1, 2, 2, 2, 0, 1], [2, 1, 2, 1, 2, 0, 1]][self.where_.level()]
  let out = []
  if self.asks is Some((n, _)) {
    out.push(of[n])
  }
  if self.what is ReadOf(n) && self.move_ == 0 {
    out.push(of[n])
  }
  out
}

///|
/// Where it stands among these, in the rows of each level where it meets another: one of the two writes them.
fn[H] OnLevel::in_line(
  self : OnLevel,
  nth : Int32,
  among : Array[(Int32, OnLevel)],
  cases : @m.Cases[H, Call],
) -> @m.Cases[H, Call] {
  guard self.place is Some(place) else { cases }
  let own = self.writes()
  let others = among.filter(one => one.0 != nth).map(one => one.1)
  let met = [0, 1, 2].filter(l => {
    if l == own {
      others.any(one => one.writes() == l || one.goes_by().contains(l))
    } else {
      self.goes_by().contains(l) && others.any(one => one.writes() == l)
    }
  })
  let mut cases = cases
  for l in (if met is [] { [own] } else { met }) {
    cases = match l {
      0 => house_pen.in_turn(place~, cases)
      1 => flat_pen.in_turn(place~, cases)
      _ => lamp_pen.in_turn(place~, cases)
    }
  }
  cases
}

///|
/// `among`: all the rules, this one too.
fn OnLevel::step(
  self : OnLevel,
  i : Call,
  nth : Int32,
  among : Array[(Int32, OnLevel)],
) -> @m.Step[Call] {
  let (h, d, s) = (house.f, flat.f, lamp.f)
  let of_house = (x : @m.Host[House, Call], n : Int32) => {
    match n {
      0 => x[h.max]
      _ => x[h.peak].or(int_(0L))
    }
  }
  let of_flat = (x : @m.Host[Flat, Call], n : Int32) => {
    match n {
      0 => x[d.lim]
      1 => x[d.sum]
      2 => x[d.cnt]
      3 => x[d.top].or(int_(0L))
      4 => x[d.house.then(h.max)]
      _ => x[d.house.then(h.peak)].or(int_(0L))
    }
  }
  let of_lamp = (x : @m.Host[Lamp, Call], n : Int32) => {
    match n {
      0 => x[s.n]
      1 => x[s.lim]
      2 => x[s.cnt]
      3 => x[s.flat.then(d.lim)]
      4 => x[s.flat.then(d.sum)]
      5 => x[s.flat.then(d.house).then(h.max)]
      _ => x[s.flat.then(d.house).then(h.peak)].or(int_(0L))
    }
  }
  let flat_of = (n : Int32) => if n == 0 { i.a } else { i.b }
  let lamp_of = (n : Int32) => [i.s, i.t, i.u][n]
  let lit = (x : @m.Host[Lamp, Call]) => {
    let ok = match self.asks {
      Some((n, c)) => of_lamp(x, n).less(int_(c))
      None => always()
    }
    let cases = match self.move_ {
      1 =>
        @m.when(
          ok & x[s.st].among([P]),
          lamp_pen.apply(x.moves(s.st, from=[P], to=H, or_refuse=no)),
        ).otherwise(@m.skip(why="no"))
      2 =>
        @m.when(
          ok & x[s.st].among([P, H]),
          lamp_pen.apply(x.moves(s.st, from=[P, H], to=D, or_refuse=no)),
        ).otherwise(@m.skip(why="no"))
      3 => @m.when(ok, lamp_pen.apply(x.remove())).otherwise(@m.skip(why="no"))
      4 =>
        @m.when(ok, lamp_pen.apply(x.set(s.k, int_(self.to_k)))).otherwise(
          @m.skip(why="no"),
        )
      _ =>
        @m.when(
          ok,
          lamp_pen.apply(
            x.set(
              s.n,
              match self.what {
                Is(c) => int_(c)
                OneUp => x[s.n] + int_(1L)
                ReadOf(n) => of_lamp(x, n)
              },
            ),
          ),
        ).otherwise(@m.skip(why="no"))
    }
    self.in_line(nth, among, cases)
  }
  match self.where_ {
    House_ =>
      @m.at(house, e => @m.by_id(e[i.house]), (x, _) => {
        self.in_line(
          nth,
          among,
          @m.when(
            match self.asks {
              Some((n, c)) => of_house(x, n).less(int_(c))
              None => always()
            },
            house_pen.apply(
              x.set(
                h.max,
                match self.what {
                  Is(c) => int_(c)
                  OneUp => x[h.max] + int_(1L)
                  ReadOf(n) => of_house(x, n)
                },
              ),
            ),
          ).otherwise(@m.skip(why="no")),
        )
      })
    Flat_(k) =>
      @m.at(flat, e => @m.by_id(e[flat_of(k)]), (x, _) => {
        self.in_line(
          nth,
          among,
          @m.when(
            match self.asks {
              Some((n, c)) => of_flat(x, n).less(int_(c))
              None => always()
            },
            flat_pen.apply(
              x.set(
                d.lim,
                match self.what {
                  Is(c) => int_(c)
                  OneUp => x[d.lim] + int_(1L)
                  ReadOf(n) => of_flat(x, n)
                },
              ),
            ),
          ).otherwise(@m.skip(why="no")),
        )
      })
    NewAt(k) =>
      @m.at(flat, e => @m.by_id(e[flat_of(k)]), (x, _) => {
        self.in_line(
          nth,
          among,
          @m.when(
            match self.asks {
              Some((n, c)) => of_flat(x, n).less(int_(c))
              None => always()
            },
            lamp_pen.births(_ => {
              [
                s.flat.from(x.id()),
                s.k.from(int_(10L + nth.to_int64())),
                s.n.from(
                  match self.what {
                    Is(c) => int_(c)
                    OneUp => int_(1L)
                    ReadOf(n) => of_flat(x, n)
                  },
                ),
                s.st.born(P),
              ]
            }),
          ).otherwise(@m.skip(why="no")),
        )
      })
    Lamp_(k) =>
      @m.at(lamp, e => @m.by_id(e[lamp_of(k)], missing=@m.skip(why="gone")), (
        x,
        _,
      ) => lit(x))
    WithK(k) =>
      @m.at(
        lamp,
        _ => @m.by_key([s.k.matches(int_(k))], missing=@m.skip(why="none")),
        (x, _) => lit(x),
      )
    Lamps_(k, true) =>
      @m.each(
        lamp,
        within=s.flat,
        of=e => e[flat_of(k)],
        if_none=None,
        through=lamp_pen.rows_in_turn(by=[s.k.rising()]),
        where_=(_, _) => always(),
        (x, _) => lit(x),
      )
    Lamps_(k, _) =>
      @m.each(
        lamp,
        within=s.flat,
        of=e => e[flat_of(k)],
        if_none=None,
        where_=(_, _) => always(),
        (x, _) => lit(x),
      )
  }
}

///|
fn[H, V] always() -> @m.Expr[H, V, Bool] {
  @m.lit(true)
}

///|
fn[H, V] int_(x : Int64) -> @m.Expr[H, V, Int64] {
  @m.lit(x)
}

///|
priv struct LampNow {
  of : Int32
  at : Int32
  mut k : Int64
  mut n : Int64
  mut st : String
  no : Int32
}

///|
priv struct HouseNow {
  mut max : Int64
  lim : FixedArray[Int64]
  /// The last number given in each flat.
  last : FixedArray[Int32]
  mut lamps : Array[LampNow]
}

///|
fn HouseNow::cnt(self : HouseNow, d : Int32) -> Int64 {
  self.lamps.filter(s => s.at == d && s.st == "h").length().to_int64()
}

///|
fn HouseNow::sum(self : HouseNow, d : Int32) -> Int64 {
  self.lamps
  .filter(s => s.at == d && s.st != "d")
  .fold(init=0L, (a, s) => a + s.n)
}

///|
fn HouseNow::read(
  self : HouseNow,
  level : Int32,
  d : Int32,
  n : Int32,
  own : Int64,
) -> Int64 {
  let peak = () => {
    if self.lim[0] > self.lim[1] {
      self.lim[0]
    } else {
      self.lim[1]
    }
  }
  let top = () => {
    let mut t : Int64? = None
    for s in self.lamps {
      if s.at == d && s.st != "d" && (t is None || s.n > t.unwrap()) {
        t = Some(s.n)
      }
    }
    t.unwrap_or(0L)
  }
  match (level, n) {
    (0, 0) => self.max
    (0, _) => peak()
    (1, 0) => self.lim[d]
    (1, 1) => self.sum(d)
    (1, 2) => self.cnt(d)
    (1, 3) => top()
    (1, 4) => self.max
    (1, _) => peak()
    (_, 0) => own
    (_, 1) | (_, 3) => self.lim[d]
    (_, 2) => self.cnt(d)
    (_, 4) => self.sum(d)
    (_, 5) => self.max
    _ => peak()
  }
}

///|
/// Two rows have one place in an order. Which is first is told by their ids, and those are not known here.
const BY_THE_IDS : String = "told by the ids"

///|
/// The rules one after the other, or why they stop.
fn house_after(
  rules : Array[(Int32, OnLevel)],
  lims : (Int64, Int64, Int64),
  lamps : Array[(Int32, Int64, String)],
) -> Result[HouseNow, String] {
  // One that is made here and taken away again: the engine stops, whoever is right.
  let mut undone = false
  let last : FixedArray[Int32] = [0, 0]
  let w : HouseNow = {
    max: lims.0,
    lim: [lims.1, lims.2],
    lamps: lamps.mapi((i, s) => {
      last[s.0] += 1
      { of: i, at: s.0, k: i.to_int64(), n: s.1, st: s.2, no: last[s.0], }
    }),
    last,
  }
  for one in rules {
    let r = one.1
    let l = r.where_.level()
    let ok = (d : Int32, own : Int64) => {
      match r.asks {
        Some((n, c)) => w.read(l, d, n, own) < c
        None => true
      }
    }
    let value = (d : Int32, own : Int64) => {
      match r.what {
        Is(c) => c
        OneUp => own + 1L
        ReadOf(n) => w.read(l, d, n, own)
      }
    }
    match r.where_ {
      House_ => if ok(0, 0L) { w.max = value(0, w.max) }
      Flat_(d) => if ok(d, 0L) { w.lim[d] = value(d, w.lim[d]) }
      NewAt(d) =>
        if ok(d, 0L) {
          last[d] += 1
          w.lamps.push({
            of: 10 + one.0,
            at: d,
            k: 10L + one.0.to_int64(),
            n: value(d, 0L),
            st: "p",
            no: last[d],
          })
        }
      Lamp_(_) | Lamps_(_, _) | WithK(_) => {
        let mine = w.lamps.filter(s => {
          match r.where_ {
            Lamp_(i) => s.of == i
            WithK(k) => s.k == k
            Lamps_(d, _) => s.at == d
            _ => false
          }
        })
        // Two that have the number at that moment: the key speaks.
        if r.where_ is WithK(_) && mine.length() > 1 {
          return Err("refused")
        }
        mine.sort_by((a, b) => a.k.compare(b.k))
        if r.where_ is Lamps_(_, true) &&
          mine.mapi((i, s) => i > 0 && mine[i - 1].k == s.k).contains(true) {
          return Err(BY_THE_IDS)
        }
        let told = (s : LampNow) => {
          (s, ok(s.at, s.n), if r.move_ == 0 { value(s.at, s.n) } else { 0L })
        }
        let put = (x : (LampNow, Bool, Int64)) => {
          let (s, yes, v) = x
          if yes {
            match r.move_ {
              1 => if s.st == "p" { s.st = "h" }
              2 => s.st = "d"
              3 if s.of >= 10 => undone = true
              3 => w.lamps = w.lamps.filter(z => z.of != s.of)
              4 => s.k = r.to_k
              _ => s.n = v
            }
          }
        }
        if r.where_ is Lamps_(_, true) {
          for s in mine {
            put(told(s))
          }
        } else {
          // All rows go by the same, and what comes of it is put down when all have been told.
          let all = mine.map(told)
          for x in all {
            put(x)
          }
        }
      }
    }
  }
  if undone {
    Err("refused")
  } else {
    Ok(w)
  }
}

///|
fn HouseNow::t(self : HouseNow) -> String {
  let w = self
  w.lamps.sort_by((a, b) => a.k.compare(b.k))
  if w.lamps.mapi((i, s) => i > 0 && w.lamps[i - 1].k == s.k).contains(true) {
    return "refused"
  }
  "\{w.max} | \{w.lim[0]}, \{w.lim[1]} | \{w.lamps.map(s => "\{s.k} \{s.n} \{s.st} \{s.no}").join(", ")}"
}

///|
fn HouseNow::cells(self : HouseNow) -> Rows_ {
  let w = self
  let cells : Map[String, Cell_] = Map([])
  let born : Map[String, Cell_] = Map([])
  let keys : Map[String, String] = Map([])
  let totals : Map[String, Int64] = Map([])
  cells["max"] = N(w.max)
  for d in 0..<2 {
    cells["lim \{d}"] = N(w.lim[d])
    totals["sum \{d}"] = w.sum(d)
    totals["cnt \{d}"] = w.cnt(d)
    totals["top \{d}"] = w.read(1, d, 3, 0L)
  }
  totals["peak"] = w.read(0, 0, 1, 0L)
  for s in w.lamps {
    cells["\{s.of} k"] = N(s.k)
    cells["\{s.of} n"] = N(s.n)
    cells["\{s.of} st"] = T(s.st)
    cells["\{s.of} no"] = T("\{s.no}")
    keys["\{s.k}"] = "\{s.of}"
  }
  { cells, born, keys, totals, }
}

///|
/// The totals this one reads, for the flats of the lamps it is about.
fn OnLevel::reads(self : OnLevel, w : HouseNow) -> Array[String] {
  let flats = match self.where_ {
    House_ => [0]
    Flat_(d) | NewAt(d) | Lamps_(d, _) => [d]
    Lamp_(i) => w.lamps.filter(s => s.of == i).map(s => s.at)
    WithK(k) => w.lamps.filter(s => s.k == k).map(s => s.at)
  }
  let out = []
  let read = (n : Int32) => {
    for d in flats {
      match (self.where_.level(), n) {
        (0, 1) | (1, 5) | (2, 6) => out.push("peak")
        (1, 1) | (2, 4) => out.push("sum \{d}")
        (1, 2) | (2, 2) => out.push("cnt \{d}")
        (1, 3) => out.push("top \{d}")
        _ => ()
      }
    }
  }
  if self.asks is Some((n, _)) {
    read(n)
  }
  if self.what is ReadOf(n) && self.move_ == 0 {
    read(n)
  }
  out
}

///|
/// What comes of it where nobody sees what the others do of whom nothing is said, empty where that is not
/// told; and why an order has to be asked for.
fn house_together(
  rules : Array[(Int32, OnLevel)],
  before : (Int32, Int32) -> Bool,
  lims : (Int64, Int64, Int64),
  lamps : Array[(Int32, Int64, String)],
) -> (Array[String], Array[String]) {
  let mut by_ids = false
  let after = (line : Array[Int32]) => {
    match house_after(line.map(i => rules[i]), lims, lamps) {
      Err(why) => {
        by_ids = by_ids || why == BY_THE_IDS
        None
      }
      Ok(w) => Some(w)
    }
  }
  let asks = has_to_ask(
    rules.length(),
    before,
    (i, line) => {
      let one = rules[i].1
      {
        rule: i,
        alike: false,
        set: if one.where_ is Lamps_(d, _) {
          Some("\{d}")
        } else {
          None
        },
        takes: None,
        reads: after(line).map_or([], w => one.reads(w)),
      }
    },
    line => after(line).map(w => w.cells()),
  )
  let all = put_together(rules.length(), before, line => {
    after(line).map(w => w.cells())
  })
  guard !by_ids else { return ([], []) }
  guard all is Some(all) else { return (["refused"], asks) }
  let all = all.map(cells => {
    let n = (name : String) => {
      if cells.get(name) is Some(N(n)) {
        n
      } else {
        0L
      }
    }
    let lamps = []
    for name, cell in cells {
      if name.strip_suffix(" st") is Some(of) &&
        cell is T(st) &&
        cells.get("\{of} no") is Some(T(no)) {
        lamps.push(LampNow::{
          of: 0,
          at: 0,
          k: n("\{of} k"),
          n: n("\{of} n"),
          st,
          no: @string.parse_int(no) catch {
            _ => abort("no number")
          },
        })
      }
    }
    let w : HouseNow = {
      max: n("max"),
      lim: [n("lim 0"), n("lim 1")],
      last: [0, 0],
      lamps,
    }
    w.t()
  })
  (all, asks)
}

///|
/// A house, its flats and the lamps at them, with these rules.
fn levels_module(rules : (@m.Wiring) -> Unit) -> @m.Module {
  let (h, d, s) = (house.f, flat.f, lamp.f)
  @m.module_(
    "levels",
    [house.part(), flat.part(), lamp.part(), ask_all.part()],
    wires=w => {
      w.compute(
        d.cnt,
        @m.count(lamp, by=s.flat, where_=x => x[s.st].among([H])),
      )
      w.compute(
        d.sum,
        @m.sum(lamp, by=s.flat, value=x => x[s.n], where_=x => {
          x[s.st].among([P, H])
        }),
      )
      w.compute(
        d.top,
        @m.latest(lamp, by=s.flat, value=x => x[s.n], order=x => x[s.n], where_=x => {
          x[s.st].among([P, H])
        }),
      )
      w.compute(
        h.peak,
        @m.latest(flat, by=d.house, value=x => x[d.lim], order=x => x[d.lim]),
      )
      w.compute(s.lim, @m.lookup(s.flat.then(d.lim)))
      w.compute(s.cnt, @m.lookup(s.flat.then(d.cnt)))
      rules(w)
    },
  )
}

///|
async fn house_by_engine(
  store : @app.Store,
  rules : Array[(Int32, OnLevel)],
  lims : (Int64, Int64, Int64),
  lamps : Array[(Int32, Int64, String)],
  tries? : Tries,
) -> (String, Bool) {
  let (h, d, s) = (house.f, flat.f, lamp.f)
  let m = levels_module(w => {
    w.when_asked(ask_all, (i, _) => rules.map(r => r.1.step(i, r.0, rules)))
  })
  let trial = opened([m], store)
  let house = trial.seed(house, [@trial.holds(h.max, lims.0)])
  let flats = [
    trial.seed(flat, [
      @trial.holds(d.house, house),
      @trial.holds(d.nr, 0L),
      @trial.holds(d.lim, lims.1),
    ]),
    trial.seed(flat, [
      @trial.holds(d.house, house),
      @trial.holds(d.nr, 1L),
      @trial.holds(d.lim, lims.2),
    ]),
  ]
  let ids = []
  for i, x in lamps {
    ids.push(
      trial.seed(lamp, [
        @trial.holds(s.flat, flats[x.0]),
        @trial.holds(s.k, i.to_int64()),
        @trial.holds(s.n, x.1),
        @trial.holds(s.st, St::of(x.2)),
      ]),
    )
  }
  let got = outcome(
    trial,
    async fn() {
      ignore(
        trial
        .app()
        .dispatch(ask_all, by=trial.door().system("c"), [
          ask_all.f.house.to(house),
          ask_all.f.a.to(flats[0]),
          ask_all.f.b.to(flats[1]),
          ask_all.f.s.to(ids[0]),
          ask_all.f.t.to(ids[1]),
          ask_all.f.u.to(ids[2]),
        ]),
      )
    },
    async fn() {
      let max = found(trial, "SELECT \"max\" FROM \{@names.table("House")}")
      let lims = found(
        trial,
        "SELECT \"lim\" FROM \{@names.table("Flat")} ORDER BY \"nr\"",
      )
      let lamps = found(
        trial,
        "SELECT \"k\", \"n\", \"st\", \"no\" FROM \{@names.table("Lamp")} ORDER BY \"k\"",
      )
      "\{max} | \{lims} | \{lamps}"
    },
  )
  let old = trial.layer_notes().any(n => n.contains("goes by what was"))
  let late = held_late(trial, tries?)
  trial.close()
  let got = if got == "made and removed" { "refused" } else { got }
  ("\{got}\{late}", old)
}

///|
async test "rules over three levels, at random" {
  let tries = Tries::new("levels")
  for seed in tries.seeds() {
    let dice = Dice::new(seed, 177UL)
    let said = dice.roll(3)
    let rules : Array[(Int32, OnLevel)] = Array::makei(2 + dice.roll(2), i => {
      let where_ = match dice.roll(11) {
        9 | 10 => WithK([0L, 1L, 2L, 5L, 10L, 11L, 12L][dice.roll(7)])
        0 => House_
        1 | 2 => Flat_(dice.roll(2))
        3 => NewAt(dice.roll(2))
        4 | 5 => Lamps_(dice.roll(2), dice.roll(4) != 0)
        _ => Lamp_(dice.roll(3))
      }
      let l = where_.level()
      let any = () => dice.roll(level_names[l].length())
      let asks = if dice.roll(2) == 0 {
        Some((any(), dice.roll(5).to_int64()))
      } else {
        None
      }
      let what = match dice.roll(5) {
        0 => Is(dice.roll(4).to_int64())
        1 | 2 => OneUp
        _ => ReadOf(any())
      }
      let move_ = if l == 2 {
        match dice.roll(9) {
          0 | 1 => 1
          2 => 2
          3 => 3
          4 | 5 if !(where_ is Lamps_(_, _)) => 4
          _ => 0
        }
      } else {
        0
      }
      (
        i,
        {
          where_,
          asks,
          what,
          move_,
          to_k: [0L, 1L, 5L, 5L, 10L, 11L, 12L][dice.roll(7)],
          place: if said == 0 {
            Some(i)
          } else if said == 1 && dice.roll(2) == 0 {
            Some(dice.roll(2))
          } else {
            None
          },
        },
      )
    })
    if dice.roll(2) == 0 {
      rules.rev_in_place()
    }
    let lims = (
      dice.roll(4).to_int64(),
      dice.roll(4).to_int64(),
      dice.roll(4).to_int64(),
    )
    let lamps = Array::makei(3, i => {
      (
        if i == 0 {
          0
        } else {
          dice.roll(2)
        },
        dice.roll(4).to_int64(),
        ["p", "p", "h", "d"][dice.roll(4)],
      )
    })
    let got = tries.on(store => {
      house_by_engine(store, rules, lims, lamps, tries~)
    })
    let before = (a, b) => {
      rules[a].1.place is Some(p) && rules[b].1.place is Some(q) && p < q
    }
    let hand = every_order(rules.length(), before, line => {
      match house_after(line.map(i => rules[i]), lims, lamps) {
        Ok(w) => w.t()
        Err(why) => why
      }
    })
    let show = "\{seed} [\{rules.map(r => r.1.t()).join("; ")}] \{lims.0} | \{lims.1}, \{lims.2} | \{lamps.mapi((i, s) => "\{i}@\{s.0} \{s.1} \{s.2}").join(", ")}"
    if hand.contains(BY_THE_IDS) && !got.0.contains("BROKEN") {
      tries.note("two rows at one place of an order")
      continue
    }
    let (together, asks) = house_together(rules, before, lims, lamps)
    ignore(
      tries.compare(
        got,
        hand,
        said=said == 0,
        // Of rows that all do alike it may be asked in which order they come.
        may_ask=rules.any(r => r.1.where_ is Lamps_(_, false)),
        together~,
        asks~,
        show,
      ),
    )
  }
  tries.ends([
    "all said: done", "free: done", "free: needs an order", "old read: done",
  ])
}

///|
async test "a row that is found only by what the one before has done" {
  // What it points at has to be held too, though nobody could see it from where the layer began.
  let act = (
    where_ : Where,
    what : What,
    move_ : Int32,
    to_k : Int64,
    place : Int32,
  ) => {
    ({ where_, asks: None, what, move_, to_k, place: Some(place), } : OnLevel)
  }
  let lamps = [(0, 1L, "p"), (0, 1L, "p"), (0, 1L, "p")]
  let one = async fn(name : String, rules : Array[OnLevel], expect : String) {
    on_both(name, expect, store => {
      house_by_engine(store, rules.mapi((i, r) => (i, r)), (7L, 2L, 3L), lamps).0
    })
  }
  one(
    "born, then in the set",
    [act(NewAt(1), Is(1L), 0, 0L, 0), act(Lamps_(1, true), ReadOf(5), 0, 0L, 1)],
    "7 | 2, 3 | 0 1 p 1, 1 1 p 2, 2 1 p 3, 10 7 p 1",
  )
  one(
    "born, then found by its number",
    [act(NewAt(1), Is(1L), 0, 0L, 0), act(WithK(10L), ReadOf(5), 0, 0L, 1)],
    "7 | 2, 3 | 0 1 p 1, 1 1 p 2, 2 1 p 3, 10 7 p 1",
  )
  one(
    "given a number, then found by it",
    [act(Lamp_(0), Is(0L), 4, 5L, 0), act(WithK(5L), ReadOf(5), 0, 0L, 1)],
    "7 | 2, 3 | 1 1 p 2, 2 1 p 3, 5 7 p 1",
  )
  one(
    "given a number, then found by it, one step up",
    [act(Lamp_(0), Is(0L), 4, 5L, 0), act(WithK(5L), ReadOf(3), 0, 0L, 1)],
    "7 | 2, 3 | 1 1 p 2, 2 1 p 3, 5 2 p 1",
  )
}
