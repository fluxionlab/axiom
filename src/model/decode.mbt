// What comes from outside as JSON, and records made in the code of the application.

///|
/// The application says no, or what was given will not do. `code` and `status` are for the caller.
#derive(Debug)
pub(all) suberror Refused {
  Refused(code~ : String, status~ : Int32, about~ : BadInput?)
}

///|
/// Which item will not do, and what it has to be. The value is not in it.
#derive(Eq, Debug)
pub(all) struct BadInput {
  field : String
  rule : String
  limit : Int32?
}

///|
/// What was given, from the JSON of somebody outside, item by item as declared. What is not declared,
/// is missing or is of another type is refused. An item that need not be given may be left out or be
/// null; of one that is an `edit`, left out leaves the column and null empties it. Whether the rows
/// it names are there, and are his, is asked by the dispatch.
///
/// A decimal number is best written as a text: many a writer of JSON would round it. A moment and a
/// span are milliseconds.
pub fn[I, S, U] Interaction::decode(
  self : Interaction[I, S, U],
  told : Json,
) -> Array[Cell[Plain, Plain, I]] raise Refused {
  let values = @given.read(self.plan.items, told) catch {
    Unfit(field~, rule~, limit~) =>
      raise Refused(
        code="bad_value",
        status=422,
        about=Some({ field, rule, limit, }),
      )
  }
  self.plan.items.map(item => {
    let value = values.get(item.name).unwrap_or(Null)
    {
      plan: {
        column: item.name,
        value: Lit(written(item.ty, value)),
        even_if: [],
        over: None,
      },
      value: Some(Ok(value)),
    }
  })
}

///|
/// A record made in code: each item once, what need not be given may be left out. What will not do is
/// told where the record is used.
pub fn[L] Record::of(
  self : Record[L],
  cells : Array[Cell[Plain, Plain, L]],
) -> Args[L] {
  guard self.ty.plan is Record({ items, .. }) else {
    abort("a record that is none")
  }
  let given : @plan.Cells = Map([])
  let mut wrong : String? = None
  let say = (what : String) => if wrong is None { wrong = Some(what) }
  for cell in cells {
    let name = cell.plan.column
    if given.contains(name) {
      say("a record with \{name} given once")
    }
    match cell.value {
      Some(Ok(value)) => given[name] = value
      Some(Err(wanted)) => say("a record whose \{name} is \{wanted}")
      None => say("a record whose \{name} is given with .to(..)")
    }
  }
  let values = @given.filled(items, given)
  for item in items {
    if !values.contains(item.name) {
      say("a record with \{item.name}")
    }
  }
  { values, port: None, wrong, }
}
