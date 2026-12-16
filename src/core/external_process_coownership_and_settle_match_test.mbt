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
      default_value=Some(@core.DefaultValueSpec::Literal(Json::number(0.0))),
    ),
    @core.Property::string("result_url", nullable=true),
    @core.Property::string("review_note", nullable=true),
    @core.Property::int("settled_at", nullable=true),
    @core.Property::boolean(
      "manual_locked",
      default_value=Some(@core.DefaultValueSpec::Literal(Json::boolean(false))),
    ),
    @core.Property::int(
      "applied_rev",
      default_value=Some(@core.DefaultValueSpec::Literal(Json::number(0.0))),
    ),
    @core.Property::int(
      "target_rev",
      default_value=Some(@core.DefaultValueSpec::Literal(Json::number(1.0))),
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
        expr=@core.FieldPatchExpr::Literal(Json::string("completed")),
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
          @core.MatchOp::Eq(Json::boolean(false)),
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
      default_value=Some(@core.DefaultValueSpec::Literal(Json::number(0.0))),
    ),
    @core.Property::int(
      "fence_b",
      default_value=Some(@core.DefaultValueSpec::Literal(Json::number(0.0))),
    ),
    @core.Property::int("item_count", nullable=true),
    @core.Property::string("parent_id", nullable=true),
    @core.Property::string("parent_label", nullable=true),
    @core.Property::int("seq_no", nullable=true),
    @core.Property::string("parent_node", nullable=true),
    @core.Property::int(
      "rev",
      default_value=Some(@core.DefaultValueSpec::Literal(Json::number(0.0))),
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
              @core.MatchOp::Eq(Json::boolean(false)),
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
              root_id=Json::string("root"),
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
