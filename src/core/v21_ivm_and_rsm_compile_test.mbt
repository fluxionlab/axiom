///|
/// Axiom v2.1 IVM auto-host and RSM CAS compile-time contracts (`wasm-gc`, `native`, `js`):
/// - `ComputationBinding.auto_create_host` validation across all 9
///   `Keyed GroupBy` operators, concrete non-derived entity hosts, non-empty
///   `KeyEquiJoin`, and unconditional host join-key uniqueness (`id`, `Entity.identity`,
///   `UniqueConstraint`, or unique `BTree` `IndexSpec`).
/// - `CompileOptions.enforce_explicit_rsm_cas_paths`, `CompileOptions::strict()`,
///   and `RecordStateMachineSpec.allow_implicit_cas_paths`.

///|
fn try_compile_ivm_rsm_err(
  modules : Array[@core.SchemaModule],
  options~ : @core.CompileOptions = @core.CompileOptions::default(),
) -> @core.SchemaError? {
  let _ = @core.Schema::compile(modules, options~) catch { e => return Some(e) }
  None
}

///|
fn make_auto_host_source_entity() -> @core.Entity {
  @core.Entity::new("AcSource", properties=[
    @core.Property::string("org"),
    @core.Property::string("bucket"),
    @core.Property::string("host_id"),
    @core.Property::int("amount"),
    @core.Property::int("weight"),
    @core.Property::int("score"),
    @core.Property::int("seq"),
    @core.Property::string("tag"),
    @core.Property::boolean("flag"),
  ])
}

///|
test "v2.1 Keyed GroupBy auto_create_host accepts all 9 operators with unique host keys" {
  let src = make_auto_host_source_entity()

  // Host 1: backed by composite Entity.identity(["org", "bucket"])
  let host_ident = @core.Entity::new(
    "AcHostIdent",
    properties=[
      @core.Property::string("org"),
      @core.Property::string("bucket"),
      @core.Property::int("cnt", nullable=true),
      @core.Property::int("sum_amt", nullable=true),
      @core.Property::int("wsum", nullable=true),
      @core.Property::float("avg_amt", nullable=true),
      @core.Property::boolean("all_flag", nullable=true),
      @core.Property::boolean("any_flag", nullable=true),
      @core.Property::int("min_score", nullable=true),
      @core.Property::int("max_score", nullable=true),
      @core.Property::string("latest_tag", nullable=true),
    ],
    identity=Some(@core.EntityIdentity::new("uk_ident", ["org", "bucket"])),
  )

  // Host 2: backed by primary key ["id"]
  let host_pk = @core.Entity::new("AcHostPk", properties=[
    @core.Property::int("cnt", nullable=true),
  ])

  // Host 3: backed by unconditional UniqueConstraint(["org", "bucket"])
  let host_uq = @core.Entity::new(
    "AcHostUq",
    properties=[
      @core.Property::string("org"),
      @core.Property::string("bucket"),
      @core.Property::int("cnt", nullable=true),
    ],
    constraints=[
      @core.UniqueConstraint::new("uq_org_bucket", ["bucket", "org"]),
    ],
  )

  // Host 4: backed by unconditional unique BTree IndexSpec(["org", "bucket"])
  let host_idx = @core.Entity::new(
    "AcHostIdx",
    properties=[
      @core.Property::string("org"),
      @core.Property::string("bucket"),
      @core.Property::int("cnt", nullable=true),
    ],
    indexes=[
      @core.IndexSpec::new("idx_uq_org_bucket", ["org", "bucket"], unique=true),
    ],
  )

  let jk_comp = @core.JoinKeySpec::equi_join([
    @core.KeyEquiJoinPair::new(host_property="org", source_property="org"),
    @core.KeyEquiJoinPair::new(host_property="bucket", source_property="bucket"),
  ])
  let jk_pk = @core.JoinKeySpec::equi_join([
    @core.KeyEquiJoinPair::new(host_property="id", source_property="host_id"),
  ])

  let default_b = @core.ComputationBinding::new(
    id=Some("default_false_check"),
    target=@core.BindingTarget::Property(record="AcHostPk", property="cnt"),
    spec=@core.ComputationSpec::Count(
      @core.CountSpec::new(record_name="AcSource"),
    ),
    join_key=Some(jk_pk),
  )
  assert_false(default_b.auto_create_host)

  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "ac_valid_mod",
      entities=[src, host_ident, host_pk, host_uq, host_idx],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("ac_cnt"),
          target=@core.BindingTarget::Property(
            record="AcHostIdent",
            property="cnt",
          ),
          spec=@core.ComputationSpec::Count(
            @core.CountSpec::new(record_name="AcSource"),
          ),
          join_key=Some(jk_comp),
          auto_create_host=true,
        ),
        @core.ComputationBinding::new(
          id=Some("ac_sum"),
          target=@core.BindingTarget::Property(
            record="AcHostIdent",
            property="sum_amt",
          ),
          spec=@core.ComputationSpec::Summation(
            @core.SummationSpec::new(
              record_name="AcSource",
              value_field="amount",
            ),
          ),
          join_key=Some(jk_comp),
          auto_create_host=true,
        ),
        @core.ComputationBinding::new(
          id=Some("ac_wsum"),
          target=@core.BindingTarget::Property(
            record="AcHostIdent",
            property="wsum",
          ),
          spec=@core.ComputationSpec::WeightedSummation(
            @core.WeightedSummationSpec::new(
              record_name="AcSource",
              weight_field="weight",
              value_field="amount",
            ),
          ),
          join_key=Some(jk_comp),
          auto_create_host=true,
        ),
        @core.ComputationBinding::new(
          id=Some("ac_avg"),
          target=@core.BindingTarget::Property(
            record="AcHostIdent",
            property="avg_amt",
          ),
          spec=@core.ComputationSpec::Average(
            @core.AverageSpec::new(record_name="AcSource", value_field="amount"),
          ),
          join_key=Some(jk_comp),
          auto_create_host=true,
        ),
        @core.ComputationBinding::new(
          id=Some("ac_every"),
          target=@core.BindingTarget::Property(
            record="AcHostIdent",
            property="all_flag",
          ),
          spec=@core.ComputationSpec::Every(
            @core.EverySpec::new(
              record_name="AcSource",
              match_exp=Some(
                @core.BoolExp::atom(
                  "flag",
                  @core.MatchOp::eq(Json::boolean(true)),
                ),
              ),
            ),
          ),
          join_key=Some(jk_comp),
          auto_create_host=true,
        ),
        @core.ComputationBinding::new(
          id=Some("ac_any"),
          target=@core.BindingTarget::Property(
            record="AcHostIdent",
            property="any_flag",
          ),
          spec=@core.ComputationSpec::Any(
            @core.AnySpec::new(
              record_name="AcSource",
              match_exp=Some(
                @core.BoolExp::atom(
                  "flag",
                  @core.MatchOp::eq(Json::boolean(true)),
                ),
              ),
            ),
          ),
          join_key=Some(jk_comp),
          auto_create_host=true,
        ),
        @core.ComputationBinding::new(
          id=Some("ac_min"),
          target=@core.BindingTarget::Property(
            record="AcHostIdent",
            property="min_score",
          ),
          spec=@core.ComputationSpec::Min(
            @core.MinSpec::new(
              record_name="AcSource",
              value_field="score",
              join_key=Some(jk_comp),
            ),
          ),
          auto_create_host=true,
        ),
        @core.ComputationBinding::new(
          id=Some("ac_max"),
          target=@core.BindingTarget::Property(
            record="AcHostIdent",
            property="max_score",
          ),
          spec=@core.ComputationSpec::Max(
            @core.MaxSpec::new(record_name="AcSource", value_field="score"),
          ),
          join_key=Some(jk_comp),
          auto_create_host=true,
        ),
        @core.ComputationBinding::new(
          id=Some("ac_latest"),
          target=@core.BindingTarget::Property(
            record="AcHostIdent",
            property="latest_tag",
          ),
          spec=@core.ComputationSpec::LatestBy(
            @core.LatestBySpec::new(
              record_name="AcSource",
              order_field="seq",
              value_field="tag",
            ),
          ),
          join_key=Some(jk_comp),
          auto_create_host=true,
        ),
        @core.ComputationBinding::new(
          id=Some("ac_pk_cnt"),
          target=@core.BindingTarget::Property(
            record="AcHostPk",
            property="cnt",
          ),
          spec=@core.ComputationSpec::Count(
            @core.CountSpec::new(record_name="AcSource"),
          ),
          join_key=Some(jk_pk),
          auto_create_host=true,
        ),
        @core.ComputationBinding::new(
          id=Some("ac_uq_cnt"),
          target=@core.BindingTarget::Property(
            record="AcHostUq",
            property="cnt",
          ),
          spec=@core.ComputationSpec::Count(
            @core.CountSpec::new(record_name="AcSource"),
          ),
          join_key=Some(jk_comp),
          auto_create_host=true,
        ),
        @core.ComputationBinding::new(
          id=Some("ac_idx_cnt"),
          target=@core.BindingTarget::Property(
            record="AcHostIdx",
            property="cnt",
          ),
          spec=@core.ComputationSpec::Count(
            @core.CountSpec::new(record_name="AcSource"),
          ),
          join_key=Some(jk_comp),
          auto_create_host=true,
        ),
      ],
    ),
  ])
  let mut ac_count = 0
  for b in schema.resolved_bindings() {
    if b.auto_create_host {
      ac_count = ac_count + 1
    }
  }
  assert_eq(ac_count, 12)
}

///|
test "v2.1 Keyed GroupBy auto_create_host rejects invalid operator, non-KeyEquiJoin, derived host, or non-unique host key" {
  let src = make_auto_host_source_entity()
  let host_plain = @core.Entity::new("AcPlainHost", properties=[
    @core.Property::string("org"),
    @core.Property::string("bucket"),
    @core.Property::int("cnt", nullable=true),
  ])
  let host_partial_uq = @core.Entity::new(
    "AcPartialUqHost",
    properties=[
      @core.Property::string("org"),
      @core.Property::int("cnt", nullable=true),
    ],
    constraints=[
      @core.UniqueConstraint::new(
        "uq_partial",
        ["org"],
        where_clause=Some(
          @core.BoolExp::atom("org", @core.MatchOp::ne(Json::string(""))),
        ),
      ),
    ],
  )
  let host_filtered = @core.Entity::filtered(
    "AcFilteredHost",
    base_entity="AcHostWithId",
    match_exp=@core.BoolExp::atom("org", @core.MatchOp::ne(Json::string(""))),
    properties=[@core.Property::int("cnt", nullable=true)],
  )
  let host_base = @core.Entity::new(
    "AcHostWithId",
    properties=[
      @core.Property::string("org"),
      @core.Property::int("cnt", nullable=true),
    ],
    identity=Some(@core.EntityIdentity::new("uk_org", ["org"])),
  )
  let jk_org = @core.JoinKeySpec::equi_join([
    @core.KeyEquiJoinPair::new(host_property="org", source_property="org"),
  ])

  // 1. Non-unique host key rejected
  let r1 = try_compile_ivm_rsm_err([
    @core.SchemaModule::new("m1", entities=[src, host_plain], computation_bindings=[
      @core.ComputationBinding::new(
        id=Some("bad_non_unique"),
        target=@core.BindingTarget::Property(
          record="AcPlainHost",
          property="cnt",
        ),
        spec=@core.ComputationSpec::Count(
          @core.CountSpec::new(record_name="AcSource"),
        ),
        join_key=Some(jk_org),
        auto_create_host=true,
      ),
    ]),
  ])
  assert_true(r1 is Some(@core.SchemaError::InvalidComputation(..)))

  // 2. Partial UniqueConstraint rejected (ON CONFLICT requires unconditional uniqueness)
  let r2 = try_compile_ivm_rsm_err([
    @core.SchemaModule::new("m2", entities=[src, host_partial_uq], computation_bindings=[
      @core.ComputationBinding::new(
        id=Some("bad_partial_uq"),
        target=@core.BindingTarget::Property(
          record="AcPartialUqHost",
          property="cnt",
        ),
        spec=@core.ComputationSpec::Count(
          @core.CountSpec::new(record_name="AcSource"),
        ),
        join_key=Some(jk_org),
        auto_create_host=true,
      ),
    ]),
  ])
  assert_true(r2 is Some(@core.SchemaError::InvalidComputation(..)))

  // 3. Derived (FilteredEntity) host rejected
  let r3 = try_compile_ivm_rsm_err([
    @core.SchemaModule::new("m3", entities=[src, host_base, host_filtered], computation_bindings=[
      @core.ComputationBinding::new(
        id=Some("bad_filtered_host"),
        target=@core.BindingTarget::Property(
          record="AcFilteredHost",
          property="cnt",
        ),
        spec=@core.ComputationSpec::Count(
          @core.CountSpec::new(record_name="AcSource"),
        ),
        join_key=Some(jk_org),
        auto_create_host=true,
      ),
    ]),
  ])
  assert_true(r3 is Some(@core.SchemaError::InvalidComputation(..)))

  // 4. Missing KeyEquiJoin (RelationPath or None) rejected
  let r4 = try_compile_ivm_rsm_err([
    @core.SchemaModule::new("m4", entities=[src, host_base], computation_bindings=[
      @core.ComputationBinding::new(
        id=Some("bad_no_jk"),
        target=@core.BindingTarget::Property(
          record="AcHostWithId",
          property="cnt",
        ),
        spec=@core.ComputationSpec::Count(
          @core.CountSpec::new(record_name="AcSource"),
        ),
        auto_create_host=true,
      ),
    ]),
  ])
  assert_true(r4 is Some(@core.SchemaError::InvalidComputation(..)))

  // 5. Non-GroupBy operator (Lookup) rejected
  let host_lookup = @core.Entity::new("AcLookupHost", properties=[
    @core.Property::string("ptr", nullable=true),
    @core.Property::string("resolved_tag", nullable=true),
  ])
  let r5 = try_compile_ivm_rsm_err([
    @core.SchemaModule::new("m5", entities=[src, host_lookup], computation_bindings=[
      @core.ComputationBinding::new(
        id=Some("bad_lookup"),
        target=@core.BindingTarget::Property(
          record="AcLookupHost",
          property="resolved_tag",
        ),
        spec=@core.ComputationSpec::Lookup(
          @core.LookupSpec::new(
            pointer_property="ptr",
            target_entity="AcSource",
            projections=[
              @core.LookupProjectionField::new(
                host_property="resolved_tag",
                target_property="tag",
              ),
            ],
          ),
        ),
        join_key=Some(
          @core.JoinKeySpec::equi_join([
            @core.KeyEquiJoinPair::new(
              host_property="id",
              source_property="host_id",
            ),
          ]),
        ),
        auto_create_host=true,
      ),
    ]),
  ])
  assert_true(r5 is Some(@core.SchemaError::InvalidComputation(..)))

  // 6. Duplicate host_property in KeyEquiJoin rejected
  let r6 = try_compile_ivm_rsm_err([
    @core.SchemaModule::new("m6", entities=[src, host_base], computation_bindings=[
      @core.ComputationBinding::new(
        id=Some("bad_dup_hp"),
        target=@core.BindingTarget::Property(
          record="AcHostWithId",
          property="cnt",
        ),
        spec=@core.ComputationSpec::Count(
          @core.CountSpec::new(record_name="AcSource"),
        ),
        join_key=Some(
          @core.JoinKeySpec::equi_join([
            @core.KeyEquiJoinPair::new(
              host_property="org",
              source_property="org",
            ),
            @core.KeyEquiJoinPair::new(
              host_property="org",
              source_property="bucket",
            ),
          ]),
        ),
        auto_create_host=true,
      ),
    ]),
  ])
  assert_true(r6 is Some(@core.SchemaError::InvalidComputation(..)))
}

///|
test "v2.1 RSM compile guard: enforce_explicit_rsm_cas_paths, CompileOptions::strict(), and allow_implicit_cas_paths" {
  assert_false(@core.CompileOptions::default().enforce_explicit_rsm_cas_paths)
  assert_false(
    @core.CompileOptions::legacy_compat().enforce_explicit_rsm_cas_paths,
  )
  assert_true(@core.CompileOptions::strict().enforce_explicit_rsm_cas_paths)

  let job = @core.Entity::new("StrictRsmJob", properties=[
    @core.Property::string("status", nullable=true),
    @core.Property::int("version", nullable=true),
    @core.Property::int("fence", nullable=true),
  ])
  let act = @core.Interaction::public(
    name="step_job",
    action=@core.Action::new(
      "step_job",
      kind=@core.ActionKind::Custom("custom"),
    ),
  )
  let transfer = @core.RecordStateTransferSpec::new(
    current="open",
    next="done",
    trigger_record=@core.interaction_event_entity_name,
    target_id_path="payload.job_id",
  )

  let compile_with = fn(
    rsm : @core.RecordStateMachineSpec,
    opts : @core.CompileOptions,
  ) -> @core.SchemaError? {
    try_compile_ivm_rsm_err(
      [
        @core.SchemaModule::new(
          "rsm_strict_mod",
          entities=[job],
          interactions=[act],
          external_processes=[
            @core.ExternalProcessSpec::new(
              name="strict_rsm_attempt",
              host_entity="StrictRsmJob",
              attempt_fence_property="fence",
              outbox_topic="strict_rsm_attempt",
            ),
          ],
          computation_bindings=[
            @core.ComputationBinding::new(
              id=Some("rsm_b"),
              target=@core.BindingTarget::Properties(
                record="StrictRsmJob",
                properties=ReadOnlyArray::from_array(rsm.all_owned_properties()),
              ),
              spec=@core.ComputationSpec::RecordStateMachine(rsm),
            ),
          ],
        ),
      ],
      options=opts,
    )
  }

  // 1. Missing expected_version_path: allowed by default(), rejected by strict()
  let rsm_missing_ver = @core.RecordStateMachineSpec::new(
    state_property="status",
    version_property=Some("version"),
    states=[@core.StateNodeSpec::new("open"), @core.StateNodeSpec::new("done")],
    initial_state="open",
    transfers=[transfer],
  )
  assert_false(rsm_missing_ver.allow_implicit_cas_paths)
  assert_true(
    compile_with(rsm_missing_ver, @core.CompileOptions::default()) is None,
  )
  assert_true(
    compile_with(rsm_missing_ver, @core.CompileOptions::strict())
    is Some(@core.SchemaError::InvalidComputation(..)),
  )
  assert_true(
    compile_with(
      rsm_missing_ver,
      @core.CompileOptions::new(enforce_explicit_rsm_cas_paths=true),
    )
    is Some(@core.SchemaError::InvalidComputation(..)),
  )

  // 2. Missing expected_fence_path (even when expected_version_path is set): rejected by strict()
  let rsm_missing_fence = @core.RecordStateMachineSpec::new(
    state_property="status",
    version_property=Some("version"),
    expected_version_path=Some("payload.ver"),
    fence_property=Some("fence"),
    states=[@core.StateNodeSpec::new("open"), @core.StateNodeSpec::new("done")],
    initial_state="open",
    transfers=[transfer],
  )
  assert_true(
    compile_with(rsm_missing_fence, @core.CompileOptions::strict())
    is Some(@core.SchemaError::InvalidComputation(..)),
  )

  // 3. Explicit paths provided: passes strict()
  let rsm_explicit = @core.RecordStateMachineSpec::new(
    state_property="status",
    version_property=Some("version"),
    expected_version_path=Some("payload.ver"),
    fence_property=Some("fence"),
    expected_fence_path=Some("payload.fence"),
    states=[@core.StateNodeSpec::new("open"), @core.StateNodeSpec::new("done")],
    initial_state="open",
    transfers=[transfer],
  )
  assert_true(
    compile_with(rsm_explicit, @core.CompileOptions::strict()) is None,
  )

  // 4. Explicit exemption allow_implicit_cas_paths=true: passes strict()
  let rsm_exempt = @core.RecordStateMachineSpec::new(
    state_property="status",
    version_property=Some("version"),
    fence_property=Some("fence"),
    states=[@core.StateNodeSpec::new("open"), @core.StateNodeSpec::new("done")],
    initial_state="open",
    transfers=[transfer],
    allow_implicit_cas_paths=true,
  )
  assert_true(compile_with(rsm_exempt, @core.CompileOptions::strict()) is None)

  // 5. No transfers: passes strict() even without expected_*_path
  let rsm_no_transfers = @core.RecordStateMachineSpec::new(
    state_property="status",
    version_property=Some("version"),
    states=[@core.StateNodeSpec::new("open")],
    initial_state="open",
    transfers=[],
  )
  assert_true(
    compile_with(rsm_no_transfers, @core.CompileOptions::strict()) is None,
  )
}
