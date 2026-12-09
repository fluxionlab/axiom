///|
/// Unified read-only query executor abstracting over transaction-free `&@driver.DatabaseDriver`
/// (used by `ExecutionMode::ReadOnlyQuery`) and active `&@driver.TransactionConn`
/// (used by transactional dispatches and `BusinessTransactionScope`) (`REQ-04`, `D-07`).
priv enum ReadExecutor {
  Driver(&@driver.DatabaseDriver)
  Tx(&@driver.TransactionConn)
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
) -> Array[@storage.Record] raise RuntimeError {
  match self {
    ReadExecutor::Driver(driver) =>
      storage.find(driver, entity_name, match_exp~, query~, limit~, modifier~) catch {
        err => raise RuntimeError::Storage(err)
      }
    ReadExecutor::Tx(tx) =>
      storage.find_in_tx(tx, entity_name, match_exp~, query~, limit~, modifier~) catch {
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
) -> @storage.Record? raise RuntimeError {
  match self {
    ReadExecutor::Driver(driver) =>
      storage.find_one(driver, entity_name, match_exp, query~, modifier~) catch {
        err => raise RuntimeError::Storage(err)
      }
    ReadExecutor::Tx(tx) =>
      storage.find_one_in_tx(tx, entity_name, match_exp, query~, modifier~) catch {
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
) -> Array[@storage.Record] raise RuntimeError {
  match self {
    ReadExecutor::Driver(driver) =>
      storage.find_relations(driver, relation_name, source_id~, target_id~) catch {
        err => raise RuntimeError::Storage(err)
      }
    ReadExecutor::Tx(tx) =>
      storage.find_relations_in_tx(tx, relation_name, source_id~, target_id~) catch {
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
fn policy_attrs_unrestricted(policy_attrs : Array[String]) -> Bool {
  if policy_attrs.length() == 0 {
    return true
  }
  for a in policy_attrs {
    if a == "*" {
      return true
    }
  }
  false
}

///|
/// Monotonically merges `DataPolicy.attribute_query` with caller `AttributeQuery`.
/// When `policy_attrs` is non-empty and does not contain `"*"`, the caller can never
/// widen projection beyond `policy_attrs`. If the caller explicitly asks solely for
/// non-permitted columns (empty intersection), fails closed with `AdmissionDenied`.
fn merge_get_attribute_query(
  interaction_name : String,
  policy_attrs : Array[String],
  caller_query : @storage.AttributeQuery?,
) -> @storage.AttributeQuery raise RuntimeError {
  if policy_attrs_unrestricted(policy_attrs) {
    return match caller_query {
      Some(q) => q
      None => @storage.AttributeQuery::All
    }
  }
  let allowed : Map[String, Bool] = Map([])
  for a in policy_attrs {
    allowed.set(a, true)
  }
  match caller_query {
    None | Some(@storage.AttributeQuery::All) =>
      @storage.AttributeQuery::Fields(policy_attrs.copy())
    Some(@storage.AttributeQuery::Fields(req_fields)) => {
      let mut has_star = false
      for f in req_fields {
        if f == "*" {
          has_star = true
          break
        }
      }
      if has_star {
        @storage.AttributeQuery::Fields(policy_attrs.copy())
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
          raise RuntimeError::AdmissionDenied(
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
        if f == "*" {
          has_star = true
          break
        }
      }
      let intersected_fields : Array[String] = if has_star {
        policy_attrs.copy()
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
        raise RuntimeError::AdmissionDenied(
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
fn parse_order_by_item(item : Json) -> @storage.OrderBy? {
  match item {
    Object(map) => {
      let prop = match map.get("property") {
        Some(String(s)) if s.length() > 0 => s
        _ =>
          match map.get("field") {
            Some(String(s)) if s.length() > 0 => s
            _ => return None
          }
      }
      let is_desc = match map.get("direction") {
        Some(String(d)) => d == "desc" || d == "DESC"
        _ =>
          match map.get("dir") {
            Some(String(d)) => d == "desc" || d == "DESC"
            _ => false
          }
      }
      let nulls : @storage.NullsOrder? = match map.get("nulls") {
        Some(String(n)) =>
          if n == "first" || n == "FIRST" || n == "NullsFirst" {
            Some(@storage.NullsOrder::NullsFirst)
          } else if n == "last" || n == "LAST" || n == "NullsLast" {
            Some(@storage.NullsOrder::NullsLast)
          } else {
            None
          }
        _ => None
      }
      if is_desc {
        Some(@storage.OrderBy::desc(prop, nulls~))
      } else {
        Some(@storage.OrderBy::asc(prop, nulls~))
      }
    }
    Array(pair) if pair.length() >= 2 =>
      match (pair[0], pair[1]) {
        (String(prop), String(dir)) if prop.length() > 0 =>
          if dir == "desc" || dir == "DESC" {
            Some(@storage.OrderBy::desc(prop))
          } else {
            Some(@storage.OrderBy::asc(prop))
          }
        _ => None
      }
    _ => None
  }
}

///|
fn parse_policy_modifier(raw : Json?) -> @storage.Modifier? {
  match raw {
    None => None
    Some(Object(map)) => {
      let limit : Int32? = match map.get("limit") {
        Some(Number(n, ..)) => Some(n.to_int())
        _ => None
      }
      let offset : Int32? = match map.get("offset") {
        Some(Number(n, ..)) => Some(n.to_int())
        _ => None
      }
      let order_by : Array[@storage.OrderBy] = []
      let order_json = match map.get("orderBy") {
        Some(v) => Some(v)
        None => map.get("order_by")
      }
      match order_json {
        Some(Array(items)) =>
          for item in items {
            match parse_order_by_item(item) {
              Some(ob) => order_by.push(ob)
              None => ()
            }
          }
        Some(Object(_) as single) =>
          match parse_order_by_item(single) {
            Some(ob) => order_by.push(ob)
            None => ()
          }
        _ => ()
      }
      if limit is None && offset is None && order_by.length() == 0 {
        None
      } else {
        Some(@storage.Modifier::new(order_by~, limit~, offset~))
      }
    }
    _ => None
  }
}

///|
/// Monotonically merges `DataPolicy.modifier` with caller `Modifier`:
/// `limit` takes the stricter minimum when both are present so callers cannot exceed
/// a policy page-size cap; `offset` and `order_by` prefer caller settings with policy fallback.
fn merge_get_modifier(
  policy_raw : Json?,
  caller_mod : @storage.Modifier?,
) -> @storage.Modifier? {
  let policy_mod = parse_policy_modifier(policy_raw)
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
/// Strips any Pass 4 `@secret` (`redacted_secret_columns`) from queried records so
/// `ActionKind::Get` responses never leak secret columns.
fn redact_secret_columns_from_records(
  plan : @core.CompiledSchemaPlan,
  record_name : String,
  records : Array[@storage.Record],
) -> Array[@storage.Record] {
  match plan.find_record_plan(record_name) {
    None => records
    Some(rp) => {
      if rp.redacted_secret_columns.length() == 0 {
        return records
      }
      let secret_set : Map[String, Bool] = Map([])
      for col in rp.redacted_secret_columns {
        secret_set.set(col, true)
      }
      let out : Array[@storage.Record] = []
      for rec in records {
        let clean_fields : Map[String, @driver.SqlValue] = Map([])
        rec.fields.each(fn(k, v) {
          if !secret_set.contains(k) {
            clean_fields.set(k, v)
          }
        })
        out.push(
          @storage.Record::new(
            fields=clean_fields,
            relations=rec.relations.copy(),
          ),
        )
      }
      out
    }
  }
}

///|
/// Executes the declarative `interaction.data` read query for an `ActionKind::Get`
/// interaction via `reader`, monotonically merging `DataPolicy` and caller `GetQueryOptions`
/// and applying Pass 4 `@secret` response redaction.
async fn Controller::execute_get_query(
  self : Controller,
  reader : ReadExecutor,
  interaction : @core.Interaction,
  caller_query : GetQueryOptions?,
) -> Array[@storage.Record] raise RuntimeError {
  let data_spec = match interaction.data {
    Some(d) => d
    None => return []
  }
  let record_name = data_spec.record_name
  if self.storage.table_map.is_relation_or_relation_view(record_name) {
    let rels = reader.find_relations(self.storage, record_name)
    return redact_secret_columns_from_records(
      self.schema.plan(),
      record_name,
      rels,
    )
  }
  let (policy_match, policy_attrs, policy_mod) = match data_spec.policy {
    Some(p) => (p.match_exp, p.attribute_query, p.modifier)
    None => (None, [], None)
  }
  let (caller_match, caller_attr, caller_mod) = match caller_query {
    Some(q) => (q.match_exp, q.attribute_query, q.modifier)
    None => (None, None, None)
  }
  let effective_match = merge_get_match_exp(policy_match, caller_match)
  let effective_query = merge_get_attribute_query(
    interaction.name,
    policy_attrs,
    caller_attr,
  )
  let effective_modifier = merge_get_modifier(policy_mod, caller_mod)
  let rows = reader.find_records(
    self.storage,
    record_name,
    match_exp=effective_match,
    query=effective_query,
    modifier=effective_modifier,
  )
  redact_secret_columns_from_records(self.schema.plan(), record_name, rows)
}
