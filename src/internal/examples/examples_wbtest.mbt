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
    ..[..ported, ..own, ..limits, ..apart, ..reported, ..unfit].map(x => {
      (x, [bookings])
    }),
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
/// Every kind of mistake there is, told by the type itself, so that one that is added is among them. Each
/// comes up as often as the others, and of a few dozen none stays out of a thousand.
fn mistake_kinds() -> Array[@plan.MistakeKind] {
  let out : Array[@plan.MistakeKind] = []
  for kind in (@quickcheck.samples(1000) : Array[@plan.MistakeKind]) {
    if !out.contains(kind) {
      out.push(kind)
    }
  }
  out
}

///|
test "without any one of the checks some example is not refused as it should be" {
  let cap = @kernel.Cap::mint()
  let needed = placed()
    .map(x => {
      @check.only_told_by_one([..x.1, ..x.0.modules].map(m => m.plan(cap)))
    })
    .flatten()
  let not_needed = [
    ..@check.said_rules.map(rule => rule.id),
    ..mistake_kinds().map(kind => kind.id()),
  ].filter(id => !needed.contains(id))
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
