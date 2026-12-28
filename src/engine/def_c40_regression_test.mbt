///|
/// Regression suite for `DEF-C40-01` .. `DEF-C40-04` (covering all 9 reproduction scenarios on PG 18.7):
/// - `DEF-C40-01`: Multi-path same-entity `Personal` erasure (buyer/seller + all 6 internal tables
///   + 5k EXPLAIN 0 Seq Scan) and cross-caller/child-entity/multi-subject `"_Idempotency_"` zero residue.
/// - `DEF-C40-02`: `VisibleOr` exhaustive `Expr` (`TargetCol`/`JoinCol`/`EntityCol`) closure,
///   `LEFT JOIN` FK visibility + target row-policy pushdown, and `shows_cols=[]` universal set.
/// - `DEF-C40-03`: Disjunctive `AllowAll` `L_pc` birth existence, `OutcomeSpec` (`CreatedIds`/
///   `UpdatedVersion`) visibility & `CountOnly`, `caller_policy` `L_pc`, and `O1`/`Q11`
///   `shows_cols`-hidden derived column + Graph 1 `F(w)` closure.
/// - `DEF-C40-04`: `Q6` `OnlyBy` alias parameter & disjunctive `Allow` unification, and
///   `Q5` multi-subject `IsLive(CallerId)` Fail-Closed + `host_entity` check.

///|
priv enum C40User {
  Witness
}

///|
priv enum C40Deal {
  Witness
}

///|
priv enum C40Order {
  Witness
}

///|
priv enum C40Doc {
  Witness
}

///|
priv enum C40Org {
  Witness
}

///|
priv enum C40Agg {
  Witness
}

///|
async fn c40_reset_schema(pg : &@driver.DatabaseDriver) -> Unit {
  let _ = pg.execute("DROP SCHEMA public CASCADE", [])
  let _ = pg.execute("CREATE SCHEMA public", [])
}

///|
/// `DEF-C40-01` (Repro 1A + 1B + 5k EXPLAIN 0 Seq Scan):
/// 1A: Same entity `c40_deal` declares TWO distinct `subject_path`s to `c40_user`:
///     `buyer_contact -> ["buyer_id"]` and `seller_contact -> ["seller_id"]`.
///     Erasing `"u_alice"` MUST erase Alice's buyer AND seller canaries across `c40_deal` +
///     all internal tables with dynamic canary hits == 0, while preserving Bob's `seller_contact`
///     on `d1` (`buyer=u_alice, seller=u_bob`) intact!
/// 1B: Admin (`caller_id=Some("admin_1")`) with `idempotency_key` dispatches `create_u`,
///     System (`caller_id=None`) with `idempotency_key` dispatches child `create_o` (`user_id="u_carol"`),
///     and Admin dispatches multi-subject `create_deal` (`buyer_id="u_bob", seller_id="u_carol"`):
///     erasing `"u_carol"` MUST yield 0 canary hits in `"_Idempotency_"` and across all tables!
/// 1C: 5,000-row `EXPLAIN (COSTS OFF)` 0 Seq Scan on multi-path + `_Idempotency_` erasure SQL.
async test "def_c40_01: multi-path same-entity erasure, cross-caller/child _Idempotency_ zero residue, and 5k EXPLAIN 0 Seq Scan" {
  @driver.with_isolated_pg_db("def_c40_01_erasure", async fn(pg) {
    let (auth_u, ent_u, (u_email, u_state)) = @ontology.define_entity(
      C40User::Witness,
      "c40_user",
      fn(m) {
        let em = m.registered_personal_string(
          "email",
          subject_entity="c40_user",
          subject_path=["id"],
          nullable=true,
        )
        let st = m.state_col("state", states=["active", "closed"], initial_states=[
          "active",
        ])
        (em, st)
      },
    )
    let (auth_d, _, (d_buyer, d_seller, d_b_contact, d_s_contact, d_state)) = @ontology.define_entity(
      C40Deal::Witness,
      "c40_deal",
      fn(m) {
        let bid = m.fact_ref(ent_u, "buyer_id")
        let sid = m.fact_ref(ent_u, "seller_id")
        let bc = m.registered_personal_string(
          "buyer_contact",
          subject_entity="c40_user",
          subject_path=["buyer_id"],
          nullable=true,
        )
        let sc = m.registered_personal_string(
          "seller_contact",
          subject_entity="c40_user",
          subject_path=["seller_id"],
          nullable=true,
        )
        let st = m.state_col("state", states=["open", "settled"], initial_states=[
          "open",
        ])
        (bid, sid, bc, sc, st)
      },
    )
    let (auth_o, _, (o_uid, o_addr, o_state)) = @ontology.define_entity(
      C40Order::Witness,
      "c40_ord",
      fn(m) {
        let uid = m.fact_ref(ent_u, "user_id")
        let addr = m.registered_personal_string(
          "addr",
          subject_entity="c40_user",
          subject_path=["user_id"],
          nullable=true,
        )
        let st = m.state_col("state", states=["open", "done"], initial_states=[
          "open",
        ])
        (uid, addr, st)
      },
    )

    let b_u = auth_u.export_birth(
      "b_u",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_u, u_email, @ontology.Expr::Param("email")),
        @ontology.birth_state(auth_u, u_state, "active"),
      ]),
    )
    let b_d = auth_d.export_birth(
      "b_d",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_d, d_buyer, @ontology.Expr::Param("buyer_id")),
        @ontology.birth_set(
          auth_d,
          d_seller,
          @ontology.Expr::Param("seller_id"),
        ),
        @ontology.birth_set(
          auth_d,
          d_b_contact,
          @ontology.Expr::Param("buyer_contact"),
        ),
        @ontology.birth_set(
          auth_d,
          d_s_contact,
          @ontology.Expr::Param("seller_contact"),
        ),
        @ontology.birth_state(auth_d, d_state, "open"),
      ]),
    )
    let b_o = auth_o.export_birth(
      "b_o",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_o, o_uid, @ontology.Expr::Param("user_id")),
        @ontology.birth_set(auth_o, o_addr, @ontology.Expr::Param("addr")),
        @ontology.birth_state(auth_o, o_state, "open"),
      ]),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c40_01",
        entities=[
          auth_u.build_spec(),
          auth_d.build_spec(foreign_keys=[
            {
              name: "fk_d_buyer",
              child_fk_col: "buyer_id",
              target_entity: "c40_user",
              parent_ref_col: "id",
            },
            {
              name: "fk_d_seller",
              child_fk_col: "seller_id",
              target_entity: "c40_user",
              parent_ref_col: "id",
            },
          ]),
          auth_o.build_spec(foreign_keys=[
            {
              name: "fk_o_user",
              child_fk_col: "user_id",
              target_entity: "c40_user",
              parent_ref_col: "id",
            },
          ]),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "create_u",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "email",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "au",
                b_u,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
            outcome=@ontology.OutcomeSpec::Projected(
              entity="c40_user",
              cols=ReadOnlyArray::from_array([@ontology.project_field(u_email)]),
            ),
          ),
          @ontology.InteractionDecl::new(
            "create_deal",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "buyer_id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "seller_id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "buyer_contact",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "seller_contact",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "ad",
                b_d,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
            outcome=@ontology.OutcomeSpec::Projected(
              entity="c40_deal",
              cols=ReadOnlyArray::from_array([
                @ontology.project_field(d_b_contact),
                @ontology.project_field(d_s_contact),
              ]),
            ),
          ),
          @ontology.InteractionDecl::new(
            "create_o",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "user_id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "addr",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "ao",
                b_o,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
            outcome=@ontology.OutcomeSpec::Projected(
              entity="c40_ord",
              cols=ReadOnlyArray::from_array([@ontology.project_field(o_addr)]),
            ),
          ),
        ],
        outboxes=[
          @ontology.OutboxDecl::new(
            name="ob_deal",
            source_entity="c40_deal",
            trigger_on_born=true,
            topic="deal.events",
            payload_cols=[
              @ontology.project_field(d_b_contact),
              @ontology.project_field(d_s_contact),
            ],
            subject_id_col=Some("buyer_id"),
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)

    // --- 1A: Multi-path buyer/seller erasure & Bob preservation ---
    let _ = eng.dispatch(
      "create_u",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("u_alice")),
          ("email", @driver.SqlValue::Text("ALICE_EMAIL_CANARY")),
        ]),
        caller_id=Some("admin_1"),
        idempotency_key=Some("ik_admin_alice"),
      ),
    )
    let _ = eng.dispatch(
      "create_u",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("u_bob")),
          ("email", @driver.SqlValue::Text("BOB_EMAIL_KEEP")),
        ]),
      ),
    )
    // d1: buyer=u_alice, seller=u_bob
    let _ = eng.dispatch(
      "create_deal",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("d1")),
          ("buyer_id", @driver.SqlValue::Text("u_alice")),
          ("seller_id", @driver.SqlValue::Text("u_bob")),
          ("buyer_contact", @driver.SqlValue::Text("ALICE_BUYER_CANARY")),
          ("seller_contact", @driver.SqlValue::Text("BOB_SELLER_KEEP_ME")),
        ]),
      ),
    )
    // d2: buyer=u_bob, seller=u_alice
    let _ = eng.dispatch(
      "create_deal",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("d2")),
          ("buyer_id", @driver.SqlValue::Text("u_bob")),
          ("seller_id", @driver.SqlValue::Text("u_alice")),
          ("buyer_contact", @driver.SqlValue::Text("BOB_BUYER_KEEP_ME")),
          ("seller_contact", @driver.SqlValue::Text("ALICE_SELLER_CANARY")),
        ]),
      ),
    )

    // --- 1B: Admin & System child-entity & multi-subject `_Idempotency_` ---
    let _ = eng.dispatch(
      "create_u",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("u_carol")),
          ("email", @driver.SqlValue::Text("CAROL_ADMIN_IDEM_CANARY")),
        ]),
        caller_id=Some("admin_1"),
        idempotency_key=Some("ik_admin_carol"),
      ),
    )
    let _ = eng.dispatch(
      "create_o",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o_carol_1")),
          ("user_id", @driver.SqlValue::Text("u_carol")),
          ("addr", @driver.SqlValue::Text("CAROL_CHILD_IDEM_CANARY")),
        ]),
        caller_id=None,
        idempotency_key=Some("ik_sys_carol_ord"),
      ),
    )
    let _ = eng.dispatch(
      "create_deal",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("d_carol_seller")),
          ("buyer_id", @driver.SqlValue::Text("u_bob")),
          ("seller_id", @driver.SqlValue::Text("u_carol")),
          ("buyer_contact", @driver.SqlValue::Text("BOB_BUYER_2_KEEP")),
          ("seller_contact", @driver.SqlValue::Text("CAROL_DEAL_IDEM_CANARY")),
        ]),
        caller_id=Some("admin_2"),
        idempotency_key=Some("ik_admin_carol_deal"),
      ),
    )

    // Pre-erasure canary presence assertions
    assert_true(
      eng.scan_canary_across_public_schema("ALICE_SELLER_CANARY").total_hits > 0,
    )
    assert_true(
      eng.scan_canary_across_public_schema("CAROL_ADMIN_IDEM_CANARY").total_hits >
      0,
    )
    assert_true(
      eng.scan_canary_across_public_schema("CAROL_CHILD_IDEM_CANARY").total_hits >
      0,
    )
    assert_true(
      eng.scan_canary_across_public_schema("CAROL_DEAL_IDEM_CANARY").total_hits >
      0,
    )

    // Erase Alice
    let _ = eng.erase_subject(subject_entity="c40_user", subject_id="u_alice")

    // Alice's buyer, seller, and email canaries MUST all be strictly 0 across the entire DB!
    let r_a_email = eng.scan_canary_across_public_schema("ALICE_EMAIL_CANARY")
    assert_eq(r_a_email.total_hits, 0)
    let r_a_buyer = eng.scan_canary_across_public_schema("ALICE_BUYER_CANARY")
    assert_eq(r_a_buyer.total_hits, 0)
    let r_a_seller = eng.scan_canary_across_public_schema("ALICE_SELLER_CANARY")
    assert_eq(r_a_seller.total_hits, 0)

    // Bob's `seller_contact` on `d1` AND `buyer_contact` on `d2` MUST remain intact!
    let d1_rows = s41_query(
      pg,
      "SELECT \"buyer_contact\", \"seller_contact\" FROM \"c40_deal\" WHERE \"id\" = 'd1'",
      [],
    )
    assert_eq(d1_rows.length(), 1)
    assert_eq(d1_rows[0].get_at(0), Some(@driver.SqlValue::Null))
    assert_eq(
      d1_rows[0].get_at(1),
      Some(@driver.SqlValue::Text("BOB_SELLER_KEEP_ME")),
    )
    let d2_rows = s41_query(
      pg,
      "SELECT \"buyer_contact\", \"seller_contact\" FROM \"c40_deal\" WHERE \"id\" = 'd2'",
      [],
    )
    assert_eq(d2_rows.length(), 1)
    assert_eq(
      d2_rows[0].get_at(0),
      Some(@driver.SqlValue::Text("BOB_BUYER_KEEP_ME")),
    )
    assert_eq(d2_rows[0].get_at(1), Some(@driver.SqlValue::Null))

    // Erase Carol -> Admin, System-child, and Multi-subject `_Idempotency_` canaries MUST be 0!
    let _ = eng.erase_subject(subject_entity="c40_user", subject_id="u_carol")
    assert_eq(
      eng.scan_canary_across_public_schema("CAROL_ADMIN_IDEM_CANARY").total_hits,
      0,
    )
    assert_eq(
      eng.scan_canary_across_public_schema("CAROL_CHILD_IDEM_CANARY").total_hits,
      0,
    )
    assert_eq(
      eng.scan_canary_across_public_schema("CAROL_DEAL_IDEM_CANARY").total_hits,
      0,
    )

    // 1C: M in {1, 20, 1000} O(1) constant SQL / bound params / normalized templates on multi-path erasure
    let cdrv = @driver.CountingDriver::new(pg)
    let ceng = @engine.Engine::open(cdrv, plan)
    let mut prev_sql_cnt : Int32 = -1
    let mut prev_bound_params : Int32 = -1
    let mut prev_templates : ReadOnlyArray[String] = ReadOnlyArray::from_array([])
    for m_size in [1, 20, 1000] {
      let uid = "u_scale_\{m_size}"
      let _ = eng.dispatch(
        "create_u",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text(uid)),
            ("email", @driver.SqlValue::Text("scale_\{m_size}@ex.com")),
          ]),
          caller_id=Some("admin_scale"),
          idempotency_key=Some("ik_scale_\{m_size}"),
        ),
      )
      // Insert `m_size` deals (half as buyer, half as seller)
      s41_exec(
        pg,
        "INSERT INTO \"c40_deal\" (\"id\", \"buyer_id\", \"seller_id\", \"buyer_contact\", \"seller_contact\", \"state\") SELECT 'sd_' || $1::text || '_' || g::text, CASE WHEN g % 2 = 0 THEN $1::text ELSE 'u_bob' END, CASE WHEN g % 2 = 1 THEN $1::text ELSE 'u_bob' END, 'bc_' || g::text, 'sc_' || g::text, 'open' FROM generate_series(1, $2::int) AS g",
        [@driver.SqlValue::Text(uid), @driver.SqlValue::Int(m_size.to_int64())],
      )
      cdrv.reset()
      let _ = ceng.erase_subject(subject_entity="c40_user", subject_id=uid)
      let snap = cdrv.snapshot()
      assert_eq(snap.tx_attempts, 1)
      if prev_sql_cnt < 0 {
        prev_sql_cnt = snap.sql_count
        prev_bound_params = snap.total_bound_params
        prev_templates = snap.normalized_sql_templates
      } else {
        assert_eq(snap.sql_count, prev_sql_cnt)
        assert_eq(snap.total_bound_params, prev_bound_params)
        assert_eq(snap.normalized_sql_templates, prev_templates)
      }
    }

    // 1D: 5,000-row EXPLAIN (COSTS OFF) 0 Seq Scan on multi-path + all internal tables (incl. `_Idempotency_`)
    s41_exec(
      pg,
      "INSERT INTO \"c40_user\" (\"id\", \"email\", \"state\") SELECT 'bg_u_' || lpad(g::text, 5, '0'), 'e_' || g::text, 'active' FROM generate_series(1, 5000) AS g",
      [],
    )
    s41_exec(
      pg,
      "INSERT INTO \"c40_deal\" (\"id\", \"buyer_id\", \"seller_id\", \"buyer_contact\", \"seller_contact\", \"state\") SELECT 'bg_d_' || lpad(g::text, 5, '0'), 'bg_u_' || lpad(g::text, 5, '0'), 'bg_u_' || lpad(((g % 5000) + 1)::text, 5, '0'), 'bc_' || g::text, 'sc_' || g::text, 'open' FROM generate_series(1, 5000) AS g",
      [],
    )
    s41_exec(
      pg,
      "INSERT INTO \"c40_ord\" (\"id\", \"user_id\", \"addr\", \"state\") SELECT 'bg_o_' || lpad(g::text, 5, '0'), 'bg_u_' || lpad(g::text, 5, '0'), 'addr_' || g::text, 'open' FROM generate_series(1, 5000) AS g",
      [],
    )
    s41_exec(
      pg,
      "INSERT INTO \"_Change_\" (\"tx_id\", \"layer\", \"entity\", \"row_id\", \"col_name\", \"new_val\", \"subject_id\") SELECT g, 0, 'c40_deal', 'bg_d_' || lpad(g::text, 5, '0'), 'buyer_contact', 'v', 'bg_u_' || lpad(g::text, 5, '0') FROM generate_series(1, 5000) AS g",
      [],
    )
    s41_exec(
      pg,
      "INSERT INTO \"_Outbox_\" (\"tx_id\", \"outbox_name\", \"topic\", \"source_entity\", \"source_row_id\", \"event_kind\", \"payload_json\", \"subject_id\", \"next_attempt_at_ms\", \"created_at_ms\", \"updated_at_ms\") SELECT g, 'ob_deal', 'deal.events', 'c40_deal', 'bg_d_' || lpad(g::text, 5, '0'), 'born', '{}', 'bg_u_' || lpad(g::text, 5, '0'), 0, 0, 0 FROM generate_series(1, 5000) AS g",
      [],
    )
    s41_exec(
      pg,
      "INSERT INTO \"_Idempotency_\" (\"interaction_name\", \"idempotency_key\", \"caller_id\", \"payload_sha256\", \"subject_id\", \"outcome_json\", \"created_at_ms\", \"tx_id\") SELECT 'create_deal', 'ik_bg_' || lpad(g::text, 5, '0'), 'admin_' || g::text, 'sha', 'bg_u_' || lpad(g::text, 5, '0'), '{}', 0, g FROM generate_series(1, 5000) AS g",
      [],
    )
    s41_exec(
      pg,
      "INSERT INTO \"_CausalRoot_\" (\"causal_root_key\") SELECT 'c40_deal:bg_d_' || lpad(g::text, 5, '0') FROM generate_series(1, 5000) AS g",
      [],
    )
    s41_exec(
      pg,
      "INSERT INTO \"_ExternalReceipt_\" (\"port_name\", \"correlation_key\", \"causal_root_key\", \"receipt_seq\", \"received_at_ms\", \"payload_json\", \"subject_entity\", \"subject_id\", \"created_at_ms\", \"updated_at_ms\") SELECT 'p1', 'ck_' || g::text, 'c40_deal:bg_d_' || lpad(g::text, 5, '0'), g, 0, '{}', 'c40_user', 'bg_u_' || lpad(g::text, 5, '0'), 0, 0 FROM generate_series(1, 5000) AS g",
      [],
    )
    s41_exec(pg, "ANALYZE", [])

    let erase_ops = eng.compile_erase_subject_sql("c40_user")
    for op in erase_ops {
      let sql = match op {
        @sql_compiler.SqlPlanOp::SubjectTombstoneLock(sql~, ..)
        | @sql_compiler.SqlPlanOp::SubjectEraseTable(sql~, ..) => sql
        _ => ""
      }
      if sql.length() > 0 {
        let exp = s41_explain(pg, sql, [@driver.SqlValue::Text("bg_u_00001")])
        if exp.contains("Seq Scan") {
          fail("Seq Scan detected in EXPLAIN for:\n\{sql}\nPlan:\n\{exp}")
        }
      }
    }
  })
}

///|
/// `DEF-C40-02` (Repro 2A + 2B + 2C + 2D):
/// - `VisibleOr(JoinCol("u", "api_secret"), ...)` -> compile rejected (`SecretColumnProjectionForbidden`);
/// - `VisibleOr(EntityCol("u", ..., "private_note"), ...)` -> compile rejected;
/// - `LEFT JOIN` via `Secret` (or hidden) FK column -> compile rejected;
/// - `LEFT JOIN` to policy-restricted target entity (`is_public = true`) -> target policy pushed
///   into `LEFT JOIN ... ON ...`, zero unauthorized target leak on PG 18.7;
/// - Disjunctive `shows_cols=[]` + `shows_cols=["owner_id", "title"]` -> intersection is `{"owner_id", "title"}`.
async test "def_c40_02: VisibleOr JoinCol/EntityCol closure, LEFT JOIN FK visibility + target policy pushdown, and shows_cols=[] universal set" {
  @driver.with_isolated_pg_db("def_c40_02_visible_join", async fn(pg) {
    let (auth_u, ent_u, (u_name, u_pub, u_sec, u_priv)) = @ontology.define_entity(
      C40User::Witness,
      "c40_u2",
      fn(m) {
        let nm = m.registered_string("name")
        let ip = m.registered_bool("is_public")
        let sc = m.registered_secret_string("api_secret")
        let pr = m.registered_string("private_note")
        (nm, ip, sc, pr)
      },
    )
    let (auth_d, _, (d_owner, d_sec_fk, d_title)) = @ontology.define_entity(
      C40Doc::Witness,
      "c40_d2",
      fn(m) {
        let ow = m.fact_ref(ent_u, "owner_id")
        let sfk = m.fact_secret_string("secret_owner_id")
        let tt = m.registered_string("title")
        (ow, sfk, tt)
      },
    )
    let b_u = auth_u.export_birth(
      "b_u2",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_u, u_name, @ontology.Expr::Param("name")),
        @ontology.birth_set(auth_u, u_pub, @ontology.Expr::Param("is_public")),
        @ontology.birth_set(auth_u, u_sec, @ontology.Expr::Param("api_secret")),
        @ontology.birth_set(
          auth_u,
          u_priv,
          @ontology.Expr::Param("private_note"),
        ),
      ]),
    )
    let b_d = auth_d.export_birth(
      "b_d2",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_d, d_owner, @ontology.Expr::Param("owner_id")),
        @ontology.birth_set(
          auth_d,
          d_sec_fk,
          @ontology.Expr::Param("secret_owner_id"),
        ),
        @ontology.birth_set(auth_d, d_title, @ontology.Expr::Param("title")),
      ]),
    )
    let u_spec = auth_u.build_spec()
    let d_spec = auth_d.build_spec()

    // 2A-1: VisibleOr(JoinCol("u", "api_secret"), ...) MUST be rejected at compile time!
    let r_vo_join_sec : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
      @plan.compile_modules([
        @ontology.SchemaModule::new("m_c40_2a1", entities=[u_spec, d_spec], queries=[
          @ontology.QuerySpec::new(
            name="q_vo_join_sec",
            entity="c40_d2",
            joins=[
              {
                from_alias: "t",
                from_fk_col: "owner_id",
                target_entity: "c40_u2",
                target_ref_col: "id",
                join_alias: "u",
              },
            ],
            projections=[@ontology.project_field(d_title)],
            computed_projections=[
              (
                "leaked_secret",
                @ontology.Expr::VisibleOr(
                  col_expr=@ontology.Expr::JoinCol(
                    join_alias="u",
                    col="api_secret",
                  ),
                  fallback=@ontology.Expr::LitString("REDACTED"),
                ),
              ),
            ],
          ),
        ]),
      ]),
    ) catch {
      err => Err(err)
    }
    match r_vo_join_sec {
      Err(
        @plan.PlanError::SecretColumnProjectionForbidden(
          entity="c40_u2",
          col="api_secret",
          ..
        ),
      ) => ()
      _ =>
        fail(
          "DEF-C40-02(2A-1): expected SecretColumnProjectionForbidden for VisibleOr(JoinCol(Secret))",
        )
    }

    // 2A-2: VisibleOr(EntityCol("c40_u2", ..., "private_note"), ...) where private_note is hidden
    let r_vo_ent_hid : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
      @plan.compile_modules([
        @ontology.SchemaModule::new(
          "m_c40_2a2",
          entities=[u_spec, d_spec],
          policies=[
            @ontology.PolicySpec::new(
              name="p_u_pub",
              entity="c40_u2",
              shows_cols=["name"],
              predicate=@ontology.PolicyExpr::AllowAll,
            ),
            @ontology.PolicySpec::new(
              name="p_u_own",
              entity="c40_u2",
              shows_cols=["name", "private_note"],
              predicate=@ontology.PolicyExpr::Predicate(
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.Expr::TargetCol(entity="c40_u2", col="id"),
                  @ontology.Expr::CallerId,
                ),
              ),
            ),
          ],
          queries=[
            @ontology.QuerySpec::new(
              name="q_vo_ent_hid",
              entity="c40_d2",
              projections=[@ontology.project_field(d_title)],
              computed_projections=[
                (
                  "leaked_note",
                  @ontology.Expr::VisibleOr(
                    col_expr=@ontology.Expr::EntityCol(
                      entity="c40_u2",
                      row_id_expr=@ontology.Expr::TargetCol(
                        entity="c40_d2",
                        col="owner_id",
                      ),
                      col="private_note",
                    ),
                    fallback=@ontology.Expr::LitString("MASKED"),
                  ),
                ),
              ],
            ),
          ],
        ),
      ]),
    ) catch {
      err => Err(err)
    }
    match r_vo_ent_hid {
      Err(
        @plan.PlanError::QueryColumnNotVisible(
          entity="c40_u2",
          col="private_note",
          ..
        ),
      ) => ()
      _ =>
        fail(
          "DEF-C40-02(2A-2): expected QueryColumnNotVisible for unguarded cross-table VisibleOr(EntityCol)",
        )
    }

    // 2B: LEFT JOIN via Secret FK column MUST be rejected at compile time!
    let r_sec_fk_join : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
      @plan.compile_modules([
        @ontology.SchemaModule::new("m_c40_2b", entities=[u_spec, d_spec], queries=[
          @ontology.QuerySpec::new(
            name="q_sec_fk_join",
            entity="c40_d2",
            joins=[
              {
                from_alias: "t",
                from_fk_col: "secret_owner_id",
                target_entity: "c40_u2",
                target_ref_col: "id",
                join_alias: "u",
              },
            ],
            projections=[@ontology.project_field(d_title)],
            join_projections=[("u", "name", "owner_name")],
          ),
        ]),
      ]),
    ) catch {
      err => Err(err)
    }
    match r_sec_fk_join {
      Err(
        @plan.PlanError::SecretColumnProjectionForbidden(
          entity="c40_d2",
          col="secret_owner_id",
          ..
        ),
      ) => ()
      _ =>
        fail(
          "DEF-C40-02(2B): expected SecretColumnProjectionForbidden for LEFT JOIN via Secret FK",
        )
    }

    // 2C + 2D + VisibleOr(JoinCol) positive policy-aware test on PG 18.7:
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c40_2cd",
        entities=[u_spec, d_spec],
        policies=[
          @ontology.PolicySpec::new(
            name="pol_u_pub",
            entity="c40_u2",
            shows_cols=["name", "is_public"],
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::TargetCol(entity="c40_u2", col="is_public"),
                @ontology.Expr::LitBool(true),
              ),
            ),
          ),
          @ontology.PolicySpec::new(
            name="pol_u_self",
            entity="c40_u2",
            shows_cols=["name", "is_public", "private_note"],
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::TargetCol(entity="c40_u2", col="id"),
                @ontology.Expr::CallerId,
              ),
            ),
          ),
          @ontology.PolicySpec::new(
            name="pol_d_admin",
            entity="c40_d2",
            shows_cols=[],
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::CallerId,
                @ontology.Expr::LitString("admin"),
              ),
            ),
          ),
          @ontology.PolicySpec::new(
            name="pol_d_pub",
            entity="c40_d2",
            shows_cols=["owner_id", "title"],
            predicate=@ontology.PolicyExpr::AllowAll,
          ),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "add_u",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "name",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "is_public",
                value_type: @ontology.ColumnValueType::Bool,
                required: true,
              },
              {
                name: "api_secret",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "private_note",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "au",
                b_u,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "add_d",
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
                name: "secret_owner_id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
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
                b_d,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
        ],
        queries=[
          @ontology.QuerySpec::new(
            name="q_docs_with_owner",
            entity="c40_d2",
            joins=[
              {
                from_alias: "t",
                from_fk_col: "owner_id",
                target_entity: "c40_u2",
                target_ref_col: "id",
                join_alias: "u",
              },
            ],
            projections=[@ontology.project_field(d_title)],
            join_projections=[("u", "name", "owner_name")],
            computed_projections=[
              (
                "safe_note",
                @ontology.Expr::VisibleOr(
                  col_expr=@ontology.Expr::JoinCol(
                    join_alias="u",
                    col="private_note",
                  ),
                  fallback=@ontology.Expr::LitString("MASKED"),
                ),
              ),
            ],
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)
    let _ = eng.dispatch(
      "add_u",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("u_pub")),
          ("name", @driver.SqlValue::Text("PublicAlice")),
          ("is_public", @driver.SqlValue::Bool(true)),
          ("api_secret", @driver.SqlValue::Text("SEC_1")),
          ("private_note", @driver.SqlValue::Text("ALICE_PRIVATE_NOTE")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "add_u",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("u_hid")),
          ("name", @driver.SqlValue::Text("HiddenUser")),
          ("is_public", @driver.SqlValue::Bool(false)),
          ("api_secret", @driver.SqlValue::Text("SEC_2")),
          ("private_note", @driver.SqlValue::Text("HIDDEN_PRIVATE_NOTE")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "add_d",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("doc1")),
          ("owner_id", @driver.SqlValue::Text("u_pub")),
          ("secret_owner_id", @driver.SqlValue::Text("u_hid")),
          ("title", @driver.SqlValue::Text("DocOne")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "add_d",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("doc2")),
          ("owner_id", @driver.SqlValue::Text("u_hid")),
          ("secret_owner_id", @driver.SqlValue::Text("u_hid")),
          ("title", @driver.SqlValue::Text("DocTwo")),
        ]),
      ),
    )

    // Stranger queries `q_docs_with_owner`:
    // - doc1 joins `u_pub` (public) -> owner_name="PublicAlice", safe_note="MASKED" (not owner!)
    // - doc2 joins `u_hid` (is_public=false) -> policy pushed into LEFT JOIN ON -> owner_name=NULL, safe_note="MASKED"!
    let res_stranger = eng.query(
      "q_docs_with_owner",
      input=@engine.QueryInput::new(caller_id=Some("stranger")),
    )
    assert_eq(res_stranger.rows.length(), 2)
    assert_eq(
      s41_row_val(res_stranger.rows[0], "owner_name"),
      @driver.SqlValue::Text("PublicAlice"),
    )
    assert_eq(
      s41_row_val(res_stranger.rows[0], "safe_note"),
      @driver.SqlValue::Text("MASKED"),
    )
    assert_eq(
      s41_row_val(res_stranger.rows[1], "owner_name"),
      @driver.SqlValue::Null,
    )
    assert_eq(
      s41_row_val(res_stranger.rows[1], "safe_note"),
      @driver.SqlValue::Text("MASKED"),
    )

    // Owner `u_pub` sees their own `private_note` via `VisibleOr(JoinCol)`, still NOT `u_hid`!
    let res_alice = eng.query(
      "q_docs_with_owner",
      input=@engine.QueryInput::new(caller_id=Some("u_pub")),
    )
    assert_eq(
      s41_row_val(res_alice.rows[0], "safe_note"),
      @driver.SqlValue::Text("ALICE_PRIVATE_NOTE"),
    )
    assert_eq(
      s41_row_val(res_alice.rows[1], "owner_name"),
      @driver.SqlValue::Null,
    )
  })
}

///|
/// `DEF-C40-03` (Repro 3A + 3B + 3C + 3D):
test "def_c40_03: Q11/O1/O2 L_pc birth existence under disjunctive AllowAll, OutcomeSpec visibility/CountOnly, caller_policy Secret, and shows_cols-hidden derived leak" {
  // 3A: Disjunctive AllowAll + owner policy -> Secret-branched MatchBorn MUST fail!
  let (auth_u, _, u_sec) = @ontology.define_entity(
    C40User::Witness,
    "c40_3a_u",
    fn(m) { m.registered_secret_string("sec_flag") },
  )
  let (auth_d, _, (d_title, d_owner, d_sec)) = @ontology.define_entity(
    C40Doc::Witness,
    "c40_3a_d",
    fn(m) {
      let t = m.registered_string("title", nullable=true)
      let o = m.registered_string("owner_id", nullable=true)
      let s = m.registered_secret_string("sec_val", nullable=true)
      (t, o, s)
    },
  )
  let b_d_sec = auth_d.export_birth(
    "b_d_sec",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.row_field_expr(u_sec, @ontology.Expr::Param("uid")),
        @ontology.Expr::LitString("yes"),
      ),
      then_branch=@ontology.patch_stmt([
        @ontology.birth_set(auth_d, d_sec, @ontology.Expr::LitString("ok")),
      ]),
      else_branch=@ontology.TransitionStmt::Skip,
    ),
  )
  let _ = (d_title, d_owner)
  let r_3a : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c40_3a",
        entities=[auth_u.build_spec(), auth_d.build_spec()],
        policies=[
          @ontology.PolicySpec::new(
            name="pol_pub",
            entity="c40_3a_d",
            shows_cols=["title"],
            predicate=@ontology.PolicyExpr::AllowAll,
          ),
          @ontology.PolicySpec::new(
            name="pol_own",
            entity="c40_3a_d",
            shows_cols=["title", "owner_id"],
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::TargetCol(entity="c40_3a_d", col="owner_id"),
                @ontology.Expr::CallerId,
              ),
            ),
          ),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "secret_born_3a",
            params=[
              {
                name: "did",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "uid",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "ab",
                b_d_sec,
                id_expr=@ontology.Expr::Param("did"),
              ),
            ],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  match r_3a {
    Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)) => ()
    _ =>
      fail(
        "DEF-C40-03(3A): expected ImplicitConfidentialControlFlowLeak for Secret-branched birth on disjunctive AllowAll entity",
      )
  }

  // 3B-1: UpdatedVersion when `_version` is NOT in `shows_cols` -> OutcomeColumnNotVisible
  let (auth_b, _, b_val) = @ontology.define_entity(
    C40Doc::Witness,
    "c40_3b_d",
    fn(m) { m.registered_int("val") },
  )
  let t_b = auth_b.export_transition(
    "t_b",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_b, b_val, @ontology.Expr::LitInt(1L)),
    ]),
  )
  let b_b = auth_b.export_birth(
    "b_b",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_b, b_val, @ontology.Expr::LitInt(1L)),
    ]),
  )
  let r_3b1 : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c40_3b1",
        entities=[auth_b.build_spec()],
        policies=[
          @ontology.PolicySpec::new(
            name="pol_no_ver",
            entity="c40_3b_d",
            shows_cols=["val"],
            predicate=@ontology.PolicyExpr::AllowAll,
          ),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "upd_3b1",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_action(
                "au",
                t_b,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
            outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="c40_3b_d"),
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  match r_3b1 {
    Err(
      @plan.PlanError::OutcomeColumnNotVisible(
        entity="c40_3b_d",
        col="_version",
        ..
      ),
    ) => ()
    _ =>
      fail(
        "DEF-C40-03(3B-1): expected OutcomeColumnNotVisible for UpdatedVersion when _version is hidden",
      )
  }

  // 3B-2: CreatedIds on CountOnly entity -> OutcomeColumnNotVisible
  let r_3b2 : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c40_3b2",
        entities=[auth_b.build_spec()],
        policies=[
          @ontology.PolicySpec::new(
            name="pol_co",
            entity="c40_3b_d",
            mode=@ontology.PolicyMode::CountOnly,
            shows_cols=[],
            predicate=@ontology.PolicyExpr::AllowAll,
          ),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "born_3b2",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "ab",
                b_b,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
            outcome=@ontology.OutcomeSpec::CreatedIds(entity="c40_3b_d"),
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  match r_3b2 {
    Err(
      @plan.PlanError::OutcomeColumnNotVisible(entity="c40_3b_d", col="id", ..),
    ) => ()
    _ =>
      fail(
        "DEF-C40-03(3B-2): expected OutcomeColumnNotVisible for CreatedIds on CountOnly entity",
      )
  }

  // 3C: `caller_policy` reading Secret column without `declassified_cols` -> ImplicitConfidentialControlFlowLeak
  let r_3c : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c40_3c",
        entities=[auth_u.build_spec(), auth_b.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "secret_caller_pol_3c",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            caller_policy=Some(
              @ontology.PolicyExpr::Predicate(
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.row_field_expr(u_sec, @ontology.Expr::CallerId),
                  @ontology.Expr::LitString("ok"),
                ),
              ),
            ),
            actions=[
              @ontology.bind_action(
                "au",
                t_b,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  match r_3c {
    Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)) => ()
    _ =>
      fail(
        "DEF-C40-03(3C): expected ImplicitConfidentialControlFlowLeak for caller_policy reading Secret column",
      )
  }

  // 3D: Public derived column reading `shows_cols`-hidden base column -> DerivedSensitivityLeak
  let (auth_agg, _, (a_hid, a_pub_dbl)) = @ontology.define_entity(
    C40Agg::Witness,
    "c40_3d_a",
    fn(m) {
      let h = m.registered_int("hidden_amt")
      let d = m.derived_int("pub_double")
      (h, d)
    },
  )
  let d_dbl = auth_agg.define_derived(
    a_pub_dbl,
    @ontology.DerivedDef::SameRowScalar(
      expr=@ontology.Expr::Binary(
        @ontology.BinaryOp::Mul,
        @ontology.field_expr(a_hid),
        @ontology.Expr::LitInt(2L),
      ),
    ),
  )
  let r_3d : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
    @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c40_3d",
        entities=[auth_agg.build_spec(derived=[d_dbl])],
        policies=[
          @ontology.PolicySpec::new(
            name="pol_pub_only_dbl",
            entity="c40_3d_a",
            shows_cols=["pub_double"],
            predicate=@ontology.PolicyExpr::AllowAll,
          ),
        ],
      ),
    ]),
  ) catch {
    err => Err(err)
  }
  match r_3d {
    Err(
      @plan.PlanError::DerivedSensitivityLeak(
        entity="c40_3d_a",
        col="pub_double",
        source_col="hidden_amt",
        ..
      ),
    ) => ()
    _ =>
      fail(
        "DEF-C40-03(3D): expected DerivedSensitivityLeak when public derived column reads shows_cols-hidden base column",
      )
  }
}

///|
/// `DEF-C40-04` (Repro 4A + 4B):
async test "def_c40_04: Q6 OnlyBy alias/disjunctive Allow contract and Q5 multi-subject IsLive(CallerId) Fail-Closed + host_entity check" {
  @driver.with_isolated_pg_db("def_c40_04_onlyby_islive", async fn(pg) {
    // --- 4A: OnlyBy alias param + disjunctive Allow on PG 18.7 ---
    let (auth_d, _, (d_inv, d_pub, d_title)) = @ontology.define_entity(
      C40Doc::Witness,
      "c40_d4",
      fn(m) {
        let inv = m.fact_string("invite_code")
        let pub_b = m.registered_bool("is_public")
        let tt = m.registered_string("title")
        (inv, pub_b, tt)
      },
    )
    let b_d = auth_d.export_birth(
      "b_d4",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_d, d_inv, @ontology.Expr::Param("invite_code")),
        @ontology.birth_set(auth_d, d_pub, @ontology.Expr::Param("is_public")),
        @ontology.birth_set(auth_d, d_title, @ontology.Expr::Param("title")),
      ]),
    )
    let plan_4a = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c40_4a",
        entities=[auth_d.build_spec()],
        policies=[
          @ontology.PolicySpec::new(
            name="pol_onlyby_inv",
            entity="c40_d4",
            mode=@ontology.PolicyMode::OnlyBy(col="invite_code"),
            shows_cols=["invite_code", "is_public", "title"],
            predicate=@ontology.PolicyExpr::AllowAll,
          ),
          @ontology.PolicySpec::new(
            name="pol_allow_pub",
            entity="c40_d4",
            mode=@ontology.PolicyMode::Allow,
            shows_cols=["invite_code", "is_public", "title"],
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::TargetCol(entity="c40_d4", col="is_public"),
                @ontology.Expr::LitBool(true),
              ),
            ),
          ),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "add_d4",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "invite_code",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "is_public",
                value_type: @ontology.ColumnValueType::Bool,
                required: true,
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
                b_d,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
        ],
        queries=[
          // 4A-1: Renamed required param `token` bound to `invite_code` in `q.filter`
          @ontology.QuerySpec::new(
            name="q_by_token_alias",
            entity="c40_d4",
            params=[
              {
                name: "token",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            projections=[@ontology.project_field(d_title)],
            filter=Some(
              @ontology.query_where(
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.Expr::TargetCol(entity="c40_d4", col="invite_code"),
                  @ontology.Expr::Param("token"),
                ),
              ),
            ),
          ),
          // 4A-2: Public query omitting `invite_code` (takes disjunctive `pol_allow_pub`)
          @ontology.QuerySpec::new(name="q_public_no_token", entity="c40_d4", projections=[
            @ontology.project_field(d_title),
          ]),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan_4a)
    let _ = eng.dispatch(
      "add_d4",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("d_priv")),
          ("invite_code", @driver.SqlValue::Text("INV-SECRET-1")),
          ("is_public", @driver.SqlValue::Bool(false)),
          ("title", @driver.SqlValue::Text("PrivateInviteDoc")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "add_d4",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("d_pub")),
          ("invite_code", @driver.SqlValue::Text("INV-PUB-2")),
          ("is_public", @driver.SqlValue::Bool(true)),
          ("title", @driver.SqlValue::Text("PublicDoc")),
        ]),
      ),
    )

    // 4A-1: Query with renamed param `token="INV-SECRET-1"` MUST succeed and return `d_priv`!
    let r_tok = eng.query(
      "q_by_token_alias",
      input=@engine.QueryInput::new(
        params=Map([("token", @driver.SqlValue::Text("INV-SECRET-1"))]),
      ),
    )
    assert_eq(r_tok.rows.length(), 1)
    assert_eq(
      s41_row_val(r_tok.rows[0], "title"),
      @driver.SqlValue::Text("PrivateInviteDoc"),
    )

    // 4A-2: Public query omitting `invite_code` MUST succeed (OnlyBy -> FALSE, Allow -> TRUE)
    let r_pub = eng.query("q_public_no_token", input=@engine.QueryInput::new())
    assert_eq(r_pub.rows.length(), 1)
    assert_eq(
      s41_row_val(r_pub.rows[0], "title"),
      @driver.SqlValue::Text("PublicDoc"),
    )

    // Also verify single-OnlyBy (no Allow) with alias param `"token"` compiles & executes!
    c40_reset_schema(pg)
    let plan_4a_only = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c40_4a_only",
        entities=[auth_d.build_spec()],
        policies=[
          @ontology.PolicySpec::new(
            name="pol_onlyby_inv",
            entity="c40_d4",
            mode=@ontology.PolicyMode::OnlyBy(col="invite_code"),
            shows_cols=["invite_code", "title"],
            predicate=@ontology.PolicyExpr::AllowAll,
          ),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "add_d4",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "invite_code",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "is_public",
                value_type: @ontology.ColumnValueType::Bool,
                required: true,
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
                b_d,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
        ],
        queries=[
          @ontology.QuerySpec::new(
            name="q_only_alias",
            entity="c40_d4",
            params=[
              {
                name: "token",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            projections=[@ontology.project_field(d_title)],
            filter=Some(
              @ontology.query_where(
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.Expr::TargetCol(entity="c40_d4", col="invite_code"),
                  @ontology.Expr::Param("token"),
                ),
              ),
            ),
          ),
        ],
      ),
    ])
    let eng_only = @engine.Engine::open(pg, plan_4a_only)
    let _ = eng_only.dispatch(
      "add_d4",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("d_only_1")),
          ("invite_code", @driver.SqlValue::Text("TOK-ONLY-9")),
          ("is_public", @driver.SqlValue::Bool(false)),
          ("title", @driver.SqlValue::Text("OnlyAliasDoc")),
        ]),
      ),
    )
    let r_only = eng_only.query(
      "q_only_alias",
      input=@engine.QueryInput::new(
        params=Map([("token", @driver.SqlValue::Text("TOK-ONLY-9"))]),
      ),
    )
    assert_eq(r_only.rows.length(), 1)
    assert_eq(
      s41_row_val(r_only.rows[0], "title"),
      @driver.SqlValue::Text("OnlyAliasDoc"),
    )

    // --- 4B-1: Multi-subject schema (`c40_u5`, `c40_org5`) + `IsLive(CallerId)` -> Fail-Closed! ---
    let (auth_u5, ent_u5, _) = @ontology.define_entity(
      C40User::Witness,
      "c40_u5",
      fn(m) {
        m.registered_personal_string(
          "email",
          subject_entity="c40_u5",
          subject_path=["id"],
          nullable=true,
        )
      },
    )
    let (auth_o5, _, _) = @ontology.define_entity(C40Org::Witness, "c40_org5", fn(
      m,
    ) {
      m.registered_personal_string(
        "org_email",
        subject_entity="c40_org5",
        subject_path=["id"],
        nullable=true,
      )
    })
    let (auth_d5, _, d5_uid) = @ontology.define_entity(
      C40Doc::Witness,
      "c40_doc5",
      fn(m) { m.fact_ref(ent_u5, "user_id") },
    )
    let _ = d5_uid
    let r_4b1 : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
      @plan.compile_modules([
        @ontology.SchemaModule::new(
          "m_c40_4b1",
          entities=[
            auth_u5.build_spec(),
            auth_o5.build_spec(),
            auth_d5.build_spec(),
          ],
          policies=[
            @ontology.PolicySpec::new(
              name="pol_ambig_live",
              entity="c40_doc5",
              predicate=@ontology.PolicyExpr::IsLive(
                subject_expr=@ontology.Expr::CallerId,
                is_caller_param_derived=false,
              ),
            ),
          ],
        ),
      ]),
    ) catch {
      err => Err(err)
    }
    match r_4b1 {
      Err(@plan.PlanError::CallerNamedSubjectLivenessForbidden(..)) => ()
      _ =>
        fail(
          "DEF-C40-04(4B-1): expected CallerNamedSubjectLivenessForbidden for IsLive(CallerId) with 2 subject entities",
        )
    }

    // --- 4B-2: `IsLive(TargetCol(entity="c40_doc5", col="user_id"))` attached to policy on `"c40_org5"` -> Fail-Closed! ---
    let r_4b2 : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
      @plan.compile_modules([
        @ontology.SchemaModule::new(
          "m_c40_4b2",
          entities=[
            auth_u5.build_spec(),
            auth_o5.build_spec(),
            auth_d5.build_spec(),
          ],
          policies=[
            @ontology.PolicySpec::new(
              name="pol_wrong_host",
              entity="c40_org5",
              predicate=@ontology.PolicyExpr::IsLive(
                subject_expr=@ontology.Expr::TargetCol(
                  entity="c40_doc5",
                  col="user_id",
                ),
                is_caller_param_derived=false,
              ),
            ),
          ],
        ),
      ]),
    ) catch {
      err => Err(err)
    }
    match r_4b2 {
      Err(@plan.PlanError::CallerNamedSubjectLivenessForbidden(..)) => ()
      _ =>
        fail(
          "DEF-C40-04(4B-2): expected CallerNamedSubjectLivenessForbidden when IsLive TargetCol entity != host_entity",
        )
    }

    // --- 4B-3: Zero subject entities + `IsLive(CallerId)` -> Fail-Closed! ---
    let r_4b3 : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
      @plan.compile_modules([
        @ontology.SchemaModule::new(
          "m_c40_4b3",
          entities=[auth_d.build_spec()],
          policies=[
            @ontology.PolicySpec::new(
              name="pol_zero_subj_live",
              entity="c40_d4",
              predicate=@ontology.PolicyExpr::IsLive(
                subject_expr=@ontology.Expr::CallerId,
                is_caller_param_derived=false,
              ),
            ),
          ],
        ),
      ]),
    ) catch {
      err => Err(err)
    }
    match r_4b3 {
      Err(@plan.PlanError::CallerNamedSubjectLivenessForbidden(..)) => ()
      _ =>
        fail(
          "DEF-C40-04(4B-3): expected CallerNamedSubjectLivenessForbidden for IsLive(CallerId) with 0 subject entities",
        )
    }
  })
}
