///|
/// Whether an engine may go by the schema it was built from.
priv enum SchemaStanding {
  /// Not compared with the schema of any controller yet.
  Unchecked
  /// The controller's schema declares the same.
  Same
  /// A controller it was compared with declares something else. This is final:
  /// a hook is not told which controller it runs for, so an engine that serves
  /// two of them has no way to be right for one only.
  Different
}

///|
/// The declarations an engine writes and scrubs by. They must be those of the
/// controller it works for: another schema means rows nobody declared, fences
/// that go back, and secrets that stay in a payload. So the schema can only be
/// had from here through a method that refuses when that has not been
/// established.
///
/// The engine is given a controller's schema, never the controller (native has
/// no cycle collector). Once compared, it keeps the controller's own schema
/// value, so that the two cannot come apart later and the next comparison costs
/// nothing.
priv struct EngineSchema {
  engine : String
  mut schema : @core.Schema
  table_map : @storage.EntityToTableMap
  mut standing : SchemaStanding
}

///|
fn EngineSchema::new(engine : String, schema : @core.Schema) -> EngineSchema {
  {
    engine,
    schema,
    table_map: @storage.EntityToTableMap::from_schema(schema),
    standing: Unchecked,
  }
}

///|
/// Everything a schema says, in one text.
fn written_out(schema : @core.Schema) -> String {
  @debug.render(Debug::to_repr(schema), max_depth=0x7fffffff)
}

///|
/// Whether the two schemas say the same in every detail. Any difference counts,
/// also one that may have no effect: which ones have none is not decided here.
///
/// Not `==`: on a `Json` number it does not compare how the number was written,
/// and a condition on a decimal column goes by exactly that. Being one and the
/// same value is only the short way to the same answer.
fn same_declarations(a : @core.Schema, b : @core.Schema) -> Bool {
  physical_equal(a, b) || written_out(a) == written_out(b)
}

///|
/// Compares with the schema of a controller the engine works for.
fn EngineSchema::compare(self : EngineSchema, given : @core.Schema) -> Unit {
  if self.standing is Different {
    return
  }
  if same_declarations(self.schema, given) {
    self.schema = given
    self.standing = Same
  } else {
    self.standing = Different
  }
}

///|
/// The same declarations as compared with `given` alone, whatever other
/// controllers `self` has been compared with.
fn EngineSchema::bound_to(
  self : EngineSchema,
  given : @core.Schema,
) -> EngineSchema {
  let bound = { ..self, standing: Unchecked, }
  bound.compare(given)
  bound
}

///|
/// `bound_to` for a controller the engine is attached to. The engine itself is
/// compared as well, for its methods that are given no controller.
fn EngineSchema::attached_to(
  self : EngineSchema,
  given : @core.Schema,
) -> EngineSchema {
  self.compare(given)
  self.bound_to(given)
}

///|
/// Why the engine must not write, if it must not.
fn EngineSchema::refusal(self : EngineSchema) -> String? {
  match self.standing {
    Same => None
    Unchecked =>
      Some(
        "\{self.engine} has not been compared with the schema of a controller, so it is not known to go by the right declarations: `attach` it to its controller first",
      )
    Different =>
      Some(
        "\{self.engine} was built from another schema than the one of its controller, and would write by declarations the controller does not have: build it from `controller.schema`",
      )
  }
}

///|
/// The declarations to go by. Refuses unless they are known to be the
/// controller's.
fn EngineSchema::declared(
  self : EngineSchema,
) -> (@core.Schema, @storage.EntityToTableMap) raise @runtime.RuntimeError {
  match self.refusal() {
    Some(message) => raise @runtime.RuntimeError::Unsupported(message)
    None => (self.schema, self.table_map)
  }
}

///|
/// `declared` where the schema of the controller at hand can be seen too. It is
/// compared again, for an engine registered as a hook of several controllers;
/// an engine that was not compared before is not accepted on that account.
fn EngineSchema::declared_for(
  self : EngineSchema,
  given : @core.Schema,
) -> (@core.Schema, @storage.EntityToTableMap) raise @runtime.RuntimeError {
  if self.standing is Same {
    self.compare(given)
  }
  self.declared()
}

///|
/// `declared` for the methods of an engine that are not hooks.
fn EngineSchema::require(
  self : EngineSchema,
) -> (@core.Schema, @storage.EntityToTableMap) raise AsyncError {
  match self.refusal() {
    Some(message) => raise AsyncError::InvalidConfiguration(message)
    None => (self.schema, self.table_map)
  }
}
