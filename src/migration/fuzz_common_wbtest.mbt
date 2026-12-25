///|
/// Shared deterministic `mulberry32` PRNG, `AXIOM_MIGRATION_FUZZ_SEEDS` parser,
/// dual-backend reset helpers, logical snapshot comparison, and explicit
/// two-phase migration approval helpers for migration fuzz suites.
priv struct MigFuzzRng {
  mut state : UInt32
}

///|
fn MigFuzzRng::new(seed : Int32) -> MigFuzzRng {
  let u = seed.reinterpret_as_uint()
  { state: u * 0x9E3779B9U + 0x7F4A7C15U, }
}

///|
fn MigFuzzRng::next_u32(self : MigFuzzRng) -> UInt32 {
  self.state = self.state + 0x6D2B79F5U
  let mut t = self.state
  t = (t ^ (t >> 15)) * (t | 1U)
  t = t ^ (t + (t ^ (t >> 7)) * (t | 61U))
  t ^ (t >> 14)
}

///|
fn MigFuzzRng::next_int(self : MigFuzzRng, bound : Int32) -> Int32 {
  if bound <= 1 {
    return 0
  }
  (self.next_u32() % bound.reinterpret_as_uint()).reinterpret_as_int()
}

///|
fn MigFuzzRng::chance(
  self : MigFuzzRng,
  numerator : Int32,
  denominator : Int32,
) -> Bool {
  self.next_int(denominator) < numerator
}

///|
fn[T] MigFuzzRng::pick(self : MigFuzzRng, items : Array[T]) -> T {
  items[self.next_int(items.length())]
}

///|
fn mig_fuzz_parse_seed_count(raw : String?, default_count : Int32) -> Int32 {
  match raw {
    Some(text) => {
      let trimmed = text.trim().to_owned()
      if trimmed.length() == 0 {
        return default_count
      }
      let mut acc = 0
      let mut ok = true
      for ch in trimmed {
        if ch >= '0' && ch <= '9' {
          acc = acc * 10 + (ch.to_int() - '0'.to_int())
        } else {
          ok = false
          break
        }
      }
      if ok && acc > 0 {
        acc
      } else {
        default_count
      }
    }
    None => default_count
  }
}

///|
/// Reads `AXIOM_MIGRATION_FUZZ_SEEDS` via `@driver.get_env` (zero FFI in `src/migration/`).
/// Defaults to `40` seeds for steady-state CI; supports `>= 100` extended runs.
fn mig_fuzz_seed_count() -> Int32 {
  mig_fuzz_parse_seed_count(@driver.get_env("AXIOM_MIGRATION_FUZZ_SEEDS"), 40)
}

///|
fn mig_fuzz_approx_eq(a : Double, b : Double) -> Bool {
  let diff = if a >= b { a - b } else { b - a }
  diff <= 0.000001
}

///|
fn mig_fuzz_sql_eq(a : @driver.SqlValue?, b : @driver.SqlValue?) -> Bool {
  match (a, b) {
    (None, None) => true
    (Some(@driver.SqlValue::Null), Some(@driver.SqlValue::Null)) => true
    (None, Some(@driver.SqlValue::Null))
    | (Some(@driver.SqlValue::Null), None) => true
    (Some(@driver.SqlValue::Int(x)), Some(@driver.SqlValue::Int(y))) => x == y
    (Some(@driver.SqlValue::Float(x)), Some(@driver.SqlValue::Float(y))) =>
      mig_fuzz_approx_eq(x, y)
    (Some(@driver.SqlValue::Int(x)), Some(@driver.SqlValue::Float(y))) =>
      mig_fuzz_approx_eq(x.to_double(), y)
    (Some(@driver.SqlValue::Float(x)), Some(@driver.SqlValue::Int(y))) =>
      mig_fuzz_approx_eq(x, y.to_double())
    (Some(@driver.SqlValue::Bool(x)), Some(@driver.SqlValue::Bool(y))) => x == y
    (Some(@driver.SqlValue::Bool(x)), Some(@driver.SqlValue::Int(y))) =>
      x == (y != 0L)
    (Some(@driver.SqlValue::Int(x)), Some(@driver.SqlValue::Bool(y))) =>
      (x != 0L) == y
    (Some(@driver.SqlValue::Decimal(x)), Some(@driver.SqlValue::Decimal(y))) =>
      x == y
    (Some(@driver.SqlValue::Text(x)), Some(@driver.SqlValue::Text(y))) => x == y
    _ => false
  }
}

///|
fn mig_fuzz_decimal(raw : String) -> @core.DecimalValue {
  @core.DecimalValue::from_string(raw) catch {
    _ => abort("invalid decimal literal in migration fuzz: " + raw)
  }
}

///|
fn mig_fuzz_sql_fmt(v : @driver.SqlValue?) -> String {
  match v {
    None => "None"
    Some(@driver.SqlValue::Null) => "Null"
    Some(@driver.SqlValue::Int(i)) => "Int(" + i.to_string() + ")"
    Some(@driver.SqlValue::Float(f)) => "Float(" + f.to_string() + ")"
    Some(@driver.SqlValue::Decimal(d)) => "Decimal(" + d.to_string() + ")"
    Some(@driver.SqlValue::Bool(b)) => "Bool(" + b.to_string() + ")"
    Some(@driver.SqlValue::Text(s)) => "Text(\"" + s + "\")"
    Some(@driver.SqlValue::Bytes(bs)) =>
      "Bytes(" + bs.length().to_string() + ")"
  }
}

///|
fn mig_fuzz_sql_int(v : @driver.SqlValue?) -> Int64? {
  match v {
    Some(@driver.SqlValue::Int(i)) => Some(i)
    Some(@driver.SqlValue::Float(f)) => Some(f.to_int64())
    _ => None
  }
}

///|
fn mig_fuzz_sql_double(v : @driver.SqlValue?) -> Double? {
  match v {
    Some(@driver.SqlValue::Float(f)) => Some(f)
    Some(@driver.SqlValue::Int(i)) => Some(i.to_double())
    _ => None
  }
}

///|
fn mig_fuzz_sql_text(v : @driver.SqlValue?) -> String {
  match v {
    Some(@driver.SqlValue::Text(s)) => s
    _ => ""
  }
}

///|
fn mig_fuzz_sort_strings(xs : Array[String]) -> Array[String] {
  let out = xs.copy()
  out.sort()
  out
}

///|
#cfg(target="native")
const TEST_TARGET : String = "native"

///|
#cfg(target="js")
const TEST_TARGET : String = "js"

///|
/// The SQLite file of one test. The two targets run at the same time, and so do
/// several checkouts, so each has its own.
fn test_sqlite_file(tag : String) -> String {
  "/tmp/axiom_\{tag}_\{@driver.test_pg_wt_hash()}_\{TEST_TARGET}.db"
}

///|
async fn mig_fuzz_reset_sqlite_file(db_path : String) -> Unit {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open(db_path)
  let _ = drv.execute("PRAGMA foreign_keys = OFF", [])
  let rows = drv.query(
    "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'",
    [],
  )
  for r in rows {
    match r.get_at(0) {
      Some(@driver.SqlValue::Text(tname)) => {
        let _ = drv.execute(
          "DROP TABLE IF EXISTS " +
          @driver.Dialect::Sqlite.quote_identifier(tname),
          [],
        )
      }
      _ => ()
    }
  }
  let _ = drv.execute("PRAGMA foreign_keys = ON", [])
  drv.close()
}

///|
async fn mig_fuzz_open_sqlite_file(db_path : String) -> &@driver.DatabaseDriver {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open(db_path)
  let _ = drv.execute("PRAGMA synchronous = OFF", [])
  drv
}

///|
async fn mig_fuzz_reset_pg(pg_url : String) -> Unit {
  let drv : &@driver.DatabaseDriver = @driver.PostgresDriver::open(pg_url)
  let _ = drv.execute("DROP SCHEMA IF EXISTS public CASCADE", [])
  let _ = drv.execute("CREATE SCHEMA public", [])
  drv.close()
}

///|
priv struct MigFuzzLogicalSnapshot {
  entities : Map[String, Map[String, Map[String, @driver.SqlValue]]]
  relations : Map[String, Map[String, Map[String, @driver.SqlValue]]]
}

///|
async fn mig_fuzz_take_snapshot(
  ctrl : @runtime.Controller,
  entity_names : Array[String],
  relation_names : Array[String],
  ignore_fields : Map[String, Bool],
) -> MigFuzzLogicalSnapshot {
  let entities : Map[String, Map[String, Map[String, @driver.SqlValue]]] = Map([])
  for ename in entity_names {
    let rows = ctrl.find_records(ename)
    let by_id : Map[String, Map[String, @driver.SqlValue]] = Map([])
    for r in rows {
      let id = r.id().unwrap_or("")
      let fields : Map[String, @driver.SqlValue] = Map([])
      for k, v in r.fields {
        if ignore_fields.get(k).unwrap_or(false) {
          continue
        }
        fields.set(k, v)
      }
      by_id.set(id, fields)
    }
    entities.set(ename, by_id)
  }
  let relations : Map[String, Map[String, Map[String, @driver.SqlValue]]] = Map([],
  )
  for rname in relation_names {
    let links = ctrl.find_relations(rname)
    let by_key : Map[String, Map[String, @driver.SqlValue]] = Map([])
    for l in links {
      let sid = mig_fuzz_sql_text(l.get("source_id"))
      let tid = mig_fuzz_sql_text(l.get("target_id"))
      let key = match l.id() {
        Some(lid) => if lid.length() > 0 { lid } else { sid + "->" + tid }
        None => sid + "->" + tid
      }
      let fields : Map[String, @driver.SqlValue] = Map([])
      for k, v in l.fields {
        if ignore_fields.get(k).unwrap_or(false) {
          continue
        }
        fields.set(k, v)
      }
      by_key.set(key, fields)
    }
    relations.set(rname, by_key)
  }
  { entities, relations, }
}

///|
fn mig_fuzz_assert_snapshot_equal(
  before : MigFuzzLogicalSnapshot,
  after : MigFuzzLogicalSnapshot,
  expect_deleted_entity_ids : Map[String, Map[String, Bool]],
  expect_deleted_rel_endpoints : Map[String, Bool],
  ctx : String,
) -> Unit raise Error {
  for ename, before_rows in before.entities {
    let after_rows = after.entities.get(ename).unwrap_or(Map([]))
    let del_set = expect_deleted_entity_ids.get(ename).unwrap_or(Map([]))
    for id, before_row in before_rows {
      let is_del = del_set.get(id).unwrap_or(false)
      match after_rows.get(id) {
        Some(after_row) => {
          if is_del {
            fail(
              ctx +
              ": " +
              ename +
              "#" +
              id +
              " was approved for deletion but survived",
            )
          }
          for field, bval in before_row {
            let aval = after_row.get(field)
            if !mig_fuzz_sql_eq(Some(bval), aval) {
              fail(
                ctx +
                ": " +
                ename +
                "#" +
                id +
                "." +
                field +
                " drifted (" +
                mig_fuzz_sql_fmt(Some(bval)) +
                " -> " +
                mig_fuzz_sql_fmt(aval) +
                ")",
              )
            }
          }
        }
        None =>
          if !is_del {
            fail(
              ctx +
              ": " +
              ename +
              "#" +
              id +
              " disappeared unexpectedly across migration",
            )
          }
      }
    }
    for id, _ in after_rows {
      if before_rows.get(id) is None {
        fail(
          ctx +
          ": " +
          ename +
          "#" +
          id +
          " appeared unexpectedly after migration",
        )
      }
    }
  }
  for rname, before_links in before.relations {
    let after_links = after.relations.get(rname).unwrap_or(Map([]))
    for key, before_row in before_links {
      let sid = mig_fuzz_sql_text(before_row.get("source_id"))
      let tid = mig_fuzz_sql_text(before_row.get("target_id"))
      let endpoint_deleted = expect_deleted_rel_endpoints
        .get(sid)
        .unwrap_or(false) ||
        expect_deleted_rel_endpoints.get(tid).unwrap_or(false)
      match after_links.get(key) {
        Some(after_row) => {
          if endpoint_deleted {
            fail(
              ctx +
              ": relation " +
              rname +
              "#" +
              key +
              " (" +
              sid +
              "->" +
              tid +
              ") survived despite hard-deleted endpoint",
            )
          }
          for field, bval in before_row {
            let aval = after_row.get(field)
            if !mig_fuzz_sql_eq(Some(bval), aval) {
              fail(
                ctx +
                ": relation " +
                rname +
                "#" +
                key +
                "." +
                field +
                " drifted (" +
                mig_fuzz_sql_fmt(Some(bval)) +
                " -> " +
                mig_fuzz_sql_fmt(aval) +
                ")",
              )
            }
          }
        }
        None =>
          if !endpoint_deleted {
            fail(
              ctx +
              ": relation " +
              rname +
              "#" +
              key +
              " disappeared unexpectedly across migration",
            )
          }
      }
    }
    for key, _ in after_links {
      if before_links.get(key) is None {
        fail(
          ctx +
          ": relation " +
          rname +
          "#" +
          key +
          " appeared unexpectedly after migration",
        )
      }
    }
  }
}

///|
fn mig_fuzz_build_decisions(
  diff : MigrationDiff,
  comp_overrides~ : Map[String, ComputationDecisionKind] = Map([]),
  omit_scope_contexts~ : Map[String, Bool] = Map([]),
  empty_scope_contexts~ : Map[String, Bool] = Map([]),
  takeover_strategy_overrides~ : Map[String, String] = Map([]),
  event_rebuild_contexts~ : Map[String, Bool] = Map([]),
) -> Array[MigrationDecision] {
  let decs : Array[MigrationDecision] = []
  for req in diff.required_decisions {
    match req {
      MigrationDecisionRequirement::Computation(
        id~,
        data_context~,
        recommended_decision~,
        reason~,
      ) => {
        let chosen = match comp_overrides.get(id) {
          Some(ov) => ov
          None =>
            match comp_overrides.get(data_context) {
              Some(ov2) => ov2
              None => recommended_decision
            }
        }
        decs.push(
          MigrationDecision::Computation(
            id~,
            data_context~,
            decision=chosen,
            reason~,
          ),
        )
      }
      MigrationDecisionRequirement::ComputationTakeover(
        data_context~,
        computation_id~,
        target_type~,
        old_data_strategy~,
        expected_existing_count~,
        expected_host_count~,
        destructive_scope_ref~,
        reason~,
      ) => {
        let strategy = match takeover_strategy_overrides.get(data_context) {
          Some(ov) => ov
          None =>
            match takeover_strategy_overrides.get(computation_id) {
              Some(ov2) => ov2
              None => old_data_strategy
            }
        }
        decs.push(
          MigrationDecision::ComputationTakeover(
            data_context~,
            computation_id~,
            target_type~,
            old_data_strategy=strategy,
            expected_existing_count~,
            expected_host_count~,
            destructive_scope_ref~,
            reason~,
          ),
        )
      }
      MigrationDecisionRequirement::EventRebuildHandler(data_context~, reason~) =>
        if event_rebuild_contexts.get(data_context).unwrap_or(false) {
          decs.push(
            MigrationDecision::EventRebuildHandler(
              data_context~,
              handler_ref=data_context,
              reason~,
            ),
          )
        }
      MigrationDecisionRequirement::EmptyFactRecordRemoval(
        record_name~,
        table_name~,
        expected_count~,
        reason~,
      ) =>
        decs.push(
          MigrationDecision::EmptyFactRecordRemoval(
            record_name~,
            table_name~,
            expected_count~,
            reason~,
          ),
        )
      MigrationDecisionRequirement::DestructiveScope(
        data_context~,
        record_name~,
        ids~,
        reason~,
      ) =>
        if omit_scope_contexts.get(data_context).unwrap_or(false) {
          ()
        } else if empty_scope_contexts.get(data_context).unwrap_or(false) {
          decs.push(
            MigrationDecision::DestructiveScope(
              data_context~,
              record_name~,
              ids=[],
              reason~,
            ),
          )
        } else {
          decs.push(
            MigrationDecision::DestructiveScope(
              data_context~,
              record_name~,
              ids=ids.copy(),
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
        reason~,
      ) =>
        decs.push(
          MigrationDecision::ConstraintRemoval(
            table_name~,
            physical_name~,
            constraint_kind~,
            previous_definition~,
            record_name~,
            constraint_name~,
            reason~,
          ),
        )
      MigrationDecisionRequirement::ScopedSequenceSeed(
        id~,
        data_context~,
        sequence_name~,
        host_record~,
        target_property~,
        scope_signature~,
        value_path~,
        mode~,
        reason~,
      ) =>
        decs.push(
          MigrationDecision::ScopedSequenceSeed(
            id~,
            data_context~,
            sequence_name~,
            host_record~,
            target_property~,
            scope_signature~,
            value_path~,
            mode~,
            reason~,
          ),
        )
      MigrationDecisionRequirement::ScopedSequenceNoSeed(
        id~,
        data_context~,
        sequence_name~,
        host_record~,
        target_property~,
        scope_signature~,
        expected_host_count~,
        reason~,
      ) =>
        decs.push(
          MigrationDecision::ScopedSequenceNoSeed(
            id~,
            data_context~,
            sequence_name~,
            host_record~,
            target_property~,
            scope_signature~,
            expected_host_count~,
            reason~,
          ),
        )
      _ => ()
    }
  }
  decs
}

///|
fn mig_fuzz_constraint_catalog_signature(
  catalog : DatabaseCatalog,
  table_names : Array[String],
) -> Array[String] {
  let sigs : Array[String] = []
  for tname in table_names {
    match catalog.tables.get(tname) {
      Some(tbl) => {
        for idx_name, idx in tbl.indexes {
          match
            classify_managed_index_name(
              idx_name,
              idx.definition,
              catalog.dialect,
            ) {
            Some(_) =>
              sigs.push(
                "IDX|" +
                tname +
                "|" +
                idx_name +
                "|" +
                idx.is_unique.to_string(),
              )
            None => ()
          }
        }
        for chk_name, _chk in tbl.checks {
          if classify_managed_check_name(chk_name) is Some(_) {
            sigs.push("CHK|" + tname + "|" + chk_name)
          }
        }
      }
      None => ()
    }
  }
  sigs.sort()
  sigs
}

///|
/// Full v2 catalog signature for migrated-vs-fresh-twin reconciliation:
/// covers column normalized types (incl. PG `numeric(p,s)`), nullability,
/// managed constraints (`uniq_*`/`axiom_ident_*`/`axiom_chk_*`/`axiom_nn_*`),
/// and all explicit/Pass-5-inferred secondary indexes (`idx_*`/`idx_inf_*`/`idx_kp_*`).
fn mig_fuzz_v2_catalog_signature(
  catalog : DatabaseCatalog,
  table_names : Array[String],
) -> Array[String] {
  let sigs : Array[String] = []
  for tname in table_names {
    match catalog.tables.get(tname) {
      Some(tbl) => {
        for col_name, col in tbl.columns {
          sigs.push(
            "COL|" +
            tname +
            "|" +
            col_name +
            "|" +
            col.normalized_type +
            "|" +
            col.not_null.to_string(),
          )
        }
        for idx_name, idx in tbl.indexes {
          if idx_name.has_prefix("sqlite_autoindex_") ||
            idx_name.has_suffix("_pkey") {
            continue
          }
          sigs.push(
            "IDX|" + tname + "|" + idx_name + "|" + idx.is_unique.to_string(),
          )
        }
        for chk_name, _chk in tbl.checks {
          if classify_managed_check_name(chk_name) is Some(_) {
            sigs.push("CHK|" + tname + "|" + chk_name)
          }
        }
      }
      None => sigs.push("MISSING_TABLE|" + tname)
    }
  }
  sigs.sort()
  sigs
}
