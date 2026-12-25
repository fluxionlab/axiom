///|
/// What everything is called. The declarations are the same whatever stands here.
priv struct Names {
  shelf : String
  box : String
  item : String
  hit : String
  /// The reference from an item to its box, from a box to its shelf, and from a shelf to the one above.
  up : String
  /// The other reference from an item to a box.
  over : String
  /// A column with JSON, and one of text that is named after it.
  doc : String
  doc_text : String
  kind : String
  /// The items of the payload.
  mode : String
  given : String
}

///|
let cap : @kernel.Cap = @kernel.Cap::mint()

///|
let plainly : Names = {
  shelf: "Shelf",
  box: "Box",
  item: "Item",
  hit: "Hit",
  up: "within",
  over: "beside",
  doc: "doc",
  doc_text: "remark",
  kind: "kind",
  mode: "mode",
  given: "given",
}

///|
/// The words that begin a path, name one side of a link or a row in a rule, or mean something in SQL,
/// each where another of them might be meant.
let otherwise : Array[Names] = [
  {
    shelf: "Payload",
    box: "Record",
    item: "Event",
    hit: "Link",
    up: "record",
    over: "old_record",
    doc: "payload",
    doc_text: "payload_json",
    kind: "interaction_name",
    mode: "payload",
    given: "record",
  },
  {
    shelf: "Target",
    box: "Source",
    item: "Link",
    hit: "Host",
    up: "source",
    over: "target",
    doc: "link",
    doc_text: "source_id",
    kind: "target_id",
    mode: "source",
    given: "source_id",
  },
  {
    shelf: "Line",
    box: "Self",
    item: "Record",
    hit: "Old",
    up: "payload",
    over: "link",
    doc: "record",
    doc_text: "payload_json",
    kind: "record_id",
    mode: "interaction",
    given: "event",
  },
  {
    shelf: "Host",
    box: "Me",
    item: "Row",
    hit: "New",
    up: "target",
    over: "source",
    doc: "link",
    doc_text: "target_id",
    kind: "source_id",
    mode: "target",
    given: "link",
  },
  {
    shelf: "Group",
    box: "Order",
    item: "Select",
    hit: "Table",
    up: "self",
    over: "host",
    doc: "old",
    doc_text: "new",
    kind: "event",
    mode: "self",
    given: "new",
  },
  {
    shelf: "User",
    box: "Where",
    item: "From",
    hit: "Join",
    up: "select",
    over: "order",
    doc: "group",
    doc_text: "from",
    kind: "where",
    mode: "null",
    given: "value",
  },
  {
    shelf: "Limit",
    box: "Values",
    item: "Union",
    hit: "Index",
    up: "user",
    over: "table",
    doc: "default",
    doc_text: "null",
    kind: "case",
    mode: "not",
    given: "is",
  },
]
