///|
/// Phase 4 M-02 / S2.1 compile-time regression tests for `R3-C-01`, `R3-C-02`, `R3-C-03`, `R3-C-05`:
/// - `R3-C-01`: `subject_path` hop columns MUST be immutable (`Fact | ImmutableRef` and `!mutable_cols`).
/// - `R3-C-02`: Graph-1 `closure_map` privacy flow propagates to cross-entity `entity_update_pc`,
///   KeyedProjection `entity_born_pc` / existence label, and cross-entity `entity_version_label`.
/// - `R3-C-03`: `PartialUnique.where_expr` forbids `FieldSensitivity::Personal(..)` (`InvalidPersonalSubjectPath`)
///   while preserving `Secret`/`SecretPersonal` -> `SecretColumnProjectionForbidden`.
/// - `R3-C-05`: Joint multi-path `NeqCols` `Bool` validation on `(subject_entity, entity)`.

///|
priv enum P4C01User {
  Witness
}

///|
priv enum P4C01Mid {
  Witness
}

///|
priv enum P4C01Item {
  Witness
}

///|
priv enum P4C02Parent {
  Witness
}

///|
priv enum P4C02Child {
  Witness
}

///|
priv enum P4C02KpHost {
  Witness
}

///|
priv enum P4C03User {
  Witness
}

///|
priv enum P4C03Item {
  Witness
}

///|
priv enum P4C05User {
  Witness
}

///|
priv enum P4C05Deal {
  Witness
}

///|
fn p4s21_param(
  name : String,
  value_type : @ontology.ColumnValueType,
) -> @ontology.ParamDecl {
  { name, value_type, required: true, }
}

///|
test "phase4_r3_c01_plan: subject_path rejects mutable Registered/mutable_ref hop columns and accepts immutable Fact/ImmutableRef" {
  // 1) Direct mutable `registered_ref` hop column -> MUST raise `InvalidPersonalSubjectPath`
  let (auth_u1, ent_u1, _u1_em) = @ontology.define_entity(
    P4C01User::Witness,
    "p4c01_u1",
    fn(m) {
      m.registered_personal_string("email", subject_entity="p4c01_u1", subject_path=[
        "id",
      ])
    },
  )
  let (auth_i1, _ent_i1, (_i1_own, _i1_pii)) = @ontology.define_entity(
    P4C01Item::Witness,
    "p4c01_i1",
    fn(m) {
      let own = m.registered_ref(ent_u1, "owner_id")
      let pii = m.registered_personal_string(
        "note",
        subject_entity="p4c01_u1",
        subject_path=["owner_id"],
      )
      (own, pii)
    },
  )
  let r_mut_ref : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_p4c01_1", entities=[
        auth_u1.build_spec(),
        auth_i1.build_spec(),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(r_mut_ref is Err(@plan.PlanError::InvalidPersonalSubjectPath(..)))

  // 2) Single-hop convention using `registered_string` hop column -> MUST raise `InvalidPersonalSubjectPath`
  let (auth_i2, _ent_i2, (_i2_own, _i2_pii)) = @ontology.define_entity(
    P4C01Item::Witness,
    "p4c01_i2",
    fn(m) {
      let own = m.registered_string("owner_id")
      let pii = m.registered_personal_string(
        "note",
        subject_entity="p4c01_u1",
        subject_path=["owner_id"],
      )
      (own, pii)
    },
  )
  let r_mut_str : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_p4c01_2", entities=[
        auth_u1.build_spec(),
        auth_i2.build_spec(),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(r_mut_str is Err(@plan.PlanError::InvalidPersonalSubjectPath(..)))

  // 3) Multi-hop path where intermediate hop `mid.user_id` is mutable `registered_ref` -> MUST raise `InvalidPersonalSubjectPath`
  let (auth_m3, ent_m3, _m3_u) = @ontology.define_entity(
    P4C01Mid::Witness,
    "p4c01_m3",
    fn(m) { m.registered_ref(ent_u1, "user_id") },
  )
  let (auth_i3, _ent_i3, (_i3_mid, _i3_pii)) = @ontology.define_entity(
    P4C01Item::Witness,
    "p4c01_i3",
    fn(m) {
      let mid = m.fact_ref(ent_m3, "mid_id")
      let pii = m.registered_personal_string(
        "note",
        subject_entity="p4c01_u1",
        subject_path=["mid_id", "user_id"],
      )
      (mid, pii)
    },
  )
  let r_mut_mid : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_p4c01_3", entities=[
        auth_u1.build_spec(),
        auth_m3.build_spec(),
        auth_i3.build_spec(),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(r_mut_mid is Err(@plan.PlanError::InvalidPersonalSubjectPath(..)))

  // 3b) State column or Derived column as subject_path hop -> MUST raise `InvalidPersonalSubjectPath`
  let (auth_i3b, _ent_i3b, (_i3b_st, _i3b_pii)) = @ontology.define_entity(
    P4C01Item::Witness,
    "p4c01_i3b",
    fn(m) {
      let st = m.state_col("owner_st", states=["u1", "u2"], initial_states=[
        "u1",
      ])
      let pii = m.registered_personal_string(
        "note",
        subject_entity="p4c01_u1",
        subject_path=["owner_st"],
      )
      (st, pii)
    },
  )
  let r_state_hop : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_p4c01_3b", entities=[
        auth_u1.build_spec(),
        auth_i3b.build_spec(),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_state_hop is Err(@plan.PlanError::InvalidPersonalSubjectPath(..)),
  )

  // 4) Positive control: immutable `fact_ref` hops compile cleanly
  let (auth_m4, ent_m4, _m4_u) = @ontology.define_entity(
    P4C01Mid::Witness,
    "p4c01_m4",
    fn(m) { m.fact_ref(ent_u1, "user_id") },
  )
  let (auth_i4, _ent_i4, (_i4_mid, _i4_pii)) = @ontology.define_entity(
    P4C01Item::Witness,
    "p4c01_i4",
    fn(m) {
      let mid = m.fact_ref(ent_m4, "mid_id")
      let pii = m.registered_personal_string(
        "note",
        subject_entity="p4c01_u1",
        subject_path=["mid_id", "user_id"],
      )
      (mid, pii)
    },
  )
  let _ = @plan.compile_modules([
    @ontology.SchemaModule::new("m_p4c01_4", entities=[
      auth_u1.build_spec(),
      auth_m4.build_spec(),
      auth_i4.build_spec(),
    ]),
  ])
}

///|
test "phase4_r3_c02_plan: Graph-1 closure_map propagates confidential flow to cross-entity Outbox, UpdatedVersion, _version, and KP existence" {
  let (auth_p, ent_p, (p_st, p_sec_sum, p_hid_sum, p_hid_cnt)) = @ontology.define_entity(
    P4C02Parent::Witness,
    "p4c02_parent",
    fn(m) {
      let st = m.state_col("state", states=["open"], initial_states=["open"])
      let ss = m.derived_secret_int("sec_sum")
      let hs = m.derived_int("hid_sum")
      let hc = m.derived_int("hid_cnt")
      (st, ss, hs, hc)
    },
  )
  let (auth_c, _ent_c, (_c_pid, _c_sflag, c_samt, _c_hflag, c_hamt)) = @ontology.define_entity(
    P4C02Child::Witness,
    "p4c02_child",
    fn(m) {
      let pid = m.fact_ref(ent_p, "parent_id")
      let sf = m.registered_secret_bool("s_flag")
      let sa = m.registered_secret_int("s_amt")
      let hf = m.registered_bool("h_flag")
      let ha = m.registered_int("h_amt")
      (pid, sf, sa, hf, ha)
    },
  )
  let fk_pair : @ontology.FkPair = {
    child_fk_col: "parent_id",
    parent_ref_col: "id",
  }
  let p_spec = auth_p.build_spec(derived=[
    auth_p.define_derived(
      p_sec_sum,
      @ontology.DerivedDef::GroupAggregate(
        source_entity="p4c02_child",
        group_by_fks=ReadOnlyArray::from_array([fk_pair]),
        agg=@ontology.AggOp::Sum(
          @ontology.Expr::TargetCol(entity="p4c02_child", col="s_amt"),
        ),
        filter=None,
      ),
    ),
    auth_p.define_derived(
      p_hid_sum,
      @ontology.DerivedDef::GroupAggregate(
        source_entity="p4c02_child",
        group_by_fks=ReadOnlyArray::from_array([fk_pair]),
        agg=@ontology.AggOp::Sum(
          @ontology.Expr::TargetCol(entity="p4c02_child", col="h_amt"),
        ),
        filter=None,
      ),
    ),
    auth_p.define_derived(
      p_hid_cnt,
      @ontology.DerivedDef::GroupAggregate(
        source_entity="p4c02_child",
        group_by_fks=ReadOnlyArray::from_array([fk_pair]),
        agg=@ontology.AggOp::Count,
        filter=None,
      ),
    ),
  ])
  let c_spec = auth_c.build_spec(foreign_keys=[
    {
      name: "fk_p4c02_c_p",
      child_fk_col: "parent_id",
      target_entity: "p4c02_parent",
      parent_ref_col: "id",
    },
  ])

  // `hide_child_cols` makes `h_flag`, `h_amt`, `_version` on Child have vis_level=1.
  let hide_child_cols = @ontology.PolicySpec::new(
    name="pol_hide_child_cols",
    entity="p4c02_child",
    shows_cols=["id", "parent_id"],
    predicate=@ontology.PolicyExpr::AllowAll,
  )
  // `hide_parent_ver` makes `hid_sum`, `hid_cnt`, `_version` on Parent have vis_level=1.
  let hide_parent_ver = @ontology.PolicySpec::new(
    name="pol_hide_parent_ver",
    entity="p4c02_parent",
    shows_cols=["id", "state"],
    predicate=@ontology.PolicyExpr::AllowAll,
  )
  // Symmetric Secret branch on Child (`both_patch=true` so Child._version is NOT leaked!):
  // `s_flag=true` adds +1 (updates Parent._version), `s_flag=false` adds +0 (skips Parent update) -> 1-bit oracle!
  let tr_secret_sym = auth_c.export_transition(
    "tr_secret_sym",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::TargetCol(entity="p4c02_child", col="s_flag"),
      then_branch=@ontology.patch_stmt([
        @ontology.patch_add(auth_c, c_samt, @ontology.Expr::LitInt(1L)),
      ]),
      else_branch=@ontology.patch_stmt([
        @ontology.patch_add(auth_c, c_samt, @ontology.Expr::LitInt(0L)),
      ]),
    ),
  )
  let secret_sym_act = @ontology.bind_action(
    "bump_child_secret_sym",
    tr_secret_sym,
    match_spec=@ontology.MatchSpec::MatchByColEq(
      target_col="id",
      scalar=@ontology.ScalarRef::ParamScalar("cid"),
      extra_filter=None,
    ),
  )
  // vis=1 hidden branch on Child (`h_flag` vis=1 -> flows to Child._version vis=1 & Parent._version vis=1)
  let tr_hid_bump = auth_c.export_transition(
    "tr_hid_bump",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::TargetCol(entity="p4c02_child", col="h_flag"),
      then_branch=@ontology.patch_stmt([
        @ontology.patch_add(auth_c, c_hamt, @ontology.Expr::LitInt(1L)),
      ]),
      else_branch=@ontology.TransitionStmt::Skip,
    ),
  )
  let hid_branch_act = @ontology.bind_action(
    "bump_child_hid",
    tr_hid_bump,
    match_spec=@ontology.MatchSpec::MatchByColEq(
      target_col="id",
      scalar=@ontology.ScalarRef::ParamScalar("cid"),
      extra_filter=None,
    ),
  )

  // 1) Symmetric Secret branch on Child -> Parent._version is observable (vis=0) -> MUST REJECT!
  let r_ver_leak : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_p4c02_1", entities=[p_spec, c_spec], interactions=[
        @ontology.InteractionDecl::new(
          "secret_bump_ver",
          params=[p4s21_param("cid", @ontology.ColumnValueType::Text)],
          actions=[secret_sym_act],
        ),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_ver_leak is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 2) Child & Parent both hide `_version` (vis=1), BUT Parent has public OutboxDecl(trigger_on_enter_only=false) -> MUST REJECT!
  let parent_ob = @ontology.OutboxDecl::new(
    name="ob_parent_upd",
    topic="parent.updated",
    source_entity="p4c02_parent",
    trigger_state=Some("open"),
    trigger_on_enter_only=false,
    payload_cols=[@ontology.project_field(p_st)],
  )
  let r_ob_leak : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_p4c02_2",
        entities=[p_spec, c_spec],
        policies=[hide_child_cols, hide_parent_ver],
        interactions=[
          @ontology.InteractionDecl::new(
            "hid_bump_ob",
            params=[p4s21_param("cid", @ontology.ColumnValueType::Text)],
            actions=[hid_branch_act],
          ),
        ],
        outboxes=[parent_ob],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_ob_leak is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 3) Symmetric Secret branch + OutcomeSpec::UpdatedVersion("p4c02_parent") (Parent._version visible) -> MUST REJECT!
  let r_out_leak : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_p4c02_3", entities=[p_spec, c_spec], interactions=[
        @ontology.InteractionDecl::new(
          "secret_bump_outcome",
          params=[p4s21_param("cid", @ontology.ColumnValueType::Text)],
          actions=[secret_sym_act],
          outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="p4c02_parent"),
        ),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_out_leak is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 4) Hidden-flag-conditioned Delete on Child (Child is restricted via OnlyBy -> vis=1 existence)
  //    flowing into Parent.hid_cnt where Parent._version is visible -> MUST REJECT!
  let restrict_child_onlyby = @ontology.PolicySpec::new(
    name="pol_child_ob",
    entity="p4c02_child",
    mode=@ontology.PolicyMode::OnlyBy(col="parent_id"),
    shows_cols=["id", "parent_id"],
    predicate=@ontology.PolicyExpr::AllowAll,
  )
  let tr_hid_del = auth_c.export_transition(
    "tr_hid_del",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::TargetCol(entity="p4c02_child", col="h_flag"),
      then_branch=@ontology.delete_stmt(auth_c),
      else_branch=@ontology.TransitionStmt::Skip,
    ),
  )
  let hid_del_act = @ontology.bind_action(
    "del_child_hid",
    tr_hid_del,
    match_spec=@ontology.MatchSpec::MatchByColEq(
      target_col="id",
      scalar=@ontology.ScalarRef::ParamScalar("cid"),
      extra_filter=None,
    ),
  )
  let r_del_leak : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_p4c02_4",
        entities=[p_spec, c_spec],
        policies=[restrict_child_onlyby, hide_parent_ver],
        interactions=[
          @ontology.InteractionDecl::new(
            "hid_del_ob",
            params=[p4s21_param("cid", @ontology.ColumnValueType::Text)],
            actions=[hid_del_act],
          ),
        ],
        outboxes=[parent_ob],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_del_leak is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 5) Hidden-flag-conditioned Child write flowing into KeyedProjection host (public existence) -> MUST REJECT!
  let (auth_kp, _ent_kp, (_kp_pid, kp_hid_sum)) = @ontology.define_entity(
    P4C02KpHost::Witness,
    "p4c02_kp",
    fn(m) {
      let pid = m.fact_string("parent_id")
      let hs = m.derived_int("kp_hid_sum")
      (pid, hs)
    },
  )
  let kp_spec = auth_kp.build_spec(derived=[
    auth_kp.define_derived(
      kp_hid_sum,
      @ontology.DerivedDef::keyed_projection(
        source_entity="p4c02_child",
        key_cols=["parent_id"],
        value_expr=@ontology.Expr::TargetCol(entity="p4c02_child", col="h_amt"),
        reducer=Some(
          @ontology.ProjectionReducer::Sum(
            @ontology.Expr::TargetCol(entity="p4c02_child", col="h_amt"),
          ),
        ),
      ),
    ),
  ])
  let hide_kp_cols = @ontology.PolicySpec::new(
    name="pol_hide_kp_cols",
    entity="p4c02_kp",
    shows_cols=["id", "parent_id"],
    predicate=@ontology.PolicyExpr::AllowAll,
  )
  let r_kp_leak : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_p4c02_5",
        entities=[p_spec, c_spec, kp_spec],
        policies=[hide_child_cols, hide_parent_ver, hide_kp_cols],
        interactions=[
          @ontology.InteractionDecl::new(
            "hid_bump_kp",
            params=[p4s21_param("cid", @ontology.ColumnValueType::Text)],
            actions=[hid_branch_act],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_kp_leak is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 5b) Confidential `Patch([])` on `MatchBorn(Child)` flowing via `closure_map[(Child, "id")]` into `Parent.hid_cnt` -> MUST REJECT!
  let b_empty_cond = auth_c.export_birth(
    "b_empty_cond",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::EntityCol(
        entity="p4c02_parent",
        row_id_expr=@ontology.Expr::Param("pid"),
        col="hid_sum",
      ),
      then_branch=@ontology.patch_stmt([]),
      else_branch=@ontology.TransitionStmt::Skip,
    ),
  )
  let act_empty_born = @ontology.bind_birth_action(
    "act_empty_born",
    b_empty_cond,
    id_expr=@ontology.Expr::Param("cid"),
  )
  let r_empty_born_leak : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_p4c02_5b",
        entities=[p_spec, c_spec],
        policies=[restrict_child_onlyby, hide_parent_ver],
        interactions=[
          @ontology.InteractionDecl::new(
            "hid_empty_born_ob",
            params=[
              p4s21_param("cid", @ontology.ColumnValueType::Text),
              p4s21_param("pid", @ontology.ColumnValueType::Text),
            ],
            actions=[act_empty_born],
          ),
        ],
        outboxes=[parent_ob],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_empty_born_leak
    is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 6) Positive control: Child & Parent both hide `_version` (vis=1), no public Outbox/UpdatedVersion -> compiles cleanly!
  let _ = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_p4c02_6",
      entities=[p_spec, c_spec],
      policies=[hide_child_cols, hide_parent_ver],
      interactions=[
        @ontology.InteractionDecl::new(
          "hid_bump_ok",
          params=[p4s21_param("cid", @ontology.ColumnValueType::Text)],
          actions=[hid_branch_act],
        ),
      ],
    ),
  ])

  // 7) Positive control: unconditional patch with public Params (bottom label) compiles even with public Parent._version & Outbox
  let tr_pub_bump = auth_c.export_transition(
    "tr_pub_bump",
    body=@ontology.patch_stmt([
      @ontology.patch_add(auth_c, c_samt, @ontology.Expr::Param("delta")),
    ]),
  )
  let pub_bump_act = @ontology.bind_action(
    "pub_bump_child",
    tr_pub_bump,
    match_spec=@ontology.MatchSpec::MatchByColEq(
      target_col="id",
      scalar=@ontology.ScalarRef::ParamScalar("cid"),
      extra_filter=None,
    ),
  )
  let _ = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_p4c02_7",
      entities=[p_spec, c_spec],
      interactions=[
        @ontology.InteractionDecl::new(
          "pub_bump_ok",
          params=[
            p4s21_param("cid", @ontology.ColumnValueType::Text),
            p4s21_param("delta", @ontology.ColumnValueType::Int64),
          ],
          actions=[pub_bump_act],
          outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="p4c02_parent"),
        ),
      ],
      outboxes=[parent_ob],
    ),
  ])
}

///|
test "phase4_r3_c03_plan: PartialUnique.where_expr rejects Personal columns with InvalidPersonalSubjectPath while keeping SecretPersonal as SecretColumnProjectionForbidden" {
  let (auth_u, ent_u, _u_em) = @ontology.define_entity(
    P4C03User::Witness,
    "p4c03_user",
    fn(m) {
      m.registered_personal_string("email", subject_entity="p4c03_user", subject_path=[
        "id",
      ])
    },
  )
  let (auth_i, _ent_i, (_i_u, _i_code, _i_arch, _i_del_at, _i_secp, _i_active)) = @ontology.define_entity(
    P4C03Item::Witness,
    "p4c03_item",
    fn(m) {
      let uid = m.fact_ref(ent_u, "user_id")
      let code = m.fact_string("code")
      let arch = m.registered_personal_bool(
        "is_archived",
        subject_entity="p4c03_user",
        subject_path=["user_id"],
      )
      let del_at = m.registered_personal_timestamp(
        "deleted_at",
        subject_entity="p4c03_user",
        subject_path=["user_id"],
        nullable=true,
      )
      let secp = m.registered_secret_personal_string(
        "sec_tag",
        subject_entity="p4c03_user",
        subject_path=["user_id"],
      )
      let active = m.registered_bool("is_active")
      (uid, code, arch, del_at, secp, active)
    },
  )

  // 1) PartialUnique.where_expr referencing Personal Bool (`is_archived == false`) -> InvalidPersonalSubjectPath
  let r_p_bool : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_p4c03_1", entities=[
        auth_u.build_spec(),
        auth_i.build_spec(uniques=[
          @ontology.UniqueConstraint::PartialUnique(
            name="uq_p4c03_arch",
            cols=ReadOnlyArray::from_array(["code"]),
            where_expr=@ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::TargetCol(entity="p4c03_item", col="is_archived"),
              @ontology.Expr::LitBool(false),
            ),
          ),
        ]),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(r_p_bool is Err(@plan.PlanError::InvalidPersonalSubjectPath(..)))

  // 2) PartialUnique.where_expr referencing nullable Personal Timestamp (`IsNull(deleted_at)`) -> InvalidPersonalSubjectPath
  let r_p_ts : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_p4c03_2", entities=[
        auth_u.build_spec(),
        auth_i.build_spec(uniques=[
          @ontology.UniqueConstraint::PartialUnique(
            name="uq_p4c03_delat",
            cols=ReadOnlyArray::from_array(["code"]),
            where_expr=@ontology.Expr::Unary(
              @ontology.UnaryOp::IsNull,
              @ontology.Expr::TargetCol(entity="p4c03_item", col="deleted_at"),
            ),
          ),
        ]),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(r_p_ts is Err(@plan.PlanError::InvalidPersonalSubjectPath(..)))

  // 3) PartialUnique.where_expr referencing SecretPersonal STILL raises SecretColumnProjectionForbidden
  let r_secp : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_p4c03_3", entities=[
        auth_u.build_spec(),
        auth_i.build_spec(uniques=[
          @ontology.UniqueConstraint::PartialUnique(
            name="uq_p4c03_secp",
            cols=ReadOnlyArray::from_array(["code"]),
            where_expr=@ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::TargetCol(entity="p4c03_item", col="sec_tag"),
              @ontology.Expr::LitString("live"),
            ),
          ),
        ]),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(
    r_secp is Err(@plan.PlanError::SecretColumnProjectionForbidden(..)),
  )

  // 4) Positive control: PartialUnique.where_expr referencing Public column on Personal entity compiles cleanly
  let _ = @plan.compile_modules([
    @ontology.SchemaModule::new("m_p4c03_4", entities=[
      auth_u.build_spec(),
      auth_i.build_spec(uniques=[
        @ontology.UniqueConstraint::PartialUnique(
          name="uq_p4c03_pub",
          cols=ReadOnlyArray::from_array(["code"]),
          where_expr=@ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.Expr::TargetCol(entity="p4c03_item", col="is_active"),
            @ontology.Expr::LitBool(true),
          ),
        ),
      ]),
    ]),
  ])
}

///|
test "phase4_r3_c05_plan: multi-path same-entity NeqCols Bool bipartite self-trade compiles and odd cycle / dual-ext rejects" {
  let (auth_u, ent_u, _u_em) = @ontology.define_entity(
    P4C05User::Witness,
    "p4c05_u",
    fn(m) {
      m.registered_personal_string("email", subject_entity="p4c05_u", subject_path=[
        "id",
      ])
    },
  )
  let (auth_d, _ent_d, (_b, _s, _a, _bf, _sf, _af, _ext1, _ext2)) = @ontology.define_entity(
    P4C05Deal::Witness,
    "p4c05_deal",
    fn(m) {
      let b = m.fact_ref(ent_u, "buyer_id")
      let s = m.fact_ref(ent_u, "seller_id")
      let a = m.fact_ref(ent_u, "arbiter_id")
      let bf = m.registered_personal_bool(
        "buyer_flag",
        subject_entity="p4c05_u",
        subject_path=["buyer_id"],
        nullable=false,
      )
      let sf = m.registered_personal_bool(
        "seller_flag",
        subject_entity="p4c05_u",
        subject_path=["seller_id"],
        nullable=false,
      )
      let af = m.registered_personal_bool(
        "arbiter_flag",
        subject_entity="p4c05_u",
        subject_path=["arbiter_id"],
        nullable=false,
      )
      let ext1 = m.registered_bool("ext1", nullable=false)
      let ext2 = m.registered_bool("ext2", nullable=false)
      (b, s, a, bf, sf, af, ext1, ext2)
    },
  )

  // 1) Valid 2-path bipartite self-trade `buyer_flag <> seller_flag` compiles cleanly
  let _ = @plan.compile_modules([
    @ontology.SchemaModule::new("m_p4c05_ok", entities=[
      auth_u.build_spec(),
      auth_d.build_spec(checks=[
        @ontology.CheckConstraint::NeqCols(
          name="chk_bs",
          col_a="buyer_flag",
          col_b="seller_flag",
        ),
      ]),
    ]),
  ])

  // 2) Cross-path triangle odd cycle (`buyer_flag <> seller_flag <> arbiter_flag <> buyer_flag`) -> rejected!
  let r_tri : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_p4c05_tri", entities=[
        auth_u.build_spec(),
        auth_d.build_spec(checks=[
          @ontology.CheckConstraint::NeqCols(
            name="chk_bs",
            col_a="buyer_flag",
            col_b="seller_flag",
          ),
          @ontology.CheckConstraint::NeqCols(
            name="chk_sa",
            col_a="seller_flag",
            col_b="arbiter_flag",
          ),
          @ontology.CheckConstraint::NeqCols(
            name="chk_ab",
            col_a="arbiter_flag",
            col_b="buyer_flag",
          ),
        ]),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(r_tri is Err(@plan.PlanError::InvalidPersonalSubjectPath(..)))

  // 3) Cross-path component touching 2 external non-erased Bool columns -> rejected!
  let r_ext : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new("m_p4c05_ext", entities=[
        auth_u.build_spec(),
        auth_d.build_spec(checks=[
          @ontology.CheckConstraint::NeqCols(
            name="chk_bs",
            col_a="buyer_flag",
            col_b="seller_flag",
          ),
          @ontology.CheckConstraint::NeqCols(
            name="chk_be1",
            col_a="buyer_flag",
            col_b="ext1",
          ),
          @ontology.CheckConstraint::NeqCols(
            name="chk_se2",
            col_a="seller_flag",
            col_b="ext2",
          ),
        ]),
      ]),
    ]),
  ) catch {
    err => Err(err)
  }
  assert_true(r_ext is Err(@plan.PlanError::InvalidPersonalSubjectPath(..)))
}
