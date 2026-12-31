///|
/// `M-01-S1` Plan 1A (`REQ-01` + `REQ-02`, `D-01`) Planner Static Invariant Unit Tests
/// (pure FFI-free, runs across `native` + `js` + `wasm-gc`):
/// 1. Single-anchor tree WITHOUT `allow_external_receipt` retains `GroupGateMode::NoGate`;
/// 2. Same single-anchor tree WITH `allow_external_receipt=true` allocates `"_Gate_Group_<gid>"`
///    and assigns `ReadCommitted + Shared(gid)` (never `NoGate`, never needlessly `Serializable`);
/// 3. Trivial single-birth 1-interaction group with `allow_external_receipt=true` also forbids `NoGate`;
/// 4. Multi-anchor group with `allow_external_receipt=true` assigns `ReadCommitted + Shared(gid)`;
/// 5. Layer-2 (`whole_group_rc == false` with blocking `TimerDecl`) rescues a disjoint PK-point
///    interaction when `allow_external_receipt=false`, but forces it to remain `in_core` (`Serializable`)
///    when `allow_external_receipt=true`.

///|
priv enum Plan1aRoom {
  Witness
}

///|
priv enum Plan1aGuest {
  Witness
}

///|
priv enum Plan1aSeat {
  Witness
}

///|
priv enum Plan1aTask {
  Witness
}

///|
fn plan1a_param(
  name : String,
  value_type : @ontology.ColumnValueType,
  required~ : Bool = true,
) -> @ontology.ParamDecl {
  { name, value_type, required, }
}

///|
test "m01_s1_plan: single-anchor tree retains NoGate without allow_external_receipt and allocates Shared gate with allow_external_receipt" {
  fn build_single_anchor(allow_rcpt : Bool) -> @plan.CompiledPlan raise {
    let (r_auth, r_ent, r_st) = @ontology.define_entity(
      Plan1aRoom::Witness,
      "p1a_p_room",
      fn(m) {
        m.state_col("state", states=["open", "closed"], initial_states=["open"])
      },
    )
    let (s_auth, _s_ent, (s_rid, s_st)) = @ontology.define_entity(
      Plan1aSeat::Witness,
      "p1a_p_seat",
      fn(m) {
        let rid = m.fact_ref(r_ent, "room_id")
        let st = m.state_col("state", states=["active", "released"], initial_states=[
          "active",
        ])
        (rid, st)
      },
    )
    let b_seat = s_auth.export_birth(
      "b_seat",
      body=@ontology.patch_stmt([
        @ontology.birth_set(s_auth, s_rid, @ontology.Expr::Param("room_id")),
        @ontology.birth_state(s_auth, s_st, "active"),
      ]),
    )
    let tr_close = r_auth.export_transition(
      "tr_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([@ontology.patch_state(r_auth, r_st, "closed")]),
    )
    let claim_policy = @ontology.PolicyExpr::And(
      @ontology.PolicyExpr::Predicate(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.Expr::EntityCol(
            entity="p1a_p_room",
            row_id_expr=@ontology.Expr::Param("room_id"),
            col="state",
          ),
          @ontology.Expr::LitString("open"),
        ),
      ),
      @ontology.PolicyExpr::Not(
        @ontology.PolicyExpr::Has(
          entity="p1a_p_seat",
          predicate=@ontology.PolicyExpr::Predicate(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::And,
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.field_expr(s_rid),
                @ontology.Expr::Param("room_id"),
              ),
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.field_expr(s_st),
                @ontology.Expr::LitString("active"),
              ),
            ),
          ),
        ),
      ),
    )
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "p1a_sa_plan_mod",
        entities=[r_auth.build_spec(), s_auth.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "claim_seat",
            params=[
              plan1a_param("seat_id", @ontology.ColumnValueType::Text),
              plan1a_param("room_id", @ontology.ColumnValueType::Text),
            ],
            allow_external_receipt=allow_rcpt,
            caller_policy=Some(claim_policy),
            actions=[
              @ontology.bind_birth_action(
                "acs",
                b_seat,
                id_expr=@ontology.Expr::Param("seat_id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "close_room",
            params=[plan1a_param("room_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "acr",
                tr_close,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("room_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
      ),
    ])
  }

  // Without `allow_external_receipt`: single-anchor tree retains `NoGate` fast path
  let p_no_rcpt = build_single_anchor(false)
  assert_eq(p_no_rcpt.conflict_groups().length(), 1)
  assert_eq(p_no_rcpt.conflict_groups()[0].is_single_anchor_tree, true)
  assert_eq(p_no_rcpt.conflict_groups()[0].whole_group_rc, true)
  assert_eq(p_no_rcpt.conflict_groups()[0].gate_id, None)
  let cs0 = p_no_rcpt.interaction("claim_seat").unwrap()
  let cr0 = p_no_rcpt.interaction("close_room").unwrap()
  assert_eq(cs0.isolation, @plan.IsolationLevel::ReadCommitted)
  assert_eq(cs0.group_gate_mode, @plan.GroupGateMode::NoGate)
  assert_eq(cr0.isolation, @plan.IsolationLevel::ReadCommitted)
  assert_eq(cr0.group_gate_mode, @plan.GroupGateMode::NoGate)
  assert_eq(
    p_no_rcpt.interaction_decl("claim_seat").unwrap().allow_external_receipt,
    false,
  )

  // With `allow_external_receipt=true`: single-anchor tree stays `ReadCommitted`
  // but allocates `"_Gate_Group_<gid>"` and assigns `Shared(gid)` to ALL peers in the group
  let p_rcpt = build_single_anchor(true)
  assert_eq(p_rcpt.conflict_groups().length(), 1)
  assert_eq(p_rcpt.conflict_groups()[0].is_single_anchor_tree, true)
  assert_eq(p_rcpt.conflict_groups()[0].whole_group_rc, true)
  let gid = match p_rcpt.conflict_groups()[0].gate_id {
    Some(g) => g
    None =>
      fail("expected allocated group gate_id when allow_external_receipt=true")
  }
  let cs1 = p_rcpt.interaction("claim_seat").unwrap()
  let cr1 = p_rcpt.interaction("close_room").unwrap()
  assert_eq(cs1.isolation, @plan.IsolationLevel::ReadCommitted)
  assert_eq(cs1.group_gate_mode, @plan.GroupGateMode::Shared(gate_id=gid))
  assert_eq(cr1.isolation, @plan.IsolationLevel::ReadCommitted)
  assert_eq(cr1.group_gate_mode, @plan.GroupGateMode::Shared(gate_id=gid))
  assert_eq(
    p_rcpt.interaction_decl("claim_seat").unwrap().allow_external_receipt,
    true,
  )
}

///|
test "m01_s1_plan: trivial single-birth group forbids NoGate when allow_external_receipt=true" {
  fn build_trivial_birth(allow_rcpt : Bool) -> @plan.CompiledPlan raise {
    let (r_auth, _r_ent, r_st) = @ontology.define_entity(
      Plan1aRoom::Witness,
      "p1a_tb_room",
      fn(m) {
        m.state_col("state", states=["open", "closed"], initial_states=["open"])
      },
    )
    let b_room = r_auth.export_birth(
      "b_room",
      body=@ontology.patch_stmt([@ontology.birth_state(r_auth, r_st, "open")]),
    )
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "p1a_tb_mod",
        entities=[r_auth.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "mk_room",
            params=[plan1a_param("room_id", @ontology.ColumnValueType::Text)],
            allow_external_receipt=allow_rcpt,
            actions=[
              @ontology.bind_birth_action(
                "amr",
                b_room,
                id_expr=@ontology.Expr::Param("room_id"),
              ),
            ],
          ),
        ],
      ),
    ])
  }

  let p0 = build_trivial_birth(false)
  assert_eq(p0.conflict_groups()[0].gate_id, None)
  assert_eq(
    p0.interaction("mk_room").unwrap().group_gate_mode,
    @plan.GroupGateMode::NoGate,
  )

  let p1 = build_trivial_birth(true)
  let gid = match p1.conflict_groups()[0].gate_id {
    Some(g) => g
    None =>
      fail(
        "expected group gate on trivial birth with allow_external_receipt=true",
      )
  }
  assert_eq(
    p1.interaction("mk_room").unwrap().isolation,
    @plan.IsolationLevel::ReadCommitted,
  )
  assert_eq(
    p1.interaction("mk_room").unwrap().group_gate_mode,
    @plan.GroupGateMode::Shared(gate_id=gid),
  )
}

///|
test "m01_s1_plan: multi-anchor group with allow_external_receipt assigns Shared gate" {
  let (r_auth, r_ent, r_st) = @ontology.define_entity(
    Plan1aRoom::Witness,
    "p1a_pm_room",
    fn(m) {
      m.state_col("state", states=["open", "closed"], initial_states=["open"])
    },
  )
  let (g_auth, g_ent, g_st) = @ontology.define_entity(
    Plan1aGuest::Witness,
    "p1a_pm_guest",
    fn(m) {
      m.state_col("state", states=["active", "frozen"], initial_states=[
        "active",
      ])
    },
  )
  let (s_auth, _s_ent, (s_rid, s_gid, s_st)) = @ontology.define_entity(
    Plan1aSeat::Witness,
    "p1a_pm_seat",
    fn(m) {
      let rid = m.fact_ref(r_ent, "room_id")
      let gid = m.fact_ref(g_ent, "guest_id")
      let st = m.state_col("state", states=["active", "released"], initial_states=[
        "active",
      ])
      (rid, gid, st)
    },
  )
  let b_seat = s_auth.export_birth(
    "b_seat",
    body=@ontology.patch_stmt([
      @ontology.birth_set(s_auth, s_rid, @ontology.Expr::Param("room_id")),
      @ontology.birth_set(s_auth, s_gid, @ontology.Expr::Param("guest_id")),
      @ontology.birth_state(s_auth, s_st, "active"),
    ]),
  )
  let tr_close = r_auth.export_transition(
    "tr_close",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([@ontology.patch_state(r_auth, r_st, "closed")]),
  )
  let tr_freeze = g_auth.export_transition(
    "tr_freeze",
    from_states=Some(["active"]),
    body=@ontology.patch_stmt([@ontology.patch_state(g_auth, g_st, "frozen")]),
  )
  let claim_policy = @ontology.PolicyExpr::Predicate(
    @ontology.Expr::Binary(
      @ontology.BinaryOp::And,
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::EntityCol(
          entity="p1a_pm_room",
          row_id_expr=@ontology.Expr::Param("room_id"),
          col="state",
        ),
        @ontology.Expr::LitString("open"),
      ),
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::EntityCol(
          entity="p1a_pm_guest",
          row_id_expr=@ontology.Expr::Param("guest_id"),
          col="state",
        ),
        @ontology.Expr::LitString("active"),
      ),
    ),
  )
  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "p1a_pm_mod",
      entities=[r_auth.build_spec(), g_auth.build_spec(), s_auth.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new(
          "claim_seat_multi",
          params=[
            plan1a_param("seat_id", @ontology.ColumnValueType::Text),
            plan1a_param("room_id", @ontology.ColumnValueType::Text),
            plan1a_param("guest_id", @ontology.ColumnValueType::Text),
          ],
          allow_external_receipt=true,
          caller_policy=Some(claim_policy),
          actions=[
            @ontology.bind_birth_action(
              "acsm",
              b_seat,
              id_expr=@ontology.Expr::Param("seat_id"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "close_room",
          params=[plan1a_param("room_id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "acr",
              tr_close,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("room_id"),
                extra_filter=None,
              ),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "freeze_guest",
          params=[plan1a_param("guest_id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "afg",
              tr_freeze,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("guest_id"),
                extra_filter=None,
              ),
            ),
          ],
        ),
      ],
    ),
  ])
  assert_eq(plan.conflict_groups().length(), 1)
  assert_eq(plan.conflict_groups()[0].is_single_anchor_tree, false)
  let gid = match plan.conflict_groups()[0].gate_id {
    Some(g) => g
    None => fail("expected group gate on multi-anchor group")
  }
  let ip = plan.interaction("claim_seat_multi").unwrap()
  assert_eq(ip.isolation, @plan.IsolationLevel::ReadCommitted)
  assert_eq(ip.group_gate_mode, @plan.GroupGateMode::Shared(gate_id=gid))
}

///|
test "m01_s1_plan: Layer-2 forbids rescuing allow_external_receipt=true to ReadCommitted+NoGate" {
  fn build_layer2(allow_rcpt : Bool) -> @plan.CompiledPlan raise {
    // 1-way atomic writer `set_cfg_flag` writes `p1a_l2_cfg.flag`, read by blocking
    // `TimerDecl` `tm_l2` (writes `p1a_l2_host.log` without reading `log` or mutating
    // `active_states`) -> ONLY 1 rw edge (`tm_l2 --rw--> set_cfg_flag`), 0 WW, 0 self-rw.
    // Layer-2 rescues `set_cfg_flag` to `ReadCommitted + NoGate` when `allow_external_receipt=false`,
    // and MUST keep it in `in_core` (`Serializable`) when `allow_external_receipt=true`!
    let (cfg_a, cfg_ent_a, cfg_flag_a) = @ontology.define_entity(
      Plan1aGuest::Witness,
      "p1a_l2_cfg",
      fn(m) { m.registered_bool("flag") },
    )
    let (host_a, host_ent_a, (ha_due, ha_log, ha_cfg)) = @ontology.define_entity(
      Plan1aTask::Witness,
      "p1a_l2_host",
      fn(m) {
        (
          m.registered_timestamp("due_ms", nullable=true),
          m.registered_bool("log"),
          m.fact_ref(cfg_ent_a, "cfg_id"),
        )
      },
    )
    let _ = ha_due
    let t_flip = cfg_a.export_transition(
      "t_flip",
      body=@ontology.patch_stmt([
        @ontology.patch_set(cfg_a, cfg_flag_a, @ontology.Expr::LitBool(true)),
      ]),
    )
    let t_tm = host_a.export_transition(
      "t_tm",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          host_a,
          ha_log,
          @ontology.Expr::EntityCol(
            entity="p1a_l2_cfg",
            row_id_expr=@ontology.field_expr(ha_cfg),
            col="flag",
          ),
        ),
      ]),
    )
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "p1a_l2_mod",
        entities=[cfg_a.build_spec(), host_a.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "set_cfg_flag",
            params=[plan1a_param("id", @ontology.ColumnValueType::Text)],
            allow_external_receipt=allow_rcpt,
            actions=[
              @ontology.bind_action(
                "a_flip",
                t_flip,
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
          @ontology.TimerDecl::on_transition(
            name="tm_l2",
            host=host_ent_a,
            due_at_col="due_ms",
            transition=t_tm,
            active_states=[],
          ),
        ],
      ),
    ])
  }

  let p0 = build_layer2(false)
  let sn0 = p0.interaction("set_cfg_flag").unwrap()
  let cg0 = p0.conflict_group(sn0.conflict_group_id).unwrap()
  assert_true(cg0.has_blocking_system_entry)
  assert_false(cg0.whole_group_rc)
  assert_eq(sn0.isolation, @plan.IsolationLevel::ReadCommitted)
  assert_eq(sn0.group_gate_mode, @plan.GroupGateMode::NoGate)

  let p1 = build_layer2(true)
  let sn1 = p1.interaction("set_cfg_flag").unwrap()
  let cg1 = p1.conflict_group(sn1.conflict_group_id).unwrap()
  assert_true(cg1.has_blocking_system_entry)
  assert_false(cg1.whole_group_rc)
  assert_eq(sn1.isolation, @plan.IsolationLevel::Serializable)
  assert_eq(sn1.group_gate_mode, @plan.GroupGateMode::NoGate)
}
