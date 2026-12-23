// A write method of a computation context does the whole of its write and records its events, or
// leaves nothing of it. The computation may handle the error, or end the waiting for it, and go
// on: whichever of its statements the write stopped at, the database and the recorded events are
// then those of a computation that never made it.
//
// Every write method, stopped at each of its statements in turn, on SQLite and on PostgreSQL.

///|
/// How the statement a write is stopped at ends.
priv enum CwwHow {
  /// The database does not run it and says so.
  Refused
  /// The database has run it, and what comes back is an error.
  FailsAfter
  /// The database has run it, and the waiting for its answer is cancelled.
  Cancelled
}

///|
fn CwwHow::text(self : CwwHow) -> String {
  match self {
    Refused => "refused"
    FailsAfter => "failed after it ran"
    Cancelled => "cancelled after it ran"
  }
}

///|
/// Stops at statement `at`, counted from 1 since it was set; 0 is never.
priv struct CwwStop {
  mut at : Int32
  mut seen : Int32
  mut how : CwwHow
  /// The rollback to a savepoint fails.
  mut no_undo : Bool
  /// Given one by the statement that is to be cancelled.
  waiting : @async.Semaphore
}

///|
fn CwwStop::new() -> CwwStop {
  {
    at: 0,
    seen: 0,
    how: Refused,
    no_undo: false,
    waiting: @async.Semaphore(1, initial_value=0),
  }
}

///|
fn CwwStop::set(self : CwwStop, at : Int32, how : CwwHow) -> Unit {
  self.at = at
  self.seen = 0
  self.how = how
}

///|
priv struct CwwTx {
  inner : &@driver.TransactionConn
  stop : CwwStop
}

///|
async fn[T] CwwTx::run(
  self : CwwTx,
  statement : async () -> T raise @driver.DriverError,
) -> T raise @driver.DriverError {
  let failure = @driver.DriverError::QueryFailed(
    sqlstate=None,
    message="stopped",
  )
  self.stop.seen += 1
  if self.stop.seen != self.stop.at {
    return statement()
  }
  if self.stop.how is Refused {
    raise failure
  }
  let result = statement()
  match self.stop.how {
    Cancelled => {
      self.stop.waiting.release()
      let never = @async.Semaphore(1, initial_value=0)
      never.acquire()
      result
    }
    _ => raise failure
  }
}

///|
impl @driver.TransactionConn for CwwTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for CwwTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for CwwTx with fn query(self, sql, params) {
  self.run(() => self.inner.query(sql, params))
}

///|
impl @driver.TransactionConn for CwwTx with fn execute(self, sql, params) {
  self.run(() => self.inner.execute(sql, params))
}

///|
impl @driver.TransactionConn for CwwTx with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for CwwTx with fn release_savepoint(self, name) {
  self.inner.release_savepoint(name)
}

///|
impl @driver.TransactionConn for CwwTx with fn rollback_to_savepoint(self, name) {
  if self.stop.no_undo {
    raise @driver.DriverError::QueryFailed(sqlstate=None, message="no way back")
  }
  self.inner.rollback_to_savepoint(name)
}

///|
/// Runs `body` until it ends or waits at a statement that is to be cancelled, and cancels it then.
async fn CwwStop::until_waiting(
  self : CwwStop,
  body : async () -> Unit,
) -> Unit {
  @async.with_task_group(group => {
    group.spawn_bg(no_wait=true, async fn() {
      self.waiting.acquire()
      group.return_immediately()
    })
    group.spawn_bg(async fn() {
      body()
      group.return_immediately()
    })
  })
}

///|
/// Keeps the timers it is asked for in a table of its own, in two statements.
priv struct CwwTimers {
  table : String
}

///|
impl RuntimeHook for CwwTimers with fn on_setup(_self, _storage, _driver) {
  ()
}

///|
impl RuntimeHook for CwwTimers with fn before_commit(_self, _tx, _events) {
  ()
}

///|
impl RuntimeHook for CwwTimers with fn after_commit(_self, _op, _events) {
  ()
}

///|
impl RuntimeHook for CwwTimers with fn on_async_scheduled(
  _self,
  _ctx,
  _id,
  _target,
  _host_id,
  _payload,
) {
  ()
}

///|
impl RuntimeHook for CwwTimers with fn on_schedule_timer(
  self,
  tx,
  _ctx,
  request,
) {
  for part in ["key", "due"] {
    let _ = tx.execute(
      "INSERT INTO \"\{self.table}\" (\"id\") VALUES ('\{part} \{request.record_id}')",
      [],
    ) catch {
      err => raise RuntimeError::Driver(err)
    }
  }
}

///|
/// A write method, called for a computation on `target`; for a hook, where there is none.
priv struct CwwCase {
  name : String
  target : ComputationTarget?
  write : async (ComputationContext, Array[@storage.RecordMutationEvent]) -> Unit raise RuntimeError
}

///|
fn cww_text(s : String) -> @driver.SqlValue {
  @driver.SqlValue::Text(s)
}

///|
/// All of them, as `pkg.generated.mbti` lists them; some are called in more than one way.
fn cww_cases(link_id : String) -> Array[CwwCase] {
  let of_out = Some(ComputationTarget::Entity("Out"))
  let of_peers = Some(ComputationTarget::Relation("OutPeer"))
  let of_linked = Some(ComputationTarget::Relation("OutLinked"))
  let of_own = Some(ComputationTarget::Global("own"))
  let tagged = Some(
    ComputationTarget::Property(entity="Out", property="tagged"),
  )
  let rank = Some(
    ComputationTarget::Property(entity="OutPeer", property="rank"),
  )
  let doc = Some(
    ComputationTarget::Properties(record="Doc", properties=["a", "b"]),
  )
  let total = Some(ComputationTarget::Property(entity="Host", property="total"))
  let state = @storage.InternalStateSlot::Application(name="kept")
  let fresh = @storage.InternalStateSlot::Application(name="fresh")
  let one = @driver.SqlValue::Int(1L)
  let cap = @kernel.Cap::mint()
  let all = @storage.MatchExp::All
  [
    {
      name: "create_owned_entity",
      target: of_out,
      write: async fn(ctx, out) raise RuntimeError {
        ignore(ctx.create_owned_entity("Out", wa_fields(["code", "note"]), out))
      },
    },
    {
      name: "update_owned_entity",
      target: of_out,
      write: async fn(ctx, out) raise RuntimeError {
        ignore(ctx.update_owned_entity("Out", all, wa_fields(["note"]), out))
      },
    },
    {
      name: "update_owned_entity, a sequence number among the values",
      target: of_out,
      write: async fn(ctx, out) raise RuntimeError {
        let row = @storage.MatchExp::Eq("id", cww_text("o1"))
        let patch = wa_fields(["note", "serial"])
        ignore(ctx.update_owned_entity("Out", row, patch, out))
      },
    },
    {
      name: "upsert_owned_entity_by_key, a new row",
      target: of_out,
      write: async fn(ctx, out) raise RuntimeError {
        let fields = wa_fields(["code", "note", "serial"])
        ignore(ctx.upsert_owned_entity_by_key("Out", ["code"], fields, out))
      },
    },
    {
      name: "upsert_owned_entity_by_key, a row that exists",
      target: of_out,
      write: async fn(ctx, out) raise RuntimeError {
        let fields = Map([("code", cww_text("o1")), ("note", cww_text("new"))])
        ignore(ctx.upsert_owned_entity_by_key("Out", ["code"], fields, out))
      },
    },
    {
      name: "delete_owned_entity",
      target: of_out,
      write: async fn(ctx, out) raise RuntimeError {
        ignore(ctx.delete_owned_entity("Out", all, out))
      },
    },
    {
      name: "create_owned_relation, in a table of its own",
      target: of_peers,
      write: async fn(ctx, out) raise RuntimeError {
        let properties = wa_fields(["weight"])
        ignore(
          ctx.create_owned_relation("OutPeer", "o2", "p2", out, properties~),
        )
      },
    },
    {
      name: "create_owned_relation, in a column",
      target: of_linked,
      write: async fn(ctx, out) raise RuntimeError {
        ignore(ctx.create_owned_relation("OutLinked", "o2", "p2", out))
      },
    },
    {
      name: "update_owned_relation_by_id",
      target: of_peers,
      write: async fn(ctx, out) raise RuntimeError {
        let patch = wa_fields(["weight"])
        ignore(ctx.update_owned_relation_by_id("OutPeer", link_id, patch, out))
      },
    },
    {
      name: "delete_owned_relation, in a table of its own",
      target: of_peers,
      write: async fn(ctx, out) raise RuntimeError {
        ignore(ctx.delete_owned_relation("OutPeer", "o1", "p1", out))
      },
    },
    {
      name: "delete_owned_relation, in a column",
      target: of_linked,
      write: async fn(ctx, out) raise RuntimeError {
        ignore(ctx.delete_owned_relation("OutLinked", "o1", "p1", out))
      },
    },
    {
      name: "ensure_group_host_by_key",
      target: total,
      write: async fn(ctx, _out) raise RuntimeError {
        let fields = wa_fields(["code"])
        ignore(ctx.ensure_group_host_by_key(cap, "Host", ["code"], fields))
      },
    },
    {
      name: "update_owned_property, of an entity",
      target: tagged,
      write: async fn(ctx, out) raise RuntimeError {
        ctx.update_owned_property("Out", "o1", "tagged", cww_text("new"), out)
      },
    },
    {
      name: "update_owned_property, of a relation",
      target: rank,
      write: async fn(ctx, out) raise RuntimeError {
        ctx.update_owned_property("OutPeer", link_id, "rank", one, out)
      },
    },
    {
      name: "atomic_delta_owned",
      target: doc,
      write: async fn(ctx, out) raise RuntimeError {
        ignore(ctx.atomic_delta_owned("Doc", "d1", wa_fields(["a", "b"]), out))
      },
    },
    {
      name: "compare_and_set_owned",
      target: doc,
      write: async fn(ctx, out) raise RuntimeError {
        let patch = wa_fields(["a", "b"])
        ignore(ctx.compare_and_set_owned("Doc", "d1", patch, out))
      },
    },
    {
      name: "compare_and_set_relation_owned",
      target: rank,
      write: async fn(ctx, out) raise RuntimeError {
        let patch = wa_fields(["rank"])
        ignore(
          ctx.compare_and_set_relation_owned("OutPeer", link_id, patch, out),
        )
      },
    },
    {
      name: "set_owned_global_value",
      target: of_own,
      write: (ctx, _out) => ctx.set_owned_global_value("own", one),
    },
    {
      name: "set_internal_state",
      target: of_own,
      write: (ctx, _out) => ctx.set_internal_state(cap, state, one),
    },
    {
      name: "lock_internal_state, of a piece that is not there",
      target: of_own,
      write: async fn(ctx, _out) raise RuntimeError {
        ignore(ctx.lock_internal_state(fresh))
      },
    },
    {
      name: "atomic_compare_and_set_internal_state",
      target: of_own,
      write: async fn(ctx, _out) raise RuntimeError {
        ignore(
          ctx.atomic_compare_and_set_internal_state(
            fresh,
            Null,
            one,
            default_value=Some(Null),
          ),
        )
      },
    },
    {
      name: "atomic_increment_internal_state",
      target: of_own,
      write: async fn(ctx, _out) raise RuntimeError {
        ignore(ctx.atomic_increment_internal_state(fresh, one))
      },
    },
    {
      name: "schedule_timer",
      target: tagged,
      write: (ctx, _out) => ctx.schedule_timer(host_id=Some("o1"), due_at_ms=5L),
    },
    {
      name: "advance_external_process_fence",
      target: None,
      write: async fn(ctx, out) raise RuntimeError {
        ignore(
          ctx.advance_external_process_fence(cap, "out_process", "o1", 7L, out),
        )
      },
    },
  ]
}

///|
/// The names of the tables, and the id of the only link of `OutPeer`.
async fn cww_fill(
  storage : @storage.ERStorage,
  db : &@driver.DatabaseDriver,
) -> (Array[String], String) raise Error {
  storage.setup(db)
  for table in ["cww_timers_a", "cww_timers_b"] {
    ignore(db.execute("CREATE TABLE \"\{table}\" (\"id\" TEXT)", []))
  }
  let link_id = Ref("")
  @driver.with_transaction(@kernel.Cap::mint(), db, async fn(tx) {
    let rows = [
      ("Peer", "p1", "label"),
      ("Peer", "p2", "label"),
      ("Out", "o1", "code"),
      ("Out", "o2", "code"),
      ("Host", "h1", "code"),
    ]
    for row in rows {
      let fields = Map([("id", cww_text(row.1)), (row.2, cww_text(row.1))])
      if row.1 == "o1" {
        fields["serial"] = Int(5L)
      }
      ignore(insert_entity_row_in_tx(storage, tx, row.0, fields, [], 0L))
    }
    let zeros = Map([
      ("id", cww_text("d1")),
      ("a", @driver.SqlValue::Int(0L)),
      ("b", Int(0L)),
    ])
    ignore(insert_entity_row_in_tx(storage, tx, "Doc", zeros, [], 0L))
    for name in ["OutLinked", "OutPeer"] {
      let link = insert_relation_link_in_tx(
        storage,
        tx,
        name,
        "o1",
        "p1",
        Map([]),
        [],
        0L,
      )
      link_id.val = link.id().unwrap()
    }
  })
  let catalog = match db.dialect() {
    Sqlite => "SELECT \"name\" FROM \"sqlite_master\" WHERE \"type\" = 'table'"
    Postgres =>
      "SELECT \"tablename\" AS \"name\" FROM \"pg_tables\" WHERE \"schemaname\" = 'public'"
  }
  let tables = db
    .query(catalog, [])
    .map(row => row.get("name").bind(@driver.SqlValue::as_text).unwrap())
  tables.sort()
  (tables, link_id.val)
}

///|
/// Every row of every table.
async fn cww_dump(
  tx : &@driver.TransactionConn,
  tables : Array[String],
) -> String raise Error {
  let out : Array[String] = []
  for table in tables {
    let rows = tx
      .query("SELECT * FROM \"\{table}\"", [])
      .map(row => table + @debug.to_string(row.values))
    rows.sort()
    out.append(rows)
  }
  out.join("\n")
}

///|
/// What is left when a computation has made a write and handled its error, if there was one.
priv struct CwwLeft {
  failed : Bool
  rows : String
  events : String
  before : String
  /// The computation ended as one whose transaction may commit.
  ended : Bool
  /// How many statements the write ran.
  statements : Int32
}

///|
async fn cww_try(
  storage : @storage.ERStorage,
  db : &@driver.DatabaseDriver,
  tables : Array[String],
  case_ : CwwCase,
  at : Int32,
  how : CwwHow,
  no_undo~ : Bool = false,
) -> CwwLeft raise Error {
  let cap = @kernel.Cap::mint()
  let left : Ref[CwwLeft?] = Ref(None)
  @driver.with_transaction(cap, db, async fn(inner) {
    let before = cww_dump(inner, tables)
    let stop = CwwStop::new()
    let tx : CwwTx = { inner, stop, }
    let hooks : Array[&RuntimeHook] = [
      CwwTimers::{ table: "cww_timers_a", },
      CwwTimers::{ table: "cww_timers_b", },
    ]
    let created : Array[@storage.RecordMutationEvent] = []
    let ctx = match case_.target {
      Some(target) =>
        {
          ..ComputationContext::with_full_old_record_entities(
            storage~,
            tx~,
            now_ms=0L,
            hooks~,
            None,
            auto_created_host_events=Some(created),
          ),
          active_owner: Some(wa_owner(storage.schema, target)),
        }
      None =>
        ComputationContext::for_runtime_hook(storage~, tx~, now_ms=0L, hooks~)
    }
    let emitted : Array[@storage.RecordMutationEvent] = []
    let failed = Ref(true)
    let ended = Ref(true)
    ctx.lend(cap, "callback", "writer", lent => {
      stop.set(at, how)
      stop.no_undo = no_undo
      stop.until_waiting(async fn() {
        (case_.write)(lent, emitted)
        failed.val = false
      }) catch {
        _ => ()
      }
    }) catch {
      _ => ended.val = false
    }
    let statements = stop.seen
    stop.no_undo = false
    stop.set(0, Refused)
    let shown = (events : Array[@storage.RecordMutationEvent]) => {
      events
      .map(ev => {
        "\{@debug.to_string(ev.kind)} \{ev.record_name} [\{ev.changed_keys.join(",")}]"
      })
      .join("; ")
    }
    left.val = Some({
      failed: failed.val,
      rows: cww_dump(inner, tables),
      events: "recorded \{shown(ctx.take_recorded_events(cap))}, handed out \{shown(emitted)}, hosts \{shown(created)}",
      before,
      ended: ended.val,
      statements,
    })
    raise WaRollback
  }) catch {
    WaRollback => ()
    err => raise err
  }
  left.val.unwrap()
}

///|
async fn cww_on_both(
  name : String,
  body : async (String, &@driver.DatabaseDriver) -> Unit raise Error,
) -> Unit raise Error {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  body("SQLite", db)
  db.close()
  let _ : Unit = @driver.with_isolated_pg_db(name, async fn(pg) {
    body("PostgreSQL", pg)
  })
}

///|
async test "a computation's write: stopped at any of its statements it leaves nothing" {
  let wrong : Array[String] = []
  cww_on_both("cww_sweep", async fn(on, db) {
    let storage = @storage.ERStorage::new(wa_schema(), db.dialect())
    let (tables, link_id) = cww_fill(storage, db)
    for case_ in cww_cases(link_id) {
      let mut at = 0
      let mut running = true
      while running {
        at += 1
        for how in [CwwHow::Refused, FailsAfter, Cancelled] {
          let left = cww_try(storage, db, tables, case_, at, how)
          let cell = "\{on}, \{case_.name}, statement \{at} \{how.text()}: "
          if left.statements < at {
            // Nothing stopped it: it has written.
            running = false
            if at == 1 || left.failed || left.rows == left.before {
              wrong.push(cell + "writes nothing")
            }
            break
          }
          if !left.failed {
            wrong.push(cell + "reported as done")
          }
          if left.rows != left.before {
            wrong.push(cell + "rows are left")
          }
          if left.events != "recorded , handed out , hosts " {
            wrong.push(cell + "events are left: " + left.events)
          }
          if !left.ended {
            wrong.push(cell + "the computation cannot end well")
          }
        }
      }
    }
  })
  assert_eq(wrong.join("\n"), "")
}

///|
async test "a computation's write: where what was written cannot be taken back, the computation cannot end well" {
  cww_on_both("cww_no_undo", async fn(on, db) {
    let storage = @storage.ERStorage::new(wa_schema(), db.dialect())
    let (tables, link_id) = cww_fill(storage, db)
    let wrong : Array[String] = []
    for case_ in cww_cases(link_id) {
      for how in [CwwHow::FailsAfter, Cancelled] {
        let left = cww_try(storage, db, tables, case_, 1, how, no_undo=true)
        if left.ended {
          wrong.push("\{on}, \{case_.name}, \{how.text()}: ended well")
        }
      }
    }
    assert_eq(wrong.join("\n"), "")
  })
}
