///|
/// Phase 3 M-03 / S3.2 PostgreSQL 18.7 end-to-end dual-target (`native` + `js`) test suite
/// for `F-02` (`D-05.2`, `R-06`, `L-03`):
/// 1. `InteractionDecl.caller_guards`: exact ordered refusal codes (`ERR_404_USER` -> `ERR_403_BANNED`
///    -> `ERR_403_OWNER` -> `ERR_403_BLOCKED`) across both `reverify_caller_in_tx=false` and
///    `reverify_caller_in_tx=true` (+ combined `caller_policy` + `caller_guards`), rollback on refusal,
///    and multi-connection concurrent stress test with opposite-order multi-table/same-table
///    `caller_guards` proving `pg_stat_database.deadlocks` delta == 0 (`L-03`).
/// 2. `TimerDecl.declassified_cols`: synthetic timer on a `shows_cols`-restricted entity reading a
///    hidden column via explicit `declassified_cols` compiles and fires cleanly via `fire_due_timer`.
/// 3. `ActionDecl.on_zero_match_refuse` across ALL 4 execution modes (Mode A WAR cycle fallback,
///    Mode B MixedFoldSet fallback, Mode C `O(1)` single-action SetUpdateWithChange, Mode D multi-action
///    & `L-03` reachable-`Skip` branch boundary — proving matched row taking `Skip` does NOT falsely
///    refuse, while 0-match rolls back sibling writes atomically and throws exact refusal code).
/// 4. `Expr::TargetVersion`: zero-redundant-column CAS optimistic locking across BOTH Mode C
///    (`extra_filter + on_zero_match_refuse`) and Mode D (`Branch(TargetVersion == Param, Patch, Refuse)`),
///    plus reading pre-UPDATE `TargetVersion` into a column and verifying Mode C / Mode D parity.

///|
priv enum PgF02User {
  Witness
}

///|
priv enum PgF02Res {
  Witness
}

///|
priv enum PgF02Block {
  Witness
}

///|
priv enum PgF02TimerJob {
  Witness
}

///|
priv enum PgF02WarA {
  Witness
}

///|
priv enum PgF02WarB {
  Witness
}

///|
priv enum PgF02Mix {
  Witness
}

///|
priv enum PgF02Item {
  Witness
}

///|
fn p3s32_param(
  name : String,
  value_type : @ontology.ColumnValueType,
  required~ : Bool = true,
) -> @ontology.ParamDecl {
  { name, value_type, required, }
}

///|
async fn p3s32_dispatch_err_code(
  eng : @engine.Engine,
  inter : String,
  input : @engine.DispatchInput,
) -> String? {
  try {
    let _ = eng.dispatch(inter, input~)
    None
  } catch {
    @engine.EngineError::Refused(code~) => Some(code)
    other => fail("unexpected EngineError: \{other}")
  }
}

///|
async test "phase3_f02_pg: ordered caller_guards exact refusal codes, rollback, and concurrent Step 1c multi-guard 0 deadlocks" {
  @driver.with_isolated_pg_db("p3_f02_cg", max_connections=6, async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth_u, _ent_u, (u_banned, u_score)) = @ontology.define_entity(
      PgF02User::Witness,
      "f02pg_user",
      fn(m) { (m.registered_bool("banned"), m.registered_int("score")) },
    )
    let (auth_r, _ent_r, (r_owner, r_hits)) = @ontology.define_entity(
      PgF02Res::Witness,
      "f02pg_res",
      fn(m) { (m.registered_string("owner_id"), m.registered_int("hits")) },
    )
    let (auth_b, _ent_b, b_blocked) = @ontology.define_entity(
      PgF02Block::Witness,
      "f02pg_blk",
      fn(m) { m.registered_bool("blocked") },
    )

    let b_u = auth_u.export_birth(
      "b_u",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_u, u_banned, @ontology.Expr::Param("banned")),
        @ontology.birth_set(auth_u, u_score, @ontology.Expr::LitInt(0L)),
      ]),
    )
    let b_r = auth_r.export_birth(
      "b_r",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_r, r_owner, @ontology.Expr::Param("owner_id")),
        @ontology.birth_set(auth_r, r_hits, @ontology.Expr::LitInt(0L)),
      ]),
    )
    let b_b = auth_b.export_birth(
      "b_b",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_b, b_blocked, @ontology.Expr::Param("blocked")),
      ]),
    )
    let t_hit_r = auth_r.export_transition(
      "t_hit_r",
      body=@ontology.patch_stmt([
        @ontology.patch_add(auth_r, r_hits, @ontology.Expr::LitInt(1L)),
      ]),
    )
    let t_bump_u = auth_u.export_transition(
      "t_bump_u",
      body=@ontology.patch_stmt([
        @ontology.patch_add(auth_u, u_score, @ontology.Expr::LitInt(1L)),
      ]),
    )

    // 4 ordered named guards:
    //   1) ERR_404_USER: caller row exists in f02pg_user
    //   2) ERR_403_BANNED: caller is not banned
    //   3) ERR_403_OWNER: target resource belongs to caller
    //   4) ERR_403_BLOCKED: block entry is not blocked
    let g_user_exists : @ontology.PolicyExpr = @ontology.PolicyExpr::Predicate(
      @ontology.Expr::Unary(
        @ontology.UnaryOp::IsNotNull,
        @ontology.Expr::EntityCol(
          entity="f02pg_user",
          row_id_expr=@ontology.Expr::CallerId,
          col="banned",
        ),
      ),
    )
    let g_not_banned : @ontology.PolicyExpr = @ontology.PolicyExpr::Predicate(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::EntityCol(
          entity="f02pg_user",
          row_id_expr=@ontology.Expr::CallerId,
          col="banned",
        ),
        @ontology.Expr::LitBool(false),
      ),
    )
    let g_is_owner : @ontology.PolicyExpr = @ontology.PolicyExpr::Predicate(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::EntityCol(
          entity="f02pg_res",
          row_id_expr=@ontology.Expr::Param("res_id"),
          col="owner_id",
        ),
        @ontology.Expr::CallerId,
      ),
    )
    let g_not_blocked : @ontology.PolicyExpr = @ontology.PolicyExpr::Predicate(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::EntityCol(
          entity="f02pg_blk",
          row_id_expr=@ontology.Expr::Param("blk_id"),
          col="blocked",
        ),
        @ontology.Expr::LitBool(false),
      ),
    )

    // Concurrent multi-guard interactions with OPPOSITE guard declaration orders
    // touching BOTH `f02pg_user` and `f02pg_res` (and mutating `f02pg_user` & `f02pg_res`).
    // Step 1c must unify & sort all locked rows by `(entity_lock_order, id COLLATE "C" ASC)`.
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "p3_f02_cg",
        entities=[auth_u.build_spec(), auth_r.build_spec(), auth_b.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "seed_u",
            params=[
              p3s32_param("id", @ontology.ColumnValueType::Text),
              p3s32_param("banned", @ontology.ColumnValueType::Bool),
            ],
            actions=[
              @ontology.bind_birth_action(
                "mk_u",
                b_u,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "seed_r",
            params=[
              p3s32_param("id", @ontology.ColumnValueType::Text),
              p3s32_param("owner_id", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "mk_r",
                b_r,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "seed_b",
            params=[
              p3s32_param("id", @ontology.ColumnValueType::Text),
              p3s32_param("blocked", @ontology.ColumnValueType::Bool),
            ],
            actions=[
              @ontology.bind_birth_action(
                "mk_b",
                b_b,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "hit_guarded_pre",
            reverify_caller_in_tx=false,
            params=[
              p3s32_param("res_id", @ontology.ColumnValueType::Text),
              p3s32_param("blk_id", @ontology.ColumnValueType::Text),
            ],
            caller_guards=[
              ("ERR_404_USER", g_user_exists),
              ("ERR_403_BANNED", g_not_banned),
              ("ERR_403_OWNER", g_is_owner),
              ("ERR_403_BLOCKED", g_not_blocked),
            ],
            actions=[
              @ontology.bind_action(
                "do_hit",
                t_hit_r,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("res_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "hit_guarded_intx",
            reverify_caller_in_tx=true,
            params=[
              p3s32_param("res_id", @ontology.ColumnValueType::Text),
              p3s32_param("blk_id", @ontology.ColumnValueType::Text),
            ],
            caller_policy=Some(g_user_exists),
            caller_guards=[
              ("ERR_403_BANNED", g_not_banned),
              ("ERR_403_OWNER", g_is_owner),
              ("ERR_403_BLOCKED", g_not_blocked),
            ],
            actions=[
              @ontology.bind_action(
                "do_hit",
                t_hit_r,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("res_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          // Concurrent tx 1: guards mention user_b then user_a then res_1
          @ontology.InteractionDecl::new(
            "conc_order_1",
            reverify_caller_in_tx=true,
            params=[
              p3s32_param("u_first", @ontology.ColumnValueType::Text),
              p3s32_param("u_second", @ontology.ColumnValueType::Text),
              p3s32_param("res_id", @ontology.ColumnValueType::Text),
            ],
            caller_guards=[
              (
                "ERR_U1",
                @ontology.PolicyExpr::Predicate(
                  @ontology.Expr::Binary(
                    @ontology.BinaryOp::Eq,
                    @ontology.Expr::EntityCol(
                      entity="f02pg_user",
                      row_id_expr=@ontology.Expr::Param("u_first"),
                      col="banned",
                    ),
                    @ontology.Expr::LitBool(false),
                  ),
                ),
              ),
              (
                "ERR_U2",
                @ontology.PolicyExpr::Predicate(
                  @ontology.Expr::Binary(
                    @ontology.BinaryOp::Eq,
                    @ontology.Expr::EntityCol(
                      entity="f02pg_user",
                      row_id_expr=@ontology.Expr::Param("u_second"),
                      col="banned",
                    ),
                    @ontology.Expr::LitBool(false),
                  ),
                ),
              ),
              (
                "ERR_R",
                @ontology.PolicyExpr::Predicate(
                  @ontology.Expr::Unary(
                    @ontology.UnaryOp::IsNotNull,
                    @ontology.Expr::EntityCol(
                      entity="f02pg_res",
                      row_id_expr=@ontology.Expr::Param("res_id"),
                      col="owner_id",
                    ),
                  ),
                ),
              ),
            ],
            actions=[
              @ontology.bind_action(
                "bump_u",
                t_bump_u,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("u_second"),
                  extra_filter=None,
                ),
              ),
              @ontology.bind_action(
                "hit_r",
                t_hit_r,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("res_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          // Concurrent tx 2: guards mention res_id FIRST, then u_second, then u_first
          @ontology.InteractionDecl::new(
            "conc_order_2",
            reverify_caller_in_tx=true,
            params=[
              p3s32_param("u_first", @ontology.ColumnValueType::Text),
              p3s32_param("u_second", @ontology.ColumnValueType::Text),
              p3s32_param("res_id", @ontology.ColumnValueType::Text),
            ],
            caller_guards=[
              (
                "ERR_R",
                @ontology.PolicyExpr::Predicate(
                  @ontology.Expr::Unary(
                    @ontology.UnaryOp::IsNotNull,
                    @ontology.Expr::EntityCol(
                      entity="f02pg_res",
                      row_id_expr=@ontology.Expr::Param("res_id"),
                      col="owner_id",
                    ),
                  ),
                ),
              ),
              (
                "ERR_U2",
                @ontology.PolicyExpr::Predicate(
                  @ontology.Expr::Binary(
                    @ontology.BinaryOp::Eq,
                    @ontology.Expr::EntityCol(
                      entity="f02pg_user",
                      row_id_expr=@ontology.Expr::Param("u_second"),
                      col="banned",
                    ),
                    @ontology.Expr::LitBool(false),
                  ),
                ),
              ),
              (
                "ERR_U1",
                @ontology.PolicyExpr::Predicate(
                  @ontology.Expr::Binary(
                    @ontology.BinaryOp::Eq,
                    @ontology.Expr::EntityCol(
                      entity="f02pg_user",
                      row_id_expr=@ontology.Expr::Param("u_first"),
                      col="banned",
                    ),
                    @ontology.Expr::LitBool(false),
                  ),
                ),
              ),
            ],
            actions=[
              @ontology.bind_action(
                "bump_u",
                t_bump_u,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("u_first"),
                  extra_filter=None,
                ),
              ),
              @ontology.bind_action(
                "hit_r",
                t_hit_r,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("res_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan, max_retries=8)
    let _ = eng.dispatch(
      "seed_u",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("u_alice")),
          ("banned", @driver.SqlValue::Bool(false)),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "seed_u",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("u_bob")),
          ("banned", @driver.SqlValue::Bool(false)),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "seed_u",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("u_banned")),
          ("banned", @driver.SqlValue::Bool(true)),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "seed_r",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("r1")),
          ("owner_id", @driver.SqlValue::Text("u_alice")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "seed_b",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("b_ok")),
          ("blocked", @driver.SqlValue::Bool(false)),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "seed_b",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("b_yes")),
          ("blocked", @driver.SqlValue::Bool(true)),
        ]),
      ),
    )

    // Verify exact ordered refusal codes on `reverify_caller_in_tx = false`
    assert_eq(
      p3s32_dispatch_err_code(
        eng,
        "hit_guarded_pre",
        @engine.DispatchInput::new(
          caller_id=Some("u_ghost"),
          params=Map([
            ("res_id", @driver.SqlValue::Text("r1")),
            ("blk_id", @driver.SqlValue::Text("b_yes")),
          ]),
        ),
      ),
      Some("ERR_404_USER"),
    )
    assert_eq(
      p3s32_dispatch_err_code(
        eng,
        "hit_guarded_pre",
        @engine.DispatchInput::new(
          caller_id=Some("u_banned"),
          params=Map([
            ("res_id", @driver.SqlValue::Text("r1")),
            ("blk_id", @driver.SqlValue::Text("b_yes")),
          ]),
        ),
      ),
      Some("ERR_403_BANNED"),
    )
    assert_eq(
      p3s32_dispatch_err_code(
        eng,
        "hit_guarded_pre",
        @engine.DispatchInput::new(
          caller_id=Some("u_bob"),
          params=Map([
            ("res_id", @driver.SqlValue::Text("r1")),
            ("blk_id", @driver.SqlValue::Text("b_yes")),
          ]),
        ),
      ),
      Some("ERR_403_OWNER"),
    )
    assert_eq(
      p3s32_dispatch_err_code(
        eng,
        "hit_guarded_pre",
        @engine.DispatchInput::new(
          caller_id=Some("u_alice"),
          params=Map([
            ("res_id", @driver.SqlValue::Text("r1")),
            ("blk_id", @driver.SqlValue::Text("b_yes")),
          ]),
        ),
      ),
      Some("ERR_403_BLOCKED"),
    )
    // All guards pass -> commits hits=1
    assert_eq(
      p3s32_dispatch_err_code(
        eng,
        "hit_guarded_pre",
        @engine.DispatchInput::new(
          caller_id=Some("u_alice"),
          params=Map([
            ("res_id", @driver.SqlValue::Text("r1")),
            ("blk_id", @driver.SqlValue::Text("b_ok")),
          ]),
        ),
      ),
      None,
    )

    // Verify combined `caller_policy` + `caller_guards` on `reverify_caller_in_tx = true`
    assert_eq(
      p3s32_dispatch_err_code(
        eng,
        "hit_guarded_intx",
        @engine.DispatchInput::new(
          caller_id=None,
          params=Map([
            ("res_id", @driver.SqlValue::Text("r1")),
            ("blk_id", @driver.SqlValue::Text("b_ok")),
          ]),
        ),
      ),
      Some("CALLER_UNAUTHENTICATED"),
    )
    assert_eq(
      p3s32_dispatch_err_code(
        eng,
        "hit_guarded_intx",
        @engine.DispatchInput::new(
          caller_id=Some("u_ghost"),
          params=Map([
            ("res_id", @driver.SqlValue::Text("r1")),
            ("blk_id", @driver.SqlValue::Text("b_ok")),
          ]),
        ),
      ),
      Some("CALLER_POLICY_DENIED"),
    )
    assert_eq(
      p3s32_dispatch_err_code(
        eng,
        "hit_guarded_intx",
        @engine.DispatchInput::new(
          caller_id=Some("u_banned"),
          params=Map([
            ("res_id", @driver.SqlValue::Text("r1")),
            ("blk_id", @driver.SqlValue::Text("b_ok")),
          ]),
        ),
      ),
      Some("ERR_403_BANNED"),
    )
    assert_eq(
      p3s32_dispatch_err_code(
        eng,
        "hit_guarded_intx",
        @engine.DispatchInput::new(
          caller_id=Some("u_alice"),
          params=Map([
            ("res_id", @driver.SqlValue::Text("r1")),
            ("blk_id", @driver.SqlValue::Text("b_ok")),
          ]),
        ),
      ),
      None,
    )

    let r_check = pg.query("SELECT hits FROM f02pg_res WHERE id = 'r1'", [])
    assert_eq(r_check[0].get_at(0), Some(@driver.SqlValue::Int(2L)))

    // Concurrent multi-connection stress test (`L-03`):
    // `conc_order_1` vs `conc_order_2` declare guards in opposite table & row orders
    // (`u_bob, u_alice, r1` vs `r1, u_alice, u_bob`) with delay on `FOR NO KEY UPDATE`.
    let delay_drv : B06DelayDriver = {
      inner: pg,
      trigger_substr: "FOR NO KEY UPDATE",
      sleep_sec: "0.15",
      tx_fired: Map([]),
    }
    let delay_as_drv : &@driver.DatabaseDriver = delay_drv
    let eng_conc = @engine.Engine::new(delay_as_drv, plan, max_retries=8)
    let dl_before = c46_pg_deadlocks(pg)
    let mut c_err1 : String? = None
    let mut c_err2 : String? = None
    @async.with_task_group(fn(group) {
      group.spawn_bg(async fn() {
        let r : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
          eng_conc.dispatch(
            "conc_order_1",
            input=@engine.DispatchInput::new(
              caller_id=Some("u_bob"),
              params=Map([
                ("u_first", @driver.SqlValue::Text("u_bob")),
                ("u_second", @driver.SqlValue::Text("u_alice")),
                ("res_id", @driver.SqlValue::Text("r1")),
              ]),
            ),
          ),
        ) catch {
          e => Err(e)
        }
        match r {
          Ok(_) => ()
          Err(e) => c_err1 = Some("\{e}")
        }
      })
      group.spawn_bg(async fn() {
        let r : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
          eng_conc.dispatch(
            "conc_order_2",
            input=@engine.DispatchInput::new(
              caller_id=Some("u_alice"),
              params=Map([
                ("u_first", @driver.SqlValue::Text("u_bob")),
                ("u_second", @driver.SqlValue::Text("u_alice")),
                ("res_id", @driver.SqlValue::Text("r1")),
              ]),
            ),
          ),
        ) catch {
          e => Err(e)
        }
        match r {
          Ok(_) => ()
          Err(e) => c_err2 = Some("\{e}")
        }
      })
    })
    let dl_after = c46_pg_deadlocks(pg)
    assert_eq(c_err1, None)
    assert_eq(c_err2, None)
    assert_eq(dl_after - dl_before, 0L)

    let r_final = pg.query("SELECT hits FROM f02pg_res WHERE id = 'r1'", [])
    assert_eq(r_final[0].get_at(0), Some(@driver.SqlValue::Int(4L)))
    let u_final = pg.query(
      "SELECT id, score FROM f02pg_user WHERE id IN ('u_alice', 'u_bob') ORDER BY id",
      [],
    )
    assert_eq(u_final[0].get_at(1), Some(@driver.SqlValue::Int(1L)))
    assert_eq(u_final[1].get_at(1), Some(@driver.SqlValue::Int(1L)))
  })
}

///|
async test "phase3_f02_pg: TimerDecl.declassified_cols synthetic timer executes end-to-end on PG 18.7" {
  @driver.with_isolated_pg_db("p3_f02_tm", async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth_j, ent_j, (j_st, j_due, j_note, j_hidden)) = @ontology.define_entity(
      PgF02TimerJob::Witness,
      "f02pg_job",
      fn(m) {
        let st = m.state_col("state", states=["pending", "expired"], initial_states=[
          "pending",
        ])
        let due = m.registered_timestamp("due_at", nullable=true)
        let note = m.registered_string("note")
        let hid = m.registered_string("internal_code")
        (st, due, note, hid)
      },
    )
    let b_j = auth_j.export_birth(
      "b_j",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_j, j_st, @ontology.Expr::LitString("pending")),
        @ontology.birth_set(auth_j, j_due, @ontology.Expr::Param("due_at")),
        @ontology.birth_set(auth_j, j_note, @ontology.Expr::LitString("init")),
        @ontology.birth_set(
          auth_j,
          j_hidden,
          @ontology.Expr::Param("internal_code"),
        ),
      ]),
    )
    let t_expire = auth_j.export_transition(
      "t_expire",
      from_states=Some(["pending"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_j, j_st, "expired"),
        @ontology.patch_set(
          auth_j,
          j_note,
          @ontology.Expr::TargetCol(entity="f02pg_job", col="internal_code"),
        ),
      ]),
    )
    let pol_j = @ontology.PolicySpec::new(
      name="pol_j",
      entity="f02pg_job",
      mode=@ontology.PolicyMode::Allow,
      shows_cols=["id", "state", "due_at", "note"],
      predicate=@ontology.PolicyExpr::AllowAll,
    )
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "p3_f02_tm",
        entities=[auth_j.build_spec()],
        policies=[pol_j],
        interactions=[
          @ontology.InteractionDecl::new(
            "create_job",
            params=[
              p3s32_param("id", @ontology.ColumnValueType::Text),
              p3s32_param("due_at", @ontology.ColumnValueType::TimestampMs),
              p3s32_param("internal_code", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "mk_j",
                b_j,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
        ],
        timers=[
          @ontology.TimerDecl::on_transition(
            name="tm_job_expire",
            host=ent_j,
            due_at_col="due_at",
            transition=t_expire,
            active_states=["pending"],
            declassified_cols=[
              @ontology.ColRef::new("f02pg_job", "internal_code"),
            ],
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)
    let _ = eng.dispatch(
      "create_job",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("j1")),
          ("due_at", @driver.SqlValue::Int(1000L)),
          ("internal_code", @driver.SqlValue::Text("TIMEOUT_42")),
        ]),
        now_ms=500L,
      ),
    )
    let due_list = eng.scan_due_timers(timer_name="tm_job_expire", now_ms=2000L)
    assert_eq(due_list.length(), 1)
    let fire_out = eng.fire_due_timer(
      timer_name="tm_job_expire",
      host_id=due_list[0].host_id,
      expected_gen=due_list[0].timer_gen,
      now_ms=2000L,
    )
    assert_true(fire_out is @engine.TimerFireOutcome::Fired(_))
    let rows = pg.query("SELECT state, note FROM f02pg_job WHERE id = 'j1'", [])
    assert_eq(rows[0].get_at(0), Some(@driver.SqlValue::Text("expired")))
    assert_eq(rows[0].get_at(1), Some(@driver.SqlValue::Text("TIMEOUT_42")))
  })
}

///|
async test "phase3_f02_pg: ActionDecl.on_zero_match_refuse across Mode A/B/C/D, L-03 Skip boundary, and atomic rollback" {
  @driver.with_isolated_pg_db("p3_f02_zmr", async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw
    // 1. Mode C (single action, unconditional Patch) + Mode D L-03 Skip boundary + Mode D multi-action
    let (auth_i, _ent_i, (i_st, i_val, i_flag)) = @ontology.define_entity(
      PgF02Item::Witness,
      "f02pg_item",
      fn(m) {
        (
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
          m.registered_int("val"),
          m.registered_bool("flag"),
        )
      },
    )
    // 2. Mode A WAR cycle pair (`f02pg_wara` <-> `f02pg_warb`)
    let (auth_wa, _ent_wa, wa_v) = @ontology.define_entity(
      PgF02WarA::Witness,
      "f02pg_wara",
      fn(m) { m.registered_int("v") },
    )
    let (auth_wb, _ent_wb, wb_v) = @ontology.define_entity(
      PgF02WarB::Witness,
      "f02pg_warb",
      fn(m) { m.registered_int("v") },
    )
    // 3. Mode B MixedFoldSet entity (`f02pg_mix`)
    let (auth_mx, _ent_mx, (mx_a, mx_b)) = @ontology.define_entity(
      PgF02Mix::Witness,
      "f02pg_mix",
      fn(m) { (m.registered_int("a"), m.registered_int("b")) },
    )

    let b_i = auth_i.export_birth(
      "b_i",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_i, i_st, @ontology.Expr::LitString("open")),
        @ontology.birth_set(auth_i, i_val, @ontology.Expr::LitInt(10L)),
        @ontology.birth_set(auth_i, i_flag, @ontology.Expr::Param("flag")),
      ]),
    )
    let t_close_mode_c = auth_i.export_transition(
      "t_close_mode_c",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_i, i_st, "closed"),
        @ontology.patch_add(auth_i, i_val, @ontology.Expr::LitInt(5L)),
      ]),
    )
    // `L-03`: Branch with reachable `Skip`! Must NOT throw on_zero_match_refuse when row matches & skips!
    let t_cond_skip = auth_i.export_transition(
      "t_cond_skip",
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.Expr::TargetCol(entity="f02pg_item", col="flag"),
          @ontology.Expr::LitBool(true),
        ),
        then_branch=@ontology.patch_stmt([
          @ontology.patch_add(auth_i, i_val, @ontology.Expr::LitInt(100L)),
        ]),
        else_branch=@ontology.TransitionStmt::Skip,
      ),
    )
    let t_bump_i = auth_i.export_transition(
      "t_bump_i",
      body=@ontology.patch_stmt([
        @ontology.patch_add(auth_i, i_val, @ontology.Expr::LitInt(1L)),
      ]),
    )

    // Mode A WAR transitions
    let b_wa = auth_wa.export_birth(
      "b_wa",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_wa, wa_v, @ontology.Expr::Param("v")),
      ]),
    )
    let b_wb = auth_wb.export_birth(
      "b_wb",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_wb, wb_v, @ontology.Expr::Param("v")),
      ]),
    )
    let t_wa_from_b = auth_wa.export_transition(
      "t_wa_from_b",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth_wa,
          wa_v,
          @ontology.Expr::EntityCol(
            entity="f02pg_warb",
            row_id_expr=@ontology.Expr::LitString("wb1"),
            col="v",
          ),
        ),
      ]),
    )
    let t_wb_from_a = auth_wb.export_transition(
      "t_wb_from_a",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth_wb,
          wb_v,
          @ontology.Expr::EntityCol(
            entity="f02pg_wara",
            row_id_expr=@ontology.Expr::LitString("wa1"),
            col="v",
          ),
        ),
      ]),
    )

    // Mode B MixedFoldSet transitions (two colliding ordered writes on `a`, plus disjoint set write on `b`)
    let b_mx = auth_mx.export_birth(
      "b_mx",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_mx, mx_a, @ontology.Expr::LitInt(1L)),
        @ontology.birth_set(auth_mx, mx_b, @ontology.Expr::LitInt(2L)),
      ]),
    )
    let t_mx_fold1 = auth_mx.export_transition(
      "t_mx_fold1",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_mx, mx_a, @ontology.Expr::LitInt(10L)),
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
            @ontology.Expr::TargetCol(entity="f02pg_mix", col="a"),
            @ontology.Expr::LitInt(5L),
          ),
        ),
      ]),
    )
    let t_mx_set_b = auth_mx.export_transition(
      "t_mx_set_b",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_mx, mx_b, @ontology.Expr::LitInt(99L)),
      ]),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "p3_f02_zmr",
        entities=[
          auth_i.build_spec(),
          auth_wa.build_spec(),
          auth_wb.build_spec(),
          auth_mx.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "seed_item",
            params=[
              p3s32_param("id", @ontology.ColumnValueType::Text),
              p3s32_param("flag", @ontology.ColumnValueType::Bool),
            ],
            actions=[
              @ontology.bind_birth_action(
                "mk_i",
                b_i,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "close_item_mode_c",
            params=[p3s32_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "do_close",
                t_close_mode_c,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
                on_zero_match_refuse=Some("ITEM_NOT_OPEN_OR_MISSING"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "cond_skip_item",
            params=[p3s32_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "do_cond_skip",
                t_cond_skip,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
                on_zero_match_refuse=Some("ITEM_NOT_FOUND"),
              ),
            ],
          ),
          // Multi-action same-table: Action 1 mutates `id1`, Action 2 requires `id2` to match
          @ontology.InteractionDecl::new(
            "two_items_atomic",
            params=[
              p3s32_param("id1", @ontology.ColumnValueType::Text),
              p3s32_param("id2", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_action(
                "bump_1",
                t_bump_i,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id1"),
                  extra_filter=None,
                ),
                decl_ordinal=0,
              ),
              @ontology.bind_action(
                "bump_2",
                t_bump_i,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id2"),
                  extra_filter=None,
                ),
                decl_ordinal=1,
                on_zero_match_refuse=Some("SECOND_ITEM_MISSING"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "seed_wa",
            params=[
              p3s32_param("id", @ontology.ColumnValueType::Text),
              p3s32_param("v", @ontology.ColumnValueType::Int64),
            ],
            actions=[
              @ontology.bind_birth_action(
                "mk_wa",
                b_wa,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "seed_wb",
            params=[
              p3s32_param("id", @ontology.ColumnValueType::Text),
              p3s32_param("v", @ontology.ColumnValueType::Int64),
            ],
            actions=[
              @ontology.bind_birth_action(
                "mk_wb",
                b_wb,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          // Mode A candidate: cross-table WAR cycle with `on_zero_match_refuse` on B
          @ontology.InteractionDecl::new("war_swap_zmr", actions=[
            @ontology.bind_action(
              "upd_a",
              t_wa_from_b,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="wa1"),
              decl_ordinal=0,
            ),
            @ontology.bind_action(
              "upd_b",
              t_wb_from_a,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="wb1"),
              decl_ordinal=1,
              on_zero_match_refuse=Some("WAR_B_MISSING"),
            ),
          ]),
          @ontology.InteractionDecl::new(
            "seed_mx",
            params=[p3s32_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_birth_action(
                "mk_mx",
                b_mx,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          // Mode B candidate: mixed fold + set on `f02pg_mix` with `on_zero_match_refuse` on set decl
          @ontology.InteractionDecl::new(
            "mix_zmr",
            params=[p3s32_param("set_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "fold1",
                t_mx_fold1,
                match_spec=@ontology.MatchSpec::MatchConst(const_pk="m1"),
                order=Some(@ontology.OrderSpec::ConstOrder(1L)),
                decl_ordinal=0,
              ),
              @ontology.bind_action(
                "fold2",
                t_mx_fold2,
                match_spec=@ontology.MatchSpec::MatchConst(const_pk="m1"),
                order=Some(@ontology.OrderSpec::ConstOrder(2L)),
                decl_ordinal=1,
              ),
              @ontology.bind_action(
                "set_b",
                t_mx_set_b,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("set_id"),
                  extra_filter=None,
                ),
                decl_ordinal=2,
                on_zero_match_refuse=Some("MIX_TARGET_MISSING"),
              ),
            ],
          ),
        ],
      ),
    ])

    // Confirm Mode A and Mode B structural flags on the compiled plan!
    assert_true(
      plan.interaction("war_swap_zmr").unwrap().layers[0].has_cross_table_war_cycle,
    )
    assert_eq(
      plan.interaction("mix_zmr").unwrap().layers[0].mixed_fold_set_entities.length(),
      1,
    )

    let eng = @engine.Engine::open(pg, plan)
    let _ = eng.dispatch(
      "seed_item",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("i_skip")),
          ("flag", @driver.SqlValue::Bool(false)),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "seed_item",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("i_patch")),
          ("flag", @driver.SqlValue::Bool(true)),
        ]),
      ),
    )

    // --- Mode C test ---
    eng.reset_executed_op_tags()
    assert_eq(
      p3s32_dispatch_err_code(
        eng,
        "close_item_mode_c",
        @engine.DispatchInput::new(
          params=Map([("id", @driver.SqlValue::Text("missing_id"))]),
        ),
      ),
      Some("ITEM_NOT_OPEN_OR_MISSING"),
    )
    assert_true(
      eng
      .executed_op_tags()
      .contains(@sql_compiler.PlanOpTag::SetUpdateWithChangeTag),
    )
    // Matching row succeeds in Mode C
    assert_eq(
      p3s32_dispatch_err_code(
        eng,
        "close_item_mode_c",
        @engine.DispatchInput::new(
          params=Map([("id", @driver.SqlValue::Text("i_patch"))]),
        ),
      ),
      None,
    )
    // Re-running on already closed row (wrong `from_states`) -> 0 matches -> Refused!
    assert_eq(
      p3s32_dispatch_err_code(
        eng,
        "close_item_mode_c",
        @engine.DispatchInput::new(
          params=Map([("id", @driver.SqlValue::Text("i_patch"))]),
        ),
      ),
      Some("ITEM_NOT_OPEN_OR_MISSING"),
    )

    // --- Mode D + `L-03` reachable `Skip` boundary ---
    // Missing row -> Refused("ITEM_NOT_FOUND")
    assert_eq(
      p3s32_dispatch_err_code(
        eng,
        "cond_skip_item",
        @engine.DispatchInput::new(
          params=Map([("id", @driver.SqlValue::Text("no_such_row"))]),
        ),
      ),
      Some("ITEM_NOT_FOUND"),
    )
    // Existing row `i_skip` with flag=false takes `Skip`: MUST NOT throw ITEM_NOT_FOUND!
    assert_eq(
      p3s32_dispatch_err_code(
        eng,
        "cond_skip_item",
        @engine.DispatchInput::new(
          params=Map([("id", @driver.SqlValue::Text("i_skip"))]),
        ),
      ),
      None,
    )
    let r_skip = pg.query("SELECT val FROM f02pg_item WHERE id = 'i_skip'", [])
    assert_eq(r_skip[0].get_at(0), Some(@driver.SqlValue::Int(10L)))
    // Existing row `i_patch` with flag=true takes `Patch`: val 15 -> 115!
    assert_eq(
      p3s32_dispatch_err_code(
        eng,
        "cond_skip_item",
        @engine.DispatchInput::new(
          params=Map([("id", @driver.SqlValue::Text("i_patch"))]),
        ),
      ),
      None,
    )
    let r_pat = pg.query("SELECT val FROM f02pg_item WHERE id = 'i_patch'", [])
    assert_eq(r_pat[0].get_at(0), Some(@driver.SqlValue::Int(115L)))

    // --- Multi-action same-table atomic rollback ---
    assert_eq(
      p3s32_dispatch_err_code(
        eng,
        "two_items_atomic",
        @engine.DispatchInput::new(
          params=Map([
            ("id1", @driver.SqlValue::Text("i_skip")),
            ("id2", @driver.SqlValue::Text("missing_id2")),
          ]),
        ),
      ),
      Some("SECOND_ITEM_MISSING"),
    )
    // Verify `i_skip` mutation was rolled back (still 10, NOT 11)!
    let r_rb = pg.query("SELECT val FROM f02pg_item WHERE id = 'i_skip'", [])
    assert_eq(r_rb[0].get_at(0), Some(@driver.SqlValue::Int(10L)))

    // --- Mode A (WAR cycle fallback) ---
    let _ = eng.dispatch(
      "seed_wa",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("wa1")),
          ("v", @driver.SqlValue::Int(11L)),
        ]),
      ),
    )
    // `wb1` not yet created -> Refused("WAR_B_MISSING"), `wa1` stays 11!
    assert_eq(
      p3s32_dispatch_err_code(eng, "war_swap_zmr", @engine.DispatchInput::new()),
      Some("WAR_B_MISSING"),
    )
    let wa_after_rb = pg.query("SELECT v FROM f02pg_wara WHERE id = 'wa1'", [])
    assert_eq(wa_after_rb[0].get_at(0), Some(@driver.SqlValue::Int(11L)))
    // Seed `wb1 = 22` -> swap succeeds using s0 pre-image!
    let _ = eng.dispatch(
      "seed_wb",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("wb1")),
          ("v", @driver.SqlValue::Int(22L)),
        ]),
      ),
    )
    assert_eq(
      p3s32_dispatch_err_code(eng, "war_swap_zmr", @engine.DispatchInput::new()),
      None,
    )
    let wa_swapped = pg.query("SELECT v FROM f02pg_wara WHERE id = 'wa1'", [])
    let wb_swapped = pg.query("SELECT v FROM f02pg_warb WHERE id = 'wb1'", [])
    assert_eq(wa_swapped[0].get_at(0), Some(@driver.SqlValue::Int(22L)))
    assert_eq(wb_swapped[0].get_at(0), Some(@driver.SqlValue::Int(11L)))

    // --- Mode B (MixedFoldSet fallback) ---
    let _ = eng.dispatch(
      "seed_mx",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("m1"))]),
      ),
    )
    // Missing `set_id` -> Refused("MIX_TARGET_MISSING"), fold on `m1` rolled back (`a` stays 1)!
    assert_eq(
      p3s32_dispatch_err_code(
        eng,
        "mix_zmr",
        @engine.DispatchInput::new(
          params=Map([("set_id", @driver.SqlValue::Text("m_missing"))]),
        ),
      ),
      Some("MIX_TARGET_MISSING"),
    )
    let mx_rb = pg.query("SELECT a, b FROM f02pg_mix WHERE id = 'm1'", [])
    assert_eq(mx_rb[0].get_at(0), Some(@driver.SqlValue::Int(1L)))
    assert_eq(mx_rb[0].get_at(1), Some(@driver.SqlValue::Int(2L)))
    // Valid `set_id = m1` -> fold sets `a = 10 + 5 = 15` (wait: `fold2` reads `a` from `s0` = 1 -> 6 or live `base_cur` = 10 -> 15; verify commit & `b = 99`)
    assert_eq(
      p3s32_dispatch_err_code(
        eng,
        "mix_zmr",
        @engine.DispatchInput::new(
          params=Map([("set_id", @driver.SqlValue::Text("m1"))]),
        ),
      ),
      None,
    )
    let mx_ok = pg.query("SELECT a, b FROM f02pg_mix WHERE id = 'm1'", [])
    assert_eq(mx_ok[0].get_at(0), Some(@driver.SqlValue::Int(15L)))
    assert_eq(mx_ok[0].get_at(1), Some(@driver.SqlValue::Int(99L)))
  })
}

///|
async test "phase3_f02_pg: Expr::TargetVersion zero-redundant-column CAS optimistic lock across Mode C and Mode D" {
  @driver.with_isolated_pg_db("p3_f02_tv", async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth_i, _ent_i, (i_val, i_prev_ver)) = @ontology.define_entity(
      PgF02Item::Witness,
      "f02pg_cas",
      fn(m) { (m.registered_int("val"), m.registered_int("prev_ver")) },
    )
    let b_i = auth_i.export_birth(
      "b_i",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_i, i_val, @ontology.Expr::LitInt(100L)),
        @ontology.birth_set(auth_i, i_prev_ver, @ontology.Expr::LitInt(0L)),
      ]),
    )
    // Mode C CAS: `extra_filter = (TargetVersion == Param("expected_ver"))` + `on_zero_match_refuse`
    let t_cas_mode_c = auth_i.export_transition(
      "t_cas_mode_c",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_i, i_prev_ver, @ontology.Expr::TargetVersion),
        @ontology.patch_add(auth_i, i_val, @ontology.Expr::Param("delta")),
      ]),
    )
    // Mode D CAS: `Branch(TargetVersion == Param("expected_ver"), Patch(...), Refuse("CAS_CONFLICT"))`
    let t_cas_mode_d = auth_i.export_transition(
      "t_cas_mode_d",
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.Expr::TargetVersion,
          @ontology.Expr::Param("expected_ver"),
        ),
        then_branch=@ontology.patch_stmt([
          @ontology.patch_set(auth_i, i_prev_ver, @ontology.Expr::TargetVersion),
          @ontology.patch_add(auth_i, i_val, @ontology.Expr::Param("delta")),
        ]),
        else_branch=@ontology.TransitionStmt::Refuse(
          code="CAS_CONFLICT",
          branch_ordinal=1,
        ),
      ),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new("p3_f02_tv", entities=[auth_i.build_spec()], interactions=[
        @ontology.InteractionDecl::new(
          "seed",
          params=[p3s32_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_birth_action(
              "mk",
              b_i,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "cas_mode_c",
          params=[
            p3s32_param("id", @ontology.ColumnValueType::Text),
            p3s32_param("expected_ver", @ontology.ColumnValueType::Int64),
            p3s32_param("delta", @ontology.ColumnValueType::Int64),
          ],
          actions=[
            @ontology.bind_action(
              "do_c",
              t_cas_mode_c,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=Some(
                  @ontology.Expr::Binary(
                    @ontology.BinaryOp::Eq,
                    @ontology.Expr::TargetVersion,
                    @ontology.Expr::Param("expected_ver"),
                  ),
                ),
              ),
              on_zero_match_refuse=Some("STALE_VERSION"),
            ),
          ],
          outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="f02pg_cas"),
        ),
        @ontology.InteractionDecl::new(
          "cas_mode_d",
          params=[
            p3s32_param("id", @ontology.ColumnValueType::Text),
            p3s32_param("expected_ver", @ontology.ColumnValueType::Int64),
            p3s32_param("delta", @ontology.ColumnValueType::Int64),
          ],
          actions=[
            @ontology.bind_action(
              "do_d",
              t_cas_mode_d,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
              on_zero_match_refuse=Some("ROW_MISSING"),
            ),
          ],
          outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="f02pg_cas"),
        ),
      ]),
    ])

    let eng = @engine.Engine::open(pg, plan)
    for id in ["row_c", "row_d"] {
      let _ = eng.dispatch(
        "seed",
        input=@engine.DispatchInput::new(
          params=Map([("id", @driver.SqlValue::Text(id))]),
        ),
      )
    }

    // --- Mode C CAS sequence ---
    eng.reset_executed_op_tags()
    // Stale expected_ver = 99 -> STALE_VERSION
    assert_eq(
      p3s32_dispatch_err_code(
        eng,
        "cas_mode_c",
        @engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("row_c")),
            ("expected_ver", @driver.SqlValue::Int(99L)),
            ("delta", @driver.SqlValue::Int(10L)),
          ]),
        ),
      ),
      Some("STALE_VERSION"),
    )
    assert_true(
      eng
      .executed_op_tags()
      .contains(@sql_compiler.PlanOpTag::SetUpdateWithChangeTag),
    )
    // Matching expected_ver = 1 -> succeeds, _version 1 -> 2, prev_ver = 1, val = 110
    let res_c1 = eng.dispatch(
      "cas_mode_c",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("row_c")),
          ("expected_ver", @driver.SqlValue::Int(1L)),
          ("delta", @driver.SqlValue::Int(10L)),
        ]),
      ),
    )
    assert_eq(
      res_c1.outcome,
      @engine.DispatchOutcome::UpdatedVersion(entity="f02pg_cas", version=2L),
    )
    // Replaying stale expected_ver = 1 -> STALE_VERSION
    assert_eq(
      p3s32_dispatch_err_code(
        eng,
        "cas_mode_c",
        @engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("row_c")),
            ("expected_ver", @driver.SqlValue::Int(1L)),
            ("delta", @driver.SqlValue::Int(10L)),
          ]),
        ),
      ),
      Some("STALE_VERSION"),
    )
    // Matching expected_ver = 2 -> succeeds, _version 2 -> 3, prev_ver = 2, val = 135
    let res_c2 = eng.dispatch(
      "cas_mode_c",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("row_c")),
          ("expected_ver", @driver.SqlValue::Int(2L)),
          ("delta", @driver.SqlValue::Int(25L)),
        ]),
      ),
    )
    assert_eq(
      res_c2.outcome,
      @engine.DispatchOutcome::UpdatedVersion(entity="f02pg_cas", version=3L),
    )

    // --- Mode D CAS sequence (exact mirror!) ---
    // Missing row -> ROW_MISSING
    assert_eq(
      p3s32_dispatch_err_code(
        eng,
        "cas_mode_d",
        @engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("no_such_row")),
            ("expected_ver", @driver.SqlValue::Int(1L)),
            ("delta", @driver.SqlValue::Int(10L)),
          ]),
        ),
      ),
      Some("ROW_MISSING"),
    )
    // Stale expected_ver = 99 -> CAS_CONFLICT
    assert_eq(
      p3s32_dispatch_err_code(
        eng,
        "cas_mode_d",
        @engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("row_d")),
            ("expected_ver", @driver.SqlValue::Int(99L)),
            ("delta", @driver.SqlValue::Int(10L)),
          ]),
        ),
      ),
      Some("CAS_CONFLICT"),
    )
    // Matching expected_ver = 1 -> succeeds, _version 1 -> 2, prev_ver = 1, val = 110
    let res_d1 = eng.dispatch(
      "cas_mode_d",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("row_d")),
          ("expected_ver", @driver.SqlValue::Int(1L)),
          ("delta", @driver.SqlValue::Int(10L)),
        ]),
      ),
    )
    assert_eq(
      res_d1.outcome,
      @engine.DispatchOutcome::UpdatedVersion(entity="f02pg_cas", version=2L),
    )
    // Replaying stale expected_ver = 1 -> CAS_CONFLICT
    assert_eq(
      p3s32_dispatch_err_code(
        eng,
        "cas_mode_d",
        @engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("row_d")),
            ("expected_ver", @driver.SqlValue::Int(1L)),
            ("delta", @driver.SqlValue::Int(10L)),
          ]),
        ),
      ),
      Some("CAS_CONFLICT"),
    )
    // Matching expected_ver = 2 -> succeeds, _version 2 -> 3, prev_ver = 2, val = 135
    let res_d2 = eng.dispatch(
      "cas_mode_d",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("row_d")),
          ("expected_ver", @driver.SqlValue::Int(2L)),
          ("delta", @driver.SqlValue::Int(25L)),
        ]),
      ),
    )
    assert_eq(
      res_d2.outcome,
      @engine.DispatchOutcome::UpdatedVersion(entity="f02pg_cas", version=3L),
    )

    // Verify exact Mode C == Mode D final row state & `_version` parity!
    let final_rows = pg.query(
      "SELECT id, _version, val, prev_ver FROM f02pg_cas ORDER BY id",
      [],
    )
    assert_eq(final_rows.length(), 2)
    assert_eq(final_rows[0].get_at(1), Some(@driver.SqlValue::Int(3L)))
    assert_eq(final_rows[0].get_at(2), Some(@driver.SqlValue::Int(135L)))
    assert_eq(final_rows[0].get_at(3), Some(@driver.SqlValue::Int(2L)))
    assert_eq(final_rows[1].get_at(1), Some(@driver.SqlValue::Int(3L)))
    assert_eq(final_rows[1].get_at(2), Some(@driver.SqlValue::Int(135L)))
    assert_eq(final_rows[1].get_at(3), Some(@driver.SqlValue::Int(2L)))
  })
}
