///|
/// Compile-time validation, Theorem 1 ownership, and Pass 3 liveness tests for
/// `ExternalProcessSpec.co_owned_properties` and `ExternalProcessSpec.settle_host_match`
/// (runs on wasm-gc, native, and js).

///|
test "ExternalProcessSpec co_owned_properties and settle_host_match compile validation and Pass 3 liveness" {
  let job = @core.Entity::new("CoOwnJob", properties=[
    @core.Property::string("status", nullable=false),
    @core.Property::int("version", nullable=false),
    @core.Property::int(
      "attempt_fence",
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
    @core.Property::string("result_url", nullable=true),
    @core.Property::string("review_note", nullable=true),
    @core.Property::int("settled_at", nullable=true),
    @core.Property::boolean(
      "manual_locked",
      default_value=Some(@core.DefaultValueSpec::literal(Json::boolean(false))),
    ),
    @core.Property::int(
      "applied_rev",
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
    @core.Property::int(
      "target_rev",
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(1.0))),
    ),
  ])
  let start_evt = @core.Entity::new("CoOwnStartEvt", properties=[
    @core.Property::string("job_id"),
  ])
  let rsm = @core.RecordStateMachineSpec::new(
    state_property="status",
    version_property=Some("version"),
    states=[
      @core.StateNodeSpec::new("queued"),
      @core.StateNodeSpec::new("running"),
      @core.StateNodeSpec::new("completed"),
    ],
    initial_state="queued",
    transfers=[
      @core.RecordStateTransferSpec::new(
        current="queued",
        next="running",
        trigger_record="CoOwnStartEvt",
        target_id_path="job_id",
      ),
    ],
  )
  let ep = @core.ExternalProcessSpec::new(
    name="coown_render_ep",
    host_entity="CoOwnJob",
    attempt_fence_property="attempt_fence",
    outbox_topic="coown.render",
    state_property=Some("status"),
    trigger_state=Some("running"),
    on_completed=[
      @core.FieldPatchSpec::new(
        property="status",
        expr=@core.FieldPatchExpr::literal(Json::string("completed")),
      ),
      @core.FieldPatchSpec::new(
        property="result_url",
        expr=@core.FieldPatchExpr::OutcomePath("url"),
      ),
      @core.FieldPatchSpec::new(
        property="settled_at",
        expr=@core.FieldPatchExpr::NowMs,
      ),
    ],
    co_owned_properties=["result_url", "review_note", "status"],
    settle_host_match=Some(
      @core.BoolExp::and_(
        @core.BoolExp::atom(
          "manual_locked",
          @core.MatchOp::eq(Json::boolean(false)),
        ),
        @core.BoolExp::field_ref(
          "applied_rev",
          @core.ScalarCompareOp::Lt,
          "target_rev",
        ),
      ),
    ),
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "coown_mod",
      entities=[job, start_evt],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("coown_job_rsm"),
          target=@core.BindingTarget::Properties(record="CoOwnJob", properties=[
            "status", "version",
          ]),
          spec=@core.ComputationSpec::RecordStateMachine(rsm),
        ),
      ],
      external_processes=[ep],
    ),
  ])

  // All co_owned_properties are governed derived fields, never DataBased derived fields.
  assert_true(schema.is_derived_field("CoOwnJob", "result_url"))
  assert_true(schema.is_derived_field("CoOwnJob", "review_note"))
  assert_true(schema.is_derived_field("CoOwnJob", "status"))
  assert_true(schema.is_derived_field("CoOwnJob", "attempt_fence"))
  assert_true(schema.is_derived_field("CoOwnJob", "settled_at"))
  assert_false(schema.is_data_based_derived_field("CoOwnJob", "result_url"))
  assert_false(schema.is_data_based_derived_field("CoOwnJob", "review_note"))
  assert_false(schema.is_data_based_derived_field("CoOwnJob", "status"))

  // Pass 3 liveness includes every column referenced in settle_host_match (including FieldRef rhs).
  let rec_plan = schema.plan().find_record_plan("CoOwnJob").unwrap()
  assert_true(rec_plan.live_old_columns.contains("manual_locked"))
  assert_true(rec_plan.live_old_columns.contains("applied_rev"))
  assert_true(rec_plan.live_old_columns.contains("target_rev"))
  assert_true(rec_plan.live_old_columns.contains("status"))
}

///|
test "ExternalProcessSpec co_owned_properties and settle_host_match negative controls" {
  let item = @core.Entity::new("NegItem", properties=[
    @core.Property::string("job_id"),
  ])
  let parent_info = @core.Entity::new("NegParent", properties=[
    @core.Property::string("label"),
  ])
  let job = @core.Entity::new("NegJob", properties=[
    @core.Property::string("status", nullable=true),
    @core.Property::int(
      "fence_a",
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
    @core.Property::int(
      "fence_b",
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
    @core.Property::int("item_count", nullable=true),
    @core.Property::string("parent_id", nullable=true),
    @core.Property::string("parent_label", nullable=true),
    @core.Property::int("seq_no", nullable=true),
    @core.Property::string("parent_node", nullable=true),
    @core.Property::int(
      "rev",
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
  ])

  // 1. Unknown property in co_owned_properties -> UnknownReference
  let mut caught_unknown_co = false
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("neg_unknown_co", entities=[job], external_processes=[
        @core.ExternalProcessSpec::new(
          name="ep_unknown_co",
          host_entity="NegJob",
          attempt_fence_property="fence_a",
          outbox_topic="neg.ep",
          co_owned_properties=["nonexistent_col"],
        ),
      ]),
    ])
  } catch {
    @core.SchemaError::UnknownReference(ref_name~, ..) =>
      caught_unknown_co = ref_name == "NegJob.nonexistent_col"
    _ => ()
  }
  assert_true(
    caught_unknown_co,
    msg="unknown property in co_owned_properties must fail with UnknownReference",
  )

  // 2. Own attempt_fence_property in co_owned_properties -> InvalidExternalProcess
  let mut caught_own_fence = false
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("neg_own_fence", entities=[job], external_processes=[
        @core.ExternalProcessSpec::new(
          name="ep_own_fence",
          host_entity="NegJob",
          attempt_fence_property="fence_a",
          outbox_topic="neg.ep",
          co_owned_properties=["fence_a"],
        ),
      ]),
    ])
  } catch {
    @core.SchemaError::InvalidExternalProcess(..) => caught_own_fence = true
    _ => ()
  }
  assert_true(
    caught_own_fence,
    msg="attempt_fence_property in co_owned_properties must be rejected",
  )

  // 3. Another ExternalProcess's attempt_fence_property in co_owned_properties (both orders) -> DuplicateDerivedOwner
  for reverse_order in [false, true] {
    let ep1 = @core.ExternalProcessSpec::new(
      name="ep_first",
      host_entity="NegJob",
      attempt_fence_property="fence_a",
      outbox_topic="neg.ep1",
      co_owned_properties=["fence_b"],
    )
    let ep2 = @core.ExternalProcessSpec::new(
      name="ep_second",
      host_entity="NegJob",
      attempt_fence_property="fence_b",
      outbox_topic="neg.ep2",
    )
    let eps = if reverse_order { [ep2, ep1] } else { [ep1, ep2] }
    let mut caught_cross_fence = false
    try {
      let _ = @core.Schema::compile([
        @core.SchemaModule::new(
          "neg_cross_fence",
          entities=[job],
          external_processes=eps,
        ),
      ])
    } catch {
      @core.SchemaError::DuplicateDerivedOwner(target~, ..) =>
        caught_cross_fence = target == "property:NegJob.fence_b"
      _ => ()
    }
    assert_true(
      caught_cross_fence,
      msg="co_owned_properties touching another ExternalProcess attempt_fence_property must fail regardless of declaration order",
    )
  }

  // 4. DataBased Count property in co_owned_properties -> InvalidExternalProcess
  let jk = @core.JoinKeySpec::equi_join([
    @core.KeyEquiJoinPair::new(host_property="id", source_property="job_id"),
  ])
  let mut caught_count_co = false
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new(
        "neg_count_co",
        entities=[job, item],
        computation_bindings=[
          @core.ComputationBinding::new(
            id=Some("neg_item_count"),
            target=@core.BindingTarget::Property(
              record="NegJob",
              property="item_count",
            ),
            spec=@core.ComputationSpec::Count(
              @core.CountSpec::new(record_name="NegItem"),
            ),
            join_key=Some(jk),
          ),
        ],
        external_processes=[
          @core.ExternalProcessSpec::new(
            name="ep_count_co",
            host_entity="NegJob",
            attempt_fence_property="fence_a",
            outbox_topic="neg.ep",
            co_owned_properties=["item_count"],
          ),
        ],
      ),
    ])
  } catch {
    @core.SchemaError::InvalidExternalProcess(..) => caught_count_co = true
    _ => ()
  }
  assert_true(
    caught_count_co,
    msg="DataBased Count column in co_owned_properties must be rejected",
  )

  // 5. DataBased Lookup property in co_owned_properties -> InvalidExternalProcess
  let mut caught_lookup_co = false
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new(
        "neg_lookup_co",
        entities=[job, parent_info],
        computation_bindings=[
          @core.ComputationBinding::new(
            id=Some("neg_parent_lookup"),
            target=@core.BindingTarget::Property(
              record="NegJob",
              property="parent_label",
            ),
            spec=@core.ComputationSpec::Lookup(
              @core.LookupSpec::new(
                pointer_property="parent_id",
                target_entity="NegParent",
                projections=[
                  @core.LookupProjectionField::new(
                    host_property="parent_label",
                    target_property="label",
                  ),
                ],
              ),
            ),
          ),
        ],
        external_processes=[
          @core.ExternalProcessSpec::new(
            name="ep_lookup_co",
            host_entity="NegJob",
            attempt_fence_property="fence_a",
            outbox_topic="neg.ep",
            co_owned_properties=["parent_label"],
          ),
        ],
      ),
    ])
  } catch {
    @core.SchemaError::InvalidExternalProcess(..) => caught_lookup_co = true
    _ => ()
  }
  assert_true(
    caught_lookup_co,
    msg="DataBased Lookup column in co_owned_properties must be rejected",
  )

  // 6. Inherited MergedEntity DataBased Count property in co_owned_properties -> InvalidExternalProcess
  let all_jobs = @core.Entity::merged("AllNegJobs", input_entities=["NegJob"], common_properties=[
    @core.Property::int("item_count", nullable=true),
  ])
  let mut caught_merged_db_co = false
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new(
        "neg_merged_db_co",
        entities=[job, all_jobs, item],
        computation_bindings=[
          @core.ComputationBinding::new(
            id=Some("neg_merged_count"),
            target=@core.BindingTarget::Property(
              record="AllNegJobs",
              property="item_count",
            ),
            spec=@core.ComputationSpec::Count(
              @core.CountSpec::new(record_name="NegItem"),
            ),
            join_key=Some(jk),
          ),
        ],
        external_processes=[
          @core.ExternalProcessSpec::new(
            name="ep_merged_db_co",
            host_entity="NegJob",
            attempt_fence_property="fence_a",
            outbox_topic="neg.ep",
            co_owned_properties=["item_count"],
          ),
        ],
      ),
    ])
  } catch {
    @core.SchemaError::InvalidExternalProcess(..) => caught_merged_db_co = true
    _ => ()
  }
  assert_true(
    caught_merged_db_co,
    msg="MergedEntity-inherited DataBased column in co_owned_properties must be rejected",
  )

  // 7. ScopedSequence exclusive column in co_owned_properties -> DuplicateDerivedOwner
  let mut caught_seq_co = false
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new(
        "neg_seq_co",
        entities=[job],
        computation_bindings=[
          @core.ComputationBinding::new(
            id=Some("neg_seq"),
            target=@core.BindingTarget::Property(
              record="NegJob",
              property="seq_no",
            ),
            spec=@core.ComputationSpec::ScopedSequence(
              @core.ScopedSequenceSpec::new(name="neg_seq", scope=[
                @core.ScopedSequenceScopeItem::ScalarScope(
                  name="parent_node",
                  scalar_type=@core.ScalarType::String,
                  path="parent_node",
                ),
              ]),
            ),
          ),
        ],
        external_processes=[
          @core.ExternalProcessSpec::new(
            name="ep_seq_co",
            host_entity="NegJob",
            attempt_fence_property="fence_a",
            outbox_topic="neg.ep",
            co_owned_properties=["seq_no"],
          ),
        ],
      ),
    ])
  } catch {
    @core.SchemaError::DuplicateDerivedOwner(target~, ..) =>
      caught_seq_co = target == "property:NegJob.seq_no"
    _ => ()
  }
  assert_true(
    caught_seq_co,
    msg="ScopedSequence exclusive column in co_owned_properties must be rejected",
  )

  // 8. Unknown field in settle_host_match -> UnknownReference
  let mut caught_bad_settle_field = false
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("neg_settle_field", entities=[job], external_processes=[
        @core.ExternalProcessSpec::new(
          name="ep_bad_settle_field",
          host_entity="NegJob",
          attempt_fence_property="fence_a",
          outbox_topic="neg.ep",
          settle_host_match=Some(
            @core.BoolExp::atom(
              "missing_flag",
              @core.MatchOp::eq(Json::boolean(false)),
            ),
          ),
        ),
      ]),
    ])
  } catch {
    @core.SchemaError::UnknownReference(ref_name~, ..) =>
      caught_bad_settle_field = ref_name == "NegJob.missing_flag"
    _ => ()
  }
  assert_true(
    caught_bad_settle_field,
    msg="unknown field in settle_host_match must fail with UnknownReference",
  )

  // 9. Unknown rhs field in BoolExp::FieldRef inside settle_host_match -> UnknownReference
  let mut caught_bad_settle_rhs = false
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("neg_settle_rhs", entities=[job], external_processes=[
        @core.ExternalProcessSpec::new(
          name="ep_bad_settle_rhs",
          host_entity="NegJob",
          attempt_fence_property="fence_a",
          outbox_topic="neg.ep",
          settle_host_match=Some(
            @core.BoolExp::field_ref(
              "rev",
              @core.ScalarCompareOp::Lt,
              "ghost_rev_limit",
            ),
          ),
        ),
      ]),
    ])
  } catch {
    @core.SchemaError::UnknownReference(ref_name~, ..) =>
      caught_bad_settle_rhs = ref_name == "NegJob.ghost_rev_limit"
    _ => ()
  }
  assert_true(
    caught_bad_settle_rhs,
    msg="unknown FieldRef rhs in settle_host_match must fail with UnknownReference",
  )

  // 10. HierarchyMatch inside settle_host_match -> InvalidExternalProcess
  let mut caught_settle_hier = false
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("neg_settle_hier", entities=[job], external_processes=[
        @core.ExternalProcessSpec::new(
          name="ep_settle_hier",
          host_entity="NegJob",
          attempt_fence_property="fence_a",
          outbox_topic="neg.ep",
          settle_host_match=Some(
            @core.BoolExp::HierarchyMatch(
              parent_key="parent_node",
              root_id=@core.JsonLiteral::new(Json::string("root")),
              direction=@core.HierarchyDirection::Descendants,
              include_self=true,
              max_depth=4,
            ),
          ),
        ),
      ]),
    ])
  } catch {
    @core.SchemaError::InvalidExternalProcess(..) => caught_settle_hier = true
    _ => ()
  }
  assert_true(
    caught_settle_hier,
    msg="HierarchyMatch inside settle_host_match must be rejected",
  )
}

///|
test "ExternalProcessSpec co_owned_properties bidirectional MergedEntity Theorem 1 ownership" {
  let item = @core.Entity::new("MergedCoItem", properties=[
    @core.Property::string("job_id"),
  ])
  let parent_info = @core.Entity::new("MergedCoParent", properties=[
    @core.Property::string("label"),
  ])
  let start_evt = @core.Entity::new("MergedCoStartEvt", properties=[
    @core.Property::string("job_id"),
  ])
  let sub_job = @core.Entity::new("MergedCoSubJob", properties=[
    @core.Property::string("status", nullable=true),
    @core.Property::int("ver", nullable=true),
    @core.Property::int(
      "fence_a",
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
    @core.Property::int(
      "fence_b",
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
    @core.Property::string("result_url", nullable=true),
    @core.Property::int("item_count", nullable=true),
    @core.Property::string("parent_id", nullable=true),
    @core.Property::string("parent_label", nullable=true),
    @core.Property::int("seq_no", nullable=true),
    @core.Property::string("scope_key", nullable=true),
  ])
  let all_jobs = @core.Entity::merged(
    "MergedCoAllJobs",
    input_entities=["MergedCoSubJob"],
    common_properties=[
      @core.Property::string("status", nullable=true),
      @core.Property::int("ver", nullable=true),
      @core.Property::int(
        "fence_a",
        default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
      ),
      @core.Property::int(
        "fence_b",
        default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
      ),
      @core.Property::string("result_url", nullable=true),
      @core.Property::int("item_count", nullable=true),
      @core.Property::string("parent_label", nullable=true),
      @core.Property::int("seq_no", nullable=true),
      @core.Property::string("scope_key", nullable=true),
    ],
  )
  let grand_all_jobs = @core.Entity::merged(
    "MergedCoGrandAllJobs",
    input_entities=["MergedCoAllJobs"],
    common_properties=[
      @core.Property::int(
        "fence_a",
        default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
      ),
      @core.Property::int(
        "fence_b",
        default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
      ),
      @core.Property::int("item_count", nullable=true),
    ],
  )
  let jk = @core.JoinKeySpec::equi_join([
    @core.KeyEquiJoinPair::new(host_property="id", source_property="job_id"),
  ])

  // 1. Concrete member DataBased Count + MergedEntity EP co_owned_properties -> InvalidExternalProcess
  let mut caught_member_count_merged_ep = false
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new(
        "merged_co_case_a_count",
        entities=[sub_job, all_jobs, item],
        computation_bindings=[
          @core.ComputationBinding::new(
            id=Some("sub_item_count"),
            target=@core.BindingTarget::Property(
              record="MergedCoSubJob",
              property="item_count",
            ),
            spec=@core.ComputationSpec::Count(
              @core.CountSpec::new(record_name="MergedCoItem"),
            ),
            join_key=Some(jk),
          ),
        ],
        external_processes=[
          @core.ExternalProcessSpec::new(
            name="ep_merged_count",
            host_entity="MergedCoAllJobs",
            attempt_fence_property="fence_b",
            outbox_topic="merged.ep",
            co_owned_properties=["item_count"],
          ),
        ],
      ),
    ])
  } catch {
    @core.SchemaError::InvalidExternalProcess(..) =>
      caught_member_count_merged_ep = true
    _ => ()
  }
  assert_true(
    caught_member_count_merged_ep,
    msg="MergedEntity ExternalProcess co_owned_properties must reject concrete member DataBased Count column",
  )

  // 2. Concrete member DataBased Lookup + MergedEntity EP co_owned_properties -> InvalidExternalProcess
  let mut caught_member_lookup_merged_ep = false
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new(
        "merged_co_case_a_lookup",
        entities=[sub_job, all_jobs, parent_info],
        computation_bindings=[
          @core.ComputationBinding::new(
            id=Some("sub_parent_lookup"),
            target=@core.BindingTarget::Property(
              record="MergedCoSubJob",
              property="parent_label",
            ),
            spec=@core.ComputationSpec::Lookup(
              @core.LookupSpec::new(
                pointer_property="parent_id",
                target_entity="MergedCoParent",
                projections=[
                  @core.LookupProjectionField::new(
                    host_property="parent_label",
                    target_property="label",
                  ),
                ],
              ),
            ),
          ),
        ],
        external_processes=[
          @core.ExternalProcessSpec::new(
            name="ep_merged_lookup",
            host_entity="MergedCoAllJobs",
            attempt_fence_property="fence_b",
            outbox_topic="merged.ep",
            co_owned_properties=["parent_label"],
          ),
        ],
      ),
    ])
  } catch {
    @core.SchemaError::InvalidExternalProcess(..) =>
      caught_member_lookup_merged_ep = true
    _ => ()
  }
  assert_true(
    caught_member_lookup_merged_ep,
    msg="MergedEntity ExternalProcess co_owned_properties must reject concrete member DataBased Lookup column",
  )

  // 3. Concrete member EP attempt_fence_property stolen by MergedEntity EP co_owned_properties (both orders)
  for reverse_order in [false, true] {
    let ep_child = @core.ExternalProcessSpec::new(
      name="ep_child_fence",
      host_entity="MergedCoSubJob",
      attempt_fence_property="fence_a",
      outbox_topic="merged.child",
    )
    let ep_merged = @core.ExternalProcessSpec::new(
      name="ep_merged_steal_fence",
      host_entity="MergedCoAllJobs",
      attempt_fence_property="fence_b",
      outbox_topic="merged.parent",
      co_owned_properties=["fence_a"],
    )
    let eps = if reverse_order {
      [ep_merged, ep_child]
    } else {
      [ep_child, ep_merged]
    }
    let mut caught_b = false
    try {
      let _ = @core.Schema::compile([
        @core.SchemaModule::new(
          "merged_co_case_b",
          entities=[sub_job, all_jobs],
          external_processes=eps,
        ),
      ])
    } catch {
      @core.SchemaError::DuplicateDerivedOwner(target~, ..) =>
        caught_b = target == "property:MergedCoSubJob.fence_a"
      _ => ()
    }
    assert_true(
      caught_b,
      msg="MergedEntity ExternalProcess co_owned_properties must reject concrete member exclusive attempt_fence_property regardless of order",
    )
  }

  // 4. MergedEntity EP attempt_fence_property stolen by concrete member EP co_owned_properties (both orders)
  for reverse_order in [false, true] {
    let ep_merged = @core.ExternalProcessSpec::new(
      name="ep_merged_fence",
      host_entity="MergedCoAllJobs",
      attempt_fence_property="fence_a",
      outbox_topic="merged.parent",
    )
    let ep_child = @core.ExternalProcessSpec::new(
      name="ep_child_steal_fence",
      host_entity="MergedCoSubJob",
      attempt_fence_property="fence_b",
      outbox_topic="merged.child",
      co_owned_properties=["fence_a"],
    )
    let eps = if reverse_order {
      [ep_child, ep_merged]
    } else {
      [ep_merged, ep_child]
    }
    let mut caught_c = false
    try {
      let _ = @core.Schema::compile([
        @core.SchemaModule::new(
          "merged_co_case_c",
          entities=[sub_job, all_jobs],
          external_processes=eps,
        ),
      ])
    } catch {
      @core.SchemaError::DuplicateDerivedOwner(target~, ..) =>
        caught_c = target == "property:MergedCoSubJob.fence_a"
      _ => ()
    }
    assert_true(
      caught_c,
      msg="concrete member ExternalProcess co_owned_properties must reject MergedEntity exclusive attempt_fence_property regardless of order",
    )
  }

  // 5. Concrete member ScopedSequence + MergedEntity EP co_owned_properties -> DuplicateDerivedOwner
  let seq_spec = @core.ScopedSequenceSpec::new(name="merged_co_seq", scope=[
    @core.ScopedSequenceScopeItem::ScalarScope(
      name="scope_key",
      scalar_type=@core.ScalarType::String,
      path="scope_key",
    ),
  ])
  let mut caught_d_forward = false
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new(
        "merged_co_case_d_fwd",
        entities=[sub_job, all_jobs],
        computation_bindings=[
          @core.ComputationBinding::new(
            id=Some("sub_seq"),
            target=@core.BindingTarget::Property(
              record="MergedCoSubJob",
              property="seq_no",
            ),
            spec=@core.ComputationSpec::ScopedSequence(seq_spec),
          ),
        ],
        external_processes=[
          @core.ExternalProcessSpec::new(
            name="ep_merged_seq",
            host_entity="MergedCoAllJobs",
            attempt_fence_property="fence_b",
            outbox_topic="merged.seq",
            co_owned_properties=["seq_no"],
          ),
        ],
      ),
    ])
  } catch {
    @core.SchemaError::DuplicateDerivedOwner(target~, ..) =>
      caught_d_forward = target == "property:MergedCoSubJob.seq_no"
    _ => ()
  }
  assert_true(
    caught_d_forward,
    msg="MergedEntity ExternalProcess co_owned_properties must reject concrete member ScopedSequence column",
  )

  // 6. Reverse: MergedEntity ScopedSequence + concrete member EP co_owned_properties -> DuplicateDerivedOwner
  let mut caught_d_reverse = false
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new(
        "merged_co_case_d_rev",
        entities=[sub_job, all_jobs],
        computation_bindings=[
          @core.ComputationBinding::new(
            id=Some("merged_seq"),
            target=@core.BindingTarget::Property(
              record="MergedCoAllJobs",
              property="seq_no",
            ),
            spec=@core.ComputationSpec::ScopedSequence(seq_spec),
          ),
        ],
        external_processes=[
          @core.ExternalProcessSpec::new(
            name="ep_child_seq",
            host_entity="MergedCoSubJob",
            attempt_fence_property="fence_b",
            outbox_topic="merged.seq",
            co_owned_properties=["seq_no"],
          ),
        ],
      ),
    ])
  } catch {
    @core.SchemaError::DuplicateDerivedOwner(target~, ..) =>
      caught_d_reverse = target == "property:MergedCoSubJob.seq_no"
    _ => ()
  }
  assert_true(
    caught_d_reverse,
    msg="concrete member ExternalProcess co_owned_properties must reject MergedEntity ScopedSequence column",
  )

  // 7. Nested 2-level MergedEntity EP stealing grandchild attempt_fence_property & DataBased Count
  let mut caught_nested_fence = false
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new(
        "merged_co_nested_fence",
        entities=[sub_job, all_jobs, grand_all_jobs],
        external_processes=[
          @core.ExternalProcessSpec::new(
            name="ep_grandchild_fence",
            host_entity="MergedCoSubJob",
            attempt_fence_property="fence_a",
            outbox_topic="merged.gc",
          ),
          @core.ExternalProcessSpec::new(
            name="ep_grandparent_steal",
            host_entity="MergedCoGrandAllJobs",
            attempt_fence_property="fence_b",
            outbox_topic="merged.gp",
            co_owned_properties=["fence_a"],
          ),
        ],
      ),
    ])
  } catch {
    @core.SchemaError::DuplicateDerivedOwner(target~, ..) =>
      caught_nested_fence = target == "property:MergedCoSubJob.fence_a"
    _ => ()
  }
  assert_true(
    caught_nested_fence,
    msg="nested MergedEntity ExternalProcess co_owned_properties must reject grandchild exclusive attempt_fence_property",
  )

  // 8. Positive: legitimate cross-MergedEntity RSM + ExternalProcess co-ownership compiles cleanly
  let rsm = @core.RecordStateMachineSpec::new(
    state_property="status",
    version_property=Some("ver"),
    states=[
      @core.StateNodeSpec::new("queued"),
      @core.StateNodeSpec::new("running"),
      @core.StateNodeSpec::new("completed"),
    ],
    initial_state="queued",
    transfers=[
      @core.RecordStateTransferSpec::new(
        current="queued",
        next="running",
        trigger_record="MergedCoStartEvt",
        target_id_path="job_id",
      ),
    ],
  )
  // 8a: concrete member RSM + MergedEntity EP co-ownership
  let schema_member_rsm = @core.Schema::compile([
    @core.SchemaModule::new(
      "merged_co_ok_member_rsm",
      entities=[sub_job, all_jobs, start_evt],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("sub_rsm"),
          target=@core.BindingTarget::Properties(record="MergedCoSubJob", properties=[
            "status", "ver",
          ]),
          spec=@core.ComputationSpec::RecordStateMachine(rsm),
        ),
      ],
      external_processes=[
        @core.ExternalProcessSpec::new(
          name="ep_merged_rsm_ok",
          host_entity="MergedCoAllJobs",
          attempt_fence_property="fence_b",
          outbox_topic="merged.ok",
          state_property=Some("status"),
          trigger_state=Some("running"),
          on_completed=[
            @core.FieldPatchSpec::new(
              property="status",
              expr=@core.FieldPatchExpr::literal(Json::string("completed")),
            ),
            @core.FieldPatchSpec::new(
              property="result_url",
              expr=@core.FieldPatchExpr::OutcomePath("url"),
            ),
          ],
          co_owned_properties=["status", "result_url"],
        ),
      ],
    ),
  ])
  assert_true(
    schema_member_rsm.is_derived_field("MergedCoSubJob", "result_url"),
  )
  assert_true(schema_member_rsm.is_derived_field("MergedCoSubJob", "status"))

  // 8b: MergedEntity RSM + concrete member EP co-ownership
  let schema_merged_rsm = @core.Schema::compile([
    @core.SchemaModule::new(
      "merged_co_ok_merged_rsm",
      entities=[sub_job, all_jobs, start_evt],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("merged_rsm"),
          target=@core.BindingTarget::Properties(record="MergedCoAllJobs", properties=[
            "status", "ver",
          ]),
          spec=@core.ComputationSpec::RecordStateMachine(rsm),
        ),
      ],
      external_processes=[
        @core.ExternalProcessSpec::new(
          name="ep_member_rsm_ok",
          host_entity="MergedCoSubJob",
          attempt_fence_property="fence_b",
          outbox_topic="merged.ok2",
          state_property=Some("status"),
          trigger_state=Some("running"),
          on_completed=[
            @core.FieldPatchSpec::new(
              property="status",
              expr=@core.FieldPatchExpr::literal(Json::string("completed")),
            ),
            @core.FieldPatchSpec::new(
              property="result_url",
              expr=@core.FieldPatchExpr::OutcomePath("url"),
            ),
          ],
          co_owned_properties=["status", "result_url"],
        ),
      ],
    ),
  ])
  assert_true(
    schema_merged_rsm.is_derived_field("MergedCoSubJob", "result_url"),
  )
  assert_true(schema_merged_rsm.is_derived_field("MergedCoSubJob", "status"))
}

///|
test "a process sets the state of a record state machine only to a state the machine declares, whether or not it names it as its state_property" {
  let outcome = fn(state : String, names_it : Bool, completed : Bool) {
    let patch = [
      @core.FieldPatchSpec::new(
        property="status",
        expr=@core.FieldPatchExpr::literal(Json::string(state)),
      ),
    ]
    try {
      let _ = @core.Schema::compile([
        @core.SchemaModule::new(
          "undeclared_state_patch",
          entities=[
            @core.Entity::new("Host", properties=[
              @core.Property::string("status"),
              @core.Property::int("fence"),
            ]),
          ],
          computation_bindings=[
            @core.ComputationBinding::new(
              target=@core.BindingTarget::Property(
                record="Host",
                property="status",
              ),
              spec=@core.ComputationSpec::RecordStateMachine(
                @core.RecordStateMachineSpec::new(
                  state_property="status",
                  states=[
                    @core.StateNodeSpec::new("idle"),
                    @core.StateNodeSpec::new("done"),
                  ],
                  initial_state="idle",
                  transfers=[],
                ),
              ),
            ),
          ],
          external_processes=[
            @core.ExternalProcessSpec::new(
              name="proc",
              host_entity="Host",
              attempt_fence_property="fence",
              outbox_topic="proc",
              state_property=if names_it { Some("status") } else { None },
              on_completed=if completed { patch } else { [] },
              on_failed=if completed { [] } else { patch },
            ),
          ],
        ),
      ])
      "accepted"
    } catch {
      @core.SchemaError::InvalidExternalProcess(process~, detail~) =>
        "\{process}: \{detail}"
      _ => "refused otherwise"
    }
  }
  for names_it in [false, true] {
    for completed in [false, true] {
      let event = if completed { "on_completed" } else { "on_failed" }
      assert_eq(outcome("done", names_it, completed), "accepted")
      assert_eq(
        outcome("crashed_unknown", names_it, completed),
        "proc: \{event} sets state_property 'status' to undeclared state 'crashed_unknown' not in host RecordStateMachine",
      )
    }
  }
}
