// Rules made up at random, and what has to be said of them said. Then all of it has to come to the one thing that
// is meant: each goes by what the layer has found and by what is said to come before it, and by nothing else. And
// no change is lost but where it is said that a value is put over it.
//
// `AXIOM_RANDOM_FIRST`, `AXIOM_RANDOM_MANY`: which seeds. `AXIOM_ENGINE=0`: only by hand.

///|
fn Dice::val(self : Dice, given : Bool) -> Val {
  match self.roll(7) {
    0 => K([0L, 5L, 7L][self.roll(3)])
    1 => Col(self.roll(2))
    2 => Less(self.roll(2), [1L, 3L][self.roll(2)])
    3 => Twice(self.roll(2))
    4 => Col(2)
    _ => if given { Given } else { Col(0) }
  }
}

///|
/// Two numbers that rules may be told apart by. Most of a set go by the same two, or they would seldom rule each other
/// out.
fn Dice::two(self : Dice) -> (Src, Src) {
  let number = () => N([0L, 5L, 9L][self.roll(3)])
  match self.roll(9) {
    0 | 1 | 2 => (C(self.roll(2)), number())
    3 => (C(2), number())
    4 => (G, N([2L, 6L][self.roll(2)]))
    5 => (C(self.roll(2)), G)
    6 => (L, number())
    7 => (C(self.roll(2)), L)
    _ => (M, N(720L))
  }
}

///|
fn Dice::rule(self : Dice, slips : Bool, two : (Src, Src)) -> R {
  let slip = if slips && self.roll(2) == 0 {
    Some(self.val(true))
  } else {
    None
  }
  let one = (c : Int32) => {
    if self.roll(3) == 0 {
      let v = match self.val(true) {
        Col(d) | Less(d, _) | Twice(d) if d == c => Col(1 - c)
        v => v
      }
      Adds(c, v)
    } else {
      Sets(c, self.val(true))
    }
  }
  let c = self.roll(2)
  let put = if slip is Some(_) && self.roll(2) == 0 {
    None
  } else {
    Some(one(c))
  }
  let also = if put is Some(_) && self.roll(4) == 0 {
    Some(one(1 - c))
  } else {
    None
  }
  let if_ = if self.roll(2) == 0 {
    Always
  } else {
    let two = if self.roll(4) == 0 { self.two() } else { two }
    if self.roll(2) == 0 {
      Above(two.0, two.1)
    } else {
      NotAbove(two.0, two.1)
    }
  }
  { if_, put, also, slip, place: None, as_read: [], over: [], }
}

///|
fn Dice::set(self : Dice) -> Set {
  let two = self.two()
  let start = Array::makei([0, 0, 0, 1, 2, 2][self.roll(6)], _ => {
    self.rule(false, two)
  })
  let first = Array::makei(1 + self.roll(3), _ => self.rule(true, two))
  let then = Array::makei(self.roll(3), _ => self.rule(false, two))
  let line = (rules : Array[R]) => {
    // Said of none, of some, of all.
    let how = self.roll(3)
    rules.map(r => {
      if how == 2 || (how == 1 && self.roll(2) == 0) {
        { ..r, place: Some(self.roll(3)), }
      } else {
        r
      }
    })
  }
  {
    start: line(start),
    first: line(first),
    then: line(then),
    one: self.roll(4) != 0,
    reads: self.roll(4) == 0,
  }
}

///|
fn Dice::data(self : Dice, one : Bool, slips : Bool, limit : Int64) -> Data {
  let number = () => [0L, 1L, 4L, 8L, 10L, 20L][self.roll(6)]
  {
    purses: [(number(), number()), (number(), number())],
    slips: Array::makei(2, _ => {
      if slips {
        [0L, 1L, 6L, 12L][self.roll(4)]
      } else {
        0L
      }
    }),
    rows: Array::makei(if one { 1 } else { 1 + self.roll(2) }, _ => {
      (self.roll(2), [1L, 3L, 7L][self.roll(3)])
    }),
    by: [1L, 3L, 7L][self.roll(3)],
    limit,
    minute: [0L, 719L, 720L, 721L, 1000L][self.roll(5)],
  }
}

///|
fn number(name : String, otherwise : Int32) -> Int32 raise {
  @env.get_env_var(name).map_or(otherwise, x => @string.parse_int(x))
}

///|
async test "with all said that has to be, it comes to what is meant" {
  let (from, many) = (
    number("AXIOM_RANDOM_FIRST", 1),
    number("AXIOM_RANDOM_MANY", 150),
  )
  let engine = number("AXIOM_ENGINE", 1) != 0
  let tally : Map[String, Int32] = Map([])
  let note = (what : String) => tally[what] = tally.get(what).unwrap_or(0) + 1
  let wrong = []
  let differs = (seed : Int32, set : Set, why : String) => {
    println("WRONG \{seed} \{set.show()}\n  \{why}")
    wrong.push(seed)
  }
  // How many there were and what became of each, so that none is left out without a word.
  let mut dispatches = 0
  for seed in from..<(from + many) {
    let dice = Dice::new(seed, 11UL)
    let set = dice.set().saying(dice)
    let silent = set.saying_nothing_over()
    let back = silent.plain().carried.map(one => those([one]))
    back.sort()
    let told = silent.told_back()
    if told != back.join(", ") {
      differs(
        seed,
        silent,
        "the check asks for \{told}, and it should for \{back.join(", ")}",
      )
    }
    let said = (one : (R) -> Bool) => {
      set.parts().iter().any(rules => rules.iter().any(one))
    }
    if said(r => r.as_read is [_, ..]) {
      note("goes by what was there")
    }
    let limits = () => [0L, 1L, 5L, 7L, 12L][dice.roll(5)]
    // The engine is opened once for the first four.
    let limit = limits()
    let data = Array::makei(24, n => {
      dice.data(set.one, n >= 4, if n < 4 { limit } else { limits() })
    })
    let mut hangs = false
    let mut loses = false
    for d in data {
      let every = set.ids(d)
      let ids = every[dice.roll(every.length())]
      let (hand, lost) = by_hand(set, d, ids)
      guard hand is Some(hand) else {
        differs(seed, set, "\{@debug.to_string(d)}: it hangs on who is first")
        continue
      }
      if in_orders(set, d, ids, dice, 6) != [hand] {
        hangs = true
      }
      for one in lost {
        loses = true
        let r = set.parts()[one.part][one.rule]
        if !r.over.contains(one.column) {
          differs(
            seed,
            set,
            "\{@debug.to_string(d)}: \{@debug.to_string(one)}, and it is not said",
          )
        }
      }
    }
    if hangs {
      note("where one has to wait for the other it comes to something else")
      if !said(r => r.as_read is [_, ..]) {
        differs(seed, set, "it hangs on who is first, and nothing says so")
      }
    }
    if set.plain().outright is [_, ..] {
      note(
        "puts outright: \{if loses { "something is lost" } else { "nothing is" }}",
      )
    }
    if said(r => r.over is [_, ..]) {
      note(
        "puts over: \{if loses { "something is lost" } else { "nothing is" }}",
      )
    }
    if engine {
      let some = data[:4].to_owned()
      let got = does(set, some)
      dispatches += got.length()
      for n, d in some {
        // Which of the rows stands first by its id is not known: it has to be what comes of one of the ways.
        let every = set.ids(d)
        if !every.iter().any(ids => by_hand(set, d, ids).0 == Some(got[n])) {
          differs(
            seed,
            set,
            "\{@debug.to_string(d)}: the engine comes to \{got[n]}, by hand \{by_hand(set, d, every[0]).0.unwrap_or("nothing certain")}",
          )
        }
      }
    }
  }
  for what, n in tally {
    println("TALLY \{what} = \{n}")
  }
  println("COUNTED \{many}, dispatches \{dispatches}, wrong \{wrong.length()}")
  if engine {
    assert_eq(dispatches, many * 4)
  }
  assert_eq(wrong, [])
}
