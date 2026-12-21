///|
/// Axiom v2.1 Mealy `RecordStateMachine` & atomic insert materialization dual-database (SQLite + real PostgreSQL 18),
/// dual-target (native + js) contract & concurrency tests:
/// - Mealy `RecordStateTransferSpec` multi-source `from_states`,
///   `host_match` (literal & `BoolExp::FieldRef` column-to-column comparison),
///   unsatisfied `host_match` -> Skip (no transition), CAS real-state matching
///   (`cur_state != tr.current`), ambiguity rejection, PG concurrent CAS &
///   multi-source self-loop row lock zero lost updates.
/// - `RecordStateMachineSpec.initial_state_rules` with literal
///   `default_value` overlay + atomic insert-time materialization of `NOT NULL`
///   `state_property` and `version_property = 0` across `Controller`,
///   `ActionWriteContext`, and `BusinessTransactionScope` (single & batch),
///   same-transaction visibility before scheduler propagation, `fence_property`
///   protection, `DerivedFieldGuard` preservation, `compute_full` idempotency,
///   custom `compute_value_name` fallback, and relation-hosted `NOT NULL` RSM.
/// - `BoolExp::FieldRef` end-to-end across `FilteredEntity`, `Count`
///   IVM, and `AdmissionLockMode::MatchLock`.

///|
async fn run_mealy_rsm_case(
  drv : &@driver.DatabaseDriver,
  label : String,
) -> Unit {
  let job = @core.Entity::new("MealyJob", properties=[
    @core.Property::string("status", nullable=false),
    @core.Property::int("ver", nullable=false),
    @core.Property::int(
      "retry_count",
      default_value=Some(@core.DefaultValueSpec::Literal(Json::number(0.0))),
    ),
    @core.Property::int(
      "max_retries",
      default_value=Some(@core.DefaultValueSpec::Literal(Json::number(2.0))),
    ),
    @core.Property::int(
      "priority",
      default_value=Some(@core.DefaultValueSpec::Literal(Json::number(1.0))),
    ),
    @core.Property::string("note", nullable=true),
  ])
  let evt = @core.Entity::new("MealyJobEvt", properties=[
    @core.Property::string("job_id"),
    @core.Property::string("kind"),
    @core.Property::int("expected_ver", nullable=true),
    @core.Property::string("msg", nullable=true),
  ])
  let states = [
    @core.StateNodeSpec::new("pending"),
    @core.StateNodeSpec::new("running"),
    @core.StateNodeSpec::new("retrying"),
    @core.StateNodeSpec::new("escalated"),
    @core.StateNodeSpec::new("failed"),
    @core.StateNodeSpec::new("completed"),
    @core.StateNodeSpec::new("cancelled"),
  ]
  let rsm = @core.RecordStateMachineSpec::new(
    state_property="status",
    owned_properties=["retry_count", "note"],
    version_property=Some("ver"),
    states~,
    initial_state="pending",
    transfers=[
      // Start: pending -> running
      @core.RecordStateTransferSpec::new(
        current="pending",
        next="running",
        trigger_record="MealyJobEvt",
        target_id_path="job_id",
        trigger_match=Some(
          @core.BoolExp::atom("kind", @core.MatchOp::Eq(Json::string("start"))),
        ),
      ),
      // Complete: running | retrying -> completed
      @core.RecordStateTransferSpec::from_many(
        from_states=["running", "retrying"],
        next="completed",
        trigger_record="MealyJobEvt",
        target_id_path="job_id",
        trigger_match=Some(
          @core.BoolExp::atom(
            "kind",
            @core.MatchOp::Eq(Json::string("complete")),
          ),
        ),
      ),
      // Multi-source cancel: pending | running | retrying -> cancelled
      @core.RecordStateTransferSpec::from_many(
        from_states=["pending", "running", "retrying"],
        next="cancelled",
        trigger_record="MealyJobEvt",
        target_id_path="job_id",
        trigger_match=Some(
          @core.BoolExp::atom("kind", @core.MatchOp::Eq(Json::string("cancel"))),
        ),
        patch_fields=[
          @core.FieldPatchSpec::new(
            property="note",
            expr=@core.FieldPatchExpr::EventPath("msg"),
          ),
        ],
      ),
      // Same event 'retry' branched by FieldRef host_match:
      // Branch A: retry_count < max_retries -> retrying (including self-loop!) + increment retry_count
      @core.RecordStateTransferSpec::from_many(
        from_states=["running", "retrying"],
        next="retrying",
        trigger_record="MealyJobEvt",
        target_id_path="job_id",
        trigger_match=Some(
          @core.BoolExp::atom("kind", @core.MatchOp::Eq(Json::string("retry"))),
        ),
        host_match=Some(
          @core.BoolExp::field_ref(
            "retry_count",
            @core.ScalarCompareOp::Lt,
            "max_retries",
          ),
        ),
        patch_fields=[
          @core.FieldPatchSpec::new(
            property="retry_count",
            expr=@core.FieldPatchExpr::IncrementInt(
              field="retry_count",
              delta=1L,
            ),
          ),
        ],
      ),
      // Branch B: retry_count >= max_retries -> failed
      @core.RecordStateTransferSpec::from_many(
        from_states=["running", "retrying"],
        next="failed",
        trigger_record="MealyJobEvt",
        target_id_path="job_id",
        trigger_match=Some(
          @core.BoolExp::atom("kind", @core.MatchOp::Eq(Json::string("retry"))),
        ),
        host_match=Some(
          @core.BoolExp::field_ref(
            "retry_count",
            @core.ScalarCompareOp::Gte,
            "max_retries",
          ),
        ),
      ),
      // Escalate guarded by literal host_match (priority >= 10):
      // when priority < 10 -> Skip (no transition, no StateCasMismatch!)
      @core.RecordStateTransferSpec::new(
        current="running",
        next="escalated",
        trigger_record="MealyJobEvt",
        target_id_path="job_id",
        trigger_match=Some(
          @core.BoolExp::atom(
            "kind",
            @core.MatchOp::Eq(Json::string("escalate")),
          ),
        ),
        host_match=Some(
          @core.BoolExp::atom(
            "priority",
            @core.MatchOp::Gte(Json::number(10.0)),
          ),
        ),
      ),
      // Ambiguous overlap on kind == "ambig" from running when priority >= 5
      @core.RecordStateTransferSpec::new(
        current="running",
        next="escalated",
        trigger_record="MealyJobEvt",
        target_id_path="job_id",
        trigger_match=Some(
          @core.BoolExp::atom("kind", @core.MatchOp::Eq(Json::string("ambig"))),
        ),
        host_match=Some(
          @core.BoolExp::atom("priority", @core.MatchOp::Gte(Json::number(5.0))),
        ),
      ),
      @core.RecordStateTransferSpec::new(
        current="running",
        next="failed",
        trigger_record="MealyJobEvt",
        target_id_path="job_id",
        trigger_match=Some(
          @core.BoolExp::atom("kind", @core.MatchOp::Eq(Json::string("ambig"))),
        ),
        host_match=Some(
          @core.BoolExp::atom("priority", @core.MatchOp::Gte(Json::number(1.0))),
        ),
      ),
    ],
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new("mealy_rt_mod", entities=[job, evt], computation_bindings=[
      @core.ComputationBinding::new(
        id=Some("rsm_mealy_job"),
        target=@core.BindingTarget::Properties(record="MealyJob", properties=[
          "status", "ver", "retry_count", "note",
        ]),
        spec=@core.ComputationSpec::RecordStateMachine(rsm),
      ),
    ]),
  ])
  let ctrl = @runtime.Controller::new(schema, drv)
  @computations.register_builtin_computations_on_controller(ctrl)
  ctrl.setup()

  // 1. Multi-source cancel from pending, running (non-first source state!), and retrying
  let j_pending = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("MealyJob", Map([]))
  let j_pending_id = j_pending.id().unwrap()
  assert_eq(
    j_pending.get("status"),
    Some(@driver.SqlValue::Text("pending")),
    msg=label + ": initial status materialized",
  )
  assert_eq(
    j_pending.get("ver"),
    Some(@driver.SqlValue::Int(0L)),
    msg=label + ": initial ver materialized",
  )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "MealyJobEvt",
      Map([
        ("job_id", @driver.SqlValue::Text(j_pending_id)),
        ("kind", @driver.SqlValue::Text("cancel")),
        ("msg", @driver.SqlValue::Text("from_pending")),
      ]),
    )
  let p_after = ctrl
    .find_one(
      "MealyJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(j_pending_id)),
    )
    .unwrap()
  assert_eq(p_after.get("status"), Some(@driver.SqlValue::Text("cancelled")))
  assert_eq(p_after.get("note"), Some(@driver.SqlValue::Text("from_pending")))
  assert_eq(p_after.get("ver"), Some(@driver.SqlValue::Int(1L)))

  // Cancel from "running" (verifies CAS matches cur_state="running", NOT tr.current="pending"!)
  let j_running = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("MealyJob", Map([]))
  let j_running_id = j_running.id().unwrap()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "MealyJobEvt",
      Map([
        ("job_id", @driver.SqlValue::Text(j_running_id)),
        ("kind", @driver.SqlValue::Text("start")),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "MealyJobEvt",
      Map([
        ("job_id", @driver.SqlValue::Text(j_running_id)),
        ("kind", @driver.SqlValue::Text("cancel")),
        ("msg", @driver.SqlValue::Text("from_running")),
      ]),
    )
  let r_after = ctrl
    .find_one(
      "MealyJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(j_running_id)),
    )
    .unwrap()
  assert_eq(r_after.get("status"), Some(@driver.SqlValue::Text("cancelled")))
  assert_eq(r_after.get("note"), Some(@driver.SqlValue::Text("from_running")))
  assert_eq(r_after.get("ver"), Some(@driver.SqlValue::Int(2L)))

  // 2. Branching by BoolExp::FieldRef host_match: retry_count < max_retries vs >= max_retries
  let j_retry = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("MealyJob", Map([("max_retries", @driver.SqlValue::Int(2L))]))
  let j_retry_id = j_retry.id().unwrap()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "MealyJobEvt",
      Map([
        ("job_id", @driver.SqlValue::Text(j_retry_id)),
        ("kind", @driver.SqlValue::Text("start")),
      ]),
    )
  // Retry #1: 0 < 2 -> retrying, retry_count = 1
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "MealyJobEvt",
      Map([
        ("job_id", @driver.SqlValue::Text(j_retry_id)),
        ("kind", @driver.SqlValue::Text("retry")),
      ]),
    )
  let rt1 = ctrl
    .find_one(
      "MealyJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(j_retry_id)),
    )
    .unwrap()
  assert_eq(rt1.get("status"), Some(@driver.SqlValue::Text("retrying")))
  assert_eq(rt1.get("retry_count"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(rt1.get("ver"), Some(@driver.SqlValue::Int(2L)))

  // Retry #2 (self-loop on retrying): 1 < 2 -> retrying, retry_count = 2
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "MealyJobEvt",
      Map([
        ("job_id", @driver.SqlValue::Text(j_retry_id)),
        ("kind", @driver.SqlValue::Text("retry")),
      ]),
    )
  let rt2 = ctrl
    .find_one(
      "MealyJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(j_retry_id)),
    )
    .unwrap()
  assert_eq(rt2.get("status"), Some(@driver.SqlValue::Text("retrying")))
  assert_eq(rt2.get("retry_count"), Some(@driver.SqlValue::Int(2L)))
  assert_eq(rt2.get("ver"), Some(@driver.SqlValue::Int(3L)))

  // Retry #3: 2 >= 2 -> failed!
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "MealyJobEvt",
      Map([
        ("job_id", @driver.SqlValue::Text(j_retry_id)),
        ("kind", @driver.SqlValue::Text("retry")),
      ]),
    )
  let rt3 = ctrl
    .find_one(
      "MealyJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(j_retry_id)),
    )
    .unwrap()
  assert_eq(rt3.get("status"), Some(@driver.SqlValue::Text("failed")))
  assert_eq(rt3.get("retry_count"), Some(@driver.SqlValue::Int(2L)))
  assert_eq(rt3.get("ver"), Some(@driver.SqlValue::Int(4L)))

  // Negative: cancel from 'failed' (not in from_states) -> StateCasMismatch listing all 3 expected states
  let mut caught_cas = false
  let mut cas_detail = ""
  try {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "MealyJobEvt",
        Map([
          ("job_id", @driver.SqlValue::Text(j_retry_id)),
          ("kind", @driver.SqlValue::Text("cancel")),
        ]),
      )
  } catch {
    @runtime.RuntimeError::ConcurrencyConflict(kind~, detail~, ..) =>
      if kind == @runtime.ConcurrencyConflictKind::StateCasMismatch {
        caught_cas = true
        cas_detail = detail
      }
    _ => ()
  }
  assert_true(
    caught_cas,
    msg=label + ": cancel from failed must raise StateCasMismatch",
  )
  assert_true(
    cas_detail.contains("pending") &&
    cas_detail.contains("running") &&
    cas_detail.contains("retrying"),
    msg=label + ": StateCasMismatch detail must list all source_states",
  )

  // 3. Unsatisfied host_match -> Skip (no transition, no error), then satisfied -> transition
  let j_esc = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("MealyJob", Map([("priority", @driver.SqlValue::Int(3L))]))
  let j_esc_id = j_esc.id().unwrap()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "MealyJobEvt",
      Map([
        ("job_id", @driver.SqlValue::Text(j_esc_id)),
        ("kind", @driver.SqlValue::Text("start")),
      ]),
    )
  // priority=3 < 10 -> escalate must NOT transition and must NOT error
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "MealyJobEvt",
      Map([
        ("job_id", @driver.SqlValue::Text(j_esc_id)),
        ("kind", @driver.SqlValue::Text("escalate")),
      ]),
    )
  let esc_before = ctrl
    .find_one(
      "MealyJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(j_esc_id)),
    )
    .unwrap()
  assert_eq(
    esc_before.get("status"),
    Some(@driver.SqlValue::Text("running")),
    msg=label + ": unsatisfied host_match must keep state unchanged",
  )
  assert_eq(esc_before.get("ver"), Some(@driver.SqlValue::Int(1L)))

  // Raise priority to 12 -> now escalate transitions running -> escalated
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "MealyJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(j_esc_id)),
      Map([("priority", @driver.SqlValue::Int(12L))]),
    )
  // 4. Ambiguity rejection when two host_match branches match distinct next states
  let mut caught_ambig = false
  try {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "MealyJobEvt",
        Map([
          ("job_id", @driver.SqlValue::Text(j_esc_id)),
          ("kind", @driver.SqlValue::Text("ambig")),
        ]),
      )
  } catch {
    @runtime.RuntimeError::ComputationFailed(message~, ..) =>
      caught_ambig = message.contains("ambiguous")
    _ => ()
  }
  assert_true(
    caught_ambig,
    msg=label +
      ": overlapping host_match to distinct next states must fail with ComputationFailed",
  )

  // Escalate now succeeds
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "MealyJobEvt",
      Map([
        ("job_id", @driver.SqlValue::Text(j_esc_id)),
        ("kind", @driver.SqlValue::Text("escalate")),
      ]),
    )
  let esc_after = ctrl
    .find_one(
      "MealyJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(j_esc_id)),
    )
    .unwrap()
  assert_eq(esc_after.get("status"), Some(@driver.SqlValue::Text("escalated")))
  assert_eq(esc_after.get("ver"), Some(@driver.SqlValue::Int(2L)))

  // Negative: host_match satisfied (priority=12 >= 10) but state is now 'escalated' != 'running' -> StateCasMismatch
  let mut caught_wrong_state = false
  try {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "MealyJobEvt",
        Map([
          ("job_id", @driver.SqlValue::Text(j_esc_id)),
          ("kind", @driver.SqlValue::Text("escalate")),
        ]),
      )
  } catch {
    @runtime.RuntimeError::ConcurrencyConflict(kind~, ..) =>
      caught_wrong_state = kind ==
        @runtime.ConcurrencyConflictKind::StateCasMismatch
    _ => ()
  }
  assert_true(
    caught_wrong_state,
    msg=label +
      ": satisfied host_match on mismatched state must raise StateCasMismatch",
  )
}

///|
async test "Mealy RecordStateTransferSpec from_states & host_match (SQLite & Postgres)" {
  let sqlite = @driver.SqliteDriver::open_memory()
  let sdrv : &@driver.DatabaseDriver = (sqlite : &@driver.DatabaseDriver)
  defer @async.protect_from_cancel(async fn() { sdrv.close() })
  run_mealy_rsm_case(sdrv, "sqlite")

  @driver.with_isolated_pg_db("v21_mealy_rsm", async fn(pg) {
    run_mealy_rsm_case((pg : &@driver.DatabaseDriver), "postgres")
  })
}

///|
async test "Postgres concurrent multi-source CAS & self-loop row lock (zero lost update)" {
  @driver.with_isolated_pg_db("v21_mealy_pg_conc", async fn(pg) {
    let drv : &@driver.DatabaseDriver = (pg : &@driver.DatabaseDriver)
    let job = @core.Entity::new("ConcMealyJob", properties=[
      @core.Property::string("status", nullable=false),
      @core.Property::int(
        "hits",
        default_value=Some(@core.DefaultValueSpec::Literal(Json::number(0.0))),
      ),
      @core.Property::int(
        "max_hits",
        default_value=Some(@core.DefaultValueSpec::Literal(Json::number(100.0))),
      ),
    ])
    let evt = @core.Entity::new("ConcMealyEvt", properties=[
      @core.Property::string("job_id"),
      @core.Property::string("kind"),
    ])
    let rsm = @core.RecordStateMachineSpec::new(
      state_property="status",
      owned_properties=["hits"],
      // No version_property: relies on needs_pg_self_loop_row_lock covering source_states().contains(tr.next)!
      states=[
        @core.StateNodeSpec::new("pending"),
        @core.StateNodeSpec::new("active"),
        @core.StateNodeSpec::new("retrying"),
        @core.StateNodeSpec::new("done"),
      ],
      initial_state="pending",
      transfers=[
        @core.RecordStateTransferSpec::new(
          current="pending",
          next="active",
          trigger_record="ConcMealyEvt",
          target_id_path="job_id",
          trigger_match=Some(
            @core.BoolExp::atom(
              "kind",
              @core.MatchOp::Eq(Json::string("activate")),
            ),
          ),
        ),
        // Multi-source self-loop where tr.current="active" != tr.next="retrying",
        // yet "retrying" IS in from_states!
        @core.RecordStateTransferSpec::from_many(
          from_states=["active", "retrying"],
          next="retrying",
          trigger_record="ConcMealyEvt",
          target_id_path="job_id",
          trigger_match=Some(
            @core.BoolExp::atom("kind", @core.MatchOp::Eq(Json::string("bump"))),
          ),
          host_match=Some(
            @core.BoolExp::field_ref(
              "hits",
              @core.ScalarCompareOp::Lt,
              "max_hits",
            ),
          ),
          patch_fields=[
            @core.FieldPatchSpec::new(
              property="hits",
              expr=@core.FieldPatchExpr::IncrementInt(field="hits", delta=1L),
            ),
          ],
        ),
        // Multi-source terminal transition from active | retrying -> done
        @core.RecordStateTransferSpec::from_many(
          from_states=["active", "retrying"],
          next="done",
          trigger_record="ConcMealyEvt",
          target_id_path="job_id",
          trigger_match=Some(
            @core.BoolExp::atom(
              "kind",
              @core.MatchOp::Eq(Json::string("finish")),
            ),
          ),
        ),
      ],
    )
    let schema = @core.Schema::compile([
      @core.SchemaModule::new("conc_mealy_mod", entities=[job, evt], computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("rsm_conc_mealy"),
          target=@core.BindingTarget::Properties(record="ConcMealyJob", properties=[
            "status", "hits",
          ]),
          spec=@core.ComputationSpec::RecordStateMachine(rsm),
        ),
      ]),
    ])
    let ctrl = @runtime.Controller::new(schema, drv)
    @computations.register_builtin_computations_on_controller(ctrl)
    ctrl.setup()

    // A. Concurrent multi-source self-loop increments (8 parallel workers): zero lost updates
    let j1 = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact("ConcMealyJob", Map([]))
    let j1_id = j1.id().unwrap()
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "ConcMealyEvt",
        Map([
          ("job_id", @driver.SqlValue::Text(j1_id)),
          ("kind", @driver.SqlValue::Text("activate")),
        ]),
      )
    // Move to 'retrying' first so all 8 concurrent bumps hit the self-loop on 'retrying'
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "ConcMealyEvt",
        Map([
          ("job_id", @driver.SqlValue::Text(j1_id)),
          ("kind", @driver.SqlValue::Text("bump")),
        ]),
      )
    @async.with_task_group(fn(group) {
      for _i = 0; _i < 8; _i = _i + 1 {
        group.spawn_bg(async fn() {
          let _ = ctrl
            .test_writer(@test_support.TestCap::mint())
            .create_fact(
              "ConcMealyEvt",
              Map([
                ("job_id", @driver.SqlValue::Text(j1_id)),
                ("kind", @driver.SqlValue::Text("bump")),
              ]),
            )
        })
      }
    })
    let j1_after = ctrl
      .find_one(
        "ConcMealyJob",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(j1_id)),
      )
      .unwrap()
    assert_eq(j1_after.get("status"), Some(@driver.SqlValue::Text("retrying")))
    assert_eq(
      j1_after.get("hits"),
      Some(@driver.SqlValue::Int(9L)),
      msg="PG multi-source self-loop FOR UPDATE must preserve all 1 + 8 increments with zero lost update",
    )

    // B. Concurrent terminal finish from non-first source state 'retrying': strictly 1 succeeds, 1 gets StateCasMismatch
    let wins : Ref[Int32] = Ref(0)
    let conflicts : Ref[Int32] = Ref(0)
    @async.with_task_group(fn(group) {
      for _i = 0; _i < 2; _i = _i + 1 {
        group.spawn_bg(async fn() {
          let res : Result[@storage.Record, @runtime.RuntimeError] = Ok(
            ctrl
            .test_writer(@test_support.TestCap::mint())
            .create_fact(
              "ConcMealyEvt",
              Map([
                ("job_id", @driver.SqlValue::Text(j1_id)),
                ("kind", @driver.SqlValue::Text("finish")),
              ]),
            ),
          ) catch {
            e => Err(e)
          }
          match res {
            Ok(_) => wins.val = wins.val + 1
            Err(@runtime.RuntimeError::ConcurrencyConflict(kind~, ..)) =>
              if kind == @runtime.ConcurrencyConflictKind::StateCasMismatch {
                conflicts.val = conflicts.val + 1
              }
            Err(_) => ()
          }
        })
      }
    })
    assert_eq(
      wins.val,
      1,
      msg="exactly one concurrent finish from 'retrying' must win",
    )
    assert_eq(
      conflicts.val,
      1,
      msg="exactly one concurrent finish from 'retrying' must receive StateCasMismatch",
    )
  })
}

///|
async fn run_atomic_init_rules_case(
  drv : &@driver.DatabaseDriver,
  label : String,
) -> Unit {
  // 1. NOT NULL status & ver with NO default_value, read-only fence_property,
  //    default_value on threshold/is_vip, and ordered initial_state_rules (Atom + FieldRef)
  let order = @core.Entity::new("InitOrder", properties=[
    @core.Property::string("status", nullable=false),
    @core.Property::int("ver", nullable=false),
    @core.Property::int("fence", nullable=true),
    @core.Property::int("amount"),
    @core.Property::int(
      "threshold",
      default_value=Some(@core.DefaultValueSpec::Literal(Json::number(100.0))),
    ),
    @core.Property::boolean(
      "is_vip",
      default_value=Some(@core.DefaultValueSpec::Literal(Json::boolean(false))),
    ),
  ])
  // 2. Relation-hosted RSM with NOT NULL status & ver
  let user = @core.Entity::new("InitUser", properties=[
    @core.Property::string("name"),
  ])
  let team = @core.Entity::new("InitTeam", properties=[
    @core.Property::string("title"),
  ])
  let membership = @core.Relation::new(
    name=Some("InitMembership"),
    source="InitUser",
    source_property="teams",
    target="InitTeam",
    target_property="members",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::string("status", nullable=false),
      @core.Property::int("ver", nullable=false),
      @core.Property::boolean(
        "pre_approved",
        default_value=Some(
          @core.DefaultValueSpec::Literal(Json::boolean(false)),
        ),
      ),
    ],
  )
  // 3. Entity with custom compute_value_name state node (falls back to compute_full with initial_state_rules!)
  let custom_ent = @core.Entity::new("InitCustomState", properties=[
    @core.Property::string("status", nullable=true),
    @core.Property::int("ver", nullable=false),
    @core.Property::boolean("vip"),
  ])

  let create_action_it = @core.Interaction::public(
    name="CreateInitOrdersViaAction",
    action=@core.Action::new(
      "CreateInitOrdersViaAction",
      kind=@core.ActionKind::Create,
    ),
  )

  let order_rsm = @core.RecordStateMachineSpec::new(
    state_property="status",
    version_property=Some("ver"),
    fence_property=Some("fence"),
    states=[
      @core.StateNodeSpec::new("auto_approved"),
      @core.StateNodeSpec::new("manual_review"),
      @core.StateNodeSpec::new("vip_review"),
    ],
    initial_state="auto_approved",
    initial_state_rules=[
      // Rule 1 takes precedence over Rule 2 when both match!
      (
        @core.BoolExp::atom("is_vip", @core.MatchOp::Eq(Json::boolean(true))),
        "vip_review",
      ),
      // Rule 2 compares amount >= threshold (where threshold defaults to 100!)
      (
        @core.BoolExp::field_ref(
          "amount",
          @core.ScalarCompareOp::Gte,
          "threshold",
        ),
        "manual_review",
      ),
    ],
    transfers=[],
  )
  let rel_rsm = @core.RecordStateMachineSpec::new(
    state_property="status",
    version_property=Some("ver"),
    states=[
      @core.StateNodeSpec::new("invited"),
      @core.StateNodeSpec::new("active"),
    ],
    initial_state="invited",
    initial_state_rules=[
      (
        @core.BoolExp::atom(
          "pre_approved",
          @core.MatchOp::Eq(Json::boolean(true)),
        ),
        "active",
      ),
    ],
    transfers=[],
  )
  let custom_rsm = @core.RecordStateMachineSpec::new(
    state_property="status",
    version_property=Some("ver"),
    states=[
      @core.StateNodeSpec::new("normal"),
      @core.StateNodeSpec::new(
        "vip_node",
        compute_value_name=Some("fmt_vip_state"),
      ),
    ],
    initial_state="normal",
    initial_state_rules=[
      (
        @core.BoolExp::atom("vip", @core.MatchOp::Eq(Json::boolean(true))),
        "vip_node",
      ),
    ],
    transfers=[],
  )

  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "atomic_init_mod",
      entities=[order, user, team, custom_ent],
      relations=[membership],
      interactions=[create_action_it],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("rsm_init_order"),
          target=@core.BindingTarget::Properties(record="InitOrder", properties=[
            "status", "ver",
          ]),
          spec=@core.ComputationSpec::RecordStateMachine(order_rsm),
        ),
        @core.ComputationBinding::new(
          id=Some("rsm_init_rel"),
          target=@core.BindingTarget::Properties(record="InitMembership", properties=[
            "status", "ver",
          ]),
          spec=@core.ComputationSpec::RecordStateMachine(rel_rsm),
        ),
        @core.ComputationBinding::new(
          id=Some("rsm_init_custom"),
          target=@core.BindingTarget::Properties(record="InitCustomState", properties=[
            "status", "ver",
          ]),
          spec=@core.ComputationSpec::RecordStateMachine(custom_rsm),
        ),
      ],
    ),
  ])

  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_state_value("fmt_vip_state", fn(_prev, _ev) {
    @driver.SqlValue::Text("VIP_COMPUTED")
  })
  let ctrl = @runtime.Controller::new(schema, drv)
  let tracer = @computations.ExecutionTraceBook::new()
  @computations.register_builtin_computations_on_controller(
    ctrl,
    callbacks=Some(cbs),
    tracer=Some(tracer),
  )

  // Register ActionWriteContext handler verifying SAME-TX immediate SQL visibility BEFORE scheduler runs!
  let action_seen_states : Ref[Array[String]] = Ref([])
  let action_seen_vers : Ref[Array[Int64]] = Ref([])
  ctrl.register_action("CreateInitOrdersViaAction", async fn(actx, _ictx) {
    // Single create_fact inside action (NOT NULL status & ver)
    let single = actx.create_fact(
      "InitOrder",
      Map([
        ("amount", @driver.SqlValue::Int(250L)),
        ("is_vip", @driver.SqlValue::Bool(true)),
      ]),
    )
    let sid = single.id().unwrap()
    // Immediately read back inside same transaction BEFORE scheduler runs!
    let read_single = actx
      .find_one(
        "InitOrder",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(sid)),
      )
      .unwrap()
    match read_single.get("status") {
      Some(@driver.SqlValue::Text(s)) => action_seen_states.val.push(s)
      _ => ()
    }
    match read_single.get("ver") {
      Some(@driver.SqlValue::Int(v)) => action_seen_vers.val.push(v)
      _ => ()
    }

    // Batch create_facts_batch inside action (NOT NULL status & ver)
    let batch = actx.create_facts_batch("InitOrder", [
      Map([("amount", @driver.SqlValue::Int(120L))]),
      Map([("amount", @driver.SqlValue::Int(50L))]),
    ])
    for row in batch {
      let bid = row.id().unwrap()
      let read_row = actx
        .find_one(
          "InitOrder",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(bid)),
        )
        .unwrap()
      match read_row.get("status") {
        Some(@driver.SqlValue::Text(s)) => action_seen_states.val.push(s)
        _ => ()
      }
      match read_row.get("ver") {
        Some(@driver.SqlValue::Int(v)) => action_seen_vers.val.push(v)
        _ => ()
      }
    }
  })

  ctrl.setup()
  // Verify real DB NOT NULL DDL is active on InitOrder and InitMembership
  assert_db_column_not_null(drv, "InitOrder", "status", true, label)
  assert_db_column_not_null(drv, "InitOrder", "ver", true, label)
  assert_db_column_not_null(drv, "InitOrder", "fence", false, label)
  let init_rel_table = match
    ctrl.storage(@kernel.Cap::mint()).table_map
    .get_relation("InitMembership")
    .unwrap().layout {
    @storage.RelationLayout::JoinTable(table_name~, ..) => table_name
    _ => abort("expected JoinTable for InitMembership")
  }
  assert_db_column_not_null(drv, init_rel_table, "status", true, label)
  assert_db_column_not_null(drv, init_rel_table, "ver", true, label)

  // A. Controller::create_fact (all 3 branches + fence_property remains Null)
  let c_vip = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "InitOrder",
      Map([
        ("amount", @driver.SqlValue::Int(500L)),
        ("is_vip", @driver.SqlValue::Bool(true)),
      ]),
    )
  assert_eq(c_vip.get("status"), Some(@driver.SqlValue::Text("vip_review")))
  assert_eq(c_vip.get("ver"), Some(@driver.SqlValue::Int(0L)))
  assert_eq(
    c_vip.get("fence"),
    Some(@driver.SqlValue::Null),
    msg=label +
      ": fence_property must never be written on insert materialization",
  )

  let c_manual = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "InitOrder",
      Map([("amount", @driver.SqlValue::Int(100L))]), // threshold defaults to 100 -> 100 >= 100 -> manual_review
    )
  assert_eq(
    c_manual.get("status"),
    Some(@driver.SqlValue::Text("manual_review")),
    msg=label +
      ": default_value threshold=100 must participate in FieldRef initial_state_rules",
  )
  assert_eq(c_manual.get("ver"), Some(@driver.SqlValue::Int(0L)))

  let c_auto = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("InitOrder", Map([("amount", @driver.SqlValue::Int(40L))]))
  assert_eq(c_auto.get("status"), Some(@driver.SqlValue::Text("auto_approved")))
  assert_eq(c_auto.get("ver"), Some(@driver.SqlValue::Int(0L)))

  // B. Controller::create_facts_batch
  let c_batch = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_facts_batch("InitOrder", [
      Map([
        ("amount", @driver.SqlValue::Int(10L)),
        ("is_vip", @driver.SqlValue::Bool(true)),
      ]),
      Map([("amount", @driver.SqlValue::Int(150L))]),
      Map([("amount", @driver.SqlValue::Int(20L))]),
    ])
  assert_eq(c_batch.length(), 3)
  assert_eq(
    c_batch[0].get("status"),
    Some(@driver.SqlValue::Text("vip_review")),
  )
  assert_eq(c_batch[0].get("ver"), Some(@driver.SqlValue::Int(0L)))
  assert_eq(
    c_batch[1].get("status"),
    Some(@driver.SqlValue::Text("manual_review")),
  )
  assert_eq(c_batch[1].get("ver"), Some(@driver.SqlValue::Int(0L)))
  assert_eq(
    c_batch[2].get("status"),
    Some(@driver.SqlValue::Text("auto_approved")),
  )
  assert_eq(c_batch[2].get("ver"), Some(@driver.SqlValue::Int(0L)))

  // C. ActionWriteContext::create_fact & create_facts_batch (immediate SQL visibility + zero spurious Update!)
  let rsm_trace = tracer.get_or_create("rsm_init_order")
  let full_before_action = rsm_trace.full_recompute_count()
  let disp_res = ctrl.dispatch(
    "CreateInitOrdersViaAction",
    @runtime.InteractionContext::new(),
  )
  assert_eq(
    action_seen_states.val,
    ["vip_review", "manual_review", "auto_approved"],
    msg=label +
      ": ActionWriteContext must see materialized initial states immediately before scheduler runs",
  )
  assert_eq(
    action_seen_vers.val,
    [0L, 0L, 0L],
    msg=label +
      ": ActionWriteContext must see materialized ver=0 immediately before scheduler runs",
  )
  let mut order_updates = 0
  for ev in disp_res.mutations {
    if ev.record_name == "InitOrder" &&
      ev.kind == @core.MutationEventKind::Update {
      order_updates = order_updates + 1
    }
  }
  assert_eq(
    order_updates,
    0,
    msg=label +
      ": compute_full must skip materialized rows and emit zero spurious Update events",
  )
  assert_eq(
    rsm_trace.full_recompute_count(),
    full_before_action,
    msg=label +
      ": compute_full must not execute full recompute for already-materialized InitOrder rows",
  )

  // D. BusinessTransactionScope::create_fact & create_facts_batch
  let btx_seen : Array[(String, Int64)] = []
  let _ = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::default(),
    async fn(btx) {
      let r1 = btx.create_fact(
        "InitOrder",
        Map([("amount", @driver.SqlValue::Int(300L))]),
      )
      let r1_read = btx
        .find_one(
          "InitOrder",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(r1.id().unwrap())),
        )
        .unwrap()
      btx_seen.push(
        (
          r1_read.get("status").bind(@driver.SqlValue::as_text).unwrap(),
          r1_read.get("ver").bind(@driver.SqlValue::as_int).unwrap(),
        ),
      )
      let rb = btx.create_facts_batch("InitOrder", [
        Map([
          ("amount", @driver.SqlValue::Int(10L)),
          ("is_vip", @driver.SqlValue::Bool(true)),
        ]),
        Map([("amount", @driver.SqlValue::Int(10L))]),
      ])
      for r in rb {
        let rr = btx
          .find_one(
            "InitOrder",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(r.id().unwrap())),
          )
          .unwrap()
        btx_seen.push(
          (
            rr.get("status").bind(@driver.SqlValue::as_text).unwrap(),
            rr.get("ver").bind(@driver.SqlValue::as_int).unwrap(),
          ),
        )
      }
    },
  )
  assert_eq(
    btx_seen,
    [("manual_review", 0L), ("vip_review", 0L), ("auto_approved", 0L)],
    msg=label +
      ": BusinessTransactionScope single & batch must materialize and expose initial state immediately",
  )

  // E. Negative control: DerivedFieldGuard STILL rejects direct user write to status or ver
  let mut guard_rejected_status = false
  try {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "InitOrder",
        Map([
          ("amount", @driver.SqlValue::Int(10L)),
          ("status", @driver.SqlValue::Text("vip_review")),
        ]),
      )
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(field~, ..) =>
      guard_rejected_status = field == "status"
    _ => ()
  }
  assert_true(
    guard_rejected_status,
    msg=label +
      ": DerivedFieldGuard must still reject direct write to state_property",
  )

  let mut guard_rejected_ver = false
  try {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_facts_batch("InitOrder", [
        Map([
          ("amount", @driver.SqlValue::Int(10L)),
          ("ver", @driver.SqlValue::Int(99L)),
        ]),
      ])
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(field~, ..) =>
      guard_rejected_ver = field == "ver"
    _ => ()
  }
  assert_true(
    guard_rejected_ver,
    msg=label +
      ": DerivedFieldGuard must still reject direct write to version_property in batch",
  )

  // F. Custom compute_value_name fallback: insert skips plain-text status, compute_full evaluates initial_state_rules + callback
  let cust_vip = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "InitCustomState",
      Map([("vip", @driver.SqlValue::Bool(true))]),
    )
  let cust_vip_read = ctrl
    .find_one(
      "InitCustomState",
      @storage.MatchExp::Eq(
        "id",
        @driver.SqlValue::Text(cust_vip.id().unwrap()),
      ),
    )
    .unwrap()
  assert_eq(
    cust_vip_read.get("status"),
    Some(@driver.SqlValue::Text("VIP_COMPUTED")),
    msg=label +
      ": compute_full must evaluate initial_state_rules for custom compute_value_name nodes",
  )
  assert_eq(cust_vip_read.get("ver"), Some(@driver.SqlValue::Int(0L)))

  // G. Relation-hosted RSM with NOT NULL status & ver + initial_state_rules
  let u1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("InitUser", Map([("name", @driver.SqlValue::Text("u1"))]))
  let t1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("InitTeam", Map([("title", @driver.SqlValue::Text("t1"))]))
  let rel1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "InitMembership",
      u1.id().unwrap(),
      t1.id().unwrap(),
      properties=Map([("pre_approved", @driver.SqlValue::Bool(true))]),
    )
  assert_eq(rel1.get("status"), Some(@driver.SqlValue::Text("active")))
  assert_eq(rel1.get("ver"), Some(@driver.SqlValue::Int(0L)))
}

///|
async test "RecordStateMachineSpec initial_state_rules & atomic NOT NULL insert materialization (SQLite & Postgres)" {
  let sqlite = @driver.SqliteDriver::open_memory()
  let sdrv : &@driver.DatabaseDriver = (sqlite : &@driver.DatabaseDriver)
  defer @async.protect_from_cancel(async fn() { sdrv.close() })
  run_atomic_init_rules_case(sdrv, "sqlite")

  @driver.with_isolated_pg_db("v21_rsm_atomic_init", async fn(pg) {
    run_atomic_init_rules_case((pg : &@driver.DatabaseDriver), "postgres")
  })
}

///|
async fn run_field_ref_e2e_case(
  drv : &@driver.DatabaseDriver,
  label : String,
) -> Unit {
  let bucket = @core.Entity::new("FrBucket", properties=[
    @core.Property::string("code"),
    @core.Property::int("over_limit_count", nullable=true),
  ])
  let item = @core.Entity::new("FrItem", properties=[
    @core.Property::string("bucket_code"),
    @core.Property::int("used"),
    @core.Property::int("quota"),
  ])
  let over_view = @core.Entity::filtered(
    "OverQuotaFrItem",
    base_entity="FrItem",
    match_exp=@core.BoolExp::field_ref(
      "used",
      @core.ScalarCompareOp::Gt,
      "quota",
    ),
  )
  let lock_it = @core.Interaction::public(
    name="CheckOverQuotaLock",
    action=@core.Action::new(
      "CheckOverQuotaLock",
      kind=@core.ActionKind::Update,
    ),
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::new(
          "check_over_quota_snap",
          handler_name=Some("check_over_quota_snap"),
        ),
      ),
    ),
    admission_snapshot=Some(
      @core.AdmissionSnapshot::new([
        @core.AdmissionLockMode::MatchLock(
          record_name="FrItem",
          match_exp=@core.BoolExp::field_ref(
            "used",
            @core.ScalarCompareOp::Gt,
            "quota",
          ),
          attribute_query=["id", "used", "quota"],
        ),
      ]),
    ),
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "fr_e2e_mod",
      entities=[bucket, item, over_view],
      interactions=[lock_it],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("cnt_over_quota"),
          target=@core.BindingTarget::Property(
            record="FrBucket",
            property="over_limit_count",
          ),
          spec=@core.ComputationSpec::Count(
            @core.CountSpec::new(
              record_name="FrItem",
              match_exp=Some(
                @core.BoolExp::field_ref(
                  "used",
                  @core.ScalarCompareOp::Gt,
                  "quota",
                ),
              ),
            ),
          ),
          join_key=Some(
            @core.JoinKeySpec::equi_join([
              @core.KeyEquiJoinPair::new(
                host_property="code",
                source_property="bucket_code",
              ),
            ]),
          ),
        ),
      ],
    ),
  ])
  let ctrl = @runtime.Controller::new(schema, drv)
  @computations.register_builtin_computations_on_controller(ctrl)
  let locked_count : Ref[Int32] = Ref(0)
  ctrl.register_condition("check_over_quota_snap", async fn(cctx) {
    let _ = cctx.count("FrItem")
    locked_count.val = cctx.snapshot().get_all("FrItem").length()
    true
  })
  ctrl.register_action("CheckOverQuotaLock", async fn(_actx, _ictx) {
    let _ = _actx.count("FrItem")
  })
  ctrl.setup()

  let b = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("FrBucket", Map([("code", @driver.SqlValue::Text("b1"))]))
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "FrItem",
      Map([
        ("bucket_code", @driver.SqlValue::Text("b1")),
        ("used", @driver.SqlValue::Int(5L)),
        ("quota", @driver.SqlValue::Int(10L)),
      ]),
    )
  let i2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "FrItem",
      Map([
        ("bucket_code", @driver.SqlValue::Text("b1")),
        ("used", @driver.SqlValue::Int(15L)),
        ("quota", @driver.SqlValue::Int(10L)),
      ]),
    )
  // FilteredEntity with BoolExp::FieldRef
  let over_rows = ctrl.find_records("OverQuotaFrItem")
  assert_eq(
    over_rows.length(),
    1,
    msg=label + ": OverQuotaFrItem must match 1 row",
  )
  assert_eq(over_rows[0].id(), i2.id())

  // Count IVM with BoolExp::FieldRef
  let b_read1 = ctrl
    .find_one(
      "FrBucket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(b.id().unwrap())),
    )
    .unwrap()
  assert_eq(
    b_read1.get("over_limit_count"),
    Some(@driver.SqlValue::Int(1L)),
    msg=label + ": Count with BoolExp::FieldRef must compute 1",
  )

  // AdmissionLockMode::MatchLock with BoolExp::FieldRef
  let _ = ctrl.dispatch(
    "CheckOverQuotaLock",
    @runtime.InteractionContext::new(),
  )
  assert_eq(
    locked_count.val,
    1,
    msg=label + ": MatchLock with BoolExp::FieldRef must lock 1 matching row",
  )

  // Incremental update crossing boundary: used=15 -> 8 drops count 1 -> 0
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "FrItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(i2.id().unwrap())),
      Map([("used", @driver.SqlValue::Int(8L))]),
    )
  let b_read2 = ctrl
    .find_one(
      "FrBucket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(b.id().unwrap())),
    )
    .unwrap()
  assert_eq(
    b_read2.get("over_limit_count"),
    Some(@driver.SqlValue::Int(0L)),
    msg=label + ": Count with BoolExp::FieldRef must decrement to 0 on update",
  )
}

///|
async test "BoolExp::FieldRef end-to-end across FilteredEntity, Count IVM, and MatchLock (SQLite & Postgres)" {
  let sqlite = @driver.SqliteDriver::open_memory()
  let sdrv : &@driver.DatabaseDriver = (sqlite : &@driver.DatabaseDriver)
  defer @async.protect_from_cancel(async fn() { sdrv.close() })
  run_field_ref_e2e_case(sdrv, "sqlite")

  @driver.with_isolated_pg_db("v21_field_ref_e2e", async fn(pg) {
    run_field_ref_e2e_case((pg : &@driver.DatabaseDriver), "postgres")
  })
}

///|
async fn run_shared_event_host_match_truth_table_case(
  drv : &@driver.DatabaseDriver,
  label : String,
) -> Unit {
  let job = @core.Entity::new("SharedEvtJob", properties=[
    @core.Property::string("status", nullable=false),
    @core.Property::int("ver", nullable=false),
    @core.Property::int(
      "priority",
      default_value=Some(@core.DefaultValueSpec::Literal(Json::number(1.0))),
    ),
    @core.Property::int(
      "flag",
      default_value=Some(@core.DefaultValueSpec::Literal(Json::number(0.0))),
    ),
  ])
  let evt = @core.Entity::new("SharedEvtTrigger", properties=[
    @core.Property::string("job_id"),
    @core.Property::string("op"),
  ])
  let rsm = @core.RecordStateMachineSpec::new(
    state_property="status",
    version_property=Some("ver"),
    states=[
      @core.StateNodeSpec::new("running"),
      @core.StateNodeSpec::new("retrying"),
      @core.StateNodeSpec::new("escalated"),
      @core.StateNodeSpec::new("urgent"),
      @core.StateNodeSpec::new("completed"),
    ],
    initial_state="running",
    transfers=[
      // Shared op='eval' across DIFFERENT source states:
      // T1: running -> escalated when priority >= 10
      @core.RecordStateTransferSpec::new(
        current="running",
        next="escalated",
        trigger_record="SharedEvtTrigger",
        target_id_path="job_id",
        trigger_match=Some(
          @core.BoolExp::atom("op", @core.MatchOp::Eq(Json::string("eval"))),
        ),
        host_match=Some(
          @core.BoolExp::atom(
            "priority",
            @core.MatchOp::Gte(Json::number(10.0)),
          ),
        ),
      ),
      // T2: retrying -> escalated unconditionally (other source state!)
      @core.RecordStateTransferSpec::new(
        current="retrying",
        next="escalated",
        trigger_record="SharedEvtTrigger",
        target_id_path="job_id",
        trigger_match=Some(
          @core.BoolExp::atom("op", @core.MatchOp::Eq(Json::string("eval"))),
        ),
      ),
      // T3: running -> urgent when flag >= 100 (for Case 2 ambiguity)
      @core.RecordStateTransferSpec::new(
        current="running",
        next="urgent",
        trigger_record="SharedEvtTrigger",
        target_id_path="job_id",
        trigger_match=Some(
          @core.BoolExp::atom("op", @core.MatchOp::Eq(Json::string("eval"))),
        ),
        host_match=Some(
          @core.BoolExp::atom("flag", @core.MatchOp::Gte(Json::number(100.0))),
        ),
      ),
      // Helper transfer: running -> completed
      @core.RecordStateTransferSpec::new(
        current="running",
        next="completed",
        trigger_record="SharedEvtTrigger",
        target_id_path="job_id",
        trigger_match=Some(
          @core.BoolExp::atom("op", @core.MatchOp::Eq(Json::string("finish"))),
        ),
      ),
      // Guarded-only op='guarded_only' (Case 5: all transfers fail host_match -> Skip even on other state)
      @core.RecordStateTransferSpec::new(
        current="running",
        next="escalated",
        trigger_record="SharedEvtTrigger",
        target_id_path="job_id",
        trigger_match=Some(
          @core.BoolExp::atom(
            "op",
            @core.MatchOp::Eq(Json::string("guarded_only")),
          ),
        ),
        host_match=Some(
          @core.BoolExp::atom(
            "priority",
            @core.MatchOp::Gte(Json::number(50.0)),
          ),
        ),
      ),
    ],
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new("shared_evt_truth_mod", entities=[job, evt], computation_bindings=[
      @core.ComputationBinding::new(
        id=Some("rsm_shared_evt_truth"),
        target=@core.BindingTarget::Properties(record="SharedEvtJob", properties=[
          "status", "ver",
        ]),
        spec=@core.ComputationSpec::RecordStateMachine(rsm),
      ),
    ]),
  ])
  let ctrl = @runtime.Controller::new(schema, drv)
  @computations.register_builtin_computations_on_controller(ctrl)
  ctrl.setup()

  // Case 3 (host_match guard priority): cur_state='running' has T1/T3 whose host_match are ALL false,
  // while another state 'retrying' has unconditional T2 -> MUST Skip (no StateCasMismatch)!
  let j1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "SharedEvtJob",
      Map([
        ("priority", @driver.SqlValue::Int(1L)),
        ("flag", @driver.SqlValue::Int(0L)),
      ]),
    )
  let j1_id = j1.id().unwrap()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "SharedEvtTrigger",
      Map([
        ("job_id", @driver.SqlValue::Text(j1_id)),
        ("op", @driver.SqlValue::Text("eval")),
      ]),
    )
  let j1_after_skip = ctrl
    .find_one(
      "SharedEvtJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(j1_id)),
    )
    .unwrap()
  assert_eq(
    j1_after_skip.get("status"),
    Some(@driver.SqlValue::Text("running")),
    msg=label + ": Case 3 must Skip and keep status='running'",
  )
  assert_eq(
    j1_after_skip.get("ver"),
    Some(@driver.SqlValue::Int(0L)),
    msg=label + ": Case 3 must Skip with zero version increment",
  )

  // Case 1: cur_state='running' matches unique T1 (priority=12 >= 10) -> transitions to 'escalated'
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "SharedEvtJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(j1_id)),
      Map([("priority", @driver.SqlValue::Int(12L))]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "SharedEvtTrigger",
      Map([
        ("job_id", @driver.SqlValue::Text(j1_id)),
        ("op", @driver.SqlValue::Text("eval")),
      ]),
    )
  let j1_after_esc = ctrl
    .find_one(
      "SharedEvtJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(j1_id)),
    )
    .unwrap()
  assert_eq(
    j1_after_esc.get("status"),
    Some(@driver.SqlValue::Text("escalated")),
    msg=label + ": Case 1 must transition to 'escalated'",
  )
  assert_eq(j1_after_esc.get("ver"), Some(@driver.SqlValue::Int(1L)))

  // Case 2: cur_state='running' matches T1 ('escalated') and T3 ('urgent') -> ComputationFailed ambiguity
  let j2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "SharedEvtJob",
      Map([
        ("priority", @driver.SqlValue::Int(15L)),
        ("flag", @driver.SqlValue::Int(200L)),
      ]),
    )
  let j2_id = j2.id().unwrap()
  let mut caught_ambig = false
  try {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "SharedEvtTrigger",
        Map([
          ("job_id", @driver.SqlValue::Text(j2_id)),
          ("op", @driver.SqlValue::Text("eval")),
        ]),
      )
  } catch {
    @runtime.RuntimeError::ComputationFailed(message~, ..) =>
      caught_ambig = message.contains("ambiguous")
    _ => ()
  }
  assert_true(
    caught_ambig,
    msg=label +
      ": Case 2 overlapping host_match to distinct next states must raise ComputationFailed",
  )

  // Case 4 & Case 5: move j3 to 'completed' (not in any eval/guarded_only source_states)
  let j3 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("SharedEvtJob", Map([("priority", @driver.SqlValue::Int(1L))]))
  let j3_id = j3.id().unwrap()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "SharedEvtTrigger",
      Map([
        ("job_id", @driver.SqlValue::Text(j3_id)),
        ("op", @driver.SqlValue::Text("finish")),
      ]),
    )

  // Case 4: cur_state='completed' has no 'eval' transfer, while T2 ('retrying', host_match=None) satisfies host_match -> StateCasMismatch
  let mut caught_cas = false
  try {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "SharedEvtTrigger",
        Map([
          ("job_id", @driver.SqlValue::Text(j3_id)),
          ("op", @driver.SqlValue::Text("eval")),
        ]),
      )
  } catch {
    @runtime.RuntimeError::ConcurrencyConflict(kind~, ..) =>
      caught_cas = kind == @runtime.ConcurrencyConflictKind::StateCasMismatch
    _ => ()
  }
  assert_true(
    caught_cas,
    msg=label +
      ": Case 4 illegal state when other state satisfies host_match must raise StateCasMismatch",
  )

  // Case 5: cur_state='completed', fire 'guarded_only' where ALL transfers fail host_match (priority=1 < 50) -> Skip
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "SharedEvtTrigger",
      Map([
        ("job_id", @driver.SqlValue::Text(j3_id)),
        ("op", @driver.SqlValue::Text("guarded_only")),
      ]),
    )
  let j3_after = ctrl
    .find_one(
      "SharedEvtJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(j3_id)),
    )
    .unwrap()
  assert_eq(
    j3_after.get("status"),
    Some(@driver.SqlValue::Text("completed")),
    msg=label + ": Case 5 all transfers failing host_match must Skip",
  )
  assert_eq(j3_after.get("ver"), Some(@driver.SqlValue::Int(1L)))
}

///|
async test "Mealy multi-state shared trigger event with host_match 5-case truth table (SQLite & Postgres)" {
  let sqlite = @driver.SqliteDriver::open_memory()
  let sdrv : &@driver.DatabaseDriver = (sqlite : &@driver.DatabaseDriver)
  defer @async.protect_from_cancel(async fn() { sdrv.close() })
  run_shared_event_host_match_truth_table_case(sdrv, "sqlite")

  @driver.with_isolated_pg_db("v21_host_match_truth", async fn(pg) {
    run_shared_event_host_match_truth_table_case(
      (pg : &@driver.DatabaseDriver),
      "postgres",
    )
  })
}

///|
async fn assert_db_column_not_null(
  drv : &@driver.DatabaseDriver,
  table_name : String,
  col_name : String,
  expected_not_null : Bool,
  label : String,
) -> Unit {
  match drv.dialect() {
    @driver.Dialect::Sqlite => {
      let rows = drv.query("PRAGMA table_info(\"" + table_name + "\")", [])
      let mut found = false
      for r in rows {
        if r.get("name") == Some(@driver.SqlValue::Text(col_name)) {
          found = true
          let actual_nn = r.get("notnull") == Some(@driver.SqlValue::Int(1L))
          assert_eq(
            actual_nn,
            expected_not_null,
            msg=label +
              ": SQLite PRAGMA table_info(" +
              table_name +
              "." +
              col_name +
              ") notnull mismatch",
          )
        }
      }
      assert_true(
        found,
        msg=label +
          ": column " +
          table_name +
          "." +
          col_name +
          " not found in SQLite PRAGMA table_info",
      )
    }
    @driver.Dialect::Postgres => {
      let rows = drv.query(
        "SELECT is_nullable FROM information_schema.columns WHERE table_schema = 'public' AND table_name = $1 AND column_name = $2",
        [@driver.SqlValue::Text(table_name), @driver.SqlValue::Text(col_name)],
      )
      assert_eq(
        rows.length(),
        1,
        msg=label +
          ": column " +
          table_name +
          "." +
          col_name +
          " not found in PG information_schema.columns",
      )
      let is_nullable_str = rows[0]
        .get("is_nullable")
        .bind(@driver.SqlValue::as_text)
        .unwrap_or("")
      let actual_nn = is_nullable_str == "NO"
      assert_eq(
        actual_nn,
        expected_not_null,
        msg=label +
          ": PG information_schema.columns(" +
          table_name +
          "." +
          col_name +
          ") is_nullable=" +
          is_nullable_str,
      )
    }
  }
}

///|
async fn assert_raw_sql_fails(
  drv : &@driver.DatabaseDriver,
  sql : String,
  params : Array[@driver.SqlValue],
  msg : String,
) -> Unit {
  let mut failed = false
  try {
    let _ = drv.execute(sql, params)
  } catch {
    _ => failed = true
  }
  assert_true(failed, msg~)
}

///|
async fn run_real_db_not_null_ddl_parity_case(
  drv : &@driver.DatabaseDriver,
  label : String,
) -> Unit {
  // 1. Plain entity: NOT NULL status & ver (materializable), nullable-relaxed owned `note` & Count `child_cnt`
  let nn_ent = @core.Entity::new("NnOrder", properties=[
    @core.Property::string("status", nullable=false),
    @core.Property::int("ver", nullable=false),
    @core.Property::string("note", nullable=false),
    @core.Property::int("child_cnt", nullable=false),
    @core.Property::int("amount", nullable=false),
  ])
  let nn_child = @core.Entity::new("NnOrderChild", properties=[
    @core.Property::string("order_id"),
  ])
  // 2. Entity with custom compute_value_name in initial_state_rules:
  //    `status` MUST stay physically nullable while `ver` MUST be real DB NOT NULL!
  let nn_custom = @core.Entity::new("NnCustomOrder", properties=[
    @core.Property::string("status", nullable=false),
    @core.Property::int("ver", nullable=false),
    @core.Property::boolean("vip", nullable=false),
  ])
  // 3. Relation join table with NOT NULL status & ver
  let nn_u = @core.Entity::new("NnUser", properties=[
    @core.Property::string("name"),
  ])
  let nn_g = @core.Entity::new("NnGroup", properties=[
    @core.Property::string("name"),
  ])
  let nn_rel = @core.Relation::new(
    name=Some("NnMemberLink"),
    source="NnUser",
    source_property="groups",
    target="NnGroup",
    target_property="users",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::string("status", nullable=false),
      @core.Property::int("ver", nullable=false),
    ],
  )
  // 4. MergedEntity with RSM bound to the merged entity; both concrete members declare nullable=false
  let nn_ma = @core.Entity::new("NnMergedA", properties=[
    @core.Property::string("status", nullable=false),
    @core.Property::int("ver", nullable=false),
    @core.Property::int("score", nullable=false),
  ])
  let nn_mb = @core.Entity::new("NnMergedB", properties=[
    @core.Property::string("status", nullable=false),
    @core.Property::int("ver", nullable=false),
    @core.Property::int("score", nullable=false),
  ])
  let nn_m_all = @core.Entity::merged(
    "NnMergedAll",
    input_entities=["NnMergedA", "NnMergedB"],
    common_properties=[
      @core.Property::string("status", nullable=false),
      @core.Property::int("ver", nullable=false),
      @core.Property::int("score", nullable=false),
    ],
  )
  // 5. MergedRelation with RSM bound to the merged relation; both concrete members declare nullable=false
  let nn_ra = @core.Relation::new(
    name=Some("NnMergedRelA"),
    source="NnUser",
    source_property="m_groups_a",
    target="NnGroup",
    target_property="m_users_a",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::string("status", nullable=false),
      @core.Property::int("ver", nullable=false),
    ],
  )
  let nn_rb = @core.Relation::new(
    name=Some("NnMergedRelB"),
    source="NnUser",
    source_property="m_groups_b",
    target="NnGroup",
    target_property="m_users_b",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::string("status", nullable=false),
      @core.Property::int("ver", nullable=false),
    ],
  )
  let nn_r_all = @core.Relation::merged(
    name="NnMergedRelAll",
    source="NnUser",
    source_property="m_groups_all",
    target="NnGroup",
    target_property="m_users_all",
    cardinality=@core.Cardinality::ManyToMany,
    input_relations=["NnMergedRelA", "NnMergedRelB"],
    common_properties=[
      @core.Property::string("status", nullable=false),
      @core.Property::int("ver", nullable=false),
    ],
  )

  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "real_db_nn_mod",
      entities=[nn_ent, nn_child, nn_custom, nn_u, nn_g, nn_ma, nn_mb, nn_m_all],
      relations=[nn_rel, nn_ra, nn_rb, nn_r_all],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("rsm_nn_order"),
          target=@core.BindingTarget::Properties(record="NnOrder", properties=[
            "status", "ver", "note",
          ]),
          spec=@core.ComputationSpec::RecordStateMachine(
            @core.RecordStateMachineSpec::new(
              state_property="status",
              owned_properties=["note"],
              version_property=Some("ver"),
              states=[
                @core.StateNodeSpec::new("draft"),
                @core.StateNodeSpec::new("high"),
              ],
              initial_state="draft",
              initial_state_rules=[
                (
                  @core.BoolExp::atom(
                    "amount",
                    @core.MatchOp::Gte(Json::number(100.0)),
                  ),
                  "high",
                ),
              ],
              transfers=[],
            ),
          ),
        ),
        @core.ComputationBinding::new(
          id=Some("cnt_nn_order"),
          target=@core.BindingTarget::Property(
            record="NnOrder",
            property="child_cnt",
          ),
          spec=@core.ComputationSpec::Count(
            @core.CountSpec::new(record_name="NnOrderChild"),
          ),
          join_key=Some(
            @core.JoinKeySpec::equi_join([
              @core.KeyEquiJoinPair::new(
                host_property="id",
                source_property="order_id",
              ),
            ]),
          ),
        ),
        @core.ComputationBinding::new(
          id=Some("rsm_nn_custom"),
          target=@core.BindingTarget::Properties(record="NnCustomOrder", properties=[
            "status", "ver",
          ]),
          spec=@core.ComputationSpec::RecordStateMachine(
            @core.RecordStateMachineSpec::new(
              state_property="status",
              version_property=Some("ver"),
              states=[
                @core.StateNodeSpec::new("normal"),
                @core.StateNodeSpec::new(
                  "vip_custom",
                  compute_value_name=Some("fmt_nn_vip"),
                ),
              ],
              initial_state="normal",
              initial_state_rules=[
                (
                  @core.BoolExp::atom(
                    "vip",
                    @core.MatchOp::Eq(Json::boolean(true)),
                  ),
                  "vip_custom",
                ),
              ],
              transfers=[],
            ),
          ),
        ),
        @core.ComputationBinding::new(
          id=Some("rsm_nn_rel"),
          target=@core.BindingTarget::Properties(record="NnMemberLink", properties=[
            "status", "ver",
          ]),
          spec=@core.ComputationSpec::RecordStateMachine(
            @core.RecordStateMachineSpec::new(
              state_property="status",
              version_property=Some("ver"),
              states=[@core.StateNodeSpec::new("invited")],
              initial_state="invited",
              transfers=[],
            ),
          ),
        ),
        @core.ComputationBinding::new(
          id=Some("rsm_nn_merged_ent"),
          target=@core.BindingTarget::Properties(record="NnMergedAll", properties=[
            "status", "ver",
          ]),
          spec=@core.ComputationSpec::RecordStateMachine(
            @core.RecordStateMachineSpec::new(
              state_property="status",
              version_property=Some("ver"),
              states=[
                @core.StateNodeSpec::new("low"),
                @core.StateNodeSpec::new("top"),
              ],
              initial_state="low",
              initial_state_rules=[
                (
                  @core.BoolExp::atom(
                    "score",
                    @core.MatchOp::Gte(Json::number(50.0)),
                  ),
                  "top",
                ),
              ],
              transfers=[],
            ),
          ),
        ),
        @core.ComputationBinding::new(
          id=Some("rsm_nn_merged_rel"),
          target=@core.BindingTarget::Properties(record="NnMergedRelAll", properties=[
            "status", "ver",
          ]),
          spec=@core.ComputationSpec::RecordStateMachine(
            @core.RecordStateMachineSpec::new(
              state_property="status",
              version_property=Some("ver"),
              states=[@core.StateNodeSpec::new("linked")],
              initial_state="linked",
              transfers=[],
            ),
          ),
        ),
      ],
    ),
  ])

  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_state_value("fmt_nn_vip", fn(_prev, _ev) {
    @driver.SqlValue::Text("VIP_CUSTOM_VAL")
  })
  let ctrl = @runtime.Controller::new(schema, drv)
  @computations.register_builtin_computations_on_controller(
    ctrl,
    callbacks=Some(cbs),
  )
  ctrl.setup()

  // A. Verify real DB column metadata on ALL 4 table types + negative controls
  // 1. Plain entity
  assert_db_column_not_null(drv, "NnOrder", "status", true, label)
  assert_db_column_not_null(drv, "NnOrder", "ver", true, label)
  assert_db_column_not_null(drv, "NnOrder", "amount", true, label)
  // Non-initial-materialized derived columns MUST remain physically nullable!
  assert_db_column_not_null(drv, "NnOrder", "note", false, label)
  assert_db_column_not_null(drv, "NnOrder", "child_cnt", false, label)

  // 2. Custom compute_value_name initial state -> status stays nullable, ver is NOT NULL!
  assert_db_column_not_null(drv, "NnCustomOrder", "status", false, label)
  assert_db_column_not_null(drv, "NnCustomOrder", "ver", true, label)

  let rel_table = match
    ctrl.storage(@kernel.Cap::mint()).table_map
    .get_relation("NnMemberLink")
    .unwrap().layout {
    @storage.RelationLayout::JoinTable(table_name~, ..) => table_name
    _ => abort("expected JoinTable for NnMemberLink")
  }
  let merged_ent_table = ctrl.storage(@kernel.Cap::mint()).table_map
    .get_entity("NnMergedAll")
    .unwrap().table_name
  let merged_rel_table = match
    ctrl.storage(@kernel.Cap::mint()).table_map
    .get_relation("NnMergedRelAll")
    .unwrap().layout {
    @storage.RelationLayout::JoinTable(table_name~, ..) => table_name
    _ => abort("expected JoinTable for NnMergedRelAll")
  }

  // 3. Relation join table
  assert_db_column_not_null(drv, rel_table, "status", true, label)
  assert_db_column_not_null(drv, rel_table, "ver", true, label)

  // 4. MergedEntity physical STI table
  assert_db_column_not_null(drv, merged_ent_table, "status", true, label)
  assert_db_column_not_null(drv, merged_ent_table, "ver", true, label)

  // 5. MergedRelation physical STI join table
  assert_db_column_not_null(drv, merged_rel_table, "status", true, label)
  assert_db_column_not_null(drv, merged_rel_table, "ver", true, label)

  // B. Raw SQL INSERT NULL negative controls — database engine MUST reject NULL!
  let u = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("NnUser", Map([("name", @driver.SqlValue::Text("alice"))]))
  let g = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("NnGroup", Map([("name", @driver.SqlValue::Text("eng"))]))
  let uid = u.id().unwrap()
  let gid = g.id().unwrap()

  assert_raw_sql_fails(
    drv,
    "INSERT INTO \"NnOrder\" (\"id\", \"status\", \"ver\", \"amount\") VALUES ('raw_o1', NULL, 0, 10)",
    [],
    label +
    ": raw SQL INSERT NULL into NnOrder.status must be rejected by DB NOT NULL",
  )
  assert_raw_sql_fails(
    drv,
    "INSERT INTO \"NnOrder\" (\"id\", \"status\", \"ver\", \"amount\") VALUES ('raw_o2', 'draft', NULL, 10)",
    [],
    label +
    ": raw SQL INSERT NULL into NnOrder.ver must be rejected by DB NOT NULL",
  )
  assert_raw_sql_fails(
    drv,
    "INSERT INTO \"" +
    rel_table +
    "\" (\"id\", \"source_id\", \"target_id\", \"status\", \"ver\") VALUES ('raw_r1', '" +
    uid +
    "', '" +
    gid +
    "', NULL, 0)",
    [],
    label +
    ": raw SQL INSERT NULL into NnMemberLink.status must be rejected by DB NOT NULL",
  )
  assert_raw_sql_fails(
    drv,
    "INSERT INTO \"" +
    merged_ent_table +
    "\" (\"id\", \"__type\", \"status\", \"ver\", \"score\") VALUES ('raw_m1', 'NnMergedA', NULL, 0, 10)",
    [],
    label +
    ": raw SQL INSERT NULL into NnMergedAll.status must be rejected by DB NOT NULL",
  )
  assert_raw_sql_fails(
    drv,
    "INSERT INTO \"" +
    merged_rel_table +
    "\" (\"id\", \"__type\", \"source_id\", \"target_id\", \"status\", \"ver\") VALUES ('raw_mr1', 'NnMergedRelA', '" +
    uid +
    "', '" +
    gid +
    "', NULL, 0)",
    [],
    label +
    ": raw SQL INSERT NULL into NnMergedRelAll.status must be rejected by DB NOT NULL",
  )

  // C. Positive atomic inserts across Entity, Custom, Relation, MergedEntity, MergedRelation (single & batch)
  let o_hi = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("NnOrder", Map([("amount", @driver.SqlValue::Int(200L))]))
  assert_eq(o_hi.get("status"), Some(@driver.SqlValue::Text("high")))
  assert_eq(o_hi.get("ver"), Some(@driver.SqlValue::Int(0L)))

  let o_batch = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_facts_batch("NnOrder", [
      Map([("amount", @driver.SqlValue::Int(10L))]),
      Map([("amount", @driver.SqlValue::Int(150L))]),
    ])
  assert_eq(o_batch[0].get("status"), Some(@driver.SqlValue::Text("draft")))
  assert_eq(o_batch[1].get("status"), Some(@driver.SqlValue::Text("high")))

  let cust = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("NnCustomOrder", Map([("vip", @driver.SqlValue::Bool(true))]))
  let cust_read = ctrl
    .find_one(
      "NnCustomOrder",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cust.id().unwrap())),
    )
    .unwrap()
  assert_eq(
    cust_read.get("status"),
    Some(@driver.SqlValue::Text("VIP_CUSTOM_VAL")),
  )
  assert_eq(cust_read.get("ver"), Some(@driver.SqlValue::Int(0L)))

  let rel = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation("NnMemberLink", uid, gid)
  assert_eq(rel.get("status"), Some(@driver.SqlValue::Text("invited")))
  assert_eq(rel.get("ver"), Some(@driver.SqlValue::Int(0L)))

  let ma = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("NnMergedA", Map([("score", @driver.SqlValue::Int(80L))]))
  assert_eq(ma.get("status"), Some(@driver.SqlValue::Text("top")))
  assert_eq(ma.get("ver"), Some(@driver.SqlValue::Int(0L)))

  let mb_batch = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_facts_batch("NnMergedB", [
      Map([("score", @driver.SqlValue::Int(10L))]),
      Map([("score", @driver.SqlValue::Int(60L))]),
    ])
  assert_eq(mb_batch[0].get("status"), Some(@driver.SqlValue::Text("low")))
  assert_eq(mb_batch[1].get("status"), Some(@driver.SqlValue::Text("top")))

  let mrel = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation("NnMergedRelA", uid, gid)
  assert_eq(mrel.get("status"), Some(@driver.SqlValue::Text("linked")))
  assert_eq(mrel.get("ver"), Some(@driver.SqlValue::Int(0L)))
}

///|
async test "RecordStateMachine real DB NOT NULL DDL & raw SQL NULL rejection across Entity, Relation, MergedEntity & MergedRelation (SQLite & Postgres)" {
  let sqlite = @driver.SqliteDriver::open_memory()
  let sdrv : &@driver.DatabaseDriver = (sqlite : &@driver.DatabaseDriver)
  defer @async.protect_from_cancel(async fn() { sdrv.close() })
  run_real_db_not_null_ddl_parity_case(sdrv, "sqlite")

  @driver.with_isolated_pg_db("v21_rsm_notnull_ddl", async fn(pg) {
    run_real_db_not_null_ddl_parity_case(
      (pg : &@driver.DatabaseDriver),
      "postgres",
    )
  })
}
