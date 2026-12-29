///|
/// Phase 5 M-01 / S1.1 `R4-BLK-01` PostgreSQL 18.7 end-to-end dual-target (`native` + `js`)
/// regression tests:
/// - `AdminAuditLog` sibling `Birth` action reading `EntityCol(target, id, "_version")` (pre-layer `s0` = 1)
///   and `CascadeRuleDecl` reading `CauseCol(target, "_version")` + `EntityCol(other, CauseCol(target, "cfg_id"), "_version")`
///   (Mode D Layer 1 post-Layer-0 = 2, verifying `expr_uses_cause_col_only` recursion)
/// - Mode C single-entity update reading `TargetCol(ent, "_version")` and cross-table `EntityCol(other, id, "_version")`
/// - `GateDecl.predicate` reading `TargetCol(ent, "_version")` and `EntityCol(other, id, "_version")`

///|
priv enum P5B01PgOrder {
  Witness
}

///|
priv enum P5B01PgConfig {
  Witness
}

///|
priv enum P5B01PgAudit {
  Witness
}

///|
fn p5b01_pg_param(
  name : String,
  value_type : @ontology.ColumnValueType,
) -> @ontology.ParamDecl {
  { name, value_type, required: true, }
}

///|
fn p5b01_pg_str(row : @driver.SqlRow, col : String) -> String {
  match row.get(col) {
    Some(@driver.SqlValue::Text(s)) => s
    _ => ""
  }
}

///|
fn p5b01_pg_int(row : @driver.SqlRow, col : String) -> Int64 {
  match row.get(col) {
    Some(@driver.SqlValue::Int(n)) => n
    _ => -999L
  }
}

///|
fn p5b01_pg_find(rows : Array[@driver.SqlRow], id : String) -> @driver.SqlRow {
  for r in rows {
    if p5b01_pg_str(r, "id") == id {
      return r
    }
  }
  abort("row '\{id}' not found")
}

///|
async test "phase5_r4_blk_01_pg: AdminAuditLog EntityCol/CauseCol _version JsonObject, Mode C TargetCol/EntityCol _version, and GateDecl _version" {
  @driver.with_isolated_pg_db("p5_r4_blk_01", async fn(pg) {
    let (auth_o, ent_o, (o_st, o_cfg, o_amt, o_prev_ver, o_ref_ver)) = @ontology.define_entity(
      P5B01PgOrder::Witness,
      "p5b01pg_ord",
      fn(m) {
        let st = m.state_col("state", states=["draft", "approved", "locked"], initial_states=[
          "draft",
        ])
        let cfg = m.registered_string("cfg_id")
        let amt = m.registered_int("amount")
        let prev_ver = m.registered_int("prev_ver", nullable=true)
        let ref_ver = m.registered_int("ref_ver", nullable=true)
        (st, cfg, amt, prev_ver, ref_ver)
      },
    )
    let (auth_c, _ent_c, c_val) = @ontology.define_entity(
      P5B01PgConfig::Witness,
      "p5b01pg_cfg",
      fn(m) { m.registered_int("val") },
    )
    let (auth_a, _ent_a, (a_tid, a_snap)) = @ontology.define_entity(
      P5B01PgAudit::Witness,
      "p5b01pg_aud",
      fn(m) { (m.fact_string("target_id"), m.fact_json("snapshot_json")) },
    )

    let gate_ver = auth_o.define_gate(
      "g_lock_ver",
      entered_state="locked",
      refusal_code="GATE_VER_TOO_LOW",
      predicate=@ontology.Expr::Binary(
        @ontology.BinaryOp::And,
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Gte,
          @ontology.Expr::TargetCol(entity="p5b01pg_ord", col="_version"),
          @ontology.Expr::LitInt(3L),
        ),
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Gte,
          @ontology.Expr::EntityCol(
            entity="p5b01pg_cfg",
            row_id_expr=@ontology.field_expr(o_cfg),
            col="_version",
          ),
          @ontology.Expr::LitInt(2L),
        ),
      ),
    )

    let spec_o = auth_o.build_spec(gates=[gate_ver])
    let spec_c = auth_c.build_spec()
    let spec_a = auth_a.build_spec()

    let b_ord = auth_o.export_birth(
      "b_ord",
      body=@ontology.patch_stmt([
        @ontology.birth_state(auth_o, o_st, "draft"),
        @ontology.birth_set(auth_o, o_cfg, @ontology.Expr::Param("cfg_id")),
        @ontology.birth_set(auth_o, o_amt, @ontology.Expr::Param("amount")),
      ]),
    )
    let b_cfg = auth_c.export_birth(
      "b_cfg",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_c, c_val, @ontology.Expr::Param("val")),
      ]),
    )
    let t_bump_cfg = auth_c.export_transition(
      "t_bump_cfg",
      body=@ontology.patch_stmt([
        @ontology.patch_add(auth_c, c_val, @ontology.Expr::LitInt(1L)),
      ]),
    )
    let t_edit_ord_c = auth_o.export_transition(
      "t_edit_ord_c",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_o, o_amt, @ontology.Expr::Param("amount")),
        @ontology.patch_set(
          auth_o,
          o_prev_ver,
          @ontology.Expr::TargetCol(entity="p5b01pg_ord", col="_version"),
        ),
        @ontology.patch_set(
          auth_o,
          o_ref_ver,
          @ontology.Expr::EntityCol(
            entity="p5b01pg_cfg",
            row_id_expr=@ontology.field_expr(o_cfg),
            col="_version",
          ),
        ),
      ]),
    )
    let t_approve = auth_o.export_transition(
      "t_approve",
      from_states=Some(["draft"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_o, o_st, "approved"),
        @ontology.patch_set(auth_o, o_amt, @ontology.Expr::Param("amount")),
      ]),
    )
    let t_lock = auth_o.export_transition(
      "t_lock",
      from_states=Some(["approved"]),
      body=@ontology.patch_stmt([@ontology.patch_state(auth_o, o_st, "locked")]),
    )
    let b_aud_before = auth_a.export_birth(
      "b_aud_before",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_a, a_tid, @ontology.Expr::Param("id")),
        @ontology.birth_set(
          auth_a,
          a_snap,
          @ontology.expr_json_object([
            (
              "before_ver",
              @ontology.Expr::EntityCol(
                entity="p5b01pg_ord",
                row_id_expr=@ontology.Expr::Param("id"),
                col="_version",
              ),
            ),
            (
              "before_amt",
              @ontology.Expr::EntityCol(
                entity="p5b01pg_ord",
                row_id_expr=@ontology.Expr::Param("id"),
                col="amount",
              ),
            ),
          ]),
        ),
      ]),
    )
    let b_aud_after = auth_a.export_birth(
      "b_aud_after",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_a, a_tid, @ontology.Expr::CausePk),
        @ontology.birth_set(
          auth_a,
          a_snap,
          @ontology.expr_json_object([
            (
              "after_ver",
              @ontology.Expr::CauseCol(entity="p5b01pg_ord", col="_version"),
            ),
            (
              "entity_ver",
              @ontology.Expr::EntityCol(
                entity="p5b01pg_ord",
                row_id_expr=@ontology.Expr::CausePk,
                col="_version",
              ),
            ),
            (
              "cfg_ver",
              @ontology.Expr::EntityCol(
                entity="p5b01pg_cfg",
                row_id_expr=@ontology.Expr::CauseCol(
                  entity="p5b01pg_ord",
                  col="cfg_id",
                ),
                col="_version",
              ),
            ),
          ]),
        ),
      ]),
    )
    // Also test a Mode-C-eligible Update cascade rule using `EntityCol(..., CauseCol(...), "_version")`
    // to prove `expr_uses_cause_col_only` recurses into `EntityCol.row_id_expr` and safely routes Mode D!
    let t_mirror_cfg_ver = auth_o.export_transition(
      "t_mirror_cfg_ver",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth_o,
          o_ref_ver,
          @ontology.Expr::EntityCol(
            entity="p5b01pg_cfg",
            row_id_expr=@ontology.Expr::CauseCol(
              entity="p5b01pg_ord",
              col="cfg_id",
            ),
            col="_version",
          ),
        ),
      ]),
    )

    let rule_aud_after = @ontology.bind_birth_on_enter(
      "r_aud_after",
      ent_o,
      cause_state="approved",
      b_aud_after,
      id_expr=@ontology.Expr::CausePk,
    )
    let rule_mirror_ver = @ontology.bind_transition_on_enter(
      "r_mirror_ver",
      ent_o,
      cause_state="approved",
      t_mirror_cfg_ver,
      match_spec=@ontology.MatchSpec::MatchSelf,
    )

    let match_id = @ontology.MatchSpec::MatchByColEq(
      target_col="id",
      scalar=@ontology.ScalarRef::ParamScalar("id"),
      extra_filter=None,
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "p5b01pg_mod",
        entities=[spec_o, spec_c, spec_a],
        cascade_rules=[rule_aud_after, rule_mirror_ver],
        interactions=[
          @ontology.InteractionDecl::new(
            "create_cfg",
            params=[
              p5b01_pg_param("id", @ontology.ColumnValueType::Text),
              p5b01_pg_param("val", @ontology.ColumnValueType::Int64),
            ],
            actions=[
              @ontology.bind_birth_action(
                "a_cc",
                b_cfg,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "create_ord",
            params=[
              p5b01_pg_param("id", @ontology.ColumnValueType::Text),
              p5b01_pg_param("cfg_id", @ontology.ColumnValueType::Text),
              p5b01_pg_param("amount", @ontology.ColumnValueType::Int64),
            ],
            actions=[
              @ontology.bind_birth_action(
                "a_co",
                b_ord,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "bump_cfg",
            params=[p5b01_pg_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action("a_bc", t_bump_cfg, match_spec=match_id),
            ],
          ),
          @ontology.InteractionDecl::new(
            "edit_ord_c",
            params=[
              p5b01_pg_param("id", @ontology.ColumnValueType::Text),
              p5b01_pg_param("amount", @ontology.ColumnValueType::Int64),
            ],
            actions=[
              @ontology.bind_action("a_eoc", t_edit_ord_c, match_spec=match_id),
            ],
          ),
          @ontology.InteractionDecl::new(
            "approve_with_audit",
            params=[
              p5b01_pg_param("id", @ontology.ColumnValueType::Text),
              p5b01_pg_param("audit_id", @ontology.ColumnValueType::Text),
              p5b01_pg_param("amount", @ontology.ColumnValueType::Int64),
            ],
            actions=[
              @ontology.bind_action("a_app", t_approve, match_spec=match_id),
              @ontology.bind_birth_action(
                "a_ab",
                b_aud_before,
                id_expr=@ontology.Expr::Param("audit_id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "lock_ord",
            params=[p5b01_pg_param("id", @ontology.ColumnValueType::Text)],
            actions=[@ontology.bind_action("a_lk", t_lock, match_spec=match_id)],
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)
    let _ = eng.dispatch(
      "create_cfg",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("cfg1")),
          ("val", @driver.SqlValue::Int(10L)),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "create_ord",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o1")),
          ("cfg_id", @driver.SqlValue::Text("cfg1")),
          ("amount", @driver.SqlValue::Int(100L)),
        ]),
      ),
    )

    // 1. Mode C single-entity update reading TargetCol("_version") = 1L and EntityCol("cfg", ..., "_version") = 1L
    eng.reset_executed_op_tags()
    let _ = eng.dispatch(
      "edit_ord_c",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o1")),
          ("amount", @driver.SqlValue::Int(150L)),
        ]),
      ),
    )
    assert_true(
      eng
      .executed_op_tags()
      .contains(@sql_compiler.PlanOpTag::SetUpdateWithChangeTag),
    )
    let o_after_edit = p5b01_pg_find(eng.read_table("p5b01pg_ord"), "o1")
    assert_eq(p5b01_pg_int(o_after_edit, "_version"), 2L)
    assert_eq(p5b01_pg_int(o_after_edit, "prev_ver"), 1L)
    assert_eq(p5b01_pg_int(o_after_edit, "ref_ver"), 1L)

    // 2. Sibling AdminAuditLog (`before_ver` = s0 = 2) + Layer-1 Cascade AdminAuditLog (`after_ver` = 3, `cfg_ver` = 1)
    let _ = eng.dispatch(
      "approve_with_audit",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o1")),
          ("audit_id", @driver.SqlValue::Text("before:o1")),
          ("amount", @driver.SqlValue::Int(250L)),
        ]),
      ),
    )
    let aud_rows = eng.read_table("p5b01pg_aud")
    let before_snap = p5b01_pg_str(
      p5b01_pg_find(aud_rows, "before:o1"),
      "snapshot_json",
    )
    assert_true(
      before_snap.contains("\"before_ver\":2") ||
      before_snap.contains("\"before_ver\": 2"),
    )
    assert_true(
      before_snap.contains("\"before_amt\":150") ||
      before_snap.contains("\"before_amt\": 150"),
    )

    let after_snap = p5b01_pg_str(
      p5b01_pg_find(aud_rows, "o1"),
      "snapshot_json",
    )
    assert_true(
      after_snap.contains("\"after_ver\":3") ||
      after_snap.contains("\"after_ver\": 3"),
    )
    assert_true(
      after_snap.contains("\"entity_ver\":3") ||
      after_snap.contains("\"entity_ver\": 3"),
    )
    assert_true(
      after_snap.contains("\"cfg_ver\":1") ||
      after_snap.contains("\"cfg_ver\": 1"),
    )

    let o_after_app = p5b01_pg_find(eng.read_table("p5b01pg_ord"), "o1")
    // Layer 0 bumped o1 to v3, Layer 1 r_mirror_ver bumped o1 to v4 and mirrored cfg_ver = 1
    assert_eq(p5b01_pg_int(o_after_app, "_version"), 4L)
    assert_eq(p5b01_pg_int(o_after_app, "ref_ver"), 1L)

    // 3. GateDecl on entering "locked": fails while cfg1._version == 1L (< 2L), rolls back cleanly
    let lock_fail : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
      eng.dispatch(
        "lock_ord",
        input=@engine.DispatchInput::new(
          params=Map([("id", @driver.SqlValue::Text("o1"))]),
        ),
      ),
    ) catch {
      err => Err(err)
    }
    assert_true(
      lock_fail is Err(@engine.EngineError::Refused(code="GATE_VER_TOO_LOW")),
    )
    let o_still_app = p5b01_pg_find(eng.read_table("p5b01pg_ord"), "o1")
    assert_eq(p5b01_pg_str(o_still_app, "state"), "approved")

    // Bump cfg1 -> _version = 2L, then lock_ord succeeds!
    let _ = eng.dispatch(
      "bump_cfg",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("cfg1"))]),
      ),
    )
    let _ = eng.dispatch(
      "lock_ord",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("o1"))]),
      ),
    )
    let o_locked = p5b01_pg_find(eng.read_table("p5b01pg_ord"), "o1")
    assert_eq(p5b01_pg_str(o_locked, "state"), "locked")
  })
}
