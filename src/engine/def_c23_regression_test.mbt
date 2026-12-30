///|
/// Regression tests for DEF-C23-01:
/// Unified cross-table GroupAggregate IVM host `_version` increment & zero-extra-SELECT
/// `OutcomeSpec::UpdatedVersion(host)` propagation across:
///   (i)   Host update + Mode D cascade IVM + `UpdatedVersion(host)`
///   (ii)  Host update + Mode C `is_birth=true` cascade IVM + `UpdatedVersion(host)`
///   (iii) Host update + Mode C `is_birth=false` cascade IVM + `UpdatedVersion(host)` (with M in {1,20,1000} O(1) SQL + 0 Seq Scan)
///   (iv)  Mode C child UPDATE entering parent anchor set (`waitlisted -> held`) bumps parent anchor `_version` identically to Mode D.

///|
enum C23ModeDSlot {
  Witness
}

///|
enum C23ModeDBook {
  Witness
}

///|
enum C23ModeCBirthSlot {
  Witness
}

///|
enum C23ModeCBirthLog {
  Witness
}

///|
enum C23ModeCUpdSlot {
  Witness
}

///|
enum C23ModeCUpdBook {
  Witness
}

///|
async test "def_c23_01: unified Mode D and Mode C (is_birth=true/false) cross-table IVM host _version bump & exact UpdatedVersion" {
  @driver.with_isolated_pg_db("def_c23_01", max_connections=2, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw

    // =========================================================================
    // (i) Host update (Layer 0) + Mode D colliding cascade IVM (Layer 1) + UpdatedVersion(host)
    // =========================================================================
    let (as_d, es_d, (sd_st, sd_taken)) = @ontology.define_entity(
      C23ModeDSlot::Witness,
      "c23_d_slot",
      fn(m) {
        (
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
          m.derived_int("taken"),
        )
      },
    )
    let (ab_d, _eb_d, (_bd_slot, bd_st, bd_note)) = @ontology.define_entity(
      C23ModeDBook::Witness,
      "c23_d_book",
      fn(m) {
        (
          m.fact_ref(es_d, "slot_id"),
          m.state_col("state", states=["held", "cancelled"], initial_states=[
            "held",
          ]),
          m.registered_string("note"),
        )
      },
    )
    let d_sd_taken = as_d.define_derived(
      sd_taken,
      @ontology.DerivedDef::GroupAggregate(
        source_entity="c23_d_book",
        group_by_fks=ReadOnlyArray::from_array([
          @ontology.FkPair::new("slot_id"),
        ]),
        agg=@ontology.AggOp::Count,
        filter=Some(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.field_expr(bd_st),
            @ontology.Expr::LitString("held"),
          ),
        ),
      ),
    )
    let t_d_close = as_d.export_transition(
      "d_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([@ontology.patch_state(as_d, sd_st, "closed")]),
    )
    let t_d_cancel = ab_d.export_transition(
      "d_cancel",
      from_states=Some(["held"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(ab_d, bd_st, "cancelled"),
        @ontology.patch_set(ab_d, bd_note, @ontology.Expr::LitString("canc")),
      ]),
    )
    let t_d_tag = ab_d.export_transition(
      "d_tag",
      body=@ontology.patch_stmt([
        @ontology.patch_set(ab_d, bd_note, @ontology.Expr::LitString("tagged")),
      ]),
    )
    let mod_d = @ontology.SchemaModule::new(
      "m_c23_mode_d",
      entities=[as_d.build_spec(derived=[d_sd_taken]), ab_d.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new(
          "close_and_fold_cancel",
          params=[
            {
              name: "sid",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
          ],
          actions=[
            @ontology.bind_action(
              "a_d_close",
              t_d_close,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("sid"),
                extra_filter=None,
              ),
            ),
          ],
          outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="c23_d_slot"),
        ),
      ],
      cascade_rules=[
        // Two ordered colliding rules on `c23_d_book.note` force Mode D FoldOp + IvmCountSumDelta
        @ontology.bind_transition_on_enter(
          "r_d_cancel",
          es_d,
          cause_state="closed",
          t_d_cancel,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="slot_id",
            scalar=@ontology.ScalarRef::CausePkScalar,
            extra_filter=None,
          ),
          order=Some(@ontology.OrderSpec::ConstOrder(1L)),
          binding_ordinal=1,
        ),
        @ontology.bind_transition_on_enter(
          "r_d_tag",
          es_d,
          cause_state="closed",
          t_d_tag,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="slot_id",
            scalar=@ontology.ScalarRef::CausePkScalar,
            extra_filter=None,
          ),
          order=Some(@ontology.OrderSpec::ConstOrder(2L)),
          binding_ordinal=2,
        ),
      ],
    )
    let plan_d = @plan.compile_modules([mod_d])
    let eng_d = @engine.Engine::open(pg, plan_d)
    eng_d.seed_rows(@kernel.Cap::mint(), "c23_d_slot", [
      [
        ("id", @driver.SqlValue::Text("ds1")),
        ("state", @driver.SqlValue::Text("open")),
      ],
    ])
    eng_d.seed_rows(@kernel.Cap::mint(), "c23_d_book", [
      [
        ("id", @driver.SqlValue::Text("db1")),
        ("slot_id", @driver.SqlValue::Text("ds1")),
        ("state", @driver.SqlValue::Text("held")),
        ("note", @driver.SqlValue::Text("")),
      ],
    ])
    let res_d = eng_d.dispatch(
      "close_and_fold_cancel",
      input=@engine.DispatchInput::new(
        params=Map([("sid", @driver.SqlValue::Text("ds1"))]),
      ),
    )
    let row_d = pg.query(
      "SELECT \"_version\", \"taken\" FROM \"c23_d_slot\" WHERE \"id\" = 'ds1'",
      [],
    )
    let db_ver_d = match row_d[0].get_at(0) {
      Some(@driver.SqlValue::Int(v)) => v
      _ => fail("expected int db_ver_d")
    }
    assert_eq(row_d[0].get_at(1), Some(@driver.SqlValue::Int(0L)))
    assert_eq(db_ver_d, 3L)
    match res_d.outcome {
      @engine.DispatchOutcome::UpdatedVersion(entity="c23_d_slot", version~) =>
        assert_eq(version, db_ver_d)
      _ => fail("expected UpdatedVersion(c23_d_slot)")
    }

    // =========================================================================
    // (ii) Host update (Layer 0) + Mode C `is_birth=true` cascade IVM (Layer 1) + UpdatedVersion(host)
    // =========================================================================
    let _ = pg.execute("DROP SCHEMA public CASCADE", [])
    let _ = pg.execute("CREATE SCHEMA public", [])
    let (as_cb, es_cb, (scb_st, scb_cnt)) = @ontology.define_entity(
      C23ModeCBirthSlot::Witness,
      "c23_cb_slot",
      fn(m) {
        (
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
          m.derived_int("log_cnt"),
        )
      },
    )
    let (al_cb, _el_cb, (lcb_slot, lcb_tag)) = @ontology.define_entity(
      C23ModeCBirthLog::Witness,
      "c23_cb_log",
      fn(m) { (m.fact_ref(es_cb, "slot_id"), m.fact_string("tag")) },
    )
    let d_scb_cnt = as_cb.define_derived(
      scb_cnt,
      @ontology.DerivedDef::GroupAggregate(
        source_entity="c23_cb_log",
        group_by_fks=ReadOnlyArray::from_array([
          @ontology.FkPair::new("slot_id"),
        ]),
        agg=@ontology.AggOp::Count,
        filter=None,
      ),
    )
    let t_cb_close = as_cb.export_transition(
      "cb_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([@ontology.patch_state(as_cb, scb_st, "closed")]),
    )
    let b_cb_log = al_cb.export_birth(
      "cb_birth_log",
      body=@ontology.patch_stmt([
        @ontology.birth_set(al_cb, lcb_slot, @ontology.Expr::CausePk),
        @ontology.birth_set(
          al_cb,
          lcb_tag,
          @ontology.Expr::LitString("closed_log"),
        ),
      ]),
    )
    let mod_cb = @ontology.SchemaModule::new(
      "m_c23_mode_c_birth",
      entities=[as_cb.build_spec(derived=[d_scb_cnt]), al_cb.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new(
          "close_and_birth_log",
          params=[
            {
              name: "sid",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
          ],
          actions=[
            @ontology.bind_action(
              "a_cb_close",
              t_cb_close,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("sid"),
                extra_filter=None,
              ),
            ),
          ],
          outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="c23_cb_slot"),
        ),
      ],
      cascade_rules=[
        @ontology.bind_birth_on_enter(
          "r_cb_log",
          es_cb,
          cause_state="closed",
          b_cb_log,
          id_expr=@ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.Expr::LitString("log_"),
            @ontology.Expr::CausePk,
          ),
        ),
      ],
    )
    let plan_cb = @plan.compile_modules([mod_cb])
    let eng_cb = @engine.Engine::open(pg, plan_cb)
    eng_cb.seed_rows(@kernel.Cap::mint(), "c23_cb_slot", [
      [
        ("id", @driver.SqlValue::Text("cbs1")),
        ("state", @driver.SqlValue::Text("open")),
      ],
    ])
    let res_cb = eng_cb.dispatch(
      "close_and_birth_log",
      input=@engine.DispatchInput::new(
        params=Map([("sid", @driver.SqlValue::Text("cbs1"))]),
      ),
    )
    let row_cb = pg.query(
      "SELECT \"_version\", \"log_cnt\" FROM \"c23_cb_slot\" WHERE \"id\" = 'cbs1'",
      [],
    )
    let db_ver_cb = match row_cb[0].get_at(0) {
      Some(@driver.SqlValue::Int(v)) => v
      _ => fail("expected int db_ver_cb")
    }
    assert_eq(row_cb[0].get_at(1), Some(@driver.SqlValue::Int(1L)))
    assert_eq(db_ver_cb, 3L)
    match res_cb.outcome {
      @engine.DispatchOutcome::UpdatedVersion(entity="c23_cb_slot", version~) =>
        assert_eq(version, db_ver_cb)
      _ => fail("expected UpdatedVersion(c23_cb_slot)")
    }

    // =========================================================================
    // (iii) Host update + Mode C `is_birth=false` cascade IVM + UpdatedVersion(host)
    //       AND (iv) Mode C child UPDATE entering parent anchor set (`waitlisted -> held`)
    //       bumps parent anchor `_version` identically to Mode D, with M in {1,20,1000} O(1) SQL!
    // =========================================================================
    let _ = pg.execute("DROP SCHEMA public CASCADE", [])
    let _ = pg.execute("CREATE SCHEMA public", [])
    let (as_cu, es_cu, (scu_st, scu_taken)) = @ontology.define_entity(
      C23ModeCUpdSlot::Witness,
      "c23_cu_slot",
      fn(m) {
        (
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
          m.derived_int("taken"),
        )
      },
    )
    let (ab_cu, _eb_cu, (_bcu_slot, bcu_st)) = @ontology.define_entity(
      C23ModeCUpdBook::Witness,
      "c23_cu_book",
      fn(m) {
        (
          m.fact_ref(es_cu, "slot_id"),
          m.state_col("state", states=["waitlisted", "held", "cancelled"], initial_states=[
            "waitlisted", "held",
          ]),
        )
      },
    )
    let d_scu_taken = as_cu.define_derived(
      scu_taken,
      @ontology.DerivedDef::GroupAggregate(
        source_entity="c23_cu_book",
        group_by_fks=ReadOnlyArray::from_array([
          @ontology.FkPair::new("slot_id"),
        ]),
        agg=@ontology.AggOp::Count,
        filter=Some(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.field_expr(bcu_st),
            @ontology.Expr::LitString("held"),
          ),
        ),
      ),
    )
    let t_cu_close = as_cu.export_transition(
      "cu_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([@ontology.patch_state(as_cu, scu_st, "closed")]),
    )
    let t_cu_cancel = ab_cu.export_transition(
      "cu_cancel",
      from_states=Some(["held"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(ab_cu, bcu_st, "cancelled"),
      ]),
    )
    let t_cu_promote = ab_cu.export_transition(
      "cu_promote",
      from_states=Some(["waitlisted"]),
      body=@ontology.patch_stmt([@ontology.patch_state(ab_cu, bcu_st, "held")]),
    )
    let mod_cu = @ontology.SchemaModule::new(
      "m_c23_mode_c_upd",
      entities=[as_cu.build_spec(derived=[d_scu_taken]), ab_cu.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new(
          "promote_booking",
          params=[
            {
              name: "bid",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
          ],
          actions=[
            @ontology.bind_action(
              "a_cu_promote",
              t_cu_promote,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("bid"),
                extra_filter=None,
              ),
            ),
          ],
          outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="c23_cu_slot"),
        ),
        @ontology.InteractionDecl::new(
          "close_cu_slot",
          params=[
            {
              name: "sid",
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
          ],
          actions=[
            @ontology.bind_action(
              "a_cu_close",
              t_cu_close,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("sid"),
                extra_filter=None,
              ),
            ),
          ],
          outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="c23_cu_slot"),
        ),
      ],
      cascade_rules=[
        @ontology.bind_transition_on_enter(
          "r_cu_cancel",
          es_cu,
          cause_state="closed",
          t_cu_cancel,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="slot_id",
            scalar=@ontology.ScalarRef::CausePkScalar,
            extra_filter=None,
          ),
        ),
      ],
    )
    let plan_cu = @plan.compile_modules([mod_cu])
    let cd = @driver.CountingDriver::new(pg)
    let cd_drv : &@driver.DatabaseDriver = cd
    let eng_cu = @engine.Engine::open(cd_drv, plan_cu)

    let _ = pg.execute(
      "INSERT INTO \"c23_cu_slot\" (\"id\", \"state\", \"taken\") VALUES ('cus_p', 'open', 0), ('cus_1', 'open', 1), ('cus_20', 'open', 20), ('cus_1000', 'open', 1000)",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"c23_cu_book\" (\"id\", \"slot_id\", \"state\") VALUES ('b_wait', 'cus_p', 'waitlisted') UNION ALL SELECT 'cu1_' || g, 'cus_1', 'held' FROM generate_series(1, 1) AS g UNION ALL SELECT 'cu20_' || g, 'cus_20', 'held' FROM generate_series(1, 20) AS g UNION ALL SELECT 'cu1000_' || g, 'cus_1000', 'held' FROM generate_series(1, 1000) AS g",
      [],
    )

    // (iv) Mode C child UPDATE (`waitlisted -> held`) MUST increment parent anchor `cus_p._version` (1 -> 2)
    //      and propagate exact `UpdatedVersion(c23_cu_slot) == 2` with ZERO extra SELECT!
    cd.reset()
    let res_prom = eng_cu.dispatch(
      "promote_booking",
      input=@engine.DispatchInput::new(
        params=Map([("bid", @driver.SqlValue::Text("b_wait"))]),
      ),
    )
    let snap_prom = cd.snapshot()
    assert_eq(snap_prom.tx_attempts, 1)
    assert_eq(snap_prom.committed_tx, 1)
    // Exact 5 O(1) SQL stmts under Step-2 ReadCommitted Shared group gate:
    //   1) TableGateLock ("_Gate_Group_*" SHARE)
    //   2) ChildFkReverseLookup ("c23_cu_book" -> slot_id)
    //   3) OrderedLateralLock ("c23_cu_slot" FOR NO KEY UPDATE)
    //   4) Single Mode C SetUpdateWithChange+IVM
    //   5) SET CONSTRAINTS ALL IMMEDIATE (0 extra MAX("_version") SELECT!)
    assert_eq(snap_prom.sql_count, 5)
    for t in snap_prom.normalized_sql_templates {
      assert_false(t.contains("MAX(\"_version\")"))
    }
    let row_prom = pg.query(
      "SELECT \"_version\", \"taken\" FROM \"c23_cu_slot\" WHERE \"id\" = 'cus_p'",
      [],
    )
    let db_ver_prom = match row_prom[0].get_at(0) {
      Some(@driver.SqlValue::Int(v)) => v
      _ => fail("expected int db_ver_prom")
    }
    assert_eq(row_prom[0].get_at(1), Some(@driver.SqlValue::Int(1L)))
    assert_eq(db_ver_prom, 2L)
    match res_prom.outcome {
      @engine.DispatchOutcome::UpdatedVersion(entity="c23_cu_slot", version~) =>
        assert_eq(version, db_ver_prom)
      _ => fail("expected UpdatedVersion(c23_cu_slot) on promote")
    }

    // (iii) Host update + Mode C `is_birth=false` cascade IVM across M in {1, 20, 1000}:
    //       host `_version` increments 1 -> 2 (Layer 0) -> 3 (Layer 1 IVM), `UpdatedVersion == 3`
    //       with strictly constant `sql_count`, `total_bound_params`, and `normalized_sql_templates`!
    let mut base_sql = -1
    let mut base_params = -1
    let mut base_tmpls : ReadOnlyArray[String] = ReadOnlyArray::from_array([])
    for sid in ["cus_1", "cus_20", "cus_1000"] {
      cd.reset()
      let res_cl = eng_cu.dispatch(
        "close_cu_slot",
        input=@engine.DispatchInput::new(
          params=Map([("sid", @driver.SqlValue::Text(sid))]),
        ),
      )
      let snap = cd.snapshot()
      assert_eq(snap.tx_attempts, 1)
      assert_eq(snap.committed_tx, 1)
      if base_sql < 0 {
        base_sql = snap.sql_count
        base_params = snap.total_bound_params
        base_tmpls = snap.normalized_sql_templates
      } else {
        assert_eq(snap.sql_count, base_sql)
        assert_eq(snap.total_bound_params, base_params)
        assert_eq(snap.normalized_sql_templates, base_tmpls)
      }
      let r_cl = pg.query(
        "SELECT \"_version\", \"taken\" FROM \"c23_cu_slot\" WHERE \"id\" = $1",
        [@driver.SqlValue::Text(sid)],
      )
      let db_ver_cl = match r_cl[0].get_at(0) {
        Some(@driver.SqlValue::Int(v)) => v
        _ => fail("expected int db_ver_cl")
      }
      assert_eq(r_cl[0].get_at(1), Some(@driver.SqlValue::Int(0L)))
      assert_eq(db_ver_cl, 3L)
      match res_cl.outcome {
        @engine.DispatchOutcome::UpdatedVersion(entity="c23_cu_slot", version~) =>
          assert_eq(version, db_ver_cl)
        _ => fail("expected UpdatedVersion(c23_cu_slot) on close")
      }
    }
  })
}
