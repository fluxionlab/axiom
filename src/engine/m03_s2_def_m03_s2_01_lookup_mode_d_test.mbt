///|
/// Regression & PG 18 concurrency suite for `DEF-M03-S2-01`:
/// Verifies BOTH invariants for `ReadCommitted + Shared` Mode D interactions involving
/// `DerivedDef::Lookup` across all 3 failure classes:
///   1. `m03_s2_10`: Mutable `Lookup` pointer switch (`t_100 -> t_200` and `-> NULL`) with
///      parent `GroupAggregate(Sum/Average/Any/Every)` + `Extremum` and untouched sibling child
///      pointing to `t_300` (Probe 3 exact `500`, zero full-table or unprelocked `old_tid`/`t_300`
///      locking, plus PG 18 8-way concurrent stress).
///   2. `m03_s2_11`: `Branch(flag=false)` untouched `pointer_fk` + strictly read-only `Lookup`
///      (where `target_entity` is not in `prelocks`) read by Mode D `Patch` / `GateDecl` /
///      `SameRowScalar` (100% exact materialized `Lookup` reads, zero lock/version-bump on
///      `t_old`, zero `FOR NO KEY UPDATE` on unprelocked `target_entity`).
///   3. `m03_s2_12`: Reverse `Lookup` refresh under `ReadCommitted + Shared` Mode D with
///      multiple hosts pointing to each target (all hosts refreshed with exact `_version` &
///      `_Change_`, zero full-table lock on host/target, plus PG 18 concurrent stress).

///|
priv enum D01Tgt {
  Witness
}

///|
priv enum D01Parent {
  Witness
}

///|
priv enum D01Child {
  Witness
}

///|
priv enum D02Tgt {
  Witness
}

///|
priv enum D02Host {
  Witness
}

///|
priv enum D03Tgt {
  Witness
}

///|
priv enum D03Host {
  Witness
}

///|
priv struct D01SqlSpyTx {
  inner : &@driver.TransactionConn
  sqls : Array[String]
}

///|
impl @driver.TransactionConn for D01SqlSpyTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for D01SqlSpyTx with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for D01SqlSpyTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for D01SqlSpyTx with fn query(self, sql, params) {
  self.sqls.push(sql)
  self.inner.query(sql, params)
}

///|
impl @driver.TransactionConn for D01SqlSpyTx with fn execute(self, sql, params) {
  self.sqls.push(sql)
  self.inner.execute(sql, params)
}

///|
impl @driver.TransactionConn for D01SqlSpyTx with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for D01SqlSpyTx with fn release_savepoint(
  self,
  name,
) {
  self.inner.release_savepoint(name)
}

///|
impl @driver.TransactionConn for D01SqlSpyTx with fn rollback_to_savepoint(
  self,
  name,
) {
  self.inner.rollback_to_savepoint(name)
}

///|
impl @driver.TransactionConn for D01SqlSpyTx with fn last_constraint_name(self) {
  self.inner.last_constraint_name()
}

///|
priv struct D01SqlSpyDriver {
  inner : &@driver.DatabaseDriver
  sqls : Array[String]
  begun_isos : Array[@driver.IsolationLevel]
}

///|
fn D01SqlSpyDriver::new(inner : &@driver.DatabaseDriver) -> D01SqlSpyDriver {
  { inner, sqls: [], begun_isos: [], }
}

///|
fn D01SqlSpyDriver::reset(self : D01SqlSpyDriver) -> Unit {
  self.sqls.clear()
  self.begun_isos.clear()
}

///|
impl @driver.DatabaseDriver for D01SqlSpyDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for D01SqlSpyDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for D01SqlSpyDriver with fn query(self, sql, params) {
  self.sqls.push(sql)
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for D01SqlSpyDriver with fn execute(
  self,
  sql,
  params,
) {
  self.sqls.push(sql)
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for D01SqlSpyDriver with fn begin_transaction(
  self,
  iso,
) {
  self.begun_isos.push(iso)
  let raw_tx = self.inner.begin_transaction(iso)
  let spy_tx : D01SqlSpyTx = { inner: raw_tx, sqls: self.sqls, }
  spy_tx
}

///|
impl @driver.DatabaseDriver for D01SqlSpyDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for D01SqlSpyDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for D01SqlSpyDriver with fn close(self) {
  self.inner.close()
}

///|
fn d01_param(
  name : String,
  ty : @ontology.ColumnValueType,
  required~ : Bool = true,
) -> @ontology.ParamDecl {
  { name, value_type: ty, required, }
}

///|
fn d01_find_row(rows : Array[@driver.SqlRow], id : String) -> @driver.SqlRow {
  for r in rows {
    if r.get("id") == Some(@driver.SqlValue::Text(id)) {
      return r
    }
  }
  abort("row not found: \{id}")
}

///|
fn d01_match_id(param_name : String) -> @ontology.MatchSpec {
  @ontology.MatchSpec::MatchByColEq(
    target_col="id",
    scalar=@ontology.ScalarRef::ParamScalar(param_name),
    extra_filter=None,
  )
}

///|
async test "m03_s2_10_def_m03_s2_01_probe3_lookup_parent_aggs_extremum_mode_d: exact Sum/Avg/Any/Every/Extremum, zero unprelocked tgt lock, 0 deadlocks" {
  let (auth_t, ent_t, t_val) = @ontology.define_entity(
    D01Tgt::Witness,
    "d01_tgt",
    fn(m) { m.fact_int("val") },
  )
  let (auth_p, ent_p, (p_sum, p_avg, p_any, p_every, p_max, p_st)) = @ontology.define_entity(
    D01Parent::Witness,
    "d01_parent",
    fn(m) {
      let s = m.derived_int("sum_tval")
      let a = m.derived_decimal("avg_tval", precision=18, scale=2)
      let an = m.derived_bool("any_hi")
      let ev = m.derived_bool("every_ge_150")
      let mx = m.derived_int("max_tval")
      let st = m.state_col("state", states=["open"], initial_states=["open"])
      (s, a, an, ev, mx, st)
    },
  )
  let (auth_c, _ent_c, (c_pid, c_tid, c_tval, c_note, c_st)) = @ontology.define_entity(
    D01Child::Witness,
    "d01_child",
    fn(m) {
      let pid = m.fact_ref(ent_p, "pid")
      let tid = m.registered_ref(ent_t, "tid", nullable=true)
      let tval = m.derived_int("t_val")
      let note = m.registered_string("note")
      let st = m.state_col("state", states=["active", "moved"], initial_states=[
        "active",
      ])
      (pid, tid, tval, note, st)
    },
  )

  let d_tval = auth_c.define_derived(
    c_tval,
    @ontology.DerivedDef::Lookup(
      pointer_fk=@ontology.FkPair::new("tid"),
      target_entity="d01_tgt",
      target_col="val",
    ),
  )
  let d_sum = auth_p.define_derived(
    p_sum,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="d01_child",
      group_by_fks=[@ontology.FkPair::new("pid")],
      agg=@ontology.AggOp::Sum(@ontology.field_expr(c_tval)),
      filter=None,
    ),
  )
  let d_avg = auth_p.define_derived(
    p_avg,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="d01_child",
      group_by_fks=[@ontology.FkPair::new("pid")],
      agg=@ontology.AggOp::Average(
        expr=@ontology.field_expr(c_tval),
        rounding=@ontology.RoundingMode::HalfUp,
        out_precision=18,
        out_scale=2,
      ),
      filter=None,
    ),
  )
  let d_any = auth_p.define_derived(
    p_any,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="d01_child",
      group_by_fks=[@ontology.FkPair::new("pid")],
      agg=@ontology.AggOp::Any(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Gt,
          @ontology.field_expr(c_tval),
          @ontology.Expr::LitInt(250L),
        ),
      ),
      filter=None,
    ),
  )
  let d_every = auth_p.define_derived(
    p_every,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="d01_child",
      group_by_fks=[@ontology.FkPair::new("pid")],
      agg=@ontology.AggOp::Every(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Gte,
          @ontology.field_expr(c_tval),
          @ontology.Expr::LitInt(150L),
        ),
      ),
      filter=None,
    ),
  )
  let d_max = auth_p.define_derived(
    p_max,
    @ontology.DerivedDef::Extremum(
      source_entity="d01_child",
      group_by_fks=[@ontology.FkPair::new("pid")],
      kind=@ontology.ExtremumKind::Latest,
      order_col="t_val",
      value_col="t_val",
      filter=None,
    ),
  )

  let b_tgt = auth_t.export_birth(
    "b_tgt",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_t, t_val, @ontology.Expr::Param("val")),
    ]),
  )
  let b_parent = auth_p.export_birth(
    "b_parent",
    body=@ontology.patch_stmt([@ontology.birth_state(auth_p, p_st, "open")]),
  )
  let b_child = auth_c.export_birth(
    "b_child",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_c, c_pid, @ontology.Expr::Param("pid")),
      @ontology.birth_set(auth_c, c_tid, @ontology.Expr::Param("tid")),
      @ontology.birth_set(auth_c, c_note, @ontology.Expr::LitString("init")),
      @ontology.birth_state(auth_c, c_st, "active"),
    ]),
  )
  let t_repoint = auth_c.export_transition(
    "t_repoint",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_c, c_tid, @ontology.Expr::Param("new_tid")),
      @ontology.patch_set(auth_c, c_note, @ontology.Expr::Param("note")),
      @ontology.patch_state(auth_c, c_st, "moved"),
    ]),
  )
  let t_del_child = auth_c.export_transition(
    "t_del_child",
    body=@ontology.delete_stmt(auth_c),
  )

  let g_child_moved = auth_c.define_gate(
    "g_child_moved",
    entered_state="moved",
    predicate=@ontology.Expr::Binary(
      @ontology.BinaryOp::Or,
      @ontology.Expr::Unary(
        @ontology.UnaryOp::IsNull,
        @ontology.field_expr(c_tval),
      ),
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Gt,
        @ontology.field_expr(c_tval),
        @ontology.Expr::LitInt(0L),
      ),
    ),
    refusal_code="BAD_TVAL",
    decl_ordinal=1,
  )

  let mod_d01 = @ontology.SchemaModule::new(
    "m_d01_probe3",
    entities=[
      auth_t.build_spec(),
      auth_p.build_spec(derived=[d_sum, d_avg, d_any, d_every, d_max]),
      auth_c.build_spec(derived=[d_tval], gates=[g_child_moved]),
    ],
    interactions=[
      @ontology.InteractionDecl::new(
        "mk_tgt",
        params=[
          d01_param("id", @ontology.ColumnValueType::Text),
          d01_param("val", @ontology.ColumnValueType::Int64),
        ],
        actions=[
          @ontology.bind_birth_action(
            "a_mk_tgt",
            b_tgt,
            id_expr=@ontology.Expr::Param("id"),
          ),
        ],
      ),
      @ontology.InteractionDecl::new(
        "mk_parent",
        params=[d01_param("id", @ontology.ColumnValueType::Text)],
        actions=[
          @ontology.bind_birth_action(
            "a_mk_parent",
            b_parent,
            id_expr=@ontology.Expr::Param("id"),
          ),
        ],
      ),
      @ontology.InteractionDecl::new(
        "mk_child",
        params=[
          d01_param("id", @ontology.ColumnValueType::Text),
          d01_param("pid", @ontology.ColumnValueType::Text),
          d01_param("tid", @ontology.ColumnValueType::Text, required=false),
        ],
        actions=[
          @ontology.bind_birth_action(
            "a_mk_child",
            b_child,
            id_expr=@ontology.Expr::Param("id"),
          ),
        ],
      ),
      @ontology.InteractionDecl::new(
        "repoint_child",
        params=[
          d01_param("child_id", @ontology.ColumnValueType::Text),
          d01_param("new_tid", @ontology.ColumnValueType::Text, required=false),
          d01_param("note", @ontology.ColumnValueType::Text),
        ],
        actions=[
          @ontology.bind_action(
            "a_repoint",
            t_repoint,
            match_spec=d01_match_id("child_id"),
          ),
        ],
      ),
      @ontology.InteractionDecl::new(
        "del_child",
        params=[d01_param("child_id", @ontology.ColumnValueType::Text)],
        actions=[
          @ontology.bind_action(
            "a_del_child",
            t_del_child,
            match_spec=d01_match_id("child_id"),
          ),
        ],
      ),
    ],
  )

  let plan = @plan.compile_modules([mod_d01])
  let ip_rep = plan.interaction("repoint_child").unwrap()
  assert_eq(ip_rep.isolation, @plan.IsolationLevel::ReadCommitted)
  assert_true(
    match ip_rep.group_gate_mode {
      @plan.GroupGateMode::Shared(_) => true
      _ => false
    },
  )
  assert_eq(ip_rep.unified_prelocks.length(), 2)
  let ip_del = plan.interaction("del_child").unwrap()
  assert_eq(ip_del.isolation, @plan.IsolationLevel::ReadCommitted)

  @driver.with_isolated_pg_db("m3s2_10_d01_p3", max_connections=12, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let spy = D01SqlSpyDriver::new(pg)
    let eng = @engine.Engine::open(spy, plan)

    for pair in [("t_100", 100L), ("t_200", 200L), ("t_300", 300L)] {
      let _ = eng.dispatch(
        "mk_tgt",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text(pair.0)),
            ("val", @driver.SqlValue::Int(pair.1)),
          ]),
        ),
      )
    }
    for pid in ["p1", "p2"] {
      let _ = eng.dispatch(
        "mk_parent",
        input=@engine.DispatchInput::new(
          params=Map([("id", @driver.SqlValue::Text(pid))]),
        ),
      )
    }
    for
      c in [
        ("c1", "p1", "t_100"),
        ("c2", "p1", "t_300"),
        ("c3", "p2", "t_100"),
        ("c4", "p2", "t_200"),
      ] {
      let _ = eng.dispatch(
        "mk_child",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text(c.0)),
            ("pid", @driver.SqlValue::Text(c.1)),
            ("tid", @driver.SqlValue::Text(c.2)),
          ]),
        ),
      )
    }

    // Verify initial Probe 3 state (`p1.sum_tval == 400`)
    let p1_init = d01_find_row(eng.read_table("d01_parent"), "p1")
    assert_eq(p1_init.get("sum_tval"), Some(@driver.SqlValue::Int(400L)))
    assert_eq(
      p1_init.get("avg_tval"),
      Some(
        @driver.SqlValue::decimal_from_unscaled(
          @bigint.BigInt::from_int64(20000L),
          scale=2,
        ),
      ),
    )
    assert_eq(p1_init.get("any_hi"), Some(@driver.SqlValue::Bool(true)))
    assert_eq(p1_init.get("every_ge_150"), Some(@driver.SqlValue::Bool(false)))
    assert_eq(p1_init.get("max_tval"), Some(@driver.SqlValue::Int(300L)))

    let t100_v0 = d01_find_row(eng.read_table("d01_tgt"), "t_100").get(
      "_version",
    )
    let t300_v0 = d01_find_row(eng.read_table("d01_tgt"), "t_300").get(
      "_version",
    )

    // Execute Probe 3: `repoint_child(c1, new_tid="t_200")` via Mode D under `ReadCommitted + Shared`!
    spy.reset()
    eng.reset_executed_op_tags()
    let _ = eng.dispatch(
      "repoint_child",
      input=@engine.DispatchInput::new(
        params=Map([
          ("child_id", @driver.SqlValue::Text("c1")),
          ("new_tid", @driver.SqlValue::Text("t_200")),
          ("note", @driver.SqlValue::Text("moved_to_200")),
        ]),
      ),
    )
    assert_eq(spy.begun_isos[0], @driver.IsolationLevel::ReadCommitted)
    assert_true(
      eng
      .executed_op_tags()
      .contains(@sql_compiler.PlanOpTag::FoldReadLockedTag),
    )
    // Exact Probe 3 assertion: `sum_tval == 500` (NOT `600`!), `avg_tval == 250.00`,
    // `any_hi == true`, `every_ge_150 == true`, `max_tval == 300`!
    let p1_after = d01_find_row(eng.read_table("d01_parent"), "p1")
    assert_eq(p1_after.get("sum_tval"), Some(@driver.SqlValue::Int(500L)))
    // Lock-Order Invariant: NO full-table `FOR NO KEY UPDATE` on `d01_tgt`, `d01_parent`, or `d01_child`!
    for s in spy.sqls {
      if s.contains("FOR NO KEY UPDATE") {
        assert_true(s.contains("WHERE"))
      }
    }
    assert_eq(
      p1_after.get("avg_tval"),
      Some(
        @driver.SqlValue::decimal_from_unscaled(
          @bigint.BigInt::from_int64(25000L),
          scale=2,
        ),
      ),
    )
    assert_eq(p1_after.get("any_hi"), Some(@driver.SqlValue::Bool(true)))
    assert_eq(p1_after.get("every_ge_150"), Some(@driver.SqlValue::Bool(true)))
    assert_eq(p1_after.get("max_tval"), Some(@driver.SqlValue::Int(300L)))
    assert_eq(
      d01_find_row(eng.read_table("d01_child"), "c1").get("t_val"),
      Some(@driver.SqlValue::Int(200L)),
    )
    assert_eq(
      d01_find_row(eng.read_table("d01_child"), "c2").get("t_val"),
      Some(@driver.SqlValue::Int(300L)),
    )
    // Unprelocked old target `t_100` & sibling target `t_300` MUST NOT have version bumped!
    assert_eq(
      d01_find_row(eng.read_table("d01_tgt"), "t_100").get("_version"),
      t100_v0,
    )
    assert_eq(
      d01_find_row(eng.read_table("d01_tgt"), "t_300").get("_version"),
      t300_v0,
    )
    // Verify `_Change_` captured exact `t_100 -> t_200` on `c1.tid` and `p1._version` incremented!
    let chg_tid = pg.query(
      "SELECT \"old_val\", \"new_val\" FROM \"_Change_\" WHERE \"entity\" = 'd01_child' AND \"row_id\" = 'c1' AND \"col_name\" = 'tid' ORDER BY \"seq\" DESC LIMIT 1",
      [],
    )
    assert_eq(chg_tid.length(), 1)
    assert_eq(chg_tid[0].get_at(0), Some(@driver.SqlValue::Text("t_100")))
    assert_eq(chg_tid[0].get_at(1), Some(@driver.SqlValue::Text("t_200")))
    assert_true(
      match (p1_init.get("_version"), p1_after.get("_version")) {
        (Some(@driver.SqlValue::Int(v0)), Some(@driver.SqlValue::Int(v1))) =>
          v1 > v0
        _ => false
      },
    )

    // Test clearing nullable `pointer_fk := NULL` in `ReadCommitted + Shared` Mode D:
    // ZERO `FoldReadLocked` `FOR NO KEY UPDATE` on `d01_tgt`, ZERO target `_version` bump,
    // and exact `sum_tval == 300`, `avg_tval == 300.00`, `max_tval == 300`!
    let t200_v_before_null = d01_find_row(eng.read_table("d01_tgt"), "t_200").get(
      "_version",
    )
    spy.reset()
    let _ = eng.dispatch(
      "repoint_child",
      input=@engine.DispatchInput::new(
        params=Map([
          ("child_id", @driver.SqlValue::Text("c1")),
          ("new_tid", @driver.SqlValue::Null),
          ("note", @driver.SqlValue::Text("cleared")),
        ]),
      ),
    )
    for s in spy.sqls {
      assert_false(
        s.has_prefix("SELECT ") &&
        s.contains("FROM \"d01_tgt\"") &&
        s.contains("FOR NO KEY UPDATE"),
      )
    }
    assert_eq(
      d01_find_row(eng.read_table("d01_tgt"), "t_100").get("_version"),
      t100_v0,
    )
    assert_eq(
      d01_find_row(eng.read_table("d01_tgt"), "t_200").get("_version"),
      t200_v_before_null,
    )
    assert_eq(
      d01_find_row(eng.read_table("d01_tgt"), "t_300").get("_version"),
      t300_v0,
    )
    let p1_null = d01_find_row(eng.read_table("d01_parent"), "p1")
    assert_eq(p1_null.get("sum_tval"), Some(@driver.SqlValue::Int(300L)))
    assert_eq(
      p1_null.get("avg_tval"),
      Some(
        @driver.SqlValue::decimal_from_unscaled(
          @bigint.BigInt::from_int64(30000L),
          scale=2,
        ),
      ),
    )
    assert_eq(p1_null.get("max_tval"), Some(@driver.SqlValue::Int(300L)))

    // Test `del_child` (deleting a row with Lookup): exact parent aggregates!
    let _ = eng.dispatch(
      "del_child",
      input=@engine.DispatchInput::new(
        params=Map([("child_id", @driver.SqlValue::Text("c4"))]),
      ),
    )
    let p2_after_del = d01_find_row(eng.read_table("d01_parent"), "p2")
    assert_eq(p2_after_del.get("sum_tval"), Some(@driver.SqlValue::Int(100L)))
    assert_eq(p2_after_del.get("max_tval"), Some(@driver.SqlValue::Int(100L)))

    // Restore `c1` to `t_100` then run 8-way PG 18 concurrent `repoint_child` across `p1` & `p2`:
    // MUST yield 0 deadlocks, 0 `RetryExhausted`, and 100% exact aggregate parity!
    let _ = eng.dispatch(
      "repoint_child",
      input=@engine.DispatchInput::new(
        params=Map([
          ("child_id", @driver.SqlValue::Text("c1")),
          ("new_tid", @driver.SqlValue::Text("t_100")),
          ("note", @driver.SqlValue::Text("restore")),
        ]),
      ),
    )
    let eng_conc = @engine.Engine::open(pg, plan)
    let mut deadlocks : Int32 = 0
    let mut retries_ex : Int32 = 0
    let mut other_err : Int32 = 0
    @async.with_task_group(fn(group) {
      for w = 0; w < 8; w = w + 1 {
        let wi = w
        group.spawn_bg(async fn() {
          for step = 0; step < 6; step = step + 1 {
            try {
              let cid = if wi % 2 == 0 { "c1" } else { "c3" }
              let tgt = if (wi + step) % 3 == 0 {
                "t_100"
              } else if (wi + step) % 3 == 1 {
                "t_200"
              } else {
                "t_300"
              }
              let _ = eng_conc.dispatch(
                "repoint_child",
                input=@engine.DispatchInput::new(
                  params=Map([
                    ("child_id", @driver.SqlValue::Text(cid)),
                    ("new_tid", @driver.SqlValue::Text(tgt)),
                    ("note", @driver.SqlValue::Text("w\{wi}_s\{step}")),
                  ]),
                ),
              )
            } catch {
              @engine.EngineError::RetryExhausted(last_sqlstate~, ..) => {
                retries_ex = retries_ex + 1
                if last_sqlstate == Some("40P01") {
                  deadlocks = deadlocks + 1
                }
              }
              _ => other_err = other_err + 1
            }
          }
        })
      }
    })
    assert_eq(deadlocks, 0)
    assert_eq(retries_ex, 0)
    assert_eq(other_err, 0)

    // Verify 100% SQL ground-truth parity on EVERY parent (`p1` and `p2`)!
    let check_rows = pg.query(
      "SELECT p.\"id\", p.\"sum_tval\", COALESCE(SUM(t.\"val\"), 0)::bigint, p.\"max_tval\", MAX(t.\"val\")::bigint FROM \"d01_parent\" AS p LEFT JOIN \"d01_child\" AS c ON c.\"pid\" = p.\"id\" LEFT JOIN \"d01_tgt\" AS t ON t.\"id\" = c.\"tid\" GROUP BY p.\"id\", p.\"sum_tval\", p.\"max_tval\" ORDER BY p.\"id\"",
      [],
    )
    assert_eq(check_rows.length(), 2)
    for r in check_rows {
      assert_eq(r.get_at(1), r.get_at(2))
      assert_eq(r.get_at(3), r.get_at(4))
    }
  })
}

///|
async test "m03_s2_11_def_m03_s2_01_branch_false_and_readonly_lookup_mode_d: Branch(flag=false) and read-only Lookup preserve exact Patch/Gate/SameRowScalar with 0 unprelocked tgt lock" {
  let (auth_t, ent_t, t_val) = @ontology.define_entity(
    D02Tgt::Witness,
    "d02_tgt",
    fn(m) { m.fact_int("val") },
  )
  let (auth_h, _ent_h, (h_tid, h_tval, h_doubled, h_snap, h_note, h_st)) = @ontology.define_entity(
    D02Host::Witness,
    "d02_host",
    fn(m) {
      let tid = m.registered_ref(ent_t, "tid")
      let tval = m.derived_int("t_val")
      let dbl = m.derived_int("doubled")
      let snap = m.registered_int("snapshot_val")
      let note = m.registered_string("note")
      let st = m.state_col("state", states=["open", "checked"], initial_states=[
        "open",
      ])
      (tid, tval, dbl, snap, note, st)
    },
  )

  let d_tval = auth_h.define_derived(
    h_tval,
    @ontology.DerivedDef::Lookup(
      pointer_fk=@ontology.FkPair::new("tid"),
      target_entity="d02_tgt",
      target_col="val",
    ),
  )
  let d_dbl = auth_h.define_derived(
    h_doubled,
    @ontology.DerivedDef::SameRowScalar(
      expr=@ontology.Expr::Binary(
        @ontology.BinaryOp::Mul,
        @ontology.field_expr(h_tval),
        @ontology.Expr::LitInt(2L),
      ),
    ),
  )

  let b_t = auth_t.export_birth(
    "b_d02_t",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_t, t_val, @ontology.Expr::Param("val")),
    ]),
  )
  let b_h = auth_h.export_birth(
    "b_d02_h",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_h, h_tid, @ontology.Expr::Param("tid")),
      @ontology.birth_set(auth_h, h_snap, @ontology.Expr::LitInt(0L)),
      @ontology.birth_set(auth_h, h_note, @ontology.Expr::LitString("init")),
      @ontology.birth_state(auth_h, h_st, "open"),
    ]),
  )
  let t_branch = auth_h.export_transition(
    "t_d02_branch",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::LitBool(false),
      then_branch=@ontology.TransitionStmt::Refuse(
        code="UNREACHABLE",
        branch_ordinal=0,
      ),
      else_branch=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Param("do_repoint"),
        then_branch=@ontology.patch_stmt([
          @ontology.patch_set(auth_h, h_tid, @ontology.Expr::Param("new_tid")),
          @ontology.patch_set(auth_h, h_snap, @ontology.field_expr(h_tval)),
          @ontology.patch_set(
            auth_h,
            h_note,
            @ontology.Expr::LitString("moved"),
          ),
          @ontology.patch_state(auth_h, h_st, "checked"),
        ]),
        else_branch=@ontology.patch_stmt([
          @ontology.patch_set(auth_h, h_snap, @ontology.field_expr(h_tval)),
          @ontology.patch_set(auth_h, h_note, @ontology.Expr::LitString("kept")),
          @ontology.patch_state(auth_h, h_st, "checked"),
        ]),
      ),
    ),
  )
  let t_ro_check = auth_h.export_transition(
    "t_d02_ro_check",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::LitBool(false),
      then_branch=@ontology.TransitionStmt::Refuse(
        code="UNREACHABLE",
        branch_ordinal=0,
      ),
      else_branch=@ontology.patch_stmt([
        @ontology.patch_set(auth_h, h_snap, @ontology.field_expr(h_tval)),
        @ontology.patch_set(auth_h, h_note, @ontology.Expr::LitString("ro_ok")),
        @ontology.patch_state(auth_h, h_st, "checked"),
      ]),
    ),
  )

  let g_d02_checked = auth_h.define_gate(
    "g_d02_checked",
    entered_state="checked",
    predicate=@ontology.Expr::Binary(
      @ontology.BinaryOp::Gte,
      @ontology.field_expr(h_tval),
      @ontology.Expr::LitInt(100L),
    ),
    refusal_code="TVAL_TOO_SMALL",
    decl_ordinal=1,
  )

  let mod_d02 = @ontology.SchemaModule::new(
    "m_d02_branch_ro",
    entities=[
      auth_t.build_spec(),
      auth_h.build_spec(derived=[d_tval, d_dbl], gates=[g_d02_checked]),
    ],
    interactions=[
      @ontology.InteractionDecl::new(
        "mk_t",
        params=[
          d01_param("id", @ontology.ColumnValueType::Text),
          d01_param("val", @ontology.ColumnValueType::Int64),
        ],
        actions=[
          @ontology.bind_birth_action(
            "a_mk_t",
            b_t,
            id_expr=@ontology.Expr::Param("id"),
          ),
        ],
      ),
      @ontology.InteractionDecl::new(
        "mk_h",
        params=[
          d01_param("id", @ontology.ColumnValueType::Text),
          d01_param("tid", @ontology.ColumnValueType::Text),
        ],
        actions=[
          @ontology.bind_birth_action(
            "a_mk_h",
            b_h,
            id_expr=@ontology.Expr::Param("id"),
          ),
        ],
      ),
      @ontology.InteractionDecl::new(
        "branch_repoint_or_check",
        params=[
          d01_param("host_id", @ontology.ColumnValueType::Text),
          d01_param("do_repoint", @ontology.ColumnValueType::Bool),
          d01_param("new_tid", @ontology.ColumnValueType::Text),
        ],
        actions=[
          @ontology.bind_action(
            "a_branch",
            t_branch,
            match_spec=d01_match_id("host_id"),
          ),
        ],
      ),
      @ontology.InteractionDecl::new(
        "readonly_check_lookup",
        params=[d01_param("host_id", @ontology.ColumnValueType::Text)],
        actions=[
          @ontology.bind_action(
            "a_ro_check",
            t_ro_check,
            match_spec=d01_match_id("host_id"),
          ),
        ],
      ),
    ],
  )

  let plan = @plan.compile_modules([mod_d02])
  let ip_br = plan.interaction("branch_repoint_or_check").unwrap()
  assert_eq(ip_br.isolation, @plan.IsolationLevel::ReadCommitted)
  assert_true(
    match ip_br.group_gate_mode {
      @plan.GroupGateMode::Shared(_) => true
      _ => false
    },
  )
  let ip_ro = plan.interaction("readonly_check_lookup").unwrap()
  assert_eq(ip_ro.isolation, @plan.IsolationLevel::ReadCommitted)
  assert_true(
    match ip_ro.group_gate_mode {
      @plan.GroupGateMode::Shared(_) => true
      _ => false
    },
  )

  @driver.with_isolated_pg_db("m3s2_11_d02_br", max_connections=10, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let spy = D01SqlSpyDriver::new(pg)
    let eng = @engine.Engine::open(spy, plan)

    for pair in [("t_100", 100L), ("t_200", 200L)] {
      let _ = eng.dispatch(
        "mk_t",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text(pair.0)),
            ("val", @driver.SqlValue::Int(pair.1)),
          ]),
        ),
      )
    }
    for hid in ["h1", "h2"] {
      let _ = eng.dispatch(
        "mk_h",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text(hid)),
            ("tid", @driver.SqlValue::Text("t_100")),
          ]),
        ),
      )
    }

    let t100_v0 = d01_find_row(eng.read_table("d02_tgt"), "t_100").get(
      "_version",
    )

    // 1. `Branch(do_repoint=false)` in Mode D under `ReadCommitted + Shared`:
    //    `h1.tid` stays `t_100` (unprelocked!); `Patch`, `GateDecl`, and `SameRowScalar` MUST all
    //    observe `t_val == 100` while emitting ZERO lock/version-bump on `t_100`!
    spy.reset()
    eng.reset_executed_op_tags()
    let _ = eng.dispatch(
      "branch_repoint_or_check",
      input=@engine.DispatchInput::new(
        params=Map([
          ("host_id", @driver.SqlValue::Text("h1")),
          ("do_repoint", @driver.SqlValue::Bool(false)),
          ("new_tid", @driver.SqlValue::Text("t_200")),
        ]),
      ),
    )
    assert_eq(spy.begun_isos[0], @driver.IsolationLevel::ReadCommitted)
    assert_true(
      eng
      .executed_op_tags()
      .contains(@sql_compiler.PlanOpTag::FoldReadLockedTag),
    )
    for s in spy.sqls {
      if s.contains("FOR NO KEY UPDATE") {
        assert_true(s.contains("WHERE"))
      }
    }
    let h1_after = d01_find_row(eng.read_table("d02_host"), "h1")
    assert_eq(h1_after.get("tid"), Some(@driver.SqlValue::Text("t_100")))
    assert_eq(h1_after.get("t_val"), Some(@driver.SqlValue::Int(100L)))
    assert_eq(h1_after.get("doubled"), Some(@driver.SqlValue::Int(200L)))
    assert_eq(h1_after.get("snapshot_val"), Some(@driver.SqlValue::Int(100L)))
    assert_eq(h1_after.get("state"), Some(@driver.SqlValue::Text("checked")))
    assert_eq(
      d01_find_row(eng.read_table("d02_tgt"), "t_100").get("_version"),
      t100_v0,
    )

    // 2. Strictly read-only `Lookup` in Mode D (`d02_tgt` is NOT in `prelocks` at all!):
    //    MUST emit ZERO `FOR NO KEY UPDATE` SQL touching `d02_tgt`, and observe exact `t_val == 100`!
    spy.reset()
    eng.reset_executed_op_tags()
    let _ = eng.dispatch(
      "readonly_check_lookup",
      input=@engine.DispatchInput::new(
        params=Map([("host_id", @driver.SqlValue::Text("h2"))]),
      ),
    )
    assert_eq(spy.begun_isos[0], @driver.IsolationLevel::ReadCommitted)
    assert_true(
      eng
      .executed_op_tags()
      .contains(@sql_compiler.PlanOpTag::FoldReadLockedTag),
    )
    for s in spy.sqls {
      assert_false(
        s.contains("FROM \"d02_tgt\"") && s.contains("FOR NO KEY UPDATE"),
      )
    }
    let h2_after = d01_find_row(eng.read_table("d02_host"), "h2")
    assert_eq(h2_after.get("t_val"), Some(@driver.SqlValue::Int(100L)))
    assert_eq(h2_after.get("doubled"), Some(@driver.SqlValue::Int(200L)))
    assert_eq(h2_after.get("snapshot_val"), Some(@driver.SqlValue::Int(100L)))
    assert_eq(
      d01_find_row(eng.read_table("d02_tgt"), "t_100").get("_version"),
      t100_v0,
    )

    // 3. `Branch(do_repoint=true)` in Mode D: `h1.tid` switches `t_100 -> t_200`,
    //    `snapshot_val` reads `s0` (`100`), post-layer `t_val == 200`, `doubled == 400`,
    //    and `t_100._version` STILL unchanged!
    let _ = eng.dispatch(
      "branch_repoint_or_check",
      input=@engine.DispatchInput::new(
        params=Map([
          ("host_id", @driver.SqlValue::Text("h1")),
          ("do_repoint", @driver.SqlValue::Bool(true)),
          ("new_tid", @driver.SqlValue::Text("t_200")),
        ]),
      ),
    )
    let h1_moved = d01_find_row(eng.read_table("d02_host"), "h1")
    assert_eq(h1_moved.get("tid"), Some(@driver.SqlValue::Text("t_200")))
    assert_eq(h1_moved.get("t_val"), Some(@driver.SqlValue::Int(200L)))
    assert_eq(h1_moved.get("doubled"), Some(@driver.SqlValue::Int(400L)))
    assert_eq(h1_moved.get("snapshot_val"), Some(@driver.SqlValue::Int(100L)))
    assert_eq(
      d01_find_row(eng.read_table("d02_tgt"), "t_100").get("_version"),
      t100_v0,
    )
  })
}

///|
async test "m03_s2_12_def_m03_s2_01_reverse_lookup_multi_host_mode_d: reverse Lookup refreshes ALL hosts under ReadCommitted + Shared with scoped locks and 0 deadlocks" {
  let (auth_t, ent_t, (t_val, t_st)) = @ontology.define_entity(
    D03Tgt::Witness,
    "d03_tgt",
    fn(m) {
      let v = m.registered_int("val")
      let st = m.state_col("state", states=["active", "updated"], initial_states=[
        "active",
      ])
      (v, st)
    },
  )
  let (auth_h, _ent_h, (h_tid, h_val, h_dbl, h_st)) = @ontology.define_entity(
    D03Host::Witness,
    "d03_host",
    fn(m) {
      let tid = m.fact_ref(ent_t, "tid")
      let v = m.derived_int("h_val")
      let d = m.derived_int("h_doubled")
      let st = m.state_col("state", states=["live"], initial_states=["live"])
      (tid, v, d, st)
    },
  )

  let d_hval = auth_h.define_derived(
    h_val,
    @ontology.DerivedDef::Lookup(
      pointer_fk=@ontology.FkPair::new("tid"),
      target_entity="d03_tgt",
      target_col="val",
    ),
  )
  let d_hdbl = auth_h.define_derived(
    h_dbl,
    @ontology.DerivedDef::SameRowScalar(
      expr=@ontology.Expr::Binary(
        @ontology.BinaryOp::Mul,
        @ontology.field_expr(h_val),
        @ontology.Expr::LitInt(2L),
      ),
    ),
  )

  let b_t = auth_t.export_birth(
    "b_d03_t",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_t, t_val, @ontology.Expr::Param("val")),
      @ontology.birth_state(auth_t, t_st, "active"),
    ]),
  )
  let b_h = auth_h.export_birth(
    "b_d03_h",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_h, h_tid, @ontology.Expr::Param("tid")),
      @ontology.birth_state(auth_h, h_st, "live"),
    ]),
  )
  let t_bump = auth_t.export_transition(
    "t_d03_bump",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Gt,
        @ontology.Expr::Param("new_val"),
        @ontology.Expr::LitInt(0L),
      ),
      then_branch=@ontology.patch_stmt([
        @ontology.patch_set(auth_t, t_val, @ontology.Expr::Param("new_val")),
        @ontology.patch_state(auth_t, t_st, "updated"),
      ]),
      else_branch=@ontology.TransitionStmt::Refuse(
        code="NON_POS_VAL",
        branch_ordinal=0,
      ),
    ),
  )

  let g_d03_updated = auth_t.define_gate(
    "g_d03_updated",
    entered_state="updated",
    predicate=@ontology.Expr::Binary(
      @ontology.BinaryOp::Gt,
      @ontology.field_expr(t_val),
      @ontology.Expr::LitInt(0L),
    ),
    refusal_code="NON_POS_VAL",
    decl_ordinal=1,
  )

  let mod_d03 = @ontology.SchemaModule::new(
    "m_d03_rev_lkp",
    entities=[
      auth_t.build_spec(gates=[g_d03_updated]),
      auth_h.build_spec(derived=[d_hval, d_hdbl]),
    ],
    interactions=[
      @ontology.InteractionDecl::new(
        "mk_t",
        params=[
          d01_param("id", @ontology.ColumnValueType::Text),
          d01_param("val", @ontology.ColumnValueType::Int64),
        ],
        actions=[
          @ontology.bind_birth_action(
            "a_mk_t",
            b_t,
            id_expr=@ontology.Expr::Param("id"),
          ),
        ],
      ),
      @ontology.InteractionDecl::new(
        "mk_h",
        params=[
          d01_param("id", @ontology.ColumnValueType::Text),
          d01_param("tid", @ontology.ColumnValueType::Text),
        ],
        actions=[
          @ontology.bind_birth_action(
            "a_mk_h",
            b_h,
            id_expr=@ontology.Expr::Param("id"),
          ),
        ],
      ),
      @ontology.InteractionDecl::new(
        "bump_tgt_mode_d",
        params=[
          d01_param("tgt_id", @ontology.ColumnValueType::Text),
          d01_param("new_val", @ontology.ColumnValueType::Int64),
        ],
        actions=[
          @ontology.bind_action(
            "a_bump_t",
            t_bump,
            match_spec=d01_match_id("tgt_id"),
          ),
        ],
      ),
    ],
  )

  let plan = @plan.compile_modules([mod_d03])
  let ip_bump = plan.interaction("bump_tgt_mode_d").unwrap()
  assert_eq(ip_bump.isolation, @plan.IsolationLevel::ReadCommitted)
  assert_true(
    match ip_bump.group_gate_mode {
      @plan.GroupGateMode::Shared(_) => true
      _ => false
    },
  )

  @driver.with_isolated_pg_db("m3s2_12_d03_rev", max_connections=12, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let spy = D01SqlSpyDriver::new(pg)
    let eng = @engine.Engine::open(spy, plan)

    for pair in [("t1", 10L), ("t2", 20L)] {
      let _ = eng.dispatch(
        "mk_t",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text(pair.0)),
            ("val", @driver.SqlValue::Int(pair.1)),
          ]),
        ),
      )
    }
    for
      h in [
        ("h1_a", "t1"),
        ("h1_b", "t1"),
        ("h1_c", "t1"),
        ("h2_a", "t2"),
        ("h2_b", "t2"),
      ] {
      let _ = eng.dispatch(
        "mk_h",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text(h.0)),
            ("tid", @driver.SqlValue::Text(h.1)),
          ]),
        ),
      )
    }

    // Update `t1` -> 77 under `ReadCommitted + Shared` Mode D:
    // ALL 3 hosts of `t1` MUST refresh (`h_val=77, h_doubled=154`), `t2`'s hosts untouched,
    // and ZERO full-table `FOR NO KEY UPDATE` on `d03_tgt` or `d03_host`!
    spy.reset()
    eng.reset_executed_op_tags()
    let _ = eng.dispatch(
      "bump_tgt_mode_d",
      input=@engine.DispatchInput::new(
        params=Map([
          ("tgt_id", @driver.SqlValue::Text("t1")),
          ("new_val", @driver.SqlValue::Int(77L)),
        ]),
      ),
    )
    assert_eq(spy.begun_isos[0], @driver.IsolationLevel::ReadCommitted)
    assert_true(
      eng
      .executed_op_tags()
      .contains(@sql_compiler.PlanOpTag::FoldReadLockedTag),
    )
    for s in spy.sqls {
      if s.contains("FOR NO KEY UPDATE") {
        assert_true(s.contains("WHERE"))
      }
    }
    let hosts = eng.read_table("d03_host")
    for hid in ["h1_a", "h1_b", "h1_c"] {
      let r = d01_find_row(hosts, hid)
      assert_eq(r.get("h_val"), Some(@driver.SqlValue::Int(77L)))
      assert_eq(r.get("h_doubled"), Some(@driver.SqlValue::Int(154L)))
      assert_eq(r.get("_version"), Some(@driver.SqlValue::Int(2L)))
    }
    for hid in ["h2_a", "h2_b"] {
      let r = d01_find_row(hosts, hid)
      assert_eq(r.get("h_val"), Some(@driver.SqlValue::Int(20L)))
      assert_eq(r.get("h_doubled"), Some(@driver.SqlValue::Int(40L)))
      assert_eq(r.get("_version"), Some(@driver.SqlValue::Int(1L)))
    }

    // 8-way PG 18 concurrent `bump_tgt_mode_d` across `t1` and `t2`:
    // MUST yield 0 deadlocks, 0 `RetryExhausted`, and exact `h_val == t.val`, `h_doubled == t.val * 2`!
    let eng_conc = @engine.Engine::open(pg, plan)
    let mut deadlocks : Int32 = 0
    let mut retries_ex : Int32 = 0
    let mut other_err : Int32 = 0
    @async.with_task_group(fn(group) {
      for w = 0; w < 8; w = w + 1 {
        let wi = w
        group.spawn_bg(async fn() {
          for step = 0; step < 8; step = step + 1 {
            try {
              let tid = if wi % 2 == 0 { "t1" } else { "t2" }
              let _ = eng_conc.dispatch(
                "bump_tgt_mode_d",
                input=@engine.DispatchInput::new(
                  params=Map([
                    ("tgt_id", @driver.SqlValue::Text(tid)),
                    (
                      "new_val",
                      @driver.SqlValue::Int(100L + (wi * 10 + step).to_int64()),
                    ),
                  ]),
                ),
              )
            } catch {
              @engine.EngineError::RetryExhausted(last_sqlstate~, ..) => {
                retries_ex = retries_ex + 1
                if last_sqlstate == Some("40P01") {
                  deadlocks = deadlocks + 1
                }
              }
              _ => other_err = other_err + 1
            }
          }
        })
      }
    })
    assert_eq(deadlocks, 0)
    assert_eq(retries_ex, 0)
    assert_eq(other_err, 0)

    let parity = pg.query(
      "SELECT COUNT(*)::bigint FROM \"d03_host\" AS h JOIN \"d03_tgt\" AS t ON t.\"id\" = h.\"tid\" WHERE h.\"h_val\" IS DISTINCT FROM t.\"val\" OR h.\"h_doubled\" IS DISTINCT FROM (t.\"val\" * 2)",
      [],
    )
    assert_eq(parity[0].get_at(0), Some(@driver.SqlValue::Int(0L)))
  })
}
