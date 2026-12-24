///|
/// Classification of a single existing column's type and nullability evolution.
#derive(Eq, Debug)
pub(all) enum ColumnEvolutionKind {
  Unchanged
  IntToFloat
  IntToDecimal(precision~ : Int32, scale~ : Int32)
  DecimalWidening(
    from_precision~ : Int32,
    from_scale~ : Int32,
    to_precision~ : Int32,
    to_scale~ : Int32,
  )
  NullableRelaxed
  NullableTightened
  LossyOrIncompatible(reason~ : String)
}

///|
pub fn ColumnEvolutionKind::as_str(self : ColumnEvolutionKind) -> String {
  match self {
    ColumnEvolutionKind::Unchanged => "unchanged"
    ColumnEvolutionKind::IntToFloat => "int-to-float"
    ColumnEvolutionKind::IntToDecimal(precision~, scale~) =>
      "int-to-decimal(" + precision.to_string() + "," + scale.to_string() + ")"
    ColumnEvolutionKind::DecimalWidening(
      from_precision~,
      from_scale~,
      to_precision~,
      to_scale~,
    ) =>
      "decimal-widening(" +
      from_precision.to_string() +
      "," +
      from_scale.to_string() +
      "->" +
      to_precision.to_string() +
      "," +
      to_scale.to_string() +
      ")"
    ColumnEvolutionKind::NullableRelaxed => "nullable-relaxed"
    ColumnEvolutionKind::NullableTightened => "nullable-tightened"
    ColumnEvolutionKind::LossyOrIncompatible(..) => "lossy-or-incompatible"
  }
}

///|
pub fn ColumnEvolutionKind::is_lossless(self : ColumnEvolutionKind) -> Bool {
  match self {
    ColumnEvolutionKind::LossyOrIncompatible(..) => false
    _ => true
  }
}

///|
pub fn ColumnEvolutionKind::changes_type(self : ColumnEvolutionKind) -> Bool {
  match self {
    ColumnEvolutionKind::IntToFloat
    | ColumnEvolutionKind::IntToDecimal(..)
    | ColumnEvolutionKind::DecimalWidening(..) => true
    _ => false
  }
}

///|
/// Planned lossless column promotion / nullability evolution operation.
#derive(Eq, Debug)
pub(all) struct ColumnPromotionOp {
  table_name : String
  column_name : String
  logical_path : String
  evolution_kind : ColumnEvolutionKind
  old_logical_kind : String
  new_logical_kind : String
  old_sqlite_type : String
  new_sqlite_type : String
  old_postgres_type : String
  new_postgres_type : String
  old_nullable : Bool
  new_nullable : Bool
  description : String
}

///|
/// Parses `"Decimal(p,s)"` (matching `column_logical_kind_str`) into `(precision, scale)`.
fn parse_decimal_logical_kind(kind : String) -> (Int32, Int32)? {
  if !kind.has_prefix("Decimal(") || !kind.has_suffix(")") {
    return None
  }
  let inner = kind[8:kind.length() - 1].to_owned()
  let parts = inner.split(",").collect()
  if parts.length() != 2 {
    return None
  }
  match
    (
      parse_positive_int32_ascii(parts[0].to_owned()),
      parse_positive_int32_ascii(parts[1].to_owned()),
    ) {
    (Some(p), Some(s)) if p >= 1 && p <= 38 && s >= 0 && s <= p => Some((p, s))
    _ => None
  }
}

///|
/// Classifies the evolution of an existing physical column between two manifests.
///
/// Lossless evolutions allowed:
/// 1. `Int -> Float`
/// 2. `Int -> Decimal(p, s)` with `p - s >= 1`
/// 3. `Decimal(p1, s1) -> Decimal(p2, s2)` with `s2 >= s1` and `(p2 - s2) >= (p1 - s1)`
/// 4. `Property.nullable` relaxation (`false -> true`) or tightening (`true -> false`)
///
/// All narrowing, cross-family, `Timestamp`, or `collection` flag changes are classified
/// as `LossyOrIncompatible` and fail-closed blocked as `UnsupportedDestructiveSchemaChange`.
pub fn classify_column_evolution(
  old_attr : StorageAttributeManifest,
  new_attr : StorageAttributeManifest,
  old_prop~ : PropertyManifest? = None,
  new_prop~ : PropertyManifest? = None,
) -> ColumnEvolutionKind {
  let old_col_flag = match old_prop {
    Some(p) => p.collection
    None => false
  }
  let new_col_flag = match new_prop {
    Some(p) => p.collection
    None => false
  }
  if old_col_flag != new_col_flag {
    return ColumnEvolutionKind::LossyOrIncompatible(
      reason="column collection flag changed (" +
        old_col_flag.to_string() +
        " -> " +
        new_col_flag.to_string() +
        ")",
    )
  }
  let old_scalar = match old_prop {
    Some(p) => p.scalar_type
    None => None
  }
  let new_scalar = match new_prop {
    Some(p) => p.scalar_type
    None => None
  }
  let old_is_timestamp = match old_scalar {
    Some(s) => ascii_to_lower(s) == "timestamp"
    None => false
  }
  let new_is_timestamp = match new_scalar {
    Some(s) => ascii_to_lower(s) == "timestamp"
    None => false
  }
  if old_is_timestamp != new_is_timestamp {
    return ColumnEvolutionKind::LossyOrIncompatible(
      reason="cannot promote between Timestamp and non-Timestamp column type",
    )
  }
  let type_changed = old_attr.sqlite_type != new_attr.sqlite_type ||
    old_attr.postgres_type != new_attr.postgres_type ||
    old_attr.logical_kind != new_attr.logical_kind
  if type_changed {
    if old_col_flag {
      return ColumnEvolutionKind::LossyOrIncompatible(
        reason="collection property column type change is not lossless",
      )
    }
    if old_attr.is_foreign_key || new_attr.is_foreign_key {
      return ColumnEvolutionKind::LossyOrIncompatible(
        reason="foreign key column type change is not supported",
      )
    }
    if old_attr.logical_kind == "Int" &&
      new_attr.logical_kind == "Float" &&
      old_attr.sqlite_type == "INTEGER" &&
      new_attr.sqlite_type == "REAL" &&
      old_attr.postgres_type == "BIGINT" &&
      new_attr.postgres_type == "DOUBLE PRECISION" {
      return ColumnEvolutionKind::IntToFloat
    }
    if old_attr.logical_kind == "Int" {
      match parse_decimal_logical_kind(new_attr.logical_kind) {
        Some((p, s)) =>
          if p - s >= 1 {
            return ColumnEvolutionKind::IntToDecimal(precision=p, scale=s)
          } else {
            return ColumnEvolutionKind::LossyOrIncompatible(
              reason="Int -> Decimal(" +
                p.to_string() +
                "," +
                s.to_string() +
                ") has zero integer digits (p - s < 1)",
            )
          }
        None => ()
      }
    }
    match
      (
        parse_decimal_logical_kind(old_attr.logical_kind),
        parse_decimal_logical_kind(new_attr.logical_kind),
      ) {
      (Some((p1, s1)), Some((p2, s2))) => {
        let int1 = p1 - s1
        let int2 = p2 - s2
        if s2 >= s1 && int2 >= int1 {
          return ColumnEvolutionKind::DecimalWidening(
            from_precision=p1,
            from_scale=s1,
            to_precision=p2,
            to_scale=s2,
          )
        } else if s2 < s1 {
          return ColumnEvolutionKind::LossyOrIncompatible(
            reason="Decimal(" +
              p1.to_string() +
              "," +
              s1.to_string() +
              ") -> Decimal(" +
              p2.to_string() +
              "," +
              s2.to_string() +
              ") narrows fractional scale (" +
              s1.to_string() +
              " -> " +
              s2.to_string() +
              ")",
          )
        } else {
          return ColumnEvolutionKind::LossyOrIncompatible(
            reason="Decimal(" +
              p1.to_string() +
              "," +
              s1.to_string() +
              ") -> Decimal(" +
              p2.to_string() +
              "," +
              s2.to_string() +
              ") narrows integer digits (" +
              int1.to_string() +
              " -> " +
              int2.to_string() +
              ")",
          )
        }
      }
      _ => ()
    }
    return ColumnEvolutionKind::LossyOrIncompatible(
      reason="column type change " +
        old_attr.logical_kind +
        " -> " +
        new_attr.logical_kind +
        " is lossy or incompatible",
    )
  }
  let old_nullable = match old_prop {
    Some(p) => p.nullable
    None => old_attr.nullable
  }
  let new_nullable = match new_prop {
    Some(p) => p.nullable
    None => new_attr.nullable
  }
  if !old_nullable && new_nullable {
    return ColumnEvolutionKind::NullableRelaxed
  }
  if old_nullable && !new_nullable {
    return ColumnEvolutionKind::NullableTightened
  }
  ColumnEvolutionKind::Unchanged
}

///|
fn is_computation_owned_property(
  manifest : MigrationManifest,
  record_name : String,
  prop_name : String,
) -> Bool {
  for c in manifest.computations {
    if c.target_record != record_name {
      continue
    }
    if c.target_kind == "property" && c.target_property == Some(prop_name) {
      return true
    }
    if c.target_kind == "properties" && c.target_properties.contains(prop_name) {
      return true
    }
  }
  false
}

///|
/// Collects all lossless column promotions / nullability evolutions between `previous_manifest`
/// and `next_manifest` on existing physical records, sorted deterministically by `(table_name, column_name)`.
fn collect_column_promotions(
  previous_manifest : MigrationManifest,
  next_manifest : MigrationManifest,
) -> Array[ColumnPromotionOp] {
  let old_records : Map[String, StorageRecordManifest] = Map([])
  for r in previous_manifest.storage.records {
    if is_physical_storage_record(r) {
      old_records.set(r.record_name, r)
    }
  }
  let seen : Map[String, Bool] = Map([])
  let ops : Array[ColumnPromotionOp] = []
  for new_rec in next_manifest.storage.records {
    if !is_physical_storage_record(new_rec) {
      continue
    }
    match old_records.get(new_rec.record_name) {
      None => ()
      Some(old_rec) => {
        if old_rec.table_name != new_rec.table_name {
          continue
        }
        let old_attrs : Map[String, StorageAttributeManifest] = Map([])
        for a in old_rec.attributes {
          old_attrs.set(a.name, a)
        }
        for new_attr in new_rec.attributes {
          if new_attr.column_name == "id" || new_attr.is_foreign_key {
            continue
          }
          match old_attrs.get(new_attr.name) {
            None => ()
            Some(old_attr) => {
              if old_attr.table_name != new_attr.table_name ||
                old_attr.column_name != new_attr.column_name {
                continue
              }
              let old_prop_raw = lookup_property_manifest(
                previous_manifest,
                new_rec.record_name,
                new_attr.name,
              )
              let new_prop_raw = lookup_property_manifest(
                next_manifest,
                new_rec.record_name,
                new_attr.name,
              )
              // Derived columns owned by a ComputationBinding are physically nullable in
              // EntityToTableMap when `attr.nullable` is true (excluding insert-materialized
              // RecordStateMachine `state_property`/`version_property` declared `nullable=false`,
              // and excluding ExternalProcessSpec-only fields so N-1 additive ExternalProcess
              // stays unchanged).
              let old_prop : PropertyManifest? = match old_prop_raw {
                Some(p) =>
                  Some({
                    ..p,
                    nullable: p.nullable ||
                    (
                      old_attr.nullable &&
                      is_computation_owned_property(
                        previous_manifest,
                        new_rec.record_name,
                        new_attr.name,
                      )
                    ),
                  })
                None => None
              }
              let new_prop : PropertyManifest? = match new_prop_raw {
                Some(p) =>
                  Some({
                    ..p,
                    nullable: p.nullable ||
                    (
                      new_attr.nullable &&
                      is_computation_owned_property(
                        next_manifest,
                        new_rec.record_name,
                        new_attr.name,
                      )
                    ),
                  })
                None => None
              }
              let evo = classify_column_evolution(
                old_attr,
                new_attr,
                old_prop~,
                new_prop~,
              )
              match evo {
                ColumnEvolutionKind::Unchanged
                | ColumnEvolutionKind::LossyOrIncompatible(..) => ()
                _ => {
                  let key = new_attr.table_name +
                    "\u0000" +
                    new_attr.column_name
                  if !seen.contains(key) {
                    seen.set(key, true)
                    let old_nullable = match old_prop {
                      Some(p) => p.nullable
                      None => old_attr.nullable
                    }
                    let new_nullable = match new_prop {
                      Some(p) => p.nullable
                      None => new_attr.nullable
                    }
                    let lpath = new_rec.record_name + "." + new_attr.name
                    let mut desc = "promote column " +
                      new_attr.table_name +
                      "." +
                      new_attr.column_name +
                      " (" +
                      evo.as_str() +
                      ")"
                    if evo.changes_type() && old_nullable != new_nullable {
                      desc = desc +
                        (if new_nullable {
                          " + relax NOT NULL"
                        } else {
                          " + tighten NOT NULL"
                        })
                    }
                    ops.push({
                      table_name: new_attr.table_name,
                      column_name: new_attr.column_name,
                      logical_path: lpath,
                      evolution_kind: evo,
                      old_logical_kind: old_attr.logical_kind,
                      new_logical_kind: new_attr.logical_kind,
                      old_sqlite_type: old_attr.sqlite_type,
                      new_sqlite_type: new_attr.sqlite_type,
                      old_postgres_type: old_attr.postgres_type,
                      new_postgres_type: new_attr.postgres_type,
                      old_nullable,
                      new_nullable,
                      description: desc,
                    })
                  }
                }
              }
            }
          }
        }
      }
    }
  }
  ops.sort_by(fn(a, b) {
    let c1 = a.table_name.compare(b.table_name)
    if c1 != 0 {
      c1
    } else {
      a.column_name.compare(b.column_name)
    }
  })
  ops
}

///|
/// Computes exact `10^exp` as `Int64` for `0 <= exp <= 18`.
fn migration_pow10_i64(exp : Int32) -> Int64 {
  let mut acc : Int64 = 1L
  for _i = 0; _i < exp; _i = _i + 1 {
    acc = acc * 10L
  }
  acc
}

///|
/// Returns the exact inclusive `[min_allowed, max_allowed]` raw SQLite integer range for
/// lossless fixed-point scaling. Avoids `ABS(Int64::min)` integer overflow
/// in SQLite by using direct `col < min_allowed OR col > max_allowed` range predicates.
fn sqlite_decimal_overflow_bounds(
  evolution : ColumnEvolutionKind,
) -> (Int64, Int64)? {
  let i64_max : Int64 = 9223372036854775807L
  match evolution {
    ColumnEvolutionKind::IntToDecimal(precision~, scale~) => {
      if precision < 1 || precision > 18 || scale < 0 || scale > precision {
        return None
      }
      let int_digits = precision - scale
      if int_digits < 1 || int_digits > 18 {
        return None
      }
      let prec_limit = migration_pow10_i64(int_digits) - 1L
      let factor = migration_pow10_i64(scale)
      let mul_limit = i64_max / factor
      let limit = if prec_limit < mul_limit { prec_limit } else { mul_limit }
      Some((-limit, limit))
    }
    ColumnEvolutionKind::DecimalWidening(
      from_precision=_,
      from_scale~,
      to_precision~,
      to_scale~,
    ) => {
      if to_precision < 1 ||
        to_precision > 18 ||
        to_scale < from_scale ||
        to_scale > to_precision {
        return None
      }
      let delta = to_scale - from_scale
      if delta < 0 || delta > 18 {
        return None
      }
      let factor = migration_pow10_i64(delta)
      let prec_limit = (migration_pow10_i64(to_precision) - 1L) / factor
      let mul_limit = i64_max / factor
      let limit = if prec_limit < mul_limit { prec_limit } else { mul_limit }
      Some((-limit, limit))
    }
    _ => None
  }
}

///|
/// Returns the deterministic `_MigrationOpLog_` key for a table's Phase 1 evolution
/// (column promotion / nullability / SQLite `CheckConstraint` rebuild).
fn table_evolution_op_key(
  table_name : String,
  table_ops : Array[ColumnPromotionOp],
  declared_check_ddls : Array[String],
) -> String {
  let parts : Array[String] = ["table:" + table_name]
  for op in table_ops {
    parts.push(
      "col:" +
      op.column_name +
      ":" +
      op.evolution_kind.as_str() +
      ":" +
      op.old_nullable.to_string() +
      "->" +
      op.new_nullable.to_string(),
    )
  }
  let sorted_chks = declared_check_ddls.copy()
  sorted_chks.sort()
  for chk in sorted_chks {
    parts.push("chk:" + chk)
  }
  "pre-ddl:promote-table:" + table_name + ":" + sha256_hex(parts.join("|"))
}

///|
fn collect_declared_check_constraint_specs_for_table(
  storage : @storage.ERStorage,
  table_name : String,
) -> Array[
  (@storage.ManagedConstraintSpec, Map[String, @storage.ColumnMapping]),
] {
  let out : Array[
    (@storage.ManagedConstraintSpec, Map[String, @storage.ColumnMapping]),
  ] = []
  for spec in storage.table_map(@kernel.Cap::mint()).managed_constraints() {
    if spec.table_name == table_name &&
      spec.kind == @storage.ManagedConstraintKind::Check {
      let col_map = resolve_column_map_for_constraint(
        storage.table_map(@kernel.Cap::mint()),
        spec,
      )
      out.push((spec, col_map))
    }
  }
  out.sort_by(fn(a, b) { a.0.physical_name.compare(b.0.physical_name) })
  out
}

///|
fn compile_declared_check_ddls_for_table(
  storage : @storage.ERStorage,
  table_name : String,
) -> Array[String] raise MigrationError {
  let specs = collect_declared_check_constraint_specs_for_table(
    storage, table_name,
  )
  let out : Array[String] = []
  for pair in specs {
    let (spec, col_map) = pair
    let ddl = @storage.compile_managed_constraint_ddl(
      storage.schema_dialect,
      spec,
      col_map,
    ) catch {
      err => raise MigrationError::Storage(err)
    }
    out.push(ddl)
  }
  out
}

///|
/// Collects the sorted list of existing retained tables requiring Phase 1 table evolution:
/// - PostgreSQL: tables with at least one `ColumnPromotionOp`;
/// - SQLite: tables with at least one `ColumnPromotionOp` OR any `ManagedConstraintKind::Check`
///   (`axiom_chk_*`) change (added / changed / removed).
fn collect_evolution_tables_for_dialect(
  dialect : @driver.Dialect,
  previous_manifest : MigrationManifest,
  schema_plan : MigrationSchemaPlan,
  pre_catalog : DatabaseCatalog,
  dropped_tables : Map[String, Bool],
) -> Array[String] {
  let prev_tables : Map[String, Bool] = Map([])
  for t in previous_manifest.storage.tables {
    prev_tables.set(t.table_name, true)
  }
  let tbl_set : Map[String, Bool] = Map([])
  for op in schema_plan.column_promotions {
    if prev_tables.contains(op.table_name) &&
      pre_catalog.tables.contains(op.table_name) &&
      !dropped_tables.contains(op.table_name) {
      tbl_set.set(op.table_name, true)
    }
  }
  if dialect == @driver.Dialect::Sqlite {
    for ch in schema_plan.constraint_changes {
      if ch.constraint_kind == @storage.ManagedConstraintKind::Check &&
        prev_tables.contains(ch.table_name) &&
        pre_catalog.tables.contains(ch.table_name) &&
        !dropped_tables.contains(ch.table_name) {
        tbl_set.set(ch.table_name, true)
      }
    }
  }
  let out : Array[String] = []
  tbl_set.each(fn(k, _v) { out.push(k) })
  out.sort()
  out
}

///|
/// Collects all tables whose Phase 1 evolution op (`pre-ddl:promote-table:...`) is already
/// recorded complete in `_MigrationOpLog_` for `migration_id` (used during kill-resume validation).
async fn collect_already_promoted_tables(
  driver : &@driver.DatabaseDriver,
  storage : @storage.ERStorage,
  previous_manifest : MigrationManifest,
  schema_plan : MigrationSchemaPlan,
  pre_catalog : DatabaseCatalog,
  dropped_tables : Map[String, Bool],
  migration_id : String,
) -> Map[String, Bool] raise MigrationError {
  let promoted : Map[String, Bool] = Map([])
  let prev_tables : Map[String, Bool] = Map([])
  for t in previous_manifest.storage.tables {
    prev_tables.set(t.table_name, true)
  }
  let candidate_tables : Map[String, Bool] = Map([])
  for op in schema_plan.column_promotions {
    if prev_tables.contains(op.table_name) &&
      pre_catalog.tables.contains(op.table_name) &&
      !dropped_tables.contains(op.table_name) {
      candidate_tables.set(op.table_name, true)
    }
  }
  if driver.dialect() == @driver.Dialect::Sqlite {
    for t in previous_manifest.storage.tables {
      if pre_catalog.tables.contains(t.table_name) &&
        !dropped_tables.contains(t.table_name) {
        // Also check any table whose CheckConstraint set differs between previous & next manifests
        let prev_chks : Array[String] = []
        for mc in previous_manifest.storage.managed_constraints {
          if mc.table_name == t.table_name &&
            mc.kind == @storage.ManagedConstraintKind::Check {
            prev_chks.push(mc.physical_name)
          }
        }
        let next_chks : Array[String] = []
        for mc in storage.table_map(@kernel.Cap::mint()).managed_constraints() {
          if mc.table_name == t.table_name &&
            mc.kind == @storage.ManagedConstraintKind::Check {
            next_chks.push(mc.physical_name)
          }
        }
        if prev_chks.length() > 0 || next_chks.length() > 0 {
          candidate_tables.set(t.table_name, true)
        }
      }
    }
  }
  let sorted_candidates : Array[String] = []
  candidate_tables.each(fn(k, _v) { sorted_candidates.push(k) })
  sorted_candidates.sort()
  for tname in sorted_candidates {
    let ops : Array[ColumnPromotionOp] = []
    for op in schema_plan.column_promotions {
      if op.table_name == tname {
        ops.push(op)
      }
    }
    let chk_ddls = compile_declared_check_ddls_for_table(storage, tname)
    let op_key = table_evolution_op_key(tname, ops, chk_ddls)
    if is_migration_op_complete(driver, migration_id, op_key) {
      promoted.set(tname, true)
    }
  }
  promoted
}

///|
/// Rewrites identifier references to scaled columns inside the `WHERE ...` clause of a
/// preserved SQLite partial index definition (`"col"` -> `("col" / factor)`) so existing
/// rows scaled by `factor = 10^delta_scale` during Phase 1 shadow rebuild preserve exact
/// v1 partial-index membership until Phase 2 reconciles constraints.
fn rewrite_sqlite_partial_index_where_for_scaling(
  index_def : String,
  scaled_factors : Map[String, Int64],
) -> String {
  if scaled_factors.length() == 0 {
    return index_def
  }
  let upper = ascii_to_upper(index_def)
  let where_pos = find_word_outside_parens(upper, "WHERE")
  if where_pos < 0 {
    return index_def
  }
  let prefix = index_def[:where_pos + 5].to_owned()
  let body = index_def[where_pos + 5:].to_owned()
  let chars = body.to_array()
  let n = chars.length()
  let out = StringBuilder()
  let mut i = 0
  while i < n {
    let c = chars[i]
    // Preserve single-quoted string literals verbatim
    if c == '\'' {
      out.write_char(c)
      i = i + 1
      while i < n {
        let ch = chars[i]
        out.write_char(ch)
        if ch == '\'' {
          if i + 1 < n && chars[i + 1] == '\'' {
            out.write_char('\'')
            i = i + 2
            continue
          }
          i = i + 1
          break
        }
        i = i + 1
      }
      continue
    }
    // Double-quoted identifier
    if c == '\u{22}' {
      let start = i
      i = i + 1
      let ident_buf = StringBuilder()
      while i < n {
        let ch = chars[i]
        if ch == '\u{22}' {
          if i + 1 < n && chars[i + 1] == '\u{22}' {
            ident_buf.write_char('\u{22}')
            i = i + 2
            continue
          }
          i = i + 1
          break
        }
        ident_buf.write_char(ch)
        i = i + 1
      }
      let ident = ident_buf.to_string()
      match scaled_factors.get(ident) {
        Some(factor) => {
          out.write_char('(')
          out.write_string(body[start:i].to_owned())
          out.write_string(" / ")
          out.write_string(factor.to_string())
          out.write_char(')')
        }
        None => out.write_string(body[start:i].to_owned())
      }
      continue
    }
    // Bare SQL identifier
    if (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_' {
      let start = i
      while i < n && is_ident_char(chars[i]) {
        i = i + 1
      }
      let ident = body[start:i].to_owned()
      match scaled_factors.get(ident) {
        Some(factor) => {
          out.write_char('(')
          out.write_string(ident)
          out.write_string(" / ")
          out.write_string(factor.to_string())
          out.write_char(')')
        }
        None => out.write_string(ident)
      }
      continue
    }
    out.write_char(c)
    i = i + 1
  }
  prefix + out.to_string()
}

///|
/// The indexes of a table SQLite makes anew, as they are: which of them the new
/// schema has, and how, is settled after the recomputation. The condition of an
/// index the framework writes is adapted to the numbers the migration scales.
fn compile_sqlite_preserved_indexes_for_table(
  live : CatalogTable,
  schema_plan : MigrationSchemaPlan,
  table_ops : Array[ColumnPromotionOp],
) -> Array[String] {
  let scaled_factors : Map[String, Int64] = Map([])
  for op in table_ops {
    let factor = migration_scaling_factor(op.evolution_kind)
    if factor > 1L {
      scaled_factors.set(op.column_name, factor)
    }
  }
  let changed : Map[String, Bool] = Map([])
  for change in schema_plan.constraint_changes {
    if change.table_name == live.name {
      changed.set(change.physical_name, true)
    }
  }
  let names = live.indexes.keys().collect()
  names.sort()
  names.filter_map(name => {
    live.indexes
    .get(name)
    .map(index => {
      if changed.contains(name) || is_managed_secondary_index_name(name) {
        rewrite_sqlite_partial_index_where_for_scaling(
          index.definition,
          scaled_factors,
        )
      } else {
        index.definition
      }
    })
  })
}

///|
/// Prefix of the name a table has while SQLite makes it anew. The asynchronous
/// package refuses task table names with this prefix and names it by value; a
/// white-box test checks it.
let migration_shadow_table_prefix : String = "__axiom_shadow_"

///|
/// Runs pre-evolution validation checks on SQLite (zero-NULL for `NullableTightened` and exact
/// signed 64-bit integer range bounds avoiding `ABS(Int64::min)` for `Decimal` scaling).
async fn run_sqlite_promotion_prechecks_with_query(
  dialect : @driver.Dialect,
  table_name : String,
  table_ops : Array[ColumnPromotionOp],
  run_query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow] raise MigrationError,
) -> Unit raise MigrationError {
  let qtable = dialect.quote_identifier(table_name)
  for op in table_ops {
    let qcol = dialect.quote_identifier(op.column_name)
    if op.old_nullable && !op.new_nullable {
      let null_sql = "SELECT COUNT(*) AS \"cnt\" FROM " +
        qtable +
        " WHERE " +
        qcol +
        " IS NULL"
      let rows = run_query(null_sql, [])
      let cnt = if rows.length() > 0 {
        match rows[0].get_at(0) {
          Some(v) => sql_value_to_int64(v)
          None => 0L
        }
      } else {
        0L
      }
      if cnt > 0L {
        raise MigrationError::Driver(
          @driver.DriverError::NotNullViolation(
            column=Some(op.column_name),
            message="Cannot tighten column '" +
              table_name +
              "." +
              op.column_name +
              "' to NOT NULL: " +
              cnt.to_string() +
              " existing row(s) contain NULL",
          ),
        )
      }
    }
    match op.evolution_kind {
      ColumnEvolutionKind::IntToDecimal(precision~, scale~)
      | ColumnEvolutionKind::DecimalWidening(
        to_precision=precision,
        to_scale=scale,
        ..
      ) => {
        @storage.check_decimal_dialect_support(
          @driver.Dialect::Sqlite,
          precision,
          scale,
        ) catch {
          @storage.StorageError::Unsupported(reason) =>
            raise MigrationError::DialectCapability(
              dialect=@driver.Dialect::Sqlite,
              operation="promote-column-decimal",
              reason~,
            )
          err => raise MigrationError::Storage(err)
        }
        match sqlite_decimal_overflow_bounds(op.evolution_kind) {
          Some((min_allowed, max_allowed)) => {
            let check_sql = "SELECT COUNT(*) AS \"cnt\" FROM " +
              qtable +
              " WHERE " +
              qcol +
              " IS NOT NULL AND (typeof(" +
              qcol +
              ") != 'integer' OR " +
              qcol +
              " < ? OR " +
              qcol +
              " > ?)"
            let rows = run_query(check_sql, [
              @driver.SqlValue::Int(min_allowed),
              @driver.SqlValue::Int(max_allowed),
            ])
            let bad_cnt = if rows.length() > 0 {
              match rows[0].get_at(0) {
                Some(v) => sql_value_to_int64(v)
                None => 0L
              }
            } else {
              0L
            }
            if bad_cnt > 0L {
              raise MigrationError::Storage(
                @storage.StorageError::InvalidRecord(
                  "SQLite column promotion overflow on '" +
                  table_name +
                  "." +
                  op.column_name +
                  "' (" +
                  op.evolution_kind.as_str() +
                  "): " +
                  bad_cnt.to_string() +
                  " row(s) fall outside lossless integer bounds [" +
                  min_allowed.to_string() +
                  ", " +
                  max_allowed.to_string() +
                  "]",
                ),
              )
            }
          }
          None =>
            raise MigrationError::DialectCapability(
              dialect=@driver.Dialect::Sqlite,
              operation="promote-column-decimal",
              reason="SQLite Decimal(" +
                precision.to_string() +
                "," +
                scale.to_string() +
                ") exceeds 64-bit fixed-point limit (max precision 18)",
            )
        }
      }
      _ => ()
    }
  }
}

///|
/// Executes atomic SQLite table evolution (column promotion / nullability / `CheckConstraint`)
/// using outside-tx `PRAGMA foreign_keys = OFF` + guaranteed `PRAGMA foreign_keys = ON` +
/// single-transaction shadow table rebuild + `PRAGMA foreign_key_check` + atomic `_MigrationOpLog_`
/// commit.
async fn execute_sqlite_table_evolution_with_op_log(
  storage : @storage.ERStorage,
  driver : &@driver.DatabaseDriver,
  previous_manifest : MigrationManifest,
  schema_plan : MigrationSchemaPlan,
  table_name : String,
  table_ops : Array[ColumnPromotionOp],
  migration_id : String,
  now_ms : Int64,
) -> Unit raise MigrationError {
  let chk_ddls = compile_declared_check_ddls_for_table(storage, table_name)
  let op_key = table_evolution_op_key(table_name, table_ops, chk_ddls)
  if is_migration_op_complete(driver, migration_id, op_key) {
    return
  }

  // 1. Pre-check zero-NULL and exact 64-bit integer overflow bounds BEFORE disabling foreign_keys
  run_sqlite_promotion_prechecks_with_query(
    storage.dialect,
    table_name,
    table_ops,
    async fn(sql, params) -> Array[@driver.SqlRow] raise MigrationError {
      driver.query(sql, params) catch {
        err => raise normalize_migration_error(err, "pre-ddl-promote")
      }
    },
  )

  // 2. Toggle PRAGMA foreign_keys = OFF strictly OUTSIDE the transaction, with guaranteed ON restore
  let _ = driver.execute("PRAGMA foreign_keys = OFF", []) catch {
    err => raise normalize_migration_error(err, "pre-ddl-promote")
  }
  errdefer (@async.protect_from_cancel(async fn() {
    try {
      let _ = driver.execute("PRAGMA foreign_keys = ON", [])
    } catch {
      _ => ()
    }
  }) catch {
    _ => ()
  })

  // 3. Atomic table rebuild + PRAGMA foreign_key_check + _MigrationOpLog_ in ONE transaction
  let _ : Unit = @driver.with_transaction(
    @kernel.Cap::mint(),
    driver,
    isolation=@driver.IsolationLevel::Serializable,
    async fn(tx) -> Unit {
      rebuild_sqlite_table_in_tx(
        storage, tx, previous_manifest, schema_plan, table_name,
      )
      mark_migration_op_complete_in_tx(tx, migration_id, op_key, now_ms)
    },
  ) catch {
    err => raise normalize_migration_error(err, "pre-ddl-promote")
  }

  let _ = driver.execute("PRAGMA foreign_keys = ON", []) catch {
    err => raise normalize_migration_error(err, "pre-ddl-promote")
  }
}

///|
/// Executes PostgreSQL native `ALTER TABLE ... ALTER COLUMN ... TYPE ...` and nullability
/// evolution inside `tx`.
async fn apply_postgres_table_evolution_in_tx(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  previous_manifest : MigrationManifest,
  pre_catalog : DatabaseCatalog,
  table_name : String,
  table_ops : Array[ColumnPromotionOp],
  readd_checks~ : Bool = true,
) -> Unit raise MigrationError {
  let d = tx.dialect()
  let qtable = d.quote_identifier(table_name)

  // 1. Pre-check zero-NULL for tightened nullability so error diagnostics are uniform
  for op in table_ops {
    if op.old_nullable && !op.new_nullable {
      let qcol = d.quote_identifier(op.column_name)
      let rows = tx.query(
        "SELECT COUNT(*) AS \"cnt\" FROM " +
        qtable +
        " WHERE " +
        qcol +
        " IS NULL",
        [],
      ) catch {
        err => raise MigrationError::Driver(err)
      }
      let cnt = if rows.length() > 0 {
        match rows[0].get_at(0) {
          Some(v) => sql_value_to_int64(v)
          None => 0L
        }
      } else {
        0L
      }
      if cnt > 0L {
        raise MigrationError::Driver(
          @driver.DriverError::NotNullViolation(
            column=Some(op.column_name),
            message="Cannot tighten column '" +
              table_name +
              "." +
              op.column_name +
              "' to NOT NULL: " +
              cnt.to_string() +
              " existing row(s) contain NULL",
          ),
        )
      }
    }
  }

  // 2. Drop existing managed `axiom_chk_*` CHECK constraints before ALTER COLUMN TYPE so
  //    PG expression coercion or changed CHECK predicates never block the type change.
  let dropped_chk_names : Array[String] = []
  match pre_catalog.tables.get(table_name) {
    Some(cat_tbl) => {
      cat_tbl.checks.each(fn(cname, _chk) {
        if classify_managed_check_name(cname) ==
          Some(@storage.ManagedConstraintKind::Check) {
          dropped_chk_names.push(cname)
        }
      })
      dropped_chk_names.sort()
      for cname in dropped_chk_names {
        let drop_sql = "ALTER TABLE " +
          qtable +
          " DROP CONSTRAINT IF EXISTS " +
          d.quote_identifier(cname)
        let _ = tx.execute(drop_sql, []) catch {
          err => raise MigrationError::Driver(err)
        }
      }
    }
    None => ()
  }

  // 3. Apply native PostgreSQL ALTER COLUMN TYPE [USING ...] and SET/DROP NOT NULL
  for op in table_ops {
    let qcol = d.quote_identifier(op.column_name)
    match op.evolution_kind {
      ColumnEvolutionKind::IntToFloat => {
        let sql = "ALTER TABLE " +
          qtable +
          " ALTER COLUMN " +
          qcol +
          " TYPE DOUBLE PRECISION USING " +
          qcol +
          "::DOUBLE PRECISION"
        let _ = tx.execute(sql, []) catch {
          err => raise MigrationError::Driver(err)
        }
      }
      ColumnEvolutionKind::IntToDecimal(precision~, scale~)
      | ColumnEvolutionKind::DecimalWidening(
        to_precision=precision,
        to_scale=scale,
        ..
      ) => {
        let pg_ty = "NUMERIC(" +
          precision.to_string() +
          ", " +
          scale.to_string() +
          ")"
        let sql = "ALTER TABLE " +
          qtable +
          " ALTER COLUMN " +
          qcol +
          " TYPE " +
          pg_ty +
          " USING " +
          qcol +
          "::" +
          pg_ty
        let _ = tx.execute(sql, []) catch {
          err => raise MigrationError::Driver(err)
        }
      }
      _ => ()
    }
    if !op.old_nullable && op.new_nullable {
      let sql = "ALTER TABLE " +
        qtable +
        " ALTER COLUMN " +
        qcol +
        " DROP NOT NULL"
      let _ = tx.execute(sql, []) catch {
        err => raise MigrationError::Driver(err)
      }
    } else if op.old_nullable && !op.new_nullable {
      let sql = "ALTER TABLE " +
        qtable +
        " ALTER COLUMN " +
        qcol +
        " SET NOT NULL"
      let _ = tx.execute(sql, []) catch {
        err => raise MigrationError::Driver(err)
      }
    }
  }

  // 4. Re-add declared `axiom_chk_*` constraints whose referenced columns already existed
  //    (validates all rows atomically inside the SAME PG transaction so violations roll back
  //    the ALTER COLUMN TYPE too). Any CHECK referencing brand-new/computed columns is still
  //    enforced in Phase 2 `reconcile_post_recompute_constraints_in_tx`.
  if readd_checks {
    let prev_cols : Map[String, Bool] = Map([])
    for pt in previous_manifest.storage.tables {
      if pt.table_name == table_name {
        for pc in pt.columns {
          prev_cols.set(pc.column_name, true)
        }
      }
    }
    let declared_chks = collect_declared_check_constraint_specs_for_table(
      storage, table_name,
    )
    for pair in declared_chks {
      let (spec, col_map) = pair
      let mut all_prev_cols = true
      for c in spec.columns {
        if !prev_cols.contains(c) {
          all_prev_cols = false
          break
        }
      }
      if all_prev_cols {
        let clause = @storage.compile_managed_constraint_ddl(
          storage.schema_dialect,
          spec,
          col_map,
        ) catch {
          err => raise MigrationError::Storage(err)
        }
        let add_sql = "ALTER TABLE " + qtable + " ADD " + clause
        let _ = tx.execute(add_sql, []) catch {
          err => raise MigrationError::Driver(err)
        }
      }
    }
  }
}

///|
/// Executes PostgreSQL Phase 1 table evolution inside a single atomic transaction together
/// with its `_MigrationOpLog_` completion marker.
async fn execute_postgres_table_evolution_with_op_log(
  storage : @storage.ERStorage,
  driver : &@driver.DatabaseDriver,
  previous_manifest : MigrationManifest,
  pre_catalog : DatabaseCatalog,
  table_name : String,
  table_ops : Array[ColumnPromotionOp],
  migration_id : String,
  now_ms : Int64,
) -> Unit raise MigrationError {
  let chk_ddls = compile_declared_check_ddls_for_table(storage, table_name)
  let op_key = table_evolution_op_key(table_name, table_ops, chk_ddls)
  if is_migration_op_complete(driver, migration_id, op_key) {
    return
  }
  let _ : Unit = @driver.with_transaction(
    @kernel.Cap::mint(),
    driver,
    isolation=@driver.IsolationLevel::Serializable,
    async fn(tx) -> Unit {
      apply_postgres_table_evolution_in_tx(
        storage,
        tx,
        previous_manifest,
        pre_catalog,
        table_name,
        table_ops,
        readd_checks=true,
      )
      mark_migration_op_complete_in_tx(tx, migration_id, op_key, now_ms)
    },
  ) catch {
    err => raise normalize_migration_error(err, "pre-ddl-promote")
  }
}

///|
/// Applies all planned Phase 1 column promotions and SQLite `CheckConstraint` evolutions
/// guarded by `_MigrationOpLog_`.
async fn apply_table_evolutions_with_op_log(
  storage : @storage.ERStorage,
  driver : &@driver.DatabaseDriver,
  previous_manifest : MigrationManifest,
  schema_plan : MigrationSchemaPlan,
  pre_catalog : DatabaseCatalog,
  dropped_tables : Map[String, Bool],
  migration_id : String,
  now_ms : Int64,
) -> Unit raise MigrationError {
  let tables = collect_evolution_tables_for_dialect(
    storage.dialect,
    previous_manifest,
    schema_plan,
    pre_catalog,
    dropped_tables,
  )
  if tables.length() == 0 {
    return
  }
  for tname in tables {
    let table_ops : Array[ColumnPromotionOp] = []
    for op in schema_plan.column_promotions {
      if op.table_name == tname {
        table_ops.push(op)
      }
    }
    match storage.dialect {
      @driver.Dialect::Sqlite =>
        execute_sqlite_table_evolution_with_op_log(
          storage, driver, previous_manifest, schema_plan, tname, table_ops, migration_id,
          now_ms,
        )
      @driver.Dialect::Postgres =>
        execute_postgres_table_evolution_with_op_log(
          storage, driver, previous_manifest, pre_catalog, tname, table_ops, migration_id,
          now_ms,
        )
    }
  }
}

///|
/// Applies table evolutions inside an active transaction `tx` (used by rolled-back cascade
/// deletion simulation in `destructive_audit.mbt`). Caller must handle outside-tx
/// `PRAGMA foreign_keys = OFF/ON` on SQLite when needed.
async fn apply_table_evolutions_in_tx(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  previous_manifest : MigrationManifest,
  schema_plan : MigrationSchemaPlan,
  pre_catalog : DatabaseCatalog,
  dropped_tables : Map[String, Bool],
) -> Unit raise MigrationError {
  let tables = collect_evolution_tables_for_dialect(
    storage.dialect,
    previous_manifest,
    schema_plan,
    pre_catalog,
    dropped_tables,
  )
  if tables.length() == 0 {
    return
  }
  for tname in tables {
    let table_ops : Array[ColumnPromotionOp] = []
    for op in schema_plan.column_promotions {
      if op.table_name == tname {
        table_ops.push(op)
      }
    }
    match storage.dialect {
      @driver.Dialect::Postgres =>
        apply_postgres_table_evolution_in_tx(
          storage,
          tx,
          previous_manifest,
          pre_catalog,
          tname,
          table_ops,
          readd_checks=false,
        )
      @driver.Dialect::Sqlite => {
        run_sqlite_promotion_prechecks_with_query(
          storage.dialect,
          tname,
          table_ops,
          async fn(sql, params) -> Array[@driver.SqlRow] raise MigrationError {
            tx.query(sql, params) catch {
              err => raise MigrationError::Driver(err)
            }
          },
        )
        rebuild_sqlite_table_in_tx(
          storage, tx, previous_manifest, schema_plan, tname,
        )
      }
    }
  }
}
