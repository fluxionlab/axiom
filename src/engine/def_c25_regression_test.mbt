///|
/// Regression tests for DEF-C25-01, DEF-C25-02, and DEF-C25-03 on real PostgreSQL 18.7 (`native` + `js`):
///   - `def_c25_01`: `SameRowScalar` `Decimal(18, 17)` division `0-ULP` (PG 18 SQL + `eval.mbt` Mode D
///     parity, pos/neg, div-by-zero NULL) AND `Decimal(p, s)` `SameRowScalar -> GroupAggregate`
///     declared-scale expansion parity (100 rows `1.01 * 1.01 -> 1.02` insert + clear -> zero drift).
///   - `def_c25_02`: Unified standalone pre-statement `"_GroupAnchor_"` UPSERT for multi-column natural-key
///     `Extremum` AND 1-col non-FK (`parent_ref_col == "id"`) `GroupAggregate`/`Extremum` across Mode C,
///     Mode D, late host birth, PG 18 concurrency, `M in {1, 20, 1000}` O(1) SQL, and `EXPLAIN 0 Seq Scan`.
///   - `def_c25_03`: Typed `OrderedLateralLock` on non-`Text` `MatchByColEq` (`Int64`, `Decimal`, `Bool`,
///     including natural-key `Int64` `year` match+rekey) with zero PG `42883`, `M in {1, 20, 1000}` O(1)
///     SQL, and high-cardinality `EXPLAIN 0 Seq Scan`.

///|
enum C25DivEnt {
  Witness
}

///|
enum C25ScaleHost {
  Witness
}

///|
enum C25ScaleItem {
  Witness
}

///|
enum C25ExtNatHost {
  Witness
}

///|
enum C25ExtNatItem {
  Witness
}

///|
enum C25IdNatHost {
  Witness
}

///|
enum C25IdNatItem {
  Witness
}

///|
enum C25TypedHost {
  Witness
}

///|
enum C25TypedItem {
  Witness
}

///|
async test "def_c25_01: SameRowScalar Decimal(18,17) 0-ULP division (PG18 + eval.mbt) and Decimal SameRowScalar->GroupAggregate declared-scale zero drift" {
  @driver.with_isolated_pg_db("def_c25_01", max_connections=4, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let cap = @kernel.Cap::mint()

    // -------------------------------------------------------------------------
    // Part A: SameRowScalar Decimal(18, 17) division (Decimal/Decimal & Decimal/Int64)
    //         in BOTH Mode C AND Mode D (`eval.mbt` parity via colliding fold step)
    // -------------------------------------------------------------------------
    let (auth_d, _ent_d, (d_num, d_den, d_iden, d_q17, d_iq17, d_obs)) = @ontology.define_entity(
      C25DivEnt::Witness,
      "c25_div",
      fn(m) {
        let num = m.registered_decimal("num", precision=18, scale=0)
        let den = m.registered_decimal("den", precision=18, scale=0)
        let iden = m.registered_int("iden")
        let q17 = m.derived_decimal(
          "q17",
          precision=18,
          scale=17,
          nullable=true,
        )
        let iq17 = m.derived_decimal(
          "iq17",
          precision=18,
          scale=17,
          nullable=true,
        )
        let obs = m.registered_decimal(
          "obs_q17",
          precision=18,
          scale=17,
          nullable=true,
        )
        (num, den, iden, q17, iq17, obs)
      },
    )
    let d_spec = auth_d.build_spec(derived=[
      auth_d.define_derived(
        d_q17,
        @ontology.DerivedDef::SameRowScalar(
          expr=@ontology.Expr::Binary(
            @ontology.BinaryOp::Div,
            @ontology.field_expr(d_num),
            @ontology.field_expr(d_den),
          ),
        ),
      ),
      auth_d.define_derived(
        d_iq17,
        @ontology.DerivedDef::SameRowScalar(
          expr=@ontology.Expr::Binary(
            @ontology.BinaryOp::Div,
            @ontology.field_expr(d_num),
            @ontology.field_expr(d_iden),
          ),
        ),
      ),
    ])
    let b_div = auth_d.export_birth(
      "birth_div",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_d, d_num, @ontology.Expr::ArgField("num")),
        @ontology.birth_set(auth_d, d_den, @ontology.Expr::ArgField("den")),
        @ontology.birth_set(auth_d, d_iden, @ontology.Expr::ArgField("iden")),
      ]),
    )
    // Colliding Mode D update that reads `d_q17` from `r_pos` via `row_field_expr` -> forces `eval.mbt`!
    let t_obs_mode_d = auth_d.export_transition(
      "obs_mode_d",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth_d,
          d_obs,
          @ontology.row_field_expr(d_q17, @ontology.Expr::Param("src_id")),
        ),
      ]),
    )
    let t_upd_num = auth_d.export_transition(
      "upd_num",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_d, d_num, @ontology.Expr::Param("new_num")),
      ]),
    )
    let div_plan = @plan.compile_modules([
      @ontology.SchemaModule::new("m_c25_div", entities=[d_spec], interactions=[
        @ontology.InteractionDecl::new("add_divs", actions=[
          @ontology.bind_birth_action(
            "act_bdiv",
            b_div,
            id_expr=@ontology.Expr::ArgField("id"),
            is_batch=true,
          ),
        ]),
        @ontology.InteractionDecl::new(
          "upd_and_observe",
          params=[
            {
              name: "src_id",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
            {
              name: "new_num",
              value_type: @ontology.ColumnValueType::Decimal(
                precision=18,
                scale=0,
              ),
              required: true,
            },
          ],
          actions=[
            @ontology.bind_action(
              "act_u1",
              t_upd_num,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("src_id"),
                extra_filter=None,
              ),
            ),
            @ontology.bind_action(
              "act_u2",
              t_obs_mode_d,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("src_id"),
                extra_filter=None,
              ),
            ),
          ],
        ),
      ]),
    ])
    let div_eng = @engine.Engine::open(pg, div_plan)
    let n17 = @bigint.BigInt::from_int64(123456789012345678L)
    let d17 = @bigint.BigInt::from_int64(100000000000000000L)
    let _ = div_eng.dispatch(
      "add_divs",
      input=@engine.DispatchInput::new(
        batch_items=Map([
          (
            "act_bdiv",
            [
              Map([
                ("id", @driver.SqlValue::Text("r_pos")),
                ("num", @driver.SqlValue::decimal_from_unscaled(n17, scale=0)),
                ("den", @driver.SqlValue::decimal_from_unscaled(d17, scale=0)),
                ("iden", @driver.SqlValue::Int(100000000000000000L)),
              ]),
              Map([
                ("id", @driver.SqlValue::Text("r_neg_num")),
                ("num", @driver.SqlValue::decimal_from_unscaled(-n17, scale=0)),
                ("den", @driver.SqlValue::decimal_from_unscaled(d17, scale=0)),
                ("iden", @driver.SqlValue::Int(100000000000000000L)),
              ]),
              Map([
                ("id", @driver.SqlValue::Text("r_neg_den")),
                ("num", @driver.SqlValue::decimal_from_unscaled(n17, scale=0)),
                ("den", @driver.SqlValue::decimal_from_unscaled(-d17, scale=0)),
                ("iden", @driver.SqlValue::Int(-100000000000000000L)),
              ]),
              Map([
                ("id", @driver.SqlValue::Text("r_one_third")),
                (
                  "num",
                  @driver.SqlValue::decimal_from_unscaled(
                    @bigint.BigInt::from_int(1),
                    scale=0,
                  ),
                ),
                (
                  "den",
                  @driver.SqlValue::decimal_from_unscaled(
                    @bigint.BigInt::from_int(3),
                    scale=0,
                  ),
                ),
                ("iden", @driver.SqlValue::Int(3L)),
              ]),
              Map([
                ("id", @driver.SqlValue::Text("r_two_third")),
                (
                  "num",
                  @driver.SqlValue::decimal_from_unscaled(
                    @bigint.BigInt::from_int(2),
                    scale=0,
                  ),
                ),
                (
                  "den",
                  @driver.SqlValue::decimal_from_unscaled(
                    @bigint.BigInt::from_int(3),
                    scale=0,
                  ),
                ),
                ("iden", @driver.SqlValue::Int(3L)),
              ]),
              Map([
                ("id", @driver.SqlValue::Text("r_neg_third")),
                (
                  "num",
                  @driver.SqlValue::decimal_from_unscaled(
                    @bigint.BigInt::from_int(-1),
                    scale=0,
                  ),
                ),
                (
                  "den",
                  @driver.SqlValue::decimal_from_unscaled(
                    @bigint.BigInt::from_int(3),
                    scale=0,
                  ),
                ),
                ("iden", @driver.SqlValue::Int(3L)),
              ]),
              Map([
                ("id", @driver.SqlValue::Text("r_div_zero")),
                (
                  "num",
                  @driver.SqlValue::decimal_from_unscaled(
                    @bigint.BigInt::from_int(5),
                    scale=0,
                  ),
                ),
                (
                  "den",
                  @driver.SqlValue::decimal_from_unscaled(
                    @bigint.BigInt::from_int(0),
                    scale=0,
                  ),
                ),
                ("iden", @driver.SqlValue::Int(0L)),
              ]),
            ],
          ),
        ]),
      ),
    )
    let drows = div_eng.read_table("c25_div")
    assert_eq(
      s21_row_str(s21_find_row(drows, "r_pos"), "q17"),
      "1.23456789012345678",
    )
    assert_eq(
      s21_row_str(s21_find_row(drows, "r_pos"), "iq17"),
      "1.23456789012345678",
    )
    assert_eq(
      s21_row_str(s21_find_row(drows, "r_neg_num"), "q17"),
      "-1.23456789012345678",
    )
    assert_eq(
      s21_row_str(s21_find_row(drows, "r_neg_den"), "q17"),
      "-1.23456789012345678",
    )
    assert_eq(
      s21_row_str(s21_find_row(drows, "r_neg_den"), "iq17"),
      "-1.23456789012345678",
    )
    assert_eq(
      s21_row_str(s21_find_row(drows, "r_one_third"), "q17"),
      "0.33333333333333333",
    )
    assert_eq(
      s21_row_str(s21_find_row(drows, "r_one_third"), "iq17"),
      "0.33333333333333333",
    )
    assert_eq(
      s21_row_str(s21_find_row(drows, "r_two_third"), "q17"),
      "0.66666666666666667",
    )
    assert_eq(
      s21_row_str(s21_find_row(drows, "r_neg_third"), "q17"),
      "-0.33333333333333333",
    )
    assert_eq(s21_row_str(s21_find_row(drows, "r_div_zero"), "q17"), "<NULL>")
    assert_eq(s21_row_str(s21_find_row(drows, "r_div_zero"), "iq17"), "<NULL>")

    // Mode D `eval.mbt` parity check: update `r_pos.num` and read `r_pos.q17` inside colliding fold!
    let n17_b = @bigint.BigInt::from_int64(123456789012345679L)
    let _ = div_eng.dispatch(
      "upd_and_observe",
      input=@engine.DispatchInput::new(
        params=Map([
          ("src_id", @driver.SqlValue::Text("r_pos")),
          ("new_num", @driver.SqlValue::decimal_from_unscaled(n17_b, scale=0)),
        ]),
      ),
    )
    let r_pos_md = s21_find_row(div_eng.read_table("c25_div"), "r_pos")
    assert_eq(s21_row_str(r_pos_md, "q17"), "1.23456789012345679")
    assert_eq(s21_row_str(r_pos_md, "obs_q17"), "1.23456789012345678")

    // -------------------------------------------------------------------------
    // Part B: Decimal(18, 2) SameRowScalar (`1.01 * 1.01 -> 1.02`) -> GroupAggregate(Sum + Average)
    //         Batch insert 100 rows then zero all 100 rows -> 102.00 then 0.00 (ZERO drift!)
    // -------------------------------------------------------------------------
    s21_reset_public_schema(pg)
    let (auth_sh, ent_sh, (_sh_name, sh_sum, sh_avg)) = @ontology.define_entity(
      C25ScaleHost::Witness,
      "c25_sh",
      fn(m) {
        (
          m.fact_string("name"),
          m.derived_decimal("sum_sub", precision=18, scale=2),
          m.derived_decimal("avg_sub", precision=18, scale=2, nullable=true),
        )
      },
    )
    let (auth_si, _ent_si, (si_hid, si_p, si_r, si_sub)) = @ontology.define_entity(
      C25ScaleItem::Witness,
      "c25_si",
      fn(m) {
        (
          m.fact_ref(ent_sh, "host_id"),
          m.registered_decimal("price", precision=18, scale=2),
          m.registered_decimal("rate", precision=18, scale=2),
          m.derived_decimal("sub", precision=18, scale=2),
        )
      },
    )
    let sh_fk = ReadOnlyArray::from_array([@ontology.FkPair::new("host_id")])
    let sh_spec = auth_sh.build_spec(derived=[
      auth_sh.define_derived(
        sh_sum,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="c25_si",
          group_by_fks=sh_fk,
          agg=@ontology.AggOp::Sum(@ontology.field_expr(si_sub)),
          filter=None,
        ),
      ),
      auth_sh.define_derived(
        sh_avg,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="c25_si",
          group_by_fks=sh_fk,
          agg=@ontology.AggOp::Average(
            expr=@ontology.field_expr(si_sub),
            rounding=@ontology.RoundingMode::HalfUp,
            out_precision=18,
            out_scale=2,
          ),
          filter=None,
        ),
      ),
    ])
    let si_spec = auth_si.build_spec(derived=[
      auth_si.define_derived(
        si_sub,
        @ontology.DerivedDef::SameRowScalar(
          expr=@ontology.Expr::Binary(
            @ontology.BinaryOp::Mul,
            @ontology.field_expr(si_p),
            @ontology.field_expr(si_r),
          ),
        ),
      ),
    ])
    let b_si = auth_si.export_birth(
      "birth_si",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_si, si_hid, @ontology.Expr::ArgField("hid")),
        @ontology.birth_set(auth_si, si_p, @ontology.Expr::ArgField("p")),
        @ontology.birth_set(auth_si, si_r, @ontology.Expr::ArgField("r")),
      ]),
    )
    let t_zero_si = auth_si.export_transition(
      "zero_si",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth_si,
          si_p,
          @ontology.Expr::LitDecimal(unscaled="0", scale=2),
        ),
      ]),
    )
    let sc_plan = @plan.compile_modules([
      @ontology.SchemaModule::new("m_c25_scale", entities=[sh_spec, si_spec], interactions=[
        @ontology.InteractionDecl::new("add_sis", actions=[
          @ontology.bind_birth_action(
            "act_bsi",
            b_si,
            id_expr=@ontology.Expr::ArgField("id"),
            is_batch=true,
          ),
        ]),
        @ontology.InteractionDecl::new(
          "zero_one_si",
          params=[
            {
              name: "sid",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
          ],
          actions=[
            @ontology.bind_action(
              "act_zsi",
              t_zero_si,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("sid"),
                extra_filter=None,
              ),
            ),
          ],
        ),
      ]),
    ])
    let sc_eng = @engine.Engine::open(pg, sc_plan)
    sc_eng.seed_rows(cap, "c25_sh", [
      [
        ("id", @driver.SqlValue::Text("sh1")),
        ("name", @driver.SqlValue::Text("Host1")),
      ],
    ])
    let items : Array[Map[String, @driver.SqlValue]] = []
    for i = 0; i < 100; i = i + 1 {
      items.push(
        Map([
          ("id", @driver.SqlValue::Text("si_\{i}")),
          ("hid", @driver.SqlValue::Text("sh1")),
          (
            "p",
            @driver.SqlValue::decimal_from_unscaled(
              @bigint.BigInt::from_int(101),
              scale=2,
            ),
          ),
          (
            "r",
            @driver.SqlValue::decimal_from_unscaled(
              @bigint.BigInt::from_int(101),
              scale=2,
            ),
          ),
        ]),
      )
    }
    let _ = sc_eng.dispatch(
      "add_sis",
      input=@engine.DispatchInput::new(batch_items=Map([("act_bsi", items)])),
    )
    let r_sh1 = s21_find_row(sc_eng.read_table("c25_sh"), "sh1")
    // Stored sub per row is 1.02 (1.01*1.01 rounded to NUMERIC(18,2)); 100 * 1.02 == 102.00 (NOT 102.01!)
    assert_eq(s21_row_str(r_sh1, "sum_sub"), "102.00")
    assert_eq(s21_row_str(r_sh1, "_acc_sum_sum_sub"), "102.00")
    assert_eq(s21_row_str(r_sh1, "avg_sub"), "1.02")

    // Zero out all 100 rows individually -> host sum & _acc_sum MUST return to exact 0.00!
    for i = 0; i < 100; i = i + 1 {
      let _ = sc_eng.dispatch(
        "zero_one_si",
        input=@engine.DispatchInput::new(
          params=Map([("sid", @driver.SqlValue::Text("si_\{i}"))]),
        ),
      )
    }
    let r_sh1_z = s21_find_row(sc_eng.read_table("c25_sh"), "sh1")
    assert_eq(s21_row_str(r_sh1_z, "sum_sub"), "0.00")
    assert_eq(s21_row_str(r_sh1_z, "_acc_sum_sum_sub"), "0.00")
    assert_eq(s21_row_str(r_sh1_z, "avg_sub"), "0.00")
  })
}

///|
async test "def_c25_02: natural-key Extremum (multi-col & 1-col non-FK id) unified pre-statement _GroupAnchor_ in Mode C/D, concurrency, O(1) SQL & 0 Seq Scan" {
  @driver.with_isolated_pg_db("def_c25_02", max_connections=4, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let cap = @kernel.Cap::mint()

    // -------------------------------------------------------------------------
    // Part A: Multi-column natural-key `Extremum` (Latest + Earliest) ONLY (no GroupAggregate!)
    // -------------------------------------------------------------------------
    let (auth_h, _ent_h, (h_t, h_y, h_lat, h_ear)) = @ontology.define_entity(
      C25ExtNatHost::Witness,
      "c25_ext_nh",
      fn(m) {
        (
          m.fact_string("tenant_id"),
          m.fact_int("year"),
          m.derived_int("latest_val", nullable=true),
          m.derived_int("earliest_val", nullable=true),
        )
      },
    )
    let (auth_i, _ent_i, (i_t, i_y, i_batch, i_ts, i_val)) = @ontology.define_entity(
      C25ExtNatItem::Witness,
      "c25_ext_ni",
      fn(m) {
        (
          m.registered_string("tenant_id"),
          m.registered_int("year"),
          m.fact_string("batch_tag"),
          m.registered_int("ts"),
          m.registered_int("val"),
        )
      },
    )
    let fks = ReadOnlyArray::from_array([
      @ontology.FkPair::new("tenant_id", parent_ref_col="tenant_id"),
      @ontology.FkPair::new("year", parent_ref_col="year"),
    ])
    let h_spec = auth_h.build_spec(
      uniques=[
        @ontology.UniqueConstraint::UniqueCols(
          name="uq_c25_enh_ty",
          cols=ReadOnlyArray::from_array(["tenant_id", "year"]),
        ),
      ],
      derived=[
        auth_h.define_derived(
          h_lat,
          @ontology.DerivedDef::Extremum(
            source_entity="c25_ext_ni",
            group_by_fks=fks,
            kind=@ontology.ExtremumKind::Latest,
            order_col="ts",
            value_col="val",
            filter=None,
          ),
        ),
        auth_h.define_derived(
          h_ear,
          @ontology.DerivedDef::Extremum(
            source_entity="c25_ext_ni",
            group_by_fks=fks,
            kind=@ontology.ExtremumKind::Earliest,
            order_col="ts",
            value_col="val",
            filter=None,
          ),
        ),
      ],
    )
    let _ = i_batch
    let b_h = auth_h.export_birth(
      "birth_enh",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_h, h_t, @ontology.Expr::Param("t")),
        @ontology.birth_set(auth_h, h_y, @ontology.Expr::Param("y")),
      ]),
    )
    let b_i = auth_i.export_birth(
      "birth_eni",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_i, i_t, @ontology.Expr::ArgField("t")),
        @ontology.birth_set(auth_i, i_y, @ontology.Expr::ArgField("y")),
        @ontology.birth_set(auth_i, i_batch, @ontology.Expr::ArgField("b")),
        @ontology.birth_set(auth_i, i_ts, @ontology.Expr::ArgField("ts")),
        @ontology.birth_set(auth_i, i_val, @ontology.Expr::ArgField("val")),
      ]),
    )
    let t_rekey = auth_i.export_transition(
      "rekey_eni",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_i, i_t, @ontology.Expr::Param("nt")),
        @ontology.patch_set(auth_i, i_y, @ontology.Expr::Param("ny")),
      ]),
    )
    let ext_plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c25_ext_nk",
        entities=[h_spec, auth_i.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "create_enh",
            params=[
              {
                name: "hid",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "t",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "y",
                value_type: @ontology.ColumnValueType::Int64,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "act_bh",
                b_h,
                id_expr=@ontology.Expr::Param("hid"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "add_eni",
            actions=[
              @ontology.bind_birth_action(
                "act_bi",
                b_i,
                id_expr=@ontology.Expr::ArgField("id"),
                is_batch=true,
              ),
            ],
            outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="c25_ext_nh"),
          ),
          @ontology.InteractionDecl::new(
            "rekey_eni",
            params=[
              {
                name: "b",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "nt",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "ny",
                value_type: @ontology.ColumnValueType::Int64,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_action(
                "act_rk",
                t_rekey,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="batch_tag",
                  scalar=@ontology.ScalarRef::ParamScalar("b"),
                  extra_filter=None,
                ),
              ),
            ],
            outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="c25_ext_nh"),
          ),
        ],
      ),
    ])

    // Verify `compile_plan` emits `GroupAnchorUpsert` for Extremum-only natural-key plan!
    let bundle = @sql_compiler.compile_plan(ext_plan)
    let mut bundle_has_anchor = false
    for op in bundle.ivm_ops {
      match op {
        @sql_compiler.SqlPlanOp::GroupAnchorUpsert(..) =>
          bundle_has_anchor = true
        _ => ()
      }
    }
    assert_true(bundle_has_anchor)

    let cap_drv : SqlCaptureDriver = { inner: pg, captured: [], }
    let cap_dyn : &@driver.DatabaseDriver = cap_drv
    let cnt = @driver.CountingDriver::new(cap_dyn)
    let cnt_dyn : &@driver.DatabaseDriver = cnt
    let eng = @engine.Engine::open(cnt_dyn, ext_plan)

    // 1. Child birth BEFORE host birth -> must emit `_GroupAnchor_` first!
    cnt.reset()
    let _ = eng.dispatch(
      "add_eni",
      input=@engine.DispatchInput::new(
        batch_items=Map([
          (
            "act_bi",
            [
              Map([
                ("id", @driver.SqlValue::Text("ni_late_1")),
                ("t", @driver.SqlValue::Text("t_late")),
                ("y", @driver.SqlValue::Int(2026L)),
                ("b", @driver.SqlValue::Text("bl")),
                ("ts", @driver.SqlValue::Int(10L)),
                ("val", @driver.SqlValue::Int(100L)),
              ]),
              Map([
                ("id", @driver.SqlValue::Text("ni_late_2")),
                ("t", @driver.SqlValue::Text("t_late")),
                ("y", @driver.SqlValue::Int(2026L)),
                ("b", @driver.SqlValue::Text("bl")),
                ("ts", @driver.SqlValue::Int(30L)),
                ("val", @driver.SqlValue::Int(300L)),
              ]),
            ],
          ),
        ]),
      ),
    )
    assert_true(
      cnt.snapshot().normalized_sql_templates[0].contains("\"_GroupAnchor_\""),
    )

    // 2. Late host birth -> must emit `_GroupAnchor_` first AND backfill latest=300, earliest=100!
    cnt.reset()
    let _ = eng.dispatch(
      "create_enh",
      input=@engine.DispatchInput::new(
        params=Map([
          ("hid", @driver.SqlValue::Text("h_late")),
          ("t", @driver.SqlValue::Text("t_late")),
          ("y", @driver.SqlValue::Int(2026L)),
        ]),
      ),
    )
    assert_true(
      cnt.snapshot().normalized_sql_templates[0].contains("\"_GroupAnchor_\""),
    )
    let r_hl = s21_find_row(eng.read_table("c25_ext_nh"), "h_late")
    assert_eq(s21_row_int(r_hl, "latest_val"), 300L)
    assert_eq(s21_row_int(r_hl, "earliest_val"), 100L)

    // 3. Rekey to second host -> must emit `_GroupAnchor_` first & refresh both hosts!
    let _ = eng.dispatch(
      "create_enh",
      input=@engine.DispatchInput::new(
        params=Map([
          ("hid", @driver.SqlValue::Text("h_dst")),
          ("t", @driver.SqlValue::Text("t_dst")),
          ("y", @driver.SqlValue::Int(2027L)),
        ]),
      ),
    )
    cnt.reset()
    let _ = eng.dispatch(
      "rekey_eni",
      input=@engine.DispatchInput::new(
        params=Map([
          ("b", @driver.SqlValue::Text("bl")),
          ("nt", @driver.SqlValue::Text("t_dst")),
          ("ny", @driver.SqlValue::Int(2027L)),
        ]),
      ),
    )
    assert_true(
      cnt.snapshot().normalized_sql_templates[0].contains("\"_GroupAnchor_\""),
    )
    let nh_after_rk = eng.read_table("c25_ext_nh")
    assert_eq(
      s21_row_str(s21_find_row(nh_after_rk, "h_late"), "latest_val"),
      "<NULL>",
    )
    assert_eq(
      s21_row_int(s21_find_row(nh_after_rk, "h_dst"), "latest_val"),
      300L,
    )
    assert_eq(
      s21_row_int(s21_find_row(nh_after_rk, "h_dst"), "earliest_val"),
      100L,
    )

    // 4. Real PG 18 concurrent late host birth vs detail inserts on natural-key Extremum!
    let eng_conc = @engine.Engine::new(pg, ext_plan, max_retries=16)
    @async.with_task_group(fn(group) {
      group.spawn_bg(async fn() {
        let _ = eng_conc.dispatch(
          "create_enh",
          input=@engine.DispatchInput::new(
            params=Map([
              ("hid", @driver.SqlValue::Text("h_race")),
              ("t", @driver.SqlValue::Text("t_race")),
              ("y", @driver.SqlValue::Int(2028L)),
            ]),
          ),
        )
      })
      for w = 0; w < 3; w = w + 1 {
        let wi = w
        group.spawn_bg(async fn() {
          let _ = eng_conc.dispatch(
            "add_eni",
            input=@engine.DispatchInput::new(
              batch_items=Map([
                (
                  "act_bi",
                  [
                    Map([
                      ("id", @driver.SqlValue::Text("rc_\{wi}")),
                      ("t", @driver.SqlValue::Text("t_race")),
                      ("y", @driver.SqlValue::Int(2028L)),
                      ("b", @driver.SqlValue::Text("b_rc")),
                      ("ts", @driver.SqlValue::Int((100 + wi * 10).to_int64())),
                      ("val", @driver.SqlValue::Int((500 + wi).to_int64())),
                    ]),
                  ],
                ),
              ]),
            ),
          )
        })
      }
    })
    let r_hr = s21_find_row(eng_conc.read_table("c25_ext_nh"), "h_race")
    assert_eq(s21_row_int(r_hr, "latest_val"), 502L)
    assert_eq(s21_row_int(r_hr, "earliest_val"), 500L)

    // 5. High-cardinality O(1) SQL across M in {1, 20, 1000} & EXPLAIN 0 Seq Scan
    let bg_h : Array[Array[(String, @driver.SqlValue)]] = []
    for i = 0; i < 2000; i = i + 1 {
      bg_h.push([
        ("id", @driver.SqlValue::Text("bgh_\{i}")),
        ("tenant_id", @driver.SqlValue::Text("bgt_\{i}")),
        ("year", @driver.SqlValue::Int(2020L)),
      ])
    }
    eng.seed_rows(cap, "c25_ext_nh", bg_h)
    let bg_i : Array[Array[(String, @driver.SqlValue)]] = []
    for i = 0; i < 5000; i = i + 1 {
      bg_i.push([
        ("id", @driver.SqlValue::Text("bgi_\{i}")),
        ("tenant_id", @driver.SqlValue::Text("bgt_\{i % 2000}")),
        ("year", @driver.SqlValue::Int(2020L)),
        ("batch_tag", @driver.SqlValue::Text("bgb_\{i % 500}")),
        ("ts", @driver.SqlValue::Int(i.to_int64())),
        ("val", @driver.SqlValue::Int(i.to_int64())),
      ])
    }
    eng.seed_rows(cap, "c25_ext_ni", bg_i)
    let _ = pg.execute("ANALYZE", [])
    let mut ref_snap : @driver.SqlCountSnapshot? = None
    for m_size in [1, 20, 1000] {
      let batch : Array[Map[String, @driver.SqlValue]] = []
      for j = 0; j < m_size; j = j + 1 {
        batch.push(
          Map([
            ("id", @driver.SqlValue::Text("em_\{m_size}_\{j}")),
            ("t", @driver.SqlValue::Text("bgt_\{j % 5}")),
            ("y", @driver.SqlValue::Int(2020L)),
            ("b", @driver.SqlValue::Text("eb_\{m_size}")),
            ("ts", @driver.SqlValue::Int((10000 + j).to_int64())),
            ("val", @driver.SqlValue::Int((90000 + j).to_int64())),
          ]),
        )
      }
      cap_drv.captured.clear()
      cnt.reset()
      let _ = eng.dispatch(
        "add_eni",
        input=@engine.DispatchInput::new(batch_items=Map([("act_bi", batch)])),
      )
      let sn = cnt.snapshot()
      assert_eq(sn.tx_attempts, 1)
      assert_true(sn.normalized_sql_templates[0].contains("\"_GroupAnchor_\""))
      match ref_snap {
        None => ref_snap = Some(sn)
        Some(prev) => {
          assert_eq(sn.sql_count, prev.sql_count)
          assert_eq(sn.total_bound_params, prev.total_bound_params)
          assert_eq(sn.normalized_sql_templates, prev.normalized_sql_templates)
        }
      }
      if m_size == 20 {
        for k = 0; k < cap_drv.captured.length(); k = k + 1 {
          let (ssql, sparams) = cap_drv.captured[k]
          if !ssql.has_prefix("SET ") && !ssql.has_prefix("LOCK TABLE ") {
            s21_assert_no_seq_scan(pg, "c25_ext_nk_\{k}", ssql, sparams)
          }
        }
      }
    }

    // -------------------------------------------------------------------------
    // Part B: 1-column NON-FK natural key (`parent_ref_col == "id"`, NO physical FK!)
    //         for BOTH `GroupAggregate` AND `Extremum` (Mode C + Mode D)
    // -------------------------------------------------------------------------
    s21_reset_public_schema(pg)
    let (auth_ih, _ent_ih, (_ih_lbl, ih_cnt, ih_lat)) = @ontology.define_entity(
      C25IdNatHost::Witness,
      "c25_id_nh",
      fn(m) {
        (
          m.fact_string("label"),
          m.derived_int("cnt"),
          m.derived_int("lat", nullable=true),
        )
      },
    )
    let (auth_ii, _ent_ii, (ii_hid, ii_ts, ii_val, ii_obs)) = @ontology.define_entity(
      C25IdNatItem::Witness,
      "c25_id_ni",
      fn(m) {
        // Deliberately `registered_string` (NO physical FK constraint!) targeting `c25_id_nh.id`
        (
          m.registered_string("host_key"),
          m.registered_int("ts"),
          m.registered_int("val"),
          m.registered_int("obs_cnt", nullable=true),
        )
      },
    )
    let id_nk = ReadOnlyArray::from_array([
      @ontology.FkPair::new("host_key", parent_ref_col="id"),
    ])
    let ih_spec = auth_ih.build_spec(derived=[
      auth_ih.define_derived(
        ih_cnt,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="c25_id_ni",
          group_by_fks=id_nk,
          agg=@ontology.AggOp::Count,
          filter=None,
        ),
      ),
      auth_ih.define_derived(
        ih_lat,
        @ontology.DerivedDef::Extremum(
          source_entity="c25_id_ni",
          group_by_fks=id_nk,
          kind=@ontology.ExtremumKind::Latest,
          order_col="ts",
          value_col="val",
          filter=None,
        ),
      ),
    ])
    let b_ih = auth_ih.export_birth(
      "birth_ih",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_ih, _ih_lbl, @ontology.Expr::Param("lbl")),
      ]),
    )
    let b_ii_mc = auth_ii.export_birth(
      "birth_ii_mc",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_ii, ii_hid, @ontology.Expr::ArgField("hk")),
        @ontology.birth_set(auth_ii, ii_ts, @ontology.Expr::ArgField("ts")),
        @ontology.birth_set(auth_ii, ii_val, @ontology.Expr::ArgField("val")),
      ]),
    )
    // Mode D colliding batch reading `ih_cnt`
    let b_ii_md = auth_ii.export_birth(
      "birth_ii_md",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_ii, ii_hid, @ontology.Expr::Param("hk")),
        @ontology.birth_set(auth_ii, ii_ts, @ontology.Expr::ArgField("ts")),
        @ontology.birth_set(auth_ii, ii_val, @ontology.Expr::ArgField("val")),
        @ontology.birth_set(
          auth_ii,
          ii_obs,
          @ontology.row_field_expr(ih_cnt, @ontology.Expr::Param("hk")),
        ),
      ]),
    )
    let id_nk_plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c25_id_nk",
        entities=[ih_spec, auth_ii.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "create_ih",
            params=[
              {
                name: "hid",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "lbl",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "act_bih",
                b_ih,
                id_expr=@ontology.Expr::Param("hid"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new("add_ii_mc", actions=[
            @ontology.bind_birth_action(
              "act_bii_mc",
              b_ii_mc,
              id_expr=@ontology.Expr::ArgField("id"),
              is_batch=true,
            ),
          ]),
          @ontology.InteractionDecl::new(
            "add_ii_md",
            params=[
              {
                name: "hk",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "act_bii_md",
                b_ii_md,
                id_expr=@ontology.Expr::ArgField("id"),
                order=Some(
                  @ontology.OrderSpec::ArgOrder(
                    expr=@ontology.Expr::ArgField("ord"),
                  ),
                ),
                is_batch=true,
              ),
            ],
          ),
        ],
      ),
    ])
    let id_cnt = @driver.CountingDriver::new(pg)
    let id_cnt_dyn : &@driver.DatabaseDriver = id_cnt
    let id_eng = @engine.Engine::open(id_cnt_dyn, id_nk_plan)

    // Mode C child birth before host birth -> `_GroupAnchor_`!
    id_cnt.reset()
    let _ = id_eng.dispatch(
      "add_ii_mc",
      input=@engine.DispatchInput::new(
        batch_items=Map([
          (
            "act_bii_mc",
            [
              Map([
                ("id", @driver.SqlValue::Text("ii1")),
                ("hk", @driver.SqlValue::Text("ih_1")),
                ("ts", @driver.SqlValue::Int(10L)),
                ("val", @driver.SqlValue::Int(42L)),
              ]),
            ],
          ),
        ]),
      ),
    )
    assert_true(
      id_cnt.snapshot().normalized_sql_templates[0].contains(
        "\"_GroupAnchor_\"",
      ),
    )

    // Mode C late host birth (`parent_ref_col == "id"`) -> `_GroupAnchor_` + exact backfill!
    id_cnt.reset()
    let _ = id_eng.dispatch(
      "create_ih",
      input=@engine.DispatchInput::new(
        params=Map([
          ("hid", @driver.SqlValue::Text("ih_1")),
          ("lbl", @driver.SqlValue::Text("Host1")),
        ]),
      ),
    )
    assert_true(
      id_cnt.snapshot().normalized_sql_templates[0].contains(
        "\"_GroupAnchor_\"",
      ),
    )
    let r_ih1 = s21_find_row(id_eng.read_table("c25_id_nh"), "ih_1")
    assert_eq(s21_row_int(r_ih1, "cnt"), 1L)
    assert_eq(s21_row_int(r_ih1, "lat"), 42L)

    // Mode D colliding batch -> `_GroupAnchor_` executed BEFORE s0 snapshot!
    id_cnt.reset()
    let _ = id_eng.dispatch(
      "add_ii_md",
      input=@engine.DispatchInput::new(
        params=Map([("hk", @driver.SqlValue::Text("ih_1"))]),
        batch_items=Map([
          (
            "act_bii_md",
            [
              Map([
                ("id", @driver.SqlValue::Text("ii2")),
                ("ord", @driver.SqlValue::Int(1L)),
                ("ts", @driver.SqlValue::Int(20L)),
                ("val", @driver.SqlValue::Int(99L)),
              ]),
            ],
          ),
        ]),
      ),
    )
    let mut md_anchored = false
    for tmpl in id_cnt.snapshot().normalized_sql_templates {
      if tmpl.contains("\"_GroupAnchor_\"") {
        md_anchored = true
        break
      }
    }
    assert_true(md_anchored)
    let r_ih1_md = s21_find_row(id_eng.read_table("c25_id_nh"), "ih_1")
    assert_eq(s21_row_int(r_ih1_md, "cnt"), 2L)
    assert_eq(s21_row_int(r_ih1_md, "lat"), 99L)
  })
}

///|
async test "def_c25_03: typed OrderedLateralLock on non-Text MatchByColEq (Int64 year, Decimal price, Bool flag) with zero 42883, O(1) SQL & 0 Seq Scan" {
  @driver.with_isolated_pg_db("def_c25_03", max_connections=4, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let cap = @kernel.Cap::mint()

    let (auth_h, _ent_h, (h_t, h_y, h_cnt, h_sum)) = @ontology.define_entity(
      C25TypedHost::Witness,
      "c25_th",
      fn(m) {
        (
          m.fact_string("tenant_id"),
          m.fact_int("year"),
          m.derived_int("cnt"),
          m.derived_int("total"),
        )
      },
    )
    let (auth_i, _ent_i, (i_t, i_y, i_price, i_flag, i_amt)) = @ontology.define_entity(
      C25TypedItem::Witness,
      "c25_ti",
      fn(m) {
        (
          m.registered_string("tenant_id"),
          m.registered_int("year"),
          m.registered_decimal("price", precision=18, scale=2),
          m.registered_bool("flag"),
          m.registered_int("amt"),
        )
      },
    )
    let fks = ReadOnlyArray::from_array([
      @ontology.FkPair::new("tenant_id", parent_ref_col="tenant_id"),
      @ontology.FkPair::new("year", parent_ref_col="year"),
    ])
    let h_spec = auth_h.build_spec(
      uniques=[
        @ontology.UniqueConstraint::UniqueCols(
          name="uq_c25_th_ty",
          cols=ReadOnlyArray::from_array(["tenant_id", "year"]),
        ),
      ],
      derived=[
        auth_h.define_derived(
          h_cnt,
          @ontology.DerivedDef::GroupAggregate(
            source_entity="c25_ti",
            group_by_fks=fks,
            agg=@ontology.AggOp::Count,
            filter=None,
          ),
        ),
        auth_h.define_derived(
          h_sum,
          @ontology.DerivedDef::GroupAggregate(
            source_entity="c25_ti",
            group_by_fks=fks,
            agg=@ontology.AggOp::Sum(@ontology.field_expr(i_amt)),
            filter=None,
          ),
        ),
      ],
    )
    let _ = h_t
    let _ = h_y
    let _ = i_t
    let _ = i_price
    let _ = i_flag
    let t_rekey_by_year = auth_i.export_transition(
      "rekey_by_year",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_i, i_y, @ontology.Expr::Param("new_year")),
      ]),
    )
    let t_upd_by_price = auth_i.export_transition(
      "upd_by_price",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_i, i_amt, @ontology.Expr::Param("new_amt")),
      ]),
    )
    let t_upd_by_flag = auth_i.export_transition(
      "upd_by_flag",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_i, i_amt, @ontology.Expr::Param("new_amt")),
      ]),
    )
    let typed_plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c25_typed_lock",
        entities=[h_spec, auth_i.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "rekey_year",
            params=[
              {
                name: "old_year",
                value_type: @ontology.ColumnValueType::Int64,
                required: true,
              },
              {
                name: "new_year",
                value_type: @ontology.ColumnValueType::Int64,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_action(
                "act_ry",
                t_rekey_by_year,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="year",
                  scalar=@ontology.ScalarRef::ParamScalar("old_year"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "upd_price",
            params=[
              {
                name: "p",
                value_type: @ontology.ColumnValueType::Decimal(
                  precision=18,
                  scale=2,
                ),
                required: true,
              },
              {
                name: "new_amt",
                value_type: @ontology.ColumnValueType::Int64,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_action(
                "act_up",
                t_upd_by_price,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="price",
                  scalar=@ontology.ScalarRef::ParamScalar("p"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "upd_flag",
            params=[
              {
                name: "f",
                value_type: @ontology.ColumnValueType::Bool,
                required: true,
              },
              {
                name: "new_amt",
                value_type: @ontology.ColumnValueType::Int64,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_action(
                "act_uf",
                t_upd_by_flag,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="flag",
                  scalar=@ontology.ScalarRef::ParamScalar("f"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
      ),
    ])

    let cap_drv : SqlCaptureDriver = { inner: pg, captured: [], }
    let cap_dyn : &@driver.DatabaseDriver = cap_drv
    let cnt = @driver.CountingDriver::new(cap_dyn)
    let cnt_dyn : &@driver.DatabaseDriver = cnt
    let eng = @engine.Engine::open(cnt_dyn, typed_plan)

    eng.seed_rows(cap, "c25_th", [
      [
        ("id", @driver.SqlValue::Text("th_2026")),
        ("tenant_id", @driver.SqlValue::Text("t1")),
        ("year", @driver.SqlValue::Int(2026L)),
      ],
      [
        ("id", @driver.SqlValue::Text("th_2027")),
        ("tenant_id", @driver.SqlValue::Text("t1")),
        ("year", @driver.SqlValue::Int(2027L)),
      ],
    ])
    eng.seed_rows(cap, "c25_ti", [
      [
        ("id", @driver.SqlValue::Text("ti1")),
        ("tenant_id", @driver.SqlValue::Text("t1")),
        ("year", @driver.SqlValue::Int(2026L)),
        (
          "price",
          @driver.SqlValue::decimal_from_unscaled(
            @bigint.BigInt::from_int(1250),
            scale=2,
          ),
        ),
        ("flag", @driver.SqlValue::Bool(true)),
        ("amt", @driver.SqlValue::Int(10L)),
      ],
      [
        ("id", @driver.SqlValue::Text("ti2")),
        ("tenant_id", @driver.SqlValue::Text("t1")),
        ("year", @driver.SqlValue::Int(2026L)),
        (
          "price",
          @driver.SqlValue::decimal_from_unscaled(
            @bigint.BigInt::from_int(1250),
            scale=2,
          ),
        ),
        ("flag", @driver.SqlValue::Bool(false)),
        ("amt", @driver.SqlValue::Int(20L)),
      ],
    ])

    // 1. MatchByColEq on `Int64` `year = 2026` -> rekey to `2027` (zero PG `42883`!)
    let _ = eng.dispatch(
      "rekey_year",
      input=@engine.DispatchInput::new(
        params=Map([
          ("old_year", @driver.SqlValue::Int(2026L)),
          ("new_year", @driver.SqlValue::Int(2027L)),
        ]),
      ),
    )
    let h_after_y = eng.read_table("c25_th")
    assert_eq(s21_row_int(s21_find_row(h_after_y, "th_2026"), "cnt"), 0L)
    assert_eq(s21_row_int(s21_find_row(h_after_y, "th_2027"), "cnt"), 2L)
    assert_eq(s21_row_int(s21_find_row(h_after_y, "th_2027"), "total"), 30L)

    // 2. MatchByColEq on `Decimal(18, 2)` `price = 12.50` -> update `amt = 50`!
    let _ = eng.dispatch(
      "upd_price",
      input=@engine.DispatchInput::new(
        params=Map([
          (
            "p",
            @driver.SqlValue::decimal_from_unscaled(
              @bigint.BigInt::from_int(1250),
              scale=2,
            ),
          ),
          ("new_amt", @driver.SqlValue::Int(50L)),
        ]),
      ),
    )
    assert_eq(
      s21_row_int(s21_find_row(eng.read_table("c25_th"), "th_2027"), "total"),
      100L,
    )

    // 3. MatchByColEq on `Bool` `flag = true` -> update `amt = 7`!
    let _ = eng.dispatch(
      "upd_flag",
      input=@engine.DispatchInput::new(
        params=Map([
          ("f", @driver.SqlValue::Bool(true)),
          ("new_amt", @driver.SqlValue::Int(7L)),
        ]),
      ),
    )
    assert_eq(
      s21_row_int(s21_find_row(eng.read_table("c25_th"), "th_2027"), "total"),
      57L,
    )

    // 4. High-cardinality O(1) SQL across M in {1, 20, 1000} & EXPLAIN 0 Seq Scan on `Int64` `year` match!
    let bg_h : Array[Array[(String, @driver.SqlValue)]] = []
    for i = 0; i < 2000; i = i + 1 {
      bg_h.push([
        ("id", @driver.SqlValue::Text("bgth_\{i}")),
        ("tenant_id", @driver.SqlValue::Text("bgt_\{i % 1000}")),
        ("year", @driver.SqlValue::Int((3000 + i).to_int64())),
      ])
    }
    eng.seed_rows(cap, "c25_th", bg_h)
    let bg_i : Array[Array[(String, @driver.SqlValue)]] = []
    for i = 0; i < 5000; i = i + 1 {
      bg_i.push([
        ("id", @driver.SqlValue::Text("bgti_\{i}")),
        ("tenant_id", @driver.SqlValue::Text("bgt_\{i % 1000}")),
        ("year", @driver.SqlValue::Int((3000 + i % 2000).to_int64())),
        (
          "price",
          @driver.SqlValue::decimal_from_unscaled(
            @bigint.BigInt::from_int(9900 + i % 500),
            scale=2,
          ),
        ),
        ("flag", @driver.SqlValue::Bool(false)),
        ("amt", @driver.SqlValue::Int(1L)),
      ])
    }
    eng.seed_rows(cap, "c25_ti", bg_i)
    let mut ref_snap : @driver.SqlCountSnapshot? = None
    for m_size in [1, 20, 1000] {
      let y_src = (6000 + m_size).to_int64()
      let y_dst = (8000 + m_size).to_int64()
      let rows_m : Array[Array[(String, @driver.SqlValue)]] = []
      for j = 0; j < m_size; j = j + 1 {
        rows_m.push([
          ("id", @driver.SqlValue::Text("tm_\{m_size}_\{j}")),
          ("tenant_id", @driver.SqlValue::Text("t_m_\{m_size}")),
          ("year", @driver.SqlValue::Int(y_src)),
          (
            "price",
            @driver.SqlValue::decimal_from_unscaled(
              @bigint.BigInt::from_int(100),
              scale=2,
            ),
          ),
          ("flag", @driver.SqlValue::Bool(false)),
          ("amt", @driver.SqlValue::Int(2L)),
        ])
      }
      eng.seed_rows(cap, "c25_ti", rows_m)
      if m_size == 20 {
        let _ = pg.execute("ANALYZE", [])
      }
      cap_drv.captured.clear()
      cnt.reset()
      let _ = eng.dispatch(
        "rekey_year",
        input=@engine.DispatchInput::new(
          params=Map([
            ("old_year", @driver.SqlValue::Int(y_src)),
            ("new_year", @driver.SqlValue::Int(y_dst)),
          ]),
        ),
      )
      let sn = cnt.snapshot()
      assert_eq(sn.tx_attempts, 1)
      match ref_snap {
        None => ref_snap = Some(sn)
        Some(prev) => {
          assert_eq(sn.sql_count, prev.sql_count)
          assert_eq(sn.total_bound_params, prev.total_bound_params)
          assert_eq(sn.normalized_sql_templates, prev.normalized_sql_templates)
        }
      }
      if m_size == 20 {
        for k = 0; k < cap_drv.captured.length(); k = k + 1 {
          let (ssql, sparams) = cap_drv.captured[k]
          if !ssql.has_prefix("SET ") && !ssql.has_prefix("LOCK TABLE ") {
            s21_assert_no_seq_scan(pg, "c25_typed_year_\{k}", ssql, sparams)
          }
        }
      }
    }
  })
}
