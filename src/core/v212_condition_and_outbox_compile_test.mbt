///|
/// Compile-time contract tests for:
/// - `Condition.predicate` recursive static rejection of `Exists`, `NotExists`, and `HierarchyMatch`
///   across both `Interaction.conditions` and `PolicyBinding.conditions` (top-level and nested).
/// - `OutboxSpec.trigger_on_enter_match` compilation validation and Pass 3 `live_old_columns`
///   liveness capture (including composite expressions and FilteredEntity base propagation).

///|
fn v212_compile_with_interaction_predicate(
  pred : @core.BoolExp,
) -> @core.Schema raise @core.SchemaError {
  let doc = @core.Entity::new("Document", properties=[
    @core.Property::string("owner_id"),
    @core.Property::string("parent_id", nullable=true),
  ])
  let inter = @core.Interaction::new(
    name="EditDocument",
    action=@core.Action::new("EditDocument", kind=@core.ActionKind::Update),
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::new("guard_pred", predicate=Some(pred)),
      ),
    ),
  )
  @core.Schema::compile([
    @core.SchemaModule::new("m_cond_pred", entities=[doc], interactions=[inter]),
  ])
}

///|
fn v212_compile_with_policy_binding_predicate(
  pred : @core.BoolExp,
) -> @core.Schema raise @core.SchemaError {
  let doc = @core.Entity::new("Document", properties=[
    @core.Property::string("owner_id"),
    @core.Property::string("parent_id", nullable=true),
  ])
  let inter = @core.Interaction::new(
    name="ArchiveDocument",
    action=@core.Action::new("ArchiveDocument", kind=@core.ActionKind::Update),
    visibility=@core.InteractionVisibility::Protected,
  )
  let pb = @core.PolicyBinding::new(
    interaction_name="ArchiveDocument",
    conditions=@core.Conditions::and_(
      @core.Conditions::single(
        @core.Condition::new(
          "valid_payload",
          predicate=Some(
            @core.BoolExp::atom("payload.reason", @core.MatchOp::IsNotNull),
          ),
        ),
      ),
      @core.Conditions::single(
        @core.Condition::new("bad_pb_pred", predicate=Some(pred)),
      ),
    ),
  )
  @core.Schema::compile([
    @core.SchemaModule::new("m_pb_pred", entities=[doc], interactions=[inter], policy_bindings=[
      pb,
    ]),
  ])
}

///|
fn assert_invalid_interaction_with_guidance(
  compile_fn : () -> @core.Schema raise @core.SchemaError,
  expected_interaction : String,
  expected_variant : String,
  expected_lock_hint : String,
) -> Unit raise {
  let mut matched = false
  try {
    let _ = compile_fn()
  } catch {
    @core.SchemaError::InvalidInteraction(interaction~, detail~) => {
      assert_eq(interaction, expected_interaction)
      assert_true(detail.contains(expected_variant))
      assert_true(detail.contains("DataPolicy.match_exp"))
      assert_true(detail.contains(expected_lock_hint))
      assert_true(detail.contains("Condition::record_guard"))
      assert_true(detail.contains("handler_name"))
      matched = true
    }
    other =>
      fail(
        "expected SchemaError::InvalidInteraction, got: " +
        Debug::to_repr(other).to_string(),
      )
  }
  assert_true(matched)
}

///|
test "Condition.predicate rejects Exists, NotExists, and HierarchyMatch in Interaction.conditions (top-level and nested)" {
  let exists_exp = @core.BoolExp::exists(target_entity="Document", join_pairs=[
    @core.KeyEquiJoinPair::new(
      host_property="payload.doc_id",
      source_property="id",
    ),
  ])
  let not_exists_exp = @core.BoolExp::not_exists(target_entity="Document", join_pairs=[
    @core.KeyEquiJoinPair::new(
      host_property="payload.doc_id",
      source_property="id",
    ),
  ])
  let hier_exp = @core.BoolExp::hierarchy_match(
    parent_key="parent_id",
    root_id=Json::string("root_1"),
    max_depth=8,
  )
  // Edge boundary: HierarchyMatch with invalid max_depth <= 0 and Exists with empty join_pairs
  // must STILL fail with SchemaError::InvalidInteraction rather than ConflictingDeclaration.
  let hier_bad_depth = @core.BoolExp::hierarchy_match(
    parent_key="parent_id",
    root_id=Json::string("root_1"),
    max_depth=0,
  )
  let exists_empty_join = @core.BoolExp::exists(target_entity="Document", join_pairs=[])
  let atom_ok = @core.BoolExp::atom("payload.title", @core.MatchOp::IsNotNull)

  // Top-level rejections
  assert_invalid_interaction_with_guidance(
    () => v212_compile_with_interaction_predicate(exists_exp),
    "EditDocument",
    "BoolExp::Exists",
    "AdmissionLockMode::MatchLock",
  )
  assert_invalid_interaction_with_guidance(
    () => v212_compile_with_interaction_predicate(not_exists_exp),
    "EditDocument",
    "BoolExp::NotExists",
    "AdmissionLockMode::MatchLock",
  )
  assert_invalid_interaction_with_guidance(
    () => v212_compile_with_interaction_predicate(hier_exp),
    "EditDocument",
    "BoolExp::HierarchyMatch",
    "AdmissionLockMode::HierarchyLock",
  )
  assert_invalid_interaction_with_guidance(
    () => v212_compile_with_interaction_predicate(hier_bad_depth),
    "EditDocument",
    "BoolExp::HierarchyMatch",
    "AdmissionLockMode::HierarchyLock",
  )
  assert_invalid_interaction_with_guidance(
    () => v212_compile_with_interaction_predicate(exists_empty_join),
    "EditDocument",
    "BoolExp::Exists",
    "AdmissionLockMode::MatchLock",
  )

  // Nested inside And / Or / Not
  assert_invalid_interaction_with_guidance(
    () => {
      v212_compile_with_interaction_predicate(
        @core.BoolExp::and_(atom_ok, exists_exp),
      )
    },
    "EditDocument",
    "BoolExp::Exists",
    "AdmissionLockMode::MatchLock",
  )
  assert_invalid_interaction_with_guidance(
    () => {
      v212_compile_with_interaction_predicate(
        @core.BoolExp::or_(atom_ok, @core.BoolExp::not_(not_exists_exp)),
      )
    },
    "EditDocument",
    "BoolExp::NotExists",
    "AdmissionLockMode::MatchLock",
  )
  assert_invalid_interaction_with_guidance(
    () => {
      v212_compile_with_interaction_predicate(
        @core.BoolExp::not_(@core.BoolExp::and_(atom_ok, hier_exp)),
      )
    },
    "EditDocument",
    "BoolExp::HierarchyMatch",
    "AdmissionLockMode::HierarchyLock",
  )

  // Positive control: Atom + FieldRef + And/Or/Not compile cleanly
  let valid_pred = @core.BoolExp::and_(
    @core.BoolExp::or_(
      @core.BoolExp::atom(
        "payload.role",
        @core.MatchOp::eq(Json::string("editor")),
      ),
      @core.BoolExp::field_ref(
        "payload.owner_id",
        @core.ScalarCompareOp::Eq,
        "user_id",
      ),
    ),
    @core.BoolExp::not_(
      @core.BoolExp::atom(
        "payload.locked",
        @core.MatchOp::eq(Json::boolean(true)),
      ),
    ),
  )
  let _ = v212_compile_with_interaction_predicate(valid_pred)
}

///|
test "Condition.predicate rejects Exists, NotExists, and HierarchyMatch in PolicyBinding.conditions" {
  let exists_exp = @core.BoolExp::exists(target_entity="Document", join_pairs=[
    @core.KeyEquiJoinPair::new(
      host_property="payload.doc_id",
      source_property="id",
    ),
  ])
  let not_exists_exp = @core.BoolExp::not_exists(target_entity="Document", join_pairs=[
    @core.KeyEquiJoinPair::new(
      host_property="payload.doc_id",
      source_property="id",
    ),
  ])
  let hier_bad_depth = @core.BoolExp::hierarchy_match(
    parent_key="parent_id",
    root_id=Json::string("root_1"),
    max_depth=-1,
  )
  let atom_ok = @core.BoolExp::atom("payload.scope", @core.MatchOp::IsNotNull)

  assert_invalid_interaction_with_guidance(
    () => v212_compile_with_policy_binding_predicate(exists_exp),
    "ArchiveDocument",
    "BoolExp::Exists",
    "AdmissionLockMode::MatchLock",
  )
  assert_invalid_interaction_with_guidance(
    () => {
      v212_compile_with_policy_binding_predicate(
        @core.BoolExp::not_(not_exists_exp),
      )
    },
    "ArchiveDocument",
    "BoolExp::NotExists",
    "AdmissionLockMode::MatchLock",
  )
  assert_invalid_interaction_with_guidance(
    () => {
      v212_compile_with_policy_binding_predicate(
        @core.BoolExp::or_(atom_ok, hier_bad_depth),
      )
    },
    "ArchiveDocument",
    "BoolExp::HierarchyMatch",
    "AdmissionLockMode::HierarchyLock",
  )

  // Positive control on PolicyBinding.conditions
  let _ = v212_compile_with_policy_binding_predicate(atom_ok)
}

///|
test "OutboxSpec.trigger_on_enter_match defaults to false and validates preconditions" {
  let job = @core.Entity::new("WorkOrder", properties=[
    @core.Property::string("status"),
    @core.Property::string("tier"),
    @core.Property::string("note", nullable=true),
  ])
  let default_ob = @core.OutboxSpec::new(
    name="ob_default",
    topic="work.events",
    source_record="WorkOrder",
  )
  assert_eq(default_ob.trigger_on_enter_match, false)

  // 1. trigger_on_enter_match=true without match_exp -> InvalidOutbox
  let mut err1_matched = false
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("m_ob_err1", entities=[job], outboxes=[
        @core.OutboxSpec::new(
          name="ob_missing_match",
          topic="work.events",
          source_record="WorkOrder",
          mutation_types=[@core.MutationEventKind::Update],
          trigger_on_enter_match=true,
        ),
      ]),
    ])
  } catch {
    @core.SchemaError::InvalidOutbox(outbox="ob_missing_match", detail~) => {
      assert_true(detail.contains("match_exp"))
      err1_matched = true
    }
    other =>
      fail(
        "expected InvalidOutbox for missing match_exp, got: " +
        Debug::to_repr(other).to_string(),
      )
  }
  assert_true(err1_matched)

  // 2. trigger_on_enter_match=true with Delete-only mutation_types -> InvalidOutbox
  let mut err2_matched = false
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("m_ob_err2", entities=[job], outboxes=[
        @core.OutboxSpec::new(
          name="ob_delete_only",
          topic="work.events",
          source_record="WorkOrder",
          mutation_types=[@core.MutationEventKind::Delete],
          match_exp=Some(
            @core.BoolExp::atom(
              "status",
              @core.MatchOp::eq(Json::string("done")),
            ),
          ),
          trigger_on_enter_match=true,
        ),
      ]),
    ])
  } catch {
    @core.SchemaError::InvalidOutbox(outbox="ob_delete_only", detail~) => {
      assert_true(detail.contains("Delete"))
      err2_matched = true
    }
    other =>
      fail(
        "expected InvalidOutbox for Delete-only trigger_on_enter_match, got: " +
        Debug::to_repr(other).to_string(),
      )
  }
  assert_true(err2_matched)

  // 3. Valid mutation_types combinations: Create, Update, Any, [Update, Delete]
  let ok_schema = @core.Schema::compile([
    @core.SchemaModule::new("m_ob_ok", entities=[job], outboxes=[
      @core.OutboxSpec::new(
        name="ob_create_edge",
        topic="work.create",
        source_record="WorkOrder",
        mutation_types=[@core.MutationEventKind::Create],
        match_exp=Some(
          @core.BoolExp::atom("status", @core.MatchOp::eq(Json::string("done"))),
        ),
        trigger_on_enter_match=true,
      ),
      @core.OutboxSpec::new(
        name="ob_any_edge",
        topic="work.any",
        source_record="WorkOrder",
        mutation_types=[@core.MutationEventKind::Any],
        match_exp=Some(
          @core.BoolExp::and_(
            @core.BoolExp::atom(
              "status",
              @core.MatchOp::eq(Json::string("done")),
            ),
            @core.BoolExp::atom("tier", @core.MatchOp::eq(Json::string("pro"))),
          ),
        ),
        trigger_on_enter_match=true,
      ),
      @core.OutboxSpec::new(
        name="ob_upd_del_edge",
        topic="work.upddel",
        source_record="WorkOrder",
        mutation_types=[
          @core.MutationEventKind::Update,
          @core.MutationEventKind::Delete,
        ],
        match_exp=Some(
          @core.BoolExp::atom("status", @core.MatchOp::eq(Json::string("done"))),
        ),
        trigger_on_enter_match=true,
      ),
    ]),
  ])
  let plan = ok_schema.plan()
  let rp = plan.find_record_plan("WorkOrder").unwrap()
  assert_true(rp.live_old_columns.contains("status"))
  assert_true(rp.live_old_columns.contains("tier"))
  // Must stay column-precise (NOT force full old snapshot when include_old_record == false)
  assert_false(rp.requires_full_old_record_snapshot)
  assert_false(rp.live_old_columns.contains("note"))
}

///|
test "Pass 3 captures live_old_columns for Create-only rising-edge outbox and propagates FilteredEntity views to base table" {
  let base = @core.Entity::new("LedgerItem", properties=[
    @core.Property::string("status"),
    @core.Property::int("score"),
    @core.Property::int("threshold"),
    @core.Property::string("memo", nullable=true),
  ])
  let view = @core.Entity::filtered(
    "ActiveLedgerItem",
    base_entity="LedgerItem",
    match_exp=@core.BoolExp::atom(
      "status",
      @core.MatchOp::ne(Json::string("archived")),
    ),
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new("m_ob_view", entities=[base, view], outboxes=[
      @core.OutboxSpec::new(
        name="ob_view_edge",
        topic="ledger.ready",
        source_record="ActiveLedgerItem",
        mutation_types=[@core.MutationEventKind::Create],
        match_exp=Some(
          @core.BoolExp::field_ref(
            "score",
            @core.ScalarCompareOp::Gte,
            "threshold",
          ),
        ),
        trigger_on_enter_match=true,
      ),
    ]),
  ])
  let plan = schema.plan()
  let base_plan = plan.find_record_plan("LedgerItem").unwrap()
  assert_true(base_plan.live_old_columns.contains("status"))
  assert_true(base_plan.live_old_columns.contains("score"))
  assert_true(base_plan.live_old_columns.contains("threshold"))
  assert_false(base_plan.live_old_columns.contains("memo"))
}
