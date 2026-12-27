// A decision goes by the cards of a tray, and there is one more in the end. It may have read how many there are or what
// they come to; the latest or the earliest of them; or all of them. And the card may have been laid by a rule, or handed
// over by the decision itself, which then knows of it.
//
// A rule's card stops the dispatch whichever it was. Its own stops it for a count and a sum only: a decision that has
// found room for one could hand over three. There the tray itself has to say how many it holds; that asks once more, and
// it is done.

///|
struct Tray {
  count : @m.Field[Tray, Int64, @m.Derived]
  sum : @m.Field[Tray, Int64, @m.Derived]
  last : @m.Field[Tray, Int64?, @m.Derived]
  first : @m.Field[Tray, Int64?, @m.Derived]
}

///|
/// `holds`: the tray says itself how much it holds, three cards that come to twenty.
fn trays(holds : Bool) -> @m.Entity[Tray] {
  @m.pen(
    @m.name("Tray"),
    c => {
      count: c.derived("count", @m.int),
      sum: c.derived("sum", @m.int),
      last: c.derived("last", @m.opt(@m.int)),
      first: c.derived("first", @m.opt(@m.int)),
    },
    checks=t => {
      if holds {
        [
          @m.check(x => x[t.count].at_most(@m.lit(3L)), or_refuse=no),
          @m.check(x => x[t.sum].at_most(@m.lit(20L)), or_refuse=no),
        ]
      } else {
        []
      }
    },
  ).entity()
}

///|
struct Card {
  tray : @m.Field[Card, @m.Id[Tray], @m.Link]
  n : @m.Field[Card, Int64, @m.Fixed]
}

///|
let card_pen : @m.Pen[Card] = @m.pen(@m.name("Card"), c => {
  tray: c.refers("tray_id", @m.name("Tray")),
  n: c.col("n", @m.int),
})

///|
let card : @m.Entity[Card] = card_pen.entity()

///|
/// What the decision has read.
enum Read {
  Count
  Sum
  Last
  First
  /// All cards.
  Whole
}

///|
fn Read::name(self : Read) -> String {
  match self {
    Count => "count"
    Sum => "sum"
    Last => "last"
    First => "first"
    Whole => "whole"
  }
}

///|
fn Read::column(self : Read, t : Tray) -> @m.Col[Tray] {
  match self {
    Count | Whole => t.count.col()
    Sum => t.sum.col()
    Last => t.last.col()
    First => t.first.col()
  }
}

///|
struct Lay {
  tray : @m.Field[Lay, @m.Id[Tray], @m.Told]
  n : @m.Field[Lay, Int64, @m.Told]
  many : @m.Field[Lay, Int64, @m.Told]
  trays : @m.Protects[Lay, Tray]
  cards : @m.ProtectsSet[Lay, Card, Tray]?
  rows : @m.Appends[Lay, Card]
}

///|
/// `by_rule`: a rule lays the card, and the decision hands over none. Otherwise it hands over so many.
fn lay_by(
  tray : @m.Entity[Tray],
  read : Read,
  by_rule : Bool,
) -> @m.Interaction[Lay, Unit, @m.System] {
  @m.interaction(
    "Lay",
    who=@m.system,
    outcome=@m.done(),
    i => {
      tray: i.arg_id("tray_id", tray.name, @m.anyones()),
      n: i.arg("n", @m.int),
      many: i.arg("many", @m.int),
      trays: i.protects(tray, t => [read.column(t)]),
      cards: if read is Whole {
        Some(i.protects_set(card, within=c => c.tray, c => [c.n.col()]))
      } else {
        None
      },
      rows: i.appends(card),
    },
    decide=(ctx, args, i) => {
      match i.cards {
        Some(cards) => ignore(ctx.all(cards, args[i.tray]))
        None => ignore(ctx.one(i.trays, args[i.tray]))
      }
      let out = []
      if !by_rule {
        for _ in 0L..<args[i.many] {
          out.push(
            card_pen.row(i.rows, [
              card.f.tray.to(args[i.tray]),
              card.f.n.to(args[i.n]),
            ]),
          )
        }
      }
      out
    },
  )
}

///|
/// `by_rule`: a rule lays it.
fn trays_of(
  tray : @m.Entity[Tray],
  lay : @m.Interaction[Lay, Unit, @m.System],
  by_rule~ : Bool,
) -> Array[@m.Module] {
  let by = card.f.tray
  [
    @m.module_("trays", [tray.part(), card.part(), lay.part()], wires=w => {
      if by_rule {
        w.when_asked(lay, (i, _) => {
          [
            @m.at(tray, e => @m.by_id(e[i.tray]), (t, e) => {
              @m.always(
                card_pen.births(_ => {
                  [card.f.tray.from(t.id()), card.f.n.from(e[i.n])]
                }),
              )
            }),
          ]
        })
      }
      w.compute(tray.f.count, @m.count(card, by~))
      w.compute(tray.f.sum, @m.sum(card, by~, value=x => x[card.f.n]))
      w.compute(
        tray.f.last,
        @m.latest(card, by~, value=c => c[card.f.n], order=c => c[card.f.n]),
      )
      w.compute(
        tray.f.first,
        @m.earliest(card, by~, value=c => c[card.f.n], order=c => c[card.f.n]),
      )
    }),
  ]
}

///|
/// The tray has a five and a six. What it comes to where `many` cards of `n` more are laid, and how many there are then.
async fn laid(
  read : Read,
  holds~ : Bool,
  by_rule~ : Bool,
  cards : Array[(Int64, Int64)],
  comes_to : String,
) -> Unit {
  let tray = trays(holds)
  let lay = lay_by(tray, read, by_rule)
  let by = card.f.tray
  on_new(
    "trays_\{read.name()}_\{holds}_\{by_rule}",
    trays_of(tray, lay, by_rule~),
    async fn(t, system) {
      let out = []
      for one in cards {
        let (n, many) = one
        let id = t.seed(tray, [])
        for n in [5L, 6L] {
          ignore(
            t.seed(card, [@trial.holds(by, id), @trial.holds(card.f.n, n)]),
          )
        }
        let said = said_by(() => {
          ignore(
            t
            .app()
            .dispatch(lay, by=system, [
              lay.f.tray.to(id),
              lay.f.n.to(n),
              lay.f.many.to(many),
            ]),
          )
        })
        let said = if said.contains("it went by") { "stops" } else { said }
        out.push("\{said} \{t.row(tray, id).unwrap()[tray.f.count]}")
      }
      let how = "\{read.name()}, by a rule \{by_rule}, held \{holds}"
      assert_eq((how, out.join(", ")), (how, comes_to))
    },
  )
}

///|
async test "one more card than the decision has read of, by how it has read and by who lays it" {
  let lays = [(9L, 1L), (3L, 1L), (9L, 2L)]
  for read in [Read::Count, Sum, Last, First, Whole] {
    // Of the nine it is another that is the latest, of the three another that is the earliest.
    let by_rule = match read {
      Count | Sum | Whole => "stops 2, stops 2"
      Last => "stops 2, done 3"
      First => "done 3, stops 2"
    }
    let its_own = match read {
      Count | Sum => "stops 2, stops 2, stops 2"
      Last | First | Whole => "done 3, done 3, done 4"
    }
    laid(read, holds=false, by_rule=true, lays[:2].to_owned(), by_rule)
    laid(read, holds=false, by_rule=false, lays, its_own)
    // Where the tray says how much it holds, one is let in and two are not, whatever has been read.
    laid(read, holds=true, by_rule=false, lays, "done 3, done 3, no 2")
  }
}
