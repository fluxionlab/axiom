// A row that is not there any more when its turn has come, for one before it has taken it along. A casket that was
// in one that has been removed is in no set any more, and nothing is done for it, nor is it counted. Where that
// can happen, and what comes of it, each with an example here unless it is said where:
//
// * a later row of the set that a rule goes through in an order: it is passed over;
// * the same where no order is said: one has to be said;
// * the row that a later rule looks for by its id or by its key: it is not there, and `missing=` says what is done;
// * the set that a later rule goes through: it is lined up when that rule has its turn, and has only those left;
// * whether a set has a row at all: for one to be gone another has been done, so that it had one;
// * the row that has caused a later rule: `cause_gone_wbtest.mbt`;
// * the rows that go along with one that is removed: `removed_once_wbtest.mbt`.

///|
struct Shed {
  n : @m.Field[Shed, Int64, @m.Fixed]
}

///|
let shed_pen : @m.Pen[Shed] = @m.pen(@m.name("Shed"), c => {
  n: c.col("n", @m.int),
})

///|
let shed : @m.Entity[Shed] = shed_pen.entity()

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
let casket_pen : @m.Pen[Casket] = @m.pen(
  casket_name,
  c => {
    shed: c.refers("shed_id", shed.name),
    inside: c.refers_opt("inside_id", casket_name, on_remove=@m.RemoveToo),
    k: c.col("k", @m.int),
    n: c.mutable("n", @m.int),
  },
  keys=c => [@m.key([c.shed.col(), c.k.col()], or_refuse=no)],
)

///|
let casket : @m.Entity[Casket] = casket_pen.entity()

///|
struct Receipt {
  shed : @m.Field[Receipt, @m.Id[Shed], @m.Link]
  says : @m.Field[Receipt, Int64, @m.Fixed]
}

///|
let receipt_pen : @m.Pen[Receipt] = @m.pen(@m.name("Receipt"), c => {
  shed: c.refers("shed_id", shed.name),
  says: c.col("says", @m.int),
})

///|
let receipt : @m.Entity[Receipt] = receipt_pen.entity()

///|
struct ClearShed {
  shed : @m.Field[ClearShed, @m.Id[Shed], @m.Told]
  named : @m.Field[ClearShed, @m.Id[Casket], @m.Found]
  last : @m.Field[ClearShed, @m.Id[Casket], @m.Found]
}

///|
let clear_shed : @m.Interaction[ClearShed, Unit, @m.System] = @m.interaction(
  "ClearShed",
  who=@m.system,
  outcome=@m.done(),
  i => {
    let why = "for this example"
    {
      shed: i.arg_id("shed_id", shed.name, @m.anyones()),
      named: i.arg_row("named", casket_name, missing=no, on_its_own=why),
      last: i.arg_row("last", casket_name, missing=no, on_its_own=why),
    }
  },
)

///|
type InShed = (@m.Host[Casket, ClearShed], @m.Event[Casket, ClearShed]) -> @m.Cases[
  Casket,
  ClearShed,
]

///|
/// Goes through all caskets of the shed, in the order of their numbers unless `ordered` is false or `any_order` says why it is
/// all one.
fn each_casket(
  i : ClearShed,
  cases : InShed,
  take? : Int32,
  if_none? : @m.Refusal,
  ordered~ : Bool = true,
  any_order? : String,
  place? : Int32,
) -> @m.Step[ClearShed] {
  let f = casket.f
  @m.each(
    casket,
    within=f.shed,
    of=e => e[i.shed],
    where_=(_, _) => @m.lit(true),
    through?=match (take, any_order) {
      (Some(n), Some(why)) => Some(@m.any_few(n, why~))
      (Some(n), None) => Some(@m.only_first(n, by=f.k.rising()))
      (None, Some(why)) => Some(@m.any_order(why~))
      (None, None) =>
        if ordered {
          Some(casket_pen.rows_in_turn(by=[f.k.rising()]))
        } else {
          None
        }
    },
    if_none~,
    (x, e) => in_its_turn(casket_pen, place, cases(x, e)),
  )
}

///|
/// There are caskets 1 to 3, and the third is in the first, or whichever is `in_it`. The caller names the second
/// and the third. What comes of it: number and n of each that is left, and what the receipts say.
async fn cleared(
  name : String,
  expect : String,
  rules : (ClearShed) -> Array[@m.Step[ClearShed]],
  in_it~ : Int64 = 3L,
  shows~ : Array[(String, String)] = [
    ("Casket", "\"k\", \"n\""),
    ("Receipt", "\"says\", 0"),
  ],
) -> Unit {
  let f = casket.f
  let mod = @m.module_(
    "sheds",
    [shed.part(), casket.part(), receipt.part(), clear_shed.part()],
    wires=w => w.when_asked(clear_shed, (i, _) => rules(i)),
  )
  came(name, expect, mod, shows, async fn(t) {
    let here = t.seed(shed, [@trial.holds(shed.f.n, 1L)])
    let ids : Array[@m.Id[Casket]] = []
    for k in [1L, 2L, 3L] {
      ids.push(
        t.seed(casket, [
          @trial.holds(f.shed, here),
          @trial.holds(f.inside, if k == in_it { Some(ids[0]) } else { None }),
          @trial.holds(f.k, k),
          @trial.holds(f.n, 0L),
        ]),
      )
    }
    ignore(
      t
      .app()
      .dispatch(clear_shed, by=t.door().system("c"), [
        clear_shed.f.shed.to(here),
        clear_shed.f.named.to(ids[1]),
        clear_shed.f.last.to(ids[2]),
      ]),
    )
  })
}

///|
let is_removed : InShed = (x, _) => @m.always(casket_pen.apply(x.remove()))

///|
/// A receipt with this number for the shed.
fn receipt_of(
  i : ClearShed,
  e : @m.Event[Casket, ClearShed],
  says : Int64,
) -> @m.Then[Casket, ClearShed] {
  receipt_pen.births(_ => {
    [receipt.f.shed.from(e[i.shed]), receipt.f.says.from(@m.lit(says))]
  })
}

///|
/// Without it nobody could say that all caskets of a shed are to go, where some are in others.
async test "all caskets of a shed are removed, and one was in another" {
  cleared("in an order", " | ", i => [each_casket(i, is_removed)])
  // The first and the third meet where nothing is said of them, and then an order has to be said.
  cleared("in none", "needs an order", i => {
    [each_casket(i, is_removed, ordered=false)]
  })
  // There was one, whatever has become of the others.
  cleared("there has to be one", " | ", i => {
    [each_casket(i, is_removed, if_none=no)]
  })
}

///|
/// One casket goes, whichever it is, and with it what is in it. There is no second of which it would have to be said who
/// is first, though one of those that could have been taken is in another. The shed is all that is shown: which casket
/// it is hangs on their ids.
async test "whichever casket is taken, no order has to be said where it is the only one" {
  cleared("one of the three", "1 0", shows=[("Shed", "\"n\", 0")], i => {
    [each_casket(i, is_removed, any_order="they are alike", take=1)]
  })
}

///|
/// The first goes and takes the third along. The second is given a 9, and for whichever comes after it a receipt
/// is made. There is none after it.
async test "no receipt is made for a casket that has gone along with another" {
  let f = casket.f
  cleared("a receipt for a casket that is gone", "2 9 | ", i => {
    [
      each_casket(i, (x, e) => {
        @m.when(e[i.named.then(f.n)].at_least(@m.lit(5L)), receipt_of(i, e, 7L))
        .when(x[f.k].less(@m.lit(2L)), casket_pen.apply(x.remove()))
        .otherwise(casket_pen.apply(x.set(f.n, @m.lit(9L))))
      }),
    ]
  })
}

///|
/// The first is removed and takes the second along, so the second to be taken is the third.
async test "a casket that has gone along with another is not one of the first two" {
  let f = casket.f
  cleared("the first two", "3 9 | ", in_it=2L, i => {
    [
      each_casket(i, take=2, (x, _) => {
        @m.when(x[f.k].less(@m.lit(2L)), casket_pen.apply(x.remove()))
        .when(x[f.k].less(@m.lit(3L)), @m.skip(why="it is the second"))
        .otherwise(casket_pen.apply(x.set(f.n, @m.lit(9L))))
      }),
    ]
  })
}

///|
/// The first rule removes the first casket, and the third goes along.
async test "a later rule finds no casket that has gone along with another" {
  let f = casket.f
  let first = (i : ClearShed) => each_casket(i, take=1, is_removed, place=0)
  let set_nine : InShed = (x, _) => {
    @m.always(casket_pen.apply(x.set(f.n, @m.lit(9L))))
  }
  cleared("by its id", "2 0 | 5 0", i => {
    [
      first(i),
      @m.at(casket, e => @m.by_id(e[i.last], missing=receipt_of(i, e, 5L)), (
        x,
        e,
      ) => casket_pen.in_turn(place=1, set_nine(x, e))),
    ]
  })
  cleared("by its key", "2 0 | 5 0", i => {
    [
      first(i),
      @m.at(
        casket,
        e => {
          @m.by_key(
            [f.shed.matches(e[i.shed]), f.k.matches(@m.lit(3L))],
            missing=receipt_of(i, e, 5L),
          )
        },
        (x, e) => casket_pen.in_turn(place=1, set_nine(x, e)),
      ),
    ]
  })
  cleared("in the set, where two are taken", "2 9 | ", i => {
    [first(i), each_casket(i, set_nine, take=2, place=1)]
  })
  cleared("in the set, and there has to be one", "refused", i => {
    [
      each_casket(i, is_removed, place=0),
      each_casket(i, set_nine, if_none=no, place=1),
    ]
  })
}
