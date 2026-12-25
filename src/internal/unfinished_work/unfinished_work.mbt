// What an application has asked for and is not finished: entries of the outbox, timers
// and external processes. A row says by name which declaration it is of, and only a
// version that declares it takes the row up. The package migration asks before it goes
// over to another version, and the runtime when it sets up, also without that package.

///|
pub let outbox_table_name : String = "_Outbox_"

///|
pub let scheduled_trigger_table_name : String = "_ScheduledTrigger_"

///|
/// Before the name of an external process in the entries of the outbox that ask for it.
pub let external_process_prefix : String = "external_process:"

///|
#derive(Eq, Hash)
pub(all) enum Kind {
  Outbox
  Timer
  ExternalProcess
}

///|
pub fn Kind::as_str(self : Kind) -> String {
  match self {
    Outbox => "outbox"
    Timer => "timer"
    ExternalProcess => "external-process"
  }
}

///|
/// Rows of one table that are of one declaration, the one with `name` on `host`. Those of
/// the outbox are also of one topic.
pub(all) struct Rows {
  kind : Kind
  name : String
  host : String
  topic : String?
  count : Int64
}

///|
/// What is not finished of one declaration.
pub(all) struct Work {
  kind : Kind
  name : String
  host : String
  topics : Array[String]
  entries : Int64
}

///|
pub fn Work::text(self : Work) -> String {
  let what = match self.kind {
    Outbox => "the outbox"
    Timer => "the scheduled trigger"
    ExternalProcess => "the external process"
  }
  let topics = if self.topics.is_empty() {
    ""
  } else {
    " (topic \{self.topics.map(topic => "'\{topic}'").join(", ")})"
  }
  "\{self.entries} of \{what} '\{self.name}' on '\{self.host}'\{topics}"
}

///|
/// The declarations of a version that take up rows.
pub(all) struct Declared {
  /// The entities and relations it knows. Rows on a host that is none of them are those of
  /// another application that keeps its data beside, as far as can be told, and not looked at.
  hosts : Array[String]
  /// The topics of its outboxes.
  topics : Array[String]
  /// The names of its scheduled triggers, each with the host.
  timers : Array[(String, String)]
  /// The names of its external processes, each with the host and the topic.
  processes : Array[(String, String, String)]
}

///|
/// Whether something of `self` takes up rows of the declaration. An entry of the outbox
/// goes by its topic, whichever outbox has it.
pub fn Declared::has(
  self : Declared,
  kind : Kind,
  name : String,
  host : String,
  topic : String?,
) -> Bool {
  match kind {
    Outbox => topic is Some(topic) && self.topics.contains(topic)
    Timer => self.timers.contains((name, host))
    ExternalProcess =>
      self.processes
      .iter()
      .any(p => {
        p.0 == name && p.1 == host && (topic is None || topic == Some(p.2))
      })
  }
}

///|
/// The rows on hosts `declared` knows, of declarations it does not have, by declaration: those that wait or
/// that a worker has leased, as a lease can end without an outcome; or, with `all`, also
/// those that are done with. The timers of computations are not among them: a migration
/// clears them, and computes anew. Neither are entries that were given up.
pub async fn rows_not_declared(
  dialect : @driver.Dialect,
  query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow] raise @driver.DriverError,
  declared : Declared,
  all~ : Bool = false,
) -> Array[Rows] raise @driver.DriverError {
  let names = query(
    match dialect {
      Sqlite =>
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name IN ('\{outbox_table_name}', '\{scheduled_trigger_table_name}')"
      Postgres =>
        "SELECT table_name FROM information_schema.tables WHERE table_schema = current_schema() AND table_name IN ('\{outbox_table_name}', '\{scheduled_trigger_table_name}')"
    },
    [],
  ).filter_map(row => row.get_at(0).bind(@driver.SqlValue::as_text))
  let waiting = if all {
    ""
  } else {
    " AND \"status\" IN ('pending', 'leased')"
  }
  let out : Array[Rows] = []
  let add = (kind, name, host, topic, row : @driver.SqlRow) => {
    if declared.hosts.contains(host) && !declared.has(kind, name, host, topic) {
      out.push({
        kind,
        name,
        host,
        topic,
        count: match row.get("n") {
          Some(Int(n)) => n
          _ => 0L
        },
      })
    }
  }
  let text = (row : @driver.SqlRow, column) => {
    row.get(column).bind(@driver.SqlValue::as_text).unwrap_or("")
  }
  if names.contains(outbox_table_name) {
    for
      row in query(
        "SELECT \"spec_name\", \"source_record\", \"topic\", \"mutation_kind\", COUNT(*) AS \"n\" FROM \"\{outbox_table_name}\" WHERE 1 = 1\{waiting} GROUP BY \"spec_name\", \"source_record\", \"topic\", \"mutation_kind\" ORDER BY \"spec_name\", \"source_record\", \"topic\"",
        [],
      ) {
      let name = text(row, "spec_name")
      let (kind, name) : (Kind, String) = if text(row, "mutation_kind") ==
        "external_process_dispatch" {
        (
          ExternalProcess,
          name.strip_prefix(external_process_prefix).unwrap_or(name).to_owned(),
        )
      } else {
        (Outbox, name)
      }
      add(kind, name, text(row, "source_record"), Some(text(row, "topic")), row)
    }
  }
  if names.contains(scheduled_trigger_table_name) {
    for
      row in query(
        "SELECT \"spec_name\", \"host_entity\", \"trigger_kind\", COUNT(*) AS \"n\" FROM \"\{scheduled_trigger_table_name}\" WHERE \"trigger_kind\" <> 'realtime'\{waiting} GROUP BY \"spec_name\", \"host_entity\", \"trigger_kind\" ORDER BY \"spec_name\", \"host_entity\"",
        [],
      ) {
      add(
        if text(row, "trigger_kind") == "external_process_timeout" {
          ExternalProcess
        } else {
          Timer
        },
        text(row, "spec_name"),
        text(row, "host_entity"),
        None,
        row,
      )
    }
  }
  out
}

///|
/// `rows` by declaration.
pub fn by_declaration(rows : Array[Rows]) -> Array[Work] {
  let out : Array[Work] = []
  for r in rows {
    let of_topic = match r.topic {
      Some(topic) => [topic]
      None => []
    }
    match
      out.search_by(w => {
        w.kind == r.kind && w.name == r.name && w.host == r.host
      }) {
      Some(at) => {
        let w = out[at]
        out[at] = {
          ..w,
          topics: [
            ..w.topics,
            ..of_topic.filter(topic => !w.topics.contains(topic)),
          ],
          entries: w.entries + r.count,
        }
      }
      None =>
        out.push({
          kind: r.kind,
          name: r.name,
          host: r.host,
          topics: of_topic,
          entries: r.count,
        })
    }
  }
  let place = (work : Work) => {
    let kind = match work.kind {
      Outbox => 0
      Timer => 1
      ExternalProcess => 2
    }
    (kind, work.name, work.host)
  }
  out.sort_by_key(place)
  out
}

///|
/// `refused` is what cannot be done, `model` whose declarations were looked at, and `way`
/// what can be done: only ways that are open to who is refused.
pub fn message(
  refused : String,
  model : String,
  found : Array[Work],
  way : String,
) -> String {
  "\{refused}: the database has work that is not finished, and \{model} has no declaration that would take it up: \{found.map(Work::text).join("; ")}. \{way}"
}

///|
/// Where to begin: the database need not have one application only.
pub let whose : String = "Look first whose it is: another application that keeps its data in the same database, and has a record of the same name, may be about to take it up. Then leave it, and give each a database of its own"

///|
/// The way for a setup.
pub let way_for_setup : String = "Nothing was changed. \{whose}. If it is this application's, declare again what is to take it up, or decide on each in a migration to the model the database has: `generate_migration_diff` asks for it, and the decision `UnfinishedWork` hands it over to a declaration that has taken the place, or gives it up for good. A database without a manifest gets one before that, with `create_migration_baseline`, and then no other model can set up in it"
