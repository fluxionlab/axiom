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
  no(
    "first_of_any_order",
    "any two, and it is said; but which there are left to take hangs on what has been done to those before",
    dimmed(@m.any_few(2, why="one is as good as another")),
    [
      "C73.who_is_first Dim#1 ; itself, for two rows of its set: when Dim is asked, both have to do with Bulb.glow, and one of them changes it. Nothing says which is first. Say through=rows_in_turn() of the pen of Bulb: that alone goes by the ids of the rows, and each finds what those before it have done. Where it matters which is first, say by what with by=",
    ],
  ),
]
