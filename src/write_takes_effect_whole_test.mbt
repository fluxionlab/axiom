// A write of an action takes effect whole, with its events, or leaves nothing: also when the
// action handles its error, or ends the waiting for it, and goes on. A write that can be neither
// ends the dispatch. A failed write that left nothing does not: what the action does instead of it
// is committed.
//
// Every write method of `ActionWriteContext`, stopped at each of its statements in turn, by a real
// dispatch, on SQLite and on PostgreSQL. `src/runtime/computation_write_whole_wbtest.mbt` does the
// same for the write methods of a computation.

///|
fn wtw_text(s : String) -> @driver.SqlValue {
  @driver.SqlValue::Text(s)
}

///|
fn wtw_int(n : Int64) -> @driver.SqlValue {
  @driver.SqlValue::Int(n)
}

///|
/// How the statement a write is stopped at ends.
priv enum WtwHow {
  /// The database does not run it and says so.
  Refused
  /// The database has run it, and what comes back is an error.
  FailsAfter
  /// The database has run it, and the answer does not come.
  Hangs
}

///|
fn WtwHow::text(self : WtwHow) -> String {
  match self {
    Refused => "refused"
    FailsAfter => "failed after it ran"
    Hangs => "cancelled after it ran"
  }
}

///|
/// Stops at statement `at`, counted from 1 since it was set; 0 is never.
priv struct WtwStop {
  mut at : Int32
  mut seen : Int32
  mut how : WtwHow
  mut message : String
  /// What it ends with is a conflict, for which the kernel runs a dispatch again.
  mut conflict : Bool
  /// The next rollback to a savepoint fails.
  mut no_undo : Bool
  /// The next release of a savepoint is refused, the next savepoint is.
  mut no_release : Bool
  mut no_savepoint : Bool
  /// The next call that begins with this fails, though the database has done it.
  mut fails_after : String
  /// The next call that begins with this waits for `go_on`, before the database has it or after.
  mut hold : String
  mut hold_after : Bool
  go_on : @async.Semaphore
  /// The next query that contains the first of these is not run, and finds nothing.
  finds_nothing : Array[String]
  /// Given one by the statement whose answer does not come.
  waiting : @async.Semaphore
  /// The answer to the next savepoint, or to the next release of one, comes late.
  mut late_savepoint : Bool
  /// The next savepoint is slow to reach the database.
  mut slow_savepoint : Bool
  mut late_release : Bool
  /// The savepoints of the transaction that are open, the outermost first.
  open : Array[String]
  /// How deep they were at the most, and the names asked for while there was one of that name.
  mut deepest : Int32
  twice : Array[String]
}

///|
fn WtwStop::new() -> WtwStop {
  {
    at: 0,
    seen: 0,
    how: Refused,
    message: "stopped",
    conflict: false,
    no_undo: false,
    no_release: false,
    no_savepoint: false,
    fails_after: "",
    hold: "",
    hold_after: false,
    go_on: @async.Semaphore(1, initial_value=0),
    finds_nothing: [],
    waiting: @async.Semaphore(1, initial_value=0),
    late_savepoint: false,
    slow_savepoint: false,
    late_release: false,
    open: [],
    deepest: 0,
    twice: [],
  }
}

///|
fn WtwStop::set(self : WtwStop, at : Int32, how : WtwHow) -> Unit {
  self.at = at
  self.seen = 0
  self.how = how
}

///|
/// The database is about to be asked for `call`, or has done it.
async fn WtwStop::reach(
  self : WtwStop,
  call : String,
  after~ : Bool,
) -> Unit raise @driver.DriverError {
  if self.hold != "" && call.has_prefix(self.hold) && after == self.hold_after {
    self.hold = ""
    self.waiting.release()
    self.go_on.acquire()
  }
  if after && self.fails_after != "" && call.has_prefix(self.fails_after) {
    self.fails_after = ""
    raise @driver.DriverError::QueryFailed(sqlstate=None, message="no answer")
  }
}

///|
/// The waiting for the database can be cancelled before it goes on.
async fn WtwStop::answer_late(self : WtwStop) -> Unit noraise {
  self.waiting.release()
  for _ in 0..<50 {
    @async.pause()
  }
}

///|
priv struct WtwTx {
  inner : &@driver.TransactionConn
  stop : WtwStop
}

///|
async fn[T] WtwTx::run(
  self : WtwTx,
  sql : String,
  statement : async () -> T raise @driver.DriverError,
) -> T raise @driver.DriverError {
  self.stop.seen += 1
  if self.stop.seen != self.stop.at {
    self.stop.reach(sql, after=false)
    let result = statement()
    self.stop.reach(sql, after=true)
    return result
  }
  let message = self.stop.message
  let failure = if self.stop.conflict {
    @driver.DriverError::RetryableConflict(sqlstate=Some("40001"), message~)
  } else {
    @driver.DriverError::QueryFailed(sqlstate=None, message~)
  }
  if self.stop.how is Refused {
    raise failure
  }
  let result = statement()
  if self.stop.how is FailsAfter {
    raise failure
  }
  self.stop.waiting.release()
  let never = @async.Semaphore(1, initial_value=0)
  never.acquire()
  result
}

///|
impl @driver.TransactionConn for WtwTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for WtwTx with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for WtwTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for WtwTx with fn query(self, sql, params) {
  if self.stop.finds_nothing.get(0) is Some(part) && sql.contains(part) {
    ignore(self.stop.finds_nothing.remove(0))
    return []
  }
  self.run(sql, () => self.inner.query(sql, params))
}

///|
impl @driver.TransactionConn for WtwTx with fn execute(self, sql, params) {
  self.run(sql, () => self.inner.execute(sql, params))
}

///|
impl @driver.TransactionConn for WtwTx with fn savepoint(self, name) {
  if self.stop.no_savepoint {
    self.stop.no_savepoint = false
    raise @driver.DriverError::QueryFailed(
      sqlstate=None,
      message="no savepoint",
    )
  }
  self.stop.reach("SAVEPOINT", after=false)
  if self.stop.slow_savepoint {
    self.stop.slow_savepoint = false
    self.stop.answer_late()
  }
  if self.stop.open.contains(name) {
    self.stop.twice.push(name)
  }
  self.inner.savepoint(name)
  self.stop.open.push(name)
  self.stop.reach("SAVEPOINT", after=true)
  if self.stop.late_savepoint {
    self.stop.late_savepoint = false
    self.stop.answer_late()
  }
  if self.stop.open.length() > self.stop.deepest {
    self.stop.deepest = self.stop.open.length()
  }
}

///|
impl @driver.TransactionConn for WtwTx with fn release_savepoint(self, name) {
  if self.stop.no_release {
    self.stop.no_release = false
    raise @driver.DriverError::QueryFailed(
      sqlstate=None,
      message="not released",
    )
  }
  self.stop.reach("RELEASE", after=false)
  self.inner.release_savepoint(name)
  // It takes those opened after it away too.
  while self.stop.open.pop() is Some(last) && last != name {

  }
  self.stop.reach("RELEASE", after=true)
  if self.stop.late_release {
    self.stop.late_release = false
    self.stop.answer_late()
  }
}

///|
impl @driver.TransactionConn for WtwTx with fn rollback_to_savepoint(self, name) {
  if self.stop.no_undo {
    self.stop.no_undo = false
    raise @driver.DriverError::QueryFailed(sqlstate=None, message="no way back")
  }
  self.inner.rollback_to_savepoint(name)
}

///|
priv struct WtwDriver {
  inner : &@driver.DatabaseDriver
  stop : WtwStop
}

///|
impl @driver.DatabaseDriver for WtwDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for WtwDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for WtwDriver with fn query(self, sql, params) {
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for WtwDriver with fn execute(self, sql, params) {
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for WtwDriver with fn begin_transaction(
  self,
  isolation,
) {
  self.stop.open.clear()
  let tx : WtwTx = {
    inner: self.inner.begin_transaction(isolation),
    stop: self.stop,
  }
  tx
}

///|
impl @driver.DatabaseDriver for WtwDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for WtwDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for WtwDriver with fn close(self) {
  self.inner.close()
}

///|
/// What is derived counts the rows and links, and adds up a column of each. The rows of `Out` are
/// those a computation writes when there is a new `Tag`.
fn wtw_schema() -> @core.Schema raise @core.SchemaError {
  let count = fn(id : String, record : String) {
    @core.ComputationBinding::new(
      id=Some(id),
      target=@core.BindingTarget::Global(id),
      spec=@core.ComputationSpec::Count(
        @core.CountSpec::new(record_name=record),
      ),
    )
  }
  let sum = fn(id : String, record : String, column : String) {
    @core.ComputationBinding::new(
      id=Some(id),
      target=@core.BindingTarget::Global(id),
      spec=@core.ComputationSpec::Summation(
        @core.SummationSpec::new(record_name=record, value_field=column),
      ),
    )
  }
  let interaction = @core.Interaction::public(
    name="Write",
    action=@core.Action::new("Write", kind=@core.ActionKind::Create),
    persistence=@core.EventPersistence::TransactionalAudit(
      capture_result_ids=true,
      retention_ttl_ms=None,
    ),
  )
  @core.Schema::compile([
    @core.SchemaModule::new(
      "wtw",
      entities=[
        @core.Entity::new(
          "Box",
          properties=[
            @core.Property::string("name"),
            @core.Property::int("uses", nullable=true),
            // For the atomic writes, which have no events of their own.
            @core.Property::int("hits", nullable=true),
          ],
          constraints=[@core.UniqueConstraint::new("box_name", ["name"])],
        ),
        @core.Entity::new("Tag", properties=[@core.Property::string("name")]),
        @core.Entity::new("Out", properties=[@core.Property::string("name")]),
      ],
      relations=[
        @core.Relation::new(
          name=Some("Tagged"),
          source="Box",
          target="Tag",
          cardinality=@core.Cardinality::ManyToMany,
          source_property="tags",
          target_property="boxes",
          properties=[
            @core.Property::int("level", nullable=true),
            @core.Property::string(
              "pin",
              nullable=true,
              sensitivity=@core.FieldSensitivity::Secret,
            ),
          ],
        ),
        @core.Relation::new(
          name=Some("InTag"),
          source="Box",
          target="Tag",
          cardinality=@core.Cardinality::ManyToOne,
          source_property="home",
          target_property="content",
        ),
        @core.Relation::new(
          name=Some("OutTag"),
          source="Out",
          target="Tag",
          cardinality=@core.Cardinality::ManyToMany,
          source_property="tags",
          target_property="outs",
          properties=[
            @core.Property::string(
              "pin",
              nullable=true,
              sensitivity=@core.FieldSensitivity::Secret,
            ),
          ],
        ),
      ],
      dictionaries=[
        @core.RealDictionary::new("boxes", @core.ScalarType::Int),
        @core.RealDictionary::new("uses", @core.ScalarType::Float),
        @core.RealDictionary::new("tagged", @core.ScalarType::Int),
        @core.RealDictionary::new("levels", @core.ScalarType::Float),
        @core.RealDictionary::new("in_tag", @core.ScalarType::Int),
        @core.RealDictionary::new("stock", @core.ScalarType::Int),
        @core.RealDictionary::new("outs", @core.ScalarType::Int),
      ],
      computation_bindings=[
        count("boxes", "Box"),
        sum("uses", "Box", "uses"),
        count("tagged", "Tagged"),
        sum("levels", "Tagged", "level"),
        count("in_tag", "InTag"),
        count("outs", "Out"),
        @core.ComputationBinding::new(
          id=Some("writer"),
          target=@core.BindingTarget::Entity("Out"),
          spec=@core.ComputationSpec::Custom(
            @core.CustomComputationSpec::new(name="writer", event_deps=[
              @core.EventDepSpec::new(
                "tag",
                "Tag",
                mutation_type=@core.MutationEventKind::Create,
              ),
            ]),
          ),
        ),
      ],
      interactions=[interaction],
    ),
  ])
}

///|
fn wtw_box(name : String) -> Map[String, @driver.SqlValue] {
  Map([
    ("id", wtw_text(name)),
    ("name", wtw_text(name)),
    ("uses", wtw_int(1L)),
    ("hits", wtw_int(1L)),
  ])
}

///|
priv struct WtwApp {
  ctrl : @runtime.Controller
  stop : WtwStop
  mut action : async (@runtime.ActionWriteContext) -> Unit
  compute : Ref[WtwCode]
  /// What the hook does when a computation asks for a timer: this is run inside that write.
  timer : Ref[WtwCode]
}

///|
type WtwCode = async (@runtime.ComputationContext) -> Unit raise @runtime.RuntimeError

///|
priv struct WtwTimers {
  code : Ref[WtwCode]
}

///|
impl @runtime.RuntimeHook for WtwTimers with fn on_setup(_self, _storage, _db) {
  ()
}

///|
impl @runtime.RuntimeHook for WtwTimers with fn before_commit(_self, _tx, _evs) {
  ()
}

///|
impl @runtime.RuntimeHook for WtwTimers with fn after_commit(_self, _id, _evs) {
  ()
}

///|
impl @runtime.RuntimeHook for WtwTimers with fn on_async_scheduled(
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
impl @runtime.RuntimeHook for WtwTimers with fn keeps_timers(_self) {
  true
}

///|
impl @runtime.RuntimeHook for WtwTimers with fn on_schedule_timer(
  self,
  _tx,
  ctx,
  _request,
) {
  (self.code.val)(ctx)
}

///|
/// Writes a row of the computation.
async fn wtw_out(
  ctx : @runtime.ComputationContext,
  name : String,
) -> Unit raise @runtime.RuntimeError {
  let row = Map([("id", wtw_text(name)), ("name", wtw_text(name))])
  ignore(ctx.create_owned_entity("Out", row, []))
}

///|
/// `hooks` registers those that are asked for a timer; without it that is `timer` of the app alone.
/// `at_setup` is what the computation does when it is set up.
async fn WtwApp::new(
  db : &@driver.DatabaseDriver,
  hooks~ : (@runtime.Controller, WtwTimers) -> Unit raise = (ctrl, hook) => {
    ctrl.register_hook(hook)
  },
  at_setup~ : WtwCode = _ => (),
) -> WtwApp {
  let schema = wtw_schema()
  let stop = WtwStop::new()
  let compute : Ref[WtwCode] = Ref(_ => ())
  let timer : Ref[WtwCode] = Ref(_ => ())
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_custom_handlers(
    "writer",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(async fn(
        ctx,
        _host,
        _deps,
      ) raise @runtime.RuntimeError {
        at_setup(ctx)
        @runtime.ComputationOutput::Skip
      }),
      apply_event=Some(async fn(
        ctx,
        _ev,
        _host,
        _last,
      ) raise @runtime.RuntimeError {
        (compute.val)(ctx)
        @runtime.ComputationOutput::Skip
      }),
    ),
  )
  let ctrl = @runtime.Controller::new(
    schema,
    WtwDriver::{ inner: db, stop, },
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(callbacks),
    ),
  )
  let app : WtwApp = { ctrl, stop, action: _ => (), compute, timer, }
  hooks(ctrl, { code: timer, })
  ctrl.register_action("Write", async fn(write, _ctx) { (app.action)(write) })
  ctrl.setup()
  app
}

///|
/// Dispatches `Write` with `action`; what it wrote of the entities and relations of the schema.
async fn WtwApp::dispatch(
  self : WtwApp,
  action : async (@runtime.ActionWriteContext) -> Unit,
) -> String {
  self.action = action
  let result = self.ctrl.dispatch("Write", @runtime.InteractionContext::new())
  let names = result.mutations
    .map(ev => ev.record_name)
    .filter(name => ["Box", "Tag", "Tagged", "InTag"].contains(name))
  names.join(",")
}

///|
async fn WtwApp::failure(
  self : WtwApp,
  action : async (@runtime.ActionWriteContext) -> Unit,
) -> String {
  try {
    ignore(self.dispatch(action))
    "none"
  } catch {
    err => @debug.to_string(err)
  }
}

///|
/// The rows, and what is derived of them.
async fn WtwApp::state(self : WtwApp) -> String {
  let out : Array[String] = []
  let show = fn(name : String, rows : Array[@storage.Record]) {
    let shown = rows.map(r => {
      let cells = r.fields
        .to_array()
        .map(cell => "\{cell.0}=\{@debug.to_string(cell.1)}")
      cells.sort()
      cells.join(" ")
    })
    shown.sort()
    out.push("\{name}: \{shown.join("; ")}")
  }
  show("Box", self.ctrl.find_records("Box"))
  show("Tag", self.ctrl.find_records("Tag"))
  show("Tagged", self.ctrl.find_relations("Tagged"))
  show("InTag", self.ctrl.find_relations("InTag"))
  for key in ["boxes", "uses", "tagged", "levels", "in_tag", "stock"] {
    out.push("\{key}: \{self.number(key).to_string()}")
  }
  out.join("\n")
}

///|
async fn WtwApp::number(self : WtwApp, key : String) -> Double {
  match self.ctrl.get_global_value(key) {
    Some(Int(n)) => n.to_double()
    Some(Float(x)) => x
    _ => 0
  }
}

///|
/// Says what is derived and not what the rows make it.
async fn WtwApp::astray(self : WtwApp) -> String {
  let added = (rows : Array[@storage.Record], column : String) => {
    rows.fold(init=0.0, (sum, r) => {
      match r.get(column) {
        Some(Int(n)) => sum + n.to_double()
        _ => sum
      }
    })
  }
  let boxes = self.ctrl.find_records("Box")
  let tagged = self.ctrl.find_relations("Tagged")
  let of_rows = [
    ("boxes", boxes.length().to_double()),
    ("uses", added(boxes, "uses")),
    ("tagged", tagged.length().to_double()),
    ("levels", added(tagged, "level")),
    ("in_tag", self.ctrl.find_relations("InTag").length().to_double()),
  ]
  let out : Array[String] = []
  for item in of_rows {
    let derived = self.number(item.0)
    if derived != item.1 {
      out.push("\{item.0} is \{derived} and should be \{item.1}")
    }
  }
  out.join(", ")
}

///|
async fn wtw_on_both(
  name : String,
  f : async (&@driver.DatabaseDriver, String) -> Unit,
) -> Unit {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  f(db, "SQLite")
  db.close()
  @driver.with_isolated_pg_db(name, async fn(pg) { f(pg, "PostgreSQL") })
}

///|
/// Runs `body` until it ends or waits for an answer that does not come, and cancels it then.
async fn WtwStop::until_waiting(
  self : WtwStop,
  body : async () -> Unit,
) -> Unit {
  @async.with_task_group(group => {
    group.spawn_bg(no_wait=true, () => {
      self.waiting.acquire()
      group.return_immediately()
    })
    group.spawn_bg(() => {
      body()
      group.return_immediately()
    })
  })
}

///|
/// Every write method, as `pkg.generated.mbti` lists them. There are the boxes `a` and `b` with a
/// tag each, and the link that has the id given.
fn wtw_writes() -> Array[
  (String, async (@runtime.ActionWriteContext, String) -> Unit),
] {
  let all = @storage.MatchExp::All
  let hits = @storage.AtomicTarget::RecordField(
    entity="Box",
    record_id="a",
    property="hits",
  )
  let stock = @storage.AtomicTarget::GlobalKey("stock")
  [
    (
      "create_fact",
      async fn(w, _) { ignore(w.create_fact("Box", wtw_box("new"))) },
    ),
    (
      "create_facts_batch",
      async fn(w, _) {
        // More rows than one statement takes.
        let rows = Array::makei(1000, i => wtw_box("new\{i}"))
        ignore(w.create_facts_batch("Box", rows))
      },
    ),
    (
      "update_fact",
      async fn(w, _) {
        ignore(w.update_fact("Box", all, Map([("uses", wtw_int(7L))])))
      },
    ),
    ("delete_fact", async fn(w, _) { ignore(w.delete_fact("Box", all)) }),
    (
      "create_relation, in a table of its own",
      async fn(w, _) {
        let properties = Map([("level", wtw_int(4L))])
        ignore(w.create_relation("Tagged", "a", "tag b", properties~))
      },
    ),
    (
      "create_relation, in a column",
      async fn(w, _) { ignore(w.create_relation("InTag", "b", "tag b")) },
    ),
    (
      "update_relation",
      async fn(w, id) {
        ignore(w.update_relation("Tagged", id, Map([("level", wtw_int(9L))])))
      },
    ),
    (
      "delete_relation, in a table of its own",
      async fn(w, _) { ignore(w.delete_relation("Tagged", "a", "tag a")) },
    ),
    (
      "delete_relation, in a column",
      async fn(w, _) { ignore(w.delete_relation("InTag", "a", "tag a")) },
    ),
    (
      "atomic_increment, of a column",
      async fn(w, _) { ignore(w.atomic_increment(hits, wtw_int(5L))) },
    ),
    (
      "atomic_increment, of a dictionary entry",
      async fn(w, _) { ignore(w.atomic_increment(stock, wtw_int(5L))) },
    ),
    (
      "atomic_compare_and_set, of a column",
      async fn(w, _) {
        ignore(w.atomic_compare_and_set(hits, wtw_int(1L), wtw_int(8L)))
      },
    ),
    (
      "atomic_compare_and_set, of a dictionary entry",
      async fn(w, _) {
        ignore(w.atomic_compare_and_set(stock, wtw_int(3L), wtw_int(8L)))
      },
    ),
  ]
}

///|
/// The rows `wtw_writes` speaks of; returns the id of the link.
async fn WtwApp::fill(self : WtwApp) -> String {
  let link_id = Ref("")
  ignore(
    self.dispatch(async fn(w) {
      for name in ["a", "b"] {
        let tag = Map([
          ("id", wtw_text("tag " + name)),
          ("name", wtw_text(name)),
        ])
        ignore(w.create_fact("Box", wtw_box(name)))
        ignore(w.create_fact("Tag", tag))
      }
      let properties = Map([
        ("level", wtw_int(2L)),
        ("pin", wtw_text("the-pin-of-a")),
      ])
      let link = w.create_relation("Tagged", "a", "tag a", properties~)
      link_id.val = link.id().unwrap()
      ignore(w.create_relation("InTag", "a", "tag a"))
      ignore(w.atomic_increment(GlobalKey("stock"), wtw_int(3L)))
    }),
  )
  link_id.val
}

///|
async test "a write of an action: stopped at any of its statements it leaves nothing, and the dispatch commits" {
  let wrong : Array[String] = []
  for item in wtw_writes() {
    let (name, write) = item
    wtw_on_both("wtw_sweep", async fn(db, on) {
      let app = WtwApp::new(db)
      let link_id = app.fill()
      let before = app.state()
      let mut at = 0
      let mut running = true
      while running {
        at += 1
        for how in [WtwHow::Refused, FailsAfter, Hangs] {
          let written = app.dispatch(async fn(w) {
            app.stop.set(at, how)
            defer app.stop.set(0, Refused)
            app.stop.until_waiting(() => write(w, link_id)) catch {
              _ => ()
            }
            running = app.stop.seen >= at
          }) catch {
            err => "none, not committed: \{err}"
          }
          let left = app.state()
          let astray = app.astray()
          if !running {
            // Nothing stopped it: it has written, and what is derived follows.
            if at == 1 || left == before || astray != "" {
              wrong.push("\{on}, \{name}: writes nothing, or \{astray}")
            }
            break
          }
          if written != "" || left != before || !app.stop.twice.is_empty() {
            wrong.push(
              "\{on}, \{name}, statement \{at} \{how.text()}: events [\{written}], rows left \{left != before}, \{astray}",
            )
            running = false
            break
          }
        }
      }
    })
  }
  assert_eq(wrong.join("\n"), "")
}

///|
async test "a write of an action: the last of 20000 rows is there already, and none is left" {
  wtw_on_both("wtw_batch", async fn(db, on) {
    let app = WtwApp::new(db)
    let mut refused = false
    let written = app.dispatch(async fn(w) {
      ignore(w.create_fact("Box", wtw_box("first")))
      let rows = Array::makei(20000, i => {
        wtw_box(if i == 19999 { "first" } else { "row \{i}" })
      })
      ignore(w.create_facts_batch("Box", rows)) catch {
        _ => refused = true
      }
    })
    assert_eq(
      (on, refused, written, app.number("boxes"), app.astray()),
      (on, true, "Box", 1.0, ""),
    )
  })
}

///|
/// The control: a failure that wrote nothing does not end the dispatch.
async test "a write of an action: what it does instead of a refused write is committed" {
  for in_business in [false, true] {
    wtw_on_both("wtw_instead", async fn(db, on) {
      let app = WtwApp::new(db)
      ignore(app.fill())
      let action = async fn(w : @runtime.ActionWriteContext) {
        let mut refused = 0
        ignore(w.create_fact("Box", wtw_box("a"))) catch {
          _ => refused += 1
        }
        let b = @storage.MatchExp::Eq("id", wtw_text("b"))
        let taken = Map([("name", wtw_text("a"))])
        ignore(w.update_fact("Box", b, taken)) catch {
          _ => refused += 1
        }
        ignore(w.create_fact("Box", wtw_box("instead")))
        assert_eq((refused, w.count("Box")), (2, 3L))
      }
      if in_business {
        app.action = action
        let options = @runtime.BusinessTransactionOptions::new(name="wtw")
        ignore(
          app.ctrl.run_in_business_transaction(options, async fn(bt) {
            ignore(bt.dispatch("Write", @runtime.InteractionContext::new()))
          }),
        )
      } else {
        assert_eq((on, app.dispatch(action)), (on, "Box"))
      }
      assert_eq((on, app.number("boxes"), app.astray()), (on, 3.0, ""))
    })
  }
}

///|
/// What was written is there and cannot be taken back: the action cannot make up for it.
async test "a write of an action: where it cannot be taken back, the dispatch does not commit" {
  wtw_on_both("wtw_no_undo", async fn(db, on) {
    let app = WtwApp::new(db)
    ignore(app.fill())
    let before = app.state()
    for how in [WtwHow::FailsAfter, Hangs] {
      let later = Ref("nothing")
      let action = async fn(w : @runtime.ActionWriteContext) {
        app.stop.set(1, how)
        app.stop.no_undo = true
        app.stop.until_waiting(async fn() {
          ignore(w.create_fact("Box", wtw_box("half")))
        }) catch {
          _ => ()
        }
        app.stop.set(0, Refused)
        ignore(w.create_fact("Box", wtw_box("later"))) catch {
          _ => later.val = "refused"
        }
      }
      let failure = app.failure(action)
      app.stop.no_undo = false
      assert_eq(
        (on, how.text(), failure == "none", later.val, app.state()),
        (on, how.text(), false, "refused", before),
      )
      // A business transaction that goes on after a failed dispatch has taken it back whole.
      app.action = action
      let options = @runtime.BusinessTransactionOptions::new(
        name="wtw",
        on_dispatch_error=Continue,
      )
      let none = @runtime.InteractionContext::new()
      let failed = Ref(false)
      ignore(
        app.ctrl.run_in_business_transaction(options, async fn(bt) {
          failed.val = bt.dispatch("Write", none).error is Some(_)
        }),
      )
      app.stop.no_undo = false
      assert_eq(
        (on, how.text(), failed.val, app.state()),
        (on, how.text(), true, before),
      )
    }
  })
}

///|
/// Another task of the action writes and reads while a write is under way: the end of the one
/// takes nothing of the other with it, and what is half done is not read.
async test "a write of an action: what another task does meanwhile is not taken back with it" {
  wtw_on_both("wtw_tasks", async fn(db, on) {
    let app = WtwApp::new(db)
    let counted = Ref(0L)
    let written = app.dispatch(async fn(w) {
      app.stop.set(1, Hangs)
      @async.with_task_group(async fn(group) {
        let first = group.spawn(allow_failure=true, async fn() {
          ignore(w.create_fact("Box", wtw_box("first")))
        })
        app.stop.waiting.acquire()
        group.spawn_bg(async fn() { counted.val = w.count("Box") })
        group.spawn_bg(async fn() {
          ignore(w.create_fact("Box", wtw_box("second")))
        })
        for _ in 0..<50 {
          @async.pause()
        }
        first.cancel()
      })
    })
    let names = app.ctrl
      .find_records("Box")
      .map(r => r.get("name").bind(@driver.SqlValue::as_text).unwrap_or("?"))
    assert_eq(
      (on, written, names, counted.val, app.astray()),
      (on, "Box", ["second"], 0L, ""),
    )
  })
}

///|
/// Whether the time is up before the statement ran or after, nothing is left. On PostgreSQL it may
/// be up while the statement is on its way; the connection is lost then, and the dispatch with it.
async test "a write of an action: one that runs out of time leaves nothing" {
  wtw_on_both("wtw_timeout", async fn(db, on) {
    let app = WtwApp::new(db)
    let mut late = false
    ignore(
      app.failure(async fn(w) {
        app.stop.set(1, Hangs)
        defer app.stop.set(0, Refused)
        @async.with_timeout(1, async fn() {
          ignore(w.create_fact("Box", wtw_box("late")))
        }) catch {
          _ => late = true
        }
      }),
    )
    assert_eq(
      (on, late, app.number("boxes"), app.astray()),
      (on, true, 0.0, ""),
    )
  })
}

///|
/// The events of a write that is taken back are propagated to nothing, but the secret values in
/// them stay known: the failure of the dispatch does not show them.
async test "a write of an action: the secret values of what is taken back are not shown" {
  wtw_on_both("wtw_secret", async fn(db, on) {
    let app = WtwApp::new(db)
    ignore(app.fill())
    app.stop.message = "the row (the-pin-of-a) is refused"
    let mut at = 0
    let mut running = true
    let mut seen = 0
    while running {
      at += 1
      let failure = app.failure(async fn(w) {
        app.stop.set(at, FailsAfter)
        let all = @storage.MatchExp::All
        defer app.stop.set(0, Refused)
        ignore(w.delete_fact("Box", all))
        running = false
        raise Failure::Failure("undo")
      })
      if failure.contains("REDACTED") {
        seen += 1
      }
    }
    assert_true(seen > 0, msg="\{on}: \{at} statements, none redacted")
  })
}

///|
/// The same for a computation: what it handles leaves nothing, for what is derived of its rows
/// too, and what it does not handle shows no secret value of what was taken back.
async test "a write of a computation: its failure leaves nothing downstream and shows no secret value" {
  wtw_on_both("wtw_computed", async fn(db, on) {
    let app = WtwApp::new(db)
    let tag = async fn(name : String) {
      app.failure(async fn(w) {
        ignore(
          w.create_fact(
            "Tag",
            Map([("id", wtw_text(name)), ("name", wtw_text(name))]),
          ),
        )
      })
    }
    app.compute.val = async fn(ctx) raise @runtime.RuntimeError {
      for name in ["x", "y"] {
        let row = Map([("id", wtw_text(name)), ("name", wtw_text(name))])
        ignore(ctx.create_owned_entity("Out", row, []))
      }
    }
    assert_eq((on, tag("one"), app.number("outs")), (on, "none", 2.0))
    ignore(
      app.dispatch(async fn(w) {
        let properties = Map([("pin", wtw_text("the-pin-of-x"))])
        ignore(w.create_relation("OutTag", "x", "one", properties~))
      }),
    )
    app.stop.message = "the row (the-pin-of-x) is refused"
    let mut at = 0
    let mut running = true
    let mut redacted = 0
    while running {
      at += 1
      for handled in [true, false] {
        app.compute.val = async fn(ctx) raise @runtime.RuntimeError {
          app.stop.set(at, FailsAfter)
          defer app.stop.set(0, Refused)
          ignore(ctx.delete_owned_entity("Out", @storage.MatchExp::All, [])) catch {
            err => if !handled { raise err }
          }
          running = app.stop.seen >= at
        }
        let failure = tag("\{at} \{handled}")
        if failure.contains("REDACTED") {
          redacted += 1
        }
        let rows = app.ctrl.find_records("Out").length()
        let links = app.ctrl.find_relations("OutTag").length()
        if running {
          assert_eq(
            (on, at, failure == "none", rows, links, app.number("outs")),
            (on, at, handled, 2, 1, 2.0),
          )
        } else {
          assert_eq((on, rows, links, app.number("outs")), (on, 0, 0, 0.0))
        }
      }
    }
    assert_true(redacted > 0, msg="\{on}: \{at} statements, none redacted")
  })
}

///|
/// The rollback to a savepoint goes to the last one of its name, and so to the wrong one where two
/// of a name are open.
async test "a write: two savepoints of one name are never open at a time" {
  wtw_on_both("wtw_names", async fn(db, on) {
    let app = WtwApp::new(db)
    // A write inside a write: the hook writes when it is asked for a timer.
    let asked = Ref(0)
    app.timer.val = async fn(ctx) raise @runtime.RuntimeError {
      asked.val += 1
      wtw_out(ctx, "timer")
    }
    app.compute.val = async fn(ctx) raise @runtime.RuntimeError {
      ctx.schedule_timer(host_id=None, due_at_ms=5L)
    }
    app.action = async fn(w) {
      // One after another that was taken back.
      ignore(w.create_fact("Box", wtw_box("one")))
      ignore(w.create_fact("Box", wtw_box("one"))) catch {
        _ => ()
      }
      ignore(w.create_fact("Tag", Map([("name", wtw_text("tag"))])))
      // One while another is under way, that is cut off.
      app.stop.set(1, Hangs)
      @async.with_task_group(async fn(group) {
        let first = group.spawn(allow_failure=true, async fn() {
          ignore(w.create_fact("Box", wtw_box("cut off")))
        })
        app.stop.waiting.acquire()
        group.spawn_bg(async fn() {
          ignore(w.create_fact("Box", wtw_box("two")))
        })
        for _ in 0..<50 {
          @async.pause()
        }
        first.cancel()
      })
    }
    // All of it inside a savepoint of a business transaction, and of a dispatch.
    let options = @runtime.BusinessTransactionOptions::new(name="wtw")
    ignore(
      app.ctrl.run_in_business_transaction(options, async fn(bt) {
        bt.with_savepoint(async fn(inner) {
          ignore(inner.dispatch("Write", @runtime.InteractionContext::new()))
        })
      }),
    )
    assert_eq(
      (on, app.stop.twice, app.stop.deepest, app.stop.open, asked.val),
      (on, [], 4, [], 1),
    )
    assert_eq(
      (on, app.number("boxes"), app.number("outs"), app.astray()),
      (on, 2.0, 1.0, ""),
    )
  })
}

///|
/// Cancelled when it has just begun or has just ended, a write is whole or is not there either.
async test "a write of an action: cut off at the beginning or at the end of it" {
  wtw_on_both("wtw_edges", async fn(db, on) {
    for cut in ["before the savepoint", "after the savepoint", "at the end"] {
      let at_the_end = cut == "at the end"
      let app = WtwApp::new(db)
      let before = app.number("boxes")
      let written = app.dispatch(async fn(w) {
        match cut {
          "before the savepoint" => app.stop.slow_savepoint = true
          "after the savepoint" => app.stop.late_savepoint = true
          _ => app.stop.late_release = true
        }
        app.stop.until_waiting(async fn() {
          ignore(w.create_fact("Box", wtw_box("cut off \{cut}")))
        }) catch {
          _ => ()
        }
        ignore(w.create_fact("Box", wtw_box("next \{cut}")))
      })
      // Either way the action goes on; one that had ended has its event.
      let created = written.split(",").to_array().length()
      assert_eq(
        (on, cut, app.stop.twice, app.stop.open, app.astray()),
        (on, cut, [], [], ""),
      )
      assert_eq(app.number("boxes") - before, created.to_double())
      if at_the_end {
        assert_eq((on, created), (on, 2))
      }
    }
  })
}

///|
/// An atomic write has its own event, where it took effect; the next update of the row has that of
/// its own change only.
async test "a write of an action: an atomic write has an event if it took effect, and only then" {
  wtw_on_both("wtw_atomic", async fn(db, on) {
    let app = WtwApp::new(db)
    ignore(app.fill())
    let column = (property : String) => {
      @storage.AtomicTarget::RecordField(entity="Box", record_id="a", property~)
    }
    let a = @storage.MatchExp::Eq("id", wtw_text("a"))
    let patch = (n : Int64) => Map([("uses", wtw_int(n))])
    app.action = async fn(w) {
      // The first statements read the row, the last is the UPDATE: the second of an increment,
      // the third of a compare-and-set, which reads the value to compare it.
      app.stop.set(2, FailsAfter)
      ignore(w.atomic_increment(column("hits"), wtw_int(5L))) catch {
        _ => ()
      }
      app.stop.set(3, FailsAfter)
      ignore(w.atomic_compare_and_set(column("hits"), wtw_int(1L), wtw_int(9L))) catch {
        _ => ()
      }
      app.stop.set(0, Refused)
      ignore(w.atomic_increment(column("uses"), wtw_int(5L)))
      app.stop.set(2, FailsAfter)
      ignore(w.update_fact("Box", a, patch(7L))) catch {
        _ => ()
      }
      app.stop.set(0, Refused)
      ignore(w.update_fact("Box", a, patch(8L)))
    }
    let changed = async fn() {
      let context = @runtime.InteractionContext::new()
      let result = app.ctrl.dispatch("Write", context)
      let updates = result.mutations.filter(ev => ev.record_name == "Box")
      updates.map(ev => {
        ev.changed_keys.sort()
        ev.changed_keys
      })
    }
    assert_eq((on, changed(), app.astray()), (on, [["uses"], ["uses"]], ""))
    // It is still there after an update and a deletion that failed at the very end.
    app.action = async fn(w) {
      ignore(w.atomic_increment(column("hits"), wtw_int(5L)))
      app.stop.no_release = true
      ignore(w.update_fact("Box", a, patch(9L))) catch {
        _ => ()
      }
      app.stop.no_release = true
      ignore(w.delete_fact("Box", a)) catch {
        _ => ()
      }
      ignore(w.update_fact("Box", a, patch(10L)))
    }
    assert_eq((on, changed(), app.astray()), (on, [["hits"], ["uses"]], ""))
    assert_true(!app.stop.no_release)
    // The update of another row that gets the id of one that was deleted has its own change only.
    app.action = async fn(w) {
      ignore(w.atomic_increment(column("hits"), wtw_int(5L)))
      ignore(w.delete_fact("Box", a))
      ignore(w.create_fact("Box", wtw_box("a")))
      ignore(w.update_fact("Box", a, patch(11L)))
    }
    assert_eq((on, changed().last(), app.astray()), (on, Some(["uses"]), ""))
  })
}

///|
/// A write whose savepoint is not released is taken back, and that is reported: it is no reason not
/// to commit what the action does next. Neither is a savepoint that failed though the database made
/// it: it is taken away. One that cannot be taken away may be there: nothing is committed then.
async test "a write of an action: where its savepoint or the release of it fails, it is not made" {
  wtw_on_both("wtw_refused", async fn(db, on) {
    let app = WtwApp::new(db)
    for i, case_ in ["not released", "no answer", "no savepoint"] {
      let before = app.state()
      let boxes = app.number("boxes")
      let mut told = ""
      let mut open = 0
      let failure = app.failure(async fn(w) {
        match case_ {
          "not released" => app.stop.no_release = true
          "no answer" => app.stop.fails_after = "SAVEPOINT"
          _ => app.stop.no_savepoint = true
        }
        ignore(w.create_fact("Box", wtw_box("not made \{i}"))) catch {
          err => told = @debug.to_string(err)
        }
        ignore(w.create_fact("Box", wtw_box("next \{i}"))) catch {
          _ => ()
        }
        open = app.stop.open.length()
      })
      assert_true(told.contains(case_), msg="\{on}: \{told}")
      assert_eq(
        (on, case_, app.stop.twice, open, app.astray()),
        (on, case_, [], 0, ""),
      )
      if case_ == "no savepoint" {
        assert_true(failure.contains("could not be taken back"), msg=failure)
        assert_eq((on, app.state()), (on, before))
      } else {
        assert_eq(
          (on, case_, failure, app.number("boxes") - boxes),
          (on, case_, "none", 1.0),
        )
      }
    }
    // The way back goes to the savepoint of the write that fails, never to one left from before.
    let before = app.state()
    let failure = app.failure(async fn(w) {
      for name in ["x", "y", "z"] {
        if name != "y" {
          app.stop.fails_after = if name == "x" {
            "SAVEPOINT"
          } else {
            "RELEASE"
          }
        }
        ignore(w.create_fact("Box", wtw_box(name))) catch {
          _ => ()
        }
      }
    })
    assert_eq((on, app.state(), app.astray()), (on, before, ""))
    assert_true(failure.contains("could not be taken back"), msg=failure)
  })
}

///|
/// Another transaction changes the row `id` that this one has read, so that writing it is a
/// conflict. SQLite has one connection here: statement `at` of the next write says so instead.
async fn WtwApp::overtake(
  self : WtwApp,
  db : &@driver.DatabaseDriver,
  record : String,
  id : String,
  at : Int32,
) -> Unit {
  if db.dialect() is Postgres {
    let sql = "UPDATE \"\{record}\" SET \"name\" = 'overtaken' WHERE \"id\" = '\{id}'"
    assert_eq(db.execute(sql, []).rows_affected, 1L)
  } else {
    self.stop.conflict = true
    self.stop.set(at, FailsAfter)
  }
}

///|
/// Dispatches `Write` with what `app.action` is; how often it was tried, or its failure.
async fn WtwApp::tries(self : WtwApp, max_retries : Int32) -> String {
  let options = @runtime.DispatchOptions::new(
    isolation=Serializable,
    max_retries~,
    retry_backoff_ms=[0],
  )
  let none = @runtime.InteractionContext::new()
  let tried = self.ctrl.dispatch("Write", none, options~).attempts catch {
      err => return @debug.to_string(err)
    }
  "\{tried} tries"
}

///|
/// A conflict says that what the dispatch has read is out of date: nothing it does instead is
/// right, and whether there is one depends on who else was writing. The kernel runs the dispatch
/// again, handled or not.
async test "a write that met a conflict: the action is run again, also when it handles it" {
  wtw_on_both("wtw_conflict", async fn(db, on) {
    let app = WtwApp::new(db)
    ignore(app.fill())
    let b = @storage.MatchExp::Eq("id", wtw_text("b"))
    let failures : Array[String] = []
    for i, handled in [true, false] {
      for max_retries in [1, 0] {
        let runs = Ref(0)
        let instead = Ref("not tried")
        let uses = wtw_int((10 * i + max_retries + 5).to_int64())
        app.action = async fn(w) {
          runs.val += 1
          ignore(w.find_records("Box"))
          if runs.val == 1 {
            app.overtake(db, "Box", "b", 2)
          }
          let mut met = false
          ignore(w.update_fact("Box", b, Map([("uses", uses)]))) catch {
            err => if handled { met = true } else { raise err }
          }
          app.stop.set(0, Refused)
          if met {
            instead.val = "written"
            ignore(w.create_fact("Box", wtw_box("instead"))) catch {
              _ => instead.val = "refused"
            }
          }
        }
        let tries = app.tries(max_retries)
        app.stop.set(0, Refused)
        let rows = app.ctrl.find_records("Box", match_exp=b)
        let made = rows.map(row => row.get("uses")) == [Some(uses)]
        let what = if handled { "refused" } else { "not tried" }
        if max_retries == 0 {
          failures.push(tries)
          assert_true(tries.contains("TransactionRetryExhausted"), msg=tries)
        } else {
          assert_eq((on, handled, tries), (on, handled, "2 tries"))
        }
        assert_eq(
          (on, handled, instead.val, made, app.number("boxes"), app.astray()),
          (on, handled, what, max_retries == 1, 2.0, ""),
        )
      }
    }
    // The caller is told the same.
    assert_eq((on, failures[0]), (on, failures[1]))
    // And so it is with a read, which the probe answers with a conflict on both.
    let runs = Ref(0)
    app.action = async fn(w) {
      runs.val += 1
      if runs.val == 1 {
        app.stop.conflict = true
        app.stop.set(1, FailsAfter)
      }
      ignore(w.count("Box")) catch {
        _ => ()
      }
    }
    assert_eq((on, app.tries(1)), (on, "2 tries"))
  })
}

///|
async test "a write that met a conflict: a computation that handles it is run again with its dispatch" {
  wtw_on_both("wtw_conflict_of", async fn(db, on) {
    let app = WtwApp::new(db)
    app.action = async fn(w) {
      ignore(w.create_fact("Tag", Map([("name", wtw_text("tag"))])))
    }
    app.compute.val = async fn(ctx) raise @runtime.RuntimeError {
      let row = Map([("id", wtw_text("x")), ("name", wtw_text("x"))])
      ignore(ctx.create_owned_entity("Out", row, []))
    }
    assert_eq((on, app.tries(1)), (on, "1 tries"))
    let runs = Ref(0)
    let instead = Ref("not tried")
    let x = @storage.MatchExp::Eq("id", wtw_text("x"))
    app.compute.val = async fn(ctx) raise @runtime.RuntimeError {
      runs.val += 1
      ignore(ctx.find_records("Out"))
      if runs.val == 1 {
        app.overtake(db, "Out", "x", 1) catch {
          err => raise Unsupported(err.to_string())
        }
      }
      let name = Map([("name", wtw_text("changed"))])
      ignore(ctx.update_owned_entity("Out", x, name, [])) catch {
        _ => {
          app.stop.set(0, Refused)
          instead.val = "written"
          let row = Map([("name", wtw_text("instead"))])
          ignore(ctx.create_owned_entity("Out", row, [])) catch {
            _ => instead.val = "refused"
          }
        }
      }
    }
    let tries = app.tries(1)
    let names = app.ctrl.find_records("Out").map(row => row.get("name"))
    assert_eq(
      (on, tries, instead.val, names, app.number("outs")),
      (on, "2 tries", "refused", [Some(wtw_text("changed"))], 1.0),
    )
  })
}

///|
/// The probe says so on both: on PostgreSQL what a transaction reads is as old at the second try.
async test "a write that met a conflict: a dispatch of a business transaction is run again" {
  wtw_on_both("wtw_conflict_in", async fn(db, on) {
    let app = WtwApp::new(db)
    let runs = Ref(0)
    app.action = async fn(w) {
      runs.val += 1
      if runs.val == 1 {
        app.stop.conflict = true
        app.stop.set(1, FailsAfter)
      }
      ignore(w.create_fact("Box", wtw_box("first"))) catch {
        _ => {
          app.stop.set(0, Refused)
          ignore(w.create_fact("Box", wtw_box("instead"))) catch {
            _ => ()
          }
        }
      }
    }
    let options = @runtime.BusinessTransactionOptions::new(name="wtw", retry_backoff_ms=[
      0,
    ])
    let tried = Ref(0)
    ignore(
      app.ctrl.run_in_business_transaction(options, async fn(bt) {
        let none = @runtime.InteractionContext::new()
        tried.val = bt.dispatch("Write", none).attempts
      }),
    )
    let names = app.ctrl.find_records("Box").map(row => row.get("name"))
    assert_eq(
      (on, tried.val, names, app.astray()),
      (on, 2, [Some(wtw_text("first"))], ""),
    )
  })
}

///|
/// So is one that is to be run again at a stricter isolation, here by a hook inside a write.
async test "a write that asked for a stricter isolation: the dispatch is run again, also when it is handled" {
  wtw_on_both("wtw_stricter", async fn(db, on) {
    let app = WtwApp::new(db)
    let asked = Ref(0)
    app.timer.val = async fn(ctx) raise @runtime.RuntimeError {
      asked.val += 1
      if asked.val == 1 {
        raise @runtime.RuntimeError::RequireSerializableRetry(reason="stricter")
      }
      wtw_out(ctx, "timer")
    }
    app.compute.val = ctx => {
      ctx.schedule_timer(host_id=None, due_at_ms=5L) catch {
        _ => ()
      }
    }
    app.action = async fn(w) {
      ignore(w.create_fact("Tag", Map([("name", wtw_text("tag"))])))
    }
    let tries = app.tries(1)
    assert_eq(
      (on, tries, asked.val, app.number("outs")),
      (on, "2 tries", 2, 1.0),
    )
  })
}

///|
/// Whatever the application does once it has met a conflict, and wherever it does it, comes of what
/// is out of date: the dispatch is run again as if it had done nothing.
async test "a write that met a conflict: the dispatch is run again, also when the code raises an error of its own" {
  wtw_on_both("wtw_conflict_own", async fn(db, on) {
    let app = WtwApp::new(db)
    ignore(app.fill())
    let b = @storage.MatchExp::Eq("id", wtw_text("b"))
    // The end without a retry is the same, too, and it is the one of a conflict not handled.
    let mut told = ""
    for i, way in ["not handled", "rejects", "raises"] {
      for max_retries in [1, 0] {
        let runs = Ref(0)
        let uses = wtw_int((10 * i + max_retries + 5).to_int64())
        app.action = async fn(w) {
          runs.val += 1
          ignore(w.find_records("Box"))
          if runs.val == 1 {
            app.overtake(db, "Box", "b", 2)
          }
          let update = Map([("uses", uses)])
          ignore(w.update_fact("Box", b, update)) catch {
            err => {
              app.stop.set(0, Refused)
              match way {
                "rejects" => w.reject(code="BUSY", message="not saved")
                "raises" => raise Failure::Failure("not saved")
                _ => raise err
              }
            }
          }
        }
        let tries = app.tries(max_retries)
        app.stop.set(0, Refused)
        if max_retries == 0 && way == "not handled" {
          told = tries
          assert_true(told.contains("TransactionRetryExhausted"), msg=told)
        }
        let expected = if max_retries == 0 { told } else { "2 tries" }
        let made = app.ctrl
          .find_records("Box", match_exp=b)
          .map(row => row.get("uses"))
        assert_eq((on, way, tries), (on, way, expected))
        assert_eq((on, way, made == [Some(uses)]), (on, way, max_retries == 1))
      }
    }
    // In a computation, and in what runs inside a write of it. The probe says that there is one.
    app.action = async fn(w) {
      ignore(w.create_fact("Tag", Map([("name", wtw_text("tag"))])))
    }
    let own = @runtime.RuntimeError::Unsupported("not saved")
    for reads in [false, true] {
      let ways = [
        "the computation raises", "the hook goes on", "the hook raises", "the hook raises, the computation goes on",
        "the hook is cancelled, the computation goes on", "the hook is cancelled and nothing undone, the computation goes on",
      ]
      for way in ways {
        let runs = Ref(0)
        let name = "\{way} \{reads}"
        let meets = async fn(
          ctx : @runtime.ComputationContext,
        ) raise @runtime.RuntimeError {
          runs.val += 1
          if runs.val == 1 {
            app.stop.conflict = true
            app.stop.set(1, FailsAfter)
          }
          defer app.stop.set(0, Refused)
          if reads {
            ignore(ctx.count("Out"))
          }
          wtw_out(ctx, name)
        }
        app.timer.val = async fn(ctx) raise @runtime.RuntimeError {
          meets(ctx) catch {
            _ =>
              if way.has_prefix("the hook raises") {
                raise own
              } else if way.has_prefix("the hook is cancelled") {
                app.stop.no_undo = way.contains("nothing undone")
                app.stop.waiting.release()
                @async.Semaphore(1, initial_value=0).acquire()
              }
          }
        }
        app.compute.val = async fn(ctx) raise @runtime.RuntimeError {
          if way == "the computation raises" {
            meets(ctx) catch {
              _ => raise own
            }
          } else if way.has_suffix("the computation goes on") {
            app.stop.until_waiting(async fn() {
              ctx.schedule_timer(host_id=None, due_at_ms=5L)
            }) catch {
              _ => ()
            }
          } else {
            ctx.schedule_timer(host_id=None, due_at_ms=5L)
          }
        }
        let outs = app.number("outs")
        let tries = app.tries(1)
        let made = @storage.MatchExp::Eq("name", wtw_text(name))
        assert_eq(
          (
            on,
            name,
            tries,
            app.ctrl.find_records("Out", match_exp=made).length(),
            app.number("outs") - outs,
          ),
          (on, name, "2 tries", 1, 1.0),
        )
      }
    }
  })
}

///|
/// What the hook has left running is past the savepoint of the write around it: it is not taken back
/// with that, and its events go nowhere. So the dispatch does not commit, wherever the operation was
/// when the hook ended, and also if the computation waits for it.
async test "a write inside a write: where the hook leaves it running, the dispatch does not commit" {
  wtw_on_both("wtw_left", async fn(db, on) {
    let app = WtwApp::new(db)
    let wrong : Array[String] = []
    for call in ["SAVEPOINT", "INSERT", "RELEASE"] {
      for after in [false, true] {
        for ends in ["returns", "raises", "is cancelled"] {
          let name = "\{call} \{after} \{ends}"
          let done = @async.Semaphore(1, initial_value=0)
          let hangs = @async.Semaphore(1, initial_value=0)
          @async.with_task_group(async fn(group) {
            app.timer.val = async fn(ctx) raise @runtime.RuntimeError {
              app.stop.hold = call
              app.stop.hold_after = after
              group.spawn_bg(async fn() {
                wtw_out(ctx, name) catch {
                  _ => ()
                }
                done.release()
              })
              app.stop.waiting.acquire()
              if ends == "raises" {
                raise @runtime.RuntimeError::Unsupported("the hook fails")
              } else if ends == "is cancelled" {
                hangs.release()
                @async.Semaphore(1, initial_value=0).acquire()
              }
            }
            app.compute.val = ctx => {
              @async.with_task_group(async fn(tasks) {
                let asked = tasks.spawn(async fn() {
                  ctx.schedule_timer(host_id=None, due_at_ms=5L)
                })
                if ends == "is cancelled" {
                  hangs.acquire()
                  asked.cancel()
                }
              }) catch {
                _ => ()
              }
              app.stop.go_on.release()
              done.acquire()
            }
            let failure = app.failure(async fn(w) {
              ignore(w.create_fact("Tag", Map([("name", wtw_text("tag"))])))
            })
            let rows = app.ctrl.find_records("Out").length()
            if !failure.contains("still running") ||
              rows != 0 ||
              app.number("outs") != 0 {
              wrong.push(
                "\{on}, \{name}: \{rows} rows, counted \{app.number("outs")}, \{failure}",
              )
            }
          })
        }
      }
    }
    assert_eq(wrong.join("\n"), "")
  })
}

///|
/// While code of the application runs inside a write, the context of that write is refused at once,
/// to that code and to any other task: to wait would be to wait for itself. One that was waiting is
/// refused too, and the context is as before when the code has ended, however it does.
async test "a write inside a write: the context around it is refused while the hook runs" {
  wtw_on_both("wtw_around", async fn(db, on) {
    for i, ends in ["returns", "raises", "is cancelled"] {
      let app = WtwApp::new(db)
      let told : Array[String] = []
      let around : Ref[@runtime.ComputationContext?] = Ref(None)
      let first = "first \{i}"
      let next = "next \{i}"
      @async.with_task_group(async fn(group) {
        let use_ = (what : String) => {
          group.spawn(allow_failure=true, async fn() {
            let ctx = around.val.unwrap()
            let answer = try {
              if what.has_suffix("reads") {
                ignore(ctx.count("Out"))
              } else {
                wtw_out(ctx, what)
              }
              "not refused"
            } catch {
              err =>
                if @debug.to_string(err).contains("only the context") {
                  "refused"
                } else {
                  @debug.to_string(err)
                }
            }
            told.push("\{what}: \{answer}")
          })
        }
        app.timer.val = async fn(ctx) raise @runtime.RuntimeError {
          let tasks = [use_("inside, reads"), use_("inside, writes")]
          for _ in 0..<20 {
            @async.pause()
          }
          told.sort()
          told.push("the hook goes on")
          for task in tasks {
            task.cancel()
          }
          wtw_out(ctx, first)
          if ends == "raises" {
            raise @runtime.RuntimeError::Unsupported("the hook fails")
          } else if ends == "is cancelled" {
            app.stop.waiting.release()
            @async.Semaphore(1, initial_value=0).acquire()
          }
        }
        app.compute.val = async fn(ctx) raise @runtime.RuntimeError {
          around.val = Some(ctx)
          app.stop.hold = "SAVEPOINT"
          app.stop.hold_after = true
          let asked = group.spawn(allow_failure=true, () => {
            ctx.schedule_timer(host_id=None, due_at_ms=5L)
          })
          app.stop.waiting.acquire()
          let waits = [use_("before, reads"), use_("before, writes")]
          for _ in 0..<20 {
            @async.pause()
          }
          app.stop.go_on.release()
          if ends == "is cancelled" {
            app.stop.waiting.acquire()
            asked.cancel()
          }
          asked.wait() catch {
            _ => ()
          }
          for task in waits {
            task.wait() catch {
              _ => ()
            }
          }
          wtw_out(ctx, next)
        }
        let failure = app.failure(async fn(w) {
          ignore(w.create_fact("Tag", Map([("name", wtw_text("tag"))])))
        })
        told.push("dispatch: \{failure}")
      })
      assert_eq(
        (on, ends, told),
        (
          on,
          ends,
          [
            "before, reads: refused", "inside, reads: refused", "before, writes: refused",
            "inside, writes: refused", "the hook goes on", "dispatch: none",
          ],
        ),
      )
      let names = app.ctrl
        .find_records("Out")
        .map(r => r.get("name").bind(@driver.SqlValue::as_text).unwrap_or("?"))
        .filter(name => name.has_suffix(i.to_string()))
      names.sort()
      let made = if ends == "returns" { [next, first] } else { [next] }
      assert_eq((on, ends, names), (on, ends, made))
      assert_eq(
        app.number("outs"),
        app.ctrl.find_records("Out").length().to_double(),
      )
    }
  })
}

///|
/// Those that wait for their turn when the hook begins. Where it ends without giving way once, none
/// of them has run meanwhile and it waited for nobody: they go on waiting, in their order, and do
/// not write inside the write that is ending. Where it gives way, if only at its very end, each of
/// them is refused.
async test "a write inside a write: those that wait are refused only when the hook gives way" {
  wtw_on_both("wtw_ends_at_once", async fn(db, on) {
    for ends in ["returns", "raises", "is cancelled"] {
      for gives_way in [false, true] {
        let app = WtwApp::new(db)
        let told : Array[String] = []
        let outs = app.number("outs")
        app.stop.twice.clear()
        @async.with_task_group(async fn(group) {
          let asked : Ref[@async.Task[Unit]?] = Ref(None)
          app.timer.val = async fn(_ctx) raise @runtime.RuntimeError {
            if gives_way {
              @async.pause()
            }
            if ends == "raises" {
              raise @runtime.RuntimeError::Unsupported("the hook fails")
            } else if ends == "is cancelled" {
              asked.val.unwrap().cancel()
              @async.pause()
            }
          }
          app.compute.val = async fn(ctx) noraise {
            app.stop.hold = "SAVEPOINT"
            app.stop.hold_after = true
            let timer = group.spawn(allow_failure=true, () => {
              ctx.schedule_timer(host_id=None, due_at_ms=5L)
            })
            asked.val = Some(timer)
            app.stop.waiting.acquire()
            let waits = ["one", "two", "three"].map(what => {
              group.spawn(allow_failure=true, () => {
                told.push(wtw_use(ctx, "\{what} \{ends} \{gives_way}"))
              })
            })
            for _ in 0..<20 {
              @async.pause()
            }
            app.stop.go_on.release()
            timer.wait() catch {
              _ => ()
            }
            for task in waits {
              task.wait() catch {
                _ => ()
              }
            }
            told.push(wtw_use(ctx, "afterwards \{ends} \{gives_way}"))
          }
          let failure = app.failure(async fn(w) {
            ignore(w.create_fact("Tag", Map([("name", wtw_text("tag"))])))
          })
          told.push("dispatch: \{failure}")
        })
        let (answer, rows) = if gives_way {
          ("refused", 1.0)
        } else {
          ("done", 4.0)
        }
        assert_eq(
          (on, told, app.stop.twice, app.number("outs") - outs),
          (
            on,
            [
              "one \{ends} \{gives_way}: \{answer}",
              "two \{ends} \{gives_way}: \{answer}",
              "three \{ends} \{gives_way}: \{answer}",
              "afterwards \{ends} \{gives_way}: done",
              "dispatch: none",
            ],
            [],
            rows,
          ),
        )
      }
    }
  })
}

///|
/// Writes a row by `ctx`, and says how that went.
async fn wtw_use(
  ctx : @runtime.ComputationContext,
  name : String,
) -> String noraise {
  try {
    wtw_out(ctx, name)
    "\{name}: done"
  } catch {
    err =>
      if @debug.to_string(err).contains("only the context") {
        "\{name}: refused"
      } else {
        "\{name}: \{@debug.to_string(err)}"
      }
  }
}

///|
/// The timers there are.
async fn wtw_timers(db : &@driver.DatabaseDriver) -> Int32 {
  let sql = "SELECT trigger_key FROM \"_ScheduledTrigger_\""
  db.query(sql, []).length()
}

///|
fn wtw_engine() -> @async_computations.ScheduledTriggerEngine raise {
  @async_computations.ScheduledTriggerEngine::new(wtw_schema())
}

///|
/// Sets three timers and writes a row, all at once; what became of each.
async fn wtw_at_once(
  ctx : @runtime.ComputationContext,
  told : Array[String],
  on : String,
) -> Unit raise @runtime.RuntimeError {
  let ended : Array[String] = []
  @async.with_task_group(group => {
    for name in ["x", "y", "z"] {
      group.spawn_bg(async fn() {
        ctx.schedule_timer(
          host_id=None,
          due_at_ms=5L,
          name=Some("\{on} \{name}"),
        ) catch {
          err => {
            ended.push(@debug.to_string(err))
            return
          }
        }
        ended.push("\{name}: set")
      })
    }
    group.spawn_bg(() => ended.push(wtw_use(ctx, "row \{on}")))
  }) catch {
    err => raise @runtime.RuntimeError::Unsupported(err.to_string())
  }
  told.push("\{on}: \{ended.join(", ")}")
}

///|
/// A hook that has nothing to do with timers.
priv struct WtwAudits {}

///|
impl @runtime.RuntimeHook for WtwAudits with fn on_setup(_self, _storage, _db) {
  ()
}

///|
impl @runtime.RuntimeHook for WtwAudits with fn before_commit(_self, _tx, _evs) {
  ()
}

///|
impl @runtime.RuntimeHook for WtwAudits with fn after_commit(_self, _id, _evs) {
  ()
}

///|
impl @runtime.RuntimeHook for WtwAudits with fn on_async_scheduled(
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
/// The engine that keeps the timers runs no code of the application when it is asked for one, so
/// what else is asked of the same context waits for its turn, as it does for any other write:
/// wherever the kernel runs a computation.
async test "timers set at once: the hook of the engine lets the others wait, and each is set" {
  wtw_all_at_once("wtw_at_once", (ctrl, _) => wtw_engine().attach(ctrl))
}

///|
/// A hook of the application that ends without giving way does not keep the others from waiting:
/// one that does not ask for timers, and one that is asked and does nothing.
async test "timers set at once: also beside hooks of the application that do nothing with them" {
  wtw_all_at_once("wtw_audits", (ctrl, hook) => {
    ctrl.register_hook(WtwAudits::{ })
    wtw_engine().attach(ctrl)
    ctrl.register_hook(hook)
    ctrl.register_hook(WtwAudits::{ })
  })
}

///|
async fn wtw_all_at_once(
  name : String,
  hooks : (@runtime.Controller, WtwTimers) -> Unit raise,
) -> Unit {
  let seen : Array[String] = []
  let wanted : Array[String] = []
  wtw_on_both(name, async fn(db, on) {
    let told : Array[String] = []
    let app = WtwApp::new(db, hooks~, at_setup=ctx => {
      wtw_at_once(ctx, told, "at the setup")
    })
    app.compute.val = ctx => wtw_at_once(ctx, told, "in a dispatch")
    let failure = app.failure(async fn(w) {
      ignore(w.create_fact("Tag", Map([("name", wtw_text("t"))])))
    })
    let schema = app.ctrl.schema
    let writer = schema
      .resolved_bindings()
      .iter()
      .find_first(b => b.computation_id() == "writer")
      .unwrap()
    @driver.with_transaction(@kernel.Cap::mint(), db, async fn(tx) {
      let ctx = app.ctrl.rebuild_context(
        @kernel.Cap::mint(),
        tx~,
        now_ms=0L,
        owner=@runtime.ComputationOwner::of_binding(writer),
      )
      wtw_at_once(ctx, told, "made anew")
    })
    let rows = app.ctrl.find_records("Out").length()
    seen.push(
      "\{on}: \{told.join("; ")}; \{wtw_timers(db)} timers, \{rows} rows, failure \{failure}",
    )
    let places = ["at the setup", "in a dispatch", "made anew"].map(at => {
      "\{at}: x: set, y: set, z: set, row \{at}: done"
    })
    wanted.push("\{on}: \{places.join("; ")}; 9 timers, 3 rows, failure none")
  })
  assert_eq(seen.join("\n"), wanted.join("\n"))
}

///|
/// Hands what it is asked for on to the engine.
priv struct WtwForwards {
  engine : @async_computations.ScheduledTriggerEngine
}

///|
impl @runtime.RuntimeHook for WtwForwards with fn on_registered(self, schema) {
  @runtime.RuntimeHook::on_registered(self.engine, schema)
}

///|
impl @runtime.RuntimeHook for WtwForwards with fn on_setup(self, storage, db) {
  @runtime.RuntimeHook::on_setup(self.engine, storage, db)
}

///|
impl @runtime.RuntimeHook for WtwForwards with fn before_commit(self, tx, evs) {
  @runtime.RuntimeHook::before_commit(self.engine, tx, evs)
}

///|
impl @runtime.RuntimeHook for WtwForwards with fn after_commit(self, id, evs) {
  @runtime.RuntimeHook::after_commit(self.engine, id, evs)
}

///|
impl @runtime.RuntimeHook for WtwForwards with fn on_async_scheduled(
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
impl @runtime.RuntimeHook for WtwForwards with fn keeps_timers(self) {
  @runtime.RuntimeHook::keeps_timers(self.engine)
}

///|
impl @runtime.RuntimeHook for WtwForwards with fn on_schedule_timer(
  self,
  tx,
  ctx,
  request,
) {
  @runtime.RuntimeHook::on_schedule_timer(self.engine, tx, ctx, request)
}

///|
/// The engine is stopped at the statement that keeps the timer, and a row is written by the context
/// around it meanwhile. Where it is a hook of the application that runs, the row is refused at once:
/// also when that only hands on to the engine, when the engine was given to `register_hook`, and
/// when the engine is attached beside it.
async test "a timer: the context around a hook of the application is refused, and around the engine it waits" {
  let ways : Array[
    (String, (@runtime.Controller, WtwTimers) -> Unit raise, Array[String]),
  ] = [
    (
      "the engine",
      (ctrl, _) => wtw_engine().attach(ctrl),
      ["at the engine: no answer", "row: done"],
    ),
    (
      "a hook around the engine",
      (ctrl, _) => ctrl.register_hook(WtwForwards::{ engine: wtw_engine(), }),
      ["row: refused", "at the engine: an answer"],
    ),
    (
      "the engine as a hook",
      (ctrl, _) => ctrl.register_hook(wtw_engine()),
      ["row: refused", "at the engine: an answer"],
    ),
    (
      "the engine, then a hook",
      (ctrl, hook) => {
        wtw_engine().attach(ctrl)
        ctrl.register_hook(hook)
      },
      ["at the engine: no answer", "row: refused", "at the hook"],
    ),
    (
      "a hook, then the engine",
      (ctrl, hook) => {
        ctrl.register_hook(hook)
        wtw_engine().attach(ctrl)
      },
      [
        "at the hook, row: refused", "at the hook", "at the engine: no answer", "row: done",
      ],
    ),
  ]
  let seen : Array[String] = []
  let wanted : Array[String] = []
  wtw_on_both("wtw_whose", async fn(db, on) {
    for way in ways {
      let app = WtwApp::new(db, hooks=way.1)
      ignore(db.execute("DELETE FROM \"_ScheduledTrigger_\"", []))
      ignore(app.dispatch(_ => ()))
      let told : Array[String] = []
      app.compute.val = async fn(ctx) raise @runtime.RuntimeError {
        app.timer.val = async fn(_ctx) noraise {
          for _ in 0..<20 {
            @async.pause()
          }
          if way.0 == "a hook, then the engine" {
            told.push("at the hook, \{wtw_use(ctx, "row")}")
          }
          told.push("at the hook")
        }
        app.stop.hold = "INSERT INTO \"_ScheduledTrigger_\""
        app.stop.hold_after = false
        @async.with_task_group(async fn(group) {
          group.spawn_bg(() => ctx.schedule_timer(host_id=None, due_at_ms=5L))
          app.stop.waiting.acquire()
          let before = told.length()
          group.spawn_bg(() => told.push(wtw_use(ctx, "row")))
          for _ in 0..<20 {
            @async.pause()
          }
          let answer = if told.length() == before {
            "no answer"
          } else {
            "an answer"
          }
          told.push("at the engine: \{answer}")
          app.stop.go_on.release()
        }) catch {
          err => raise @runtime.RuntimeError::Unsupported(err.to_string())
        }
      }
      let failure = app.failure(async fn(w) {
        ignore(w.create_fact("Tag", Map([("name", wtw_text(way.0))])))
      })
      ignore(db.execute("DELETE FROM \"Out\"", []))
      seen.push(
        "\{on}, \{way.0}: \{told.join("; ")}; \{wtw_timers(db)} timer, failure \{failure}",
      )
      wanted.push("\{on}, \{way.0}: \{way.2.join("; ")}; 1 timer, failure none")
    }
  })
  assert_eq(seen.join("\n"), wanted.join("\n"))
}

///|
/// A context is made with hooks that no controller has registered: they are the application's.
async test "a timer: the context around a hook that nobody registered is refused" {
  let seen : Array[String] = []
  wtw_on_both("wtw_bare", async fn(db, on) {
    let app = WtwApp::new(db)
    let cap = @kernel.Cap::mint()
    let writer = app.ctrl.schema
      .resolved_bindings()
      .iter()
      .find_first(b => b.computation_id() == "writer")
      .unwrap()
    let told : Array[String] = []
    let hook : WtwTimers = {
      code: Ref(async fn(_ctx) noraise {
        for _ in 0..<20 {
          @async.pause()
        }
        told.push("the hook has ended")
      }),
    }
    @driver.with_transaction(cap, db, async fn(tx) {
      let ctx = @runtime.ComputationContext::new(
        cap,
        storage=app.ctrl.storage(cap),
        tx~,
        now_ms=0L,
        hooks=[hook],
        active_owner=Some(@runtime.ComputationOwner::of_binding(writer)),
      )
      @async.with_task_group(async fn(group) {
        group.spawn_bg(() => ctx.schedule_timer(host_id=None, due_at_ms=5L))
        while !told.contains("the hook has ended") {
          @async.pause()
          if told.is_empty() {
            told.push(wtw_use(ctx, "row"))
          }
        }
      })
    })
    seen.push("\{on}: \{told.join(", ")}")
  })
  let each = "row: refused, the hook has ended"
  assert_eq(seen, ["SQLite: \{each}", "PostgreSQL: \{each}"])
}
