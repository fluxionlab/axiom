///|
/// Axiom v2 KeyedProjection contracts:
/// - Factory registration: `"KeyedProjection"` factory registration (binding-aware & legacy) and
///   `ComputationCallbacks::register_keyed_projection`, supporting `ComputationTarget::Entity`
///   and `ComputationTarget::Relation`, plus direct `KeyedProjectionHandle::new`.
/// - Natural-key projection:
///   - Natural-key atomic upsert (`upsert_by_key_in_tx` backed by `idx_kp_*` unique index)
///     with strict PK `id` stability (and relation `link_id` stability) on in-place content
///     updates, and 0 writes / 0 events when normalized fields are unchanged;
///   - Bounded in-tx retry (`<= 4`) & `RuntimeError::RetryableWriteConflict` escalation for
///     PG `READ COMMITTED` concurrent-delete `StorageError::InvalidRecord` race;
///   - Multi-source fan-in (`sources` + `match_exp` + `attribute_query` + `data_deps`),
///     same-table siblings, 1-to-many & 0-output projections, natural-key migration `k1 -> k2`,
///     exact `Decimal(18, 6)` precision without `Double` truncation;
///   - Multiplicity-safe withdrawal: PG `FOR UPDATE` row lock on target row, strictly 0 `DELETE`
///     when multiplicity > 0 (refreshes in place with surviving contributor preserving PK `id`),
///     deletes ONLY when verified multiplicity reaches 0;
///   - Idempotent `setup()` (`compute_full`) with orphan cleanup and multi-level DAG cascades
///     (`KeyedProjection` -> downstream `Keyed GroupBy` `Summation`/`Max` + `Lookup`);
/// - Differential oracle: Independent full relational evaluation oracle + fresh-DB `setup()`
///   reconciliation + `CompSqlSpyDriver` white-box SQL assertions + bad-truth injection
///   self-check across SQLite and real PostgreSQL (`127.0.0.1:55439`).

///|
fn kp_dec(s : String) -> @core.DecimalValue {
  @core.DecimalValue::from_string(s) catch {
    _ => abort("invalid decimal literal: " + s)
  }
}

///|
fn kp_dec_sql(s : String) -> @driver.SqlValue {
  @driver.SqlValue::Decimal(kp_dec(s))
}

///|
fn kp_dec_to_double(d : @core.DecimalValue) -> Double {
  let parsed = @json.parse(d.to_string()) catch { _ => return 0.0 }
  match parsed {
    Number(n, ..) => n
    _ => 0.0
  }
}

///|
fn kp_pad_left(s : String, width : Int32, ch : Char) -> String {
  let buf = StringBuilder()
  let mut need = width - s.length()
  while need > 0 {
    buf.write_char(ch)
    need = need - 1
  }
  buf.write_string(s)
  buf.to_string()
}

///|
/// Fault-injecting driver wrapper that simulates PostgreSQL `READ COMMITTED`
/// `upsert_by_key_in_tx` concurrent-delete races on `target_table`:
/// for the first `fail_inserts` `INSERT INTO "<target_table>" ... ON CONFLICT` statements,
/// returns empty rows (simulating a conflicting tuple deleted concurrently before re-select)
/// without actually inserting, so `upsert_by_key_in_tx` hits `InvalidRecord` and exercises
/// `KeyedProjectionHandle`'s real bounded in-tx retry & `RetryableWriteConflict` escalation!
priv struct KpRaceInjectTx {
  inner : &@driver.TransactionConn
  target_table : String
  remaining_faults : Ref[Int32]
  injected_count : Ref[Int32]
}

///|
impl @driver.TransactionConn for KpRaceInjectTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for KpRaceInjectTx with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for KpRaceInjectTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for KpRaceInjectTx with fn query(self, sql, params) {
  let prefix = "INSERT INTO \"" + self.target_table + "\""
  if sql.trim().to_owned().has_prefix(prefix) &&
    sql.contains("ON CONFLICT") &&
    self.remaining_faults.val > 0 {
    self.remaining_faults.val = self.remaining_faults.val - 1
    self.injected_count.val = self.injected_count.val + 1
    return []
  }
  self.inner.query(sql, params)
}

///|
impl @driver.TransactionConn for KpRaceInjectTx with fn execute(
  self,
  sql,
  params,
) {
  self.inner.execute(sql, params)
}

///|
impl @driver.TransactionConn for KpRaceInjectTx with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for KpRaceInjectTx with fn release_savepoint(
  self,
  name,
) {
  self.inner.release_savepoint(name)
}

///|
impl @driver.TransactionConn for KpRaceInjectTx with fn rollback_to_savepoint(
  self,
  name,
) {
  self.inner.rollback_to_savepoint(name)
}

///|
priv struct KpRaceInjectDriver {
  inner : &@driver.DatabaseDriver
  target_table : String
  remaining_faults : Ref[Int32]
  injected_count : Ref[Int32]
}

///|
impl @driver.DatabaseDriver for KpRaceInjectDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for KpRaceInjectDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for KpRaceInjectDriver with fn query(
  self,
  sql,
  params,
) {
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for KpRaceInjectDriver with fn execute(
  self,
  sql,
  params,
) {
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for KpRaceInjectDriver with fn begin_transaction(
  self,
  isolation,
) {
  let tx = self.inner.begin_transaction(isolation)
  let wrapped : KpRaceInjectTx = {
    inner: tx,
    target_table: self.target_table,
    remaining_faults: self.remaining_faults,
    injected_count: self.injected_count,
  }
  (wrapped : &@driver.TransactionConn)
}

///|
impl @driver.DatabaseDriver for KpRaceInjectDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for KpRaceInjectDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for KpRaceInjectDriver with fn close(self) {
  self.inner.close()
}

///|
impl @driver.DatabaseDriver for KpRaceInjectDriver with fn try_acquire_advisory_lock(
  self,
  key,
) {
  self.inner.try_acquire_advisory_lock(key)
}

///|
fn build_v2_kp_entity_schema() -> @core.Schema raise Error {
  let order_line = @core.Entity::new("KpOrderLine", properties=[
    @core.Property::string("tenant_id"),
    @core.Property::string("sku"),
    @core.Property::string("secondary_sku", nullable=true),
    @core.Property::string("status"),
    @core.Property::string("label"),
    @core.Property::decimal("unit_price", precision=18, scale=6),
    @core.Property::int("priority"),
    @core.Property::string("internal_note", nullable=true),
  ])
  let manual_adj = @core.Entity::new("KpManualAdj", properties=[
    @core.Property::string("tenant_id"),
    @core.Property::string("sku"),
    @core.Property::string("label"),
    @core.Property::decimal("unit_price", precision=18, scale=6),
    @core.Property::int("priority"),
  ])
  let catalog_slot = @core.Entity::new("KpCatalogSlot", properties=[
    @core.Property::string("tenant_id"),
    @core.Property::string("sku"),
    @core.Property::string("label"),
    @core.Property::decimal("unit_price", precision=18, scale=6),
    @core.Property::int("priority"),
    @core.Property::string("origin_tag", nullable=true),
  ])
  let base_mod = @core.SchemaModule::new("kp_ent_base", entities=[
    order_line, manual_adj, catalog_slot,
  ])
  let rules_mod = @core.SchemaModule::new("kp_ent_rules", computation_bindings=[
    @core.ComputationBinding::new(
      id=Some("kp_catalog_slot_view"),
      target=@core.BindingTarget::Entity("KpCatalogSlot"),
      spec=@core.ComputationSpec::KeyedProjection(
        @core.KeyedProjectionSpec::new(
          sources=[
            @core.KeyedProjectionSourceSpec::new(
              alias_name="orders",
              record_name="KpOrderLine",
              attribute_query=[
                "tenant_id", "sku", "secondary_sku", "status", "label", "unit_price",
                "priority",
              ],
              match_exp=Some(
                @core.BoolExp::atom(
                  "status",
                  @core.MatchOp::eq(Json::string("active")),
                ),
              ),
            ),
            @core.KeyedProjectionSourceSpec::new(
              alias_name="manual",
              record_name="KpManualAdj",
              attribute_query=[
                "tenant_id", "sku", "label", "unit_price", "priority",
              ],
            ),
          ],
          key_properties=["tenant_id", "sku"],
          callback_name="project_catalog_slot",
        ),
      ),
    ),
  ])
  @core.Schema::compile([base_mod, rules_mod])
}

///|
fn register_v2_kp_entity_callbacks() -> @computations.ComputationCallbacks {
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_keyed_projection("project_catalog_slot", fn(
    _ctx,
    alias_name,
    rec,
    _deps,
  ) {
    let tenant = match rec.get("tenant_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => return []
    }
    let sku = match rec.get("sku") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => return []
    }
    if sku == "SKIP" {
      return []
    }
    let label = match rec.get("label") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let price = rec.get("unit_price").unwrap_or(kp_dec_sql("0.000000"))
    let prio = rec.get("priority").unwrap_or(@driver.SqlValue::Int(0L))
    let out : Array[@computations.TransformRowOutput] = [
      @computations.TransformRowOutput::entity(
        Map([
          ("tenant_id", @driver.SqlValue::Text(tenant)),
          ("sku", @driver.SqlValue::Text(sku)),
          ("label", @driver.SqlValue::Text(label)),
          ("unit_price", price),
          ("priority", prio),
          ("origin_tag", @driver.SqlValue::Text(alias_name)),
        ]),
      ),
    ]
    if alias_name == "orders" {
      match rec.get("secondary_sku") {
        Some(@driver.SqlValue::Text(sec)) if sec.length() > 0 =>
          out.push(
            @computations.TransformRowOutput::entity(
              Map([
                ("tenant_id", @driver.SqlValue::Text(tenant)),
                ("sku", @driver.SqlValue::Text(sec)),
                ("label", @driver.SqlValue::Text(label + ":sec")),
                ("unit_price", price),
                ("priority", prio),
                ("origin_tag", @driver.SqlValue::Text("orders_sec")),
              ]),
            ),
          )
        _ => ()
      }
    }
    out
  })
  cbs
}

///|
async test "v2 KeyedProjection: factory registration, error guards & real upsert concurrent-delete race retry/escalation" {
  let schema = build_v2_kp_entity_schema()
  let cbs = register_v2_kp_entity_callbacks()
  let tracer = @computations.ExecutionTraceBook::new()

  // 1. Registry + Controller registration resolves "KeyedProjection" cleanly
  let reg = @computations.builtin_computation_registry(
    schema,
    tracer=Some(tracer),
    callbacks=Some(cbs),
  )
  let handles = reg.resolve_schema_handles(schema)
  assert_eq(handles.length(), 1)
  assert_eq(handles[0].id(), "kp_catalog_slot_view")
  assert_eq(
    handles[0].target(),
    @runtime.ComputationTarget::Entity("KpCatalogSlot"),
  )
  assert_eq(handles[0].kind(), @runtime.ComputationKind::DataBased)

  // 2. Direct binding builder & legacy spec builder
  let binding = schema.resolved_bindings()[0]
  let h_bind = @computations.build_computation_handle_from_binding(
    "kp_b",
    @runtime.ComputationTarget::Entity("KpCatalogSlot"),
    binding,
    schema=Some(schema),
    callbacks=Some(cbs),
  )
  assert_eq(h_bind.id(), "kp_b")
  let h_legacy = @computations.build_computation_handle(
    "kp_l",
    @runtime.ComputationTarget::Entity("KpCatalogSlot"),
    binding.spec,
    schema=Some(schema),
    callbacks=Some(cbs),
  )
  assert_eq(h_legacy.id(), "kp_l")

  // 3. Unregistered callback fails cleanly with ComputationFailed
  let raw : &@driver.DatabaseDriver = (
    @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
  let ctrl_missing_cb = @runtime.Controller::new(schema, raw)
  @computations.register_builtin_computations_on_controller(ctrl_missing_cb)
  let missing_err : @runtime.RuntimeError? = try {
    ctrl_missing_cb.setup()
    let _ = ctrl_missing_cb
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "KpOrderLine",
        Map([
          ("tenant_id", @driver.SqlValue::Text("t1")),
          ("sku", @driver.SqlValue::Text("A")),
          ("status", @driver.SqlValue::Text("active")),
          ("label", @driver.SqlValue::Text("x")),
          ("unit_price", kp_dec_sql("1.000000")),
          ("priority", @driver.SqlValue::Int(1L)),
        ]),
      )
    None
  } catch {
    err => Some(err)
  }
  match missing_err {
    Some(@runtime.RuntimeError::ComputationFailed(message~, ..)) =>
      assert_true(message.contains("unregistered KeyedProjection callback"))
    _ => fail("expected ComputationFailed for missing callback")
  }

  // 4. Missing/null natural key property fails cleanly with ComputationFailed
  let bad_cbs = @computations.ComputationCallbacks::new()
  bad_cbs.register_keyed_projection("project_catalog_slot", fn(
    _ctx,
    _alias,
    _rec,
    _deps,
  ) {
    [
      @computations.TransformRowOutput::entity(
        Map([
          ("tenant_id", @driver.SqlValue::Text("t1")),
          ("sku", @driver.SqlValue::Null),
          ("label", @driver.SqlValue::Text("bad")),
          ("unit_price", kp_dec_sql("1.000000")),
          ("priority", @driver.SqlValue::Int(1L)),
        ]),
      ),
    ]
  })
  let raw2 : &@driver.DatabaseDriver = (
    @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
  let ctrl_bad = @runtime.Controller::new(schema, raw2)
  @computations.register_builtin_computations_on_controller(
    ctrl_bad,
    callbacks=Some(bad_cbs),
  )
  ctrl_bad.setup()
  let null_key_err : @runtime.RuntimeError? = try {
    let _ = ctrl_bad
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "KpOrderLine",
        Map([
          ("tenant_id", @driver.SqlValue::Text("t1")),
          ("sku", @driver.SqlValue::Text("A")),
          ("status", @driver.SqlValue::Text("active")),
          ("label", @driver.SqlValue::Text("x")),
          ("unit_price", kp_dec_sql("1.000000")),
          ("priority", @driver.SqlValue::Int(1L)),
        ]),
      )
    None
  } catch {
    err => Some(err)
  }
  match null_key_err {
    Some(@runtime.RuntimeError::ComputationFailed(message~, ..)) =>
      assert_true(
        message.contains("missing non-null natural key property 'sku'"),
      )
    _ => fail("expected ComputationFailed for null natural key")
  }

  // 5. Mismatched RelationLink output on Entity target fails cleanly
  let wrong_kind_cbs = @computations.ComputationCallbacks::new()
  wrong_kind_cbs.register_keyed_projection("project_catalog_slot", fn(
    _ctx,
    _alias,
    _rec,
    _deps,
  ) {
    [@computations.TransformRowOutput::relation(source_id="a", target_id="b")]
  })
  let raw3 : &@driver.DatabaseDriver = (
    @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
  let ctrl_wrong = @runtime.Controller::new(schema, raw3)
  @computations.register_builtin_computations_on_controller(
    ctrl_wrong,
    callbacks=Some(wrong_kind_cbs),
  )
  ctrl_wrong.setup()
  let wrong_err : @runtime.RuntimeError? = try {
    let _ = ctrl_wrong
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "KpOrderLine",
        Map([
          ("tenant_id", @driver.SqlValue::Text("t1")),
          ("sku", @driver.SqlValue::Text("A")),
          ("status", @driver.SqlValue::Text("active")),
          ("label", @driver.SqlValue::Text("x")),
          ("unit_price", kp_dec_sql("1.000000")),
          ("priority", @driver.SqlValue::Int(1L)),
        ]),
      )
    None
  } catch {
    err => Some(err)
  }
  match wrong_err {
    Some(@runtime.RuntimeError::ComputationFailed(message~, ..)) =>
      assert_true(message.contains("received RelationLink output"))
    _ => fail("expected ComputationFailed for RelationLink on Entity")
  }

  // 6. Invalid target scope (Global) raises Unsupported
  let kp_spec = match binding.spec {
    @core.ComputationSpec::KeyedProjection(kp) => kp
    _ => fail("expected KeyedProjection spec")
  }
  let bad_target_handle = @computations.KeyedProjectionHandle::new(
    "kp_bad_target",
    @runtime.ComputationTarget::Global("bad"),
    kp_spec,
    schema=Some(schema),
    callbacks=Some(cbs),
  )
  let bad_h : &@runtime.ComputationHandle = (
    bad_target_handle : &@runtime.ComputationHandle)
  let unsup_err : Error? = try {
    let st = @storage.ERStorage::new(schema, @driver.Dialect::Sqlite)
    let _ = @driver.with_transaction(@kernel.Cap::mint(), raw, async fn(tx) {
      let ctx = @runtime.ComputationContext::new(
        @kernel.Cap::mint(),
        storage=st,
        tx~,
        now_ms=1000L,
      )
      let _ = bad_h.compute_full(ctx, None)
    })
    None
  } catch {
    err => Some(err)
  }
  match unsup_err {
    Some(@runtime.RuntimeError::Unsupported(_)) => ()
    _ => fail("expected Unsupported for Global target")
  }

  // 7. End-to-end fault injection of PG READ COMMITTED concurrent-delete race inside
  //    `ERStorage::upsert_by_key_in_tx`:
  //    (a) 2 transient faults recover within the same transaction (`<= 4` retries);
  //    (b) 5 consecutive faults exhaust bounded retries and escalate to `RetryableWriteConflict`!
  let raw_race : &@driver.DatabaseDriver = (
    @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
  let remaining_faults = Ref(2)
  let injected_count = Ref(0)
  let slot_tbl_name = @storage.EntityToTableMap::from_schema(schema)
    .get_entity("KpCatalogSlot")
    .unwrap().table_name
  let race_drv_impl : KpRaceInjectDriver = {
    inner: raw_race,
    target_table: slot_tbl_name,
    remaining_faults,
    injected_count,
  }
  let race_drv : &@driver.DatabaseDriver = (
    race_drv_impl : &@driver.DatabaseDriver)
  let ctrl_race = @runtime.Controller::new(schema, race_drv)
  @computations.register_builtin_computations_on_controller(
    ctrl_race,
    callbacks=Some(cbs),
  )
  ctrl_race.setup()
  let _ = ctrl_race
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "KpOrderLine",
      Map([
        ("id", @driver.SqlValue::Text("r1")),
        ("tenant_id", @driver.SqlValue::Text("t1")),
        ("sku", @driver.SqlValue::Text("RACE-OK")),
        ("status", @driver.SqlValue::Text("active")),
        ("label", @driver.SqlValue::Text("Recovered")),
        ("unit_price", kp_dec_sql("42.000000")),
        ("priority", @driver.SqlValue::Int(1L)),
      ]),
    )
  assert_eq(injected_count.val, 2)
  assert_eq(ctrl_race.find_records("KpCatalogSlot").length(), 1)

  // Now inject 5 consecutive faults (> 4 retries) directly through handle.compute_incremental:
  // MUST escalate to `RuntimeError::RetryableWriteConflict` (NOT `RuntimeError::Storage`)!
  remaining_faults.val = 5
  injected_count.val = 0
  let escalated_err : Error? = try {
    let _ = @driver.with_transaction(@kernel.Cap::mint(), race_drv, async fn(
      tx,
    ) {
      let ctx = @runtime.ComputationContext::new(
        @kernel.Cap::mint(),
        storage=ctrl_race.storage(@kernel.Cap::mint()),
        tx~,
        now_ms=2000L,
        active_owner=Some(@runtime.ComputationOwner::of_handle(h_bind)),
      )
      let evs : Array[@storage.RecordMutationEvent] = []
      let rec = ctrl_race
        .storage(@kernel.Cap::mint())
        .create_in_tx(
          @kernel.Cap::mint(),
          tx,
          "KpOrderLine",
          Map([
            ("id", @driver.SqlValue::Text("r2")),
            ("tenant_id", @driver.SqlValue::Text("t1")),
            ("sku", @driver.SqlValue::Text("RACE-EXHAUST")),
            ("status", @driver.SqlValue::Text("active")),
            ("label", @driver.SqlValue::Text("Fail")),
            ("unit_price", kp_dec_sql("1.000000")),
            ("priority", @driver.SqlValue::Int(1L)),
          ]),
          evs,
        ) catch {
          err => raise @runtime.RuntimeError::Storage(err)
        }
      ignore(rec)
      let _ = h_bind.compute_incremental(ctx, evs[0], None, None)
    })
    None
  } catch {
    err => Some(err)
  }
  assert_eq(injected_count.val, 5)
  match escalated_err {
    Some(@runtime.RuntimeError::RetryableWriteConflict(reason~)) =>
      assert_true(
        reason.contains(
          "upsert_by_key_in_tx conflict did not find existing record",
        ),
      )
    _ => fail("expected RetryableWriteConflict after 4 retries exhausted")
  }

  raw.close()
  raw2.close()
  raw3.close()
  raw_race.close()
}

///|
async fn run_v2_kp_entity_spy_contract(
  raw_driver : &@driver.DatabaseDriver,
  is_pg : Bool,
) -> Unit raise Error {
  let spy = CompSqlSpyDriver::new(raw_driver)
  let drv : &@driver.DatabaseDriver = (spy : &@driver.DatabaseDriver)
  let schema = build_v2_kp_entity_schema()
  let cbs = register_v2_kp_entity_callbacks()
  let tracer = @computations.ExecutionTraceBook::new()
  let ctrl = @runtime.Controller::new(schema, drv)
  @computations.register_builtin_computations_on_controller(
    ctrl,
    tracer=Some(tracer),
    callbacks=Some(cbs),
  )
  ctrl.setup()

  let slot_tbl = ctrl
    .storage(@kernel.Cap::mint())
    .table_map(@kernel.Cap::mint())
    .get_entity("KpCatalogSlot")
    .unwrap().table_name

  // 1. Non-matching source (`status = "draft"`) -> 0 target table SQL
  spy.reset()
  let o_draft = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "KpOrderLine",
      Map([
        ("id", @driver.SqlValue::Text("o0")),
        ("tenant_id", @driver.SqlValue::Text("t1")),
        ("sku", @driver.SqlValue::Text("SKU-1")),
        ("status", @driver.SqlValue::Text("draft")),
        ("label", @driver.SqlValue::Text("Draft")),
        ("unit_price", kp_dec_sql("10.000000")),
        ("priority", @driver.SqlValue::Int(1L)),
      ]),
    )
  assert_eq(spy.count_inserts_on(slot_tbl), 0)
  assert_eq(spy.count_updates_on(slot_tbl), 0)
  assert_eq(spy.count_deletes_on(slot_tbl), 0)
  assert_eq(ctrl.find_records("KpCatalogSlot").length(), 0)

  // 2. First matching source -> INSERT new natural key, capture stable PK id_0
  spy.reset()
  let o1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "KpOrderLine",
      Map([
        ("id", @driver.SqlValue::Text("o1")),
        ("tenant_id", @driver.SqlValue::Text("t1")),
        ("sku", @driver.SqlValue::Text("SKU-1")),
        ("status", @driver.SqlValue::Text("active")),
        ("label", @driver.SqlValue::Text("Alpha")),
        ("unit_price", kp_dec_sql("123456789012.345678")),
        ("priority", @driver.SqlValue::Int(10L)),
        ("internal_note", @driver.SqlValue::Text("n1")),
      ]),
    )
  assert_eq(spy.count_inserts_on(slot_tbl), 1)
  assert_eq(spy.count_deletes_on(slot_tbl), 0)
  let slots_1 = ctrl.find_records("KpCatalogSlot")
  assert_eq(slots_1.length(), 1)
  let pk_id_0 = slots_1[0].id().unwrap()
  assert_eq(slots_1[0].get("label"), Some(@driver.SqlValue::Text("Alpha")))
  assert_true(
    comp_fuzz_sql_eq(
      slots_1[0].get("unit_price"),
      Some(kp_dec_sql("123456789012.345678")),
    ),
  )

  // 3. Updating unwatched column (`internal_note`) -> 4D routing prunes with 0 target SQL!
  spy.reset()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "KpOrderLine",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o1.id().unwrap())),
      Map([("internal_note", @driver.SqlValue::Text("n2"))]),
    )
  assert_eq(spy.count_selects_on(slot_tbl), 0)
  assert_eq(spy.count_updates_on(slot_tbl), 0)
  assert_eq(spy.count_inserts_on(slot_tbl), 0)
  assert_eq(spy.count_deletes_on(slot_tbl), 0)

  // 4. Updating watched column to identical projected value -> 0 UPDATE / 0 INSERT / 0 DELETE
  spy.reset()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "KpOrderLine",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o1.id().unwrap())),
      Map([("label", @driver.SqlValue::Text("Alpha"))]),
    )
  assert_eq(spy.count_updates_on(slot_tbl), 0)
  assert_eq(spy.count_inserts_on(slot_tbl), 0)
  assert_eq(spy.count_deletes_on(slot_tbl), 0)

  // 5. In-place Decimal(18, 6) content update (ULP precision beyond float64) -> PK id strictly stable!
  spy.reset()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "KpOrderLine",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o1.id().unwrap())),
      Map([
        ("label", @driver.SqlValue::Text("Alpha-v2")),
        ("unit_price", kp_dec_sql("123456789012.345679")),
      ]),
    )
  assert_eq(spy.count_updates_on(slot_tbl), 1)
  assert_eq(spy.count_inserts_on(slot_tbl), 0)
  assert_eq(spy.count_deletes_on(slot_tbl), 0)
  if is_pg {
    assert_true(spy.count_for_update_on(slot_tbl) >= 1)
  }
  let slots_2 = ctrl.find_records("KpCatalogSlot")
  assert_eq(slots_2.length(), 1)
  assert_eq(slots_2[0].id().unwrap(), pk_id_0)
  assert_eq(slots_2[0].get("label"), Some(@driver.SqlValue::Text("Alpha-v2")))
  assert_true(
    comp_fuzz_sql_eq(
      slots_2[0].get("unit_price"),
      Some(kp_dec_sql("123456789012.345679")),
    ),
  )

  // 6. Same-table sibling fan-in (`o2` > `o1` by id): in-place update preserving PK id_0
  spy.reset()
  let o2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "KpOrderLine",
      Map([
        ("id", @driver.SqlValue::Text("o2")),
        ("tenant_id", @driver.SqlValue::Text("t1")),
        ("sku", @driver.SqlValue::Text("SKU-1")),
        ("status", @driver.SqlValue::Text("active")),
        ("label", @driver.SqlValue::Text("Beta")),
        ("unit_price", kp_dec_sql("200.500000")),
        ("priority", @driver.SqlValue::Int(20L)),
      ]),
    )
  assert_eq(spy.count_inserts_on(slot_tbl), 0)
  assert_eq(spy.count_deletes_on(slot_tbl), 0)
  assert_eq(spy.count_updates_on(slot_tbl), 1)
  if is_pg {
    assert_true(spy.count_for_update_on(slot_tbl) >= 1)
  }
  let slots_3 = ctrl.find_records("KpCatalogSlot")
  assert_eq(slots_3.length(), 1)
  assert_eq(slots_3[0].id().unwrap(), pk_id_0)
  assert_eq(slots_3[0].get("label"), Some(@driver.SqlValue::Text("Beta")))

  // 7. Multiplicity-safe sibling delete (`o2` deleted while `o1` still alive):
  //    MUST emit strictly 0 DELETE on KpCatalogSlot, lock FOR UPDATE on PG, preserve PK id_0,
  //    and refresh in place back to `o1`'s fields!
  spy.reset()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "KpOrderLine",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o2.id().unwrap())),
    )
  assert_eq(spy.count_deletes_on(slot_tbl), 0)
  assert_eq(spy.count_updates_on(slot_tbl), 1)
  if is_pg {
    assert_true(spy.count_for_update_on(slot_tbl) >= 1)
  }
  let slots_4 = ctrl.find_records("KpCatalogSlot")
  assert_eq(slots_4.length(), 1)
  assert_eq(slots_4[0].id().unwrap(), pk_id_0)
  assert_eq(slots_4[0].get("label"), Some(@driver.SqlValue::Text("Alpha-v2")))
  assert_true(
    comp_fuzz_sql_eq(
      slots_4[0].get("unit_price"),
      Some(kp_dec_sql("123456789012.345679")),
    ),
  )

  // 8. Cross-source multi-source fan-in (`KpManualAdj` has higher source precedence than `KpOrderLine`):
  spy.reset()
  let m1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "KpManualAdj",
      Map([
        ("id", @driver.SqlValue::Text("m1")),
        ("tenant_id", @driver.SqlValue::Text("t1")),
        ("sku", @driver.SqlValue::Text("SKU-1")),
        ("label", @driver.SqlValue::Text("ManualOverride")),
        ("unit_price", kp_dec_sql("999.123456")),
        ("priority", @driver.SqlValue::Int(99L)),
      ]),
    )
  assert_eq(spy.count_inserts_on(slot_tbl), 0)
  assert_eq(spy.count_deletes_on(slot_tbl), 0)
  assert_eq(spy.count_updates_on(slot_tbl), 1)
  let slots_5 = ctrl.find_records("KpCatalogSlot")
  assert_eq(slots_5.length(), 1)
  assert_eq(slots_5[0].id().unwrap(), pk_id_0)
  assert_eq(
    slots_5[0].get("label"),
    Some(@driver.SqlValue::Text("ManualOverride")),
  )
  assert_eq(
    slots_5[0].get("origin_tag"),
    Some(@driver.SqlValue::Text("manual")),
  )

  // 9. Delete lower-precedence source `o1` while `m1` still backs `(t1, SKU-1)`:
  //    Strictly 0 DELETE and 0 UPDATE (fields already match `m1`), PK id_0 preserved!
  spy.reset()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "KpOrderLine",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o1.id().unwrap())),
    )
  assert_eq(spy.count_deletes_on(slot_tbl), 0)
  assert_eq(spy.count_updates_on(slot_tbl), 0)
  if is_pg {
    assert_true(spy.count_for_update_on(slot_tbl) >= 1)
  }
  let slots_6 = ctrl.find_records("KpCatalogSlot")
  assert_eq(slots_6.length(), 1)
  assert_eq(slots_6[0].id().unwrap(), pk_id_0)
  assert_eq(
    slots_6[0].get("label"),
    Some(@driver.SqlValue::Text("ManualOverride")),
  )

  // 10. Activate `o_draft` -> `o_draft` joins `(t1, SKU-1)` behind `m1` (does NOT clobber `m1`!)
  spy.reset()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "KpOrderLine",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o_draft.id().unwrap())),
      Map([("status", @driver.SqlValue::Text("active"))]),
    )
  assert_eq(spy.count_deletes_on(slot_tbl), 0)
  assert_eq(spy.count_updates_on(slot_tbl), 0)
  let slots_7 = ctrl.find_records("KpCatalogSlot")
  assert_eq(slots_7.length(), 1)
  assert_eq(slots_7[0].id().unwrap(), pk_id_0)
  assert_eq(
    slots_7[0].get("label"),
    Some(@driver.SqlValue::Text("ManualOverride")),
  )

  // 11. Delete `m1` while `o_draft` is still active -> 0 DELETE, PK id_0 preserved,
  //     refreshes in place to `o_draft`'s values!
  spy.reset()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "KpManualAdj",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(m1.id().unwrap())),
    )
  assert_eq(spy.count_deletes_on(slot_tbl), 0)
  assert_eq(spy.count_updates_on(slot_tbl), 1)
  if is_pg {
    assert_true(spy.count_for_update_on(slot_tbl) >= 1)
  }
  let slots_8 = ctrl.find_records("KpCatalogSlot")
  assert_eq(slots_8.length(), 1)
  assert_eq(slots_8[0].id().unwrap(), pk_id_0)
  assert_eq(slots_8[0].get("label"), Some(@driver.SqlValue::Text("Draft")))
  assert_eq(
    slots_8[0].get("origin_tag"),
    Some(@driver.SqlValue::Text("orders")),
  )

  // 12. 1-to-many expansion + natural key migration + match_exp exit (multiplicity -> 0)
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "KpOrderLine",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o_draft.id().unwrap())),
      Map([("secondary_sku", @driver.SqlValue::Text("SKU-2"))]),
    )
  let slots_9 = ctrl.find_records("KpCatalogSlot")
  assert_eq(slots_9.length(), 2)
  let mut sku2_id = ""
  for r in slots_9 {
    if r.get("sku") == Some(@driver.SqlValue::Text("SKU-1")) {
      assert_eq(r.id().unwrap(), pk_id_0)
    } else if r.get("sku") == Some(@driver.SqlValue::Text("SKU-2")) {
      sku2_id = r.id().unwrap()
    }
  }
  assert_true(sku2_id.length() > 0)

  // Migrate primary key `SKU-1 -> SKU-3` while keeping `secondary_sku = SKU-2`:
  // `SKU-1` deleted (multiplicity 0), `SKU-2` preserved with identical PK `sku2_id`, `SKU-3` inserted!
  spy.reset()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "KpOrderLine",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o_draft.id().unwrap())),
      Map([("sku", @driver.SqlValue::Text("SKU-3"))]),
    )
  assert_eq(spy.count_deletes_on(slot_tbl), 1)
  assert_eq(spy.count_inserts_on(slot_tbl), 1)
  let slots_10 = ctrl.find_records("KpCatalogSlot")
  assert_eq(slots_10.length(), 2)
  let mut found_sku2 = false
  let mut found_sku3 = false
  for r in slots_10 {
    if r.get("sku") == Some(@driver.SqlValue::Text("SKU-2")) {
      assert_eq(r.id().unwrap(), sku2_id)
      found_sku2 = true
    } else if r.get("sku") == Some(@driver.SqlValue::Text("SKU-3")) {
      found_sku3 = true
    }
  }
  assert_true(found_sku2 && found_sku3)

  // Exit `match_exp` (`status = "cancelled"`) -> both `SKU-2` and `SKU-3` reach multiplicity 0 & deleted!
  spy.reset()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "KpOrderLine",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o_draft.id().unwrap())),
      Map([("status", @driver.SqlValue::Text("cancelled"))]),
    )
  assert_eq(spy.count_deletes_on(slot_tbl), 2)
  if is_pg {
    assert_true(spy.count_for_update_on(slot_tbl) >= 2)
  }
  assert_eq(ctrl.find_records("KpCatalogSlot").length(), 0)
}

///|
async test "v2 KeyedProjection SQLite: multi-source fan-in, stable PK id, 4D routing, multiplicity-safe withdrawal & SQL spy" {
  let raw : &@driver.DatabaseDriver = (
    @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
  run_v2_kp_entity_spy_contract(raw, false)
  raw.close()
}

///|
async test "v2 KeyedProjection PG: multi-source fan-in, stable PK id, FOR UPDATE locking, multiplicity-safe withdrawal & SQL spy" {
  @driver.with_isolated_pg_db("kp_entity_spy", async fn(pg) {
    run_v2_kp_entity_spy_contract(pg, true)
  })
}

///|
fn build_v2_kp_relation_and_cascade_schema() -> @core.Schema raise Error {
  let project = @core.Entity::new("KpProject", properties=[
    @core.Property::string("title"),
  ])
  let kp_member = @core.Entity::new("KpMember", properties=[
    @core.Property::string("name"),
  ])
  let assignment = @core.Entity::new("KpAssignment", properties=[
    @core.Property::string("project_id"),
    @core.Property::string("member_id"),
    @core.Property::string("role"),
    @core.Property::decimal("weight", precision=12, scale=4),
  ])
  let grant = @core.Entity::new("KpGrant", properties=[
    @core.Property::string("project_id"),
    @core.Property::string("member_id"),
    @core.Property::string("role"),
    @core.Property::decimal("weight", precision=12, scale=4),
  ])
  let proj_member_rel = @core.Relation::new(
    name=Some("KpProjectMember"),
    source="KpProject",
    source_property="members",
    target="KpMember",
    target_property="projects",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::string("role"),
      @core.Property::decimal("weight", precision=12, scale=4),
    ],
  )
  // Also test data_deps (`RecordDep` on `KpTaxConfig`) + downstream `Keyed GroupBy` Summation/Max + `Lookup`
  let tax_config = @core.Entity::new("KpTaxConfig", properties=[
    @core.Property::int("tax_bps"),
  ])
  let vendor = @core.Entity::new("KpVendor", properties=[
    @core.Property::string("vendor_name"),
  ])
  let org = @core.Entity::new("KpOrg", properties=[
    @core.Property::string("org_name"),
    @core.Property::decimal(
      "total_weighted",
      precision=18,
      scale=6,
      nullable=true,
    ),
    @core.Property::int("max_score", nullable=true),
  ])
  let raw_item = @core.Entity::new("KpRawItem", properties=[
    @core.Property::string("org_id"),
    @core.Property::string("item_code"),
    @core.Property::string("vendor_id", nullable=true),
    @core.Property::decimal("base_price", precision=18, scale=6),
    @core.Property::int("score"),
  ])
  let derived_item = @core.Entity::new("KpDerivedItem", properties=[
    @core.Property::string("org_id"),
    @core.Property::string("item_code"),
    @core.Property::string("vendor_id", nullable=true),
    @core.Property::decimal("effective_price", precision=18, scale=6),
    @core.Property::int("score"),
    @core.Property::string("vendor_name", nullable=true),
  ])

  let base_mod = @core.SchemaModule::new(
    "kp_rel_base",
    entities=[
      project, kp_member, assignment, grant, tax_config, vendor, org, raw_item, derived_item,
    ],
    relations=[proj_member_rel],
  )
  let rules_mod = @core.SchemaModule::new("kp_rel_rules", computation_bindings=[
    @core.ComputationBinding::new(
      id=Some("kp_rel_proj_members"),
      target=@core.BindingTarget::Relation("KpProjectMember"),
      spec=@core.ComputationSpec::KeyedProjection(
        @core.KeyedProjectionSpec::new(
          sources=[
            @core.KeyedProjectionSourceSpec::new(
              alias_name="assign",
              record_name="KpAssignment",
            ),
            @core.KeyedProjectionSourceSpec::new(
              alias_name="grant",
              record_name="KpGrant",
            ),
          ],
          key_properties=["source", "target"],
          callback_name="project_member_rel",
        ),
      ),
    ),
    @core.ComputationBinding::new(
      id=Some("kp_derived_items_view"),
      target=@core.BindingTarget::Entity("KpDerivedItem"),
      spec=@core.ComputationSpec::KeyedProjection(
        @core.KeyedProjectionSpec::single_source(
          record_name="KpRawItem",
          key_properties=["org_id", "item_code"],
          callback_name="project_derived_item_with_tax",
          data_deps=[
            @core.DataDepSpec::new(
              "tax_cfg",
              @core.DataDepKind::RecordDep(
                record_name="KpTaxConfig",
                attribute_query=["tax_bps"],
                match_exp=None,
              ),
            ),
          ],
        ),
      ),
    ),
    // Downstream Lookup on derived KpDerivedItem
    @core.ComputationBinding::new(
      id=Some("kp_derived_item_vendor_lookup"),
      target=@core.BindingTarget::Property(
        record="KpDerivedItem",
        property="vendor_name",
      ),
      spec=@core.ComputationSpec::Lookup(
        @core.LookupSpec::new(
          pointer_property="vendor_id",
          target_entity="KpVendor",
          projections=[
            @core.LookupProjectionField::new(
              host_property="vendor_name",
              target_property="vendor_name",
              default_value=Some(Json::string("UNASSIGNED")),
            ),
          ],
        ),
      ),
    ),
    // Downstream Keyed GroupBy Summation(Decimal) & Max over derived KpDerivedItem
    @core.ComputationBinding::new(
      id=Some("kp_org_total_weighted"),
      target=@core.BindingTarget::Property(
        record="KpOrg",
        property="total_weighted",
      ),
      join_key=Some(
        @core.JoinKeySpec::equi_join([
          @core.KeyEquiJoinPair::new(
            host_property="id",
            source_property="org_id",
          ),
        ]),
      ),
      spec=@core.ComputationSpec::Summation(
        @core.SummationSpec::new(
          record_name="KpDerivedItem",
          value_field="effective_price",
        ),
      ),
    ),
    @core.ComputationBinding::new(
      id=Some("kp_org_max_score"),
      target=@core.BindingTarget::Property(record="KpOrg", property="max_score"),
      join_key=Some(
        @core.JoinKeySpec::equi_join([
          @core.KeyEquiJoinPair::new(
            host_property="id",
            source_property="org_id",
          ),
        ]),
      ),
      spec=@core.ComputationSpec::Max(
        @core.MaxSpec::new(record_name="KpDerivedItem", value_field="score"),
      ),
    ),
  ])
  @core.Schema::compile([base_mod, rules_mod])
}

///|
fn register_v2_kp_relation_and_cascade_callbacks() -> @computations.ComputationCallbacks {
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_keyed_projection("project_member_rel", fn(
    _ctx,
    _alias,
    rec,
    _deps,
  ) {
    let pid = match rec.get("project_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => return []
    }
    let mid = match rec.get("member_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => return []
    }
    let role = rec.get("role").unwrap_or(@driver.SqlValue::Text("member"))
    let weight = rec.get("weight").unwrap_or(kp_dec_sql("1.0000"))
    [
      @computations.TransformRowOutput::relation(
        source_id=pid,
        target_id=mid,
        properties=Map([("role", role), ("weight", weight)]),
      ),
    ]
  })
  cbs.register_keyed_projection("project_derived_item_with_tax", fn(
    _ctx,
    _alias,
    rec,
    deps,
  ) {
    let org_id = match rec.get("org_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => return []
    }
    let code = match rec.get("item_code") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => return []
    }
    let vid = rec.get("vendor_id").unwrap_or(@driver.SqlValue::Null)
    let base_p = match rec.get("base_price") {
      Some(@driver.SqlValue::Decimal(d)) => d
      _ => kp_dec("0.000000")
    }
    let score = rec.get("score").unwrap_or(@driver.SqlValue::Int(0L))
    // Effective price = base_price + (tax_bps / 100) as exact Decimal
    let cfg_rows = deps.get_records("tax_cfg")
    let tax_bps = if cfg_rows.length() > 0 {
      match cfg_rows[0].get("tax_bps") {
        Some(@driver.SqlValue::Int(i)) => i
        _ => 0L
      }
    } else {
      0L
    }
    let tax_add = @core.DecimalValue::from_string(
      (tax_bps / 100L).to_string() +
      "." +
      kp_pad_left((tax_bps % 100L).to_string(), 2, '0'),
    ) catch {
      _ => kp_dec("0.00")
    }
    let eff_p = base_p.add(tax_add).normalize().rescale(6) catch { _ => base_p }
    [
      @computations.TransformRowOutput::entity(
        Map([
          ("org_id", @driver.SqlValue::Text(org_id)),
          ("item_code", @driver.SqlValue::Text(code)),
          ("vendor_id", vid),
          ("effective_price", @driver.SqlValue::Decimal(eff_p)),
          ("score", score),
        ]),
      ),
    ]
  })
  cbs
}

///|
async fn run_v2_kp_relation_deps_and_cascade_contract(
  raw_driver : &@driver.DatabaseDriver,
  is_pg : Bool,
) -> Unit raise Error {
  let spy = CompSqlSpyDriver::new(raw_driver)
  let drv : &@driver.DatabaseDriver = (spy : &@driver.DatabaseDriver)
  let schema = build_v2_kp_relation_and_cascade_schema()
  let cbs = register_v2_kp_relation_and_cascade_callbacks()
  let ctrl = @runtime.Controller::new(schema, drv)
  @computations.register_builtin_computations_on_controller(
    ctrl,
    callbacks=Some(cbs),
  )

  // Pre-seed orphan row & base records before setup() to test orphan cleanup + setup() idempotency
  ctrl.storage(@kernel.Cap::mint()).setup(drv)
  let seed_ev : Array[@storage.RecordMutationEvent] = []
  let _ = ctrl
    .storage(@kernel.Cap::mint())
    .create(
      @kernel.Cap::mint(),
      drv,
      "KpDerivedItem",
      Map([
        ("id", @driver.SqlValue::Text("orphan-row")),
        ("org_id", @driver.SqlValue::Text("org-ghost")),
        ("item_code", @driver.SqlValue::Text("GHOST")),
        ("effective_price", kp_dec_sql("999.000000")),
        ("score", @driver.SqlValue::Int(1L)),
      ]),
      seed_ev,
    )
  let _ = ctrl
    .storage(@kernel.Cap::mint())
    .create(
      @kernel.Cap::mint(),
      drv,
      "KpTaxConfig",
      Map([
        ("id", @driver.SqlValue::Text("tax1")),
        ("tax_bps", @driver.SqlValue::Int(100L)),
      ]),
      seed_ev,
    )
  let _ = ctrl
    .storage(@kernel.Cap::mint())
    .create(
      @kernel.Cap::mint(),
      drv,
      "KpVendor",
      Map([
        ("id", @driver.SqlValue::Text("v1")),
        ("vendor_name", @driver.SqlValue::Text("AcmeCorp")),
      ]),
      seed_ev,
    )
  let _ = ctrl
    .storage(@kernel.Cap::mint())
    .create(
      @kernel.Cap::mint(),
      drv,
      "KpOrg",
      Map([
        ("id", @driver.SqlValue::Text("org1")),
        ("org_name", @driver.SqlValue::Text("OrgOne")),
      ]),
      seed_ev,
    )
  let _ = ctrl
    .storage(@kernel.Cap::mint())
    .create(
      @kernel.Cap::mint(),
      drv,
      "KpRawItem",
      Map([
        ("id", @driver.SqlValue::Text("ri1")),
        ("org_id", @driver.SqlValue::Text("org1")),
        ("item_code", @driver.SqlValue::Text("ITEM-A")),
        ("vendor_id", @driver.SqlValue::Text("v1")),
        ("base_price", kp_dec_sql("100.000000")),
        ("score", @driver.SqlValue::Int(50L)),
      ]),
      seed_ev,
    )
  ctrl.setup()

  // Orphan row cleaned up, valid row initialized, downstream Lookup & GroupBy populated!
  let items_after_setup = ctrl.find_records("KpDerivedItem")
  assert_eq(items_after_setup.length(), 1)
  let item_pk_0 = items_after_setup[0].id().unwrap()
  assert_eq(
    items_after_setup[0].get("item_code"),
    Some(@driver.SqlValue::Text("ITEM-A")),
  )
  assert_true(
    comp_fuzz_sql_eq(
      items_after_setup[0].get("effective_price"),
      Some(kp_dec_sql("101.000000")),
    ),
  )
  assert_eq(
    items_after_setup[0].get("vendor_name"),
    Some(@driver.SqlValue::Text("AcmeCorp")),
  )
  let org_after_setup = ctrl
    .find_one(
      "KpOrg",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("org1")),
    )
    .unwrap()
  assert_true(
    comp_fuzz_sql_eq(
      org_after_setup.get("total_weighted"),
      Some(kp_dec_sql("101.000000")),
    ),
  )
  assert_eq(org_after_setup.get("max_score"), Some(@driver.SqlValue::Int(50L)))

  // Repeated setup() MUST be strictly idempotent: 0 writes on KpDerivedItem, PK id preserved!
  let derived_tbl = ctrl
    .storage(@kernel.Cap::mint())
    .table_map(@kernel.Cap::mint())
    .get_entity("KpDerivedItem")
    .unwrap().table_name
  spy.reset()
  ctrl.setup()
  assert_eq(spy.count_inserts_on(derived_tbl), 0)
  assert_eq(spy.count_updates_on(derived_tbl), 0)
  assert_eq(spy.count_deletes_on(derived_tbl), 0)
  let items_after_setup2 = ctrl.find_records("KpDerivedItem")
  assert_eq(items_after_setup2.length(), 1)
  assert_eq(items_after_setup2[0].id().unwrap(), item_pk_0)

  // Mutate `data_deps` (`KpTaxConfig.tax_bps`: 100 -> 250 = +2.50): triggers FullRecompute,
  // updates in place preserving `item_pk_0` and cascades to downstream `KpOrg.total_weighted`!
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "KpTaxConfig",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("tax1")),
      Map([("tax_bps", @driver.SqlValue::Int(250L))]),
    )
  let items_after_tax = ctrl.find_records("KpDerivedItem")
  assert_eq(items_after_tax.length(), 1)
  assert_eq(items_after_tax[0].id().unwrap(), item_pk_0)
  assert_true(
    comp_fuzz_sql_eq(
      items_after_tax[0].get("effective_price"),
      Some(kp_dec_sql("102.500000")),
    ),
  )
  // Downstream Lookup column `vendor_name` must NOT be clobbered!
  assert_eq(
    items_after_tax[0].get("vendor_name"),
    Some(@driver.SqlValue::Text("AcmeCorp")),
  )
  let org_after_tax = ctrl
    .find_one(
      "KpOrg",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("org1")),
    )
    .unwrap()
  assert_true(
    comp_fuzz_sql_eq(
      org_after_tax.get("total_weighted"),
      Some(kp_dec_sql("102.500000")),
    ),
  )

  // Multiplicity > 0 sibling on KpRawItem + downstream cascade
  let ri2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "KpRawItem",
      Map([
        ("id", @driver.SqlValue::Text("ri2")),
        ("org_id", @driver.SqlValue::Text("org1")),
        ("item_code", @driver.SqlValue::Text("ITEM-A")),
        ("vendor_id", @driver.SqlValue::Null),
        ("base_price", kp_dec_sql("200.000000")),
        ("score", @driver.SqlValue::Int(80L)),
      ]),
    )
  let items_sibling = ctrl.find_records("KpDerivedItem")
  assert_eq(items_sibling.length(), 1)
  assert_eq(items_sibling[0].id().unwrap(), item_pk_0)
  assert_true(
    comp_fuzz_sql_eq(
      items_sibling[0].get("effective_price"),
      Some(kp_dec_sql("202.500000")),
    ),
  )
  assert_eq(
    items_sibling[0].get("vendor_name"),
    Some(@driver.SqlValue::Text("UNASSIGNED")),
  )
  let org_sib = ctrl
    .find_one(
      "KpOrg",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("org1")),
    )
    .unwrap()
  assert_true(
    comp_fuzz_sql_eq(
      org_sib.get("total_weighted"),
      Some(kp_dec_sql("202.500000")),
    ),
  )
  assert_eq(org_sib.get("max_score"), Some(@driver.SqlValue::Int(80L)))

  // Delete `ri2`: multiplicity > 0 -> 0 DELETE, PK preserved, cascades back to `ri1` + `AcmeCorp`!
  spy.reset()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "KpRawItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(ri2.id().unwrap())),
    )
  assert_eq(spy.count_deletes_on(derived_tbl), 0)
  let items_reverted = ctrl.find_records("KpDerivedItem")
  assert_eq(items_reverted.length(), 1)
  assert_eq(items_reverted[0].id().unwrap(), item_pk_0)
  assert_eq(
    items_reverted[0].get("vendor_name"),
    Some(@driver.SqlValue::Text("AcmeCorp")),
  )
  let org_rev = ctrl
    .find_one(
      "KpOrg",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("org1")),
    )
    .unwrap()
  assert_true(
    comp_fuzz_sql_eq(
      org_rev.get("total_weighted"),
      Some(kp_dec_sql("102.500000")),
    ),
  )
  assert_eq(org_rev.get("max_score"), Some(@driver.SqlValue::Int(50L)))

  // --- Relation target (`KpProjectMember` JoinTable) multi-source fan-in & link_id stability ---
  let rel_tbl = match
    ctrl
    .storage(@kernel.Cap::mint())
    .table_map(@kernel.Cap::mint())
    .get_relation("KpProjectMember")
    .unwrap().layout {
    @storage.RelationLayout::JoinTable(table_name~, ..) => table_name
    _ => fail("expected JoinTable layout for KpProjectMember")
  }
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "KpProject",
      Map([
        ("id", @driver.SqlValue::Text("p1")),
        ("title", @driver.SqlValue::Text("Apollo")),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "KpMember",
      Map([
        ("id", @driver.SqlValue::Text("u1")),
        ("name", @driver.SqlValue::Text("Alice")),
      ]),
    )
  let a1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "KpAssignment",
      Map([
        ("id", @driver.SqlValue::Text("a1")),
        ("project_id", @driver.SqlValue::Text("p1")),
        ("member_id", @driver.SqlValue::Text("u1")),
        ("role", @driver.SqlValue::Text("contributor")),
        ("weight", kp_dec_sql("1.2500")),
      ]),
    )
  let links_1 = ctrl.find_relations("KpProjectMember")
  assert_eq(links_1.length(), 1)
  let link_id_0 = links_1[0].id().unwrap()
  assert_eq(links_1[0].get("role"), Some(@driver.SqlValue::Text("contributor")))

  // Second source (`KpGrant`, higher precedence) fans into same `(p1, u1)` -> preserves `link_id_0`!
  spy.reset()
  let g1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "KpGrant",
      Map([
        ("id", @driver.SqlValue::Text("g1")),
        ("project_id", @driver.SqlValue::Text("p1")),
        ("member_id", @driver.SqlValue::Text("u1")),
        ("role", @driver.SqlValue::Text("owner")),
        ("weight", kp_dec_sql("5.5000")),
      ]),
    )
  assert_eq(spy.count_deletes_on(rel_tbl), 0)
  assert_eq(spy.count_inserts_on(rel_tbl), 0)
  assert_eq(spy.count_updates_on(rel_tbl), 1)
  if is_pg {
    assert_true(spy.count_for_update_on(rel_tbl) >= 1)
  }
  let links_2 = ctrl.find_relations("KpProjectMember")
  assert_eq(links_2.length(), 1)
  assert_eq(links_2[0].id().unwrap(), link_id_0)
  assert_eq(links_2[0].get("role"), Some(@driver.SqlValue::Text("owner")))
  assert_true(
    comp_fuzz_sql_eq(links_2[0].get("weight"), Some(kp_dec_sql("5.5000"))),
  )

  // Delete `g1` while `a1` still backs `(p1, u1)` -> 0 DELETE, `link_id_0` strictly unchanged,
  // refreshes back to `contributor` / `1.2500`!
  spy.reset()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "KpGrant",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(g1.id().unwrap())),
    )
  assert_eq(spy.count_deletes_on(rel_tbl), 0)
  assert_eq(spy.count_updates_on(rel_tbl), 1)
  if is_pg {
    assert_true(spy.count_for_update_on(rel_tbl) >= 1)
  }
  let links_3 = ctrl.find_relations("KpProjectMember")
  assert_eq(links_3.length(), 1)
  assert_eq(links_3[0].id().unwrap(), link_id_0)
  assert_eq(links_3[0].get("role"), Some(@driver.SqlValue::Text("contributor")))
  assert_true(
    comp_fuzz_sql_eq(links_3[0].get("weight"), Some(kp_dec_sql("1.2500"))),
  )

  // Delete last contributor `a1` -> multiplicity == 0 -> relation link deleted!
  spy.reset()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "KpAssignment",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(a1.id().unwrap())),
    )
  assert_eq(spy.count_deletes_on(rel_tbl), 1)
  assert_eq(ctrl.find_relations("KpProjectMember").length(), 0)
}

///|
async test "v2 KeyedProjection SQLite: Relation target, data_deps, setup idempotency/orphan cleanup & multi-level DAG cascade" {
  let raw : &@driver.DatabaseDriver = (
    @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
  run_v2_kp_relation_deps_and_cascade_contract(raw, false)
  raw.close()
}

///|
async test "v2 KeyedProjection PG: Relation target, data_deps, setup idempotency/orphan cleanup & multi-level DAG cascade" {
  @driver.with_isolated_pg_db("kp_rel_cascade", async fn(pg) {
    run_v2_kp_relation_deps_and_cascade_contract(pg, true)
  })
}

///|
/// Independent full relational evaluation oracle for `KeyedProjection` + downstream
/// `Keyed GroupBy` (`Count`, `Summation(Decimal(18, 6))`, `Max`) with bad-truth injection.
priv struct OracleKpSrcA {
  id : String
  tenant_id : String
  sku : String
  secondary_sku : String?
  status : String
  label : String
  unit_price : @core.DecimalValue
  priority : Int64
}

///|
priv struct OracleKpSrcB {
  id : String
  tenant_id : String
  sku : String
  label : String
  unit_price : @core.DecimalValue
  priority : Int64
}

///|
priv struct OracleKpSlotExpected {
  tenant_id : String
  label : String
  unit_price : @core.DecimalValue
  priority : Int64
  origin_tag : String
}

///|
priv struct OracleKpTenantExpected {
  slot_count : Int64
  total_price : @core.DecimalValue
  max_priority : Int64?
}

///|
fn build_v2_kp_oracle_schema() -> @core.Schema raise Error {
  let tenant = @core.Entity::new("OrKpTenant", properties=[
    @core.Property::int("slot_count", nullable=true),
    @core.Property::decimal("total_price", precision=18, scale=6, nullable=true),
    @core.Property::int("max_priority", nullable=true),
  ])
  let order_line = @core.Entity::new("KpOrderLine", properties=[
    @core.Property::string("tenant_id"),
    @core.Property::string("sku"),
    @core.Property::string("secondary_sku", nullable=true),
    @core.Property::string("status"),
    @core.Property::string("label"),
    @core.Property::decimal("unit_price", precision=18, scale=6),
    @core.Property::int("priority"),
    @core.Property::string("internal_note", nullable=true),
  ])
  let manual_adj = @core.Entity::new("KpManualAdj", properties=[
    @core.Property::string("tenant_id"),
    @core.Property::string("sku"),
    @core.Property::string("label"),
    @core.Property::decimal("unit_price", precision=18, scale=6),
    @core.Property::int("priority"),
  ])
  let catalog_slot = @core.Entity::new("KpCatalogSlot", properties=[
    @core.Property::string("tenant_id"),
    @core.Property::string("sku"),
    @core.Property::string("label"),
    @core.Property::decimal("unit_price", precision=18, scale=6),
    @core.Property::int("priority"),
    @core.Property::string("origin_tag", nullable=true),
  ])
  let base_mod = @core.SchemaModule::new("kp_oracle_base", entities=[
    tenant, order_line, manual_adj, catalog_slot,
  ])
  let rules_mod = @core.SchemaModule::new("kp_oracle_rules", computation_bindings=[
    @core.ComputationBinding::new(
      id=Some("kp_catalog_slot_view"),
      target=@core.BindingTarget::Entity("KpCatalogSlot"),
      spec=@core.ComputationSpec::KeyedProjection(
        @core.KeyedProjectionSpec::new(
          sources=[
            @core.KeyedProjectionSourceSpec::new(
              alias_name="orders",
              record_name="KpOrderLine",
              attribute_query=[
                "tenant_id", "sku", "secondary_sku", "status", "label", "unit_price",
                "priority",
              ],
              match_exp=Some(
                @core.BoolExp::atom(
                  "status",
                  @core.MatchOp::eq(Json::string("active")),
                ),
              ),
            ),
            @core.KeyedProjectionSourceSpec::new(
              alias_name="manual",
              record_name="KpManualAdj",
              attribute_query=[
                "tenant_id", "sku", "label", "unit_price", "priority",
              ],
            ),
          ],
          key_properties=["tenant_id", "sku"],
          callback_name="project_catalog_slot",
        ),
      ),
    ),
    @core.ComputationBinding::new(
      id=Some("or_kp_tenant_count"),
      target=@core.BindingTarget::Property(
        record="OrKpTenant",
        property="slot_count",
      ),
      join_key=Some(
        @core.JoinKeySpec::equi_join([
          @core.KeyEquiJoinPair::new(
            host_property="id",
            source_property="tenant_id",
          ),
        ]),
      ),
      spec=@core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="KpCatalogSlot"),
      ),
    ),
    @core.ComputationBinding::new(
      id=Some("or_kp_tenant_sum"),
      target=@core.BindingTarget::Property(
        record="OrKpTenant",
        property="total_price",
      ),
      join_key=Some(
        @core.JoinKeySpec::equi_join([
          @core.KeyEquiJoinPair::new(
            host_property="id",
            source_property="tenant_id",
          ),
        ]),
      ),
      spec=@core.ComputationSpec::Summation(
        @core.SummationSpec::new(
          record_name="KpCatalogSlot",
          value_field="unit_price",
        ),
      ),
    ),
    @core.ComputationBinding::new(
      id=Some("or_kp_tenant_max"),
      target=@core.BindingTarget::Property(
        record="OrKpTenant",
        property="max_priority",
      ),
      join_key=Some(
        @core.JoinKeySpec::equi_join([
          @core.KeyEquiJoinPair::new(
            host_property="id",
            source_property="tenant_id",
          ),
        ]),
      ),
      spec=@core.ComputationSpec::Max(
        @core.MaxSpec::new(record_name="KpCatalogSlot", value_field="priority"),
      ),
    ),
  ])
  @core.Schema::compile([base_mod, rules_mod])
}

///|
fn eval_kp_oracle(
  tenants : Array[String],
  src_a : Array[OracleKpSrcA],
  src_b : Array[OracleKpSrcB],
  inject_drop_multiplicity_key~ : String? = None,
  inject_decimal_double_trunc~ : Bool = false,
) -> (Map[String, OracleKpSlotExpected], Map[String, OracleKpTenantExpected]) {
  let sorted_a = src_a.copy()
  sorted_a.sort_by(fn(x, y) { x.id.lexical_compare(y.id) })
  let sorted_b = src_b.copy()
  sorted_b.sort_by(fn(x, y) { x.id.lexical_compare(y.id) })

  let slots : Map[String, OracleKpSlotExpected] = Map([])
  for a in sorted_a {
    if a.status != "active" || a.sku == "SKIP" {
      continue
    }
    let price = if inject_decimal_double_trunc {
      let f = kp_dec_to_double(a.unit_price)
      let parsed = @core.DecimalValue::from_string(f.to_string()) catch {
        _ => a.unit_price
      }
      parsed.normalize().rescale(6) catch {
        _ => parsed
      }
    } else {
      a.unit_price
    }
    let k1 = a.tenant_id + "|" + a.sku
    slots.set(k1, {
      tenant_id: a.tenant_id,
      label: a.label,
      unit_price: price,
      priority: a.priority,
      origin_tag: "orders",
    })
    match a.secondary_sku {
      Some(sec) if sec.length() > 0 => {
        let k2 = a.tenant_id + "|" + sec
        slots.set(k2, {
          tenant_id: a.tenant_id,
          label: a.label + ":sec",
          unit_price: price,
          priority: a.priority,
          origin_tag: "orders_sec",
        })
      }
      _ => ()
    }
  }
  for b in sorted_b {
    if b.sku == "SKIP" {
      continue
    }
    let price = if inject_decimal_double_trunc {
      let f = kp_dec_to_double(b.unit_price)
      let parsed = @core.DecimalValue::from_string(f.to_string()) catch {
        _ => b.unit_price
      }
      parsed.normalize().rescale(6) catch {
        _ => parsed
      }
    } else {
      b.unit_price
    }
    let k = b.tenant_id + "|" + b.sku
    slots.set(k, {
      tenant_id: b.tenant_id,
      label: b.label,
      unit_price: price,
      priority: b.priority,
      origin_tag: "manual",
    })
  }
  match inject_drop_multiplicity_key {
    Some(drop_k) => slots.remove(drop_k)
    None => ()
  }

  let tenant_exp : Map[String, OracleKpTenantExpected] = Map([])
  for tid in tenants {
    let mut cnt : Int64 = 0L
    let mut sum = kp_dec("0.000000")
    let mut max_p : Int64? = None
    slots.each(fn(_k, s) {
      if s.tenant_id == tid {
        cnt = cnt + 1L
        sum = sum.add(s.unit_price)
        match max_p {
          None => max_p = Some(s.priority)
          Some(cur) => if s.priority > cur { max_p = Some(s.priority) }
        }
      }
    })
    let scaled_sum = sum.normalize().rescale(6) catch { _ => sum }
    tenant_exp.set(tid, {
      slot_count: cnt,
      total_price: scaled_sum,
      max_priority: max_p,
    })
  }
  (slots, tenant_exp)
}

///|
fn assert_kp_oracle_matches(
  slot_rows : Array[@storage.Record],
  tenant_rows : Array[@storage.Record],
  slot_exp : Map[String, OracleKpSlotExpected],
  tenant_exp : Map[String, OracleKpTenantExpected],
  prev_pk_by_key : Map[String, String],
  ctx_label : String,
) -> Map[String, String] raise Error {
  if slot_rows.length() != slot_exp.length() {
    fail(
      ctx_label +
      ": KpCatalogSlot row count mismatch actual=" +
      slot_rows.length().to_string() +
      " expected=" +
      slot_exp.length().to_string(),
    )
  }
  let cur_pk_by_key : Map[String, String] = Map([])
  for row in slot_rows {
    let tid = comp_fuzz_sql_text(row.get("tenant_id"))
    let sku = comp_fuzz_sql_text(row.get("sku"))
    let nk = tid + "|" + sku
    let id = row.id().unwrap()
    cur_pk_by_key.set(nk, id)
    // Strict PK stability check: any key alive at step t-1 AND step t MUST keep the exact same id!
    match prev_pk_by_key.get(nk) {
      Some(old_id) if old_id != id =>
        fail(
          ctx_label +
          ": PK id instability on natural key " +
          nk +
          " old_id=" +
          old_id +
          " new_id=" +
          id,
        )
      _ => ()
    }
    let exp = match slot_exp.get(nk) {
      Some(e) => e
      None => fail(ctx_label + ": unexpected KpCatalogSlot key=" + nk)
    }
    if row.get("label") != Some(@driver.SqlValue::Text(exp.label)) {
      fail(
        ctx_label +
        ": label mismatch on " +
        nk +
        " actual=" +
        comp_fuzz_sql_fmt(row.get("label")) +
        " expected=" +
        exp.label,
      )
    }
    if !comp_fuzz_sql_eq(
        row.get("unit_price"),
        Some(@driver.SqlValue::Decimal(exp.unit_price)),
      ) {
      fail(
        ctx_label +
        ": unit_price mismatch on " +
        nk +
        " actual=" +
        comp_fuzz_sql_fmt(row.get("unit_price")) +
        " expected=" +
        exp.unit_price.to_string(),
      )
    }
    if row.get("priority") != Some(@driver.SqlValue::Int(exp.priority)) {
      fail(
        ctx_label +
        ": priority mismatch on " +
        nk +
        " actual=" +
        comp_fuzz_sql_fmt(row.get("priority")) +
        " expected=" +
        exp.priority.to_string(),
      )
    }
    if row.get("origin_tag") != Some(@driver.SqlValue::Text(exp.origin_tag)) {
      fail(
        ctx_label +
        ": origin_tag mismatch on " +
        nk +
        " actual=" +
        comp_fuzz_sql_fmt(row.get("origin_tag")) +
        " expected=" +
        exp.origin_tag,
      )
    }
  }
  for trow in tenant_rows {
    let tid = trow.id().unwrap()
    let exp = tenant_exp.get(tid).unwrap()
    if !comp_fuzz_sql_eq(
        trow.get("slot_count"),
        Some(@driver.SqlValue::Int(exp.slot_count)),
      ) {
      fail(
        ctx_label +
        ": tenant " +
        tid +
        " slot_count actual=" +
        comp_fuzz_sql_fmt(trow.get("slot_count")) +
        " expected=" +
        exp.slot_count.to_string(),
      )
    }
    if !comp_fuzz_sql_eq(
        trow.get("total_price"),
        Some(@driver.SqlValue::Decimal(exp.total_price)),
      ) {
      fail(
        ctx_label +
        ": tenant " +
        tid +
        " total_price actual=" +
        comp_fuzz_sql_fmt(trow.get("total_price")) +
        " expected=" +
        exp.total_price.to_string(),
      )
    }
    let exp_max = match exp.max_priority {
      Some(m) => @driver.SqlValue::Int(m)
      None => @driver.SqlValue::Null
    }
    if !comp_fuzz_sql_eq(trow.get("max_priority"), Some(exp_max)) {
      fail(
        ctx_label +
        ": tenant " +
        tid +
        " max_priority actual=" +
        comp_fuzz_sql_fmt(trow.get("max_priority")) +
        " expected=" +
        comp_fuzz_sql_fmt(Some(exp_max)),
      )
    }
  }
  cur_pk_by_key
}

///|
async fn run_v2_kp_oracle_seed(
  drv : &@driver.DatabaseDriver,
  seed : Int32,
  steps : Int32,
) -> Unit raise Error {
  let schema = build_v2_kp_oracle_schema()
  let cbs = register_v2_kp_entity_callbacks()
  let ctrl = @runtime.Controller::new(schema, drv)
  @computations.register_builtin_computations_on_controller(
    ctrl,
    callbacks=Some(cbs),
  )
  ctrl.setup()

  let rng = CompFuzzRng::new(seed)
  let tenants = ["T1", "T2"]
  let skus = ["K1", "K2", "K3", "SKIP"]
  let statuses = ["active", "active", "draft"]
  let high_prec_prices = [
    "100000000001.123456", "100000000001.123457", "250.500001", "0.000001", "99999999999.999999",
  ]
  for tid in tenants {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact("OrKpTenant", Map([("id", @driver.SqlValue::Text(tid))]))
  }

  let src_a : Array[OracleKpSrcA] = []
  let src_b : Array[OracleKpSrcB] = []
  let mut next_a_seq : Int32 = 1
  let mut next_b_seq : Int32 = 1
  let mut prev_pk_by_key : Map[String, String] = Map([])
  let op_log : Array[String] = []

  for step = 0; step < steps; step = step + 1 {
    let action = rng.next_int(10)
    if action < 3 || (src_a.length() == 0 && src_b.length() == 0) {
      let id = "a_" + kp_pad_left(next_a_seq.to_string(), 3, '0')
      next_a_seq = next_a_seq + 1
      let tid = rng.pick(tenants)
      let sku = rng.pick(skus)
      let sec : String? = if rng.chance(1, 3) {
        Some(rng.pick(["K1", "K2", "K3"]))
      } else {
        None
      }
      let st = rng.pick(statuses)
      let lbl = "LA_" + step.to_string()
      let pr = kp_dec(rng.pick(high_prec_prices))
      let prio = (rng.next_int(50) + 1).to_int64()
      let fields : Map[String, @driver.SqlValue] = Map([
        ("id", @driver.SqlValue::Text(id)),
        ("tenant_id", @driver.SqlValue::Text(tid)),
        ("sku", @driver.SqlValue::Text(sku)),
        (
          "secondary_sku",
          match sec {
            Some(s) => @driver.SqlValue::Text(s)
            None => @driver.SqlValue::Null
          },
        ),
        ("status", @driver.SqlValue::Text(st)),
        ("label", @driver.SqlValue::Text(lbl)),
        ("unit_price", @driver.SqlValue::Decimal(pr)),
        ("priority", @driver.SqlValue::Int(prio)),
      ])
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact("KpOrderLine", fields)
      src_a.push({
        id,
        tenant_id: tid,
        sku,
        secondary_sku: sec,
        status: st,
        label: lbl,
        unit_price: pr,
        priority: prio,
      })
      op_log.push("createA(" + id + "," + tid + "," + sku + "," + st + ")")
    } else if action < 5 {
      let id = "b_" + kp_pad_left(next_b_seq.to_string(), 3, '0')
      next_b_seq = next_b_seq + 1
      let tid = rng.pick(tenants)
      let sku = rng.pick(["K1", "K2", "K3"])
      let lbl = "LB_" + step.to_string()
      let pr = kp_dec(rng.pick(high_prec_prices))
      let prio = (rng.next_int(50) + 50).to_int64()
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "KpManualAdj",
          Map([
            ("id", @driver.SqlValue::Text(id)),
            ("tenant_id", @driver.SqlValue::Text(tid)),
            ("sku", @driver.SqlValue::Text(sku)),
            ("label", @driver.SqlValue::Text(lbl)),
            ("unit_price", @driver.SqlValue::Decimal(pr)),
            ("priority", @driver.SqlValue::Int(prio)),
          ]),
        )
      src_b.push({
        id,
        tenant_id: tid,
        sku,
        label: lbl,
        unit_price: pr,
        priority: prio,
      })
      op_log.push("createB(" + id + "," + tid + "," + sku + ")")
    } else if action < 7 && src_a.length() > 0 {
      let idx = rng.next_int(src_a.length())
      let cur = src_a[idx]
      let new_tid = if rng.chance(1, 3) {
        rng.pick(tenants)
      } else {
        cur.tenant_id
      }
      let new_sku = if rng.chance(1, 2) { rng.pick(skus) } else { cur.sku }
      let new_sec : String? = if rng.chance(1, 2) {
        if rng.chance(1, 2) {
          Some(rng.pick(["K1", "K2", "K3"]))
        } else {
          None
        }
      } else {
        cur.secondary_sku
      }
      let new_st = if rng.chance(1, 2) {
        rng.pick(statuses)
      } else {
        cur.status
      }
      let new_lbl = "LA_u" + step.to_string()
      let new_pr = kp_dec(rng.pick(high_prec_prices))
      let new_prio = (rng.next_int(50) + 1).to_int64()
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .update_fact(
          "KpOrderLine",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cur.id)),
          Map([
            ("tenant_id", @driver.SqlValue::Text(new_tid)),
            ("sku", @driver.SqlValue::Text(new_sku)),
            (
              "secondary_sku",
              match new_sec {
                Some(s) => @driver.SqlValue::Text(s)
                None => @driver.SqlValue::Null
              },
            ),
            ("status", @driver.SqlValue::Text(new_st)),
            ("label", @driver.SqlValue::Text(new_lbl)),
            ("unit_price", @driver.SqlValue::Decimal(new_pr)),
            ("priority", @driver.SqlValue::Int(new_prio)),
          ]),
        )
      src_a[idx] = {
        id: cur.id,
        tenant_id: new_tid,
        sku: new_sku,
        secondary_sku: new_sec,
        status: new_st,
        label: new_lbl,
        unit_price: new_pr,
        priority: new_prio,
      }
      op_log.push(
        "updateA(" +
        cur.id +
        "->" +
        new_tid +
        "," +
        new_sku +
        "," +
        new_st +
        ")",
      )
    } else if action == 7 && src_b.length() > 0 {
      let idx = rng.next_int(src_b.length())
      let cur = src_b[idx]
      let new_tid = if rng.chance(1, 2) {
        rng.pick(tenants)
      } else {
        cur.tenant_id
      }
      let new_sku = rng.pick(["K1", "K2", "K3"])
      let new_lbl = "LB_u" + step.to_string()
      let new_pr = kp_dec(rng.pick(high_prec_prices))
      let new_prio = (rng.next_int(50) + 50).to_int64()
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .update_fact(
          "KpManualAdj",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cur.id)),
          Map([
            ("tenant_id", @driver.SqlValue::Text(new_tid)),
            ("sku", @driver.SqlValue::Text(new_sku)),
            ("label", @driver.SqlValue::Text(new_lbl)),
            ("unit_price", @driver.SqlValue::Decimal(new_pr)),
            ("priority", @driver.SqlValue::Int(new_prio)),
          ]),
        )
      src_b[idx] = {
        id: cur.id,
        tenant_id: new_tid,
        sku: new_sku,
        label: new_lbl,
        unit_price: new_pr,
        priority: new_prio,
      }
      op_log.push("updateB(" + cur.id + "->" + new_tid + "," + new_sku + ")")
    } else if action == 8 && src_a.length() > 0 {
      let idx = rng.next_int(src_a.length())
      let removed = src_a.remove(idx)
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .delete_fact(
          "KpOrderLine",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(removed.id)),
        )
      op_log.push("deleteA(" + removed.id + ")")
    } else if src_b.length() > 0 {
      let idx = rng.next_int(src_b.length())
      let removed = src_b.remove(idx)
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .delete_fact(
          "KpManualAdj",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(removed.id)),
        )
      op_log.push("deleteB(" + removed.id + ")")
    }

    let (slot_exp, tenant_exp) = eval_kp_oracle(tenants, src_a, src_b)
    let ctx_label = "seed=" +
      seed.to_string() +
      " step=" +
      step.to_string() +
      " ops=" +
      comp_fuzz_recent_ops(op_log, 6)
    prev_pk_by_key = assert_kp_oracle_matches(
      ctrl.find_records("KpCatalogSlot"),
      ctrl.find_records("OrKpTenant"),
      slot_exp,
      tenant_exp,
      prev_pk_by_key,
      ctx_label,
    )
  }

  // Fresh-DB full setup() reconciliation: seed identical base records into a brand-new DB,
  // run setup() from scratch, and verify 100% parity with the incrementally evolved DB!
  let fresh_drv : &@driver.DatabaseDriver = (
    @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
  let fresh_ctrl = @runtime.Controller::new(schema, fresh_drv)
  @computations.register_builtin_computations_on_controller(
    fresh_ctrl,
    callbacks=Some(cbs),
  )
  fresh_ctrl.storage(@kernel.Cap::mint()).setup(fresh_drv)
  let evs : Array[@storage.RecordMutationEvent] = []
  for tid in tenants {
    let _ = fresh_ctrl
      .storage(@kernel.Cap::mint())
      .create(
        @kernel.Cap::mint(),
        fresh_drv,
        "OrKpTenant",
        Map([("id", @driver.SqlValue::Text(tid))]),
        evs,
      )
  }
  for a in src_a {
    let _ = fresh_ctrl
      .storage(@kernel.Cap::mint())
      .create(
        @kernel.Cap::mint(),
        fresh_drv,
        "KpOrderLine",
        Map([
          ("id", @driver.SqlValue::Text(a.id)),
          ("tenant_id", @driver.SqlValue::Text(a.tenant_id)),
          ("sku", @driver.SqlValue::Text(a.sku)),
          (
            "secondary_sku",
            match a.secondary_sku {
              Some(s) => @driver.SqlValue::Text(s)
              None => @driver.SqlValue::Null
            },
          ),
          ("status", @driver.SqlValue::Text(a.status)),
          ("label", @driver.SqlValue::Text(a.label)),
          ("unit_price", @driver.SqlValue::Decimal(a.unit_price)),
          ("priority", @driver.SqlValue::Int(a.priority)),
        ]),
        evs,
      )
  }
  for b in src_b {
    let _ = fresh_ctrl
      .storage(@kernel.Cap::mint())
      .create(
        @kernel.Cap::mint(),
        fresh_drv,
        "KpManualAdj",
        Map([
          ("id", @driver.SqlValue::Text(b.id)),
          ("tenant_id", @driver.SqlValue::Text(b.tenant_id)),
          ("sku", @driver.SqlValue::Text(b.sku)),
          ("label", @driver.SqlValue::Text(b.label)),
          ("unit_price", @driver.SqlValue::Decimal(b.unit_price)),
          ("priority", @driver.SqlValue::Int(b.priority)),
        ]),
        evs,
      )
  }
  fresh_ctrl.setup()
  let (final_slot_exp, final_tenant_exp) = eval_kp_oracle(tenants, src_a, src_b)
  let _ = assert_kp_oracle_matches(
    fresh_ctrl.find_records("KpCatalogSlot"),
    fresh_ctrl.find_records("OrKpTenant"),
    final_slot_exp,
    final_tenant_exp,
    Map([]),
    "fresh_db_reconcile seed=" + seed.to_string(),
  )
  fresh_drv.close()
}

///|
async test "v2 KeyedProjection SQLite: independent full relational oracle + fresh-DB reconciliation (multi-seed)" {
  for seed = 1; seed <= 6; seed = seed + 1 {
    let drv : &@driver.DatabaseDriver = (
      @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
    run_v2_kp_oracle_seed(drv, seed, 40)
    drv.close()
  }
}

///|
async test "v2 KeyedProjection PG: independent full relational oracle + fresh-DB reconciliation" {
  @driver.with_isolated_pg_db("kp_oracle_pg", async fn(pg) {
    for seed = 1; seed <= 2; seed = seed + 1 {
      if seed > 1 {
        comp_fuzz_reset_pg_schema(pg)
      }
      run_v2_kp_oracle_seed(pg, seed + 20, 30)
    }
  })
}

///|
async test "v2 KeyedProjection: bad-truth injection self-check (multiplicity drop, PK id change, Decimal Double truncation)" {
  let drv : &@driver.DatabaseDriver = (
    @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
  let schema = build_v2_kp_oracle_schema()
  let cbs = register_v2_kp_entity_callbacks()
  let ctrl = @runtime.Controller::new(schema, drv)
  @computations.register_builtin_computations_on_controller(
    ctrl,
    callbacks=Some(cbs),
  )
  ctrl.setup()

  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("OrKpTenant", Map([("id", @driver.SqlValue::Text("T1"))]))
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "KpOrderLine",
      Map([
        ("id", @driver.SqlValue::Text("a1")),
        ("tenant_id", @driver.SqlValue::Text("T1")),
        ("sku", @driver.SqlValue::Text("K1")),
        ("status", @driver.SqlValue::Text("active")),
        ("label", @driver.SqlValue::Text("v1")),
        ("unit_price", kp_dec_sql("100000000001.123457")),
        ("priority", @driver.SqlValue::Int(10L)),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "KpManualAdj",
      Map([
        ("id", @driver.SqlValue::Text("b1")),
        ("tenant_id", @driver.SqlValue::Text("T1")),
        ("sku", @driver.SqlValue::Text("K1")),
        ("label", @driver.SqlValue::Text("m1")),
        ("unit_price", kp_dec_sql("100000000001.123457")),
        ("priority", @driver.SqlValue::Int(50L)),
      ]),
    )
  let src_a : Array[OracleKpSrcA] = [
    {
      id: "a1",
      tenant_id: "T1",
      sku: "K1",
      secondary_sku: None,
      status: "active",
      label: "v1",
      unit_price: kp_dec("100000000001.123457"),
      priority: 10L,
    },
  ]
  let src_b : Array[OracleKpSrcB] = [
    {
      id: "b1",
      tenant_id: "T1",
      sku: "K1",
      label: "m1",
      unit_price: kp_dec("100000000001.123457"),
      priority: 50L,
    },
  ]
  let slot_rows = ctrl.find_records("KpCatalogSlot")
  let tenant_rows = ctrl.find_records("OrKpTenant")
  let (clean_slots, clean_tenants) = eval_kp_oracle(["T1"], src_a, src_b)

  // Clean truth passes GREEN
  let clean_pks = assert_kp_oracle_matches(
    slot_rows,
    tenant_rows,
    clean_slots,
    clean_tenants,
    Map([]),
    "bad_truth_clean",
  )

  // Fault 1: Inject "ignore sibling multiplicity & delete key T1|K1" -> MUST FAIL (RED)!
  let (bad_mult_slots, bad_mult_tenants) = eval_kp_oracle(
    ["T1"],
    src_a,
    src_b,
    inject_drop_multiplicity_key=Some("T1|K1"),
  )
  let mut fault1_caught = false
  try {
    let _ = assert_kp_oracle_matches(
      slot_rows, tenant_rows, bad_mult_slots, bad_mult_tenants, clean_pks, "fault1_mult_drop",
    )
  } catch {
    _ => fault1_caught = true
  }
  assert_true(fault1_caught)

  // Fault 2: Inject "delete-and-recreate content update changing PK id" -> MUST FAIL (RED)!
  let forged_prev_pks : Map[String, String] = Map([
    ("T1|K1", "forged-different-pk-id"),
  ])
  let mut fault2_caught = false
  try {
    let _ = assert_kp_oracle_matches(
      slot_rows, tenant_rows, clean_slots, clean_tenants, forged_prev_pks, "fault2_pk_instability",
    )
  } catch {
    _ => fault2_caught = true
  }
  assert_true(fault2_caught)

  // Fault 3: Inject "Decimal(18, 6) Double truncation" -> MUST FAIL (RED)!
  let (bad_dec_slots, bad_dec_tenants) = eval_kp_oracle(
    ["T1"],
    src_a,
    src_b,
    inject_decimal_double_trunc=true,
  )
  let mut fault3_caught = false
  try {
    let _ = assert_kp_oracle_matches(
      slot_rows, tenant_rows, bad_dec_slots, bad_dec_tenants, clean_pks, "fault3_decimal_double_trunc",
    )
  } catch {
    _ => fault3_caught = true
  }
  assert_true(fault3_caught)

  // Restore clean truth -> passes GREEN again
  let _ = assert_kp_oracle_matches(
    slot_rows, tenant_rows, clean_slots, clean_tenants, clean_pks, "bad_truth_restored",
  )
  drv.close()
}

///|
/// Self-check adversarial edge-case suite:
/// 1. Multi-alias same-record `match_exp` handover (`gold -> silver`) preserving PK `id` with 0 `DELETE`;
/// 2. `Decimal(10, 2)` natural key scale normalization (`"10.5"` vs `"10.50"`) + accompanying `ctx.find_one`;
/// 3. Symmetric self-relation target (`(u1, u2)` vs `(u2, u1)` multiplicity-safe fan-in & withdrawal);
/// 4. `Relation` driving source with `source.*`/`target.*` hydration & endpoint-update refresh preserving PK `id`.
async fn run_v2_kp_adversarial_edge_cases(
  raw_driver : &@driver.DatabaseDriver,
) -> Unit raise Error {
  let spy = CompSqlSpyDriver::new(raw_driver)
  let drv : &@driver.DatabaseDriver = (spy : &@driver.DatabaseDriver)

  let tier_item = @core.Entity::new("KpTierItem", properties=[
    @core.Property::string("code"),
    @core.Property::string("tier"),
    @core.Property::decimal("price_band", precision=10, scale=2),
    @core.Property::string("label"),
  ])
  let ref_badge = @core.Entity::new("KpRefBadge", properties=[
    @core.Property::string("badge_text"),
  ])
  let tier_view = @core.Entity::new("KpTierView", properties=[
    @core.Property::string("code"),
    @core.Property::decimal("price_band", precision=10, scale=2),
    @core.Property::string("tier_tag"),
    @core.Property::string("badge_text"),
  ])
  let person = @core.Entity::new("KpPerson", properties=[
    @core.Property::string("name"),
  ])
  let buddy_event = @core.Entity::new("KpBuddyEdgeSrc", properties=[
    @core.Property::string("left_id"),
    @core.Property::string("right_id"),
    @core.Property::string("note"),
  ])
  let buddy_rel = @core.Relation::new(
    name=Some("KpBuddyLink"),
    source="KpPerson",
    source_property="buddies",
    target="KpPerson",
    target_property="buddies",
    cardinality=@core.Cardinality::ManyToMany,
    is_symmetric=true,
    properties=[@core.Property::string("note")],
  )
  let rel_src = @core.Relation::new(
    name=Some("KpFollowRel"),
    source="KpPerson",
    source_property="following",
    target="KpPerson",
    target_property="followers",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::string("kind")],
  )
  let follow_summary = @core.Entity::new("KpFollowSummary", properties=[
    @core.Property::string("pair_key"),
    @core.Property::string("summary_text"),
  ])

  let base_mod = @core.SchemaModule::new(
    "kp_adv_base",
    entities=[
      tier_item, ref_badge, tier_view, person, buddy_event, follow_summary,
    ],
    relations=[buddy_rel, rel_src],
  )
  let rules_mod = @core.SchemaModule::new("kp_adv_rules", computation_bindings=[
    @core.ComputationBinding::new(
      id=Some("kp_multi_alias_tier_view"),
      target=@core.BindingTarget::Entity("KpTierView"),
      spec=@core.ComputationSpec::KeyedProjection(
        @core.KeyedProjectionSpec::new(
          sources=[
            @core.KeyedProjectionSourceSpec::new(
              alias_name="gold_src",
              record_name="KpTierItem",
              attribute_query=["code", "tier", "price_band", "label"],
              match_exp=Some(
                @core.BoolExp::atom(
                  "tier",
                  @core.MatchOp::eq(Json::string("gold")),
                ),
              ),
            ),
            @core.KeyedProjectionSourceSpec::new(
              alias_name="silver_src",
              record_name="KpTierItem",
              attribute_query=["code", "tier", "price_band", "label"],
              match_exp=Some(
                @core.BoolExp::atom(
                  "tier",
                  @core.MatchOp::eq(Json::string("silver")),
                ),
              ),
            ),
          ],
          key_properties=["code", "price_band"],
          callback_name="project_tier_view",
          data_deps=[
            @core.DataDepSpec::new(
              "badges",
              @core.DataDepKind::RecordDep(
                record_name="KpRefBadge",
                attribute_query=["badge_text"],
                match_exp=None,
              ),
            ),
          ],
        ),
      ),
    ),
    @core.ComputationBinding::new(
      id=Some("kp_sym_buddy_rel"),
      target=@core.BindingTarget::Relation("KpBuddyLink"),
      spec=@core.ComputationSpec::KeyedProjection(
        @core.KeyedProjectionSpec::single_source(
          record_name="KpBuddyEdgeSrc",
          key_properties=["source", "target"],
          callback_name="project_buddy_link",
        ),
      ),
    ),
    @core.ComputationBinding::new(
      id=Some("kp_rel_driven_summary"),
      target=@core.BindingTarget::Entity("KpFollowSummary"),
      spec=@core.ComputationSpec::KeyedProjection(
        @core.KeyedProjectionSpec::single_source(
          record_name="KpFollowRel",
          attribute_query=["source.name", "target.name", "kind"],
          key_properties=["pair_key"],
          callback_name="project_follow_summary",
        ),
      ),
    ),
  ])
  let schema = @core.Schema::compile([base_mod, rules_mod])
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_keyed_projection("project_tier_view", async fn(
    ctx,
    alias_name,
    rec,
    _deps,
  ) raise @runtime.RuntimeError {
    let code = match rec.get("code") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => return []
    }
    let band = rec.get("price_band").unwrap_or(kp_dec_sql("0.00"))
    // Accompanying Lookup inside callback via `ctx.find_one`
    let badge_text = match
      ctx.find_one(
        "KpRefBadge",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(alias_name)),
      ) {
      Some(b) =>
        match b.get("badge_text") {
          Some(@driver.SqlValue::Text(s)) => s
          _ => "NONE"
        }
      None => "NONE"
    }
    [
      @computations.TransformRowOutput::entity(
        Map([
          ("code", @driver.SqlValue::Text(code)),
          ("price_band", band),
          ("tier_tag", @driver.SqlValue::Text(alias_name)),
          ("badge_text", @driver.SqlValue::Text(badge_text)),
        ]),
      ),
    ]
  })
  cbs.register_keyed_projection("project_buddy_link", fn(
    _ctx,
    _alias,
    rec,
    _deps,
  ) {
    let l = match rec.get("left_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => return []
    }
    let r = match rec.get("right_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => return []
    }
    let note = rec.get("note").unwrap_or(@driver.SqlValue::Text(""))
    [
      @computations.TransformRowOutput::relation(
        source_id=l,
        target_id=r,
        properties=Map([("note", note)]),
      ),
    ]
  })
  cbs.register_keyed_projection("project_follow_summary", fn(
    _ctx,
    _alias,
    rec,
    _deps,
  ) {
    let sid = match rec.get("source_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => return []
    }
    let tid = match rec.get("target_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => return []
    }
    let sname = match rec.get("source.name") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => "?"
    }
    let tname = match rec.get("target.name") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => "?"
    }
    let kind = match rec.get("kind") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    [
      @computations.TransformRowOutput::entity(
        Map([
          ("pair_key", @driver.SqlValue::Text(sid + "->" + tid)),
          (
            "summary_text",
            @driver.SqlValue::Text(sname + ":" + kind + ":" + tname),
          ),
        ]),
      ),
    ]
  })

  let ctrl = @runtime.Controller::new(schema, drv)
  @computations.register_builtin_computations_on_controller(
    ctrl,
    callbacks=Some(cbs),
  )
  ctrl.setup()

  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "KpRefBadge",
      Map([
        ("id", @driver.SqlValue::Text("gold_src")),
        ("badge_text", @driver.SqlValue::Text("GOLD_VIP")),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "KpRefBadge",
      Map([
        ("id", @driver.SqlValue::Text("silver_src")),
        ("badge_text", @driver.SqlValue::Text("SILVER_STD")),
      ]),
    )

  // 1. Multi-alias same-record handover (`gold -> silver`) + Decimal natural key (`"10.5"` vs `"10.50"`):
  let tier_tbl = ctrl
    .storage(@kernel.Cap::mint())
    .table_map(@kernel.Cap::mint())
    .get_entity("KpTierView")
    .unwrap().table_name
  let it1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "KpTierItem",
      Map([
        ("id", @driver.SqlValue::Text("ti1")),
        ("code", @driver.SqlValue::Text("C1")),
        ("tier", @driver.SqlValue::Text("gold")),
        ("price_band", kp_dec_sql("10.5")),
        ("label", @driver.SqlValue::Text("one")),
      ]),
    )
  let tv_1 = ctrl.find_records("KpTierView")
  assert_eq(tv_1.length(), 1)
  let tv_pk_0 = tv_1[0].id().unwrap()
  assert_eq(tv_1[0].get("tier_tag"), Some(@driver.SqlValue::Text("gold_src")))
  assert_eq(tv_1[0].get("badge_text"), Some(@driver.SqlValue::Text("GOLD_VIP")))

  // Handover `ti1` from `gold` -> `silver` while keeping natural key `("C1", 10.50)`:
  // MUST emit strictly 0 DELETE and 0 INSERT, preserving `tv_pk_0`!
  spy.reset()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "KpTierItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(it1.id().unwrap())),
      Map([
        ("tier", @driver.SqlValue::Text("silver")),
        ("price_band", kp_dec_sql("10.50")),
      ]),
    )
  assert_eq(spy.count_deletes_on(tier_tbl), 0)
  assert_eq(spy.count_inserts_on(tier_tbl), 0)
  let tv_2 = ctrl.find_records("KpTierView")
  assert_eq(tv_2.length(), 1)
  assert_eq(tv_2[0].id().unwrap(), tv_pk_0)
  assert_eq(tv_2[0].get("tier_tag"), Some(@driver.SqlValue::Text("silver_src")))
  assert_eq(
    tv_2[0].get("badge_text"),
    Some(@driver.SqlValue::Text("SILVER_STD")),
  )

  // 2. Symmetric self-relation fan-in: `(u1, u2)` and `(u2, u1)` collide on same canonical natural key!
  let buddy_tbl = match
    ctrl
    .storage(@kernel.Cap::mint())
    .table_map(@kernel.Cap::mint())
    .get_relation("KpBuddyLink")
    .unwrap().layout {
    @storage.RelationLayout::JoinTable(table_name~, ..) => table_name
    _ => fail("expected JoinTable for KpBuddyLink")
  }
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "KpPerson",
      Map([
        ("id", @driver.SqlValue::Text("u1")),
        ("name", @driver.SqlValue::Text("Alice")),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "KpPerson",
      Map([
        ("id", @driver.SqlValue::Text("u2")),
        ("name", @driver.SqlValue::Text("Bob")),
      ]),
    )
  let b1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "KpBuddyEdgeSrc",
      Map([
        ("id", @driver.SqlValue::Text("be1")),
        ("left_id", @driver.SqlValue::Text("u1")),
        ("right_id", @driver.SqlValue::Text("u2")),
        ("note", @driver.SqlValue::Text("from-left")),
      ]),
    )
  let bl_1 = ctrl.find_relations("KpBuddyLink")
  assert_eq(bl_1.length(), 1)
  let bl_id_0 = bl_1[0].id().unwrap()

  // Reverse direction `(u2, u1)` fans into the SAME symmetric relation row!
  spy.reset()
  let b2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "KpBuddyEdgeSrc",
      Map([
        ("id", @driver.SqlValue::Text("be2")),
        ("left_id", @driver.SqlValue::Text("u2")),
        ("right_id", @driver.SqlValue::Text("u1")),
        ("note", @driver.SqlValue::Text("from-right")),
      ]),
    )
  assert_eq(spy.count_inserts_on(buddy_tbl), 0)
  assert_eq(spy.count_deletes_on(buddy_tbl), 0)
  let bl_2 = ctrl.find_relations("KpBuddyLink")
  assert_eq(bl_2.length(), 1)
  assert_eq(bl_2[0].id().unwrap(), bl_id_0)
  assert_eq(bl_2[0].get("note"), Some(@driver.SqlValue::Text("from-right")))

  // Delete `b2`: multiplicity > 0 (`b1` survives) -> 0 DELETE, `bl_id_0` preserved!
  spy.reset()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "KpBuddyEdgeSrc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(b2.id().unwrap())),
    )
  assert_eq(spy.count_deletes_on(buddy_tbl), 0)
  let bl_3 = ctrl.find_relations("KpBuddyLink")
  assert_eq(bl_3.length(), 1)
  assert_eq(bl_3[0].id().unwrap(), bl_id_0)
  assert_eq(bl_3[0].get("note"), Some(@driver.SqlValue::Text("from-left")))
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "KpBuddyEdgeSrc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(b1.id().unwrap())),
    )
  assert_eq(ctrl.find_relations("KpBuddyLink").length(), 0)

  // 3. Relation driving source with `source.name` / `target.name` hydration & endpoint update refresh
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "KpFollowRel",
      "u1",
      "u2",
      properties=Map([("kind", @driver.SqlValue::Text("mentor"))]),
    )
  let fs_1 = ctrl.find_records("KpFollowSummary")
  assert_eq(fs_1.length(), 1)
  let fs_pk_0 = fs_1[0].id().unwrap()
  assert_eq(
    fs_1[0].get("summary_text"),
    Some(@driver.SqlValue::Text("Alice:mentor:Bob")),
  )
  // Update endpoint entity `u2.name = "Bobby"` -> refreshes derived summary in place preserving `fs_pk_0`!
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "KpPerson",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("u2")),
      Map([("name", @driver.SqlValue::Text("Bobby"))]),
    )
  let fs_2 = ctrl.find_records("KpFollowSummary")
  assert_eq(fs_2.length(), 1)
  assert_eq(fs_2[0].id().unwrap(), fs_pk_0)
  assert_eq(
    fs_2[0].get("summary_text"),
    Some(@driver.SqlValue::Text("Alice:mentor:Bobby")),
  )
}

///|
async test "v2 KeyedProjection SQLite: multi-alias handover, Decimal key normalization, symmetric self-relation & relation-driven source" {
  let raw : &@driver.DatabaseDriver = (
    @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
  run_v2_kp_adversarial_edge_cases(raw)
  raw.close()
}

///|
async test "v2 KeyedProjection PG: multi-alias handover, Decimal key normalization, symmetric self-relation & relation-driven source" {
  @driver.with_isolated_pg_db("kp_adv_edges", async fn(pg) {
    run_v2_kp_adversarial_edge_cases(pg)
  })
}
