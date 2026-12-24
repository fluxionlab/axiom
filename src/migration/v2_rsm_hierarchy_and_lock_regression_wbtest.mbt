///|
/// Regression contracts for RecordStateMachine state-graph mapping and persisted-state
/// legality gating (both single-transaction and batched Keyset paths, Entity and Relation
/// hosts), HierarchyMatch manifest round-trip and dependency atom extraction, and
/// PostgreSQL single-connection-pool (`max_connections=1`) dedicated out-of-pool advisory
/// lock safety.

///|
fn build_rsm_sgm_controller(
  schema : @core.Schema,
  driver : &@driver.DatabaseDriver,
  clock : @runtime.ManualClock,
) -> @runtime.Controller {
  let registry = @computations.builtin_computation_registry(schema)
  @runtime.Controller::new(schema, driver, registry~, clock~)
}

///|
fn build_rsm_sgm_v1_schema() -> @core.Schema raise @core.SchemaError {
  let signal = @core.Entity::new("ArticleSignal", properties=[
    @core.Property::string("article_id", nullable=false),
    @core.Property::string("kind", nullable=false),
    @core.Property::string(
      "note",
      nullable=false,
      default_value=Some(@core.DefaultValueSpec::literal(Json::string(""))),
    ),
  ])
  let article = @core.Entity::new("RsmArticle", properties=[
    @core.Property::string("title", nullable=false),
    @core.Property::string(
      "status",
      nullable=false,
      default_value=Some(@core.DefaultValueSpec::literal(Json::string("draft"))),
    ),
    @core.Property::int(
      "version",
      nullable=false,
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
    @core.Property::string(
      "note",
      nullable=false,
      default_value=Some(@core.DefaultValueSpec::literal(Json::string(""))),
    ),
  ])
  let verified_view = @core.Entity::filtered(
    "VerifiedRsmArticle",
    base_entity="RsmArticle",
    match_exp=@core.BoolExp::atom(
      "status",
      @core.MatchOp::eq(Json::string("verified")),
    ),
  )
  let verified_count = @core.RealDictionary::new(
    "verified_rsm_article_count",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="VerifiedRsmArticle"),
      ),
    ),
  )
  let rsm = @core.RecordStateMachineSpec::new(
    state_property="status",
    initial_state="draft",
    states=[
      @core.StateNodeSpec::new("draft"),
      @core.StateNodeSpec::new("vetting"),
      @core.StateNodeSpec::new("verified"),
      @core.StateNodeSpec::new("archived"),
    ],
    owned_properties=["note"],
    version_property=Some("version"),
    transfers=[
      @core.RecordStateTransferSpec::new(
        current="draft",
        next="vetting",
        trigger_record="ArticleSignal",
        target_id_path="article_id",
        trigger_match=Some(
          @core.BoolExp::atom("kind", @core.MatchOp::eq(Json::string("submit"))),
        ),
        patch_fields=[
          @core.FieldPatchSpec::new(
            property="note",
            expr=@core.FieldPatchExpr::EventPath("note"),
          ),
        ],
      ),
      @core.RecordStateTransferSpec::new(
        current="vetting",
        next="verified",
        trigger_record="ArticleSignal",
        target_id_path="article_id",
        trigger_match=Some(
          @core.BoolExp::atom(
            "kind",
            @core.MatchOp::eq(Json::string("approve")),
          ),
        ),
        patch_fields=[
          @core.FieldPatchSpec::new(
            property="note",
            expr=@core.FieldPatchExpr::EventPath("note"),
          ),
        ],
      ),
      @core.RecordStateTransferSpec::new(
        current="verified",
        next="archived",
        trigger_record="ArticleSignal",
        target_id_path="article_id",
        trigger_match=Some(
          @core.BoolExp::atom(
            "kind",
            @core.MatchOp::eq(Json::string("archive")),
          ),
        ),
      ),
    ],
    version=Some("1"),
  )
  let module_ = @core.SchemaModule::new(
    "rsm_sgm_v1",
    entities=[signal, article, verified_view],
    dictionaries=[verified_count],
    computation_bindings=[
      @core.ComputationBinding::new(
        id=Some("rsm_article_lifecycle"),
        target=@core.BindingTarget::Properties(record="RsmArticle", properties=[
          "status", "version", "note",
        ]),
        spec=@core.ComputationSpec::RecordStateMachine(rsm),
      ),
    ],
  )
  @core.Schema::compile([module_])
}

///|
fn build_rsm_sgm_v2_schema() -> @core.Schema raise @core.SchemaError {
  let signal = @core.Entity::new("ArticleSignal", properties=[
    @core.Property::string("article_id", nullable=false),
    @core.Property::string("kind", nullable=false),
    @core.Property::string(
      "note",
      nullable=false,
      default_value=Some(@core.DefaultValueSpec::literal(Json::string(""))),
    ),
  ])
  let article = @core.Entity::new("RsmArticle", properties=[
    @core.Property::string("title", nullable=false),
    @core.Property::string(
      "status",
      nullable=false,
      default_value=Some(@core.DefaultValueSpec::literal(Json::string("draft"))),
    ),
    @core.Property::int(
      "version",
      nullable=false,
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
    @core.Property::string(
      "note",
      nullable=false,
      default_value=Some(@core.DefaultValueSpec::literal(Json::string(""))),
    ),
  ])
  let verified_view = @core.Entity::filtered(
    "VerifiedRsmArticle",
    base_entity="RsmArticle",
    match_exp=@core.BoolExp::atom(
      "status",
      @core.MatchOp::eq(Json::string("verified")),
    ),
  )
  let verified_count = @core.RealDictionary::new(
    "verified_rsm_article_count",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="VerifiedRsmArticle"),
      ),
    ),
  )
  let rsm = @core.RecordStateMachineSpec::new(
    state_property="status",
    initial_state="draft",
    states=[
      @core.StateNodeSpec::new("draft"),
      @core.StateNodeSpec::new("verified"),
    ],
    owned_properties=["note"],
    version_property=Some("version"),
    transfers=[
      @core.RecordStateTransferSpec::new(
        current="draft",
        next="verified",
        trigger_record="ArticleSignal",
        target_id_path="article_id",
        trigger_match=Some(
          @core.BoolExp::atom(
            "kind",
            @core.MatchOp::eq(Json::string("approve")),
          ),
        ),
        patch_fields=[
          @core.FieldPatchSpec::new(
            property="note",
            expr=@core.FieldPatchExpr::EventPath("note"),
          ),
        ],
      ),
    ],
    version=Some("1"),
  )
  let module_ = @core.SchemaModule::new(
    "rsm_sgm_v2",
    entities=[signal, article, verified_view],
    dictionaries=[verified_count],
    computation_bindings=[
      @core.ComputationBinding::new(
        id=Some("rsm_article_lifecycle"),
        target=@core.BindingTarget::Properties(record="RsmArticle", properties=[
          "status", "version", "note",
        ]),
        spec=@core.ComputationSpec::RecordStateMachine(rsm),
      ),
    ],
  )
  @core.Schema::compile([module_])
}

///|
fn build_rsm_sgm_v3_schema() -> @core.Schema raise @core.SchemaError {
  let signal = @core.Entity::new("ArticleSignal", properties=[
    @core.Property::string("article_id", nullable=false),
    @core.Property::string("kind", nullable=false),
    @core.Property::string(
      "note",
      nullable=false,
      default_value=Some(@core.DefaultValueSpec::literal(Json::string(""))),
    ),
  ])
  let article = @core.Entity::new("RsmArticle", properties=[
    @core.Property::string("title", nullable=false),
    @core.Property::string(
      "status",
      nullable=false,
      default_value=Some(@core.DefaultValueSpec::literal(Json::string("draft"))),
    ),
    @core.Property::int(
      "version",
      nullable=false,
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
    @core.Property::string(
      "note",
      nullable=false,
      default_value=Some(@core.DefaultValueSpec::literal(Json::string(""))),
    ),
  ])
  let published_view = @core.Entity::filtered(
    "PublishedRsmArticle",
    base_entity="RsmArticle",
    match_exp=@core.BoolExp::atom(
      "status",
      @core.MatchOp::eq(Json::string("published")),
    ),
  )
  let published_count = @core.RealDictionary::new(
    "published_rsm_article_count",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="PublishedRsmArticle"),
      ),
    ),
  )
  let rsm = @core.RecordStateMachineSpec::new(
    state_property="status",
    initial_state="draft",
    states=[
      @core.StateNodeSpec::new("draft"),
      @core.StateNodeSpec::new("published"),
    ],
    owned_properties=["note"],
    version_property=Some("version"),
    transfers=[
      @core.RecordStateTransferSpec::new(
        current="draft",
        next="published",
        trigger_record="ArticleSignal",
        target_id_path="article_id",
        trigger_match=Some(
          @core.BoolExp::atom(
            "kind",
            @core.MatchOp::eq(Json::string("publish")),
          ),
        ),
        patch_fields=[
          @core.FieldPatchSpec::new(
            property="note",
            expr=@core.FieldPatchExpr::EventPath("note"),
          ),
        ],
      ),
    ],
    version=Some("2"),
  )
  let module_ = @core.SchemaModule::new(
    "rsm_sgm_v3",
    entities=[signal, article, published_view],
    dictionaries=[published_count],
    computation_bindings=[
      @core.ComputationBinding::new(
        id=Some("rsm_article_lifecycle"),
        target=@core.BindingTarget::Properties(record="RsmArticle", properties=[
          "status", "version", "note",
        ]),
        spec=@core.ComputationSpec::RecordStateMachine(rsm),
      ),
    ],
  )
  @core.Schema::compile([module_])
}

///|
fn build_rsm_sgm_decisions(
  diff : MigrationDiff,
  rsm_decision : ComputationDecisionKind,
  mapping : Map[String, String?],
  event_handler_ref~ : String? = None,
) -> MigrationDiff {
  let decisions : Array[MigrationDecision] = []
  for req in diff.required_decisions {
    match req {
      MigrationDecisionRequirement::Computation(id~, data_context~, ..) =>
        if data_context.has_prefix("properties:RsmArticle:") ||
          data_context.contains("TeamMembership") {
          decisions.push(
            MigrationDecision::Computation(
              id~,
              data_context~,
              decision=rsm_decision,
              reason="approve RecordStateMachine state graph evolution",
            ),
          )
        } else {
          decisions.push(
            MigrationDecision::Computation(
              id~,
              data_context~,
              decision=ComputationDecisionKind::Changed,
              reason="recompute downstream computation",
            ),
          )
        }
      MigrationDecisionRequirement::StateGraphMapping(data_context~, ..) =>
        decisions.push(
          MigrationDecision::StateGraphMapping(
            data_context~,
            mapping~,
            reason="explicit mapping for removed RecordStateMachine states",
          ),
        )
      MigrationDecisionRequirement::EventRebuildHandler(data_context~, ..) =>
        match event_handler_ref {
          Some(href) =>
            decisions.push(
              MigrationDecision::EventRebuildHandler(
                data_context~,
                handler_ref=href,
                reason="rebuild RecordStateMachine properties with remapped persisted state",
              ),
            )
          None => ()
        }
      _ => ()
    }
  }
  { ..diff, status: MigrationDiffStatus::Approved, decisions, }
}

///|
async fn run_rsm_state_graph_mapping_suite(
  driver : &@driver.DatabaseDriver,
  batch_size : Int32?,
) -> Unit raise Error {
  let clock = @runtime.ManualClock::new(initial_ms=1_700_000_000_000L)
  let engine = MigrationEngine::new()

  // 1. Setup v1 schema and seed 5 articles across all 4 states
  let v1 = build_rsm_sgm_v1_schema()
  let c1 = build_rsm_sgm_controller(v1, driver, clock)
  let _ = engine.setup(c1)

  let a1_rec = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "RsmArticle",
      Map([("title", @driver.SqlValue::Text("A1-Draft"))]),
    )
  let a1 = a1_rec.id().unwrap()
  let a2_rec = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "RsmArticle",
      Map([("title", @driver.SqlValue::Text("A2-Vetting"))]),
    )
  let a2 = a2_rec.id().unwrap()
  let a3_rec = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "RsmArticle",
      Map([("title", @driver.SqlValue::Text("A3-Archived"))]),
    )
  let a3 = a3_rec.id().unwrap()
  let a4_rec = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "RsmArticle",
      Map([("title", @driver.SqlValue::Text("A4-Verified"))]),
    )
  let a4 = a4_rec.id().unwrap()
  let a5_rec = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "RsmArticle",
      Map([("title", @driver.SqlValue::Text("A5-Vetting-2"))]),
    )
  let a5 = a5_rec.id().unwrap()

  // Advance a2 and a5 to vetting; a4 to verified; a3 to archived
  let _ = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "ArticleSignal",
      Map([
        ("article_id", @driver.SqlValue::Text(a2)),
        ("kind", @driver.SqlValue::Text("submit")),
        ("note", @driver.SqlValue::Text("in-review-2")),
      ]),
    )
  let _ = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "ArticleSignal",
      Map([
        ("article_id", @driver.SqlValue::Text(a5)),
        ("kind", @driver.SqlValue::Text("submit")),
        ("note", @driver.SqlValue::Text("in-review-5")),
      ]),
    )
  let _ = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "ArticleSignal",
      Map([
        ("article_id", @driver.SqlValue::Text(a4)),
        ("kind", @driver.SqlValue::Text("submit")),
        ("note", @driver.SqlValue::Text("in-review-4")),
      ]),
    )
  let _ = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "ArticleSignal",
      Map([
        ("article_id", @driver.SqlValue::Text(a4)),
        ("kind", @driver.SqlValue::Text("approve")),
        ("note", @driver.SqlValue::Text("verified-4")),
      ]),
    )
  let _ = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "ArticleSignal",
      Map([
        ("article_id", @driver.SqlValue::Text(a3)),
        ("kind", @driver.SqlValue::Text("submit")),
        ("note", @driver.SqlValue::Text("in-review-3")),
      ]),
    )
  let _ = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "ArticleSignal",
      Map([
        ("article_id", @driver.SqlValue::Text(a3)),
        ("kind", @driver.SqlValue::Text("approve")),
        ("note", @driver.SqlValue::Text("verified-3")),
      ]),
    )
  let _ = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "ArticleSignal",
      Map([
        ("article_id", @driver.SqlValue::Text(a3)),
        ("kind", @driver.SqlValue::Text("archive")),
        ("note", @driver.SqlValue::Text("archived-3")),
      ]),
    )

  // Baseline verified count on v1 is 1 (only a4)
  assert_eq(
    c1.get_global_value("verified_rsm_article_count"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // 2. Negative check: inject an unmapped corrupted state row and verify legality gate blocks migration
  let raw_events : Array[@storage.RecordMutationEvent] = []
  let bad_rec = c1
    .storage(@kernel.Cap::mint())
    .create(
      @kernel.Cap::mint(),
      driver,
      "RsmArticle",
      Map([
        ("title", @driver.SqlValue::Text("Bad-Corrupt")),
        ("status", @driver.SqlValue::Text("corrupt_ghost")),
        ("version", @driver.SqlValue::Int(0L)),
        ("note", @driver.SqlValue::Text("")),
      ]),
      raw_events,
    )
  let bad_id = bad_rec.id().unwrap()

  let v2 = build_rsm_sgm_v2_schema()
  let c2 = build_rsm_sgm_controller(v2, driver, clock)
  let diff_v1_v2 = engine.generate_migration_diff(c2)
  let mut saw_sgm_req = false
  for req in diff_v1_v2.required_decisions {
    match req {
      MigrationDecisionRequirement::StateGraphMapping(removed_state_names~, ..) => {
        saw_sgm_req = true
        assert_true(removed_state_names.contains("vetting"))
        assert_true(removed_state_names.contains("archived"))
      }
      _ => ()
    }
  }
  assert_true(saw_sgm_req)

  let mapping_v1_v2 : Map[String, String?] = Map([
    ("vetting", Some("verified")),
    ("archived", None),
  ])
  let approved_v1_v2 = build_rsm_sgm_decisions(
    diff_v1_v2,
    ComputationDecisionKind::StateOnly,
    mapping_v1_v2,
  )

  let mut saw_illegal_state = false
  try {
    let _ = engine.migrate(
      c2,
      options=MigrationOptions::new(
        approved_diff=Some(approved_v1_v2),
        batch_size~,
      ),
    )
  } catch {
    MigrationError::InvalidPersistedState(persisted_state~, ..) => {
      assert_eq(persisted_state, "corrupt_ghost")
      saw_illegal_state = true
    }
    err => fail("expected InvalidPersistedState, got " + @debug.to_string(err))
  }
  assert_true(saw_illegal_state)

  // Verify rollback left a2 untouched in single-tx mode, then delete the corrupted row and re-run
  if batch_size is None {
    let a2_after_fail = c1.find_one(
      "RsmArticle",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(a2)),
    )
    assert_eq(
      a2_after_fail.unwrap().get("status"),
      Some(@driver.SqlValue::Text("vetting")),
    )
  }
  let del_events : Array[@storage.RecordMutationEvent] = []
  let _ = c1
    .storage(@kernel.Cap::mint())
    .delete(
      @kernel.Cap::mint(),
      driver,
      "RsmArticle",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(bad_id)),
      del_events,
    )

  // 3. Positive StateOnly + StateGraphMapping migration (NO EventRebuildHandler)
  let plan_v2 = engine.migrate(
    c2,
    options=MigrationOptions::new(
      approved_diff=Some(approved_v1_v2),
      batch_size~,
    ),
  )
  assert_eq(
    plan_v2.execution_stats.used_batched_short_tx,
    batch_size is Some(_),
  )

  let check_status = async fn(
    rid : String,
    expected : String,
  ) -> Unit raise Error {
    let row = c2.find_one(
      "RsmArticle",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
    )
    assert_eq(
      row.unwrap().get("status"),
      Some(@driver.SqlValue::Text(expected)),
    )
  }
  check_status(a1, "draft")
  check_status(a2, "verified")
  check_status(a3, "draft")
  check_status(a4, "verified")
  check_status(a5, "verified")

  // Downstream Count over VerifiedRsmArticle must have been dirtied and recomputed: 1 -> 3 (a2, a4, a5)
  assert_eq(
    c2.get_global_value("verified_rsm_article_count"),
    Some(@driver.SqlValue::Int(3L)),
  )

  // Live v2 transition on a1 works cleanly after state-graph mapping
  let _ = c2
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "ArticleSignal",
      Map([
        ("article_id", @driver.SqlValue::Text(a1)),
        ("kind", @driver.SqlValue::Text("approve")),
        ("note", @driver.SqlValue::Text("approved-on-v2")),
      ]),
    )
  check_status(a1, "verified")
  assert_eq(
    c2.get_global_value("verified_rsm_article_count"),
    Some(@driver.SqlValue::Int(4L)),
  )

  // 4. Changed + StateGraphMapping + EventRebuildHandler migration (v2 -> v3)
  let v3 = build_rsm_sgm_v3_schema()
  let c3 = build_rsm_sgm_controller(v3, driver, clock)
  let diff_v2_v3 = engine.generate_migration_diff(c3)
  let mapping_v2_v3 : Map[String, String?] = Map([
    ("verified", Some("published")),
  ])
  let approved_v2_v3 = build_rsm_sgm_decisions(
    diff_v2_v3,
    ComputationDecisionKind::Changed,
    mapping_v2_v3,
    event_handler_ref=Some("rebuild_rsm_v3"),
  )
  let seen_persisted_states : Array[String] = []
  let handlers_v3 = MigrationHandlers::new(
    event_rebuild=Map([
      (
        "rebuild_rsm_v3",
        async fn(
          hctx : MigrationHandlerContext,
        ) -> @driver.SqlValue? raise MigrationError {
          let _ = hctx.controller
            .driver(@kernel.Cap::mint())
            .query("SELECT 1", []) catch {
              err => raise MigrationError::Driver(err)
            }
          let ps = hctx.persisted_state.unwrap_or("draft")
          seen_persisted_states.push(ps)
          let patch_obj : Map[String, Json] = Map([
            ("status", Json::string(ps)),
            ("version", Json::number(1.0)),
            ("note", Json::string("rebuilt:" + ps)),
          ])
          Some(@driver.SqlValue::Text(Json::object(patch_obj).stringify()))
        },
      ),
    ]),
  )
  let plan_v3 = engine.migrate(
    c3,
    options=MigrationOptions::new(
      approved_diff=Some(approved_v2_v3),
      handlers=handlers_v3,
      batch_size~,
    ),
  )
  assert_eq(
    plan_v3.execution_stats.used_batched_short_tx,
    batch_size is Some(_),
  )
  // Every previously-verified row must have been presented to EventRebuildHandler as "published"
  assert_true(seen_persisted_states.contains("published"))
  assert_true(!seen_persisted_states.contains("verified"))

  let check_v3_row = async fn(
    rid : String,
    expected_status : String,
  ) -> Unit raise Error {
    let row = c3.find_one(
      "RsmArticle",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
    )
    assert_eq(
      row.unwrap().get("status"),
      Some(@driver.SqlValue::Text(expected_status)),
    )
    assert_eq(
      row.unwrap().get("note"),
      Some(@driver.SqlValue::Text("rebuilt:" + expected_status)),
    )
  }
  check_v3_row(a1, "published")
  check_v3_row(a2, "published")
  check_v3_row(a3, "draft")
  check_v3_row(a4, "published")
  check_v3_row(a5, "published")
  assert_eq(
    c3.get_global_value("published_rsm_article_count"),
    Some(@driver.SqlValue::Int(4L)),
  )
}

///|
fn build_rsm_rel_sgm_schema(
  include_probation : Bool,
) -> @core.Schema raise @core.SchemaError {
  let person = @core.Entity::new("RelPerson", properties=[
    @core.Property::string("name", nullable=false),
  ])
  let team = @core.Entity::new("RelTeam", properties=[
    @core.Property::string("title", nullable=false),
  ])
  let promote_sig = @core.Entity::new("MemberPromoteSignal", properties=[
    @core.Property::string("membership_id", nullable=false),
  ])
  let membership = @core.Relation::new(
    name=Some("TeamMembership"),
    source="RelPerson",
    source_property="teams",
    target="RelTeam",
    target_property="members",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::string(
        "role_state",
        nullable=false,
        default_value=Some(
          @core.DefaultValueSpec::literal(Json::string("invited")),
        ),
      ),
    ],
  )
  let states : Array[@core.StateNodeSpec] = if include_probation {
    [
      @core.StateNodeSpec::new("invited"),
      @core.StateNodeSpec::new("probation"),
      @core.StateNodeSpec::new("active"),
    ]
  } else {
    [@core.StateNodeSpec::new("invited"), @core.StateNodeSpec::new("active")]
  }
  let transfers : Array[@core.RecordStateTransferSpec] = if include_probation {
    [
      @core.RecordStateTransferSpec::new(
        current="invited",
        next="probation",
        trigger_record="MemberPromoteSignal",
        target_id_path="membership_id",
      ),
      @core.RecordStateTransferSpec::new(
        current="probation",
        next="active",
        trigger_record="MemberPromoteSignal",
        target_id_path="membership_id",
      ),
    ]
  } else {
    [
      @core.RecordStateTransferSpec::new(
        current="invited",
        next="active",
        trigger_record="MemberPromoteSignal",
        target_id_path="membership_id",
      ),
    ]
  }
  let rsm = @core.RecordStateMachineSpec::new(
    state_property="role_state",
    initial_state="invited",
    states~,
    transfers~,
    version=Some("1"),
  )
  let module_ = @core.SchemaModule::new(
    "rsm_rel_sgm",
    entities=[person, team, promote_sig],
    relations=[membership],
    computation_bindings=[
      @core.ComputationBinding::new(
        id=Some("rsm_team_membership_role"),
        target=@core.BindingTarget::Property(
          record="TeamMembership",
          property="role_state",
        ),
        spec=@core.ComputationSpec::RecordStateMachine(rsm),
      ),
    ],
  )
  @core.Schema::compile([module_])
}

///|
async fn run_rsm_relation_state_graph_mapping_suite(
  driver : &@driver.DatabaseDriver,
  batch_size : Int32?,
) -> Unit raise Error {
  let clock = @runtime.ManualClock::new(initial_ms=1_700_000_000_000L)
  let engine = MigrationEngine::new()

  let v1 = build_rsm_rel_sgm_schema(true)
  let c1 = build_rsm_sgm_controller(v1, driver, clock)
  let _ = engine.setup(c1)

  let p1 = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("RelPerson", Map([("name", @driver.SqlValue::Text("Alice"))]))
    .id()
    .unwrap()
  let p2 = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("RelPerson", Map([("name", @driver.SqlValue::Text("Bob"))]))
    .id()
    .unwrap()
  let t1 = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("RelTeam", Map([("title", @driver.SqlValue::Text("Core"))]))
    .id()
    .unwrap()
  let m1 = c1
    .test_writer(@test_support.TestCap::mint())
    .create_relation("TeamMembership", p1, t1)
    .id()
    .unwrap()
  let m2 = c1
    .test_writer(@test_support.TestCap::mint())
    .create_relation("TeamMembership", p2, t1)
    .id()
    .unwrap()

  // Advance m1: invited -> probation
  let _ = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "MemberPromoteSignal",
      Map([("membership_id", @driver.SqlValue::Text(m1))]),
    )
  let m1_v1 = c1
    .storage(@kernel.Cap::mint())
    .find_relation_by_id(driver, "TeamMembership", m1)
  assert_eq(
    m1_v1.unwrap().get("role_state"),
    Some(@driver.SqlValue::Text("probation")),
  )

  // Migrate v1 -> v2 removing "probation" and mapping probation -> active
  let v2 = build_rsm_rel_sgm_schema(false)
  let c2 = build_rsm_sgm_controller(v2, driver, clock)
  let diff = engine.generate_migration_diff(c2)
  let approved = build_rsm_sgm_decisions(
    diff,
    ComputationDecisionKind::StateOnly,
    Map([("probation", Some("active"))]),
  )
  let plan = engine.migrate(
    c2,
    options=MigrationOptions::new(approved_diff=Some(approved), batch_size~),
  )
  assert_eq(plan.execution_stats.used_batched_short_tx, batch_size is Some(_))

  let m1_v2 = c2
    .storage(@kernel.Cap::mint())
    .find_relation_by_id(driver, "TeamMembership", m1)
  let m2_v2 = c2
    .storage(@kernel.Cap::mint())
    .find_relation_by_id(driver, "TeamMembership", m2)
  assert_eq(
    m1_v2.unwrap().get("role_state"),
    Some(@driver.SqlValue::Text("active")),
  )
  assert_eq(
    m2_v2.unwrap().get("role_state"),
    Some(@driver.SqlValue::Text("invited")),
  )
}

///|
async test "rsm_state_graph_mapping_migration covers single-tx and batched Keyset paths on SQLite and PostgreSQL" {
  // SQLite: single-tx path
  let sqlite_single = @driver.SqliteDriver::open_memory()
  run_rsm_state_graph_mapping_suite(sqlite_single, None)
  (sqlite_single : &@driver.DatabaseDriver).close()

  // SQLite: batched Keyset path (batch_size=2 across 5 rows)
  let sqlite_keyset = @driver.SqliteDriver::open_memory()
  run_rsm_state_graph_mapping_suite(sqlite_keyset, Some(2))
  (sqlite_keyset : &@driver.DatabaseDriver).close()

  // SQLite: Relation-host single-property RecordStateMachine (single-tx + Keyset)
  let sqlite_rel_s = @driver.SqliteDriver::open_memory()
  run_rsm_relation_state_graph_mapping_suite(sqlite_rel_s, None)
  (sqlite_rel_s : &@driver.DatabaseDriver).close()
  let sqlite_rel_k = @driver.SqliteDriver::open_memory()
  run_rsm_relation_state_graph_mapping_suite(sqlite_rel_k, Some(1))
  (sqlite_rel_k : &@driver.DatabaseDriver).close()

  // Real PostgreSQL: single-tx path
  let _ : Unit = @driver.with_isolated_pg_db(
    "rsm_sgm_single",
    max_connections=4,
    async fn(pg) { run_rsm_state_graph_mapping_suite(pg, None) },
  )

  // Real PostgreSQL: batched Keyset path (batch_size=2 across 5 rows)
  let _ : Unit = @driver.with_isolated_pg_db(
    "rsm_sgm_keyset",
    max_connections=4,
    async fn(pg) { run_rsm_state_graph_mapping_suite(pg, Some(2)) },
  )

  // Real PostgreSQL: Relation-host single-property RecordStateMachine (Keyset)
  let _ : Unit = @driver.with_isolated_pg_db("rsm_rel_sgm", max_connections=4, async fn(
    pg,
  ) {
    run_rsm_relation_state_graph_mapping_suite(pg, Some(1))
  })
}

///|
fn build_hierarchy_roundtrip_schema(
  root_id : String,
  max_depth : Int32,
) -> @core.Schema raise @core.SchemaError {
  let folder = @core.Entity::new("HierarchyFolder", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::string("parent_id", nullable=true),
  ])
  let subtree_view = @core.Entity::filtered(
    "ActiveSubtreeFolder",
    base_entity="HierarchyFolder",
    match_exp=@core.BoolExp::and_(
      @core.BoolExp::hierarchy_match(
        parent_key="parent_id",
        root_id=Json::string(root_id),
        direction=@core.HierarchyDirection::Descendants,
        include_self=true,
        max_depth~,
      ),
      @core.BoolExp::atom("name", @core.MatchOp::ne(Json::string("hidden"))),
    ),
  )
  // Nothing can follow the events of the view above, so the count that is made
  // anew when the condition of its view changes is of the folders right below
  let child_view = @core.Entity::filtered(
    "ChildFolder",
    base_entity="HierarchyFolder",
    match_exp=@core.BoolExp::atom(
      "parent_id",
      @core.MatchOp::eq(Json::string(root_id)),
    ),
  )
  let child_count = @core.RealDictionary::new(
    "child_folder_count",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="ChildFolder"),
      ),
    ),
  )
  let module_ = @core.SchemaModule::new(
    "hierarchy_rt",
    entities=[folder, subtree_view, child_view],
    dictionaries=[child_count],
  )
  @core.Schema::compile([module_])
}

///|
async fn run_hierarchy_match_migration_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit raise Error {
  let clock = @runtime.ManualClock::new(initial_ms=1_700_000_000_000L)
  let engine = MigrationEngine::new()

  let v1 = build_hierarchy_roundtrip_schema("root_a", 8)
  let c1 = build_rsm_sgm_controller(v1, driver, clock)
  let _ = engine.setup(c1)

  // Seed two disjoint trees: root_a -> child_a1 -> grand_a1 (+ hidden child), root_b -> child_b1
  let _ = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "HierarchyFolder",
      Map([
        ("id", @driver.SqlValue::Text("root_a")),
        ("name", @driver.SqlValue::Text("Root A")),
      ]),
    )
  let _ = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "HierarchyFolder",
      Map([
        ("id", @driver.SqlValue::Text("child_a1")),
        ("name", @driver.SqlValue::Text("Child A1")),
        ("parent_id", @driver.SqlValue::Text("root_a")),
      ]),
    )
  let _ = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "HierarchyFolder",
      Map([
        ("id", @driver.SqlValue::Text("grand_a1")),
        ("name", @driver.SqlValue::Text("Grand A1")),
        ("parent_id", @driver.SqlValue::Text("child_a1")),
      ]),
    )
  let _ = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "HierarchyFolder",
      Map([
        ("id", @driver.SqlValue::Text("hidden_a")),
        ("name", @driver.SqlValue::Text("hidden")),
        ("parent_id", @driver.SqlValue::Text("root_a")),
      ]),
    )
  let _ = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "HierarchyFolder",
      Map([
        ("id", @driver.SqlValue::Text("root_b")),
        ("name", @driver.SqlValue::Text("Root B")),
      ]),
    )
  let _ = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "HierarchyFolder",
      Map([
        ("id", @driver.SqlValue::Text("child_b1")),
        ("name", @driver.SqlValue::Text("Child B1")),
        ("parent_id", @driver.SqlValue::Text("root_b")),
      ]),
    )

  let subtree = async fn(controller : @runtime.Controller) {
    controller
    .find_records("ActiveSubtreeFolder")
    .map(row => row.id().unwrap_or(""))
    .iter()
    .to_array()
    ..sort()
    .join(" ")
  }
  assert_eq(subtree(c1), "root_a child_a1 grand_a1")
  assert_eq(
    c1.get_global_value("child_folder_count"),
    Some(@driver.SqlValue::Int(2L)),
  )

  // Migrate v1 -> v2: retarget HierarchyMatch root_id to root_b (exercises decode_bool_exp_json on persisted v1 manifest)
  let v2 = build_hierarchy_roundtrip_schema("root_b", 8)
  let c2 = build_rsm_sgm_controller(v2, driver, clock)
  let diff = engine.generate_migration_diff(c2)
  let decisions : Array[MigrationDecision] = []
  for req in diff.required_decisions {
    match req {
      MigrationDecisionRequirement::Computation(id~, data_context~, ..) =>
        decisions.push(
          MigrationDecision::Computation(
            id~,
            data_context~,
            decision=ComputationDecisionKind::Changed,
            reason="recompute the count after the condition of its view changed",
          ),
        )
      _ => ()
    }
  }
  let approved : MigrationDiff = {
    ..diff,
    status: MigrationDiffStatus::Approved,
    decisions,
  }
  let _ = engine.migrate(
    c2,
    options=MigrationOptions::new(approved_diff=Some(approved)),
  )
  assert_eq(subtree(c2), "root_b child_b1")
  assert_eq(
    c2.get_global_value("child_folder_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
}

///|
async test "hierarchy_match_manifest_roundtrip covers BoolExp JSON codec, atom key extraction, and end-to-end view migration on SQLite and PostgreSQL" {
  // 1. Direct encode/decode round-trip for Descendants and Ancestors
  let desc_exp = @core.BoolExp::hierarchy_match(
    parent_key="parent_id",
    root_id=Json::string("node_root"),
    direction=@core.HierarchyDirection::Descendants,
    include_self=true,
    max_depth=12,
  )
  let desc_json = encode_bool_exp(desc_exp)
  let decoded_desc = decode_bool_exp_json(desc_json)
  assert_eq(decoded_desc, desc_exp)

  let anc_exp = @core.BoolExp::not_(
    @core.BoolExp::hierarchy_match(
      parent_key="manager_id",
      root_id=Json::string("leaf_7"),
      direction=@core.HierarchyDirection::Ancestors,
      include_self=false,
      max_depth=5,
    ),
  )
  let anc_json = encode_bool_exp(anc_exp)
  let decoded_anc = decode_bool_exp_json(anc_json)
  assert_eq(decoded_anc, anc_exp)

  // 2. Corrupted HierarchyMatch JSON rejected cleanly with ManifestCorrupted
  let mut bad_dir_rejected = false
  try {
    let bad_obj : Map[String, Json] = Map([
      ("tag", Json::string("HierarchyMatch")),
      ("parent_key", Json::string("parent_id")),
      ("root_id", Json::string("r")),
      ("direction", Json::string("Sideways")),
      ("include_self", Json::boolean(true)),
      ("max_depth", Json::number(4.0)),
    ])
    let _ = decode_bool_exp_json(Json::object(bad_obj))
  } catch {
    MigrationError::ManifestCorrupted(..) => bad_dir_rejected = true
    _ => ()
  }
  assert_true(bad_dir_rejected)

  let mut non_pos_depth_rejected = false
  try {
    let bad_obj : Map[String, Json] = Map([
      ("tag", Json::string("HierarchyMatch")),
      ("parent_key", Json::string("parent_id")),
      ("root_id", Json::string("r")),
      ("direction", Json::string("Descendants")),
      ("include_self", Json::boolean(true)),
      ("max_depth", Json::number(0.0)),
    ])
    let _ = decode_bool_exp_json(Json::object(bad_obj))
  } catch {
    MigrationError::ManifestCorrupted(..) => non_pos_depth_rejected = true
    _ => ()
  }
  assert_true(non_pos_depth_rejected)

  // 3. extract_bool_exp_atom_keys extracts parent_key from standalone and nested HierarchyMatch
  let keys_desc : Array[String] = []
  extract_bool_exp_atom_keys(desc_json, keys_desc)
  assert_eq(keys_desc, ["parent_id"])

  let keys_nested : Array[String] = []
  extract_bool_exp_atom_keys(
    encode_bool_exp(
      @core.BoolExp::and_(
        desc_exp,
        @core.BoolExp::or_(
          anc_exp,
          @core.BoolExp::atom("status", @core.MatchOp::eq(Json::string("open"))),
        ),
      ),
    ),
    keys_nested,
  )
  assert_true(keys_nested.contains("parent_id"))
  assert_true(keys_nested.contains("manager_id"))
  assert_true(keys_nested.contains("status"))

  // 4. Dependency graph tracks prop:HierarchyFolder.parent_id -> ActiveSubtreeFolder trigger channel
  let v1 = build_hierarchy_roundtrip_schema("root_a", 8)
  let engine = MigrationEngine::new()
  let manifest = engine.build_manifest(v1)
  let dep_graph = MigrationDependencyGraph::from_manifest(manifest)
  let dirty = ChannelClosure::new()
  let _ = dirty.add_channel("prop:HierarchyFolder.parent_id")
  dep_graph.expand_channel_closure(dirty)
  assert_true(dirty.matches("lifecycle:ActiveSubtreeFolder"))

  // 5. End-to-end FilteredEntity(HierarchyMatch) migration on SQLite and PostgreSQL
  let sqlite = @driver.SqliteDriver::open_memory()
  run_hierarchy_match_migration_suite(sqlite)
  (sqlite : &@driver.DatabaseDriver).close()

  let _ : Unit = @driver.with_isolated_pg_db("hier_rt", max_connections=4, async fn(
    pg,
  ) {
    run_hierarchy_match_migration_suite(pg)
  })
}

///|
fn build_pg_max1_v1_schema() -> @core.Schema raise @core.SchemaError {
  let item = @core.Entity::new("PoolLockItem", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::int("amount", nullable=false),
  ])
  let total = @core.RealDictionary::new(
    "pool_lock_item_count",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="PoolLockItem"),
      ),
    ),
  )
  @core.Schema::new(entities=[item], dictionaries=[total])
}

///|
fn build_pg_max1_v2_schema() -> @core.Schema raise @core.SchemaError {
  let item = @core.Entity::new("PoolLockItem", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::int("amount", nullable=false),
    @core.Property::string(
      "tag",
      nullable=false,
      default_value=Some(@core.DefaultValueSpec::literal(Json::string("v2"))),
    ),
  ])
  let total = @core.RealDictionary::new(
    "pool_lock_item_count",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="PoolLockItem"),
      ),
    ),
  )
  let total_amount = @core.RealDictionary::new(
    "pool_lock_amount_sum",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Summation(
        @core.SummationSpec::new(
          record_name="PoolLockItem",
          value_field="amount",
        ),
      ),
    ),
  )
  @core.Schema::new(entities=[item], dictionaries=[total, total_amount])
}

///|
fn build_pg_max1_v3_schema() -> @core.Schema raise @core.SchemaError {
  let item = @core.Entity::new("PoolLockItem", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::int("amount", nullable=false),
    @core.Property::string(
      "tag",
      nullable=false,
      default_value=Some(@core.DefaultValueSpec::literal(Json::string("v2"))),
    ),
    @core.Property::string(
      "tier",
      nullable=false,
      default_value=Some(
        @core.DefaultValueSpec::literal(Json::string("standard")),
      ),
    ),
  ])
  let total = @core.RealDictionary::new(
    "pool_lock_item_count",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="PoolLockItem"),
      ),
    ),
  )
  let total_amount = @core.RealDictionary::new(
    "pool_lock_amount_sum",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Summation(
        @core.SummationSpec::new(
          record_name="PoolLockItem",
          value_field="amount",
        ),
      ),
    ),
  )
  @core.Schema::new(entities=[item], dictionaries=[total, total_amount])
}

///|
async fn query_pg_db_backend_count(
  db : &@driver.DatabaseDriver,
) -> Int64 raise Error {
  let rows = db.query(
    "SELECT COUNT(*)::bigint AS cnt FROM pg_stat_activity WHERE datname = current_database()",
    [],
  )
  match rows[0].get("cnt") {
    Some(@driver.SqlValue::Int(n)) => n
    _ => fail("expected bigint cnt from pg_stat_activity")
  }
}

///|
async test "pg_max_connections_1_migration_advisory_lock avoids pool starvation and leaks zero backend connections" {
  let _ : Unit = @driver.with_isolated_pg_db(
    "pg_max1_lock",
    max_connections=1,
    async fn(pg) {
      assert_eq(pg.max_connections(), 1)
      let db : &@driver.DatabaseDriver = pg
      let clock = @runtime.ManualClock::new(initial_ms=1_700_000_000_000L)
      let engine = MigrationEngine::new()

      @async.with_timeout(20000, async fn() {
        // 1. Dedicated out-of-pool advisory lock leaves the single pool connection free for transactions
        let base_backends = query_pg_db_backend_count(db)
        assert_eq(base_backends, 1L)

        let lock_key = 778899001L
        let lock_h = match db.try_acquire_advisory_lock(lock_key) {
          Some(h) => h
          None => fail("expected advisory lock acquisition to succeed")
        }
        assert_eq(pg.active_advisory_lock_count(), 1)
        assert_eq(pg.in_flight_count(), 0)
        assert_eq(query_pg_db_backend_count(db), 2L)

        // Competing acquisition on same key fails cleanly and destroys its temporary probe connection
        assert_true(db.try_acquire_advisory_lock(lock_key) is None)
        assert_eq(pg.active_advisory_lock_count(), 1)

        // Execute a real read-write transaction on the single-connection pool while lock is held
        let tx_res = @driver.with_transaction(@kernel.Cap::mint(), db, async fn(
          tx,
        ) {
          let rows = tx.query("SELECT 42::bigint AS ans", [])
          rows[0].get("ans")
        })
        assert_eq(tx_res, Some(@driver.SqlValue::Int(42L)))
        assert_eq(pg.in_flight_count(), 0)

        // Releasing the advisory lock immediately destroys the dedicated backend connection
        lock_h.release()
        assert_eq(pg.active_advisory_lock_count(), 0)
        assert_eq(pg.in_flight_count(), 0)
        let mut backends_after_release = query_pg_db_backend_count(db)
        let mut retries = 0
        while backends_after_release > 1L && retries < 20 {
          @async.sleep(25)
          backends_after_release = query_pg_db_backend_count(db)
          retries = retries + 1
        }
        assert_eq(backends_after_release, 1L)

        // 2. End-to-end single-tx migration on max_connections=1 with session advisory lock
        let v1 = build_pg_max1_v1_schema()
        let c1 = build_rsm_sgm_controller(v1, db, clock)
        let _ = engine.setup(c1)

        for i = 0; i < 5; i = i + 1 {
          let _ = c1
            .test_writer(@test_support.TestCap::mint())
            .create_fact(
              "PoolLockItem",
              Map([
                ("name", @driver.SqlValue::Text("item-" + i.to_string())),
                ("amount", @driver.SqlValue::Int((i + 1).to_int64() * 10L)),
              ]),
            )
        }
        assert_eq(
          c1.get_global_value("pool_lock_item_count"),
          Some(@driver.SqlValue::Int(5L)),
        )

        let v2 = build_pg_max1_v2_schema()
        let c2 = build_rsm_sgm_controller(v2, db, clock)
        let diff_12 = engine.generate_migration_diff(c2)
        let dec_12 : Array[MigrationDecision] = []
        for req in diff_12.required_decisions {
          match req {
            MigrationDecisionRequirement::Computation(id~, data_context~, ..) =>
              dec_12.push(
                MigrationDecision::Computation(
                  id~,
                  data_context~,
                  decision=ComputationDecisionKind::Changed,
                  reason="compute new summation on single-connection pool",
                ),
              )
            _ => ()
          }
        }
        let plan_12 = engine.migrate(
          c2,
          options=MigrationOptions::new(
            approved_diff=Some({
              ..diff_12,
              status: MigrationDiffStatus::Approved,
              decisions: dec_12,
            }),
          ),
        )
        assert_true(!plan_12.execution_stats.used_batched_short_tx)
        assert_eq(
          c2.get_global_value("pool_lock_amount_sum"),
          Some(@driver.SqlValue::Float(150.0)),
        )
        assert_eq(pg.active_advisory_lock_count(), 0)
        assert_eq(pg.in_flight_count(), 0)

        // 3. End-to-end batched Keyset migration on max_connections=1 with session advisory lock
        let v3 = build_pg_max1_v3_schema()
        let c3 = build_rsm_sgm_controller(v3, db, clock)
        let diff_23 = engine.generate_migration_diff(c3)
        let plan_23 = engine.migrate(
          c3,
          options=MigrationOptions::new(
            approved_diff=Some({
              ..diff_23,
              status: MigrationDiffStatus::Approved,
            }),
            batch_size=Some(2),
          ),
        )
        assert_true(plan_23.execution_stats.used_batched_short_tx)
        assert_eq(pg.active_advisory_lock_count(), 0)
        assert_eq(pg.in_flight_count(), 0)

        let mut final_backends = query_pg_db_backend_count(db)
        let mut f_retries = 0
        while final_backends > 1L && f_retries < 20 {
          @async.sleep(25)
          final_backends = query_pg_db_backend_count(db)
          f_retries = f_retries + 1
        }
        assert_eq(final_backends, 1L)
      })
    },
  )
}
