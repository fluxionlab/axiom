///|
/// M-03-S1 Comprehensive Unit Test Suite (`src/plan`, runs on `wasm-gc`, `native`, `js`):
/// Covers `D-06` (WW∪RW∪WR conflict graph, `_Gate_Erasure_` isolation, hook/GateDecl read attribution,
/// Lookup edge refinement), `D-07` (3-condition `NoGate` vs `Shared`/`Exclusive`, unified `G_tbl`
/// exclusive prelocks, `N-04` child-before-anchor guard, single-row 0-prelock preservation), and
/// `D-08` (Layer-1 D.1–D.6 positive/negative boundaries + Layer-2 $G_{\text{SDG}}$ 2-cycle Write Skew,
/// 3-cycle `G-SIb`, self-`rw` `G-SIb`, `WW` conflict, and 1-way atomic rescue).

///|
priv enum M3W1 {
  W
}

///|
priv enum M3W2 {
  W
}

///|
priv enum M3W3 {
  W
}

///|
priv enum M3W4 {
  W
}

///|
fn m3_param(
  name : String,
  vt : @ontology.ColumnValueType,
) -> @ontology.ParamDecl {
  { name, value_type: vt, required: true, }
}

///|
test "m03_s1_01: D-06.5 Lookup write-graph edge refinement eliminates false SCC on pure-Fact non-deletable target while preserving real Lookup SCCs" {
  // Case A: Pure Fact `target_col` + physical FK + non-deletable target + both create_target & create_host
  // -> Forward edge host -> target active, reverse edge target -> host INACTIVE -> 0 SCC gates!
  let (t_auth, t_ent, t_code) = @ontology.define_entity(
    M3W1::W,
    "m3_lkp_t_fact",
    fn(m) { m.fact_string("code") },
  )
  let (h_auth, _h_ent, (h_tid, h_tcode)) = @ontology.define_entity(
    M3W2::W,
    "m3_lkp_h_fact",
    fn(m) { (m.fact_ref(t_ent, "tid"), m.derived_string("t_code")) },
  )
  let d_lkp_fact = h_auth.define_derived(
    h_tcode,
    @ontology.DerivedDef::Lookup(
      pointer_fk=@ontology.FkPair::new("tid"),
      target_entity="m3_lkp_t_fact",
      target_col="code",
    ),
  )
  let b_t = t_auth.export_birth(
    "b_t",
    body=@ontology.patch_stmt([
      @ontology.birth_set(t_auth, t_code, @ontology.Expr::Param("code")),
    ]),
  )
  let b_h = h_auth.export_birth(
    "b_h",
    body=@ontology.patch_stmt([
      @ontology.birth_set(h_auth, h_tid, @ontology.Expr::Param("tid")),
    ]),
  )
  let plan_fact = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m3_lkp_fact_mod",
      entities=[
        t_auth.build_spec(),
        h_auth.build_spec(
          foreign_keys=[
            {
              name: "fk_h_tid",
              child_fk_col: "tid",
              target_entity: "m3_lkp_t_fact",
              parent_ref_col: "id",
            },
          ],
          derived=[d_lkp_fact],
        ),
      ],
      interactions=[
        @ontology.InteractionDecl::new(
          "create_t",
          params=[
            m3_param("id", @ontology.ColumnValueType::Text),
            m3_param("code", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_birth_action(
              "a_bt",
              b_t,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "create_h",
          params=[
            m3_param("id", @ontology.ColumnValueType::Text),
            m3_param("tid", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_birth_action(
              "a_bh",
              b_h,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
      ],
    ),
  ])
  assert_eq(
    plan_fact.interaction("create_t").unwrap().required_scc_gates.length(),
    0,
  )
  assert_eq(
    plan_fact.interaction("create_h").unwrap().required_scc_gates.length(),
    0,
  )
  // Also verify D.6: create_h prelocks lookup target `m3_lkp_t_fact` (eliminating E4 EPQ)!
  let ch_ip = plan_fact.interaction("create_h").unwrap()
  assert_eq(ch_ip.isolation, @plan.IsolationLevel::ReadCommitted)
  assert_eq(ch_ip.unified_prelocks.length(), 1)
  assert_eq(ch_ip.unified_prelocks[0].entity, "m3_lkp_t_fact")

  // Case B: Mutable `target_col` + pointer writer -> BOTH edges active -> real 2-table SCC (1 gate)!
  let (tm_auth, tm_ent, tm_name) = @ontology.define_entity(
    M3W1::W,
    "m3_lkp_t_mut",
    fn(m) { m.registered_string("name") },
  )
  let (hm_auth, _hm_ent, (hm_tid, hm_tname)) = @ontology.define_entity(
    M3W2::W,
    "m3_lkp_h_mut",
    fn(m) { (m.fact_ref(tm_ent, "tid"), m.derived_string("t_name")) },
  )
  let d_lkp_mut = hm_auth.define_derived(
    hm_tname,
    @ontology.DerivedDef::Lookup(
      pointer_fk=@ontology.FkPair::new("tid"),
      target_entity="m3_lkp_t_mut",
      target_col="name",
    ),
  )
  let tr_tm = tm_auth.export_transition(
    "tr_tm",
    body=@ontology.patch_stmt([
      @ontology.patch_set(tm_auth, tm_name, @ontology.Expr::Param("name")),
    ]),
  )
  let b_hm = hm_auth.export_birth(
    "b_hm",
    body=@ontology.patch_stmt([
      @ontology.birth_set(hm_auth, hm_tid, @ontology.Expr::Param("tid")),
    ]),
  )
  let plan_mut = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m3_lkp_mut_mod",
      entities=[tm_auth.build_spec(), hm_auth.build_spec(derived=[d_lkp_mut])],
      interactions=[
        @ontology.InteractionDecl::new(
          "upd_t",
          params=[
            m3_param("id", @ontology.ColumnValueType::Text),
            m3_param("name", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_action(
              "a_utm",
              tr_tm,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "create_hm",
          params=[
            m3_param("id", @ontology.ColumnValueType::Text),
            m3_param("tid", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_birth_action(
              "a_bhm",
              b_hm,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
      ],
    ),
  ])
  assert_eq(
    plan_mut.interaction("upd_t").unwrap().required_scc_gates.length(),
    1,
  )
  assert_eq(
    plan_mut.interaction("create_hm").unwrap().required_scc_gates.length(),
    1,
  )

  // Case C: Deletable `target_entity` (explicit Delete, no column update) + pointer writer -> 1 SCC gate!
  let (td_auth, td_ent, (td_code, td_flag)) = @ontology.define_entity(
    M3W1::W,
    "m3_lkp_t_del",
    fn(m) { (m.fact_string("code"), m.registered_int("flag")) },
  )
  let _ = (td_ent, td_code, td_flag)
  let (hd_auth, _hd_ent, (hd_tid, hd_tcode)) = @ontology.define_entity(
    M3W2::W,
    "m3_lkp_h_del",
    fn(m) {
      (m.registered_string("tid", nullable=true), m.derived_string("t_code"))
    },
  )
  let d_lkp_del = hd_auth.define_derived(
    hd_tcode,
    @ontology.DerivedDef::Lookup(
      pointer_fk=@ontology.FkPair::new("tid"),
      target_entity="m3_lkp_t_del",
      target_col="code",
    ),
  )
  let tr_del = td_auth.export_transition(
    "tr_del",
    body=@ontology.delete_stmt(td_auth),
  )
  let b_hd = hd_auth.export_birth(
    "b_hd",
    body=@ontology.patch_stmt([
      @ontology.birth_set(hd_auth, hd_tid, @ontology.Expr::Param("tid")),
    ]),
  )
  let plan_del = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m3_lkp_del_mod",
      entities=[td_auth.build_spec(), hd_auth.build_spec(derived=[d_lkp_del])],
      interactions=[
        @ontology.InteractionDecl::new(
          "del_t",
          params=[m3_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "a_del",
              tr_del,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "create_hd",
          params=[
            m3_param("id", @ontology.ColumnValueType::Text),
            m3_param("tid", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_birth_action(
              "a_bhd",
              b_hd,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
      ],
    ),
  ])
  assert_eq(
    plan_del.interaction("del_t").unwrap().required_scc_gates.length(),
    1,
  )
  assert_eq(
    plan_del.interaction("create_hd").unwrap().required_scc_gates.length(),
    1,
  )
}

///|
test "m03_s1_02: D-06.2 SubjectErasurePlan with verified _Gate_Erasure_ coverage (including IsLive/IsLiveEntity) does not block business ReadCommitted" {
  let (u_auth, _u_ent, (u_email, u_state)) = @ontology.define_entity(
    M3W1::W,
    "m3_er_user",
    fn(m) {
      (
        m.registered_personal_string("email", subject_entity="m3_er_user", subject_path=[
          "id",
        ]),
        m.state_col("state", states=["active", "disabled"], initial_states=[
          "active",
        ]),
      )
    },
  )
  let (d_auth, _d_ent, d_val) = @ontology.define_entity(M3W2::W, "m3_er_doc", fn(
    m,
  ) {
    m.registered_int("val")
  })
  let b_u = u_auth.export_birth(
    "b_u",
    body=@ontology.patch_stmt([
      @ontology.birth_set(u_auth, u_email, @ontology.Expr::Param("email")),
      @ontology.birth_state(u_auth, u_state, "active"),
    ]),
  )
  let t_d = d_auth.export_transition(
    "t_d",
    body=@ontology.patch_stmt([
      @ontology.patch_add(d_auth, d_val, @ontology.Expr::LitInt(1L)),
    ]),
  )
  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m3_er_mod",
      entities=[u_auth.build_spec(), d_auth.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new(
          "reg_u",
          params=[
            m3_param("id", @ontology.ColumnValueType::Text),
            m3_param("email", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_birth_action(
              "a_bu",
              b_u,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "bump_doc_live",
          params=[m3_param("id", @ontology.ColumnValueType::Text)],
          caller_policy=Some(
            @ontology.PolicyExpr::IsLive(
              subject_expr=@ontology.Expr::CallerId,
              is_caller_param_derived=false,
            ),
          ),
          actions=[
            @ontology.bind_action(
              "a_td",
              t_d,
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
  let ep = plan.erasure_plan("m3_er_user").unwrap()
  let ip_doc = plan.interaction("bump_doc_live").unwrap()
  let ip_u = plan.interaction("reg_u").unwrap()
  // IsLive reader MUST receive the subject's erasure_gate_id in `required_erasure_gates`!
  assert_true(ip_doc.required_erasure_gates.contains(ep.erasure_gate_id))
  assert_true(ip_u.required_erasure_gates.contains(ep.erasure_gate_id))
  // Because mechanical verification passes, `erase_subject` does NOT block ReadCommitted!
  let cg = plan.conflict_group(ip_doc.conflict_group_id).unwrap()
  assert_true(cg.erasure_isolation_verified)
  assert_false(cg.has_blocking_system_entry)
  assert_true(cg.whole_group_rc)
  assert_eq(ip_doc.isolation, @plan.IsolationLevel::ReadCommitted)
  assert_eq(ip_u.isolation, @plan.IsolationLevel::ReadCommitted)
}

///|
test "m03_s1_03: D-06.3 Outbox hook read attribution, Timer/EP blocking isolation, and precise GateDecl attribution" {
  let (o_auth, o_ent, (o_st, o_note, o_due)) = @ontology.define_entity(
    M3W1::W,
    "m3_hk_ord",
    fn(m) {
      (
        m.state_col("state", states=["open", "paid", "expired"], initial_states=[
          "open",
        ]),
        m.registered_string("note"),
        m.registered_timestamp("due_ms", nullable=true),
      )
    },
  )
  let (s_auth, _s_ent, s_val) = @ontology.define_entity(M3W2::W, "m3_hk_side", fn(
    m,
  ) {
    m.registered_int("val")
  })
  let _ = o_due
  let t_pay = o_auth.export_transition(
    "t_pay",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([@ontology.patch_state(o_auth, o_st, "paid")]),
  )
  let t_edit_note = o_auth.export_transition(
    "t_edit_note",
    body=@ontology.patch_stmt([
      @ontology.patch_set(o_auth, o_note, @ontology.Expr::Param("note")),
    ]),
  )
  let t_expire = o_auth.export_transition(
    "t_expire",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([@ontology.patch_state(o_auth, o_st, "expired")]),
  )
  let t_side = s_auth.export_transition(
    "t_side",
    body=@ontology.patch_stmt([
      @ontology.patch_add(s_auth, s_val, @ontology.Expr::LitInt(1L)),
    ]),
  )
  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m3_hk_mod",
      entities=[o_auth.build_spec(), s_auth.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new(
          "pay_ord",
          params=[m3_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "a_pay",
              t_pay,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "edit_note",
          params=[
            m3_param("id", @ontology.ColumnValueType::Text),
            m3_param("note", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_action(
              "a_en",
              t_edit_note,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "bump_side",
          params=[m3_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "a_side",
              t_side,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
            ),
          ],
        ),
      ],
      outboxes=[
        // Outbox on `paid` reads `note` in payload_cols -> connects `pay_ord` and `edit_note`!
        @ontology.OutboxDecl::new(
          name="ob_ord_paid",
          topic="ord.paid",
          source_entity="m3_hk_ord",
          trigger_state=Some("paid"),
          payload_cols=[@ontology.project_field(o_note)],
        ),
      ],
      timers=[
        @ontology.TimerDecl::on_transition(
          name="tm_ord_expire",
          host=o_ent,
          due_at_col="due_ms",
          transition=t_expire,
          active_states=["open"],
        ),
      ],
    ),
  ])
  let ip_pay = plan.interaction("pay_ord").unwrap()
  let ip_note = plan.interaction("edit_note").unwrap()
  let ip_side = plan.interaction("bump_side").unwrap()
  // `pay_ord` and `edit_note` MUST be in the SAME conflict group (via Outbox payload_cols + _version)
  // and that group is blocked by `tm_ord_expire` -> Fail-Closed Serializable!
  assert_eq(ip_pay.conflict_group_id, ip_note.conflict_group_id)
  assert_eq(ip_pay.isolation, @plan.IsolationLevel::Serializable)
  assert_eq(ip_note.isolation, @plan.IsolationLevel::Serializable)
  assert_true(
    plan.conflict_group(ip_pay.conflict_group_id).unwrap().has_blocking_system_entry,
  )
  // Disjoint conflict group `bump_side` is completely unaffected -> ReadCommitted + NoGate!
  assert_not_eq(ip_side.conflict_group_id, ip_pay.conflict_group_id)
  assert_eq(ip_side.isolation, @plan.IsolationLevel::ReadCommitted)
  assert_eq(ip_side.group_gate_mode, @plan.GroupGateMode::NoGate)
}

///|
test "m03_s1_04: D-07.2 group-level 3-condition NoGate vs Shared/Exclusive (single-anchor tree, dual-parent diamond, root birth, child reverse lookup, mixed Exclusive)" {
  // 1. Strict single-anchor tree, 0 Exclusive, 0 root births, 0 child reverse lookups -> NoGate!
  let (p1_auth, p1_ent, p1_cnt) = @ontology.define_entity(M3W1::W, "m3_sat_p", fn(
    m,
  ) {
    m.derived_int("cnt")
  })
  let (c1_auth, _c1_ent, c1_pid) = @ontology.define_entity(
    M3W2::W,
    "m3_sat_c",
    fn(m) { m.fact_ref(p1_ent, "pid") },
  )
  let d1 = p1_auth.define_derived(
    p1_cnt,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="m3_sat_c",
      group_by_fks=ReadOnlyArray::from_array([@ontology.FkPair::new("pid")]),
      agg=@ontology.AggOp::Count,
      filter=None,
    ),
  )
  let b_c1 = c1_auth.export_birth(
    "b_c1",
    body=@ontology.patch_stmt([
      @ontology.birth_set(c1_auth, c1_pid, @ontology.Expr::Param("pid")),
    ]),
  )
  let plan_nogate = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m3_sat_nogate",
      entities=[p1_auth.build_spec(derived=[d1]), c1_auth.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new(
          "add_child",
          params=[
            m3_param("id", @ontology.ColumnValueType::Text),
            m3_param("pid", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_birth_action(
              "a_bc1",
              b_c1,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
      ],
    ),
  ])
  let ip_ng = plan_nogate.interaction("add_child").unwrap()
  let cg_ng = plan_nogate.conflict_group(ip_ng.conflict_group_id).unwrap()
  assert_true(cg_ng.is_single_anchor_tree)
  assert_true(cg_ng.whole_group_rc)
  assert_eq(cg_ng.gate_id, None)
  assert_eq(ip_ng.isolation, @plan.IsolationLevel::ReadCommitted)
  assert_eq(ip_ng.group_gate_mode, @plan.GroupGateMode::NoGate)
  assert_eq(ip_ng.unified_prelocks.length(), 1)
  assert_eq(ip_ng.unified_prelocks[0].entity, "m3_sat_p")

  // 2. Adding a child-row reverse lookup (`cancel_child(cid)`) disables NoGate -> whole group gets Shared(gid)!
  let (p2_auth, p2_ent, p2_cnt) = @ontology.define_entity(M3W1::W, "m3_rev_p", fn(
    m,
  ) {
    m.derived_int("cnt")
  })
  let (c2_auth, _c2_ent, (c2_pid, c2_st)) = @ontology.define_entity(
    M3W2::W,
    "m3_rev_c",
    fn(m) {
      (
        m.fact_ref(p2_ent, "pid"),
        m.state_col("state", states=["held", "cancelled"], initial_states=[
          "held",
        ]),
      )
    },
  )
  let d2 = p2_auth.define_derived(
    p2_cnt,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="m3_rev_c",
      group_by_fks=ReadOnlyArray::from_array([@ontology.FkPair::new("pid")]),
      agg=@ontology.AggOp::Count,
      filter=Some(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(c2_st),
          @ontology.Expr::LitString("held"),
        ),
      ),
    ),
  )
  let b_c2 = c2_auth.export_birth(
    "b_c2",
    body=@ontology.patch_stmt([
      @ontology.birth_set(c2_auth, c2_pid, @ontology.Expr::Param("pid")),
      @ontology.birth_state(c2_auth, c2_st, "held"),
    ]),
  )
  let t_cancel_c2 = c2_auth.export_transition(
    "t_cancel_c2",
    from_states=Some(["held"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(c2_auth, c2_st, "cancelled"),
    ]),
  )
  let plan_rev = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m3_sat_rev",
      entities=[p2_auth.build_spec(derived=[d2]), c2_auth.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new(
          "add_c2",
          params=[
            m3_param("id", @ontology.ColumnValueType::Text),
            m3_param("pid", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_birth_action(
              "a_bc2",
              b_c2,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "cancel_c2",
          params=[m3_param("cid", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "a_cc2",
              t_cancel_c2,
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
  let ip_add2 = plan_rev.interaction("add_c2").unwrap()
  let ip_can2 = plan_rev.interaction("cancel_c2").unwrap()
  let cg_rev = plan_rev.conflict_group(ip_add2.conflict_group_id).unwrap()
  assert_true(cg_rev.is_single_anchor_tree)
  assert_true(cg_rev.gate_id is Some(_))
  match (ip_add2.group_gate_mode, ip_can2.group_gate_mode) {
    (
      @plan.GroupGateMode::Shared(gate_id=g1),
      @plan.GroupGateMode::Shared(gate_id=g2),
    ) => assert_eq(g1, g2)
    _ => fail("expected Shared group gate when child reverse lookup is present")
  }
  assert_eq(ip_can2.unified_prelocks.length(), 1)
  assert_eq(ip_can2.unified_prelocks[0].entity, "m3_rev_p")
  assert_true(ip_can2.unified_prelocks[0].escalate_on_missing)
  match ip_can2.unified_prelocks[0].row_id_sources[0] {
    @plan.PrelockRowIdSource::ChildFkReverseLookup(child_entity~, ..) =>
      assert_eq(child_entity, "m3_rev_c")
    _ => fail("expected ChildFkReverseLookup source for cancel_c2")
  }

  // 3. Dual-parent diamond (`demand <- bid_hold -> wallet`):
  // `place_bid` takes Shared(gid) with BOTH [demand, wallet] prelocked in G_tbl order;
  // `close_demand` (cascades to bid_hold -> touches unknown wallets) takes Exclusive(gid)!
  let (dm_auth, dm_ent, (dm_st, dm_cnt)) = @ontology.define_entity(
    M3W1::W,
    "m3_dm_demand",
    fn(m) {
      (
        m.state_col("state", states=["open", "closed"], initial_states=["open"]),
        m.derived_int("active_bids"),
      )
    },
  )
  let (wl_auth, wl_ent, wl_hold) = @ontology.define_entity(
    M3W2::W,
    "m3_dm_wallet",
    fn(m) { m.derived_int("held_bids") },
  )
  let (bh_auth, _bh_ent, (bh_dm, bh_wl, bh_st)) = @ontology.define_entity(
    M3W3::W,
    "m3_dm_bid",
    fn(m) {
      (
        m.fact_ref(dm_ent, "demand_id"),
        m.fact_ref(wl_ent, "wallet_id"),
        m.state_col("state", states=["held", "released"], initial_states=[
          "held",
        ]),
      )
    },
  )
  let bh_is_held = @ontology.Expr::Binary(
    @ontology.BinaryOp::Eq,
    @ontology.field_expr(bh_st),
    @ontology.Expr::LitString("held"),
  )
  let d_dm = dm_auth.define_derived(
    dm_cnt,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="m3_dm_bid",
      group_by_fks=ReadOnlyArray::from_array([
        @ontology.FkPair::new("demand_id"),
      ]),
      agg=@ontology.AggOp::Count,
      filter=Some(bh_is_held),
    ),
  )
  let d_wl = wl_auth.define_derived(
    wl_hold,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="m3_dm_bid",
      group_by_fks=ReadOnlyArray::from_array([
        @ontology.FkPair::new("wallet_id"),
      ]),
      agg=@ontology.AggOp::Count,
      filter=Some(bh_is_held),
    ),
  )
  let b_bh = bh_auth.export_birth(
    "b_bh",
    body=@ontology.patch_stmt([
      @ontology.birth_set(bh_auth, bh_dm, @ontology.Expr::Param("demand_id")),
      @ontology.birth_set(bh_auth, bh_wl, @ontology.Expr::Param("wallet_id")),
      @ontology.birth_state(bh_auth, bh_st, "held"),
    ]),
  )
  let t_close_dm = dm_auth.export_transition(
    "t_close_dm",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([@ontology.patch_state(dm_auth, dm_st, "closed")]),
  )
  let t_rel_bh = bh_auth.export_transition(
    "t_rel_bh",
    from_states=Some(["held"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(bh_auth, bh_st, "released"),
    ]),
  )
  let plan_dm = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m3_diamond_mod",
      entities=[
        dm_auth.build_spec(derived=[d_dm]),
        wl_auth.build_spec(derived=[d_wl]),
        bh_auth.build_spec(),
      ],
      interactions=[
        @ontology.InteractionDecl::new(
          "place_bid",
          params=[
            m3_param("id", @ontology.ColumnValueType::Text),
            m3_param("demand_id", @ontology.ColumnValueType::Text),
            m3_param("wallet_id", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_birth_action(
              "a_pb",
              b_bh,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "close_demand",
          params=[m3_param("demand_id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "a_cd",
              t_close_dm,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("demand_id"),
                extra_filter=None,
              ),
            ),
          ],
        ),
      ],
      cascade_rules=[
        @ontology.bind_transition_on_enter(
          "r_rel_on_close",
          dm_ent,
          cause_state="closed",
          t_rel_bh,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="demand_id",
            scalar=@ontology.ScalarRef::CausePkScalar,
            extra_filter=None,
          ),
        ),
      ],
    ),
  ])
  let ip_pb = plan_dm.interaction("place_bid").unwrap()
  let ip_cd = plan_dm.interaction("close_demand").unwrap()
  let cg_dm = plan_dm.conflict_group(ip_pb.conflict_group_id).unwrap()
  assert_false(cg_dm.is_single_anchor_tree)
  assert_true(cg_dm.whole_group_rc)
  assert_eq(ip_pb.isolation, @plan.IsolationLevel::ReadCommitted)
  assert_eq(ip_cd.isolation, @plan.IsolationLevel::ReadCommitted)
  match (ip_pb.group_gate_mode, ip_cd.group_gate_mode) {
    (
      @plan.GroupGateMode::Shared(gate_id=g1),
      @plan.GroupGateMode::Exclusive(gate_id=g2),
    ) => assert_eq(g1, g2)
    _ =>
      fail("expected Shared(g) for place_bid and Exclusive(g) for close_demand")
  }
  assert_eq(ip_pb.unified_prelocks.length(), 2)
  assert_true(
    ip_pb.unified_prelocks[0].lock_order < ip_pb.unified_prelocks[1].lock_order,
  )
}

///|
test "m03_s1_05: N-04 static child-before-anchor guard prevents prelocking GroupAggregate/Extremum child ahead of anchor" {
  // `m3_n04_child` feeds GroupAggregate on `m3_n04_anchor` (`G_tbl` has edge `child -> anchor`,
  // so `ord(child) < ord(anchor)`!).
  // An interaction with `caller_policy` reading `EntityCol(m3_n04_child, Param("cid"), "tag")`
  // MUST NOT place `m3_n04_child` into `unified_prelocks` ahead of `m3_n04_anchor`!
  let (a_auth, a_ent, a_cnt) = @ontology.define_entity(
    M3W1::W,
    "m3_n04_anchor",
    fn(m) { m.derived_int("cnt") },
  )
  let (c_auth, _c_ent, (c_aid, c_tag)) = @ontology.define_entity(
    M3W2::W,
    "m3_n04_child",
    fn(m) { (m.fact_ref(a_ent, "aid"), m.registered_string("tag")) },
  )
  let _ = c_tag
  let d_cnt = a_auth.define_derived(
    a_cnt,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="m3_n04_child",
      group_by_fks=ReadOnlyArray::from_array([@ontology.FkPair::new("aid")]),
      agg=@ontology.AggOp::Count,
      filter=None,
    ),
  )
  let b_c = c_auth.export_birth(
    "b_c",
    body=@ontology.patch_stmt([
      @ontology.birth_set(c_auth, c_aid, @ontology.Expr::Param("aid")),
      @ontology.birth_set(c_auth, c_tag, @ontology.Expr::LitString("ok")),
    ]),
  )
  let child_pol = @ontology.PolicyExpr::Predicate(
    @ontology.Expr::Binary(
      @ontology.BinaryOp::Eq,
      @ontology.Expr::EntityCol(
        entity="m3_n04_child",
        row_id_expr=@ontology.Expr::Param("ref_cid"),
        col="tag",
      ),
      @ontology.Expr::LitString("ok"),
    ),
  )
  // Case 1: Sole interaction in group -> demoted to Exclusive -> 0 Shared -> Fail-Closed Serializable!
  let plan_sole = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m3_n04_sole",
      entities=[a_auth.build_spec(derived=[d_cnt]), c_auth.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new(
          "add_with_child_pol",
          params=[
            m3_param("id", @ontology.ColumnValueType::Text),
            m3_param("aid", @ontology.ColumnValueType::Text),
            m3_param("ref_cid", @ontology.ColumnValueType::Text),
          ],
          reverify_caller_in_tx=true,
          caller_policy=Some(child_pol),
          actions=[
            @ontology.bind_birth_action(
              "a_bc_pol",
              b_c,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
      ],
    ),
  ])
  let ip_sole = plan_sole.interaction("add_with_child_pol").unwrap()
  assert_eq(ip_sole.isolation, @plan.IsolationLevel::Serializable)
  assert_eq(ip_sole.unified_prelocks.length(), 0)

  // Case 2: Alongside a normal `Shared` `add_plain` -> `add_with_child_pol` MUST be demoted to
  // `Exclusive(gid)` with 0 prelocks (NEVER prelocks `m3_n04_child` before `m3_n04_anchor`!).
  let plan_mix = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m3_n04_mix",
      entities=[a_auth.build_spec(derived=[d_cnt]), c_auth.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new(
          "add_plain",
          params=[
            m3_param("id", @ontology.ColumnValueType::Text),
            m3_param("aid", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_birth_action(
              "a_bc_pl",
              b_c,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "add_with_child_pol",
          params=[
            m3_param("id", @ontology.ColumnValueType::Text),
            m3_param("aid", @ontology.ColumnValueType::Text),
            m3_param("ref_cid", @ontology.ColumnValueType::Text),
          ],
          reverify_caller_in_tx=true,
          caller_policy=Some(child_pol),
          actions=[
            @ontology.bind_birth_action(
              "a_bc_pol2",
              b_c,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
      ],
    ),
  ])
  let ip_pl = plan_mix.interaction("add_plain").unwrap()
  let ip_cp = plan_mix.interaction("add_with_child_pol").unwrap()
  match (ip_pl.group_gate_mode, ip_cp.group_gate_mode) {
    (
      @plan.GroupGateMode::Shared(gate_id=g1),
      @plan.GroupGateMode::Exclusive(gate_id=g2),
    ) => assert_eq(g1, g2)
    _ =>
      fail(
        "N-04: add_with_child_pol must be Exclusive while add_plain is Shared",
      )
  }
  assert_eq(ip_cp.unified_prelocks.length(), 0)
}

///|
test "m03_s1_06: D-08 Layer-1 D.4/D.5/D.6 positive & negative boundaries (anchored Has vs unanchored Has, Extremum prelock, KeyedProjection Fail-Closed)" {
  // 1. Anchored `PolicyExpr::Has(child, child.pid == Param("pid"))` -> Shared with parent prelock!
  //    vs Unanchored `PolicyExpr::Has(child, AllowAll)` -> Exclusive!
  let (p_auth, p_ent, p_cnt) = @ontology.define_entity(M3W1::W, "m3_has_p", fn(
    m,
  ) {
    m.derived_int("cnt")
  })
  let (c_auth, _c_ent, (c_pid, c_seq)) = @ontology.define_entity(
    M3W2::W,
    "m3_has_c",
    fn(m) { (m.fact_ref(p_ent, "pid"), m.fact_int("seq")) },
  )
  let d_ext = p_auth.define_derived(
    p_cnt,
    @ontology.DerivedDef::Extremum(
      source_entity="m3_has_c",
      group_by_fks=ReadOnlyArray::from_array([@ontology.FkPair::new("pid")]),
      kind=@ontology.ExtremumKind::Latest,
      order_col="seq",
      value_col="seq",
      filter=None,
    ),
  )
  let b_c = c_auth.export_birth(
    "b_c",
    body=@ontology.patch_stmt([
      @ontology.birth_set(c_auth, c_pid, @ontology.Expr::Param("pid")),
      @ontology.birth_set(c_auth, c_seq, @ontology.Expr::Param("seq")),
    ]),
  )
  let anchored_has = @ontology.policy_has(
    "m3_has_c",
    @ontology.PolicyExpr::Predicate(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.field_expr(c_pid),
        @ontology.Expr::Param("pid"),
      ),
    ),
  )
  let unanchored_has = @ontology.policy_has(
    "m3_has_c",
    @ontology.PolicyExpr::AllowAll,
  )
  let plan_has = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m3_has_mod",
      entities=[p_auth.build_spec(derived=[d_ext]), c_auth.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new(
          "add_anchored",
          params=[
            m3_param("id", @ontology.ColumnValueType::Text),
            m3_param("pid", @ontology.ColumnValueType::Text),
            m3_param("seq", @ontology.ColumnValueType::Int64),
          ],
          caller_policy=Some(anchored_has),
          actions=[
            @ontology.bind_birth_action(
              "a_anc",
              b_c,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "add_unanchored",
          params=[
            m3_param("id", @ontology.ColumnValueType::Text),
            m3_param("pid", @ontology.ColumnValueType::Text),
            m3_param("seq", @ontology.ColumnValueType::Int64),
          ],
          caller_policy=Some(unanchored_has),
          actions=[
            @ontology.bind_birth_action(
              "a_unanc",
              b_c,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
      ],
    ),
  ])
  let ip_anc = plan_has.interaction("add_anchored").unwrap()
  let ip_unanc = plan_has.interaction("add_unanchored").unwrap()
  match (ip_anc.group_gate_mode, ip_unanc.group_gate_mode) {
    (
      @plan.GroupGateMode::Shared(gate_id=g1),
      @plan.GroupGateMode::Exclusive(gate_id=g2),
    ) => assert_eq(g1, g2)
    _ =>
      fail(
        "expected anchored Has + Extremum = Shared(g), unanchored Has = Exclusive(g)",
      )
  }
  assert_eq(ip_anc.unified_prelocks.length(), 1)
  assert_eq(ip_anc.unified_prelocks[0].entity, "m3_has_p")

  // 2. KeyedProjection host source writer alone -> Fail-Closed Serializable (all Exclusive)!
  let (ks_auth, _ks_ent, (ks_k, ks_v)) = @ontology.define_entity(
    M3W3::W,
    "m3_kp_src",
    fn(m) { (m.fact_string("k"), m.fact_int("v")) },
  )
  let (kh_auth, _kh_ent, (kh_k, kh_sum)) = @ontology.define_entity(
    M3W4::W,
    "m3_kp_host",
    fn(m) { (m.fact_string("k"), m.derived_int("sum_v")) },
  )
  let _ = kh_k
  let d_kp = kh_auth.define_derived(
    kh_sum,
    @ontology.DerivedDef::keyed_projection(
      source_entity="m3_kp_src",
      key_cols=ReadOnlyArray::from_array(["k"]),
      value_expr=@ontology.field_expr(ks_v),
      reducer=Some(@ontology.ProjectionReducer::Count),
    ),
  )
  let b_ks = ks_auth.export_birth(
    "b_ks",
    body=@ontology.patch_stmt([
      @ontology.birth_set(ks_auth, ks_k, @ontology.Expr::Param("k")),
      @ontology.birth_set(ks_auth, ks_v, @ontology.Expr::Param("v")),
    ]),
  )
  let plan_kp = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m3_kp_mod",
      entities=[ks_auth.build_spec(), kh_auth.build_spec(derived=[d_kp])],
      interactions=[
        @ontology.InteractionDecl::new(
          "add_ks",
          params=[
            m3_param("id", @ontology.ColumnValueType::Text),
            m3_param("k", @ontology.ColumnValueType::Text),
            m3_param("v", @ontology.ColumnValueType::Int64),
          ],
          actions=[
            @ontology.bind_birth_action(
              "a_ks",
              b_ks,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
      ],
    ),
  ])
  assert_eq(
    plan_kp.interaction("add_ks").unwrap().isolation,
    @plan.IsolationLevel::Serializable,
  )
}

///|
test "m03_s1_07: D-08 Layer-2 SDG dangerous cycle filter rescues 1-way atomic writes while blocking WW, 2-cycle Write Skew, 3-cycle G-SIb, and self-rw G-SIb" {
  // Helper scenario builder: attach a TimerDecl on entity `m3_sdg_host` so the conflict group
  // enters Layer 2 (`has_blocking_system_entry = true`), then verify exact SDG filtering!

  // -------------------------------------------------------------------------
  // Case A: 1-way atomic writer `t_unidir` (writes `cfg.flag`, read by blocking TimerDecl `tm_a`
  // which writes `host.log` without reading `host.log` or mutating `active_states`) ->
  // ONLY 1 rw edge (`tm_a --rw--> t_unidir`), 0 WW conflict, 0 self-rw -> RESCUED to ReadCommitted!
  // (Also tests D.4 relaxed non-deletable FK Condition 3!)
  // -------------------------------------------------------------------------
  let (cfg_a, cfg_ent_a, cfg_flag_a) = @ontology.define_entity(
    M3W1::W,
    "m3_sdg_cfg_a",
    fn(m) { m.registered_bool("flag") },
  )
  let (host_a, host_ent_a, (ha_due, ha_log, ha_cfg)) = @ontology.define_entity(
    M3W2::W,
    "m3_sdg_host_a",
    fn(m) {
      (
        m.registered_timestamp("due_ms", nullable=true),
        m.registered_bool("log"),
        m.fact_ref(cfg_ent_a, "cfg_id"),
      )
    },
  )
  let _ = (ha_due, ha_cfg)
  let t_flip_a = cfg_a.export_transition(
    "t_flip_a",
    body=@ontology.patch_stmt([
      @ontology.patch_set(cfg_a, cfg_flag_a, @ontology.Expr::LitBool(true)),
    ]),
  )
  let t_tm_a = host_a.export_transition(
    "t_tm_a",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        host_a,
        ha_log,
        @ontology.Expr::EntityCol(
          entity="m3_sdg_cfg_a",
          row_id_expr=@ontology.Expr::LitString("c1"),
          col="flag",
        ),
      ),
    ]),
  )
  let plan_a = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m3_sdg_rescue",
      entities=[
        cfg_a.build_spec(),
        host_a.build_spec(foreign_keys=[
          {
            name: "fk_ha_cfg",
            child_fk_col: "cfg_id",
            target_entity: "m3_sdg_cfg_a",
            parent_ref_col: "id",
          },
        ]),
      ],
      interactions=[
        @ontology.InteractionDecl::new("t_unidir", actions=[
          @ontology.bind_action(
            "a_u",
            t_flip_a,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="c1"),
          ),
        ]),
      ],
      timers=[
        @ontology.TimerDecl::on_transition(
          name="tm_a",
          host=host_ent_a,
          due_at_col="due_ms",
          transition=t_tm_a,
          active_states=[],
        ),
      ],
    ),
  ])
  let ip_unidir = plan_a.interaction("t_unidir").unwrap()
  let cg_a = plan_a.conflict_group(ip_unidir.conflict_group_id).unwrap()
  assert_true(cg_a.has_blocking_system_entry)
  assert_false(cg_a.whole_group_rc)
  // Rescued cleanly in Layer 2!
  assert_eq(ip_unidir.isolation, @plan.IsolationLevel::ReadCommitted)
  assert_false(ip_unidir.requires_step2_runtime_protocol)

  // Case A2: WW conflict in Layer 2 — single-entity atomic writer `t_ww` writes `host.log` which
  // is ALSO written by blocking TimerDecl `tm_a` -> WW conflict promotes `t_ww` to Serializable!
  let t_ww_a = host_a.export_transition(
    "t_ww_a",
    body=@ontology.patch_stmt([
      @ontology.patch_set(host_a, ha_log, @ontology.Expr::LitBool(false)),
    ]),
  )
  let plan_ww = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m3_sdg_ww",
      entities=[cfg_a.build_spec(), host_a.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new("t_ww", actions=[
          @ontology.bind_action(
            "a_ww",
            t_ww_a,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="h1"),
          ),
        ]),
      ],
      timers=[
        @ontology.TimerDecl::on_transition(
          name="tm_ww",
          host=host_ent_a,
          due_at_col="due_ms",
          transition=t_tm_a,
          active_states=[],
        ),
      ],
    ),
  ])
  assert_eq(
    plan_ww.interaction("t_ww").unwrap().isolation,
    @plan.IsolationLevel::Serializable,
  )

  // -------------------------------------------------------------------------
  // Case B: 2-cycle Write Skew (`t_ws` reads y, writes x; `s_ws` reads x, writes y)
  // -> 2 distinct rw edges -> `t_ws` MUST stay Serializable!
  // -------------------------------------------------------------------------
  let (x_b, _x_ent_b, x_v_b) = @ontology.define_entity(M3W1::W, "m3_ws_x", fn(
    m,
  ) {
    m.registered_int("v")
  })
  let (y_b, y_ent_b, (y_v_b, y_st_b, y_due_b)) = @ontology.define_entity(
    M3W2::W,
    "m3_ws_y",
    fn(m) {
      (
        m.registered_int("v"),
        m.state_col("state", states=["open", "done"], initial_states=["open"]),
        m.registered_timestamp("due_ms", nullable=true),
      )
    },
  )
  let _ = y_due_b
  let tr_ws_x = x_b.export_transition(
    "tr_ws_x",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        x_b,
        x_v_b,
        @ontology.Expr::EntityCol(
          entity="m3_ws_y",
          row_id_expr=@ontology.Expr::LitString("y1"),
          col="v",
        ),
      ),
    ]),
  )
  let tr_ws_y = y_b.export_transition(
    "tr_ws_y",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        y_b,
        y_v_b,
        @ontology.Expr::EntityCol(
          entity="m3_ws_x",
          row_id_expr=@ontology.Expr::LitString("x1"),
          col="v",
        ),
      ),
    ]),
  )
  let tr_ws_tm = y_b.export_transition(
    "tr_ws_tm",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([@ontology.patch_state(y_b, y_st_b, "done")]),
  )
  let plan_ws = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m3_sdg_ws",
      entities=[x_b.build_spec(), y_b.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new("t_ws", actions=[
          @ontology.bind_action(
            "a_wsx",
            tr_ws_x,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="x1"),
          ),
        ]),
        @ontology.InteractionDecl::new("s_ws", actions=[
          @ontology.bind_action(
            "a_wsy",
            tr_ws_y,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="y1"),
          ),
        ]),
      ],
      timers=[
        @ontology.TimerDecl::on_transition(
          name="tm_ws",
          host=y_ent_b,
          due_at_col="due_ms",
          transition=tr_ws_tm,
          active_states=["open"],
        ),
      ],
    ),
  ])
  assert_eq(
    plan_ws.interaction("t_ws").unwrap().isolation,
    @plan.IsolationLevel::Serializable,
  )
  assert_eq(
    plan_ws.interaction("s_ws").unwrap().isolation,
    @plan.IsolationLevel::Serializable,
  )

  // -------------------------------------------------------------------------
  // Case C: 3-cycle G-SIb (`s1 --rw(x)--> t_gsib --wr(x)--> s2 --rw(z)--> s1`):
  //   - `t_gsib`: single-entity atomic write to `x.v` (reads NOTHING else!)
  //   - `s1`: reads `x.v`, writes `z.v`
  //   - `s2`: reads `x.v` and `z.v`, writes `host.log`
  // -> 2 distinct rw edges `(s1, t_gsib)` and `(s2, s1)` in the same SDG SCC -> `t_gsib` MUST stay Serializable!
  // -------------------------------------------------------------------------
  let (gx, _gx_ent, gx_v) = @ontology.define_entity(M3W1::W, "m3_gsib_x", fn(
    m,
  ) {
    m.registered_int("v")
  })
  let (gz, _gz_ent, gz_v) = @ontology.define_entity(M3W2::W, "m3_gsib_z", fn(
    m,
  ) {
    m.registered_int("v")
  })
  let (gh, gh_ent, (gh_st, gh_due, gh_log)) = @ontology.define_entity(
    M3W3::W,
    "m3_gsib_h",
    fn(m) {
      (
        m.state_col("state", states=["open", "done"], initial_states=["open"]),
        m.registered_timestamp("due_ms", nullable=true),
        m.registered_int("log"),
      )
    },
  )
  let _ = gh_due
  let tr_gx = gx.export_transition(
    "tr_gx",
    body=@ontology.patch_stmt([
      @ontology.patch_set(gx, gx_v, @ontology.Expr::LitInt(1L)),
    ]),
  )
  let tr_s1 = gz.export_transition(
    "tr_s1",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        gz,
        gz_v,
        @ontology.Expr::EntityCol(
          entity="m3_gsib_x",
          row_id_expr=@ontology.Expr::LitString("x1"),
          col="v",
        ),
      ),
    ]),
  )
  let tr_s2 = gh.export_transition(
    "tr_s2",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        gh,
        gh_log,
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Add,
          @ontology.Expr::EntityCol(
            entity="m3_gsib_x",
            row_id_expr=@ontology.Expr::LitString("x1"),
            col="v",
          ),
          @ontology.Expr::EntityCol(
            entity="m3_gsib_z",
            row_id_expr=@ontology.Expr::LitString("z1"),
            col="v",
          ),
        ),
      ),
    ]),
  )
  let tr_gh_tm = gh.export_transition(
    "tr_gh_tm",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([@ontology.patch_state(gh, gh_st, "done")]),
  )
  let plan_gsib = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m3_sdg_gsib",
      entities=[gx.build_spec(), gz.build_spec(), gh.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new("t_gsib", actions=[
          @ontology.bind_action(
            "a_gx",
            tr_gx,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="x1"),
          ),
        ]),
        @ontology.InteractionDecl::new("s1_x_to_z", actions=[
          @ontology.bind_action(
            "a_s1",
            tr_s1,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="z1"),
          ),
        ]),
        @ontology.InteractionDecl::new("s2_xz_to_h", actions=[
          @ontology.bind_action(
            "a_s2",
            tr_s2,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="h1"),
          ),
        ]),
      ],
      timers=[
        @ontology.TimerDecl::on_transition(
          name="tm_gh",
          host=gh_ent,
          due_at_col="due_ms",
          transition=tr_gh_tm,
          active_states=["open"],
        ),
      ],
    ),
  ])
  assert_eq(
    plan_gsib.interaction("t_gsib").unwrap().isolation,
    @plan.IsolationLevel::Serializable,
  )

  // -------------------------------------------------------------------------
  // Case D: Self-`rw` multi-instance 3-cycle G-SIb (`s_self --rw(x)--> t_self --wr(x)--> s_self --rw(z)--> s_self`):
  //   - `t_self`: single-entity atomic write to `x.v`
  //   - `s_self`: reads `x.v`, reads & writes `h.acc` (`R(s_self) ∩ W(s_self) = {h.acc}`)
  // -> 2 distinct rw edges `(s_self, t_self)` and `(s_self, s_self)` -> `t_self` MUST stay Serializable!
  // -------------------------------------------------------------------------
  let (sx, _sx_ent, sx_v) = @ontology.define_entity(M3W1::W, "m3_selfrw_x", fn(
    m,
  ) {
    m.registered_int("v")
  })
  let (sh, sh_ent, (sh_st, sh_due, sh_acc)) = @ontology.define_entity(
    M3W2::W,
    "m3_selfrw_h",
    fn(m) {
      (
        m.state_col("state", states=["open", "done"], initial_states=["open"]),
        m.registered_timestamp("due_ms", nullable=true),
        m.registered_int("acc"),
      )
    },
  )
  let _ = sh_due
  let tr_sx = sx.export_transition(
    "tr_sx",
    body=@ontology.patch_stmt([
      @ontology.patch_set(sx, sx_v, @ontology.Expr::LitInt(1L)),
    ]),
  )
  let tr_s_self = sh.export_transition(
    "tr_s_self",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        sh,
        sh_acc,
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Add,
          @ontology.field_expr(sh_acc),
          @ontology.Expr::EntityCol(
            entity="m3_selfrw_x",
            row_id_expr=@ontology.Expr::LitString("x1"),
            col="v",
          ),
        ),
      ),
    ]),
  )
  let tr_sh_tm = sh.export_transition(
    "tr_sh_tm",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([@ontology.patch_state(sh, sh_st, "done")]),
  )
  let plan_selfrw = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m3_sdg_selfrw",
      entities=[sx.build_spec(), sh.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new("t_self", actions=[
          @ontology.bind_action(
            "a_sx",
            tr_sx,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="x1"),
          ),
        ]),
        @ontology.InteractionDecl::new("s_self", actions=[
          @ontology.bind_action(
            "a_sh",
            tr_s_self,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="h1"),
          ),
        ]),
      ],
      timers=[
        @ontology.TimerDecl::on_transition(
          name="tm_sh",
          host=sh_ent,
          due_at_col="due_ms",
          transition=tr_sh_tm,
          active_states=["open"],
        ),
      ],
    ),
  ])
  assert_eq(
    plan_selfrw.interaction("t_self").unwrap().isolation,
    @plan.IsolationLevel::Serializable,
  )
}

///|
fn assert_nogate_never_escalates(plan : @plan.CompiledPlan) -> Unit raise {
  for ip in plan.interactions() {
    if ip.group_gate_mode == @plan.GroupGateMode::NoGate {
      for pl in ip.unified_prelocks {
        assert_false(pl.escalate_on_missing)
      }
      match plan.conflict_group(ip.conflict_group_id) {
        Some(cg) => if cg.whole_group_rc { assert_eq(cg.gate_id, None) }
        None => ()
      }
    } else {
      match plan.conflict_group(ip.conflict_group_id) {
        Some(cg) => assert_true(cg.gate_id is Some(_))
        None => fail("missing conflict group for \{ip.name}")
      }
    }
  }
}

///|
fn prelock_has_expr(
  ip : @plan.CompiledInteractionPlan,
  entity : String,
  target_expr : @ontology.Expr,
) -> Bool {
  for pl in ip.unified_prelocks {
    if pl.entity == entity {
      for src in pl.row_id_sources {
        match src {
          @plan.PrelockRowIdSource::ExprSource(expr~, ..) =>
            if expr == target_expr {
              return true
            }
          _ => ()
        }
      }
    }
  }
  false
}

///|
test "m03_s1_08: DEF-M03-S1-01 row-level prelock coverage across mutable Lookup update, root MatchKeyOrBorn+Lookup, MatchBorn downward cascade, MatchBorn reverse Lookup, and multi-action interactions" {
  // -------------------------------------------------------------------------
  // Probe 1A: Mutable Lookup `pointer_fk` update with static `Param("new_tid")` +
  // unrelated `caller_policy` reading `EntityCol(target, Param("caller_tid"), "code")`.
  // MUST either prelock BOTH `Param("new_tid")` & `Param("caller_tid")` OR demote to Exclusive!
  // -------------------------------------------------------------------------
  let (t1_auth, t1_ent, t1_code) = @ontology.define_entity(M3W1::W, "m3_p1_t", fn(
    m,
  ) {
    m.fact_string("code")
  })
  let _ = t1_ent
  let (h1_auth, _h1_ent, (h1_tid, h1_tcode, h1_alt)) = @ontology.define_entity(
    M3W2::W,
    "m3_p1_h",
    fn(m) {
      (
        m.registered_string("tid"),
        m.derived_string("t_code"),
        m.registered_string("alt_tid"),
      )
    },
  )
  let d1_lkp = h1_auth.define_derived(
    h1_tcode,
    @ontology.DerivedDef::Lookup(
      pointer_fk=@ontology.FkPair::new("tid"),
      target_entity="m3_p1_t",
      target_col="code",
    ),
  )
  let b_t1 = t1_auth.export_birth(
    "b_t1",
    body=@ontology.patch_stmt([
      @ontology.birth_set(t1_auth, t1_code, @ontology.Expr::Param("code")),
    ]),
  )
  let tr_repoint_static = h1_auth.export_transition(
    "tr_repoint_static",
    body=@ontology.patch_stmt([
      @ontology.patch_set(h1_auth, h1_tid, @ontology.Expr::Param("new_tid")),
    ]),
  )
  let tr_repoint_dynamic = h1_auth.export_transition(
    "tr_repoint_dynamic",
    body=@ontology.patch_stmt([
      @ontology.patch_set(h1_auth, h1_tid, @ontology.field_expr(h1_alt)),
    ]),
  )
  let pol_t1_caller = @ontology.PolicyExpr::Predicate(
    @ontology.Expr::Binary(
      @ontology.BinaryOp::Eq,
      @ontology.Expr::EntityCol(
        entity="m3_p1_t",
        row_id_expr=@ontology.Expr::Param("caller_tid"),
        col="code",
      ),
      @ontology.Expr::LitString("ok"),
    ),
  )
  let plan_p1 = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m3_probe1_mod",
      entities=[
        t1_auth.build_spec(),
        h1_auth.build_spec(
          foreign_keys=[
            {
              name: "fk_m3_p1_h_tid",
              child_fk_col: "tid",
              target_entity: "m3_p1_t",
              parent_ref_col: "id",
            },
          ],
          derived=[d1_lkp],
        ),
      ],
      interactions=[
        @ontology.InteractionDecl::new(
          "create_t1",
          params=[
            m3_param("id", @ontology.ColumnValueType::Text),
            m3_param("code", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_birth_action(
              "a_bt1",
              b_t1,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "repoint_static",
          params=[
            m3_param("hid", @ontology.ColumnValueType::Text),
            m3_param("new_tid", @ontology.ColumnValueType::Text),
            m3_param("caller_tid", @ontology.ColumnValueType::Text),
          ],
          reverify_caller_in_tx=true,
          caller_policy=Some(pol_t1_caller),
          actions=[
            @ontology.bind_action(
              "a_rp_s",
              tr_repoint_static,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("hid"),
                extra_filter=None,
              ),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "repoint_dynamic",
          params=[
            m3_param("hid", @ontology.ColumnValueType::Text),
            m3_param("caller_tid", @ontology.ColumnValueType::Text),
          ],
          reverify_caller_in_tx=true,
          caller_policy=Some(pol_t1_caller),
          actions=[
            @ontology.bind_action(
              "a_rp_d",
              tr_repoint_dynamic,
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
  let ip_rps = plan_p1.interaction("repoint_static").unwrap()
  let ip_rpd = plan_p1.interaction("repoint_dynamic").unwrap()
  // Static repoint: if Shared, MUST prelock BOTH `Param("new_tid")` AND `Param("caller_tid")`!
  match ip_rps.group_gate_mode {
    @plan.GroupGateMode::Shared(..) => {
      assert_true(
        prelock_has_expr(ip_rps, "m3_p1_t", @ontology.Expr::Param("new_tid")),
      )
      assert_true(
        prelock_has_expr(ip_rps, "m3_p1_t", @ontology.Expr::Param("caller_tid")),
      )
    }
    @plan.GroupGateMode::Exclusive(..) => ()
    @plan.GroupGateMode::NoGate =>
      fail("repoint_static cannot be NoGate with create_t1 root birth")
  }
  // Dynamic repoint (`tid = TargetCol(h, "alt_tid")`): CANNOT prelock target -> MUST be Exclusive!
  match ip_rpd.group_gate_mode {
    @plan.GroupGateMode::Exclusive(..) => ()
    _ =>
      fail(
        "Probe 1B: dynamic Lookup pointer_fk update must fail-closed to Exclusive",
      )
  }
  assert_nogate_never_escalates(plan_p1)

  // -------------------------------------------------------------------------
  // Probe 2: Root-anchor `MatchKeyOrBorn` with forward `Lookup` + unrelated `Target` `caller_policy`.
  // `on_born` sets `tid = Param("new_tid")` while `caller_policy` reads `Param("caller_tid")`.
  // MUST prelock `Param("new_tid")` (or demote to Exclusive)!
  // -------------------------------------------------------------------------
  let (t2_auth, t2_ent, t2_code) = @ontology.define_entity(M3W1::W, "m3_p2_t", fn(
    m,
  ) {
    m.fact_string("code")
  })
  let (h2_auth, _h2_ent, (h2_tid, h2_tcode, h2_cnt)) = @ontology.define_entity(
    M3W2::W,
    "m3_p2_h",
    fn(m) {
      (
        m.fact_ref(t2_ent, "tid"),
        m.derived_string("t_code"),
        m.registered_int("cnt"),
      )
    },
  )
  let d2_lkp = h2_auth.define_derived(
    h2_tcode,
    @ontology.DerivedDef::Lookup(
      pointer_fk=@ontology.FkPair::new("tid"),
      target_entity="m3_p2_t",
      target_col="code",
    ),
  )
  let b_t2 = t2_auth.export_birth(
    "b_t2",
    body=@ontology.patch_stmt([
      @ontology.birth_set(t2_auth, t2_code, @ontology.Expr::Param("code")),
    ]),
  )
  let kob_h2 = h2_auth.export_birth(
    "kob_h2",
    is_key_or_born=true,
    body=@ontology.TransitionStmt::KeyOrBornBranch(
      on_born=@ontology.patch_stmt([
        @ontology.birth_set(h2_auth, h2_tid, @ontology.Expr::Param("new_tid")),
        @ontology.birth_set(h2_auth, h2_cnt, @ontology.Expr::LitInt(1L)),
      ]),
      on_existing=@ontology.patch_stmt([
        @ontology.patch_add(h2_auth, h2_cnt, @ontology.Expr::LitInt(1L)),
      ]),
    ),
  )
  let pol_t2_caller = @ontology.PolicyExpr::Predicate(
    @ontology.Expr::Binary(
      @ontology.BinaryOp::Eq,
      @ontology.Expr::EntityCol(
        entity="m3_p2_t",
        row_id_expr=@ontology.Expr::Param("caller_tid"),
        col="code",
      ),
      @ontology.Expr::LitString("ok"),
    ),
  )
  let plan_p2 = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m3_probe2_mod",
      entities=[
        t2_auth.build_spec(),
        h2_auth.build_spec(
          foreign_keys=[
            {
              name: "fk_m3_p2_h_tid",
              child_fk_col: "tid",
              target_entity: "m3_p2_t",
              parent_ref_col: "id",
            },
          ],
          derived=[d2_lkp],
        ),
      ],
      interactions=[
        @ontology.InteractionDecl::new(
          "create_t2",
          params=[
            m3_param("id", @ontology.ColumnValueType::Text),
            m3_param("code", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_birth_action(
              "a_bt2",
              b_t2,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "upsert_h2",
          params=[
            m3_param("hid", @ontology.ColumnValueType::Text),
            m3_param("new_tid", @ontology.ColumnValueType::Text),
            m3_param("caller_tid", @ontology.ColumnValueType::Text),
          ],
          reverify_caller_in_tx=true,
          caller_policy=Some(pol_t2_caller),
          actions=[
            @ontology.bind_birth_action(
              "a_uh2",
              kob_h2,
              id_expr=@ontology.Expr::Param("hid"),
            ),
          ],
        ),
      ],
    ),
  ])
  let ip_uh2 = plan_p2.interaction("upsert_h2").unwrap()
  match ip_uh2.group_gate_mode {
    @plan.GroupGateMode::Shared(..) => {
      assert_true(
        prelock_has_expr(ip_uh2, "m3_p2_t", @ontology.Expr::Param("new_tid")),
      )
      assert_true(
        prelock_has_expr(ip_uh2, "m3_p2_t", @ontology.Expr::Param("caller_tid")),
      )
    }
    @plan.GroupGateMode::Exclusive(..) => ()
    @plan.GroupGateMode::NoGate => fail("Probe 2: upsert_h2 cannot be NoGate")
  }
  assert_nogate_never_escalates(plan_p2)

  // -------------------------------------------------------------------------
  // Probe 3: Root-anchor `MatchBorn` + downward `CausePkScalar` cascade +
  // unrelated `Root` `caller_policy` reading `Param("other_rid")`.
  // `birth_r` does NOT lock `Param("rid")` -> MUST Fail-Closed to Exclusive!
  // Also tests multi-action `[MatchConst(r, "r0"), MatchBorn(r, Param("rid"))]`.
  // -------------------------------------------------------------------------
  let (r3_auth, r3_ent, r3_st) = @ontology.define_entity(M3W1::W, "m3_p3_r", fn(
    m,
  ) {
    m.state_col("state", states=["init", "closed"], initial_states=["init"])
  })
  let (c3_auth, _c3_ent, (c3_rid, c3_st)) = @ontology.define_entity(
    M3W2::W,
    "m3_p3_c",
    fn(m) {
      (
        m.fact_ref(r3_ent, "rid"),
        m.state_col("state", states=["pending", "synced"], initial_states=[
          "pending",
        ]),
      )
    },
  )
  let b_r3 = r3_auth.export_birth(
    "b_r3",
    body=@ontology.patch_stmt([@ontology.birth_state(r3_auth, r3_st, "init")]),
  )
  let t_close_r3 = r3_auth.export_transition(
    "t_close_r3",
    from_states=Some(["init"]),
    body=@ontology.patch_stmt([@ontology.patch_state(r3_auth, r3_st, "closed")]),
  )
  let b_c3 = c3_auth.export_birth(
    "b_c3",
    body=@ontology.patch_stmt([
      @ontology.birth_set(c3_auth, c3_rid, @ontology.Expr::Param("rid")),
      @ontology.birth_state(c3_auth, c3_st, "pending"),
    ]),
  )
  let t_sync_c3 = c3_auth.export_transition(
    "t_sync_c3",
    from_states=Some(["pending"]),
    body=@ontology.patch_stmt([@ontology.patch_state(c3_auth, c3_st, "synced")]),
  )
  let pol_r3_other = @ontology.PolicyExpr::Predicate(
    @ontology.Expr::Binary(
      @ontology.BinaryOp::Eq,
      @ontology.Expr::EntityCol(
        entity="m3_p3_r",
        row_id_expr=@ontology.Expr::Param("other_rid"),
        col="state",
      ),
      @ontology.Expr::LitString("init"),
    ),
  )
  let plan_p3 = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m3_probe3_mod",
      entities=[r3_auth.build_spec(), c3_auth.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new(
          "birth_r3",
          params=[
            m3_param("rid", @ontology.ColumnValueType::Text),
            m3_param("other_rid", @ontology.ColumnValueType::Text),
          ],
          reverify_caller_in_tx=true,
          caller_policy=Some(pol_r3_other),
          actions=[
            @ontology.bind_birth_action(
              "a_br3",
              b_r3,
              id_expr=@ontology.Expr::Param("rid"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "multi_close_and_birth_r3",
          params=[m3_param("rid", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "a_cr3",
              t_close_r3,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="r0"),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=0,
            ),
            @ontology.bind_birth_action(
              "a_br3_m",
              b_r3,
              id_expr=@ontology.Expr::Param("rid"),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=1,
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "add_c3",
          params=[
            m3_param("cid", @ontology.ColumnValueType::Text),
            m3_param("rid", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_birth_action(
              "a_bc3",
              b_c3,
              id_expr=@ontology.Expr::Param("cid"),
            ),
          ],
        ),
      ],
      cascade_rules=[
        @ontology.bind_transition_on_enter(
          "r_sync_on_r3_init",
          r3_ent,
          cause_state="init",
          t_sync_c3,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="rid",
            scalar=@ontology.ScalarRef::CausePkScalar,
            extra_filter=None,
          ),
          order=Some(@ontology.OrderSpec::ConstOrder(1L)),
        ),
      ],
    ),
  ])
  let ip_br3 = plan_p3.interaction("birth_r3").unwrap()
  let ip_mbr3 = plan_p3.interaction("multi_close_and_birth_r3").unwrap()
  match ip_br3.group_gate_mode {
    @plan.GroupGateMode::Exclusive(..) => ()
    _ =>
      fail(
        "Probe 3A: root MatchBorn with downward CausePkScalar cascade must fail-closed to Exclusive",
      )
  }
  match ip_mbr3.group_gate_mode {
    @plan.GroupGateMode::Exclusive(..) => ()
    _ =>
      fail(
        "Probe 3B: multi-action with root MatchBorn + downward cascade must fail-closed to Exclusive",
      )
  }
  assert_nogate_never_escalates(plan_p3)

  // -------------------------------------------------------------------------
  // Probe 4: Root-anchor `MatchBorn` triggering active `LookupReverseRefresh`
  // (`t4.code` is mutable -> `rev_act=true`) + unrelated `Target` `caller_policy`,
  // PLUS multi-action `[MatchConst(t4, "t0"), MatchBorn(t4, Param("tid"))]`.
  // `birth_t4` does NOT lock `Param("tid")` -> MUST Fail-Closed to Exclusive!
  // -------------------------------------------------------------------------
  let (t4_auth, t4_ent, t4_code) = @ontology.define_entity(M3W1::W, "m3_p4_t", fn(
    m,
  ) {
    m.registered_string("code")
  })
  let (h4_auth, _h4_ent, (h4_tid, h4_tcode)) = @ontology.define_entity(
    M3W2::W,
    "m3_p4_h",
    fn(m) { (m.fact_ref(t4_ent, "tid"), m.derived_string("t_code")) },
  )
  let d4_lkp = h4_auth.define_derived(
    h4_tcode,
    @ontology.DerivedDef::Lookup(
      pointer_fk=@ontology.FkPair::new("tid"),
      target_entity="m3_p4_t",
      target_col="code",
    ),
  )
  let b_t4 = t4_auth.export_birth(
    "b_t4",
    body=@ontology.patch_stmt([
      @ontology.birth_set(t4_auth, t4_code, @ontology.Expr::Param("code")),
    ]),
  )
  let tr_upd_t4 = t4_auth.export_transition(
    "tr_upd_t4",
    body=@ontology.patch_stmt([
      @ontology.patch_set(t4_auth, t4_code, @ontology.Expr::Param("code")),
    ]),
  )
  let b_h4 = h4_auth.export_birth(
    "b_h4",
    body=@ontology.patch_stmt([
      @ontology.birth_set(h4_auth, h4_tid, @ontology.Expr::Param("tid")),
    ]),
  )
  let pol_t4_other = @ontology.PolicyExpr::Predicate(
    @ontology.Expr::Binary(
      @ontology.BinaryOp::Eq,
      @ontology.Expr::EntityCol(
        entity="m3_p4_t",
        row_id_expr=@ontology.Expr::Param("other_tid"),
        col="code",
      ),
      @ontology.Expr::LitString("ok"),
    ),
  )
  let plan_p4 = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m3_probe4_mod",
      entities=[t4_auth.build_spec(), h4_auth.build_spec(derived=[d4_lkp])],
      interactions=[
        @ontology.InteractionDecl::new(
          "birth_t4",
          params=[
            m3_param("tid", @ontology.ColumnValueType::Text),
            m3_param("other_tid", @ontology.ColumnValueType::Text),
            m3_param("code", @ontology.ColumnValueType::Text),
          ],
          reverify_caller_in_tx=true,
          caller_policy=Some(pol_t4_other),
          actions=[
            @ontology.bind_birth_action(
              "a_bt4",
              b_t4,
              id_expr=@ontology.Expr::Param("tid"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "upd_t4",
          params=[
            m3_param("tid", @ontology.ColumnValueType::Text),
            m3_param("code", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_action(
              "a_ut4",
              tr_upd_t4,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("tid"),
                extra_filter=None,
              ),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "multi_upd_and_birth_t4",
          params=[
            m3_param("tid", @ontology.ColumnValueType::Text),
            m3_param("code", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_action(
              "a_ut4_m",
              tr_upd_t4,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="t0"),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=0,
            ),
            @ontology.bind_birth_action(
              "a_bt4_m",
              b_t4,
              id_expr=@ontology.Expr::Param("tid"),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=1,
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "birth_h4",
          params=[
            m3_param("hid", @ontology.ColumnValueType::Text),
            m3_param("tid", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_birth_action(
              "a_bh4",
              b_h4,
              id_expr=@ontology.Expr::Param("hid"),
            ),
          ],
        ),
      ],
    ),
  ])
  let ip_bt4 = plan_p4.interaction("birth_t4").unwrap()
  let ip_mbt4 = plan_p4.interaction("multi_upd_and_birth_t4").unwrap()
  let ip_ut4 = plan_p4.interaction("upd_t4").unwrap()
  match ip_bt4.group_gate_mode {
    @plan.GroupGateMode::Exclusive(..) => ()
    _ =>
      fail(
        "Probe 4A: root MatchBorn triggering active LookupReverseRefresh must fail-closed to Exclusive",
      )
  }
  match ip_mbt4.group_gate_mode {
    @plan.GroupGateMode::Exclusive(..) => ()
    _ =>
      fail(
        "Probe 4B: multi-action MatchConst + MatchBorn triggering active LookupReverseRefresh must fail-closed to Exclusive",
      )
  }
  // Contrast: normal `upd_t4(tid)` locks `Param("tid")` explicitly -> remains Shared!
  match ip_ut4.group_gate_mode {
    @plan.GroupGateMode::Shared(..) => ()
    _ =>
      fail(
        "Probe 4 contrast: upd_t4 explicitly locking root target must stay Shared",
      )
  }
  assert_nogate_never_escalates(plan_p4)
}

///|
test "m03_s1_09: DEF-M03-S1-02 invariant escalate_on_missing == true ==> group_gate_mode != NoGate across single-anchor trees and cross-row prelocks" {
  // 1. Single-anchor tree with 0 root births, 0 Exclusive, 0 child reverse lookups -> NoGate + escalate_on_missing == false!
  let (p_auth, p_ent, p_cnt) = @ontology.define_entity(M3W1::W, "m3_ng_p", fn(
    m,
  ) {
    m.derived_int("cnt")
  })
  let (c_auth, _c_ent, c_pid) = @ontology.define_entity(M3W2::W, "m3_ng_c", fn(
    m,
  ) {
    m.fact_ref(p_ent, "pid")
  })
  let d_cnt = p_auth.define_derived(
    p_cnt,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="m3_ng_c",
      group_by_fks=ReadOnlyArray::from_array([@ontology.FkPair::new("pid")]),
      agg=@ontology.AggOp::Count,
      filter=None,
    ),
  )
  let b_c = c_auth.export_birth(
    "b_c",
    body=@ontology.patch_stmt([
      @ontology.birth_set(c_auth, c_pid, @ontology.Expr::Param("pid")),
    ]),
  )
  let plan_ng = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m3_ng_mod",
      entities=[p_auth.build_spec(derived=[d_cnt]), c_auth.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new(
          "add_c",
          params=[
            m3_param("id", @ontology.ColumnValueType::Text),
            m3_param("pid", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_birth_action(
              "a_bc",
              b_c,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
      ],
    ),
  ])
  let ip_ng = plan_ng.interaction("add_c").unwrap()
  assert_eq(ip_ng.group_gate_mode, @plan.GroupGateMode::NoGate)
  assert_eq(ip_ng.unified_prelocks.length(), 1)
  assert_false(ip_ng.unified_prelocks[0].escalate_on_missing)
  assert_nogate_never_escalates(plan_ng)

  // 2. Single-entity cross-row EntityCol prelock (0 root births -> NoGate + escalate_on_missing == false)
  let (cfg_auth, _cfg_ent, cfg_flag) = @ontology.define_entity(
    M3W3::W,
    "m3_ng_cfg",
    fn(m) { m.registered_bool("flag") },
  )
  let tr_copy = cfg_auth.export_transition(
    "tr_copy",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        cfg_auth,
        cfg_flag,
        @ontology.Expr::EntityCol(
          entity="m3_ng_cfg",
          row_id_expr=@ontology.Expr::LitString("c2"),
          col="flag",
        ),
      ),
    ]),
  )
  let plan_cfg = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m3_ng_cfg_mod",
      entities=[cfg_auth.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new("copy_cfg", actions=[
          @ontology.bind_action(
            "a_cp",
            tr_copy,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="c1"),
          ),
        ]),
      ],
    ),
  ])
  let ip_cfg = plan_cfg.interaction("copy_cfg").unwrap()
  assert_eq(ip_cfg.group_gate_mode, @plan.GroupGateMode::NoGate)
  assert_eq(ip_cfg.unified_prelocks.length(), 1)
  assert_false(ip_cfg.unified_prelocks[0].escalate_on_missing)
  assert_nogate_never_escalates(plan_cfg)

  // 3. Same single-anchor tree WITH root birth `create_p` -> Shared(gid) + escalate_on_missing == true!
  let b_p = p_auth.export_birth("b_p", body=@ontology.patch_stmt([]))
  let plan_with_birth = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m3_ng_with_birth",
      entities=[p_auth.build_spec(derived=[d_cnt]), c_auth.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new(
          "create_p",
          params=[m3_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_birth_action(
              "a_bp",
              b_p,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "add_c",
          params=[
            m3_param("id", @ontology.ColumnValueType::Text),
            m3_param("pid", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_birth_action(
              "a_bc2",
              b_c,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
      ],
    ),
  ])
  let ip_add_b = plan_with_birth.interaction("add_c").unwrap()
  match ip_add_b.group_gate_mode {
    @plan.GroupGateMode::Shared(..) => ()
    _ => fail("expected Shared group gate when root birth exists")
  }
  assert_true(ip_add_b.unified_prelocks[0].escalate_on_missing)
  assert_nogate_never_escalates(plan_with_birth)
}
