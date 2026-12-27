// Several rules do the same with one row, or make the same one where there is none, and each of them is refused, with a
// code of its own. The rule that has the first turn is the one to answer, wherever it is listed.

///|
struct Coffer {
  k : @m.Field[Coffer, Int64, @m.Fixed]
  st : @m.Field[Coffer, St, @m.Staged]
}

///|
let coffer_pen : @m.Pen[Coffer] = @m.pen(
  @m.name("Coffer"),
  c => { k: c.col("k", @m.int), st: c.state("st", all=all_st, born=[P, H]), },
  keys=c => [@m.key([c.k.col()], or_refuse=no)],
)

///|
let coffer : @m.Entity[Coffer] = coffer_pen.entity()

///|
struct Closes {
  coffer : @m.Field[Closes, @m.Id[Coffer], @m.Told]
}

///|
/// What each of them does; it is refused with this.
priv enum Same_deed {
  /// To where the row cannot come from where it is.
  Moved_on
  /// The one with a number that nobody has yet, and which is born.
  Made_by_key
  /// The same, but what is asked goes by the row, and one that is found is let be by both.
  Made_and_moved
}

///|
fn Same_deed::step(
  self : Same_deed,
  no : @m.Refusal,
  i : Closes,
  place : Int32?,
) -> @m.Step[Closes] {
  let f = coffer.f
  let made = (then : (@m.Host[Coffer, Closes]) -> @m.Cases[Coffer, Closes]) => {
    @m.at(
      coffer,
      (_ : @m.Event[Coffer, Closes]) => {
        coffer_pen.or_born([f.k.matches(@m.lit(9L))], [f.st.born(H)])
      },
      (x, _) => in_its_turn(coffer_pen, place, then(x)),
    )
  }
  match self {
    Moved_on =>
      @m.at(coffer, e => @m.by_id(e[i.coffer]), (x, _) => {
        in_its_turn(
          coffer_pen,
          place,
          @m.always(
            coffer_pen.apply(x.moves(f.st, from=[P], to=D, or_refuse=no)),
          ),
        )
      })
    Made_by_key => made(_ => @m.always(@m.refuse(no)))
    Made_and_moved =>
      made(x => {
        @m.always(coffer_pen.apply(x.moves(f.st, from=[P], to=D, or_refuse=no)))
      })
  }
}

///|
fn closes_with(
  rules : (Closes) -> Array[@m.Step[Closes]],
) -> (@m.Module, @m.Interaction[Closes, Unit, @m.System]) {
  let closes = @m.interaction("Closes", who=@m.system, outcome=@m.done(), i => {
    ({ coffer: i.arg_id("coffer_id", coffer.name, @m.anyones()), } : Closes)
  })
  let m = @m.module_("coffers", [coffer.part(), closes.part()], wires=w => {
    w.when_asked(closes, (i, _) => rules(i))
  })
  (m, closes)
}

///|
async test "of several that would do the same and are all refused, the one with the first turn answers" {
  let codes = ["one", "two", "three"].map(code => @m.refusal(code))
  for deed in ([Moved_on, Made_by_key, Made_and_moved] : Array[Same_deed]) {
    // Who has the first turn, the second and so on; and how they are listed.
    for order in [[0, 1], [1, 0], [2, 0, 1]] {
      for listed in [order, order.rev()] {
        let (m, closes) = closes_with(i => {
          listed.map(nth => deed.step(codes[nth], i, order.search(nth)))
        })
        for both_ways in [true, false] {
          on_both(
            "\{order.map(nth => "\{nth}").join(" ")}, listed \{listed.map(nth => "\{nth}").join(" ")}, both ways \{both_ways}",
            ["one", "two", "three"][order[0]],
            async fn(store) {
              let t = @trial.Trial::open(
                [m],
                store~,
                starts_at=start,
                both_ways~,
              )
              let id = t.seed(coffer, [
                @trial.holds(coffer.f.k, 1L),
                @trial.holds(coffer.f.st, H),
              ])
              let got = try {
                ignore(
                  t
                  .app()
                  .dispatch(closes, by=t.door().system("c"), [
                    closes.f.coffer.to(id),
                  ]),
                )
                "done"
              } catch {
                @m.Refused(code~, ..) => code
                error => "\{error}"
              }
              t.close()
              got
            },
          )
        }
      }
    }
  }
}

///|
/// The code they answer with is the only thing that tells them apart, and it hangs on who is first.
async test "of several that would do the same it is asked who is first" {
  let codes = ["one", "two"].map(code => @m.refusal(code))
  for
    one in (
      [
        (Moved_on, "Coffer.st"),
        (Made_by_key, "which Coffer there are"),
        (Made_and_moved, "which Coffer there are, Coffer.st"),
      ] : Array[(Same_deed, String)]) {
    let (deed, at) = one
    let (m, closes) = closes_with(i => codes.map(no => deed.step(no, i, None)))
    came(
      at,
      "needs an order",
      m,
      [("Coffer", "\"k\", \"st\"")],
      asks="Closes#1 ; Closes#2: \{at}",
      async fn(t) {
        let id = t.seed(coffer, [
          @trial.holds(coffer.f.k, 1L),
          @trial.holds(coffer.f.st, H),
        ])
        ignore(
          t
          .app()
          .dispatch(closes, by=t.door().system("c"), [closes.f.coffer.to(id)]),
        )
      },
    )
  }
}
