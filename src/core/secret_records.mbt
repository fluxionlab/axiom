///|
/// A record that stands in JSON, alone or inside another where a relation leads to it, and has a
/// secret in it or further along its relations. The columns of the relation by which it is reached
/// stand in it beside its own, or by themselves under `&` or `link`. What it declares itself is its own.
#derive(Eq, Debug)
pub(all) struct SecretRecord {
  /// The columns that are secret.
  fields : ReadOnlyArray[String]
  /// Where its relations lead to a secret.
  relations : ReadOnlyArray[RelationToSecret]
}

///|
#derive(Eq, Debug)
pub(all) struct RelationToSecret {
  property : String
  /// The number of the related record in `CompiledSchemaPlan.secret_records`. Relations may lead back
  /// to where they come from.
  record : Int32
}

///|
/// What a schema declares secret, for the steps of its compilation.
priv struct SchemaSecrets {
  /// The names of the secret columns of all entities and relations.
  columns : Map[String, Bool]
  /// The names of the secret columns and of all secret payload items.
  names : Map[String, Bool]
  records : ReadOnlyArray[SecretRecord]
  /// The numbers of the entities and the relations in `records`.
  entities : Map[String, Int32]
  relations : Map[String, Int32]
}

///|
/// A record on the way to `SecretRecord`: an entity, as a relation leads to it if there is one, or a
/// relation by itself. Where two relations of a table have the same property, what is there may be
/// `Any` of the records they lead to.
#derive(Eq, Hash)
priv enum RecordInJson {
  Entity(String, by~ : String?)
  Relation(String)
  Any(Array[RecordInJson])
}

///|
/// `name` and the entities or relations it is a view or a merge of.
fn record_and_its_inputs(
  name : String,
  is_relation : Bool,
  idx : SchemaIndex,
) -> Array[String] {
  let names = [name]
  for i = 0; i < names.length(); i = i + 1 {
    let (base, inputs) : (String?, Array[String]) = if is_relation {
      match idx.relation_map.get(names[i]) {
        Some(relation) =>
          (
            relation.filtered.map(one => one.base_relation),
            match relation.merged {
              Some(one) => [..one.input_relations]
              None => []
            },
          )
        None => (None, [])
      }
    } else {
      match idx.entity_map.get(names[i]) {
        Some(entity) =>
          (
            entity.filtered.map(one => one.base_entity),
            match entity.merged {
              Some(one) => [..one.input_entities]
              None => []
            },
          )
        None => (None, [])
      }
    }
    if base is Some(base) {
      inputs.push(base)
    }
    for input in inputs {
      if !names.contains(input) {
        names.push(input)
      }
    }
  }
  names
}

///|
/// Whether entity `name` has a column or a relation of its own that is called `field`.
fn entity_declares(name : String, field : String, idx : SchemaIndex) -> Bool {
  field == "id" ||
  record_and_its_inputs(name, false, idx)
  .iter()
  .any(one => {
    idx.entity_rel_props.get_or_default(one, Map([])).contains(field) ||
    (
      idx.entity_map.get(one) is Some(entity) &&
      entity.find_property(field) is Some(_)
    )
  })
}

///|
/// The secret columns of `self`. A column of the relation is not told from one of the entity that has
/// its name: there it is the entity's.
fn RecordInJson::secret_columns(
  self : RecordInJson,
  idx : SchemaIndex,
) -> Array[String] {
  let of = (name : String, is_relation : Bool) => {
    collect_pass4_annotations_for_record(name, is_relation, idx).0
  }
  match self {
    Entity(name, by=None) => of(name, false)
    Entity(name, by=Some(relation)) =>
      sort_dedup_strings(
        [
          ..of(name, false),
          ..of(relation, true)
          .iter()
          .filter(column => !entity_declares(name, column, idx)),
        ],
      )
    Relation(name) => of(name, true)
    Any(records) =>
      sort_dedup_strings(
        [..records.iter().flat_map(one => one.secret_columns(idx).iter())],
      )
  }
}

///|
/// Where the relations of `self` lead, by the property. A relation by itself leads to its ends, and
/// an entity to the relation by which it is reached.
fn RecordInJson::related(
  self : RecordInJson,
  idx : SchemaIndex,
  ends : EndsOfTables,
) -> Array[(String, RecordInJson)] {
  match self {
    Relation(name) =>
      match idx.relation_map.get(name) {
        Some(relation) =>
          [
            ("source", Entity(relation.source, by=None)),
            ("target", Entity(relation.target, by=None)),
          ]
        None => []
      }
    Entity(name, by~) => {
      let related = [
        ..ends
        .of(name)
        .map(end => {
          (
            end.property,
            RecordInJson::Entity(end.leads_to, by=Some(end.relation)),
          )
        }),
      ]
      if by is Some(relation) {
        for field in ["&", "link"] {
          if !entity_declares(name, field, idx) {
            related.push((field, RecordInJson::Relation(relation)))
          }
        }
      }
      one_by_property(related)
    }
    Any(records) =>
      one_by_property(
        [..records.iter().flat_map(one => one.related(idx, ends).iter())],
      )
  }
}

///|
/// `related` with what several of it lead to by the same property as one.
fn one_by_property(
  related : Array[(String, RecordInJson)],
) -> Array[(String, RecordInJson)] {
  let by_property : Map[String, Array[RecordInJson]] = Map([])
  for one in related {
    let (property, record) = one
    let records = by_property.get_or_init(property, () => [])
    let several = match record {
      Any(several) => several
      _ => [record]
    }
    for record in several {
      if !records.contains(record) {
        records.push(record)
      }
    }
  }
  [
    ..by_property
    .iter()
    .map(one => {
      match one.1 {
        [record] => (one.0, record)
        several => (one.0, Any(several))
      }
    }),
  ]
}

///|
/// The ends of all relations, by the table they are known in.
priv struct EndsOfTables {
  tables : Map[String, String]
  ends : Map[String, Array[RelationEnd]]
}

///|
fn EndsOfTables::new(schema : Schema) -> EndsOfTables {
  let tables = schema.entity_tables()
  let ends : Map[String, Array[RelationEnd]] = Map([])
  for relation in schema.relations {
    for end in relation.ends(tables) {
      if tables.get(end.entity) is Some(table) {
        ends.get_or_init(table, () => []).push(end)
      }
    }
  }
  { tables, ends, }
}

///|
fn EndsOfTables::of(self : EndsOfTables, entity : String) -> Array[RelationEnd] {
  match self.tables.get(entity) {
    Some(table) => self.ends.get_or_default(table, [])
    None => []
  }
}

///|
fn SchemaSecrets::of(schema : Schema, idx : SchemaIndex) -> SchemaSecrets {
  let columns = secret_columns_of(schema)
  let found : Array[(Array[String], Array[(String, RecordInJson)])] = []
  let at : Map[RecordInJson, Int32] = Map([])
  if !columns.is_empty() {
    let ends = EndsOfTables::new(schema)
    let left : Array[RecordInJson] = [
      ..schema.entities
      .iter()
      .map(one => RecordInJson::Entity(one.name, by=None)),
      ..schema.relations.iter().map(one => RecordInJson::Relation(one.name)),
    ]
    for i = 0; i < left.length(); i = i + 1 {
      if at.contains(left[i]) {
        continue
      }
      let related = left[i].related(idx, ends)
      at[left[i]] = found.length()
      found.push((left[i].secret_columns(idx), related))
      for one in related {
        left.push(one.1)
      }
    }
  }
  // From those that have secrets back to those that lead to them.
  let led_from : Array[Array[Int32]] = found.map(_ => [])
  for i, one in found {
    for related in one.1 {
      led_from[at[related.1]].push(i)
    }
  }
  let leads : Map[Int32, Bool] = Map([])
  let reached = [
    ..found
    .iter()
    .mapi((i, one) => (i, one.0.is_empty()))
    .filter_map(one => if one.1 { None } else { Some(one.0) }),
  ]
  while reached.pop() is Some(i) {
    if !leads.contains(i) {
      leads[i] = true
      reached.append(led_from[i])
    }
  }
  let numbers : Map[Int32, Int32] = Map([])
  for i in 0..<found.length() {
    if leads.contains(i) {
      numbers[i] = numbers.length()
    }
  }
  let records : Array[SecretRecord] = []
  for i, one in found {
    if leads.contains(i) {
      let relations = one.1.filter_map(related => {
        numbers
        .get(at[related.1])
        .map(record => { property: related.0, record, })
      })
      records.push({
        fields: ReadOnlyArray::from_array(one.0),
        relations: ReadOnlyArray::from_array(relations),
      })
    }
  }
  let entities = Map([])
  let relations = Map([])
  for record, i in at {
    if numbers.get(i) is Some(number) {
      match record {
        Entity(name, by=None) => entities[name] = number
        Relation(name) => relations[name] = number
        Entity(_, by=Some(_)) | Any(_) => ()
      }
    }
  }
  {
    columns,
    names: secret_names_of(schema),
    records: ReadOnlyArray::from_array(records),
    entities,
    relations,
  }
}

///|
/// The path from record `from` to the nearest secret column.
fn path_to_secret(
  records : ReadOnlyArray[SecretRecord],
  from : Int32,
) -> String {
  let left = [(from, "")]
  let seen : Map[Int32, Bool] = Map([])
  for i = 0; i < left.length(); i = i + 1 {
    let (record, path) = left[i]
    if records[record].fields.get(0) is Some(field) {
      return path + field
    }
    if !seen.contains(record) {
      seen[record] = true
      for one in records[record].relations {
        left.push((one.record, "\{path}\{one.property}."))
      }
    }
  }
  ""
}
