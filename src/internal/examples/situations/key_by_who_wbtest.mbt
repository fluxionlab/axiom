// Which row a rule asks for goes by whether somebody still counts: the key of the one it takes, or makes where there is
// none, is worked out from that. Another rule asks for a row of the same kind, and has to say who is first, whichever keys
// the two come to. And a rule that changes whether he counts, by his state or by taking him away, is before both or after
// both.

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
/// `other`, and writes 7. `first`: whether the one that goes by him is the first of these two, if that is said.
fn ushered(
  before : Before_it,
  other : Int64,
  first : Bool?,
) -> (@m.Module, @m.Interaction[Ushered, Unit, @m.System]) {
  let f = pew.f
  let (one, two) = match first {
    Some(true) => (Some(0), Some(1))
    Some(false) => (Some(1), Some(0))
    None => (None, None)
  }
  let to_pew = (
    k : (@m.Event[Pew, Ushered]) -> @m.Expr[Pew, Ushered, Int64],
    n : Int64,
    after_him : Int32?,
    place : Int32?,
  ) => {
    @m.at(
      pew,
      e => pew_pen.or_born([f.k.matches(k(e))], [f.n.from(@m.lit(0L))]),
      (x, _) => {
        in_its_turn(
          usher_pen,
          after_him,
          in_its_turn(
            pew_pen,
            place,
            @m.always(pew_pen.apply(x.set(f.n, @m.lit(n)))),
          ),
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
        let by_him = (after_him : Int32?) => {
          to_pew(
            e => @m.choose(ushers.is_live(e[i.usher]), @m.lit(1L), @m.lit(2L)),
            5L,
            after_him,
            one,
          )
        }
        let to_him = (
          does : (@m.Host[Usher, Ushered]) -> @m.Then[Usher, Ushered],
        ) => {
          @m.at(usher, e => @m.by_id(e[i.usher]), (x, _) => {
            usher_pen.in_turn(place=0, @m.always(does(x)))
          })
        }
        let others = to_pew(_ => @m.lit(other), 7L, None, two)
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
async test "a key that is worked out from whether somebody counts, and another that is written out" {
  // The pew that the other asks for, and what there is afterwards if the one that goes by him is first, and if it is last.
  let cases : Array[(Before_it, St, Int64, String, String)] = [
    (Let_be, P, 2L, "1 5, 2 7", "1 5, 2 7"),
    (Let_be, H, 1L, "1 7, 2 5", "1 7, 2 5"),
    (Let_be, P, 1L, "1 7", "1 5"),
    (Let_be, H, 2L, "2 7", "2 5"),
    // It is the other pew by then.
    (Stops_counting, P, 2L, "2 7", "2 5"),
    (Taken_away, P, 2L, "2 7", "2 5"),
  ]
  for one in cases {
    let (before, st, other, if_first, if_last) = one
    for
      case in [
        (None, "needs an order"),
        (Some(true), if_first),
        (Some(false), if_last),
      ] {
      let (first, expect) = case
      let (m, asks) = ushered(before, other, first)
      let who = if before is Let_be {
        "Ushered#1 ; Ushered#2"
      } else {
        "Ushered#2 ; Ushered#3"
      }
      let how = match first {
        Some(true) => ", and he is asked about first"
        Some(false) => ", and he is asked about last"
        None => ""
      }
      on_both(
        "\{@debug.to_string(before)}, \{@m.Choice::text(st)}, and the pew \{other}\{how}",
        expect,
        async fn(store) {
          let t = opened_unsaid([m], store)
          let id = t.seed(usher, [@trial.holds(usher.f.st, st)])
          let got = outcome(
            t,
            asks=if first is None {
              "\{who}: which Pew there are, Pew.n"
            } else {
              ""
            },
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
          t.close()
          got
        },
      )
    }
  }
}
