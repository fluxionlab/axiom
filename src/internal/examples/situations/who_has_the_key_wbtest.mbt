// Every way to give up a number or to come to have one, against every way to take the row with it. An order is asked for in
// all of them but one, for that is told by the columns and not by the numbers; what it comes to is told by who is first, and here
// it is shown where that differs. The rules are those of the random check beside this.

///|
/// Said of nobody they are not opened, whichever is listed first. Then either of the two is said to be first, and it comes
/// to what is worked out by hand; `said`: with the one first, and with the other first. On both databases, and there are
/// two boats: 1 5 p and 2 0 p. `free`: the two have no column between them, so nothing is asked and it comes to that as well
/// where nothing is said.
async fn boats_meet(
  held : Bool,
  pair : Array[Berth],
  said? : (String, String),
  free~ : Bool = false,
) -> Unit {
  let boats = [(1L, 5L, "p"), (2L, 0L, "p")]
  let run = async fn(expect : String, rules : Array[OnBoats], note : String) {
    let name = "\{rules.map(r => r.t()).join("; ")}\{if held { ", while held" } else { "" }}\{note}"
    on_both(name, expect, store => boats_by_engine(store, rules, boats, held))
  }
  for turned in [false, true] {
    let unsaid : Array[OnBoats] = pair.map(berth => { berth, place: None, })
    if turned {
      unsaid.rev_in_place()
    }
    let end = match said {
      Some((end, _)) if free => end
      _ => "needs an order"
    }
    run(end, unsaid, "")
    let rules : Array[OnBoats] = pair.mapi((i, berth) => {
      berth,
      place: Some(if turned { 1 - i } else { i }),
    })
    guard boats_every_way(rules, boats, held) is [hand] else {
      fail("there is one way where all is said")
    }
    let expect = match said {
      None => hand
      Some(said) => if turned { said.1 } else { said.0 }
    }
    assert_eq(hand, expect)
    run(
      expect,
      rules,
      if turned {
        ", the other first"
      } else {
        ", the one first"
      },
    )
  }
}

///|
/// The same, where it comes to one end whoever is first.
async fn boats_agree(
  expect : String,
  held : Bool,
  pair : Array[Berth],
  free~ : Bool = false,
) -> Unit {
  boats_meet(held, pair, said=(expect, expect), free~)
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
    To(0, CastOff),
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
        boats_meet(held, [give, take])
      }
    }
  }
}

///|
async test "whoever makes a row with another number goes by who had it" {
  let other = Looks(1L, Nothing, { ..as_new(0L), k: 7L, })
  boats_meet(
    true,
    [To(0, Ends), other],
    said=("1 5 d, 2 0 p, 7 0 p | 0", "1 5 d, 2 0 p | 0"),
  )
  boats_meet(
    false,
    [To(0, Comes(3L)), other],
    said=("2 0 p, 3 5 p, 7 0 p | 0", "2 0 p, 3 5 p | 0"),
  )
  let gone = ("2 0 p, 7 0 p | 0", "2 0 p | 0")
  boats_meet(false, [To(0, CastOff), other], said=gone)
  boats_meet(false, [Fills(0), other], said=gone)
  // It is born in a state in which it does not have the number.
  boats_meet(
    true,
    [To(0, Ends), Looks(1L, Nothing, { ..as_new(0L), done: true, })],
    said=("1 0 d, 1 5 d, 2 0 p | 0", "1 5 d, 2 0 p | 0"),
  )
  // Whatever becomes of its state, a key without a condition stays.
  boats_agree(
    "1 6 d, 2 0 p | 0",
    false,
    [To(0, Ends), Looks(1L, Adds(1L), as_new(0L))],
    free=true,
  )
}

///|
async test "whoever is the first to have a number meets whoever takes the row with it or makes one" {
  for held in [false, true] {
    // Nobody has number 8.
    let of_8 = (k : Int64) => Looks(8L, Nothing, { ..as_new(0L), k, })
    for i, give in [To(1, Comes(8L)), New(8L)] {
      boats_meet(held, [give, of_8(8L)])
      if !held {
        boats_meet(held, [give, Sure(8L, Nothing, 0L)])
      }
      // The other makes one with number 7, unless it finds number 8 by then.
      let said = [
        ("1 5 p, 8 0 p | 0", "1 5 p, 7 0 p, 8 0 p | 0"),
        ("1 5 p, 2 0 p, 8 9 p | 0", "1 5 p, 2 0 p, 7 0 p, 8 9 p | 0"),
      ]
      boats_meet(held, [give, of_8(7L)], said=said[i])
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
    let same = async fn(expect, a, b) { boats_agree(expect, held, [a, b]) }
    let meet = async fn(a, b) { boats_meet(held, [a, b]) }
    // Only the second finds one, and does what both would do.
    same("\{rest}, 8 1 p | 0", made(Adds(1L)), made(Adds(1L)))
    same("\{rest}, 8 0 p | 0", made(Nothing), made(Nothing))
    same("\{rest}, 8 14 p | 0", made(Twice, n=7L), made(Twice, n=7L))
    same("\{rest}, 8 0 h | 0", made(Holds), made(Holds))
    same(
      "\{rest}, 8 0 p | 1",
      made(Nothing, pass=true),
      made(Nothing, pass=true),
    )
    meet(made(Adds(1L)), made(Adds(2L)))
    meet(made(Adds(1L)), made(Nothing))
    meet(made(Ends), made(Adds(1L)))
    meet(made(Nothing), made(Nothing, n=7L))
    meet(made(Nothing), made(Nothing, pass=true))
    // What is done goes by what has caused it.
    meet(made(AddsTold), made(AddsTold))
    // There is one, and it stays: both find it.
    let there = (with_ : With, n : Int64) => Looks(1L, with_, as_new(n))
    same("1 8 p, 2 0 p | 0", there(Adds(1L), 0L), there(Adds(2L), 7L))
    same("1 6 p, 2 0 p | 0", there(Adds(1L), 0L), there(Nothing, 0L))
    // Done with, it has its number still, unless the key has a condition.
    if held {
      meet(there(Ends, 0L), there(PutTo(1L), 0L))
    } else {
      same("1 1 d, 2 0 p | 0", there(Ends, 0L), there(PutTo(1L), 0L))
    }
  }
  let same = async fn(expect, a, b) { boats_agree(expect, false, [a, b]) }
  let meet = async fn(a, b) { boats_meet(false, [a, b]) }
  let sure = (with_ : With, n : Int64) => Berth::Sure(8L, with_, n)
  // One goes on with what it has made, and the other does not.
  same("\{rest}, 8 1 p | 0", sure(Adds(1L), 0L), made(Nothing))
  same("\{rest}, 8 0 p | 0", sure(Nothing, 0L), made(Nothing))
  meet(sure(Adds(1L), 0L), made(Adds(1L)))
  meet(sure(Nothing, 0L), made(Adds(1L)))
  meet(sure(Nothing, 0L), made(Nothing, n=7L))
  meet(sure(Nothing, 0L), made(Nothing, pass=true))
  same(
    "1 7 p, 2 0 p | 0",
    Sure(1L, Adds(1L), 0L),
    Looks(1L, Adds(1L), as_new(0L)),
  )
  // Both go on.
  same("\{rest}, 8 3 p | 0", sure(Adds(1L), 0L), sure(Adds(2L), 0L))
  meet(sure(Adds(1L), 0L), sure(Adds(1L), 7L))
  meet(sure(Twice, 7L), sure(Adds(1L), 7L))
  same("1 7 p, 2 0 p | 0", Sure(1L, Adds(1L), 0L), Sure(1L, Adds(1L), 7L))
}

///|
/// Two that do the very same. But the one that finds the row takes it away from its number, and so the next
/// finds none and makes another.
async test "two that make sure of a row, and give up its number" {
  for held in [false, true] {
    // Of number 1 there is one, of number 8 there is none; it is the same rules, and the same answer.
    for k in [1L, 8L] {
      let looks = (with_ : With) => Looks(k, with_, { ..as_new(0L), k, })
      let sure = (with_ : With) => Berth::Sure(k, with_, 0L)
      for with_ in [With::Comes(3L), CastOff] {
        boats_meet(held, [looks(with_), looks(with_)])
        if !held {
          boats_meet(held, [sure(with_), sure(with_)])
          boats_meet(held, [sure(with_), looks(Nothing)])
        }
      }
      let both = [looks(Ends), looks(Ends)]
      if held {
        boats_meet(held, both)
      } else {
        // The key has no condition: it is ended, and has its number.
        let rest = if k == 1L { "1 5 d, 2 0 p" } else { "1 5 p, 2 0 p, 8 0 d" }
        boats_agree("\{rest} | 0", held, both)
      }
      // It is given the number it has.
      let rest = if k == 1L { "1 5 p, 2 0 p" } else { "1 5 p, 2 0 p, 8 0 p" }
      boats_agree("\{rest} | 0", held, [looks(Comes(k)), looks(Comes(k))])
    }
  }
  // The one that comes second makes another.
  let one = Looks(1L, Comes(3L), as_new(0L))
  boats_agree("1 0 p, 2 0 p, 3 5 p | 0", false, [one, one])
}

///|
/// All of them said, on both databases, and there are 1 5 p and 2 0 p.
async fn boats_in_turn(expect : String, rules : Array[Berth]) -> Unit {
  let rules : Array[OnBoats] = rules.mapi((i, berth) => {
    berth,
    place: Some(i),
  })
  on_both(rules.map(r => r.t()).join("; "), expect, store => {
    boats_by_engine(store, rules, [(1L, 5L, "p"), (2L, 0L, "p")], false)
  })
}

///|
async test "one looks for the number that another has given to a new row" {
  let sure = (k : Int64, with_ : With) => Berth::Sure(k, with_, 0L)
  boats_in_turn("1 5 p, 2 0 p, 7 1 p | 0", [
    sure(8L, Comes(7L)),
    sure(7L, Adds(1L)),
  ])
  boats_in_turn("1 5 p, 2 0 p, 6 0 p | 0", [
    sure(8L, Comes(7L)),
    sure(7L, Comes(6L)),
  ])
  // The row that is there has another number by then, and the second makes one.
  boats_in_turn("1 5 p, 6 0 p, 7 0 p | 0", [
    sure(2L, Comes(7L)),
    sure(2L, Comes(8L)),
    sure(8L, Comes(6L)),
  ])
}

///|
async test "two that have to do with different numbers come to the same whoever is first" {
  for held in [false, true] {
    let looks = (k : Int64, with_ : With) => {
      Looks(k, with_, { ..as_new(0L), k, })
    }
    let same = async fn(expect, a, b) { boats_agree(expect, held, [a, b]) }
    let meet = async fn(a, b) { boats_meet(held, [a, b]) }
    // The number it is given is written down, and so is that by which it is found.
    same("1 6 p, 3 0 p | 0", looks(2L, Comes(3L)), looks(1L, Adds(1L)))
    // Which boat it is told is not known at the start: with another it would be the one that is looked for.
    same("1 6 p, 3 0 p | 0", To(1, Comes(3L)), looks(1L, Adds(1L)))
    same("1 6 p, 2 0 p, 8 0 p | 0", looks(8L, Comes(3L)), looks(1L, Adds(1L)))
    same("3 5 p, 4 0 p | 0", looks(1L, Comes(3L)), looks(2L, Comes(4L)))
    // Whoever finds a row by its number and removes it, leaves that number.
    same("1 6 p | 0", looks(2L, CastOff), looks(1L, Adds(1L)))
    same(" | 0", looks(1L, CastOff), looks(2L, CastOff))
    // The one gets the number the other looks for.
    meet(looks(2L, Comes(1L)), looks(1L, Adds(1L)))
    meet(looks(2L, Comes(8L)), looks(8L, Adds(1L)))
    if !held {
      let sure = (k : Int64, with_ : With) => Berth::Sure(k, with_, 0L)
      same("1 6 p, 2 0 p, 7 0 p | 0", sure(8L, Comes(7L)), looks(1L, Adds(1L)))
      same("1 6 p | 0", sure(2L, CastOff), looks(1L, Adds(1L)))
      meet(sure(8L, Comes(1L)), looks(1L, Adds(1L)))
    }
  }
}

///|
/// A place on a board, of which the key has two columns.
struct Peg {
  a : @m.Field[Peg, Int64, @m.Mutable]
  b : @m.Field[Peg, Int64, @m.Mutable]
  n : @m.Field[Peg, Int64, @m.Mutable]
}

///|
let peg_pen : @m.Pen[Peg] = @m.pen(
  @m.name("Peg"),
  c => {
    a: c.mutable("a", @m.int),
    b: c.mutable("b", @m.int),
    n: c.mutable("n", @m.int),
  },
  keys=c => [@m.key([c.a.col(), c.b.col()], or_refuse=no)],
)

///|
let peg : @m.Entity[Peg] = peg_pen.entity()

///|
struct Shift {
  peg : @m.Field[Shift, @m.Id[Peg], @m.Told]
  a : @m.Field[Shift, Int64, @m.Told]
}

///|
let shift : @m.Interaction[Shift, Unit, @m.System] = @m.interaction(
  "Shift",
  who=@m.system,
  outcome=@m.done(),
  i => {
    peg: i.arg_id("peg_id", @m.name("Peg"), @m.anyones()),
    a: i.arg("a", @m.int),
  },
)

///|
/// There is one at 1 1, which cells are written into by as many rules as there are lists; and another rule
/// looks for the one at `a` `b`, or makes it. Said of nobody it is not opened; `last` is what it comes to where the one
/// that looks is last, and `first` where it is first.
async fn pegs(
  name : String,
  last : String,
  first : String,
  a : Int64,
  b : Int64,
  sets : (@m.Host[Peg, Shift], @m.Event[Peg, Shift]) -> Array[
    Array[@m.Effect[Peg, Shift]],
  ],
  many : Int32,
  by_key~ : Bool = false,
) -> Unit {
  let f = peg.f
  for one in [(None, "needs an order"), (Some(many), last), (Some(-1), first)] {
    let place = (nth : Int32) => if one.0 is None { None } else { Some(nth) }
    let m = @m.module_("board", [peg.part(), shift.part()], wires=w => {
      w.when_asked(shift, (i, _) => {
        let rules = Array::makei(many, nth => {
          @m.at(
            peg,
            e => {
              if by_key {
                @m.by_key(
                  [f.a.matches(@m.lit(1L)), f.b.matches(@m.lit(1L))],
                  missing=@m.skip(why="none"),
                )
              } else {
                @m.by_id(e[i.peg])
              }
            },
            (x, e) => {
              let all = sets(x, e)[nth]
              in_its_turn(
                peg_pen,
                place(nth),
                @m.always(peg_pen.apply(all[0], more=all[1:].to_owned())),
              )
            },
          )
        })
        rules.push(
          @m.at(
            peg,
            _ => {
              @m.by_key(
                [f.a.matches(@m.lit(a)), f.b.matches(@m.lit(b))],
                missing=peg_pen.births(_ => {
                  [
                    f.a.from(@m.lit(a)),
                    f.b.from(@m.lit(b)),
                    f.n.from(@m.lit(0L)),
                  ]
                }),
              )
            },
            (x, _) => {
              in_its_turn(
                peg_pen,
                one.0,
                @m.always(peg_pen.apply(x.set(f.n, x[f.n] + @m.lit(1L)))),
              )
            },
          ),
        )
        rules
      })
    })
    came(
      "\{name}: \{@debug.to_string(one.0)}",
      one.1,
      m,
      [("Peg", "\"a\", \"b\", \"n\"")],
      async fn(t) {
        let id = t.seed(peg, [
          @trial.holds(f.a, 1L),
          @trial.holds(f.b, 1L),
          @trial.holds(f.n, 5L),
        ])
        ignore(
          t
          .app()
          .dispatch(shift, by=t.door().system("c"), [
            shift.f.peg.to(id),
            shift.f.a.to(2L),
          ]),
        )
      },
    )
  }
}

///|
async test "a key of two columns, which are written together or each by another" {
  let f = peg.f
  let both = (x : @m.Host[Peg, Shift], e : @m.Event[Peg, Shift]) => {
    [[x.set(f.a, e[shift.f.a]), x.set(f.b, @m.lit(3L))]]
  }
  pegs("it comes there", "2 3 6", "refused", 2L, 3L, both, 1)
  pegs("it was there", "1 1 0, 2 3 5", "2 3 6", 1L, 1L, both, 1)
  // It is never there, for both are written at once.
  pegs("not half of the way", "2 1 0, 2 3 5", "2 1 0, 2 3 5", 2L, 1L, both, 1)
  pegs("nor the other half", "1 3 0, 2 3 5", "1 3 0, 2 3 5", 1L, 3L, both, 1)
  // Neither of the two knows where it comes to. It is refused by where it is when all of them are done, and not by what
  // it was on the way there.
  let each = (x : @m.Host[Peg, Shift], e : @m.Event[Peg, Shift]) => {
    [[x.set(f.a, e[shift.f.a])], [x.set(f.b, @m.lit(3L))]]
  }
  pegs("by two of them", "2 3 6", "refused", 2L, 3L, each, 2)
  pegs(
    "half of the way by one of two", "2 1 0, 2 3 5", "2 1 0, 2 3 5", 2L, 1L, each,
    2,
  )
  // What is added to may be more by then.
  let more = (x : @m.Host[Peg, Shift], _ : @m.Event[Peg, Shift]) => {
    [[x.set(f.a, x[f.a] + @m.lit(1L))], [x.set(f.a, x[f.a] + @m.lit(1L))]]
  }
  pegs("both add to it", "3 1 6", "refused", 3L, 1L, more, 2)
  // Each finds it by the key it has: the first moves it away from there, and the second finds none.
  pegs(
    "both add to the one with a key",
    "2 1 5, 3 1 0",
    "2 1 5, 3 1 0",
    3L,
    1L,
    more,
    2,
    by_key=true,
  )
}

///|
/// The new row has not the key that was looked for: another number, or a state in which it has none. So the other does not
/// find it; but where the other is first, it is found what that has made.
async test "one looks for a number and makes a row without it, another makes one with it" {
  for held in [false, true] {
    boats_meet(
      held,
      [Looks(8L, Adds(1L), { ..as_new(0L), k: 7L, }), made(Adds(1L))],
      said=("1 5 p, 2 0 p, 7 0 p, 8 0 p | 0", "1 5 p, 2 0 p, 8 1 p | 0"),
    )
  }
  boats_meet(
    true,
    [Looks(8L, Adds(1L), { ..as_new(3L), k: 8L, done: true, }), made(Adds(1L))],
    said=("1 5 p, 2 0 p, 8 0 p, 8 3 d | 0", "1 5 p, 2 0 p, 8 1 p | 0"),
  )
}
