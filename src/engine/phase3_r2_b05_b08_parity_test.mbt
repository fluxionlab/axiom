///|
/// Phase 3 `M-01 / S1.2` Mode C vs Mode D write-side semantic parity regression tests:
/// - `R2-B-05`: `AddDelta(NULL)` commutativity & distinction from initial `NULL` across Mode C,
///   Mode D, and Mode C Birth (`[AddDelta(NULL), AddDelta(5)] == [AddDelta(5), AddDelta(NULL)] == NULL`,
///   initial `s0=NULL` + `AddDelta(5)` == `5`, `Set(NULL)` + `AddDelta(5)` == `5`).
/// - `R2-B-06`: Mode D `Min`/`Max` ignores single-side `NULL` (PG `LEAST`/`GREATEST`), `Bool`
///   ordering/extrema (`false < true`), and single-`Patch` same-column `[Set, AddDelta]` /
///   `[AddDelta, Set]` / `[Set, Set]` / `[AddDelta, AddDelta]` parity across Mode A/B/C/D.
/// - `R2-B-07`: `Text` `Param` concatenation (`||`) in Mode C/D without PG `42883`, while untyped
///   `SqlValue::Null` in numeric `Add(Param(Null), LitInt(5))` does NOT mis-cast to `::text`.
/// - `R2-B-08`: Mode C `MatchByColEq` on a materialized `SameRowScalar` derived column preserves
///   real non-empty `cause_pk` under multi-cause `reached_state` while staying on Mode C `O(1)`.

///|
priv enum P3R2B05Row {
  Witness
}

///|
priv enum P3R2B06Row {
  Witness
}

///|
priv enum P3R2B06WarB {
  Witness
}

///|
priv enum P3R2B07Row {
  Witness
}

///|
priv enum P3R2B08Src {
  Witness
}

///|
priv enum P3R2B08Tgt {
  Witness
}

///|
async test "phase3_r2_b05_pg_add_delta_null_commutativity: AddDelta(NULL) is commutative in Mode D and matches Mode C SQL (including s0=NULL, Set(NULL)+AddDelta, and Mode C Birth)" {
  @driver.with_isolated_pg_db("p3_r2_b05", max_connections=4, async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth_r, _ent_r, (r_val, r_dummy)) = @ontology.define_entity(
      P3R2B05Row::Witness,
      "r2b05_row",
      fn(m) {
        (m.registered_int("val", nullable=true), m.registered_int("dummy"))
      },
    )
    let b_plain = auth_r.export_birth(
      "b_plain",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_r, r_val, @ontology.Expr::Param("init_v")),
        @ontology.birth_set(auth_r, r_dummy, @ontology.Expr::LitInt(0L)),
      ]),
    )
    // Mode C Birth with multiple same-col Set + AddDelta & AddDelta(NULL) + AddDelta(5)
    let b_set_then_add = auth_r.export_birth(
      "b_set_then_add",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_r, r_val, @ontology.Expr::LitInt(10L)),
        @ontology.patch_add(auth_r, r_val, @ontology.Expr::LitInt(5L)),
        @ontology.birth_set(auth_r, r_dummy, @ontology.Expr::LitInt(0L)),
      ]),
    )
    let b_null_then_add = auth_r.export_birth(
      "b_null_then_add",
      body=@ontology.patch_stmt([
        @ontology.patch_add(auth_r, r_val, @ontology.Expr::LitNull),
        @ontology.patch_add(auth_r, r_val, @ontology.Expr::LitInt(5L)),
        @ontology.birth_set(auth_r, r_dummy, @ontology.Expr::LitInt(0L)),
      ]),
    )
    let t_add_null = auth_r.export_transition(
      "t_add_null",
      body=@ontology.patch_stmt([
        @ontology.patch_add(auth_r, r_val, @ontology.Expr::LitNull),
      ]),
    )
    let t_add_5 = auth_r.export_transition(
      "t_add_5",
      body=@ontology.patch_stmt([
        @ontology.patch_add(auth_r, r_val, @ontology.Expr::LitInt(5L)),
      ]),
    )
    let t_add_3 = auth_r.export_transition(
      "t_add_3",
      body=@ontology.patch_stmt([
        @ontology.patch_add(auth_r, r_val, @ontology.Expr::LitInt(3L)),
      ]),
    )
    // Force Mode D (non-Mode-B, non-Mode-C) by adding a second action on `val` that conditionally
    // refuses on an unreachable sentinel (`dummy == -999`), keeping `val` in Mode D FoldOp!
    let t_force_mode_d = auth_r.export_transition(
      "t_force_mode_d",
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(r_dummy),
          @ontology.Expr::LitInt(-999L),
        ),
        then_branch=@ontology.TransitionStmt::Refuse(
          code="NEVER",
          branch_ordinal=0,
        ),
        else_branch=@ontology.TransitionStmt::Skip,
      ),
    )
    let t_set_null = auth_r.export_transition(
      "t_set_null",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_r, r_val, @ontology.Expr::LitNull),
      ]),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new("p3_r2_b05", entities=[auth_r.build_spec()], interactions=[
        @ontology.InteractionDecl::new(
          "seed",
          params=[
            deact_param("rid", @ontology.ColumnValueType::Text),
            {
              name: "init_v",
              value_type: @ontology.ColumnValueType::Int64,
              required: false,
            },
          ],
          actions=[
            @ontology.bind_birth_action(
              "mk",
              b_plain,
              id_expr=@ontology.Expr::Param("rid"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new("birth_combo", actions=[
          @ontology.bind_birth_action(
            "mk1",
            b_set_then_add,
            id_expr=@ontology.Expr::LitString("bc_15"),
            binding_ordinal=1,
          ),
          @ontology.bind_birth_action(
            "mk2",
            b_null_then_add,
            id_expr=@ontology.Expr::LitString("bc_null"),
            binding_ordinal=2,
          ),
        ]),
        // Mode C: AddDelta(NULL) + AddDelta(5)
        @ontology.InteractionDecl::new(
          "mode_c_null_5",
          params=[deact_param("rid", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "a1",
              t_add_null,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("rid"),
                extra_filter=None,
              ),
              binding_ordinal=1,
            ),
            @ontology.bind_action(
              "a2",
              t_add_5,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("rid"),
                extra_filter=None,
              ),
              binding_ordinal=2,
            ),
          ],
        ),
        // Mode D Order 1: AddDelta(NULL) BEFORE AddDelta(5)
        @ontology.InteractionDecl::new(
          "mode_d_null_then_5",
          params=[deact_param("rid", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "a1",
              t_add_null,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("rid"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
            ),
            @ontology.bind_action(
              "a2",
              t_add_5,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("rid"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=2,
            ),
            @ontology.bind_action(
              "fmd",
              t_force_mode_d,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("rid"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(3L)),
              binding_ordinal=3,
            ),
          ],
        ),
        // Mode D Order 2: AddDelta(5) BEFORE AddDelta(NULL)
        @ontology.InteractionDecl::new(
          "mode_d_5_then_null",
          params=[deact_param("rid", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "a1",
              t_add_5,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("rid"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
            ),
            @ontology.bind_action(
              "a2",
              t_add_null,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("rid"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=2,
            ),
            @ontology.bind_action(
              "fmd",
              t_force_mode_d,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("rid"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(3L)),
              binding_ordinal=3,
            ),
          ],
        ),
        // Mode D: s0=NULL + AddDelta(5) + AddDelta(3) == 8 (unpoisoned initial NULL starts at 0)
        @ontology.InteractionDecl::new(
          "mode_d_5_and_3",
          params=[deact_param("rid", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "a1",
              t_add_5,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("rid"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
            ),
            @ontology.bind_action(
              "a2",
              t_add_3,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("rid"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=2,
            ),
            @ontology.bind_action(
              "fmd",
              t_force_mode_d,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("rid"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(3L)),
              binding_ordinal=3,
            ),
          ],
        ),
        // Mode D: AddDelta(NULL) -> Set(NULL) -> AddDelta(5) == 5 (Set clears poison!)
        @ontology.InteractionDecl::new(
          "mode_d_poison_then_set_null_then_5",
          params=[deact_param("rid", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "a1",
              t_add_null,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("rid"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
            ),
            @ontology.bind_action(
              "a2",
              t_set_null,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("rid"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=2,
            ),
            @ontology.bind_action(
              "a3",
              t_add_5,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("rid"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(3L)),
              binding_ordinal=3,
            ),
          ],
        ),
      ]),
    ])

    let eng = @engine.Engine::open(pg, plan)
    for
      pair in [
        ("rc_10", @driver.SqlValue::Int(10L)),
        ("rd1_10", @driver.SqlValue::Int(10L)),
        ("rd2_10", @driver.SqlValue::Int(10L)),
        ("rc_null", @driver.SqlValue::Null),
        ("rd1_null", @driver.SqlValue::Null),
        ("rd2_null", @driver.SqlValue::Null),
        ("rd_init_null", @driver.SqlValue::Null),
        ("rd_clear_poison", @driver.SqlValue::Int(10L)),
      ] {
      let _ = eng.dispatch(
        "seed",
        input=@engine.DispatchInput::new(
          params=Map([
            ("rid", @driver.SqlValue::Text(pair.0)),
            ("init_v", pair.1),
          ]),
        ),
      )
    }

    let _ = eng.dispatch(
      "mode_c_null_5",
      input=@engine.DispatchInput::new(
        params=Map([("rid", @driver.SqlValue::Text("rc_10"))]),
      ),
    )
    eng.reset_executed_op_tags()
    let _ = eng.dispatch(
      "mode_d_null_then_5",
      input=@engine.DispatchInput::new(
        params=Map([("rid", @driver.SqlValue::Text("rd1_10"))]),
      ),
    )
    let mut rd1_used_mode_d = false
    for tag in eng.executed_op_tags() {
      if tag == @sql_compiler.PlanOpTag::FoldReadLockedTag {
        rd1_used_mode_d = true
      }
    }
    assert_true(rd1_used_mode_d)
    let _ = eng.dispatch(
      "mode_d_5_then_null",
      input=@engine.DispatchInput::new(
        params=Map([("rid", @driver.SqlValue::Text("rd2_10"))]),
      ),
    )
    let _ = eng.dispatch(
      "mode_c_null_5",
      input=@engine.DispatchInput::new(
        params=Map([("rid", @driver.SqlValue::Text("rc_null"))]),
      ),
    )
    let _ = eng.dispatch(
      "mode_d_null_then_5",
      input=@engine.DispatchInput::new(
        params=Map([("rid", @driver.SqlValue::Text("rd1_null"))]),
      ),
    )
    let _ = eng.dispatch(
      "mode_d_5_then_null",
      input=@engine.DispatchInput::new(
        params=Map([("rid", @driver.SqlValue::Text("rd2_null"))]),
      ),
    )
    let _ = eng.dispatch(
      "mode_d_5_and_3",
      input=@engine.DispatchInput::new(
        params=Map([("rid", @driver.SqlValue::Text("rd_init_null"))]),
      ),
    )
    let _ = eng.dispatch(
      "mode_d_poison_then_set_null_then_5",
      input=@engine.DispatchInput::new(
        params=Map([("rid", @driver.SqlValue::Text("rd_clear_poison"))]),
      ),
    )
    let _ = eng.dispatch("birth_combo")

    let rows = eng.read_table("r2b05_row")
    assert_eq(
      deact_find_row(rows, "rc_10").get("val"),
      Some(@driver.SqlValue::Null),
    )
    assert_eq(
      deact_find_row(rows, "rd1_10").get("val"),
      Some(@driver.SqlValue::Null),
    )
    assert_eq(
      deact_find_row(rows, "rd2_10").get("val"),
      Some(@driver.SqlValue::Null),
    )
    assert_eq(
      deact_find_row(rows, "rc_null").get("val"),
      Some(@driver.SqlValue::Null),
    )
    assert_eq(
      deact_find_row(rows, "rd1_null").get("val"),
      Some(@driver.SqlValue::Null),
    )
    assert_eq(
      deact_find_row(rows, "rd2_null").get("val"),
      Some(@driver.SqlValue::Null),
    )
    assert_eq(
      deact_find_row(rows, "rd_init_null").get("val"),
      Some(@driver.SqlValue::Int(8L)),
    )
    assert_eq(
      deact_find_row(rows, "rd_clear_poison").get("val"),
      Some(@driver.SqlValue::Int(5L)),
    )
    assert_eq(
      deact_find_row(rows, "bc_15").get("val"),
      Some(@driver.SqlValue::Int(15L)),
    )
    assert_eq(
      deact_find_row(rows, "bc_null").get("val"),
      Some(@driver.SqlValue::Null),
    )
  })
}

///|
async test "phase3_r2_b06_pg_min_max_bool_and_same_col_patch: Mode D Min/Max NULL & Bool ordering/extrema and single-Patch same-col Set/AddDelta parity across Mode A/B/C/D" {
  @driver.with_isolated_pg_db("p3_r2_b06", max_connections=4, async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (
      auth_r,
      _ent_r,
      (
        r_min_nl,
        r_max_nl,
        r_blt,
        r_bgt,
        r_bmin,
        r_bmax,
        r_set_add,
        r_add_set,
        r_add_add,
        r_set_null_add,
        r_set_add_null_add,
        r_dummy,
      ),
    ) = @ontology.define_entity(P3R2B06Row::Witness, "r2b06_row", fn(m) {
      (
        m.registered_int("min_nl", nullable=true),
        m.registered_int("max_nl", nullable=true),
        m.registered_bool("blt", nullable=true),
        m.registered_bool("bgt", nullable=true),
        m.registered_bool("bmin", nullable=true),
        m.registered_bool("bmax", nullable=true),
        m.registered_int("set_add", nullable=true),
        m.registered_int("add_set", nullable=true),
        m.registered_int("add_add", nullable=true),
        m.registered_int("set_null_add", nullable=true),
        m.registered_int("set_add_null_add", nullable=true),
        m.registered_int("dummy"),
      )
    })
    let (auth_wb, _ent_wb, wb_v) = @ontology.define_entity(
      P3R2B06WarB::Witness,
      "r2b06_wb",
      fn(m) { m.registered_int("v") },
    )

    let t_eval = auth_r.export_transition(
      "t_eval",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth_r,
          r_min_nl,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Min,
            @ontology.Expr::LitNull,
            @ontology.Expr::LitInt(5L),
          ),
        ),
        @ontology.patch_set(
          auth_r,
          r_max_nl,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Max,
            @ontology.Expr::LitInt(9L),
            @ontology.Expr::LitNull,
          ),
        ),
        @ontology.patch_set(
          auth_r,
          r_blt,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Lt,
            @ontology.Expr::LitBool(false),
            @ontology.Expr::LitBool(true),
          ),
        ),
        @ontology.patch_set(
          auth_r,
          r_bgt,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Gt,
            @ontology.Expr::LitBool(false),
            @ontology.Expr::LitBool(true),
          ),
        ),
        @ontology.patch_set(
          auth_r,
          r_bmin,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Min,
            @ontology.Expr::LitBool(false),
            @ontology.Expr::LitBool(true),
          ),
        ),
        @ontology.patch_set(
          auth_r,
          r_bmax,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Max,
            @ontology.Expr::LitBool(false),
            @ontology.Expr::LitBool(true),
          ),
        ),
        // Same-column sequential Set + AddDelta inside ONE Patch!
        @ontology.patch_set(auth_r, r_set_add, @ontology.Expr::LitInt(10L)),
        @ontology.patch_add(auth_r, r_set_add, @ontology.Expr::LitInt(5L)),
        // Same-column sequential AddDelta + Set -> Set wins!
        @ontology.patch_add(auth_r, r_add_set, @ontology.Expr::LitInt(5L)),
        @ontology.patch_set(auth_r, r_add_set, @ontology.Expr::LitInt(20L)),
        // Same-column sequential AddDelta + AddDelta -> s0 + 4 + 6!
        @ontology.patch_add(auth_r, r_add_add, @ontology.Expr::LitInt(4L)),
        @ontology.patch_add(auth_r, r_add_add, @ontology.Expr::LitInt(6L)),
        // Same-column Set(NULL) + AddDelta(7) -> 7!
        @ontology.patch_set(auth_r, r_set_null_add, @ontology.Expr::LitNull),
        @ontology.patch_add(auth_r, r_set_null_add, @ontology.Expr::LitInt(7L)),
        // Same-column Set(10) + AddDelta(NULL) + AddDelta(5) -> NULL!
        @ontology.patch_set(
          auth_r,
          r_set_add_null_add,
          @ontology.Expr::LitInt(10L),
        ),
        @ontology.patch_add(auth_r, r_set_add_null_add, @ontology.Expr::LitNull),
        @ontology.patch_add(
          auth_r,
          r_set_add_null_add,
          @ontology.Expr::LitInt(5L),
        ),
      ]),
    )
    let t_force_mode_d = auth_r.export_transition(
      "t_force_mode_d",
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(r_dummy),
          @ontology.Expr::LitInt(-999L),
        ),
        then_branch=@ontology.TransitionStmt::Refuse(
          code="NEVER",
          branch_ordinal=0,
        ),
        else_branch=@ontology.TransitionStmt::Skip,
      ),
    )
    let t_d1 = auth_r.export_transition(
      "t_d1",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_r, r_dummy, @ontology.Expr::LitInt(1L)),
      ]),
    )
    let t_d2 = auth_r.export_transition(
      "t_d2",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_r, r_dummy, @ontology.Expr::LitInt(2L)),
      ]),
    )
    let t_war_a = auth_r.export_transition(
      "t_war_a",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth_r,
          r_dummy,
          @ontology.Expr::EntityCol(
            entity="r2b06_wb",
            row_id_expr=@ontology.Expr::LitString("wb1"),
            col="v",
          ),
        ),
        @ontology.patch_set(auth_r, r_set_add, @ontology.Expr::LitInt(10L)),
        @ontology.patch_add(auth_r, r_set_add, @ontology.Expr::LitInt(5L)),
      ]),
    )
    let t_war_b = auth_wb.export_transition(
      "t_war_b",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth_wb,
          wb_v,
          @ontology.Expr::EntityCol(
            entity="r2b06_row",
            row_id_expr=@ontology.Expr::LitString("row_a"),
            col="dummy",
          ),
        ),
      ]),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "p3_r2_b06",
        entities=[auth_r.build_spec(), auth_wb.build_spec()],
        interactions=[
          // Mode C
          @ontology.InteractionDecl::new("run_mode_c", actions=[
            @ontology.bind_action(
              "do_c",
              t_eval,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="row_c"),
            ),
          ]),
          // Mode D (Refuse branch forces pure Mode D FoldOp)
          @ontology.InteractionDecl::new("run_mode_d", actions=[
            @ontology.bind_action(
              "do_d",
              t_eval,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="row_d"),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
            ),
            @ontology.bind_action(
              "fmd",
              t_force_mode_d,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="row_d"),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=2,
            ),
          ]),
          // Mode B (`MixedFoldSetSinglePublish`: fold on `dummy`, set `t_eval` on `row_b`)
          @ontology.InteractionDecl::new("run_mode_b", actions=[
            @ontology.bind_action(
              "f1",
              t_d1,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="row_b"),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              binding_ordinal=1,
            ),
            @ontology.bind_action(
              "f2",
              t_d2,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="row_b"),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              binding_ordinal=2,
            ),
            @ontology.bind_action(
              "s_eval",
              t_eval,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="row_b"),
              binding_ordinal=3,
            ),
          ]),
          // Mode A (`CrossTableWarSiblingCte`)
          @ontology.InteractionDecl::new("run_mode_a", actions=[
            @ontology.bind_action(
              "wa",
              t_war_a,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="row_a"),
              binding_ordinal=1,
            ),
            @ontology.bind_action(
              "wb",
              t_war_b,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="wb1"),
              binding_ordinal=2,
            ),
          ]),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)
    let _ = pg.execute(
      "INSERT INTO \"r2b06_row\" (\"id\", \"add_add\", \"dummy\") VALUES ('row_c', 100, 0), ('row_d', 100, 0), ('row_b', 100, 0), ('row_a', 100, 1)",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"r2b06_wb\" (\"id\", \"v\") VALUES ('wb1', 42)",
      [],
    )

    let _ = eng.dispatch("run_mode_c")
    eng.reset_executed_op_tags()
    let _ = eng.dispatch("run_mode_d")
    let mut b06_used_mode_d = false
    for tag in eng.executed_op_tags() {
      if tag == @sql_compiler.PlanOpTag::FoldReadLockedTag {
        b06_used_mode_d = true
      }
    }
    assert_true(b06_used_mode_d)
    let _ = eng.dispatch("run_mode_b")
    let _ = eng.dispatch("run_mode_a")

    let rows = eng.read_table("r2b06_row")
    for rid in ["row_c", "row_d", "row_b"] {
      let row = deact_find_row(rows, rid)
      assert_eq(row.get("min_nl"), Some(@driver.SqlValue::Int(5L)))
      assert_eq(row.get("max_nl"), Some(@driver.SqlValue::Int(9L)))
      assert_eq(row.get("blt"), Some(@driver.SqlValue::Bool(true)))
      assert_eq(row.get("bgt"), Some(@driver.SqlValue::Bool(false)))
      assert_eq(row.get("bmin"), Some(@driver.SqlValue::Bool(false)))
      assert_eq(row.get("bmax"), Some(@driver.SqlValue::Bool(true)))
      assert_eq(row.get("set_add"), Some(@driver.SqlValue::Int(15L)))
      assert_eq(row.get("add_set"), Some(@driver.SqlValue::Int(20L)))
      assert_eq(row.get("add_add"), Some(@driver.SqlValue::Int(110L)))
      assert_eq(row.get("set_null_add"), Some(@driver.SqlValue::Int(7L)))
      assert_eq(row.get("set_add_null_add"), Some(@driver.SqlValue::Null))
    }
    let row_a = deact_find_row(rows, "row_a")
    assert_eq(row_a.get("set_add"), Some(@driver.SqlValue::Int(15L)))
    assert_eq(row_a.get("dummy"), Some(@driver.SqlValue::Int(42L)))
  })
}

///|
async test "phase3_r2_b07_pg_text_param_concat_and_null_numeric_add: Text Param Add uses || without PG 42883, while untyped Null in numeric Add stays numeric" {
  @driver.with_isolated_pg_db("p3_r2_b07", max_connections=4, async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth_r, _ent_r, (r_label, r_num, r_dummy)) = @ontology.define_entity(
      P3R2B07Row::Witness,
      "r2b07_row",
      fn(m) {
        (
          m.registered_string("label", nullable=true),
          m.registered_int("num", nullable=true),
          m.registered_int("dummy"),
        )
      },
    )
    let t_concat = auth_r.export_transition(
      "t_concat",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth_r,
          r_label,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.Expr::Param("p1"),
            @ontology.Expr::Param("p2"),
          ),
        ),
        // Untyped optional param `opt_n` used first in IsNull and then in numeric Add(Param("opt_n"), LitInt(5))
        @ontology.patch_set(
          auth_r,
          r_num,
          @ontology.Expr::IfElse(
            cond=@ontology.Expr::Unary(
              @ontology.UnaryOp::IsNull,
              @ontology.Expr::Param("opt_n"),
            ),
            then_expr=@ontology.Expr::Binary(
              @ontology.BinaryOp::Add,
              @ontology.Expr::Param("opt_n"),
              @ontology.Expr::LitInt(5L),
            ),
            else_expr=@ontology.Expr::Binary(
              @ontology.BinaryOp::Add,
              @ontology.Expr::Param("opt_n"),
              @ontology.Expr::LitInt(5L),
            ),
          ),
        ),
      ]),
    )
    let t_force_mode_d = auth_r.export_transition(
      "t_force_mode_d",
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(r_dummy),
          @ontology.Expr::LitInt(-999L),
        ),
        then_branch=@ontology.TransitionStmt::Refuse(
          code="NEVER",
          branch_ordinal=0,
        ),
        else_branch=@ontology.TransitionStmt::Skip,
      ),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "p3_r2_b07",
        entities=[auth_r.build_spec()],
        interactions=[
          // Mode C
          @ontology.InteractionDecl::new(
            "concat_mode_c",
            params=[
              deact_param("p1", @ontology.ColumnValueType::Text),
              deact_param("p2", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_action(
                "do_c",
                t_concat,
                match_spec=@ontology.MatchSpec::MatchConst(const_pk="rc"),
              ),
            ],
          ),
          // Mode D (Refuse branch forces pure Mode D FoldOp)
          @ontology.InteractionDecl::new(
            "concat_mode_d",
            params=[
              deact_param("p1", @ontology.ColumnValueType::Text),
              deact_param("p2", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_action(
                "do_d",
                t_concat,
                match_spec=@ontology.MatchSpec::MatchConst(const_pk="rd"),
                order=Some(@ontology.OrderSpec::ConstOrder(1L)),
                binding_ordinal=1,
              ),
              @ontology.bind_action(
                "fmd",
                t_force_mode_d,
                match_spec=@ontology.MatchSpec::MatchConst(const_pk="rd"),
                order=Some(@ontology.OrderSpec::ConstOrder(2L)),
                binding_ordinal=2,
              ),
            ],
          ),
        ],
        queries=[
          @ontology.QuerySpec::new(
            name="q_concat",
            entity="r2b07_row",
            params=[
              deact_param("p1", @ontology.ColumnValueType::Text),
              deact_param("p2", @ontology.ColumnValueType::Text),
            ],
            filter=Some(
              @ontology.query_where(
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.field_expr(r_label),
                  @ontology.Expr::Binary(
                    @ontology.BinaryOp::Add,
                    @ontology.Expr::Param("p1"),
                    @ontology.Expr::Param("p2"),
                  ),
                ),
              ),
            ),
            projections=[@ontology.project_field(r_label)],
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)
    let _ = pg.execute(
      "INSERT INTO \"r2b07_row\" (\"id\", \"dummy\") VALUES ('rc', 0), ('rd', 0)",
      [],
    )

    let params_null_opt : Map[String, @driver.SqlValue] = Map([
      ("p1", @driver.SqlValue::Text("hello_")),
      ("p2", @driver.SqlValue::Text("world")),
      ("opt_n", @driver.SqlValue::Null),
    ])
    let _ = eng.dispatch(
      "concat_mode_c",
      input=@engine.DispatchInput::new(params=params_null_opt),
    )
    let _ = eng.dispatch(
      "concat_mode_d",
      input=@engine.DispatchInput::new(params=params_null_opt),
    )

    let rows = eng.read_table("r2b07_row")
    for rid in ["rc", "rd"] {
      let row = deact_find_row(rows, rid)
      assert_eq(row.get("label"), Some(@driver.SqlValue::Text("hello_world")))
      assert_eq(row.get("num"), Some(@driver.SqlValue::Null))
    }

    // Also test non-null Int64 for untyped `opt_n` -> 10 + 5 = 15
    let params_int_opt : Map[String, @driver.SqlValue] = Map([
      ("p1", @driver.SqlValue::Text("foo_")),
      ("p2", @driver.SqlValue::Text("bar")),
      ("opt_n", @driver.SqlValue::Int(10L)),
    ])
    let _ = eng.dispatch(
      "concat_mode_c",
      input=@engine.DispatchInput::new(params=params_int_opt),
    )
    let rows2 = eng.read_table("r2b07_row")
    assert_eq(
      deact_find_row(rows2, "rc").get("label"),
      Some(@driver.SqlValue::Text("foo_bar")),
    )
    assert_eq(
      deact_find_row(rows2, "rc").get("num"),
      Some(@driver.SqlValue::Int(15L)),
    )

    // Verify Read Query `q_concat` with `Param("p1") + Param("p2")`
    let qres = eng.query(
      "q_concat",
      input=@engine.QueryInput::new(
        params=Map([
          ("p1", @driver.SqlValue::Text("foo_")),
          ("p2", @driver.SqlValue::Text("bar")),
        ]),
      ),
    )
    assert_eq(qres.rows.length(), 1)
    let mut got_label : @driver.SqlValue? = None
    for kv in qres.rows[0] {
      if kv.0 == "label" {
        got_label = Some(kv.1)
      }
    }
    assert_eq(got_label, Some(@driver.SqlValue::Text("foo_bar")))
  })
}

///|
async test "phase3_r2_b08_pg_match_by_col_eq_derived_cause_pk: Mode C MatchByColEq on materialized SameRowScalar derived column preserves non-empty cause_pk under multi-cause reached_state" {
  @driver.with_isolated_pg_db("p3_r2_b08", max_connections=4, async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth_s, ent_s, (s_grp, s_st)) = @ontology.define_entity(
      P3R2B08Src::Witness,
      "r2b08_src",
      fn(m) {
        (
          m.fact_string("grp"),
          m.state_col("state", states=["open", "done"], initial_states=["open"]),
        )
      },
    )
    let (auth_t, _ent_t, (t_raw_ref, t_match_key, t_st)) = @ontology.define_entity(
      P3R2B08Tgt::Witness,
      "r2b08_tgt",
      fn(m) {
        (
          m.fact_string("raw_ref"),
          m.derived_string("match_key"),
          m.state_col("state", states=["idle", "active"], initial_states=[
            "idle",
          ]),
        )
      },
    )
    let _ = s_grp
    let b_s = auth_s.export_birth(
      "b_s",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_s, s_grp, @ontology.Expr::Param("grp")),
        @ontology.birth_state(auth_s, s_st, "open"),
      ]),
    )
    let b_t = auth_t.export_birth(
      "b_t",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_t, t_raw_ref, @ontology.Expr::Param("raw_ref")),
        @ontology.birth_state(auth_t, t_st, "idle"),
      ]),
    )
    let t_s_done = auth_s.export_transition(
      "t_s_done",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([@ontology.patch_state(auth_s, s_st, "done")]),
    )
    let t_t_act = auth_t.export_transition(
      "t_t_act",
      from_states=Some(["idle"]),
      reached_state=Some("active"),
      body=@ontology.patch_stmt([@ontology.patch_state(auth_t, t_st, "active")]),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "p3_r2_b08",
        entities=[
          auth_s.build_spec(),
          auth_t.build_spec(derived=[
            auth_t.define_derived(
              t_match_key,
              @ontology.DerivedDef::SameRowScalar(
                expr=@ontology.field_expr(t_raw_ref),
              ),
            ),
          ]),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "seed_s",
            params=[
              deact_param("sid", @ontology.ColumnValueType::Text),
              deact_param("grp", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "mk_s",
                b_s,
                id_expr=@ontology.Expr::Param("sid"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "seed_t",
            params=[
              deact_param("tid", @ontology.ColumnValueType::Text),
              deact_param("raw_ref", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "mk_t",
                b_t,
                id_expr=@ontology.Expr::Param("tid"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "close_grp",
            params=[deact_param("grp", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "do_done",
                t_s_done,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="grp",
                  scalar=@ontology.ScalarRef::ParamScalar("grp"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
        cascade_rules=[
          @ontology.bind_transition_on_enter(
            "r_act_by_derived_key",
            ent_s,
            cause_state="done",
            t_t_act,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="match_key",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)
    for sid in ["s1", "s2"] {
      let _ = eng.dispatch(
        "seed_s",
        input=@engine.DispatchInput::new(
          params=Map([
            ("sid", @driver.SqlValue::Text(sid)),
            ("grp", @driver.SqlValue::Text("g1")),
          ]),
        ),
      )
    }
    let _ = eng.dispatch(
      "seed_t",
      input=@engine.DispatchInput::new(
        params=Map([
          ("tid", @driver.SqlValue::Text("t1")),
          ("raw_ref", @driver.SqlValue::Text("s1")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "seed_t",
      input=@engine.DispatchInput::new(
        params=Map([
          ("tid", @driver.SqlValue::Text("t2")),
          ("raw_ref", @driver.SqlValue::Text("s2")),
        ]),
      ),
    )

    eng.reset_executed_op_tags()
    let res = eng.dispatch(
      "close_grp",
      input=@engine.DispatchInput::new(
        params=Map([("grp", @driver.SqlValue::Text("g1"))]),
      ),
    )

    // Verify Layer 1 stayed on Mode C (`SetUpdateWithChangeTag`, NO `FoldReadLockedTag`!)
    let mut saw_mode_c = false
    for tag in eng.executed_op_tags() {
      if tag == @sql_compiler.PlanOpTag::SetUpdateWithChangeTag {
        saw_mode_c = true
      }
      assert_true(tag != @sql_compiler.PlanOpTag::FoldReadLockedTag)
    }
    assert_true(saw_mode_c)

    // Verify `_Change_._reached_cause.cause_pk` is `"s1"` for `t1` and `"s2"` for `t2` (NOT `""`!)
    let chg = pg.query(
      "SELECT \"row_id\", \"cause_pk\" FROM \"_Change_\" WHERE \"tx_id\" = $1::bigint AND \"entity\" = 'r2b08_tgt' AND \"col_name\" = '_reached_cause' ORDER BY \"row_id\" ASC",
      [@driver.SqlValue::Int(res.tx_id)],
    )
    assert_eq(chg.length(), 2)
    assert_eq(chg[0].get_at(0), Some(@driver.SqlValue::Text("t1")))
    assert_eq(chg[0].get_at(1), Some(@driver.SqlValue::Text("s1")))
    assert_eq(chg[1].get_at(0), Some(@driver.SqlValue::Text("t2")))
    assert_eq(chg[1].get_at(1), Some(@driver.SqlValue::Text("s2")))

    // Also verify `res.reached_causes` matches!
    let rc_map : Map[String, String] = Map([])
    for rc in res.reached_causes {
      if rc.entity == "r2b08_tgt" {
        rc_map[rc.row_id] = rc.cause_pk
      }
    }
    assert_eq(rc_map.get("t1"), Some("s1"))
    assert_eq(rc_map.get("t2"), Some("s2"))
  })
}
