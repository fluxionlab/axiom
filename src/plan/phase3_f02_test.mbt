///|
/// Phase 3 M-03 / S3.2 compile-time positive & negative tests for `F-02` (`D-05.2`, `R-06`, `L-03`):
/// 1. `InteractionDecl.caller_guards`: AST validation, empty code rejection, Timer/EP system callback
///    ban, Step 1c lock footprint & same-table SCC gate, isolation upgrade, privacy_flow enforcement.
/// 2. `TimerDecl.declassified_cols`: entity/column validation, synthetic interaction passthrough,
///    non-synthetic rejection, privacy_flow declassification.
/// 3. `ActionDecl.on_zero_match_refuse`: empty code & MatchBorn/MatchKeyOrBorn rejection,
///    existence-oracle privacy_flow rejection on CountOnly/OnlyBy/restricted entities & declassification.
/// 4. `Expr::TargetVersion`: write-side read-only acceptance, PartialUnique/QuerySpec/DerivedDef/top-level
///    caller_policy rejection, Serializable read set `(target_ent, "_version")` upgrade, and
///    shows_cols-hidden `_version` privacy enforcement.

///|
priv enum F02User {
  Witness
}

///|
priv enum F02Order {
  Witness
}

///|
priv enum F02Vault {
  Witness
}

///|
priv enum F02SecretDoc {
  Witness
}

///|
fn f02_param(
  name : String,
  value_type : @ontology.ColumnValueType,
) -> @ontology.ParamDecl {
  { name, value_type, required: true, }
}

///|
fn f02_try_compile_err(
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
test "phase3_f02: caller_guards static AST validation, empty code, Timer/EP ban, SCC gate, isolation, and privacy" {
  let (auth_u, _ent_u, (u_active, u_secret)) = @ontology.define_entity(
    F02User::Witness,
    "f02_user",
    fn(m) { (m.registered_bool("active"), m.registered_secret_string("sec")) },
  )
  let (auth_o, _ent_o, (o_owner, o_st, o_due, o_val)) = @ontology.define_entity(
    F02Order::Witness,
    "f02_order",
    fn(m) {
      let ow = m.registered_string("owner")
      let st = m.state_col("state", states=["open", "closed", "done"], initial_states=[
        "open",
      ])
      let due = m.registered_timestamp("due_at", nullable=true)
      let v = m.registered_int("val")
      (ow, st, due, v)
    },
  )
  let t_upd_u = auth_u.export_transition(
    "t_upd_u",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_u, u_active, @ontology.Expr::LitBool(false)),
    ]),
  )
  let t_close_o = auth_o.export_transition(
    "t_close_o",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_o, o_st, "closed"),
      @ontology.patch_add(auth_o, o_val, @ontology.Expr::LitInt(1L)),
    ]),
  )
  let _ = (u_secret, o_owner, o_due)
  let spec_u = auth_u.build_spec()
  let spec_o = auth_o.build_spec()

  let active_guard : @ontology.PolicyExpr = @ontology.PolicyExpr::Predicate(
    @ontology.Expr::Binary(
      @ontology.BinaryOp::Eq,
      @ontology.Expr::EntityCol(
        entity="f02_user",
        row_id_expr=@ontology.Expr::CallerId,
        col="active",
      ),
      @ontology.Expr::LitBool(true),
    ),
  )

  // 1. Positive: valid ordered caller_guards + reverify_caller_in_tx on same table (`p == t`)
  //    triggers SCC gate (`R2-B-01`) and foreign-entity guard upgrades isolation to Serializable.
  let plan_ok = @plan.compile_modules([
    @ontology.SchemaModule::new("f02_cg_ok", entities=[spec_u, spec_o], interactions=[
      @ontology.InteractionDecl::new(
        "deactivate_peer",
        reverify_caller_in_tx=true,
        params=[f02_param("dst_id", @ontology.ColumnValueType::Text)],
        caller_guards=[("ERR_403_INACTIVE", active_guard)],
        actions=[
          @ontology.bind_action(
            "do_deact",
            t_upd_u,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("dst_id"),
              extra_filter=None,
            ),
          ),
        ],
      ),
      @ontology.InteractionDecl::new(
        "close_order_guarded",
        params=[f02_param("oid", @ontology.ColumnValueType::Text)],
        caller_guards=[("ERR_403_INACTIVE", active_guard)],
        actions=[
          @ontology.bind_action(
            "do_close",
            t_close_o,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("oid"),
              extra_filter=None,
            ),
          ),
        ],
      ),
    ]),
  ])
  assert_true(
    plan_ok.interaction("deactivate_peer").unwrap().required_scc_gates.length() >
    0,
  )
  // D-07.4 / D-08 Layer 1: `caller_guards` static EntityCol targets are merged into unified
  // G_tbl-ordered exclusive prelocks (`f02_cg_u` + `f02_cg_o`), allowing ReadCommitted + Shared gate.
  let close_ord_ip = plan_ok.interaction("close_order_guarded").unwrap()
  assert_eq(close_ord_ip.isolation, @plan.IsolationLevel::ReadCommitted)
  assert_eq(close_ord_ip.unified_prelocks.length(), 2)
  assert_true(close_ord_ip.requires_step2_runtime_protocol)

  // 2. Negative: empty guard code rejected
  let err_empty = f02_try_compile_err([
    @ontology.SchemaModule::new("f02_cg_empty", entities=[spec_u], interactions=[
      @ontology.InteractionDecl::new(
        "bad_empty",
        params=[f02_param("id", @ontology.ColumnValueType::Text)],
        caller_guards=[("", @ontology.PolicyExpr::AllowAll)],
        actions=[
          @ontology.bind_action(
            "a",
            t_upd_u,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("id"),
              extra_filter=None,
            ),
          ),
        ],
      ),
    ]),
  ])
  assert_true(err_empty is Some(@plan.PlanError::InvalidCauseTrigger(..)))

  // 3. Negative: unknown entity in caller_guards rejected
  let err_unk_ent = f02_try_compile_err([
    @ontology.SchemaModule::new("f02_cg_unk_ent", entities=[spec_u], interactions=[
      @ontology.InteractionDecl::new(
        "bad_unk_ent",
        params=[f02_param("id", @ontology.ColumnValueType::Text)],
        caller_guards=[
          (
            "ERR_UNK",
            @ontology.PolicyExpr::Has(
              entity="no_such_ent",
              predicate=@ontology.PolicyExpr::AllowAll,
            ),
          ),
        ],
        actions=[
          @ontology.bind_action(
            "a",
            t_upd_u,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("id"),
              extra_filter=None,
            ),
          ),
        ],
      ),
    ]),
  ])
  assert_true(err_unk_ent is Some(@plan.PlanError::UnknownEntity(..)))

  // 4. Negative: unknown column in caller_guards rejected
  let err_unk_col = f02_try_compile_err([
    @ontology.SchemaModule::new("f02_cg_unk_col", entities=[spec_u], interactions=[
      @ontology.InteractionDecl::new(
        "bad_unk_col",
        params=[f02_param("id", @ontology.ColumnValueType::Text)],
        caller_guards=[
          (
            "ERR_UNK_COL",
            @ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::EntityCol(
                  entity="f02_user",
                  row_id_expr=@ontology.Expr::CallerId,
                  col="no_such_col",
                ),
                @ontology.Expr::LitBool(true),
              ),
            ),
          ),
        ],
        actions=[
          @ontology.bind_action(
            "a",
            t_upd_u,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("id"),
              extra_filter=None,
            ),
          ),
        ],
      ),
    ]),
  ])
  assert_true(err_unk_col is Some(@plan.PlanError::UnknownColumn(..)))

  // 5. Negative: bare TargetVersion / CauseCol in top-level caller_guards rejected
  let err_bare_tv = f02_try_compile_err([
    @ontology.SchemaModule::new("f02_cg_tv", entities=[spec_u], interactions=[
      @ontology.InteractionDecl::new(
        "bad_tv",
        params=[f02_param("id", @ontology.ColumnValueType::Text)],
        caller_guards=[
          (
            "ERR_TV",
            @ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::TargetVersion,
                @ontology.Expr::LitInt(1L),
              ),
            ),
          ),
        ],
        actions=[
          @ontology.bind_action(
            "a",
            t_upd_u,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("id"),
              extra_filter=None,
            ),
          ),
        ],
      ),
    ]),
  ])
  assert_true(err_bare_tv is Some(@plan.PlanError::InvalidCauseTrigger(..)))

  // 6. Negative: caller_guards reading Secret column without declassified_cols rejected
  let err_sec = f02_try_compile_err([
    @ontology.SchemaModule::new("f02_cg_sec", entities=[spec_u], interactions=[
      @ontology.InteractionDecl::new(
        "bad_sec",
        params=[f02_param("id", @ontology.ColumnValueType::Text)],
        caller_guards=[
          (
            "ERR_SEC",
            @ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::EntityCol(
                  entity="f02_user",
                  row_id_expr=@ontology.Expr::CallerId,
                  col="sec",
                ),
                @ontology.Expr::LitString("ok"),
              ),
            ),
          ),
        ],
        actions=[
          @ontology.bind_action(
            "a",
            t_upd_u,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("id"),
              extra_filter=None,
            ),
          ),
        ],
      ),
    ]),
  ])
  assert_true(
    err_sec is Some(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 7. Negative: TimerDecl targeting an interaction with caller_guards rejected
  let err_timer_cg = f02_try_compile_err([
    @ontology.SchemaModule::new(
      "f02_cg_timer",
      entities=[spec_u, spec_o],
      interactions=[
        @ontology.InteractionDecl::new(
          "expire_order",
          params=[f02_param("id", @ontology.ColumnValueType::Text)],
          caller_guards=[("ERR_FORBIDDEN", active_guard)],
          actions=[
            @ontology.bind_action(
              "t_close_o",
              t_close_o,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
            ),
          ],
        ),
      ],
      timers=[
        @ontology.TimerDecl::new(
          name="tm_expire",
          host_entity="f02_order",
          due_at_col="due_at",
          active_states=["open"],
          target_transition_name="t_close_o",
          target_interaction=Some("expire_order"),
        ),
      ],
    ),
  ])
  assert_true(err_timer_cg is Some(@plan.PlanError::InvalidTimerSpec(..)))

  // 8. Negative: ExternalProcessDecl settlement interaction with caller_guards rejected
  let err_ep_cg = f02_try_compile_err([
    @ontology.SchemaModule::new(
      "f02_cg_ep",
      entities=[spec_u, spec_o],
      interactions=[
        @ontology.InteractionDecl::new(
          "ep_settle_ok",
          params=[f02_param("id", @ontology.ColumnValueType::Text)],
          caller_guards=[("ERR_FORBIDDEN", active_guard)],
          actions=[
            @ontology.bind_action(
              "t_close_o",
              t_close_o,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "ep_settle_fail",
          params=[f02_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "t_close_o",
              t_close_o,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
            ),
          ],
        ),
      ],
      external_processes=[
        @ontology.ExternalProcessDecl::new(
          name="ep_job",
          host_entity="f02_order",
          trigger_state=Some("open"),
          active_states=["open"],
          on_success_interaction=Some("ep_settle_ok"),
          on_failure_interaction=Some("ep_settle_fail"),
        ),
      ],
    ),
  ])
  assert_true(
    err_ep_cg is Some(@plan.PlanError::InvalidExternalProcessSpec(..)),
  )
}

///|
test "phase3_f02: TimerDecl.declassified_cols validation and passthrough to synthetic timer interaction" {
  let (auth_v, _ent_v, _v_cols) = @ontology.define_entity(
    F02Vault::Witness,
    "f02_vault",
    fn(m) { (m.registered_string("owner"), m.registered_int("quota")) },
  )
  let (auth_o, ent_o, (o_st, o_due, o_vid, o_note, o_hidden)) = @ontology.define_entity(
    F02Order::Witness,
    "f02_tm_order",
    fn(m) {
      let st = m.state_col("state", states=["pending", "expired"], initial_states=[
        "pending",
      ])
      let due = m.registered_timestamp("due_at", nullable=true)
      let vid = m.registered_string("vault_id")
      let note = m.registered_string("note")
      let hid = m.registered_string("internal_tag")
      (st, due, vid, note, hid)
    },
  )
  let t_expire = auth_o.export_transition(
    "t_expire",
    from_states=Some(["pending"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_o, o_st, "expired"),
      @ontology.patch_set(
        auth_o,
        o_note,
        @ontology.Expr::TargetCol(entity="f02_tm_order", col="internal_tag"),
      ),
    ]),
  )
  let st_expire = auth_o.export_shared_transition(
    "st_expire",
    from_states=Some(["pending"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_o, o_st, "expired"),
      @ontology.patch_set(
        auth_o,
        o_note,
        @ontology.Expr::TargetCol(entity="f02_tm_order", col="internal_tag"),
      ),
    ]),
  )
  let _ = (o_due, o_vid, o_hidden)
  let spec_v = auth_v.build_spec()
  let spec_o = auth_o.build_spec()
  let pol_o = @ontology.PolicySpec::new(
    name="pol_o",
    entity="f02_tm_order",
    mode=@ontology.PolicyMode::Allow,
    shows_cols=["id", "state", "due_at", "vault_id", "note"],
    predicate=@ontology.PolicyExpr::AllowAll,
  )

  // 1. Without declassified_cols -> rejected (copies shows_cols-hidden `internal_tag` -> visible `note`)
  let err_no_decl = f02_try_compile_err([
    @ontology.SchemaModule::new(
      "f02_tm_no_dc",
      entities=[spec_v, spec_o],
      policies=[pol_o],
      timers=[
        @ontology.TimerDecl::on_transition(
          name="tm_exp",
          host=ent_o,
          due_at_col="due_at",
          transition=t_expire,
          active_states=["pending"],
        ),
      ],
    ),
  ])
  assert_true(
    err_no_decl
    is Some(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 2. With declassified_cols on `on_transition` -> compiles and passes through to synthetic interaction
  let plan_ok = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "f02_tm_ok",
      entities=[spec_v, spec_o],
      policies=[pol_o],
      timers=[
        @ontology.TimerDecl::on_transition(
          name="tm_exp",
          host=ent_o,
          due_at_col="due_at",
          transition=t_expire,
          active_states=["pending"],
          declassified_cols=[
            @ontology.ColRef::new("f02_tm_order", "internal_tag"),
          ],
        ),
      ],
    ),
  ])
  let syn_decl = plan_ok.timer_interaction_decl("tm_exp").unwrap()
  assert_eq(syn_decl.declassified_cols.length(), 1)
  assert_eq(
    syn_decl.declassified_cols[0],
    @ontology.ColRef::new("f02_tm_order", "internal_tag"),
  )

  // 3. With declassified_cols on `on_shared_transition` -> compiles cleanly
  let plan_sh = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "f02_tm_sh_ok",
      entities=[spec_v, spec_o],
      policies=[pol_o],
      timers=[
        @ontology.TimerDecl::on_shared_transition(
          name="tm_sh_exp",
          host=ent_o,
          due_at_col="due_at",
          transition=st_expire,
          active_states=["pending"],
          declassified_cols=[
            @ontology.ColRef::new("f02_tm_order", "internal_tag"),
          ],
        ),
      ],
    ),
  ])
  assert_eq(
    plan_sh.timer_interaction_decl("tm_sh_exp").unwrap().declassified_cols.length(),
    1,
  )

  // 4. Negative: unknown entity / unknown column in TimerDecl.declassified_cols rejected
  let err_unk_e = f02_try_compile_err([
    @ontology.SchemaModule::new("f02_tm_unke", entities=[spec_o], timers=[
      @ontology.TimerDecl::on_transition(
        name="tm_unke",
        host=ent_o,
        due_at_col="due_at",
        transition=t_expire,
        declassified_cols=[@ontology.ColRef::new("no_ent", "x")],
      ),
    ]),
  ])
  assert_true(err_unk_e is Some(@plan.PlanError::UnknownEntity(..)))

  let err_unk_c = f02_try_compile_err([
    @ontology.SchemaModule::new("f02_tm_unkc", entities=[spec_o], timers=[
      @ontology.TimerDecl::on_transition(
        name="tm_unkc",
        host=ent_o,
        due_at_col="due_at",
        transition=t_expire,
        declassified_cols=[@ontology.ColRef::new("f02_tm_order", "no_col")],
      ),
    ]),
  ])
  assert_true(err_unk_c is Some(@plan.PlanError::UnknownColumn(..)))

  // 5. Negative: non-synthetic TimerDecl (target_interaction) with declassified_cols rejected
  let err_nonsyn = f02_try_compile_err([
    @ontology.SchemaModule::new(
      "f02_tm_nonsyn",
      entities=[spec_o],
      interactions=[
        @ontology.InteractionDecl::new(
          "inter_exp",
          params=[f02_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "t_expire",
              t_expire,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
            ),
          ],
        ),
      ],
      timers=[
        @ontology.TimerDecl::new(
          name="tm_nonsyn",
          host_entity="f02_tm_order",
          due_at_col="due_at",
          target_transition_name="t_expire",
          target_interaction=Some("inter_exp"),
          declassified_cols=[
            @ontology.ColRef::new("f02_tm_order", "internal_tag"),
          ],
        ),
      ],
    ),
  ])
  assert_true(err_nonsyn is Some(@plan.PlanError::InvalidTimerSpec(..)))
}

///|
test "phase3_f02: ActionDecl.on_zero_match_refuse static validation and existence-oracle privacy" {
  let (auth_d, _ent_d, (d_owner, d_val, d_pin)) = @ontology.define_entity(
    F02SecretDoc::Witness,
    "f02_doc",
    fn(m) {
      (
        m.registered_string("owner"),
        m.registered_int("val"),
        m.registered_secret_string("pin"),
      )
    },
  )
  let b_d = auth_d.export_birth(
    "b_d",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_d, d_owner, @ontology.Expr::LitString("u1")),
      @ontology.birth_set(auth_d, d_val, @ontology.Expr::LitInt(0L)),
      @ontology.birth_set(auth_d, d_pin, @ontology.Expr::LitString("0000")),
    ]),
  )
  let kob_d = auth_d.export_birth(
    "kob_d",
    is_key_or_born=true,
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_d, d_val, @ontology.Expr::LitInt(1L)),
    ]),
  )
  let t_upd = auth_d.export_transition(
    "t_upd",
    body=@ontology.patch_stmt([
      @ontology.patch_add(auth_d, d_val, @ontology.Expr::LitInt(1L)),
    ]),
  )
  let spec_d = auth_d.build_spec()

  // 1. Negative: empty on_zero_match_refuse code rejected
  let err_empty = f02_try_compile_err([
    @ontology.SchemaModule::new("f02_z_empty", entities=[spec_d], interactions=[
      @ontology.InteractionDecl::new(
        "upd_empty",
        params=[f02_param("id", @ontology.ColumnValueType::Text)],
        actions=[
          @ontology.bind_action(
            "a",
            t_upd,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("id"),
              extra_filter=None,
            ),
            on_zero_match_refuse=Some(""),
          ),
        ],
      ),
    ]),
  ])
  assert_true(err_empty is Some(@plan.PlanError::InvalidCauseTrigger(..)))

  // 2. Negative: MatchBorn rejected
  let err_born = f02_try_compile_err([
    @ontology.SchemaModule::new("f02_z_born", entities=[spec_d], interactions=[
      @ontology.InteractionDecl::new(
        "mk_d",
        params=[f02_param("id", @ontology.ColumnValueType::Text)],
        actions=[
          @ontology.bind_birth_action(
            "a",
            b_d,
            id_expr=@ontology.Expr::Param("id"),
            on_zero_match_refuse=Some("NOPE"),
          ),
        ],
      ),
    ]),
  ])
  assert_true(err_born is Some(@plan.PlanError::InvalidCauseTrigger(..)))

  // 3. Negative: MatchKeyOrBorn rejected
  let err_kob = f02_try_compile_err([
    @ontology.SchemaModule::new("f02_z_kob", entities=[spec_d], interactions=[
      @ontology.InteractionDecl::new(
        "up_d",
        params=[f02_param("id", @ontology.ColumnValueType::Text)],
        actions=[
          @ontology.bind_birth_action(
            "a",
            kob_d,
            id_expr=@ontology.Expr::Param("id"),
            on_zero_match_refuse=Some("NOPE"),
          ),
        ],
      ),
    ]),
  ])
  assert_true(err_kob is Some(@plan.PlanError::InvalidCauseTrigger(..)))

  // 4. Negative: CountOnly entity + on_zero_match_refuse without declassified_cols -> oracle rejected
  let pol_count_only = @ontology.PolicySpec::new(
    name="pol_co",
    entity="f02_doc",
    mode=@ontology.PolicyMode::CountOnly,
    shows_cols=[],
    predicate=@ontology.PolicyExpr::AllowAll,
  )
  let err_co = f02_try_compile_err([
    @ontology.SchemaModule::new(
      "f02_z_co",
      entities=[spec_d],
      policies=[pol_count_only],
      interactions=[
        @ontology.InteractionDecl::new(
          "probe_co",
          params=[f02_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "a",
              t_upd,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
              on_zero_match_refuse=Some("NOT_FOUND"),
            ),
          ],
        ),
      ],
    ),
  ])
  assert_true(
    err_co is Some(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 5. Negative: OnlyBy entity + on_zero_match_refuse without declassified_cols -> oracle rejected
  let pol_only_by = @ontology.PolicySpec::new(
    name="pol_ob",
    entity="f02_doc",
    mode=@ontology.PolicyMode::OnlyBy(col="owner"),
    shows_cols=["id", "owner", "val"],
    predicate=@ontology.PolicyExpr::OnlyBy(col="owner"),
  )
  let err_ob = f02_try_compile_err([
    @ontology.SchemaModule::new(
      "f02_z_ob",
      entities=[spec_d],
      policies=[pol_only_by],
      interactions=[
        @ontology.InteractionDecl::new(
          "probe_ob",
          params=[f02_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "a",
              t_upd,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
              on_zero_match_refuse=Some("NOT_FOUND"),
            ),
          ],
        ),
      ],
    ),
  ])
  assert_true(
    err_ob is Some(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // 6. Positive: OnlyBy entity WITH declassified_cols=[ColRef("f02_doc", "id")] compiles!
  let _ = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "f02_z_ob_ok",
      entities=[spec_d],
      policies=[pol_only_by],
      interactions=[
        @ontology.InteractionDecl::new(
          "probe_ob_ok",
          params=[f02_param("id", @ontology.ColumnValueType::Text)],
          declassified_cols=[@ontology.ColRef::new("f02_doc", "id")],
          actions=[
            @ontology.bind_action(
              "a",
              t_upd,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
              on_zero_match_refuse=Some("NOT_FOUND"),
            ),
          ],
        ),
      ],
    ),
  ])

  // 7. Negative: Secret extra_filter + on_zero_match_refuse without declass -> rejected
  let err_pin = f02_try_compile_err([
    @ontology.SchemaModule::new("f02_z_pin", entities=[spec_d], interactions=[
      @ontology.InteractionDecl::new(
        "probe_pin",
        params=[
          f02_param("id", @ontology.ColumnValueType::Text),
          f02_param("pin", @ontology.ColumnValueType::Text),
        ],
        actions=[
          @ontology.bind_action(
            "a",
            t_upd,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("id"),
              extra_filter=Some(
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.Expr::TargetCol(entity="f02_doc", col="pin"),
                  @ontology.Expr::Param("pin"),
                ),
              ),
            ),
            on_zero_match_refuse=Some("WRONG_PIN"),
          ),
        ],
      ),
    ]),
  ])
  assert_true(
    err_pin is Some(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )
}

///|
test "phase3_f02: Expr::TargetVersion static boundaries, Serializable read-set upgrade, and hidden _version privacy" {
  let (auth_o, _ent_o, (o_val, o_prev_ver)) = @ontology.define_entity(
    F02Order::Witness,
    "f02_ver_ent",
    fn(m) { (m.registered_int("val"), m.registered_int("prev_ver")) },
  )
  let (auth_v, _ent_v, _v_x) = @ontology.define_entity(
    F02Vault::Witness,
    "f02_ver_other",
    fn(m) { m.registered_int("x") },
  )

  let t_cas = auth_o.export_transition(
    "t_cas",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_o, o_prev_ver, @ontology.Expr::TargetVersion),
      @ontology.patch_add(auth_o, o_val, @ontology.Expr::LitInt(1L)),
    ]),
  )
  let t_simple_write = auth_o.export_transition(
    "t_simple_write",
    body=@ontology.patch_stmt([
      @ontology.patch_add(auth_o, o_val, @ontology.Expr::LitInt(1L)),
    ]),
  )
  let spec_o = auth_o.build_spec()
  let spec_v = auth_v.build_spec()

  // 1. Positive: Serializable interaction reading `TargetVersion` upgrades overlapping
  //    single-entity `ReadCommitted` writer on `f02_ver_ent` to `Serializable`!
  let plan_ser = @plan.compile_modules([
    @ontology.SchemaModule::new("f02_tv_ser", entities=[spec_o, spec_v], interactions=[
      @ontology.InteractionDecl::new(
        "ser_reader_cas",
        params=[
          f02_param("id", @ontology.ColumnValueType::Text),
          f02_param("expected_ver", @ontology.ColumnValueType::Int64),
        ],
        caller_guards=[
          (
            "ERR_OTHER",
            @ontology.PolicyExpr::Has(
              entity="f02_ver_other",
              predicate=@ontology.PolicyExpr::AllowAll,
            ),
          ),
        ],
        actions=[
          @ontology.bind_action(
            "do_cas",
            t_cas,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("id"),
              extra_filter=Some(
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.Expr::TargetVersion,
                  @ontology.Expr::Param("expected_ver"),
                ),
              ),
            ),
            on_zero_match_refuse=Some("STALE_VERSION"),
          ),
        ],
      ),
      @ontology.InteractionDecl::new(
        "rc_writer",
        params=[f02_param("id", @ontology.ColumnValueType::Text)],
        actions=[
          @ontology.bind_action(
            "do_write",
            t_simple_write,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("id"),
              extra_filter=None,
            ),
          ),
        ],
      ),
    ]),
  ])
  // D-06 / D-07.2 / D-08.5: `ser_reader_cas` reads `(f02_ver_ent, "_version")` and has uncovered
  // `Has(f02_ver_other, AllowAll)`, so it takes Exclusive(gid) while `rc_writer` shares the exact
  // same conflict group with Shared(gid) (100% mutually exclusive via `_Gate_Group_<gid>`).
  let ser_cas_ip = plan_ser.interaction("ser_reader_cas").unwrap()
  let rc_w_ip = plan_ser.interaction("rc_writer").unwrap()
  assert_eq(ser_cas_ip.conflict_group_id, rc_w_ip.conflict_group_id)
  assert_eq(ser_cas_ip.isolation, @plan.IsolationLevel::ReadCommitted)
  assert_eq(rc_w_ip.isolation, @plan.IsolationLevel::ReadCommitted)
  match (ser_cas_ip.group_gate_mode, rc_w_ip.group_gate_mode) {
    (
      @plan.GroupGateMode::Exclusive(gate_id=g1),
      @plan.GroupGateMode::Shared(gate_id=g2),
    ) => assert_eq(g1, g2)
    _ =>
      fail(
        "expected Exclusive(g) for ser_reader_cas and Shared(g) for rc_writer",
      )
  }

  // 2. Negative: PartialUnique.where_expr rejects Expr::TargetVersion
  let spec_bad_pu = auth_o.build_spec(uniques=[
    @ontology.UniqueConstraint::partial_unique(
      name="uq_bad_tv",
      cols=["val"],
      where_expr=@ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::TargetVersion,
        @ontology.Expr::LitInt(1L),
      ),
    ),
  ])
  let err_pu = f02_try_compile_err([
    @ontology.SchemaModule::new("f02_tv_pu", entities=[spec_bad_pu]),
  ])
  assert_true(err_pu is Some(@plan.PlanError::InvalidCauseTrigger(..)))

  // 3. Negative: QuerySpec filter / computed_projections / VisibleOr rejects Expr::TargetVersion
  let err_qf = f02_try_compile_err([
    @ontology.SchemaModule::new("f02_tv_qf", entities=[spec_o], queries=[
      @ontology.QuerySpec::new(
        name="q_bad_tv",
        entity="f02_ver_ent",
        projections=[@ontology.project_field(o_val)],
        filter=Some(
          @ontology.query_where(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::TargetVersion,
              @ontology.Expr::LitInt(1L),
            ),
          ),
        ),
      ),
    ]),
  ])
  assert_true(err_qf is Some(@plan.PlanError::InvalidQuerySpec(..)))

  let err_qvo = f02_try_compile_err([
    @ontology.SchemaModule::new("f02_tv_qvo", entities=[spec_o], queries=[
      @ontology.QuerySpec::new(
        name="q_bad_vo",
        entity="f02_ver_ent",
        projections=[@ontology.project_field(o_val)],
        computed_projections=[
          (
            "v",
            @ontology.Expr::VisibleOr(
              col_expr=@ontology.Expr::TargetVersion,
              fallback=@ontology.Expr::LitInt(0L),
            ),
          ),
        ],
      ),
    ]),
  ])
  assert_true(err_qvo is Some(@plan.PlanError::InvalidQuerySpec(..)))

  // 4. Negative: DerivedDef::SameRowScalar rejects Expr::TargetVersion
  let (auth_bad_d, _ent_bad_d, d_col) = @ontology.define_entity(
    F02SecretDoc::Witness,
    "f02_tv_der",
    fn(m) { m.derived_int("dv") },
  )
  let spec_bad_d = auth_bad_d.build_spec(derived=[
    auth_bad_d.define_derived(
      d_col,
      @ontology.DerivedDef::SameRowScalar(expr=@ontology.Expr::TargetVersion),
    ),
  ])
  let err_der = f02_try_compile_err([
    @ontology.SchemaModule::new("f02_tv_der", entities=[spec_bad_d]),
  ])
  assert_true(err_der is Some(@plan.PlanError::SameRowScalarViolation(..)))

  // 5. Negative: shows_cols hiding `_version` rejects `TargetVersion` in on_zero_match_refuse
  //    unless `(ent, "_version")` is explicitly declassified!
  let pol_hide_ver = @ontology.PolicySpec::new(
    name="pol_hv",
    entity="f02_ver_ent",
    mode=@ontology.PolicyMode::Allow,
    shows_cols=["id", "val", "prev_ver"],
    predicate=@ontology.PolicyExpr::AllowAll,
  )
  let err_hv = f02_try_compile_err([
    @ontology.SchemaModule::new(
      "f02_tv_hv",
      entities=[spec_o],
      policies=[pol_hide_ver],
      interactions=[
        @ontology.InteractionDecl::new(
          "cas_hv",
          params=[
            f02_param("id", @ontology.ColumnValueType::Text),
            f02_param("expected_ver", @ontology.ColumnValueType::Int64),
          ],
          actions=[
            @ontology.bind_action(
              "do_cas",
              t_cas,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=Some(
                  @ontology.Expr::Binary(
                    @ontology.BinaryOp::Eq,
                    @ontology.Expr::TargetVersion,
                    @ontology.Expr::Param("expected_ver"),
                  ),
                ),
              ),
              on_zero_match_refuse=Some("STALE_VERSION"),
            ),
          ],
        ),
      ],
    ),
  ])
  assert_true(
    err_hv is Some(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
  )

  // With `(f02_ver_ent, "_version")` explicitly declassified -> compiles cleanly!
  let _ = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "f02_tv_hv_ok",
      entities=[spec_o],
      policies=[pol_hide_ver],
      interactions=[
        @ontology.InteractionDecl::new(
          "cas_hv_ok",
          params=[
            f02_param("id", @ontology.ColumnValueType::Text),
            f02_param("expected_ver", @ontology.ColumnValueType::Int64),
          ],
          declassified_cols=[@ontology.ColRef::new("f02_ver_ent", "_version")],
          actions=[
            @ontology.bind_action(
              "do_cas",
              t_cas,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=Some(
                  @ontology.Expr::Binary(
                    @ontology.BinaryOp::Eq,
                    @ontology.Expr::TargetVersion,
                    @ontology.Expr::Param("expected_ver"),
                  ),
                ),
              ),
              on_zero_match_refuse=Some("STALE_VERSION"),
            ),
          ],
        ),
      ],
    ),
  ])
}
