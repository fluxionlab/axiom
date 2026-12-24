///|
/// Unified read-only query executor abstracting over transaction-free `&@driver.DatabaseDriver`
/// (used by `ExecutionMode::ReadOnlyQuery`) and active `&@driver.TransactionConn`
/// (used by transactional dispatches and `BusinessTransactionScope`).
priv enum ReadExecutor {
  Driver(&@driver.DatabaseDriver)
  Tx(&@driver.TransactionConn)
}

///|
/// The driver of a controller that reads inside a transaction somebody else ends: queries go
/// through that transaction, and there is nothing else it does.
priv struct ReadsWithin {
  tx : &@driver.TransactionConn
  capabilities : @driver.DriverCapability
}

///|
fn[T] ReadsWithin::refuse(
  _self : ReadsWithin,
  what : String,
) -> T raise @driver.DriverError {
  raise @driver.DriverError::TransactionCapability(refusal_within(what))
}

///|
/// Only a handler of a migration is given such a controller.
fn refusal_within(what : String) -> String {
  "the controller of a migration handler only reads, inside the transaction of the migration: it cannot \{what}. Give back from the handler what the migration is to write; dispatch, erase and maintain once the migration has finished"
}

///|
impl @driver.DatabaseDriver for ReadsWithin with fn dialect(self) {
  self.tx.dialect()
}

///|
impl @driver.DatabaseDriver for ReadsWithin with fn capabilities(self) {
  self.capabilities
}

///|
impl @driver.DatabaseDriver for ReadsWithin with fn query(self, sql, params) {
  self.tx.query(sql, params)
}

///|
impl @driver.DatabaseDriver for ReadsWithin with fn execute(self, _sql, _params) {
  self.refuse("write")
}

///|
impl @driver.DatabaseDriver for ReadsWithin with fn begin_transaction(
  self,
  _isolation,
) {
  self.refuse("open a transaction of its own")
}

///|
impl @driver.DatabaseDriver for ReadsWithin with fn commit(self, _tx) {
  self.refuse("commit")
}

///|
impl @driver.DatabaseDriver for ReadsWithin with fn rollback(self, _tx) {
  self.refuse("roll back")
}

///|
impl @driver.DatabaseDriver for ReadsWithin with fn close(self) {
  self.refuse("close the driver")
}

///|
impl @driver.DatabaseDriver for ReadsWithin with fn try_acquire_advisory_lock(
  self,
  _key,
) {
  self.refuse("take a lock of its own")
}

///|
async fn ReadExecutor::find_records(
  self : ReadExecutor,
  storage : @storage.ERStorage,
  entity_name : String,
  match_exp~ : @storage.MatchExp = @storage.MatchExp::All,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
  limit~ : Int32? = None,
  modifier~ : @storage.Modifier? = None,
  include_distance_as~ : String? = None,
  iterative_scan~ : @storage.HnswIterativeScan? = None,
) -> Array[@storage.Record] raise RuntimeError {
  match self {
    ReadExecutor::Driver(driver) =>
      storage.find(
        driver,
        entity_name,
        match_exp~,
        query~,
        limit~,
        modifier~,
        include_distance_as~,
        iterative_scan~,
      ) catch {
        err => raise RuntimeError::Storage(err)
      }
    ReadExecutor::Tx(tx) =>
      storage.find_in_tx(
        tx,
        entity_name,
        match_exp~,
        query~,
        limit~,
        modifier~,
        include_distance_as~,
        iterative_scan~,
      ) catch {
        err => raise RuntimeError::Storage(err)
      }
  }
}

///|
async fn ReadExecutor::find_one(
  self : ReadExecutor,
  storage : @storage.ERStorage,
  entity_name : String,
  match_exp : @storage.MatchExp,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
  modifier~ : @storage.Modifier? = None,
  include_distance_as~ : String? = None,
  iterative_scan~ : @storage.HnswIterativeScan? = None,
) -> @storage.Record? raise RuntimeError {
  match self {
    ReadExecutor::Driver(driver) =>
      storage.find_one(
        driver,
        entity_name,
        match_exp,
        query~,
        modifier~,
        include_distance_as~,
        iterative_scan~,
      ) catch {
        err => raise RuntimeError::Storage(err)
      }
    ReadExecutor::Tx(tx) =>
      storage.find_one_in_tx(
        tx,
        entity_name,
        match_exp,
        query~,
        modifier~,
        include_distance_as~,
        iterative_scan~,
      ) catch {
        err => raise RuntimeError::Storage(err)
      }
  }
}

///|
async fn ReadExecutor::find_relations(
  self : ReadExecutor,
  storage : @storage.ERStorage,
  relation_name : String,
  source_id~ : String? = None,
  target_id~ : String? = None,
  match_exp~ : @storage.MatchExp = @storage.MatchExp::All,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
  modifier~ : @storage.Modifier? = None,
) -> Array[@storage.Record] raise RuntimeError {
  match self {
    ReadExecutor::Driver(driver) =>
      storage.find_relations(
        driver,
        relation_name,
        source_id~,
        target_id~,
        match_exp~,
        query~,
        modifier~,
      ) catch {
        err => raise RuntimeError::Storage(err)
      }
    ReadExecutor::Tx(tx) =>
      storage.find_relations_in_tx(
        tx,
        relation_name,
        source_id~,
        target_id~,
        match_exp~,
        query~,
        modifier~,
      ) catch {
        err => raise RuntimeError::Storage(err)
      }
  }
}

///|
async fn ReadExecutor::get_global_value(
  self : ReadExecutor,
  storage : @storage.ERStorage,
  key : String,
) -> @driver.SqlValue? raise RuntimeError {
  match self {
    ReadExecutor::Driver(driver) =>
      storage.get_global_value(driver, key) catch {
        err => raise RuntimeError::Storage(err)
      }
    ReadExecutor::Tx(tx) =>
      storage.get_global_value_in_tx(tx, key) catch {
        err => raise RuntimeError::Storage(err)
      }
  }
}

///|
async fn ReadExecutor::count(
  self : ReadExecutor,
  storage : @storage.ERStorage,
  entity_name : String,
  match_exp~ : @storage.MatchExp = @storage.MatchExp::All,
) -> Int64 raise RuntimeError {
  match self {
    ReadExecutor::Driver(driver) =>
      storage.count(driver, entity_name, match_exp~) catch {
        err => raise RuntimeError::Storage(err)
      }
    ReadExecutor::Tx(tx) =>
      storage.count_in_tx(tx, entity_name, match_exp~) catch {
        err => raise RuntimeError::Storage(err)
      }
  }
}

///|
async fn ReadExecutor::aggregate(
  self : ReadExecutor,
  storage : @storage.ERStorage,
  entity_name : String,
  request : @storage.AggregateRequest,
) -> Array[@storage.AggregateRow] raise RuntimeError {
  match self {
    ReadExecutor::Driver(driver) =>
      storage.aggregate(driver, entity_name, request) catch {
        err => raise RuntimeError::Storage(err)
      }
    ReadExecutor::Tx(tx) =>
      storage.aggregate_in_tx(tx, entity_name, request) catch {
        err => raise RuntimeError::Storage(err)
      }
  }
}

///|
async fn ReadExecutor::find_page(
  self : ReadExecutor,
  storage : @storage.ERStorage,
  entity_name : String,
  match_exp~ : @storage.MatchExp = @storage.MatchExp::All,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
  order_by~ : Array[@storage.OrderBy] = [],
  page~ : @storage.PageRequest,
  include_total~ : Bool = false,
  include_distance_as~ : String? = None,
  iterative_scan~ : @storage.HnswIterativeScan? = None,
) -> @storage.PageResult raise RuntimeError {
  match self {
    ReadExecutor::Driver(driver) =>
      storage.find_page(
        driver,
        entity_name,
        match_exp~,
        query~,
        order_by~,
        page~,
        include_total~,
        include_distance_as~,
        iterative_scan~,
      ) catch {
        err => raise RuntimeError::Storage(err)
      }
    ReadExecutor::Tx(tx) =>
      storage.find_page_in_tx(
        tx,
        entity_name,
        match_exp~,
        query~,
        order_by~,
        page~,
        include_total~,
        include_distance_as~,
        iterative_scan~,
      ) catch {
        err => raise RuntimeError::Storage(err)
      }
  }
}

///|
/// Strips Pass 4 `@secret` and `@secretPii` columns from every hydrated `EquiJoinLookupSpec`
/// target attached to `records.relations[lookup.alias_name]`.
fn redact_equi_join_lookups(
  plan : @core.CompiledSchemaPlan,
  table_map : @storage.EntityToTableMap,
  records : Array[@storage.Record],
  lookups : Array[@storage.EquiJoinLookupSpec],
) -> Array[@storage.Record] {
  if lookups.length() == 0 || records.length() == 0 {
    return records
  }
  let secrets_by_alias : Map[String, Map[String, Bool]] = Map([])
  let mut any_secret = false
  for lookup in lookups {
    let secret_set = collect_secret_columns(
      plan,
      table_map,
      lookup.target_entity,
    )
    if !secret_set.is_empty() {
      any_secret = true
      secrets_by_alias.set(lookup.alias_name, secret_set)
    }
  }
  if !any_secret {
    return records
  }
  let out : Array[@storage.Record] = []
  for rec in records {
    let clean_relations : Map[String, @storage.HydratedRelation] = Map([])
    rec.relations.each(fn(alias_name, hrel) {
      match secrets_by_alias.get(alias_name) {
        Some(secret_set) => {
          let redacted_hrel = match hrel {
            @storage.HydratedRelation::One(None) =>
              @storage.HydratedRelation::One(None)
            @storage.HydratedRelation::One(Some(rr)) =>
              @storage.HydratedRelation::One(
                Some(
                  @storage.RelatedRecord::new(
                    fields=strip_secret_fields_map(rr.fields, secret_set),
                    nested_nodes=rr.nested_nodes,
                    nested_links=rr.nested_links,
                  ),
                ),
              )
            @storage.HydratedRelation::Many(list) =>
              @storage.HydratedRelation::Many(
                list.map(fn(rr) {
                  @storage.RelatedRecord::new(
                    fields=strip_secret_fields_map(rr.fields, secret_set),
                    nested_nodes=rr.nested_nodes,
                    nested_links=rr.nested_links,
                  )
                }),
              )
          }
          clean_relations.set(alias_name, redacted_hrel)
        }
        None => clean_relations.set(alias_name, hrel)
      }
    })
    out.push(@storage.Record::new(fields=rec.fields, relations=clean_relations))
  }
  out
}

///|
/// Reads the rows and takes their secret columns out by the lookups as they are
/// when it is called: the application may change its own array while the rows
/// are being read.
async fn ReadExecutor::hydrate_lookups(
  self : ReadExecutor,
  storage : @storage.ERStorage,
  records : Array[@storage.Record],
  lookups : Array[@storage.EquiJoinLookupSpec],
) -> Array[@storage.Record] raise RuntimeError {
  let lookups = lookups.copy()
  let hydrated = match self {
    ReadExecutor::Driver(driver) =>
      storage.hydrate_equi_joins(driver, records, lookups) catch {
        err => raise RuntimeError::Storage(err)
      }
    ReadExecutor::Tx(tx) =>
      storage.hydrate_equi_joins_in_tx(tx, records, lookups) catch {
        err => raise RuntimeError::Storage(err)
      }
  }
  redact_equi_join_lookups(
    storage.schema.plan(),
    storage.table_map(@kernel.Cap::mint()),
    hydrated,
    lookups,
  )
}

///|
fn merge_get_match_exp(
  policy_match : @core.BoolExp?,
  caller_match : @storage.MatchExp?,
) -> @storage.MatchExp {
  let pm = match policy_match {
    Some(exp) => Some(@storage.bool_exp_to_match_exp(exp))
    None => None
  }
  match (pm, caller_match) {
    (None, None) => @storage.MatchExp::All
    (Some(p), None) => p
    (None, Some(c)) => c
    (Some(p), Some(c)) => @storage.MatchExp::And(p, c)
  }
}

///|
/// Recognizes both bare `"*"` and qualified `"<record>.*"` wildcard projection tokens,
/// staying aligned with `src/core` Pass 2/3 wildcard semantics.
fn is_wildcard_attr_token(token : String) -> Bool {
  token == "*" || token.has_suffix(".*")
}

///|
fn normalize_wildcard_fields(fields : Array[String]) -> Array[String] {
  let out : Array[String] = []
  for f in fields {
    if is_wildcard_attr_token(f) {
      out.push("*")
    } else {
      out.push(f)
    }
  }
  out
}

///|
fn policy_attrs_unrestricted(policy_attrs : ArrayView[String]) -> Bool {
  if policy_attrs.length() == 0 {
    return true
  }
  for a in policy_attrs {
    if is_wildcard_attr_token(a) {
      return true
    }
  }
  false
}

///|
/// Monotonically merges `DataPolicy.attribute_query` with caller `AttributeQuery`.
/// When `policy_attrs` is non-empty and does not contain a wildcard (`"*"` or `"<record>.*"`),
/// the caller can never widen projection beyond `policy_attrs`. If the caller explicitly asks
/// solely for non-permitted columns (empty intersection), fails closed with `AdmissionDenied`.
fn merge_get_attribute_query(
  interaction_name : String,
  policy_attrs : ArrayView[String],
  caller_query : @storage.AttributeQuery?,
) -> @storage.AttributeQuery raise RuntimeError {
  if policy_attrs_unrestricted(policy_attrs) {
    return match caller_query {
      None | Some(@storage.AttributeQuery::All) => @storage.AttributeQuery::All
      Some(@storage.AttributeQuery::Fields(req_fields)) =>
        @storage.AttributeQuery::Fields(normalize_wildcard_fields(req_fields))
      Some(@storage.AttributeQuery::Tree(fields~, relations~)) =>
        @storage.AttributeQuery::Tree(
          fields=normalize_wildcard_fields(fields),
          relations~,
        )
    }
  }
  let allowed : Map[String, Bool] = Map([])
  for a in policy_attrs {
    allowed.set(a, true)
  }
  match caller_query {
    None | Some(@storage.AttributeQuery::All) =>
      @storage.AttributeQuery::Fields([..policy_attrs])
    Some(@storage.AttributeQuery::Fields(req_fields)) => {
      let mut has_star = false
      for f in req_fields {
        if is_wildcard_attr_token(f) {
          has_star = true
          break
        }
      }
      if has_star {
        @storage.AttributeQuery::Fields([..policy_attrs])
      } else {
        let intersected : Array[String] = []
        let seen : Map[String, Bool] = Map([])
        for f in req_fields {
          if allowed.contains(f) && !seen.contains(f) {
            seen.set(f, true)
            intersected.push(f)
          }
        }
        if intersected.length() == 0 {
          raise RuntimeError::admission_denied(
            interaction=interaction_name,
            condition="DataPolicy.attribute_query",
            reason="requested attributes are not permitted by DataPolicy",
          )
        }
        @storage.AttributeQuery::Fields(intersected)
      }
    }
    Some(@storage.AttributeQuery::Tree(fields~, relations~)) => {
      let mut has_star = false
      for f in fields {
        if is_wildcard_attr_token(f) {
          has_star = true
          break
        }
      }
      let intersected_fields : Array[String] = if has_star {
        [..policy_attrs]
      } else {
        let out : Array[String] = []
        let seen : Map[String, Bool] = Map([])
        for f in fields {
          if allowed.contains(f) && !seen.contains(f) {
            seen.set(f, true)
            out.push(f)
          }
        }
        out
      }
      if intersected_fields.length() == 0 {
        raise RuntimeError::admission_denied(
          interaction=interaction_name,
          condition="DataPolicy.attribute_query",
          reason="requested attributes are not permitted by DataPolicy",
        )
      }
      let filtered_relations : Array[@storage.RelationQuery] = []
      for rq in relations {
        if allowed.contains(rq.property) {
          filtered_relations.push(rq)
        }
      }
      @storage.AttributeQuery::Tree(
        fields=intersected_fields,
        relations=filtered_relations,
      )
    }
  }
}

///|
/// `Schema::compile` refuses a policy whose modifier cannot be read.
fn policy_modifier(
  interaction_name : String,
  policy : @core.DataPolicy,
) -> @storage.Modifier? raise RuntimeError {
  if policy.modifier is None {
    return None
  }
  let read = match policy.read_modifier() {
    Ok(read) => read
    Err(problem) =>
      raise RuntimeError::Storage(
        @storage.StorageError::InvalidQuery(
          "DataPolicy.modifier of '\{interaction_name}': \{problem}",
        ),
      )
  }
  let order_by = [
    for order in read.order_by => {
      let nulls : @storage.NullsOrder? = order.nulls_first.map(first => {
        if first {
          @storage.NullsOrder::NullsFirst
        } else {
          @storage.NullsOrder::NullsLast
        }
      })
      if order.descending {
        @storage.OrderBy::desc(order.path, nulls~)
      } else {
        @storage.OrderBy::asc(order.path, nulls~)
      }
    }
  ]
  Some(@storage.Modifier::new(order_by~, limit=read.limit, offset=read.offset))
}

///|
/// Monotonically merges `DataPolicy.modifier` with caller `Modifier`:
/// `limit` takes the stricter minimum when both are present so callers cannot exceed
/// a policy page-size cap; `offset` and `order_by` prefer caller settings with policy fallback.
fn merge_get_modifier(
  policy_mod : @storage.Modifier?,
  caller_mod : @storage.Modifier?,
) -> @storage.Modifier? {
  match (policy_mod, caller_mod) {
    (None, None) => None
    (Some(p), None) => Some(p)
    (None, Some(c)) => Some(c)
    (Some(p), Some(c)) => {
      let merged_limit : Int32? = match (p.limit, c.limit) {
        (Some(pl), Some(cl)) => Some(if cl < pl { cl } else { pl })
        (Some(pl), None) => Some(pl)
        (None, Some(cl)) => Some(cl)
        (None, None) => None
      }
      let merged_offset : Int32? = match c.offset {
        Some(_) => c.offset
        None => p.offset
      }
      let merged_order = if c.order_by.length() > 0 {
        c.order_by
      } else {
        p.order_by
      }
      Some(
        @storage.Modifier::new(
          order_by=merged_order,
          limit=merged_limit,
          offset=merged_offset,
        ),
      )
    }
  }
}

///|
/// Collects the Pass 4 `@secret` column set for `record_name` (and its resolved physical
/// base entity/relation, plus an optional edge `relation_name` when redacting hydrated links).
fn collect_secret_columns(
  plan : @core.CompiledSchemaPlan,
  table_map : @storage.EntityToTableMap,
  record_name : String,
  relation_name~ : String? = None,
) -> Map[String, Bool] {
  let secret_set : Map[String, Bool] = Map([])
  let add_plan_secrets = fn(name : String) -> Unit {
    match plan.find_record_plan(name) {
      Some(rp) =>
        for col in rp.redacted_secret_columns {
          secret_set.set(col, true)
        }
      None => ()
    }
  }
  add_plan_secrets(record_name)
  let base_ent = table_map.resolve_base_entity_name(record_name)
  if base_ent != record_name {
    add_plan_secrets(base_ent)
  }
  let base_rel = table_map.resolve_base_relation_name(record_name)
  if base_rel != record_name {
    add_plan_secrets(base_rel)
  }
  match relation_name {
    Some(rname) => {
      add_plan_secrets(rname)
      let rbase = table_map.resolve_base_relation_name(rname)
      if rbase != rname {
        add_plan_secrets(rbase)
      }
    }
    None => ()
  }
  secret_set
}

///|
fn strip_secret_fields_map(
  fields : Map[String, @driver.SqlValue],
  secret_set : Map[String, Bool],
) -> Map[String, @driver.SqlValue] {
  let clean : Map[String, @driver.SqlValue] = Map([])
  if secret_set.is_empty() {
    fields.each(fn(k, v) { clean.set(k, v) })
    return clean
  }
  fields.each(fn(k, v) { if !secret_set.contains(k) { clean.set(k, v) } })
  clean
}

///|
/// Recursively redacts Pass 4 `@secret` columns across a hydrated `RelatedRecord`
/// and every reachable node in its `nested_nodes` arena to arbitrary depth.
fn redact_related_record(
  plan : @core.CompiledSchemaPlan,
  table_map : @storage.EntityToTableMap,
  target_entity : String,
  relation_name : String,
  rr : @storage.RelatedRecord,
) -> @storage.RelatedRecord {
  let root_secrets = collect_secret_columns(
    plan,
    table_map,
    target_entity,
    relation_name=Some(relation_name),
  )
  let clean_root_fields = strip_secret_fields_map(rr.fields, root_secrets)
  let clean_nodes : Array[@storage.HydratedNode] = rr.nested_nodes.map(fn(n) {
    n.clone()
  })

  if clean_nodes.length() > 0 {
    let queue : Array[(Int32, String, String)] = []
    let enqueue_links = fn(
      owner_entity : String,
      links : Map[String, @storage.HydratedNodeLinks],
    ) -> Unit {
      links.each(fn(child_prop, link_val) {
        let (child_ent, child_rel) = match
          table_map.get_relation_endpoint(owner_entity, child_prop) {
          Some(ep) => (ep.target_entity, ep.relation_name)
          None => (child_prop, child_prop)
        }
        match link_val {
          @storage.HydratedNodeLinks::One(Some(idx)) =>
            queue.push((idx, child_ent, child_rel))
          @storage.HydratedNodeLinks::One(None) => ()
          @storage.HydratedNodeLinks::Many(indices) =>
            for idx in indices {
              queue.push((idx, child_ent, child_rel))
            }
        }
      })
    }
    enqueue_links(target_entity, rr.nested_links)
    let visited : Map[Int32, Bool] = Map([])
    let mut head = 0
    while head < queue.length() {
      let (idx, node_entity, node_rel) = queue[head]
      head = head + 1
      if idx < 0 || idx >= clean_nodes.length() || visited.contains(idx) {
        continue
      }
      visited.set(idx, true)
      let node = clean_nodes[idx]
      let node_secrets = collect_secret_columns(
        plan,
        table_map,
        node_entity,
        relation_name=Some(node_rel),
      )
      clean_nodes[idx] = @storage.HydratedNode::new(
        fields=strip_secret_fields_map(node.fields, node_secrets),
        links=node.links.copy(),
      )
      enqueue_links(node_entity, node.links)
    }
  }

  @storage.RelatedRecord::new(
    fields=clean_root_fields,
    nested_nodes=clean_nodes,
    nested_links=rr.nested_links.copy(),
  )
}

///|
/// Recursively strips Pass 4 `@secret` (`redacted_secret_columns`) from queried records
/// across top-level `Record.fields`, 1-hop `Record.relations` (`One`/`Many`), and
/// arbitrary-depth `RelatedRecord.nested_nodes`.
fn redact_secret_columns_from_records(
  plan : @core.CompiledSchemaPlan,
  table_map : @storage.EntityToTableMap,
  record_name : String,
  records : Array[@storage.Record],
) -> Array[@storage.Record] {
  let root_secrets = collect_secret_columns(plan, table_map, record_name)
  let out : Array[@storage.Record] = []
  for rec in records {
    let clean_fields = strip_secret_fields_map(rec.fields, root_secrets)
    let clean_relations : Map[String, @storage.HydratedRelation] = Map([])
    rec.relations.each(fn(rel_prop, hrel) {
      let (target_entity, rel_name) = match
        table_map.get_relation_endpoint(record_name, rel_prop) {
        Some(ep) => (ep.target_entity, ep.relation_name)
        None => (rel_prop, rel_prop)
      }
      let redacted_hrel = match hrel {
        @storage.HydratedRelation::One(None) =>
          @storage.HydratedRelation::One(None)
        @storage.HydratedRelation::One(Some(rr)) =>
          @storage.HydratedRelation::One(
            Some(
              redact_related_record(
                plan, table_map, target_entity, rel_name, rr,
              ),
            ),
          )
        @storage.HydratedRelation::Many(list) =>
          @storage.HydratedRelation::Many(
            list.map(fn(rr) {
              redact_related_record(
                plan, table_map, target_entity, rel_name, rr,
              )
            }),
          )
      }
      clean_relations.set(rel_prop, redacted_hrel)
    })
    out.push(
      @storage.Record::new(fields=clean_fields, relations=clean_relations),
    )
  }
  out
}

///|
fn query_includes_field(query : @storage.AttributeQuery, name : String) -> Bool {
  match query {
    All => true
    Fields(fields) | Tree(fields~, ..) =>
      fields.contains(name) || fields.contains("*")
  }
}

///|
/// `query` with `names` too. One without any field stays so, to be refused.
fn query_with_fields(
  query : @storage.AttributeQuery,
  names : Array[String],
) -> @storage.AttributeQuery {
  match query {
    Fields([_, ..] as fields) => Fields([..fields, ..names])
    Tree(fields=[_, ..] as fields, relations~) =>
      Tree(fields=[..fields, ..names], relations~)
    _ => query
  }
}

///|
fn records_without_fields(
  records : Array[@storage.Record],
  names : Array[String],
) -> Array[@storage.Record] {
  records.map(record => {
    let fields : Map[String, @driver.SqlValue] = Map([])
    for name, value in record.fields {
      if !names.contains(name) {
        fields[name] = value
      }
    }
    @storage.Record::new(fields~, relations=record.relations)
  })
}

///|
/// Executes the declarative `interaction.data` read query for an `ActionKind::Get`
/// interaction via `reader`, monotonically merging `DataPolicy` and caller `GetQueryOptions`
/// and applying full-depth Pass 4 `@secret` response redaction.
/// An entity, a relation and a view of either are read by the same rule.
/// When `capture_ids == true`, preserves ordered matched record IDs internally even if
/// `DataPolicy.attribute_query` or caller `AttributeQuery` omitted `"id"`, without leaking
/// `"id"` into the returned visible records. A link that has no id of its own is
/// `<source id>-><target id>`, as in its events.
async fn Controller::execute_get_query_with_audit_ids(
  self : Controller,
  reader : ReadExecutor,
  interaction : @core.Interaction,
  caller_query : GetQueryOptions?,
  capture_ids~ : Bool = false,
) -> (Array[@storage.Record], Array[String]) raise RuntimeError {
  let data_spec = match interaction.data {
    Some(d) => d
    None => return ([], [])
  }
  let record_name = data_spec.record_name
  let table_map = self.storage.table_map(@kernel.Cap::mint())
  let policy = data_spec.policy.unwrap_or(@core.DataPolicy::new())
  let caller = match caller_query {
    Some(query) => self.admit_get_query(interaction.name, record_name, query)
    None => GetQueryOptions::new()
  }
  let match_exp = merge_get_match_exp(policy.match_exp, caller.match_exp)
  let visible_query = merge_get_attribute_query(
    interaction.name,
    policy.attribute_query,
    caller.attribute_query,
  )
  let modifier = merge_get_modifier(
    policy_modifier(interaction.name, policy),
    caller.modifier,
  )
  // The columns that say which record a row is, read for the audit even if the
  // query leaves them out
  let is_relation = table_map.is_relation_or_relation_view(record_name)
  let id_columns = if is_relation &&
    table_map.get_relation(table_map.resolve_base_relation_name(record_name))
    is Some({ layout: InlineForeignKey(..), .. }) {
    ["source_id", "target_id"]
  } else {
    ["id"]
  }
  let hidden = if capture_ids {
    id_columns.filter(name => !query_includes_field(visible_query, name))
  } else {
    []
  }
  let query = query_with_fields(visible_query, hidden)
  let rows = if is_relation {
    for
      unsupported in [
        ("include_distance_as", caller.include_distance_as is Some(_)),
        ("iterative_scan", caller.iterative_scan is Some(_)),
      ] {
      if unsupported.1 {
        raise RuntimeError::Storage(
          @storage.StorageError::InvalidQuery(
            "\{unsupported.0} is not supported on relation targets",
          ),
        )
      }
    }
    reader.find_relations(
      self.storage,
      record_name,
      match_exp~,
      query~,
      // Given even if empty: the links are then ordered as records are, and
      // only those of this input if it shares a table with others
      modifier=Some(modifier.unwrap_or(@storage.Modifier::new())),
    )
  } else {
    reader.find_records(
      self.storage,
      record_name,
      match_exp~,
      query~,
      modifier~,
      include_distance_as=caller.include_distance_as,
      iterative_scan=caller.iterative_scan,
    )
  }
  let captured = if capture_ids {
    rows.filter_map(row => {
      match id_columns {
        ["source_id", ..] =>
          match (row.get("source_id"), row.get("target_id")) {
            (Some(Text(source)), Some(Text(target))) =>
              Some(@storage.inline_link_key(source, target))
            _ => None
          }
        _ => row.id()
      }
    })
  } else {
    []
  }
  let redacted = redact_secret_columns_from_records(
    self.schema.plan(),
    table_map,
    record_name,
    if hidden.is_empty() {
      rows
    } else {
      records_without_fields(rows, hidden)
    },
  )
  (redacted, captured)
}

///|
/// Executes the declarative `interaction.data` read query for an `ActionKind::Get`
/// interaction via `reader`, monotonically merging `DataPolicy` and caller `GetQueryOptions`
/// and applying full-depth Pass 4 `@secret` response redaction.
async fn Controller::execute_get_query(
  self : Controller,
  reader : ReadExecutor,
  interaction : @core.Interaction,
  caller_query : GetQueryOptions?,
) -> Array[@storage.Record] raise RuntimeError {
  let (rows, _) = self.execute_get_query_with_audit_ids(
    reader,
    interaction,
    caller_query,
    capture_ids=false,
  )
  rows
}
