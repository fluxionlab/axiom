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
  /// The next release of a savepoint fails, the next savepoint does.
  mut no_release : Bool
  mut no_savepoint : Bool
  /// Given one by the statement whose answer does not come.
  waiting : @async.Semaphore
  /// The answer to the next savepoint, or to the next release of one, comes late.
  mut late_savepoint : Bool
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
    waiting: @async.Semaphore(1, initial_value=0),
    late_savepoint: false,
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
/// Has the database done what it was asked, the waiting for it can be cancelled before the answer.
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
  statement : async () -> T raise @driver.DriverError,
) -> T raise @driver.DriverError {
  self.stop.seen += 1
  if self.stop.seen != self.stop.at {
    return statement()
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
impl @driver.TransactionConn for WtwTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for WtwTx with fn query(self, sql, params) {
  self.run(() => self.inner.query(sql, params))
}

///|
impl @driver.TransactionConn for WtwTx with fn execute(self, sql, params) {
  self.run(() => self.inner.execute(sql, params))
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
  if self.stop.open.contains(name) {
    self.stop.twice.push(name)
  }
  self.inner.savepoint(name)
  self.stop.open.push(name)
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
  self.inner.release_savepoint(name)
  // It takes those opened after it away too.
  while self.stop.open.pop() is Some(last) && last != name {

  }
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
  compute : Ref[
    async (@runtime.ComputationContext) -> Unit raise @runtime.RuntimeError,
  ]
}

///|
/// Writes a row of the computation that asks for a timer.
priv struct WtwTimers {
  mut asked : Int32
  /// The first time, asks for the dispatch to be run again at a stricter isolation.
  stricter : Bool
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
impl @runtime.RuntimeHook for WtwTimers with fn on_schedule_timer(
  self,
  _tx,
  ctx,
  _request,
) {
  self.asked += 1
  if self.stricter && self.asked == 1 {
    raise @runtime.RuntimeError::RequireSerializableRetry(reason="stricter")
  }
  let row = Map([("name", wtw_text("timer"))])
  ignore(ctx.create_owned_entity("Out", row, []))
}

///|
async fn WtwApp::new(db : &@driver.DatabaseDriver) -> WtwApp {
  let schema = wtw_schema()
  let stop = WtwStop::new()
  let compute : Ref[
    async (@runtime.ComputationContext) -> Unit raise @runtime.RuntimeError,
  ] = Ref(_ => ())
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_custom_handlers(
    "writer",
    @computations.CustomComputationHandlers::new(
      compute_full=Some((_ctx, _host, _deps) => @runtime.ComputationOutput::Skip),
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
  let app : WtwApp = { ctrl, stop, action: _ => (), compute, }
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
    let timers : WtwTimers = { asked: 0, stricter: false, }
    app.ctrl.register_hook(timers)
    // A write inside a write: the hook writes when it is asked for a timer.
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
      (on, app.stop.twice, app.stop.deepest, app.stop.open, timers.asked),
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
    for at_the_end in [false, true] {
      let app = WtwApp::new(db)
      let before = app.number("boxes")
      let written = app.dispatch(async fn(w) {
        if at_the_end {
          app.stop.late_release = true
        } else {
          app.stop.late_savepoint = true
        }
        app.stop.until_waiting(async fn() {
          ignore(w.create_fact("Box", wtw_box("cut off \{at_the_end}")))
        }) catch {
          _ => ()
        }
        ignore(w.create_fact("Box", wtw_box("next \{at_the_end}")))
      })
      // Either way the action goes on; one that had ended has its event.
      let created = written.split(",").to_array().length()
      assert_eq(
        (on, at_the_end, app.stop.twice, app.stop.open, app.astray()),
        (on, at_the_end, [], [], ""),
      )
      assert_eq(app.number("boxes") - before, created.to_double())
      if at_the_end {
        assert_eq((on, created), (on, 2))
      }
    }
  })
}

///|
/// An atomic write has no event; the next update of the row has it in its own. What is kept for
/// that is of the writes that took effect.
async test "a write of an action: what an atomic write keeps for the next update goes with it" {
  wtw_on_both("wtw_atomic", async fn(db, on) {
    let app = WtwApp::new(db)
    ignore(app.fill())
    let column = (property : String) => {
      @storage.AtomicTarget::RecordField(entity="Box", record_id="a", property~)
    }
    let a = @storage.MatchExp::Eq("id", wtw_text("a"))
    let patch = (n : Int64) => Map([("uses", wtw_int(n))])
    app.action = async fn(w) {
      // The second statement is the UPDATE; the first reads the row.
      app.stop.set(2, FailsAfter)
      ignore(w.atomic_increment(column("hits"), wtw_int(5L))) catch {
        _ => ()
      }
      app.stop.set(2, FailsAfter)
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
    assert_eq((on, changed(), app.astray()), (on, [["uses"]], ""))
    // It is still kept after an update and a deletion that failed at the very end.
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
    assert_eq((on, changed(), app.astray()), (on, [["hits", "uses"]], ""))
    assert_true(!app.stop.no_release)
  })
}

///|
/// A write that cannot have a savepoint does not begin, and one whose savepoint is not released is
/// taken back: both are reported, and neither is a reason not to commit what the action does next.
async test "a write of an action: without a savepoint, or without its release, it is not made" {
  wtw_on_both("wtw_refused", async fn(db, on) {
    for of_release in [false, true] {
      let app = WtwApp::new(db)
      let before = app.number("boxes")
      let mut told = ""
      let written = app.dispatch(async fn(w) {
        app.stop.no_savepoint = !of_release
        app.stop.no_release = of_release
        ignore(w.create_fact("Box", wtw_box("not made \{of_release}"))) catch {
          err => told = @debug.to_string(err)
        }
        ignore(w.create_fact("Box", wtw_box("next \{of_release}")))
      })
      let expected = if of_release { "not released" } else { "no savepoint" }
      assert_true(told.contains(expected), msg="\{on}: \{told}")
      assert_eq(
        (on, written, app.number("boxes") - before, app.astray()),
        (on, "Box", 1.0, ""),
      )
    }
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
    let timers : WtwTimers = { asked: 0, stricter: true, }
    app.ctrl.register_hook(timers)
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
      (on, tries, timers.asked, app.number("outs")),
      (on, "2 tries", 2, 1.0),
    )
  })
}
