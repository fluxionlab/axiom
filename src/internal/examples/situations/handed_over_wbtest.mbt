// Rows that the decision itself hands over, and the rules that the interaction sets off beside them.

///|
/// The decision hands over a stool numbered 7.
struct Hand {
  hall : @m.Field[Hand, @m.Id[Hall], @m.Told]
  rows : @m.Appends[Hand, Stool]
}

///|
let hand : @m.Interaction[Hand, Unit, @m.System] = @m.interaction(
  "Hand",
  who=@m.system,
  outcome=@m.done(),
  i => {
    hall: i.arg_id("hall_id", hall.name, @m.anyones()),
    rows: i.appends(stool),
  },
  decide=(_, args, i) => {
    [
      stool_pen.row(i.rows, [
        stool.f.hall.to(args[i.hall]),
        stool.f.k.to(7L),
        stool.f.n.to(1L),
        stool.f.m.to(0L),
        stool.f.st.born(P),
      ]),
    ]
  },
)

///|
async fn hands(
  name : String,
  expect : String,
  rules : (Hand) -> Array[@m.Step[Hand]],
  counted~ : Array[St] = [P, H],
) -> Unit {
  let m = stools_module([], counted~, more=[hand.part()], wires=w => {
    w.when_asked(hand, (i, _) => rules(i))
  })
  came(
    name,
    expect,
    m,
    [("Stool", "\"k\", \"n\", \"m\""), ("Hall", "\"most\", \"sum\"")],
    async fn(t) {
      let id = t.seed(hall, [@trial.holds(hall.f.most, 0L)])
      ignore(
        t.seed(stool, [
          @trial.holds(stool.f.hall, id),
          @trial.holds(stool.f.k, 1L),
          @trial.holds(stool.f.n, 5L),
          @trial.holds(stool.f.m, 0L),
          @trial.holds(stool.f.st, P),
        ]),
      )
      ignore(
        t.app().dispatch(hand, by=t.door().system("c"), [hand.f.hall.to(id)]),
      )
    },
  )
}

///|
async test "a row handed over by a decision, and the first rules" {
  let f = stool.f
  let all = (i : Hand, rows : @m.Rows?) => {
    @m.each(
      stool,
      of=e => e[i.hall],
      within=f.hall,
      where_=(_, _) => @m.lit(true),
      rows?,
      (x, _) => @m.always(stool_pen.apply(x.set(f.n, x[f.n] + @m.lit(1L)))),
    )
  }
  hands("one more to each: is the new one among them?", "needs an order", i => {
    [all(i, None)]
  })
  hands("one more to each of the old ones", "1 6 0, 7 1 0 | 0 7", i => {
    [all(i, Some(@m.OnlyOld))]
  })
  hands(
    "those with a number below five: the new one never fits",
    at_the_start("1 5 0, 7 1 0 | 0 6"),
    i => {
      [
        @m.each(
          stool,
          of=e => e[i.hall],
          within=f.hall,
          where_=(x, _) => x[f.k].less(@m.lit(5L)),
          (x, _) => @m.always(stool_pen.apply(x.set(f.m, @m.lit(0L)))),
        ),
      ]
    },
  )
  // What the decision has put there does not rule it out: another time it may be another number.
  hands(
    "those of which a number that may be changed is below one: the new one has one",
    "needs an order",
    i => {
      [
        @m.each(
          stool,
          of=e => e[i.hall],
          within=f.hall,
          where_=(x, _) => x[f.n].less(@m.lit(1L)),
          (x, _) => @m.always(stool_pen.apply(x.set(f.m, @m.lit(0L)))),
        ),
      ]
    },
  )
  hands("the rule takes the one with that key or makes it", "needs an order", i => {
    [
      @m.at(
        stool,
        e => {
          stool_pen.or_born(
            [f.hall.matches(e[i.hall]), f.k.matches(@m.lit(7L))],
            [f.n.from(@m.lit(0L)), f.m.from(@m.lit(0L)), f.st.born(P)],
          )
        },
        (x, _) => @m.always(stool_pen.apply(x.set(f.m, @m.lit(3L)))),
      ),
    ]
  })
  hands(
    "the rule goes by the total that the new one is counted in",
    "1 5 0, 7 1 0 | 5 6",
    i => {
      [
        @m.at(hall, e => @m.by_id(e[i.hall]), (x, _) => {
          @m.always(hall_pen.apply(x.set(hall.f.most, x[hall.f.sum])))
        }),
      ]
    },
  )
  // No rule of this layer can come to the new one, so that it is free whatever becomes of the others.
  hands(
    "the old one is taken and given the total, in which only those that are taken are",
    at_the_start("1 0 0, 7 1 0 | 0 0"),
    counted=[H],
    i => {
      [
        @m.each(
          stool,
          of=e => e[i.hall],
          within=f.hall,
          where_=(_, _) => @m.lit(true),
          rows=@m.OnlyOld,
          through=stool_pen.rows_in_turn(by=[f.k.rising()]),
          (x, _) => {
            @m.always(
              stool_pen.apply(x.moves(f.st, from=[P], to=H, or_refuse=no), more=[
                x.set(f.n, x[f.hall.then(hall.f.sum)]),
              ]),
            )
          },
        ),
      ]
    },
  )
}
