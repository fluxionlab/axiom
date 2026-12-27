// What is added up is worked out of each row first. Whether any or every row is so, an average and one by weight are
// put together from what is counted and added up: there is no operator for them.

///|
struct Paper {
  marks : @m.Field[Paper, Int64, @m.Derived]
  passed : @m.Field[Paper, Int64, @m.Derived]
  points : @m.Field[Paper, Int64, @m.Derived]
  /// The points by what each of them weighs, and all that they weigh.
  weighed : @m.Field[Paper, Int64, @m.Derived]
  weight : @m.Field[Paper, Int64, @m.Derived]
  any_passed : @m.Field[Paper, Bool, @m.Kept]
  every_passed : @m.Field[Paper, Bool, @m.Kept]
  average : @m.Field[Paper, Int64, @m.Kept]
  by_weight : @m.Field[Paper, Int64, @m.Kept]
}

///|
let paper_pen : @m.Pen[Paper] = @m.pen(@m.name("Paper"), c => {
  marks: c.derived("marks", @m.int),
  passed: c.derived("passed", @m.int),
  points: c.derived("points", @m.int),
  weighed: c.derived("weighed", @m.int),
  weight: c.derived("weight", @m.int),
  any_passed: c.kept("any_passed", @m.bool, starts=false),
  every_passed: c.kept("every_passed", @m.bool, starts=false),
  average: c.kept("average", @m.int, starts=-1L),
  by_weight: c.kept("by_weight", @m.int, starts=-1L),
})

///|
let paper : @m.Entity[Paper] = paper_pen.entity()

///|
struct Mark {
  paper : @m.Field[Mark, @m.Id[Paper], @m.Link]
  points : @m.Field[Mark, Int64, @m.Fixed]
  weight : @m.Field[Mark, Int64, @m.Fixed]
}

///|
let mark_pen : @m.Pen[Mark] = @m.pen(@m.name("Mark"), c => {
  paper: c.refers("paper_id", paper.name),
  points: c.col("points", @m.int),
  weight: c.col("weight", @m.int),
})

///|
let mark : @m.Entity[Mark] = mark_pen.entity()

///|
struct Gives {
  paper : @m.Field[Gives, @m.Id[Paper], @m.Told]
  points : @m.Field[Gives, Array[Int64], @m.Told]
  weight : @m.Field[Gives, Int64, @m.Told]
  marks : @m.Appends[Gives, Mark]
}

///|
struct Judges {
  paper : @m.Field[Judges, @m.Id[Paper], @m.Told]
}

///|
/// The first of them weighs as much as is said and the others one each. `bounded`: nothing comes in that could go
/// beyond what can be kept.
fn gives_of(bounded : Bool) -> @m.Interaction[Gives, Unit, @m.System] {
  @m.interaction(
    "Gives",
    who=@m.system,
    outcome=@m.done(),
    i => {
      paper: i.arg_id("paper_id", paper.name, @m.anyones()),
      points: i.arg("points", @m.list(@m.int)),
      weight: i.arg("weight", @m.int),
      marks: i.appends(mark),
    },
    decide=(_, args, i) => {
      args[i.points].mapi((nr, points) => {
        mark_pen.row(i.marks, [
          mark.f.paper.to(args[i.paper]),
          mark.f.points.to(points),
          mark.f.weight.to(if nr == 0 { args[i.weight] } else { 1L }),
        ])
      })
    },
    checks=i => {
      if bounded {
        [
          @m.check(
            x => x[i.weight].at_most(@m.lit(1_000_000L)),
            or_refuse=@m.refusal("too_much"),
          ),
        ]
      } else {
        []
      }
    },
  )
}

///|
let judges : @m.Interaction[Judges, Unit, @m.System] = @m.interaction(
  "Judges",
  who=@m.system,
  outcome=@m.done(),
  i => { paper: i.arg_id("paper_id", paper.name, @m.anyones()), },
)

///|
fn judges_rules(
  i : Judges,
  _ : @m.Me[Judges, @m.System],
) -> Array[@m.Step[Judges]] {
  let f = paper.f
  [
    @m.at(paper, e => @m.by_id(e[i.paper]), (x, _) => {
      @m.always(
        paper_pen.apply(x.set(f.any_passed, x[f.passed].more(@m.lit(0L))), more=[
          x.set(f.every_passed, x[f.passed].equals(x[f.marks])),
          x.set(
            f.average,
            x[f.points].over(x[f.marks], round=HalfEven, if_zero=@m.lit(0L)),
          ),
          x.set(
            f.by_weight,
            x[f.weighed].over(x[f.weight], round=HalfEven, if_zero=@m.lit(0L)),
          ),
        ]),
      )
    }),
  ]
}

///|
fn papers(gives : @m.Interaction[Gives, Unit, @m.System]) -> @m.Module {
  @m.module_(
    "papers",
    [paper.part(), mark.part(), gives.part(), judges.part()],
    wires=w => {
      w.when_asked(judges, judges_rules)
      let by = mark.f.paper
      let f = paper.f
      w.compute(f.marks, @m.count(mark, by~))
      w.compute(
        f.passed,
        @m.count(mark, by~, where_=x => x[mark.f.points].at_least(@m.lit(5L))),
      )
      w.compute(f.points, @m.sum(mark, by~, value=x => x[mark.f.points]))
      w.compute(f.weight, @m.sum(mark, by~, value=x => x[mark.f.weight]))
      w.compute(
        f.weighed,
        @m.sum(mark, by~, value=x => x[mark.f.points].times(x[mark.f.weight])),
      )
    },
  )
}

///|
/// On both databases, each time new.
async fn on_each(
  name : String,
  modules : Array[@m.Module],
  f : async (@trial.Trial) -> Unit,
) -> Unit {
  let on = async fn(store : @app.Store) {
    let t = @trial.Trial::open(modules, store~, starts_at=start)
    f(t)
    t.close()
  }
  on(@app.sqlite(":memory:")) catch {
    error => fail("on SQLite: \{told_of(error)}")
  }
  @bench.on_postgres(name, async fn(url) { on(@app.postgres(url)) }) catch {
    error => fail("on PostgreSQL: \{told_of(error)}")
  }
}

///|
async fn end_of(f : async () -> Unit) -> String {
  f() catch {
    error => return told_of(error)
  }
  "done"
}

///|
async test "whether any or every one is so, an average and one by weight are put together" {
  let gives = gives_of(false)
  on_each("derived_papers", [papers(gives)], async fn(t) {
    let system = t.door().system("the desk")
    let judged = async fn(points : Array[Int64], weight : Int64) {
      let one = t.seed(paper, [])
      ignore(
        t
        .app()
        .dispatch(gives, by=system, [
          gives.f.paper.to(one),
          gives.f.points.to(points),
          gives.f.weight.to(weight),
        ]),
      )
      ignore(t.app().dispatch(judges, by=system, [judges.f.paper.to(one)]))
      let is_ = t.row(paper, one).unwrap()
      let f = paper.f
      (is_[f.any_passed], is_[f.every_passed], is_[f.average], is_[f.by_weight])
    }
    // Of none every one is so, and none is.
    assert_eq(judged([], 1L), (false, true, 0L, 0L))
    assert_eq(judged([5L, 9L], 3L), (true, true, 7L, 6L))
    assert_eq(judged([1L, 9L, 2L], 2L), (true, false, 4L, 3L))
    assert_eq(judged([1L, 2L], 1L), (false, false, 2L, 2L))
  })
}

///|
async test "beyond the largest number, of one row or of all together, nothing of the dispatch is there" {
  let most = 9_223_372_036_854_775_807L
  for bounded in [false, true] {
    let gives = gives_of(bounded)
    on_each("derived_beyond", [papers(gives)], async fn(t) {
      let system = t.door().system("the desk")
      let one = t.seed(paper, [])
      let given = async fn(points : Array[Int64], weight : Int64) {
        end_of(() => {
          ignore(
            t
            .app()
            .dispatch(gives, by=system, [
              gives.f.paper.to(one),
              gives.f.points.to(points),
              gives.f.weight.to(weight),
            ]),
          )
        })
      }
      let there = async fn() {
        let is_ = t.row(paper, one).unwrap()
        (t.rows(mark).length(), is_[paper.f.points], is_[paper.f.weighed])
      }
      assert_eq(given([3L], 2L), "done")
      for
        case in [
          // One row, by what it weighs.
          (
            [most / 2L],
            1_000_001L,
            "beyond the largest number that can be kept",
          ),
          // Two rows together, and one with what is there already.
          ([most / 2L, most / 2L + 1L], 1L, "has grown too large"),
          ([most - 2L], 1L, "has grown too large"),
        ] {
        let end = given(case.0, case.1)
        if bounded && case.1 > 1L {
          assert_eq(end, "too_much")
        } else {
          assert_true(
            end.has_prefix("broken: ") && end.contains(case.2),
            msg=end,
          )
        }
        assert_eq(there(), (1, 3L, 6L))
      }
      // It goes on from there.
      assert_eq(given([4L], 1L), "done")
      assert_eq(there(), (2, 7L, 10L))
    })
  }
}
