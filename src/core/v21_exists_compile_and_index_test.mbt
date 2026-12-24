///|
/// Axiom v2.1 cross-entity `BoolExp::Exists` / `BoolExp::NotExists` compile validation
/// and Pass 5 secondary index synthesis tests (runs on wasm-gc, native, js).

///|
test "BoolExp::Exists/NotExists referenced_keys isolates outer host_property only" {
  let expr = @core.BoolExp::and_(
    @core.BoolExp::atom("status", @core.MatchOp::eq(Json::string("active"))),
    @core.BoolExp::exists(
      target_entity="Membership",
      join_pairs=[
        @core.KeyEquiJoinPair::new(
          host_property="tenant_id",
          source_property="org_id",
        ),
        @core.KeyEquiJoinPair::new(
          host_property="id",
          source_property="member_user_id",
        ),
      ],
      filter=@core.BoolExp::and_(
        @core.BoolExp::atom("role", @core.MatchOp::eq(Json::string("admin"))),
        @core.BoolExp::not_exists(
          target_entity="Suspension",
          join_pairs=[
            @core.KeyEquiJoinPair::new(
              host_property="member_user_id",
              source_property="suspended_uid",
            ),
          ],
          filter=@core.BoolExp::atom(
            "reason",
            @core.MatchOp::eq(Json::string("fraud")),
          ),
        ),
      ),
    ),
  )
  // Must ONLY contain outer keys ("status", "tenant_id", "id"); never target_entity columns!
  assert_eq(expr.referenced_keys(), ["status", "tenant_id", "id"])

  let standalone_not_exists = @core.BoolExp::not_exists(
    target_entity="Blocklist",
    join_pairs=[
      @core.KeyEquiJoinPair::new(
        host_property="email",
        source_property="blocked_email",
      ),
      @core.KeyEquiJoinPair::new(
        host_property="email",
        source_property="secondary_email",
      ),
    ],
    filter=@core.BoolExp::atom("active", @core.MatchOp::eq(Json::boolean(true))),
  )
  assert_eq(standalone_not_exists.referenced_keys(), ["email"])
}

///|
test "Schema::compile validates Exists/NotExists targets, views, nested HierarchyMatch, and negative controls" {
  let folder = @core.Entity::new("ExFolder", properties=[
    @core.Property::string("parent_id", nullable=true),
    @core.Property::string("tenant_id"),
    @core.Property::string("name"),
  ])
  let doc = @core.Entity::new("ExDoc", properties=[
    @core.Property::string("tenant_id"),
    @core.Property::string("folder_id"),
    @core.Property::string("owner_id"),
    @core.Property::string("status"),
  ])
  let grant = @core.Entity::new("ExGrant", properties=[
    @core.Property::string("tenant_id"),
    @core.Property::string("folder_id"),
    @core.Property::string("grantee_id"),
    @core.Property::string("level"),
    @core.Property::boolean("revoked"),
  ])
  let active_grant = @core.Entity::filtered(
    "ExActiveGrant",
    base_entity="ExGrant",
    match_exp=@core.BoolExp::atom(
      "revoked",
      @core.MatchOp::eq(Json::boolean(false)),
    ),
  )
  let note_asset = @core.Entity::new("ExNoteAsset", properties=[
    @core.Property::string("doc_id"),
    @core.Property::string("tag"),
  ])
  let video_asset = @core.Entity::new("ExVideoAsset", properties=[
    @core.Property::string("doc_id"),
    @core.Property::int("duration"),
  ])
  let media_union = @core.Entity::merged(
    "ExMediaUnion",
    input_entities=["ExNoteAsset", "ExVideoAsset"],
    common_properties=[@core.Property::string("doc_id")],
  )

  // Positive 1: FilteredEntity with Exists targeting FilteredEntity + nested HierarchyMatch + MergedEntity
  let accessible_docs = @core.Entity::filtered(
    "ExAccessibleDoc",
    base_entity="ExDoc",
    match_exp=@core.BoolExp::and_(
      @core.BoolExp::exists(
        target_entity="ExActiveGrant",
        join_pairs=[
          @core.KeyEquiJoinPair::new(
            host_property="tenant_id",
            source_property="tenant_id",
          ),
          @core.KeyEquiJoinPair::new(
            host_property="folder_id",
            source_property="folder_id",
          ),
        ],
        filter=@core.BoolExp::and_(
          @core.BoolExp::atom("level", @core.MatchOp::eq(Json::string("read"))),
          @core.BoolExp::exists(
            target_entity="ExFolder",
            join_pairs=[
              @core.KeyEquiJoinPair::new(
                host_property="folder_id",
                source_property="id",
              ),
            ],
            filter=@core.BoolExp::hierarchy_match(
              parent_key="parent_id",
              root_id=Json::string("root-1"),
              direction=@core.HierarchyDirection::Descendants,
              include_self=true,
              max_depth=16,
            ),
          ),
        ),
      ),
      @core.BoolExp::not_exists(
        target_entity="ExMediaUnion",
        join_pairs=[
          @core.KeyEquiJoinPair::new(
            host_property="id",
            source_property="doc_id",
          ),
        ],
        filter=@core.BoolExp::atom(
          "__type",
          @core.MatchOp::eq(Json::string("ExVideoAsset")),
        ),
      ),
    ),
  )

  // Positive 2: Interaction DataPolicy + AdmissionSnapshot.MatchLock using Exists/NotExists
  let get_docs = @core.Interaction::new(
    name="get_ex_docs",
    action=@core.Action::new("get_ex_docs", kind=@core.ActionKind::Get),
    visibility=@core.InteractionVisibility::Public,
    data=Some(
      @core.Data::new(
        "ExDoc",
        policy=Some(
          @core.DataPolicy::new(
            match_exp=Some(
              @core.BoolExp::exists(
                target_entity="ExActiveGrant",
                join_pairs=[
                  @core.KeyEquiJoinPair::new(
                    host_property="folder_id",
                    source_property="folder_id",
                  ),
                ],
                filter=@core.BoolExp::atom(
                  "level",
                  @core.MatchOp::eq(Json::string("read")),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  )
  let archive_doc = @core.Interaction::new(
    name="archive_ex_doc",
    action=@core.Action::new(
      "archive_ex_doc",
      kind=@core.ActionKind::Custom("archive_ex_doc"),
    ),
    visibility=@core.InteractionVisibility::Public,
    admission_snapshot=Some(
      @core.AdmissionSnapshot::new([
        @core.AdmissionLockMode::MatchLock(
          record_name="ExDoc",
          match_exp=@core.BoolExp::not_exists(
            target_entity="ExGrant",
            join_pairs=[
              @core.KeyEquiJoinPair::new(
                host_property="folder_id",
                source_property="folder_id",
              ),
            ],
            filter=@core.BoolExp::atom(
              "level",
              @core.MatchOp::eq(Json::string("admin")),
            ),
          ),
          attribute_query=["*"],
        ),
      ]),
    ),
  )

  let _ok_schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "ex_positive",
      entities=[
        folder, doc, grant, active_grant, note_asset, video_asset, media_union, accessible_docs,
      ],
      interactions=[get_docs, archive_doc],
    ),
  ])

  // Negative 1: Unknown target_entity -> UnknownReference(ref_kind="Entity")
  let mut caught_unknown_target = false
  try {
    let bad = @core.Entity::filtered(
      "BadTargetView",
      base_entity="ExDoc",
      match_exp=@core.BoolExp::exists(target_entity="GhostEntity", join_pairs=[
        @core.KeyEquiJoinPair::new(
          host_property="folder_id",
          source_property="id",
        ),
      ]),
    )
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("neg1", entities=[doc, bad]),
    ])
  } catch {
    @core.SchemaError::UnknownReference(
      ref_kind="Entity",
      ref_name="GhostEntity",
      ..
    ) => caught_unknown_target = true
    _ => ()
  }
  assert_true(
    caught_unknown_target,
    msg="unknown target_entity in Exists must fail compile",
  )

  // Negative 2: Empty join_pairs -> ConflictingDeclaration
  let mut caught_empty_pairs = false
  try {
    let bad = @core.Entity::filtered(
      "EmptyPairsView",
      base_entity="ExDoc",
      match_exp=@core.BoolExp::exists(target_entity="ExGrant", join_pairs=[]),
    )
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("neg2", entities=[doc, grant, bad]),
    ])
  } catch {
    @core.SchemaError::ConflictingDeclaration(..) => caught_empty_pairs = true
    _ => ()
  }
  assert_true(
    caught_empty_pairs,
    msg="empty join_pairs in Exists must fail compile",
  )

  // Negative 3: Unknown outer host_property -> UnknownReference(ref_kind="Property")
  let mut caught_bad_host = false
  try {
    let bad = @core.Entity::filtered(
      "BadHostView",
      base_entity="ExDoc",
      match_exp=@core.BoolExp::exists(target_entity="ExGrant", join_pairs=[
        @core.KeyEquiJoinPair::new(
          host_property="missing_outer_col",
          source_property="folder_id",
        ),
      ]),
    )
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("neg3", entities=[doc, grant, bad]),
    ])
  } catch {
    @core.SchemaError::UnknownReference(
      ref_kind="Property",
      ref_name="ExDoc.missing_outer_col",
      ..
    ) => caught_bad_host = true
    _ => ()
  }
  assert_true(
    caught_bad_host,
    msg="unknown outer host_property in Exists must fail compile",
  )

  // Negative 4: Unknown inner source_property -> UnknownReference(ref_kind="Property")
  let mut caught_bad_src = false
  try {
    let bad = @core.Entity::filtered(
      "BadSrcView",
      base_entity="ExDoc",
      match_exp=@core.BoolExp::not_exists(target_entity="ExGrant", join_pairs=[
        @core.KeyEquiJoinPair::new(
          host_property="folder_id",
          source_property="missing_target_col",
        ),
      ]),
    )
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("neg4", entities=[doc, grant, bad]),
    ])
  } catch {
    @core.SchemaError::UnknownReference(
      ref_kind="Property",
      ref_name="ExGrant.missing_target_col",
      ..
    ) => caught_bad_src = true
    _ => ()
  }
  assert_true(
    caught_bad_src,
    msg="unknown target source_property in NotExists must fail compile",
  )

  // Negative 5: Unknown property inside filter -> UnknownReference on target_entity
  let mut caught_bad_filter = false
  try {
    let bad = @core.Entity::filtered(
      "BadFilterView",
      base_entity="ExDoc",
      match_exp=@core.BoolExp::exists(
        target_entity="ExGrant",
        join_pairs=[
          @core.KeyEquiJoinPair::new(
            host_property="folder_id",
            source_property="folder_id",
          ),
        ],
        filter=@core.BoolExp::atom(
          "nonexistent_filter_col",
          @core.MatchOp::eq(Json::string("x")),
        ),
      ),
    )
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("neg5", entities=[doc, grant, bad]),
    ])
  } catch {
    @core.SchemaError::UnknownReference(
      ref_kind="Property",
      ref_name="ExGrant.nonexistent_filter_col",
      ..
    ) => caught_bad_filter = true
    _ => ()
  }
  assert_true(
    caught_bad_filter,
    msg="unknown property in Exists.filter must fail compile",
  )

  // Negative 6: Non-positive max_depth inside nested HierarchyMatch in Exists.filter
  let mut caught_bad_depth = false
  try {
    let bad = @core.Entity::filtered(
      "BadDepthView",
      base_entity="ExDoc",
      match_exp=@core.BoolExp::exists(
        target_entity="ExFolder",
        join_pairs=[
          @core.KeyEquiJoinPair::new(
            host_property="folder_id",
            source_property="id",
          ),
        ],
        filter=@core.BoolExp::hierarchy_match(
          parent_key="parent_id",
          root_id=Json::string("r0"),
          max_depth=0,
        ),
      ),
    )
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("neg6", entities=[doc, folder, bad]),
    ])
  } catch {
    @core.SchemaError::ConflictingDeclaration(..) => caught_bad_depth = true
    _ => ()
  }
  assert_true(
    caught_bad_depth,
    msg="non-positive HierarchyMatch max_depth inside Exists.filter must fail compile",
  )
}

///|
test "Schema::compile rejects Exists/NotExists in all single-row, DDL, and FilteredRelation contexts" {
  let doc = @core.Entity::new("FbdDoc", properties=[
    @core.Property::string("status"),
    @core.Property::string("folder_id"),
    @core.Property::int("attempt", nullable=true),
  ])
  let grant = @core.Entity::new("FbdGrant", properties=[
    @core.Property::string("folder_id"),
    @core.Property::string("level"),
  ])
  let evt = @core.Entity::new("FbdEvt", properties=[
    @core.Property::string("doc_id"),
  ])
  let exists_pred = @core.BoolExp::exists(
    target_entity="FbdGrant",
    join_pairs=[
      @core.KeyEquiJoinPair::new(
        host_property="folder_id",
        source_property="folder_id",
      ),
    ],
    filter=@core.BoolExp::atom("level", @core.MatchOp::eq(Json::string("read"))),
  )
  let not_exists_pred = @core.BoolExp::not_exists(target_entity="FbdGrant", join_pairs=[
    @core.KeyEquiJoinPair::new(
      host_property="folder_id",
      source_property="folder_id",
    ),
  ])

  // 1. IndexSpec.where_clause rejected
  let mut caught_idx = false
  try {
    let doc_with_idx = @core.Entity::new(
      "FbdDoc",
      properties=[
        @core.Property::string("status"),
        @core.Property::string("folder_id"),
      ],
      indexes=[
        @core.IndexSpec::new(
          "idx_fbd",
          ["status"],
          where_clause=Some(exists_pred),
        ),
      ],
    )
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("fbd_idx", entities=[doc_with_idx, grant]),
    ])
  } catch {
    @core.SchemaError::InvalidIndex(..) => caught_idx = true
    _ => ()
  }
  assert_true(
    caught_idx,
    msg="IndexSpec.where_clause must reject Exists/NotExists",
  )

  // 2. UniqueConstraint.where_clause rejected
  let mut caught_uq = false
  try {
    let doc_with_uq = @core.Entity::new(
      "FbdDoc",
      properties=[
        @core.Property::string("status"),
        @core.Property::string("folder_id"),
      ],
      constraints=[
        @core.UniqueConstraint::new(
          "uq_fbd",
          ["folder_id"],
          where_clause=Some(not_exists_pred),
        ),
      ],
    )
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("fbd_uq", entities=[doc_with_uq, grant]),
    ])
  } catch {
    @core.SchemaError::InvalidConstraint(..) => caught_uq = true
    _ => ()
  }
  assert_true(
    caught_uq,
    msg="UniqueConstraint.where_clause must reject Exists/NotExists",
  )

  // 3. RecordStateMachine.initial_state_rules rejected
  let mut caught_rsm_init = false
  try {
    let rsm = @core.RecordStateMachineSpec::new(
      state_property="status",
      states=[
        @core.StateNodeSpec::new("draft"),
        @core.StateNodeSpec::new("live"),
      ],
      initial_state="draft",
      initial_state_rules=[(exists_pred, "live")],
      transfers=[],
    )
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("fbd_rsm_init", entities=[doc, grant], computation_bindings=[
        @core.ComputationBinding::new(
          target=@core.BindingTarget::Property(
            record="FbdDoc",
            property="status",
          ),
          spec=@core.ComputationSpec::RecordStateMachine(rsm),
        ),
      ]),
    ])
  } catch {
    @core.SchemaError::InvalidComputation(..) => caught_rsm_init = true
    _ => ()
  }
  assert_true(
    caught_rsm_init,
    msg="RecordStateMachine.initial_state_rules must reject Exists/NotExists",
  )

  // 4. RecordStateTransfer.host_match rejected
  let mut caught_rsm_host = false
  try {
    let rsm = @core.RecordStateMachineSpec::new(
      state_property="status",
      states=[
        @core.StateNodeSpec::new("draft"),
        @core.StateNodeSpec::new("live"),
      ],
      initial_state="draft",
      transfers=[
        @core.RecordStateTransferSpec::new(
          current="draft",
          next="live",
          trigger_record="FbdEvt",
          target_id_path="doc_id",
          host_match=Some(not_exists_pred),
        ),
      ],
    )
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("fbd_rsm_host", entities=[doc, grant, evt], computation_bindings=[
        @core.ComputationBinding::new(
          target=@core.BindingTarget::Property(
            record="FbdDoc",
            property="status",
          ),
          spec=@core.ComputationSpec::RecordStateMachine(rsm),
        ),
      ]),
    ])
  } catch {
    @core.SchemaError::InvalidComputation(..) => caught_rsm_host = true
    _ => ()
  }
  assert_true(
    caught_rsm_host,
    msg="RecordStateTransfer.host_match must reject Exists/NotExists",
  )

  // 5. ExternalProcessSpec.settle_host_match rejected
  let mut caught_ep = false
  try {
    let ep = @core.ExternalProcessSpec::new(
      name="fbd_ep",
      host_entity="FbdDoc",
      attempt_fence_property="attempt",
      outbox_topic="fbd.topic",
      state_property=Some("status"),
      trigger_state=Some("draft"),
      settle_host_match=Some(exists_pred),
    )
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("fbd_ep_mod", entities=[doc, grant], external_processes=[
        ep,
      ]),
    ])
  } catch {
    @core.SchemaError::InvalidExternalProcess(..) => caught_ep = true
    _ => ()
  }
  assert_true(
    caught_ep,
    msg="ExternalProcessSpec.settle_host_match must reject Exists/NotExists",
  )

  // 6. FilteredRelationSpec.match_exp rejected
  let mut caught_fr = false
  try {
    let base_rel = @core.Relation::new(
      source="FbdDoc",
      source_property="grants",
      target="FbdGrant",
      target_property="docs",
      cardinality=@core.Cardinality::ManyToMany,
      name=Some("FbdDocGrantRel"),
    )
    let filtered_rel = @core.Relation::filtered(
      name="FbdFilteredRel",
      base_relation="FbdDocGrantRel",
      source="FbdDoc",
      source_property="filtered_grants",
      target="FbdGrant",
      target_property="filtered_docs",
      cardinality=@core.Cardinality::ManyToMany,
      match_exp=exists_pred,
    )
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("fbd_fr_mod", entities=[doc, grant], relations=[
        base_rel, filtered_rel,
      ]),
    ])
  } catch {
    @core.SchemaError::ConflictingDeclaration(kind="FilteredRelation", ..) =>
      caught_fr = true
    _ => ()
  }
  assert_true(
    caught_fr,
    msg="FilteredRelationSpec.match_exp must reject Exists/NotExists",
  )
}

///|
test "Pass 5 synthesizes target-table indexes for Exists/NotExists across DataPolicy, FilteredEntity, Not/Or, and nested HierarchyMatch" {
  let folder = @core.Entity::new("P5Folder", properties=[
    @core.Property::string("parent_id", nullable=true),
    @core.Property::string("org_id"),
  ])
  let doc = @core.Entity::new("P5Doc", properties=[
    @core.Property::string("org_id"),
    @core.Property::string("folder_id"),
    @core.Property::string("author_id"),
  ])
  let acl = @core.Entity::new("P5Acl", properties=[
    @core.Property::string("org_id"),
    @core.Property::string("folder_id"),
    @core.Property::string("role"),
    @core.Property::int("priority"),
    @core.Property::boolean("active"),
  ])
  let active_acl = @core.Entity::filtered(
    "P5ActiveAcl",
    base_entity="P5Acl",
    match_exp=@core.BoolExp::atom(
      "active",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )
  // Explicit index already covering ["user_id", "code"] on P5Block -> Pass 5 must NOT duplicate
  let block = @core.Entity::new(
    "P5Block",
    properties=[
      @core.Property::string("user_id"),
      @core.Property::string("code"),
    ],
    indexes=[@core.IndexSpec::new("idx_p5_block_explicit", ["user_id", "code"])],
  )

  let get_docs = @core.Interaction::new(
    name="get_p5_docs",
    action=@core.Action::new("get_p5_docs", kind=@core.ActionKind::Get),
    visibility=@core.InteractionVisibility::Public,
    data=Some(
      @core.Data::new(
        "P5Doc",
        policy=Some(
          @core.DataPolicy::new(
            match_exp=Some(
              @core.BoolExp::and_(
                // Targets FilteredEntity P5ActiveAcl -> resolves to physical P5Acl with composite [org_id, folder_id, role, priority]
                @core.BoolExp::exists(
                  target_entity="P5ActiveAcl",
                  join_pairs=[
                    @core.KeyEquiJoinPair::new(
                      host_property="org_id",
                      source_property="org_id",
                    ),
                    @core.KeyEquiJoinPair::new(
                      host_property="folder_id",
                      source_property="folder_id",
                    ),
                  ],
                  filter=@core.BoolExp::and_(
                    @core.BoolExp::atom(
                      "role",
                      @core.MatchOp::eq(Json::string("editor")),
                    ),
                    @core.BoolExp::and_(
                      @core.BoolExp::atom(
                        "priority",
                        @core.MatchOp::gte(Json::number(5.0)),
                      ),
                      // Nested Exists with HierarchyMatch -> synthesizes P5Folder(parent_id)
                      @core.BoolExp::exists(
                        target_entity="P5Folder",
                        join_pairs=[
                          @core.KeyEquiJoinPair::new(
                            host_property="folder_id",
                            source_property="id",
                          ),
                        ],
                        filter=@core.BoolExp::hierarchy_match(
                          parent_key="parent_id",
                          root_id=Json::string("f-root"),
                        ),
                      ),
                    ),
                  ),
                ),
                // Inside Not(...): targets P5Block already covered by explicit index -> zero redundant index
                @core.BoolExp::not_(
                  @core.BoolExp::exists(
                    target_entity="P5Block",
                    join_pairs=[
                      @core.KeyEquiJoinPair::new(
                        host_property="author_id",
                        source_property="user_id",
                      ),
                    ],
                    filter=@core.BoolExp::atom(
                      "code",
                      @core.MatchOp::eq(Json::string("ban")),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  )

  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "p5_exists_mod",
      entities=[folder, doc, acl, active_acl, block],
      interactions=[get_docs],
    ),
  ])
  let inferred = schema.plan().inferred_indexes

  let has_index = fn(owner : String, cols : Array[String]) -> Bool {
    for ix in inferred {
      if ix.owner_record == owner &&
        ix.index.columns == ReadOnlyArray::from_array(cols) {
        return true
      }
    }
    false
  }

  // 1. P5ActiveAcl unfolds to physical P5Acl with composite leading join_pairs + filter eq + filter range
  assert_true(
    has_index("P5Acl", ["org_id", "folder_id", "role", "priority"]),
    msg="Pass 5 must synthesize composite [org_id, folder_id, role, priority] on physical P5Acl",
  )
  // Left-prefix subsumption must drop redundant shorter ["org_id", "folder_id"]
  assert_false(
    has_index("P5Acl", ["org_id", "folder_id"]),
    msg="Pass 5 left-prefix subsumption must eliminate shorter [org_id, folder_id] when longer composite exists",
  )
  // 2. Nested HierarchyMatch inside Exists.filter synthesizes P5Folder(parent_id)
  assert_true(
    has_index("P5Folder", ["parent_id"]),
    msg="Pass 5 must synthesize [parent_id] on P5Folder from nested HierarchyMatch inside Exists",
  )
  // 3. Explicit index on P5Block(["user_id", "code"]) must prevent redundant inferred index on P5Block
  let mut p5_block_count = 0
  for ix in inferred {
    if ix.owner_record == "P5Block" {
      p5_block_count = p5_block_count + 1
    }
  }
  assert_eq(p5_block_count, 0)
}
