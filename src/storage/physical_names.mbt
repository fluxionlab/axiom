///|
/// The names a schema's tables, indexes and sequences have in the database, each
/// with whose it is. PostgreSQL has one space of names for all of these, SQLite
/// one for tables and indexes, and every statement that makes one says
/// `IF NOT EXISTS`: a name taken twice would leave out the second thing without
/// a word, or have two owners write to one table. So names are claimed here, and
/// a second claim is refused, before anything is made.
pub struct PhysicalNames {
  priv owners : Map[String, NameOwner]
}

///|
priv struct NameOwner {
  whose : String
  /// PostgreSQL chose the name, and gives the next one that would have it a
  /// number.
  chosen_by_postgres : Bool
}

///|
/// Claims `name` for `owner`.
pub fn PhysicalNames::claim(
  self : PhysicalNames,
  name : String,
  owner : String,
) -> Unit raise StorageError {
  self.claim_as(name, { whose: owner, chosen_by_postgres: false, })
}

///|
fn PhysicalNames::claim_as(
  self : PhysicalNames,
  name : String,
  owner : NameOwner,
) -> Unit raise StorageError {
  let key = @core.table_name_key(name)
  if self.owners.get(key) is Some(other) {
    raise StorageError::Unsupported(
      "the name '\{name}' in the database would belong both to \{other.whose} and to \{owner.whose} (names are compared without case, and by their first 63 bytes). Rename one of them",
    )
  }
  self.owners[key] = owner
}

///|
/// Claims what a `CREATE` statement of the framework makes: the table or the
/// index it names, and what PostgreSQL adds to a table under names of its own.
pub fn PhysicalNames::claim_statement(
  self : PhysicalNames,
  sql : String,
  owner : String,
) -> Unit raise StorageError {
  guard sql.split("\"").collect() is [verb, name, .. rest] else { return }
  let name = name.to_owned()
  if !verb.contains("TABLE") {
    return self.claim(name, "the index '\{name}' of \{owner}")
  }
  self.claim(name, owner)
  let added = fn(columns : String, label : String) -> Unit raise StorageError {
    let mut made = postgres_added_name(name, columns, label)
    let mut n = 1
    while self.owners.get(@core.table_name_key(made))
          is Some({ chosen_by_postgres: true, .. }) {
      made = postgres_added_name(name, columns, "\{label}\{n}")
      n = n + 1
    }
    self.claim_as(made, {
      whose: "'\{made}', which PostgreSQL makes with the table of \{owner}",
      chosen_by_postgres: true,
    })
  }
  if sql.contains(" PRIMARY KEY") {
    added("", "pkey")
  }
  if sql.contains(" BIGSERIAL") || sql.contains(" AUTOINCREMENT") {
    added("id", "seq")
  }
  for i, part in rest {
    if part.has_suffix("UNIQUE (") {
      let columns : Array[String] = []
      for j = i + 1; j < rest.length(); j = j + 2 {
        columns.push(rest[j].to_owned())
        if rest[j + 1].has_prefix(")") {
          break
        }
      }
      added(columns.join("_"), "key")
    }
  }
}

///|
/// The name PostgreSQL gives to what it makes for `table` by itself: the table,
/// the columns and the label, the longer of the first two cut until the whole
/// has 63 bytes. Table and column names are ASCII.
fn postgres_added_name(
  table : String,
  columns : String,
  label : String,
) -> String {
  let mut a = table.length()
  let mut b = columns.length()
  let rest = label.length() + 1 + (if b > 0 { 1 } else { 0 })
  while a + b + rest > 63 {
    if a > b {
      a = a - 1
    } else {
      b = b - 1
    }
  }
  let middle = if b > 0 { "_" + columns[0:b].to_owned() } else { "" }
  table[0:a].to_owned() + middle + "_" + label
}

///|
/// Claims the name of everything `setup` makes, and refuses two things with one
/// name, and two columns or constraints of one table with one name. Only names
/// are looked at: a table or an index this database cannot make, for a type or a
/// method it does not have, is refused by what makes it, with an error of its
/// own.
pub fn ERStorage::physical_names(
  self : ERStorage,
) -> PhysicalNames raise StorageError {
  let names : PhysicalNames = { owners: Map([]), }
  for name in @core.framework_table_names {
    if name != @core.interaction_event_entity_name {
      names.claim(name, "the framework's own '\{name}'")
    }
  }
  names.claim(
    external_blob_due_index_name,
    "the framework's own index '\{external_blob_due_index_name}'",
  )
  for name, entity in self.table_map.entities {
    let owner = "entity '\{name}'"
    require_distinct_parts(owner, entity.columns, entity.managed_constraints)
    let table = Some(self.compile_create_table_sql(entity, Map([]), [])) catch {
      Unsupported(_) => None
      err => raise err
    }
    match table {
      Some(sql) => names.claim_statement(sql, owner)
      None => names.claim(entity.table_name, owner)
    }
    let indexes = self.compile_entity_indexes_sql(
      entity,
      ignore_unsupported_index_methods=true,
    ) catch {
      Unsupported(_) => []
      err => raise err
    }
    for sql in indexes {
      names.claim_statement(sql, owner)
    }
  }
  for name, relation in self.table_map.relations {
    let owner = "relation '\{name}'"
    require_distinct_parts(
      owner,
      relation.columns,
      relation.managed_constraints,
    )
    let made = self.compile_join_table_sql(
      relation,
      ignore_unsupported_index_methods=true,
    ) catch {
      Unsupported(_) => []
      err => raise err
    }
    if made.is_empty() && relation.layout is JoinTable(table_name~, ..) {
      names.claim(table_name, owner)
    }
    for sql in made {
      names.claim_statement(sql, owner)
    }
  }
  names
}

///|
fn require_distinct_parts(
  owner : String,
  columns : Array[ColumnMapping],
  constraints : Array[ManagedConstraintSpec],
) -> Unit raise StorageError {
  let of_columns : PhysicalNames = { owners: Map([]), }
  for column in columns {
    of_columns.claim(
      column.column_name,
      "the column of '\{column.property_name}' in the table of \{owner}",
    )
  }
  let of_constraints : PhysicalNames = { owners: Map([]), }
  for constraint in constraints {
    if constraint.object_type is Check {
      of_constraints.claim(
        constraint.physical_name,
        "the constraint '\{constraint.constraint_name}' of '\{constraint.record_name}' in the table of \{owner}",
      )
    }
  }
}
