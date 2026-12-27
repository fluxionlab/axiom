// Which row a rule asks for goes by whether somebody still counts: the key of the one it takes, or makes where there is
// none, is worked out from that. Where nobody before it may change whether he does, that key is known before anything
// is done, as one is that is worked out from any other column: another rule that makes one with another key need not say
// who is first. Where a rule before it may, by his state or by taking him away, it is not known, and an order has to
// be said.

///|
struct Usher {
  st : @m.Field[Usher, St, @m.Staged]
}

///|
let usher_pen : @m.Pen[Usher] = @m.pen(@m.name("Usher"), c => {
  st: c.state("st", all=all_st, born=[P, H]),
})

///|
let usher : @m.Entity[Usher] = usher_pen.entity()

///|
/// He counts as long as he is in `P`.
let ushers : @m.Who[Usher] = @m.callers("usher", of=usher, live=me => {
  [(me[usher.f.st].among([P]), no)]
})

///|
struct Pew {
  k : @m.Field[Pew, Int64, @m.Fixed]
  n : @m.Field[Pew, Int64, @m.Mutable]
}

///|
let pew_pen : @m.Pen[Pew] = @m.pen(
  @m.name("Pew"),
  c => { k: c.col("k", @m.int), n: c.mutable("n", @m.int), },
  keys=c => [@m.key([c.k.col()], or_refuse=no)],
)

///|
let pew : @m.Entity[Pew] = pew_pen.entity()

///|
struct Ushered {
  usher : @m.Field[Ushered, @m.Id[Usher], @m.Told]
}

///|
/// What is done with him before the one that asks for its pew by him.
#derive(Eq, Debug)
priv enum Before_it {
  Let_be
  Stops_counting
  Taken_away
}

///|
/// One asks for the pew 1 if he counts and for 2 if he does not, and writes 5 there. The other asks for the pew
/// `other`, and writes 7.
fn ushered(
  before : Before_it,
  other : Int64,
) -> (@m.Module, @m.Interaction[Ushered, Unit, @m.System]) {
  let f = pew.f
  let to_pew = (
    k : (@m.Event[Pew, Ushered]) -> @m.Expr[Pew, Ushered, Int64],
    n : Int64,
    place : Int32?,
  ) => {
    @m.at(
      pew,
      e => pew_pen.or_born([f.k.matches(k(e))], [f.n.from(@m.lit(0L))]),
      (x, _) => {
        in_its_turn(
          usher_pen,
          place,
          @m.always(pew_pen.apply(x.set(f.n, @m.lit(n)))),
        )
      },
    )
  }
  let asks = @m.interaction("Ushered", who=@m.system, outcome=@m.done(), i => {
    ({ usher: i.arg_id("usher_id", usher.name, @m.anyones()), } : Ushered)
  })
  (
    @m.module_("ushered", [usher.part(), pew.part(), asks.part()], wires=w => {
      w.when_asked(asks, (i, _) => {
        let by_him = (place : Int32?) => {
          to_pew(
            e => @m.choose(ushers.is_live(e[i.usher]), @m.lit(1L), @m.lit(2L)),
            5L,
            place,
          )
        }
        let to_him = (
          does : (@m.Host[Usher, Ushered]) -> @m.Then[Usher, Ushered],
        ) => {
          @m.at(usher, e => @m.by_id(e[i.usher]), (x, _) => {
            usher_pen.in_turn(place=0, @m.always(does(x)))
          })
        }
        let others = to_pew(_ => @m.lit(other), 7L, None)
        match before {
          Let_be => [by_him(None), others]
          Stops_counting =>
            [
              to_him(x => {
                usher_pen.apply(
                  x.moves(usher.f.st, from=[P], to=H, or_refuse=no),
                )
              }),
              by_him(Some(1)),
              others,
            ]
          Taken_away =>
            [to_him(x => usher_pen.apply(x.remove())), by_him(Some(1)), others]
        }
      })
    }),
    asks,
  )
}

///|
async test "a key that is worked out from whether somebody counts is known where nobody before it can change that" {
  let of_order = "needs an order"
  let cases : Array[(Before_it, St, Int64, String)] = [
    (Let_be, P, 2L, at_the_start("1 5, 2 7")),
    (Let_be, H, 1L, at_the_start("1 7, 2 5")),
    (Let_be, P, 1L, of_order),
    (Let_be, H, 2L, of_order),
    // It is the other pew by then.
    (Stops_counting, P, 2L, of_order),
    (Taken_away, P, 2L, of_order),
  ]
  for one in cases {
    let (before, st, other, expect) = one
    let (m, asks) = ushered(before, other)
    on_both(
      "\{@debug.to_string(before)}, \{@m.Choice::text(st)}, and the pew \{other}",
      expect,
      async fn(store) {
        let t = opened_unsaid([m], store)
        let id = t.seed(usher, [@trial.holds(usher.f.st, st)])
        outcome(
          t,
          () => {
            ignore(
              t
              .app()
              .dispatch(asks, by=t.door().system("c"), [asks.f.usher.to(id)]),
            )
          },
          async fn() {
            let pews = t.rows(pew).map(x => (x[pew.f.k], x[pew.f.n]))
            pews.sort()
            pews.map(x => "\{x.0} \{x.1}").join(", ")
          },
        )
      },
    )
  }
}
