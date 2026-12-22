///|
/// A computation as the schema's binding declares it: the id under which its
/// state and its timers are kept, and the target it writes.
#derive(Eq, Debug)
pub(all) struct ComputationOwner {
  id : String
  target : ComputationTarget
}

///|
/// The id a binding declares for its computation: the explicit one, or the
/// default name of the target.
pub fn declared_computation_id(binding : @core.ComputationBinding) -> String {
  if binding.id != binding.target.canonical_key() {
    return binding.id
  }
  match binding.target {
    Global(name) => "global:" + name
    Entity(name) => "entity:" + name
    Relation(name) => "relation:" + name
    Property(record~, property~) => record + "." + property
    Properties(..) => binding.id
  }
}

///|
pub fn ComputationOwner::of_binding(
  binding : @core.ComputationBinding,
) -> ComputationOwner {
  {
    id: declared_computation_id(binding),
    target: ComputationTarget::of_binding_target(binding.target),
  }
}

///|
/// The computation of a handle `ComputationRegistry::resolve_schema_handles`
/// gave, whose id and target are the pinned ones.
pub fn ComputationOwner::of_handle(
  handle : &ComputationHandle,
) -> ComputationOwner {
  { id: handle.id(), target: handle.target().owned_copy(), }
}

///|
/// The computation whose binding declares exactly the sequence `sequence`.
pub fn ComputationOwner::of_sequence(
  schema : @core.Schema,
  sequence : @core.ScopedSequenceSpec,
) -> ComputationOwner? {
  for binding in schema.resolved_bindings() {
    if binding.spec is ScopedSequence(spec) && spec == sequence {
      return Some(ComputationOwner::of_binding(binding))
    }
  }
  None
}

///|
/// A copy that shares no mutable array with the value it was made from.
fn ComputationOwner::owned_copy(self : ComputationOwner) -> ComputationOwner {
  { id: self.id, target: self.target.owned_copy(), }
}

///|
/// The sequence the binding of `owner` declares, if it declares one.
fn sequence_of_owner(
  schema : @core.Schema,
  owner : ComputationOwner,
) -> @core.ScopedSequenceSpec? {
  let key = owner.target.source_key()
  for binding in schema.resolved_bindings() {
    if binding.spec is ScopedSequence(spec) &&
      binding.target.canonical_key() == key &&
      declared_computation_id(binding) == owner.id {
      return Some(spec)
    }
  }
  None
}

///|
/// Whose name the state of kind `family` of a computation is kept under: the
/// id of the computation or, for the counters of a sequence, the name of the
/// sequence its binding declares. `None` when it may keep no such state.
fn state_namespace_owner(
  schema : @core.Schema,
  owner : ComputationOwner?,
  family : @storage.InternalStateFamily,
) -> String? {
  guard owner is Some(owner) else { return None }
  match family {
    SequenceCounter => sequence_of_owner(schema, owner).map(spec => spec.name)
    _ => Some(owner.id)
  }
}

///|
fn forbidden_state(family : @storage.InternalStateFamily) -> RuntimeError {
  RuntimeError::DerivedFieldWriteForbidden(
    entity=real_dictionary_table_name,
    field=@storage.internal_state_namespace(family, ""),
  )
}

///|
fn forbidden_timer(record_name : String) -> RuntimeError {
  RuntimeError::DerivedFieldWriteForbidden(
    entity="_ScheduledTrigger_",
    field=record_name,
  )
}

///|
/// What a write made for a computation asks for: the parts of it that the
/// computation, or the code calling for it, chose. The rows a storage method
/// changes on its own account (cascades, view membership, column defaults, the
/// initial state of a state machine) follow from the schema and are not part of
/// a request.
#derive(Eq, Debug)
pub(all) enum ComputationWriteRequest {
  /// Rows of `entity` are created, updated, created or updated by key, or
  /// deleted. `columns` are the columns given, key columns included.
  EntityRows(entity~ : String, columns~ : Array[String])
  /// Links of `relation` are created, updated or deleted.
  RelationLinks(relation~ : String, columns~ : Array[String])
  /// `columns` of an existing row of `record`, an entity or a relation, are
  /// written. Deleting the row is the write of its hard-deletion property.
  RecordColumns(record~ : String, columns~ : Array[String])
  /// A row of `entity`, the host of a grouped aggregate, is created if none
  /// has the given values of `key_columns`; the new row gets `columns`.
  GroupHost(
    entity~ : String,
    key_columns~ : Array[String],
    columns~ : Array[String],
  )
  /// The dictionary entry `key` is written.
  GlobalValue(key~ : String)
  /// State of kind `family` is read, locked, written or deleted. Whose state
  /// is not asked for: it is that of the computation.
  InternalState(family~ : @storage.InternalStateFamily)
  /// A timer of the computation is set or cancelled, for the row `host_id` of
  /// the record it is on or, without one, for the computation as a whole.
  Timer(host_id~ : String?)
  /// The runtime writes `columns` of a row of `entity` for the external
  /// process `process`. No computation makes this write.
  ProcessFence(process~ : String, entity~ : String, columns~ : Array[String])
}

///|
/// Decides whether a write made for a computation is one the compiled schema
/// binds it to; every such write, and every access to the state computations
/// keep, goes through this decision before the storage layer is called. Raises
/// `RuntimeError::DerivedFieldWriteForbidden` when it is not, and
/// `StorageError::UnknownProperty` for a column the record does not have.
///
/// `owner` is the computation, as pinned from the schema's binding when its
/// handle was resolved; `None` when no computation is running. What it may write
/// is derived here and nowhere else:
///
/// - `Entity(X)` / `Relation(X)`: the rows of `X`, and of their columns those no
///   other declaration owns (`Schema::is_derived_field`), except a sequence
///   column that takes manual values, and no foreign key of a relation. A
///   relation is a target of its own, wherever its foreign key is stored.
/// - `Property` / `Properties`: the columns of the target. A `Property` whose
///   binding declares `auto_create_host` may also create a row of the entity it
///   is on, by the host columns of the binding's `KeyEquiJoin` and with those
///   columns only, unless another declaration owns one of them: the column
///   itself, or the relation whose foreign key it is.
/// - `Global(key)`: that dictionary entry.
/// - every computation: its own state. The counters of a sequence belong to the
///   computation whose binding declares the sequence.
/// - every computation: its own timers, for a row of the record it is on; one on
///   a `Global` has no row, one on a `Property` or `Properties` always one.
/// - no computation: the attempt fence of a declared external process, on the
///   entity that process is declared on.
pub fn authorize_computation_write(
  _cap : @kernel.Cap,
  schema~ : @core.Schema,
  table_map~ : @storage.EntityToTableMap,
  owner~ : ComputationOwner?,
  request~ : ComputationWriteRequest,
) -> Unit raise RuntimeError {
  let refuse = fn(entity : String, field : String) -> Unit raise RuntimeError {
    raise RuntimeError::DerivedFieldWriteForbidden(entity~, field~)
  }
  let unknown = fn(
    entity : String,
    property : String,
  ) -> Unit raise RuntimeError {
    raise RuntimeError::Storage(
      @storage.StorageError::UnknownProperty(entity~, property~),
    )
  }
  let owned_by_other = fn(record : String, column : String) -> Bool {
    schema.is_derived_field(record, column) &&
    !schema.accepts_manual_value(record, column)
  }
  let entity_table = fn(entity : String) -> String {
    match table_map.get_merged_entity_input(entity) {
      Some(input) => input.physical_base_name
      None => entity
    }
  }
  // An input of a merged record shares its table with the other inputs; their
  // columns are not its columns.
  let entity_column = fn(
    entity : String,
    column : String,
  ) -> @storage.ColumnMapping? {
    match table_map.get_merged_entity_input(entity) {
      Some(input) if !input.writable_properties.contains(column) => None
      _ =>
        table_map
        .get_entity(entity_table(entity))
        .bind(fn(mapping) { mapping.column_by_property.get(column) })
    }
  }
  let relation_has = fn(relation : String, column : String) -> Bool {
    match table_map.get_merged_relation_input(relation) {
      Some(input) => input.writable_properties.contains(column)
      None =>
        match table_map.get_relation(relation) {
          Some(mapping) => mapping.column_by_property.contains(column)
          None => false
        }
    }
  }
  match (request, owner.map(fn(o) { o.target })) {
    (EntityRows(entity~, columns~), Some(ComputationTarget::Entity(owned))) if entity ==
      owned =>
      for column in columns {
        match entity_column(entity, column) {
          None => unknown(entity, column)
          Some(mapping) =>
            if mapping.is_foreign_key || owned_by_other(entity, column) {
              refuse(entity, column)
            }
        }
      }
    (
      RelationLinks(relation~, columns~),
      Some(ComputationTarget::Relation(owned)),
    ) if relation == owned =>
      for column in columns {
        if !relation_has(relation, column) {
          unknown(relation, column)
        }
        if owned_by_other(relation, column) {
          refuse(relation, column)
        }
      }
    (RecordColumns(record~, columns~), target) => {
      let owned = match target {
        Some(ComputationTarget::Property(entity~, property~)) if entity ==
          record => [property]
        Some(ComputationTarget::Properties(record=owned_record, properties~)) if owned_record ==
          record => properties
        _ => []
      }
      if columns.is_empty() {
        refuse(record, "*")
      }
      for column in columns {
        if !owned.contains(column) {
          refuse(record, column)
        }
      }
    }
    (
      GroupHost(entity~, key_columns~, columns~),
      Some(ComputationTarget::Property(entity=owned, ..) as target),
    ) if entity == owned => {
      let key = target.source_key()
      let mut host_columns : Array[String] = []
      for binding in schema.resolved_bindings() {
        if binding.auto_create_host && binding.target.canonical_key() == key {
          let spec_join_key = match binding.spec {
            Min(spec) => spec.join_key
            Max(spec) => spec.join_key
            LatestBy(spec) => spec.join_key
            _ => None
          }
          let join_key = if spec_join_key is Some(_) {
            spec_join_key
          } else {
            binding.join_key
          }
          if join_key is Some(@core.JoinKeySpec::KeyEquiJoin(pairs~)) {
            host_columns = pairs.map(fn(pair) { pair.host_property })
          }
        }
      }
      if host_columns.is_empty() {
        refuse(entity, "*")
      }
      for given in [key_columns, columns] {
        for column in given {
          if !host_columns.contains(column) {
            refuse(entity, column)
          }
        }
        for column in host_columns {
          if !given.contains(column) {
            refuse(entity, column)
          }
        }
      }
      for column in host_columns {
        let foreign_key = match entity_column(entity, column) {
          Some(mapping) => mapping.is_foreign_key
          None => false
        }
        let mut relation_owned_by_other = foreign_key
        if foreign_key {
          for name, relation in table_map.relations {
            if relation.layout
              is @storage.RelationLayout::InlineForeignKey(
                host_entity~,
                fk_property~,
                ..
              ) &&
              host_entity == entity_table(entity) &&
              fk_property == column {
              relation_owned_by_other = schema.find_relation(name) is None ||
                schema.is_derived_relation(name)
            }
          }
        }
        if relation_owned_by_other || owned_by_other(entity, column) {
          refuse(entity, column)
        }
      }
    }
    (GlobalValue(key~), Some(ComputationTarget::Global(owned))) if key == owned =>
      ()
    (InternalState(family~), _) =>
      if state_namespace_owner(schema, owner, family) is None {
        raise forbidden_state(family)
      }
    (Timer(host_id=None), Some(Global(_) | Entity(_) | Relation(_)))
    | (
      Timer(host_id=Some(_)),
      Some(Entity(_) | Relation(_) | Property(..) | Properties(..)),
    ) => ()
    (ProcessFence(process~, entity~, columns~), None) => {
      let mut declared = false
      for spec in schema.external_processes {
        if spec.name == process {
          declared = spec.host_entity == entity &&
            columns == [spec.attempt_fence_property]
        }
      }
      if !declared {
        refuse(process, "attempt_fence")
      }
    }
    (EntityRows(entity~, ..), _) | (GroupHost(entity~, ..), _) =>
      refuse(entity, "*")
    (RelationLinks(relation~, ..), _) => refuse(relation, "*")
    (GlobalValue(key~), _) => refuse(real_dictionary_table_name, key)
    (Timer(..), target) =>
      raise forbidden_timer(target.map_or("*", t => t.record_name()))
    (ProcessFence(process~, ..), _) => refuse(process, "attempt_fence")
  }
}

///|
/// The error to raise when `err` stopped a write the framework was making for
/// what the computation `computation` returned: rows, links, a patch or a
/// value. A column or an entry the computation may not write, or a column the
/// record does not have, is then the failure of that computation and not of
/// whoever caused it to run, whose own write named only columns it may write.
/// Any other error is given back as it is.
///
/// This is the only place that says so. A computation that asks for the write
/// itself, through a method of its context, gets the refusal of
/// `authorize_computation_write` unchanged.
pub fn output_write_error(
  computation : String,
  err : RuntimeError,
) -> RuntimeError {
  let failed = fn(what : String, property : String, record : String) {
    RuntimeError::ComputationFailed(
      computation~,
      message="output attempted to write \{what} property '\{property}' on '\{record}'",
    )
  }
  match err {
    RuntimeError::DerivedFieldWriteForbidden(entity~, field~) =>
      failed("unowned", field, entity)
    RuntimeError::Storage(
      @storage.StorageError::UnknownProperty(entity~, property~),
    ) => failed("unknown", property, entity)
    _ => err
  }
}

///|
/// Applies `authorize_computation_write` to a write of the computation this
/// context runs for.
fn ComputationContext::authorize_write(
  self : ComputationContext,
  request : ComputationWriteRequest,
) -> Unit raise RuntimeError {
  authorize_computation_write(
    @kernel.Cap::mint(),
    schema=self.storage.schema,
    table_map=self.storage.table_map,
    owner=self.active_owner,
    request~,
  )
}

///|
/// The columns of `fields`.
fn given_columns(fields : Map[String, @driver.SqlValue]) -> Array[String] {
  fields.keys().collect()
}
