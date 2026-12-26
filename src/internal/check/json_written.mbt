///|
let json_written : Rule = {
  id: "C3.no_json",
  code: "C3",
  run: written(v => {
    guard v.why_no_json() is Some((wanted, looks)) else { return None }
    let looks = if looks.iter().count() > 60 {
      "\{String::from_iter(looks.iter().take(60))}.."
    } else {
      looks
    }
    Some(
      "\{looks} is written there and cannot be kept: what is wanted is \{wanted}",
    )
  }),
}
