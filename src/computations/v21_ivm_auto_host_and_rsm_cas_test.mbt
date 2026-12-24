///|
/// Axiom v2.1 IVM initial computation, auto-created group host, and RSM CAS guard
/// dual-database (SQLite + real PostgreSQL `127.0.0.1:55439`) regression suite:
/// 1. `DataBased` derived single `Property` and multi-column `Properties`
///    with non-null `default_value` run `compute_full` on newly created hosts, while
///    `EventBased` (`RecordStateMachine`) preserves existing non-null initial state.
/// 2. `Keyed GroupBy` `auto_create_host=true` across all 9 operators
///    (`Count`, `Summation`, `WeightedSummation`, `Average`, `Every`, `Any`, `Min`,
///    `Max`, `LatestBy`), composite `Entity.identity`, PK `["id"]`, `UniqueConstraint`,
///    null join-key skipping, delete non-creation, group migration, same-tx batch
///    creates, earlier-rank RSM initialization, and required non-key column error reporting.
/// 3. Real PostgreSQL dual-connection concurrent inserts targeting the same
///    not-yet-existing group host under `READ COMMITTED`, verifying zero unique/PK
///    conflict errors, exactly 1 converged host row, and exact aggregates.
/// 4. `RecordStateMachine` Fail-Closed rejection on missing, `Null`,
///    or non-integer `expected_version_path` / `expected_fence_path` under both
///    `FailWithConflict` and `IgnoreStale`, plus backward compatibility when unconfigured.

///|
async fn run_v21_def_init_case(
  drv : &@driver.DatabaseDriver,
  label : String,
) -> Unit {
  let item = @core.Entity::new("DefInitItem", properties=[
    @core.Property::string("group_code"),
    @core.Property::int("amount"),
    @core.Property::int("seq"),
    @core.Property::string("tag"),
  ])
  let target_ref = @core.Entity::new("DefInitRef", properties=[
    @core.Property::string("title"),
    @core.Property::int("rank"),
  ])
  let bucket = @core.Entity::new("DefInitBucket", properties=[
    @core.Property::string("code"),
    @core.Property::string("ref_id", nullable=true),
    @core.Property::int(
      "item_count",
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
    @core.Property::int(
      "total_amount",
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(99.0))),
    ),
    @core.Property::float(
      "avg_amount",
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(-1.0))),
    ),
    @core.Property::int(
      "min_amount",
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(999.0))),
    ),
    @core.Property::int(
      "max_amount",
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(-999.0))),
    ),
    @core.Property::string(
      "latest_tag",
      default_value=Some(@core.DefaultValueSpec::literal(Json::string("init"))),
    ),
    @core.Property::string(
      "ref_title",
      default_value=Some(
        @core.DefaultValueSpec::literal(Json::string("placeholder")),
      ),
    ),
    @core.Property::int(
      "ref_rank",
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(-7.0))),
    ),
    @core.Property::string(
      "phase",
      nullable=true,
      default_value=Some(
        @core.DefaultValueSpec::literal(Json::string("sealed")),
      ),
    ),
    @core.Property::int("phase_ver", nullable=true),
  ])
  let bucket_null_phase = @core.Entity::new("DefInitBucketNullPhase", properties=[
    @core.Property::string("code"),
    @core.Property::string("phase", nullable=true),
    @core.Property::int("phase_ver", nullable=true),
  ])
  let jk = @core.JoinKeySpec::equi_join([
    @core.KeyEquiJoinPair::new(
      host_property="code",
      source_property="group_code",
    ),
  ])
  let rsm = @core.RecordStateMachineSpec::new(
    state_property="phase",
    version_property=Some("phase_ver"),
    states=[
      @core.StateNodeSpec::new("draft"),
      @core.StateNodeSpec::new("sealed"),
    ],
    initial_state="draft",
    transfers=[],
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "def_init_mod",
      entities=[item, target_ref, bucket, bucket_null_phase],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("def_init_count"),
          target=@core.BindingTarget::Property(
            record="DefInitBucket",
            property="item_count",
          ),
          spec=@core.ComputationSpec::Count(
            @core.CountSpec::new(record_name="DefInitItem"),
          ),
          join_key=Some(jk),
        ),
        @core.ComputationBinding::new(
          id=Some("def_init_sum"),
          target=@core.BindingTarget::Property(
            record="DefInitBucket",
            property="total_amount",
          ),
          spec=@core.ComputationSpec::Summation(
            @core.SummationSpec::new(
              record_name="DefInitItem",
              value_field="amount",
            ),
          ),
          join_key=Some(jk),
        ),
        @core.ComputationBinding::new(
          id=Some("def_init_avg"),
          target=@core.BindingTarget::Property(
            record="DefInitBucket",
            property="avg_amount",
          ),
          spec=@core.ComputationSpec::Average(
            @core.AverageSpec::new(
              record_name="DefInitItem",
              value_field="amount",
            ),
          ),
          join_key=Some(jk),
        ),
        @core.ComputationBinding::new(
          id=Some("def_init_min"),
          target=@core.BindingTarget::Property(
            record="DefInitBucket",
            property="min_amount",
          ),
          spec=@core.ComputationSpec::Min(
            @core.MinSpec::new(record_name="DefInitItem", value_field="amount"),
          ),
          join_key=Some(jk),
        ),
        @core.ComputationBinding::new(
          id=Some("def_init_max"),
          target=@core.BindingTarget::Property(
            record="DefInitBucket",
            property="max_amount",
          ),
          spec=@core.ComputationSpec::Max(
            @core.MaxSpec::new(record_name="DefInitItem", value_field="amount"),
          ),
          join_key=Some(jk),
        ),
        @core.ComputationBinding::new(
          id=Some("def_init_latest"),
          target=@core.BindingTarget::Property(
            record="DefInitBucket",
            property="latest_tag",
          ),
          spec=@core.ComputationSpec::LatestBy(
            @core.LatestBySpec::new(
              record_name="DefInitItem",
              order_field="seq",
              value_field="tag",
            ),
          ),
          join_key=Some(jk),
        ),
        @core.ComputationBinding::new(
          id=Some("def_init_lookup"),
          target=@core.BindingTarget::Properties(record="DefInitBucket", properties=[
            "ref_title", "ref_rank",
          ]),
          spec=@core.ComputationSpec::Lookup(
            @core.LookupSpec::new(
              pointer_property="ref_id",
              target_entity="DefInitRef",
              projections=[
                @core.LookupProjectionField::new(
                  host_property="ref_title",
                  target_property="title",
                ),
                @core.LookupProjectionField::new(
                  host_property="ref_rank",
                  target_property="rank",
                ),
              ],
            ),
          ),
        ),
        @core.ComputationBinding::new(
          id=Some("def_init_rsm"),
          target=@core.BindingTarget::Properties(record="DefInitBucket", properties=[
            "phase", "phase_ver",
          ]),
          spec=@core.ComputationSpec::RecordStateMachine(rsm),
        ),
        @core.ComputationBinding::new(
          id=Some("def_init_rsm_null"),
          target=@core.BindingTarget::Properties(
            record="DefInitBucketNullPhase",
            properties=["phase", "phase_ver"],
          ),
          spec=@core.ComputationSpec::RecordStateMachine(rsm),
        ),
      ],
    ),
  ])
  let ctrl = @runtime.Controller::new(schema, drv)
  @computations.register_builtin_computations_on_controller(ctrl)
  ctrl.setup()

  let ref1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "DefInitRef",
      Map([
        ("title", @driver.SqlValue::Text("AlphaRef")),
        ("rank", @driver.SqlValue::Int(42L)),
      ]),
    )
  let ref1_id = ref1.id().unwrap()

  // Insert source items BEFORE creating the host bucket.
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "DefInitItem",
      Map([
        ("group_code", @driver.SqlValue::Text("g1")),
        ("amount", @driver.SqlValue::Int(15L)),
        ("seq", @driver.SqlValue::Int(1L)),
        ("tag", @driver.SqlValue::Text("first")),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "DefInitItem",
      Map([
        ("group_code", @driver.SqlValue::Text("g1")),
        ("amount", @driver.SqlValue::Int(25L)),
        ("seq", @driver.SqlValue::Int(2L)),
        ("tag", @driver.SqlValue::Text("second")),
      ]),
    )

  // Create host bucket: all DataBased derived columns have non-null default_values,
  // and EventBased RSM `phase` has non-null default "sealed" (while `phase_ver` is null).
  // Scheduler Phase A MUST run compute_full for all DataBased columns while EventBased
  // RSM preserves non-null `phase` = "sealed" and initializes null `phase_ver` = 0.
  let created = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "DefInitBucket",
      Map([
        ("code", @driver.SqlValue::Text("g1")),
        ("ref_id", @driver.SqlValue::Text(ref1_id)),
      ]),
    )
  let created_id = created.id().unwrap()

  let host_rec = ctrl
    .find_one(
      "DefInitBucket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(created_id)),
    )
    .unwrap()
  assert_eq(
    host_rec.get("item_count"),
    Some(@driver.SqlValue::Int(2L)),
    msg=label + ": item_count must ignore default 0 and compute 2",
  )
  assert_eq(
    host_rec.get("total_amount"),
    Some(@driver.SqlValue::Int(40L)),
    msg=label + ": total_amount must ignore default 99 and compute 40",
  )
  assert_eq(
    host_rec.get("avg_amount"),
    Some(@driver.SqlValue::Float(20.0)),
    msg=label + ": avg_amount must ignore default -1.0 and compute 20.0",
  )
  assert_eq(
    host_rec.get("min_amount"),
    Some(@driver.SqlValue::Int(15L)),
    msg=label + ": min_amount must ignore default 999 and compute 15",
  )
  assert_eq(
    host_rec.get("max_amount"),
    Some(@driver.SqlValue::Int(25L)),
    msg=label + ": max_amount must ignore default -999 and compute 25",
  )
  assert_eq(
    host_rec.get("latest_tag"),
    Some(@driver.SqlValue::Text("second")),
    msg=label + ": latest_tag must ignore default 'init' and compute 'second'",
  )
  assert_eq(
    host_rec.get("ref_title"),
    Some(@driver.SqlValue::Text("AlphaRef")),
    msg=label +
      ": multi-column Lookup ref_title must ignore default and compute 'AlphaRef'",
  )
  assert_eq(
    host_rec.get("ref_rank"),
    Some(@driver.SqlValue::Int(42L)),
    msg=label +
      ": multi-column Lookup ref_rank must ignore default and compute 42",
  )
  // EventBased RSM must preserve non-null default "sealed" on `phase` and initialize null `phase_ver` to 0
  assert_eq(
    host_rec.get("phase"),
    Some(@driver.SqlValue::Text("sealed")),
    msg=label + ": EventBased RSM must preserve non-null default state",
  )
  assert_eq(
    host_rec.get("phase_ver"),
    Some(@driver.SqlValue::Int(0L)),
    msg=label + ": EventBased RSM must initialize null version to 0",
  )

  // Also verify an EventBased host with null phase/phase_ver still initializes to ("draft", 0)
  let b2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "DefInitBucketNullPhase",
      Map([("code", @driver.SqlValue::Text("g_empty"))]),
    )
  let b2_rec = ctrl
    .find_one(
      "DefInitBucketNullPhase",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(b2.id().unwrap())),
    )
    .unwrap()
  assert_eq(b2_rec.get("phase"), Some(@driver.SqlValue::Text("draft")))
  assert_eq(b2_rec.get("phase_ver"), Some(@driver.SqlValue::Int(0L)))
}

///|
async test "v2.1 DataBased derived property with non-null default_value computes full on new host (SQLite & Postgres)" {
  let sqlite = @driver.SqliteDriver::open_memory()
  let sdrv : &@driver.DatabaseDriver = (sqlite : &@driver.DatabaseDriver)
  defer @async.protect_from_cancel(async fn() { sdrv.close() })
  run_v21_def_init_case(sdrv, "sqlite")

  @driver.with_isolated_pg_db("v21_def_init", async fn(pg) {
    run_v21_def_init_case((pg : &@driver.DatabaseDriver), "postgres")
  })
}

///|
async fn run_v21_auto_create_host_matrix(
  drv : &@driver.DatabaseDriver,
  label : String,
) -> Unit {
  let src = @core.Entity::new("AcMatEvent", properties=[
    @core.Property::string("org", nullable=true),
    @core.Property::string("bucket", nullable=true),
    @core.Property::string("pk_group", nullable=true),
    @core.Property::string("req_group", nullable=true),
    @core.Property::int("amount"),
    @core.Property::int("weight"),
    @core.Property::int("score"),
    @core.Property::int("seq"),
    @core.Property::string("tag"),
    @core.Property::boolean("ok"),
  ])

  // Composite Entity.identity host covering all 9 GroupBy operators + earlier-rank RSM + non-zero default
  let comp_host = @core.Entity::new(
    "AcMatSummary",
    properties=[
      @core.Property::string("org"),
      @core.Property::string("bucket"),
      @core.Property::string("lifecycle", nullable=true),
      @core.Property::int("ver", nullable=true),
      @core.Property::int(
        "item_count",
        default_value=Some(@core.DefaultValueSpec::literal(Json::number(77.0))),
      ),
      @core.Property::int("sum_amt", nullable=true),
      @core.Property::int("wsum_amt", nullable=true),
      @core.Property::float("avg_amt", nullable=true),
      @core.Property::boolean("all_ok", nullable=true),
      @core.Property::boolean("any_ok", nullable=true),
      @core.Property::int("min_score", nullable=true),
      @core.Property::int("max_score", nullable=true),
      @core.Property::string("latest_tag", nullable=true),
    ],
    identity=Some(@core.EntityIdentity::new("uk_mat_sum", ["org", "bucket"])),
  )

  // PK ["id"] host covering id fast-path auto_create_host
  let pk_host = @core.Entity::new("AcMatPkBucket", properties=[
    @core.Property::int("item_count", nullable=true),
    @core.Property::int("max_score", nullable=true),
  ])

  // Host with a required NOT NULL column (no default) to verify clear error (no silent swallow)
  let req_host = @core.Entity::new(
    "AcMatStrictHost",
    properties=[
      @core.Property::string("code", nullable=false),
      @core.Property::string("mandatory_label", nullable=false),
      @core.Property::int("item_count", nullable=true),
    ],
    constraints=[@core.UniqueConstraint::new("uq_strict_code", ["code"])],
  )

  let jk_comp = @core.JoinKeySpec::equi_join([
    @core.KeyEquiJoinPair::new(host_property="org", source_property="org"),
    @core.KeyEquiJoinPair::new(host_property="bucket", source_property="bucket"),
  ])
  let jk_pk = @core.JoinKeySpec::equi_join([
    @core.KeyEquiJoinPair::new(host_property="id", source_property="pk_group"),
  ])
  let jk_req = @core.JoinKeySpec::equi_join([
    @core.KeyEquiJoinPair::new(
      host_property="code",
      source_property="req_group",
    ),
  ])

  let rsm = @core.RecordStateMachineSpec::new(
    state_property="lifecycle",
    version_property=Some("ver"),
    states=[@core.StateNodeSpec::new("active")],
    initial_state="active",
    transfers=[],
  )

  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "ac_matrix_mod",
      entities=[src, comp_host, pk_host, req_host],
      computation_bindings=[
        // Mount RSM FIRST (earlier rank) to verify auto-created host still initializes earlier-rank RSM!
        @core.ComputationBinding::new(
          id=Some("ac_mat_rsm"),
          target=@core.BindingTarget::Properties(record="AcMatSummary", properties=[
            "lifecycle", "ver",
          ]),
          spec=@core.ComputationSpec::RecordStateMachine(rsm),
        ),
        @core.ComputationBinding::new(
          id=Some("ac_mat_cnt"),
          target=@core.BindingTarget::Property(
            record="AcMatSummary",
            property="item_count",
          ),
          spec=@core.ComputationSpec::Count(
            @core.CountSpec::new(record_name="AcMatEvent"),
          ),
          join_key=Some(jk_comp),
          auto_create_host=true,
        ),
        @core.ComputationBinding::new(
          id=Some("ac_mat_sum"),
          target=@core.BindingTarget::Property(
            record="AcMatSummary",
            property="sum_amt",
          ),
          spec=@core.ComputationSpec::Summation(
            @core.SummationSpec::new(
              record_name="AcMatEvent",
              value_field="amount",
            ),
          ),
          join_key=Some(jk_comp),
          auto_create_host=true,
        ),
        @core.ComputationBinding::new(
          id=Some("ac_mat_wsum"),
          target=@core.BindingTarget::Property(
            record="AcMatSummary",
            property="wsum_amt",
          ),
          spec=@core.ComputationSpec::WeightedSummation(
            @core.WeightedSummationSpec::new(
              record_name="AcMatEvent",
              weight_field="weight",
              value_field="amount",
            ),
          ),
          join_key=Some(jk_comp),
          auto_create_host=true,
        ),
        @core.ComputationBinding::new(
          id=Some("ac_mat_avg"),
          target=@core.BindingTarget::Property(
            record="AcMatSummary",
            property="avg_amt",
          ),
          spec=@core.ComputationSpec::Average(
            @core.AverageSpec::new(
              record_name="AcMatEvent",
              value_field="amount",
            ),
          ),
          join_key=Some(jk_comp),
          auto_create_host=true,
        ),
        @core.ComputationBinding::new(
          id=Some("ac_mat_every"),
          target=@core.BindingTarget::Property(
            record="AcMatSummary",
            property="all_ok",
          ),
          spec=@core.ComputationSpec::Every(
            @core.EverySpec::new(
              record_name="AcMatEvent",
              match_exp=Some(
                @core.BoolExp::atom(
                  "ok",
                  @core.MatchOp::eq(Json::boolean(true)),
                ),
              ),
            ),
          ),
          join_key=Some(jk_comp),
          auto_create_host=true,
        ),
        @core.ComputationBinding::new(
          id=Some("ac_mat_any"),
          target=@core.BindingTarget::Property(
            record="AcMatSummary",
            property="any_ok",
          ),
          spec=@core.ComputationSpec::Any(
            @core.AnySpec::new(
              record_name="AcMatEvent",
              match_exp=Some(
                @core.BoolExp::atom(
                  "ok",
                  @core.MatchOp::eq(Json::boolean(true)),
                ),
              ),
            ),
          ),
          join_key=Some(jk_comp),
          auto_create_host=true,
        ),
        @core.ComputationBinding::new(
          id=Some("ac_mat_min"),
          target=@core.BindingTarget::Property(
            record="AcMatSummary",
            property="min_score",
          ),
          spec=@core.ComputationSpec::Min(
            @core.MinSpec::new(record_name="AcMatEvent", value_field="score"),
          ),
          join_key=Some(jk_comp),
          auto_create_host=true,
        ),
        @core.ComputationBinding::new(
          id=Some("ac_mat_max"),
          target=@core.BindingTarget::Property(
            record="AcMatSummary",
            property="max_score",
          ),
          spec=@core.ComputationSpec::Max(
            @core.MaxSpec::new(record_name="AcMatEvent", value_field="score"),
          ),
          join_key=Some(jk_comp),
          auto_create_host=true,
        ),
        @core.ComputationBinding::new(
          id=Some("ac_mat_latest"),
          target=@core.BindingTarget::Property(
            record="AcMatSummary",
            property="latest_tag",
          ),
          spec=@core.ComputationSpec::LatestBy(
            @core.LatestBySpec::new(
              record_name="AcMatEvent",
              order_field="seq",
              value_field="tag",
            ),
          ),
          join_key=Some(jk_comp),
          auto_create_host=true,
        ),
        @core.ComputationBinding::new(
          id=Some("ac_mat_pk_cnt"),
          target=@core.BindingTarget::Property(
            record="AcMatPkBucket",
            property="item_count",
          ),
          spec=@core.ComputationSpec::Count(
            @core.CountSpec::new(record_name="AcMatEvent"),
          ),
          join_key=Some(jk_pk),
          auto_create_host=true,
        ),
        @core.ComputationBinding::new(
          id=Some("ac_mat_pk_max"),
          target=@core.BindingTarget::Property(
            record="AcMatPkBucket",
            property="max_score",
          ),
          spec=@core.ComputationSpec::Max(
            @core.MaxSpec::new(record_name="AcMatEvent", value_field="score"),
          ),
          join_key=Some(jk_pk),
          auto_create_host=true,
        ),
        @core.ComputationBinding::new(
          id=Some("ac_mat_req_cnt"),
          target=@core.BindingTarget::Property(
            record="AcMatStrictHost",
            property="item_count",
          ),
          spec=@core.ComputationSpec::Count(
            @core.CountSpec::new(record_name="AcMatEvent"),
          ),
          join_key=Some(jk_req),
          auto_create_host=true,
        ),
      ],
      interactions=[
        @core.Interaction::public(
          name="add_ac_mat_event",
          action=@core.Action::new("add_ac_mat_event"),
        ),
      ],
    ),
  ])
  let ctrl = @runtime.Controller::new(schema, drv)
  @computations.register_builtin_computations_on_controller(ctrl)
  ctrl.register_action("add_ac_mat_event", async fn(wctx, ictx) {
    let _ = wctx.create_fact("AcMatEvent", ictx.payload.copy())
  })
  ctrl.setup()

  // 1. Source with partial NULL join key ("acme", NULL) must NOT create any host row
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "AcMatEvent",
      Map([
        ("org", @driver.SqlValue::Text("acme")),
        ("bucket", @driver.SqlValue::Null),
        ("pk_group", @driver.SqlValue::Null),
        ("req_group", @driver.SqlValue::Null),
        ("amount", @driver.SqlValue::Int(10L)),
        ("weight", @driver.SqlValue::Int(2L)),
        ("score", @driver.SqlValue::Int(5L)),
        ("seq", @driver.SqlValue::Int(1L)),
        ("tag", @driver.SqlValue::Text("null_key")),
        ("ok", @driver.SqlValue::Bool(true)),
      ]),
    )
  assert_eq(
    ctrl.find_records("AcMatSummary").length(),
    0,
    msg=label + ": NULL join key must not create AcMatSummary host",
  )
  assert_eq(
    ctrl.find_records("AcMatPkBucket").length(),
    0,
    msg=label + ": NULL pk_group must not create AcMatPkBucket host",
  )

  // 2. First source with ("acme", "b1") and pk_group="pk-1" auto-creates BOTH hosts
  let e1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "AcMatEvent",
      Map([
        ("org", @driver.SqlValue::Text("acme")),
        ("bucket", @driver.SqlValue::Text("b1")),
        ("pk_group", @driver.SqlValue::Text("pk-1")),
        ("req_group", @driver.SqlValue::Null),
        ("amount", @driver.SqlValue::Int(10L)),
        ("weight", @driver.SqlValue::Int(2L)),
        ("score", @driver.SqlValue::Int(50L)),
        ("seq", @driver.SqlValue::Int(1L)),
        ("tag", @driver.SqlValue::Text("t1")),
        ("ok", @driver.SqlValue::Bool(true)),
      ]),
    )
  let e1_id = e1.id().unwrap()

  let sums1 = ctrl.find_records("AcMatSummary")
  assert_eq(
    sums1.length(),
    1,
    msg=label + ": expected 1 auto-created AcMatSummary",
  )
  let s1 = sums1[0]
  assert_eq(s1.get("org"), Some(@driver.SqlValue::Text("acme")))
  assert_eq(s1.get("bucket"), Some(@driver.SqlValue::Text("b1")))
  assert_eq(
    s1.get("lifecycle"),
    Some(@driver.SqlValue::Text("active")),
    msg=label + ": earlier-rank RSM must initialize on auto-created host",
  )
  assert_eq(s1.get("ver"), Some(@driver.SqlValue::Int(0L)))
  assert_eq(
    s1.get("item_count"),
    Some(@driver.SqlValue::Int(1L)),
    msg=label + ": auto-created host must ignore default 77 and converge to 1",
  )
  assert_eq(s1.get("sum_amt"), Some(@driver.SqlValue::Int(10L)))
  assert_eq(s1.get("wsum_amt"), Some(@driver.SqlValue::Int(20L)))
  assert_eq(s1.get("avg_amt"), Some(@driver.SqlValue::Float(10.0)))
  assert_eq(s1.get("all_ok"), Some(@driver.SqlValue::Bool(true)))
  assert_eq(s1.get("any_ok"), Some(@driver.SqlValue::Bool(true)))
  assert_eq(s1.get("min_score"), Some(@driver.SqlValue::Int(50L)))
  assert_eq(s1.get("max_score"), Some(@driver.SqlValue::Int(50L)))
  assert_eq(s1.get("latest_tag"), Some(@driver.SqlValue::Text("t1")))

  let pk1 = ctrl
    .find_one(
      "AcMatPkBucket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("pk-1")),
    )
    .unwrap()
  assert_eq(pk1.get("item_count"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(pk1.get("max_score"), Some(@driver.SqlValue::Int(50L)))

  // 3. Second source for same group reuses existing host without duplication
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "AcMatEvent",
      Map([
        ("org", @driver.SqlValue::Text("acme")),
        ("bucket", @driver.SqlValue::Text("b1")),
        ("pk_group", @driver.SqlValue::Text("pk-1")),
        ("req_group", @driver.SqlValue::Null),
        ("amount", @driver.SqlValue::Int(30L)),
        ("weight", @driver.SqlValue::Int(3L)),
        ("score", @driver.SqlValue::Int(80L)),
        ("seq", @driver.SqlValue::Int(2L)),
        ("tag", @driver.SqlValue::Text("t2")),
        ("ok", @driver.SqlValue::Bool(false)),
      ]),
    )
  let sums2 = ctrl.find_records("AcMatSummary")
  assert_eq(sums2.length(), 1, msg=label + ": second row must reuse same host")
  let s2 = sums2[0]
  assert_eq(s2.id(), s1.id())
  assert_eq(s2.get("item_count"), Some(@driver.SqlValue::Int(2L)))
  assert_eq(s2.get("sum_amt"), Some(@driver.SqlValue::Int(40L)))
  assert_eq(s2.get("wsum_amt"), Some(@driver.SqlValue::Int(110L)))
  assert_eq(s2.get("avg_amt"), Some(@driver.SqlValue::Float(20.0)))
  assert_eq(s2.get("all_ok"), Some(@driver.SqlValue::Bool(false)))
  assert_eq(s2.get("any_ok"), Some(@driver.SqlValue::Bool(true)))
  assert_eq(s2.get("min_score"), Some(@driver.SqlValue::Int(50L)))
  assert_eq(s2.get("max_score"), Some(@driver.SqlValue::Int(80L)))
  assert_eq(s2.get("latest_tag"), Some(@driver.SqlValue::Text("t2")))

  // 4. Update e1 moving from ("acme", "b1") -> non-existent ("acme", "b2") auto-creates b2!
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "AcMatEvent",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(e1_id)),
      Map([("bucket", @driver.SqlValue::Text("b2"))]),
    )
  let b1_after = ctrl
    .find_one(
      "AcMatSummary",
      @storage.MatchExp::And(
        @storage.MatchExp::Eq("org", @driver.SqlValue::Text("acme")),
        @storage.MatchExp::Eq("bucket", @driver.SqlValue::Text("b1")),
      ),
    )
    .unwrap()
  assert_eq(b1_after.get("item_count"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(b1_after.get("sum_amt"), Some(@driver.SqlValue::Int(30L)))
  assert_eq(b1_after.get("min_score"), Some(@driver.SqlValue::Int(80L)))

  let b2_after = ctrl
    .find_one(
      "AcMatSummary",
      @storage.MatchExp::And(
        @storage.MatchExp::Eq("org", @driver.SqlValue::Text("acme")),
        @storage.MatchExp::Eq("bucket", @driver.SqlValue::Text("b2")),
      ),
    )
    .unwrap()
  assert_eq(b2_after.get("item_count"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(b2_after.get("sum_amt"), Some(@driver.SqlValue::Int(10L)))
  assert_eq(b2_after.get("max_score"), Some(@driver.SqlValue::Int(50L)))
  assert_eq(b2_after.get("latest_tag"), Some(@driver.SqlValue::Text("t1")))

  // 5. Same-transaction batch creates (2 rows for brand new group ("acme", "b3")) -> 1 host, count=2, zero double-count
  let _ = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(name="batch_b3"),
    async fn(bt) {
      let _ = bt.dispatch(
        "add_ac_mat_event",
        @runtime.InteractionContext::new(
          payload=Map([
            ("org", @driver.SqlValue::Text("acme")),
            ("bucket", @driver.SqlValue::Text("b3")),
            ("pk_group", @driver.SqlValue::Null),
            ("req_group", @driver.SqlValue::Null),
            ("amount", @driver.SqlValue::Int(12L)),
            ("weight", @driver.SqlValue::Int(1L)),
            ("score", @driver.SqlValue::Int(30L)),
            ("seq", @driver.SqlValue::Int(1L)),
            ("tag", @driver.SqlValue::Text("b3_a")),
            ("ok", @driver.SqlValue::Bool(true)),
          ]),
        ),
      )
      let _ = bt.dispatch(
        "add_ac_mat_event",
        @runtime.InteractionContext::new(
          payload=Map([
            ("org", @driver.SqlValue::Text("acme")),
            ("bucket", @driver.SqlValue::Text("b3")),
            ("pk_group", @driver.SqlValue::Null),
            ("req_group", @driver.SqlValue::Null),
            ("amount", @driver.SqlValue::Int(18L)),
            ("weight", @driver.SqlValue::Int(2L)),
            ("score", @driver.SqlValue::Int(90L)),
            ("seq", @driver.SqlValue::Int(2L)),
            ("tag", @driver.SqlValue::Text("b3_b")),
            ("ok", @driver.SqlValue::Bool(true)),
          ]),
        ),
      )
      ()
    },
  )
  let b3_rows = ctrl.find_records(
    "AcMatSummary",
    match_exp=@storage.MatchExp::And(
      @storage.MatchExp::Eq("org", @driver.SqlValue::Text("acme")),
      @storage.MatchExp::Eq("bucket", @driver.SqlValue::Text("b3")),
    ),
  )
  assert_eq(b3_rows.length(), 1)
  assert_eq(b3_rows[0].get("item_count"), Some(@driver.SqlValue::Int(2L)))
  assert_eq(b3_rows[0].get("sum_amt"), Some(@driver.SqlValue::Int(30L)))
  assert_eq(b3_rows[0].get("wsum_amt"), Some(@driver.SqlValue::Int(48L)))
  assert_eq(b3_rows[0].get("avg_amt"), Some(@driver.SqlValue::Float(15.0)))
  assert_eq(b3_rows[0].get("min_score"), Some(@driver.SqlValue::Int(30L)))
  assert_eq(b3_rows[0].get("max_score"), Some(@driver.SqlValue::Int(90L)))
  assert_eq(b3_rows[0].get("latest_tag"), Some(@driver.SqlValue::Text("b3_b")))

  // 6. Delete of source row when host was previously deleted must NOT re-create host
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "AcMatSummary",
      @storage.MatchExp::And(
        @storage.MatchExp::Eq("org", @driver.SqlValue::Text("acme")),
        @storage.MatchExp::Eq("bucket", @driver.SqlValue::Text("b2")),
      ),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "AcMatEvent",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(e1_id)),
    )
  let b2_gone = ctrl.find_records(
    "AcMatSummary",
    match_exp=@storage.MatchExp::And(
      @storage.MatchExp::Eq("org", @driver.SqlValue::Text("acme")),
      @storage.MatchExp::Eq("bucket", @driver.SqlValue::Text("b2")),
    ),
  )
  assert_eq(
    b2_gone.length(),
    0,
    msg=label + ": Delete must never auto-create a missing host",
  )

  // 7. Auto-create against host with missing NOT NULL non-key column must fail cleanly (not swallow!)
  let mut strict_failed = false
  try {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "AcMatEvent",
        Map([
          ("org", @driver.SqlValue::Null),
          ("bucket", @driver.SqlValue::Null),
          ("pk_group", @driver.SqlValue::Null),
          ("req_group", @driver.SqlValue::Text("strict-1")),
          ("amount", @driver.SqlValue::Int(1L)),
          ("weight", @driver.SqlValue::Int(1L)),
          ("score", @driver.SqlValue::Int(1L)),
          ("seq", @driver.SqlValue::Int(1L)),
          ("tag", @driver.SqlValue::Text("x")),
          ("ok", @driver.SqlValue::Bool(true)),
        ]),
      )
  } catch {
    @runtime.RuntimeError::Storage(_) => strict_failed = true
    err => raise err
  }
  assert_true(
    strict_failed,
    msg=label +
      ": auto_create_host must raise Storage error when host has missing required NOT NULL column",
  )
}

///|
async test "v2.1 Keyed GroupBy auto_create_host full operator matrix (SQLite & Postgres)" {
  let sqlite = @driver.SqliteDriver::open_memory()
  let sdrv : &@driver.DatabaseDriver = (sqlite : &@driver.DatabaseDriver)
  defer @async.protect_from_cancel(async fn() { sdrv.close() })
  run_v21_auto_create_host_matrix(sdrv, "sqlite")

  @driver.with_isolated_pg_db("v21_auto_host_matrix", async fn(pg) {
    run_v21_auto_create_host_matrix((pg : &@driver.DatabaseDriver), "postgres")
  })
}

///|
/// Real PostgreSQL (`127.0.0.1:55439`) dual-connection concurrent inserts
/// targeting the same not-yet-existing group host under `READ COMMITTED`.
async test "v2.1 PG dual-connection concurrent auto_create_host converges to single host with exact Count/Summation/Average/Max/LatestBy" {
  @driver.with_isolated_pg_db("v21_auto_host_conc", max_connections=8, async fn(
    pg_a,
  ) {
    let pg_b = @driver.PostgresDriver::open(pg_a.url(), max_connections=8)
    let drv_a : &@driver.DatabaseDriver = (pg_a : &@driver.DatabaseDriver)
    let drv_b : &@driver.DatabaseDriver = (pg_b : &@driver.DatabaseDriver)
    defer @async.protect_from_cancel(async fn() { drv_b.close() })

    let src = @core.Entity::new("PgAcSrc", properties=[
      @core.Property::string("org"),
      @core.Property::string("bucket"),
      @core.Property::int("amount"),
      @core.Property::int("score"),
      @core.Property::int("seq"),
      @core.Property::string("tag"),
    ])
    let host = @core.Entity::new(
      "PgAcHost",
      properties=[
        @core.Property::string("org"),
        @core.Property::string("bucket"),
        @core.Property::int("item_count", nullable=true),
        @core.Property::int("total_amount", nullable=true),
        @core.Property::float("avg_amount", nullable=true),
        @core.Property::int("max_score", nullable=true),
        @core.Property::string("latest_tag", nullable=true),
      ],
      identity=Some(@core.EntityIdentity::new("uk_pg_ac", ["org", "bucket"])),
    )
    let jk = @core.JoinKeySpec::equi_join([
      @core.KeyEquiJoinPair::new(host_property="org", source_property="org"),
      @core.KeyEquiJoinPair::new(
        host_property="bucket",
        source_property="bucket",
      ),
    ])
    let act_add = @core.Interaction::public(
      name="add_pg_ac_src",
      action=@core.Action::new(
        "add_pg_ac_src",
        kind=@core.ActionKind::Custom("custom"),
      ),
    )
    let schema = @core.Schema::compile([
      @core.SchemaModule::new(
        "pg_ac_conc_mod",
        entities=[src, host],
        interactions=[act_add],
        computation_bindings=[
          @core.ComputationBinding::new(
            id=Some("pg_ac_cnt"),
            target=@core.BindingTarget::Property(
              record="PgAcHost",
              property="item_count",
            ),
            spec=@core.ComputationSpec::Count(
              @core.CountSpec::new(record_name="PgAcSrc"),
            ),
            join_key=Some(jk),
            auto_create_host=true,
          ),
          @core.ComputationBinding::new(
            id=Some("pg_ac_sum"),
            target=@core.BindingTarget::Property(
              record="PgAcHost",
              property="total_amount",
            ),
            spec=@core.ComputationSpec::Summation(
              @core.SummationSpec::new(
                record_name="PgAcSrc",
                value_field="amount",
              ),
            ),
            join_key=Some(jk),
            auto_create_host=true,
          ),
          @core.ComputationBinding::new(
            id=Some("pg_ac_avg"),
            target=@core.BindingTarget::Property(
              record="PgAcHost",
              property="avg_amount",
            ),
            spec=@core.ComputationSpec::Average(
              @core.AverageSpec::new(
                record_name="PgAcSrc",
                value_field="amount",
              ),
            ),
            join_key=Some(jk),
            auto_create_host=true,
          ),
          @core.ComputationBinding::new(
            id=Some("pg_ac_max"),
            target=@core.BindingTarget::Property(
              record="PgAcHost",
              property="max_score",
            ),
            spec=@core.ComputationSpec::Max(
              @core.MaxSpec::new(record_name="PgAcSrc", value_field="score"),
            ),
            join_key=Some(jk),
            auto_create_host=true,
          ),
          @core.ComputationBinding::new(
            id=Some("pg_ac_latest"),
            target=@core.BindingTarget::Property(
              record="PgAcHost",
              property="latest_tag",
            ),
            spec=@core.ComputationSpec::LatestBy(
              @core.LatestBySpec::new(
                record_name="PgAcSrc",
                order_field="seq",
                value_field="tag",
              ),
            ),
            join_key=Some(jk),
            auto_create_host=true,
          ),
        ],
      ),
    ])

    let bind_ctrl = fn(
      drv : &@driver.DatabaseDriver,
    ) -> @runtime.Controller raise @runtime.RuntimeError {
      let c = @runtime.Controller::new(schema, drv)
      @computations.register_builtin_computations_on_controller(c)
      c.register_action("add_pg_ac_src", async fn(wctx, ictx) {
        let _ = wctx.create_fact(
          "PgAcSrc",
          Map([
            ("org", ictx.payload.get("org").unwrap()),
            ("bucket", ictx.payload.get("bucket").unwrap()),
            ("amount", ictx.payload.get("amount").unwrap()),
            ("score", ictx.payload.get("score").unwrap()),
            ("seq", ictx.payload.get("seq").unwrap()),
            ("tag", ictx.payload.get("tag").unwrap()),
          ]),
        )
        ()
      })
      c
    }

    let ctrl_a = bind_ctrl(drv_a)
    let ctrl_b = bind_ctrl(drv_b)
    ctrl_a.setup()
    ctrl_b.setup()

    // Launch 3 waves targeting 3 brand-new groups; in each wave 6 concurrent tasks
    // alternate across dual PG connection pools (ctrl_a & ctrl_b) simultaneously.
    for wave = 0; wave < 3; wave = wave + 1 {
      let bucket_name = "hot_bucket_" + wave.to_string()
      @async.with_task_group(fn(group) {
        for i = 1; i <= 6; i = i + 1 {
          let idx = i
          let target_ctrl = if idx % 2 == 0 { ctrl_a } else { ctrl_b }
          group.spawn_bg(async fn() {
            let amt = (idx * 10).to_int64()
            let sc = (idx * 100 + wave).to_int64()
            let seq = idx.to_int64()
            let res = target_ctrl.dispatch(
              "add_pg_ac_src",
              @runtime.InteractionContext::new(
                payload=Map([
                  ("org", @driver.SqlValue::Text("org_conc")),
                  ("bucket", @driver.SqlValue::Text(bucket_name)),
                  ("amount", @driver.SqlValue::Int(amt)),
                  ("score", @driver.SqlValue::Int(sc)),
                  ("seq", @driver.SqlValue::Int(seq)),
                  ("tag", @driver.SqlValue::Text("tag_" + idx.to_string())),
                ]),
              ),
            )
            assert_eq(res.isolation, @driver.IsolationLevel::ReadCommitted)
          })
        }
      })

      let hosts = ctrl_a.find_records(
        "PgAcHost",
        match_exp=@storage.MatchExp::And(
          @storage.MatchExp::Eq("org", @driver.SqlValue::Text("org_conc")),
          @storage.MatchExp::Eq("bucket", @driver.SqlValue::Text(bucket_name)),
        ),
      )
      assert_eq(
        hosts.length(),
        1,
        msg="wave " +
          wave.to_string() +
          ": concurrent auto_create_host must converge to exactly 1 host row",
      )
      let h = hosts[0]
      // 10 + 20 + 30 + 40 + 50 + 60 = 210, avg = 35.0, max = 600 + wave, latest = tag_6
      assert_eq(h.get("item_count"), Some(@driver.SqlValue::Int(6L)))
      assert_eq(h.get("total_amount"), Some(@driver.SqlValue::Int(210L)))
      assert_eq(h.get("avg_amount"), Some(@driver.SqlValue::Float(35.0)))
      assert_eq(
        h.get("max_score"),
        Some(@driver.SqlValue::Int((600 + wave).to_int64())),
      )
      assert_eq(h.get("latest_tag"), Some(@driver.SqlValue::Text("tag_6")))
    }
    assert_eq(ctrl_a.find_records("PgAcHost").length(), 3)
    assert_eq(ctrl_a.find_records("PgAcSrc").length(), 18)
  })
}

///|
async fn run_v21_rsm_cas_guard_case(
  drv : &@driver.DatabaseDriver,
  label : String,
) -> Unit {
  let job_fail = @core.Entity::new("CasFailJob", properties=[
    @core.Property::string("status", nullable=true),
    @core.Property::int("version", nullable=true),
    rsm_fence("fence", 7.0),
    @core.Property::int("renew_at", nullable=true),
  ])
  let job_ignore = @core.Entity::new("CasIgnoreJob", properties=[
    @core.Property::string("status", nullable=true),
    @core.Property::int("version", nullable=true),
    rsm_fence("fence", 7.0),
    @core.Property::int("renew_at", nullable=true),
  ])
  let job_implicit = @core.Entity::new("CasImplicitJob", properties=[
    @core.Property::string("status", nullable=true),
    @core.Property::int("version", nullable=true),
    rsm_fence("fence", 7.0),
    @core.Property::int("renew_at", nullable=true),
  ])

  let act_fail = @core.Interaction::public(
    name="step_fail_job",
    action=@core.Action::new(
      "step_fail_job",
      kind=@core.ActionKind::Custom("custom"),
    ),
  )
  let act_ignore = @core.Interaction::public(
    name="step_ignore_job",
    action=@core.Action::new(
      "step_ignore_job",
      kind=@core.ActionKind::Custom("custom"),
    ),
  )
  let act_implicit = @core.Interaction::public(
    name="step_implicit_job",
    action=@core.Action::new(
      "step_implicit_job",
      kind=@core.ActionKind::Custom("custom"),
    ),
  )

  let mk_transfer = fn(action_name : String) -> @core.RecordStateTransferSpec {
    @core.RecordStateTransferSpec::new(
      current="pending",
      next="running",
      trigger_record=@core.interaction_event_entity_name,
      target_id_path="payload.job_id",
      trigger_match=Some(
        @core.BoolExp::atom(
          "interaction_name",
          @core.MatchOp::eq(Json::string(action_name)),
        ),
      ),
    )
  }

  let rsm_fail = @core.RecordStateMachineSpec::new(
    state_property="status",
    version_property=Some("version"),
    expected_version_path=Some("payload.expected_version"),
    fence_property=Some("fence"),
    expected_fence_path=Some("payload.expected_fence"),
    cas_conflict_policy=@core.CasConflictPolicy::FailWithConflict,
    states=[
      @core.StateNodeSpec::new("pending"),
      @core.StateNodeSpec::new("running"),
    ],
    initial_state="pending",
    transfers=[mk_transfer("step_fail_job")],
  )
  let rsm_ignore = @core.RecordStateMachineSpec::new(
    state_property="status",
    version_property=Some("version"),
    expected_version_path=Some("payload.expected_version"),
    fence_property=Some("fence"),
    expected_fence_path=Some("payload.expected_fence"),
    cas_conflict_policy=@core.CasConflictPolicy::IgnoreStale,
    states=[
      @core.StateNodeSpec::new("pending"),
      @core.StateNodeSpec::new("running"),
    ],
    initial_state="pending",
    transfers=[mk_transfer("step_ignore_job")],
  )
  let rsm_implicit = @core.RecordStateMachineSpec::new(
    state_property="status",
    version_property=Some("version"),
    fence_property=Some("fence"),
    cas_conflict_policy=@core.CasConflictPolicy::FailWithConflict,
    states=[
      @core.StateNodeSpec::new("pending"),
      @core.StateNodeSpec::new("running"),
    ],
    initial_state="pending",
    transfers=[mk_transfer("step_implicit_job")],
  )

  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "cas_guard_matrix_mod",
      entities=[job_fail, job_ignore, job_implicit],
      interactions=[act_fail, act_ignore, act_implicit],
      scheduled_triggers=[
        rsm_fence_timer("CasFailJob"),
        rsm_fence_timer("CasIgnoreJob"),
        rsm_fence_timer("CasImplicitJob"),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("cas_fail_rsm"),
          target=@core.BindingTarget::Properties(record="CasFailJob", properties=[
            "status", "version",
          ]),
          spec=@core.ComputationSpec::RecordStateMachine(rsm_fail),
        ),
        @core.ComputationBinding::new(
          id=Some("cas_ignore_rsm"),
          target=@core.BindingTarget::Properties(record="CasIgnoreJob", properties=[
            "status", "version",
          ]),
          spec=@core.ComputationSpec::RecordStateMachine(rsm_ignore),
        ),
        @core.ComputationBinding::new(
          id=Some("cas_implicit_rsm"),
          target=@core.BindingTarget::Properties(record="CasImplicitJob", properties=[
            "status", "version",
          ]),
          spec=@core.ComputationSpec::RecordStateMachine(rsm_implicit),
        ),
      ],
    ),
  ])
  let ctrl = @runtime.Controller::new(schema, drv)
  @computations.register_builtin_computations_on_controller(ctrl)
  ctrl.register_action("step_fail_job", fn(_wctx, _ictx) { () })
  ctrl.register_action("step_ignore_job", fn(_wctx, _ictx) { () })
  ctrl.register_action("step_implicit_job", fn(_wctx, _ictx) { () })
  ctrl.setup()

  let jf_id = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("CasFailJob", Map([]))
    .id()
    .unwrap()
  let ji_id = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("CasIgnoreJob", Map([]))
    .id()
    .unwrap()
  let jimp_id = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("CasImplicitJob", Map([]))
    .id()
    .unwrap()

  // Helper to assert expected ConcurrencyConflictKind on CasFailJob
  let assert_fail_conflict = async fn(
    payload : Map[String, @driver.SqlValue],
    expected_kind : @runtime.ConcurrencyConflictKind,
    case_label : String,
  ) -> Unit {
    let mut matched = false
    try {
      let _ = ctrl.dispatch(
        "step_fail_job",
        @runtime.InteractionContext::new(payload~),
      )
    } catch {
      @runtime.RuntimeError::ConcurrencyConflict(kind~, ..) =>
        if kind == expected_kind {
          matched = true
        } else {
          abort(label + " " + case_label + ": unexpected conflict kind")
        }
      err => raise err
    }
    assert_true(matched, msg=label + " " + case_label + ": expected conflict")
    let still = ctrl
      .find_one(
        "CasFailJob",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(jf_id)),
      )
      .unwrap()
    assert_eq(still.get("status"), Some(@driver.SqlValue::Text("pending")))
    assert_eq(still.get("version"), Some(@driver.SqlValue::Int(0L)))
  }

  // 1. Missing expected_version -> VersionConflict
  assert_fail_conflict(
    Map([
      ("job_id", @driver.SqlValue::Text(jf_id)),
      ("expected_fence", @driver.SqlValue::Int(7L)),
    ]),
    @runtime.ConcurrencyConflictKind::VersionConflict,
    "missing_version",
  )
  // 2. Null expected_version -> VersionConflict
  assert_fail_conflict(
    Map([
      ("job_id", @driver.SqlValue::Text(jf_id)),
      ("expected_version", @driver.SqlValue::Null),
      ("expected_fence", @driver.SqlValue::Int(7L)),
    ]),
    @runtime.ConcurrencyConflictKind::VersionConflict,
    "null_version",
  )
  // 3. Non-integer expected_version (Text "not-int", Float 1.5, Bool true) -> VersionConflict
  assert_fail_conflict(
    Map([
      ("job_id", @driver.SqlValue::Text(jf_id)),
      ("expected_version", @driver.SqlValue::Text("not-int")),
      ("expected_fence", @driver.SqlValue::Int(7L)),
    ]),
    @runtime.ConcurrencyConflictKind::VersionConflict,
    "non_int_text_version",
  )
  assert_fail_conflict(
    Map([
      ("job_id", @driver.SqlValue::Text(jf_id)),
      ("expected_version", @driver.SqlValue::Float(1.5)),
      ("expected_fence", @driver.SqlValue::Int(7L)),
    ]),
    @runtime.ConcurrencyConflictKind::VersionConflict,
    "non_int_float_version",
  )
  assert_fail_conflict(
    Map([
      ("job_id", @driver.SqlValue::Text(jf_id)),
      ("expected_version", @driver.SqlValue::Bool(true)),
      ("expected_fence", @driver.SqlValue::Int(7L)),
    ]),
    @runtime.ConcurrencyConflictKind::VersionConflict,
    "non_int_bool_version",
  )
  // 4. Missing expected_fence -> FenceLost
  assert_fail_conflict(
    Map([
      ("job_id", @driver.SqlValue::Text(jf_id)),
      ("expected_version", @driver.SqlValue::Int(0L)),
    ]),
    @runtime.ConcurrencyConflictKind::FenceLost,
    "missing_fence",
  )
  // 5. Null expected_fence -> FenceLost
  assert_fail_conflict(
    Map([
      ("job_id", @driver.SqlValue::Text(jf_id)),
      ("expected_version", @driver.SqlValue::Int(0L)),
      ("expected_fence", @driver.SqlValue::Null),
    ]),
    @runtime.ConcurrencyConflictKind::FenceLost,
    "null_fence",
  )
  // 6. Non-integer expected_fence -> FenceLost
  assert_fail_conflict(
    Map([
      ("job_id", @driver.SqlValue::Text(jf_id)),
      ("expected_version", @driver.SqlValue::Int(0L)),
      ("expected_fence", @driver.SqlValue::Text("bad-fence")),
    ]),
    @runtime.ConcurrencyConflictKind::FenceLost,
    "non_int_fence",
  )

  // 7. Valid matching expected_version & expected_fence succeeds and advances to running / v1
  let _ = ctrl.dispatch(
    "step_fail_job",
    @runtime.InteractionContext::new(
      payload=Map([
        ("job_id", @driver.SqlValue::Text(jf_id)),
        ("expected_version", @driver.SqlValue::Int(0L)),
        ("expected_fence", @driver.SqlValue::Int(7L)),
      ]),
    ),
  )
  let jf_done = ctrl
    .find_one(
      "CasFailJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(jf_id)),
    )
    .unwrap()
  assert_eq(jf_done.get("status"), Some(@driver.SqlValue::Text("running")))
  assert_eq(jf_done.get("version"), Some(@driver.SqlValue::Int(1L)))

  // 8. IgnoreStale: missing, Null, and non-integer guards safely Skip without raising
  let _ = ctrl.dispatch(
    "step_ignore_job",
    @runtime.InteractionContext::new(
      payload=Map([("job_id", @driver.SqlValue::Text(ji_id))]),
    ),
  )
  let _ = ctrl.dispatch(
    "step_ignore_job",
    @runtime.InteractionContext::new(
      payload=Map([
        ("job_id", @driver.SqlValue::Text(ji_id)),
        ("expected_version", @driver.SqlValue::Null),
        ("expected_fence", @driver.SqlValue::Int(7L)),
      ]),
    ),
  )
  let _ = ctrl.dispatch(
    "step_ignore_job",
    @runtime.InteractionContext::new(
      payload=Map([
        ("job_id", @driver.SqlValue::Text(ji_id)),
        ("expected_version", @driver.SqlValue::Int(0L)),
        ("expected_fence", @driver.SqlValue::Text("bad")),
      ]),
    ),
  )
  let ji_still = ctrl
    .find_one(
      "CasIgnoreJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(ji_id)),
    )
    .unwrap()
  assert_eq(ji_still.get("status"), Some(@driver.SqlValue::Text("pending")))
  assert_eq(ji_still.get("version"), Some(@driver.SqlValue::Int(0L)))

  // 9. Unconfigured expected_*_path (None): preserves backward-compatible implicit transition
  let _ = ctrl.dispatch(
    "step_implicit_job",
    @runtime.InteractionContext::new(
      payload=Map([("job_id", @driver.SqlValue::Text(jimp_id))]),
    ),
  )
  let jimp_done = ctrl
    .find_one(
      "CasImplicitJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(jimp_id)),
    )
    .unwrap()
  assert_eq(jimp_done.get("status"), Some(@driver.SqlValue::Text("running")))
  assert_eq(jimp_done.get("version"), Some(@driver.SqlValue::Int(1L)))
}

///|
async test "v2.1 RSM Fail-Closed CAS guard matrix (SQLite & Postgres)" {
  let sqlite = @driver.SqliteDriver::open_memory()
  let sdrv : &@driver.DatabaseDriver = (sqlite : &@driver.DatabaseDriver)
  defer @async.protect_from_cancel(async fn() { sdrv.close() })
  run_v21_rsm_cas_guard_case(sdrv, "sqlite")

  @driver.with_isolated_pg_db("v21_rsm_cas_guard", async fn(pg) {
    run_v21_rsm_cas_guard_case((pg : &@driver.DatabaseDriver), "postgres")
  })
}
