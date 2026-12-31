///|
/// PostgreSQL 18 + `RefOracleDb` end-to-end regression tests for `M-01-S1` (`F-02` & `F-05`):
/// - `F-02`: Executes `VisibleOr` queries across root sibling `Allow(shows_cols, AllowAll)`,
///   `is_count_query=true` + `CountOnly(AllowAll)` + parameterized `Allow(shows_cols)`,
///   multi-column `forced_false`, `LEFT JOIN` `JoinCol`, `RelExists`, and `OnlyToExclude`
///   against real PG 18 and asserts 100% parity with `RefOracleDb` (zero `08P01`/`42P02`).
/// - `F-05`: Verifies homogeneous `Int64 + Decimal` `OrderSpec` collision folding on PG 18
///   and verifies dynamic batch `ArgOrder(ArgField)` with heterogeneous `[Int(2), Int(10), Text("15")]`
///   across all 6 permutations establishes a strict total order matching `RefOracleDb`.

///|
priv enum SpEngJoin {
  W
}

///|
priv enum SpEngRoot {
  W
}

///|
priv enum SpEngChild {
  W
}

///|
priv enum SpOrdSrc {
  W
}

///|
priv enum SpOrdTgt {
  W
}

///|
fn sp_eng_param(
  name : String,
  value_type : @ontology.ColumnValueType,
  required~ : Bool = true,
) -> @ontology.ParamDecl {
  { name, value_type, required, }
}

///|
async fn sp_eng_assert_query_parity(
  label : String,
  eng : @engine.Engine,
  oracle : RefOracleDb,
  query_name : String,
  input : @engine.QueryInput,
) -> Unit {
  let got = eng.query(query_name, input~)
  let exp = oracle.query(query_name, input~) catch {
    err => fail("[\{label}] oracle.query failed: \{ref_oracle_err_str(err)}")
  }
  let got_arr : Array[Array[(String, @driver.SqlValue)]] = []
  for row in got.rows {
    let r : Array[(String, @driver.SqlValue)] = []
    for kv in row {
      r.push(kv)
    }
    got_arr.push(r)
  }
  if got_arr != exp {
    fail(
      "[\{label}] query parity mismatch: got_rows=\{got_arr.length()} exp_rows=\{exp.length()}",
    )
  }
}

///|
async test "m01_s1_f02_visible_or_pg18_and_oracle_parity" {
  @driver.with_isolated_pg_db("m01_s1_f02_vo_pg", max_connections=2, async fn(
    driver,
  ) {
    let (auth_j, ent_j, (j_pub, j_priv, j_owner, j_sec)) = @ontology.define_entity(
      SpEngJoin::W,
      "sp_eng_j",
      fn(m) {
        (
          m.registered_string("jpub"),
          m.registered_string("jpriv"),
          m.fact_string("jowner"),
          m.registered_secret_string("jsec"),
        )
      },
    )
    let (auth_r, ent_r, (r_pub, r_priv, r_ungranted, r_owner, r_blocked, r_jfk)) = @ontology.define_entity(
      SpEngRoot::W,
      "sp_eng_r",
      fn(m) {
        (
          m.registered_string("pub_col"),
          m.registered_string("priv_col"),
          m.registered_string("ungranted_col"),
          m.fact_string("owner_id"),
          m.registered_string("blocked_by", nullable=true),
          m.fact_ref(ent_j, "join_id", nullable=true),
        )
      },
    )
    let (auth_c, _ent_c, (c_rfk, c_pub, c_priv, c_owner)) = @ontology.define_entity(
      SpEngChild::W,
      "sp_eng_c",
      fn(m) {
        (
          m.fact_ref(ent_r, "root_id"),
          m.registered_string("cpub"),
          m.registered_string("cpriv"),
          m.fact_string("cowner"),
        )
      },
    )

    let b_j = auth_j.export_birth(
      "b_sp_eng_j",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_j, j_pub, @ontology.Expr::Param("jpub")),
        @ontology.birth_set(auth_j, j_priv, @ontology.Expr::Param("jpriv")),
        @ontology.birth_set(auth_j, j_owner, @ontology.Expr::Param("jowner")),
        @ontology.birth_set(auth_j, j_sec, @ontology.Expr::LitString("topsec")),
      ]),
    )
    let b_r = auth_r.export_birth(
      "b_sp_eng_r",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_r, r_pub, @ontology.Expr::Param("pub_col")),
        @ontology.birth_set(auth_r, r_priv, @ontology.Expr::Param("priv_col")),
        @ontology.birth_set(auth_r, r_ungranted, @ontology.Expr::LitString("u")),
        @ontology.birth_set(auth_r, r_owner, @ontology.Expr::Param("owner_id")),
        @ontology.birth_set(
          auth_r,
          r_blocked,
          @ontology.Expr::Param("blocked_by"),
        ),
        @ontology.birth_set(auth_r, r_jfk, @ontology.Expr::Param("join_id")),
      ]),
    )
    let b_c = auth_c.export_birth(
      "b_sp_eng_c",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_c, c_rfk, @ontology.Expr::Param("root_id")),
        @ontology.birth_set(auth_c, c_pub, @ontology.Expr::Param("cpub")),
        @ontology.birth_set(auth_c, c_priv, @ontology.Expr::Param("cpriv")),
        @ontology.birth_set(auth_c, c_owner, @ontology.Expr::Param("cowner")),
      ]),
    )

    let hop_j = @ontology.QueryJoinHop::new(
      join_alias="j",
      from_fk_col="join_id",
      target_entity="sp_eng_j",
    )

    let mod = @ontology.SchemaModule::new(
      "m_sp_f02_pg",
      entities=[auth_j.build_spec(), auth_r.build_spec(), auth_c.build_spec()],
      policies=[
        @ontology.PolicySpec::new(
          name="pol_r_pub",
          entity="sp_eng_r",
          mode=@ontology.PolicyMode::Allow,
          shows_cols=["pub_col", "join_id"],
          predicate=@ontology.PolicyExpr::AllowAll,
        ),
        @ontology.PolicySpec::new(
          name="pol_r_priv",
          entity="sp_eng_r",
          mode=@ontology.PolicyMode::Allow,
          shows_cols=["priv_col", "join_id"],
          predicate=@ontology.PolicyExpr::Predicate(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::TargetCol(entity="sp_eng_r", col="owner_id"),
              @ontology.Expr::Param("owner"),
            ),
          ),
        ),
        @ontology.PolicySpec::new(
          name="pol_r_denied",
          entity="sp_eng_r",
          mode=@ontology.PolicyMode::Allow,
          shows_cols=["ungranted_col", "join_id"],
          predicate=@ontology.PolicyExpr::DenyAll,
        ),
        @ontology.PolicySpec::new(
          name="pol_r_count",
          entity="sp_eng_r",
          mode=@ontology.PolicyMode::CountOnly,
          predicate=@ontology.PolicyExpr::AllowAll,
        ),
        @ontology.PolicySpec::new(
          name="pol_r_excl",
          entity="sp_eng_r",
          mode=@ontology.PolicyMode::OnlyToExclude,
          predicate=@ontology.PolicyExpr::Predicate(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::TargetCol(entity="sp_eng_r", col="blocked_by"),
              @ontology.Expr::CallerId,
            ),
          ),
        ),
        @ontology.PolicySpec::new(
          name="pol_j_pub",
          entity="sp_eng_j",
          mode=@ontology.PolicyMode::Allow,
          shows_cols=["jpub"],
          predicate=@ontology.PolicyExpr::AllowAll,
        ),
        @ontology.PolicySpec::new(
          name="pol_j_priv",
          entity="sp_eng_j",
          mode=@ontology.PolicyMode::Allow,
          shows_cols=["jpriv"],
          predicate=@ontology.PolicyExpr::Predicate(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::TargetCol(entity="sp_eng_j", col="jowner"),
              @ontology.Expr::CallerId,
            ),
          ),
        ),
        @ontology.PolicySpec::new(
          name="pol_c_pub",
          entity="sp_eng_c",
          mode=@ontology.PolicyMode::Allow,
          shows_cols=["cpub", "root_id"],
          predicate=@ontology.PolicyExpr::AllowAll,
        ),
        @ontology.PolicySpec::new(
          name="pol_c_priv",
          entity="sp_eng_c",
          mode=@ontology.PolicyMode::Allow,
          shows_cols=["cpriv", "root_id"],
          predicate=@ontology.PolicyExpr::Predicate(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::TargetCol(entity="sp_eng_c", col="cowner"),
              @ontology.Expr::CallerId,
            ),
          ),
        ),
      ],
      interactions=[
        @ontology.InteractionDecl::new(
          "add_j",
          params=[
            sp_eng_param("id", @ontology.ColumnValueType::Text),
            sp_eng_param("jpub", @ontology.ColumnValueType::Text),
            sp_eng_param("jpriv", @ontology.ColumnValueType::Text),
            sp_eng_param("jowner", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_birth_action(
              "a_bj",
              b_j,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
          outcome=@ontology.OutcomeSpec::CreatedIds(entity="sp_eng_j"),
        ),
        @ontology.InteractionDecl::new(
          "add_r",
          params=[
            sp_eng_param("id", @ontology.ColumnValueType::Text),
            sp_eng_param("pub_col", @ontology.ColumnValueType::Text),
            sp_eng_param("priv_col", @ontology.ColumnValueType::Text),
            sp_eng_param("owner_id", @ontology.ColumnValueType::Text),
            sp_eng_param(
              "blocked_by",
              @ontology.ColumnValueType::Text,
              required=false,
            ),
            sp_eng_param(
              "join_id",
              @ontology.ColumnValueType::Text,
              required=false,
            ),
          ],
          actions=[
            @ontology.bind_birth_action(
              "a_br",
              b_r,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
          outcome=@ontology.OutcomeSpec::CreatedIds(entity="sp_eng_r"),
        ),
        @ontology.InteractionDecl::new(
          "add_c",
          params=[
            sp_eng_param("id", @ontology.ColumnValueType::Text),
            sp_eng_param("root_id", @ontology.ColumnValueType::Text),
            sp_eng_param("cpub", @ontology.ColumnValueType::Text),
            sp_eng_param("cpriv", @ontology.ColumnValueType::Text),
            sp_eng_param("cowner", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_birth_action(
              "a_bc",
              b_c,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
          outcome=@ontology.OutcomeSpec::CreatedIds(entity="sp_eng_c"),
        ),
      ],
      queries=[
        // 1) Root VisibleOr on unconditionally allowed pub_col + OnlyToExclude (would 08P01 on 59bfd281!)
        @ontology.QuerySpec::new(
          name="q_root_pub",
          entity="sp_eng_r",
          params=[sp_eng_param("owner", @ontology.ColumnValueType::Text)],
          projections=[],
          computed_projections=[
            (
              "v_pub",
              @ontology.Expr::VisibleOr(
                col_expr=@ontology.Expr::TargetCol(
                  entity="sp_eng_r",
                  col="pub_col",
                ),
                fallback=@ontology.Expr::LitString("hidden"),
              ),
            ),
          ],
        ),
        // 2) Root VisibleOr on Param("owner")-gated priv_col
        @ontology.QuerySpec::new(
          name="q_root_priv",
          entity="sp_eng_r",
          params=[sp_eng_param("owner", @ontology.ColumnValueType::Text)],
          projections=[],
          computed_projections=[
            (
              "v_priv",
              @ontology.Expr::VisibleOr(
                col_expr=@ontology.Expr::TargetCol(
                  entity="sp_eng_r",
                  col="priv_col",
                ),
                fallback=@ontology.Expr::LitString("hidden"),
              ),
            ),
          ],
        ),
        // 3) Multi-col forced_false VisibleOr (would 08P01 on 59bfd281!)
        @ontology.QuerySpec::new(
          name="q_forced_false",
          entity="sp_eng_r",
          params=[sp_eng_param("owner", @ontology.ColumnValueType::Text)],
          projections=[],
          computed_projections=[
            (
              "v_ff",
              @ontology.Expr::VisibleOr(
                col_expr=@ontology.Expr::Binary(
                  @ontology.BinaryOp::Add,
                  @ontology.Expr::TargetCol(
                    entity="sp_eng_r",
                    col="ungranted_col",
                  ),
                  @ontology.Expr::TargetCol(entity="sp_eng_r", col="priv_col"),
                ),
                fallback=@ontology.Expr::LitString("fb"),
              ),
            ),
          ],
        ),
        // 4) COUNT(*) with VisibleOr on Param("owner")-gated priv_col in q.filter (N-01!)
        @ontology.QuerySpec::new(
          name="q_count_priv",
          entity="sp_eng_r",
          params=[sp_eng_param("owner", @ontology.ColumnValueType::Text)],
          filter=Some(
            @ontology.query_where(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::VisibleOr(
                  col_expr=@ontology.Expr::TargetCol(
                    entity="sp_eng_r",
                    col="priv_col",
                  ),
                  fallback=@ontology.Expr::LitString("hidden"),
                ),
                @ontology.Expr::LitString("alice_secret"),
              ),
            ),
          ),
          aggregates=[
            { op: @ontology.QueryAggOp::CountAll, output_name: "total", },
          ],
        ),
        // 5) LEFT JOIN JoinCol VisibleOr on jpub (AllowAll) alongside sibling jpriv (CallerId)
        @ontology.QuerySpec::new(
          name="q_join_pub",
          entity="sp_eng_r",
          params=[sp_eng_param("owner", @ontology.ColumnValueType::Text)],
          joins=[hop_j],
          projections=[],
          computed_projections=[
            (
              "v_jpub",
              @ontology.Expr::VisibleOr(
                col_expr=@ontology.Expr::JoinCol(join_alias="j", col="jpub"),
                fallback=@ontology.Expr::LitString("hidden"),
              ),
            ),
          ],
        ),
        // 6) RelExists predicate VisibleOr on cpub (AllowAll) alongside sibling cpriv (CallerId)
        @ontology.QuerySpec::new(
          name="q_rel_pub",
          entity="sp_eng_r",
          params=[sp_eng_param("owner", @ontology.ColumnValueType::Text)],
          projections=[],
          rel_filters=[
            @ontology.QueryRelFilter::RelExists(
              target_entity="sp_eng_c",
              target_fk_col="root_id",
              root_ref_col="id",
              predicate=Some(
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.Expr::VisibleOr(
                    col_expr=@ontology.Expr::TargetCol(
                      entity="sp_eng_c",
                      col="cpub",
                    ),
                    fallback=@ontology.Expr::LitString(""),
                  ),
                  @ontology.Expr::LitString("c_ok"),
                ),
              ),
            ),
          ],
        ),
      ],
    )

    let plan = @plan.compile_modules([mod])
    let eng = @engine.Engine::open(driver, plan)
    let oracle = RefOracleDb::new([mod])

    ref_run_and_verify_step(
      701,
      1,
      eng,
      oracle,
      "add_j",
      @engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("j1")),
          ("jpub", @driver.SqlValue::Text("jp_val")),
          ("jpriv", @driver.SqlValue::Text("jsec_alice")),
          ("jowner", @driver.SqlValue::Text("alice")),
        ]),
      ),
      [],
    )
    ref_run_and_verify_step(
      701,
      2,
      eng,
      oracle,
      "add_r",
      @engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("r1")),
          ("pub_col", @driver.SqlValue::Text("pub_1")),
          ("priv_col", @driver.SqlValue::Text("alice_secret")),
          ("owner_id", @driver.SqlValue::Text("alice")),
          ("blocked_by", @driver.SqlValue::Null),
          ("join_id", @driver.SqlValue::Text("j1")),
        ]),
      ),
      [],
    )
    ref_run_and_verify_step(
      701,
      3,
      eng,
      oracle,
      "add_r",
      @engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("r2")),
          ("pub_col", @driver.SqlValue::Text("pub_2")),
          ("priv_col", @driver.SqlValue::Text("bob_secret")),
          ("owner_id", @driver.SqlValue::Text("bob")),
          ("blocked_by", @driver.SqlValue::Text("mallory")),
          ("join_id", @driver.SqlValue::Null),
        ]),
      ),
      [],
    )
    ref_run_and_verify_step(
      701,
      4,
      eng,
      oracle,
      "add_c",
      @engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("c1")),
          ("root_id", @driver.SqlValue::Text("r1")),
          ("cpub", @driver.SqlValue::Text("c_ok")),
          ("cpriv", @driver.SqlValue::Text("c_alice")),
          ("cowner", @driver.SqlValue::Text("alice")),
        ]),
      ),
      [],
    )

    let qi_alice = @engine.QueryInput::new(
      params=Map([("owner", @driver.SqlValue::Text("alice"))]),
      caller_id=Some("mallory"),
    )
    let qi_bob = @engine.QueryInput::new(
      params=Map([("owner", @driver.SqlValue::Text("bob"))]),
      caller_id=Some("alice"),
    )

    for
      qname in [
        "q_root_pub", "q_root_priv", "q_count_priv", "q_join_pub", "q_rel_pub",
      ] {
      sp_eng_assert_query_parity("\{qname}:alice", eng, oracle, qname, qi_alice)
      sp_eng_assert_query_parity("\{qname}:bob", eng, oracle, qname, qi_bob)
    }

    // Compound multi-column forced_false VisibleOr (`Binary(Add, denied_col, priv_col)`):
    // PG 18 executes with zero 08P01 and evaluates every row to fallback `"fb"`.
    let ff_alice = eng.query("q_forced_false", input=qi_alice)
    assert_eq(ff_alice.rows.length(), 1)
    assert_eq(ff_alice.rows[0][0].1, @driver.SqlValue::Text("r1"))
    assert_eq(ff_alice.rows[0][1].1, @driver.SqlValue::Text("fb"))
    let ff_bob = eng.query("q_forced_false", input=qi_bob)
    assert_eq(ff_bob.rows.length(), 2)
    assert_eq(ff_bob.rows[0][1].1, @driver.SqlValue::Text("fb"))
    assert_eq(ff_bob.rows[1][1].1, @driver.SqlValue::Text("fb"))

    // Also explicitly check q_count_priv sees 1 for alice and 0 for bob (proving CallerId filter ran!)
    let cnt_alice = eng.query("q_count_priv", input=qi_alice)
    let cnt_bob = eng.query("q_count_priv", input=qi_bob)
    assert_eq(cnt_alice.rows[0][0].1, @driver.SqlValue::Int(1L))
    assert_eq(cnt_bob.rows[0][0].1, @driver.SqlValue::Int(0L))
  })
}

///|
async test "m01_s1_f05_order_spec_homogeneous_and_dynamic_total_order_pg" {
  @driver.with_isolated_pg_db("m01_s1_f05_ord_pg", max_connections=2, async fn(
    driver,
  ) {
    let (auth_s, ent_s, (s_st, s_tgt, s_dec_prio, s_label)) = @ontology.define_entity(
      SpOrdSrc::W,
      "sp_ord_src",
      fn(m) {
        (
          m.state_col("state", states=["idle", "go_dec", "go_const"], initial_states=[
            "idle",
          ]),
          m.fact_string("target_id"),
          m.registered_decimal("dec_prio", precision=10, scale=2),
          m.registered_string("label"),
        )
      },
    )
    let (auth_t, _ent_t, (t_winner, t_trace)) = @ontology.define_entity(
      SpOrdTgt::W,
      "sp_ord_tgt",
      fn(m) {
        (
          m.registered_string("winner", nullable=true),
          m.registered_string("trace"),
        )
      },
    )

    let b_s = auth_s.export_birth(
      "b_sp_ord_s",
      body=@ontology.patch_stmt([
        @ontology.birth_state(auth_s, s_st, "idle"),
        @ontology.birth_set(auth_s, s_tgt, @ontology.Expr::Param("target_id")),
        @ontology.birth_set(
          auth_s,
          s_dec_prio,
          @ontology.Expr::Param("dec_prio"),
        ),
        @ontology.birth_set(auth_s, s_label, @ontology.Expr::Param("label")),
      ]),
    )
    let b_t = auth_t.export_birth(
      "b_sp_ord_t",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_t, t_winner, @ontology.Expr::LitNull),
        @ontology.birth_set(auth_t, t_trace, @ontology.Expr::LitString("")),
      ]),
    )
    let tr_s_go_dec = auth_s.export_transition(
      "tr_s_go_dec",
      from_states=Some(["idle"]),
      body=@ontology.patch_stmt([@ontology.patch_state(auth_s, s_st, "go_dec")]),
    )
    let tr_s_go_const = auth_s.export_transition(
      "tr_s_go_const",
      from_states=Some(["idle"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_s, s_st, "go_const"),
      ]),
    )
    let tr_t_append_cause = auth_t.export_transition(
      "tr_t_append_cause",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth_t,
          t_winner,
          @ontology.cause_field_expr(s_label),
        ),
        @ontology.patch_set(
          auth_t,
          t_trace,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.field_expr(t_trace),
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Add,
              @ontology.cause_field_expr(s_label),
              @ontology.Expr::LitString(","),
            ),
          ),
        ),
      ]),
    )
    let tr_t_batch_append = auth_t.export_transition(
      "tr_t_batch_append",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_t, t_winner, @ontology.Expr::ArgField("lbl")),
        @ontology.patch_set(
          auth_t,
          t_trace,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.field_expr(t_trace),
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Add,
              @ontology.Expr::ArgField("lbl"),
              @ontology.Expr::LitString(","),
            ),
          ),
        ),
      ]),
    )

    let mod = @ontology.SchemaModule::new(
      "m_sp_f05_pg",
      entities=[auth_s.build_spec(), auth_t.build_spec()],
      policies=[
        @ontology.PolicySpec::new(
          name="pol_s",
          entity="sp_ord_src",
          mode=@ontology.PolicyMode::Allow,
          predicate=@ontology.PolicyExpr::AllowAll,
        ),
        @ontology.PolicySpec::new(
          name="pol_t",
          entity="sp_ord_tgt",
          mode=@ontology.PolicyMode::Allow,
          predicate=@ontology.PolicyExpr::AllowAll,
        ),
      ],
      interactions=[
        @ontology.InteractionDecl::new(
          "seed_t",
          params=[sp_eng_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_birth_action(
              "a_bt",
              b_t,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
          outcome=@ontology.OutcomeSpec::CreatedIds(entity="sp_ord_tgt"),
        ),
        @ontology.InteractionDecl::new(
          "seed_s",
          params=[
            sp_eng_param("id", @ontology.ColumnValueType::Text),
            sp_eng_param("target_id", @ontology.ColumnValueType::Text),
            sp_eng_param(
              "dec_prio",
              @ontology.ColumnValueType::Decimal(precision=10, scale=2),
            ),
            sp_eng_param("label", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_birth_action(
              "a_bs",
              b_s,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
          outcome=@ontology.OutcomeSpec::CreatedIds(entity="sp_ord_src"),
        ),
        @ontology.InteractionDecl::new(
          "fire_homog_num",
          params=[
            sp_eng_param("id_low_dec", @ontology.ColumnValueType::Text),
            sp_eng_param("id_mid_const", @ontology.ColumnValueType::Text),
            sp_eng_param("id_hi_dec", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_action(
              "a_f1",
              tr_s_go_dec,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id_low_dec"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(1L)),
              decl_ordinal=1,
            ),
            @ontology.bind_action(
              "a_f2",
              tr_s_go_const,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id_mid_const"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(2L)),
              decl_ordinal=2,
            ),
            @ontology.bind_action(
              "a_f3",
              tr_s_go_dec,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id_hi_dec"),
                extra_filter=None,
              ),
              order=Some(@ontology.OrderSpec::ConstOrder(3L)),
              decl_ordinal=3,
            ),
          ],
          outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="sp_ord_tgt"),
        ),
        // Dynamic batch ArgOrder(ArgField("prio")) on same target_ent
        @ontology.InteractionDecl::new(
          "fire_dyn_batch",
          params=[sp_eng_param("tid", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "a_dyn_batch",
              tr_t_batch_append,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("tid"),
                extra_filter=None,
              ),
              order=Some(
                @ontology.OrderSpec::ArgOrder(
                  expr=@ontology.Expr::ArgField("prio"),
                ),
              ),
              is_batch=true,
              decl_ordinal=1,
            ),
          ],
          outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="sp_ord_tgt"),
        ),
      ],
      cascade_rules=[
        @ontology.bind_transition_on_enter(
          "c_dec_prio",
          ent_s,
          cause_state="go_dec",
          tr_t_append_cause,
          match_spec=@ontology.MatchSpec::MatchUpFk(
            fk_col="target_id",
            parent_ref_col="id",
          ),
          order=Some(@ontology.OrderSpec::CauseColOrder(col="dec_prio")),
          binding_ordinal=1,
          decl_ordinal=1,
        ),
        @ontology.bind_transition_on_enter(
          "c_const_10",
          ent_s,
          cause_state="go_const",
          tr_t_append_cause,
          match_spec=@ontology.MatchSpec::MatchUpFk(
            fk_col="target_id",
            parent_ref_col="id",
          ),
          order=Some(@ontology.OrderSpec::ConstOrder(10L)),
          binding_ordinal=2,
          decl_ordinal=2,
        ),
      ],
    )

    let plan = @plan.compile_modules([mod])
    let eng = @engine.Engine::open(driver, plan)
    let oracle = RefOracleDb::new([mod])

    // Part A: Homogeneous Numeric Int64 (ConstOrder(10L)) + Decimal (2.50, 15.25)
    // Expected strict order: 2.50 ("low") -> 10 ("mid") -> 15.25 ("hi")!
    ref_run_and_verify_step(
      705,
      1,
      eng,
      oracle,
      "seed_t",
      @engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("t_num"))]),
      ),
      [],
    )
    ref_run_and_verify_step(
      705,
      2,
      eng,
      oracle,
      "seed_s",
      @engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("s_hi")),
          ("target_id", @driver.SqlValue::Text("t_num")),
          (
            "dec_prio",
            @driver.SqlValue::decimal_from_unscaled(
              @bigint.BigInt::from_int64(1525L),
              scale=2,
            ),
          ),
          ("label", @driver.SqlValue::Text("hi")),
        ]),
      ),
      [],
    )
    ref_run_and_verify_step(
      705,
      3,
      eng,
      oracle,
      "seed_s",
      @engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("s_mid")),
          ("target_id", @driver.SqlValue::Text("t_num")),
          (
            "dec_prio",
            @driver.SqlValue::decimal_from_unscaled(
              @bigint.BigInt::from_int64(0L),
              scale=2,
            ),
          ),
          ("label", @driver.SqlValue::Text("mid")),
        ]),
      ),
      [],
    )
    ref_run_and_verify_step(
      705,
      4,
      eng,
      oracle,
      "seed_s",
      @engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("s_low")),
          ("target_id", @driver.SqlValue::Text("t_num")),
          (
            "dec_prio",
            @driver.SqlValue::decimal_from_unscaled(
              @bigint.BigInt::from_int64(250L),
              scale=2,
            ),
          ),
          ("label", @driver.SqlValue::Text("low")),
        ]),
      ),
      [],
    )
    ref_run_and_verify_step(
      705,
      5,
      eng,
      oracle,
      "fire_homog_num",
      @engine.DispatchInput::new(
        params=Map([
          ("id_low_dec", @driver.SqlValue::Text("s_low")),
          ("id_mid_const", @driver.SqlValue::Text("s_mid")),
          ("id_hi_dec", @driver.SqlValue::Text("s_hi")),
        ]),
      ),
      [],
    )
    assert_eq(
      oracle.tables["sp_ord_tgt"]["t_num"].cols["trace"],
      @driver.SqlValue::Text("low,mid,hi,"),
    )

    // Part B: Dynamic batch ArgOrder(ArgField("prio")) with heterogeneous [Int(2), Int(10), Text("15")]
    // Across ALL 6 input permutations, fixed type_rank (Numeric=0 < Text=2) guarantees strict
    // deterministic order: Int(2) ("i2") -> Int(10) ("i10") -> Text("15") ("t15"), trace="i2,i10,t15,"!
    let it_i2 : Map[String, @driver.SqlValue] = Map([
      ("prio", @driver.SqlValue::Int(2L)),
      ("lbl", @driver.SqlValue::Text("i2")),
    ])
    let it_i10 : Map[String, @driver.SqlValue] = Map([
      ("prio", @driver.SqlValue::Int(10L)),
      ("lbl", @driver.SqlValue::Text("i10")),
    ])
    let it_t15 : Map[String, @driver.SqlValue] = Map([
      ("prio", @driver.SqlValue::Text("15")),
      ("lbl", @driver.SqlValue::Text("t15")),
    ])
    let perms : Array[Array[Map[String, @driver.SqlValue]]] = [
      [it_i2, it_i10, it_t15],
      [it_i2, it_t15, it_i10],
      [it_i10, it_i2, it_t15],
      [it_i10, it_t15, it_i2],
      [it_t15, it_i2, it_i10],
      [it_t15, it_i10, it_i2],
    ]
    for p_idx = 0; p_idx < perms.length(); p_idx = p_idx + 1 {
      let tid = "t_perm_\{p_idx}"
      ref_run_and_verify_step(
        705,
        10 + p_idx * 2,
        eng,
        oracle,
        "seed_t",
        @engine.DispatchInput::new(
          params=Map([("id", @driver.SqlValue::Text(tid))]),
        ),
        [],
      )
      ref_run_and_verify_step(
        705,
        11 + p_idx * 2,
        eng,
        oracle,
        "fire_dyn_batch",
        @engine.DispatchInput::new(
          params=Map([("tid", @driver.SqlValue::Text(tid))]),
          batch_items=Map([("a_dyn_batch", perms[p_idx])]),
        ),
        [],
      )
      assert_eq(
        oracle.tables["sp_ord_tgt"][tid].cols["trace"],
        @driver.SqlValue::Text("i2,i10,t15,"),
      )
      assert_eq(
        oracle.tables["sp_ord_tgt"][tid].cols["winner"],
        @driver.SqlValue::Text("t15"),
      )
    }
  })
}

///|
priv enum SpF02bPgJoin {
  W
}

///|
priv enum SpF02bPgRoot {
  W
}

///|
/// PostgreSQL 18 + `RefOracleDb` end-to-end parity test for `F-02b`:
/// exercises `VO_INNER_A1`, `VO_INNER_A2`, `VO_INNER_B1` (no join, simple `JoinCol` witness,
/// branch-aware `And`/`Or`/`Coalesce`/`IfElse` witnesses with live+dead params and `wa == wb`
/// collapse), `NowMs`/`InParam`/`NotInParam`, `is_group_or_agg_query + computed_projections`,
/// and duplicate `out_alias` shadowing on real PG 18 with zero `08P01`/`42P02` and 100%
/// value parity against `RefOracleDb`.
async test "m01_s1_f02b_visible_or_inner_expr_and_group_slots_pg18" {
  @driver.with_isolated_pg_db("m01_s1_f02b_pg", max_connections=2, async fn(
    driver,
  ) {
    let (auth_j, ent_j, (j_pub, j_priv, j_owner, j_denied)) = @ontology.define_entity(
      SpF02bPgJoin::W,
      "f02b_pg_j",
      fn(m) {
        (
          m.registered_string("jpub"),
          m.registered_string("jpriv"),
          m.fact_string("jowner"),
          m.registered_string("jdenied"),
        )
      },
    )
    let (
      auth_r,
      _ent_r,
      (r_pub, r_priv, r_ungranted, r_owner, r_grp, r_jfk, r_ts),
    ) = @ontology.define_entity(SpF02bPgRoot::W, "f02b_pg_r", fn(m) {
      (
        m.registered_string("pub_col"),
        m.registered_string("priv_col"),
        m.registered_string("ungranted_col", nullable=true),
        m.fact_string("owner_id"),
        m.registered_string("grp_col"),
        m.fact_ref(ent_j, "join_id", nullable=true),
        m.registered_timestamp("ts_col"),
      )
    })

    let b_j = auth_j.export_birth(
      "b_f02b_j",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_j, j_pub, @ontology.Expr::Param("jpub")),
        @ontology.birth_set(auth_j, j_priv, @ontology.Expr::Param("jpriv")),
        @ontology.birth_set(auth_j, j_owner, @ontology.Expr::Param("jowner")),
        @ontology.birth_set(auth_j, j_denied, @ontology.Expr::Param("jdenied")),
      ]),
    )
    let b_r = auth_r.export_birth(
      "b_f02b_r",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_r, r_pub, @ontology.Expr::Param("pub_col")),
        @ontology.birth_set(auth_r, r_priv, @ontology.Expr::Param("priv_col")),
        @ontology.birth_set(
          auth_r,
          r_ungranted,
          @ontology.Expr::Param("ungranted_col"),
        ),
        @ontology.birth_set(auth_r, r_owner, @ontology.Expr::Param("owner_id")),
        @ontology.birth_set(auth_r, r_grp, @ontology.Expr::Param("grp_col")),
        @ontology.birth_set(auth_r, r_jfk, @ontology.Expr::Param("join_id")),
        @ontology.birth_set(auth_r, r_ts, @ontology.Expr::Param("ts_col")),
      ]),
    )

    let hop_j = @ontology.QueryJoinHop::new(
      join_alias="j",
      from_fk_col="join_id",
      target_entity="f02b_pg_j",
    )

    let mod = @ontology.SchemaModule::new(
      "m_f02b_pg",
      entities=[auth_j.build_spec(), auth_r.build_spec()],
      policies=[
        @ontology.PolicySpec::new(
          name="pol_f02b_pg_r_pub",
          entity="f02b_pg_r",
          mode=@ontology.PolicyMode::Allow,
          shows_cols=["pub_col", "grp_col", "join_id", "ts_col"],
          predicate=@ontology.PolicyExpr::AllowAll,
        ),
        @ontology.PolicySpec::new(
          name="pol_f02b_pg_r_priv",
          entity="f02b_pg_r",
          mode=@ontology.PolicyMode::Allow,
          shows_cols=["pub_col", "grp_col", "join_id", "ts_col", "priv_col"],
          predicate=@ontology.PolicyExpr::Predicate(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::TargetCol(entity="f02b_pg_r", col="owner_id"),
              @ontology.Expr::CallerId,
            ),
          ),
        ),
        @ontology.PolicySpec::new(
          name="pol_f02b_pg_r_denied",
          entity="f02b_pg_r",
          mode=@ontology.PolicyMode::Allow,
          shows_cols=[
            "pub_col", "grp_col", "join_id", "ts_col", "ungranted_col",
          ],
          predicate=@ontology.PolicyExpr::DenyAll,
        ),
        @ontology.PolicySpec::new(
          name="pol_f02b_pg_j_pub",
          entity="f02b_pg_j",
          mode=@ontology.PolicyMode::Allow,
          shows_cols=["jpub"],
          predicate=@ontology.PolicyExpr::AllowAll,
        ),
        @ontology.PolicySpec::new(
          name="pol_f02b_pg_j_priv",
          entity="f02b_pg_j",
          mode=@ontology.PolicyMode::Allow,
          shows_cols=["jpriv"],
          predicate=@ontology.PolicyExpr::Predicate(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::TargetCol(entity="f02b_pg_j", col="jowner"),
              @ontology.Expr::CallerId,
            ),
          ),
        ),
        @ontology.PolicySpec::new(
          name="pol_f02b_pg_j_denied",
          entity="f02b_pg_j",
          mode=@ontology.PolicyMode::Allow,
          shows_cols=["jdenied"],
          predicate=@ontology.PolicyExpr::DenyAll,
        ),
      ],
      interactions=[
        @ontology.InteractionDecl::new(
          "add_j",
          params=[
            sp_eng_param("id", @ontology.ColumnValueType::Text),
            sp_eng_param("jpub", @ontology.ColumnValueType::Text),
            sp_eng_param("jpriv", @ontology.ColumnValueType::Text),
            sp_eng_param("jowner", @ontology.ColumnValueType::Text),
            sp_eng_param("jdenied", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_birth_action(
              "a_bj",
              b_j,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
          outcome=@ontology.OutcomeSpec::CreatedIds(entity="f02b_pg_j"),
        ),
        @ontology.InteractionDecl::new(
          "add_r",
          params=[
            sp_eng_param("id", @ontology.ColumnValueType::Text),
            sp_eng_param("pub_col", @ontology.ColumnValueType::Text),
            sp_eng_param("priv_col", @ontology.ColumnValueType::Text),
            sp_eng_param(
              "ungranted_col",
              @ontology.ColumnValueType::Text,
              required=false,
            ),
            sp_eng_param("owner_id", @ontology.ColumnValueType::Text),
            sp_eng_param("grp_col", @ontology.ColumnValueType::Text),
            sp_eng_param(
              "join_id",
              @ontology.ColumnValueType::Text,
              required=false,
            ),
            sp_eng_param("ts_col", @ontology.ColumnValueType::TimestampMs),
          ],
          actions=[
            @ontology.bind_birth_action(
              "a_br",
              b_r,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
          outcome=@ontology.OutcomeSpec::CreatedIds(entity="f02b_pg_r"),
        ),
      ],
      queries=[
        // 1) VO_INNER_A1: AlwaysTrue VisibleOr with fallback Param
        @ontology.QuerySpec::new(
          name="q_vo_inner_a1",
          entity="f02b_pg_r",
          params=[sp_eng_param("fb_p", @ontology.ColumnValueType::Text)],
          projections=[],
          computed_projections=[
            (
              "v_a1",
              @ontology.Expr::VisibleOr(
                col_expr=@ontology.Expr::TargetCol(
                  entity="f02b_pg_r",
                  col="pub_col",
                ),
                fallback=@ontology.Expr::Param("fb_p"),
              ),
            ),
          ],
        ),
        // 2) VO_INNER_A2: AlwaysTrue VisibleOr with fallback CallerId
        @ontology.QuerySpec::new(
          name="q_vo_inner_a2",
          entity="f02b_pg_r",
          projections=[],
          computed_projections=[
            (
              "v_a2",
              @ontology.Expr::VisibleOr(
                col_expr=@ontology.Expr::TargetCol(
                  entity="f02b_pg_r",
                  col="pub_col",
                ),
                fallback=@ontology.Expr::CallerId,
              ),
            ),
          ],
        ),
        // 3) VO_INNER_B1 (no join): forced_false VisibleOr with Param & CallerId inside col_expr
        @ontology.QuerySpec::new(
          name="q_vo_inner_b1_nojoin",
          entity="f02b_pg_r",
          params=[sp_eng_param("dead_p", @ontology.ColumnValueType::Text)],
          projections=[],
          computed_projections=[
            (
              "v_b1_p",
              @ontology.Expr::VisibleOr(
                col_expr=@ontology.Expr::Binary(
                  @ontology.BinaryOp::Add,
                  @ontology.Expr::TargetCol(
                    entity="f02b_pg_r",
                    col="ungranted_col",
                  ),
                  @ontology.Expr::Param("dead_p"),
                ),
                fallback=@ontology.Expr::LitString("fb_p"),
              ),
            ),
            (
              "v_b1_c",
              @ontology.Expr::VisibleOr(
                col_expr=@ontology.Expr::Binary(
                  @ontology.BinaryOp::Add,
                  @ontology.Expr::TargetCol(
                    entity="f02b_pg_r",
                    col="ungranted_col",
                  ),
                  @ontology.Expr::CallerId,
                ),
                fallback=@ontology.Expr::LitString("fb_c"),
              ),
            ),
          ],
        ),
        // 4) VO_INNER_B1 (simple JoinCol witness in filter + computed projection)
        @ontology.QuerySpec::new(
          name="q_vo_inner_b1_simple_join",
          entity="f02b_pg_r",
          params=[sp_eng_param("dead_p", @ontology.ColumnValueType::Text)],
          joins=[hop_j],
          filter=Some(
            @ontology.query_where(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::VisibleOr(
                  col_expr=@ontology.Expr::Binary(
                    @ontology.BinaryOp::Add,
                    @ontology.Expr::JoinCol(join_alias="j", col="jdenied"),
                    @ontology.Expr::Param("dead_p"),
                  ),
                  fallback=@ontology.Expr::LitString("fb"),
                ),
                @ontology.Expr::LitString("fb"),
              ),
            ),
          ),
          projections=[],
          computed_projections=[
            (
              "v_b1_j",
              @ontology.Expr::VisibleOr(
                col_expr=@ontology.Expr::Binary(
                  @ontology.BinaryOp::Add,
                  @ontology.Expr::JoinCol(join_alias="j", col="jdenied"),
                  @ontology.Expr::Param("dead_p"),
                ),
                fallback=@ontology.Expr::LitString("fb_j"),
              ),
            ),
          ],
        ),
        // 5a) VO_INNER_B1 branch-aware witness: And (live cond_p, dead dead_r)
        @ontology.QuerySpec::new(
          name="q_vo_b1_branch_and",
          entity="f02b_pg_r",
          params=[
            sp_eng_param("cond_p", @ontology.ColumnValueType::Text),
            sp_eng_param("dead_r", @ontology.ColumnValueType::Text),
          ],
          joins=[hop_j],
          filter=Some(
            @ontology.query_where(
              @ontology.Expr::VisibleOr(
                col_expr=@ontology.Expr::Binary(
                  @ontology.BinaryOp::And,
                  @ontology.Expr::Binary(
                    @ontology.BinaryOp::Eq,
                    @ontology.Expr::TargetCol(
                      entity="f02b_pg_r",
                      col="ungranted_col",
                    ),
                    @ontology.Expr::Param("cond_p"),
                  ),
                  @ontology.Expr::Binary(
                    @ontology.BinaryOp::Eq,
                    @ontology.Expr::JoinCol(join_alias="j", col="jdenied"),
                    @ontology.Expr::Param("dead_r"),
                  ),
                ),
                fallback=@ontology.Expr::LitBool(true),
              ),
            ),
          ),
          projections=[],
        ),
        // 5b) VO_INNER_B1 branch-aware witness: Or (live cond_p, dead dead_r)
        @ontology.QuerySpec::new(
          name="q_vo_b1_branch_or",
          entity="f02b_pg_r",
          params=[
            sp_eng_param("cond_p", @ontology.ColumnValueType::Text),
            sp_eng_param("dead_r", @ontology.ColumnValueType::Text),
          ],
          joins=[hop_j],
          filter=Some(
            @ontology.query_where(
              @ontology.Expr::VisibleOr(
                col_expr=@ontology.Expr::Binary(
                  @ontology.BinaryOp::Or,
                  @ontology.Expr::Binary(
                    @ontology.BinaryOp::Eq,
                    @ontology.Expr::TargetCol(
                      entity="f02b_pg_r",
                      col="ungranted_col",
                    ),
                    @ontology.Expr::Param("cond_p"),
                  ),
                  @ontology.Expr::Binary(
                    @ontology.BinaryOp::Eq,
                    @ontology.Expr::JoinCol(join_alias="j", col="jdenied"),
                    @ontology.Expr::Param("dead_r"),
                  ),
                ),
                fallback=@ontology.Expr::LitBool(true),
              ),
            ),
          ),
          projections=[],
        ),
        // 5c) VO_INNER_B1 branch-aware witness: Coalesce (live cond_p, dead dead_r)
        @ontology.QuerySpec::new(
          name="q_vo_b1_branch_coalesce",
          entity="f02b_pg_r",
          params=[
            sp_eng_param("cond_p", @ontology.ColumnValueType::Text),
            sp_eng_param("dead_r", @ontology.ColumnValueType::Text),
          ],
          joins=[hop_j],
          filter=Some(
            @ontology.query_where(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::VisibleOr(
                  col_expr=@ontology.Expr::Binary(
                    @ontology.BinaryOp::Coalesce,
                    @ontology.Expr::Binary(
                      @ontology.BinaryOp::Add,
                      @ontology.Expr::TargetCol(
                        entity="f02b_pg_r",
                        col="ungranted_col",
                      ),
                      @ontology.Expr::Param("cond_p"),
                    ),
                    @ontology.Expr::Binary(
                      @ontology.BinaryOp::Add,
                      @ontology.Expr::JoinCol(join_alias="j", col="jdenied"),
                      @ontology.Expr::Param("dead_r"),
                    ),
                  ),
                  fallback=@ontology.Expr::LitString("fb"),
                ),
                @ontology.Expr::LitString("fb"),
              ),
            ),
          ),
          projections=[],
        ),
        // 5d) VO_INNER_B1 branch-aware witness: IfElse (live cond_p, dead dead_t/dead_e)
        @ontology.QuerySpec::new(
          name="q_vo_b1_branch_ifelse",
          entity="f02b_pg_r",
          params=[
            sp_eng_param("cond_p", @ontology.ColumnValueType::Text),
            sp_eng_param("dead_t", @ontology.ColumnValueType::Text),
            sp_eng_param("dead_e", @ontology.ColumnValueType::Text),
          ],
          joins=[hop_j],
          filter=Some(
            @ontology.query_where(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::VisibleOr(
                  col_expr=@ontology.Expr::IfElse(
                    cond=@ontology.Expr::Binary(
                      @ontology.BinaryOp::Eq,
                      @ontology.Expr::TargetCol(
                        entity="f02b_pg_r",
                        col="ungranted_col",
                      ),
                      @ontology.Expr::Param("cond_p"),
                    ),
                    then_expr=@ontology.Expr::Binary(
                      @ontology.BinaryOp::Add,
                      @ontology.Expr::JoinCol(join_alias="j", col="jdenied"),
                      @ontology.Expr::Param("dead_t"),
                    ),
                    else_expr=@ontology.Expr::Param("dead_e"),
                  ),
                  fallback=@ontology.Expr::LitString("fb"),
                ),
                @ontology.Expr::LitString("fb"),
              ),
            ),
          ),
          projections=[],
        ),
        // 6) VO_INNER_B1 branch-aware witness `wa == wb` / `wt == we` collapse
        @ontology.QuerySpec::new(
          name="q_vo_b1_eq_witness",
          entity="f02b_pg_r",
          params=[
            sp_eng_param("p1", @ontology.ColumnValueType::Text),
            sp_eng_param("p2", @ontology.ColumnValueType::Text),
          ],
          joins=[hop_j],
          filter=Some(
            @ontology.query_where(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::And,
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.Expr::VisibleOr(
                    col_expr=@ontology.Expr::IfElse(
                      cond=@ontology.Expr::Binary(
                        @ontology.BinaryOp::Eq,
                        @ontology.Expr::TargetCol(
                          entity="f02b_pg_r",
                          col="ungranted_col",
                        ),
                        @ontology.Expr::Param("p1"),
                      ),
                      then_expr=@ontology.Expr::JoinCol(
                        join_alias="j",
                        col="jdenied",
                      ),
                      else_expr=@ontology.Expr::JoinCol(
                        join_alias="j",
                        col="jpub",
                      ),
                    ),
                    fallback=@ontology.Expr::LitString("fb"),
                  ),
                  @ontology.Expr::LitString("fb"),
                ),
                @ontology.Expr::VisibleOr(
                  col_expr=@ontology.Expr::Binary(
                    @ontology.BinaryOp::And,
                    @ontology.Expr::Binary(
                      @ontology.BinaryOp::Eq,
                      @ontology.Expr::JoinCol(join_alias="j", col="jdenied"),
                      @ontology.Expr::Param("p1"),
                    ),
                    @ontology.Expr::Binary(
                      @ontology.BinaryOp::Eq,
                      @ontology.Expr::JoinCol(join_alias="j", col="jpub"),
                      @ontology.Expr::Param("p2"),
                    ),
                  ),
                  fallback=@ontology.Expr::LitBool(true),
                ),
              ),
            ),
          ),
          projections=[],
        ),
        // 7) NowMs / InParam / NotInParam pruned vs active
        @ontology.QuerySpec::new(
          name="q_vo_nowms_in_pruned",
          entity="f02b_pg_r",
          params=[
            sp_eng_param("dead_in", @ontology.ColumnValueType::TextArray),
            sp_eng_param("dead_notin", @ontology.ColumnValueType::TextArray),
          ],
          filter=Some(
            @ontology.query_where(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::And,
                @ontology.Expr::VisibleOr(
                  col_expr=@ontology.Expr::Binary(
                    @ontology.BinaryOp::Gte,
                    @ontology.Expr::TargetCol(entity="f02b_pg_r", col="ts_col"),
                    @ontology.Expr::LitInt(0L),
                  ),
                  fallback=@ontology.Expr::Binary(
                    @ontology.BinaryOp::And,
                    @ontology.Expr::Binary(
                      @ontology.BinaryOp::Lte,
                      @ontology.Expr::TargetCol(
                        entity="f02b_pg_r",
                        col="ts_col",
                      ),
                      @ontology.Expr::NowMs,
                    ),
                    @ontology.Expr::InParam(
                      expr=@ontology.Expr::TargetCol(
                        entity="f02b_pg_r",
                        col="pub_col",
                      ),
                      param="dead_in",
                    ),
                  ),
                ),
                @ontology.Expr::VisibleOr(
                  col_expr=@ontology.Expr::NotInParam(
                    expr=@ontology.Expr::TargetCol(
                      entity="f02b_pg_r",
                      col="ungranted_col",
                    ),
                    param="dead_notin",
                  ),
                  fallback=@ontology.Expr::LitBool(true),
                ),
              ),
            ),
          ),
          projections=[],
        ),
        @ontology.QuerySpec::new(
          name="q_vo_nowms_in_active",
          entity="f02b_pg_r",
          params=[
            sp_eng_param("live_in", @ontology.ColumnValueType::TextArray),
            sp_eng_param("live_notin", @ontology.ColumnValueType::TextArray),
          ],
          filter=Some(
            @ontology.query_where(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::And,
                @ontology.Expr::VisibleOr(
                  col_expr=@ontology.Expr::Binary(
                    @ontology.BinaryOp::Lte,
                    @ontology.Expr::TargetCol(entity="f02b_pg_r", col="ts_col"),
                    @ontology.Expr::NowMs,
                  ),
                  fallback=@ontology.Expr::LitBool(false),
                ),
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::And,
                  @ontology.Expr::InParam(
                    expr=@ontology.Expr::TargetCol(
                      entity="f02b_pg_r",
                      col="pub_col",
                    ),
                    param="live_in",
                  ),
                  @ontology.Expr::NotInParam(
                    expr=@ontology.Expr::TargetCol(
                      entity="f02b_pg_r",
                      col="pub_col",
                    ),
                    param="live_notin",
                  ),
                ),
              ),
            ),
          ),
          projections=[],
        ),
        // 8) GROUP BY + computed_projections (Param + VisibleOr)
        @ontology.QuerySpec::new(
          name="q_group_with_computed",
          entity="f02b_pg_r",
          params=[
            sp_eng_param("unused_cp", @ontology.ColumnValueType::Text),
            sp_eng_param("unused_fb", @ontology.ColumnValueType::Text),
          ],
          group_by=["grp_col"],
          aggregates=[
            @ontology.QueryAggCol::new(
              output_name="cnt",
              op=@ontology.QueryAggOp::CountAll,
            ),
          ],
          computed_projections=[
            ("dead_cp1", @ontology.Expr::Param("unused_cp")),
            (
              "dead_cp2",
              @ontology.Expr::VisibleOr(
                col_expr=@ontology.Expr::TargetCol(
                  entity="f02b_pg_r",
                  col="priv_col",
                ),
                fallback=@ontology.Expr::Param("unused_fb"),
              ),
            ),
          ],
        ),
        // 9) Duplicate `out_alias` shadowing
        @ontology.QuerySpec::new(
          name="q_dup_out_alias",
          entity="f02b_pg_r",
          params=[
            sp_eng_param("live_cp", @ontology.ColumnValueType::Text),
            sp_eng_param("shadowed_p1", @ontology.ColumnValueType::Text),
            sp_eng_param("shadowed_p2", @ontology.ColumnValueType::Text),
          ],
          projections=[@ontology.project_field(r_pub)],
          computed_projections=[
            ("pub_col", @ontology.Expr::Param("shadowed_p1")),
            ("calc_x", @ontology.Expr::Param("live_cp")),
            (
              "calc_x",
              @ontology.Expr::VisibleOr(
                col_expr=@ontology.Expr::TargetCol(
                  entity="f02b_pg_r",
                  col="priv_col",
                ),
                fallback=@ontology.Expr::Param("shadowed_p2"),
              ),
            ),
          ],
        ),
      ],
    )

    let plan = @plan.compile_modules([mod])
    let eng = @engine.Engine::open(driver, plan)
    let oracle = RefOracleDb::new([mod])

    ref_run_and_verify_step(
      702,
      1,
      eng,
      oracle,
      "add_j",
      @engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("j1")),
          ("jpub", @driver.SqlValue::Text("jp_1")),
          ("jpriv", @driver.SqlValue::Text("jsec_1")),
          ("jowner", @driver.SqlValue::Text("alice")),
          ("jdenied", @driver.SqlValue::Text("jd_1")),
        ]),
      ),
      [],
    )
    // r1: has join j1, ungranted_col = "hit", ts = 1000
    ref_run_and_verify_step(
      702,
      2,
      eng,
      oracle,
      "add_r",
      @engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("r1")),
          ("pub_col", @driver.SqlValue::Text("p1")),
          ("priv_col", @driver.SqlValue::Text("sec_a")),
          ("ungranted_col", @driver.SqlValue::Text("hit")),
          ("owner_id", @driver.SqlValue::Text("alice")),
          ("grp_col", @driver.SqlValue::Text("gA")),
          ("join_id", @driver.SqlValue::Text("j1")),
          ("ts_col", @driver.SqlValue::Int(1000L)),
        ]),
      ),
      [],
    )
    // r2: join_id = NULL, ungranted_col = "miss", ts = 2000
    ref_run_and_verify_step(
      702,
      3,
      eng,
      oracle,
      "add_r",
      @engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("r2")),
          ("pub_col", @driver.SqlValue::Text("p2")),
          ("priv_col", @driver.SqlValue::Text("sec_b")),
          ("ungranted_col", @driver.SqlValue::Text("miss")),
          ("owner_id", @driver.SqlValue::Text("bob")),
          ("grp_col", @driver.SqlValue::Text("gA")),
          ("join_id", @driver.SqlValue::Null),
          ("ts_col", @driver.SqlValue::Int(2000L)),
        ]),
      ),
      [],
    )
    // r3: join_id = NULL, ungranted_col = NULL, ts = 5000
    ref_run_and_verify_step(
      702,
      4,
      eng,
      oracle,
      "add_r",
      @engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("r3")),
          ("pub_col", @driver.SqlValue::Text("p3")),
          ("priv_col", @driver.SqlValue::Text("sec_c")),
          ("ungranted_col", @driver.SqlValue::Null),
          ("owner_id", @driver.SqlValue::Text("alice")),
          ("grp_col", @driver.SqlValue::Text("gB")),
          ("join_id", @driver.SqlValue::Null),
          ("ts_col", @driver.SqlValue::Int(5000L)),
        ]),
      ),
      [],
    )

    let qi_common = @engine.QueryInput::new(
      params=Map([
        ("fb_p", @driver.SqlValue::Text("FB")),
        ("dead_p", @driver.SqlValue::Text("DEAD")),
        ("cond_p", @driver.SqlValue::Text("hit")),
        ("dead_r", @driver.SqlValue::Text("DR")),
        ("dead_t", @driver.SqlValue::Text("DT")),
        ("dead_e", @driver.SqlValue::Text("DE")),
        ("p1", @driver.SqlValue::Text("hit")),
        ("p2", @driver.SqlValue::Text("jp_1")),
        ("unused_cp", @driver.SqlValue::Text("UCP")),
        ("unused_fb", @driver.SqlValue::Text("UFB")),
        ("live_cp", @driver.SqlValue::Text("LIVE_X")),
        ("shadowed_p1", @driver.SqlValue::Text("SH1")),
        ("shadowed_p2", @driver.SqlValue::Text("SH2")),
      ]),
      array_params=Map([
        (
          "dead_in",
          @engine.ArrayParam::TextArray(ReadOnlyArray::from_array(["p1"])),
        ),
        (
          "dead_notin",
          @engine.ArrayParam::TextArray(ReadOnlyArray::from_array(["hit"])),
        ),
        (
          "live_in",
          @engine.ArrayParam::TextArray(ReadOnlyArray::from_array(["p1", "p2"])),
        ),
        (
          "live_notin",
          @engine.ArrayParam::TextArray(ReadOnlyArray::from_array(["p2"])),
        ),
      ]),
      caller_id=Some("alice"),
      now_ms=3000L,
    )

    for
      qname in [
        "q_vo_inner_a1", "q_vo_inner_a2", "q_vo_inner_b1_nojoin", "q_vo_inner_b1_simple_join",
        "q_vo_b1_branch_and", "q_vo_b1_branch_or", "q_vo_b1_branch_coalesce", "q_vo_b1_branch_ifelse",
        "q_vo_b1_eq_witness", "q_vo_nowms_in_pruned", "q_vo_nowms_in_active", "q_group_with_computed",
        "q_dup_out_alias",
      ] {
      sp_eng_assert_query_parity("f02b:\{qname}", eng, oracle, qname, qi_common)
    }
  })
}
