// Random rules about the coats in a chest, of which the chest tells the latest or the earliest: by any of their
// columns it may be told which one that is, by any what it tells of it, and by any whether one counts. The rules change
// some of these columns and some that nothing goes by. What the chest tells has to be what is told by the coats that are
// there afterwards.

///|
struct Chest {
  one : @m.Field[Chest, Int64?, @m.Derived]
  other : @m.Field[Chest, Int64?, @m.Derived]
}

///|
let chest_pen : @m.Pen[Chest] = @m.pen(@m.name("Chest"), c => {
  one: c.derived("one", @m.opt(@m.int)),
  other: c.derived("other", @m.opt(@m.int)),
})

///|
let chest : @m.Entity[Chest] = chest_pen.entity()

///|
struct Coat {
  chest : @m.Field[Coat, @m.Id[Chest], @m.Link]
  k : @m.Field[Coat, Int64, @m.Fixed]
  a : @m.Field[Coat, Int64, @m.Mutable]
  b : @m.Field[Coat, Int64, @m.Mutable]
  c : @m.Field[Coat, Int64, @m.Mutable]
  st : @m.Field[Coat, St, @m.Staged]
}

///|
let coat_pen : @m.Pen[Coat] = @m.pen(@m.name("Coat"), c => {
  chest: c.refers("chest_id", chest.name),
  k: c.col("k", @m.int),
  a: c.mutable("a", @m.int),
  b: c.mutable("b", @m.int),
  c: c.mutable("c", @m.int),
  st: c.state("st", all=all_st, born=[P, H]),
})

///|
let coat : @m.Entity[Coat] = coat_pen.entity()

///|
struct Airs {
  chest : @m.Field[Airs, @m.Id[Chest], @m.Told]
}

///|
let airs : @m.Interaction[Airs, Unit, @m.System] = @m.interaction(
  "Airs",
  who=@m.system,
  outcome=@m.done(),
  i => { chest: i.arg_id("chest_id", chest.name, @m.anyones()), },
)

///|
/// In_a column of a coat: what it is told by, or what is changed.
#derive(Eq, Debug)
priv enum Of_coat {
  In_a
  In_b
  In_c
}

///|
#derive(Eq, Debug)
priv enum Counted_ {
  Every_coat
  /// Those that are not done.
  Not_done
  Has_under(Of_coat, Int64)
}

///|
#derive(Eq, Debug)
priv struct Tells_ {
  value : Of_coat
  by : Of_coat
  where_ : Counted_
  latest : Bool
}

///|
/// What one rule does to all the coats it is about.
#derive(Eq, Debug)
priv enum Airing {
  /// Each of these is set to a number, or gets as much more.
  Sets_them(Array[(Of_coat, Int64, Bool)])
  Is_held
  Is_done
  Goes_away
}

///|
#derive(Eq, Debug)
priv struct Aired_ {
  /// Only this one, or all of them.
  k : Int64?
  among : Counted_
  does : Airing
}

///|
fn Of_coat::field(self : Of_coat) -> @m.Field[Coat, Int64, @m.Mutable] {
  match self {
    In_a => coat.f.a
    In_b => coat.f.b
    In_c => coat.f.c
  }
}

///|
fn[V] Counted_::of(
  self : Counted_,
  x : @m.Raw[Coat, V],
) -> @m.Expr[Coat, V, Bool] {
  match self {
    Every_coat => @m.lit(true)
    Not_done => x[coat.f.st].among([P, H])
    Has_under(at, n) => x[at.field()].less(@m.lit(n))
  }
}

///|
fn Tells_::formula(self : Tells_) -> @m.Formula[Chest, Int64?, @m.Derived] {
  let value = (x : @m.Raw[Coat, @m.Plain]) => x[self.value.field()]
  let order = (x : @m.Raw[Coat, @m.Plain]) => x[self.by.field()]
  let where_ = (x : @m.Raw[Coat, @m.Plain]) => self.where_.of(x)
  if self.latest {
    @m.latest(coat, by=coat.f.chest, value~, order~, where_~)
  } else {
    @m.earliest(coat, by=coat.f.chest, value~, order~, where_~)
  }
}

///|
fn Aired_::step(self : Aired_, place : Int32) -> @m.Step[Airs] {
  let f = coat.f
  @m.each(
    coat,
    within=f.chest,
    of=e => e[airs.f.chest],
    where_=(x, _) => {
      let one = match self.k {
        Some(k) => x[f.k].equals(@m.lit(k))
        None => @m.lit(true)
      }
      one & self.among.of(x)
    },
    through=@m.any_order(why="each does the same to itself"),
    (x, _) => {
      let cases = match self.does {
        Is_held =>
          @m.when(
            x[f.st].among([P]),
            coat_pen.apply(x.moves(f.st, from=[P], to=H, or_refuse=no)),
          ).otherwise(@m.skip(why="it is past that"))
        Is_done =>
          @m.when(
            x[f.st].among([P, H]),
            coat_pen.apply(x.moves(f.st, from=[P, H], to=D, or_refuse=no)),
          ).otherwise(@m.skip(why="it is past that"))
        Goes_away => @m.always(coat_pen.apply(x.remove()))
        Sets_them(all) => {
          let effects = all.map(one => {
            let (at, n, more) = one
            let at = at.field()
            x.set(at, if more { x[at] + @m.lit(n) } else { @m.lit(n) })
          })
          @m.always(coat_pen.apply(effects[0], more=effects[1:].to_owned()))
        }
      }
      coat_pen.in_turn(place~, cases)
    },
  )
}

///|
/// A coat as it is there: its id, `a`, `b`, `c`, and whether it is not done.
priv struct There_ {
  id : String
  of : Map[String, Int64]
  still : Bool
}

///|
fn There_::at(self : There_, at : Of_coat) -> Int64 {
  self.of[@debug.to_string(at)]
}

///|
/// What these coats tell, worked out by hand.
fn Tells_::by_hand(self : Tells_, coats : Array[There_]) -> Int64? {
  let mut best : There_? = None
  for x in coats {
    let counts = match self.where_ {
      Every_coat => true
      Not_done => x.still
      Has_under(at, n) => x.at(at) < n
    }
    guard counts else { continue }
    let first = match best {
      None => true
      Some(y) => {
        let by = x.at(self.by).compare(y.at(self.by))
        let by = if by == 0 { x.id.compare(y.id) } else { by }
        if self.latest {
          by > 0
        } else {
          by < 0
        }
      }
    }
    if first {
      best = Some(x)
    }
  }
  best.map(x => x.at(self.value))
}

///|
/// Does it on a new database. What the chest tells of either, and what it has to; nothing where they are the same.
async fn aired(
  store : @app.Store,
  tells : (Tells_, Tells_),
  rules : Array[Aired_],
  coats : Array[(Int64, Int64, Int64, St)],
) -> (String, String) {
  // The ids are the same each time: where two are the same by all else, they tell which is the last.
  let trial = @trial.Trial::open(
    [
      @m.module_("chests", [chest.part(), coat.part(), airs.part()], wires=w => {
        w.compute(chest.f.one, tells.0.formula())
        w.compute(chest.f.other, tells.1.formula())
        w.when_asked(airs, (_, _) => rules.mapi((i, r) => r.step(i)))
      }),
    ],
    store~,
    starts_at=start,
    numbered=true,
  )
  let at = trial.seed(chest, [])
  for i, one in coats {
    let (a, b, c, st) = one
    let f = coat.f
    ignore(
      trial.seed(coat, [
        @trial.holds(f.chest, at),
        @trial.holds(f.k, i.to_int64()),
        @trial.holds(f.a, a),
        @trial.holds(f.b, b),
        @trial.holds(f.c, c),
        @trial.holds(f.st, st),
      ]),
    )
  }
  let got = outcome(
    trial,
    () => {
      ignore(
        trial
        .app()
        .dispatch(airs, by=trial.door().system("the yard"), [
          airs.f.chest.to(at),
        ]),
      )
    },
    async fn() { found(trial, "SELECT \"one\", \"other\" FROM \"Chest\"") },
  )
  let there = trial.under().env.driver
    .query("SELECT \"id\", \"a\", \"b\", \"c\", \"st\" FROM \"Coat\"", [])
    .map(row => {
      let n = (i : Int32) => {
        match row.get_at(i) {
          Some(Int(n)) => n
          _ => abort("no number")
        }
      }
      let text = (i : Int32) => {
        match row.get_at(i) {
          Some(Text(t)) => t
          _ => abort("no text")
        }
      }
      (
        {
          id: text(0),
          of: Map([("In_a", n(1)), ("In_b", n(2)), ("In_c", n(3))]),
          still: text(4) is ("p" | "h"),
        } : There_)
    })
  trial.close()
  let hand = [tells.0, tells.1]
    .map(t => {
      match t.by_hand(there) {
        Some(n) => "\{n}"
        None => "-"
      }
    })
    .join(" ")
  (got, hand)
}

///|
async test "whatever the latest is told by, it is told by what is there afterwards" {
  let tries = Tries::new("coats")
  for seed in tries.seeds() {
    let dice = Dice::new(seed, 47UL)
    let small = (n : Int32) => dice.roll(n).to_int64()
    let at = () => [In_a, In_b, In_c][dice.roll(3)]
    let among = () => {
      match dice.roll(4) {
        0 | 1 => Every_coat
        2 => Not_done
        _ => Has_under(at(), 1L + small(4))
      }
    }
    let tells = () => {
      (
        { value: at(), by: at(), where_: among(), latest: dice.roll(2) == 0, } :
        Tells_)
    }
    let tells = (tells(), tells())
    let rules = Array::makei(1 + dice.roll(3), _ => {
      let does = match dice.roll(8) {
        0 => Is_done
        1 => Is_held
        2 => Goes_away
        _ => {
          let all = [In_a, In_b, In_c].filter(_ => dice.roll(2) == 0)
          let all = if all.is_empty() { [at()] } else { all }
          Sets_them(all.map(at => (at, small(5) - 1L, dice.roll(2) == 0)))
        }
      }
      let k = if dice.roll(2) == 0 { Some(small(4)) } else { None }
      { k, among: among(), does, }
    })
    let coats = Array::makei(1 + dice.roll(4), _ => {
      (small(5), small(5), small(5), if dice.roll(3) == 0 { H } else { P })
    })
    let mut hand = ""
    let (got, _) = tries.on(store => {
      let (got, by_hand) = aired(store, tells, rules, coats)
      hand = by_hand
      (got, false)
    })
    if tries.told {
      println("SAID \{seed} \{got}")
    }
    tries.note(if got == hand { "as it is there" } else { "otherwise" })
    if got != hand {
      tries.differs(
        "\{seed} \{@debug.to_string(tells)} \{@debug.to_string(rules)} \{@debug.to_string(coats.map(c => (c.0, c.1, c.2, c.3 is H)))}\n  it tells \{got}\n  there is \{hand}",
      )
    }
  }
  tries.ends(["as it is there"])
}

///|
/// Every column it can be told by, with every one or two that a rule changes in the one that is told of, in the one
/// that comes next, or in both. `AXIOM_COATS_EACH`: 1 for all there are, otherwise every so many-th.
async test "one by one: whatever is changed of the latest and of the one that comes next" {
  let each = match @env.get_env_var("AXIOM_COATS_EACH") {
    Some(text) => @string.parse_int(text)
    None => 23
  }
  let wrong = []
  let mut i = 0
  let mut done = 0
  let sets = [In_a, In_b, In_c]
    .map(at => [[(at, 0L, false)], [(at, 9L, false)], [(at, 0L, true)]])
    .flatten()
  let pairs = []
  for x in sets {
    pairs.push(Sets_them(x))
    for y in sets {
      if x[0].0 != y[0].0 && @debug.to_string(x[0].0) < @debug.to_string(y[0].0) {
        pairs.push(Sets_them([..x, ..y]))
      }
    }
  }
  for value in [In_a, In_b, In_c] {
    for by in [In_a, In_b, In_c] {
      for
        where_ in [
          Every_coat,
          Not_done,
          Has_under(In_a, 3L),
          Has_under(In_b, 3L),
          Has_under(In_c, 3L),
        ] {
        for latest in [true, false] {
          for does in [..pairs, Is_held, Is_done, Goes_away] {
            for k in [Some(0L), Some(1L), None] {
              i += 1
              guard i % each == 0 else { continue }
              let tells : Tells_ = { value, by, where_, latest, }
              let (got, hand) = aired(
                @app.sqlite(":memory:"),
                (tells, { ..tells, latest: !latest, }),
                [{ k, among: Every_coat, does, }],
                [(1L, 2L, 1L, P), (2L, 1L, 2L, P)],
              )
              done += 1
              if each == 1 {
                println("SAID \{i} \{got}")
              }
              if got != hand {
                wrong.push(
                  "\{@debug.to_string((tells, k, does))}: it tells \{got}, there is \{hand}",
                )
              }
            }
          }
        }
      }
    }
  }
  if each == 1 {
    println("COATS \{done}, wrong \{wrong.length()}")
  }
  assert_true(
    wrong.is_empty(),
    msg="\{wrong.length()} of \{done}:\n\{wrong[:wrong.length().min(4)].to_owned().join("\n")}",
  )
}
