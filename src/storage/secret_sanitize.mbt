///|
/// Canonical replacement token used when scrubbing `@sensitivity(Secret)` values
/// from external error contexts and serialized caches (`D-09`, `C03-06`).
pub let redacted_secret_placeholder : String = "[REDACTED]"

///|
/// Scrubs all non-empty plaintext secret strings in `secret_values` from `text`,
/// replacing longest matches first so substring secrets never leave partial tails (`D-09`, `C03-06`).
pub fn sanitize_secret_text(
  text : String,
  secret_values : Array[String],
) -> String {
  if text.length() == 0 || secret_values.length() == 0 {
    return text
  }
  let uniq : Array[String] = []
  let seen : Map[String, Bool] = Map([])
  for raw in secret_values {
    if raw.length() > 0 && !seen.contains(raw) {
      seen.set(raw, true)
      uniq.push(raw)
    }
  }
  if uniq.length() == 0 {
    return text
  }
  uniq.sort_by(fn(a, b) {
    let len_cmp = b.length().compare(a.length())
    if len_cmp != 0 {
      len_cmp
    } else {
      a.lexical_compare(b)
    }
  })
  let mut out = text
  for secret in uniq {
    if out.contains(secret) {
      out = out.replace_all(old=secret, new=redacted_secret_placeholder)
    }
  }
  out
}

///|
/// Sanitizes all human-readable message fields in a `@driver.DriverError`,
/// scrubbing any plaintext `@sensitivity(Secret)` values (`D-09`, `C03-06`).
pub fn sanitize_driver_error(
  err : @driver.DriverError,
  secret_values : Array[String],
) -> @driver.DriverError {
  if secret_values.length() == 0 {
    return err
  }
  match err {
    @driver.DriverError::ConnectionFailed(s) =>
      @driver.DriverError::ConnectionFailed(
        sanitize_secret_text(s, secret_values),
      )
    @driver.DriverError::QueryFailed(sqlstate~, message~) =>
      @driver.DriverError::QueryFailed(
        sqlstate~,
        message=sanitize_secret_text(message, secret_values),
      )
    @driver.DriverError::UniqueViolation(constraint~, message~) =>
      @driver.DriverError::UniqueViolation(
        constraint~,
        message=sanitize_secret_text(message, secret_values),
      )
    @driver.DriverError::CheckViolation(constraint~, message~) =>
      @driver.DriverError::CheckViolation(
        constraint~,
        message=sanitize_secret_text(message, secret_values),
      )
    @driver.DriverError::ForeignKeyViolation(message~) =>
      @driver.DriverError::ForeignKeyViolation(
        message=sanitize_secret_text(message, secret_values),
      )
    @driver.DriverError::NotNullViolation(column~, message~) =>
      @driver.DriverError::NotNullViolation(
        column~,
        message=sanitize_secret_text(message, secret_values),
      )
    @driver.DriverError::RetryableConflict(sqlstate~, message~) =>
      @driver.DriverError::RetryableConflict(
        sqlstate~,
        message=sanitize_secret_text(message, secret_values),
      )
    @driver.DriverError::TransactionCapability(s) =>
      @driver.DriverError::TransactionCapability(
        sanitize_secret_text(s, secret_values),
      )
    @driver.DriverError::Closed => @driver.DriverError::Closed
    @driver.DriverError::Unsupported(s) =>
      @driver.DriverError::Unsupported(sanitize_secret_text(s, secret_values))
  }
}

///|
/// Sanitizes all human-readable message fields in a `StorageError` (including nested
/// `DriverError` messages), scrubbing any plaintext `@sensitivity(Secret)` values (`D-09`, `C03-06`).
pub fn sanitize_storage_error(
  err : StorageError,
  secret_values : Array[String],
) -> StorageError {
  if secret_values.length() == 0 {
    return err
  }
  match err {
    StorageError::UnknownEntity(e) =>
      StorageError::UnknownEntity(sanitize_secret_text(e, secret_values))
    StorageError::UnknownProperty(entity~, property~) =>
      StorageError::UnknownProperty(
        entity=sanitize_secret_text(entity, secret_values),
        property=sanitize_secret_text(property, secret_values),
      )
    StorageError::UnknownRelation(owner~, relation~) =>
      StorageError::UnknownRelation(
        owner=sanitize_secret_text(owner, secret_values),
        relation=sanitize_secret_text(relation, secret_values),
      )
    StorageError::RecordNotFound(entity~, id~) =>
      StorageError::RecordNotFound(
        entity~,
        id=sanitize_secret_text(id, secret_values),
      )
    StorageError::UniqueConstraintViolation(
      entity~,
      constraint~,
      violation_code~,
      message~,
    ) =>
      StorageError::UniqueConstraintViolation(
        entity~,
        constraint~,
        violation_code~,
        message=sanitize_secret_text(message, secret_values),
      )
    StorageError::NonNullConstraintViolation(
      entity~,
      constraint~,
      property~,
      violation_code~,
      message~,
    ) =>
      StorageError::NonNullConstraintViolation(
        entity~,
        constraint~,
        property~,
        violation_code~,
        message=sanitize_secret_text(message, secret_values),
      )
    StorageError::CheckConstraintViolation(
      entity~,
      constraint~,
      violation_code~,
      message~,
    ) =>
      StorageError::CheckConstraintViolation(
        entity~,
        constraint~,
        violation_code~,
        message=sanitize_secret_text(message, secret_values),
      )
    StorageError::Driver(d) =>
      StorageError::Driver(sanitize_driver_error(d, secret_values))
    StorageError::InvalidRecord(s) =>
      StorageError::InvalidRecord(sanitize_secret_text(s, secret_values))
    StorageError::InvalidQuery(s) =>
      StorageError::InvalidQuery(sanitize_secret_text(s, secret_values))
    StorageError::Unsupported(s) =>
      StorageError::Unsupported(sanitize_secret_text(s, secret_values))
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
