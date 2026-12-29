///|
/// Phase 4 M-01 / S1.1 compile-time regression suite for `R3-A-03..R3-A-10`:
/// - `R3-A-03`: `CheckConstraint::Predicate` post-Pass-0a dedicated static AST validation
///   (cross-entity `TargetCol` regardless of entity declaration order, derived columns,
///   `RoundDiv`, `TargetVersion`, `Param`/`InParam`/`NotInParam`/`EntityCol`/`CallerId`/
///   `NowMs`/`CauseCol`/`CausePk`/`JoinCol`/`ArgField`/`VisibleOr`, non-Text `StartsWith`).
/// - `R3-A-04`: read-side `validate_query_expr` and `validate_visible_or_inner_expr` reject
///   `Expr::CausePk` and `Expr::ArgField`.
/// - `R3-A-05`: `validate_and_compile_queries` validates `PolicySpec` parameter existence and
///   types on `q.joins` and `q.rel_filters` target entities.
/// - `R3-A-06` (`L-02`): `resolve_and_validate_state_set_col` rejects empty `from_states = Some([])`
///   and `valid_from_states = Some([])` with `PlanError::InvalidCauseTrigger`.
/// - `R3-A-07`: `MatchByColEq` rejects `ScalarRef::ParamScalar` referencing `TextArray`/`IntArray`.
/// - `R3-A-08`: `KeyOrBornBranch` splits `born_to_states` vs `existing_to_states` so legal acyclic
///   `MatchKeyOrBorn` + cascade SCC compiles without false-positive `ReentrantStateInScc`, while
///   genuine existing-row back-edges are still rejected.
/// - `R3-A-09`: `validate_derived_expr_purity` validates `StartsWith` operand types and
///   `expr_trivially_fd_by_keys_rec` accepts key-only `RoundDiv`/`JsonObject`/`StartsWith`.
/// - `R3-A-10`: forbids explicit `TransitionStmt::Delete` on any `KeyedProjection` host entity
///   even with extra `Registered`/`State` columns and regardless of entity declaration order.

///|
priv enum P4A03EntA {
  Witness
}

///|
priv enum P4A03EntB {
  Witness
}

///|
priv enum P4A04Ent {
  Witness
}

///|
priv enum P4A05Root {
  Witness
}

///|
priv enum P4A05Child {
  Witness
}

///|
priv enum P4A06Ent {
  Witness
}

///|
priv enum P4A07Ent {
  Witness
}

///|
priv enum P4A08Parent {
  Witness
}

///|
priv enum P4A08Child {
  Witness
}

///|
priv enum P4A09Src {
  Witness
}

///|
priv enum P4A09Kp {
  Witness
}

///|
priv enum P4A10Src {
  Witness
}

///|
priv enum P4A10Kp {
  Witness
}

///|
fn p4s11_param(
  name : String,
  value_type : @ontology.ColumnValueType,
) -> @ontology.ParamDecl {
  { name, value_type, required: true, }
}

///|
fn p4s11_try_err(mods : Array[@ontology.SchemaModule]) -> @plan.PlanError? {
  try {
    let _ = @plan.compile_modules(mods)
    None
  } catch {
    e => Some(e)
  }
}

///|
fn p4s11_empty_mod(
  name : String,
  entities : Array[@ontology.EntitySpec],
  cascade_rules~ : Array[@ontology.CascadeRuleDecl] = [],
  interactions~ : Array[@ontology.InteractionDecl] = [],
  policies~ : Array[@ontology.PolicySpec] = [],
  queries~ : Array[@ontology.QuerySpec] = [],
) -> @ontology.SchemaModule {
  {
    name,
    entities: ReadOnlyArray::from_array(entities),
    cascade_rules: ReadOnlyArray::from_array(cascade_rules),
    interactions: ReadOnlyArray::from_array(interactions),
    policies: ReadOnlyArray::from_array(policies),
    queries: ReadOnlyArray::from_array(queries),
    outboxes: ReadOnlyArray::from_array([]),
    timers: ReadOnlyArray::from_array([]),
    external_processes: ReadOnlyArray::from_array([]),
  }
}

///|
test "r3_a03: CheckConstraint::Predicate rejects cross-entity, derived, RoundDiv, runtime/query AST, and non-Text StartsWith" {
  let (auth_a, _, _) = @ontology.define_entity(P4A03EntA::Witness, "p4a03_a", fn(
    m,
  ) {
    m.fact_int("x")
  })
  let (auth_b, _, (b_num, b_code, b_der)) = @ontology.define_entity(
    P4A03EntB::Witness,
    "p4a03_b",
    fn(m) {
      let num = m.fact_int("num")
      let code = m.fact_string("code")
      let der = m.derived_int("der")
      (num, code, der)
    },
  )
  let spec_a = auth_a.build_spec()
  let der_decl = auth_b.define_derived(
    b_der,
    @ontology.DerivedDef::SameRowScalar(
      expr=@ontology.Expr::Binary(
        @ontology.BinaryOp::Add,
        @ontology.Expr::TargetCol(entity="p4a03_b", col="num"),
        @ontology.Expr::LitInt(1L),
      ),
    ),
  )

  // Valid predicate with Text StartsWith and own scalar column must compile
  let spec_b_ok = auth_b.build_spec(
    checks=[
      @ontology.CheckConstraint::Predicate(
        name="chk_ok",
        expr=@ontology.Expr::Binary(
          @ontology.BinaryOp::And,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Gte,
            @ontology.Expr::TargetCol(entity="p4a03_b", col=b_num.col_name()),
            @ontology.Expr::LitInt(0L),
          ),
          @ontology.Expr::StartsWith(
            expr=@ontology.Expr::TargetCol(
              entity="p4a03_b",
              col=b_code.col_name(),
            ),
            prefix=@ontology.Expr::LitString("A"),
          ),
        ),
      ),
    ],
    derived=[der_decl],
  )
  assert_true(
    p4s11_try_err([p4s11_empty_mod("a03_ok", [spec_a, spec_b_ok])]) is None,
  )

  // Invalid CheckConstraint::Predicate cases (note spec_a declared BEFORE spec_b so cross-entity col already exists in Pass 0a!)
  let bad_cases : Array[(String, @ontology.Expr)] = [
    (
      "cross_entity_target_col",
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Gt,
        @ontology.Expr::TargetCol(entity="p4a03_a", col="x"),
        @ontology.Expr::LitInt(0L),
      ),
    ),
    (
      "derived_col",
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Gt,
        @ontology.Expr::TargetCol(entity="p4a03_b", col="der"),
        @ontology.Expr::LitInt(0L),
      ),
    ),
    (
      "round_div",
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Gte,
        @ontology.Expr::RoundDiv(
          lhs=@ontology.Expr::TargetCol(entity="p4a03_b", col="num"),
          rhs=@ontology.Expr::LitInt(2L),
          rounding=@ontology.RoundingMode::Floor,
          out_scale=0,
        ),
        @ontology.Expr::LitInt(0L),
      ),
    ),
    (
      "target_version",
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Gt,
        @ontology.Expr::TargetVersion,
        @ontology.Expr::LitInt(0L),
      ),
    ),
    (
      "param",
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::TargetCol(entity="p4a03_b", col="num"),
        @ontology.Expr::Param("p"),
      ),
    ),
    (
      "in_param",
      @ontology.Expr::InParam(
        expr=@ontology.Expr::TargetCol(entity="p4a03_b", col="code"),
        param="ps",
      ),
    ),
    (
      "not_in_param",
      @ontology.Expr::NotInParam(
        expr=@ontology.Expr::TargetCol(entity="p4a03_b", col="code"),
        param="ps",
      ),
    ),
    (
      "entity_col",
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Gt,
        @ontology.Expr::EntityCol(
          entity="p4a03_a",
          row_id_expr=@ontology.Expr::LitString("a1"),
          col="x",
        ),
        @ontology.Expr::LitInt(0L),
      ),
    ),
    (
      "caller_id",
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::TargetCol(entity="p4a03_b", col="code"),
        @ontology.Expr::CallerId,
      ),
    ),
    (
      "now_ms",
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Lt,
        @ontology.Expr::TargetCol(entity="p4a03_b", col="num"),
        @ontology.Expr::NowMs,
      ),
    ),
    (
      "cause_col",
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Gt,
        @ontology.Expr::CauseCol(entity="p4a03_a", col="x"),
        @ontology.Expr::LitInt(0L),
      ),
    ),
    (
      "cause_pk",
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::TargetCol(entity="p4a03_b", col="code"),
        @ontology.Expr::CausePk,
      ),
    ),
    (
      "join_col",
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::JoinCol(join_alias="j", col="code"),
        @ontology.Expr::LitString("x"),
      ),
    ),
    (
      "arg_field",
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::TargetCol(entity="p4a03_b", col="code"),
        @ontology.Expr::ArgField("k"),
      ),
    ),
    (
      "visible_or",
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::VisibleOr(
          col_expr=@ontology.Expr::TargetCol(entity="p4a03_b", col="code"),
          fallback=@ontology.Expr::LitString("x"),
        ),
        @ontology.Expr::LitString("x"),
      ),
    ),
    (
      "non_text_starts_with",
      @ontology.Expr::StartsWith(
        expr=@ontology.Expr::TargetCol(entity="p4a03_b", col="num"),
        prefix=@ontology.Expr::LitString("1"),
      ),
    ),
  ]

  for tc in bad_cases {
    let (label, expr) = tc
    let spec_bad = auth_b.build_spec(
      checks=[@ontology.CheckConstraint::Predicate(name="chk_\{label}", expr~)],
      derived=[der_decl],
    )
    let err = p4s11_try_err([
      p4s11_empty_mod("a03_\{label}", [spec_a, spec_bad]),
    ])
    assert_true(
      err is Some(@plan.PlanError::InvalidCauseTrigger(..)),
      msg="R3-A-03 expected InvalidCauseTrigger for \{label}",
    )
  }
}

///|
test "r3_a04: read queries reject Expr::CausePk and Expr::ArgField in filter and VisibleOr" {
  let (auth_e, _, col_title) = @ontology.define_entity(
    P4A04Ent::Witness,
    "p4a04_ent",
    fn(m) { m.fact_string("title") },
  )
  let spec_e = auth_e.build_spec()
  let bad_exprs : Array[(String, @ontology.Expr)] = [
    (
      "filter_cause_pk",
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::TargetCol(entity="p4a04_ent", col="title"),
        @ontology.Expr::CausePk,
      ),
    ),
    (
      "filter_arg_field",
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::TargetCol(entity="p4a04_ent", col="title"),
        @ontology.Expr::ArgField("x"),
      ),
    ),
    (
      "visible_or_cause_pk",
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::VisibleOr(
          col_expr=@ontology.Expr::CausePk,
          fallback=@ontology.Expr::LitString("fb"),
        ),
        @ontology.Expr::LitString("fb"),
      ),
    ),
    (
      "visible_or_arg_field",
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::VisibleOr(
          col_expr=@ontology.Expr::ArgField("x"),
          fallback=@ontology.Expr::LitString("fb"),
        ),
        @ontology.Expr::LitString("fb"),
      ),
    ),
  ]
  for tc in bad_exprs {
    let (label, expr) = tc
    let q = @ontology.QuerySpec::new(
      name="q_\{label}",
      entity="p4a04_ent",
      projections=[@ontology.project_field(col_title)],
      filter=Some(@ontology.query_where(expr)),
    )
    let err = p4s11_try_err([
      p4s11_empty_mod("a04_\{label}", [spec_e], queries=[q]),
    ])
    assert_true(
      err is Some(@plan.PlanError::InvalidQuerySpec(..)),
      msg="R3-A-04 expected InvalidQuerySpec for \{label}",
    )
  }
}

///|
test "r3_a05: QuerySpec validates PolicySpec parameters on joins and rel_filters target entities" {
  let (auth_c, ent_c, c_tag) = @ontology.define_entity(
    P4A05Child::Witness,
    "p4a05_child",
    fn(m) { m.fact_string("tag") },
  )
  let (auth_r, _, (r_fk, r_name)) = @ontology.define_entity(
    P4A05Root::Witness,
    "p4a05_root",
    fn(m) {
      let fk = m.fact_ref(ent_c, "child_id")
      let nm = m.fact_string("name")
      (fk, nm)
    },
  )
  let (auth_c2, _, (_c2_root_id, _c2_tag)) = @ontology.define_entity(
    P4A05Child::Witness,
    "p4a05_item",
    fn(m) {
      let r_id = m.fact_string("root_id")
      let tg = m.fact_string("tag")
      (r_id, tg)
    },
  )
  let spec_c = auth_c.build_spec()
  let spec_r = auth_r.build_spec()
  let spec_c2 = auth_c2.build_spec()

  let pol_child : @ontology.PolicySpec = {
    name: "pol_child_in_tags",
    entity: "p4a05_child",
    mode: @ontology.PolicyMode::Allow,
    predicate: @ontology.PolicyExpr::Predicate(
      @ontology.Expr::InParam(
        expr=@ontology.Expr::TargetCol(
          entity="p4a05_child",
          col=c_tag.col_name(),
        ),
        param="allowed_tags",
      ),
    ),
    shows_cols: ReadOnlyArray::from_array([]),
  }
  let pol_item : @ontology.PolicySpec = {
    name: "pol_item_in_tags",
    entity: "p4a05_item",
    mode: @ontology.PolicyMode::Allow,
    predicate: @ontology.PolicyExpr::Predicate(
      @ontology.Expr::InParam(
        expr=@ontology.Expr::TargetCol(entity="p4a05_item", col="tag"),
        param="allowed_tags",
      ),
    ),
    shows_cols: ReadOnlyArray::from_array([]),
  }

  // 1) Join query missing `allowed_tags` param -> must reject
  let q_join_missing = @ontology.QuerySpec::new(
    name="q_join_missing",
    entity="p4a05_root",
    joins=[
      {
        join_alias: "c",
        from_alias: "t",
        from_fk_col: r_fk.col_name(),
        target_entity: "p4a05_child",
        target_ref_col: "id",
      },
    ],
    projections=[@ontology.project_field(r_name)],
  )
  let err_jm = p4s11_try_err([
    p4s11_empty_mod("a05_jm", [spec_c, spec_r], policies=[pol_child], queries=[
      q_join_missing,
    ]),
  ])
  assert_true(
    err_jm is Some(@plan.PlanError::InvalidCauseTrigger(..)),
    msg="R3-A-05 expected InvalidCauseTrigger for join missing policy param",
  )

  // 2) Join query with wrong type (IntArray instead of TextArray) -> must reject
  let q_join_wrong_ty = @ontology.QuerySpec::new(
    name="q_join_wrong_ty",
    entity="p4a05_root",
    params=[p4s11_param("allowed_tags", @ontology.ColumnValueType::IntArray)],
    joins=[
      {
        join_alias: "c",
        from_alias: "t",
        from_fk_col: r_fk.col_name(),
        target_entity: "p4a05_child",
        target_ref_col: "id",
      },
    ],
    projections=[@ontology.project_field(r_name)],
  )
  let err_jwt = p4s11_try_err([
    p4s11_empty_mod("a05_jwt", [spec_c, spec_r], policies=[pol_child], queries=[
      q_join_wrong_ty,
    ]),
  ])
  assert_true(
    err_jwt is Some(@plan.PlanError::InvalidCauseTrigger(..)),
    msg="R3-A-05 expected InvalidCauseTrigger for join wrong policy param type",
  )

  // 3) Join query with correct TextArray param -> must compile
  let q_join_ok = @ontology.QuerySpec::new(
    name="q_join_ok",
    entity="p4a05_root",
    params=[p4s11_param("allowed_tags", @ontology.ColumnValueType::TextArray)],
    joins=[
      {
        join_alias: "c",
        from_alias: "t",
        from_fk_col: r_fk.col_name(),
        target_entity: "p4a05_child",
        target_ref_col: "id",
      },
    ],
    projections=[@ontology.project_field(r_name)],
  )
  assert_true(
    p4s11_try_err([
      p4s11_empty_mod("a05_jok", [spec_c, spec_r], policies=[pol_child], queries=[
        q_join_ok,
      ]),
    ])
    is None,
  )

  // 4) rel_filters query missing `allowed_tags` param -> must reject
  let q_rel_missing = @ontology.QuerySpec::new(
    name="q_rel_missing",
    entity="p4a05_root",
    projections=[@ontology.project_field(r_name)],
    rel_filters=[
      @ontology.QueryRelFilter::RelExists(
        target_entity="p4a05_item",
        target_fk_col="root_id",
        root_ref_col="id",
        predicate=None,
      ),
    ],
  )
  let err_rm = p4s11_try_err([
    p4s11_empty_mod("a05_rm", [spec_c, spec_r, spec_c2], policies=[pol_item], queries=[
      q_rel_missing,
    ]),
  ])
  assert_true(
    err_rm is Some(@plan.PlanError::InvalidCauseTrigger(..)),
    msg="R3-A-05 expected InvalidCauseTrigger for rel_filter missing policy param",
  )

  // 5) rel_filters query with correct TextArray param -> must compile
  let q_rel_ok = @ontology.QuerySpec::new(
    name="q_rel_ok",
    entity="p4a05_root",
    params=[p4s11_param("allowed_tags", @ontology.ColumnValueType::TextArray)],
    projections=[@ontology.project_field(r_name)],
    rel_filters=[
      @ontology.QueryRelFilter::RelExists(
        target_entity="p4a05_item",
        target_fk_col="root_id",
        root_ref_col="id",
        predicate=None,
      ),
    ],
  )
  assert_true(
    p4s11_try_err([
      p4s11_empty_mod(
        "a05_rok",
        [spec_c, spec_r, spec_c2],
        policies=[pol_item],
        queries=[q_rel_ok],
      ),
    ])
    is None,
  )
}

///|
test "r3_a06: empty from_states=Some([]) and valid_from_states=Some([]) rejected with InvalidCauseTrigger" {
  let (auth_e, _, st_col) = @ontology.define_entity(
    P4A06Ent::Witness,
    "p4a06_ent",
    fn(m) {
      m.state_col("state", states=["open", "closed"], initial_states=["open"])
    },
  )
  let spec_e = auth_e.build_spec()
  let tr_empty_from = auth_e.export_transition(
    "tr_empty_from",
    from_states=Some([]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_e, st_col, "closed")]),
  )
  let tr_empty_valid = auth_e.export_transition(
    "tr_empty_valid",
    valid_from_states=Some([]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_e, st_col, "closed")]),
  )
  let inter_from = @ontology.InteractionDecl::new(
    "i_empty_from",
    params=[p4s11_param("id", @ontology.ColumnValueType::Text)],
    actions=[
      @ontology.bind_action(
        "a_empty_from",
        tr_empty_from,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="id",
          scalar=@ontology.ScalarRef::ParamScalar("id"),
          extra_filter=None,
        ),
      ),
    ],
  )
  let inter_valid = @ontology.InteractionDecl::new(
    "i_empty_valid",
    params=[p4s11_param("id", @ontology.ColumnValueType::Text)],
    actions=[
      @ontology.bind_action(
        "a_empty_valid",
        tr_empty_valid,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="id",
          scalar=@ontology.ScalarRef::ParamScalar("id"),
          extra_filter=None,
        ),
      ),
    ],
  )
  let err_from = p4s11_try_err([
    p4s11_empty_mod("a06_from", [spec_e], interactions=[inter_from]),
  ])
  assert_true(
    err_from is Some(@plan.PlanError::InvalidCauseTrigger(..)),
    msg="R3-A-06 expected InvalidCauseTrigger for empty from_states=Some([])",
  )
  let err_valid = p4s11_try_err([
    p4s11_empty_mod("a06_valid", [spec_e], interactions=[inter_valid]),
  ])
  assert_true(
    err_valid is Some(@plan.PlanError::InvalidCauseTrigger(..)),
    msg="R3-A-06 expected InvalidCauseTrigger for empty valid_from_states=Some([])",
  )
}

///|
test "r3_a07: MatchByColEq ParamScalar rejects TextArray and IntArray parameters" {
  let (auth_e, _, (e_tag, e_num)) = @ontology.define_entity(
    P4A07Ent::Witness,
    "p4a07_ent",
    fn(m) {
      let t = m.registered_string("tag")
      let n = m.registered_int("num")
      (t, n)
    },
  )
  let spec_e = auth_e.build_spec()
  let tr_upd = auth_e.export_transition(
    "tr_upd",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_e, e_num, @ontology.Expr::LitInt(1L)),
    ]),
  )
  let inter_text_arr = @ontology.InteractionDecl::new(
    "i_text_arr",
    params=[p4s11_param("tags", @ontology.ColumnValueType::TextArray)],
    actions=[
      @ontology.bind_action(
        "a_text_arr",
        tr_upd,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col=e_tag.col_name(),
          scalar=@ontology.ScalarRef::ParamScalar("tags"),
          extra_filter=None,
        ),
      ),
    ],
  )
  let inter_int_arr = @ontology.InteractionDecl::new(
    "i_int_arr",
    params=[p4s11_param("nums", @ontology.ColumnValueType::IntArray)],
    actions=[
      @ontology.bind_action(
        "a_int_arr",
        tr_upd,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col=e_num.col_name(),
          scalar=@ontology.ScalarRef::ParamScalar("nums"),
          extra_filter=None,
        ),
      ),
    ],
  )
  let err_t = p4s11_try_err([
    p4s11_empty_mod("a07_t", [spec_e], interactions=[inter_text_arr]),
  ])
  assert_true(
    err_t is Some(@plan.PlanError::InvalidCauseTrigger(..)),
    msg="R3-A-07 expected InvalidCauseTrigger for TextArray ParamScalar",
  )
  let err_i = p4s11_try_err([
    p4s11_empty_mod("a07_i", [spec_e], interactions=[inter_int_arr]),
  ])
  assert_true(
    err_i is Some(@plan.PlanError::InvalidCauseTrigger(..)),
    msg="R3-A-07 expected InvalidCauseTrigger for IntArray ParamScalar",
  )
}

///|
test "r3_a08: KeyOrBornBranch on_born initial state does not trigger false ReentrantStateInScc, while real on_existing back-edge is still rejected" {
  let (auth_p, ent_p, (p_st, p_cnt)) = @ontology.define_entity(
    P4A08Parent::Witness,
    "p4a08_parent",
    fn(m) {
      let st = m.state_col("state", states=["p0", "p1"], initial_states=["p0"])
      let cnt = m.registered_int("cnt")
      (st, cnt)
    },
  )
  let (auth_c, ent_c, (c_pid, c_st)) = @ontology.define_entity(
    P4A08Child::Witness,
    "p4a08_child",
    fn(m) {
      let pid = m.fact_ref(ent_p, "parent_id")
      let st = m.state_col("state", states=["c0", "c1"], initial_states=["c0"])
      (pid, st)
    },
  )
  let spec_p = auth_p.build_spec()
  let spec_c = auth_c.build_spec()

  // Acyclic parent state machine: p0 -> p1 via child cascade, plus KeyOrBornBranch where
  // on_born initializes state="p0" and on_existing only increments cnt (does NOT write p0!).
  let birth_kob_ok = auth_p.export_birth(
    "kob_p_ok",
    is_key_or_born=true,
    body=@ontology.TransitionStmt::KeyOrBornBranch(
      on_born=@ontology.patch_stmt([
        @ontology.patch_state(auth_p, p_st, "p0"),
        @ontology.patch_set(auth_p, p_cnt, @ontology.Expr::LitInt(1L)),
      ]),
      on_existing=@ontology.patch_stmt([
        @ontology.patch_add(auth_p, p_cnt, @ontology.Expr::LitInt(1L)),
      ]),
    ),
  )
  let tr_p_to_p1 = auth_p.export_transition(
    "p_to_p1",
    from_states=Some(["p0"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_p, p_st, "p1")]),
  )
  let tr_c_to_c1 = auth_c.export_transition(
    "c_to_c1",
    from_states=Some(["c0"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_c, c_st, "c1")]),
  )
  // SCC between Parent(p1) <-> Child(c1) over common root Parent:
  // Enters(parent, p1) -> child c0->c1, Enters(child, c1) -> parent p0->p1
  let r_p_to_c = @ontology.bind_transition_on_enter(
    "r_p_to_c",
    ent_p,
    cause_state="p1",
    tr_c_to_c1,
    match_spec=@ontology.MatchSpec::MatchByColEq(
      target_col=c_pid.col_name(),
      scalar=@ontology.ScalarRef::CausePkScalar,
      extra_filter=None,
    ),
  )
  let r_c_to_p = @ontology.bind_transition_on_enter(
    "r_c_to_p",
    ent_c,
    cause_state="c1",
    tr_p_to_p1,
    match_spec=@ontology.MatchSpec::MatchUpFk(
      fk_col=c_pid.col_name(),
      parent_ref_col="id",
    ),
    order=Some(@ontology.OrderSpec::ConstOrder(1L)),
  )
  let inter_ok = @ontology.InteractionDecl::new(
    "i_kob_ok",
    params=[p4s11_param("id", @ontology.ColumnValueType::Text)],
    actions=[
      @ontology.bind_birth_action(
        "a_kob_ok",
        birth_kob_ok,
        id_expr=@ontology.Expr::Param("id"),
      ),
    ],
  )
  let err_ok = p4s11_try_err([
    p4s11_empty_mod(
      "a08_ok",
      [spec_p, spec_c],
      cascade_rules=[r_p_to_c, r_c_to_p],
      interactions=[inter_ok],
    ),
  ])
  assert_true(
    err_ok is None,
    msg="R3-A-08 legal acyclic KeyOrBornBranch + SCC must compile",
  )

  // Negative control: KeyOrBornBranch whose on_existing genuinely resets state="p0" from "p1"
  // creates a true existing-row back-edge p1 -> p0 -> MUST reject with ReentrantStateInScc!
  let birth_kob_reentrant = auth_p.export_birth(
    "kob_p_bad",
    is_key_or_born=true,
    body=@ontology.TransitionStmt::KeyOrBornBranch(
      on_born=@ontology.patch_stmt([
        @ontology.patch_state(auth_p, p_st, "p0"),
        @ontology.patch_set(auth_p, p_cnt, @ontology.Expr::LitInt(1L)),
      ]),
      on_existing=@ontology.patch_stmt([
        @ontology.patch_state(auth_p, p_st, "p0"),
      ]),
    ),
  )
  let inter_bad = @ontology.InteractionDecl::new(
    "i_kob_bad",
    params=[p4s11_param("id", @ontology.ColumnValueType::Text)],
    actions=[
      @ontology.bind_birth_action(
        "a_kob_bad",
        birth_kob_reentrant,
        id_expr=@ontology.Expr::Param("id"),
      ),
    ],
  )
  let err_bad = p4s11_try_err([
    p4s11_empty_mod(
      "a08_bad",
      [spec_p, spec_c],
      cascade_rules=[r_p_to_c, r_c_to_p],
      interactions=[inter_bad],
    ),
  ])
  assert_true(
    err_bad is Some(@plan.PlanError::ReentrantStateInScc(..)),
    msg="R3-A-08 genuine on_existing back-edge must still raise ReentrantStateInScc",
  )
}

///|
test "r3_a09: validate_derived_expr_purity checks StartsWith types and expr_trivially_fd_by_keys_rec accepts RoundDiv/JsonObject/StartsWith" {
  let (auth_s, _, (s_k_num, s_k_txt, s_bad_der)) = @ontology.define_entity(
    P4A09Src::Witness,
    "p4a09_src",
    fn(m) {
      let kn = m.fact_int("k_num")
      let kt = m.fact_string("k_txt")
      let bd = m.derived_bool("bad_sw")
      (kn, kt, bd)
    },
  )
  let bad_der_decl = auth_s.define_derived(
    s_bad_der,
    @ontology.DerivedDef::SameRowScalar(
      expr=@ontology.Expr::StartsWith(
        expr=@ontology.Expr::TargetCol(
          entity="p4a09_src",
          col=s_k_num.col_name(),
        ),
        prefix=@ontology.Expr::LitString("1"),
      ),
    ),
  )
  let spec_s_bad = auth_s.build_spec(derived=[bad_der_decl])
  let err_sw = p4s11_try_err([p4s11_empty_mod("a09_bad_sw", [spec_s_bad])])
  assert_true(
    err_sw is Some(_),
    msg="R3-A-09 expected compile rejection for non-Text StartsWith in SameRowScalar, got None",
  )

  // KeyedProjection with reducer=None and key-only RoundDiv / JsonObject / StartsWith value_exprs
  let spec_s_ok = auth_s.build_spec()
  let (auth_kp, _, (_kp_kn, _kp_kt, kp_rd, kp_js, kp_sw)) = @ontology.define_entity(
    P4A09Kp::Witness,
    "p4a09_kp",
    fn(m) {
      let kn = m.fact_int("k_num")
      let kt = m.fact_string("k_txt")
      let rd = m.derived_decimal("rd", precision=18, scale=2)
      let js = m.derived_string("js")
      let sw = m.derived_bool("sw")
      (kn, kt, rd, js, sw)
    },
  )
  let d_rd = auth_kp.define_derived(
    kp_rd,
    @ontology.DerivedDef::keyed_projection(
      source_entity="p4a09_src",
      key_cols=ReadOnlyArray::from_array(["k_num", "k_txt"]),
      value_expr=@ontology.Expr::RoundDiv(
        lhs=@ontology.Expr::TargetCol(entity="p4a09_src", col="k_num"),
        rhs=@ontology.Expr::LitInt(2L),
        rounding=@ontology.RoundingMode::HalfUp,
        out_scale=2,
      ),
    ),
  )
  let d_js = auth_kp.define_derived(
    kp_js,
    @ontology.DerivedDef::keyed_projection(
      source_entity="p4a09_src",
      key_cols=ReadOnlyArray::from_array(["k_num", "k_txt"]),
      value_expr=@ontology.Expr::JsonObject(
        fields=ReadOnlyArray::from_array([
          (
            "k",
            @ontology.Expr::TargetCol(
              entity="p4a09_src",
              col=s_k_txt.col_name(),
            ),
          ),
        ]),
      ),
    ),
  )
  let d_sw = auth_kp.define_derived(
    kp_sw,
    @ontology.DerivedDef::keyed_projection(
      source_entity="p4a09_src",
      key_cols=ReadOnlyArray::from_array(["k_num", "k_txt"]),
      value_expr=@ontology.Expr::StartsWith(
        expr=@ontology.Expr::TargetCol(entity="p4a09_src", col="k_txt"),
        prefix=@ontology.Expr::LitString("pre"),
      ),
    ),
  )
  let spec_kp = auth_kp.build_spec(derived=[d_rd, d_js, d_sw])
  let err_kp = p4s11_try_err([
    p4s11_empty_mod("a09_kp_ok", [spec_s_ok, spec_kp]),
  ])
  assert_true(
    err_kp is None,
    msg="R3-A-09 key-only RoundDiv/JsonObject/StartsWith KeyedProjection must compile",
  )
}

///|
test "r3_a10: forbids explicit TransitionStmt::Delete on KeyedProjection host even with Registered/State cols and any entity order" {
  let (auth_s, _, _s_k) = @ontology.define_entity(
    P4A10Src::Witness,
    "p4a10_src",
    fn(m) { m.fact_string("sku") },
  )
  let (auth_kp, _, (_kp_sku, _kp_note, kp_cnt)) = @ontology.define_entity(
    P4A10Kp::Witness,
    "p4a10_kp",
    fn(m) {
      let sku = m.fact_string("sku")
      let note = m.registered_string("note")
      let cnt = m.derived_int("cnt")
      (sku, note, cnt)
    },
  )
  let d_cnt = auth_kp.define_derived(
    kp_cnt,
    @ontology.DerivedDef::keyed_projection(
      source_entity="p4a10_src",
      key_cols=ReadOnlyArray::from_array(["sku"]),
      value_expr=@ontology.Expr::LitInt(1L),
      reducer=Some(@ontology.ProjectionReducer::Count),
    ),
  )
  let spec_s = auth_s.build_spec()
  let spec_kp = auth_kp.build_spec(derived=[d_cnt])
  let tr_del_kp = auth_kp.export_transition(
    "del_kp_host",
    body=@ontology.delete_stmt(auth_kp),
  )
  let inter_del = @ontology.InteractionDecl::new(
    "i_del_kp",
    params=[p4s11_param("id", @ontology.ColumnValueType::Text)],
    actions=[
      @ontology.bind_action(
        "a_del_kp",
        tr_del_kp,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="id",
          scalar=@ontology.ScalarRef::ParamScalar("id"),
          extra_filter=None,
        ),
      ),
    ],
  )
  // Order 1: [spec_s, spec_kp]
  let err1 = p4s11_try_err([
    p4s11_empty_mod("a10_ord1", [spec_s, spec_kp], interactions=[inter_del]),
  ])
  assert_true(
    err1 is Some(@plan.PlanError::DeleteForbidden(..)),
    msg="R3-A-10 expected DeleteForbidden for KeyedProjection host (ord1)",
  )
  // Order 2: [spec_kp, spec_s] (reversed entity declaration order)
  let err2 = p4s11_try_err([
    p4s11_empty_mod("a10_ord2", [spec_kp, spec_s], interactions=[inter_del]),
  ])
  assert_true(
    err2 is Some(@plan.PlanError::DeleteForbidden(..)),
    msg="R3-A-10 expected DeleteForbidden for KeyedProjection host (ord2)",
  )
}

///|
priv enum P4D03Subj {
  Witness
}

///|
priv enum P4D03Ent {
  Witness
}

///|
test "r3_d03: FieldMinter symmetric matrix mints all Public/Personal/Secret/SecretPersonal and Derived types" {
  let (auth_u, ent_u, _) = @ontology.define_entity(
    P4D03Subj::Witness,
    "p4d03_subj",
    fn(m) { m.fact_string("handle") },
  )
  let (auth_e, _, cols) = @ontology.define_entity(
    P4D03Ent::Witness,
    "p4d03_ent",
    fn(m) {
      let uid = m.fact_ref(ent_u, "user_id")
      // Public Fact & Registered
      let fj = m.fact_json("f_json")
      let fb = m.fact_bytes("f_bytes")
      let fv = m.fact_vector("f_vec", dims=4)
      let rb = m.registered_bytes("r_bytes")
      // Personal Fact
      let fpb = m.fact_personal_bytes("fp_bytes", subject_entity="p4d03_subj", subject_path=[
        "user_id",
      ])
      let fpj = m.fact_personal_json("fp_json", subject_entity="p4d03_subj", subject_path=[
        "user_id",
      ])
      let fpt = m.fact_personal_timestamp(
        "fp_ts",
        subject_entity="p4d03_subj",
        subject_path=["user_id"],
      )
      let fpv = m.fact_personal_vector(
        "fp_vec",
        dims=4,
        subject_entity="p4d03_subj",
        subject_path=["user_id"],
      )
      // Secret Fact
      let fsi = m.fact_secret_int("fs_int")
      let fsb = m.fact_secret_bool("fs_bool")
      let fsd = m.fact_secret_decimal("fs_dec", precision=18, scale=2)
      let fst = m.fact_secret_timestamp("fs_ts")
      let fsj = m.fact_secret_json("fs_json")
      let fsby = m.fact_secret_bytes("fs_bytes")
      let fsv = m.fact_secret_vector("fs_vec", dims=4)
      // Secret Registered
      let rsi = m.registered_secret_int("rs_int")
      let rsb = m.registered_secret_bool("rs_bool")
      let rsd = m.registered_secret_decimal("rs_dec", precision=18, scale=2)
      let rst = m.registered_secret_timestamp("rs_ts")
      let rsj = m.registered_secret_json("rs_json")
      let rsby = m.registered_secret_bytes("rs_bytes")
      let rsv = m.registered_secret_vector("rs_vec", dims=4)
      // SecretPersonal Fact vector
      let fspv = m.fact_secret_personal_vector(
        "fsp_vec",
        dims=4,
        subject_entity="p4d03_subj",
        subject_path=["user_id"],
      )
      // Derived across all 4 sensitivities ({timestamp, json, bytes})
      let d_ts = m.derived_timestamp("d_ts")
      let d_js = m.derived_json("d_js")
      let d_by = m.derived_bytes("d_by")
      let dp_ts = m.derived_personal_timestamp(
        "dp_ts",
        subject_entity="p4d03_subj",
        subject_path=["user_id"],
      )
      let dp_js = m.derived_personal_json(
        "dp_js",
        subject_entity="p4d03_subj",
        subject_path=["user_id"],
      )
      let dp_by = m.derived_personal_bytes(
        "dp_by",
        subject_entity="p4d03_subj",
        subject_path=["user_id"],
      )
      let ds_ts = m.derived_secret_timestamp("ds_ts")
      let ds_js = m.derived_secret_json("ds_js")
      let ds_by = m.derived_secret_bytes("ds_by")
      let dsp_ts = m.derived_secret_personal_timestamp(
        "dsp_ts",
        subject_entity="p4d03_subj",
        subject_path=["user_id"],
      )
      let dsp_js = m.derived_secret_personal_json(
        "dsp_js",
        subject_entity="p4d03_subj",
        subject_path=["user_id"],
      )
      let dsp_by = m.derived_secret_personal_bytes(
        "dsp_by",
        subject_entity="p4d03_subj",
        subject_path=["user_id"],
      )
      // Verify *_int personal minters still mint cleanly without is_blob_ref?
      let fpi = m.fact_personal_int("fp_int", subject_entity="p4d03_subj", subject_path=[
        "user_id",
      ])
      let fspi = m.fact_secret_personal_int(
        "fsp_int",
        subject_entity="p4d03_subj",
        subject_path=["user_id"],
      )
      let rspi = m.registered_secret_personal_int(
        "rsp_int",
        subject_entity="p4d03_subj",
        subject_path=["user_id"],
      )
      let _ = (
        uid, fj, fb, fv, rb, fpb, fpj, fpt, fpv, fsi, fsb, fsd, fst, fsj, fsby, fsv,
        rsi, rsb, rsd, rst, rsj, rsby, rsv, fspv, fpi, fspi, rspi,
      )
      (
        d_ts, d_js, d_by, dp_ts, dp_js, dp_by, ds_ts, ds_js, ds_by, dsp_ts, dsp_js,
        dsp_by,
      )
    },
  )
  let (
    d_ts,
    d_js,
    d_by,
    dp_ts,
    dp_js,
    dp_by,
    ds_ts,
    ds_js,
    ds_by,
    dsp_ts,
    dsp_js,
    dsp_by,
  ) = cols
  let spec_u = auth_u.build_spec()
  let spec_e = auth_e.build_spec(derived=[
    auth_e.define_derived(
      d_ts,
      @ontology.DerivedDef::SameRowScalar(expr=@ontology.Expr::LitInt(1L)),
    ),
    auth_e.define_derived(
      d_js,
      @ontology.DerivedDef::SameRowScalar(
        expr=@ontology.Expr::TargetCol(entity="p4d03_ent", col="f_json"),
      ),
    ),
    auth_e.define_derived(
      d_by,
      @ontology.DerivedDef::SameRowScalar(
        expr=@ontology.Expr::TargetCol(entity="p4d03_ent", col="f_bytes"),
      ),
    ),
    auth_e.define_derived(
      dp_ts,
      @ontology.DerivedDef::SameRowScalar(
        expr=@ontology.Expr::TargetCol(entity="p4d03_ent", col="fp_ts"),
      ),
    ),
    auth_e.define_derived(
      dp_js,
      @ontology.DerivedDef::SameRowScalar(
        expr=@ontology.Expr::TargetCol(entity="p4d03_ent", col="fp_json"),
      ),
    ),
    auth_e.define_derived(
      dp_by,
      @ontology.DerivedDef::SameRowScalar(
        expr=@ontology.Expr::TargetCol(entity="p4d03_ent", col="fp_bytes"),
      ),
    ),
    auth_e.define_derived(
      ds_ts,
      @ontology.DerivedDef::SameRowScalar(
        expr=@ontology.Expr::TargetCol(entity="p4d03_ent", col="fs_ts"),
      ),
    ),
    auth_e.define_derived(
      ds_js,
      @ontology.DerivedDef::SameRowScalar(
        expr=@ontology.Expr::TargetCol(entity="p4d03_ent", col="fs_json"),
      ),
    ),
    auth_e.define_derived(
      ds_by,
      @ontology.DerivedDef::SameRowScalar(
        expr=@ontology.Expr::TargetCol(entity="p4d03_ent", col="fs_bytes"),
      ),
    ),
    auth_e.define_derived(
      dsp_ts,
      @ontology.DerivedDef::SameRowScalar(
        expr=@ontology.Expr::TargetCol(entity="p4d03_ent", col="fp_ts"),
      ),
    ),
    auth_e.define_derived(
      dsp_js,
      @ontology.DerivedDef::SameRowScalar(
        expr=@ontology.Expr::TargetCol(entity="p4d03_ent", col="fp_json"),
      ),
    ),
    auth_e.define_derived(
      dsp_by,
      @ontology.DerivedDef::SameRowScalar(
        expr=@ontology.Expr::TargetCol(entity="p4d03_ent", col="fp_bytes"),
      ),
    ),
  ])
  let err = p4s11_try_err([p4s11_empty_mod("d03_ok", [spec_u, spec_e])])
  assert_true(
    err is None,
    msg="R3-D-03 symmetric FieldMinter schema must compile",
  )
}
