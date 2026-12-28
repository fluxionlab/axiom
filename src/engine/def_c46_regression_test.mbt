///|
/// Regression suite for `DEF-C46-01` (`M-05 / S5.1` red-first closure):
///   - Verifies that any mixed Mode C / Mode D non-WAR-cycle layer strictly preserves
///     `(war_ord, G_tbl entity_lock_order)` lock acquisition order across:
///     (a) Uncoupled `[D1, C1, D2]` (`p46_a < p46_b < p46_c`), keeping `p46_b` in
///         zero-row-pull Mode C (0 `FoldReadLocked` pulls on `p46_b`);
///     (b) 5-entity alternating `[C0, D1, C1, D2, C2]` (`p46_0 < ... < p46_4`),
///         keeping `p46_0`, `p46_2`, `p46_4` in zero-row-pull Mode C;
///     (c) Coupled `[D1, C1, D2]` where `D2` reads `D1`'s `s0` via `Expr::EntityCol`
///         while `C1` sits strictly between `D1` and `D2` in `G_tbl` order — asserting
///         strict `p46_ca -> p46_cb -> p46_cc` lock order AND exact `s0` preservation;
///     (d) Multi-connection PG 18.7 concurrent interleaving of `[D1, C1, D2]` cascade
///         (`p46_a -> p46_b -> p46_c`) against concurrent `p46_b -> p46_c` updates,
///         asserting `pg_stat_database.deadlocks` delta == 0.

///|
priv enum C46Root {
  Witness
}

///|
priv enum C46A {
  Witness
}

///|
priv enum C46B {
  Witness
}

///|
priv enum C46C {
  Witness
}

///|
priv enum C46Alt0 {
  Witness
}

///|
priv enum C46Alt1 {
  Witness
}

///|
priv enum C46Alt2 {
  Witness
}

///|
priv enum C46Alt3 {
  Witness
}

///|
priv enum C46Alt4 {
  Witness
}

///|
fn c46_extract_lock_seq(
  captured : Array[(String, Array[@driver.SqlValue])],
  targets : Array[String],
) -> Array[String] {
  let seq : Array[String] = []
  let seen : Map[String, Bool] = Map([])
  for entry in captured {
    let sql = entry.0
    for ent in targets {
      if seen.contains(ent) {
        continue
      }
      let q_ent = "\"\{ent}\""
      let locks_ent = (
          sql.contains("FROM \{q_ent}") &&
          (sql.contains("FOR NO KEY UPDATE") || sql.contains("FOR UPDATE"))
        ) ||
        sql.contains("UPDATE \{q_ent} AS t SET")
      if locks_ent {
        seen[ent] = true
        seq.push(ent)
      }
    }
  }
  seq
}

///|
fn c46_has_fold_read(
  captured : Array[(String, Array[@driver.SqlValue])],
  ent : String,
) -> Bool {
  let q_ent = "\"\{ent}\""
  for entry in captured {
    let sql = entry.0
    if sql.has_prefix("SELECT \"id\", \"_version\"") &&
      sql.contains("FROM \{q_ent}") &&
      sql.contains("FOR NO KEY UPDATE") {
      return true
    }
  }
  false
}

///|
async fn c46_pg_deadlocks(pg : &@driver.DatabaseDriver) -> Int64 {
  let rows = pg.query(
    "SELECT deadlocks::bigint FROM pg_stat_database WHERE datname = current_database()",
    [],
  )
  match rows[0].get_at(0) {
    Some(@driver.SqlValue::Int(n)) => n
    Some(@driver.SqlValue::Text(s)) => {
      let mut acc = 0L
      for ch in s {
        if ch >= '0' && ch <= '9' {
          acc = acc * 10L + (ch.to_int() - '0'.to_int()).to_int64()
        }
      }
      acc
    }
    _ => 0L
  }
}

///|
async test "def_c46_01: mixed Mode C/D [D1,C1,D2], [C0,D1,C1,D2,C2], coupled s0, and concurrent 0-deadlock" {
  @driver.with_isolated_pg_db("def_c46_01", max_connections=6, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw

    // =========================================================================
    // (a) Uncoupled [D1, C1, D2]: p46_a (Mode D) < p46_b (Mode C) < p46_c (Mode D)
    // =========================================================================
    let (auth_r, ent_r, r_st) = @ontology.define_entity(
      C46Root::Witness,
      "p46_root",
      fn(m) {
        m.state_col("state", states=["open", "closed"], initial_states=["open"])
      },
    )
    let (auth_a, _ent_a, (a_r, a_st, a_block)) = @ontology.define_entity(
      C46A::Witness,
      "p46_a",
      fn(m) {
        (
          m.fact_ref(ent_r, "root_id"),
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
          m.fact_bool("block_close"),
        )
      },
    )
    let (auth_b, _ent_b, (b_r, b_st, b_note)) = @ontology.define_entity(
      C46B::Witness,
      "p46_b",
      fn(m) {
        (
          m.fact_ref(ent_r, "root_id"),
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
          m.registered_string("note"),
        )
      },
    )
    let (auth_c, _ent_c, (c_r, c_st, c_block, c_note)) = @ontology.define_entity(
      C46C::Witness,
      "p46_c",
      fn(m) {
        (
          m.fact_ref(ent_r, "root_id"),
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
          m.fact_bool("block_close"),
          m.registered_string("note"),
        )
      },
    )

    let b_root = auth_r.export_birth(
      "b_root",
      body=@ontology.patch_stmt([@ontology.birth_state(auth_r, r_st, "open")]),
    )
    let t_root_close = auth_r.export_transition(
      "t_root_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([@ontology.patch_state(auth_r, r_st, "closed")]),
    )

    let b_a = auth_a.export_birth(
      "b_a",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_a, a_r, @ontology.Expr::Param("root_id")),
        @ontology.birth_state(auth_a, a_st, "open"),
        @ontology.birth_set(auth_a, a_block, @ontology.Expr::Param("block")),
      ]),
    )
    let t_a_close = auth_a.export_transition(
      "t_a_close",
      from_states=Some(["open"]),
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(a_block),
          @ontology.Expr::LitBool(true),
        ),
        then_branch=@ontology.TransitionStmt::Refuse(
          code="A_BLOCKED",
          branch_ordinal=0,
        ),
        else_branch=@ontology.patch_stmt([
          @ontology.patch_state(auth_a, a_st, "closed"),
        ]),
      ),
    )

    let b_b = auth_b.export_birth(
      "b_b",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_b, b_r, @ontology.Expr::Param("root_id")),
        @ontology.birth_state(auth_b, b_st, "open"),
        @ontology.birth_set(auth_b, b_note, @ontology.Expr::LitString("init")),
      ]),
    )
    let t_b_close = auth_b.export_transition(
      "t_b_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_b, b_st, "closed"),
        @ontology.patch_set(auth_b, b_note, @ontology.Expr::LitString("closed")),
      ]),
    )
    let t_b_touch = auth_b.export_transition(
      "t_b_touch",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_b, b_note, @ontology.Expr::Param("note")),
      ]),
    )

    let b_c = auth_c.export_birth(
      "b_c",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_c, c_r, @ontology.Expr::Param("root_id")),
        @ontology.birth_state(auth_c, c_st, "open"),
        @ontology.birth_set(auth_c, c_block, @ontology.Expr::Param("block")),
        @ontology.birth_set(auth_c, c_note, @ontology.Expr::LitString("init")),
      ]),
    )
    let t_c_close = auth_c.export_transition(
      "t_c_close",
      from_states=Some(["open"]),
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(c_block),
          @ontology.Expr::LitBool(true),
        ),
        then_branch=@ontology.TransitionStmt::Refuse(
          code="C_BLOCKED",
          branch_ordinal=0,
        ),
        else_branch=@ontology.patch_stmt([
          @ontology.patch_state(auth_c, c_st, "closed"),
          @ontology.patch_set(
            auth_c,
            c_note,
            @ontology.Expr::LitString("closed"),
          ),
        ]),
      ),
    )
    let t_c_touch = auth_c.export_transition(
      "t_c_touch",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_c, c_note, @ontology.Expr::Param("note")),
      ]),
    )

    let mod_dcd = @ontology.SchemaModule::new(
      "m_c46_dcd",
      entities=[
        auth_r.build_spec(),
        auth_a.build_spec(),
        auth_b.build_spec(),
        auth_c.build_spec(),
      ],
      interactions=[
        @ontology.InteractionDecl::new(
          "mk_r",
          params=[deact_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_birth_action(
              "a_mk_r",
              b_root,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "mk_children",
          params=[
            deact_param("root_id", @ontology.ColumnValueType::Text),
            deact_param("a_id", @ontology.ColumnValueType::Text),
            deact_param("b_id", @ontology.ColumnValueType::Text),
            deact_param("c_id", @ontology.ColumnValueType::Text),
            deact_param("block", @ontology.ColumnValueType::Bool),
          ],
          actions=[
            @ontology.bind_birth_action(
              "a_mk_a",
              b_a,
              id_expr=@ontology.Expr::Param("a_id"),
            ),
            @ontology.bind_birth_action(
              "a_mk_b",
              b_b,
              id_expr=@ontology.Expr::Param("b_id"),
            ),
            @ontology.bind_birth_action(
              "a_mk_c",
              b_c,
              id_expr=@ontology.Expr::Param("c_id"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "close_r",
          params=[deact_param("root_id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "a_close_r",
              t_root_close,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("root_id"),
                extra_filter=None,
              ),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "touch_b_c",
          params=[
            deact_param("b_id", @ontology.ColumnValueType::Text),
            deact_param("c_id", @ontology.ColumnValueType::Text),
            deact_param("note", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_action(
              "a_tb",
              t_b_touch,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("b_id"),
                extra_filter=None,
              ),
            ),
            @ontology.bind_action(
              "a_tc",
              t_c_touch,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("c_id"),
                extra_filter=None,
              ),
            ),
          ],
        ),
      ],
      cascade_rules=[
        @ontology.bind_transition_on_enter(
          "r_close_a",
          ent_r,
          cause_state="closed",
          t_a_close,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="root_id",
            scalar=@ontology.ScalarRef::CausePkScalar,
            extra_filter=None,
          ),
        ),
        @ontology.bind_transition_on_enter(
          "r_close_b",
          ent_r,
          cause_state="closed",
          t_b_close,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="root_id",
            scalar=@ontology.ScalarRef::CausePkScalar,
            extra_filter=None,
          ),
        ),
        @ontology.bind_transition_on_enter(
          "r_close_c",
          ent_r,
          cause_state="closed",
          t_c_close,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="root_id",
            scalar=@ontology.ScalarRef::CausePkScalar,
            extra_filter=None,
          ),
        ),
      ],
    )

    let plan_dcd = @plan.compile_modules([mod_dcd])
    // Verify G_tbl lock order: p46_a < p46_b < p46_c
    let lo_map : Map[String, Int32] = Map([])
    for pair in plan_dcd.table_write_graph().entity_lock_order {
      lo_map[pair.0] = pair.1
    }
    let ord_a = lo_map.get("p46_a").unwrap_or(-1)
    let ord_b = lo_map.get("p46_b").unwrap_or(-1)
    let ord_c = lo_map.get("p46_c").unwrap_or(-1)
    assert_true(ord_a < ord_b && ord_b < ord_c)

    let cap_drv : DeactLiveCaptureDriver = {
      inner: pg,
      captured: [],
      tx_map: Map([]),
    }
    let cap_as_drv : &@driver.DatabaseDriver = cap_drv
    let eng_dcd = @engine.Engine::open(cap_as_drv, plan_dcd, max_retries=24)

    let _ = eng_dcd.dispatch(
      "mk_r",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("r1"))]),
      ),
    )
    let _ = eng_dcd.dispatch(
      "mk_children",
      input=@engine.DispatchInput::new(
        params=Map([
          ("root_id", @driver.SqlValue::Text("r1")),
          ("a_id", @driver.SqlValue::Text("a1")),
          ("b_id", @driver.SqlValue::Text("b1")),
          ("c_id", @driver.SqlValue::Text("c1")),
          ("block", @driver.SqlValue::Bool(false)),
        ]),
      ),
    )

    cap_drv.captured.clear()
    let _ = eng_dcd.dispatch(
      "close_r",
      input=@engine.DispatchInput::new(
        params=Map([("root_id", @driver.SqlValue::Text("r1"))]),
      ),
    )
    let lock_seq = c46_extract_lock_seq(cap_drv.captured, [
      "p46_a", "p46_b", "p46_c",
    ])
    assert_eq(lock_seq, ["p46_a", "p46_b", "p46_c"])
    // `p46_b` MUST stay zero-row-pull Mode C!
    assert_false(c46_has_fold_read(cap_drv.captured, "p46_b"))
    // Verify all 3 children converged to `closed`
    assert_eq(
      deact_row_str(deact_find_row(eng_dcd.read_table("p46_a"), "a1"), "state"),
      "closed",
    )
    assert_eq(
      deact_row_str(deact_find_row(eng_dcd.read_table("p46_b"), "b1"), "state"),
      "closed",
    )
    assert_eq(
      deact_row_str(deact_find_row(eng_dcd.read_table("p46_c"), "c1"), "state"),
      "closed",
    )

    // =========================================================================
    // (d) Concurrent multi-connection interleaving: `close_r` (`p46_a->p46_b->p46_c`)
    //     vs `touch_b_c` (`p46_b->p46_c`) => `pg_stat_database.deadlocks` delta == 0!
    // =========================================================================
    let eng_conc = @engine.Engine::open(pg, plan_dcd, max_retries=32)
    let dl_before = c46_pg_deadlocks(pg)
    for round = 0; round < 10; round = round + 1 {
      let rid = "rc_\{round}"
      let aid = "ac_\{round}"
      let bid = "bc_\{round}"
      let cid = "cc_\{round}"
      let _ = eng_conc.dispatch(
        "mk_r",
        input=@engine.DispatchInput::new(
          params=Map([("id", @driver.SqlValue::Text(rid))]),
        ),
      )
      let _ = eng_conc.dispatch(
        "mk_children",
        input=@engine.DispatchInput::new(
          params=Map([
            ("root_id", @driver.SqlValue::Text(rid)),
            ("a_id", @driver.SqlValue::Text(aid)),
            ("b_id", @driver.SqlValue::Text(bid)),
            ("c_id", @driver.SqlValue::Text(cid)),
            ("block", @driver.SqlValue::Bool(false)),
          ]),
        ),
      )
      @async.with_task_group(async fn(group) {
        let t1 = group.spawn(async fn() {
          let _ = eng_conc.dispatch(
            "close_r",
            input=@engine.DispatchInput::new(
              params=Map([("root_id", @driver.SqlValue::Text(rid))]),
            ),
          )
        })
        let t2 = group.spawn(async fn() {
          let _ = eng_conc.dispatch(
            "touch_b_c",
            input=@engine.DispatchInput::new(
              params=Map([
                ("b_id", @driver.SqlValue::Text(bid)),
                ("c_id", @driver.SqlValue::Text(cid)),
                ("note", @driver.SqlValue::Text("touched_\{round}")),
              ]),
            ),
          )
        })
        let t3 = group.spawn(async fn() {
          let _ = eng_conc.dispatch(
            "touch_b_c",
            input=@engine.DispatchInput::new(
              params=Map([
                ("b_id", @driver.SqlValue::Text(bid)),
                ("c_id", @driver.SqlValue::Text(cid)),
                ("note", @driver.SqlValue::Text("touched2_\{round}")),
              ]),
            ),
          )
        })
        t1.wait()
        t2.wait()
        t3.wait()
      })
      assert_eq(
        deact_row_str(
          deact_find_row(eng_conc.read_table("p46_a"), aid),
          "state",
        ),
        "closed",
      )
      assert_eq(
        deact_row_str(
          deact_find_row(eng_conc.read_table("p46_b"), bid),
          "state",
        ),
        "closed",
      )
      assert_eq(
        deact_row_str(
          deact_find_row(eng_conc.read_table("p46_c"), cid),
          "state",
        ),
        "closed",
      )
    }
    let dl_after = c46_pg_deadlocks(pg)
    assert_eq(dl_after - dl_before, 0L)

    // =========================================================================
    // (b) 5-entity alternating [C0, D1, C1, D2, C2]:
    //     p46_0 (C) < p46_1 (D) < p46_2 (C) < p46_3 (D) < p46_4 (C)
    // =========================================================================
    let (auth_r2, ent_r2, r2_st) = @ontology.define_entity(
      C46Root::Witness,
      "p46_alt_root",
      fn(m) {
        m.state_col("state", states=["open", "closed"], initial_states=["open"])
      },
    )
    let (auth_0, _e0, (f0_r, f0_st)) = @ontology.define_entity(
      C46Alt0::Witness,
      "p46_0",
      fn(m) {
        (
          m.fact_ref(ent_r2, "root_id"),
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
        )
      },
    )
    let (auth_1, _e1, (f1_r, f1_st, f1_blk)) = @ontology.define_entity(
      C46Alt1::Witness,
      "p46_1",
      fn(m) {
        (
          m.fact_ref(ent_r2, "root_id"),
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
          m.fact_bool("blk"),
        )
      },
    )
    let (auth_2, _e2, (f2_r, f2_st)) = @ontology.define_entity(
      C46Alt2::Witness,
      "p46_2",
      fn(m) {
        (
          m.fact_ref(ent_r2, "root_id"),
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
        )
      },
    )
    let (auth_3, _e3, (f3_r, f3_st, f3_blk)) = @ontology.define_entity(
      C46Alt3::Witness,
      "p46_3",
      fn(m) {
        (
          m.fact_ref(ent_r2, "root_id"),
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
          m.fact_bool("blk"),
        )
      },
    )
    let (auth_4, _e4, (f4_r, f4_st)) = @ontology.define_entity(
      C46Alt4::Witness,
      "p46_4",
      fn(m) {
        (
          m.fact_ref(ent_r2, "root_id"),
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
        )
      },
    )

    let br2 = auth_r2.export_birth(
      "br2",
      body=@ontology.patch_stmt([@ontology.birth_state(auth_r2, r2_st, "open")]),
    )
    let tr2 = auth_r2.export_transition(
      "tr2",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_r2, r2_st, "closed"),
      ]),
    )
    let b0 = auth_0.export_birth(
      "b0",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_0, f0_r, @ontology.Expr::Param("root_id")),
        @ontology.birth_state(auth_0, f0_st, "open"),
      ]),
    )
    let t0 = auth_0.export_transition(
      "t0",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([@ontology.patch_state(auth_0, f0_st, "closed")]),
    )
    let b1 = auth_1.export_birth(
      "b1",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_1, f1_r, @ontology.Expr::Param("root_id")),
        @ontology.birth_state(auth_1, f1_st, "open"),
        @ontology.birth_set(auth_1, f1_blk, @ontology.Expr::LitBool(false)),
      ]),
    )
    let t1 = auth_1.export_transition(
      "t1",
      from_states=Some(["open"]),
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(f1_blk),
          @ontology.Expr::LitBool(true),
        ),
        then_branch=@ontology.TransitionStmt::Refuse(
          code="BLK_1",
          branch_ordinal=0,
        ),
        else_branch=@ontology.patch_stmt([
          @ontology.patch_state(auth_1, f1_st, "closed"),
        ]),
      ),
    )
    let b2 = auth_2.export_birth(
      "b2",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_2, f2_r, @ontology.Expr::Param("root_id")),
        @ontology.birth_state(auth_2, f2_st, "open"),
      ]),
    )
    let t2 = auth_2.export_transition(
      "t2",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([@ontology.patch_state(auth_2, f2_st, "closed")]),
    )
    let b3 = auth_3.export_birth(
      "b3",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_3, f3_r, @ontology.Expr::Param("root_id")),
        @ontology.birth_state(auth_3, f3_st, "open"),
        @ontology.birth_set(auth_3, f3_blk, @ontology.Expr::LitBool(false)),
      ]),
    )
    let t3 = auth_3.export_transition(
      "t3",
      from_states=Some(["open"]),
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(f3_blk),
          @ontology.Expr::LitBool(true),
        ),
        then_branch=@ontology.TransitionStmt::Refuse(
          code="BLK_3",
          branch_ordinal=0,
        ),
        else_branch=@ontology.patch_stmt([
          @ontology.patch_state(auth_3, f3_st, "closed"),
        ]),
      ),
    )
    let b4 = auth_4.export_birth(
      "b4",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_4, f4_r, @ontology.Expr::Param("root_id")),
        @ontology.birth_state(auth_4, f4_st, "open"),
      ]),
    )
    let t4 = auth_4.export_transition(
      "t4",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([@ontology.patch_state(auth_4, f4_st, "closed")]),
    )

    let plan_alt = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c46_alt5",
        entities=[
          auth_r2.build_spec(),
          auth_0.build_spec(),
          auth_1.build_spec(),
          auth_2.build_spec(),
          auth_3.build_spec(),
          auth_4.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "mk_alt_all",
            params=[deact_param("root_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_birth_action(
                "a_r2",
                br2,
                id_expr=@ontology.Expr::Param("root_id"),
              ),
              @ontology.bind_birth_action(
                "a_0",
                b0,
                id_expr=@ontology.Expr::LitString("k0"),
              ),
              @ontology.bind_birth_action(
                "a_1",
                b1,
                id_expr=@ontology.Expr::LitString("k1"),
              ),
              @ontology.bind_birth_action(
                "a_2",
                b2,
                id_expr=@ontology.Expr::LitString("k2"),
              ),
              @ontology.bind_birth_action(
                "a_3",
                b3,
                id_expr=@ontology.Expr::LitString("k3"),
              ),
              @ontology.bind_birth_action(
                "a_4",
                b4,
                id_expr=@ontology.Expr::LitString("k4"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "close_alt",
            params=[deact_param("root_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "a_close_alt",
                tr2,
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
            "rc0",
            ent_r2,
            cause_state="closed",
            t0,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="root_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
          @ontology.bind_transition_on_enter(
            "rc1",
            ent_r2,
            cause_state="closed",
            t1,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="root_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
          @ontology.bind_transition_on_enter(
            "rc2",
            ent_r2,
            cause_state="closed",
            t2,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="root_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
          @ontology.bind_transition_on_enter(
            "rc3",
            ent_r2,
            cause_state="closed",
            t3,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="root_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
          @ontology.bind_transition_on_enter(
            "rc4",
            ent_r2,
            cause_state="closed",
            t4,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="root_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
        ],
      ),
    ])
    let eng_alt = @engine.Engine::open(cap_as_drv, plan_alt, max_retries=8)
    let _ = eng_alt.dispatch(
      "mk_alt_all",
      input=@engine.DispatchInput::new(
        params=Map([("root_id", @driver.SqlValue::Text("ar1"))]),
      ),
    )
    cap_drv.captured.clear()
    let _ = eng_alt.dispatch(
      "close_alt",
      input=@engine.DispatchInput::new(
        params=Map([("root_id", @driver.SqlValue::Text("ar1"))]),
      ),
    )
    let alt_seq = c46_extract_lock_seq(cap_drv.captured, [
      "p46_0", "p46_1", "p46_2", "p46_3", "p46_4",
    ])
    assert_eq(alt_seq, ["p46_0", "p46_1", "p46_2", "p46_3", "p46_4"])
    assert_false(c46_has_fold_read(cap_drv.captured, "p46_0"))
    assert_false(c46_has_fold_read(cap_drv.captured, "p46_2"))
    assert_false(c46_has_fold_read(cap_drv.captured, "p46_4"))

    // =========================================================================
    // (c) Coupled [D1, C1, D2]: D2 reads D1's s0 via Expr::EntityCol while C1
    //     sits strictly between D1 and D2 in G_tbl lock order => strict order
    //     p46_ca -> p46_cb -> p46_cc AND D2 observes exact s0 value (10L, not 99L)!
    // =========================================================================
    let (auth_cr, ent_cr, cr_st) = @ontology.define_entity(
      C46Root::Witness,
      "p46_croot",
      fn(m) {
        m.state_col("state", states=["open", "closed"], initial_states=["open"])
      },
    )
    let (auth_ca, _eca, (ca_r, ca_st, ca_val, ca_blk)) = @ontology.define_entity(
      C46A::Witness,
      "p46_ca",
      fn(m) {
        (
          m.fact_ref(ent_cr, "root_id"),
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
          m.registered_int("val"),
          m.fact_bool("blk"),
        )
      },
    )
    let (auth_cb, _ecb, (cb_r, cb_st)) = @ontology.define_entity(
      C46B::Witness,
      "p46_cb",
      fn(m) {
        (
          m.fact_ref(ent_cr, "root_id"),
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
        )
      },
    )
    let (auth_cc, _ecc, (cc_r, cc_st, cc_seen, cc_blk)) = @ontology.define_entity(
      C46C::Witness,
      "p46_cc",
      fn(m) {
        (
          m.fact_ref(ent_cr, "root_id"),
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
          m.registered_int("seen_a_val"),
          m.fact_bool("blk"),
        )
      },
    )
    let b_cr = auth_cr.export_birth(
      "b_cr",
      body=@ontology.patch_stmt([@ontology.birth_state(auth_cr, cr_st, "open")]),
    )
    let t_cr = auth_cr.export_transition(
      "t_cr",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_cr, cr_st, "closed"),
      ]),
    )
    let b_ca = auth_ca.export_birth(
      "b_ca",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_ca, ca_r, @ontology.Expr::Param("root_id")),
        @ontology.birth_state(auth_ca, ca_st, "open"),
        @ontology.birth_set(auth_ca, ca_val, @ontology.Expr::LitInt(10L)),
        @ontology.birth_set(auth_ca, ca_blk, @ontology.Expr::LitBool(false)),
      ]),
    )
    let t_ca = auth_ca.export_transition(
      "t_ca",
      from_states=Some(["open"]),
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(ca_blk),
          @ontology.Expr::LitBool(true),
        ),
        then_branch=@ontology.TransitionStmt::Refuse(
          code="CA_BLK",
          branch_ordinal=0,
        ),
        else_branch=@ontology.patch_stmt([
          @ontology.patch_state(auth_ca, ca_st, "closed"),
          @ontology.patch_set(auth_ca, ca_val, @ontology.Expr::LitInt(99L)),
        ]),
      ),
    )
    let b_cb = auth_cb.export_birth(
      "b_cb",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_cb, cb_r, @ontology.Expr::Param("root_id")),
        @ontology.birth_state(auth_cb, cb_st, "open"),
      ]),
    )
    let t_cb = auth_cb.export_transition(
      "t_cb",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_cb, cb_st, "closed"),
      ]),
    )
    let b_cc = auth_cc.export_birth(
      "b_cc",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_cc, cc_r, @ontology.Expr::Param("root_id")),
        @ontology.birth_state(auth_cc, cc_st, "open"),
        @ontology.birth_set(auth_cc, cc_seen, @ontology.Expr::LitInt(0L)),
        @ontology.birth_set(auth_cc, cc_blk, @ontology.Expr::LitBool(false)),
      ]),
    )
    let t_cc = auth_cc.export_transition(
      "t_cc",
      from_states=Some(["open"]),
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(cc_blk),
          @ontology.Expr::LitBool(true),
        ),
        then_branch=@ontology.TransitionStmt::Refuse(
          code="CC_BLK",
          branch_ordinal=0,
        ),
        else_branch=@ontology.patch_stmt([
          @ontology.patch_state(auth_cc, cc_st, "closed"),
          @ontology.patch_set(
            auth_cc,
            cc_seen,
            @ontology.Expr::EntityCol(
              entity="p46_ca",
              row_id_expr=@ontology.Expr::LitString("ca1"),
              col="val",
            ),
          ),
        ]),
      ),
    )
    let plan_coupled = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c46_coupled",
        entities=[
          auth_cr.build_spec(),
          auth_ca.build_spec(),
          auth_cb.build_spec(),
          auth_cc.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "mk_cpl",
            params=[deact_param("root_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_birth_action(
                "a_cr",
                b_cr,
                id_expr=@ontology.Expr::Param("root_id"),
              ),
              @ontology.bind_birth_action(
                "a_ca",
                b_ca,
                id_expr=@ontology.Expr::LitString("ca1"),
              ),
              @ontology.bind_birth_action(
                "a_cb",
                b_cb,
                id_expr=@ontology.Expr::LitString("cb1"),
              ),
              @ontology.bind_birth_action(
                "a_cc",
                b_cc,
                id_expr=@ontology.Expr::LitString("cc1"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "close_cpl",
            params=[deact_param("root_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "a_close_cpl",
                t_cr,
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
            "rc_ca",
            ent_cr,
            cause_state="closed",
            t_ca,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="root_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
          @ontology.bind_transition_on_enter(
            "rc_cb",
            ent_cr,
            cause_state="closed",
            t_cb,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="root_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
          @ontology.bind_transition_on_enter(
            "rc_cc",
            ent_cr,
            cause_state="closed",
            t_cc,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="root_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
        ],
      ),
    ])
    let eng_cpl = @engine.Engine::open(cap_as_drv, plan_coupled, max_retries=8)
    let _ = eng_cpl.dispatch(
      "mk_cpl",
      input=@engine.DispatchInput::new(
        params=Map([("root_id", @driver.SqlValue::Text("cr1"))]),
      ),
    )
    cap_drv.captured.clear()
    let _ = eng_cpl.dispatch(
      "close_cpl",
      input=@engine.DispatchInput::new(
        params=Map([("root_id", @driver.SqlValue::Text("cr1"))]),
      ),
    )
    let cpl_seq = c46_extract_lock_seq(cap_drv.captured, [
      "p46_ca", "p46_cb", "p46_cc",
    ])
    assert_eq(cpl_seq, ["p46_ca", "p46_cb", "p46_cc"])
    // `p46_cc` MUST observe `p46_ca`'s exact s0 value (`10L`), NOT post-update (`99L`)!
    assert_eq(
      deact_row_int(
        deact_find_row(eng_cpl.read_table("p46_cc"), "cc1"),
        "seen_a_val",
      ),
      10L,
    )
    assert_eq(
      deact_row_int(deact_find_row(eng_cpl.read_table("p46_ca"), "ca1"), "val"),
      99L,
    )
  })
}

///|
priv enum C47Root1 {
  Witness
}

///|
priv enum C47A {
  Witness
}

///|
priv enum C47B {
  Witness
}

///|
priv enum C47C {
  Witness
}

///|
priv enum C47Root2 {
  Witness
}

///|
priv enum C47M1 {
  Witness
}

///|
priv enum C47M2 {
  Witness
}

///|
priv enum C47ZHost {
  Witness
}

///|
priv enum C47Root3 {
  Witness
}

///|
priv enum C47D1 {
  Witness
}

///|
priv enum C47DMidHost {
  Witness
}

///|
priv enum C47D3 {
  Witness
}

///|
fn c47_find_substr(hay : String, needle : String) -> Int32? {
  let hlen = hay.length()
  let nlen = needle.length()
  if nlen == 0 || nlen > hlen {
    return None
  }
  for i = 0; i <= hlen - nlen; i = i + 1 {
    let mut ok = true
    for j = 0; j < nlen; j = j + 1 {
      if hay.code_unit_at(i + j) != needle.code_unit_at(j) {
        ok = false
        break
      }
    }
    if ok {
      return Some(i)
    }
  }
  None
}

///|
/// Extracts the exact first row-level lock acquisition order across all SQL statements
/// (including inline IVM CTEs inside `SetUpdateWithChange`/`SetBirthWithChange`, post-DML
/// refreshes, `OrderedLateralLock`, and `FoldReadLocked`). When `skip_empty_fold_scope`
/// is `true`, skips `FoldReadLocked` statements whose sole predicate is `"id" = ANY($1::text[])`
/// with `$1 = "{}"` (which lock 0 rows in PostgreSQL) so actual PG row-level lock order is checked.
fn c47_extract_lock_seq(
  captured : Array[(String, Array[@driver.SqlValue])],
  targets : Array[String],
  skip_empty_fold_scope~ : Bool = false,
) -> Array[String] {
  let seq : Array[String] = []
  let seen : Map[String, Bool] = Map([])
  for entry in captured {
    let sql = entry.0
    let params = entry.1
    if skip_empty_fold_scope &&
      sql.has_prefix("SELECT \"id\", \"_version\"") &&
      sql.contains("WHERE \"id\" = ANY($1::text[]) ORDER BY") &&
      params.length() == 1 {
      match params[0] {
        @driver.SqlValue::Text("{}") => continue
        _ => ()
      }
    }
    let hits : Array[(Int32, String)] = []
    for ent in targets {
      if seen.contains(ent) {
        continue
      }
      let q_ent = "\"\{ent}\""
      let mut best : Int32? = None
      fn upd_best(cur : Int32?, cand : Int32?) -> Int32? {
        match (cur, cand) {
          (None, Some(v)) => Some(v)
          (Some(a), Some(b)) => if b < a { Some(b) } else { Some(a) }
          (x, None) => x
        }
      }

      if sql.contains("FOR NO KEY UPDATE") || sql.contains("FOR UPDATE") {
        best = upd_best(best, c47_find_substr(sql, "FROM \{q_ent}"))
      }
      best = upd_best(best, c47_find_substr(sql, "UPDATE \{q_ent} "))
      best = upd_best(best, c47_find_substr(sql, "INSERT INTO \{q_ent} "))
      best = upd_best(best, c47_find_substr(sql, "DELETE FROM \{q_ent} "))
      match best {
        Some(pos) => hits.push((pos, ent))
        None => ()
      }
    }
    hits.sort_by(fn(a, b) {
      let c = a.0.compare(b.0)
      if c != 0 {
        c
      } else {
        a.1.lexical_compare(b.1)
      }
    })
    for h in hits {
      seen[h.1] = true
      seq.push(h.1)
    }
  }
  seq
}

///|
async test "def_c47_02_a: Mode C before Mode D reading lower-rank external table strictly locks in G_tbl order (0 deadlocks)" {
  @driver.with_isolated_pg_db("def_c47_02a", max_connections=6, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw

    // =========================================================================
    // (a) c47_probe_1: Mode C (`p47_b`, ord=2) BEFORE Mode D (`p47_c`, ord=3)
    //     reading lower-rank unlocked external table `p47_a` (ord=1) via EntityCol.
    //     Must lock strictly in G_tbl order `["p47_a", "p47_b", "p47_c"]` and stay
    //     0-deadlock under concurrent `p47_a -> p47_b -> p47_c` updates.
    // =========================================================================
    let (auth_r1, ent_r1, r1_st) = @ontology.define_entity(
      C47Root1::Witness,
      "p47_0root",
      fn(m) {
        m.state_col("state", states=["open", "closed"], initial_states=["open"])
      },
    )
    let (auth_a1, _ent_a1, a1_val) = @ontology.define_entity(
      C47A::Witness,
      "p47_a",
      fn(m) { m.registered_int("val") },
    )
    let (auth_b1, _ent_b1, (b1_r, b1_st, b1_note)) = @ontology.define_entity(
      C47B::Witness,
      "p47_b",
      fn(m) {
        (
          m.fact_ref(ent_r1, "root_id"),
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
          m.registered_string("note"),
        )
      },
    )
    let (auth_c1, _ent_c1, (c1_r, c1_st, c1_seen, c1_note)) = @ontology.define_entity(
      C47C::Witness,
      "p47_c",
      fn(m) {
        (
          m.fact_ref(ent_r1, "root_id"),
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
          m.registered_int("seen_a"),
          m.registered_string("note"),
        )
      },
    )

    let b_r1 = auth_r1.export_birth(
      "b_r1",
      body=@ontology.patch_stmt([@ontology.birth_state(auth_r1, r1_st, "open")]),
    )
    let t_r1_close = auth_r1.export_transition(
      "t_r1_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_r1, r1_st, "closed"),
      ]),
    )
    let b_a1 = auth_a1.export_birth(
      "b_a1",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_a1, a1_val, @ontology.Expr::LitInt(42L)),
      ]),
    )
    let t_a1_touch = auth_a1.export_transition(
      "t_a1_touch",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_a1, a1_val, @ontology.Expr::Param("val")),
      ]),
    )
    let b_b1 = auth_b1.export_birth(
      "b_b1",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_b1, b1_r, @ontology.Expr::Param("root_id")),
        @ontology.birth_state(auth_b1, b1_st, "open"),
        @ontology.birth_set(auth_b1, b1_note, @ontology.Expr::LitString("init")),
      ]),
    )
    let t_b1_close = auth_b1.export_transition(
      "t_b1_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_b1, b1_st, "closed"),
        @ontology.patch_set(
          auth_b1,
          b1_note,
          @ontology.Expr::LitString("closed"),
        ),
      ]),
    )
    let t_b1_touch = auth_b1.export_transition(
      "t_b1_touch",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_b1, b1_note, @ontology.Expr::Param("note")),
      ]),
    )
    let b_c1 = auth_c1.export_birth(
      "b_c1",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_c1, c1_r, @ontology.Expr::Param("root_id")),
        @ontology.birth_state(auth_c1, c1_st, "open"),
        @ontology.birth_set(auth_c1, c1_seen, @ontology.Expr::LitInt(0L)),
        @ontology.birth_set(auth_c1, c1_note, @ontology.Expr::LitString("init")),
      ]),
    )
    let t_c1_close = auth_c1.export_transition(
      "t_c1_close",
      from_states=Some(["open"]),
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Lt,
          @ontology.Expr::EntityCol(
            entity="p47_a",
            row_id_expr=@ontology.Expr::Param("a_id"),
            col="val",
          ),
          @ontology.Expr::LitInt(0L),
        ),
        then_branch=@ontology.TransitionStmt::Refuse(
          code="NEG_A",
          branch_ordinal=0,
        ),
        else_branch=@ontology.patch_stmt([
          @ontology.patch_state(auth_c1, c1_st, "closed"),
          @ontology.patch_set(
            auth_c1,
            c1_seen,
            @ontology.Expr::EntityCol(
              entity="p47_a",
              row_id_expr=@ontology.Expr::Param("a_id"),
              col="val",
            ),
          ),
        ]),
      ),
    )
    let t_c1_touch = auth_c1.export_transition(
      "t_c1_touch",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_c1, c1_note, @ontology.Expr::Param("note")),
      ]),
    )

    let plan_p1 = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "def_c47_probe1",
        entities=[
          auth_r1.build_spec(),
          auth_a1.build_spec(),
          auth_b1.build_spec(),
          auth_c1.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "mk_p1",
            params=[
              deact_param("root_id", @ontology.ColumnValueType::Text),
              deact_param("a_id", @ontology.ColumnValueType::Text),
              deact_param("b_id", @ontology.ColumnValueType::Text),
              deact_param("c_id", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "a_r1",
                b_r1,
                id_expr=@ontology.Expr::Param("root_id"),
              ),
              @ontology.bind_birth_action(
                "a_a1",
                b_a1,
                id_expr=@ontology.Expr::Param("a_id"),
              ),
              @ontology.bind_birth_action(
                "a_b1",
                b_b1,
                id_expr=@ontology.Expr::Param("b_id"),
              ),
              @ontology.bind_birth_action(
                "a_c1",
                b_c1,
                id_expr=@ontology.Expr::Param("c_id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "close_p1",
            params=[
              deact_param("root_id", @ontology.ColumnValueType::Text),
              deact_param("a_id", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_action(
                "a_close_r1",
                t_r1_close,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("root_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "touch_abc",
            params=[
              deact_param("a_id", @ontology.ColumnValueType::Text),
              deact_param("b_id", @ontology.ColumnValueType::Text),
              deact_param("c_id", @ontology.ColumnValueType::Text),
              deact_param("val", @ontology.ColumnValueType::Int64),
              deact_param("note", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_action(
                "a_ta1",
                t_a1_touch,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("a_id"),
                  extra_filter=None,
                ),
              ),
              @ontology.bind_action(
                "a_tb1",
                t_b1_touch,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("b_id"),
                  extra_filter=None,
                ),
              ),
              @ontology.bind_action(
                "a_tc1",
                t_c1_touch,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("c_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
        cascade_rules=[
          @ontology.bind_transition_on_enter(
            "r_b1_close",
            ent_r1,
            cause_state="closed",
            t_b1_close,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="root_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
          @ontology.bind_transition_on_enter(
            "r_c1_close",
            ent_r1,
            cause_state="closed",
            t_c1_close,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="root_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
        ],
      ),
    ])

    let ord_p1 : Map[String, Int32] = Map([])
    for pair in plan_p1.table_write_graph().entity_lock_order {
      ord_p1[pair.0] = pair.1
    }
    assert_true(ord_p1["p47_a"] < ord_p1["p47_b"])
    assert_true(ord_p1["p47_b"] < ord_p1["p47_c"])

    let cap_drv : DeactLiveCaptureDriver = {
      inner: pg,
      captured: [],
      tx_map: Map([]),
    }
    let cap_as_drv : &@driver.DatabaseDriver = cap_drv
    let eng_p1 = @engine.Engine::open(cap_as_drv, plan_p1, max_retries=8)
    let _ = eng_p1.dispatch(
      "mk_p1",
      input=@engine.DispatchInput::new(
        params=Map([
          ("root_id", @driver.SqlValue::Text("r1")),
          ("a_id", @driver.SqlValue::Text("a1")),
          ("b_id", @driver.SqlValue::Text("b1")),
          ("c_id", @driver.SqlValue::Text("c1")),
        ]),
      ),
    )
    cap_drv.captured.clear()
    let _ = eng_p1.dispatch(
      "close_p1",
      input=@engine.DispatchInput::new(
        params=Map([
          ("root_id", @driver.SqlValue::Text("r1")),
          ("a_id", @driver.SqlValue::Text("a1")),
        ]),
      ),
    )
    let p1_seq = c47_extract_lock_seq(cap_drv.captured, [
      "p47_a", "p47_b", "p47_c",
    ])
    assert_eq(p1_seq, ["p47_a", "p47_b", "p47_c"])
    assert_eq(
      deact_row_int(deact_find_row(eng_p1.read_table("p47_c"), "c1"), "seen_a"),
      42L,
    )

    // Concurrent multi-connection interleaving (`close_p1` vs `touch_abc`): 0 deadlocks!
    let eng_p1_raw = @engine.Engine::open(pg, plan_p1, max_retries=24)
    let dl1_before = c46_pg_deadlocks(pg)
    for round = 0; round < 10; round = round + 1 {
      let r_id = "r1_conc_\{round}"
      let a_id = "a1_conc_\{round}"
      let b_id = "b1_conc_\{round}"
      let c_id = "c1_conc_\{round}"
      let _ = eng_p1_raw.dispatch(
        "mk_p1",
        input=@engine.DispatchInput::new(
          params=Map([
            ("root_id", @driver.SqlValue::Text(r_id)),
            ("a_id", @driver.SqlValue::Text(a_id)),
            ("b_id", @driver.SqlValue::Text(b_id)),
            ("c_id", @driver.SqlValue::Text(c_id)),
          ]),
        ),
      )
      @async.with_task_group(fn(group) {
        group.spawn_bg(async fn() {
          let _ = eng_p1_raw.dispatch(
            "close_p1",
            input=@engine.DispatchInput::new(
              params=Map([
                ("root_id", @driver.SqlValue::Text(r_id)),
                ("a_id", @driver.SqlValue::Text(a_id)),
              ]),
            ),
          )
        })
        group.spawn_bg(async fn() {
          let _ = eng_p1_raw.dispatch(
            "touch_abc",
            input=@engine.DispatchInput::new(
              params=Map([
                ("a_id", @driver.SqlValue::Text(a_id)),
                ("b_id", @driver.SqlValue::Text(b_id)),
                ("c_id", @driver.SqlValue::Text(c_id)),
                ("val", @driver.SqlValue::Int((100 + round).to_int64())),
                ("note", @driver.SqlValue::Text("conc_\{round}")),
              ]),
            ),
          )
        })
      })
    }
    assert_eq(c46_pg_deadlocks(pg) - dl1_before, 0L)
  })
}

///|
async test "def_c47_02_b: 100% Mode C layer with high-rank IVM host strictly locks in G_tbl order (0 deadlocks)" {
  @driver.with_isolated_pg_db("def_c47_02b", max_connections=6, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let cap_drv : DeactLiveCaptureDriver = {
      inner: pg,
      captured: [],
      tx_map: Map([]),
    }
    let cap_as_drv : &@driver.DatabaseDriver = cap_drv

    // =========================================================================
    // (b) c47_probe_2: 100% Mode C layer `[p47_m1 (ord=1), p47_m2 (ord=2)]` where
    //     `p47_m1` drives GroupAggregate host `p47_zhost` (ord=3).
    //     Must lock strictly in G_tbl order `["p47_m1", "p47_m2", "p47_zhost"]`
    //     (both SQL order & non-empty row-lock order) and stay 0-deadlock under
    //     concurrent `p47_m2 -> p47_zhost` updates!
    // =========================================================================
    let (auth_r2, ent_r2, r2_st) = @ontology.define_entity(
      C47Root2::Witness,
      "p47_1root",
      fn(m) {
        m.state_col("state", states=["open", "closed"], initial_states=["open"])
      },
    )
    let (auth_zh, ent_zh, (zh_cnt, zh_note)) = @ontology.define_entity(
      C47ZHost::Witness,
      "p47_zhost",
      fn(m) { (m.derived_int("closed_cnt"), m.registered_string("note")) },
    )
    let (auth_m1, _ent_m1, (m1_r, m1_zh, m1_st)) = @ontology.define_entity(
      C47M1::Witness,
      "p47_m1",
      fn(m) {
        (
          m.fact_ref(ent_r2, "root_id"),
          m.fact_ref(ent_zh, "zhost_id"),
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
        )
      },
    )
    let (auth_m2, _ent_m2, (m2_r, m2_st, m2_note)) = @ontology.define_entity(
      C47M2::Witness,
      "p47_m2",
      fn(m) {
        (
          m.fact_ref(ent_r2, "root_id"),
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
          m.registered_string("note"),
        )
      },
    )

    let b_r2 = auth_r2.export_birth(
      "b_r2",
      body=@ontology.patch_stmt([@ontology.birth_state(auth_r2, r2_st, "open")]),
    )
    let t_r2_close = auth_r2.export_transition(
      "t_r2_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_r2, r2_st, "closed"),
      ]),
    )
    let b_zh = auth_zh.export_birth(
      "b_zh",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_zh, zh_note, @ontology.Expr::LitString("init")),
      ]),
    )
    let t_zh_touch = auth_zh.export_transition(
      "t_zh_touch",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_zh, zh_note, @ontology.Expr::Param("note")),
      ]),
    )
    let b_m1 = auth_m1.export_birth(
      "b_m1",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_m1, m1_r, @ontology.Expr::Param("root_id")),
        @ontology.birth_set(auth_m1, m1_zh, @ontology.Expr::Param("zhost_id")),
        @ontology.birth_state(auth_m1, m1_st, "open"),
      ]),
    )
    let t_m1_close = auth_m1.export_transition(
      "t_m1_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_m1, m1_st, "closed"),
      ]),
    )
    let b_m2 = auth_m2.export_birth(
      "b_m2",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_m2, m2_r, @ontology.Expr::Param("root_id")),
        @ontology.birth_state(auth_m2, m2_st, "open"),
        @ontology.birth_set(auth_m2, m2_note, @ontology.Expr::LitString("init")),
      ]),
    )
    let t_m2_close = auth_m2.export_transition(
      "t_m2_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_m2, m2_st, "closed"),
        @ontology.patch_set(
          auth_m2,
          m2_note,
          @ontology.Expr::LitString("closed"),
        ),
      ]),
    )
    let t_m2_touch = auth_m2.export_transition(
      "t_m2_touch",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_m2, m2_note, @ontology.Expr::Param("note")),
      ]),
    )

    let plan_p2 = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "def_c47_probe2",
        entities=[
          auth_r2.build_spec(),
          auth_zh.build_spec(derived=[
            auth_zh.define_derived(
              zh_cnt,
              @ontology.DerivedDef::GroupAggregate(
                source_entity="p47_m1",
                group_by_fks=ReadOnlyArray::from_array([
                  @ontology.FkPair::new("zhost_id"),
                ]),
                agg=@ontology.AggOp::Count,
                filter=Some(
                  @ontology.Expr::Binary(
                    @ontology.BinaryOp::Eq,
                    @ontology.field_expr(m1_st),
                    @ontology.Expr::LitString("closed"),
                  ),
                ),
              ),
            ),
          ]),
          auth_m1.build_spec(),
          auth_m2.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "mk_p2",
            params=[
              deact_param("root_id", @ontology.ColumnValueType::Text),
              deact_param("zhost_id", @ontology.ColumnValueType::Text),
              deact_param("m1_id", @ontology.ColumnValueType::Text),
              deact_param("m2_id", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "a_r2",
                b_r2,
                id_expr=@ontology.Expr::Param("root_id"),
              ),
              @ontology.bind_birth_action(
                "a_zh",
                b_zh,
                id_expr=@ontology.Expr::Param("zhost_id"),
              ),
              @ontology.bind_birth_action(
                "a_m1",
                b_m1,
                id_expr=@ontology.Expr::Param("m1_id"),
              ),
              @ontology.bind_birth_action(
                "a_m2",
                b_m2,
                id_expr=@ontology.Expr::Param("m2_id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "close_p2",
            params=[deact_param("root_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "a_close_r2",
                t_r2_close,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("root_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "touch_m2_zh",
            params=[
              deact_param("m2_id", @ontology.ColumnValueType::Text),
              deact_param("zhost_id", @ontology.ColumnValueType::Text),
              deact_param("note", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_action(
                "a_tm2",
                t_m2_touch,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("m2_id"),
                  extra_filter=None,
                ),
              ),
              @ontology.bind_action(
                "a_tzh",
                t_zh_touch,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("zhost_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
        cascade_rules=[
          @ontology.bind_transition_on_enter(
            "r_m1_close",
            ent_r2,
            cause_state="closed",
            t_m1_close,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="root_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
          @ontology.bind_transition_on_enter(
            "r_m2_close",
            ent_r2,
            cause_state="closed",
            t_m2_close,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="root_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
        ],
      ),
    ])

    let ord_p2 : Map[String, Int32] = Map([])
    for pair in plan_p2.table_write_graph().entity_lock_order {
      ord_p2[pair.0] = pair.1
    }
    assert_true(ord_p2["p47_m1"] < ord_p2["p47_m2"])
    assert_true(ord_p2["p47_m2"] < ord_p2["p47_zhost"])

    let eng_p2 = @engine.Engine::open(cap_as_drv, plan_p2, max_retries=8)
    let _ = eng_p2.dispatch(
      "mk_p2",
      input=@engine.DispatchInput::new(
        params=Map([
          ("root_id", @driver.SqlValue::Text("r2")),
          ("zhost_id", @driver.SqlValue::Text("zh1")),
          ("m1_id", @driver.SqlValue::Text("m1_1")),
          ("m2_id", @driver.SqlValue::Text("m2_1")),
        ]),
      ),
    )
    cap_drv.captured.clear()
    let _ = eng_p2.dispatch(
      "close_p2",
      input=@engine.DispatchInput::new(
        params=Map([("root_id", @driver.SqlValue::Text("r2"))]),
      ),
    )
    let p2_seq = c47_extract_lock_seq(cap_drv.captured, [
      "p47_m1", "p47_m2", "p47_zhost",
    ])
    let p2_real_seq = c47_extract_lock_seq(
      cap_drv.captured,
      ["p47_m1", "p47_m2", "p47_zhost"],
      skip_empty_fold_scope=true,
    )
    assert_eq(p2_seq, ["p47_m1", "p47_m2", "p47_zhost"])
    assert_eq(p2_real_seq, ["p47_m1", "p47_m2", "p47_zhost"])
    assert_eq(
      deact_row_int(
        deact_find_row(eng_p2.read_table("p47_zhost"), "zh1"),
        "closed_cnt",
      ),
      1L,
    )

    // Concurrent multi-connection interleaving (`close_p2` vs `touch_m2_zh`): 0 deadlocks!
    let eng_p2_raw = @engine.Engine::open(pg, plan_p2, max_retries=24)
    let dl2_before = c46_pg_deadlocks(pg)
    for round = 0; round < 10; round = round + 1 {
      let r_id = "r2_conc_\{round}"
      let zh_id = "zh_conc_\{round}"
      let m1_id = "m1_conc_\{round}"
      let m2_id = "m2_conc_\{round}"
      let _ = eng_p2_raw.dispatch(
        "mk_p2",
        input=@engine.DispatchInput::new(
          params=Map([
            ("root_id", @driver.SqlValue::Text(r_id)),
            ("zhost_id", @driver.SqlValue::Text(zh_id)),
            ("m1_id", @driver.SqlValue::Text(m1_id)),
            ("m2_id", @driver.SqlValue::Text(m2_id)),
          ]),
        ),
      )
      @async.with_task_group(fn(group) {
        group.spawn_bg(async fn() {
          let _ = eng_p2_raw.dispatch(
            "close_p2",
            input=@engine.DispatchInput::new(
              params=Map([("root_id", @driver.SqlValue::Text(r_id))]),
            ),
          )
        })
        group.spawn_bg(async fn() {
          let _ = eng_p2_raw.dispatch(
            "touch_m2_zh",
            input=@engine.DispatchInput::new(
              params=Map([
                ("m2_id", @driver.SqlValue::Text(m2_id)),
                ("zhost_id", @driver.SqlValue::Text(zh_id)),
                ("note", @driver.SqlValue::Text("conc_\{round}")),
              ]),
            ),
          )
        })
      })
    }
    assert_eq(c46_pg_deadlocks(pg) - dl2_before, 0L)
  })
}

///|
async test "def_c47_02_c: Mode D coupled layer with mid-rank delta-scoped IVM host strictly locks in G_tbl order" {
  @driver.with_isolated_pg_db("def_c47_02c", max_connections=4, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let cap_drv : DeactLiveCaptureDriver = {
      inner: pg,
      captured: [],
      tx_map: Map([]),
    }
    let cap_as_drv : &@driver.DatabaseDriver = cap_drv

    // =========================================================================
    // (c) Symmetric structural probe: Mode D coupled layer `[p47_d1 (ord=1), p47_d3 (ord=3)]`
    //     where `p47_d1` drives a delta-scoped GroupAggregate on mid-rank host `p47_d2host`
    //     (`ord=2`), and `p47_d3` reads `p47_d1` (coupled in same Mode D segment).
    //     Real PG row-level lock order MUST be `["p47_d1", "p47_d2host", "p47_d3"]`
    //     (NOT `p47_d1 -> p47_d3 -> p47_d2host` via delayed IVM lock)!
    // =========================================================================
    let (auth_r3, ent_r3, r3_st) = @ontology.define_entity(
      C47Root3::Witness,
      "p47_2root",
      fn(m) {
        m.state_col("state", states=["open", "closed"], initial_states=["open"])
      },
    )
    let (auth_mh, ent_mh, mh_cnt) = @ontology.define_entity(
      C47DMidHost::Witness,
      "p47_d2host",
      fn(m) { m.derived_int("closed_cnt") },
    )
    let (auth_d1, _ent_d1, (d1_r, d1_mh, d1_st, d1_val)) = @ontology.define_entity(
      C47D1::Witness,
      "p47_d1",
      fn(m) {
        (
          m.fact_ref(ent_r3, "root_id"),
          m.fact_ref(ent_mh, "mh_id"),
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
          m.registered_int("val"),
        )
      },
    )
    let (auth_d3, _ent_d3, (d3_r, d3_st, d3_seen)) = @ontology.define_entity(
      C47D3::Witness,
      "p47_d3",
      fn(m) {
        (
          m.fact_ref(ent_r3, "root_id"),
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
          m.registered_int("seen_d1"),
        )
      },
    )

    let b_r3 = auth_r3.export_birth(
      "b_r3",
      body=@ontology.patch_stmt([@ontology.birth_state(auth_r3, r3_st, "open")]),
    )
    let t_r3_close = auth_r3.export_transition(
      "t_r3_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_r3, r3_st, "closed"),
      ]),
    )
    let b_mh = auth_mh.export_birth("b_mh", body=@ontology.patch_stmt([]))
    let b_d1 = auth_d1.export_birth(
      "b_d1",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_d1, d1_r, @ontology.Expr::Param("root_id")),
        @ontology.birth_set(auth_d1, d1_mh, @ontology.Expr::Param("mh_id")),
        @ontology.birth_state(auth_d1, d1_st, "open"),
        @ontology.birth_set(auth_d1, d1_val, @ontology.Expr::LitInt(7L)),
      ]),
    )
    let t_d1_close = auth_d1.export_transition(
      "t_d1_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_d1, d1_st, "closed"),
        @ontology.patch_set(auth_d1, d1_val, @ontology.Expr::LitInt(77L)),
      ]),
    )
    let b_d3 = auth_d3.export_birth(
      "b_d3",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_d3, d3_r, @ontology.Expr::Param("root_id")),
        @ontology.birth_state(auth_d3, d3_st, "open"),
        @ontology.birth_set(auth_d3, d3_seen, @ontology.Expr::LitInt(0L)),
      ]),
    )
    let t_d3_close = auth_d3.export_transition(
      "t_d3_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_d3, d3_st, "closed"),
        @ontology.patch_set(
          auth_d3,
          d3_seen,
          @ontology.Expr::EntityCol(
            entity="p47_d1",
            row_id_expr=@ontology.Expr::LitString("d1_1"),
            col="val",
          ),
        ),
      ]),
    )

    let plan_p3 = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "def_c47_probe3",
        entities=[
          auth_r3.build_spec(),
          auth_mh.build_spec(derived=[
            auth_mh.define_derived(
              mh_cnt,
              @ontology.DerivedDef::GroupAggregate(
                source_entity="p47_d1",
                group_by_fks=ReadOnlyArray::from_array([
                  @ontology.FkPair::new("mh_id"),
                ]),
                agg=@ontology.AggOp::Count,
                filter=Some(
                  @ontology.Expr::Binary(
                    @ontology.BinaryOp::Eq,
                    @ontology.field_expr(d1_st),
                    @ontology.Expr::LitString("closed"),
                  ),
                ),
              ),
            ),
          ]),
          auth_d1.build_spec(),
          auth_d3.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "mk_p3",
            params=[
              deact_param("root_id", @ontology.ColumnValueType::Text),
              deact_param("mh_id", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "a_r3",
                b_r3,
                id_expr=@ontology.Expr::Param("root_id"),
              ),
              @ontology.bind_birth_action(
                "a_mh",
                b_mh,
                id_expr=@ontology.Expr::Param("mh_id"),
              ),
              @ontology.bind_birth_action(
                "a_d1",
                b_d1,
                id_expr=@ontology.Expr::LitString("d1_1"),
              ),
              @ontology.bind_birth_action(
                "a_d3",
                b_d3,
                id_expr=@ontology.Expr::LitString("d3_1"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "close_p3",
            params=[deact_param("root_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "a_close_r3",
                t_r3_close,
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
            "r_d1_close",
            ent_r3,
            cause_state="closed",
            t_d1_close,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="root_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
          @ontology.bind_transition_on_enter(
            "r_d3_close",
            ent_r3,
            cause_state="closed",
            t_d3_close,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="root_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
        ],
      ),
    ])

    let ord_p3 : Map[String, Int32] = Map([])
    for pair in plan_p3.table_write_graph().entity_lock_order {
      ord_p3[pair.0] = pair.1
    }
    assert_true(ord_p3["p47_d1"] < ord_p3["p47_d2host"])
    assert_true(ord_p3["p47_d2host"] < ord_p3["p47_d3"])

    let eng_p3 = @engine.Engine::open(cap_as_drv, plan_p3, max_retries=8)
    let _ = eng_p3.dispatch(
      "mk_p3",
      input=@engine.DispatchInput::new(
        params=Map([
          ("root_id", @driver.SqlValue::Text("r3")),
          ("mh_id", @driver.SqlValue::Text("mh1")),
        ]),
      ),
    )
    cap_drv.captured.clear()
    let _ = eng_p3.dispatch(
      "close_p3",
      input=@engine.DispatchInput::new(
        params=Map([("root_id", @driver.SqlValue::Text("r3"))]),
      ),
    )
    let p3_real_seq = c47_extract_lock_seq(
      cap_drv.captured,
      ["p47_d1", "p47_d2host", "p47_d3"],
      skip_empty_fold_scope=true,
    )
    assert_eq(p3_real_seq, ["p47_d1", "p47_d2host", "p47_d3"])
    assert_eq(
      deact_row_int(
        deact_find_row(eng_p3.read_table("p47_d3"), "d3_1"),
        "seen_d1",
      ),
      7L,
    )
    assert_eq(
      deact_row_int(
        deact_find_row(eng_p3.read_table("p47_d2host"), "mh1"),
        "closed_cnt",
      ),
      1L,
    )
  })
}
