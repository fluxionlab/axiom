///|
priv struct Dim {
  shop : @m.Field[Dim, @m.Id[Shop], @m.Told]
}

///|
/// Puts out two of the bulbs of a shop.
fn dimmed(through : @m.Through[Bulb]) -> Array[@m.Module] {
  let dim : @m.Interaction[Dim, Unit, @m.System] = @m.interaction(
    "Dim",
    who=@m.system,
    outcome=@m.done(),
    i => { shop: i.arg_id("shop_id", shop.name, @m.anyones()), },
  )
  bulbs([dim.part()], wires=w => {
    w.when_asked(dim, (i, _) => {
      [
        @m.each(
          bulb,
          within=bulb.f.shop,
          of=e => e[i.shop],
          missing=late,
          where_=(b, _) => b[bulb.f.times].equals(@m.lit(1)),
          through~,
          (b, _) => put_out(b),
        ),
      ]
    })
  })
}

///|
/// The same, and nobody says which: only the old way can leave it out.
fn dimmed_unsaid() -> Array[@m.Module] {
  let dim : @m.Interaction[Dim, Unit, @m.System] = @m.interaction(
    "Dim",
    who=@m.system,
    outcome=@m.done(),
    i => { shop: i.arg_id("shop_id", shop.name, @m.anyones()), },
  )
  bulbs([dim.part()], wires=w => {
    w.when_asked(dim, (i, _) => {
      [
        @m.each(
          bulb,
          within=bulb.f.shop,
          of=e => e[i.shop],
          missing=late,
          where_=(b, _) => b[bulb.f.times].equals(@m.lit(1)),
          take=2,
          (b, _) => put_out(b),
        ),
      ]
    })
  })
}

///|
let first_few : Array[Example] = [
  no(
    "first_of_no_order",
    "two of a set, and nobody says which",
    dimmed_unsaid(),
    [
      "C72 Dim#1: takes the first 2 of the rows of a set, and does not say which come first: order them, order_by=[..], or say that any will do, any_order=\"..\"",
    ],
  ),
  yes(
    "first_of_an_order",
    "the two that burn longest",
    dimmed(@m.only_first(2, by=bulb.f.lit_at.rising())),
  ),
  yes(
    "first_of_any_order",
    "any two, and it is said",
    dimmed(@m.any_few(2, why="one is as good as another")),
  ),
]
