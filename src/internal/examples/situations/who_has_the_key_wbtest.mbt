// Every way to give up a number or to come to have one, against every way to take the row with it: whether it
// has to be said who is first. The rules are those of the random check beside this.

///|
/// Said of nobody, and listed either way, on both databases. There are two boats: 1 5 p and 2 0 p.
async fn boats_meet(expect : String, held : Bool, pair : Array[Berth]) -> Unit {
  let rules : Array[OnBoats] = pair.map(berth => { berth, place: None, })
  for turned in [false, true] {
    if turned {
      rules.rev_in_place()
    }
    let name = "\{rules.map(r => r.t()).join("; ")}\{if held { ", while held" } else { "" }}"
    on_both(name, expect, store => {
      boats_by_engine(store, rules, [(1L, 5L, "p"), (2L, 0L, "p")], held).0
    })
  }
}

///|
fn as_new(n : Int64) -> AsNew {
  { k: 1L, n, told: false, done: false, pass: false, }
}

///|
async test "whoever changes who has a number meets whoever takes the row with it or makes one" {
  let gives = [
    To(0, Ends), // it is out of the condition of the key
    To(0, Comes(3L)),
    To(0, Leaves),
    Fills(0), // it goes along with another
    To(1, Comes(1L)),
    New(1L),
  ]
  for held in [false, true] {
    let takes = [
      Looks(1L, Nothing, as_new(0L)),
      Looks(1L, Nothing, { ..as_new(0L), told: true, }),
      Looks(1L, Nothing, { ..as_new(0L), pass: true, }),
    ]
    if !held {
      takes.push(Sure(1L, Nothing, 0L))
    }
    for i, give in gives {
      // Without a condition its state is nothing to the key.
      if i == 0 && !held {
        continue
      }
      for take in takes {
        boats_meet("needs an order", held, [give, take])
      }
    }
  }
}

///|
async test "whoever makes a row with another number goes by who had it" {
  let other = Looks(1L, Nothing, { ..as_new(0L), k: 7L, })
  boats_meet("1 5 d, 2 0 p | 0", true, [To(0, Ends), other])
  boats_meet("2 0 p, 3 5 p | 0", false, [To(0, Comes(3L)), other])
  boats_meet("2 0 p | 0", false, [To(0, Leaves), other])
  boats_meet("2 0 p | 0", false, [Fills(0), other])
  // It is born in a state in which it does not have the number.
  boats_meet("1 5 d, 2 0 p | 0", true, [
    To(0, Ends),
    Looks(1L, Nothing, { ..as_new(0L), done: true, }),
  ])
  // Whatever becomes of its state, a key without a condition stays.
  boats_meet("1 6 d, 2 0 p | 0", false, [
    To(0, Ends),
    Looks(1L, Adds(1L), as_new(0L)),
  ])
}

///|
async test "whoever is the first to have a number meets whoever takes the row with it or makes one" {
  for held in [false, true] {
    // Nobody has number 8.
    let of_8 = (k : Int64) => Looks(8L, Nothing, { ..as_new(0L), k, })
    for i, give in [To(1, Comes(8L)), New(8L)] {
      boats_meet("needs an order", held, [give, of_8(8L)])
      if !held {
        boats_meet("needs an order", held, [give, Sure(8L, Nothing, 0L)])
      }
      let rest = ["1 5 p, 7 0 p, 8 0 p | 0", "1 5 p, 2 0 p, 7 0 p, 8 9 p | 0"]
      boats_meet(rest[i], held, [give, of_8(7L)])
    }
  }
}

///|
/// Number 8 is nobody's.
fn made(with_ : With, n~ : Int64 = 0L, pass~ : Bool = false) -> Berth {
  Looks(8L, with_, { ..as_new(n), k: 8L, pass, })
}

///|
async test "two that take the row with one number or make it" {
  let rest = "1 5 p, 2 0 p"
  for held in [false, true] {
    let meet = async fn(expect, a, b) { boats_meet(expect, held, [a, b]) }
    let ask = "needs an order"
    // Only the second finds one, and does what both would do.
    meet("\{rest}, 8 1 p | 0", made(Adds(1L)), made(Adds(1L)))
    meet("\{rest}, 8 0 p | 0", made(Nothing), made(Nothing))
    meet("\{rest}, 8 14 p | 0", made(Twice, n=7L), made(Twice, n=7L))
    meet("\{rest}, 8 0 h | 0", made(Holds), made(Holds))
    meet(
      "\{rest}, 8 0 p | 1",
      made(Nothing, pass=true),
      made(Nothing, pass=true),
    )
    meet(ask, made(Adds(1L)), made(Adds(2L)))
    meet(ask, made(Adds(1L)), made(Nothing))
    meet(ask, made(Ends), made(Adds(1L)))
    meet(ask, made(Nothing), made(Nothing, n=7L))
    meet(ask, made(Nothing), made(Nothing, pass=true))
    // What is done goes by what has caused it.
    meet(ask, made(AddsTold), made(AddsTold))
    // There is one, and it stays: both find it.
    let there = (with_ : With, n : Int64) => Looks(1L, with_, as_new(n))
    meet("1 8 p, 2 0 p | 0", there(Adds(1L), 0L), there(Adds(2L), 7L))
    meet("1 6 p, 2 0 p | 0", there(Adds(1L), 0L), there(Nothing, 0L))
    // Done with, it has its number still, unless the key has a condition.
    meet(
      if held {
        ask
      } else {
        "1 1 d, 2 0 p | 0"
      },
      there(Ends, 0L),
      there(PutTo(1L), 0L),
    )
  }
  let meet = async fn(expect, a, b) { boats_meet(expect, false, [a, b]) }
  let ask = "needs an order"
  let sure = (with_ : With, n : Int64) => Berth::Sure(8L, with_, n)
  // One goes on with what it has made, and the other does not.
  meet("\{rest}, 8 1 p | 0", sure(Adds(1L), 0L), made(Nothing))
  meet("\{rest}, 8 0 p | 0", sure(Nothing, 0L), made(Nothing))
  meet(ask, sure(Adds(1L), 0L), made(Adds(1L)))
  meet(ask, sure(Nothing, 0L), made(Adds(1L)))
  meet(ask, sure(Nothing, 0L), made(Nothing, n=7L))
  meet(
    "1 7 p, 2 0 p | 0",
    Sure(1L, Adds(1L), 0L),
    Looks(1L, Adds(1L), as_new(0L)),
  )
  // Both go on.
  meet("\{rest}, 8 3 p | 0", sure(Adds(1L), 0L), sure(Adds(2L), 0L))
  meet(ask, sure(Adds(1L), 0L), sure(Adds(1L), 7L))
  meet(ask, sure(Twice, 7L), sure(Adds(1L), 7L))
  meet("1 7 p, 2 0 p | 0", Sure(1L, Adds(1L), 0L), Sure(1L, Adds(1L), 7L))
}

///|
/// Two that do the very same. But the one that finds the row takes it away from its number, and so the next
/// finds none and makes another.
async test "two that make sure of a row, and give up its number" {
  let ask = "needs an order"
  for held in [false, true] {
    // Of number 1 there is one, of number 8 there is none; it is the same rules, and the same answer.
    for k in [1L, 8L] {
      let looks = (with_ : With) => Looks(k, with_, { ..as_new(0L), k, })
      let sure = (with_ : With) => Berth::Sure(k, with_, 0L)
      for with_ in [With::Comes(3L), Leaves] {
        boats_meet(ask, held, [looks(with_), looks(with_)])
        if !held {
          boats_meet(ask, held, [sure(with_), sure(with_)])
          boats_meet(ask, held, [sure(with_), looks(Nothing)])
        }
      }
      let both = [looks(Ends), looks(Ends)]
      if held {
        boats_meet(ask, held, both)
      } else {
        // The key has no condition: it is ended, and has its number.
        let rest = if k == 1L { "1 5 d, 2 0 p" } else { "1 5 p, 2 0 p, 8 0 d" }
        boats_meet("\{rest} | 0", held, both)
      }
      // It is given the number it has.
      let rest = if k == 1L { "1 5 p, 2 0 p" } else { "1 5 p, 2 0 p, 8 0 p" }
      boats_meet("\{rest} | 0", held, [looks(Comes(k)), looks(Comes(k))])
    }
  }
  // It is said who is first.
  let one : OnBoats = {
    berth: Looks(1L, Comes(3L), as_new(0L)),
    place: Some(0),
  }
  on_both("one after the other", "1 0 p, 2 0 p, 3 5 p | 0", store => {
    boats_by_engine(
      store,
      [one, { ..one, place: Some(1), }],
      [(1L, 5L, "p"), (2L, 0L, "p")],
      false,
    ).0
  })
}
