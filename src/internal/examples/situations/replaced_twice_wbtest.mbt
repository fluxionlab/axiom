// The rate that holds for a thing goes out of force, and the next one is made, for which the thing is taken from
// the one before. Where one dispatch asks for that twice, each may find the one that the other has made, and
// nobody can tell which: that is told at once, before anything is done, unless it is said which is first.

///|
struct Rate {
  thing : @m.Field[Rate, Int64, @m.Fixed]
  nth : @m.Field[Rate, Int64, @m.Fixed]
  price : @m.Field[Rate, Int64, @m.Fixed]
  st : @m.Field[Rate, St, @m.Staged]
}

///|
let rate_pen : @m.Pen[Rate] = @m.pen(
  @m.name("Rate"),
  c => {
    thing: c.col("thing", @m.int),
    nth: c.col("nth", @m.int),
    price: c.col("price", @m.int),
    st: c.state("st", all=all_st, born=[P]),
  },
  keys=c => [@m.key([c.thing.col()], while_=c.st.in_([P]), or_refuse=no)],
)

///|
let rate : @m.Entity[Rate] = rate_pen.entity()

///|
struct Notice {
  thing : @m.Field[Notice, Int64, @m.Fixed]
  nr : @m.Field[Notice, Int64, @m.Fixed]
}

///|
let notice_pen : @m.Pen[Notice] = @m.pen(@m.name("Notice"), c => {
  thing: c.col("thing", @m.int),
  nr: c.col("nr", @m.int),
})

///|
let notice : @m.Entity[Notice] = notice_pen.entity()

///|
struct GiveNotice {
  things : @m.Field[GiveNotice, Array[Int64], @m.Told]
  rows : @m.Appends[GiveNotice, Notice]
}

///|
let give_notice : @m.Interaction[GiveNotice, Unit, @m.System] = @m.interaction(
  "GiveNotice",
  who=@m.system,
  outcome=@m.done(),
  i => { things: i.arg("things", @m.list(@m.int)), rows: i.appends(notice), },
  decide=(_, args, i) => {
    args[i.things].mapi((nr, thing) => {
      notice_pen.row(i.rows, [
        notice.f.thing.to(thing),
        notice.f.nr.to(nr.to_int64() + 1L),
      ])
    })
  },
)

///|
/// Where the new rate has its thing from.
#derive(@debug.Debug)
priv enum TakenFrom {
  FromNotice
  /// The one that holds, as the rule has found it.
  FromFound
  /// The same one, as the rule leaves it.
  FromLeft
}

///|
fn replaced(from : TakenFrom, said : Bool) -> @m.Module {
  let f = rate.f
  let step = @m.at(
    rate,
    (e : @m.Event[Rate, Notice]) => {
      @m.by_key_while(
        [f.thing.matches(e[notice.f.thing])],
        f.st.in_([P]),
        missing=@m.refuse(no),
      )
    },
    (x, e) => {
      let cases = @m.always(
        rate_pen.apply(x.moves(f.st, from=[P], to=D, or_refuse=no), more=[
          rate_pen.born(after => {
            [
              f.thing.from(
                match from {
                  FromNotice => e[notice.f.thing]
                  FromFound => x[f.thing]
                  FromLeft => after[f.thing]
                },
              ),
              f.nth.from(x[f.nth] + @m.lit(1L)),
              f.price.from(e[notice.f.nr].times(@m.lit(100L))),
              f.st.born(P),
            ]
          }),
        ]),
      )
      if said {
        rate_pen.in_turn(place=0, by=[e[notice.f.nr].first_least()], cases)
      } else {
        cases
      }
    },
  )
  @m.module_("rates", [rate.part(), notice.part(), give_notice.part()], wires=w => {
    w.on(notice.born(), [step])
  })
}

///|
async test "what holds is replaced by the next, twice for one thing, and nobody says which is first" {
  let f = rate.f
  for from in [FromNotice, FromFound, FromLeft] {
    for
      case in [
        ("once", [1L], false, at_the_start("1 1 1 d, 1 2 100 p, 2 1 1 p")),
        // Whether it is one thing or two makes no difference to what is asked.
        ("for two things", [1, 2], false, "needs an order"),
        (
          "for two things, one after the other",
          [1, 2],
          true,
          "1 1 1 d, 1 2 100 p, 2 1 1 d, 2 2 200 p",
        ),
        ("twice for one", [1, 1], false, "needs an order"),
        (
          "twice for one, one after the other",
          [1, 1],
          true,
          "1 1 1 d, 1 2 100 d, 1 3 200 p, 2 1 1 p",
        ),
      ] {
      let (name, things, said, expect) = case
      let name = "\{name}, \{@debug.to_string(from)}"
      on_both(name, expect, async fn(store) {
        let modules = [replaced(from, said)]
        let trial = if said {
          @trial.Trial::open(modules, store~, starts_at=start)
        } else {
          opened_unsaid(modules, store)
        }
        for thing in [1L, 2L] {
          ignore(
            trial.seed(rate, [
              @trial.holds(f.thing, thing),
              @trial.holds(f.nth, 1L),
              @trial.holds(f.price, 1L),
              @trial.holds(f.st, P),
            ]),
          )
        }
        outcome(
          trial,
          () => {
            ignore(
              trial
              .app()
              .dispatch(give_notice, by=trial.door().system("c"), [
                give_notice.f.things.to(things),
              ]),
            )
          },
          () => {
            found(
              trial,
              "SELECT \"thing\", \"nth\", \"price\", \"st\" FROM \{@names.table("Rate")} ORDER BY 1, 2",
            )
          },
        )
      })
    }
  }
}
