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
let first_few : Array[Example] = [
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
