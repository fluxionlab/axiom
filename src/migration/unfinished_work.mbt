// What an application has asked for and is not finished when the database goes over to
// a version that has no declaration to take it up: it would wait for ever, or be given
// up after some tries, and nothing would say so.

///|
/// What a piece of unfinished work is of.
#derive(Eq, Debug)
pub(all) enum UnfinishedWorkKind {
  /// Entries of the outbox that no worker has acknowledged.
  Outbox
  /// Timers of a `ScheduledTriggerSpec` that have yet to fire.
  Timer
  /// Attempts of an external process that have no outcome, and their timeouts.
  ExternalProcess
}

///|
pub fn UnfinishedWorkKind::as_str(self : UnfinishedWorkKind) -> String {
  self.found().as_str()
}

///|
fn UnfinishedWorkKind::found(
  self : UnfinishedWorkKind,
) -> @unfinished_work.Kind {
  match self {
    Outbox => Outbox
    Timer => Timer
    ExternalProcess => ExternalProcess
  }
}

///|
fn UnfinishedWorkKind::of(kind : @unfinished_work.Kind) -> UnfinishedWorkKind {
  match kind {
    Outbox => Outbox
    Timer => Timer
    ExternalProcess => ExternalProcess
  }
}

///|
/// What is not finished of one declaration, the one with `name` on `host_record`.
/// `topics` are those of its entries in the outbox.
#derive(Eq, Debug)
pub(all) struct UnfinishedWork {
  kind : UnfinishedWorkKind
  name : String
  host_record : String
  topics : Array[String]
  entries : Int64
}

///|
fn UnfinishedWork::of(work : @unfinished_work.Work) -> UnfinishedWork {
  {
    kind: UnfinishedWorkKind::of(work.kind),
    name: work.name,
    host_record: work.host,
    topics: work.topics.copy(),
    entries: work.entries,
  }
}

///|
/// What becomes of work the next version has no declaration for.
#derive(Eq, Debug)
pub(all) enum UnfinishedWorkDecision {
  /// It is given up: entries of the outbox become dead letters and timers are
  /// cancelled. No row is deleted.
  Discard
  /// The declaration `to` of the next version, of the same kind and on the same
  /// record, takes it up as its own.
  HandOver(to~ : String)
}

///|
/// What a migration has done with unfinished work: `entries` is how many were
/// discarded or handed over.
#derive(Eq, Debug)
pub(all) struct SettledUnfinishedWork {
  kind : UnfinishedWorkKind
  name : String
  host_record : String
  decision : UnfinishedWorkDecision
  entries : Int64
}

///|
fn unfinished_work_key(
  kind : UnfinishedWorkKind,
  name : String,
  host_record : String,
) -> String {
  "unfinished-work:\{kind.as_str()}:\{name}:\{host_record}"
}

///|
fn unfinished_work_error(
  refused : String,
  model : String,
  found : Array[@unfinished_work.Work],
  way : String,
) -> MigrationError {
  UnfinishedWork(
    found=found.map(UnfinishedWork::of),
    message=@unfinished_work.message(refused, model, found, way),
  )
}

///|
/// The version before is shut out once a migration has changed what it reads, and says so itself.
let way_for_migration : String = "Nothing of it was changed. \{@unfinished_work.whose}. If it is this application's, the version there is can finish it first, unless its `setup` refuses because a migration that has begun has changed what it reads. Or generate the diff again and decide on each with `UnfinishedWork`: hand it over to a declaration that has taken the place, or give it up for good"

///|
fn declared_by(
  model : MigrationManifest,
  hosts~ : Array[MigrationManifest] = [model],
) -> @unfinished_work.Declared {
  {
    hosts: hosts.fold(init=[], (names, m) => {
      names
      ..append(m.entities.map(e => e.name))
      ..append(m.relations.map(r => r.name))
    }),
    topics: model.outboxes.map(o => o.topic),
    timers: model.scheduled_triggers.map(t => (t.name, t.host_entity)),
    processes: model.external_processes.map(p => {
      (p.name, p.host_entity, p.outbox_topic)
    }),
  }
}

///|
/// `next` without what has the name of a declaration of `previous` and does not take up
/// its rows: which attempt or which date a row is of is in a property of the host, and
/// another property has another number.
fn MigrationManifest::taking_up(
  next : MigrationManifest,
  previous : MigrationManifest,
) -> MigrationManifest {
  {
    ..next,
    scheduled_triggers: next.scheduled_triggers.filter(t => {
      previous.scheduled_triggers
      .iter()
      .all(p => {
        p.name != t.name ||
        p.host_entity != t.host_entity ||
        p.fence_property == t.fence_property
      })
    }),
    external_processes: next.external_processes.filter(t => {
      previous.external_processes
      .iter()
      .all(p => {
        p.name != t.name || p.host_entity != t.host_entity || p.goes_on_as(t)
      })
    }),
  }
}

///|
/// Whether the attempts of `self` are attempts of `next`, by what their hosts say.
fn ExternalProcessManifest::goes_on_as(
  self : ExternalProcessManifest,
  next : ExternalProcessManifest,
) -> Bool {
  self.attempt_fence_property == next.attempt_fence_property &&
  self.state_property == next.state_property
}

///|
/// The declarations of `previous` that `next`, as `taking_up` gives it, does not have.
fn retired_declarations(
  previous : MigrationManifest,
  next : MigrationManifest,
) -> Array[(UnfinishedWorkKind, String, String)] {
  let out : Array[(UnfinishedWorkKind, String, String)] = []
  let declared = declared_by(next)
  let add = (kind : UnfinishedWorkKind, name, host, topic) => {
    if !declared.has(kind.found(), name, host, topic) {
      out.push((kind, name, host))
    }
  }
  for o in previous.outboxes {
    add(Outbox, o.name, o.source_record, Some(o.topic))
  }
  for t in previous.scheduled_triggers {
    add(Timer, t.name, t.host_entity, None)
  }
  for p in previous.external_processes {
    add(ExternalProcess, p.name, p.host_entity, Some(p.outbox_topic))
  }
  out
}

///|
/// What is not finished in the database and `next` does not take up.
async fn find_unfinished_work(
  dialect : @driver.Dialect,
  query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow] raise @driver.DriverError,
  previous : MigrationManifest,
  next : MigrationManifest,
) -> Array[@unfinished_work.Work] raise MigrationError {
  let next = declared_by(next.taking_up(previous), hosts=[previous, next])
  let rows = @unfinished_work.rows_not_declared(dialect, query, next) catch {
    err => raise MigrationError::Driver(err)
  }
  for p in previous.external_processes {
    if next.has(ExternalProcess, p.name, p.host_entity, None) {
      continue
    }
    let count = count_open_attempts(dialect, query, previous, p) catch {
      err => raise MigrationError::Driver(err)
    }
    if count > 0L {
      rows.push({
        kind: ExternalProcess,
        name: p.name,
        host: p.host_entity,
        topic: None,
        count,
      })
    }
  }
  @unfinished_work.by_declaration(rows)
}

///|
/// How many hosts of `process` have an attempt a worker has taken and not yet told the
/// outcome of. Of these no row waits: the entry of the outbox is acknowledged, or the
/// marker of the settlement says that the attempt has started.
async fn count_open_attempts(
  d : @driver.Dialect,
  query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow] raise @driver.DriverError,
  previous : MigrationManifest,
  process : ExternalProcessManifest,
) -> Int64 raise @driver.DriverError {
  let column_of = property => {
    previous.storage.records
    .iter()
    .find_first(r => r.record_name == process.host_entity)
    .bind(r => r.attributes.iter().find_first(a => a.name == property))
  }
  guard column_of(process.attempt_fence_property) is Some(fence) else {
    return 0L
  }
  let outbox = @unfinished_work.outbox_table_name
  let markers = @storage.real_dictionary_table_name
  guard @unfinished_run.count_there(d, query, [
      outbox,
      markers,
      fence.table_name,
    ]) ==
    3 else {
    return 0L
  }
  let q = name => d.quote_identifier(name)
  let host_id = "CAST(h.\"id\" AS TEXT)"
  let attempt = "CAST(h.\{q(fence.column_name)} AS TEXT)"
  let marker = "COALESCE(m.\"value_text\", '')"
  let params : Array[@driver.SqlValue] = [
    Text(@storage.external_process_settlement_prefix + process.name + ":"),
  ]
  let sql = StringBuilder()
  sql.write_string(
    "SELECT COUNT(*) AS \"n\" FROM \{q(fence.table_name)} h LEFT JOIN \{q(markers)} m ON m.\"key\" = CAST(\{d.placeholder(1)} AS TEXT) || \{host_id} WHERE h.\{q(fence.column_name)} > 0",
  )
  let settled = ["completed", "failed", "cancelled", "expired"]
    .map(how => "\{attempt} || ':\{how}'")
    .join(", ")
  sql.write_string(" AND \{marker} NOT IN (\{settled})")
  // Of a host that has left the states of the attempt no outcome is taken any more.
  if process.state_property is Some(property) &&
    column_of(property) is Some(state) &&
    process.spec_json is Object({ "trigger_state": String(waits), .. }) {
    params.push(Text(waits))
    let state = "h.\{q(state.column_name)}"
    sql.write_string(
      " AND (\{state} = \{d.placeholder(params.length())} OR \{marker} = \{attempt} || ':started:' || \{state})",
    )
  }
  params.push(Text(@unfinished_work.external_process_prefix + process.name))
  let by_process = d.placeholder(params.length())
  params.push(Text(process.host_entity))
  let on_host = d.placeholder(params.length())
  let last = "(SELECT o.\"status\" FROM \{q(outbox)} o WHERE o.\"spec_name\" = \{by_process} AND o.\"source_record\" = \{on_host} AND o.\"record_id\" = \{host_id} ORDER BY o.\"id\" DESC LIMIT 1)"
  // An acknowledged entry can have been cleaned away. That there was one, the state of
  // the host says, if there is any.
  let taken = if process.state_property is Some(_) {
    "COALESCE(\{last}, 'acked')"
  } else {
    last
  }
  sql.write_string(
    " AND (\{marker} = \{attempt} || ':started' OR \{marker} LIKE \{attempt} || ':started:%' OR \{taken} = 'acked')",
  )
  match query(sql.to_string(), params) {
    [row, ..] =>
      match row.get("n") {
        Some(Int(n)) => n
        _ => 0L
      }
    [] => 0L
  }
}

///|
/// What an operator has to decide on before the database goes over to `next`.
async fn require_unfinished_work_decisions(
  driver : &@driver.DatabaseDriver,
  previous : MigrationManifest,
  next : MigrationManifest,
) -> Array[MigrationDecisionRequirement] raise MigrationError {
  find_unfinished_work(
    driver.dialect(),
    (sql, params) => driver.query(sql, params),
    previous,
    next,
  ).map(work => {
    MigrationDecisionRequirement::UnfinishedWork(
      kind=UnfinishedWorkKind::of(work.kind),
      name=work.name,
      host_record=work.host,
      topics=work.topics,
      entries=work.entries,
      reason="not finished: \{work.text()}. The next version has no declaration that would take it up. \{@unfinished_work.whose}. The version there is can finish it first, as long as its `setup` takes the database; or hand it over to the declaration that takes its place, or give it up for good",
    )
  })
}

///|
/// Raises `UnfinishedWork` for what `requirements` ask for and `approved_diff` does not
/// decide on.
fn require_unfinished_work_decided(
  requirements : Array[MigrationDecisionRequirement],
  decided : Map[String, Bool],
) -> Unit raise MigrationError {
  let left : Array[@unfinished_work.Work] = []
  for requirement in requirements {
    if requirement
      is UnfinishedWork(kind~, name~, host_record~, topics~, entries~, ..) &&
      !decided.contains(unfinished_work_key(kind, name, host_record)) {
      left.push({
        kind: kind.found(),
        name,
        host: host_record,
        topics,
        entries,
      })
    }
  }
  if !left.is_empty() {
    raise unfinished_work_error(
      "Cannot migrate", "the next version", left, way_for_migration,
    )
  }
}

///|
/// Checks a decision on unfinished work. It may be on a declaration of which nothing
/// waits any more: `required` says whether something does.
fn validate_unfinished_work_decision(
  kind : UnfinishedWorkKind,
  name : String,
  host_record : String,
  decision : UnfinishedWorkDecision,
  previous : MigrationManifest,
  next : MigrationManifest,
  required~ : Bool,
) -> Unit raise MigrationError {
  let whose = "The decision on the unfinished work of the \{kind.as_str()} '\{name}' on '\{host_record}'"
  if !required &&
    !retired_declarations(previous, next.taking_up(previous)).contains(
      (kind, name, host_record),
    ) {
    raise MigrationError::InvalidApprovedDiff(
      message="\{whose} matches no required review item: the next version takes it up",
    )
  }
  guard decision is HandOver(to~) else { return }
  let cannot = why => {
    MigrationError::InvalidApprovedDiff(
      message="\{whose} hands it over to '\{to}', and \{why}",
    )
  }
  let none = "the next version declares no \{kind.as_str()} of this name on '\{host_record}'"
  match kind {
    Outbox =>
      if !next.outboxes
        .iter()
        .any(o => o.name == to && o.source_record == host_record) {
        raise cannot(none)
      }
    Timer => {
      let of_name = (model : MigrationManifest, name) => {
        model.scheduled_triggers
        .iter()
        .find_first(t => t.name == name && t.host_entity == host_record)
      }
      guard of_name(next, to) is Some(target) else { raise cannot(none) }
      if of_name(previous, name) is Some(source) &&
        source.fence_property != target.fence_property {
        raise cannot(
          "that has another fence property: it would take the timers for outdated ones",
        )
      }
    }
    ExternalProcess => {
      let of_name = (model : MigrationManifest, name) => {
        model.external_processes
        .iter()
        .find_first(p => p.name == name && p.host_entity == host_record)
      }
      guard of_name(next, to) is Some(target) else { raise cannot(none) }
      if of_name(previous, name) is Some(source) && !source.goes_on_as(target) {
        raise cannot(
          "that has another state property or attempt fence property: it would not know the attempts for its own",
        )
      }
    }
  }
}

///|
/// Keeps others from adding to the work until the transaction ends, where the migration
/// goes by what there is of it. To be the first statement: one that is stricter than
/// `ReadCommitted` sees what was committed before its first query, and this is none.
async fn lock_unfinished_work_in_tx(
  tx : &@driver.TransactionConn,
  catalog : DatabaseCatalog,
  previous : MigrationManifest,
  next : MigrationManifest,
  approved_diff : MigrationDiff,
) -> Unit raise @driver.DriverError {
  // A transaction of SQLite that writes is alone from its beginning.
  guard tx.dialect() is Postgres else { return }
  if retired_declarations(previous, next.taking_up(previous)).is_empty() &&
    !approved_diff.decisions.iter().any(d => d is UnfinishedWork(..)) {
    return
  }
  let tables = [
    @unfinished_work.outbox_table_name, @unfinished_work.scheduled_trigger_table_name,
  ].filter(name => catalog.tables.contains(name))
  if !tables.is_empty() {
    let _ = tx.execute(
      "LOCK TABLE \{tables.map(name => "\"\{name}\"").join(", ")} IN SHARE ROW EXCLUSIVE MODE",
      [],
    )
  }
}

///|
/// Does with the unfinished work what `approved_diff` says, in the transaction that
/// switches the manifest, and writes down how much it was. Work that has come since the
/// diff was approved and that it does not decide on fails the transaction.
///
/// Before anything else in it: what it goes by is in columns the migration may change.
async fn settle_unfinished_work_in_tx(
  tx : &@driver.TransactionConn,
  run_id : String,
  previous : MigrationManifest,
  next : MigrationManifest,
  approved_diff : MigrationDiff,
  now_ms : Int64,
) -> Array[SettledUnfinishedWork] raise MigrationError {
  let d = tx.dialect()
  let query = (sql, params) => tx.query(sql, params)
  let found = find_unfinished_work(d, query, previous, next)
  let decided = approved_diff.decisions.filter_map(decision => {
    match decision {
      UnfinishedWork(kind~, name~, host_record~, decision~, ..) =>
        Some((kind, name, host_record, decision))
      _ => None
    }
  })
  let left = found.filter(work => {
    !decided
    .iter()
    .any(by => {
      by.0.found() == work.kind && by.1 == work.name && by.2 == work.host
    })
  })
  if !left.is_empty() {
    raise unfinished_work_error(
      "Cannot migrate", "the next version", left, way_for_migration,
    )
  }
  if decided.is_empty() {
    return []
  }
  let rows = @unfinished_work.rows_not_declared(
    d,
    query,
    declared_by(next.taking_up(previous), hosts=[previous, next]),
    all=true,
  ) catch {
    err => raise MigrationError::Driver(err)
  }
  let out : Array[SettledUnfinishedWork] = []
  for by in decided {
    let (kind, name, host_record, decision) = by
    let its_rows = rows.filter(r => {
      r.kind == kind.found() && r.name == name && r.host == host_record
    })
    match decision {
      Discard => discard_work_in_tx(tx, its_rows, run_id, now_ms)
      HandOver(to~) =>
        hand_over_work_in_tx(tx, kind, name, host_record, its_rows, to, next)
    }
    let entries = found
      .iter()
      .find_first(work => {
        work.kind == kind.found() &&
        work.name == name &&
        work.host == host_record
      })
      .map(work => work.entries)
      .unwrap_or(0L)
    let how = match decision {
      Discard => "discarded"
      HandOver(to~) => "handed-over-to:\{to}"
    }
    mark_migration_op_complete_in_tx(
      tx,
      run_id,
      "\{unfinished_work_key(kind, name, host_record)}:\{how}:\{entries}",
      now_ms,
    )
    out.push({ kind, name, host_record, decision, entries, })
  }
  out
}

///|
async fn execute_on_work(
  tx : &@driver.TransactionConn,
  sql : String,
  params : Array[@driver.SqlValue],
) -> Unit raise MigrationError {
  let _ = tx.execute(sql, params) catch {
    err => raise MigrationError::Driver(err)
  }
}

///|
/// Gives up those of `rows` that wait or are leased.
async fn discard_work_in_tx(
  tx : &@driver.TransactionConn,
  rows : Array[@unfinished_work.Rows],
  run_id : String,
  now_ms : Int64,
) -> Unit raise MigrationError {
  let d = tx.dialect()
  for r in rows {
    let (table, host, status, extra) = if r.topic is Some(_) {
      (
        @unfinished_work.outbox_table_name,
        "source_record",
        "dead_letter",
        " AND \"topic\" = \{d.placeholder(5)} AND \"mutation_kind\" \{if r.kind is ExternalProcess { "=" } else { "<>" }} 'external_process_dispatch'",
      )
    } else {
      (
        @unfinished_work.scheduled_trigger_table_name,
        "host_entity",
        "cancelled",
        " AND \"trigger_kind\" = '\{timer_kind(r.kind)}'",
      )
    }
    let params : Array[@driver.SqlValue] = [
      Text("discarded by the migration '\{run_id}'"),
      Int(now_ms),
      Text(spec_name_of_rows(r)),
      Text(r.host),
    ]
    if r.topic is Some(topic) {
      params.push(Text(topic))
    }
    execute_on_work(
      tx,
      "UPDATE \"\{table}\" SET \"status\" = '\{status}', \"lease_owner\" = NULL, \"lease_expires_at_ms\" = NULL, \"last_error\" = \{d.placeholder(1)}, \"updated_at_ms\" = \{d.placeholder(2)} WHERE \"spec_name\" = \{d.placeholder(3)} AND \"\{host}\" = \{d.placeholder(4)}\{extra} AND \"status\" IN ('pending', 'leased')",
      params,
    )
  }
}

///|
fn timer_kind(kind : @unfinished_work.Kind) -> String {
  let kind : @async_computations.ScheduledTriggerKind = if kind
    is ExternalProcess {
    ExternalProcessTimeout
  } else {
    Spec
  }
  kind.to_db_string()
}

///|
/// The name as `rows` have it.
fn spec_name_of_rows(rows : @unfinished_work.Rows) -> String {
  if rows.kind is ExternalProcess && rows.topic is Some(_) {
    @unfinished_work.external_process_prefix + rows.name
  } else {
    rows.name
  }
}

///|
/// Gives all rows of a declaration, also those that are done with, to the declaration
/// `to`: a timer goes by its key, and the outcome of an attempt by a marker, and both
/// have the name in them.
async fn hand_over_work_in_tx(
  tx : &@driver.TransactionConn,
  kind : UnfinishedWorkKind,
  name : String,
  host_record : String,
  rows : Array[@unfinished_work.Rows],
  to : String,
  next : MigrationManifest,
) -> Unit raise MigrationError {
  let d = tx.dialect()
  let topic = match kind {
    Outbox =>
      next.outboxes
      .iter()
      .find_first(o => o.name == to && o.source_record == host_record)
      .map(o => o.topic)
    ExternalProcess =>
      next.external_processes
      .iter()
      .find_first(p => p.name == to && p.host_entity == host_record)
      .map(p => p.outbox_topic)
    Timer => None
  }
  for r in rows {
    let renamed = spec_name_of_rows({ ..r, name: to, })
    if r.topic is Some(from_topic) && topic is Some(topic) {
      if r.kind is ExternalProcess && to != name {
        rename_in_payloads_in_tx(
          tx,
          @unfinished_work.outbox_table_name,
          "\"spec_name\" = \{d.placeholder(1)} AND \"source_record\" = \{d.placeholder(2)} AND \"topic\" = \{d.placeholder(3)}",
          [Text(spec_name_of_rows(r)), Text(r.host), Text(from_topic)],
          to,
        )
      }
      execute_on_work(
        tx,
        "UPDATE \"\{@unfinished_work.outbox_table_name}\" SET \"spec_name\" = \{d.placeholder(1)}, \"topic\" = \{d.placeholder(2)} WHERE \"spec_name\" = \{d.placeholder(3)} AND \"source_record\" = \{d.placeholder(4)} AND \"topic\" = \{d.placeholder(5)} AND \"mutation_kind\" \{if r.kind is ExternalProcess { "=" } else { "<>" }} 'external_process_dispatch'",
        [
          Text(renamed),
          Text(topic),
          Text(spec_name_of_rows(r)),
          Text(r.host),
          Text(from_topic),
        ],
      )
    } else if r.topic is None && to != name {
      let table = @unfinished_work.scheduled_trigger_table_name
      let its = "\"spec_name\" = \{d.placeholder(1)} AND \"host_entity\" = \{d.placeholder(2)} AND \"trigger_kind\" = '\{timer_kind(r.kind)}'"
      let params : Array[@driver.SqlValue] = [Text(r.name), Text(r.host)]
      if r.kind is ExternalProcess {
        rename_in_payloads_in_tx(tx, table, its, params, to)
      }
      let begins = if r.kind is ExternalProcess { "extproc:" } else { "spec:" }
      rename_keys_in_tx(
        tx,
        table,
        "trigger_key",
        begins + name + ":",
        begins + to + ":",
        its=(of, first) => {
          " AND \{of}\"spec_name\" = \{d.placeholder(first)} AND \{of}\"host_entity\" = \{d.placeholder(first + 1)} AND \{of}\"trigger_kind\" = '\{timer_kind(r.kind)}'"
        },
        its_params=params,
      )
      execute_on_work(
        tx,
        "UPDATE \"\{table}\" SET \"spec_name\" = \{d.placeholder(1)} WHERE \"spec_name\" = \{d.placeholder(2)} AND \"host_entity\" = \{d.placeholder(3)} AND \"trigger_kind\" = '\{timer_kind(r.kind)}'",
        [Text(to), ..params],
      )
    }
  }
  if kind is ExternalProcess &&
    to != name &&
    next.table_of(host_record) is Some(hosts) {
    let from = @storage.external_process_settlement_prefix + name + ":"
    // A marker does not say on which entity the process is. Those of another application's
    // process of this name are of records that are not here.
    rename_keys_in_tx(
      tx,
      @storage.real_dictionary_table_name,
      "key",
      from,
      @storage.external_process_settlement_prefix + to + ":",
      its=(of, _) => {
        " AND substr(\{of}\"key\", \{from.char_length() + 1}) IN (SELECT CAST(h.\"id\" AS TEXT) FROM \{d.quote_identifier(hosts)} h)"
      },
    )
  }
}

///|
/// Gives every key in `column` that begins with `from` the beginning `to`, of the rows for
/// which `its` holds: a condition on the table under a prefix, with its first placeholder.
async fn rename_keys_in_tx(
  tx : &@driver.TransactionConn,
  table : String,
  column : String,
  from : String,
  to : String,
  its~ : (String, Int32) -> String = (_, _) => "",
  its_params~ : Array[@driver.SqlValue] = [],
) -> Unit raise MigrationError {
  let d = tx.dialect()
  let begins = (key, n) => {
    match d {
      Postgres => "starts_with(\{key}, \{d.placeholder(n)})"
      Sqlite => "instr(\{key}, \{d.placeholder(n)}) = 1"
    }
  }
  let renamed = key => {
    "CAST(\{d.placeholder(1)} AS TEXT) || substr(\{key}, \{from.char_length() + 1})"
  }
  let params : Array[@driver.SqlValue] = [Text(to), Text(from), ..its_params]
  let taken = tx.query(
    "SELECT o.\"\{column}\" FROM \"\{table}\" o JOIN \"\{table}\" t ON t.\"\{column}\" = \{renamed("o.\"\{column}\"")} WHERE \{begins("o.\"\{column}\"", 2)}\{its("o.", 3)} LIMIT 1",
    params,
  ) catch {
    err => raise MigrationError::Driver(err)
  }
  if taken is [row, ..] {
    let key = row.get_at(0).bind(@driver.SqlValue::as_text).unwrap_or("")
    raise MigrationError::InvalidApprovedDiff(
      message="The unfinished work cannot be handed over: the row of '\{table}' with the \{column} '\{key}' would get the \{column} of another row, which the declaration that is to take it up has already. Discard the work, or let it be finished first",
    )
  }
  execute_on_work(
    tx,
    "UPDATE \"\{table}\" SET \"\{column}\" = \{renamed("\"\{column}\"")} WHERE \{begins("\"\{column}\"", 2)}\{its("", 3)}",
    params,
  )
}

///|
/// Writes the name `to` as that of the process into the payloads of the rows: the worker
/// that takes one up tells the outcome under it.
async fn rename_in_payloads_in_tx(
  tx : &@driver.TransactionConn,
  table : String,
  its : String,
  params : Array[@driver.SqlValue],
  to : String,
) -> Unit raise MigrationError {
  let d = tx.dialect()
  let mut after = 0L
  for ;; {
    let rows = tx.query(
      "SELECT \"id\", \"payload_json\" FROM \"\{table}\" WHERE \{its} AND \"id\" > \{d.placeholder(params.length() + 1)} ORDER BY \"id\" LIMIT 500",
      [..params, Int(after)],
    ) catch {
      err => raise MigrationError::Driver(err)
    }
    for row in rows {
      guard row.get("id") is Some(Int(id)) &&
        row.get("payload_json") is Some(Text(payload)) else {
        raise unreadable_work("a row of '\{table}' has no id or no payload")
      }
      after = id
      let object = @text.parse_json(payload) catch { _ => Json::null() }
      guard object is Object(fields) else {
        raise unreadable_work(
          "the payload of the row \{id} of '\{table}' is no JSON object",
        )
      }
      fields["process_name"] = Json::string(to)
      execute_on_work(
        tx,
        "UPDATE \"\{table}\" SET \"payload_json\" = \{d.placeholder(1)} WHERE \"id\" = \{d.placeholder(2)}",
        [Text(@text.json_text(object)), Int(id)],
      )
    }
    if rows.length() < 500 {
      break
    }
  }
}

///|
fn unreadable_work(message : String) -> MigrationError {
  MigrationError::Runtime(
    @runtime.RuntimeError::ComputationFailed(
      computation="unfinished_work",
      message~,
    ),
  )
}

///|
/// Raises `UnfinishedWork` where the database has work that `model`, the one of its
/// manifest, has no declaration for. A version whose model is another one but is
/// accepted goes by the manifest as well: the work of what it lacks is that of others. So is
/// work on a host the manifest does not have.
async fn refuse_unfinished_work(
  driver : &@driver.DatabaseDriver,
  model : MigrationManifest,
) -> Unit raise MigrationError {
  let found = @unfinished_work.by_declaration(
    @unfinished_work.rows_not_declared(
      driver.dialect(),
      (sql, params) => driver.query(sql, params),
      declared_by(model),
    ),
  ) catch {
    err => raise MigrationError::Driver(err)
  }
  if !found.is_empty() {
    raise unfinished_work_error(
      "Cannot set up", "its model", found, @unfinished_work.way_for_setup,
    )
  }
}
