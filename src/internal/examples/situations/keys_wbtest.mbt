// A key that a row comes to have, or has no longer: whoever goes by the key meets whoever changes it.

///|
struct Desk {
  k : @m.Field[Desk, Int64, @m.Mutable]
  n : @m.Field[Desk, Int64, @m.Mutable]
  st : @m.Field[Desk, St, @m.Staged]
}

///|
/// `held`: no other desk has its number while it is free or held; otherwise, none ever.
fn desks_with(held : Bool) -> @m.Pen[Desk] {
  @m.pen(
    @m.name("Desk"),
    c => {
      k: c.mutable("k", @m.int),
      n: c.mutable("n", @m.int),
      st: c.state("st", all=all_st, born=[P]),
    },
    keys=c => {
      [
        if held {
          @m.key([c.k.col()], while_=c.st.in_([P, H]), or_refuse=no)
        } else {
          @m.key([c.k.col()], or_refuse=no)
        },
      ]
    },
  )
}

///|
struct Sit {
  desk : @m.Field[Sit, @m.Id[Desk], @m.Told]
}

///|
let sit : @m.Interaction[Sit, Unit, @m.System] = @m.interaction(
  "Sit",
  who=@m.system,
  outcome=@m.done(),
  i => { desk: i.arg_id("desk_id", @m.name("Desk"), @m.anyones()), },
)

///|
async fn desks(
  name : String,
  expect : String,
  held : Bool,
  rules : (@m.Pen[Desk], Sit) -> Array[@m.Step[Sit]],
  asks~ : String = "",
) -> Unit {
  let desk_pen = desks_with(held)
  let desk = desk_pen.entity()
  let m = @m.module_("desks", [desk.part(), sit.part()], wires=w => {
    w.when_asked(sit, (i, _) => rules(desk_pen, i))
  })
  came(name, expect, m, [("Desk", "\"k\", \"n\", \"st\"")], asks~, async fn(t) {
    let id = t.seed(desk, [
      @trial.holds(desk.f.k, 1L),
      @trial.holds(desk.f.n, 5L),
      @trial.holds(desk.f.st, P),
    ])
    ignore(t.app().dispatch(sit, by=t.door().system("c"), [sit.f.desk.to(id)]))
  })
}

///|
async test "a key that changes hands" {
  // The desk is done with, and its number is free again.
  let done = (d_pen : @m.Pen[Desk], i : Sit, place : Int32?) => {
    let d = d_pen.entity()
    @m.at(d, e => @m.by_id(e[i.desk]), (x, _) => {
      in_its_turn(
        d_pen,
        place,
        @m.always(d_pen.apply(x.moves(d.f.st, from=[P], to=D, or_refuse=no))),
      )
    })
  }
  let gone = (d_pen : @m.Pen[Desk], i : Sit, place : Int32?) => {
    let d = d_pen.entity()
    @m.at(d, e => @m.by_id(e[i.desk]), (x, _) => {
      in_its_turn(d_pen, place, @m.always(d_pen.apply(x.remove())))
    })
  }
  let renumber = (d_pen : @m.Pen[Desk], i : Sit, place : Int32?) => {
    let d = d_pen.entity()
    @m.at(d, e => @m.by_id(e[i.desk]), (x, _) => {
      in_its_turn(
        d_pen,
        place,
        @m.always(d_pen.apply(x.set(d.f.k, @m.lit(2L)))),
      )
    })
  }
  let one_with = (d_pen : @m.Pen[Desk], k : Int64, place : Int32?) => {
    let d = d_pen.entity()
    @m.at(
      d,
      _ => {
        d_pen.or_born([d.f.k.matches(@m.lit(k))], [
          d.f.n.from(@m.lit(0L)),
          d.f.st.born(P),
        ])
      },
      (x, _) => {
        in_its_turn(
          d_pen,
          place,
          @m.always(d_pen.apply(x.set(d.f.n, x[d.f.n] + @m.lit(1L)))),
        )
      },
    )
  }
  let more = (d_pen : @m.Pen[Desk], find : @m.Target[Desk, Sit], place : Int32?) => {
    let d = d_pen.entity()
    @m.at(d, _ => find, (x, _) => {
      in_its_turn(
        d_pen,
        place,
        @m.always(d_pen.apply(x.set(d.f.n, x[d.f.n] + @m.lit(1L)))),
      )
    })
  }
  let find = (d_pen : @m.Pen[Desk], k : Int64, place : Int32?) => {
    let d = d_pen.entity()
    more(
      d_pen,
      @m.by_key([d.f.k.matches(@m.lit(k))], missing=@m.skip(why="none")),
      place,
    )
  }
  let find_held = (d_pen : @m.Pen[Desk], k : Int64, place : Int32?) => {
    let d = d_pen.entity()
    more(
      d_pen,
      @m.by_key_while(
        [d.f.k.matches(@m.lit(k))],
        d.f.st.in_([P, H]),
        missing=@m.skip(why="none"),
      ),
      place,
    )
  }
  let new_one = (d_pen : @m.Pen[Desk], i : Sit, k : Int64, place : Int32?) => {
    let d = d_pen.entity()
    @m.at(d, e => @m.by_id(e[i.desk]), (_, _) => {
      in_its_turn(
        d_pen,
        place,
        @m.always(
          d_pen.births(_ => {
            [d.f.k.from(@m.lit(k)), d.f.n.from(@m.lit(9L)), d.f.st.born(P)]
          }),
        ),
      )
    })
  }
  desks(
    "the desk goes, then the one with its number is asked for or made",
    "1 1 p",
    false,
    (d, i) => [gone(d, i, Some(0)), one_with(d, 1L, Some(1))],
  )
  desks("the other way round", "", false, (d, i) => {
    [gone(d, i, Some(1)), one_with(d, 1L, Some(0))]
  })
  desks("the same, nothing is said", "needs an order", false, (d, i) => {
    [gone(d, i, None), one_with(d, 1L, None)]
  })
  desks(
    "another number, then the one with it is asked for or made",
    "2 6 p",
    false,
    (d, i) => [renumber(d, i, Some(0)), one_with(d, 2L, Some(1))],
  )
  desks(
    "another number, then the one with the old one is asked for or made",
    "1 1 p, 2 5 p",
    false,
    (d, i) => [renumber(d, i, Some(0)), one_with(d, 1L, Some(1))],
  )
  desks("the other way round: two would have it", "refused", false, (d, i) => {
    [renumber(d, i, Some(1)), one_with(d, 2L, Some(0))]
  })
  desks("the same, nothing is said", "needs an order", false, (d, i) => {
    [renumber(d, i, None), one_with(d, 2L, None)]
  })
  desks(
    "another number, then the one that has it is looked for",
    "2 6 p",
    false,
    (d, i) => [renumber(d, i, Some(0)), find(d, 2L, Some(1))],
  )
  desks(
    "another number, then the one that has the old one is looked for",
    "2 5 p",
    false,
    (d, i) => [renumber(d, i, Some(0)), find(d, 1L, Some(1))],
  )
  desks(
    "the one that has a number is looked for, then it is given another",
    "2 6 p",
    false,
    (d, i) => [renumber(d, i, Some(1)), find(d, 1L, Some(0))],
  )
  desks(
    "the same, nothing is said",
    "needs an order",
    false,
    (d, i) => [renumber(d, i, None), find(d, 1L, None)],
    asks="Sit#1 ; Sit#2: Desk.k",
  )
  desks(
    "another number, and it is held: the one that has it is looked for",
    "2 6 p",
    true,
    (d, i) => [renumber(d, i, Some(0)), find_held(d, 2L, Some(1))],
  )
  desks(
    "the number is given up, then the one that has it is looked for",
    "1 5 d",
    true,
    (d, i) => [done(d, i, Some(0)), find_held(d, 1L, Some(1))],
  )
  desks(
    "the one that has the number is looked for, then it gives it up",
    "1 6 d",
    true,
    (d, i) => [done(d, i, Some(1)), find_held(d, 1L, Some(0))],
  )
  desks(
    "the same, nothing is said",
    "needs an order",
    true,
    (d, i) => [done(d, i, None), find_held(d, 1L, None)],
    asks="Sit#1 ; Sit#2: Desk.st",
  )
  desks(
    "the number is given up and a new one is made with it",
    "1 5 d, 1 9 p",
    true,
    (d, i) => [done(d, i, Some(0)), new_one(d, i, 1L, Some(1))],
  )
  desks(
    "the number is given up, a new one is made, and it is looked for",
    "1 5 d, 1 10 p",
    true,
    (d, i) => {
      [
        done(d, i, Some(0)),
        new_one(d, i, 1L, Some(1)),
        find_held(d, 1L, Some(2)),
      ]
    },
  )
  desks(
    "the same, nothing is said: when all is done one has it",
    "1 5 d, 1 9 p",
    true,
    (d, i) => [done(d, i, None), new_one(d, i, 1L, None)],
  )
  desks("two come to have one number", "refused", true, (d, i) => {
    [renumber(d, i, None), new_one(d, i, 2L, None)]
  })
}
