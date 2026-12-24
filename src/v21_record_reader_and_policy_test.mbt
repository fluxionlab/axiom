///|
#derive(Eq, Debug)
priv struct RecordReaderProbeSummary {
  one_name : String?
  records_count : Int32
  page_count : Int32
  page_total : Int64?
  relations_count : Int32
  total_count : Int64
  agg_sum : Int64
  global_val : Int64?
  now_ms : Int64
}

///|
async fn[R : @axiom.RecordReader] probe_record_reader_generic(
  reader : R,
  target_id : String,
) -> RecordReaderProbeSummary raise @axiom.RuntimeError {
  let one = reader.find_one(
    "LedgerAccount",
    @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(target_id)),
    query=@axiom.AttributeQuery::All,
  )
  let one_via_helper = @axiom.read_one(
    reader,
    "LedgerAccount",
    @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(target_id)),
  )
  if one != one_via_helper {
    raise @axiom.RuntimeError::Unsupported("read_one diverged from find_one")
  }
  let one_name = match one {
    Some(r) =>
      match r.get("name") {
        Some(@axiom.SqlValue::Text(s)) => Some(s)
        _ => None
      }
    None => None
  }

  let recs = reader.find_records(
    "LedgerAccount",
    match_exp=@axiom.MatchExp::All,
    query=@axiom.AttributeQuery::All,
  )
  let recs_via_helper = @axiom.read_records(reader, "LedgerAccount")
  if recs.length() != recs_via_helper.length() {
    raise @axiom.RuntimeError::Unsupported(
      "read_records diverged from find_records",
    )
  }

  let page = reader.find_page(
    "LedgerAccount",
    match_exp=@axiom.MatchExp::All,
    query=@axiom.AttributeQuery::All,
    order_by=[@axiom.OrderBy::asc("name")],
    page=@axiom.PageRequest::Offset(limit=2, offset=0),
    include_total=true,
  )
  let page_via_helper = @axiom.read_page(
    reader,
    "LedgerAccount",
    order_by=[@axiom.OrderBy::asc("name")],
    page=@axiom.PageRequest::Offset(limit=2, offset=0),
    include_total=true,
  )
  if page.items.length() != page_via_helper.items.length() ||
    page.total_count != page_via_helper.total_count {
    raise @axiom.RuntimeError::Unsupported("read_page diverged from find_page")
  }

  let rels = reader.find_relations(
    "AccountTag",
    source_id=Some(target_id),
    target_id=None,
  )
  let rels_via_helper = @axiom.read_relations(
    reader,
    "AccountTag",
    source_id=Some(target_id),
  )
  if rels.length() != rels_via_helper.length() {
    raise @axiom.RuntimeError::Unsupported(
      "read_relations diverged from find_relations",
    )
  }

  let total_count = reader.count(
    "LedgerAccount",
    match_exp=@axiom.MatchExp::All,
  )
  let count_via_helper = @axiom.read_count(reader, "LedgerAccount")
  if total_count != count_via_helper {
    raise @axiom.RuntimeError::Unsupported("read_count diverged from count")
  }

  let agg_rows = reader.aggregate(
    "LedgerAccount",
    @axiom.AggregateRequest::new(metrics=[
      @axiom.AggregateMetric::sum("total_balance", "balance"),
    ]),
  )
  let agg_sum = if agg_rows.length() > 0 {
    match agg_rows[0].metrics.get("total_balance") {
      Some(@axiom.SqlValue::Int(v)) => v
      _ => -1L
    }
  } else {
    -1L
  }

  let global_val = match reader.get_global_value("total_accounts") {
    Some(@axiom.SqlValue::Int(v)) => Some(v)
    _ => None
  }

  {
    one_name,
    records_count: recs.length(),
    page_count: page.items.length(),
    page_total: page.total_count,
    relations_count: rels.length(),
    total_count,
    agg_sum,
    global_val,
    now_ms: reader.now_ms(),
  }
}

///|
async fn probe_record_reader_dyn(
  reader : &@axiom.RecordReader,
  target_id : String,
) -> RecordReaderProbeSummary raise @axiom.RuntimeError {
  let one = reader.find_one(
    "LedgerAccount",
    @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(target_id)),
    query=@axiom.AttributeQuery::All,
  )
  let one_name = match one {
    Some(r) =>
      match r.get("name") {
        Some(@axiom.SqlValue::Text(s)) => Some(s)
        _ => None
      }
    None => None
  }
  let recs = reader.find_records(
    "LedgerAccount",
    match_exp=@axiom.MatchExp::All,
    query=@axiom.AttributeQuery::All,
  )
  let page = reader.find_page(
    "LedgerAccount",
    match_exp=@axiom.MatchExp::All,
    query=@axiom.AttributeQuery::All,
    order_by=[@axiom.OrderBy::asc("name")],
    page=@axiom.PageRequest::Offset(limit=2, offset=0),
    include_total=true,
  )
  let rels = reader.find_relations(
    "AccountTag",
    source_id=Some(target_id),
    target_id=None,
  )
  let total_count = reader.count(
    "LedgerAccount",
    match_exp=@axiom.MatchExp::All,
  )
  let agg_rows = reader.aggregate(
    "LedgerAccount",
    @axiom.AggregateRequest::new(metrics=[
      @axiom.AggregateMetric::sum("total_balance", "balance"),
    ]),
  )
  let agg_sum = if agg_rows.length() > 0 {
    match agg_rows[0].metrics.get("total_balance") {
      Some(@axiom.SqlValue::Int(v)) => v
      _ => -1L
    }
  } else {
    -1L
  }
  let global_val = match reader.get_global_value("total_accounts") {
    Some(@axiom.SqlValue::Int(v)) => Some(v)
    _ => None
  }
  {
    one_name,
    records_count: recs.length(),
    page_count: page.items.length(),
    page_total: page.total_count,
    relations_count: rels.length(),
    total_count,
    agg_sum,
    global_val,
    now_ms: reader.now_ms(),
  }
}

///|
async fn run_record_reader_all_8_types_suite(
  driver : &@axiom.DatabaseDriver,
) -> Unit {
  let clock = @axiom.ManualClock::new(initial_ms=1700000123456L)
  let account = @axiom.Entity::new("LedgerAccount", properties=[
    @axiom.Property::string("name"),
    @axiom.Property::int("balance"),
  ])
  let tag = @axiom.Entity::new("Tag", properties=[
    @axiom.Property::string("label"),
  ])
  let rel = @axiom.Relation::new(
    name=Some("AccountTag"),
    source="LedgerAccount",
    source_property="tags",
    target="Tag",
    target_property="accounts",
    cardinality=@axiom.Cardinality::ManyToMany,
  )
  let total_accounts_dict = @axiom.RealDictionary::new(
    "total_accounts",
    @axiom.ScalarType::Int,
    computation=Some(
      @axiom.ComputationSpec::Count(
        @axiom.CountSpec::new(record_name="LedgerAccount"),
      ),
    ),
  )
  let probe_interaction = @axiom.Interaction::new(
    name="probe_readers",
    action=@axiom.Action::new("probe_readers"),
    visibility=@axiom.InteractionVisibility::Protected,
    conditions=Some(
      @axiom.Conditions::single(
        @axiom.Condition::new(
          "cond_reader_probe",
          handler_name=Some("cond_reader_probe"),
        ),
      ),
    ),
  )
  let open_account = @axiom.Interaction::new(
    name="open_account",
    action=@axiom.Action::new("open_account", kind=@axiom.ActionKind::Create),
    visibility=@axiom.InteractionVisibility::Public,
  )
  let side_effect = @axiom.RecordMutationSideEffect::new(
    name="account_created_se",
    record_name="LedgerAccount",
    handler_name="account_created_se",
    mutation_types=[@axiom.MutationEventKind::Create],
  )

  let schema = @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "m_record_reader",
      entities=[account, tag],
      relations=[rel],
      dictionaries=[total_accounts_dict],
      interactions=[probe_interaction, open_account],
      side_effects=[side_effect],
    ),
  ])

  let rt = @axiom.new_managed_controller(schema, driver, clock~)
  let ctrl = rt.controller

  let summaries_generic : Map[String, RecordReaderProbeSummary] = Map([])
  let summaries_dyn : Map[String, RecordReaderProbeSummary] = Map([])
  let mut saw_nested_in_cond = false
  let mut saw_nested_in_action = false
  let mut saw_nested_in_after = false

  ctrl.register_condition("cond_reader_probe", async fn(cctx) {
    let tid = match cctx.interaction_ctx.payload.get("target_id") {
      Some(@axiom.SqlValue::Text(s)) => s
      _ => ""
    }
    summaries_generic.set(
      "ConditionCheckContext",
      probe_record_reader_generic(cctx, tid),
    )
    summaries_dyn.set(
      "ConditionCheckContext",
      probe_record_reader_dyn((cctx : &@axiom.RecordReader), tid),
    )
    // Verify NestedDispatch redline stays enforced
    try {
      let _ = cctx.dispatch("probe_readers", @axiom.InteractionContext::new())
    } catch {
      @axiom.RuntimeError::NestedDispatch(..) => saw_nested_in_cond = true
      err => raise err
    }
    true
  })

  ctrl.register_action("probe_readers", async fn(wctx, ictx) {
    let tid = match ictx.payload.get("target_id") {
      Some(@axiom.SqlValue::Text(s)) => s
      _ => ""
    }
    let _ = wctx.create_fact(
      "LedgerAccount",
      Map([
        ("id", @axiom.SqlValue::Text("acc_3")),
        ("name", @axiom.SqlValue::Text("Charlie")),
        ("balance", @axiom.SqlValue::Int(300L)),
      ]),
    )
    // ActionWriteContext observes read-your-own-writes (3 accounts, sum 600)
    summaries_generic.set(
      "ActionWriteContext",
      probe_record_reader_generic(wctx, tid),
    )
    summaries_dyn.set(
      "ActionWriteContext",
      probe_record_reader_dyn((wctx : &@axiom.RecordReader), tid),
    )
    // Verify NestedDispatch redline stays enforced
    try {
      let _ = wctx.dispatch("probe_readers", @axiom.InteractionContext::new())
    } catch {
      @axiom.RuntimeError::NestedDispatch(..) => saw_nested_in_action = true
      err => raise err
    }
  })

  ctrl.register_action("open_account", async fn(wctx, _ictx) {
    let _ = wctx.create_fact(
      "LedgerAccount",
      Map([
        ("id", @axiom.SqlValue::Text("acc_4")),
        ("name", @axiom.SqlValue::Text("Dave")),
        ("balance", @axiom.SqlValue::Int(400L)),
      ]),
    )
  })

  ctrl.register_after_dispatch("probe_readers", async fn(actx) {
    let tid = match actx.interaction_ctx.payload.get("target_id") {
      Some(@axiom.SqlValue::Text(s)) => s
      _ => ""
    }
    summaries_generic.set(
      "AfterDispatchContext",
      probe_record_reader_generic(actx, tid),
    )
    summaries_dyn.set(
      "AfterDispatchContext",
      probe_record_reader_dyn((actx : &@axiom.RecordReader), tid),
    )
    // Verify NestedDispatch redline stays enforced
    try {
      let _ = actx.dispatch("probe_readers", @axiom.InteractionContext::new())
    } catch {
      @axiom.RuntimeError::NestedDispatch(..) => saw_nested_in_after = true
      err => raise err
    }
    Map([])
  })

  ctrl.register_post_commit("probe_readers", async fn(pctx) {
    let tid = match pctx.interaction_ctx.payload.get("target_id") {
      Some(@axiom.SqlValue::Text(s)) => s
      _ => ""
    }
    summaries_generic.set(
      "PostCommitContext",
      probe_record_reader_generic(pctx, tid),
    )
    summaries_dyn.set(
      "PostCommitContext",
      probe_record_reader_dyn((pctx : &@axiom.RecordReader), tid),
    )
    None
  })

  ctrl.register_side_effect_handler("account_created_se", async fn(sctx, _ev) {
    summaries_generic.set(
      "SideEffectContext",
      probe_record_reader_generic(sctx, "acc_1"),
    )
    summaries_dyn.set(
      "SideEffectContext",
      probe_record_reader_dyn((sctx : &@axiom.RecordReader), "acc_1"),
    )
    None
  })

  rt.setup()

  // Seed initial 2 accounts + 1 tag + 1 relation
  let _ = rt.controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "LedgerAccount",
      Map([
        ("id", @axiom.SqlValue::Text("acc_1")),
        ("name", @axiom.SqlValue::Text("Alice")),
        ("balance", @axiom.SqlValue::Int(100L)),
      ]),
    )
  let _ = rt.controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "LedgerAccount",
      Map([
        ("id", @axiom.SqlValue::Text("acc_2")),
        ("name", @axiom.SqlValue::Text("Bob")),
        ("balance", @axiom.SqlValue::Int(200L)),
      ]),
    )
  let _ = rt.controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Tag",
      Map([
        ("id", @axiom.SqlValue::Text("tag_vip")),
        ("label", @axiom.SqlValue::Text("VIP")),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation("AccountTag", "acc_1", "tag_vip")

  // 1 & 2. Probe Controller and ManagedRuntime before dispatch (2 accounts, sum 300)
  let pre_expected : RecordReaderProbeSummary = {
    one_name: Some("Alice"),
    records_count: 2,
    page_count: 2,
    page_total: Some(2L),
    relations_count: 1,
    total_count: 2L,
    agg_sum: 300L,
    global_val: Some(2L),
    now_ms: 1700000123456L,
  }
  assert_eq(probe_record_reader_generic(ctrl, "acc_1"), pre_expected)
  assert_eq(
    probe_record_reader_dyn((ctrl : &@axiom.RecordReader), "acc_1"),
    pre_expected,
  )
  assert_eq(probe_record_reader_generic(rt, "acc_1"), pre_expected)
  assert_eq(
    probe_record_reader_dyn((rt : &@axiom.RecordReader), "acc_1"),
    pre_expected,
  )

  // Verify newly added ManagedRuntime inherent methods with optional defaults
  assert_eq(rt.now_ms(), 1700000123456L)
  assert_eq(rt.find_records("LedgerAccount").length(), 2)
  assert_eq(
    rt.find_page(
      "LedgerAccount",
      page=@axiom.PageRequest::Offset(limit=1, offset=0),
      include_total=true,
    ).total_count,
    Some(2L),
  )
  assert_eq(
    rt.find_relations("AccountTag", source_id=Some("acc_1")).length(),
    1,
  )
  assert_eq(
    rt
    .aggregate(
      "LedgerAccount",
      @axiom.AggregateRequest::new(metrics=[
        @axiom.AggregateMetric::count_all(alias_name="n"),
      ]),
    )
    .length(),
    1,
  )
  assert_eq(
    rt.get_global_value("total_accounts"),
    Some(@axiom.SqlValue::Int(2L)),
  )

  // 3-7. Dispatch triggers ConditionCheckContext, ActionWriteContext, AfterDispatchContext,
  // SideEffectContext, PostCommitContext
  let _ = rt.dispatch(
    "probe_readers",
    @axiom.InteractionContext::new(
      payload=Map([("target_id", @axiom.SqlValue::Text("acc_1"))]),
    ),
  )

  // ConditionCheckContext ran before acc_3 insert
  assert_eq(summaries_generic.get("ConditionCheckContext"), Some(pre_expected))
  assert_eq(summaries_dyn.get("ConditionCheckContext"), Some(pre_expected))

  // ActionWriteContext ran after acc_3 insert, BEFORE scheduler recomputes global dict total_accounts (still 2)
  let action_expected : RecordReaderProbeSummary = {
    one_name: Some("Alice"),
    records_count: 3,
    page_count: 2,
    page_total: Some(3L),
    relations_count: 1,
    total_count: 3L,
    agg_sum: 600L,
    global_val: Some(2L),
    now_ms: 1700000123456L,
  }
  assert_eq(summaries_generic.get("ActionWriteContext"), Some(action_expected))
  assert_eq(summaries_dyn.get("ActionWriteContext"), Some(action_expected))

  // AfterDispatchContext, SideEffectContext, PostCommitContext run AFTER scheduler updates total_accounts = 3
  let post_expected : RecordReaderProbeSummary = {
    one_name: Some("Alice"),
    records_count: 3,
    page_count: 2,
    page_total: Some(3L),
    relations_count: 1,
    total_count: 3L,
    agg_sum: 600L,
    global_val: Some(3L),
    now_ms: 1700000123456L,
  }
  assert_eq(summaries_generic.get("AfterDispatchContext"), Some(post_expected))
  assert_eq(summaries_dyn.get("AfterDispatchContext"), Some(post_expected))
  assert_eq(summaries_generic.get("SideEffectContext"), Some(post_expected))
  assert_eq(summaries_dyn.get("SideEffectContext"), Some(post_expected))
  assert_eq(summaries_generic.get("PostCommitContext"), Some(post_expected))
  assert_eq(summaries_dyn.get("PostCommitContext"), Some(post_expected))

  // 8. Probe BusinessTransactionScope (including newly added inherent now_ms + read-your-own-writes)
  clock.advance(5000L)
  let bt_res : @axiom.BusinessTransactionResult[Unit] = ctrl.run_in_business_transaction(
    @axiom.BusinessTransactionOptions::new(name="bt_reader_probe"),
    async fn(bt) -> Unit {
      assert_eq(bt.now_ms(), 1700000128456L)
      let _ = bt.dispatch("open_account", @axiom.InteractionContext::new())
      summaries_generic.set(
        "BusinessTransactionScope",
        probe_record_reader_generic(bt, "acc_1"),
      )
      summaries_dyn.set(
        "BusinessTransactionScope",
        probe_record_reader_dyn((bt : &@axiom.RecordReader), "acc_1"),
      )
    },
  )
  let _ = bt_res
  let bt_expected : RecordReaderProbeSummary = {
    one_name: Some("Alice"),
    records_count: 4,
    page_count: 2,
    page_total: Some(4L),
    relations_count: 1,
    total_count: 4L,
    agg_sum: 1000L,
    global_val: Some(4L),
    now_ms: 1700000128456L,
  }
  assert_eq(
    summaries_generic.get("BusinessTransactionScope"),
    Some(bt_expected),
  )
  assert_eq(summaries_dyn.get("BusinessTransactionScope"), Some(bt_expected))

  // Verify Controller and ManagedRuntime reflect committed state and advanced clock too
  assert_eq(probe_record_reader_generic(ctrl, "acc_1"), bt_expected)
  assert_eq(probe_record_reader_generic(rt, "acc_1"), bt_expected)
  assert_eq(
    probe_record_reader_dyn((ctrl : &@axiom.RecordReader), "acc_1"),
    bt_expected,
  )
  assert_eq(
    probe_record_reader_dyn((rt : &@axiom.RecordReader), "acc_1"),
    bt_expected,
  )

  // Verify NestedDispatch architecture redline stayed intact
  assert_true(saw_nested_in_cond)
  assert_true(saw_nested_in_action)
  assert_true(saw_nested_in_after)
}

///|
async fn run_policy_decision_and_action_rejected_suite(
  driver : &@axiom.DatabaseDriver,
) -> Unit {
  let secret_tok = "tok_live_top_secret_987654"
  let secret_ssn = "SSN-999-88-7777"
  let account = @axiom.Entity::new("VaultWallet", properties=[
    @axiom.Property::string("owner_id"),
    @axiom.Property::int("balance"),
    @axiom.Property::string(
      "api_token",
      sensitivity=@axiom.FieldSensitivity::Secret,
    ),
    @axiom.Property::string(
      "national_id",
      sensitivity=@axiom.FieldSensitivity::SecretPii(
        subject_kind="User",
        subject_key_path="owner_id",
      ),
    ),
  ])
  let transfer_log = @axiom.Entity::new("TransferLog", properties=[
    @axiom.Property::string("wallet_id"),
    @axiom.Property::int("amount"),
  ])

  let pred_coded_inter = @axiom.Interaction::new(
    name="pred_coded",
    action=@axiom.Action::new("pred_coded"),
    visibility=@axiom.InteractionVisibility::Protected,
    conditions=Some(
      @axiom.Conditions::single(
        @axiom.Condition::new(
          "must_be_admin",
          predicate=Some(
            @axiom.BoolExp::atom(
              "role",
              @axiom.MatchOp::eq(Json::string("admin")),
            ),
          ),
          violation_code=Some("ROLE_ADMIN_REQUIRED"),
        ),
      ),
    ),
  )

  let legacy_bool_inter = @axiom.Interaction::new(
    name="legacy_bool_guard",
    action=@axiom.Action::new("legacy_bool_guard"),
    visibility=@axiom.InteractionVisibility::Protected,
    conditions=Some(
      @axiom.Conditions::single(
        @axiom.Condition::new(
          "legacy_check",
          handler_name=Some("h_legacy"),
          violation_code=Some("LEGACY_DENIED_CODE"),
        ),
      ),
    ),
  )

  let policy_write_inter = @axiom.Interaction::new(
    name="policy_debit",
    action=@axiom.Action::new("policy_debit"),
    visibility=@axiom.InteractionVisibility::Protected,
    payload=Some(
      @axiom.Payload::new([
        @axiom.PayloadItem::new(
          "wallet_id",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::String),
        ),
        @axiom.PayloadItem::new(
          "amount",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::Int),
        ),
        @axiom.PayloadItem::new(
          "api_token",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::String),
          sensitivity=@axiom.FieldSensitivity::Secret,
        ),
      ]),
    ),
    conditions=Some(
      @axiom.Conditions::single(
        @axiom.Condition::new(
          "quota_policy",
          handler_name=Some("h_quota_policy"),
          violation_code=Some("FALLBACK_QUOTA_CODE"),
        ),
      ),
    ),
  )

  let policy_get_inter = @axiom.Interaction::new(
    name="policy_get_wallets",
    action=@axiom.Action::new("policy_get_wallets", kind=@axiom.ActionKind::Get),
    visibility=@axiom.InteractionVisibility::Protected,
    data=Some(@axiom.Data::new("VaultWallet")),
    conditions=Some(
      @axiom.Conditions::single(
        @axiom.Condition::new(
          "get_policy",
          handler_name=Some("h_get_policy"),
          violation_code=Some("GET_DENIED"),
        ),
      ),
    ),
  )

  let combo_and_inter = @axiom.Interaction::new(
    name="combo_and",
    action=@axiom.Action::new("combo_and"),
    visibility=@axiom.InteractionVisibility::Protected,
    conditions=Some(
      @axiom.Conditions::and_(
        @axiom.Conditions::single(
          @axiom.Condition::new("and_left", handler_name=Some("h_and_left")),
        ),
        @axiom.Conditions::single(
          @axiom.Condition::new("and_right", handler_name=Some("h_and_right")),
        ),
      ),
    ),
  )

  let combo_or_inter = @axiom.Interaction::new(
    name="combo_or",
    action=@axiom.Action::new("combo_or"),
    visibility=@axiom.InteractionVisibility::Protected,
    conditions=Some(
      @axiom.Conditions::or_(
        @axiom.Conditions::single(
          @axiom.Condition::new("or_left", handler_name=Some("h_or_left")),
        ),
        @axiom.Conditions::single(
          @axiom.Condition::new("or_right", handler_name=Some("h_or_right")),
        ),
      ),
    ),
  )

  let combo_not_inter = @axiom.Interaction::new(
    name="combo_not",
    action=@axiom.Action::new("combo_not"),
    visibility=@axiom.InteractionVisibility::Protected,
    conditions=Some(
      @axiom.Conditions::not_(
        @axiom.Conditions::single(
          @axiom.Condition::new(
            "is_suspended",
            handler_name=Some("h_is_suspended"),
            violation_code=Some("ACCOUNT_SUSPENDED"),
          ),
        ),
      ),
    ),
  )

  let action_reject_inter = @axiom.Interaction::public(
    name="debit_with_reject",
    action=@axiom.Action::new("debit_with_reject"),
    payload=Some(
      @axiom.Payload::new([
        @axiom.PayloadItem::new(
          "wallet_id",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::String),
        ),
        @axiom.PayloadItem::new(
          "amount",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::Int),
        ),
        @axiom.PayloadItem::new(
          "api_token",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::String),
          sensitivity=@axiom.FieldSensitivity::Secret,
        ),
      ]),
    ),
  )

  let log_transfer_inter = @axiom.Interaction::new(
    name="log_transfer",
    action=@axiom.Action::new("log_transfer"),
    visibility=@axiom.InteractionVisibility::Public,
    payload=Some(
      @axiom.Payload::new([
        @axiom.PayloadItem::new(
          "wallet_id",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::String),
        ),
        @axiom.PayloadItem::new(
          "amount",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::Int),
        ),
      ]),
    ),
  )

  let snapshot_policy_inter = @axiom.Interaction::new(
    name="snapshot_policy_check",
    action=@axiom.Action::new("snapshot_policy_check"),
    visibility=@axiom.InteractionVisibility::Protected,
    admission_snapshot=Some(
      @axiom.AdmissionSnapshot::new([
        @axiom.AdmissionLockMode::RecordLock(
          record_name="VaultWallet",
          id_path="payload.wallet_id",
          attribute_query=[],
        ),
      ]),
    ),
    conditions=Some(
      @axiom.Conditions::single(
        @axiom.Condition::new(
          "snap_secret_guard",
          handler_name=Some("h_snap_secret_guard"),
        ),
      ),
    ),
  )

  let schema = @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "m_policy_reject",
      entities=[account, transfer_log],
      interactions=[
        pred_coded_inter, legacy_bool_inter, policy_write_inter, policy_get_inter,
        combo_and_inter, combo_or_inter, combo_not_inter, action_reject_inter, snapshot_policy_inter,
        log_transfer_inter,
      ],
    ),
  ])

  let rt = @axiom.new_managed_controller(schema, driver)
  let ctrl = rt.controller

  let mut and_right_calls = 0
  let mut or_right_allow = true
  let mut suspended_allow = false

  ctrl.register_policy_condition("h_snap_secret_guard", fn(cctx) {
    let locked = cctx.get_locked_record("VaultWallet", "w1").unwrap()
    let snap_tok = match locked.get("api_token") {
      Some(@axiom.SqlValue::Text(s)) => s
      _ => ""
    }
    @axiom.PolicyDecision::Deny(
      code="SNAP_DENIED",
      status_hint=Some(403),
      reason="locked wallet tok=" + snap_tok,
      params=Some(Map([("snapshot_info", Json::string("tok=" + snap_tok))])),
    )
  })

  ctrl.register_condition("h_legacy", fn(cctx) {
    match cctx.interaction_ctx.payload.get("ok") {
      Some(@axiom.SqlValue::Bool(b)) => b
      _ => false
    }
  })

  ctrl.register_policy_condition("h_quota_policy", async fn(cctx) {
    let mode = match cctx.interaction_ctx.payload.get("mode") {
      Some(@axiom.SqlValue::Text(s)) => s
      _ => "deny"
    }
    if mode == "allow" {
      return @axiom.PolicyDecision::Allow
    }
    if mode == "fallback_code" {
      return @axiom.PolicyDecision::deny(
        code="",
        reason="fallback to condition violation_code",
        status_hint=Some(429),
      )
    }
    if mode == "leak_secret" {
      let w = cctx
        .find_one(
          "VaultWallet",
          @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("w1")),
        )
        .unwrap()
      let db_tok = match w.get("api_token") {
        Some(@axiom.SqlValue::Text(s)) => s
        _ => ""
      }
      let db_ssn = match w.get("national_id") {
        Some(@axiom.SqlValue::Text(s)) => s
        _ => ""
      }
      let nested : Map[String, Json] = Map([
        ("api_token", Json::string(db_tok)),
        ("note", Json::string("owner ssn=" + db_ssn + " tok=" + db_tok)),
      ])
      let params : Map[String, Json] = Map([
        ("requested_units", Json::number(500.0)),
        ("api_token", Json::string(db_tok)),
        ("national_id", Json::string(db_ssn)),
        ("detail", Json::object(nested)),
        (
          "items",
          Json::array([Json::string("leak:" + db_tok), Json::number(42.0)]),
        ),
      ])
      return @axiom.PolicyDecision::Deny(
        code="SECRET_DENY_" + db_tok,
        status_hint=Some(403),
        reason="denied for tok=" + db_tok + " ssn=" + db_ssn,
        params=Some(params),
      )
    }
    @axiom.PolicyDecision::Deny(
      code="QUOTA_EXCEEDED",
      status_hint=Some(402),
      reason="insufficient credit quota",
      params=Some(
        Map([
          ("required", Json::number(100.0)),
          ("available", Json::number(25.0)),
        ]),
      ),
    )
  })

  ctrl.register_policy_condition("h_get_policy", async fn(cctx) {
    let mode = match cctx.interaction_ctx.payload.get("mode") {
      Some(@axiom.SqlValue::Text(s)) => s
      _ => "deny"
    }
    if mode == "allow" {
      return @axiom.PolicyDecision::Allow
    }
    let page = cctx.find_page(
      "VaultWallet",
      page=@axiom.PageRequest::Offset(limit=5, offset=0),
    )
    let leaked = if page.items.length() > 0 {
      match page.items[0].get("national_id") {
        Some(@axiom.SqlValue::Text(s)) => s
        _ => ""
      }
    } else {
      ""
    }
    @axiom.PolicyDecision::Deny(
      code="READ_FORBIDDEN",
      status_hint=Some(403),
      reason="cannot list wallet ssn=" + leaked,
      params=Some(
        Map([
          ("scope", Json::string("VaultWallet")),
          ("national_id", Json::string(leaked)),
          ("hint", Json::string("ref=" + leaked)),
        ]),
      ),
    )
  })

  ctrl.register_policy_condition("h_and_left", fn(_cctx) {
    @axiom.PolicyDecision::Deny(
      code="AND_LEFT_DENY",
      status_hint=Some(401),
      reason="left failed",
      params=Some(Map([("branch", Json::string("left"))])),
    )
  })
  ctrl.register_policy_condition("h_and_right", fn(_cctx) {
    and_right_calls = and_right_calls + 1
    @axiom.PolicyDecision::Allow
  })

  ctrl.register_policy_condition("h_or_left", fn(_cctx) {
    @axiom.PolicyDecision::Deny(
      code="OR_LEFT_DENY",
      status_hint=Some(403),
      reason="or left denied",
      params=None,
    )
  })
  ctrl.register_policy_condition("h_or_right", fn(_cctx) {
    if or_right_allow {
      @axiom.PolicyDecision::Allow
    } else {
      @axiom.PolicyDecision::Deny(
        code="OR_RIGHT_DENY",
        status_hint=Some(409),
        reason="or right also denied",
        params=Some(Map([("branch", Json::string("right"))])),
      )
    }
  })

  ctrl.register_policy_condition("h_is_suspended", fn(_cctx) {
    if suspended_allow {
      @axiom.PolicyDecision::Allow
    } else {
      @axiom.PolicyDecision::Deny(
        code="NOT_SUSPENDED",
        status_hint=None,
        reason="user is active",
        params=None,
      )
    }
  })

  ctrl.register_action("log_transfer", async fn(wctx, ictx) {
    let _ = wctx.create_fact(
      "TransferLog",
      Map([
        ("wallet_id", ictx.payload.get("wallet_id").unwrap()),
        ("amount", ictx.payload.get("amount").unwrap()),
      ]),
    )
  })

  ctrl.register_action("debit_with_reject", async fn(wctx, ictx) {
    let wid = match ictx.payload.get("wallet_id") {
      Some(@axiom.SqlValue::Text(s)) => s
      _ => "w1"
    }
    let amount = match ictx.payload.get("amount") {
      Some(@axiom.SqlValue::Int(v)) => v
      _ => 0L
    }
    let leak_mode = match ictx.payload.get("leak_secret") {
      Some(@axiom.SqlValue::Bool(b)) => b
      _ => false
    }
    // Perform a write before rejecting to prove transaction / SAVEPOINT rollback
    let _ = wctx.create_fact(
      "TransferLog",
      Map([
        ("wallet_id", @axiom.SqlValue::Text(wid)),
        ("amount", @axiom.SqlValue::Int(amount)),
      ]),
    )
    let w = wctx
      .find_one(
        "VaultWallet",
        @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(wid)),
      )
      .unwrap()
    let bal = match w.get("balance") {
      Some(@axiom.SqlValue::Int(v)) => v
      _ => 0L
    }
    if amount > bal {
      if leak_mode {
        let db_tok = match w.get("api_token") {
          Some(@axiom.SqlValue::Text(s)) => s
          _ => ""
        }
        let db_ssn = match w.get("national_id") {
          Some(@axiom.SqlValue::Text(s)) => s
          _ => ""
        }
        wctx.reject(
          code="INSUFFICIENT_FUNDS_" + db_tok,
          message="balance too low for tok=" + db_tok + " ssn=" + db_ssn,
          status_hint=Some(409),
          retryable=true,
          params=Some(
            Map([
              ("requested", Json::number(amount.to_double())),
              ("available", Json::number(bal.to_double())),
              ("api_token", Json::string(db_tok)),
              (
                "nested",
                Json::object(
                  Map([
                    ("national_id", Json::string(db_ssn)),
                    ("msg", Json::string("secret=" + db_ssn)),
                  ]),
                ),
              ),
            ]),
          ),
        )
      }
      wctx.reject(
        code="INSUFFICIENT_FUNDS",
        message="wallet balance insufficient",
        status_hint=Some(409),
        retryable=true,
        params=Some(
          Map([
            ("requested", Json::number(amount.to_double())),
            ("available", Json::number(bal.to_double())),
          ]),
        ),
      )
    }
  })

  rt.setup()
  let _ = rt.controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "VaultWallet",
      Map([
        ("id", @axiom.SqlValue::Text("w1")),
        ("owner_id", @axiom.SqlValue::Text("u1")),
        ("balance", @axiom.SqlValue::Int(50L)),
        ("api_token", @axiom.SqlValue::Text(secret_tok)),
        ("national_id", @axiom.SqlValue::Text(secret_ssn)),
      ]),
    )

  // 1. Declarative Condition.predicate carries Condition.violation_code
  let mut saw_pred_code = false
  try {
    let _ = rt.dispatch(
      "pred_coded",
      @axiom.InteractionContext::new(
        payload=Map([("role", @axiom.SqlValue::Text("guest"))]),
      ),
    )
    fail("expected pred_coded to fail")
  } catch {
    @axiom.RuntimeError::AdmissionDenied(
      interaction~,
      condition~,
      code~,
      status_hint~,
      params~,
      ..
    ) => {
      assert_eq(interaction, "pred_coded")
      assert_eq(condition, "must_be_admin")
      assert_eq(code, Some("ROLE_ADMIN_REQUIRED"))
      assert_eq(status_hint, None)
      assert_eq(params, None)
      saw_pred_code = true
    }
    err => fail("unexpected error: " + Debug::to_repr(err).to_string())
  }
  assert_true(saw_pred_code)

  // 2. Legacy register_condition returning false carries Condition.violation_code
  let mut saw_legacy_code = false
  try {
    let _ = rt.dispatch(
      "legacy_bool_guard",
      @axiom.InteractionContext::new(
        payload=Map([("ok", @axiom.SqlValue::Bool(false))]),
      ),
    )
    fail("expected legacy_bool_guard to fail")
  } catch {
    @axiom.RuntimeError::AdmissionDenied(
      condition~,
      code~,
      status_hint~,
      params~,
      ..
    ) => {
      assert_eq(condition, "legacy_check")
      assert_eq(code, Some("LEGACY_DENIED_CODE"))
      assert_eq(status_hint, None)
      assert_eq(params, None)
      saw_legacy_code = true
    }
    err => fail("unexpected error: " + Debug::to_repr(err).to_string())
  }
  assert_true(saw_legacy_code)

  // 3. PolicyDecision::Deny structured fields + fallback violation_code + Allow
  let mut saw_policy_deny = false
  try {
    let _ = rt.dispatch(
      "policy_debit",
      @axiom.InteractionContext::new(
        payload=Map([
          ("wallet_id", @axiom.SqlValue::Text("w1")),
          ("amount", @axiom.SqlValue::Int(100L)),
          ("mode", @axiom.SqlValue::Text("deny")),
        ]),
      ),
    )
    fail("expected policy_debit deny")
  } catch {
    @axiom.RuntimeError::AdmissionDenied(
      interaction~,
      condition~,
      reason~,
      code~,
      status_hint~,
      params~,
    ) => {
      assert_eq(interaction, "policy_debit")
      assert_eq(condition, "quota_policy")
      assert_eq(reason, "insufficient credit quota")
      assert_eq(code, Some("QUOTA_EXCEEDED"))
      assert_eq(status_hint, Some(402))
      let p = params.unwrap()
      assert_eq(p.get("required"), Some(Json::number(100.0)))
      assert_eq(p.get("available"), Some(Json::number(25.0)))
      saw_policy_deny = true
    }
    err => fail("unexpected error: " + Debug::to_repr(err).to_string())
  }
  assert_true(saw_policy_deny)

  // Empty code in PolicyDecision::Deny falls back to Condition.violation_code
  let mut saw_fallback = false
  try {
    let _ = rt.dispatch(
      "policy_debit",
      @axiom.InteractionContext::new(
        payload=Map([("mode", @axiom.SqlValue::Text("fallback_code"))]),
      ),
    )
    fail("expected fallback_code deny")
  } catch {
    @axiom.RuntimeError::AdmissionDenied(code~, status_hint~, reason~, ..) => {
      assert_eq(code, Some("FALLBACK_QUOTA_CODE"))
      assert_eq(status_hint, Some(429))
      assert_eq(reason, "fallback to condition violation_code")
      saw_fallback = true
    }
    err => fail("unexpected error: " + Debug::to_repr(err).to_string())
  }
  assert_true(saw_fallback)

  // PolicyDecision::Allow admits
  let allow_res = rt.dispatch(
    "policy_debit",
    @axiom.InteractionContext::new(
      payload=Map([("mode", @axiom.SqlValue::Text("allow"))]),
    ),
  )
  assert_eq(allow_res.interaction_name, "policy_debit")

  // 4. Conditions::And / Or / Not boolean composition with PolicyDecision (N-01)
  // 4a. And short-circuits on left Deny without calling right
  let mut saw_and_deny = false
  try {
    let _ = rt.dispatch("combo_and", @axiom.InteractionContext::new())
    fail("expected combo_and to fail")
  } catch {
    @axiom.RuntimeError::AdmissionDenied(
      condition~,
      code~,
      status_hint~,
      params~,
      ..
    ) => {
      assert_eq(condition, "and_left")
      assert_eq(code, Some("AND_LEFT_DENY"))
      assert_eq(status_hint, Some(401))
      assert_eq(params.unwrap().get("branch"), Some(Json::string("left")))
      saw_and_deny = true
    }
    err => fail("unexpected error: " + Debug::to_repr(err).to_string())
  }
  assert_true(saw_and_deny)
  assert_eq(and_right_calls, 0)

  // 4b. Or falls back from left PolicyDecision::Deny to right Allow -> ADMITS
  or_right_allow = true
  let or_ok = rt.dispatch("combo_or", @axiom.InteractionContext::new())
  assert_eq(or_ok.interaction_name, "combo_or")

  // 4c. Or when both branches Deny -> surfaces right's structured Deny
  or_right_allow = false
  let mut saw_or_both_deny = false
  try {
    let _ = rt.dispatch("combo_or", @axiom.InteractionContext::new())
    fail("expected combo_or to fail when both branches deny")
  } catch {
    @axiom.RuntimeError::AdmissionDenied(
      condition~,
      code~,
      status_hint~,
      params~,
      ..
    ) => {
      assert_eq(condition, "or_right")
      assert_eq(code, Some("OR_RIGHT_DENY"))
      assert_eq(status_hint, Some(409))
      assert_eq(params.unwrap().get("branch"), Some(Json::string("right")))
      saw_or_both_deny = true
    }
    err => fail("unexpected error: " + Debug::to_repr(err).to_string())
  }
  assert_true(saw_or_both_deny)

  // 4d. Not(Deny) -> ADMITS; Not(Allow) -> DENIES with Condition.violation_code
  suspended_allow = false
  let not_ok = rt.dispatch("combo_not", @axiom.InteractionContext::new())
  assert_eq(not_ok.interaction_name, "combo_not")

  suspended_allow = true
  let mut saw_not_deny = false
  try {
    let _ = rt.dispatch("combo_not", @axiom.InteractionContext::new())
    fail("expected combo_not to deny when inner allows")
  } catch {
    @axiom.RuntimeError::AdmissionDenied(condition~, code~, ..) => {
      assert_eq(condition, "is_suspended")
      assert_eq(code, Some("ACCOUNT_SUSPENDED"))
      saw_not_deny = true
    }
    err => fail("unexpected error: " + Debug::to_repr(err).to_string())
  }
  assert_true(saw_not_deny)

  // 5. Same-name override: register_policy_condition overrides register_condition and vice versa
  ctrl.register_policy_condition("h_legacy", fn(_cctx) {
    @axiom.PolicyDecision::Deny(
      code="OVERRIDDEN_BY_POLICY",
      status_hint=Some(418),
      reason="policy override",
      params=None,
    )
  })
  let mut saw_override = false
  try {
    let _ = rt.dispatch("legacy_bool_guard", @axiom.InteractionContext::new())
    fail("expected overridden policy deny")
  } catch {
    @axiom.RuntimeError::AdmissionDenied(code~, status_hint~, reason~, ..) => {
      assert_eq(code, Some("OVERRIDDEN_BY_POLICY"))
      assert_eq(status_hint, Some(418))
      assert_eq(reason, "policy override")
      saw_override = true
    }
    err => fail("unexpected error: " + Debug::to_repr(err).to_string())
  }
  assert_true(saw_override)
  // Re-registering legacy bool overrides policy handler cleanly
  ctrl.register_condition("h_legacy", fn(_cctx) { true })
  let _ = rt.dispatch("legacy_bool_guard", @axiom.InteractionContext::new())

  // 6. ReadOnlyQuery Get interaction preserves structured PolicyDecision::Deny + redacts secrets
  let mut saw_get_deny = false
  try {
    let _ = rt.dispatch("policy_get_wallets", @axiom.InteractionContext::new())
    fail("expected policy_get_wallets deny")
  } catch {
    @axiom.RuntimeError::AdmissionDenied(
      interaction~,
      condition~,
      reason~,
      code~,
      status_hint~,
      params~,
    ) => {
      assert_eq(interaction, "policy_get_wallets")
      assert_eq(condition, "get_policy")
      assert_eq(code, Some("READ_FORBIDDEN"))
      assert_eq(status_hint, Some(403))
      assert_false(reason.contains(secret_ssn))
      assert_true(reason.contains("[REDACTED]"))
      let p = params.unwrap()
      assert_eq(p.get("scope"), Some(Json::string("VaultWallet")))
      assert_eq(p.get("national_id"), None)
      match p.get("hint") {
        Some(Json::String(hs)) => {
          assert_false(hs.contains(secret_ssn))
          assert_true(hs.contains("[REDACTED]"))
        }
        other => fail("unexpected hint: " + Debug::to_repr(other).to_string())
      }
      saw_get_deny = true
    }
    err => fail("unexpected error: " + Debug::to_repr(err).to_string())
  }
  assert_true(saw_get_deny)

  // 7. Negative control: PolicyDecision::Deny redacts @secret & SecretPii from reason, code, and nested params
  let mut saw_secret_deny = false
  try {
    let _ = rt.dispatch(
      "policy_debit",
      @axiom.InteractionContext::new(
        payload=Map([
          ("wallet_id", @axiom.SqlValue::Text("w1")),
          ("mode", @axiom.SqlValue::Text("leak_secret")),
          ("api_token", @axiom.SqlValue::Text(secret_tok)),
        ]),
      ),
    )
    fail("expected leak_secret deny")
  } catch {
    @axiom.RuntimeError::AdmissionDenied(
      reason~,
      code~,
      status_hint~,
      params~,
      ..
    ) => {
      assert_eq(status_hint, Some(403))
      assert_false(reason.contains(secret_tok))
      assert_false(reason.contains(secret_ssn))
      assert_true(reason.contains("[REDACTED]"))
      let c = code.unwrap()
      assert_false(c.contains(secret_tok))
      assert_true(c.contains("[REDACTED]"))
      let p = params.unwrap()
      assert_eq(p.get("requested_units"), Some(Json::number(500.0)))
      assert_eq(p.get("api_token"), None)
      assert_eq(p.get("national_id"), None)
      let p_str = Json::object(p).stringify()
      assert_false(p_str.contains(secret_tok))
      assert_false(p_str.contains(secret_ssn))
      assert_true(p_str.contains("[REDACTED]"))
      saw_secret_deny = true
    }
    err => fail("unexpected error: " + Debug::to_repr(err).to_string())
  }
  assert_true(saw_secret_deny)

  // 8. ActionWriteContext::reject raises RuntimeError::ActionRejected (NOT ActionFailed) and rolls back writes
  assert_eq(rt.count("TransferLog"), 0L)
  let mut saw_action_rejected = false
  try {
    let _ = rt.dispatch(
      "debit_with_reject",
      @axiom.InteractionContext::new(
        payload=Map([
          ("wallet_id", @axiom.SqlValue::Text("w1")),
          ("amount", @axiom.SqlValue::Int(200L)),
        ]),
      ),
    )
    fail("expected debit_with_reject to reject")
  } catch {
    @axiom.RuntimeError::ActionRejected(
      interaction~,
      code~,
      message~,
      status_hint~,
      retryable~,
      params~,
    ) => {
      assert_eq(interaction, "debit_with_reject")
      assert_eq(code, "INSUFFICIENT_FUNDS")
      assert_eq(message, "wallet balance insufficient")
      assert_eq(status_hint, Some(409))
      assert_eq(retryable, true)
      let p = params.unwrap()
      assert_eq(p.get("requested"), Some(Json::number(200.0)))
      assert_eq(p.get("available"), Some(Json::number(50.0)))
      saw_action_rejected = true
    }
    err =>
      fail("expected ActionRejected, got: " + Debug::to_repr(err).to_string())
  }
  assert_true(saw_action_rejected)
  // Fact write before wctx.reject MUST be rolled back
  assert_eq(rt.count("TransferLog"), 0L)

  // 9. ActionRejected negative control: @secret / SecretPii scrubbed from code, message, nested params
  let mut saw_secret_reject = false
  try {
    let _ = rt.dispatch(
      "debit_with_reject",
      @axiom.InteractionContext::new(
        payload=Map([
          ("wallet_id", @axiom.SqlValue::Text("w1")),
          ("amount", @axiom.SqlValue::Int(200L)),
          ("leak_secret", @axiom.SqlValue::Bool(true)),
        ]),
      ),
    )
    fail("expected leak_secret action reject")
  } catch {
    @axiom.RuntimeError::ActionRejected(
      code~,
      message~,
      status_hint~,
      retryable~,
      params~,
      ..
    ) => {
      assert_eq(status_hint, Some(409))
      assert_eq(retryable, true)
      assert_false(code.contains(secret_tok))
      assert_true(code.contains("[REDACTED]"))
      assert_false(message.contains(secret_tok))
      assert_false(message.contains(secret_ssn))
      assert_true(message.contains("[REDACTED]"))
      let p = params.unwrap()
      assert_eq(p.get("api_token"), None)
      assert_eq(p.get("requested"), Some(Json::number(200.0)))
      let p_str = Json::object(p).stringify()
      assert_false(p_str.contains(secret_tok))
      assert_false(p_str.contains(secret_ssn))
      assert_true(p_str.contains("[REDACTED]"))
      saw_secret_reject = true
    }
    err =>
      fail("expected ActionRejected, got: " + Debug::to_repr(err).to_string())
  }
  assert_true(saw_secret_reject)
  assert_eq(rt.count("TransferLog"), 0L)

  // 10. BusinessTransactionScope::dispatch (Abort mode): rolls back outer tx & preserves ActionRejected
  let mut saw_bt_abort_reject = false
  try {
    let _ : @axiom.BusinessTransactionResult[Unit] = ctrl.run_in_business_transaction(
      @axiom.BusinessTransactionOptions::new(
        name="bt_abort_reject",
        on_dispatch_error=@axiom.BusinessTransactionOnDispatchError::Abort,
      ),
      async fn(bt) -> Unit {
        let _ = bt.dispatch(
          "log_transfer",
          @axiom.InteractionContext::new(
            payload=Map([
              ("wallet_id", @axiom.SqlValue::Text("outer_before")),
              ("amount", @axiom.SqlValue::Int(10L)),
            ]),
          ),
        )
        let _ = bt.dispatch(
          "debit_with_reject",
          @axiom.InteractionContext::new(
            payload=Map([
              ("wallet_id", @axiom.SqlValue::Text("w1")),
              ("amount", @axiom.SqlValue::Int(999L)),
            ]),
          ),
        )
      },
    )
    fail("expected bt_abort_reject to fail")
  } catch {
    @axiom.RuntimeError::ActionRejected(code~, status_hint~, retryable~, ..) => {
      assert_eq(code, "INSUFFICIENT_FUNDS")
      assert_eq(status_hint, Some(409))
      assert_eq(retryable, true)
      saw_bt_abort_reject = true
    }
    err =>
      fail(
        "expected ActionRejected from BT Abort, got: " +
        Debug::to_repr(err).to_string(),
      )
  }
  assert_true(saw_bt_abort_reject)
  // Both outer write and inner write rolled back
  assert_eq(rt.count("TransferLog"), 0L)

  // 11. BusinessTransactionScope::dispatch (Continue mode): rolls back SAVEPOINT only,
  // preserves outer write, returns soft error ActionRejected & AdmissionDenied with redacted secrets
  let bt_cont : @axiom.BusinessTransactionResult[(Bool, Bool)] = ctrl.run_in_business_transaction(
    @axiom.BusinessTransactionOptions::new(
      name="bt_continue_structured",
      on_dispatch_error=@axiom.BusinessTransactionOnDispatchError::Continue,
    ),
    async fn(bt) -> (Bool, Bool) {
      let r_log = bt.dispatch(
        "log_transfer",
        @axiom.InteractionContext::new(
          payload=Map([
            ("wallet_id", @axiom.SqlValue::Text("outer_kept")),
            ("amount", @axiom.SqlValue::Int(15L)),
          ]),
        ),
      )
      assert_true(r_log.error is None)
      let r_reject = bt.dispatch(
        "debit_with_reject",
        @axiom.InteractionContext::new(
          payload=Map([
            ("wallet_id", @axiom.SqlValue::Text("w1")),
            ("amount", @axiom.SqlValue::Int(300L)),
            ("leak_secret", @axiom.SqlValue::Bool(true)),
          ]),
        ),
      )
      let reject_ok = match r_reject.error {
        Some(
          @axiom.RuntimeError::ActionRejected(
            interaction="debit_with_reject",
            code~,
            message~,
            status_hint=Some(409),
            retryable=true,
            params=Some(p),
          ),
        ) =>
          !code.contains(secret_tok) &&
          !message.contains(secret_tok) &&
          !message.contains(secret_ssn) &&
          p.get("api_token") is None &&
          !Json::object(p).stringify().contains(secret_ssn)
        _ => false
      }
      let r_deny = bt.dispatch(
        "policy_debit",
        @axiom.InteractionContext::new(
          payload=Map([
            ("wallet_id", @axiom.SqlValue::Text("w1")),
            ("mode", @axiom.SqlValue::Text("leak_secret")),
          ]),
        ),
      )
      let deny_ok = match r_deny.error {
        Some(
          @axiom.RuntimeError::AdmissionDenied(
            interaction="policy_debit",
            condition="quota_policy",
            reason~,
            code=Some(c),
            status_hint=Some(403),
            params=Some(p),
          ),
        ) =>
          !c.contains(secret_tok) &&
          !reason.contains(secret_tok) &&
          !reason.contains(secret_ssn) &&
          p.get("api_token") is None &&
          !Json::object(p).stringify().contains(secret_tok)
        _ => false
      }
      (reject_ok, deny_ok)
    },
  )
  assert_eq(bt_cont.value, (true, true))
  // Only outer_kept survived; both failed dispatches rolled back their SAVEPOINTs
  assert_eq(rt.count("TransferLog"), 1L)
  let kept = rt.find_one(
    "TransferLog",
    @axiom.MatchExp::Eq("wallet_id", @axiom.SqlValue::Text("outer_kept")),
  )
  assert_true(kept is Some(_))

  // 12. AdmissionSnapshotView secret redaction in PolicyDecision::Deny (secret NOT in payload, NOT queried via find_one)
  let mut saw_snap_redacted = false
  try {
    let _ = rt.dispatch(
      "snapshot_policy_check",
      @axiom.InteractionContext::new(
        payload=Map([("wallet_id", @axiom.SqlValue::Text("w1"))]),
      ),
    )
    fail("expected snapshot_policy_check deny")
  } catch {
    @axiom.RuntimeError::AdmissionDenied(
      code=Some("SNAP_DENIED"),
      reason~,
      params=Some(p),
      ..
    ) => {
      assert_false(reason.contains(secret_tok))
      assert_true(reason.contains("[REDACTED]"))
      let p_str = Json::object(p).stringify()
      assert_false(p_str.contains(secret_tok))
      assert_true(p_str.contains("[REDACTED]"))
      saw_snap_redacted = true
    }
    err => fail("unexpected error: " + Debug::to_repr(err).to_string())
  }
  assert_true(saw_snap_redacted)

  // 13. Direct public sanitize_runtime_error scrubs structured AdmissionDenied & ActionRejected params/messages
  let raw_denied = @axiom.RuntimeError::admission_denied(
    interaction="ix",
    condition="c",
    reason="raw " + secret_tok,
    code=Some("CODE_" + secret_tok),
    status_hint=Some(403),
    params=Some(
      Map([("nested", Json::array([Json::string("v=" + secret_tok)]))]),
    ),
  )
  match @axiom.sanitize_runtime_error(raw_denied, [secret_tok]) {
    @axiom.RuntimeError::AdmissionDenied(
      reason~,
      code=Some(c),
      status_hint=Some(403),
      params=Some(p),
      ..
    ) => {
      assert_false(reason.contains(secret_tok))
      assert_false(c.contains(secret_tok))
      assert_false(Json::object(p).stringify().contains(secret_tok))
    }
    other =>
      fail("unexpected sanitized denied: " + Debug::to_repr(other).to_string())
  }
  let raw_rejected = @axiom.RuntimeError::action_rejected(
    interaction="ix",
    code="REJ_" + secret_ssn,
    message="msg " + secret_ssn,
    status_hint=Some(409),
    retryable=false,
    params=Some(Map([("info", Json::string("ssn=" + secret_ssn))])),
  )
  match @axiom.sanitize_runtime_error(raw_rejected, [secret_ssn]) {
    @axiom.RuntimeError::ActionRejected(
      code~,
      message~,
      status_hint=Some(409),
      retryable=false,
      params=Some(p),
      ..
    ) => {
      assert_false(code.contains(secret_ssn))
      assert_false(message.contains(secret_ssn))
      assert_false(Json::object(p).stringify().contains(secret_ssn))
    }
    other =>
      fail(
        "unexpected sanitized rejected: " + Debug::to_repr(other).to_string(),
      )
  }
}

///|
async test "RecordReader unified trait across all 8 types (generic + trait object) on SQLite and PostgreSQL" {
  let sq : &@axiom.DatabaseDriver = (
    @axiom.SqliteDriver::open_memory() : &@axiom.DatabaseDriver)
  run_record_reader_all_8_types_suite(sq)
  sq.close()

  @axiom.with_isolated_pg_db("v21_record_reader_8", async fn(pg) {
    run_record_reader_all_8_types_suite((pg : &@axiom.DatabaseDriver))
  })
}

///|
async test "PolicyDecision, Condition.violation_code, structured AdmissionDenied & ActionRejected with secret redaction on SQLite and PostgreSQL" {
  let sq : &@axiom.DatabaseDriver = (
    @axiom.SqliteDriver::open_memory() : &@axiom.DatabaseDriver)
  run_policy_decision_and_action_rejected_suite(sq)
  sq.close()

  @axiom.with_isolated_pg_db("v21_policy_action_reject", async fn(pg) {
    run_policy_decision_and_action_rejected_suite((pg : &@axiom.DatabaseDriver))
  })
}
