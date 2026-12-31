///|
/// `M-01-S2` Planner Static Invariant Regression Suite (`REQ-04` + `REQ-07`, `D-03` + `N-01` + `D-06`)
/// (pure FFI-free, runs across `native` + `js` + `wasm-gc`):
/// 1. `REQ-04`: Two-table `OutcomeSpec::Projected` with cross-table `Has` `PolicySpec` merges into
///    one conflict group and downgrades both interactions to `Serializable` (zero RC Write Skew);
/// 2. `REQ-04`: Effective policy filtering mirrors `effective_where_policies(..., is_count_query=false)`:
///    `CountOnly` is ignored, unconditional `Allow(AllowAll)` short-circuits `Allow`/`OnlyBy`
///    while preserving `OnlyToExclude`;
/// 3. `REQ-04`: `OutcomeSpec::Projected` entity with `IsLive(CallerId)` mounts `_Gate_Erasure_`
///    for the subject entity even when the projected entity has no FK to the subject;
/// 4. `REQ-04` + `N-01`: Layer-1 Check (d) runs `check_policy_shared` on `Projected` effective
///    policies BEFORE `for ec in ec_reads` so `EntityCol` targeting a non-anchor child table
///    is rejected (`Exclusive` / `Serializable`), and Layer-2 `outcome_foreign` keeps cross-table
///    `Projected` policy interactions in `in_core` (`Serializable`);
/// 5. `REQ-07`: `populate_lookup_edge_activity` fixed-point propagates unguarded (no-physical-FK)
///    reverse `Lookup` backfill across multi-hop `A <- B <- C` chains (updating `lookup_reverse_active`,
///    `G_tbl` reverse edge `B -> C`, and preventing bogus root-anchor `Shared` classification on `C`);
/// 6. `REQ-07`: Active reverse `Lookup` with `pointer_fk.parent_ref_col != "id"` marks
///    `unanchorable_ents[host_ent] = true`, preventing the host from remaining a bogus `ReadCommitted`
///    `Shared` root anchor.

///|
priv enum S2DocA {
  Witness
}

///|
priv enum S2DocB {
  Witness
}

///|
priv enum S2Flag {
  Witness
}

///|
priv enum S2Subj {
  Witness
}

///|
priv enum S2Notice {
  Witness
}

///|
priv enum S2Parent {
  Witness
}

///|
priv enum S2Child {
  Witness
}

///|
priv enum S2Peer {
  Witness
}

///|
priv enum S2LkpA {
  Witness
}

///|
priv enum S2LkpB {
  Witness
}

///|
priv enum S2LkpC {
  Witness
}

///|
priv enum S2NonIdTgt {
  Witness
}

///|
priv enum S2NonIdHost {
  Witness
}

///|
fn s2_param(
  name : String,
  value_type : @ontology.ColumnValueType,
  required~ : Bool = true,
) -> @ontology.ParamDecl {
  { name, value_type, required, }
}

///|
test "m01_s2_plan_req04: dual-table OutcomeSpec::Projected cross-table Has policy merges conflict group and enforces Serializable" {
  let (auth_a, _ent_a, col_a_act) = @ontology.define_entity(
    S2DocA::Witness,
    "s2_doc_a",
    fn(m) { m.registered_bool("active") },
  )
  let (auth_b, _ent_b, col_b_act) = @ontology.define_entity(
    S2DocB::Witness,
    "s2_doc_b",
    fn(m) { m.registered_bool("active") },
  )
  let tr_a = auth_a.export_transition(
    "tr_a_off",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_a, col_a_act, @ontology.Expr::LitBool(false)),
    ]),
  )
  let tr_b = auth_b.export_transition(
    "tr_b_off",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_b, col_b_act, @ontology.Expr::LitBool(false)),
    ]),
  )
  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_s2_proj_dual",
      entities=[auth_a.build_spec(), auth_b.build_spec()],
      policies=[
        @ontology.PolicySpec::new(
          name="pol_a_sees_b",
          entity="s2_doc_a",
          mode=@ontology.PolicyMode::Allow,
          shows_cols=["active"],
          predicate=@ontology.PolicyExpr::Has(
            entity="s2_doc_b",
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.field_expr(col_b_act),
                @ontology.Expr::LitBool(true),
              ),
            ),
          ),
        ),
        @ontology.PolicySpec::new(
          name="pol_b_sees_a",
          entity="s2_doc_b",
          mode=@ontology.PolicyMode::Allow,
          shows_cols=["active"],
          predicate=@ontology.PolicyExpr::Has(
            entity="s2_doc_a",
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.field_expr(col_a_act),
                @ontology.Expr::LitBool(true),
              ),
            ),
          ),
        ),
      ],
      interactions=[
        @ontology.InteractionDecl::new(
          "tx_a",
          params=[s2_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "act_a",
              tr_a,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
            ),
          ],
          outcome=@ontology.OutcomeSpec::Projected(
            entity="s2_doc_a",
            cols=ReadOnlyArray::from_array([@ontology.project_field(col_a_act)]),
          ),
        ),
        @ontology.InteractionDecl::new(
          "tx_b",
          params=[s2_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "act_b",
              tr_b,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
            ),
          ],
          outcome=@ontology.OutcomeSpec::Projected(
            entity="s2_doc_b",
            cols=ReadOnlyArray::from_array([@ontology.project_field(col_b_act)]),
          ),
        ),
      ],
    ),
  ])
  let ipa = plan.interaction("tx_a").unwrap()
  let ipb = plan.interaction("tx_b").unwrap()
  assert_eq(ipa.conflict_group_id, ipb.conflict_group_id)
  assert_eq(ipa.isolation, @plan.IsolationLevel::Serializable)
  assert_eq(ipb.isolation, @plan.IsolationLevel::Serializable)
}

///|
test "m01_s2_plan_req04: effective Projected policies ignore CountOnly and AllowAll-shadowed Allow, but retain OnlyToExclude" {
  // Part A: `Allow(AllowAll)` + `Allow(Has("s2_flag"))` + `CountOnly(Has("s2_flag"))` ->
  // effective_where_policies(is_count_query=false) is empty -> `upd_doc` does NOT merge with `upd_flag`.
  let (auth_d, _ent_d, d_val) = @ontology.define_entity(
    S2DocA::Witness,
    "s2_eff_doc",
    fn(m) { m.registered_int("val") },
  )
  let (auth_f, _ent_f, f_ok) = @ontology.define_entity(
    S2Flag::Witness,
    "s2_eff_flag",
    fn(m) { m.registered_bool("ok") },
  )
  let tr_d = auth_d.export_transition(
    "tr_d",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_d, d_val, @ontology.Expr::LitInt(1L)),
    ]),
  )
  let tr_f = auth_f.export_transition(
    "tr_f",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_f, f_ok, @ontology.Expr::LitBool(false)),
    ]),
  )
  let p_shadowed = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_s2_eff_shadow",
      entities=[auth_d.build_spec(), auth_f.build_spec()],
      policies=[
        @ontology.PolicySpec::new(
          name="pol_allow_all",
          entity="s2_eff_doc",
          mode=@ontology.PolicyMode::Allow,
          shows_cols=["val"],
          predicate=@ontology.PolicyExpr::AllowAll,
        ),
        @ontology.PolicySpec::new(
          name="pol_shadowed_has",
          entity="s2_eff_doc",
          mode=@ontology.PolicyMode::Allow,
          shows_cols=["val"],
          predicate=@ontology.PolicyExpr::Has(
            entity="s2_eff_flag",
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.field_expr(f_ok),
                @ontology.Expr::LitBool(true),
              ),
            ),
          ),
        ),
        @ontology.PolicySpec::new(
          name="pol_count_only",
          entity="s2_eff_doc",
          mode=@ontology.PolicyMode::CountOnly,
          shows_cols=[],
          predicate=@ontology.PolicyExpr::Has(
            entity="s2_eff_flag",
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.field_expr(f_ok),
                @ontology.Expr::LitBool(true),
              ),
            ),
          ),
        ),
      ],
      interactions=[
        @ontology.InteractionDecl::new(
          "upd_doc",
          params=[s2_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "ad",
              tr_d,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
            ),
          ],
          outcome=@ontology.OutcomeSpec::Projected(
            entity="s2_eff_doc",
            cols=ReadOnlyArray::from_array([@ontology.project_field(d_val)]),
          ),
        ),
        @ontology.InteractionDecl::new(
          "upd_flag",
          params=[s2_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "af",
              tr_f,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
            ),
          ],
        ),
      ],
    ),
  ])
  let ip_d0 = p_shadowed.interaction("upd_doc").unwrap()
  let ip_f0 = p_shadowed.interaction("upd_flag").unwrap()
  assert_true(ip_d0.conflict_group_id != ip_f0.conflict_group_id)
  assert_eq(ip_d0.isolation, @plan.IsolationLevel::ReadCommitted)

  // Part B: Adding `OnlyToExclude(Has("s2_eff_flag"))` alongside `Allow(AllowAll)` IS effective ->
  // merges `upd_doc` with `upd_flag` and forces `upd_doc` out of `Shared`!
  let p_excl = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_s2_eff_excl",
      entities=[auth_d.build_spec(), auth_f.build_spec()],
      policies=[
        @ontology.PolicySpec::new(
          name="pol_allow_all",
          entity="s2_eff_doc",
          mode=@ontology.PolicyMode::Allow,
          shows_cols=["val"],
          predicate=@ontology.PolicyExpr::AllowAll,
        ),
        @ontology.PolicySpec::new(
          name="pol_exclude_flag",
          entity="s2_eff_doc",
          mode=@ontology.PolicyMode::OnlyToExclude,
          shows_cols=[],
          predicate=@ontology.PolicyExpr::Has(
            entity="s2_eff_flag",
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.field_expr(f_ok),
                @ontology.Expr::LitBool(false),
              ),
            ),
          ),
        ),
      ],
      interactions=[
        @ontology.InteractionDecl::new(
          "upd_doc",
          params=[s2_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "ad",
              tr_d,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
            ),
          ],
          outcome=@ontology.OutcomeSpec::Projected(
            entity="s2_eff_doc",
            cols=ReadOnlyArray::from_array([@ontology.project_field(d_val)]),
          ),
        ),
        @ontology.InteractionDecl::new(
          "upd_flag",
          params=[s2_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "af",
              tr_f,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
            ),
          ],
        ),
      ],
    ),
  ])
  let ip_d1 = p_excl.interaction("upd_doc").unwrap()
  let ip_f1 = p_excl.interaction("upd_flag").unwrap()
  assert_eq(ip_d1.conflict_group_id, ip_f1.conflict_group_id)
  match ip_d1.group_gate_mode {
    @plan.GroupGateMode::Exclusive(..) => ()
    _ => assert_eq(ip_d1.isolation, @plan.IsolationLevel::Serializable)
  }
}

///|
test "m01_s2_plan_req04: OutcomeSpec::Projected IsLive(CallerId) mounts _Gate_Erasure_ for unreferenced Subject entity" {
  let (auth_u, _ent_u, _u_email) = @ontology.define_entity(
    S2Subj::Witness,
    "s2_subj_user",
    fn(m) {
      m.registered_personal_string("email", subject_entity="s2_subj_user", subject_path=[
        "id",
      ])
    },
  )
  let (auth_n, _ent_n, n_title) = @ontology.define_entity(
    S2Notice::Witness,
    "s2_notice",
    fn(m) { m.registered_string("title") },
  )
  let tr_n = auth_n.export_transition(
    "tr_n_title",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_n, n_title, @ontology.Expr::Param("title")),
    ]),
  )
  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_s2_proj_erasure",
      entities=[auth_u.build_spec(), auth_n.build_spec()],
      policies=[
        @ontology.PolicySpec::new(
          name="pol_notice_live_caller",
          entity="s2_notice",
          mode=@ontology.PolicyMode::Allow,
          shows_cols=["title"],
          predicate=@ontology.PolicyExpr::IsLive(
            subject_expr=@ontology.Expr::CallerId,
            is_caller_param_derived=false,
          ),
        ),
      ],
      interactions=[
        @ontology.InteractionDecl::new(
          "touch_notice",
          params=[
            s2_param("id", @ontology.ColumnValueType::Text),
            s2_param("title", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_action(
              "an",
              tr_n,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
            ),
          ],
          outcome=@ontology.OutcomeSpec::Projected(
            entity="s2_notice",
            cols=ReadOnlyArray::from_array([@ontology.project_field(n_title)]),
          ),
        ),
      ],
    ),
  ])
  let ep = match plan.erasure_plan("s2_subj_user") {
    Some(e) => e
    None => fail("expected SubjectErasurePlan for s2_subj_user")
  }
  assert_true(ep.erasure_gate_id > 0L)
  let ip = plan.interaction("touch_notice").unwrap()
  assert_true(
    ip.required_erasure_gates.contains(ep.erasure_gate_id),
    msg="expected touch_notice.required_erasure_gates to contain s2_subj_user erasure gate \{ep.erasure_gate_id}",
  )
}

///|
test "m01_s2_plan_req04_n01: Projected EntityCol targeting non-anchor child is rejected in Layer-1 Check (d) and Layer-2 outcome_foreign" {
  // Part A (Layer-1 + N-01):
  // Single-anchor tree `s2_parent <- s2_child` (anchored via GroupAggregate on `s2_parent`).
  // `upd_child` stays `Shared` (so `whole_group_rc == true`).
  // `upd_parent_proj` updates `s2_parent` and returns `Projected("s2_parent", ["label"])`, where
  // `s2_parent`'s policy reads `EntityCol("s2_child", LitString("c1"), "flag")`.
  // Per `N-01`, `check_policy_shared` MUST collect `EntityCol("s2_child", ...)` into `ec_reads`
  // BEFORE `for ec in ec_reads` so `upd_parent_proj` fails Check (d) (`Exclusive` or `Serializable`),
  // NEVER `Shared` or `NoGate`!
  let (auth_p, ent_p, (p_label, p_cnt)) = @ontology.define_entity(
    S2Parent::Witness,
    "s2_n01_parent",
    fn(m) { (m.registered_string("label"), m.derived_int("child_cnt")) },
  )
  let (auth_c, _ent_c, (c_pid, c_flag)) = @ontology.define_entity(
    S2Child::Witness,
    "s2_n01_child",
    fn(m) { (m.fact_ref(ent_p, "parent_id"), m.registered_bool("flag")) },
  )
  let d_cnt = auth_p.define_derived(
    p_cnt,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="s2_n01_child",
      group_by_fks=ReadOnlyArray::from_array([
        { child_fk_col: "parent_id", parent_ref_col: "id", },
      ]),
      agg=@ontology.AggOp::Count,
      filter=None,
    ),
  )
  let tr_p = auth_p.export_transition(
    "tr_p_lbl",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_p, p_label, @ontology.Expr::Param("label")),
    ]),
  )
  let tr_c = auth_c.export_transition(
    "tr_c_flg",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_c, c_flag, @ontology.Expr::LitBool(false)),
    ]),
  )
  let _ = c_pid
  let p_l1 = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_s2_n01_l1",
      entities=[
        auth_p.build_spec(derived=[d_cnt]),
        auth_c.build_spec(foreign_keys=[
          {
            name: "fk_s2_n01_c_p",
            child_fk_col: "parent_id",
            target_entity: "s2_n01_parent",
            parent_ref_col: "id",
          },
        ]),
      ],
      policies=[
        @ontology.PolicySpec::new(
          name="pol_p_ec_child",
          entity="s2_n01_parent",
          mode=@ontology.PolicyMode::Allow,
          shows_cols=["label"],
          predicate=@ontology.PolicyExpr::Predicate(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::EntityCol(
                entity="s2_n01_child",
                row_id_expr=@ontology.Expr::LitString("c1"),
                col="flag",
              ),
              @ontology.Expr::LitBool(true),
            ),
          ),
        ),
      ],
      interactions=[
        @ontology.InteractionDecl::new(
          "upd_parent_proj",
          params=[
            s2_param("id", @ontology.ColumnValueType::Text),
            s2_param("label", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_action(
              "ap",
              tr_p,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
            ),
          ],
          outcome=@ontology.OutcomeSpec::Projected(
            entity="s2_n01_parent",
            cols=ReadOnlyArray::from_array([@ontology.project_field(p_label)]),
          ),
        ),
        @ontology.InteractionDecl::new(
          "upd_child_flag",
          params=[s2_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "ac",
              tr_c,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
            ),
          ],
        ),
      ],
    ),
  ])
  let ip_p = p_l1.interaction("upd_parent_proj").unwrap()
  let ip_c = p_l1.interaction("upd_child_flag").unwrap()
  assert_eq(ip_p.conflict_group_id, ip_c.conflict_group_id)
  // Must NOT be `Shared` or `NoGate`!
  match ip_p.group_gate_mode {
    @plan.GroupGateMode::Exclusive(..) => ()
    _ => assert_eq(ip_p.isolation, @plan.IsolationLevel::Serializable)
  }

  // Part B (Layer-2 `outcome_foreign`):
  // Blocking `TimerDecl` forces `whole_group_rc == false`. `upd_peer_proj` is a single-row PK
  // writer with `OutcomeSpec::Projected("s2_l2_peer", ["val"])` whose policy reads
  // `EntityCol("s2_l2_host", LitString("h1"), "flag")` (foreign table!).
  // `outcome_foreign` MUST keep `upd_peer_proj` in `in_core` (`Serializable`), NEVER rescuing it
  // to `ReadCommitted + NoGate`!
  let (auth_h, ent_h, (h_due, h_flag)) = @ontology.define_entity(
    S2Parent::Witness,
    "s2_l2_host",
    fn(m) {
      (
        m.registered_timestamp("due_ms", nullable=true),
        m.registered_bool("flag"),
      )
    },
  )
  let (auth_r, _ent_r, r_val) = @ontology.define_entity(
    S2Peer::Witness,
    "s2_l2_peer",
    fn(m) { m.registered_int("val") },
  )
  let _ = h_due
  let tr_tm = auth_h.export_transition(
    "tr_tm_h",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_h, h_flag, @ontology.Expr::LitBool(false)),
    ]),
  )
  let tr_r = auth_r.export_transition(
    "tr_r_val",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_r, r_val, @ontology.Expr::LitInt(7L)),
    ]),
  )
  let p_l2 = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_s2_n01_l2",
      entities=[auth_h.build_spec(), auth_r.build_spec()],
      policies=[
        @ontology.PolicySpec::new(
          name="pol_peer_reads_host",
          entity="s2_l2_peer",
          mode=@ontology.PolicyMode::Allow,
          shows_cols=["val"],
          predicate=@ontology.PolicyExpr::Predicate(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::EntityCol(
                entity="s2_l2_host",
                row_id_expr=@ontology.Expr::LitString("h1"),
                col="flag",
              ),
              @ontology.Expr::LitBool(true),
            ),
          ),
        ),
      ],
      interactions=[
        @ontology.InteractionDecl::new(
          "upd_peer_proj",
          params=[s2_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "ar",
              tr_r,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
            ),
          ],
          outcome=@ontology.OutcomeSpec::Projected(
            entity="s2_l2_peer",
            cols=ReadOnlyArray::from_array([@ontology.project_field(r_val)]),
          ),
        ),
      ],
      timers=[
        @ontology.TimerDecl::on_transition(
          name="tm_l2_h",
          host=ent_h,
          due_at_col="due_ms",
          transition=tr_tm,
          active_states=[],
        ),
      ],
    ),
  ])
  let ip_r = p_l2.interaction("upd_peer_proj").unwrap()
  let cg_r = p_l2.conflict_group(ip_r.conflict_group_id).unwrap()
  assert_true(cg_r.has_blocking_system_entry)
  assert_false(cg_r.whole_group_rc)
  assert_eq(ip_r.isolation, @plan.IsolationLevel::Serializable)
}

///|
test "m01_s2_plan_req07: populate_lookup_edge_activity fixed-point propagates multi-hop unguarded reverse Lookup A <- B <- C" {
  // `s2_lkp_a` is immutable (`label: fact_string`) and born via `MatchKeyOrBorn` (`kob_a`).
  // `s2_lkp_b` has `a_id: fact_ref(s2_lkp_a)` WITHOUT physical FK and `b_label = Lookup(s2_lkp_a.label)` ->
  // unguarded target birth backfills `s2_lkp_b.b_label` (`rev_active = true`).
  // `s2_lkp_c` has `b_id: fact_ref(s2_lkp_b)` WITH physical FK and `c_label = Lookup(s2_lkp_b.b_label)`.
  // Without fixed-point propagation into `post_birth_changed_cols`, `c_label`'s reverse edge is
  // wrongly marked inactive (`false`), leaving `s2_lkp_c` as a bogus independent root anchor and
  // allowing BOTH `kob_a` and `upd_c` as `ReadCommitted + Shared`!
  let (auth_a, _ent_a, a_label) = @ontology.define_entity(
    S2LkpA::Witness,
    "s2_lkp_a",
    fn(m) { m.fact_string("label") },
  )
  let (auth_b, ent_b, (_b_aid, b_lbl)) = @ontology.define_entity(
    S2LkpB::Witness,
    "s2_lkp_b",
    fn(m) {
      (m.fact_string("a_id"), m.derived_string("b_label", nullable=true))
    },
  )
  let (auth_c, _ent_c, (_c_bid, c_lbl, c_out)) = @ontology.define_entity(
    S2LkpC::Witness,
    "s2_lkp_c",
    fn(m) {
      (
        m.fact_ref(ent_b, "b_id"),
        m.derived_string("c_label", nullable=true),
        m.registered_string("out_label", nullable=true),
      )
    },
  )
  let d_b_lbl = auth_b.define_derived(
    b_lbl,
    @ontology.DerivedDef::Lookup(
      pointer_fk={ child_fk_col: "a_id", parent_ref_col: "id", },
      target_entity="s2_lkp_a",
      target_col="label",
    ),
  )
  let d_c_lbl = auth_c.define_derived(
    c_lbl,
    @ontology.DerivedDef::Lookup(
      pointer_fk={ child_fk_col: "b_id", parent_ref_col: "id", },
      target_entity="s2_lkp_b",
      target_col="b_label",
    ),
  )
  let b_a = auth_a.export_birth(
    "kob_s2_a",
    is_key_or_born=true,
    body=@ontology.TransitionStmt::KeyOrBornBranch(
      on_born=@ontology.patch_stmt([
        @ontology.birth_set(auth_a, a_label, @ontology.Expr::Param("label")),
      ]),
      on_existing=@ontology.TransitionStmt::Skip,
    ),
  )
  let tr_c = auth_c.export_transition(
    "tr_s2_c",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_c, c_out, @ontology.field_expr(c_lbl)),
    ]),
  )
  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_s2_lkp_chain",
      entities=[
        auth_a.build_spec(),
        // Intentionally NO physical FK from `s2_lkp_b` to `s2_lkp_a`!
        auth_b.build_spec(derived=[d_b_lbl]),
        // `s2_lkp_c` HAS a physical FK to `s2_lkp_b`!
        auth_c.build_spec(
          foreign_keys=[
            {
              name: "fk_s2_lkp_c_b",
              child_fk_col: "b_id",
              target_entity: "s2_lkp_b",
              parent_ref_col: "id",
            },
          ],
          derived=[d_c_lbl],
        ),
      ],
      interactions=[
        @ontology.InteractionDecl::new(
          "kob_a",
          params=[
            s2_param("aid", @ontology.ColumnValueType::Text),
            s2_param("label", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_birth_action(
              "ak_a",
              b_a,
              id_expr=@ontology.Expr::Param("aid"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "upd_c",
          params=[s2_param("cid", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "ac",
              tr_c,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("cid"),
                extra_filter=None,
              ),
            ),
          ],
        ),
      ],
    ),
  ])
  // 1. `kob_a` and `upd_c` MUST NOT both be `ReadCommitted + Shared` on disjoint roots!
  let ip_a = plan.interaction("kob_a").unwrap()
  let ip_c = plan.interaction("upd_c").unwrap()
  assert_eq(ip_a.conflict_group_id, ip_c.conflict_group_id)
  let cg = plan.conflict_group(ip_a.conflict_group_id).unwrap()
  assert_false(
    cg.anchor_entities.contains("s2_lkp_c"),
    msg="s2_lkp_c MUST be anchored under s2_lkp_b -> s2_lkp_a, not a bogus root anchor",
  )
  assert_eq(ip_a.isolation, @plan.IsolationLevel::Serializable)
  assert_eq(ip_c.isolation, @plan.IsolationLevel::Serializable)
}

///|
test "m01_s2_plan_req07: active reverse Lookup with parent_ref_col != id marks host in unanchorable_ents" {
  // `s2_nid_tgt` has unique natural key `code` and mutable `label`.
  // `s2_nid_host` has `t_code: fact_ref(s2_nid_tgt, parent_ref_col="code")` with physical FK
  // and `h_label = Lookup(t_code -> s2_nid_tgt.code, s2_nid_tgt.label)`.
  // Because `parent_ref_col == "code" != "id"` and reverse lookup is active, `s2_nid_host` MUST
  // be marked in `unanchorable_ents` so `upd_host` cannot remain a bogus `ReadCommitted + Shared`
  // root anchor (the whole conflict group must fall back to `Serializable`).
  let (auth_t, ent_t, (_t_code, t_label)) = @ontology.define_entity(
    S2NonIdTgt::Witness,
    "s2_nid_tgt",
    fn(m) { (m.fact_string("code"), m.registered_string("label")) },
  )
  let (auth_h, _ent_h, (_h_tcode, h_lbl, h_out)) = @ontology.define_entity(
    S2NonIdHost::Witness,
    "s2_nid_host",
    fn(m) {
      (
        m.fact_ref(ent_t, "t_code", parent_ref_col="code"),
        m.derived_string("h_label", nullable=true),
        m.registered_string("out_label", nullable=true),
      )
    },
  )
  let d_h_lbl = auth_h.define_derived(
    h_lbl,
    @ontology.DerivedDef::Lookup(
      pointer_fk={ child_fk_col: "t_code", parent_ref_col: "code", },
      target_entity="s2_nid_tgt",
      target_col="label",
    ),
  )
  let tr_t = auth_t.export_transition(
    "tr_nid_t",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_t, t_label, @ontology.Expr::Param("label")),
    ]),
  )
  let tr_h = auth_h.export_transition(
    "tr_nid_h",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_h, h_out, @ontology.field_expr(h_lbl)),
    ]),
  )
  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_s2_nid_lkp",
      entities=[
        auth_t.build_spec(uniques=[
          @ontology.UniqueConstraint::UniqueCols(
            name="uq_s2_nid_tgt_code",
            cols=ReadOnlyArray::from_array(["code"]),
          ),
        ]),
        auth_h.build_spec(
          foreign_keys=[
            {
              name: "fk_s2_nid_h_t",
              child_fk_col: "t_code",
              target_entity: "s2_nid_tgt",
              parent_ref_col: "code",
            },
          ],
          derived=[d_h_lbl],
        ),
      ],
      interactions=[
        @ontology.InteractionDecl::new(
          "upd_tgt",
          params=[
            s2_param("tid", @ontology.ColumnValueType::Text),
            s2_param("label", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_action(
              "at",
              tr_t,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("tid"),
                extra_filter=None,
              ),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "upd_host",
          params=[s2_param("hid", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "ah",
              tr_h,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("hid"),
                extra_filter=None,
              ),
            ),
          ],
        ),
      ],
    ),
  ])
  let ip_t = plan.interaction("upd_tgt").unwrap()
  let ip_h = plan.interaction("upd_host").unwrap()
  assert_eq(ip_t.conflict_group_id, ip_h.conflict_group_id)
  let cg = plan.conflict_group(ip_h.conflict_group_id).unwrap()
  assert_false(
    cg.anchor_entities.contains("s2_nid_host"),
    msg="s2_nid_host with active non-id reverse Lookup MUST be unanchorable, not a root anchor",
  )
  assert_eq(ip_t.isolation, @plan.IsolationLevel::Serializable)
  assert_eq(ip_h.isolation, @plan.IsolationLevel::Serializable)
}
