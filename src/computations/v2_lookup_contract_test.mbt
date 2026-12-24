///|
/// Axiom v2 Lookup contracts:
/// - Factory registration: `"Lookup"` factory registration (binding-aware & legacy),
///   supporting multi-column `ComputationTarget::Properties` and single-column
///   `ComputationTarget::Property` mounts, plus direct `LookupHandle::new`.
/// - Bilateral join-derivative IVM: Bilateral join-derivative IVM `Delta(A join B) = (Delta A join B) (+) (A_after join Delta B)`:
///   - 4D routing precision (unrelated host/target columns pruned with 0 host SQL);
///   - Forward leg atomic multi-column `RecordPatch` with declared `default_value` / `Null`
///     (zero stale fields on pointer switch, missing target, `Null` pointer, or `Null` target column),
///     exact `Decimal(18, 6)` without `Double` truncation, and PG `FOR UPDATE` + `FOR SHARE`;
///   - Reverse leg exact `host(pointer_property)` push (active target update/delete/create,
///     non-PK `target_key` migration `k_old -> k_new`, duplicate key deterministic `id ASC` fallback,
///     strictly 0 host `UPDATE`s & 0 host `FOR UPDATE` locks on unreferenced historical targets,
///     and PG `FOR UPDATE` + post-lock pointer re-read + `FOR SHARE`);
///   - Composite `KeyEquiJoin`, `RelationPath` (inline FK & JoinTable), self-lookup, Relation host,
///     `FilteredEntity` target view, and multi-level DAG cascades (`LatestBy -> Lookup -> Keyed GroupBy / Max`).
/// - Differential oracle: Independent full relational evaluation oracle + fresh-DB reconciliation +
///   `CompSqlSpyDriver` white-box assertions + bad-truth injection self-check on SQLite & Postgres.

///|
fn lk_dec(s : String) -> @core.DecimalValue {
  @core.DecimalValue::from_string(s) catch {
    _ => abort("invalid decimal literal: " + s)
  }
}

///|
fn lk_dec_sql(s : String) -> @driver.SqlValue {
  @driver.SqlValue::Decimal(lk_dec(s))
}

///|
fn lk_dec_to_double(d : @core.DecimalValue) -> Double {
  let parsed = @json.parse(d.to_string()) catch { _ => return 0.0 }
  match parsed {
    Number(n, ..) => n
    _ => 0.0
  }
}

///|
fn lk_compare_text(a : String, b : String) -> Int32 {
  let xs = a.to_array()
  let ys = b.to_array()
  let n = if xs.length() < ys.length() { xs.length() } else { ys.length() }
  for i = 0; i < n; i = i + 1 {
    let cx = xs[i].to_int()
    let cy = ys[i].to_int()
    if cx < cy {
      return -1
    } else if cx > cy {
      return 1
    }
  }
  if xs.length() < ys.length() {
    -1
  } else if xs.length() > ys.length() {
    1
  } else {
    0
  }
}

///|
fn build_v2_lookup_spy_schema() -> @core.Schema raise Error {
  let version = @core.Entity::new("DriveVersion", properties=[
    @core.Property::string("title", nullable=true),
    @core.Property::int("size_bytes", nullable=true),
    @core.Property::decimal("cost_usd", precision=18, scale=6, nullable=true),
    @core.Property::boolean("encrypted", nullable=true),
    @core.Property::string("internal_memo", nullable=true),
  ])
  let tag_ref = @core.Entity::new("TagDef", properties=[
    @core.Property::string("label", nullable=true),
    @core.Property::string("notes", nullable=true),
  ])
  let node = @core.Entity::new("DriveNode", properties=[
    @core.Property::string("current_version_id", nullable=true),
    @core.Property::string("tag_id", nullable=true),
    @core.Property::int("display_order", nullable=true),
    // Multi-column Properties Lookup target
    @core.Property::string("resolved_title", nullable=true),
    @core.Property::int("resolved_size", nullable=true),
    @core.Property::decimal(
      "resolved_cost",
      precision=18,
      scale=6,
      nullable=true,
    ),
    @core.Property::boolean("resolved_encrypted", nullable=true),
    // Single-column Property Lookup target
    @core.Property::string("resolved_tag_label", nullable=true),
  ])
  let base_mod = @core.SchemaModule::new("lk_spy_base", entities=[
    version, tag_ref, node,
  ])
  let rules_mod = @core.SchemaModule::new("lk_spy_rules", computation_bindings=[
    @core.ComputationBinding::new(
      id=Some("drive_node_version_lookup"),
      target=@core.BindingTarget::Properties(record="DriveNode", properties=[
        "resolved_title", "resolved_size", "resolved_cost", "resolved_encrypted",
      ]),
      spec=@core.ComputationSpec::Lookup(
        @core.LookupSpec::new(
          pointer_property="current_version_id",
          target_entity="DriveVersion",
          projections=[
            @core.LookupProjectionField::new(
              host_property="resolved_title",
              target_property="title",
              default_value=Some(Json::string("UNTITLED")),
            ),
            @core.LookupProjectionField::new(
              host_property="resolved_size",
              target_property="size_bytes",
            ),
            @core.LookupProjectionField::new(
              host_property="resolved_cost",
              target_property="cost_usd",
              default_value=Some(Json::string("0.000000")),
            ),
            @core.LookupProjectionField::new(
              host_property="resolved_encrypted",
              target_property="encrypted",
              default_value=Some(Json::boolean(false)),
            ),
          ],
        ),
      ),
    ),
    @core.ComputationBinding::new(
      id=Some("drive_node_tag_lookup"),
      target=@core.BindingTarget::Property(
        record="DriveNode",
        property="resolved_tag_label",
      ),
      spec=@core.ComputationSpec::Lookup(
        @core.LookupSpec::new(
          pointer_property="tag_id",
          target_entity="TagDef",
          projections=[
            @core.LookupProjectionField::new(
              host_property="resolved_tag_label",
              target_property="label",
              default_value=Some(Json::string("NO_TAG")),
            ),
          ],
        ),
      ),
    ),
  ])
  @core.Schema::compile([base_mod, rules_mod])
}

///|
/// Schema where EVERY projected column on the host declares a non-null column default,
/// exercising the Phase B Create fallback when Phase A sees all columns populated.
fn build_v2_lookup_non_null_col_defaults_schema() -> @core.Schema raise Error {
  let profile = @core.Entity::new("Profile", properties=[
    @core.Property::string("display_name", nullable=true),
    @core.Property::int("tier", nullable=true),
  ])
  let account = @core.Entity::new("Account", properties=[
    @core.Property::string("profile_id", nullable=true),
    @core.Property::string(
      "cached_name",
      nullable=false,
      default_value=Some(@core.DefaultValueSpec::literal(Json::string("INIT"))),
    ),
    @core.Property::int(
      "cached_tier",
      nullable=false,
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
  ])
  let m = @core.SchemaModule::new(
    "lk_non_null_defaults",
    entities=[profile, account],
    computation_bindings=[
      @core.ComputationBinding::new(
        id=Some("account_profile_lookup"),
        target=@core.BindingTarget::Properties(record="Account", properties=[
          "cached_name", "cached_tier",
        ]),
        spec=@core.ComputationSpec::Lookup(
          @core.LookupSpec::new(
            pointer_property="profile_id",
            target_entity="Profile",
            projections=[
              @core.LookupProjectionField::new(
                host_property="cached_name",
                target_property="display_name",
                default_value=Some(Json::string("ANON")),
              ),
              @core.LookupProjectionField::new(
                host_property="cached_tier",
                target_property="tier",
                default_value=Some(Json::number(-1.0)),
              ),
            ],
          ),
        ),
      ),
    ],
  )
  @core.Schema::compile([m])
}

///|
test "v2 Lookup: factory registration (binding-aware & legacy), Properties & Property mounts, and LookupHandle::new" {
  let schema = build_v2_lookup_spy_schema()
  let binding_multi = schema.resolved_bindings()[0]
  let binding_single = schema.resolved_bindings()[1]

  // 1. Direct build_computation_handle_from_binding & build_computation_handle
  let h_multi = @computations.build_computation_handle_from_binding(
    binding_multi.id,
    @runtime.ComputationTarget::Properties(record="DriveNode", properties=[
      "resolved_title", "resolved_size", "resolved_cost", "resolved_encrypted",
    ]),
    binding_multi,
    schema=Some(schema),
  )
  assert_eq(h_multi.id(), "drive_node_version_lookup")
  assert_eq(h_multi.kind(), @runtime.ComputationKind::DataBased)
  assert_true(
    h_multi
    .watched_fields_for_source("DriveNode")
    .contains("current_version_id"),
  )
  assert_true(
    !h_multi.watched_fields_for_source("DriveNode").contains("display_order"),
  )
  let tgt_watch = h_multi.watched_fields_for_source("DriveVersion")
  assert_true(tgt_watch.contains("id"))
  assert_true(tgt_watch.contains("title"))
  assert_true(tgt_watch.contains("size_bytes"))
  assert_true(tgt_watch.contains("cost_usd"))
  assert_true(tgt_watch.contains("encrypted"))
  assert_true(!tgt_watch.contains("internal_memo"))

  let h_single = @computations.build_computation_handle(
    binding_single.id,
    @runtime.ComputationTarget::Property(
      entity="DriveNode",
      property="resolved_tag_label",
    ),
    binding_single.spec,
    schema=Some(schema),
  )
  assert_eq(h_single.id(), "drive_node_tag_lookup")

  // 2. Direct LookupHandle::new (with schema=Some and schema=None)
  match binding_multi.spec {
    @core.ComputationSpec::Lookup(lk) => {
      let direct_with_schema = @computations.LookupHandle::new(
        "direct_lk_1",
        @runtime.ComputationTarget::Properties(record="DriveNode", properties=[
          "resolved_title", "resolved_size", "resolved_cost", "resolved_encrypted",
        ]),
        lk,
        schema=Some(schema),
      )
      assert_eq(direct_with_schema.handle_id, "direct_lk_1")
      let direct_no_schema = @computations.LookupHandle::new(
        "direct_lk_2",
        @runtime.ComputationTarget::Properties(record="DriveNode", properties=[
          "resolved_title", "resolved_size", "resolved_cost", "resolved_encrypted",
        ]),
        lk,
      )
      assert_eq(direct_no_schema.handle_id, "direct_lk_2")
    }
    _ => fail("expected Lookup spec")
  }

  // 3. builtin_computation_registry resolves both multi-column and single-column Lookup bindings
  let reg = @computations.builtin_computation_registry(schema)
  let resolved = reg.resolve_schema_handles(schema)
  assert_eq(resolved.length(), 2)
}

///|
async fn run_v2_lookup_spy_suite(
  raw_driver : &@driver.DatabaseDriver,
  is_pg : Bool,
) -> Unit raise Error {
  let spy = CompSqlSpyDriver::new(raw_driver)
  let drv : &@driver.DatabaseDriver = (spy : &@driver.DatabaseDriver)
  let schema = build_v2_lookup_spy_schema()
  let tracer = @computations.ExecutionTraceBook::new()
  let ctrl = @runtime.Controller::new(schema, drv)
  @computations.register_builtin_computations_on_controller(
    ctrl,
    tracer=Some(tracer),
  )
  ctrl.setup()

  let ver_trace = tracer.get_or_create("drive_node_version_lookup")
  let tag_trace = tracer.get_or_create("drive_node_tag_lookup")

  // Create versions & tags
  let v1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "DriveVersion",
      Map([
        ("title", @driver.SqlValue::Text("Report v1")),
        ("size_bytes", @driver.SqlValue::Int(1024L)),
        ("cost_usd", lk_dec_sql("123456789012.345678")),
        ("encrypted", @driver.SqlValue::Bool(true)),
        ("internal_memo", @driver.SqlValue::Text("memo-1")),
      ]),
    )
  let v1_id = v1.id().unwrap()
  // v2 deliberately has NULL title & NULL cost_usd to verify zero stale V1 bleed!
  let v2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "DriveVersion",
      Map([
        ("title", @driver.SqlValue::Null),
        ("size_bytes", @driver.SqlValue::Int(2048L)),
        ("cost_usd", @driver.SqlValue::Null),
        ("encrypted", @driver.SqlValue::Bool(false)),
        ("internal_memo", @driver.SqlValue::Text("memo-2")),
      ]),
    )
  let v2_id = v2.id().unwrap()
  let v3 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "DriveVersion",
      Map([
        ("title", @driver.SqlValue::Text("Spec v3")),
        ("size_bytes", @driver.SqlValue::Int(4096L)),
        ("cost_usd", lk_dec_sql("99.125000")),
        ("encrypted", @driver.SqlValue::Null),
        ("internal_memo", @driver.SqlValue::Text("memo-3")),
      ]),
    )
  let v3_id = v3.id().unwrap()

  let t1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "TagDef",
      Map([
        ("label", @driver.SqlValue::Text("URGENT")),
        ("notes", @driver.SqlValue::Text("n1")),
      ]),
    )
  let t1_id = t1.id().unwrap()
  let t2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "TagDef",
      Map([
        ("label", @driver.SqlValue::Text("ARCHIVE")),
        ("notes", @driver.SqlValue::Text("n2")),
      ]),
    )
  let t2_id = t2.id().unwrap()

  // 1. Phase A Create: pointing to existing v1 + t1 -> exact high-precision Decimal & all cols projected
  spy.reset()
  ver_trace.reset()
  tag_trace.reset()
  let n1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "DriveNode",
      Map([
        ("current_version_id", @driver.SqlValue::Text(v1_id)),
        ("tag_id", @driver.SqlValue::Text(t1_id)),
        ("display_order", @driver.SqlValue::Int(1L)),
      ]),
    )
  let n1_id = n1.id().unwrap()
  if is_pg {
    assert_true(spy.count_for_update_on("DriveNode") >= 1)
    assert_true(spy.count_for_share_on("DriveVersion") >= 1)
    assert_true(spy.count_for_share_on("TagDef") >= 1)
  }
  let n1_row = ctrl
    .find_one(
      "DriveNode",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(n1_id)),
    )
    .unwrap()
  assert_eq(
    n1_row.get("resolved_title"),
    Some(@driver.SqlValue::Text("Report v1")),
  )
  assert_eq(n1_row.get("resolved_size"), Some(@driver.SqlValue::Int(1024L)))
  assert_eq(
    n1_row.get("resolved_cost"),
    Some(lk_dec_sql("123456789012.345678")),
  )
  assert_eq(
    n1_row.get("resolved_encrypted"),
    Some(@driver.SqlValue::Bool(true)),
  )
  assert_eq(
    n1_row.get("resolved_tag_label"),
    Some(@driver.SqlValue::Text("URGENT")),
  )

  // 2. Phase A Create: NULL pointer -> default_value / Null, 0 DriveVersion SELECTs
  spy.reset()
  let n_null = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "DriveNode",
      Map([
        ("current_version_id", @driver.SqlValue::Null),
        ("tag_id", @driver.SqlValue::Null),
        ("display_order", @driver.SqlValue::Int(2L)),
      ]),
    )
  let n_null_id = n_null.id().unwrap()
  assert_eq(spy.count_selects_on("DriveVersion"), 0)
  assert_eq(spy.count_selects_on("TagDef"), 0)
  let n_null_row = ctrl
    .find_one(
      "DriveNode",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(n_null_id)),
    )
    .unwrap()
  assert_eq(
    n_null_row.get("resolved_title"),
    Some(@driver.SqlValue::Text("UNTITLED")),
  )
  assert_eq(n_null_row.get("resolved_size"), Some(@driver.SqlValue::Null))
  assert_eq(n_null_row.get("resolved_cost"), Some(lk_dec_sql("0.000000")))
  assert_eq(
    n_null_row.get("resolved_encrypted"),
    Some(@driver.SqlValue::Bool(false)),
  )
  assert_eq(
    n_null_row.get("resolved_tag_label"),
    Some(@driver.SqlValue::Text("NO_TAG")),
  )

  // 3. Phase A Create: dangling pointer to not-yet-created target -> defaults, then late target Create populates!
  let n_late = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "DriveNode",
      Map([
        ("current_version_id", @driver.SqlValue::Text("ver_late_1")),
        ("tag_id", @driver.SqlValue::Text("tag_missing")),
      ]),
    )
  let n_late_id = n_late.id().unwrap()
  let n_late_before = ctrl
    .find_one(
      "DriveNode",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(n_late_id)),
    )
    .unwrap()
  assert_eq(
    n_late_before.get("resolved_title"),
    Some(@driver.SqlValue::Text("UNTITLED")),
  )
  assert_eq(n_late_before.get("resolved_size"), Some(@driver.SqlValue::Null))
  assert_eq(
    n_late_before.get("resolved_tag_label"),
    Some(@driver.SqlValue::Text("NO_TAG")),
  )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "DriveVersion",
      Map([
        ("id", @driver.SqlValue::Text("ver_late_1")),
        ("title", @driver.SqlValue::Text("Late Arrival")),
        ("size_bytes", @driver.SqlValue::Int(777L)),
        ("cost_usd", lk_dec_sql("12.500000")),
        ("encrypted", @driver.SqlValue::Bool(true)),
      ]),
    )
  let n_late_after = ctrl
    .find_one(
      "DriveNode",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(n_late_id)),
    )
    .unwrap()
  assert_eq(
    n_late_after.get("resolved_title"),
    Some(@driver.SqlValue::Text("Late Arrival")),
  )
  assert_eq(
    n_late_after.get("resolved_size"),
    Some(@driver.SqlValue::Int(777L)),
  )
  assert_eq(n_late_after.get("resolved_cost"), Some(lk_dec_sql("12.500000")))
  assert_eq(
    n_late_after.get("resolved_encrypted"),
    Some(@driver.SqlValue::Bool(true)),
  )

  // 4. Forward leg pointer switch v1 -> v2 (v2 has NULL title & NULL cost_usd):
  //    MUST overwrite stale V1 title/cost with declared defaults in a SINGLE atomic UPDATE,
  //    and acquire FOR UPDATE (DriveNode) -> FOR SHARE (DriveVersion) -> UPDATE (DriveNode) on PostgreSQL!
  spy.reset()
  ver_trace.reset()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "DriveNode",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(n1_id)),
      Map([("current_version_id", @driver.SqlValue::Text(v2_id))]),
    )
  // Exactly 2 UPDATEs on DriveNode: 1 user pointer update + 1 atomic multi-column RecordPatch
  assert_eq(spy.count_updates_on("DriveNode"), 2)
  assert_eq(ver_trace.incremental_count(), 1)
  if is_pg {
    assert_true(spy.count_for_update_on("DriveNode") >= 1)
    assert_true(spy.count_for_share_on("DriveVersion") >= 1)
    let mut first_for_upd = -1
    let mut first_for_share = -1
    let mut last_host_upd = -1
    for i = 0; i < spy.entries.length(); i = i + 1 {
      let sql = spy.entries[i].sql
      let up = spy_ascii_upper(sql.trim().to_owned())
      if up.has_prefix("SELECT ") &&
        spy_sql_targets_quoted_table(sql, "DriveNode") &&
        up.contains("FOR UPDATE") &&
        first_for_upd < 0 {
        first_for_upd = i
      }
      if up.has_prefix("SELECT ") &&
        spy_sql_targets_quoted_table(sql, "DriveVersion") &&
        up.contains("FOR SHARE") &&
        first_for_share < 0 {
        first_for_share = i
      }
      if sql.trim().to_owned().has_prefix("UPDATE \"DriveNode\"") {
        last_host_upd = i
      }
    }
    assert_true(first_for_upd >= 0)
    assert_true(first_for_share > first_for_upd)
    assert_true(last_host_upd > first_for_share)
  }
  let n1_v2 = ctrl
    .find_one(
      "DriveNode",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(n1_id)),
    )
    .unwrap()
  assert_eq(
    n1_v2.get("resolved_title"),
    Some(@driver.SqlValue::Text("UNTITLED")),
  )
  assert_eq(n1_v2.get("resolved_size"), Some(@driver.SqlValue::Int(2048L)))
  assert_eq(n1_v2.get("resolved_cost"), Some(lk_dec_sql("0.000000")))
  assert_eq(
    n1_v2.get("resolved_encrypted"),
    Some(@driver.SqlValue::Bool(false)),
  )

  // 5. Reverse leg: update HISTORICAL UNREFERENCED v1 (nobody points to v1 now!)
  //    White-box assertion: STRICTLY 0 DriveNode UPDATEs and 0 DriveNode FOR UPDATE locks!
  spy.reset()
  ver_trace.reset()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "DriveVersion",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(v1_id)),
      Map([
        ("title", @driver.SqlValue::Text("Historical Mutated v1")),
        ("size_bytes", @driver.SqlValue::Int(9999L)),
      ]),
    )
  assert_eq(spy.count_updates_on("DriveNode"), 0)
  assert_eq(spy.count_for_update_on("DriveNode"), 0)
  assert_eq(ver_trace.incremental_count(), 0)

  // 6. Reverse leg: delete HISTORICAL UNREFERENCED v1 -> STRICTLY 0 DriveNode UPDATEs & 0 FOR UPDATE locks!
  spy.reset()
  ver_trace.reset()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "DriveVersion",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(v1_id)),
    )
  assert_eq(spy.count_updates_on("DriveNode"), 0)
  assert_eq(spy.count_for_update_on("DriveNode"), 0)
  assert_eq(ver_trace.incremental_count(), 0)

  // 7. 4D routing pruning: update UNRELATED target column `internal_memo` on ACTIVE v2!
  //    MUST prune before resolve_target_ids: 0 DriveNode SELECTs, 0 FOR UPDATEs, 0 UPDATEs!
  spy.reset()
  ver_trace.reset()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "DriveVersion",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(v2_id)),
      Map([("internal_memo", @driver.SqlValue::Text("memo-2-edited"))]),
    )
  assert_eq(spy.count_selects_on("DriveNode"), 0)
  assert_eq(spy.count_for_update_on("DriveNode"), 0)
  assert_eq(spy.count_updates_on("DriveNode"), 0)
  assert_eq(ver_trace.incremental_count(), 0)

  // 8. 4D routing pruning: update UNRELATED host column `display_order` on n1!
  //    MUST prune: 0 DriveVersion SELECTs, 0 TagDef SELECTs, only the 1 user DriveNode UPDATE!
  spy.reset()
  ver_trace.reset()
  tag_trace.reset()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "DriveNode",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(n1_id)),
      Map([("display_order", @driver.SqlValue::Int(99L))]),
    )
  assert_eq(spy.count_selects_on("DriveVersion"), 0)
  assert_eq(spy.count_selects_on("TagDef"), 0)
  assert_eq(spy.count_updates_on("DriveNode"), 1)
  assert_eq(ver_trace.incremental_count(), 0)
  assert_eq(tag_trace.incremental_count(), 0)

  // 9. Reverse leg: active target v2 shared by 2 hosts (n1 & n2), while n3 points to v3
  let n2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "DriveNode",
      Map([
        ("current_version_id", @driver.SqlValue::Text(v2_id)),
        ("tag_id", @driver.SqlValue::Text(t2_id)),
      ]),
    )
  let n2_id = n2.id().unwrap()
  let n3 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "DriveNode",
      Map([
        ("current_version_id", @driver.SqlValue::Text(v3_id)),
        ("tag_id", @driver.SqlValue::Text(t2_id)),
      ]),
    )
  let n3_id = n3.id().unwrap()

  spy.reset()
  ver_trace.reset()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "DriveVersion",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(v2_id)),
      Map([
        ("title", @driver.SqlValue::Text("Published v2")),
        ("size_bytes", @driver.SqlValue::Int(3072L)),
        ("cost_usd", lk_dec_sql("500.000001")),
        ("encrypted", @driver.SqlValue::Bool(true)),
      ]),
    )
  // Only n1 and n2 updated (exact 2 atomic UPDATEs); n3 untouched!
  assert_eq(spy.count_updates_on("DriveNode"), 2)
  assert_eq(ver_trace.incremental_count(), 2)
  if is_pg {
    assert_true(spy.count_for_update_on("DriveNode") >= 2)
    assert_true(spy.count_for_share_on("DriveVersion") >= 2)
    // Verify reverse-leg lock order: FOR UPDATE(host) -> FOR SHARE(target) -> UPDATE(host)
    let mut rev_for_upd = -1
    let mut rev_for_share = -1
    let mut rev_first_host_upd = -1
    for i = 0; i < spy.entries.length(); i = i + 1 {
      let sql = spy.entries[i].sql
      let up = spy_ascii_upper(sql.trim().to_owned())
      if up.has_prefix("SELECT ") &&
        spy_sql_targets_quoted_table(sql, "DriveNode") &&
        up.contains("FOR UPDATE") &&
        rev_for_upd < 0 {
        rev_for_upd = i
      }
      if up.has_prefix("SELECT ") &&
        spy_sql_targets_quoted_table(sql, "DriveVersion") &&
        up.contains("FOR SHARE") &&
        rev_for_share < 0 {
        rev_for_share = i
      }
      if sql.trim().to_owned().has_prefix("UPDATE \"DriveNode\"") &&
        rev_first_host_upd < 0 {
        rev_first_host_upd = i
      }
    }
    assert_true(rev_for_upd >= 0)
    assert_true(rev_for_share > rev_for_upd)
    assert_true(rev_first_host_upd > rev_for_share)
  }
  for nid in [n1_id, n2_id] {
    let row = ctrl
      .find_one(
        "DriveNode",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(nid)),
      )
      .unwrap()
    assert_eq(
      row.get("resolved_title"),
      Some(@driver.SqlValue::Text("Published v2")),
    )
    assert_eq(row.get("resolved_size"), Some(@driver.SqlValue::Int(3072L)))
    assert_eq(row.get("resolved_cost"), Some(lk_dec_sql("500.000001")))
    assert_eq(row.get("resolved_encrypted"), Some(@driver.SqlValue::Bool(true)))
  }
  let n3_row = ctrl
    .find_one(
      "DriveNode",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(n3_id)),
    )
    .unwrap()
  assert_eq(
    n3_row.get("resolved_title"),
    Some(@driver.SqlValue::Text("Spec v3")),
  )
  assert_eq(n3_row.get("resolved_size"), Some(@driver.SqlValue::Int(4096L)))
  assert_eq(n3_row.get("resolved_cost"), Some(lk_dec_sql("99.125000")))
  assert_eq(
    n3_row.get("resolved_encrypted"),
    Some(@driver.SqlValue::Bool(false)),
  )

  // 10. Reverse leg: set active target v2's `size_bytes` and `title` to NULL -> host resets cleanly
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "DriveVersion",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(v2_id)),
      Map([
        ("title", @driver.SqlValue::Null),
        ("size_bytes", @driver.SqlValue::Null),
      ]),
    )
  let n1_partial_null = ctrl
    .find_one(
      "DriveNode",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(n1_id)),
    )
    .unwrap()
  assert_eq(
    n1_partial_null.get("resolved_title"),
    Some(@driver.SqlValue::Text("UNTITLED")),
  )
  assert_eq(n1_partial_null.get("resolved_size"), Some(@driver.SqlValue::Null))
  assert_eq(
    n1_partial_null.get("resolved_cost"),
    Some(lk_dec_sql("500.000001")),
  )

  // 11. Reverse leg: delete active target v2 -> both n1 & n2 reset all 4 columns to defaults/Null!
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "DriveVersion",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(v2_id)),
    )
  for nid in [n1_id, n2_id] {
    let row = ctrl
      .find_one(
        "DriveNode",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(nid)),
      )
      .unwrap()
    assert_eq(
      row.get("resolved_title"),
      Some(@driver.SqlValue::Text("UNTITLED")),
    )
    assert_eq(row.get("resolved_size"), Some(@driver.SqlValue::Null))
    assert_eq(row.get("resolved_cost"), Some(lk_dec_sql("0.000000")))
    assert_eq(
      row.get("resolved_encrypted"),
      Some(@driver.SqlValue::Bool(false)),
    )
  }

  // 12. Forward leg: pointer reset to NULL on n3 -> resets all 4 columns with 0 DriveVersion SELECTs!
  spy.reset()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "DriveNode",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(n3_id)),
      Map([("current_version_id", @driver.SqlValue::Null)]),
    )
  assert_eq(spy.count_selects_on("DriveVersion"), 0)
  let n3_cleared = ctrl
    .find_one(
      "DriveNode",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(n3_id)),
    )
    .unwrap()
  assert_eq(
    n3_cleared.get("resolved_title"),
    Some(@driver.SqlValue::Text("UNTITLED")),
  )
  assert_eq(n3_cleared.get("resolved_size"), Some(@driver.SqlValue::Null))
  assert_eq(n3_cleared.get("resolved_cost"), Some(lk_dec_sql("0.000000")))
  assert_eq(
    n3_cleared.get("resolved_encrypted"),
    Some(@driver.SqlValue::Bool(false)),
  )

  // 13. Single-column Property Lookup (TagDef -> DriveNode.resolved_tag_label):
  //     unrelated TagDef.notes update pruned; active label update propagates; delete resets to "NO_TAG"
  spy.reset()
  tag_trace.reset()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "TagDef",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
      Map([("notes", @driver.SqlValue::Text("n1-edited"))]),
    )
  assert_eq(spy.count_selects_on("DriveNode"), 0)
  assert_eq(spy.count_updates_on("DriveNode"), 0)
  assert_eq(tag_trace.incremental_count(), 0)

  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "TagDef",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
      Map([("label", @driver.SqlValue::Text("CRITICAL"))]),
    )
  let n1_tag_upd = ctrl
    .find_one(
      "DriveNode",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(n1_id)),
    )
    .unwrap()
  assert_eq(
    n1_tag_upd.get("resolved_tag_label"),
    Some(@driver.SqlValue::Text("CRITICAL")),
  )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "TagDef",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
    )
  let n1_tag_del = ctrl
    .find_one(
      "DriveNode",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(n1_id)),
    )
    .unwrap()
  assert_eq(
    n1_tag_del.get("resolved_tag_label"),
    Some(@driver.SqlValue::Text("NO_TAG")),
  )

  // 14. Host with ALL non-null column defaults still initializes from target on Create!
  let def_schema = build_v2_lookup_non_null_col_defaults_schema()
  let def_ctrl = @runtime.Controller::new(def_schema, drv)
  @computations.register_builtin_computations_on_controller(def_ctrl)
  def_ctrl.setup()
  let prof = def_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Profile",
      Map([
        ("display_name", @driver.SqlValue::Text("Ada Lovelace")),
        ("tier", @driver.SqlValue::Int(5L)),
      ]),
    )
  let acc = def_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Account",
      Map([("profile_id", @driver.SqlValue::Text(prof.id().unwrap()))]),
    )
  let acc_row = def_ctrl
    .find_one(
      "Account",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(acc.id().unwrap())),
    )
    .unwrap()
  assert_eq(
    acc_row.get("cached_name"),
    Some(@driver.SqlValue::Text("Ada Lovelace")),
  )
  assert_eq(acc_row.get("cached_tier"), Some(@driver.SqlValue::Int(5L)))
  let acc_missing = def_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Account", Map([("profile_id", @driver.SqlValue::Null)]))
  let acc_m_row = def_ctrl
    .find_one(
      "Account",
      @storage.MatchExp::Eq(
        "id",
        @driver.SqlValue::Text(acc_missing.id().unwrap()),
      ),
    )
    .unwrap()
  assert_eq(acc_m_row.get("cached_name"), Some(@driver.SqlValue::Text("ANON")))
  assert_eq(acc_m_row.get("cached_tier"), Some(@driver.SqlValue::Int(-1L)))
}

///|
async test "v2 Lookup: white-box SQL spy bilateral IVM, zero stale fields, 4D pruning & historical 0 writes (SQLite)" {
  let raw : &@driver.DatabaseDriver = (
    @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
  run_v2_lookup_spy_suite(raw, false)
  raw.close()
}

///|
async test "v2 Lookup: white-box SQL spy bilateral IVM, zero stale fields, 4D pruning, historical 0 writes & PG FOR UPDATE/FOR SHARE (Postgres)" {
  @driver.with_isolated_pg_db("v2_lookup_spy", async fn(pg) {
    let raw : &@driver.DatabaseDriver = (pg : &@driver.DatabaseDriver)
    run_v2_lookup_spy_suite(raw, true)
  })
}

///|
/// Builds a rich topology matrix covering:
/// 1. Non-PK `target_key` migration (`CatalogItem.sku`) + duplicate non-unique key fallback;
/// 2. Composite `KeyEquiJoin` (`(tenant_id, sku)`);
/// 3. `JoinKeySpec::RelationPath` (inline FK ManyToOne & JoinTable ManyToMany);
/// 4. Self-Lookup (`Employee.manager_id -> Employee.id`);
/// 5. Relation host (`OrderLine` relation looking up `Promo.code`);
/// 6. `FilteredEntity` target view (`ActiveCoupon` filtering `Coupon.active == true`).
fn build_v2_lookup_topology_matrix_schema() -> @core.Schema raise Error {
  let catalog = @core.Entity::new("CatalogItem", properties=[
    @core.Property::string("tenant_id", nullable=true),
    @core.Property::string("sku", nullable=true),
    @core.Property::string("name", nullable=true),
    @core.Property::decimal("unit_price", precision=18, scale=6, nullable=true),
  ])
  let line = @core.Entity::new("CartLine", properties=[
    @core.Property::string("tenant_id", nullable=true),
    @core.Property::string("item_sku", nullable=true),
    // Non-PK single-key lookup
    @core.Property::string("any_item_name", nullable=true),
    // Composite KeyEquiJoin (tenant_id, sku) lookup
    @core.Property::string("scoped_name", nullable=true),
    @core.Property::decimal(
      "scoped_price",
      precision=18,
      scale=6,
      nullable=true,
    ),
  ])

  // Inline FK RelationPath + JoinTable RelationPath
  let owner = @core.Entity::new("Owner", properties=[
    @core.Property::string("full_name", nullable=true),
  ])
  let badge = @core.Entity::new("Badge", properties=[
    @core.Property::string("code", nullable=true),
  ])
  let project = @core.Entity::new("Project", properties=[
    @core.Property::string("owner_hint", nullable=true),
    @core.Property::string("badge_hint", nullable=true),
    @core.Property::string("owner_name", nullable=true),
    @core.Property::string("badge_code", nullable=true),
  ])
  let rel_proj_owner = @core.Relation::new(
    name=Some("ProjectOwner"),
    source="Project",
    source_property="owner",
    target="Owner",
    target_property="projects",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let rel_proj_badge = @core.Relation::new(
    name=Some("ProjectBadge"),
    source="Project",
    source_property="badges",
    target="Badge",
    target_property="projects",
    cardinality=@core.Cardinality::ManyToMany,
  )

  // Self-lookup: Employee.manager_id -> Employee.id
  let emp = @core.Entity::new("Employee", properties=[
    @core.Property::string("name", nullable=true),
    @core.Property::string("department", nullable=true),
    @core.Property::string("manager_id", nullable=true),
    @core.Property::string("manager_name", nullable=true),
  ])

  // Relation host lookup: OrderLine (Order <-> Product) looks up Promo.code
  let ord = @core.Entity::new("OrderDoc", properties=[
    @core.Property::string("ref_no"),
  ])
  let prod = @core.Entity::new("ProductDoc", properties=[
    @core.Property::string("title"),
  ])
  let promo = @core.Entity::new("Promo", properties=[
    @core.Property::string("code", nullable=true),
    @core.Property::int("discount_pct", nullable=true),
    @core.Property::string("promo_label", nullable=true),
  ])
  let rel_order_line = @core.Relation::new(
    name=Some("OrderLine"),
    source="OrderDoc",
    source_property="products",
    target="ProductDoc",
    target_property="orders",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::string("promo_code", nullable=true),
      @core.Property::int("resolved_discount", nullable=true),
      @core.Property::string("resolved_promo_label", nullable=true),
    ],
  )

  // FilteredEntity target view: ActiveCoupon
  let coupon = @core.Entity::new("Coupon", properties=[
    @core.Property::boolean("active"),
    @core.Property::int("bonus_pts", nullable=true),
  ])
  let active_coupon = @core.Entity::filtered(
    "ActiveCoupon",
    base_entity="Coupon",
    match_exp=@core.BoolExp::atom(
      "active",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )
  let wallet = @core.Entity::new("Wallet", properties=[
    @core.Property::string("coupon_id", nullable=true),
    @core.Property::int("active_bonus", nullable=true),
  ])

  let base_mod = @core.SchemaModule::new(
    "lk_matrix_base",
    entities=[
      catalog, line, owner, badge, project, emp, ord, prod, promo, coupon, active_coupon,
      wallet,
    ],
    relations=[rel_proj_owner, rel_proj_badge, rel_order_line],
  )
  let rules_mod = @core.SchemaModule::new("lk_matrix_rules", computation_bindings=[
    @core.ComputationBinding::new(
      id=Some("cart_any_sku_lookup"),
      target=@core.BindingTarget::Property(
        record="CartLine",
        property="any_item_name",
      ),
      spec=@core.ComputationSpec::Lookup(
        @core.LookupSpec::new(
          pointer_property="item_sku",
          target_entity="CatalogItem",
          target_key="sku",
          projections=[
            @core.LookupProjectionField::new(
              host_property="any_item_name",
              target_property="name",
              default_value=Some(Json::string("UNKNOWN_SKU")),
            ),
          ],
        ),
      ),
    ),
    @core.ComputationBinding::new(
      id=Some("cart_scoped_sku_lookup"),
      target=@core.BindingTarget::Properties(record="CartLine", properties=[
        "scoped_name", "scoped_price",
      ]),
      spec=@core.ComputationSpec::Lookup(
        @core.LookupSpec::new(
          pointer_property="item_sku",
          target_entity="CatalogItem",
          target_key="sku",
          projections=[
            @core.LookupProjectionField::new(
              host_property="scoped_name",
              target_property="name",
              default_value=Some(Json::string("UNSCOPED")),
            ),
            @core.LookupProjectionField::new(
              host_property="scoped_price",
              target_property="unit_price",
              default_value=Some(Json::string("0.000000")),
            ),
          ],
          join_key=Some(
            @core.JoinKeySpec::equi_join([
              @core.KeyEquiJoinPair::new(
                host_property="tenant_id",
                source_property="tenant_id",
              ),
              @core.KeyEquiJoinPair::new(
                host_property="item_sku",
                source_property="sku",
              ),
            ]),
          ),
        ),
      ),
    ),
    @core.ComputationBinding::new(
      id=Some("proj_owner_rel_lookup"),
      target=@core.BindingTarget::Property(
        record="Project",
        property="owner_name",
      ),
      spec=@core.ComputationSpec::Lookup(
        @core.LookupSpec::new(
          pointer_property="owner_hint",
          target_entity="Owner",
          projections=[
            @core.LookupProjectionField::new(
              host_property="owner_name",
              target_property="full_name",
              default_value=Some(Json::string("UNOWNED")),
            ),
          ],
          join_key=Some(
            @core.JoinKeySpec::relation_path(
              "ProjectOwner",
              direction=@core.JoinDirection::FromSource,
            ),
          ),
        ),
      ),
    ),
    @core.ComputationBinding::new(
      id=Some("proj_badge_jt_lookup"),
      target=@core.BindingTarget::Property(
        record="Project",
        property="badge_code",
      ),
      spec=@core.ComputationSpec::Lookup(
        @core.LookupSpec::new(
          pointer_property="badge_hint",
          target_entity="Badge",
          projections=[
            @core.LookupProjectionField::new(
              host_property="badge_code",
              target_property="code",
              default_value=Some(Json::string("NO_BADGE")),
            ),
          ],
          join_key=Some(
            @core.JoinKeySpec::relation_path(
              "ProjectBadge",
              direction=@core.JoinDirection::FromSource,
            ),
          ),
        ),
      ),
    ),
    @core.ComputationBinding::new(
      id=Some("emp_manager_self_lookup"),
      target=@core.BindingTarget::Property(
        record="Employee",
        property="manager_name",
      ),
      spec=@core.ComputationSpec::Lookup(
        @core.LookupSpec::new(
          pointer_property="manager_id",
          target_entity="Employee",
          projections=[
            @core.LookupProjectionField::new(
              host_property="manager_name",
              target_property="name",
              default_value=Some(Json::string("TOP")),
            ),
          ],
        ),
      ),
    ),
    @core.ComputationBinding::new(
      id=Some("order_line_promo_lookup"),
      target=@core.BindingTarget::Properties(record="OrderLine", properties=[
        "resolved_discount", "resolved_promo_label",
      ]),
      spec=@core.ComputationSpec::Lookup(
        @core.LookupSpec::new(
          pointer_property="promo_code",
          target_entity="Promo",
          target_key="code",
          projections=[
            @core.LookupProjectionField::new(
              host_property="resolved_discount",
              target_property="discount_pct",
              default_value=Some(Json::number(0.0)),
            ),
            @core.LookupProjectionField::new(
              host_property="resolved_promo_label",
              target_property="promo_label",
              default_value=Some(Json::string("NONE")),
            ),
          ],
        ),
      ),
    ),
    @core.ComputationBinding::new(
      id=Some("wallet_active_coupon_lookup"),
      target=@core.BindingTarget::Property(
        record="Wallet",
        property="active_bonus",
      ),
      spec=@core.ComputationSpec::Lookup(
        @core.LookupSpec::new(
          pointer_property="coupon_id",
          target_entity="ActiveCoupon",
          projections=[
            @core.LookupProjectionField::new(
              host_property="active_bonus",
              target_property="bonus_pts",
              default_value=Some(Json::number(0.0)),
            ),
          ],
        ),
      ),
    ),
  ])
  @core.Schema::compile([base_mod, rules_mod])
}

///|
async fn run_v2_lookup_topology_matrix(
  raw_driver : &@driver.DatabaseDriver,
) -> Unit raise Error {
  let spy = CompSqlSpyDriver::new(raw_driver)
  let drv : &@driver.DatabaseDriver = (spy : &@driver.DatabaseDriver)
  let schema = build_v2_lookup_topology_matrix_schema()
  let ctrl = @runtime.Controller::new(schema, drv)
  @computations.register_builtin_computations_on_controller(ctrl)
  ctrl.setup()

  // --- 1 & 2: Non-PK target_key migration + duplicate key fallback + composite KeyEquiJoin ---
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "CatalogItem",
      Map([
        ("id", @driver.SqlValue::Text("cat_1")),
        ("tenant_id", @driver.SqlValue::Text("T1")),
        ("sku", @driver.SqlValue::Text("SKU-A")),
        ("name", @driver.SqlValue::Text("T1 Alpha")),
        ("unit_price", lk_dec_sql("10.250000")),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "CatalogItem",
      Map([
        ("id", @driver.SqlValue::Text("cat_2")),
        ("tenant_id", @driver.SqlValue::Text("T2")),
        ("sku", @driver.SqlValue::Text("SKU-A")),
        ("name", @driver.SqlValue::Text("T2 Alpha")),
        ("unit_price", lk_dec_sql("20.500000")),
      ]),
    )
  let line_t1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "CartLine",
      Map([
        ("tenant_id", @driver.SqlValue::Text("T1")),
        ("item_sku", @driver.SqlValue::Text("SKU-A")),
      ]),
    )
  let line_t2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "CartLine",
      Map([
        ("tenant_id", @driver.SqlValue::Text("T2")),
        ("item_sku", @driver.SqlValue::Text("SKU-A")),
      ]),
    )
  let line_b = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "CartLine",
      Map([
        ("tenant_id", @driver.SqlValue::Text("T1")),
        ("item_sku", @driver.SqlValue::Text("SKU-B")),
      ]),
    )
  let lt1_id = line_t1.id().unwrap()
  let lt2_id = line_t2.id().unwrap()
  let lb_id = line_b.id().unwrap()

  let r_t1 = ctrl
    .find_one(
      "CartLine",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(lt1_id)),
    )
    .unwrap()
  let r_t2 = ctrl
    .find_one(
      "CartLine",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(lt2_id)),
    )
    .unwrap()
  // Both see deterministic `cat_1` for non-scoped `any_item_name`,
  // while composite `(tenant_id, sku)` cleanly isolates T1 vs T2!
  assert_eq(r_t1.get("any_item_name"), Some(@driver.SqlValue::Text("T1 Alpha")))
  assert_eq(r_t1.get("scoped_name"), Some(@driver.SqlValue::Text("T1 Alpha")))
  assert_eq(r_t1.get("scoped_price"), Some(lk_dec_sql("10.250000")))
  assert_eq(r_t2.get("scoped_name"), Some(@driver.SqlValue::Text("T2 Alpha")))
  assert_eq(r_t2.get("scoped_price"), Some(lk_dec_sql("20.500000")))

  // Target key migration: cat_1 moves SKU-A -> SKU-B!
  // - line_t1 (T1, SKU-A) loses scoped target -> resets to UNSCOPED/0.000000, while `any_item_name` falls back to cat_2 ("T2 Alpha")!
  // - line_b (T1, SKU-B) gains cat_1 ("T1 Alpha", 10.250000)!
  // - line_t2 (T2, SKU-A) keeps its scoped T2 Alpha!
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "CatalogItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("cat_1")),
      Map([("sku", @driver.SqlValue::Text("SKU-B"))]),
    )
  let r_t1_after = ctrl
    .find_one(
      "CartLine",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(lt1_id)),
    )
    .unwrap()
  let r_b_after = ctrl
    .find_one(
      "CartLine",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(lb_id)),
    )
    .unwrap()
  let r_t2_after = ctrl
    .find_one(
      "CartLine",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(lt2_id)),
    )
    .unwrap()
  assert_eq(
    r_t1_after.get("any_item_name"),
    Some(@driver.SqlValue::Text("T2 Alpha")),
  )
  assert_eq(
    r_t1_after.get("scoped_name"),
    Some(@driver.SqlValue::Text("UNSCOPED")),
  )
  assert_eq(r_t1_after.get("scoped_price"), Some(lk_dec_sql("0.000000")))
  assert_eq(
    r_b_after.get("any_item_name"),
    Some(@driver.SqlValue::Text("T1 Alpha")),
  )
  assert_eq(
    r_b_after.get("scoped_name"),
    Some(@driver.SqlValue::Text("T1 Alpha")),
  )
  assert_eq(r_b_after.get("scoped_price"), Some(lk_dec_sql("10.250000")))
  assert_eq(
    r_t2_after.get("scoped_name"),
    Some(@driver.SqlValue::Text("T2 Alpha")),
  )

  // Host tenant_id switch on line_t1: T1 -> T2 (still SKU-A) -> picks up cat_2!
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "CartLine",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(lt1_id)),
      Map([("tenant_id", @driver.SqlValue::Text("T2"))]),
    )
  let r_t1_sw = ctrl
    .find_one(
      "CartLine",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(lt1_id)),
    )
    .unwrap()
  assert_eq(
    r_t1_sw.get("scoped_name"),
    Some(@driver.SqlValue::Text("T2 Alpha")),
  )
  assert_eq(r_t1_sw.get("scoped_price"), Some(lk_dec_sql("20.500000")))

  // Target key set to NULL on cat_1 -> line_b resets cleanly
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "CatalogItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("cat_1")),
      Map([("sku", @driver.SqlValue::Null)]),
    )
  let r_b_null = ctrl
    .find_one(
      "CartLine",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(lb_id)),
    )
    .unwrap()
  assert_eq(
    r_b_null.get("any_item_name"),
    Some(@driver.SqlValue::Text("UNKNOWN_SKU")),
  )
  assert_eq(
    r_b_null.get("scoped_name"),
    Some(@driver.SqlValue::Text("UNSCOPED")),
  )

  // --- 3: RelationPath (inline FK ManyToOne & JoinTable ManyToMany) ---
  let ow1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Owner",
      Map([("full_name", @driver.SqlValue::Text("Grace Hopper"))]),
    )
  let ow1_id = ow1.id().unwrap()
  let bg1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Badge", Map([("code", @driver.SqlValue::Text("GOLD"))]))
  let bg1_id = bg1.id().unwrap()
  let proj = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Project", Map([]))
  let proj_id = proj.id().unwrap()
  let p_init = ctrl
    .find_one(
      "Project",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(proj_id)),
    )
    .unwrap()
  assert_eq(p_init.get("owner_name"), Some(@driver.SqlValue::Text("UNOWNED")))
  assert_eq(p_init.get("badge_code"), Some(@driver.SqlValue::Text("NO_BADGE")))

  // Link inline FK relation & join-table relation
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation("ProjectOwner", proj_id, ow1_id)
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation("ProjectBadge", proj_id, bg1_id)
  let p_linked = ctrl
    .find_one(
      "Project",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(proj_id)),
    )
    .unwrap()
  assert_eq(
    p_linked.get("owner_name"),
    Some(@driver.SqlValue::Text("Grace Hopper")),
  )
  assert_eq(p_linked.get("badge_code"), Some(@driver.SqlValue::Text("GOLD")))
  // Reverse update on Owner and Badge propagates
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Owner",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(ow1_id)),
      Map([("full_name", @driver.SqlValue::Text("Rear Admiral Hopper"))]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Badge",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(bg1_id)),
      Map([("code", @driver.SqlValue::Text("PLATINUM"))]),
    )
  let p_rev = ctrl
    .find_one(
      "Project",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(proj_id)),
    )
    .unwrap()
  assert_eq(
    p_rev.get("owner_name"),
    Some(@driver.SqlValue::Text("Rear Admiral Hopper")),
  )
  assert_eq(p_rev.get("badge_code"), Some(@driver.SqlValue::Text("PLATINUM")))
  // Unlink both -> reset to defaults
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_relation("ProjectOwner", proj_id, ow1_id)
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_relation("ProjectBadge", proj_id, bg1_id)
  let p_unlinked = ctrl
    .find_one(
      "Project",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(proj_id)),
    )
    .unwrap()
  assert_eq(
    p_unlinked.get("owner_name"),
    Some(@driver.SqlValue::Text("UNOWNED")),
  )
  assert_eq(
    p_unlinked.get("badge_code"),
    Some(@driver.SqlValue::Text("NO_BADGE")),
  )

  // --- 4: Self-Lookup (Employee.manager_id -> Employee.id) ---
  let ceo = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Employee",
      Map([
        ("id", @driver.SqlValue::Text("emp_ceo")),
        ("name", @driver.SqlValue::Text("Alice CEO")),
        ("department", @driver.SqlValue::Text("Exec")),
        ("manager_id", @driver.SqlValue::Text("emp_ceo")),
      ]),
    )
  ignore(ceo)
  let dev = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Employee",
      Map([
        ("id", @driver.SqlValue::Text("emp_dev")),
        ("name", @driver.SqlValue::Text("Bob Dev")),
        ("department", @driver.SqlValue::Text("Eng")),
        ("manager_id", @driver.SqlValue::Text("emp_ceo")),
      ]),
    )
  ignore(dev)
  let ceo_row = ctrl
    .find_one(
      "Employee",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("emp_ceo")),
    )
    .unwrap()
  let dev_row = ctrl
    .find_one(
      "Employee",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("emp_dev")),
    )
    .unwrap()
  assert_eq(
    ceo_row.get("manager_name"),
    Some(@driver.SqlValue::Text("Alice CEO")),
  )
  assert_eq(
    dev_row.get("manager_name"),
    Some(@driver.SqlValue::Text("Alice CEO")),
  )
  // Unrelated field `department` update -> 0 extra UPDATEs
  spy.reset()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Employee",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("emp_ceo")),
      Map([("department", @driver.SqlValue::Text("Board"))]),
    )
  assert_eq(spy.count_updates_on("Employee"), 1)
  // Rename CEO -> updates BOTH CEO (self-pointed) and Bob!
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Employee",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("emp_ceo")),
      Map([("name", @driver.SqlValue::Text("Alice Chair"))]),
    )
  let ceo_upd = ctrl
    .find_one(
      "Employee",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("emp_ceo")),
    )
    .unwrap()
  let dev_upd = ctrl
    .find_one(
      "Employee",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("emp_dev")),
    )
    .unwrap()
  assert_eq(
    ceo_upd.get("manager_name"),
    Some(@driver.SqlValue::Text("Alice Chair")),
  )
  assert_eq(
    dev_upd.get("manager_name"),
    Some(@driver.SqlValue::Text("Alice Chair")),
  )
  // Delete CEO -> Bob's manager_name resets to "TOP"
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "Employee",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("emp_ceo")),
    )
  let dev_after_del = ctrl
    .find_one(
      "Employee",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("emp_dev")),
    )
    .unwrap()
  assert_eq(
    dev_after_del.get("manager_name"),
    Some(@driver.SqlValue::Text("TOP")),
  )

  // --- 5: Relation Host Lookup (OrderLine -> Promo.code) ---
  let o1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("OrderDoc", Map([("ref_no", @driver.SqlValue::Text("ORD-1"))]))
  let pr1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "ProductDoc",
      Map([("title", @driver.SqlValue::Text("Widget"))]),
    )
  let promo1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Promo",
      Map([
        ("code", @driver.SqlValue::Text("SAVE20")),
        ("discount_pct", @driver.SqlValue::Int(20L)),
        ("promo_label", @driver.SqlValue::Text("Spring Sale")),
      ]),
    )
  let ol = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "OrderLine",
      o1.id().unwrap(),
      pr1.id().unwrap(),
      properties=Map([("promo_code", @driver.SqlValue::Text("SAVE20"))]),
    )
  let ol_id = ol.id().unwrap()
  let ol_row = ctrl.find_relations("OrderLine")[0]
  assert_eq(ol_row.get("resolved_discount"), Some(@driver.SqlValue::Int(20L)))
  assert_eq(
    ol_row.get("resolved_promo_label"),
    Some(@driver.SqlValue::Text("Spring Sale")),
  )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Promo",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(promo1.id().unwrap())),
      Map([("discount_pct", @driver.SqlValue::Int(35L))]),
    )
  let ol_row2 = ctrl.find_relations("OrderLine")[0]
  assert_eq(ol_row2.get("resolved_discount"), Some(@driver.SqlValue::Int(35L)))
  let promo2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Promo",
      Map([
        ("code", @driver.SqlValue::Text("SAVE50")),
        ("discount_pct", @driver.SqlValue::Int(50L)),
        ("promo_label", @driver.SqlValue::Text("VIP Half Off")),
      ]),
    )
  ignore(promo2)
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_relation(
      "OrderLine",
      ol_id,
      Map([("promo_code", @driver.SqlValue::Text("SAVE50"))]),
    )
  let ol_row_sw = ctrl.find_relations("OrderLine")[0]
  assert_eq(
    ol_row_sw.get("resolved_discount"),
    Some(@driver.SqlValue::Int(50L)),
  )
  assert_eq(
    ol_row_sw.get("resolved_promo_label"),
    Some(@driver.SqlValue::Text("VIP Half Off")),
  )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_relation(
      "OrderLine",
      ol_id,
      Map([("promo_code", @driver.SqlValue::Null)]),
    )
  let ol_row_clr = ctrl.find_relations("OrderLine")[0]
  assert_eq(
    ol_row_clr.get("resolved_discount"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    ol_row_clr.get("resolved_promo_label"),
    Some(@driver.SqlValue::Text("NONE")),
  )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_relation(
      "OrderLine",
      ol_id,
      Map([("promo_code", @driver.SqlValue::Text("SAVE20"))]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "Promo",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(promo1.id().unwrap())),
    )
  let ol_row3 = ctrl.find_relations("OrderLine")[0]
  assert_eq(ol_row3.get("resolved_discount"), Some(@driver.SqlValue::Int(0L)))
  assert_eq(
    ol_row3.get("resolved_promo_label"),
    Some(@driver.SqlValue::Text("NONE")),
  )

  // --- 6: FilteredEntity Target View (ActiveCoupon) ---
  let c1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Coupon",
      Map([
        ("active", @driver.SqlValue::Bool(true)),
        ("bonus_pts", @driver.SqlValue::Int(250L)),
      ]),
    )
  let c1_id = c1.id().unwrap()
  let w1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Wallet", Map([("coupon_id", @driver.SqlValue::Text(c1_id))]))
  let w1_id = w1.id().unwrap()
  let w1_r1 = ctrl
    .find_one(
      "Wallet",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(w1_id)),
    )
    .unwrap()
  assert_eq(w1_r1.get("active_bonus"), Some(@driver.SqlValue::Int(250L)))
  // Deactivate coupon -> exits ActiveCoupon view -> Wallet.active_bonus resets to 0!
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Coupon",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
      Map([("active", @driver.SqlValue::Bool(false))]),
    )
  let w1_r2 = ctrl
    .find_one(
      "Wallet",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(w1_id)),
    )
    .unwrap()
  assert_eq(w1_r2.get("active_bonus"), Some(@driver.SqlValue::Int(0L)))
  // Reactivate coupon with new bonus -> re-enters ActiveCoupon view -> Wallet refreshes!
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Coupon",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
      Map([
        ("active", @driver.SqlValue::Bool(true)),
        ("bonus_pts", @driver.SqlValue::Int(600L)),
      ]),
    )
  let w1_r3 = ctrl
    .find_one(
      "Wallet",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(w1_id)),
    )
    .unwrap()
  assert_eq(w1_r3.get("active_bonus"), Some(@driver.SqlValue::Int(600L)))
}

///|
async test "v2 Lookup: topology matrix (non-PK target_key migration, composite KeyEquiJoin, RelationPath, self-lookup, Relation host, FilteredEntity target) (SQLite & Postgres)" {
  let raw_sq : &@driver.DatabaseDriver = (
    @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
  run_v2_lookup_topology_matrix(raw_sq)
  raw_sq.close()

  @driver.with_isolated_pg_db("v2_lookup_matrix", async fn(pg) {
    let raw_pg : &@driver.DatabaseDriver = (pg : &@driver.DatabaseDriver)
    run_v2_lookup_topology_matrix(raw_pg)
  })
}

///|
/// 3-tier DAG cascade schema:
/// `FileVersion` -> `LatestBy` (`FileNode.latest_ver_id`)
///               -> `Lookup` (`FileNode.[resolved_title, resolved_size, resolved_price]`)
///               -> `Keyed GroupBy Summation(Decimal)` + `Max(Int)` on `Folder`
fn build_v2_lookup_cascade_schema() -> @core.Schema raise Error {
  let folder = @core.Entity::new("Folder", properties=[
    @core.Property::decimal("total_price", precision=18, scale=6, nullable=true),
    @core.Property::int("max_file_size", nullable=true),
    @core.Property::int("file_count", nullable=true),
  ])
  let file_node = @core.Entity::new("FileNode", properties=[
    @core.Property::string("folder_id", nullable=true),
    @core.Property::string("latest_ver_id", nullable=true),
    @core.Property::string("resolved_title", nullable=true),
    @core.Property::int("resolved_size", nullable=true),
    @core.Property::decimal(
      "resolved_price",
      precision=18,
      scale=6,
      nullable=true,
    ),
  ])
  let file_ver = @core.Entity::new("FileVersion", properties=[
    @core.Property::string("node_id", nullable=true),
    @core.Property::int("ver_no", nullable=true),
    @core.Property::string("title", nullable=true),
    @core.Property::int("size_bytes", nullable=true),
    @core.Property::decimal("price", precision=18, scale=6, nullable=true),
  ])
  let jk_node_ver = @core.JoinKeySpec::equi_join([
    @core.KeyEquiJoinPair::new(host_property="id", source_property="node_id"),
  ])
  let jk_folder_node = @core.JoinKeySpec::equi_join([
    @core.KeyEquiJoinPair::new(host_property="id", source_property="folder_id"),
  ])
  let base_mod = @core.SchemaModule::new("lk_cascade_base", entities=[
    folder, file_node, file_ver,
  ])
  let rules_mod = @core.SchemaModule::new("lk_cascade_rules", computation_bindings=[
    // Tier 1: LatestBy picks latest version ID per FileNode
    @core.ComputationBinding::new(
      id=Some("node_latest_ver"),
      target=@core.BindingTarget::Property(
        record="FileNode",
        property="latest_ver_id",
      ),
      spec=@core.ComputationSpec::LatestBy(
        @core.LatestBySpec::new(
          record_name="FileVersion",
          order_field="ver_no",
          value_field="id",
        ),
      ),
      join_key=Some(jk_node_ver),
    ),
    // Tier 2: Lookup projects fields of latest_ver_id onto FileNode
    @core.ComputationBinding::new(
      id=Some("node_ver_lookup"),
      target=@core.BindingTarget::Properties(record="FileNode", properties=[
        "resolved_title", "resolved_size", "resolved_price",
      ]),
      spec=@core.ComputationSpec::Lookup(
        @core.LookupSpec::new(
          pointer_property="latest_ver_id",
          target_entity="FileVersion",
          projections=[
            @core.LookupProjectionField::new(
              host_property="resolved_title",
              target_property="title",
              default_value=Some(Json::string("EMPTY")),
            ),
            @core.LookupProjectionField::new(
              host_property="resolved_size",
              target_property="size_bytes",
              default_value=Some(Json::number(0.0)),
            ),
            @core.LookupProjectionField::new(
              host_property="resolved_price",
              target_property="price",
              default_value=Some(Json::string("0.000000")),
            ),
          ],
        ),
      ),
    ),
    // Tier 3: Folder aggregates over Lookup-derived FileNode columns!
    @core.ComputationBinding::new(
      id=Some("folder_total_price"),
      target=@core.BindingTarget::Property(
        record="Folder",
        property="total_price",
      ),
      spec=@core.ComputationSpec::Summation(
        @core.SummationSpec::new(
          record_name="FileNode",
          value_field="resolved_price",
        ),
      ),
      join_key=Some(jk_folder_node),
    ),
    @core.ComputationBinding::new(
      id=Some("folder_max_size"),
      target=@core.BindingTarget::Property(
        record="Folder",
        property="max_file_size",
      ),
      spec=@core.ComputationSpec::Max(
        @core.MaxSpec::new(record_name="FileNode", value_field="resolved_size"),
      ),
      join_key=Some(jk_folder_node),
    ),
    @core.ComputationBinding::new(
      id=Some("folder_file_count"),
      target=@core.BindingTarget::Property(
        record="Folder",
        property="file_count",
      ),
      spec=@core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="FileNode"),
      ),
      join_key=Some(jk_folder_node),
    ),
  ])
  @core.Schema::compile([base_mod, rules_mod])
}

///|
async fn run_v2_lookup_cascade_suite(
  drv : &@driver.DatabaseDriver,
) -> Unit raise Error {
  let schema = build_v2_lookup_cascade_schema()
  let ctrl = @runtime.Controller::new(schema, drv)
  @computations.register_builtin_computations_on_controller(ctrl)
  ctrl.setup()

  let f1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Folder", Map([]))
  let f1_id = f1.id().unwrap()
  let n1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "FileNode",
      Map([("folder_id", @driver.SqlValue::Text(f1_id))]),
    )
  let n1_id = n1.id().unwrap()
  let n2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "FileNode",
      Map([("folder_id", @driver.SqlValue::Text(f1_id))]),
    )
  let n2_id = n2.id().unwrap()

  // Add v1 for n1 and v1 for n2 -> cascades LatestBy -> Lookup -> Folder(total_price, max_file_size)
  let v1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "FileVersion",
      Map([
        ("node_id", @driver.SqlValue::Text(n1_id)),
        ("ver_no", @driver.SqlValue::Int(1L)),
        ("title", @driver.SqlValue::Text("A-v1")),
        ("size_bytes", @driver.SqlValue::Int(100L)),
        ("price", lk_dec_sql("10.111111")),
      ]),
    )
  let v1_id = v1.id().unwrap()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "FileVersion",
      Map([
        ("node_id", @driver.SqlValue::Text(n2_id)),
        ("ver_no", @driver.SqlValue::Int(1L)),
        ("title", @driver.SqlValue::Text("B-v1")),
        ("size_bytes", @driver.SqlValue::Int(500L)),
        ("price", lk_dec_sql("20.222222")),
      ]),
    )
  let f1_r1 = ctrl
    .find_one(
      "Folder",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(f1_id)),
    )
    .unwrap()
  assert_eq(f1_r1.get("total_price"), Some(lk_dec_sql("30.333333")))
  assert_eq(f1_r1.get("max_file_size"), Some(@driver.SqlValue::Int(500L)))
  assert_eq(f1_r1.get("file_count"), Some(@driver.SqlValue::Int(2L)))

  // Add v2 for n1 (higher ver_no) -> LatestBy switches pointer -> Lookup refreshes -> Folder updates!
  let v2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "FileVersion",
      Map([
        ("node_id", @driver.SqlValue::Text(n1_id)),
        ("ver_no", @driver.SqlValue::Int(2L)),
        ("title", @driver.SqlValue::Text("A-v2")),
        ("size_bytes", @driver.SqlValue::Int(900L)),
        ("price", lk_dec_sql("100.000001")),
      ]),
    )
  let v2_id = v2.id().unwrap()
  let f1_r2 = ctrl
    .find_one(
      "Folder",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(f1_id)),
    )
    .unwrap()
  assert_eq(f1_r2.get("total_price"), Some(lk_dec_sql("120.222223")))
  assert_eq(f1_r2.get("max_file_size"), Some(@driver.SqlValue::Int(900L)))

  // Edit historical v1 (no longer latest!) -> ZERO change on n1 or Folder!
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "FileVersion",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(v1_id)),
      Map([
        ("size_bytes", @driver.SqlValue::Int(99999L)),
        ("price", lk_dec_sql("99999.000000")),
      ]),
    )
  let f1_r3 = ctrl
    .find_one(
      "Folder",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(f1_id)),
    )
    .unwrap()
  assert_eq(f1_r3.get("total_price"), Some(lk_dec_sql("120.222223")))
  assert_eq(f1_r3.get("max_file_size"), Some(@driver.SqlValue::Int(900L)))

  // Delete v2 -> LatestBy falls back to v1 (which now has 99999) -> Lookup refreshes -> Folder updates!
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "FileVersion",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(v2_id)),
    )
  let f1_r4 = ctrl
    .find_one(
      "Folder",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(f1_id)),
    )
    .unwrap()
  assert_eq(f1_r4.get("total_price"), Some(lk_dec_sql("100019.222222")))
  assert_eq(f1_r4.get("max_file_size"), Some(@driver.SqlValue::Int(99999L)))

  // Repeated setup() idempotency
  ctrl.setup()
  let f1_r5 = ctrl
    .find_one(
      "Folder",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(f1_id)),
    )
    .unwrap()
  assert_eq(f1_r5.get("total_price"), Some(lk_dec_sql("100019.222222")))
  assert_eq(f1_r5.get("max_file_size"), Some(@driver.SqlValue::Int(99999L)))
}

///|
async test "v2 Lookup: 3-tier DAG cascade (LatestBy -> Lookup -> Keyed GroupBy Summation(Decimal) & Max) & setup() idempotency (SQLite & Postgres)" {
  let drv_sq : &@driver.DatabaseDriver = (
    @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
  run_v2_lookup_cascade_suite(drv_sq)
  drv_sq.close()

  @driver.with_isolated_pg_db("v2_lookup_cascade", async fn(pg) {
    let drv_pg : &@driver.DatabaseDriver = (pg : &@driver.DatabaseDriver)
    run_v2_lookup_cascade_suite(drv_pg)
  })
}

///|
// =============================================================================
// Independent Full Relational Evaluation Oracle + Fresh-DB Reconciliation
// + Bad-Truth Injection Self-Check
// =============================================================================

///|
priv struct OracleLkFolder {
  id : String
}

///|
priv struct OracleLkVersion {
  id : String
  tenant_id : String?
  sku : String?
  title : String?
  size_bytes : Int64?
  price : @core.DecimalValue?
  memo : String?
}

///|
priv struct OracleLkNode {
  id : String
  folder_id : String?
  tenant_id : String?
  version_id : String?
  sku_ptr : String?
  note : String?
}

///|
priv struct OracleLkNodeExpected {
  ver_title : @driver.SqlValue
  ver_size : @driver.SqlValue
  ver_price : @driver.SqlValue
  sku_title : @driver.SqlValue
  scoped_price : @driver.SqlValue
}

///|
priv struct OracleLkFolderExpected {
  total_ver_price : @driver.SqlValue
  max_ver_size : @driver.SqlValue
}

///|
fn build_v2_lookup_oracle_schema() -> @core.Schema raise Error {
  let folder = @core.Entity::new("OrFolder", properties=[
    @core.Property::decimal(
      "total_ver_price",
      precision=18,
      scale=6,
      nullable=true,
    ),
    @core.Property::int("max_ver_size", nullable=true),
  ])
  let ver = @core.Entity::new("OrVersion", properties=[
    @core.Property::string("tenant_id", nullable=true),
    @core.Property::string("sku", nullable=true),
    @core.Property::string("title", nullable=true),
    @core.Property::int("size_bytes", nullable=true),
    @core.Property::decimal("price", precision=18, scale=6, nullable=true),
    @core.Property::string("memo", nullable=true),
  ])
  let node = @core.Entity::new("OrNode", properties=[
    @core.Property::string("folder_id", nullable=true),
    @core.Property::string("tenant_id", nullable=true),
    @core.Property::string("version_id", nullable=true),
    @core.Property::string("sku_ptr", nullable=true),
    @core.Property::string("note", nullable=true),
    // Lookup 1: multi-column Properties by PK (`version_id -> id`)
    @core.Property::string("ver_title", nullable=true),
    @core.Property::int("ver_size", nullable=true),
    @core.Property::decimal("ver_price", precision=18, scale=6, nullable=true),
    // Lookup 2: single-column Property by non-PK `sku_ptr -> sku`
    @core.Property::string("sku_title", nullable=true),
    // Lookup 3: single-column Property by composite KeyEquiJoin `(tenant_id, sku_ptr) -> (tenant_id, sku)`
    @core.Property::decimal(
      "scoped_price",
      precision=18,
      scale=6,
      nullable=true,
    ),
  ])
  let jk_folder = @core.JoinKeySpec::equi_join([
    @core.KeyEquiJoinPair::new(host_property="id", source_property="folder_id"),
  ])
  let base_mod = @core.SchemaModule::new("lk_oracle_base", entities=[
    folder, ver, node,
  ])
  let rules_mod = @core.SchemaModule::new("lk_oracle_rules", computation_bindings=[
    @core.ComputationBinding::new(
      id=Some("or_node_ver_lookup"),
      target=@core.BindingTarget::Properties(record="OrNode", properties=[
        "ver_title", "ver_size", "ver_price",
      ]),
      spec=@core.ComputationSpec::Lookup(
        @core.LookupSpec::new(
          pointer_property="version_id",
          target_entity="OrVersion",
          projections=[
            @core.LookupProjectionField::new(
              host_property="ver_title",
              target_property="title",
              default_value=Some(Json::string("UNTITLED")),
            ),
            @core.LookupProjectionField::new(
              host_property="ver_size",
              target_property="size_bytes",
            ),
            @core.LookupProjectionField::new(
              host_property="ver_price",
              target_property="price",
              default_value=Some(Json::string("0.000000")),
            ),
          ],
        ),
      ),
    ),
    @core.ComputationBinding::new(
      id=Some("or_node_sku_lookup"),
      target=@core.BindingTarget::Property(
        record="OrNode",
        property="sku_title",
      ),
      spec=@core.ComputationSpec::Lookup(
        @core.LookupSpec::new(
          pointer_property="sku_ptr",
          target_entity="OrVersion",
          target_key="sku",
          projections=[
            @core.LookupProjectionField::new(
              host_property="sku_title",
              target_property="title",
              default_value=Some(Json::string("NO_SKU")),
            ),
          ],
        ),
      ),
    ),
    @core.ComputationBinding::new(
      id=Some("or_node_scoped_lookup"),
      target=@core.BindingTarget::Property(
        record="OrNode",
        property="scoped_price",
      ),
      spec=@core.ComputationSpec::Lookup(
        @core.LookupSpec::new(
          pointer_property="sku_ptr",
          target_entity="OrVersion",
          target_key="sku",
          projections=[
            @core.LookupProjectionField::new(
              host_property="scoped_price",
              target_property="price",
              default_value=Some(Json::string("-1.000000")),
            ),
          ],
          join_key=Some(
            @core.JoinKeySpec::equi_join([
              @core.KeyEquiJoinPair::new(
                host_property="tenant_id",
                source_property="tenant_id",
              ),
              @core.KeyEquiJoinPair::new(
                host_property="sku_ptr",
                source_property="sku",
              ),
            ]),
          ),
        ),
      ),
    ),
    @core.ComputationBinding::new(
      id=Some("or_folder_total_price"),
      target=@core.BindingTarget::Property(
        record="OrFolder",
        property="total_ver_price",
      ),
      spec=@core.ComputationSpec::Summation(
        @core.SummationSpec::new(record_name="OrNode", value_field="ver_price"),
      ),
      join_key=Some(jk_folder),
    ),
    @core.ComputationBinding::new(
      id=Some("or_folder_max_size"),
      target=@core.BindingTarget::Property(
        record="OrFolder",
        property="max_ver_size",
      ),
      spec=@core.ComputationSpec::Max(
        @core.MaxSpec::new(record_name="OrNode", value_field="ver_size"),
      ),
      join_key=Some(jk_folder),
    ),
  ])
  @core.Schema::compile([base_mod, rules_mod])
}

///|
fn eval_v2_lookup_oracle(
  folders : Array[OracleLkFolder],
  versions : Array[OracleLkVersion],
  nodes : Array[OracleLkNode],
  inject_decimal_double_trunc~ : Bool = false,
) -> (Map[String, OracleLkNodeExpected], Map[String, OracleLkFolderExpected]) {
  let node_exp : Map[String, OracleLkNodeExpected] = Map([])
  for n in nodes {
    // 1. PK lookup: version_id -> id
    let mut matched_pk : OracleLkVersion? = None
    match n.version_id {
      Some(vid) =>
        for v in versions {
          if v.id == vid {
            matched_pk = Some(v)
            break
          }
        }
      None => ()
    }
    let ver_title : @driver.SqlValue = match matched_pk {
      Some(v) =>
        match v.title {
          Some(t) => @driver.SqlValue::Text(t)
          None => @driver.SqlValue::Text("UNTITLED")
        }
      None => @driver.SqlValue::Text("UNTITLED")
    }
    let ver_size : @driver.SqlValue = match matched_pk {
      Some(v) =>
        match v.size_bytes {
          Some(sz) => @driver.SqlValue::Int(sz)
          None => @driver.SqlValue::Null
        }
      None => @driver.SqlValue::Null
    }
    let ver_price : @driver.SqlValue = match matched_pk {
      Some(v) =>
        match v.price {
          Some(p) =>
            if inject_decimal_double_trunc {
              let f = lk_dec_to_double(p)
              let truncated = @core.DecimalValue::from_string(f.to_string()) catch {
                _ => p
              }
              let rescaled = truncated.normalize().rescale(6) catch {
                  _ => truncated
                }
              @driver.SqlValue::Decimal(rescaled)
            } else {
              @driver.SqlValue::Decimal(p)
            }
          None => lk_dec_sql("0.000000")
        }
      None => lk_dec_sql("0.000000")
    }

    // 2. Non-PK sku lookup (deterministic id ASC tie-break)
    let mut matched_sku : OracleLkVersion? = None
    match n.sku_ptr {
      Some(sk) =>
        for v in versions {
          if v.sku == Some(sk) {
            match matched_sku {
              None => matched_sku = Some(v)
              Some(cur) =>
                if lk_compare_text(v.id, cur.id) < 0 {
                  matched_sku = Some(v)
                }
            }
          }
        }
      None => ()
    }
    let sku_title : @driver.SqlValue = match matched_sku {
      Some(v) =>
        match v.title {
          Some(t) => @driver.SqlValue::Text(t)
          None => @driver.SqlValue::Text("NO_SKU")
        }
      None => @driver.SqlValue::Text("NO_SKU")
    }

    // 3. Composite (tenant_id, sku_ptr) lookup (deterministic id ASC tie-break)
    let mut matched_scoped : OracleLkVersion? = None
    match (n.tenant_id, n.sku_ptr) {
      (Some(tid), Some(sk)) =>
        for v in versions {
          if v.tenant_id == Some(tid) && v.sku == Some(sk) {
            match matched_scoped {
              None => matched_scoped = Some(v)
              Some(cur) =>
                if lk_compare_text(v.id, cur.id) < 0 {
                  matched_scoped = Some(v)
                }
            }
          }
        }
      _ => ()
    }
    let scoped_price : @driver.SqlValue = match matched_scoped {
      Some(v) =>
        match v.price {
          Some(p) => @driver.SqlValue::Decimal(p)
          None => lk_dec_sql("-1.000000")
        }
      None => lk_dec_sql("-1.000000")
    }

    node_exp.set(n.id, {
      ver_title,
      ver_size,
      ver_price,
      sku_title,
      scoped_price,
    })
  }

  // Downstream Folder aggregations over Lookup-derived OrNode columns
  let folder_exp : Map[String, OracleLkFolderExpected] = Map([])
  for f in folders {
    let mut sum_price = lk_dec("0.000000")
    let mut max_size : Int64? = None
    for n in nodes {
      if n.folder_id == Some(f.id) {
        let ne = node_exp.get(n.id).unwrap()
        match ne.ver_price {
          @driver.SqlValue::Decimal(d) => sum_price = sum_price.add(d)
          _ => ()
        }
        match ne.ver_size {
          @driver.SqlValue::Int(sz) =>
            match max_size {
              None => max_size = Some(sz)
              Some(cur) => if sz > cur { max_size = Some(sz) }
            }
          _ => ()
        }
      }
    }
    let sum_scaled = sum_price.normalize().rescale(6) catch { _ => sum_price }
    folder_exp.set(f.id, {
      total_ver_price: @driver.SqlValue::Decimal(sum_scaled),
      max_ver_size: match max_size {
        Some(m) => @driver.SqlValue::Int(m)
        None => @driver.SqlValue::Null
      },
    })
  }
  (node_exp, folder_exp)
}

///|
fn assert_lookup_oracle_matches(
  node_rows : Array[@storage.Record],
  folder_rows : Array[@storage.Record],
  node_exp : Map[String, OracleLkNodeExpected],
  folder_exp : Map[String, OracleLkFolderExpected],
  ctx_label : String,
) -> Unit raise Error {
  if node_rows.length() != node_exp.length() {
    fail(
      ctx_label +
      ": OrNode row count mismatch actual=" +
      node_rows.length().to_string() +
      " expected=" +
      node_exp.length().to_string(),
    )
  }
  for row in node_rows {
    let id = row.id().unwrap()
    let exp = match node_exp.get(id) {
      Some(e) => e
      None => fail(ctx_label + ": unexpected OrNode id=" + id)
    }
    let checks : Array[(String, @driver.SqlValue?, @driver.SqlValue)] = [
      ("ver_title", row.get("ver_title"), exp.ver_title),
      ("ver_size", row.get("ver_size"), exp.ver_size),
      ("ver_price", row.get("ver_price"), exp.ver_price),
      ("sku_title", row.get("sku_title"), exp.sku_title),
      ("scoped_price", row.get("scoped_price"), exp.scoped_price),
    ]
    for item in checks {
      let (col, actual, expected) = item
      if !comp_fuzz_sql_eq(actual, Some(expected)) {
        fail(
          ctx_label +
          " OrNode[" +
          id +
          "]." +
          col +
          " mismatch actual=" +
          comp_fuzz_sql_fmt(actual) +
          " expected=" +
          comp_fuzz_sql_fmt(Some(expected)),
        )
      }
    }
  }
  if folder_rows.length() != folder_exp.length() {
    fail(
      ctx_label +
      ": OrFolder row count mismatch actual=" +
      folder_rows.length().to_string() +
      " expected=" +
      folder_exp.length().to_string(),
    )
  }
  for row in folder_rows {
    let id = row.id().unwrap()
    let exp = match folder_exp.get(id) {
      Some(e) => e
      None => fail(ctx_label + ": unexpected OrFolder id=" + id)
    }
    if !comp_fuzz_sql_eq(row.get("total_ver_price"), Some(exp.total_ver_price)) {
      fail(
        ctx_label +
        " OrFolder[" +
        id +
        "].total_ver_price mismatch actual=" +
        comp_fuzz_sql_fmt(row.get("total_ver_price")) +
        " expected=" +
        comp_fuzz_sql_fmt(Some(exp.total_ver_price)),
      )
    }
    if !comp_fuzz_sql_eq(row.get("max_ver_size"), Some(exp.max_ver_size)) {
      fail(
        ctx_label +
        " OrFolder[" +
        id +
        "].max_ver_size mismatch actual=" +
        comp_fuzz_sql_fmt(row.get("max_ver_size")) +
        " expected=" +
        comp_fuzz_sql_fmt(Some(exp.max_ver_size)),
      )
    }
  }
}

///|
fn pick_opt_tenant(rng : CompFuzzRng) -> String? {
  let r = rng.next_int(3)
  if r == 0 {
    Some("T1")
  } else if r == 1 {
    Some("T2")
  } else {
    None
  }
}

///|
fn pick_opt_sku(rng : CompFuzzRng) -> String? {
  let r = rng.next_int(4)
  if r == 0 {
    Some("SKU-A")
  } else if r == 1 {
    Some("SKU-B")
  } else if r == 2 {
    Some("SKU-C")
  } else {
    None
  }
}

///|
fn pick_opt_title(rng : CompFuzzRng, step : Int32) -> String? {
  let r = rng.next_int(4)
  if r == 0 {
    None
  } else {
    Some("Title-" + r.to_string() + "-" + step.to_string())
  }
}

///|
fn pick_opt_size(rng : CompFuzzRng) -> Int64? {
  let r = rng.next_int(5)
  if r == 0 {
    None
  } else {
    Some((rng.next_int(50) * 10).to_int64())
  }
}

///|
fn pick_opt_price(rng : CompFuzzRng) -> @core.DecimalValue? {
  let r = rng.next_int(5)
  if r == 0 {
    None
  } else {
    let whole = rng.next_int(200)
    let frac = rng.next_int(999999)
    let f_str = frac.to_string()
    let pad = StringBuilder()
    for _i = f_str.length(); _i < 6; _i = _i + 1 {
      pad.write_char('0')
    }
    pad.write_string(f_str)
    Some(lk_dec(whole.to_string() + "." + pad.to_string()))
  }
}

///|
fn opt_text_sql(v : String?) -> @driver.SqlValue {
  match v {
    Some(s) => @driver.SqlValue::Text(s)
    None => @driver.SqlValue::Null
  }
}

///|
fn opt_int_sql(v : Int64?) -> @driver.SqlValue {
  match v {
    Some(i) => @driver.SqlValue::Int(i)
    None => @driver.SqlValue::Null
  }
}

///|
fn opt_dec_sql(v : @core.DecimalValue?) -> @driver.SqlValue {
  match v {
    Some(d) => @driver.SqlValue::Decimal(d)
    None => @driver.SqlValue::Null
  }
}

///|
async fn run_v2_lookup_oracle_seed(
  drv : &@driver.DatabaseDriver,
  seed : Int32,
  steps : Int32,
) -> Unit raise Error {
  let schema = build_v2_lookup_oracle_schema()
  let ctrl = @runtime.Controller::new(schema, drv)
  @computations.register_builtin_computations_on_controller(ctrl)
  ctrl.setup()

  let rng = CompFuzzRng::new(seed * 2654435 + 17)
  let folders : Array[OracleLkFolder] = []
  let versions : Array[OracleLkVersion] = []
  let nodes : Array[OracleLkNode] = []
  let mut ver_seq = 0
  let mut node_seq = 0

  // Seed 2 folders
  for i = 1; i <= 2; i = i + 1 {
    let fid = "f" + i.to_string()
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact("OrFolder", Map([("id", @driver.SqlValue::Text(fid))]))
    folders.push({ id: fid, })
  }

  for step = 1; step <= steps; step = step + 1 {
    let op = rng.next_int(100)
    if op < 22 || versions.length() == 0 {
      // Create OrVersion
      ver_seq = ver_seq + 1
      let vid = "v" + ver_seq.to_string()
      let tenant_id = pick_opt_tenant(rng)
      let sku = pick_opt_sku(rng)
      let title = pick_opt_title(rng, step)
      let size_bytes = pick_opt_size(rng)
      let price = pick_opt_price(rng)
      let memo = Some("m-" + step.to_string())
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "OrVersion",
          Map([
            ("id", @driver.SqlValue::Text(vid)),
            ("tenant_id", opt_text_sql(tenant_id)),
            ("sku", opt_text_sql(sku)),
            ("title", opt_text_sql(title)),
            ("size_bytes", opt_int_sql(size_bytes)),
            ("price", opt_dec_sql(price)),
            ("memo", opt_text_sql(memo)),
          ]),
        )
      versions.push({ id: vid, tenant_id, sku, title, size_bytes, price, memo, })
    } else if op < 44 || nodes.length() == 0 {
      // Create OrNode (pointing to existing version, missing version, or Null)
      node_seq = node_seq + 1
      let nid = "n" + node_seq.to_string()
      let folder_id : String? = if rng.next_int(4) == 0 {
        None
      } else {
        Some(folders[rng.next_int(folders.length())].id)
      }
      let tenant_id = pick_opt_tenant(rng)
      let ver_choice = rng.next_int(4)
      let version_id : String? = if ver_choice == 0 {
        None
      } else if ver_choice == 1 {
        Some("v_missing_" + step.to_string())
      } else {
        Some(versions[rng.next_int(versions.length())].id)
      }
      let sku_ptr = pick_opt_sku(rng)
      let note = Some("note-" + step.to_string())
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "OrNode",
          Map([
            ("id", @driver.SqlValue::Text(nid)),
            ("folder_id", opt_text_sql(folder_id)),
            ("tenant_id", opt_text_sql(tenant_id)),
            ("version_id", opt_text_sql(version_id)),
            ("sku_ptr", opt_text_sql(sku_ptr)),
            ("note", opt_text_sql(note)),
          ]),
        )
      nodes.push({ id: nid, folder_id, tenant_id, version_id, sku_ptr, note, })
    } else if op < 66 {
      // Update OrVersion (projected cols, target_key sku/tenant_id, or unrelated memo)
      let idx = rng.next_int(versions.length())
      let cur = versions[idx]
      let sub = rng.next_int(4)
      if sub == 0 {
        // Unrelated memo update
        let new_memo = Some("memo-u-" + step.to_string())
        let _ = ctrl
          .test_writer(@test_support.TestCap::mint())
          .update_fact(
            "OrVersion",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cur.id)),
            Map([("memo", opt_text_sql(new_memo))]),
          )
        versions[idx] = { ..cur, memo: new_memo, }
      } else if sub == 1 {
        // Migrate sku & tenant_id
        let new_sku = pick_opt_sku(rng)
        let new_tid = pick_opt_tenant(rng)
        let _ = ctrl
          .test_writer(@test_support.TestCap::mint())
          .update_fact(
            "OrVersion",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cur.id)),
            Map([
              ("sku", opt_text_sql(new_sku)),
              ("tenant_id", opt_text_sql(new_tid)),
            ]),
          )
        versions[idx] = { ..cur, sku: new_sku, tenant_id: new_tid, }
      } else {
        // Update projected fields (including setting some to Null)
        let new_title = pick_opt_title(rng, step)
        let new_size = pick_opt_size(rng)
        let new_price = pick_opt_price(rng)
        let _ = ctrl
          .test_writer(@test_support.TestCap::mint())
          .update_fact(
            "OrVersion",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cur.id)),
            Map([
              ("title", opt_text_sql(new_title)),
              ("size_bytes", opt_int_sql(new_size)),
              ("price", opt_dec_sql(new_price)),
            ]),
          )
        versions[idx] = {
          ..cur,
          title: new_title,
          size_bytes: new_size,
          price: new_price,
        }
      }
    } else if op < 86 {
      // Update OrNode (pointer switch, sku_ptr/tenant_id switch, folder migration, or unrelated note)
      let idx = rng.next_int(nodes.length())
      let cur = nodes[idx]
      let sub = rng.next_int(4)
      if sub == 0 {
        let new_note = Some("note-u-" + step.to_string())
        let _ = ctrl
          .test_writer(@test_support.TestCap::mint())
          .update_fact(
            "OrNode",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cur.id)),
            Map([("note", opt_text_sql(new_note))]),
          )
        nodes[idx] = { ..cur, note: new_note, }
      } else if sub == 1 {
        let vc = rng.next_int(4)
        let new_vid : String? = if vc == 0 {
          None
        } else if vc == 1 {
          Some("v_ghost")
        } else {
          Some(versions[rng.next_int(versions.length())].id)
        }
        let _ = ctrl
          .test_writer(@test_support.TestCap::mint())
          .update_fact(
            "OrNode",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cur.id)),
            Map([("version_id", opt_text_sql(new_vid))]),
          )
        nodes[idx] = { ..cur, version_id: new_vid, }
      } else if sub == 2 {
        let new_sku = pick_opt_sku(rng)
        let new_tid = pick_opt_tenant(rng)
        let _ = ctrl
          .test_writer(@test_support.TestCap::mint())
          .update_fact(
            "OrNode",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cur.id)),
            Map([
              ("sku_ptr", opt_text_sql(new_sku)),
              ("tenant_id", opt_text_sql(new_tid)),
            ]),
          )
        nodes[idx] = { ..cur, sku_ptr: new_sku, tenant_id: new_tid, }
      } else {
        let new_fid : String? = if rng.next_int(3) == 0 {
          None
        } else {
          Some(folders[rng.next_int(folders.length())].id)
        }
        let _ = ctrl
          .test_writer(@test_support.TestCap::mint())
          .update_fact(
            "OrNode",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cur.id)),
            Map([("folder_id", opt_text_sql(new_fid))]),
          )
        nodes[idx] = { ..cur, folder_id: new_fid, }
      }
    } else if op < 94 {
      // Delete OrVersion
      let idx = rng.next_int(versions.length())
      let victim = versions.remove(idx)
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .delete_fact(
          "OrVersion",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(victim.id)),
        )
    } else {
      // Delete OrNode
      let idx = rng.next_int(nodes.length())
      let victim = nodes.remove(idx)
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .delete_fact(
          "OrNode",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(victim.id)),
        )
    }

    let (node_exp, folder_exp) = eval_v2_lookup_oracle(folders, versions, nodes)
    let actual_nodes = ctrl.find_records("OrNode")
    let actual_folders = ctrl.find_records("OrFolder")
    assert_lookup_oracle_matches(
      actual_nodes,
      actual_folders,
      node_exp,
      folder_exp,
      "lookup-oracle seed=" + seed.to_string() + " step=" + step.to_string(),
    )
  }

  // Fresh empty DB from-scratch setup() reconciliation!
  let fresh_drv : &@driver.DatabaseDriver = (
    @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
  let fresh_storage = @storage.ERStorage::new(schema, @driver.Dialect::Sqlite)
  fresh_storage.setup(fresh_drv)
  let dummy_events : Array[@storage.RecordMutationEvent] = []
  for f in folders {
    let _ = fresh_storage.create(
      @kernel.Cap::mint(),
      fresh_drv,
      "OrFolder",
      Map([("id", @driver.SqlValue::Text(f.id))]),
      dummy_events,
    )
  }
  for v in versions {
    let _ = fresh_storage.create(
      @kernel.Cap::mint(),
      fresh_drv,
      "OrVersion",
      Map([
        ("id", @driver.SqlValue::Text(v.id)),
        ("tenant_id", opt_text_sql(v.tenant_id)),
        ("sku", opt_text_sql(v.sku)),
        ("title", opt_text_sql(v.title)),
        ("size_bytes", opt_int_sql(v.size_bytes)),
        ("price", opt_dec_sql(v.price)),
        ("memo", opt_text_sql(v.memo)),
      ]),
      dummy_events,
    )
  }
  for n in nodes {
    let _ = fresh_storage.create(
      @kernel.Cap::mint(),
      fresh_drv,
      "OrNode",
      Map([
        ("id", @driver.SqlValue::Text(n.id)),
        ("folder_id", opt_text_sql(n.folder_id)),
        ("tenant_id", opt_text_sql(n.tenant_id)),
        ("version_id", opt_text_sql(n.version_id)),
        ("sku_ptr", opt_text_sql(n.sku_ptr)),
        ("note", opt_text_sql(n.note)),
      ]),
      dummy_events,
    )
  }
  let fresh_ctrl = @runtime.Controller::new(schema, fresh_drv)
  @computations.register_builtin_computations_on_controller(fresh_ctrl)
  fresh_ctrl.setup()
  let (final_node_exp, final_folder_exp) = eval_v2_lookup_oracle(
    folders, versions, nodes,
  )
  assert_lookup_oracle_matches(
    fresh_ctrl.find_records("OrNode"),
    fresh_ctrl.find_records("OrFolder"),
    final_node_exp,
    final_folder_exp,
    "lookup-fresh-db seed=" + seed.to_string(),
  )
  fresh_drv.close()
}

///|
async test "v2 Lookup: independent full relational oracle + fresh-DB reconciliation (SQLite, 12 seeds x 40 steps)" {
  for seed = 1; seed <= 12; seed = seed + 1 {
    let drv : &@driver.DatabaseDriver = (
      @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
    run_v2_lookup_oracle_seed(drv, seed, 40)
    drv.close()
  }
}

///|
async test "v2 Lookup: independent full relational oracle + fresh-DB reconciliation (Postgres, 4 seeds x 35 steps)" {
  for i = 1; i <= 4; i = i + 1 {
    let seed = 200 + i
    @driver.with_isolated_pg_db("v2_lk_oracle_" + i.to_string(), async fn(pg) {
      let drv : &@driver.DatabaseDriver = (pg : &@driver.DatabaseDriver)
      run_v2_lookup_oracle_seed(drv, seed, 35)
    })
  }
}

///|
/// Bad-truth sensitivity self-check:
/// Proves the Lookup oracle and `CompSqlSpyDriver` immediately reject:
/// 1. Stale field bleed when pointer switches to a target with `NULL` column or `NULL` pointer;
/// 2. Spurious host `UPDATE` on historical unreferenced target mutation;
/// 3. `Decimal(18, 6)` precision truncation via IEEE 754 `Double`.
async test "v2 Lookup: bad-truth injection self-check (stale field bleed, historical target spurious UPDATE, Decimal Double truncation)" {
  // --- Fault 1: Stale field bleed on pointer switch / Null target field ---
  let folders : Array[OracleLkFolder] = [{ id: "f1", }]
  let versions : Array[OracleLkVersion] = [
    {
      id: "v2",
      tenant_id: Some("T1"),
      sku: Some("SKU-A"),
      title: None, // v2 has NULL title -> MUST overwrite old "V1 Title" with "UNTITLED"
      size_bytes: Some(200L),
      price: Some(lk_dec("999999999999.000001")),
      memo: None,
    },
  ]
  let nodes : Array[OracleLkNode] = [
    {
      id: "n1",
      folder_id: Some("f1"),
      tenant_id: Some("T1"),
      version_id: Some("v2"),
      sku_ptr: Some("SKU-A"),
      note: None,
    },
  ]
  let (node_exp, folder_exp) = eval_v2_lookup_oracle(folders, versions, nodes)
  let stale_node_rows : Array[@storage.Record] = [
    @storage.Record::new(
      fields=Map([
        ("id", @driver.SqlValue::Text("n1")),
        // Fault: stale "V1 Title" left behind instead of "UNTITLED"
        ("ver_title", @driver.SqlValue::Text("V1 Title")),
        ("ver_size", @driver.SqlValue::Int(200L)),
        ("ver_price", lk_dec_sql("999999999999.000001")),
        ("sku_title", @driver.SqlValue::Text("NO_SKU")),
        ("scoped_price", lk_dec_sql("999999999999.000001")),
      ]),
    ),
  ]
  let clean_folder_rows : Array[@storage.Record] = [
    @storage.Record::new(
      fields=Map([
        ("id", @driver.SqlValue::Text("f1")),
        ("total_ver_price", lk_dec_sql("999999999999.000001")),
        ("max_ver_size", @driver.SqlValue::Int(200L)),
      ]),
    ),
  ]
  let mut caught_stale = false
  assert_lookup_oracle_matches(
    stale_node_rows, clean_folder_rows, node_exp, folder_exp, "fault-stale-bleed",
  ) catch {
    _ => caught_stale = true
  }
  assert_true(caught_stale)

  // Clean row restores green
  let clean_node_rows : Array[@storage.Record] = [
    @storage.Record::new(
      fields=Map([
        ("id", @driver.SqlValue::Text("n1")),
        ("ver_title", @driver.SqlValue::Text("UNTITLED")),
        ("ver_size", @driver.SqlValue::Int(200L)),
        ("ver_price", lk_dec_sql("999999999999.000001")),
        ("sku_title", @driver.SqlValue::Text("NO_SKU")),
        ("scoped_price", lk_dec_sql("999999999999.000001")),
      ]),
    ),
  ]
  assert_lookup_oracle_matches(
    clean_node_rows, clean_folder_rows, node_exp, folder_exp, "clean-restored",
  )

  // --- Fault 2: Spurious host UPDATE on historical unreferenced target mutation ---
  let raw : &@driver.DatabaseDriver = (
    @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
  let spy = CompSqlSpyDriver::new(raw)
  let drv : &@driver.DatabaseDriver = (spy : &@driver.DatabaseDriver)
  let schema = build_v2_lookup_spy_schema()
  let ctrl = @runtime.Controller::new(schema, drv)
  @computations.register_builtin_computations_on_controller(ctrl)
  ctrl.setup()
  let v_hist = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("DriveVersion", Map([("title", @driver.SqlValue::Text("V1"))]))
  let v_curr = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("DriveVersion", Map([("title", @driver.SqlValue::Text("V2"))]))
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "DriveNode",
      Map([("current_version_id", @driver.SqlValue::Text(v_curr.id().unwrap()))]),
    )
  spy.reset()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "DriveVersion",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(v_hist.id().unwrap())),
      Map([("title", @driver.SqlValue::Text("V1-edited"))]),
    )
  // Real LookupHandle: strictly 0 DriveNode UPDATEs
  assert_eq(spy.count_updates_on("DriveNode"), 0)
  // Inject spurious host UPDATE (simulating naive scan/write on historical target)
  spy.entries.push({
    sql: "UPDATE \"DriveNode\" SET \"resolved_title\" = ? WHERE \"id\" = ?",
    in_tx: true,
  })
  assert_true(spy.count_updates_on("DriveNode") > 0)
  drv.close()

  // --- Fault 3: Decimal(18, 6) Double truncation ---
  let (trunc_node_exp, _) = eval_v2_lookup_oracle(
    folders,
    versions,
    nodes,
    inject_decimal_double_trunc=true,
  )
  let trunc_val = trunc_node_exp.get("n1").unwrap().ver_price
  assert_true(trunc_val != lk_dec_sql("999999999999.000001"))
  let trunc_node_rows : Array[@storage.Record] = [
    @storage.Record::new(
      fields=Map([
        ("id", @driver.SqlValue::Text("n1")),
        ("ver_title", @driver.SqlValue::Text("UNTITLED")),
        ("ver_size", @driver.SqlValue::Int(200L)),
        ("ver_price", trunc_val),
        ("sku_title", @driver.SqlValue::Text("NO_SKU")),
        ("scoped_price", lk_dec_sql("999999999999.000001")),
      ]),
    ),
  ]
  let mut caught_dec = false
  assert_lookup_oracle_matches(
    trunc_node_rows, clean_folder_rows, node_exp, folder_exp, "fault-dec-trunc",
  ) catch {
    _ => caught_dec = true
  }
  assert_true(caught_dec)
}

///|
/// Verifies `Controller::dispatch` end-to-end with `LookupHandle`:
/// - Pass 5 automatically synthesized the `host(pointer_property)` reverse index;
/// - Pass 6 statically inferred `ReadCommitted` isolation (no Serializable escalation);
/// - A 4-column pointer switch emits EXACTLY 1 consolidated multi-column `RecordPatch`
///   `RecordMutationEvent` (zero torn half-updated rows visible to downstream observers).
async test "v2 Lookup: Controller::dispatch consolidated single RecordPatch event, Pass 5 host(ptr_key) index & Pass 6 ReadCommitted (SQLite & Postgres)" {
  let version = @core.Entity::new("DispVer", properties=[
    @core.Property::string("title", nullable=true),
    @core.Property::int("size_bytes", nullable=true),
    @core.Property::decimal("cost_usd", precision=18, scale=6, nullable=true),
    @core.Property::boolean("encrypted", nullable=true),
  ])
  let node = @core.Entity::new("DispNode", properties=[
    @core.Property::string("ver_id", nullable=true),
    @core.Property::string("resolved_title", nullable=true),
    @core.Property::int("resolved_size", nullable=true),
    @core.Property::decimal(
      "resolved_cost",
      precision=18,
      scale=6,
      nullable=true,
    ),
    @core.Property::boolean("resolved_encrypted", nullable=true),
  ])
  let inter_switch = @core.Interaction::new(
    name="switch_node_version",
    action=@core.Action::new(
      "switch_node_version",
      kind=@core.ActionKind::Update,
    ),
    visibility=@core.InteractionVisibility::Public,
  )
  let m = @core.SchemaModule::new(
    "lk_disp_mod",
    entities=[version, node],
    interactions=[inter_switch],
    computation_bindings=[
      @core.ComputationBinding::new(
        id=Some("disp_node_lookup"),
        target=@core.BindingTarget::Properties(record="DispNode", properties=[
          "resolved_title", "resolved_size", "resolved_cost", "resolved_encrypted",
        ]),
        spec=@core.ComputationSpec::Lookup(
          @core.LookupSpec::new(
            pointer_property="ver_id",
            target_entity="DispVer",
            projections=[
              @core.LookupProjectionField::new(
                host_property="resolved_title",
                target_property="title",
                default_value=Some(Json::string("UNTITLED")),
              ),
              @core.LookupProjectionField::new(
                host_property="resolved_size",
                target_property="size_bytes",
              ),
              @core.LookupProjectionField::new(
                host_property="resolved_cost",
                target_property="cost_usd",
                default_value=Some(Json::string("0.000000")),
              ),
              @core.LookupProjectionField::new(
                host_property="resolved_encrypted",
                target_property="encrypted",
                default_value=Some(Json::boolean(false)),
              ),
            ],
          ),
        ),
      ),
    ],
  )
  let schema = @core.Schema::compile([m])
  // Pass 5 synthesized reverse index on DispNode(ver_id)
  let mut has_ptr_idx = false
  for idx in schema.plan().inferred_indexes_for("DispNode") {
    if idx.index.columns.length() == 1 && idx.index.columns[0] == "ver_id" {
      has_ptr_idx = true
      break
    }
  }
  assert_true(has_ptr_idx)

  let run_case = async fn(drv : &@driver.DatabaseDriver) -> Unit raise Error {
    let ctrl = @runtime.Controller::new(schema, drv)
    @computations.register_builtin_computations_on_controller(ctrl)
    ctrl.setup()
    ctrl.register_action("switch_node_version", async fn(wctx, ictx) {
      let nid = match ictx.payload.get("node_id") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => ""
      }
      let vid : @driver.SqlValue = match ictx.payload.get("ver_id") {
        Some(v) => v
        None => @driver.SqlValue::Null
      }
      let _ = wctx.update_fact(
        "DispNode",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(nid)),
        Map([("ver_id", vid)]),
      )
    })
    let v1 = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "DispVer",
        Map([
          ("title", @driver.SqlValue::Text("V1")),
          ("size_bytes", @driver.SqlValue::Int(10L)),
          ("cost_usd", lk_dec_sql("1.111111")),
          ("encrypted", @driver.SqlValue::Bool(true)),
        ]),
      )
    let v2 = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "DispVer",
        Map([
          ("title", @driver.SqlValue::Null),
          ("size_bytes", @driver.SqlValue::Int(20L)),
          ("cost_usd", lk_dec_sql("2.222222")),
          ("encrypted", @driver.SqlValue::Bool(false)),
        ]),
      )
    let n = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "DispNode",
        Map([("ver_id", @driver.SqlValue::Text(v1.id().unwrap()))]),
      )
    let nid = n.id().unwrap()
    let res = ctrl.dispatch(
      "switch_node_version",
      @runtime.InteractionContext::new(
        payload=Map([
          ("node_id", @driver.SqlValue::Text(nid)),
          ("ver_id", @driver.SqlValue::Text(v2.id().unwrap())),
        ]),
      ),
    )
    assert_eq(res.isolation, @driver.IsolationLevel::ReadCommitted)
    // Count DispNode Update events: exact 1 pointer update + exact 1 consolidated 4-column RecordPatch!
    let node_updates : Array[@storage.RecordMutationEvent] = []
    for ev in res.mutations {
      if ev.record_name == "DispNode" &&
        ev.kind == @core.MutationEventKind::Update {
        node_updates.push(ev)
      }
    }
    assert_eq(node_updates.length(), 2)
    let patch_ev = node_updates[1]
    assert_true(patch_ev.changed_keys.contains("resolved_title"))
    assert_true(patch_ev.changed_keys.contains("resolved_size"))
    assert_true(patch_ev.changed_keys.contains("resolved_cost"))
    assert_true(patch_ev.changed_keys.contains("resolved_encrypted"))
    let final_rec = patch_ev.record.unwrap()
    assert_eq(
      final_rec.get("resolved_title"),
      Some(@driver.SqlValue::Text("UNTITLED")),
    )
    assert_eq(final_rec.get("resolved_size"), Some(@driver.SqlValue::Int(20L)))
    assert_eq(final_rec.get("resolved_cost"), Some(lk_dec_sql("2.222222")))
    assert_eq(
      final_rec.get("resolved_encrypted"),
      Some(@driver.SqlValue::Bool(false)),
    )
  }

  let drv_sq : &@driver.DatabaseDriver = (
    @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
  run_case(drv_sq)
  drv_sq.close()

  @driver.with_isolated_pg_db("v2_lookup_dispatch", async fn(pg) {
    let drv_pg : &@driver.DatabaseDriver = (pg : &@driver.DatabaseDriver)
    run_case(drv_pg)
  })
}
