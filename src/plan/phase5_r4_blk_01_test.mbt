///|
/// Phase 5 M-01 / S1.1 `R4-BLK-01` compile-time, Pass 2 Serializable, lock_footprint,
/// privacy-flow, and write-protection regression tests (`wasm-gc` + `native` + `js`).

///|
priv enum P5B01Order {
  Witness
}

///|
priv enum P5B01Config {
  Witness
}

///|
priv enum P5B01Audit {
  Witness
}

///|
fn p5b01_param(
  name : String,
  value_type : @ontology.ColumnValueType,
) -> @ontology.ParamDecl {
  { name, value_type, required: true, }
}

///|
fn p5b01_try_compile_err(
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
test "phase5_r4_blk_01_plan: EntityCol/CauseCol/TargetCol _version in writes and GateDecl compile, upgrade Pass 2 Serializable, and enter lock_footprint" {
  let (auth_o, ent_o, (o_st, o_cfg, o_amt, o_prev_ver, o_ref_ver)) = @ontology.define_entity(
    P5B01Order::Witness,
    "p5b01_ord",
    fn(m) {
      let st = m.state_col("state", states=["draft", "approved", "locked"], initial_states=[
        "draft",
      ])
      let cfg = m.registered_string("cfg_id")
      let amt = m.registered_int("amount")
      let prev_ver = m.registered_int("prev_ver", nullable=true)
      let ref_ver = m.registered_int("ref_ver", nullable=true)
      (st, cfg, amt, prev_ver, ref_ver)
    },
  )
  let (auth_c, _ent_c, c_val) = @ontology.define_entity(
    P5B01Config::Witness,
    "p5b01_cfg",
    fn(m) { m.registered_int("val") },
  )
  let (auth_a, _ent_a, (a_target_id, a_snap)) = @ontology.define_entity(
    P5B01Audit::Witness,
    "p5b01_audit",
    fn(m) {
      let tid = m.fact_string("target_id")
      let snap = m.fact_json("snapshot_json")
      (tid, snap)
    },
  )

  // GateDecl reading BOTH TargetCol("p5b01_ord", "_version") and EntityCol("p5b01_cfg", ..., "_version")
  let gate_ver = auth_o.define_gate(
    "g_ver_check",
    entered_state="locked",
    refusal_code="GATE_VER_TOO_LOW",
    predicate=@ontology.Expr::Binary(
      @ontology.BinaryOp::And,
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Gte,
        @ontology.Expr::TargetCol(entity="p5b01_ord", col="_version"),
        @ontology.Expr::LitInt(2L),
      ),
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Gte,
        @ontology.Expr::EntityCol(
          entity="p5b01_cfg",
          row_id_expr=@ontology.field_expr(o_cfg),
          col="_version",
        ),
        @ontology.Expr::LitInt(2L),
      ),
    ),
  )

  let spec_o = auth_o.build_spec(gates=[gate_ver])
  let spec_c = auth_c.build_spec()
  let spec_a = auth_a.build_spec()

  let b_ord = auth_o.export_birth(
    "b_ord",
    body=@ontology.patch_stmt([
      @ontology.birth_state(auth_o, o_st, "draft"),
      @ontology.birth_set(auth_o, o_cfg, @ontology.Expr::Param("cfg_id")),
      @ontology.birth_set(auth_o, o_amt, @ontology.Expr::Param("amount")),
    ]),
  )
  let b_cfg = auth_c.export_birth(
    "b_cfg",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_c, c_val, @ontology.Expr::Param("val")),
    ]),
  )
  let t_bump_cfg = auth_c.export_transition(
    "t_bump_cfg",
    body=@ontology.patch_stmt([
      @ontology.patch_add(auth_c, c_val, @ontology.Expr::LitInt(1L)),
    ]),
  )
  // Mode C single-entity update reading TargetCol("_version") and cross-table EntityCol("_version")
  let t_edit_ord = auth_o.export_transition(
    "t_edit_ord",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_o, o_amt, @ontology.Expr::Param("amount")),
      @ontology.patch_set(
        auth_o,
        o_prev_ver,
        @ontology.Expr::TargetCol(entity="p5b01_ord", col="_version"),
      ),
      @ontology.patch_set(
        auth_o,
        o_ref_ver,
        @ontology.Expr::EntityCol(
          entity="p5b01_cfg",
          row_id_expr=@ontology.field_expr(o_cfg),
          col="_version",
        ),
      ),
    ]),
  )
  let t_approve = auth_o.export_transition(
    "t_approve",
    from_states=Some(["draft"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_o, o_st, "approved"),
      @ontology.patch_set(auth_o, o_amt, @ontology.Expr::Param("amount")),
    ]),
  )
  let t_lock = auth_o.export_transition(
    "t_lock",
    from_states=Some(["approved"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_o, o_st, "locked")]),
  )

  // AdminAuditLog sibling birth reading EntityCol("p5b01_ord", Param("id"), "_version")
  let b_audit_before = auth_a.export_birth(
    "b_audit_before",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_a, a_target_id, @ontology.Expr::Param("id")),
      @ontology.birth_set(
        auth_a,
        a_snap,
        @ontology.expr_json_object([
          (
            "before_ver",
            @ontology.Expr::EntityCol(
              entity="p5b01_ord",
              row_id_expr=@ontology.Expr::Param("id"),
              col="_version",
            ),
          ),
          (
            "before_amt",
            @ontology.Expr::EntityCol(
              entity="p5b01_ord",
              row_id_expr=@ontology.Expr::Param("id"),
              col="amount",
            ),
          ),
        ]),
      ),
    ]),
  )
  // Cascade birth on entering "approved" reading CauseCol("p5b01_ord", "_version")
  let b_audit_after = auth_a.export_birth(
    "b_audit_after",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_a, a_target_id, @ontology.Expr::CausePk),
      @ontology.birth_set(
        auth_a,
        a_snap,
        @ontology.expr_json_object([
          (
            "after_ver",
            @ontology.Expr::CauseCol(entity="p5b01_ord", col="_version"),
          ),
          (
            "cfg_ver",
            @ontology.Expr::EntityCol(
              entity="p5b01_cfg",
              row_id_expr=@ontology.Expr::CauseCol(
                entity="p5b01_ord",
                col="cfg_id",
              ),
              col="_version",
            ),
          ),
        ]),
      ),
    ]),
  )
  let rule_audit_after = @ontology.bind_birth_on_enter(
    "r_audit_after",
    ent_o,
    cause_state="approved",
    b_audit_after,
    id_expr=@ontology.Expr::CausePk,
  )

  let match_id = @ontology.MatchSpec::MatchByColEq(
    target_col="id",
    scalar=@ontology.ScalarRef::ParamScalar("id"),
    extra_filter=None,
  )

  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "p5b01_mod",
      entities=[spec_o, spec_c, spec_a],
      cascade_rules=[rule_audit_after],
      interactions=[
        @ontology.InteractionDecl::new(
          "create_ord",
          params=[
            p5b01_param("id", @ontology.ColumnValueType::Text),
            p5b01_param("cfg_id", @ontology.ColumnValueType::Text),
            p5b01_param("amount", @ontology.ColumnValueType::Int64),
          ],
          actions=[
            @ontology.bind_birth_action(
              "a_create_ord",
              b_ord,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "create_cfg",
          params=[
            p5b01_param("id", @ontology.ColumnValueType::Text),
            p5b01_param("val", @ontology.ColumnValueType::Int64),
          ],
          actions=[
            @ontology.bind_birth_action(
              "a_create_cfg",
              b_cfg,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "bump_cfg",
          params=[p5b01_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action("a_bump_cfg", t_bump_cfg, match_spec=match_id),
          ],
        ),
        @ontology.InteractionDecl::new(
          "edit_ord",
          params=[
            p5b01_param("id", @ontology.ColumnValueType::Text),
            p5b01_param("amount", @ontology.ColumnValueType::Int64),
          ],
          actions=[
            @ontology.bind_action("a_edit_ord", t_edit_ord, match_spec=match_id),
          ],
        ),
        @ontology.InteractionDecl::new(
          "approve_with_audit",
          params=[
            p5b01_param("id", @ontology.ColumnValueType::Text),
            p5b01_param("audit_id", @ontology.ColumnValueType::Text),
            p5b01_param("amount", @ontology.ColumnValueType::Int64),
          ],
          actions=[
            @ontology.bind_action("a_approve", t_approve, match_spec=match_id),
            @ontology.bind_birth_action(
              "a_audit_before",
              b_audit_before,
              id_expr=@ontology.Expr::Param("audit_id"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "lock_ord",
          params=[p5b01_param("id", @ontology.ColumnValueType::Text)],
          actions=[@ontology.bind_action("a_lock", t_lock, match_spec=match_id)],
        ),
      ],
    ),
  ])

  // D-06 / D-07.2 / D-08 Layer 1: `edit_ord`, `approve_with_audit` (Exclusive due to dynamic CauseCol
  // EntityCol), and `bump_cfg` (Shared) all share the same conflict group via `(p5b01_cfg, "_version")`!
  let bump_ip = plan.interaction("bump_cfg").unwrap()
  let edit_ip = plan.interaction("edit_ord").unwrap()
  let approve_ip = plan.interaction("approve_with_audit").unwrap()
  assert_eq(bump_ip.conflict_group_id, edit_ip.conflict_group_id)
  assert_eq(bump_ip.conflict_group_id, approve_ip.conflict_group_id)
  assert_eq(bump_ip.isolation, @plan.IsolationLevel::ReadCommitted)
  match (approve_ip.group_gate_mode, bump_ip.group_gate_mode) {
    (
      @plan.GroupGateMode::Exclusive(gate_id=g1),
      @plan.GroupGateMode::Shared(gate_id=g2),
    ) => assert_eq(g1, g2)
    _ =>
      fail(
        "expected Exclusive(g) for approve_with_audit and Shared(g) for bump_cfg",
      )
  }
  // `edit_ord` reads `EntityCol("p5b01_cfg", ..., "_version")`, so `p5b01_cfg` MUST be in lock_footprint!
  let edit_fp = plan.interaction("edit_ord").unwrap().layers[0].lock_footprint
  assert_true(edit_fp.contains("p5b01_cfg"))
}

///|
test "phase5_r4_blk_01_plan: privacy_flow enforces shows_cols & CountOnly on EntityCol/CauseCol/TargetCol _version and honors declassified_cols" {
  let (auth_o, _ent_o, o_amt) = @ontology.define_entity(
    P5B01Order::Witness,
    "p5b01_priv_ord",
    fn(m) { m.registered_int("amount") },
  )
  let (auth_a, _ent_a, a_ver) = @ontology.define_entity(
    P5B01Audit::Witness,
    "p5b01_priv_aud",
    fn(m) { m.fact_int("captured_ver") },
  )
  let spec_o = auth_o.build_spec()
  let spec_a = auth_a.build_spec()

  let b_aud = auth_a.export_birth(
    "b_aud",
    body=@ontology.patch_stmt([
      @ontology.birth_set(
        auth_a,
        a_ver,
        @ontology.Expr::EntityCol(
          entity="p5b01_priv_ord",
          row_id_expr=@ontology.Expr::Param("ord_id"),
          col="_version",
        ),
      ),
    ]),
  )
  let pol_hide_ver = @ontology.PolicySpec::new(
    name="pol_hide_ver",
    entity="p5b01_priv_ord",
    mode=@ontology.PolicyMode::Allow,
    shows_cols=["id", "amount"],
    predicate=@ontology.PolicyExpr::AllowAll,
  )
  let pol_count_only = @ontology.PolicySpec::new(
    name="pol_count_only",
    entity="p5b01_priv_ord",
    mode=@ontology.PolicyMode::CountOnly,
    predicate=@ontology.PolicyExpr::AllowAll,
  )
  let pol_aud_pub = @ontology.PolicySpec::new(
    name="pol_aud_pub",
    entity="p5b01_priv_aud",
    mode=@ontology.PolicyMode::Allow,
    shows_cols=["id", "captured_ver"],
    predicate=@ontology.PolicyExpr::AllowAll,
  )
  let inter_leak = @ontology.InteractionDecl::new(
    "audit_ver",
    params=[
      p5b01_param("id", @ontology.ColumnValueType::Text),
      p5b01_param("ord_id", @ontology.ColumnValueType::Text),
    ],
    actions=[
      @ontology.bind_birth_action(
        "a_aud",
        b_aud,
        id_expr=@ontology.Expr::Param("id"),
      ),
    ],
  )
  // 1. shows_cols hides `_version` -> leaking into public `p5b01_priv_aud.captured_ver` MUST be rejected
  let err_shows = p5b01_try_compile_err([
    @ontology.SchemaModule::new(
      "p5b01_priv_m1",
      entities=[spec_o, spec_a],
      policies=[pol_hide_ver, pol_aud_pub],
      interactions=[inter_leak],
    ),
  ])
  assert_true(
    err_shows is Some(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 2. CountOnly hides `_version` -> leaking MUST be rejected
  let err_co = p5b01_try_compile_err([
    @ontology.SchemaModule::new(
      "p5b01_priv_m2",
      entities=[spec_o, spec_a],
      policies=[pol_count_only, pol_aud_pub],
      interactions=[inter_leak],
    ),
  ])
  assert_true(
    err_co is Some(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 3. Explicit `declassified_cols` for `(p5b01_priv_ord, "_version")` -> compiles cleanly!
  let inter_ok = @ontology.InteractionDecl::new(
    "audit_ver_ok",
    params=[
      p5b01_param("id", @ontology.ColumnValueType::Text),
      p5b01_param("ord_id", @ontology.ColumnValueType::Text),
    ],
    declassified_cols=[@ontology.ColRef::new("p5b01_priv_ord", "_version")],
    actions=[
      @ontology.bind_birth_action(
        "a_aud",
        b_aud,
        id_expr=@ontology.Expr::Param("id"),
      ),
    ],
  )
  let _ = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "p5b01_priv_m3",
      entities=[spec_o, spec_a],
      policies=[pol_hide_ver, pol_aud_pub],
      interactions=[inter_ok],
    ),
  ])

  // 4. TargetCol("_version") and CauseCol("_version") also respect shows_cols & declassified_cols
  let t_target_ver_leak = auth_o.export_transition(
    "t_tv_leak",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        auth_o,
        o_amt,
        @ontology.Expr::TargetCol(entity="p5b01_priv_ord", col="_version"),
      ),
    ]),
  )
  let inter_tv_leak = @ontology.InteractionDecl::new(
    "tv_leak",
    params=[p5b01_param("id", @ontology.ColumnValueType::Text)],
    actions=[
      @ontology.bind_action(
        "a_tv",
        t_target_ver_leak,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="id",
          scalar=@ontology.ScalarRef::ParamScalar("id"),
          extra_filter=None,
        ),
      ),
    ],
  )
  let err_tv = p5b01_try_compile_err([
    @ontology.SchemaModule::new(
      "p5b01_priv_m4",
      entities=[spec_o],
      policies=[pol_hide_ver],
      interactions=[inter_tv_leak],
    ),
  ])
  assert_true(
    err_tv is Some(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )
  let b_aud_cause = auth_a.export_birth(
    "b_aud_cause",
    body=@ontology.patch_stmt([
      @ontology.birth_set(
        auth_a,
        a_ver,
        @ontology.Expr::CauseCol(entity="p5b01_priv_ord", col="_version"),
      ),
    ]),
  )
  let rule_cause_leak = @ontology.bind_birth_on_born(
    "r_cause_leak",
    _ent_o,
    b_aud_cause,
    id_expr=@ontology.Expr::CausePk,
  )
  let b_ord_pub = auth_o.export_birth(
    "b_ord_pub",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_o, o_amt, @ontology.Expr::LitInt(1L)),
    ]),
  )
  let inter_cause_leak = @ontology.InteractionDecl::new(
    "cause_leak",
    params=[p5b01_param("id", @ontology.ColumnValueType::Text)],
    actions=[
      @ontology.bind_birth_action(
        "a_bo",
        b_ord_pub,
        id_expr=@ontology.Expr::Param("id"),
      ),
    ],
  )
  let err_cc = p5b01_try_compile_err([
    @ontology.SchemaModule::new(
      "p5b01_priv_m5",
      entities=[spec_o, spec_a],
      cascade_rules=[rule_cause_leak],
      policies=[pol_hide_ver, pol_aud_pub],
      interactions=[inter_cause_leak],
    ),
  ])
  assert_true(
    err_cc is Some(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )
  let inter_cause_ok = @ontology.InteractionDecl::new(
    "cause_ok",
    params=[p5b01_param("id", @ontology.ColumnValueType::Text)],
    declassified_cols=[@ontology.ColRef::new("p5b01_priv_ord", "_version")],
    actions=[
      @ontology.bind_birth_action(
        "a_bo",
        b_ord_pub,
        id_expr=@ontology.Expr::Param("id"),
      ),
    ],
  )
  let _ = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "p5b01_priv_m6",
      entities=[spec_o, spec_a],
      cascade_rules=[rule_cause_leak],
      policies=[pol_hide_ver, pol_aud_pub],
      interactions=[inter_cause_ok],
    ),
  ])
}

///|
test "phase5_r4_blk_01_plan: _version remains strictly forbidden in partial unique, check constraint, SameRowScalar, and async trigger_pred" {
  let (auth_o, _ent_o, (o_amt, o_der)) = @ontology.define_entity(
    P5B01Order::Witness,
    "p5b01_neg_ord",
    fn(m) { (m.registered_int("amount"), m.derived_int("d_ver")) },
  )

  // 1. PartialUnique.where_expr still rejects TargetCol("_version")
  let spec_pu = auth_o.build_spec(uniques=[
    @ontology.UniqueConstraint::partial_unique(
      name="uq_bad_ver",
      cols=["amount"],
      where_expr=@ontology.Expr::Binary(
        @ontology.BinaryOp::Gt,
        @ontology.Expr::TargetCol(entity="p5b01_neg_ord", col="_version"),
        @ontology.Expr::LitInt(0L),
      ),
    ),
  ])
  let err_pu = p5b01_try_compile_err([
    @ontology.SchemaModule::new("m_pu", entities=[spec_pu]),
  ])
  assert_true(
    err_pu is Some(@plan.PlanError::UnknownColumn(col="_version", ..)),
  )

  // 2. CheckConstraint::Predicate still rejects TargetCol("_version")
  let spec_chk = auth_o.build_spec(checks=[
    @ontology.CheckConstraint::Predicate(
      name="chk_bad_ver",
      expr=@ontology.Expr::Binary(
        @ontology.BinaryOp::Gt,
        @ontology.Expr::TargetCol(entity="p5b01_neg_ord", col="_version"),
        @ontology.Expr::LitInt(0L),
      ),
    ),
  ])
  let err_chk = p5b01_try_compile_err([
    @ontology.SchemaModule::new("m_chk", entities=[spec_chk]),
  ])
  assert_true(
    err_chk is Some(@plan.PlanError::UnknownColumn(col="_version", ..)),
  )

  // 3. DerivedDef::SameRowScalar still rejects TargetCol("_version")
  let spec_der = auth_o.build_spec(derived=[
    auth_o.define_derived(
      o_der,
      @ontology.DerivedDef::SameRowScalar(
        expr=@ontology.Expr::TargetCol(entity="p5b01_neg_ord", col="_version"),
      ),
    ),
  ])
  let err_der = p5b01_try_compile_err([
    @ontology.SchemaModule::new("m_der", entities=[spec_der]),
  ])
  assert_true(
    err_der is Some(@plan.PlanError::UnknownColumn(col="_version", ..)),
  )

  // 4. OutboxDecl.trigger_pred still rejects TargetCol("_version")
  let spec_ok = auth_o.build_spec()
  let err_ob = p5b01_try_compile_err([
    @ontology.SchemaModule::new("m_ob", entities=[spec_ok], outboxes=[
      @ontology.OutboxDecl::new(
        name="ob_bad_ver",
        topic="t_bad_ver",
        source_entity="p5b01_neg_ord",
        trigger_pred=Some(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Gt,
            @ontology.Expr::TargetCol(entity="p5b01_neg_ord", col="_version"),
            @ontology.Expr::LitInt(1L),
          ),
        ),
        payload_cols=[@ontology.project_field(o_amt)],
      ),
    ]),
  ])
  assert_true(
    err_ob is Some(@plan.PlanError::UnknownColumn(col="_version", ..)),
  )
}
