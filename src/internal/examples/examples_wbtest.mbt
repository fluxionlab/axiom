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
fn all_examples() -> Array[Example] {
  [..ported, ..own, ..limits]
}

///|
/// The listing without the lines at its head that tell how to read it.
fn without_help(listing : String) -> String {
  match listing.find("== columns") {
    Some(at) => listing[at:].to_owned()
    None => ""
  }
}

///|
test "each example is opened, or refused with exactly these words" {
  let before = without_help(@app.listing([bookings])).split("\n").collect()
  for x in all_examples() {
    let modules = [bookings, ..x.modules]
    let said = @app.check_all(modules).map(f => "\{f}")
    if said != x.refused {
      fail("\{x.id}, \{x.about}: refused with\n\{said.join("\n")}")
    }
    if x.refused is [] {
      let more = without_help(@app.listing(modules))
        .split("\n")
        .filter(line => !before.contains(line))
        .map(line => line.to_owned())
        .collect()
      if more != x.listed {
        fail("\{x.id}, \{x.about}: listed\n\{more.join("\n")}")
      }
    }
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
  let examples = all_examples().map(x => {
    [bookings, ..x.modules].map(m => m.plan(cap))
  })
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
