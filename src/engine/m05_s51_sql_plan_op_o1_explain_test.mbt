///|
/// `M-05 / S5.1` Exhaustive `SqlPlanOp::op_tag` 56/56 Real-Execution, `O(1)` Scale-Constancy
/// ($N, M \in \{1, 20, 1000\}$), and 5,000-Row PG 18.7 `EXPLAIN (COSTS OFF)` (`default` &
/// `force_generic_plan`) `0 Seq Scan` Full Contract Suite (Core Goal 2, Class B).
///
/// Hard assertions verified on real PostgreSQL 18.7 (`native` + `js`):
/// 1. 100% (`56/56`, `unexecuted_tags == []`) of `@sql_compiler.all_plan_op_tags()` are
///    genuinely executed against PostgreSQL 18.7 via `Engine::executed_op_tags()`;
/// 2. Every write, IVM, fold, mixed-publish, WAR-CTE, Rule-6, deferred-constraint, idempotency,
///    read/cursor/group-by/nearest, outbox, timer, receipt, external-process, and erasure
///    benchmark maintains strictly constant `tx_attempts`, `committed_tx`, `sql_count`,
///    `total_bound_params`, and `normalized_sql_templates` across `M, N in {1, 20, 1000}`;
/// 3. Every queryable benchmark SQL statement executes with strict `0 Seq Scan` under PG 18.7
///    `EXPLAIN (COSTS OFF)` (both `default` and `SET LOCAL plan_cache_mode = force_generic_plan`)
///    against `>= 5,000`-row `ANALYZE`d tables (`EnforceDeferredConstraintsTag` utility
///    `SET CONSTRAINTS ALL IMMEDIATE` verified for constant execution & real tag coverage).

///|
priv enum Op55Parent {
  Witness
}

///|
priv enum Op55Target {
  Witness
}

///|
priv enum Op55Child {
  Witness
}

///|
priv enum Op55Kp {
  Witness
}

///|
priv enum Op55FHost {
  Witness
}

///|
priv enum Op55FItem {
  Witness
}

///|
priv enum Op55FKp {
  Witness
}

///|
priv enum Op55DiaRoot {
  Witness
}

///|
priv enum Op55DiaMid {
  Witness
}

///|
priv enum Op55DiaSink {
  Witness
}

///|
priv enum Op55WarA {
  Witness
}

///|
priv enum Op55WarB {
  Witness
}

///|
priv enum Op55Mix {
  Witness
}

///|
priv enum Op55SccA {
  Witness
}

///|
priv enum Op55SccB {
  Witness
}

///|
priv enum Op55Doc {
  Witness
}

///|
priv enum Op55Subj {
  Witness
}

///|
fn op55_merge_tags(
  dst : Map[@sql_compiler.PlanOpTag, Bool],
  eng : @engine.Engine,
) -> Unit {
  for tag in eng.executed_op_tags() {
    dst[tag] = true
  }
}

///|
fn op55_assert_const_metrics(
  label : String,
  m1 : @driver.SqlCountSnapshot,
  m20 : @driver.SqlCountSnapshot,
  m1000 : @driver.SqlCountSnapshot,
  expected_tx~ : Int32,
) -> Unit raise Error {
  if m1.tx_attempts != expected_tx ||
    m20.tx_attempts != expected_tx ||
    m1000.tx_attempts != expected_tx {
    fail(
      "[\{label}] tx_attempts mismatch: expected=\{expected_tx}, got 1=\{m1.tx_attempts}, 20=\{m20.tx_attempts}, 1000=\{m1000.tx_attempts}",
    )
  }
  if m1.committed_tx != expected_tx ||
    m20.committed_tx != expected_tx ||
    m1000.committed_tx != expected_tx {
    fail(
      "[\{label}] committed_tx mismatch: expected=\{expected_tx}, got 1=\{m1.committed_tx}, 20=\{m20.committed_tx}, 1000=\{m1000.committed_tx}",
    )
  }
  if m1.sql_count != m20.sql_count || m20.sql_count != m1000.sql_count {
    fail(
      "[\{label}] sql_count not O(1): 1=\{m1.sql_count}, 20=\{m20.sql_count}, 1000=\{m1000.sql_count}",
    )
  }
  if m1.total_bound_params != m20.total_bound_params ||
    m20.total_bound_params != m1000.total_bound_params {
    fail(
      "[\{label}] total_bound_params not O(1): 1=\{m1.total_bound_params}, 20=\{m20.total_bound_params}, 1000=\{m1000.total_bound_params}",
    )
  }
  if m1.normalized_sql_templates != m20.normalized_sql_templates ||
    m20.normalized_sql_templates != m1000.normalized_sql_templates {
    fail("[\{label}] normalized_sql_templates drifted across M in {1,20,1000}")
  }
}

///|
async fn op55_assert_explain_zero_seq_scan(
  pg : &@driver.DatabaseDriver,
  label : String,
  captured : Array[(String, Array[@driver.SqlValue])],
) -> Unit raise Error {
  for mode in ["default", "force_generic_plan"] {
    let etx = pg.begin_transaction(@driver.IsolationLevel::ReadCommitted)
    if mode == "force_generic_plan" {
      let _ = etx.execute("SET LOCAL plan_cache_mode = force_generic_plan", [])
    }
    for entry in captured {
      let sql = entry.0
      let params = entry.1
      // Skip ONLY PostgreSQL utility commands (`SET ...`, `SHOW ...`, `CREATE ...`) which
      // PG `EXPLAIN` does not accept; EVERY table (including `"_FoldStage_*"` and
      // `"_DispatchReached_"`) is seeded with >= 5,000 rows and strictly checked for 0 Seq Scan!
      if sql.has_prefix("SET ") ||
        sql.has_prefix("SHOW ") ||
        sql.has_prefix("CREATE ") ||
        sql.has_prefix("LOCK TABLE ") {
        continue
      }
      let ex_rows = etx.query("EXPLAIN (COSTS OFF) " + sql, params)
      let pbuf = StringBuilder()
      for r in ex_rows {
        match r.get_at(0) {
          Some(@driver.SqlValue::Text(line)) => pbuf.write_string(line + "\n")
          _ => ()
        }
      }
      let plan_str = pbuf.to_string()
      if plan_str.contains("Seq Scan") {
        pg.rollback(etx) catch {
          _ => ()
        }
        fail(
          "[\{label} / \{mode}] unexpected Seq Scan!\nSQL: \{sql}\nPLAN:\n\{plan_str}",
        )
      }
    }
    pg.rollback(etx) catch {
      _ => ()
    }
  }
}

///|
async test "m05_s51_sql_plan_op_55_of_55_o1_scale_and_5k_explain_zero_seq_scan" {
  @driver.with_isolated_pg_db("m05_s51_op55", max_connections=4, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let executed_all : Map[@sql_compiler.PlanOpTag, Bool] = Map([])
    let explain_corpus : Array[
      (String, Array[(String, Array[@driver.SqlValue])]),
    ] = []

    // =========================================================================
    // SCHEMA A: Mode C, Mode D, ALL IVM (Count/Sum, GroupAnchor, SameRowScalar,
    //           Lookup Direct/TargetAnchor/Reverse, Extremum, KeyedProjection
    //           Merge/DeleteZero), Gate, Rule-6, DeferredConstraints, Idempotency,
    //           OrderedLateralLock, AdvisoryFairnessGate
    // =========================================================================
    let (auth_t, ent_t, t_lbl) = @ontology.define_entity(
      Op55Target::Witness,
      "op55_tgt",
      fn(m) { m.registered_string("lbl") },
    )
    let (
      auth_p,
      ent_p,
      (p_grp, p_st, p_utag, p_cnt, p_nat_cnt, p_avail, p_latest),
    ) = @ontology.define_entity(Op55Parent::Witness, "op55_parent", fn(m) {
      (
        m.fact_string("grp_k"),
        m.state_col("state", states=["open", "gated", "closed"], initial_states=[
          "open",
        ]),
        m.registered_string("u_tag"),
        m.derived_int("cnt"),
        m.derived_int("nat_cnt"),
        m.derived_int("avail"),
        m.derived_int("latest_v", nullable=true),
      )
    })
    let (auth_c, _ec, (c_p, c_grp, c_t, c_st, c_ord, c_val, c_tlbl)) = @ontology.define_entity(
      Op55Child::Witness,
      "op55_child",
      fn(m) {
        (
          m.fact_ref(ent_p, "parent_id"),
          m.fact_string("grp_k"),
          m.registered_ref(ent_t, "tgt_id", nullable=true),
          m.state_col("state", states=["active", "done"], initial_states=[
            "active",
          ]),
          m.fact_int("ord_n"),
          m.registered_int("val_n"),
          m.derived_string("tgt_lbl", nullable=true),
        )
      },
    )
    let (auth_kp, _ekp, (_kp_k, kp_cnt)) = @ontology.define_entity(
      Op55Kp::Witness,
      "op55_kp",
      fn(m) { (m.fact_string("grp_k"), m.derived_int("k_cnt")) },
    )
    let (auth_fh, ent_fh, fh_cnt) = @ontology.define_entity(
      Op55FHost::Witness,
      "op55_fhost",
      fn(m) { m.derived_int("cnt") },
    )
    let (auth_fi, _efi, (fi_h, fi_grp, fi_val)) = @ontology.define_entity(
      Op55FItem::Witness,
      "op55_fitem",
      fn(m) {
        (
          m.fact_ref(ent_fh, "host_id"),
          m.fact_string("grp_k"),
          m.registered_int("val_n"),
        )
      },
    )
    let (auth_fkp, _efkp, (_fkp_k, fkp_cnt)) = @ontology.define_entity(
      Op55FKp::Witness,
      "op55_fkp",
      fn(m) { (m.fact_string("grp_k"), m.derived_int("k_cnt")) },
    )
    let (auth_dr, ent_dr, dr_st) = @ontology.define_entity(
      Op55DiaRoot::Witness,
      "op55_dr",
      fn(m) {
        m.state_col("state", states=["open", "closed"], initial_states=["open"])
      },
    )
    let (auth_dm, ent_dm, (dm_r, dm_st)) = @ontology.define_entity(
      Op55DiaMid::Witness,
      "op55_dm",
      fn(m) {
        (
          m.fact_ref(ent_dr, "root_id"),
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
        )
      },
    )
    let (auth_ds, _eds, (ds_r, ds_m, ds_st)) = @ontology.define_entity(
      Op55DiaSink::Witness,
      "op55_ds",
      fn(m) {
        (
          m.fact_ref(ent_dr, "root_id"),
          m.fact_ref(ent_dm, "mid_id"),
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
        )
      },
    )

    let bt = auth_t.export_birth(
      "bt",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_t, t_lbl, @ontology.Expr::Param("lbl")),
      ]),
    )
    let tt_upd = auth_t.export_transition(
      "tt_upd",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_t, t_lbl, @ontology.Expr::Param("lbl")),
      ]),
    )
    let bp = auth_p.export_birth(
      "bp",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_p, p_grp, @ontology.Expr::Param("grp_k")),
        @ontology.birth_state(auth_p, p_st, "open"),
        @ontology.birth_set(auth_p, p_utag, @ontology.Expr::Param("u_tag")),
      ]),
    )
    let tp_gate = auth_p.export_transition(
      "tp_gate",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_p, p_st, "gated"),
        @ontology.patch_set(auth_p, p_utag, @ontology.Expr::Param("u_tag")),
      ]),
    )
    let bc_batch = auth_c.export_birth(
      "bc_batch",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_c, c_p, @ontology.Expr::Param("parent_id")),
        @ontology.birth_set(auth_c, c_grp, @ontology.Expr::Param("grp_k")),
        @ontology.birth_set(auth_c, c_t, @ontology.Expr::Param("tgt_id")),
        @ontology.birth_state(auth_c, c_st, "active"),
        @ontology.birth_set(auth_c, c_ord, @ontology.Expr::ArgField("ord_n")),
        @ontology.birth_set(auth_c, c_val, @ontology.Expr::ArgField("val_n")),
      ]),
    )
    let tc_done = auth_c.export_transition(
      "tc_done",
      from_states=Some(["active"]),
      body=@ontology.patch_stmt([@ontology.patch_state(auth_c, c_st, "done")]),
    )
    let tc_del = auth_c.export_transition(
      "tc_del",
      body=@ontology.delete_stmt(auth_c),
    )
    // Mode D scoped batch fold on `op55_fitem` -> `FoldReadLocked` (Index Scan `0 Seq Scan`!) +
    // `FoldWriteBackWithChange` + `IvmCountSumDelta` (`op55_fhost.cnt`) + `IvmKeyedProjectionMerge` (`op55_fkp.k_cnt`)!
    let b_fh = auth_fh.export_birth("b_fh", body=@ontology.patch_stmt([]))
    let bc_fold = auth_fi.export_birth(
      "bc_fold",
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Lt,
          @ontology.Expr::ArgField("val_n"),
          @ontology.Expr::LitInt(0L),
        ),
        then_branch=@ontology.TransitionStmt::Refuse(
          code="NEG_VAL",
          branch_ordinal=0,
        ),
        else_branch=@ontology.patch_stmt([
          @ontology.birth_set(auth_fi, fi_h, @ontology.Expr::Param("host_id")),
          @ontology.birth_set(auth_fi, fi_grp, @ontology.Expr::Param("grp_k")),
          @ontology.birth_set(
            auth_fi,
            fi_val,
            @ontology.Expr::ArgField("val_n"),
          ),
        ]),
      ),
    )
    let bdr = auth_dr.export_birth(
      "bdr",
      body=@ontology.patch_stmt([@ontology.birth_state(auth_dr, dr_st, "open")]),
    )
    let tdr = auth_dr.export_transition(
      "tdr",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_dr, dr_st, "closed"),
      ]),
    )
    let bdm = auth_dm.export_birth(
      "bdm",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_dm, dm_r, @ontology.Expr::Param("root_id")),
        @ontology.birth_state(auth_dm, dm_st, "open"),
      ]),
    )
    let tdm = auth_dm.export_transition(
      "tdm",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_dm, dm_st, "closed"),
      ]),
    )
    let bds = auth_ds.export_birth(
      "bds",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_ds, ds_r, @ontology.Expr::Param("root_id")),
        @ontology.birth_set(auth_ds, ds_m, @ontology.Expr::Param("mid_id")),
        @ontology.birth_state(auth_ds, ds_st, "open"),
      ]),
    )
    let tds = auth_ds.export_shared_transition(
      "tds",
      from_states=Some(["open"]),
      transition_tag=Some("op55_sink_close"),
      reached_state=Some("closed"),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_ds, ds_st, "closed"),
      ]),
    )

    let plan_a = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_op55_a",
        entities=[
          auth_t.build_spec(),
          auth_p.build_spec(
            uniques=[
              // Immutable unique on `grp_k` for natural-key `GroupAggregate` (`GroupAnchorUpsertTag`)
              @ontology.UniqueConstraint::UniqueCols(
                name="uq_op55_parent_grpk",
                cols=ReadOnlyArray::from_array(["grp_k"]),
              ),
              // Mutable registered unique -> DEFERRABLE INITIALLY DEFERRED -> triggers EnforceDeferredConstraintsTag!
              @ontology.UniqueConstraint::UniqueCols(
                name="uq_op55_parent_utag",
                cols=ReadOnlyArray::from_array(["u_tag"]),
              ),
            ],
            derived=[
              auth_p.define_derived(
                p_cnt,
                @ontology.DerivedDef::GroupAggregate(
                  source_entity="op55_child",
                  group_by_fks=ReadOnlyArray::from_array([
                    @ontology.FkPair::new("parent_id"),
                  ]),
                  agg=@ontology.AggOp::Count,
                  filter=Some(
                    @ontology.Expr::Binary(
                      @ontology.BinaryOp::Eq,
                      @ontology.field_expr(c_st),
                      @ontology.Expr::LitString("active"),
                    ),
                  ),
                ),
              ),
              auth_p.define_derived(
                p_nat_cnt,
                @ontology.DerivedDef::GroupAggregate(
                  source_entity="op55_child",
                  group_by_fks=ReadOnlyArray::from_array([
                    @ontology.FkPair::new("grp_k", parent_ref_col="grp_k"),
                  ]),
                  agg=@ontology.AggOp::Count,
                  filter=None,
                ),
              ),
              auth_p.define_derived(
                p_avail,
                @ontology.DerivedDef::SameRowScalar(
                  expr=@ontology.Expr::Binary(
                    @ontology.BinaryOp::Sub,
                    @ontology.Expr::LitInt(10000L),
                    @ontology.field_expr(p_cnt),
                  ),
                ),
              ),
              auth_p.define_derived(
                p_latest,
                @ontology.DerivedDef::Extremum(
                  source_entity="op55_child",
                  group_by_fks=ReadOnlyArray::from_array([
                    @ontology.FkPair::new("parent_id"),
                  ]),
                  kind=@ontology.ExtremumKind::Latest,
                  order_col="ord_n",
                  value_col="val_n",
                  filter=Some(
                    @ontology.Expr::Binary(
                      @ontology.BinaryOp::Eq,
                      @ontology.field_expr(c_st),
                      @ontology.Expr::LitString("active"),
                    ),
                  ),
                ),
              ),
            ],
            gates=[
              auth_p.define_gate(
                "g_p_nonneg",
                entered_state="gated",
                refusal_code="NEG_CNT",
                predicate=@ontology.Expr::Binary(
                  @ontology.BinaryOp::Gte,
                  @ontology.field_expr(p_cnt),
                  @ontology.Expr::LitInt(0L),
                ),
              ),
            ],
          ),
          auth_c.build_spec(derived=[
            auth_c.define_derived(
              c_tlbl,
              @ontology.DerivedDef::Lookup(
                pointer_fk=@ontology.FkPair::new("tgt_id"),
                target_entity="op55_tgt",
                target_col="lbl",
              ),
            ),
          ]),
          auth_kp.build_spec(derived=[
            auth_kp.define_derived(
              kp_cnt,
              @ontology.DerivedDef::keyed_projection(
                source_entity="op55_child",
                key_cols=ReadOnlyArray::from_array(["grp_k"]),
                value_expr=@ontology.Expr::LitInt(1L),
                reducer=Some(@ontology.ProjectionReducer::Count),
                filter=Some(
                  @ontology.Expr::Binary(
                    @ontology.BinaryOp::Eq,
                    @ontology.field_expr(c_st),
                    @ontology.Expr::LitString("active"),
                  ),
                ),
              ),
            ),
          ]),
          auth_fh.build_spec(derived=[
            auth_fh.define_derived(
              fh_cnt,
              @ontology.DerivedDef::GroupAggregate(
                source_entity="op55_fitem",
                group_by_fks=ReadOnlyArray::from_array([
                  @ontology.FkPair::new("host_id"),
                ]),
                agg=@ontology.AggOp::Count,
                filter=None,
              ),
            ),
          ]),
          auth_fi.build_spec(),
          auth_fkp.build_spec(derived=[
            auth_fkp.define_derived(
              fkp_cnt,
              @ontology.DerivedDef::keyed_projection(
                source_entity="op55_fitem",
                key_cols=ReadOnlyArray::from_array(["grp_k"]),
                value_expr=@ontology.Expr::LitInt(1L),
                reducer=Some(@ontology.ProjectionReducer::Count),
              ),
            ),
          ]),
          auth_dr.build_spec(),
          auth_dm.build_spec(),
          auth_ds.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "mk_tgt",
            params=[
              deact_param("id", @ontology.ColumnValueType::Text),
              deact_param("lbl", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "amt",
                bt,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "upd_tgt",
            params=[
              deact_param("id", @ontology.ColumnValueType::Text),
              deact_param("lbl", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_action(
                "aut",
                tt_upd,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "mk_parent",
            params=[
              deact_param("id", @ontology.ColumnValueType::Text),
              deact_param("grp_k", @ontology.ColumnValueType::Text),
              deact_param("u_tag", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "amp",
                bp,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "gate_parent",
            params=[
              deact_param("id", @ontology.ColumnValueType::Text),
              deact_param("u_tag", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_action(
                "agp",
                tp_gate,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "birth_children_set",
            params=[
              deact_param("parent_id", @ontology.ColumnValueType::Text),
              deact_param("grp_k", @ontology.ColumnValueType::Text),
              deact_param("tgt_id", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "abcs",
                bc_batch,
                id_expr=@ontology.Expr::ArgField("cid"),
                is_batch=true,
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "mk_fhost",
            params=[deact_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_birth_action(
                "amfh",
                b_fh,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "birth_children_fold",
            params=[
              deact_param("host_id", @ontology.ColumnValueType::Text),
              deact_param("grp_k", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "abcf",
                bc_fold,
                id_expr=@ontology.Expr::ArgField("cid"),
                is_batch=true,
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "complete_children",
            params=[deact_param("parent_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "acc",
                tc_done,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="parent_id",
                  scalar=@ontology.ScalarRef::ParamScalar("parent_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "delete_children",
            params=[deact_param("parent_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "adc",
                tc_del,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="parent_id",
                  scalar=@ontology.ScalarRef::ParamScalar("parent_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "mk_dia",
            params=[
              deact_param("root_id", @ontology.ColumnValueType::Text),
              deact_param("mid_id", @ontology.ColumnValueType::Text),
              deact_param("sink_id", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "adr",
                bdr,
                id_expr=@ontology.Expr::Param("root_id"),
              ),
              @ontology.bind_birth_action(
                "adm",
                bdm,
                id_expr=@ontology.Expr::Param("mid_id"),
              ),
              @ontology.bind_birth_action(
                "ads",
                bds,
                id_expr=@ontology.Expr::Param("sink_id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "close_dia",
            params=[deact_param("root_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "acd",
                tdr,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("root_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
        cascade_rules=[
          @ontology.bind_transition_on_enter(
            "r_dr_dm",
            ent_dr,
            cause_state="closed",
            tdm,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="root_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
          @ontology.bind_shared_transition_on_enter(
            "r_dr_ds",
            ent_dr,
            cause_state="closed",
            tds,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="root_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
          @ontology.bind_shared_transition_on_enter(
            "r_dm_ds",
            ent_dm,
            cause_state="closed",
            tds,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="mid_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
        ],
      ),
    ])

    let cap_a : DeactLiveCaptureDriver = {
      inner: pg,
      captured: [],
      tx_map: Map([]),
    }
    let cnt_a = @driver.CountingDriver::new(cap_a)
    let eng_a = @engine.Engine::open(cnt_a, plan_a)
    eng_a.reset_executed_op_tags()

    let _ = eng_a.dispatch(
      "mk_tgt",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("t1")),
          ("lbl", @driver.SqlValue::Text("L0")),
        ]),
      ),
    )

    // Measure M in {1, 20, 1000} for Mode C batch birth, Mode C set complete, Mode D fold birth,
    // reverse Lookup, gate + deferred constraint, and Rule-6 diamond!
    let set_birth_snaps : Array[@driver.SqlCountSnapshot] = []
    let set_upd_snaps : Array[@driver.SqlCountSnapshot] = []
    let set_del_snaps : Array[@driver.SqlCountSnapshot] = []
    let fold_birth_snaps : Array[@driver.SqlCountSnapshot] = []
    let rev_lookup_snaps : Array[@driver.SqlCountSnapshot] = []
    let gate_def_snaps : Array[@driver.SqlCountSnapshot] = []
    let dia_snaps : Array[@driver.SqlCountSnapshot] = []

    for m_size in [1, 20, 1000] {
      let pid_set = "p_set_\{m_size}"
      let grp_set = "g_set_\{m_size}"
      let _ = eng_a.dispatch(
        "mk_parent",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text(pid_set)),
            ("grp_k", @driver.SqlValue::Text(grp_set)),
            ("u_tag", @driver.SqlValue::Text("ut_set_\{m_size}")),
          ]),
        ),
      )
      let items_set : Array[Map[String, @driver.SqlValue]] = []
      for i = 0; i < m_size; i = i + 1 {
        items_set.push(
          Map([
            ("cid", @driver.SqlValue::Text("cs_\{m_size}_\{i}")),
            ("ord_n", @driver.SqlValue::Int(i.to_int64())),
            ("val_n", @driver.SqlValue::Int((i + 1).to_int64())),
          ]),
        )
      }
      cnt_a.reset()
      let _ = eng_a.dispatch(
        "birth_children_set",
        input=@engine.DispatchInput::new(
          params=Map([
            ("parent_id", @driver.SqlValue::Text(pid_set)),
            ("grp_k", @driver.SqlValue::Text(grp_set)),
            ("tgt_id", @driver.SqlValue::Text("t1")),
          ]),
          batch_items=Map([("abcs", items_set)]),
        ),
      )
      set_birth_snaps.push(cnt_a.snapshot())

      // Mode C reverse Lookup (`IvmLookupReverseRefresh`)
      cnt_a.reset()
      let _ = eng_a.dispatch(
        "upd_tgt",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("t1")),
            ("lbl", @driver.SqlValue::Text("L_\{m_size}")),
          ]),
        ),
      )
      rev_lookup_snaps.push(cnt_a.snapshot())

      // Mode C set update (`OrderedLateralLock` + `SetUpdateWithChange` + `IvmKeyedProjectionDeleteZero`)
      cnt_a.reset()
      let _ = eng_a.dispatch(
        "complete_children",
        input=@engine.DispatchInput::new(
          params=Map([("parent_id", @driver.SqlValue::Text(pid_set))]),
        ),
      )
      set_upd_snaps.push(cnt_a.snapshot())

      // Gate + Deferred constraint + IdempotencyLookup/Record
      cnt_a.reset()
      let _ = eng_a.dispatch(
        "gate_parent",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text(pid_set)),
            ("u_tag", @driver.SqlValue::Text("ut_gated_\{m_size}")),
          ]),
          idempotency_key=Some("ik_gate_\{m_size}"),
        ),
      )
      gate_def_snaps.push(cnt_a.snapshot())

      // Mode C set delete (`OrderedLateralLock(FOR UPDATE)` + `SetDeleteWithChange` + IVM decrement)
      cnt_a.reset()
      let _ = eng_a.dispatch(
        "delete_children",
        input=@engine.DispatchInput::new(
          params=Map([("parent_id", @driver.SqlValue::Text(pid_set))]),
        ),
      )
      set_del_snaps.push(cnt_a.snapshot())

      // Mode D fold birth (`FoldReadLocked` + `FoldWriteBackWithChange` + `IvmCountSumDelta` + `IvmKeyedProjectionMerge`)
      let pid_fold = "fh_fold_\{m_size}"
      let grp_fold = "g_fold_\{m_size}"
      let _ = eng_a.dispatch(
        "mk_fhost",
        input=@engine.DispatchInput::new(
          params=Map([("id", @driver.SqlValue::Text(pid_fold))]),
        ),
      )
      let items_fold : Array[Map[String, @driver.SqlValue]] = []
      for i = 0; i < m_size; i = i + 1 {
        items_fold.push(
          Map([
            ("cid", @driver.SqlValue::Text("cf_\{m_size}_\{i}")),
            ("val_n", @driver.SqlValue::Int((i + 1).to_int64())),
          ]),
        )
      }
      cnt_a.reset()
      let _ = eng_a.dispatch(
        "birth_children_fold",
        input=@engine.DispatchInput::new(
          params=Map([
            ("host_id", @driver.SqlValue::Text(pid_fold)),
            ("grp_k", @driver.SqlValue::Text(grp_fold)),
          ]),
          batch_items=Map([("abcf", items_fold)]),
        ),
      )
      fold_birth_snaps.push(cnt_a.snapshot())

      // Rule-6 diamond (`RecordReachedCause` + `CleanupDispatchReached`)
      let dr_id = "dr_\{m_size}"
      let _ = eng_a.dispatch(
        "mk_dia",
        input=@engine.DispatchInput::new(
          params=Map([
            ("root_id", @driver.SqlValue::Text(dr_id)),
            ("mid_id", @driver.SqlValue::Text("dm_\{m_size}")),
            ("sink_id", @driver.SqlValue::Text("ds_\{m_size}")),
          ]),
        ),
      )
      cnt_a.reset()
      let _ = eng_a.dispatch(
        "close_dia",
        input=@engine.DispatchInput::new(
          params=Map([("root_id", @driver.SqlValue::Text(dr_id))]),
        ),
      )
      dia_snaps.push(cnt_a.snapshot())
    }
    op55_assert_const_metrics(
      "ModeC_SetBirth",
      set_birth_snaps[0],
      set_birth_snaps[1],
      set_birth_snaps[2],
      expected_tx=1,
    )
    op55_assert_const_metrics(
      "ModeC_SetUpdate",
      set_upd_snaps[0],
      set_upd_snaps[1],
      set_upd_snaps[2],
      expected_tx=1,
    )
    op55_assert_const_metrics(
      "ModeC_SetDelete",
      set_del_snaps[0],
      set_del_snaps[1],
      set_del_snaps[2],
      expected_tx=1,
    )
    op55_assert_const_metrics(
      "ModeD_FoldBirth",
      fold_birth_snaps[0],
      fold_birth_snaps[1],
      fold_birth_snaps[2],
      expected_tx=1,
    )
    op55_assert_const_metrics(
      "ReverseLookup",
      rev_lookup_snaps[0],
      rev_lookup_snaps[1],
      rev_lookup_snaps[2],
      expected_tx=1,
    )
    op55_assert_const_metrics(
      "Gate_Deferred_Idempotency",
      gate_def_snaps[0],
      gate_def_snaps[1],
      gate_def_snaps[2],
      expected_tx=1,
    )
    op55_assert_const_metrics(
      "Rule6_Diamond",
      dia_snaps[0],
      dia_snaps[1],
      dia_snaps[2],
      expected_tx=1,
    )

    // Execute AdvisoryFairnessGateTag explicitly
    let cnt_a_drv : &@driver.DatabaseDriver = cnt_a
    let tx_fg = cnt_a_drv.begin_transaction(
      @driver.IsolationLevel::ReadCommitted,
    )
    eng_a.acquire_fairness_gate(
      @kernel.Cap::mint(),
      tx_fg,
      55001L,
      exclusive=true,
    )
    cnt_a_drv.commit(tx_fg)
    op55_merge_tags(executed_all, eng_a)

    // =========================================================================
    // SCHEMA B: CrossTableWarSiblingCte, Mode B (FoldStageUpsert +
    //           MixedFoldSetSinglePublish), and TableGateLock
    // =========================================================================
    let (auth_wa, _ewa, wa_v) = @ontology.define_entity(
      Op55WarA::Witness,
      "op55_war_a",
      fn(m) { m.registered_int("v") },
    )
    let (auth_wb, _ewb, wb_v) = @ontology.define_entity(
      Op55WarB::Witness,
      "op55_war_b",
      fn(m) { m.registered_int("v") },
    )
    let (auth_mx, _emx, (mx_grp, mx_a, mx_b)) = @ontology.define_entity(
      Op55Mix::Witness,
      "op55_mix",
      fn(m) {
        (
          m.fact_string("grp"),
          m.registered_int("a_val"),
          m.registered_int("b_val"),
        )
      },
    )
    let (auth_sa, ent_sa, (sa_lbl, sa_b, sa_blbl)) = @ontology.define_entity(
      Op55SccA::Witness,
      "op55_scc_a",
      fn(m) {
        (
          m.registered_string("lbl"),
          m.registered_string("b_id", nullable=true),
          m.derived_string("b_lbl", nullable=true),
        )
      },
    )
    let (auth_sb, _esb, (sb_lbl, sb_a, sb_albl)) = @ontology.define_entity(
      Op55SccB::Witness,
      "op55_scc_b",
      fn(m) {
        (
          m.registered_string("lbl"),
          m.registered_ref(ent_sa, "a_id", nullable=true),
          m.derived_string("a_lbl", nullable=true),
        )
      },
    )
    let b_wa = auth_wa.export_birth(
      "b_wa",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_wa, wa_v, @ontology.Expr::Param("v")),
      ]),
    )
    let t_wa_swap = auth_wa.export_transition(
      "t_wa_swap",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth_wa,
          wa_v,
          @ontology.Expr::EntityCol(
            entity="op55_war_b",
            row_id_expr=@ontology.Expr::LitString("wb0"),
            col="v",
          ),
        ),
      ]),
    )
    let b_wb = auth_wb.export_birth(
      "b_wb",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_wb, wb_v, @ontology.Expr::Param("v")),
      ]),
    )
    let t_wb_swap = auth_wb.export_transition(
      "t_wb_swap",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth_wb,
          wb_v,
          @ontology.Expr::EntityCol(
            entity="op55_war_a",
            row_id_expr=@ontology.Expr::LitString("wa0"),
            col="v",
          ),
        ),
      ]),
    )
    let b_mx = auth_mx.export_birth(
      "b_mx",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_mx, mx_grp, @ontology.Expr::Param("grp")),
        @ontology.birth_set(auth_mx, mx_a, @ontology.Expr::LitInt(0L)),
        @ontology.birth_set(auth_mx, mx_b, @ontology.Expr::LitInt(0L)),
      ]),
    )
    let t_mx_fold1 = auth_mx.export_transition(
      "t_mx_fold1",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth_mx,
          mx_a,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.field_expr(mx_a),
            @ontology.Expr::LitInt(1L),
          ),
        ),
      ]),
    )
    let t_mx_fold2 = auth_mx.export_transition(
      "t_mx_fold2",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth_mx,
          mx_a,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.field_expr(mx_a),
            @ontology.Expr::LitInt(2L),
          ),
        ),
      ]),
    )
    let t_mx_set = auth_mx.export_transition(
      "t_mx_set",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_mx, mx_b, @ontology.Expr::Param("new_b")),
      ]),
    )
    let b_sa = auth_sa.export_birth(
      "b_sa",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_sa, sa_lbl, @ontology.Expr::Param("lbl")),
        @ontology.birth_set(auth_sa, sa_b, @ontology.Expr::LitNull),
      ]),
    )
    let t_sa = auth_sa.export_transition(
      "t_sa",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_sa, sa_lbl, @ontology.Expr::Param("lbl")),
        @ontology.patch_set(auth_sa, sa_b, @ontology.Expr::Param("b_id")),
      ]),
    )
    let b_sb = auth_sb.export_birth(
      "b_sb",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_sb, sb_lbl, @ontology.Expr::Param("lbl")),
        @ontology.birth_set(auth_sb, sb_a, @ontology.Expr::LitNull),
      ]),
    )

    let plan_b = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_op55_b",
        entities=[
          auth_wa.build_spec(),
          auth_wb.build_spec(),
          auth_mx.build_spec(),
          auth_sa.build_spec(derived=[
            auth_sa.define_derived(
              sa_blbl,
              @ontology.DerivedDef::Lookup(
                pointer_fk=@ontology.FkPair::new("b_id"),
                target_entity="op55_scc_b",
                target_col="lbl",
              ),
            ),
          ]),
          auth_sb.build_spec(derived=[
            auth_sb.define_derived(
              sb_albl,
              @ontology.DerivedDef::Lookup(
                pointer_fk=@ontology.FkPair::new("a_id"),
                target_entity="op55_scc_a",
                target_col="lbl",
              ),
            ),
          ]),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "mk_war",
            params=[deact_param("v", @ontology.ColumnValueType::Int64)],
            actions=[
              @ontology.bind_birth_action(
                "awa",
                b_wa,
                id_expr=@ontology.Expr::LitString("wa0"),
              ),
              @ontology.bind_birth_action(
                "awb",
                b_wb,
                id_expr=@ontology.Expr::LitString("wb0"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new("war_swap", actions=[
            @ontology.bind_action(
              "aswa",
              t_wa_swap,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="wa0"),
            ),
            @ontology.bind_action(
              "aswb",
              t_wb_swap,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="wb0"),
            ),
          ]),
          @ontology.InteractionDecl::new(
            "mk_mix_batch",
            params=[deact_param("grp", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_birth_action(
                "amxb",
                b_mx,
                id_expr=@ontology.Expr::ArgField("mid"),
                is_batch=true,
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "run_mixed_pub",
            params=[
              deact_param("grp", @ontology.ColumnValueType::Text),
              deact_param("new_b", @ontology.ColumnValueType::Int64),
            ],
            actions=[
              @ontology.bind_action(
                "af1",
                t_mx_fold1,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="grp",
                  scalar=@ontology.ScalarRef::ParamScalar("grp"),
                  extra_filter=None,
                ),
                order=Some(@ontology.OrderSpec::ConstOrder(1L)),
                binding_ordinal=1,
              ),
              @ontology.bind_action(
                "af2",
                t_mx_fold2,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="grp",
                  scalar=@ontology.ScalarRef::ParamScalar("grp"),
                  extra_filter=None,
                ),
                order=Some(@ontology.OrderSpec::ConstOrder(2L)),
                binding_ordinal=2,
              ),
              @ontology.bind_action(
                "aset",
                t_mx_set,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="grp",
                  scalar=@ontology.ScalarRef::ParamScalar("grp"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "mk_scc",
            params=[deact_param("lbl", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_birth_action(
                "as1",
                b_sa,
                id_expr=@ontology.Expr::LitString("sa0"),
              ),
              @ontology.bind_birth_action(
                "as2",
                b_sb,
                id_expr=@ontology.Expr::LitString("sb0"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "upd_scc_a",
            params=[
              deact_param("lbl", @ontology.ColumnValueType::Text),
              deact_param("b_id", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_action(
                "ausa",
                t_sa,
                match_spec=@ontology.MatchSpec::MatchConst(const_pk="sa0"),
              ),
            ],
          ),
        ],
      ),
    ])

    let cap_b : DeactLiveCaptureDriver = {
      inner: pg,
      captured: [],
      tx_map: Map([]),
    }
    let cnt_b = @driver.CountingDriver::new(cap_b)
    let eng_b = @engine.Engine::open(cnt_b, plan_b)
    eng_b.reset_executed_op_tags()
    let _ = eng_b.dispatch(
      "mk_war",
      input=@engine.DispatchInput::new(
        params=Map([("v", @driver.SqlValue::Int(10L))]),
      ),
    )
    let _ = eng_b.dispatch(
      "mk_scc",
      input=@engine.DispatchInput::new(
        params=Map([("lbl", @driver.SqlValue::Text("s0"))]),
      ),
    )

    let war_snaps : Array[@driver.SqlCountSnapshot] = []
    let mix_snaps : Array[@driver.SqlCountSnapshot] = []
    let scc_snaps : Array[@driver.SqlCountSnapshot] = []
    for m_size in [1, 20, 1000] {
      let mix_grp = "mg_\{m_size}"
      let mix_items : Array[Map[String, @driver.SqlValue]] = []
      for i = 0; i < m_size; i = i + 1 {
        mix_items.push(
          Map([("mid", @driver.SqlValue::Text("mx_\{m_size}_\{i}"))]),
        )
      }
      let _ = eng_b.dispatch(
        "mk_mix_batch",
        input=@engine.DispatchInput::new(
          params=Map([("grp", @driver.SqlValue::Text(mix_grp))]),
          batch_items=Map([("amxb", mix_items)]),
        ),
      )
      cnt_b.reset()
      let _ = eng_b.dispatch(
        "run_mixed_pub",
        input=@engine.DispatchInput::new(
          params=Map([
            ("grp", @driver.SqlValue::Text(mix_grp)),
            ("new_b", @driver.SqlValue::Int(77L)),
          ]),
        ),
      )
      mix_snaps.push(cnt_b.snapshot())

      cnt_b.reset()
      let _ = eng_b.dispatch("war_swap")
      war_snaps.push(cnt_b.snapshot())

      cnt_b.reset()
      let _ = eng_b.dispatch(
        "upd_scc_a",
        input=@engine.DispatchInput::new(
          params=Map([
            ("lbl", @driver.SqlValue::Text("s_\{m_size}")),
            ("b_id", @driver.SqlValue::Text("sb0")),
          ]),
        ),
      )
      scc_snaps.push(cnt_b.snapshot())
    }
    op55_assert_const_metrics(
      "CrossTableWarSiblingCte",
      war_snaps[0],
      war_snaps[1],
      war_snaps[2],
      expected_tx=1,
    )
    op55_assert_const_metrics(
      "ModeB_MixedFoldSetPublish",
      mix_snaps[0],
      mix_snaps[1],
      mix_snaps[2],
      expected_tx=1,
    )
    op55_assert_const_metrics(
      "TableGateLock",
      scc_snaps[0],
      scc_snaps[1],
      scc_snaps[2],
      expected_tx=1,
    )
    op55_merge_tags(executed_all, eng_b)

    // =========================================================================
    // SCHEMA C: ALL 5 Read Query Ops (`ReadQuerySelect`, `ReadQuerySeekCursor`,
    //           `ReadQueryGroupBy`, `ReadQueryNearestExact`, `ReadQueryNearestHnsw`)
    // =========================================================================
    let (auth_doc, _edoc, (doc_grp, doc_sc, doc_emb)) = @ontology.define_entity(
      Op55Doc::Witness,
      "op55_doc",
      fn(m) {
        (
          m.fact_string("grp"),
          m.fact_int("score"),
          m.registered_vector("emb", dims=3),
        )
      },
    )
    let plan_c = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_op55_c",
        entities=[
          auth_doc.build_spec(vector_indexes=[
            @ontology.VectorIndexDecl::new(
              name="idx_op55_doc_emb_cos",
              vector_col="emb",
              metric=@ontology.VectorMetric::Cosine,
            ),
          ]),
        ],
        queries=[
          @ontology.QuerySpec::new(
            name="q_select",
            entity="op55_doc",
            params=[deact_param("grp", @ontology.ColumnValueType::Text)],
            filter=Some(
              @ontology.query_where(
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.field_expr(doc_grp),
                  @ontology.Expr::Param("grp"),
                ),
              ),
            ),
            projections=[@ontology.project_field(doc_sc)],
            order_by=[("score", @ontology.SortDir::AscNullsFirst)],
            limit=Some(5),
          ),
          @ontology.QuerySpec::new(
            name="q_groupby",
            entity="op55_doc",
            params=[deact_param("grp", @ontology.ColumnValueType::Text)],
            filter=Some(
              @ontology.query_where(
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.field_expr(doc_grp),
                  @ontology.Expr::Param("grp"),
                ),
              ),
            ),
            group_by=["grp"],
            aggregates=[
              @ontology.QueryAggCol::new(
                output_name="doc_cnt",
                op=@ontology.QueryAggOp::CountAll,
              ),
            ],
          ),
          @ontology.QuerySpec::new(
            name="q_near_exact",
            entity="op55_doc",
            params=[deact_param("grp", @ontology.ColumnValueType::Text)],
            filter=Some(
              @ontology.query_where(
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.field_expr(doc_grp),
                  @ontology.Expr::Param("grp"),
                ),
              ),
            ),
            projections=[@ontology.project_field(doc_sc)],
            nearest=Some(
              @ontology.NearestSpec::new(
                vector_col="emb",
                metric=@ontology.VectorMetric::Cosine,
                limit=5,
                force_exact=true,
              ),
            ),
          ),
          @ontology.QuerySpec::new(
            name="q_near_hnsw",
            entity="op55_doc",
            projections=[@ontology.project_field(doc_sc)],
            nearest=Some(
              @ontology.NearestSpec::new(
                vector_col="emb",
                metric=@ontology.VectorMetric::Cosine,
                limit=5,
                force_exact=false,
              ),
            ),
          ),
        ],
      ),
    ])
    let cap_c : DeactLiveCaptureDriver = {
      inner: pg,
      captured: [],
      tx_map: Map([]),
    }
    let cnt_c = @driver.CountingDriver::new(cap_c)
    let eng_c = @engine.Engine::open(cnt_c, plan_c)
    eng_c.reset_executed_op_tags()
    let _ = doc_emb

    let qsel_snaps : Array[@driver.SqlCountSnapshot] = []
    let qcur_snaps : Array[@driver.SqlCountSnapshot] = []
    let qgrp_snaps : Array[@driver.SqlCountSnapshot] = []
    let qex_snaps : Array[@driver.SqlCountSnapshot] = []
    let qhnsw_snaps : Array[@driver.SqlCountSnapshot] = []
    let qvec = @driver.SqlValue::Text("[1,0,0]")

    for n_size in [1, 20, 1000] {
      let gname = "dg_\{n_size}"
      let _ = pg.execute(
        "INSERT INTO \"op55_doc\" (\"id\", \"grp\", \"score\", \"emb\") SELECT 'doc_' || $1::text || '_' || lpad(g::text, 5, '0'), $1::text, g, ('[' || (1.0 - (g::float8 / 10000.0))::text || ',' || (g::float8 / 10000.0)::text || ',0]')::vector FROM generate_series(1, $2::int) AS g",
        [
          @driver.SqlValue::Text(gname),
          @driver.SqlValue::Int(n_size.to_int64()),
        ],
      )
      cnt_c.reset()
      let r_sel = eng_c.query(
        "q_select",
        input=@engine.QueryInput::new(
          params=Map([("grp", @driver.SqlValue::Text(gname))]),
          limit_override=Some(1),
        ),
      )
      qsel_snaps.push(cnt_c.snapshot())

      cnt_c.reset()
      let _ = eng_c.query(
        "q_select",
        input=@engine.QueryInput::new(
          params=Map([("grp", @driver.SqlValue::Text(gname))]),
          cursor=r_sel.next_cursor,
          limit_override=Some(1),
        ),
      )
      qcur_snaps.push(cnt_c.snapshot())

      cnt_c.reset()
      let _ = eng_c.query(
        "q_groupby",
        input=@engine.QueryInput::new(
          params=Map([("grp", @driver.SqlValue::Text(gname))]),
        ),
      )
      qgrp_snaps.push(cnt_c.snapshot())

      cnt_c.reset()
      let _ = eng_c.query(
        "q_near_exact",
        input=@engine.QueryInput::new(
          params=Map([
            ("grp", @driver.SqlValue::Text(gname)),
            ("query_vec", qvec),
          ]),
        ),
      )
      qex_snaps.push(cnt_c.snapshot())

      cnt_c.reset()
      let _ = eng_c.query(
        "q_near_hnsw",
        input=@engine.QueryInput::new(params=Map([("query_vec", qvec)])),
      )
      qhnsw_snaps.push(cnt_c.snapshot())
    }
    op55_assert_const_metrics(
      "ReadQuerySelect",
      qsel_snaps[0],
      qsel_snaps[1],
      qsel_snaps[2],
      expected_tx=0,
    )
    op55_assert_const_metrics(
      "ReadQuerySeekCursor",
      qcur_snaps[0],
      qcur_snaps[1],
      qcur_snaps[2],
      expected_tx=0,
    )
    op55_assert_const_metrics(
      "ReadQueryGroupBy",
      qgrp_snaps[0],
      qgrp_snaps[1],
      qgrp_snaps[2],
      expected_tx=0,
    )
    op55_assert_const_metrics(
      "ReadQueryNearestExact",
      qex_snaps[0],
      qex_snaps[1],
      qex_snaps[2],
      expected_tx=0,
    )
    op55_assert_const_metrics(
      "ReadQueryNearestHnsw",
      qhnsw_snaps[0],
      qhnsw_snaps[1],
      qhnsw_snaps[2],
      expected_tx=0,
    )
    op55_merge_tags(executed_all, eng_c)

    // =========================================================================
    // SCHEMA D: ALL Outbox (5), Timer (3), CausalRoot/Receipt (6),
    //           ExternalProcess (8), and Subject Erasure (3) Ops!
    // =========================================================================
    let (auth_s, ent_s, (s_email, s_st, s_due1, s_due2, s_tag)) = @ontology.define_entity(
      Op55Subj::Witness,
      "op55_subj",
      fn(m) {
        (
          m.registered_personal_string("email", subject_entity="op55_subj", subject_path=[
            "id",
          ]),
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
          m.registered_timestamp("due1_ms", nullable=true),
          m.registered_timestamp("due2_ms", nullable=true),
          m.fact_string("tag"),
        )
      },
    )
    let bs_batch = auth_s.export_birth(
      "bs_batch",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_s, s_email, @ontology.Expr::ArgField("email")),
        @ontology.birth_state(auth_s, s_st, "open"),
        @ontology.birth_set(auth_s, s_due1, @ontology.Expr::ArgField("due1_ms")),
        @ontology.birth_set(auth_s, s_due2, @ontology.Expr::ArgField("due2_ms")),
        @ontology.birth_set(auth_s, s_tag, @ontology.Expr::ArgField("tag")),
      ]),
    )
    let ts_close = auth_s.export_transition(
      "ts_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([@ontology.patch_state(auth_s, s_st, "closed")]),
    )
    let plan_d = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_op55_d",
        entities=[auth_s.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new("mk_subjs_batch", actions=[
            @ontology.bind_birth_action(
              "amsb",
              bs_batch,
              id_expr=@ontology.Expr::ArgField("sid"),
              is_batch=true,
            ),
          ]),
          @ontology.InteractionDecl::new(
            "close_subj",
            params=[deact_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "acs",
                ts_close,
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
          @ontology.OutboxDecl::new(
            name="ob_op55",
            topic="op55_ev",
            source_entity="op55_subj",
            trigger_on_born=true,
            payload_cols=[@ontology.project_field(s_tag)],
            subject_id_col=Some("id"),
            max_attempts=3,
          ),
        ],
        timers=[
          @ontology.TimerDecl::on_transition(
            name="tm_op55_1",
            host=ent_s,
            due_at_col="due1_ms",
            transition=ts_close,
            active_states=["open"],
          ),
          @ontology.TimerDecl::on_transition(
            name="tm_op55_2",
            host=ent_s,
            due_at_col="due2_ms",
            transition=ts_close,
            active_states=["open"],
          ),
        ],
        external_processes=[
          @ontology.ExternalProcessDecl::new(
            name="ep_op55",
            host_entity="op55_subj",
            trigger_on_born=true,
            input_cols=[@ontology.project_field(s_tag)],
            idempotency_contract=@ontology.AdapterIdempotencyContract::AtomicIdempotent,
            subject_id_col=Some("id"),
            on_success_interaction=Some("close_subj"),
            host_id_param="id",
            active_states=["open"],
            max_attempts=3,
          ),
        ],
      ),
    ])

    let cap_d : DeactLiveCaptureDriver = {
      inner: pg,
      captured: [],
      tx_map: Map([]),
    }
    let cnt_d = @driver.CountingDriver::new(cap_d)
    let eng_d = @engine.Engine::open(cnt_d, plan_d)
    eng_d.reset_executed_op_tags()

    let async_enq_snaps : Array[@driver.SqlCountSnapshot] = []
    let ob_claim_snaps : Array[@driver.SqlCountSnapshot] = []
    let ob_ack_snaps : Array[@driver.SqlCountSnapshot] = []
    let ep_claim_snaps : Array[@driver.SqlCountSnapshot] = []
    let ep_mark_snaps : Array[@driver.SqlCountSnapshot] = []
    let erase_snaps : Array[@driver.SqlCountSnapshot] = []

    for m_size in [1, 20, 1000] {
      let s_items : Array[Map[String, @driver.SqlValue]] = []
      for i = 0; i < m_size; i = i + 1 {
        s_items.push(
          Map([
            ("sid", @driver.SqlValue::Text("su_\{m_size}_\{i}")),
            ("email", @driver.SqlValue::Text("u_\{m_size}_\{i}@ex.test")),
            ("due1_ms", @driver.SqlValue::Int(1000L)),
            ("due2_ms", @driver.SqlValue::Int(2000L)),
            ("tag", @driver.SqlValue::Text("t_\{m_size}_\{i}")),
          ]),
        )
      }
      cnt_d.reset()
      let _ = eng_d.dispatch(
        "mk_subjs_batch",
        input=@engine.DispatchInput::new(
          batch_items=Map([("amsb", s_items)]),
          now_ms=500L,
        ),
      )
      async_enq_snaps.push(cnt_d.snapshot())

      // Outbox claim + ack (`O(1)` across M in {1, 20, 1000})
      cnt_d.reset()
      let ob_claimed = eng_d.claim_outbox_batch(
        topics=["op55_ev"],
        limit=m_size,
        lease_owner="ob_w_\{m_size}",
        now_ms=500L,
        lease_duration_ms=5000L,
        reclaim_expired=false,
      )
      ob_claim_snaps.push(cnt_d.snapshot())
      let ob_ids : Array[String] = []
      for o in ob_claimed {
        ob_ids.push(o.id)
      }
      cnt_d.reset()
      let _ = eng_d.ack_outbox(
        ids=ob_ids,
        lease_owner="ob_w_\{m_size}",
        now_ms=600L,
      )
      ob_ack_snaps.push(cnt_d.snapshot())

      // ExternalProcess claim + mark_dispatched (`O(1)` across M in {1, 20, 1000})
      cnt_d.reset()
      let ep_claimed = eng_d.claim_external_process_batch(
        process_names=["ep_op55"],
        limit=m_size,
        claim_lease_token="ct_\{m_size}",
        lease_owner="ep_w_\{m_size}",
        now_ms=500L,
        lease_duration_ms=5000L,
      )
      ep_claim_snaps.push(cnt_d.snapshot())
      let ep_ids : Array[String] = []
      for a in ep_claimed {
        ep_ids.push(a.id)
      }
      cnt_d.reset()
      let _ = eng_d.mark_external_process_dispatch_started(
        ids=ep_ids,
        lease_owner="ep_w_\{m_size}",
        now_ms=600L,
      )
      ep_mark_snaps.push(cnt_d.snapshot())

      // Subject erasure (`SubjectTombstoneLock` + `SubjectEraseTable`, `O(1)`)
      cnt_d.reset()
      let _ = eng_d.erase_subject(
        subject_entity="op55_subj",
        subject_id="su_\{m_size}_0",
        now_ms=700L,
      )
      erase_snaps.push(cnt_d.snapshot())
    }
    op55_assert_const_metrics(
      "AsyncEnqueue_TimerRearm_EPBump_SubjGuard",
      async_enq_snaps[0],
      async_enq_snaps[1],
      async_enq_snaps[2],
      expected_tx=1,
    )
    op55_assert_const_metrics(
      "OutboxClaimBatch",
      ob_claim_snaps[0],
      ob_claim_snaps[1],
      ob_claim_snaps[2],
      expected_tx=1,
    )
    op55_assert_const_metrics(
      "OutboxAckBatch",
      ob_ack_snaps[0],
      ob_ack_snaps[1],
      ob_ack_snaps[2],
      expected_tx=1,
    )
    op55_assert_const_metrics(
      "ExternalProcessClaimBatch",
      ep_claim_snaps[0],
      ep_claim_snaps[1],
      ep_claim_snaps[2],
      expected_tx=1,
    )
    op55_assert_const_metrics(
      "ExternalProcessMarkDispatched",
      ep_mark_snaps[0],
      ep_mark_snaps[1],
      ep_mark_snaps[2],
      expected_tx=1,
    )
    op55_assert_const_metrics(
      "SubjectErase",
      erase_snaps[0],
      erase_snaps[1],
      erase_snaps[2],
      expected_tx=1,
    )

    // Exercise remaining Outbox / Timer / Receipt / ExternalProcess tags:
    // OutboxFailBatch, OutboxReclaimExpiredLeases, TimerScanDue, TimerFenceLockCheck,
    // CausalRootAnchorUpsert, ExternalReceiptIngest, ExternalReceiptArbitrateHead,
    // ExternalReceiptMarkStatus, CausalRootBlockingReceiptCheck, CausalRootEarliestDueTimer,
    // ExternalProcessReconcileClaim, ExternalProcessFailBatch,
    // ExternalProcessReclaimExpiredLeases, ExternalProcessSettleLockCheck
    let _ = eng_d.dispatch(
      "mk_subjs_batch",
      input=@engine.DispatchInput::new(
        batch_items=Map([
          (
            "amsb",
            [
              Map([
                ("sid", @driver.SqlValue::Text("su_rem_1")),
                ("email", @driver.SqlValue::Text("rem1@ex.test")),
                ("due1_ms", @driver.SqlValue::Int(1000L)),
                ("due2_ms", @driver.SqlValue::Int(2000L)),
                ("tag", @driver.SqlValue::Text("rem1")),
              ]),
              Map([
                ("sid", @driver.SqlValue::Text("su_rem_2")),
                ("email", @driver.SqlValue::Text("rem2@ex.test")),
                ("due1_ms", @driver.SqlValue::Int(900L)),
                ("due2_ms", @driver.SqlValue::Int(2000L)),
                ("tag", @driver.SqlValue::Text("rem2")),
              ]),
            ],
          ),
        ]),
        now_ms=500L,
      ),
    )
    let ob_rem = eng_d.claim_outbox_batch(
      topics=["op55_ev"],
      limit=2,
      lease_owner="ob_rem_w",
      now_ms=500L,
      lease_duration_ms=100L,
      reclaim_expired=false,
    )
    let _ = eng_d.fail_outbox(
      failures=[(ob_rem[0].id, "transient")],
      lease_owner="ob_rem_w",
      now_ms=550L,
    )
    let _ = eng_d.reclaim_expired_outbox_leases(now_ms=900L)

    let ep_rem = eng_d.claim_external_process_batch(
      process_names=["ep_op55"],
      limit=2,
      claim_lease_token="ct_rem",
      lease_owner="ep_rem_w",
      now_ms=500L,
      lease_duration_ms=100L,
    )
    let _ = eng_d.reconcile_external_process_claim(claim_lease_token="ct_rem")
    let _ = eng_d.fail_external_process(
      failures=[(ep_rem[0].id, "err", false)],
      lease_owner="ep_rem_w",
      now_ms=550L,
    )
    let _ = eng_d.reclaim_expired_external_process_leases(now_ms=900L)

    // Settle ExternalProcess via ExternalReceipt + fire due timer
    let rcpt = eng_d.ingest_external_receipt(
      port_name="p_op55",
      correlation_key="su_rem_1",
      causal_root_key="op55_subj:su_rem_1",
      received_at_ms=950L,
      payload_json="{\"ok\":true}",
      subject_entity=Some("op55_subj"),
      subject_id=Some("su_rem_1"),
    )
    let _ = eng_d.settle_external_receipt(
      receipt_id=rcpt.id,
      now_ms=950L,
      external_process_settlement=Some(
        @engine.ExternalProcessReceiptBinding::new(
          process_name="ep_op55",
          host_id="su_rem_1",
          attempt_fence=1L,
          outcome=@engine.ExternalProcessSettlementKind::Succeeded,
        ),
      ),
    )
    let due_rem = eng_d.scan_due_timers(timer_name="tm_op55_1", now_ms=1500L)
    let mut rem2_gen = 0L
    for d in due_rem {
      if d.host_id == "su_rem_2" {
        rem2_gen = d.timer_gen
      }
    }
    assert_true(
      eng_d.fire_due_timer(
        timer_name="tm_op55_1",
        host_id="su_rem_2",
        expected_gen=rem2_gen,
        now_ms=1500L,
      )
      is @engine.TimerFireOutcome::Fired(_),
    )
    op55_merge_tags(executed_all, eng_d)

    // =========================================================================
    // HARD EXHAUSTIVENESS ASSERTION: 56/56 (100%) PlanOpTag REAL EXECUTION!
    // =========================================================================
    let all_tags = @sql_compiler.all_plan_op_tags()
    assert_eq(all_tags.length(), 56)
    let unexecuted : Array[@sql_compiler.PlanOpTag] = []
    for tag in all_tags {
      if !executed_all.contains(tag) {
        unexecuted.push(tag)
      }
    }
    assert_eq(unexecuted, [])
    assert_eq(executed_all.length(), all_tags.length())

    // =========================================================================
    // 5,000-ROW ANALYZED PG 18.7 EXPLAIN (COSTS OFF) (`default` &
    // `force_generic_plan`) STRICT `0 Seq Scan` ACROSS ALL BENCHMARK FAMILIES!
    // =========================================================================
    let _ = pg.execute(
      "INSERT INTO \"op55_tgt\" (\"id\", \"lbl\") SELECT 'bg_t_' || lpad(g::text, 5, '0'), 'L_' || g FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"op55_parent\" (\"id\", \"grp_k\", \"state\", \"u_tag\", \"cnt\", \"nat_cnt\", \"avail\") SELECT 'bg_p_' || lpad(g::text, 5, '0'), 'bg_g_' || lpad(g::text, 5, '0'), 'open', 'bg_ut_' || lpad(g::text, 5, '0'), 1, 1, 9999 FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"op55_child\" (\"id\", \"parent_id\", \"grp_k\", \"tgt_id\", \"state\", \"ord_n\", \"val_n\") SELECT 'bg_c_' || lpad(g::text, 5, '0'), 'bg_p_' || lpad(g::text, 5, '0'), 'bg_g_' || lpad(g::text, 5, '0'), 'bg_t_' || lpad(g::text, 5, '0'), 'active', g, g FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"op55_kp\" (\"id\", \"grp_k\", \"k_cnt\", \"_kp_multiplicity\") SELECT 'bg_kp_' || lpad(g::text, 5, '0'), 'bg_g_' || lpad(g::text, 5, '0'), 1, 1 FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"op55_fhost\" (\"id\", \"cnt\") SELECT 'bg_fh_' || lpad(g::text, 5, '0'), 1 FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"op55_fitem\" (\"id\", \"host_id\", \"grp_k\", \"val_n\") SELECT 'bg_fi_' || lpad(g::text, 5, '0'), 'bg_fh_' || lpad(g::text, 5, '0'), 'bg_fg_' || lpad(g::text, 5, '0'), g FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"op55_fkp\" (\"id\", \"grp_k\", \"k_cnt\", \"_kp_multiplicity\") SELECT 'bg_fkp_' || lpad(g::text, 5, '0'), 'bg_fg_' || lpad(g::text, 5, '0'), 1, 1 FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"op55_dr\" (\"id\", \"state\") SELECT 'bg_dr_' || lpad(g::text, 5, '0'), 'open' FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"op55_dm\" (\"id\", \"root_id\", \"state\") SELECT 'bg_dm_' || lpad(g::text, 5, '0'), 'bg_dr_' || lpad(g::text, 5, '0'), 'open' FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"op55_ds\" (\"id\", \"root_id\", \"mid_id\", \"state\") SELECT 'bg_ds_' || lpad(g::text, 5, '0'), 'bg_dr_' || lpad(g::text, 5, '0'), 'bg_dm_' || lpad(g::text, 5, '0'), 'open' FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"op55_war_a\" (\"id\", \"v\") SELECT 'bg_wa_' || lpad(g::text, 5, '0'), g FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"op55_war_b\" (\"id\", \"v\") SELECT 'bg_wb_' || lpad(g::text, 5, '0'), g FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"op55_mix\" (\"id\", \"grp\", \"a_val\", \"b_val\") SELECT 'bg_mx_' || lpad(g::text, 5, '0'), 'bg_mg_' || lpad(g::text, 5, '0'), 0, 0 FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"op55_scc_a\" (\"id\", \"lbl\") SELECT 'bg_sa_' || lpad(g::text, 5, '0'), 's' FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"op55_scc_b\" (\"id\", \"lbl\") SELECT 'bg_sb_' || lpad(g::text, 5, '0'), 's' FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"op55_doc\" (\"id\", \"grp\", \"score\", \"emb\") SELECT 'bg_doc_' || lpad(g::text, 5, '0'), 'bg_dg_' || (g % 500)::text, g, ('[' || (1.0 - (g::float8 / 10000.0))::text || ',' || (g::float8 / 10000.0)::text || ',0]')::vector FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"op55_subj\" (\"id\", \"email\", \"state\", \"due1_ms\", \"due2_ms\", \"tag\") SELECT 'bg_su_' || lpad(g::text, 5, '0'), 'bg_' || g || '@ex.test', 'open', 9999999, 9999999, 'bg' FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"_Outbox_\" (\"id\", \"tx_id\", \"outbox_name\", \"topic\", \"source_entity\", \"source_row_id\", \"event_kind\", \"payload_json\", \"status\", \"attempts\", \"max_attempts\", \"base_backoff_ms\", \"max_backoff_ms\", \"next_attempt_at_ms\", \"created_at_ms\", \"updated_at_ms\") SELECT 'bg_ob_' || lpad(g::text, 5, '0'), 1, 'ob_op55', 'op55_ev', 'op55_subj', 'bg_su_' || lpad(g::text, 5, '0'), 'born', '{}', CASE WHEN g <= 4900 THEN 'acked' ELSE 'processing' END, 1, 3, 100, 1000, 1000, 100, 100 FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"_ExternalReceipt_\" (\"id\", \"port_name\", \"correlation_key\", \"causal_root_key\", \"receipt_seq\", \"received_at_ms\", \"status\", \"payload_json\", \"created_at_ms\", \"updated_at_ms\") SELECT 'bg_rc_' || lpad(g::text, 5, '0'), 'p_op55', 'bg_su_' || lpad(g::text, 5, '0'), 'op55_subj:bg_su_' || lpad(g::text, 5, '0'), g, 1000, 'settled', '{}', 1000, 1000 FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"_ExternalProcessAttempt_\" (\"id\", \"tx_id\", \"process_name\", \"host_entity\", \"host_id\", \"attempt_fence\", \"op_idempotency_key\", \"idempotency_contract\", \"payload_json\", \"status\", \"attempts\", \"max_attempts\", \"base_backoff_ms\", \"max_backoff_ms\", \"timeout_ms\", \"next_attempt_at_ms\", \"created_at_ms\", \"updated_at_ms\") SELECT 'bg_ep_' || lpad(g::text, 5, '0'), 1, 'ep_op55', 'op55_subj', 'bg_su_' || lpad(g::text, 5, '0'), 1, 'bg_ok_' || lpad(g::text, 5, '0'), 'atomic_idempotent', '{}', 'settled', 1, 3, 100, 1000, 5000, 1000, 1000, 1000 FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"_Idempotency_\" (\"interaction_name\", \"idempotency_key\", \"caller_id\", \"payload_sha256\", \"outcome_json\", \"created_at_ms\") SELECT 'gate_parent', 'bg_ik_' || lpad(g::text, 5, '0'), '', 'sha', '{}', 1000 FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"_GroupAnchor_\" (\"agg_id\", \"group_key_hash\", \"_version\") SELECT 'op55_parent.nat_cnt', 'bg_gh_' || lpad(g::text, 5, '0'), 1 FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"_CausalRoot_\" (\"causal_root_key\", \"_version\") SELECT 'op55_subj:bg_su_' || lpad(g::text, 5, '0'), 1 FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"_FoldStage_op55_mix\" (\"tx_id\", \"row_id\", \"is_born\") SELECT -1, 'bg_fs_' || lpad(g::text, 5, '0'), false FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"_DispatchReached_\" (\"tx_id\", \"transition_name\", \"entity\", \"row_id\", \"target_state\") SELECT -1, 'bg_tr', 'bg_ent', 'bg_dr_' || lpad(g::text, 5, '0'), 'closed' FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute("ANALYZE", [])

    // Capture fresh live SQL on the 5,000-row ANALYZEd tables across ALL 4 schemas and EXPLAIN every one!
    cap_a.captured.clear()
    let _ = eng_a.dispatch(
      "birth_children_set",
      input=@engine.DispatchInput::new(
        params=Map([
          ("parent_id", @driver.SqlValue::Text("bg_p_00010")),
          ("grp_k", @driver.SqlValue::Text("bg_g_00010")),
          ("tgt_id", @driver.SqlValue::Text("bg_t_00010")),
        ]),
        batch_items=Map([
          (
            "abcs",
            [
              Map([
                ("cid", @driver.SqlValue::Text("hc_cs_1")),
                ("ord_n", @driver.SqlValue::Int(99999L)),
                ("val_n", @driver.SqlValue::Int(555L)),
              ]),
            ],
          ),
        ]),
      ),
    )
    let _ = eng_a.dispatch(
      "upd_tgt",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("bg_t_00010")),
          ("lbl", @driver.SqlValue::Text("L_hc")),
        ]),
      ),
    )
    let _ = eng_a.dispatch(
      "complete_children",
      input=@engine.DispatchInput::new(
        params=Map([("parent_id", @driver.SqlValue::Text("bg_p_00010"))]),
      ),
    )
    let _ = eng_a.dispatch(
      "delete_children",
      input=@engine.DispatchInput::new(
        params=Map([("parent_id", @driver.SqlValue::Text("bg_p_00012"))]),
      ),
    )
    let _ = eng_a.dispatch(
      "gate_parent",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("bg_p_00010")),
          ("u_tag", @driver.SqlValue::Text("bg_ut_gated_00010")),
        ]),
        idempotency_key=Some("hc_ik_1"),
      ),
    )
    let _ = eng_a.dispatch(
      "birth_children_fold",
      input=@engine.DispatchInput::new(
        params=Map([
          ("host_id", @driver.SqlValue::Text("bg_fh_00011")),
          ("grp_k", @driver.SqlValue::Text("bg_fg_00011")),
        ]),
        batch_items=Map([
          (
            "abcf",
            [
              Map([
                ("cid", @driver.SqlValue::Text("hc_cf_1")),
                ("val_n", @driver.SqlValue::Int(777L)),
              ]),
            ],
          ),
        ]),
      ),
    )
    let _ = eng_a.dispatch(
      "close_dia",
      input=@engine.DispatchInput::new(
        params=Map([("root_id", @driver.SqlValue::Text("bg_dr_00010"))]),
      ),
    )
    explain_corpus.push(("SchemaA_5k", cap_a.captured.copy()))

    cap_b.captured.clear()
    let _ = eng_b.dispatch("war_swap")
    let _ = eng_b.dispatch(
      "run_mixed_pub",
      input=@engine.DispatchInput::new(
        params=Map([
          ("grp", @driver.SqlValue::Text("bg_mg_00010")),
          ("new_b", @driver.SqlValue::Int(88L)),
        ]),
      ),
    )
    let _ = eng_b.dispatch(
      "upd_scc_a",
      input=@engine.DispatchInput::new(
        params=Map([
          ("lbl", @driver.SqlValue::Text("hc_s")),
          ("b_id", @driver.SqlValue::Text("bg_sb_00010")),
        ]),
      ),
    )
    explain_corpus.push(("SchemaB_5k", cap_b.captured.copy()))

    cap_c.captured.clear()
    let r_c1 = eng_c.query(
      "q_select",
      input=@engine.QueryInput::new(
        params=Map([("grp", @driver.SqlValue::Text("bg_dg_10"))]),
        limit_override=Some(2),
      ),
    )
    let _ = eng_c.query(
      "q_select",
      input=@engine.QueryInput::new(
        params=Map([("grp", @driver.SqlValue::Text("bg_dg_10"))]),
        cursor=r_c1.next_cursor,
        limit_override=Some(2),
      ),
    )
    let _ = eng_c.query(
      "q_groupby",
      input=@engine.QueryInput::new(
        params=Map([("grp", @driver.SqlValue::Text("bg_dg_10"))]),
      ),
    )
    let _ = eng_c.query(
      "q_near_exact",
      input=@engine.QueryInput::new(
        params=Map([
          ("grp", @driver.SqlValue::Text("bg_dg_10")),
          ("query_vec", qvec),
        ]),
      ),
    )
    let _ = eng_c.query(
      "q_near_hnsw",
      input=@engine.QueryInput::new(params=Map([("query_vec", qvec)])),
    )
    explain_corpus.push(("SchemaC_5k", cap_c.captured.copy()))

    cap_d.captured.clear()
    let _ = eng_d.dispatch(
      "mk_subjs_batch",
      input=@engine.DispatchInput::new(
        batch_items=Map([
          (
            "amsb",
            [
              Map([
                ("sid", @driver.SqlValue::Text("hc_su_1")),
                ("email", @driver.SqlValue::Text("hc1@ex.test")),
                ("due1_ms", @driver.SqlValue::Int(1000L)),
                ("due2_ms", @driver.SqlValue::Int(2000L)),
                ("tag", @driver.SqlValue::Text("hc1")),
              ]),
            ],
          ),
        ]),
        now_ms=500L,
      ),
    )
    let _ = eng_d.claim_outbox_batch(
      topics=["op55_ev"],
      limit=1,
      lease_owner="hc_ob_w",
      now_ms=500L,
      reclaim_expired=true,
    )
    let _ = eng_d.claim_external_process_batch(
      process_names=["ep_op55"],
      limit=1,
      claim_lease_token="hc_ct",
      lease_owner="hc_ep_w",
      now_ms=500L,
    )
    let _ = eng_d.reconcile_external_process_claim(claim_lease_token="hc_ct")
    let _ = eng_d.scan_due_timers(timer_name="tm_op55_1", now_ms=1500L)
    let hc_rcpt = eng_d.ingest_external_receipt(
      port_name="p_op55",
      correlation_key="hc_su_1",
      causal_root_key="op55_subj:hc_su_1",
      received_at_ms=950L,
      payload_json="{\"ok\":true}",
      subject_entity=Some("op55_subj"),
      subject_id=Some("hc_su_1"),
    )
    let _ = eng_d.settle_external_receipt(
      receipt_id=hc_rcpt.id,
      now_ms=950L,
      external_process_settlement=Some(
        @engine.ExternalProcessReceiptBinding::new(
          process_name="ep_op55",
          host_id="hc_su_1",
          attempt_fence=1L,
          outcome=@engine.ExternalProcessSettlementKind::Succeeded,
        ),
      ),
    )
    let _ = eng_d.erase_subject(
      subject_entity="op55_subj",
      subject_id="bg_su_00010",
      now_ms=2000L,
    )
    explain_corpus.push(("SchemaD_5k", cap_d.captured.copy()))

    for pair in explain_corpus {
      op55_assert_explain_zero_seq_scan(pg, pair.0, pair.1)
    }
  })
}
