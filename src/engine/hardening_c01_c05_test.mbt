///|
/// PG 18.7 end-to-end hardening regression suite for `M-02 / S2.1` (`C-04` & `C-05`):
/// - `C-04` Mode C vs Mode D `EntityCol(..., col="id")` missing-row alignment:
///   when target row is missing, BOTH Mode C SQL and Mode D `eval.mbt` MUST return `NULL`
///   (and return the row ID text when the target row exists).
/// - `C-05` Mode C vs Mode D write-side `Expr::VisibleOr` Fail-Closed alignment:
///   write-side `VisibleOr` referencing any column MUST Fail-Closed to `fallback` in BOTH
///   Mode C (`expr_sql.mbt`) and Mode D (`eval.mbt`), while pure-literal `col_expr` evaluates
///   identically to `col_expr` in both modes, and read-side `VisibleOr` (`Q2`) continues to
///   deliver real policy-authorized column values.

///|
priv enum C04PgLookup {
  Witness
}

///|
priv enum C04PgDst {
  Witness
}

///|
priv enum C05PgItem {
  Witness
}

///|
fn c045_param(
  name : String,
  value_type : @ontology.ColumnValueType,
) -> @ontology.ParamDecl {
  { name, value_type, required: true, }
}

///|
async test "hardening_c04_pg: Mode C/D EntityCol(..., id) missing-row NULL alignment on PG 18.7" {
  @driver.with_isolated_pg_db("hardening_c04_pg", async fn(pg) {
    let (auth_lk, _, lk_tag) = @ontology.define_entity(
      C04PgLookup::Witness,
      "c04_pg_lk",
      fn(m) { m.registered_string("tag") },
    )
    let (auth_dst, _, (dst_mode_c, dst_mode_d, dst_aux)) = @ontology.define_entity(
      C04PgDst::Witness,
      "c04_pg_dst",
      fn(m) {
        let mc = m.registered_string("found_c", nullable=true)
        let md = m.registered_string("found_d", nullable=true)
        let ax = m.registered_int("aux")
        (mc, md, ax)
      },
    )

    let b_lk = auth_lk.export_birth(
      "b_lk",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_lk, lk_tag, @ontology.Expr::Param("tag")),
      ]),
    )
    let b_dst = auth_dst.export_birth(
      "b_dst",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_dst, dst_aux, @ontology.Expr::LitInt(0L)),
      ]),
    )

    let ec_id_expr = @ontology.Expr::EntityCol(
      entity="c04_pg_lk",
      row_id_expr=@ontology.Expr::Param("lk_id"),
      col="id",
    )
    // Mode C single-action update writing `EntityCol(..., "id")`
    let tr_dst_c = auth_dst.export_transition(
      "tr_dst_c",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_dst, dst_mode_c, ec_id_expr),
      ]),
    )
    // Mode D competing ordered updates on same row writing `EntityCol(..., "id")`
    let tr_dst_d1 = auth_dst.export_transition(
      "tr_dst_d1",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_dst, dst_mode_d, ec_id_expr),
        @ontology.patch_set(auth_dst, dst_aux, @ontology.Expr::LitInt(1L)),
      ]),
    )
    let tr_dst_d2 = auth_dst.export_transition(
      "tr_dst_d2",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth_dst,
          dst_aux,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.field_expr(dst_aux),
            @ontology.Expr::LitInt(10L),
          ),
        ),
      ]),
    )

    let id_match = @ontology.MatchSpec::MatchByColEq(
      target_col="id",
      scalar=@ontology.ScalarRef::ParamScalar("id"),
      extra_filter=None,
    )
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c04_pg",
        entities=[auth_lk.build_spec(), auth_dst.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "create_lk",
            params=[
              c045_param("id", @ontology.ColumnValueType::Text),
              c045_param("tag", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "blk",
                b_lk,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "create_dst",
            params=[c045_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_birth_action(
                "bdst",
                b_dst,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "probe_ec_mode_c",
            params=[
              c045_param("id", @ontology.ColumnValueType::Text),
              c045_param("lk_id", @ontology.ColumnValueType::Text),
            ],
            actions=[@ontology.bind_action("ac", tr_dst_c, match_spec=id_match)],
          ),
          @ontology.InteractionDecl::new(
            "probe_ec_mode_d",
            params=[
              c045_param("id", @ontology.ColumnValueType::Text),
              c045_param("lk_id", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_action(
                "ad1",
                tr_dst_d1,
                match_spec=id_match,
                order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              ),
              @ontology.bind_action(
                "ad2",
                tr_dst_d2,
                match_spec=id_match,
                order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              ),
            ],
          ),
        ],
      ),
    ])

    let p_ec_c = plan.interaction("probe_ec_mode_c").unwrap()
    assert_eq(p_ec_c.layers[0].fold_entities.length(), 0)
    let p_ec_d = plan.interaction("probe_ec_mode_d").unwrap()
    assert_true(p_ec_d.layers[0].fold_entities.contains("c04_pg_dst"))

    let eng = @engine.Engine::open(pg, plan)
    let _ = eng.dispatch(
      "create_lk",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("lk_exists")),
          ("tag", @driver.SqlValue::Text("present")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "create_dst",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("d1"))]),
      ),
    )

    // Existing row: both Mode C and Mode D return `"lk_exists"`
    let _ = eng.dispatch(
      "probe_ec_mode_c",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("d1")),
          ("lk_id", @driver.SqlValue::Text("lk_exists")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "probe_ec_mode_d",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("d1")),
          ("lk_id", @driver.SqlValue::Text("lk_exists")),
        ]),
      ),
    )
    let rows_hit = s41_query(
      pg,
      "SELECT \"found_c\", \"found_d\" FROM \"c04_pg_dst\" WHERE \"id\" = 'd1'",
      [],
    )
    assert_eq(rows_hit[0].get_at(0), Some(@driver.SqlValue::Text("lk_exists")))
    assert_eq(rows_hit[0].get_at(1), Some(@driver.SqlValue::Text("lk_exists")))

    // MISSING row: BOTH Mode C and Mode D MUST return NULL!
    let _ = eng.dispatch(
      "probe_ec_mode_c",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("d1")),
          ("lk_id", @driver.SqlValue::Text("lk_missing")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "probe_ec_mode_d",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("d1")),
          ("lk_id", @driver.SqlValue::Text("lk_missing")),
        ]),
      ),
    )
    let rows_miss = s41_query(
      pg,
      "SELECT \"found_c\", \"found_d\" FROM \"c04_pg_dst\" WHERE \"id\" = 'd1'",
      [],
    )
    assert_eq(rows_miss[0].get_at(0), Some(@driver.SqlValue::Null))
    assert_eq(rows_miss[0].get_at(1), Some(@driver.SqlValue::Null))
  })
}

///|
async test "hardening_c05_pg: write-side VisibleOr Fail-Closed parity across Mode C and Mode D with read-side Q2 preserved on PG 18.7" {
  @driver.with_isolated_pg_db("hardening_c05_pg", async fn(pg) {
    let (auth_it, _, (it_val, it_out_c, it_out_d, it_lit_c, it_lit_d)) = @ontology.define_entity(
      C05PgItem::Witness,
      "c05_pg_item",
      fn(m) {
        let v = m.registered_string("val")
        let oc = m.registered_string("out_c", nullable=true)
        let od = m.registered_string("out_d", nullable=true)
        let lc = m.registered_string("lit_c", nullable=true)
        let ld = m.registered_string("lit_d", nullable=true)
        (v, oc, od, lc, ld)
      },
    )

    let b_it = auth_it.export_birth(
      "b_it",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_it, it_val, @ontology.Expr::Param("val")),
      ]),
    )
    let vo_col_expr = @ontology.Expr::VisibleOr(
      col_expr=@ontology.field_expr(it_val),
      fallback=@ontology.Expr::LitString("SAFE_FALLBACK"),
    )
    let vo_lit_expr = @ontology.Expr::VisibleOr(
      col_expr=@ontology.Expr::LitString("PURE_LIT"),
      fallback=@ontology.Expr::LitString("SAFE_FALLBACK"),
    )
    let tr_it_c = auth_it.export_transition(
      "tr_it_c",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_it, it_out_c, vo_col_expr),
        @ontology.patch_set(auth_it, it_lit_c, vo_lit_expr),
      ]),
    )
    let tr_it_d1 = auth_it.export_transition(
      "tr_it_d1",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth_it,
          it_out_d,
          @ontology.Expr::LitString("INIT"),
        ),
      ]),
    )
    let tr_it_d2 = auth_it.export_transition(
      "tr_it_d2",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_it, it_out_d, vo_col_expr),
        @ontology.patch_set(auth_it, it_lit_d, vo_lit_expr),
      ]),
    )

    let id_match = @ontology.MatchSpec::MatchByColEq(
      target_col="id",
      scalar=@ontology.ScalarRef::ParamScalar("id"),
      extra_filter=None,
    )
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c05_pg",
        entities=[auth_it.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "create_it",
            params=[
              c045_param("id", @ontology.ColumnValueType::Text),
              c045_param("val", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "bit",
                b_it,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "probe_vo_mode_c",
            params=[c045_param("id", @ontology.ColumnValueType::Text)],
            actions=[@ontology.bind_action("ac", tr_it_c, match_spec=id_match)],
          ),
          @ontology.InteractionDecl::new(
            "probe_vo_mode_d",
            params=[c045_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "ad1",
                tr_it_d1,
                match_spec=id_match,
                order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              ),
              @ontology.bind_action(
                "ad2",
                tr_it_d2,
                match_spec=id_match,
                order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              ),
            ],
          ),
        ],
        queries=[
          @ontology.QuerySpec::new(
            name="q_read_vo",
            entity="c05_pg_item",
            projections=[@ontology.project_field(it_val)],
            computed_projections=[
              (
                "read_vo",
                @ontology.Expr::VisibleOr(
                  col_expr=@ontology.Expr::TargetCol(
                    entity="c05_pg_item",
                    col="val",
                  ),
                  fallback=@ontology.Expr::LitString("SAFE_FALLBACK"),
                ),
              ),
            ],
          ),
        ],
      ),
    ])

    let p_vo_c = plan.interaction("probe_vo_mode_c").unwrap()
    assert_eq(p_vo_c.layers[0].fold_entities.length(), 0)
    let p_vo_d = plan.interaction("probe_vo_mode_d").unwrap()
    assert_true(p_vo_d.layers[0].fold_entities.contains("c05_pg_item"))

    let eng = @engine.Engine::open(pg, plan)
    let _ = eng.dispatch(
      "create_it",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("i1")),
          ("val", @driver.SqlValue::Text("REAL_VAL")),
        ]),
      ),
    )

    let _ = eng.dispatch(
      "probe_vo_mode_c",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("i1"))]),
      ),
    )
    let _ = eng.dispatch(
      "probe_vo_mode_d",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("i1"))]),
      ),
    )
    let rows_vo = s41_query(
      pg,
      "SELECT \"out_c\", \"out_d\", \"lit_c\", \"lit_d\" FROM \"c05_pg_item\" WHERE \"id\" = 'i1'",
      [],
    )
    assert_eq(
      rows_vo[0].get_at(0),
      Some(@driver.SqlValue::Text("SAFE_FALLBACK")),
    )
    assert_eq(
      rows_vo[0].get_at(1),
      Some(@driver.SqlValue::Text("SAFE_FALLBACK")),
    )
    assert_eq(rows_vo[0].get_at(2), Some(@driver.SqlValue::Text("PURE_LIT")))
    assert_eq(rows_vo[0].get_at(3), Some(@driver.SqlValue::Text("PURE_LIT")))

    let qres = eng.query(
      "q_read_vo",
      input=@engine.QueryInput::new(caller_id=Some("anon")),
    )
    assert_eq(qres.rows.length(), 1)
    assert_eq(s41_row_text(qres.rows[0], "read_vo"), Some("REAL_VAL"))
  })
}
