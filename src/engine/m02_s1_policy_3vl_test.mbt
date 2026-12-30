///|
/// PostgreSQL 18 black-box tests for `M-02-S1` (`D-04`, `N-01`):
/// 1. Read-side `Engine::query` Kleene 3VL fail-closed verification for `PolicyExpr::OnlyBy`
///    and `PolicyExpr::Not(PolicyExpr::OnlyBy)` (with `caller_id=None`, `NULL` param,
///    omitted/unmapped param, nullable column, `VisibleOr`, and positive controls).
/// 2. Write-side `Engine::dispatch` (`enforce_caller_policy_in_tx` single & multi-guard
///    `CASE` paths + `OutcomeSpec::Projected`) unified via `@sql_compiler.compile_policy_expr_sql`.

///|
priv enum M02S1Doc {
  Witness
}

///|
priv enum M02S1Vault {
  Witness
}

///|
priv enum M02S1Task {
  Witness
}

///|
priv enum M02S1Acct {
  Witness
}

///|
async fn m02s1_reset_schema(pg : &@driver.DatabaseDriver) -> Unit {
  let _ = pg.execute("DROP SCHEMA public CASCADE", [])
  let _ = pg.execute("CREATE SCHEMA public", [])
}

///|
fn m02s1_row_val(
  row : ReadOnlyArray[(String, @driver.SqlValue)],
  col : String,
) -> @driver.SqlValue {
  for pair in row {
    if pair.0 == col {
      return pair.1
    }
  }
  @driver.SqlValue::Null
}

///|
async test "m02_s1_01_read_not_onlyby_3vl_fail_closed: PG 18 read query Not(OnlyBy) and OnlyBy with caller_id=None and missing/null params" {
  @driver.with_isolated_pg_db("m02_s1_01_read_not_onlyby", async fn(pg) {
    let (auth_d, _, (d_owner, d_tok, d_title)) = @ontology.define_entity(
      M02S1Doc::Witness,
      "m02s1_doc",
      fn(m) {
        let owner = m.fact_string("owner_id")
        let tok = m.registered_string("access_token", nullable=true)
        let title = m.registered_string("title")
        (owner, tok, title)
      },
    )
    let b_doc = auth_d.export_birth(
      "b_doc",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_d, d_owner, @ontology.Expr::Param("owner_id")),
        @ontology.birth_set(
          auth_d,
          d_tok,
          @ontology.Expr::Param("access_token"),
        ),
        @ontology.birth_set(auth_d, d_title, @ontology.Expr::Param("title")),
      ]),
    )

    // --- Part A: Entity with `Not(OnlyBy("access_token"))` OR `owner_id == CallerId` ---
    let plan_not = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_m02s1_read_not",
        entities=[auth_d.build_spec()],
        policies=[
          @ontology.PolicySpec::new(
            name="pol_not_onlyby",
            entity="m02s1_doc",
            mode=@ontology.PolicyMode::Allow,
            shows_cols=["owner_id", "title"],
            predicate=@ontology.PolicyExpr::Not(
              @ontology.PolicyExpr::OnlyBy(col="access_token"),
            ),
          ),
          @ontology.PolicySpec::new(
            name="pol_owner",
            entity="m02s1_doc",
            mode=@ontology.PolicyMode::Allow,
            shows_cols=["owner_id", "title"],
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::TargetCol(entity="m02s1_doc", col="owner_id"),
                @ontology.Expr::CallerId,
              ),
            ),
          ),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "add_doc",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "owner_id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "access_token",
                value_type: @ontology.ColumnValueType::Text,
                required: false,
              },
              {
                name: "title",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "ad",
                b_doc,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
        ],
        queries=[
          // Optional `access_token` param (bound slot can be SQL NULL)
          @ontology.QuerySpec::new(
            name="q_with_opt_tok",
            entity="m02s1_doc",
            params=[
              {
                name: "access_token",
                value_type: @ontology.ColumnValueType::Text,
                required: false,
              },
            ],
            projections=[
              @ontology.project_field(d_owner),
              @ontology.project_field(d_title),
            ],
          ),
          // Unmapped / missing `access_token` param (no param declared -> NULL::boolean)
          @ontology.QuerySpec::new(name="q_no_tok_param", entity="m02s1_doc", projections=[
            @ontology.project_field(d_owner),
            @ontology.project_field(d_title),
          ]),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan_not)
    let _ = eng.dispatch(
      "add_doc",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("d_alice")),
          ("owner_id", @driver.SqlValue::Text("alice")),
          ("access_token", @driver.SqlValue::Text("tok_alice")),
          ("title", @driver.SqlValue::Text("AliceSecret")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "add_doc",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("d_bob")),
          ("owner_id", @driver.SqlValue::Text("bob")),
          ("access_token", @driver.SqlValue::Text("tok_bob")),
          ("title", @driver.SqlValue::Text("BobSecret")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "add_doc",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("d_null")),
          ("owner_id", @driver.SqlValue::Text("charlie")),
          ("access_token", @driver.SqlValue::Null),
          ("title", @driver.SqlValue::Text("NullTokenDoc")),
        ]),
      ),
    )

    // 1. Bound NULL param + caller_id=None MUST fail-closed (0 rows, never flip NOT(OnlyBy) to TRUE)
    let r_null_param = eng.query(
      "q_with_opt_tok",
      input=@engine.QueryInput::new(
        params=Map([("access_token", @driver.SqlValue::Null)]),
        caller_id=None,
      ),
    )
    assert_eq(r_null_param.rows.length(), 0)

    // 2. Omitted optional param + caller_id=None MUST fail-closed (0 rows)
    let r_omitted = eng.query(
      "q_with_opt_tok",
      input=@engine.QueryInput::new(caller_id=None),
    )
    assert_eq(r_omitted.rows.length(), 0)

    // 3. Query without access_token param at all (unmapped -> NULL::boolean) + caller_id=None MUST fail-closed (0 rows)
    let r_unmapped_anon = eng.query(
      "q_no_tok_param",
      input=@engine.QueryInput::new(caller_id=None),
    )
    assert_eq(r_unmapped_anon.rows.length(), 0)

    // 4. Same unmapped query WITH caller_id=Some("alice") MUST return ONLY alice's row
    // (NULL::boolean OR (owner_id = 'alice') -> TRUE for alice, NULL for bob/charlie)
    let r_unmapped_alice = eng.query(
      "q_no_tok_param",
      input=@engine.QueryInput::new(caller_id=Some("alice")),
    )
    assert_eq(r_unmapped_alice.rows.length(), 1)
    assert_eq(
      m02s1_row_val(r_unmapped_alice.rows[0], "title"),
      @driver.SqlValue::Text("AliceSecret"),
    )

    // 5. Positive control: non-null access_token="tok_alice" + caller_id=None:
    //    - d_alice ("tok_alice" = "tok_alice" -> TRUE -> NOT TRUE = FALSE) -> excluded
    //    - d_bob ("tok_bob" = "tok_alice" -> FALSE -> NOT FALSE = TRUE) -> returned
    //    - d_null (NULL = "tok_alice" -> NULL -> NOT NULL = NULL) -> fail-closed excluded
    let r_pos_not = eng.query(
      "q_with_opt_tok",
      input=@engine.QueryInput::new(
        params=Map([("access_token", @driver.SqlValue::Text("tok_alice"))]),
        caller_id=None,
      ),
    )
    assert_eq(r_pos_not.rows.length(), 1)
    assert_eq(
      m02s1_row_val(r_pos_not.rows[0], "title"),
      @driver.SqlValue::Text("BobSecret"),
    )

    // --- Part B: Positive `OnlyBy("access_token")` + `Allow(owner_id == CallerId)` ---
    m02s1_reset_schema(pg)
    let plan_pos = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_m02s1_read_pos",
        entities=[auth_d.build_spec()],
        policies=[
          @ontology.PolicySpec::new(
            name="pol_onlyby_pos",
            entity="m02s1_doc",
            mode=@ontology.PolicyMode::OnlyBy(col="access_token"),
            shows_cols=["owner_id", "title"],
            predicate=@ontology.PolicyExpr::AllowAll,
          ),
          @ontology.PolicySpec::new(
            name="pol_owner_pos",
            entity="m02s1_doc",
            mode=@ontology.PolicyMode::Allow,
            shows_cols=["owner_id", "title"],
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::TargetCol(entity="m02s1_doc", col="owner_id"),
                @ontology.Expr::CallerId,
              ),
            ),
          ),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "add_doc",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "owner_id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "access_token",
                value_type: @ontology.ColumnValueType::Text,
                required: false,
              },
              {
                name: "title",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "ad",
                b_doc,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
        ],
        queries=[
          @ontology.QuerySpec::new(
            name="q_pos_opt",
            entity="m02s1_doc",
            params=[
              {
                name: "access_token",
                value_type: @ontology.ColumnValueType::Text,
                required: false,
              },
            ],
            projections=[@ontology.project_field(d_title)],
          ),
          @ontology.QuerySpec::new(name="q_pos_unmapped", entity="m02s1_doc", projections=[
            @ontology.project_field(d_title),
          ]),
        ],
      ),
    ])

    let eng_pos = @engine.Engine::open(pg, plan_pos)
    let _ = eng_pos.dispatch(
      "add_doc",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("p1")),
          ("owner_id", @driver.SqlValue::Text("alice")),
          ("access_token", @driver.SqlValue::Text("secret_1")),
          ("title", @driver.SqlValue::Text("P1")),
        ]),
      ),
    )
    let _ = eng_pos.dispatch(
      "add_doc",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("p2")),
          ("owner_id", @driver.SqlValue::Text("bob")),
          ("access_token", @driver.SqlValue::Text("secret_2")),
          ("title", @driver.SqlValue::Text("P2")),
        ]),
      ),
    )

    // Positive OnlyBy with NULL/omitted/unmapped param & caller_id=None -> 0 rows
    assert_eq(
      eng_pos.query(
        "q_pos_opt",
        input=@engine.QueryInput::new(
          params=Map([("access_token", @driver.SqlValue::Null)]),
          caller_id=None,
        ),
      ).rows.length(),
      0,
    )
    assert_eq(
      eng_pos.query(
        "q_pos_unmapped",
        input=@engine.QueryInput::new(caller_id=None),
      ).rows.length(),
      0,
    )
    // Matching caller_id still succeeds via disjunctive Allow branch
    let r_pos_owner = eng_pos.query(
      "q_pos_unmapped",
      input=@engine.QueryInput::new(caller_id=Some("alice")),
    )
    assert_eq(r_pos_owner.rows.length(), 1)
    assert_eq(
      m02s1_row_val(r_pos_owner.rows[0], "title"),
      @driver.SqlValue::Text("P1"),
    )
    // Matching OnlyBy credential returns matching row even with caller_id=None
    let r_pos_tok = eng_pos.query(
      "q_pos_opt",
      input=@engine.QueryInput::new(
        params=Map([("access_token", @driver.SqlValue::Text("secret_2"))]),
        caller_id=None,
      ),
    )
    assert_eq(r_pos_tok.rows.length(), 1)
    assert_eq(
      m02s1_row_val(r_pos_tok.rows[0], "title"),
      @driver.SqlValue::Text("P2"),
    )
  })
}

///|
async test "m02_s1_02_write_caller_policy_and_projected_not_onlyby_3vl_fail_closed: PG 18 dispatch unified compile_policy_expr_sql" {
  @driver.with_isolated_pg_db("m02_s1_02_write_not_onlyby", async fn(pg) {
    let (auth_v, _, (v_owner, v_tok, v_blk)) = @ontology.define_entity(
      M02S1Vault::Witness,
      "m02s1_vault",
      fn(m) {
        let owner = m.fact_string("owner_id")
        let tok = m.registered_string("access_token", nullable=true)
        let blk = m.registered_string("blocked_token", nullable=true)
        (owner, tok, blk)
      },
    )
    let (auth_t, _, (t_note, t_tok)) = @ontology.define_entity(
      M02S1Task::Witness,
      "m02s1_task",
      fn(m) {
        let note = m.registered_string("note")
        let tok = m.registered_string("access_token", nullable=true)
        (note, tok)
      },
    )
    let (auth_a, _, a_status) = @ontology.define_entity(
      M02S1Acct::Witness,
      "m02s1_acct",
      fn(m) {
        m.state_col("status", states=["active", "suspended"], initial_states=[
          "active",
        ])
      },
    )
    let b_vault = auth_v.export_birth(
      "b_vault",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_v, v_owner, @ontology.Expr::Param("owner_id")),
        @ontology.birth_set(
          auth_v,
          v_tok,
          @ontology.Expr::Param("access_token"),
        ),
        @ontology.birth_set(
          auth_v,
          v_blk,
          @ontology.Expr::Param("blocked_token"),
        ),
      ]),
    )
    let b_task = auth_t.export_birth(
      "b_task",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_t, t_note, @ontology.Expr::Param("note")),
        @ontology.birth_set(auth_t, t_tok, @ontology.Expr::Param("task_token")),
      ]),
    )
    let b_acct = auth_a.export_birth(
      "b_acct",
      body=@ontology.patch_stmt([
        @ontology.birth_set(
          auth_a,
          a_status,
          @ontology.Expr::LitString("active"),
        ),
      ]),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_m02s1_write",
        entities=[auth_v.build_spec(), auth_t.build_spec(), auth_a.build_spec()],
        policies=[
          // Policy on m02s1_task tested via OutcomeSpec::Projected
          @ontology.PolicySpec::new(
            name="pol_task_not_onlyby",
            entity="m02s1_task",
            mode=@ontology.PolicyMode::Allow,
            shows_cols=["note"],
            predicate=@ontology.PolicyExpr::Not(
              @ontology.PolicyExpr::OnlyBy(col="access_token"),
            ),
          ),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "seed_vault",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "owner_id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "access_token",
                value_type: @ontology.ColumnValueType::Text,
                required: false,
              },
              {
                name: "blocked_token",
                value_type: @ontology.ColumnValueType::Text,
                required: false,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "bv",
                b_vault,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "seed_acct",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "ba",
                b_acct,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          // Single-check caller_policy: Has(m02s1_vault, Or(Not(OnlyBy("access_token")), owner_id == CallerId))
          @ontology.InteractionDecl::new(
            "write_single_not_onlyby",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "note",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "task_token",
                value_type: @ontology.ColumnValueType::Text,
                required: false,
              },
              {
                name: "access_token",
                value_type: @ontology.ColumnValueType::Text,
                required: false,
              },
            ],
            caller_policy=Some(
              @ontology.PolicyExpr::Has(
                entity="m02s1_vault",
                predicate=@ontology.PolicyExpr::Or(
                  @ontology.PolicyExpr::Not(
                    @ontology.PolicyExpr::OnlyBy(col="access_token"),
                  ),
                  @ontology.PolicyExpr::Predicate(
                    @ontology.Expr::Binary(
                      @ontology.BinaryOp::Eq,
                      @ontology.Expr::TargetCol(
                        entity="m02s1_vault",
                        col="owner_id",
                      ),
                      @ontology.Expr::CallerId,
                    ),
                  ),
                ),
              ),
            ),
            actions=[
              @ontology.bind_birth_action(
                "bt1",
                b_task,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
            outcome=@ontology.OutcomeSpec::Projected(
              entity="m02s1_task",
              cols=ReadOnlyArray::from_array([@ontology.project_field(t_note)]),
            ),
          ),
          // Multi-guard (CASE path): caller_policy (IsLiveEntity) + guard 1 (OnlyBy) + guard 2 (Not(OnlyBy))
          @ontology.InteractionDecl::new(
            "write_multi_guard_onlyby",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "note",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "task_token",
                value_type: @ontology.ColumnValueType::Text,
                required: false,
              },
              {
                name: "access_token",
                value_type: @ontology.ColumnValueType::Text,
                required: false,
              },
              {
                name: "blocked_token",
                value_type: @ontology.ColumnValueType::Text,
                required: false,
              },
            ],
            caller_policy=Some(
              @ontology.policy_is_live_entity(
                subject_entity="m02s1_acct",
                subject_expr=@ontology.Expr::CallerId,
                live_col=Some("status"),
                live_states=["active"],
              ),
            ),
            caller_guards=[
              (
                "NEED_ACCESS_TOKEN",
                @ontology.PolicyExpr::Has(
                  entity="m02s1_vault",
                  predicate=@ontology.PolicyExpr::OnlyBy(col="access_token"),
                ),
              ),
              (
                "BLOCKED_GUARD_DENIED",
                @ontology.PolicyExpr::Has(
                  entity="m02s1_vault",
                  predicate=@ontology.PolicyExpr::Not(
                    @ontology.PolicyExpr::OnlyBy(col="blocked_token"),
                  ),
                ),
              ),
            ],
            actions=[
              @ontology.bind_birth_action(
                "bt2",
                b_task,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)
    let _ = eng.dispatch(
      "seed_acct",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("alice"))]),
      ),
    )
    let _ = eng.dispatch(
      "seed_vault",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("v1")),
          ("owner_id", @driver.SqlValue::Text("alice")),
          ("access_token", @driver.SqlValue::Text("tok_alice")),
          ("blocked_token", @driver.SqlValue::Text("blk_1")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "seed_vault",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("v_null")),
          ("owner_id", @driver.SqlValue::Text("nobody")),
          ("access_token", @driver.SqlValue::Null),
          ("blocked_token", @driver.SqlValue::Null),
        ]),
      ),
    )

    // 1. Single-check: caller_id=None + access_token=Null -> Refused (Fail-Closed)
    let r_null : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
      eng.dispatch(
        "write_single_not_onlyby",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("t_fail_null")),
            ("note", @driver.SqlValue::Text("nope")),
            ("task_token", @driver.SqlValue::Text("tok_t1")),
            ("access_token", @driver.SqlValue::Null),
          ]),
          caller_id=None,
        ),
      ),
    ) catch {
      e => Err(e)
    }
    assert_true(
      r_null is Err(@engine.EngineError::Refused(code="CALLER_POLICY_DENIED")),
    )

    // 2. Single-check: caller_id=None + access_token omitted (missing -> NULL::boolean) -> Refused (Fail-Closed)
    let r_missing : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
      eng.dispatch(
        "write_single_not_onlyby",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("t_fail_missing")),
            ("note", @driver.SqlValue::Text("nope")),
            ("task_token", @driver.SqlValue::Text("tok_t1")),
          ]),
          caller_id=None,
        ),
      ),
    ) catch {
      e => Err(e)
    }
    assert_true(
      r_missing
      is Err(@engine.EngineError::Refused(code="CALLER_POLICY_DENIED")),
    )

    // 3. Single-check: caller_id=None + access_token="tok_alice" matches v1 (NOT TRUE=FALSE) and v_null (NOT NULL=NULL) -> Refused
    let r_match_tok : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
      eng.dispatch(
        "write_single_not_onlyby",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("t_fail_same")),
            ("note", @driver.SqlValue::Text("nope")),
            ("task_token", @driver.SqlValue::Text("tok_t1")),
            ("access_token", @driver.SqlValue::Text("tok_alice")),
          ]),
          caller_id=None,
        ),
      ),
    ) catch {
      e => Err(e)
    }
    assert_true(
      r_match_tok
      is Err(@engine.EngineError::Refused(code="CALLER_POLICY_DENIED")),
    )

    // 4. Single-check: caller_id=Some("alice") + access_token omitted -> Allowed via Or(NULL, owner_id='alice'),
    //    AND OutcomeSpec::Projected on m02s1_task has Not(OnlyBy("access_token")) with missing param -> 0 projected rows (Fail-Closed)!
    let r_ok_alice = eng.dispatch(
      "write_single_not_onlyby",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("t_ok_alice")),
          ("note", @driver.SqlValue::Text("by_alice")),
          ("task_token", @driver.SqlValue::Text("tok_task_a")),
        ]),
        caller_id=Some("alice"),
      ),
    )
    match r_ok_alice.outcome {
      @engine.DispatchOutcome::Projected(entity="m02s1_task", rows~) =>
        assert_eq(rows.length(), 0)
      _ => fail("expected empty Projected outcome when OnlyBy param is missing")
    }

    // 5. Positive control: caller_id=None + access_token="tok_other" (differs from v1's "tok_alice" and task's "tok_task_b"):
    //    Allowed AND OutcomeSpec::Projected returns the created task row!
    let r_ok_other = eng.dispatch(
      "write_single_not_onlyby",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("t_ok_other")),
          ("note", @driver.SqlValue::Text("by_other")),
          ("task_token", @driver.SqlValue::Text("tok_task_b")),
          ("access_token", @driver.SqlValue::Text("tok_other")),
        ]),
        caller_id=None,
      ),
    )
    match r_ok_other.outcome {
      @engine.DispatchOutcome::Projected(entity="m02s1_task", rows~) => {
        assert_eq(rows.length(), 1)
        assert_eq(
          m02s1_row_val(rows[0], "note"),
          @driver.SqlValue::Text("by_other"),
        )
      }
      _ => fail("expected 1 Projected row when Not(OnlyBy) evaluates to TRUE")
    }

    // 6. Multi-guard CASE path:
    //    - caller_id=None -> IsLiveEntity fails first ("CALLER_POLICY_DENIED")
    let r_mg0 : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
      eng.dispatch(
        "write_multi_guard_onlyby",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("mg0")),
            ("note", @driver.SqlValue::Text("mg0")),
            ("access_token", @driver.SqlValue::Text("tok_alice")),
            ("blocked_token", @driver.SqlValue::Text("blk_other")),
          ]),
          caller_id=None,
        ),
      ),
    ) catch {
      e => Err(e)
    }
    assert_true(
      r_mg0 is Err(@engine.EngineError::Refused(code="CALLER_POLICY_DENIED")),
    )

    //    - caller_id=Some("alice") + missing access_token -> guard 1 ("NEED_ACCESS_TOKEN")
    let r_mg1 : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
      eng.dispatch(
        "write_multi_guard_onlyby",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("mg1")),
            ("note", @driver.SqlValue::Text("mg1")),
            ("blocked_token", @driver.SqlValue::Text("blk_other")),
          ]),
          caller_id=Some("alice"),
        ),
      ),
    ) catch {
      e => Err(e)
    }
    assert_true(
      r_mg1 is Err(@engine.EngineError::Refused(code="NEED_ACCESS_TOKEN")),
    )

    //    - caller_id=Some("alice") + matching access_token + missing/null blocked_token -> guard 2 ("BLOCKED_GUARD_DENIED", Fail-Closed!)
    let r_mg2_missing : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
      eng.dispatch(
        "write_multi_guard_onlyby",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("mg2m")),
            ("note", @driver.SqlValue::Text("mg2m")),
            ("access_token", @driver.SqlValue::Text("tok_alice")),
          ]),
          caller_id=Some("alice"),
        ),
      ),
    ) catch {
      e => Err(e)
    }
    assert_true(
      r_mg2_missing
      is Err(@engine.EngineError::Refused(code="BLOCKED_GUARD_DENIED")),
    )

    let r_mg2_null : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
      eng.dispatch(
        "write_multi_guard_onlyby",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("mg2n")),
            ("note", @driver.SqlValue::Text("mg2n")),
            ("access_token", @driver.SqlValue::Text("tok_alice")),
            ("blocked_token", @driver.SqlValue::Null),
          ]),
          caller_id=Some("alice"),
        ),
      ),
    ) catch {
      e => Err(e)
    }
    assert_true(
      r_mg2_null
      is Err(@engine.EngineError::Refused(code="BLOCKED_GUARD_DENIED")),
    )

    //    - caller_id=Some("alice") + matching access_token + non-matching blocked_token="blk_other" -> Ok!
    let r_mg_ok = eng.dispatch(
      "write_multi_guard_onlyby",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("mg_ok")),
          ("note", @driver.SqlValue::Text("mg_ok")),
          ("access_token", @driver.SqlValue::Text("tok_alice")),
          ("blocked_token", @driver.SqlValue::Text("blk_other")),
        ]),
        caller_id=Some("alice"),
      ),
    )
    assert_true(r_mg_ok.layers_executed >= 1)
  })
}
