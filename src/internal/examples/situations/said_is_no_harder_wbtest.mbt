// To say which of two is first asks for nothing that was not asked for before. Two that go through the same rows need
// not say it where both do the same with them. Where it is said all the same, the second finds each row in the state it
// was in or in the one into which the first brings it, and in no other: so what the second does with one row has no say
// in what it does with the next, and nobody has to say in which order the rows have their turns. Where the first may
// bring them into a state that counts, it has.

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
  /// The same as `Done_with`, one bun after the other.
  Done_with_in_line
}

///|
fn With_buns::step(self : With_buns, i : Serves) -> @m.Step[Serves] {
  let f = bun.f
  let each = (
    order : Array[@m.RowOrder[Bun]],
    does : (@m.Host[Bun, Serves]) -> @m.Cases[Bun, Serves],
  ) => {
    @m.each(
      bun,
      within=f.salver,
      of=e => e[i.salver],
      where_=(_, _) => @m.lit(1L).less(@m.lit(2L)),
      order_by=order,
      (x, _) => does(x),
    )
  }
  let done_with = (x : @m.Host[Bun, Serves]) => {
    @m.when(
      x[f.salver.then(salver.f.held)].less(@m.lit(1L)),
      bun_pen.apply(x.moves(f.st, from=[P, H], to=D, or_refuse=no)),
    ).otherwise(@m.skip(why="one is held"))
  }
  match self {
    Done_with => each([], done_with)
    Done_with_in_line => each([f.nr.rising()], done_with)
    Eaten =>
      each([], x => {
        @m.when(x[f.st].among([P]), bun_pen.apply(x.remove())).otherwise(
          @m.skip(why="it is not there to be eaten"),
        )
      })
    Held_too =>
      each([], x => {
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
  comes_to : String
}

///|
async test "to say who is first asks for no order among the rows that was not asked for before" {
  let of_order = "needs an order"
  let cases = []
  let same : Array[(With_buns, Array[(St, Int32?)], String)] = [
    (Done_with, [(P, None), (P, None)], at_the_start("1 d, 2 d")),
    (Eaten, [(D, None), (H, None), (P, Some(0))], at_the_start("1 d, 2 h")),
    (Held_too, [(P, None), (P, None)], "1 h, 2 h"),
  ]
  for one in same {
    let (does, buns, comes_to) = one
    for first in ([None, Some(0), Some(1)] : Array[Int32?]) {
      cases.push(Two_go_through::{ does: (does, does), buns, first, comes_to, })
    }
  }
  // The first may bring them into the state that is counted, and then the one bun has a say in the other.
  let two : Array[(St, Int32?)] = [(P, None), (P, None)]
  cases.push({
    does: (Held_too, Done_with),
    buns: two,
    first: Some(0),
    comes_to: of_order,
  })
  cases.push({
    does: (Held_too, Done_with_in_line),
    buns: two,
    first: Some(0),
    comes_to: "1 h, 2 h",
  })
  for one in cases {
    let serves = @m.interaction(
      "Serves",
      who=@m.system,
      outcome=@m.done(),
      i => {
        ({ salver: i.arg_id("salver_id", salver.name, @m.anyones()), } : Serves)
      },
      does=(i, _) => {
        let steps = [one.does.0.step(i), one.does.1.step(i)]
        match one.first {
          None => steps
          Some(first) =>
            steps.mapi((nth, step) => {
              step.in_turn(place=if nth == first { 0 } else { 1 }, by=(
                _ : @m.Event[Bun, Serves],
              ) => [])
            })
        }
      },
    )
    let m = @m.module_("salvers", [salver.part(), bun.part(), serves.part()], wires=w => {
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
      "\{@debug.to_string(one.does)}, and \{first} is said to be first",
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
