// Several rules do the same with one row, or make the same one where there is none, so that nobody has to say who is
// first; and each of them is refused, with a code of its own. The rule that is listed first is the one to answer. A
// test does it the other way round as well, and there it has to be the same one.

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
) -> @m.Step[Closes] {
  let f = coffer.f
  let made = (then : (@m.Host[Coffer, Closes]) -> @m.Cases[Coffer, Closes]) => {
    @m.at(
      coffer,
      (_ : @m.Event[Coffer, Closes]) => {
        coffer_pen.or_born([f.k.matches(@m.lit(9L))], [f.st.born(H)])
      },
      (x, _) => then(x),
    )
  }
  match self {
    Moved_on =>
      @m.at(coffer, e => @m.by_id(e[i.coffer]), (x, _) => {
        @m.always(coffer_pen.apply(x.moves(f.st, from=[P], to=D, or_refuse=no)))
      })
    Made_by_key => made(_ => @m.always(@m.refuse(no)))
    Made_and_moved =>
      made(x => {
        @m.always(coffer_pen.apply(x.moves(f.st, from=[P], to=D, or_refuse=no)))
      })
  }
}

///|
async test "of several that would do the same and are all refused, the one listed first answers" {
  let codes = ["one", "two", "three"].map(code => @m.refusal(code, status=409))
  for deed in ([Moved_on, Made_by_key, Made_and_moved] : Array[Same_deed]) {
    for order in [[0, 1], [1, 0], [2, 0, 1]] {
      let closes = @m.interaction(
        "Closes",
        who=@m.system,
        outcome=@m.done(),
        i => {
          (
            { coffer: i.arg_id("coffer_id", coffer.name, @m.anyones()), } :
            Closes)
        },
        does=(i, _) => order.map(nth => deed.step(codes[nth], i)),
      )
      let m = @m.module_("coffers", [coffer.part(), closes.part()])
      for both_ways in [true, false] {
        on_both(
          "\{order.map(nth => "\{nth}").join(" ")}, both ways \{both_ways}",
          ["one", "two", "three"][order[0]],
          async fn(store) {
            let t = @trial.Trial::open([m], store~, starts_at=start, both_ways~)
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
