///|
/// Storage Physical Layer Acceptance & Differential Verification Suite:
/// Covers Decimal/CheckConstraint/Index/Naming DDL, overflow boundary checks, SQLite + PostgreSQL 18.4 catalog introspection,
/// 1,000-step Decimal(18, 6) precision/order/SUM/MIN/MAX/CHECK parity, >63B UTF-8 readable naming,
/// CheckConstraint double-layer enforcement & transaction rollback, explicit + Pass 5 + KeyedProjection
/// secondary indexes (including PG GIN live creation & HNSW DDL), and bad-oracle sensitivity self-checks.

///|
priv struct C01Prng {
  mut state : UInt32
}

///|
fn C01Prng::new(seed : UInt32) -> C01Prng {
  { state: seed, }
}

///|
fn C01Prng::next_u32(self : C01Prng) -> UInt32 {
  self.state = self.state + 0x6D2B79F5U
  let mut t = self.state
  t = (t ^ (t >> 15)) * (t | 1U)
  t = t ^ (t + (t ^ (t >> 7)) * (t | 61U))
  t ^ (t >> 14)
}

///|
fn C01Prng::next_range(self : C01Prng, bound : Int32) -> Int32 {
  if bound <= 0 {
    return 0
  }
  (self.next_u32() % bound.reinterpret_as_uint()).reinterpret_as_int()
}

///|
fn c01_dec(s : String) -> @core.DecimalValue raise {
  @core.DecimalValue::from_string(s)
}

///|
fn c01_utf8_len(s : String) -> Int32 {
  let mut total : Int32 = 0
  for c in s.to_array() {
    let cp = c.to_int()
    if cp <= 0x7f {
      total = total + 1
    } else if cp <= 0x7ff {
      total = total + 2
    } else if cp <= 0xffff {
      total = total + 3
    } else {
      total = total + 4
    }
  }
  total
}

///|
priv enum C01OracleFault {
  NoFault
  SqliteDecimalAsText
  MissingCheckConstraintDdl
  MissingSecondaryIndexDdl
  SwallowCheckViolation
  OverlongIdentifierNotTruncated
}

///|
fn verify_c01_oracle_invariants(
  ordered_amounts : Array[String],
  catalog_checks : Array[String],
  expected_check_name : String,
  catalog_indexes : Array[String],
  expected_index_names : Array[String],
  got_typed_check_violation : Bool,
  physical_identifiers : Array[String],
  fault : C01OracleFault,
) -> Result[Unit, String] {
  // 1. Decimal ordering invariant: numeric "-12.500000" < "9.500000" < "10.000000"
  let eff_order = match fault {
    C01OracleFault::SqliteDecimalAsText => {
      let bad = ordered_amounts.copy()
      bad.sort_by(fn(a, b) { a.lexical_compare(b) }) // SQLite TEXT BINARY lexicographic ordering breaks "10.000000" vs "9.500000"
      bad
    }
    _ => ordered_amounts
  }
  let mut idx_9_5 = -1
  let mut idx_10_0 = -1
  for i = 0; i < eff_order.length(); i = i + 1 {
    if eff_order[i] == "9.500000" {
      idx_9_5 = i
    }
    if eff_order[i] == "10.000000" {
      idx_10_0 = i
    }
  }
  if idx_9_5 < 0 || idx_10_0 < 0 || idx_9_5 >= idx_10_0 {
    return Err(
      "Decimal ORDER BY failed: expected 9.500000 before 10.000000, got [" +
      eff_order.join(", ") +
      "]",
    )
  }

  // 2. Physical CHECK constraint catalog presence
  let eff_checks = match fault {
    C01OracleFault::MissingCheckConstraintDdl => []
    _ => catalog_checks
  }
  if !eff_checks.contains(expected_check_name) {
    return Err(
      "missing physical CHECK constraint '" +
      expected_check_name +
      "' in database catalog",
    )
  }

  // 3. Physical secondary index catalog presence
  let eff_indexes = match fault {
    C01OracleFault::MissingSecondaryIndexDdl => []
    _ => catalog_indexes
  }
  for exp_idx in expected_index_names {
    if !eff_indexes.contains(exp_idx) {
      return Err(
        "missing physical secondary index '" + exp_idx + "' in database catalog",
      )
    }
  }

  // 4. Typed CheckConstraintViolation classification
  let eff_typed_chk = match fault {
    C01OracleFault::SwallowCheckViolation => false
    _ => got_typed_check_violation
  }
  if !eff_typed_chk {
    return Err(
      "CHECK constraint failure was not classified as StorageError::CheckConstraintViolation",
    )
  }

  // 5. All physical identifiers bounded to <= 63 UTF-8 bytes
  let eff_idents = match fault {
    C01OracleFault::OverlongIdentifierNotTruncated =>
      [
        "Entity_name_that_deliberately_exceeds_sixty_three_bytes_in_postgresql_12345",
      ]
    _ => physical_identifiers
  }
  for ident in eff_idents {
    if c01_utf8_len(ident) > 63 {
      return Err("physical identifier '" + ident + "' exceeds 63 UTF-8 bytes")
    }
  }
  Ok(())
}

///|
async fn introspect_table_indexes(
  driver : &@driver.DatabaseDriver,
  table_name : String,
) -> Array[(String, String)] {
  let out : Array[(String, String)] = []
  match driver.dialect() {
    @driver.Dialect::Sqlite => {
      let rows = driver.query(
        "SELECT name, COALESCE(sql, '') FROM sqlite_master WHERE type = 'index' AND tbl_name = ? ORDER BY name",
        [@driver.SqlValue::Text(table_name)],
      )
      for row in rows {
        match (row.get_at(0), row.get_at(1)) {
          (Some(@driver.SqlValue::Text(name)), Some(@driver.SqlValue::Text(sql))
          ) => out.push((name, sql))
          _ => ()
        }
      }
    }
    @driver.Dialect::Postgres => {
      let rows = driver.query(
        "SELECT indexname, indexdef FROM pg_indexes WHERE schemaname = current_schema() AND tablename = $1 ORDER BY indexname",
        [@driver.SqlValue::Text(table_name)],
      )
      for row in rows {
        match (row.get_at(0), row.get_at(1)) {
          (Some(@driver.SqlValue::Text(name)), Some(@driver.SqlValue::Text(sql))
          ) => out.push((name, sql))
          _ => ()
        }
      }
    }
  }
  out
}

///|
async fn introspect_table_checks(
  driver : &@driver.DatabaseDriver,
  table_name : String,
) -> Array[String] {
  let out : Array[String] = []
  match driver.dialect() {
    @driver.Dialect::Sqlite => {
      let rows = driver.query(
        "SELECT COALESCE(sql, '') FROM sqlite_master WHERE type = 'table' AND name = ?",
        [@driver.SqlValue::Text(table_name)],
      )
      if rows.length() > 0 {
        match rows[0].get_at(0) {
          Some(@driver.SqlValue::Text(sql)) => {
            // Extract all quoted CONSTRAINT "axiom_chk_..." names from CREATE TABLE SQL
            let marker = "CONSTRAINT \""
            let mlen = marker.length()
            let slen = sql.length()
            let mut pos = 0
            while pos + mlen <= slen {
              if sql[pos:pos + mlen].to_owned() == marker {
                let start = pos + mlen
                let mut end = start
                let chars = sql.to_array()
                while end < slen && chars[end] != '"' {
                  end = end + 1
                }
                if end > start {
                  out.push(sql[start:end].to_owned())
                }
                pos = end + 1
              } else {
                pos = pos + 1
              }
            }
          }
          _ => ()
        }
      }
    }
    @driver.Dialect::Postgres => {
      let rows = driver.query(
        "SELECT c.conname FROM pg_constraint c JOIN pg_class t ON t.oid = c.conrelid JOIN pg_namespace n ON n.oid = t.relnamespace WHERE n.nspname = current_schema() AND t.relname = $1 AND c.contype = 'c' ORDER BY c.conname",
        [@driver.SqlValue::Text(table_name)],
      )
      for row in rows {
        match row.get_at(0) {
          Some(@driver.SqlValue::Text(name)) => out.push(name)
          _ => ()
        }
      }
    }
  }
  out
}

///|
fn build_c01_decimal_and_check_schema() -> @core.Schema raise @core.SchemaError {
  let ledger = @core.Entity::new(
    "LedgerAccount",
    properties=[
      @core.Property::string("code", nullable=false),
      @core.Property::decimal("a", precision=18, scale=6, nullable=false),
      @core.Property::decimal("b", precision=18, scale=6, nullable=false),
      @core.Property::decimal("c", precision=18, scale=6, nullable=false),
      @core.Property::decimal("small_fee", precision=10, scale=2, nullable=true),
      @core.Property::string("status", nullable=false),
    ],
    check_constraints=[
      @core.CheckConstraint::new(
        "sum_within_cap",
        @core.ScalarExpr::lte(
          @core.ScalarExpr::add(
            @core.ScalarExpr::col("a"),
            @core.ScalarExpr::col("b"),
          ),
          @core.ScalarExpr::col("c"),
        ),
        violation_code=Some("LEDGER_CAP_EXCEEDED"),
      ),
      @core.CheckConstraint::new(
        "min_cap_floor",
        @core.ScalarExpr::gte(
          @core.ScalarExpr::col("c"),
          @core.ScalarExpr::decimal(
            @core.DecimalValue::from_string("-1000.000000") catch {
              _ => abort("unreachable")
            },
          ),
        ),
        violation_code=Some("CAP_BELOW_FLOOR"),
      ),
    ],
    indexes=[
      @core.IndexSpec::new("by_status_code", ["status", "code"]),
      @core.IndexSpec::new(
        "active_code_uniq",
        ["code"],
        unique=true,
        where_clause=Some(
          @core.BoolExp::atom(
            "status",
            @core.MatchOp::Eq(Json::string("active")),
          ),
        ),
      ),
    ],
  )
  let event_entity = @core.Entity::new(
    "TransferEvent",
    properties=[
      @core.Property::string("tenant_id", nullable=false),
      @core.Property::string("bucket_day", nullable=false),
      @core.Property::decimal("delta", precision=18, scale=6, nullable=false),
      @core.Property::int("seq", nullable=false),
    ],
    retention=Some(
      @core.EntityRetention::Cap(
        partition_by=["tenant_id"],
        retain_latest=100,
        order_by=["seq"],
        ttl=None,
      ),
    ),
  )
  let summary = @core.Entity::new("TransferSummary", properties=[
    @core.Property::string("tenant_id", nullable=false),
    @core.Property::string("bucket_day", nullable=false),
    @core.Property::decimal("total", precision=18, scale=6, nullable=true),
  ])
  let active_ledger = @core.Entity::filtered(
    "ActiveLedgerAccount",
    base_entity="LedgerAccount",
    match_exp=@core.BoolExp::atom(
      "status",
      @core.MatchOp::Eq(Json::string("active")),
    ),
  )
  let module_core = @core.SchemaModule::new(
    "c01_core",
    entities=[ledger, event_entity, summary, active_ledger],
    computation_bindings=[
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Entity("TransferSummary"),
        spec=@core.ComputationSpec::KeyedProjection(
          @core.KeyedProjectionSpec::single_source(
            record_name="TransferEvent",
            key_properties=["tenant_id", "bucket_day"],
            callback_name="project_transfer_summary",
            attribute_query=["tenant_id", "bucket_day", "delta"],
          ),
        ),
        id=Some("kp_transfer_summary"),
      ),
    ],
  )
  @core.Schema::compile([module_core])
}

///|
async fn run_c01_decimal_1000_ops_and_check_suite(
  driver : &@driver.DatabaseDriver,
) -> (Array[String], String, String, String) {
  let schema = build_c01_decimal_and_check_schema()
  let storage = @storage.ERStorage::new(schema, driver.dialect())
  storage.setup(driver)

  // Verify ColumnLogicalKind::Decimal(18, 6) replaced temporary Custom("decimal(...)")
  let em = storage
    .table_map(@kernel.Cap::mint())
    .get_entity("LedgerAccount")
    .unwrap()
  let col_a = em.column_by_property.get("a").unwrap()
  assert_eq(
    col_a.logical_kind,
    @storage.ColumnLogicalKind::Decimal(precision=18, scale=6),
  )
  assert_eq(col_a.sqlite_type, "INTEGER")
  assert_eq(col_a.postgres_type, "NUMERIC(18, 6)")

  // Verify physical column type in live database catalog
  match driver.dialect() {
    @driver.Dialect::Sqlite => {
      let info_rows = driver.query("PRAGMA table_info(\"LedgerAccount\")", [])
      let mut found_a = false
      for row in info_rows {
        if row.get_at(1) == Some(@driver.SqlValue::Text("a")) {
          assert_eq(row.get_at(2), Some(@driver.SqlValue::Text("INTEGER")))
          found_a = true
        }
      }
      assert_true(found_a)
    }
    @driver.Dialect::Postgres => {
      let info_rows = driver.query(
        "SELECT data_type, numeric_precision, numeric_scale FROM information_schema.columns WHERE table_schema = current_schema() AND table_name = 'LedgerAccount' AND column_name = 'a'",
        [],
      )
      assert_eq(info_rows.length(), 1)
      assert_eq(info_rows[0].get_at(0), Some(@driver.SqlValue::Text("numeric")))
      assert_eq(info_rows[0].get_at(1), Some(@driver.SqlValue::Int(18L)))
      assert_eq(info_rows[0].get_at(2), Some(@driver.SqlValue::Int(6L)))
    }
  }

  // 1. Insert canonical edge values: negatives, zero, cross-digit "9.500000" vs "10.000000"
  let seed_amounts = [
    "100.250000", "-12.500000", "10.000000", "9.500000", "0.000000", "-0.000001",
  ]
  let mut ref_sum = c01_dec("0.000000")
  let mut ref_min = c01_dec("999999999.000000")
  let mut ref_max = c01_dec("-999999999.000000")
  let events : Array[@storage.RecordMutationEvent] = []
  for i = 0; i < seed_amounts.length(); i = i + 1 {
    let a_val = c01_dec(seed_amounts[i])
    let b_val = c01_dec("1.250000")
    let c_val = a_val.add(b_val).add(c01_dec("10.000000"))
    let _ = storage.create(
      @kernel.Cap::mint(),
      driver,
      "LedgerAccount",
      Map([
        ("id", @driver.SqlValue::Text("seed_" + i.to_string())),
        ("code", @driver.SqlValue::Text("C_" + i.to_string())),
        ("a", @driver.SqlValue::Decimal(a_val)),
        ("b", @driver.SqlValue::Decimal(b_val)),
        ("c", @driver.SqlValue::Decimal(c_val)),
        ("small_fee", @driver.SqlValue::Decimal(c01_dec("9.50"))),
        ("status", @driver.SqlValue::Text("active")),
      ]),
      events,
    )
    ref_sum = ref_sum.add(a_val)
    if a_val.compare(ref_min) < 0 {
      ref_min = a_val
    }
    if a_val.compare(ref_max) > 0 {
      ref_max = a_val
    }
  }

  // Verify SQLite physical value for "9.500000" is exact 64-bit scaled INTEGER 9500000 (never TEXT)
  if driver.dialect() == @driver.Dialect::Sqlite {
    let raw_rows = driver.query(
      "SELECT typeof(\"a\"), \"a\" FROM \"LedgerAccount\" WHERE \"id\" = 'seed_3'",
      [],
    )
    assert_eq(raw_rows.length(), 1)
    assert_eq(raw_rows[0].get_at(0), Some(@driver.SqlValue::Text("integer")))
    assert_eq(raw_rows[0].get_at(1), Some(@driver.SqlValue::Int(9500000L)))
  }

  // Verify ORDER BY ASC on Decimal(18, 6) yields exact numerical order ("9.500000" < "10.000000")
  let sorted_recs = storage.find(
    driver,
    "LedgerAccount",
    modifier=Some(@storage.Modifier::new(order_by=[@storage.OrderBy::asc("a")])),
  )
  let ordered_strings : Array[String] = []
  for rec in sorted_recs {
    match rec.get("a") {
      Some(@driver.SqlValue::Decimal(d)) => ordered_strings.push(d.to_string())
      _ => fail("expected SqlValue::Decimal for LedgerAccount.a")
    }
  }
  assert_eq(ordered_strings, [
    "-12.500000", "-0.000001", "0.000000", "9.500000", "10.000000", "100.250000",
  ])

  // Verify cross-scale FieldRef ("a" = "small_fee" where a is scale 6, small_fee is scale 2)
  let eq_fee_recs = storage.find(
    driver,
    "LedgerAccount",
    match_exp=@storage.MatchExp::FieldRef(
      "a",
      @storage.FieldRefOp::Eq,
      "small_fee",
    ),
  )
  assert_eq(eq_fee_recs.length(), 1)
  assert_eq(eq_fee_recs[0].id(), Some("seed_3"))

  // Verify MatchExp::Gt / Between on Decimal(18, 6) with shorter-scale parameter "9.5"
  let gt_recs = storage.find(
    driver,
    "LedgerAccount",
    match_exp=@storage.MatchExp::Gt(
      "a",
      @driver.SqlValue::Decimal(c01_dec("9.5")),
    ),
    modifier=Some(@storage.Modifier::new(order_by=[@storage.OrderBy::asc("a")])),
  )
  assert_eq(gt_recs.length(), 2)
  assert_eq(
    gt_recs[0].get("a"),
    Some(@driver.SqlValue::Decimal(c01_dec("10.000000"))),
  )
  assert_eq(
    gt_recs[1].get("a"),
    Some(@driver.SqlValue::Decimal(c01_dec("100.250000"))),
  )

  // 2. 1,000 consecutive Decimal(18, 6) add/sub/mul/div_trunc operations persisted & reconciled
  let prng = C01Prng::new(20261209U)
  let mut acc = c01_dec("1000.000000")
  let op_rec = storage.create(
    @kernel.Cap::mint(),
    driver,
    "LedgerAccount",
    Map([
      ("id", @driver.SqlValue::Text("chain_acc")),
      ("code", @driver.SqlValue::Text("CHAIN")),
      ("a", @driver.SqlValue::Decimal(acc)),
      ("b", @driver.SqlValue::Decimal(c01_dec("0.000000"))),
      ("c", @driver.SqlValue::Decimal(c01_dec("999999999.999999"))),
      ("status", @driver.SqlValue::Text("archived")),
    ]),
    events,
  )
  assert_eq(op_rec.get("a"), Some(@driver.SqlValue::Decimal(acc)))
  for step = 0; step < 1000; step = step + 1 {
    let op = prng.next_range(4)
    let raw_micros = (prng.next_range(200000) + 1).to_int64()
    let operand = @core.DecimalValue::from_unscaled_int64(raw_micros, 6)
    acc = match op {
      0 => acc.add(operand)
      1 => acc.sub(operand)
      2 => {
        // Multiply by small factor 0.500000..1.500000 and rescale back to scale 6
        let factor_micros = (prng.next_range(1000000) + 500000).to_int64()
        let factor = @core.DecimalValue::from_unscaled_int64(factor_micros, 6)
        let prod = acc.mul(factor).rescale(6)
        // Keep accumulator well within Decimal(18, 6) cap across 1,000 steps
        if prod.abs().compare(c01_dec("5000000.000000")) > 0 {
          prod.div_trunc(c01_dec("10.000000"), 6)
        } else {
          prod
        }
      }
      _ => {
        let div_micros = (prng.next_range(500000) + 1000000).to_int64()
        let divisor = @core.DecimalValue::from_unscaled_int64(div_micros, 6)
        acc.div_trunc(divisor, 6)
      }
    }
    // Persist every 25th checkpoint and the final 1000th step to SQLite/PG & assert exact round-trip
    if step % 25 == 0 || step == 999 {
      let updated = storage.update(
        @kernel.Cap::mint(),
        driver,
        "LedgerAccount",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("chain_acc")),
        Map([("a", @driver.SqlValue::Decimal(acc))]),
        events,
      )
      assert_eq(updated.length(), 1)
      assert_eq(updated[0].get("a"), Some(@driver.SqlValue::Decimal(acc)))
    }
  }
  ref_sum = ref_sum.add(acc)
  if acc.compare(ref_min) < 0 {
    ref_min = acc
  }
  if acc.compare(ref_max) > 0 {
    ref_max = acc
  }

  // Verify SQL atomic_increment on Decimal(18, 6)
  let delta_inc = c01_dec("12.345678")
  let after_inc = storage.atomic_increment(
    @kernel.Cap::mint(),
    driver,
    @storage.AtomicTarget::RecordField(
      entity="LedgerAccount",
      record_id="chain_acc",
      property="a",
    ),
    @driver.SqlValue::Decimal(delta_inc),
  )
  let expected_after_inc = acc.add(delta_inc)
  assert_eq(after_inc, @driver.SqlValue::Decimal(expected_after_inc))
  ref_sum = ref_sum.add(delta_inc)
  if expected_after_inc.compare(ref_min) < 0 {
    ref_min = expected_after_inc
  }
  if expected_after_inc.compare(ref_max) > 0 {
    ref_max = expected_after_inc
  }

  // Verify SQL SUM / MIN / MAX match exact BigInt oracle digit-for-digit
  let agg_rows = driver.query(
    "SELECT SUM(\"a\") AS \"s\", MIN(\"a\") AS \"mn\", MAX(\"a\") AS \"mx\" FROM \"LedgerAccount\"",
    [],
  )
  assert_eq(agg_rows.length(), 1)
  let decode_agg = fn(raw : @driver.SqlValue) -> String raise {
    match @storage.decode_decimal_for_column(driver.dialect(), raw, 18, 6) {
      @driver.SqlValue::Decimal(d) => d.to_string()
      _ => fail("expected Decimal aggregate")
    }
  }
  let got_sum = decode_agg(agg_rows[0].get_at(0).unwrap())
  let got_min = decode_agg(agg_rows[0].get_at(1).unwrap())
  let got_max = decode_agg(agg_rows[0].get_at(2).unwrap())
  assert_eq(got_sum, ref_sum.to_string())
  assert_eq(got_min, ref_min.to_string())
  assert_eq(got_max, ref_max.to_string())

  // 3. CheckConstraint Layer 1 (ERStorage pre-write + transaction rollback)
  let mut got_typed_check = false
  try {
    let _ : Unit = @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(
      tx,
    ) {
      // First insert a valid record inside the same tx
      let _ = storage.create_in_tx(
        @kernel.Cap::mint(),
        tx,
        "LedgerAccount",
        Map([
          ("id", @driver.SqlValue::Text("rollback_canary")),
          ("code", @driver.SqlValue::Text("CANARY")),
          ("a", @driver.SqlValue::Decimal(c01_dec("1.000000"))),
          ("b", @driver.SqlValue::Decimal(c01_dec("2.000000"))),
          ("c", @driver.SqlValue::Decimal(c01_dec("5.000000"))),
          ("status", @driver.SqlValue::Text("draft")),
        ]),
        events,
      )
      // Second insert violates CHECK (a + b <= c): 6.5 + 4.0 = 10.5 > 10.0
      let _ = storage.create_in_tx(
        @kernel.Cap::mint(),
        tx,
        "LedgerAccount",
        Map([
          ("id", @driver.SqlValue::Text("bad_row")),
          ("code", @driver.SqlValue::Text("BAD")),
          ("a", @driver.SqlValue::Decimal(c01_dec("6.500000"))),
          ("b", @driver.SqlValue::Decimal(c01_dec("4.000000"))),
          ("c", @driver.SqlValue::Decimal(c01_dec("10.000000"))),
          ("status", @driver.SqlValue::Text("draft")),
        ]),
        events,
      )
    })
  } catch {
    @storage.StorageError::CheckConstraintViolation(
      entity~,
      constraint~,
      violation_code~,
      ..
    ) => {
      assert_eq(entity, "LedgerAccount")
      assert_eq(constraint, "sum_within_cap")
      assert_eq(violation_code, Some("LEDGER_CAP_EXCEEDED"))
      got_typed_check = true
    }
    _ => fail("expected CheckConstraintViolation")
  }
  assert_true(got_typed_check)
  // Verify rollback: rollback_canary must NOT exist!
  assert_eq(
    storage.find_one(
      driver,
      "LedgerAccount",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("rollback_canary")),
    ),
    None,
  )

  // 4. CheckConstraint Layer 2: physical DB constraint rejects BOTH:
  //    (a) ERStorage::atomic_increment (blind SQL UPDATE -> DB CHECK -> classify_managed_write_error -> CheckConstraintViolation)
  //    (b) raw SQL INSERT bypassing ERStorage -> DriverError::CheckViolation(constraint=Some("axiom_chk_..."))
  //    plus ERStorage::update Layer 1 violation & precision overflow check
  let mut got_update_chk = false
  try {
    let _ = storage.update(
      @kernel.Cap::mint(),
      driver,
      "LedgerAccount",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("seed_0")),
      Map([("c", @driver.SqlValue::Decimal(c01_dec("1.000000")))]),
      events,
    )
  } catch {
    @storage.StorageError::CheckConstraintViolation(
      entity~,
      constraint~,
      violation_code~,
      ..
    ) => {
      assert_eq(entity, "LedgerAccount")
      assert_eq(constraint, "sum_within_cap")
      assert_eq(violation_code, Some("LEDGER_CAP_EXCEEDED"))
      got_update_chk = true
    }
    _ => fail("expected CheckConstraintViolation on update")
  }
  assert_true(got_update_chk)

  // Layer 2 end-to-end via atomic_increment exceeding cap (bypasses Layer 1 pre-write check, hits real DB CHECK)
  let mut got_atomic_layer2_chk = false
  try {
    let _ = storage.atomic_increment(
      @kernel.Cap::mint(),
      driver,
      @storage.AtomicTarget::RecordField(
        entity="LedgerAccount",
        record_id="seed_0",
        property="a",
      ),
      @driver.SqlValue::Decimal(c01_dec("500.000000")),
    )
  } catch {
    @storage.StorageError::CheckConstraintViolation(
      entity~,
      constraint~,
      violation_code~,
      ..
    ) => {
      assert_eq(entity, "LedgerAccount")
      assert_eq(constraint, "sum_within_cap")
      assert_eq(violation_code, Some("LEDGER_CAP_EXCEEDED"))
      got_atomic_layer2_chk = true
    }
    _ => fail("expected Layer 2 CheckConstraintViolation on atomic_increment")
  }
  assert_true(got_atomic_layer2_chk)

  // Precision/scale overflow rejected consistently on both SQLite and PostgreSQL
  let mut got_scale_overflow = false
  try {
    let _ = storage.create(
      @kernel.Cap::mint(),
      driver,
      "LedgerAccount",
      Map([
        ("id", @driver.SqlValue::Text("scale_ovf")),
        ("code", @driver.SqlValue::Text("OVF")),
        ("a", @driver.SqlValue::Decimal(c01_dec("1.1234567"))),
        ("b", @driver.SqlValue::Decimal(c01_dec("0.000000"))),
        ("c", @driver.SqlValue::Decimal(c01_dec("10.000000"))),
        ("status", @driver.SqlValue::Text("draft")),
      ]),
      events,
    )
  } catch {
    @storage.StorageError::InvalidRecord(_) => got_scale_overflow = true
    _ => fail("expected InvalidRecord on Decimal(18,6) scale overflow")
  }
  assert_true(got_scale_overflow)

  // Raw SQL INSERT directly hitting physical DB CHECK constraint
  let expected_chk_phys = @storage.managed_check_constraint_name(
    "LedgerAccount", "sum_within_cap",
  )
  assert_eq(expected_chk_phys, "axiom_chk_LedgerAccount_sum_within_cap")
  let mut got_raw_db_check = false
  let (raw_sql, raw_params) = match driver.dialect() {
    @driver.Dialect::Sqlite =>
      (
        "INSERT INTO \"LedgerAccount\" (\"id\", \"code\", \"a\", \"b\", \"c\", \"status\") VALUES (?, ?, ?, ?, ?, ?)",
        [
          @driver.SqlValue::Text("raw_bad"),
          @driver.SqlValue::Text("RAW_BAD"),
          @driver.SqlValue::Int(7000000L),
          @driver.SqlValue::Int(4000000L),
          @driver.SqlValue::Int(10000000L),
          @driver.SqlValue::Text("draft"),
        ],
      )
    @driver.Dialect::Postgres =>
      (
        "INSERT INTO \"LedgerAccount\" (\"id\", \"code\", \"a\", \"b\", \"c\", \"status\") VALUES ($1, $2, $3, $4, $5, $6)",
        [
          @driver.SqlValue::Text("raw_bad"),
          @driver.SqlValue::Text("RAW_BAD"),
          @driver.SqlValue::Decimal(c01_dec("7.000000")),
          @driver.SqlValue::Decimal(c01_dec("4.000000")),
          @driver.SqlValue::Decimal(c01_dec("10.000000")),
          @driver.SqlValue::Text("draft"),
        ],
      )
  }
  try {
    let _ = driver.execute(raw_sql, raw_params)
  } catch {
    @driver.DriverError::CheckViolation(constraint~, ..) => {
      assert_eq(constraint, Some(expected_chk_phys))
      got_raw_db_check = true
    }
    _ => fail("expected raw DB DriverError::CheckViolation")
  }
  assert_true(got_raw_db_check)

  // 5. Catalog introspection for CHECK constraints + explicit / Pass 5 / KeyedProjection indexes
  let live_checks = introspect_table_checks(driver, "LedgerAccount")
  assert_true(live_checks.contains(expected_chk_phys))
  let ledger_indexes = introspect_table_indexes(driver, "LedgerAccount")
  let ledger_idx_names = ledger_indexes.map(fn(p) { p.0 })
  assert_true(ledger_idx_names.contains("idx_LedgerAccount_by_status_code"))
  assert_true(ledger_idx_names.contains("idx_LedgerAccount_active_code_uniq"))

  // Pass 5 inferred index on TransferEvent (from Retention::Cap partition_by=["tenant_id"], order_by=["seq"])
  let event_indexes = introspect_table_indexes(driver, "TransferEvent")
  let event_idx_names = event_indexes.map(fn(p) { p.0 })
  let mut has_pass5_inf = false
  for iname in event_idx_names {
    if iname.has_prefix("idx_inf_TransferEvent_") {
      has_pass5_inf = true
    }
  }
  assert_true(has_pass5_inf)

  // KeyedProjection automatic unique index (idx_kp_*) on TransferSummary + deduplication of Pass 5 non-unique
  let summary_mapping = storage
    .table_map(@kernel.Cap::mint())
    .get_entity("TransferSummary")
    .unwrap()
  let mut kp_idx_count = 0
  let mut inf_dup_count = 0
  let mut kp_phys_name = ""
  for idx in summary_mapping.indexes {
    match idx.source {
      @storage.ManagedIndexSource::KeyedProjection(..) => {
        kp_idx_count = kp_idx_count + 1
        assert_true(idx.unique)
        assert_eq(idx.columns, ["tenant_id", "bucket_day"])
        assert_true(idx.physical_name.has_prefix("idx_kp_"))
        kp_phys_name = idx.physical_name
      }
      @storage.ManagedIndexSource::Inferred(..) =>
        if idx.columns == ["tenant_id", "bucket_day"] {
          inf_dup_count = inf_dup_count + 1
        }
      _ => ()
    }
  }
  assert_eq(kp_idx_count, 1)
  assert_eq(inf_dup_count, 0)
  let summary_indexes = introspect_table_indexes(driver, "TransferSummary")
  let summary_idx_names = summary_indexes.map(fn(p) { p.0 })
  assert_true(summary_idx_names.contains(kp_phys_name))

  // Verify physical unique enforcement of KeyedProjection idx_kp_* index
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "TransferSummary",
    Map([
      ("id", @driver.SqlValue::Text("kp_1")),
      ("tenant_id", @driver.SqlValue::Text("t1")),
      ("bucket_day", @driver.SqlValue::Text("2026-12-09")),
      ("total", @driver.SqlValue::Decimal(c01_dec("50.000000"))),
    ]),
    events,
  )
  let mut saw_kp_unique_err = false
  try {
    let _ = storage.create(
      @kernel.Cap::mint(),
      driver,
      "TransferSummary",
      Map([
        ("id", @driver.SqlValue::Text("kp_2")),
        ("tenant_id", @driver.SqlValue::Text("t1")),
        ("bucket_day", @driver.SqlValue::Text("2026-12-09")),
        ("total", @driver.SqlValue::Decimal(c01_dec("60.000000"))),
      ]),
      events,
    )
  } catch {
    @storage.StorageError::Driver(@driver.DriverError::UniqueViolation(..)) =>
      saw_kp_unique_err = true
    _ => fail("expected UniqueViolation on KeyedProjection unique key")
  }
  assert_true(saw_kp_unique_err)

  // 6. Verify storage DDL oracle positive & negative bad-oracle sensitivity
  let all_phys_idents : Array[String] = [
    em.table_name,
    expected_chk_phys,
    kp_phys_name,
    "idx_LedgerAccount_by_status_code",
  ]
  assert_eq(
    verify_c01_oracle_invariants(
      ordered_strings,
      live_checks,
      expected_chk_phys,
      ledger_idx_names,
      ["idx_LedgerAccount_by_status_code", "idx_LedgerAccount_active_code_uniq"],
      got_typed_check,
      all_phys_idents,
      C01OracleFault::NoFault,
    ),
    Ok(()),
  )
  for
    fault in [
      C01OracleFault::SqliteDecimalAsText,
      C01OracleFault::MissingCheckConstraintDdl,
      C01OracleFault::MissingSecondaryIndexDdl,
      C01OracleFault::SwallowCheckViolation,
      C01OracleFault::OverlongIdentifierNotTruncated,
    ] {
    match
      verify_c01_oracle_invariants(
        ordered_strings,
        live_checks,
        expected_chk_phys,
        ledger_idx_names,
        [
          "idx_LedgerAccount_by_status_code", "idx_LedgerAccount_active_code_uniq",
        ],
        got_typed_check,
        all_phys_idents,
        fault,
      ) {
      Ok(_) => fail("bad-oracle sensitivity failed: fault was not caught")
      Err(_) => ()
    }
  }
  (ordered_strings, got_sum, got_min, got_max)
}

///|
async test "Decimal(18,6) 1000-op parity, CheckConstraint double-layer & rollback, Pass 5 + KeyedProjection indexes & bad-oracle self-check (SQLite + PG)" {
  let sqlite_drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let (sq_order, sq_sum, sq_min, sq_max) = run_c01_decimal_1000_ops_and_check_suite(
    sqlite_drv,
  )
  sqlite_drv.close()

  let _ : Unit = @driver.with_isolated_pg_db("c01_dec_chk", max_connections=4, async fn(
    pg,
  ) {
    let pg_drv : &@driver.DatabaseDriver = pg
    let (pg_order, pg_sum, pg_min, pg_max) = run_c01_decimal_1000_ops_and_check_suite(
      pg_drv,
    )
    // Digit-for-digit parity between SQLite 64-bit fixed-point INTEGER and PostgreSQL NUMERIC(18,6)
    assert_eq(sq_order, pg_order)
    assert_eq(sq_sum, pg_sum)
    assert_eq(sq_min, pg_min)
    assert_eq(sq_max, pg_max)
  })
}

///|
async test "Decimal precision > 18 rejected on SQLite with Unsupported and works natively on PostgreSQL" {
  let high_prec_schema = @core.Schema::new(entities=[
    @core.Entity::new("TreasuryVault", properties=[
      @core.Property::decimal("amount", precision=19, scale=4, nullable=false),
    ]),
  ])
  // SQLite must explicitly reject precision > 18 on setup AND direct codec
  let sq_drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let sq_store = @storage.ERStorage::new(
    high_prec_schema,
    @driver.Dialect::Sqlite,
  )
  let mut sq_setup_unsupported = false
  sq_store.setup(sq_drv) catch {
    @storage.StorageError::Unsupported(_) => sq_setup_unsupported = true
    _ => fail("expected StorageError::Unsupported on SQLite Decimal(19,4)")
  }
  assert_true(sq_setup_unsupported)
  let mut sq_codec_unsupported = false
  try {
    let _ = @storage.encode_decimal_for_column(
      @driver.Dialect::Sqlite,
      @driver.SqlValue::Decimal(c01_dec("123456789012345.6789")),
      19,
      4,
    )
  } catch {
    @storage.StorageError::Unsupported(_) => sq_codec_unsupported = true
    _ => fail("expected Unsupported on encode_decimal_for_column")
  }
  assert_true(sq_codec_unsupported)
  sq_drv.close()

  // PostgreSQL natively handles NUMERIC(19, 4)
  let _ : Unit = @driver.with_isolated_pg_db("c01_dec19", max_connections=4, async fn(
    pg,
  ) {
    let pg_drv : &@driver.DatabaseDriver = pg
    let pg_store = @storage.ERStorage::new(
      high_prec_schema,
      @driver.Dialect::Postgres,
    )
    pg_store.setup(pg_drv)
    let events : Array[@storage.RecordMutationEvent] = []
    let big_val = c01_dec("123456789012345.6789")
    let rec = pg_store.create(
      @kernel.Cap::mint(),
      pg_drv,
      "TreasuryVault",
      Map([
        ("id", @driver.SqlValue::Text("v1")),
        ("amount", @driver.SqlValue::Decimal(big_val)),
      ]),
      events,
    )
    assert_eq(rec.get("amount"), Some(@driver.SqlValue::Decimal(big_val)))
    let loaded = pg_store.find_one(
      pg_drv,
      "TreasuryVault",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("v1")),
    )
    assert_eq(
      loaded.unwrap().get("amount"),
      Some(@driver.SqlValue::Decimal(big_val)),
    )
  })
}

///|
async test "Readable physical naming (>63B ASCII & multi-byte UTF-8 truncation + short hash) & GIN/HNSW DDL on SQLite and PostgreSQL" {
  // 1. Direct readable_physical_identifier contract tests
  assert_eq(@storage.readable_physical_identifier("", "OrderItem"), "OrderItem")
  assert_eq(
    @storage.readable_physical_identifier("idx", "OrderItem_status"),
    "idx_OrderItem_status",
  )
  let long_ascii_a = "VeryLongEntityNameExceedingPostgreSqlSixtyThreeByteLimitAlphaVersionOne"
  let long_ascii_b = "VeryLongEntityNameExceedingPostgreSqlSixtyThreeByteLimitAlphaVersionTwo"
  let phys_a = @storage.readable_physical_identifier("", long_ascii_a)
  let phys_b = @storage.readable_physical_identifier("", long_ascii_b)
  assert_true(c01_utf8_len(phys_a) <= 63)
  assert_true(c01_utf8_len(phys_b) <= 63)
  assert_true(phys_a.has_prefix("VeryLongEntityNameExceedingPostgreSql"))
  assert_true(phys_a != phys_b)

  // Multi-byte UTF-8 truncation never splits characters and stays <= 63 bytes
  let long_utf8 = "订单结算账本明细记录表_超长多字节中文标识符测试前缀_验证截断与确定性短哈希"
  assert_true(c01_utf8_len(long_utf8) > 63)
  let phys_utf8 = @storage.readable_physical_identifier("idx", long_utf8)
  assert_true(c01_utf8_len(phys_utf8) <= 63)
  assert_true(phys_utf8.has_prefix("idx_订单"))

  // 2. End-to-end >63B entity/column/check/index setup + CRUD on BOTH SQLite and real PG 18.4
  let long_col = "very_long_property_column_name_exceeding_sixty_three_bytes_in_postgres_01"
  let long_schema = @core.Schema::new(entities=[
    @core.Entity::new(
      long_ascii_a,
      properties=[
        @core.Property::int(long_col, nullable=false),
        @core.Property::string("label", nullable=false),
      ],
      check_constraints=[
        @core.CheckConstraint::new(
          "very_long_check_constraint_name_for_boundary_testing_01",
          @core.ScalarExpr::gte(
            @core.ScalarExpr::col(long_col),
            @core.ScalarExpr::int(0L),
          ),
        ),
      ],
      indexes=[
        @core.IndexSpec::new(
          "very_long_secondary_index_name_for_boundary_testing_01",
          [long_col, "label"],
        ),
      ],
    ),
  ])
  let run_long_crud = async fn(drv : &@driver.DatabaseDriver) -> Unit {
    let store = @storage.ERStorage::new(long_schema, drv.dialect())
    let em = store
      .table_map(@kernel.Cap::mint())
      .get_entity(long_ascii_a)
      .unwrap()
    assert_true(c01_utf8_len(em.table_name) <= 63)
    assert_true(em.table_name.has_prefix("VeryLongEntityName"))
    let col = em.column_by_property.get(long_col).unwrap()
    assert_true(c01_utf8_len(col.column_name) <= 63)
    assert_true(col.column_name.has_prefix("very_long_property"))
    store.setup(drv)
    let evs : Array[@storage.RecordMutationEvent] = []
    let created = store.create(
      @kernel.Cap::mint(),
      drv,
      long_ascii_a,
      Map([
        ("id", @driver.SqlValue::Text("l1")),
        (long_col, @driver.SqlValue::Int(42L)),
        ("label", @driver.SqlValue::Text("ok")),
      ]),
      evs,
    )
    assert_eq(created.get(long_col), Some(@driver.SqlValue::Int(42L)))
    let found = store.find_one(
      drv,
      long_ascii_a,
      @storage.MatchExp::Eq(long_col, @driver.SqlValue::Int(42L)),
    )
    assert_eq(found.unwrap().id(), Some("l1"))
  }
  let sq_long : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_long_crud(sq_long)
  sq_long.close()

  // 3. PG 18.4 live GIN index creation + pg_indexes introspection + HNSW DDL compilation + SQLite Unsupported
  let gin_schema = @core.Schema::new(entities=[
    @core.Entity::new(
      "Document",
      properties=[
        @core.Property::string("title", nullable=false),
        @core.Property::json("tags", nullable=false),
      ],
      indexes=[
        @core.IndexSpec::new(
          "tags_gin",
          ["tags"],
          index_method=@core.IndexMethod::Gin,
        ),
      ],
    ),
  ])
  // SQLite must reject GIN index with StorageError::Unsupported
  let sq_gin : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let sq_gin_store = @storage.ERStorage::new(
    gin_schema,
    @driver.Dialect::Sqlite,
  )
  let mut saw_sq_gin_unsup = false
  sq_gin_store.setup(sq_gin) catch {
    @storage.StorageError::Unsupported(_) => saw_sq_gin_unsup = true
    _ => fail("expected Unsupported for SQLite GIN index")
  }
  assert_true(saw_sq_gin_unsup)
  sq_gin.close()

  // HNSW DDL compilation contract (PostgreSQL exact SQL vs SQLite Unsupported)
  let hnsw_spec : @storage.ManagedIndexSpec = {
    record_name: "EmbeddingDoc",
    table_name: "EmbeddingDoc",
    index_name: "emb_hnsw",
    physical_name: @storage.managed_index_name("EmbeddingDoc", "emb_hnsw"),
    properties: ["embedding"],
    columns: ["embedding"],
    unique: false,
    where_clause: None,
    index_method: @core.IndexMethod::Hnsw(
      metric=@core.VectorMetric::Cosine,
      m=16,
      ef_construction=64,
    ),
    source: @storage.ManagedIndexSource::Explicit,
    skip_if_unsupported: false,
  }
  let pg_hnsw_ddl = @storage.compile_managed_index_ddl(
    @storage.SchemaDialect::postgres(),
    hnsw_spec,
    Map([]),
  )
  assert_eq(
    pg_hnsw_ddl, "CREATE INDEX IF NOT EXISTS \"idx_EmbeddingDoc_emb_hnsw\" ON \"EmbeddingDoc\" USING hnsw (\"embedding\" vector_cosine_ops) WITH (m = 16, ef_construction = 64)",
  )
  let mut saw_sq_hnsw_unsup = false
  try {
    let _ = @storage.compile_managed_index_ddl(
      @storage.SchemaDialect::sqlite(),
      hnsw_spec,
      Map([]),
    )
  } catch {
    @storage.StorageError::Unsupported(_) => saw_sq_hnsw_unsup = true
    _ => fail("expected Unsupported for SQLite HNSW index")
  }
  assert_true(saw_sq_hnsw_unsup)

  // Real PostgreSQL 18.4: >63B CRUD + live GIN index creation & pg_indexes introspection
  let _ : Unit = @driver.with_isolated_pg_db(
    "c01_long_gin",
    max_connections=4,
    async fn(pg) {
      let pg_drv : &@driver.DatabaseDriver = pg
      run_long_crud(pg_drv)

      let pg_gin_store = @storage.ERStorage::new(
        gin_schema,
        @driver.Dialect::Postgres,
      )
      pg_gin_store.setup(pg_drv)
      let doc_indexes = introspect_table_indexes(pg_drv, "Document")
      let mut found_gin = false
      for pair in doc_indexes {
        if pair.0 == "idx_Document_tags_gin" && pair.1.contains("USING gin") {
          found_gin = true
        }
      }
      assert_true(found_gin)
    },
  )
}
