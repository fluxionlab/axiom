///|
/// Axiom v2 Column Promotion & Safe `ALTER COLUMN` Contract Suite (`M-02.1`):
/// - `[C02-01]` PostgreSQL native `ALTER COLUMN TYPE` lossless promotion (`Int -> Float`,
///   `Int -> Decimal(p,s)`, `Decimal(p1,s1) -> Decimal(p2,s2)`), nullability relaxation/tightening,
///   `CheckConstraint` evolution, join-table promotion, and negative rollback controls (real PG 18.4).
/// - `[C02-02][R-04]` SQLite exact fixed-point scaling atomic shadow table rebuild (memory + file DB),
///   foreign-key / secondary index / `UniqueConstraint` / `NonNullConstraint` / `CheckConstraint`
///   reattachment, `PRAGMA foreign_key_check` empty assertion, `Int64::min` + precision overflow
///   pre-check (`N-06`), `Decimal(p > 18)` `DialectCapability`, and fault-injected kill-resume with
///   guaranteed `PRAGMA foreign_keys == 1` recovery.
/// - `[C02-03]` Exhaustive lossy/narrowing/cross-family fail-closed blocking (`UnsupportedDestructiveSchemaChange`
///   / `PhysicalLayoutChange`) and SQLite `NonNullConstraint` `DialectCapability` preservation
///   contrasted against SQLite `CheckConstraint` atomic shadow rebuild (SQLite + real PG 18.4).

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
async test "[C02-01] PG native ALTER COLUMN TYPE lossless promotions, nullability & CheckConstraint evolution + rollback controls (real PG 18.4)" {
  let _ : Unit = @driver.with_isolated_pg_db(
    "c02_01_pg_promo",
    max_connections=4,
    async fn(pg) {
      let driver : &@driver.DatabaseDriver = pg
      let engine = MigrationEngine::new()
      let clock = @runtime.ManualClock::new(initial_ms=20000L)

      let s1 = build_c02_pg_v1_schema()
      let c1 = @runtime.Controller::new(s1, driver, clock~)
      let _ = engine.setup(c1, options=SetupMigrationOptions::install())

      let cust = c1.create_fact(
        "PgCust",
        Map([("name", @driver.SqlValue::Text("Acme"))]),
      )
      let cust_id = cust.id().unwrap()
      let tag = c1.create_fact(
        "PgTag",
        Map([("label", @driver.SqlValue::Text("vip"))]),
      )
      let tag_id = tag.id().unwrap()

      let l1 = c1.create_fact(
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
      let l2 = c1.create_fact(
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
      let l3 = c1.create_fact(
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
      let _ = c1.create_relation(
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
      let c_ov = @runtime.Controller::new(s_overflow, driver, clock~)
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
      let c2 = @runtime.Controller::new(s2, driver, clock~)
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
      let r1 = c2.storage
        .find_one(
          driver,
          "PgLedger",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(l1.id().unwrap())),
        )
        .unwrap()
      assert_eq(r1.get("raw_units"), Some(@driver.SqlValue::Float(42.0)))
      assert_eq(c02_row_dec_str(r1, "amount"), "99999999.00")
      assert_eq(c02_row_dec_str(r1, "bonus"), "250.00")

      let r2 = c2.storage
        .find_one(
          driver,
          "PgLedger",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(l2.id().unwrap())),
        )
        .unwrap()
      assert_eq(r2.get("raw_units"), Some(@driver.SqlValue::Float(-7.0)))
      assert_eq(c02_row_dec_str(r2, "amount"), "-15.00")
      assert_eq(r2.get("bonus"), Some(@driver.SqlValue::Null))

      let r3 = c2.storage
        .find_one(
          driver,
          "PgLedger",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(l3.id().unwrap())),
        )
        .unwrap()
      assert_eq(r3.get("raw_units"), Some(@driver.SqlValue::Float(0.0)))
      assert_eq(c02_row_dec_str(r3, "amount"), "0.00")

      // Join table weight promoted accurately
      let jrows = c2.storage.find_relations(driver, "PgLedgerTag")
      assert_eq(jrows.length(), 1)
      assert_eq(c02_row_dec_str(jrows[0], "weight"), "15.00")

      // Post-migration write using relaxed NULL memo + fractional Decimal
      let l4 = c2.create_fact(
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
      let c3_bad_null = @runtime.Controller::new(s3_bad_null, driver, clock~)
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
      let c3_bad_chk = @runtime.Controller::new(s3_bad_chk, driver, clock~)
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
      let _ = c2.update_fact(
        "PgLedger",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(l4.id().unwrap())),
        Map([("memo", @driver.SqlValue::Text("filled"))]),
      )
      let s3 = build_c02_pg_v3_schema(
        tighten_memo=true,
        amount_floor_str="-10000.0000",
      )
      let c3 = @runtime.Controller::new(s3, driver, clock~)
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

      let r4_v3 = c3.storage
        .find_one(
          driver,
          "PgLedger",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(l4.id().unwrap())),
        )
        .unwrap()
      assert_eq(c02_row_dec_str(r4_v3, "amount"), "12.3400")
      let r1_v3 = c3.storage
        .find_one(
          driver,
          "PgLedger",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(l1.id().unwrap())),
        )
        .unwrap()
      assert_eq(c02_row_dec_str(r1_v3, "amount"), "99999999.0000")
      let jrows3 = c3.storage.find_relations(driver, "PgLedgerTag")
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
  let c1 = @runtime.Controller::new(s1, driver, clock~)
  let _ = engine.setup(c1, options=SetupMigrationOptions::install())

  // Seed parent + child + self-ref FK rows including boundary 14-digit max for Decimal(18,4), negative, zero, NULL
  let a_root = c1.create_fact(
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
  let a_neg = c1.create_fact(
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
  let a_max = c1.create_fact(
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
  let ord = c1.create_fact(
    "SqOrder",
    Map([
      ("ref_no", @driver.SqlValue::Text("ORD-1")),
      ("account", @driver.SqlValue::Text(a_root_id)),
    ]),
  )
  assert_true(ord.id() is Some(_))
  let sq_tag = c1.create_fact(
    "SqTag",
    Map([("label", @driver.SqlValue::Text("gold"))]),
  )
  let _ = c1.create_relation(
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
  let c_bad_nn = @runtime.Controller::new(s_bad_nn, driver, clock~)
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
  let c_bad_prec = @runtime.Controller::new(s_bad_prec, driver, clock~)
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
  let c_bad_chk = @runtime.Controller::new(s_bad_chk, driver, clock~)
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
  let c2 = @runtime.Controller::new(s2, driver, clock~)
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
  let d_root = c2.storage
    .find_one(
      driver,
      "SqAcct",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(a_root_id)),
    )
    .unwrap()
  assert_eq(c02_row_dec_str(d_root, "balance"), "42.0000")
  assert_eq(c02_row_dec_str(d_root, "rate"), "12.3400")
  assert_eq(d_root.get("score"), Some(@driver.SqlValue::Float(100.0)))

  let d_max = c2.storage
    .find_one(
      driver,
      "SqAcct",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(a_max.id().unwrap())),
    )
    .unwrap()
  assert_eq(c02_row_dec_str(d_max, "balance"), "99999999999999.0000")

  let d_neg = c2.storage
    .find_one(
      driver,
      "SqAcct",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(a_neg.id().unwrap())),
    )
    .unwrap()
  assert_eq(c02_row_dec_str(d_neg, "balance"), "-15.0000")
  assert_eq(c02_row_dec_str(d_neg, "rate"), "-0.0500")

  // Verify SQLite JoinTable (`SqAcctTag`) shadow rebuild promoted `weight` 25 -> 25.00
  let sq_jrows = c2.storage.find_relations(driver, "SqAcctTag")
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
    let _ = c2.create_fact(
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
    let _ = c2.create_fact(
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
  let c3 = @runtime.Controller::new(s3, driver, clock~)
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
  let _ = c3.create_fact(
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
async test "[C02-02][R-04] SQLite exact fixed-point shadow table rebuild (memory + file DB), Int64::min overflow pre-check & fault-injected kill-resume" {
  // 1. In-memory SQLite full suite
  let sq_mem : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_c02_02_sqlite_promotion_suite(sq_mem)
  sq_mem.close()

  // 2. Real file-based SQLite DB full suite (`R-04`)
  let file_db_path = "/tmp/axiom_c02_02_shadow_" +
    @driver.test_pg_wt_hash() +
    ".db"
  lock_test_reset_sqlite_file_db(file_db_path)
  let sq_file : &@driver.DatabaseDriver = @driver.SqliteDriver::open(
    file_db_path,
  )
  run_c02_02_sqlite_promotion_suite(sq_file)
  sq_file.close()

  // 3. SQLite overflow pre-check (`N-06`: Int64::min + 15-digit overflow + precision limit)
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
    let c1 = @runtime.Controller::new(s1, drv)
    let _ = engine.setup(c1, options=SetupMigrationOptions::install())
    let _ = c1.create_fact(
      "OvTbl",
      Map([("amt", @driver.SqlValue::Int(bad_val))]),
    )
    let s2 = @core.Schema::new(entities=[
      @core.Entity::new("OvTbl", properties=[
        @core.Property::decimal("amt", precision=tp, scale=ts, nullable=false),
      ]),
    ])
    let c2 = @runtime.Controller::new(s2, drv)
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

  // 4. Fault-injected kill-resume across shadow table rebuild & post-Phase-1 boundaries (`R-04`)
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
    let c1 = @runtime.Controller::new(s1, real_sq, clock~)
    let _ = engine.setup(c1, options=SetupMigrationOptions::install())
    let a = c1.create_fact(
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
    let _ = c1.create_fact(
      "SqOrder",
      Map([
        ("ref_no", @driver.SqlValue::Text("K-ORD")),
        ("account", @driver.SqlValue::Text(a.id().unwrap())),
      ]),
    )
    let s2 = build_c02_sqlite_v2_schema()
    let c2_gen = @runtime.Controller::new(s2, real_sq, clock~)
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
    let c2_crash = @runtime.Controller::new(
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
    // CRITICAL R-04 INVARIANT: PRAGMA foreign_keys MUST ALWAYS be restored to 1 after ANY crash!
    assert_eq(c02_sqlite_pragma_foreign_keys(real_sq), 1L)
    assert_eq(c02_sqlite_pragma_fk_check_count(real_sq), 0)

    // Resume on a fresh Controller with the EXACT SAME approved_diff -> MUST converge with ZERO double-scaling!
    let c2_resume = @runtime.Controller::new(s2, real_sq, clock~)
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
    let c1 = @runtime.Controller::new(s1, real_sq, clock~)
    let _ = engine.setup(c1, options=SetupMigrationOptions::install())
    let _ = c1.create_fact(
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
    let c2 = @runtime.Controller::new(s2, real_sq, clock~)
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

    let c2_resume = @runtime.Controller::new(s2, real_sq, clock~)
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
  let c1 = @runtime.Controller::new(v1, driver)
  let _ = engine.setup(c1, options=SetupMigrationOptions::install())
  let v1_hash = engine.build_manifest(v1).model_hash
  let _ = c1.create_fact(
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
    let props = base_props.copy()
    props[idx] = bad_prop
    let bad_schema = @core.Schema::new(entities=[
      @core.Entity::new("LossyTbl", properties=props),
    ])
    let c_bad = @runtime.Controller::new(bad_schema, driver)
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
async test "[C02-03] Lossy narrowing fail-closed blocking & SQLite NonNullConstraint DialectCapability vs CheckConstraint boundary (SQLite + PG)" {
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
  let c_nn_v1 = @runtime.Controller::new(s_nn_v1, sq)
  // Fresh memory DB for the NonNull vs Check boundary test
  sq.close()

  let sq2 : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let c_b1 = @runtime.Controller::new(s_nn_v1, sq2)
  let _ = engine.setup(c_b1, options=SetupMigrationOptions::install())
  let _ = c_b1.create_fact(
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
  let c_add_nn = @runtime.Controller::new(s_add_nn, sq2)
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
  let c_drop_nn = @runtime.Controller::new(s_drop_nn, sq2)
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
  let c_ok_chk = @runtime.Controller::new(s_ok_chk, sq2)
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
async test "[C02-02][R-04][DEF-01] SQLite Phase 1/Phase 2 unique constraint & managed index lifecycle boundary: kill-resume, rollback preservation, join-table & scaled PartialUnique" {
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
    let c1 = @runtime.Controller::new(s1, sq, clock~)
    let _ = engine.setup(c1, options=SetupMigrationOptions::install())
    let _ = c1.create_fact(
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
    let c2 = @runtime.Controller::new(s2, sq, clock~)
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
    let c2_resume = @runtime.Controller::new(s2, sq, clock~)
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
    let c1 = @runtime.Controller::new(s1, sq, clock~)
    let _ = engine.setup(c1, options=SetupMigrationOptions::install())
    let _ = c1.create_fact(
      "PromoUniqRb",
      Map([
        ("code", @driver.SqlValue::Text("A1")),
        ("bucket", @driver.SqlValue::Text("SAME")),
        ("amount", @driver.SqlValue::Int(10L)),
      ]),
    )
    let _ = c1.create_fact(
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
    let c2 = @runtime.Controller::new(s2, sq, clock~)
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
    let c1 = @runtime.Controller::new(s1, sq, clock~)
    let _ = engine.setup(c1, options=SetupMigrationOptions::install())
    let o1 = c1.create_fact(
      "IdxOwner",
      Map([
        ("slug", @driver.SqlValue::Text("s-1")),
        ("group_key", @driver.SqlValue::Text("G")),
        ("quota", @driver.SqlValue::Int(10L)),
      ]),
    )
    let o2 = c1.create_fact(
      "IdxOwner",
      Map([
        ("slug", @driver.SqlValue::Text("s-2")),
        ("group_key", @driver.SqlValue::Text("G")),
        ("quota", @driver.SqlValue::Int(20L)),
      ]),
    )
    let it = c1.create_fact(
      "IdxItem",
      Map([("title", @driver.SqlValue::Text("it-1"))]),
    )
    let _ = c1.create_relation(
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
    let c2_conf = @runtime.Controller::new(s2_conflict, sq, clock~)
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
    let c1b = @runtime.Controller::new(s1, sq3b, clock~)
    let _ = engine.setup(c1b, options=SetupMigrationOptions::install())
    let o1b = c1b.create_fact(
      "IdxOwner",
      Map([
        ("slug", @driver.SqlValue::Text("s-1")),
        ("group_key", @driver.SqlValue::Text("G1")),
        ("quota", @driver.SqlValue::Int(10L)),
      ]),
    )
    let itb = c1b.create_fact(
      "IdxItem",
      Map([("title", @driver.SqlValue::Text("it-1"))]),
    )
    let _ = c1b.create_relation(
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
    let c2j = @runtime.Controller::new(s2_join, sq3b, clock~)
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
    let c2j_res = @runtime.Controller::new(s2_join, sq3b, clock~)
    let _ = engine.migrate(
      c2j_res,
      options=MigrationOptions::new(approved_diff=Some(appr_j)),
    )
    let attach_j = engine.setup(
      c2j_res,
      options=SetupMigrationOptions::attach(),
    )
    assert_eq(attach_j.mode, Some(SetupManifestMode::Exact))
    let jrows = c2j_res.storage.find_relations(sq3b, "OwnerItemJoin")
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
            @core.BoolExp::atom("amount", @core.MatchOp::Gt(Json::number(10.0))),
          ),
        ),
      ],
    ),
  ])
  let c1 = @runtime.Controller::new(s1, sq, clock~)
  let _ = engine.setup(c1, options=SetupMigrationOptions::install())
  // Duplicate code "DUP" with amount = 5 (<= 10) is LEGAL under v1 AND v2!
  // Without scaling-aware WHERE preservation, scaled 50000 > 10 would falsely trigger UniqueViolation!
  let _ = c1.create_fact(
    "ScaledPartial",
    Map([
      ("code", @driver.SqlValue::Text("DUP")),
      ("amount", @driver.SqlValue::Int(5L)),
    ]),
  )
  let _ = c1.create_fact(
    "ScaledPartial",
    Map([
      ("code", @driver.SqlValue::Text("DUP")),
      ("amount", @driver.SqlValue::Int(5L)),
    ]),
  )
  let _ = c1.create_fact(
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
            @core.BoolExp::atom("amount", @core.MatchOp::Gt(Json::number(10.0))),
          ),
        ),
      ],
    ),
  ])
  let c2 = @runtime.Controller::new(s2, sq, clock~)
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

  let c2_res = @runtime.Controller::new(s2, sq, clock~)
  let _ = engine.migrate(
    c2_res,
    options=MigrationOptions::new(approved_diff=Some(approved)),
  )
  assert_eq(c02_sqlite_pragma_foreign_keys(sq), 1L)
  assert_eq(c02_sqlite_pragma_fk_check_count(sq), 0)
  let attach = engine.setup(c2_res, options=SetupMigrationOptions::attach())
  assert_eq(attach.mode, Some(SetupManifestMode::Exact))
  // Verify live partial unique index enforces uniqueness for > 10.0000 and allows duplicates for <= 10.0000
  let _ = c2_res.create_fact(
    "ScaledPartial",
    Map([
      ("code", @driver.SqlValue::Text("DUP")),
      ("amount", @driver.SqlValue::Decimal(c02_dec("9.9999"))),
    ]),
  )
  let mut blocked_dup_big = false
  try {
    let _ = c2_res.create_fact(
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
