///|
/// Phase 3 M-04 / S4.2 PostgreSQL 18.7 end-to-end dual-target (`native` + `js`) test suite
/// for `F-08` (`D-07.3`):
/// 1. `trigger_interactions` scoping on BOTH `OutboxDecl` and `ExternalProcessDecl`:
///    only matching interactions emit outbox rows / arm external processes; non-matching
///    write-back/edit interactions and `erase_subject` emit 0 outbox rows and arm 0 attempts
///    (zero feedback loop, zero spurious re-emission).
/// 2. `trigger_pred` combined `(state_matches && pred_is_true)` rising edge vs
///    `trigger_on_enter_only = false` across BOTH `OutboxDecl` and `ExternalProcessDecl`,
///    AND across BOTH Mode C (`SetUpdateWithChange` `return_old_watch_cols`) and Mode D
///    (`FoldWriteBackWithChange` `tx_initial_col_vals`), covering:
///    - `Decimal(10, 2)` pre-image (`OLD."score"::text` exact decimal reconstruction),
///    - `NULL` 3VL (`NULL -> true` rising edge),
///    - derived `SameRowScalar` column in `trigger_pred`,
///    - same-state edits (pre=true, post=true -> 0 re-emit for enter_only=true, +1 for enter_only=false),
///    - `true -> false -> true` re-trigger,
///    - state-driven rising edge when `pred` was already true,
///    - birth directly into matching `(state, pred)`,
///    - pure `trigger_pred`-only Outbox (`trigger_on_born=false, trigger_state=None`).
/// 3. Server-side `declassified_cols` end-to-end:
///    `OutboxDecl` and `ExternalProcessDecl` project `shows_cols`-hidden non-Secret (`Public`
///    and `Personal` with `subject_id_col`) columns into `_Outbox_.payload_json` and
///    `_ExternalProcessAttempt_.payload_json` (`input_json`) while public `QuerySpec` keeps
///    hidden columns invisible and `erase_subject` leaves dynamic `pg_catalog` canary `== 0`.

///|
priv enum PgF08User {
  Witness
}

///|
priv enum PgF08Doc {
  Witness
}

///|
fn p3f08_param(
  name : String,
  value_type : @ontology.ColumnValueType,
  required~ : Bool = true,
) -> @ontology.ParamDecl {
  { name, value_type, required, }
}

///|
fn p3f08_dec(unscaled : Int64, scale : Int32) -> @driver.SqlValue {
  @driver.SqlValue::decimal_from_unscaled(
    @bigint.BigInt::from_int64(unscaled),
    scale~,
  )
}

///|
async test "phase3_f08: trigger_interactions scoping, anti-feedback-loop, declassified_cols projection, and erase_subject zero-re-emit on PG 18.7" {
  let (auth_u, ent_u, (u_name, u_state)) = @ontology.define_entity(
    PgF08User::Witness,
    "pg_f08_user",
    fn(m) {
      let nm = m.registered_string("name", nullable=true)
      let st = m.state_col("state", states=["active", "deactivated"], initial_states=[
        "active",
      ])
      (nm, st)
    },
  )
  let spec_u = auth_u.build_spec()

  let (
    auth_d,
    _,
    (
      d_title,
      d_internal_ref,
      d_internal_ready,
      d_sync_token,
      d_owner,
      d_email,
      d_state,
    ),
  ) = @ontology.define_entity(PgF08Doc::Witness, "pg_f08_doc", fn(m) {
    let ttl = m.registered_string("title", nullable=true)
    let iref = m.registered_string("internal_ref", nullable=true)
    let irdy = m.registered_bool("internal_ready", nullable=true)
    let stok = m.registered_string("sync_token", nullable=true)
    let own = m.fact_ref(ent_u, "owner_id")
    let eml = m.registered_personal_string(
      "email",
      subject_entity="pg_f08_user",
      subject_path=["owner_id"],
      nullable=true,
    )
    let st = m.state_col("state", states=["draft", "published"], initial_states=[
      "draft",
    ])
    (ttl, iref, irdy, stok, own, eml, st)
  })
  let spec_d = auth_d.build_spec()

  let b_u = auth_u.export_birth(
    "b_u",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_u, u_name, @ontology.Expr::Param("name")),
      @ontology.birth_state(auth_u, u_state, "active"),
    ]),
  )
  let b_d = auth_d.export_birth(
    "b_d",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_d, d_title, @ontology.Expr::Param("title")),
      @ontology.birth_set(
        auth_d,
        d_internal_ref,
        @ontology.Expr::Param("internal_ref"),
      ),
      @ontology.birth_set(
        auth_d,
        d_internal_ready,
        @ontology.Expr::Param("internal_ready"),
      ),
      @ontology.birth_set(auth_d, d_owner, @ontology.Expr::Param("owner_id")),
      @ontology.birth_set(auth_d, d_email, @ontology.Expr::Param("email")),
      @ontology.birth_state(auth_d, d_state, "draft"),
    ]),
  )
  let t_pub = auth_d.export_transition(
    "t_pub",
    from_states=Some(["draft", "published"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_d, d_state, "published"),
      @ontology.patch_set(
        auth_d,
        d_internal_ready,
        @ontology.Expr::Param("ready"),
      ),
    ]),
  )
  let t_sync_back = auth_d.export_transition(
    "t_sync_back",
    from_states=Some(["published"]),
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        auth_d,
        d_sync_token,
        @ontology.Expr::Param("sync_token"),
      ),
    ]),
  )
  let t_edit_title = auth_d.export_transition(
    "t_edit_title",
    from_states=Some(["published"]),
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_d, d_title, @ontology.Expr::Param("title")),
    ]),
  )

  let inter_create_u = @ontology.InteractionDecl::new(
    "create_u",
    params=[
      p3f08_param("id", @ontology.ColumnValueType::Text),
      p3f08_param("name", @ontology.ColumnValueType::Text),
    ],
    actions=[
      @ontology.bind_birth_action(
        "a_cu",
        b_u,
        id_expr=@ontology.Expr::Param("id"),
      ),
    ],
  )
  let inter_create_d = @ontology.InteractionDecl::new(
    "create_doc",
    params=[
      p3f08_param("id", @ontology.ColumnValueType::Text),
      p3f08_param("title", @ontology.ColumnValueType::Text),
      p3f08_param("internal_ref", @ontology.ColumnValueType::Text),
      p3f08_param("internal_ready", @ontology.ColumnValueType::Bool),
      p3f08_param("owner_id", @ontology.ColumnValueType::Text),
      p3f08_param("email", @ontology.ColumnValueType::Text),
    ],
    actions=[
      @ontology.bind_birth_action(
        "a_cd",
        b_d,
        id_expr=@ontology.Expr::Param("id"),
      ),
    ],
  )
  let inter_publish = @ontology.InteractionDecl::new(
    "publish_doc",
    params=[
      p3f08_param("id", @ontology.ColumnValueType::Text),
      p3f08_param("ready", @ontology.ColumnValueType::Bool),
    ],
    actions=[
      @ontology.bind_action(
        "a_pub",
        t_pub,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="id",
          scalar=@ontology.ScalarRef::ParamScalar("id"),
          extra_filter=None,
        ),
      ),
    ],
  )
  let inter_sync_back = @ontology.InteractionDecl::new(
    "sync_back_doc",
    params=[
      p3f08_param("id", @ontology.ColumnValueType::Text),
      p3f08_param("sync_token", @ontology.ColumnValueType::Text),
    ],
    actions=[
      @ontology.bind_action(
        "a_sb",
        t_sync_back,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="id",
          scalar=@ontology.ScalarRef::ParamScalar("id"),
          extra_filter=None,
        ),
      ),
    ],
  )
  let inter_edit = @ontology.InteractionDecl::new(
    "edit_doc",
    params=[
      p3f08_param("id", @ontology.ColumnValueType::Text),
      p3f08_param("title", @ontology.ColumnValueType::Text),
    ],
    actions=[
      @ontology.bind_action(
        "a_ed",
        t_edit_title,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="id",
          scalar=@ontology.ScalarRef::ParamScalar("id"),
          extra_filter=None,
        ),
      ),
    ],
  )

  // Public QuerySpec policy shows ONLY `title` and `state`; hides `internal_ref`, `internal_ready`,
  // `sync_token`, `owner_id`, `email`.
  let pol_u = @ontology.PolicySpec::new(
    name="pol_f08_u",
    entity="pg_f08_user",
    predicate=@ontology.PolicyExpr::AllowAll,
  )
  let pol_d = @ontology.PolicySpec::new(
    name="pol_f08_d",
    entity="pg_f08_doc",
    predicate=@ontology.PolicyExpr::AllowAll,
    shows_cols=["title", "state"],
  )
  let q_pub = @ontology.QuerySpec::new(
    name="q_docs_public",
    entity="pg_f08_doc",
    projections=[@ontology.project_field(d_title)],
    order_by=[("id", @ontology.SortDir::AscNullsFirst)],
  )

  // Outbox & ExternalProcess with `trigger_interactions=["publish_doc"]`, `trigger_on_enter_only=false`,
  // `trigger_pred = (internal_ready == true)`, and `declassified_cols` projecting hidden `internal_ref` & `email`!
  let ob_pub = @ontology.OutboxDecl::new(
    name="ob_publish_scoped",
    topic="docs.publish_scoped",
    source_entity="pg_f08_doc",
    trigger_state=Some("published"),
    trigger_on_enter_only=false,
    trigger_interactions=["publish_doc"],
    trigger_pred=Some(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.field_expr(d_internal_ready),
        @ontology.Expr::LitBool(true),
      ),
    ),
    declassified_cols=[
      @ontology.ColRef::new("pg_f08_doc", "internal_ref"),
      @ontology.ColRef::new("pg_f08_doc", "internal_ready"),
      @ontology.ColRef::new("pg_f08_doc", "owner_id"),
      @ontology.ColRef::new("pg_f08_doc", "email"),
    ],
    payload_cols=[
      @ontology.project_field(d_title),
      @ontology.project_field(d_internal_ref),
      @ontology.project_field(d_email),
    ],
    subject_id_col=Some("owner_id"),
  )
  let ep_pub = @ontology.ExternalProcessDecl::new(
    name="ep_publish_scoped",
    host_entity="pg_f08_doc",
    trigger_state=Some("published"),
    trigger_on_enter_only=false,
    trigger_interactions=["publish_doc"],
    trigger_pred=Some(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.field_expr(d_internal_ready),
        @ontology.Expr::LitBool(true),
      ),
    ),
    declassified_cols=[
      @ontology.ColRef::new("pg_f08_doc", "internal_ref"),
      @ontology.ColRef::new("pg_f08_doc", "internal_ready"),
      @ontology.ColRef::new("pg_f08_doc", "owner_id"),
      @ontology.ColRef::new("pg_f08_doc", "email"),
    ],
    input_cols=[
      @ontology.project_field(d_internal_ref),
      @ontology.project_field(d_email),
    ],
    subject_id_col=Some("owner_id"),
  )

  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_pg_f08_1",
      entities=[spec_u, spec_d],
      interactions=[
        inter_create_u, inter_create_d, inter_publish, inter_sync_back, inter_edit,
      ],
      policies=[pol_u, pol_d],
      queries=[q_pub],
      outboxes=[ob_pub],
      external_processes=[ep_pub],
    ),
  ])

  @driver.with_isolated_pg_db("p3_f08_scope", max_connections=4, async fn(
    pg_raw,
  ) {
    let eng = @engine.Engine::open(pg_raw, plan)
    let canary = "f08_canary_alice_secret@example.test"

    let _ = eng.dispatch(
      "create_u",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("u1")),
          ("name", @driver.SqlValue::Text("Alice")),
        ]),
        now_ms=1000L,
      ),
    )
    let _ = eng.dispatch(
      "create_doc",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("d1")),
          ("title", @driver.SqlValue::Text("Hello")),
          ("internal_ref", @driver.SqlValue::Text("int-ref-999")),
          ("internal_ready", @driver.SqlValue::Bool(false)),
          ("owner_id", @driver.SqlValue::Text("u1")),
          ("email", @driver.SqlValue::Text(canary)),
        ]),
        now_ms=1001L,
      ),
    )
    assert_eq(
      eng.read_outbox_rows(topic=Some("docs.publish_scoped")).length(),
      0,
    )
    assert_eq(
      eng
      .read_external_process_attempts(process_name=Some("ep_publish_scoped"))
      .length(),
      0,
    )

    // 1. publish_doc with ready=false -> state=published but trigger_pred=false -> 0 emit, 0 arm
    let _ = eng.dispatch(
      "publish_doc",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("d1")),
          ("ready", @driver.SqlValue::Bool(false)),
        ]),
        now_ms=1002L,
      ),
    )
    assert_eq(
      eng.read_outbox_rows(topic=Some("docs.publish_scoped")).length(),
      0,
    )
    assert_eq(
      eng
      .read_external_process_attempts(process_name=Some("ep_publish_scoped"))
      .length(),
      0,
    )

    // 2. publish_doc with ready=true -> matches interaction + state + pred -> 1 outbox + 1 EP attempt
    let _ = eng.dispatch(
      "publish_doc",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("d1")),
          ("ready", @driver.SqlValue::Bool(true)),
        ]),
        now_ms=1003L,
      ),
    )
    let obs1 = eng.read_outbox_rows(topic=Some("docs.publish_scoped"))
    assert_eq(obs1.length(), 1)
    assert_true(
      obs1[0].payload_json.contains("\"internal_ref\":\"int-ref-999\""),
    )
    assert_true(obs1[0].payload_json.contains("\"email\":\"\{canary}\""))
    assert_true(obs1[0].payload_json.contains("\"title\":\"Hello\""))
    assert_eq(obs1[0].subject_id, Some("u1"))

    let eps1 = eng.read_external_process_attempts(
      process_name=Some("ep_publish_scoped"),
    )
    assert_eq(eps1.length(), 1)
    assert_eq(eps1[0].attempt_fence, 1L)
    assert_true(
      eps1[0].payload_json.contains("\"internal_ref\":\"int-ref-999\""),
    )
    assert_true(eps1[0].payload_json.contains("\"email\":\"\{canary}\""))
    assert_eq(eps1[0].subject_id, Some("u1"))

    // 3. Non-matching write-back (`sync_back_doc`) & `edit_doc` on the SAME published/ready row
    //    MUST NOT re-emit outbox or re-arm external process (even though trigger_on_enter_only=false!)
    let _ = eng.dispatch(
      "sync_back_doc",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("d1")),
          ("sync_token", @driver.SqlValue::Text("ext-sync-ok-1")),
        ]),
        now_ms=1004L,
      ),
    )
    let _ = eng.dispatch(
      "edit_doc",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("d1")),
          ("title", @driver.SqlValue::Text("Hello Edited")),
        ]),
        now_ms=1005L,
      ),
    )
    assert_eq(
      eng.read_outbox_rows(topic=Some("docs.publish_scoped")).length(),
      1,
    )
    assert_eq(
      eng
      .read_external_process_attempts(process_name=Some("ep_publish_scoped"))
      .length(),
      1,
    )

    // 4. Verify public QuerySpec still returns ONLY `id` and `title` (never `internal_ref` or `email`)
    let qres = eng.query("q_docs_public")
    assert_eq(qres.rows.length(), 1)
    let mut saw_title = false
    let mut saw_hidden = false
    for kv in qres.rows[0] {
      if kv.0 == "title" {
        assert_eq(kv.1, @driver.SqlValue::Text("Hello Edited"))
        saw_title = true
      }
      if kv.0 == "internal_ref" || kv.0 == "email" || kv.0 == "internal_ready" {
        saw_hidden = true
      }
    }
    assert_true(saw_title)
    assert_false(saw_hidden)

    // 5. `erase_subject` pseudonymizes `pg_f08_doc` + wipes `_Outbox_` & `_ExternalProcessAttempt_` payloads
    //    WITHOUT emitting any new outbox/EP rows (counts stay 1), and dynamic pg_catalog canary == 0!
    let _ = eng.erase_subject(
      subject_entity="pg_f08_user",
      subject_id="u1",
      now_ms=2000L,
    )
    let obs_after = eng.read_outbox_rows(topic=Some("docs.publish_scoped"))
    assert_eq(obs_after.length(), 1)
    assert_eq(obs_after[0].payload_json, "{}")
    assert_eq(obs_after[0].subject_id, None)
    let eps_after = eng.read_external_process_attempts(
      process_name=Some("ep_publish_scoped"),
    )
    assert_eq(eps_after.length(), 1)
    assert_eq(eps_after[0].payload_json, "{}")
    assert_eq(eps_after[0].subject_id, None)
    let scan = eng.scan_canary_across_public_schema(canary)
    assert_eq(scan.total_hits, 0)
  })
}

///|
async test "phase3_f08: trigger_pred combined (state && pred) rising-edge vs every-update parity across Mode C and Mode D on PG 18.7" {
  for use_mode_d in [false, true] {
    let label = if use_mode_d { "p3_f08_md" } else { "p3_f08_mc" }
    let (auth_d, _, (d_title, d_flag, d_score, d_doubled, d_state)) = @ontology.define_entity(
      PgF08Doc::Witness,
      "pg_f08_edge",
      fn(m) {
        let ttl = m.registered_string("title", nullable=true)
        let flg = m.registered_bool("flag", nullable=true)
        let sc = m.registered_decimal(
          "score",
          precision=10,
          scale=2,
          nullable=true,
        )
        let dbl = m.derived_decimal(
          "doubled_score",
          precision=12,
          scale=2,
          nullable=true,
        )
        let st = m.state_col("state", states=["draft", "published"], initial_states=[
          "draft", "published",
        ])
        (ttl, flg, sc, dbl, st)
      },
    )
    let spec_d = auth_d.build_spec(derived=[
      auth_d.define_derived(
        d_doubled,
        @ontology.DerivedDef::SameRowScalar(
          expr=@ontology.Expr::Binary(
            @ontology.BinaryOp::Mul,
            @ontology.field_expr(d_score),
            @ontology.Expr::LitInt(2L),
          ),
        ),
      ),
    ])

    let b_draft = auth_d.export_birth(
      "b_draft",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_d, d_title, @ontology.Expr::Param("title")),
        @ontology.birth_set(auth_d, d_flag, @ontology.Expr::Param("flag")),
        @ontology.birth_set(auth_d, d_score, @ontology.Expr::Param("score")),
        @ontology.birth_state(auth_d, d_state, "draft"),
      ]),
    )
    let b_pub = auth_d.export_birth(
      "b_pub",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_d, d_title, @ontology.Expr::Param("title")),
        @ontology.birth_set(auth_d, d_flag, @ontology.Expr::Param("flag")),
        @ontology.birth_set(auth_d, d_score, @ontology.Expr::Param("score")),
        @ontology.birth_state(auth_d, d_state, "published"),
      ]),
    )
    let t_set_state = auth_d.export_transition(
      "t_set_state",
      from_states=Some(["draft", "published"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_d, d_state, "published"),
      ]),
    )
    let t_upd_fields = auth_d.export_transition(
      "t_upd_fields",
      from_states=Some(["draft", "published"]),
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_d, d_title, @ontology.Expr::Param("title")),
        @ontology.patch_set(auth_d, d_flag, @ontology.Expr::Param("flag")),
        @ontology.patch_set(auth_d, d_score, @ontology.Expr::Param("score")),
      ]),
    )

    let ord_opt : @ontology.OrderSpec? = if use_mode_d {
      Some(@ontology.OrderSpec::ConstOrder(1))
    } else {
      None
    }

    let inter_create_draft = @ontology.InteractionDecl::new(
      "create_draft",
      params=[
        p3f08_param("id", @ontology.ColumnValueType::Text),
        p3f08_param("title", @ontology.ColumnValueType::Text),
        p3f08_param("flag", @ontology.ColumnValueType::Bool, required=false),
        p3f08_param(
          "score",
          @ontology.ColumnValueType::Decimal(precision=10, scale=2),
        ),
      ],
      actions=[
        @ontology.bind_birth_action(
          "a_cd",
          b_draft,
          id_expr=@ontology.Expr::Param("id"),
          order=ord_opt,
        ),
      ],
    )
    let inter_create_pub = @ontology.InteractionDecl::new(
      "create_pub",
      params=[
        p3f08_param("id", @ontology.ColumnValueType::Text),
        p3f08_param("title", @ontology.ColumnValueType::Text),
        p3f08_param("flag", @ontology.ColumnValueType::Bool),
        p3f08_param(
          "score",
          @ontology.ColumnValueType::Decimal(precision=10, scale=2),
        ),
      ],
      actions=[
        @ontology.bind_birth_action(
          "a_cp",
          b_pub,
          id_expr=@ontology.Expr::Param("id"),
          order=ord_opt,
        ),
      ],
    )
    let inter_publish = @ontology.InteractionDecl::new(
      "publish",
      params=[p3f08_param("id", @ontology.ColumnValueType::Text)],
      actions=[
        @ontology.bind_action(
          "a_pub",
          t_set_state,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="id",
            scalar=@ontology.ScalarRef::ParamScalar("id"),
            extra_filter=None,
          ),
          order=ord_opt,
        ),
      ],
    )
    let inter_upd = @ontology.InteractionDecl::new(
      "update_fields",
      params=[
        p3f08_param("id", @ontology.ColumnValueType::Text),
        p3f08_param("title", @ontology.ColumnValueType::Text),
        p3f08_param("flag", @ontology.ColumnValueType::Bool, required=false),
        p3f08_param(
          "score",
          @ontology.ColumnValueType::Decimal(precision=10, scale=2),
        ),
      ],
      actions=[
        @ontology.bind_action(
          "a_upd",
          t_upd_fields,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="id",
            scalar=@ontology.ScalarRef::ParamScalar("id"),
            extra_filter=None,
          ),
          order=ord_opt,
        ),
      ],
    )

    // Combined predicate: `flag == true && doubled_score >= 200.00` (i.e., `score >= 100.00`, exercising
    // both `Bool` NULL 3VL and derived `SameRowScalar` `Decimal` pre-image reconstruction!)
    let combo_pred = @ontology.Expr::Binary(
      @ontology.BinaryOp::And,
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.field_expr(d_flag),
        @ontology.Expr::LitBool(true),
      ),
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Gte,
        @ontology.field_expr(d_doubled),
        @ontology.Expr::LitDecimal(unscaled="20000", scale=2),
      ),
    )

    let ob_rising = @ontology.OutboxDecl::new(
      name="ob_rising",
      topic="edge.rising",
      source_entity="pg_f08_edge",
      trigger_state=Some("published"),
      trigger_on_enter_only=true,
      trigger_pred=Some(combo_pred),
      payload_cols=[
        @ontology.project_field(d_title),
        @ontology.project_field(d_score),
      ],
    )
    let ob_every = @ontology.OutboxDecl::new(
      name="ob_every",
      topic="edge.every",
      source_entity="pg_f08_edge",
      trigger_state=Some("published"),
      trigger_on_enter_only=false,
      trigger_pred=Some(combo_pred),
      payload_cols=[@ontology.project_field(d_title)],
    )
    let ob_pred_only = @ontology.OutboxDecl::new(
      name="ob_pred_only",
      topic="edge.pred_only",
      source_entity="pg_f08_edge",
      trigger_on_born=false,
      trigger_state=None,
      trigger_on_enter_only=true,
      trigger_pred=Some(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Gte,
          @ontology.field_expr(d_score),
          @ontology.Expr::LitDecimal(unscaled="10000", scale=2),
        ),
      ),
      payload_cols=[@ontology.project_field(d_score)],
    )
    let ep_rising = @ontology.ExternalProcessDecl::new(
      name="ep_rising",
      host_entity="pg_f08_edge",
      trigger_state=Some("published"),
      trigger_on_enter_only=true,
      trigger_pred=Some(combo_pred),
      input_cols=[
        @ontology.project_field(d_title),
        @ontology.project_field(d_score),
      ],
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_pg_f08_edge",
        entities=[spec_d],
        interactions=[
          inter_create_draft, inter_create_pub, inter_publish, inter_upd,
        ],
        outboxes=[ob_rising, ob_every, ob_pred_only],
        external_processes=[ep_rising],
      ),
    ])

    @driver.with_isolated_pg_db(label, max_connections=4, async fn(pg_raw) {
      let eng = @engine.Engine::open(pg_raw, plan)

      // Row r1: born draft with flag=NULL, score=50.00 -> 0 rising, 0 every, 0 pred_only, 0 ep
      let _ = eng.dispatch(
        "create_draft",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("r1")),
            ("title", @driver.SqlValue::Text("v0")),
            ("flag", @driver.SqlValue::Null),
            ("score", p3f08_dec(5000L, 2)),
          ]),
          now_ms=1000L,
        ),
      )
      assert_eq(eng.read_outbox_rows(topic=Some("edge.rising")).length(), 0)
      assert_eq(eng.read_outbox_rows(topic=Some("edge.every")).length(), 0)
      assert_eq(eng.read_outbox_rows(topic=Some("edge.pred_only")).length(), 0)
      assert_eq(
        eng
        .read_external_process_attempts(process_name=Some("ep_rising"))
        .length(),
        0,
      )

      // Publish r1 while flag=NULL, score=50.00 -> state matches, pred=false -> still 0!
      let _ = eng.dispatch(
        "publish",
        input=@engine.DispatchInput::new(
          params=Map([("id", @driver.SqlValue::Text("r1"))]),
          now_ms=1001L,
        ),
      )
      assert_eq(eng.read_outbox_rows(topic=Some("edge.rising")).length(), 0)
      assert_eq(eng.read_outbox_rows(topic=Some("edge.every")).length(), 0)
      assert_eq(
        eng
        .read_external_process_attempts(process_name=Some("ep_rising"))
        .length(),
        0,
      )

      // Update r1: flag NULL -> true, score 50.00 -> 150.00 (doubled 300.00 >= 200.00)
      // RISING EDGE! rising=1, every=1, pred_only=1, ep=1 (fence=1)
      let _ = eng.dispatch(
        "update_fields",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("r1")),
            ("title", @driver.SqlValue::Text("v1")),
            ("flag", @driver.SqlValue::Bool(true)),
            ("score", p3f08_dec(15000L, 2)),
          ]),
          now_ms=1002L,
        ),
      )
      assert_eq(eng.read_outbox_rows(topic=Some("edge.rising")).length(), 1)
      assert_eq(eng.read_outbox_rows(topic=Some("edge.every")).length(), 1)
      assert_eq(eng.read_outbox_rows(topic=Some("edge.pred_only")).length(), 1)
      let ep_a1 = eng.read_external_process_attempts(
        process_name=Some("ep_rising"),
      )
      assert_eq(ep_a1.length(), 1)
      assert_eq(ep_a1[0].attempt_fence, 1L)

      // Same-state edit while STILL matching (flag=true, score 150.00 -> 200.00):
      // pre_match=true, post_match=true -> rising STAYS 1, pred_only STAYS 1, ep STAYS 1, every -> 2!
      let _ = eng.dispatch(
        "update_fields",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("r1")),
            ("title", @driver.SqlValue::Text("v2_same_state_edit")),
            ("flag", @driver.SqlValue::Bool(true)),
            ("score", p3f08_dec(20000L, 2)),
          ]),
          now_ms=1003L,
        ),
      )
      assert_eq(eng.read_outbox_rows(topic=Some("edge.rising")).length(), 1)
      assert_eq(eng.read_outbox_rows(topic=Some("edge.every")).length(), 2)
      assert_eq(eng.read_outbox_rows(topic=Some("edge.pred_only")).length(), 1)
      assert_eq(
        eng
        .read_external_process_attempts(process_name=Some("ep_rising"))
        .length(),
        1,
      )

      // Drop predicate: flag=false, score=80.00 -> post_match=false -> NO triggers!
      let _ = eng.dispatch(
        "update_fields",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("r1")),
            ("title", @driver.SqlValue::Text("v3_drop")),
            ("flag", @driver.SqlValue::Bool(false)),
            ("score", p3f08_dec(8000L, 2)),
          ]),
          now_ms=1004L,
        ),
      )
      assert_eq(eng.read_outbox_rows(topic=Some("edge.rising")).length(), 1)
      assert_eq(eng.read_outbox_rows(topic=Some("edge.every")).length(), 2)
      assert_eq(eng.read_outbox_rows(topic=Some("edge.pred_only")).length(), 1)
      assert_eq(
        eng
        .read_external_process_attempts(process_name=Some("ep_rising"))
        .length(),
        1,
      )

      // Re-rise (`true -> false -> true`): flag=true, score=120.00 -> RISING EDGE AGAIN!
      // rising=2, every=3, pred_only=2, ep=2 (fence=2)
      let _ = eng.dispatch(
        "update_fields",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("r1")),
            ("title", @driver.SqlValue::Text("v4_rerise")),
            ("flag", @driver.SqlValue::Bool(true)),
            ("score", p3f08_dec(12000L, 2)),
          ]),
          now_ms=1005L,
        ),
      )
      assert_eq(eng.read_outbox_rows(topic=Some("edge.rising")).length(), 2)
      assert_eq(eng.read_outbox_rows(topic=Some("edge.every")).length(), 3)
      assert_eq(eng.read_outbox_rows(topic=Some("edge.pred_only")).length(), 2)
      let ep_a2 = eng.read_external_process_attempts(
        process_name=Some("ep_rising"),
      )
      assert_eq(ep_a2.length(), 2)
      assert_eq(ep_a2[1].attempt_fence, 2L)

      // Row r2: born draft with pred ALREADY true (flag=true, score=120.00):
      // rising stays 2 (state != published), pred_only rises to 3 (pure pred-only fires on birth!).
      let _ = eng.dispatch(
        "create_draft",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("r2")),
            ("title", @driver.SqlValue::Text("r2_v0")),
            ("flag", @driver.SqlValue::Bool(true)),
            ("score", p3f08_dec(12000L, 2)),
          ]),
          now_ms=1006L,
        ),
      )
      assert_eq(eng.read_outbox_rows(topic=Some("edge.rising")).length(), 2)
      assert_eq(eng.read_outbox_rows(topic=Some("edge.pred_only")).length(), 3)
      assert_eq(
        eng
        .read_external_process_attempts(process_name=Some("ep_rising"))
        .length(),
        2,
      )

      // Publish r2 (state draft -> published while pred was already true):
      // pre_match=false (state was draft), post_match=true -> STATE-DRIVEN RISING EDGE!
      // rising=3, every=4, pred_only STAYS 3 (score unchanged >= 100.00), ep=3!
      let _ = eng.dispatch(
        "publish",
        input=@engine.DispatchInput::new(
          params=Map([("id", @driver.SqlValue::Text("r2"))]),
          now_ms=1007L,
        ),
      )
      assert_eq(eng.read_outbox_rows(topic=Some("edge.rising")).length(), 3)
      assert_eq(eng.read_outbox_rows(topic=Some("edge.every")).length(), 4)
      assert_eq(eng.read_outbox_rows(topic=Some("edge.pred_only")).length(), 3)
      assert_eq(
        eng
        .read_external_process_attempts(process_name=Some("ep_rising"))
        .length(),
        3,
      )

      // Row r3: born directly into published with flag=true, score=125.00 -> FIRES immediately!
      // rising=4, every=5, pred_only=4, ep=4!
      let _ = eng.dispatch(
        "create_pub",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("r3")),
            ("title", @driver.SqlValue::Text("r3_born_pub")),
            ("flag", @driver.SqlValue::Bool(true)),
            ("score", p3f08_dec(12500L, 2)),
          ]),
          now_ms=1008L,
        ),
      )
      assert_eq(eng.read_outbox_rows(topic=Some("edge.rising")).length(), 4)
      assert_eq(eng.read_outbox_rows(topic=Some("edge.every")).length(), 5)
      assert_eq(eng.read_outbox_rows(topic=Some("edge.pred_only")).length(), 4)
      assert_eq(
        eng
        .read_external_process_attempts(process_name=Some("ep_rising"))
        .length(),
        4,
      )
    })
  }
}
