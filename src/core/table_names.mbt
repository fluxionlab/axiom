///|
/// The tables of the framework, and the PostgreSQL sequence of the record ids
/// (sequences share the names of tables there). They are in the database of the
/// application, so no declaration may have one of their names. The packages
/// that make them name them too; tests there check their names against these.
pub let framework_table_names : ReadOnlyArray[String] = [
  "_axiom_id_seq", interaction_event_entity_name, "_RealDictionary_", "_DispatchIdempotency_",
  "_Outbox_", "_ScheduledTrigger_", "_MigrationLock_", "_MigrationManifest_", "_MigrationOpLog_",
  "_MigrationRunState_",
]

///|
/// The beginnings of names no table of an application may have: those of the
/// framework's own transient tables, and those SQLite refuses.
let reserved_table_prefixes : ReadOnlyArray[String] = ["__axiom_", "sqlite_"]

///|
/// The reserved prefix `name` begins with, in whatever case.
pub fn reserved_table_prefix(name : String) -> String? {
  let key = table_name_key(name)
  reserved_table_prefixes.iter().find_first(prefix => key.has_prefix(prefix))
}

///|
fn utf8_width(c : Char) -> Int32 {
  let code = c.to_int()
  if code <= 0x7f {
    1
  } else if code <= 0x7ff {
    2
  } else if code <= 0xffff {
    3
  } else {
    4
  }
}

///|
/// The longest beginning of `s` that has at most `max_bytes` bytes in UTF-8.
fn utf8_prefix(s : String, max_bytes : Int32) -> String {
  let buf = StringBuilder()
  let mut bytes = 0
  for c in s {
    bytes = bytes + utf8_width(c)
    if bytes > max_bytes {
      break
    }
    buf.write_char(c)
  }
  buf.to_string()
}

///|
/// The key under which two table names are compared: names with the same key
/// may be one table in a database, names with different keys never are.
/// Identifiers are always quoted and never qualified, so two rules resolve
/// them: PostgreSQL cuts an identifier to 63 bytes, at a character boundary,
/// and keeps its case; SQLite keeps its length and ignores ASCII case. The key
/// applies both. Two names that differ only in case (one table on SQLite only)
/// or only past byte 63 (one table on PostgreSQL only) therefore count as one
/// table on both, so that a schema is good for both databases or for neither.
///
/// This is the only definition of the comparison.
pub fn table_name_key(name : String) -> String {
  let buf = StringBuilder()
  for c in utf8_prefix(name, 63) {
    buf.write_char(
      if c is ('A'..<='Z') {
        (c.to_int() + 32).unsafe_to_char()
      } else {
        c
      },
    )
  }
  buf.to_string()
}

///|
/// The physical name made of `prefix` and `body`, at most `max_bytes` bytes
/// long (PostgreSQL keeps 63). A longer one is cut, and ends with 12 digits of
/// the SHA-256 of the whole.
pub fn readable_physical_identifier(
  prefix : String,
  body : String,
  max_bytes~ : Int32 = 63,
) -> String {
  let full = if prefix == "" {
    body
  } else if body == "" {
    prefix
  } else if prefix.has_suffix("_") {
    prefix + body
  } else {
    prefix + "_" + body
  }
  if utf8_prefix(full, max_bytes) == full {
    return full
  }
  let hash = sha256_hex(full)[0:12].to_owned()
  let mut kept = utf8_prefix(full, max_bytes - 13)
  while kept.length() > 1 && kept.has_suffix("_") {
    kept = kept[0:kept.length() - 1].to_owned()
  }
  if kept == "" {
    hash
  } else {
    kept + "_" + hash
  }
}

///|
/// Refuses names that would be, or could become, one table in the database:
/// of two entities, of an entity and a relation (whose links may have a table of
/// their own), or of a declaration and the framework. The name of the framework's
/// event entity is free for the application's own declaration of it.
fn validate_table_names(schema : Schema) -> Unit raise SchemaError {
  let owners : Map[String, String] = Map([])
  for name in framework_table_names {
    owners[table_name_key(name)] = "the framework's own table '\{name}'"
  }
  let claim = fn(
    kind : String,
    name : String,
    table : String,
  ) -> Unit raise SchemaError {
    if reserved_table_prefix(table) is Some(prefix) {
      raise SchemaError::InvalidIdentifier(
        kind~,
        name~,
        detail="its table would be '\{table}', and names that begin with '\{prefix}' are kept for the framework and the database",
      )
    }
    let key = table_name_key(table)
    let owner = "\{kind} '\{name}'"
    if owners.get(key) is Some(other) {
      raise SchemaError::ConflictingDeclaration(
        kind~,
        name~,
        detail="\{owner} and \{other} would both have the table '\{table}' (names are compared without case, and by their first 63 bytes)",
      )
    }
    owners[key] = owner
  }
  for entity in schema.entities {
    if entity.name != interaction_event_entity_name {
      claim(
        "Entity",
        entity.name,
        readable_physical_identifier("", entity.name),
      )
    }
  }
  for relation in schema.relations {
    claim(
      "Relation",
      relation.name,
      readable_physical_identifier("rel", relation.name),
    )
  }
}
