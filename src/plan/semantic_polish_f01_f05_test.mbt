///|
/// Regression tests for `M-01-S1` (`F-01` & `F-05`) in `src/plan`:
/// - `F-01`: `PolicyExpr::IsLiveEntity` statically rejects inconsistent `(live_col, live_states)`
///   pairings (`(Some(_), [])` and `(None, non-empty)`) across `PolicySpec`, `caller_policy`,
///   and `caller_guards` with `PlanError::CallerNamedSubjectLivenessForbidden`.
/// - `F-05`: `OrderSpec` static validation rejects unsortable types (`Bytes`, `Json`, `Vector`,
///   `JsonObject`), heterogeneous branch expressions (`IfElse`, `Coalesce`, `Min`, `Max`,
///   `VisibleOr`), and heterogeneous `OrderTypeFamily` declarations across `ActionDecl` and
///   `CascadeRuleDecl` targeting the same `target_ent` (including built-in `"id"` `Text` and
///   `"_version"` `Int64` and reachable `CascadeRuleDecl` `Param`s), while allowing same-family
///   `Int64`/`TimestampMs`/`Decimal`, same-family `Text`, and dynamic `ArgField`.

///|
priv enum SpUser {
  W
}

///|
priv enum SpDoc {
  W
}

///|
priv enum SpSrc {
  W
}

///|
priv enum SpTgt {
  W
}

///|
priv enum SpOther {
  W
}

///|
fn sp_param(
  name : String,
  value_type : @ontology.ColumnValueType,
) -> @ontology.ParamDecl {
  { name, value_type, required: true, }
}

///|
fn sp_compile_err(modules : Array[@ontology.SchemaModule]) -> @plan.PlanError? {
  try {
    let _ = @plan.compile_modules(modules)
    None
  } catch {
    e => Some(e)
  }
}

///|
test "m01_s1_f01_is_live_entity_pairing_plan" {
  let (auth_u, ent_u, u_status) = @ontology.define_entity(
    SpUser::W,
    "sp_f01_user",
    fn(m) {
      m.state_col("status", states=["active", "suspended"], initial_states=[
        "active",
      ])
    },
  )
  let (auth_d, _ent_d, (d_owner, d_title)) = @ontology.define_entity(
    SpDoc::W,
    "sp_f01_doc",
    fn(m) {
      let owner = m.fact_ref(ent_u, "owner_id")
      let title = m.registered_string("title")
      (owner, title)
    },
  )
  let _ = u_status
  let spec_u = auth_u.build_spec()
  let spec_d = auth_d.build_spec()

  let tr_d = auth_d.export_transition(
    "tr_sp_f01_doc",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_d, d_title, @ontology.Expr::LitString("ok")),
    ]),
  )
  let _ = d_owner
  let base_act = @ontology.bind_action(
    "a_sp_f01_doc",
    tr_d,
    match_spec=@ontology.MatchSpec::MatchConst(const_pk="d1"),
  )

  let pol_u_allow = @ontology.PolicySpec::new(
    name="pol_sp_f01_user",
    entity="sp_f01_user",
    mode=@ontology.PolicyMode::Allow,
    predicate=@ontology.PolicyExpr::AllowAll,
  )

  // 1a) PolicySpec: (live_col=Some("status"), live_states=[]) -> MUST reject
  let bad_empty_states = @ontology.policy_is_live_entity(
    subject_entity="sp_f01_user",
    subject_expr=@ontology.Expr::TargetCol(entity="sp_f01_doc", col="owner_id"),
    live_col=Some("status"),
    live_states=[],
  )
  assert_true(
    sp_compile_err([
      @ontology.SchemaModule::new("sp_f01_1a", entities=[spec_u, spec_d], policies=[
        pol_u_allow,
        @ontology.PolicySpec::new(
          name="pol_bad_empty",
          entity="sp_f01_doc",
          mode=@ontology.PolicyMode::Allow,
          predicate=bad_empty_states,
        ),
      ]),
    ])
    is Some(@plan.PlanError::CallerNamedSubjectLivenessForbidden(..)),
    msg="PolicySpec IsLiveEntity(live_col=Some, live_states=[]) must be rejected",
  )

  // 1b) Interaction caller_policy: (live_col=Some("status"), live_states=[]) -> MUST reject
  let bad_caller_empty = @ontology.policy_is_live_entity(
    subject_entity="sp_f01_user",
    subject_expr=@ontology.Expr::CallerId,
    live_col=Some("status"),
    live_states=[],
  )
  assert_true(
    sp_compile_err([
      @ontology.SchemaModule::new(
        "sp_f01_1b",
        entities=[spec_u, spec_d],
        policies=[pol_u_allow],
        interactions=[
          @ontology.InteractionDecl::new(
            "act_bad_caller_empty",
            caller_policy=Some(bad_caller_empty),
            actions=[base_act],
            declassified_cols=[@ontology.ColRef::new("sp_f01_doc", "title")],
          ),
        ],
      ),
    ])
    is Some(@plan.PlanError::CallerNamedSubjectLivenessForbidden(..)),
    msg="caller_policy IsLiveEntity(live_col=Some, live_states=[]) must be rejected",
  )

  // 1c) Interaction caller_guards: (live_col=Some("status"), live_states=[]) -> MUST reject
  assert_true(
    sp_compile_err([
      @ontology.SchemaModule::new(
        "sp_f01_1c",
        entities=[spec_u, spec_d],
        policies=[pol_u_allow],
        interactions=[
          @ontology.InteractionDecl::new(
            "act_bad_guard_empty",
            caller_guards=[("LIVE_GUARD", bad_caller_empty)],
            actions=[base_act],
            declassified_cols=[@ontology.ColRef::new("sp_f01_doc", "title")],
          ),
        ],
      ),
    ])
    is Some(@plan.PlanError::CallerNamedSubjectLivenessForbidden(..)),
    msg="caller_guards IsLiveEntity(live_col=Some, live_states=[]) must be rejected",
  )

  // 2a) PolicySpec: (live_col=None, live_states=["active"]) -> MUST reject
  let bad_none_nonempty = @ontology.policy_is_live_entity(
    subject_entity="sp_f01_user",
    subject_expr=@ontology.Expr::TargetCol(entity="sp_f01_doc", col="owner_id"),
    live_col=None,
    live_states=["active"],
  )
  assert_true(
    sp_compile_err([
      @ontology.SchemaModule::new("sp_f01_2a", entities=[spec_u, spec_d], policies=[
        pol_u_allow,
        @ontology.PolicySpec::new(
          name="pol_bad_none_nonempty",
          entity="sp_f01_doc",
          mode=@ontology.PolicyMode::Allow,
          predicate=bad_none_nonempty,
        ),
      ]),
    ])
    is Some(@plan.PlanError::CallerNamedSubjectLivenessForbidden(..)),
    msg="PolicySpec IsLiveEntity(live_col=None, live_states=['active']) must be rejected",
  )

  // 2b) Interaction caller_policy: (live_col=None, live_states=["active"]) -> MUST reject
  let bad_caller_none_nonempty = @ontology.policy_is_live_entity(
    subject_entity="sp_f01_user",
    subject_expr=@ontology.Expr::CallerId,
    live_col=None,
    live_states=["active"],
  )
  assert_true(
    sp_compile_err([
      @ontology.SchemaModule::new(
        "sp_f01_2b",
        entities=[spec_u, spec_d],
        policies=[pol_u_allow],
        interactions=[
          @ontology.InteractionDecl::new(
            "act_bad_caller_none_nonempty",
            caller_policy=Some(bad_caller_none_nonempty),
            actions=[base_act],
            declassified_cols=[@ontology.ColRef::new("sp_f01_doc", "title")],
          ),
        ],
      ),
    ])
    is Some(@plan.PlanError::CallerNamedSubjectLivenessForbidden(..)),
    msg="caller_policy IsLiveEntity(live_col=None, live_states=['active']) must be rejected",
  )

  // 3) Positive controls: (Some("status"), ["active"]) and (None, []) MUST compile
  let good_with_col = @ontology.policy_is_live_entity(
    subject_entity="sp_f01_user",
    subject_expr=@ontology.Expr::TargetCol(entity="sp_f01_doc", col="owner_id"),
    live_col=Some("status"),
    live_states=["active"],
  )
  let good_no_col = @ontology.policy_is_live_entity(
    subject_entity="sp_f01_user",
    subject_expr=@ontology.Expr::CallerId,
    live_col=None,
    live_states=[],
  )
  let _ = @plan.compile_modules([
    @ontology.SchemaModule::new("sp_f01_ok_pol", entities=[spec_u, spec_d], policies=[
      pol_u_allow,
      @ontology.PolicySpec::new(
        name="pol_ok_doc",
        entity="sp_f01_doc",
        mode=@ontology.PolicyMode::Allow,
        predicate=good_with_col,
      ),
    ]),
  ])
  let _ = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "sp_f01_ok_caller",
      entities=[spec_u, spec_d],
      policies=[
        pol_u_allow,
        @ontology.PolicySpec::new(
          name="pol_d_all",
          entity="sp_f01_doc",
          mode=@ontology.PolicyMode::Allow,
          predicate=@ontology.PolicyExpr::AllowAll,
        ),
      ],
      interactions=[
        @ontology.InteractionDecl::new(
          "act_ok",
          caller_policy=Some(good_no_col),
          actions=[base_act],
        ),
      ],
    ),
  ])
}

///|
test "m01_s1_f05_order_spec_static_family_plan" {
  let (auth_s, ent_s, (_s_tag, _s_amt, _s_meta, _s_flag)) = @ontology.define_entity(
    SpSrc::W,
    "sp_f05_src",
    fn(m) {
      let tag = m.registered_string("tag")
      let amt = m.registered_decimal("amt", precision=10, scale=2)
      let meta = m.registered_json("meta", nullable=true)
      let flag = m.registered_bool("flag")
      (tag, amt, meta, flag)
    },
  )
  let (
    auth_t,
    _ent_t,
    (t_val, _t_seq, _t_ts, _t_dec, _t_tag, _t_flag, _t_meta, _t_raw, _t_vec),
  ) = @ontology.define_entity(SpTgt::W, "sp_f05_tgt", fn(m) {
    let val = m.registered_int("val")
    let seq = m.registered_int("seq")
    let ts = m.registered_timestamp("ts")
    let dec = m.registered_decimal("dec", precision=12, scale=2)
    let tag = m.registered_string("tag")
    let flag = m.registered_bool("flag")
    let meta = m.registered_json("meta", nullable=true)
    let raw = m.registered_bytes("raw", nullable=true)
    let vec = m.registered_vector("vec", dims=3, nullable=true)
    (val, seq, ts, dec, tag, flag, meta, raw, vec)
  })
  let (auth_o, _ent_o, (o_val, _o_tag)) = @ontology.define_entity(
    SpOther::W,
    "sp_f05_other",
    fn(m) { (m.registered_int("val"), m.registered_string("tag")) },
  )

  let spec_s = auth_s.build_spec()
  let spec_t = auth_t.build_spec()
  let spec_o = auth_o.build_spec()

  let b_s = auth_s.export_birth(
    "b_sp_f05_s",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_s, _s_tag, @ontology.Expr::LitString("a")),
      @ontology.birth_set(
        auth_s,
        _s_amt,
        @ontology.Expr::LitDecimal(unscaled="100", scale=2),
      ),
      @ontology.birth_set(auth_s, _s_meta, @ontology.Expr::LitNull),
      @ontology.birth_set(auth_s, _s_flag, @ontology.Expr::LitBool(true)),
    ]),
  )
  let tr_t = auth_t.export_transition(
    "tr_sp_f05_t",
    body=@ontology.patch_stmt([
      @ontology.patch_add(auth_t, t_val, @ontology.Expr::LitInt(1L)),
    ]),
  )
  let tr_o = auth_o.export_transition(
    "tr_sp_f05_o",
    body=@ontology.patch_stmt([
      @ontology.patch_add(auth_o, o_val, @ontology.Expr::LitInt(1L)),
    ]),
  )

  let root_born_s = @ontology.InteractionDecl::new(
    "born_s",
    params=[
      sp_param("txt_p", @ontology.ColumnValueType::Text),
      sp_param("json_p", @ontology.ColumnValueType::Json),
    ],
    actions=[
      @ontology.bind_birth_action(
        "a_b_s",
        b_s,
        id_expr=@ontology.Expr::LitString("s1"),
      ),
    ],
  )

  // 1a) Unsortable TargetColOrder: Json, Bytes, Vector -> MUST reject with CompileNeedsOrder
  for col_name in ["meta", "raw", "vec"] {
    let mod = @ontology.SchemaModule::new(
      "sp_f05_unsort_\{col_name}",
      entities=[spec_t],
      interactions=[
        @ontology.InteractionDecl::new("act_u", actions=[
          @ontology.bind_action(
            "a_u",
            tr_t,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="t1"),
            order=Some(@ontology.OrderSpec::TargetColOrder(col=col_name)),
          ),
        ]),
      ],
    )
    assert_true(
      sp_compile_err([mod]) is Some(@plan.PlanError::CompileNeedsOrder(..)),
      msg="TargetColOrder(\{col_name}) must be rejected as unsortable",
    )
  }

  // 1b) Unsortable CauseColOrder(Json), ArgOrder(JsonObject), ArgOrder(Param(Json)) on action & cascade
  assert_true(
    sp_compile_err([
      @ontology.SchemaModule::new(
        "sp_f05_cause_json",
        entities=[spec_s, spec_t],
        interactions=[root_born_s],
        cascade_rules=[
          @ontology.bind_transition_on_born(
            "c_cause_json",
            ent_s,
            tr_t,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="t1"),
            order=Some(@ontology.OrderSpec::CauseColOrder(col="meta")),
          ),
        ],
      ),
    ])
    is Some(@plan.PlanError::CompileNeedsOrder(..)),
    msg="CauseColOrder(Json) must be rejected",
  )

  assert_true(
    sp_compile_err([
      @ontology.SchemaModule::new("sp_f05_arg_json_obj", entities=[spec_t], interactions=[
        @ontology.InteractionDecl::new("act_jobj", actions=[
          @ontology.bind_action(
            "a_jobj",
            tr_t,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="t1"),
            order=Some(
              @ontology.OrderSpec::ArgOrder(
                expr=@ontology.expr_json_object([
                  ("k", @ontology.Expr::LitInt(1L)),
                ]),
              ),
            ),
          ),
        ]),
      ]),
    ])
    is Some(@plan.PlanError::CompileNeedsOrder(..)),
    msg="ArgOrder(JsonObject) must be rejected",
  )

  assert_true(
    sp_compile_err([
      @ontology.SchemaModule::new(
        "sp_f05_cascade_param_json",
        entities=[spec_s, spec_t],
        interactions=[root_born_s],
        cascade_rules=[
          @ontology.bind_transition_on_born(
            "c_param_json",
            ent_s,
            tr_t,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="t1"),
            order=Some(
              @ontology.OrderSpec::ArgOrder(
                expr=@ontology.Expr::Param("json_p"),
              ),
            ),
          ),
        ],
      ),
    ])
    is Some(@plan.PlanError::CompileNeedsOrder(..)),
    msg="reachable CascadeRuleDecl ArgOrder(Param(Json)) must be rejected",
  )

  // 2) Heterogeneous branch expressions inside a single ArgOrder (IfElse, Coalesce, Min, Max, VisibleOr)
  let bad_branch_exprs : Array[(String, @ontology.Expr)] = [
    (
      "ifelse",
      @ontology.Expr::IfElse(
        cond=@ontology.Expr::LitBool(true),
        then_expr=@ontology.Expr::LitInt(1L),
        else_expr=@ontology.Expr::LitString("a"),
      ),
    ),
    (
      "coalesce",
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Coalesce,
        @ontology.Expr::TargetCol(entity="sp_f05_tgt", col="seq"),
        @ontology.Expr::LitString("a"),
      ),
    ),
    (
      "min",
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Min,
        @ontology.Expr::TargetCol(entity="sp_f05_tgt", col="seq"),
        @ontology.Expr::LitString("a"),
      ),
    ),
    (
      "max",
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Max,
        @ontology.Expr::TargetCol(entity="sp_f05_tgt", col="seq"),
        @ontology.Expr::LitBool(true),
      ),
    ),
    (
      "visible_or",
      @ontology.Expr::VisibleOr(
        col_expr=@ontology.Expr::TargetCol(entity="sp_f05_tgt", col="seq"),
        fallback=@ontology.Expr::LitString("fallback"),
      ),
    ),
  ]
  for pair in bad_branch_exprs {
    let (label, expr) = pair
    assert_true(
      sp_compile_err([
        @ontology.SchemaModule::new(
          "sp_f05_branch_\{label}",
          entities=[spec_t],
          interactions=[
            @ontology.InteractionDecl::new("act_br", actions=[
              @ontology.bind_action(
                "a_br",
                tr_t,
                match_spec=@ontology.MatchSpec::MatchConst(const_pk="t1"),
                order=Some(@ontology.OrderSpec::ArgOrder(expr~)),
              ),
            ]),
          ],
        ),
      ])
      is Some(@plan.PlanError::CompileNeedsOrder(..)),
      msg="heterogeneous ArgOrder branch (\{label}) must be rejected",
    )
  }

  // 3a) Same target_ent mixing Numeric (ConstOrder) + Text (CauseColOrder) -> MUST reject
  assert_true(
    sp_compile_err([
      @ontology.SchemaModule::new(
        "sp_f05_mix_num_txt",
        entities=[spec_s, spec_t],
        interactions=[
          @ontology.InteractionDecl::new("act_num", actions=[
            @ontology.bind_action(
              "a_num",
              tr_t,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="t1"),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
            ),
          ]),
        ],
        cascade_rules=[
          @ontology.bind_transition_on_born(
            "c_txt",
            ent_s,
            tr_t,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="t1"),
            order=Some(@ontology.OrderSpec::CauseColOrder(col="tag")),
          ),
        ],
      ),
    ])
    is Some(@plan.PlanError::CompileNeedsOrder(..)),
    msg="same target_ent mixing ConstOrder (Numeric) and CauseColOrder(Text) must be rejected",
  )

  // 3b) Same target_ent mixing built-in TargetColOrder("id") (Text) and TargetColOrder("_version") (Numeric) -> MUST reject (N-03)
  assert_true(
    sp_compile_err([
      @ontology.SchemaModule::new("sp_f05_mix_id_ver", entities=[spec_t], interactions=[
        @ontology.InteractionDecl::new("act_id_ver", actions=[
          @ontology.bind_action(
            "a_id",
            tr_t,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="t1"),
            order=Some(@ontology.OrderSpec::TargetColOrder(col="id")),
          ),
          @ontology.bind_action(
            "a_ver",
            tr_t,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="t1"),
            order=Some(@ontology.OrderSpec::TargetColOrder(col="_version")),
          ),
        ]),
      ]),
    ])
    is Some(@plan.PlanError::CompileNeedsOrder(..)),
    msg="same target_ent mixing TargetColOrder('id') (Text) and TargetColOrder('_version') (Numeric) must be rejected",
  )

  // 3c) Same target_ent mixing Bool and Numeric -> MUST reject
  assert_true(
    sp_compile_err([
      @ontology.SchemaModule::new(
        "sp_f05_mix_bool_num",
        entities=[spec_s, spec_t],
        interactions=[
          @ontology.InteractionDecl::new("act_bool", actions=[
            @ontology.bind_action(
              "a_bool",
              tr_t,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="t1"),
              order=Some(@ontology.OrderSpec::TargetColOrder(col="flag")),
            ),
          ]),
        ],
        cascade_rules=[
          @ontology.bind_transition_on_born(
            "c_num",
            ent_s,
            tr_t,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="t1"),
            order=Some(@ontology.OrderSpec::ConstOrder(1L)),
          ),
        ],
      ),
    ])
    is Some(@plan.PlanError::CompileNeedsOrder(..)),
    msg="same target_ent mixing Bool and Numeric OrderSpec must be rejected",
  )

  // 3d) Same target_ent mixing Action ConstOrder(Numeric) + Reachable Cascade ArgOrder(Param(Text)) -> MUST reject
  assert_true(
    sp_compile_err([
      @ontology.SchemaModule::new(
        "sp_f05_mix_cascade_param_txt",
        entities=[spec_s, spec_t],
        interactions=[
          root_born_s,
          @ontology.InteractionDecl::new("act_num2", actions=[
            @ontology.bind_action(
              "a_num2",
              tr_t,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="t1"),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
            ),
          ]),
        ],
        cascade_rules=[
          @ontology.bind_transition_on_born(
            "c_param_txt",
            ent_s,
            tr_t,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="t1"),
            order=Some(
              @ontology.OrderSpec::ArgOrder(expr=@ontology.Expr::Param("txt_p")),
            ),
          ),
        ],
      ),
    ])
    is Some(@plan.PlanError::CompileNeedsOrder(..)),
    msg="same target_ent mixing Action Numeric and reachable Cascade Param(Text) must be rejected",
  )

  // 4) Positive controls:
  //    - Numeric family combining ConstOrder + TimestampMs + Decimal + _version + dynamic ArgField on sp_f05_tgt
  //    - Separate target_ent sp_f05_other using Text family (TargetColOrder("id") + CauseColOrder("tag"))
  assert_true(
    sp_compile_err([
      @ontology.SchemaModule::new(
        "sp_f05_ok_homog",
        entities=[spec_s, spec_t, spec_o],
        interactions=[
          root_born_s,
          @ontology.InteractionDecl::new("act_ok_num", actions=[
            @ontology.bind_action(
              "a_const",
              tr_t,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="t1"),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
            ),
            @ontology.bind_action(
              "a_ts",
              tr_t,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="t1"),
              order=Some(@ontology.OrderSpec::TargetColOrder(col="ts")),
            ),
            @ontology.bind_action(
              "a_ver",
              tr_t,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="t1"),
              order=Some(@ontology.OrderSpec::TargetColOrder(col="_version")),
            ),
            @ontology.bind_action(
              "a_dyn",
              tr_t,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="t1"),
              order=Some(
                @ontology.OrderSpec::ArgOrder(
                  expr=@ontology.Expr::ArgField("prio"),
                ),
              ),
              is_batch=true,
            ),
            @ontology.bind_action(
              "a_other_id",
              tr_o,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="o1"),
              order=Some(@ontology.OrderSpec::TargetColOrder(col="id")),
            ),
          ]),
        ],
        cascade_rules=[
          @ontology.bind_transition_on_born(
            "c_dec",
            ent_s,
            tr_t,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="t1"),
            order=Some(@ontology.OrderSpec::CauseColOrder(col="amt")),
          ),
          @ontology.bind_transition_on_born(
            "c_other_tag",
            ent_s,
            tr_o,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="o1"),
            order=Some(@ontology.OrderSpec::CauseColOrder(col="tag")),
          ),
        ],
      ),
    ])
    is None,
    msg="homogeneous Numeric (Int64/TimestampMs/Decimal/_version/ArgField) on tgt and Text (id/tag) on other must compile",
  )
}
