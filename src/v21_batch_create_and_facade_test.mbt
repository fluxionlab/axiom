///|
/// Full-stack end-to-end tests and performance benchmarks (SQLite + real PostgreSQL)
/// for single-transaction `create_facts_batch` of `ActionWriteContext`, dispatched alone
/// and inside a business transaction, and of the test writer (with IVM convergence,
/// `OutboxSpec`, `ExternalProcessSpec`, `ScheduledTriggerSpec`, `SAVEPOINT` rollback,
/// error rollback), plus root `@axiom` facade verification for index degradation switches.

///|
async fn run_batch_create_full_stack(
  drv : &@axiom.DatabaseDriver,
  label : String,
) -> Unit {
  let bucket = @axiom.Entity::new("BatchBucket", properties=[
    @axiom.Property::string("code"),
    @axiom.Property::int("item_cnt", nullable=true),
    @axiom.Property::int("amount_sum", nullable=true),
  ])
  let task = @axiom.Entity::new(
    "BatchTask",
    properties=[
      @axiom.Property::string("bucket_code"),
      @axiom.Property::int("amount"),
      @axiom.Property::string("state"),
      @axiom.Property::int("attempt_fence", nullable=true),
      @axiom.Property::string("ep_outcome", nullable=true),
      @axiom.Property::int("due_at", nullable=true),
      @axiom.Property::string("due_status", nullable=true),
    ],
    check_constraints=[
      @axiom.CheckConstraint::new(
        "chk_amount_nonneg",
        @axiom.ScalarExpr::Compare(
          op=@axiom.ScalarCompareOp::Gte,
          lhs=@axiom.ScalarExpr::Column("amount"),
          rhs=@axiom.ScalarExpr::IntLit(0L),
        ),
      ),
    ],
  )
  let jk = @axiom.JoinKeySpec::equi_join([
    @axiom.KeyEquiJoinPair::new(
      host_property="code",
      source_property="bucket_code",
    ),
  ])
  let b_cnt = @axiom.ComputationBinding::new(
    target=@axiom.BindingTarget::Property(
      record="BatchBucket",
      property="item_cnt",
    ),
    join_key=Some(jk),
    spec=@axiom.ComputationSpec::Count(
      @axiom.CountSpec::new(record_name="BatchTask"),
    ),
  )
  let b_sum = @axiom.ComputationBinding::new(
    target=@axiom.BindingTarget::Property(
      record="BatchBucket",
      property="amount_sum",
    ),
    join_key=Some(jk),
    spec=@axiom.ComputationSpec::Summation(
      @axiom.SummationSpec::new(record_name="BatchTask", value_field="amount"),
    ),
  )
  let ob = @axiom.OutboxSpec::new(
    name="ob_task_created",
    topic="tasks.created",
    source_record="BatchTask",
    mutation_types=[@axiom.MutationEventKind::Create],
    payload_fields=["bucket_code", "amount"],
  )
  let ep = @axiom.ExternalProcessSpec::new(
    name="ep_task_run",
    host_entity="BatchTask",
    attempt_fence_property="attempt_fence",
    trigger_match=Some(
      @axiom.BoolExp::atom("state", @axiom.MatchOp::eq(Json::string("queued"))),
    ),
    outbox_topic="tasks.ep.dispatch",
    on_completed=[
      @axiom.FieldPatchSpec::new(
        property="ep_outcome",
        expr=@axiom.FieldPatchExpr::literal(Json::string("done")),
      ),
    ],
  )
  let st = @axiom.ScheduledTriggerSpec::new(
    name="st_task_due",
    host_entity="BatchTask",
    due_at_property="due_at",
    on_due_patches=[
      @axiom.FieldPatchSpec::new(
        property="due_status",
        expr=@axiom.FieldPatchExpr::literal(Json::string("overdue")),
      ),
    ],
  )
  let batch_inter = @axiom.Interaction::new(
    name="ImportTasks",
    action=@axiom.Action::new("ImportTasks"),
    visibility=@axiom.InteractionVisibility::Public,
  )
  let batch_row_inter = @axiom.Interaction::new(
    name="ImportTaskRow",
    action=@axiom.Action::new("ImportTaskRow"),
    visibility=@axiom.InteractionVisibility::Public,
  )
  let schema = @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "batch_mod",
      entities=[bucket, task],
      interactions=[batch_inter, batch_row_inter],
      computation_bindings=[b_cnt, b_sum],
      outboxes=[ob],
      external_processes=[ep],
      scheduled_triggers=[st],
    ),
  ])
  let clock = @axiom.ManualClock::new(initial_ms=1_000_000L)
  let managed = @axiom.new_managed_controller(
    schema,
    drv,
    clock=(clock : &@axiom.Clock),
  )
  let ctrl = managed.controller
  let outbox = managed.outbox.unwrap()
  let triggers = managed.triggers.unwrap()

  ctrl.register_action("ImportTasks", async fn(ctx, _ictx) {
    let batch : Array[Map[String, @axiom.SqlValue]] = [
      Map([
        ("bucket_code", @axiom.SqlValue::Text("b1")),
        ("amount", @axiom.SqlValue::Int(10L)),
        ("state", @axiom.SqlValue::Text("queued")),
        ("due_at", @axiom.SqlValue::Int(1_005_000L)),
      ]),
      Map([
        ("bucket_code", @axiom.SqlValue::Text("b2")),
        ("amount", @axiom.SqlValue::Int(20L)),
        ("state", @axiom.SqlValue::Text("idle")),
      ]),
    ]
    let _ = ctx.create_facts_batch("BatchTask", batch)
  })
  ctrl.register_action("ImportTaskRow", async fn(ctx, ictx) {
    let _ = ctx.create_facts_batch("BatchTask", [
      Map([ for name, value in ictx.payload => (name, value) ]),
    ])
  })
  ctrl.setup()

  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_facts_batch("BatchBucket", [
      Map([
        ("id", @axiom.SqlValue::Text("b1")),
        ("code", @axiom.SqlValue::Text("b1")),
      ]),
      Map([
        ("id", @axiom.SqlValue::Text("b2")),
        ("code", @axiom.SqlValue::Text("b2")),
      ]),
    ])

  // 1. Empty batch safe no-op
  let empty = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_facts_batch("BatchTask", [])
  assert_eq(empty.length(), 0)

  // 2. create_facts_batch of the test writer triggers IVM + Outbox + ExternalProcess + ScheduledTrigger atomically
  let created1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_facts_batch("BatchTask", [
      Map([
        ("bucket_code", @axiom.SqlValue::Text("b1")),
        ("amount", @axiom.SqlValue::Int(15L)),
        ("state", @axiom.SqlValue::Text("queued")),
        ("due_at", @axiom.SqlValue::Int(1_002_000L)),
      ]),
      Map([
        ("bucket_code", @axiom.SqlValue::Text("b1")),
        ("amount", @axiom.SqlValue::Int(25L)),
        ("state", @axiom.SqlValue::Text("idle")),
      ]),
    ])
  assert_eq(created1.length(), 2)
  let b1_after1 = ctrl
    .find_one(
      "BatchBucket",
      @axiom.MatchExp::Eq("code", @axiom.SqlValue::Text("b1")),
    )
    .unwrap()
  assert_eq(b1_after1.get("item_cnt"), Some(@axiom.SqlValue::Int(2L)))
  assert_eq(b1_after1.get("amount_sum"), Some(@axiom.SqlValue::Int(40L)))

  // Verify Outbox (2 tasks.created + 1 tasks.ep.dispatch), ExternalProcess fence, and ScheduledTrigger
  let ob_rows1 = drv.query(
    "SELECT topic FROM \"_Outbox_\" ORDER BY topic ASC",
    [],
  )
  assert_eq(ob_rows1.length(), 3)
  let task0_db = ctrl
    .find_one(
      "BatchTask",
      @axiom.MatchExp::Eq(
        "id",
        @axiom.SqlValue::Text(created1[0].id().unwrap()),
      ),
    )
    .unwrap()
  assert_eq(task0_db.get("attempt_fence"), Some(@axiom.SqlValue::Int(1L)))
  let trig_rows1 = drv.query("SELECT id FROM \"_ScheduledTrigger_\"", [])
  assert_eq(trig_rows1.length(), 1)

  // 3. ActionWriteContext::create_facts_batch via Interaction dispatch
  let _ = ctrl.dispatch("ImportTasks", @axiom.InteractionContext::new())
  let b1_after2 = ctrl
    .find_one(
      "BatchBucket",
      @axiom.MatchExp::Eq("code", @axiom.SqlValue::Text("b1")),
    )
    .unwrap()
  let b2_after2 = ctrl
    .find_one(
      "BatchBucket",
      @axiom.MatchExp::Eq("code", @axiom.SqlValue::Text("b2")),
    )
    .unwrap()
  assert_eq(b1_after2.get("item_cnt"), Some(@axiom.SqlValue::Int(3L)))
  assert_eq(b1_after2.get("amount_sum"), Some(@axiom.SqlValue::Int(50L)))
  assert_eq(b2_after2.get("item_cnt"), Some(@axiom.SqlValue::Int(1L)))
  assert_eq(b2_after2.get("amount_sum"), Some(@axiom.SqlValue::Int(20L)))

  // 4. The same batch write dispatched inside a business transaction + SAVEPOINT rollback
  let _ = ctrl.run_in_business_transaction(
    @axiom.BusinessTransactionOptions::new(name="bt_batch_" + label),
    async fn(bt) {
      let _ = bt.dispatch(
        "ImportTaskRow",
        @axiom.InteractionContext::new(
          payload=Map([
            ("bucket_code", @axiom.SqlValue::Text("b2")),
            ("amount", @axiom.SqlValue::Int(30L)),
            ("state", @axiom.SqlValue::Text("queued")),
            ("due_at", @axiom.SqlValue::Int(1_009_000L)),
          ]),
        ),
      )
      // Rolled-back savepoint batch must leak zero rows, zero IVM delta, and zero Outbox/Trigger entries
      let mut sp_failed = false
      try {
        let _ : Unit = bt.with_savepoint(async fn(sp_bt) {
          let _ = sp_bt.dispatch(
            "ImportTaskRow",
            @axiom.InteractionContext::new(
              payload=Map([
                ("bucket_code", @axiom.SqlValue::Text("b2")),
                ("amount", @axiom.SqlValue::Int(999L)),
                ("state", @axiom.SqlValue::Text("queued")),
                ("due_at", @axiom.SqlValue::Int(1_001_000L)),
              ]),
            ),
          )
          raise @axiom.RuntimeError::Unsupported(
            "deliberate savepoint rollback",
          )
        })
      } catch {
        @axiom.RuntimeError::Unsupported(_) => sp_failed = true
        other =>
          abort(
            "[" +
            label +
            "] expected Unsupported in savepoint rollback, got: " +
            @debug.to_string(other),
          )
      }
      assert_true(sp_failed)
      ()
    },
  )
  let b2_after3 = ctrl
    .find_one(
      "BatchBucket",
      @axiom.MatchExp::Eq("code", @axiom.SqlValue::Text("b2")),
    )
    .unwrap()
  assert_eq(b2_after3.get("item_cnt"), Some(@axiom.SqlValue::Int(2L)))
  assert_eq(b2_after3.get("amount_sum"), Some(@axiom.SqlValue::Int(50L)))
  // Total tasks = 5 (2 + 2 + 1), queued = 3 -> Outbox = 5 created + 3 ep.dispatch = 8
  let ob_claimed = outbox.claim_outbox_batch(drv, "w1", limit=20)
  assert_eq(ob_claimed.length(), 8)
  // Total triggers = 3 (none leaked from rolled-back savepoint)
  clock.advance(20_000L)
  let fired = triggers.drain_due_triggers(ctrl)
  assert_eq(fired.length(), 3)

  // 5. Batch CheckConstraint failure rolls back entire batch (zero partial rows / zero extra Outbox)
  let mut got_chk_err = false
  try {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_facts_batch("BatchTask", [
        Map([
          ("bucket_code", @axiom.SqlValue::Text("b1")),
          ("amount", @axiom.SqlValue::Int(5L)),
          ("state", @axiom.SqlValue::Text("idle")),
        ]),
        Map([
          ("bucket_code", @axiom.SqlValue::Text("b1")),
          ("amount", @axiom.SqlValue::Int(-1L)),
          ("state", @axiom.SqlValue::Text("idle")),
        ]),
      ])
  } catch {
    @axiom.RuntimeError::Storage(
      @axiom.StorageError::CheckConstraintViolation(..),
    ) => got_chk_err = true
    other =>
      abort(
        "[" +
        label +
        "] expected CheckConstraintViolation, got: " +
        @debug.to_string(other),
      )
  }
  assert_true(got_chk_err)
  let b1_after_fail = ctrl
    .find_one(
      "BatchBucket",
      @axiom.MatchExp::Eq("code", @axiom.SqlValue::Text("b1")),
    )
    .unwrap()
  assert_eq(b1_after_fail.get("item_cnt"), Some(@axiom.SqlValue::Int(3L)))
}

///|
async test "create_facts_batch end-to-end with IVM, Outbox, ExternalProcess, ScheduledTrigger, and SAVEPOINT (SQLite & Postgres)" {
  let sq = @axiom.SqliteDriver::open_memory()
  let sdrv : &@axiom.DatabaseDriver = (sq : &@axiom.DatabaseDriver)
  defer @async.protect_from_cancel(async fn() { sdrv.close() })
  run_batch_create_full_stack(sdrv, "sqlite")

  @axiom.with_isolated_pg_db("v21_batch_create_full", async fn(pg) {
    run_batch_create_full_stack((pg : &@axiom.DatabaseDriver), "postgres")
  })
}

///|
async fn run_batch_260_benchmark(
  drv : &@axiom.DatabaseDriver,
  label : String,
) -> Unit {
  let bucket = @axiom.Entity::new("PerfBucket", properties=[
    @axiom.Property::string("code"),
    @axiom.Property::int("cnt", nullable=true),
    @axiom.Property::int("total", nullable=true),
  ])
  let row_ent = @axiom.Entity::new("PerfRow", properties=[
    @axiom.Property::string("bucket_code"),
    @axiom.Property::int("amount"),
    @axiom.Property::string("note"),
  ])
  let jk = @axiom.JoinKeySpec::equi_join([
    @axiom.KeyEquiJoinPair::new(
      host_property="code",
      source_property="bucket_code",
    ),
  ])
  // Batch import: one interaction whose handler writes the rows staged in
  // `staged_rows` into the entity named by the payload with a single
  // `ActionWriteContext::create_facts_batch`; single-row create: one
  // interaction whose handler writes its payload as one `PerfRow`.
  let import_rows = @axiom.Interaction::new(
    name="ImportPerfRows",
    action=@axiom.Action::new("ImportPerfRows"),
    visibility=@axiom.InteractionVisibility::Public,
  )
  let create_row = @axiom.Interaction::new(
    name="CreatePerfRow",
    action=@axiom.Action::new("CreatePerfRow"),
    visibility=@axiom.InteractionVisibility::Public,
  )
  let schema = @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "perf_batch_mod",
      entities=[bucket, row_ent],
      interactions=[import_rows, create_row],
      computation_bindings=[
        @axiom.ComputationBinding::new(
          target=@axiom.BindingTarget::Property(
            record="PerfBucket",
            property="cnt",
          ),
          join_key=Some(jk),
          spec=@axiom.ComputationSpec::Count(
            @axiom.CountSpec::new(record_name="PerfRow"),
          ),
        ),
        @axiom.ComputationBinding::new(
          target=@axiom.BindingTarget::Property(
            record="PerfBucket",
            property="total",
          ),
          join_key=Some(jk),
          spec=@axiom.ComputationSpec::Summation(
            @axiom.SummationSpec::new(
              record_name="PerfRow",
              value_field="amount",
            ),
          ),
        ),
      ],
    ),
  ])
  let managed = @axiom.new_managed_controller(schema, drv)
  let ctrl = managed.controller
  let staged_rows : Ref[Array[Map[String, @axiom.SqlValue]]] = Ref([])
  let imported : Ref[Array[@axiom.Record]] = Ref([])
  ctrl.register_action("ImportPerfRows", async fn(wctx, ictx) {
    let entity_name = match ictx.payload.get("entity") {
      Some(@axiom.SqlValue::Text(name)) => name
      _ => abort("ImportPerfRows expects a text `entity` payload item")
    }
    imported.val = wctx.create_facts_batch(entity_name, staged_rows.val)
  })
  ctrl.register_action("CreatePerfRow", async fn(wctx, ictx) {
    let _ = wctx.create_fact(
      "PerfRow",
      Map([ for name, value in ictx.payload => (name, value) ]),
    )
  })
  ctrl.setup()
  let import_into = async fn(
    entity_name : String,
    rows : Array[Map[String, @axiom.SqlValue]],
  ) -> Array[@axiom.Record] {
    staged_rows.val = rows
    imported.val = []
    let _ = ctrl.dispatch(
      "ImportPerfRows",
      @axiom.InteractionContext::new(
        payload=Map([("entity", @axiom.SqlValue::Text(entity_name))]),
      ),
    )
    imported.val
  }

  let bucket_rows : Array[Map[String, @axiom.SqlValue]] = []
  for b = 0; b < 5; b = b + 1 {
    let code = "grp_" + b.to_string()
    bucket_rows.push(
      Map([
        ("id", @axiom.SqlValue::Text(code)),
        ("code", @axiom.SqlValue::Text(code)),
      ]),
    )
  }
  let _ = import_into("PerfBucket", bucket_rows)

  let n = 260
  let batch_input : Array[Map[String, @axiom.SqlValue]] = []
  for i = 0; i < n; i = i + 1 {
    batch_input.push(
      Map([
        ("bucket_code", @axiom.SqlValue::Text("grp_" + (i % 5).to_string())),
        ("amount", @axiom.SqlValue::Int((i + 1).to_int64())),
        ("note", @axiom.SqlValue::Text("batch_row_" + i.to_string())),
      ]),
    )
  }
  // Warm up scheduler & statement caches once before timing
  let _ = import_into("PerfRow", [])

  let t0 = @driver.current_time_ms()
  let inserted = import_into("PerfRow", batch_input)
  let batch_ms = @driver.current_time_ms() - t0
  assert_eq(inserted.length(), n)

  // Verify exact IVM convergence across all 5 buckets (52 rows per bucket)
  let mut sum_cnt = 0L
  let mut sum_tot = 0L
  for b = 0; b < 5; b = b + 1 {
    let rec = ctrl
      .find_one(
        "PerfBucket",
        @axiom.MatchExp::Eq(
          "code",
          @axiom.SqlValue::Text("grp_" + b.to_string()),
        ),
      )
      .unwrap()
    let c = match rec.get("cnt") {
      Some(@axiom.SqlValue::Int(v)) => v
      _ => abort("expected int cnt")
    }
    let t = match rec.get("total") {
      Some(@axiom.SqlValue::Int(v)) => v
      _ => abort("expected int total")
    }
    assert_eq(c, 52L)
    sum_cnt = sum_cnt + c
    sum_tot = sum_tot + t
  }
  assert_eq(sum_cnt, 260L)
  // Sum 1..260 = 260 * 261 / 2 = 33930
  assert_eq(sum_tot, 33930L)

  // Compare against 260 separate single-row create_fact interactions
  let t1 = @driver.current_time_ms()
  for i = 0; i < n; i = i + 1 {
    let _ = ctrl.dispatch(
      "CreatePerfRow",
      @axiom.InteractionContext::new(
        payload=Map([
          ("bucket_code", @axiom.SqlValue::Text("grp_" + (i % 5).to_string())),
          ("amount", @axiom.SqlValue::Int((i + 1).to_int64())),
          ("note", @axiom.SqlValue::Text("single_row_" + i.to_string())),
        ]),
      ),
    )
  }
  let single_ms = @driver.current_time_ms() - t1
  println(
    "PERF_CREATE_FACTS_BATCH_260[" +
    label +
    "]: batch_ms=" +
    batch_ms.to_string() +
    " single_260_ms=" +
    single_ms.to_string(),
  )
  assert_true(batch_ms < 500L)
  assert_true(batch_ms < single_ms)
}

///|
async test "create_facts_batch 260-row single-transaction IVM benchmark (SQLite & Postgres)" {
  let sq = @axiom.SqliteDriver::open_memory()
  let sdrv : &@axiom.DatabaseDriver = (sq : &@axiom.DatabaseDriver)
  defer @async.protect_from_cancel(async fn() { sdrv.close() })
  run_batch_260_benchmark(sdrv, "sqlite")

  @axiom.with_isolated_pg_db("v21_batch_260_perf", async fn(pg) {
    run_batch_260_benchmark((pg : &@axiom.DatabaseDriver), "postgres")
  })
}

///|
async test "top-level @axiom facade re-exports unsupported index method degradation helpers and ManagedRuntime config" {
  assert_true(
    @axiom.is_index_method_supported(
      @axiom.Dialect::Postgres,
      @axiom.IndexMethod::Gin,
    ),
  )
  assert_false(
    @axiom.is_index_method_supported(
      @axiom.Dialect::Sqlite,
      @axiom.IndexMethod::Gin,
    ),
  )
  let vec_type = @axiom.CustomPropertyTypeDesc::new(
    "facade_vec",
    sqlite_type="TEXT",
    postgres_type="vector(3)",
  )
  let schema = @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "facade_deg_mod",
      entities=[
        @axiom.Entity::new(
          "FacadeDoc",
          properties=[
            @axiom.Property::string("title"),
            @axiom.Property::custom("emb", vec_type, nullable=true),
          ],
          indexes=[
            @axiom.IndexSpec::new(
              "idx_emb_hnsw",
              ["emb"],
              index_method=@axiom.IndexMethod::Hnsw(
                metric=@axiom.VectorMetric::Cosine,
                m=16,
                ef_construction=64,
              ),
            ),
          ],
        ),
      ],
      custom_property_types=[vec_type],
    ),
  ])
  let sq = @axiom.SqliteDriver::open_memory()
  let sdrv : &@axiom.DatabaseDriver = (sq : &@axiom.DatabaseDriver)
  defer @async.protect_from_cancel(async fn() { sdrv.close() })
  let managed = @axiom.new_managed_controller(
    schema,
    sdrv,
    config=@axiom.ControllerConfig::new(ignore_unsupported_index_methods=true),
  )
  managed.controller.setup()
  let recs = managed.controller
    .test_writer(@test_support.TestCap::mint())
    .create_facts_batch("FacadeDoc", [
      Map([("title", @axiom.SqlValue::Text("hello"))]),
    ])
  assert_eq(recs.length(), 1)
  let mi = managed.controller
    .storage(@kernel.Cap::mint())
    .table_map(@kernel.Cap::mint())
    .managed_indexes()[0]
  assert_true(
    @axiom.should_skip_managed_index(@axiom.Dialect::Sqlite, mi, true),
  )
  assert_false(
    @axiom.should_skip_managed_index(@axiom.Dialect::Sqlite, mi, false),
  )
}
