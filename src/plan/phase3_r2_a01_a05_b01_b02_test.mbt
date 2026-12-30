///|
/// Phase 3 `M-01 / S1.1` regression tests for:
/// - `R2-A-01`: Multi-`StateRole` column scoped reentrancy & duplicate state literal rejection
/// - `R2-A-02`: `MatchBorn` `(E, "id")` included in `w_sets` (unordered `MatchBorn` + `MatchKeyOrBorn` -> `CompileNeedsOrder`)
/// - `R2-A-03`: `validate_write_expr` rejects cross-entity `Expr::TargetCol` and unknown `TargetCol`/`EntityCol`/`CauseCol` columns
/// - `R2-A-04`: `GateDecl.predicate` compile-time validation + `EntityCol` inclusion in `lock_footprint`, `derive_isolation_levels`, and `required_erasure_gates`
/// - `R2-A-05`: `InteractionDecl.caller_policy` compile-time AST validation (unknown entity/col, forbidden AST, top-level bare `TargetCol`, `Has(ent)` scope)
/// - `R2-B-01` & `R2-B-02` (plan): Step 1c same-table `p == t`, non-`MatchSelf` self-cascade, cross-layer `u == v` non-pure-`MatchSelf`, `host_prelock_edges` cross-row -> `self_reverse_loop` SCC gate, with zero false-positive SCC gate on pure same-row `MatchSelf` chains (`R-03`).

///|
priv enum P3A1 {
  W
}

///|
priv enum P3A2 {
  W
}

///|
priv enum P3A3 {
  W
}

///|
priv enum P3A4 {
  W
}

///|
priv enum P3B1 {
  W
}

///|
priv enum P3B2 {
  W
}

///|
priv enum P3B3 {
  W
}

///|
fn p3_compile_err(modules : Array[@ontology.SchemaModule]) -> @plan.PlanError? {
  let r : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules(modules),
  ) catch {
    e => Err(e)
  }
  match r {
    Ok(_) => None
    Err(e) => Some(e)
  }
}

///|
test "phase3_r2_a01: multi-StateRole column scoped reentrancy and duplicate state literal rejection" {
  // 1a) Cross-column `from_states` (on s2) + `valid_from_states` (on s1) must NOT intersect to empty set;
  //     the reentrant cycle `open -> closed -> open` on `s1` MUST be rejected with `ReentrantStateInScc`!
  let (t_auth, t_ent, (t_s1, t_s2)) = @ontology.define_entity(
    P3A1::W,
    "R2A01Ticket",
    fn(m) {
      (
        m.state_col("s1", states=["open", "closed"], initial_states=["open"]),
        m.state_col("s2", states=["ok", "flagged"], initial_states=["ok"]),
      )
    },
  )
  let _ = t_s2
  let t_open_to_closed = t_auth.export_transition(
    "t_reclose_cross_guard",
    from_states=Some(["ok"]),
    valid_from_states=Some(["open"]),
    body=@ontology.patch_stmt([@ontology.patch_state(t_auth, t_s1, "closed")]),
  )
  let t_closed_to_open = t_auth.export_transition(
    "t_reopen",
    from_states=Some(["closed"]),
    body=@ontology.patch_stmt([@ontology.patch_state(t_auth, t_s1, "open")]),
  )
  let b_seed_ticket = t_auth.export_birth(
    "b_seed_ticket",
    body=@ontology.patch_stmt([
      @ontology.birth_state(t_auth, t_s1, "open"),
      @ontology.birth_state(t_auth, t_s2, "ok"),
    ]),
  )
  let m_reentrant_1a = @ontology.SchemaModule::new(
    "r2_a01_1a",
    entities=[t_auth.build_spec()],
    interactions=[
      @ontology.InteractionDecl::new("kick_1a", actions=[
        @ontology.bind_birth_action(
          "a_kick_1a",
          b_seed_ticket,
          id_expr=@ontology.Expr::LitString("t1"),
        ),
      ]),
    ],
    cascade_rules=[
      @ontology.bind_transition_on_enter(
        "r_closed_to_open",
        t_ent,
        cause_state="closed",
        t_closed_to_open,
        match_spec=@ontology.MatchSpec::MatchSelf,
      ),
      @ontology.bind_transition_on_enter(
        "r_open_to_closed_cross_guard",
        t_ent,
        cause_state="open",
        t_open_to_closed,
        match_spec=@ontology.MatchSpec::MatchSelf,
      ),
    ],
  )
  match p3_compile_err([m_reentrant_1a]) {
    Some(@plan.PlanError::ReentrantStateInScc(entity="R2A01Ticket", ..)) => ()
    _ =>
      fail(
        "R2-A-01 (1a): expected ReentrantStateInScc for cross-col from_states/valid_from_states cycle",
      )
  }

  // 1b) Cross-column `from_states` (on s2) with NO restriction on `s1` must conservatively add
  //     predecessors from ALL declared states of `s1` (catching `open -> closed -> open` cycle)!
  let t_open_to_closed_s2_only = t_auth.export_transition(
    "t_reclose_s2_only",
    from_states=Some(["ok"]),
    body=@ontology.patch_stmt([@ontology.patch_state(t_auth, t_s1, "closed")]),
  )
  let m_reentrant_1b = @ontology.SchemaModule::new(
    "r2_a01_1b",
    entities=[t_auth.build_spec()],
    interactions=[
      @ontology.InteractionDecl::new("kick_1b", actions=[
        @ontology.bind_birth_action(
          "a_kick_1b",
          b_seed_ticket,
          id_expr=@ontology.Expr::LitString("t1"),
        ),
      ]),
    ],
    cascade_rules=[
      @ontology.bind_transition_on_enter(
        "r_closed_to_open_1b",
        t_ent,
        cause_state="closed",
        t_closed_to_open,
        match_spec=@ontology.MatchSpec::MatchSelf,
      ),
      @ontology.bind_transition_on_enter(
        "r_open_to_closed_s2_only",
        t_ent,
        cause_state="open",
        t_open_to_closed_s2_only,
        match_spec=@ontology.MatchSpec::MatchSelf,
      ),
    ],
  )
  match p3_compile_err([m_reentrant_1b]) {
    Some(@plan.PlanError::ReentrantStateInScc(entity="R2A01Ticket", ..)) => ()
    _ =>
      fail(
        "R2-A-01 (1b): expected ReentrantStateInScc when from_states constrains s2 while writing s1",
      )
  }

  // 1c) Two StateRole columns on the same entity declaring a duplicate state literal MUST be rejected!
  let (dup_auth, _dup_ent, _dup_cols) = @ontology.define_entity(
    P3A2::W,
    "R2A01DupStateEnt",
    fn(m) {
      (
        m.state_col("s1", states=["shared", "done1"], initial_states=["shared"]),
        m.state_col("s2", states=["shared", "done2"], initial_states=["shared"]),
      )
    },
  )
  match
    p3_compile_err([
      @ontology.SchemaModule::new("r2_a01_dup", entities=[dup_auth.build_spec()]),
    ]) {
    Some(@plan.PlanError::InvalidCauseTrigger(..)) => ()
    _ =>
      fail(
        "R2-A-01 (1c): expected InvalidCauseTrigger for duplicate state literal across StateRole columns",
      )
  }

  // 1d) Positive control: multi-StateRole entity where `s1` is strictly acyclic (`open -> closed`)
  //     and `s2` transitions `ok -> flagged` compiles cleanly!
  let t_flag_s2 = t_auth.export_transition(
    "t_flag_s2",
    from_states=Some(["ok"]),
    body=@ontology.patch_stmt([@ontology.patch_state(t_auth, t_s2, "flagged")]),
  )
  let m_ok = @ontology.SchemaModule::new(
    "r2_a01_ok",
    entities=[t_auth.build_spec()],
    interactions=[
      @ontology.InteractionDecl::new("close_ok", actions=[
        @ontology.bind_action(
          "a_close_ok",
          t_open_to_closed,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="t1"),
        ),
      ]),
    ],
    cascade_rules=[
      @ontology.bind_transition_on_enter(
        "r_flag_on_closed",
        t_ent,
        cause_state="closed",
        t_flag_s2,
        match_spec=@ontology.MatchSpec::MatchSelf,
      ),
    ],
  )
  assert_true(p3_compile_err([m_ok]) is None)
}

///|
test "phase3_r2_a02: MatchBorn + MatchKeyOrBorn unordered on disjoint columns raises CompileNeedsOrder while dual pure MatchBorn still compiles" {
  let (e_auth, _e_ent, (e_a, e_b)) = @ontology.define_entity(
    P3A3::W,
    "R2A02Item",
    fn(m) { (m.registered_int("col_a"), m.registered_int("col_b")) },
  )
  let b_born_a = e_auth.export_birth(
    "b_born_a",
    body=@ontology.patch_stmt([
      @ontology.birth_set(e_auth, e_a, @ontology.Expr::LitInt(1L)),
      @ontology.birth_set(e_auth, e_b, @ontology.Expr::LitInt(0L)),
    ]),
  )
  let b_born_b = e_auth.export_birth(
    "b_born_b",
    body=@ontology.patch_stmt([
      @ontology.birth_set(e_auth, e_a, @ontology.Expr::LitInt(0L)),
      @ontology.birth_set(e_auth, e_b, @ontology.Expr::LitInt(2L)),
    ]),
  )
  let b_kob_b = e_auth.export_birth(
    "b_kob_b",
    is_key_or_born=true,
    body=@ontology.TransitionStmt::KeyOrBornBranch(
      on_born=@ontology.patch_stmt([
        @ontology.birth_set(e_auth, e_a, @ontology.Expr::LitInt(0L)),
        @ontology.birth_set(e_auth, e_b, @ontology.Expr::LitInt(2L)),
      ]),
      on_existing=@ontology.patch_stmt([
        @ontology.patch_set(e_auth, e_b, @ontology.Expr::LitInt(9L)),
      ]),
    ),
  )

  // Unordered MatchBorn (writes col_a only if col_b nullable) + MatchKeyOrBorn (writes col_b only):
  // Use nullable columns so their non-id write sets are strictly disjoint!
  let (d_auth, _d_ent, (d_a, d_b)) = @ontology.define_entity(
    P3A4::W,
    "R2A02Disjoint",
    fn(m) {
      (
        m.registered_int("col_a", nullable=true),
        m.registered_int("col_b", nullable=true),
      )
    },
  )
  let bd_born = d_auth.export_birth(
    "bd_born",
    body=@ontology.patch_stmt([
      @ontology.birth_set(d_auth, d_a, @ontology.Expr::LitInt(1L)),
    ]),
  )
  let bd_kob = d_auth.export_birth(
    "bd_kob",
    is_key_or_born=true,
    body=@ontology.TransitionStmt::KeyOrBornBranch(
      on_born=@ontology.patch_stmt([
        @ontology.birth_set(d_auth, d_b, @ontology.Expr::LitInt(2L)),
      ]),
      on_existing=@ontology.patch_stmt([
        @ontology.patch_set(d_auth, d_b, @ontology.Expr::LitInt(9L)),
      ]),
    ),
  )

  // 2a) Unordered MatchBorn + MatchKeyOrBorn with strictly disjoint non-id w_cols MUST fail with CompileNeedsOrder!
  let m_bad = @ontology.SchemaModule::new(
    "r2_a02_bad",
    entities=[d_auth.build_spec()],
    interactions=[
      @ontology.InteractionDecl::new("inter_born_plus_kob_unordered", actions=[
        @ontology.bind_birth_action(
          "a_born",
          bd_born,
          id_expr=@ontology.Expr::Param("k"),
          binding_ordinal=1,
        ),
        @ontology.bind_birth_action(
          "a_kob",
          bd_kob,
          id_expr=@ontology.Expr::Param("k"),
          binding_ordinal=2,
        ),
      ]),
    ],
  )
  match p3_compile_err([m_bad]) {
    Some(@plan.PlanError::CompileNeedsOrder(..)) => ()
    _ =>
      fail(
        "R2-A-02 (2a): expected CompileNeedsOrder for unordered MatchBorn + MatchKeyOrBorn on disjoint cols",
      )
  }

  // 2b) Positive control: two unordered pure MatchBorn actions STILL compile cleanly!
  let m_dual_born = @ontology.SchemaModule::new(
    "r2_a02_dual_born",
    entities=[e_auth.build_spec()],
    interactions=[
      @ontology.InteractionDecl::new("inter_dual_born", actions=[
        @ontology.bind_birth_action(
          "a_born_1",
          b_born_a,
          id_expr=@ontology.Expr::Param("k1"),
          binding_ordinal=1,
        ),
        @ontology.bind_birth_action(
          "a_born_2",
          b_born_b,
          id_expr=@ontology.Expr::Param("k2"),
          binding_ordinal=2,
        ),
      ]),
    ],
  )
  assert_true(p3_compile_err([m_dual_born]) is None)

  // 2c) Positive control: ordered MatchBorn + MatchKeyOrBorn compiles cleanly!
  let m_ordered = @ontology.SchemaModule::new(
    "r2_a02_ordered",
    entities=[e_auth.build_spec()],
    interactions=[
      @ontology.InteractionDecl::new("inter_ordered", actions=[
        @ontology.bind_birth_action(
          "a_born_ord",
          b_born_a,
          id_expr=@ontology.Expr::Param("k"),
          order=Some(@ontology.OrderSpec::ConstOrder(1L)),
          binding_ordinal=1,
        ),
        @ontology.bind_birth_action(
          "a_kob_ord",
          b_kob_b,
          id_expr=@ontology.Expr::Param("k"),
          order=Some(@ontology.OrderSpec::ConstOrder(2L)),
          binding_ordinal=2,
        ),
      ]),
    ],
  )
  assert_true(p3_compile_err([m_ordered]) is None)
}

///|
test "phase3_r2_a03: validate_write_expr rejects cross-entity TargetCol and unknown TargetCol/EntityCol columns" {
  let (a_auth, _a_ent, a_v) = @ontology.define_entity(P3A1::W, "R2A03EntA", fn(
    m,
  ) {
    m.registered_int("v")
  })
  let (b_auth, _b_ent, b_x) = @ontology.define_entity(P3A2::W, "R2A03EntB", fn(
    m,
  ) {
    m.registered_int("x")
  })
  let _ = b_x

  // 3a) Cross-entity TargetCol("R2A03EntB", "x") inside write Patch of R2A03EntA
  let t_cross_patch = a_auth.export_transition(
    "t_cross_patch",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        a_auth,
        a_v,
        @ontology.Expr::TargetCol(entity="R2A03EntB", col="x"),
      ),
    ]),
  )
  let m_cross_patch = @ontology.SchemaModule::new(
    "r2_a03_patch",
    entities=[a_auth.build_spec(), b_auth.build_spec()],
    interactions=[
      @ontology.InteractionDecl::new("i_cross_patch", actions=[
        @ontology.bind_action(
          "a_cross_patch",
          t_cross_patch,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="a1"),
        ),
      ]),
    ],
  )
  match p3_compile_err([m_cross_patch]) {
    Some(@plan.PlanError::InvalidCauseTrigger(..)) => ()
    _ =>
      fail(
        "R2-A-03 (3a): expected InvalidCauseTrigger for cross-entity TargetCol in Patch",
      )
  }

  // 3b) Cross-entity TargetCol inside MatchByColEq.extra_filter
  let t_noop = a_auth.export_transition(
    "t_noop",
    body=@ontology.patch_stmt([
      @ontology.patch_set(a_auth, a_v, @ontology.Expr::LitInt(1L)),
    ]),
  )
  let m_cross_ef = @ontology.SchemaModule::new(
    "r2_a03_ef",
    entities=[a_auth.build_spec(), b_auth.build_spec()],
    interactions=[
      @ontology.InteractionDecl::new("i_cross_ef", actions=[
        @ontology.bind_action(
          "a_cross_ef",
          t_noop,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="id",
            scalar=@ontology.ScalarRef::ParamScalar("aid"),
            extra_filter=Some(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::TargetCol(entity="R2A03EntB", col="x"),
                @ontology.Expr::LitInt(1L),
              ),
            ),
          ),
        ),
      ]),
    ],
  )
  match p3_compile_err([m_cross_ef]) {
    Some(@plan.PlanError::InvalidCauseTrigger(..)) => ()
    _ =>
      fail(
        "R2-A-03 (3b): expected InvalidCauseTrigger for cross-entity TargetCol in extra_filter",
      )
  }

  // 3c) Unknown column in EntityCol on valid entity
  let t_bad_ec = a_auth.export_transition(
    "t_bad_ec",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        a_auth,
        a_v,
        @ontology.Expr::EntityCol(
          entity="R2A03EntB",
          row_id_expr=@ontology.Expr::LitString("b1"),
          col="nonexistent_col",
        ),
      ),
    ]),
  )
  let m_bad_ec = @ontology.SchemaModule::new(
    "r2_a03_bad_ec",
    entities=[a_auth.build_spec(), b_auth.build_spec()],
    interactions=[
      @ontology.InteractionDecl::new("i_bad_ec", actions=[
        @ontology.bind_action(
          "a_bad_ec",
          t_bad_ec,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="a1"),
        ),
      ]),
    ],
  )
  match p3_compile_err([m_bad_ec]) {
    Some(
      @plan.PlanError::UnknownColumn(
        entity="R2A03EntB",
        col="nonexistent_col",
        ..
      ),
    ) => ()
    _ =>
      fail(
        "R2-A-03 (3c): expected UnknownColumn for nonexistent EntityCol column",
      )
  }
}

///|
test "phase3_r2_a04: GateDecl.predicate compile-time validation and lock_footprint/isolation/erasure_gates inclusion" {
  let (subj_auth, subj_ent, subj_name) = @ontology.define_entity(
    P3A1::W,
    "R2A04Subj",
    fn(m) {
      m.fact_personal_string("name", subject_entity="R2A04Subj", subject_path=[
        "id",
      ])
    },
  )
  let _ = subj_name
  let (vault_auth, _vault_ent, (vault_owner, vault_flag, vault_note)) = @ontology.define_entity(
    P3A2::W,
    "R2A04Vault",
    fn(m) {
      (
        m.fact_ref(subj_ent, "owner_id"),
        m.registered_bool("flag"),
        m.registered_personal_string("note", subject_entity="R2A04Subj", subject_path=[
          "owner_id",
        ]),
      )
    },
  )
  let _ = vault_owner
  let _ = vault_note
  let (item_auth, _item_ent, (item_st, item_vid)) = @ontology.define_entity(
    P3A3::W,
    "R2A04Item",
    fn(m) {
      (
        m.state_col("state", states=["open", "closed"], initial_states=["open"]),
        m.fact_string("vault_id"),
      )
    },
  )
  let _ = item_vid

  let t_close = item_auth.export_transition(
    "t_close",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(item_auth, item_st, "closed"),
    ]),
  )
  let t_flip_vault = vault_auth.export_transition(
    "t_flip_vault",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        vault_auth,
        vault_flag,
        @ontology.Expr::LitBool(false),
      ),
    ]),
  )

  // 4a) GateDecl.predicate with unknown EntityCol entity -> rejected
  let g_unknown_ent = item_auth.define_gate(
    "g_unk_ent",
    entered_state="closed",
    refusal_code="G1",
    predicate=@ontology.Expr::Binary(
      @ontology.BinaryOp::Eq,
      @ontology.Expr::EntityCol(
        entity="GhostEnt",
        row_id_expr=@ontology.Expr::LitString("x"),
        col="flag",
      ),
      @ontology.Expr::LitBool(true),
    ),
  )
  match
    p3_compile_err([
      @ontology.SchemaModule::new("r2_a04_unk_ent", entities=[
        item_auth.build_spec(gates=[g_unknown_ent]),
      ]),
    ]) {
    Some(@plan.PlanError::UnknownEntity(entity="GhostEnt", ..)) => ()
    _ =>
      fail(
        "R2-A-04 (4a): expected UnknownEntity for GateDecl unknown EntityCol entity, got unexpected result",
      )
  }

  // 4b) GateDecl.predicate with unknown TargetCol column -> rejected
  let g_unknown_col = item_auth.define_gate(
    "g_unk_col",
    entered_state="closed",
    refusal_code="G2",
    predicate=@ontology.Expr::Binary(
      @ontology.BinaryOp::Eq,
      @ontology.Expr::TargetCol(entity="R2A04Item", col="ghost_col"),
      @ontology.Expr::LitBool(true),
    ),
  )
  match
    p3_compile_err([
      @ontology.SchemaModule::new("r2_a04_unk_col", entities=[
        item_auth.build_spec(gates=[g_unknown_col]),
      ]),
    ]) {
    Some(
      @plan.PlanError::UnknownColumn(entity="R2A04Item", col="ghost_col", ..),
    ) => ()
    _ =>
      fail(
        "R2-A-04 (4b): expected UnknownColumn for GateDecl unknown TargetCol, got unexpected result",
      )
  }

  // 4c) GateDecl.predicate with cross-entity TargetCol -> rejected
  let g_cross_tc = item_auth.define_gate(
    "g_cross_tc",
    entered_state="closed",
    refusal_code="G3",
    predicate=@ontology.Expr::Binary(
      @ontology.BinaryOp::Eq,
      @ontology.Expr::TargetCol(entity="R2A04Vault", col="flag"),
      @ontology.Expr::LitBool(true),
    ),
  )
  match
    p3_compile_err([
      @ontology.SchemaModule::new("r2_a04_cross_tc", entities=[
        subj_auth.build_spec(),
        vault_auth.build_spec(),
        item_auth.build_spec(gates=[g_cross_tc]),
      ]),
    ]) {
    Some(@plan.PlanError::InvalidCauseTrigger(..)) => ()
    _ =>
      fail(
        "R2-A-04 (4c): expected InvalidCauseTrigger for GateDecl cross-entity TargetCol, got unexpected result",
      )
  }

  // 4d) GateDecl.predicate with forbidden AST (Param, CauseCol, CausePk, JoinCol, ArgField) -> all rejected!
  let forbidden_exprs : Array[(String, @ontology.Expr)] = [
    ("Param", @ontology.Expr::Param("p")),
    ("ArgField", @ontology.Expr::ArgField("f")),
    ("CausePk", @ontology.Expr::CausePk),
    ("CauseCol", @ontology.Expr::CauseCol(entity="R2A04Item", col="state")),
    ("JoinCol", @ontology.Expr::JoinCol(join_alias="j", col="flag")),
  ]
  for pair in forbidden_exprs {
    let g_forb = item_auth.define_gate(
      "g_forb_\{pair.0}",
      entered_state="closed",
      refusal_code="GF",
      predicate=@ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        pair.1,
        @ontology.Expr::LitString("x"),
      ),
    )
    match
      p3_compile_err([
        @ontology.SchemaModule::new("r2_a04_forb_\{pair.0}", entities=[
          item_auth.build_spec(gates=[g_forb]),
        ]),
      ]) {
      Some(@plan.PlanError::InvalidCauseTrigger(..)) => ()
      _ =>
        fail(
          "R2-A-04 (4d): expected InvalidCauseTrigger for GateDecl forbidden AST \{pair.0}",
        )
    }
  }

  // 4e) Valid GateDecl.predicate referencing EntityCol("R2A04Vault", ...) declared BEFORE R2A04Vault (forward ref!):
  //     Must include "R2A04Vault" in Layer 0 lock_footprint, upgrade both interactions to Serializable,
  //     and include R2A04Subj's erasure_gate_id in close_item's required_erasure_gates!
  let g_valid_ec = item_auth.define_gate(
    "g_valid_ec",
    entered_state="closed",
    refusal_code="VAULT_CLOSED",
    predicate=@ontology.Expr::Binary(
      @ontology.BinaryOp::Eq,
      @ontology.Expr::EntityCol(
        entity="R2A04Vault",
        row_id_expr=@ontology.Expr::TargetCol(
          entity="R2A04Item",
          col="vault_id",
        ),
        col="flag",
      ),
      @ontology.Expr::LitBool(true),
    ),
  )
  let plan_ok = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "r2_a04_valid",
      // Deliberately list item_auth BEFORE vault_auth to verify post-Pass-0a forward validation!
      entities=[
        item_auth.build_spec(gates=[g_valid_ec]),
        subj_auth.build_spec(),
        vault_auth.build_spec(),
      ],
      interactions=[
        @ontology.InteractionDecl::new("close_item", actions=[
          @ontology.bind_action(
            "a_close",
            t_close,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="i1"),
          ),
        ]),
        @ontology.InteractionDecl::new("flip_vault", actions=[
          @ontology.bind_action(
            "a_flip",
            t_flip_vault,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="v1"),
          ),
        ]),
      ],
    ),
  ])
  // D-06.3 / D-07.2 / D-08.5: `close_item`'s GateDecl reads dynamic EntityCol(R2A04Vault, TargetCol),
  // connecting `close_item` (Exclusive) & `flip_vault` (Shared) in one two-level group gate.
  let close_plan = plan_ok.interaction("close_item").unwrap()
  let flip_plan = plan_ok.interaction("flip_vault").unwrap()
  assert_eq(close_plan.conflict_group_id, flip_plan.conflict_group_id)
  assert_eq(close_plan.isolation, @plan.IsolationLevel::ReadCommitted)
  assert_eq(flip_plan.isolation, @plan.IsolationLevel::ReadCommitted)
  match (close_plan.group_gate_mode, flip_plan.group_gate_mode) {
    (
      @plan.GroupGateMode::Exclusive(gate_id=g1),
      @plan.GroupGateMode::Shared(gate_id=g2),
    ) => assert_eq(g1, g2)
    _ =>
      fail("expected Exclusive(g) for close_item and Shared(g) for flip_vault")
  }
  assert_true(close_plan.layers[0].lock_footprint.contains("R2A04Vault"))
  let ep_subj = plan_ok.erasure_plan("R2A04Subj").unwrap()
  assert_true(
    close_plan.required_erasure_gates.contains(ep_subj.erasure_gate_id),
  )
}

///|
test "phase3_r2_a05: InteractionDecl.caller_policy AST validation rejects unknown entities/cols, forbidden AST, and top-level TargetCol" {
  let (u_auth, _u_ent, u_active) = @ontology.define_entity(
    P3A1::W,
    "R2A05User",
    fn(m) { m.registered_bool("active") },
  )
  let (d_auth, _d_ent, d_v) = @ontology.define_entity(P3A2::W, "R2A05Doc", fn(
    m,
  ) {
    m.registered_int("v")
  })
  let _ = u_active
  let t_touch = d_auth.export_transition(
    "t_touch",
    body=@ontology.patch_stmt([
      @ontology.patch_set(d_auth, d_v, @ontology.Expr::LitInt(1L)),
    ]),
  )

  fn mk_mod(tag : String, cp : @ontology.PolicyExpr) -> @ontology.SchemaModule {
    @ontology.SchemaModule::new(
      "r2_a05_\{tag}",
      entities=[u_auth.build_spec(), d_auth.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new("inter_\{tag}", caller_policy=Some(cp), actions=[
          @ontology.bind_action(
            "act_\{tag}",
            t_touch,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="d1"),
          ),
        ]),
      ],
    )
  }

  // 5a) Unknown entity in Has
  match
    p3_compile_err([
      mk_mod(
        "unk_has",
        @ontology.policy_has("GhostEnt", @ontology.PolicyExpr::AllowAll),
      ),
    ]) {
    Some(@plan.PlanError::UnknownEntity(entity="GhostEnt", ..)) => ()
    _ =>
      fail("R2-A-05 (5a): expected UnknownEntity in Has, got unexpected result")
  }

  // 5b) Unknown entity in EntityCol
  match
    p3_compile_err([
      mk_mod(
        "unk_ec_ent",
        @ontology.PolicyExpr::Predicate(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.Expr::EntityCol(
              entity="GhostEnt",
              row_id_expr=@ontology.Expr::CallerId,
              col="active",
            ),
            @ontology.Expr::LitBool(true),
          ),
        ),
      ),
    ]) {
    Some(@plan.PlanError::UnknownEntity(entity="GhostEnt", ..)) => ()
    _ =>
      fail(
        "R2-A-05 (5b): expected UnknownEntity in EntityCol, got unexpected result",
      )
  }

  // 5c) Unknown column in EntityCol
  match
    p3_compile_err([
      mk_mod(
        "unk_ec_col",
        @ontology.PolicyExpr::Predicate(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.Expr::EntityCol(
              entity="R2A05User",
              row_id_expr=@ontology.Expr::CallerId,
              col="ghost_col",
            ),
            @ontology.Expr::LitBool(true),
          ),
        ),
      ),
    ]) {
    Some(
      @plan.PlanError::UnknownColumn(entity="R2A05User", col="ghost_col", ..),
    ) => ()
    _ =>
      fail(
        "R2-A-05 (5c): expected UnknownColumn in EntityCol, got unexpected result",
      )
  }

  // 5d) Bare top-level TargetCol in caller_policy -> rejected
  match
    p3_compile_err([
      mk_mod(
        "bare_tc",
        @ontology.PolicyExpr::Predicate(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.Expr::TargetCol(entity="R2A05User", col="active"),
            @ontology.Expr::LitBool(true),
          ),
        ),
      ),
    ]) {
    Some(@plan.PlanError::InvalidCauseTrigger(..)) => ()
    _ =>
      fail(
        "R2-A-05 (5d): expected InvalidCauseTrigger for bare top-level TargetCol in caller_policy, got unexpected result",
      )
  }

  // 5e) Cross-entity TargetCol inside Has("R2A05User", TargetCol("R2A05Doc", "v")) -> rejected
  match
    p3_compile_err([
      mk_mod(
        "cross_has_tc",
        @ontology.policy_has(
          "R2A05User",
          @ontology.PolicyExpr::Predicate(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::TargetCol(entity="R2A05Doc", col="v"),
              @ontology.Expr::LitInt(1L),
            ),
          ),
        ),
      ),
    ]) {
    Some(@plan.PlanError::InvalidCauseTrigger(..)) => ()
    _ =>
      fail(
        "R2-A-05 (5e): expected InvalidCauseTrigger for cross-entity TargetCol inside Has, got unexpected result",
      )
  }

  // 5f) Unknown column in TargetCol inside Has("R2A05User", TargetCol("R2A05User", "ghost")) -> rejected
  match
    p3_compile_err([
      mk_mod(
        "unk_has_col",
        @ontology.policy_has(
          "R2A05User",
          @ontology.PolicyExpr::Predicate(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::TargetCol(entity="R2A05User", col="ghost"),
              @ontology.Expr::LitBool(true),
            ),
          ),
        ),
      ),
    ]) {
    Some(@plan.PlanError::UnknownColumn(entity="R2A05User", col="ghost", ..)) =>
      ()
    _ =>
      fail(
        "R2-A-05 (5f): expected UnknownColumn for TargetCol inside Has, got unexpected result",
      )
  }

  // 5g) Forbidden AST in caller_policy: CauseCol, CausePk, JoinCol, ArgField
  let forbidden_cp : Array[(String, @ontology.Expr)] = [
    ("CauseCol", @ontology.Expr::CauseCol(entity="R2A05User", col="active")),
    ("CausePk", @ontology.Expr::CausePk),
    ("JoinCol", @ontology.Expr::JoinCol(join_alias="j", col="active")),
    ("ArgField", @ontology.Expr::ArgField("x")),
  ]
  for pair in forbidden_cp {
    match
      p3_compile_err([
        mk_mod(
          "forb_\{pair.0}",
          @ontology.PolicyExpr::Predicate(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              pair.1,
              @ontology.Expr::LitString("x"),
            ),
          ),
        ),
      ]) {
      Some(@plan.PlanError::InvalidCauseTrigger(..)) => ()
      _ =>
        fail(
          "R2-A-05 (5g): expected InvalidCauseTrigger for forbidden \{pair.0} in caller_policy, got unexpected result",
        )
    }
  }

  // 5h) Positive control: same-entity TargetCol inside Has("R2A05User", ...) + valid EntityCol compiles cleanly!
  let ok_cp = @ontology.PolicyExpr::And(
    @ontology.policy_has(
      "R2A05User",
      @ontology.PolicyExpr::Predicate(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.Expr::TargetCol(entity="R2A05User", col="active"),
          @ontology.Expr::LitBool(true),
        ),
      ),
    ),
    @ontology.PolicyExpr::Predicate(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::EntityCol(
          entity="R2A05User",
          row_id_expr=@ontology.Expr::CallerId,
          col="active",
        ),
        @ontology.Expr::LitBool(true),
      ),
    ),
  )
  assert_true(p3_compile_err([mk_mod("ok_cp", ok_cp)]) is None)
}

///|
test "phase3_r2_b01_b02_plan: Step 1c same-table p==t and cross-layer/self-cascade u==v assign self_reverse_loop SCC gate while pure MatchSelf has zero false positives" {
  // 6a) R2-B-01: Step 1c caller_policy locks R2BUser[CallerId] and Layer 0 writes R2BUser[Param("dst")] -> self_reverse_loop SCC gate!
  let (u_auth, _u_ent, (u_act, u_bal)) = @ontology.define_entity(
    P3B1::W,
    "R2B01User",
    fn(m) { (m.registered_bool("active"), m.registered_int("bal")) },
  )
  let _ = u_act
  let t_credit = u_auth.export_transition(
    "t_credit",
    body=@ontology.patch_stmt([
      @ontology.patch_add(u_auth, u_bal, @ontology.Expr::LitInt(10L)),
    ]),
  )
  let p_b01 = @plan.compile_modules([
    @ontology.SchemaModule::new("r2_b01_plan", entities=[u_auth.build_spec()], interactions=[
      @ontology.InteractionDecl::new(
        "transfer_same_tbl",
        reverify_caller_in_tx=true,
        caller_policy=Some(
          @ontology.PolicyExpr::Predicate(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::EntityCol(
                entity="R2B01User",
                row_id_expr=@ontology.Expr::CallerId,
                col="active",
              ),
              @ontology.Expr::LitBool(true),
            ),
          ),
        ),
        actions=[
          @ontology.bind_action(
            "a_credit",
            t_credit,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("dst"),
              extra_filter=None,
            ),
          ),
        ],
      ),
    ]),
  ])
  let ip_b01 = p_b01.interaction("transfer_same_tbl").unwrap()
  assert_eq(ip_b01.required_scc_gates.length(), 1)

  // 6b) R2-B-02 (direct non-MatchSelf self-cascade): R2B02Acct -> MatchUpFk(peer_id) -> R2B02Acct
  let (a_auth, a_ent, (a_peer, a_st, a_bal)) = @ontology.define_entity(
    P3B2::W,
    "R2B02Acct",
    fn(m) {
      (
        m.fact_string("peer_id"),
        m.state_col("state", states=["idle", "sending"], initial_states=["idle"]),
        m.registered_int("bal"),
      )
    },
  )
  let _ = a_peer
  let t_send = a_auth.export_transition(
    "t_send",
    from_states=Some(["idle"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(a_auth, a_st, "sending"),
      @ontology.patch_add(a_auth, a_bal, @ontology.Expr::LitInt(-10L)),
    ]),
  )
  let t_recv = a_auth.export_transition(
    "t_recv",
    body=@ontology.patch_stmt([
      @ontology.patch_add(a_auth, a_bal, @ontology.Expr::LitInt(10L)),
    ]),
  )
  let p_b02_self = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "r2_b02_self_cascade",
      entities=[a_auth.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new("send_peer", actions=[
          @ontology.bind_action(
            "a_send",
            t_send,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("src"),
              extra_filter=None,
            ),
          ),
        ]),
      ],
      cascade_rules=[
        @ontology.bind_transition_on_enter(
          "r_credit_peer",
          a_ent,
          cause_state="sending",
          t_recv,
          match_spec=@ontology.MatchSpec::MatchUpFk(
            fk_col="peer_id",
            parent_ref_col="id",
          ),
        ),
      ],
    ),
  ])
  assert_eq(
    p_b02_self.interaction("send_peer").unwrap().required_scc_gates.length(),
    1,
  )

  // 6c) R2-B-02 (indirect cross-layer same-table touch): Layer 0 reads EntityCol(R2B02Acct2),
  //     Layer 1 births R2B02Entry -> IVM updates R2B02Acct2 -> R2B02Acct2 gets self_reverse_loop SCC gate!
  let (ac2_auth, ac2_ent, ac2_bal) = @ontology.define_entity(
    P3A1::W,
    "R2B02Acct2",
    fn(m) { m.derived_int("bal") },
  )
  let (job_auth, job_ent, (job_a1, job_a2, job_st, job_snap)) = @ontology.define_entity(
    P3A2::W,
    "R2B02Job",
    fn(m) {
      (
        m.fact_ref(ac2_ent, "acct_id"),
        m.fact_ref(ac2_ent, "peer_acct_id"),
        m.state_col("state", states=["open", "run"], initial_states=["open"]),
        m.registered_int("snap_bal"),
      )
    },
  )
  let (ent_auth, _ent_ent, (ent_acct, ent_amt)) = @ontology.define_entity(
    P3A3::W,
    "R2B02Entry",
    fn(m) { (m.fact_ref(ac2_ent, "acct_id"), m.fact_int("amt")) },
  )
  let _ = job_a2
  let t_run_job = job_auth.export_transition(
    "t_run_job",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(job_auth, job_st, "run"),
      @ontology.patch_set(
        job_auth,
        job_snap,
        @ontology.Expr::EntityCol(
          entity="R2B02Acct2",
          row_id_expr=@ontology.field_expr(job_a1),
          col="bal",
        ),
      ),
    ]),
  )
  let b_entry = ent_auth.export_birth(
    "b_entry",
    body=@ontology.patch_stmt([
      @ontology.birth_set(
        ent_auth,
        ent_acct,
        @ontology.Expr::CauseCol(entity="R2B02Job", col="peer_acct_id"),
      ),
      @ontology.birth_set(ent_auth, ent_amt, @ontology.Expr::LitInt(10L)),
    ]),
  )
  let p_b02_ivm = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "r2_b02_cross_layer_ivm",
      entities=[
        ac2_auth.build_spec(derived=[
          ac2_auth.define_derived(
            ac2_bal,
            @ontology.DerivedDef::GroupAggregate(
              source_entity="R2B02Entry",
              group_by_fks=ReadOnlyArray::from_array([
                @ontology.FkPair::new("acct_id"),
              ]),
              agg=@ontology.AggOp::Sum(@ontology.field_expr(ent_amt)),
              filter=None,
            ),
          ),
        ]),
        job_auth.build_spec(),
        ent_auth.build_spec(),
      ],
      interactions=[
        @ontology.InteractionDecl::new("run_job", actions=[
          @ontology.bind_action(
            "a_run",
            t_run_job,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("jid"),
              extra_filter=None,
            ),
          ),
        ]),
      ],
      cascade_rules=[
        @ontology.bind_birth_on_enter(
          "r_job_to_entry",
          job_ent,
          cause_state="run",
          b_entry,
          id_expr=@ontology.Expr::CausePk,
        ),
      ],
    ),
  ])
  assert_eq(
    p_b02_ivm.interaction("run_job").unwrap().required_scc_gates.length(),
    1,
  )

  // 6d) R-03 positive control: pure same-row MatchSelf chain has ZERO false-positive SCC gates!
  let (ord_auth, ord_ent, (ord_st, ord_v)) = @ontology.define_entity(
    P3B3::W,
    "R2B02PureSelfOrder",
    fn(m) {
      (
        m.state_col("state", states=["draft", "confirmed", "ready"], initial_states=[
          "draft",
        ]),
        m.registered_int("v"),
      )
    },
  )
  let t_confirm = ord_auth.export_transition(
    "t_confirm",
    from_states=Some(["draft"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(ord_auth, ord_st, "confirmed"),
    ]),
  )
  let t_make_ready = ord_auth.export_transition(
    "t_make_ready",
    from_states=Some(["confirmed"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(ord_auth, ord_st, "ready"),
      @ontology.patch_add(ord_auth, ord_v, @ontology.Expr::LitInt(1L)),
    ]),
  )
  let p_pure_self = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "r2_b02_pure_self",
      entities=[ord_auth.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new("confirm_order", actions=[
          @ontology.bind_action(
            "a_confirm",
            t_confirm,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("oid"),
              extra_filter=None,
            ),
          ),
        ]),
      ],
      cascade_rules=[
        @ontology.bind_transition_on_enter(
          "r_confirm_to_ready",
          ord_ent,
          cause_state="confirmed",
          t_make_ready,
          match_spec=@ontology.MatchSpec::MatchSelf,
        ),
      ],
    ),
  ])
  assert_eq(
    p_pure_self.interaction("confirm_order").unwrap().required_scc_gates.length(),
    0,
  )

  // 6e) R2-B-02 host_prelock_edges: TimerDecl whose Layer 0 action reads EntityCol(host_entity, ...)
  //     must assign self_reverse_loop SCC gate, while normal same-host TimerDecl has 0 SCC gates!
  let (tm_auth, tm_ent, (tm_st, tm_peer, tm_due, tm_v)) = @ontology.define_entity(
    P3A4::W,
    "R2B02TimerHost",
    fn(m) {
      (
        m.state_col("state", states=["armed", "fired"], initial_states=["armed"]),
        m.fact_string("peer_id"),
        m.registered_timestamp("due_at", nullable=true),
        m.registered_int("val"),
      )
    },
  )
  let t_tm_cross = tm_auth.export_transition(
    "t_tm_cross",
    from_states=Some(["armed"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(tm_auth, tm_st, "fired"),
      @ontology.patch_set(
        tm_auth,
        tm_v,
        @ontology.Expr::EntityCol(
          entity="R2B02TimerHost",
          row_id_expr=@ontology.field_expr(tm_peer),
          col="val",
        ),
      ),
    ]),
  )
  let t_tm_plain = tm_auth.export_transition(
    "t_tm_plain",
    from_states=Some(["armed"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(tm_auth, tm_st, "fired"),
      @ontology.patch_set(tm_auth, tm_v, @ontology.Expr::LitInt(1L)),
    ]),
  )
  let _ = tm_due
  let p_tm_cross = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "r2_b02_tm_cross",
      entities=[tm_auth.build_spec()],
      timers=[
        @ontology.TimerDecl::on_transition(
          name="tm_cross",
          host=tm_ent,
          due_at_col="due_at",
          transition=t_tm_cross,
          active_states=["armed"],
        ),
      ],
    ),
  ])
  assert_eq(
    p_tm_cross.timer_interaction_plan("tm_cross").unwrap().required_scc_gates.length(),
    1,
  )
  let p_tm_plain = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "r2_b02_tm_plain",
      entities=[tm_auth.build_spec()],
      timers=[
        @ontology.TimerDecl::on_transition(
          name="tm_plain",
          host=tm_ent,
          due_at_col="due_at",
          transition=t_tm_plain,
          active_states=["armed"],
        ),
      ],
    ),
  ])
  assert_eq(
    p_tm_plain.timer_interaction_plan("tm_plain").unwrap().required_scc_gates.length(),
    0,
  )
}
