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
/// Each example with what it stands next to: those about callers have `desk` as well.
fn placed() -> Array[(Example, Array[@m.Module])] {
  [
    ..[..ported, ..own, ..limits].map(x => (x, [bookings])),
    ..[..callers, ..own_callers].map(x => (x, [bookings, desk])),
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
/// Personal data in a record that is not marked as a whole. Records come with the payloads of
/// interactions; until then this one is made by hand.
let unmarked_record : @plan.ModulePlan = {
  name: "m",
  parts: [
    Entity({
      name: "B9",
      columns: [
        {
          name: "a",
          ty: Record([("tel", Personal(Text(0, 200), false))]),
          how: Fixed,
          owners: [],
          group: None,
        },
      ],
    }),
  ],
}

///|
test "a record with personal data in it is marked as a whole" {
  inspect(
    @check.findings([unmarked_record])
    .map(f => "\{f.check} \{f.at}: \{f.what}")
    .join("\n"),
    content="C18 B9.a: holds personal data inside, and the column as a whole is not marked: write personal(the whole type), and say whose it is with held_by",
  )
}

///|
test "without any one of the checks some example is not refused as it should be" {
  let cap = @kernel.Cap::mint()
  let examples = placed().map(x => [..x.1, ..x.0.modules].map(m => m.plan(cap)))
  examples.push([unmarked_record])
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
test "nothing wrong is found, and the application still says that it cannot dispatch" {
  let said = try @app.App::open([bookings]) catch {
    Rejected(found) => found.map(f => "\{f}")
  } noraise {
    _ => []
  }
  assert_eq(said, [
    "open App::open: nothing is wrong with the declarations, but this version of the framework cannot dispatch yet",
  ])
}
