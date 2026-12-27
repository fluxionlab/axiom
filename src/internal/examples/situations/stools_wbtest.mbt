// The stools of a hall: rules about them as data, so that they can be made up at random, and what
// they come to worked out by hand, without the engine.

///|
struct Hall {
  most : @m.Field[Hall, Int64, @m.Mutable]
  sum : @m.Field[Hall, Int64, @m.Derived]
  held : @m.Field[Hall, Int64, @m.Derived]
}

///|
let hall_pen : @m.Pen[Hall] = @m.pen(@m.name("Hall"), c => {
  most: c.mutable("most", @m.int),
  sum: c.derived("sum", @m.int),
  held: c.derived("held", @m.int),
})

///|
let hall : @m.Entity[Hall] = hall_pen.entity()

///|
struct Stool {
  hall : @m.Field[Stool, @m.Id[Hall], @m.Link]
  k : @m.Field[Stool, Int64, @m.Fixed]
  n : @m.Field[Stool, Int64, @m.Mutable]
  m : @m.Field[Stool, Int64, @m.Mutable]
  st : @m.Field[Stool, St, @m.Staged]
}

///|
let stool_pen : @m.Pen[Stool] = @m.pen(
  @m.name("Stool"),
  c => {
    hall: c.refers("hall_id", hall.name),
    k: c.col("k", @m.int),
    n: c.mutable("n", @m.int),
    m: c.mutable("m", @m.int),
    st: c.state("st", all=all_st, born=[P]),
  },
  keys=c => [@m.key([c.hall.col(), c.k.col()], or_refuse=no)],
)

///|
let stool : @m.Entity[Stool] = stool_pen.entity()

///|
struct Push {
  hall : @m.Field[Push, @m.Id[Hall], @m.Link]
  nth : @m.Field[Push, Int64, @m.Fixed]
  by : @m.Field[Push, Int64, @m.Fixed]
}

///|
let push__pen : @m.Pen[Push] = @m.pen(@m.name("Push"), c => {
  hall: c.refers("hall_id", hall.name),
  nth: c.col("nth", @m.int),
  by: c.col("by", @m.int),
})

///|
let push_ : @m.Entity[Push] = push__pen.entity()

///|
struct PushAll {
  hall : @m.Field[PushAll, @m.Id[Hall], @m.Told]
  by : @m.Field[PushAll, Array[Int64], @m.Told]
  rows : @m.Appends[PushAll, Push]
}

///|
let push_all : @m.Interaction[PushAll, Unit, @m.System] = @m.interaction(
  "PushAll",
  who=@m.system,
  outcome=@m.done(),
  i => {
    hall: i.arg_id("hall_id", hall.name, @m.anyones()),
    by: i.arg("by", @m.list(@m.int)),
    rows: i.appends(push_),
  },
  decide=(_, args, i) => {
    let all = args[i.by]
    Array::makei(all.length(), n => {
      push__pen.row(i.rows, [
        push_.f.hall.to(args[i.hall]),
        push_.f.nth.to(n.to_int64()),
        push_.f.by.to(all[n]),
      ])
    })
  },
)

///|
#derive(Eq)
priv enum C {
  All
  NLess(Int64)
  MLess(Int64)
  IsP
  KMost
  NBy
  Sum(Int64)
  Held(Int64)
  /// The hall, asked as one who may call, still counts, being one with fewer than so many held.
  Counts(Int64)
}

///|
#derive(Eq)
priv enum V {
  Lit(Int64)
  By
  K
  OtherOf
  Most
  TheSum
  Plus(Int64)
  PlusBy
}

///|
/// What becomes of a stool. `move_`: 0 it stays, 1 it is taken, 2 it is dropped, 3 it is removed.
priv struct Act {
  n : V?
  m : V?
  move_ : Int32
}

///|
/// Which stools: each of the hall (how many at most, whether there has to be one, only the old ones,
/// from the last one on), the one with this number (whether there has to be one), the same or a new
/// one; or the hall itself is told a number, or a new stool is made.
priv enum How {
  Each(Int32?, Bool, Bool, Bool)
  ByK(Int64, Bool)
  OrMake(Int64)
  Most_(V)
  New_(Int64)
}

///|
priv struct R {
  how : How
  cond : C
  yes : Act
  other : Act?
  place : Int32?
}

///|
fn C::t(self : C) -> String {
  match self {
    All => "all"
    NLess(x) => "n<\{x}"
    MLess(x) => "m<\{x}"
    IsP => "free"
    KMost => "k<most"
    NBy => "n<by"
    Sum(x) => "sum<\{x}"
    Held(x) => "held<\{x}"
    Counts(x) => "counts, held<\{x}"
  }
}

///|
fn V::t(self : V) -> String {
  match self {
    Lit(x) => "\{x}"
    By => "by"
    K => "k"
    OtherOf => "other"
    Most => "most"
    TheSum => "sum"
    Plus(x) => "+\{x}"
    PlusBy => "+by"
  }
}

///|
fn Act::t(self : Act) -> String {
  let out = []
  if self.n is Some(v) {
    out.push("n:=\{v.t()}")
  }
  if self.m is Some(v) {
    out.push("m:=\{v.t()}")
  }
  match self.move_ {
    1 => out.push("take")
    2 => out.push("drop")
    3 => out.push("gone")
    _ => ()
  }
  out.join(",")
}

///|
fn R::t(self : R) -> String {
  let body = "\{self.cond.t()} ? \{self.yes.t()}" +
    (if self.other is Some(o) { " : \{o.t()}" } else { "" })
  let how = match self.how {
    Each(take, must, old, falling) =>
      "each" +
      (if take is Some(n) { " take \{n}" } else { "" }) +
      (if must { " must" } else { "" }) +
      (if old { " old" } else { "" }) +
      (if falling { " falling" } else { "" }) +
      " \{body}"
    ByK(k, must) => "at \{k}" + (if must { " must" } else { "" }) + " \{body}"
    OrMake(k) => "make \{k} \{body}"
    Most_(v) => "most:=\{v.t()}"
    New_(i) => "new +\{i}"
  }
  how + (if self.place is Some(p) { " @\{p}" } else { "" })
}

///|
type SH = @m.Host[Stool, Push]

///|
type SE = @m.Event[Stool, Push]

///|
fn V::ex(
  self : V,
  x : SH,
  e : SE,
  mine : @m.Field[Stool, Int64, @m.Mutable],
  other : @m.Field[Stool, Int64, @m.Mutable],
) -> @m.Expr[Stool, Push, Int64] {
  match self {
    Lit(n) => @m.lit(n)
    By => e[push_.f.by]
    K => x[stool.f.k]
    OtherOf => x[other]
    Most => x[stool.f.hall.then(hall.f.most)]
    TheSum => x[stool.f.hall.then(hall.f.sum)]
    Plus(n) => x[mine] + @m.lit(n)
    PlusBy => x[mine] + e[push_.f.by]
  }
}

///|
fn Act::ex(self : Act, x : SH, e : SE) -> @m.Then[Stool, Push] {
  let f = stool.f
  let all = []
  match self.move_ {
    1 => all.push(x.moves(f.st, from=[P], to=H, or_refuse=no))
    2 => all.push(x.moves(f.st, from=[P, H], to=D, or_refuse=no))
    3 => all.push(x.remove())
    _ => ()
  }
  if self.move_ != 3 {
    if self.n is Some(v) {
      all.push(x.set(f.n, v.ex(x, e, f.n, f.m)))
    }
    if self.m is Some(v) {
      all.push(x.set(f.m, v.ex(x, e, f.m, f.n)))
    }
  }
  stool_pen.apply(all[0], more=all[1:].to_owned())
}

///|
let nobody_in : @m.Refusal = @m.refusal("nobody_in")

///|
/// A hall counts as long as it has room for one, and here only with fewer than so many held.
fn keeper(held : Int64) -> @m.Who[Hall] {
  @m.callers("keeper", of=hall, live=me => {
    [(me[hall.f.most].at_least(@m.lit(1L)), nobody_in)]
  }).only(
    "fewer_than_\{held}_held",
    me => me[hall.f.held].less(@m.lit(held)),
    or_refuse=nobody_in,
  )
}

///|
/// Asked by the arm of a rule, and never by a set.
fn C::by_arm(self : C) -> Bool {
  self is (Sum(_) | Held(_) | Counts(_))
}

///|
fn C::ex(self : C, x : SH, e : SE) -> @m.Expr[Stool, Push, Bool] {
  let f = stool.f
  match self {
    All => @m.lit(true)
    NLess(n) => x[f.n].less(@m.lit(n))
    MLess(n) => x[f.m].less(@m.lit(n))
    IsP => x[f.st].among([P])
    KMost => x[f.k].less(e[push_.f.hall.then(hall.f.most)])
    NBy => x[f.n].less(e[push_.f.by])
    Sum(n) => x[f.hall.then(hall.f.sum)].less(@m.lit(n))
    Held(n) => x[f.hall.then(hall.f.held)].less(@m.lit(n))
    Counts(n) => keeper(n).is_live(x[f.hall])
  }
}

///|
fn C::raw(
  self : C,
  x : @m.Raw[Stool, Push],
  e : SE,
) -> @m.Expr[Stool, Push, Bool] {
  let f = stool.f
  match self {
    NLess(n) => x[f.n].less(@m.lit(n))
    MLess(n) => x[f.m].less(@m.lit(n))
    IsP => x[f.st].among([P])
    KMost => x[f.k].less(e[push_.f.hall.then(hall.f.most)])
    NBy => x[f.n].less(e[push_.f.by])
    _ => @m.lit(true)
  }
}

///|
fn R::on_set(self : R, set : Bool) -> Bool {
  guard self.how is Each(take, must, _, _) &&
    self.other is None &&
    !self.cond.by_arm() else {
    return false
  }
  set || take is Some(_) || must
}

///|
/// It goes by how many stools the hall is to have at most, or tells it.
fn R::by_most(self : R) -> Bool {
  self.how is Most_(_) ||
  self.cond is (KMost | Counts(_)) ||
  [Some(self.yes), self.other].any(act => {
    act is Some({ n: Some(Most), .. } | { m: Some(Most), .. })
  })
}

///|
/// Where it stands among these. What they meet in is the stools, and what is counted of them; and for those that tell or
/// read how many there may be the hall as well, if one of these tells it.
fn[H] R::in_line(
  self : R,
  among : Array[R],
  e : @m.Event[H, Push],
  cases : @m.Cases[H, Push],
) -> @m.Cases[H, Push] {
  guard self.place is Some(place) else { cases }
  let by = [e[push_.f.nth].first_least()]
  let cases = if self.how is Most_(v) && !(v is TheSum) {
    cases
  } else {
    stool_pen.in_turn(place~, by~, cases)
  }
  if self.by_most() && among.any(one => one.how is Most_(_)) {
    hall_pen.in_turn(place~, by~, cases)
  } else {
    cases
  }
}

///|
/// `among`: all the rules, if there are others than this one.
fn R::step(self : R, set : Bool, among~ : Array[R] = [self]) -> @m.Step[Push] {
  let f = stool.f
  let cases = (x : SH, e : SE) => {
    let cases = match self.other {
      Some(o) =>
        @m.when(self.cond.ex(x, e), self.yes.ex(x, e)).otherwise(o.ex(x, e))
      None =>
        if self.cond is All || self.on_set(set) {
          @m.always(self.yes.ex(x, e))
        } else {
          @m.when(self.cond.ex(x, e), self.yes.ex(x, e)).otherwise(
            @m.skip(why="no"),
          )
        }
    }
    self.in_line(among, e, cases)
  }
  let key = (k : Int64, e : SE) => {
    [f.hall.matches(e[push_.f.hall]), f.k.matches(@m.lit(k))]
  }
  let on_hall = (
    go : (@m.Host[Hall, Push], @m.Event[Hall, Push]) -> @m.Then[Hall, Push],
  ) => {
    @m.at(hall, e => @m.by_id(e[push_.f.hall]), (x, e) => {
      self.in_line(among, e, @m.always(go(x, e)))
    })
  }
  match self.how {
    Each(take, must, old, falling) => {
      let on_set = self.on_set(set)
      let by = if falling { f.k.falling() } else { f.k.rising() }
      let rows = if old { @m.OnlyOld } else { @m.WithNew }
      @m.each(
        stool,
        within=f.hall,
        of=e => e[push_.f.hall],
        if_none=if must { Some(no) } else { None },
        where_=(d, e) => if on_set { self.cond.raw(d, e) } else { @m.lit(true) },
        through=match take {
          Some(n) => @m.only_first(n, by~)
          None => stool_pen.rows_in_turn(by=[by])
        },
        rows~,
        cases,
      )
    }
    ByK(k, must) =>
      @m.at(
        stool,
        e => {
          @m.by_key(
            key(k, e),
            missing=if must { @m.refuse(no) } else { @m.skip(why="none") },
          )
        },
        cases,
      )
    OrMake(k) =>
      @m.at(
        stool,
        e => {
          stool_pen.or_born(key(k, e), [
            f.n.from(@m.lit(0L)),
            f.m.from(@m.lit(0L)),
            f.st.born(P),
          ])
        },
        cases,
      )
    Most_(v) =>
      on_hall((x, e) => {
        hall_pen.apply(
          x.set(
            hall.f.most,
            match v {
              Lit(n) => @m.lit(n)
              By => e[push_.f.by]
              TheSum => x[hall.f.sum]
              _ => x[hall.f.most] + @m.lit(1L)
            },
          ),
        )
      })
    New_(i) =>
      on_hall((x, e) => {
        stool_pen.births(_ => {
          [
            f.hall.from(x.id()),
            f.k.from(e[push_.f.nth] + @m.lit(6L + i * 10L)),
            f.n.from(@m.lit(0L)),
            f.m.from(@m.lit(0L)),
            f.st.born(P),
          ]
        })
      })
  }
}

///|
/// A row by hand: k, n, m, the state, and whether this dispatch has brought it there or has made it.
priv struct Row_ {
  k : Int64
  mut n : Int64
  mut m : Int64
  mut st : String
  mut here : String
  made : Bool
  /// Which turn has made it as a row of its own, whether there is one with its number or not.
  mut by : String
  mut gone : Bool
  /// Whether its two numbers are told by what is written in the rules, whatever the rows that were there and the
  /// payload say: it is born with it, or is given it later.
  mut sure_n : Bool
  mut sure_m : Bool
}

///|
/// Which transition it is: where it goes and what is written along.
fn Act::way(self : Act) -> String {
  "\{self.move_} \{self.n is Some(_)} \{self.m is Some(_)}"
}

///|
/// `few`: only the rows that are held count in the sum.
priv struct World {
  mut rows : Array[Row_]
  mut most : Int64
  few : Bool
}

///|
priv suberror No_ {
  No_
}

///|
fn World::val(self : World, v : V, r : Row_, by : Int64, on_n : Bool) -> Int64 {
  match v {
    Lit(n) => n
    By => by
    K => r.k
    OtherOf => if on_n { r.m } else { r.n }
    Most => self.most
    TheSum => self.sum()
    Plus(n) => (if on_n { r.n } else { r.m }) + n
    PlusBy => (if on_n { r.n } else { r.m }) + by
  }
}

///|
fn World::sum(self : World) -> Int64 {
  self.rows.fold(init=0L, (s, r) => {
    if r.st == "d" || (self.few && r.st != "h") {
      s
    } else {
      s + r.n
    }
  })
}

///|
fn World::held(self : World) -> Int64 {
  self.rows.filter(r => r.st == "h").length().to_int64()
}

///|
fn World::is_(self : World, c : C, r : Row_, by : Int64) -> Bool {
  match c {
    All => true
    NLess(x) => r.n < x
    MLess(x) => r.m < x
    IsP => r.st == "p"
    KMost => r.k < self.most
    NBy => r.n < by
    Sum(x) => self.sum() < x
    Held(x) => self.held() < x
    Counts(x) => self.most >= 1L && self.held() < x
  }
}

///|
/// Whether it is told by what is written in the rules, and by the number of the stool, which never changes.
fn V::sure(self : V, r : Row_, on_n : Bool) -> Bool {
  match self {
    Lit(_) | K => true
    OtherOf => if on_n { r.sure_m } else { r.sure_n }
    Plus(_) => if on_n { r.sure_n } else { r.sure_m }
    By | Most | TheSum | PlusBy => false
  }
}

///|
/// The same of whether the condition holds. The state may be gone by as well, and so may the number that whoever
/// has caused it has: it stands in a column that never changes.
fn C::sure(self : C, r : Row_) -> Bool {
  match self {
    All | IsP => true
    NLess(_) | NBy => r.sure_n
    MLess(_) => r.sure_m
    KMost | Sum(_) | Held(_) | Counts(_) => false
  }
}

///|
/// The rows this one comes to, a new one among them where it makes one.
fn World::comes_to(self : World, how : How) -> Array[Row_] {
  match how {
    Each(_, _, old, _) => self.rows.filter(r => !(old && r.made))
    ByK(k, _) => self.rows.filter(r => r.k == k)
    OrMake(k) =>
      match self.rows.filter(r => r.k == k) {
        [] =>
          [
            {
              k,
              n: 0L,
              m: 0L,
              st: "p",
              here: "",
              made: true,
              by: "",
              gone: false,
              sure_n: true,
              sure_m: true,
            },
          ]
        found => found
      }
    Most_(_) | New_(_) => []
  }
}

///|
/// Whether it may be that this arm is done to one of them, the first arm or the other: it is not where what is
/// written in the rules says that the condition holds, or that it does not, for each of them. `by`: the number that
/// the one that causes it has.
fn World::may_do(self : World, one : R, first : Bool, by : Int64) -> Bool {
  one.how is (Most_(_) | New_(_)) ||
  self
  .comes_to(one.how)
  .any(r => !one.cond.sure(r) || self.is_(one.cond, r, by) == first)
}

///|
fn World::act(self : World, a : Act, r : Row_, by : Int64) -> Unit raise No_ {
  let n = if a.n is Some(v) { self.val(v, r, by, true) } else { r.n }
  let m = if a.m is Some(v) { self.val(v, r, by, false) } else { r.m }
  let sure_n = if a.n is Some(v) { v.sure(r, true) } else { r.sure_n }
  let sure_m = if a.m is Some(v) { v.sure(r, false) } else { r.sure_m }
  match a.move_ {
    // Reached already only where the same transition has brought it there.
    1 =>
      if r.st == "p" {
        r.st = "h"
        r.here = a.way()
      } else if r.st == "h" && r.here == a.way() {
        return
      } else {
        raise No_
      }
    2 =>
      if r.st == "p" || r.st == "h" {
        r.st = "d"
        r.here = a.way()
      } else if r.here == a.way() {
        return
      } else {
        raise No_
      }
    3 => {
      if r.made {
        raise No_
      }
      r.gone = true
      self.rows = self.rows.filter(r => !r.gone)
      return
    }
    _ => ()
  }
  r.n = n
  r.m = m
  r.sure_n = sure_n
  r.sure_m = sure_m
}

///|
fn World::does(
  self : World,
  one : R,
  nth : Int64,
  by : Int64,
) -> Unit raise No_ {
  // Where the numbers have a say in which arm it is, or in how many rows are taken before this one, what either
  // arm writes is told by them as well.
  let told = one.how is Each(Some(_), _, _, _)
  let body = (r : Row_) => {
    let sure = one.cond.sure(r) && !told
    if self.is_(one.cond, r, by) {
      self.act(one.yes, r, by)
    } else if one.other is Some(o) {
      self.act(o, r, by)
    }
    if !sure {
      for a in [Some(one.yes), one.other] {
        guard a is Some(a) && a.move_ != 3 else { continue }
        r.sure_n = r.sure_n && a.n is None
        r.sure_m = r.sure_m && a.m is None
      }
    }
  }
  match one.how {
    Most_(v) =>
      self.most = match v {
        Lit(n) => n
        By => by
        TheSum => self.sum()
        _ => self.most + 1L
      }
    New_(i) => {
      let k = nth + 6L + i * 10L
      if self.rows.any(r => r.k == k) {
        raise No_
      }
      self.rows.push({
        k,
        n: 0L,
        m: 0L,
        st: "p",
        here: "",
        made: true,
        by: "",
        gone: false,
        sure_n: true,
        sure_m: true,
      })
    }
    ByK(k, must) =>
      match self.rows.search_by(r => r.k == k) {
        Some(i) => body(self.rows[i])
        None => if must { raise No_ }
      }
    OrMake(k) => {
      if !self.rows.any(r => r.k == k) {
        self.rows.push({
          k,
          n: 0L,
          m: 0L,
          st: "p",
          here: "",
          made: true,
          by: "",
          gone: false,
          sure_n: true,
          sure_m: true,
        })
      }
      body(self.rows.iter().find_first(r => r.k == k).unwrap())
    }
    Each(take, must, old, falling) => {
      let all = self.rows.filter(r => !(old && r.made))
      all.sort_by((a, b) => {
        if falling {
          b.k.compare(a.k)
        } else {
          a.k.compare(b.k)
        }
      })
      let mut left = take.unwrap_or(1000)
      let mut any = false
      let picks = one.other is None && !one.cond.by_arm()
      for r in all {
        if left == 0 {
          break
        }
        if picks && !self.is_(one.cond, r, by) {
          continue
        }
        any = true
        left -= 1
        body(r)
      }
      if must && !any {
        raise No_
      }
    }
  }
}

///|
/// The layer is over: only what a row has come to, and was not before, has happened.
fn World::ends(
  self : World,
  stools : Array[(Int64, Int64, Int64, String)],
) -> Unit {
  for r in self.rows {
    let was = if r.made {
      ""
    } else {
      stools.iter().find_first(s => s.0 == r.k).map(s => s.3).unwrap_or("")
    }
    if r.st != was {
      self.most += match r.st {
        "d" => 100L
        "h" => 10000L
        _ => 0L
      }
    }
  }
}

///|
fn World::t(self : World) -> String {
  let rows = self.rows.copy()
  rows.sort_by((a, b) => a.k.compare(b.k))
  "\{rows.map(r => "\{r.k} \{r.n} \{r.m} \{r.st}").join(", ")} | \{self.most}"
}

///|
/// Every order that is not said against, and what comes of each; and what comes of it where nobody sees
/// what the others do of whom nothing is said (`put_together`); and why an order has to be asked for.
fn all_orders(
  ones : Array[R],
  by : Array[Int64],
  stools : Array[(Int64, Int64, Int64, String)],
  most : Int64,
  few : Bool,
) -> (Array[String], Array[String], Array[String]) {
  let turns = []
  for one in ones {
    for nth in 0..<by.length() {
      turns.push((one, nth))
    }
  }
  let before = (a, b) => {
    turns[a].0.place is Some(p) &&
    turns[b].0.place is Some(q) &&
    (p < q || (p == q && turns[a].1 < turns[b].1))
  }
  let after = (line : Array[Int32]) => {
    let w : World = {
      rows: stools.map(s => {
        k: s.0,
        n: s.1,
        m: s.2,
        st: s.3,
        here: "",
        made: false,
        by: "",
        gone: false,
        sure_n: false,
        sure_m: false,
      }),
      most,
      few,
    }
    for i in line {
      let (one, nth) = turns[i]
      w.does(one, nth.to_int64(), by[nth])
      if one.how is New_(_) {
        w.rows[w.rows.length() - 1].by = "\{i}"
      }
    }
    w
  }
  let hand = every_order(turns.length(), before, line => {
    try {
      let w = after(line)
      w.ends(stools)
      w.t()
    } catch {
      No_ => "refused"
    }
  })
  // The same done for two causes that have no say in it: that is no question of who is first, and the
  // second finds what the first has done.
  let in_turn = (a, b) => {
    before(a, b) ||
    (
      physical_equal(turns[a].0, turns[b].0) &&
      turns[a].1 < turns[b].1 &&
      !turns[a].0.by_event()
    )
  }
  let all = put_together(turns.length(), in_turn, line => {
    Some(after(line).cells()) catch {
      No_ => None
    }
  })
  let together = match all {
    None => ["refused"]
    Some(all) =>
      all.map(cells => {
        let w = World::of(cells, stools, few)
        w.ends(stools)
        w.t()
      })
  }
  let asks = has_to_ask(
    turns.length(),
    before,
    (i, line) => {
      let one = turns[i].0
      let reads = []
      let there = Some(after(line)) catch { No_ => None }
      let some = (first : Bool) => {
        there.map_or(true, w => w.may_do(one, first, by[turns[i].1]))
      }
      // One that is removed is not written.
      let values = (a : Act) => if a.move_ == 3 { [] } else { [a.n, a.m] }
      let all = if some(true) { values(one.yes) } else { [] }
      if one.other is Some(a) && some(false) {
        all.append(values(a))
      }
      for v in all {
        if v is Some(TheSum) {
          reads.push("sum")
        }
      }
      if one.cond is Sum(_) {
        reads.push("sum")
      }
      if one.cond is (Held(_) | Counts(_)) {
        reads.push("held")
      }
      {
        rule: ones.search_by(x => physical_equal(x, one)).unwrap(),
        alike: !one.by_event(),
        set: if one.how is Each(_, _, false, _) {
          Some("all")
        } else {
          None
        },
        takes: if one.how is OrMake(k) {
          Some(("\{k}", true))
        } else {
          None
        },
        reads,
      }
    },
    line => Some(after(line).cells()) catch { No_ => None },
  )
  (hand, together, asks)
}

///|
/// Whether the number in the payload has a say in it, or the place it has there.
fn R::by_event(self : R) -> Bool {
  let of = (v : V?) => v is Some(By | PlusBy)
  // One that is removed is not written.
  let act = (a : Act) => a.move_ != 3 && (of(a.n) || of(a.m))
  self.cond is NBy ||
  self.how is (New_(_) | Most_(By)) ||
  act(self.yes) ||
  (self.other is Some(a) && act(a))
}

///|
/// The rows as cells. A stool is known by its number, which never changes.
fn World::cells(self : World) -> Rows_ {
  let cells : Map[String, Cell_] = Map([])
  let born : Map[String, Cell_] = Map([])
  for r in self.rows {
    cells["\{r.k} n"] = N(r.n)
    cells["\{r.k} m"] = N(r.m)
    cells["\{r.k} st"] = T(r.st)
    cells["\{r.k} by"] = T(r.by)
    if r.made {
      born["\{r.k} n"] = N(0L)
      born["\{r.k} m"] = N(0L)
      born["\{r.k} st"] = T("p")
    }
  }
  cells["most"] = N(self.most)
  let keys : Map[String, String] = Map([])
  for r in self.rows {
    keys["\{r.k}"] = "\{r.k}"
  }
  { cells, born, keys, totals: { "sum": self.sum(), "held": self.held() }, }
}

///|
/// The same back again.
fn World::of(
  cells : Map[String, Cell_],
  stools : Array[(Int64, Int64, Int64, String)],
  few : Bool,
) -> World {
  let rows = []
  for name, cell in cells {
    if name.strip_suffix(" st") is Some(k) &&
      cell is T(st) &&
      cells.get("\{k} n") is Some(N(n)) &&
      cells.get("\{k} m") is Some(N(m)) {
      let k = @string.parse_int64(k) catch { _ => abort("no number") }
      rows.push(Row_::{
        k,
        n,
        m,
        st,
        here: "",
        made: !stools.any(s => s.0 == k),
        by: "",
        gone: false,
        sure_n: false,
        sure_m: false,
      })
    }
  }
  let most = if cells.get("most") is Some(N(n)) { n } else { 0L }
  { rows, most, few, }
}

///|
/// The same as what counts the held ones, as a condition with a name.
let is_held : @m.Condition[Stool] = @m.condition("is_held", of=stool, x => {
  x[stool.f.st].among([H])
})

///|
/// `counted`: the stools in these states are in the sum. `held` counts those that are held.
fn stools_module(
  steps : Array[@m.Step[Push]],
  named~ : Bool = false,
  counted~ : Array[St] = [P, H],
  more~ : Array[@m.Part] = [],
  wires~ : (@m.Wiring) -> Unit = _ => (),
) -> @m.Module {
  @m.module_(
    "stools",
    [hall.part(), push_.part(), stool.part(), push_all.part(), ..more],
    wires=w => {
      w.compute(
        hall.f.sum,
        @m.sum(stool, by=stool.f.hall, value=x => x[stool.f.n], where_=x => {
          x[stool.f.st].among(counted)
        }),
      )
      w.compute(
        hall.f.held,
        @m.count(stool, by=stool.f.hall, where_=x => {
          if named {
            x.holds(is_held)
          } else {
            x[stool.f.st].among([H])
          }
        }),
      )
      w.on(push_.born(), steps)
      wires(w)
    },
  )
}

///|
async fn pushed(t : @trial.Trial, id : @m.Id[Hall], by : Array[Int64]) -> Unit {
  ignore(
    t
    .app()
    .dispatch(push_all, by=t.door().system("c"), [
      push_all.f.hall.to(id),
      push_all.f.by.to(by),
    ]),
  )
}

///|
/// What the engine does, and whether a rule has gone by what was there before another changed it, of
/// which nothing is said. `set`: what a rule asks of a stool is asked by the set and not by the arm.
async fn engine_does(
  store : @app.Store,
  ones : Array[R],
  set : Bool,
  by : Array[Int64],
  stools : Array[(Int64, Int64, Int64, String)],
  most : Int64,
  few : Bool,
  tries? : Tries,
) -> (String, Bool) {
  let m = stools_module(
    ones.map(one => one.step(set, among=ones)),
    counted=if few { [H] } else { [P, H] },
    wires=w => {
      // What comes of a row having come into a state: told by the numbers added to the hall.
      let counted = (n : Int64) => {
        @m.at(hall, e => @m.by_id(e[stool.f.hall]), (x, _) => {
          @m.always(
            hall_pen.apply(x.set(hall.f.most, x[hall.f.most] + @m.lit(n))),
          )
        })
      }
      w.on(stool.f.st.enters(D), [counted(100L)])
      w.on(stool.f.st.enters(H), [counted(10000L)])
    },
  )
  let trial = opened([m], store)
  let id = trial.seed(hall, [@trial.holds(hall.f.most, most)])
  for s in stools {
    ignore(
      trial.seed(stool, [
        @trial.holds(stool.f.hall, id),
        @trial.holds(stool.f.k, s.0),
        @trial.holds(stool.f.n, s.1),
        @trial.holds(stool.f.m, s.2),
        @trial.holds(stool.f.st, St::of(s.3)),
      ]),
    )
  }
  let got = outcome(trial, () => pushed(trial, id, by), async fn() {
    let stools = found(
      trial,
      "SELECT \"k\", \"n\", \"m\", \"st\" FROM \{@names.table("Stool")} ORDER BY \"k\"",
    )
    "\{stools} | \{found(trial, "SELECT \"most\" FROM \{@names.table("Hall")}")}"
  })
  let old = trial.layer_notes().any(n => n.contains("goes by what was"))
  let late = held_late(trial, tries?)
  trial.close()
  let got = if got == "made and removed" { "refused" } else { got }
  ("\{got}\{late}", old)
}
