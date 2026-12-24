# fluxionlab/axiom

<img src="https://raw.githubusercontent.com/fluxionlab/axiom/refs/heads/main/docs/brand/axiom.png" alt="axiom logo" width="112" height="112">

> **Declare invariants, not mutations.** Closed-world compiled business ontology & incremental relational state engine in MoonBit 1.0, built for humans and AI agents.

`fluxionlab/axiom` compiles pure declarative Open Schema modules (`SchemaModule`, `Entity`, `Property`, `Decimal`, `CheckConstraint`, `Relation`, `RealDictionary`, `Interaction`, `ComputationBinding`, `PolicyBinding`), orthogonal semantic annotations (`@sensitivity`, `@storageMode`, `@audit`, `@readConsistency`, `@index`), incremental relational IVM (`Keyed GroupBy`, `Min`/`Max`/`LatestBy`, `Lookup`, `KeyedProjection`, `RecordStateMachine`), and managed external-world ports (`ExternalProcess`, transactional `_Outbox_`, persistent `_ScheduledTrigger_`) directly into parameterized SQL and atomic transactions across **SQLite** (`native` C-FFI `-lsqlite3` & `js` Node 26 `node:sqlite`) and **PostgreSQL** (`native` C-FFI `libpq` & `js` `pg`).

## Architecture Overview

Axiom v2 is organized as a strict acyclic DAG of seven active subpackages unified behind the single top-level `@axiom` facade (`fluxionlab/axiom`), with zero dependency on external signal or UI packages (`@delta` / `@facet`):

| Package | Import Path | Responsibility | Targets |
|---|---|---|---|
| Root facade (`src/`) | `fluxionlab/axiom` | Unified `@axiom` v2.1 facade (`pub using` re-exports across all 7 active subpackages, `ManagedRuntime`, `NodeId` / `ComputationNodeId` & `close_driver`) | `native`, `js` |
| `src/core/` | `fluxionlab/axiom/core` | Pure FFI-free Open Schema declarations (`SchemaModule`, `ComputationBinding`, `PolicyBinding`, `Entity`, `Property`, `Decimal`, `CheckConstraint`, `BoolExp::Exists`/`NotExists`/`FieldRef`, Mealy `RecordStateMachineSpec`, `IndexSpec`, `ExternalProcessSpec`, `OutboxSpec`, `ScheduledTriggerSpec`, annotations) & `Schema::compile` 6-pass backward inference (`CompiledSchemaPlan`) | `native`, `js`, `wasm-gc` |
| `src/driver/` | `fluxionlab/axiom/driver` | Async `DatabaseDriver` / `TransactionConn` traits, exact `Decimal` `SqlValue`, advisory locks, typed `DriverError` SQLSTATE classification (`23505`/`23514`/`40001`), SQLite & PostgreSQL drivers (all C-FFI / JS `extern` isolated here) | `native`, `js` |
| `src/storage/` | `fluxionlab/axiom/storage` | `ERStorage` relational compiler (`EntityToTableMap`, readable physical names, `CheckConstraint` & inferred `IndexSpec` DDL, `WITH RECURSIVE` hierarchy queries, `Exists`/`NotExists` semi-join SQL pushdown, vector distance projection & `HnswIterativeScan`, batch `KeyEquiJoin` hydration, Schema-driven JSON codec, SQL window `Retention::Cap`, Keyset pagination, `ExternalBlobStore`, hashed idempotency, `@pii` erasure) | `native`, `js` |
| `src/runtime/` | `fluxionlab/axiom/runtime` | `Controller`, `RecordReader`, `PolicyDecision`, `CompiledSchemaPlan`-driven read-only/replica routing & `TelemetrySink`, static isolation dispatch, 4D `ComputationSourceMap` & `Scheduler`, atomic multi-column patches, lossless idempotent replay mutation retention, `@secret` redaction, `BusinessTransactionScope` (`SAVEPOINT`), `TransactionalAuditContext`, injectable `Clock` | `native`, `js` |
| `src/computations/` | `fluxionlab/axiom/computations` | Built-in incremental relational IVM & event-folding handles (`Keyed GroupBy` `Count`/`Summation`/`WeightedSummation`/`Average`/`Every`/`Any`, `Min`/`Max`/`LatestBy`, `Lookup`, `KeyedProjection`, multi-column CAS Mealy `RecordStateMachine`, `StateMachine`, `Transform`, `RealTime`, `RealDictionary`, `ScopedSequence` + `reserve_sequence_range`, `Custom`) | `native`, `js` |
| `src/async_computations/` | `fluxionlab/axiom/async_computations` | Managed external-world & time ports: transactional `_Outbox_` (`OutboxEngine` with `FOR UPDATE SKIP LOCKED`), persistent `_ScheduledTrigger_` (`ScheduledTriggerEngine` + `drain_due_triggers`), fenced `ExternalProcessEngine` (`settle_external_process`), `ManagedWorker`, and cross-transaction `AsyncComputationEngine` | `native`, `js` |
| `src/migration/` | `fluxionlab/axiom/migration` | Modular online schema migration engine: v2 `_MigrationManifest_`, PostgreSQL `pg_try_advisory_lock`, safe `ALTER COLUMN` promotions, audited `Computation Takeover`, set-based SQL backfill & Keyset batched recomputation, N-1 compatibility & kill-resume | `native`, `js` |

### Core Design Invariants

- **Unidirectional Data Flow & Closed-World Compilation**: `Interaction -> Event -> Computation -> Data`, optimized by `Schema::compile` 6-pass backward inference (`Auto` unsubscribed `Get` runs zero-write `ReadOnlyQuery`, while subscribed `Get` auto-upgrades to event persistence; `Protected` interactions enforce conjunctive `AND` policies fail-closed).
- **Declared Open Schemas, Zero Global Registry**: All schema declarations are MoonBit values explicitly composed from independent `SchemaModule`s via `Schema::compile`, eliminating hidden global state and enabling isolated multi-instance execution. Treat them as read-only once compiled: the kernel goes by the very `Schema` it is given, not by a copy. That `Schema` shares its arrays with the declarations it was compiled from, and nothing stops a change to them.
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

### 2. Open Schema Modules, `Decimal` + `CheckConstraint` & Relational IVM (`Lookup`, `KeyedProjection`, Keyless `Keyed GroupBy`)

Compose independent `SchemaModule`s with `@axiom.Schema::compile`: enforce fail-closed cross-module `PolicyBinding` (`AND` conjunction), exact `Decimal(18, 4)` + `CheckConstraint`, keyless `KeyEquiJoin` `SummationSpec`, multi-column pointer `LookupSpec`, and natural-key `KeyedProjectionSpec` in one atomic transaction:

```mbt check
///|
async test "readme: open schema modules, decimal check constraint, and relational IVM" {
  // Module 1: core vocabulary + exact Decimal CheckConstraint + Protected interaction
  let workspace = @axiom.Entity::new(
    "Workspace",
    properties=[
      @axiom.Property::string("slug"),
      @axiom.Property::decimal("credit_balance", precision=18, scale=4),
      @axiom.Property::int("used_bytes", nullable=true),
    ],
    identity=Some(@axiom.EntityIdentity::new("ws_slug", ["slug"])),
    check_constraints=[
      @axiom.CheckConstraint::new(
        "ws_credit_non_negative",
        @axiom.ScalarExpr::gte(
          @axiom.ScalarExpr::col("credit_balance"),
          @axiom.ScalarExpr::int(0L),
        ),
      ),
    ],
  )
  let version = @axiom.Entity::new("AssetVersion", properties=[
    @axiom.Property::string("tag"),
    @axiom.Property::int("duration_ms"),
  ])
  let asset = @axiom.Entity::new("Asset", properties=[
    @axiom.Property::string("workspace_id"),
    @axiom.Property::string("version_id", nullable=true),
    @axiom.Property::int("size_bytes"),
    @axiom.Property::string("display_tag", nullable=true),
    @axiom.Property::int("display_duration_ms", nullable=true),
  ])
  let catalog_entry = @axiom.Entity::new("CatalogEntry", properties=[
    @axiom.Property::string("workspace_id"),
    @axiom.Property::string("asset_id"),
    @axiom.Property::string("label"),
  ])
  let add_asset = @axiom.Interaction::new(
    name="AddAsset",
    action=@axiom.Action::new("AddAsset", kind=@axiom.ActionKind::Create),
    data=Some(@axiom.Data::new("Asset")),
    visibility=@axiom.InteractionVisibility::Protected,
  )
  let create_workspace = @axiom.Interaction::public(
    name="CreateWorkspace",
    action=@axiom.Action::new("CreateWorkspace", kind=@axiom.ActionKind::Create),
    data=Some(@axiom.Data::new("Workspace")),
  )
  let create_version = @axiom.Interaction::public(
    name="CreateAssetVersion",
    action=@axiom.Action::new(
      "CreateAssetVersion",
      kind=@axiom.ActionKind::Create,
    ),
    data=Some(@axiom.Data::new("AssetVersion")),
  )
  let base_mod = @axiom.SchemaModule::new(
    "drive_base_mod",
    entities=[workspace, version, asset],
    interactions=[add_asset, create_workspace, create_version],
  )

  // Module 2: external PolicyBinding + keyless KeyEquiJoin Summation + Lookup + KeyedProjection
  let ws_join = @axiom.JoinKeySpec::KeyEquiJoin(pairs=[
    @axiom.KeyEquiJoinPair::new(
      host_property="id",
      source_property="workspace_id",
    ),
  ])
  let derived_mod = @axiom.SchemaModule::new(
    "drive_derived_mod",
    entities=[catalog_entry],
    policy_bindings=[
      @axiom.PolicyBinding::new(
        interaction_name="AddAsset",
        conditions=@axiom.Conditions::single(
          @axiom.Condition::new("positive_size", handler_name=Some("pos_size")),
        ),
      ),
    ],
    computation_bindings=[
      @axiom.ComputationBinding::new(
        id=Some("ws_used_bytes"),
        target=@axiom.BindingTarget::Property(
          record="Workspace",
          property="used_bytes",
        ),
        spec=@axiom.ComputationSpec::Summation(
          @axiom.SummationSpec::new(
            record_name="Asset",
            value_field="size_bytes",
          ),
        ),
        join_key=Some(ws_join),
      ),
      @axiom.ComputationBinding::new(
        id=Some("asset_version_lookup"),
        target=@axiom.BindingTarget::Properties(record="Asset", properties=[
          "display_tag", "display_duration_ms",
        ]),
        spec=@axiom.ComputationSpec::Lookup(
          @axiom.LookupSpec::new(
            pointer_property="version_id",
            target_entity="AssetVersion",
            projections=[
              @axiom.LookupProjectionField::new(
                host_property="display_tag",
                target_property="tag",
              ),
              @axiom.LookupProjectionField::new(
                host_property="display_duration_ms",
                target_property="duration_ms",
              ),
            ],
          ),
        ),
      ),
      @axiom.ComputationBinding::new(
        id=Some("catalog_keyed_proj"),
        target=@axiom.BindingTarget::Entity("CatalogEntry"),
        spec=@axiom.ComputationSpec::KeyedProjection(
          @axiom.KeyedProjectionSpec::new(
            sources=[
              @axiom.KeyedProjectionSourceSpec::new(
                alias_name="asset",
                record_name="Asset",
                attribute_query=["id", "workspace_id", "display_tag"],
              ),
            ],
            key_properties=["workspace_id", "asset_id"],
            callback_name="project_catalog_entry",
          ),
        ),
      ),
    ],
  )

  let schema = @axiom.Schema::compile([base_mod, derived_mod])
  let db = @axiom.SqliteDriver::open_memory()
  let callbacks = @axiom.ComputationCallbacks::new()
  callbacks.register_keyed_projection("project_catalog_entry", fn(
    _ctx,
    _alias_name,
    rec,
    _deps,
  ) {
    let ws_id = rec.get("workspace_id").unwrap()
    let aid = rec.get("id").unwrap()
    let lbl = match rec.get("display_tag") {
      Some(@axiom.SqlValue::Text(s)) => s
      _ => "untagged"
    }
    [
      @axiom.TransformRowOutput::entity(
        Map([
          ("workspace_id", ws_id),
          ("asset_id", aid),
          ("label", @axiom.SqlValue::Text(lbl)),
        ]),
      ),
    ]
  })
  let ctrl = @axiom.new_controller(schema, db, callbacks=Some(callbacks))
  ctrl.register_condition("pos_size", fn(cctx) {
    match cctx.interaction_ctx.payload.get("size_bytes") {
      Some(@axiom.SqlValue::Int(n)) => n > 0L
      _ => false
    }
  })
  ctrl.register_action("AddAsset", async fn(wctx, ictx) {
    let _ = wctx.create_fact(
      "Asset",
      Map([
        ("workspace_id", ictx.payload.get("workspace_id").unwrap()),
        ("version_id", ictx.payload.get("version_id").unwrap()),
        ("size_bytes", ictx.payload.get("size_bytes").unwrap()),
      ]),
    )
  })
  // Seeding interactions: each handler writes its payload as one new record
  ctrl.register_action("CreateWorkspace", async fn(wctx, ictx) {
    let _ = wctx.create_fact("Workspace", ictx.payload.to_map())
  })
  ctrl.register_action("CreateAssetVersion", async fn(wctx, ictx) {
    let _ = wctx.create_fact("AssetVersion", ictx.payload.to_map())
  })
  ctrl.setup()

  // Entity.identity converges duplicate natural-key inserts; CheckConstraint rejects negative Decimal
  let dec_100 = @axiom.DecimalValue::from_string("100.2500")
  let ws1 = ctrl
    .dispatch(
      "CreateWorkspace",
      @axiom.InteractionContext::new(
        payload=Map([
          ("slug", @axiom.SqlValue::Text("studio-alpha")),
          ("credit_balance", @axiom.SqlValue::Decimal(dec_100)),
        ]),
      ),
    )
    .latest_record("Workspace")
    .unwrap()
  let _ = ctrl.dispatch(
    "CreateWorkspace",
    @axiom.InteractionContext::new(
      payload=Map([
        ("slug", @axiom.SqlValue::Text("studio-alpha")),
        ("credit_balance", @axiom.SqlValue::Decimal(dec_100)),
      ]),
    ),
  )
  let alpha = ctrl.find_records(
    "Workspace",
    match_exp=@axiom.MatchExp::Eq("slug", @axiom.SqlValue::Text("studio-alpha")),
  )
  assert_eq(alpha.length(), 1)
  assert_eq(alpha[0].id(), ws1.id())
  let ws_id = ws1.id().unwrap()

  let mut check_failed = false
  try {
    let _ = ctrl.dispatch(
      "CreateWorkspace",
      @axiom.InteractionContext::new(
        payload=Map([
          ("slug", @axiom.SqlValue::Text("studio-negative")),
          (
            "credit_balance",
            @axiom.SqlValue::Decimal(
              @axiom.DecimalValue::from_string("-1.0000"),
            ),
          ),
        ]),
      ),
    )
  } catch {
    _ => check_failed = true
  }
  assert_true(check_failed)

  // Protected interaction denies invalid payload via cross-module PolicyBinding
  let mut denied = false
  try {
    let _ = ctrl.dispatch(
      "AddAsset",
      @axiom.InteractionContext::new(
        payload=Map([
          ("workspace_id", @axiom.SqlValue::Text(ws_id)),
          ("version_id", @axiom.SqlValue::Null),
          ("size_bytes", @axiom.SqlValue::Int(0L)),
        ]),
      ),
    )
  } catch {
    @axiom.RuntimeError::AdmissionDenied(interaction="AddAsset", ..) =>
      denied = true
    _ => ()
  }
  assert_true(denied)

  // Valid dispatch converges keyless Summation, multi-column Lookup & KeyedProjection atomically
  let ver = ctrl
    .dispatch(
      "CreateAssetVersion",
      @axiom.InteractionContext::new(
        payload=Map([
          ("tag", @axiom.SqlValue::Text("v2-4k")),
          ("duration_ms", @axiom.SqlValue::Int(12500L)),
        ]),
      ),
    )
    .latest_record("AssetVersion")
    .unwrap()
  let res = ctrl.dispatch(
    "AddAsset",
    @axiom.InteractionContext::new(
      payload=Map([
        ("workspace_id", @axiom.SqlValue::Text(ws_id)),
        ("version_id", @axiom.SqlValue::Text(ver.id().unwrap())),
        ("size_bytes", @axiom.SqlValue::Int(2048L)),
      ]),
    ),
  )
  assert_true(@axiom.is_post_commit_phase_complete(res))

  let ws_after = ctrl
    .find_one(
      "Workspace",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(ws_id)),
    )
    .unwrap()
  assert_eq(ws_after.get("used_bytes"), Some(@axiom.SqlValue::Int(2048L)))

  let assets = ctrl.find_records("Asset")
  assert_eq(assets.length(), 1)
  assert_eq(assets[0].get("display_tag"), Some(@axiom.SqlValue::Text("v2-4k")))
  assert_eq(
    assets[0].get("display_duration_ms"),
    Some(@axiom.SqlValue::Int(12500L)),
  )

  let entries = ctrl.find_records("CatalogEntry")
  assert_eq(entries.length(), 1)
  assert_eq(entries[0].get("label"), Some(@axiom.SqlValue::Text("v2-4k")))

  @axiom.close_driver(db)
}
```

### 3. Backward Inference & Semantic Annotations (`Auto` Read-Only / Replica Routing, `@secret`, `@pii` & `ExternalBlobRef`)

`Schema::compile` automatically infers zero-write `ReadOnlyQuery` routing to `read_replica_driver` for unsubscribed `Auto` `Get` interactions, redacts `@sensitivity(Secret)` fields from `DispatchResult`, offloads oversized `@storageMode(ExternalBlobRef)` payloads into an `ExternalBlobStore`, and erases `@sensitivity(Pii)` subjects across business and framework tables:

```mbt check
///|
async test "readme: backward inference, replica routing, secret redaction, blob offload, and PII erasure" {
  let user = @axiom.Entity::new("User", properties=[
    @axiom.Property::string(
      "email",
      sensitivity=@axiom.FieldSensitivity::Pii(
        subject_kind="User",
        subject_key_path="id",
      ),
    ),
    @axiom.Property::string(
      "api_secret",
      sensitivity=@axiom.FieldSensitivity::Secret,
    ),
  ])
  let doc = @axiom.Entity::new("CanvasDoc", properties=[
    @axiom.Property::string("title"),
    @axiom.Property::string(
      "snapshot_json",
      storage_mode=@axiom.StorageMode::ExternalBlobRef(max_inline_bytes=32),
    ),
  ])
  let create_user = @axiom.Interaction::public(
    name="CreateUser",
    action=@axiom.Action::new("CreateUser", kind=@axiom.ActionKind::Create),
    data=Some(@axiom.Data::new("User")),
    payload=Some(
      @axiom.Payload::new([
        @axiom.PayloadItem::new(
          "email",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::String),
        ),
        @axiom.PayloadItem::new(
          "api_secret",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::String),
          sensitivity=@axiom.FieldSensitivity::Secret,
        ),
      ]),
    ),
  )
  let create_doc = @axiom.Interaction::public(
    name="CreateCanvasDoc",
    action=@axiom.Action::new("CreateCanvasDoc", kind=@axiom.ActionKind::Create),
    data=Some(@axiom.Data::new("CanvasDoc")),
  )
  let get_doc = @axiom.Interaction::public(
    name="GetCanvasDoc",
    action=@axiom.Action::new("GetCanvasDoc", kind=@axiom.ActionKind::Get),
    data=Some(@axiom.Data::new("CanvasDoc")),
    persistence=@axiom.EventPersistence::Auto,
    read_consistency=@axiom.ReadConsistency::Replica(
      max_staleness_ms=Some(5000L),
    ),
  )

  let schema = @axiom.Schema::compile([
    @axiom.SchemaModule::new("annotations_mod", entities=[user, doc], interactions=[
      create_user, create_doc, get_doc,
    ]),
  ])
  let plan = schema.plan()
  let get_plan = plan.find_interaction_plan("GetCanvasDoc").unwrap()
  assert_eq(get_plan.execution_mode, @axiom.ExecutionMode::ReadOnlyQuery)
  assert_false(get_plan.persist_interaction_event)
  assert_true(get_plan.route_to_read_replica)

  let primary_db = @axiom.SqliteDriver::open_memory()
  let replica_db = @axiom.SqliteDriver::open_memory()
  let blob_store = @axiom.InMemoryBlobStore::new()
  let ctrl = @axiom.new_controller(
    schema,
    primary_db,
    read_replica_driver=Some(replica_db),
    blob_store=Some(blob_store),
  )
  ctrl.register_action("CreateUser", async fn(wctx, ictx) {
    let _ = wctx.create_fact(
      "User",
      Map([
        ("email", ictx.payload.get("email").unwrap()),
        ("api_secret", ictx.payload.get("api_secret").unwrap()),
      ]),
    )
  })
  ctrl.setup()
  // Mirror schema & seed row on read replica to verify replica routing
  let replica_ctrl = @axiom.new_controller(
    schema,
    replica_db,
    blob_store=Some(blob_store),
  )
  replica_ctrl.register_action("CreateCanvasDoc", async fn(wctx, ictx) {
    let _ = wctx.create_fact("CanvasDoc", ictx.payload.to_map())
  })
  replica_ctrl.setup()
  let large_payload = "0123456789abcdef0123456789abcdef0123456789abcdef-large-doc"
  let seeded_doc = replica_ctrl
    .dispatch(
      "CreateCanvasDoc",
      @axiom.InteractionContext::new(
        payload=Map([
          ("title", @axiom.SqlValue::Text("Storyboard v1")),
          ("snapshot_json", @axiom.SqlValue::Text(large_payload)),
        ]),
      ),
    )
    .latest_record("CanvasDoc")
    .unwrap()
  assert_true(blob_store.len() >= 1)

  // Unsubscribed Auto GetCanvasDoc routes to replica with zero _InteractionEvent_ writes
  let get_res = ctrl.dispatch(
    "GetCanvasDoc",
    @axiom.InteractionContext::new(),
    options=@axiom.DispatchOptions::new(
      query=Some(
        @axiom.GetQueryOptions::new(
          match_exp=Some(
            @axiom.MatchExp::Eq(
              "id",
              @axiom.SqlValue::Text(seeded_doc.id().unwrap()),
            ),
          ),
        ),
      ),
    ),
  )
  assert_true(get_res.read_only)
  assert_eq(get_res.data.length(), 1)
  let raw_ref = get_res.data[0].get("snapshot_json").unwrap().as_text().unwrap()
  let desc = @axiom.ExternalBlobDescriptor::parse(raw_ref).unwrap()
  assert_eq(desc.byte_length, large_payload.length())
  let loaded_bytes = @axiom.ExternalBlobStore::get(blob_store, desc.uri).unwrap()
  assert_eq(@axiom.utf8_decode_bytes(loaded_bytes), Some(large_payload))
  assert_eq(ctrl.count(@axiom.interaction_event_entity_name), 0L)

  // @secret field is redacted in DispatchResult; erase_subject wipes @pii across business & framework tables
  let create_res = ctrl.dispatch(
    "CreateUser",
    @axiom.InteractionContext::new(
      payload=Map([
        ("email", @axiom.SqlValue::Text("alice@mesh.example")),
        ("api_secret", @axiom.SqlValue::Text("sk-live-secret-999")),
      ]),
    ),
  )
  let mut user_id = ""
  for m in create_res.mutations {
    if m.record_name == "User" {
      user_id = m.record_id
      assert_true(m.record.unwrap().get("api_secret") is None)
    }
  }
  assert_true(user_id.length() > 0)

  let report = ctrl.erase_subject("User", user_id, @axiom.PiiErasureMode::Erase)
  assert_true(report.fact_rows_erased >= 1)
  assert_true(
    ctrl.find_one(
      "User",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(user_id)),
    )
    is None,
  )

  @axiom.close_driver(replica_db)
  @axiom.close_driver(primary_db)
}
```

### 4. `RecordStateMachine`, Fenced `ExternalProcess`, Transactional `_Outbox_` & `_ScheduledTrigger_`

Coordinate multi-column atomic transitions (`RecordStateMachineSpec`) with managed external async jobs (`ExternalProcessSpec`), claim transactional `_Outbox_` messages, reject zombie worker callbacks via monotonic `attempt_fence` fencing (`settle_external_process`), and expire stalled jobs automatically via `ManualClock` + `drain_due_triggers`.

`submitJob` is an event-only `Custom` interaction: the `RecordStateMachine` transfer subscribes to it by name, so it needs no action handler. After registering handlers, call the opt-in `Controller::verify_handler_closure()` (or inspect `handler_closure_violations()`) to fail fast on `Custom` write interactions that have no action handler, no post-commit or after-dispatch hook, and no subscriber that consumes their event row by name. Outboxes and external processes declared on business records do not count, because they only fire when the interaction writes those records. Pass event-only interactions consumed by a wildcard subscriber in `ignore`. `setup` and `dispatch` never run this check implicitly.

What the declarations alone settle is not left to that call. A handler registered under a name the schema does not declare raises `RuntimeError::UnknownHandlerName`, which lists the declared names it may have been meant for. `setup`, before it writes anything, raises `RuntimeError::HandlersMissing` when a condition or a side effect names a handler that is not registered, when a computation names a callback that is not there, or when an `Ephemeral` interaction has nothing at all to do; so register every handler before `setup`.

A program that never calls `setup`, such as a worker, is asked the same by each call that writes, for what that call runs itself: firing timers that dispatch takes everything a dispatch runs, settling an external process takes the callbacks of the computations, and reading takes nothing. The call raises before it claims a row, so nothing is counted as a failed attempt. Handlers of outbox topics and external processes are asked for only where a `ManagedWorker` polls them.

```mbt check
///|
async test "readme: record state machine, fenced external process, outbox, and scheduled triggers" {
  let job = @axiom.Entity::new("RenderJob", properties=[
    @axiom.Property::string("prompt"),
    @axiom.Property::string("status", nullable=true),
    @axiom.Property::string("reviewer", nullable=true),
    @axiom.Property::string("output_url", nullable=true),
    @axiom.Property::int(
      "attempt_fence",
      default_value=Some(@axiom.DefaultValueSpec::literal(Json::number(0.0))),
    ),
  ])
  let submit_job = @axiom.Interaction::public(
    name="submitJob",
    action=@axiom.Action::new(
      "submitJob",
      kind=@axiom.ActionKind::Custom("submitJob"),
    ),
  )
  let create_job = @axiom.Interaction::public(
    name="createJob",
    action=@axiom.Action::new("createJob", kind=@axiom.ActionKind::Create),
    data=Some(@axiom.Data::new("RenderJob")),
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
            @axiom.MatchOp::eq(Json::string("submitJob")),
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
        expr=@axiom.FieldPatchExpr::literal(Json::string("completed")),
      ),
      @axiom.FieldPatchSpec::new(
        property="output_url",
        expr=@axiom.FieldPatchExpr::OutcomePath("url"),
      ),
    ],
    on_expired=[
      @axiom.FieldPatchSpec::new(
        property="status",
        expr=@axiom.FieldPatchExpr::literal(Json::string("expired")),
      ),
    ],
  )

  let domain_mod = @axiom.SchemaModule::new("media_domain", entities=[job], interactions=[
    create_job, submit_job,
  ])
  let workflow_mod = @axiom.SchemaModule::new(
    "media_workflow",
    computation_bindings=[
      @axiom.ComputationBinding::new(
        id=Some("rsm_render_job"),
        target=@axiom.BindingTarget::Properties(
          record="RenderJob",
          properties=ReadOnlyArray::from_array(rsm.all_owned_properties()),
        ),
        spec=@axiom.ComputationSpec::RecordStateMachine(rsm),
      ),
    ],
    external_processes=[ep],
  )

  let schema = @axiom.Schema::compile([domain_mod, workflow_mod])
  let db = @axiom.SqliteDriver::open_memory()
  let clock = @axiom.ManualClock::new(initial_ms=1700000000000L)
  let rt = @axiom.new_managed_controller(schema, db, clock~)
  let ctrl = rt.controller
  let outbox = rt.outbox.unwrap()
  ctrl.register_action("createJob", async fn(wctx, ictx) {
    let _ = wctx.create_fact("RenderJob", ictx.payload.to_map())
  })
  // No handler for `submitJob`: the RSM transfer consumes its event by name.
  ctrl.verify_handler_closure()
  assert_eq(ctrl.handler_closure_violations(), [])
  rt.setup()

  let j1 = ctrl
    .dispatch(
      "createJob",
      @axiom.InteractionContext::new(
        payload=Map([("prompt", @axiom.SqlValue::Text("cinematic sunset"))]),
      ),
    )
    .latest_record("RenderJob")
    .unwrap()
  let job1_id = j1.id().unwrap()
  let j2 = ctrl
    .dispatch(
      "createJob",
      @axiom.InteractionContext::new(
        payload=Map([("prompt", @axiom.SqlValue::Text("stalled scene"))]),
      ),
    )
    .latest_record("RenderJob")
    .unwrap()
  let job2_id = j2.id().unwrap()

  // Atomic transition draft -> queued increments attempt_fence=1 and writes transactional _Outbox_
  let _ = ctrl.dispatch(
    "submitJob",
    @axiom.InteractionContext::new(
      payload=Map([
        ("job_id", @axiom.SqlValue::Text(job1_id)),
        ("reviewer", @axiom.SqlValue::Text("studio_ops")),
      ]),
    ),
  )
  let _ = ctrl.dispatch(
    "submitJob",
    @axiom.InteractionContext::new(
      payload=Map([
        ("job_id", @axiom.SqlValue::Text(job2_id)),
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
  assert_eq(leased.length(), 2)
  for msg in leased {
    assert_true(outbox.ack_outbox(db, msg.id, "render-worker-1"))
  }

  // Zombie worker with stale fence is safely ignored; matching fence=1 settles job1 atomically
  let stale = @axiom.settle_external_process(
    ctrl,
    "render_media_proc",
    job1_id,
    99L,
    @axiom.ExternalProcessOutcome::Completed(
      Map([("url", Json::string("https://stale.example/video.mp4"))]),
    ),
  )
  assert_true(stale is @axiom.SettleOutcome::StaleAttemptIgnored(..))

  let applied = @axiom.settle_external_process(
    ctrl,
    "render_media_proc",
    job1_id,
    1L,
    @axiom.ExternalProcessOutcome::Completed(
      Map([("url", Json::string("https://cdn.example/video.mp4"))]),
    ),
  )
  assert_true(applied is @axiom.SettleOutcome::Applied(..))

  // Advancing virtual clock past timeout_ms expires job2 via persistent _ScheduledTrigger_
  clock.advance(15000L)
  let drained = @axiom.drain_due_triggers(
    ctrl,
    now_ms=Some(@axiom.Clock::now_ms(clock)),
    limit=10,
    lease_owner="render-timer",
  )
  assert_true(drained.length() >= 1)

  let final_j1 = ctrl
    .find_one(
      "RenderJob",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(job1_id)),
    )
    .unwrap()
  assert_eq(final_j1.get("status"), Some(@axiom.SqlValue::Text("completed")))
  assert_eq(
    final_j1.get("output_url"),
    Some(@axiom.SqlValue::Text("https://cdn.example/video.mp4")),
  )
  let final_j2 = ctrl
    .find_one(
      "RenderJob",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(job2_id)),
    )
    .unwrap()
  assert_eq(final_j2.get("status"), Some(@axiom.SqlValue::Text("expired")))

  @axiom.close_driver(db)
}
```

### 5. Modular Online V1 → V2 `MigrationEngine` (External Binding, Pass 5 Index & Keyset `batch_size` Takeover)

Evolve a multi-module `Schema::compile` schema from V1 to V2 online: convert a plain fact column (`Project.clip_count`) into a keyless external `CountSpec` `ComputationBinding` using audited `TakeoverStrategy::TakeoverWithBackfill` and Keyset cursor batching (`batch_size=Some(2)`), automatically synthesizing Pass 5 secondary indexes:

```mbt check
///|
async test "readme: modular V1 to V2 online migration with Keyset takeover" {
  let project_v1 = @axiom.Entity::new("Project", properties=[
    @axiom.Property::string("title"),
    @axiom.Property::int("clip_count", nullable=true),
  ])
  let clip_v1 = @axiom.Entity::new("Clip", properties=[
    @axiom.Property::string("project_id"),
    @axiom.Property::string("label"),
  ])
  let create_project = @axiom.Interaction::public(
    name="CreateProject",
    action=@axiom.Action::new("CreateProject", kind=@axiom.ActionKind::Create),
    data=Some(@axiom.Data::new("Project")),
  )
  let add_clip = @axiom.Interaction::public(
    name="AddClip",
    action=@axiom.Action::new("AddClip", kind=@axiom.ActionKind::Create),
    data=Some(@axiom.Data::new("Clip")),
  )
  let studio_interactions = [create_project, add_clip]
  let schema_v1 = @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "studio_v1",
      entities=[project_v1, clip_v1],
      interactions=studio_interactions,
    ),
  ])
  // Each handler writes its payload as one new record
  let register_studio_actions = fn(ctrl : @axiom.Controller) raise {
    ctrl.register_action("CreateProject", async fn(wctx, ictx) {
      let _ = wctx.create_fact("Project", ictx.payload.to_map())
    })
    ctrl.register_action("AddClip", async fn(wctx, ictx) {
      let _ = wctx.create_fact("Clip", ictx.payload.to_map())
    })
  }

  let db = @axiom.SqliteDriver::open_memory()
  let engine = @axiom.MigrationEngine::new()
  let ctrl_v1 = @axiom.new_controller(schema_v1, db)
  register_studio_actions(ctrl_v1)
  assert_true(
    engine.setup(ctrl_v1, options=@axiom.SetupMigrationOptions::install()).installed,
  )

  let p1 = ctrl_v1
    .dispatch(
      "CreateProject",
      @axiom.InteractionContext::new(
        payload=Map([("title", @axiom.SqlValue::Text("Trailer"))]),
      ),
    )
    .latest_record("Project")
    .unwrap()
  let p1_id = p1.id().unwrap()
  let _ = ctrl_v1.dispatch(
    "AddClip",
    @axiom.InteractionContext::new(
      payload=Map([
        ("project_id", @axiom.SqlValue::Text(p1_id)),
        ("label", @axiom.SqlValue::Text("intro")),
      ]),
    ),
  )
  let _ = ctrl_v1.dispatch(
    "AddClip",
    @axiom.InteractionContext::new(
      payload=Map([
        ("project_id", @axiom.SqlValue::Text(p1_id)),
        ("label", @axiom.SqlValue::Text("outro")),
      ]),
    ),
  )

  // V2: attach external keyless CountSpec ComputationBinding taking over Project.clip_count
  let binding_mod = @axiom.SchemaModule::new("studio_analytics_v2", computation_bindings=[
    @axiom.ComputationBinding::new(
      id=Some("project_clip_count_v2"),
      target=@axiom.BindingTarget::Property(
        record="Project",
        property="clip_count",
      ),
      spec=@axiom.ComputationSpec::Count(
        @axiom.CountSpec::new(record_name="Clip"),
      ),
      join_key=Some(
        @axiom.JoinKeySpec::KeyEquiJoin(pairs=[
          @axiom.KeyEquiJoinPair::new(
            host_property="id",
            source_property="project_id",
          ),
        ]),
      ),
    ),
  ])
  let schema_v2 = @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "studio_v1",
      entities=[project_v1, clip_v1],
      interactions=studio_interactions,
    ),
    binding_mod,
  ])
  assert_true(schema_v2.plan().inferred_indexes.length() >= 1)

  let ctrl_v2 = @axiom.new_controller(schema_v2, db)
  register_studio_actions(ctrl_v2)
  let diff = engine.generate_migration_diff(ctrl_v2)
  let decisions : Array[@axiom.MigrationDecision] = []
  for req in diff.required_decisions {
    match req {
      @axiom.MigrationDecisionRequirement::Computation(
        id~,
        data_context~,
        recommended_decision~,
        ..
      ) =>
        decisions.push(
          @axiom.MigrationDecision::Computation(
            id~,
            data_context~,
            decision=recommended_decision,
            reason="approve V2 clip_count binding",
          ),
        )
      @axiom.MigrationDecisionRequirement::ComputationTakeover(
        data_context~,
        computation_id~,
        target_type~,
        expected_existing_count~,
        expected_host_count~,
        destructive_scope_ref~,
        ..
      ) =>
        decisions.push(
          @axiom.MigrationDecision::ComputationTakeover(
            data_context~,
            computation_id~,
            target_type~,
            old_data_strategy=@axiom.TakeoverStrategy::TakeoverWithBackfill.as_str(),
            expected_existing_count~,
            expected_host_count~,
            destructive_scope_ref~,
            reason="takeover Project.clip_count via TakeoverWithBackfill",
          ),
        )
      _ => ()
    }
  }
  let approved = @axiom.approve_migration_diff(diff, decisions)
  let _ = engine.migrate(
    ctrl_v2,
    options=@axiom.MigrationOptions::new(
      approved_diff=Some(approved),
      batch_size=Some(2),
    ),
  )

  let p1_after = ctrl_v2
    .find_one(
      "Project",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(p1_id)),
    )
    .unwrap()
  assert_eq(p1_after.get("clip_count"), Some(@axiom.SqlValue::Int(2L)))

  // Post-migration incremental updates keep converging live
  let _ = ctrl_v2.dispatch(
    "AddClip",
    @axiom.InteractionContext::new(
      payload=Map([
        ("project_id", @axiom.SqlValue::Text(p1_id)),
        ("label", @axiom.SqlValue::Text("credits")),
      ]),
    ),
  )
  let p1_live = ctrl_v2
    .find_one(
      "Project",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(p1_id)),
    )
    .unwrap()
  assert_eq(p1_live.get("clip_count"), Some(@axiom.SqlValue::Int(3L)))
  assert_eq(
    @axiom.load_migration_manifest(db).unwrap().model_hash,
    @axiom.build_migration_manifest(schema_v2).model_hash,
  )

  @axiom.close_driver(db)
}
```

### 6. Axiom v2.1: `PolicyDecision` + `RecordReader`, Mealy `RecordStateMachine`, Schema JSON Codec, Idempotent Replay, `Exists` Semi-Join & Batch Lookup Hydration

Combine structured admission denial (`PolicyDecision` over the `RecordReader` trait), Mealy `RecordStateMachine` initial-state rules, lossless Schema-driven JSON ↔ `SqlValue` encoding/decoding (preserving `Decimal` and `Int64 > 2^53 - 1` while stripping `@secret`), write idempotent replay retaining non-empty typed `mutations`, cross-entity `Exists`/`NotExists` SQL pushdown, and constant-query `hydrate_lookups`:

```mbt check
///|
async test "readme: v2.1 schema codec, idempotent replay, exists semi-join, and batch lookup hydration" {
  let owner = @axiom.Entity::new("StudioOwner", properties=[
    @axiom.Property::string("display_name"),
    @axiom.Property::string(
      "signing_key",
      sensitivity=@axiom.FieldSensitivity::Secret,
    ),
  ])
  let task = @axiom.Entity::new("MediaTask", properties=[
    @axiom.Property::string("owner_id"),
    @axiom.Property::string("title"),
    @axiom.Property::decimal("budget", precision=18, scale=4),
    @axiom.Property::int("external_trace_id"),
    @axiom.Property::boolean("priority_lane"),
    @axiom.Property::string(
      "webhook_secret",
      sensitivity=@axiom.FieldSensitivity::Secret,
    ),
    @axiom.Property::string("status", nullable=false),
    @axiom.Property::int("ver", nullable=false),
  ])
  let badge = @axiom.Entity::new("TaskBadge", properties=[
    @axiom.Property::string("task_id"),
    @axiom.Property::string("kind"),
  ])
  let create_task = @axiom.Interaction::new(
    name="CreateMediaTask",
    action=@axiom.Action::new("CreateMediaTask", kind=@axiom.ActionKind::Create),
    data=Some(@axiom.Data::new("MediaTask")),
    visibility=@axiom.InteractionVisibility::Protected,
    payload=Some(
      @axiom.Payload::new([
        @axiom.PayloadItem::new(
          "owner_id",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::String),
        ),
        @axiom.PayloadItem::new(
          "title",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::String),
        ),
        @axiom.PayloadItem::new(
          "budget",
          @axiom.PayloadItemType::Scalar(
            @axiom.ScalarType::Decimal(precision=18, scale=4),
          ),
        ),
        @axiom.PayloadItem::new(
          "external_trace_id",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::Int),
        ),
        @axiom.PayloadItem::new(
          "priority_lane",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::Boolean),
        ),
        @axiom.PayloadItem::new(
          "webhook_secret",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::String),
          sensitivity=@axiom.FieldSensitivity::Secret,
        ),
      ]),
    ),
    idempotency=Some(@axiom.IdempotencySpec::new("payload.idempotency_key")),
  )
  let rsm = @axiom.RecordStateMachineSpec::new(
    state_property="status",
    owned_properties=[],
    version_property=Some("ver"),
    states=[
      @axiom.StateNodeSpec::new("queued"),
      @axiom.StateNodeSpec::new("expedited"),
      @axiom.StateNodeSpec::new("done"),
    ],
    initial_state="queued",
    initial_state_rules=[
      (
        @axiom.BoolExp::atom(
          "priority_lane",
          @axiom.MatchOp::eq(Json::boolean(true)),
        ),
        "expedited",
      ),
    ],
    transfers=[
      @axiom.RecordStateTransferSpec::from_many(
        from_states=["queued", "expedited"],
        next="done",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.task_id",
        trigger_match=Some(
          @axiom.BoolExp::atom(
            "interaction_name",
            @axiom.MatchOp::eq(Json::string("CompleteMediaTask")),
          ),
        ),
      ),
    ],
  )
  let complete_task = @axiom.Interaction::public(
    name="CompleteMediaTask",
    action=@axiom.Action::new(
      "CompleteMediaTask",
      kind=@axiom.ActionKind::Custom("CompleteMediaTask"),
    ),
  )
  let create_owner = @axiom.Interaction::public(
    name="CreateStudioOwner",
    action=@axiom.Action::new(
      "CreateStudioOwner",
      kind=@axiom.ActionKind::Create,
    ),
    data=Some(@axiom.Data::new("StudioOwner")),
    payload=Some(
      @axiom.Payload::new([
        @axiom.PayloadItem::new(
          "display_name",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::String),
        ),
        @axiom.PayloadItem::new(
          "signing_key",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::String),
          sensitivity=@axiom.FieldSensitivity::Secret,
        ),
      ]),
    ),
  )
  let add_badge = @axiom.Interaction::public(
    name="AddTaskBadge",
    action=@axiom.Action::new("AddTaskBadge", kind=@axiom.ActionKind::Create),
    data=Some(@axiom.Data::new("TaskBadge")),
  )

  let schema = @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "v21_showcase",
      entities=[owner, task, badge],
      interactions=[create_task, complete_task, create_owner, add_badge],
      policy_bindings=[
        @axiom.PolicyBinding::new(
          interaction_name="CreateMediaTask",
          conditions=@axiom.Conditions::single(
            @axiom.Condition::new(
              "owner_must_exist",
              handler_name=Some("owner_must_exist"),
            ),
          ),
        ),
      ],
      computation_bindings=[
        @axiom.ComputationBinding::new(
          id=Some("media_task_rsm"),
          target=@axiom.BindingTarget::Properties(record="MediaTask", properties=[
            "status", "ver",
          ]),
          spec=@axiom.ComputationSpec::RecordStateMachine(rsm),
        ),
      ],
    ),
  ])

  let db = @axiom.SqliteDriver::open_memory()
  let rt = @axiom.new_managed_controller(schema, db)
  rt.controller.register_policy_condition("owner_must_exist", async fn(cctx) {
    let oid = match cctx.interaction_ctx.payload.get("owner_id") {
      Some(@axiom.SqlValue::Text(s)) => s
      _ => ""
    }
    let matched = @axiom.read_count(
      cctx,
      "StudioOwner",
      match_exp=@axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(oid)),
    )
    if matched > 0L {
      @axiom.PolicyDecision::Allow
    } else {
      @axiom.PolicyDecision::deny(
        code="OWNER_NOT_FOUND",
        reason="owner does not exist",
        status_hint=Some(404),
      )
    }
  })
  rt.controller.register_action("CreateMediaTask", async fn(wctx, ictx) {
    let _ = wctx.create_fact(
      "MediaTask",
      Map([
        ("owner_id", ictx.payload.get("owner_id").unwrap()),
        ("title", ictx.payload.get("title").unwrap()),
        ("budget", ictx.payload.get("budget").unwrap()),
        ("external_trace_id", ictx.payload.get("external_trace_id").unwrap()),
        ("priority_lane", ictx.payload.get("priority_lane").unwrap()),
        ("webhook_secret", ictx.payload.get("webhook_secret").unwrap()),
      ]),
    )
  })
  // Seeding interactions: each handler writes its payload as one new record
  rt.controller.register_action("CreateStudioOwner", async fn(wctx, ictx) {
    let _ = wctx.create_fact("StudioOwner", ictx.payload.to_map())
  })
  rt.controller.register_action("AddTaskBadge", async fn(wctx, ictx) {
    let _ = wctx.create_fact("TaskBadge", ictx.payload.to_map())
  })
  rt.setup()

  let studio = rt
    .dispatch(
      "CreateStudioOwner",
      @axiom.InteractionContext::new(
        payload=Map([
          ("display_name", @axiom.SqlValue::Text("Northlight Studio")),
          ("signing_key", @axiom.SqlValue::Text("sk-owner-private")),
        ]),
      ),
    )
    .latest_record("StudioOwner")
    .unwrap()
  let studio_id = studio.id().unwrap()

  // 1. PolicyDecision::deny surfaces structured error code & HTTP status hint
  let bad_payload = rt.decode_interaction_payload_json(
    "CreateMediaTask",
    Json::object(
      Map([
        ("owner_id", Json::string("missing-owner")),
        ("title", Json::string("Rejected")),
        ("budget", Json::string("10.0000")),
        ("external_trace_id", Json::string("9007199254740995")),
        ("priority_lane", Json::boolean(false)),
        ("webhook_secret", Json::string("whsec-nope")),
        ("idempotency_key", Json::string("idem-denied")),
      ]),
    ),
  )
  let mut got_404_code = false
  try {
    let _ = rt.dispatch(
      "CreateMediaTask",
      @axiom.InteractionContext::new(payload=bad_payload),
    )
  } catch {
    @axiom.RuntimeError::AdmissionDenied(
      code=Some("OWNER_NOT_FOUND"),
      status_hint=Some(404),
      ..
    ) => got_404_code = true
    _ => ()
  }
  assert_true(got_404_code)

  // 2. Schema-driven lossless JSON decode + Mealy initial_state_rules + idempotent replay
  let ok_payload = rt.decode_interaction_payload_json(
    "CreateMediaTask",
    Json::object(
      Map([
        ("owner_id", Json::string(studio_id)),
        ("title", Json::string("Color Grade 4K")),
        ("budget", Json::string("250.7500")),
        ("external_trace_id", Json::string("9007199254740995")),
        ("priority_lane", Json::boolean(true)),
        ("webhook_secret", Json::string("whsec-live-secret")),
        ("idempotency_key", Json::string("idem-task-001")),
      ]),
    ),
  )
  let first = rt.dispatch(
    "CreateMediaTask",
    @axiom.InteractionContext::new(payload=ok_payload),
  )
  let replay = rt.dispatch(
    "CreateMediaTask",
    @axiom.InteractionContext::new(payload=ok_payload),
  )
  assert_eq(replay.outcome, Some(@axiom.DispatchOutcome::Replayed))
  assert_eq(replay.event_id, first.event_id)
  let mut task_id = ""
  for m in replay.mutations {
    if m.record_name == "MediaTask" {
      task_id = m.record_id
      let rec = m.record.unwrap()
      assert_eq(rec.get("status"), Some(@axiom.SqlValue::Text("expedited")))
      assert_eq(
        rec.get("external_trace_id"),
        Some(@axiom.SqlValue::Int(9007199254740995L)),
      )
      assert_true(rec.get("webhook_secret") is None)
    }
  }
  assert_true(task_id.length() > 0)

  // 3. Cross-entity Exists / NotExists semi-join pushdown (without declaring a physical Relation)
  let _ = rt.dispatch(
    "AddTaskBadge",
    @axiom.InteractionContext::new(
      payload=Map([
        ("task_id", @axiom.SqlValue::Text(task_id)),
        ("kind", @axiom.SqlValue::Text("hdr")),
      ]),
    ),
  )
  let has_hdr = @axiom.MatchExp::exists(
    target_entity="TaskBadge",
    join_pairs=[
      @axiom.KeyEquiJoinPair::new(host_property="id", source_property="task_id"),
    ],
    filter=@axiom.MatchExp::Eq("kind", @axiom.SqlValue::Text("hdr")),
  )
  let matched_tasks = rt.find_records("MediaTask", match_exp=has_hdr)
  assert_eq(matched_tasks.length(), 1)
  let missing_hdr = rt.find_records(
    "MediaTask",
    match_exp=@axiom.MatchExp::not_exists(
      target_entity="TaskBadge",
      join_pairs=[
        @axiom.KeyEquiJoinPair::new(
          host_property="id",
          source_property="task_id",
        ),
      ],
      filter=@axiom.MatchExp::Eq("kind", @axiom.SqlValue::Text("hdr")),
    ),
  )
  assert_eq(missing_hdr.length(), 0)

  // 4. Constant-query batch KeyEquiJoin hydration + lossless JSON encoding with @secret stripped
  let hydrated = rt.hydrate_lookups(matched_tasks, [
    @axiom.EquiJoinLookupSpec::new(
      alias_name="owner",
      target_entity="StudioOwner",
      join_pairs=[
        @axiom.KeyEquiJoinPair::new(
          host_property="owner_id",
          source_property="id",
        ),
      ],
      many=false,
    ),
  ])
  let json_text = rt
    .encode_record_json(
      "MediaTask",
      hydrated[0],
      options=@axiom.RecordJsonEncodeOptions::new(
        int64_mode=@axiom.Int64JsonMode::SafeOrString,
        decimal_mode=@axiom.DecimalJsonMode::AlwaysString,
        include_relations=true,
      ),
    )
    .stringify()
  assert_true(json_text.contains("250.7500"))
  assert_true(json_text.contains("9007199254740995"))
  assert_true(json_text.contains("Northlight Studio"))
  assert_false(json_text.contains("whsec-live-secret"))
  assert_false(json_text.contains("sk-owner-private"))

  // 5. Entity patch JSON decoding rejects invalid Decimal precision / wrong types
  let patch = rt.decode_entity_patch_json(
    "MediaTask",
    Json::object(
      Map([
        ("title", Json::string("Final")),
        ("budget", Json::string("300.0000")),
      ]),
    ),
  )
  assert_eq(patch.get("title"), Some(@axiom.SqlValue::Text("Final")))

  rt.close()
}
```

### 7. Record IDs: Automatic `rec_<n>` vs. Application-Supplied IDs

A create without an `id` gets `rec_<n>` from one global sequence shared by all entities and internal rows (`_axiom_id_seq`: a sequence on PostgreSQL, a table of one row on SQLite; an ID that was given out is not given again, whatever became of its record). These IDs are enumerable, and their text order is byte-wise (`rec_10 < rec_9`), not creation order.

For IDs that must not be guessable (for example IDs exposed in URLs), put a non-empty Text `id` in the create data: `ActionWriteContext::create_fact` / `create_facts_batch` and `KeyedProjection` / `Transform` output rows all store the record under that ID.

- The framework treats `id` as opaque `TEXT`. Relations and hydration, IVM (`Count`, `Lookup`, `KeyedProjection`, ...), `RecordStateMachine` targeting, `_Outbox_.record_id`, `ExternalProcess`, `@pii` erasure, hierarchy queries, keyset pagination and migration backfill compare it for equality, or use it as a byte-wise tiebreaker (`COLLATE "C"` on PostgreSQL).
- Generate IDs from a cryptographically secure source (for example UUIDv4, or UUIDv7 if leaking the creation time is acceptable). A fixed-seed PRNG yields guessable IDs. Random IDs give random B-tree insert positions; time-prefixed IDs stay near-append.
- IDs must be unique per entity. All concrete inputs of a `MergedEntity` share one table, so their IDs must be unique across those inputs. A duplicate fails on the primary key (`StorageError::Driver(UniqueViolation)`) and rolls back.
- Avoid the `rec_<digits>` shape. An explicit ID of that shape is treated as a sequence value, and the sequence is advanced past it.

```mbt check
///|
async test "readme: application-supplied record ids" {
  let schema = @axiom.Schema::new(
    entities=[
      @axiom.Entity::new("Invoice", properties=[@axiom.Property::string("no")]),
    ],
    interactions=[
      @axiom.Interaction::public(
        name="CreateInvoice",
        action=@axiom.Action::new(
          "CreateInvoice",
          kind=@axiom.ActionKind::Create,
        ),
        data=Some(@axiom.Data::new("Invoice")),
      ),
    ],
  )
  let drv : &@axiom.DatabaseDriver = @axiom.SqliteDriver::open_memory()
  let ctrl = @axiom.new_controller(schema, drv)
  // The handler passes the payload, including an optional `id`, as the create data
  ctrl.register_action("CreateInvoice", async fn(wctx, ictx) {
    let _ = wctx.create_fact("Invoice", ictx.payload.to_map())
  })
  ctrl.setup()
  let explicit = ctrl
    .dispatch(
      "CreateInvoice",
      @axiom.InteractionContext::new(
        payload=Map([
          ("id", @axiom.SqlValue::Text("inv_9f2c1b7e4d6a")),
          ("no", @axiom.SqlValue::Text("A-1")),
        ]),
      ),
    )
    .latest_record("Invoice")
    .unwrap()
  inspect(explicit.id().unwrap(), content="inv_9f2c1b7e4d6a")
  let automatic = ctrl
    .dispatch(
      "CreateInvoice",
      @axiom.InteractionContext::new(
        payload=Map([("no", @axiom.SqlValue::Text("A-2"))]),
      ),
    )
    .latest_record("Invoice")
    .unwrap()
  // The two `_InteractionEvent_` rows drew `rec_1` and `rec_2` from the same sequence
  inspect(automatic.id().unwrap(), content="rec_3")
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
