///|
/// Axiom v2.1 REQ-04 & REQ-05 dual-database (SQLite + real PostgreSQL 18),
/// dual-target (native + js) contract & concurrency tests:
/// - REQ-04: Mealy `RecordStateTransferSpec` multi-source `from_states`,
///   `host_match` (literal & `BoolExp::FieldRef` column-to-column comparison),
///   unsatisfied `host_match` -> Skip (no transition), CAS real-state matching
///   (`cur_state != tr.current`), ambiguity rejection, PG concurrent CAS &
///   multi-source self-loop row lock zero lost updates.
/// - REQ-05: `RecordStateMachineSpec.initial_state_rules` with literal
///   `default_value` overlay + atomic insert-time materialization of `NOT NULL`
///   `state_property` and `version_property = 0` across `Controller`,
///   `ActionWriteContext`, and `BusinessTransactionScope` (single & batch),
///   same-transaction visibility before scheduler propagation, `fence_property`
///   protection, `DerivedFieldGuard` preservation, `compute_full` idempotency,
///   custom `compute_value_name` fallback, and relation-hosted `NOT NULL` RSM.
/// - REQ-04: `BoolExp::FieldRef` end-to-end across `FilteredEntity`, `Count`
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
  let j_pending = ctrl.create_fact("MealyJob", Map([]))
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
  let _ = ctrl.create_fact(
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
  let j_running = ctrl.create_fact("MealyJob", Map([]))
  let j_running_id = j_running.id().unwrap()
  let _ = ctrl.create_fact(
    "MealyJobEvt",
    Map([
      ("job_id", @driver.SqlValue::Text(j_running_id)),
      ("kind", @driver.SqlValue::Text("start")),
    ]),
  )
  let _ = ctrl.create_fact(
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
  let j_retry = ctrl.create_fact(
    "MealyJob",
    Map([("max_retries", @driver.SqlValue::Int(2L))]),
  )
  let j_retry_id = j_retry.id().unwrap()
  let _ = ctrl.create_fact(
    "MealyJobEvt",
    Map([
      ("job_id", @driver.SqlValue::Text(j_retry_id)),
      ("kind", @driver.SqlValue::Text("start")),
    ]),
  )
  // Retry #1: 0 < 2 -> retrying, retry_count = 1
  let _ = ctrl.create_fact(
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
  let _ = ctrl.create_fact(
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
  let _ = ctrl.create_fact(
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
    let _ = ctrl.create_fact(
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
  let j_esc = ctrl.create_fact(
    "MealyJob",
    Map([("priority", @driver.SqlValue::Int(3L))]),
  )
  let j_esc_id = j_esc.id().unwrap()
  let _ = ctrl.create_fact(
    "MealyJobEvt",
    Map([
      ("job_id", @driver.SqlValue::Text(j_esc_id)),
      ("kind", @driver.SqlValue::Text("start")),
    ]),
  )
  // priority=3 < 10 -> escalate must NOT transition and must NOT error
  let _ = ctrl.create_fact(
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
  let _ = ctrl.update_fact(
    "MealyJob",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(j_esc_id)),
    Map([("priority", @driver.SqlValue::Int(12L))]),
  )
  // 4. Ambiguity rejection when two host_match branches match distinct next states
  let mut caught_ambig = false
  try {
    let _ = ctrl.create_fact(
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
  let _ = ctrl.create_fact(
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
    let _ = ctrl.create_fact(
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
async test "REQ-04 Mealy RecordStateTransferSpec from_states & host_match (SQLite & Postgres)" {
  let sqlite = @driver.SqliteDriver::open_memory()
  let sdrv : &@driver.DatabaseDriver = (sqlite : &@driver.DatabaseDriver)
  defer @async.protect_from_cancel(async fn() { sdrv.close() })
  run_mealy_rsm_case(sdrv, "sqlite")

  @driver.with_isolated_pg_db("v21_mealy_rsm", async fn(pg) {
    run_mealy_rsm_case((pg : &@driver.DatabaseDriver), "postgres")
  })
}

///|
async test "REQ-04 Postgres concurrent multi-source CAS & self-loop row lock (zero lost update)" {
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
    let j1 = ctrl.create_fact("ConcMealyJob", Map([]))
    let j1_id = j1.id().unwrap()
    let _ = ctrl.create_fact(
      "ConcMealyEvt",
      Map([
        ("job_id", @driver.SqlValue::Text(j1_id)),
        ("kind", @driver.SqlValue::Text("activate")),
      ]),
    )
    // Move to 'retrying' first so all 8 concurrent bumps hit the self-loop on 'retrying'
    let _ = ctrl.create_fact(
      "ConcMealyEvt",
      Map([
        ("job_id", @driver.SqlValue::Text(j1_id)),
        ("kind", @driver.SqlValue::Text("bump")),
      ]),
    )
    @async.with_task_group(fn(group) {
      for _i = 0; _i < 8; _i = _i + 1 {
        group.spawn_bg(async fn() {
          let _ = ctrl.create_fact(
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
            ctrl.create_fact(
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

  // A. Controller::create_fact (all 3 branches + fence_property remains Null)
  let c_vip = ctrl.create_fact(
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

  let c_manual = ctrl.create_fact(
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

  let c_auto = ctrl.create_fact(
    "InitOrder",
    Map([("amount", @driver.SqlValue::Int(40L))]),
  )
  assert_eq(c_auto.get("status"), Some(@driver.SqlValue::Text("auto_approved")))
  assert_eq(c_auto.get("ver"), Some(@driver.SqlValue::Int(0L)))

  // B. Controller::create_facts_batch
  let c_batch = ctrl.create_facts_batch("InitOrder", [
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
    let _ = ctrl.create_fact(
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
    let _ = ctrl.create_facts_batch("InitOrder", [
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
  let cust_vip = ctrl.create_fact(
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
  let u1 = ctrl.create_fact(
    "InitUser",
    Map([("name", @driver.SqlValue::Text("u1"))]),
  )
  let t1 = ctrl.create_fact(
    "InitTeam",
    Map([("title", @driver.SqlValue::Text("t1"))]),
  )
  let rel1 = ctrl.create_relation(
    "InitMembership",
    u1.id().unwrap(),
    t1.id().unwrap(),
    properties=Map([("pre_approved", @driver.SqlValue::Bool(true))]),
  )
  assert_eq(rel1.get("status"), Some(@driver.SqlValue::Text("active")))
  assert_eq(rel1.get("ver"), Some(@driver.SqlValue::Int(0L)))
}

///|
async test "REQ-05 RecordStateMachineSpec initial_state_rules & atomic NOT NULL insert materialization (SQLite & Postgres)" {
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

  let b = ctrl.create_fact(
    "FrBucket",
    Map([("code", @driver.SqlValue::Text("b1"))]),
  )
  let _ = ctrl.create_fact(
    "FrItem",
    Map([
      ("bucket_code", @driver.SqlValue::Text("b1")),
      ("used", @driver.SqlValue::Int(5L)),
      ("quota", @driver.SqlValue::Int(10L)),
    ]),
  )
  let i2 = ctrl.create_fact(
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
  let _ = ctrl.update_fact(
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
async test "REQ-04 BoolExp::FieldRef end-to-end across FilteredEntity, Count IVM, and MatchLock (SQLite & Postgres)" {
  let sqlite = @driver.SqliteDriver::open_memory()
  let sdrv : &@driver.DatabaseDriver = (sqlite : &@driver.DatabaseDriver)
  defer @async.protect_from_cancel(async fn() { sdrv.close() })
  run_field_ref_e2e_case(sdrv, "sqlite")

  @driver.with_isolated_pg_db("v21_field_ref_e2e", async fn(pg) {
    run_field_ref_e2e_case((pg : &@driver.DatabaseDriver), "postgres")
  })
}
