// Links that are in the database under a name the next version does not have. A relation
// is known by its name, and is kept under it or under that of an end; with another name it
// is another relation, that has no links, and the ones there are would not be read any more.

///|
/// `entries` links of `relation` that no relation of the next version reads, and where.
#derive(Eq, Debug)
pub(all) struct UnclaimedLinks {
  relation : String
  place : String
  entries : Int64
}

///|
/// What becomes of links the next version has no relation for. To keep the name is to
/// declare it: nothing is asked then.
#derive(Eq, Debug)
pub(all) enum UnclaimedLinksDecision {
  /// They are links of the relation `to` of the next version, that is the same but for its
  /// name and the names of its ends.
  RenameTo(to~ : String)
  /// They are deleted, all `entries` of them. The rows they link stay.
  Discard(entries~ : Int64)
}

///|
/// What a migration has done with links the schema has no relation for.
#derive(Eq, Debug)
pub(all) struct SettledUnclaimedLinks {
  relation : String
  decision : UnclaimedLinksDecision
  entries : Int64
}

///|
/// Where the links of a relation are.
#derive(Eq)
priv enum LinkStore {
  /// A table of their own.
  Own(String)
  /// A column of the table of one of the two records.
  Column(table~ : String, column~ : String)
  /// The table of a merged relation, by the name of the input.
  Input(String)
}

///|
fn LinkStore::table(self : LinkStore) -> String {
  match self {
    Own(table) | Column(table~, ..) | Input(table) => table
  }
}

///|
priv struct LinksLeft {
  relation : String
  store : LinkStore
  entries : Int64
}

///|
fn LinksLeft::rows(self : LinksLeft) -> @unclaimed_rows.Rows {
  {
    place: match self.store {
      Own(table) => Table(table)
      Column(table~, column~) => Column(table~, column~)
      Input(table) => Input(table~, input=self.relation, links=true)
    },
    entries: self.entries,
  }
}

///|
fn unclaimed_links_key(relation : String) -> String {
  "unclaimed-links:\{relation}"
}

///|
fn LinksLeft::told(self : LinksLeft) -> UnclaimedLinks {
  { relation: self.relation, place: self.rows().text(), entries: self.entries, }
}

///|
fn unclaimed_links_error(found : Array[UnclaimedLinks]) -> MigrationError {
  UnclaimedLinks(
    found~,
    message="Cannot migrate: the database has links that no relation of the next version would read: \{found.map(l => "'\{l.relation}': \{l.place}").join("; ")}. Nothing of them was changed. Declare the relation as it was, by the same name, or generate the diff again and decide on each with `UnclaimedLinks`: they are those of a relation that has another name now, or they are discarded",
  )
}

///|
fn MigrationManifest::relation(
  self : MigrationManifest,
  name : String,
) -> RelationManifest? {
  self.relations.iter().find_first(r => r.name == name)
}

///|
fn MigrationManifest::computes_relation(
  self : MigrationManifest,
  name : String,
) -> Bool {
  self.computations
  .iter()
  .any(c => c.target_kind == "relation" && c.target_record == name)
}

///|
fn MigrationManifest::has_table(
  self : MigrationManifest,
  name : String,
) -> Bool {
  self.storage.tables.iter().any(t => t.table_name == name)
}

///|
/// Where `self` has the links of `name`. `None`: it is made of others, or there is none.
fn MigrationManifest::link_store(
  self : MigrationManifest,
  name : String,
) -> LinkStore? {
  guard self.relation(name) is Some(relation) && relation.filtered_json is None else {
    return None
  }
  let own = @core.readable_physical_identifier("rel", name)
  if self.storage.tables
    .iter()
    .any(t => t.table_name == own && t.kind != "entity") {
    return Some(Own(own))
  }
  guard self.storage.records
    .iter()
    .find_first(r => r.record_name == name && r.kind.has_prefix("relation"))
    is Some(record) &&
    record.table_name is Some(table) else {
    return None
  }
  if record.layout_kind == Some("InlineForeignKey") {
    guard record.attributes is [column, ..] else { return None }
    return Some(Column(table~, column=column.column_name))
  }
  // One that is made of others is in the same table as they are, and has no rows itself.
  if relation.merged_json is None &&
    self.storage.tables
    .iter()
    .any(t => t.table_name == table && t.has_discriminator) {
    Some(Input(table))
  } else {
    None
  }
}

///|
/// Whether links of the one can be links of the other: all but the names is the same.
fn RelationManifest::same_links(
  self : RelationManifest,
  other : RelationManifest,
) -> Bool {
  let renamed = {
    ..self,
    name: other.name,
    source_property: other.source_property,
    target_property: other.target_property,
    layout_json: other.layout_json,
  }
  is_same_json(
    Some(relation_manifest_to_json(renamed)),
    Some(relation_manifest_to_json(other)),
  )
}

///|
/// The table with the rows of an end.
fn MigrationManifest::table_of(
  self : MigrationManifest,
  record : String,
) -> String? {
  find_storage_record(self, record).bind(r => r.table_name)
}

///|
/// Whether the relation of `next` that has the name of `before` goes between other rows: its
/// ends are in other tables. A view of a record is in the table of the record.
fn has_other_ends(
  previous : MigrationManifest,
  next : MigrationManifest,
  before : RelationManifest,
) -> Bool {
  next.relation(before.name) is Some(now) &&
  (
    previous.table_of(before.source) != next.table_of(now.source) ||
    previous.table_of(before.target) != next.table_of(now.target)
  )
}

///|
/// The relation of `next` that is `before` with its ends the other way round: an end has the
/// name it had, and is on the other side. Each link would be read from the wrong one. It is the
/// one with the name of `before`, or a new one where there is none. `None`
/// where the relation has no sides, before or now, and
/// where the links are in a column that says itself which end it is of, and the relation is
/// known by the name it had.
fn turned_round(
  previous : MigrationManifest,
  next : MigrationManifest,
  before : RelationManifest,
) -> RelationManifest? {
  guard !before.is_symmetric &&
    before.filtered_json is None &&
    previous.link_store(before.name) is Some(store) else {
    return None
  }
  match next.relation(before.name) {
    Some(now) =>
      if is_the_other_way_round(previous, next, before, now) &&
        !(store is Column(..) && next.link_store(now.name) == Some(store)) {
        Some(now)
      } else {
        None
      }
    None =>
      next.relations
      .iter()
      .find_first(now => {
        previous.relation(now.name) is None &&
        is_the_other_way_round(previous, next, before, now)
      })
  }
}

///|
fn is_the_other_way_round(
  previous : MigrationManifest,
  next : MigrationManifest,
  before : RelationManifest,
  now : RelationManifest,
) -> Bool {
  next.table_of(now.source) == previous.table_of(before.target) &&
  next.table_of(now.target) == previous.table_of(before.source) &&
  (
    now.source_property == before.target_property ||
    now.target_property == before.source_property
  ) &&
  now.filtered_json is None &&
  !before.is_symmetric &&
  !now.is_symmetric
}

///|
/// The records whose rows `name` has: a view has those of its base, and what is merged those of
/// its inputs. Two inputs of one table have none in common.
fn MigrationManifest::rows_of(
  self : MigrationManifest,
  name : String,
) -> Array[String] {
  let out = []
  let seen : Map[String, Bool] = Map([])
  let left = [name]
  while left.pop() is Some(name) {
    if seen.contains(name) {
      continue
    }
    seen[name] = true
    let (filtered, merged) = if self.entities
      .iter()
      .find_first(e => e.name == name)
      is Some(entity) {
      (entity.filtered_json, entity.merged_json)
    } else if self.relation(name) is Some(relation) {
      (relation.filtered_json, relation.merged_json)
    } else {
      (None, None)
    }
    match (filtered, merged) {
      (
        Some(
          Object({ "base_entity": String(base), .. })
          | Object({ "base_relation": String(base), .. }),
        ),
        _,
      ) => left.push(base)
      (
        _,
        Some(
          Object({ "input_entities": Array(inputs), .. })
          | Object({ "input_relations": Array(inputs), .. }),
        ),
      ) =>
        for input in inputs {
          if input is String(input) {
            left.push(input)
          }
        }
      _ => out.push(name)
    }
  }
  out
}

///|
/// The end of `now`, by the record and the property, that another relation of `previous` had, on
/// the same rows, whatever name they had there. Who
/// reads that end reads the links of `now` where those of the other were. A view and a relation
/// made of others have no links themselves.
///
/// Links in a column are in one that has its name from the property: there two records of one
/// table are in each other's way without a row in common.
fn end_of_another(
  previous : MigrationManifest,
  next : MigrationManifest,
  now : RelationManifest,
) -> (String, String)? {
  let is_end_of = (end : (String, String), r : RelationManifest) => {
    let rows = next.rows_of(end.0)
    let in_a_column = previous.link_store(r.name) is Some(Column(..))
    let same = (record, property) => {
      property == end.1 &&
      (
        previous.rows_of(record).iter().any(name => rows.contains(name)) ||
        (in_a_column && previous.table_of(record) == next.table_of(end.0))
      )
    }
    same(r.source, r.source_property) || same(r.target, r.target_property)
  }
  let had = end => {
    previous.relations
    .iter()
    .any(r => {
      r.name != now.name &&
      previous.link_store(r.name) is Some(_) &&
      is_end_of(end, r)
    })
  }
  let has = end => previous.relation(now.name) is Some(r) && is_end_of(end, r)
  if now.filtered_json is Some(_) || now.merged_json is Some(_) {
    return None
  }
  [(now.source, now.source_property), (now.target, now.target_property)]
  .iter()
  .find_first(end => had(end) && !has(end))
}

///|
/// Whether `before` goes between rows of one table, stays where it is in `next` by its name, and
/// has two other names for its ends: which of them is that of which end, nothing tells.
fn has_two_new_ends(
  previous : MigrationManifest,
  next : MigrationManifest,
  before : RelationManifest,
) -> Bool {
  next.relation(before.name) is Some(now) &&
  !before.is_symmetric &&
  !now.is_symmetric &&
  previous.link_store(before.name) is Some(store) &&
  !(store is Column(..)) &&
  next.link_store(before.name) == Some(store) &&
  previous.table_of(before.source) == previous.table_of(before.target) &&
  !has_other_ends(previous, next, before) &&
  [now.source_property, now.target_property]
  .iter()
  .all(name => name != before.source_property && name != before.target_property)
}

///|
/// Whether links of `before` could be read as something else than they are.
fn is_in_doubt(
  previous : MigrationManifest,
  next : MigrationManifest,
  before : RelationManifest,
) -> Bool {
  turned_round(previous, next, before) is Some(_) ||
  (
    next.relation(before.name) is Some(now) &&
    end_of_another(previous, next, now) is Some(_)
  ) ||
  has_two_new_ends(previous, next, before)
}

///|
/// The relations whose links stay where they are and would be read as something else, whatever
/// is decided on them. One without links is such a relation only where its table cannot be made
/// for the records it goes between now.
async fn misread_links(
  dialect : @driver.Dialect,
  query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow] raise @driver.DriverError,
  catalog : DatabaseCatalog,
  previous : MigrationManifest,
  next : MigrationManifest,
) -> Array[(RelationManifest, LinkStore, StorageBlockingChange)] raise MigrationError {
  let out : Array[(RelationManifest, LinkStore, StorageBlockingChange)] = []
  for before in previous.relations {
    guard previous.link_store(before.name) is Some(store) else { continue }
    let as_it_was = "Declare it as it was: source '\{before.source}.\{before.source_property}', target '\{before.target}.\{before.target_property}'"
    let in_doubt = if turned_round(previous, next, before) is Some(now) {
      let twice = if now.name == before.name {
        ""
      } else {
        ", or migrate twice: to a schema with neither of them first, which discards its links, and to one with '\{now.name}' after that"
      }
      Some(
        "the ends of the relation '\{before.name}' are the other way round\{if now.name == before.name { "" } else { " in '\{now.name}'" }}: its links go from '\{before.source}.\{before.source_property}' to '\{before.target}.\{before.target_property}', and would be read from the wrong end. Which end is the source means nothing by itself. \{as_it_was}\{twice}",
      )
    } else if next.relation(before.name) is Some(now) &&
      end_of_another(previous, next, now) is Some((record, property)) {
      Some(
        "the relation '\{before.name}' has the end '\{record}.\{property}' now, which was that of another relation: whether its links go with its name or with its ends, nothing tells. \{as_it_was}. For another name of the end, take one that no relation had, or first migrate to a schema in which '\{record}.\{property}' is gone",
      )
    } else if has_two_new_ends(previous, next, before) {
      Some(
        "the relation '\{before.name}' goes between rows of one table, and both its ends have other names: which is which, nothing tells, and its links may be read from the wrong end. \{as_it_was}. To give both another name, migrate twice, with one of them each time",
      )
    } else {
      None
    }
    let has_links = in_doubt is Some(_) &&
      count_links(dialect, query, catalog, before.name, store) > 0L
    let reason = if in_doubt is Some(reason) && has_links {
      reason
    } else if next.link_store(before.name) == Some(store) &&
      !(store is Column(..)) &&
      has_other_ends(previous, next, before) &&
      !previous.can_give_up_links(next, before.name, store) {
      "the relation '\{before.name}' goes between other records than before, and its links cannot be given up by themselves: they are the output of a computation, those of an input of a merged relation or of one, or other relations have an end on them. Leave its ends as they were, or give the relation another name, and its inputs"
    } else {
      continue
    }
    out.push(
      (
        before,
        store,
        {
          kind: UnsupportedDestructiveSchemaChange,
          logical_path: before.name,
          computation_id: None,
          old_physical_path: Some(store.table()),
          new_physical_path: next.link_store(before.name).map(LinkStore::table),
          reason,
        },
      ),
    )
  }
  out
}

///|
/// Whether the table with the links of `relation` can be made anew, without them.
fn MigrationManifest::can_give_up_links(
  previous : MigrationManifest,
  next : MigrationManifest,
  relation : String,
  store : LinkStore,
) -> Bool {
  store is Own(table) &&
  !previous.computes_relation(relation) &&
  !next.computes_relation(relation) &&
  !previous.is_end_of_a_relation(previous.read_as(relation)) &&
  ![previous, next]
  .iter()
  .any(model => {
    model.storage.tables
    .iter()
    .any(t => t.table_name == table && t.has_discriminator)
  })
}

///|
/// The relations that links are of or go between, by all the names they are read under.
fn MigrationManifest::is_end_of_a_relation(
  self : MigrationManifest,
  names : Array[String],
) -> Bool {
  self.relations
  .iter()
  .any(r => names.contains(r.source) || names.contains(r.target))
}

///|
/// The names under which the rows of the relation `name` are read, or of all relations in
/// `table`.
fn MigrationManifest::read_as(
  self : MigrationManifest,
  name : String,
  table~ : String? = None,
) -> Array[String] {
  let out = [name]
  if table is Some(table) {
    for r in self.storage.records {
      if r.table_name == Some(table) && !out.contains(r.record_name) {
        out.push(r.record_name)
      }
    }
  }
  let mut more = true
  while more {
    more = false
    for r in self.relations {
      if r.filtered_json is Some(Object({ "base_relation": String(base), .. })) &&
        out.contains(base) &&
        !out.contains(r.name) {
        out.push(r.name)
        more = true
      }
    }
  }
  out
}

///|
/// The relations of `previous` whose links `next` does not read where they are, or reads
/// as those of another. Not the output of a computation, which its removal is refused for,
/// nor a relation that others have an end on. What `misread_links` refuses may be among them.
fn retired_links(
  previous : MigrationManifest,
  next : MigrationManifest,
) -> Array[(String, LinkStore)] {
  let out : Array[(String, LinkStore)] = []
  for r in previous.relations {
    guard previous.link_store(r.name) is Some(store) else { continue }
    let there = next.link_store(r.name)
    if there == Some(store) {
      if has_other_ends(previous, next, r) &&
        previous.can_give_up_links(next, r.name, store) {
        out.push((r.name, store))
      }
      continue
    }
    let is_left = match store {
      Input(table) => next.has_table(table)
      Own(table) =>
        !next.has_table(table) &&
        !(there is Some(Column(..))) &&
        !previous.computes_relation(r.name) &&
        !previous.is_end_of_a_relation(previous.read_as(r.name))
      // In another table: the links would have to move, which is refused as such.
      Column(table~, ..) =>
        next.has_table(table) &&
        !previous.computes_relation(r.name) &&
        (
          there is None ||
          (there is Some(Column(table=now, ..)) && now == table)
        )
    }
    if is_left {
      out.push((r.name, store))
    }
  }
  out
}

///|
/// The relations of `next` that can take over the links of `relation`.
fn links_can_go_to(
  previous : MigrationManifest,
  next : MigrationManifest,
  relation : String,
  store : LinkStore,
) -> Array[String] {
  guard previous.relation(relation) is Some(before) else { return [] }
  if previous.computes_relation(relation) {
    return []
  }
  let out = []
  for r in next.relations {
    if (previous.relation(r.name) is None || r.name == relation) &&
      before.same_links(r) &&
      !is_the_other_way_round(previous, next, before, r) &&
      end_of_another(previous, next, { ..r, name: relation, }) is None &&
      !next.computes_relation(r.name) &&
      next.link_store(r.name) is Some(there) {
      let fits = match (store, there) {
        (Own(_), Own(table)) => !previous.has_table(table)
        (Column(table~, ..), Column(table=now, ..)) => table == now
        (Input(table), Input(now)) => table == now
        _ => false
      }
      if fits {
        out.push(r.name)
      }
    }
  }
  out
}

///|
/// The relations of `next` that have other links than before once it is decided on those of
/// `relation`.
fn touched_by_links_of(
  previous : MigrationManifest,
  next : MigrationManifest,
  relation : String,
) -> Array[String] {
  let store = previous.link_store(relation)
  let out = match store {
    Some(store) => links_can_go_to(previous, next, relation, store)
    None => []
  }
  let before = previous.relation(relation)
  for r in next.relations {
    let is_new = previous.relation(r.name) is None || r.name == relation
    let same_ends = before is Some(before) &&
      before.source == r.source &&
      before.target == r.target
    let reads_all = r.merged_json is Some(_) &&
      (
        store is None ||
        (
          store is Some(store) &&
          next.storage.records
          .iter()
          .any(s => {
            s.record_name == r.name && s.table_name == Some(store.table())
          })
        )
      )
    // An input of a merged relation is in the table that goes.
    let was_there = store is Some(Own(table)) &&
      previous.storage.records
      .iter()
      .any(s => s.record_name == r.name && s.table_name == Some(table))
    if ((is_new && same_ends) || reads_all || was_there) &&
      !out.contains(r.name) {
      out.push(r.name)
    }
  }
  out
}

///|
/// How many links of `relation` there are in `store`.
async fn count_links(
  dialect : @driver.Dialect,
  query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow] raise @driver.DriverError,
  catalog : DatabaseCatalog,
  relation : String,
  store : LinkStore,
) -> Int64 raise MigrationError {
  guard catalog.tables.get(store.table()) is Some(there) else { return 0L }
  let table = dialect.quote_identifier(store.table())
  let (sql, params) : (String, Array[@driver.SqlValue]) = match store {
    Own(_) => ("SELECT COUNT(*) AS \"n\" FROM \{table}", [])
    Column(column~, ..) =>
      if there.columns.contains(column) {
        (
          "SELECT COUNT(\{dialect.quote_identifier(column)}) AS \"n\" FROM \{table}",
          [],
        )
      } else {
        return 0L
      }
    Input(_) =>
      (
        "SELECT COUNT(*) AS \"n\" FROM \{table} WHERE \{dialect.quote_identifier(@storage.merged_type_column_name)} = \{dialect.placeholder(1)}",
        [Text(relation)],
      )
  }
  let rows = query(sql, params) catch {
    err => raise MigrationError::Driver(err)
  }
  guard rows is [row, ..] && row.get("n") is Some(Int(n)) else { return 0L }
  n
}

///|
/// All links the next version does not read, also where there is none of a relation that is
/// gone.
async fn find_links_left(
  dialect : @driver.Dialect,
  query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow] raise @driver.DriverError,
  catalog : DatabaseCatalog,
  previous : MigrationManifest,
  next : MigrationManifest,
  storage : @storage.ERStorage,
) -> Array[LinksLeft] raise MigrationError {
  let out : Array[LinksLeft] = []
  for left in retired_links(previous, next) {
    let (relation, store) = left
    // Counted below, with those of names that `previous` does not have either.
    if store is Input(_) {
      continue
    }
    guard catalog.tables.get(store.table()) is Some(there) else { continue }
    if store is Column(column~, ..) && !there.columns.contains(column) {
      continue
    }
    let entries = count_links(dialect, query, catalog, relation, store)
    out.push({ relation, store, entries, })
  }
  for rows in unclaimed_inputs(dialect, query, storage) {
    if rows.place is Input(table~, input~, links=true) {
      out.push({ relation: input, store: Input(table), entries: rows.entries, })
    }
  }
  out
}

///|
async fn unclaimed_inputs(
  dialect : @driver.Dialect,
  query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow] raise @driver.DriverError,
  storage : @storage.ERStorage,
) -> Array[@unclaimed_rows.Rows] raise MigrationError {
  @unclaimed_rows.of_no_input(
    dialect,
    query,
    storage.table_map(@kernel.Cap::mint()),
  ) catch {
    err => raise MigrationError::Driver(err)
  }
}

///|
/// Whether `blocking` says of the links `left` what is asked for now, or what is of no
/// matter as there are none.
fn is_about_links(blocking : StorageBlockingChange, left : LinksLeft) -> Bool {
  match left.store {
    Own(_) => left.entries > 0L && blocking.logical_path == left.relation
    Column(table~, column~) =>
      blocking.logical_path == left.relation ||
      (
        blocking.kind is UnsupportedDestructiveSchemaChange &&
        blocking.old_physical_path == Some("\{table}.\{column}")
      )
    Input(_) => false
  }
}

///|
/// What an operator has to decide on before the database goes over to `next`.
fn LinksLeft::requirement(
  self : LinksLeft,
  previous : MigrationManifest,
  next : MigrationManifest,
) -> MigrationDecisionRequirement {
  let rename_to = links_can_go_to(previous, next, self.relation, self.store)
  let is_other = previous.relation(self.relation) is Some(before) &&
    has_other_ends(previous, next, before)
  let ways = if is_other {
    let to = rename_to
      .map(r => "they are those of '\{r}' from now on, or ")
      .join("")
    "The relation goes between other records now, and these are links of the ones before: \{to}they are discarded"
  } else if next.relation(self.relation) is Some(_) &&
    !rename_to.contains(self.relation) {
    "It has a relation of this name whose links are in another place, and links are not moved from one to the other. Discard them, or leave the relation as it was"
  } else if !rename_to.is_empty() {
    let ends = rename_to.map(r => {
      if previous.relation(self.relation) is Some(before) &&
        next.relation(r) is Some(now) &&
        !now.is_symmetric &&
        previous.table_of(before.source) == previous.table_of(before.target) {
        ": a link from '\{before.source}.\{before.source_property}' to '\{before.target}.\{before.target_property}' is one from '\{now.source}.\{now.source_property}' to '\{now.target}.\{now.target_property}' then"
      } else {
        ""
      }
    })
    let to = rename_to.mapi((i, r) => "'\{r}'\{ends[i]}").join(" or ")
    "They are those of \{to} from now on, or they are discarded"
  } else if previous.relation(self.relation) is None {
    "The version before does not have it either. Discard them, or migrate to a schema that has it again and give it its new name after that"
  } else {
    "No new relation is the same but for its names. Discard them, or give the relation its new name first and change the rest of it after that"
  }
  UnclaimedLinks(
    relation=self.relation,
    place=self.rows().text(),
    entries=self.entries,
    rename_to~,
    reason="no relation of the next version would read \{self.rows().text()}. \{ways}. The relation keeps them where it is declared as it was, by the same name",
  )
}

///|
/// Raises `UnclaimedLinks` for what `requirements` ask for and `decided` does not have.
fn require_links_decided(
  requirements : Array[MigrationDecisionRequirement],
  decided : Map[String, Bool],
) -> Unit raise MigrationError {
  let left : Array[UnclaimedLinks] = []
  for requirement in requirements {
    if requirement is UnclaimedLinks(relation~, place~, entries~, ..) &&
      !decided.contains(unclaimed_links_key(relation)) {
      left.push({ relation, place, entries, })
    }
  }
  if !left.is_empty() {
    raise unclaimed_links_error(left)
  }
}

///|
/// Checks a decision on links against what is asked for.
fn validate_links_decision(
  relation : String,
  decision : UnclaimedLinksDecision,
  requirement : MigrationDecisionRequirement?,
  approved : MigrationDiff,
  previous : MigrationManifest,
  next : MigrationManifest,
) -> Unit raise MigrationError {
  let refuse = (why : String) => {
    MigrationError::InvalidApprovedDiff(
      message="The decision on the links of '\{relation}' \{why}",
    )
  }
  guard requirement is Some(UnclaimedLinks(entries~, rename_to~, ..)) else {
    raise refuse(
      "matches no required review item: there are none that the next version would not read. Generate the diff again",
    )
  }
  match decision {
    RenameTo(to~) => {
      if !rename_to.contains(to) {
        raise refuse(
          "gives them to '\{to}', which is not one of the relations that can take them: \{if rename_to.is_empty() { "there is none" } else { rename_to.join(", ") }}",
        )
      }
      if approved.decisions
        .iter()
        .any(d => {
          d is UnclaimedLinks(relation=other, decision=RenameTo(to=also), ..) &&
          other != relation &&
          also == to
        }) {
        raise refuse("gives them to '\{to}', and so does another decision")
      }
    }
    Discard(entries=approved) => {
      if approved != entries {
        raise refuse(
          "discards \{approved} of them, and there are \{entries}. Generate the diff again",
        )
      }
      if previous.link_store(relation) is Some(Input(table)) &&
        next.is_end_of_a_relation(next.read_as(relation, table=Some(table))) {
        raise refuse(
          "discards them, and other relations have an end on relations of the same table. Delete them with the version that has them",
        )
      }
    }
  }
}

///|
/// Keeps others from adding links until the transaction ends. To be before the first query,
/// as is `lock_unfinished_work_in_tx`.
async fn lock_links_in_tx(
  tx : &@driver.TransactionConn,
  catalog : DatabaseCatalog,
  previous : MigrationManifest,
  next : MigrationManifest,
) -> Unit raise @driver.DriverError {
  guard tx.dialect() is Postgres else { return }
  let tables : Array[String] = []
  let stores = retired_links(previous, next).map(left => left.1)
  for r in previous.relations {
    if previous.link_store(r.name) is Some(store) &&
      is_in_doubt(previous, next, r) {
      stores.push(store)
    }
  }
  for store in stores {
    let table = store.table()
    if catalog.tables.contains(table) && !tables.contains(table) {
      tables.push(table)
    }
  }
  if !tables.is_empty() {
    tables.sort()
    let _ = tx.execute(
      "LOCK TABLE \{tables.map(t => tx.dialect().quote_identifier(t)).join(", ")} IN SHARE ROW EXCLUSIVE MODE",
      [],
    )
  }
}

///|
/// Does with the links what `approved_diff` says. Links that have come since and that it
/// does not decide on, or that are more or fewer than it discards, fail the transaction.
///
/// Before the tables are changed: the ones that go have the rules of the version before.
async fn settle_links_in_tx(
  tx : &@driver.TransactionConn,
  storage : @storage.ERStorage,
  previous : MigrationManifest,
  next : MigrationManifest,
  approved_diff : MigrationDiff,
) -> Array[SettledUnclaimedLinks] raise MigrationError {
  let d = tx.dialect()
  let catalog = introspect_database_catalog_in_tx(tx)
  let found = find_links_left(
    d,
    (sql, params) => tx.query(sql, params),
    catalog,
    previous,
    next,
    storage,
  )
  // Links that have come since: the diff had none that would be misread.
  let misread = misread_links(
    d,
    (sql, params) => tx.query(sql, params),
    catalog,
    previous,
    next,
  )
  if misread is [(relation, store, blocking), ..] {
    let entries = count_links(
      d,
      (sql, params) => tx.query(sql, params),
      catalog,
      relation.name,
      store,
    )
    raise UnclaimedLinks(
      found=[LinksLeft::{ relation: relation.name, store, entries, }.told()],
      message="Cannot migrate: links have come since the diff was made. \{blocking.reason}",
    )
  }
  let decided : Map[String, UnclaimedLinksDecision] = Map([])
  for decision in approved_diff.decisions {
    if decision is UnclaimedLinks(relation~, decision~, ..) {
      decided[relation] = decision
    }
  }
  let undecided = found.filter(l => {
    l.entries > 0L && !decided.contains(l.relation)
  })
  if !undecided.is_empty() {
    raise unclaimed_links_error(undecided.map(LinksLeft::told))
  }
  let q = name => d.quote_identifier(name)
  let kind = q(@storage.merged_type_column_name)
  let run = async fn(
    sql : String,
    params : Array[@driver.SqlValue],
  ) -> Unit raise MigrationError {
    let _ = tx.execute(sql, params) catch {
      err => raise MigrationError::Driver(err)
    }
  }
  let out : Array[SettledUnclaimedLinks] = []
  for left in found {
    let decision = decided.get(left.relation)
    if decision is Some(Discard(entries~)) && entries != left.entries {
      raise unclaimed_links_error([left.told()])
    }
    match left.store {
      Own(table) => {
        // One without links is asked for as a record that is removed.
        guard decision is Some(_) || next.has_table(table) else { continue }
        if decision is Some(RenameTo(to~)) &&
          next.link_store(to) is Some(Own(new_table)) {
          let columns = next.storage.tables
            .iter()
            .find_first(t => t.table_name == new_table)
            .map(t => t.columns.map(c => q(c.column_name)).join(", "))
            .unwrap_or("")
          run(
            "INSERT INTO \{q(new_table)} (\{columns}) SELECT \{columns} FROM \{q(table)}",
            [],
          )
        }
        run("DROP TABLE \{q(table)}", [])
        // For links between other records, that it refers to.
        if find_join_relation_mapping_by_table(
            storage.table_map(@kernel.Cap::mint()),
            table,
          )
          is Some(mapping) {
          let create = storage.join_table_ddl(@kernel.Cap::mint(), mapping) catch {
            err => raise MigrationError::Storage(err)
          }
          if create is Some(create) {
            run(create, [])
          }
          for index in mapping.structural_indexes(storage.schema_dialect) {
            run(index.ddl(d), [])
          }
        }
      }
      Column(table~, column~) => {
        if decision is Some(RenameTo(to~)) &&
          next.link_store(to) is Some(Column(column=new_column, ..)) &&
          new_column != column {
          // Another relation may have the column from now on.
          run(
            "UPDATE \{q(table)} SET \{q(new_column)} = \{q(column)}, \{q(column)} = NULL WHERE \{q(column)} IS NOT NULL",
            [],
          )
        }
        let of = (model : MigrationManifest) => {
          model.storage.tables
          .iter()
          .find_first(t => t.table_name == table)
          .bind(t => t.columns.iter().find_first(c => c.column_name == column))
        }
        let now = of(next)
        if now is None {
          drop_column_in_tx(tx, catalog, table, column)
        } else if now is Some(now) &&
          of(previous) is Some(before) &&
          before.references_table != now.references_table {
          // It refers to the rows of another record from now on.
          drop_column_in_tx(tx, catalog, table, column)
          let added = compile_added_column(
            storage,
            table,
            column,
            match d {
              Sqlite => now.sqlite_type
              Postgres => now.postgres_type
            },
          )
          run(added.add, [])
          for index in added.indexes {
            run(index.1, [])
          }
        } else if decision is Some(Discard(..)) {
          run("UPDATE \{q(table)} SET \{q(column)} = NULL", [])
        }
      }
      Input(table) =>
        match decision {
          Some(RenameTo(to~)) =>
            run(
              "UPDATE \{q(table)} SET \{kind} = \{d.placeholder(1)} WHERE \{kind} = \{d.placeholder(2)}",
              [Text(to), Text(left.relation)],
            )
          Some(Discard(..)) =>
            run("DELETE FROM \{q(table)} WHERE \{kind} = \{d.placeholder(1)}", [
              Text(left.relation),
            ])
          None => ()
        }
    }
    if decision is Some(decision) {
      out.push({ relation: left.relation, decision, entries: left.entries, })
    }
  }
  out
}

///|
/// Takes a column away, with its indexes: SQLite keeps a column that has one. PostgreSQL takes them
/// away itself, and a statement with their bare names could reach those of another application.
async fn drop_column_in_tx(
  tx : &@driver.TransactionConn,
  catalog : DatabaseCatalog,
  table : String,
  column : String,
) -> Unit raise MigrationError {
  let q = name => tx.dialect().quote_identifier(name)
  let statements = []
  if tx.dialect() is Sqlite && catalog.tables.get(table) is Some(there) {
    for name, index in there.indexes {
      if index.definition.contains(q(column)) {
        statements.push("DROP INDEX IF EXISTS \{q(name)}")
      }
    }
  }
  statements.push("ALTER TABLE \{q(table)} DROP COLUMN \{q(column)}")
  for sql in statements {
    let _ = tx.execute(sql, []) catch {
      err => raise MigrationError::Driver(err)
    }
  }
}

///|
/// Raises `UnclaimedLinks` where the database has rows that nothing of `storage` reads.
async fn refuse_unclaimed_rows(
  driver : &@driver.DatabaseDriver,
  storage : @storage.ERStorage,
  refused : String,
) -> Unit raise MigrationError {
  let found = @unclaimed_rows.left_behind(
    driver.dialect(),
    (sql, params) => driver.query(sql, params),
    storage.table_map(@kernel.Cap::mint()),
  ) catch {
    err => raise MigrationError::Driver(err)
  }
  if !found.is_empty() {
    raise UnclaimedLinks(
      found=found.map(rows => {
        relation: match rows.place {
          Input(input~, ..) => input
          Table(table) => table
          Column(column~, ..) => column
          Elsewhere(table~, column~, ..) => "\{table}.\{column}"
        },
        place: rows.text(),
        entries: rows.entries,
      }),
      message=@unclaimed_rows.message(refused, "the schema", found),
    )
  }
}
