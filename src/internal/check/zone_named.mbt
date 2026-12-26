///|
/// A zone that is not there has no time of day and no date: whatever asked for one would stop there each
/// time.
let zone_named : Rule = {
  id: "C3.no_such_zone",
  code: "C3",
  run: written(v => {
    if v is Of(Zone, Text(name)) && !@calendar.is_zone(name) {
      Some(
        "there is no time zone \{@text.quoted(name)}: write its IANA name, as Asia/Tokyo, with capitals where it has them",
      )
    } else {
      None
    }
  }),
}

///|
/// Of every value written into an expression, wherever that stands.
fn written(
  wrong : (@plan.Lit) -> String?,
) -> (World) -> Array[(String, String)] {
  w => {
    let out = []
    for p in w.places {
      p.ast.walk(x => {
        if x is Lit(v) && wrong(v) is Some(why) {
          out.push((p.at, why))
        }
      })
    }
    out
  }
}
