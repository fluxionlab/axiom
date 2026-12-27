// Random rules about the baskets of a cabin, of which one may be inside another, or tied to it, and goes when that
// one does. A rule that goes through them in an order may so take away one whose turn has not come yet, and one
// basket may go in two ways at once.

///|
struct Cabin {
  sum : @m.Field[Cabin, Int64, @m.Derived]
  many : @m.Field[Cabin, Int64, @m.Derived]
}

///|
let cabin_pen : @m.Pen[Cabin] = @m.pen(@m.name("Cabin"), c => {
  sum: c.derived("sum", @m.int),
  many: c.derived("many", @m.int),
})

///|
let cabin : @m.Entity[Cabin] = cabin_pen.entity()

///|
struct Basket {
  cabin : @m.Field[Basket, @m.Id[Cabin], @m.Link]
  inside : @m.Field[Basket, @m.Id[Basket]?, @m.Link]
  tied : @m.Field[Basket, @m.Id[Basket]?, @m.Link]
  k : @m.Field[Basket, Int64, @m.Fixed]
  n : @m.Field[Basket, Int64, @m.Mutable]
}

///|
let basket_name : @m.Name[Basket] = @m.name("Basket")

///|
let basket_pen : @m.Pen[Basket] = @m.pen(basket_name, c => {
  cabin: c.refers("cabin_id", cabin.name),
  inside: c.refers_opt("inside_id", basket_name, on_remove=@m.RemoveToo),
  tied: c.refers_opt("tied_id", basket_name, on_remove=@m.RemoveToo),
  k: c.col("k", @m.int),
  n: c.mutable("n", @m.int),
})

///|
let basket : @m.Entity[Basket] = basket_pen.entity()

///|
/// What is written about a basket.
struct Memo {
  says : @m.Field[Memo, Int64, @m.Fixed]
}

///|
let memo_pen : @m.Pen[Memo] = @m.pen(@m.name("Memo"), c => {
  says: c.col("says", @m.int),
})

///|
let memo : @m.Entity[Memo] = memo_pen.entity()

///|
struct Stow {
  cabin : @m.Field[Stow, @m.Id[Cabin], @m.Told]
  a : @m.Field[Stow, @m.Id[Basket], @m.Found]
  b : @m.Field[Stow, @m.Id[Basket], @m.Found]
}

///|
let stow : @m.Interaction[Stow, Unit, @m.System] = @m.interaction(
  "Stow",
  who=@m.system,
  outcome=@m.done(),
  i => {
    let why = "for this example"
    {
      cabin: i.arg_id("cabin_id", cabin.name, @m.anyones()),
      a: i.arg_row("a_id", basket_name, missing=no, on_its_own=why),
      b: i.arg_row("b_id", basket_name, missing=no, on_its_own=why),
    }
  },
)

///|
#derive(Eq)
priv enum Asks {
  Any
  /// What never changes, so that a basket that is gone still says it.
  KLess(Int64)
  FewIn(Int64)
  /// The first or the second of those that are named holds so much. There may be none any more.
  NamedHolds(Int32, Int64)
  SumLess(Int64)
  ManyLess(Int64)
}

///|
#derive(Eq)
priv enum Holds_ {
  Stays
  Gets(Int64)
  GetsMore(Int64)
  GetsSum
  Goes
}

///|
#derive(Eq)
priv enum Makes {
  Nothing_
  /// It says the number of the basket.
  AMemo
  /// It says nothing of the basket, so that one could be made for a basket that is gone.
  Blank
  ABasket
  /// Inside the one the rule is about.
  Within
}

///|
/// What becomes of a basket, and what is made with it.
#derive(Eq)
priv struct Doing_ {
  holds : Holds_
  makes : Makes
}

///|
priv enum About {
  /// All of the cabin, in the order of their numbers or the other way: how many at most, and whether there has to
  /// be one.
  InTurn(Bool, Int32?, Bool)
  Named(Int32)
}

///|
priv struct OnBaskets {
  about : About
  asks : Asks
  yes : Doing_
  /// Asked where the first does not hold, and what is done then. Only with `other`.
  second : (Asks, Doing_)?
  other : Doing_?
  place : Int32?
}

///|
fn OnBaskets::t(self : OnBaskets) -> String {
  let doing = (d : Doing_) => {
    (match d.holds {
      Stays => ""
      Gets(v) => "n:=\{v}"
      GetsMore(v) => "n+\{v}"
      GetsSum => "n:=sum"
      Goes => "goes"
    }) +
    (match d.makes {
      Nothing_ => ""
      AMemo => " and a memo"
      Blank => " and a blank memo"
      ABasket => " and a basket"
      Within => " and a basket in it"
    })
  }
  let about = match self.about {
    InTurn(falling, take, must) =>
      "each\{if falling { " from the last" } else { "" }}\{if take is Some(n) { " first \{n}" } else { "" }}\{if must { " has to be one" } else { "" }}"
    Named(n) => "basket \{n}"
  }
  let asks = (a : Asks) => {
    match a {
      Any => ""
      KLess(v) => " if k<\{v}"
      FewIn(v) => " if n<\{v}"
      NamedHolds(i, v) => " if n of \{i}>=\{v}"
      SumLess(v) => " if sum<\{v}"
      ManyLess(v) => " if many<\{v}"
    }
  }
  "\{about}\{asks(self.asks)}: \{doing(self.yes)}\{if self.second is Some((a, d)) { ", else\{asks(a)}: \{doing(d)}" } else { "" }}\{if self.other is Some(d) { " else \{doing(d)}" } else { "" }}\{if self.place is Some(p) { " @\{p}" } else { "" }}"
}

///|
/// The set asks, and not the arm: only where nothing is done for the others and no total is asked for, and where it
/// is said how many.
fn OnBaskets::by_set(self : OnBaskets, set : Bool) -> Bool {
  self.other is None &&
  !(self.asks is (SumLess(_) | ManyLess(_))) &&
  self.about is InTurn(_, take, must) &&
  (set || take is Some(_) || must)
}

///|
/// The number of a basket that this rule makes for another: no two have the same.
fn number_apart(rule : Int32) -> Int64 {
  [10L, 80L, 640L][rule]
}

///|
fn OnBaskets::step(
  self : OnBaskets,
  i : Stow,
  nth : Int32,
  set : Bool,
) -> @m.Step[Stow] {
  let f = basket.f
  let named = (n : Int32) => if n == 0 { i.a } else { i.b }
  let then = (x : @m.Host[Basket, Stow], e : @m.Event[Basket, Stow], d : Doing_) => {
    let all : Array[@m.Effect[Basket, Stow]] = []
    match d.holds {
      Stays => ()
      Gets(v) => all.push(x.set(f.n, @m.lit(v)))
      GetsMore(v) => all.push(x.set(f.n, x[f.n] + @m.lit(v)))
      GetsSum => all.push(x.set(f.n, x[f.cabin.then(cabin.f.sum)]))
      Goes => all.push(x.remove())
    }
    match d.makes {
      Nothing_ => ()
      AMemo | Blank => {
        let of_rule = @m.lit(1000L * (nth + 1).to_int64())
        let says = if d.makes is Blank { of_rule } else { x[f.k] + of_rule }
        all.push(memo_pen.born(_ => [memo.f.says.from(says)]))
      }
      ABasket | Within =>
        all.push(
          basket_pen.born(_ => {
            [
              f.cabin.from(e[i.cabin]),
              if d.makes is Within {
                f.inside.from(@m.some(x.id()))
              } else {
                f.inside.from(@m.none())
              },
              f.tied.from(@m.none()),
              f.k.from(x[f.k] + @m.lit(number_apart(nth))),
              f.n.from(@m.lit(2L)),
            ]
          }),
        )
    }
    match all {
      [] => @m.skip(why="it stays as it is")
      [first, .. more] => basket_pen.apply(first, more=more.to_owned())
    }
  }
  let holds = (
    x : @m.Host[Basket, Stow],
    e : @m.Event[Basket, Stow],
    asks : Asks,
  ) => {
    match asks {
      Any => @m.lit(true)
      KLess(v) => x[f.k].less(@m.lit(v))
      FewIn(v) => x[f.n].less(@m.lit(v))
      NamedHolds(n, v) => e[named(n).then(f.n)].at_least(@m.lit(v))
      SumLess(v) => x[f.cabin.then(cabin.f.sum)].less(@m.lit(v))
      ManyLess(v) => x[f.cabin.then(cabin.f.many)].less(@m.lit(v))
    }
  }
  let by_set = self.by_set(set)
  let cases = (x, e) => {
    let cases = match self.other {
      Some(other) =>
        match self.second {
          Some((asks, second)) =>
            @m.when(holds(x, e, self.asks), then(x, e, self.yes))
            .when(holds(x, e, asks), then(x, e, second))
            .otherwise(then(x, e, other))
          None =>
            @m.when(holds(x, e, self.asks), then(x, e, self.yes)).otherwise(
              then(x, e, other),
            )
        }
      None =>
        if by_set || self.asks is Any {
          @m.always(then(x, e, self.yes))
        } else {
          @m.when(holds(x, e, self.asks), then(x, e, self.yes)).otherwise(
            @m.skip(why="no"),
          )
        }
    }
    in_its_turn(basket_pen, self.place, cases)
  }
  match self.about {
    InTurn(falling, take, must) =>
      @m.each(
        basket,
        within=f.cabin,
        of=e => e[i.cabin],
        if_none=if must { Some(no) } else { None },
        where_=(x, e) => {
          guard by_set else { @m.lit(true) }
          match self.asks {
            Any => @m.lit(true)
            KLess(v) => x[f.k].less(@m.lit(v))
            FewIn(v) => x[f.n].less(@m.lit(v))
            NamedHolds(n, v) => e[named(n).then(f.n)].at_least(@m.lit(v))
            SumLess(_) | ManyLess(_) => @m.lit(true)
          }
        },
        through={
          let by = if falling { f.k.falling() } else { f.k.rising() }
          match take {
            Some(n) => @m.only_first(n, by~)
            None => basket_pen.rows_in_turn(by=[by])
          }
        },
        cases,
      )
    Named(n) =>
      @m.at(
        basket,
        e => @m.by_id(e[named(n)], missing=@m.skip(why="it is gone")),
        cases,
      )
  }
}

///|
/// `inside`, `tied`: the number of the one it is in, and of the one it is tied to.
priv struct BasketNow {
  k : Int64
  mut n : Int64
  inside : Int64?
  tied : Int64?
  /// Made in this dispatch.
  new : Bool
}

///|
/// `of`: the rule that has made it, and the number of the basket it was made for.
priv struct MemoNow {
  of : String
  says : Int64
}

///|
/// By hand: the rules one after the other, each basket at its turn. The memos come too. Or why nothing comes of
/// it. `names`: which rule each of them is, where they are some of more.
fn baskets_after(
  rules : Array[OnBaskets],
  baskets : Array[(Int64, Int64?, Int64?)],
  names~ : Array[Int32] = [],
) -> Result[(Array[BasketNow], Array[MemoNow]), String] {
  let mut rows = baskets.mapi((i, b) => BasketNow::{
    k: i.to_int64() + 1L,
    n: b.0,
    inside: b.1,
    tied: b.2,
    new: false,
  })
  let memos : Array[MemoNow] = []
  let there = (k : Int64) => rows.iter().find_first(r => r.k == k)
  let sum = () => rows.fold(init=0L, (s, r) => s + r.n)
  for at, one in rules {
    let nth = names.get(at).unwrap_or(at)
    // `None`: it goes by a basket that is gone.
    let holds = (r : BasketNow, asks : Asks) => {
      match asks {
        Any => Some(true)
        KLess(v) => Some(r.k < v)
        FewIn(v) => Some(r.n < v)
        NamedHolds(n, v) => there(n.to_int64() + 1L).map(r => r.n >= v)
        SumLess(v) => Some(sum() < v)
        ManyLess(v) => Some(rows.length().to_int64() < v)
      }
    }
    let line = match one.about {
      Named(n) =>
        match there(n.to_int64() + 1L) {
          Some(r) => [r]
          None => []
        }
      InTurn(falling, _, _) => {
        let line = rows.copy()
        line.sort_by((a, b) => {
          if falling {
            b.k.compare(a.k)
          } else {
            a.k.compare(b.k)
          }
        })
        line
      }
    }
    let mut taken = 0
    for r in line {
      if one.about is InTurn(_, Some(most), _) && taken >= most {
        break
      }
      // One before it has taken it along.
      guard there(r.k) is Some(_) else { continue }
      guard holds(r, one.asks) is Some(yes) else {
        return Err("read of a row that is gone")
      }
      let second = match one.second {
        Some((asks, second)) if !yes => {
          guard holds(r, asks) is Some(yes) else {
            return Err("read of a row that is gone")
          }
          if yes {
            Some(second)
          } else {
            None
          }
        }
        _ => None
      }
      let doing = if yes {
        taken += 1
        one.yes
      } else if second is Some(second) {
        second
      } else if one.other is Some(other) {
        other
      } else {
        continue
      }
      let made : BasketNow? = match doing.makes {
        ABasket | Within =>
          Some({
            k: r.k + number_apart(nth),
            n: 2L,
            inside: if doing.makes is Within {
              Some(r.k)
            } else {
              None
            },
            tied: None,
            new: true,
          })
        AMemo | Blank => {
          let of_rule = 1000L * (nth + 1).to_int64()
          memos.push({
            of: "\{nth} \{r.k}",
            says: if doing.makes is Blank {
              of_rule
            } else {
              r.k + of_rule
            },
          })
          None
        }
        Nothing_ => None
      }
      match doing.holds {
        Stays => ()
        Gets(v) => r.n = v
        GetsMore(v) => r.n += v
        GetsSum => r.n = sum()
        Goes => {
          let gone = [r.k]
          for i = 0; i < gone.length(); i = i + 1 {
            for x in rows {
              if (x.inside == Some(gone[i]) || x.tied == Some(gone[i])) &&
                !gone.contains(x.k) {
                gone.push(x.k)
              }
            }
          }
          // What a dispatch has made it does not remove.
          if rows.any(x => x.new && gone.contains(x.k)) {
            return Err("made and removed")
          }
          rows = rows.filter(x => !gone.contains(x.k))
        }
      }
      if made is Some(made) {
        rows.push(made)
      }
    }
    if taken == 0 && one.about is InTurn(_, _, true) {
      return Err("refused")
    }
  }
  Ok((rows, memos))
}

///|
/// Which two others it points at.
fn BasketNow::points(self : BasketNow) -> String {
  let one = (k : Int64?) => if k is Some(k) { "\{k}" } else { "-" }
  "\{one(self.inside)} \{one(self.tied)}"
}

///|
fn baskets_text(
  rows : Array[(Int64, Int64, String)],
  memos : Array[Int64],
) -> String {
  let rows = rows.copy()
  rows.sort_by((a, b) => a.0.compare(b.0))
  let memos = memos.copy()
  memos.sort()
  let sum = rows.fold(init=0L, (s, r) => s + r.1)
  let rows = rows.map(r => "\{r.0} \{r.1} \{r.2}")
  "\{rows.join(", ")} | \{sum} \{rows.length()} | \{memos.map(d => "\{d}").join(", ")}"
}

///|
fn basket_cells(rows : Array[BasketNow], memos : Array[MemoNow]) -> Rows_ {
  let cells : Map[String, Cell_] = Map([])
  let born : Map[String, Cell_] = Map([])
  for r in rows {
    let name = "\{r.k}"
    cells["\{name} st"] = T(r.points())
    cells["\{name} n"] = N(r.n)
    if r.new {
      born["\{name} n"] = N(2L)
    }
  }
  for d in memos {
    cells["memo \{d.of} says"] = N(d.says)
  }
  let totals = Map([
    ("sum", rows.fold(init=0L, (s, r) => s + r.n)),
    ("many", rows.length().to_int64()),
  ])
  { cells, born, keys: Map([]), totals, }
}

///|
/// What comes of it where nobody sees what the others do of whom nothing is said, empty where that is not
/// told; and why an order has to be asked for.
fn baskets_together(
  rules : Array[OnBaskets],
  baskets : Array[(Int64, Int64?, Int64?)],
) -> (Array[String], Array[String]) {
  let before = (a, b) => {
    rules[a].place is Some(p) && rules[b].place is Some(q) && p < q
  }
  let after = (line : Array[Int32]) => {
    match baskets_after(line.map(i => rules[i]), baskets, names=line) {
      Ok((rows, memos)) => Some(basket_cells(rows, memos))
      Err(_) => None
    }
  }
  // What is asked and what may be done for the baskets there are when these have been done. The number of a basket
  // never changes, so an arm that this alone rules out for each of them is never done.
  let reads = (r : OnBaskets, line : Array[Int32]) => {
    let asks = []
    let does = []
    let sure = (a : Asks, k : Int64) => {
      match a {
        Any => Some(true)
        KLess(v) => Some(k < v)
        FewIn(_) | NamedHolds(_, _) | SumLess(_) | ManyLess(_) => None
      }
    }
    let rows = match baskets_after(line.map(i => rules[i]), baskets) {
      Ok((rows, _)) => rows
      Err(_) => []
    }
    for x in rows {
      if r.about is Named(n) && x.k != n.to_int64() + 1L {
        continue
      }
      let mut open = true
      for arm in [Some((r.asks, r.yes)), r.second] {
        guard open && arm is Some((a, d)) else { continue }
        asks.push(a)
        if sure(a, x.k) != Some(false) {
          does.push(d)
        }
        open = sure(a, x.k) != Some(true)
      }
      if open && r.other is Some(d) {
        does.push(d)
      }
    }
    let out = []
    if asks.any(a => a is SumLess(_)) || does.any(d => d.holds is GetsSum) {
      out.push("sum")
    }
    if asks.any(a => a is ManyLess(_)) {
      out.push("many")
    }
    out
  }
  let asks = has_to_ask(
    rules.length(),
    before,
    (i, line) => {
      rule: i,
      alike: false,
      set: if rules[i].about is InTurn(_, _, _) {
        Some("cabin")
      } else {
        None
      },
      takes: None,
      reads: reads(rules[i], line),
    },
    after,
  )
  guard put_together(rules.length(), before, after) is Some(all) else {
    return (["refused"], asks)
  }
  let all = all.map(cells => {
    let rows = []
    let memos = []
    for name, cell in cells {
      if name.strip_suffix(" st") is Some(row) &&
        cell is T(points) &&
        cells.get("\{row} n") is Some(N(n)) {
        rows.push((@string.parse_int64(row) catch { _ => 0L }, n, points))
      }
      if name.has_suffix(" says") && cell is N(d) {
        memos.push(d)
      }
    }
    baskets_text(rows, memos)
  })
  (all, asks)
}

///|
fn baskets_every_way(
  rules : Array[OnBaskets],
  baskets : Array[(Int64, Int64?, Int64?)],
) -> Array[String] {
  every_order(
    rules.length(),
    (a, b) => rules[a].place is Some(p) && rules[b].place is Some(q) && p < q,
    line => {
      match baskets_after(line.map(i => rules[i]), baskets, names=line) {
        Ok((rows, memos)) =>
          baskets_text(
            rows.map(r => (r.k, r.n, r.points())),
            memos.map(d => d.says),
          )
        Err(why) => why
      }
    },
  )
}

///|
async fn baskets_by_engine(
  store : @app.Store,
  rules : Array[OnBaskets],
  baskets : Array[(Int64, Int64?, Int64?)],
  set : Bool,
  tries? : Tries,
) -> (String, Bool) {
  let f = basket.f
  let m = @m.module_(
    "cabins",
    [cabin.part(), basket.part(), memo.part(), stow.part()],
    wires=w => {
      w.compute(cabin.f.sum, @m.sum(basket, by=f.cabin, value=x => x[f.n]))
      w.compute(cabin.f.many, @m.count(basket, by=f.cabin))
      w.when_asked(stow, (i, _) => rules.mapi((nth, r) => r.step(i, nth, set)))
    },
  )
  let trial = opened([m], store)
  let here = trial.seed(cabin, [])
  let ids = []
  for i, b in baskets {
    ids.push(
      trial.seed(basket, [
        @trial.holds(f.cabin, here),
        @trial.holds(f.inside, b.1.map(k => ids[k.to_int() - 1])),
        @trial.holds(f.tied, b.2.map(k => ids[k.to_int() - 1])),
        @trial.holds(f.k, i.to_int64() + 1L),
        @trial.holds(f.n, b.0),
      ]),
    )
  }
  let got = outcome(
    trial,
    async fn() {
      ignore(
        trial
        .app()
        .dispatch(stow, by=trial.door().system("c"), [
          stow.f.cabin.to(here),
          stow.f.a.to(ids[0]),
          stow.f.b.to(ids[1]),
        ]),
      )
    },
    async fn() {
      let baskets = @names.table("Basket")
      let rows = found(
        trial,
        "SELECT b.\"k\", b.\"n\", (SELECT o.\"k\" FROM \{baskets} AS o WHERE o.\"id\" = b.\"inside_id\"), (SELECT o.\"k\" FROM \{baskets} AS o WHERE o.\"id\" = b.\"tied_id\") FROM \{baskets} AS b ORDER BY 1",
      )
      let totals = found(
        trial,
        "SELECT \"sum\", \"many\" FROM \{@names.table("Cabin")}",
      )
      let memos = found(
        trial,
        "SELECT \"says\" FROM \{@names.table("Memo")} ORDER BY 1",
      )
      "\{rows} | \{totals} | \{memos}"
    },
  )
  let old = trial.layer_notes().any(n => n.contains("goes by what was"))
  let late = held_late(trial, tries?)
  trial.close()
  ("\{got}\{late}", old)
}

///|
async test "rules by which a basket goes with the one it is in, at random" {
  let tries = Tries::new("baskets")
  for seed in tries.seeds() {
    let dice = Dice::new(seed, 211UL)
    let said = dice.roll(3)
    let small = (n : Int32) => dice.roll(n).to_int64()
    let doing = (goes : Int32) => {
      let holds = match dice.roll(8 + goes) {
        0 => Stays
        1 | 2 => Gets(small(4))
        3 | 4 => GetsMore(1L + small(2))
        5 => GetsSum
        6 => Stays
        _ => Goes
      }
      let makes = match dice.roll(8) {
        0 => AMemo
        1 => Blank
        2 => ABasket
        3 => if holds is Goes { ABasket } else { Within }
        _ => Nothing_
      }
      if holds is Stays && makes is Nothing_ {
        { holds: Gets(9L), makes, }
      } else {
        { holds, makes, }
      }
    }
    let many = 2 + dice.roll(4)
    let ones : Array[OnBaskets] = Array::makei(1 + dice.roll(3), i => {
      let about = match dice.roll(4) {
        0 => Named(dice.roll(2))
        _ =>
          InTurn(
            dice.roll(3) == 0,
            if dice.roll(3) == 0 {
              Some(1 + dice.roll(3))
            } else {
              None
            },
            dice.roll(8) == 0,
          )
      }
      let asks = match dice.roll(9) {
        0 | 1 => Any
        2 | 3 => KLess(2L + small(many))
        4 => FewIn(1L + small(3))
        5 => NamedHolds(dice.roll(2), 1L + small(4))
        6 => SumLess(1L + small(10))
        7 => ManyLess(2L + small(4))
        _ => Any
      }
      let about = if asks is (SumLess(_) | ManyLess(_)) &&
        about is InTurn(falling, _, _) {
        InTurn(falling, None, false)
      } else {
        about
      }
      let place = if said == 0 {
        Some(i)
      } else if said == 1 && dice.roll(2) == 0 {
        Some(dice.roll(2))
      } else {
        None
      }
      // Whether the first is asked hangs on what one before has been given, the second takes others along, and
      // what the first does goes by nothing of the basket: done for one that is gone, it would not be noticed.
      if dice.roll(6) == 0 {
        return {
          about: InTurn(dice.roll(4) == 0, None, false),
          asks: NamedHolds(1, 2L + small(3)),
          yes: { holds: Stays, makes: Blank, },
          second: Some(
            (KLess(2L + small(2)), { holds: Goes, makes: Nothing_, }),
          ),
          other: Some({ holds: Gets(2L + small(4)), makes: Nothing_, }),
          place,
        }
      }
      {
        about,
        asks,
        yes: doing(4),
        second: None,
        // What is not asked by the set cannot say how many are taken, or that there has to be one.
        other: if about is (InTurn(_, Some(_), _) | InTurn(_, _, true)) ||
          asks is Any ||
          dice.roll(2) == 0 {
          None
        } else {
          Some(doing(0))
        },
        place,
      }
    })
    if dice.roll(2) == 0 {
      ones.rev_in_place()
    }
    let baskets = Array::makei(many, i => {
      (
        small(4),
        if i > 0 && dice.roll(2) == 0 {
          Some(1L + small(i))
        } else {
          None
        },
        if i > 0 && dice.roll(3) == 0 {
          Some(1L + small(i))
        } else {
          None
        },
      )
    })
    let run = (set : Bool) => {
      tries.on(store => baskets_by_engine(store, ones, baskets, set, tries~))
    }
    let show = "\{seed} [\{ones.map(r => r.t()).join("; ")}] baskets \{@debug.to_string(baskets)}"
    let got = run(true)
    if ones.any(r => r.by_set(true) && !r.by_set(false) && !(r.asks is Any)) {
      let arm = run(false)
      if arm.0 != got.0 {
        tries.differs(
          "\{show}\n  asked by the arm \{arm.0}\n  by the set       \{got.0}",
        )
      }
    }
    let hand = baskets_every_way(ones, baskets)
    let (together, asks) = baskets_together(ones, baskets)
    let end = tries.compare(got, hand, said=said == 0, together~, asks~, show)
    // One goes at its turn, and another whose turn would have come later goes with it.
    if ones.any(r => {
        r.about is InTurn(falling, _, _) &&
        (
          r.yes.holds is Goes ||
          r.second is Some((_, { holds: Goes, .. })) ||
          r.other is Some({ holds: Goes, .. })
        ) &&
        !falling
      }) &&
      baskets.any(b => b.1 is Some(_) || b.2 is Some(_)) {
      tries.note("one may take a later one along, \{end}")
    }
  }
  tries.ends([
    "all said: done", "all said: made and removed", "free: done", "free: needs an order",
    "one may take a later one along, all said: done",
  ])
}
