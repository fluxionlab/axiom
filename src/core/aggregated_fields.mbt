// An aggregation reads the rows that it is of, and of links their ends too, but
// no further. A field that leads on to another record would have no value there,
// and no write of that record would be told.

///|
/// The entity whose relation `path` follows from a row of `record_name`, or from
/// an end of it if the row is a link, and the path from there. `None`: it is of
/// the row itself. A column of the row goes before what a path may begin with to
/// say of whom it is: in `source.owner.points`, `source` may be a column of JSON.
fn RecordPaths::left_by(
  self : RecordPaths,
  record_name : String,
  path : String,
) -> (String, String)? {
  let follows = (entity : String, path : String) => {
    if path.find(".") is Some(at) &&
      self.hops.get(self.root_of(entity)) is Some(hops) &&
      hops.contains(path[:at].to_owned()) {
      Some((entity, path))
    } else {
      None
    }
  }
  // This one is taken off whatever the columns are
  let path = match path {
    [.. "record.", .. rest] => rest.to_owned()
    _ => path
  }
  guard self.relations.get(record_name) is Some(relation) else {
    let is_own = (path : String) => {
      path.find(".") is Some(at) &&
      self.columns.get(self.root_of(record_name)) is Some(columns) &&
      columns.contains(path[:at].to_owned())
    }
    if follows(record_name, path) is Some(left) {
      return Some(left)
    }
    // Along links in a table of their own, a row may be named as their end
    return match path {
      [.. "source.", .. rest] | [.. "target.", .. rest] if !is_own(path) =>
        follows(record_name, rest.to_owned())
      _ => None
    }
  }
  let is_own = (path : String) => {
    relation
    .declared_properties()
    .iter()
    .any(own => path.has_prefix(own.name + "."))
  }
  let path = match path {
    [.. "link.", .. rest] | [.. "&.", .. rest] if !is_own(path) =>
      rest.to_owned()
    _ => path
  }
  match path {
    _ if is_own(path) => None
    [.. "source.", .. rest] => follows(relation.source, rest.to_owned())
    [.. "target.", .. rest] => follows(relation.target, rest.to_owned())
    // A column of the end that is not the host
    _ =>
      match follows(relation.source, path) {
        None => follows(relation.target, path)
        left => left
      }
  }
}

///|
/// Refuses an aggregation of a field that is not of the row. What its callback
/// is to read is one too.
fn RecordPaths::validate_aggregated_fields(
  self : RecordPaths,
  binding : ComputationBinding,
) -> Unit raise SchemaError {
  let of_numbers = binding.spec
    is (Summation(_) | WeightedSummation(_) | Average(_))
  let check = fn(
    record_name : String,
    fields : Array[(String, String)],
  ) raise SchemaError {
    for field in fields {
      let (role, path) = field
      guard self.left_by(record_name, path) is Some((entity, rest)) else {
        continue
      }
      // The id of the other record is in the row, if the foreign key is
      let by_key = match rest {
        [.. hop, .. ".id"] if (!of_numbers || role == "attribute_query") &&
          self.columns.get(self.root_of(entity)) is Some(columns) &&
          columns.contains(hop.to_owned()) =>
          ". For the id alone, name '\{path[:path.length() - 3]}'"
        _ => ""
      }
      raise InvalidComputation(
        owner=binding_owner_display(binding.target),
        detail="the \{role} '\{path}' is a column of another record than '\{entity}', and an aggregation does not read that. Keep it in a property of '\{entity}' that is computed from that record, as Max does along the relation, and name that property\{by_key}",
      )
    }
  }
  let read = (attributes : ReadOnlyArray[String], callback : String?) => {
    if callback is None {
      []
    } else {
      attributes.iter().map(path => ("attribute_query", path)).to_array()
    }
  }
  match binding.spec {
    Count({ record_name, attribute_query, callback_name, .. })
    | Every({ record_name, attribute_query, callback_name, .. })
    | Any({ record_name, attribute_query, callback_name, .. }) =>
      check(record_name, read(attribute_query, callback_name))
    Summation({ record_name, value_field, attribute_query, callback_name, .. })
    | Average({ record_name, value_field, attribute_query, callback_name, .. }) =>
      check(
        record_name,
        [("value_field", value_field), ..read(attribute_query, callback_name)],
      )
    WeightedSummation(
      {
        record_name,
        value_field,
        weight_field,
        attribute_query,
        callback_name,
        ..
      },
    ) =>
      check(
        record_name,
        [
          ("value_field", value_field),
          ("weight_field", weight_field),
          ..read(attribute_query, callback_name),
        ],
      )
    Min({ record_name, value_field, .. })
    | Max({ record_name, value_field, .. }) =>
      check(record_name, [("value_field", value_field)])
    LatestBy({ record_name, value_field, order_field, tie_breaker_field, .. }) => {
      let fields = [("value_field", value_field), ("order_field", order_field)]
      if tie_breaker_field is Some(path) {
        fields.push(("tie_breaker_field", path))
      }
      check(record_name, fields)
    }
    Lookup(_)
    | KeyedProjection(_)
    | ScopedSequence(_)
    | StateMachine(_)
    | RecordStateMachine(_)
    | Transform(_)
    | RealTime(_)
    | RealDictionary(_)
    | Custom(_) => ()
  }
}
