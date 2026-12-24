///|
/// Canonical replacement token used when scrubbing `@sensitivity(Secret)` values
/// from external error contexts and serialized caches.
pub let redacted_secret_placeholder : String = "[REDACTED]"

///|
/// Scrubs all non-empty plaintext secret strings in `secret_values` from `text`
/// in a single pass with overlapping-interval merging:
/// - Empty strings in `secret_values` are ignored safely;
/// - Overlapping or nested secret occurrences are merged into a single `[REDACTED]`
///   token so partial tails never survive;
/// - A secret with half a surrogate pair is found, too, in the form an error has it
///   in once `sanitize_storage_error` or the like has gone over its text;
/// - Replacement text (`[REDACTED]`) is never re-scanned, preventing placeholder
///   corruption when another secret is a substring of `[REDACTED]`.
pub fn sanitize_secret_text(
  text : String,
  secret_values : Array[String],
) -> String {
  let tlen = text.length()
  if tlen == 0 || secret_values.length() == 0 {
    return text
  }
  let uniq : Array[String] = []
  let seen : Map[String, Bool] = Map([])
  for given in secret_values {
    for raw in [given, @text.without_half_pairs(given)] {
      if raw.length() > 0 && !seen.contains(raw) {
        seen.set(raw, true)
        uniq.push(raw)
      }
    }
  }
  if uniq.length() == 0 {
    return text
  }
  let intervals : Array[(Int32, Int32)] = []
  for secret in uniq {
    let slen = secret.length()
    if slen > tlen {
      continue
    }
    let first_cu = secret.code_unit_at(0)
    let mut i = 0
    while i + slen <= tlen {
      if text.code_unit_at(i) == first_cu {
        let mut matched = true
        for j = 1; j < slen; j = j + 1 {
          if text.code_unit_at(i + j) != secret.code_unit_at(j) {
            matched = false
            break
          }
        }
        if matched {
          intervals.push((i, i + slen))
        }
      }
      i = i + 1
    }
  }
  if intervals.length() == 0 {
    return text
  }
  intervals.sort_by(fn(a, b) {
    let scmp = a.0.compare(b.0)
    if scmp != 0 {
      scmp
    } else {
      b.1.compare(a.1)
    }
  })
  let merged : Array[(Int32, Int32)] = []
  for iv in intervals {
    if merged.length() == 0 {
      merged.push(iv)
    } else {
      let last_idx = merged.length() - 1
      let last = merged[last_idx]
      if iv.0 < last.1 {
        let new_end = if iv.1 > last.1 { iv.1 } else { last.1 }
        merged[last_idx] = (last.0, new_end)
      } else {
        merged.push(iv)
      }
    }
  }
  let buf = StringBuilder()
  let mut cursor = 0
  for iv in merged {
    if iv.0 > cursor {
      buf.write_substring(text, cursor, iv.0 - cursor)
    }
    buf.write_string(redacted_secret_placeholder)
    cursor = iv.1
  }
  if cursor < tlen {
    buf.write_substring(text, cursor, tlen - cursor)
  }
  buf.to_string()
}

///|
/// The text of an error as it leaves the framework: without the values in
/// `secret_values`, and with U+FFFD for each half of a surrogate pair. An error
/// quotes ids and names as they were given; it is then written to a log or to
/// the database, neither of which holds such a half, and encoding one ends a
/// native process.
fn sanitize_error_text(text : String, secret_values : Array[String]) -> String {
  @text.without_half_pairs(sanitize_secret_text(text, secret_values))
}

///|
/// Applies `sanitize_error_text` to all human-readable message fields in a
/// `@driver.DriverError`.
pub fn sanitize_driver_error(
  err : @driver.DriverError,
  secret_values : Array[String],
) -> @driver.DriverError {
  let s = fn(text : String) { sanitize_error_text(text, secret_values) }
  let whole = @text.without_half_pairs
  match err {
    @driver.DriverError::ConnectionFailed(m) =>
      @driver.DriverError::ConnectionFailed(s(m))
    @driver.DriverError::QueryFailed(sqlstate~, message~) =>
      @driver.DriverError::QueryFailed(
        sqlstate=sqlstate.map(whole),
        message=s(message),
      )
    @driver.DriverError::UniqueViolation(constraint~, message~) =>
      @driver.DriverError::UniqueViolation(
        constraint=constraint.map(whole),
        message=s(message),
      )
    @driver.DriverError::CheckViolation(constraint~, message~) =>
      @driver.DriverError::CheckViolation(
        constraint=constraint.map(whole),
        message=s(message),
      )
    @driver.DriverError::ForeignKeyViolation(message~) =>
      @driver.DriverError::ForeignKeyViolation(message=s(message))
    @driver.DriverError::NotNullViolation(column~, message~) =>
      @driver.DriverError::NotNullViolation(
        column=column.map(whole),
        message=s(message),
      )
    @driver.DriverError::RetryableConflict(sqlstate~, message~) =>
      @driver.DriverError::RetryableConflict(
        sqlstate=sqlstate.map(whole),
        message=s(message),
      )
    @driver.DriverError::ConnectionBusy(m) =>
      @driver.DriverError::ConnectionBusy(s(m))
    @driver.DriverError::TransactionCapability(m) =>
      @driver.DriverError::TransactionCapability(s(m))
    @driver.DriverError::Closed => @driver.DriverError::Closed
    @driver.DriverError::Unsupported(m) =>
      @driver.DriverError::Unsupported(s(m))
  }
}

///|
/// Applies `sanitize_error_text` to all human-readable message fields in a
/// `StorageError` (including nested `DriverError` messages).
pub fn sanitize_storage_error(
  err : StorageError,
  secret_values : Array[String],
) -> StorageError {
  let s = fn(text : String) { sanitize_error_text(text, secret_values) }
  let whole = @text.without_half_pairs
  match err {
    StorageError::UnknownEntity(e) => StorageError::UnknownEntity(s(e))
    StorageError::UnknownProperty(entity~, property~) =>
      StorageError::UnknownProperty(entity=s(entity), property=s(property))
    StorageError::UnknownRelation(owner~, relation~) =>
      StorageError::UnknownRelation(owner=s(owner), relation=s(relation))
    StorageError::RecordNotFound(entity~, id~) =>
      StorageError::RecordNotFound(entity=whole(entity), id=s(id))
    StorageError::UniqueConstraintViolation(
      entity~,
      constraint~,
      violation_code~,
      message~,
    ) =>
      StorageError::UniqueConstraintViolation(
        entity=whole(entity),
        constraint=whole(constraint),
        violation_code=violation_code.map(whole),
        message=s(message),
      )
    StorageError::NonNullConstraintViolation(
      entity~,
      constraint~,
      property~,
      violation_code~,
      message~,
    ) =>
      StorageError::NonNullConstraintViolation(
        entity=whole(entity),
        constraint=whole(constraint),
        property=whole(property),
        violation_code=violation_code.map(whole),
        message=s(message),
      )
    StorageError::CheckConstraintViolation(
      entity~,
      constraint~,
      violation_code~,
      message~,
    ) =>
      StorageError::CheckConstraintViolation(
        entity=whole(entity),
        constraint=whole(constraint),
        violation_code=violation_code.map(whole),
        message=s(message),
      )
    StorageError::Driver(d) =>
      StorageError::Driver(sanitize_driver_error(d, secret_values))
    StorageError::OlderInternalState(key~, message~) =>
      StorageError::OlderInternalState(key=s(key), message=whole(message))
    StorageError::InvalidRecord(m) => StorageError::InvalidRecord(s(m))
    StorageError::InvalidQuery(m) => StorageError::InvalidQuery(s(m))
    StorageError::Unsupported(m) => StorageError::Unsupported(s(m))
  }
}

///|
fn append_sql_value_secret_strings(
  val : @driver.SqlValue,
  out : Array[String],
) -> Unit {
  match val {
    @driver.SqlValue::Text(s) => if s.length() > 0 { out.push(s) }
    @driver.SqlValue::Decimal(d) => {
      let s = d.to_string()
      if s.length() > 0 {
        out.push(s)
      }
    }
    _ => ()
  }
}

///|
fn ERStorage::collect_record_secret_values(
  self : ERStorage,
  record_name : String,
  fields : Map[String, @driver.SqlValue],
) -> Array[String] {
  let plan = self.schema.plan()
  let secret_cols : Map[String, Bool] = Map([])
  let add_plan = fn(name : String) -> Unit {
    match plan.find_record_plan(name) {
      Some(rp) =>
        for col in rp.redacted_secret_columns {
          secret_cols.set(col, true)
        }
      None => ()
    }
  }
  add_plan(record_name)
  let base_ent = self.table_map.resolve_base_entity_name(record_name)
  if base_ent != record_name {
    add_plan(base_ent)
  }
  let base_rel = self.table_map.resolve_base_relation_name(record_name)
  if base_rel != record_name {
    add_plan(base_rel)
  }
  let out : Array[String] = []
  if secret_cols.is_empty() {
    return out
  }
  fields.each(fn(k, v) {
    if secret_cols.contains(k) {
      append_sql_value_secret_strings(v, out)
    }
  })
  out
}

///|
fn ERStorage::sanitize_write_error(
  self : ERStorage,
  record_name : String,
  fields : Map[String, @driver.SqlValue],
  err : StorageError,
) -> StorageError {
  let secrets = self.collect_record_secret_values(record_name, fields)
  sanitize_storage_error(err, secrets)
}

///|
fn ERStorage::collect_all_schema_secret_values_in_write(
  self : ERStorage,
  input : WriteWithRelations,
) -> Array[String] {
  let secret_cols : Map[String, Bool] = Map([])
  for rp in self.schema.plan().record_plans {
    for col in rp.redacted_secret_columns {
      secret_cols.set(col, true)
    }
  }
  let out : Array[String] = []
  if secret_cols.is_empty() {
    return out
  }
  let collect_map = fn(m : Map[String, @driver.SqlValue]) -> Unit {
    m.each(fn(k, v) {
      if secret_cols.contains(k) {
        append_sql_value_secret_strings(v, out)
      }
    })
  }
  let collect_rel_ops = fn(rels : Map[String, RelationWriteOp]) -> Unit {
    rels.each(fn(_k, op) {
      match op {
        RelationWriteOp::LinkId(properties~, ..) => collect_map(properties)
        RelationWriteOp::LinkManyIds(entries) =>
          for e in entries {
            collect_map(e.1)
          }
        RelationWriteOp::CreateNested(properties~, ..) =>
          collect_map(properties)
        RelationWriteOp::CreateNestedMany(entries) =>
          for e in entries {
            collect_map(e.1)
          }
        RelationWriteOp::Unlink => ()
      }
    })
  }
  collect_map(input.fields)
  collect_rel_ops(input.relations)
  for node in input.nested_nodes {
    collect_map(node.fields)
    collect_rel_ops(node.relations)
  }
  out
}

///|
fn ERStorage::sanitize_write_with_relations_error(
  self : ERStorage,
  input : WriteWithRelations,
  err : StorageError,
) -> StorageError {
  let secrets = self.collect_all_schema_secret_values_in_write(input)
  sanitize_storage_error(err, secrets)
}
