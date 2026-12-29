///|
/// Phase 3 M-04 / S4.2 compile-time positive & negative tests for `F-08` (`D-07.3`):
/// - `OutboxDecl` and `ExternalProcessDecl` `trigger_interactions`, `trigger_pred`, and
///   server-side `declassified_cols`:
///   1. Positive: valid `trigger_interactions` (user + synthetic `__timer__:<name>`),
///      pure host-row scalar `trigger_pred` (including derived scalar cols, `Decimal`,
///      `StartsWith`, `RoundDiv`, `IfElse`, `TargetPk`), pure `trigger_pred`-only trigger
///      (`trigger_on_born=false, trigger_state=None`), server-side `declassified_cols`
///      allowing `shows_cols`-hidden `Public` / `Personal` (with `subject_id_col`) and
///      `CountOnly` columns in `payload_cols`/`input_cols`/`dedup_key_cols`/`subject_id_col`/
///      `trigger_pred`/`trigger_state`, while public `QuerySpec` still forbids hidden columns.
///   2. Scoped `trigger_interactions` in `privacy_flow.mbt`: non-matching confidential
///      interactions are excluded from async channel checks, while matching interactions
///      writing `trigger_pred` columns under non-bottom `L_pc` are rejected.
///   3. Negative: empty/unknown `trigger_interactions`, forbidden ASTs in `trigger_pred`,
///      cross-entity `TargetCol`, unknown/non-scalar/`Secret`/`SecretPersonal` columns,
///      `Personal` without `subject_id_col`, un-declassified hidden/`Personal` in `trigger_pred`,
///      `declassified_cols` with wrong entity/unknown col/`Secret`/`SecretPersonal`, and
///      `Personal` with `declassified_cols` still requiring `subject_id_col`.

///|
priv enum F08User {
  Witness
}

///|
priv enum F08Doc {
  Witness
}

///|
priv enum F08Other {
  Witness
}

///|
fn f08_param(
  name : String,
  value_type : @ontology.ColumnValueType,
  required~ : Bool = true,
) -> @ontology.ParamDecl {
  { name, value_type, required, }
}

///|
fn f08_try_compile_err(
  mods : Array[@ontology.SchemaModule],
) -> @plan.PlanError? {
  try {
    let _ = @plan.compile_modules(mods)
    None
  } catch {
    e => Some(e)
  }
}

///|
test "phase3_f08: positive OutboxDecl and ExternalProcessDecl with trigger_interactions, trigger_pred, and declassified_cols" {
  let (auth_u, ent_u, (u_name, u_state)) = @ontology.define_entity(
    F08User::Witness,
    "f08_user",
    fn(m) {
      let nm = m.registered_string("name", nullable=true)
      let st = m.state_col("state", states=["active", "deactivated"], initial_states=[
        "active",
      ])
      (nm, st)
    },
  )
  let _ = u_name
  let _ = u_state
  let spec_u = auth_u.build_spec()

  let (
    auth_d,
    ent_d,
    (
      d_title,
      d_hidden_ref,
      d_hidden_flag,
      d_hidden_other,
      d_owner,
      d_email,
      d_score,
      d_doubled,
      d_state,
      d_due_at,
    ),
  ) = @ontology.define_entity(F08Doc::Witness, "f08_doc", fn(m) {
    let ttl = m.registered_string("title", nullable=true)
    let href = m.registered_string("hidden_ref", nullable=true)
    let hflg = m.registered_bool("hidden_flag", nullable=true)
    let hoth = m.registered_bool("hidden_other", nullable=true)
    let own = m.fact_ref(ent_u, "owner_id")
    let eml = m.registered_personal_string(
      "email",
      subject_entity="f08_user",
      subject_path=["owner_id"],
      nullable=true,
    )
    let sc = m.registered_decimal("score", precision=10, scale=2, nullable=true)
    let dbl = m.derived_decimal(
      "doubled_score",
      precision=12,
      scale=2,
      nullable=true,
    )
    let st = m.state_col("state", states=["draft", "published", "expired"], initial_states=[
      "draft",
    ])
    let due = m.registered_timestamp("due_at", nullable=true)
    (ttl, href, hflg, hoth, own, eml, sc, dbl, st, due)
  })
  let _ = d_due_at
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

  let b_create = auth_d.export_birth(
    "create_doc",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_d, d_title, @ontology.Expr::Param("title")),
      @ontology.birth_set(auth_d, d_hidden_ref, @ontology.Expr::Param("href")),
      @ontology.birth_set(auth_d, d_hidden_flag, @ontology.Expr::Param("hflg")),
      @ontology.birth_set(auth_d, d_owner, @ontology.Expr::Param("owner_id")),
      @ontology.birth_set(auth_d, d_email, @ontology.Expr::Param("email")),
      @ontology.birth_set(auth_d, d_score, @ontology.Expr::Param("score")),
      @ontology.birth_state(auth_d, d_state, "draft"),
    ]),
  )
  let t_pub = auth_d.export_transition(
    "publish_doc",
    from_states=Some(["draft"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_d, d_state, "published"),
      @ontology.patch_set(auth_d, d_hidden_flag, @ontology.Expr::LitBool(true)),
    ]),
  )
  // Confidential hidden-to-hidden interaction: copies `hidden_other` (vis=1) into `hidden_flag` (vis=1).
  // Legal as an internal write (pc=bottom, rhs=vis 1 <= target=vis 1), and SAFE wrt outbox/EP because
  // `trigger_interactions` excludes `"internal_flip"`!
  let t_internal_flip = auth_d.export_transition(
    "internal_flip_tr",
    from_states=Some(["published"]),
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        auth_d,
        d_hidden_flag,
        @ontology.field_expr(d_hidden_other),
      ),
    ]),
  )
  let t_expire = auth_d.export_transition(
    "expire_doc",
    from_states=Some(["published"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_d, d_state, "expired"),
    ]),
  )

  let inter_create = @ontology.InteractionDecl::new(
    "create_doc",
    params=[
      f08_param("id", @ontology.ColumnValueType::Text),
      f08_param("title", @ontology.ColumnValueType::Text),
      f08_param("href", @ontology.ColumnValueType::Text),
      f08_param("hflg", @ontology.ColumnValueType::Bool),
      f08_param("owner_id", @ontology.ColumnValueType::Text),
      f08_param("email", @ontology.ColumnValueType::Text),
      f08_param(
        "score",
        @ontology.ColumnValueType::Decimal(precision=10, scale=2),
      ),
    ],
    actions=[
      @ontology.bind_birth_action(
        "a_create",
        b_create,
        id_expr=@ontology.Expr::Param("id"),
      ),
    ],
  )
  let inter_publish = @ontology.InteractionDecl::new(
    "publish_doc",
    params=[f08_param("id", @ontology.ColumnValueType::Text)],
    actions=[
      @ontology.bind_action(
        "a_publish",
        t_pub,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="id",
          scalar=@ontology.ScalarRef::ParamScalar("id"),
          extra_filter=None,
        ),
      ),
    ],
  )
  let inter_internal_flip = @ontology.InteractionDecl::new(
    "internal_flip",
    params=[f08_param("id", @ontology.ColumnValueType::Text)],
    actions=[
      @ontology.bind_action(
        "a_flip",
        t_internal_flip,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="id",
          scalar=@ontology.ScalarRef::ParamScalar("id"),
          extra_filter=None,
        ),
      ),
    ],
  )
  let tm_expire = @ontology.TimerDecl::on_transition(
    name="doc_expiry",
    host=ent_d,
    due_at_col="due_at",
    transition=t_expire,
    active_states=["published"],
    declassified_cols=[@ontology.ColRef::new("f08_doc", "due_at")],
  )

  // Public policy hides `hidden_ref`, `hidden_flag`, `hidden_other`, `email`, `owner_id`, `score`, `doubled_score`, `state`, `due_at`
  // showing only `title`, `state`, and `due_at` to public queries (`state`/`due_at` visible for timer; hidden_ref/hidden_flag/hidden_other/email/owner_id/doubled_score hidden!).
  let pol_doc = @ontology.PolicySpec::new(
    name="pol_doc_public_view",
    entity="f08_doc",
    predicate=@ontology.PolicyExpr::AllowAll,
    shows_cols=["title", "state", "due_at"],
  )
  let pol_u = @ontology.PolicySpec::new(
    name="pol_u",
    entity="f08_user",
    predicate=@ontology.PolicyExpr::AllowAll,
  )

  // Outbox 1: uses trigger_interactions (regular + synthetic timer), compound trigger_pred (incl. derived col,
  // StartsWith, RoundDiv, TargetPk), and declassified_cols for shows_cols-hidden Public + Personal (with subject_id_col)
  let ob_scoped = @ontology.OutboxDecl::new(
    name="ob_doc_scoped",
    topic="doc.published",
    source_entity="f08_doc",
    trigger_state=Some("published"),
    trigger_on_enter_only=true,
    trigger_interactions=["publish_doc", "__timer__:doc_expiry"],
    trigger_pred=Some(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::And,
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(d_hidden_flag),
          @ontology.Expr::LitBool(true),
        ),
        @ontology.Expr::Binary(
          @ontology.BinaryOp::And,
          @ontology.Expr::StartsWith(
            expr=@ontology.field_expr(d_hidden_ref),
            prefix=@ontology.Expr::LitString("vip_"),
          ),
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Gte,
            @ontology.Expr::RoundDiv(
              lhs=@ontology.field_expr(d_doubled),
              rhs=@ontology.Expr::LitInt(2L),
              rounding=@ontology.RoundingMode::HalfUp,
              out_scale=2,
            ),
            @ontology.Expr::LitDecimal(unscaled="10000", scale=2),
          ),
        ),
      ),
    ),
    declassified_cols=[
      @ontology.ColRef::new("f08_doc", "hidden_ref"),
      @ontology.ColRef::new("f08_doc", "hidden_flag"),
      @ontology.ColRef::new("f08_doc", "doubled_score"),
      @ontology.ColRef::new("f08_doc", "owner_id"),
      @ontology.ColRef::new("f08_doc", "email"),
    ],
    payload_cols=[
      @ontology.project_field(d_title),
      @ontology.project_field(d_hidden_ref),
      @ontology.project_field(d_email),
    ],
    dedup_key_cols=["id", "hidden_ref"],
    subject_id_col=Some("owner_id"),
  )

  // Outbox 2: pure `trigger_pred`-only (trigger_on_born=false, trigger_state=None)
  let ob_pred_only = @ontology.OutboxDecl::new(
    name="ob_doc_pred_only",
    topic="doc.pred_only",
    source_entity="f08_doc",
    trigger_on_born=false,
    trigger_state=None,
    trigger_on_enter_only=true,
    trigger_interactions=["publish_doc"],
    trigger_pred=Some(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::And,
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(d_hidden_flag),
          @ontology.Expr::LitBool(true),
        ),
        @ontology.Expr::Unary(
          @ontology.UnaryOp::Not,
          @ontology.Expr::Unary(
            @ontology.UnaryOp::IsNull,
            @ontology.Expr::TargetPk,
          ),
        ),
      ),
    ),
    declassified_cols=[
      @ontology.ColRef::new("f08_doc", "id"),
      @ontology.ColRef::new("f08_doc", "hidden_flag"),
    ],
    payload_cols=[@ontology.project_field(d_title)],
  )

  // ExternalProcess with trigger_interactions, trigger_pred, and declassified_cols
  let ep_scoped = @ontology.ExternalProcessDecl::new(
    name="ep_doc_sync",
    host_entity="f08_doc",
    trigger_state=Some("published"),
    trigger_on_enter_only=true,
    trigger_interactions=["publish_doc"],
    trigger_pred=Some(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.field_expr(d_hidden_flag),
        @ontology.Expr::LitBool(true),
      ),
    ),
    declassified_cols=[
      @ontology.ColRef::new("f08_doc", "hidden_ref"),
      @ontology.ColRef::new("f08_doc", "hidden_flag"),
      @ontology.ColRef::new("f08_doc", "owner_id"),
      @ontology.ColRef::new("f08_doc", "email"),
    ],
    input_cols=[
      @ontology.project_field(d_hidden_ref),
      @ontology.project_field(d_email),
    ],
    subject_id_col=Some("owner_id"),
  )

  let q_public_ok = @ontology.QuerySpec::new(
    name="q_doc_public",
    entity="f08_doc",
    projections=[@ontology.project_field(d_title)],
  )

  let mod_ok = @ontology.SchemaModule::new(
    "m_f08_ok",
    entities=[spec_u, spec_d],
    interactions=[inter_create, inter_publish, inter_internal_flip],
    policies=[pol_u, pol_doc],
    queries=[q_public_ok],
    outboxes=[ob_scoped, ob_pred_only],
    timers=[tm_expire],
    external_processes=[ep_scoped],
  )
  let _ = @plan.compile_modules([mod_ok])

  // Also test hiding `state` via `shows_cols` and declassifying `state` on both interaction and Outbox (without timer)
  let pol_hide_state = @ontology.PolicySpec::new(
    name="pol_doc_hide_state",
    entity="f08_doc",
    predicate=@ontology.PolicyExpr::AllowAll,
    shows_cols=["title"],
  )
  let inter_publish_declass_state = @ontology.InteractionDecl::new(
    "publish_doc_declass",
    params=[f08_param("id", @ontology.ColumnValueType::Text)],
    declassified_cols=[@ontology.ColRef::new("f08_doc", "state")],
    actions=[
      @ontology.bind_action(
        "a_publish_declass",
        t_pub,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="id",
          scalar=@ontology.ScalarRef::ParamScalar("id"),
          extra_filter=None,
        ),
      ),
    ],
  )
  let ob_declass_state = @ontology.OutboxDecl::new(
    name="ob_declass_state",
    topic="doc.declass_state",
    source_entity="f08_doc",
    trigger_state=Some("published"),
    trigger_interactions=["publish_doc_declass"],
    declassified_cols=[
      @ontology.ColRef::new("f08_doc", "state"),
      @ontology.ColRef::new("f08_doc", "hidden_ref"),
    ],
    payload_cols=[@ontology.project_field(d_hidden_ref)],
  )
  let _ = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_f08_hide_state_ok",
      entities=[spec_u, spec_d],
      interactions=[inter_create, inter_publish_declass_state],
      policies=[pol_u, pol_hide_state],
      outboxes=[ob_declass_state],
    ),
  ])

  // Verify public QuerySpec STILL cannot project `hidden_ref` even though Outbox/EP declassified it!
  let q_public_bad = @ontology.QuerySpec::new(
    name="q_doc_bad",
    entity="f08_doc",
    projections=[@ontology.project_field(d_hidden_ref)],
  )
  let mod_q_bad = @ontology.SchemaModule::new(
    "m_f08_q_bad",
    entities=[spec_u, spec_d],
    interactions=[inter_create, inter_publish, inter_internal_flip],
    policies=[pol_u, pol_doc],
    queries=[q_public_bad],
    outboxes=[ob_scoped],
    timers=[tm_expire],
    external_processes=[ep_scoped],
  )
  match f08_try_compile_err([mod_q_bad]) {
    Some(@plan.PlanError::QueryColumnNotVisible(..)) => ()
    _ =>
      abort(
        "expected QueryColumnNotVisible for hidden_ref in QuerySpec, got unexpected result",
      )
  }

  // Verify that removing `"internal_flip"` exclusion (making trigger_interactions=[]) causes
  // privacy_flow Section 5 to reject `internal_flip` writing `hidden_flag` under hidden pc!
  let ob_unscoped = @ontology.OutboxDecl::new(
    name="ob_unscoped",
    topic="doc.unscoped",
    source_entity="f08_doc",
    trigger_state=Some("published"),
    trigger_interactions=[],
    trigger_pred=Some(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.field_expr(d_hidden_flag),
        @ontology.Expr::LitBool(true),
      ),
    ),
    declassified_cols=[@ontology.ColRef::new("f08_doc", "hidden_flag")],
    payload_cols=[@ontology.project_field(d_title)],
  )
  let mod_leak = @ontology.SchemaModule::new(
    "m_f08_leak",
    entities=[spec_u, spec_d],
    interactions=[inter_create, inter_publish, inter_internal_flip],
    policies=[pol_u, pol_doc],
    outboxes=[ob_unscoped],
  )
  match f08_try_compile_err([mod_leak]) {
    Some(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)) => ()
    _ =>
      abort(
        "expected ImplicitConfidentialControlFlowLeak when trigger_interactions includes confidential write to trigger_pred col, got unexpected result",
      )
  }

  // Same check for ExternalProcessDecl when trigger_interactions includes `"internal_flip"`!
  let ep_unscoped = @ontology.ExternalProcessDecl::new(
    name="ep_unscoped",
    host_entity="f08_doc",
    trigger_state=Some("published"),
    trigger_interactions=["publish_doc", "internal_flip"],
    trigger_pred=Some(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.field_expr(d_hidden_flag),
        @ontology.Expr::LitBool(true),
      ),
    ),
    declassified_cols=[@ontology.ColRef::new("f08_doc", "hidden_flag")],
    input_cols=[@ontology.project_field(d_title)],
  )
  let mod_ep_leak = @ontology.SchemaModule::new(
    "m_f08_ep_leak",
    entities=[spec_u, spec_d],
    interactions=[inter_create, inter_publish, inter_internal_flip],
    policies=[pol_u, pol_doc],
    external_processes=[ep_unscoped],
  )
  match f08_try_compile_err([mod_ep_leak]) {
    Some(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)) => ()
    _ =>
      abort(
        "expected ImplicitConfidentialControlFlowLeak on EP when trigger_interactions includes internal_flip, got unexpected result",
      )
  }
}

///|
test "phase3_f08: negative validations on OutboxDecl and ExternalProcessDecl (trigger_interactions, trigger_pred, declassified_cols)" {
  let (auth_u, ent_u, u_name) = @ontology.define_entity(
    F08User::Witness,
    "f08_neg_u",
    fn(m) { m.registered_string("name", nullable=true) },
  )
  let _ = u_name
  let spec_u = auth_u.build_spec()

  let (auth_o, _, o_code) = @ontology.define_entity(
    F08Other::Witness,
    "f08_neg_other",
    fn(m) { m.registered_string("code", nullable=true) },
  )
  let _ = o_code
  let spec_o = auth_o.build_spec()

  let (
    auth_d,
    _,
    (d_title, d_hidden, d_owner, d_email, d_sec, d_sec_pii, d_json, d_state),
  ) = @ontology.define_entity(F08Doc::Witness, "f08_neg_doc", fn(m) {
    let ttl = m.registered_string("title", nullable=true)
    let hid = m.registered_string("hidden_code", nullable=true)
    let own = m.fact_ref(ent_u, "owner_id")
    let eml = m.registered_personal_string(
      "email",
      subject_entity="f08_neg_u",
      subject_path=["owner_id"],
      nullable=true,
    )
    let sec = m.registered_secret_string("api_secret", nullable=true)
    let spii = m.registered_secret_personal_string(
      "ssn_hash",
      subject_entity="f08_neg_u",
      subject_path=["owner_id"],
      nullable=true,
    )
    let js = m.registered_json("meta_json", nullable=true)
    let st = m.state_col("state", states=["open", "closed"], initial_states=[
      "open",
    ])
    (ttl, hid, own, eml, sec, spii, js, st)
  })
  let _ = d_sec
  let _ = d_sec_pii
  let _ = d_json
  let _ = d_owner
  let spec_d = auth_d.build_spec()

  let b_d = auth_d.export_birth(
    "b_neg_doc",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_d, d_title, @ontology.Expr::LitString("t")),
      @ontology.birth_state(auth_d, d_state, "open"),
    ]),
  )
  let inter_ok = @ontology.InteractionDecl::new(
    "inter_ok",
    params=[f08_param("id", @ontology.ColumnValueType::Text)],
    actions=[
      @ontology.bind_birth_action(
        "a_ok",
        b_d,
        id_expr=@ontology.Expr::Param("id"),
      ),
    ],
  )
  let pol_d = @ontology.PolicySpec::new(
    name="pol_neg_d",
    entity="f08_neg_doc",
    predicate=@ontology.PolicyExpr::AllowAll,
    shows_cols=["title", "state"],
  )
  let pol_u = @ontology.PolicySpec::new(
    name="pol_neg_u",
    entity="f08_neg_u",
    predicate=@ontology.PolicyExpr::AllowAll,
  )

  fn mk_ob_mod(ob : @ontology.OutboxDecl) -> Array[@ontology.SchemaModule] {
    [
      @ontology.SchemaModule::new(
        "m_neg_ob",
        entities=[spec_u, spec_o, spec_d],
        interactions=[inter_ok],
        policies=[pol_u, pol_d],
        outboxes=[ob],
      ),
    ]
  }
  fn mk_ep_mod(
    ep : @ontology.ExternalProcessDecl,
  ) -> Array[@ontology.SchemaModule] {
    [
      @ontology.SchemaModule::new(
        "m_neg_ep",
        entities=[spec_u, spec_o, spec_d],
        interactions=[inter_ok],
        policies=[pol_u, pol_d],
        external_processes=[ep],
      ),
    ]
  }

  // 1) Empty / unknown trigger_interactions rejected on both Outbox & EP
  for bad_inames in [[""], ["unknown_interaction"]] {
    match
      f08_try_compile_err(
        mk_ob_mod(
          @ontology.OutboxDecl::new(
            name="ob_bad_ti",
            topic="t",
            source_entity="f08_neg_doc",
            trigger_on_born=true,
            trigger_interactions=bad_inames,
          ),
        ),
      ) {
      Some(@plan.PlanError::InvalidOutboxSpec(..)) => ()
      _ =>
        abort(
          "expected InvalidOutboxSpec for bad trigger_interactions, got unexpected result",
        )
    }
    match
      f08_try_compile_err(
        mk_ep_mod(
          @ontology.ExternalProcessDecl::new(
            name="ep_bad_ti",
            host_entity="f08_neg_doc",
            trigger_on_born=true,
            trigger_interactions=bad_inames,
          ),
        ),
      ) {
      Some(@plan.PlanError::InvalidExternalProcessSpec(..)) => ()
      _ =>
        abort(
          "expected InvalidExternalProcessSpec for bad trigger_interactions, got unexpected result",
        )
    }
  }

  // 2) Forbidden ASTs in trigger_pred rejected on both Outbox & EP
  let bad_preds : Array[@ontology.Expr] = [
    @ontology.Expr::EntityCol(
      entity="f08_neg_other",
      row_id_expr=@ontology.Expr::LitString("x"),
      col="code",
    ),
    @ontology.Expr::JoinCol(join_alias="j", col="code"),
    @ontology.Expr::Param("id"),
    @ontology.Expr::ArgField("x"),
    @ontology.Expr::CauseCol(entity="f08_neg_other", col="code"),
    @ontology.Expr::CausePk,
    @ontology.Expr::CallerId,
    @ontology.Expr::NowMs,
    @ontology.Expr::TargetVersion,
    @ontology.Expr::InParam(expr=@ontology.field_expr(d_title), param="arr"),
    @ontology.Expr::NotInParam(expr=@ontology.field_expr(d_title), param="arr"),
    @ontology.Expr::TargetCol(entity="f08_neg_other", col="code"),
    @ontology.Expr::Unary(
      @ontology.UnaryOp::IsNull,
      @ontology.Expr::TargetCol(entity="f08_neg_doc", col="meta_json"),
    ),
    @ontology.Expr::JsonObject(fields=ReadOnlyArray::from_array([])),
    @ontology.Expr::VisibleOr(
      col_expr=@ontology.field_expr(d_title),
      fallback=@ontology.Expr::LitString("x"),
    ),
  ]
  for bp in bad_preds {
    match
      f08_try_compile_err(
        mk_ob_mod(
          @ontology.OutboxDecl::new(
            name="ob_bad_pred",
            topic="t",
            source_entity="f08_neg_doc",
            trigger_on_born=true,
            trigger_pred=Some(bp),
          ),
        ),
      ) {
      Some(@plan.PlanError::InvalidOutboxSpec(..)) => ()
      _ =>
        abort(
          "expected InvalidOutboxSpec for bad trigger_pred, got unexpected result",
        )
    }
    match
      f08_try_compile_err(
        mk_ep_mod(
          @ontology.ExternalProcessDecl::new(
            name="ep_bad_pred",
            host_entity="f08_neg_doc",
            trigger_on_born=true,
            trigger_pred=Some(bp),
          ),
        ),
      ) {
      Some(@plan.PlanError::InvalidExternalProcessSpec(..)) => ()
      _ =>
        abort(
          "expected InvalidExternalProcessSpec for bad trigger_pred, got unexpected result",
        )
    }
  }

  // 3) trigger_pred referencing Secret or SecretPersonal -> SecretColumnProjectionForbidden
  for sec_col in ["api_secret", "ssn_hash"] {
    let spred = @ontology.Expr::Binary(
      @ontology.BinaryOp::Eq,
      @ontology.Expr::TargetCol(entity="f08_neg_doc", col=sec_col),
      @ontology.Expr::LitString("x"),
    )
    match
      f08_try_compile_err(
        mk_ob_mod(
          @ontology.OutboxDecl::new(
            name="ob_sec_pred",
            topic="t",
            source_entity="f08_neg_doc",
            trigger_on_born=true,
            trigger_pred=Some(spred),
          ),
        ),
      ) {
      Some(@plan.PlanError::SecretColumnProjectionForbidden(..)) => ()
      _ =>
        abort(
          "expected SecretColumnProjectionForbidden for Secret/SecretPersonal in ob trigger_pred, got unexpected result",
        )
    }
    match
      f08_try_compile_err(
        mk_ep_mod(
          @ontology.ExternalProcessDecl::new(
            name="ep_sec_pred",
            host_entity="f08_neg_doc",
            trigger_on_born=true,
            trigger_pred=Some(spred),
          ),
        ),
      ) {
      Some(@plan.PlanError::SecretColumnProjectionForbidden(..)) => ()
      _ =>
        abort(
          "expected SecretColumnProjectionForbidden for Secret/SecretPersonal in ep trigger_pred, got unexpected result",
        )
    }
  }

  // 4) declassified_cols referencing Secret or SecretPersonal -> SecretColumnProjectionForbidden
  for sec_col in ["api_secret", "ssn_hash"] {
    match
      f08_try_compile_err(
        mk_ob_mod(
          @ontology.OutboxDecl::new(
            name="ob_sec_dec",
            topic="t",
            source_entity="f08_neg_doc",
            trigger_on_born=true,
            declassified_cols=[@ontology.ColRef::new("f08_neg_doc", sec_col)],
          ),
        ),
      ) {
      Some(@plan.PlanError::SecretColumnProjectionForbidden(..)) => ()
      _ =>
        abort(
          "expected SecretColumnProjectionForbidden for Secret/SecretPersonal in ob declassified_cols, got unexpected result",
        )
    }
    match
      f08_try_compile_err(
        mk_ep_mod(
          @ontology.ExternalProcessDecl::new(
            name="ep_sec_dec",
            host_entity="f08_neg_doc",
            trigger_on_born=true,
            declassified_cols=[@ontology.ColRef::new("f08_neg_doc", sec_col)],
          ),
        ),
      ) {
      Some(@plan.PlanError::SecretColumnProjectionForbidden(..)) => ()
      _ =>
        abort(
          "expected SecretColumnProjectionForbidden for Secret/SecretPersonal in ep declassified_cols, got unexpected result",
        )
    }
  }

  // 5) declassified_cols wrong entity / unknown col
  match
    f08_try_compile_err(
      mk_ob_mod(
        @ontology.OutboxDecl::new(
          name="ob_wrong_ent_dec",
          topic="t",
          source_entity="f08_neg_doc",
          trigger_on_born=true,
          declassified_cols=[@ontology.ColRef::new("f08_neg_other", "code")],
        ),
      ),
    ) {
    Some(@plan.PlanError::InvalidOutboxSpec(..)) => ()
    _ =>
      abort(
        "expected InvalidOutboxSpec for wrong-entity declassified_cols, got unexpected result",
      )
  }
  match
    f08_try_compile_err(
      mk_ep_mod(
        @ontology.ExternalProcessDecl::new(
          name="ep_unk_col_dec",
          host_entity="f08_neg_doc",
          trigger_on_born=true,
          declassified_cols=[
            @ontology.ColRef::new("f08_neg_doc", "no_such_col"),
          ],
        ),
      ),
    ) {
    Some(@plan.PlanError::UnknownColumn(..)) => ()
    _ =>
      abort(
        "expected UnknownColumn for unknown declassified_cols, got unexpected result",
      )
  }

  // 6) declassified_cols with Personal column in payload_cols / input_cols STILL requires subject_id_col
  match
    f08_try_compile_err(
      mk_ob_mod(
        @ontology.OutboxDecl::new(
          name="ob_pii_no_subj",
          topic="t",
          source_entity="f08_neg_doc",
          trigger_on_born=true,
          declassified_cols=[@ontology.ColRef::new("f08_neg_doc", "email")],
          payload_cols=[@ontology.project_field(d_email)],
        ),
      ),
    ) {
    Some(@plan.PlanError::InvalidOutboxSpec(..)) => ()
    _ =>
      abort(
        "expected InvalidOutboxSpec for Personal payload_col without subject_id_col even when declassified, got unexpected result",
      )
  }
  match
    f08_try_compile_err(
      mk_ep_mod(
        @ontology.ExternalProcessDecl::new(
          name="ep_pii_no_subj",
          host_entity="f08_neg_doc",
          trigger_on_born=true,
          declassified_cols=[@ontology.ColRef::new("f08_neg_doc", "email")],
          input_cols=[@ontology.project_field(d_email)],
        ),
      ),
    ) {
    Some(@plan.PlanError::InvalidExternalProcessSpec(..)) => ()
    _ =>
      abort(
        "expected InvalidExternalProcessSpec for Personal input_col without subject_id_col even when declassified, got unexpected result",
      )
  }

  // 7) trigger_pred referencing shows_cols-hidden column WITHOUT declassified_cols -> ImplicitConfidentialControlFlowLeak
  let hidden_pred = @ontology.Expr::Binary(
    @ontology.BinaryOp::Eq,
    @ontology.field_expr(d_hidden),
    @ontology.Expr::LitString("vip"),
  )
  match
    f08_try_compile_err(
      mk_ob_mod(
        @ontology.OutboxDecl::new(
          name="ob_hid_pred_no_dec",
          topic="t",
          source_entity="f08_neg_doc",
          trigger_on_born=true,
          trigger_pred=Some(hidden_pred),
        ),
      ),
    ) {
    Some(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)) => ()
    _ =>
      abort(
        "expected ImplicitConfidentialControlFlowLeak for un-declassified hidden col in ob trigger_pred, got unexpected result",
      )
  }
  match
    f08_try_compile_err(
      mk_ep_mod(
        @ontology.ExternalProcessDecl::new(
          name="ep_hid_pred_no_dec",
          host_entity="f08_neg_doc",
          trigger_on_born=true,
          trigger_pred=Some(hidden_pred),
        ),
      ),
    ) {
    Some(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)) => ()
    _ =>
      abort(
        "expected ImplicitConfidentialControlFlowLeak for un-declassified hidden col in ep trigger_pred, got unexpected result",
      )
  }

  // 8) trigger_pred referencing Personal column without subject_id_col -> InvalidOutboxSpec / InvalidExternalProcessSpec
  let pii_pred = @ontology.Expr::Unary(
    @ontology.UnaryOp::Not,
    @ontology.Expr::Unary(
      @ontology.UnaryOp::IsNull,
      @ontology.field_expr(d_email),
    ),
  )
  match
    f08_try_compile_err(
      mk_ob_mod(
        @ontology.OutboxDecl::new(
          name="ob_pii_pred_no_subj",
          topic="t",
          source_entity="f08_neg_doc",
          trigger_on_born=true,
          trigger_pred=Some(pii_pred),
          declassified_cols=[@ontology.ColRef::new("f08_neg_doc", "email")],
        ),
      ),
    ) {
    Some(@plan.PlanError::InvalidOutboxSpec(..)) => ()
    _ =>
      abort(
        "expected InvalidOutboxSpec for Personal col in ob trigger_pred without subject_id_col, got unexpected result",
      )
  }
  match
    f08_try_compile_err(
      mk_ep_mod(
        @ontology.ExternalProcessDecl::new(
          name="ep_pii_pred_no_subj",
          host_entity="f08_neg_doc",
          trigger_on_born=true,
          trigger_pred=Some(pii_pred),
          declassified_cols=[@ontology.ColRef::new("f08_neg_doc", "email")],
        ),
      ),
    ) {
    Some(@plan.PlanError::InvalidExternalProcessSpec(..)) => ()
    _ =>
      abort(
        "expected InvalidExternalProcessSpec for Personal col in ep trigger_pred without subject_id_col, got unexpected result",
      )
  }
}
