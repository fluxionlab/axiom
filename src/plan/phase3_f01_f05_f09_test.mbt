///|
/// Phase 3 M-03 / S3.1 compile-time positive & negative tests for `F-01`, `F-05`, `F-09`:
/// - `F-01` (`D-05.1`): `UniqueConstraint::PartialUnique` validation (`cols` non-empty/unique/exist,
///   `where_expr` pure same-entity non-derived scalar non-Secret, excluded from `immediate_single_unique`
///   & `is_immediate_immutable_superkey`, `R2-C-05`/`C-07` low-cardinality `Personal` rejection).
/// - `F-05` (`D-05.3`): `Expr::RoundDiv` compile-time `0 <= out_scale <= 18` bounds across write
///   expressions, derived `SameRowScalar`, `GateDecl`, and `QuerySpec`.
/// - `F-09` (`D-05.4`): `Expr::JsonObject` key uniqueness, lone UTF-16 surrogate rejection
///   (`@text.has_half_pair`), and subject-aware `privacy_flow` confidentiality lattice enforcement.

///|
priv enum F01User {
  Witness
}

///|
priv enum F01Acc {
  Witness
}

///|
priv enum F01Child {
  Witness
}

///|
priv enum F01KpHost {
  Witness
}

///|
priv enum F05Item {
  Witness
}

///|
priv enum F09User {
  Witness
}

///|
priv enum F09Seller {
  Witness
}

///|
priv enum F09Doc {
  Witness
}

///|
fn f01_param(
  name : String,
  value_type : @ontology.ColumnValueType,
) -> @ontology.ParamDecl {
  { name, value_type, required: true, }
}

///|
fn f01_try_compile_err(
  mods : Array[@ontology.SchemaModule],
) -> @plan.PlanError? {
  try {
    let _ = @plan.compile_modules(mods)
    None
  } catch {
    e => Some(e)
  }
}

///|
test "phase3_f01: valid PartialUnique compiles and is excluded from immediate_single_unique & superkey" {
  let (auth_u, ent_u, _) = @ontology.define_entity(
    F01User::Witness,
    "f01_user",
    fn(m) {
      m.registered_personal_string("name", subject_entity="f01_user", subject_path=[
        "id",
      ])
    },
  )
  let (auth_a, _, (_a_u, _a_email, _a_code, _a_status)) = @ontology.define_entity(
    F01Acc::Witness,
    "f01_acc",
    fn(m) {
      let uf = m.fact_ref(ent_u, "user_id")
      let em = m.registered_personal_string(
        "email",
        subject_entity="f01_user",
        subject_path=["user_id"],
      )
      let cd = m.fact_string("code")
      let st = m.state_col("status", states=["active", "archived"], initial_states=[
        "active",
      ])
      (uf, em, cd, st)
    },
  )
  let spec_u = auth_u.build_spec()
  let spec_a = auth_a.build_spec(uniques=[
    @ontology.UniqueConstraint::partial_unique(
      name="uq_active_code",
      cols=["code"],
      where_expr=@ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::TargetCol(entity="f01_acc", col="status"),
        @ontology.Expr::LitString("active"),
      ),
    ),
    @ontology.UniqueConstraint::partial_unique(
      name="uq_active_email",
      cols=["email"],
      where_expr=@ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::TargetCol(entity="f01_acc", col="status"),
        @ontology.Expr::LitString("active"),
      ),
    ),
  ])
  let mod_ok : @ontology.SchemaModule = {
    name: "f01_ok",
    entities: ReadOnlyArray::from_array([spec_u, spec_a]),
    interactions: ReadOnlyArray::from_array([]),
    cascade_rules: ReadOnlyArray::from_array([]),
    queries: ReadOnlyArray::from_array([]),
    policies: ReadOnlyArray::from_array([]),
    outboxes: ReadOnlyArray::from_array([]),
    timers: ReadOnlyArray::from_array([]),
    external_processes: ReadOnlyArray::from_array([]),
  }
  let compiled = @plan.compile_modules([mod_ok])
  assert_eq(compiled.unique_constraints().length(), 2)
  for uq in compiled.unique_constraints() {
    assert_true(uq.partial_where is Some(_))
    assert_eq(uq.mode, @plan.UniqueMode::DeferredMutable)
  }

  // Verify `PartialUnique` does NOT qualify as FK `parent_ref_col` (`immediate_single_unique` excludes it)
  let (auth_c, _, _c_ref) = @ontology.define_entity(
    F01Child::Witness,
    "f01_child",
    fn(m) { m.fact_string("acc_code") },
  )
  let spec_c = auth_c.build_spec(foreign_keys=[
    {
      name: "fk_child_acc_code",
      child_fk_col: "acc_code",
      target_entity: "f01_acc",
      parent_ref_col: "code",
    },
  ])
  let fk_err = f01_try_compile_err([
    {
      name: "f01_fk_reject",
      entities: ReadOnlyArray::from_array([spec_u, spec_a, spec_c]),
      interactions: ReadOnlyArray::from_array([]),
      cascade_rules: ReadOnlyArray::from_array([]),
      queries: ReadOnlyArray::from_array([]),
      policies: ReadOnlyArray::from_array([]),
      outboxes: ReadOnlyArray::from_array([]),
      timers: ReadOnlyArray::from_array([]),
      external_processes: ReadOnlyArray::from_array([]),
    },
  ])
  assert_true(
    fk_err is Some(@plan.PlanError::MutableUniqueCannotBeFkTarget(..)),
  )

  // Verify `PartialUnique` does NOT qualify as `KeyedProjection` immediate immutable superkey
  let (auth_kp, _, (_kp_code, kp_status)) = @ontology.define_entity(
    F01KpHost::Witness,
    "f01_kp_host",
    fn(m) {
      let kc = m.fact_string("code")
      let ks = m.derived_string("status_copy")
      (kc, ks)
    },
  )
  let spec_kp = auth_kp.build_spec(derived=[
    auth_kp.define_derived(
      kp_status,
      @ontology.DerivedDef::KeyedProjection(
        source_entity="f01_acc",
        key_cols=ReadOnlyArray::from_array(["code"]),
        filter=None,
        value_expr=@ontology.Expr::TargetCol(entity="f01_acc", col="status"),
        reducer=None,
        extra_sources=ReadOnlyArray::from_array([]),
      ),
    ),
  ])
  let kp_err = f01_try_compile_err([
    {
      name: "f01_kp_reject",
      entities: ReadOnlyArray::from_array([spec_u, spec_a, spec_kp]),
      interactions: ReadOnlyArray::from_array([]),
      cascade_rules: ReadOnlyArray::from_array([]),
      queries: ReadOnlyArray::from_array([]),
      policies: ReadOnlyArray::from_array([]),
      outboxes: ReadOnlyArray::from_array([]),
      timers: ReadOnlyArray::from_array([]),
      external_processes: ReadOnlyArray::from_array([]),
    },
  ])
  assert_true(kp_err is Some(@plan.PlanError::KeyedProjectionFdViolation(..)))
}

///|
test "phase3_f01: PartialUnique rejects empty/duplicate/unknown cols, forbidden where_expr ASTs, derived/Secret/non-scalar cols, and low-card Personal" {
  let (auth_u, ent_u, _) = @ontology.define_entity(
    F01User::Witness,
    "f01n_user",
    fn(m) {
      m.registered_personal_string("name", subject_entity="f01n_user", subject_path=[
        "id",
      ])
    },
  )
  let (auth_a, _, (_u, _code, _st, _sec, _meta, _opt, drv_d)) = @ontology.define_entity(
    F01Acc::Witness,
    "f01n_acc",
    fn(m) {
      let uf = m.fact_ref(ent_u, "user_id")
      let cd = m.fact_string("code")
      let st = m.state_col("status", states=["active", "archived"], initial_states=[
        "active",
      ])
      let sc = m.registered_secret_string("api_key")
      let mt = m.registered_json("meta")
      let op = m.registered_personal_bool(
        "opt_in",
        subject_entity="f01n_user",
        subject_path=["user_id"],
        nullable=false,
      )
      let dd = m.derived_string("drv_label")
      (uf, cd, st, sc, mt, op, dd)
    },
  )
  let spec_u = auth_u.build_spec()
  let drv_decl = auth_a.define_derived(
    drv_d,
    @ontology.DerivedDef::SameRowScalar(
      expr=@ontology.Expr::TargetCol(entity="f01n_acc", col="code"),
    ),
  )

  fn try_uq(uq : @ontology.UniqueConstraint) -> @plan.PlanError? {
    let spec_a = auth_a.build_spec(uniques=[uq], derived=[drv_decl])
    f01_try_compile_err([
      {
        name: "f01_neg",
        entities: ReadOnlyArray::from_array([spec_u, spec_a]),
        interactions: ReadOnlyArray::from_array([]),
        cascade_rules: ReadOnlyArray::from_array([]),
        queries: ReadOnlyArray::from_array([]),
        policies: ReadOnlyArray::from_array([]),
        outboxes: ReadOnlyArray::from_array([]),
        timers: ReadOnlyArray::from_array([]),
        external_processes: ReadOnlyArray::from_array([]),
      },
    ])
  }

  let valid_where = @ontology.Expr::Binary(
    @ontology.BinaryOp::Eq,
    @ontology.Expr::TargetCol(entity="f01n_acc", col="status"),
    @ontology.Expr::LitString("active"),
  )

  // Empty cols
  assert_true(
    try_uq(
      @ontology.UniqueConstraint::partial_unique(
        name="uq_empty",
        cols=[],
        where_expr=valid_where,
      ),
    )
    is Some(@plan.PlanError::InvalidCauseTrigger(..)),
  )
  // Duplicate cols
  assert_true(
    try_uq(
      @ontology.UniqueConstraint::partial_unique(
        name="uq_dup",
        cols=["code", "code"],
        where_expr=valid_where,
      ),
    )
    is Some(@plan.PlanError::InvalidCauseTrigger(..)),
  )
  // Unknown col
  assert_true(
    try_uq(
      @ontology.UniqueConstraint::partial_unique(
        name="uq_unk",
        cols=["no_such_col"],
        where_expr=valid_where,
      ),
    )
    is Some(@plan.PlanError::UnknownColumn(..)),
  )
  // Cross-entity TargetCol in where_expr
  assert_true(
    try_uq(
      @ontology.UniqueConstraint::partial_unique(
        name="uq_xent",
        cols=["code"],
        where_expr=@ontology.Expr::Unary(
          @ontology.UnaryOp::IsNotNull,
          @ontology.Expr::TargetCol(entity="f01n_user", col="name"),
        ),
      ),
    )
    is Some(@plan.PlanError::InvalidCauseTrigger(..)),
  )
  // Derived col in where_expr
  assert_true(
    try_uq(
      @ontology.UniqueConstraint::partial_unique(
        name="uq_drv",
        cols=["code"],
        where_expr=@ontology.Expr::Unary(
          @ontology.UnaryOp::IsNotNull,
          @ontology.Expr::TargetCol(entity="f01n_acc", col="drv_label"),
        ),
      ),
    )
    is Some(@plan.PlanError::InvalidCauseTrigger(..)),
  )
  // Secret col in where_expr
  assert_true(
    try_uq(
      @ontology.UniqueConstraint::partial_unique(
        name="uq_sec",
        cols=["code"],
        where_expr=@ontology.Expr::Unary(
          @ontology.UnaryOp::IsNotNull,
          @ontology.Expr::TargetCol(entity="f01n_acc", col="api_key"),
        ),
      ),
    )
    is Some(@plan.PlanError::SecretColumnProjectionForbidden(..)),
  )
  // Non-scalar Json col in where_expr
  assert_true(
    try_uq(
      @ontology.UniqueConstraint::partial_unique(
        name="uq_json_col",
        cols=["code"],
        where_expr=@ontology.Expr::Unary(
          @ontology.UnaryOp::IsNotNull,
          @ontology.Expr::TargetCol(entity="f01n_acc", col="meta"),
        ),
      ),
    )
    is Some(@plan.PlanError::InvalidCauseTrigger(..)),
  )
  // Forbidden AST nodes in where_expr
  let forbidden_wheres : Array[@ontology.Expr] = [
    @ontology.Expr::Unary(
      @ontology.UnaryOp::IsNotNull,
      @ontology.Expr::EntityCol(
        entity="f01n_user",
        row_id_expr=@ontology.Expr::TargetCol(entity="f01n_acc", col="user_id"),
        col="name",
      ),
    ),
    @ontology.Expr::Unary(
      @ontology.UnaryOp::IsNotNull,
      @ontology.Expr::JoinCol(join_alias="j", col="id"),
    ),
    @ontology.Expr::Binary(
      @ontology.BinaryOp::Eq,
      @ontology.Expr::TargetCol(entity="f01n_acc", col="status"),
      @ontology.Expr::Param("p"),
    ),
    @ontology.Expr::Binary(
      @ontology.BinaryOp::Eq,
      @ontology.Expr::TargetCol(entity="f01n_acc", col="status"),
      @ontology.Expr::ArgField("a"),
    ),
    @ontology.Expr::Unary(
      @ontology.UnaryOp::IsNotNull,
      @ontology.Expr::CauseCol(entity="f01n_acc", col="status"),
    ),
    @ontology.Expr::Unary(@ontology.UnaryOp::IsNotNull, @ontology.Expr::CausePk),
    @ontology.Expr::Binary(
      @ontology.BinaryOp::Eq,
      @ontology.Expr::TargetCol(entity="f01n_acc", col="user_id"),
      @ontology.Expr::CallerId,
    ),
    @ontology.Expr::Binary(
      @ontology.BinaryOp::Gt,
      @ontology.Expr::NowMs,
      @ontology.Expr::LitInt(0L),
    ),
    @ontology.Expr::Binary(
      @ontology.BinaryOp::Eq,
      @ontology.Expr::VisibleOr(
        col_expr=@ontology.Expr::TargetCol(entity="f01n_acc", col="status"),
        fallback=@ontology.Expr::LitString("x"),
      ),
      @ontology.Expr::LitString("active"),
    ),
    @ontology.Expr::Binary(
      @ontology.BinaryOp::Gt,
      @ontology.Expr::RoundDiv(
        lhs=@ontology.Expr::LitInt(5L),
        rhs=@ontology.Expr::LitInt(2L),
        rounding=@ontology.RoundingMode::HalfUp,
        out_scale=0,
      ),
      @ontology.Expr::LitInt(1L),
    ),
    @ontology.Expr::Unary(
      @ontology.UnaryOp::IsNotNull,
      @ontology.expr_json_object([]),
    ),
  ]
  for i = 0; i < forbidden_wheres.length(); i = i + 1 {
    assert_true(
      try_uq(
        @ontology.UniqueConstraint::partial_unique(
          name="uq_forb_\{i}",
          cols=["code"],
          where_expr=forbidden_wheres[i],
        ),
      )
      is Some(@plan.PlanError::InvalidCauseTrigger(..)),
    )
  }

  // `R2-C-05` / `C-07`: PartialUnique with non-null low-cardinality Personal Bool rejected
  assert_true(
    try_uq(
      @ontology.UniqueConstraint::partial_unique(
        name="uq_lowcard_personal",
        cols=["code", "opt_in"],
        where_expr=valid_where,
      ),
    )
    is Some(@plan.PlanError::InvalidPersonalSubjectPath(..)),
  )
}

///|
test "phase3_f05: Expr::RoundDiv validates 0 <= out_scale <= 18 across write, derived, gate, and query" {
  let (auth_i, _, (f_a, f_b, f_out, f_drv, f_st)) = @ontology.define_entity(
    F05Item::Witness,
    "f05_item",
    fn(m) {
      let a = m.registered_decimal("a", precision=18, scale=2)
      let b = m.registered_decimal("b", precision=18, scale=2)
      let o = m.registered_decimal("out_val", precision=18, scale=6)
      let d = m.derived_decimal("drv_val", precision=18, scale=2)
      let s = m.state_col("st", states=["init", "done"], initial_states=["init"])
      (a, b, o, d, s)
    },
  )
  let mk_rd = fn(sc : Int32) -> @ontology.Expr {
    @ontology.Expr::RoundDiv(
      lhs=@ontology.Expr::TargetCol(entity="f05_item", col="a"),
      rhs=@ontology.Expr::TargetCol(entity="f05_item", col="b"),
      rounding=@ontology.RoundingMode::HalfEven,
      out_scale=sc,
    )
  }

  // Positive: out_scale = 0, 2, 18 compile across write, derived, gate, and query
  let tr_ok = auth_i.export_transition(
    "calc_ok",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_i, f_out, mk_rd(18)),
      @ontology.patch_state(auth_i, f_st, "done"),
    ]),
    from_states=Some(["init"]),
  )
  let act_ok = @ontology.bind_action(
    "calc_ok",
    tr_ok,
    match_spec=@ontology.MatchSpec::MatchConst(const_pk="i1"),
  )
  let spec_ok = auth_i.build_spec(
    derived=[
      auth_i.define_derived(
        f_drv,
        @ontology.DerivedDef::SameRowScalar(expr=mk_rd(2)),
      ),
    ],
    gates=[
      auth_i.define_gate(
        "g_ok",
        entered_state="done",
        refusal_code="BAD_RATIO",
        predicate=@ontology.Expr::Binary(
          @ontology.BinaryOp::Gte,
          mk_rd(0),
          @ontology.Expr::LitInt(0L),
        ),
      ),
    ],
  )
  let q_ok = @ontology.QuerySpec::new(
    name="q_f05_ok",
    entity="f05_item",
    projections=[@ontology.project_field(f_out)],
    computed_projections=[("q_ratio", mk_rd(2))],
    filter=Some(
      @ontology.query_where(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Gte,
          mk_rd(0),
          @ontology.Expr::LitInt(0L),
        ),
      ),
    ),
  )
  let _ = @plan.compile_modules([
    {
      name: "f05_ok",
      entities: ReadOnlyArray::from_array([spec_ok]),
      interactions: ReadOnlyArray::from_array([
        @ontology.InteractionDecl::new("do_calc", actions=[act_ok]),
      ]),
      cascade_rules: ReadOnlyArray::from_array([]),
      queries: ReadOnlyArray::from_array([q_ok]),
      policies: ReadOnlyArray::from_array([]),
      outboxes: ReadOnlyArray::from_array([]),
      timers: ReadOnlyArray::from_array([]),
      external_processes: ReadOnlyArray::from_array([]),
    },
  ])

  // Negative: out_scale = -1 and 19 rejected in write expr, derived, query, and gate
  for bad_sc in [-1, 19] {
    let tr_bad = auth_i.export_transition(
      "calc_bad",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_i, f_out, mk_rd(bad_sc)),
      ]),
    )
    let act_bad = @ontology.bind_action(
      "calc_bad",
      tr_bad,
      match_spec=@ontology.MatchSpec::MatchConst(const_pk="i1"),
    )
    let r_w = f01_try_compile_err([
      {
        name: "f05_bad_w",
        entities: ReadOnlyArray::from_array([auth_i.build_spec()]),
        interactions: ReadOnlyArray::from_array([
          @ontology.InteractionDecl::new("do_bad_w", actions=[act_bad]),
        ]),
        cascade_rules: ReadOnlyArray::from_array([]),
        queries: ReadOnlyArray::from_array([]),
        policies: ReadOnlyArray::from_array([]),
        outboxes: ReadOnlyArray::from_array([]),
        timers: ReadOnlyArray::from_array([]),
        external_processes: ReadOnlyArray::from_array([]),
      },
    ])
    assert_true(r_w is Some(@plan.PlanError::InvalidCauseTrigger(..)))

    let spec_bad_d = auth_i.build_spec(derived=[
      auth_i.define_derived(
        f_drv,
        @ontology.DerivedDef::SameRowScalar(expr=mk_rd(bad_sc)),
      ),
    ])
    let r_d = f01_try_compile_err([
      {
        name: "f05_bad_d",
        entities: ReadOnlyArray::from_array([spec_bad_d]),
        interactions: ReadOnlyArray::from_array([]),
        cascade_rules: ReadOnlyArray::from_array([]),
        queries: ReadOnlyArray::from_array([]),
        policies: ReadOnlyArray::from_array([]),
        outboxes: ReadOnlyArray::from_array([]),
        timers: ReadOnlyArray::from_array([]),
        external_processes: ReadOnlyArray::from_array([]),
      },
    ])
    assert_true(r_d is Some(@plan.PlanError::SameRowScalarViolation(..)))

    let q_bad = @ontology.QuerySpec::new(
      name="q_f05_bad",
      entity="f05_item",
      projections=[@ontology.project_field(f_out)],
      computed_projections=[("bad", mk_rd(bad_sc))],
    )
    let r_q = f01_try_compile_err([
      {
        name: "f05_bad_q",
        entities: ReadOnlyArray::from_array([auth_i.build_spec()]),
        interactions: ReadOnlyArray::from_array([]),
        cascade_rules: ReadOnlyArray::from_array([]),
        queries: ReadOnlyArray::from_array([q_bad]),
        policies: ReadOnlyArray::from_array([]),
        outboxes: ReadOnlyArray::from_array([]),
        timers: ReadOnlyArray::from_array([]),
        external_processes: ReadOnlyArray::from_array([]),
      },
    ])
    assert_true(r_q is Some(@plan.PlanError::InvalidQuerySpec(..)))

    let spec_bad_g = auth_i.build_spec(gates=[
      auth_i.define_gate(
        "g_bad",
        entered_state="done",
        refusal_code="BAD",
        predicate=@ontology.Expr::Binary(
          @ontology.BinaryOp::Gt,
          mk_rd(bad_sc),
          @ontology.Expr::LitInt(0L),
        ),
      ),
    ])
    let r_g = f01_try_compile_err([
      {
        name: "f05_bad_g",
        entities: ReadOnlyArray::from_array([spec_bad_g]),
        interactions: ReadOnlyArray::from_array([]),
        cascade_rules: ReadOnlyArray::from_array([]),
        queries: ReadOnlyArray::from_array([]),
        policies: ReadOnlyArray::from_array([]),
        outboxes: ReadOnlyArray::from_array([]),
        timers: ReadOnlyArray::from_array([]),
        external_processes: ReadOnlyArray::from_array([]),
      },
    ])
    assert_true(r_g is Some(@plan.PlanError::InvalidCauseTrigger(..)))
  }
  ignore((f_a, f_b))
}

///|
test "phase3_f09: Expr::JsonObject validates unique keys, rejects lone UTF-16 surrogates, and enforces privacy_flow lattice" {
  let (auth_u, ent_u, _) = @ontology.define_entity(
    F09User::Witness,
    "f09_user",
    fn(m) {
      m.registered_personal_string("name", subject_entity="f09_user", subject_path=[
        "id",
      ])
    },
  )
  let (auth_s, ent_s, _) = @ontology.define_entity(
    F09Seller::Witness,
    "f09_seller",
    fn(m) {
      m.registered_personal_string("name", subject_entity="f09_seller", subject_path=[
        "id",
      ])
    },
  )
  let (
    auth_d,
    _,
    (
      _buyer_ref,
      _other_ref,
      _seller_ref,
      _pub_col,
      _hidden_col,
      _sec_col,
      _buyer_pii,
      _other_pii,
      f_pub_snap,
      f_buyer_snap,
      f_other_snap,
      f_seller_snap,
    ),
  ) = @ontology.define_entity(F09Doc::Witness, "f09_doc", fn(m) {
    let br = m.fact_ref(ent_u, "buyer_id")
    let or_ = m.fact_ref(ent_u, "other_user_id")
    let sr = m.fact_ref(ent_s, "seller_id")
    let pc = m.registered_string("pub_title")
    let hc = m.registered_string("internal_note")
    let sc = m.registered_secret_string("secret_token")
    let bp = m.registered_personal_string(
      "buyer_email",
      subject_entity="f09_user",
      subject_path=["buyer_id"],
    )
    let op = m.registered_personal_string(
      "other_email",
      subject_entity="f09_user",
      subject_path=["other_user_id"],
    )
    let ps = m.registered_json("pub_snap")
    let bs = m.registered_personal_json(
      "buyer_snap",
      subject_entity="f09_user",
      subject_path=["buyer_id"],
    )
    let os = m.registered_personal_json(
      "other_snap",
      subject_entity="f09_user",
      subject_path=["other_user_id"],
    )
    let ss = m.registered_personal_json(
      "seller_snap",
      subject_entity="f09_seller",
      subject_path=["seller_id"],
    )
    (br, or_, sr, pc, hc, sc, bp, op, ps, bs, os, ss)
  })
  let spec_u = auth_u.build_spec()
  let spec_s = auth_s.build_spec()
  let spec_d = auth_d.build_spec()
  let pol_d = @ontology.PolicySpec::new(
    name="pol_f09_doc",
    entity="f09_doc",
    predicate=@ontology.PolicyExpr::AllowAll,
    shows_cols=[
      "id", "buyer_id", "other_user_id", "seller_id", "pub_title", "buyer_email",
      "other_email", "pub_snap", "buyer_snap", "other_snap", "seller_snap",
    ],
  )

  fn try_write_patch(
    patch : @ontology.FieldPatch,
    declassified : Array[@ontology.ColRef],
  ) -> @plan.PlanError? {
    let tr = auth_d.export_transition(
      "write_snap",
      body=@ontology.patch_stmt([patch]),
    )
    let act = @ontology.bind_action(
      "write_snap",
      tr,
      match_spec=@ontology.MatchSpec::MatchConst(const_pk="d1"),
    )
    f01_try_compile_err([
      {
        name: "f09_test",
        entities: ReadOnlyArray::from_array([spec_u, spec_s, spec_d]),
        interactions: ReadOnlyArray::from_array([
          @ontology.InteractionDecl::new(
            "do_snap",
            params=[f01_param("reason", @ontology.ColumnValueType::Text)],
            actions=[act],
            declassified_cols=declassified,
          ),
        ]),
        cascade_rules: ReadOnlyArray::from_array([]),
        queries: ReadOnlyArray::from_array([]),
        policies: ReadOnlyArray::from_array([pol_d]),
        outboxes: ReadOnlyArray::from_array([]),
        timers: ReadOnlyArray::from_array([]),
        external_processes: ReadOnlyArray::from_array([]),
      },
    ])
  }

  // Positive 1: Empty & public snapshot compiles
  assert_true(
    try_write_patch(
      @ontology.patch_set(
        auth_d,
        f_pub_snap,
        @ontology.expr_json_object([
          (
            "title",
            @ontology.Expr::TargetCol(entity="f09_doc", col="pub_title"),
          ),
          ("empty", @ontology.expr_json_object([])),
          ("reason", @ontology.Expr::Param("reason")),
        ]),
      ),
      [],
    )
    is None,
  )

  // Positive 2: Same-entity same-subject same-path Personal -> Personal JSON compiles
  assert_true(
    try_write_patch(
      @ontology.patch_set(
        auth_d,
        f_buyer_snap,
        @ontology.expr_json_object([
          (
            "email",
            @ontology.Expr::TargetCol(entity="f09_doc", col="buyer_email"),
          ),
        ]),
      ),
      [],
    )
    is None,
  )

  // Positive 3: Personal -> Public JSON with explicit `declassified_cols` compiles
  assert_true(
    try_write_patch(
      @ontology.patch_set(
        auth_d,
        f_pub_snap,
        @ontology.expr_json_object([
          (
            "email",
            @ontology.Expr::TargetCol(entity="f09_doc", col="buyer_email"),
          ),
        ]),
      ),
      [@ontology.ColRef::new("f09_doc", "buyer_email")],
    )
    is None,
  )

  // Negative 1: Duplicate keys rejected
  assert_true(
    try_write_patch(
      @ontology.patch_set(
        auth_d,
        f_pub_snap,
        @ontology.expr_json_object([
          ("k", @ontology.Expr::LitInt(1L)),
          ("k", @ontology.Expr::LitInt(2L)),
        ]),
      ),
      [],
    )
    is Some(@plan.PlanError::InvalidCauseTrigger(..)),
  )

  // Negative 2: Lone UTF-16 surrogate key rejected (`@text.has_half_pair`)
  let bad_surrogate_key = String::from_array([Int32::unsafe_to_char(0xD800)])
  assert_true(
    try_write_patch(
      @ontology.patch_set(
        auth_d,
        f_pub_snap,
        @ontology.expr_json_object([
          (bad_surrogate_key, @ontology.Expr::LitInt(1L)),
        ]),
      ),
      [],
    )
    is Some(@plan.PlanError::InvalidCauseTrigger(..)),
  )

  // Negative 3: Secret inside JsonObject -> Public JSON rejected
  assert_true(
    try_write_patch(
      @ontology.patch_set(
        auth_d,
        f_pub_snap,
        @ontology.expr_json_object([
          (
            "sec",
            @ontology.Expr::TargetCol(entity="f09_doc", col="secret_token"),
          ),
        ]),
      ),
      [],
    )
    is Some(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // Negative 4: Personal inside JsonObject -> Public JSON without declassification rejected
  assert_true(
    try_write_patch(
      @ontology.patch_set(
        auth_d,
        f_pub_snap,
        @ontology.expr_json_object([
          (
            "email",
            @ontology.Expr::TargetCol(entity="f09_doc", col="buyer_email"),
          ),
        ]),
      ),
      [],
    )
    is Some(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // Negative 5: Same-subject DIFFERENT path (`buyer_id` -> `other_user_id`) rejected
  assert_true(
    try_write_patch(
      @ontology.patch_set(
        auth_d,
        f_other_snap,
        @ontology.expr_json_object([
          (
            "email",
            @ontology.Expr::TargetCol(entity="f09_doc", col="buyer_email"),
          ),
        ]),
      ),
      [],
    )
    is Some(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // Negative 6: Cross-subject (`f09_user` -> `f09_seller`) rejected
  assert_true(
    try_write_patch(
      @ontology.patch_set(
        auth_d,
        f_seller_snap,
        @ontology.expr_json_object([
          (
            "email",
            @ontology.Expr::TargetCol(entity="f09_doc", col="buyer_email"),
          ),
        ]),
      ),
      [],
    )
    is Some(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // Negative 7: `shows_cols`-hidden column inside JsonObject -> visible Public JSON rejected
  assert_true(
    try_write_patch(
      @ontology.patch_set(
        auth_d,
        f_pub_snap,
        @ontology.expr_json_object([
          (
            "note",
            @ontology.Expr::TargetCol(entity="f09_doc", col="internal_note"),
          ),
        ]),
      ),
      [],
    )
    is Some(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // Negative 8: Duplicate / lone surrogate key in QuerySpec computed_projections rejected
  let q_dup = @ontology.QuerySpec::new(
    name="q_f09_dup",
    entity="f09_doc",
    projections=[@ontology.project_field(f_pub_snap)],
    computed_projections=[
      (
        "bad",
        @ontology.expr_json_object([
          ("a", @ontology.Expr::LitInt(1L)),
          ("a", @ontology.Expr::LitInt(2L)),
        ]),
      ),
    ],
  )
  let r_q_dup = f01_try_compile_err([
    {
      name: "f09_q_dup",
      entities: ReadOnlyArray::from_array([spec_u, spec_s, spec_d]),
      interactions: ReadOnlyArray::from_array([]),
      cascade_rules: ReadOnlyArray::from_array([]),
      queries: ReadOnlyArray::from_array([q_dup]),
      policies: ReadOnlyArray::from_array([]),
      outboxes: ReadOnlyArray::from_array([]),
      timers: ReadOnlyArray::from_array([]),
      external_processes: ReadOnlyArray::from_array([]),
    },
  ])
  assert_true(r_q_dup is Some(@plan.PlanError::InvalidQuerySpec(..)))

  let q_half = @ontology.QuerySpec::new(
    name="q_f09_half",
    entity="f09_doc",
    projections=[@ontology.project_field(f_pub_snap)],
    computed_projections=[
      (
        "bad",
        @ontology.expr_json_object([
          (bad_surrogate_key, @ontology.Expr::LitInt(1L)),
        ]),
      ),
    ],
  )
  let r_q_half = f01_try_compile_err([
    {
      name: "f09_q_half",
      entities: ReadOnlyArray::from_array([spec_u, spec_s, spec_d]),
      interactions: ReadOnlyArray::from_array([]),
      cascade_rules: ReadOnlyArray::from_array([]),
      queries: ReadOnlyArray::from_array([q_half]),
      policies: ReadOnlyArray::from_array([]),
      outboxes: ReadOnlyArray::from_array([]),
      timers: ReadOnlyArray::from_array([]),
      external_processes: ReadOnlyArray::from_array([]),
    },
  ])
  assert_true(r_q_half is Some(@plan.PlanError::InvalidQuerySpec(..)))
  ignore((_other_pii, _pub_col, _hidden_col, _sec_col, _buyer_pii))
}
