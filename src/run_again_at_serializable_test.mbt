// A computation that needs Serializable, come to in a transaction at less, has the whole
// transaction run again, whatever the plan says of the change that woke it. So declaring that it
// needs it changes no value, and what is told after a commit is told once.
//
// On SQLite a connection says it runs at what it was begun with, so that the same happens there
// as on PostgreSQL.

///|
priv struct RasConn {
  inner : &@driver.TransactionConn
  asked : @driver.IsolationLevel
}

///|
impl @driver.TransactionConn for RasConn with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for RasConn with fn isolation(self) {
  self.asked
}

///|
impl @driver.TransactionConn for RasConn with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for RasConn with fn query(self, sql, params) {
  self.inner.query(sql, params)
}

///|
impl @driver.TransactionConn for RasConn with fn execute(self, sql, params) {
  self.inner.execute(sql, params)
}

///|
impl @driver.TransactionConn for RasConn with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for RasConn with fn release_savepoint(self, name) {
  self.inner.release_savepoint(name)
}

///|
impl @driver.TransactionConn for RasConn with fn rollback_to_savepoint(
  self,
  name,
) {
  self.inner.rollback_to_savepoint(name)
}

///|
/// How each transaction ended: `S` or `RC` for one that committed at it, `-` for one rolled back.
priv struct RasDriver {
  inner : &@driver.DatabaseDriver
  ended : Array[String]
  /// run once, after the next rollback
  mut between : (async () -> Unit)?
}

///|
fn RasDriver::over(inner : &@driver.DatabaseDriver) -> RasDriver {
  { inner, ended: [], between: None, }
}

///|
impl @driver.DatabaseDriver for RasDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for RasDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for RasDriver with fn query(self, sql, params) {
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for RasDriver with fn execute(self, sql, params) {
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for RasDriver with fn begin_transaction(
  self,
  isolation,
) {
  let inner = self.inner.begin_transaction(isolation)
  guard inner.dialect() is Sqlite else { return inner }
  let conn : &@driver.TransactionConn = RasConn::{ inner, asked: isolation, }
  conn
}

///|
impl @driver.DatabaseDriver for RasDriver with fn commit(self, tx) {
  let at = if tx.isolation() is Serializable { "S" } else { "RC" }
  self.inner.commit(tx)
  self.ended.push(at)
}

///|
impl @driver.DatabaseDriver for RasDriver with fn rollback(self, tx) {
  self.ended.push("-")
  self.inner.rollback(tx)
  if self.between is Some(run) {
    self.between = None
    run() catch {
      err => raise @driver.DriverError::Unsupported("between: \{err}")
    }
  }
}

///|
impl @driver.DatabaseDriver for RasDriver with fn close(self) {
  self.inner.close()
}

///|
/// What `run` had the transactions end with.
async fn RasDriver::see(self : RasDriver, run : async () -> Unit) -> String {
  self.ended.clear()
  run()
  self.ended.join(" ")
}

///|
/// A computation of `Global(name)`, or of the column `name` of `Item`.
priv struct RasCase {
  name : String
  of_item : Bool
  spec : @core.ComputationSpec
  /// what it is after the facts are there, and after `c`, `d` and `c`
  want : String
}

///|
fn ras_named(name : String) -> @core.BoolExp {
  @core.BoolExp::atom("interaction_name", @core.MatchOp::eq(Json::string(name)))
}

///|
/// That the user of a row, in its column `of`, has dispatched `d`.
fn ras_after_d(of : String) -> @core.BoolExp {
  @core.BoolExp::exists(
    target_entity="Ev",
    join_pairs=[
      @core.KeyEquiJoinPair::new(host_property=of, source_property="user_id"),
    ],
    filter=ras_named("d"),
  )
}

///|
fn ras_rows(record : String, match_exp? : @core.BoolExp) -> @core.DataDepSpec {
  @core.DataDepSpec::new(
    record,
    RecordDep(record_name=record, attribute_query=[], match_exp~),
  )
}

///|
fn ras_custom(
  name : String,
  data_deps : Array[@core.DataDepSpec],
) -> @core.ComputationSpec {
  Custom(@core.CustomComputationSpec::new(name~, data_deps~))
}

///|
/// The event rows of `c`, and more that only other rows tell: they do not compile, so there is
/// nothing to run again.
fn ras_refused() -> Array[RasCase] {
  let of_c = ras_rows("Ev", match_exp=ras_named("c"))
  let after_d = ras_rows("Item", match_exp=ras_after_d("code"))
  let both = @core.BoolExp::and_(ras_named("c"), ras_after_d("user_id"))
  let case = (name, of_item, data_deps) => RasCase::{
    name,
    of_item,
    spec: ras_custom(name, data_deps),
    want: "",
  }
  [
    case("other_row", false, [of_c, after_d]),
    case("other_row_of_item", true, [of_c, after_d]),
    case("view", false, [of_c, ras_rows("AfterD")]),
    case("same_row", false, [ras_rows("Ev", match_exp=both)]),
  ]
}

///|
/// The event rows of `c`, and links.
fn ras_cases() -> Array[RasCase] {
  let of_c = ras_rows("Ev", match_exp=ras_named("c"))
  let dictionary = (name, record) => {
    @core.ComputationSpec::RealDictionary(
      @core.DictionaryComputationSpec::new(
        dictionary_name=name,
        callback_name=name,
        data_deps=[ras_rows(record)],
      ),
    )
  }
  let count = (record, callback) => {
    @core.ComputationSpec::Count(
      @core.CountSpec::new(record_name=record, callback_name=callback),
    )
  }
  let case = (name, spec, want) => RasCase::{
    name,
    of_item: false,
    spec,
    want,
  }
  [
    case("only_c", ras_custom("only_c", [of_c]), "0 1 1 2"),
    {
      name: "of_item",
      of_item: true,
      spec: ras_custom("of_item", [of_c]),
      want: "0,0 1,1 1,1 2,2",
    },
    case("links", count("HostItem", None), "2 2 2 2"),
    case("links_asked", count("HostItem", Some("any")), "2 2 2 2"),
    case("tags", count("ItemTag", None), "1 1 1 1"),
    case("links_dep", dictionary("links_dep", "HostItem"), "2 2 2 2"),
  ]
}

///|
/// What each of `cases` is after every step, and how the transactions of `c`, `d`, `c` ended.
async fn ras_values(
  db : &@driver.DatabaseDriver,
  cases : Array[RasCase],
  merged : Bool,
  serializable : Bool,
) -> (Array[String], String) {
  let text = name => @core.Property::string(name, nullable=true)
  let entities = [
    @core.Entity::new("Host", properties=[text("name")]),
    @core.Entity::new(
      "Item",
      properties=[
        text("code"),
        ..cases
        .filter(c => c.of_item)
        .map(c => @core.Property::int(c.name, nullable=true)),
      ],
    ),
    @core.Entity::new("Other", properties=[text("code")]),
    @core.Entity::new("Tag", properties=[text("name")]),
    @core.Entity::new("Ev", properties=[
      @core.Property::string("interaction_name"),
      text("user_id"),
      text("payload_json"),
      @core.Property::int("created_at", nullable=true),
    ]),
    @core.Entity::filtered(
      "AfterD",
      base_entity="Item",
      match_exp=ras_after_d("code"),
    ),
  ]
  if merged {
    entities.push(
      @core.Entity::merged("Either", input_entities=["Item", "Other"], common_properties=[
        text("code"),
      ]),
    )
  }
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "ras",
      entities~,
      relations=[
        @core.Relation::new(
          name=Some("HostItem"),
          source="Host",
          source_property="items",
          target="Item",
          target_property="host",
          cardinality=OneToMany,
        ),
        @core.Relation::new(
          name=Some("ItemTag"),
          source="Item",
          source_property="tags",
          target="Tag",
          target_property="items",
          cardinality=ManyToMany,
        ),
      ],
      dictionaries=cases
        .filter(c => !c.of_item)
        .map(c => @core.RealDictionary::new(c.name, @core.ScalarType::Int)),
      interactions=["c", "d"].map(name => {
        @core.Interaction::public(
          name~,
          action=@core.Action::new(name),
          event_entity_name="Ev",
        )
      }),
      computation_bindings=cases.map(c => {
        @core.ComputationBinding::new(
          id=Some(c.name),
          target=if c.of_item {
            Property(record="Item", property=c.name)
          } else {
            Global(c.name)
          },
          spec=c.spec,
          requires_serializable=serializable,
        )
      }),
    ),
  ])
  let driver = RasDriver::over(db)
  let callbacks = @computations.ComputationCallbacks::new()
  let rows = (deps : @computations.ResolvedDataDeps) => {
    let mut n = 0L
    for name in deps.keys() {
      if deps.get(name) is Some(Records(found)) {
        n += found.length().to_int64()
      }
    }
    @driver.SqlValue::Int(n)
  }
  callbacks.register_count_predicate("any", _row => true)
  for c in cases {
    callbacks.register_custom_handlers(
      c.name,
      @computations.CustomComputationHandlers::new(
        compute_full=Some((_ctx, _host, deps) => Value(rows(deps))),
      ),
    )
    callbacks.register_dictionary_compute(c.name, (_ctx, deps) => rows(deps))
  }
  let ctrl = @computations.new_controller(
    schema,
    driver,
    callbacks=Some(callbacks),
  )
  ctrl.setup()
  let seen : Array[Array[String]] = cases.map(_c => [])
  let look = async fn() {
    for i, c in cases {
      let values = if c.of_item {
        ctrl.find_records("Item").map(row => row.get(c.name))
      } else {
        [ctrl.get_global_value(c.name)]
      }
      seen[i].push(
        values
        .map(v => if v is Some(Int(n)) { n.to_string() } else { "-" })
        .join(","),
      )
    }
  }
  let w = ctrl.test_writer(@test_support.TestCap::mint())
  let _ = w.create_fact("Host", Map([("id", Text("h"))]))
  let _ = w.create_fact("Tag", Map([("id", Text("t"))]))
  for id in ["i1", "i2"] {
    let _ = w.create_fact("Item", Map([("id", Text(id)), ("code", Text("u"))]))
    let _ = w.create_relation("HostItem", "h", id)
  }
  let _ = w.create_relation("ItemTag", "i1", "t")
  look()
  let ended : Array[String] = []
  for name in ["c", "d", "c"] {
    ended.push(
      driver.see(async fn() {
        let _ = ctrl.dispatch(
          name,
          @runtime.InteractionContext::new(user_id=Some("u")),
        )
      }),
    )
    look()
  }
  (seen.map(values => values.join(" ")), ended.join(", "))
}

///|
async test "a computation gives the same whether it is declared to need Serializable or not (SQLite)" {
  let wrong : Array[String] = []
  for c in ras_cases() {
    for merged in [false, true] {
      for serializable in [false, true] {
        let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
        let (seen, ended) = ras_values(db, [c], merged, serializable)
        db.close()
        // Each dispatch wakes those that read event rows; the plan knows of `c` only.
        let ends = if !serializable ||
          c.want == "2 2 2 2" ||
          c.want == "1 1 1 1" {
          "RC, RC, RC"
        } else {
          "S, - S, S"
        }
        if seen != [c.want] || ended != ends {
          wrong.push(
            "\{c.name} merged=\{merged} serializable=\{serializable}: \{seen[0]}, not \{c.want}; \{ended}, not \{ends}",
          )
        }
      }
    }
  }
  assert_eq(wrong, [])
}

///|
async test "a computation of what only other rows tell does not compile, whether it is declared to need Serializable or not" {
  let compiled : Array[String] = []
  for c in ras_refused() {
    for merged in [false, true] {
      for serializable in [false, true] {
        let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
        try {
          let _ = ras_values(db, [c], merged, serializable)
          compiled.push(
            "\{c.name} merged=\{merged} serializable=\{serializable}",
          )
        } catch {
          @core.SchemaError::InvalidComputation(detail~, ..) =>
            assert_true(detail.contains("Exists of 'Ev'"))
          err => raise err
        }
        db.close()
      }
    }
  }
  assert_eq(compiled, [])
}

///|
async test "a computation gives the same whether it is declared to need Serializable or not (PostgreSQL)" {
  let cases = ras_cases()
  for merged in [false, true] {
    for serializable in [false, true] {
      let (seen, ended) = @driver.with_isolated_pg_db(
        "ras",
        max_connections=4,
        async fn(pg) { ras_values(pg, cases, merged, serializable) },
      )
      assert_eq(seen, cases.map(c => c.want))
      assert_eq(ended, if serializable { "S, - S, S" } else { "RC, RC, RC" })
    }
  }
}

///|
/// A handle of the application that is run for every event row, whatever its binding says.
priv struct RasHandle {
  id : String
  runs : Ref[Int32]
}

///|
impl @runtime.ComputationHandle for RasHandle with fn id(self) {
  self.id
}

///|
impl @runtime.ComputationHandle for RasHandle with fn target(_self) {
  Global("g")
}

///|
impl @runtime.ComputationHandle for RasHandle with fn kind(_self) {
  DataBased
}

///|
impl @runtime.ComputationHandle for RasHandle with fn data_dep_sources(_self) {
  ["_InteractionEvent_"]
}

///|
impl @runtime.ComputationHandle for RasHandle with fn event_dep_sources(_self) {
  []
}

///|
impl @runtime.ComputationHandle for RasHandle with fn plan_incremental(
  _self,
  _event,
) {
  FullRecompute("event")
}

///|
impl @runtime.ComputationHandle for RasHandle with fn resolve_target_ids(
  _self,
  _ctx,
  _event,
) {
  []
}

///|
impl @runtime.ComputationHandle for RasHandle with fn compute_full(
  self,
  _ctx,
  _host,
) {
  self.runs.val += 1
  Value(Int(0L))
}

///|
impl @runtime.ComputationHandle for RasHandle with fn compute_incremental(
  _self,
  _ctx,
  _event,
  _host,
  _last,
) {
  Skip
}

///|
impl @runtime.ComputationHandle for RasHandle with fn apply_event(
  _self,
  _ctx,
  _event,
  _host,
  _last,
) {
  Skip
}

///|
#derive(Eq)
priv enum RasMaker {
  BuiltIn
  Engine
  Application
}

///|
/// How the transactions of `a` and `b` ended and how often the computation ran in each, then `b`
/// without retries, and in a business transaction at ReadCommitted.
async fn ras_heard(
  db : &@driver.DatabaseDriver,
  maker : RasMaker,
  data_deps : Array[@core.DataDepSpec],
) -> String {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "ras_heard",
      dictionaries=[@core.RealDictionary::new("g", @core.ScalarType::Int)],
      interactions=["a", "b"].map(name => {
        @core.Interaction::public(name~, action=@core.Action::new(name))
      }),
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("x"),
          target=Global("g"),
          spec=Custom(
            @core.CustomComputationSpec::new(
              name="x",
              data_deps~,
              async_config=if maker == Engine {
                Some(@core.AsyncConfig::new())
              } else {
                None
              },
            ),
          ),
          requires_serializable=true,
        ),
      ],
    ),
  ])
  let driver = RasDriver::over(db)
  let runs = Ref(0)
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_custom_handlers(
    "x",
    @computations.CustomComputationHandlers::new(
      compute_full=Some((_ctx, _host, _deps) => {
        runs.val += 1
        Value(Int(0L))
      }),
    ),
  )
  let ctrl = @computations.new_controller(
    schema,
    driver,
    callbacks=Some(callbacks),
  )
  match maker {
    BuiltIn => ()
    Engine => {
      let tasks = @axiom.AsyncComputationEngine::new()
      tasks.register(
        @axiom.AsyncComputationDef::new(
          "x",
          Global("g"),
          data_dep_sources=["_InteractionEvent_"],
          compute=(_ctx, _host) => {
            runs.val += 1
            Async(args=Json::null(), freshness_key=None)
          },
          async_return=(_ctx, _result, _args) => Value(Int(0L)),
        ),
      )
      tasks.attach(ctrl)
    }
    Application =>
      ctrl.register_custom_computation_factory("x", (id, _target, _spec) => {
        (RasHandle::{ id, runs, } : &@runtime.ComputationHandle)
      })
  }
  ctrl.setup()
  let seen : Array[String] = []
  let see = async fn(name : String, options : @runtime.DispatchOptions) {
    runs.val = 0
    let ended = driver.see(async fn() {
      let _ = ctrl.dispatch(name, @runtime.InteractionContext::new(), options~)
    })
    seen.push("\{ended} ran \{runs.val}")
  }
  see("a", @runtime.DispatchOptions::default())
  see("b", @runtime.DispatchOptions::default())
  see("b", @runtime.DispatchOptions::new(max_retries=0))
  let refused = try {
    let _ = ctrl.run_in_business_transaction(
      @runtime.BusinessTransactionOptions::new(isolation=ReadCommitted),
      async fn(bt) {
        let _ = bt.dispatch("b", @runtime.InteractionContext::new())
      },
    )
    "ran"
  } catch {
    @runtime.RuntimeError::InsufficientIsolation(
      required=Serializable,
      actual=ReadCommitted,
      ..
    ) => "refused"
    err => raise err
  }
  seen.push(refused)
  seen.join("; ")
}

///|
/// The plan foresees none, one or both of `a` and `b`; the computation runs once, at Serializable.
async fn ras_every_hearing(
  db : async (async (&@driver.DatabaseDriver) -> String) -> String,
) -> Unit {
  let rows = ras_rows("_InteractionEvent_")
  let of_a = ras_rows("_InteractionEvent_", match_exp=ras_named("a"))
  let column = @core.DataDepSpec::new(
    "d",
    PropertyDep(property_path="_InteractionEvent_.interaction_name"),
  )
  let known = "S ran 1"
  let not_known = "- S ran 1"
  let cases : Array[
    (String, RasMaker, Array[@core.DataDepSpec], String, String),
  ] = [
    ("rows", BuiltIn, [rows], known, known),
    ("rows of a", BuiltIn, [of_a], known, not_known),
    ("a column", BuiltIn, [column], not_known, not_known),
    ("an engine, undeclared", Engine, [], not_known, not_known),
    ("the application, undeclared", Application, [], not_known, not_known),
  ]
  for case in cases {
    let (label, maker, deps, a, b) = case
    let seen = db(async fn(db) { ras_heard(db, maker, deps) })
    assert_eq((label, seen), (label, "\{a}; \{b}; \{b}; refused"))
  }
}

///|
async test "however a computation listens, it runs once and at Serializable (SQLite)" {
  ras_every_hearing(async fn(run) {
    let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    let seen = run(db)
    db.close()
    seen
  })
}

///|
async test "however a computation listens, it runs once and at Serializable (PostgreSQL)" {
  ras_every_hearing(async fn(run) {
    @driver.with_isolated_pg_db("rash", max_connections=4, async fn(pg) {
      run(pg)
    })
  })
}

///|
/// A column a new row has computed, and the end of an external process.
async fn ras_more_ways(db : &@driver.DatabaseDriver) -> Unit {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "ras_ways",
      entities=[
        @core.Entity::new("Row", properties=[
          @core.Property::int("own", nullable=true),
        ]),
        @core.Entity::new("Job", properties=[
          @core.Property::string("status", nullable=true),
          @core.Property::int(
            "fence",
            default_value=Some(@core.DefaultValueSpec::literal(Json::number(0))),
          ),
        ]),
      ],
      dictionaries=[@core.RealDictionary::new("paid", @core.ScalarType::Int)],
      interactions=[
        @core.Interaction::internal(
          name="queue",
          action=@core.Action::new("queue"),
        ),
      ],
      external_processes=[
        @core.ExternalProcessSpec::new(
          name="pay",
          host_entity="Job",
          attempt_fence_property="fence",
          outbox_topic="pay",
          state_property=Some("status"),
          trigger_state=Some("queued"),
          co_owned_properties=["status"],
          on_completed=[
            @core.FieldPatchSpec::new(
              property="status",
              expr=Literal(@core.JsonLiteral::new(Json::string("paid"))),
            ),
          ],
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          target=Property(record="Row", property="own"),
          spec=Custom(@core.CustomComputationSpec::new(name="own")),
          requires_serializable=true,
        ),
        @core.ComputationBinding::new(
          id=Some("paid"),
          target=Global("paid"),
          spec=Count(
            @core.CountSpec::new(
              record_name="Job",
              match_exp=Some(
                @core.BoolExp::atom(
                  "status",
                  @core.MatchOp::eq(Json::string("paid")),
                ),
              ),
            ),
          ),
          requires_serializable=true,
        ),
      ],
    ),
  ])
  let driver = RasDriver::over(db)
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_custom_handlers(
    "own",
    @computations.CustomComputationHandlers::new(
      compute_full=Some((_ctx, _host, _deps) => Value(Int(7L))),
    ),
  )
  let managed = @axiom.new_managed_controller(
    schema,
    driver,
    callbacks=Some(callbacks),
  )
  let ctrl = managed.controller
  ctrl.register_action("queue", async fn(writer, _ctx) {
    let _ = writer.create_fact("Job", Map([("id", Text("j"))]))
    let _ = writer.update_fact(
      "Job",
      And(scn_id("j"), Eq("fence", Int(0L))),
      Map([("status", Text("queued"))]),
    )
  })
  managed.setup()
  let w = ctrl.test_writer(@test_support.TestCap::mint())
  assert_eq(
    driver.see(async fn() { let _ = w.create_fact("Row", Map([])) }),
    "- S",
  )
  assert_true(ctrl.find_records("Row")[0].get("own") is Some(Int(7L)))
  let _ = managed.dispatch_internal("queue", @runtime.InteractionContext::new())
  let fence = scn_int(ctrl.find_records("Job")[0].get("fence"))
  let ended = driver.see(async fn() {
    let _ = @async_computations.settle_external_process(
      ctrl,
      "pay",
      "j",
      fence,
      Completed(Map([])),
    )
  })
  assert_eq(ended, "- S")
  assert_true(ctrl.get_global_value("paid") is Some(Int(1L)))
}

///|
async test "a new row and the end of an external process are run again at Serializable (SQLite)" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  ras_more_ways(db)
  db.close()
}

///|
async test "a new row and the end of an external process are run again at Serializable (PostgreSQL)" {
  @driver.with_isolated_pg_db("rasw", max_connections=4, async fn(pg) {
    ras_more_ways(pg)
  })
}

///|
/// `other` is no matter to the declaration of `heard`, and has it run all the same.
async fn ras_told_once(db : &@driver.DatabaseDriver) -> Unit {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "ras_told",
      dictionaries=[@core.RealDictionary::new("heard", @core.ScalarType::Int)],
      interactions=[
        @core.Interaction::public(
          name="other",
          action=@core.Action::new("other"),
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("heard"),
          target=Global("heard"),
          spec=Custom(
            @core.CustomComputationSpec::new(name="heard", data_deps=[
              ras_rows("_InteractionEvent_", match_exp=ras_named("hear")),
            ]),
          ),
          requires_serializable=true,
        ),
      ],
    ),
  ])
  let driver = RasDriver::over(db)
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_custom_handlers(
    "heard",
    @computations.CustomComputationHandlers::new(
      compute_full=Some((_ctx, _host, _deps) => Value(Int(0L))),
    ),
  )
  let ctrl = @computations.new_controller(
    schema,
    driver,
    callbacks=Some(callbacks),
  )
  let told : Array[String] = []
  let asks_again = Ref(false)
  let tell = fn(what : String) -> Unit raise @runtime.RuntimeError {
    told.push(what)
    if asks_again.val {
      raise RequireSerializableRetry(reason="after the commit")
    }
  }
  ctrl.register_post_commit("other", _ctx => {
    tell("post-commit")
    None
  })
  ctrl.register_record_mutation_side_effect(
    @core.RecordMutationSideEffect::new(
      name="told",
      record_name="_InteractionEvent_",
      handler_name="told",
    ),
    (_ctx, _event) => {
      tell("side effect")
      None
    },
  )
  ctrl.setup()
  for again in [false, true] {
    asks_again.val = again
    told.clear()
    let ended = driver.see(async fn() {
      let done = ctrl.dispatch("other", @runtime.InteractionContext::new())
      assert_eq(done.attempts, 2)
    })
    assert_eq((again, ended), (again, "- S"))
    assert_eq((again, told), (again, ["post-commit", "side effect"]))
    assert_eq(
      ctrl.find_records("_InteractionEvent_").length(),
      if again {
        2
      } else {
        1
      },
    )
  }
}

///|
async test "what is told after a commit is told once, and does not have it run again (SQLite)" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  ras_told_once(db)
  db.close()
}

///|
async test "what is told after a commit is told once, and does not have it run again (PostgreSQL)" {
  @driver.with_isolated_pg_db("rast", max_connections=4, async fn(pg) {
    ras_told_once(pg)
  })
}

///|
/// A sequence is told of the rows that have a number before it gives any, and moves its counter
/// past them: rows that a computation makes with their number, and those there at the setup.
async fn ras_rows_with_a_number(db : &@driver.DatabaseDriver) -> Unit {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "ras_numbers",
      entities=[
        @core.Entity::new("Src", properties=[
          @core.Property::string("book"),
          @core.Property::int("of"),
        ]),
        @core.Entity::new(
          "Page",
          properties=[
            @core.Property::string("book"),
            @core.Property::int("no", nullable=true),
            @core.Property::int("n", nullable=true),
          ],
          constraints=[@core.UniqueConstraint::new("page_no", ["book", "no"])],
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          target=Property(record="Page", property="no"),
          spec=ScopedSequence(
            @core.ScopedSequenceSpec::new(
              name="no",
              scope=[ScalarScope(name="book", scalar_type=String, path="book")],
              allow_manual_value=true,
            ),
          ),
          requires_serializable=true,
        ),
        @core.ComputationBinding::new(
          target=Property(record="Page", property="n"),
          spec=Count(@core.CountSpec::new(record_name="Src")),
          join_key=Some(
            KeyEquiJoin(pairs=[
              @core.KeyEquiJoinPair::new(
                host_property="book",
                source_property="book",
              ),
              @core.KeyEquiJoinPair::new(
                host_property="no",
                source_property="of",
              ),
            ]),
          ),
          auto_create_host=true,
        ),
      ],
    ),
  ])
  let start = async fn() {
    let driver = RasDriver::over(db)
    let rt = @axiom.new_managed_controller(schema, driver)
    let setup = driver.see(async fn() { rt.setup() })
    (driver, rt.controller.test_writer(@test_support.TestCap::mint()), setup)
  }
  let (driver, w, empty) = start()
  let made = driver.see(async fn() {
    let _ = w.create_fact("Src", Map([("book", Text("a")), ("of", Int(7L))]))
  })
  let (_, _, there) = start()
  assert_eq((empty.has_suffix("- S"), made), (false, "- S"))
  assert_true(there.has_suffix("- S"), msg=there)
}

///|
async test "a sequence is told of the rows that have a number at Serializable (SQLite)" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  ras_rows_with_a_number(db)
  db.close()
}

///|
async test "a sequence is told of the rows that have a number at Serializable (PostgreSQL)" {
  @driver.with_isolated_pg_db("rasn", max_connections=4, async fn(pg) {
    ras_rows_with_a_number(pg)
  })
}

///|
/// An asynchronous computation of one column whose binding names no id: when its task is made, and
/// when the result is written.
async fn ras_async_column(db : &@driver.DatabaseDriver) -> Unit {
  let target : @core.BindingTarget = Property(record="Row", property="own")
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "ras_async",
      entities=[
        @core.Entity::new("Row", properties=[
          @core.Property::int("own", nullable=true),
        ]),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          target~,
          spec=Custom(
            @core.CustomComputationSpec::new(
              name="own",
              async_config=Some(@core.AsyncConfig::new()),
            ),
          ),
          requires_serializable=true,
        ),
      ],
    ),
  ])
  let driver = RasDriver::over(db)
  let ctrl = @computations.new_controller(schema, driver)
  let tasks = @axiom.AsyncComputationEngine::new()
  tasks.register(
    @axiom.AsyncComputationDef::new(
      "own",
      Property(entity="Row", property="own"),
      data_dep_sources=[],
      compute=(_ctx, _host) => Async(args=Json::null(), freshness_key=None),
      async_return=(_ctx, _result, _args) => Value(Int(7L)),
    ),
  )
  tasks.attach(ctrl)
  ctrl.setup()
  let w = ctrl.test_writer(@test_support.TestCap::mint())
  let made = driver.see(async fn() { let _ = w.create_fact("Row", Map([])) })
  assert_eq(made, "- S")
  let _ = tasks.complete_task_as_worker(db, "own", 1L, Json::null())
  let written = driver.see(async fn() {
    assert_true(tasks.handle_async_return(ctrl, "own", 1L) is Applied(..))
  })
  assert_eq(written, "- S")
  assert_true(ctrl.find_records("Row")[0].get("own") is Some(Int(7L)))
}

///|
async test "an asynchronous column without an id is run again at Serializable (SQLite)" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  ras_async_column(db)
  db.close()
}

///|
async test "an asynchronous column without an id is run again at Serializable (PostgreSQL)" {
  @driver.with_isolated_pg_db("rasa", max_connections=4, async fn(pg) {
    ras_async_column(pg)
  })
}

///|
/// A callback of the application may ask for `Serializable` as well. Once it has it, asking again
/// is counted as any other retry, so that it comes to an end.
async fn ras_asks_for_ever(db : &@driver.DatabaseDriver) -> Unit {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new("ras_asks", interactions=[
      @core.Interaction::public(name="ask", action=@core.Action::new("ask")),
    ]),
  ])
  let driver = RasDriver::over(db)
  let ctrl = @computations.new_controller(schema, driver)
  let mut runs = 0
  ctrl.register_action("ask", (_writer, _ctx) => {
    runs += 1
    raise @runtime.RuntimeError::RequireSerializableRetry(reason="again")
  })
  ctrl.setup()
  let cases : Array[(@driver.IsolationLevel, Int32, Int32)] = [
    (ReadCommitted, 0, 2),
    (ReadCommitted, 2, 4),
    (Serializable, 0, 1),
    (Serializable, 2, 3),
  ]
  for case in cases {
    let (isolation, max_retries, expected) = case
    runs = 0
    let told = try {
      let _ = ctrl.dispatch(
        "ask",
        @runtime.InteractionContext::new(),
        options=@runtime.DispatchOptions::new(isolation~, max_retries~, retry_backoff_ms=[]),
      )
      0
    } catch {
      @runtime.RuntimeError::TransactionRetryExhausted(
        attempts~,
        isolation=Serializable,
        ..
      ) => attempts
      err => raise err
    }
    assert_eq((max_retries, runs, told), (max_retries, expected, expected))
  }
  assert_eq(ctrl.find_records("_InteractionEvent_").length(), 0)
}

///|
async test "asking for Serializable again when it is there already is counted as a retry (SQLite)" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  ras_asks_for_ever(db)
  db.close()
}

///|
async test "asking for Serializable again when it is there already is counted as a retry (PostgreSQL)" {
  @driver.with_isolated_pg_db("rasf", max_connections=4, async fn(pg) {
    ras_asks_for_ever(pg)
  })
}

///|
/// `take` makes a box, once for each key, and not where there is one already if `only_one`. Its
/// caller asks for `ReadCommitted`, and the count of the boxes needs `Serializable`: it is run
/// again, and each attempt has to be admitted and to look for its key by itself. `between` comes
/// with the same key after the first attempt, and is done before the second.
async fn ras_keyed(
  db : &@driver.DatabaseDriver,
  only_one~ : Bool,
  between~ : String?,
) -> (String, String, Array[Int32]) {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "ras_keyed",
      entities=[
        @core.Entity::new("Box", properties=[@core.Property::string("by")]),
      ],
      dictionaries=[@core.RealDictionary::new("boxes", @core.ScalarType::Int)],
      interactions=[
        @core.Interaction::new(
          name="take",
          visibility=Public,
          action=@core.Action::new("take"),
          conditions=Some(
            @core.Conditions::single(
              @core.Condition::new("may", handler_name=Some("may")),
            ),
          ),
          idempotency=Some(@core.IdempotencySpec::new("payload.key")),
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          target=Global("boxes"),
          spec=Count(@core.CountSpec::new(record_name="Box")),
          requires_serializable=true,
        ),
      ],
    ),
  ])
  let driver = RasDriver::over(db)
  let ctrl = @computations.new_controller(schema, driver)
  let asked = Ref(0)
  let taken = Ref(0)
  ctrl.register_condition("may", async fn(ctx) {
    asked.val += 1
    !only_one || ctx.count("Box") == 0L
  })
  ctrl.register_action("take", async fn(writer, ctx) {
    taken.val += 1
    let _ = writer.create_fact(
      "Box",
      Map([("by", Text(ctx.user_id.unwrap_or("nobody")))]),
    )
  })
  ctrl.setup()
  let take = async fn(who : String) {
    ikw_said(() => {
      ctrl.dispatch(
        "take",
        @runtime.InteractionContext::new(
          user_id=Some(who),
          payload=Map([("key", Text("k"))]),
        ),
        options=@runtime.DispatchOptions::new(
          isolation=ReadCommitted,
          max_retries=0,
        ),
      )
    })
  }
  if between is Some(who) {
    driver.between = Some(async fn() {
      assert_true(take(who).has_prefix("applied"))
    })
  }
  let said = Ref("")
  let ended = driver.see(async fn() { said.val = take("ann") })
  let numbers = [
    asked.val,
    taken.val,
    ctrl.find_records("Box").length(),
    ctrl.find_records("_InteractionEvent_").length(),
    db.query("SELECT * FROM \"_DispatchIdempotency_\"", []).length(),
    scn_int(ctrl.get_global_value("boxes")).to_int(),
  ]
  // Made again, it is still the one that is done.
  let word = said.val.split(" ").to_array()[0].to_owned()
  if word == "applied" && !only_one {
    assert_true(take("ann").has_prefix("replayed"))
    assert_eq(ctrl.find_records("Box").length(), numbers[2])
  }
  (word, ended, numbers)
}

///|
async fn ras_every_keyed(
  on : async (async (&@driver.DatabaseDriver) -> Unit) -> Unit,
) -> Unit {
  // asked, taken; boxes, events, keys, and the count of the boxes
  let cases : Array[(Bool, String?, (String, String, Array[Int32]))] = [
    (false, None, ("applied", "- S", [2, 2, 1, 1, 1, 1])),
    (true, None, ("applied", "- S", [2, 2, 1, 1, 1, 1])),
    // The first attempt found no key; the second one does.
    (false, Some("ann"), ("replayed", "- - S S", [4, 3, 1, 1, 1, 1])),
    // It is no longer admitted, because of what it has done itself.
    (true, Some("ann"), ("AlreadyDone", "- - S -", [4, 3, 1, 1, 1, 1])),
    // The same key of another is another key.
    (true, Some("bob"), ("denied", "- - S -", [4, 3, 1, 1, 1, 1])),
    (false, Some("bob"), ("applied", "- - S S", [4, 4, 2, 2, 2, 2])),
  ]
  for case in cases {
    let (only_one, between, expected) = case
    on(async fn(db) {
      assert_eq(
        (only_one, between, ras_keyed(db, only_one~, between~)),
        (only_one, between, expected),
      )
    })
  }
}

///|
async test "a dispatch with a key that is run again takes effect once and leaves one key (SQLite)" {
  ras_every_keyed(async fn(run) {
    let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    run(db)
    db.close()
  })
}

///|
async test "a dispatch with a key that is run again takes effect once and leaves one key (PostgreSQL)" {
  ras_every_keyed(async fn(run) {
    @driver.with_isolated_pg_db("rask", max_connections=4, async fn(pg) {
      run(pg)
    })
  })
}

///|
/// A condition or a policy that finds it needs Serializable has the whole transaction run again at
/// it, as a computation has: that is told to no caller. Nor is it a failed attempt of a trigger.
async fn ras_admitted_at_serializable(
  db : &@driver.DatabaseDriver,
) -> Unit raise Error {
  let admitted = (name, by) => {
    @core.Interaction::new(
      name~,
      visibility=Public,
      action=@core.Action::new(name),
      conditions=Some(
        @core.Conditions::single(
          @core.Condition::new(
            by,
            handler_name=Some(by),
            violation_code=Some("NO"),
          ),
        ),
      ),
    )
  }
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "ras_admitted",
      entities=[
        @core.Entity::new("Row", properties=[@core.Property::int("n")]),
        @core.Entity::new("Job", properties=[
          @core.Property::int("due_at", nullable=true),
        ]),
      ],
      interactions=[admitted("put", "condition"), admitted("put_by", "policy")],
      scheduled_triggers=[
        @core.ScheduledTriggerSpec::new(
          name="due",
          host_entity="Job",
          due_at_property="due_at",
          target_interaction=Some("put"),
        ),
      ],
    ),
  ])
  let driver = RasDriver::over(db)
  let managed = @axiom.new_managed_controller(
    schema,
    driver,
    clock=@runtime.ManualClock::new(initial_ms=1000L),
  )
  let ctrl = managed.controller
  let asked = Ref(0)
  let acted = Ref(0)
  let mut of_an_engine = false
  let need = (ctx : @runtime.ConditionCheckContext) => {
    asked.val += 1
    if ctx.current_isolation() is ReadCommitted {
      let err = @runtime.RuntimeError::RequireSerializableRetry(reason="so")
      if of_an_engine {
        raise @axiom.AsyncError::Runtime(err)
      }
      raise err
    }
  }
  ctrl.register_condition("condition", ctx => {
    need(ctx)
    true
  })
  ctrl.register_policy_condition("policy", ctx => {
    need(ctx)
    Allow
  })
  for name in ["put", "put_by"] {
    ctrl.register_action(name, async fn(writer, _ctx) {
      acted.val += 1
      let _ = writer.create_fact("Row", Map([("n", Int(1L))]))
    })
  }
  managed.setup()
  let once = @runtime.DispatchOptions::new(max_retries=0)
  for engine in [false, true] {
    of_an_engine = engine
    let see = async fn(run : async () -> String) {
      asked.val = 0
      acted.val = 0
      let rows = ctrl.count("Row")
      let mut told = ""
      let ended = driver.see(async fn() {
        told = run() catch { err => @debug.to_string(err) }
      })
      "\{ended}: \{told}; asked \{asked.val}, acted \{acted.val}, rows \{ctrl.count("Row") - rows}"
    }
    let dispatch = async fn(name : String) {
      let res = ctrl.dispatch(
        name,
        @runtime.InteractionContext::new(),
        options=once,
      )
      "attempts \{res.attempts}"
    }
    let again = "- S: attempts 2; asked 2, acted 1, rows 1"
    assert_eq((engine, see(() => dispatch("put"))), (engine, again))
    assert_eq((engine, see(() => dispatch("put_by"))), (engine, again))
    let in_business = see(async fn() {
      try {
        let _ = ctrl.run_in_business_transaction(
          @runtime.BusinessTransactionOptions::new(isolation=ReadCommitted),
          async fn(bt) {
            let _ = bt.dispatch("put", @runtime.InteractionContext::new())
          },
        )
        "ran"
      } catch {
        InsufficientIsolation(required=Serializable, ..) => "refused"
        err => raise err
      }
    })
    assert_eq(
      (engine, in_business),
      (engine, "-: refused; asked 1, acted 0, rows 0"),
    )
    let writer = ctrl.test_writer(@test_support.TestCap::mint())
    let _ = writer.create_fact("Job", Map([("due_at", Int(500L))]))
    asked.val = 0
    acted.val = 0
    assert_true(managed.drain_due_triggers() is [Fired(..)])
    assert_eq((engine, asked.val, acted.val), (engine, 2, 1))
  }
}

///|
async test "a condition that needs Serializable has the dispatch run again at it" {
  css_on_both("ras_admitted", ras_admitted_at_serializable)
}
