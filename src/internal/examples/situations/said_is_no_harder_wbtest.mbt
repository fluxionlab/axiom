// Two rules that go through the same rows. It is said which of the two is first, and in which order the rows of each have
// their turns; the one does not say the other, and as long as one of them is missing it is asked for. The second finds
// each row as the first has left it, and what it asks is what is so by then.

///|
/// `held`: how many of its buns are in `H`. `here`: how many are in `P` or in `H`.
struct Salver {
  held : @m.Field[Salver, Int64, @m.Derived]
  here : @m.Field[Salver, Int64, @m.Derived]
}

///|
let salver_pen : @m.Pen[Salver] = @m.pen(@m.name("Salver"), c => {
  held: c.derived("held", @m.int),
  here: c.derived("here", @m.int),
})

///|
let salver : @m.Entity[Salver] = salver_pen.entity()

///|
/// `on`: the bun it stands on, and goes along with.
struct Bun {
  nr : @m.Field[Bun, Int64, @m.Fixed]
  salver : @m.Field[Bun, @m.Id[Salver], @m.Link]
  on : @m.Field[Bun, @m.Id[Bun]?, @m.Link]
  st : @m.Field[Bun, St, @m.Staged]
}

///|
let bun_name : @m.Name[Bun] = @m.name("Bun")

///|
let bun_pen : @m.Pen[Bun] = @m.pen(bun_name, c => {
  nr: c.col("nr", @m.int),
  salver: c.refers("salver_id", salver.name),
  on: c.refers_opt("on_id", bun_name, on_remove=RemoveToo),
  st: c.state("st", all=all_st, born=[P, H, D]),
})

///|
let bun : @m.Entity[Bun] = bun_pen.entity()

///|
struct Serves {
  salver : @m.Field[Serves, @m.Id[Salver], @m.Told]
}

///|
/// What is done with every bun of the salver.
#derive(Eq, Debug)
priv enum With_buns {
  /// As long as none is held, it is done with.
  Done_with
  /// It is taken away if it is in `P`.
  Eaten
  /// As long as there are fewer than nine here, one that is in `P` is held. It says that it could be done with one
  /// that is in `D` as well, which would then be here once more; but none of them is found in it.
  Held_too
}

///|
/// `place`: when it has its turn, if that is said. `in_line`: one bun after the other.
fn With_buns::step(
  self : With_buns,
  i : Serves,
  place : Int32?,
  in_line : Bool,
) -> @m.Step[Serves] {
  let f = bun.f
  let through = if in_line {
    Some(bun_pen.rows_in_turn(by=[f.nr.rising()]))
  } else {
    None
  }
  let each = (does : (@m.Host[Bun, Serves]) -> @m.Cases[Bun, Serves]) => {
    @m.each(
      bun,
      within=f.salver,
      of=e => e[i.salver],
      where_=(_, _) => @m.lit(1L).less(@m.lit(2L)),
      through?,
      (x, _) => in_its_turn(bun_pen, place, does(x)),
    )
  }
  let done_with = (x : @m.Host[Bun, Serves]) => {
    @m.when(
      x[f.salver.then(salver.f.held)].less(@m.lit(1L)),
      bun_pen.apply(x.moves(f.st, from=[P, H], to=D, or_refuse=no)),
    ).otherwise(@m.skip(why="one is held"))
  }
  match self {
    Done_with => each(done_with)
    Eaten =>
      each(x => {
        @m.when(x[f.st].among([P]), bun_pen.apply(x.remove())).otherwise(
          @m.skip(why="it is not there to be eaten"),
        )
      })
    Held_too =>
      each(x => {
        @m.when(
          x[f.st].among([P]) & x[f.salver.then(salver.f.here)].less(@m.lit(9L)),
          bun_pen.apply(x.moves(f.st, from=[P, D], to=H, or_refuse=no)),
        ).otherwise(@m.skip(why="there is no need"))
      })
  }
}

///|
/// Two of them, and which of the two is said to be first, if it is said. `buns`: their states, each standing on the one
/// with this number, if it stands on one.
priv struct Two_go_through {
  does : (With_buns, With_buns)
  buns : Array[(St, Int32?)]
  first : Int32?
  in_line : (Bool, Bool)
  comes_to : String
}

///|
async test "who is first of two rules, and in which order the rows of each have their turns, are both said" {
  let cases = []
  let two : Array[(St, Int32?)] = [(P, None), (P, None)]
  // What it comes to where the one is first, and where the other is.
  let pairs : Array[
    ((With_buns, With_buns), Array[(St, Int32?)], String, String),
  ] = [
    ((Done_with, Done_with), two, "1 d, 2 d", "1 d, 2 d"),
    (
      (Eaten, Eaten),
      [(D, None), (H, None), (P, Some(0))],
      "1 d, 2 h",
      "1 d, 2 h",
    ),
    ((Held_too, Held_too), two, "1 h, 2 h", "1 h, 2 h"),
    // The first brings them into the state that is counted, or they are gone by from there on.
    ((Held_too, Done_with), two, "1 h, 2 h", "1 d, 2 d"),
  ]
  for one in pairs {
    let (does, buns, one_first, other_first) = one
    for first in ([None, Some(0), Some(1)] : Array[Int32?]) {
      for
        in_line in [(false, false), (true, false), (false, true), (true, true)] {
        let comes_to = match (first, in_line) {
          (Some(first), (true, true)) =>
            if first == 0 {
              one_first
            } else {
              other_first
            }
          _ => "needs an order"
        }
        cases.push(Two_go_through::{ does, buns, first, in_line, comes_to, })
      }
    }
  }
  for one in cases {
    let serves = @m.interaction("Serves", who=@m.system, outcome=@m.done(), i => {
      ({ salver: i.arg_id("salver_id", salver.name, @m.anyones()), } : Serves)
    })
    let m = @m.module_("salvers", [salver.part(), bun.part(), serves.part()], wires=w => {
      w.when_asked(serves, (i, _) => {
        let place = (nth : Int32) => {
          one.first.map(first => if nth == first { 0 } else { 1 })
        }
        [
          one.does.0.step(i, place(0), one.in_line.0),
          one.does.1.step(i, place(1), one.in_line.1),
        ]
      })
      let f = bun.f
      w.compute(
        salver.f.held,
        @m.count(bun, by=f.salver, where_=x => x[f.st].among([H])),
      )
      w.compute(
        salver.f.here,
        @m.count(bun, by=f.salver, where_=x => x[f.st].among([P, H])),
      )
    })
    let first = one.first.map_or("nobody", nth => "\{nth}")
    on_both(
      "\{@debug.to_string(one.does)}, and \{first} is said to be first, \{@debug.to_string(one.in_line)}",
      one.comes_to,
      async fn(store) {
        let t = opened_unsaid([m], store)
        let on = t.seed(salver, [])
        let ids = []
        for i, a_bun in one.buns {
          ids.push(
            t.seed(bun, [
              @trial.holds(bun.f.nr, i.to_int64() + 1L),
              @trial.holds(bun.f.salver, on),
              @trial.holds(bun.f.on, a_bun.1.map(nth => ids[nth])),
              @trial.holds(bun.f.st, a_bun.0),
            ]),
          )
        }
        outcome(
          t,
          () => {
            ignore(
              t
              .app()
              .dispatch(serves, by=t.door().system("c"), [
                serves.f.salver.to(on),
              ]),
            )
          },
          async fn() {
            let buns = t
              .rows(bun)
              .map(x => (x[bun.f.nr], @m.Choice::text(x[bun.f.st])))
            buns.sort()
            buns.map(x => "\{x.0} \{x.1}").join(", ")
          },
        )
      },
    )
  }
}
