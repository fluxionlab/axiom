# fluxionlab/axiom

<img src="https://raw.githubusercontent.com/fluxionlab/axiom/refs/heads/main/docs/brand/axiom.png" alt="axiom logo" width="112" height="112">

> **Declare invariants, not mutations.** Reactive entity-relation & transactional state engine in MoonBit 1.0, built for humans and AI agents.

`fluxionlab/axiom` compiles declarative `Entity`, `Property`, `Relation`, `RealDictionary`, `Interaction`, `Activity`, and incremental `Computation` models directly into parameterized SQL and atomic database transactions across **SQLite** (`native` C-FFI `-lsqlite3` & `js` Node 26 `node:sqlite`) and **PostgreSQL** (`native` C-FFI `libpq` & `js` `pg`).

## Architecture Overview

Axiom is organized as a strict acyclic DAG of eight focused subpackages unified behind the single top-level `@axiom` facade (`fluxionlab/axiom`), with zero dependency on external signal or UI packages (`@delta` / `@facet`):

| Package | Import Path | Responsibility | Targets |
|---|---|---|---|
| Root facade (`src/`) | `fluxionlab/axiom` | Unified `@axiom` facade (`pub using` re-exports across all 8 subpackages + disambiguated `ComputationNodeId` / `ActivityNodeId` & `close_driver`) | `native`, `js` |
| `src/core/` | `fluxionlab/axiom/core` | Pure FFI-free immutable declarations (`Entity`, `Property`, `Relation`, `RealDictionary`, `EventSource`, `BoolExp`, `ComputationSpec`, `Interaction`, `Schema`) & declaration-time guards | `native`, `js`, `wasm-gc` |
| `src/driver/` | `fluxionlab/axiom/driver` | Async `DatabaseDriver` / `TransactionConn` traits, typed `DriverError` SQLSTATE classification, SQLite & PostgreSQL drivers (all C-FFI / JS `extern` isolated here) | `native`, `js` |
| `src/storage/` | `fluxionlab/axiom/storage` | `ERStorage` relational compiler (`EntityToTableMap`, table merging, `MatchExp` 3-valued NULL semantics, `AttributeQuery`, `Modifier`, `FilteredEntity` / `MergedEntity` views, `storage.atomic`) | `native`, `js` |
| `src/runtime/` | `fluxionlab/axiom/runtime` | `Controller`, topological `ComputationSourceMap` & `Scheduler`, retryable `dispatch` transactions, `AdmissionSnapshot`, `BusinessTransactionScope` (`SAVEPOINT`), `post_commit` & side-effect isolation, injectable `Clock` | `native`, `js` |
| `src/computations/` | `fluxionlab/axiom/computations` | Built-in incremental data & event computation handles (`Count`, `Summation`, `WeightedSummation`, `Average`, `Every`, `Any`, `Transform`, `StateMachine`, `RealTime`, `RealDictionary`, `ScopedSequence`, `Custom`) | `native`, `js` |
| `src/activity/` | `fluxionlab/axiom/activity` | Multi-step workflow orchestration (`Activity`, `ActivityGroup`, `Gateway`, `Transfer`), arena-indexed acyclic `ActivityCall`, and optimistic-CAS `ActivityManager` | `native`, `js` |
| `src/async_computations/` | `fluxionlab/axiom/async_computations` | Cross-transaction `AsyncComputationEngine` task tables, `freshnessKey` stale-result protection, orphan parking, and `cleanup_async_tasks` | `native`, `js` |
| `src/migration/` | `fluxionlab/axiom/migration` | `_MigrationManifest_` canonical `modelHash`, setup acceptance, two-stage `generate_migration_diff` / `approve_migration_diff`, SQLite & PostgreSQL DDL evolution, default backfill, computation takeover, and kill-resume | `native`, `js` |

### Core Design Invariants

- **Unidirectional Data Flow**: `Interaction -> Event -> Computation -> Data`. Fact mutations happen inside `Interaction` actions or explicit storage bootstrap; derived properties, views, and dictionaries are owned exclusively by `Computation`.
- **Immutable Schemas, Zero Global Registry**: All schema declarations are immutable MoonBit values explicitly composed into a `Schema` and `Controller`, eliminating hidden global state and enabling isolated multi-instance execution.
- **Perceus Reference-Counting Discipline (`native`)**: Long-lived graphs (`EntityToTableMap`, `ComputationSourceMap`, `ActivityCall`) use arena arrays and integer/string IDs (`ComputationNodeId`, `ActivityNodeId`) with zero reference cycles.
- **Integrity vs. Natural-Key Observation**: `UniqueConstraint` fails and rolls back on conflict, whereas `Entity.identity` converges concurrent duplicate observations onto the same record via `ON CONFLICT (...) DO NOTHING` + re-select.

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

### 4. Multi-Role `Activity` Workflow (`ActivityGroup` & Conditional `Gateway`)

Compose parallel sign-off groups (`ActivityGroup::every`) and conditional branching (`Gateway::exclusive_split`) with optimistic-CAS workflow state managed by `@axiom.ActivityManager`:

```mbt check
///|
async test "readme: multi-role activity workflow" {
  let submit = @axiom.Interaction::new(
    name="submit",
    action=@axiom.Action::new(
      "submit",
      kind=@axiom.ActionKind::Custom("submit"),
    ),
  )
  let compliance_check = @axiom.Interaction::new(
    name="compliance_check",
    action=@axiom.Action::new(
      "compliance_check",
      kind=@axiom.ActionKind::Custom("compliance_check"),
    ),
  )
  let risk_check = @axiom.Interaction::new(
    name="risk_check",
    action=@axiom.Action::new(
      "risk_check",
      kind=@axiom.ActionKind::Custom("risk_check"),
    ),
  )
  let approve = @axiom.Interaction::new(
    name="approve",
    action=@axiom.Action::new(
      "approve",
      kind=@axiom.ActionKind::Custom("approve"),
    ),
  )
  let reject = @axiom.Interaction::new(
    name="reject",
    action=@axiom.Action::new(
      "reject",
      kind=@axiom.ActionKind::Custom("reject"),
    ),
  )

  let dual_review = @axiom.ActivityGroup::every("dual_review", [
    @axiom.Activity::new("compliance_branch", interactions=[compliance_check]),
    @axiom.Activity::new("risk_branch", interactions=[risk_check]),
  ])
  let flow = @axiom.Activity::new(
    "RiskApproval",
    interactions=[submit, approve, reject],
    groups=[dual_review],
    gateways=[
      @axiom.Gateway::exclusive_split("decision"),
      @axiom.Gateway::exclusive_join("decision_join"),
    ],
    transfers=[
      @axiom.Transfer::new("t_start", source="submit", target="dual_review"),
      @axiom.Transfer::new("t_gate", source="dual_review", target="decision"),
      @axiom.Transfer::conditional(
        "t_ok",
        source="decision",
        target="approve",
        predicate=@axiom.BoolExp::atom(
          "approved",
          @axiom.MatchOp::Eq(Json::boolean(true)),
        ),
      ),
      @axiom.Transfer::default_branch(
        "t_no",
        source="decision",
        target="reject",
      ),
      @axiom.Transfer::new("t_ok_end", source="approve", target="decision_join"),
      @axiom.Transfer::new("t_no_end", source="reject", target="decision_join"),
    ],
  )

  let mgr = @axiom.ActivityManager::new([flow])
  let schema = mgr.build_schema()
  let db = @axiom.SqliteDriver::open_memory()
  let ctrl = @axiom.Controller::new(schema, db)
  mgr.bind_controller(ctrl)
  for step in ["submit", "compliance_check", "risk_check", "approve", "reject"] {
    mgr.register_step_action("RiskApproval", step, fn(_wctx, _ictx, _aid) { () })
  }
  ctrl.setup()

  let start_res = mgr.dispatch(
    ctrl,
    "RiskApproval",
    "submit",
    @axiom.InteractionContext::new(),
  )
  let mut aid = ""
  for m in start_res.mutations {
    if m.record_name == @axiom.activity_entity_name {
      aid = m.record_id
      break
    }
  }

  // Skipping parallel reviews fails with structured ActivityStateError
  let mut blocked = false
  try {
    let _ = mgr.dispatch(
      ctrl,
      "RiskApproval",
      "approve",
      @axiom.InteractionContext::new(),
      activity_id=Some(aid),
    )
  } catch {
    err =>
      match @axiom.classify_runtime_error(err) {
        Some(@axiom.ActivityStateError::InteractionNotAvailable(..)) =>
          blocked = true
        _ => ()
      }
  }
  assert_true(blocked)

  // Complete both parallel branches, then route through the conditional gateway
  let _ = mgr.dispatch(
    ctrl,
    "RiskApproval",
    "compliance_check",
    @axiom.InteractionContext::new(),
    activity_id=Some(aid),
  )
  let _ = mgr.dispatch(
    ctrl,
    "RiskApproval",
    "risk_check",
    @axiom.InteractionContext::new(
      payload=Map([("approved", @axiom.SqlValue::Bool(true))]),
    ),
    activity_id=Some(aid),
  )
  let _ = mgr.dispatch(
    ctrl,
    "RiskApproval",
    "approve",
    @axiom.InteractionContext::new(),
    activity_id=Some(aid),
  )

  let (final_state, final_version) = mgr.get_state(ctrl, "RiskApproval", aid)
  assert_true(final_state.is_completed())
  assert_true(final_version >= 4L)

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
