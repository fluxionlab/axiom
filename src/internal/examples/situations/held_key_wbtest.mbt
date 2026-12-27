// Two rules that look for the desk that holds a number, and make one where there is none. The key holds only
// while a desk is free or held; one that is done with has the number still, and not the key. The one that makes
// the desk does nothing more to it, and the other finds that desk. So it has to be said which of them is first, also where
// both do the same.

///|
/// What is done to the desk that is found.
priv enum WhenFound {
  Nothing
  Adds(Int64)
  Ends
}

///|
/// The desk number 1, or a new one with it, which has `n` and is `born` in a state.
fn number_one(
  d_pen : @m.Pen[Desk],
  found : WhenFound,
  place : Int32?,
  born~ : St = P,
  n~ : Int64 = 0L,
) -> @m.Step[Sit] {
  let d = d_pen.entity()
  let f = d.f
  @m.at(
    d,
    _ => {
      @m.by_key_while(
        [f.k.matches(@m.lit(1L))],
        f.st.in_([P, H]),
        missing=d_pen.births(_ => {
          [f.k.from(@m.lit(1L)), f.n.from(@m.lit(n)), f.st.born(born)]
        }),
      )
    },
    (x, _) => {
      in_its_turn(
        d_pen,
        place,
        @m.always(
          match found {
            Nothing => @m.skip(why="there is one")
            Adds(more) => d_pen.apply(x.set(f.n, x[f.n] + @m.lit(more)))
            Ends => d_pen.apply(x.moves(f.st, from=[P, H], to=D, or_refuse=no))
          },
        ),
      )
    },
  )
}

///|
/// Listed either way, on both databases. `there`: the desk number 1 that is there before, if any.
async fn looks_or_makes(
  name : String,
  expect : String,
  there : (Int64, St)?,
  rules : (@m.Pen[Desk], Sit) -> Array[@m.Step[Sit]],
  asks~ : String = "",
) -> Unit {
  for round in [false, true] {
    let desk_pen = desks_with(true)
    let desk = desk_pen.entity()
    let m = @m.module_("desks", [desk.part(), sit.part()], wires=w => {
      w.when_asked(sit, (i, _) => {
        let rules = rules(desk_pen, i)
        if round {
          rules.rev_in_place()
        }
        rules
      })
    })
    let name = if round { "\{name}, listed the other way" } else { name }
    came(name, expect, m, [("Desk", "\"k\", \"n\", \"st\"")], asks~, async fn(
      t,
    ) {
      // The payload has to name one.
      let other = t.seed(desk, [
        @trial.holds(desk.f.k, 9L),
        @trial.holds(desk.f.n, 9L),
        @trial.holds(desk.f.st, P),
      ])
      let id = match there {
        Some((n, st)) =>
          t.seed(desk, [
            @trial.holds(desk.f.k, 1L),
            @trial.holds(desk.f.n, n),
            @trial.holds(desk.f.st, st),
          ])
        None => other
      }
      ignore(
        t.app().dispatch(sit, by=t.door().system("c"), [sit.f.desk.to(id)]),
      )
    })
  }
}

///|
fn both_look(
  a : (WhenFound, Int32?),
  b : (WhenFound, Int32?),
) -> (@m.Pen[Desk], Sit) -> Array[@m.Step[Sit]] {
  (d, _) => [number_one(d, a.0, a.1), number_one(d, b.0, b.1)]
}

///|
/// In what two such rules meet, and in what they do if they do something to the desk.
const WHICH_DESKS : String = "Sit#1 ; Sit#2: which Desk there are"

///|
async test "two that do the same to the desk they find: it is all one who is first, and it is said" {
  for
    case in [
      ("none there", None, "1 1 p, 9 9 p"),
      ("one there", Some((5L, H)), "1 7 h, 9 9 p"),
      ("one there that is done with", Some((5L, D)), "1 1 p, 1 5 d, 9 9 p"),
    ] {
    let (name, there, expect) = case
    looks_or_makes(
      "\{name}, nothing said",
      "needs an order",
      there,
      both_look((Adds(1L), None), (Adds(1L), None)),
      asks="\{WHICH_DESKS}, Desk.n",
    )
    looks_or_makes(
      name,
      expect,
      there,
      both_look((Adds(1L), Some(0)), (Adds(1L), Some(1))),
    )
  }
  looks_or_makes(
    "nothing where it is found, nothing said",
    "needs an order",
    None,
    both_look((Nothing, None), (Nothing, None)),
    asks=WHICH_DESKS,
  )
  looks_or_makes(
    "nothing where it is found",
    "1 0 p, 9 9 p",
    None,
    both_look((Nothing, Some(0)), (Nothing, Some(1))),
  )
}

///|
async test "two that do not do the same to the desk they find: it has to be said who is first" {
  // Whoever is second does its own, and the first none: so the two orders end otherwise.
  let more = both_look((Adds(1L), None), (Adds(2L), None))
  let which_and_n = "\{WHICH_DESKS}, Desk.n"
  looks_or_makes("none there", "needs an order", None, more, asks=which_and_n)
  looks_or_makes(
    "one there that is done with",
    "needs an order",
    Some((5L, D)),
    more,
    asks=which_and_n,
  )
  // It is there for both, and both only add to it. But that it is there is not known at the start.
  looks_or_makes(
    "one there",
    "needs an order",
    Some((5L, P)),
    more,
    asks=which_and_n,
  )
  looks_or_makes(
    "one of them does nothing",
    "needs an order",
    None,
    both_look((Adds(1L), None), (Nothing, None)),
    asks=WHICH_DESKS,
  )
  let ends = both_look((Ends, None), (Adds(1L), None))
  let which_and_st = "\{WHICH_DESKS}, Desk.st"
  looks_or_makes(
    "one of them ends it",
    "needs an order",
    None,
    ends,
    asks=which_and_st,
  )
  looks_or_makes(
    "one of them ends it, one there",
    "needs an order",
    Some((5L, P)),
    ends,
    asks=which_and_st,
  )
}

///|
async test "it is said who is first" {
  let more = both_look((Adds(1L), Some(0)), (Adds(2L), Some(1)))
  looks_or_makes("none there", "1 2 p, 9 9 p", None, more)
  looks_or_makes("one there", "1 8 p, 9 9 p", Some((5L, P)), more)
  looks_or_makes(
    "one there that is done with",
    "1 2 p, 1 5 d, 9 9 p",
    Some((5L, D)),
    more,
  )
  // The number is given up, and the second makes a new one with it.
  let ends = both_look((Ends, Some(0)), (Adds(1L), Some(1)))
  looks_or_makes("ended first", "1 0 p, 1 5 d, 9 9 p", Some((5L, P)), ends)
  looks_or_makes("made, and so not ended", "1 1 p, 9 9 p", None, ends)
  let ends = both_look((Ends, Some(1)), (Adds(1L), Some(0)))
  looks_or_makes("ended last", "1 6 d, 9 9 p", Some((5L, P)), ends)
  looks_or_makes("made first, and ended", "1 0 d, 9 9 p", None, ends)
}

///|
/// The one that is born done with has the number and not the key: it is not the desk that was looked for. So whoever comes
/// after it makes one of its own. The other way round the one that has the key is found, and none is made.
async test "one makes a desk that has not the key it has looked for" {
  let each_its_own = (first : Int32?, second : Int32?) => {
    (d : @m.Pen[Desk], _ : Sit) => {
      [
        number_one(d, Adds(2L), first, born=D, n=3L),
        number_one(d, Adds(2L), second),
      ]
    }
  }
  looks_or_makes(
    "none there, nothing said",
    "needs an order",
    None,
    each_its_own(None, None),
    asks="\{WHICH_DESKS}, Desk.n",
  )
  let expect = "1 0 p, 1 3 d, 9 9 p"
  looks_or_makes("none there", expect, None, each_its_own(Some(0), Some(1)))
  looks_or_makes(
    "none there, the other first",
    "1 2 p, 9 9 p",
    None,
    each_its_own(Some(1), Some(0)),
  )
}
