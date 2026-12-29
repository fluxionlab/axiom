///|
/// Phase 3 M-04 / S4.1 compile-time positive & negative tests for `F-03` and `F-04`:
/// - `F-03` (`D-07.1`): `ColumnValueType::{TextArray, IntArray}` param-only validation
///   (rejected on physical entity columns), `Expr::{InParam, NotInParam, StartsWith}`
///   type & scope checks across queries, interactions, policies, derived columns,
///   gates, and `PartialUnique`.
/// - `F-04` (`D-07.2`): `FieldSensitivity::SecretPersonal(subject_entity, subject_path)`
///   exhaustive validation across queries, `PartialUnique.where_expr`, `OutboxDecl`,
///   `ExternalProcessDecl`, `OutcomeSpec`, Graph 1 `O1`, write-side `privacy_flow`
///   product lattice `ConfLabel(vis_level=2, owners={SameRowOwner})`, B-Tree index
///   synthesis, `SubjectErasurePlan`, and `ColumnDecl.is_blob_ref` constraints.

///|
priv enum F03Item {
  Witness
}

///|
priv enum F04User {
  Witness
}

///|
priv enum F04Cred {
  Witness
}

///|
priv enum F04Deal {
  Witness
}

///|
priv enum F04Host {
  Witness
}

///|
fn f03_param(
  name : String,
  value_type : @ontology.ColumnValueType,
  required~ : Bool = true,
) -> @ontology.ParamDecl {
  { name, value_type, required, }
}

///|
fn f03_try_compile_err(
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
test "phase3_f03: InParam, NotInParam, and StartsWith compile cleanly in queries, interactions, and derived cols" {
  let (auth_i, _, (i_code, i_score, i_tag, i_is_pref)) = @ontology.define_entity(
    F03Item::Witness,
    "f03_item",
    fn(m) {
      let cd = m.registered_string("code", nullable=true)
      let sc = m.registered_int("score", nullable=true)
      let tg = m.registered_string("tag", nullable=true)
      let pf = m.derived_bool("is_pref", nullable=true)
      (cd, sc, tg, pf)
    },
  )
  let spec_i = auth_i.build_spec(
    derived=[
      auth_i.define_derived(
        i_is_pref,
        @ontology.DerivedDef::SameRowScalar(
          expr=@ontology.Expr::StartsWith(
            expr=@ontology.field_expr(i_code),
            prefix=@ontology.Expr::LitString("pre_"),
          ),
        ),
      ),
    ],
    uniques=[
      @ontology.UniqueConstraint::partial_unique(
        name="uq_f03_pref_code",
        cols=["code"],
        where_expr=@ontology.Expr::StartsWith(
          expr=@ontology.field_expr(i_code),
          prefix=@ontology.Expr::LitString("vip_"),
        ),
      ),
    ],
  )
  let tr_upd = auth_i.export_transition(
    "mark_tag",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::And,
        @ontology.Expr::InParam(
          expr=@ontology.field_expr(i_code),
          param="codes",
        ),
        @ontology.Expr::Binary(
          @ontology.BinaryOp::And,
          @ontology.Expr::NotInParam(
            expr=@ontology.field_expr(i_score),
            param="excluded_scores",
          ),
          @ontology.Expr::StartsWith(
            expr=@ontology.field_expr(i_code),
            prefix=@ontology.Expr::Param("pfx"),
          ),
        ),
      ),
      then_branch=@ontology.patch_stmt([
        @ontology.patch_set(auth_i, i_tag, @ontology.Expr::LitString("matched")),
      ]),
      else_branch=@ontology.TransitionStmt::Skip,
    ),
  )
  let inter_upd = @ontology.InteractionDecl::new(
    "upd_item",
    params=[
      f03_param("id", @ontology.ColumnValueType::Text),
      f03_param("codes", @ontology.ColumnValueType::TextArray),
      f03_param("excluded_scores", @ontology.ColumnValueType::IntArray),
      f03_param("pfx", @ontology.ColumnValueType::Text),
      f03_param("allowed_callers", @ontology.ColumnValueType::TextArray),
    ],
    caller_guards=[
      (
        "FORBIDDEN_CALLER",
        @ontology.PolicyExpr::Predicate(
          @ontology.Expr::InParam(
            expr=@ontology.Expr::CallerId,
            param="allowed_callers",
          ),
        ),
      ),
    ],
    actions=[
      @ontology.bind_action(
        "act_upd",
        tr_upd,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="id",
          scalar=@ontology.ScalarRef::ParamScalar("id"),
          extra_filter=None,
        ),
        binding_ordinal=0,
      ),
    ],
  )
  let q_list = @ontology.QuerySpec::new(
    name="list_items",
    entity="f03_item",
    projections=[
      @ontology.project_field(i_code),
      @ontology.project_field(i_score),
      @ontology.project_field(i_is_pref),
    ],
    filter=Some(
      @ontology.query_where(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::And,
          @ontology.Expr::InParam(
            expr=@ontology.field_expr(i_code),
            param="codes",
          ),
          @ontology.Expr::Binary(
            @ontology.BinaryOp::And,
            @ontology.Expr::NotInParam(
              expr=@ontology.field_expr(i_score),
              param="ban_scores",
            ),
            @ontology.Expr::StartsWith(
              expr=@ontology.field_expr(i_code),
              prefix=@ontology.Expr::Param("pfx"),
            ),
          ),
        ),
      ),
    ),
    params=[
      f03_param("codes", @ontology.ColumnValueType::TextArray),
      f03_param("ban_scores", @ontology.ColumnValueType::IntArray),
      f03_param("pfx", @ontology.ColumnValueType::Text),
    ],
  )
  let m : @ontology.SchemaModule = {
    name: "f03_ok",
    entities: ReadOnlyArray::from_array([spec_i]),
    cascade_rules: ReadOnlyArray::from_array([]),
    interactions: ReadOnlyArray::from_array([inter_upd]),
    policies: ReadOnlyArray::from_array([]),
    queries: ReadOnlyArray::from_array([q_list]),
    outboxes: ReadOnlyArray::from_array([]),
    timers: ReadOnlyArray::from_array([]),
    external_processes: ReadOnlyArray::from_array([]),
  }
  let compiled = @plan.compile_modules([m])
  assert_true(compiled.query_spec("list_items") is Some(_))
}

///|
test "phase3_f03: compile-time rejections for InParam/NotInParam/StartsWith type mismatches, bare array Param, and OnlyToExclude probe" {
  let (auth_i, _, (i_code, i_score)) = @ontology.define_entity(
    F03Item::Witness,
    "f03_neg",
    fn(m) { (m.registered_string("code"), m.registered_int("score")) },
  )
  let spec_i = auth_i.build_spec()

  // 1) Undeclared param in InParam -> InvalidQuerySpec
  let q_undec = @ontology.QuerySpec::new(
    name="q_undec",
    entity="f03_neg",
    projections=[@ontology.project_field(i_code)],
    filter=Some(
      @ontology.query_where(
        @ontology.Expr::InParam(
          expr=@ontology.field_expr(i_code),
          param="missing_arr",
        ),
      ),
    ),
  )
  let err1 = f03_try_compile_err([
    {
      name: "m1",
      entities: ReadOnlyArray::from_array([spec_i]),
      cascade_rules: ReadOnlyArray::from_array([]),
      interactions: ReadOnlyArray::from_array([]),
      policies: ReadOnlyArray::from_array([]),
      queries: ReadOnlyArray::from_array([q_undec]),
      outboxes: ReadOnlyArray::from_array([]),
      timers: ReadOnlyArray::from_array([]),
      external_processes: ReadOnlyArray::from_array([]),
    },
  ])
  assert_true(err1 is Some(@plan.PlanError::InvalidQuerySpec(..)))

  // 2) Scalar param (Text) used in InParam -> InvalidQuerySpec
  let q_scalar = @ontology.QuerySpec::new(
    name="q_scalar",
    entity="f03_neg",
    projections=[@ontology.project_field(i_code)],
    filter=Some(
      @ontology.query_where(
        @ontology.Expr::InParam(
          expr=@ontology.field_expr(i_code),
          param="not_an_arr",
        ),
      ),
    ),
    params=[f03_param("not_an_arr", @ontology.ColumnValueType::Text)],
  )
  let err2 = f03_try_compile_err([
    {
      name: "m2",
      entities: ReadOnlyArray::from_array([spec_i]),
      cascade_rules: ReadOnlyArray::from_array([]),
      interactions: ReadOnlyArray::from_array([]),
      policies: ReadOnlyArray::from_array([]),
      queries: ReadOnlyArray::from_array([q_scalar]),
      outboxes: ReadOnlyArray::from_array([]),
      timers: ReadOnlyArray::from_array([]),
      external_processes: ReadOnlyArray::from_array([]),
    },
  ])
  assert_true(err2 is Some(@plan.PlanError::InvalidQuerySpec(..)))

  // 3) Scalar Int64 col with TextArray param -> InvalidQuerySpec
  let q_mismatch = @ontology.QuerySpec::new(
    name="q_mismatch",
    entity="f03_neg",
    projections=[@ontology.project_field(i_code)],
    filter=Some(
      @ontology.query_where(
        @ontology.Expr::NotInParam(
          expr=@ontology.field_expr(i_score),
          param="txt_arr",
        ),
      ),
    ),
    params=[f03_param("txt_arr", @ontology.ColumnValueType::TextArray)],
  )
  let err3 = f03_try_compile_err([
    {
      name: "m3",
      entities: ReadOnlyArray::from_array([spec_i]),
      cascade_rules: ReadOnlyArray::from_array([]),
      interactions: ReadOnlyArray::from_array([]),
      policies: ReadOnlyArray::from_array([]),
      queries: ReadOnlyArray::from_array([q_mismatch]),
      outboxes: ReadOnlyArray::from_array([]),
      timers: ReadOnlyArray::from_array([]),
      external_processes: ReadOnlyArray::from_array([]),
    },
  ])
  assert_true(err3 is Some(@plan.PlanError::InvalidQuerySpec(..)))

  // 4) Bare Expr::Param referencing TextArray -> InvalidQuerySpec
  let q_bare = @ontology.QuerySpec::new(
    name="q_bare",
    entity="f03_neg",
    projections=[@ontology.project_field(i_code)],
    filter=Some(
      @ontology.query_where(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(i_code),
          @ontology.Expr::Param("txt_arr"),
        ),
      ),
    ),
    params=[f03_param("txt_arr", @ontology.ColumnValueType::TextArray)],
  )
  let err4 = f03_try_compile_err([
    {
      name: "m4",
      entities: ReadOnlyArray::from_array([spec_i]),
      cascade_rules: ReadOnlyArray::from_array([]),
      interactions: ReadOnlyArray::from_array([]),
      policies: ReadOnlyArray::from_array([]),
      queries: ReadOnlyArray::from_array([q_bare]),
      outboxes: ReadOnlyArray::from_array([]),
      timers: ReadOnlyArray::from_array([]),
      external_processes: ReadOnlyArray::from_array([]),
    },
  ])
  assert_true(err4 is Some(@plan.PlanError::InvalidQuerySpec(..)))

  // 5) StartsWith on Int64 col -> InvalidQuerySpec
  let q_sw_int = @ontology.QuerySpec::new(
    name="q_sw_int",
    entity="f03_neg",
    projections=[@ontology.project_field(i_code)],
    filter=Some(
      @ontology.query_where(
        @ontology.Expr::StartsWith(
          expr=@ontology.field_expr(i_score),
          prefix=@ontology.Expr::LitString("1"),
        ),
      ),
    ),
  )
  let err5 = f03_try_compile_err([
    {
      name: "m5",
      entities: ReadOnlyArray::from_array([spec_i]),
      cascade_rules: ReadOnlyArray::from_array([]),
      interactions: ReadOnlyArray::from_array([]),
      policies: ReadOnlyArray::from_array([]),
      queries: ReadOnlyArray::from_array([q_sw_int]),
      outboxes: ReadOnlyArray::from_array([]),
      timers: ReadOnlyArray::from_array([]),
      external_processes: ReadOnlyArray::from_array([]),
    },
  ])
  assert_true(err5 is Some(@plan.PlanError::InvalidQuerySpec(..)))

  // 6) OnlyToExclude policy using InParam -> OnlyToExcludeParamProbeForbidden (Q7)
  let pol_allow = @ontology.PolicySpec::new(
    name="allow_all",
    entity="f03_neg",
    mode=@ontology.PolicyMode::Allow,
    predicate=@ontology.PolicyExpr::AllowAll,
  )
  let pol_excl = @ontology.PolicySpec::new(
    name="excl_probe",
    entity="f03_neg",
    mode=@ontology.PolicyMode::OnlyToExclude,
    predicate=@ontology.PolicyExpr::Predicate(
      @ontology.Expr::InParam(
        expr=@ontology.field_expr(i_code),
        param="secret_ids",
      ),
    ),
  )
  let err6 = f03_try_compile_err([
    {
      name: "m6",
      entities: ReadOnlyArray::from_array([spec_i]),
      cascade_rules: ReadOnlyArray::from_array([]),
      interactions: ReadOnlyArray::from_array([]),
      policies: ReadOnlyArray::from_array([pol_allow, pol_excl]),
      queries: ReadOnlyArray::from_array([]),
      outboxes: ReadOnlyArray::from_array([]),
      timers: ReadOnlyArray::from_array([]),
      external_processes: ReadOnlyArray::from_array([]),
    },
  ])
  assert_true(
    err6 is Some(@plan.PlanError::OnlyToExcludeParamProbeForbidden(..)),
  )

  // 7) InParam in PartialUnique.where_expr -> InvalidCauseTrigger
  let spec_bad_pu_in = auth_i.build_spec(uniques=[
    @ontology.UniqueConstraint::partial_unique(
      name="uq_in_bad",
      cols=["code"],
      where_expr=@ontology.Expr::InParam(
        expr=@ontology.field_expr(i_code),
        param="codes",
      ),
    ),
  ])
  let err7 = f03_try_compile_err([
    {
      name: "m7",
      entities: ReadOnlyArray::from_array([spec_bad_pu_in]),
      cascade_rules: ReadOnlyArray::from_array([]),
      interactions: ReadOnlyArray::from_array([]),
      policies: ReadOnlyArray::from_array([]),
      queries: ReadOnlyArray::from_array([]),
      outboxes: ReadOnlyArray::from_array([]),
      timers: ReadOnlyArray::from_array([]),
      external_processes: ReadOnlyArray::from_array([]),
    },
  ])
  assert_true(err7 is Some(@plan.PlanError::InvalidCauseTrigger(..)))

  // 8) InParam in write interaction with scalar-typed param mismatch -> InvalidCauseTrigger
  let tr_bad_in = auth_i.export_transition(
    "bad_in_write",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::InParam(
        expr=@ontology.field_expr(i_score),
        param="codes",
      ),
      then_branch=@ontology.TransitionStmt::Skip,
      else_branch=@ontology.TransitionStmt::Skip,
    ),
  )
  let err8 = f03_try_compile_err([
    {
      name: "m8",
      entities: ReadOnlyArray::from_array([spec_i]),
      cascade_rules: ReadOnlyArray::from_array([]),
      interactions: ReadOnlyArray::from_array([
        @ontology.InteractionDecl::new(
          "i_bad_in",
          params=[
            f03_param("id", @ontology.ColumnValueType::Text),
            f03_param("codes", @ontology.ColumnValueType::TextArray),
          ],
          actions=[
            @ontology.bind_action(
              "a_bad_in",
              tr_bad_in,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
              binding_ordinal=0,
            ),
          ],
        ),
      ]),
      policies: ReadOnlyArray::from_array([]),
      queries: ReadOnlyArray::from_array([]),
      outboxes: ReadOnlyArray::from_array([]),
      timers: ReadOnlyArray::from_array([]),
      external_processes: ReadOnlyArray::from_array([]),
    },
  ])
  assert_true(err8 is Some(@plan.PlanError::InvalidCauseTrigger(..)))
}

///|
test "phase3_f04: SecretPersonal erasure plan, B-Tree index synthesis, blob_ref_cols, and privacy lattice" {
  let (auth_u, ent_u, _) = @ontology.define_entity(
    F04User::Witness,
    "f04_user",
    fn(m) {
      m.registered_personal_string("email", subject_entity="f04_user", subject_path=[
        "id",
      ])
    },
  )
  let (auth_c, _, (_c_u, c_tok, c_tok2, c_cert_blob, c_derived_tok)) = @ontology.define_entity(
    F04Cred::Witness,
    "f04_cred",
    fn(m) {
      let uf = m.fact_string("user_id")
      let t1 = m.registered_secret_personal_string(
        "api_token",
        subject_entity="f04_user",
        subject_path=["user_id"],
        nullable=false,
      )
      let t2 = m.registered_secret_personal_string(
        "backup_token",
        subject_entity="f04_user",
        subject_path=["user_id"],
        nullable=true,
      )
      let blob = m.registered_secret_personal_string(
        "cert_blob",
        subject_entity="f04_user",
        subject_path=["user_id"],
        nullable=true,
        is_blob_ref=true,
      )
      let dtok = m.derived_secret_personal_string(
        "derived_tok",
        subject_entity="f04_user",
        subject_path=["user_id"],
      )
      (uf, t1, t2, blob, dtok)
    },
  )
  let _ = ent_u
  let spec_u = auth_u.build_spec()
  let spec_c = auth_c.build_spec(derived=[
    auth_c.define_derived(
      c_derived_tok,
      @ontology.DerivedDef::SameRowScalar(expr=@ontology.field_expr(c_tok)),
    ),
  ])
  // Same-entity, same-subject, same-path SecretPersonal -> SecretPersonal copy MUST succeed!
  let tr_copy = auth_c.export_transition(
    "copy_tok",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_c, c_tok2, @ontology.field_expr(c_tok)),
    ]),
  )
  let inter_copy = @ontology.InteractionDecl::new(
    "copy_tok_inter",
    params=[f03_param("id", @ontology.ColumnValueType::Text)],
    actions=[
      @ontology.bind_action(
        "act_copy",
        tr_copy,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="id",
          scalar=@ontology.ScalarRef::ParamScalar("id"),
          extra_filter=None,
        ),
        binding_ordinal=0,
      ),
    ],
  )
  let _ = c_cert_blob
  let compiled = @plan.compile_modules([
    {
      name: "f04_ok",
      entities: ReadOnlyArray::from_array([spec_u, spec_c]),
      cascade_rules: ReadOnlyArray::from_array([]),
      interactions: ReadOnlyArray::from_array([inter_copy]),
      policies: ReadOnlyArray::from_array([]),
      queries: ReadOnlyArray::from_array([]),
      outboxes: ReadOnlyArray::from_array([]),
      timers: ReadOnlyArray::from_array([]),
      external_processes: ReadOnlyArray::from_array([]),
    },
  ])
  // Verify SubjectErasurePlan includes SecretPersonal cols AND blob_ref_cols
  let ep = compiled.erasure_plan("f04_user").unwrap()
  let mut found_cred_tgt = false
  for tgt in ep.targets {
    if tgt.entity == "f04_cred" {
      found_cred_tgt = true
      assert_true(tgt.personal_cols.contains("api_token"))
      assert_true(tgt.personal_cols.contains("backup_token"))
      assert_true(tgt.personal_cols.contains("cert_blob"))
      assert_true(tgt.personal_cols.contains("derived_tok"))
      assert_eq(tgt.blob_ref_cols.length(), 1)
      assert_eq(tgt.blob_ref_cols[0], "cert_blob")
    }
  }
  assert_true(found_cred_tgt)
  // Verify B-Tree index synthesized along SecretPersonal subject_path
  let mut has_subj_idx = false
  for idx in compiled.indexes() {
    if idx.entity == "f04_cred" && idx.name == "idx_f04_cred_subj_user_id" {
      has_subj_idx = true
    }
  }
  assert_true(has_subj_idx)
}

///|
test "phase3_f04: SecretPersonal compile-time rejections (PartialUnique, Query, Outbox, Graph 1 O1, cross-path/downgrade flow, invalid is_blob_ref)" {
  let (auth_u, ent_u, _) = @ontology.define_entity(
    F04User::Witness,
    "f04n_user",
    fn(m) { m.fact_string("handle") },
  )
  let spec_u = auth_u.build_spec()

  // 1) PartialUnique.where_expr referencing SecretPersonal -> SecretColumnProjectionForbidden
  let (auth_c1, _, (_, c1_sp, c1_code)) = @ontology.define_entity(
    F04Cred::Witness,
    "f04n_c1",
    fn(m) {
      let uf = m.fact_ref(ent_u, "user_id")
      let sp = m.registered_secret_personal_string(
        "sp_tok",
        subject_entity="f04n_user",
        subject_path=["user_id"],
      )
      let cd = m.fact_string("code")
      (uf, sp, cd)
    },
  )
  let spec_c1_bad_pu = auth_c1.build_spec(uniques=[
    @ontology.UniqueConstraint::partial_unique(
      name="uq_bad_sp",
      cols=["code"],
      where_expr=@ontology.Expr::Unary(
        @ontology.UnaryOp::IsNotNull,
        @ontology.field_expr(c1_sp),
      ),
    ),
  ])
  let err_pu = f03_try_compile_err([
    {
      name: "f04_bad_pu",
      entities: ReadOnlyArray::from_array([spec_u, spec_c1_bad_pu]),
      cascade_rules: ReadOnlyArray::from_array([]),
      interactions: ReadOnlyArray::from_array([]),
      policies: ReadOnlyArray::from_array([]),
      queries: ReadOnlyArray::from_array([]),
      outboxes: ReadOnlyArray::from_array([]),
      timers: ReadOnlyArray::from_array([]),
      external_processes: ReadOnlyArray::from_array([]),
    },
  ])
  assert_true(
    err_pu is Some(@plan.PlanError::SecretColumnProjectionForbidden(..)),
  )

  // 2) QuerySpec filter referencing SecretPersonal -> SecretColumnProjectionForbidden
  let spec_c1_ok = auth_c1.build_spec()
  let q_bad_sp = @ontology.QuerySpec::new(
    name="q_bad_sp",
    entity="f04n_c1",
    projections=[@ontology.project_field(c1_code)],
    filter=Some(
      @ontology.query_where(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(c1_sp),
          @ontology.Expr::LitString("x"),
        ),
      ),
    ),
  )
  let err_q = f03_try_compile_err([
    {
      name: "f04_bad_q",
      entities: ReadOnlyArray::from_array([spec_u, spec_c1_ok]),
      cascade_rules: ReadOnlyArray::from_array([]),
      interactions: ReadOnlyArray::from_array([]),
      policies: ReadOnlyArray::from_array([]),
      queries: ReadOnlyArray::from_array([q_bad_sp]),
      outboxes: ReadOnlyArray::from_array([]),
      timers: ReadOnlyArray::from_array([]),
      external_processes: ReadOnlyArray::from_array([]),
    },
  ])
  assert_true(
    err_q is Some(@plan.PlanError::SecretColumnProjectionForbidden(..)),
  )

  // 3) Outbox dedup_key_cols referencing SecretPersonal -> SecretColumnProjectionForbidden
  let ob_bad = @ontology.OutboxDecl::new(
    name="ob_bad_sp",
    topic="t",
    source_entity="f04n_c1",
    trigger_on_born=true,
    dedup_key_cols=["sp_tok"],
  )
  let err_ob = f03_try_compile_err([
    {
      name: "f04_bad_ob",
      entities: ReadOnlyArray::from_array([spec_u, spec_c1_ok]),
      cascade_rules: ReadOnlyArray::from_array([]),
      interactions: ReadOnlyArray::from_array([]),
      policies: ReadOnlyArray::from_array([]),
      queries: ReadOnlyArray::from_array([]),
      outboxes: ReadOnlyArray::from_array([ob_bad]),
      timers: ReadOnlyArray::from_array([]),
      external_processes: ReadOnlyArray::from_array([]),
    },
  ])
  assert_true(
    err_ob is Some(@plan.PlanError::SecretColumnProjectionForbidden(..)),
  )

  // 4) Write-side product lattice: SecretPersonal(buyer) -> SecretPersonal(seller) (same subject entity, DIFFERENT path) -> REJECTED!
  //    AND SecretPersonal -> Personal (visibility downgrade) -> REJECTED!
  //    AND SecretPersonal -> Secret (owner drop) -> REJECTED!
  let (auth_d, _, (_d_b, _d_s, d_b_sp, d_s_sp, d_b_pers, d_plain_sec)) = @ontology.define_entity(
    F04Deal::Witness,
    "f04n_deal",
    fn(m) {
      let bf = m.fact_ref(ent_u, "buyer_id")
      let sf = m.fact_ref(ent_u, "seller_id")
      let b_sp = m.registered_secret_personal_string(
        "buyer_secret",
        subject_entity="f04n_user",
        subject_path=["buyer_id"],
      )
      let s_sp = m.registered_secret_personal_string(
        "seller_secret",
        subject_entity="f04n_user",
        subject_path=["seller_id"],
      )
      let b_pers = m.registered_personal_string(
        "buyer_note",
        subject_entity="f04n_user",
        subject_path=["buyer_id"],
      )
      let p_sec = m.registered_secret_string("plain_secret", nullable=true)
      (bf, sf, b_sp, s_sp, b_pers, p_sec)
    },
  )
  let spec_d = auth_d.build_spec()
  let match_by_id = @ontology.MatchSpec::MatchByColEq(
    target_col="id",
    scalar=@ontology.ScalarRef::ParamScalar("id"),
    extra_filter=None,
  )

  let tr_cross_path = auth_d.export_transition(
    "copy_cross_path",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_d, d_s_sp, @ontology.field_expr(d_b_sp)),
    ]),
  )
  let err_cross = f03_try_compile_err([
    {
      name: "f04_cross_path",
      entities: ReadOnlyArray::from_array([spec_u, spec_d]),
      cascade_rules: ReadOnlyArray::from_array([]),
      interactions: ReadOnlyArray::from_array([
        @ontology.InteractionDecl::new(
          "i_cross",
          params=[f03_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "a_cross",
              tr_cross_path,
              match_spec=match_by_id,
              binding_ordinal=0,
            ),
          ],
        ),
      ]),
      policies: ReadOnlyArray::from_array([]),
      queries: ReadOnlyArray::from_array([]),
      outboxes: ReadOnlyArray::from_array([]),
      timers: ReadOnlyArray::from_array([]),
      external_processes: ReadOnlyArray::from_array([]),
    },
  ])
  assert_true(
    err_cross is Some(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  let tr_downgrade = auth_d.export_transition(
    "downgrade_sp",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_d, d_b_pers, @ontology.field_expr(d_b_sp)),
    ]),
  )
  let err_down = f03_try_compile_err([
    {
      name: "f04_down",
      entities: ReadOnlyArray::from_array([spec_u, spec_d]),
      cascade_rules: ReadOnlyArray::from_array([]),
      interactions: ReadOnlyArray::from_array([
        @ontology.InteractionDecl::new(
          "i_down",
          params=[f03_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "a_down",
              tr_downgrade,
              match_spec=match_by_id,
              binding_ordinal=0,
            ),
          ],
        ),
      ]),
      policies: ReadOnlyArray::from_array([]),
      queries: ReadOnlyArray::from_array([]),
      outboxes: ReadOnlyArray::from_array([]),
      timers: ReadOnlyArray::from_array([]),
      external_processes: ReadOnlyArray::from_array([]),
    },
  ])
  assert_true(
    err_down is Some(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  let tr_drop_owner = auth_d.export_transition(
    "drop_owner",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_d, d_plain_sec, @ontology.field_expr(d_b_sp)),
    ]),
  )
  let err_drop = f03_try_compile_err([
    {
      name: "f04_drop_owner",
      entities: ReadOnlyArray::from_array([spec_u, spec_d]),
      cascade_rules: ReadOnlyArray::from_array([]),
      interactions: ReadOnlyArray::from_array([
        @ontology.InteractionDecl::new(
          "i_drop",
          params=[f03_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "a_drop",
              tr_drop_owner,
              match_spec=match_by_id,
              binding_ordinal=0,
            ),
          ],
        ),
      ]),
      policies: ReadOnlyArray::from_array([]),
      queries: ReadOnlyArray::from_array([]),
      outboxes: ReadOnlyArray::from_array([]),
      timers: ReadOnlyArray::from_array([]),
      external_processes: ReadOnlyArray::from_array([]),
    },
  ])
  assert_true(
    err_drop is Some(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 5) Graph 1 O1: derived Secret (dropping owner) from SecretPersonal -> DerivedSensitivityLeak
  let (auth_h, _, (_, h_sp, h_bad_der)) = @ontology.define_entity(
    F04Host::Witness,
    "f04n_host",
    fn(m) {
      let uf = m.fact_ref(ent_u, "user_id")
      let sp = m.registered_secret_personal_string(
        "sp",
        subject_entity="f04n_user",
        subject_path=["user_id"],
      )
      let bd = m.derived_secret_string("bad_der")
      (uf, sp, bd)
    },
  )
  let spec_h = auth_h.build_spec(derived=[
    auth_h.define_derived(
      h_bad_der,
      @ontology.DerivedDef::SameRowScalar(expr=@ontology.field_expr(h_sp)),
    ),
  ])
  let err_o1 = f03_try_compile_err([
    {
      name: "f04_bad_o1",
      entities: ReadOnlyArray::from_array([spec_u, spec_h]),
      cascade_rules: ReadOnlyArray::from_array([]),
      interactions: ReadOnlyArray::from_array([]),
      policies: ReadOnlyArray::from_array([]),
      queries: ReadOnlyArray::from_array([]),
      outboxes: ReadOnlyArray::from_array([]),
      timers: ReadOnlyArray::from_array([]),
      external_processes: ReadOnlyArray::from_array([]),
    },
  ])
  assert_true(err_o1 is Some(@plan.PlanError::DerivedSensitivityLeak(..)))

  // 6) is_blob_ref=true on Public Text -> InvalidPersonalSubjectPath
  let (auth_b1, _, _) = @ontology.define_entity(
    F04Host::Witness,
    "f04n_blob_pub",
    fn(m) { m.fact_string("bad_blob", is_blob_ref=true) },
  )
  let err_b1 = f03_try_compile_err([
    {
      name: "f04_b1",
      entities: ReadOnlyArray::from_array([auth_b1.build_spec()]),
      cascade_rules: ReadOnlyArray::from_array([]),
      interactions: ReadOnlyArray::from_array([]),
      policies: ReadOnlyArray::from_array([]),
      queries: ReadOnlyArray::from_array([]),
      outboxes: ReadOnlyArray::from_array([]),
      timers: ReadOnlyArray::from_array([]),
      external_processes: ReadOnlyArray::from_array([]),
    },
  ])
  assert_true(err_b1 is Some(@plan.PlanError::InvalidPersonalSubjectPath(..)))

  // 7) is_blob_ref=true on Secret Text -> InvalidPersonalSubjectPath
  let (auth_b2, _, _) = @ontology.define_entity(
    F04Host::Witness,
    "f04n_blob_sec",
    fn(m) { m.registered_secret_string("bad_blob", is_blob_ref=true) },
  )
  let err_b2 = f03_try_compile_err([
    {
      name: "f04_b2",
      entities: ReadOnlyArray::from_array([auth_b2.build_spec()]),
      cascade_rules: ReadOnlyArray::from_array([]),
      interactions: ReadOnlyArray::from_array([]),
      policies: ReadOnlyArray::from_array([]),
      queries: ReadOnlyArray::from_array([]),
      outboxes: ReadOnlyArray::from_array([]),
      timers: ReadOnlyArray::from_array([]),
      external_processes: ReadOnlyArray::from_array([]),
    },
  ])
  assert_true(err_b2 is Some(@plan.PlanError::InvalidPersonalSubjectPath(..)))

  // 8) is_blob_ref=true on Secret Fact Text -> InvalidPersonalSubjectPath
  // (R3-D-03 removed the compile-rejected `is_blob_ref?` parameter from `*_int` minters;
  // compile.mbt:2094-2110 keeps defensive Text+Personal/SecretPersonal enforcement.)
  let (auth_b3, _, _) = @ontology.define_entity(
    F04Host::Witness,
    "f04n_blob_fact_sec",
    fn(m) {
      let _ = m.fact_ref(ent_u, "user_id")
      m.fact_secret_string("bad_blob_fact_sec", is_blob_ref=true)
    },
  )
  let err_b3 = f03_try_compile_err([
    {
      name: "f04_b3",
      entities: ReadOnlyArray::from_array([spec_u, auth_b3.build_spec()]),
      cascade_rules: ReadOnlyArray::from_array([]),
      interactions: ReadOnlyArray::from_array([]),
      policies: ReadOnlyArray::from_array([]),
      queries: ReadOnlyArray::from_array([]),
      outboxes: ReadOnlyArray::from_array([]),
      timers: ReadOnlyArray::from_array([]),
      external_processes: ReadOnlyArray::from_array([]),
    },
  ])
  assert_true(err_b3 is Some(@plan.PlanError::InvalidPersonalSubjectPath(..)))

  // 9) SecretPersonal explicitly declassified via InteractionDecl.declassified_cols -> ALLOWED
  let inter_decl_ok = @ontology.InteractionDecl::new(
    "i_declass_sp",
    params=[f03_param("id", @ontology.ColumnValueType::Text)],
    declassified_cols=[@ontology.ColRef::new("f04n_deal", "buyer_secret")],
    actions=[
      @ontology.bind_action(
        "a_declass",
        tr_downgrade,
        match_spec=match_by_id,
        binding_ordinal=0,
      ),
    ],
  )
  let err_declass = f03_try_compile_err([
    {
      name: "f04_declass_ok",
      entities: ReadOnlyArray::from_array([spec_u, spec_d]),
      cascade_rules: ReadOnlyArray::from_array([]),
      interactions: ReadOnlyArray::from_array([inter_decl_ok]),
      policies: ReadOnlyArray::from_array([]),
      queries: ReadOnlyArray::from_array([]),
      outboxes: ReadOnlyArray::from_array([]),
      timers: ReadOnlyArray::from_array([]),
      external_processes: ReadOnlyArray::from_array([]),
    },
  ])
  assert_true(err_declass is None)

  // 10) Non-null low-cardinality SecretPersonal Bool inside UniqueCols -> rejected (R2-C-05 + F-04)
  let (auth_b4, _, _) = @ontology.define_entity(
    F04Host::Witness,
    "f04n_sp_bool_uq",
    fn(m) {
      let _ = m.fact_ref(ent_u, "user_id")
      let _ = m.fact_string("tenant")
      m.fact_secret_personal_bool(
        "secret_flag",
        subject_entity="f04n_user",
        subject_path=["user_id"],
        nullable=false,
      )
    },
  )
  let spec_b4 = auth_b4.build_spec(uniques=[
    @ontology.UniqueConstraint::UniqueCols(
      name="uq_sp_bool",
      cols=ReadOnlyArray::from_array(["tenant", "secret_flag"]),
    ),
  ])
  let err_b4 = f03_try_compile_err([
    {
      name: "f04_b4",
      entities: ReadOnlyArray::from_array([spec_u, spec_b4]),
      cascade_rules: ReadOnlyArray::from_array([]),
      interactions: ReadOnlyArray::from_array([]),
      policies: ReadOnlyArray::from_array([]),
      queries: ReadOnlyArray::from_array([]),
      outboxes: ReadOnlyArray::from_array([]),
      timers: ReadOnlyArray::from_array([]),
      external_processes: ReadOnlyArray::from_array([]),
    },
  ])
  assert_true(err_b4 is Some(@plan.PlanError::InvalidPersonalSubjectPath(..)))
}
