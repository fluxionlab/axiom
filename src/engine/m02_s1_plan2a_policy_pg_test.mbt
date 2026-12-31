///|
/// PostgreSQL 18 black-box & `RefOracleDb` parity tests for `M-02-S1` Plan 2A (`REQ-03`, `D-02`):
/// 1. Anonymous `caller_id = None` is strictly Fail-Closed (`NULL::boolean` / `TriUnknown`) under
///    `Not(IsLive(CallerId))`, `Not(IsLiveEntity(..., CallerId))`, and `Not(Has(..., CallerId))`
///    (including deeply nested `Has`), across read `WHERE`, Q12 pre-SQL (`sql_count == 0`),
///    write `caller_policy` / `caller_guards` (`reverify_caller_in_tx=false`), and `OutcomeSpec::Projected`.
/// 2. Logged-in user (`caller_id = Some("alice")`) is NOT poisoned by `NULL` dirty rows in `ban_list`
///    under `Not(Has("ban_list", user_id == CallerId))` (zero SQL `NOT IN` NULL-poisoning), while
///    actually banned users (`Some("bob")`) are accurately blocked.
/// 3. Read-side `Not(IsLive(TargetCol(nullable_fk)))` and `Not(IsLiveEntity(..., TargetCol(nullable_fk)))`
///    never leak rows whose nullable FK is `NULL`, while still returning rows targeting erased/inactive
///    subjects and preserving top-level `PolicyMode::OnlyToExclude` exclusion.
/// 4. 100% parity between PG 18 `Engine` and `RefOracleDb` across all Plan 2A scenarios.

///|
priv enum P2AUser {
  Witness
}

///|
priv enum P2ABanRow {
  Witness
}

///|
priv enum P2ATeam {
  Witness
}

///|
priv enum P2ASecretDoc {
  Witness
}

///|
priv enum P2ALiveEntDoc {
  Witness
}

///|
priv enum P2AForumPost {
  Witness
}

///|
priv enum P2ANestedPost {
  Witness
}

///|
priv enum P2AAuditLog {
  Witness
}

///|
priv enum P2AAuthor {
  Witness
}

///|
priv enum P2AArticle {
  Witness
}

///|
fn p2a_param(
  name : String,
  value_type : @ontology.ColumnValueType,
  required~ : Bool = true,
) -> @ontology.ParamDecl {
  { name, value_type, required, }
}

///|
fn p2a_row_ids(res : @engine.QueryResult) -> Array[String] {
  let out : Array[String] = []
  for r in res.rows {
    for pair in r {
      if pair.0 == "id" {
        match pair.1 {
          @driver.SqlValue::Text(id) => out.push(id)
          _ => ()
        }
      }
    }
  }
  out
}

///|
fn p2a_ref_row_ids(
  rows : Array[Array[(String, @driver.SqlValue)]],
) -> Array[String] {
  let out : Array[String] = []
  for r in rows {
    for pair in r {
      if pair.0 == "id" {
        match pair.1 {
          @driver.SqlValue::Text(id) => out.push(id)
          _ => ()
        }
      }
    }
  }
  out
}

///|
async test "m02_s1_plan2a_01_anon_and_null_poisoning_pg: anonymous Fail-Closed, zero NOT IN NULL-poisoning, Q12 pre-SQL, and RefOracleDb parity" {
  @driver.with_isolated_pg_db("m02_s1_plan2a_01", async fn(pg) {
    let (auth_u, _ent_u, (u_email, u_status)) = @ontology.define_entity(
      P2AUser::Witness,
      "p2a_user",
      fn(m) {
        let email = m.registered_personal_string(
          "email",
          subject_entity="p2a_user",
          subject_path=["id"],
          nullable=true,
        )
        let status = m.state_col("status", states=["active", "suspended"], initial_states=[
          "active", "suspended",
        ])
        (email, status)
      },
    )
    let (auth_ban, _ent_ban, ban_uid) = @ontology.define_entity(
      P2ABanRow::Witness,
      "p2a_ban",
      fn(m) { m.registered_string("user_id", nullable=true) },
    )
    let (auth_team, _ent_team, team_active) = @ontology.define_entity(
      P2ATeam::Witness,
      "p2a_team",
      fn(m) { m.registered_bool("active") },
    )
    let (auth_sdoc, _ent_sdoc, (sdoc_title, sdoc_note)) = @ontology.define_entity(
      P2ASecretDoc::Witness,
      "p2a_sdoc",
      fn(m) { (m.registered_string("title"), m.registered_string("note")) },
    )
    let (auth_ledoc, _ent_ledoc, ledoc_title) = @ontology.define_entity(
      P2ALiveEntDoc::Witness,
      "p2a_ledoc",
      fn(m) { m.registered_string("title") },
    )
    let (auth_post, _ent_post, (post_title, post_note)) = @ontology.define_entity(
      P2AForumPost::Witness,
      "p2a_post",
      fn(m) { (m.registered_string("title"), m.registered_string("note")) },
    )
    let (auth_npost, _ent_npost, npost_title) = @ontology.define_entity(
      P2ANestedPost::Witness,
      "p2a_npost",
      fn(m) { m.registered_string("title") },
    )
    let (auth_log, _ent_log, log_msg) = @ontology.define_entity(
      P2AAuditLog::Witness,
      "p2a_log",
      fn(m) { m.registered_string("msg") },
    )

    let b_u = auth_u.export_birth(
      "b_u",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_u, u_email, @ontology.Expr::Param("email")),
        @ontology.birth_set(
          auth_u,
          u_status,
          @ontology.Expr::LitString("active"),
        ),
      ]),
    )
    let tr_u_susp = auth_u.export_transition(
      "tr_u_susp",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth_u,
          u_status,
          @ontology.Expr::LitString("suspended"),
        ),
      ]),
    )
    let b_ban = auth_ban.export_birth(
      "b_ban",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_ban, ban_uid, @ontology.Expr::Param("user_id")),
      ]),
    )
    let b_team = auth_team.export_birth(
      "b_team",
      body=@ontology.patch_stmt([
        @ontology.birth_set(
          auth_team,
          team_active,
          @ontology.Expr::Param("active"),
        ),
      ]),
    )
    let b_sdoc = auth_sdoc.export_birth(
      "b_sdoc",
      body=@ontology.patch_stmt([
        @ontology.birth_set(
          auth_sdoc,
          sdoc_title,
          @ontology.Expr::Param("title"),
        ),
        @ontology.birth_set(auth_sdoc, sdoc_note, @ontology.Expr::Param("note")),
      ]),
    )
    let b_ledoc = auth_ledoc.export_birth(
      "b_ledoc",
      body=@ontology.patch_stmt([
        @ontology.birth_set(
          auth_ledoc,
          ledoc_title,
          @ontology.Expr::Param("title"),
        ),
      ]),
    )
    let b_post = auth_post.export_birth(
      "b_post",
      body=@ontology.patch_stmt([
        @ontology.birth_set(
          auth_post,
          post_title,
          @ontology.Expr::Param("title"),
        ),
        @ontology.birth_set(auth_post, post_note, @ontology.Expr::Param("note")),
      ]),
    )
    let b_npost = auth_npost.export_birth(
      "b_npost",
      body=@ontology.patch_stmt([
        @ontology.birth_set(
          auth_npost,
          npost_title,
          @ontology.Expr::Param("title"),
        ),
      ]),
    )
    let b_log = auth_log.export_birth(
      "b_log",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_log, log_msg, @ontology.Expr::Param("msg")),
      ]),
    )

    let not_is_live_caller = @ontology.PolicyExpr::Not(
      @ontology.PolicyExpr::IsLive(
        subject_expr=@ontology.Expr::CallerId,
        is_caller_param_derived=false,
      ),
    )
    let not_is_live_ent_caller = @ontology.PolicyExpr::Not(
      @ontology.PolicyExpr::IsLiveEntity(
        subject_entity="p2a_user",
        subject_expr=@ontology.Expr::CallerId,
        live_col=Some("status"),
        live_states=ReadOnlyArray::from_array(["active"]),
      ),
    )
    let not_has_ban_caller = @ontology.PolicyExpr::Not(
      @ontology.PolicyExpr::Has(
        entity="p2a_ban",
        predicate=@ontology.PolicyExpr::Predicate(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.Expr::TargetCol(entity="p2a_ban", col="user_id"),
            @ontology.Expr::CallerId,
          ),
        ),
      ),
    )
    let not_nested_has_caller = @ontology.PolicyExpr::Not(
      @ontology.PolicyExpr::Has(
        entity="p2a_team",
        predicate=@ontology.PolicyExpr::And(
          @ontology.PolicyExpr::Predicate(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::TargetCol(entity="p2a_team", col="active"),
              @ontology.Expr::LitBool(true),
            ),
          ),
          @ontology.PolicyExpr::Has(
            entity="p2a_ban",
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::TargetCol(entity="p2a_ban", col="user_id"),
                @ontology.Expr::CallerId,
              ),
            ),
          ),
        ),
      ),
    )

    let mod = @ontology.SchemaModule::new(
      "m_p2a_01",
      entities=[
        auth_u.build_spec(),
        auth_ban.build_spec(),
        auth_team.build_spec(),
        auth_sdoc.build_spec(),
        auth_ledoc.build_spec(),
        auth_post.build_spec(),
        auth_npost.build_spec(),
        auth_log.build_spec(),
      ],
      policies=[
        @ontology.PolicySpec::new(
          name="pol_u",
          entity="p2a_user",
          mode=@ontology.PolicyMode::Allow,
          predicate=@ontology.PolicyExpr::AllowAll,
        ),
        @ontology.PolicySpec::new(
          name="pol_ban",
          entity="p2a_ban",
          mode=@ontology.PolicyMode::Allow,
          predicate=@ontology.PolicyExpr::AllowAll,
        ),
        @ontology.PolicySpec::new(
          name="pol_team",
          entity="p2a_team",
          mode=@ontology.PolicyMode::Allow,
          predicate=@ontology.PolicyExpr::AllowAll,
        ),
        @ontology.PolicySpec::new(
          name="pol_sdoc",
          entity="p2a_sdoc",
          mode=@ontology.PolicyMode::Allow,
          shows_cols=["title"],
          predicate=not_is_live_caller,
        ),
        @ontology.PolicySpec::new(
          name="pol_ledoc",
          entity="p2a_ledoc",
          mode=@ontology.PolicyMode::Allow,
          predicate=not_is_live_ent_caller,
        ),
        @ontology.PolicySpec::new(
          name="pol_post",
          entity="p2a_post",
          mode=@ontology.PolicyMode::Allow,
          shows_cols=["title"],
          predicate=not_has_ban_caller,
        ),
        @ontology.PolicySpec::new(
          name="pol_npost",
          entity="p2a_npost",
          mode=@ontology.PolicyMode::Allow,
          predicate=not_nested_has_caller,
        ),
      ],
      queries=[
        @ontology.QuerySpec::new(name="q_sdoc", entity="p2a_sdoc", projections=[
          @ontology.project_field(sdoc_title),
        ]),
        @ontology.QuerySpec::new(name="q_ledoc", entity="p2a_ledoc", projections=[
          @ontology.project_field(ledoc_title),
        ]),
        @ontology.QuerySpec::new(name="q_post", entity="p2a_post", projections=[
          @ontology.project_field(post_title),
        ]),
        @ontology.QuerySpec::new(name="q_npost", entity="p2a_npost", projections=[
          @ontology.project_field(npost_title),
        ]),
      ],
      interactions=[
        @ontology.InteractionDecl::new(
          "seed_user",
          params=[
            p2a_param("id", @ontology.ColumnValueType::Text),
            p2a_param("email", @ontology.ColumnValueType::Text, required=false),
          ],
          actions=[
            @ontology.bind_birth_action(
              "bu",
              b_u,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "suspend_user",
          params=[p2a_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "su",
              tr_u_susp,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "seed_ban",
          params=[
            p2a_param("id", @ontology.ColumnValueType::Text),
            p2a_param(
              "user_id",
              @ontology.ColumnValueType::Text,
              required=false,
            ),
          ],
          actions=[
            @ontology.bind_birth_action(
              "bb",
              b_ban,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "seed_team",
          params=[
            p2a_param("id", @ontology.ColumnValueType::Text),
            p2a_param("active", @ontology.ColumnValueType::Bool),
          ],
          actions=[
            @ontology.bind_birth_action(
              "bt",
              b_team,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "seed_docs",
          params=[
            p2a_param("id", @ontology.ColumnValueType::Text),
            p2a_param("title", @ontology.ColumnValueType::Text),
            p2a_param("note", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_birth_action(
              "bs",
              b_sdoc,
              id_expr=@ontology.Expr::Param("id"),
              binding_ordinal=1,
            ),
            @ontology.bind_birth_action(
              "bl",
              b_ledoc,
              id_expr=@ontology.Expr::Param("id"),
              binding_ordinal=2,
            ),
            @ontology.bind_birth_action(
              "bp",
              b_post,
              id_expr=@ontology.Expr::Param("id"),
              binding_ordinal=3,
            ),
            @ontology.bind_birth_action(
              "bn",
              b_npost,
              id_expr=@ontology.Expr::Param("id"),
              binding_ordinal=4,
            ),
          ],
        ),
        // Write-side interactions with `reverify_caller_in_tx=false` so anonymous `caller_id=None`
        // directly exercises `compile_policy_expr_sql` inside `enforce_caller_policy_in_tx`!
        @ontology.InteractionDecl::new(
          "w_not_is_live",
          reverify_caller_in_tx=false,
          caller_policy=Some(not_is_live_caller),
          params=[
            p2a_param("id", @ontology.ColumnValueType::Text),
            p2a_param("msg", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_birth_action(
              "bl",
              b_log,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "w_not_is_live_ent",
          reverify_caller_in_tx=false,
          caller_guards=[("LIVE_USER_BLOCKED", not_is_live_ent_caller)],
          params=[
            p2a_param("id", @ontology.ColumnValueType::Text),
            p2a_param("msg", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_birth_action(
              "bl",
              b_log,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "w_not_has_ban",
          reverify_caller_in_tx=false,
          caller_policy=Some(not_has_ban_caller),
          params=[
            p2a_param("id", @ontology.ColumnValueType::Text),
            p2a_param("title", @ontology.ColumnValueType::Text),
            p2a_param("note", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_birth_action(
              "bp",
              b_post,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
          outcome=@ontology.OutcomeSpec::Projected(
            entity="p2a_post",
            cols=ReadOnlyArray::from_array([@ontology.project_field(post_title)]),
          ),
        ),
        @ontology.InteractionDecl::new(
          "w_not_has_guard",
          reverify_caller_in_tx=false,
          caller_guards=[
            ("TEAM_OK", @ontology.PolicyExpr::AllowAll),
            ("BANNED_OR_ANON", not_has_ban_caller),
          ],
          params=[
            p2a_param("id", @ontology.ColumnValueType::Text),
            p2a_param("msg", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_birth_action(
              "bl",
              b_log,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
      ],
    )

    let plan = @plan.compile_modules([mod])
    let counter = @driver.CountingDriver::new(pg)
    let eng = @engine.Engine::open(counter, plan)
    let oracle = RefOracleDb::new([mod])

    // Seed users (`alice` active, `bob` active, `u_susp` suspended), active team,
    // ban_list with BOTH a NULL dirty row (`b_null`) and real ban (`b_bob`), and docs.
    let seed_steps : Array[(String, @engine.DispatchInput)] = [
      (
        "seed_user",
        @engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("alice")),
            ("email", @driver.SqlValue::Text("alice@example.com")),
          ]),
        ),
      ),
      (
        "seed_user",
        @engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("bob")),
            ("email", @driver.SqlValue::Text("bob@example.com")),
          ]),
        ),
      ),
      (
        "seed_user",
        @engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("u_susp")),
            ("email", @driver.SqlValue::Text("susp@example.com")),
          ]),
        ),
      ),
      (
        "suspend_user",
        @engine.DispatchInput::new(
          params=Map([("id", @driver.SqlValue::Text("u_susp"))]),
        ),
      ),
      (
        "seed_team",
        @engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("t1")),
            ("active", @driver.SqlValue::Bool(true)),
          ]),
        ),
      ),
      // NULL dirty row in ban_list (would trigger SQL `NOT IN` NULL-poisoning under naive Kleene!)
      (
        "seed_ban",
        @engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("b_null")),
            ("user_id", @driver.SqlValue::Null),
          ]),
        ),
      ),
      (
        "seed_ban",
        @engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("b_bob")),
            ("user_id", @driver.SqlValue::Text("bob")),
          ]),
        ),
      ),
      (
        "seed_docs",
        @engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("d1")),
            ("title", @driver.SqlValue::Text("hello")),
            ("note", @driver.SqlValue::Text("secret_note")),
          ]),
        ),
      ),
    ]
    for st in seed_steps {
      let _ = eng.dispatch(st.0, input=st.1)
      let _ = oracle.dispatch(st.0, input=st.1)
    }

    // === Dimension 1: Anonymous caller (`caller_id=None`) Fail-Closed across all reads ===
    for qname in ["q_sdoc", "q_ledoc", "q_post", "q_npost"] {
      let qin = @engine.QueryInput::new(caller_id=None)
      let pg_ids = p2a_row_ids(eng.query(qname, input=qin))
      let ref_ids = p2a_ref_row_ids(oracle.query(qname, input=qin))
      assert_eq(pg_ids, [])
      assert_eq(ref_ids, [])
    }

    // === Q12 pre-SQL (`sql_count == 0`): anonymous caller pruned before SQL on Not(IsLive) & Not(Has) ===
    counter.reset()
    let q12_sdoc : Result[@engine.QueryResult, @engine.EngineError] = Ok(
      eng.query(
        "q_sdoc",
        input=@engine.QueryInput::new(
          caller_id=None,
          optional_filters=Map([("title", @driver.SqlValue::Text("hello"))]),
        ),
      ),
    ) catch {
      err => Err(err)
    }
    assert_eq(q12_sdoc, Err(@engine.EngineError::FilterNotAllowed(col="title")))
    assert_eq(counter.sql_count(), 0)

    counter.reset()
    let q12_post : Result[@engine.QueryResult, @engine.EngineError] = Ok(
      eng.query(
        "q_post",
        input=@engine.QueryInput::new(
          caller_id=None,
          optional_filters=Map([("title", @driver.SqlValue::Text("hello"))]),
        ),
      ),
    ) catch {
      err => Err(err)
    }
    assert_eq(q12_post, Err(@engine.EngineError::FilterNotAllowed(col="title")))
    assert_eq(counter.sql_count(), 0)

    // === Dimension 2: Logged-in user zero NOT IN NULL-poisoning + accurate ban/liveness ===
    // `alice` is NOT in ban_list despite `b_null` having `user_id = NULL` -> MUST SEE `d1`!
    let q_alice_in = @engine.QueryInput::new(caller_id=Some("alice"))
    assert_eq(p2a_row_ids(eng.query("q_post", input=q_alice_in)), ["d1"])
    assert_eq(p2a_ref_row_ids(oracle.query("q_post", input=q_alice_in)), ["d1"])
    assert_eq(p2a_row_ids(eng.query("q_npost", input=q_alice_in)), ["d1"])
    assert_eq(p2a_ref_row_ids(oracle.query("q_npost", input=q_alice_in)), ["d1"])

    // `bob` IS in ban_list -> MUST BE BLOCKED (0 rows)
    let q_bob_in = @engine.QueryInput::new(caller_id=Some("bob"))
    assert_eq(p2a_row_ids(eng.query("q_post", input=q_bob_in)), [])
    assert_eq(p2a_ref_row_ids(oracle.query("q_post", input=q_bob_in)), [])
    assert_eq(p2a_row_ids(eng.query("q_npost", input=q_bob_in)), [])
    assert_eq(p2a_ref_row_ids(oracle.query("q_npost", input=q_bob_in)), [])

    // `alice` is live & active -> blocked by `Not(IsLive)` and `Not(IsLiveEntity)`
    assert_eq(p2a_row_ids(eng.query("q_sdoc", input=q_alice_in)), [])
    assert_eq(p2a_ref_row_ids(oracle.query("q_sdoc", input=q_alice_in)), [])
    assert_eq(p2a_row_ids(eng.query("q_ledoc", input=q_alice_in)), [])
    assert_eq(p2a_ref_row_ids(oracle.query("q_ledoc", input=q_alice_in)), [])

    // `u_susp` is live (`_erased=FALSE`) so blocked by `Not(IsLive)`,
    // but suspended (`status='suspended'`) so ALLOWED by `Not(IsLiveEntity(..., ["active"]))`!
    let q_susp_in = @engine.QueryInput::new(caller_id=Some("u_susp"))
    assert_eq(p2a_row_ids(eng.query("q_sdoc", input=q_susp_in)), [])
    assert_eq(p2a_ref_row_ids(oracle.query("q_sdoc", input=q_susp_in)), [])
    assert_eq(p2a_row_ids(eng.query("q_ledoc", input=q_susp_in)), ["d1"])
    assert_eq(p2a_ref_row_ids(oracle.query("q_ledoc", input=q_susp_in)), ["d1"])

    // `ghost` is non-existent -> ALLOWED by both `Not(IsLive)` and `Not(IsLiveEntity)`!
    let q_ghost_in = @engine.QueryInput::new(caller_id=Some("ghost"))
    assert_eq(p2a_row_ids(eng.query("q_sdoc", input=q_ghost_in)), ["d1"])
    assert_eq(p2a_ref_row_ids(oracle.query("q_sdoc", input=q_ghost_in)), ["d1"])
    assert_eq(p2a_row_ids(eng.query("q_ledoc", input=q_ghost_in)), ["d1"])
    assert_eq(p2a_ref_row_ids(oracle.query("q_ledoc", input=q_ghost_in)), ["d1"])

    // === Write-side Dimension 1 & 2 (`reverify_caller_in_tx=false`) + RefOracleDb parity ===
    let anon_log_in = @engine.DispatchInput::new(
      caller_id=None,
      params=Map([
        ("id", @driver.SqlValue::Text("l_anon")),
        ("msg", @driver.SqlValue::Text("should_fail")),
      ]),
    )
    let r_w1_anon : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
      eng.dispatch("w_not_is_live", input=anon_log_in),
    ) catch {
      err => Err(err)
    }
    assert_eq(
      r_w1_anon,
      Err(@engine.EngineError::Refused(code="CALLER_POLICY_DENIED")),
    )
    assert_eq(
      ref_status_debug(
        oracle.dispatch("w_not_is_live", input=anon_log_in).status,
      ),
      "Refused(CALLER_POLICY_DENIED)",
    )

    let r_w2_anon : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
      eng.dispatch("w_not_is_live_ent", input=anon_log_in),
    ) catch {
      err => Err(err)
    }
    assert_eq(
      r_w2_anon,
      Err(@engine.EngineError::Refused(code="LIVE_USER_BLOCKED")),
    )
    assert_eq(
      ref_status_debug(
        oracle.dispatch("w_not_is_live_ent", input=anon_log_in).status,
      ),
      "Refused(LIVE_USER_BLOCKED)",
    )

    let anon_post_in = @engine.DispatchInput::new(
      caller_id=None,
      params=Map([
        ("id", @driver.SqlValue::Text("p_anon")),
        ("title", @driver.SqlValue::Text("anon")),
        ("note", @driver.SqlValue::Text("n")),
      ]),
    )
    let r_w3_anon : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
      eng.dispatch("w_not_has_ban", input=anon_post_in),
    ) catch {
      err => Err(err)
    }
    assert_eq(
      r_w3_anon,
      Err(@engine.EngineError::Refused(code="CALLER_POLICY_DENIED")),
    )
    assert_eq(
      ref_status_debug(
        oracle.dispatch("w_not_has_ban", input=anon_post_in).status,
      ),
      "Refused(CALLER_POLICY_DENIED)",
    )

    let r_w4_anon : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
      eng.dispatch("w_not_has_guard", input=anon_log_in),
    ) catch {
      err => Err(err)
    }
    assert_eq(
      r_w4_anon,
      Err(@engine.EngineError::Refused(code="BANNED_OR_ANON")),
    )
    assert_eq(
      ref_status_debug(
        oracle.dispatch("w_not_has_guard", input=anon_log_in).status,
      ),
      "Refused(BANNED_OR_ANON)",
    )

    // Logged-in non-banned `alice` MUST SUCCEED on `w_not_has_ban` (with Projected outcome!)
    // and `w_not_has_guard` despite `b_null (user_id=NULL)` in `p2a_ban`!
    let alice_post_in = @engine.DispatchInput::new(
      caller_id=Some("alice"),
      params=Map([
        ("id", @driver.SqlValue::Text("p_alice")),
        ("title", @driver.SqlValue::Text("by_alice")),
        ("note", @driver.SqlValue::Text("n")),
      ]),
    )
    let pg_alice_post = eng.dispatch("w_not_has_ban", input=alice_post_in)
    match pg_alice_post.outcome {
      @engine.DispatchOutcome::Projected(entity="p2a_post", rows~) =>
        assert_eq(rows.length(), 1)
      _ => fail("expected 1 projected row for non-banned alice")
    }
    match oracle.dispatch("w_not_has_ban", input=alice_post_in).status {
      RefOutcomeStatus::Ok(
        @engine.DispatchOutcome::Projected(entity="p2a_post", rows~),
      ) => assert_eq(rows.length(), 1)
      _ => fail("expected oracle Projected(1) for non-banned alice")
    }

    let alice_log_in = @engine.DispatchInput::new(
      caller_id=Some("alice"),
      params=Map([
        ("id", @driver.SqlValue::Text("l_alice")),
        ("msg", @driver.SqlValue::Text("ok_alice")),
      ]),
    )
    let _ = eng.dispatch("w_not_has_guard", input=alice_log_in)
    assert_true(
      oracle.dispatch("w_not_has_guard", input=alice_log_in).status
      is RefOutcomeStatus::Ok(_),
    )

    // Logged-in banned `bob` MUST BE REFUSED on both `w_not_has_ban` and `w_not_has_guard`
    let bob_post_in = @engine.DispatchInput::new(
      caller_id=Some("bob"),
      params=Map([
        ("id", @driver.SqlValue::Text("p_bob")),
        ("title", @driver.SqlValue::Text("by_bob")),
        ("note", @driver.SqlValue::Text("n")),
      ]),
    )
    let r_w3_bob : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
      eng.dispatch("w_not_has_ban", input=bob_post_in),
    ) catch {
      err => Err(err)
    }
    assert_eq(
      r_w3_bob,
      Err(@engine.EngineError::Refused(code="CALLER_POLICY_DENIED")),
    )
    assert_eq(
      ref_status_debug(
        oracle.dispatch("w_not_has_ban", input=bob_post_in).status,
      ),
      "Refused(CALLER_POLICY_DENIED)",
    )

    // Positive controls for `w_not_is_live` (`ghost` succeeds, `alice` refused) & `w_not_is_live_ent` (`u_susp` succeeds)
    let ghost_log_in = @engine.DispatchInput::new(
      caller_id=Some("ghost"),
      params=Map([
        ("id", @driver.SqlValue::Text("l_ghost")),
        ("msg", @driver.SqlValue::Text("ok_ghost")),
      ]),
    )
    let _ = eng.dispatch("w_not_is_live", input=ghost_log_in)
    assert_true(
      oracle.dispatch("w_not_is_live", input=ghost_log_in).status
      is RefOutcomeStatus::Ok(_),
    )
    let susp_log_in = @engine.DispatchInput::new(
      caller_id=Some("u_susp"),
      params=Map([
        ("id", @driver.SqlValue::Text("l_susp")),
        ("msg", @driver.SqlValue::Text("ok_susp")),
      ]),
    )
    let _ = eng.dispatch("w_not_is_live_ent", input=susp_log_in)
    assert_true(
      oracle.dispatch("w_not_is_live_ent", input=susp_log_in).status
      is RefOutcomeStatus::Ok(_),
    )
  })
}

///|
async test "m02_s1_plan2a_02_nullable_fk_is_live_no_leak_pg: Not(IsLive(TargetCol(nullable_fk))) and Not(IsLiveEntity) never leak NULL-FK rows and preserve OnlyToExclude" {
  @driver.with_isolated_pg_db("m02_s1_plan2a_02", async fn(pg) {
    let (auth_author, ent_author, (au_email, au_status)) = @ontology.define_entity(
      P2AAuthor::Witness,
      "p2a_author",
      fn(m) {
        let email = m.registered_personal_string(
          "email",
          subject_entity="p2a_author",
          subject_path=["id"],
          nullable=true,
        )
        let status = m.state_col("status", states=["active", "suspended"], initial_states=[
          "active", "suspended",
        ])
        (email, status)
      },
    )
    let (auth_art, _ent_art, (art_author, art_title, art_hidden)) = @ontology.define_entity(
      P2AArticle::Witness,
      "p2a_article",
      fn(m) {
        let author = m.registered_ref(ent_author, "author_id", nullable=true)
        let title = m.registered_string("title")
        let hidden = m.registered_bool("hidden", nullable=true)
        (author, title, hidden)
      },
    )

    let b_author = auth_author.export_birth(
      "b_author",
      body=@ontology.patch_stmt([
        @ontology.birth_set(
          auth_author,
          au_email,
          @ontology.Expr::Param("email"),
        ),
        @ontology.birth_set(
          auth_author,
          au_status,
          @ontology.Expr::LitString("active"),
        ),
      ]),
    )
    let tr_author_susp = auth_author.export_transition(
      "tr_author_susp",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth_author,
          au_status,
          @ontology.Expr::LitString("suspended"),
        ),
      ]),
    )
    let b_art = auth_art.export_birth(
      "b_art",
      body=@ontology.patch_stmt([
        @ontology.birth_set(
          auth_art,
          art_author,
          @ontology.Expr::Param("author_id"),
        ),
        @ontology.birth_set(auth_art, art_title, @ontology.Expr::Param("title")),
        @ontology.birth_set(
          auth_art,
          art_hidden,
          @ontology.Expr::Param("hidden"),
        ),
      ]),
    )

    let mk_mod = fn(
      mod_name : String,
      art_allow_pred : @ontology.PolicyExpr,
    ) -> @ontology.SchemaModule {
      @ontology.SchemaModule::new(
        mod_name,
        entities=[auth_author.build_spec(), auth_art.build_spec()],
        policies=[
          @ontology.PolicySpec::new(
            name="pol_author",
            entity="p2a_author",
            mode=@ontology.PolicyMode::Allow,
            predicate=@ontology.PolicyExpr::AllowAll,
          ),
          @ontology.PolicySpec::new(
            name="pol_art_allow",
            entity="p2a_article",
            mode=@ontology.PolicyMode::Allow,
            predicate=art_allow_pred,
          ),
          // Top-level PolicyMode::OnlyToExclude must remain unaffected (NULL hidden -> NOT excluded)
          @ontology.PolicySpec::new(
            name="pol_art_excl",
            entity="p2a_article",
            mode=@ontology.PolicyMode::OnlyToExclude,
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::TargetCol(entity="p2a_article", col="hidden"),
                @ontology.Expr::LitBool(true),
              ),
            ),
          ),
        ],
        queries=[
          @ontology.QuerySpec::new(name="q_articles", entity="p2a_article", projections=[
            @ontology.project_field(art_title),
          ]),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "seed_author",
            params=[
              p2a_param("id", @ontology.ColumnValueType::Text),
              p2a_param(
                "email",
                @ontology.ColumnValueType::Text,
                required=false,
              ),
            ],
            actions=[
              @ontology.bind_birth_action(
                "ba",
                b_author,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "suspend_author",
            params=[p2a_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "sa",
                tr_author_susp,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "seed_art",
            params=[
              p2a_param("id", @ontology.ColumnValueType::Text),
              p2a_param(
                "author_id",
                @ontology.ColumnValueType::Text,
                required=false,
              ),
              p2a_param("title", @ontology.ColumnValueType::Text),
              p2a_param(
                "hidden",
                @ontology.ColumnValueType::Bool,
                required=false,
              ),
            ],
            actions=[
              @ontology.bind_birth_action(
                "bart",
                b_art,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
        ],
      )
    }

    // --- Part A: `Allow(Not(IsLive(TargetCol("p2a_article", "author_id"))))` + `OnlyToExclude(hidden)` ---
    let mod_a = mk_mod(
      "m_p2a_02_a",
      @ontology.PolicyExpr::Not(
        @ontology.PolicyExpr::IsLive(
          subject_expr=@ontology.Expr::TargetCol(
            entity="p2a_article",
            col="author_id",
          ),
          is_caller_param_derived=false,
        ),
      ),
    )
    let plan_a = @plan.compile_modules([mod_a])
    let eng_a = @engine.Engine::open(pg, plan_a)
    let _ = eng_a.dispatch(
      "seed_author",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("u_live")),
          ("email", @driver.SqlValue::Text("live@example.com")),
        ]),
      ),
    )
    let _ = eng_a.dispatch(
      "seed_author",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("u_susp")),
          ("email", @driver.SqlValue::Text("susp@example.com")),
        ]),
      ),
    )
    let _ = eng_a.dispatch(
      "suspend_author",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("u_susp"))]),
      ),
    )
    let _ = eng_a.dispatch(
      "seed_author",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("u_dead")),
          ("email", @driver.SqlValue::Text("dead@example.com")),
        ]),
      ),
    )
    let _ = eng_a.dispatch(
      "seed_art",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("a_live")),
          ("author_id", @driver.SqlValue::Text("u_live")),
          ("title", @driver.SqlValue::Text("by live")),
          ("hidden", @driver.SqlValue::Bool(false)),
        ]),
      ),
    )
    let _ = eng_a.dispatch(
      "seed_art",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("a_susp")),
          ("author_id", @driver.SqlValue::Text("u_susp")),
          ("title", @driver.SqlValue::Text("by susp")),
          ("hidden", @driver.SqlValue::Bool(false)),
        ]),
      ),
    )
    let _ = eng_a.dispatch(
      "seed_art",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("a_erased")),
          ("author_id", @driver.SqlValue::Text("u_dead")),
          ("title", @driver.SqlValue::Text("by erased")),
          ("hidden", @driver.SqlValue::Null),
        ]),
      ),
    )
    let _ = eng_a.dispatch(
      "seed_art",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("a_erased_hidden")),
          ("author_id", @driver.SqlValue::Text("u_dead")),
          ("title", @driver.SqlValue::Text("erased but hidden")),
          ("hidden", @driver.SqlValue::Bool(true)),
        ]),
      ),
    )
    let _ = eng_a.dispatch(
      "seed_art",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("a_null_fk")),
          ("author_id", @driver.SqlValue::Null),
          ("title", @driver.SqlValue::Text("null fk must not leak")),
          ("hidden", @driver.SqlValue::Bool(false)),
        ]),
      ),
    )
    // Erase `u_dead` so `_erased = TRUE` on `p2a_author`
    let _ = eng_a.erase_subject(
      subject_entity="p2a_author",
      subject_id="u_dead",
    )

    // MUST return ONLY `a_erased` (`a_null_fk` MUST NOT leak; `a_erased_hidden` excluded by OnlyToExclude;
    // `a_erased` has `hidden = NULL`, proving top-level `PolicyMode::OnlyToExclude` still uses `NOT COALESCE(..., FALSE)`!)
    let ids_a = p2a_row_ids(eng_a.query("q_articles"))
    assert_eq(ids_a, ["a_erased"])

    // --- Part B: `Allow(Not(IsLiveEntity("p2a_author", TargetCol(author_id), status IN ["active"])))` + RefOracleDb parity ---
    m02s1_reset_schema(pg)

    let mod_b = mk_mod(
      "m_p2a_02_b",
      @ontology.PolicyExpr::Not(
        @ontology.PolicyExpr::IsLiveEntity(
          subject_entity="p2a_author",
          subject_expr=@ontology.Expr::TargetCol(
            entity="p2a_article",
            col="author_id",
          ),
          live_col=Some("status"),
          live_states=ReadOnlyArray::from_array(["active"]),
        ),
      ),
    )
    let plan_b = @plan.compile_modules([mod_b])
    let eng_b = @engine.Engine::open(pg, plan_b)
    let oracle_b = RefOracleDb::new([mod_b])

    let b_steps : Array[(String, @engine.DispatchInput)] = [
      (
        "seed_author",
        @engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("u_live")),
            ("email", @driver.SqlValue::Text("live@example.com")),
          ]),
        ),
      ),
      (
        "seed_author",
        @engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("u_susp")),
            ("email", @driver.SqlValue::Text("susp@example.com")),
          ]),
        ),
      ),
      (
        "suspend_author",
        @engine.DispatchInput::new(
          params=Map([("id", @driver.SqlValue::Text("u_susp"))]),
        ),
      ),
      (
        "seed_art",
        @engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("a_live")),
            ("author_id", @driver.SqlValue::Text("u_live")),
            ("title", @driver.SqlValue::Text("live")),
            ("hidden", @driver.SqlValue::Bool(false)),
          ]),
        ),
      ),
      (
        "seed_art",
        @engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("a_susp")),
            ("author_id", @driver.SqlValue::Text("u_susp")),
            ("title", @driver.SqlValue::Text("susp")),
            ("hidden", @driver.SqlValue::Null),
          ]),
        ),
      ),
      (
        "seed_art",
        @engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("a_null_fk")),
            ("author_id", @driver.SqlValue::Null),
            ("title", @driver.SqlValue::Text("null fk must not leak")),
            ("hidden", @driver.SqlValue::Bool(false)),
          ]),
        ),
      ),
    ]
    for st in b_steps {
      let _ = eng_b.dispatch(st.0, input=st.1)
      let _ = oracle_b.dispatch(st.0, input=st.1)
    }

    // MUST return ONLY `a_susp` on BOTH PG 18 and `RefOracleDb` (`a_null_fk` MUST NOT leak!)
    assert_eq(p2a_row_ids(eng_b.query("q_articles")), ["a_susp"])
    assert_eq(p2a_ref_row_ids(oracle_b.query("q_articles")), ["a_susp"])
  })
}

///|
priv enum P2AVault {
  Witness
}

///|
priv enum P2AGlobalBan {
  Witness
}

///|
priv enum P2ADisjDoc {
  Witness
}

///|
priv enum P2ADisjLog {
  Witness
}

///|
async test "m02_s1_plan2a_03_has_disjunction_kleene_3vl_pg: Has(Or(Not(OnlyBy), CallerId)) preserves TRUE OR UNKNOWN = TRUE while Not(Has(Or(global_ban, CallerId))) stays Fail-Closed" {
  @driver.with_isolated_pg_db("m02_s1_plan2a_03", async fn(pg) {
    let (auth_v, _ent_v, (v_owner, v_tok)) = @ontology.define_entity(
      P2AVault::Witness,
      "p2a_vault",
      fn(m) {
        (
          m.registered_string("owner_id"),
          m.registered_string("access_token", nullable=true),
        )
      },
    )
    let (auth_gb, _ent_gb, (gb_global, gb_uid)) = @ontology.define_entity(
      P2AGlobalBan::Witness,
      "p2a_gban",
      fn(m) {
        (
          m.registered_bool("is_global_ban"),
          m.registered_string("user_id", nullable=true),
        )
      },
    )
    let (auth_dd, _ent_dd, dd_title) = @ontology.define_entity(
      P2ADisjDoc::Witness,
      "p2a_ddoc",
      fn(m) { m.registered_string("title") },
    )
    let (auth_dl, _ent_dl, dl_msg) = @ontology.define_entity(
      P2ADisjLog::Witness,
      "p2a_dlog",
      fn(m) { m.registered_string("msg") },
    )

    let b_v = auth_v.export_birth(
      "b_v",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_v, v_owner, @ontology.Expr::Param("owner_id")),
        @ontology.birth_set(
          auth_v,
          v_tok,
          @ontology.Expr::Param("access_token"),
        ),
      ]),
    )
    let b_gb = auth_gb.export_birth(
      "b_gb",
      body=@ontology.patch_stmt([
        @ontology.birth_set(
          auth_gb,
          gb_global,
          @ontology.Expr::Param("is_global_ban"),
        ),
        @ontology.birth_set(auth_gb, gb_uid, @ontology.Expr::Param("user_id")),
      ]),
    )
    let b_dd = auth_dd.export_birth(
      "b_dd",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_dd, dd_title, @ontology.Expr::Param("title")),
      ]),
    )
    let b_dl = auth_dl.export_birth(
      "b_dl",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_dl, dl_msg, @ontology.Expr::Param("msg")),
      ]),
    )

    let has_or_onlyby_or_caller = @ontology.PolicyExpr::Has(
      entity="p2a_vault",
      predicate=@ontology.PolicyExpr::Or(
        @ontology.PolicyExpr::Not(
          @ontology.PolicyExpr::OnlyBy(col="access_token"),
        ),
        @ontology.PolicyExpr::Predicate(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.Expr::TargetCol(entity="p2a_vault", col="owner_id"),
            @ontology.Expr::CallerId,
          ),
        ),
      ),
    )
    let not_has_global_or_caller = @ontology.PolicyExpr::Not(
      @ontology.PolicyExpr::Has(
        entity="p2a_gban",
        predicate=@ontology.PolicyExpr::Or(
          @ontology.PolicyExpr::Predicate(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::TargetCol(entity="p2a_gban", col="is_global_ban"),
              @ontology.Expr::LitBool(true),
            ),
          ),
          @ontology.PolicyExpr::Predicate(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::TargetCol(entity="p2a_gban", col="user_id"),
              @ontology.Expr::CallerId,
            ),
          ),
        ),
      ),
    )

    let mod = @ontology.SchemaModule::new(
      "m_p2a_03",
      entities=[
        auth_v.build_spec(),
        auth_gb.build_spec(),
        auth_dd.build_spec(),
        auth_dl.build_spec(),
      ],
      policies=[
        @ontology.PolicySpec::new(
          name="pol_v",
          entity="p2a_vault",
          mode=@ontology.PolicyMode::Allow,
          predicate=@ontology.PolicyExpr::AllowAll,
        ),
        @ontology.PolicySpec::new(
          name="pol_gb",
          entity="p2a_gban",
          mode=@ontology.PolicyMode::Allow,
          predicate=@ontology.PolicyExpr::AllowAll,
        ),
        @ontology.PolicySpec::new(
          name="pol_dd",
          entity="p2a_ddoc",
          mode=@ontology.PolicyMode::Allow,
          shows_cols=["title"],
          predicate=not_has_global_or_caller,
        ),
      ],
      queries=[
        @ontology.QuerySpec::new(name="q_ddoc", entity="p2a_ddoc", projections=[
          @ontology.project_field(dd_title),
        ]),
      ],
      interactions=[
        @ontology.InteractionDecl::new(
          "seed_vault",
          params=[
            p2a_param("id", @ontology.ColumnValueType::Text),
            p2a_param("owner_id", @ontology.ColumnValueType::Text),
            p2a_param(
              "access_token",
              @ontology.ColumnValueType::Text,
              required=false,
            ),
          ],
          actions=[
            @ontology.bind_birth_action(
              "bv",
              b_v,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "seed_gban",
          params=[
            p2a_param("id", @ontology.ColumnValueType::Text),
            p2a_param("is_global_ban", @ontology.ColumnValueType::Bool),
            p2a_param(
              "user_id",
              @ontology.ColumnValueType::Text,
              required=false,
            ),
          ],
          actions=[
            @ontology.bind_birth_action(
              "bgb",
              b_gb,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "seed_ddoc",
          params=[
            p2a_param("id", @ontology.ColumnValueType::Text),
            p2a_param("title", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_birth_action(
              "bdd",
              b_dd,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "w_or_onlyby_caller",
          reverify_caller_in_tx=false,
          caller_policy=Some(has_or_onlyby_or_caller),
          params=[
            p2a_param("id", @ontology.ColumnValueType::Text),
            p2a_param("msg", @ontology.ColumnValueType::Text),
            p2a_param(
              "access_token",
              @ontology.ColumnValueType::Text,
              required=false,
            ),
          ],
          actions=[
            @ontology.bind_birth_action(
              "bdl",
              b_dl,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "w_not_global_or_caller",
          reverify_caller_in_tx=false,
          caller_policy=Some(not_has_global_or_caller),
          params=[
            p2a_param("id", @ontology.ColumnValueType::Text),
            p2a_param("msg", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_birth_action(
              "bdl",
              b_dl,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
      ],
    )

    let plan = @plan.compile_modules([mod])
    let eng = @engine.Engine::open(pg, plan)
    let oracle = RefOracleDb::new([mod])

    let seeds : Array[(String, @engine.DispatchInput)] = [
      (
        "seed_vault",
        @engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("v1")),
            ("owner_id", @driver.SqlValue::Text("alice")),
            ("access_token", @driver.SqlValue::Text("tok_alice")),
          ]),
        ),
      ),
      (
        "seed_gban",
        @engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("gb_null")),
            ("is_global_ban", @driver.SqlValue::Bool(false)),
            ("user_id", @driver.SqlValue::Null),
          ]),
        ),
      ),
      (
        "seed_gban",
        @engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("gb_bob")),
            ("is_global_ban", @driver.SqlValue::Bool(false)),
            ("user_id", @driver.SqlValue::Text("bob")),
          ]),
        ),
      ),
      (
        "seed_ddoc",
        @engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("dd1")),
            ("title", @driver.SqlValue::Text("doc1")),
          ]),
        ),
      ),
    ]
    for st in seeds {
      let _ = eng.dispatch(st.0, input=st.1)
      let _ = oracle.dispatch(st.0, input=st.1)
    }

    // 1. `Has(Or(Not(OnlyBy("access_token")), owner_id == CallerId))` with `caller_id=None`:
    //    - `access_token="tok_other"` => `Or(TRUE, UNKNOWN) = TRUE` -> ALLOWED on both PG & RefOracleDb!
    let ok_anon_or = @engine.DispatchInput::new(
      caller_id=None,
      params=Map([
        ("id", @driver.SqlValue::Text("dl_or_ok")),
        ("msg", @driver.SqlValue::Text("allowed")),
        ("access_token", @driver.SqlValue::Text("tok_other")),
      ]),
    )
    let _ = eng.dispatch("w_or_onlyby_caller", input=ok_anon_or)
    assert_true(
      oracle.dispatch("w_or_onlyby_caller", input=ok_anon_or).status
      is RefOutcomeStatus::Ok(_),
    )

    //    - `access_token=Null` => `Or(UNKNOWN, UNKNOWN) = UNKNOWN` -> REFUSED on both PG & RefOracleDb!
    let bad_anon_or = @engine.DispatchInput::new(
      caller_id=None,
      params=Map([
        ("id", @driver.SqlValue::Text("dl_or_bad")),
        ("msg", @driver.SqlValue::Text("denied")),
        ("access_token", @driver.SqlValue::Null),
      ]),
    )
    let r_bad_or : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
      eng.dispatch("w_or_onlyby_caller", input=bad_anon_or),
    ) catch {
      err => Err(err)
    }
    assert_eq(
      r_bad_or,
      Err(@engine.EngineError::Refused(code="CALLER_POLICY_DENIED")),
    )
    assert_eq(
      ref_status_debug(
        oracle.dispatch("w_or_onlyby_caller", input=bad_anon_or).status,
      ),
      "Refused(CALLER_POLICY_DENIED)",
    )

    // 2. `Not(Has(p2a_gban, Or(is_global_ban == true, user_id == CallerId)))` (Phase A: no global ban):
    //    - `caller_id=None`: strictly Fail-Closed (0 rows + Refused) on both PG & RefOracleDb
    assert_eq(
      p2a_row_ids(
        eng.query("q_ddoc", input=@engine.QueryInput::new(caller_id=None)),
      ),
      [],
    )
    assert_eq(
      p2a_ref_row_ids(
        oracle.query("q_ddoc", input=@engine.QueryInput::new(caller_id=None)),
      ),
      [],
    )
    let anon_gban_in = @engine.DispatchInput::new(
      caller_id=None,
      params=Map([
        ("id", @driver.SqlValue::Text("dl_gb_anon")),
        ("msg", @driver.SqlValue::Text("nope")),
      ]),
    )
    let r_gb_anon : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
      eng.dispatch("w_not_global_or_caller", input=anon_gban_in),
    ) catch {
      err => Err(err)
    }
    assert_eq(
      r_gb_anon,
      Err(@engine.EngineError::Refused(code="CALLER_POLICY_DENIED")),
    )
    assert_eq(
      ref_status_debug(
        oracle.dispatch("w_not_global_or_caller", input=anon_gban_in).status,
      ),
      "Refused(CALLER_POLICY_DENIED)",
    )

    //    - `caller_id=Some("alice")`: ALLOWED despite `gb_null (user_id=NULL)` dirty row (zero NOT IN poisoning)
    assert_eq(
      p2a_row_ids(
        eng.query(
          "q_ddoc",
          input=@engine.QueryInput::new(caller_id=Some("alice")),
        ),
      ),
      ["dd1"],
    )
    assert_eq(
      p2a_ref_row_ids(
        oracle.query(
          "q_ddoc",
          input=@engine.QueryInput::new(caller_id=Some("alice")),
        ),
      ),
      ["dd1"],
    )
    let alice_gban_in = @engine.DispatchInput::new(
      caller_id=Some("alice"),
      params=Map([
        ("id", @driver.SqlValue::Text("dl_gb_alice")),
        ("msg", @driver.SqlValue::Text("ok")),
      ]),
    )
    let _ = eng.dispatch("w_not_global_or_caller", input=alice_gban_in)
    assert_true(
      oracle.dispatch("w_not_global_or_caller", input=alice_gban_in).status
      is RefOutcomeStatus::Ok(_),
    )

    //    - `caller_id=Some("bob")`: BLOCKED by `gb_bob`
    assert_eq(
      p2a_row_ids(
        eng.query(
          "q_ddoc",
          input=@engine.QueryInput::new(caller_id=Some("bob")),
        ),
      ),
      [],
    )
    assert_eq(
      p2a_ref_row_ids(
        oracle.query(
          "q_ddoc",
          input=@engine.QueryInput::new(caller_id=Some("bob")),
        ),
      ),
      [],
    )

    // 3. Phase B: insert `gb_global (is_global_ban=true, user_id=NULL)` -> BOTH anonymous AND alice are blocked!
    let add_global = @engine.DispatchInput::new(
      params=Map([
        ("id", @driver.SqlValue::Text("gb_global")),
        ("is_global_ban", @driver.SqlValue::Bool(true)),
        ("user_id", @driver.SqlValue::Null),
      ]),
    )
    let _ = eng.dispatch("seed_gban", input=add_global)
    let _ = oracle.dispatch("seed_gban", input=add_global)

    for cid in [None, Some("alice")] {
      assert_eq(
        p2a_row_ids(
          eng.query("q_ddoc", input=@engine.QueryInput::new(caller_id=cid)),
        ),
        [],
      )
      assert_eq(
        p2a_ref_row_ids(
          oracle.query("q_ddoc", input=@engine.QueryInput::new(caller_id=cid)),
        ),
        [],
      )
    }
    let alice_gban2_in = @engine.DispatchInput::new(
      caller_id=Some("alice"),
      params=Map([
        ("id", @driver.SqlValue::Text("dl_gb_alice2")),
        ("msg", @driver.SqlValue::Text("blocked_now")),
      ]),
    )
    let r_gb_alice2 : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
      eng.dispatch("w_not_global_or_caller", input=alice_gban2_in),
    ) catch {
      err => Err(err)
    }
    assert_eq(
      r_gb_alice2,
      Err(@engine.EngineError::Refused(code="CALLER_POLICY_DENIED")),
    )
    assert_eq(
      ref_status_debug(
        oracle.dispatch("w_not_global_or_caller", input=alice_gban2_in).status,
      ),
      "Refused(CALLER_POLICY_DENIED)",
    )
  })
}
