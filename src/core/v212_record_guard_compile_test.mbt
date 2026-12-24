///|
/// Compile-time contract tests for `RecordGuardSpec`, `Condition::record_guard`,
/// `Condition.status_hint`, `validate_conditions` (covering both `Interaction.conditions`
/// and cross-module `PolicyBinding.conditions`), and Pass 1 execution-mode routing.

///|
fn v212_rg_base_entities() -> (Array[@core.Entity], Array[@core.Relation]) {
  let user = @core.Entity::new("GuardUser", properties=[
    @core.Property::string("name"),
  ])
  let doc = @core.Entity::new("GuardDoc", properties=[
    @core.Property::string("owner_id"),
    @core.Property::string("title"),
    @core.Property::string("status"),
  ])
  let active_doc = @core.Entity::filtered(
    "ActiveGuardDoc",
    base_entity="GuardDoc",
    match_exp=@core.BoolExp::atom(
      "status",
      @core.MatchOp::eq(Json::string("active")),
    ),
  )
  let author_rel = @core.Relation::new(
    name=Some("GuardDocAuthor"),
    source="GuardDoc",
    source_property="author_ref",
    target="GuardUser",
    target_property="authored_docs",
    cardinality=@core.Cardinality::ManyToOne,
  )
  ([user, doc, active_doc], [author_rel])
}

///|
fn assert_schema_invalid_interaction(
  compile_fn : () -> @core.Schema raise @core.SchemaError,
  expected_interaction : String,
  expected_fragment : String,
) -> Unit raise {
  let mut matched = false
  try {
    let _ = compile_fn()
  } catch {
    @core.SchemaError::InvalidInteraction(interaction~, detail~) => {
      assert_eq(interaction, expected_interaction)
      assert_true(detail.contains(expected_fragment))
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
fn assert_schema_unknown_ref(
  compile_fn : () -> @core.Schema raise @core.SchemaError,
  expected_ref_kind : String,
  expected_ref_name : String,
) -> Unit raise {
  let mut matched = false
  try {
    let _ = compile_fn()
  } catch {
    @core.SchemaError::UnknownReference(ref_kind~, ref_name~, ..) => {
      assert_eq(ref_kind, expected_ref_kind)
      assert_eq(ref_name, expected_ref_name)
      matched = true
    }
    other =>
      fail(
        "expected SchemaError::UnknownReference, got: " +
        Debug::to_repr(other).to_string(),
      )
  }
  assert_true(matched)
}

///|
test "RecordGuardSpec::new and Condition::record_guard construct expected locks, deduplicated attributes, and defaults" {
  let rg_default = @core.RecordGuardSpec::new(
    record_name="GuardDoc",
    id_path="payload.doc_id",
  )
  assert_eq(rg_default.record_name, "GuardDoc")
  assert_eq(rg_default.id_path, "payload.doc_id")
  assert_eq(rg_default.not_found_code, None)
  assert_eq(rg_default.owner_field, None)
  assert_eq(rg_default.forbidden_code, None)

  // Condition::new preserves backward-compatible None defaults for record_guard and status_hint
  let legacy_cond = @core.Condition::new(
    "legacy_check",
    handler_name=Some("check_legacy"),
  )
  assert_eq(legacy_cond.record_guard, None)
  assert_eq(legacy_cond.status_hint, None)

  // Condition::record_guard without owner_field locks ["id"]
  let c_exists = @core.Condition::record_guard(
    name="doc_exists",
    record_name="GuardDoc",
    id_path="payload.doc_id",
    not_found_code=Some("DOC_NOT_FOUND"),
  )
  assert_eq(c_exists.status_hint, None)
  assert_eq(
    c_exists.record_guard,
    Some(
      @core.RecordGuardSpec::new(
        record_name="GuardDoc",
        id_path="payload.doc_id",
        not_found_code=Some("DOC_NOT_FOUND"),
      ),
    ),
  )
  assert_eq(
    c_exists.admission_snapshot,
    Some(
      @core.AdmissionSnapshot::new([
        @core.AdmissionLockMode::RecordLock(
          record_name="GuardDoc",
          id_path="payload.doc_id",
          attribute_query=["id"],
        ),
      ]),
    ),
  )

  // Condition::record_guard with owner_field + extra_locks + status_hint
  let extra_lock = @core.AdmissionLockMode::RecordLock(
    record_name="GuardUser",
    id_path="payload.user_id",
    attribute_query=["id", "name"],
  )
  let c_owned = @core.Condition::record_guard(
    name="doc_owned",
    record_name="GuardDoc",
    id_path="payload.doc_id",
    not_found_code=Some("DOC_NOT_FOUND"),
    owner_field=Some("owner_id"),
    forbidden_code=Some("DOC_FORBIDDEN"),
    status_hint=Some(410),
    extra_locks=[extra_lock],
  )
  assert_eq(c_owned.status_hint, Some(410))
  assert_eq(
    c_owned.admission_snapshot,
    Some(
      @core.AdmissionSnapshot::new([
        @core.AdmissionLockMode::RecordLock(
          record_name="GuardDoc",
          id_path="payload.doc_id",
          attribute_query=["id", "owner_id"],
        ),
        extra_lock,
      ]),
    ),
  )

  // owner_field = Some("id") deduplicates attribute_query to ["id"]
  let c_self_id = @core.Condition::record_guard(
    name="self_id_guard",
    record_name="GuardUser",
    id_path="payload.user_id",
    owner_field=Some("id"),
    forbidden_code=Some("USER_FORBIDDEN"),
  )
  assert_eq(
    c_self_id.admission_snapshot,
    Some(
      @core.AdmissionSnapshot::new([
        @core.AdmissionLockMode::RecordLock(
          record_name="GuardUser",
          id_path="payload.user_id",
          attribute_query=["id"],
        ),
      ]),
    ),
  )
}

///|
test "validate_conditions enforces all RecordGuardSpec compile-time rules on Interaction and PolicyBinding" {
  let (entities, relations) = v212_rg_base_entities()
  let compile_interaction = fn(
    it : @core.Interaction,
  ) -> @core.Schema raise @core.SchemaError {
    @core.Schema::compile([
      @core.SchemaModule::new("m_rg_it", entities~, relations~, interactions=[
        it,
      ]),
    ])
  }

  // 1. Condition declaring none of predicate / handler_name / record_guard is rejected
  assert_schema_invalid_interaction(
    () => {
      compile_interaction(
        @core.Interaction::new(
          name="EmptyCond",
          action=@core.Action::new("EmptyCond", kind=@core.ActionKind::Update),
          conditions=Some(
            @core.Conditions::single(@core.Condition::new("empty_c")),
          ),
        ),
      )
    },
    "EmptyCond",
    "predicate, handler_name, or record_guard",
  )

  // 2. Unknown record_name and Relation name as record_name are rejected
  assert_schema_unknown_ref(
    () => {
      compile_interaction(
        @core.Interaction::new(
          name="BadEntityGuard",
          action=@core.Action::new(
            "BadEntityGuard",
            kind=@core.ActionKind::Update,
          ),
          conditions=Some(
            @core.Conditions::single(
              @core.Condition::record_guard(
                name="g_missing_ent",
                record_name="NonExistentEntity",
                id_path="payload.doc_id",
                not_found_code=Some("DOC_NOT_FOUND"),
              ),
            ),
          ),
        ),
      )
    },
    "Entity",
    "NonExistentEntity",
  )
  assert_schema_unknown_ref(
    () => {
      compile_interaction(
        @core.Interaction::new(
          name="RelAsGuard",
          action=@core.Action::new("RelAsGuard", kind=@core.ActionKind::Update),
          conditions=Some(
            @core.Conditions::single(
              @core.Condition::record_guard(
                name="g_rel",
                record_name="GuardDocAuthor",
                id_path="payload.rel_id",
                not_found_code=Some("REL_NOT_FOUND"),
              ),
            ),
          ),
        ),
      )
    },
    "Entity",
    "GuardDocAuthor",
  )

  // 3. Invalid id_path forms (empty, bare, non-payload prefix, trailing dot, double dot, bad segment)
  let bad_paths = [
    "", "payload", "payload.", "doc_id", "metadata.doc_id", "payload..doc_id", "payload.1bad",
  ]
  for bp in bad_paths {
    assert_schema_invalid_interaction(
      () => {
        compile_interaction(
          @core.Interaction::new(
            name="BadPathGuard",
            action=@core.Action::new(
              "BadPathGuard",
              kind=@core.ActionKind::Update,
            ),
            conditions=Some(
              @core.Conditions::single(
                @core.Condition::record_guard(
                  name="g_bad_path",
                  record_name="GuardDoc",
                  id_path=bp,
                  not_found_code=Some("DOC_NOT_FOUND"),
                ),
              ),
            ),
          ),
        )
      },
      "BadPathGuard",
      "payload.<field>",
    )
  }

  // 4. Neither not_found_code nor owner_field, and empty not_found_code
  assert_schema_invalid_interaction(
    () => {
      compile_interaction(
        @core.Interaction::new(
          name="EmptyGuardCfg",
          action=@core.Action::new(
            "EmptyGuardCfg",
            kind=@core.ActionKind::Update,
          ),
          conditions=Some(
            @core.Conditions::single(
              @core.Condition::record_guard(
                name="g_noop",
                record_name="GuardDoc",
                id_path="payload.doc_id",
              ),
            ),
          ),
        ),
      )
    },
    "EmptyGuardCfg",
    "not_found_code or owner_field",
  )
  assert_schema_invalid_interaction(
    () => {
      compile_interaction(
        @core.Interaction::new(
          name="BlankNotFound",
          action=@core.Action::new(
            "BlankNotFound",
            kind=@core.ActionKind::Update,
          ),
          conditions=Some(
            @core.Conditions::single(
              @core.Condition::record_guard(
                name="g_blank_nf",
                record_name="GuardDoc",
                id_path="payload.doc_id",
                not_found_code=Some(""),
              ),
            ),
          ),
        ),
      )
    },
    "BlankNotFound",
    "not_found_code must be non-empty",
  )

  // 5. owner_field unknown property, missing forbidden_code, or empty forbidden_code
  assert_schema_unknown_ref(
    () => {
      compile_interaction(
        @core.Interaction::new(
          name="UnknownOwnerField",
          action=@core.Action::new(
            "UnknownOwnerField",
            kind=@core.ActionKind::Update,
          ),
          conditions=Some(
            @core.Conditions::single(
              @core.Condition::record_guard(
                name="g_bad_owner",
                record_name="GuardDoc",
                id_path="payload.doc_id",
                owner_field=Some("no_such_col"),
                forbidden_code=Some("FORBIDDEN"),
              ),
            ),
          ),
        ),
      )
    },
    "Property",
    "GuardDoc.no_such_col",
  )
  assert_schema_invalid_interaction(
    () => {
      compile_interaction(
        @core.Interaction::new(
          name="MissingForbiddenCode",
          action=@core.Action::new(
            "MissingForbiddenCode",
            kind=@core.ActionKind::Update,
          ),
          conditions=Some(
            @core.Conditions::single(
              @core.Condition::record_guard(
                name="g_no_forb",
                record_name="GuardDoc",
                id_path="payload.doc_id",
                owner_field=Some("owner_id"),
              ),
            ),
          ),
        ),
      )
    },
    "MissingForbiddenCode",
    "forbidden_code",
  )
  assert_schema_invalid_interaction(
    () => {
      compile_interaction(
        @core.Interaction::new(
          name="BlankForbiddenCode",
          action=@core.Action::new(
            "BlankForbiddenCode",
            kind=@core.ActionKind::Update,
          ),
          conditions=Some(
            @core.Conditions::single(
              @core.Condition::record_guard(
                name="g_blank_forb",
                record_name="GuardDoc",
                id_path="payload.doc_id",
                owner_field=Some("owner_id"),
                forbidden_code=Some(""),
              ),
            ),
          ),
        ),
      )
    },
    "BlankForbiddenCode",
    "forbidden_code",
  )

  // 6. Covering RecordLock checks: missing lock, mismatched id_path, missing owner_field in attribute_query, sibling-only lock
  let raw_guard_spec = @core.RecordGuardSpec::new(
    record_name="GuardDoc",
    id_path="payload.doc_id",
    not_found_code=Some("DOC_NOT_FOUND"),
    owner_field=Some("owner_id"),
    forbidden_code=Some("DOC_FORBIDDEN"),
  )
  assert_schema_invalid_interaction(
    () => {
      compile_interaction(
        @core.Interaction::new(
          name="NoLockGuard",
          action=@core.Action::new("NoLockGuard", kind=@core.ActionKind::Update),
          conditions=Some(
            @core.Conditions::single(
              @core.Condition::new(
                "g_nolock",
                record_guard=Some(raw_guard_spec),
              ),
            ),
          ),
        ),
      )
    },
    "NoLockGuard",
    "covering AdmissionLockMode::RecordLock",
  )
  assert_schema_invalid_interaction(
    () => {
      compile_interaction(
        @core.Interaction::new(
          name="LockMissingOwnerCol",
          action=@core.Action::new(
            "LockMissingOwnerCol",
            kind=@core.ActionKind::Update,
          ),
          conditions=Some(
            @core.Conditions::single(
              @core.Condition::new(
                "g_partial_lock",
                record_guard=Some(raw_guard_spec),
                admission_snapshot=Some(
                  @core.AdmissionSnapshot::new([
                    @core.AdmissionLockMode::RecordLock(
                      record_name="GuardDoc",
                      id_path="payload.doc_id",
                      attribute_query=["id", "title"],
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ),
      )
    },
    "LockMissingOwnerCol",
    "covering AdmissionLockMode::RecordLock",
  )
  assert_schema_invalid_interaction(
    () => {
      compile_interaction(
        @core.Interaction::new(
          name="LockWrongPath",
          action=@core.Action::new(
            "LockWrongPath",
            kind=@core.ActionKind::Update,
          ),
          admission_snapshot=Some(
            @core.AdmissionSnapshot::new([
              @core.AdmissionLockMode::RecordLock(
                record_name="GuardDoc",
                id_path="payload.other_id",
                attribute_query=[],
              ),
            ]),
          ),
          conditions=Some(
            @core.Conditions::single(
              @core.Condition::new(
                "g_wrong_path",
                record_guard=Some(raw_guard_spec),
              ),
            ),
          ),
        ),
      )
    },
    "LockWrongPath",
    "covering AdmissionLockMode::RecordLock",
  )
  // Sibling condition's lock does NOT cover a different condition missing its own/interaction lock
  assert_schema_invalid_interaction(
    () => {
      compile_interaction(
        @core.Interaction::new(
          name="SiblingLockOnly",
          action=@core.Action::new(
            "SiblingLockOnly",
            kind=@core.ActionKind::Update,
          ),
          conditions=Some(
            @core.Conditions::and_(
              @core.Conditions::single(
                @core.Condition::new(
                  "sibling_with_lock",
                  predicate=Some(@core.BoolExp::True),
                  admission_snapshot=Some(
                    @core.AdmissionSnapshot::new([
                      @core.AdmissionLockMode::RecordLock(
                        record_name="GuardDoc",
                        id_path="payload.doc_id",
                        attribute_query=[],
                      ),
                    ]),
                  ),
                ),
              ),
              @core.Conditions::single(
                @core.Condition::new(
                  "g_uncovered",
                  record_guard=Some(raw_guard_spec),
                ),
              ),
            ),
          ),
        ),
      )
    },
    "SiblingLockOnly",
    "covering AdmissionLockMode::RecordLock",
  )

  // PolicyBinding missing covering lock is also rejected
  assert_schema_invalid_interaction(
    () => {
      @core.Schema::compile([
        @core.SchemaModule::new("m_pb_base", entities~, relations~, interactions=[
          @core.Interaction::new(
            name="PbUncovered",
            action=@core.Action::new(
              "PbUncovered",
              kind=@core.ActionKind::Update,
            ),
            visibility=@core.InteractionVisibility::Protected,
          ),
        ]),
        @core.SchemaModule::new("m_pb_guard", policy_bindings=[
          @core.PolicyBinding::new(
            interaction_name="PbUncovered",
            conditions=@core.Conditions::not_(
              @core.Conditions::single(
                @core.Condition::new(
                  "g_pb_nolock",
                  record_guard=Some(raw_guard_spec),
                ),
              ),
            ),
          ),
        ]),
      ])
    },
    "PbUncovered",
    "covering AdmissionLockMode::RecordLock",
  )
}

///|
test "valid RecordGuardSpec combinations compile (inline FK, FilteredEntity, wildcards, nested id_path, PolicyBinding) and Pass 1 preserves TransactionalRead vs ReadOnlyQuery" {
  let (entities, relations) = v212_rg_base_entities()

  // 1. Interaction-level empty attribute_query covers owner_field on inline FK & FilteredEntity
  let edit_by_fk = @core.Interaction::new(
    name="EditByAuthorFk",
    action=@core.Action::new("EditByAuthorFk", kind=@core.ActionKind::Update),
    admission_snapshot=Some(
      @core.AdmissionSnapshot::new([
        @core.AdmissionLockMode::RecordLock(
          record_name="GuardDoc",
          id_path="payload.nested.doc_id",
          attribute_query=[],
        ),
      ]),
    ),
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::new(
          "fk_owner_guard",
          record_guard=Some(
            @core.RecordGuardSpec::new(
              record_name="GuardDoc",
              id_path="payload.nested.doc_id",
              not_found_code=Some("DOC_NOT_FOUND"),
              owner_field=Some("author_ref"),
              forbidden_code=Some("NOT_AUTHOR"),
            ),
          ),
        ),
      ),
    ),
  )

  // 2. FilteredEntity guard with wildcard attribute_query ["*"]
  let edit_active = @core.Interaction::new(
    name="EditActiveDoc",
    action=@core.Action::new("EditActiveDoc", kind=@core.ActionKind::Update),
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::new(
          "active_owner_guard",
          record_guard=Some(
            @core.RecordGuardSpec::new(
              record_name="ActiveGuardDoc",
              id_path="payload.doc_id",
              owner_field=Some("owner_id"),
              forbidden_code=Some("ACTIVE_FORBIDDEN"),
            ),
          ),
          admission_snapshot=Some(
            @core.AdmissionSnapshot::new([
              @core.AdmissionLockMode::RecordLock(
                record_name="ActiveGuardDoc",
                id_path="payload.doc_id",
                attribute_query=["*"],
              ),
            ]),
          ),
        ),
      ),
    ),
  )

  // 3. Inline Get with Condition::record_guard -> Pass 1 TransactionalRead (persist_interaction_event=false)
  let get_inline_guarded = @core.Interaction::new(
    name="GetInlineGuarded",
    action=@core.Action::new("GetInlineGuarded", kind=@core.ActionKind::Get),
    visibility=@core.InteractionVisibility::Protected,
    data=Some(@core.Data::new("GuardDoc")),
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::record_guard(
          name="doc_read_guard",
          record_name="GuardDoc",
          id_path="payload.doc_id",
          not_found_code=Some("DOC_NOT_FOUND"),
          owner_field=Some("owner_id"),
          forbidden_code=Some("DOC_FORBIDDEN"),
        ),
      ),
    ),
  )

  // 4. Cross-module PolicyBinding attaching Condition::record_guard to lockless Get -> Pass 1 TransactionalRead
  let get_pb_guarded = @core.Interaction::new(
    name="GetPbGuarded",
    action=@core.Action::new("GetPbGuarded", kind=@core.ActionKind::Get),
    visibility=@core.InteractionVisibility::Protected,
    data=Some(@core.Data::new("GuardDoc")),
  )

  // 5. Cross-module PolicyBinding reusing Interaction.admission_snapshot RecordLock with qualified wildcard
  let get_pb_reuses_it_lock = @core.Interaction::new(
    name="GetPbReusesLock",
    action=@core.Action::new("GetPbReusesLock", kind=@core.ActionKind::Get),
    visibility=@core.InteractionVisibility::Protected,
    data=Some(@core.Data::new("GuardDoc")),
    admission_snapshot=Some(
      @core.AdmissionSnapshot::new([
        @core.AdmissionLockMode::RecordLock(
          record_name="GuardDoc",
          id_path="payload.doc_id",
          attribute_query=["GuardDoc.*"],
        ),
      ]),
    ),
  )

  // 6. Lockless Get with predicate + status_hint -> Pass 1 ReadOnlyQuery
  let get_lockless_hint = @core.Interaction::new(
    name="GetLocklessHint",
    action=@core.Action::new("GetLocklessHint", kind=@core.ActionKind::Get),
    visibility=@core.InteractionVisibility::Protected,
    data=Some(@core.Data::new("GuardDoc")),
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::new(
          "tenant_required",
          predicate=Some(
            @core.BoolExp::atom("payload.tenant_id", @core.MatchOp::IsNotNull),
          ),
          violation_code=Some("TENANT_REQUIRED"),
          status_hint=Some(422),
        ),
      ),
    ),
  )

  let schema = @core.Schema::compile([
    @core.SchemaModule::new("m_rg_domain", entities~, relations~, interactions=[
      edit_by_fk, edit_active, get_inline_guarded, get_pb_guarded, get_pb_reuses_it_lock,
      get_lockless_hint,
    ]),
    @core.SchemaModule::new("m_rg_policies", policy_bindings=[
      @core.PolicyBinding::new(
        interaction_name="GetPbGuarded",
        conditions=@core.Conditions::single(
          @core.Condition::record_guard(
            name="pb_doc_guard",
            record_name="GuardDoc",
            id_path="payload.doc_id",
            not_found_code=Some("DOC_NOT_FOUND"),
            owner_field=Some("owner_id"),
            forbidden_code=Some("DOC_FORBIDDEN"),
          ),
        ),
      ),
      @core.PolicyBinding::new(
        interaction_name="GetPbReusesLock",
        conditions=@core.Conditions::single(
          @core.Condition::new(
            "pb_reused_guard",
            record_guard=Some(
              @core.RecordGuardSpec::new(
                record_name="GuardDoc",
                id_path="payload.doc_id",
                owner_field=Some("owner_id"),
                forbidden_code=Some("DOC_FORBIDDEN"),
              ),
            ),
          ),
        ),
      ),
    ]),
  ])

  let p_inline = schema
    .plan()
    .find_interaction_plan("GetInlineGuarded")
    .unwrap()
  assert_eq(p_inline.execution_mode, @core.ExecutionMode::TransactionalRead)
  assert_false(p_inline.persist_interaction_event)
  assert_false(p_inline.run_retention_hook)

  let p_pb = schema.plan().find_interaction_plan("GetPbGuarded").unwrap()
  assert_eq(p_pb.execution_mode, @core.ExecutionMode::TransactionalRead)
  assert_false(p_pb.persist_interaction_event)
  assert_false(p_pb.run_retention_hook)

  let p_pb_reuse = schema
    .plan()
    .find_interaction_plan("GetPbReusesLock")
    .unwrap()
  assert_eq(p_pb_reuse.execution_mode, @core.ExecutionMode::TransactionalRead)
  assert_false(p_pb_reuse.persist_interaction_event)

  let p_ro = schema.plan().find_interaction_plan("GetLocklessHint").unwrap()
  assert_eq(p_ro.execution_mode, @core.ExecutionMode::ReadOnlyQuery)
  assert_false(p_ro.persist_interaction_event)
  assert_false(p_ro.run_retention_hook)
}
