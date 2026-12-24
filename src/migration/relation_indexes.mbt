// The indexes that hold a relation to its cardinality: what the database has is
// compared with what the schema declares, by what an index does and not by its
// name.

///|
/// An index that a migration makes, or takes away, because a relation is declared
/// otherwise than the database has it.
#derive(Eq, Debug)
pub(all) struct RelationIndexChange {
  change_type : ChangeType
  /// The relation, or the merged record whose type column it is.
  record_name : String
  index : @storage.StructuralIndex
}

///|
/// A rule of a relation that links in the database break: groups of links of
/// which it allows one.
#derive(Eq, Debug)
pub(all) struct RelationDuplicates {
  relation : String
  rule : String
  group_count : Int32
  /// The first of the groups.
  groups : Array[DuplicateLinks]
}

///|
/// Links of which a relation allows one, by what they have in common.
#derive(Eq, Debug)
pub(all) struct DuplicateLinks {
  common : Array[String]
  /// The first of the ids of the links; of a relation in a foreign key, the ids
  /// of the records that have it.
  ids : Array[String]
  count : Int32
}

///|
/// The indexes of one relation as declared, and what they are about.
priv struct DeclaredRelationIndexes {
  record_name : String
  table_name : String
  declared : Array[@storage.StructuralIndex]
  /// What the framework makes for it under any declaration.
  possible : Array[@storage.StructuralIndex]
  /// The columns of its ends, and of its type if it is merged.
  ends : Array[String]
  /// The columns that the table itself keeps unique.
  table_key : Array[String]
}

///|
fn declared_relation_indexes(
  storage : @storage.ERStorage,
) -> Array[DeclaredRelationIndexes] {
  let table_map = storage.table_map(@kernel.Cap::mint())
  let dialect = storage.schema_dialect
  let out : Array[DeclaredRelationIndexes] = []
  let of_relations : Array[(String, String)] = []
  for name in table_map.relation_order {
    guard table_map.relations.get(name) is Some(relation) else { continue }
    let possible = relation.structural_indexes_of_any_declaration(
      dialect, table_map,
    )
    match relation.layout {
      JoinTable(table_name~, source_column~, target_column~) => {
        let ends = if relation.has_discriminator {
          [@storage.merged_type_column_name, source_column, target_column]
        } else {
          [source_column, target_column]
        }
        out.push({
          record_name: name,
          table_name,
          declared: relation.structural_indexes(dialect),
          possible,
          ends,
          table_key: ends,
        })
      }
      InlineForeignKey(host_entity~, fk_column~, ..) => {
        guard table_map.get_entity(host_entity) is Some(host) else { continue }
        of_relations.push((host.table_name, fk_column))
        out.push({
          record_name: name,
          table_name: host.table_name,
          declared: host
          .structural_indexes(dialect)
          .filter(index => index.parts == [Column(fk_column)]),
          possible,
          ends: [fk_column],
          table_key: [],
        })
      }
    }
  }
  // The type columns of merged entities.
  for name in table_map.entity_order {
    guard table_map.entities.get(name) is Some(entity) else { continue }
    let rest = entity
      .structural_indexes(dialect)
      .filter(index => {
        !(index.parts is [Column(column)] &&
        of_relations.contains((entity.table_name, column)))
      })
    if !rest.is_empty() {
      out.push({
        record_name: name,
        table_name: entity.table_name,
        declared: rest,
        possible: [],
        ends: [],
        table_key: [],
      })
    }
  }
  out
}

///|
/// What an index of the database does, if it is of a kind that the framework makes
/// for a relation: on columns, or on a pair in either order, for every row.
fn structural_index_there(
  index : CatalogIndex,
  dialect : @driver.Dialect,
) -> @storage.StructuralIndex? {
  let definition = index.definition.to_array()
  guard parse_index_method(index.definition, dialect) == "btree" &&
    sql_tokens(definition, dialect~) is Some(tokens) &&
    (0).until(tokens.length()).find_first(i => tokens[i].kind is Symbol('('))
    is Some(open) &&
    sql_group_end(tokens, open) is Some(close) &&
    sql_find_keyword(tokens, ["WHERE", "NULLS"], from=close) is None else {
    return None
  }
  let name = (token : SqlToken) => {
    match token.kind {
      Word(name) | Quoted(name) => Some(name)
      _ => None
    }
  }
  let parts : Array[@storage.StructuralIndexPart] = []
  for entry in sql_split_at_commas(tokens[open + 1:close]) {
    match entry {
      [column] if name(column) is Some(column) => parts.push(Column(column))
      [
        least,
        { kind: Symbol('('), .. },
        a,
        { kind: Symbol(','), .. },
        b,
        { kind: Symbol(')'), .. },
      ] if name(a) is Some(a) && name(b) is Some(b) =>
        if least.is_keyword(["MIN", "LEAST"]) {
          parts.push(Lesser(a, b))
        } else if least.is_keyword(["MAX", "GREATEST"]) {
          parts.push(Greater(a, b))
        } else {
          return None
        }
      _ => return None
    }
  }
  Some({
    name: index.name,
    table_name: index.table_name,
    unique: index.is_unique,
    parts,
  })
}

///|
/// The parts that two rows agree on when they agree on `parts`, by name: a pair of
/// columns is one in either order.
fn agreed_on(parts : Array[@storage.StructuralIndexPart]) -> Array[String] {
  let out = parts.map(part => {
    match part {
      Column(name) => name
      Lesser(a, b) => "lesser \{a} \{b}"
      Greater(a, b) => "greater \{a} \{b}"
    }
  })
  let columns = parts.filter_map(part => {
    if part is Column(name) {
      Some(name)
    } else {
      None
    }
  })
  for a in columns {
    for b in columns {
      if a != b {
        out.push("lesser \{a} \{b}")
        out.push("greater \{a} \{b}")
      }
    }
  }
  out
}

///|
priv struct RelationIndexDifference {
  /// The changes that make the database as declared: first what goes.
  changes : Array[RelationIndexChange]
  /// Unique indexes that nobody declares and that refuse links which the schema
  /// allows, each with the relation.
  stricter : Array[(CatalogIndex, String)]
}

///|
/// Compares the indexes of all relations whose tables and columns are there.
/// `other` are the names of indexes that something else declares, or has declared
/// before.
fn compare_relation_indexes(
  storage : @storage.ERStorage,
  catalog : DatabaseCatalog,
  other : Array[String],
  /// Whether a table has a column, if the catalog alone does not say it.
  has_column~ : (String, String) -> Bool = (_, _) => true,
) -> RelationIndexDifference {
  let removed : Array[RelationIndexChange] = []
  let added : Array[RelationIndexChange] = []
  let stricter : Array[(CatalogIndex, String)] = []
  for relation in declared_relation_indexes(storage) {
    guard catalog.tables.get(relation.table_name) is Some(table) else {
      continue
    }
    let record_name = relation.record_name
    let there : Array[@storage.StructuralIndex] = []
    for _, index in table.indexes {
      if structural_index_there(index, storage.dialect) is Some(found) {
        there.push(found)
      }
    }
    for index in there {
      guard !other.contains(index.name) &&
        !relation.declared.iter().any(d => d.is_like(index)) else {
        continue
      }
      if relation.possible.contains(index) {
        removed.push({ change_type: Removed, record_name, index, })
        continue
      }
      let agreed = agreed_on(index.parts)
      let of_ends = index.parts
        .iter()
        .all(part => {
          match part {
            Column(name) => relation.ends.contains(name)
            Lesser(a, b) | Greater(a, b) =>
              relation.ends.contains(a) && relation.ends.contains(b)
          }
        })
      let implied = (unique : Array[String]) => {
        !unique.is_empty() && unique.iter().all(part => agreed.contains(part))
      }
      if index.unique &&
        of_ends &&
        !implied(relation.table_key) &&
        !relation.declared
        .iter()
        .any(d => d.unique && implied(own_parts(d.parts))) &&
        table.indexes.get(index.name) is Some(live) {
        stricter.push((live, record_name))
      }
    }
    for index in relation.declared {
      let has = (name : String) => {
        table.columns.contains(name) && has_column(index.table_name, name)
      }
      let has_columns = index.parts
        .iter()
        .all(part => {
          match part {
            Column(name) => has(name)
            Lesser(a, b) | Greater(a, b) => has(a) && has(b)
          }
        })
      if has_columns && !there.iter().any(t => t.is_like(index)) {
        added.push({ change_type: Added, record_name, index, })
      }
    }
  }
  { changes: [..removed, ..added], stricter, }
}

///|
fn own_parts(parts : Array[@storage.StructuralIndexPart]) -> Array[String] {
  parts.map(part => agreed_on([part])[0])
}

///|
fn stricter_index_refused(
  stricter : Array[(CatalogIndex, String)],
) -> MigrationError {
  let which = stricter
    .map(pair => {
      "'\{pair.0.name}' on '\{pair.0.table_name}' (\{pair.0.definition}), for the relation '\{pair.1}'"
    })
    .join("; ")
  MigrationError::Storage(
    Unsupported(
      "the database has unique indexes that refuse links which the schema allows, and which neither it nor the framework has made: \{which}. Drop them, or declare the relation with the cardinality they stand for",
    ),
  )
}

///|
/// What a migration changes about the indexes of relations in tables that the
/// previous version has. The ones of a new table or column are made with it.
fn plan_relation_index_changes(
  storage : @storage.ERStorage,
  previous : MigrationManifest,
  next : MigrationManifest,
  catalog : DatabaseCatalog,
) -> Array[RelationIndexChange] raise MigrationError {
  let columns : Map[String, Array[String]] = Map([])
  for table in previous.storage.tables {
    columns[table.table_name] = table.columns.map(c => c.column_name)
  }
  let difference = compare_relation_indexes(
    storage,
    catalog,
    names_of_managed_indexes(storage, previous~),
    has_column=(table, column) => {
      columns.get(table) is Some(of_table) && of_table.contains(column)
    },
  )
  // The rule of a table whose rows are to be of another kind was that of the version before.
  // Such a table is refused as what it is.
  let of_other_rows = tables_of_other_rows(previous, next).map(t => t.table_name)
  let stricter = difference.stricter.filter(pair => {
    !of_other_rows.contains(pair.0.table_name)
  })
  if !stricter.is_empty() {
    raise stricter_index_refused(stricter)
  }
  difference.changes.filter(change => columns.contains(change.index.table_name))
}

///|
fn RelationIndexChange::reason(self : RelationIndexChange) -> String {
  let what = if self.index.unique {
    "the rule that \{rule_of_index(self.index)}"
  } else {
    "an index of the relation"
  }
  match self.change_type {
    Removed => "\{what} is dropped with '\{self.index.name}'"
    _ => "\{what} is made as '\{self.index.name}'"
  }
}

///|
fn rule_of_index(index : @storage.StructuralIndex) -> String {
  match index.parts {
    [.., Lesser(_, _), Greater(_, _)] =>
      "a pair has one link at most, in whichever order"
    [.., Column(column)] => "each '\{column}' is in one link at most"
    _ => "'\{index.name}' keeps"
  }
}

///|
/// The names of the indexes of the declared constraints and of the declared
/// secondary ones, and of those that `previous` has.
fn names_of_managed_indexes(
  storage : @storage.ERStorage,
  previous? : MigrationManifest,
) -> Array[String] {
  let table_map = storage.table_map(@kernel.Cap::mint())
  let out = table_map.managed_constraints().map(c => c.physical_name)
  out.append(table_map.managed_indexes().map(i => i.physical_name))
  if previous is Some(previous) {
    out.append(previous.storage.managed_constraints.map(c => c.physical_name))
    out.append(previous.storage.managed_indexes.map(i => i.physical_name))
  }
  out
}

///|
/// Refuses a migration before its first statement if it could not make an index
/// that a relation needs: something else in the database has its name, or there
/// are links that break its rule. `may_change` says of which tables the migration
/// may still change rows; those are looked at when it has.
async fn require_relation_indexes_can_be_made(
  driver : &@driver.DatabaseDriver,
  storage : @storage.ERStorage,
  catalog : DatabaseCatalog,
  changes : Array[RelationIndexChange],
  may_change : (String) -> Bool,
) -> Unit raise MigrationError {
  let present = live_object_kinds(driver.dialect(), (sql, params) => {
    driver.query(sql, params)
  })
  let taken : Array[String] = []
  for relation in declared_relation_indexes(storage) {
    let there : Array[@storage.StructuralIndex] = []
    if catalog.tables.get(relation.table_name) is Some(table) {
      for _, index in table.indexes {
        if structural_index_there(index, storage.dialect) is Some(found) {
          there.push(found)
        }
      }
    }
    for index in relation.declared {
      if there.iter().any(t => t.is_like(index)) {
        continue
      }
      if present.get(@core.table_name_key(index.name)) is Some((name, kind)) &&
        !changes
        .iter()
        .any(c => c.change_type is Removed && c.index.name == name) {
        taken.push(
          "the index '\{index.name}' of the relation '\{relation.record_name}' (the database has the \{kind} '\{name}')",
        )
      }
    }
  }
  if !taken.is_empty() {
    raise MigrationError::Storage(
      Unsupported(
        "names that the framework needs are taken in the database by what it has not made: \{taken.join("; ")}. Rename or drop it",
      ),
    )
  }
  refuse_relation_duplicates(
    storage,
    changes.filter(change => !may_change(change.index.table_name)),
    async fn(sql, params) { driver.query(sql, params) },
  )
}

///|
/// How many groups of links, and how many links of each, an error names.
let named_duplicates : Int32 = 20

///|
async fn refuse_relation_duplicates(
  storage : @storage.ERStorage,
  changes : Array[RelationIndexChange],
  query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow],
) -> Unit raise MigrationError {
  let found : Array[RelationDuplicates] = []
  for change in changes {
    if change.change_type is Added &&
      change.index.unique &&
      relation_duplicates(storage.dialect, change, query) is Some(duplicates) {
      found.push(duplicates)
    }
  }
  if found.is_empty() {
    return
  }
  let text = found
    .map(d => {
      let groups = d.groups
        .map(g => {
          let more = if g.count > g.ids.length() { ", ..." } else { "" }
          "(\{g.common.join(", ")}): \{g.ids.join(", ")}\{more}"
        })
        .join("; ")
      let first = if d.group_count > d.groups.length() {
        ", the first \{d.groups.length()}"
      } else {
        ""
      }
      "'\{d.relation}' (\{d.rule}), broken by groups of links: \{d.group_count}\{first}: \{groups}"
    })
    .join(". ")
  raise MigrationError::DuplicateRelationLinks(
    found~,
    message="the database has links that the schema does not allow: \{text}. Nothing of them has been changed, and the version that is running goes on. The migration does not choose which to keep: delete the others with that version, or where a computation makes them, correct what it makes them from, and migrate then",
  )
}

///|
/// The groups of rows that `change` would find to be alike.
async fn relation_duplicates(
  dialect : @driver.Dialect,
  change : RelationIndexChange,
  query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow],
) -> RelationDuplicates? raise MigrationError {
  let index = change.index
  let table = dialect.quote_identifier(index.table_name)
  let ask = async fn(
    sql : String,
    params : Array[@driver.SqlValue],
  ) -> Array[@driver.SqlRow] raise MigrationError {
    query(sql, params) catch {
      err => raise normalize_migration_error(err, "relation-duplicates")
    }
  }
  let keys = index.parts.map(part => part.sql(dialect))
  let by = keys.join(", ")
  let given = keys.map(key => "\{key} IS NOT NULL").join(" AND ")
  let groups = "SELECT \{keys.mapi((i, key) => "\{key} AS \"k\{i}\"").join(", ")}, COUNT(*) AS \"n\" FROM \{table} WHERE \{given} GROUP BY \{by} HAVING COUNT(*) > 1"
  let first = ask("\{groups} ORDER BY \{by} LIMIT \{named_duplicates}", [])
  if first.is_empty() {
    return None
  }
  let group_count = if first.length() < named_duplicates {
    first.length()
  } else {
    match ask("SELECT COUNT(*) FROM (\{groups}) AS \"g\"", []) {
      [row, ..] => row.get_at(0).map_or(0, sql_value_to_int32)
      [] => 0
    }
  }
  let named : Array[DuplicateLinks] = []
  for row in first {
    let common = keys.mapi((i, _) => {
      row.get_at(i).unwrap_or(@driver.SqlValue::Null)
    })
    let same = keys
      .mapi((i, key) => "\{key} = \{dialect.placeholder(i + 1)}")
      .join(" AND ")
    let rows = ask(
      "SELECT \"id\" FROM \{table} WHERE \{same} ORDER BY \"id\" LIMIT \{named_duplicates}",
      common,
    )
    named.push({
      common: common.map(value => value.as_text().unwrap_or("")),
      ids: rows.map(r => {
        r.get_at(0).bind(@driver.SqlValue::as_text).unwrap_or("")
      }),
      count: row.get_at(keys.length()).map_or(0, sql_value_to_int32),
    })
  }
  Some({
    relation: change.record_name,
    rule: rule_of_index(index),
    group_count,
    groups: named,
  })
}

///|
/// Drops the indexes of relations that the schema does not have any more, so that
/// they do not refuse what the migration writes.
async fn drop_relation_indexes_in_tx(
  tx : &@driver.TransactionConn,
  changes : Array[RelationIndexChange],
) -> Unit raise MigrationError {
  for change in changes {
    if change.change_type is Removed {
      let name = tx.dialect().quote_identifier(change.index.name)
      let _ = tx.execute("DROP INDEX IF EXISTS \{name}", []) catch {
        err => raise MigrationError::Driver(err)
      }
    }
  }
}

///|
/// Makes the indexes of the relations as declared, after all rows are written.
async fn align_relation_indexes_in_tx(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  previous : MigrationManifest,
) -> Unit raise MigrationError {
  let other = names_of_managed_indexes(storage, previous~)
  let changes = compare_relation_indexes(
      storage,
      introspect_database_catalog_in_tx(tx),
      other,
    ).changes
  if changes.is_empty() {
    return
  }
  drop_relation_indexes_in_tx(tx, changes)
  refuse_relation_duplicates(storage, changes, async fn(sql, params) {
    tx.query(sql, params)
  })
  for change in changes {
    if change.change_type is Added {
      let _ = tx.execute(change.index.ddl(storage.dialect), []) catch {
        err => raise MigrationError::Driver(err)
      }
    }
  }
  let left = relation_index_violations(
    storage,
    introspect_database_catalog_in_tx(tx),
    other~,
  )
  if !left.is_empty() {
    raise MigrationError::SchemaSuperset(
      declared_model_hash="",
      accepted_model_hash="",
      manifest_mode=SetupManifestMode::Exact,
      violations=left,
      message="the indexes of relations are not as declared after the migration: \{left.map(v => v.reason).join("; ")}",
    )
  }
}

///|
/// The rules of relations that the database does not keep, and the ones it keeps
/// and the schema does not have.
fn relation_index_violations(
  storage : @storage.ERStorage,
  catalog : DatabaseCatalog,
  other~ : Array[String] = names_of_managed_indexes(storage),
) -> Array[SchemaSupersetViolation] {
  let difference = compare_relation_indexes(storage, catalog, other)
  let violation = (
    kind : String,
    record_name : String,
    table_name : String,
    name : String,
    reason : String,
  ) => {
    make_managed_index_violation(
      kind,
      table_name,
      name,
      record_name,
      reason,
      record_name=Some(record_name),
    )
  }
  let out : Array[SchemaSupersetViolation] = []
  for change in difference.changes {
    let index = change.index
    guard index.unique else { continue }
    let rule = "that \{rule_of_index(index)}"
    out.push(
      match change.change_type {
        Removed =>
          violation(
            "extra-relation-index",
            change.record_name,
            index.table_name,
            index.name,
            "the index '\{index.name}' on '\{index.table_name}' keeps the rule \{rule}, which the relation '\{change.record_name}' does not have",
          )
        _ =>
          violation(
            "missing-relation-index",
            change.record_name,
            index.table_name,
            index.name,
            "the relation '\{change.record_name}' has the rule \{rule}, and no index on '\{index.table_name}' keeps it. A migration makes it, also one to the same schema",
          )
      },
    )
  }
  for pair in difference.stricter {
    let (index, record_name) = pair
    out.push(
      violation(
        "extra-relation-index",
        record_name,
        index.table_name,
        index.name,
        "the unique index '\{index.name}' on '\{index.table_name}' refuses links that the relation '\{record_name}' allows",
      ),
    )
  }
  out
}

///|
/// Whether a computation makes or deletes rows, and not only writes columns.
fn ComputationManifest::writes_whole_rows(self : ComputationManifest) -> Bool {
  self.target_kind is ("entity" | "relation") || self.decides_existence()
}

///|
/// Where rows are that computations make or delete.
priv struct WrittenByRows {
  /// Tables that get or lose rows.
  tables : Array[String]
  /// Of the tables with the links of such rows in columns, those columns.
  link_columns : Array[(String, String)]
}

///|
/// What is written when `computations` make or delete rows: these, and the links
/// they have, which go with them. With `cascades` also the rows that rely on them,
/// through any number of relations.
fn written_by_rows_of(
  storage : @storage.ERStorage,
  computations : Array[ComputationManifest],
  cascades~ : Bool,
) -> WrittenByRows {
  let table_map = storage.table_map(@kernel.Cap::mint())
  let relations : Array[String] = []
  let entities : Array[String] = []
  for computation in computations {
    let name = computation.target_record
    if table_map.is_relation_or_relation_view(name) {
      relations.push(table_map.resolve_base_relation_name(name))
    } else {
      entities.push(table_map.resolve_base_entity_name(name))
    }
  }
  let is_written = (entity : String) => {
    entities.contains(table_map.resolve_base_entity_name(entity))
  }
  while cascades {
    let reliant = table_map.relations
      .values()
      .filter(r => {
        r.is_target_reliance &&
        (is_written(r.source_entity) || relations.contains(r.source_entity)) &&
        !is_written(r.target_entity)
      })
      .map(r => table_map.resolve_base_entity_name(r.target_entity))
      .collect()
    if reliant.is_empty() {
      break
    }
    entities.append(reliant)
  }
  let out : WrittenByRows = { tables: [], link_columns: [], }
  for entity in entities {
    if table_map.get_entity(entity) is Some(entity) {
      out.tables.push(entity.table_name)
    }
  }
  for name, relation in table_map.relations {
    if !relations.contains(name) &&
      !is_written(relation.source_entity) &&
      !is_written(relation.target_entity) {
      continue
    }
    match relation.layout {
      JoinTable(table_name~, ..) => out.tables.push(table_name)
      InlineForeignKey(host_entity~, fk_column~, ..) =>
        if table_map.get_entity(host_entity) is Some(host) {
          out.link_columns.push((host.table_name, fk_column))
          for column in relation.column_by_property.values() {
            out.link_columns.push((host.table_name, column.column_name))
          }
        }
    }
  }
  out
}

///|
/// The tables that may get, lose or move links by that.
fn WrittenByRows::has_links(self : WrittenByRows, table : String) -> Bool {
  self.tables.contains(table) || self.link_columns.iter().any(c => c.0 == table)
}
