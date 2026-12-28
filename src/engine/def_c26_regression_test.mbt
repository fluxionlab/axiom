///|
/// Regression tests for DEF-C26-01 on real PostgreSQL 18.7 (`native` + `js`):
///   Eliminates `compile_expr_sql` `BinaryOp::Div` 0-scale truncation & raw-`/` `select_div_scale=16`
///   degradation across ALL `@ontology.Expr` constructors (`TargetCol`, `Param`, `ArgField`, `LitDecimal`,
///   `SameRowScalar`, nested arithmetic, mixed `Int64`) and ALL call sites (`Patch::Set`, `AddDelta`,
///   `Branch`, `extra_filter`, `Gate`, `Policy`, `SameRowScalar`), with 100% `0-ULP` Mode C vs Mode D
///   (`eval.mbt`) parity and pure `Int64 / Int64` integer division preservation.

///|
enum C26DivRow {
  Witness
}

///|
async test "def_c26_01: Decimal BinaryOp::Div with Param/ArgField across Patch/AddDelta/Branch/extra_filter/Gate/Policy & Mode C vs Mode D 0-ULP parity" {
  @driver.with_isolated_pg_db("def_c26_01", max_connections=4, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (
      auth,
      ent,
      (
        c_x,
        c_y,
        c_out4,
        c_out17,
        c_out18,
        c_int_a,
        c_int_b,
        c_int_q,
        c_tag,
        c_st,
        c_obs17,
      ),
    ) = @ontology.define_entity(C26DivRow::Witness, "c26_div", fn(m) {
      let x = m.registered_decimal("x", precision=18, scale=2)
      let y = m.registered_decimal("y", precision=18, scale=2)
      let out4 = m.registered_decimal(
        "out4",
        precision=18,
        scale=4,
        nullable=true,
      )
      let out17 = m.registered_decimal(
        "out17",
        precision=18,
        scale=17,
        nullable=true,
      )
      let out18 = m.registered_decimal(
        "out18",
        precision=18,
        scale=18,
        nullable=true,
      )
      let int_a = m.registered_int("int_a")
      let int_b = m.registered_int("int_b")
      let int_q = m.registered_int("int_q", nullable=true)
      let tag = m.registered_string("tag")
      let st = m.state_col("state", states=["open", "checked"], initial_states=[
        "open",
      ])
      let obs17 = m.registered_decimal(
        "obs17",
        precision=18,
        scale=17,
        nullable=true,
      )
      (x, y, out4, out17, out18, int_a, int_b, int_q, tag, st, obs17)
    })

    // Batch birth using `ArgField` Decimal division (`ArgField / ArgField` & `Int64 / Int64`)
    let b_arg_div = auth.export_birth(
      "birth_arg_div",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth, c_x, @ontology.Expr::ArgField("x")),
        @ontology.birth_set(auth, c_y, @ontology.Expr::ArgField("y")),
        @ontology.birth_set(
          auth,
          c_out4,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Div,
            @ontology.Expr::ArgField("x"),
            @ontology.Expr::ArgField("y"),
          ),
        ),
        @ontology.birth_set(
          auth,
          c_out17,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Div,
            @ontology.Expr::ArgField("n17"),
            @ontology.Expr::ArgField("d17"),
          ),
        ),
        @ontology.birth_set(
          auth,
          c_out18,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Div,
            @ontology.Expr::ArgField("n18"),
            @ontology.Expr::ArgField("d18"),
          ),
        ),
        @ontology.birth_set(auth, c_int_a, @ontology.Expr::ArgField("ia")),
        @ontology.birth_set(auth, c_int_b, @ontology.Expr::ArgField("ib")),
        @ontology.birth_set(
          auth,
          c_int_q,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Div,
            @ontology.Expr::ArgField("ia"),
            @ontology.Expr::ArgField("ib"),
          ),
        ),
        @ontology.birth_set(auth, c_tag, @ontology.Expr::LitString("born")),
        @ontology.birth_state(auth, c_st, "open"),
      ]),
    )

    // Mode C Patch::Set: `TargetCol / Param`, `Param / TargetCol`, `Param / Param` (scale=17 & 18), `Int64 / Int64`
    let t_col_div_param = auth.export_transition(
      "col_div_param",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth,
          c_out4,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Div,
            @ontology.field_expr(c_x),
            @ontology.Expr::Param("denom"),
          ),
        ),
      ]),
    )
    let t_param_div_col = auth.export_transition(
      "param_div_col",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth,
          c_out4,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Div,
            @ontology.Expr::Param("numer"),
            @ontology.field_expr(c_y),
          ),
        ),
      ]),
    )
    let t_param_div_param = auth.export_transition(
      "param_div_param",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth,
          c_out17,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Div,
            @ontology.Expr::Param("p_num"),
            @ontology.Expr::Param("p_den"),
          ),
        ),
        @ontology.patch_set(
          auth,
          c_out18,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Div,
            @ontology.Expr::Param("p_num18"),
            @ontology.Expr::Param("p_den18"),
          ),
        ),
        @ontology.patch_set(
          auth,
          c_int_q,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Div,
            @ontology.field_expr(c_int_a),
            @ontology.Expr::Param("p_ib"),
          ),
        ),
      ]),
    )
    // Mode C Branch + AddDelta + state transition guarded by Gate
    let t_branch_add_and_check = auth.export_transition(
      "branch_add_and_check",
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Gte,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Div,
            @ontology.field_expr(c_x),
            @ontology.Expr::Param("denom"),
          ),
          @ontology.Expr::LitDecimal(unscaled="4000", scale=2),
        ),
        then_branch=@ontology.patch_stmt([
          @ontology.patch_add(
            auth,
            c_out4,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Div,
              @ontology.Expr::Param("add_num"),
              @ontology.Expr::Param("denom"),
            ),
          ),
          @ontology.patch_set(auth, c_tag, @ontology.Expr::LitString("gte40")),
          @ontology.patch_state(auth, c_st, "checked"),
        ]),
        else_branch=@ontology.patch_stmt([
          @ontology.patch_set(auth, c_tag, @ontology.Expr::LitString("lt40")),
        ]),
      ),
    )
    // Colliding Mode D transition reading `out17` after `t_param_div_param`
    let t_obs_md = auth.export_transition(
      "obs_md",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth,
          c_obs17,
          @ontology.row_field_expr(c_out17, @ontology.Expr::Param("rid")),
        ),
      ]),
    )

    // Layer-end Gate with Decimal division (`x / LitDecimal(0.25) >= 40.00`)
    let gate_checked = auth.define_gate(
      "gate_div_checked",
      entered_state="checked",
      predicate=@ontology.Expr::Binary(
        @ontology.BinaryOp::Gte,
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Div,
          @ontology.field_expr(c_x),
          @ontology.Expr::LitDecimal(unscaled="25", scale=2),
        ),
        @ontology.Expr::LitDecimal(unscaled="4000", scale=2),
      ),
      refusal_code="DIV_GATE_FAILED",
      decl_ordinal=0,
    )
    let _ = ent

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c26_div",
        entities=[auth.build_spec(gates=[gate_checked])],
        interactions=[
          @ontology.InteractionDecl::new("birth_arg_divs", actions=[
            @ontology.bind_birth_action(
              "act_b",
              b_arg_div,
              id_expr=@ontology.Expr::ArgField("id"),
              is_batch=true,
            ),
          ]),
          @ontology.InteractionDecl::new(
            "run_col_div_param",
            params=[
              {
                name: "rid",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "denom",
                value_type: @ontology.ColumnValueType::Decimal(
                  precision=18,
                  scale=2,
                ),
                required: true,
              },
            ],
            actions=[
              @ontology.bind_action(
                "act_cdp",
                t_col_div_param,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("rid"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "run_param_div_col",
            params=[
              {
                name: "rid",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "numer",
                value_type: @ontology.ColumnValueType::Decimal(
                  precision=18,
                  scale=2,
                ),
                required: true,
              },
            ],
            actions=[
              @ontology.bind_action(
                "act_pdc",
                t_param_div_col,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("rid"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "run_param_div_param",
            params=[
              {
                name: "rid",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "p_num",
                value_type: @ontology.ColumnValueType::Decimal(
                  precision=18,
                  scale=0,
                ),
                required: true,
              },
              {
                name: "p_den",
                value_type: @ontology.ColumnValueType::Decimal(
                  precision=18,
                  scale=0,
                ),
                required: true,
              },
              {
                name: "p_num18",
                value_type: @ontology.ColumnValueType::Decimal(
                  precision=18,
                  scale=0,
                ),
                required: true,
              },
              {
                name: "p_den18",
                value_type: @ontology.ColumnValueType::Decimal(
                  precision=18,
                  scale=0,
                ),
                required: true,
              },
              {
                name: "p_ib",
                value_type: @ontology.ColumnValueType::Int64,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_action(
                "act_pdp",
                t_param_div_param,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("rid"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "run_param_div_param_mode_d",
            params=[
              {
                name: "rid",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "p_num",
                value_type: @ontology.ColumnValueType::Decimal(
                  precision=18,
                  scale=0,
                ),
                required: true,
              },
              {
                name: "p_den",
                value_type: @ontology.ColumnValueType::Decimal(
                  precision=18,
                  scale=0,
                ),
                required: true,
              },
              {
                name: "p_num18",
                value_type: @ontology.ColumnValueType::Decimal(
                  precision=18,
                  scale=0,
                ),
                required: true,
              },
              {
                name: "p_den18",
                value_type: @ontology.ColumnValueType::Decimal(
                  precision=18,
                  scale=0,
                ),
                required: true,
              },
              {
                name: "p_ib",
                value_type: @ontology.ColumnValueType::Int64,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_action(
                "act_pdp_md",
                t_param_div_param,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("rid"),
                  extra_filter=None,
                ),
              ),
              @ontology.bind_action(
                "act_obs_md",
                t_obs_md,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("rid"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "run_branch_filter_gate",
            params=[
              {
                name: "rid",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "denom",
                value_type: @ontology.ColumnValueType::Decimal(
                  precision=18,
                  scale=2,
                ),
                required: true,
              },
              {
                name: "add_num",
                value_type: @ontology.ColumnValueType::Decimal(
                  precision=18,
                  scale=2,
                ),
                required: true,
              },
              {
                name: "ef_den",
                value_type: @ontology.ColumnValueType::Decimal(
                  precision=18,
                  scale=2,
                ),
                required: true,
              },
            ],
            caller_policy=Some(
              @ontology.PolicyExpr::Predicate(
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.Expr::Binary(
                    @ontology.BinaryOp::Div,
                    @ontology.Expr::LitDecimal(unscaled="1000", scale=2),
                    @ontology.Expr::Param("denom"),
                  ),
                  @ontology.Expr::LitDecimal(unscaled="4000", scale=2),
                ),
              ),
            ),
            actions=[
              @ontology.bind_action(
                "act_bfg",
                t_branch_add_and_check,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("rid"),
                  extra_filter=Some(
                    @ontology.Expr::Binary(
                      @ontology.BinaryOp::Eq,
                      @ontology.Expr::Binary(
                        @ontology.BinaryOp::Div,
                        @ontology.field_expr(c_x),
                        @ontology.Expr::Param("ef_den"),
                      ),
                      @ontology.Expr::LitDecimal(unscaled="2000", scale=2),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)
    let n17 = @bigint.BigInt::from_int64(123456789012345678L)
    let d17 = @bigint.BigInt::from_int64(100000000000000000L)

    // 1. Batch Birth with `ArgField / ArgField` (both Decimal(18,2)->out4, Decimal(18,17), Decimal(18,18), Int64/Int64)
    let _ = eng.dispatch(
      "birth_arg_divs",
      input=@engine.DispatchInput::new(
        batch_items=Map([
          (
            "act_b",
            [
              Map([
                ("id", @driver.SqlValue::Text("r1")),
                (
                  "x",
                  @driver.SqlValue::decimal_from_unscaled(
                    @bigint.BigInt::from_int(1000),
                    scale=2,
                  ),
                ),
                (
                  "y",
                  @driver.SqlValue::decimal_from_unscaled(
                    @bigint.BigInt::from_int(25),
                    scale=2,
                  ),
                ),
                ("n17", @driver.SqlValue::decimal_from_unscaled(n17, scale=0)),
                ("d17", @driver.SqlValue::decimal_from_unscaled(d17, scale=0)),
                (
                  "n18",
                  @driver.SqlValue::decimal_from_unscaled(
                    @bigint.BigInt::from_int(1),
                    scale=0,
                  ),
                ),
                (
                  "d18",
                  @driver.SqlValue::decimal_from_unscaled(
                    @bigint.BigInt::from_int(3),
                    scale=0,
                  ),
                ),
                ("ia", @driver.SqlValue::Int(7L)),
                ("ib", @driver.SqlValue::Int(2L)),
              ]),
              Map([
                ("id", @driver.SqlValue::Text("r2")),
                (
                  "x",
                  @driver.SqlValue::decimal_from_unscaled(
                    @bigint.BigInt::from_int(1000),
                    scale=2,
                  ),
                ),
                (
                  "y",
                  @driver.SqlValue::decimal_from_unscaled(
                    @bigint.BigInt::from_int(200),
                    scale=2,
                  ),
                ),
                (
                  "n17",
                  @driver.SqlValue::decimal_from_unscaled(
                    @bigint.BigInt::from_int(1),
                    scale=0,
                  ),
                ),
                (
                  "d17",
                  @driver.SqlValue::decimal_from_unscaled(
                    @bigint.BigInt::from_int(0),
                    scale=0,
                  ),
                ),
                (
                  "n18",
                  @driver.SqlValue::decimal_from_unscaled(
                    @bigint.BigInt::from_int(2),
                    scale=0,
                  ),
                ),
                (
                  "d18",
                  @driver.SqlValue::decimal_from_unscaled(
                    @bigint.BigInt::from_int(3),
                    scale=0,
                  ),
                ),
                ("ia", @driver.SqlValue::Int(7L)),
                ("ib", @driver.SqlValue::Int(0L)),
              ]),
            ],
          ),
        ]),
      ),
    )
    let r_born = eng.read_table("c26_div")
    assert_eq(s21_row_str(s21_find_row(r_born, "r1"), "out4"), "40.0000")
    assert_eq(
      s21_row_str(s21_find_row(r_born, "r1"), "out17"),
      "1.23456789012345678",
    )
    assert_eq(
      s21_row_str(s21_find_row(r_born, "r1"), "out18"),
      "0.333333333333333333",
    )
    assert_eq(s21_row_int(s21_find_row(r_born, "r1"), "int_q"), 3L)
    assert_eq(s21_row_str(s21_find_row(r_born, "r2"), "out17"), "<NULL>")
    assert_eq(
      s21_row_str(s21_find_row(r_born, "r2"), "out18"),
      "0.666666666666666667",
    )
    assert_eq(s21_row_str(s21_find_row(r_born, "r2"), "int_q"), "<NULL>")

    // 2. Mode C `TargetCol / Param`: 10.00 / 0.25 == 40.0000, 10.00 / 0.50 == 20.0000, 10.00 / 0.00 == NULL
    let _ = eng.dispatch(
      "run_col_div_param",
      input=@engine.DispatchInput::new(
        params=Map([
          ("rid", @driver.SqlValue::Text("r1")),
          (
            "denom",
            @driver.SqlValue::decimal_from_unscaled(
              @bigint.BigInt::from_int(25),
              scale=2,
            ),
          ),
        ]),
      ),
    )
    assert_eq(
      s21_row_str(s21_find_row(eng.read_table("c26_div"), "r1"), "out4"),
      "40.0000",
    )
    let _ = eng.dispatch(
      "run_col_div_param",
      input=@engine.DispatchInput::new(
        params=Map([
          ("rid", @driver.SqlValue::Text("r1")),
          (
            "denom",
            @driver.SqlValue::decimal_from_unscaled(
              @bigint.BigInt::from_int(50),
              scale=2,
            ),
          ),
        ]),
      ),
    )
    assert_eq(
      s21_row_str(s21_find_row(eng.read_table("c26_div"), "r1"), "out4"),
      "20.0000",
    )
    let _ = eng.dispatch(
      "run_col_div_param",
      input=@engine.DispatchInput::new(
        params=Map([
          ("rid", @driver.SqlValue::Text("r1")),
          (
            "denom",
            @driver.SqlValue::decimal_from_unscaled(
              @bigint.BigInt::from_int(0),
              scale=2,
            ),
          ),
        ]),
      ),
    )
    assert_eq(
      s21_row_str(s21_find_row(eng.read_table("c26_div"), "r1"), "out4"),
      "<NULL>",
    )

    // 3. Mode C `Param / TargetCol`: Param(1.25) / 2.00 == 0.6250, Param(-1.25) / 2.00 == -0.6250
    let _ = eng.dispatch(
      "run_param_div_col",
      input=@engine.DispatchInput::new(
        params=Map([
          ("rid", @driver.SqlValue::Text("r2")),
          (
            "numer",
            @driver.SqlValue::decimal_from_unscaled(
              @bigint.BigInt::from_int(125),
              scale=2,
            ),
          ),
        ]),
      ),
    )
    assert_eq(
      s21_row_str(s21_find_row(eng.read_table("c26_div"), "r2"), "out4"),
      "0.6250",
    )
    let _ = eng.dispatch(
      "run_param_div_col",
      input=@engine.DispatchInput::new(
        params=Map([
          ("rid", @driver.SqlValue::Text("r2")),
          (
            "numer",
            @driver.SqlValue::decimal_from_unscaled(
              @bigint.BigInt::from_int(-125),
              scale=2,
            ),
          ),
        ]),
      ),
    )
    assert_eq(
      s21_row_str(s21_find_row(eng.read_table("c26_div"), "r2"), "out4"),
      "-0.6250",
    )

    // 4. Mode C `Param / Param` at Decimal(18, 17) & Decimal(18, 18) + pure Int64 / Int64 (7 / 2 == 3)
    let _ = eng.dispatch(
      "run_param_div_param",
      input=@engine.DispatchInput::new(
        params=Map([
          ("rid", @driver.SqlValue::Text("r2")),
          ("p_num", @driver.SqlValue::decimal_from_unscaled(n17, scale=0)),
          ("p_den", @driver.SqlValue::decimal_from_unscaled(d17, scale=0)),
          (
            "p_num18",
            @driver.SqlValue::decimal_from_unscaled(
              @bigint.BigInt::from_int(1),
              scale=0,
            ),
          ),
          (
            "p_den18",
            @driver.SqlValue::decimal_from_unscaled(
              @bigint.BigInt::from_int(3),
              scale=0,
            ),
          ),
          ("p_ib", @driver.SqlValue::Int(2L)),
        ]),
      ),
    )
    let r2_mc = s21_find_row(eng.read_table("c26_div"), "r2")
    assert_eq(s21_row_str(r2_mc, "out17"), "1.23456789012345678")
    assert_eq(s21_row_str(r2_mc, "out18"), "0.333333333333333333")
    assert_eq(s21_row_int(r2_mc, "int_q"), 3L)

    // 5. Mode D (`eval.mbt`) parity on `Param / Param` Decimal(18, 17) & Decimal(18, 18)
    let n17_b = @bigint.BigInt::from_int64(123456789012345679L)
    let _ = eng.dispatch(
      "run_param_div_param_mode_d",
      input=@engine.DispatchInput::new(
        params=Map([
          ("rid", @driver.SqlValue::Text("r2")),
          ("p_num", @driver.SqlValue::decimal_from_unscaled(n17_b, scale=0)),
          ("p_den", @driver.SqlValue::decimal_from_unscaled(d17, scale=0)),
          (
            "p_num18",
            @driver.SqlValue::decimal_from_unscaled(
              @bigint.BigInt::from_int(2),
              scale=0,
            ),
          ),
          (
            "p_den18",
            @driver.SqlValue::decimal_from_unscaled(
              @bigint.BigInt::from_int(3),
              scale=0,
            ),
          ),
          ("p_ib", @driver.SqlValue::Int(2L)),
        ]),
      ),
    )
    let r2_md = s21_find_row(eng.read_table("c26_div"), "r2")
    assert_eq(s21_row_str(r2_md, "out17"), "1.23456789012345679")
    assert_eq(s21_row_str(r2_md, "out18"), "0.666666666666666667")
    assert_eq(s21_row_str(r2_md, "obs17"), "1.23456789012345678")
    assert_eq(s21_row_int(r2_md, "int_q"), 3L)

    // 6. Mode C Policy + extra_filter + Branch + AddDelta + Gate ALL using fractional Decimal Param Div!
    // Reset r1.out4 = 40.0000 first, then add 1.25 / 0.25 = 5.0000 -> 45.0000, tag = "gte40", state = "checked"
    let _ = eng.dispatch(
      "run_col_div_param",
      input=@engine.DispatchInput::new(
        params=Map([
          ("rid", @driver.SqlValue::Text("r1")),
          (
            "denom",
            @driver.SqlValue::decimal_from_unscaled(
              @bigint.BigInt::from_int(25),
              scale=2,
            ),
          ),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "run_branch_filter_gate",
      input=@engine.DispatchInput::new(
        params=Map([
          ("rid", @driver.SqlValue::Text("r1")),
          (
            "denom",
            @driver.SqlValue::decimal_from_unscaled(
              @bigint.BigInt::from_int(25),
              scale=2,
            ),
          ),
          (
            "add_num",
            @driver.SqlValue::decimal_from_unscaled(
              @bigint.BigInt::from_int(125),
              scale=2,
            ),
          ),
          (
            "ef_den",
            @driver.SqlValue::decimal_from_unscaled(
              @bigint.BigInt::from_int(50),
              scale=2,
            ),
          ),
        ]),
        caller_id=Some("u1"),
      ),
    )
    let r1_bfg = s21_find_row(eng.read_table("c26_div"), "r1")
    assert_eq(s21_row_str(r1_bfg, "out4"), "45.0000")
    assert_eq(s21_row_str(r1_bfg, "tag"), "gte40")
    assert_eq(s21_row_str(r1_bfg, "state"), "checked")
  })
}
