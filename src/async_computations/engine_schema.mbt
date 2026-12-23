///|
/// Whether a schema is known to say what the controllers' schemas say.
priv enum SchemaStanding {
  /// Not compared with the schema of any controller yet.
  Unchecked
  /// Every controller it was compared with declares the same.
  Same
  /// A controller it was compared with declares something else. This is final:
  /// who is asked is not told which controller it is for, so that it has no way
  /// to be right for one of them only.
  Different
}

///|
/// The declarations an engine writes and scrubs by. They must be those of the
/// controller it works for: another schema means rows nobody declared, fences
/// that go back, and secrets that stay in a payload. So the schema can only be
/// had from here through a method that refuses when that has not been
/// established.
///
/// There are two questions, with answers of their own. A hook that is given a
/// transaction runs for a controller it is registered at, so `registered`
/// decides, which only registering changes: attaching the engine somewhere else
/// neither permits nor forbids anything here. A method that is given no
/// controller at all may be meant for any the engine was given to, in whichever
/// way: there `given` decides.
///
/// The engine is given a controller's schema, never the controller (native has
/// no cycle collector). Once compared, it keeps the controller's own schema
/// value, so that the two cannot come apart later and the next comparison costs
/// nothing.
priv struct EngineSchema {
  engine : String
  mut schema : @core.Schema
  table_map : @storage.EntityToTableMap
  /// Compared with the controllers this very engine value is a hook of.
  mut registered : SchemaStanding
  /// Compared with those, and with the controllers it was attached to, whose
  /// hook is an engine value of its own.
  mut given : SchemaStanding
}

///|
fn EngineSchema::new(engine : String, schema : @core.Schema) -> EngineSchema {
  {
    engine,
    schema,
    table_map: @storage.EntityToTableMap::from_schema(schema),
    registered: Unchecked,
    given: Unchecked,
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
/// Compares with the schema of one controller.
fn EngineSchema::against(
  self : EngineSchema,
  controllers : @core.Schema,
) -> SchemaStanding {
  if same_declarations(self.schema, controllers) {
    self.schema = controllers
    Same
  } else {
    Different
  }
}

///|
/// The standing after one more comparison.
fn SchemaStanding::then(
  self : SchemaStanding,
  next : SchemaStanding,
) -> SchemaStanding {
  if self is Different {
    self
  } else {
    next
  }
}

///|
/// The engine has become a hook of the controller that has this schema.
fn EngineSchema::registered_at(
  self : EngineSchema,
  controllers : @core.Schema,
) -> Unit {
  let standing = self.against(controllers)
  self.registered = self.registered.then(standing)
  self.given = self.given.then(standing)
}

///|
/// The same declarations as compared with one controller alone, whatever other
/// controllers `self` has been compared with. They are not registered anywhere.
fn EngineSchema::bound_to(
  self : EngineSchema,
  controllers : @core.Schema,
) -> EngineSchema {
  let bound = { ..self, registered: Unchecked, given: Unchecked, }
  bound.given = bound.against(controllers)
  bound
}

///|
/// `bound_to` for a controller the engine is attached to. The engine itself is
/// compared as well, for its methods that are given no controller. It is not
/// registered: what is returned will be.
fn EngineSchema::attached_to(
  self : EngineSchema,
  controllers : @core.Schema,
) -> EngineSchema {
  self.given = self.given.then(self.against(controllers))
  self.bound_to(controllers)
}

///|
/// Why the engine must not write, if it must not.
fn EngineSchema::refusal(
  self : EngineSchema,
  standing : SchemaStanding,
) -> String? {
  match standing {
    Same => None
    Unchecked =>
      Some(
        "\{self.engine} has not been compared with the schema of a controller, so it is not known to go by the right declarations: `attach` it to its controller first",
      )
    Different =>
      Some(
        "\{self.engine} was built from another schema than the one of a controller it was given to, and would write by declarations that controller does not have. It cannot tell its controllers apart, so it is refused at each of them: give every controller an engine built from its own `controller.schema`, by `attach`",
      )
  }
}

///|
/// The declarations to go by, for a hook that is given only a transaction.
/// Refuses unless every controller the engine is registered at has the same.
fn EngineSchema::declared(
  self : EngineSchema,
) -> (@core.Schema, @storage.EntityToTableMap) raise @runtime.RuntimeError {
  match self.refusal(self.registered) {
    Some(message) => raise @runtime.RuntimeError::Unsupported(message)
    None => (self.schema, self.table_map)
  }
}

///|
/// The declarations to go by, for a hook that can see the schema of the
/// controller at hand: they must be the same as those. An engine can be called
/// here by whoever holds it, so that it need not be registered, but one that no
/// controller was given is not accepted.
fn EngineSchema::declared_for(
  self : EngineSchema,
  controllers : @core.Schema,
) -> (@core.Schema, @storage.EntityToTableMap) raise @runtime.RuntimeError {
  let standing = match (self.registered, self.given) {
    (Different, _) => Different
    (_, Unchecked) => Unchecked
    _ => self.against(controllers)
  }
  match self.refusal(standing) {
    Some(message) => raise @runtime.RuntimeError::Unsupported(message)
    None => (self.schema, self.table_map)
  }
}

///|
/// The declarations to go by, for the methods of an engine that are not hooks.
/// Refuses unless every controller the engine was given to has the same.
fn EngineSchema::require(
  self : EngineSchema,
) -> (@core.Schema, @storage.EntityToTableMap) raise AsyncError {
  match self.refusal(self.given) {
    Some(message) => raise AsyncError::InvalidConfiguration(message)
    None => (self.schema, self.table_map)
  }
}
