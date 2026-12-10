# fluxionlab/axiom

<img src="https://raw.githubusercontent.com/fluxionlab/axiom/refs/heads/main/docs/brand/axiom.png" alt="axiom logo" width="112" height="112">

> **Declare invariants, not mutations.** Reactive entity-relation & transactional state engine in MoonBit 1.0, built for humans and AI agents.

`fluxionlab/axiom` compiles declarative `Entity`, `Property`, `Relation`, `RealDictionary`, `Interaction`, Open Schema `SchemaModule` bindings (`ComputationBinding`, `PolicyBinding`), incremental relational IVM `Computation`s, and managed `ExternalProcess` / `_Outbox_` / `_ScheduledTrigger_` ports directly into parameterized SQL and atomic database transactions across **SQLite** (`native` C-FFI `-lsqlite3` & `js` Node 26 `node:sqlite`) and **PostgreSQL** (`native` C-FFI `libpq` & `js` `pg`).

## Architecture Overview

Axiom v2 is organized as a strict acyclic DAG of seven active subpackages unified behind the single top-level `@axiom` facade (`fluxionlab/axiom`), with zero dependency on external signal or UI packages (`@delta` / `@facet`):

| Package | Import Path | Responsibility | Targets |
|---|---|---|---|
| Root facade (`src/`) | `fluxionlab/axiom` | Unified `@axiom` v2 facade (`pub using` re-exports across all 7 active subpackages + `NodeId` / `ComputationNodeId` & `close_driver`) | `native`, `js` |
| `src/core/` | `fluxionlab/axiom/core` | Pure FFI-free immutable Open Schema declarations (`SchemaModule`, `ComputationBinding`, `PolicyBinding`, `Entity`, `Property`, `Decimal`, `CheckConstraint`, `IndexSpec`, `ExternalProcessSpec`, `OutboxSpec`, `ScheduledTriggerSpec`, annotations) & `Schema::compile` 6-pass backward inference (`CompiledSchemaPlan`) | `native`, `js`, `wasm-gc` |
| `src/driver/` | `fluxionlab/axiom/driver` | Async `DatabaseDriver` / `TransactionConn` traits, exact `Decimal` `SqlValue`, advisory locks, typed `DriverError` SQLSTATE classification (`23505`/`23514`/`40001`), SQLite & PostgreSQL drivers (all C-FFI / JS `extern` isolated here) | `native`, `js` |
| `src/storage/` | `fluxionlab/axiom/storage` | `ERStorage` relational compiler (`EntityToTableMap`, readable physical names, `CheckConstraint` & inferred `IndexSpec` DDL, `WITH RECURSIVE` hierarchy queries, SQL window `Retention::Cap`, Keyset pagination, `ExternalBlobStore`, hashed idempotency, `@pii` erasure) | `native`, `js` |
| `src/runtime/` | `fluxionlab/axiom/runtime` | `Controller`, `CompiledSchemaPlan`-driven read-only/replica routing & `TelemetrySink`, static isolation dispatch, 4D `ComputationSourceMap` & `Scheduler`, atomic multi-column patches, `@secret` redaction, `BusinessTransactionScope` (`SAVEPOINT`), injectable `Clock` | `native`, `js` |
| `src/computations/` | `fluxionlab/axiom/computations` | Built-in incremental relational IVM & event-folding handles (`Keyed GroupBy` `Count`/`Summation`/`WeightedSummation`/`Average`/`Every`/`Any`, `Min`/`Max`/`LatestBy`, `Lookup`, `KeyedProjection`, multi-column CAS `RecordStateMachine`, `StateMachine`, `Transform`, `RealTime`, `RealDictionary`, `ScopedSequence` + `reserve_sequence_range`, `Custom`) | `native`, `js` |
| `src/async_computations/` | `fluxionlab/axiom/async_computations` | Managed external-world & time ports: transactional `_Outbox_` (`OutboxEngine` with `FOR UPDATE SKIP LOCKED`), persistent `_ScheduledTrigger_` (`ScheduledTriggerEngine` + `drain_due_triggers`), fenced `ExternalProcessEngine` (`settle_external_process`), and cross-transaction `AsyncComputationEngine` | `native`, `js` |
| `src/migration/` | `fluxionlab/axiom/migration` | Modular online schema migration engine: v2 `_MigrationManifest_`, PostgreSQL `pg_try_advisory_lock`, safe `ALTER COLUMN` promotions, audited `Computation Takeover`, set-based SQL backfill & Keyset batched recomputation, N-1 compatibility & kill-resume | `native`, `js` |

### Core Design Invariants

- **Unidirectional Data Flow & Closed-World Compilation**: `Interaction -> Event -> Computation -> Data`, optimized by `Schema::compile` backward inference (`Auto` unsubscribed `Get` runs zero-write `ReadOnlyQuery`, while subscribed `Get` auto-upgrades to event persistence; `Protected` interactions enforce conjunctive `AND` policies fail-closed).
- **Immutable Open Schemas, Zero Global Registry**: All schema declarations are immutable MoonBit values explicitly composed from independent `SchemaModule`s via `Schema::compile`, eliminating hidden global state and enabling isolated multi-instance execution.
- **Perceus Reference-Counting Discipline (`native`)**: Long-lived graphs (`CompiledSchemaPlan`, `EntityToTableMap`, `ComputationSourceMap`) use arena arrays and integer/string IDs (`NodeId` / `ComputationNodeId`) with zero reference cycles.
- **Integrity vs. Natural-Key Observation**: `UniqueConstraint` and `CheckConstraint` fail and roll back on conflict, whereas `Entity.identity` converges concurrent duplicate observations onto the same record via `ON CONFLICT (...) DO NOTHING` + re-select.

---

## Executable Examples (`@axiom` Facade)

Every example below is a live `mbt check` block compiled and executed by `moon test` on both `--target native` and `--target js`.

### 1. Facade Version, Identifiers & Dialect Helpers

```mbt check
///|
test "readme: version and identifier helpers" {
  inspect(@axiom.version(), content="0.1.0")
  assert_true(@axiom.is_valid_identifier("Order"))
  assert_false(@axiom.is_valid_identifier("123_invalid"))
  assert_eq(@axiom.Dialect::Sqlite.placeholder(1), "?")
  assert_eq(@axiom.Dialect::Postgres.placeholder(2), "$2")
}
```

### 2. Declarative Schema, `Entity.identity` & Atomic Transactional `dispatch`

Declare entities with natural-key `Entity.identity`, integrity `UniqueConstraint`, relations, and guarded `Interaction` actions, then execute inside retryable transactions via `@axiom.Controller`:

```mbt check
///|
async test "readme: declarative schema, identity, and atomic dispatch" {
  let customer = @axiom.Entity::new(
    "Customer",
    properties=[@axiom.Property::string("code")],
    identity=Some(@axiom.EntityIdentity::new("customer_code", ["code"])),
  )
  let order = @axiom.Entity::new(
    "Order",
    properties=[
      @axiom.Property::string("order_no"),
      @axiom.Property::int("amount"),
    ],
    constraints=[@axiom.UniqueConstraint::new("uq_order_no", ["order_no"])],
  )
  let customer_orders = @axiom.Relation::new(
    name=Some("CustomerOrders"),
    source="Customer",
    source_property="orders",
    target="Order",
    target_property="customer",
    cardinality=@axiom.Cardinality::OneToMany,
  )
  let place_order = @axiom.Interaction::new(
    name="placeOrder",
    action=@axiom.Action::new("placeOrder", kind=@axiom.ActionKind::Create),
    conditions=Some(
      @axiom.Conditions::single(
        @axiom.Condition::new("positive_amount", handler_name=Some("pos_amt")),
      ),
    ),
  )

  let schema = @axiom.Schema::new(
    entities=[customer, order],
    relations=[customer_orders],
    interactions=[place_order],
  )
  let db = @axiom.SqliteDriver::open_memory()
  let ctrl = @axiom.Controller::new(schema, db)

  ctrl.register_condition("pos_amt", fn(cctx) {
    match cctx.interaction_ctx.payload.get("amount") {
      Some(@axiom.SqlValue::Int(v)) => v > 0L
      _ => false
    }
  })
  ctrl.register_action("placeOrder", async fn(wctx, ictx) {
    let cid = ictx.payload.get("customer_id").unwrap().as_text().unwrap()
    let ono = ictx.payload.get("order_no").unwrap().as_text().unwrap()
    let amt = ictx.payload.get("amount").unwrap().as_int().unwrap()
    let ord = wctx.create_fact(
      "Order",
      Map([
        ("order_no", @axiom.SqlValue::Text(ono)),
        ("amount", @axiom.SqlValue::Int(amt)),
      ]),
    )
    let _ = wctx.create_relation("CustomerOrders", cid, ord.id().unwrap())
  })
  ctrl.setup()

  // Entity.identity converges duplicate natural-key inserts to the same record ID
  let c1 = ctrl.create_fact(
    "Customer",
    Map([("code", @axiom.SqlValue::Text("ACME"))]),
  )
  let c2 = ctrl.create_fact(
    "Customer",
    Map([("code", @axiom.SqlValue::Text("ACME"))]),
  )
  assert_eq(c1.id(), c2.id())
  let cust_id = c1.id().unwrap()

  // Admission guard denies non-positive amounts with a structured RuntimeError
  let mut denied = false
  try {
    let _ = ctrl.dispatch(
      "placeOrder",
      @axiom.InteractionContext::new(
        payload=Map([
          ("customer_id", @axiom.SqlValue::Text(cust_id)),
          ("order_no", @axiom.SqlValue::Text("ORD-BAD")),
          ("amount", @axiom.SqlValue::Int(0L)),
        ]),
      ),
    )
  } catch {
    @axiom.RuntimeError::AdmissionDenied(interaction="placeOrder", ..) =>
      denied = true
    _ => ()
  }
  assert_true(denied)

  // Valid dispatch commits atomically and emits RecordMutationEvents
  let res = ctrl.dispatch(
    "placeOrder",
    @axiom.InteractionContext::new(
      payload=Map([
        ("customer_id", @axiom.SqlValue::Text(cust_id)),
        ("order_no", @axiom.SqlValue::Text("ORD-1")),
        ("amount", @axiom.SqlValue::Int(420L)),
      ]),
    ),
  )
  assert_true(@axiom.is_post_commit_phase_complete(res))
  let orders = ctrl.storage.find(db, "Order")
  assert_eq(orders.length(), 1)
  assert_eq(orders[0].get("order_no"), Some(@axiom.SqlValue::Text("ORD-1")))

  @axiom.close_driver(db)
}
```

### 3. Incremental Aggregations, Global `RealDictionary` & `StateMachine`

Register built-in synchronous computations via `@axiom.builtin_computation_registry` so every transaction incrementally converges `Count`, `Summation`, global `RealDictionary`, and event-driven `StateMachine` states:

```mbt check
///|
async test "readme: incremental aggregations and state machine" {
  let customer = @axiom.Entity::new("Customer", properties=[
    @axiom.Property::string("code"),
    @axiom.Property::int(
      "order_count",
      computation=Some(
        @axiom.ComputationSpec::Count(
          @axiom.CountSpec::new(
            record_name="Order",
            property_name=Some("orders"),
          ),
        ),
      ),
    ),
    @axiom.Property::float(
      "total_amount",
      computation=Some(
        @axiom.ComputationSpec::Summation({
          record_name: "Order",
          property_name: Some("orders"),
          value_field: "amount",
          match_exp: None,
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
  ])
  let order_sm = @axiom.StateMachineSpec::new(
    states=[
      @axiom.StateNodeSpec::new("pending"),
      @axiom.StateNodeSpec::new("approved"),
    ],
    initial_state="pending",
    transfers=[
      @axiom.StateTransferSpec::new(
        current="pending",
        next="approved",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.order_id",
        trigger_mutation=@axiom.MutationEventKind::Create,
        trigger_match=Some(
          @axiom.BoolExp::atom(
            "interaction_name",
            @axiom.MatchOp::Eq(Json::string("approveOrder")),
          ),
        ),
      ),
    ],
  )
  let order = @axiom.Entity::new("Order", properties=[
    @axiom.Property::int("amount"),
    @axiom.Property::string(
      "status",
      computation=Some(@axiom.ComputationSpec::StateMachine(order_sm)),
    ),
  ])
  let customer_orders = @axiom.Relation::new(
    name=Some("CustomerOrders"),
    source="Customer",
    source_property="orders",
    target="Order",
    target_property="customer",
    cardinality=@axiom.Cardinality::OneToMany,
  )
  let gmv_count = @axiom.RealDictionary::new(
    "global_order_count",
    @axiom.ScalarType::Int,
    computation=Some(
      @axiom.ComputationSpec::Count(@axiom.CountSpec::new(record_name="Order")),
    ),
  )
  let create_order = @axiom.Interaction::new(
    name="createOrder",
    action=@axiom.Action::new("createOrder", kind=@axiom.ActionKind::Create),
  )
  let approve_order = @axiom.Interaction::new(
    name="approveOrder",
    action=@axiom.Action::new(
      "approveOrder",
      kind=@axiom.ActionKind::Custom("approveOrder"),
    ),
  )

  let schema = @axiom.Schema::new(
    entities=[customer, order],
    relations=[customer_orders],
    dictionaries=[gmv_count],
    interactions=[create_order, approve_order],
  )
  let db = @axiom.SqliteDriver::open_memory()
  let clock = @axiom.ManualClock::new(initial_ms=1700000000000L)
  let registry = @axiom.builtin_computation_registry(schema)
  let ctrl = @axiom.Controller::new(schema, db, clock~, registry~)

  ctrl.register_action("createOrder", async fn(wctx, ictx) {
    let cid = ictx.payload.get("customer_id").unwrap().as_text().unwrap()
    let amt = ictx.payload.get("amount").unwrap().as_int().unwrap()
    let ord = wctx.create_fact(
      "Order",
      Map([("amount", @axiom.SqlValue::Int(amt))]),
    )
    let _ = wctx.create_relation("CustomerOrders", cid, ord.id().unwrap())
  })
  ctrl.register_action("approveOrder", fn(_wctx, _ictx) { () })
  ctrl.setup()

  let cust = ctrl.create_fact(
    "Customer",
    Map([("code", @axiom.SqlValue::Text("M-01"))]),
  )
  let cust_id = cust.id().unwrap()

  let d1 = ctrl.dispatch(
    "createOrder",
    @axiom.InteractionContext::new(
      payload=Map([
        ("customer_id", @axiom.SqlValue::Text(cust_id)),
        ("amount", @axiom.SqlValue::Int(250L)),
      ]),
    ),
  )
  let _ = ctrl.dispatch(
    "createOrder",
    @axiom.InteractionContext::new(
      payload=Map([
        ("customer_id", @axiom.SqlValue::Text(cust_id)),
        ("amount", @axiom.SqlValue::Int(750L)),
      ]),
    ),
  )

  let mut first_order_id = ""
  for m in d1.mutations {
    if m.record_name == "Order" {
      first_order_id = m.record_id
      break
    }
  }
  let _ = ctrl.dispatch(
    "approveOrder",
    @axiom.InteractionContext::new(
      payload=Map([("order_id", @axiom.SqlValue::Text(first_order_id))]),
    ),
  )

  let updated_cust = ctrl
    .find_one(
      "Customer",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(cust_id)),
    )
    .unwrap()
  assert_eq(updated_cust.get("order_count"), Some(@axiom.SqlValue::Int(2L)))
  assert_eq(
    updated_cust.get("total_amount"),
    Some(@axiom.SqlValue::Float(1000.0)),
  )
  assert_eq(
    ctrl.get_global_value("global_order_count"),
    Some(@axiom.SqlValue::Int(2L)),
  )

  let approved_ord = ctrl
    .find_one(
      "Order",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(first_order_id)),
    )
    .unwrap()
  assert_eq(approved_ord.get("status"), Some(@axiom.SqlValue::Text("approved")))

  @axiom.close_driver(db)
}
```

### 4. Open Schema `RecordStateMachine`, Fenced `ExternalProcess` & Transactional `_Outbox_`

Compose independent `SchemaModule`s with `Schema::compile`, coordinate multi-column atomic transitions (`RecordStateMachineSpec`) with managed external async jobs (`ExternalProcessSpec`), claim transactional `_Outbox_` messages, and reject stale worker callbacks via monotonic `attempt_fence` fencing (`settle_external_process`):

```mbt check
///|
async test "readme: open schema record state machine and fenced external process" {
  let job = @axiom.Entity::new("RenderJob", properties=[
    @axiom.Property::string("prompt"),
    @axiom.Property::string("status", nullable=true),
    @axiom.Property::string("reviewer", nullable=true),
    @axiom.Property::string("output_url", nullable=true),
    @axiom.Property::int(
      "attempt_fence",
      default_value=Some(@axiom.DefaultValueSpec::Literal(Json::number(0.0))),
    ),
  ])
  let submit_job = @axiom.Interaction::public(
    name="submitJob",
    action=@axiom.Action::new(
      "submitJob",
      kind=@axiom.ActionKind::Custom("submitJob"),
    ),
  )
  let rsm = @axiom.RecordStateMachineSpec::new(
    state_property="status",
    owned_properties=["reviewer", "output_url"],
    states=[
      @axiom.StateNodeSpec::new("draft"),
      @axiom.StateNodeSpec::new("queued"),
      @axiom.StateNodeSpec::new("completed"),
      @axiom.StateNodeSpec::new("expired"),
    ],
    initial_state="draft",
    transfers=[
      @axiom.RecordStateTransferSpec::new(
        current="draft",
        next="queued",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.job_id",
        trigger_mutation=@axiom.MutationEventKind::Create,
        trigger_match=Some(
          @axiom.BoolExp::atom(
            "interaction_name",
            @axiom.MatchOp::Eq(Json::string("submitJob")),
          ),
        ),
        patch_fields=[
          @axiom.FieldPatchSpec::new(
            property="reviewer",
            expr=@axiom.FieldPatchExpr::EventPath("payload.reviewer"),
          ),
        ],
      ),
    ],
  )
  let ep = @axiom.ExternalProcessSpec::new(
    name="render_media_proc",
    host_entity="RenderJob",
    attempt_fence_property="attempt_fence",
    outbox_topic="media.render",
    state_property=Some("status"),
    trigger_state=Some("queued"),
    input_projection=["prompt", "reviewer"],
    timeout_ms=Some(10000L),
    on_completed=[
      @axiom.FieldPatchSpec::new(
        property="status",
        expr=@axiom.FieldPatchExpr::Literal(Json::string("completed")),
      ),
      @axiom.FieldPatchSpec::new(
        property="output_url",
        expr=@axiom.FieldPatchExpr::OutcomePath("url"),
      ),
    ],
    on_expired=[
      @axiom.FieldPatchSpec::new(
        property="status",
        expr=@axiom.FieldPatchExpr::Literal(Json::string("expired")),
      ),
    ],
  )

  let domain_mod = @axiom.SchemaModule::new("media_domain", entities=[job], interactions=[
    submit_job,
  ])
  let workflow_mod = @axiom.SchemaModule::new(
    "media_workflow",
    computation_bindings=[
      @axiom.ComputationBinding::new(
        id=Some("rsm_render_job"),
        target=@axiom.BindingTarget::Properties(
          record="RenderJob",
          properties=rsm.all_owned_properties(),
        ),
        spec=@axiom.ComputationSpec::RecordStateMachine(rsm),
      ),
    ],
    external_processes=[ep],
  )

  let schema = @axiom.Schema::compile([domain_mod, workflow_mod])
  let db = @axiom.SqliteDriver::open_memory()
  let clock = @axiom.ManualClock::new(initial_ms=1700000000000L)
  let ctrl = @axiom.Controller::new(
    schema,
    db,
    clock~,
    registry=@axiom.builtin_computation_registry(schema),
  )
  let outbox = @axiom.OutboxEngine::new(schema, clock~)
  let triggers = @axiom.ScheduledTriggerEngine::new(schema, clock~)
  let ep_engine = @axiom.ExternalProcessEngine::new(schema, clock~)
  outbox.attach(ctrl)
  triggers.attach(ctrl)
  ep_engine.attach(ctrl)
  ctrl.register_action("submitJob", fn(_wctx, _ictx) { () })
  ctrl.setup()

  let rec = ctrl.create_fact(
    "RenderJob",
    Map([("prompt", @axiom.SqlValue::Text("cinematic sunset"))]),
  )
  let job_id = rec.id().unwrap()

  // Atomic transition draft -> queued increments attempt_fence=1 and writes transactional _Outbox_
  let _ = ctrl.dispatch(
    "submitJob",
    @axiom.InteractionContext::new(
      payload=Map([
        ("job_id", @axiom.SqlValue::Text(job_id)),
        ("reviewer", @axiom.SqlValue::Text("studio_ops")),
      ]),
    ),
  )
  let leased = outbox.claim_outbox_batch(
    db,
    "render-worker-1",
    topic=Some("media.render"),
    limit=10,
  )
  assert_eq(leased.length(), 1)
  assert_true(outbox.ack_outbox(db, leased[0].id, "render-worker-1"))

  // Zombie worker with stale fence is safely ignored without mutating state
  let stale = @axiom.settle_external_process(
    ctrl,
    "render_media_proc",
    job_id,
    99L,
    @axiom.ExternalProcessOutcome::Completed(
      Map([("url", Json::string("https://stale.example/video.mp4"))]),
    ),
  )
  assert_true(stale is @axiom.SettleOutcome::StaleAttemptIgnored(..))

  // Matching attempt_fence=1 settles atomically via declarative FieldPatchSpec AST
  let applied = @axiom.settle_external_process(
    ctrl,
    "render_media_proc",
    job_id,
    1L,
    @axiom.ExternalProcessOutcome::Completed(
      Map([("url", Json::string("https://cdn.example/video.mp4"))]),
    ),
  )
  assert_true(applied is @axiom.SettleOutcome::Applied(..))

  let final_job = ctrl
    .find_one(
      "RenderJob",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(job_id)),
    )
    .unwrap()
  assert_eq(final_job.get("status"), Some(@axiom.SqlValue::Text("completed")))
  assert_eq(
    final_job.get("output_url"),
    Some(@axiom.SqlValue::Text("https://cdn.example/video.mp4")),
  )

  @axiom.close_driver(db)
}
```

### 5. Cross-Transaction `AsyncComputationEngine` & Online V1 → V2 `MigrationEngine`

Combine cross-transaction async task execution (`AsyncComputationEngine`) with manifest-tracked two-stage online schema evolution and default backfilling (`MigrationEngine`):

```mbt check
///|
async test "readme: async computation delivery and V1 to V2 online migration" {
  let async_badge_spec = @axiom.ComputationSpec::Custom({
    name: "async_risk_badge",
    data_deps: [],
    event_deps: [],
    attribute_query: ["amount"],
    use_last_value: false,
    async_config: Some(@axiom.AsyncConfig::new()),
    config: None,
  })
  let order_v1 = @axiom.Entity::new("Order", properties=[
    @axiom.Property::string("order_no"),
    @axiom.Property::int("amount"),
    @axiom.Property::string(
      "risk_badge",
      nullable=true,
      computation=Some(async_badge_spec),
    ),
  ])
  let create_order = @axiom.Interaction::new(
    name="createOrder",
    action=@axiom.Action::new("createOrder", kind=@axiom.ActionKind::Create),
  )

  let schema_v1 = @axiom.Schema::new(entities=[order_v1], interactions=[
    create_order,
  ])
  let db = @axiom.SqliteDriver::open_memory()
  let ctrl_v1 = @axiom.Controller::new(
    schema_v1,
    db,
    registry=@axiom.builtin_computation_registry(schema_v1),
  )
  ctrl_v1.register_action("createOrder", async fn(wctx, ictx) {
    let ono = ictx.payload.get("order_no").unwrap().as_text().unwrap()
    let amt = ictx.payload.get("amount").unwrap().as_int().unwrap()
    let _ = wctx.create_fact(
      "Order",
      Map([
        ("order_no", @axiom.SqlValue::Text(ono)),
        ("amount", @axiom.SqlValue::Int(amt)),
      ]),
    )
  })

  let async_engine = @axiom.AsyncComputationEngine::new()
  async_engine.register(
    @axiom.AsyncComputationDef::new(
      "property:Order.risk_badge",
      @axiom.ComputationTarget::Property(entity="Order", property="risk_badge"),
      data_dep_sources=["Order"],
      compute=fn(_ctx, host_id) {
        match host_id {
          Some(oid) =>
            @axiom.AsyncComputeOutcome::Async(
              args=Json::object(Map([("order_id", Json::string(oid))])),
              freshness_key=None,
            )
          None => @axiom.AsyncComputeOutcome::Skip
        }
      },
      async_return=fn(_rctx, result_opt, _args) {
        match result_opt {
          Some(String(badge)) =>
            @axiom.AsyncReturnApplyResult::Value(@axiom.SqlValue::Text(badge))
          _ => @axiom.AsyncReturnApplyResult::NoOp
        }
      },
    ),
  )
  async_engine.attach(ctrl_v1)

  // Install V1 schema & write baseline _MigrationManifest_
  let migration_engine = @axiom.MigrationEngine::new()
  let setup_res = migration_engine.setup(
    ctrl_v1,
    options=@axiom.SetupMigrationOptions::install(),
  )
  assert_true(setup_res.installed)

  let dispatch_res = ctrl_v1.dispatch(
    "createOrder",
    @axiom.InteractionContext::new(
      payload=Map([
        ("order_no", @axiom.SqlValue::Text("ORD-100")),
        ("amount", @axiom.SqlValue::Int(1200L)),
      ]),
    ),
  )
  let mut order_id = ""
  for m in dispatch_res.mutations {
    if m.record_name == "Order" {
      order_id = m.record_id
      break
    }
  }

  // Worker completes async task out-of-band; Controller applies result & cleans up
  let tasks = async_engine.list_tasks(db, "property:Order.risk_badge")
  assert_eq(tasks.length(), 1)
  assert_eq(
    async_engine.complete_task_as_worker(
      db,
      "property:Order.risk_badge",
      tasks[0].id,
      Json::string("HIGH"),
    ),
    1L,
  )
  assert_eq(
    async_engine.handle_async_return(
      ctrl_v1,
      "property:Order.risk_badge",
      tasks[0].id,
    ),
    @axiom.AsyncReturnOutcome::Applied,
  )
  let cleaned = async_engine.cleanup_async_tasks(ctrl_v1, statuses=[
    @axiom.AsyncTaskStatus::Applied,
  ])
  assert_eq(cleaned[0].removed, 1L)

  // Evolve schema V1 -> V2: add `currency` with default backfill "USD"
  let order_v2 = @axiom.Entity::new("Order", properties=[
    @axiom.Property::string("order_no"),
    @axiom.Property::int("amount"),
    @axiom.Property::string(
      "currency",
      default_value=Some(@axiom.DefaultValueSpec::Literal(Json::string("USD"))),
    ),
    @axiom.Property::string(
      "risk_badge",
      nullable=true,
      computation=Some(async_badge_spec),
    ),
  ])
  let schema_v2 = @axiom.Schema::new(entities=[order_v2], interactions=[
    create_order,
  ])
  let ctrl_v2 = @axiom.Controller::new(
    schema_v2,
    db,
    registry=@axiom.builtin_computation_registry(schema_v2),
  )
  async_engine.attach(ctrl_v2)

  let diff = migration_engine.generate_migration_diff(ctrl_v2)
  let approved = @axiom.approve_migration_diff(diff, [])
  let plan = migration_engine.migrate(
    ctrl_v2,
    options=@axiom.MigrationOptions::new(approved_diff=Some(approved)),
  )
  assert_eq(plan.fact_property_backfills.length(), 1)

  // Verify existing row kept its async risk_badge and received backfilled currency
  let migrated = ctrl_v2
    .find_one(
      "Order",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(order_id)),
    )
    .unwrap()
  assert_eq(migrated.get("risk_badge"), Some(@axiom.SqlValue::Text("HIGH")))
  assert_eq(migrated.get("currency"), Some(@axiom.SqlValue::Text("USD")))
  assert_eq(
    @axiom.load_migration_manifest(db).unwrap().model_hash,
    @axiom.build_migration_manifest(schema_v2).model_hash,
  )

  @axiom.close_driver(db)
}
```

---

## Development Gates & PostgreSQL Isolation

Run the full multi-target verification suite locally (`fmt`, `.mbti` native/js parity, `--deny-warn` on `native`/`js`/`wasm-gc`, and full SQLite + real PostgreSQL test suites on both `native` and `js`):

```bash
bash scripts/ci.sh
```

### PostgreSQL Test Isolation Rules

- `bash scripts/ensure-deps.sh` starts the dedicated Docker container `axiom-pg-test` bound to **`127.0.0.1:55439`** (`AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default`).
- All PostgreSQL tests allocate and drop their own isolated database prefixed with `axiom_test_<wt_hash>_<suite>_<seq>` via `@axiom.with_isolated_pg_db`.
- Never connect to, modify, or clean databases on the host PostgreSQL port `5432` or any non-Axiom Docker container.

See [docs/agent-project-profile.md](docs/agent-project-profile.md) and [AGENTS.md](AGENTS.md) for full architecture boundaries, SQL dialect contracts, transaction invariants, and engineering rules.
