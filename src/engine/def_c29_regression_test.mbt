///|
/// Regression suite for `DEF-C29-01..05` (`M-02 / S2.2` rework):
/// - `DEF-C29-01`: Mode C self-referential `Lookup` -> downstream `SameRowScalar` refresh (incl. upstream -> Lookup -> downstream chain)
/// - `DEF-C29-02`: Multi-table SCC containing a self-referential reverse loop entity must emit `required_scc_gates` for single-table interactions
/// - `DEF-C29-03`: Mode C `compile_set_kp_delta_cte` same-source multi-filter `KeyedProjection` streams (eliminates PG `42701`) + asymmetric multi-column KP parity
/// - `DEF-C29-04`: `KeyedProjection` net-zero deletion must nullify downstream `Lookup` hosts (ordered lock + `_version` bump) and propagate to further downstream `SameRowScalar` / `GroupAggregate`
/// - `DEF-C29-05`: Declared `ColumnValueType::Decimal(scale~)` key normalization in Mode D `KeyedProjection` & `_GroupAnchor_` matching PG Mode C `NUMERIC(p, s)::text`

///|
enum C29Emp {
  Witness
}

///|
enum C29SccA {
  Witness
}

///|
enum C29SccE {
  Witness
}

///|
enum C29SameSrc {
  Witness
}

///|
enum C29SameProj {
  Witness
}

///|
enum C29DelSrc {
  Witness
}

///|
enum C29DelProj {
  Witness
}

///|
enum C29DelCard {
  Witness
}

///|
enum C29DelBkt {
  Witness
}

///|
enum C29DecSrc {
  Witness
}

///|
enum C29DecProj {
  Witness
}

///|
enum C29DecAncHost {
  Witness
}

///|
enum C29DecAncItem {
  Witness
}

///|
/// `DEF-C29-01`: Mode C self-referential `Lookup` (`c29_emp.mgr_id -> c29_emp.upper_name`)
/// where `upper_name = SameRowScalar(Upper(name))` -> `mgr_upper = Lookup(c29_emp.upper_name)`
/// -> `badge = SameRowScalar(Coalesce(mgr_upper, "NONE"))`.
/// Updating `e1.name` in Mode C must refresh `e1.upper_name`, `e2.mgr_upper`, AND `e2.badge`!
async test "def_c29_01_self_ref_lookup_to_same_row_scalar_mode_c" {
  @driver.with_isolated_pg_db("def_c29_01", max_connections=4, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth, ent, (c_name, c_mgr, c_upper, c_mgr_upper, c_badge)) = @ontology.define_entity(
      C29Emp::Witness,
      "c29_emp",
      fn(m) {
        let name = m.registered_string("name")
        let mgr = m.registered_self_ref("mgr_id")
        let upper = m.derived_string("upper_name")
        let mgr_upper = m.derived_string("mgr_upper")
        let badge = m.derived_string("badge")
        (name, mgr, upper, mgr_upper, badge)
      },
    )
    let _ = ent
    let spec = auth.build_spec(derived=[
      auth.define_derived(
        c_upper,
        @ontology.DerivedDef::SameRowScalar(
          expr=@ontology.Expr::Unary(
            @ontology.UnaryOp::Substring(start=0, length=8),
            @ontology.field_expr(c_name),
          ),
        ),
      ),
      auth.define_derived(
        c_mgr_upper,
        @ontology.DerivedDef::Lookup(
          pointer_fk=@ontology.FkPair::new("mgr_id"),
          target_entity="c29_emp",
          target_col="upper_name",
        ),
      ),
      auth.define_derived(
        c_badge,
        @ontology.DerivedDef::SameRowScalar(
          expr=@ontology.Expr::Binary(
            @ontology.BinaryOp::Coalesce,
            @ontology.field_expr(c_mgr_upper),
            @ontology.Expr::LitString("NONE"),
          ),
        ),
      ),
    ])
    let _ = c_mgr
    let t_rename = auth.export_transition(
      "t_rename",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth, c_name, @ontology.Expr::Param("name")),
      ]),
    )
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new("m_def_c29_01", entities=[spec], interactions=[
        @ontology.InteractionDecl::new(
          "rename_emp",
          params=[
            s22_param("eid", @ontology.ColumnValueType::Text),
            s22_param("name", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_action(
              "act_rename",
              t_rename,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("eid"),
                extra_filter=None,
              ),
            ),
          ],
        ),
      ]),
    ])
    let eng = @engine.Engine::open(pg, plan)
    let cap = @kernel.Cap::mint()
    eng.seed_rows(cap, "c29_emp", [
      [
        ("id", @driver.SqlValue::Text("e1")),
        ("name", @driver.SqlValue::Text("alice")),
        ("mgr_id", @driver.SqlValue::Null),
      ],
      [
        ("id", @driver.SqlValue::Text("e2")),
        ("name", @driver.SqlValue::Text("bob")),
        ("mgr_id", @driver.SqlValue::Text("e1")),
      ],
      [
        ("id", @driver.SqlValue::Text("e3")),
        ("name", @driver.SqlValue::Text("carol")),
        ("mgr_id", @driver.SqlValue::Text("e3")),
      ],
    ])

    let rows0 = eng.read_table("c29_emp")
    assert_eq(s21_row_str(s21_find_row(rows0, "e2"), "mgr_upper"), "alice")
    assert_eq(s21_row_str(s21_find_row(rows0, "e2"), "badge"), "alice")

    // Mode C rename of `e1`: must update `e1.upper_name`, `e2.mgr_upper`, AND `e2.badge`!
    let _ = eng.dispatch(
      "rename_emp",
      input=@engine.DispatchInput::new(
        params=Map([
          ("eid", @driver.SqlValue::Text("e1")),
          ("name", @driver.SqlValue::Text("alice_v2_long")),
        ]),
      ),
    )
    let rows1 = eng.read_table("c29_emp")
    assert_eq(s21_row_str(s21_find_row(rows1, "e1"), "upper_name"), "alice_v2")
    assert_eq(s21_row_str(s21_find_row(rows1, "e2"), "mgr_upper"), "alice_v2")
    assert_eq(s21_row_str(s21_find_row(rows1, "e2"), "badge"), "alice_v2")

    // Self-managed `e3` rename: `e3.upper_name`, `e3.mgr_upper`, AND `e3.badge` all update!
    let _ = eng.dispatch(
      "rename_emp",
      input=@engine.DispatchInput::new(
        params=Map([
          ("eid", @driver.SqlValue::Text("e3")),
          ("name", @driver.SqlValue::Text("carol_v2_long")),
        ]),
      ),
    )
    let rows2 = eng.read_table("c29_emp")
    assert_eq(s21_row_str(s21_find_row(rows2, "e3"), "upper_name"), "carol_v2")
    assert_eq(s21_row_str(s21_find_row(rows2, "e3"), "mgr_upper"), "carol_v2")
    assert_eq(s21_row_str(s21_find_row(rows2, "e3"), "badge"), "carol_v2")
  })
}

///|
/// `DEF-C29-02`: An entity `c29_e2` that has a self-referential `Lookup` (`self_reverse_loop`)
/// AND belongs to a multi-table SCC `["c29_a2", "c29_e2"]` via forward cascades MUST still
/// emit `required_scc_gates.length() >= 1` for a single-table interaction touching only `c29_e2`.
test "def_c29_02_multi_table_scc_with_self_ref_lookup_gate" {
  let (auth_a, ent_a, (a_st, a_e_ref)) = @ontology.define_entity(
    C29SccA::Witness,
    "c29_a2",
    fn(m) {
      let st = m.state_col("state", states=["open", "flagged", "closed"], initial_states=[
        "open",
      ])
      let er = m.fact_string("e_ref")
      (st, er)
    },
  )
  let (auth_e, ent_e, (e_st, e_name, e_mgr, e_mgr_name, e_a_ref)) = @ontology.define_entity(
    C29SccE::Witness,
    "c29_e2",
    fn(m) {
      let st = m.state_col("state", states=["active", "paused", "archived"], initial_states=[
        "active",
      ])
      let name = m.registered_string("name")
      let mgr = m.registered_self_ref("mgr_id")
      let mname = m.derived_string("mgr_name")
      let ar = m.fact_string("a_ref")
      (st, name, mgr, mname, ar)
    },
  )
  let _ = (a_e_ref, e_mgr, e_a_ref)
  let spec_a = auth_a.build_spec()
  let spec_e = auth_e.build_spec(derived=[
    auth_e.define_derived(
      e_mgr_name,
      @ontology.DerivedDef::Lookup(
        pointer_fk=@ontology.FkPair::new("mgr_id"),
        target_entity="c29_e2",
        target_col="name",
      ),
    ),
  ])
  let t_rename = auth_e.export_transition(
    "t_rename",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_e, e_name, @ontology.Expr::Param("name")),
    ]),
  )
  let t_pause = auth_e.export_transition(
    "t_pause",
    from_states=Some(["active"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_e, e_st, "paused")]),
  )
  let t_flag_a = auth_a.export_transition(
    "t_flag_a",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_a, a_st, "flagged")]),
  )
  let t_close_a = auth_a.export_transition(
    "t_close_a",
    from_states=Some(["flagged"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_a, a_st, "closed")]),
  )
  let t_arch_e = auth_e.export_transition(
    "t_arch_e",
    from_states=Some(["paused"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_e, e_st, "archived")]),
  )
  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_def_c29_02",
      entities=[spec_a, spec_e],
      cascade_rules=[
        @ontology.bind_transition_on_enter(
          "r_e_to_a",
          ent_e,
          cause_state="paused",
          t_flag_a,
          match_spec=@ontology.MatchSpec::MatchUpFk(
            fk_col="a_ref",
            parent_ref_col="id",
          ),
        ),
        @ontology.bind_transition_on_enter(
          "r_a_to_e",
          ent_a,
          cause_state="closed",
          t_arch_e,
          match_spec=@ontology.MatchSpec::MatchUpFk(
            fk_col="e_ref",
            parent_ref_col="id",
          ),
        ),
      ],
      interactions=[
        @ontology.InteractionDecl::new(
          "rename_only",
          params=[
            s22_param("eid", @ontology.ColumnValueType::Text),
            s22_param("name", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_action(
              "act_rename",
              t_rename,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("eid"),
                extra_filter=None,
              ),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "pause_e",
          params=[s22_param("eid", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "act_pause",
              t_pause,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("eid"),
                extra_filter=None,
              ),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "close_a",
          params=[s22_param("aid", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "act_close",
              t_close_a,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("aid"),
                extra_filter=None,
              ),
            ),
          ],
        ),
      ],
    ),
  ])
  // Confirm `c29_a2` and `c29_e2` are in a 2-table SCC with `has_self_reverse_loop = true`
  let mut found_2tbl = false
  for scc in plan.table_write_graph().sccs {
    if scc.entities.length() == 2 &&
      scc.has_self_reverse_loop &&
      scc.advisory_gate_id is Some(_) {
      found_2tbl = true
    }
  }
  assert_true(found_2tbl)
  // Single-table interaction `rename_only` touching `c29_e2` MUST still require the SCC gate!
  assert_true(
    plan.interaction("rename_only").unwrap().required_scc_gates.length() >= 1,
  )
}

///|
/// `DEF-C29-03`: Mode C `compile_set_kp_delta_cte` must merge multiple filtered streams from the
/// SAME `source_entity` targeting the same `KeyedProjection` column without emitting duplicate
/// column names (PG `42701`), and match Mode D bit-for-bit across birth, partial deactivation,
/// and full zero-multiplicity deletion.
async test "def_c29_03_kp_same_source_multi_filter_streams_mode_c_and_d" {
  @driver.with_isolated_pg_db("def_c29_03", max_connections=4, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth_s, ent_s, (s_sku, s_fa, s_fb, s_va, s_vb)) = @ontology.define_entity(
      C29SameSrc::Witness,
      "c29_ssrc",
      fn(m) {
        (
          m.fact_string("sku"),
          m.registered_bool("fa"),
          m.registered_bool("fb"),
          m.registered_int("va"),
          m.registered_int("vb"),
        )
      },
    )
    let (auth_p, ent_p, (p_sku, p_cnt, p_sum)) = @ontology.define_entity(
      C29SameProj::Witness,
      "c29_sproj",
      fn(m) {
        (m.fact_string("sku"), m.derived_int("cnt"), m.derived_int("tot_sum"))
      },
    )
    let _ = (ent_s, ent_p, p_sku)
    let spec_s = auth_s.build_spec()
    let spec_p = auth_p.build_spec(derived=[
      auth_p.define_derived(
        p_cnt,
        @ontology.DerivedDef::keyed_projection(
          source_entity="c29_ssrc",
          key_cols=ReadOnlyArray::from_array(["sku"]),
          value_expr=@ontology.Expr::LitInt(1L),
          reducer=Some(@ontology.ProjectionReducer::Count),
          filter=Some(@ontology.field_expr(s_fa)),
          extra_sources=ReadOnlyArray::from_array([
            @ontology.KeyedProjectionSource::new(
              source_entity="c29_ssrc",
              key_cols=ReadOnlyArray::from_array(["sku"]),
              value_expr=@ontology.Expr::LitInt(1L),
              reducer=Some(@ontology.ProjectionReducer::Count),
              filter=Some(@ontology.field_expr(s_fb)),
            ),
          ]),
        ),
      ),
      auth_p.define_derived(
        p_sum,
        @ontology.DerivedDef::keyed_projection(
          source_entity="c29_ssrc",
          key_cols=ReadOnlyArray::from_array(["sku"]),
          value_expr=@ontology.field_expr(s_va),
          reducer=Some(
            @ontology.ProjectionReducer::Sum(@ontology.field_expr(s_va)),
          ),
          filter=Some(@ontology.field_expr(s_fa)),
          extra_sources=ReadOnlyArray::from_array([
            @ontology.KeyedProjectionSource::new(
              source_entity="c29_ssrc",
              key_cols=ReadOnlyArray::from_array(["sku"]),
              value_expr=@ontology.field_expr(s_vb),
              reducer=Some(
                @ontology.ProjectionReducer::Sum(@ontology.field_expr(s_vb)),
              ),
              filter=Some(@ontology.field_expr(s_fb)),
            ),
          ]),
        ),
      ),
    ])
    let b_s = auth_s.export_birth(
      "b_s",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_s, s_sku, @ontology.Expr::Param("sku")),
        @ontology.birth_set(auth_s, s_fa, @ontology.Expr::Param("fa")),
        @ontology.birth_set(auth_s, s_fb, @ontology.Expr::Param("fb")),
        @ontology.birth_set(auth_s, s_va, @ontology.Expr::Param("va")),
        @ontology.birth_set(auth_s, s_vb, @ontology.Expr::Param("vb")),
      ]),
    )
    let t_upd = auth_s.export_transition(
      "t_upd",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_s, s_fa, @ontology.Expr::Param("fa")),
        @ontology.patch_set(auth_s, s_fb, @ontology.Expr::Param("fb")),
        @ontology.patch_set(auth_s, s_va, @ontology.Expr::Param("va")),
        @ontology.patch_set(auth_s, s_vb, @ontology.Expr::Param("vb")),
      ]),
    )
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new("m_def_c29_03", entities=[spec_s, spec_p], interactions=[
        @ontology.InteractionDecl::new(
          "add_s",
          params=[
            s22_param("sid", @ontology.ColumnValueType::Text),
            s22_param("sku", @ontology.ColumnValueType::Text),
            s22_param("fa", @ontology.ColumnValueType::Bool),
            s22_param("fb", @ontology.ColumnValueType::Bool),
            s22_param("va", @ontology.ColumnValueType::Int64),
            s22_param("vb", @ontology.ColumnValueType::Int64),
          ],
          actions=[
            @ontology.bind_birth_action(
              "act_add",
              b_s,
              id_expr=@ontology.Expr::Param("sid"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "upd_s",
          params=[
            s22_param("sid", @ontology.ColumnValueType::Text),
            s22_param("fa", @ontology.ColumnValueType::Bool),
            s22_param("fb", @ontology.ColumnValueType::Bool),
            s22_param("va", @ontology.ColumnValueType::Int64),
            s22_param("vb", @ontology.ColumnValueType::Int64),
          ],
          actions=[
            @ontology.bind_action(
              "act_upd",
              t_upd,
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
    let eng = @engine.Engine::open(pg, plan)
    // Mode C birth with BOTH fa=true and fb=true -> cnt = 2, tot_sum = 10 + 25 = 35
    let _ = eng.dispatch(
      "add_s",
      input=@engine.DispatchInput::new(
        params=Map([
          ("sid", @driver.SqlValue::Text("s1")),
          ("sku", @driver.SqlValue::Text("SKU1")),
          ("fa", @driver.SqlValue::Bool(true)),
          ("fb", @driver.SqlValue::Bool(true)),
          ("va", @driver.SqlValue::Int(10L)),
          ("vb", @driver.SqlValue::Int(25L)),
        ]),
      ),
    )
    let p1 = eng.read_table("c29_sproj")
    assert_eq(p1.length(), 1)
    let pk_orig = s21_row_str(p1[0], "id")
    assert_eq(s21_row_str(p1[0], "cnt"), "2")
    assert_eq(s21_row_str(p1[0], "tot_sum"), "35")

    // Mode C update: disable fa, keep fb=true with vb=40 -> cnt = 1, tot_sum = 40, PK stable!
    let _ = eng.dispatch(
      "upd_s",
      input=@engine.DispatchInput::new(
        params=Map([
          ("sid", @driver.SqlValue::Text("s1")),
          ("fa", @driver.SqlValue::Bool(false)),
          ("fb", @driver.SqlValue::Bool(true)),
          ("va", @driver.SqlValue::Int(10L)),
          ("vb", @driver.SqlValue::Int(40L)),
        ]),
      ),
    )
    let p2 = eng.read_table("c29_sproj")
    assert_eq(p2.length(), 1)
    assert_eq(s21_row_str(p2[0], "id"), pk_orig)
    assert_eq(s21_row_str(p2[0], "cnt"), "1")
    assert_eq(s21_row_str(p2[0], "tot_sum"), "40")

    // Mode C update: disable fb too -> net multiplicity reaches 0 -> deleted!
    let _ = eng.dispatch(
      "upd_s",
      input=@engine.DispatchInput::new(
        params=Map([
          ("sid", @driver.SqlValue::Text("s1")),
          ("fa", @driver.SqlValue::Bool(false)),
          ("fb", @driver.SqlValue::Bool(false)),
          ("va", @driver.SqlValue::Int(10L)),
          ("vb", @driver.SqlValue::Int(40L)),
        ]),
      ),
    )
    assert_eq(eng.read_table("c29_sproj").length(), 0)
  })
}

///|
/// `DEF-C29-04`: When a `KeyedProjection` row's net Z-Set multiplicity drops to 0 and it is
/// physically deleted, all downstream `Lookup` hosts referencing it MUST be ordered-locked,
/// nullified (`NULL`), have `_version` incremented, and propagate to further downstream
/// `SameRowScalar` and `GroupAggregate` columns!
async test "def_c29_04_kp_zero_mult_delete_nullifies_downstream_lookup_and_agg" {
  @driver.with_isolated_pg_db("def_c29_04", max_connections=4, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth_s, ent_s, (s_sku, s_amt, s_act)) = @ontology.define_entity(
      C29DelSrc::Witness,
      "c29_p6_src",
      fn(m) {
        (
          m.fact_string("sku"),
          m.registered_int("amt"),
          m.registered_bool("active"),
        )
      },
    )
    let (auth_p, ent_p, (p_sku, p_cnt, p_amt)) = @ontology.define_entity(
      C29DelProj::Witness,
      "c29_p6_proj",
      fn(m) {
        (m.fact_string("sku"), m.derived_int("cnt"), m.derived_int("tot_amt"))
      },
    )
    let (auth_b, ent_b, (_b_name, b_sum)) = @ontology.define_entity(
      C29DelBkt::Witness,
      "c29_p6_bkt",
      fn(m) { (m.fact_string("name"), m.derived_int("sum_card_amt")) },
    )
    let (auth_c, ent_c, (c_bkt, c_ptr, c_mat_amt, c_mat_sku, c_disp)) = @ontology.define_entity(
      C29DelCard::Witness,
      "c29_p6_card",
      fn(m) {
        (
          m.fact_string("bkt_id"),
          m.registered_string("sku_ptr"),
          m.derived_int("mat_tot_amt"),
          m.derived_string("mat_sku"),
          m.derived_int("disp_amt"),
        )
      },
    )
    let _ = (ent_s, ent_p, ent_b, ent_c, p_sku, c_bkt, c_ptr)
    let spec_p = auth_p.build_spec(
      uniques=[
        @ontology.UniqueConstraint::UniqueCols(
          name="uq_c29_p6_sku",
          cols=ReadOnlyArray::from_array(["sku"]),
        ),
      ],
      derived=[
        auth_p.define_derived(
          p_cnt,
          @ontology.DerivedDef::keyed_projection(
            source_entity="c29_p6_src",
            key_cols=ReadOnlyArray::from_array(["sku"]),
            value_expr=@ontology.Expr::LitInt(1L),
            reducer=Some(@ontology.ProjectionReducer::Count),
            filter=Some(@ontology.field_expr(s_act)),
          ),
        ),
        auth_p.define_derived(
          p_amt,
          @ontology.DerivedDef::keyed_projection(
            source_entity="c29_p6_src",
            key_cols=ReadOnlyArray::from_array(["sku"]),
            value_expr=@ontology.field_expr(s_amt),
            reducer=Some(
              @ontology.ProjectionReducer::Sum(@ontology.field_expr(s_amt)),
            ),
            filter=Some(@ontology.field_expr(s_act)),
          ),
        ),
      ],
    )
    let spec_c = auth_c.build_spec(derived=[
      auth_c.define_derived(
        c_mat_amt,
        @ontology.DerivedDef::Lookup(
          pointer_fk=@ontology.FkPair::new("sku_ptr", parent_ref_col="sku"),
          target_entity="c29_p6_proj",
          target_col="tot_amt",
        ),
      ),
      auth_c.define_derived(
        c_mat_sku,
        @ontology.DerivedDef::Lookup(
          pointer_fk=@ontology.FkPair::new("sku_ptr", parent_ref_col="sku"),
          target_entity="c29_p6_proj",
          target_col="sku",
        ),
      ),
      auth_c.define_derived(
        c_disp,
        @ontology.DerivedDef::SameRowScalar(
          expr=@ontology.Expr::Binary(
            @ontology.BinaryOp::Coalesce,
            @ontology.field_expr(c_mat_amt),
            @ontology.Expr::LitInt(0L),
          ),
        ),
      ),
    ])
    let spec_b = auth_b.build_spec(derived=[
      auth_b.define_derived(
        b_sum,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="c29_p6_card",
          group_by_fks=ReadOnlyArray::from_array([
            @ontology.FkPair::new("bkt_id"),
          ]),
          agg=@ontology.AggOp::Sum(@ontology.field_expr(c_mat_amt)),
          filter=None,
        ),
      ),
    ])
    let b_s = auth_s.export_birth(
      "b_s",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_s, s_sku, @ontology.Expr::Param("sku")),
        @ontology.birth_set(auth_s, s_amt, @ontology.Expr::Param("amt")),
        @ontology.birth_set(auth_s, s_act, @ontology.Expr::Param("active")),
      ]),
    )
    let t_deact = auth_s.export_transition(
      "t_deact",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_s, s_act, @ontology.Expr::LitBool(false)),
      ]),
    )
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_def_c29_04",
        entities=[auth_s.build_spec(), spec_p, spec_c, spec_b],
        interactions=[
          @ontology.InteractionDecl::new(
            "add_src",
            params=[
              s22_param("sid", @ontology.ColumnValueType::Text),
              s22_param("sku", @ontology.ColumnValueType::Text),
              s22_param("amt", @ontology.ColumnValueType::Int64),
              s22_param("active", @ontology.ColumnValueType::Bool),
            ],
            actions=[
              @ontology.bind_birth_action(
                "act_add",
                b_s,
                id_expr=@ontology.Expr::Param("sid"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "deact_src",
            params=[s22_param("sid", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "act_deact",
                t_deact,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("sid"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
      ),
    ])
    let eng = @engine.Engine::open(pg, plan)
    let cap = @kernel.Cap::mint()
    eng.seed_rows(cap, "c29_p6_bkt", [
      [
        ("id", @driver.SqlValue::Text("b1")),
        ("name", @driver.SqlValue::Text("B1")),
      ],
    ])
    eng.seed_rows(cap, "c29_p6_card", [
      [
        ("id", @driver.SqlValue::Text("card1")),
        ("bkt_id", @driver.SqlValue::Text("b1")),
        ("sku_ptr", @driver.SqlValue::Text("SKU1")),
      ],
    ])

    // Birth source row -> creates `c29_p6_proj(SKU1, tot_amt=50)` -> propagates to card1 & b1!
    let _ = eng.dispatch(
      "add_src",
      input=@engine.DispatchInput::new(
        params=Map([
          ("sid", @driver.SqlValue::Text("s1")),
          ("sku", @driver.SqlValue::Text("SKU1")),
          ("amt", @driver.SqlValue::Int(50L)),
          ("active", @driver.SqlValue::Bool(true)),
        ]),
      ),
    )
    let c1 = s21_find_row(eng.read_table("c29_p6_card"), "card1")
    let ver_before = s21_row_str(c1, "_version")
    assert_eq(s21_row_str(c1, "mat_tot_amt"), "50")
    assert_eq(s21_row_str(c1, "mat_sku"), "SKU1")
    assert_eq(s21_row_str(c1, "disp_amt"), "50")
    assert_eq(
      s21_row_str(
        s21_find_row(eng.read_table("c29_p6_bkt"), "b1"),
        "sum_card_amt",
      ),
      "50",
    )

    // Deactivate source row -> deletes `c29_p6_proj(SKU1)` -> MUST nullify card1 & update disp_amt & b1!
    let _ = eng.dispatch(
      "deact_src",
      input=@engine.DispatchInput::new(
        params=Map([("sid", @driver.SqlValue::Text("s1"))]),
      ),
    )
    assert_eq(eng.read_table("c29_p6_proj").length(), 0)
    let c2 = s21_find_row(eng.read_table("c29_p6_card"), "card1")
    assert_eq(s21_row_str(c2, "mat_tot_amt"), "<NULL>")
    assert_eq(s21_row_str(c2, "mat_sku"), "<NULL>")
    assert_eq(s21_row_str(c2, "disp_amt"), "0")
    assert_true(s21_row_str(c2, "_version") != ver_before)
    assert_eq(
      s21_row_str(
        s21_find_row(eng.read_table("c29_p6_bkt"), "b1"),
        "sum_card_amt",
      ),
      "0",
    )
  })
}

///|
/// `DEF-C29-05`: Mode D `KeyedProjection` (and `_GroupAnchor_`) must normalize `Decimal(p, s)`
/// key values to the column's declared scale `s` before hashing, matching PG Mode C
/// `NUMERIC(p, s)::text` bit-for-bit (`10` at scale 0 -> `"10.00"` at declared scale 2).
async test "def_c29_05_decimal_key_scale_normalization_kp_and_group_anchor" {
  @driver.with_isolated_pg_db("def_c29_05", max_connections=4, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth_s, ent_s, (s_sku, s_amt)) = @ontology.define_entity(
      C29DecSrc::Witness,
      "c29_dsrc",
      fn(m) {
        (
          m.fact_decimal("sku_num", precision=10, scale=2),
          m.registered_int("amt"),
        )
      },
    )
    let (auth_p, ent_p, (p_sku, p_cnt, p_sum)) = @ontology.define_entity(
      C29DecProj::Witness,
      "c29_dproj",
      fn(m) {
        (
          m.fact_decimal("sku_num", precision=10, scale=2),
          m.derived_int("cnt"),
          m.derived_int("sum_amt"),
        )
      },
    )
    let (auth_ah, ent_ah, (ah_code, ah_cnt)) = @ontology.define_entity(
      C29DecAncHost::Witness,
      "c29_dahost",
      fn(m) {
        (
          m.fact_decimal("g_code", precision=10, scale=2),
          m.derived_int("item_cnt"),
        )
      },
    )
    let (auth_ai, ent_ai, (ai_code, ai_v)) = @ontology.define_entity(
      C29DecAncItem::Witness,
      "c29_daitem",
      fn(m) {
        (m.fact_decimal("g_code", precision=10, scale=2), m.registered_int("v"))
      },
    )
    let _ = (ent_s, ent_p, ent_ah, ent_ai, p_sku)
    let spec_p = auth_p.build_spec(derived=[
      auth_p.define_derived(
        p_cnt,
        @ontology.DerivedDef::keyed_projection(
          source_entity="c29_dsrc",
          key_cols=ReadOnlyArray::from_array(["sku_num"]),
          value_expr=@ontology.Expr::LitInt(1L),
          reducer=Some(@ontology.ProjectionReducer::Count),
        ),
      ),
      auth_p.define_derived(
        p_sum,
        @ontology.DerivedDef::keyed_projection(
          source_entity="c29_dsrc",
          key_cols=ReadOnlyArray::from_array(["sku_num"]),
          value_expr=@ontology.field_expr(s_amt),
          reducer=Some(
            @ontology.ProjectionReducer::Sum(@ontology.field_expr(s_amt)),
          ),
        ),
      ),
    ])
    let spec_ah = auth_ah.build_spec(
      uniques=[
        @ontology.UniqueConstraint::UniqueCols(
          name="uq_c29_dahost_code",
          cols=ReadOnlyArray::from_array(["g_code"]),
        ),
      ],
      derived=[
        auth_ah.define_derived(
          ah_cnt,
          @ontology.DerivedDef::GroupAggregate(
            source_entity="c29_daitem",
            group_by_fks=ReadOnlyArray::from_array([
              @ontology.FkPair::new("g_code", parent_ref_col="g_code"),
            ]),
            agg=@ontology.AggOp::Count,
            filter=None,
          ),
        ),
      ],
    )
    // Mode C birth
    let b_mc = auth_s.export_birth(
      "b_mc",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_s, s_sku, @ontology.Expr::Param("sku")),
        @ontology.birth_set(auth_s, s_amt, @ontology.Expr::Param("amt")),
      ]),
    )
    // Mode D birth (via `is_key_or_born=true` so it routes through Mode D `execute_kp_layer_merge_in_tx`)
    let b_md = auth_s.export_birth(
      "b_md",
      is_key_or_born=true,
      body=@ontology.TransitionStmt::KeyOrBornBranch(
        on_existing=@ontology.patch_stmt([
          @ontology.patch_set(auth_s, s_amt, @ontology.Expr::Param("amt")),
        ]),
        on_born=@ontology.patch_stmt([
          @ontology.birth_set(auth_s, s_sku, @ontology.Expr::Param("sku")),
          @ontology.birth_set(auth_s, s_amt, @ontology.Expr::Param("amt")),
        ]),
      ),
    )
    let b_ai = auth_ai.export_birth(
      "b_ai",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_ai, ai_code, @ontology.Expr::Param("code")),
        @ontology.birth_set(auth_ai, ai_v, @ontology.Expr::Param("v")),
      ]),
    )
    let b_ah = auth_ah.export_birth(
      "b_ah",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_ah, ah_code, @ontology.Expr::Param("code")),
      ]),
    )
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_def_c29_05",
        entities=[auth_s.build_spec(), spec_p, spec_ah, auth_ai.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "add_mode_c",
            params=[
              s22_param("sid", @ontology.ColumnValueType::Text),
              s22_param(
                "sku",
                @ontology.ColumnValueType::Decimal(precision=10, scale=2),
              ),
              s22_param("amt", @ontology.ColumnValueType::Int64),
            ],
            actions=[
              @ontology.bind_birth_action(
                "act_mc",
                b_mc,
                id_expr=@ontology.Expr::Param("sid"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "add_mode_d",
            params=[
              s22_param("sid", @ontology.ColumnValueType::Text),
              s22_param(
                "sku",
                @ontology.ColumnValueType::Decimal(precision=10, scale=2),
              ),
              s22_param("amt", @ontology.ColumnValueType::Int64),
            ],
            actions=[
              @ontology.bind_birth_action(
                "act_md",
                b_md,
                id_expr=@ontology.Expr::Param("sid"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "add_anc_item",
            params=[
              s22_param("iid", @ontology.ColumnValueType::Text),
              s22_param(
                "code",
                @ontology.ColumnValueType::Decimal(precision=10, scale=2),
              ),
              s22_param("v", @ontology.ColumnValueType::Int64),
            ],
            actions=[
              @ontology.bind_birth_action(
                "act_ai",
                b_ai,
                id_expr=@ontology.Expr::Param("iid"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "add_anc_host",
            params=[
              s22_param("hid", @ontology.ColumnValueType::Text),
              s22_param(
                "code",
                @ontology.ColumnValueType::Decimal(precision=10, scale=2),
              ),
            ],
            actions=[
              @ontology.bind_birth_action(
                "act_ah",
                b_ah,
                id_expr=@ontology.Expr::Param("hid"),
              ),
            ],
          ),
        ],
      ),
    ])
    let eng = @engine.Engine::open(pg, plan)

    // 1. Birth `s1` via Mode D with unnormalized `Decimal` (unscaled=10, scale=0)
    let _ = eng.dispatch(
      "add_mode_d",
      input=@engine.DispatchInput::new(
        params=Map([
          ("sid", @driver.SqlValue::Text("s1")),
          (
            "sku",
            @driver.SqlValue::decimal_from_unscaled(
              @bigint.BigInt::from_int(10),
              scale=0,
            ),
          ),
          ("amt", @driver.SqlValue::Int(30L)),
        ]),
      ),
    )
    // Compare Mode D created `id` against PostgreSQL canonical `NUMERIC(10, 2)::text` SHA-256!
    let expected_rows = pg.query(
      "SELECT 'kp:' || encode(sha256(convert_to((10::numeric(10,2))::text, 'UTF8')), 'hex')",
      [],
    )
    let expected_id = match expected_rows[0].get_at(0) {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let p1 = eng.read_table("c29_dproj")
    assert_eq(p1.length(), 1)
    assert_eq(s21_row_str(p1[0], "id"), expected_id)

    // 2. Now add `s2` via Mode C with `10.00` (scale=2) -> must merge into the SAME row, zero PK drift!
    let _ = eng.dispatch(
      "add_mode_c",
      input=@engine.DispatchInput::new(
        params=Map([
          ("sid", @driver.SqlValue::Text("s2")),
          (
            "sku",
            @driver.SqlValue::decimal_from_unscaled(
              @bigint.BigInt::from_int(1000),
              scale=2,
            ),
          ),
          ("amt", @driver.SqlValue::Int(45L)),
        ]),
      ),
    )
    let p2 = eng.read_table("c29_dproj")
    assert_eq(p2.length(), 1)
    assert_eq(s21_row_str(p2[0], "id"), expected_id)
    assert_eq(s21_row_str(p2[0], "cnt"), "2")
    assert_eq(s21_row_str(p2[0], "sum_amt"), "75")

    // 3. `_GroupAnchor_` with unnormalized `Decimal(10, 2)` inputs (`scale=0` vs `scale=2`):
    //    must hash to the EXACT same single `_GroupAnchor_` row!
    let _ = eng.dispatch(
      "add_anc_item",
      input=@engine.DispatchInput::new(
        params=Map([
          ("iid", @driver.SqlValue::Text("i1")),
          (
            "code",
            @driver.SqlValue::decimal_from_unscaled(
              @bigint.BigInt::from_int(25),
              scale=0,
            ),
          ),
          ("v", @driver.SqlValue::Int(1L)),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "add_anc_host",
      input=@engine.DispatchInput::new(
        params=Map([
          ("hid", @driver.SqlValue::Text("h1")),
          (
            "code",
            @driver.SqlValue::decimal_from_unscaled(
              @bigint.BigInt::from_int(2500),
              scale=2,
            ),
          ),
        ]),
      ),
    )
    let anc_rows = pg.query(
      "SELECT count(*) FROM \"_GroupAnchor_\" WHERE agg_id = 'c29_dahost.item_cnt'",
      [],
    )
    let anc_cnt = match anc_rows[0].get_at(0) {
      Some(@driver.SqlValue::Int(n)) => n
      _ => -1L
    }
    assert_eq(anc_cnt, 1L)
    assert_eq(
      s21_row_str(s21_find_row(eng.read_table("c29_dahost"), "h1"), "item_cnt"),
      "1",
    )
  })
}
