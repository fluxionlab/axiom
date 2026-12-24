///|
/// Axiom v2 Column Promotion & Audited Computation Takeover Contract Suite:
/// - PostgreSQL native `ALTER COLUMN TYPE` lossless promotion (`Int -> Float`,
///   `Int -> Decimal(p,s)`, `Decimal(p1,s1) -> Decimal(p2,s2)`), nullability relaxation/tightening,
///   `CheckConstraint` evolution, join-table promotion, and negative rollback controls (real PG 18.4).
/// - SQLite exact fixed-point scaling atomic shadow table rebuild (memory + file DB),
///   foreign-key / secondary index / `UniqueConstraint` / `NonNullConstraint` / `CheckConstraint`
///   reattachment, `PRAGMA foreign_key_check` empty assertion, `Int64::min` + precision overflow
/// pre-check, `Decimal(p > 18)` `DialectCapability`, and fault-injected kill-resume with
///   guaranteed `PRAGMA foreign_keys == 1` recovery.
/// - Exhaustive lossy/narrowing/cross-family fail-closed blocking (`UnsupportedDestructiveSchemaChange`
///   / `PhysicalLayoutChange`) and SQLite `NonNullConstraint` `DialectCapability` preservation
///   contrasted against SQLite `CheckConstraint` atomic shadow rebuild (SQLite + real PG 18.4).
/// - `TakeoverWithBackfill` (incl. legacy `"discard-and-rebuild"` compatibility alias &
///   `TakeoverTargetType::Properties` multi-column targets) across `Lookup`, `Keyed GroupBy`
///   (`Count`/`Summation`/`Min`/`Max`), and `RecordStateMachine` + downstream propagation and
///   post-takeover live write parity against a fresh DB (SQLite + real PG 18.4).
/// - `TakeoverPreserveExisting` positive suite: preserves existing folded values without
///   overwriting, clears stale `_RealDictionary_` internal caches, syncs `StateMachine` `__axiom_sm__`,
///   requires zero `EventRebuildHandler`, and converges accurately on first post-takeover incremental
///   writes matching a fresh DB (SQLite + real PG 18.4).
/// - `TakeoverPreserveExisting` & Takeover negative fail-closed guards: non-null (`nullable=false`
///   & `NonNullConstraint`), illegal `StateMachine`/`RecordStateMachine` states, invalid `version`/`fence`,
///   `CheckConstraint` violation via `@storage.compile_check_constraint_ddl` (`WHERE NOT (<expr>)`),
///   invalid strategy literals, missing takeover approvals, and full atomic rollback verification
///   (SQLite + real PG 18.4).

///|
fn c02_dec(s : String) -> @core.DecimalValue {
  @core.DecimalValue::from_string(s) catch {
    _ => abort("invalid decimal literal in C02 test: " + s)
  }
}

///|
fn c02_default_decisions(diff : MigrationDiff) -> Array[MigrationDecision] {
  let out : Array[MigrationDecision] = []
  for req in diff.required_decisions {
    match req {
      MigrationDecisionRequirement::Computation(
        id~,
        data_context~,
        recommended_decision~,
        ..
      ) =>
        out.push(
          MigrationDecision::Computation(
            id~,
            data_context~,
            decision=match recommended_decision {
              ComputationDecisionKind::Unrebuildable =>
                ComputationDecisionKind::Unrebuildable
              _ => ComputationDecisionKind::Changed
            },
            reason="C02 approved",
          ),
        )
      MigrationDecisionRequirement::ConstraintRemoval(
        table_name~,
        physical_name~,
        constraint_kind~,
        previous_definition~,
        record_name~,
        constraint_name~,
        ..
      ) =>
        out.push(
          MigrationDecision::ConstraintRemoval(
            table_name~,
            physical_name~,
            constraint_kind~,
            previous_definition~,
            record_name~,
            constraint_name~,
            reason="C02 approved constraint evolution",
          ),
        )
      _ => ()
    }
  }
  out
}

///|
async fn c02_sqlite_pragma_foreign_keys(
  driver : &@driver.DatabaseDriver,
) -> Int64 {
  let rows = driver.query("PRAGMA foreign_keys", [])
  assert_true(rows.length() > 0)
  match rows[0].get_at(0) {
    Some(v) => sql_value_to_int64(v)
    None => -1L
  }
}

///|
async fn c02_sqlite_pragma_fk_check_count(
  driver : &@driver.DatabaseDriver,
) -> Int32 {
  let rows = driver.query("PRAGMA foreign_key_check", [])
  rows.length()
}

///|
fn c02_row_dec_str(row : @storage.Record, prop : String) -> String {
  match row.get(prop) {
    Some(@driver.SqlValue::Decimal(d)) => d.to_string()
    other =>
      fail_str(
        "expected Decimal for " + prop + ", got " + @debug.to_string(other),
      )
  }
}

///|
fn fail_str(msg : String) -> String {
  abort(msg)
}

///|
fn build_c02_pg_v1_schema() -> @core.Schema raise @core.SchemaError {
  let customer = @core.Entity::new("PgCust", properties=[
    @core.Property::string("name", nullable=false),
  ])
  let tag = @core.Entity::new("PgTag", properties=[
    @core.Property::string("label", nullable=false),
  ])
  let ledger = @core.Entity::new(
    "PgLedger",
    properties=[
      @core.Property::string("code", nullable=false),
      @core.Property::int("raw_units", nullable=false),
      @core.Property::int("amount", nullable=false),
      @core.Property::string("memo", nullable=false),
      @core.Property::int("bonus", nullable=true),
    ],
    constraints=[@core.UniqueConstraint::new("uniq_code", ["code"])],
    check_constraints=[
      @core.CheckConstraint::new(
        "amount_floor",
        @core.ScalarExpr::gte(
          @core.ScalarExpr::col("amount"),
          @core.ScalarExpr::int(-10000L),
        ),
      ),
    ],
    indexes=[@core.IndexSpec::new("by_amount", ["amount"])],
  )
  let rel_cust = @core.Relation::new(
    name=Some("PgLedgerCust"),
    source="PgLedger",
    source_property="customer",
    target="PgCust",
    target_property="ledgers",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let rel_tags = @core.Relation::new(
    name=Some("PgLedgerTag"),
    source="PgLedger",
    source_property="tags",
    target="PgTag",
    target_property="ledgers",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::int("weight", nullable=false)],
  )
  @core.Schema::new(entities=[customer, tag, ledger], relations=[
    rel_cust, rel_tags,
  ])
}

///|
fn build_c02_pg_v2_schema() -> @core.Schema raise @core.SchemaError {
  let customer = @core.Entity::new("PgCust", properties=[
    @core.Property::string("name", nullable=false),
  ])
  let tag = @core.Entity::new("PgTag", properties=[
    @core.Property::string("label", nullable=false),
  ])
  let ledger = @core.Entity::new(
    "PgLedger",
    properties=[
      @core.Property::string("code", nullable=false),
      @core.Property::float("raw_units", nullable=false),
      @core.Property::decimal("amount", precision=10, scale=2, nullable=false),
      @core.Property::string("memo", nullable=true),
      @core.Property::decimal("bonus", precision=12, scale=2, nullable=true),
    ],
    constraints=[@core.UniqueConstraint::new("uniq_code", ["code"])],
    check_constraints=[
      @core.CheckConstraint::new(
        "amount_floor",
        @core.ScalarExpr::gte(
          @core.ScalarExpr::col("amount"),
          @core.ScalarExpr::decimal(c02_dec("-5000.00")),
        ),
      ),
    ],
    indexes=[@core.IndexSpec::new("by_amount", ["amount"])],
  )
  let rel_cust = @core.Relation::new(
    name=Some("PgLedgerCust"),
    source="PgLedger",
    source_property="customer",
    target="PgCust",
    target_property="ledgers",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let rel_tags = @core.Relation::new(
    name=Some("PgLedgerTag"),
    source="PgLedger",
    source_property="tags",
    target="PgTag",
    target_property="ledgers",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::decimal("weight", precision=10, scale=2, nullable=false),
    ],
  )
  @core.Schema::new(entities=[customer, tag, ledger], relations=[
    rel_cust, rel_tags,
  ])
}

///|
fn build_c02_pg_v3_schema(
  tighten_memo~ : Bool = true,
  amount_floor_str~ : String = "-10000.0000",
  amount_precision~ : Int32 = 18,
  amount_scale~ : Int32 = 4,
) -> @core.Schema raise @core.SchemaError {
  let customer = @core.Entity::new("PgCust", properties=[
    @core.Property::string("name", nullable=false),
  ])
  let tag = @core.Entity::new("PgTag", properties=[
    @core.Property::string("label", nullable=false),
  ])
  let ledger = @core.Entity::new(
    "PgLedger",
    properties=[
      @core.Property::string("code", nullable=false),
      @core.Property::float("raw_units", nullable=false),
      @core.Property::decimal(
        "amount",
        precision=amount_precision,
        scale=amount_scale,
        nullable=false,
      ),
      @core.Property::string("memo", nullable=!tighten_memo),
      @core.Property::decimal("bonus", precision=12, scale=2, nullable=true),
    ],
    constraints=[@core.UniqueConstraint::new("uniq_code", ["code"])],
    check_constraints=[
      @core.CheckConstraint::new(
        "amount_floor",
        @core.ScalarExpr::gte(
          @core.ScalarExpr::col("amount"),
          @core.ScalarExpr::decimal(c02_dec(amount_floor_str)),
        ),
      ),
    ],
    indexes=[@core.IndexSpec::new("by_amount", ["amount"])],
  )
  let rel_cust = @core.Relation::new(
    name=Some("PgLedgerCust"),
    source="PgLedger",
    source_property="customer",
    target="PgCust",
    target_property="ledgers",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let rel_tags = @core.Relation::new(
    name=Some("PgLedgerTag"),
    source="PgLedger",
    source_property="tags",
    target="PgTag",
    target_property="ledgers",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::decimal("weight", precision=14, scale=4, nullable=false),
    ],
  )
  @core.Schema::new(entities=[customer, tag, ledger], relations=[
    rel_cust, rel_tags,
  ])
}

///|
async test "PG native ALTER COLUMN TYPE lossless promotions, nullability & CheckConstraint evolution + rollback controls (real PG 18.4)" {
  let _ : Unit = @driver.with_isolated_pg_db(
    "c02_01_pg_promo",
    max_connections=4,
    async fn(pg) {
      let driver : &@driver.DatabaseDriver = pg
      let engine = MigrationEngine::new()
      let clock = @runtime.ManualClock::new(initial_ms=20000L)

      let s1 = build_c02_pg_v1_schema()
      let c1 = @computations.new_controller(s1, driver, clock~)
      let _ = engine.setup(c1, options=SetupMigrationOptions::install())

      let cust = c1
        .test_writer(@test_support.TestCap::mint())
        .create_fact("PgCust", Map([("name", @driver.SqlValue::Text("Acme"))]))
      let cust_id = cust.id().unwrap()
      let tag = c1
        .test_writer(@test_support.TestCap::mint())
        .create_fact("PgTag", Map([("label", @driver.SqlValue::Text("vip"))]))
      let tag_id = tag.id().unwrap()

      let l1 = c1
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "PgLedger",
          Map([
            ("code", @driver.SqlValue::Text("L-POS")),
            ("raw_units", @driver.SqlValue::Int(42L)),
            ("amount", @driver.SqlValue::Int(99999999L)),
            ("memo", @driver.SqlValue::Text("max-8-digits")),
            ("bonus", @driver.SqlValue::Int(250L)),
            ("customer", @driver.SqlValue::Text(cust_id)),
          ]),
        )
      let l2 = c1
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "PgLedger",
          Map([
            ("code", @driver.SqlValue::Text("L-NEG")),
            ("raw_units", @driver.SqlValue::Int(-7L)),
            ("amount", @driver.SqlValue::Int(-15L)),
            ("memo", @driver.SqlValue::Text("negative")),
            ("bonus", @driver.SqlValue::Null),
            ("customer", @driver.SqlValue::Text(cust_id)),
          ]),
        )
      let l3 = c1
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "PgLedger",
          Map([
            ("code", @driver.SqlValue::Text("L-ZERO")),
            ("raw_units", @driver.SqlValue::Int(0L)),
            ("amount", @driver.SqlValue::Int(0L)),
            ("memo", @driver.SqlValue::Text("zero")),
            ("bonus", @driver.SqlValue::Int(0L)),
            ("customer", @driver.SqlValue::Text(cust_id)),
          ]),
        )
      let _ = c1
        .test_writer(@test_support.TestCap::mint())
        .create_relation(
          "PgLedgerTag",
          l1.id().unwrap(),
          tag_id,
          properties=Map([("weight", @driver.SqlValue::Int(15L))]),
        )

      // Negative control 1 (PG overflow): Int(99999999) -> Decimal(6, 2) overflows NUMERIC(6,2)
      let s_overflow = @core.Schema::new(
        entities=[
          @core.Entity::new("PgCust", properties=[
            @core.Property::string("name", nullable=false),
          ]),
          @core.Entity::new("PgTag", properties=[
            @core.Property::string("label", nullable=false),
          ]),
          @core.Entity::new(
            "PgLedger",
            properties=[
              @core.Property::string("code", nullable=false),
              @core.Property::int("raw_units", nullable=false),
              @core.Property::decimal(
                "amount",
                precision=6,
                scale=2,
                nullable=false,
              ),
              @core.Property::string("memo", nullable=false),
              @core.Property::int("bonus", nullable=true),
            ],
            constraints=[@core.UniqueConstraint::new("uniq_code", ["code"])],
            check_constraints=[
              @core.CheckConstraint::new(
                "amount_floor",
                @core.ScalarExpr::gte(
                  @core.ScalarExpr::col("amount"),
                  @core.ScalarExpr::int(-10000L),
                ),
              ),
            ],
            indexes=[@core.IndexSpec::new("by_amount", ["amount"])],
          ),
        ],
        relations=s1.relations,
      )
      let c_ov = @computations.new_controller(s_overflow, driver, clock~)
      let diff_ov = engine.generate_migration_diff(c_ov)
      assert_eq(diff_ov.safety.blocking_changes, [])
      let mut got_pg_overflow = false
      try {
        let _ = engine.migrate(
          c_ov,
          options=MigrationOptions::new(
            approved_diff=Some(
              approve_migration_diff(diff_ov, c02_default_decisions(diff_ov)),
            ),
          ),
        )
      } catch {
        MigrationError::Driver(@driver.DriverError::QueryFailed(sqlstate~, ..)) => {
          assert_eq(sqlstate, Some("22003"))
          got_pg_overflow = true
        }
        other =>
          fail("expected PG 22003 numeric overflow, got: " + other.message())
      }
      assert_true(got_pg_overflow)
      // Clean failed unfinished run record before continuing positive test
      let _ = driver.execute("DELETE FROM \"_MigrationRunState_\"", [])
      assert_eq(
        load_migration_manifest(driver).unwrap().model_hash,
        engine.build_manifest(s1).model_hash,
      )

      // Positive v1 -> v2: Int->Float, Int->Decimal(10,2), Int->Decimal(12,2) w/ NULL,
      // NullableRelaxed(memo), CheckConstraint tightened (-10000 -> -5000.00), join table weight Int->Decimal(10,2)
      let s2 = build_c02_pg_v2_schema()
      let c2 = @computations.new_controller(s2, driver, clock~)
      let diff12 = engine.generate_migration_diff(c2)
      assert_eq(diff12.safety.blocking_changes, [])
      assert_false(diff12.compatibility.compatible)
      let mut saw_int_float = false
      let mut saw_int_dec = false
      let mut saw_null_relax = false
      for ch in diff12.changes {
        match ch {
          MigrationChange::ColumnPromotion(
            column_name="raw_units",
            evolution_kind=ColumnEvolutionKind::IntToFloat,
            ..
          ) => saw_int_float = true
          MigrationChange::ColumnPromotion(
            column_name="amount",
            evolution_kind=ColumnEvolutionKind::IntToDecimal(
              precision=10,
              scale=2,
            ),
            ..
          ) => saw_int_dec = true
          MigrationChange::ColumnPromotion(
            column_name="memo",
            evolution_kind=ColumnEvolutionKind::NullableRelaxed,
            ..
          ) => saw_null_relax = true
          _ => ()
        }
      }
      assert_true(saw_int_float)
      assert_true(saw_int_dec)
      assert_true(saw_null_relax)

      let plan12 = engine.migrate(
        c2,
        options=MigrationOptions::new(
          approved_diff=Some(
            approve_migration_diff(diff12, c02_default_decisions(diff12)),
          ),
        ),
      )
      assert_eq(plan12.schema_plan.column_promotions.length(), 5)

      // Verify exact PG catalog types, nullability & attach acceptance
      let cat2 = introspect_database_catalog(driver)
      let ltbl2 = cat2.tables.get("PgLedger").unwrap()
      assert_eq(
        ltbl2.columns.get("raw_units").unwrap().normalized_type,
        "float8",
      )
      assert_eq(
        ltbl2.columns.get("amount").unwrap().normalized_type,
        "numeric(10,2)",
      )
      assert_eq(
        ltbl2.columns.get("bonus").unwrap().normalized_type,
        "numeric(12,2)",
      )
      assert_false(ltbl2.columns.get("memo").unwrap().not_null)
      assert_true(ltbl2.columns.get("amount").unwrap().not_null)
      let attach2 = engine.setup(c2, options=SetupMigrationOptions::attach())
      assert_eq(attach2.mode, Some(SetupManifestMode::Exact))

      // Verify exact values through ERStorage / Controller
      let r1 = c2
        .storage(@kernel.Cap::mint())
        .find_one(
          driver,
          "PgLedger",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(l1.id().unwrap())),
        )
        .unwrap()
      assert_eq(r1.get("raw_units"), Some(@driver.SqlValue::Float(42.0)))
      assert_eq(c02_row_dec_str(r1, "amount"), "99999999.00")
      assert_eq(c02_row_dec_str(r1, "bonus"), "250.00")

      let r2 = c2
        .storage(@kernel.Cap::mint())
        .find_one(
          driver,
          "PgLedger",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(l2.id().unwrap())),
        )
        .unwrap()
      assert_eq(r2.get("raw_units"), Some(@driver.SqlValue::Float(-7.0)))
      assert_eq(c02_row_dec_str(r2, "amount"), "-15.00")
      assert_eq(r2.get("bonus"), Some(@driver.SqlValue::Null))

      let r3 = c2
        .storage(@kernel.Cap::mint())
        .find_one(
          driver,
          "PgLedger",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(l3.id().unwrap())),
        )
        .unwrap()
      assert_eq(r3.get("raw_units"), Some(@driver.SqlValue::Float(0.0)))
      assert_eq(c02_row_dec_str(r3, "amount"), "0.00")

      // Join table weight promoted accurately
      let jrows = c2
        .storage(@kernel.Cap::mint())
        .find_relations(driver, "PgLedgerTag")
      assert_eq(jrows.length(), 1)
      assert_eq(c02_row_dec_str(jrows[0], "weight"), "15.00")

      // Post-migration write using relaxed NULL memo + fractional Decimal
      let l4 = c2
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "PgLedger",
          Map([
            ("code", @driver.SqlValue::Text("L-NULL-MEMO")),
            ("raw_units", @driver.SqlValue::Float(3.5)),
            ("amount", @driver.SqlValue::Decimal(c02_dec("12.34"))),
            ("memo", @driver.SqlValue::Null),
            ("bonus", @driver.SqlValue::Null),
            ("customer", @driver.SqlValue::Text(cust_id)),
          ]),
        )

      // Negative control 2: Tightening memo nullable -> NOT NULL when l4.memo IS NULL MUST fail & roll back!
      let s3_bad_null = build_c02_pg_v3_schema(tighten_memo=true)
      let c3_bad_null = @computations.new_controller(
        s3_bad_null,
        driver,
        clock~,
      )
      let diff_bad_null = engine.generate_migration_diff(c3_bad_null)
      let mut got_nn_err = false
      try {
        let _ = engine.migrate(
          c3_bad_null,
          options=MigrationOptions::new(
            approved_diff=Some(
              approve_migration_diff(
                diff_bad_null,
                c02_default_decisions(diff_bad_null),
              ),
            ),
          ),
        )
      } catch {
        MigrationError::Driver(@driver.DriverError::NotNullViolation(..)) =>
          got_nn_err = true
        other =>
          fail(
            "expected NotNullViolation when tightening memo with NULL, got: " +
            other.message(),
          )
      }
      assert_true(got_nn_err)
      let _ = driver.execute("DELETE FROM \"_MigrationRunState_\"", [])
      // Verify amount remained numeric(10,2) and memo remained nullable!
      let cat_after_nn = introspect_database_catalog(driver)
      assert_eq(
        cat_after_nn.tables.get("PgLedger").unwrap().columns
        .get("amount")
        .unwrap().normalized_type,
        "numeric(10,2)",
      )
      assert_false(
        cat_after_nn.tables.get("PgLedger").unwrap().columns
        .get("memo")
        .unwrap().not_null,
      )

      // Negative control 3: Tightening CheckConstraint (amount >= 0.0000 when l2.amount == -15.00)
      // combined with Decimal widening MUST fail with CheckViolation and roll back BOTH!
      let s3_bad_chk = build_c02_pg_v3_schema(
        tighten_memo=false,
        amount_floor_str="0.0000",
      )
      let c3_bad_chk = @computations.new_controller(s3_bad_chk, driver, clock~)
      let diff_bad_chk = engine.generate_migration_diff(c3_bad_chk)
      let mut got_chk_err = false
      try {
        let _ = engine.migrate(
          c3_bad_chk,
          options=MigrationOptions::new(
            approved_diff=Some(
              approve_migration_diff(
                diff_bad_chk,
                c02_default_decisions(diff_bad_chk),
              ),
            ),
          ),
        )
      } catch {
        MigrationError::Driver(@driver.DriverError::CheckViolation(..)) =>
          got_chk_err = true
        other =>
          fail(
            "expected CheckViolation on tightened PG CheckConstraint, got: " +
            other.message(),
          )
      }
      assert_true(got_chk_err)
      let _ = driver.execute("DELETE FROM \"_MigrationRunState_\"", [])
      // Verify rollback left amount as numeric(10,2) and old CheckConstraint intact!
      let cat_after_chk = introspect_database_catalog(driver)
      assert_eq(
        cat_after_chk.tables.get("PgLedger").unwrap().columns
        .get("amount")
        .unwrap().normalized_type,
        "numeric(10,2)",
      )

      // Fix l4.memo so tightening succeeds, then run positive v2 -> v3:
      // Decimal(10,2) -> Decimal(18,4) + NullableTightened(memo) + join table Decimal(10,2)->Decimal(14,4)
      let _ = c2
        .test_writer(@test_support.TestCap::mint())
        .update_fact(
          "PgLedger",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(l4.id().unwrap())),
          Map([("memo", @driver.SqlValue::Text("filled"))]),
        )
      let s3 = build_c02_pg_v3_schema(
        tighten_memo=true,
        amount_floor_str="-10000.0000",
      )
      let c3 = @computations.new_controller(s3, driver, clock~)
      let diff23 = engine.generate_migration_diff(c3)
      assert_eq(diff23.safety.blocking_changes, [])
      let mut saw_dec_widen = false
      let mut saw_null_tight = false
      for ch in diff23.changes {
        match ch {
          MigrationChange::ColumnPromotion(
            column_name="amount",
            evolution_kind=ColumnEvolutionKind::DecimalWidening(
              from_precision=10,
              from_scale=2,
              to_precision=18,
              to_scale=4,
            ),
            ..
          ) => saw_dec_widen = true
          MigrationChange::ColumnPromotion(
            column_name="memo",
            evolution_kind=ColumnEvolutionKind::NullableTightened,
            ..
          ) => saw_null_tight = true
          _ => ()
        }
      }
      assert_true(saw_dec_widen)
      assert_true(saw_null_tight)

      let _ = engine.migrate(
        c3,
        options=MigrationOptions::new(
          approved_diff=Some(
            approve_migration_diff(diff23, c02_default_decisions(diff23)),
          ),
        ),
      )

      let cat3 = introspect_database_catalog(driver)
      let ltbl3 = cat3.tables.get("PgLedger").unwrap()
      assert_eq(
        ltbl3.columns.get("amount").unwrap().normalized_type,
        "numeric(18,4)",
      )
      assert_true(ltbl3.columns.get("memo").unwrap().not_null)
      let attach3 = engine.setup(c3, options=SetupMigrationOptions::attach())
      assert_eq(attach3.mode, Some(SetupManifestMode::Exact))

      let r4_v3 = c3
        .storage(@kernel.Cap::mint())
        .find_one(
          driver,
          "PgLedger",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(l4.id().unwrap())),
        )
        .unwrap()
      assert_eq(c02_row_dec_str(r4_v3, "amount"), "12.3400")
      let r1_v3 = c3
        .storage(@kernel.Cap::mint())
        .find_one(
          driver,
          "PgLedger",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(l1.id().unwrap())),
        )
        .unwrap()
      assert_eq(c02_row_dec_str(r1_v3, "amount"), "99999999.0000")
      let jrows3 = c3
        .storage(@kernel.Cap::mint())
        .find_relations(driver, "PgLedgerTag")
      assert_eq(c02_row_dec_str(jrows3[0], "weight"), "15.0000")
    },
  )
}

///|
fn build_c02_sqlite_v1_schema() -> @core.Schema raise @core.SchemaError {
  let account = @core.Entity::new(
    "SqAcct",
    properties=[
      @core.Property::string("code", nullable=false),
      @core.Property::int("balance", nullable=false),
      @core.Property::int("score", nullable=true),
      @core.Property::decimal("rate", precision=10, scale=2, nullable=false),
      @core.Property::string("note", nullable=false),
      @core.Property::string("tag_code", nullable=true),
    ],
    constraints=[@core.UniqueConstraint::new("uniq_acct_code", ["code"])],
    non_null_constraints=[@core.NonNullConstraint::new("code_nn", "code")],
    check_constraints=[
      @core.CheckConstraint::new(
        "bal_floor",
        @core.ScalarExpr::gte(
          @core.ScalarExpr::col("balance"),
          @core.ScalarExpr::int(-100000L),
        ),
      ),
    ],
    indexes=[@core.IndexSpec::new("by_code_bal", ["code", "balance"])],
  )
  let order = @core.Entity::new("SqOrder", properties=[
    @core.Property::string("ref_no", nullable=false),
  ])
  let tag = @core.Entity::new("SqTag", properties=[
    @core.Property::string("label", nullable=false),
  ])
  let rel = @core.Relation::new(
    name=Some("SqOrderAcct"),
    source="SqOrder",
    source_property="account",
    target="SqAcct",
    target_property="orders",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let self_rel = @core.Relation::new(
    name=Some("SqAcctParent"),
    source="SqAcct",
    source_property="parent",
    target="SqAcct",
    target_property="children",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let rel_tags = @core.Relation::new(
    name=Some("SqAcctTag"),
    source="SqAcct",
    source_property="tags",
    target="SqTag",
    target_property="accounts",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::int("weight", nullable=false)],
  )
  @core.Schema::new(entities=[account, order, tag], relations=[
    rel, self_rel, rel_tags,
  ])
}

///|
fn build_c02_sqlite_v2_schema(
  balance_prec~ : Int32 = 18,
  balance_scale~ : Int32 = 4,
  include_rate_check~ : Bool = true,
  bal_floor_str~ : String = "-50000.0000",
  tighten_tag_code~ : Bool = true,
) -> @core.Schema raise @core.SchemaError {
  let chks : Array[@core.CheckConstraint] = [
    @core.CheckConstraint::new(
      "bal_floor",
      @core.ScalarExpr::gte(
        @core.ScalarExpr::col("balance"),
        @core.ScalarExpr::decimal(c02_dec(bal_floor_str)),
      ),
    ),
  ]
  if include_rate_check {
    chks.push(
      @core.CheckConstraint::new(
        "rate_valid",
        @core.ScalarExpr::gte(
          @core.ScalarExpr::col("rate"),
          @core.ScalarExpr::decimal(c02_dec("-100.0000")),
        ),
      ),
    )
  }
  let account = @core.Entity::new(
    "SqAcct",
    properties=[
      @core.Property::string("code", nullable=false),
      @core.Property::decimal(
        "balance",
        precision=balance_prec,
        scale=balance_scale,
        nullable=false,
      ),
      @core.Property::float("score", nullable=true),
      @core.Property::decimal("rate", precision=16, scale=4, nullable=false),
      @core.Property::string("note", nullable=true),
      @core.Property::string("tag_code", nullable=!tighten_tag_code),
    ],
    constraints=[@core.UniqueConstraint::new("uniq_acct_code", ["code"])],
    non_null_constraints=[@core.NonNullConstraint::new("code_nn", "code")],
    check_constraints=chks,
    indexes=[@core.IndexSpec::new("by_code_bal", ["code", "balance"])],
  )
  let order = @core.Entity::new("SqOrder", properties=[
    @core.Property::string("ref_no", nullable=false),
  ])
  let tag = @core.Entity::new("SqTag", properties=[
    @core.Property::string("label", nullable=false),
  ])
  let rel = @core.Relation::new(
    name=Some("SqOrderAcct"),
    source="SqOrder",
    source_property="account",
    target="SqAcct",
    target_property="orders",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let self_rel = @core.Relation::new(
    name=Some("SqAcctParent"),
    source="SqAcct",
    source_property="parent",
    target="SqAcct",
    target_property="children",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let rel_tags = @core.Relation::new(
    name=Some("SqAcctTag"),
    source="SqAcct",
    source_property="tags",
    target="SqTag",
    target_property="accounts",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::decimal("weight", precision=10, scale=2, nullable=false),
    ],
  )
  @core.Schema::new(entities=[account, order, tag], relations=[
    rel, self_rel, rel_tags,
  ])
}

///|
async fn run_c02_02_sqlite_promotion_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let engine = MigrationEngine::new()
  let clock = @runtime.ManualClock::new(initial_ms=30000L)
  let s1 = build_c02_sqlite_v1_schema()
  let c1 = @computations.new_controller(s1, driver, clock~)
  let _ = engine.setup(c1, options=SetupMigrationOptions::install())

  // Seed parent + child + self-ref FK rows including boundary 14-digit max for Decimal(18,4), negative, zero, NULL
  let a_root = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "SqAcct",
      Map([
        ("code", @driver.SqlValue::Text("A-ROOT")),
        ("balance", @driver.SqlValue::Int(42L)),
        ("score", @driver.SqlValue::Int(100L)),
        ("rate", @driver.SqlValue::Decimal(c02_dec("12.34"))),
        ("note", @driver.SqlValue::Text("root")),
        ("tag_code", @driver.SqlValue::Text("T1")),
      ]),
    )
  let a_root_id = a_root.id().unwrap()
  let a_neg = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "SqAcct",
      Map([
        ("code", @driver.SqlValue::Text("A-NEG")),
        ("balance", @driver.SqlValue::Int(-15L)),
        ("score", @driver.SqlValue::Null),
        ("rate", @driver.SqlValue::Decimal(c02_dec("-0.05"))),
        ("note", @driver.SqlValue::Text("neg")),
        ("tag_code", @driver.SqlValue::Text("T2")),
        ("parent", @driver.SqlValue::Text(a_root_id)),
      ]),
    )
  let a_max = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "SqAcct",
      Map([
        ("code", @driver.SqlValue::Text("A-MAX")),
        ("balance", @driver.SqlValue::Int(99999999999999L)),
        ("score", @driver.SqlValue::Int(-7L)),
        ("rate", @driver.SqlValue::Decimal(c02_dec("0.00"))),
        ("note", @driver.SqlValue::Text("max14")),
        ("tag_code", @driver.SqlValue::Text("T3")),
        ("parent", @driver.SqlValue::Text(a_root_id)),
      ]),
    )
  let ord = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "SqOrder",
      Map([
        ("ref_no", @driver.SqlValue::Text("ORD-1")),
        ("account", @driver.SqlValue::Text(a_root_id)),
      ]),
    )
  assert_true(ord.id() is Some(_))
  let sq_tag = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("SqTag", Map([("label", @driver.SqlValue::Text("gold"))]))
  let _ = c1
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "SqAcctTag",
      a_root_id,
      sq_tag.id().unwrap(),
      properties=Map([("weight", @driver.SqlValue::Int(25L))]),
    )
  assert_eq(c02_sqlite_pragma_foreign_keys(driver), 1L)

  // Negative control 0: Tightening score (nullable=true -> false) when A-NEG.score IS NULL MUST fail with NotNullViolation
  let s_bad_nn = @core.Schema::new(
    entities=[
      @core.Entity::new(
        "SqAcct",
        properties=[
          @core.Property::string("code", nullable=false),
          @core.Property::decimal(
            "balance",
            precision=18,
            scale=4,
            nullable=false,
          ),
          @core.Property::float("score", nullable=false),
          @core.Property::decimal("rate", precision=16, scale=4, nullable=false),
          @core.Property::string("note", nullable=true),
          @core.Property::string("tag_code", nullable=false),
        ],
        constraints=[@core.UniqueConstraint::new("uniq_acct_code", ["code"])],
        non_null_constraints=[@core.NonNullConstraint::new("code_nn", "code")],
        check_constraints=[
          @core.CheckConstraint::new(
            "bal_floor",
            @core.ScalarExpr::gte(
              @core.ScalarExpr::col("balance"),
              @core.ScalarExpr::decimal(c02_dec("-50000.0000")),
            ),
          ),
        ],
        indexes=[@core.IndexSpec::new("by_code_bal", ["code", "balance"])],
      ),
      s1.entities[1],
      s1.entities[2],
    ],
    relations=s1.relations,
  )
  let c_bad_nn = @computations.new_controller(s_bad_nn, driver, clock~)
  let diff_bad_nn = engine.generate_migration_diff(c_bad_nn)
  let mut got_sq_nn_err = false
  try {
    let _ = engine.migrate(
      c_bad_nn,
      options=MigrationOptions::new(
        approved_diff=Some(
          approve_migration_diff(
            diff_bad_nn,
            c02_default_decisions(diff_bad_nn),
          ),
        ),
      ),
    )
  } catch {
    MigrationError::Driver(@driver.DriverError::NotNullViolation(..)) =>
      got_sq_nn_err = true
    other =>
      fail(
        "expected SQLite NotNullViolation when tightening score with NULL, got: " +
        other.message(),
      )
  }
  assert_true(got_sq_nn_err)
  assert_eq(c02_sqlite_pragma_foreign_keys(driver), 1L)
  let _ = driver.execute("DELETE FROM \"_MigrationRunState_\"", [])

  // Negative control 1: SQLite precision > 18 MUST raise DialectCapability before touching DB
  let s_bad_prec = build_c02_sqlite_v2_schema(balance_prec=20, balance_scale=4)
  let c_bad_prec = @computations.new_controller(s_bad_prec, driver, clock~)
  let diff_bad_prec = engine.generate_migration_diff(c_bad_prec)
  let mut got_prec_cap = false
  try {
    let _ = engine.migrate(
      c_bad_prec,
      options=MigrationOptions::new(
        approved_diff=Some(
          approve_migration_diff(
            diff_bad_prec,
            c02_default_decisions(diff_bad_prec),
          ),
        ),
      ),
    )
  } catch {
    MigrationError::DialectCapability(
      dialect=@driver.Dialect::Sqlite,
      operation="promote-column-decimal",
      ..
    ) => got_prec_cap = true
    other =>
      fail(
        "expected SQLite DialectCapability for Decimal(20,4), got: " +
        other.message(),
      )
  }
  assert_true(got_prec_cap)
  assert_eq(c02_sqlite_pragma_foreign_keys(driver), 1L)

  // Negative control 2: Tightening CheckConstraint violated by A-NEG (balance=-15 < 0) MUST roll back!
  let s_bad_chk = build_c02_sqlite_v2_schema(bal_floor_str="0.0000")
  let c_bad_chk = @computations.new_controller(s_bad_chk, driver, clock~)
  let diff_bad_chk = engine.generate_migration_diff(c_bad_chk)
  let mut got_chk_fail = false
  try {
    let _ = engine.migrate(
      c_bad_chk,
      options=MigrationOptions::new(
        approved_diff=Some(
          approve_migration_diff(
            diff_bad_chk,
            c02_default_decisions(diff_bad_chk),
          ),
        ),
      ),
    )
  } catch {
    MigrationError::Driver(@driver.DriverError::CheckViolation(..)) =>
      got_chk_fail = true
    other =>
      fail(
        "expected CheckViolation on tightened SQLite CheckConstraint, got: " +
        other.message(),
      )
  }
  assert_true(got_chk_fail)
  assert_eq(c02_sqlite_pragma_foreign_keys(driver), 1L)
  assert_eq(c02_sqlite_pragma_fk_check_count(driver), 0)
  let _ = driver.execute("DELETE FROM \"_MigrationRunState_\"", [])
  // Original unscaled integer must remain intact
  let raw_check = driver.query(
    "SELECT typeof(\"balance\"), \"balance\" FROM \"SqAcct\" WHERE \"code\" = 'A-ROOT'",
    [],
  )
  assert_eq(raw_check[0].get_at(0), Some(@driver.SqlValue::Text("integer")))
  assert_eq(raw_check[0].get_at(1), Some(@driver.SqlValue::Int(42L)))

  // Positive v1 -> v2: exact scaling atomic shadow rebuild with FK children + self-FK + indexes + axiom_nn_* + axiom_chk_*
  let s2 = build_c02_sqlite_v2_schema()
  let c2 = @computations.new_controller(s2, driver, clock~)
  let diff12 = engine.generate_migration_diff(c2)
  assert_eq(diff12.safety.blocking_changes, [])
  let _ = engine.migrate(
    c2,
    options=MigrationOptions::new(
      approved_diff=Some(
        approve_migration_diff(diff12, c02_default_decisions(diff12)),
      ),
    ),
  )

  // Verify PRAGMA foreign_keys == 1 and PRAGMA foreign_key_check == []
  assert_eq(c02_sqlite_pragma_foreign_keys(driver), 1L)
  assert_eq(c02_sqlite_pragma_fk_check_count(driver), 0)

  // Verify raw SQLite storage is EXACT scaled INTEGER (NEVER IEEE-754 REAL!)
  let raw_rows = driver.query(
    "SELECT \"code\", typeof(\"balance\"), \"balance\", typeof(\"score\"), \"score\", typeof(\"rate\"), \"rate\" FROM \"SqAcct\" ORDER BY \"code\"",
    [],
  )
  assert_eq(raw_rows.length(), 3)
  // A-MAX: 99999999999999 * 10000 = 999999999999990000 (exact 64-bit INTEGER)
  assert_eq(raw_rows[0].get_at(1), Some(@driver.SqlValue::Text("integer")))
  assert_eq(
    raw_rows[0].get_at(2),
    Some(@driver.SqlValue::Int(999999999999990000L)),
  )
  assert_eq(raw_rows[0].get_at(3), Some(@driver.SqlValue::Text("real")))
  assert_eq(raw_rows[0].get_at(4), Some(@driver.SqlValue::Float(-7.0)))
  // A-NEG: -15 * 10000 = -150000, score NULL, rate -0.05 -> -500
  assert_eq(raw_rows[1].get_at(1), Some(@driver.SqlValue::Text("integer")))
  assert_eq(raw_rows[1].get_at(2), Some(@driver.SqlValue::Int(-150000L)))
  assert_eq(raw_rows[1].get_at(3), Some(@driver.SqlValue::Text("null")))
  assert_eq(raw_rows[1].get_at(5), Some(@driver.SqlValue::Text("integer")))
  assert_eq(raw_rows[1].get_at(6), Some(@driver.SqlValue::Int(-500L)))
  // A-ROOT: 42 * 10000 = 420000, rate 12.34 -> 123400
  assert_eq(raw_rows[2].get_at(1), Some(@driver.SqlValue::Text("integer")))
  assert_eq(raw_rows[2].get_at(2), Some(@driver.SqlValue::Int(420000L)))
  assert_eq(raw_rows[2].get_at(5), Some(@driver.SqlValue::Text("integer")))
  assert_eq(raw_rows[2].get_at(6), Some(@driver.SqlValue::Int(123400L)))

  // Verify decoded values via ERStorage
  let d_root = c2
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "SqAcct",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(a_root_id)),
    )
    .unwrap()
  assert_eq(c02_row_dec_str(d_root, "balance"), "42.0000")
  assert_eq(c02_row_dec_str(d_root, "rate"), "12.3400")
  assert_eq(d_root.get("score"), Some(@driver.SqlValue::Float(100.0)))

  let d_max = c2
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "SqAcct",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(a_max.id().unwrap())),
    )
    .unwrap()
  assert_eq(c02_row_dec_str(d_max, "balance"), "99999999999999.0000")

  let d_neg = c2
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "SqAcct",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(a_neg.id().unwrap())),
    )
    .unwrap()
  assert_eq(c02_row_dec_str(d_neg, "balance"), "-15.0000")
  assert_eq(c02_row_dec_str(d_neg, "rate"), "-0.0500")

  // Verify SQLite JoinTable (`SqAcctTag`) shadow rebuild promoted `weight` 25 -> 25.00
  let sq_jrows = c2
    .storage(@kernel.Cap::mint())
    .find_relations(driver, "SqAcctTag")
  assert_eq(sq_jrows.length(), 1)
  assert_eq(c02_row_dec_str(sq_jrows[0], "weight"), "25.00")

  // Verify catalog parity & attach acceptance (all indexes, axiom_nn_*, axiom_chk_* intact!)
  let cat2 = introspect_database_catalog(driver)
  let atbl2 = cat2.tables.get("SqAcct").unwrap()
  assert_false(atbl2.columns.get("note").unwrap().not_null)
  assert_true(atbl2.columns.get("tag_code").unwrap().not_null)
  assert_eq(atbl2.columns.get("score").unwrap().normalized_type, "REAL")
  let attach2 = engine.setup(c2, options=SetupMigrationOptions::attach())
  assert_eq(attach2.mode, Some(SetupManifestMode::Exact))

  // Verify foreign key enforcement is STILL live after shadow rename
  let mut got_fk_err = false
  try {
    let _ = c2
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "SqOrder",
        Map([
          ("ref_no", @driver.SqlValue::Text("ORD-BAD-FK")),
          ("account", @driver.SqlValue::Text("non-existent-account-id")),
        ]),
      )
  } catch {
    @runtime.RuntimeError::Storage(
      @storage.StorageError::Driver(
        @driver.DriverError::ForeignKeyViolation(..),
      ),
    ) => got_fk_err = true
    other =>
      fail(
        "expected live ForeignKeyViolation after shadow rebuild, got: " +
        @debug.to_string(other),
      )
  }
  assert_true(got_fk_err)

  // Verify new CheckConstraint `rate_valid` (rate >= -100.0000) is actively enforced
  let mut got_live_chk_err = false
  try {
    let _ = c2
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "SqAcct",
        Map([
          ("code", @driver.SqlValue::Text("A-BAD-RATE")),
          ("balance", @driver.SqlValue::Decimal(c02_dec("1.0000"))),
          ("score", @driver.SqlValue::Float(1.0)),
          ("rate", @driver.SqlValue::Decimal(c02_dec("-200.0000"))),
          ("note", @driver.SqlValue::Null),
          ("tag_code", @driver.SqlValue::Text("T9")),
        ]),
      )
  } catch {
    @runtime.RuntimeError::Storage(
      @storage.StorageError::CheckConstraintViolation(..),
    ) => got_live_chk_err = true
    @runtime.RuntimeError::Storage(
      @storage.StorageError::Driver(@driver.DriverError::CheckViolation(..)),
    ) => got_live_chk_err = true
    other =>
      fail(
        "expected live CheckConstraint enforcement after shadow rebuild, got: " +
        @debug.to_string(other),
      )
  }
  assert_true(got_live_chk_err)

  // Positive v2 -> v3: Remove CheckConstraint `rate_valid` alone on SQLite via atomic shadow rebuild!
  let s3 = build_c02_sqlite_v2_schema(include_rate_check=false)
  let c3 = @computations.new_controller(s3, driver, clock~)
  let diff23 = engine.generate_migration_diff(c3)
  assert_eq(diff23.safety.blocking_changes, [])
  let _ = engine.migrate(
    c3,
    options=MigrationOptions::new(
      approved_diff=Some(
        approve_migration_diff(diff23, c02_default_decisions(diff23)),
      ),
    ),
  )
  assert_eq(c02_sqlite_pragma_foreign_keys(driver), 1L)
  assert_eq(c02_sqlite_pragma_fk_check_count(driver), 0)
  let attach3 = engine.setup(c3, options=SetupMigrationOptions::attach())
  assert_eq(attach3.mode, Some(SetupManifestMode::Exact))
  // Now inserting rate = -200.0000 succeeds because `rate_valid` was dropped!
  let _ = c3
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "SqAcct",
      Map([
        ("code", @driver.SqlValue::Text("A-FREE-RATE")),
        ("balance", @driver.SqlValue::Decimal(c02_dec("1.0000"))),
        ("score", @driver.SqlValue::Float(1.0)),
        ("rate", @driver.SqlValue::Decimal(c02_dec("-200.0000"))),
        ("note", @driver.SqlValue::Null),
        ("tag_code", @driver.SqlValue::Text("T9")),
      ]),
    )
}

///|
async test "SQLite exact fixed-point shadow table rebuild (memory + file DB), Int64::min overflow pre-check & fault-injected kill-resume" {
  // 1. In-memory SQLite full suite
  let sq_mem : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_c02_02_sqlite_promotion_suite(sq_mem)
  sq_mem.close()

  // 2. Real file-based SQLite DB full suite
  let file_db_path = "/tmp/axiom_c02_02_shadow_" +
    @driver.test_pg_wt_hash() +
    ".db"
  lock_test_reset_sqlite_file_db(file_db_path)
  let sq_file : &@driver.DatabaseDriver = @driver.SqliteDriver::open(
    file_db_path,
  )
  run_c02_02_sqlite_promotion_suite(sq_file)
  sq_file.close()

  // 3. SQLite overflow pre-check (Int64::min + 15-digit overflow + precision limit)
  let overflow_cases : Array[(String, Int64, Int32, Int32)] = [
    ("int64_min", -9223372036854775807L - 1L, 18, 4),
    ("int64_max", 9223372036854775807L, 18, 4),
    ("fifteen_digits_real_trap", 999999999999999L, 18, 4),
    ("precision_6_2_overflow", 10000L, 6, 2),
  ]
  for tc in overflow_cases {
    let (label, bad_val, tp, ts) = tc
    let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    let engine = MigrationEngine::new()
    let s1 = @core.Schema::new(entities=[
      @core.Entity::new("OvTbl", properties=[
        @core.Property::int("amt", nullable=false),
      ]),
    ])
    let c1 = @computations.new_controller(s1, drv)
    let _ = engine.setup(c1, options=SetupMigrationOptions::install())
    let _ = c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact("OvTbl", Map([("amt", @driver.SqlValue::Int(bad_val))]))
    let s2 = @core.Schema::new(entities=[
      @core.Entity::new("OvTbl", properties=[
        @core.Property::decimal("amt", precision=tp, scale=ts, nullable=false),
      ]),
    ])
    let c2 = @computations.new_controller(s2, drv)
    let diff = engine.generate_migration_diff(c2)
    let mut caught_overflow = false
    try {
      let _ = engine.migrate(
        c2,
        options=MigrationOptions::new(
          approved_diff=Some(
            approve_migration_diff(diff, c02_default_decisions(diff)),
          ),
        ),
      )
    } catch {
      MigrationError::Storage(@storage.StorageError::InvalidRecord(msg)) => {
        assert_true(msg.contains("overflow"))
        caught_overflow = true
      }
      other =>
        fail(
          "expected SQLite overflow pre-check error for " +
          label +
          ", got: " +
          other.message(),
        )
    }
    assert_true(caught_overflow)
    assert_eq(c02_sqlite_pragma_foreign_keys(drv), 1L)
    let raw = drv.query("SELECT typeof(\"amt\"), \"amt\" FROM \"OvTbl\"", [])
    assert_eq(raw[0].get_at(0), Some(@driver.SqlValue::Text("integer")))
    assert_eq(raw[0].get_at(1), Some(@driver.SqlValue::Int(bad_val)))
    drv.close()
  }

  // 4. Fault-injected kill-resume across shadow table rebuild & post-Phase-1 boundaries
  // 4a. Sweep FaultInjectingDriver crashes (before & after commit/execute) across Phase 1 shadow rebuild
  let fault_calls : Array[(Int32, Bool)] = [
    (2, false),
    (4, false),
    (6, false),
    (8, false),
    (10, false),
    (12, false),
    (6, true),
    (10, true),
  ]
  for fc in fault_calls {
    let (call_n, after_exec) = fc
    let real_sq : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    let engine = MigrationEngine::new()
    let clock = @runtime.ManualClock::new(initial_ms=40000L)
    let s1 = build_c02_sqlite_v1_schema()
    let c1 = @computations.new_controller(s1, real_sq, clock~)
    let _ = engine.setup(c1, options=SetupMigrationOptions::install())
    let a = c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "SqAcct",
        Map([
          ("code", @driver.SqlValue::Text("K-1")),
          ("balance", @driver.SqlValue::Int(42L)),
          ("score", @driver.SqlValue::Int(9L)),
          ("rate", @driver.SqlValue::Decimal(c02_dec("1.25"))),
          ("note", @driver.SqlValue::Text("ok")),
          ("tag_code", @driver.SqlValue::Text("T1")),
        ]),
      )
    let _ = c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "SqOrder",
        Map([
          ("ref_no", @driver.SqlValue::Text("K-ORD")),
          ("account", @driver.SqlValue::Text(a.id().unwrap())),
        ]),
      )
    let s2 = build_c02_sqlite_v2_schema()
    let c2_gen = @computations.new_controller(s2, real_sq, clock~)
    let diff = engine.generate_migration_diff(c2_gen)
    let approved = approve_migration_diff(diff, c02_default_decisions(diff))

    let faulty = FaultInjectingDriver::wrap(
      real_sq,
      fail_on_call=call_n,
      armed=true,
      intercept_queries=false,
      intercept_executes=true,
      intercept_commits=true,
      fail_after_execute=after_exec,
      hard_kill_after_trigger=true,
    )
    let c2_crash = @computations.new_controller(
      s2,
      (faulty : &@driver.DatabaseDriver),
      clock~,
    )
    let mut crashed = false
    try {
      let _ = engine.migrate(
        c2_crash,
        options=MigrationOptions::new(approved_diff=Some(approved)),
      )
    } catch {
      MigrationError::FaultInjected(..) => crashed = true
      other =>
        fail(
          "expected FaultInjected at call=" +
          call_n.to_string() +
          ", got: " +
          other.message(),
        )
    }
    assert_true(crashed)
    // CRITICAL SQLite shadow-rebuild invariant: PRAGMA foreign_keys MUST ALWAYS be restored to 1 after ANY crash!
    assert_eq(c02_sqlite_pragma_foreign_keys(real_sq), 1L)
    assert_eq(c02_sqlite_pragma_fk_check_count(real_sq), 0)

    // Resume on a fresh Controller with the EXACT SAME approved_diff -> MUST converge with ZERO double-scaling!
    let c2_resume = @computations.new_controller(s2, real_sq, clock~)
    let _ = engine.migrate(
      c2_resume,
      options=MigrationOptions::new(approved_diff=Some(approved)),
    )
    assert_eq(c02_sqlite_pragma_foreign_keys(real_sq), 1L)
    assert_eq(c02_sqlite_pragma_fk_check_count(real_sq), 0)
    let raw_after = real_sq.query(
      "SELECT typeof(\"balance\"), \"balance\", \"rate\" FROM \"SqAcct\" WHERE \"code\" = 'K-1'",
      [],
    )
    assert_eq(raw_after[0].get_at(0), Some(@driver.SqlValue::Text("integer")))
    assert_eq(raw_after[0].get_at(1), Some(@driver.SqlValue::Int(420000L)))
    assert_eq(raw_after[0].get_at(2), Some(@driver.SqlValue::Int(12500L)))
    let attach = engine.setup(
      c2_resume,
      options=SetupMigrationOptions::attach(),
    )
    assert_eq(attach.mode, Some(SetupManifestMode::Exact))
    real_sq.close()
  }

  // 4b. Phase boundary crash at AfterSchemaApplied & BeforeManifestWritten with CheckConstraint change
  let phase_points : Array[MigrationFaultPoint] = [
    MigrationFaultPoint::AfterSchemaApplied,
    MigrationFaultPoint::BeforeManifestWritten,
  ]
  for pt in phase_points {
    let real_sq : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    let engine = MigrationEngine::new()
    let clock = @runtime.ManualClock::new(initial_ms=50000L)
    let s1 = build_c02_sqlite_v1_schema()
    let c1 = @computations.new_controller(s1, real_sq, clock~)
    let _ = engine.setup(c1, options=SetupMigrationOptions::install())
    let _ = c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "SqAcct",
        Map([
          ("code", @driver.SqlValue::Text("P-1")),
          ("balance", @driver.SqlValue::Int(-15L)),
          ("score", @driver.SqlValue::Int(5L)),
          ("rate", @driver.SqlValue::Decimal(c02_dec("3.50"))),
          ("note", @driver.SqlValue::Text("ok")),
          ("tag_code", @driver.SqlValue::Text("T1")),
        ]),
      )
    let s2 = build_c02_sqlite_v2_schema()
    let c2 = @computations.new_controller(s2, real_sq, clock~)
    let diff = engine.generate_migration_diff(c2)
    let approved = approve_migration_diff(diff, c02_default_decisions(diff))

    let mut crashed = false
    try {
      let _ = engine.migrate(
        c2,
        options=MigrationOptions::new(
          approved_diff=Some(approved),
          fault_injector=Some(MigrationFaultInjector::at_point(pt)),
        ),
      )
    } catch {
      MigrationError::FaultInjected(..) => crashed = true
      other =>
        fail(
          "expected FaultInjected at " +
          pt.as_str() +
          ", got: " +
          other.message(),
        )
    }
    assert_true(crashed)
    assert_eq(c02_sqlite_pragma_foreign_keys(real_sq), 1L)

    let c2_resume = @computations.new_controller(s2, real_sq, clock~)
    let _ = engine.migrate(
      c2_resume,
      options=MigrationOptions::new(approved_diff=Some(approved)),
    )
    let raw = real_sq.query(
      "SELECT \"balance\", \"rate\" FROM \"SqAcct\" WHERE \"code\" = 'P-1'",
      [],
    )
    assert_eq(raw[0].get_at(0), Some(@driver.SqlValue::Int(-150000L)))
    assert_eq(raw[0].get_at(1), Some(@driver.SqlValue::Int(35000L)))
    let attach = engine.setup(
      c2_resume,
      options=SetupMigrationOptions::attach(),
    )
    assert_eq(attach.mode, Some(SetupManifestMode::Exact))
    real_sq.close()
  }
}

///|
async fn run_c02_03_lossy_blocking_matrix(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let engine = MigrationEngine::new()
  let v1 = @core.Schema::new(entities=[
    @core.Entity::new("LossyTbl", properties=[
      @core.Property::float("f_col", nullable=false),
      @core.Property::decimal("d_wide", precision=18, scale=6, nullable=false),
      @core.Property::decimal("d_10_4", precision=10, scale=4, nullable=false),
      @core.Property::decimal("d_10_2", precision=10, scale=2, nullable=false),
      @core.Property::int("i_col", nullable=false),
      @core.Property::string("s_col", nullable=false),
      @core.Property::timestamp("ts_col", nullable=false),
      @core.Property::int("coll_col", nullable=false),
    ]),
  ])
  let c1 = @computations.new_controller(v1, driver)
  let _ = engine.setup(c1, options=SetupMigrationOptions::install())
  let v1_hash = engine.build_manifest(v1).model_hash
  let _ = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "LossyTbl",
      Map([
        ("f_col", @driver.SqlValue::Float(1.5)),
        ("d_wide", @driver.SqlValue::Decimal(c02_dec("12.345678"))),
        ("d_10_4", @driver.SqlValue::Decimal(c02_dec("1.2345"))),
        ("d_10_2", @driver.SqlValue::Decimal(c02_dec("99.99"))),
        ("i_col", @driver.SqlValue::Int(7L)),
        ("s_col", @driver.SqlValue::Text("abc")),
        ("ts_col", @driver.SqlValue::Int(1700000000000L)),
        ("coll_col", @driver.SqlValue::Int(5L)),
      ]),
    )

  let lossy_variants : Array[(String, @core.Property, Int32)] = [
    ("float_to_int", @core.Property::int("f_col", nullable=false), 0),
    (
      "dec_18_6_to_10_2",
      @core.Property::decimal("d_wide", precision=10, scale=2, nullable=false),
      1,
    ),
    (
      "dec_10_4_to_10_2",
      @core.Property::decimal("d_10_4", precision=10, scale=2, nullable=false),
      2,
    ),
    (
      "dec_10_2_to_12_5_int_narrowed",
      @core.Property::decimal("d_10_2", precision=12, scale=5, nullable=false),
      3,
    ),
    (
      "int_to_dec_4_4_zero_int_digits",
      @core.Property::decimal("i_col", precision=4, scale=4, nullable=false),
      4,
    ),
    ("dec_to_int", @core.Property::int("d_10_2", nullable=false), 3),
    ("dec_to_float", @core.Property::float("d_10_2", nullable=false), 3),
    (
      "float_to_dec",
      @core.Property::decimal("f_col", precision=18, scale=4, nullable=false),
      0,
    ),
    ("str_to_int", @core.Property::int("s_col", nullable=false), 5),
    ("int_to_str", @core.Property::string("i_col", nullable=false), 4),
    ("timestamp_to_float", @core.Property::float("ts_col", nullable=false), 6),
    (
      "timestamp_to_dec",
      @core.Property::decimal("ts_col", precision=18, scale=4, nullable=false),
      6,
    ),
    (
      "collection_flag_change",
      @core.Property::new(
        "coll_col",
        @core.PropertyKind::Scalar(@core.ScalarType::Int),
        collection=true,
        nullable=false,
      ),
      7,
    ),
  ]

  let base_props = v1.entities[0].properties
  for tc in lossy_variants {
    let (label, bad_prop, idx) = tc
    let props = [..base_props]
    props[idx] = bad_prop
    let bad_schema = @core.Schema::new(entities=[
      @core.Entity::new("LossyTbl", properties=props),
    ])
    let c_bad = @computations.new_controller(bad_schema, driver)
    let diff = engine.generate_migration_diff(c_bad)
    if diff.safety.blocking_changes.length() == 0 {
      fail("expected blocking_changes > 0 for lossy case: " + label)
    }
    assert_eq(
      diff.safety.blocking_changes[0].kind,
      BlockingChangeKind::UnsupportedDestructiveSchemaChange,
    )
    let mut got_blocked = false
    try {
      let _ = engine.migrate(
        c_bad,
        options=MigrationOptions::new(
          approved_diff=Some(
            approve_migration_diff(diff, c02_default_decisions(diff)),
          ),
        ),
      )
    } catch {
      MigrationError::PhysicalLayoutChange(..) => got_blocked = true
      other =>
        fail(
          "expected PhysicalLayoutChange for lossy case " +
          label +
          ", got: " +
          other.message(),
        )
    }
    assert_true(got_blocked)
  }

  // Verify v1 manifest & row untouched after all 13 blocked attempts
  assert_eq(load_migration_manifest(driver).unwrap().model_hash, v1_hash)
  assert_eq(c1.find_records("LossyTbl").length(), 1)
}

///|
async test "Lossy narrowing fail-closed blocking & SQLite NonNullConstraint DialectCapability vs CheckConstraint boundary (SQLite + PG)" {
  // 1. SQLite lossy matrix + NonNullConstraint DialectCapability preservation
  let sq : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_c02_03_lossy_blocking_matrix(sq)

  // Contrast NonNullConstraint (MUST raise DialectCapability) vs CheckConstraint (MUST succeed) on SQLite
  let engine = MigrationEngine::new()
  let s_nn_v1 = @core.Schema::new(entities=[
    @core.Entity::new(
      "BoundaryEnt",
      properties=[
        @core.Property::string("code", nullable=false),
        @core.Property::int("amt", nullable=false),
      ],
      non_null_constraints=[@core.NonNullConstraint::new("code_nn", "code")],
    ),
  ])
  let c_nn_v1 = @computations.new_controller(s_nn_v1, sq)
  // Fresh memory DB for the NonNull vs Check boundary test
  sq.close()

  let sq2 : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let c_b1 = @computations.new_controller(s_nn_v1, sq2)
  let _ = engine.setup(c_b1, options=SetupMigrationOptions::install())
  let _ = c_b1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BoundaryEnt",
      Map([
        ("code", @driver.SqlValue::Text("B1")),
        ("amt", @driver.SqlValue::Int(10L)),
      ]),
    )

  // Adding NonNullConstraint on SQLite (even combined with valid Int->Decimal promotion) MUST raise DialectCapability
  let s_add_nn = @core.Schema::new(entities=[
    @core.Entity::new(
      "BoundaryEnt",
      properties=[
        @core.Property::string("code", nullable=false),
        @core.Property::decimal("amt", precision=18, scale=4, nullable=false),
      ],
      non_null_constraints=[
        @core.NonNullConstraint::new("code_nn", "code"),
        @core.NonNullConstraint::new("amt_nn", "amt"),
      ],
    ),
  ])
  let c_add_nn = @computations.new_controller(s_add_nn, sq2)
  let diff_add_nn = engine.generate_migration_diff(c_add_nn)
  let mut got_add_nn_cap = false
  try {
    let _ = engine.migrate(
      c_add_nn,
      options=MigrationOptions::new(
        approved_diff=Some(
          approve_migration_diff(
            diff_add_nn,
            c02_default_decisions(diff_add_nn),
          ),
        ),
      ),
    )
  } catch {
    MigrationError::DialectCapability(
      dialect=@driver.Dialect::Sqlite,
      operation="add-non-null-constraint",
      ..
    ) => got_add_nn_cap = true
    other =>
      fail(
        "expected SQLite DialectCapability add-non-null-constraint, got: " +
        other.message(),
      )
  }
  assert_true(got_add_nn_cap)

  // Dropping NonNullConstraint on SQLite MUST still raise DialectCapability
  let s_drop_nn = @core.Schema::new(entities=[
    @core.Entity::new("BoundaryEnt", properties=[
      @core.Property::string("code", nullable=false),
      @core.Property::int("amt", nullable=false),
    ]),
  ])
  let c_drop_nn = @computations.new_controller(s_drop_nn, sq2)
  let diff_drop_nn = engine.generate_migration_diff(c_drop_nn)
  let mut got_drop_nn_cap = false
  try {
    let _ = engine.migrate(
      c_drop_nn,
      options=MigrationOptions::new(
        approved_diff=Some(
          approve_migration_diff(
            diff_drop_nn,
            c02_default_decisions(diff_drop_nn),
          ),
        ),
      ),
    )
  } catch {
    MigrationError::DialectCapability(
      dialect=@driver.Dialect::Sqlite,
      operation="drop-non-null-constraint",
      ..
    ) => got_drop_nn_cap = true
    other =>
      fail(
        "expected SQLite DialectCapability drop-non-null-constraint, got: " +
        other.message(),
      )
  }
  assert_true(got_drop_nn_cap)

  // Positive contrast: keeping code_nn unchanged while promoting amt + adding CheckConstraint SUCCEEDS on SQLite!
  let s_ok_chk = @core.Schema::new(entities=[
    @core.Entity::new(
      "BoundaryEnt",
      properties=[
        @core.Property::string("code", nullable=false),
        @core.Property::decimal("amt", precision=18, scale=4, nullable=false),
      ],
      non_null_constraints=[@core.NonNullConstraint::new("code_nn", "code")],
      check_constraints=[
        @core.CheckConstraint::new(
          "amt_positive",
          @core.ScalarExpr::gt(
            @core.ScalarExpr::col("amt"),
            @core.ScalarExpr::decimal(c02_dec("0.0000")),
          ),
        ),
      ],
    ),
  ])
  let c_ok_chk = @computations.new_controller(s_ok_chk, sq2)
  let diff_ok = engine.generate_migration_diff(c_ok_chk)
  let _ = engine.migrate(
    c_ok_chk,
    options=MigrationOptions::new(
      approved_diff=Some(
        approve_migration_diff(diff_ok, c02_default_decisions(diff_ok)),
      ),
    ),
  )
  assert_eq(c02_sqlite_pragma_foreign_keys(sq2), 1L)
  let attach_ok = engine.setup(
    c_ok_chk,
    options=SetupMigrationOptions::attach(),
  )
  assert_eq(attach_ok.mode, Some(SetupManifestMode::Exact))
  sq2.close()

  // 2. Real PostgreSQL 18.4 lossy matrix
  let _ : Unit = @driver.with_isolated_pg_db(
    "c02_03_pg_lossy",
    max_connections=4,
    async fn(pg) {
      let pg_drv : &@driver.DatabaseDriver = pg
      run_c02_03_lossy_blocking_matrix(pg_drv)
    },
  )
  let _ = c_nn_v1
}

///|
async test "SQLite Phase 1/Phase 2 unique constraint & managed index lifecycle boundary: kill-resume, rollback preservation, join-table & scaled PartialUnique" {
  // -------------------------------------------------------------------------
  // Case 1: Entity column promotion + UniqueConstraint REMOVAL + AfterSchemaApplied kill-resume
  // -------------------------------------------------------------------------
  {
    let sq : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    let engine = MigrationEngine::new()
    let clock = @runtime.ManualClock::new(initial_ms=60000L)
    let s1 = @core.Schema::new(entities=[
      @core.Entity::new(
        "PromoUniqRem",
        properties=[
          @core.Property::string("code", nullable=false),
          @core.Property::int("amount", nullable=false),
        ],
        constraints=[@core.UniqueConstraint::new("uniq_code", ["code"])],
      ),
    ])
    let c1 = @computations.new_controller(s1, sq, clock~)
    let _ = engine.setup(c1, options=SetupMigrationOptions::install())
    let _ = c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "PromoUniqRem",
        Map([
          ("code", @driver.SqlValue::Text("U1")),
          ("amount", @driver.SqlValue::Int(42L)),
        ]),
      )
    let s2 = @core.Schema::new(entities=[
      @core.Entity::new("PromoUniqRem", properties=[
        @core.Property::string("code", nullable=false),
        @core.Property::decimal("amount", precision=18, scale=4, nullable=false),
      ]),
    ])
    let c2 = @computations.new_controller(s2, sq, clock~)
    let diff = engine.generate_migration_diff(c2)
    assert_eq(diff.safety.blocking_changes, [])
    let approved = approve_migration_diff(diff, c02_default_decisions(diff))

    let mut crashed = false
    try {
      let _ = engine.migrate(
        c2,
        options=MigrationOptions::new(
          approved_diff=Some(approved),
          fault_injector=Some(
            MigrationFaultInjector::at_point(
              MigrationFaultPoint::AfterSchemaApplied,
            ),
          ),
        ),
      )
    } catch {
      MigrationError::FaultInjected(..) => crashed = true
      other =>
        fail(
          "expected FaultInjected at AfterSchemaApplied, got: " +
          other.message(),
        )
    }
    assert_true(crashed)
    assert_eq(c02_sqlite_pragma_foreign_keys(sq), 1L)
    // Old UniqueConstraint index MUST still be preserved in live catalog after Phase 1!
    let uniq_phys = @storage.managed_unique_index_name(
      "PromoUniqRem",
      "uniq_code",
      ["code"],
    )
    let mid_cat = introspect_database_catalog(sq)
    assert_true(
      mid_cat.tables.get("PromoUniqRem").unwrap().indexes.contains(uniq_phys),
    )

    // Resume with the EXACT SAME approved_diff MUST converge cleanly with zero double-scaling!
    let c2_resume = @computations.new_controller(s2, sq, clock~)
    let _ = engine.migrate(
      c2_resume,
      options=MigrationOptions::new(approved_diff=Some(approved)),
    )
    assert_eq(c02_sqlite_pragma_foreign_keys(sq), 1L)
    assert_eq(c02_sqlite_pragma_fk_check_count(sq), 0)
    let post_cat = introspect_database_catalog(sq)
    assert_false(
      post_cat.tables.get("PromoUniqRem").unwrap().indexes.contains(uniq_phys),
    )
    let raw = sq.query(
      "SELECT typeof(\"amount\"), \"amount\" FROM \"PromoUniqRem\" WHERE \"code\" = 'U1'",
      [],
    )
    assert_eq(raw[0].get_at(0), Some(@driver.SqlValue::Text("integer")))
    assert_eq(raw[0].get_at(1), Some(@driver.SqlValue::Int(420000L)))
    let attach = engine.setup(
      c2_resume,
      options=SetupMigrationOptions::attach(),
    )
    assert_eq(attach.mode, Some(SetupManifestMode::Exact))
    sq.close()
  }

  // -------------------------------------------------------------------------
  // Case 2: Entity column promotion + UniqueConstraint CHANGE failing with Phase 2 UniqueViolation
  //         -> rollback MUST preserve old UniqueConstraint index in catalog!
  // -------------------------------------------------------------------------
  {
    let sq : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    let engine = MigrationEngine::new()
    let clock = @runtime.ManualClock::new(initial_ms=61000L)
    let s1 = @core.Schema::new(entities=[
      @core.Entity::new(
        "PromoUniqRb",
        properties=[
          @core.Property::string("code", nullable=false),
          @core.Property::string("bucket", nullable=false),
          @core.Property::int("amount", nullable=false),
        ],
        constraints=[@core.UniqueConstraint::new("uniq_code", ["code"])],
      ),
    ])
    let c1 = @computations.new_controller(s1, sq, clock~)
    let _ = engine.setup(c1, options=SetupMigrationOptions::install())
    let _ = c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "PromoUniqRb",
        Map([
          ("code", @driver.SqlValue::Text("A1")),
          ("bucket", @driver.SqlValue::Text("SAME")),
          ("amount", @driver.SqlValue::Int(10L)),
        ]),
      )
    let _ = c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "PromoUniqRb",
        Map([
          ("code", @driver.SqlValue::Text("A2")),
          ("bucket", @driver.SqlValue::Text("SAME")),
          ("amount", @driver.SqlValue::Int(20L)),
        ]),
      )
    // v2 promotes amount AND replaces uniq_code(["code"]) with uniq_bucket(["bucket"]) -> duplicate "SAME" triggers UniqueViolation in Phase 2!
    let s2 = @core.Schema::new(entities=[
      @core.Entity::new(
        "PromoUniqRb",
        properties=[
          @core.Property::string("code", nullable=false),
          @core.Property::string("bucket", nullable=false),
          @core.Property::decimal(
            "amount",
            precision=18,
            scale=4,
            nullable=false,
          ),
        ],
        constraints=[@core.UniqueConstraint::new("uniq_bucket", ["bucket"])],
      ),
    ])
    let c2 = @computations.new_controller(s2, sq, clock~)
    let diff = engine.generate_migration_diff(c2)
    let approved = approve_migration_diff(diff, c02_default_decisions(diff))
    let mut got_uniq_err = false
    try {
      let _ = engine.migrate(
        c2,
        options=MigrationOptions::new(approved_diff=Some(approved)),
      )
    } catch {
      MigrationError::Driver(@driver.DriverError::UniqueViolation(..)) =>
        got_uniq_err = true
      other =>
        fail("expected UniqueViolation in Phase 2, got: " + other.message())
    }
    assert_true(got_uniq_err)
    assert_eq(c02_sqlite_pragma_foreign_keys(sq), 1L)
    let old_uniq_phys = @storage.managed_unique_index_name(
      "PromoUniqRb",
      "uniq_code",
      ["code"],
    )
    let cat_after_rb = introspect_database_catalog(sq)
    assert_true(
      cat_after_rb.tables.get("PromoUniqRb").unwrap().indexes.contains(
        old_uniq_phys,
      ),
    )
    sq.close()
  }

  // -------------------------------------------------------------------------
  // Case 3: Unique ManagedIndexSpec CHANGE/REMOVAL & JoinTable UniqueConstraint REMOVAL
  //         combined with column promotion (Phase 1 preserves old indexes, Phase 2 reconciles)
  // -------------------------------------------------------------------------
  {
    let sq : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    let engine = MigrationEngine::new()
    let clock = @runtime.ManualClock::new(initial_ms=62000L)
    let s1 = @core.Schema::new(
      entities=[
        @core.Entity::new(
          "IdxOwner",
          properties=[
            @core.Property::string("slug", nullable=false),
            @core.Property::string("group_key", nullable=false),
            @core.Property::int("quota", nullable=false),
          ],
          indexes=[
            @core.IndexSpec::new("u_slug", ["slug"], unique=true),
            @core.IndexSpec::new("u_legacy", ["slug", "group_key"], unique=true),
          ],
        ),
        @core.Entity::new("IdxItem", properties=[
          @core.Property::string("title", nullable=false),
        ]),
      ],
      relations=[
        @core.Relation::new(
          name=Some("OwnerItemJoin"),
          source="IdxOwner",
          source_property="items",
          target="IdxItem",
          target_property="owners",
          cardinality=@core.Cardinality::ManyToMany,
          properties=[
            @core.Property::string("slot_key", nullable=false),
            @core.Property::int("weight", nullable=false),
          ],
          constraints=[@core.UniqueConstraint::new("uniq_slot", ["slot_key"])],
          indexes=[
            @core.IndexSpec::new("u_join_slot", ["slot_key"], unique=true),
          ],
        ),
      ],
    )
    let c1 = @computations.new_controller(s1, sq, clock~)
    let _ = engine.setup(c1, options=SetupMigrationOptions::install())
    let o1 = c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "IdxOwner",
        Map([
          ("slug", @driver.SqlValue::Text("s-1")),
          ("group_key", @driver.SqlValue::Text("G")),
          ("quota", @driver.SqlValue::Int(10L)),
        ]),
      )
    let o2 = c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "IdxOwner",
        Map([
          ("slug", @driver.SqlValue::Text("s-2")),
          ("group_key", @driver.SqlValue::Text("G")),
          ("quota", @driver.SqlValue::Int(20L)),
        ]),
      )
    let it = c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact("IdxItem", Map([("title", @driver.SqlValue::Text("it-1"))]))
    let _ = c1
      .test_writer(@test_support.TestCap::mint())
      .create_relation(
        "OwnerItemJoin",
        o1.id().unwrap(),
        it.id().unwrap(),
        properties=Map([
          ("slot_key", @driver.SqlValue::Text("slot-a")),
          ("weight", @driver.SqlValue::Int(5L)),
        ]),
      )
    let _ = o2

    // 3a. Unique ManagedIndexSpec `u_slug` redefined to `["group_key"]` (which has duplicate "G"!)
    //     MUST NOT fail prematurely in Phase 1; Phase 2 fails with UniqueViolation and preserves old `u_slug` & `u_legacy`!
    let s2_conflict = @core.Schema::new(
      entities=[
        @core.Entity::new(
          "IdxOwner",
          properties=[
            @core.Property::string("slug", nullable=false),
            @core.Property::string("group_key", nullable=false),
            @core.Property::decimal(
              "quota",
              precision=18,
              scale=4,
              nullable=false,
            ),
          ],
          indexes=[@core.IndexSpec::new("u_slug", ["group_key"], unique=true)],
        ),
        @core.Entity::new("IdxItem", properties=[
          @core.Property::string("title", nullable=false),
        ]),
      ],
      relations=s1.relations,
    )
    let c2_conf = @computations.new_controller(s2_conflict, sq, clock~)
    let diff_conf = engine.generate_migration_diff(c2_conf)
    let appr_conf = approve_migration_diff(
      diff_conf,
      c02_default_decisions(diff_conf),
    )
    let mut got_idx_uniq_err = false
    try {
      let _ = engine.migrate(
        c2_conf,
        options=MigrationOptions::new(approved_diff=Some(appr_conf)),
      )
    } catch {
      MigrationError::Driver(@driver.DriverError::UniqueViolation(..)) =>
        got_idx_uniq_err = true
      other =>
        fail(
          "expected Phase 2 UniqueViolation on changed unique ManagedIndexSpec, got: " +
          other.message(),
        )
    }
    assert_true(got_idx_uniq_err)
    let u_slug_phys = @storage.managed_index_name("IdxOwner", "u_slug")
    let u_legacy_phys = @storage.managed_index_name("IdxOwner", "u_legacy")
    let cat_conf = introspect_database_catalog(sq)
    let owner_idxs = cat_conf.tables.get("IdxOwner").unwrap().indexes
    assert_true(owner_idxs.contains(u_slug_phys))
    assert_true(
      owner_idxs.get(u_slug_phys).unwrap().definition.contains("slug"),
    )
    assert_true(owner_idxs.contains(u_legacy_phys))
    let _ = sq.execute("DELETE FROM \"_MigrationRunState_\"", [])
    let _ = sq.execute("DELETE FROM \"_MigrationOpLog_\"", [])

    // 3b. JoinTable column promotion (`weight: Int -> Decimal(10,2)`) + JoinTable `uniq_slot` removal
    //     + JoinTable unique `u_join_slot` removal with `AfterSchemaApplied` kill-resume!
    // Reset clean DB for 3b
    sq.close()
    let sq3b : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    let c1b = @computations.new_controller(s1, sq3b, clock~)
    let _ = engine.setup(c1b, options=SetupMigrationOptions::install())
    let o1b = c1b
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "IdxOwner",
        Map([
          ("slug", @driver.SqlValue::Text("s-1")),
          ("group_key", @driver.SqlValue::Text("G1")),
          ("quota", @driver.SqlValue::Int(10L)),
        ]),
      )
    let itb = c1b
      .test_writer(@test_support.TestCap::mint())
      .create_fact("IdxItem", Map([("title", @driver.SqlValue::Text("it-1"))]))
    let _ = c1b
      .test_writer(@test_support.TestCap::mint())
      .create_relation(
        "OwnerItemJoin",
        o1b.id().unwrap(),
        itb.id().unwrap(),
        properties=Map([
          ("slot_key", @driver.SqlValue::Text("slot-a")),
          ("weight", @driver.SqlValue::Int(5L)),
        ]),
      )
    let s2_join = @core.Schema::new(entities=s1.entities, relations=[
      @core.Relation::new(
        name=Some("OwnerItemJoin"),
        source="IdxOwner",
        source_property="items",
        target="IdxItem",
        target_property="owners",
        cardinality=@core.Cardinality::ManyToMany,
        properties=[
          @core.Property::string("slot_key", nullable=false),
          @core.Property::decimal(
            "weight",
            precision=10,
            scale=2,
            nullable=false,
          ),
        ],
      ),
    ])
    let c2j = @computations.new_controller(s2_join, sq3b, clock~)
    let diff_j = engine.generate_migration_diff(c2j)
    let appr_j = approve_migration_diff(diff_j, c02_default_decisions(diff_j))
    let mut crashed_j = false
    try {
      let _ = engine.migrate(
        c2j,
        options=MigrationOptions::new(
          approved_diff=Some(appr_j),
          fault_injector=Some(
            MigrationFaultInjector::at_point(
              MigrationFaultPoint::AfterSchemaApplied,
            ),
          ),
        ),
      )
    } catch {
      MigrationError::FaultInjected(..) => crashed_j = true
      other =>
        fail(
          "expected FaultInjected at AfterSchemaApplied on join table, got: " +
          other.message(),
        )
    }
    assert_true(crashed_j)
    let c2j_res = @computations.new_controller(s2_join, sq3b, clock~)
    let _ = engine.migrate(
      c2j_res,
      options=MigrationOptions::new(approved_diff=Some(appr_j)),
    )
    let attach_j = engine.setup(
      c2j_res,
      options=SetupMigrationOptions::attach(),
    )
    assert_eq(attach_j.mode, Some(SetupManifestMode::Exact))
    let jrows = c2j_res
      .storage(@kernel.Cap::mint())
      .find_relations(sq3b, "OwnerItemJoin")
    assert_eq(c02_row_dec_str(jrows[0], "weight"), "5.00")
    sq3b.close()
  }

  // -------------------------------------------------------------------------
  // Case 4: Edge case — PartialUniqueConstraint whose WHERE references a SCALED column
  //         (`amount: Int -> Decimal(18,4)` with `WHERE amount > 10` & duplicate rows at `amount = 5`)
  //         + `AfterSchemaApplied` kill-resume convergence!
  // -------------------------------------------------------------------------
  let sq : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let engine = MigrationEngine::new()
  let clock = @runtime.ManualClock::new(initial_ms=63000L)
  let s1 = @core.Schema::new(entities=[
    @core.Entity::new(
      "ScaledPartial",
      properties=[
        @core.Property::string("code", nullable=false),
        @core.Property::int("amount", nullable=false),
      ],
      constraints=[
        @core.UniqueConstraint::new(
          "uniq_big_code",
          ["code"],
          where_clause=Some(
            @core.BoolExp::atom("amount", @core.MatchOp::gt(Json::number(10.0))),
          ),
        ),
      ],
    ),
  ])
  let c1 = @computations.new_controller(s1, sq, clock~)
  let _ = engine.setup(c1, options=SetupMigrationOptions::install())
  // Duplicate code "DUP" with amount = 5 (<= 10) is LEGAL under v1 AND v2!
  // Without scaling-aware WHERE preservation, scaled 50000 > 10 would falsely trigger UniqueViolation!
  let _ = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "ScaledPartial",
      Map([
        ("code", @driver.SqlValue::Text("DUP")),
        ("amount", @driver.SqlValue::Int(5L)),
      ]),
    )
  let _ = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "ScaledPartial",
      Map([
        ("code", @driver.SqlValue::Text("DUP")),
        ("amount", @driver.SqlValue::Int(5L)),
      ]),
    )
  let _ = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "ScaledPartial",
      Map([
        ("code", @driver.SqlValue::Text("BIG")),
        ("amount", @driver.SqlValue::Int(20L)),
      ]),
    )

  let s2 = @core.Schema::new(entities=[
    @core.Entity::new(
      "ScaledPartial",
      properties=[
        @core.Property::string("code", nullable=false),
        @core.Property::decimal("amount", precision=18, scale=4, nullable=false),
      ],
      constraints=[
        @core.UniqueConstraint::new(
          "uniq_big_code",
          ["code"],
          where_clause=Some(
            @core.BoolExp::atom("amount", @core.MatchOp::gt(Json::number(10.0))),
          ),
        ),
      ],
    ),
  ])
  let c2 = @computations.new_controller(s2, sq, clock~)
  let diff = engine.generate_migration_diff(c2)
  let approved = approve_migration_diff(diff, c02_default_decisions(diff))

  let mut crashed = false
  try {
    let _ = engine.migrate(
      c2,
      options=MigrationOptions::new(
        approved_diff=Some(approved),
        fault_injector=Some(
          MigrationFaultInjector::at_point(
            MigrationFaultPoint::AfterSchemaApplied,
          ),
        ),
      ),
    )
  } catch {
    MigrationError::FaultInjected(..) => crashed = true
    other =>
      fail(
        "expected FaultInjected at AfterSchemaApplied on ScaledPartial, got: " +
        other.message(),
      )
  }
  assert_true(crashed)

  let c2_res = @computations.new_controller(s2, sq, clock~)
  let _ = engine.migrate(
    c2_res,
    options=MigrationOptions::new(approved_diff=Some(approved)),
  )
  assert_eq(c02_sqlite_pragma_foreign_keys(sq), 1L)
  assert_eq(c02_sqlite_pragma_fk_check_count(sq), 0)
  let attach = engine.setup(c2_res, options=SetupMigrationOptions::attach())
  assert_eq(attach.mode, Some(SetupManifestMode::Exact))
  // Verify live partial unique index enforces uniqueness for > 10.0000 and allows duplicates for <= 10.0000
  let _ = c2_res
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "ScaledPartial",
      Map([
        ("code", @driver.SqlValue::Text("DUP")),
        ("amount", @driver.SqlValue::Decimal(c02_dec("9.9999"))),
      ]),
    )
  let mut blocked_dup_big = false
  try {
    let _ = c2_res
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "ScaledPartial",
        Map([
          ("code", @driver.SqlValue::Text("BIG")),
          ("amount", @driver.SqlValue::Decimal(c02_dec("10.0001"))),
        ]),
      )
  } catch {
    @runtime.RuntimeError::Storage(
      @storage.StorageError::UniqueConstraintViolation(..),
    ) => blocked_dup_big = true
    @runtime.RuntimeError::Storage(
      @storage.StorageError::Driver(@driver.DriverError::UniqueViolation(..)),
    ) => blocked_dup_big = true
    other =>
      fail(
        "expected UniqueViolation for duplicate BIG > 10.0000, got: " +
        @debug.to_string(other),
      )
  }
  assert_true(blocked_dup_big)
  sq.close()
}

///|
fn c02_takeover_decisions(
  diff : MigrationDiff,
  strategy_by_ctx~ : Map[String, String] = Map([]),
  default_strategy~ : String = TakeoverStrategy::TakeoverWithBackfill.as_str(),
  comp_decision_by_ctx~ : Map[String, ComputationDecisionKind] = Map([]),
  event_handler_ctxs~ : Map[String, Bool] = Map([]),
) -> Array[MigrationDecision] {
  let out : Array[MigrationDecision] = []
  for req in diff.required_decisions {
    match req {
      MigrationDecisionRequirement::Computation(
        id~,
        data_context~,
        recommended_decision~,
        ..
      ) => {
        let dec = match comp_decision_by_ctx.get(data_context) {
          Some(d) => d
          None =>
            match recommended_decision {
              ComputationDecisionKind::Unrebuildable =>
                ComputationDecisionKind::Unrebuildable
              _ => ComputationDecisionKind::Changed
            }
        }
        out.push(
          MigrationDecision::Computation(
            id~,
            data_context~,
            decision=dec,
            reason="C02 takeover comp approved",
          ),
        )
      }
      MigrationDecisionRequirement::ComputationTakeover(
        data_context~,
        computation_id~,
        target_type~,
        expected_existing_count~,
        expected_host_count~,
        destructive_scope_ref~,
        reason~,
        ..
      ) => {
        let strat = strategy_by_ctx
          .get(data_context)
          .unwrap_or(default_strategy)
        out.push(
          MigrationDecision::ComputationTakeover(
            data_context~,
            computation_id~,
            target_type~,
            old_data_strategy=strat,
            expected_existing_count~,
            expected_host_count~,
            destructive_scope_ref~,
            reason~,
          ),
        )
      }
      MigrationDecisionRequirement::UnclaimedComputationState(
        computation_id~,
        data_context~,
        reason~,
        ..
      ) =>
        out.push(
          MigrationDecision::UnclaimedComputationState(
            computation_id~,
            data_context~,
            decision=Discard,
            reason~,
          ),
        )
      MigrationDecisionRequirement::EventRebuildHandler(data_context~, reason~) =>
        if event_handler_ctxs.contains(data_context) {
          out.push(
            MigrationDecision::EventRebuildHandler(
              data_context~,
              handler_ref=data_context,
              reason~,
            ),
          )
        }
      MigrationDecisionRequirement::ConstraintRemoval(
        table_name~,
        physical_name~,
        constraint_kind~,
        previous_definition~,
        record_name~,
        constraint_name~,
        ..
      ) =>
        out.push(
          MigrationDecision::ConstraintRemoval(
            table_name~,
            physical_name~,
            constraint_kind~,
            previous_definition~,
            record_name~,
            constraint_name~,
            reason="C02 takeover constraint approved",
          ),
        )
      MigrationDecisionRequirement::DestructiveScope(
        data_context~,
        record_name~,
        ids~,
        reason~,
      ) =>
        out.push(
          MigrationDecision::DestructiveScope(
            data_context~,
            record_name~,
            ids~,
            reason~,
          ),
        )
      _ => ()
    }
  }
  out
}

///|
fn c02_row_text(row : @storage.Record, prop : String) -> String {
  match row.get(prop) {
    Some(@driver.SqlValue::Text(s)) => s
    other =>
      fail_str("expected Text for " + prop + ", got " + @debug.to_string(other))
  }
}

///|
fn c02_row_int(row : @storage.Record, prop : String) -> Int64 {
  match row.get(prop) {
    Some(@driver.SqlValue::Int(i)) => i
    other =>
      abort("expected Int for " + prop + ", got " + @debug.to_string(other))
  }
}

///|
fn c02_build_lookup_v1_schema() -> @core.Schema raise @core.SchemaError {
  @core.Schema::compile([
    @core.SchemaModule::new("docs_v1", entities=[
      @core.Entity::new("TkDocVersion", properties=[
        @core.Property::string("code", nullable=false),
        @core.Property::string("title", nullable=false),
        @core.Property::int("size", nullable=false),
      ]),
      @core.Entity::new("TkDoc", properties=[
        @core.Property::string("code", nullable=false),
        @core.Property::string("head_version_id", nullable=true),
        @core.Property::string("head_title", nullable=true),
        @core.Property::int("head_size", nullable=true),
      ]),
    ]),
  ])
}

///|
fn c02_build_lookup_v2_schema(
  with_check~ : Bool = false,
) -> @core.Schema raise @core.SchemaError {
  let chks : Array[@core.CheckConstraint] = if with_check {
    [
      @core.CheckConstraint::new(
        "head_size_non_neg",
        @core.ScalarExpr::Compare(
          op=@core.ScalarCompareOp::Gte,
          lhs=@core.ScalarExpr::col("head_size"),
          rhs=@core.ScalarExpr::int(0L),
        ),
      ),
    ]
  } else {
    []
  }
  @core.Schema::compile([
    @core.SchemaModule::new("docs_base", entities=[
      @core.Entity::new("TkDocVersion", properties=[
        @core.Property::string("code", nullable=false),
        @core.Property::string("title", nullable=false),
        @core.Property::int("size", nullable=false),
      ]),
      @core.Entity::new(
        "TkDoc",
        properties=[
          @core.Property::string("code", nullable=false),
          @core.Property::string("head_version_id", nullable=true),
          @core.Property::string("head_title", nullable=true),
          @core.Property::int("head_size", nullable=true),
        ],
        check_constraints=chks,
      ),
    ]),
    @core.SchemaModule::new(
      "docs_derived",
      dictionaries=[
        @core.RealDictionary::new(
          "tk_total_doc_size",
          @core.ScalarType::Int,
          computation=Some(
            @core.ComputationSpec::Summation(
              @core.SummationSpec::new(
                record_name="TkDoc",
                value_field="head_size",
              ),
            ),
          ),
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("tk_doc_head_lookup"),
          target=@core.BindingTarget::Properties(record="TkDoc", properties=[
            "head_title", "head_size",
          ]),
          spec=@core.ComputationSpec::Lookup(
            @core.LookupSpec::new(
              target_entity="TkDocVersion",
              pointer_property="head_version_id",
              projections=[
                @core.LookupProjectionField::new(
                  host_property="head_title",
                  target_property="title",
                  default_value=Some(Json::string("untitled")),
                ),
                @core.LookupProjectionField::new(
                  host_property="head_size",
                  target_property="size",
                  default_value=Some(Json::number(0.0)),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  ])
}

///|
fn c02_build_keyed_groupby_v1_schema() -> @core.Schema raise @core.SchemaError {
  @core.Schema::compile([
    @core.SchemaModule::new("acct_v1", entities=[
      @core.Entity::new("TkAccount", properties=[
        @core.Property::string("code", nullable=false),
        @core.Property::int("item_cnt", nullable=true),
        @core.Property::decimal(
          "total_amt",
          precision=18,
          scale=4,
          nullable=true,
        ),
        @core.Property::int("min_pts", nullable=true),
        @core.Property::int("max_pts", nullable=true),
      ]),
      @core.Entity::new("TkEntry", properties=[
        @core.Property::string("account_code", nullable=false),
        @core.Property::decimal("amount", precision=18, scale=4, nullable=false),
        @core.Property::int("pts", nullable=false),
      ]),
    ]),
  ])
}

///|
fn c02_build_keyed_groupby_v2_schema(
  with_check~ : Bool = false,
) -> @core.Schema raise @core.SchemaError {
  let chks : Array[@core.CheckConstraint] = if with_check {
    [
      @core.CheckConstraint::new(
        "item_cnt_non_neg",
        @core.ScalarExpr::Compare(
          op=@core.ScalarCompareOp::Gte,
          lhs=@core.ScalarExpr::col("item_cnt"),
          rhs=@core.ScalarExpr::int(0L),
        ),
      ),
    ]
  } else {
    []
  }
  let jk = Some(
    @core.JoinKeySpec::equi_join([
      @core.KeyEquiJoinPair::new(
        host_property="code",
        source_property="account_code",
      ),
    ]),
  )
  @core.Schema::compile([
    @core.SchemaModule::new("acct_base", entities=[
      @core.Entity::new(
        "TkAccount",
        properties=[
          @core.Property::string("code", nullable=false),
          @core.Property::int("item_cnt", nullable=true),
          @core.Property::decimal(
            "total_amt",
            precision=18,
            scale=4,
            nullable=true,
          ),
          @core.Property::int("min_pts", nullable=true),
          @core.Property::int("max_pts", nullable=true),
        ],
        check_constraints=chks,
      ),
      @core.Entity::new("TkEntry", properties=[
        @core.Property::string("account_code", nullable=false),
        @core.Property::decimal("amount", precision=18, scale=4, nullable=false),
        @core.Property::int("pts", nullable=false),
      ]),
    ]),
    @core.SchemaModule::new("acct_derived", computation_bindings=[
      @core.ComputationBinding::new(
        id=Some("TkAccount.item_cnt"),
        target=@core.BindingTarget::Property(
          record="TkAccount",
          property="item_cnt",
        ),
        spec=@core.ComputationSpec::Count(
          @core.CountSpec::new(record_name="TkEntry"),
        ),
        join_key=jk,
      ),
      @core.ComputationBinding::new(
        id=Some("TkAccount.total_amt"),
        target=@core.BindingTarget::Property(
          record="TkAccount",
          property="total_amt",
        ),
        spec=@core.ComputationSpec::Summation(
          @core.SummationSpec::new(record_name="TkEntry", value_field="amount"),
        ),
        join_key=jk,
      ),
      @core.ComputationBinding::new(
        id=Some("TkAccount.min_pts"),
        target=@core.BindingTarget::Property(
          record="TkAccount",
          property="min_pts",
        ),
        spec=@core.ComputationSpec::Min(
          @core.MinSpec::new(
            record_name="TkEntry",
            value_field="pts",
            join_key=jk,
          ),
        ),
        join_key=jk,
      ),
      @core.ComputationBinding::new(
        id=Some("TkAccount.max_pts"),
        target=@core.BindingTarget::Property(
          record="TkAccount",
          property="max_pts",
        ),
        spec=@core.ComputationSpec::Max(
          @core.MaxSpec::new(
            record_name="TkEntry",
            value_field="pts",
            join_key=jk,
          ),
        ),
        join_key=jk,
      ),
    ]),
  ])
}

///|
fn c02_build_rsm_and_sm_v1_schema() -> @core.Schema raise @core.SchemaError {
  @core.Schema::compile([
    @core.SchemaModule::new("jobs_v1", entities=[
      @core.Entity::new("TkJob", properties=[
        @core.Property::string("code", nullable=false),
        @core.Property::string("status", nullable=true),
        @core.Property::int("version", nullable=true),
        @core.Property::string("note", nullable=true),
        @core.Property::int("attempt_fence", nullable=true),
      ]),
      @core.Entity::new("TkJobEvent", properties=[
        @core.Property::string("job_id", nullable=false),
        @core.Property::string("action", nullable=false),
        @core.Property::string("next_note", nullable=false),
        @core.Property::int("expected_version", nullable=false),
        @core.Property::int("expected_fence", nullable=false),
      ]),
      @core.Entity::new("TkTicket", properties=[
        @core.Property::string("code", nullable=false),
        @core.Property::string("stage", nullable=true),
      ]),
      @core.Entity::new("TkTicketEvent", properties=[
        @core.Property::string("ticket_id", nullable=false),
        @core.Property::string("action", nullable=false),
      ]),
    ]),
  ])
}

///|
fn c02_build_rsm_and_sm_v2_schema(
  include_ticket_sm~ : Bool = true,
) -> @core.Schema raise @core.SchemaError {
  let bindings : Array[@core.ComputationBinding] = [
    @core.ComputationBinding::new(
      id=Some("tk_job_rsm"),
      target=@core.BindingTarget::Properties(record="TkJob", properties=[
        "status", "version", "note",
      ]),
      spec=@core.ComputationSpec::RecordStateMachine(
        @core.RecordStateMachineSpec::new(
          state_property="status",
          owned_properties=["note"],
          version_property=Some("version"),
          expected_version_path=Some("record.expected_version"),
          fence_property=Some("attempt_fence"),
          expected_fence_path=Some("record.expected_fence"),
          states=[
            @core.StateNodeSpec::new("pending"),
            @core.StateNodeSpec::new("running"),
            @core.StateNodeSpec::new("done"),
          ],
          initial_state="pending",
          transfers=[
            @core.RecordStateTransferSpec::new(
              current="pending",
              next="running",
              trigger_record="TkJobEvent",
              trigger_mutation=@core.MutationEventKind::Create,
              trigger_match=Some(
                @core.BoolExp::atom(
                  "action",
                  @core.MatchOp::eq(Json::string("start")),
                ),
              ),
              target_id_path="record.job_id",
              patch_fields=[
                @core.FieldPatchSpec::new(
                  property="note",
                  expr=@core.FieldPatchExpr::EventPath("record.next_note"),
                ),
              ],
            ),
            @core.RecordStateTransferSpec::new(
              current="running",
              next="done",
              trigger_record="TkJobEvent",
              trigger_mutation=@core.MutationEventKind::Create,
              trigger_match=Some(
                @core.BoolExp::atom(
                  "action",
                  @core.MatchOp::eq(Json::string("finish")),
                ),
              ),
              target_id_path="record.job_id",
              patch_fields=[
                @core.FieldPatchSpec::new(
                  property="note",
                  expr=@core.FieldPatchExpr::EventPath("record.next_note"),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  ]
  if include_ticket_sm {
    bindings.push(
      @core.ComputationBinding::new(
        id=Some("TkTicket.stage"),
        target=@core.BindingTarget::Property(
          record="TkTicket",
          property="stage",
        ),
        spec=@core.ComputationSpec::StateMachine(
          @core.StateMachineSpec::new(
            states=[
              @core.StateNodeSpec::new("open"),
              @core.StateNodeSpec::new("in_progress"),
              @core.StateNodeSpec::new("closed"),
            ],
            initial_state="open",
            transfers=[
              @core.StateTransferSpec::new(
                current="open",
                next="in_progress",
                trigger_record="TkTicketEvent",
                trigger_mutation=@core.MutationEventKind::Create,
                trigger_match=Some(
                  @core.BoolExp::atom(
                    "action",
                    @core.MatchOp::eq(Json::string("begin")),
                  ),
                ),
                target_id_path="record.ticket_id",
              ),
              @core.StateTransferSpec::new(
                current="in_progress",
                next="closed",
                trigger_record="TkTicketEvent",
                trigger_mutation=@core.MutationEventKind::Create,
                trigger_match=Some(
                  @core.BoolExp::atom(
                    "action",
                    @core.MatchOp::eq(Json::string("close")),
                  ),
                ),
                target_id_path="record.ticket_id",
              ),
            ],
          ),
        ),
      ),
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "jobs_v2",
      entities=[
        @core.Entity::new("TkJob", properties=[
          @core.Property::string("code", nullable=false),
          @core.Property::string("status", nullable=true),
          @core.Property::int("version", nullable=true),
          @core.Property::string("note", nullable=true),
          @core.Property::int(
            "attempt_fence",
            nullable=true,
            default_value=Some(
              @core.DefaultValueSpec::literal(Json::number(0.0)),
            ),
          ),
        ]),
        @core.Entity::new("TkJobEvent", properties=[
          @core.Property::string("job_id", nullable=false),
          @core.Property::string("action", nullable=false),
          @core.Property::string("next_note", nullable=false),
          @core.Property::int("expected_version", nullable=false),
          @core.Property::int("expected_fence", nullable=false),
        ]),
        @core.Entity::filtered(
          "TkRunningJob",
          base_entity="TkJob",
          match_exp=@core.BoolExp::atom(
            "status",
            @core.MatchOp::eq(Json::string("running")),
          ),
        ),
        @core.Entity::new("TkTicket", properties=[
          @core.Property::string("code", nullable=false),
          @core.Property::string("stage", nullable=true),
        ]),
        @core.Entity::new("TkTicketEvent", properties=[
          @core.Property::string("ticket_id", nullable=false),
          @core.Property::string("action", nullable=false),
        ]),
      ],
      dictionaries=[
        @core.RealDictionary::new(
          "tk_running_job_cnt",
          @core.ScalarType::Int,
          computation=Some(
            @core.ComputationSpec::Count(
              @core.CountSpec::new(record_name="TkRunningJob"),
            ),
          ),
        ),
      ],
      computation_bindings=bindings,
      external_processes=[
        @core.ExternalProcessSpec::new(
          name="tk_job_attempts",
          host_entity="TkJob",
          attempt_fence_property="attempt_fence",
          outbox_topic="tk_job_attempts",
        ),
      ],
    ),
  ])
}

///|
/// The fence of `TkJob` was a column of the application and is one the process
/// advances now. No computation has it, so nothing asks to take it over: its
/// values stay as they are.
fn c02_check_fence_changes_owner(diff : MigrationDiff) -> Unit raise {
  let told : Array[(String, ChangeType, String)] = []
  for change in diff.changes {
    match change {
      Property(data_context~, change_type~, reason~, ..)
      | Storage(data_context~, change_type~, reason~, ..) =>
        if data_context
          is ("property:TkJob.attempt_fence"
          | "external-process:tk_job_attempts") {
          told.push((data_context, change_type, reason))
        }
      _ => ()
    }
  }
  assert_eq(told, [
    (
      "property:TkJob.attempt_fence",
      ChangeType::Changed,
      "property default_value, computed changed",
    ),
    (
      "external-process:tk_job_attempts",
      ChangeType::Added,
      "external process 'tk_job_attempts' was added",
    ),
  ])
  for req in diff.required_decisions {
    assert_false(@debug.to_string(req).contains("attempt_fence"))
  }
}

///|
async fn run_c02_04_takeover_with_backfill_on_driver(
  driver : &@driver.DatabaseDriver,
  fresh_driver : &@driver.DatabaseDriver,
) -> Unit {
  let engine = MigrationEngine::new()
  let clock = @runtime.ManualClock::new(initial_ms=70000L)

  // =========================================================================
  // 4A. Fact -> Lookup (TakeoverTargetType::Properties multi-column) + downstream Summation
  //     Covers stale overwrite, already-matching row NOT wiped on Skip, NULL pointer default,
  //     and post-takeover live write parity against a fresh DB!
  // =========================================================================
  {
    reset_driver_tables(driver)
    reset_driver_tables(fresh_driver)
    let s1 = c02_build_lookup_v1_schema()
    let s2 = c02_build_lookup_v2_schema()
    let c1 = make_controller_with_builtins(driver, s1)
    let _ = engine.setup(c1, options=SetupMigrationOptions::install())
    let v1_rec = c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkDocVersion",
        Map([
          ("code", @driver.SqlValue::Text("V1")),
          ("title", @driver.SqlValue::Text("Spec v1")),
          ("size", @driver.SqlValue::Int(100L)),
        ]),
      )
    let v2_rec = c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkDocVersion",
        Map([
          ("code", @driver.SqlValue::Text("V2")),
          ("title", @driver.SqlValue::Text("Spec v2")),
          ("size", @driver.SqlValue::Int(250L)),
        ]),
      )
    let v1_id = v1_rec.id().unwrap()
    let v2_id = v2_rec.id().unwrap()
    // D1 has stale values -> must be overwritten with Spec v1 / 100
    let _ = c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkDoc",
        Map([
          ("code", @driver.SqlValue::Text("D1")),
          ("head_version_id", @driver.SqlValue::Text(v1_id)),
          ("head_title", @driver.SqlValue::Text("STALE_OLD")),
          ("head_size", @driver.SqlValue::Int(999L)),
        ]),
      )
    // D2 ALREADY holds exact target values -> LookupHandle::compute_full returns Skip -> MUST NOT become NULL!
    let _ = c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkDoc",
        Map([
          ("code", @driver.SqlValue::Text("D2")),
          ("head_version_id", @driver.SqlValue::Text(v2_id)),
          ("head_title", @driver.SqlValue::Text("Spec v2")),
          ("head_size", @driver.SqlValue::Int(250L)),
        ]),
      )
    // D3 has NULL pointer + legacy garbage -> must be overwritten with declared defaults ("untitled", 0)
    let d3 = c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkDoc",
        Map([
          ("code", @driver.SqlValue::Text("D3")),
          ("head_title", @driver.SqlValue::Text("ORPHAN")),
          ("head_size", @driver.SqlValue::Int(77L)),
        ]),
      )
    let d3_id = d3.id().unwrap()

    let c2 = make_controller_with_builtins(driver, s2)
    let diff = engine.generate_migration_diff(c2)
    assert_false(diff.compatibility.compatible)
    assert_eq(diff.summary.computation_takeovers.length(), 1)
    assert_eq(
      diff.summary.computation_takeovers[0].target_type,
      TakeoverTargetType::Properties,
    )
    assert_eq(diff.summary.computation_takeovers[0].expected_existing_count, 3)
    assert_eq(
      diff.summary.computation_takeovers[0].expected_host_count,
      Some(3),
    )
    let approved = approve_migration_diff(
      diff,
      c02_takeover_decisions(
        diff,
        default_strategy=TakeoverStrategy::TakeoverWithBackfill.as_str(),
      ),
    )
    let _ = engine.migrate(
      c2,
      options=MigrationOptions::new(approved_diff=Some(approved)),
    )
    let docs_after = c2.find_records(
      "TkDoc",
      modifier=Some(
        @storage.Modifier::new(order_by=[@storage.OrderBy::asc("code")]),
      ),
    )
    assert_eq(docs_after.length(), 3)
    assert_eq(c02_row_text(docs_after[0], "head_title"), "Spec v1")
    assert_eq(c02_row_int(docs_after[0], "head_size"), 100L)
    assert_eq(c02_row_text(docs_after[1], "head_title"), "Spec v2")
    assert_eq(c02_row_int(docs_after[1], "head_size"), 250L)
    assert_eq(c02_row_text(docs_after[2], "head_title"), "untitled")
    assert_eq(c02_row_int(docs_after[2], "head_size"), 0L)
    assert_eq(
      c2.get_global_value("tk_total_doc_size"),
      Some(@driver.SqlValue::Float(350.0)),
    )

    // Post-takeover live writes on migrated DB vs fresh v2 DB
    let _ = c2
      .test_writer(@test_support.TestCap::mint())
      .update_fact(
        "TkDocVersion",
        @storage.MatchExp::Eq("code", @driver.SqlValue::Text("V1")),
        Map([("size", @driver.SqlValue::Int(120L))]),
      )
    let _ = c2
      .test_writer(@test_support.TestCap::mint())
      .update_fact(
        "TkDoc",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(d3_id)),
        Map([("head_version_id", @driver.SqlValue::Text(v2_id))]),
      )
    let _ = c2
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkDoc",
        Map([
          ("code", @driver.SqlValue::Text("D4")),
          ("head_version_id", @driver.SqlValue::Text(v1_id)),
        ]),
      )

    // Fresh DB parity reference
    let cf = make_controller_with_builtins(fresh_driver, s2)
    let _ = engine.setup(cf, options=SetupMigrationOptions::install())
    let fv1 = cf
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkDocVersion",
        Map([
          ("code", @driver.SqlValue::Text("V1")),
          ("title", @driver.SqlValue::Text("Spec v1")),
          ("size", @driver.SqlValue::Int(100L)),
        ]),
      )
    let fv2 = cf
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkDocVersion",
        Map([
          ("code", @driver.SqlValue::Text("V2")),
          ("title", @driver.SqlValue::Text("Spec v2")),
          ("size", @driver.SqlValue::Int(250L)),
        ]),
      )
    let _ = cf
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkDoc",
        Map([
          ("code", @driver.SqlValue::Text("D1")),
          ("head_version_id", @driver.SqlValue::Text(fv1.id().unwrap())),
        ]),
      )
    let _ = cf
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkDoc",
        Map([
          ("code", @driver.SqlValue::Text("D2")),
          ("head_version_id", @driver.SqlValue::Text(fv2.id().unwrap())),
        ]),
      )
    let fd3 = cf
      .test_writer(@test_support.TestCap::mint())
      .create_fact("TkDoc", Map([("code", @driver.SqlValue::Text("D3"))]))
    let _ = cf
      .test_writer(@test_support.TestCap::mint())
      .update_fact(
        "TkDocVersion",
        @storage.MatchExp::Eq("code", @driver.SqlValue::Text("V1")),
        Map([("size", @driver.SqlValue::Int(120L))]),
      )
    let _ = cf
      .test_writer(@test_support.TestCap::mint())
      .update_fact(
        "TkDoc",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(fd3.id().unwrap())),
        Map([("head_version_id", @driver.SqlValue::Text(fv2.id().unwrap()))]),
      )
    let _ = cf
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkDoc",
        Map([
          ("code", @driver.SqlValue::Text("D4")),
          ("head_version_id", @driver.SqlValue::Text(fv1.id().unwrap())),
        ]),
      )

    let mig_docs = c2.find_records(
      "TkDoc",
      modifier=Some(
        @storage.Modifier::new(order_by=[@storage.OrderBy::asc("code")]),
      ),
    )
    let fresh_docs = cf.find_records(
      "TkDoc",
      modifier=Some(
        @storage.Modifier::new(order_by=[@storage.OrderBy::asc("code")]),
      ),
    )
    assert_eq(mig_docs.length(), fresh_docs.length())
    for i = 0; i < mig_docs.length(); i = i + 1 {
      assert_eq(
        c02_row_text(mig_docs[i], "code"),
        c02_row_text(fresh_docs[i], "code"),
      )
      assert_eq(
        c02_row_text(mig_docs[i], "head_title"),
        c02_row_text(fresh_docs[i], "head_title"),
      )
      assert_eq(
        c02_row_int(mig_docs[i], "head_size"),
        c02_row_int(fresh_docs[i], "head_size"),
      )
    }
    assert_eq(
      c2.get_global_value("tk_total_doc_size"),
      cf.get_global_value("tk_total_doc_size"),
    )
  }

  // =========================================================================
  // 4B. Fact -> Keyed GroupBy (Count, Summation Decimal(18,4), Min, Max)
  //     Tests BOTH "takeover-with-backfill" and backward-compat alias "discard-and-rebuild"
  // =========================================================================
  {
    reset_driver_tables(driver)
    reset_driver_tables(fresh_driver)
    let s1 = c02_build_keyed_groupby_v1_schema()
    let s2 = c02_build_keyed_groupby_v2_schema()
    let c1 = make_controller_with_builtins(driver, s1)
    let _ = engine.setup(c1, options=SetupMigrationOptions::install())
    let _ = c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkAccount",
        Map([
          ("code", @driver.SqlValue::Text("A1")),
          ("item_cnt", @driver.SqlValue::Int(999L)),
          ("total_amt", @driver.SqlValue::Decimal(c02_dec("9999.9999"))),
          ("min_pts", @driver.SqlValue::Int(1L)),
          ("max_pts", @driver.SqlValue::Int(99999L)),
        ]),
      )
    let _ = c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkAccount",
        Map([
          ("code", @driver.SqlValue::Text("A2")),
          ("item_cnt", @driver.SqlValue::Int(5L)),
          ("total_amt", @driver.SqlValue::Decimal(c02_dec("12.3400"))),
          ("min_pts", @driver.SqlValue::Int(50L)),
          ("max_pts", @driver.SqlValue::Int(50L)),
        ]),
      )
    let _ = c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkEntry",
        Map([
          ("account_code", @driver.SqlValue::Text("A1")),
          ("amount", @driver.SqlValue::Decimal(c02_dec("10.2500"))),
          ("pts", @driver.SqlValue::Int(30L)),
        ]),
      )
    let _ = c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkEntry",
        Map([
          ("account_code", @driver.SqlValue::Text("A1")),
          ("amount", @driver.SqlValue::Decimal(c02_dec("25.7500"))),
          ("pts", @driver.SqlValue::Int(80L)),
        ]),
      )

    let c2 = make_controller_with_builtins(driver, s2)
    let diff = engine.generate_migration_diff(c2)
    assert_eq(diff.summary.computation_takeovers.length(), 4)
    let strategy_map : Map[String, String] = Map([
      (
        "property:TkAccount.item_cnt",
        TakeoverStrategy::TakeoverWithBackfill.as_str(),
      ),
      ("property:TkAccount.total_amt", "discard-and-rebuild"),
      (
        "property:TkAccount.min_pts",
        TakeoverStrategy::TakeoverWithBackfill.as_str(),
      ),
      ("property:TkAccount.max_pts", "discard-and-rebuild"),
    ])
    let approved = approve_migration_diff(
      diff,
      c02_takeover_decisions(diff, strategy_by_ctx=strategy_map),
    )
    let _ = engine.migrate(
      c2,
      options=MigrationOptions::new(approved_diff=Some(approved)),
    )

    // Post-takeover live writes
    let _ = c2
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkEntry",
        Map([
          ("account_code", @driver.SqlValue::Text("A1")),
          ("amount", @driver.SqlValue::Decimal(c02_dec("4.0000"))),
          ("pts", @driver.SqlValue::Int(10L)),
        ]),
      )
    let _ = c2
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkEntry",
        Map([
          ("account_code", @driver.SqlValue::Text("A2")),
          ("amount", @driver.SqlValue::Decimal(c02_dec("5.5000"))),
          ("pts", @driver.SqlValue::Int(42L)),
        ]),
      )

    // Fresh DB parity
    let cf = make_controller_with_builtins(fresh_driver, s2)
    let _ = engine.setup(cf, options=SetupMigrationOptions::install())
    let _ = cf
      .test_writer(@test_support.TestCap::mint())
      .create_fact("TkAccount", Map([("code", @driver.SqlValue::Text("A1"))]))
    let _ = cf
      .test_writer(@test_support.TestCap::mint())
      .create_fact("TkAccount", Map([("code", @driver.SqlValue::Text("A2"))]))
    let _ = cf
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkEntry",
        Map([
          ("account_code", @driver.SqlValue::Text("A1")),
          ("amount", @driver.SqlValue::Decimal(c02_dec("10.2500"))),
          ("pts", @driver.SqlValue::Int(30L)),
        ]),
      )
    let _ = cf
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkEntry",
        Map([
          ("account_code", @driver.SqlValue::Text("A1")),
          ("amount", @driver.SqlValue::Decimal(c02_dec("25.7500"))),
          ("pts", @driver.SqlValue::Int(80L)),
        ]),
      )
    let _ = cf
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkEntry",
        Map([
          ("account_code", @driver.SqlValue::Text("A1")),
          ("amount", @driver.SqlValue::Decimal(c02_dec("4.0000"))),
          ("pts", @driver.SqlValue::Int(10L)),
        ]),
      )
    let _ = cf
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkEntry",
        Map([
          ("account_code", @driver.SqlValue::Text("A2")),
          ("amount", @driver.SqlValue::Decimal(c02_dec("5.5000"))),
          ("pts", @driver.SqlValue::Int(42L)),
        ]),
      )

    let mig_accts = c2.find_records(
      "TkAccount",
      modifier=Some(
        @storage.Modifier::new(order_by=[@storage.OrderBy::asc("code")]),
      ),
    )
    let fresh_accts = cf.find_records(
      "TkAccount",
      modifier=Some(
        @storage.Modifier::new(order_by=[@storage.OrderBy::asc("code")]),
      ),
    )
    assert_eq(mig_accts.length(), 2)
    for i = 0; i < 2; i = i + 1 {
      assert_eq(
        c02_row_int(mig_accts[i], "item_cnt"),
        c02_row_int(fresh_accts[i], "item_cnt"),
      )
      assert_eq(
        c02_row_dec_str(mig_accts[i], "total_amt"),
        c02_row_dec_str(fresh_accts[i], "total_amt"),
      )
      assert_eq(
        c02_row_int(mig_accts[i], "min_pts"),
        c02_row_int(fresh_accts[i], "min_pts"),
      )
      assert_eq(
        c02_row_int(mig_accts[i], "max_pts"),
        c02_row_int(fresh_accts[i], "max_pts"),
      )
    }
    assert_eq(c02_row_int(mig_accts[0], "item_cnt"), 3L)
    assert_eq(c02_row_dec_str(mig_accts[0], "total_amt"), "40.0000")
    assert_eq(c02_row_int(mig_accts[0], "min_pts"), 10L)
    assert_eq(c02_row_int(mig_accts[0], "max_pts"), 80L)
  }

  // =========================================================================
  // 4C. Fact -> RecordStateMachine (TakeoverTargetType::Properties + fence_property)
  //     with TakeoverWithBackfill + EventRebuildHandler JSON patch + downstream FilteredEntity Count
  // =========================================================================
  {
    reset_driver_tables(driver)
    reset_driver_tables(fresh_driver)
    let s1 = c02_build_rsm_and_sm_v1_schema()
    let s2 = c02_build_rsm_and_sm_v2_schema(include_ticket_sm=false)
    let c1 = make_controller_with_builtins(driver, s1)
    let _ = engine.setup(c1, options=SetupMigrationOptions::install())
    let j1 = c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkJob",
        Map([
          ("code", @driver.SqlValue::Text("J1")),
          ("status", @driver.SqlValue::Text("legacy_invalid_state")),
          ("version", @driver.SqlValue::Int(99L)),
          ("note", @driver.SqlValue::Text("stale_note")),
          ("attempt_fence", @driver.SqlValue::Int(4L)),
        ]),
      )
    let j1_id = j1.id().unwrap()

    let c2 = make_controller_with_builtins(driver, s2)
    let diff = engine.generate_migration_diff(c2)
    let rsm_ctx = "properties:TkJob:note,status,version"
    c02_check_fence_changes_owner(diff)
    assert_eq(diff.summary.computation_takeovers.length(), 1)
    assert_eq(
      diff.summary.computation_takeovers[0].target_type,
      TakeoverTargetType::Properties,
    )
    let mut saw_stripped_fields = false
    let er_handlers : Map[String, EventRebuildHandlerFn] = Map([
      (
        rsm_ctx,
        async fn(hctx) raise MigrationError {
          let _ = hctx.controller.get_global_value("tk_running_job_cnt") catch {
            err => raise MigrationError::Runtime(err)
          }
          match hctx.record {
            Some(rec) =>
              // Taken-over properties must be stripped, while non-taken-over columns remain visible
              if rec.get("status") is None &&
                rec.get("version") is None &&
                rec.get("note") is None &&
                rec.get("attempt_fence") == Some(@driver.SqlValue::Int(4L)) {
                saw_stripped_fields = true
              }
            None => ()
          }
          Some(
            @driver.SqlValue::Text(
              "{\"status\":\"pending\",\"version\":0,\"note\":\"rebuilt\"}",
            ),
          )
        },
      ),
    ])
    let approved = approve_migration_diff(
      diff,
      c02_takeover_decisions(
        diff,
        default_strategy=TakeoverStrategy::TakeoverWithBackfill.as_str(),
        event_handler_ctxs=Map([(rsm_ctx, true)]),
      ),
    )
    let _ = engine.migrate(
      c2,
      options=MigrationOptions::new(
        approved_diff=Some(approved),
        handlers=MigrationHandlers::new(event_rebuild=er_handlers),
      ),
    )
    assert_true(saw_stripped_fields)
    let j1_after = c2
      .find_one(
        "TkJob",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(j1_id)),
      )
      .unwrap()
    assert_eq(c02_row_text(j1_after, "status"), "pending")
    assert_eq(c02_row_int(j1_after, "version"), 0L)
    assert_eq(c02_row_text(j1_after, "note"), "rebuilt")
    assert_eq(c02_row_int(j1_after, "attempt_fence"), 4L)
    assert_eq(
      c2.get_global_value("tk_running_job_cnt"),
      Some(@driver.SqlValue::Int(0L)),
    )

    // Post-takeover atomic CAS state transition: pending -> running
    let _ = c2
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkJobEvent",
        Map([
          ("job_id", @driver.SqlValue::Text(j1_id)),
          ("action", @driver.SqlValue::Text("start")),
          ("next_note", @driver.SqlValue::Text("worker-started")),
          ("expected_version", @driver.SqlValue::Int(0L)),
          ("expected_fence", @driver.SqlValue::Int(4L)),
        ]),
      )
    let j1_running = c2
      .find_one(
        "TkJob",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(j1_id)),
      )
      .unwrap()
    assert_eq(c02_row_text(j1_running, "status"), "running")
    assert_eq(c02_row_int(j1_running, "version"), 1L)
    assert_eq(c02_row_text(j1_running, "note"), "worker-started")
    assert_eq(
      c2.get_global_value("tk_running_job_cnt"),
      Some(@driver.SqlValue::Int(1L)),
    )

    // Fresh DB parity
    let cf = make_controller_with_builtins(fresh_driver, s2)
    let _ = engine.setup(cf, options=SetupMigrationOptions::install())
    let fj1 = cf
      .test_writer(@test_support.TestCap::mint())
      .create_fact("TkJob", Map([("code", @driver.SqlValue::Text("J1"))]))
    let _ = cf
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkJobEvent",
        Map([
          ("job_id", @driver.SqlValue::Text(fj1.id().unwrap())),
          ("action", @driver.SqlValue::Text("start")),
          ("next_note", @driver.SqlValue::Text("worker-started")),
          ("expected_version", @driver.SqlValue::Int(0L)),
          // No attempt was started yet.
          ("expected_fence", @driver.SqlValue::Int(0L)),
        ]),
      )
    let fj1_running = cf
      .find_one(
        "TkJob",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(fj1.id().unwrap())),
      )
      .unwrap()
    assert_eq(
      c02_row_text(j1_running, "status"),
      c02_row_text(fj1_running, "status"),
    )
    assert_eq(
      c02_row_int(j1_running, "version"),
      c02_row_int(fj1_running, "version"),
    )
    assert_eq(
      c02_row_text(j1_running, "note"),
      c02_row_text(fj1_running, "note"),
    )
    assert_eq(
      c2.get_global_value("tk_running_job_cnt"),
      cf.get_global_value("tk_running_job_cnt"),
    )
    // Verify Fact(nullable=false) -> ComputationTakeover(nullable=false) relaxes physical NOT NULL
    // so post-migration create_fact without derived fields works on BOTH SQLite and PG!
    reset_driver_tables(driver)
    let s1_nn = @core.Schema::compile([
      @core.SchemaModule::new("strict_nn_v1", entities=[
        @core.Entity::new("TkStrictHost", properties=[
          @core.Property::string("code", nullable=false),
          @core.Property::int("cnt", nullable=false),
        ]),
        @core.Entity::new("TkStrictItem", properties=[
          @core.Property::string("host_code", nullable=false),
        ]),
      ]),
    ])
    let s2_nn = @core.Schema::compile([
      @core.SchemaModule::new(
        "strict_nn_v2",
        entities=[
          @core.Entity::new("TkStrictHost", properties=[
            @core.Property::string("code", nullable=false),
            @core.Property::int("cnt", nullable=false),
          ]),
          @core.Entity::new("TkStrictItem", properties=[
            @core.Property::string("host_code", nullable=false),
          ]),
        ],
        computation_bindings=[
          @core.ComputationBinding::new(
            id=Some("TkStrictHost.cnt"),
            target=@core.BindingTarget::Property(
              record="TkStrictHost",
              property="cnt",
            ),
            spec=@core.ComputationSpec::Count(
              @core.CountSpec::new(record_name="TkStrictItem"),
            ),
            join_key=Some(
              @core.JoinKeySpec::equi_join([
                @core.KeyEquiJoinPair::new(
                  host_property="code",
                  source_property="host_code",
                ),
              ]),
            ),
          ),
        ],
      ),
    ])
    let c1_nn = make_controller_with_builtins(driver, s1_nn)
    let _ = engine.setup(c1_nn, options=SetupMigrationOptions::install())
    let _ = c1_nn
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkStrictHost",
        Map([
          ("code", @driver.SqlValue::Text("H1")),
          ("cnt", @driver.SqlValue::Int(42L)),
        ]),
      )
    let _ = c1_nn
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkStrictItem",
        Map([("host_code", @driver.SqlValue::Text("H1"))]),
      )
    let c2_nn = make_controller_with_builtins(driver, s2_nn)
    let diff_nn = engine.generate_migration_diff(c2_nn)
    let appr_nn = approve_migration_diff(
      diff_nn,
      c02_takeover_decisions(
        diff_nn,
        default_strategy=TakeoverStrategy::TakeoverWithBackfill.as_str(),
      ),
    )
    let _ = engine.migrate(
      c2_nn,
      options=MigrationOptions::new(approved_diff=Some(appr_nn)),
    )
    // Creating a brand-new host WITHOUT specifying derived `cnt` MUST succeed!
    let h_new = c2_nn
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkStrictHost",
        Map([("code", @driver.SqlValue::Text("H2"))]),
      )
    let h_new_reloaded = c2_nn
      .find_one(
        "TkStrictHost",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(h_new.id().unwrap())),
      )
      .unwrap()
    assert_eq(c02_row_int(h_new_reloaded, "cnt"), 0L)
    let h1_after = c2_nn
      .find_one(
        "TkStrictHost",
        @storage.MatchExp::Eq("code", @driver.SqlValue::Text("H1")),
      )
      .unwrap()
    assert_eq(c02_row_int(h1_after, "cnt"), 1L)
  }
  let _ = clock
}

///|
async fn run_c02_05_takeover_preserve_existing_on_driver(
  driver : &@driver.DatabaseDriver,
  fresh_driver : &@driver.DatabaseDriver,
) -> Unit {
  let engine = MigrationEngine::new()

  // =========================================================================
  // 5A. Fact -> Lookup (Properties multi-column) with TakeoverPreserveExisting
  //     + CheckConstraint validation + post-takeover incremental convergence
  // =========================================================================
  {
    reset_driver_tables(driver)
    reset_driver_tables(fresh_driver)
    let s1 = c02_build_lookup_v1_schema()
    let s2 = c02_build_lookup_v2_schema(with_check=true)
    let c1 = make_controller_with_builtins(driver, s1)
    let _ = engine.setup(c1, options=SetupMigrationOptions::install())
    let v1_rec = c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkDocVersion",
        Map([
          ("code", @driver.SqlValue::Text("V1")),
          ("title", @driver.SqlValue::Text("Live v1")),
          ("size", @driver.SqlValue::Int(100L)),
        ]),
      )
    let v2_rec = c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkDocVersion",
        Map([
          ("code", @driver.SqlValue::Text("V2")),
          ("title", @driver.SqlValue::Text("Live v2")),
          ("size", @driver.SqlValue::Int(200L)),
        ]),
      )
    // D1 carries historical frozen values distinct from V1 -> MUST be preserved!
    let d1 = c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkDoc",
        Map([
          ("code", @driver.SqlValue::Text("D1")),
          ("head_version_id", @driver.SqlValue::Text(v1_rec.id().unwrap())),
          ("head_title", @driver.SqlValue::Text("Frozen Archive")),
          ("head_size", @driver.SqlValue::Int(500L)),
        ]),
      )
    let d2 = c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkDoc",
        Map([
          ("code", @driver.SqlValue::Text("D2")),
          ("head_version_id", @driver.SqlValue::Text(v2_rec.id().unwrap())),
          ("head_title", @driver.SqlValue::Text("Live v2")),
          ("head_size", @driver.SqlValue::Int(200L)),
        ]),
      )

    let c2 = make_controller_with_builtins(driver, s2)
    let diff = engine.generate_migration_diff(c2)
    let approved = approve_migration_diff(
      diff,
      c02_takeover_decisions(
        diff,
        default_strategy=TakeoverStrategy::TakeoverPreserveExisting.as_str(),
      ),
    )
    let _ = engine.migrate(
      c2,
      options=MigrationOptions::new(approved_diff=Some(approved)),
    )
    let d1_after = c2
      .find_one(
        "TkDoc",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(d1.id().unwrap())),
      )
      .unwrap()
    assert_eq(c02_row_text(d1_after, "head_title"), "Frozen Archive")
    assert_eq(c02_row_int(d1_after, "head_size"), 500L)

    // Incremental update on V2 updates D2 atomically without touching D1
    let _ = c2
      .test_writer(@test_support.TestCap::mint())
      .update_fact(
        "TkDocVersion",
        @storage.MatchExp::Eq("code", @driver.SqlValue::Text("V2")),
        Map([
          ("title", @driver.SqlValue::Text("Live v2.1")),
          ("size", @driver.SqlValue::Int(333L)),
        ]),
      )
    let d2_upd = c2
      .find_one(
        "TkDoc",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(d2.id().unwrap())),
      )
      .unwrap()
    assert_eq(c02_row_text(d2_upd, "head_title"), "Live v2.1")
    assert_eq(c02_row_int(d2_upd, "head_size"), 333L)
    let d1_still = c2
      .find_one(
        "TkDoc",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(d1.id().unwrap())),
      )
      .unwrap()
    assert_eq(c02_row_text(d1_still, "head_title"), "Frozen Archive")

    // Pointer switch on D1 converges D1 to V2's live projection matching fresh DB
    let _ = c2
      .test_writer(@test_support.TestCap::mint())
      .update_fact(
        "TkDoc",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(d1.id().unwrap())),
        Map([("head_version_id", @driver.SqlValue::Text(v2_rec.id().unwrap()))]),
      )
    let d1_switched = c2
      .find_one(
        "TkDoc",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(d1.id().unwrap())),
      )
      .unwrap()
    assert_eq(c02_row_text(d1_switched, "head_title"), "Live v2.1")
    assert_eq(c02_row_int(d1_switched, "head_size"), 333L)
  }

  // =========================================================================
  // 5B. Fact -> Keyed GroupBy (Count, Summation, Min, Max) with TakeoverPreserveExisting
  //     Verifies BOTH Changed & StateOnly companion approvals, clears stale _RealDictionary_
  //     cache keys (__axiom_ext__ / __axiom_sum__), and verifies incremental convergence!
  // =========================================================================
  {
    reset_driver_tables(driver)
    reset_driver_tables(fresh_driver)
    let s1 = c02_build_keyed_groupby_v1_schema()
    let s2 = c02_build_keyed_groupby_v2_schema(with_check=true)
    let c1 = make_controller_with_builtins(driver, s1)
    let _ = engine.setup(c1, options=SetupMigrationOptions::install())
    let a1 = c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkAccount",
        Map([
          ("code", @driver.SqlValue::Text("A1")),
          ("item_cnt", @driver.SqlValue::Int(2L)),
          ("total_amt", @driver.SqlValue::Decimal(c02_dec("150.0000"))),
          ("min_pts", @driver.SqlValue::Int(50L)),
          ("max_pts", @driver.SqlValue::Int(100L)),
        ]),
      )
    let a2 = c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkAccount",
        Map([
          ("code", @driver.SqlValue::Text("A2")),
          // Historical folded baseline from purged legacy rows
          ("item_cnt", @driver.SqlValue::Int(10L)),
          ("total_amt", @driver.SqlValue::Decimal(c02_dec("1000.0000"))),
          ("min_pts", @driver.SqlValue::Int(20L)),
          ("max_pts", @driver.SqlValue::Int(200L)),
        ]),
      )
    let _ = c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkEntry",
        Map([
          ("account_code", @driver.SqlValue::Text("A1")),
          ("amount", @driver.SqlValue::Decimal(c02_dec("50.0000"))),
          ("pts", @driver.SqlValue::Int(50L)),
        ]),
      )
    let _ = c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkEntry",
        Map([
          ("account_code", @driver.SqlValue::Text("A1")),
          ("amount", @driver.SqlValue::Decimal(c02_dec("100.0000"))),
          ("pts", @driver.SqlValue::Int(100L)),
        ]),
      )
    let a1_id = a1.id().unwrap()
    let a2_id = a2.id().unwrap()
    // Seed stale internal cache keys that MUST be cleared by TakeoverPreserveExisting
    let stale_ext_key = @storage.internal_state_key(
      "TkAccount.max_pts",
      Extremum(host_id=Some(a1_id)),
    )
    let stale_sum_key = @storage.internal_state_key(
      "TkAccount.total_amt",
      Sum(host_id=Some(a1_id)),
    )
    c1
    .storage(@kernel.Cap::mint())
    .set_global_value(
      @kernel.Cap::mint(),
      driver,
      stale_ext_key,
      @driver.SqlValue::Text(
        "{\"s\":\"winner\",\"id\":\"bogus\",\"o\":{\"t\":\"i\",\"v\":\"99999\"},\"t\":null,\"v\":{\"t\":\"i\",\"v\":\"99999\"}}",
      ),
    )
    c1
    .storage(@kernel.Cap::mint())
    .set_global_value(
      @kernel.Cap::mint(),
      driver,
      stale_sum_key,
      @driver.SqlValue::Text("99999"),
    )

    let c2 = make_controller_with_builtins(driver, s2)
    let diff = engine.generate_migration_diff(c2)
    let comp_decs : Map[String, ComputationDecisionKind] = Map([
      ("property:TkAccount.item_cnt", ComputationDecisionKind::Changed),
      ("property:TkAccount.total_amt", ComputationDecisionKind::StateOnly),
      ("property:TkAccount.min_pts", ComputationDecisionKind::Changed),
      ("property:TkAccount.max_pts", ComputationDecisionKind::StateOnly),
    ])
    let approved = approve_migration_diff(
      diff,
      c02_takeover_decisions(
        diff,
        default_strategy=TakeoverStrategy::TakeoverPreserveExisting.as_str(),
        comp_decision_by_ctx=comp_decs,
      ),
    )
    let _ = engine.migrate(
      c2,
      options=MigrationOptions::new(approved_diff=Some(approved)),
    )
    // Verify stale internal caches were cleared!
    assert_eq(c2.get_global_value(stale_ext_key), None)
    assert_eq(c2.get_global_value(stale_sum_key), None)

    // Verify historical folded values preserved untouched immediately after takeover
    let a2_preserved = c2
      .find_one(
        "TkAccount",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(a2_id)),
      )
      .unwrap()
    assert_eq(c02_row_int(a2_preserved, "item_cnt"), 10L)
    assert_eq(c02_row_dec_str(a2_preserved, "total_amt"), "1000.0000")

    // First post-takeover incremental writes on A1 (insert + delete) & A2 (insert)
    let e_big = c2
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkEntry",
        Map([
          ("account_code", @driver.SqlValue::Text("A1")),
          ("amount", @driver.SqlValue::Decimal(c02_dec("25.5000"))),
          ("pts", @driver.SqlValue::Int(250L)),
        ]),
      )
    let a1_after_add = c2
      .find_one(
        "TkAccount",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(a1_id)),
      )
      .unwrap()
    assert_eq(c02_row_int(a1_after_add, "item_cnt"), 3L)
    assert_eq(c02_row_dec_str(a1_after_add, "total_amt"), "175.5000")
    assert_eq(c02_row_int(a1_after_add, "min_pts"), 50L)
    assert_eq(c02_row_int(a1_after_add, "max_pts"), 250L)

    // Delete e_big -> Extremum falls back accurately to 100 (proving stale 99999 was cleared!)
    let _ = c2
      .test_writer(@test_support.TestCap::mint())
      .delete_fact(
        "TkEntry",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(e_big.id().unwrap())),
      )
    let a1_after_del = c2
      .find_one(
        "TkAccount",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(a1_id)),
      )
      .unwrap()
    assert_eq(c02_row_int(a1_after_del, "item_cnt"), 2L)
    assert_eq(c02_row_dec_str(a1_after_del, "total_amt"), "150.0000")
    assert_eq(c02_row_int(a1_after_del, "min_pts"), 50L)
    assert_eq(c02_row_int(a1_after_del, "max_pts"), 100L)

    // Incremental add on A2 advances historical folded baseline (10 -> 11, 1000 -> 1035)
    let _ = c2
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkEntry",
        Map([
          ("account_code", @driver.SqlValue::Text("A2")),
          ("amount", @driver.SqlValue::Decimal(c02_dec("35.0000"))),
          ("pts", @driver.SqlValue::Int(75L)),
        ]),
      )
    let a2_after_add = c2
      .find_one(
        "TkAccount",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(a2_id)),
      )
      .unwrap()
    assert_eq(c02_row_int(a2_after_add, "item_cnt"), 11L)
    assert_eq(c02_row_dec_str(a2_after_add, "total_amt"), "1035.0000")
  }

  // =========================================================================
  // 5C. Fact -> RecordStateMachine (Properties + version + fence) AND
  //     Fact -> StateMachine (Property) with TakeoverPreserveExisting (ZERO EventRebuildHandler!)
  // =========================================================================
  reset_driver_tables(driver)
  reset_driver_tables(fresh_driver)
  let s1 = c02_build_rsm_and_sm_v1_schema()
  let s2 = c02_build_rsm_and_sm_v2_schema(include_ticket_sm=true)
  let c1 = make_controller_with_builtins(driver, s1)
  let _ = engine.setup(c1, options=SetupMigrationOptions::install())
  let j1 = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "TkJob",
      Map([
        ("code", @driver.SqlValue::Text("J1")),
        ("status", @driver.SqlValue::Text("running")),
        ("version", @driver.SqlValue::Int(2L)),
        ("note", @driver.SqlValue::Text("mid-flight")),
        ("attempt_fence", @driver.SqlValue::Int(5L)),
      ]),
    )
  let t1 = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "TkTicket",
      Map([
        ("code", @driver.SqlValue::Text("T1")),
        ("stage", @driver.SqlValue::Text("in_progress")),
      ]),
    )
  let j1_id = j1.id().unwrap()
  let t1_id = t1.id().unwrap()

  let c2 = make_controller_with_builtins(driver, s2)
  let diff = engine.generate_migration_diff(c2)
  assert_eq(diff.summary.computation_takeovers.length(), 2)
  c02_check_fence_changes_owner(diff)
  // ZERO EventRebuildHandler supplied or approved!
  let approved = approve_migration_diff(
    diff,
    c02_takeover_decisions(
      diff,
      default_strategy=TakeoverStrategy::TakeoverPreserveExisting.as_str(),
    ),
  )
  let _ = engine.migrate(
    c2,
    options=MigrationOptions::new(
      approved_diff=Some(approved),
      handlers=MigrationHandlers::empty(),
    ),
  )
  // Verify preserved Job and synced __axiom_sm__ for Ticket
  let j1_pres = c2
    .find_one(
      "TkJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(j1_id)),
    )
    .unwrap()
  assert_eq(c02_row_text(j1_pres, "status"), "running")
  assert_eq(c02_row_int(j1_pres, "version"), 2L)
  assert_eq(c02_row_text(j1_pres, "note"), "mid-flight")
  assert_eq(c02_row_int(j1_pres, "attempt_fence"), 5L)
  assert_eq(
    c2.get_global_value("tk_running_job_cnt"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    c2.get_global_value(
      @storage.internal_state_key(
        "TkTicket.stage",
        StateMachine(host_id=Some(t1_id)),
      ),
    ),
    Some(@driver.SqlValue::Text("in_progress")),
  )

  // Post-takeover live transitions on BOTH RecordStateMachine and StateMachine!
  let _ = c2
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "TkJobEvent",
      Map([
        ("job_id", @driver.SqlValue::Text(j1_id)),
        ("action", @driver.SqlValue::Text("finish")),
        ("next_note", @driver.SqlValue::Text("completed")),
        ("expected_version", @driver.SqlValue::Int(2L)),
        ("expected_fence", @driver.SqlValue::Int(5L)),
      ]),
    )
  let _ = c2
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "TkTicketEvent",
      Map([
        ("ticket_id", @driver.SqlValue::Text(t1_id)),
        ("action", @driver.SqlValue::Text("close")),
      ]),
    )
  let j1_done = c2
    .find_one(
      "TkJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(j1_id)),
    )
    .unwrap()
  assert_eq(c02_row_text(j1_done, "status"), "done")
  assert_eq(c02_row_int(j1_done, "version"), 3L)
  assert_eq(c02_row_text(j1_done, "note"), "completed")
  assert_eq(
    c2.get_global_value("tk_running_job_cnt"),
    Some(@driver.SqlValue::Int(0L)),
  )
  let t1_closed = c2
    .find_one(
      "TkTicket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
    )
    .unwrap()
  assert_eq(c02_row_text(t1_closed, "stage"), "closed")
  assert_eq(
    c2.get_global_value(
      @storage.internal_state_key(
        "TkTicket.stage",
        StateMachine(host_id=Some(t1_id)),
      ),
    ),
    Some(@driver.SqlValue::Text("closed")),
  )
}

///|
async fn run_c02_06_takeover_negative_guards_on_driver(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let engine = MigrationEngine::new()

  // =========================================================================
  // 6A. Invalid strategy string, missing takeover approval (Property & Properties),
  //     TakeoverPreserveExisting on Entity, and TakeoverWithBackfill + StateOnly
  // =========================================================================
  {
    reset_driver_tables(driver)
    let s1 = c02_build_lookup_v1_schema()
    let s2 = c02_build_lookup_v2_schema()
    let c1 = make_controller_with_builtins(driver, s1)
    let _ = engine.setup(c1, options=SetupMigrationOptions::install())
    let v1_hash = load_migration_manifest(driver).unwrap().model_hash
    let _ = c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkDoc",
        Map([
          ("code", @driver.SqlValue::Text("D1")),
          ("head_title", @driver.SqlValue::Text("T1")),
          ("head_size", @driver.SqlValue::Int(10L)),
        ]),
      )
    let c2 = make_controller_with_builtins(driver, s2)
    let diff = engine.generate_migration_diff(c2)

    // (1) Unknown old_data_strategy -> InvalidApprovedDiff
    let bad_strat = approve_migration_diff(
      diff,
      c02_takeover_decisions(diff, default_strategy="unknown-bogus-strategy"),
    )
    let mut got_bad_strat = false
    try {
      let _ = engine.validate_approved_diff(c2, Some(bad_strat))
    } catch {
      MigrationError::InvalidApprovedDiff(message~) if message.contains(
          "old_data_strategy",
        ) => got_bad_strat = true
      other =>
        fail(
          "expected InvalidApprovedDiff for invalid strategy, got: " +
          other.message(),
        )
    }
    assert_true(got_bad_strat)

    // (2) Missing ComputationTakeover approval on Properties target -> InvalidApprovedDiff
    let without_takeover : Array[MigrationDecision] = []
    for d in c02_takeover_decisions(diff) {
      match d {
        MigrationDecision::ComputationTakeover(..) => ()
        other => without_takeover.push(other)
      }
    }
    let mut got_missing_tk = false
    try {
      let _ = engine.validate_approved_diff(
        c2,
        Some(approve_migration_diff(diff, without_takeover)),
      )
    } catch {
      MigrationError::InvalidApprovedDiff(..) => got_missing_tk = true
      other =>
        fail(
          "expected InvalidApprovedDiff for missing Properties takeover, got: " +
          other.message(),
        )
    }
    assert_true(got_missing_tk)

    // (3) TakeoverWithBackfill paired with StateOnly -> InvalidApprovedDiff
    let backfill_state_only = approve_migration_diff(
      diff,
      c02_takeover_decisions(
        diff,
        default_strategy=TakeoverStrategy::TakeoverWithBackfill.as_str(),
        comp_decision_by_ctx=Map([
          (
            "properties:TkDoc:head_size,head_title",
            ComputationDecisionKind::StateOnly,
          ),
        ]),
      ),
    )
    let mut got_state_only_err = false
    try {
      let _ = engine.validate_approved_diff(c2, Some(backfill_state_only))
    } catch {
      MigrationError::InvalidApprovedDiff(..) => got_state_only_err = true
      other =>
        fail(
          "expected InvalidApprovedDiff for backfill+StateOnly, got: " +
          other.message(),
        )
    }
    assert_true(got_state_only_err)

    // (3b) Properties takeover live count drift after diff generation -> rejected!
    let valid_before_drift = approve_migration_diff(
      diff,
      c02_takeover_decisions(
        diff,
        default_strategy=TakeoverStrategy::TakeoverPreserveExisting.as_str(),
      ),
    )
    let _ = c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkDoc",
        Map([
          ("code", @driver.SqlValue::Text("D_DRIFT")),
          ("head_title", @driver.SqlValue::Text("Drifted")),
          ("head_size", @driver.SqlValue::Int(20L)),
        ]),
      )
    let mut got_drift_err = false
    try {
      let _ = engine.migrate(
        c2,
        options=MigrationOptions::new(approved_diff=Some(valid_before_drift)),
      )
    } catch {
      MigrationError::InvalidApprovedDiff(message~) if message.contains("count") =>
        got_drift_err = true
      other =>
        fail(
          "expected InvalidApprovedDiff for Properties count drift, got: " +
          other.message(),
        )
    }
    assert_true(got_drift_err)
    assert_eq(load_migration_manifest(driver).unwrap().model_hash, v1_hash)
  }

  // (4) TakeoverPreserveExisting on Entity target -> InvalidApprovedDiff
  {
    reset_driver_tables(driver)
    let s1 = @core.Schema::new(entities=[
      @core.Entity::new("TkSrc", properties=[
        @core.Property::string("label", nullable=false),
      ]),
      @core.Entity::new("TkDest", properties=[
        @core.Property::string("label", nullable=false),
      ]),
    ])
    let s2 = @core.Schema::new(entities=[
      @core.Entity::new("TkSrc", properties=[
        @core.Property::string("label", nullable=false),
      ]),
      @core.Entity::new(
        "TkDest",
        properties=[@core.Property::string("label", nullable=false)],
        computation=Some(
          @core.ComputationSpec::Transform({
            track: @core.TransformTrack::DataTrack(record_name="TkSrc", attribute_query=[]),
            callback_name: "tk_id_copy",
            async_config: None,
          }),
        ),
      ),
    ])
    let cbs = @computations.ComputationCallbacks::new()
    cbs.register_transform_data("tk_id_copy", fn(_ctx, rec) {
      [
        @computations.TransformRowOutput::entity(
          Map([
            ("label", rec.get("label").unwrap_or(@driver.SqlValue::Text(""))),
          ]),
        ),
      ]
    })
    let c1 = make_controller_with_builtins(driver, s1)
    let _ = engine.setup(c1, options=SetupMigrationOptions::install())
    let _ = c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact("TkDest", Map([("label", @driver.SqlValue::Text("L1"))]))
    let c2 = @computations.new_controller(s2, driver, callbacks=Some(cbs))
    let diff = engine.generate_migration_diff(c2)
    let bad_entity_preserve = approve_migration_diff(
      diff,
      c02_takeover_decisions(
        diff,
        default_strategy=TakeoverStrategy::TakeoverPreserveExisting.as_str(),
      ),
    )
    let mut got_ent_err = false
    try {
      let _ = engine.validate_approved_diff(c2, Some(bad_entity_preserve))
    } catch {
      MigrationError::InvalidApprovedDiff(message~) if message.contains(
          "would not know those there are for its own",
        ) => got_ent_err = true
      other =>
        fail(
          "expected InvalidApprovedDiff for Entity preserve-existing, got: " +
          other.message(),
        )
    }
    assert_true(got_ent_err)
  }

  // =========================================================================
  // 6B. TakeoverPreserveExisting with NULL in non-null (nullable=false) column
  //     (and NonNullConstraint on PG) -> rejected & full rollback
  // =========================================================================
  {
    reset_driver_tables(driver)
    let s1 = @core.Schema::compile([
      @core.SchemaModule::new("nn_v1", entities=[
        @core.Entity::new("TkNnHost", properties=[
          @core.Property::string("code", nullable=false),
          @core.Property::int("cnt", nullable=true),
        ]),
        @core.Entity::new("TkNnItem", properties=[
          @core.Property::string("host_code", nullable=false),
        ]),
      ]),
    ])
    let nn_constraints : Array[@core.UniqueConstraint] = []
    let nn_non_nulls : Array[@core.NonNullConstraint] = if driver.dialect() ==
      @driver.Dialect::Postgres {
      [@core.NonNullConstraint::new("cnt_must_be_non_null", "cnt")]
    } else {
      []
    }
    let s2 = @core.Schema::compile([
      @core.SchemaModule::new(
        "nn_v2",
        entities=[
          @core.Entity::new(
            "TkNnHost",
            properties=[
              @core.Property::string("code", nullable=false),
              @core.Property::int("cnt", nullable=false),
            ],
            constraints=nn_constraints,
            non_null_constraints=nn_non_nulls,
          ),
          @core.Entity::new("TkNnItem", properties=[
            @core.Property::string("host_code", nullable=false),
          ]),
        ],
        computation_bindings=[
          @core.ComputationBinding::new(
            id=Some("TkNnHost.cnt"),
            target=@core.BindingTarget::Property(
              record="TkNnHost",
              property="cnt",
            ),
            spec=@core.ComputationSpec::Count(
              @core.CountSpec::new(record_name="TkNnItem"),
            ),
            join_key=Some(
              @core.JoinKeySpec::equi_join([
                @core.KeyEquiJoinPair::new(
                  host_property="code",
                  source_property="host_code",
                ),
              ]),
            ),
          ),
        ],
      ),
    ])
    let c1 = make_controller_with_builtins(driver, s1)
    let _ = engine.setup(c1, options=SetupMigrationOptions::install())
    let v1_hash = load_migration_manifest(driver).unwrap().model_hash
    let _ = c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkNnHost",
        Map([
          ("code", @driver.SqlValue::Text("H1")),
          ("cnt", @driver.SqlValue::Int(5L)),
        ]),
      )
    // H2 has cnt = NULL -> MUST be rejected by TakeoverPreserveExisting!
    let _ = c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact("TkNnHost", Map([("code", @driver.SqlValue::Text("H2"))]))
    let c2 = make_controller_with_builtins(driver, s2)
    let diff = engine.generate_migration_diff(c2)
    let approved = approve_migration_diff(
      diff,
      c02_takeover_decisions(
        diff,
        default_strategy=TakeoverStrategy::TakeoverPreserveExisting.as_str(),
      ),
    )
    let mut got_nn_err = false
    try {
      let _ = engine.migrate(
        c2,
        options=MigrationOptions::new(approved_diff=Some(approved)),
      )
    } catch {
      MigrationError::InvalidApprovedDiff(message~) if message.contains("NULL") =>
        got_nn_err = true
      other =>
        fail(
          "expected InvalidApprovedDiff for NULL in non-null column, got: " +
          other.message(),
        )
    }
    assert_true(got_nn_err)
    // Full rollback verified: manifest still v1, data untouched
    assert_eq(load_migration_manifest(driver).unwrap().model_hash, v1_hash)
    let rows = c1.find_records(
      "TkNnHost",
      modifier=Some(
        @storage.Modifier::new(order_by=[@storage.OrderBy::asc("code")]),
      ),
    )
    assert_eq(rows.length(), 2)
    assert_eq(rows[1].get("cnt"), Some(@driver.SqlValue::Null))
  }

  // =========================================================================
  // 6C. TakeoverPreserveExisting with illegal StateMachine / RecordStateMachine state,
  //     invalid version_property (NULL & negative), invalid fence_property (NULL & negative)
  // =========================================================================
  // The last is what the refusal names; `None` for a state outside the graph.
  let bad_rsm_cases : Array[(String, Map[String, @driver.SqlValue], String?)] = [
    (
      "illegal_rsm_state",
      Map([
        ("code", @driver.SqlValue::Text("J_BAD")),
        ("status", @driver.SqlValue::Text("legacy_unknown")),
        ("version", @driver.SqlValue::Int(1L)),
        ("note", @driver.SqlValue::Text("x")),
        ("attempt_fence", @driver.SqlValue::Int(1L)),
      ]),
      None,
    ),
    (
      "null_rsm_state",
      Map([
        ("code", @driver.SqlValue::Text("J_NULL_ST")),
        ("version", @driver.SqlValue::Int(1L)),
        ("note", @driver.SqlValue::Text("x")),
        ("attempt_fence", @driver.SqlValue::Int(1L)),
      ]),
      None,
    ),
    (
      "null_version",
      Map([
        ("code", @driver.SqlValue::Text("J_NULL_VER")),
        ("status", @driver.SqlValue::Text("running")),
        ("note", @driver.SqlValue::Text("x")),
        ("attempt_fence", @driver.SqlValue::Int(1L)),
      ]),
      Some("version_property 'version'"),
    ),
    (
      "negative_version",
      Map([
        ("code", @driver.SqlValue::Text("J_NEG_VER")),
        ("status", @driver.SqlValue::Text("running")),
        ("version", @driver.SqlValue::Int(-1L)),
        ("note", @driver.SqlValue::Text("x")),
        ("attempt_fence", @driver.SqlValue::Int(1L)),
      ]),
      Some("version_property 'version'"),
    ),
    (
      "null_fence",
      Map([
        ("code", @driver.SqlValue::Text("J_NULL_FENCE")),
        ("status", @driver.SqlValue::Text("running")),
        ("version", @driver.SqlValue::Int(1L)),
        ("note", @driver.SqlValue::Text("x")),
      ]),
      Some("fence_property 'attempt_fence'"),
    ),
    (
      "negative_fence",
      Map([
        ("code", @driver.SqlValue::Text("J_NEG_FENCE")),
        ("status", @driver.SqlValue::Text("running")),
        ("version", @driver.SqlValue::Int(1L)),
        ("note", @driver.SqlValue::Text("x")),
        ("attempt_fence", @driver.SqlValue::Int(-2L)),
      ]),
      Some("fence_property 'attempt_fence'"),
    ),
  ]
  for tc in bad_rsm_cases {
    let (label, row_fields, refused_property) = tc
    reset_driver_tables(driver)
    let s1 = c02_build_rsm_and_sm_v1_schema()
    let s2 = c02_build_rsm_and_sm_v2_schema(include_ticket_sm=false)
    let c1 = make_controller_with_builtins(driver, s1)
    let _ = engine.setup(c1, options=SetupMigrationOptions::install())
    let v1_hash = load_migration_manifest(driver).unwrap().model_hash
    let _ = c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact("TkJob", row_fields)
    let c2 = make_controller_with_builtins(driver, s2)
    let diff = engine.generate_migration_diff(c2)
    let approved = approve_migration_diff(
      diff,
      c02_takeover_decisions(
        diff,
        default_strategy=TakeoverStrategy::TakeoverPreserveExisting.as_str(),
      ),
    )
    let mut matched_err = false
    try {
      let _ = engine.migrate(
        c2,
        options=MigrationOptions::new(approved_diff=Some(approved)),
      )
    } catch {
      MigrationError::InvalidPersistedState(..) if refused_property is None =>
        matched_err = true
      MigrationError::InvalidApprovedDiff(message~) if refused_property
        is Some(named) &&
        message.contains(named) => matched_err = true
      other =>
        fail("unexpected error for case '" + label + "': " + other.message())
    }
    assert_true(matched_err)
    assert_eq(load_migration_manifest(driver).unwrap().model_hash, v1_hash)
  }

  // Illegal StateMachine state value -> InvalidPersistedState & full rollback
  {
    reset_driver_tables(driver)
    let s1 = c02_build_rsm_and_sm_v1_schema()
    let s2 = c02_build_rsm_and_sm_v2_schema(include_ticket_sm=true)
    let c1 = make_controller_with_builtins(driver, s1)
    let _ = engine.setup(c1, options=SetupMigrationOptions::install())
    let v1_hash = load_migration_manifest(driver).unwrap().model_hash
    let _ = c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkJob",
        Map([
          ("code", @driver.SqlValue::Text("J_OK")),
          ("status", @driver.SqlValue::Text("running")),
          ("version", @driver.SqlValue::Int(1L)),
          ("note", @driver.SqlValue::Text("ok")),
          ("attempt_fence", @driver.SqlValue::Int(1L)),
        ]),
      )
    let _ = c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkTicket",
        Map([
          ("code", @driver.SqlValue::Text("T_BAD")),
          ("stage", @driver.SqlValue::Text("archived_removed")),
        ]),
      )
    let c2 = make_controller_with_builtins(driver, s2)
    let diff = engine.generate_migration_diff(c2)
    let approved = approve_migration_diff(
      diff,
      c02_takeover_decisions(
        diff,
        default_strategy=TakeoverStrategy::TakeoverPreserveExisting.as_str(),
      ),
    )
    let mut got_sm_err = false
    try {
      let _ = engine.migrate(
        c2,
        options=MigrationOptions::new(approved_diff=Some(approved)),
      )
    } catch {
      MigrationError::InvalidPersistedState(
        persisted_state="archived_removed",
        ..
      ) => got_sm_err = true
      other =>
        fail(
          "expected InvalidPersistedState for StateMachine takeover, got: " +
          other.message(),
        )
    }
    assert_true(got_sm_err)
    assert_eq(load_migration_manifest(driver).unwrap().model_hash, v1_hash)
  }

  // =========================================================================
  // 6D. TakeoverPreserveExisting with CheckConstraint violation
  //     (validated via @storage.compile_check_constraint_ddl + WHERE NOT (<expr>))
  //     -> rejected with InvalidApprovedDiff & full rollback on BOTH SQLite and PG!
  // =========================================================================
  {
    reset_driver_tables(driver)
    let s1 = c02_build_lookup_v1_schema()
    let s2 = c02_build_lookup_v2_schema(with_check=true)
    let c1 = make_controller_with_builtins(driver, s1)
    let _ = engine.setup(c1, options=SetupMigrationOptions::install())
    let v1_hash = load_migration_manifest(driver).unwrap().model_hash
    let _ = c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkDoc",
        Map([
          ("code", @driver.SqlValue::Text("D_NEG")),
          ("head_title", @driver.SqlValue::Text("Negative Size")),
          ("head_size", @driver.SqlValue::Int(-15L)),
        ]),
      )
    let c2 = make_controller_with_builtins(driver, s2)
    let diff = engine.generate_migration_diff(c2)
    let approved = approve_migration_diff(
      diff,
      c02_takeover_decisions(
        diff,
        default_strategy=TakeoverStrategy::TakeoverPreserveExisting.as_str(),
      ),
    )
    let mut got_chk_err = false
    try {
      let _ = engine.migrate(
        c2,
        options=MigrationOptions::new(approved_diff=Some(approved)),
      )
    } catch {
      MigrationError::InvalidApprovedDiff(message~) if message.contains(
          "head_size_non_neg",
        ) => got_chk_err = true
      other =>
        fail(
          "expected InvalidApprovedDiff citing CheckConstraint 'head_size_non_neg', got: " +
          other.message(),
        )
    }
    assert_true(got_chk_err)
    // Full rollback verified: manifest still v1 & row untouched
    assert_eq(load_migration_manifest(driver).unwrap().model_hash, v1_hash)
    let docs = c1.find_records("TkDoc")
    assert_eq(docs.length(), 1)
    assert_eq(c02_row_int(docs[0], "head_size"), -15L)
  }

  // =========================================================================
  // 6E. TakeoverPreserveExisting with Decimal(18,4) CheckConstraint violation
  //     (proves @storage.compile_check_constraint_ddl scaling works on SQLite + PG!)
  // =========================================================================
  reset_driver_tables(driver)
  let s1 = @core.Schema::compile([
    @core.SchemaModule::new("dec_chk_v1", entities=[
      @core.Entity::new("TkWallet", properties=[
        @core.Property::string("code", nullable=false),
        @core.Property::decimal(
          "balance",
          precision=18,
          scale=4,
          nullable=false,
        ),
      ]),
      @core.Entity::new("TkDeposit", properties=[
        @core.Property::string("wallet_code", nullable=false),
        @core.Property::decimal("amount", precision=18, scale=4, nullable=false),
      ]),
    ]),
  ])
  let s2 = @core.Schema::compile([
    @core.SchemaModule::new(
      "dec_chk_v2",
      entities=[
        @core.Entity::new(
          "TkWallet",
          properties=[
            @core.Property::string("code", nullable=false),
            @core.Property::decimal(
              "balance",
              precision=18,
              scale=4,
              nullable=false,
            ),
          ],
          check_constraints=[
            @core.CheckConstraint::new(
              "balance_min_floor",
              @core.ScalarExpr::Compare(
                op=@core.ScalarCompareOp::Gte,
                lhs=@core.ScalarExpr::col("balance"),
                rhs=@core.ScalarExpr::decimal(c02_dec("10.50")),
              ),
            ),
          ],
        ),
        @core.Entity::new("TkDeposit", properties=[
          @core.Property::string("wallet_code", nullable=false),
          @core.Property::decimal(
            "amount",
            precision=18,
            scale=4,
            nullable=false,
          ),
        ]),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("TkWallet.balance"),
          target=@core.BindingTarget::Property(
            record="TkWallet",
            property="balance",
          ),
          spec=@core.ComputationSpec::Summation(
            @core.SummationSpec::new(
              record_name="TkDeposit",
              value_field="amount",
            ),
          ),
          join_key=Some(
            @core.JoinKeySpec::equi_join([
              @core.KeyEquiJoinPair::new(
                host_property="code",
                source_property="wallet_code",
              ),
            ]),
          ),
        ),
      ],
    ),
  ])
  let c1 = make_controller_with_builtins(driver, s1)
  let _ = engine.setup(c1, options=SetupMigrationOptions::install())
  let v1_hash = load_migration_manifest(driver).unwrap().model_hash
  // 10.4999 < 10.50 -> violates Decimal CheckConstraint!
  let _ = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "TkWallet",
      Map([
        ("code", @driver.SqlValue::Text("W_LOW")),
        ("balance", @driver.SqlValue::Decimal(c02_dec("10.4999"))),
      ]),
    )
  let c2 = make_controller_with_builtins(driver, s2)
  let diff = engine.generate_migration_diff(c2)
  let approved = approve_migration_diff(
    diff,
    c02_takeover_decisions(
      diff,
      default_strategy=TakeoverStrategy::TakeoverPreserveExisting.as_str(),
    ),
  )
  let mut got_dec_chk_err = false
  try {
    let _ = engine.migrate(
      c2,
      options=MigrationOptions::new(approved_diff=Some(approved)),
    )
  } catch {
    MigrationError::InvalidApprovedDiff(message~) if message.contains(
        "balance_min_floor",
      ) => got_dec_chk_err = true
    other =>
      fail(
        "expected InvalidApprovedDiff citing Decimal CheckConstraint 'balance_min_floor', got: " +
        other.message(),
      )
  }
  assert_true(got_dec_chk_err)
  assert_eq(load_migration_manifest(driver).unwrap().model_hash, v1_hash)
}

///|
async fn run_def02_single_property_rsm_on_driver(
  driver : &@driver.DatabaseDriver,
  fresh_driver : &@driver.DatabaseDriver,
) -> Unit {
  let engine = MigrationEngine::new()
  let make_v1 = fn() -> @core.Schema raise @core.SchemaError {
    @core.Schema::compile([
      @core.SchemaModule::new("rsm_prop_v1", entities=[
        @core.Entity::new("TkPropCase", properties=[
          @core.Property::string("code", nullable=false),
          @core.Property::string("status", nullable=true),
        ]),
        @core.Entity::new("TkPropCaseEvent", properties=[
          @core.Property::string("case_id", nullable=false),
          @core.Property::string("action", nullable=false),
        ]),
      ]),
    ])
  }
  let make_v2 = fn(version : String) -> @core.Schema raise @core.SchemaError {
    @core.Schema::compile([
      @core.SchemaModule::new(
        "rsm_prop_v2",
        entities=[
          @core.Entity::new("TkPropCase", properties=[
            @core.Property::string("code", nullable=false),
            @core.Property::string("status", nullable=true),
          ]),
          @core.Entity::new("TkPropCaseEvent", properties=[
            @core.Property::string("case_id", nullable=false),
            @core.Property::string("action", nullable=false),
          ]),
          @core.Entity::filtered(
            "TkReviewCase",
            base_entity="TkPropCase",
            match_exp=@core.BoolExp::atom(
              "status",
              @core.MatchOp::eq(Json::string("in_review")),
            ),
          ),
        ],
        dictionaries=[
          @core.RealDictionary::new(
            "tk_review_case_cnt",
            @core.ScalarType::Int,
            computation=Some(
              @core.ComputationSpec::Count(
                @core.CountSpec::new(record_name="TkReviewCase"),
              ),
            ),
          ),
        ],
        computation_bindings=[
          @core.ComputationBinding::new(
            id=Some("TkPropCase.status"),
            target=@core.BindingTarget::Property(
              record="TkPropCase",
              property="status",
            ),
            spec=@core.ComputationSpec::RecordStateMachine(
              @core.RecordStateMachineSpec::new(
                state_property="status",
                states=[
                  @core.StateNodeSpec::new("open"),
                  @core.StateNodeSpec::new("in_review"),
                  @core.StateNodeSpec::new("closed"),
                ],
                initial_state="open",
                transfers=[
                  @core.RecordStateTransferSpec::new(
                    current="open",
                    next="in_review",
                    trigger_record="TkPropCaseEvent",
                    trigger_mutation=@core.MutationEventKind::Create,
                    trigger_match=Some(
                      @core.BoolExp::atom(
                        "action",
                        @core.MatchOp::eq(Json::string("review")),
                      ),
                    ),
                    target_id_path="record.case_id",
                  ),
                  @core.RecordStateTransferSpec::new(
                    current="in_review",
                    next="closed",
                    trigger_record="TkPropCaseEvent",
                    trigger_mutation=@core.MutationEventKind::Create,
                    trigger_match=Some(
                      @core.BoolExp::atom(
                        "action",
                        @core.MatchOp::eq(Json::string("close")),
                      ),
                    ),
                    target_id_path="record.case_id",
                  ),
                ],
                version=Some(version),
              ),
            ),
          ),
        ],
      ),
    ])
  }
  let ctx_key = "TkPropCase.status"

  // (1) TakeoverWithBackfill: handler returning illegal state MUST fail with InvalidPersistedState & roll back!
  {
    reset_driver_tables(driver)
    let s1 = make_v1()
    let s2 = make_v2("v1")
    let c1 = make_controller_with_builtins(driver, s1)
    let _ = engine.setup(c1, options=SetupMigrationOptions::install())
    let v1_hash = load_migration_manifest(driver).unwrap().model_hash
    let r1 = c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkPropCase",
        Map([
          ("code", @driver.SqlValue::Text("C1")),
          ("status", @driver.SqlValue::Text("legacy_old")),
        ]),
      )
    let c2 = make_controller_with_builtins(driver, s2)
    let diff = engine.generate_migration_diff(c2)
    assert_eq(diff.summary.computation_takeovers.length(), 1)
    assert_eq(
      diff.summary.computation_takeovers[0].target_type,
      TakeoverTargetType::Property,
    )
    let approved = approve_migration_diff(
      diff,
      c02_takeover_decisions(
        diff,
        default_strategy=TakeoverStrategy::TakeoverWithBackfill.as_str(),
        event_handler_ctxs=Map([(ctx_key, true)]),
      ),
    )
    let bad_handlers : Map[String, EventRebuildHandlerFn] = Map([
      (
        ctx_key,
        async fn(hctx) raise MigrationError {
          let _ = hctx.controller.get_global_value("tk_review_case_cnt") catch {
            err => raise MigrationError::Runtime(err)
          }
          Some(@driver.SqlValue::Text("illegal_bogus_state"))
        },
      ),
    ])
    let mut got_invalid_state = false
    try {
      let _ = engine.migrate(
        c2,
        options=MigrationOptions::new(
          approved_diff=Some(approved),
          handlers=MigrationHandlers::new(event_rebuild=bad_handlers),
        ),
      )
    } catch {
      MigrationError::InvalidPersistedState(
        persisted_state="illegal_bogus_state",
        ..
      ) => got_invalid_state = true
      other =>
        fail(
          "expected InvalidPersistedState for illegal single-property RSM state, got: " +
          other.message(),
        )
    }
    assert_true(got_invalid_state)
    // Verify full atomic rollback: manifest still v1 & legacy row untouched
    assert_eq(load_migration_manifest(driver).unwrap().model_hash, v1_hash)
    let reloaded = c1
      .find_one(
        "TkPropCase",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(r1.id().unwrap())),
      )
      .unwrap()
    assert_eq(
      reloaded.get("status"),
      Some(@driver.SqlValue::Text("legacy_old")),
    )
  }

  // (2) TakeoverWithBackfill: handler returning None MUST initialize to rsm.initial_state ("open"), NOT NULL!
  {
    reset_driver_tables(driver)
    let s1 = make_v1()
    let s2 = make_v2("v1")
    let c1 = make_controller_with_builtins(driver, s1)
    let _ = engine.setup(c1, options=SetupMigrationOptions::install())
    let r1 = c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkPropCase",
        Map([
          ("code", @driver.SqlValue::Text("C_NONE")),
          ("status", @driver.SqlValue::Text("legacy_junk")),
        ]),
      )
    let c2 = make_controller_with_builtins(driver, s2)
    let diff = engine.generate_migration_diff(c2)
    let approved = approve_migration_diff(
      diff,
      c02_takeover_decisions(
        diff,
        default_strategy=TakeoverStrategy::TakeoverWithBackfill.as_str(),
        event_handler_ctxs=Map([(ctx_key, true)]),
      ),
    )
    let none_handlers : Map[String, EventRebuildHandlerFn] = Map([
      (
        ctx_key,
        async fn(hctx) raise MigrationError {
          let _ = hctx.controller.get_global_value("tk_review_case_cnt") catch {
            err => raise MigrationError::Runtime(err)
          }
          None
        },
      ),
    ])
    let _ = engine.migrate(
      c2,
      options=MigrationOptions::new(
        approved_diff=Some(approved),
        handlers=MigrationHandlers::new(event_rebuild=none_handlers),
      ),
    )
    let after = c2
      .find_one(
        "TkPropCase",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(r1.id().unwrap())),
      )
      .unwrap()
    assert_eq(after.get("status"), Some(@driver.SqlValue::Text("open")))
    // Real transition from initialized "open" -> "in_review" works!
    let _ = c2
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkPropCaseEvent",
        Map([
          ("case_id", @driver.SqlValue::Text(r1.id().unwrap())),
          ("action", @driver.SqlValue::Text("review")),
        ]),
      )
    let after_ev = c2
      .find_one(
        "TkPropCase",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(r1.id().unwrap())),
      )
      .unwrap()
    assert_eq(after_ev.get("status"), Some(@driver.SqlValue::Text("in_review")))
    assert_eq(
      c2.get_global_value("tk_review_case_cnt"),
      Some(@driver.SqlValue::Int(1L)),
    )
  }

  // (3) TakeoverWithBackfill legal state + downstream propagation + post-takeover transition
  //     + (4) Non-takeover recomputation (v1 -> v2 version bump) reading host persisted_state!
  {
    reset_driver_tables(driver)
    reset_driver_tables(fresh_driver)
    let s1 = make_v1()
    let s2 = make_v2("v1")
    let s3 = make_v2("v2")
    let c1 = make_controller_with_builtins(driver, s1)
    let _ = engine.setup(c1, options=SetupMigrationOptions::install())
    let r1 = c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkPropCase",
        Map([
          ("code", @driver.SqlValue::Text("C_OK")),
          ("status", @driver.SqlValue::Text("legacy_x")),
        ]),
      )
    let r1_id = r1.id().unwrap()
    let c2 = make_controller_with_builtins(driver, s2)
    let diff2 = engine.generate_migration_diff(c2)
    let approved2 = approve_migration_diff(
      diff2,
      c02_takeover_decisions(
        diff2,
        default_strategy=TakeoverStrategy::TakeoverWithBackfill.as_str(),
        event_handler_ctxs=Map([(ctx_key, true)]),
      ),
    )
    let mut saw_takeover_clean_ctx = false
    let ok_handlers : Map[String, EventRebuildHandlerFn] = Map([
      (
        ctx_key,
        async fn(hctx) raise MigrationError {
          let _ = hctx.controller.get_global_value("tk_review_case_cnt") catch {
            err => raise MigrationError::Runtime(err)
          }
          // On takeover, persisted_state must be None and status stripped from record
          if hctx.persisted_state is None &&
            hctx.record.unwrap().get("status") is None {
            saw_takeover_clean_ctx = true
          }
          Some(@driver.SqlValue::Text("in_review"))
        },
      ),
    ])
    let _ = engine.migrate(
      c2,
      options=MigrationOptions::new(
        approved_diff=Some(approved2),
        handlers=MigrationHandlers::new(event_rebuild=ok_handlers),
      ),
    )
    assert_true(saw_takeover_clean_ctx)
    let after2 = c2
      .find_one(
        "TkPropCase",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(r1_id)),
      )
      .unwrap()
    assert_eq(after2.get("status"), Some(@driver.SqlValue::Text("in_review")))
    assert_eq(
      c2.get_global_value("tk_review_case_cnt"),
      Some(@driver.SqlValue::Int(1L)),
    )

    // Non-takeover recomputation (version v1 -> v2): handler MUST observe persisted_state == Some("in_review")
    // read from host record's `status` column (NOT None from `__axiom_sm__`)!
    let c3 = make_controller_with_builtins(driver, s3)
    let diff3 = engine.generate_migration_diff(c3)
    let approved3 = approve_migration_diff(
      diff3,
      c02_takeover_decisions(diff3, event_handler_ctxs=Map([(ctx_key, true)])),
    )
    let mut observed_pstate : String? = None
    let non_tk_handlers : Map[String, EventRebuildHandlerFn] = Map([
      (
        ctx_key,
        async fn(hctx) raise MigrationError {
          let _ = hctx.controller.get_global_value("tk_review_case_cnt") catch {
            err => raise MigrationError::Runtime(err)
          }
          observed_pstate = hctx.persisted_state
          match hctx.persisted_state {
            Some(st) => Some(@driver.SqlValue::Text(st))
            None => Some(@driver.SqlValue::Text("open"))
          }
        },
      ),
    ])
    let _ = engine.migrate(
      c3,
      options=MigrationOptions::new(
        approved_diff=Some(approved3),
        handlers=MigrationHandlers::new(event_rebuild=non_tk_handlers),
      ),
    )
    assert_eq(observed_pstate, Some("in_review"))

    // Post-migration real transition: in_review -> closed, compared against fresh DB
    let _ = c3
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkPropCaseEvent",
        Map([
          ("case_id", @driver.SqlValue::Text(r1_id)),
          ("action", @driver.SqlValue::Text("close")),
        ]),
      )
    let after_close = c3
      .find_one(
        "TkPropCase",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(r1_id)),
      )
      .unwrap()
    assert_eq(after_close.get("status"), Some(@driver.SqlValue::Text("closed")))
    assert_eq(
      c3.get_global_value("tk_review_case_cnt"),
      Some(@driver.SqlValue::Int(0L)),
    )

    let cf = make_controller_with_builtins(fresh_driver, s3)
    let _ = engine.setup(cf, options=SetupMigrationOptions::install())
    let fr1 = cf
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkPropCase",
        Map([("code", @driver.SqlValue::Text("C_OK"))]),
      )
    let _ = cf
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkPropCaseEvent",
        Map([
          ("case_id", @driver.SqlValue::Text(fr1.id().unwrap())),
          ("action", @driver.SqlValue::Text("review")),
        ]),
      )
    let _ = cf
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TkPropCaseEvent",
        Map([
          ("case_id", @driver.SqlValue::Text(fr1.id().unwrap())),
          ("action", @driver.SqlValue::Text("close")),
        ]),
      )
    let fr1_closed = cf
      .find_one(
        "TkPropCase",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(fr1.id().unwrap())),
      )
      .unwrap()
    assert_eq(after_close.get("status"), fr1_closed.get("status"))
    assert_eq(
      c3.get_global_value("tk_review_case_cnt"),
      cf.get_global_value("tk_review_case_cnt"),
    )
  }

  // (5) Single-property RecordStateMachine TakeoverPreserveExisting (positive preserve + live transition
  //     AND negative illegal state rejection with full rollback)
  reset_driver_tables(driver)
  let s1 = make_v1()
  let s2 = make_v2("v1")
  let c1 = make_controller_with_builtins(driver, s1)
  let _ = engine.setup(c1, options=SetupMigrationOptions::install())
  let v1_hash = load_migration_manifest(driver).unwrap().model_hash
  let r_bad = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "TkPropCase",
      Map([
        ("code", @driver.SqlValue::Text("C_PRES_BAD")),
        ("status", @driver.SqlValue::Text("invalid_legacy")),
      ]),
    )
  let c2 = make_controller_with_builtins(driver, s2)
  let diff_bad = engine.generate_migration_diff(c2)
  let appr_bad = approve_migration_diff(
    diff_bad,
    c02_takeover_decisions(
      diff_bad,
      default_strategy=TakeoverStrategy::TakeoverPreserveExisting.as_str(),
    ),
  )
  let mut got_pres_bad = false
  try {
    let _ = engine.migrate(
      c2,
      options=MigrationOptions::new(approved_diff=Some(appr_bad)),
    )
  } catch {
    MigrationError::InvalidPersistedState(persisted_state="invalid_legacy", ..) =>
      got_pres_bad = true
    other =>
      fail(
        "expected InvalidPersistedState for single-property RSM TakeoverPreserveExisting, got: " +
        other.message(),
      )
  }
  assert_true(got_pres_bad)
  assert_eq(load_migration_manifest(driver).unwrap().model_hash, v1_hash)

  // Fix row to legal state "in_review" -> TakeoverPreserveExisting succeeds with ZERO EventRebuildHandler
  let _ = c1
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "TkPropCase",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(r_bad.id().unwrap())),
      Map([("status", @driver.SqlValue::Text("in_review"))]),
    )
  let diff_ok = engine.generate_migration_diff(c2)
  let appr_ok = approve_migration_diff(
    diff_ok,
    c02_takeover_decisions(
      diff_ok,
      default_strategy=TakeoverStrategy::TakeoverPreserveExisting.as_str(),
    ),
  )
  let _ = engine.migrate(
    c2,
    options=MigrationOptions::new(
      approved_diff=Some(appr_ok),
      handlers=MigrationHandlers::empty(),
    ),
  )
  let pres_row = c2
    .find_one(
      "TkPropCase",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(r_bad.id().unwrap())),
    )
    .unwrap()
  assert_eq(pres_row.get("status"), Some(@driver.SqlValue::Text("in_review")))
  let _ = c2
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "TkPropCaseEvent",
      Map([
        ("case_id", @driver.SqlValue::Text(r_bad.id().unwrap())),
        ("action", @driver.SqlValue::Text("close")),
      ]),
    )
  let closed_row = c2
    .find_one(
      "TkPropCase",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(r_bad.id().unwrap())),
    )
    .unwrap()
  assert_eq(closed_row.get("status"), Some(@driver.SqlValue::Text("closed")))
}

///|
async test "single-property RecordStateMachine EventRebuildHandler legality, None->initial_state, and non-takeover persisted_state parity (SQLite + real PG 18.4)" {
  let sq1 : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let sq2 : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_def02_single_property_rsm_on_driver(sq1, sq2)
  sq1.close()
  sq2.close()

  @driver.with_isolated_pg_db("mig_def02_mig", async fn(pg_mig) {
    @driver.with_isolated_pg_db("mig_def02_fresh", async fn(pg_fresh) {
      run_def02_single_property_rsm_on_driver(pg_mig, pg_fresh)
    })
  })
}

///|
async test "TakeoverWithBackfill (incl. discard-and-rebuild compat & Properties multi-column) on SQLite and real PostgreSQL 18.4" {
  // 1. SQLite
  let sq1 : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let sq2 : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_c02_04_takeover_with_backfill_on_driver(sq1, sq2)
  sq1.close()
  sq2.close()

  // 2. Real PostgreSQL 18.4
  @driver.with_isolated_pg_db("mig_c02_04_mig", async fn(pg_mig) {
    @driver.with_isolated_pg_db("mig_c02_04_fresh", async fn(pg_fresh) {
      run_c02_04_takeover_with_backfill_on_driver(pg_mig, pg_fresh)
    })
  })
}

///|
async test "TakeoverPreserveExisting positive (Lookup, Keyed GroupBy cache clear, RecordStateMachine & StateMachine sync) on SQLite and real PostgreSQL 18.4" {
  // 1. SQLite
  let sq1 : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let sq2 : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_c02_05_takeover_preserve_existing_on_driver(sq1, sq2)
  sq1.close()
  sq2.close()

  // 2. Real PostgreSQL 18.4
  @driver.with_isolated_pg_db("mig_c02_05_mig", async fn(pg_mig) {
    @driver.with_isolated_pg_db("mig_c02_05_fresh", async fn(pg_fresh) {
      run_c02_05_takeover_preserve_existing_on_driver(pg_mig, pg_fresh)
    })
  })
}

///|
async test "TakeoverPreserveExisting & Takeover negative fail-closed guards (non-null, state, version/fence, CheckConstraint, invalid strategy) on SQLite and real PostgreSQL 18.4" {
  // 1. SQLite
  let sq : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_c02_06_takeover_negative_guards_on_driver(sq)
  sq.close()

  // 2. Real PostgreSQL 18.4
  @driver.with_isolated_pg_db("mig_c02_06_neg", async fn(pg) {
    run_c02_06_takeover_negative_guards_on_driver(pg)
  })
}
