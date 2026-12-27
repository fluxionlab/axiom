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
let shelf : @m.Entity[Shelf] = @m.entity(@m.name("Shelf"), c => {
  n: c.mutable("n", @m.int),
})

///|
let card : @m.Entity[Card] = @m.entity(@m.name("Card"), c => {
  shelf: c.refers("shelf_id", shelf.name),
  no: c.mutable("no", @m.int),
  back: c.col("back", @m.int),
})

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
let label : @m.Entity[Label] = @m.entity(
  @m.name("Label"),
  c => { no: c.col("no", @m.int), cards: c.derived("cards", @m.int), },
  keys=l => [@m.key([l.no.col()], or_refuse=bad)],
)

///|
let tally : @m.Entity[Tally] = @m.entity(@m.name("Tally"), c => {
  shelf: c.refers("shelf_id", shelf.name),
  no: c.col("no", @m.int),
})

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
    does=(i, _) => does(i),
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
    let at = one.at.map(p => p.split(" of ").collect()[0].to_owned())
    "\{nth(one.a)} \{nth(one.b)}: \{at.join(", ")}"
  })
  .join(" | ")
}

///|
/// One more card of this number.
fn puts(i : Deal, no? : Int64) -> @m.Step[Deal] {
  @m.at(shelf, e => @m.by_id(e[i.shelf], missing=@m.refuse(gone)), (x, e) => {
    @m.always(
      @m.apply(
        @m.born(card, _ => {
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
/// One card, only where there is no pile. `next`: it is put to the pile after that.
fn fills(
  i : Deal,
  no? : Int64,
  back~ : Int64 = 0L,
  next~ : Bool = false,
) -> @m.Step[Deal] {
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
        missing=@m.apply(
          @m.born(card, _ => {
            [
              card.f.shelf.from(e[i.shelf]),
              card.f.no.from(if next { no_(e) + @m.lit(1L) } else { no_(e) }),
              card.f.back.from(@m.lit(back)),
            ]
          }),
        ),
      )
    },
    (_, _) => @m.always(@m.skip()),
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
        @m.apply(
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
fn tallies(i : Deal) -> @m.Step[Deal] {
  @m.each(
    pile,
    within=pile.f.shelf,
    of=e => e[i.shelf],
    where_=(_, _) => @m.lit(true),
    (x, _) => {
      @m.always(
        @m.apply(
          @m.born(tally, _ => {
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
  @m.at(label, e => @m.or_born([label.f.no.matches(e[i.no])], []), (_, _) => {
    @m.always(@m.skip())
  })
}

///|
fn[R] at_place(
  step : @m.Step[Deal],
  n : Int32,
  of~ : @m.Entity[R],
) -> @m.Step[Deal] {
  ignore(of)
  step.in_turn(place=n, by=(_ : @m.Event[R, Deal]) => [])
}

///|
test "whoever puts a card there or takes one away may bring the pile, or be the end of it" {
  // By hand. More cards on one pile come to the same, whoever is first.
  assert_eq(dealt(i => [puts(i), puts(i)]), "nothing to say")
  // Whoever is second finds the pile there, and there is one card, the same whoever has put it: so it is with any row
  // that two make sure of.
  assert_eq(dealt(i => [fills(i), fills(i)]), "nothing to say")
  assert_eq(dealt(i => [labels(i), labels(i)]), "nothing to say")
  // It is another card.
  assert_eq(
    dealt(i => [fills(i), fills(i, back=1L)]),
    "1 2: whether the Pile by the key ($shelf_id, $no) is there, the key",
  )
  // Neither makes sure of the pile it looks for. Whether the next one is there is nothing to them.
  assert_eq(
    dealt(i => [fills(i, next=true), fills(i, next=true)]),
    "nothing to say",
  )
  assert_eq(dealt(i => [puts(i), fills(i)]), "1 2: the key")
  // These are two piles.
  assert_eq(dealt(i => [puts(i, no=1L), fills(i, no=2L)]), "nothing to say")
  assert_eq(dealt(i => [puts(i, no=1L), fills(i, no=1L)]), "1 2: the key")
  // The last one may go, or be of another pile from then on.
  for moved in [false, true] {
    assert_eq(dealt(i => [takes(i, moved~), fills(i)]), "1 2: the key")
  }
  // One more pile for whoever goes through them.
  assert_eq(
    dealt(i => [puts(i), tallies(i)]),
    "1 2: whether the Pile made there is there",
  )
}

///|
test "where it is said who is first, nothing more has to be" {
  for one in [(i : Deal) => puts(i), (i : Deal) => fills(i)] {
    assert_eq(
      dealt(i => {
        [
          at_place(one(i), 0, of=shelf),
          at_place(fills(i), 1, of=pile),
          at_place(tallies(i), 2, of=pile),
        ]
      }),
      "nothing to say",
    )
  }
}

///|
test "a label and the cards that are counted for it do not wait for each other" {
  // It counts those that are there, whenever it is made.
  assert_eq(dealt(i => [puts(i), labels(i)]), "nothing to say")
  assert_eq(dealt(i => [labels(i), labels(i), puts(i)]), "nothing to say")
}
