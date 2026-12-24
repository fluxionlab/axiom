///|
/// Per-record-type summary of `@pii` erasure or pseudonymization performed by
/// `Controller::erase_subject`.
#derive(Eq, Debug)
pub(all) struct SubjectErasureRecordReport {
  record_name : String
  is_relation : Bool
  affected_rows : Int32
  affected_columns : Array[String]
}

///|
/// Atomic compliance report returned by `Controller::erase_subject`.
#derive(Eq, Debug)
pub(all) struct SubjectErasureReport {
  subject_kind : String
  subject_id : String
  mode : PiiErasureMode
  /// One entry per relation or entity that declares `@pii` columns for the
  /// subject kind. `affected_rows` counts every row of the subject whose `@pii`
  /// columns were erased, including interaction event rows of a dedicated event
  /// entity that declares `@pii` columns.
  records : Array[SubjectErasureRecordReport]
  /// Rows deleted by `Erase`, interaction event rows excluded.
  fact_rows_erased : Int32
  /// Rows overwritten by `Pseudonymize`. Interaction event rows are deleted in
  /// both modes and are never counted here.
  fact_rows_pseudonymized : Int32
  derived_mutations_propagated : Int32
  /// Interaction event rows of the subject deleted from `_InteractionEvent_` and
  /// from every dedicated event entity (`Interaction.event_entity_name`), in both
  /// modes. Each such row is counted here and in neither `fact_rows_*` field.
  interaction_events_erased : Int32
  idempotency_rows_erased : Int32
  hook_rows_erased : Int32
}

///|
/// Collects every `@sensitivity(Secret)` column name and payload item name across
/// the entire compiled schema plan.
fn collect_all_schema_secret_keys(schema : @core.Schema) -> Map[String, Bool] {
  let out : Map[String, Bool] = Map([])
  let plan = schema.plan()
  for rp in plan.record_plans {
    for col in rp.redacted_secret_columns {
      out.set(col, true)
    }
  }
  for ip in plan.interaction_plans {
    for item in ip.redacted_payload_items {
      out.set(item, true)
    }
  }
  for inter in schema.interactions {
    match inter.payload {
      Some(ps) =>
        for item in ps.items {
          if item.sensitivity.is_secret() {
            out.set(item.name, true)
          }
        }
      None => ()
    }
  }
  out
}

///|
/// Collects `@sensitivity(Secret)` payload item names declared for `interaction_name`
/// together with all schema-level `@secret` column names.
fn collect_interaction_secret_keys(
  schema : @core.Schema,
  interaction_name : String,
) -> Map[String, Bool] {
  let out = collect_all_schema_secret_keys(schema)
  match schema.plan().find_interaction_plan(interaction_name) {
    Some(ip) =>
      for item in ip.redacted_payload_items {
        out.set(item, true)
      }
    None => ()
  }
  match schema.find_interaction(interaction_name) {
    Some(inter) =>
      match inter.payload {
        Some(ps) =>
          for item in ps.items {
            if item.sensitivity.is_secret() {
              out.set(item.name, true)
            }
          }
        None => ()
      }
    None => ()
  }
  out
}

///|
fn append_sql_value_secret_tokens(
  val : @driver.SqlValue,
  out : Array[String],
) -> Unit {
  match val {
    @driver.SqlValue::Text(s) => if s.length() > 0 { out.push(s) }
    @driver.SqlValue::Decimal(d) => {
      let s = d.to_string()
      if s.length() > 0 {
        out.push(s)
      }
    }
    _ => ()
  }
}

///|
fn collect_secret_values_from_context(
  ctx : InteractionContext,
  secret_keys : Map[String, Bool],
) -> Array[String] {
  let out : Array[String] = []
  if secret_keys.is_empty() {
    return out
  }
  ctx.payload.each(fn(k, v) {
    if secret_keys.contains(k) {
      append_sql_value_secret_tokens(v, out)
    }
  })
  ctx.metadata.each(fn(k, v) {
    if secret_keys.contains(k) {
      append_sql_value_secret_tokens(v, out)
    }
  })
  out
}

///|
fn collect_secret_values_from_fields(
  plan : @core.CompiledSchemaPlan,
  table_map : @storage.EntityToTableMap,
  record_name : String,
  fields : Map[String, @driver.SqlValue],
) -> Array[String] {
  let secret_cols = collect_secret_columns(plan, table_map, record_name)
  let out : Array[String] = []
  if secret_cols.is_empty() {
    return out
  }
  fields.each(fn(k, v) {
    if secret_cols.contains(k) {
      append_sql_value_secret_tokens(v, out)
    }
  })
  out
}

///|
fn append_record_secret_values(
  plan : @core.CompiledSchemaPlan,
  table_map : @storage.EntityToTableMap,
  record_name : String,
  rec : @storage.Record,
  out : Array[String],
) -> Unit {
  let root_secrets = collect_secret_columns(plan, table_map, record_name)
  if !root_secrets.is_empty() {
    rec.fields.each(fn(k, v) {
      if root_secrets.contains(k) {
        append_sql_value_secret_tokens(v, out)
      }
    })
  }
  rec.relations.each(fn(rel_prop, hrel) {
    let (target_entity, rel_name) = match
      table_map.get_relation_endpoint(record_name, rel_prop) {
      Some(ep) => (ep.target_entity, ep.relation_name)
      None => (rel_prop, rel_prop)
    }
    let rel_secrets = collect_secret_columns(
      plan,
      table_map,
      target_entity,
      relation_name=Some(rel_name),
    )
    let visit_rr = fn(rr : @storage.RelatedRecord) -> Unit {
      if !rel_secrets.is_empty() {
        rr.fields.each(fn(k, v) {
          if rel_secrets.contains(k) {
            append_sql_value_secret_tokens(v, out)
          }
        })
      }
      if rr.nested_nodes.length() > 0 {
        let queue : Array[(Int32, String, String)] = []
        let enqueue = fn(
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
        enqueue(target_entity, rr.nested_links)
        let visited : Map[Int32, Bool] = Map([])
        let mut head = 0
        while head < queue.length() {
          let (idx, node_entity, node_rel) = queue[head]
          head = head + 1
          if idx < 0 || idx >= rr.nested_nodes.length() || visited.contains(idx) {
            continue
          }
          visited.set(idx, true)
          let node = rr.nested_nodes[idx]
          let node_secrets = collect_secret_columns(
            plan,
            table_map,
            node_entity,
            relation_name=Some(node_rel),
          )
          if !node_secrets.is_empty() {
            node.fields.each(fn(k, v) {
              if node_secrets.contains(k) {
                append_sql_value_secret_tokens(v, out)
              }
            })
          }
          enqueue(node_entity, node.links)
        }
      }
    }
    match hrel {
      @storage.HydratedRelation::One(None) => ()
      @storage.HydratedRelation::One(Some(rr)) => visit_rr(rr)
      @storage.HydratedRelation::Many(list) =>
        for rr in list {
          visit_rr(rr)
        }
    }
  })
}

///|
fn collect_secret_values_from_events(
  plan : @core.CompiledSchemaPlan,
  table_map : @storage.EntityToTableMap,
  events : Array[@storage.RecordMutationEvent],
  out : Array[String],
) -> Unit {
  for ev in events {
    match ev.record {
      Some(rec) =>
        append_record_secret_values(plan, table_map, ev.record_name, rec, out)
      None => ()
    }
    match ev.old_record {
      Some(rec) =>
        append_record_secret_values(plan, table_map, ev.record_name, rec, out)
      None => ()
    }
  }
}

///|
fn collect_secret_values_from_snapshot(
  plan : @core.CompiledSchemaPlan,
  table_map : @storage.EntityToTableMap,
  snapshot : AdmissionSnapshotView,
  out : Array[String],
) -> Unit {
  snapshot.by_record.each(fn(record_name, by_id) {
    by_id.each(fn(_, rec) {
      append_record_secret_values(plan, table_map, record_name, rec, out)
    })
  })
}

///|
fn redact_single_record_secrets(
  plan : @core.CompiledSchemaPlan,
  table_map : @storage.EntityToTableMap,
  record_name : String,
  rec : @storage.Record,
) -> @storage.Record {
  let arr = redact_secret_columns_from_records(plan, table_map, record_name, [
    rec,
  ])
  if arr.length() > 0 {
    arr[0]
  } else {
    rec
  }
}

///|
/// Strips all Pass 4 `@sensitivity(Secret)` columns from every `RecordMutationEvent`'s
/// `record` and `old_record` (including nested hydrated relations) prior to external exposure
/// (`DispatchResult.mutations`, `PostCommit`, `RecordMutationSideEffect`, `after_commit`).
pub fn Controller::redact_mutation_events(
  self : Controller,
  events : Array[@storage.RecordMutationEvent],
) -> Array[@storage.RecordMutationEvent] {
  let plan = self.schema.plan()
  let table_map = self.storage.table_map(@kernel.Cap::mint())
  let out : Array[@storage.RecordMutationEvent] = []
  for ev in events {
    let clean_rec = match ev.record {
      Some(r) =>
        Some(redact_single_record_secrets(plan, table_map, ev.record_name, r))
      None => None
    }
    let clean_old = match ev.old_record {
      Some(r) =>
        Some(redact_single_record_secrets(plan, table_map, ev.record_name, r))
      None => None
    }
    out.push(
      @storage.RecordMutationEvent::new(
        kind=ev.kind,
        record_name=ev.record_name,
        record_id=ev.record_id,
        record=clean_rec,
        old_record=clean_old,
        changed_keys=ev.changed_keys.copy(),
      ),
    )
  }
  out
}

///|
/// Strips all `@sensitivity(Secret)` payload and metadata entries from an `InteractionContext`
/// prior to exposing it to external post-commit handlers.
fn redact_interaction_context_secrets(
  ctx : InteractionContext,
  secret_keys : Map[String, Bool],
) -> InteractionContext {
  if secret_keys.is_empty() {
    return ctx
  }
  let clean_payload : Map[String, @driver.SqlValue] = Map([])
  ctx.payload.each(fn(k, v) {
    if !secret_keys.contains(k) {
      clean_payload.set(k, v)
    }
  })
  let clean_meta : Map[String, @driver.SqlValue] = Map([])
  ctx.metadata.each(fn(k, v) {
    if !secret_keys.contains(k) {
      clean_meta.set(k, v)
    }
  })
  { user_id: ctx.user_id, payload: clean_payload, metadata: clean_meta, }
}

///|
/// Recursively strips keys declared `@sensitivity(Secret)` from JSON objects and scrubs
/// any plaintext secret values from JSON strings at arbitrary depth.
fn redact_json_secrets(
  val : Json,
  secret_keys : Map[String, Bool],
  secret_values : Array[String],
) -> Json {
  match val {
    Object(map) => {
      let clean : Map[String, Json] = Map([])
      map.each(fn(k, v) {
        if !secret_keys.contains(k) {
          clean.set(k, redact_json_secrets(v, secret_keys, secret_values))
        }
      })
      Json::object(clean)
    }
    Array(items) =>
      Json::array(
        items.map(fn(item) {
          redact_json_secrets(item, secret_keys, secret_values)
        }),
      )
    String(s) => Json::string(@storage.sanitize_secret_text(s, secret_values))
    other => other
  }
}

///|
fn redact_json_map_secrets(
  map : Map[String, Json],
  secret_keys : Map[String, Bool],
  secret_values : Array[String],
) -> Map[String, Json] {
  let clean : Map[String, Json] = Map([])
  map.each(fn(k, v) {
    if !secret_keys.contains(k) {
      clean.set(k, redact_json_secrets(v, secret_keys, secret_values))
    }
  })
  clean
}

///|
fn redact_json_string_secrets(
  raw : String,
  secret_keys : Map[String, Bool],
  secret_values : Array[String],
) -> String {
  let parsed = @text.parse_json(raw) catch {
    TooDeep if !secret_keys.is_empty() =>
      return @text.json_text(Json::string(@text.UNSEARCHED_JSON))
    _ => return @storage.sanitize_secret_text(raw, secret_values)
  }
  @text.json_text(redact_json_secrets(parsed, secret_keys, secret_values))
}

///|
fn sanitize_opt_json_map_secrets(
  params : Map[String, Json]?,
  secret_keys : Map[String, Bool],
  secret_values : Array[String],
) -> Map[String, Json]? {
  match params {
    None => None
    Some(map) => {
      let whole : Map[String, Json] = Map([])
      for key, value in map {
        whole.set(key, @text.json_within_depth(value))
      }
      Some(
        @text.fields_to_tell(
          redact_json_map_secrets(whole, secret_keys, secret_values),
        ),
      )
    }
  }
}

///|
/// Scrubs plaintext `@sensitivity(Secret)` / `@sensitivity(SecretPii)` values from every
/// human-readable text field and structured `params` payload of a `RuntimeError`, while
/// stripping any keys listed in `secret_keys` from `params` maps at arbitrary depth. The
/// text it leaves has no half of a surrogate pair (`@text.without_half_pairs`).
fn sanitize_runtime_error_with_keys(
  err : RuntimeError,
  secret_keys : Map[String, Bool],
  secret_values : Array[String],
) -> RuntimeError {
  let s = fn(text : String) {
    @text.without_half_pairs(@storage.sanitize_secret_text(text, secret_values))
  }
  let whole = @text.without_half_pairs
  match err {
    RuntimeError::UnknownInteraction(x) =>
      RuntimeError::UnknownInteraction(s(x))
    RuntimeError::InvalidPayload(interaction~, detail~) =>
      RuntimeError::InvalidPayload(
        interaction=whole(interaction),
        detail=s(detail),
      )
    RuntimeError::AdmissionDenied(
      interaction~,
      condition~,
      reason~,
      code~,
      status_hint~,
      params~,
    ) =>
      RuntimeError::AdmissionDenied(
        interaction=whole(interaction),
        condition=whole(condition),
        reason=s(reason),
        code=match code {
          Some(c) => Some(s(c))
          None => None
        },
        status_hint~,
        params=sanitize_opt_json_map_secrets(params, secret_keys, secret_values),
      )
    RuntimeError::ActionRejected(
      interaction~,
      code~,
      message~,
      status_hint~,
      retryable~,
      params~,
    ) =>
      RuntimeError::ActionRejected(
        interaction=whole(interaction),
        code=s(code),
        message=s(message),
        status_hint~,
        retryable~,
        params=sanitize_opt_json_map_secrets(params, secret_keys, secret_values),
      )
    RuntimeError::ActionFailed(interaction~, message~) =>
      RuntimeError::ActionFailed(
        interaction=whole(interaction),
        message=s(message),
      )
    RuntimeError::DerivedFieldWriteForbidden(entity~, field~) =>
      RuntimeError::DerivedFieldWriteForbidden(
        entity=whole(entity),
        field=whole(field),
      )
    RuntimeError::CyclicComputationDependency(cycle) =>
      RuntimeError::CyclicComputationDependency(cycle.map(whole))
    RuntimeError::DuplicateComputation(cid) =>
      RuntimeError::DuplicateComputation(whole(cid))
    RuntimeError::Storage(se) =>
      RuntimeError::Storage(@storage.sanitize_storage_error(se, secret_values))
    RuntimeError::Driver(de) =>
      RuntimeError::Driver(@storage.sanitize_driver_error(de, secret_values))
    RuntimeError::ComputationFailed(computation~, message~) =>
      RuntimeError::ComputationFailed(
        computation=whole(computation),
        message=s(message),
      )
    RuntimeError::Unsupported(msg) => RuntimeError::Unsupported(s(msg))
    RuntimeError::KeeperMissing(computation~, work~) =>
      RuntimeError::KeeperMissing(computation~, work~)
    RuntimeError::SequenceExhausted(sequence~, scope~) =>
      RuntimeError::SequenceExhausted(sequence=whole(sequence), scope=s(scope))
    RuntimeError::ConcurrencyConflict(kind~, entity~, record_id~, detail~) =>
      RuntimeError::ConcurrencyConflict(
        kind~,
        entity=whole(entity),
        record_id=whole(record_id),
        detail=s(detail),
      )
    RuntimeError::RetryableWriteConflict(reason~) =>
      RuntimeError::RetryableWriteConflict(reason=s(reason))
    RuntimeError::RequireSerializableRetry(reason~) =>
      RuntimeError::RequireSerializableRetry(reason=s(reason))
    RuntimeError::TransactionRetryExhausted(
      operation~,
      attempts~,
      isolation~,
      last_error~,
    ) =>
      RuntimeError::TransactionRetryExhausted(
        operation=whole(operation),
        attempts~,
        isolation~,
        last_error=s(last_error),
      )
    RuntimeError::Idempotency(
      code~,
      scope_namespace~,
      idempotency_key~,
      interaction~,
      message~,
    ) =>
      RuntimeError::Idempotency(
        code~,
        scope_namespace=whole(scope_namespace),
        idempotency_key=s(idempotency_key),
        interaction=whole(interaction),
        message=s(message),
      )
    RuntimeError::NestedDispatch(
      outer_interaction~,
      nested_interaction~,
      message~,
    ) =>
      RuntimeError::NestedDispatch(
        outer_interaction=whole(outer_interaction),
        nested_interaction=whole(nested_interaction),
        message=s(message),
      )
    RuntimeError::BusinessTransactionBoundary(
      code~,
      business_transaction_name~,
      message~,
    ) =>
      RuntimeError::BusinessTransactionBoundary(
        code~,
        business_transaction_name=business_transaction_name.map(whole),
        message=s(message),
      )
    RuntimeError::InsufficientIsolation(
      interaction~,
      required~,
      actual~,
      business_transaction_name~,
    ) =>
      RuntimeError::InsufficientIsolation(
        interaction=whole(interaction),
        required~,
        actual~,
        business_transaction_name=whole(business_transaction_name),
      )
    RuntimeError::PostCommitRerun(
      code~,
      record_name~,
      record_id~,
      business_transaction_name~,
      message~,
    ) =>
      RuntimeError::PostCommitRerun(
        code~,
        record_name=record_name.map(whole),
        record_id=record_id.map(whole),
        business_transaction_name=business_transaction_name.map(whole),
        message=s(message),
      )
  }
}

///|
/// Scrubs plaintext `@sensitivity(Secret)` values from every human-readable text field
/// and structured `params` payload of a `RuntimeError` (including nested `StorageError`
/// and `DriverError` payloads).
pub fn sanitize_runtime_error(
  err : RuntimeError,
  secret_values : Array[String],
) -> RuntimeError {
  sanitize_runtime_error_with_keys(err, Map([]), secret_values)
}

///|
fn is_ascii_alnum_cu(cu : UInt16) -> Bool {
  (cu >= 48 && cu <= 57) || // '0'..'9'
  (cu >= 65 && cu <= 90) || // 'A'..'Z'
  (cu >= 97 && cu <= 122) // 'a'..'z'
}

///|
/// Boundary-aware token check preventing short IDs (e.g. `"u1"`) from falsely matching
/// longer alphanumeric IDs (e.g. `"u10"`) while still matching JSON strings (`"u1"`),
/// delimited keys (`"req:u1:1"`, `"req_u1_1"`), and exact strings (`"u1"`).
fn text_mentions_subject_id(text : String, needle : String) -> Bool {
  let tlen = text.length()
  let nlen = needle.length()
  if nlen == 0 || tlen < nlen {
    return false
  }
  let mut i = 0
  while i + nlen <= tlen {
    let mut matched = true
    for j = 0; j < nlen; j = j + 1 {
      if text.code_unit_at(i + j) != needle.code_unit_at(j) {
        matched = false
        break
      }
    }
    if matched {
      let left_ok = i == 0 || !is_ascii_alnum_cu(text.code_unit_at(i - 1))
      let right_ok = i + nlen == tlen ||
        !is_ascii_alnum_cu(text.code_unit_at(i + nlen))
      if left_ok && right_ok {
        return true
      }
    }
    i = i + 1
  }
  false
}

///|
priv struct PiiPathBucket {
  subject_key_path : String
  columns : Array[String]
}

///|
/// One entity row of the subject, resolved before any write. Its two
/// classification inputs decide every effect of erasing it:
/// - `matched_columns`: the `@pii` columns declared on the entity whose
///   `subject_key_path` resolves to the subject on this row (empty when the row
///   belongs to the subject only by the interaction event rules);
/// - `is_interaction_event`: the row is an interaction event row of the subject
///   (matched on `user_id`, `payload_json` or `result_ids_json` in the default
///   `_InteractionEvent_` entity or in a dedicated event entity).
priv struct MatchedPiiEntityRow {
  rid : String
  record : @storage.Record
  matched_columns : Array[String]
  is_interaction_event : Bool
}

///|
priv struct MatchedPiiRelationLink {
  lid : String
  sid : String
  tid : String
  record : @storage.Record
  matched_columns : Array[String]
}

///|
fn collect_external_blob_column_set(
  plan : @core.CompiledSchemaPlan,
  record_name : String,
  base_name : String,
) -> Map[String, Bool] {
  let out : Map[String, Bool] = Map([])
  let add_for = fn(name : String) -> Unit {
    match plan.find_record_plan(name) {
      Some(rp) =>
        for eb in rp.external_blob_columns {
          out.set(eb.column, true)
        }
      None => ()
    }
  }
  add_for(record_name)
  if base_name != record_name {
    add_for(base_name)
  }
  out
}

///|
fn extract_external_blob_descriptor(
  val : @driver.SqlValue,
) -> @storage.ExternalBlobDescriptor? {
  match val {
    @driver.SqlValue::Text(s) => @storage.ExternalBlobDescriptor::parse(s)
    @driver.SqlValue::Bytes(b) =>
      match @storage.utf8_decode_bytes(b) {
        Some(s) => @storage.ExternalBlobDescriptor::parse(s)
        None => None
      }
    _ => None
  }
}

///|
fn split_path_segments(path : String) -> Array[String] {
  let out : Array[String] = []
  for seg in path.split(".") {
    let s = seg.to_owned()
    if s.length() > 0 {
      out.push(s)
    }
  }
  out
}

///|
/// The rows whose column `name` holds the subject. An `Int` column holds only a subject whose id
/// is written as an integer of it is: any other id is of no row, and never of the row of another.
fn subject_column_match(
  name : String,
  col : @storage.ColumnMapping,
  subject_id : String,
) -> @storage.MatchExp {
  match col.logical_kind {
    @storage.ColumnLogicalKind::Int =>
      match @exact_int.from_text(subject_id) {
        Some(n) if n.to_string() == subject_id =>
          @storage.MatchExp::Eq(name, @driver.SqlValue::Int(n))
        _ => @storage.MatchExp::In(name, [])
      }
    _ => @storage.MatchExp::Eq(name, @driver.SqlValue::Text(subject_id))
  }
}

///|
/// Builds a `MatchExp` matching records of `entity_name` belonging to `subject_id`
/// along `key_paths` (supporting direct columns `"id"`/`"user_id"`, single-hop relation
/// properties `"owner"`, and multi-hop dotted relation paths `"owner.id"`/`"profile.owner.id"`).
fn build_subject_match_exp_for_entity(
  storage : @storage.ERStorage,
  entity_name : String,
  key_paths : Array[String],
  subject_id : String,
) -> @storage.MatchExp raise RuntimeError {
  let base_name = storage
    .table_map(@kernel.Cap::mint())
    .resolve_base_entity_name(entity_name)
  let mapping = match
    storage.table_map(@kernel.Cap::mint()).get_entity(base_name) {
    Some(m) => m
    None =>
      raise RuntimeError::Storage(
        @storage.StorageError::UnknownEntity(entity_name),
      )
  }
  let branches : Array[@storage.MatchExp] = []
  for raw_path in key_paths {
    let path = raw_path.trim().to_owned()
    let segs = split_path_segments(path)
    if segs.length() == 0 {
      continue
    }
    if segs.length() == 1 {
      let seg = segs[0]
      match mapping.column_by_property.get(seg) {
        Some(col) => branches.push(subject_column_match(seg, col, subject_id))
        None =>
          if mapping.relation_endpoints.contains(seg) {
            branches.push(
              @storage.MatchExp::RelationMatch(
                seg,
                @storage.MatchExp::Eq("id", @driver.SqlValue::Text(subject_id)),
              ),
            )
          } else {
            raise RuntimeError::Storage(
              @storage.StorageError::UnknownProperty(
                entity=entity_name,
                property=seg,
              ),
            )
          }
      }
    } else {
      // Traverse relation segments to check if the final segment is a relation endpoint
      // without an explicit trailing `.id` (e.g. `"profile.owner"` -> `"profile.owner.id"`).
      let mut cur_ent = base_name
      let mut leaf_is_rel = false
      for i = 0; i < segs.length(); i = i + 1 {
        let seg = segs[i]
        match
          storage
          .table_map(@kernel.Cap::mint())
          .get_relation_endpoint(cur_ent, seg) {
          Some(ep) =>
            if i == segs.length() - 1 {
              let cur_m_opt = storage
                .table_map(@kernel.Cap::mint())
                .get_entity(
                  storage
                  .table_map(@kernel.Cap::mint())
                  .resolve_base_entity_name(cur_ent),
                )
              match cur_m_opt {
                Some(cm) if !cm.column_by_property.contains(seg) =>
                  leaf_is_rel = true
                _ => ()
              }
            } else {
              cur_ent = ep.target_entity
            }
          None => break
        }
      }
      let effective_path = if leaf_is_rel { path + ".id" } else { path }
      branches.push(
        @storage.MatchExp::Eq(
          effective_path,
          @driver.SqlValue::Text(subject_id),
        ),
      )
    }
  }
  if branches.length() == 0 {
    raise RuntimeError::InvalidPayload(
      interaction="erase_subject",
      detail="entity '" + entity_name + "' has no valid PII subject_key_path",
    )
  }
  let mut acc = branches[0]
  for i = 1; i < branches.length(); i = i + 1 {
    acc = @storage.MatchExp::Or(acc, branches[i])
  }
  acc
}

///|
/// Topologically orders target fact entities for `Erase` mode so child entities holding
/// foreign keys or relation paths pointing to parent entities are deleted BEFORE parents,
/// preventing FK constraint conflicts and broken reference chains.
fn topological_sort_entities_for_erase(
  storage : @storage.ERStorage,
  target_names : Array[String],
  entity_key_paths : Map[String, Array[String]],
) -> Array[String] {
  let sorted_names = target_names.copy()
  sorted_names.sort_by(fn(a, b) { a.lexical_compare(b) })
  let target_set : Map[String, Bool] = Map([])
  let table_to_entities : Map[String, Array[String]] = Map([])
  for ename in sorted_names {
    target_set.set(ename, true)
    let base = storage
      .table_map(@kernel.Cap::mint())
      .resolve_base_entity_name(ename)
    match storage.table_map(@kernel.Cap::mint()).get_entity(base) {
      Some(m) =>
        match table_to_entities.get(m.table_name) {
          Some(arr) => arr.push(ename)
          None => table_to_entities.set(m.table_name, [ename])
        }
      None => ()
    }
  }

  // Edge `u -> v` means `u` MUST be deleted BEFORE `v` (i.e. `u` is child referencing `v`).
  let adj : Map[String, Array[String]] = Map([])
  let in_degree : Map[String, Int32] = Map([])
  let edge_seen : Map[String, Bool] = Map([])
  for ename in sorted_names {
    adj.set(ename, [])
    in_degree.set(ename, 0)
  }
  let add_edge = fn(child : String, parent : String) -> Unit {
    if child == parent ||
      !target_set.contains(child) ||
      !target_set.contains(parent) {
      return
    }
    let ek = child + "\u0000" + parent
    if edge_seen.contains(ek) {
      return
    }
    edge_seen.set(ek, true)
    match adj.get(child) {
      Some(list) => list.push(parent)
      None => ()
    }
    let cur = in_degree.get(parent).unwrap_or(0)
    in_degree.set(parent, cur + 1)
  }

  // 1. Physical SQL foreign keys (`Child.fk REFERENCES Parent(id)` => delete Child before Parent)
  for child in sorted_names {
    let base = storage
      .table_map(@kernel.Cap::mint())
      .resolve_base_entity_name(child)
    match storage.table_map(@kernel.Cap::mint()).get_entity(base) {
      Some(m) =>
        for col in m.columns {
          match col.references_table {
            Some(ref_table) =>
              match table_to_entities.get(ref_table) {
                Some(parents) =>
                  for parent in parents {
                    add_edge(child, parent)
                  }
                None => ()
              }
            None => ()
          }
        }
      None => ()
    }
  }

  // 2. Dotted subject_key_path relation dependencies (`Child.parent.id` => delete Child before Parent)
  for child in sorted_names {
    match entity_key_paths.get(child) {
      Some(paths) =>
        for path in paths {
          let segs = split_path_segments(path)
          let mut cur = storage
            .table_map(@kernel.Cap::mint())
            .resolve_base_entity_name(child)
          for seg in segs {
            match
              storage
              .table_map(@kernel.Cap::mint())
              .get_relation_endpoint(cur, seg) {
              Some(ep) => {
                let target_ent = ep.target_entity
                if target_set.contains(target_ent) {
                  add_edge(child, target_ent)
                }
                cur = storage
                  .table_map(@kernel.Cap::mint())
                  .resolve_base_entity_name(target_ent)
              }
              None => break
            }
          }
        }
      None => ()
    }
  }

  // 3. Soft tie-breaker: entities with non-`"id"` subject key paths precede `"id"` root entities
  let is_direct_id_root = fn(ename : String) -> Bool {
    match entity_key_paths.get(ename) {
      Some(paths) => paths.length() == 1 && paths[0] == "id"
      None => false
    }
  }
  for child in sorted_names {
    if !is_direct_id_root(child) {
      for parent in sorted_names {
        if is_direct_id_root(parent) {
          // Only add soft tie-breaker if reverse edge does not already exist
          if !edge_seen.contains(parent + "\u0000" + child) {
            add_edge(child, parent)
          }
        }
      }
    }
  }

  // Kahn's topological sort with deterministic lexicographical ready queue
  let ready : Array[String] = []
  for ename in sorted_names {
    if in_degree.get(ename).unwrap_or(0) == 0 {
      ready.push(ename)
    }
  }
  let result : Array[String] = []
  let placed : Map[String, Bool] = Map([])
  while ready.length() > 0 {
    ready.sort_by(fn(a, b) { a.lexical_compare(b) })
    let cur = ready[0]
    let next_ready : Array[String] = []
    for i = 1; i < ready.length(); i = i + 1 {
      next_ready.push(ready[i])
    }
    ready.clear()
    for x in next_ready {
      ready.push(x)
    }
    if placed.contains(cur) {
      continue
    }
    placed.set(cur, true)
    result.push(cur)
    match adj.get(cur) {
      Some(neighbors) =>
        for nb in neighbors {
          let d = in_degree.get(nb).unwrap_or(0) - 1
          in_degree.set(nb, d)
          if d == 0 && !placed.contains(nb) {
            ready.push(nb)
          }
        }
      None => ()
    }
  }
  // Fallback for cyclic FK graphs: append any remaining nodes in deterministic order
  for ename in sorted_names {
    if !placed.contains(ename) {
      result.push(ename)
    }
  }
  result
}

///|
/// Produces the deterministic pseudonym value for `col` under `PiiErasureMode::Pseudonymize(token)`:
/// - `Text` / `Custom`: `SqlValue::Text(token)`
/// - `Json`: valid JSON string encoding `Json::string(token).stringify()` (PostgreSQL `JSONB`-safe)
/// - Nullable non-text (`Int`, `Float`, `Decimal`, `Bool`, `Bytes`): `SqlValue::Null`
/// - Non-nullable non-text: deterministic zero/empty value of the column's scalar type
fn pseudonym_value_for_column(
  col : @storage.ColumnMapping,
  token : String,
) -> @driver.SqlValue {
  match col.logical_kind {
    @storage.ColumnLogicalKind::Text | @storage.ColumnLogicalKind::Custom(_) =>
      @driver.SqlValue::Text(token)
    @storage.ColumnLogicalKind::Json =>
      @driver.SqlValue::Text(@text.json_text(Json::string(token)))
    @storage.ColumnLogicalKind::Int =>
      if col.nullable {
        @driver.SqlValue::Null
      } else {
        @driver.SqlValue::Int(0L)
      }
    @storage.ColumnLogicalKind::Float =>
      if col.nullable {
        @driver.SqlValue::Null
      } else {
        @driver.SqlValue::Float(0.0)
      }
    @storage.ColumnLogicalKind::Decimal(scale~, ..) =>
      if col.nullable {
        @driver.SqlValue::Null
      } else {
        let zero = @core.DecimalValue::from_int64(0L, scale~) catch {
          _ => return @driver.SqlValue::Null
        }
        @driver.SqlValue::Decimal(zero)
      }
    @storage.ColumnLogicalKind::Bool =>
      if col.nullable {
        @driver.SqlValue::Null
      } else {
        @driver.SqlValue::Bool(false)
      }
    @storage.ColumnLogicalKind::Bytes =>
      if col.nullable {
        @driver.SqlValue::Null
      } else {
        @driver.SqlValue::Bytes(b"")
      }
  }
}

///|
/// Resolves all matching `(link_id, source_id, target_id, record)` tuples for a fact relation
/// with `@pii` bindings for `subject_id` while foreign keys are still intact.
async fn find_matching_pii_relation_links_in_tx(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  relation_name : String,
  key_paths : Array[String],
  subject_id : String,
) -> Array[(String, String, String, @storage.Record)] raise RuntimeError {
  let base_rel_name = storage
    .table_map(@kernel.Cap::mint())
    .resolve_base_relation_name(relation_name)
  let rel = match
    storage.table_map(@kernel.Cap::mint()).get_relation(base_rel_name) {
    Some(r) => r
    None => return []
  }
  let out : Array[(String, String, String, @storage.Record)] = []
  let seen : Map[String, Bool] = Map([])
  let add_link = fn(rec : @storage.Record) -> Unit {
    let lid = rec.id().unwrap_or("")
    let read_id_field = fn(primary : String, fallback : String) -> String {
      match rec.get(primary) {
        Some(@driver.SqlValue::Text(s)) => s
        Some(@driver.SqlValue::Int(i)) => i.to_string()
        _ =>
          match rec.get(fallback) {
            Some(@driver.SqlValue::Text(s)) => s
            Some(@driver.SqlValue::Int(i)) => i.to_string()
            _ => ""
          }
      }
    }
    let sid = read_id_field("source_id", "source")
    let tid = read_id_field("target_id", "target")
    let k = lid + "\u0000" + sid + "\u0000" + tid
    if !seen.contains(k) {
      seen.set(k, true)
      out.push((lid, sid, tid, rec))
    }
  }
  for raw_path in key_paths {
    let path = raw_path.trim().to_owned()
    let segs = split_path_segments(path)
    if segs.length() == 0 {
      continue
    }
    if path == "source" || path == "source_id" || path == "source.id" {
      let links = storage.find_relations_in_tx(
        tx,
        relation_name,
        source_id=Some(subject_id),
      ) catch {
        err => raise RuntimeError::Storage(err)
      }
      for l in links {
        add_link(l)
      }
    } else if path == "target" || path == "target_id" || path == "target.id" {
      let links = storage.find_relations_in_tx(
        tx,
        relation_name,
        target_id=Some(subject_id),
      ) catch {
        err => raise RuntimeError::Storage(err)
      }
      for l in links {
        add_link(l)
      }
    } else if segs[0] == "source" && segs.length() > 1 {
      let sub_path = segs[1:].iter().collect().join(".")
      let mexp = build_subject_match_exp_for_entity(
        storage,
        rel.source_entity,
        [sub_path],
        subject_id,
      )
      let src_rows = storage.find_in_tx(
        tx,
        rel.source_entity,
        match_exp=mexp,
        query=@storage.AttributeQuery::Fields(["id"]),
      ) catch {
        err => raise RuntimeError::Storage(err)
      }
      for sr in src_rows {
        match sr.id() {
          Some(sid) => {
            let links = storage.find_relations_in_tx(
              tx,
              relation_name,
              source_id=Some(sid),
            ) catch {
              err => raise RuntimeError::Storage(err)
            }
            for l in links {
              add_link(l)
            }
          }
          None => ()
        }
      }
    } else if segs[0] == "target" && segs.length() > 1 {
      let sub_path = segs[1:].iter().collect().join(".")
      let mexp = build_subject_match_exp_for_entity(
        storage,
        rel.target_entity,
        [sub_path],
        subject_id,
      )
      let tgt_rows = storage.find_in_tx(
        tx,
        rel.target_entity,
        match_exp=mexp,
        query=@storage.AttributeQuery::Fields(["id"]),
      ) catch {
        err => raise RuntimeError::Storage(err)
      }
      for tr in tgt_rows {
        match tr.id() {
          Some(tid) => {
            let links = storage.find_relations_in_tx(
              tx,
              relation_name,
              target_id=Some(tid),
            ) catch {
              err => raise RuntimeError::Storage(err)
            }
            for l in links {
              add_link(l)
            }
          }
          None => ()
        }
      }
    } else {
      // Direct relation property match
      let links = storage.find_relations_in_tx(tx, relation_name) catch {
        err => raise RuntimeError::Storage(err)
      }
      for l in links {
        match l.get(path) {
          Some(@driver.SqlValue::Text(s)) if s == subject_id => add_link(l)
          Some(@driver.SqlValue::Int(i)) if i.to_string() == subject_id =>
            add_link(l)
          _ => ()
        }
      }
    }
  }
  out
}

///|
/// Atomically erases or pseudonymizes all `@sensitivity(Pii)` data belonging to
/// `(subject_kind, subject_id)` inside a single retryable database transaction:
/// 1. Collects all target fact entities and relations from `schema.plan().pii_bindings_for_subject(subject_kind)`
///    (skipping derived records and filtered/abstract views) and pre-resolves matching record IDs
///    along direct or multi-hop FK/relation `subject_key_path`s;
/// 2. Applies `PiiErasureMode::Erase` (via `ERStorage::delete_in_tx` / `delete_relation_in_tx` in
///    FK-safe children-before-parents topological order) or `PiiErasureMode::Pseudonymize(token)`
///    (via `ERStorage::update_in_tx` / `update_relation_by_id_in_tx` overwriting all `@pii` columns
///    deterministically);
/// 3. Propagates all fact mutations through `Scheduler::propagate_with_async_hooks` in the same
///    transaction so downstream derived tables and columns (`Count`, `Summation`, `FilteredEntity`,
///    etc.) converge atomically;
/// 4. Erases all matching `_InteractionEvent_` rows (`user_id == subject_id`, `payload_json`, or
///    `result_ids_json` mentioning `subject_id`) and `_DispatchIdempotency_` cache rows referencing
///    `subject_id` or erased interaction event IDs;
/// 5. Invokes all registered `PiiErasureHook::on_erase_subject` callbacks in the same transaction;
///    any hook failure rolls back the entire transaction atomically.

///|
fn auto_erase_mode_to_pii_erasure_mode(
  mode : @core.AutoEraseMode,
) -> PiiErasureMode {
  match mode {
    @core.AutoEraseMode::Erase => PiiErasureMode::Erase
    @core.AutoEraseMode::Pseudonymize(token) =>
      PiiErasureMode::Pseudonymize(token)
  }
}

///|
/// Reclaims deduplicated external blob descriptors from the bound `ExternalBlobStore`.
/// MUST ONLY be called strictly AFTER the owning database transaction has committed.
async fn Controller::reclaim_committed_external_blobs(
  self : Controller,
  blobs : Array[@storage.ExternalBlobDescriptor],
) -> Unit raise RuntimeError {
  if blobs.length() == 0 {
    return
  }
  match self.storage.blob_store(@kernel.Cap::mint()) {
    Some(store) => {
      let seen_uris : Map[String, Bool] = Map([])
      for desc in blobs {
        if !seen_uris.contains(desc.uri) {
          seen_uris.set(desc.uri, true)
          let _ = store.delete(desc.uri) catch {
            err => raise RuntimeError::Storage(err)
          }
        }
      }
    }
    None => ()
  }
}

///|
/// Shared transactional PII erasure kernel executed inside an active SQL transaction `tx`.
/// - Standalone `Controller::erase_subject` passes `skip_event=None`,
///   `skip_idempotency_key=None`, `run_before_commit=true`.
/// - Embedded same-transaction tail erasure inside `execute_dispatch_attempt_in_tx` passes
///   `skip_event=Some((event_entity_name, ev_id))` and `skip_idempotency_key=Some((ns, key_hash))`
///   to preserve the in-flight interaction's own event row (in `_InteractionEvent_` or its
///   dedicated event entity) and `_DispatchIdempotency_` row,
///   and `run_before_commit=false` so all erasure mutations merge into the dispatch's single
///   `before_commit` hook invocation.
/// `fact_events` is an empty array the caller gives: whether the erasure ends well or not, it
/// then holds the mutations the erasure made.
async fn Controller::erase_subject_in_tx(
  self : Controller,
  tx : &@driver.TransactionConn,
  sched : Scheduler,
  now_ms : Int64,
  subject_kind : String,
  subject_id : String,
  mode : PiiErasureMode,
  fact_events : Array[@storage.RecordMutationEvent],
  skip_event~ : (String, String)? = None,
  skip_idempotency_key~ : (String, String)? = None,
  run_before_commit~ : Bool = true,
  force_full_old_record~ : Bool = false,
  left_running~ : Ref[Bool] = Ref(false),
) -> (SubjectErasureReport, Array[@storage.ExternalBlobDescriptor]) raise RuntimeError {
  if subject_kind.trim().length() == 0 {
    raise RuntimeError::InvalidPayload(
      interaction="erase_subject",
      detail="subject_kind must not be empty",
    )
  }
  if subject_id.trim().length() == 0 {
    raise RuntimeError::InvalidPayload(
      interaction="erase_subject",
      detail="subject_id must not be empty",
    )
  }

  let plan = self.schema.plan()
  let raw_bindings = plan.pii_bindings_for_subject(subject_kind)
  // Bucket PII columns strictly by `(record_name, subject_key_path)` so multi-subject
  // rows never overwrite counterparty columns belonging to a different `subject_key_path`.
  let entity_path_buckets : Map[String, PiiPathBucket] = Map([])
  let entity_bucket_keys : Map[String, Array[String]] = Map([])
  let entity_all_key_paths : Map[String, Array[String]] = Map([])
  let entity_all_columns : Map[String, Array[String]] = Map([])
  let entity_names : Array[String] = []
  let relation_path_buckets : Map[String, PiiPathBucket] = Map([])
  let relation_bucket_keys : Map[String, Array[String]] = Map([])
  let relation_all_columns : Map[String, Array[String]] = Map([])
  let relation_names : Array[String] = []

  for entry in raw_bindings {
    let (rec_name, binding) = entry
    let norm_path = binding.subject_key_path.trim().to_owned()
    let bkey = rec_name + "\u0000" + norm_path
    let is_rel = match plan.find_record_plan(rec_name) {
      Some(rp) => rp.is_relation
      None => self.schema.find_relation(rec_name) is Some(_)
    }
    if is_rel {
      match self.schema.find_relation(rec_name) {
        Some(rel) =>
          // State-derived views are recomputed from their sources, so only
          // the sources are erased. Event-folded relations cannot be rebuilt
          // once their source events are erased: they are erased like facts.
          if rel.filtered is Some(_) ||
            rel.merged is Some(_) ||
            (
              self.schema.is_derived_relation(rec_name) &&
              !self.schema.is_event_folded_relation(rec_name)
            ) {
            continue
          }
        None => continue
      }
      match relation_path_buckets.get(bkey) {
        Some(b) =>
          if !b.columns.contains(binding.column) {
            b.columns.push(binding.column)
          }
        None => {
          relation_path_buckets.set(bkey, {
            subject_key_path: norm_path,
            columns: [binding.column],
          })
          match relation_bucket_keys.get(rec_name) {
            Some(keys) => keys.push(bkey)
            None => {
              relation_bucket_keys.set(rec_name, [bkey])
              relation_names.push(rec_name)
            }
          }
        }
      }
      match relation_all_columns.get(rec_name) {
        Some(cols) =>
          if !cols.contains(binding.column) {
            cols.push(binding.column)
          }
        None => relation_all_columns.set(rec_name, [binding.column])
      }
    } else {
      match self.schema.find_entity(rec_name) {
        Some(ent) =>
          // State-derived views are recomputed from their sources, so only
          // the sources are erased. Event-folded entities cannot be rebuilt
          // once their source events are erased: they are erased like facts.
          if ent.filtered is Some(_) ||
            ent.merged is Some(_) ||
            (
              self.schema.is_derived_entity(rec_name) &&
              !self.schema.is_event_folded_entity(rec_name)
            ) {
            continue
          }
        None => continue
      }
      match entity_path_buckets.get(bkey) {
        Some(b) =>
          if !b.columns.contains(binding.column) {
            b.columns.push(binding.column)
          }
        None => {
          entity_path_buckets.set(bkey, {
            subject_key_path: norm_path,
            columns: [binding.column],
          })
          match entity_bucket_keys.get(rec_name) {
            Some(keys) => keys.push(bkey)
            None => {
              entity_bucket_keys.set(rec_name, [bkey])
              entity_names.push(rec_name)
            }
          }
          match entity_all_key_paths.get(rec_name) {
            Some(paths) =>
              if !paths.contains(norm_path) {
                paths.push(norm_path)
              }
            None => entity_all_key_paths.set(rec_name, [norm_path])
          }
        }
      }
      match entity_all_columns.get(rec_name) {
        Some(cols) =>
          if !cols.contains(binding.column) {
            cols.push(binding.column)
          }
        None => entity_all_columns.set(rec_name, [binding.column])
      }
    }
  }

  relation_names.sort_by(fn(a, b) { a.lexical_compare(b) })
  for rname in relation_names {
    match relation_bucket_keys.get(rname) {
      Some(keys) => {
        keys.sort_by(fn(a, b) { a.lexical_compare(b) })
        for k in keys {
          match relation_path_buckets.get(k) {
            Some(b) => b.columns.sort_by(fn(a, b) { a.lexical_compare(b) })
            None => ()
          }
        }
      }
      None => ()
    }
  }
  for ename in entity_names {
    match entity_bucket_keys.get(ename) {
      Some(keys) => {
        keys.sort_by(fn(a, b) { a.lexical_compare(b) })
        for k in keys {
          match entity_path_buckets.get(k) {
            Some(b) => b.columns.sort_by(fn(a, b) { a.lexical_compare(b) })
            None => ()
          }
        }
      }
      None => ()
    }
  }
  let ordered_entities = match mode {
    PiiErasureMode::Erase =>
      topological_sort_entities_for_erase(
        self.storage,
        entity_names,
        entity_all_key_paths,
      )
    PiiErasureMode::Pseudonymize(_) => {
      let sorted = entity_names.copy()
      sorted.sort_by(fn(a, b) { a.lexical_compare(b) })
      sorted
    }
  }

  // Precompute pure `DataBased` derived columns once: `Pseudonymize` skips ONLY pure
  // `DataBased` IVM columns while allowing atomic overwrite of `RecordStateMachine`,
  // `StateMachine`, `ExternalProcess`, and `ScheduledTrigger` governed persistent columns.
  let data_based_derived_set : Map[String, Bool] = Map([])
  for pair in self.schema.data_based_derived_fields() {
    let (rn, pn) = pair
    data_based_derived_set.set(rn + "\u0000" + pn, true)
  }
  let is_pure_data_based_derived = fn(
    rec_name : String,
    base_name : String,
    col_name : String,
  ) -> Bool {
    data_based_derived_set.contains(rec_name + "\u0000" + col_name) ||
    (
      base_name != rec_name &&
      data_based_derived_set.contains(base_name + "\u0000" + col_name)
    )
  }

  let dyn_full = self.compute_dynamic_full_old_record_entities(
    force_full_old_record~,
  )

  // Phase A.0: Classify the subject's interaction event rows from their values at
  // the start of the erasure: the default `_InteractionEvent_` entity and every
  // dedicated event entity named by an `Interaction.event_entity_name` carry the
  // same interaction event columns and are matched the same way. This phase only
  // labels rows; it performs no write and produces no effect:
  // - `interaction_event_rows`: the subject's interaction event rows per event
  //   entity. They are deleted in both modes and counted in
  //   `interaction_events_erased` (see Phase B);
  // - `in_flight_event_row`: the event row of the in-flight interaction named by
  //   `skip_event`, when it matches. It is kept untouched by every phase.
  let erased_event_ids : Array[String] = []
  let interaction_event_rows : Array[(String, Array[@storage.Record])] = []
  let interaction_event_row_keys : Map[String, Bool] = Map([])
  let mut in_flight_event_row : String? = None
  let event_entities : Array[String] = [@core.interaction_event_entity_name]
  for it in self.schema.interactions {
    if !event_entities.contains(it.event_entity_name) {
      event_entities.push(it.event_entity_name)
    }
  }
  for event_entity in event_entities {
    match
      self.storage.table_map(@kernel.Cap::mint()).entities.get(event_entity) {
      Some(ev_mapping) => {
        let has_user_id = ev_mapping.column_by_property.contains("user_id")
        let has_payload = ev_mapping.column_by_property.contains("payload_json")
        let has_result_ids = ev_mapping.column_by_property.contains(
          "result_ids_json",
        )
        let cand_branches : Array[@storage.MatchExp] = []
        if has_user_id {
          cand_branches.push(
            @storage.MatchExp::Eq("user_id", @driver.SqlValue::Text(subject_id)),
          )
        }
        if has_payload {
          cand_branches.push(
            @storage.MatchExp::Contains("payload_json", subject_id),
          )
        }
        if has_result_ids {
          cand_branches.push(
            @storage.MatchExp::Contains("result_ids_json", subject_id),
          )
        }
        if cand_branches.length() > 0 {
          let mut cand_match = cand_branches[0]
          for i = 1; i < cand_branches.length(); i = i + 1 {
            cand_match = @storage.MatchExp::Or(cand_match, cand_branches[i])
          }
          let ev_rows = self.storage.find_in_tx(
            tx,
            event_entity,
            match_exp=cand_match,
          ) catch {
            err => raise RuntimeError::Storage(err)
          }
          let matched_rows : Array[@storage.Record] = []
          for row in ev_rows {
            let mut is_match = false
            if has_user_id {
              match row.get("user_id") {
                Some(@driver.SqlValue::Text(uid)) if uid == subject_id =>
                  is_match = true
                _ => ()
              }
            }
            if !is_match && has_payload {
              match row.get("payload_json") {
                Some(@driver.SqlValue::Text(pj)) if text_mentions_subject_id(
                    pj, subject_id,
                  ) => is_match = true
                _ => ()
              }
            }
            if !is_match && has_result_ids {
              match row.get("result_ids_json") {
                Some(@driver.SqlValue::Text(rj)) if text_mentions_subject_id(
                    rj, subject_id,
                  ) => is_match = true
                _ => ()
              }
            }
            if is_match {
              match row.id() {
                Some(eid) if eid.length() > 0 =>
                  match skip_event {
                    Some((skip_entity, skip_eid)) if skip_entity == event_entity &&
                      skip_eid == eid =>
                      in_flight_event_row = Some(event_entity + "\u0000" + eid)
                    _ => {
                      interaction_event_row_keys.set(
                        event_entity + "\u0000" + eid,
                        true,
                      )
                      matched_rows.push(row)
                      erased_event_ids.push(eid)
                    }
                  }
                _ => ()
              }
            }
          }
          if matched_rows.length() > 0 {
            interaction_event_rows.push((event_entity, matched_rows))
          }
        }
      }
      None => ()
    }
  }

  // Phase A: Pre-resolve all matching relation links and entity rows per
  // `(record_name, subject_key_path)` bucket while FKs are intact, merging
  // matched column sets per unique row ID for self-referencing / multi-path hits.
  let resolved_rel_links : Map[String, Array[MatchedPiiRelationLink]] = Map([])
  for rname in relation_names {
    let merged : Array[MatchedPiiRelationLink] = []
    let idx_by_key : Map[String, Int32] = Map([])
    let bkeys = relation_bucket_keys.get(rname).unwrap_or([])
    for bk in bkeys {
      let bucket = relation_path_buckets.get(bk).unwrap()
      let links = find_matching_pii_relation_links_in_tx(
        self.storage,
        tx,
        rname,
        [bucket.subject_key_path],
        subject_id,
      )
      for item in links {
        let (lid, sid, tid, rec) = item
        let rk = lid + "\u0000" + sid + "\u0000" + tid
        match idx_by_key.get(rk) {
          Some(existing_idx) =>
            for col in bucket.columns {
              if !merged[existing_idx].matched_columns.contains(col) {
                merged[existing_idx].matched_columns.push(col)
              }
            }
          None => {
            idx_by_key.set(rk, merged.length())
            merged.push({
              lid,
              sid,
              tid,
              record: rec,
              matched_columns: bucket.columns.copy(),
            })
          }
        }
      }
    }
    for entry in merged {
      entry.matched_columns.sort_by(fn(a, b) { a.lexical_compare(b) })
    }
    resolved_rel_links.set(rname, merged)
  }

  let resolved_ent_rows : Map[String, Array[MatchedPiiEntityRow]] = Map([])
  for ename in ordered_entities {
    let merged : Array[MatchedPiiEntityRow] = []
    let idx_by_rid : Map[String, Int32] = Map([])
    let bkeys = entity_bucket_keys.get(ename).unwrap_or([])
    for bk in bkeys {
      let bucket = entity_path_buckets.get(bk).unwrap()
      let match_exp = build_subject_match_exp_for_entity(
        self.storage,
        ename,
        [bucket.subject_key_path],
        subject_id,
      )
      let rows = self.storage.find_in_tx(tx, ename, match_exp~) catch {
        err => raise RuntimeError::Storage(err)
      }
      for row in rows {
        match row.id() {
          // The in-flight interaction's own event row is kept untouched.
          Some(rid) if in_flight_event_row == Some(ename + "\u0000" + rid) => ()
          Some(rid) if rid.length() > 0 =>
            match idx_by_rid.get(rid) {
              Some(existing_idx) =>
                for col in bucket.columns {
                  if !merged[existing_idx].matched_columns.contains(col) {
                    merged[existing_idx].matched_columns.push(col)
                  }
                }
              None => {
                idx_by_rid.set(rid, merged.length())
                merged.push({
                  rid,
                  record: row,
                  matched_columns: bucket.columns.copy(),
                  is_interaction_event: interaction_event_row_keys.contains(
                    ename + "\u0000" + rid,
                  ),
                })
              }
            }
          _ => ()
        }
      }
    }
    for entry in merged {
      entry.matched_columns.sort_by(fn(a, b) { a.lexical_compare(b) })
    }
    resolved_ent_rows.set(ename, merged)
  }

  // Interaction event rows that match no `@pii` column declared on their event
  // entity join the same per-entity row lists with empty `matched_columns`.
  // Event entities that declare no `@pii` column for this subject kind are
  // processed after the entities that do.
  let erasure_entities : Array[String] = ordered_entities.copy()
  for entry in interaction_event_rows {
    let (event_entity, event_rows) = entry
    let rows = match resolved_ent_rows.get(event_entity) {
      Some(rows) => rows
      None => {
        let rows : Array[MatchedPiiEntityRow] = []
        resolved_ent_rows.set(event_entity, rows)
        erasure_entities.push(event_entity)
        rows
      }
    }
    let resolved_ids : Map[String, Bool] = Map([])
    for row in rows {
      resolved_ids.set(row.rid, true)
    }
    for record in event_rows {
      match record.id() {
        Some(rid) if !resolved_ids.contains(rid) =>
          rows.push({
            rid,
            record,
            matched_columns: [],
            is_interaction_event: true,
          })
        _ => ()
      }
    }
  }

  // Pre-Phase B: Extract deduplicated `ExternalBlobDescriptor`s from target
  // `ExternalBlobRef` PII/`SecretPii` columns BEFORE overwrite/deletion, and
  // capture secret-redacted pre-erasure snapshots for `PiiErasureHookContext`.
  let before_snapshots : Array[PiiErasureSnapshot] = []
  let blobs_to_delete : Array[@storage.ExternalBlobDescriptor] = []
  let seen_blob_uris : Map[String, Bool] = Map([])

  let collect_pre_erasure = fn(
    rec_name : String,
    is_relation : Bool,
    rid : String,
    raw_rec : @storage.Record,
    effective_cols : Array[String],
    blob_cols : Map[String, Bool],
  ) -> Unit {
    if !blob_cols.is_empty() {
      for col in effective_cols {
        if blob_cols.contains(col) {
          match raw_rec.get(col) {
            Some(val) =>
              match extract_external_blob_descriptor(val) {
                Some(desc) =>
                  if !seen_blob_uris.contains(desc.uri) {
                    seen_blob_uris.set(desc.uri, true)
                    blobs_to_delete.push(desc)
                  }
                None => ()
              }
            None => ()
          }
        }
      }
    }
    let redacted_rec = redact_single_record_secrets(
      plan,
      self.storage.table_map(@kernel.Cap::mint()),
      rec_name,
      raw_rec,
    )
    before_snapshots.push(
      PiiErasureSnapshot::new(
        record_name=rec_name,
        is_relation~,
        record_id=rid,
        record=redacted_rec,
        affected_columns=effective_cols.copy(),
      ),
    )
  }

  // Phase B: Execute Erase or Pseudonymize on relation links (first) and entity rows.
  let record_reports : Array[SubjectErasureRecordReport] = []
  let mut fact_rows_erased = 0
  let mut fact_rows_pseudonymized = 0

  for rname in relation_names {
    let base_rel = self.storage
      .table_map(@kernel.Cap::mint())
      .resolve_base_relation_name(rname)
    let rel_map_opt = self.storage
      .table_map(@kernel.Cap::mint())
      .get_relation(base_rel)
    let blob_cols = collect_external_blob_column_set(plan, rname, base_rel)
    let links = resolved_rel_links.get(rname).unwrap_or([])
    let affected_cols : Array[String] = []
    let mut affected = 0
    match mode {
      PiiErasureMode::Erase => {
        for col in relation_all_columns.get(rname).unwrap_or([]) {
          affected_cols.push(col)
        }
        for link in links {
          if link.sid.length() > 0 && link.tid.length() > 0 {
            collect_pre_erasure(
              rname,
              true,
              link.lid,
              link.record,
              link.matched_columns,
              blob_cols,
            )
            let deleted = self.storage.delete_relation_in_tx(
              @kernel.Cap::mint(),
              tx,
              rname,
              link.sid,
              link.tid,
              fact_events,
            ) catch {
              err => raise RuntimeError::Storage(err)
            }
            affected = affected + deleted.length()
          }
        }
        fact_rows_erased = fact_rows_erased + affected
      }
      PiiErasureMode::Pseudonymize(token) => {
        match rel_map_opt {
          Some(rm) =>
            for link in links {
              if link.lid.length() == 0 {
                continue
              }
              let patch : Map[String, @driver.SqlValue] = Map([])
              let eff_cols : Array[String] = []
              for col_name in link.matched_columns {
                if is_pure_data_based_derived(rname, base_rel, col_name) {
                  continue
                }
                match rm.column_by_property.get(col_name) {
                  Some(col_map) => {
                    patch.set(
                      col_name,
                      pseudonym_value_for_column(col_map, token),
                    )
                    eff_cols.push(col_name)
                    if !affected_cols.contains(col_name) {
                      affected_cols.push(col_name)
                    }
                  }
                  None => ()
                }
              }
              if !patch.is_empty() {
                collect_pre_erasure(
                  rname,
                  true,
                  link.lid,
                  link.record,
                  eff_cols,
                  blob_cols,
                )
                let _ = self.storage.update_relation_by_id_in_tx(
                  @kernel.Cap::mint(),
                  tx,
                  rname,
                  link.lid,
                  patch,
                  fact_events,
                ) catch {
                  err => raise RuntimeError::Storage(err)
                }
                affected = affected + 1
              }
            }
          None => ()
        }
        affected_cols.sort_by(fn(a, b) { a.lexical_compare(b) })
        fact_rows_pseudonymized = fact_rows_pseudonymized + affected
      }
    }
    record_reports.push({
      record_name: rname,
      is_relation: true,
      affected_rows: affected,
      affected_columns: affected_cols,
    })
  }

  // Every entity row of the subject goes through this one loop. What happens to
  // a row is decided by its classification alone:
  // - operation: an interaction event row is deleted in both modes; any other
  //   row is deleted by `Erase` and overwritten by `Pseudonymize`;
  // - counter: an interaction event row counts in `interaction_events_erased`,
  //   any other row in `fact_rows_erased` / `fact_rows_pseudonymized`;
  // - pre-erasure snapshot, external blob reclamation and the entity's `records`
  //   entry: exactly the rows with matched `@pii` columns;
  // - mutation events: propagated like any fact mutation, except the deletion of
  //   a `_InteractionEvent_` row that matched no `@pii` column.
  let mut interaction_events_erased = 0
  for ename in erasure_entities {
    let base_ent = self.storage
      .table_map(@kernel.Cap::mint())
      .resolve_base_entity_name(ename)
    let ent_map_opt = self.storage
      .table_map(@kernel.Cap::mint())
      .get_entity(base_ent)
    let blob_cols = collect_external_blob_column_set(plan, ename, base_ent)
    let rows = resolved_ent_rows.get(ename).unwrap_or([])
    let affected_cols : Array[String] = []
    let mut affected = 0
    let pseudonym_token : String? = match mode {
      PiiErasureMode::Erase => None
      PiiErasureMode::Pseudonymize(token) => Some(token)
    }
    let is_erase = pseudonym_token is None
    if is_erase {
      for col in entity_all_columns.get(ename).unwrap_or([]) {
        affected_cols.push(col)
      }
    }
    let is_default_event_entity = ename == @core.interaction_event_entity_name

    // Rows to delete, and rows to overwrite grouped by their exact effective
    // pseudonymized column set so single-path rows never overwrite counterparty
    // columns while multi-path hits on the same row execute in a single atomic
    // UPDATE.
    let rows_by_id : Map[String, MatchedPiiEntityRow] = Map([])
    let propagated_delete_ids : Array[String] = []
    let internal_delete_ids : Array[String] = []
    let group_sigs : Array[String] = []
    let group_cols : Map[String, Array[String]] = Map([])
    let group_ids : Map[String, Array[String]] = Map([])
    for entry in rows {
      if is_erase || entry.is_interaction_event {
        if entry.matched_columns.length() > 0 {
          collect_pre_erasure(
            ename,
            false,
            entry.rid,
            entry.record,
            entry.matched_columns,
            blob_cols,
          )
          if !is_erase {
            for c in entry.matched_columns {
              if !affected_cols.contains(c) {
                affected_cols.push(c)
              }
            }
          }
        }
        rows_by_id.set(entry.rid, entry)
        if is_default_event_entity && entry.matched_columns.length() == 0 {
          internal_delete_ids.push(entry.rid)
        } else {
          propagated_delete_ids.push(entry.rid)
        }
      } else {
        match ent_map_opt {
          Some(em) => {
            let eff_cols : Array[String] = []
            for col_name in entry.matched_columns {
              if is_pure_data_based_derived(ename, base_ent, col_name) {
                continue
              }
              if em.column_by_property.contains(col_name) {
                eff_cols.push(col_name)
              }
            }
            if eff_cols.length() == 0 {
              continue
            }
            eff_cols.sort_by(fn(a, b) { a.lexical_compare(b) })
            collect_pre_erasure(
              ename,
              false,
              entry.rid,
              entry.record,
              eff_cols,
              blob_cols,
            )
            for c in eff_cols {
              if !affected_cols.contains(c) {
                affected_cols.push(c)
              }
            }
            let sig = eff_cols.join("\u0000")
            match group_ids.get(sig) {
              Some(id_list) => id_list.push(entry.rid)
              None => {
                group_sigs.push(sig)
                group_cols.set(sig, eff_cols)
                group_ids.set(sig, [entry.rid])
              }
            }
          }
          None => ()
        }
      }
    }

    // Deletions. `_InteractionEvent_` rows without matched `@pii` columns are
    // internal rows: their deletion is not propagated.
    let internal_events : Array[@storage.RecordMutationEvent] = []
    for
      batch in [
        (propagated_delete_ids, fact_events),
        (internal_delete_ids, internal_events),
      ] {
      let (ids, sink) = batch
      let mut idx = 0
      while idx < ids.length() {
        let end = if idx + 200 < ids.length() {
          idx + 200
        } else {
          ids.length()
        }
        let id_vals : Array[@driver.SqlValue] = []
        for j = idx; j < end; j = j + 1 {
          id_vals.push(@driver.SqlValue::Text(ids[j]))
        }
        let deleted = self.storage.delete_in_tx(
          @kernel.Cap::mint(),
          tx,
          ename,
          @storage.MatchExp::In("id", id_vals),
          sink,
        ) catch {
          err => raise RuntimeError::Storage(err)
        }
        for rec in deleted {
          match rows_by_id.get(rec.id().unwrap_or("")) {
            Some(row) => {
              if row.is_interaction_event {
                interaction_events_erased = interaction_events_erased + 1
              } else {
                fact_rows_erased = fact_rows_erased + 1
              }
              if row.matched_columns.length() > 0 {
                affected = affected + 1
              }
            }
            None => ()
          }
        }
        idx = end
      }
    }

    // Overwrites.
    match (ent_map_opt, pseudonym_token) {
      (Some(em), Some(token)) =>
        for sig in group_sigs {
          let cols = group_cols.get(sig).unwrap()
          let ids = group_ids.get(sig).unwrap()
          let patch : Map[String, @driver.SqlValue] = Map([])
          for col_name in cols {
            match em.column_by_property.get(col_name) {
              Some(col_map) =>
                patch.set(col_name, pseudonym_value_for_column(col_map, token))
              None => ()
            }
          }
          if !patch.is_empty() {
            let mut idx = 0
            while idx < ids.length() {
              let end = if idx + 200 < ids.length() {
                idx + 200
              } else {
                ids.length()
              }
              let id_vals : Array[@driver.SqlValue] = []
              for j = idx; j < end; j = j + 1 {
                id_vals.push(@driver.SqlValue::Text(ids[j]))
              }
              let updated = self.storage.update_in_tx(
                @kernel.Cap::mint(),
                tx,
                ename,
                @storage.MatchExp::In("id", id_vals),
                patch,
                fact_events,
                old_record_policy=@storage.UpdateOldRecordPolicy::FullSnapshot,
              ) catch {
                err => raise RuntimeError::Storage(err)
              }
              affected = affected + updated.length()
              fact_rows_pseudonymized = fact_rows_pseudonymized +
                updated.length()
              idx = end
            }
          }
        }
      _ => ()
    }

    // An entity reports a `records` entry when it declares `@pii` columns for
    // this subject kind.
    if entity_bucket_keys.contains(ename) {
      if !is_erase {
        affected_cols.sort_by(fn(a, b) { a.lexical_compare(b) })
      }
      record_reports.push({
        record_name: ename,
        is_relation: false,
        affected_rows: affected,
        affected_columns: affected_cols,
      })
    }
  }

  // Guard idempotent `Pseudonymize` runs with `max_inline_bytes == 0`: if a
  // post-update record still references the exact same content-addressed URI
  // (re-offloaded pseudonym token), do not schedule that live URI for deletion.
  let final_blobs_to_delete : Array[@storage.ExternalBlobDescriptor] = match
    mode {
    PiiErasureMode::Erase => blobs_to_delete
    PiiErasureMode::Pseudonymize(_) =>
      if blobs_to_delete.length() == 0 {
        blobs_to_delete
      } else {
        let live_uris : Map[String, Bool] = Map([])
        for ev in fact_events {
          if ev.kind == @core.MutationEventKind::Update {
            match ev.record {
              Some(rec) =>
                rec.fields.each(fn(_k, v) {
                  match extract_external_blob_descriptor(v) {
                    Some(d) => live_uris.set(d.uri, true)
                    None => ()
                  }
                })
              None => ()
            }
          }
        }
        if live_uris.is_empty() {
          blobs_to_delete
        } else {
          let filtered : Array[@storage.ExternalBlobDescriptor] = []
          for desc in blobs_to_delete {
            if !live_uris.contains(desc.uri) {
              filtered.push(desc)
            }
          }
          filtered
        }
      }
  }

  // Phase C: Immediately propagate all Phase B mutations (fact rows and interaction
  // event rows alike) through Scheduler in the same tx.
  let before_prop_len = fact_events.length()
  if fact_events.length() > 0 {
    sched.propagate_with_async_hooks(
      self.storage,
      tx,
      now_ms,
      fact_events,
      self.hooks,
      self.async_hooks,
      full_old_record_entities=Some(dyn_full),
      left_running~,
    )
    self.run_phase1_hooks_and_propagate_once(
      sched,
      tx,
      now_ms,
      fact_events,
      force_full_old_record~,
      left_running~,
    )
  }
  let derived_mutations_propagated = fact_events.length() - before_prop_len

  // Phase D: Erase matching `_DispatchIdempotency_` cache rows in the same transaction.
  let idem_tokens : Array[String] = [subject_id]
  // The rows are JSON, which may write an id in another way.
  let written = @text.json_text(Json::string(subject_id))
  let written = written[1:written.length() - 1].to_owned()
  if written != subject_id {
    idem_tokens.push(written)
  }
  for eid in erased_event_ids {
    idem_tokens.push(eid)
  }
  let idem_candidates = self.storage.find_dispatch_idempotency_candidates_in_tx(
    tx, idem_tokens,
  ) catch {
    err => raise RuntimeError::Storage(err)
  }
  let matched_idem_keys : Array[(String, String)] = []
  for row in idem_candidates {
    let mut is_match = false
    for tok in idem_tokens {
      if text_mentions_subject_id(row.idempotency_key, tok) {
        is_match = true
        break
      }
      match row.result_json {
        Some(rj) if text_mentions_subject_id(rj, tok) => {
          is_match = true
          break
        }
        _ => ()
      }
      match row.context_json {
        Some(cj) if text_mentions_subject_id(cj, tok) => {
          is_match = true
          break
        }
        _ => ()
      }
    }
    if is_match {
      match skip_idempotency_key {
        Some((skip_ns, skip_hash)) if skip_ns == row.scope_namespace &&
          skip_hash == row.key_hash => ()
        _ => matched_idem_keys.push((row.scope_namespace, row.key_hash))
      }
    }
  }
  let idempotency_rows_erased = self.storage.delete_dispatch_idempotency_entries_in_tx(
    @kernel.Cap::mint(),
    tx,
    matched_idem_keys,
  ) catch {
    err => raise RuntimeError::Storage(err)
  }

  // Phase E: Notify all registered `PiiErasureHook`s atomically in the same transaction
  // with secret-redacted pre-erasure snapshots and deduplicated `ExternalBlobDescriptor`s.
  // Any error raised by a hook rolls back the entire transaction cleanly (external blobs
  // remain untouched because `ExternalBlobStore::delete` is strictly post-commit).
  let hook_ctx = PiiErasureHookContext::new(
    subject_kind~,
    subject_id~,
    mode~,
    before_snapshots~,
    external_blobs=final_blobs_to_delete.copy(),
  )
  let hook_rows_erased = self.notify_pii_erasure_hooks_with_context_in_tx(
    @kernel.Cap::mint(),
    tx,
    hook_ctx,
  )

  if run_before_commit {
    self.notify_before_commit_in_tx(@kernel.Cap::mint(), tx, fact_events)
  }

  let rep : SubjectErasureReport = {
    subject_kind,
    subject_id,
    mode,
    records: record_reports,
    fact_rows_erased,
    fact_rows_pseudonymized,
    derived_mutations_propagated,
    interaction_events_erased,
    idempotency_rows_erased,
    hook_rows_erased,
  }
  (rep, final_blobs_to_delete)
}

///|
/// Atomically erases or pseudonymizes all `@pii` subject data across fact entities, relations,
/// derived tables, `_InteractionEvent_`, `_DispatchIdempotency_`, and registered `PiiErasureHook`s
/// in a single retryable transaction, reclaiming external blobs strictly post-commit.
pub async fn Controller::erase_subject(
  self : Controller,
  subject_kind : String,
  subject_id : String,
  mode : PiiErasureMode,
  options~ : DispatchOptions = DispatchOptions::default(),
) -> SubjectErasureReport raise RuntimeError {
  if subject_kind.trim().length() == 0 {
    raise RuntimeError::InvalidPayload(
      interaction="erase_subject",
      detail="subject_kind must not be empty",
    )
  }
  if subject_id.trim().length() == 0 {
    raise RuntimeError::InvalidPayload(
      interaction="erase_subject",
      detail="subject_id must not be empty",
    )
  }
  let sched = self.ensure_scheduler()
  let now_ms = self.clock.now_ms()
  let ((report, committed_events, committed_blobs_to_delete), _attempts, _iso) : (
    (
      SubjectErasureReport,
      Array[@storage.RecordMutationEvent],
      Array[@storage.ExternalBlobDescriptor],
    ),
    Int32,
    @driver.IsolationLevel,
  ) = run_with_transaction_retry(
    self.driver,
    "erase_subject",
    options,
    async fn(tx, _attempt_iso, _attempt_num) {
      let events : Array[@storage.RecordMutationEvent] = []
      let (rep, blobs) = self.erase_subject_in_tx(
        tx,
        sched,
        now_ms,
        subject_kind,
        subject_id,
        mode,
        events,
        skip_event=None,
        skip_idempotency_key=None,
        run_before_commit=true,
      )
      (rep, events, blobs)
    },
    on_rollback=fn(tid) { self.notify_rollback(tid) },
  )

  // Strictly post-commit: reclaim all referenced `ExternalBlobRef` objects from the
  // bound `ExternalBlobStore` only AFTER the database transaction has committed.
  self.reclaim_committed_external_blobs(committed_blobs_to_delete)

  let redacted_committed = self.redact_mutation_events(committed_events)
  for hook in self.hooks {
    hook.after_commit("erase_subject", redacted_committed)
  }
  report
}
