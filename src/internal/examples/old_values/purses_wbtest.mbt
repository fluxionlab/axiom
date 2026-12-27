// Rules over a purse with two numbers. Whoever spends makes a row; the rules of its birth change the numbers
// or make a slip, and the rules of the birth of a slip change them again. So a value can be read in one layer,
// go along in a slip, and be put back in the next.

///|
struct Purse {
  a : @m.Field[Purse, Int64, @m.Mutable]
  b : @m.Field[Purse, Int64, @m.Mutable]
  slips : @m.Field[Purse, Int64, @m.Derived]
}

///|
struct Spent {
  purse : @m.Field[Spent, @m.Id[Purse], @m.Link]
  given : @m.Field[Spent, Int64, @m.Fixed]
}

///|
struct Slip {
  purse : @m.Field[Slip, @m.Id[Purse], @m.Link]
  given : @m.Field[Slip, Int64, @m.Fixed]
}

///|
struct Open {
  a : @m.Field[Open, Int64, @m.Told]
  b : @m.Field[Open, Int64, @m.Told]
  purses : @m.Appends[Open, Purse]
}

///|
struct Spend {
  one : @m.Field[Spend, @m.Id[Purse], @m.Told]
  two : @m.Field[Spend, @m.Id[Purse], @m.Told]
  /// The purse, 0 or 1, times 1000, and the amount.
  rows : @m.Field[Spend, Array[Int64], @m.Told]
  /// What the rules of the interaction itself are given.
  by : @m.Field[Spend, Int64, @m.Told]
  purses : @m.Protects[Spend, Purse]
  spent : @m.Appends[Spend, Spent]
}

///|
/// A column of a purse: 0 and 1 the two numbers, 2 how many slips there are.
#derive(Eq, Debug)
priv enum Val {
  K(Int64)
  Col(Int32)
  Less(Int32, Int64)
  Twice(Int32)
  Given
}

///|
/// Where a number that is asked for comes from: a column of the purse, the declaration, what has caused the rule,
/// the setting, and the minute of the day.
#derive(Eq, Debug)
priv enum Src {
  C(Int32)
  N(Int64)
  G
  L
  M
}

///|
#derive(Eq, Debug)
priv enum If {
  Always
  /// The first is more than the second.
  Above(Src, Src)
  /// It is not more. With the other, two rules may rule each other out.
  NotAbove(Src, Src)
}

///|
#derive(Eq, Debug)
priv enum Put {
  Sets(Int32, Val)
  Adds(Int32, Val)
}

///|
#derive(Debug)
priv struct R {
  if_ : If
  put : Put?
  /// What it does along with that to the other number.
  also : Put?
  slip : Val?
  place : Int32?
  as_read : Array[Int32]
  over : Array[Int32]
}

///|
/// `start`: of the interaction itself, about the first purse; these make no slip. `first`: caused by what was spent.
/// `then`: caused by a slip; these make none.
#derive(Debug)
priv struct Set {
  start : Array[R]
  first : Array[R]
  then : Array[R]
  /// The decision hands over one row at most.
  one : Bool
  /// It has read the first number, and hands over what will be left of it.
  reads : Bool
}

///|
priv struct Made {
  module_ : @m.Module
  purse : @m.Entity[Purse]
  open : @m.Interaction[Open, Unit, @m.System]
  spend : @m.Interaction[Spend, Unit, @m.System]
}

///|
fn R::puts(self : R) -> Array[Put] {
  [self.put, self.also].filter_map(x => x)
}

///|
fn[V, K1 : @m.InEvent, K2 : @m.InEvent] R::step(
  self : R,
  purse_pen : @m.Pen[Purse],
  slip_pen : @m.Pen[Slip],
  of : @m.Field[V, @m.Id[Purse], K1],
  given : @m.Field[V, Int64, K2],
) -> @m.Step[V] {
  let purse = purse_pen.entity()
  let slip = slip_pen.entity()
  let mut step = @m.at(purse, e => @m.by_id(e[of]), (p, e) => {
    let col = (c : Int32) => {
      match c {
        0 => p[purse.f.a]
        1 => p[purse.f.b]
        _ => p[purse.f.slips]
      }
    }
    let val = (v : Val) => {
      match v {
        K(k) => @m.lit(k)
        Col(c) => col(c)
        Less(c, k) => col(c) - @m.lit(k)
        Twice(c) => col(c) + col(c)
        Given => e[given]
      }
    }
    let all : Array[@m.Effect[Purse, V]] = []
    for put in self.puts() {
      let (c, v) = match put {
        Sets(c, v) => (c, val(v))
        Adds(c, v) => (c, col(c) + val(v))
      }
      let over = if self.over.contains(c) {
        Some(@m.over_what_came_between())
      } else {
        None
      }
      all.push(p.set(if c == 0 { purse.f.a } else { purse.f.b }, v, over?))
    }
    if self.slip is Some(v) {
      all.push(
        slip_pen.born(_ => {
          [slip.f.purse.from(p.id()), slip.f.given.from(val(v))]
        }),
      )
    }
    let does = purse_pen.apply(all[0], more=all[1:].to_owned())
    let nothing = @m.skip(why="not so")
    let src = (s : Src) => {
      match s {
        C(c) => col(c)
        N(k) => @m.lit(k)
        G => e[given]
        L => limit.now()
        M => p.now().minute_of_day(@m.lit(@m.zone("Asia/Tokyo")))
      }
    }
    let cases = match self.if_ {
      Always => @m.always(does)
      Above(x, y) => @m.when(src(x).more(src(y)), does).otherwise(nothing)
      NotAbove(x, y) => @m.when(src(x).at_most(src(y)), does).otherwise(nothing)
    }
    match self.place {
      Some(place) => purse_pen.in_turn(place~, cases)
      None => cases
    }
  })
  for c in self.as_read {
    step = match c {
      0 => step.as_read(purse.f.a)
      1 => step.as_read(purse.f.b)
      _ => step.as_read(purse.f.slips)
    }
  }
  step
}

///|
let limit : @m.Setting[Int64] = @m.setting("limit", @m.int)

///|
fn Set::made(self : Set) -> Made {
  let int = @m.int
  let purse_pen : @m.Pen[Purse] = @m.pen(@m.name("Purse"), c => {
    a: c.mutable("a", int),
    b: c.mutable("b", int),
    slips: c.derived("slips", int),
  })
  let purse = purse_pen.entity()
  let spent_pen : @m.Pen[Spent] = @m.pen(@m.name("Spent"), c => {
    purse: c.refers("purse_id", purse.name),
    given: c.col("given", int),
  })
  let spent = spent_pen.entity()
  let slip_pen : @m.Pen[Slip] = @m.pen(@m.name("Slip"), c => {
    purse: c.refers("purse_id", purse.name),
    given: c.col("given", int),
  })
  let slip = slip_pen.entity()
  let open : @m.Interaction[Open, Unit, @m.System] = @m.interaction(
    "Open",
    who=@m.system,
    outcome=@m.done(),
    i => { a: i.arg("a", int), b: i.arg("b", int), purses: i.appends(purse), },
    decide=(_, args, i) => {
      [
        purse_pen.row(i.purses, [
          purse.f.a.to(args[i.a]),
          purse.f.b.to(args[i.b]),
        ]),
      ]
    },
  )
  let spend : @m.Interaction[Spend, Unit, @m.System] = @m.interaction(
    "Spend",
    who=@m.system,
    outcome=@m.done(),
    i => {
      one: i.arg_id("one", purse.name, @m.anyones()),
      two: i.arg_id("two", purse.name, @m.anyones()),
      rows: i.arg("rows", @m.list(int)),
      by: i.arg("by", int),
      purses: i.protects(purse, p => {
        if self.reads {
          [p.a.as_read(why="what was there")]
        } else {
          []
        }
      }),
      spent: if self.one {
        i.appends_one(spent)
      } else {
        i.appends(spent)
      },
    },
    decide=(ctx, args, i) => {
      let left = [0L, 0L]
      if self.reads {
        for n, id in [args[i.one], args[i.two]] {
          if ctx.one(i.purses, id) is Some(row) {
            left[n] = row[purse.f.a]
          }
        }
      }
      args[i.rows].map(both => {
        let n = (both / 1000L).to_int()
        let much = both % 1000L
        left[n] = left[n] - much
        spent_pen.row(i.spent, [
          spent.f.purse.to(if n == 0 { args[i.one] } else { args[i.two] }),
          spent.f.given.to(if self.reads { left[n] } else { much }),
        ])
      })
    },
  )
  let module_ = @m.module_(
    "m",
    [
      purse.part(),
      spent.part(),
      slip.part(),
      open.part(),
      spend.part(),
      limit.part(),
    ],
    wires=w => {
      w.compute(
        purse.f.slips,
        @m.count(slip, by=slip.f.purse, where_=_ => @m.lit(true)),
      )
      if self.start is [_, ..] {
        w.when_asked(spend, (i, _) => {
          self.start.map(r => r.step(purse_pen, slip_pen, i.one, i.by))
        })
      }
      if self.first is [_, ..] {
        w.on(
          spent.born(),
          self.first.map(r => {
            r.step(purse_pen, slip_pen, spent.f.purse, spent.f.given)
          }),
        )
      }
      if self.then is [_, ..] {
        w.on(
          slip.born(),
          self.then.map(r => {
            r.step(purse_pen, slip_pen, slip.f.purse, slip.f.given)
          }),
        )
      }
    },
  )
  { module_, purse, open, spend, }
}
