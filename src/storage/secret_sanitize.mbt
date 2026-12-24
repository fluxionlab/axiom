///|
/// Canonical replacement token used when scrubbing `@sensitivity(Secret)` values
/// from external error contexts and serialized caches.
pub let redacted_secret_placeholder : String = @secret_values.placeholder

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
  @secret_values.SecretValues::listed(secret_values).redact(text)
}

///|
/// The text of an error as it leaves the framework: without the values in
/// `secret_values`, and with U+FFFD for each half of a surrogate pair. An error
/// quotes ids and names as they were given; it is then written to a log or to
/// the database, neither of which holds such a half, and encoding one ends a
/// native process.
fn redact_error_text(
  text : String,
  secrets : @secret_values.SecretValues,
) -> String {
  @text.without_half_pairs(secrets.redact(text))
}

///|
/// Takes the texts in `secret_values` out of all human-readable message fields of a
/// `@driver.DriverError`.
pub fn sanitize_driver_error(
  err : @driver.DriverError,
  secret_values : Array[String],
) -> @driver.DriverError {
  redact_driver_error(err, @secret_values.SecretValues::listed(secret_values))
}

///|
/// Applies `redact_error_text` to all human-readable message fields in a
/// `@driver.DriverError`.
pub fn redact_driver_error(
  err : @driver.DriverError,
  secrets : @secret_values.SecretValues,
) -> @driver.DriverError {
  let s = fn(text : String) { redact_error_text(text, secrets) }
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
/// Takes the texts in `secret_values` out of all human-readable message fields of a
/// `StorageError` (including nested `DriverError` messages).
pub fn sanitize_storage_error(
  err : StorageError,
  secret_values : Array[String],
) -> StorageError {
  redact_storage_error(err, @secret_values.SecretValues::listed(secret_values))
}

///|
/// Applies `redact_error_text` to all human-readable message fields in a
/// `StorageError` (including nested `DriverError` messages).
pub fn redact_storage_error(
  err : StorageError,
  secrets : @secret_values.SecretValues,
) -> StorageError {
  let s = fn(text : String) { redact_error_text(text, secrets) }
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
      StorageError::Driver(redact_driver_error(d, secrets))
    StorageError::OlderInternalState(key~, message~) =>
      StorageError::OlderInternalState(key=s(key), message=whole(message))
    StorageError::InvalidRecord(m) => StorageError::InvalidRecord(s(m))
    StorageError::InvalidQuery(m) => StorageError::InvalidQuery(s(m))
    StorageError::Unsupported(m) => StorageError::Unsupported(s(m))
  }
}

///|
fn ERStorage::collect_record_secret_values(
  self : ERStorage,
  record_name : String,
  fields : Map[String, @driver.SqlValue],
) -> @secret_values.SecretValues {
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
  let out = @secret_values.SecretValues::new()
  if secret_cols.is_empty() {
    return out
  }
  fields.each(fn(k, v) { if secret_cols.contains(k) { out.add(v) } })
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
  redact_storage_error(err, secrets)
}

///|
fn ERStorage::collect_all_schema_secret_values_in_write(
  self : ERStorage,
  input : WriteWithRelations,
) -> @secret_values.SecretValues {
  let secret_cols : Map[String, Bool] = Map([])
  for rp in self.schema.plan().record_plans {
    for col in rp.redacted_secret_columns {
      secret_cols.set(col, true)
    }
  }
  let out = @secret_values.SecretValues::new()
  if secret_cols.is_empty() {
    return out
  }
  let collect_map = fn(m : Map[String, @driver.SqlValue]) -> Unit {
    m.each(fn(k, v) { if secret_cols.contains(k) { out.add(v) } })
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
  redact_storage_error(err, secrets)
}
