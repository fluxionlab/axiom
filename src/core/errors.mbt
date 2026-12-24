///|
/// Structured declaration and schema validation errors.
#derive(Eq, Debug)
pub(all) suberror SchemaError {
  InvalidIdentifier(kind~ : String, name~ : String, detail~ : String)
  DuplicateName(kind~ : String, name~ : String)
  UnknownReference(
    owner_kind~ : String,
    owner_name~ : String,
    ref_kind~ : String,
    ref_name~ : String,
  )
  InvalidCardinality(relation~ : String, detail~ : String)
  ConflictingDeclaration(kind~ : String, name~ : String, detail~ : String)
  InvalidConstraint(owner~ : String, constraint~ : String, detail~ : String)
  InvalidIdentity(entity~ : String, detail~ : String)
  InvalidRetention(entity~ : String, detail~ : String)
  InvalidComputation(owner~ : String, detail~ : String)
  InvalidPropertyType(property~ : String, type_name~ : String, detail~ : String)
  InvalidInteraction(interaction~ : String, detail~ : String)
  InvalidEventSource(event_source~ : String, detail~ : String)
  DuplicateDerivedOwner(
    target~ : String,
    first_owner~ : String,
    second_owner~ : String,
  )
  CyclicDependency(cycle_path~ : Array[String], detail~ : String)
  UnprotectedInteraction(interaction~ : String, detail~ : String)
  ConflictingPersistenceAnnotation(interaction~ : String, detail~ : String)
  ConflictingReadConsistencyAnnotation(interaction~ : String, detail~ : String)
  InvalidExternalProcess(process~ : String, detail~ : String)
  InvalidIndex(owner~ : String, index~ : String, detail~ : String)
  InvalidOutbox(outbox~ : String, detail~ : String)
  InvalidScheduledTrigger(trigger~ : String, detail~ : String)
  /// `part` of `owner` has more than `limit` conditions or expressions nested in
  /// one another. The terms of one `And` or one `Or` are on one level, however many.
  NestedTooDeep(owner~ : String, part~ : String, limit~ : Int32)
}

///|
/// Checks whether `name` is a valid SQL-safe concept identifier (`[A-Za-z_][A-Za-z0-9_]*`).
pub fn is_valid_identifier(name : String) -> Bool {
  if name.length() == 0 {
    return false
  }
  let chars = name.to_array()
  let first = chars[0]
  let first_ok = (first >= 'a' && first <= 'z') ||
    (first >= 'A' && first <= 'Z') ||
    first == '_'
  if !first_ok {
    return false
  }
  for i = 1; i < chars.length(); i = i + 1 {
    let c = chars[i]
    let ok = (c >= 'a' && c <= 'z') ||
      (c >= 'A' && c <= 'Z') ||
      (c >= '0' && c <= '9') ||
      c == '_'
    if !ok {
      return false
    }
  }
  true
}

///|
/// Checks whether `name` is either a valid SQL-safe identifier (`ident`) or a
/// single-colon namespaced identifier (`ident:ident`, e.g. `<namespace>:<interactionName>`).
pub fn is_valid_namespaced_identifier(name : String) -> Bool {
  if !name.contains(":") {
    return is_valid_identifier(name)
  }
  let parts : Array[String] = []
  for seg in name.split(":") {
    parts.push(seg.to_owned())
  }
  if parts.length() != 2 {
    return false
  }
  is_valid_identifier(parts[0]) && is_valid_identifier(parts[1])
}

///|
/// Checks whether `path` is a dot-separated sequence of valid identifiers (e.g. `payload.postId`).
pub fn is_valid_dotted_path(path : String) -> Bool {
  if path.length() == 0 {
    return false
  }
  for part in path.split(".") {
    let seg = part.to_owned()
    if !is_valid_identifier(seg) {
      return false
    }
  }
  true
}

///|
fn assert_valid_identifier(
  kind : String,
  name : String,
) -> Unit raise SchemaError {
  if !is_valid_identifier(name) {
    raise SchemaError::InvalidIdentifier(
      kind~,
      name~,
      detail="identifier must match [A-Za-z_][A-Za-z0-9_]*",
    )
  }
}

///|
fn assert_valid_namespaced_identifier(
  kind : String,
  name : String,
) -> Unit raise SchemaError {
  if !is_valid_namespaced_identifier(name) {
    raise SchemaError::InvalidIdentifier(
      kind~,
      name~,
      detail="identifier must match [A-Za-z_][A-Za-z0-9_]* or <namespace>:<name>",
    )
  }
}
