// A set of which only the first few are taken.

///|
/// Who is among the first few goes by the other rows of the set, so it has to be said who comes first, or
/// that any will do. Told from the declaration: how many rows there happen to be makes no difference.
let first_few : Array[Rule] = [
  {
    id: "C72.first_few_of_what",
    code: "C72",
    run: each_rule((_, c) => {
      guard c.step.host is Each({ take: Some(most), order: Unsaid, .. }) else {
        []
      }
      [
        "takes the first \{most} of the rows of a set, and does not say which come first: order them, order_by=[..], or say that any will do, any_order=\"..\"",
      ]
    }),
  },
]
