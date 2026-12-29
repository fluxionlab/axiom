///|
/// Phase 5 M-01 / S1.1 `R4-BLK-02` compile-time multi-`StateRole` async binding & cross-column
/// state rejection regression tests (`wasm-gc` + `native` + `js`).

///|
priv enum P5B02Order {
  Witness
}

///|
fn p5b02_param(
  name : String,
  value_type : @ontology.ColumnValueType,
) -> @ontology.ParamDecl {
  { name, value_type, required: true, }
}

///|
fn p5b02_try_compile_err(
  mods : Array[@ontology.SchemaModule],
) -> @plan.PlanError? {
  try {
    let _ = @plan.compile_modules(mods)
    None
  } catch {
    err => Some(err)
  }
}

///|
test "phase5_r4_blk_02_plan: rejects single TimerDecl and single ExternalProcessDecl mixing states across distinct StateRole columns" {
  let (auth_o, ent_o, (c_ord, c_rev, c_kyc, c_due, c_note)) = @ontology.define_entity(
    P5B02Order::Witness,
    "p5b02_ord",
    fn(m) {
      let ord = m.state_col(
        "order_state",
        states=["draft", "active", "closed"],
        initial_states=["draft"],
      )
      let rev = m.state_col(
        "review_state",
        states=["rev_idle", "rev_pending", "rev_timed_out", "rev_done"],
        initial_states=["rev_idle"],
      )
      let kyc = m.state_col(
        "kyc_state",
        states=["kyc_idle", "kyc_waiting", "kyc_verified"],
        initial_states=["kyc_idle"],
      )
      let due = m.registered_timestamp("due_ms", nullable=true)
      let note = m.registered_string("note")
      (ord, rev, kyc, due, note)
    },
  )
  let spec_o = auth_o.build_spec()
  let t_timeout = auth_o.export_transition(
    "t_timeout",
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_o, c_rev, "rev_timed_out"),
    ]),
  )
  let t_ep_ok = auth_o.export_transition(
    "t_ep_ok",
    body=@ontology.patch_stmt([@ontology.patch_state(auth_o, c_rev, "rev_done")]),
  )
  let inter_ok = @ontology.InteractionDecl::new(
    "ep_ok",
    params=[p5b02_param("host_id", @ontology.ColumnValueType::Text)],
    actions=[
      @ontology.bind_action(
        "a_ep_ok",
        t_ep_ok,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="id",
          scalar=@ontology.ScalarRef::ParamScalar("host_id"),
          extra_filter=None,
        ),
      ),
    ],
  )

  // 1. TimerDecl mixing `order_state` ("active") and `review_state` ("rev_pending") -> InvalidTimerSpec
  let err_tm = p5b02_try_compile_err([
    @ontology.SchemaModule::new("m_bad_tm", entities=[spec_o], timers=[
      @ontology.TimerDecl::on_transition(
        name="tm_cross",
        host=ent_o,
        due_at_col="due_ms",
        transition=t_timeout,
        active_states=["active", "rev_pending"],
      ),
    ]),
  ])
  assert_true(
    err_tm is Some(@plan.PlanError::InvalidTimerSpec(timer="tm_cross", ..)),
  )

  // 2. ExternalProcessDecl mixing trigger_state (`review_state`) & active_states (`kyc_state`) -> InvalidExternalProcessSpec
  let err_ep_ta = p5b02_try_compile_err([
    @ontology.SchemaModule::new(
      "m_bad_ep1",
      entities=[spec_o],
      interactions=[inter_ok],
      external_processes=[
        @ontology.ExternalProcessDecl::new(
          name="ep_cross_ta",
          host_entity="p5b02_ord",
          trigger_state=Some("rev_pending"),
          active_states=["kyc_waiting"],
          input_cols=[@ontology.project_field(c_note)],
          on_success_interaction=Some("ep_ok"),
          host_id_param="host_id",
        ),
      ],
    ),
  ])
  assert_true(
    err_ep_ta
    is Some(
      @plan.PlanError::InvalidExternalProcessSpec(process="ep_cross_ta", ..),
    ),
  )

  // 3. ExternalProcessDecl mixing active_states (`review_state`) & late_success_host_states (`order_state`) -> InvalidExternalProcessSpec
  let err_ep_al = p5b02_try_compile_err([
    @ontology.SchemaModule::new(
      "m_bad_ep2",
      entities=[spec_o],
      interactions=[inter_ok],
      external_processes=[
        @ontology.ExternalProcessDecl::new(
          name="ep_cross_al",
          host_entity="p5b02_ord",
          trigger_state=Some("rev_pending"),
          active_states=["rev_pending"],
          late_success_host_states=["closed"],
          compensation_kind=Some("refund"),
          input_cols=[@ontology.project_field(c_note)],
          on_success_interaction=Some("ep_ok"),
          host_id_param="host_id",
        ),
      ],
    ),
  ])
  assert_true(
    err_ep_al
    is Some(
      @plan.PlanError::InvalidExternalProcessSpec(process="ep_cross_al", ..),
    ),
  )

  // 4. ExternalProcessDecl mixing two active_states across `review_state` and `kyc_state` -> InvalidExternalProcessSpec
  let err_ep_aa = p5b02_try_compile_err([
    @ontology.SchemaModule::new(
      "m_bad_ep3",
      entities=[spec_o],
      interactions=[inter_ok],
      external_processes=[
        @ontology.ExternalProcessDecl::new(
          name="ep_cross_aa",
          host_entity="p5b02_ord",
          trigger_on_born=true,
          active_states=["rev_pending", "kyc_waiting"],
          input_cols=[@ontology.project_field(c_note)],
          on_success_interaction=Some("ep_ok"),
          host_id_param="host_id",
        ),
      ],
    ),
  ])
  assert_true(
    err_ep_aa
    is Some(
      @plan.PlanError::InvalidExternalProcessSpec(process="ep_cross_aa", ..),
    ),
  )

  let _ = (c_ord, c_kyc, c_due)
}

///|
test "phase5_r4_blk_02_plan: CompiledPlan exposes exact CompiledOutboxPlan/CompiledTimerPlan/CompiledExternalProcessPlan state_col bindings" {
  let (auth_o, ent_o, (c_ord, c_rev, c_kyc, c_due1, c_due2, c_note)) = @ontology.define_entity(
    P5B02Order::Witness,
    "p5b02_bind_ord",
    fn(m) {
      let ord = m.state_col("order_state", states=["draft", "active"], initial_states=[
        "draft",
      ])
      let rev = m.state_col(
        "review_state",
        states=["rev_idle", "rev_pending", "rev_timed_out", "rev_done"],
        initial_states=["rev_idle"],
      )
      let kyc = m.state_col(
        "kyc_state",
        states=["kyc_idle", "kyc_waiting", "kyc_verified"],
        initial_states=["kyc_idle"],
      )
      let due1 = m.registered_timestamp("due1_ms", nullable=true)
      let due2 = m.registered_timestamp("due2_ms", nullable=true)
      let note = m.registered_string("note")
      (ord, rev, kyc, due1, due2, note)
    },
  )
  let spec_o = auth_o.build_spec()
  let t_rev_to = auth_o.export_transition(
    "t_rev_to",
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_o, c_rev, "rev_timed_out"),
    ]),
  )
  let t_kyc_ok = auth_o.export_transition(
    "t_kyc_ok",
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_o, c_kyc, "kyc_verified"),
    ]),
  )
  let inter_kyc = @ontology.InteractionDecl::new(
    "kyc_ok",
    params=[p5b02_param("host_id", @ontology.ColumnValueType::Text)],
    actions=[
      @ontology.bind_action(
        "a_kyc",
        t_kyc_ok,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="id",
          scalar=@ontology.ScalarRef::ParamScalar("host_id"),
          extra_filter=None,
        ),
      ),
    ],
  )
  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "p5b02_bind_mod",
      entities=[spec_o],
      interactions=[inter_kyc],
      outboxes=[
        @ontology.OutboxDecl::new(
          name="ob_ord",
          topic="t1",
          source_entity="p5b02_bind_ord",
          trigger_state=Some("active"),
          payload_cols=[@ontology.project_field(c_note)],
        ),
        @ontology.OutboxDecl::new(
          name="ob_rev",
          topic="t2",
          source_entity="p5b02_bind_ord",
          trigger_state=Some("rev_pending"),
          payload_cols=[@ontology.project_field(c_note)],
        ),
        @ontology.OutboxDecl::new(
          name="ob_pred_only",
          topic="t3",
          source_entity="p5b02_bind_ord",
          trigger_pred=Some(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::And,
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.field_expr(c_ord),
                @ontology.Expr::LitString("active"),
              ),
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.field_expr(c_rev),
                @ontology.Expr::LitString("rev_done"),
              ),
            ),
          ),
          payload_cols=[@ontology.project_field(c_note)],
        ),
      ],
      timers=[
        @ontology.TimerDecl::on_transition(
          name="tm_rev",
          host=ent_o,
          due_at_col="due1_ms",
          transition=t_rev_to,
          active_states=["rev_pending"],
        ),
        @ontology.TimerDecl::on_transition(
          name="tm_unscoped",
          host=ent_o,
          due_at_col="due2_ms",
          transition=t_rev_to,
          active_states=[],
        ),
      ],
      external_processes=[
        @ontology.ExternalProcessDecl::new(
          name="ep_kyc",
          host_entity="p5b02_bind_ord",
          trigger_state=Some("kyc_waiting"),
          active_states=["kyc_waiting"],
          input_cols=[@ontology.project_field(c_note)],
          on_success_interaction=Some("kyc_ok"),
          host_id_param="host_id",
        ),
        @ontology.ExternalProcessDecl::new(
          name="ep_born_only",
          host_entity="p5b02_bind_ord",
          trigger_on_born=true,
          input_cols=[@ontology.project_field(c_note)],
          on_success_interaction=Some("kyc_ok"),
          host_id_param="host_id",
        ),
      ],
    ),
  ])

  assert_eq(plan.compiled_outboxes().length(), 3)
  assert_eq(
    plan.compiled_outbox("ob_ord").unwrap().state_col,
    Some("order_state"),
  )
  assert_eq(
    plan.compiled_outbox("ob_rev").unwrap().state_col,
    Some("review_state"),
  )
  assert_eq(plan.compiled_outbox("ob_pred_only").unwrap().state_col, None)

  assert_eq(plan.compiled_timers().length(), 2)
  assert_eq(
    plan.compiled_timer("tm_rev").unwrap().state_col,
    Some("review_state"),
  )
  assert_eq(plan.compiled_timer("tm_unscoped").unwrap().state_col, None)

  assert_eq(plan.compiled_external_processes().length(), 2)
  assert_eq(
    plan.compiled_external_process("ep_kyc").unwrap().state_col,
    Some("kyc_state"),
  )
  assert_eq(
    plan.compiled_external_process("ep_born_only").unwrap().state_col,
    None,
  )

  // Compatibility with existing accessors
  assert_eq(plan.outboxes().length(), 3)
  assert_eq(plan.timers().length(), 2)
  assert_eq(plan.external_processes().length(), 2)
  let _ = (c_due1, c_due2)
}
