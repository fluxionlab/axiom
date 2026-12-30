///|
/// Regression tests for GitHub Issue #74 (compile-time validation gaps in `src/plan`):
///   1. Bare `MatchKeyOrBorn` (and non-`KeyOrBornBranch` `Branch` under `MatchKeyOrBorn`)
///      must enforce `initial_states` on `StateRole` writes (while still allowing initial
///      states and guarded `KeyOrBornBranch(on_born=initial, on_existing=non_initial)`).
///   2. Reachable `CascadeRuleDecl` expressions (`body`, `match_spec.extra_filter`,
///      `MatchBorn`/`MatchKeyOrBorn.id_expr`, `order`, `param_expr`) must reject scalar
///      uses of array `ParamDecl`s (`TextArray`/`IntArray`) while allowing valid
///      `InParam`/`NotInParam`.
///   4. Pass 0a must reject user-declared columns colliding with engine-reserved system
///      column names (`"id"`, `"_version"`, `"_erased"`, `"_kp_multiplicity"`) and
///      reserved prefixes (`"_timer_"`, `"_ep_fence_"`, `"_acc_"`).

///|
priv enum I74W1 {
  W
}

///|
priv enum I74W2 {
  W
}

///|
fn i74_param(
  name : String,
  value_type : @ontology.ColumnValueType,
) -> @ontology.ParamDecl {
  { name, value_type, required: true, }
}

///|
fn i74_compile_err(modules : Array[@ontology.SchemaModule]) -> @plan.PlanError? {
  try {
    let _ = @plan.compile_modules(modules)
    None
  } catch {
    e => Some(e)
  }
}

///|
test "issue_74_1: bare MatchKeyOrBorn enforces initial_states while guarded KeyOrBornBranch allows non-initial on_existing" {
  let (auth_t, ent_t, (t_st, t_val)) = @ontology.define_entity(
    I74W1::W,
    "I74Task",
    fn(m) {
      (
        m.state_col("state", states=["open", "active", "closed"], initial_states=[
          "open",
        ]),
        m.registered_int("val"),
      )
    },
  )
  let (auth_c, ent_c, c_tag) = @ontology.define_entity(I74W2::W, "I74Cause", fn(
    m,
  ) {
    m.fact_string("tag")
  })
  let spec_t = auth_t.build_spec()
  let spec_c = auth_c.build_spec()

  // 1a) Bare MatchKeyOrBorn Patch with patch_state("closed") -> MUST be rejected
  let bad_bare_kob = auth_t.export_birth(
    "bad_bare_kob",
    is_key_or_born=true,
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_t, t_st, "closed"),
      @ontology.patch_set(auth_t, t_val, @ontology.Expr::LitInt(1L)),
    ]),
  )
  let mod_bad_bare = @ontology.SchemaModule::new("i74_1a", entities=[spec_t], interactions=[
    @ontology.InteractionDecl::new("act_bad_bare", actions=[
      @ontology.bind_birth_action(
        "a_bad_bare",
        bad_bare_kob,
        id_expr=@ontology.Expr::LitString("t1"),
      ),
    ]),
  ])
  assert_true(
    i74_compile_err([mod_bad_bare])
    is Some(@plan.PlanError::InvalidCauseTrigger(..)),
    msg="bare MatchKeyOrBorn patch_state to non-initial 'closed' must be rejected",
  )

  // 1b) Bare MatchKeyOrBorn Patch with patch_set(LitString("closed")) -> MUST be rejected
  let bad_bare_set = auth_t.export_birth(
    "bad_bare_set",
    is_key_or_born=true,
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_t, t_st, @ontology.Expr::LitString("closed")),
    ]),
  )
  let mod_bad_set = @ontology.SchemaModule::new("i74_1b", entities=[spec_t], interactions=[
    @ontology.InteractionDecl::new("act_bad_set", actions=[
      @ontology.bind_birth_action(
        "a_bad_set",
        bad_bare_set,
        id_expr=@ontology.Expr::LitString("t1"),
      ),
    ]),
  ])
  assert_true(
    i74_compile_err([mod_bad_set])
    is Some(@plan.PlanError::InvalidCauseTrigger(..)),
    msg="bare MatchKeyOrBorn patch_set LitString('closed') must be rejected",
  )

  // 1c) Regular Branch (NOT KeyOrBornBranch) under MatchKeyOrBorn writing non-initial state -> MUST be rejected
  let bad_branch_kob = auth_t.export_birth(
    "bad_branch_kob",
    is_key_or_born=true,
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::LitBool(true),
      then_branch=@ontology.patch_stmt([
        @ontology.patch_state(auth_t, t_st, "open"),
      ]),
      else_branch=@ontology.patch_stmt([
        @ontology.patch_state(auth_t, t_st, "closed"),
      ]),
    ),
  )
  let mod_bad_branch = @ontology.SchemaModule::new(
    "i74_1c",
    entities=[spec_t],
    interactions=[
      @ontology.InteractionDecl::new("act_bad_branch", actions=[
        @ontology.bind_birth_action(
          "a_bad_branch",
          bad_branch_kob,
          id_expr=@ontology.Expr::LitString("t1"),
        ),
      ]),
    ],
  )
  assert_true(
    i74_compile_err([mod_bad_branch])
    is Some(@plan.PlanError::InvalidCauseTrigger(..)),
    msg="MatchKeyOrBorn regular Branch writing non-initial state must be rejected",
  )

  // 1d) Bare MatchKeyOrBorn inside a CascadeRuleDecl writing non-initial state -> MUST be rejected
  let birth_c = auth_c.export_birth(
    "birth_c",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_c, c_tag, @ontology.Expr::LitString("x")),
    ]),
  )
  let mod_bad_cascade = @ontology.SchemaModule::new(
    "i74_1d",
    entities=[spec_c, spec_t],
    cascade_rules=[
      @ontology.bind_birth_on_born(
        "r_bad_kob",
        ent_c,
        bad_bare_kob,
        id_expr=@ontology.Expr::CausePk,
      ),
    ],
    interactions=[
      @ontology.InteractionDecl::new("act_c", actions=[
        @ontology.bind_birth_action(
          "a_c",
          birth_c,
          id_expr=@ontology.Expr::LitString("c1"),
        ),
      ]),
    ],
  )
  assert_true(
    i74_compile_err([mod_bad_cascade])
    is Some(@plan.PlanError::InvalidCauseTrigger(..)),
    msg="bare MatchKeyOrBorn in CascadeRuleDecl writing non-initial state must be rejected",
  )

  // 1e) Positive: Bare MatchKeyOrBorn writing valid initial state ("open") MUST compile
  let ok_bare_init = auth_t.export_birth(
    "ok_bare_init",
    is_key_or_born=true,
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_t, t_st, "open"),
      @ontology.patch_set(auth_t, t_val, @ontology.Expr::LitInt(2L)),
    ]),
  )
  let mod_ok_bare = @ontology.SchemaModule::new("i74_1e", entities=[spec_t], interactions=[
    @ontology.InteractionDecl::new("act_ok_bare", actions=[
      @ontology.bind_birth_action(
        "a_ok_bare",
        ok_bare_init,
        id_expr=@ontology.Expr::LitString("t1"),
      ),
    ]),
  ])
  assert_true(
    i74_compile_err([mod_ok_bare]) is None,
    msg="bare MatchKeyOrBorn writing initial state 'open' must compile",
  )

  // 1f) Positive: KeyOrBornBranch(on_born=initial "open", on_existing=non-initial "closed") MUST compile
  let ok_guarded_kob = auth_t.export_birth(
    "ok_guarded_kob",
    is_key_or_born=true,
    body=@ontology.TransitionStmt::KeyOrBornBranch(
      on_born=@ontology.patch_stmt([
        @ontology.birth_state(auth_t, t_st, "open"),
        @ontology.patch_set(auth_t, t_val, @ontology.Expr::LitInt(1L)),
      ]),
      on_existing=@ontology.patch_stmt([
        @ontology.patch_state(auth_t, t_st, "closed"),
        @ontology.patch_set(auth_t, t_val, @ontology.Expr::LitInt(2L)),
      ]),
    ),
  )
  let mod_ok_guarded = @ontology.SchemaModule::new(
    "i74_1f",
    entities=[spec_t],
    interactions=[
      @ontology.InteractionDecl::new("act_ok_guarded", actions=[
        @ontology.bind_birth_action(
          "a_ok_guarded",
          ok_guarded_kob,
          id_expr=@ontology.Expr::LitString("t1"),
        ),
      ]),
    ],
  )
  assert_true(
    i74_compile_err([mod_ok_guarded]) is None,
    msg="KeyOrBornBranch(on_born=initial, on_existing=non-initial) must compile",
  )
  let _ = ent_t
}

///|
test "issue_74_2: reachable CascadeRuleDecl rejects scalar array ParamDecl misuse across body/filter/id_expr/order/param_expr and allows InParam" {
  let (auth_src, ent_src, src_tag) = @ontology.define_entity(
    I74W1::W,
    "I74Src",
    fn(m) { m.fact_string("tag") },
  )
  let (auth_dst, _ent_dst, (dst_note, dst_score)) = @ontology.define_entity(
    I74W2::W,
    "I74Dst",
    fn(m) { (m.registered_string("note"), m.registered_int("score")) },
  )
  let spec_src = auth_src.build_spec()
  let spec_dst = auth_dst.build_spec()
  let birth_src = auth_src.export_birth(
    "birth_src",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_src, src_tag, @ontology.Expr::LitString("go")),
    ]),
  )
  let root_inter = @ontology.InteractionDecl::new(
    "i74_root",
    params=[
      i74_param("id", @ontology.ColumnValueType::Text),
      i74_param("tags", @ontology.ColumnValueType::TextArray),
      i74_param("nums", @ontology.ColumnValueType::IntArray),
    ],
    actions=[
      @ontology.bind_birth_action(
        "a_birth_src",
        birth_src,
        id_expr=@ontology.Expr::Param("id"),
      ),
    ],
  )

  // 2a) Bare Expr::Param(TextArray) in CascadeRuleDecl Patch Set -> MUST be rejected
  let tr_bare_param = auth_dst.export_transition(
    "tr_bare_param",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_dst, dst_note, @ontology.Expr::Param("tags")),
    ]),
  )
  let r_bare_param = @ontology.bind_transition_on_born(
    "r_bare_param",
    ent_src,
    tr_bare_param,
    match_spec=@ontology.MatchSpec::MatchConst(const_pk="d1"),
  )
  assert_true(
    i74_compile_err([
      @ontology.SchemaModule::new(
        "i74_2a",
        entities=[spec_src, spec_dst],
        cascade_rules=[r_bare_param],
        interactions=[root_inter],
      ),
    ])
    is Some(@plan.PlanError::InvalidCauseTrigger(..)),
    msg="bare Expr::Param(TextArray) in reachable CascadeRuleDecl body must be rejected",
  )

  // 2b) StartsWith(Expr::Param(TextArray), ...) in CascadeRuleDecl Branch -> MUST be rejected
  let tr_sw_arr = auth_dst.export_transition(
    "tr_sw_arr",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::StartsWith(
        expr=@ontology.Expr::Param("tags"),
        prefix=@ontology.Expr::LitString("a"),
      ),
      then_branch=@ontology.patch_stmt([
        @ontology.patch_set(auth_dst, dst_score, @ontology.Expr::LitInt(1L)),
      ]),
      else_branch=@ontology.TransitionStmt::Skip,
    ),
  )
  let r_sw_arr = @ontology.bind_transition_on_born(
    "r_sw_arr",
    ent_src,
    tr_sw_arr,
    match_spec=@ontology.MatchSpec::MatchConst(const_pk="d1"),
  )
  assert_true(
    i74_compile_err([
      @ontology.SchemaModule::new(
        "i74_2b",
        entities=[spec_src, spec_dst],
        cascade_rules=[r_sw_arr],
        interactions=[root_inter],
      ),
    ])
    is Some(@plan.PlanError::InvalidCauseTrigger(..)),
    msg="StartsWith(Expr::Param(TextArray), ...) in reachable CascadeRuleDecl body must be rejected",
  )

  // 2c) Eq(col, Expr::Param(IntArray)) and AddDelta(Expr::Param(IntArray)) in CascadeRuleDecl -> MUST be rejected
  let tr_int_arr = auth_dst.export_transition(
    "tr_int_arr",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.field_expr(dst_score),
        @ontology.Expr::Param("nums"),
      ),
      then_branch=@ontology.patch_stmt([
        @ontology.patch_add(auth_dst, dst_score, @ontology.Expr::Param("nums")),
      ]),
      else_branch=@ontology.TransitionStmt::Skip,
    ),
  )
  let r_int_arr = @ontology.bind_transition_on_born(
    "r_int_arr",
    ent_src,
    tr_int_arr,
    match_spec=@ontology.MatchSpec::MatchConst(const_pk="d1"),
  )
  assert_true(
    i74_compile_err([
      @ontology.SchemaModule::new(
        "i74_2c",
        entities=[spec_src, spec_dst],
        cascade_rules=[r_int_arr],
        interactions=[root_inter],
      ),
    ])
    is Some(@plan.PlanError::InvalidCauseTrigger(..)),
    msg="Expr::Param(IntArray) in reachable CascadeRuleDecl Branch/AddDelta must be rejected",
  )

  // 2d) Scalar array param in MatchByColEq.extra_filter -> MUST be rejected
  let tr_ok_score = auth_dst.export_transition(
    "tr_ok_score",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_dst, dst_score, @ontology.Expr::LitInt(7L)),
    ]),
  )
  let r_bad_filter = @ontology.bind_transition_on_born(
    "r_bad_filter",
    ent_src,
    tr_ok_score,
    match_spec=@ontology.MatchSpec::MatchByColEq(
      target_col="id",
      scalar=@ontology.ScalarRef::ParamScalar("id"),
      extra_filter=Some(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(dst_note),
          @ontology.Expr::Param("tags"),
        ),
      ),
    ),
  )
  assert_true(
    i74_compile_err([
      @ontology.SchemaModule::new(
        "i74_2d",
        entities=[spec_src, spec_dst],
        cascade_rules=[r_bad_filter],
        interactions=[root_inter],
      ),
    ])
    is Some(@plan.PlanError::InvalidCauseTrigger(..)),
    msg="Expr::Param(TextArray) in reachable CascadeRuleDecl extra_filter must be rejected",
  )

  // 2e) Scalar array param in MatchBorn id_expr -> MUST be rejected
  let birth_dst = auth_dst.export_birth(
    "birth_dst",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_dst, dst_note, @ontology.Expr::LitString("ok")),
      @ontology.patch_set(auth_dst, dst_score, @ontology.Expr::LitInt(0L)),
    ]),
  )
  let r_bad_id = @ontology.bind_birth_on_born(
    "r_bad_id",
    ent_src,
    birth_dst,
    id_expr=@ontology.Expr::Param("tags"),
  )
  assert_true(
    i74_compile_err([
      @ontology.SchemaModule::new(
        "i74_2e",
        entities=[spec_src, spec_dst],
        cascade_rules=[r_bad_id],
        interactions=[root_inter],
      ),
    ])
    is Some(@plan.PlanError::InvalidCauseTrigger(..)),
    msg="Expr::Param(TextArray) in reachable CascadeRuleDecl MatchBorn id_expr must be rejected",
  )

  // 2f) Scalar array param in OrderSpec::ArgOrder and param_expr -> MUST be rejected
  let r_bad_order = @ontology.bind_transition_on_born(
    "r_bad_order",
    ent_src,
    tr_ok_score,
    match_spec=@ontology.MatchSpec::MatchConst(const_pk="d1"),
    order=Some(
      @ontology.OrderSpec::ArgOrder(expr=@ontology.Expr::Param("tags")),
    ),
  )
  assert_true(
    i74_compile_err([
      @ontology.SchemaModule::new(
        "i74_2f1",
        entities=[spec_src, spec_dst],
        cascade_rules=[r_bad_order],
        interactions=[root_inter],
      ),
    ])
    is Some(@plan.PlanError::InvalidCauseTrigger(..)),
    msg="Expr::Param(TextArray) in reachable CascadeRuleDecl ArgOrder must be rejected",
  )
  let r_bad_param_expr = @ontology.bind_transition_on_born(
    "r_bad_param_expr",
    ent_src,
    tr_ok_score,
    match_spec=@ontology.MatchSpec::MatchConst(const_pk="d1"),
    param_expr=Some(@ontology.Expr::Param("tags")),
  )
  assert_true(
    i74_compile_err([
      @ontology.SchemaModule::new(
        "i74_2f2",
        entities=[spec_src, spec_dst],
        cascade_rules=[r_bad_param_expr],
        interactions=[root_inter],
      ),
    ])
    is Some(@plan.PlanError::InvalidCauseTrigger(..)),
    msg="Expr::Param(TextArray) in reachable CascadeRuleDecl param_expr must be rejected",
  )

  // 2g) Positive: Legal InParam / NotInParam using interaction's TextArray / IntArray in reachable CascadeRuleDecl MUST compile
  let tr_ok_in = auth_dst.export_transition(
    "tr_ok_in",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::And,
        @ontology.Expr::InParam(
          expr=@ontology.field_expr(dst_note),
          param="tags",
        ),
        @ontology.Expr::NotInParam(
          expr=@ontology.field_expr(dst_score),
          param="nums",
        ),
      ),
      then_branch=@ontology.patch_stmt([
        @ontology.patch_set(auth_dst, dst_score, @ontology.Expr::LitInt(9L)),
      ]),
      else_branch=@ontology.TransitionStmt::Skip,
    ),
  )
  let r_ok_in = @ontology.bind_transition_on_born(
    "r_ok_in",
    ent_src,
    tr_ok_in,
    match_spec=@ontology.MatchSpec::MatchConst(const_pk="d1"),
  )
  assert_true(
    i74_compile_err([
      @ontology.SchemaModule::new(
        "i74_2g",
        entities=[spec_src, spec_dst],
        cascade_rules=[r_ok_in],
        interactions=[root_inter],
      ),
    ])
    is None,
    msg="legal InParam/NotInParam in reachable CascadeRuleDecl must compile",
  )

  // 2h) Mismatched InParam (Int64 col with TextArray param) in reachable CascadeRuleDecl -> MUST be rejected
  let tr_bad_in = auth_dst.export_transition(
    "tr_bad_in",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::InParam(
        expr=@ontology.field_expr(dst_score),
        param="tags",
      ),
      then_branch=@ontology.TransitionStmt::Skip,
      else_branch=@ontology.TransitionStmt::Skip,
    ),
  )
  let r_bad_in = @ontology.bind_transition_on_born(
    "r_bad_in",
    ent_src,
    tr_bad_in,
    match_spec=@ontology.MatchSpec::MatchConst(const_pk="d1"),
  )
  assert_true(
    i74_compile_err([
      @ontology.SchemaModule::new(
        "i74_2h",
        entities=[spec_src, spec_dst],
        cascade_rules=[r_bad_in],
        interactions=[root_inter],
      ),
    ])
    is Some(@plan.PlanError::InvalidCauseTrigger(..)),
    msg="mismatched InParam element type in reachable CascadeRuleDecl must be rejected",
  )
}

///|
test "issue_74_4: Pass 0a rejects engine-reserved system column names and prefixes" {
  let reserved_names : Array[String] = [
    "id", "_version", "_erased", "_kp_multiplicity", "_timer_gen_due", "_timer_custom",
    "_ep_fence_pay", "_acc_sum_total", "_acc_cnt_avg",
  ]
  for col_name in reserved_names {
    let (auth, _, _) = @ontology.define_entity(I74W1::W, "I74ResEnt", fn(m) {
      m.fact_string(col_name)
    })
    let err = i74_compile_err([
      @ontology.SchemaModule::new("i74_res", entities=[auth.build_spec()]),
    ])
    assert_true(
      err is Some(@plan.PlanError::InvalidCauseTrigger(..)),
      msg="Pass 0a must reject reserved column name '\{col_name}'",
    )
  }

  // Positive: non-reserved lookalike column names and implicit 'id' derived joins MUST compile cleanly
  let (ok_auth, _, (ok_ext_id, ok_ver, _, _, _, _)) = @ontology.define_entity(
    I74W2::W,
    "I74OkEnt",
    fn(m) {
      (
        m.fact_string("external_id"),
        m.registered_int("version"),
        m.registered_bool("erased"),
        m.registered_int("timer_due_ms"),
        m.registered_int("ep_fence_count"),
        m.registered_int("acc_total"),
      )
    },
  )
  let (agg_auth, _, (agg_sum, agg_max, agg_lkp)) = @ontology.define_entity(
    I74W1::W,
    "I74OkAgg",
    fn(m) {
      (
        m.derived_int("sum_ver"),
        m.derived_int("max_ver"),
        m.derived_string("lkp_ext"),
      )
    },
  )
  let d_sum = agg_auth.define_derived(
    agg_sum,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="I74OkEnt",
      group_by_fks=ReadOnlyArray::from_array([@ontology.FkPair::new("id")]),
      agg=@ontology.AggOp::Sum(@ontology.field_expr(ok_ver)),
      filter=None,
    ),
  )
  let d_max = agg_auth.define_derived(
    agg_max,
    @ontology.DerivedDef::Extremum(
      source_entity="I74OkEnt",
      group_by_fks=ReadOnlyArray::from_array([@ontology.FkPair::new("id")]),
      order_col="version",
      value_col="version",
      kind=@ontology.ExtremumKind::Latest,
      filter=None,
    ),
  )
  let d_lkp = agg_auth.define_derived(
    agg_lkp,
    @ontology.DerivedDef::Lookup(
      pointer_fk=@ontology.FkPair::new("id"),
      target_entity="I74OkEnt",
      target_col=ok_ext_id.col_name(),
    ),
  )
  assert_true(
    i74_compile_err([
      @ontology.SchemaModule::new("i74_ok_cols", entities=[
        ok_auth.build_spec(),
        agg_auth.build_spec(derived=[d_sum, d_max, d_lkp]),
      ]),
    ])
    is None,
    msg="non-reserved lookalike column names and implicit 'id' derived joins must compile cleanly",
  )
}
