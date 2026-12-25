// The indexes that hold a relation to its cardinality and find its links, and the
// one of the type column of a merged record. This file alone says which they are:
// what makes a table, a migration, and what looks at a database all ask it.

///|
/// One thing an index is ordered by.
#derive(Eq, Debug)
pub(all) enum StructuralIndexPart {
  Column(String)
  /// The lesser of two columns, and the greater: a pair in either order is one.
  Lesser(String, String)
  Greater(String, String)
}

///|
#derive(Eq, Debug)
pub(all) struct StructuralIndex {
  name : String
  table_name : String
  unique : Bool
  parts : Array[StructuralIndexPart]
}

///|
/// Whether both keep the same rule and find the same rows, whatever their names.
pub fn StructuralIndex::is_like(
  self : StructuralIndex,
  other : StructuralIndex,
) -> Bool {
  self.table_name == other.table_name &&
  self.unique == other.unique &&
  self.parts == other.parts
}

///|
pub fn StructuralIndexPart::sql(
  self : StructuralIndexPart,
  dialect : @driver.Dialect,
) -> String {
  let quote = name => dialect.quote_identifier(name)
  match (self, dialect) {
    (Column(name), _) => quote(name)
    (Lesser(a, b), Sqlite) => "min(\{quote(a)}, \{quote(b)})"
    (Greater(a, b), Sqlite) => "max(\{quote(a)}, \{quote(b)})"
    (Lesser(a, b), Postgres) => "LEAST(\{quote(a)}, \{quote(b)})"
    (Greater(a, b), Postgres) => "GREATEST(\{quote(a)}, \{quote(b)})"
  }
}

///|
pub fn StructuralIndex::ddl(
  self : StructuralIndex,
  dialect : @driver.Dialect,
) -> String {
  let kind = if self.unique { "UNIQUE INDEX" } else { "INDEX" }
  let parts = self.parts.map(part => part.sql(dialect)).join(", ")
  "CREATE \{kind} IF NOT EXISTS \{dialect.quote_identifier(self.name)} ON \{dialect.quote_identifier(self.table_name)} (\{parts})"
}

///|
/// Which ends of a link are in one link at most: the source, the target.
fn unique_ends(cardinality : @core.Cardinality) -> (Bool, Bool) {
  match cardinality {
    OneToOne => (true, true)
    ManyToOne => (true, false)
    OneToMany => (false, true)
    ManyToMany => (false, false)
  }
}

///|
fn join_table_indexes(
  dialect : SchemaDialect,
  table_name : String,
  source : String,
  target : String,
  cardinality : @core.Cardinality,
  symmetric~ : Bool,
  merged~ : Bool,
) -> Array[StructuralIndex] {
  let of_type : Array[StructuralIndexPart] = if merged {
    [Column(merged_type_column_name)]
  } else {
    []
  }
  let of_end = (end : String, column : String, unique : Bool) => {
    let prefix = if unique { "uq" } else { "idx" }
    {
      name: dialect.bounded_index_name(prefix, "\{prefix}_\{table_name}_\{end}"),
      table_name,
      unique,
      parts: if unique {
        [..of_type, Column(column)]
      } else {
        [Column(column)]
      },
    }
  }
  let (one_source, one_target) = unique_ends(cardinality)
  let out = [
    of_end("source", source, one_source),
    of_end("target", target, one_target),
  ]
  if merged {
    out.push(type_index(dialect, table_name))
  }
  if symmetric {
    out.push({
      name: dialect.bounded_index_name("uq_sym", "uq_sym_\{table_name}"),
      table_name,
      unique: true,
      parts: [..of_type, Lesser(source, target), Greater(source, target)],
    })
  }
  out
}

///|
fn type_index(dialect : SchemaDialect, table_name : String) -> StructuralIndex {
  {
    name: dialect.bounded_index_name(
      "idx",
      "idx_\{table_name}_\{merged_type_column_name}",
    ),
    table_name,
    unique: false,
    parts: [Column(merged_type_column_name)],
  }
}

///|
/// The names that migrations of earlier versions gave to the indexes of the two
/// ends of a join table. A database still has them.
pub fn SchemaDialect::earlier_join_index_names(
  self : SchemaDialect,
  table_name : String,
  unique~ : Bool,
) -> (String, String) {
  let bounded = (raw : String) => {
    if self.enforce_max_identifier_length {
      self.bounded_index_name(if unique { "uq" } else { "idx" }, raw)
    } else {
      raw
    }
  }
  (bounded("\{table_name}_src_idx"), bounded("\{table_name}_tgt_idx"))
}

///|
pub fn RelationMapping::is_symmetric_pair(self : RelationMapping) -> Bool {
  self.is_symmetric && self.source_entity == self.target_entity
}

///|
/// The structural indexes of the relation's own table; the ones of a relation in
/// a foreign key are the host's.
pub fn RelationMapping::structural_indexes(
  self : RelationMapping,
  dialect : SchemaDialect,
) -> Array[StructuralIndex] {
  guard self.layout is JoinTable(table_name~, source_column~, target_column~) else {
    return []
  }
  join_table_indexes(
    dialect,
    table_name,
    source_column,
    target_column,
    self.cardinality,
    symmetric=self.is_symmetric_pair(),
    merged=self.has_discriminator,
  )
}

///|
pub fn EntityMapping::structural_indexes(
  self : EntityMapping,
  dialect : SchemaDialect,
) -> Array[StructuralIndex] {
  let out = self.unique_indexes.map(pair => {
    name: dialect.bounded_index_name("uq", pair.0),
    table_name: self.table_name,
    unique: true,
    parts: pair.1.map(column => Column(column)),
  })
  for pair in self.fk_indexes {
    out.push({
      name: dialect.bounded_index_name("idx", pair.0),
      table_name: self.table_name,
      unique: false,
      parts: [Column(pair.1)],
    })
  }
  out
}

///|
/// Every index that a version of the framework makes, or has made, for the ends of
/// this relation under some declaration of it. One in a database that is like one
/// of these, by its name too, is the framework's.
pub fn RelationMapping::structural_indexes_of_any_declaration(
  self : RelationMapping,
  dialect : SchemaDialect,
  table_map : EntityToTableMap,
) -> Array[StructuralIndex] {
  let out : Array[StructuralIndex] = []
  match self.layout {
    JoinTable(table_name~, source_column~, target_column~) => {
      for cardinality in [@core.Cardinality::OneToOne, ManyToMany] {
        for merged in [false, true] {
          out.append(
            join_table_indexes(
              dialect,
              table_name,
              source_column,
              target_column,
              cardinality,
              symmetric=true,
              merged~,
            ),
          )
        }
      }
      for unique in [false, true] {
        let (source, target) = dialect.earlier_join_index_names(
          table_name,
          unique~,
        )
        out.push({
          name: source,
          table_name,
          unique,
          parts: [Column(source_column)],
        })
        out.push({
          name: target,
          table_name,
          unique,
          parts: [Column(target_column)],
        })
      }
    }
    InlineForeignKey(host_entity~, fk_column~, ..) =>
      if table_map.get_entity(host_entity) is Some(host) {
        for unique in [false, true] {
          out.push(
            foreign_key_index(dialect, host.table_name, fk_column, unique),
          )
          // Migrations have not cut the name on SQLite.
          let prefix = if unique { "uq" } else { "idx" }
          if !dialect.enforce_max_identifier_length {
            out.push({
              name: "\{prefix}_\{host.table_name}_\{fk_column}",
              table_name: host.table_name,
              unique,
              parts: [Column(fk_column)],
            })
          }
        }
      }
  }
  out
}

///|
fn foreign_key_index(
  dialect : SchemaDialect,
  table_name : String,
  column : String,
  unique : Bool,
) -> StructuralIndex {
  let prefix = if unique { "uq" } else { "idx" }
  {
    name: dialect.bounded_index_name(
      prefix,
      "\{prefix}_\{table_name}_\{column}",
    ),
    table_name,
    unique,
    parts: [Column(column)],
  }
}
