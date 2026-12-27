// One condition said twice: as whether somebody counts, and by the columns that goes by. Whatever is told of two
// rules has to be the same. Nothing else in the declaration reads those columns, or it would tell of them by itself.

///|
struct Troupe {
  fit : @m.Field[Troupe, Int64, @m.Derived]
}

///|
let troupe_pen : @m.Pen[Troupe] = @m.pen(@m.name("Troupe"), c => {
  fit: c.derived("fit", @m.int),
})

///|
let troupe : @m.Entity[Troupe] = troupe_pen.entity()

///|
struct Dancer {
  troupe : @m.Field[Dancer, @m.Id[Troupe], @m.Link]
  k : @m.Field[Dancer, Int64, @m.Fixed]
  faults : @m.Field[Dancer, Int64, @m.Mutable]
}

///|
let dancer_row_pen : @m.Pen[Dancer] = @m.pen(@m.name("Dancer"), c => {
  troupe: c.refers("troupe_id", troupe.name),
  k: c.col("k", @m.int),
  faults: c.mutable("faults", @m.int),
})

///|
let dancer_row : @m.Entity[Dancer] = dancer_row_pen.entity()

///|
let dancer : @m.Who[Dancer] = @m.callers("dancer", of=dancer_row, live=me => {
  [(me[dancer_row.f.faults].less(@m.lit(3)), bad)]
})

///|
struct Mark {
  one : @m.Field[Mark, @m.Id[Dancer], @m.Found]
  other : @m.Field[Mark, @m.Id[Dancer], @m.Found]
}

///|
let marks : @m.Interaction[Mark, Unit, @m.System] = @m.interaction(
  "Marks",
  who=@m.system,
  outcome=@m.done(),
  i => {
    one: i.arg_row(
      "one_id",
      dancer_row.name,
      missing=gone,
      on_its_own="for this example",
    ),
    other: i.arg_row(
      "other_id",
      dancer_row.name,
      missing=gone,
      on_its_own="for this example",
    ),
  },
)

///|
/// Two are given nine faults, each only as long as more than three of the troupe are fit. `aloud`: who is fit is
/// said by the column.
fn troupes(aloud~ : Bool, places : (Int32?, Int32?)) -> @m.Module {
  let gets_nine = (id : @m.Field[Mark, @m.Id[Dancer], @m.Found], place : Int32?) => {
    @m.at(
      dancer_row,
      (e : @m.Event[Dancer, Mark]) => {
        @m.by_id(e[id], missing=@m.skip(why="gone"))
      },
      (p, _) => {
        in_its_turn(
          dancer_row_pen,
          place,
          @m.when(
            p[dancer_row.f.troupe.then(troupe.f.fit)].more(@m.lit(3)),
            dancer_row_pen.apply(p.set(dancer_row.f.faults, @m.lit(9))),
          ).otherwise(@m.skip(why="there are too few")),
        )
      },
    )
  }
  @m.module_("troupes", [troupe.part(), dancer_row.part(), marks.part()], wires=w => {
    w.when_asked(marks, (i, _) => {
      [gets_nine(i.one, places.0), gets_nine(i.other, places.1)]
    })
    w.compute(
      troupe.f.fit,
      @m.count(dancer_row, by=dancer_row.f.troupe, where_=p => {
        if aloud {
          p[dancer_row.f.faults].less(@m.lit(3))
        } else {
          dancer.is_live(p.id())
        }
      }),
    )
  })
}

///|
fn told_of_marks(aloud~ : Bool) -> String raise {
  let m = troupes(aloud~, (None, None))
  let program = @check.program([m.plan(@kernel.Cap::mint())])
  guard Rules::of(program).iter().find_first(r => r.root().contains("Marks"))
    is Some(rules) &&
    rules.layers() is [[i, j, ..], ..] else {
    fail("no rules of Marks")
  }
  tells(rules.pair(i, j))
}

///|
test "a total that asks whether its own row counts is told of like one that says the column" {
  inspect(
    told_of_marks(aloud=true),
    content="say which is first: Dancer.faults, Troupe.fit",
  )
  inspect(
    told_of_marks(aloud=false),
    content="say which is first: Dancer.faults, Troupe.fit",
  )
}

///|
/// Four are fit. Once the first of the two has nine there are three, and the second is given none.
async test "of two that go by how many count the first alone finds enough of them" {
  for aloud in [true, false] {
    for places in orders {
      ends(
        "said by the column \{aloud}",
        by_order(places, "0 0, 0 1, 0 2, 9 3", "0 0, 0 1, 0 3, 9 2"),
        troupes(aloud~, places),
        [("Dancer", "\"faults\", \"k\"")],
        async fn(t) {
          let of = t.seed(troupe, [])
          let all = []
          for k in 0L..<4L {
            all.push(
              t.seed(dancer_row, [
                @trial.holds(dancer_row.f.troupe, of),
                @trial.holds(dancer_row.f.k, k),
                @trial.holds(dancer_row.f.faults, 0L),
              ]),
            )
          }
          ignore(
            t
            .app()
            .dispatch(marks, by=t.door().system("c"), [
              marks.f.one.to(all[3]),
              marks.f.other.to(all[2]),
            ]),
          )
        },
      )
    }
  }
}

///|
test "a set that holds two columns of one row against each other" {
  let judged = (n : Int64, m : Int64) => {
    let goes = (a : All, where_ : (@m.Raw[Pea, Hit]) -> @m.Expr[Pea, Hit, Bool]) => {
      @m.each(
        a.pea,
        of=(e : @m.Event[Pea, Hit]) => e[a.hit.f.jar],
        within=a.pea.f.jar,
        where_=(r, _) => where_(r),
        through=@m.any_order(why="each by itself"),
        (x, _) => @m.always(a.pea_pen.apply(x.remove())),
      )
    }
    let turns = (
      a : All,
      where_ : (@m.Raw[Pea, Hit]) -> @m.Expr[Pea, Hit, Bool],
    ) => {
      @m.each(
        a.pea,
        of=(e : @m.Event[Pea, Hit]) => e[a.hit.f.jar],
        within=a.pea.f.jar,
        where_=(r, _) => where_(r),
        through=@m.any_order(why="each by itself"),
        (x, _) => {
          @m.always(
            a.pea_pen.apply(
              x.moves(a.pea.f.state, from=[Held], to=Loose, or_refuse=bad),
            ),
          )
        },
      )
    }
    let rules = laid_out(a => {
      let f = a.pea.f
      [
        turns(a, r => {
          (r[f.by] + @m.lit(1L)).equals(r[f.after]) & r[f.by].equals(@m.lit(n))
        }),
        goes(a, r => r[f.by].equals(@m.lit(m))),
      ]
    })
    let all = of_hit(rules)
    tells(rules.pair(all[0], all[1]))
  }
  inspect(judged(1L, 1L), content="say which is first: which Pea there are")
  inspect(judged(1L, 2L), content="say which is first: which Pea there are")
}
