///|
/// Loads all `_MigrationOpLog_` entries recorded for `migration_id`, ordered by `op_key`.
async fn load_migration_op_log(
  driver : &@driver.DatabaseDriver,
  migration_id : String,
) -> Array[MigrationOpLogEntry] raise MigrationError {
  let catalog = introspect_database_catalog(driver)
  if !catalog.tables.contains(migration_op_log_table_name) {
    return []
  }
  let d = driver.dialect()
  let sql = "SELECT " +
    d.quote_identifier("migration_id") +
    ", " +
    d.quote_identifier("op_key") +
    ", " +
    d.quote_identifier("completed_at") +
    " FROM " +
    d.quote_identifier(migration_op_log_table_name) +
    " WHERE " +
    d.quote_identifier("migration_id") +
    " = " +
    d.placeholder(1) +
    " ORDER BY " +
    d.quote_identifier("op_key") +
    " ASC"
  let rows = driver.query(sql, [@driver.SqlValue::Text(migration_id)]) catch {
    err => raise MigrationError::Driver(err)
  }
  let out : Array[MigrationOpLogEntry] = []
  for row in rows {
    let mid = match row.get("migration_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => migration_id
    }
    let key = match row.get("op_key") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let ts = match row.get("completed_at") {
      Some(v) => sql_value_to_int64(v)
      None => 0L
    }
    out.push({ migration_id: mid, op_key: key, completed_at: ts, })
  }
  out
}

///|
fn k1_make_v1_schema() -> @core.Schema raise {
  let acc = @core.Entity::new(
    "KAccount",
    properties=[
      @core.Property::string("code", nullable=false),
      @core.Property::string("tier", nullable=false),
      @core.Property::int("credit", nullable=false),
    ],
    constraints=[@core.UniqueConstraint::new("kacc_code_uq", ["code"])],
  )
  let item_sig = @core.Entity::new("KItemSignal", properties=[
    @core.Property::string("item_id"),
    @core.Property::string("action"),
  ])
  let stage_sm = @core.StateMachineSpec::new(
    states=[
      @core.StateNodeSpec::new("draft", compute_value_name=Some("stage_draft")),
      @core.StateNodeSpec::new(
        "review",
        compute_value_name=Some("stage_review"),
      ),
      @core.StateNodeSpec::new(
        "closed",
        compute_value_name=Some("stage_closed"),
      ),
    ],
    initial_state="draft",
    transfers=[
      @core.StateTransferSpec::new(
        current="draft",
        next="review",
        trigger_record="KItemSignal",
        target_id_path="item_id",
        trigger_match=Some(
          @core.BoolExp::atom(
            "action",
            @core.MatchOp::Eq(Json::string("submit")),
          ),
        ),
      ),
      @core.StateTransferSpec::new(
        current="review",
        next="closed",
        trigger_record="KItemSignal",
        target_id_path="item_id",
        trigger_match=Some(
          @core.BoolExp::atom(
            "action",
            @core.MatchOp::Eq(Json::string("close")),
          ),
        ),
      ),
    ],
  )
  let item = @core.Entity::new("KItem", properties=[
    @core.Property::string("title", nullable=false),
    @core.Property::string("bucket", nullable=false),
    @core.Property::int("amount", nullable=false),
    @core.Property::boolean("active", nullable=false),
    @core.Property::int("seq_no"),
    @core.Property::string(
      "stage",
      computation=Some(@core.ComputationSpec::StateMachine(stage_sm)),
    ),
  ])
  let legacy_empty = @core.Entity::new("KLegacyEmpty", properties=[
    @core.Property::string("note"),
  ])
  let summary = @core.Entity::new(
    "KSummary",
    properties=[
      @core.Property::string("src_id", nullable=false),
      @core.Property::string("title", nullable=false),
      @core.Property::int("amount", nullable=false),
      @core.Property::boolean("active", nullable=false),
    ],
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::DataTrack(record_name="KItem", attribute_query=[
          "title", "amount", "active",
        ]),
        callback_name: "k1_summary_v1",
        async_config: None,
      }),
    ),
  )
  let active_summary = @core.Entity::filtered(
    "KActiveSummary",
    base_entity="KSummary",
    match_exp=@core.BoolExp::atom(
      "active",
      @core.MatchOp::Eq(Json::boolean(true)),
    ),
  )
  let rel_acc_items = @core.Relation::new(
    name=Some("KAccountItems"),
    source="KAccount",
    source_property="items",
    target="KItem",
    target_property="account",
    cardinality=@core.Cardinality::OneToMany,
  )
  let dict_active_cnt = @core.RealDictionary::new(
    "activeSummaryCount",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="KActiveSummary"),
      ),
    ),
  )
  let dict_total_credit = @core.RealDictionary::new(
    "totalCredit",
    @core.ScalarType::Float,
    computation=Some(
      @core.ComputationSpec::Summation({
        record_name: "KAccount",
        property_name: None,
        value_field: "credit",
        match_exp: None,
        attribute_query: ["credit"],
        callback_name: None,
      }),
    ),
  )
  @core.Schema::new(
    entities=[acc, item_sig, item, legacy_empty, summary, active_summary],
    relations=[rel_acc_items],
    dictionaries=[dict_active_cnt, dict_total_credit],
  )
}

///|
fn k1_make_v2_schema(is_pg~ : Bool = false) -> @core.Schema raise {
  let acc_constraints : Array[@core.UniqueConstraint] = [
    @core.UniqueConstraint::new("kacc_code_uq", ["code"]),
    @core.UniqueConstraint::new(
      "kacc_active_tier_uq",
      ["code", "region"],
      where_clause=Some(
        @core.BoolExp::atom("region", @core.MatchOp::Eq(Json::string("global"))),
      ),
    ),
  ]
  let acc_nn : Array[@core.NonNullConstraint] = if is_pg {
    [@core.NonNullConstraint::new("kacc_region_nn", "region")]
  } else {
    []
  }
  let acc = @core.Entity::new(
    "KAccount",
    properties=[
      @core.Property::string("code", nullable=false),
      @core.Property::string("tier", nullable=false),
      @core.Property::int("credit", nullable=false),
      @core.Property::string(
        "region",
        default_value=Some(
          @core.DefaultValueSpec::Literal(Json::string("global")),
        ),
      ),
      @core.Property::int(
        "itemCount",
        computation=Some(
          @core.ComputationSpec::Count(
            @core.CountSpec::new(
              record_name="KAccountItems",
              property_name=Some("items"),
            ),
          ),
        ),
      ),
    ],
    constraints=acc_constraints,
    non_null_constraints=acc_nn,
  )
  let item_sig = @core.Entity::new("KItemSignal", properties=[
    @core.Property::string("item_id"),
    @core.Property::string("action"),
  ])
  let stage_sm_v2 = @core.StateMachineSpec::new(
    states=[
      @core.StateNodeSpec::new("draft", compute_value_name=Some("stage_draft")),
      @core.StateNodeSpec::new(
        "approved",
        compute_value_name=Some("stage_approved"),
      ),
      @core.StateNodeSpec::new(
        "closed",
        compute_value_name=Some("stage_closed"),
      ),
    ],
    initial_state="draft",
    transfers=[
      @core.StateTransferSpec::new(
        current="draft",
        next="approved",
        trigger_record="KItemSignal",
        target_id_path="item_id",
        trigger_match=Some(
          @core.BoolExp::atom(
            "action",
            @core.MatchOp::Eq(Json::string("submit")),
          ),
        ),
      ),
      @core.StateTransferSpec::new(
        current="approved",
        next="closed",
        trigger_record="KItemSignal",
        target_id_path="item_id",
        trigger_match=Some(
          @core.BoolExp::atom(
            "action",
            @core.MatchOp::Eq(Json::string("close")),
          ),
        ),
      ),
    ],
  )
  let seq_spec = @core.ScopedSequenceSpec::new(
    name="kitem_seq",
    scope=[
      @core.ScopedSequenceScopeItem::ScalarScope(
        name="bucket",
        scalar_type=@core.ScalarType::String,
        path="bucket",
      ),
    ],
    initial_value=1L,
    step=1L,
    initialize_from=Some({
      record_name: "KItem",
      value_path: "seq_no",
      scope_paths: [("bucket", "bucket")],
      match_exp: None,
    }),
  )
  let item = @core.Entity::new("KItem", properties=[
    @core.Property::string("title", nullable=false),
    @core.Property::string("bucket", nullable=false),
    @core.Property::int("amount", nullable=false),
    @core.Property::boolean("active", nullable=false),
    @core.Property::string(
      "stage",
      computation=Some(@core.ComputationSpec::StateMachine(stage_sm_v2)),
    ),
    @core.Property::int(
      "seq_no",
      computation=Some(@core.ComputationSpec::ScopedSequence(seq_spec)),
    ),
  ])
  let tag = @core.Entity::new(
    "KTag",
    properties=[
      @core.Property::string("slug", nullable=false),
      @core.Property::string("code"),
    ],
    identity=Some(@core.EntityIdentity::new("ktag_slug_ident", ["slug"])),
    constraints=[@core.UniqueConstraint::new("ktag_code_uq", ["code"])],
    non_null_constraints=[@core.NonNullConstraint::new("ktag_slug_nn", "slug")],
  )
  let summary = @core.Entity::new(
    "KSummary",
    properties=[
      @core.Property::string("src_id", nullable=false),
      @core.Property::string("title", nullable=false),
      @core.Property::int("amount", nullable=false),
      @core.Property::boolean("active", nullable=false),
    ],
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::DataTrack(record_name="KItem", attribute_query=[
          "title", "amount", "active",
        ]),
        callback_name: "k1_summary_v2",
        async_config: None,
      }),
    ),
  )
  let active_summary = @core.Entity::filtered(
    "KActiveSummary",
    base_entity="KSummary",
    match_exp=@core.BoolExp::atom(
      "active",
      @core.MatchOp::Eq(Json::boolean(true)),
    ),
  )
  let rel_acc_items = @core.Relation::new(
    name=Some("KAccountItems"),
    source="KAccount",
    source_property="items",
    target="KItem",
    target_property="account",
    cardinality=@core.Cardinality::OneToMany,
  )
  let rel_item_tags = @core.Relation::new(
    name=Some("KItemTags"),
    source="KItem",
    source_property="tags",
    target="KTag",
    target_property="items",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::int("weight", nullable=false)],
  )
  let dict_active_cnt = @core.RealDictionary::new(
    "activeSummaryCount",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="KActiveSummary"),
      ),
    ),
  )
  let dict_total_credit = @core.RealDictionary::new(
    "totalCredit",
    @core.ScalarType::Float,
    computation=Some(
      @core.ComputationSpec::Summation({
        record_name: "KAccount",
        property_name: None,
        value_field: "credit",
        match_exp: None,
        attribute_query: ["credit"],
        callback_name: None,
      }),
    ),
  )
  let dict_active_total = @core.RealDictionary::new(
    "activeSummaryTotal",
    @core.ScalarType::Float,
    computation=Some(
      @core.ComputationSpec::Summation({
        record_name: "KActiveSummary",
        property_name: None,
        value_field: "amount",
        match_exp: None,
        attribute_query: ["amount"],
        callback_name: None,
      }),
    ),
  )
  @core.Schema::new(
    entities=[acc, item_sig, item, tag, summary, active_summary],
    relations=[rel_acc_items, rel_item_tags],
    dictionaries=[dict_active_cnt, dict_total_credit, dict_active_total],
  )
}

///|
fn k1_make_v3_schema(is_pg~ : Bool = false) -> @core.Schema raise {
  let base = k1_make_v2_schema(is_pg~)
  let extra_entity = @core.Entity::new("KAuditNote", properties=[
    @core.Property::string("body", nullable=false),
    @core.Property::string(
      "channel",
      default_value=Some(@core.DefaultValueSpec::Literal(Json::string("sys"))),
    ),
  ])
  let entities = base.entities.copy()
  entities.push(extra_entity)
  @core.Schema::new(
    entities~,
    relations=base.relations.copy(),
    dictionaries=base.dictionaries.copy(),
  )
}

///|
fn k1_make_callbacks() -> @computations.ComputationCallbacks {
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_transform_data("k1_summary_v1", fn(_ctx, rec) {
    let src_id = rec.id().unwrap_or("")
    let m : Map[String, @driver.SqlValue] = Map([
      ("src_id", @driver.SqlValue::Text(src_id)),
      ("title", rec.get("title").unwrap_or(@driver.SqlValue::Text(""))),
      ("amount", rec.get("amount").unwrap_or(@driver.SqlValue::Int(0L))),
      ("active", rec.get("active").unwrap_or(@driver.SqlValue::Bool(false))),
    ])
    [@computations.TransformRowOutput::entity(m)]
  })
  cbs.register_transform_data("k1_summary_v2", fn(_ctx, rec) {
    let is_active = match rec.get("active") {
      Some(@driver.SqlValue::Bool(b)) => b
      Some(@driver.SqlValue::Int(i)) => i != 0L
      _ => false
    }
    if !is_active {
      return []
    }
    let src_id = rec.id().unwrap_or("")
    let m : Map[String, @driver.SqlValue] = Map([
      ("src_id", @driver.SqlValue::Text(src_id)),
      ("title", rec.get("title").unwrap_or(@driver.SqlValue::Text(""))),
      ("amount", rec.get("amount").unwrap_or(@driver.SqlValue::Int(0L))),
      ("active", @driver.SqlValue::Bool(true)),
    ])
    [@computations.TransformRowOutput::entity(m)]
  })
  cbs.register_state_value("stage_draft", fn(_last, _ev) {
    @driver.SqlValue::Text("ST:draft")
  })
  cbs.register_state_value("stage_review", fn(_last, _ev) {
    @driver.SqlValue::Text("ST:review")
  })
  cbs.register_state_value("stage_approved", fn(_last, _ev) {
    @driver.SqlValue::Text("ST:approved")
  })
  cbs.register_state_value("stage_closed", fn(_last, _ev) {
    @driver.SqlValue::Text("ST:closed")
  })
  cbs
}

///|
fn k1_make_migration_handlers() -> MigrationHandlers {
  let state_values : Map[
    String,
    (@driver.SqlValue?, @storage.RecordMutationEvent?) -> @driver.SqlValue raise @runtime.RuntimeError,
  ] = Map([
    ("stage_draft", fn(_last, _ev) { @driver.SqlValue::Text("ST:draft") }),
    ("stage_review", fn(_last, _ev) { @driver.SqlValue::Text("ST:review") }),
    ("stage_approved", fn(_last, _ev) { @driver.SqlValue::Text("ST:approved") }),
    ("stage_closed", fn(_last, _ev) { @driver.SqlValue::Text("ST:closed") }),
  ])
  MigrationHandlers::new(state_values~)
}

///|
fn k1_build_controller(
  schema : @core.Schema,
  driver : &@driver.DatabaseDriver,
  clock : @runtime.ManualClock,
) -> @runtime.Controller {
  let ctrl = @runtime.Controller::new(schema, driver, clock~)
  @computations.register_builtin_computations_on_controller(
    ctrl,
    callbacks=Some(k1_make_callbacks()),
  )
  ctrl
}

///|
fn k1_make_engine() -> MigrationEngine {
  MigrationEngine::new(
    function_versions=Map([
      ("k1_summary_v1", "1"),
      ("k1_summary_v2", "2"),
      ("stage_draft", "1"),
      ("stage_review", "1"),
      ("stage_approved", "1"),
      ("stage_closed", "1"),
    ]),
  )
}

///|
fn k1_build_decisions(
  diff : MigrationDiff,
  deleted_summary_ids~ : Array[String] = [],
) -> Array[MigrationDecision] {
  let decs : Array[MigrationDecision] = []
  for req in diff.required_decisions {
    match req {
      MigrationDecisionRequirement::Computation(
        id~,
        data_context~,
        recommended_decision~,
        reason~,
      ) => {
        let dec_kind = if data_context == "KItem.stage" {
          ComputationDecisionKind::StateOnly
        } else if recommended_decision == ComputationDecisionKind::Unrebuildable {
          ComputationDecisionKind::Changed
        } else {
          recommended_decision
        }
        decs.push(
          MigrationDecision::Computation(
            id~,
            data_context~,
            decision=dec_kind,
            reason~,
          ),
        )
      }
      MigrationDecisionRequirement::StateGraphMapping(
        data_context~,
        removed_state_names~,
        reason~,
        ..
      ) => {
        let mapping : Map[String, String?] = Map([])
        for old_st in removed_state_names {
          if old_st == "review" {
            mapping.set(old_st, Some("approved"))
          } else {
            mapping.set(old_st, None)
          }
        }
        decs.push(
          MigrationDecision::StateGraphMapping(data_context~, mapping~, reason~),
        )
      }
      MigrationDecisionRequirement::ScopedSequenceSeed(
        id~,
        data_context~,
        sequence_name~,
        host_record~,
        target_property~,
        scope_signature~,
        value_path~,
        mode~,
        reason~,
      ) =>
        decs.push(
          MigrationDecision::ScopedSequenceSeed(
            id~,
            data_context~,
            sequence_name~,
            host_record~,
            target_property~,
            scope_signature~,
            value_path~,
            mode~,
            reason~,
          ),
        )
      MigrationDecisionRequirement::EmptyFactRecordRemoval(
        record_name~,
        table_name~,
        expected_count~,
        reason~,
      ) =>
        decs.push(
          MigrationDecision::EmptyFactRecordRemoval(
            record_name~,
            table_name~,
            expected_count~,
            reason~,
          ),
        )
      MigrationDecisionRequirement::DestructiveScope(
        data_context~,
        record_name~,
        ids~,
        reason~,
      ) => {
        let effective_ids = if data_context == "entity:KSummary" &&
          deleted_summary_ids.length() > 0 {
          deleted_summary_ids.copy()
        } else {
          ids.copy()
        }
        decs.push(
          MigrationDecision::DestructiveScope(
            data_context~,
            record_name~,
            ids=effective_ids,
            reason~,
          ),
        )
      }
      MigrationDecisionRequirement::ComputationTakeover(
        data_context~,
        computation_id~,
        target_type~,
        old_data_strategy~,
        expected_existing_count~,
        expected_host_count~,
        destructive_scope_ref~,
        reason~,
      ) =>
        decs.push(
          MigrationDecision::ComputationTakeover(
            data_context~,
            computation_id~,
            target_type~,
            old_data_strategy~,
            expected_existing_count~,
            expected_host_count~,
            destructive_scope_ref~,
            reason~,
          ),
        )
      MigrationDecisionRequirement::ConstraintRemoval(
        table_name~,
        physical_name~,
        constraint_kind~,
        previous_definition~,
        record_name~,
        constraint_name~,
        reason~,
      ) =>
        decs.push(
          MigrationDecision::ConstraintRemoval(
            table_name~,
            physical_name~,
            constraint_kind~,
            previous_definition~,
            record_name~,
            constraint_name~,
            reason~,
          ),
        )
      _ => ()
    }
  }
  decs
}

///|
async fn k1_reset_sqlite_file_db(db_path : String) -> Unit {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open(db_path)
  let _ = drv.execute("PRAGMA foreign_keys = OFF", [])
  let rows = drv.query(
    "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'",
    [],
  )
  for r in rows {
    match r.get_at(0) {
      Some(@driver.SqlValue::Text(tname)) => {
        let _ = drv.execute(
          "DROP TABLE IF EXISTS " +
          @driver.Dialect::Sqlite.quote_identifier(tname),
          [],
        )
      }
      _ => ()
    }
  }
  let _ = drv.execute("PRAGMA foreign_keys = ON", [])
  drv.close()
}

///|
async fn k1_reset_pg_db(driver : &@driver.DatabaseDriver) -> Unit {
  let _ = driver.execute("DROP SCHEMA public CASCADE", [])
  let _ = driver.execute("CREATE SCHEMA public", [])
}

///|
priv struct K1SeedIds {
  a2_id : String
  gamma_summary_id : String
}

///|
async fn k1_seed_v1_database(
  driver : &@driver.DatabaseDriver,
  clock : @runtime.ManualClock,
) -> K1SeedIds {
  let engine = k1_make_engine()
  let c1 = k1_build_controller(k1_make_v1_schema(), driver, clock)
  let _ = engine.setup(c1, options=SetupMigrationOptions::install())

  let a1 = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "KAccount",
      Map([
        ("code", @driver.SqlValue::Text("ACC-1")),
        ("tier", @driver.SqlValue::Text("pro")),
        ("credit", @driver.SqlValue::Int(100L)),
      ]),
    )
  let a2 = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "KAccount",
      Map([
        ("code", @driver.SqlValue::Text("ACC-2")),
        ("tier", @driver.SqlValue::Text("std")),
        ("credit", @driver.SqlValue::Int(250L)),
      ]),
    )
  let a1_id = a1.id().unwrap()
  let a2_id = a2.id().unwrap()

  let i1 = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "KItem",
      Map([
        ("title", @driver.SqlValue::Text("Alpha")),
        ("bucket", @driver.SqlValue::Text("main")),
        ("amount", @driver.SqlValue::Int(40L)),
        ("active", @driver.SqlValue::Bool(true)),
        ("seq_no", @driver.SqlValue::Int(40L)),
        ("account", @driver.SqlValue::Text(a1_id)),
      ]),
    )
  let i2 = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "KItem",
      Map([
        ("title", @driver.SqlValue::Text("Beta")),
        ("bucket", @driver.SqlValue::Text("main")),
        ("amount", @driver.SqlValue::Int(60L)),
        ("active", @driver.SqlValue::Bool(true)),
        ("seq_no", @driver.SqlValue::Int(60L)),
        ("account", @driver.SqlValue::Text(a1_id)),
      ]),
    )
  let i3 = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "KItem",
      Map([
        ("title", @driver.SqlValue::Text("Gamma")),
        ("bucket", @driver.SqlValue::Text("main")),
        ("amount", @driver.SqlValue::Int(25L)),
        ("active", @driver.SqlValue::Bool(false)),
        ("seq_no", @driver.SqlValue::Int(25L)),
        ("account", @driver.SqlValue::Text(a2_id)),
      ]),
    )
  let i1_id = i1.id().unwrap()
  let i2_id = i2.id().unwrap()
  let i3_id = i3.id().unwrap()

  // Advance StateMachine states via real trigger signals:
  // i1: draft -> review; i3: draft -> review -> closed; i2 stays draft.
  let _ = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "KItemSignal",
      Map([
        ("item_id", @driver.SqlValue::Text(i1_id)),
        ("action", @driver.SqlValue::Text("submit")),
      ]),
    )
  let _ = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "KItemSignal",
      Map([
        ("item_id", @driver.SqlValue::Text(i3_id)),
        ("action", @driver.SqlValue::Text("submit")),
      ]),
    )
  let _ = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "KItemSignal",
      Map([
        ("item_id", @driver.SqlValue::Text(i3_id)),
        ("action", @driver.SqlValue::Text("close")),
      ]),
    )

  // Verify v1 baseline before migration
  assert_eq(c1.find_records("KSummary").length(), 3)
  assert_eq(c1.find_records("KActiveSummary").length(), 2)
  assert_eq(
    c1.get_global_value("activeSummaryCount"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_eq(
    c1.get_global_value("totalCredit"),
    Some(@driver.SqlValue::Float(350.0)),
  )
  let mut gamma_summary_id = ""
  for s in c1.find_records("KSummary") {
    if s.get("src_id") == Some(@driver.SqlValue::Text(i3_id)) {
      gamma_summary_id = s.id().unwrap()
    }
  }
  assert_true(gamma_summary_id.length() > 0)
  let _ = i2_id
  { a2_id, gamma_summary_id, }
}

///|
priv struct K1LogicalSnapshot {
  manifest_hash : String
  accounts : Array[String]
  items : Array[String]
  summaries : Array[String]
  active_summaries : Array[String]
  dict_active_count : Int64
  dict_total_credit : Int64
  dict_active_total : Int64
  sm_states : Array[String]
  seq_counter : Int64
  legacy_table_exists : Bool
  tag_table_exists : Bool
  join_table_exists : Bool
  constraint_violations : Int32
}

///|
fn k1_sql_str(v : @driver.SqlValue?) -> String {
  match v {
    Some(@driver.SqlValue::Text(s)) => s
    Some(@driver.SqlValue::Int(i)) => i.to_string()
    Some(@driver.SqlValue::Float(f)) => f.to_string()
    Some(@driver.SqlValue::Decimal(d)) => d.to_string()
    Some(@driver.SqlValue::Bool(b)) => if b { "true" } else { "false" }
    Some(@driver.SqlValue::Null) | None => "<null>"
    Some(@driver.SqlValue::Bytes(b)) => "bytes:" + b.length().to_string()
  }
}

///|
fn k1_sql_bool_str(v : @driver.SqlValue?) -> String {
  match v {
    Some(@driver.SqlValue::Bool(b)) => if b { "true" } else { "false" }
    Some(@driver.SqlValue::Int(i)) => if i != 0L { "true" } else { "false" }
    _ => "false"
  }
}

///|
fn k1_sql_int64(v : @driver.SqlValue?) -> Int64 {
  match v {
    Some(@driver.SqlValue::Int(i)) => i
    Some(@driver.SqlValue::Float(f)) => f.to_int64()
    _ => -999999L
  }
}

///|
async fn k1_capture_snapshot(
  ctrl : @runtime.Controller,
  driver : &@driver.DatabaseDriver,
) -> K1LogicalSnapshot {
  let manifest_hash = match load_migration_manifest(driver) {
    Some(m) => m.model_hash
    None => "<none>"
  }
  let accounts : Array[String] = []
  for r in ctrl.find_records("KAccount") {
    accounts.push(
      k1_sql_str(r.get("code")) +
      "|" +
      k1_sql_str(r.get("tier")) +
      "|" +
      k1_sql_str(r.get("credit")) +
      "|" +
      k1_sql_str(r.get("region")) +
      "|" +
      k1_sql_str(r.get("itemCount")),
    )
  }
  accounts.sort()

  let items : Array[String] = []
  for r in ctrl.find_records("KItem") {
    items.push(
      k1_sql_str(r.get("title")) +
      "|" +
      k1_sql_str(r.get("amount")) +
      "|" +
      k1_sql_bool_str(r.get("active")) +
      "|" +
      k1_sql_str(r.get("stage")),
    )
  }
  items.sort()

  let summaries : Array[String] = []
  for r in ctrl.find_records("KSummary") {
    summaries.push(
      k1_sql_str(r.get("title")) +
      "|" +
      k1_sql_str(r.get("amount")) +
      "|" +
      k1_sql_bool_str(r.get("active")),
    )
  }
  summaries.sort()

  let active_summaries : Array[String] = []
  for r in ctrl.find_records("KActiveSummary") {
    active_summaries.push(
      k1_sql_str(r.get("title")) + "|" + k1_sql_str(r.get("amount")),
    )
  }
  active_summaries.sort()

  let dict_active_count = k1_sql_int64(
    ctrl.get_global_value("activeSummaryCount"),
  )
  let dict_total_credit = k1_sql_int64(ctrl.get_global_value("totalCredit"))
  let dict_active_total = k1_sql_int64(
    ctrl.get_global_value("activeSummaryTotal"),
  )

  // Inspect persisted StateMachine states in _RealDictionary_ aligned by KItem.title
  let d = driver.dialect()
  let sm_states : Array[String] = []
  for r in ctrl.find_records("KItem") {
    let iid = r.id().unwrap()
    let title = k1_sql_str(r.get("title"))
    let key = @storage.internal_state_key(
      "KItem.stage",
      StateMachine(host_id=Some(iid)),
    )
    let rows = driver.query(
      "SELECT \"value_text\" FROM " +
      d.quote_identifier(@storage.real_dictionary_table_name) +
      " WHERE \"key\" = " +
      d.placeholder(1),
      [@driver.SqlValue::Text(key)],
    )
    let st = if rows.length() > 0 {
      k1_sql_str(rows[0].get_at(0))
    } else {
      "<missing>"
    }
    sm_states.push(title + "=" + st)
  }
  sm_states.sort()

  // Inspect persisted ScopedSequence counter in _RealDictionary_ (`value_int` column)
  let seq_rows = driver.query(
    "SELECT \"value_int\" FROM " +
    d.quote_identifier(@storage.real_dictionary_table_name) +
    " WHERE \"key\" LIKE '" +
    @storage.internal_state_namespace(SequenceCounter, "kitem_seq") +
    "%'",
    [],
  )
  let seq_counter = if seq_rows.length() > 0 {
    match seq_rows[0].get_at(0) {
      Some(@driver.SqlValue::Int(i)) => i
      Some(@driver.SqlValue::Float(f)) => f.to_int64()
      _ => -1L
    }
  } else {
    -1L
  }

  let catalog = introspect_database_catalog(driver)
  let violations = find_constraint_reconciliation_violations(
    ctrl.storage(@kernel.Cap::mint()),
    catalog,
  )
  let join_tbl = match
    ctrl
    .storage(@kernel.Cap::mint())
    .table_map(@kernel.Cap::mint())
    .get_relation("KItemTags") {
    Some(rm) =>
      match rm.layout {
        @storage.RelationLayout::JoinTable(table_name~, ..) => table_name
        _ => ""
      }
    None => ""
  }
  {
    manifest_hash,
    accounts,
    items,
    summaries,
    active_summaries,
    dict_active_count,
    dict_total_credit,
    dict_active_total,
    sm_states,
    seq_counter,
    legacy_table_exists: catalog.tables.contains("KLegacyEmpty"),
    tag_table_exists: catalog.tables.contains("KTag"),
    join_table_exists: join_tbl.length() > 0 &&
    catalog.tables.contains(join_tbl),
    constraint_violations: violations.length(),
  }
}

///|
fn k1_assert_snapshots_equal(
  label : String,
  actual : K1LogicalSnapshot,
  expected : K1LogicalSnapshot,
) -> Unit raise {
  if actual.manifest_hash != expected.manifest_hash {
    fail(
      label +
      ": manifest_hash mismatch: actual=" +
      actual.manifest_hash +
      " expected=" +
      expected.manifest_hash,
    )
  }
  if actual.accounts != expected.accounts {
    fail(
      label +
      ": accounts mismatch: actual=" +
      @debug.to_string(actual.accounts) +
      " expected=" +
      @debug.to_string(expected.accounts),
    )
  }
  if actual.items != expected.items {
    fail(
      label +
      ": items mismatch: actual=" +
      @debug.to_string(actual.items) +
      " expected=" +
      @debug.to_string(expected.items),
    )
  }
  if actual.summaries != expected.summaries {
    fail(
      label +
      ": summaries mismatch: actual=" +
      @debug.to_string(actual.summaries) +
      " expected=" +
      @debug.to_string(expected.summaries),
    )
  }
  if actual.active_summaries != expected.active_summaries {
    fail(
      label +
      ": active_summaries mismatch: actual=" +
      @debug.to_string(actual.active_summaries) +
      " expected=" +
      @debug.to_string(expected.active_summaries),
    )
  }
  if actual.dict_active_count != expected.dict_active_count {
    fail(
      label +
      ": dict_active_count mismatch: " +
      actual.dict_active_count.to_string() +
      " != " +
      expected.dict_active_count.to_string(),
    )
  }
  if actual.dict_total_credit != expected.dict_total_credit {
    fail(
      label +
      ": dict_total_credit mismatch: " +
      actual.dict_total_credit.to_string() +
      " != " +
      expected.dict_total_credit.to_string(),
    )
  }
  if actual.dict_active_total != expected.dict_active_total {
    fail(
      label +
      ": dict_active_total mismatch: " +
      actual.dict_active_total.to_string() +
      " != " +
      expected.dict_active_total.to_string(),
    )
  }
  if actual.sm_states != expected.sm_states {
    fail(
      label +
      ": sm_states mismatch: actual=" +
      @debug.to_string(actual.sm_states) +
      " expected=" +
      @debug.to_string(expected.sm_states),
    )
  }
  if actual.seq_counter != expected.seq_counter {
    fail(
      label +
      ": seq_counter mismatch: " +
      actual.seq_counter.to_string() +
      " != " +
      expected.seq_counter.to_string(),
    )
  }
  if actual.legacy_table_exists != expected.legacy_table_exists ||
    actual.tag_table_exists != expected.tag_table_exists ||
    actual.join_table_exists != expected.join_table_exists {
    fail(label + ": physical table presence mismatch")
  }
  if actual.constraint_violations != 0 {
    fail(
      label +
      ": expected 0 constraint violations, got " +
      actual.constraint_violations.to_string(),
    )
  }
}

///|
/// Verifies post-resume `setup(Attach)` = `Exact` (0 superset violations) AND live reactive
/// `create_fact` / `update_fact` / `delete_fact` convergence on the resumed controller.
async fn k1_verify_post_resume_attach_and_live_writes(
  label : String,
  resumed_ctrl : @runtime.Controller,
  driver : &@driver.DatabaseDriver,
  clock : @runtime.ManualClock,
  is_pg : Bool,
  seed_ids : K1SeedIds,
) -> Unit {
  let engine = k1_make_engine()
  // 1. Fresh controller attach MUST pass in Exact mode with 0 superset violations
  let attach_ctrl = k1_build_controller(
    k1_make_v2_schema(is_pg~),
    driver,
    clock,
  )
  let attach_res = engine.setup(
    attach_ctrl,
    options=SetupMigrationOptions::attach(),
  )
  assert_eq(attach_res.mode, Some(SetupManifestMode::Exact))
  assert_false(attach_res.installed)

  // 2. Verify live reactive create_fact on resumed_ctrl (new KItem + KTag + KItemTags)
  let tag = resumed_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("KTag", Map([("slug", @driver.SqlValue::Text("urgent"))]))
  let tag_id = tag.id().unwrap()
  let new_item = resumed_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "KItem",
      Map([
        ("title", @driver.SqlValue::Text("Delta")),
        ("bucket", @driver.SqlValue::Text("main")),
        ("amount", @driver.SqlValue::Int(15L)),
        ("active", @driver.SqlValue::Bool(true)),
        ("account", @driver.SqlValue::Text(seed_ids.a2_id)),
      ]),
    )
  let new_item_id = new_item.id().unwrap()
  // ScopedSequence was seeded with Max(amount) = 60 -> next allocated seq_no MUST be 61!
  let new_item_loaded = resumed_ctrl
    .find_one(
      "KItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(new_item_id)),
    )
    .unwrap()
  assert_eq(new_item_loaded.get("seq_no"), Some(@driver.SqlValue::Int(61L)))
  assert_eq(
    new_item_loaded.get("stage"),
    Some(@driver.SqlValue::Text("ST:draft")),
  )
  // Reactive downstream computations on resumed_ctrl MUST converge live:
  // activeSummaryCount: 2 -> 3, activeSummaryTotal: 100 -> 115, a2.itemCount: 1 -> 2
  if k1_sql_int64(resumed_ctrl.get_global_value("activeSummaryCount")) != 3L {
    fail(label + ": post-resume create_fact did not update activeSummaryCount")
  }
  if k1_sql_int64(resumed_ctrl.get_global_value("activeSummaryTotal")) != 115L {
    fail(label + ": post-resume create_fact did not update activeSummaryTotal")
  }
  let a2_after_create = resumed_ctrl
    .find_one(
      "KAccount",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(seed_ids.a2_id)),
    )
    .unwrap()
  assert_eq(a2_after_create.get("itemCount"), Some(@driver.SqlValue::Int(2L)))

  // Also test new n:n join table link write
  let _ = resumed_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "KItemTags",
      new_item_id,
      tag_id,
      properties=Map([("weight", @driver.SqlValue::Int(9L))]),
    )

  // 3. Live reactive update_fact: flip Delta active=false -> KSummary shrinks -> activeSummaryCount: 3 -> 2, activeSummaryTotal: 115 -> 100
  let _ = resumed_ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "KItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(new_item_id)),
      Map([("active", @driver.SqlValue::Bool(false))]),
    )
  assert_eq(
    k1_sql_int64(resumed_ctrl.get_global_value("activeSummaryCount")),
    2L,
  )
  assert_eq(
    k1_sql_int64(resumed_ctrl.get_global_value("activeSummaryTotal")),
    100L,
  )

  // 4. Live reactive delete_fact: delete Delta (after removing join link) -> a2.itemCount: 2 -> 1
  let _ = resumed_ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_relation("KItemTags", new_item_id, tag_id)
  let _ = resumed_ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "KItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(new_item_id)),
    )
  let a2_after_del = resumed_ctrl
    .find_one(
      "KAccount",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(seed_ids.a2_id)),
    )
    .unwrap()
  assert_eq(a2_after_del.get("itemCount"), Some(@driver.SqlValue::Int(1L)))
}

///|
/// Builds a clean fresh-install v2 twin database with the exact post-migration domain facts
/// to verify field-by-field equivalence against migrated/resumed databases.
async fn k1_build_fresh_install_v2_twin_snapshot(
  clock : @runtime.ManualClock,
  is_pg : Bool,
  pg_url : String?,
) -> K1LogicalSnapshot {
  let drv : &@driver.DatabaseDriver = match pg_url {
    Some(url) => {
      let p : &@driver.DatabaseDriver = @driver.PostgresDriver::open(url)
      k1_reset_pg_db(p)
      p
    }
    None => (@driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
  }
  let engine = k1_make_engine()
  let ctrl = k1_build_controller(k1_make_v2_schema(is_pg~), drv, clock)
  let _ = engine.setup(ctrl, options=SetupMigrationOptions::install())

  let a1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "KAccount",
      Map([
        ("code", @driver.SqlValue::Text("ACC-1")),
        ("tier", @driver.SqlValue::Text("pro")),
        ("credit", @driver.SqlValue::Int(100L)),
        ("region", @driver.SqlValue::Text("global")),
      ]),
    )
  let a2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "KAccount",
      Map([
        ("code", @driver.SqlValue::Text("ACC-2")),
        ("tier", @driver.SqlValue::Text("std")),
        ("credit", @driver.SqlValue::Int(250L)),
        ("region", @driver.SqlValue::Text("global")),
      ]),
    )
  let a1_id = a1.id().unwrap()
  let a2_id = a2.id().unwrap()

  let i1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "KItem",
      Map([
        ("title", @driver.SqlValue::Text("Alpha")),
        ("bucket", @driver.SqlValue::Text("main")),
        ("amount", @driver.SqlValue::Int(40L)),
        ("active", @driver.SqlValue::Bool(true)),
        ("account", @driver.SqlValue::Text(a1_id)),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "KItem",
      Map([
        ("title", @driver.SqlValue::Text("Beta")),
        ("bucket", @driver.SqlValue::Text("main")),
        ("amount", @driver.SqlValue::Int(60L)),
        ("active", @driver.SqlValue::Bool(true)),
        ("account", @driver.SqlValue::Text(a1_id)),
      ]),
    )
  let i3 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "KItem",
      Map([
        ("title", @driver.SqlValue::Text("Gamma")),
        ("bucket", @driver.SqlValue::Text("main")),
        ("amount", @driver.SqlValue::Int(25L)),
        ("active", @driver.SqlValue::Bool(false)),
        ("account", @driver.SqlValue::Text(a2_id)),
      ]),
    )
  let i1_id = i1.id().unwrap()
  let i3_id = i3.id().unwrap()

  // Advance StateMachine via real v2 trigger signals: i1 -> approved, i3 -> approved -> closed
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "KItemSignal",
      Map([
        ("item_id", @driver.SqlValue::Text(i1_id)),
        ("action", @driver.SqlValue::Text("submit")),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "KItemSignal",
      Map([
        ("item_id", @driver.SqlValue::Text(i3_id)),
        ("action", @driver.SqlValue::Text("submit")),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "KItemSignal",
      Map([
        ("item_id", @driver.SqlValue::Text(i3_id)),
        ("action", @driver.SqlValue::Text("close")),
      ]),
    )

  // Align ScopedSequence counter to Max(seq_no) = 60 for twin comparison
  let d = drv.dialect()
  let qdict = d.quote_identifier(@storage.real_dictionary_table_name)
  let _ = drv.execute(
    "UPDATE " +
    qdict +
    " SET \"value_int\" = 60 WHERE \"key\" LIKE '" +
    @storage.internal_state_namespace(SequenceCounter, "kitem_seq") +
    "%'",
    [],
  )

  let snap = k1_capture_snapshot(ctrl, drv)
  drv.close()
  snap
}

///|
/// Runs the complete kill-resume verification suite on either:
/// - `pg_url = None`: real file-backed SQLite database (closing & reopening fresh `SqliteDriver`
///   and fresh `Controller` on EVERY resume to simulate real cross-process crash recovery);
/// - `pg_url = Some(url)`: real isolated PostgreSQL database (opening fresh `PostgresDriver`
///   and fresh `Controller` on EVERY resume).
async fn run_k1_suite_on_backend(
  backend_name : String,
  sqlite_path : String?,
  pg_url : String?,
) -> Unit {
  let is_pg = pg_url is Some(_)
  let clock = @runtime.ManualClock::new(initial_ms=10000L)
  let engine = k1_make_engine()
  let handlers = k1_make_migration_handlers()
  let v2_schema = k1_make_v2_schema(is_pg~)
  let v3_schema = k1_make_v3_schema(is_pg~)
  let v1_hash = engine.build_manifest(k1_make_v1_schema()).model_hash
  let v2_hash = engine.build_manifest(v2_schema).model_hash
  let v3_hash = engine.build_manifest(v3_schema).model_hash

  let open_fresh_driver = async fn() -> &@driver.DatabaseDriver {
    match pg_url {
      Some(url) => (@driver.PostgresDriver::open(url) : &@driver.DatabaseDriver)
      None =>
        (
          @driver.SqliteDriver::open(sqlite_path.unwrap()) :
          &@driver.DatabaseDriver)
    }
  }
  let reset_backend = async fn() -> Unit {
    match pg_url {
      Some(url) => {
        let d : &@driver.DatabaseDriver = @driver.PostgresDriver::open(url)
        k1_reset_pg_db(d)
        d.close()
      }
      None => k1_reset_sqlite_file_db(sqlite_path.unwrap())
    }
  }

  // 0. Build fresh-install v2 twin & uninterrupted v1->v2 reference snapshots
  let twin_snap = k1_build_fresh_install_v2_twin_snapshot(clock, is_pg, pg_url)

  reset_backend()
  let ref_drv = open_fresh_driver()
  let ref_seed = k1_seed_v1_database(ref_drv, clock)
  let ref_ctrl = k1_build_controller(v2_schema, ref_drv, clock)
  let ref_diff = engine.generate_migration_diff(ref_ctrl, handlers~)
  let ref_appr = approve_migration_diff(
    ref_diff,
    k1_build_decisions(ref_diff, deleted_summary_ids=[ref_seed.gamma_summary_id]),
  )
  // Verify dry_run does NOT create _MigrationRunState_ or _MigrationOpLog_ rows
  let dry_plan = engine.migrate(
    ref_ctrl,
    options=MigrationOptions::new(
      approved_diff=Some(ref_appr),
      handlers~,
      dry_run=true,
    ),
  )
  assert_true(dry_plan.dry_run)
  assert_eq(load_latest_migration_run(ref_drv), None)

  // Execute clean uninterrupted migration & capture reference snapshot + call count
  let count_drv = FaultInjectingDriver::wrap(
    ref_drv,
    fail_on_call=0,
    armed=false,
    intercept_queries=false,
    intercept_executes=true,
    intercept_commits=true,
  )
  count_drv.arm(999999)
  let ref_ctrl2 = k1_build_controller(v2_schema, count_drv, clock)
  let ref_plan = engine.migrate(
    ref_ctrl2,
    options=MigrationOptions::new(approved_diff=Some(ref_appr), handlers~),
  )
  assert_false(ref_plan.dry_run)
  let total_write_calls = count_drv.call_count()
  assert_true(total_write_calls >= 10)
  let ref_run = load_latest_migration_run(ref_drv).unwrap()
  assert_eq(ref_run.phase, MigrationPhase::Succeeded)
  assert_eq(ref_run.status, MigrationRunStatus::Succeeded)
  assert_eq(ref_run.target_model_hash, v2_hash)
  assert_eq(ref_run.error_message, None)
  let ref_ops = load_migration_op_log(ref_drv, ref_run.id)
  assert_true(ref_ops.length() >= 4)
  let uninterrupted_snap = k1_capture_snapshot(ref_ctrl2, ref_drv)
  k1_assert_snapshots_equal(
    backend_name + "/uninterrupted-vs-twin",
    uninterrupted_snap,
    twin_snap,
  )
  k1_verify_post_resume_attach_and_live_writes(
    backend_name + "/uninterrupted",
    ref_ctrl2,
    ref_drv,
    clock,
    is_pg,
    ref_seed,
  )
  ref_drv.close()

  // ==========================================================================
  // 1. ALL 11 Phase Boundary Fault Injections with Fresh Driver + Fresh Controller Resume
  //    (a) Path A: carry original approved_diff directly to fresh Controller
  // ==========================================================================
  for pt in all_migration_fault_points() {
    let label = backend_name + "/phase-pathA/" + pt.as_str()
    reset_backend()
    let drv1 = open_fresh_driver()
    let seed_ids = k1_seed_v1_database(drv1, clock)
    let ctrl1 = k1_build_controller(v2_schema, drv1, clock)
    let diff1 = engine.generate_migration_diff(ctrl1, handlers~)
    let appr1 = approve_migration_diff(
      diff1,
      k1_build_decisions(diff1, deleted_summary_ids=[seed_ids.gamma_summary_id]),
    )
    let inj = MigrationFaultInjector::at_point(pt)
    let mut caught_fault = false
    try {
      let _ = engine.migrate(
        ctrl1,
        options=MigrationOptions::new(
          approved_diff=Some(appr1),
          handlers~,
          fault_injector=Some(inj),
        ),
      )
    } catch {
      MigrationError::FaultInjected(phase~, ..) => {
        assert_eq(phase, pt.as_str())
        caught_fault = true
      }
      err => fail(label + ": expected FaultInjected, got " + err.message())
    }
    assert_true(caught_fault)
    assert_eq(inj.trigger_count(), 1)

    // Verify exact durable intermediate state right after crash
    let manifest_mid = load_migration_manifest(drv1).unwrap()
    let run_mid_opt = load_latest_migration_run(drv1)
    match pt {
      MigrationFaultPoint::BeforePending => {
        assert_eq(manifest_mid.model_hash, v1_hash)
        assert_eq(run_mid_opt, None)
      }
      MigrationFaultPoint::AfterPending
      | MigrationFaultPoint::BeforeSchemaApplied => {
        assert_eq(manifest_mid.model_hash, v1_hash)
        let rmid = run_mid_opt.unwrap()
        assert_eq(rmid.phase, MigrationPhase::Pending)
        assert_eq(rmid.status, MigrationRunStatus::Failed)
      }
      MigrationFaultPoint::AfterSchemaApplied
      | MigrationFaultPoint::BeforeComputationApplied
      | MigrationFaultPoint::AfterComputationApplied
      | MigrationFaultPoint::BeforeConstraintsApplied
      | MigrationFaultPoint::AfterConstraintsApplied
      | MigrationFaultPoint::BeforeManifestWritten
      | MigrationFaultPoint::AfterManifestWrittenInTx => {
        // Main SERIALIZABLE tx rolled back -> manifest STILL v1, durable phase = schema-applied!
        assert_eq(manifest_mid.model_hash, v1_hash)
        let rmid = run_mid_opt.unwrap()
        assert_eq(rmid.phase, MigrationPhase::SchemaApplied)
        assert_eq(rmid.status, MigrationRunStatus::Failed)
      }
      MigrationFaultPoint::AfterManifestWrittenPostCommit => {
        // Main SERIALIZABLE tx COMMITTED -> manifest IS v2, durable phase = manifest-written!
        assert_eq(manifest_mid.model_hash, v2_hash)
        let rmid = run_mid_opt.unwrap()
        assert_eq(rmid.phase, MigrationPhase::ManifestWritten)
        assert_eq(rmid.status, MigrationRunStatus::Failed)
      }
    }
    // Close first driver completely to simulate full process death!
    drv1.close()

    // Reopen brand-new driver + brand-new Controller and resume with original approved_diff!
    let drv2 = open_fresh_driver()
    let ctrl2 = k1_build_controller(v2_schema, drv2, clock)
    let resumed_plan = engine.migrate(
      ctrl2,
      options=MigrationOptions::new(approved_diff=Some(appr1), handlers~),
    )
    assert_eq(resumed_plan.to_model_hash, v2_hash)

    let run_done = load_latest_migration_run(drv2).unwrap()
    assert_eq(run_done.phase, MigrationPhase::Succeeded)
    assert_eq(run_done.status, MigrationRunStatus::Succeeded)
    assert_eq(run_done.error_message, None)
    assert_eq(load_unfinished_migration_run(drv2), None)
    assert_eq(list_migration_runs(drv2).length(), 1)

    let snap = k1_capture_snapshot(ctrl2, drv2)
    k1_assert_snapshots_equal(
      label + "/vs-uninterrupted",
      snap,
      uninterrupted_snap,
    )
    k1_assert_snapshots_equal(label + "/vs-twin", snap, twin_snap)
    k1_verify_post_resume_attach_and_live_writes(
      label, ctrl2, drv2, clock, is_pg, seed_ids,
    )
    drv2.close()
  }

  // ==========================================================================
  // 2. Path B: Regenerate `generate_migration_diff` -> approve -> `migrate` on Fresh Controller
  // after crash across key boundaries (catalog idempotency + post-commit finalization)
  // ==========================================================================
  let path_b_points : Array[MigrationFaultPoint] = [
    MigrationFaultPoint::AfterPending,
    MigrationFaultPoint::BeforeSchemaApplied,
    MigrationFaultPoint::AfterSchemaApplied,
    MigrationFaultPoint::AfterComputationApplied,
    MigrationFaultPoint::AfterManifestWrittenInTx,
    MigrationFaultPoint::AfterManifestWrittenPostCommit,
  ]
  for pt in path_b_points {
    let label = backend_name + "/phase-pathB/" + pt.as_str()
    reset_backend()
    let drv1 = open_fresh_driver()
    let seed_ids = k1_seed_v1_database(drv1, clock)
    let ctrl1 = k1_build_controller(v2_schema, drv1, clock)
    let diff1 = engine.generate_migration_diff(ctrl1, handlers~)
    let appr1 = approve_migration_diff(
      diff1,
      k1_build_decisions(diff1, deleted_summary_ids=[seed_ids.gamma_summary_id]),
    )
    let inj = MigrationFaultInjector::at_phase_name(pt.as_str())
    let mut caught = false
    try {
      let _ = engine.migrate(
        ctrl1,
        options=MigrationOptions::new(
          approved_diff=Some(appr1),
          handlers~,
          fault_injector=Some(inj),
        ),
      )
    } catch {
      MigrationError::FaultInjected(..) => caught = true
      err => fail(label + ": expected FaultInjected, got " + err.message())
    }
    assert_true(caught)
    drv1.close()

    // Reopen fresh driver + fresh Controller, regenerate diff from scratch, approve, and migrate!
    let drv2 = open_fresh_driver()
    let ctrl2 = k1_build_controller(v2_schema, drv2, clock)
    let diff2 = engine.generate_migration_diff(ctrl2, handlers~)
    let appr2 = approve_migration_diff(
      diff2,
      k1_build_decisions(diff2, deleted_summary_ids=[seed_ids.gamma_summary_id]),
    )
    let _ = engine.migrate(
      ctrl2,
      options=MigrationOptions::new(approved_diff=Some(appr2), handlers~),
    )
    let run_done = load_latest_migration_run(drv2).unwrap()
    assert_eq(run_done.phase, MigrationPhase::Succeeded)
    assert_eq(run_done.status, MigrationRunStatus::Succeeded)
    assert_eq(list_migration_runs(drv2).length(), 1)

    let snap = k1_capture_snapshot(ctrl2, drv2)
    k1_assert_snapshots_equal(
      label + "/vs-uninterrupted",
      snap,
      uninterrupted_snap,
    )
    k1_assert_snapshots_equal(label + "/vs-twin", snap, twin_snap)
    k1_verify_post_resume_attach_and_live_writes(
      label, ctrl2, drv2, clock, is_pg, seed_ids,
    )
    drv2.close()
  }

  // ==========================================================================
  // 3. Multi-Crash Chain (4 consecutive crashes across 4 phases on the SAME migration run!)
  // ==========================================================================
  {
    let label = backend_name + "/multi-crash-chain"
    reset_backend()
    let drv0 = open_fresh_driver()
    let seed_ids = k1_seed_v1_database(drv0, clock)
    let ctrl0 = k1_build_controller(v2_schema, drv0, clock)
    let diff0 = engine.generate_migration_diff(ctrl0, handlers~)
    let appr0 = approve_migration_diff(
      diff0,
      k1_build_decisions(diff0, deleted_summary_ids=[seed_ids.gamma_summary_id]),
    )
    drv0.close()

    let chain_pts : Array[MigrationFaultPoint] = [
      MigrationFaultPoint::AfterPending,
      MigrationFaultPoint::AfterSchemaApplied,
      MigrationFaultPoint::AfterConstraintsApplied,
      MigrationFaultPoint::AfterManifestWrittenPostCommit,
    ]
    let mut first_run_id = ""
    for pt in chain_pts {
      let drvc = open_fresh_driver()
      let ctrlc = k1_build_controller(v2_schema, drvc, clock)
      let mut crashed = false
      try {
        let _ = engine.migrate(
          ctrlc,
          options=MigrationOptions::new(
            approved_diff=Some(appr0),
            handlers~,
            fault_injector=Some(MigrationFaultInjector::at_point(pt)),
          ),
        )
      } catch {
        MigrationError::FaultInjected(..) => crashed = true
        err => fail(label + "/" + pt.as_str() + ": unexpected " + err.message())
      }
      assert_true(crashed)
      let r = load_latest_migration_run(drvc).unwrap()
      if first_run_id.length() == 0 {
        first_run_id = r.id
      } else {
        assert_eq(r.id, first_run_id)
      }
      drvc.close()
    }
    // Attempt 5: clean finish on fresh driver + fresh Controller
    let drv_final = open_fresh_driver()
    let ctrl_final = k1_build_controller(v2_schema, drv_final, clock)
    let _ = engine.migrate(
      ctrl_final,
      options=MigrationOptions::new(approved_diff=Some(appr0), handlers~),
    )
    let r_final = load_latest_migration_run(drv_final).unwrap()
    assert_eq(r_final.id, first_run_id)
    assert_eq(r_final.phase, MigrationPhase::Succeeded)
    assert_eq(r_final.status, MigrationRunStatus::Succeeded)
    assert_eq(list_migration_runs(drv_final).length(), 1)
    let snap = k1_capture_snapshot(ctrl_final, drv_final)
    k1_assert_snapshots_equal(label + "/vs-twin", snap, twin_snap)
    k1_verify_post_resume_attach_and_live_writes(
      label, ctrl_final, drv_final, clock, is_pg, seed_ids,
    )
    drv_final.close()
  }

  // ==========================================================================
  // 4. Sweeping DB Call-Point Fault Injection (`FaultInjectingDriver`)
  //    Covers pre-recompute DDL calls, AFTER-execute DDL (between ALTER TABLE ADD COLUMN
  //    and `_MigrationOpLog_` write!), main SERIALIZABLE tx calls, COMMIT, finish_migration_run,
  //    and hard-kill (`status == Running` SIGKILL simulation) on fresh Controller resume!
  // ==========================================================================
  let call_points : Array[(Int32, Bool, Bool)] = [
    // (fail_on_call, fail_after_execute, hard_kill_after_trigger)
    (1, false, false),
    (3, false, false),
    (5, true, false),
    (7, true, true),
    (10, false, false),
    (total_write_calls / 2, false, true),
    (total_write_calls - 2, false, false),
    (total_write_calls - 1, false, false),
    (total_write_calls - 1, true, true),
    (total_write_calls, false, false),
  ]
  for entry in call_points {
    let (n_call, after_exec, hard_kill) = entry
    if n_call <= 0 || n_call > total_write_calls {
      continue
    }
    let label = backend_name +
      "/db-call#" +
      n_call.to_string() +
      "(after=" +
      after_exec.to_string() +
      ",kill=" +
      hard_kill.to_string() +
      ")"
    reset_backend()
    let raw_drv1 = open_fresh_driver()
    let seed_ids = k1_seed_v1_database(raw_drv1, clock)
    let prep_ctrl = k1_build_controller(v2_schema, raw_drv1, clock)
    let diff1 = engine.generate_migration_diff(prep_ctrl, handlers~)
    let appr1 = approve_migration_diff(
      diff1,
      k1_build_decisions(diff1, deleted_summary_ids=[seed_ids.gamma_summary_id]),
    )

    let fault_drv = FaultInjectingDriver::wrap(
      raw_drv1,
      fail_on_call=n_call,
      armed=true,
      intercept_queries=false,
      intercept_executes=true,
      intercept_commits=true,
      fail_after_execute=after_exec,
      hard_kill_after_trigger=hard_kill,
    )
    let ctrl1 = k1_build_controller(v2_schema, fault_drv, clock)
    let mut caught_db_fault = false
    try {
      let _ = engine.migrate(
        ctrl1,
        options=MigrationOptions::new(approved_diff=Some(appr1), handlers~),
      )
    } catch {
      MigrationError::FaultInjected(..) => caught_db_fault = true
      err => fail(label + ": expected FaultInjected, got " + err.message())
    }
    if !caught_db_fault {
      fail(
        label +
        ": expected FaultInjected at call #" +
        n_call.to_string() +
        " (actual call_count=" +
        fault_drv.call_count().to_string() +
        ", total_write_calls=" +
        total_write_calls.to_string() +
        ")",
      )
    }
    assert_eq(fault_drv.triggered_at(), Some(n_call))
    raw_drv1.close()

    // Resume on brand-new live driver + brand-new Controller (alternate Path A and Path B!)
    let raw_drv2 = open_fresh_driver()
    let ctrl2 = k1_build_controller(v2_schema, raw_drv2, clock)
    let resume_appr = if n_call % 2 == 0 {
      let d2 = engine.generate_migration_diff(ctrl2, handlers~)
      approve_migration_diff(
        d2,
        k1_build_decisions(d2, deleted_summary_ids=[seed_ids.gamma_summary_id]),
      )
    } else {
      appr1
    }
    let _ = engine.migrate(
      ctrl2,
      options=MigrationOptions::new(approved_diff=Some(resume_appr), handlers~),
    )
    let run_done = load_latest_migration_run(raw_drv2).unwrap()
    assert_eq(run_done.phase, MigrationPhase::Succeeded)
    assert_eq(run_done.status, MigrationRunStatus::Succeeded)
    assert_eq(load_unfinished_migration_run(raw_drv2), None)

    let snap = k1_capture_snapshot(ctrl2, raw_drv2)
    k1_assert_snapshots_equal(
      label + "/vs-uninterrupted",
      snap,
      uninterrupted_snap,
    )
    k1_assert_snapshots_equal(label + "/vs-twin", snap, twin_snap)
    k1_verify_post_resume_attach_and_live_writes(
      label, ctrl2, raw_drv2, clock, is_pg, seed_ids,
    )
    raw_drv2.close()
  }

  // 4b. Also verify `intercept_queries=true` (faulting on SELECT / catalog / op_log / tx.query calls)
  for q_call in ([2, 12, 28] : Array[Int32]) {
    let label = backend_name + "/db-query-call#" + q_call.to_string()
    reset_backend()
    let raw_drv1 = open_fresh_driver()
    let seed_ids = k1_seed_v1_database(raw_drv1, clock)
    let prep_ctrl = k1_build_controller(v2_schema, raw_drv1, clock)
    let diff1 = engine.generate_migration_diff(prep_ctrl, handlers~)
    let appr1 = approve_migration_diff(
      diff1,
      k1_build_decisions(diff1, deleted_summary_ids=[seed_ids.gamma_summary_id]),
    )
    let fault_drv = FaultInjectingDriver::wrap(
      raw_drv1,
      fail_on_call=q_call,
      armed=true,
      intercept_queries=true,
      intercept_executes=true,
      intercept_commits=true,
    )
    let ctrl1 = k1_build_controller(v2_schema, fault_drv, clock)
    let mut caught_q_fault = false
    try {
      let _ = engine.migrate(
        ctrl1,
        options=MigrationOptions::new(approved_diff=Some(appr1), handlers~),
      )
    } catch {
      MigrationError::FaultInjected(..) => caught_q_fault = true
      err => fail(label + ": expected FaultInjected, got " + err.message())
    }
    assert_true(caught_q_fault)
    raw_drv1.close()

    let raw_drv2 = open_fresh_driver()
    let ctrl2 = k1_build_controller(v2_schema, raw_drv2, clock)
    let _ = engine.migrate(
      ctrl2,
      options=MigrationOptions::new(approved_diff=Some(appr1), handlers~),
    )
    let run_done = load_latest_migration_run(raw_drv2).unwrap()
    assert_eq(run_done.phase, MigrationPhase::Succeeded)
    assert_eq(run_done.status, MigrationRunStatus::Succeeded)
    let snap = k1_capture_snapshot(ctrl2, raw_drv2)
    k1_assert_snapshots_equal(label + "/vs-twin", snap, twin_snap)
    raw_drv2.close()
  }

  // ==========================================================================
  // 5. Conflict & Error-Recovery Guardrails + Multi-Hop Isolation
  //    - Switching target_model_hash while unfinished run exists -> MigrationRunConflict
  //    - Never silently mixes v2's op_log into v3 or leaves half-migrated corrupt state
  //    - Resuming v2 succeeds; then migrating v2 -> v3 with its own crash + discard/resume succeeds!
  // ==========================================================================
  {
    let label = backend_name + "/conflict-guardrails"
    reset_backend()
    let drv1 = open_fresh_driver()
    let seed_ids = k1_seed_v1_database(drv1, clock)
    let ctrl_v2 = k1_build_controller(v2_schema, drv1, clock)
    let diff_v2 = engine.generate_migration_diff(ctrl_v2, handlers~)
    let appr_v2 = approve_migration_diff(
      diff_v2,
      k1_build_decisions(diff_v2, deleted_summary_ids=[
        seed_ids.gamma_summary_id,
      ]),
    )
    // Crash v1 -> v2 at AfterSchemaApplied (so v2's DDL & op_log are committed!)
    let mut crashed_v2 = false
    try {
      let _ = engine.migrate(
        ctrl_v2,
        options=MigrationOptions::new(
          approved_diff=Some(appr_v2),
          handlers~,
          fault_injector=Some(
            MigrationFaultInjector::at_point(
              MigrationFaultPoint::AfterSchemaApplied,
            ),
          ),
        ),
      )
    } catch {
      MigrationError::FaultInjected(..) => crashed_v2 = true
      err => fail(label + ": expected FaultInjected, got " + err.message())
    }
    assert_true(crashed_v2)
    let active_v2_run = load_unfinished_migration_run(drv1).unwrap()
    assert_eq(active_v2_run.target_model_hash, v2_hash)
    assert_eq(active_v2_run.phase, MigrationPhase::SchemaApplied)
    drv1.close()

    // Now open a fresh Controller targeting DIFFERENT model v3 -> MUST raise MigrationRunConflict!
    let drv_conflict = open_fresh_driver()
    let ctrl_v3 = k1_build_controller(v3_schema, drv_conflict, clock)
    let diff_v3 = engine.generate_migration_diff(ctrl_v3, handlers~)
    let appr_v3 = approve_migration_diff(
      diff_v3,
      k1_build_decisions(diff_v3, deleted_summary_ids=[
        seed_ids.gamma_summary_id,
      ]),
    )
    let mut caught_conflict = false
    try {
      let _ = engine.migrate(
        ctrl_v3,
        options=MigrationOptions::new(approved_diff=Some(appr_v3), handlers~),
      )
    } catch {
      MigrationError::MigrationRunConflict(
        active_run_id~,
        active_target_model_hash~,
        active_phase~,
        requested_target_model_hash~,
        ..
      ) => {
        assert_eq(active_run_id, active_v2_run.id)
        assert_eq(active_target_model_hash, v2_hash)
        assert_eq(active_phase, "schema-applied")
        assert_eq(requested_target_model_hash, v3_hash)
        caught_conflict = true
      }
      err =>
        fail(
          label +
          ": expected MigrationRunConflict on target switch, got " +
          err.message(),
        )
    }
    assert_true(caught_conflict)
    // Verify KAuditNote (v3-only table) was NOT created and v2 run is untouched!
    let cat_after_conflict = introspect_database_catalog(drv_conflict)
    assert_false(cat_after_conflict.tables.contains("KAuditNote"))
    assert_eq(
      load_unfinished_migration_run(drv_conflict).unwrap().id,
      active_v2_run.id,
    )

    // Resume original v2 target -> MUST succeed cleanly!
    let ctrl_v2_resume = k1_build_controller(v2_schema, drv_conflict, clock)
    let _ = engine.migrate(
      ctrl_v2_resume,
      options=MigrationOptions::new(approved_diff=Some(appr_v2), handlers~),
    )
    let v2_done = load_latest_migration_run(drv_conflict).unwrap()
    assert_eq(v2_done.id, active_v2_run.id)
    assert_eq(v2_done.phase, MigrationPhase::Succeeded)
    assert_eq(v2_done.status, MigrationRunStatus::Succeeded)

    // Refuses to discard a succeeded run
    let mut refused_discard_succeeded = false
    try {
      let _ = discard_unfinished_migration_run(drv_conflict, v2_done.id)
    } catch {
      MigrationError::InvalidApprovedDiff(..) =>
        refused_discard_succeeded = true
      err =>
        fail(
          label +
          ": expected InvalidApprovedDiff when discarding succeeded run, got " +
          err.message(),
        )
    }
    assert_true(refused_discard_succeeded)

    // Now execute hop 2: v2 -> v3 with a crash at AfterSchemaApplied, test discard + fresh re-run!
    let ctrl_v3_hop = k1_build_controller(v3_schema, drv_conflict, clock)
    let diff_v2_v3 = engine.generate_migration_diff(ctrl_v3_hop, handlers~)
    let appr_v2_v3 = approve_migration_diff(
      diff_v2_v3,
      k1_build_decisions(diff_v2_v3),
    )
    let mut crashed_v3 = false
    try {
      let _ = engine.migrate(
        ctrl_v3_hop,
        options=MigrationOptions::new(
          approved_diff=Some(appr_v2_v3),
          handlers~,
          fault_injector=Some(
            MigrationFaultInjector::at_point(
              MigrationFaultPoint::AfterSchemaApplied,
            ),
          ),
        ),
      )
    } catch {
      MigrationError::FaultInjected(..) => crashed_v3 = true
      err => fail(label + "/v2->v3: unexpected " + err.message())
    }
    assert_true(crashed_v3)
    let v3_unfin = load_unfinished_migration_run(drv_conflict).unwrap()
    assert_true(v3_unfin.id != v2_done.id)
    assert_eq(v3_unfin.target_model_hash, v3_hash)
    // Explicitly test discard_unfinished_migration_run, then re-run v2 -> v3 cleanly!
    assert_true(discard_unfinished_migration_run(drv_conflict, v3_unfin.id))
    assert_eq(load_unfinished_migration_run(drv_conflict), None)
    assert_eq(load_migration_op_log(drv_conflict, v3_unfin.id).length(), 0)

    let ctrl_v3_final = k1_build_controller(v3_schema, drv_conflict, clock)
    let _ = engine.migrate(
      ctrl_v3_final,
      options=MigrationOptions::new(approved_diff=Some(appr_v2_v3), handlers~),
    )
    let v3_done = load_latest_migration_run(drv_conflict).unwrap()
    assert_eq(v3_done.phase, MigrationPhase::Succeeded)
    assert_eq(v3_done.status, MigrationRunStatus::Succeeded)
    assert_eq(v3_done.target_model_hash, v3_hash)
    assert_eq(list_migration_runs(drv_conflict).length(), 2)
    // Verify KAuditNote works live on v3!
    let note = ctrl_v3_final
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "KAuditNote",
        Map([("body", @driver.SqlValue::Text("migrated"))]),
      )
    assert_eq(note.get("channel"), Some(@driver.SqlValue::Text("sys")))
    // Fresh attach on v3 is Exact!
    let attach_v3 = k1_build_controller(v3_schema, drv_conflict, clock)
    let att3 = engine.setup(attach_v3, options=SetupMigrationOptions::attach())
    assert_eq(att3.mode, Some(SetupManifestMode::Exact))
    // And v2 controller attaching to v3 (purely additive hop) is DeclaredCompatible!
    let attach_v2_on_v3 = k1_build_controller(v2_schema, drv_conflict, clock)
    let att2_on_3 = engine.setup(
      attach_v2_on_v3,
      options=SetupMigrationOptions::attach(),
    )
    assert_eq(att2_on_3.mode, Some(SetupManifestMode::DeclaredCompatible))
    let _ = seed_ids
    drv_conflict.close()

    // 5b. Also verify MigrationRunConflict when unfinished run is at post-commit `manifest-written`!
    reset_backend()
    let drv_mw = open_fresh_driver()
    let mw_seed = k1_seed_v1_database(drv_mw, clock)
    let ctrl_mw2 = k1_build_controller(v2_schema, drv_mw, clock)
    let diff_mw2 = engine.generate_migration_diff(ctrl_mw2, handlers~)
    let appr_mw2 = approve_migration_diff(
      diff_mw2,
      k1_build_decisions(diff_mw2, deleted_summary_ids=[
        mw_seed.gamma_summary_id,
      ]),
    )
    let mut mw_crashed = false
    try {
      let _ = engine.migrate(
        ctrl_mw2,
        options=MigrationOptions::new(
          approved_diff=Some(appr_mw2),
          handlers~,
          fault_injector=Some(
            MigrationFaultInjector::at_point(
              MigrationFaultPoint::AfterManifestWrittenPostCommit,
            ),
          ),
        ),
      )
    } catch {
      MigrationError::FaultInjected(..) => mw_crashed = true
      err => fail(label + "/mw: unexpected " + err.message())
    }
    assert_true(mw_crashed)
    // Attempting to migrate to v3 while v2 is still unfinished at `manifest-written` MUST raise MigrationRunConflict!
    let ctrl_mw3 = k1_build_controller(v3_schema, drv_mw, clock)
    let diff_mw3 = engine.generate_migration_diff(ctrl_mw3, handlers~)
    let appr_mw3 = approve_migration_diff(
      diff_mw3,
      k1_build_decisions(diff_mw3),
    )
    let mut mw_conflict = false
    try {
      let _ = engine.migrate(
        ctrl_mw3,
        options=MigrationOptions::new(approved_diff=Some(appr_mw3), handlers~),
      )
    } catch {
      MigrationError::MigrationRunConflict(active_phase~, ..) => {
        assert_eq(active_phase, "manifest-written")
        mw_conflict = true
      }
      err =>
        fail(
          label +
          "/mw: expected MigrationRunConflict at manifest-written, got " +
          err.message(),
        )
    }
    assert_true(mw_conflict)
    // Finalize v2 cleanly with original approved_diff -> succeeds!
    let ctrl_mw2_fin = k1_build_controller(v2_schema, drv_mw, clock)
    let _ = engine.migrate(
      ctrl_mw2_fin,
      options=MigrationOptions::new(approved_diff=Some(appr_mw2), handlers~),
    )
    assert_eq(
      load_latest_migration_run(drv_mw).unwrap().status,
      MigrationRunStatus::Succeeded,
    )
    drv_mw.close()
  }

  // Final cleanup on SQLite file db
  if !is_pg {
    reset_backend()
  }
}

///|
async test "phased _MigrationRunState_ & _MigrationOpLog_ fault-injected kill-resume across all phases and DB call points with fresh Controller on SQLite and real PostgreSQL" {
  // 1. Real file-backed SQLite (closing and reopening fresh SqliteDriver + fresh Controller across crashes)
  let sqlite_db_path = "/tmp/axiom_q07_k1_" + @driver.test_pg_wt_hash() + ".db"
  run_k1_suite_on_backend("sqlite-file", Some(sqlite_db_path), None) catch {
    err => fail("sqlite-file failed: " + @debug.to_string(err))
  }

  // 2. Real isolated PostgreSQL (127.0.0.1:55439, fresh PostgresDriver + fresh Controller across crashes)
  @driver.with_isolated_pg_db("q07_k1", async fn(pg_driver) {
    let url = pg_driver.url()
    run_k1_suite_on_backend("postgres", None, Some(url)) catch {
      err => fail("postgres failed: " + @debug.to_string(err))
    }
  })
}

///|
async test "FaultInjectingDriver forwards try_acquire_advisory_lock on SQLite and PostgreSQL" {
  // 1. SQLite forwarding + contention + release
  let sqlite_inner : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let wrapped_sqlite : &@driver.DatabaseDriver = FaultInjectingDriver::wrap(
    sqlite_inner,
  )
  let h1 = match wrapped_sqlite.try_acquire_advisory_lock(4242L) {
    Some(h) => h
    None => fail("expected FaultInjectingDriver SQLite lock acquisition")
  }
  assert_true(h1.is_held())
  assert_eq(h1.lock_key(), 4242L)
  assert_true(sqlite_inner.try_acquire_advisory_lock(4242L) is None)
  h1.release()
  assert_false(h1.is_held())
  let h2 = match sqlite_inner.try_acquire_advisory_lock(4242L) {
    Some(h) => h
    None => fail("expected inner SQLite lock acquisition after wrapped release")
  }
  h2.release()
  wrapped_sqlite.close()

  // 2. PostgreSQL forwarding + contention + release
  @driver.with_isolated_pg_db("c01_fi_adv", async fn(pg) {
    let pg_inner : &@driver.DatabaseDriver = pg
    let wrapped_pg : &@driver.DatabaseDriver = FaultInjectingDriver::wrap(
      pg_inner,
    )
    let lock_h = match wrapped_pg.try_acquire_advisory_lock(998877L) {
      Some(h) => h
      None => fail("expected FaultInjectingDriver PG lock acquisition")
    }
    assert_true(lock_h.is_held())
    assert_true(pg_inner.try_acquire_advisory_lock(998877L) is None)
    lock_h.release()
    assert_false(lock_h.is_held())
    let lock_after = match pg_inner.try_acquire_advisory_lock(998877L) {
      Some(h) => h
      None => fail("expected inner PG lock acquisition after wrapped release")
    }
    lock_after.release()
  })
}
