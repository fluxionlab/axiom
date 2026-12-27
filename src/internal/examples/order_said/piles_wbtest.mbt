// Cards on a shelf, a pile for all that have one number, and a label that counts those with its number: what two rules
// have to do with each other where a row is there as long as others are, or is found by what others have in them.

///|
priv struct Shelf {
  n : @m.Field[Shelf, Int64, @m.Mutable]
}

///|
priv struct Card {
  shelf : @m.Field[Card, @m.Id[Shelf], @m.Link]
  no : @m.Field[Card, Int64, @m.Mutable]
  back : @m.Field[Card, Int64, @m.Fixed]
}

///|
priv struct Pile {
  shelf : @m.Field[Pile, @m.Id[Shelf], @m.Link]
  no : @m.Field[Pile, Int64, @m.Fixed]
  cards : @m.Field[Pile, Int64, @m.Derived]
}

///|
priv struct Label {
  no : @m.Field[Label, Int64, @m.Fixed]
  cards : @m.Field[Label, Int64, @m.Derived]
}

///|
priv struct Tally {
  shelf : @m.Field[Tally, @m.Id[Shelf], @m.Link]
  no : @m.Field[Tally, Int64, @m.Fixed]
}

///|
priv struct Deal {
  shelf : @m.Field[Deal, @m.Id[Shelf], @m.Told]
  no : @m.Field[Deal, Int64, @m.Told]
}

///|
let shelf_pen : @m.Pen[Shelf] = @m.pen(@m.name("Shelf"), c => {
  n: c.mutable("n", @m.int),
})

///|
let shelf : @m.Entity[Shelf] = shelf_pen.entity()

///|
let card_pen : @m.Pen[Card] = @m.pen(@m.name("Card"), c => {
  shelf: c.refers("shelf_id", shelf.name),
  no: c.mutable("no", @m.int),
  back: c.col("back", @m.int),
})

///|
let card : @m.Entity[Card] = card_pen.entity()

///|
let pile : @m.Entity[Pile] = @m.projection(
  @m.name("Pile"),
  of=card,
  many="cards",
  (g, cards) => {
    shelf: g.by_ref("shelf_id", card.f.shelf),
    no: g.by("no", card.f.no),
    cards,
  },
)

///|
let label_pen : @m.Pen[Label] = @m.pen(
  @m.name("Label"),
  c => { no: c.col("no", @m.int), cards: c.derived("cards", @m.int), },
  keys=l => [@m.key([l.no.col()], or_refuse=bad)],
)

///|
let label : @m.Entity[Label] = label_pen.entity()

///|
let tally_pen : @m.Pen[Tally] = @m.pen(@m.name("Tally"), c => {
  shelf: c.refers("shelf_id", shelf.name),
  no: c.col("no", @m.int),
})

///|
let tally : @m.Entity[Tally] = tally_pen.entity()

///|
/// Which of these rules, all of one interaction, have to say their order.
fn dealt(does : (Deal) -> Array[@m.Step[Deal]]) -> String raise {
  let deal : @m.Interaction[Deal, Unit, @m.System] = @m.interaction(
    "Deal",
    who=@m.system,
    outcome=@m.done(),
    i => {
      shelf: i.arg_id("shelf_id", shelf.name, @m.anyones()),
      no: i.arg("no", @m.int),
    },
  )
  let m = @m.module_(
    "cards",
    [
      shelf.part(),
      card.part(),
      pile.part(),
      label.part(),
      tally.part(),
      deal.part(),
    ],
    wires=w => {
      w.when_asked(deal, (i, _) => does(i))
      w.compute(
        label.f.cards,
        @m.count(card, by=@m.alike(card.f.no.is_in(label.f.no))),
      )
    },
  )
  let found = @meet.judged(@check.program([m.plan(@kernel.Cap::mint())]))
  assert_true(found.too_many is [] && found.round is [])
  if found.asked is [] {
    return "nothing to say"
  }
  found.asked
  .map(one => {
    let nth = (name : String) => {
      name.strip_prefix("Deal#").map_or(name, n => n.to_owned())
    }
    let at = one.at.map(p => p.text())
    "\{nth(one.a)} \{nth(one.b)}: \{at.join(", ")}"
  })
  .join(" | ")
}

///|
/// One more card of this number.
fn puts(i : Deal, no? : Int64, place? : Int32) -> @m.Step[Deal] {
  @m.at(shelf, e => @m.by_id(e[i.shelf], missing=@m.refuse(gone)), (x, e) => {
    at_place(
      place,
      @m.always(
        card_pen.births(_ => {
          [
            card.f.shelf.from(x.id()),
            card.f.no.from(if no is Some(n) { @m.lit(n) } else { e[i.no] }),
            card.f.back.from(@m.lit(0L)),
          ]
        }),
      ),
    )
  })
}

///|
/// One card, only where there is no pile.
fn fills(i : Deal, no? : Int64, place? : Int32) -> @m.Step[Deal] {
  let no_ = (e : @m.Event[Pile, Deal]) => {
    if no is Some(n) {
      @m.lit(n)
    } else {
      e[i.no]
    }
  }
  @m.at(
    pile,
    e => {
      @m.by_key(
        [pile.f.shelf.matches(e[i.shelf]), pile.f.no.matches(no_(e))],
        missing=card_pen.births(_ => {
          [
            card.f.shelf.from(e[i.shelf]),
            card.f.no.from(no_(e)),
            card.f.back.from(@m.lit(0L)),
          ]
        }),
      )
    },
    (_, _) => at_place(place, @m.always(@m.skip())),
  )
}

///|
/// All of this number go, or are of the next one from now on.
fn takes(i : Deal, moved~ : Bool) -> @m.Step[Deal] {
  @m.each(
    card,
    within=card.f.shelf,
    of=e => e[i.shelf],
    where_=(a, e) => a[card.f.no].equals(e[i.no]),
    (x, _) => {
      @m.always(
        card_pen.apply(
          if moved {
            x.set(card.f.no, @m.lit(100L))
          } else {
            x.remove()
          },
        ),
      )
    },
  )
}

///|
/// A tally for each pile there is.
fn tallies(i : Deal, place? : Int32) -> @m.Step[Deal] {
  @m.each(
    pile,
    within=pile.f.shelf,
    of=e => e[i.shelf],
    where_=(_, _) => @m.lit(true),
    (x, _) => {
      at_place(
        place,
        @m.always(
          tally_pen.births(_ => {
            [tally.f.shelf.from(x[pile.f.shelf]), tally.f.no.from(x[pile.f.no])]
          }),
        ),
      )
    },
  )
}

///|
/// The label of this number, or a new one.
fn labels(i : Deal) -> @m.Step[Deal] {
  @m.at(label, e => label_pen.or_born([label.f.no.matches(e[i.no])], []), (_, _) => {
    @m.always(@m.skip())
  })
}

///|
fn[H] at_place(place : Int32?, cases : @m.Cases[H, Deal]) -> @m.Cases[H, Deal] {
  match place {
    Some(place) => card_pen.in_turn(place~, cases)
    None => cases
  }
}

///|
test "whoever looks for a pile and whoever puts a card there or takes one away have to say who is first" {
  // By hand. More cards on one pile come to the same, whoever is first: nobody looks at the pile.
  assert_eq(dealt(i => [puts(i), puts(i)]), "nothing to say")
  assert_eq(dealt(i => [puts(i, no=1L), puts(i, no=2L)]), "nothing to say")
  // Each looks for a pile, and brings one where there is none.
  assert_eq(dealt(i => [fills(i), fills(i)]), "1 2: which Pile there are")
  assert_eq(dealt(i => [puts(i), fills(i)]), "1 2: which Pile there are")
  // The same where they are two piles: it is asked by the columns, and not by what stands in them.
  assert_eq(
    dealt(i => [puts(i, no=1L), fills(i, no=2L)]),
    "1 2: which Pile there are",
  )
  // The last one may go, or be of another pile from then on. And whoever takes all of a number goes through the cards.
  for moved in [false, true] {
    assert_eq(
      dealt(i => [takes(i, moved~), fills(i)]),
      "1 2: which Pile there are, which Card there are",
    )
  }
  // One more pile for whoever goes through them.
  assert_eq(dealt(i => [puts(i), tallies(i)]), "1 2: which Pile there are")
}

///|
test "where it is said who is first, nothing more has to be" {
  for one in [(i : Deal) => puts(i, place=0), (i : Deal) => fills(i, place=0)] {
    assert_eq(
      dealt(i => [one(i), fills(i, place=1), tallies(i, place=2)]),
      "nothing to say",
    )
  }
}

///|
test "a label and the cards that are counted for it do not wait for each other" {
  // It counts those that are there, whenever it is made.
  assert_eq(dealt(i => [puts(i), labels(i)]), "nothing to say")
  // Of two that look for the label and bring it where there is none, one is first.
  assert_eq(
    dealt(i => [labels(i), labels(i), puts(i)]),
    "1 2: which Label there are",
  )
}
