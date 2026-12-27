///|
/// An application, and what it is refused with; nothing where it is not.
priv struct Example {
  id : String
  about : String
  modules : Array[@m.Module]
  refused : Array[String]
}

///|
/// It is refused with these words and no others.
fn no(
  id : String,
  about : String,
  modules : Array[@m.Module],
  refused : Array[String],
) -> Example {
  { id, about, modules, refused, }
}

///|
/// It is not refused.
fn yes(id : String, about : String, modules : Array[@m.Module]) -> Example {
  { id, about, modules, refused: [], }
}

///|
/// Each of them stands alone. A list more is one line more here.
fn examples() -> Array[Example] {
  [
    ..silent, ..shown, ..each_way, ..promised, ..left_out, ..first_few, ..of_another,
    ..told_alike, ..projected, ..round,
  ]
}

///|
test "each is opened, or refused with exactly these words" {
  let wrong = []
  for x in examples() {
    let said = @app.check_all(x.modules).map(f => "\{f}")
    said.sort()
    let refused = x.refused.copy()
    refused.sort()
    if said != refused {
      wrong.push("\{x.id}, \{x.about}:\n\{said.join("\n")}")
    }
  }
  if wrong is [_, ..] {
    fail(wrong.join("\n\n"))
  }
}

///|
test "without any one of the checks some example is not refused as it should be" {
  let cap = @kernel.Cap::mint()
  let needed = examples()
    .map(x => @check.only_told_by_one(@m.plans_of_modules(x.modules, cap)))
    .flatten()
  let not_needed = @check.done_rules
    .map(rule => rule.id)
    .filter(id => !needed.contains(id))
  assert_eq(not_needed, [])
}
