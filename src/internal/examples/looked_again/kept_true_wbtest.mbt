// While a dispatch is done only that is asked and worked out for which there is a reason. In a test all of it is asked
// once more when it is over: here something is put into the database that is not so, where nothing the dispatch does is a
// reason to look, and it is seen all the same.

///|
struct Crib {
  most : @m.Field[Crib, Int64, @m.Mutable]
  painted : @m.Field[Crib, Int64, @m.Mutable]
  toys : @m.Field[Crib, Int64, @m.Derived]
  last : @m.Field[Crib, Int64?, @m.Derived]
}

///|
let crib_pen : @m.Pen[Crib] = @m.pen(@m.name("Crib"), c => {
  most: c.mutable("most", @m.int),
  painted: c.mutable("painted", @m.int),
  toys: c.derived("toys", @m.int),
  last: c.derived("last", @m.opt(@m.int)),
})

///|
let crib : @m.Entity[Crib] = crib_pen.entity()

///|
struct Toy {
  crib : @m.Field[Toy, @m.Id[Crib], @m.Link]
  size : @m.Field[Toy, Int64, @m.Fixed]
  most : @m.Field[Toy, Int64, @m.Derived]
}

///|
let toy_pen : @m.Pen[Toy] = @m.pen(
  @m.name("Toy"),
  c => {
    crib: c.refers("crib_id", crib.name),
    size: c.col("size", @m.int),
    most: c.derived("most", @m.int),
  },
  checks=t => [@m.check(x => x[t.size].at_most(x[t.most]), or_refuse=no)],
)

///|
let toy : @m.Entity[Toy] = toy_pen.entity()

///|
struct Paints {
  crib : @m.Field[Paints, @m.Id[Crib], @m.Told]
}

///|
/// Nothing hangs on that.
let paints : @m.Interaction[Paints, Unit, @m.System] = @m.interaction(
  "Paints",
  who=@m.system,
  outcome=@m.done(),
  i => { crib: i.arg_id("crib_id", crib.name, @m.anyones()), },
)

///|
let cribs : @m.Module = @m.module_(
  "cribs",
  [crib.part(), toy.part(), paints.part()],
  wires=w => {
    w.when_asked(paints, (i, _) => {
      [
        @m.at(crib, e => @m.by_id(e[i.crib]), (c, _) => {
          @m.always(
            crib_pen.apply(
              c.set(crib.f.painted, c[crib.f.painted] + @m.lit(1L)),
            ),
          )
        }),
      ]
    })
    w.compute(toy.f.most, @m.lookup(toy.f.crib.then(crib.f.most)))
    w.compute(crib.f.toys, @m.count(toy, by=toy.f.crib))
    w.compute(
      crib.f.last,
      @m.latest(toy, by=toy.f.crib, value=t => t[toy.f.size], order=t => {
        t[toy.f.size]
      }),
    )
  },
)

///|
async test "what is in the database and is not so is seen by whoever comes near it" {
  let ways = [
    ("nothing", "", None),
    ("a_total", "UPDATE \"Crib\" SET \"toys\" = 7", Some("Crib.toys of ")),
    ("the_last", "UPDATE \"Crib\" SET \"last\" = 7", Some("Crib.last of ")),
    // It hangs on the row above, which is touched, and that one's number is what it was.
    ("a_check", "UPDATE \"Crib\" SET \"most\" = 1", Some("a check of Toy ")),
  ]
  for one in ways {
    let (name, sql, seen) = one
    on_new("cribs_\{name}", [cribs], async fn(t, by) {
      let c = t.seed(crib, [
        @trial.holds(crib.f.most, 10L),
        @trial.holds(crib.f.painted, 0L),
      ])
      for size in [2L, 3L] {
        ignore(
          t.seed(toy, [
            @trial.holds(toy.f.crib, c),
            @trial.holds(toy.f.size, size),
          ]),
        )
      }
      if sql != "" {
        ignore(t.under().env.driver.execute(sql, []))
      }
      let said = said_by(() => {
        ignore(t.app().dispatch(paints, by~, [paints.f.crib.to(c)]))
      })
      let painted = t.row(crib, c).unwrap()[crib.f.painted]
      match seen {
        None => assert_eq((name, said, painted), (name, "done", 1L))
        Some(what) => {
          assert_true(
            said.contains("ANEW-SHOWS: \{what}"),
            msg="\{name}: \{said}",
          )
          assert_eq((name, painted), (name, 0L))
        }
      }
    })
  }
}
