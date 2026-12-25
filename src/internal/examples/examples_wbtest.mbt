///|
/// One example: modules to open next to `bookings`, what they are refused with and, where they are
/// not, which lines the listing has more.
priv struct Example {
  id : String
  about : String
  modules : Array[@m.Module]
  refused : Array[String]
  listed : Array[String]
}

///|
/// Each example with what it stands next to: those about callers and named rows have `desk` as well.
fn placed() -> Array[(Example, Array[@m.Module])] {
  [
    ..[..ported, ..own, ..limits, ..unfit].map(x => (x, [bookings])),
    ..[..callers, ..own_callers, ..named, ..own_named].map(x => {
      (x, [bookings, desk])
    }),
  ]
}

///|
/// The listing without the lines at its head that tell how to read it.
fn without_help(listing : String) -> Array[String] {
  let lines = listing.split("\n").map(line => line.to_owned()).collect()
  let mut from = 0
  while from < lines.length() &&
        (!lines[from].has_prefix("== ") || lines[from] == "== how to read this") {
    from += 1
  }
  lines[from:].to_owned()
}

///|
/// In the order of the letters: which check is told first says nothing.
fn in_order(said : Array[String]) -> Array[String] {
  let out = said.copy()
  out.sort()
  out
}

///|
test "each example is opened, or refused with exactly these words" {
  let wrong = []
  for placed in placed() {
    let (x, beside) = placed
    let modules = [..beside, ..x.modules]
    let said = @app.check_all(modules).map(f => "\{f}")
    if in_order(said) != in_order(x.refused) {
      wrong.push("\{x.id}, \{x.about}: refused with\n\{said.join("\n")}")
    }
    if x.refused is [] {
      let before = without_help(@app.listing(beside))
      let more = without_help(@app.listing(modules)).filter(line => {
        !before.contains(line)
      })
      if more != x.listed {
        wrong.push("\{x.id}, \{x.about}: listed\n\{more.join("\n")}")
      }
    }
  }
  if wrong is [_, ..] {
    fail(wrong.join("\n\n"))
  }
}

///|
test "without any one of the checks some example is not refused as it should be" {
  let cap = @kernel.Cap::mint()
  let examples = placed().map(x => [..x.1, ..x.0.modules].map(m => m.plan(cap)))
  let not_needed = @check.rules
    .iter()
    .filter(rule => {
      examples
      .iter()
      .all(x => @check.findings(x) == @check.findings(x, without=[rule.id]))
    })
    .map(rule => rule.id)
    .collect()
  assert_eq(not_needed, [])
}

///|
async test "nothing wrong is found, and the application still says that it cannot dispatch" {
  let said = try
    @app.App::open([bookings], store=@app.sqlite(":memory:"))
  catch {
    Rejected(found) => found.map(f => "\{f}")
  } noraise {
    _ => []
  }
  assert_eq(said, [
    "open App::open: nothing is wrong with the declarations, but this version of the framework cannot dispatch yet",
  ])
}
