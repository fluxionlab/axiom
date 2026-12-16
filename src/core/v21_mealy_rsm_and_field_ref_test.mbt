///|
/// Axiom v2.1 Mealy `RecordStateMachine` & `BoolExp::FieldRef` static compiler tests (runs on wasm-gc, native, js):
/// - `BoolExp::FieldRef` referenced_keys, compile-time field validation & negative controls
/// - `RecordStateTransferSpec` multi-source `from_states` (`source_states`, `from_many`)
///   and `host_match : BoolExp?` compile validation, Theorem 2 DAG, Pass 3 & Pass 5
/// - `RecordStateMachineSpec.initial_state_rules` compile validation & negative controls

///|
test "BoolExp::FieldRef referenced_keys and compile validation (positive & negative)" {
  let expr = @core.BoolExp::and_(
    @core.BoolExp::field_ref(
      "retry_count",
      @core.ScalarCompareOp::Lt,
      "max_retries",
    ),
    @core.BoolExp::field_ref(
      "retry_count",
      @core.ScalarCompareOp::Gte,
      "min_retries",
    ),
  )
  assert_eq(expr.referenced_keys(), [
    "retry_count", "max_retries", "min_retries",
  ])

  // Positive: FilteredEntity using BoolExp::FieldRef compiles cleanly
  let job = @core.Entity::new("JobFR", properties=[
    @core.Property::int("retry_count"),
    @core.Property::int("max_retries"),
  ])
  let retryable_view = @core.Entity::filtered(
    "RetryableJobFR",
    base_entity="JobFR",
    match_exp=@core.BoolExp::field_ref(
      "retry_count",
      @core.ScalarCompareOp::Lt,
      "max_retries",
    ),
  )
  let _schema = @core.Schema::compile([
    @core.SchemaModule::new("fr_ok", entities=[job, retryable_view]),
  ])

  // Negative 1: unknown rhs column in FieldRef -> UnknownReference
  let bad_rhs_view = @core.Entity::filtered(
    "BadRhsJobFR",
    base_entity="JobFR",
    match_exp=@core.BoolExp::field_ref(
      "retry_count",
      @core.ScalarCompareOp::Lt,
      "ghost_limit",
    ),
  )
  let mut caught_rhs = false
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("fr_bad_rhs", entities=[job, bad_rhs_view]),
    ])
  } catch {
    @core.SchemaError::UnknownReference(ref_name~, ..) =>
      caught_rhs = ref_name == "JobFR.ghost_limit"
    _ => ()
  }
  assert_true(
    caught_rhs,
    msg="unknown rhs in BoolExp::FieldRef must fail compile",
  )

  // Negative 2: invalid dotted path in lhs -> InvalidIdentifier
  let bad_lhs_view = @core.Entity::filtered(
    "BadLhsJobFR",
    base_entity="JobFR",
    match_exp=@core.BoolExp::field_ref(
      "123bad",
      @core.ScalarCompareOp::Eq,
      "max_retries",
    ),
  )
  let mut caught_lhs = false
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("fr_bad_lhs", entities=[job, bad_lhs_view]),
    ])
  } catch {
    @core.SchemaError::InvalidIdentifier(..) => caught_lhs = true
    _ => ()
  }
  assert_true(
    caught_lhs,
    msg="invalid lhs path in BoolExp::FieldRef must fail compile",
  )
}

///|
test "Mealy RecordStateTransferSpec from_states, host_match, Pass 3/5 and negative controls" {
  // Helper constructor & source_states deduplication
  let tr_many = @core.RecordStateTransferSpec::from_many(
    from_states=["pending", "running", "pending"],
    next="cancelled",
    trigger_record="JobEvt",
    target_id_path="job_id",
  )
  assert_eq(tr_many.current, "pending")
  assert_eq(tr_many.source_states(), ["pending", "running"])

  let tr_single = @core.RecordStateTransferSpec::new(
    current="pending",
    next="running",
    trigger_record="JobEvt",
    target_id_path="job_id",
  )
  assert_eq(tr_single.source_states(), ["pending"])

  let job = @core.Entity::new("MealyTask", properties=[
    @core.Property::string("status"),
    @core.Property::int("retry_count"),
    @core.Property::int("max_retries"),
    @core.Property::string("tier"),
    @core.Property::int("ver"),
  ])
  let evt = @core.Entity::new("MealyTaskEvt", properties=[
    @core.Property::string("task_id"),
    @core.Property::string("action"),
  ])

  let build_with_rsm = fn(
    rsm : @core.RecordStateMachineSpec,
  ) -> @core.Schema raise @core.SchemaError {
    @core.Schema::compile([
      @core.SchemaModule::new("mealy_mod", entities=[job, evt], computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("rsm_mealy"),
          target=@core.BindingTarget::Properties(record="MealyTask", properties=[
            "status", "retry_count", "ver",
          ]),
          spec=@core.ComputationSpec::RecordStateMachine(rsm),
        ),
      ]),
    ])
  }

  let states = [
    @core.StateNodeSpec::new("pending"),
    @core.StateNodeSpec::new("running"),
    @core.StateNodeSpec::new("retrying"),
    @core.StateNodeSpec::new("failed"),
    @core.StateNodeSpec::new("cancelled"),
  ]

  // Positive: multi-source + host_match referencing both owned (`retry_count`) and unowned (`max_retries`, `tier`)
  // MUST NOT trigger a false Theorem 2 self-cycle, and MUST populate Pass 3 live_old_columns & Pass 5 index!
  let valid_rsm = @core.RecordStateMachineSpec::new(
    state_property="status",
    owned_properties=["retry_count"],
    version_property=Some("ver"),
    states~,
    initial_state="pending",
    transfers=[
      @core.RecordStateTransferSpec::from_many(
        from_states=["pending", "running", "retrying"],
        next="cancelled",
        trigger_record="MealyTaskEvt",
        target_id_path="task_id",
        trigger_match=Some(
          @core.BoolExp::atom(
            "action",
            @core.MatchOp::Eq(Json::string("cancel")),
          ),
        ),
      ),
      @core.RecordStateTransferSpec::from_many(
        from_states=["running", "retrying"],
        next="retrying",
        trigger_record="MealyTaskEvt",
        target_id_path="task_id",
        trigger_match=Some(
          @core.BoolExp::atom(
            "action",
            @core.MatchOp::Eq(Json::string("retry")),
          ),
        ),
        host_match=Some(
          @core.BoolExp::and_(
            @core.BoolExp::atom("tier", @core.MatchOp::Eq(Json::string("pro"))),
            @core.BoolExp::field_ref(
              "retry_count",
              @core.ScalarCompareOp::Lt,
              "max_retries",
            ),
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
    ],
  )
  let compiled = build_with_rsm(valid_rsm)
  let plan = compiled.plan()
  let host_analysis = plan.find_record_plan("MealyTask").unwrap()
  assert_true(
    host_analysis.live_old_columns.contains("tier"),
    msg="Pass 3 must include host_match Atom column 'tier' in live_old_columns",
  )
  assert_true(
    host_analysis.live_old_columns.contains("retry_count"),
    msg="Pass 3 must include host_match FieldRef lhs 'retry_count' in live_old_columns",
  )
  assert_true(
    host_analysis.live_old_columns.contains("max_retries"),
    msg="Pass 3 must include host_match FieldRef rhs 'max_retries' in live_old_columns",
  )
  let mut found_host_match_idx = false
  for idx in plan.inferred_indexes {
    if idx.owner_record == "MealyTask" &&
      idx.index.columns == ["tier"] &&
      idx.reason.contains("host_match") {
      found_host_match_idx = true
    }
  }
  assert_true(
    found_host_match_idx,
    msg="Pass 5 must synthesize index on host_match equality column 'tier'",
  )

  // Negative 1: empty from_states with empty current
  let mut caught_empty = false
  try {
    let _ = build_with_rsm(
      @core.RecordStateMachineSpec::new(
        state_property="status",
        owned_properties=["retry_count"],
        version_property=Some("ver"),
        states~,
        initial_state="pending",
        transfers=[
          @core.RecordStateTransferSpec::from_many(
            from_states=[],
            next="cancelled",
            trigger_record="MealyTaskEvt",
            target_id_path="task_id",
          ),
        ],
      ),
    )
  } catch {
    @core.SchemaError::InvalidComputation(..) => caught_empty = true
    _ => ()
  }
  assert_true(caught_empty, msg="empty from_states must fail compile")

  // Negative 2: undeclared state in from_states
  let mut caught_bad_from = false
  try {
    let _ = build_with_rsm(
      @core.RecordStateMachineSpec::new(
        state_property="status",
        owned_properties=["retry_count"],
        version_property=Some("ver"),
        states~,
        initial_state="pending",
        transfers=[
          @core.RecordStateTransferSpec::from_many(
            from_states=["pending", "nonexistent"],
            next="cancelled",
            trigger_record="MealyTaskEvt",
            target_id_path="task_id",
          ),
        ],
      ),
    )
  } catch {
    @core.SchemaError::InvalidComputation(..) => caught_bad_from = true
    _ => ()
  }
  assert_true(
    caught_bad_from,
    msg="undeclared state in from_states must fail compile",
  )

  // Negative 3: unknown host column in host_match
  let mut caught_bad_host_col = false
  try {
    let _ = build_with_rsm(
      @core.RecordStateMachineSpec::new(
        state_property="status",
        owned_properties=["retry_count"],
        version_property=Some("ver"),
        states~,
        initial_state="pending",
        transfers=[
          @core.RecordStateTransferSpec::new(
            current="pending",
            next="running",
            trigger_record="MealyTaskEvt",
            target_id_path="task_id",
            host_match=Some(
              @core.BoolExp::atom(
                "ghost_col",
                @core.MatchOp::Eq(Json::number(1.0)),
              ),
            ),
          ),
        ],
      ),
    )
  } catch {
    @core.SchemaError::UnknownReference(ref_name~, ..) =>
      caught_bad_host_col = ref_name == "MealyTask.ghost_col"
    _ => ()
  }
  assert_true(
    caught_bad_host_col,
    msg="unknown host column in host_match must fail compile",
  )

  // Negative 4: HierarchyMatch forbidden inside host_match
  let mut caught_hier_host = false
  try {
    let _ = build_with_rsm(
      @core.RecordStateMachineSpec::new(
        state_property="status",
        owned_properties=["retry_count"],
        version_property=Some("ver"),
        states~,
        initial_state="pending",
        transfers=[
          @core.RecordStateTransferSpec::new(
            current="pending",
            next="running",
            trigger_record="MealyTaskEvt",
            target_id_path="task_id",
            host_match=Some(
              @core.BoolExp::hierarchy_match(
                parent_key="tier",
                root_id=Json::string("root"),
              ),
            ),
          ),
        ],
      ),
    )
  } catch {
    @core.SchemaError::InvalidComputation(..) => caught_hier_host = true
    _ => ()
  }
  assert_true(
    caught_hier_host,
    msg="HierarchyMatch in host_match must fail compile",
  )
}

///|
test "RecordStateMachineSpec initial_state_rules compile validation and Theorem 2 cycle detection" {
  let states = [
    @core.StateNodeSpec::new("standard"),
    @core.StateNodeSpec::new("vip"),
    @core.StateNodeSpec::new("review"),
  ]
  let order = @core.Entity::new("InitOrderCore", properties=[
    @core.Property::string("status", nullable=false),
    @core.Property::int("amount"),
    @core.Property::int("threshold"),
    @core.Property::boolean("is_vip"),
    @core.Property::int("derived_score", nullable=true),
  ])

  // Positive: valid rules with Atom and FieldRef
  let _ok = @core.Schema::compile([
    @core.SchemaModule::new("init_ok", entities=[order], computation_bindings=[
      @core.ComputationBinding::new(
        id=Some("rsm_init_ok"),
        target=@core.BindingTarget::Property(
          record="InitOrderCore",
          property="status",
        ),
        spec=@core.ComputationSpec::RecordStateMachine(
          @core.RecordStateMachineSpec::new(
            state_property="status",
            states~,
            initial_state="standard",
            initial_state_rules=[
              (
                @core.BoolExp::atom(
                  "is_vip",
                  @core.MatchOp::Eq(Json::boolean(true)),
                ),
                "vip",
              ),
              (
                @core.BoolExp::field_ref(
                  "amount",
                  @core.ScalarCompareOp::Gte,
                  "threshold",
                ),
                "review",
              ),
            ],
            transfers=[],
          ),
        ),
      ),
    ]),
  ])

  // Negative 1: undeclared target state in initial_state_rules
  let mut caught_bad_state = false
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("init_bad_st", entities=[order], computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("rsm_bad_st"),
          target=@core.BindingTarget::Property(
            record="InitOrderCore",
            property="status",
          ),
          spec=@core.ComputationSpec::RecordStateMachine(
            @core.RecordStateMachineSpec::new(
              state_property="status",
              states~,
              initial_state="standard",
              initial_state_rules=[
                (
                  @core.BoolExp::atom(
                    "is_vip",
                    @core.MatchOp::Eq(Json::boolean(true)),
                  ),
                  "undeclared_state",
                ),
              ],
              transfers=[],
            ),
          ),
        ),
      ]),
    ])
  } catch {
    @core.SchemaError::InvalidComputation(..) => caught_bad_state = true
    _ => ()
  }
  assert_true(
    caught_bad_state,
    msg="undeclared target state in initial_state_rules must fail compile",
  )

  // Negative 2: unknown host property in initial_state_rules
  let mut caught_bad_prop = false
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("init_bad_prop", entities=[order], computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("rsm_bad_prop"),
          target=@core.BindingTarget::Property(
            record="InitOrderCore",
            property="status",
          ),
          spec=@core.ComputationSpec::RecordStateMachine(
            @core.RecordStateMachineSpec::new(
              state_property="status",
              states~,
              initial_state="standard",
              initial_state_rules=[
                (
                  @core.BoolExp::atom(
                    "missing_col",
                    @core.MatchOp::Eq(Json::boolean(true)),
                  ),
                  "vip",
                ),
              ],
              transfers=[],
            ),
          ),
        ),
      ]),
    ])
  } catch {
    @core.SchemaError::UnknownReference(ref_name~, ..) =>
      caught_bad_prop = ref_name == "InitOrderCore.missing_col"
    _ => ()
  }
  assert_true(
    caught_bad_prop,
    msg="unknown property in initial_state_rules must fail compile",
  )

  // Negative 3: HierarchyMatch forbidden in initial_state_rules
  let mut caught_hier = false
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("init_hier", entities=[order], computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("rsm_hier"),
          target=@core.BindingTarget::Property(
            record="InitOrderCore",
            property="status",
          ),
          spec=@core.ComputationSpec::RecordStateMachine(
            @core.RecordStateMachineSpec::new(
              state_property="status",
              states~,
              initial_state="standard",
              initial_state_rules=[
                (
                  @core.BoolExp::hierarchy_match(
                    parent_key="status",
                    root_id=Json::string("r0"),
                  ),
                  "vip",
                ),
              ],
              transfers=[],
            ),
          ),
        ),
      ]),
    ])
  } catch {
    @core.SchemaError::InvalidComputation(..) => caught_hier = true
    _ => ()
  }
  assert_true(
    caught_hier,
    msg="HierarchyMatch in initial_state_rules must fail compile",
  )

  // Negative 4: Theorem 2 cycle via host_match <-> derived_score depending on status
  let mut caught_cycle = false
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("init_cycle", entities=[order], computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("rsm_cyc"),
          target=@core.BindingTarget::Property(
            record="InitOrderCore",
            property="status",
          ),
          spec=@core.ComputationSpec::RecordStateMachine(
            @core.RecordStateMachineSpec::new(
              state_property="status",
              states~,
              initial_state="standard",
              transfers=[
                @core.RecordStateTransferSpec::new(
                  current="standard",
                  next="vip",
                  trigger_record="InitOrderCore",
                  trigger_mutation=@core.MutationEventKind::Update,
                  trigger_keys=["amount"],
                  target_id_path="id",
                  host_match=Some(
                    @core.BoolExp::atom(
                      "derived_score",
                      @core.MatchOp::Gt(Json::number(0.0)),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        @core.ComputationBinding::new(
          id=Some("score_cyc"),
          target=@core.BindingTarget::Property(
            record="InitOrderCore",
            property="derived_score",
          ),
          spec=@core.ComputationSpec::Custom(
            @core.CustomComputationSpec::new(name="score_from_status", attribute_query=[
              "status",
            ]),
          ),
        ),
      ]),
    ])
  } catch {
    @core.SchemaError::CyclicDependency(..) => caught_cycle = true
    _ => ()
  }
  assert_true(
    caught_cycle,
    msg="Theorem 2 must reject cycle between RSM host_match and derived column",
  )
}
