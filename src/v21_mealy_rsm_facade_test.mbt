///|
/// Root `@axiom` facade end-to-end contract for Mealy `RecordStateMachine` & atomic insert materialization:
/// verifies top-level re-exports (`BoolExp::field_ref`, `RecordStateTransferSpec::from_many`,
/// `RecordStateTransferSpec::source_states`, `RecordStateMachineSpec.initial_state_rules`),
/// `OutboxSpec.match_exp` with `BoolExp::FieldRef`, and `ManagedRuntime` parity on SQLite & Postgres.

///|
async fn run_v21_mealy_facade_case(
  drv : &@axiom.DatabaseDriver,
  label : String,
) -> Unit {
  let job = @axiom.Entity::new("FacMealyJob", properties=[
    @axiom.Property::string("status", nullable=false),
    @axiom.Property::int("ver", nullable=false),
    @axiom.Property::int(
      "attempts",
      default_value=Some(@axiom.DefaultValueSpec::Literal(Json::number(0.0))),
    ),
    @axiom.Property::int(
      "max_attempts",
      default_value=Some(@axiom.DefaultValueSpec::Literal(Json::number(2.0))),
    ),
    @axiom.Property::boolean(
      "fast_track",
      default_value=Some(@axiom.DefaultValueSpec::Literal(Json::boolean(false))),
    ),
  ])
  let evt = @axiom.Entity::new("FacMealyEvt", properties=[
    @axiom.Property::string("job_id"),
    @axiom.Property::string("op"),
  ])
  let tr_cancel = @axiom.RecordStateTransferSpec::from_many(
    from_states=["queued", "running"],
    next="cancelled",
    trigger_record="FacMealyEvt",
    target_id_path="job_id",
    trigger_match=Some(
      @axiom.BoolExp::atom("op", @axiom.MatchOp::Eq(Json::string("cancel"))),
    ),
  )
  assert_eq(tr_cancel.source_states(), ["queued", "running"])

  let schema = @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "fac_mealy_mod",
      entities=[job, evt],
      computation_bindings=[
        @axiom.ComputationBinding::new(
          id=Some("fac_mealy_rsm"),
          target=@axiom.BindingTarget::Properties(record="FacMealyJob", properties=[
            "status", "ver", "attempts",
          ]),
          spec=@axiom.ComputationSpec::RecordStateMachine(
            @axiom.RecordStateMachineSpec::new(
              state_property="status",
              owned_properties=["attempts"],
              version_property=Some("ver"),
              states=[
                @axiom.StateNodeSpec::new("queued"),
                @axiom.StateNodeSpec::new("running"),
                @axiom.StateNodeSpec::new("failed"),
                @axiom.StateNodeSpec::new("cancelled"),
              ],
              initial_state="queued",
              initial_state_rules=[
                (
                  @axiom.BoolExp::atom(
                    "fast_track",
                    @axiom.MatchOp::Eq(Json::boolean(true)),
                  ),
                  "running",
                ),
              ],
              transfers=[
                tr_cancel,
                @axiom.RecordStateTransferSpec::from_many(
                  from_states=["queued", "running"],
                  next="failed",
                  trigger_record="FacMealyEvt",
                  target_id_path="job_id",
                  trigger_match=Some(
                    @axiom.BoolExp::atom(
                      "op",
                      @axiom.MatchOp::Eq(Json::string("fail_if_exhausted")),
                    ),
                  ),
                  host_match=Some(
                    @axiom.BoolExp::field_ref(
                      "attempts",
                      @axiom.ScalarCompareOp::Gte,
                      "max_attempts",
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
      outboxes=[
        @axiom.OutboxSpec::new(
          name="ob_exhausted_job",
          topic="job.exhausted",
          source_record="FacMealyJob",
          mutation_types=[@axiom.MutationEventKind::Create],
          match_exp=Some(
            @axiom.BoolExp::field_ref(
              "attempts",
              @axiom.ScalarCompareOp::Gte,
              "max_attempts",
            ),
          ),
        ),
      ],
    ),
  ])

  let rt = @axiom.new_managed_controller(schema, drv)
  rt.setup()

  // Fast-track job starts in 'running' atomically with ver = 0; max_attempts=0 triggers FieldRef Outbox
  let fast = rt.controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "FacMealyJob",
      Map([
        ("fast_track", @axiom.SqlValue::Bool(true)),
        ("max_attempts", @axiom.SqlValue::Int(0L)),
      ]),
    )
  assert_eq(
    fast.get("status"),
    Some(@axiom.SqlValue::Text("running")),
    msg=label +
      ": facade fast_track initial_state_rules must materialize 'running'",
  )
  assert_eq(fast.get("ver"), Some(@axiom.SqlValue::Int(0L)))

  // Normal job starts in 'queued' with max_attempts=2; Outbox FieldRef does NOT match (0 < 2)
  let norm = rt.controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("FacMealyJob", Map([]))
  assert_eq(norm.get("status"), Some(@axiom.SqlValue::Text("queued")))

  let claimed = rt.outbox
    .unwrap()
    .claim_outbox_batch(drv, "w1", topic=Some("job.exhausted"), limit=10)
  assert_eq(
    claimed.length(),
    1,
    msg=label +
      ": OutboxSpec with BoolExp::FieldRef must enqueue exactly the exhausted job",
  )
  assert_eq(claimed[0].record_id, fast.id().unwrap())

  // Cancel fast-track job from 'running' (second source state of from_states)
  let _ = rt.controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "FacMealyEvt",
      Map([
        ("job_id", @axiom.SqlValue::Text(fast.id().unwrap())),
        ("op", @axiom.SqlValue::Text("cancel")),
      ]),
    )
  let fast_after = rt
    .find_one(
      "FacMealyJob",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(fast.id().unwrap())),
    )
    .unwrap()
  assert_eq(fast_after.get("status"), Some(@axiom.SqlValue::Text("cancelled")))
  assert_eq(fast_after.get("ver"), Some(@axiom.SqlValue::Int(1L)))
}

///|
async test "Root @axiom facade Mealy RSM, atomic init, and Outbox FieldRef (SQLite & Postgres)" {
  let sqlite = @axiom.SqliteDriver::open_memory()
  let sdrv : &@axiom.DatabaseDriver = (sqlite : &@axiom.DatabaseDriver)
  defer @async.protect_from_cancel(async fn() { sdrv.close() })
  run_v21_mealy_facade_case(sdrv, "sqlite")

  @axiom.with_isolated_pg_db("v21_mealy_facade", async fn(pg) {
    run_v21_mealy_facade_case((pg : &@axiom.DatabaseDriver), "postgres")
  })
}
