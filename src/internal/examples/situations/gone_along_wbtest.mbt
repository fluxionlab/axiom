// A set that is gone through in order, where one of its rows takes another of them along. A box that was
// in a box that has been removed is in no set any more when its turn has come, and nothing is done for it.

///|
struct Shed {
  n : @m.Field[Shed, Int64, @m.Fixed]
}

///|
let shed : @m.Entity[Shed] = @m.entity(@m.name("Shed"), c => {
  n: c.col("n", @m.int),
})

///|
struct Casket {
  shed : @m.Field[Casket, @m.Id[Shed], @m.Link]
  inside : @m.Field[Casket, @m.Id[Casket]?, @m.Link]
  k : @m.Field[Casket, Int64, @m.Fixed]
  n : @m.Field[Casket, Int64, @m.Mutable]
}

///|
let casket_name : @m.Name[Casket] = @m.name("Casket")

///|
let casket : @m.Entity[Casket] = @m.entity(casket_name, c => {
  shed: c.refers("shed_id", shed.name),
  inside: c.refers_opt("inside_id", casket_name, on_remove=@m.RemoveToo),
  k: c.col("k", @m.int),
  n: c.mutable("n", @m.int),
})

///|
struct Receipt {
  shed : @m.Field[Receipt, @m.Id[Shed], @m.Link]
  says : @m.Field[Receipt, Int64, @m.Fixed]
}

///|
let receipt : @m.Entity[Receipt] = @m.entity(@m.name("Receipt"), c => {
  shed: c.refers("shed_id", shed.name),
  says: c.col("says", @m.int),
})

///|
struct ClearShed {
  shed : @m.Field[ClearShed, @m.Id[Shed], @m.Told]
  named : @m.Field[ClearShed, @m.Id[Casket], @m.Found]
}

///|
let clear_shed : @m.Interaction[ClearShed, Unit, @m.System] = @m.interaction(
  "ClearShed",
  who=@m.system,
  outcome=@m.done(),
  i => {
    shed: i.arg_id("shed_id", shed.name, @m.anyones()),
    named: i.arg_row(
      "named",
      casket_name,
      missing=no,
      on_its_own="for this example",
    ),
  },
)

///|
/// The third casket is in the first. The caller names the second.
async fn cleared(
  name : String,
  expect : String,
  cases : (ClearShed, @m.Host[Casket, ClearShed], @m.Event[Casket, ClearShed]) -> @m.Cases[
    Casket,
    ClearShed,
  ],
  take? : Int32,
  in_it~ : Int64 = 1L,
) -> Unit {
  let f = casket.f
  let mod = @m.module_(
    "sheds",
    [shed.part(), casket.part(), receipt.part(), clear_shed.part()],
    wires=w => {
      w.when_asked(clear_shed, (i, _) => {
        [
          @m.each(
            casket,
            within=f.shed,
            of=e => e[i.shed],
            where_=(_, _) => @m.lit(true),
            order_by=[f.k.rising()],
            take?,
            (x, e) => cases(i, x, e),
          ),
        ]
      })
    },
  )
  on_both(name, expect, async fn(store) {
    let t = @trial.Trial::open([mod], store~, starts_at=start)
    let here = t.seed(shed, [@trial.holds(shed.f.n, 1L)])
    let ids : Array[@m.Id[Casket]] = []
    for k in [1L, 2L, 3L] {
      ids.push(
        t.seed(casket, [
          @trial.holds(f.shed, here),
          @trial.holds(
            f.inside,
            if k == in_it + 2L {
              Some(ids[0])
            } else {
              None
            },
          ),
          @trial.holds(f.k, k),
          @trial.holds(f.n, 0L),
        ]),
      )
    }
    let out = outcome(
      () => {
        ignore(
          t
          .app()
          .dispatch(clear_shed, by=t.door().system("c"), [
            clear_shed.f.shed.to(here),
            clear_shed.f.named.to(ids[1]),
          ]),
        )
      },
      async fn() {
        "\{found(t, "SELECT \"k\", \"n\" FROM \{@names.table("Casket")} ORDER BY 1")} | \{found(t, "SELECT \"says\" FROM \{@names.table("Receipt")} ORDER BY 1")}"
      },
    )
    t.close()
    out
  })
}

///|
/// Loud: whoever removes a shed full of caskets, some of them in others, has no way to say it.
async test "all caskets of a shed are removed, and one was in another" {
  cleared("all are removed", " | ", (_, x, _) => @m.always(@m.apply(x.remove())))
}

///|
/// Silent: the first goes and takes the third along. The second is given a 9, and for whichever comes
/// after it a receipt is made. There is none after it.
async test "no receipt is made for a casket that has gone along with another" {
  let f = casket.f
  cleared("a receipt for a casket that is gone", "2 9 | ", (i, x, e) => {
    @m.when(
      e[i.named.then(f.n)].at_least(@m.lit(5L)),
      @m.apply(
        @m.born(receipt, _ => {
          [receipt.f.shed.from(e[i.shed]), receipt.f.says.from(@m.lit(7L))]
        }),
      ),
    )
    .when(x[f.k].less(@m.lit(2L)), @m.apply(x.remove()))
    .otherwise(@m.apply(x.set(f.n, @m.lit(9L))))
  })
}

///|
/// Silent: two are to be taken. The first is removed and takes the second along, so the second to be
/// taken is the third, which is given a 9.
async test "a casket that has gone along with another is not one of the first two" {
  let f = casket.f
  cleared("the first two", "3 9 | ", take=2, in_it=0L, (_, x, _) => {
    @m.when(x[f.k].less(@m.lit(2L)), @m.apply(x.remove()))
    .when(x[f.k].less(@m.lit(3L)), @m.skip(why="it is the second"))
    .otherwise(@m.apply(x.set(f.n, @m.lit(9L))))
  })
}
