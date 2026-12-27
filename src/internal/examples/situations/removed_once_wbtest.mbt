// What goes along with a row that is removed. A row may be reached in more than one way: it points at two
// rows that both go, or it is one of two that point at each other. However many ways there
// are, it goes once: once from the totals, and once in the record of what has changed.

///|
struct Barn {
  sum : @m.Field[Barn, Int64, @m.Derived]
  many : @m.Field[Barn, Int64, @m.Derived]
}

///|
let barn_pen : @m.Pen[Barn] = @m.pen(@m.name("Barn"), c => {
  sum: c.derived("sum", @m.int),
  many: c.derived("many", @m.int),
})

///|
let barn : @m.Entity[Barn] = barn_pen.entity()

///|
/// It goes with the one it lies on and with the one it is tied to, and stands in the way of the removal of the
/// one it leans on.
struct Bale {
  barn : @m.Field[Bale, @m.Id[Barn], @m.Link]
  on : @m.Field[Bale, @m.Id[Bale]?, @m.Link]
  tied : @m.Field[Bale, @m.Id[Bale]?, @m.Link]
  leans : @m.Field[Bale, @m.Id[Bale]?, @m.Link]
  k : @m.Field[Bale, Int64, @m.Fixed]
  n : @m.Field[Bale, Int64, @m.Mutable]
}

///|
let bale_name : @m.Name[Bale] = @m.name("Bale")

///|
let bale_pen : @m.Pen[Bale] = @m.pen(bale_name, c => {
  barn: c.refers("barn_id", barn.name),
  on: c.refers_opt("on_id", bale_name, on_remove=@m.RemoveToo),
  tied: c.refers_opt("tied_id", bale_name, on_remove=@m.RemoveToo),
  leans: c.refers_opt("leans_id", bale_name),
  k: c.col("k", @m.int),
  n: c.mutable("n", @m.int),
})

///|
let bale : @m.Entity[Bale] = bale_pen.entity()

///|
struct Fetch {
  bale : @m.Field[Fetch, @m.Id[Bale], @m.Found]
}

///|
let fetch : @m.Interaction[Fetch, Unit, @m.System] = @m.interaction(
  "Fetch",
  who=@m.system,
  outcome=@m.done(),
  i => {
    bale: i.arg_row(
      "bale",
      bale_name,
      missing=no,
      on_its_own="for this example",
    ),
  },
)

///|
/// What a bale points at, by number.
priv enum Points {
  On(Int64, Int64)
  Tied(Int64, Int64)
  Leans(Int64, Int64)
}

///|
/// There are bales 1 to `many`, the n of each ten times its number, and the first is removed. How they point at
/// each other is put there afterwards, directly, so that there can be a circle too. What comes of it: the numbers of
/// those that are left, sum and number in the barn, and the numbers of those that the record says have gone, each
/// as often as it says so.
async fn fetched(
  name : String,
  expect : String,
  many : Int64,
  points : Array[Points],
) -> Unit {
  let f = bale.f
  let mod = @m.module_("barns", [barn.part(), bale.part(), fetch.part()], wires=w => {
    w.compute(barn.f.sum, @m.sum(bale, by=f.barn, value=x => x[f.n]))
    w.compute(barn.f.many, @m.count(bale, by=f.barn))
    w.when_asked(fetch, (i, _) => {
      [
        @m.at(bale, e => @m.by_id(e[i.bale]), (x, _) => {
          @m.always(bale_pen.apply(x.remove()))
        }),
      ]
    })
  })
  on_both(name, expect, async fn(store) {
    let t = @trial.Trial::open([mod], store~, starts_at=start, numbered=true)
    let here = t.seed(barn, [])
    let ids : Array[@m.Id[Bale]] = []
    for k in 1L..<=many {
      ids.push(
        t.seed(bale, [
          @trial.holds(f.barn, here),
          @trial.holds(f.on, None),
          @trial.holds(f.tied, None),
          @trial.holds(f.leans, None),
          @trial.holds(f.k, k),
          @trial.holds(f.n, k * 10L),
        ]),
      )
    }
    let bales = @names.table("Bale")
    let record = @names.kernel_table(Change)
    for one in points {
      let (column, from, to) = match one {
        On(from, to) => ("on_id", from, to)
        Tied(from, to) => ("tied_id", from, to)
        Leans(from, to) => ("leans_id", from, to)
      }
      ignore(
        t.under().env.driver.execute(
          "UPDATE \{bales} SET \"\{column}\" = (SELECT x.\"id\" FROM \{bales} AS x WHERE x.\"k\" = \{to}) WHERE \"k\" = \{from}",
          [],
        ),
      )
    }
    let out = outcome(
      t,
      () => {
        ignore(
          t
          .app()
          .dispatch(fetch, by=t.door().system("c"), [fetch.f.bale.to(ids[0])]),
        )
      },
      async fn() {
        [
          found(t, "SELECT \"k\" FROM \{bales} ORDER BY 1"),
          found(t, "SELECT \"sum\", \"many\" FROM \{@names.table("Barn")}"),
          found(
            t,
            "SELECT c.\"was\", (SELECT COUNT(*) FROM \{record} AS r WHERE r.\"id\" = c.\"id\" AND r.\"column\" = '' AND r.\"what\" = 'removed') FROM \{record} AS c WHERE c.\"entity\" = 'Bale' AND c.\"column\" = 'k' AND c.\"what\" = 'removed' ORDER BY 1",
          ),
        ].join(" | ")
      },
    )
    t.close()
    out
  })
}

///|
/// Which of the ways is come to first goes by the ids, and so by the number.
async test "a row that two ways of one removal lead to goes once" {
  fetched("one after the other", "4 | 40 1 | 1 1, 2 1, 3 1", 4L, [
    On(2L, 1L),
    On(3L, 2L),
  ])
  fetched("past the one before it as well", "4 | 40 1 | 1 1, 2 1, 3 1", 4L, [
    On(2L, 1L),
    On(3L, 1L),
    Tied(3L, 2L),
  ])
  fetched("past the one after it as well", "4 | 40 1 | 1 1, 2 1, 3 1", 4L, [
    On(2L, 1L),
    On(3L, 1L),
    Tied(2L, 3L),
  ])
  fetched("both to the same", "3 | 30 1 | 1 1, 2 1", 3L, [
    On(2L, 1L),
    Tied(2L, 1L),
  ])
}

///|
async test "a row that points at the top as well as at the one between goes once" {
  fetched("three levels", "4 | 40 1 | 1 1, 2 1, 3 1", 4L, [
    On(2L, 1L),
    On(3L, 2L),
    Tied(3L, 1L),
  ])
  fetched("three levels, all by one column", "4 | 40 1 | 1 1, 2 1, 3 1", 4L, [
    On(2L, 1L),
    Tied(3L, 2L),
    On(3L, 1L),
  ])
  fetched("four levels", "5 | 50 1 | 1 1, 2 1, 3 1, 4 1", 5L, [
    On(2L, 1L),
    On(3L, 1L),
    On(4L, 1L),
    Tied(3L, 2L),
    Tied(4L, 3L),
  ])
}

///|
/// Only whoever writes to the database directly makes a circle: a reference by which a row goes along is given when
/// the row is made, and to one that is there already. It ends all the same.
async test "rows that point at each other in a circle go once" {
  fetched("two of them", "3 | 30 1 | 1 1, 2 1", 3L, [On(1L, 2L), On(2L, 1L)])
}

///|
/// A reference that stands in the way of a removal does so only as long as its row is there.
async test "a row that goes along stands in the way of nothing" {
  fetched("of the one it goes with", "3 | 30 1 | 1 1, 2 1", 3L, [
    On(2L, 1L),
    Leans(2L, 1L),
  ])
  fetched("of one that goes after it", "4 | 40 1 | 1 1, 2 1, 3 1", 4L, [
    On(2L, 1L),
    On(3L, 1L),
    Leans(2L, 3L),
  ])
  fetched("of one that has gone before it", "4 | 40 1 | 1 1, 2 1, 3 1", 4L, [
    On(2L, 1L),
    On(3L, 1L),
    Leans(3L, 2L),
  ])
  fetched("while one that stays does", "refused", 3L, [
    On(2L, 1L),
    Leans(3L, 2L),
  ])
}
