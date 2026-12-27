// A rule may come to its turn when the row that has caused it is gone: another rule of the same cause, said
// to be before it, has removed it. What it does about other rows it does all the same, as long as it goes by
// what stood in the row then. Where it goes by what stands in the row now, or is about the row itself, it cannot,
// and the dispatch stops; the message names the rule and says how to write it.

///|
/// The first stool is moved, and that causes two rules: the first removes the stool, the second is `second`.
/// What comes of it: the stools and the hall, or the whole message.
async fn once_it_went(
  name : String,
  expect : String,
  second : @m.Step[Stool],
) -> Unit {
  let st = stool.f.st
  let removes : @m.Step[Stool] = @m.at(stool, e => @m.by_id(e.id()), (x, _) => {
    stool_pen.in_turn(place=0, @m.always(stool_pen.apply(x.remove())))
  })
  let m = stools_module([], more=[asks_of.part()], wires=w => {
    w.when_asked(asks_of, (i, _) => {
      [
        @m.at(stool, e => @m.by_id(e[i.one]), (x, _) => {
          @m.always(stool_pen.apply(x.moves(st, from=[P], to=D, or_refuse=no)))
        }),
      ]
    })
    w.on(st.enters(D), [removes, second])
  })
  on_both(name, expect, async fn(store) {
    let t = @trial.Trial::open([m], store~, starts_at=start, numbered=true)
    let (id, all) = seated(t, 0L, [(1L, 7L, 0L, P), (2L, 2L, 0L, P)])
    let out = try {
      ignore(
        t
        .app()
        .dispatch(asks_of, by=t.door().system("c"), [
          asks_of.f.hall.to(id),
          asks_of.f.one.to(all[0]),
          asks_of.f.two.to(all[1]),
        ]),
      )
      let stools = found(
        t,
        "SELECT \"k\", \"n\" FROM \{@names.table("Stool")} ORDER BY 1",
      )
      "\{stools} | \{found(t, "SELECT \"most\" FROM \{@names.table("Hall")}")}"
    } catch {
      @app.Broken(why) => why
      error => "\{error}"
    }
    t.close()
    out
  })
}

///|
/// The hall is given a number that is worked out from the cause.
fn hall_is(
  value : (@m.Event[Hall, Stool]) -> @m.Expr[Hall, Stool, Int64],
) -> @m.Step[Stool] {
  @m.at(hall, e => @m.by_id(e[stool.f.hall]), (x, e) => {
    stool_pen.in_turn(
      place=1,
      @m.always(hall_pen.apply(x.set(hall.f.most, value(e)))),
    )
  })
}

///|
async test "a rule about another row goes by what stood in the cause that has gone" {
  let f = stool.f
  once_it_went("by what it was", "2 2 | 7", hall_is(e => e.was(f.n)))
  once_it_went("by what never changes", "2 2 | 1", hall_is(e => e[f.k]))
}

///|
async test "a rule that goes by what stands in the cause now stops where that is gone" {
  let f = stool.f
  let says = "stools: Stool.st enters d#2: it reads n of what has caused it, and Stool 000000000003 is not there any more; what stood there then is read with `was`"
  once_it_went("in what is written", says, hall_is(e => e[f.n]))
  once_it_went(
    "in the condition of an arm",
    says,
    @m.at(hall, e => @m.by_id(e[f.hall]), (x, e) => {
      stool_pen.in_turn(
        place=1,
        @m.when(
          e[f.n].at_least(@m.lit(5L)),
          hall_pen.apply(x.set(hall.f.most, @m.lit(5L))),
        ).otherwise(@m.skip(why="it has few")),
      )
    }),
  )
  once_it_went(
    "in what picks the rows of a set",
    says,
    @m.each(
      stool,
      within=f.hall,
      of=e => e[f.hall],
      where_=(x, e) => x[f.n].less(e[f.n]),
      through=stool_pen.rows_in_turn(by=[f.k.rising()]),
      (x, _) => {
        stool_pen.in_turn(
          place=1,
          @m.always(stool_pen.apply(x.set(f.n, @m.lit(9L)))),
        )
      },
    ),
  )
}

///|
async test "a rule about the cause itself stops where that is gone" {
  let f = stool.f
  let says = "stools: Stool.st enters d#2: the Stool that caused it is gone by the time the rule comes to it (a rule about another row reads what stood in it then with `was`)"
  once_it_went(
    "it is about its own row",
    says,
    @m.at(stool, _ => @m.own_row(), (x, _) => {
      stool_pen.in_turn(
        place=1,
        @m.always(stool_pen.apply(x.set(f.n, @m.lit(9L)))),
      )
    }),
  )
  once_it_went(
    "it finds the row by its id",
    "\{says}, and what is done then is not said",
    @m.at(stool, e => @m.by_id(e.id()), (x, _) => {
      stool_pen.in_turn(
        place=1,
        @m.always(stool_pen.apply(x.set(f.n, @m.lit(9L)))),
      )
    }),
  )
  once_it_went(
    "and says what is done where there is none",
    "2 2 | 0",
    @m.at(stool, e => @m.by_id(e.id(), missing=@m.skip(why="it is gone")), (
      x,
      _,
    ) => {
      stool_pen.in_turn(
        place=1,
        @m.always(stool_pen.apply(x.set(f.n, @m.lit(9L)))),
      )
    }),
  )
}

///|
/// The caller has named the row, and it has not caused the rule. That one removes it and another finds it by its id is
/// what `missing=` is for; where that is not said it is as with any id that leads nowhere.
async test "a row the caller has named is not found once a rule has removed it" {
  let f = stool.f
  let rules = (i : Ask_, missing : @m.Then[Stool, Ask_]?) => {
    [
      @m.at(stool, e => @m.by_id(e[i.two]), (x, _) => {
        in_its_turn(stool_pen, Some(0), @m.always(stool_pen.apply(x.remove())))
      }),
      @m.at(stool, e => @m.by_id(e[i.two], missing?), (x, _) => {
        in_its_turn(
          stool_pen,
          Some(1),
          @m.always(stool_pen.apply(x.set(f.n, @m.lit(9L)))),
        )
      }),
    ]
  }
  asked("it is not said", "refused", two_free, i => rules(i, None))
  asked("it is passed over", "1 1 0 p | 0 0", two_free, i => {
    rules(i, Some(@m.skip(why="it is gone")))
  })
}
