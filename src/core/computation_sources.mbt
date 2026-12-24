// What has a computation run again, as its declaration says it. The plan, the graph of
// dependencies and the handles that subscribe at run time all go by what is here: a declaration
// that one of them read otherwise would be computed at too low an isolation, or not at all.
// Nothing here says how a relation is stored.

///|
/// One thing whose change has a computation run again.
#derive(Eq, Debug)
pub(all) enum ComputationSource {
  /// The rows of a record: one that comes or goes, and with `any_column` any change of one. Of
  /// the event rows of interactions, those of `interactions` only, or all for `None`.
  Rows(
    record~ : String,
    any_column~ : Bool,
    interactions~ : ReadOnlyArray[String]?,
  )
  /// A record that a path leads through: a row or a link of it that comes or goes.
  Passed(record~ : String)
  Column(record~ : String, column~ : String)
  Dictionary(name~ : String)
  /// The row that is computed for comes.
  OwnRow(record~ : String)
  /// A change of this kind, of one of `columns` when it names any.
  Trigger(
    record~ : String,
    kind~ : MutationEventKind,
    columns~ : ReadOnlyArray[String],
    interactions~ : ReadOnlyArray[String]?,
  )
}

///|
/// The records of a schema as a path of a declaration sees them: the columns of each, and where
/// the property of a relation leads.
#derive(Eq, Debug)
pub struct RecordShapes {
  priv columns : Map[String, Map[String, Bool]]
  /// The relation and the record at its other end, by record and property. A merged record has
  /// one for each input that has the property.
  priv links : Map[String, Map[String, Array[(String, String)]]]
  /// The records at the two ends of a relation.
  priv ends : Map[String, (String, String)]
  /// The records that are a view of another. A row of one comes and goes without being written.
  priv views : Map[String, Bool]
}

///|
/// The shapes of no record: every dotted path without an owner names its record.
pub fn RecordShapes::empty() -> RecordShapes {
  { columns: Map([]), links: Map([]), ends: Map([]), views: Map([]), }
}

///|
fn RecordShapes::new(schema : Schema, idx : SchemaIndex) -> RecordShapes {
  let shapes = RecordShapes::empty()
  for r in schema.relations {
    shapes.ends[r.name] = (r.source, r.target)
    shapes.columns[r.name] = collect_known_fields_for_record(r.name, idx)
  }
  // The event rows of interactions are there without being declared.
  shapes.columns[interaction_event_entity_name] = collect_known_fields_for_record(
    interaction_event_entity_name, idx,
  )
  for e in schema.entities {
    if e.filtered is Some(_) {
      shapes.views[e.name] = true
    }
    shapes.columns[e.name] = collect_known_fields_for_record(e.name, idx)
    let links : Map[String, Array[(String, String)]] = Map([])
    // A view has the relations of what it is a view of.
    let seen : Map[String, Bool] = Map([])
    let queue = [e.name]
    let mut head = 0
    while head < queue.length() {
      let record = queue[head]
      head = head + 1
      if seen.contains(record) {
        continue
      }
      seen[record] = true
      if idx.entity_rel_props.get(record) is Some(properties) {
        for property, name in properties {
          if idx.relation_map.get(name) is Some(r) {
            let other = if r.source == record && r.source_property == property {
              r.target
            } else {
              r.source
            }
            let to = links.get(property).unwrap_or([])
            if !to.contains((name, other)) {
              to.push((name, other))
            }
            links[property] = to
          }
        }
      }
      if idx.entity_map.get(record) is Some(entity) {
        if entity.filtered is Some(f) {
          queue.push(f.base_entity)
        }
        if entity.merged is Some(m) {
          for input in m.input_entities {
            queue.push(input)
          }
        }
      }
    }
    shapes.links[e.name] = links
  }
  shapes
}

///|
/// Whether the schema has the record `name`, the event rows of interactions among them.
pub fn RecordShapes::has_record(self : RecordShapes, name : String) -> Bool {
  self.columns.contains(name)
}

///|
/// Whether `path`, a property that a computation on `owner` depends on, names the record it is
/// of: `Record.column`. Otherwise it leads from the row that is computed for.
pub fn RecordShapes::is_qualified(
  self : RecordShapes,
  owner : String?,
  path : String,
) -> Bool {
  let segs = split_dotted_segments(path)
  guard segs.length() >= 2 else { return false }
  guard owner is Some(owner) else { return true }
  let first = segs[0]
  let of_a_link = self.ends.contains(owner) &&
    (first == "source" || first == "target" || first == "link" || first == "&")
  !of_a_link &&
  !(self.columns.get(owner) is Some(columns) && columns.contains(first)) &&
  self.columns.contains(first)
}

///|
/// The record a declared property starts from and the path from there. `None` when it starts from
/// the row computed for and there is none.
fn RecordShapes::property_start(
  self : RecordShapes,
  owner : String?,
  path : String,
) -> (String, String)? {
  if self.is_qualified(owner, path) {
    let segs = split_dotted_segments(path)
    Some((segs[0], segs[1:].to_owned().join(".")))
  } else {
    owner.map(owner => (owner, path))
  }
}

///|
/// What a path from a row of `record` leads through and to. `interactions` is what is known of
/// the event rows that are read, when `record` has such.
fn RecordShapes::walk(
  self : RecordShapes,
  record : String,
  path : String,
  out : Array[ComputationSource],
  interactions~ : ReadOnlyArray[String]? = None,
) -> Unit {
  let ends = self.ends.get(record)
  if path == "" || path == "*" {
    out.push(Rows(record~, any_column=true, interactions~))
    if ends is Some((source, target)) {
      out.push(Rows(record=source, any_column=true, interactions=None))
      out.push(Rows(record=target, any_column=true, interactions=None))
    }
    return
  }
  let mut segs = split_dotted_segments(path)
  if segs.length() > 1 &&
    (segs[0] == "record" || segs[0] == "old_record") &&
    !(self.columns.get(record) is Some(columns) && columns.contains(segs[0])) {
    segs = segs[1:].to_owned()
  }
  if ends is Some((source, target)) {
    if segs.length() > 1 && (segs[0] == "link" || segs[0] == "&") {
      segs = segs[1:].to_owned()
    }
    if segs[0] == "source" || segs[0] == "target" {
      let end = if segs[0] == "source" { source } else { target }
      if segs.length() == 1 {
        self.walk(end, "*", out)
      } else {
        out.push(Passed(record=end))
        self.walk(end, segs[1:].to_owned().join("."), out)
      }
      return
    }
  }
  out.push(Column(record~, column=segs[0]))
  let mut at = [record]
  for i = 0; i + 1 < segs.length(); i = i + 1 {
    let next : Array[String] = []
    for from in at {
      guard self.links.get(from) is Some(links) &&
        links.get(segs[i]) is Some(to) else {
        continue
      }
      for link in to {
        let (relation, other) = link
        out.push(Passed(record=relation))
        if segs[i + 1] == "&" || segs[i + 1] == "link" {
          if i + 2 < segs.length() {
            out.push(Column(record=relation, column=segs[i + 2]))
          }
          continue
        }
        out.push(Passed(record=other))
        out.push(Column(record=other, column=segs[i + 1]))
        if !next.contains(other) {
          next.push(other)
        }
      }
    }
    if next.is_empty() {
      break
    }
    at = next
  }
}

///|
fn interactions_of(match_exp : BoolExp?) -> ReadOnlyArray[String]? {
  extract_constrained_interaction_names(match_exp).map(names => {
    ReadOnlyArray::from_array(names)
  })
}

///|
/// Rows of `record` that `match_exp` tells apart, and of each what `attribute_query` names.
fn RecordShapes::read_rows(
  self : RecordShapes,
  record : String,
  attribute_query : ArrayView[String],
  match_exp : BoolExp?,
  out : Array[ComputationSource],
) -> Unit {
  let interactions = interactions_of(match_exp)
  out.push(
    Rows(
      record~,
      any_column=attr_query_is_full_projection(attribute_query),
      interactions~,
    ),
  )
  for path in attribute_query {
    self.walk(record, path, out, interactions~)
  }
  if match_exp is Some(expr) {
    for path in expr.referenced_keys() {
      self.walk(record, path, out, interactions~)
    }
  }
}

///|
/// What has a computation on `owner` run again that is declared to depend on `data_deps` and to
/// read `attribute_query` of the row it is for.
pub fn RecordShapes::sources_of_data_deps(
  self : RecordShapes,
  owner : String?,
  data_deps : ArrayView[DataDepSpec],
  attribute_query : ArrayView[String],
) -> Array[ComputationSource] {
  let out : Array[ComputationSource] = []
  if owner is Some(record) && attribute_query.length() > 0 {
    out.push(OwnRow(record~))
    for path in attribute_query {
      self.walk(record, path, out)
    }
  }
  for d in data_deps {
    match d.dep {
      DictionaryDep(dictionary_name~) =>
        out.push(Dictionary(name=dictionary_name))
      RecordDep(record_name~, attribute_query~, match_exp~) =>
        self.read_rows(record_name, attribute_query, match_exp, out)
      PropertyDep(property_path~) =>
        match self.property_start(owner, property_path) {
          Some((record, path)) => {
            if self.is_qualified(owner, property_path) {
              out.push(Passed(record~))
            } else {
              out.push(OwnRow(record~))
            }
            self.walk(record, path, out)
          }
          // With no row to start from, the path is the name of a record.
          None =>
            out.push(
              Rows(record=property_path, any_column=true, interactions=None),
            )
        }
    }
  }
  out
}

///|
/// What has an aggregate over `record` run again. The rows are those that `property` of `owner`
/// or `join_key` leads to, or all.
fn RecordShapes::sources_of_aggregate(
  self : RecordShapes,
  owner : String?,
  record : String,
  property : String?,
  join_key : JoinKeySpec?,
  match_exp : BoolExp?,
  attribute_query : ArrayView[String],
  fields : ArrayView[String],
  has_callback : Bool,
  out : Array[ComputationSource],
) -> Unit {
  let any_column = attr_query_contains_wildcard(attribute_query) ||
    (has_callback && attribute_query.length() == 0)
  out.push(Rows(record~, any_column~, interactions=interactions_of(match_exp)))
  let relations : Array[String] = []
  if owner is Some(host) &&
    property is Some(property) &&
    self.links.get(host) is Some(links) &&
    links.get(property) is Some(to) {
    for link in to {
      relations.push(link.0)
    }
  }
  match join_key {
    Some(RelationPath(relation_name~, ..)) => relations.push(relation_name)
    Some(KeyEquiJoin(pairs~)) =>
      for pair in pairs {
        out.push(Column(record~, column=pair.source_property))
        if owner is Some(host) {
          out.push(Column(record=host, column=pair.host_property))
        }
      }
    None => ()
  }
  for relation in relations {
    out.push(Rows(record=relation, any_column=true, interactions=None))
  }
  // A link to a row of a view counts while the row is in the view.
  for relation in [record, ..relations] {
    if self.ends.get(relation) is Some((source, target)) {
      for end in [source, target] {
        if self.views.contains(end) {
          out.push(Passed(record=end))
        }
      }
    }
  }
  let paths = [..fields]
  for path in attribute_query {
    if path != "*" {
      paths.push(path)
    }
  }
  if match_exp is Some(expr) {
    paths.append(expr.referenced_keys())
  }
  for path in paths {
    let first = dotted_root_segment(path)
    // Of a row that a link leads to, such a path is one of the link.
    if path.contains(".") &&
      !relations.is_empty() &&
      (
        first == "source" ||
        first == "target" ||
        first == "link" ||
        first == "&"
      ) {
      for relation in relations {
        self.walk(relation, path, out)
      }
    } else {
      self.walk(record, path, out)
    }
  }
}

///|
fn sources_of_event_deps(
  event_deps : ArrayView[EventDepSpec],
  out : Array[ComputationSource],
) -> Unit {
  for dep in event_deps {
    out.push(
      Trigger(
        record=dep.record_name,
        kind=dep.mutation_type,
        columns=dep.keys,
        interactions=if dep.interaction_names.length() == 0 {
          None
        } else {
          Some(dep.interaction_names)
        },
      ),
    )
  }
}

///|
/// What has the computation `spec` run again. `owner` is the record of the columns it computes,
/// `None` for one of a dictionary or of rows of its own.
/// What a state machine only reads of its row is not among it.
pub fn RecordShapes::sources(
  self : RecordShapes,
  owner : String?,
  spec : ComputationSpec,
  join_key : JoinKeySpec?,
) -> Array[ComputationSource] {
  let out : Array[ComputationSource] = []
  let aggregate = fn(
    record : String,
    property : String?,
    own_key : JoinKeySpec?,
    match_exp : BoolExp?,
    attribute_query : ReadOnlyArray[String],
    fields : Array[String],
    has_callback : Bool,
  ) {
    self.sources_of_aggregate(
      owner,
      record,
      property,
      if own_key is Some(_) {
        own_key
      } else {
        join_key
      },
      match_exp,
      attribute_query,
      fields,
      has_callback,
      out,
    )
  }
  match spec {
    Count(s) =>
      aggregate(
        s.record_name,
        s.property_name,
        None,
        s.match_exp,
        s.attribute_query,
        [],
        s.callback_name is Some(_),
      )
    Summation(s) =>
      aggregate(
        s.record_name,
        s.property_name,
        None,
        s.match_exp,
        s.attribute_query,
        [s.value_field],
        s.callback_name is Some(_),
      )
    WeightedSummation(s) =>
      aggregate(
        s.record_name,
        s.property_name,
        None,
        s.match_exp,
        s.attribute_query,
        [s.weight_field, s.value_field],
        s.callback_name is Some(_),
      )
    Average(s) =>
      aggregate(
        s.record_name,
        s.property_name,
        None,
        s.match_exp,
        s.attribute_query,
        [s.value_field],
        s.callback_name is Some(_),
      )
    Every(s) =>
      aggregate(
        s.record_name,
        s.property_name,
        None,
        s.match_exp,
        s.attribute_query,
        [],
        s.callback_name is Some(_),
      )
    Any(s) =>
      aggregate(
        s.record_name,
        s.property_name,
        None,
        s.match_exp,
        s.attribute_query,
        [],
        s.callback_name is Some(_),
      )
    Min(s) =>
      aggregate(
        s.record_name,
        s.property_name,
        s.join_key,
        s.match_exp,
        s.attribute_query,
        [s.value_field],
        false,
      )
    Max(s) =>
      aggregate(
        s.record_name,
        s.property_name,
        s.join_key,
        s.match_exp,
        s.attribute_query,
        [s.value_field],
        false,
      )
    LatestBy(s) => {
      let fields = [s.order_field, s.value_field]
      if s.tie_breaker_field is Some(field) {
        fields.push(field)
      }
      aggregate(
        s.record_name,
        s.property_name,
        s.join_key,
        s.match_exp,
        s.attribute_query,
        fields,
        false,
      )
    }
    Lookup(s) => {
      if owner is Some(record) {
        out.push(OwnRow(record~))
        out.push(Column(record~, column=s.pointer_property))
      }
      let target = s.target_entity
      out.push(Rows(record=target, any_column=false, interactions=None))
      out.push(Column(record=target, column=s.target_key))
      for projection in s.projections {
        out.push(Column(record=target, column=projection.target_property))
      }
      match (if s.join_key is Some(_) { s.join_key } else { join_key }) {
        Some(RelationPath(relation_name~, ..)) =>
          out.push(
            Rows(record=relation_name, any_column=true, interactions=None),
          )
        Some(KeyEquiJoin(pairs~)) =>
          for pair in pairs {
            out.push(Column(record=target, column=pair.source_property))
            if owner is Some(record) {
              out.push(Column(record~, column=pair.host_property))
            }
          }
        None => ()
      }
    }
    KeyedProjection(s) => {
      for source in s.sources {
        self.read_rows(
          source.record_name,
          source.attribute_query,
          source.match_exp,
          out,
        )
      }
      out.append(self.sources_of_data_deps(owner, s.data_deps, []))
    }
    Transform(s) =>
      match s.track {
        DataTrack(record_name~, attribute_query~) =>
          self.read_rows(record_name, attribute_query, None, out)
        EventTrack(event_deps~) => sources_of_event_deps(event_deps, out)
      }
    StateMachine(s) =>
      for t in s.transfers {
        out.push(
          Trigger(
            record=t.trigger_record,
            kind=t.trigger_mutation,
            columns=t.trigger_keys,
            interactions=interactions_of(t.trigger_match),
          ),
        )
      }
    RecordStateMachine(s) =>
      for t in s.transfers {
        out.push(
          Trigger(
            record=t.trigger_record,
            kind=t.trigger_mutation,
            columns=t.trigger_keys,
            interactions=interactions_of(t.trigger_match),
          ),
        )
      }
    ScopedSequence(s) =>
      if owner is Some(record) {
        out.push(
          Trigger(
            record~,
            kind=Create,
            columns=[],
            interactions=interactions_of(s.match_exp),
          ),
        )
      }
    RealTime(s) =>
      out.append(
        self.sources_of_data_deps(owner, s.data_deps, s.attribute_query),
      )
    RealDictionary(s) =>
      out.append(self.sources_of_data_deps(owner, s.data_deps, []))
    Custom(s) => {
      out.append(
        self.sources_of_data_deps(owner, s.data_deps, s.attribute_query),
      )
      sources_of_event_deps(s.event_deps, out)
    }
  }
  out
}

///|
/// The interactions these sources name of the event rows of `record`, also when others of them
/// are for every interaction.
fn interactions_named(
  sources : ArrayView[ComputationSource],
  record : String,
) -> Array[String] {
  let names : Array[String] = []
  for source in sources {
    match source {
      Rows(record=of, interactions=Some(some), ..)
      | Trigger(record=of, interactions=Some(some), ..) if of == record =>
        names.append([..some])
      _ => ()
    }
  }
  sort_dedup_strings(names)
}

///|
/// Of which interactions an event row of `record` has a computation with these sources run
/// again: `None` for all of them.
pub fn interactions_that_reach(
  sources : ArrayView[ComputationSource],
  record : String,
) -> ReadOnlyArray[String]? {
  let names : Array[String] = []
  for source in sources {
    let interactions = match source {
      Rows(record=of, interactions~, ..) if of == record => interactions
      Trigger(record=of, kind~, interactions~, ..) if of == record &&
        mutation_kind_matches_event(kind, Create) => interactions
      Passed(record=of) if of == record => None
      _ => continue
    }
    guard interactions is Some(some) else { return None }
    names.append([..some])
  }
  Some(ReadOnlyArray::from_array(sort_dedup_strings(names)))
}
