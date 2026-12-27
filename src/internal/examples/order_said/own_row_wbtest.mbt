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
  faults : @m.Field[Dancer, Int64, @m.Mutable]
}

///|
let dancer_row_pen : @m.Pen[Dancer] = @m.pen(@m.name("Dancer"), c => {
  troupe: c.refers("troupe_id", troupe.name),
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
  one : @m.Field[Mark, @m.Id[Dancer], @m.Told]
  other : @m.Field[Mark, @m.Id[Dancer], @m.Told]
}

///|
/// Two are given nine faults, each only as long as fewer than five of the troupe are fit. `aloud`: who is fit is
/// said by the column.
fn told_of_marks(aloud~ : Bool) -> String raise {
  let gets_nine = (id : @m.Field[Mark, @m.Id[Dancer], @m.Told]) => {
    @m.at(
      dancer_row,
      (e : @m.Event[Dancer, Mark]) => {
        @m.by_id(e[id], missing=@m.skip(why="gone"))
      },
      (p, _) => {
        @m.when(
          p[dancer_row.f.troupe.then(troupe.f.fit)].less(@m.lit(5)),
          dancer_row_pen.apply(p.set(dancer_row.f.faults, @m.lit(9))),
        ).otherwise(@m.skip(why="enough of them"))
      },
    )
  }
  let mark : @m.Interaction[Mark, Unit, @m.System] = @m.interaction(
    "Marks",
    who=@m.system,
    outcome=@m.done(),
    i => {
      one: i.arg_id("one_id", dancer_row.name, @m.anyones()),
      other: i.arg_id("other_id", dancer_row.name, @m.anyones()),
    },
  )
  let m = @m.module_(
    "troupes",
    [troupe.part(), dancer_row.part(), mark.part()],
    wires=w => {
      w.when_asked(mark, (i, _) => [gets_nine(i.one), gets_nine(i.other)])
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
    },
  )
  let program = @check.program([m.plan(@kernel.Cap::mint())])
  guard @meet.Rules::of(program)
    .iter()
    .find_first(r => r.root().contains("Marks"))
    is Some(rules) &&
    rules.layers() is [[i, j, ..], ..] else {
    fail("no rules of Marks")
  }
  tells(rules.pair(i, j))
}

///|
test "a total that asks whether its own row counts is told of like one that says the column" {
  inspect(told_of_marks(aloud=true), content="say which is first")
  inspect(told_of_marks(aloud=false), content="say which is first")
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
  inspect(judged(1L, 1L), content="say which is first")
  inspect(judged(1L, 2L), content="nothing to say")
}
