///|
/// Stack-local per-batch view membership ledger deduplicating `enter`/`stay`/`leave`
/// view events across nested write hooks (zero global mutable state, Perceus-safe).
priv struct MembershipLedger {
  states : Map[String, Bool]
}

///|
fn MembershipLedger::new() -> MembershipLedger {
  { states: Map([]), }
}

///|
fn ledger_entry_key(view_name : String, record_id : String) -> String {
  view_name + "\u0000" + record_id
}

///|
fn MembershipLedger::get(
  self : MembershipLedger,
  view_name : String,
  record_id : String,
) -> Bool? {
  self.states.get(ledger_entry_key(view_name, record_id))
}

///|
fn MembershipLedger::set(
  self : MembershipLedger,
  view_name : String,
  record_id : String,
  is_member : Bool,
) -> Unit {
  self.states.set(ledger_entry_key(view_name, record_id), is_member)
}

///|
/// Canonical event `record_id` for a link of an `InlineForeignKey` relation.
fn inline_link_key(source_id : String, target_id : String) -> String {
  source_id + "->" + target_id
}

///|
/// Builds a logical relation link `Record` for an `InlineForeignKey` relation edge.
fn make_inline_link_record(source_id : String, target_id : String) -> Record {
  let fields : Map[String, @driver.SqlValue] = Map([])
  fields.set("source_id", @driver.SqlValue::Text(source_id))
  fields.set("target_id", @driver.SqlValue::Text(target_id))
  Record::new(fields~)
}

///|
fn populated_keys_of_record(rec : Record) -> Array[String] {
  let keys : Array[String] = []
  rec.fields.each(fn(k, v) { if !v.is_null() { keys.push(k) } })
  keys.sort()
  keys
}

///|
/// Resolves an entity name or `FilteredEntity` view name to its physical `EntityMapping`
/// plus optional view `resolved_match_exp`.
fn ERStorage::resolve_entity_target(
  self : ERStorage,
  entity_name : String,
) -> (EntityMapping, MatchExp?) raise StorageError {
  match self.table_map.get_entity(entity_name) {
    Some(m) => (m, None)
    None =>
      match self.table_map.get_view(entity_name) {
        Some(v) if v.is_entity_view() =>
          (
            self.require_entity(v.resolved_base_name),
            Some(v.resolved_match_exp),
          )
        _ => raise StorageError::UnknownEntity(entity_name)
      }
  }
}

///|
/// Resolves a relation name or `FilteredRelation` view name to its physical `RelationMapping`
/// plus optional `ViewMapping`.
fn ERStorage::resolve_relation_target(
  self : ERStorage,
  relation_name : String,
) -> (RelationMapping, ViewMapping?) raise StorageError {
  match self.table_map.get_relation(relation_name) {
    Some(r) => (r, None)
    None =>
      match self.table_map.get_view(relation_name) {
        Some(v) if v.is_relation_view() =>
          (self.require_relation(v.resolved_base_name), Some(v))
        _ =>
          raise StorageError::UnknownRelation(
            owner="schema",
            relation=relation_name,
          )
      }
  }
}

///|
/// Keeps `match_exp`, over the table that has the foreign key `rel` is stored
/// as, to the rows that can have a link of `rel`: those of the entity its end
/// is declared on, whether or not they are in the view it may be declared on.
/// The inputs of a merged entity share a table, and in the rows of the others a
/// column of that name belongs to other declarations.
///
/// Every write that looks for hosts by the value of the foreign key, or is given
/// one that may be of another input, asks here, and so does a migration that
/// counts the links a computation is to take over.
pub fn ERStorage::match_foreign_key_hosts(
  self : ERStorage,
  rel : RelationMapping,
  match_exp : MatchExp,
) -> MatchExp {
  guard self.schema.find_relation(rel.relation_name) is Some(declared) else {
    return match_exp
  }
  let mut host = if rel.cardinality == @core.Cardinality::OneToMany {
    declared.target
  } else {
    declared.source
  }
  while self.schema.find_entity(host) is Some({ filtered: Some(view), .. }) {
    host = view.base_entity
  }
  let inputs = merged_inputs_of(
    host,
    self.table_map.merged_entity_inputs,
    self.table_map.merged_entity_members,
  )
  if inputs.is_empty() {
    match_exp
  } else {
    MatchExp::And(
      match_exp,
      MatchExp::In(
        merged_type_column_name,
        inputs.map(input => @driver.SqlValue::Text(input)),
      ),
    )
  }
}

///|
/// The ids, in order, of the rows whose foreign key of `rel` is one of `ids`.
async fn ERStorage::foreign_key_host_ids_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  rel : RelationMapping,
  host_entity : String,
  fk_property : String,
  ids : Array[String],
) -> Array[String] raise StorageError {
  self
  .find_in_tx(
    tx,
    host_entity,
    match_exp=self.match_foreign_key_hosts(
      rel,
      MatchExp::In(fk_property, ids.map(id => @driver.SqlValue::Text(id))),
    ),
    query=AttributeQuery::Fields(["id"]),
    modifier=Some(Modifier::new(order_by=[OrderBy::asc("id")])),
  )
  .filter_map(host => host.id())
}

///|
fn replace_match_atom_key(exp : MatchExp, new_key : String) -> MatchExp {
  match exp {
    MatchExp::Eq(_, v) => MatchExp::Eq(new_key, v)
    MatchExp::Ne(_, v) => MatchExp::Ne(new_key, v)
    MatchExp::Gt(_, v) => MatchExp::Gt(new_key, v)
    MatchExp::Gte(_, v) => MatchExp::Gte(new_key, v)
    MatchExp::Lt(_, v) => MatchExp::Lt(new_key, v)
    MatchExp::Lte(_, v) => MatchExp::Lte(new_key, v)
    MatchExp::IsNull(_) => MatchExp::IsNull(new_key)
    MatchExp::IsNotNull(_) => MatchExp::IsNotNull(new_key)
    MatchExp::In(_, vs) => MatchExp::In(new_key, vs)
    MatchExp::NotIn(_, vs) => MatchExp::NotIn(new_key, vs)
    MatchExp::Like(_, p) => MatchExp::Like(new_key, p)
    MatchExp::NotLike(_, p) => MatchExp::NotLike(new_key, p)
    MatchExp::Contains(_, s) => MatchExp::Contains(new_key, s)
    MatchExp::StartsWith(_, s) => MatchExp::StartsWith(new_key, s)
    MatchExp::EndsWith(_, s) => MatchExp::EndsWith(new_key, s)
    MatchExp::Between(_, lo, hi) => MatchExp::Between(new_key, lo, hi)
    MatchExp::CustomOp(_, op, v) => MatchExp::CustomOp(new_key, op, v)
    other => other
  }
}

///|
fn extract_single_atom_key(exp : MatchExp) -> String? {
  match exp {
    MatchExp::Eq(k, _)
    | MatchExp::Ne(k, _)
    | MatchExp::Gt(k, _)
    | MatchExp::Gte(k, _)
    | MatchExp::Lt(k, _)
    | MatchExp::Lte(k, _)
    | MatchExp::IsNull(k)
    | MatchExp::IsNotNull(k)
    | MatchExp::In(k, _)
    | MatchExp::NotIn(k, _)
    | MatchExp::Like(k, _)
    | MatchExp::NotLike(k, _)
    | MatchExp::Contains(k, _)
    | MatchExp::StartsWith(k, _)
    | MatchExp::EndsWith(k, _)
    | MatchExp::Between(k, _, _)
    | MatchExp::CustomOp(k, _, _) => Some(k)
    _ => None
  }
}

///|
/// Compiles a `FilteredRelation` predicate `exp` against physical `base_rel`,
/// binding `source.*` paths to `src_alias`, `target.*` paths to `tgt_alias`,
/// and direct relation properties to `link_alias_opt` (or `src_alias`/`tgt_alias` id for `InlineForeignKey`).
fn ERStorage::compile_relation_match_exp_with_aliases(
  self : ERStorage,
  base_rel : RelationMapping,
  src_mapping : EntityMapping,
  tgt_mapping : EntityMapping,
  exp : MatchExp,
  link_alias_opt : String?,
  src_alias : String,
  tgt_alias : String,
  params : Array[@driver.SqlValue],
  next_alias : Int32,
) -> (String, Int32) raise StorageError {
  match exp {
    MatchExp::All => ("1 = 1", next_alias)
    MatchExp::And(l, r) => {
      let (ls, n1) = self.compile_relation_match_exp_with_aliases(
        base_rel, src_mapping, tgt_mapping, l, link_alias_opt, src_alias, tgt_alias,
        params, next_alias,
      )
      let (rs, n2) = self.compile_relation_match_exp_with_aliases(
        base_rel, src_mapping, tgt_mapping, r, link_alias_opt, src_alias, tgt_alias,
        params, n1,
      )
      ("(" + ls + " AND " + rs + ")", n2)
    }
    MatchExp::Or(l, r) => {
      let (ls, n1) = self.compile_relation_match_exp_with_aliases(
        base_rel, src_mapping, tgt_mapping, l, link_alias_opt, src_alias, tgt_alias,
        params, next_alias,
      )
      let (rs, n2) = self.compile_relation_match_exp_with_aliases(
        base_rel, src_mapping, tgt_mapping, r, link_alias_opt, src_alias, tgt_alias,
        params, n1,
      )
      ("(" + ls + " OR " + rs + ")", n2)
    }
    MatchExp::Not(inner) => {
      let (s, n1) = self.compile_relation_match_exp_with_aliases(
        base_rel, src_mapping, tgt_mapping, inner, link_alias_opt, src_alias, tgt_alias,
        params, next_alias,
      )
      ("(NOT (" + s + "))", n1)
    }
    MatchExp::RelationMatch(rel_prop, inner) =>
      if rel_prop == "source" {
        self.compile_match_exp_with_alias(
          src_mapping, inner, src_alias, params, next_alias,
        )
      } else if rel_prop == "target" {
        self.compile_match_exp_with_alias(
          tgt_mapping, inner, tgt_alias, params, next_alias,
        )
      } else if rel_prop.has_prefix("source.") {
        self.compile_match_exp_with_alias(
          src_mapping,
          MatchExp::RelationMatch(rel_prop[7:].to_owned(), inner),
          src_alias,
          params,
          next_alias,
        )
      } else if rel_prop.has_prefix("target.") {
        self.compile_match_exp_with_alias(
          tgt_mapping,
          MatchExp::RelationMatch(rel_prop[7:].to_owned(), inner),
          tgt_alias,
          params,
          next_alias,
        )
      } else {
        raise StorageError::UnknownRelation(
          owner=base_rel.relation_name,
          relation=rel_prop,
        )
      }
    MatchExp::RelationLinkMatch(rel_prop, link_m, target_m) =>
      if rel_prop.has_prefix("source.") {
        self.compile_match_exp_with_alias(
          src_mapping,
          MatchExp::RelationLinkMatch(rel_prop[7:].to_owned(), link_m, target_m),
          src_alias,
          params,
          next_alias,
        )
      } else if rel_prop.has_prefix("target.") {
        self.compile_match_exp_with_alias(
          tgt_mapping,
          MatchExp::RelationLinkMatch(rel_prop[7:].to_owned(), link_m, target_m),
          tgt_alias,
          params,
          next_alias,
        )
      } else {
        raise StorageError::UnknownRelation(
          owner=base_rel.relation_name,
          relation=rel_prop,
        )
      }
    MatchExp::FieldRef(left_k, op, right_k) => {
      let resolve_rel_field = fn(
        k : String,
        na_in : Int32,
      ) -> (String, Bool, Int32) raise StorageError {
        if k.has_prefix("source.") {
          match
            self.resolve_scalar_path(
              src_mapping,
              k[7:].to_owned(),
              src_alias,
              params,
              na_in,
            ) {
            ResolvedScalarPath::DirectOrToOne(
              sql_expr~,
              col~,
              next_alias=na,
              ..
            ) => (sql_expr, col.logical_kind == ColumnLogicalKind::Text, na)
            ResolvedScalarPath::ToManyChain(..) =>
              raise StorageError::InvalidQuery(
                "FieldRef does not support to-many relation path '" + k + "'",
              )
          }
        } else if k.has_prefix("target.") {
          match
            self.resolve_scalar_path(
              tgt_mapping,
              k[7:].to_owned(),
              tgt_alias,
              params,
              na_in,
            ) {
            ResolvedScalarPath::DirectOrToOne(
              sql_expr~,
              col~,
              next_alias=na,
              ..
            ) => (sql_expr, col.logical_kind == ColumnLogicalKind::Text, na)
            ResolvedScalarPath::ToManyChain(..) =>
              raise StorageError::InvalidQuery(
                "FieldRef does not support to-many relation path '" + k + "'",
              )
          }
        } else {
          match (link_alias_opt, relation_as_entity_mapping(base_rel)) {
            (Some(la), Some(rel_ent)) =>
              match self.resolve_scalar_path(rel_ent, k, la, params, na_in) {
                ResolvedScalarPath::DirectOrToOne(
                  sql_expr~,
                  col~,
                  next_alias=na,
                  ..
                ) => (sql_expr, col.logical_kind == ColumnLogicalKind::Text, na)
                ResolvedScalarPath::ToManyChain(..) =>
                  raise StorageError::InvalidQuery(
                    "FieldRef does not support to-many relation path '" +
                    k +
                    "'",
                  )
              }
            _ =>
              if k == "source_id" {
                (self.qualified_col(src_alias, "id"), true, na_in)
              } else if k == "target_id" {
                (self.qualified_col(tgt_alias, "id"), true, na_in)
              } else {
                raise StorageError::UnknownProperty(
                  entity=base_rel.relation_name,
                  property=k,
                )
              }
          }
        }
      }
      let (l_sql, l_is_text, na1) = resolve_rel_field(left_k, next_alias)
      let (r_sql, r_is_text, na2) = resolve_rel_field(right_k, na1)
      let (op_str, is_range_op) = match op {
        FieldRefOp::Eq => ("=", false)
        FieldRefOp::Ne => ("<>", false)
        FieldRefOp::Gt => (">", true)
        FieldRefOp::Gte => (">=", true)
        FieldRefOp::Lt => ("<", true)
        FieldRefOp::Lte => ("<=", true)
      }
      let lhs_cmp = if is_range_op &&
        self.dialect == @driver.Dialect::Postgres &&
        l_is_text {
        l_sql + " COLLATE \"C\""
      } else {
        l_sql
      }
      let rhs_cmp = if is_range_op &&
        self.dialect == @driver.Dialect::Postgres &&
        r_is_text {
        r_sql + " COLLATE \"C\""
      } else {
        r_sql
      }
      ("(" + lhs_cmp + " " + op_str + " " + rhs_cmp + ")", na2)
    }
    MatchExp::Exists(..) | MatchExp::NotExists(..) =>
      raise StorageError::InvalidQuery(
        "Exists/NotExists is not supported in FilteredRelation match_exp",
      )
    _ =>
      match extract_single_atom_key(exp) {
        None => ("1 = 1", next_alias)
        Some(k) =>
          if k.has_prefix("source.") {
            let sub_key = k[7:].to_owned()
            let rewritten = replace_match_atom_key(exp, sub_key)
            self.compile_match_exp_with_alias(
              src_mapping, rewritten, src_alias, params, next_alias,
            )
          } else if k.has_prefix("target.") {
            let sub_key = k[7:].to_owned()
            let rewritten = replace_match_atom_key(exp, sub_key)
            self.compile_match_exp_with_alias(
              tgt_mapping, rewritten, tgt_alias, params, next_alias,
            )
          } else {
            match (link_alias_opt, relation_as_entity_mapping(base_rel)) {
              (Some(la), Some(rel_ent)) =>
                self.compile_match_exp_with_alias(
                  rel_ent, exp, la, params, next_alias,
                )
              _ =>
                if k == "source_id" {
                  let rewritten = replace_match_atom_key(exp, "id")
                  self.compile_match_exp_with_alias(
                    src_mapping, rewritten, src_alias, params, next_alias,
                  )
                } else if k == "target_id" {
                  let rewritten = replace_match_atom_key(exp, "id")
                  self.compile_match_exp_with_alias(
                    tgt_mapping, rewritten, tgt_alias, params, next_alias,
                  )
                } else {
                  raise StorageError::UnknownProperty(
                    entity=base_rel.relation_name,
                    property=k,
                  )
                }
            }
          }
      }
  }
}

///|
/// Checks via SQL which `candidate_ids` of `view.resolved_base_name` currently satisfy `view.resolved_match_exp`.
async fn ERStorage::check_entity_ids_match_view_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  view : ViewMapping,
  candidate_ids : Array[String],
) -> Map[String, Bool] raise StorageError {
  let matched : Map[String, Bool] = Map([])
  if candidate_ids.length() == 0 {
    return matched
  }
  let base_mapping = self.require_entity(view.resolved_base_name)
  for chunk in chunk_strings(candidate_ids, 200) {
    let id_vals = chunk.map(fn(s) { @driver.SqlValue::Text(s) })
    let combined = MatchExp::And(
      MatchExp::In("id", id_vals),
      view.resolved_match_exp,
    )
    let (sql, params) = self.build_select_sql_for_props(
      base_mapping,
      ["id"],
      combined,
    )
    let rows = tx.query(sql, params) catch {
      err => raise StorageError::Driver(err)
    }
    for row in rows {
      match row.get_at(0) {
        Some(@driver.SqlValue::Text(id)) => matched.set(id, true)
        _ => ()
      }
    }
  }
  matched
}

///|
/// Checks via SQL which `JoinTable` link IDs currently satisfy `view.resolved_match_exp`.
async fn ERStorage::check_join_link_ids_match_view_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  view : ViewMapping,
  base_rel : RelationMapping,
  link_ids : Array[String],
) -> Map[String, Bool] raise StorageError {
  let matched : Map[String, Bool] = Map([])
  if link_ids.length() == 0 {
    return matched
  }
  match base_rel.layout {
    RelationLayout::InlineForeignKey(..) => matched
    RelationLayout::JoinTable(table_name~, source_column~, target_column~) => {
      let src_mapping = self.require_entity(base_rel.source_entity)
      let tgt_mapping = self.require_entity(base_rel.target_entity)
      for chunk in chunk_strings(link_ids, 200) {
        let params : Array[@driver.SqlValue] = []
        let placeholders : Array[String] = []
        for lid in chunk {
          params.push(@driver.SqlValue::Text(lid))
          placeholders.push(self.dialect.placeholder(params.length()))
        }
        let (view_sql, _) = self.compile_relation_match_exp_with_aliases(
          base_rel,
          src_mapping,
          tgt_mapping,
          view.resolved_match_exp,
          Some("j0"),
          "s0",
          "t0",
          params,
          1,
        )
        let sql = "SELECT " +
          self.qualified_col("j0", "id") +
          " FROM " +
          self.dialect.quote_identifier(table_name) +
          " AS " +
          self.dialect.quote_identifier("j0") +
          " INNER JOIN " +
          self.dialect.quote_identifier(src_mapping.table_name) +
          " AS " +
          self.dialect.quote_identifier("s0") +
          " ON " +
          self.qualified_col("s0", "id") +
          " = " +
          self.qualified_col("j0", source_column) +
          " INNER JOIN " +
          self.dialect.quote_identifier(tgt_mapping.table_name) +
          " AS " +
          self.dialect.quote_identifier("t0") +
          " ON " +
          self.qualified_col("t0", "id") +
          " = " +
          self.qualified_col("j0", target_column) +
          " WHERE " +
          self.qualified_col("j0", "id") +
          " IN (" +
          placeholders.join(", ") +
          ") AND (" +
          view_sql +
          ")"
        let rows = self.checked_query_tx(tx, sql, params)
        for row in rows {
          match row.get_at(0) {
            Some(@driver.SqlValue::Text(id)) => matched.set(id, true)
            _ => ()
          }
        }
      }
      matched
    }
  }
}

///|
/// Checks via SQL which `(source_id, target_id)` links of an `InlineForeignKey` base relation
/// currently exist and satisfy `view.resolved_match_exp`. Returns a map keyed by `inline_link_key(s, t)`.
async fn ERStorage::check_inline_links_match_view_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  view : ViewMapping,
  base_rel : RelationMapping,
  pairs : Array[(String, String)],
) -> Map[String, Bool] raise StorageError {
  let matched : Map[String, Bool] = Map([])
  if pairs.length() == 0 {
    return matched
  }
  match base_rel.layout {
    RelationLayout::JoinTable(..) => matched
    RelationLayout::InlineForeignKey(fk_column~, ..) => {
      let src_mapping = self.require_entity(base_rel.source_entity)
      let tgt_mapping = self.require_entity(base_rel.target_entity)
      // Restrict by host IDs (target ids for 1:n, source ids for 1:1 / n:1) then check exact pair set
      let wanted : Map[String, Bool] = Map([])
      let host_ids : Array[String] = []
      for p in pairs {
        let (sid, tid) = p
        wanted.set(inline_link_key(sid, tid), true)
        let hid = if base_rel.cardinality == @core.Cardinality::OneToMany {
          tid
        } else {
          sid
        }
        append_unique_str(host_ids, hid)
      }
      let (from_sql, host_alias) = if base_rel.cardinality ==
        @core.Cardinality::OneToMany {
        (
          "FROM " +
          self.dialect.quote_identifier(tgt_mapping.table_name) +
          " AS " +
          self.dialect.quote_identifier("t0") +
          " INNER JOIN " +
          self.dialect.quote_identifier(src_mapping.table_name) +
          " AS " +
          self.dialect.quote_identifier("s0") +
          " ON " +
          self.qualified_col("s0", "id") +
          " = " +
          self.qualified_col("t0", fk_column),
          "t0",
        )
      } else {
        (
          "FROM " +
          self.dialect.quote_identifier(src_mapping.table_name) +
          " AS " +
          self.dialect.quote_identifier("s0") +
          " INNER JOIN " +
          self.dialect.quote_identifier(tgt_mapping.table_name) +
          " AS " +
          self.dialect.quote_identifier("t0") +
          " ON " +
          self.qualified_col("t0", "id") +
          " = " +
          self.qualified_col("s0", fk_column),
          "s0",
        )
      }
      for chunk in chunk_strings(host_ids, 200) {
        let params : Array[@driver.SqlValue] = []
        let placeholders : Array[String] = []
        for hid in chunk {
          params.push(@driver.SqlValue::Text(hid))
          placeholders.push(self.dialect.placeholder(params.length()))
        }
        let (view_sql, _) = self.compile_relation_match_exp_with_aliases(
          base_rel,
          src_mapping,
          tgt_mapping,
          view.resolved_match_exp,
          None,
          "s0",
          "t0",
          params,
          1,
        )
        let sql = "SELECT " +
          self.qualified_col("s0", "id") +
          " AS \"source_id\", " +
          self.qualified_col("t0", "id") +
          " AS \"target_id\" " +
          from_sql +
          " WHERE " +
          self.qualified_col(host_alias, "id") +
          " IN (" +
          placeholders.join(", ") +
          ") AND (" +
          view_sql +
          ")"
        let rows = self.checked_query_tx(tx, sql, params)
        for row in rows {
          match (row.get_at(0), row.get_at(1)) {
            (
              Some(@driver.SqlValue::Text(sid)),
              Some(@driver.SqlValue::Text(tid)),
            ) => {
              let k = inline_link_key(sid, tid)
              if wanted.contains(k) {
                matched.set(k, true)
              }
            }
            _ => ()
          }
        }
      }
      matched
    }
  }
}

///|
/// Reverse-queries physical base entity record IDs reachable along `path` from `changed_ids`
/// by walking backwards hop-by-hop across UNFILTERED physical FK columns / join tables.
/// Never applies intermediate FilteredRelation or FilteredEntity predicates so records about to
/// ENTER a composed view are always captured in the pre-mutation candidate set.
async fn ERStorage::find_affected_entity_ids_by_path_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  base_entity_name : String,
  path : Array[String],
  changed_ids : Array[String],
) -> Array[String] raise StorageError {
  if changed_ids.length() == 0 {
    return []
  }
  if path.length() == 0 {
    return changed_ids.copy()
  }
  let hops : Array[
    (EntityMapping, RelationMapping, RelationDirection, EntityMapping),
  ] = []
  let mut cur_ent_name = self.table_map.resolve_base_entity_name(
    base_entity_name,
  )
  for seg in path {
    let cur_m = self.require_entity(cur_ent_name)
    let ep = self.require_relation_endpoint(cur_ent_name, seg)
    let phys_rel_name = self.table_map.resolve_base_relation_name(
      ep.relation_name,
    )
    let phys_rel = self.require_relation(phys_rel_name)
    let next_ent_name = self.table_map.resolve_base_entity_name(
      ep.target_entity,
    )
    let next_m = self.require_entity(next_ent_name)
    hops.push((cur_m, phys_rel, ep.direction, next_m))
    cur_ent_name = next_ent_name
  }
  let mut frontier = changed_ids.copy()
  for i = hops.length() - 1; i >= 0; i = i - 1 {
    if frontier.length() == 0 {
      return []
    }
    let (cur_m, phys_rel, direction, next_m) = hops[i]
    let next_frontier : Array[String] = []
    match phys_rel.layout {
      RelationLayout::InlineForeignKey(fk_column~, ..) =>
        if is_fk_on_outer(phys_rel, direction) {
          for chunk in chunk_strings(frontier, 200) {
            let params : Array[@driver.SqlValue] = []
            let ph : Array[String] = []
            for nid in chunk {
              params.push(@driver.SqlValue::Text(nid))
              ph.push(self.dialect.placeholder(params.length()))
            }
            let sql = "SELECT " +
              self.dialect.quote_identifier("id") +
              " FROM " +
              self.dialect.quote_identifier(cur_m.table_name) +
              " WHERE " +
              self.dialect.quote_identifier(fk_column) +
              " IN (" +
              ph.join(", ") +
              ")"
            let rows = self.checked_query_tx(tx, sql, params)
            for row in rows {
              match row.get_at(0) {
                Some(@driver.SqlValue::Text(cid)) =>
                  append_unique_str(next_frontier, cid)
                _ => ()
              }
            }
          }
        } else {
          for chunk in chunk_strings(frontier, 200) {
            let params : Array[@driver.SqlValue] = []
            let ph : Array[String] = []
            for nid in chunk {
              params.push(@driver.SqlValue::Text(nid))
              ph.push(self.dialect.placeholder(params.length()))
            }
            let sql = "SELECT " +
              self.dialect.quote_identifier(fk_column) +
              " FROM " +
              self.dialect.quote_identifier(next_m.table_name) +
              " WHERE " +
              self.dialect.quote_identifier("id") +
              " IN (" +
              ph.join(", ") +
              ") AND " +
              self.dialect.quote_identifier(fk_column) +
              " IS NOT NULL"
            let rows = self.checked_query_tx(tx, sql, params)
            for row in rows {
              match row.get_at(0) {
                Some(@driver.SqlValue::Text(cid)) =>
                  append_unique_str(next_frontier, cid)
                _ => ()
              }
            }
          }
        }
      RelationLayout::JoinTable(table_name~, source_column~, target_column~) => {
        let is_sym = phys_rel.is_symmetric &&
          phys_rel.source_entity == phys_rel.target_entity
        if is_sym {
          for chunk in chunk_strings(frontier, 200) {
            let params : Array[@driver.SqlValue] = []
            let ph1 : Array[String] = []
            for nid in chunk {
              params.push(@driver.SqlValue::Text(nid))
              ph1.push(self.dialect.placeholder(params.length()))
            }
            let ph2 : Array[String] = []
            for nid in chunk {
              params.push(@driver.SqlValue::Text(nid))
              ph2.push(self.dialect.placeholder(params.length()))
            }
            let frontier_set : Map[String, Bool] = Map([])
            for nid in chunk {
              frontier_set.set(nid, true)
            }
            let sql = "SELECT " +
              self.dialect.quote_identifier(source_column) +
              ", " +
              self.dialect.quote_identifier(target_column) +
              " FROM " +
              self.dialect.quote_identifier(table_name) +
              " WHERE " +
              self.dialect.quote_identifier(source_column) +
              " IN (" +
              ph1.join(", ") +
              ") OR " +
              self.dialect.quote_identifier(target_column) +
              " IN (" +
              ph2.join(", ") +
              ")"
            let rows = self.checked_query_tx(tx, sql, params)
            for row in rows {
              match (row.get_at(0), row.get_at(1)) {
                (
                  Some(@driver.SqlValue::Text(s)),
                  Some(@driver.SqlValue::Text(t)),
                ) => {
                  if frontier_set.contains(s) {
                    append_unique_str(next_frontier, t)
                  }
                  if frontier_set.contains(t) {
                    append_unique_str(next_frontier, s)
                  }
                }
                _ => ()
              }
            }
          }
        } else {
          let (cur_col, next_col) = match direction {
            RelationDirection::SourceToTarget => (source_column, target_column)
            RelationDirection::TargetToSource => (target_column, source_column)
          }
          for chunk in chunk_strings(frontier, 200) {
            let params : Array[@driver.SqlValue] = []
            let ph : Array[String] = []
            for nid in chunk {
              params.push(@driver.SqlValue::Text(nid))
              ph.push(self.dialect.placeholder(params.length()))
            }
            let sql = "SELECT " +
              self.dialect.quote_identifier(cur_col) +
              " FROM " +
              self.dialect.quote_identifier(table_name) +
              " WHERE " +
              self.dialect.quote_identifier(next_col) +
              " IN (" +
              ph.join(", ") +
              ")"
            let rows = self.checked_query_tx(tx, sql, params)
            for row in rows {
              match row.get_at(0) {
                Some(@driver.SqlValue::Text(cid)) =>
                  append_unique_str(next_frontier, cid)
                _ => ()
              }
            }
          }
        }
      }
    }
    frontier = next_frontier
  }
  frontier
}

///|
/// Reverse-queries physical relation links (JoinTable link records or InlineForeignKey `(src, tgt)` pairs)
/// affected when `changed_ids` mutate along a `FilteredRelation` dependency path starting with `"source"` or `"target"`.
async fn ERStorage::find_affected_relation_links_by_path_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  base_rel : RelationMapping,
  path : Array[String],
  changed_ids : Array[String],
) -> (Array[String], Array[(String, String)], Map[String, Record]) raise StorageError {
  let join_ids : Array[String] = []
  let inline_pairs : Array[(String, String)] = []
  let link_records : Map[String, Record] = Map([])
  if changed_ids.length() == 0 || path.length() == 0 {
    return (join_ids, inline_pairs, link_records)
  }
  let side = path[0]
  if side != "source" && side != "target" {
    return (join_ids, inline_pairs, link_records)
  }
  let sub_path : Array[String] = []
  for i = 1; i < path.length(); i = i + 1 {
    sub_path.push(path[i])
  }
  let endpoint_entity = if side == "source" {
    base_rel.source_entity
  } else {
    base_rel.target_entity
  }
  let endpoint_ids = self.find_affected_entity_ids_by_path_in_tx(
    tx, endpoint_entity, sub_path, changed_ids,
  )
  if endpoint_ids.length() == 0 {
    return (join_ids, inline_pairs, link_records)
  }
  match base_rel.layout {
    RelationLayout::JoinTable(table_name~, source_column~, target_column~) => {
      let select_cols = base_rel.columns.map(fn(c) {
        self.dialect.quote_identifier(c.column_name) +
        " AS " +
        self.dialect.quote_identifier(c.property_name)
      })
      let is_sym = base_rel.is_symmetric &&
        base_rel.source_entity == base_rel.target_entity
      let target_col = if side == "source" {
        source_column
      } else {
        target_column
      }
      for chunk in chunk_strings(endpoint_ids, 200) {
        let params : Array[@driver.SqlValue] = []
        let ph1 : Array[String] = []
        for eid in chunk {
          params.push(@driver.SqlValue::Text(eid))
          ph1.push(self.dialect.placeholder(params.length()))
        }
        let where_sql = if is_sym {
          let ph2 : Array[String] = []
          for eid in chunk {
            params.push(@driver.SqlValue::Text(eid))
            ph2.push(self.dialect.placeholder(params.length()))
          }
          self.dialect.quote_identifier(source_column) +
          " IN (" +
          ph1.join(", ") +
          ") OR " +
          self.dialect.quote_identifier(target_column) +
          " IN (" +
          ph2.join(", ") +
          ")"
        } else {
          self.dialect.quote_identifier(target_col) +
          " IN (" +
          ph1.join(", ") +
          ")"
        }
        let sql = "SELECT " +
          select_cols.join(", ") +
          " FROM " +
          self.dialect.quote_identifier(table_name) +
          " WHERE " +
          where_sql +
          " ORDER BY " +
          self.dialect.quote_identifier("id") +
          " ASC"
        let rows = self.checked_query_tx(tx, sql, params)
        for row in rows {
          let decoded = self.decode_row_to_fields(
            base_rel.column_by_property,
            row,
          )
          let rec = Record::new(fields=decoded)
          match rec.id() {
            Some(lid) =>
              if !link_records.contains(lid) {
                join_ids.push(lid)
                link_records.set(lid, rec)
              }
            None => ()
          }
        }
      }
    }
    RelationLayout::InlineForeignKey(host_entity~, fk_property~, ..) => {
      let id_vals = endpoint_ids.map(fn(s) { @driver.SqlValue::Text(s) })
      let filter = match (base_rel.cardinality, side) {
        (@core.Cardinality::OneToMany, "source") =>
          MatchExp::In(fk_property, id_vals)
        (@core.Cardinality::OneToMany, "target") =>
          MatchExp::And(
            MatchExp::IsNotNull(fk_property),
            MatchExp::In("id", id_vals),
          )
        (_, "source") =>
          MatchExp::And(
            MatchExp::IsNotNull(fk_property),
            MatchExp::In("id", id_vals),
          )
        (_, "target") => MatchExp::In(fk_property, id_vals)
        _ => MatchExp::Not(MatchExp::All)
      }
      let host_rows = self.find_in_tx(
        tx,
        host_entity,
        match_exp=filter,
        query=AttributeQuery::Fields(["id", fk_property]),
      )
      for hr in host_rows {
        match (hr.get("id"), hr.get(fk_property)) {
          (
            Some(@driver.SqlValue::Text(hid)),
            Some(@driver.SqlValue::Text(ref_id)),
          ) => {
            let (sid, tid) = if base_rel.cardinality ==
              @core.Cardinality::OneToMany {
              (ref_id, hid)
            } else {
              (hid, ref_id)
            }
            let lk = inline_link_key(sid, tid)
            if !link_records.contains(lk) {
              inline_pairs.push((sid, tid))
              link_records.set(lk, make_inline_link_record(sid, tid))
            }
          }
          _ => ()
        }
      }
    }
  }
  (join_ids, inline_pairs, link_records)
}

///|
priv struct EntityViewCheck {
  view_name : String
  base_entity_name : String
  candidate_ids : Array[String]
  before_members : Map[String, Bool]
  before_records : Map[String, Record]
}

///|
priv struct RelationViewCheck {
  view_name : String
  base_relation_name : String
  is_join_table : Bool
  candidate_join_ids : Array[String]
  candidate_inline_pairs : Array[(String, String)]
  before_members : Map[String, Bool]
  before_records : Map[String, Record]
}

///|
priv struct BeforeViewChecks {
  entity_checks : Array[EntityViewCheck]
  relation_checks : Array[RelationViewCheck]
}

///|
fn BeforeViewChecks::empty() -> BeforeViewChecks {
  { entity_checks: [], relation_checks: [], }
}

///|
fn BeforeViewChecks::append_from(
  self : BeforeViewChecks,
  other : BeforeViewChecks,
) -> Unit {
  for ec in other.entity_checks {
    self.entity_checks.push(ec)
  }
  for rc in other.relation_checks {
    self.relation_checks.push(rc)
  }
}

///|
fn dep_attributes_match(
  dep_attrs : Array[String],
  changed_fields : Array[String]?,
) -> Bool {
  match changed_fields {
    None => true
    Some(cf) => {
      for attr in dep_attrs {
        if cf.contains(attr) {
          return true
        }
      }
      false
    }
  }
}

///|
async fn ERStorage::fetch_entity_records_map_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  entity_name : String,
  ids : Array[String],
) -> Map[String, Record] raise StorageError {
  let out : Map[String, Record] = Map([])
  if ids.length() == 0 {
    return out
  }
  for chunk in chunk_strings(ids, 200) {
    let vals = chunk.map(fn(s) { @driver.SqlValue::Text(s) })
    let recs = self.find_in_tx(
      tx,
      entity_name,
      match_exp=MatchExp::In("id", vals),
    )
    for r in recs {
      match r.id() {
        Some(rid) => out.set(rid, r)
        None => ()
      }
    }
  }
  out
}

///|
async fn ERStorage::fetch_join_link_records_map_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  base_rel : RelationMapping,
  link_ids : Array[String],
) -> Map[String, Record] raise StorageError {
  let out : Map[String, Record] = Map([])
  if link_ids.length() == 0 {
    return out
  }
  match base_rel.layout {
    RelationLayout::InlineForeignKey(..) => out
    RelationLayout::JoinTable(table_name~, ..) => {
      let select_cols = base_rel.columns.map(fn(c) {
        self.dialect.quote_identifier(c.column_name) +
        " AS " +
        self.dialect.quote_identifier(c.property_name)
      })
      for chunk in chunk_strings(link_ids, 200) {
        let params : Array[@driver.SqlValue] = []
        let ph : Array[String] = []
        for lid in chunk {
          params.push(@driver.SqlValue::Text(lid))
          ph.push(self.dialect.placeholder(params.length()))
        }
        let sql = "SELECT " +
          select_cols.join(", ") +
          " FROM " +
          self.dialect.quote_identifier(table_name) +
          " WHERE " +
          self.dialect.quote_identifier("id") +
          " IN (" +
          ph.join(", ") +
          ") ORDER BY " +
          self.dialect.quote_identifier("id") +
          " ASC"
        let rows = self.checked_query_tx(tx, sql, params)
        for row in rows {
          let decoded = self.decode_row_to_fields(
            base_rel.column_by_property,
            row,
          )
          let rec = Record::new(fields=decoded)
          match rec.id() {
            Some(lid) => out.set(lid, rec)
            None => ()
          }
        }
      }
      out
    }
  }
}

///|
/// Returns `true` if updating `patch_keys` on physical entity `base_entity_name` can affect
/// any `FilteredEntity`, `MergedEntity`, `FilteredRelation`, or `MergedRelation` view.
fn ERStorage::has_affected_views_for_entity_update(
  self : ERStorage,
  base_entity_name : String,
  patch_keys : Array[String],
) -> Bool {
  let view_names = match
    self.table_map.views_by_trigger_entity.get(base_entity_name) {
    Some(list) => list
    None => return false
  }
  for vname in view_names {
    let view = match self.table_map.get_view(vname) {
      Some(v) => v
      None => continue
    }
    match view.kind {
      ViewKind::FilteredEntity | ViewKind::MergedEntity => {
        if view.resolved_base_name == base_entity_name {
          return true
        }
        for dp in view.dep_paths {
          if dp.entity_name == base_entity_name &&
            dep_attributes_match(dp.attributes, Some(patch_keys)) {
            return true
          }
        }
      }
      ViewKind::FilteredRelation | ViewKind::MergedRelation =>
        for dp in view.dep_paths {
          if dp.entity_name == base_entity_name &&
            dep_attributes_match(dp.attributes, Some(patch_keys)) {
            return true
          }
        }
    }
  }
  false
}

///|
/// Returns `true` if updating `patch_keys` on `mapping` affects any view that cannot be
/// evaluated strictly in memory on the updated entity's own row (e.g., cross-entity views,
/// `FilteredRelation`, or `FilteredEntity` with `RelationMatch`/`CustomOp`).
fn ERStorage::has_non_local_affected_views_for_entity_update(
  self : ERStorage,
  mapping : EntityMapping,
  patch_keys : Array[String],
) -> Bool {
  let base_entity_name = mapping.entity_name
  let view_names = match
    self.table_map.views_by_trigger_entity.get(base_entity_name) {
    Some(list) => list
    None => return false
  }
  for vname in view_names {
    let view = match self.table_map.get_view(vname) {
      Some(v) => v
      None => continue
    }
    match view.kind {
      ViewKind::FilteredEntity | ViewKind::MergedEntity => {
        let self_local = view.resolved_base_name == base_entity_name &&
          is_local_only_match_exp(mapping, view.resolved_match_exp)
        if !self_local {
          if view.resolved_base_name == base_entity_name {
            return true
          }
          for dp in view.dep_paths {
            if dp.entity_name == base_entity_name &&
              dep_attributes_match(dp.attributes, Some(patch_keys)) {
              return true
            }
          }
        }
      }
      ViewKind::FilteredRelation | ViewKind::MergedRelation =>
        for dp in view.dep_paths {
          if dp.entity_name == base_entity_name &&
            dep_attributes_match(dp.attributes, Some(patch_keys)) {
            return true
          }
        }
    }
  }
  false
}

///|
/// Collects all local columns referenced by local-only `FilteredEntity` views on `mapping`.
fn ERStorage::collect_local_view_columns_for_entity(
  self : ERStorage,
  mapping : EntityMapping,
  out : Array[String],
) -> Unit {
  let base_entity_name = mapping.entity_name
  let view_names = match
    self.table_map.views_by_trigger_entity.get(base_entity_name) {
    Some(list) => list
    None => return
  }
  for vname in view_names {
    match self.table_map.get_view(vname) {
      Some(v) if v.is_entity_view() &&
        v.resolved_base_name == base_entity_name &&
        is_local_only_match_exp(mapping, v.resolved_match_exp) =>
        collect_local_match_columns(mapping, v.resolved_match_exp, out)
      _ => ()
    }
  }
}

///|
fn map_has_all_ids(rec_map : Map[String, Record], ids : Array[String]) -> Bool {
  for id in ids {
    if !rec_map.contains(id) {
      return false
    }
  }
  true
}

///|
/// Collects before-mutation membership snapshots for all `FilteredEntity` and
/// `FilteredRelation` views triggered when `entity_name` records `changed_ids` mutate.
/// For local-only `FilteredEntity` views on `entity_name` when `local_before_records` is supplied,
/// evaluates membership in a single in-memory pass with zero extra SQL queries.
/// When `include_self_stay` is true, always includes `FilteredEntity` views whose
/// `resolved_base_name == entity_name` so `stay` members emit accurate `Update` events.
async fn ERStorage::collect_entity_trigger_checks_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  entity_name : String,
  changed_ids : Array[String],
  changed_fields : Array[String]?,
  include_self_stay~ : Bool = false,
  local_before_records~ : Map[String, Record]? = None,
  skip_dying_self_views~ : Bool = false,
) -> BeforeViewChecks raise StorageError {
  let checks = BeforeViewChecks::empty()
  if changed_ids.length() == 0 {
    return checks
  }
  let base_ent = self.table_map.resolve_base_entity_name(entity_name)
  let view_names = match self.table_map.views_by_trigger_entity.get(base_ent) {
    Some(list) => list
    None => return checks
  }
  for vname in view_names {
    let view = match self.table_map.get_view(vname) {
      Some(v) => v
      None => continue
    }
    match view.kind {
      ViewKind::FilteredEntity | ViewKind::MergedEntity => {
        let candidate_ids : Array[String] = []
        if include_self_stay && view.resolved_base_name == base_ent {
          for id in changed_ids {
            append_unique_str(candidate_ids, id)
          }
        }
        for dp in view.dep_paths {
          if skip_dying_self_views &&
            view.resolved_base_name == base_ent &&
            dp.path.length() == 0 {
            continue
          }
          if dp.entity_name == base_ent &&
            dep_attributes_match(dp.attributes, changed_fields) {
            let affected = self.find_affected_entity_ids_by_path_in_tx(
              tx,
              view.resolved_base_name,
              dp.path,
              changed_ids,
            )
            for id in affected {
              append_unique_str(candidate_ids, id)
            }
          }
        }
        if candidate_ids.length() > 0 {
          let base_mapping = self.require_entity(view.resolved_base_name)
          let use_local_eval = view.resolved_base_name == base_ent &&
            is_local_only_match_exp(base_mapping, view.resolved_match_exp) &&
            (match local_before_records {
              Some(rec_map) => map_has_all_ids(rec_map, candidate_ids)
              None => false
            })
          let (before_members, before_records) = if use_local_eval {
            let rec_map = local_before_records.unwrap()
            let bm : Map[String, Bool] = Map([])
            let br : Map[String, Record] = Map([])
            for id in candidate_ids {
              match rec_map.get(id) {
                Some(rec) =>
                  if self.eval_local_match_exp_bool(
                      base_mapping,
                      view.resolved_match_exp,
                      rec.fields,
                    ) {
                    bm.set(id, true)
                    br.set(id, rec)
                  }
                None => ()
              }
            }
            (bm, br)
          } else {
            let bm = self.check_entity_ids_match_view_in_tx(
              tx, view, candidate_ids,
            )
            let before_member_ids : Array[String] = []
            for id in candidate_ids {
              if bm.contains(id) {
                before_member_ids.push(id)
              }
            }
            let br = self.fetch_entity_records_map_in_tx(
              tx,
              view.resolved_base_name,
              before_member_ids,
            )
            (bm, br)
          }
          checks.entity_checks.push({
            view_name: view.view_name,
            base_entity_name: view.resolved_base_name,
            candidate_ids,
            before_members,
            before_records,
          })
        }
      }
      ViewKind::FilteredRelation | ViewKind::MergedRelation => {
        let base_rel = self.require_relation(view.resolved_base_name)
        let is_join = match base_rel.layout {
          RelationLayout::JoinTable(..) => true
          RelationLayout::InlineForeignKey(..) => false
        }
        let join_ids : Array[String] = []
        let inline_pairs : Array[(String, String)] = []
        let seen_inline : Map[String, Bool] = Map([])
        let before_records : Map[String, Record] = Map([])
        for dp in view.dep_paths {
          if dp.entity_name == base_ent &&
            dep_attributes_match(dp.attributes, changed_fields) {
            let (jids, ipairs, lrecs) = self.find_affected_relation_links_by_path_in_tx(
              tx,
              base_rel,
              dp.path,
              changed_ids,
            )
            for lid in jids {
              append_unique_str(join_ids, lid)
            }
            for pair in ipairs {
              let k = inline_link_key(pair.0, pair.1)
              if !seen_inline.contains(k) {
                seen_inline.set(k, true)
                inline_pairs.push(pair)
              }
            }
            lrecs.each(fn(k, v) { before_records.set(k, v) })
          }
        }
        if is_join && join_ids.length() > 0 {
          let before_members = self.check_join_link_ids_match_view_in_tx(
            tx, view, base_rel, join_ids,
          )
          checks.relation_checks.push({
            view_name: view.view_name,
            base_relation_name: view.resolved_base_name,
            is_join_table: true,
            candidate_join_ids: join_ids,
            candidate_inline_pairs: [],
            before_members,
            before_records,
          })
        } else if !is_join && inline_pairs.length() > 0 {
          let before_members = self.check_inline_links_match_view_in_tx(
            tx, view, base_rel, inline_pairs,
          )
          checks.relation_checks.push({
            view_name: view.view_name,
            base_relation_name: view.resolved_base_name,
            is_join_table: false,
            candidate_join_ids: [],
            candidate_inline_pairs: inline_pairs,
            before_members,
            before_records,
          })
        }
      }
    }
  }
  checks
}

///|
/// Collects all relation property names (both the base relation's and any `FilteredRelation`
/// derived from it) on the source and target endpoints of `base_rel`.
fn ERStorage::relation_endpoint_props_for_base(
  self : ERStorage,
  base_rel : RelationMapping,
) -> (Array[String], Array[String]) {
  let src_props : Array[String] = [base_rel.source_property]
  let tgt_props : Array[String] = [base_rel.target_property]
  for vname in self.table_map.view_order {
    match self.table_map.get_view(vname) {
      Some(v) if v.is_relation_view() &&
        v.resolved_base_name == base_rel.relation_name => {
        match v.source_property {
          Some(sp) => append_unique_str(src_props, sp)
          None => ()
        }
        match v.target_property {
          Some(tp) => append_unique_str(tgt_props, tp)
          None => ()
        }
      }
      _ => ()
    }
  }
  (src_props, tgt_props)
}

///|
/// Collects before-mutation cross-entity view checks when links in `base_rel` touching
/// `source_ids` and `target_ids` are created, updated, or deleted.
async fn ERStorage::collect_link_endpoint_checks_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  base_rel : RelationMapping,
  source_ids : Array[String],
  target_ids : Array[String],
) -> BeforeViewChecks raise StorageError {
  let checks = BeforeViewChecks::empty()
  let (src_props, tgt_props) = self.relation_endpoint_props_for_base(base_rel)
  if base_rel.is_symmetric && base_rel.source_entity == base_rel.target_entity {
    let all_ids : Array[String] = []
    for id in source_ids {
      append_unique_str(all_ids, id)
    }
    for id in target_ids {
      append_unique_str(all_ids, id)
    }
    let all_props = src_props.copy()
    for tp in tgt_props {
      append_unique_str(all_props, tp)
    }
    if all_ids.length() > 0 {
      checks.append_from(
        self.collect_entity_trigger_checks_in_tx(
          tx,
          base_rel.source_entity,
          all_ids,
          Some(all_props),
        ),
      )
    }
  } else {
    if source_ids.length() > 0 {
      checks.append_from(
        self.collect_entity_trigger_checks_in_tx(
          tx,
          base_rel.source_entity,
          source_ids,
          Some(src_props),
        ),
      )
    }
    if target_ids.length() > 0 {
      checks.append_from(
        self.collect_entity_trigger_checks_in_tx(
          tx,
          base_rel.target_entity,
          target_ids,
          Some(tgt_props),
        ),
      )
    }
  }
  checks
}

///|
/// Settles collected `BeforeViewChecks` after physical writes have completed,
/// emitting exact `enter -> Create`, `stay (direct base update) -> Update`, and `leave -> Delete`
/// events deduplicated through the stack-local `MembershipLedger`.
async fn ERStorage::settle_before_view_checks_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  checks : BeforeViewChecks,
  events : Array[RecordMutationEvent],
  ledger : MembershipLedger,
  direct_entity_updates~ : Map[String, (String, Record, Record, Array[String])] = Map([],
  ),
  direct_rel_updates~ : Map[String, (String, Record, Record, Array[String])] = Map([],
  ),
  skip_entity_keys~ : Map[String, Bool] = Map([]),
  skip_link_keys~ : Map[String, Bool] = Map([]),
  local_after_records~ : Map[String, Record]? = None,
) -> Unit raise StorageError {
  for ec in checks.entity_checks {
    let view = match self.table_map.get_view(ec.view_name) {
      Some(v) => v
      None => continue
    }
    let live_ids : Array[String] = []
    for id in ec.candidate_ids {
      if !skip_entity_keys.contains(dying_record_key(ec.base_entity_name, id)) {
        live_ids.push(id)
      }
    }
    if live_ids.length() == 0 {
      continue
    }
    let base_mapping = self.require_entity(ec.base_entity_name)
    let use_local_after = is_local_only_match_exp(
        base_mapping,
        view.resolved_match_exp,
      ) &&
      (match local_after_records {
        Some(after_map) => map_has_all_ids(after_map, live_ids)
        None => false
      })
    let (current_records, present_ids, after_members) = if use_local_after {
      let after_map = local_after_records.unwrap()
      let am : Map[String, Bool] = Map([])
      for id in live_ids {
        match after_map.get(id) {
          Some(rec) =>
            if self.eval_local_match_exp_bool(
                base_mapping,
                view.resolved_match_exp,
                rec.fields,
              ) {
              am.set(id, true)
            }
          None => ()
        }
      }
      (after_map, live_ids, am)
    } else {
      let cur = self.fetch_entity_records_map_in_tx(
        tx,
        ec.base_entity_name,
        live_ids,
      )
      let pres : Array[String] = []
      for id in live_ids {
        if cur.contains(id) {
          pres.push(id)
        }
      }
      let am = self.check_entity_ids_match_view_in_tx(tx, view, pres)
      (cur, pres, am)
    }
    for id in present_ids {
      let is_member = after_members.contains(id)
      let was_member = match ledger.get(ec.view_name, id) {
        Some(prev) => prev
        None => ec.before_members.contains(id)
      }
      if !was_member && is_member {
        match current_records.get(id) {
          Some(rec) =>
            self.push_mutation_event(
              events,
              RecordMutationEvent::new(
                kind=@core.MutationEventKind::Create,
                record_name=ec.view_name,
                record_id=id,
                record=Some(rec.clone()),
                old_record=None,
                changed_keys=populated_keys_of_record(rec),
              ),
            )
          None => ()
        }
      } else if was_member && !is_member {
        let old_snap = match ec.before_records.get(id) {
          Some(r) => Some(r.clone())
          None => current_records.get(id).map(fn(r) { r.clone() })
        }
        self.push_mutation_event(
          events,
          RecordMutationEvent::new(
            kind=@core.MutationEventKind::Delete,
            record_name=ec.view_name,
            record_id=id,
            record=None,
            old_record=old_snap,
            changed_keys=[],
          ),
        )
      } else if was_member && is_member {
        match direct_entity_updates.get(id) {
          Some((upd_ent, old_rec, new_rec, changed_keys)) if upd_ent ==
            ec.base_entity_name &&
            changed_keys.length() > 0 =>
            self.push_mutation_event(
              events,
              RecordMutationEvent::new(
                kind=@core.MutationEventKind::Update,
                record_name=ec.view_name,
                record_id=id,
                record=Some(new_rec.clone()),
                old_record=Some(old_rec.clone()),
                changed_keys=changed_keys.copy(),
              ),
            )
          _ => ()
        }
      }
      ledger.set(ec.view_name, id, is_member)
    }
  }

  for rc in checks.relation_checks {
    let view = match self.table_map.get_view(rc.view_name) {
      Some(v) => v
      None => continue
    }
    let base_rel = self.require_relation(rc.base_relation_name)
    if rc.is_join_table {
      let live_ids : Array[String] = []
      for lid in rc.candidate_join_ids {
        if !skip_link_keys.contains(
            dying_record_key(rc.base_relation_name, lid),
          ) {
          live_ids.push(lid)
        }
      }
      if live_ids.length() == 0 {
        continue
      }
      let current_records = self.fetch_join_link_records_map_in_tx(
        tx, base_rel, live_ids,
      )
      let present_ids : Array[String] = []
      for lid in live_ids {
        if current_records.contains(lid) {
          present_ids.push(lid)
        }
      }
      let after_members = self.check_join_link_ids_match_view_in_tx(
        tx, view, base_rel, present_ids,
      )
      for lid in present_ids {
        let is_member = after_members.contains(lid)
        let was_member = match ledger.get(rc.view_name, lid) {
          Some(prev) => prev
          None => rc.before_members.contains(lid)
        }
        if !was_member && is_member {
          match current_records.get(lid) {
            Some(rec) =>
              self.push_mutation_event(
                events,
                RecordMutationEvent::new(
                  kind=@core.MutationEventKind::Create,
                  record_name=rc.view_name,
                  record_id=lid,
                  record=Some(rec.clone()),
                  old_record=None,
                  changed_keys=populated_keys_of_record(rec),
                ),
              )
            None => ()
          }
        } else if was_member && !is_member {
          let old_snap = match rc.before_records.get(lid) {
            Some(r) => Some(r.clone())
            None => current_records.get(lid).map(fn(r) { r.clone() })
          }
          self.push_mutation_event(
            events,
            RecordMutationEvent::new(
              kind=@core.MutationEventKind::Delete,
              record_name=rc.view_name,
              record_id=lid,
              record=None,
              old_record=old_snap,
              changed_keys=[],
            ),
          )
        } else if was_member && is_member {
          match direct_rel_updates.get(lid) {
            Some((upd_rel, old_rec, new_rec, changed_keys)) if upd_rel ==
              rc.base_relation_name &&
              changed_keys.length() > 0 =>
              self.push_mutation_event(
                events,
                RecordMutationEvent::new(
                  kind=@core.MutationEventKind::Update,
                  record_name=rc.view_name,
                  record_id=lid,
                  record=Some(new_rec.clone()),
                  old_record=Some(old_rec.clone()),
                  changed_keys=changed_keys.copy(),
                ),
              )
            _ => ()
          }
        }
        ledger.set(rc.view_name, lid, is_member)
      }
    } else {
      let live_pairs : Array[(String, String)] = []
      for pair in rc.candidate_inline_pairs {
        let lk = inline_link_key(pair.0, pair.1)
        if !skip_link_keys.contains(dying_record_key(rc.base_relation_name, lk)) {
          live_pairs.push(pair)
        }
      }
      if live_pairs.length() == 0 {
        continue
      }
      let after_members = self.check_inline_links_match_view_in_tx(
        tx, view, base_rel, live_pairs,
      )
      for pair in live_pairs {
        let lk = inline_link_key(pair.0, pair.1)
        let is_member = after_members.contains(lk)
        let was_member = match ledger.get(rc.view_name, lk) {
          Some(prev) => prev
          None => rc.before_members.contains(lk)
        }
        if !was_member && is_member {
          let rec = make_inline_link_record(pair.0, pair.1)
          self.push_mutation_event(
            events,
            RecordMutationEvent::new(
              kind=@core.MutationEventKind::Create,
              record_name=rc.view_name,
              record_id=lk,
              record=Some(rec),
              old_record=None,
              changed_keys=["source_id", "target_id"],
            ),
          )
        } else if was_member && !is_member {
          let old_rec = match rc.before_records.get(lk) {
            Some(r) => r.clone()
            None => make_inline_link_record(pair.0, pair.1)
          }
          self.push_mutation_event(
            events,
            RecordMutationEvent::new(
              kind=@core.MutationEventKind::Delete,
              record_name=rc.view_name,
              record_id=lk,
              record=None,
              old_record=Some(old_rec),
              changed_keys=[],
            ),
          )
        }
        ledger.set(rc.view_name, lk, is_member)
      }
    }
  }
}

///|
/// Emits `Create` view events for newly inserted physical entity record `record_id`,
/// covering all `FilteredEntity` views on `entity_name` and all `FilteredRelation` views
/// on `InlineForeignKey` relations hosted by `entity_name` whose FK was populated at insert time.
async fn ERStorage::emit_creation_view_events_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  entity_name : String,
  record_id : String,
  created : Record,
  events : Array[RecordMutationEvent],
  ledger : MembershipLedger,
) -> Unit raise StorageError {
  // 1. Direct FilteredEntity views on entity_name (in topological view_order)
  //    Local-only predicates evaluate in memory in a single pass with zero extra SQL queries.
  let base_mapping = self.require_entity(entity_name)
  for vname in self.table_map.view_order {
    match self.table_map.get_view(vname) {
      Some(v) if v.is_entity_view() && v.resolved_base_name == entity_name => {
        let is_member = if is_local_only_match_exp(
            base_mapping,
            v.resolved_match_exp,
          ) {
          self.eval_local_match_exp_bool(
            base_mapping,
            v.resolved_match_exp,
            created.fields,
          )
        } else {
          let matched = self.check_entity_ids_match_view_in_tx(tx, v, [
            record_id,
          ])
          matched.contains(record_id)
        }
        let was_member = ledger.get(v.view_name, record_id).unwrap_or(false)
        if is_member && !was_member {
          self.push_mutation_event(
            events,
            RecordMutationEvent::new(
              kind=@core.MutationEventKind::Create,
              record_name=v.view_name,
              record_id~,
              record=Some(created.clone()),
              old_record=None,
              changed_keys=populated_keys_of_record(created),
            ),
          )
        }
        ledger.set(v.view_name, record_id, is_member)
      }
      _ => ()
    }
  }

  // 2. FilteredRelation views on InlineForeignKey relations hosted by entity_name
  for rname in self.table_map.relation_order {
    match self.table_map.get_relation(rname) {
      Some(rel) =>
        match rel.layout {
          RelationLayout::InlineForeignKey(host_entity~, fk_property~, ..) if host_entity ==
            entity_name =>
            match created.get(fk_property) {
              Some(@driver.SqlValue::Text(ref_id)) => {
                let (sid, tid) = if rel.cardinality ==
                  @core.Cardinality::OneToMany {
                  (ref_id, record_id)
                } else {
                  (record_id, ref_id)
                }
                let lk = inline_link_key(sid, tid)
                for vname in self.table_map.view_order {
                  match self.table_map.get_view(vname) {
                    Some(rv) if rv.is_relation_view() &&
                      rv.resolved_base_name == rel.relation_name => {
                      let matched = self.check_inline_links_match_view_in_tx(
                        tx,
                        rv,
                        rel,
                        [(sid, tid)],
                      )
                      let is_member = matched.contains(lk)
                      let was_member = ledger
                        .get(rv.view_name, lk)
                        .unwrap_or(false)
                      if is_member && !was_member {
                        self.push_mutation_event(
                          events,
                          RecordMutationEvent::new(
                            kind=@core.MutationEventKind::Create,
                            record_name=rv.view_name,
                            record_id=lk,
                            record=Some(make_inline_link_record(sid, tid)),
                            old_record=None,
                            changed_keys=["source_id", "target_id"],
                          ),
                        )
                      }
                      ledger.set(rv.view_name, lk, is_member)
                    }
                    _ => ()
                  }
                }
              }
              _ => ()
            }
          _ => ()
        }
      None => ()
    }
  }
}

///|
/// Emits `Create` events for all `FilteredRelation` views whose base is JoinTable `base_rel`.
async fn ERStorage::emit_creation_join_rel_view_events_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  base_rel : RelationMapping,
  link_id : String,
  link_rec : Record,
  events : Array[RecordMutationEvent],
  ledger : MembershipLedger,
) -> Unit raise StorageError {
  for vname in self.table_map.view_order {
    match self.table_map.get_view(vname) {
      Some(rv) if rv.is_relation_view() &&
        rv.resolved_base_name == base_rel.relation_name => {
        let matched = self.check_join_link_ids_match_view_in_tx(
          tx,
          rv,
          base_rel,
          [link_id],
        )
        let is_member = matched.contains(link_id)
        let was_member = ledger.get(rv.view_name, link_id).unwrap_or(false)
        if is_member && !was_member {
          self.push_mutation_event(
            events,
            RecordMutationEvent::new(
              kind=@core.MutationEventKind::Create,
              record_name=rv.view_name,
              record_id=link_id,
              record=Some(link_rec.clone()),
              old_record=None,
              changed_keys=populated_keys_of_record(link_rec),
            ),
          )
        }
        ledger.set(rv.view_name, link_id, is_member)
      }
      _ => ()
    }
  }
}

///|
/// Snapshot of `FilteredRelation` membership for a single `InlineForeignKey` column transition
/// on a host entity row during `update_in_tx`.
priv struct InlineFkTransitionCheck {
  host_record_id : String
  relation_name : String
  old_pair : (String, String)?
  new_pair : (String, String)?
  // view_name -> was_old_pair_member
  old_members_by_view : Map[String, Bool]
}

///|
async fn ERStorage::collect_inline_fk_transition_checks_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  host_entity : String,
  existing : Array[Record],
  patch : Map[String, @driver.SqlValue],
) -> (Array[InlineFkTransitionCheck], BeforeViewChecks) raise StorageError {
  let transitions : Array[InlineFkTransitionCheck] = []
  let endpoint_checks = BeforeViewChecks::empty()
  for rname in self.table_map.relation_order {
    let rel = match self.table_map.get_relation(rname) {
      Some(r) => r
      None => continue
    }
    match rel.layout {
      RelationLayout::InlineForeignKey(host_entity=rel_host, fk_property~, ..) if rel_host ==
        host_entity &&
        patch.contains(fk_property) => {
        let new_fk_val = patch
          .get(fk_property)
          .unwrap_or(@driver.SqlValue::Null)
        let new_ref_opt : String? = match new_fk_val {
          @driver.SqlValue::Text(s) if s.length() > 0 => Some(s)
          _ => None
        }
        let rel_views : Array[ViewMapping] = []
        for vname in self.table_map.view_order {
          match self.table_map.get_view(vname) {
            Some(rv) if rv.is_relation_view() &&
              rv.resolved_base_name == rel.relation_name => rel_views.push(rv)
            _ => ()
          }
        }
        let touched_src_ids : Array[String] = []
        let touched_tgt_ids : Array[String] = []
        let old_pairs_all : Array[(String, String)] = []
        let row_pairs : Array[(String, (String, String)?, (String, String)?)] = []
        for old_rec in existing {
          let hid = match old_rec.id() {
            Some(id) => id
            None => continue
          }
          let old_ref_opt : String? = match old_rec.get(fk_property) {
            Some(@driver.SqlValue::Text(s)) if s.length() > 0 => Some(s)
            _ => None
          }
          if old_ref_opt == new_ref_opt {
            continue
          }
          let old_pair : (String, String)? = match old_ref_opt {
            Some(old_ref) => {
              let pair = if rel.cardinality == @core.Cardinality::OneToMany {
                (old_ref, hid)
              } else {
                (hid, old_ref)
              }
              append_unique_str(touched_src_ids, pair.0)
              append_unique_str(touched_tgt_ids, pair.1)
              old_pairs_all.push(pair)
              Some(pair)
            }
            None => None
          }
          let new_pair : (String, String)? = match new_ref_opt {
            Some(new_ref) => {
              let pair = if rel.cardinality == @core.Cardinality::OneToMany {
                (new_ref, hid)
              } else {
                (hid, new_ref)
              }
              append_unique_str(touched_src_ids, pair.0)
              append_unique_str(touched_tgt_ids, pair.1)
              Some(pair)
            }
            None => None
          }
          row_pairs.push((hid, old_pair, new_pair))
        }
        if touched_src_ids.length() > 0 || touched_tgt_ids.length() > 0 {
          endpoint_checks.append_from(
            self.collect_link_endpoint_checks_in_tx(
              tx, rel, touched_src_ids, touched_tgt_ids,
            ),
          )
        }
        if rel_views.length() > 0 && row_pairs.length() > 0 {
          let before_by_view : Map[String, Map[String, Bool]] = Map([])
          for rv in rel_views {
            let m = self.check_inline_links_match_view_in_tx(
              tx, rv, rel, old_pairs_all,
            )
            before_by_view.set(rv.view_name, m)
          }
          for rp in row_pairs {
            let (hid, old_p, new_p) = rp
            let old_members : Map[String, Bool] = Map([])
            match old_p {
              Some(op) => {
                let lk = inline_link_key(op.0, op.1)
                for rv in rel_views {
                  match before_by_view.get(rv.view_name) {
                    Some(m) if m.contains(lk) =>
                      old_members.set(rv.view_name, true)
                    _ => ()
                  }
                }
              }
              None => ()
            }
            transitions.push({
              host_record_id: hid,
              relation_name: rel.relation_name,
              old_pair: old_p,
              new_pair: new_p,
              old_members_by_view: old_members,
            })
          }
        }
      }
      _ => ()
    }
  }
  (transitions, endpoint_checks)
}

///|
async fn ERStorage::settle_inline_fk_transitions_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  transitions : Array[InlineFkTransitionCheck],
  events : Array[RecordMutationEvent],
  ledger : MembershipLedger,
) -> Unit raise StorageError {
  for tr in transitions {
    let rel = self.require_relation(tr.relation_name)
    for vname in self.table_map.view_order {
      match self.table_map.get_view(vname) {
        Some(rv) if rv.is_relation_view() &&
          rv.resolved_base_name == tr.relation_name => {
          // Old edge disappeared -> Delete if it was a member
          match tr.old_pair {
            Some(op) => {
              let old_lk = inline_link_key(op.0, op.1)
              let was_member = match ledger.get(rv.view_name, old_lk) {
                Some(prev) => prev
                None => tr.old_members_by_view.contains(rv.view_name)
              }
              if was_member {
                self.push_mutation_event(
                  events,
                  RecordMutationEvent::new(
                    kind=@core.MutationEventKind::Delete,
                    record_name=rv.view_name,
                    record_id=old_lk,
                    record=None,
                    old_record=Some(make_inline_link_record(op.0, op.1)),
                    changed_keys=[],
                  ),
                )
              }
              ledger.set(rv.view_name, old_lk, false)
            }
            None => ()
          }
          // New edge appeared -> Create if it now satisfies the FilteredRelation predicate
          match tr.new_pair {
            Some(np) => {
              let new_lk = inline_link_key(np.0, np.1)
              let matched = self.check_inline_links_match_view_in_tx(
                tx,
                rv,
                rel,
                [np],
              )
              let is_member = matched.contains(new_lk)
              let was_member = ledger.get(rv.view_name, new_lk).unwrap_or(false)
              if is_member && !was_member {
                self.push_mutation_event(
                  events,
                  RecordMutationEvent::new(
                    kind=@core.MutationEventKind::Create,
                    record_name=rv.view_name,
                    record_id=new_lk,
                    record=Some(make_inline_link_record(np.0, np.1)),
                    old_record=None,
                    changed_keys=["source_id", "target_id"],
                  ),
                )
              }
              ledger.set(rv.view_name, new_lk, is_member)
            }
            None => ()
          }
        }
        _ => ()
      }
    }
  }
}

///|
/// Collects before-mutation membership snapshots for direct `FilteredRelation` views
/// whose `resolved_base_name == base_rel.relation_name` on the given JoinTable `link_ids`.
async fn ERStorage::collect_direct_join_rel_view_checks_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  base_rel : RelationMapping,
  link_ids : Array[String],
  before_records : Map[String, Record],
) -> BeforeViewChecks raise StorageError {
  let checks = BeforeViewChecks::empty()
  if link_ids.length() == 0 {
    return checks
  }
  for vname in self.table_map.view_order {
    match self.table_map.get_view(vname) {
      Some(rv) if rv.is_relation_view() &&
        rv.resolved_base_name == base_rel.relation_name => {
        let before_members = self.check_join_link_ids_match_view_in_tx(
          tx, rv, base_rel, link_ids,
        )
        checks.relation_checks.push({
          view_name: rv.view_name,
          base_relation_name: base_rel.relation_name,
          is_join_table: true,
          candidate_join_ids: link_ids.copy(),
          candidate_inline_pairs: [],
          before_members,
          before_records,
        })
      }
      _ => ()
    }
  }
  checks
}

///|
/// Emits `Delete` events for direct `FilteredRelation` views on JoinTable links that were deleted.
fn ERStorage::emit_deleted_join_rel_view_events(
  self : ERStorage,
  checks : BeforeViewChecks,
  link_id : String,
  old_link : Record,
  events : Array[RecordMutationEvent],
  ledger : MembershipLedger,
) -> Unit {
  for rc in checks.relation_checks {
    let was_member = match ledger.get(rc.view_name, link_id) {
      Some(prev) => prev
      None => rc.before_members.contains(link_id)
    }
    if was_member {
      self.push_mutation_event(
        events,
        RecordMutationEvent::new(
          kind=@core.MutationEventKind::Delete,
          record_name=rc.view_name,
          record_id=link_id,
          record=None,
          old_record=Some(old_link.clone()),
          changed_keys=[],
        ),
      )
    }
    ledger.set(rc.view_name, link_id, false)
  }
}
