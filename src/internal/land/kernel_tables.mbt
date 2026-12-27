// The tables of the kernel. Whoever puts a statement about one of them together takes the names of
// the columns from here.

///|
/// How a column of the kernel is kept.
priv enum Kind {
  Words
  Number
}

///|
priv struct KernelColumn {
  name : String
  kind : Kind
  must : Bool
}

///|
/// A table of the kernel: its columns, the ones that make its primary key, its indexes.
priv struct KernelPlan {
  table : @names.KernelTable
  columns : Array[KernelColumn]
  primary : Array[String]
  /// The name after that of the table, whether it is unique, the columns, and for which rows.
  indexes : Array[(String, Bool, Array[String], String)]
}

///|
fn must(name : String, kind : Kind) -> KernelColumn {
  { name, kind, must: true, }
}

///|
fn may(name : String, kind : Kind) -> KernelColumn {
  { name, kind, must: false, }
}

///|
/// The requests somebody has still to do something about. Whoever looks for them writes it so, or
/// the index is not used.
pub let under_way : String = "\"step\" IN ('to_send', 'asked', 'accepted')"

///|
/// Every table of the kernel, in the order they are made. `_Engine_` is the first: by it another
/// engine tells whose database this is.
let kernel_plans : Array[KernelPlan] = [
  {
    table: Engine,
    columns: [
      must("fingerprint", Words),
      // 1 for the one that may dispatch.
      must("current", Number),
      // 1 where the database is one for tests; the same in every row.
      must("for_tests", Number),
      // What the values of each column mean, which the tables do not tell.
      must("meanings", Words),
      // For each key digests are made with, what it makes of a text that is always the same.
      must("digest_keys", Words),
    ],
    primary: ["fingerprint"],
    indexes: [("current", true, ["current"], "\"current\" = 1")],
  },
  {
    // One row for each dispatch that wrote something. Only added to.
    table: Event,
    columns: [
      must("id", Words),
      // What it came from, and the name of that: `Asked`, `Due` and so on.
      must("cause", Words),
      must("name", Words),
      must("layers", Words),
      may("from", Words),
      must("received_at", Number),
      must("done_at", Number),
      must("payload", Words),
      may("received", Words),
      may("result_entity", Words),
      may("result_id", Words),
      may("result_state", Words),
      must("settings", Words),
      must("fingerprint", Words),
      must("born", Words),
      may("once_key", Words),
      may("payload_digest", Words),
    ],
    primary: ["id"],
    indexes: [
      ("once_key", true, ["once_key"], "\"once_key\" IS NOT NULL"),
      ("received", false, ["received"], "\"received\" IS NOT NULL"),
    ],
  },
  {
    // A line for each row a dispatch has put there, changed or taken away, and for each cell of it that
    // has become something else. Written by the statement that writes the rows. Only added to.
    table: Change,
    columns: [
      must("event", Words),
      must("entity", Words),
      must("id", Words),
      // Empty in the line about the row itself: that it was born, or that it was removed.
      must("column", Words),
      // `born`, `changed` or `removed`. Of a new row there is no line for a cell that is as it was
      // born; of one that was removed there is one for each.
      must("what", Words),
      // As the column has it, written as text: a number with digits after the point without the point.
      may("was", Words),
      may("now", Words),
      // 1 where neither is told, as it is personal data or a secret.
      must("hidden", Number),
      // The rules that did it, each with its arm: `[["Book#1",0]]`.
      must("by", Words),
    ],
    primary: ["event", "entity", "id", "column"],
    indexes: [],
  },
  {
    // What is to be sent, one row at most for a process and a row. `land` adds it; the rest is
    // written by whoever sends.
    table: Request,
    columns: [
      must("process", Words),
      must("host_entity", Words),
      must("host_id", Words),
      must("entry", Number),
      must("event", Words),
      must("content", Words),
      // What the values in it were when it was put down: another version may read them otherwise.
      must("shape", Words),
      // `to_send`; `asked`, when it was sent and nobody knows what became of it; `accepted`, when the
      // other side has it and will tell later; `answered`; `left`, when it is not sent any more.
      must("step", Words),
      must("tries", Number),
      may("first_at", Number),
      must("next_at", Number),
      may("holder", Words),
      may("until", Number),
      // One more each time somebody takes it, and it never goes back: whoever had it before cannot
      // write any more.
      must("fence", Number),
      may("fault", Words),
    ],
    primary: ["process", "host_entity", "host_id"],
    indexes: [("next_at", false, ["next_at"], under_way)],
  },
  {
    table: Received,
    columns: [
      must("id", Words),
      must("cause", Words),
      must("name", Words),
      may("host_entity", Words),
      may("host_id", Words),
      may("their_key", Words),
      // Of all that was told by one key the first is 1.
      must("nr", Number),
      must("at", Number),
      must("by", Words),
      must("cells", Words),
      must("shape", Words),
      // How often somebody has begun with it and was cut off, and when that was counted last.
      must("tries", Number),
      may("counted_at", Number),
      may("conclusion", Words),
      may("reason", Words),
      may("concluded_at", Number),
    ],
    primary: ["id"],
    indexes: [
      (
        "their_key",
        true,
        ["name", "their_key", "nr"],
        "\"their_key\" IS NOT NULL",
      ),
      // What a row was answered before.
      ("host", false, ["host_id", "name", "nr"], "\"host_id\" IS NOT NULL"),
      ("open", false, ["at", "id"], "\"conclusion\" IS NULL"),
      (
        "left",
        false,
        ["at"],
        "\"conclusion\" IN ('refused', 'gave_up', 'differs')",
      ),
    ],
  },
  {
    // An item of the payload of an event, or of something received, that is personal data. An item
    // that is of two people has two rows, and goes with either.
    table: Personal,
    columns: [
      // The table it was taken out of, `Event` or `Received`, and the row there.
      must("of", Words),
      must("of_id", Words),
      must("item", Words),
      must("value", Words),
      // Empty as long as nobody knows whose it is.
      must("who", Words),
      must("id", Words),
    ],
    primary: ["of", "of_id", "item", "who", "id"],
    indexes: [("who", false, ["who", "id"], "")],
  },
  {
    table: Erasing,
    columns: [must("who", Words), must("id", Words), must("event", Words)],
    primary: ["who", "id"],
    indexes: [],
  },
  {
    // The content is in the store, and never here.
    table: Blob,
    columns: [
      must("key", Words),
      // Who handed it in; nobody where the application itself did.
      may("by_who", Words),
      may("by_id", Words),
      must("media", Words),
      must("size", Number),
      must("digest", Words),
      must("made_at", Number),
      // When it is to be asked whether anything still points at it.
      may("ask_at", Number),
      // 1 once nothing did: nobody can get it or use it any more.
      must("taken", Number),
    ],
    primary: ["key"],
    indexes: [("ask_at", false, ["ask_at"], "\"ask_at\" IS NOT NULL")],
  },
  {
    table: Access,
    columns: [
      must("id", Words),
      must("at", Number),
      must("who", Words),
      // The query or the interaction by which it was seen.
      must("query", Words),
      must("found", Words),
    ],
    primary: ["id"],
    indexes: [("at", false, ["at"], "")],
  },
  {
    // One row for each thing there is trouble with; it is opened anew when that comes back.
    table: Trouble,
    columns: [
      must("kind", Words),
      must("at", Words),
      // Empty where it is about no row.
      must("row_entity", Words),
      must("row_id", Words),
      // The moment a timer went by, in digits; empty where there is none.
      must("due", Words),
      must("since", Number),
      may("event", Words),
      may("closed_at", Number),
      // What somebody has said to it when it was settled.
      may("why", Words),
    ],
    primary: ["kind", "at", "row_entity", "row_id", "due"],
    indexes: [
      ("open", false, ["kind", "since"], "\"closed_at\" IS NULL"),
      // Whether there is trouble with a timer of a row, of whatever kind.
      ("row", false, ["row_id", "at", "due"], ""),
    ],
  },
  {
    table: Number,
    columns: [
      must("entity", Words),
      must("column", Words),
      // The digest of what makes the group.
      must("within", Words),
      must("last", Number),
    ],
    primary: ["entity", "column", "within"],
    indexes: [],
  },
]

///|
/// What makes them, a line for each column and constraint. `by_done`: events are looked for by when they were done.
fn kernel_statements(
  dialect : @driver.Dialect,
  temporary~ : Bool,
  by_done~ : Bool,
) -> Array[Statement] {
  let out = []
  let after = []
  for plan in kernel_plans {
    let quoted = @names.kernel_table(plan.table)
    let name = bare(quoted)
    let lines = plan.columns.map(c => {
      let ty = match (c.kind, dialect) {
        (Words, _) => text_type(dialect)
        (Number, Postgres) => "bigint"
        (Number, Sqlite) => "INTEGER"
      }
      "\"\{c.name}\" \{ty}\{if c.must { " NOT NULL" } else { "" }}"
    })
    let listed = (names : Array[String]) => {
      names.map(n => "\"\{n}\"").join(", ")
    }
    lines.push(
      "CONSTRAINT \"\{name}.primary\" PRIMARY KEY (\{listed(plan.primary)})",
    )
    out.push({ table: name, sql: made(quoted, lines, dialect, temporary), })
    let indexes = if by_done && plan.table is Event {
      [..plan.indexes, ("done_at", false, ["done_at"], "")]
    } else {
      plan.indexes
    }
    for index in indexes {
      let (part, unique, columns, where_) = index
      after.push({
        table: name,
        sql: "CREATE \{if unique { "UNIQUE " } else { "" }}INDEX \"\{name}.\{part}\" ON \{quoted} (\{listed(columns)})\{if where_ == "" { "" } else { " WHERE " + where_ }}",
      })
    }
  }
  [..out, ..after]
}

///|
fn made(
  table : String,
  lines : Array[String],
  dialect : @driver.Dialect,
  temporary : Bool,
) -> String {
  let make = if temporary { "CREATE TEMPORARY TABLE" } else { "CREATE TABLE" }
  // Without it SQLite makes a sum that is too large a floating point number, and keeps that.
  let kind = match dialect {
    Postgres => ""
    Sqlite => " STRICT"
  }
  "\{make} \{table} (\n\{lines.join(",\n")}\n)\{kind}"
}
