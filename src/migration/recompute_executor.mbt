///|
fn find_schema_property_def(
  schema : @core.Schema,
  record_name : String,
  property_name : String,
) -> @core.Property? {
  for e in schema.entities {
    if e.name == record_name {
      for p in e.declared_properties() {
        if p.name == property_name {
          return Some(p)
        }
      }
    }
  }
  for r in schema.relations {
    if r.name == record_name {
      for p in r.declared_properties() {
        if p.name == property_name {
          return Some(p)
        }
      }
    }
  }
  None
}

///|
fn find_column_logical_kind(
  table_map : @storage.EntityToTableMap,
  record_name : String,
  property_name : String,
) -> @storage.ColumnLogicalKind {
  let base_ent = table_map.resolve_base_entity_name(record_name)
  match table_map.get_entity(base_ent) {
    Some(em) =>
      match em.column_by_property.get(property_name) {
        Some(cm) => return cm.logical_kind
        None => ()
      }
    None => ()
  }
  let base_rel = table_map.resolve_base_relation_name(record_name)
  match table_map.get_relation(base_rel) {
    Some(rm) =>
      match rm.column_by_property.get(property_name) {
        Some(cm) => return cm.logical_kind
        None => ()
      }
    None => ()
  }
  @storage.ColumnLogicalKind::Text
}

///|
fn json_literal_to_sql_value(
  j : Json,
  logical_kind : @storage.ColumnLogicalKind,
) -> @driver.SqlValue {
  match j {
    Null => @driver.SqlValue::Null
    True =>
      match logical_kind {
        @storage.ColumnLogicalKind::Json => @driver.SqlValue::Text("true")
        _ => @driver.SqlValue::Bool(true)
      }
    False =>
      match logical_kind {
        @storage.ColumnLogicalKind::Json => @driver.SqlValue::Text("false")
        _ => @driver.SqlValue::Bool(false)
      }
    Number(n, ..) =>
      match logical_kind {
        @storage.ColumnLogicalKind::Int => @driver.SqlValue::Int(n.to_int64())
        @storage.ColumnLogicalKind::Float => @driver.SqlValue::Float(n)
        @storage.ColumnLogicalKind::Decimal(scale~, ..) => {
          let parsed = @core.DecimalValue::from_string(n.to_string()) catch {
            _ => return @driver.SqlValue::Float(n)
          }
          let rescaled = parsed.normalize().rescale(scale) catch { _ => parsed }
          @driver.SqlValue::Decimal(rescaled)
        }
        @storage.ColumnLogicalKind::Json =>
          @driver.SqlValue::Text(j.stringify())
        @storage.ColumnLogicalKind::Text => {
          let iv = n.to_int64()
          if iv.to_double() == n {
            @driver.SqlValue::Text(iv.to_string())
          } else {
            @driver.SqlValue::Text(n.to_string())
          }
        }
        _ => {
          let iv = n.to_int64()
          if iv.to_double() == n {
            @driver.SqlValue::Int(iv)
          } else {
            @driver.SqlValue::Float(n)
          }
        }
      }
    String(s) =>
      match logical_kind {
        @storage.ColumnLogicalKind::Json =>
          @driver.SqlValue::Text(j.stringify())
        @storage.ColumnLogicalKind::Decimal(scale~, ..) => {
          let parsed = @core.DecimalValue::from_string(s) catch {
            _ => return @driver.SqlValue::Text(s)
          }
          let rescaled = parsed.normalize().rescale(scale) catch { _ => parsed }
          @driver.SqlValue::Decimal(rescaled)
        }
        _ => @driver.SqlValue::Text(s)
      }
    Array(_) | Object(_) => @driver.SqlValue::Text(j.stringify())
  }
}

///|
fn resolve_default_backfill_value(
  schema : @core.Schema,
  table_map : @storage.EntityToTableMap,
  record_name : String,
  property_name : String,
  rec : @storage.Record,
  now_ms : Int64,
  handlers : MigrationHandlers,
) -> @driver.SqlValue raise MigrationError {
  let prop = match
    find_schema_property_def(schema, record_name, property_name) {
    Some(p) => p
    None =>
      raise MigrationError::InvalidApprovedDiff(
        message="Cannot backfill " +
          record_name +
          "." +
          property_name +
          ": property definition not found in schema",
      )
  }
  let logical_kind = find_column_logical_kind(
    table_map, record_name, property_name,
  )
  match prop.default_value {
    Some(@core.DefaultValueSpec::Literal(j)) =>
      json_literal_to_sql_value(j, logical_kind)
    Some(@core.DefaultValueSpec::NowMs) => @driver.SqlValue::Int(now_ms)
    Some(@core.DefaultValueSpec::NamedGenerator(gen_name)) =>
      match handlers.default_generators.get(gen_name) {
        Some(gen_fn) => gen_fn(record_name, property_name, rec, now_ms)
        None =>
          raise MigrationError::InvalidApprovedDiff(
            message="Missing registered default_generator '" +
              gen_name +
              "' for " +
              record_name +
              "." +
              property_name,
          )
      }
    None =>
      raise MigrationError::InvalidApprovedDiff(
        message="Cannot backfill " +
          record_name +
          "." +
          property_name +
          ": property has no declared default_value",
      )
  }
}

///|
/// Backfills a single row for `bf` if `bf.property_name` is currently NULL inside the active migration transaction.
async fn apply_fact_backfill_row_in_tx(
  controller : @runtime.Controller,
  tx : &@driver.TransactionConn,
  bf : FactPropertyBackfillPlan,
  rec : @storage.Record,
  now_ms : Int64,
  handlers : MigrationHandlers,
  emitted_out : Array[@storage.RecordMutationEvent],
) -> Unit raise MigrationError {
  match rec.get(bf.property_name) {
    Some(v) if !v.is_null() => return
    _ => ()
  }
  let storage = controller.storage(@kernel.Cap::mint())
  let tm = storage.table_map
  match rec.id() {
    Some(rid) if rid.length() > 0 => {
      let val = resolve_default_backfill_value(
        controller.schema,
        tm,
        bf.record_name,
        bf.property_name,
        rec,
        now_ms,
        handlers,
      )
      let patch : Map[String, @driver.SqlValue] = Map([])
      patch.set(bf.property_name, val)
      if tm.is_relation_or_relation_view(bf.record_name) {
        let _ = storage.update_relation_by_id_in_tx(
          @kernel.Cap::mint(),
          tx,
          bf.record_name,
          rid,
          patch,
          emitted_out,
        ) catch {
          err => raise MigrationError::Storage(err)
        }
      } else {
        let _ = storage.update_in_tx(
          @kernel.Cap::mint(),
          tx,
          bf.record_name,
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
          patch,
          emitted_out,
        ) catch {
          err => raise MigrationError::Storage(err)
        }
      }
    }
    _ => ()
  }
}

///|
/// Backfills declared default values (`Literal`, `NowMs`, `NamedGenerator`) on all existing
/// rows whose newly added fact property column is currently NULL, preserving any already
/// populated column values and emitting real storage `RecordMutationEvent`s inside the active migration transaction.
async fn backfill_new_fact_property_defaults_in_tx(
  controller : @runtime.Controller,
  tx : &@driver.TransactionConn,
  backfills : Array[FactPropertyBackfillPlan],
  handlers : MigrationHandlers,
  emitted_out : Array[@storage.RecordMutationEvent],
  stats~ : ExecutionStatsTracker? = None,
  batch_size~ : Int32 = default_migration_keyset_batch_size,
) -> Unit raise MigrationError {
  let storage = controller.storage(@kernel.Cap::mint())
  let tm = storage.table_map
  let now_ms = controller.now_ms()
  for bf in backfills {
    if tm.is_abstract_entity(bf.record_name) ||
      tm.is_abstract_relation(bf.record_name) {
      continue
    }
    let is_concrete_merged_input = tm.get_merged_entity_input(bf.record_name)
      is Some(_) ||
      tm.get_merged_relation_input(bf.record_name) is Some(_)
    if !is_concrete_merged_input {
      match tm.get_view(bf.record_name) {
        Some(_) => continue
        None => ()
      }
    }
    if try_backfill_fact_property_set_sql_in_tx(
        controller, tx, bf, now_ms, stats,
      ) {
      continue
    }
    let is_rel = tm.is_relation_or_relation_view(bf.record_name)
    let base_match = if is_rel {
      @storage.MatchExp::All
    } else {
      @storage.MatchExp::IsNull(bf.property_name)
    }
    let mut last_id : String? = None
    while true {
      let rows = fetch_record_keyset_batch_in_tx(
        storage,
        tx,
        bf.record_name,
        last_id,
        batch_size,
        base_match~,
        stats~,
      )
      if rows.length() == 0 {
        break
      }
      for rec in rows {
        apply_fact_backfill_row_in_tx(
          controller, tx, bf, rec, now_ms, handlers, emitted_out,
        )
      }
      if rows.length() < batch_size {
        break
      }
      match extract_batch_last_id(rows, is_rel) {
        Some(cid) => last_id = Some(cid)
        None => break
      }
    }
  }
}

///|
fn decode_match_op_json(j : Json) -> @core.MatchOp raise MigrationError {
  let obj = match j {
    Object(m) => m
    _ =>
      raise MigrationError::ManifestCorrupted(
        message="Expected JSON object for MatchOp",
      )
  }
  let tag = match obj.get("tag") {
    Some(String(s)) => s
    _ =>
      raise MigrationError::ManifestCorrupted(
        message="Missing 'tag' in MatchOp JSON",
      )
  }
  let req_val = fn() -> Json raise MigrationError {
    match obj.get("value") {
      Some(v) => v
      None =>
        raise MigrationError::ManifestCorrupted(
          message="Missing 'value' in MatchOp '" + tag + "'",
        )
    }
  }
  let req_str_val = fn() -> String raise MigrationError {
    match obj.get("value") {
      Some(String(s)) => s
      _ =>
        raise MigrationError::ManifestCorrupted(
          message="Expected string 'value' in MatchOp '" + tag + "'",
        )
    }
  }
  let req_arr_val = fn() -> Array[Json] raise MigrationError {
    match obj.get("values") {
      Some(Array(vs)) => vs
      _ =>
        raise MigrationError::ManifestCorrupted(
          message="Expected array 'values' in MatchOp '" + tag + "'",
        )
    }
  }
  match tag {
    "Eq" => @core.MatchOp::Eq(req_val())
    "Ne" => @core.MatchOp::Ne(req_val())
    "Gt" => @core.MatchOp::Gt(req_val())
    "Gte" => @core.MatchOp::Gte(req_val())
    "Lt" => @core.MatchOp::Lt(req_val())
    "Lte" => @core.MatchOp::Lte(req_val())
    "In" => @core.MatchOp::In(req_arr_val())
    "NotIn" => @core.MatchOp::NotIn(req_arr_val())
    "IsNull" => @core.MatchOp::IsNull
    "IsNotNull" => @core.MatchOp::IsNotNull
    "Contains" => @core.MatchOp::Contains(req_str_val())
    "StartsWith" => @core.MatchOp::StartsWith(req_str_val())
    "EndsWith" => @core.MatchOp::EndsWith(req_str_val())
    _ =>
      raise MigrationError::ManifestCorrupted(
        message="Unknown MatchOp tag '" + tag + "'",
      )
  }
}

///|
fn decode_bool_exp_json(j : Json) -> @core.BoolExp raise MigrationError {
  let obj = match j {
    Object(m) => m
    _ =>
      raise MigrationError::ManifestCorrupted(
        message="Expected JSON object for BoolExp",
      )
  }
  let tag = match obj.get("tag") {
    Some(String(s)) => s
    _ =>
      raise MigrationError::ManifestCorrupted(
        message="Missing 'tag' in BoolExp JSON",
      )
  }
  match tag {
    "True" => @core.BoolExp::True
    "False" => @core.BoolExp::False
    "Atom" => {
      let key = match obj.get("key") {
        Some(String(s)) => s
        _ =>
          raise MigrationError::ManifestCorrupted(
            message="Missing 'key' in BoolExp::Atom JSON",
          )
      }
      let op_json = match obj.get("op") {
        Some(v) => v
        None =>
          raise MigrationError::ManifestCorrupted(
            message="Missing 'op' in BoolExp::Atom JSON",
          )
      }
      @core.BoolExp::atom(key, decode_match_op_json(op_json))
    }
    "And" => {
      let l = match obj.get("left") {
        Some(v) => decode_bool_exp_json(v)
        None =>
          raise MigrationError::ManifestCorrupted(
            message="Missing 'left' in BoolExp::And JSON",
          )
      }
      let r = match obj.get("right") {
        Some(v) => decode_bool_exp_json(v)
        None =>
          raise MigrationError::ManifestCorrupted(
            message="Missing 'right' in BoolExp::And JSON",
          )
      }
      @core.BoolExp::and_(l, r)
    }
    "Or" => {
      let l = match obj.get("left") {
        Some(v) => decode_bool_exp_json(v)
        None =>
          raise MigrationError::ManifestCorrupted(
            message="Missing 'left' in BoolExp::Or JSON",
          )
      }
      let r = match obj.get("right") {
        Some(v) => decode_bool_exp_json(v)
        None =>
          raise MigrationError::ManifestCorrupted(
            message="Missing 'right' in BoolExp::Or JSON",
          )
      }
      @core.BoolExp::or_(l, r)
    }
    "Not" => {
      let inner = match obj.get("inner") {
        Some(v) => decode_bool_exp_json(v)
        None =>
          raise MigrationError::ManifestCorrupted(
            message="Missing 'inner' in BoolExp::Not JSON",
          )
      }
      @core.BoolExp::not_(inner)
    }
    "FieldRef" => {
      let lhs = match obj.get("lhs") {
        Some(String(s)) => s
        _ =>
          raise MigrationError::ManifestCorrupted(
            message="Missing 'lhs' in BoolExp::FieldRef JSON",
          )
      }
      let op = match obj.get("op") {
        Some(String("Eq")) => @core.ScalarCompareOp::Eq
        Some(String("Ne")) => @core.ScalarCompareOp::Ne
        Some(String("Gt")) => @core.ScalarCompareOp::Gt
        Some(String("Gte")) => @core.ScalarCompareOp::Gte
        Some(String("Lt")) => @core.ScalarCompareOp::Lt
        Some(String("Lte")) => @core.ScalarCompareOp::Lte
        _ =>
          raise MigrationError::ManifestCorrupted(
            message="Invalid or missing 'op' in BoolExp::FieldRef JSON",
          )
      }
      let rhs = match obj.get("rhs") {
        Some(String(s)) => s
        _ =>
          raise MigrationError::ManifestCorrupted(
            message="Missing 'rhs' in BoolExp::FieldRef JSON",
          )
      }
      @core.BoolExp::field_ref(lhs, op, rhs)
    }
    "HierarchyMatch" => {
      let parent_key = match obj.get("parent_key") {
        Some(String(s)) => s
        _ =>
          raise MigrationError::ManifestCorrupted(
            message="Missing 'parent_key' in BoolExp::HierarchyMatch JSON",
          )
      }
      let root_id = match obj.get("root_id") {
        Some(v) => v
        None =>
          raise MigrationError::ManifestCorrupted(
            message="Missing 'root_id' in BoolExp::HierarchyMatch JSON",
          )
      }
      let direction = match obj.get("direction") {
        Some(String("Descendants")) => @core.HierarchyDirection::Descendants
        Some(String("Ancestors")) => @core.HierarchyDirection::Ancestors
        _ =>
          raise MigrationError::ManifestCorrupted(
            message="Invalid or missing 'direction' in BoolExp::HierarchyMatch JSON",
          )
      }
      let include_self = match obj.get("include_self") {
        Some(True) => true
        Some(False) => false
        _ =>
          raise MigrationError::ManifestCorrupted(
            message="Missing 'include_self' in BoolExp::HierarchyMatch JSON",
          )
      }
      let max_depth = match obj.get("max_depth") {
        Some(Number(n, ..)) => n.to_int()
        _ =>
          raise MigrationError::ManifestCorrupted(
            message="Missing 'max_depth' in BoolExp::HierarchyMatch JSON",
          )
      }
      if max_depth <= 0 {
        raise MigrationError::ManifestCorrupted(
          message="Invalid non-positive 'max_depth' in BoolExp::HierarchyMatch JSON",
        )
      }
      @core.BoolExp::HierarchyMatch(
        parent_key~,
        root_id~,
        direction~,
        include_self~,
        max_depth~,
      )
    }
    "Exists" | "NotExists" => {
      let target_entity = match obj.get("target_entity") {
        Some(String(s)) if s.length() > 0 => s
        _ =>
          raise MigrationError::ManifestCorrupted(
            message="Missing or empty 'target_entity' in BoolExp::" +
              tag +
              " JSON",
          )
      }
      let join_pairs : Array[@core.KeyEquiJoinPair] = []
      match obj.get("join_pairs") {
        Some(Array(items)) if items.length() > 0 =>
          for item in items {
            match item {
              Object(pobj) => {
                let hp = match pobj.get("host_property") {
                  Some(String(s)) if s.length() > 0 => s
                  _ =>
                    raise MigrationError::ManifestCorrupted(
                      message="Missing or empty 'host_property' in BoolExp::" +
                        tag +
                        " join_pairs JSON",
                    )
                }
                let sp = match pobj.get("source_property") {
                  Some(String(s)) if s.length() > 0 => s
                  _ =>
                    raise MigrationError::ManifestCorrupted(
                      message="Missing or empty 'source_property' in BoolExp::" +
                        tag +
                        " join_pairs JSON",
                    )
                }
                join_pairs.push(
                  @core.KeyEquiJoinPair::new(
                    host_property=hp,
                    source_property=sp,
                  ),
                )
              }
              _ =>
                raise MigrationError::ManifestCorrupted(
                  message="Invalid join_pair entry in BoolExp::" + tag + " JSON",
                )
            }
          }
        _ =>
          raise MigrationError::ManifestCorrupted(
            message="Missing or empty 'join_pairs' in BoolExp::" + tag + " JSON",
          )
      }
      let filter = match obj.get("filter") {
        Some(v) => decode_bool_exp_json(v)
        None =>
          raise MigrationError::ManifestCorrupted(
            message="Missing 'filter' in BoolExp::" + tag + " JSON",
          )
      }
      if tag == "Exists" {
        @core.BoolExp::Exists(target_entity~, join_pairs~, filter~)
      } else {
        @core.BoolExp::NotExists(target_entity~, join_pairs~, filter~)
      }
    }
    _ =>
      raise MigrationError::ManifestCorrupted(
        message="Unknown BoolExp tag '" + tag + "'",
      )
  }
}

///|
fn decode_filtered_entity_spec(
  j : Json,
) -> @core.FilteredEntitySpec raise MigrationError {
  let obj = match j {
    Object(m) => m
    _ =>
      raise MigrationError::ManifestCorrupted(
        message="Expected JSON object for FilteredEntitySpec",
      )
  }
  let base_entity = match obj.get("base_entity") {
    Some(String(s)) => s
    _ =>
      raise MigrationError::ManifestCorrupted(
        message="Missing 'base_entity' in FilteredEntitySpec JSON",
      )
  }
  let match_exp = match obj.get("match_exp") {
    Some(v) => decode_bool_exp_json(v)
    None =>
      raise MigrationError::ManifestCorrupted(
        message="Missing 'match_exp' in FilteredEntitySpec JSON",
      )
  }
  { base_entity, match_exp, }
}

///|
fn decode_filtered_relation_spec(
  j : Json,
) -> @core.FilteredRelationSpec raise MigrationError {
  let obj = match j {
    Object(m) => m
    _ =>
      raise MigrationError::ManifestCorrupted(
        message="Expected JSON object for FilteredRelationSpec",
      )
  }
  let base_relation = match obj.get("base_relation") {
    Some(String(s)) => s
    _ =>
      raise MigrationError::ManifestCorrupted(
        message="Missing 'base_relation' in FilteredRelationSpec JSON",
      )
  }
  let match_exp = match obj.get("match_exp") {
    Some(v) => decode_bool_exp_json(v)
    None =>
      raise MigrationError::ManifestCorrupted(
        message="Missing 'match_exp' in FilteredRelationSpec JSON",
      )
  }
  { base_relation, match_exp, }
}

///|
fn record_populated_keys(rec : @storage.Record) -> Array[String] {
  let keys : Array[String] = []
  rec.fields.each(fn(k, v) { if !v.is_null() { keys.push(k) } })
  keys.sort()
  keys
}

///|
fn canonical_relation_link_id(rec : @storage.Record) -> String {
  match rec.id() {
    Some(id) if id.length() > 0 => id
    _ => {
      let s = rec.get("source_id").bind(@driver.SqlValue::as_text).unwrap_or("")
      let t = rec.get("target_id").bind(@driver.SqlValue::as_text).unwrap_or("")
      s + "->" + t
    }
  }
}

///|
/// Builds a temporary read-only `ERStorage` whose filtered entity/relation predicates are
/// substituted with their previous-manifest definitions so SQL 3VL old-membership queries
/// run through the exact same `ERStorage` compiler (supporting nested views, `RelationMatch`,
/// `source.*`/`target.*`, `InlineForeignKey` and `JoinTable`).
fn build_old_filtered_eval_storage(
  controller : @runtime.Controller,
  previous_manifest : MigrationManifest,
) -> @storage.ERStorage raise MigrationError {
  let prev_ent_filters : Map[String, @core.FilteredEntitySpec] = Map([])
  for pe in previous_manifest.entities {
    match pe.filtered_json {
      Some(fj) => prev_ent_filters.set(pe.name, decode_filtered_entity_spec(fj))
      None => ()
    }
  }
  let prev_rel_filters : Map[String, @core.FilteredRelationSpec] = Map([])
  for pr in previous_manifest.relations {
    match pr.filtered_json {
      Some(fj) =>
        prev_rel_filters.set(pr.name, decode_filtered_relation_spec(fj))
      None => ()
    }
  }
  let entities : Array[@core.Entity] = []
  for e in controller.schema.entities {
    match prev_ent_filters.get(e.name) {
      Some(old_spec) => entities.push({ ..e, filtered: Some(old_spec), })
      None => entities.push(e)
    }
  }
  let relations : Array[@core.Relation] = []
  for r in controller.schema.relations {
    match prev_rel_filters.get(r.name) {
      Some(old_spec) => relations.push({ ..r, filtered: Some(old_spec), })
      None => relations.push(r)
    }
  }
  let temp_schema = @core.Schema::new(
    entities~,
    relations~,
    dictionaries=controller.schema.dictionaries,
    custom_property_types=controller.schema.custom_property_types,
  ) catch {
    err =>
      raise MigrationError::ManifestCorrupted(
        message="Failed to construct previous-predicate evaluation schema: " +
          @debug.to_string(err),
      )
  }
  @storage.ERStorage::new(
    temp_schema,
    controller.dialect(),
    property_types=Some(controller.storage(@kernel.Cap::mint()).property_types),
    ignore_unsupported_index_methods=controller.storage(@kernel.Cap::mint()).ignore_unsupported_index_methods,
  )
}

///|
/// Computes membership enter/leave `RecordMutationEvent`s for added or predicate-changed
/// `FilteredEntity` and `FilteredRelation` views inside `tx` inside the active migration transaction.
async fn recompute_filtered_memberships_in_tx(
  controller : @runtime.Controller,
  tx : &@driver.TransactionConn,
  previous_manifest : MigrationManifest,
  next_manifest : MigrationManifest,
  batch_size~ : Int32 = default_migration_keyset_batch_size,
) -> Array[@storage.RecordMutationEvent] raise MigrationError {
  let events : Array[@storage.RecordMutationEvent] = []
  let prev_entities : Map[String, EntityManifest] = Map([])
  for e in previous_manifest.entities {
    prev_entities.set(e.name, e)
  }
  let prev_relations : Map[String, RelationManifest] = Map([])
  for r in previous_manifest.relations {
    prev_relations.set(r.name, r)
  }

  let mut has_predicate_change = false
  for e in next_manifest.entities {
    if e.filtered_json is Some(nf) {
      match prev_entities.get(e.name) {
        Some(pe) if pe.filtered_json is Some(pf) && pf != nf =>
          has_predicate_change = true
        _ => ()
      }
    }
  }
  for r in next_manifest.relations {
    if r.filtered_json is Some(nf) {
      match prev_relations.get(r.name) {
        Some(pr) if pr.filtered_json is Some(pf) && pf != nf =>
          has_predicate_change = true
        _ => ()
      }
    }
  }

  let old_eval_storage : @storage.ERStorage? = if has_predicate_change {
    Some(build_old_filtered_eval_storage(controller, previous_manifest))
  } else {
    None
  }

  // FilteredEntity membership diffs via Keyset pagination (never pulls unbounded full table)
  for e in next_manifest.entities {
    match e.filtered_json {
      None => ()
      Some(nf) =>
        match prev_entities.get(e.name) {
          None => {
            let mut last_id : String? = None
            while true {
              let matched = fetch_entity_keyset_batch_in_tx(
                controller.storage(@kernel.Cap::mint()),
                tx,
                e.name,
                last_id,
                batch_size,
              )
              if matched.length() == 0 {
                break
              }
              for rec in matched {
                let rid = rec.id().unwrap_or("")
                if rid.length() > 0 {
                  events.push(
                    @storage.RecordMutationEvent::new(
                      kind=@core.MutationEventKind::Create,
                      record_name=e.name,
                      record_id=rid,
                      record=Some(rec),
                      old_record=None,
                      changed_keys=record_populated_keys(rec),
                    ),
                  )
                }
              }
              if matched.length() < batch_size {
                break
              }
              match extract_batch_last_id(matched, false) {
                Some(cid) => last_id = Some(cid)
                None => break
              }
            }
          }
          Some(pe) =>
            match pe.filtered_json {
              None => {
                let mut last_id : String? = None
                while true {
                  let matched = fetch_entity_keyset_batch_in_tx(
                    controller.storage(@kernel.Cap::mint()),
                    tx,
                    e.name,
                    last_id,
                    batch_size,
                  )
                  if matched.length() == 0 {
                    break
                  }
                  for rec in matched {
                    let rid = rec.id().unwrap_or("")
                    if rid.length() > 0 {
                      events.push(
                        @storage.RecordMutationEvent::new(
                          kind=@core.MutationEventKind::Create,
                          record_name=e.name,
                          record_id=rid,
                          record=Some(rec),
                          old_record=None,
                          changed_keys=record_populated_keys(rec),
                        ),
                      )
                    }
                  }
                  if matched.length() < batch_size {
                    break
                  }
                  match extract_batch_last_id(matched, false) {
                    Some(cid) => last_id = Some(cid)
                    None => break
                  }
                }
              }
              Some(pf) if pf != nf => {
                let old_ids : Map[String, Bool] = Map([])
                let new_ids : Map[String, Bool] = Map([])
                match old_eval_storage {
                  Some(os) => {
                    let mut old_cursor : String? = None
                    while true {
                      let page = fetch_entity_keyset_batch_in_tx(
                        os,
                        tx,
                        e.name,
                        old_cursor,
                        batch_size,
                      )
                      if page.length() == 0 {
                        break
                      }
                      for r in page {
                        match r.id() {
                          Some(id) if id.length() > 0 => old_ids.set(id, true)
                          _ => ()
                        }
                      }
                      if page.length() < batch_size {
                        break
                      }
                      match extract_batch_last_id(page, false) {
                        Some(cid) => old_cursor = Some(cid)
                        None => break
                      }
                    }
                  }
                  None => ()
                }
                let mut new_cursor : String? = None
                while true {
                  let page = fetch_entity_keyset_batch_in_tx(
                    controller.storage(@kernel.Cap::mint()),
                    tx,
                    e.name,
                    new_cursor,
                    batch_size,
                  )
                  if page.length() == 0 {
                    break
                  }
                  for rec in page {
                    let rid = rec.id().unwrap_or("")
                    if rid.length() > 0 {
                      new_ids.set(rid, true)
                      if !old_ids.contains(rid) {
                        events.push(
                          @storage.RecordMutationEvent::new(
                            kind=@core.MutationEventKind::Create,
                            record_name=e.name,
                            record_id=rid,
                            record=Some(rec),
                            old_record=None,
                            changed_keys=record_populated_keys(rec),
                          ),
                        )
                      }
                    }
                  }
                  if page.length() < batch_size {
                    break
                  }
                  match extract_batch_last_id(page, false) {
                    Some(cid) => new_cursor = Some(cid)
                    None => break
                  }
                }
                match old_eval_storage {
                  Some(os) => {
                    let mut old_cursor : String? = None
                    while true {
                      let page = fetch_entity_keyset_batch_in_tx(
                        os,
                        tx,
                        e.name,
                        old_cursor,
                        batch_size,
                      )
                      if page.length() == 0 {
                        break
                      }
                      for old_rec in page {
                        let rid = old_rec.id().unwrap_or("")
                        if rid.length() > 0 && !new_ids.contains(rid) {
                          events.push(
                            @storage.RecordMutationEvent::new(
                              kind=@core.MutationEventKind::Delete,
                              record_name=e.name,
                              record_id=rid,
                              record=None,
                              old_record=Some(old_rec),
                              changed_keys=record_populated_keys(old_rec),
                            ),
                          )
                        }
                      }
                      if page.length() < batch_size {
                        break
                      }
                      match extract_batch_last_id(page, false) {
                        Some(cid) => old_cursor = Some(cid)
                        None => break
                      }
                    }
                  }
                  None => ()
                }
              }
              Some(_) => ()
            }
        }
    }
  }

  // FilteredRelation membership diffs
  for r in next_manifest.relations {
    match r.filtered_json {
      None => ()
      Some(nf) =>
        match prev_relations.get(r.name) {
          None => {
            let matched = controller
              .storage(@kernel.Cap::mint())
              .find_relations_in_tx(tx, r.name) catch {
                err => raise MigrationError::Storage(err)
              }
            for rec in matched {
              let lid = canonical_relation_link_id(rec)
              if lid.length() > 0 {
                events.push(
                  @storage.RecordMutationEvent::new(
                    kind=@core.MutationEventKind::Create,
                    record_name=r.name,
                    record_id=lid,
                    record=Some(rec),
                    old_record=None,
                    changed_keys=record_populated_keys(rec),
                  ),
                )
              }
            }
          }
          Some(pr) =>
            match pr.filtered_json {
              None => {
                let matched = controller
                  .storage(@kernel.Cap::mint())
                  .find_relations_in_tx(tx, r.name) catch {
                    err => raise MigrationError::Storage(err)
                  }
                for rec in matched {
                  let lid = canonical_relation_link_id(rec)
                  if lid.length() > 0 {
                    events.push(
                      @storage.RecordMutationEvent::new(
                        kind=@core.MutationEventKind::Create,
                        record_name=r.name,
                        record_id=lid,
                        record=Some(rec),
                        old_record=None,
                        changed_keys=record_populated_keys(rec),
                      ),
                    )
                  }
                }
              }
              Some(pf) if pf != nf => {
                let new_matched = controller
                  .storage(@kernel.Cap::mint())
                  .find_relations_in_tx(tx, r.name) catch {
                    err => raise MigrationError::Storage(err)
                  }
                let old_matched = match old_eval_storage {
                  Some(os) =>
                    os.find_relations_in_tx(tx, r.name) catch {
                      err => raise MigrationError::Storage(err)
                    }
                  None => []
                }
                let old_ids : Map[String, Bool] = Map([])
                for rec in old_matched {
                  let lid = canonical_relation_link_id(rec)
                  if lid.length() > 0 {
                    old_ids.set(lid, true)
                  }
                }
                let new_ids : Map[String, Bool] = Map([])
                for rec in new_matched {
                  let lid = canonical_relation_link_id(rec)
                  if lid.length() > 0 {
                    new_ids.set(lid, true)
                  }
                }
                for rec in new_matched {
                  let lid = canonical_relation_link_id(rec)
                  if lid.length() > 0 && !old_ids.contains(lid) {
                    events.push(
                      @storage.RecordMutationEvent::new(
                        kind=@core.MutationEventKind::Create,
                        record_name=r.name,
                        record_id=lid,
                        record=Some(rec),
                        old_record=None,
                        changed_keys=record_populated_keys(rec),
                      ),
                    )
                  }
                }
                for old_rec in old_matched {
                  let lid = canonical_relation_link_id(old_rec)
                  if lid.length() > 0 && !new_ids.contains(lid) {
                    events.push(
                      @storage.RecordMutationEvent::new(
                        kind=@core.MutationEventKind::Delete,
                        record_name=r.name,
                        record_id=lid,
                        record=None,
                        old_record=Some(old_rec),
                        changed_keys=record_populated_keys(old_rec),
                      ),
                    )
                  }
                }
              }
              Some(_) => ()
            }
        }
    }
  }

  events
}

///|
async fn query_record_count_in_tx(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  record_name : String,
) -> Int32 raise MigrationError {
  let tm = storage.table_map
  if tm.is_relation_or_relation_view(record_name) {
    let merged_input_opt = tm.get_merged_relation_input(record_name)
    let is_complex_view = tm.get_view(record_name) is Some(_) &&
      merged_input_opt is None
    if !is_complex_view {
      let base_rel = tm.resolve_base_relation_name(record_name)
      match tm.get_relation(base_rel) {
        Some(rel) =>
          match rel.layout {
            @storage.RelationLayout::JoinTable(table_name~, ..) => {
              let d = tx.dialect()
              let params : Array[@driver.SqlValue] = []
              let where_sql = match merged_input_opt {
                Some(mi) => {
                  params.push(@driver.SqlValue::Text(mi.discriminator_value))
                  " WHERE " +
                  d.quote_identifier(@storage.merged_type_column_name) +
                  " = " +
                  d.placeholder(1)
                }
                None => ""
              }
              let sql = "SELECT COUNT(*) AS cnt FROM " +
                d.quote_identifier(table_name) +
                where_sql
              let rows = tx.query(sql, params) catch {
                err => raise MigrationError::Driver(err)
              }
              if rows.length() > 0 {
                match rows[0].get_at(0) {
                  Some(v) => return sql_value_to_int32(v)
                  None => return 0
                }
              }
              return 0
            }
            @storage.RelationLayout::InlineForeignKey(
              host_entity~,
              fk_property~,
              ..
            ) => {
              let cnt = storage.count_in_tx(
                tx,
                host_entity,
                match_exp=@storage.MatchExp::IsNotNull(fk_property),
              ) catch {
                err => raise MigrationError::Storage(err)
              }
              return cnt.to_int()
            }
          }
        None => ()
      }
    }
    let links = storage.find_relations_in_tx(tx, record_name) catch {
      err => raise MigrationError::Storage(err)
    }
    links.length()
  } else {
    let cnt = storage.count_in_tx(tx, record_name) catch {
      err => raise MigrationError::Storage(err)
    }
    cnt.to_int()
  }
}

///|
async fn query_host_and_non_null_counts_in_tx(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  rec_name : String,
  props : Array[String],
) -> (Int32, Int32) raise MigrationError {
  let host_cnt = query_record_count_in_tx(storage, tx, rec_name)
  if props.length() == 0 {
    return (host_cnt, 0)
  }
  let tm = storage.table_map
  if !tm.is_relation_or_relation_view(rec_name) {
    let mut match_exp = @storage.MatchExp::IsNotNull(props[0])
    for i = 1; i < props.length(); i = i + 1 {
      match_exp = @storage.MatchExp::Or(
        match_exp,
        @storage.MatchExp::IsNotNull(props[i]),
      )
    }
    let nn = storage.count_in_tx(tx, rec_name, match_exp~) catch {
      err => raise MigrationError::Storage(err)
    }
    return (host_cnt, nn.to_int())
  }
  // Relation non-null count via SQL COUNT(*) for base JoinTable / MergedRelationInput
  let merged_input_opt = tm.get_merged_relation_input(rec_name)
  let is_complex_view = tm.get_view(rec_name) is Some(_) &&
    merged_input_opt is None
  if !is_complex_view {
    let base_rel = tm.resolve_base_relation_name(rec_name)
    match tm.get_relation(base_rel) {
      Some(rel) =>
        match rel.layout {
          @storage.RelationLayout::JoinTable(table_name~, ..) => {
            let d = tx.dialect()
            let nn_clauses : Array[String] = []
            for p in props {
              let col = match rel.column_by_property.get(p) {
                Some(cm) => cm.column_name
                None => p
              }
              nn_clauses.push(d.quote_identifier(col) + " IS NOT NULL")
            }
            let params : Array[@driver.SqlValue] = []
            let conds : Array[String] = ["(" + nn_clauses.join(" OR ") + ")"]
            match merged_input_opt {
              Some(mi) => {
                params.push(@driver.SqlValue::Text(mi.discriminator_value))
                conds.push(
                  d.quote_identifier(@storage.merged_type_column_name) +
                  " = " +
                  d.placeholder(1),
                )
              }
              None => ()
            }
            let sql = "SELECT COUNT(*) AS cnt FROM " +
              d.quote_identifier(table_name) +
              " WHERE " +
              conds.join(" AND ")
            let rows = tx.query(sql, params) catch {
              err => raise MigrationError::Driver(err)
            }
            let nn = if rows.length() > 0 {
              match rows[0].get_at(0) {
                Some(v) => sql_value_to_int32(v)
                None => 0
              }
            } else {
              0
            }
            return (host_cnt, nn)
          }
          _ => ()
        }
      None => ()
    }
  }
  let rows = storage.find_relations_in_tx(tx, rec_name) catch {
    err => raise MigrationError::Storage(err)
  }
  let mut nn : Int32 = 0
  for r in rows {
    let mut any_nn = false
    for p in props {
      match r.get(p) {
        Some(v) if !v.is_null() => {
          any_nn = true
          break
        }
        _ => ()
      }
    }
    if any_nn {
      nn = nn + 1
    }
  }
  (rows.length(), nn)
}

///|
fn split_properties_data_context(
  data_context : String,
) -> (String, Array[String]) {
  let body = if data_context.has_prefix("properties:") {
    data_context[11:].to_owned()
  } else {
    data_context
  }
  let chars = body.to_array()
  let mut colon : Int32 = -1
  for i = 0; i < chars.length(); i = i + 1 {
    if chars[i] == ':' {
      colon = i
      break
    }
  }
  if colon > 0 && colon + 1 < chars.length() {
    let rec = body[:colon].to_owned()
    let props_csv = body[colon + 1:].to_owned()
    let props : Array[String] = []
    for part in props_csv.split(",") {
      let p = part.trim().to_owned()
      if p.length() > 0 && !props.contains(p) {
        props.push(p)
      }
    }
    (rec, props)
  } else {
    (body, [])
  }
}

///|
fn manifest_data_context_for_target(
  target : @runtime.ComputationTarget,
) -> String {
  match target {
    @runtime.ComputationTarget::Properties(record~, properties~) => {
      let uniq = sorted_strings(properties)
      let dedup : Array[String] = []
      for p in uniq {
        if !dedup.contains(p) {
          dedup.push(p)
        }
      }
      "properties:" + record + ":" + dedup.join(",")
    }
    _ => target.source_key()
  }
}

///|
/// Re-verifies inside `tx` that all approved `ComputationTakeover` counts still match the
/// live database before discarding old fact values or records.
async fn assert_computation_takeover_in_tx(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  previous_manifest : MigrationManifest,
  next_manifest : MigrationManifest,
  approved_diff : MigrationDiff,
) -> Unit raise MigrationError {
  for dec in approved_diff.decisions {
    match dec {
      MigrationDecision::ComputationTakeover(
        data_context~,
        computation_id~,
        target_type~,
        expected_existing_count~,
        expected_host_count~,
        ..
      ) =>
        match target_type {
          TakeoverTargetType::Property => {
            let path = if data_context.has_prefix("property:") {
              data_context[9:].to_owned()
            } else {
              data_context
            }
            let (rec_name, prop_name) = split_last_dot_pair(path)
            let (host_cnt, non_null_cnt) = query_host_and_non_null_counts_in_tx(
              storage,
              tx,
              rec_name,
              [prop_name],
            )
            if non_null_cnt != expected_existing_count {
              raise MigrationError::InvalidApprovedDiff(
                message="Computation takeover live non-null count drifted for " +
                  data_context +
                  " (expected " +
                  expected_existing_count.to_string() +
                  ", live " +
                  non_null_cnt.to_string() +
                  ")",
              )
            }
            match expected_host_count {
              Some(ehc) if ehc != host_cnt =>
                raise MigrationError::InvalidApprovedDiff(
                  message="Computation takeover live host count drifted for " +
                    data_context +
                    " (expected " +
                    ehc.to_string() +
                    ", live " +
                    host_cnt.to_string() +
                    ")",
                )
              _ => ()
            }
          }
          TakeoverTargetType::Properties => {
            let (rec_name, target_props) = match
              find_computation_manifest(next_manifest, computation_id) {
              Some(c) => (c.target_record, c.target_properties.copy())
              None => split_properties_data_context(data_context)
            }
            let prev_fact_props : Array[String] = []
            for p in target_props {
              match lookup_property_manifest(previous_manifest, rec_name, p) {
                Some(pp) if !pp.computed =>
                  if !prev_fact_props.contains(p) {
                    prev_fact_props.push(p)
                  }
                _ => ()
              }
            }
            let (host_cnt, non_null_cnt) = query_host_and_non_null_counts_in_tx(
              storage, tx, rec_name, prev_fact_props,
            )
            if non_null_cnt != expected_existing_count {
              raise MigrationError::InvalidApprovedDiff(
                message="Computation takeover live non-null count drifted for " +
                  data_context +
                  " (expected " +
                  expected_existing_count.to_string() +
                  ", live " +
                  non_null_cnt.to_string() +
                  ")",
              )
            }
            match expected_host_count {
              Some(ehc) if ehc != host_cnt =>
                raise MigrationError::InvalidApprovedDiff(
                  message="Computation takeover live host count drifted for " +
                    data_context +
                    " (expected " +
                    ehc.to_string() +
                    ", live " +
                    host_cnt.to_string() +
                    ")",
                )
              _ => ()
            }
          }
          TakeoverTargetType::Entity => {
            let rec_name = if data_context.has_prefix("entity:") {
              data_context[7:].to_owned()
            } else {
              data_context
            }
            let live_cnt = query_record_count_in_tx(storage, tx, rec_name)
            if live_cnt != expected_existing_count {
              raise MigrationError::InvalidApprovedDiff(
                message="Computation takeover live entity count drifted for " +
                  data_context +
                  " (expected " +
                  expected_existing_count.to_string() +
                  ", live " +
                  live_cnt.to_string() +
                  ")",
              )
            }
          }
          TakeoverTargetType::Relation => {
            let rec_name = if data_context.has_prefix("relation:") {
              data_context[9:].to_owned()
            } else {
              data_context
            }
            let live_cnt = query_record_count_in_tx(storage, tx, rec_name)
            if live_cnt != expected_existing_count {
              raise MigrationError::InvalidApprovedDiff(
                message="Computation takeover live relation count drifted for " +
                  data_context +
                  " (expected " +
                  expected_existing_count.to_string() +
                  ", live " +
                  live_cnt.to_string() +
                  ")",
              )
            }
          }
        }
      _ => ()
    }
  }
}

///|
fn split_last_dot_pair(path : String) -> (String, String) {
  let chars = path.to_array()
  let mut dot = -1
  for i = 0; i < chars.length(); i = i + 1 {
    if chars[i] == '.' {
      dot = i
    }
  }
  if dot > 0 && dot + 1 < chars.length() {
    (path[:dot].to_owned(), path[dot + 1:].to_owned())
  } else {
    (path, "")
  }
}

///|
fn find_schema_computation_binding(
  schema : @core.Schema,
  target : @runtime.ComputationTarget,
) -> @core.ComputationBinding? {
  let want_key = target.source_key()
  for b in schema.resolved_bindings() {
    let bt : @runtime.ComputationTarget = match b.target {
      @core.BindingTarget::Global(name) =>
        @runtime.ComputationTarget::Global(name)
      @core.BindingTarget::Entity(name) =>
        @runtime.ComputationTarget::Entity(name)
      @core.BindingTarget::Relation(name) =>
        @runtime.ComputationTarget::Relation(name)
      @core.BindingTarget::Property(record~, property~) =>
        @runtime.ComputationTarget::Property(entity=record, property~)
      @core.BindingTarget::Properties(record~, properties~) =>
        @runtime.ComputationTarget::Properties(
          record~,
          properties=properties.copy(),
        )
    }
    if bt.source_key() == want_key {
      return Some(b)
    }
  }
  None
}

///|
fn find_schema_computation_spec(
  schema : @core.Schema,
  target : @runtime.ComputationTarget,
) -> @core.ComputationSpec? {
  let want_key = target.source_key()
  for b in schema.resolved_bindings() {
    let bt : @runtime.ComputationTarget = match b.target {
      @core.BindingTarget::Global(name) =>
        @runtime.ComputationTarget::Global(name)
      @core.BindingTarget::Entity(name) =>
        @runtime.ComputationTarget::Entity(name)
      @core.BindingTarget::Relation(name) =>
        @runtime.ComputationTarget::Relation(name)
      @core.BindingTarget::Property(record~, property~) =>
        @runtime.ComputationTarget::Property(entity=record, property~)
      @core.BindingTarget::Properties(record~, properties~) =>
        @runtime.ComputationTarget::Properties(
          record~,
          properties=properties.copy(),
        )
    }
    if bt.source_key() == want_key {
      return Some(b.spec)
    }
  }
  match target {
    @runtime.ComputationTarget::Global(name) =>
      for d in schema.dictionaries {
        if d.name == name {
          return d.computation
        }
      }
    @runtime.ComputationTarget::Entity(name) =>
      for e in schema.entities {
        if e.name == name {
          return e.computation
        }
      }
    @runtime.ComputationTarget::Relation(name) =>
      for r in schema.relations {
        if r.name == name {
          return r.computation
        }
      }
    @runtime.ComputationTarget::Property(entity~, property~) => {
      for e in schema.entities {
        if e.name == entity {
          for p in e.declared_properties() {
            if p.name == property {
              return p.computation
            }
          }
        }
      }
      for r in schema.relations {
        if r.name == entity {
          for p in r.declared_properties() {
            if p.name == property {
              return p.computation
            }
          }
        }
      }
    }
    @runtime.ComputationTarget::Properties(..) => ()
  }
  None
}

///|
fn computation_target_from_manifest(
  c : ComputationManifest,
) -> @runtime.ComputationTarget {
  match c.target_kind {
    "global" => @runtime.ComputationTarget::Global(c.target_record)
    "entity" => @runtime.ComputationTarget::Entity(c.target_record)
    "relation" => @runtime.ComputationTarget::Relation(c.target_record)
    "property" =>
      @runtime.ComputationTarget::Property(
        entity=c.target_record,
        property=c.target_property.unwrap_or(""),
      )
    "properties" =>
      @runtime.ComputationTarget::Properties(
        record=c.target_record,
        properties=c.target_properties.copy(),
      )
    _ => @runtime.ComputationTarget::Global(c.target_record)
  }
}

///|
/// Extracts the resolved physical async task table name from a `ComputationManifest`'s
/// canonical `spec_json` (`spec_json.args.async_config.task_table_name`), if present.
fn extract_manifest_async_task_table(c : ComputationManifest) -> String? {
  if !c.is_async {
    return None
  }
  match c.spec_json {
    Object(spec_obj) =>
      match spec_obj.get("args") {
        Some(Object(args_obj)) =>
          match args_obj.get("async_config") {
            Some(Object(ac_obj)) =>
              match ac_obj.get("task_table_name") {
                Some(String(tbl)) if tbl.length() > 0 => Some(tbl)
                _ => None
              }
            _ => None
          }
        _ => None
      }
    _ => None
  }
}

///|
/// Physically invalidates unapplied (`pending`/`success`) rows in `task_table` directly inside
/// the active migration transaction `tx` (never opening a nested transaction),
/// deduplicated per table via `invalidated_tables`.
async fn invalidate_async_task_table_by_name_in_tx(
  tx : &@driver.TransactionConn,
  task_table : String,
  catalog : DatabaseCatalog,
  invalidated_tables : Map[String, Bool],
) -> Int64 raise MigrationError {
  if invalidated_tables.contains(task_table) ||
    !catalog.tables.contains(task_table) {
    return 0L
  }
  invalidated_tables.set(task_table, true)
  let d = tx.dialect()
  let sql = "DELETE FROM " +
    d.quote_identifier(task_table) +
    " WHERE " +
    d.quote_identifier("status") +
    " IN ('pending', 'success')"
  let res = tx.execute(sql, []) catch {
    err => raise MigrationError::Driver(err)
  }
  res.rows_affected
}

///|
/// Physically invalidates unapplied (`pending`/`success`) async tasks directly inside the
/// active migration transaction `tx` using `@async_computations.resolve_task_table_name`
/// and live catalog existence (never opening a nested transaction).
async fn invalidate_async_tasks_for_target_in_tx(
  schema : @core.Schema,
  tx : &@driver.TransactionConn,
  target : @runtime.ComputationTarget,
  catalog : DatabaseCatalog,
  invalidated_tables : Map[String, Bool],
) -> Int64 raise MigrationError {
  let ac = match find_schema_computation_spec(schema, target) {
    Some(spec) =>
      match spec.async_config() {
        Some(cfg) => cfg
        None => return 0L
      }
    None => return 0L
  }
  let task_table = @async_computations.resolve_task_table_name(target, ac)
  invalidate_async_task_table_by_name_in_tx(
    tx, task_table, catalog, invalidated_tables,
  )
}

///|
/// Invalidates old unapplied (`pending`/`success`) tasks for every v1 async computation that
/// was removed, switched to synchronous, or moved to a different `task_record_name` in v2.
/// Runs even when `rebuild_plan` is empty (e.g., async computation removal).
async fn invalidate_retired_async_task_tables_in_tx(
  tx : &@driver.TransactionConn,
  previous_manifest : MigrationManifest,
  next_manifest : MigrationManifest,
  catalog : DatabaseCatalog,
  invalidated_tables : Map[String, Bool],
) -> Int64 raise MigrationError {
  let next_by_ctx : Map[String, ComputationManifest] = Map([])
  for c in next_manifest.computations {
    next_by_ctx.set(c.data_context, c)
  }
  let mut total : Int64 = 0L
  for prev_c in previous_manifest.computations {
    if !prev_c.is_async {
      continue
    }
    let old_tbl = match extract_manifest_async_task_table(prev_c) {
      Some(t) => t
      None => continue
    }
    let should_invalidate = match next_by_ctx.get(prev_c.data_context) {
      None => true
      Some(next_c) =>
        if !next_c.is_async {
          true
        } else {
          extract_manifest_async_task_table(next_c) != Some(old_tbl)
        }
    }
    if should_invalidate {
      total = total +
        invalidate_async_task_table_by_name_in_tx(
          tx, old_tbl, catalog, invalidated_tables,
        )
    }
  }
  total
}

///|
/// Escapes SQL `LIKE` wildcard characters (`\`, `%`, `_`) using `\` as the ESCAPE character
/// so prefix cleanup in `_RealDictionary_` never matches unrelated computation IDs.
fn escape_sql_like_literal(raw : String) -> String {
  let buf = StringBuilder()
  for c in raw.to_array() {
    if c == '\\' || c == '%' || c == '_' {
      buf.write_char('\\')
    }
    buf.write_char(c)
  }
  buf.to_string()
}

///|
/// Clears stale internal aggregation/realtime cache rows in `_RealDictionary_` for `handle_id`
/// before full recomputation (never touches `__axiom_sm__`, `__axiom_seq__`, or `__axiom_tf__`
/// unless `clear_transform_state` is explicitly requested for entity/relation takeover).
async fn clear_computation_internal_cache_in_tx(
  tx : &@driver.TransactionConn,
  handle_id : String,
  clear_transform_state~ : Bool = false,
) -> Unit raise MigrationError {
  let d = tx.dialect()
  let qdict = d.quote_identifier(@storage.real_dictionary_table_name)
  let qkey = d.quote_identifier("key")
  let prefixes : Array[String] = [
    "__axiom_agg_item__:" + handle_id + ":",
    "__axiom_sum__:" + handle_id + ":",
    "__axiom_avg__:" + handle_id + ":",
    "__axiom_bool__:" + handle_id + ":",
    "__axiom_rt__:" + handle_id + ":",
    "__axiom_ext__:" + handle_id + ":",
    "__axiom_kp_key__:" + handle_id + ":",
    "__axiom_kp_src__:" + handle_id + ":",
  ]
  if clear_transform_state {
    prefixes.push("__axiom_tf__:" + handle_id + ":")
  }
  for pfx in prefixes {
    let escaped_pat = escape_sql_like_literal(pfx) + "%"
    let sql = "DELETE FROM " +
      qdict +
      " WHERE " +
      qkey +
      " LIKE " +
      d.placeholder(1) +
      " ESCAPE '\\'"
    let _ = tx.execute(sql, [@driver.SqlValue::Text(escaped_pat)]) catch {
      err => raise MigrationError::Driver(err)
    }
  }
  if clear_transform_state {
    let idx_key = "__axiom_tf_idx__:" + handle_id
    let sql = "DELETE FROM " +
      qdict +
      " WHERE " +
      qkey +
      " = " +
      d.placeholder(1)
    let _ = tx.execute(sql, [@driver.SqlValue::Text(idx_key)]) catch {
      err => raise MigrationError::Driver(err)
    }
  }
}

///|
fn is_migration_hard_deletion_truthy(val : @driver.SqlValue) -> Bool {
  match val {
    @driver.SqlValue::Bool(true) => true
    @driver.SqlValue::Int(n) => n != 0L
    _ => false
  }
}

///|
fn strip_property_from_record(
  rec : @storage.Record,
  prop_name : String,
) -> @storage.Record {
  let fields : Map[String, @driver.SqlValue] = Map([])
  rec.fields.each(fn(k, v) { if k != prop_name { fields.set(k, v) } })
  @storage.Record::new(fields~, relations=rec.relations)
}

///|
fn strip_properties_from_record(
  rec : @storage.Record,
  prop_names : Array[String],
) -> @storage.Record {
  let fields : Map[String, @driver.SqlValue] = Map([])
  rec.fields.each(fn(k, v) { if !prop_names.contains(k) { fields.set(k, v) } })
  @storage.Record::new(fields~, relations=rec.relations)
}

///|
fn lookup_declared_schema_property(
  schema : @core.Schema,
  record_name : String,
  prop_name : String,
) -> @core.Property? {
  for e in schema.entities {
    if e.name == record_name {
      for p in e.declared_properties() {
        if p.name == prop_name {
          return Some(p)
        }
      }
    }
  }
  for r in schema.relations {
    if r.name == record_name {
      for p in r.declared_properties() {
        if p.name == prop_name {
          return Some(p)
        }
      }
    }
  }
  None
}

///|
fn resolve_host_table_and_columns(
  storage : @storage.ERStorage,
  host_record : String,
) -> (String, Map[String, @storage.ColumnMapping])? {
  let tm = storage.table_map
  if tm.is_relation_or_relation_view(host_record) {
    let base_rel = tm.resolve_base_relation_name(host_record)
    match tm.get_relation(base_rel) {
      Some(rm) =>
        match rm.layout {
          @storage.RelationLayout::JoinTable(table_name~, ..) =>
            Some((table_name, rm.column_by_property))
          @storage.RelationLayout::InlineForeignKey(host_entity~, ..) =>
            match tm.get_entity(host_entity) {
              Some(em) => Some((em.table_name, em.column_by_property))
              None => None
            }
        }
      None => None
    }
  } else {
    let base_ent = tm.resolve_base_entity_name(host_record)
    match tm.get_entity(base_ent) {
      Some(em) => Some((em.table_name, em.column_by_property))
      None => None
    }
  }
}

///|
/// Extracts the raw SQL boolean expression `<expr>` from a `CONSTRAINT "<name>" CHECK (<expr>)`
/// clause compiled by `@storage.compile_check_constraint_ddl` (zero duplicated expression compiler).
fn extract_check_expr_from_ddl(
  ddl : String,
  physical_name : String,
  schema_dialect : @storage.SchemaDialect,
) -> String? {
  let prefix = "CONSTRAINT " +
    schema_dialect.quote_identifier(physical_name) +
    " CHECK ("
  if ddl.has_prefix(prefix) &&
    ddl.has_suffix(")") &&
    ddl.length() > prefix.length() + 1 {
    Some(ddl[prefix.length():ddl.length() - 1].to_owned())
  } else {
    None
  }
}

///|
fn describe_sql_value_for_error(val : @driver.SqlValue?) -> String {
  match val {
    None | Some(@driver.SqlValue::Null) => "NULL"
    Some(@driver.SqlValue::Text(s)) => s
    Some(@driver.SqlValue::Int(i)) => i.to_string()
    Some(@driver.SqlValue::Float(f)) => f.to_string()
    Some(@driver.SqlValue::Bool(b)) => b.to_string()
    Some(@driver.SqlValue::Decimal(d)) => d.to_string()
    Some(@driver.SqlValue::Bytes(bs)) =>
      "bytes(" + bs.length().to_string() + ")"
  }
}

///|
/// Validates all `CheckConstraint`s declared on `host_record`'s physical table inside `tx`
/// by compiling each check expression via `@storage.compile_check_constraint_ddl` and querying
/// `SELECT COUNT(*) FROM "<table>" WHERE NOT (<expr>)`.
async fn validate_takeover_preserve_check_constraints_in_tx(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  data_context : String,
  host_record : String,
) -> Unit raise MigrationError {
  let (table_name, col_by_prop) = match
    resolve_host_table_and_columns(storage, host_record) {
    Some(pair) => pair
    None => return
  }
  let d = tx.dialect()
  for mc in storage.table_map.managed_constraints() {
    if mc.table_name != table_name ||
      mc.kind != @storage.ManagedConstraintKind::Check {
      continue
    }
    let expr = match mc.check_expr {
      Some(e) => e
      None => continue
    }
    let ddl = @storage.compile_check_constraint_ddl(
      storage.schema_dialect,
      mc.physical_name,
      mc.record_name,
      expr,
      col_by_prop,
    ) catch {
      err => raise MigrationError::Storage(err)
    }
    let check_sql = match
      extract_check_expr_from_ddl(ddl, mc.physical_name, storage.schema_dialect) {
      Some(s) => s
      None =>
        raise MigrationError::InvalidApprovedDiff(
          message="Unable to extract CheckConstraint SQL expression for '" +
            mc.constraint_name +
            "' on '" +
            table_name +
            "'",
        )
    }
    let sql = "SELECT COUNT(*) AS cnt FROM " +
      d.quote_identifier(table_name) +
      " WHERE NOT (" +
      check_sql +
      ")"
    let rows = tx.query(sql, []) catch {
      err => raise MigrationError::Driver(err)
    }
    let viol_cnt = if rows.length() > 0 {
      match rows[0].get("cnt") {
        Some(v) => sql_value_to_int32(v)
        None => 0
      }
    } else {
      0
    }
    if viol_cnt > 0 {
      raise MigrationError::InvalidApprovedDiff(
        message="Computation takeover (takeover-preserve-existing) for '" +
          data_context +
          "' rejected: CheckConstraint '" +
          mc.constraint_name +
          "' (" +
          mc.physical_name +
          ") on '" +
          table_name +
          "' has " +
          viol_cnt.to_string() +
          " violating row(s)",
      )
    }
  }
}

///|
/// Pre-Phase-1 `CheckConstraint` guard for `TakeoverPreserveExisting` tables that do NOT
/// undergo a type-changing column promotion, ensuring SQLite fails fast with the exact same
/// structured `InvalidApprovedDiff` error via `@storage.compile_check_constraint_ddl` +
/// `WHERE NOT (<expr>)` before any SQLite shadow-table rebuild runs (Phase 2 still re-verifies
/// inside `SERIALIZABLE` tx to close any TOCTOU gap).
async fn validate_takeover_preserve_checks_before_phase1(
  controller : @runtime.Controller,
  schema_plan : MigrationSchemaPlan,
  pre_catalog : DatabaseCatalog,
  next_manifest : MigrationManifest,
  approved_diff : MigrationDiff,
) -> Unit raise MigrationError {
  let type_changing_tables : Map[String, Bool] = Map([])
  for op in schema_plan.column_promotions {
    if op.evolution_kind.changes_type() {
      type_changing_tables.set(op.table_name, true)
    }
  }
  let driver = controller.driver(@kernel.Cap::mint())
  let d = driver.dialect()
  for dec in approved_diff.decisions {
    match dec {
      MigrationDecision::ComputationTakeover(
        data_context~,
        computation_id~,
        target_type~,
        old_data_strategy~,
        ..
      ) if is_property_takeover_target(target_type) &&
        TakeoverStrategy::parse(old_data_strategy) ==
        Some(TakeoverStrategy::TakeoverPreserveExisting) => {
        let host_record = match
          find_computation_manifest(next_manifest, computation_id) {
          Some(c) => c.target_record
          None =>
            match target_type {
              TakeoverTargetType::Property => {
                let path = if data_context.has_prefix("property:") {
                  data_context[9:].to_owned()
                } else {
                  data_context
                }
                split_last_dot_pair(path).0
              }
              TakeoverTargetType::Properties =>
                split_properties_data_context(data_context).0
              _ => continue
            }
        }
        let (table_name, col_by_prop) = match
          resolve_host_table_and_columns(
            controller.storage(@kernel.Cap::mint()),
            host_record,
          ) {
          Some(pair) => pair
          None => continue
        }
        if type_changing_tables.contains(table_name) {
          continue
        }
        let pre_tbl = match pre_catalog.tables.get(table_name) {
          Some(t) => t
          None => continue
        }
        for
          mc in controller.storage(@kernel.Cap::mint()).table_map.managed_constraints() {
          if mc.table_name != table_name ||
            mc.kind != @storage.ManagedConstraintKind::Check {
            continue
          }
          let expr = match mc.check_expr {
            Some(e) => e
            None => continue
          }
          // Skip pre-Phase-1 check if the CheckConstraint references a brand-new column
          // not yet present in `pre_catalog` (Phase 2 re-validates after ADD COLUMN).
          let mut all_cols_exist = true
          for ref_prop in expr.referenced_columns() {
            let col_name = match col_by_prop.get(ref_prop) {
              Some(cm) => cm.column_name
              None => ref_prop
            }
            if !pre_tbl.columns.contains(col_name) {
              all_cols_exist = false
              break
            }
          }
          if !all_cols_exist {
            continue
          }
          let ddl = @storage.compile_check_constraint_ddl(
            controller.storage(@kernel.Cap::mint()).schema_dialect,
            mc.physical_name,
            mc.record_name,
            expr,
            col_by_prop,
          ) catch {
            err => raise MigrationError::Storage(err)
          }
          let check_sql = match
            extract_check_expr_from_ddl(
              ddl,
              mc.physical_name,
              controller.storage(@kernel.Cap::mint()).schema_dialect,
            ) {
            Some(s) => s
            None => continue
          }
          let sql = "SELECT COUNT(*) AS cnt FROM " +
            d.quote_identifier(table_name) +
            " WHERE NOT (" +
            check_sql +
            ")"
          let rows = driver.query(sql, []) catch {
            err => raise MigrationError::Driver(err)
          }
          let viol_cnt = if rows.length() > 0 {
            match rows[0].get("cnt") {
              Some(v) => sql_value_to_int32(v)
              None => 0
            }
          } else {
            0
          }
          if viol_cnt > 0 {
            raise MigrationError::InvalidApprovedDiff(
              message="Computation takeover (takeover-preserve-existing) for '" +
                data_context +
                "' rejected: CheckConstraint '" +
                mc.constraint_name +
                "' (" +
                mc.physical_name +
                ") on '" +
                table_name +
                "' has " +
                viol_cnt.to_string() +
                " violating row(s)",
            )
          }
        }
      }
      _ => ()
    }
  }
}

///|
/// Executes all `TakeoverPreserveExisting` validations, `StateMachine` `__axiom_sm__`
/// synchronization, and internal cache invalidation atomically inside `tx`:
/// 1. Non-null columns (`nullable == false`) & `NonNullConstraint` have zero `NULL` values;
/// 2. `StateMachine` / `RecordStateMachine` state values all belong to declared `states`
///    (syncing `__axiom_sm__` for `StateMachine`, and validating non-null non-negative integer
///    legality of `version_property` / `fence_property` for `RecordStateMachine`);
/// 3. All `CheckConstraint`s on the host table have zero rows matching `WHERE NOT (<expr>)`
///    compiled via `@storage.compile_check_constraint_ddl`;
/// 4. Clears stale `_RealDictionary_` internal aggregation/extremum/projection caches for `handle_id`.
async fn validate_and_sync_takeover_preserve_existing_in_tx(
  controller : @runtime.Controller,
  tx : &@driver.TransactionConn,
  item : ComputationRebuildItem,
  target : @runtime.ComputationTarget,
  handle_id : String,
  schema_spec_opt : @core.ComputationSpec?,
  batch_size~ : Int32 = default_migration_keyset_batch_size,
) -> Unit raise MigrationError {
  let (host_record, governed_props) : (String, Array[String]) = match target {
    @runtime.ComputationTarget::Property(entity~, property~) =>
      (entity, [property])
    @runtime.ComputationTarget::Properties(record~, properties~) =>
      (record, properties.copy())
    _ => return
  }
  match schema_spec_opt {
    Some(@core.ComputationSpec::RecordStateMachine(rsm)) =>
      for p in rsm.all_owned_properties() {
        if !governed_props.contains(p) {
          governed_props.push(p)
        }
      }
    _ => ()
  }

  let (table_name, col_by_prop) = match
    resolve_host_table_and_columns(
      controller.storage(@kernel.Cap::mint()),
      host_record,
    ) {
    Some(pair) => pair
    None =>
      raise MigrationError::InvalidApprovedDiff(
        message="Computation takeover (takeover-preserve-existing) for '" +
          item.data_context +
          "' could not resolve physical table for host '" +
          host_record +
          "'",
      )
  }
  let d = tx.dialect()

  // 1. Non-null column & NonNullConstraint validation
  let non_null_constrained : Map[String, Bool] = Map([])
  for
    mc in controller.storage(@kernel.Cap::mint()).table_map.managed_constraints() {
    if mc.table_name == table_name &&
      mc.kind == @storage.ManagedConstraintKind::NonNull {
      for p in mc.properties {
        non_null_constrained.set(p, true)
      }
    }
  }
  for prop_name in governed_props {
    let declared_non_null = match
      lookup_declared_schema_property(controller.schema, host_record, prop_name) {
      Some(p) => !p.nullable
      None => false
    }
    if declared_non_null || non_null_constrained.contains(prop_name) {
      let col_name = match col_by_prop.get(prop_name) {
        Some(cm) => cm.column_name
        None => prop_name
      }
      let sql = "SELECT COUNT(*) AS cnt FROM " +
        d.quote_identifier(table_name) +
        " WHERE " +
        d.quote_identifier(col_name) +
        " IS NULL"
      let rows = tx.query(sql, []) catch {
        err => raise MigrationError::Driver(err)
      }
      let null_cnt = if rows.length() > 0 {
        match rows[0].get("cnt") {
          Some(v) => sql_value_to_int32(v)
          None => 0
        }
      } else {
        0
      }
      if null_cnt > 0 {
        raise MigrationError::InvalidApprovedDiff(
          message="Computation takeover (takeover-preserve-existing) for '" +
            item.data_context +
            "' rejected: non-null property '" +
            host_record +
            "." +
            prop_name +
            "' has " +
            null_cnt.to_string() +
            " NULL row(s)",
        )
      }
    }
  }

  // 2. StateMachine / RecordStateMachine state legality, __axiom_sm__ sync, and version/fence checks
  match schema_spec_opt {
    Some(@core.ComputationSpec::StateMachine(sm_spec)) => {
      let allowed_set : Map[String, Bool] = Map([])
      let allowed_states : Array[String] = []
      for st in sm_spec.states {
        if !allowed_set.contains(st.name) {
          allowed_set.set(st.name, true)
          allowed_states.push(st.name)
        }
      }
      allowed_states.sort()
      match target {
        @runtime.ComputationTarget::Property(entity~, property~) => {
          let is_rel = controller.storage(@kernel.Cap::mint()).table_map.is_relation_or_relation_view(
            entity,
          )
          let mut last_id : String? = None
          while true {
            let rows = fetch_record_keyset_batch_in_tx(
              controller.storage(@kernel.Cap::mint()),
              tx,
              entity,
              last_id,
              batch_size,
            )
            if rows.length() == 0 {
              break
            }
            for rec in rows {
              let rid = rec.id().unwrap_or("")
              if rid.length() == 0 {
                continue
              }
              match rec.get(property) {
                Some(@driver.SqlValue::Text(s)) if allowed_set.contains(s) =>
                  write_persisted_sm_state_in_tx(
                    controller.storage(@kernel.Cap::mint()),
                    tx,
                    handle_id,
                    Some(rid),
                    s,
                  )
                other => {
                  let actual = describe_sql_value_for_error(other)
                  raise MigrationError::InvalidPersistedState(
                    data_context=item.data_context,
                    host_id=rid,
                    persisted_state=actual,
                    allowed_states~,
                    message="StateMachine takeover-preserve-existing on '" +
                      item.data_context +
                      "' (host '" +
                      rid +
                      "') found illegal state value '" +
                      actual +
                      "' outside target state graph [" +
                      allowed_states.join(", ") +
                      "]",
                  )
                }
              }
            }
            if rows.length() < batch_size {
              break
            }
            match extract_batch_last_id(rows, is_rel) {
              Some(cid) => last_id = Some(cid)
              None => break
            }
          }
        }
        _ => ()
      }
    }
    Some(@core.ComputationSpec::RecordStateMachine(rsm_spec)) => {
      let allowed_set : Map[String, Bool] = Map([])
      let allowed_states : Array[String] = []
      for st in rsm_spec.states {
        if !allowed_set.contains(st.name) {
          allowed_set.set(st.name, true)
          allowed_states.push(st.name)
        }
      }
      allowed_states.sort()
      let is_rel = controller.storage(@kernel.Cap::mint()).table_map.is_relation_or_relation_view(
        host_record,
      )
      let mut last_id : String? = None
      while true {
        let rows = fetch_record_keyset_batch_in_tx(
          controller.storage(@kernel.Cap::mint()),
          tx,
          host_record,
          last_id,
          batch_size,
        )
        if rows.length() == 0 {
          break
        }
        for rec in rows {
          let rid = rec.id().unwrap_or("")
          if rid.length() == 0 {
            continue
          }
          match rec.get(rsm_spec.state_property) {
            Some(@driver.SqlValue::Text(s)) if allowed_set.contains(s) => ()
            other => {
              let actual = describe_sql_value_for_error(other)
              raise MigrationError::InvalidPersistedState(
                data_context=item.data_context,
                host_id=rid,
                persisted_state=actual,
                allowed_states~,
                message="RecordStateMachine takeover-preserve-existing on '" +
                  item.data_context +
                  "' (host '" +
                  rid +
                  "') found illegal state value '" +
                  actual +
                  "' in '" +
                  rsm_spec.state_property +
                  "' outside target state graph [" +
                  allowed_states.join(", ") +
                  "]",
              )
            }
          }
          match rsm_spec.version_property {
            Some(vp) =>
              match rec.get(vp) {
                Some(@driver.SqlValue::Int(v)) if v >= 0L => ()
                other =>
                  raise MigrationError::InvalidApprovedDiff(
                    message="RecordStateMachine takeover-preserve-existing on '" +
                      item.data_context +
                      "' (host '" +
                      rid +
                      "') rejected: version_property '" +
                      vp +
                      "' must be a non-null non-negative integer (got " +
                      describe_sql_value_for_error(other) +
                      ")",
                  )
              }
            None => ()
          }
          match rsm_spec.fence_property {
            Some(fp) =>
              match rec.get(fp) {
                Some(@driver.SqlValue::Int(f)) if f >= 0L => ()
                other =>
                  raise MigrationError::InvalidApprovedDiff(
                    message="RecordStateMachine takeover-preserve-existing on '" +
                      item.data_context +
                      "' (host '" +
                      rid +
                      "') rejected: fence_property '" +
                      fp +
                      "' must be a non-null non-negative integer (got " +
                      describe_sql_value_for_error(other) +
                      ")",
                  )
              }
            None => ()
          }
        }
        if rows.length() < batch_size {
          break
        }
        match extract_batch_last_id(rows, is_rel) {
          Some(cid) => last_id = Some(cid)
          None => break
        }
      }
    }
    _ => ()
  }

  // 3. Validate all table CheckConstraints via @storage.compile_check_constraint_ddl
  validate_takeover_preserve_check_constraints_in_tx(
    controller.storage(@kernel.Cap::mint()),
    tx,
    item.data_context,
    host_record,
  )

  // 4. Clear stale internal aggregation/extremum/projection caches so subsequent incremental writes converge
  clear_computation_internal_cache_in_tx(
    tx,
    handle_id,
    clear_transform_state=false,
  )
}

///|
fn collect_rsm_allowed_states(
  rsm : @core.RecordStateMachineSpec,
) -> (Map[String, Bool], Array[String]) {
  let allowed_set : Map[String, Bool] = Map([])
  let allowed_states : Array[String] = []
  for st in rsm.states {
    if !allowed_set.contains(st.name) {
      allowed_set.set(st.name, true)
      allowed_states.push(st.name)
    }
  }
  allowed_states.sort()
  (allowed_set, allowed_states)
}

///|
fn assert_rsm_state_value_legal(
  data_context : String,
  host_id : String,
  val : @driver.SqlValue,
  allowed_set : Map[String, Bool],
  allowed_states : Array[String],
) -> Unit raise MigrationError {
  match val {
    @driver.SqlValue::Text(s) if allowed_set.contains(s) => ()
    other => {
      let actual = describe_sql_value_for_error(Some(other))
      raise MigrationError::InvalidPersistedState(
        data_context~,
        host_id~,
        persisted_state=actual,
        allowed_states~,
        message="RecordStateMachine EventRebuildHandler for '" +
          data_context +
          "' (host '" +
          host_id +
          "') produced illegal state '" +
          actual +
          "' outside [" +
          allowed_states.join(", ") +
          "]",
      )
    }
  }
}

///|
fn read_rsm_persisted_state(
  rsm : @core.RecordStateMachineSpec,
  rec : @storage.Record,
  is_prop_takeover : Bool,
) -> String? {
  if is_prop_takeover {
    None
  } else {
    rec.get(rsm.state_property).bind(@driver.SqlValue::as_text)
  }
}

///|
fn default_rsm_backfill_value_for_property(
  rsm : @core.RecordStateMachineSpec,
  prop : String,
) -> @driver.SqlValue {
  if prop == rsm.state_property {
    @driver.SqlValue::Text(rsm.initial_state)
  } else if rsm.version_property == Some(prop) {
    @driver.SqlValue::Int(0L)
  } else {
    @driver.SqlValue::Null
  }
}

///|
fn decode_json_value_for_column_kind(
  data_context : String,
  prop_name : String,
  j : Json,
  col_kind : @storage.ColumnLogicalKind?,
) -> @driver.SqlValue raise MigrationError {
  match j {
    Json::Null => @driver.SqlValue::Null
    Json::True => @driver.SqlValue::Bool(true)
    Json::False => @driver.SqlValue::Bool(false)
    Json::String(s) =>
      match col_kind {
        Some(@storage.ColumnLogicalKind::Decimal(precision~, scale~)) => {
          let parsed = @core.DecimalValue::from_string(s) catch {
            _ =>
              raise MigrationError::InvalidApprovedDiff(
                message="EventRebuildHandler for '" +
                  data_context +
                  "' returned invalid Decimal '" +
                  s +
                  "' for property '" +
                  prop_name +
                  "'",
              )
          }
          let rescaled = parsed.normalize().rescale(scale) catch {
              _ =>
                raise MigrationError::InvalidApprovedDiff(
                  message="EventRebuildHandler for '" +
                    data_context +
                    "' returned Decimal '" +
                    s +
                    "' exceeding scale " +
                    scale.to_string() +
                    " for property '" +
                    prop_name +
                    "'",
                )
            }
          if !rescaled.fits_precision(precision, scale) {
            raise MigrationError::InvalidApprovedDiff(
              message="EventRebuildHandler for '" +
                data_context +
                "' returned Decimal '" +
                s +
                "' exceeding precision(" +
                precision.to_string() +
                "," +
                scale.to_string() +
                ") for property '" +
                prop_name +
                "'",
            )
          }
          @driver.SqlValue::Decimal(rescaled)
        }
        _ => @driver.SqlValue::Text(s)
      }
    Json::Number(n, ..) =>
      match col_kind {
        Some(@storage.ColumnLogicalKind::Int) =>
          @driver.SqlValue::Int(n.to_int64())
        Some(@storage.ColumnLogicalKind::Float) => @driver.SqlValue::Float(n)
        Some(@storage.ColumnLogicalKind::Decimal(precision~, scale~)) => {
          let parsed = @core.DecimalValue::from_string(n.to_string()) catch {
            _ =>
              raise MigrationError::InvalidApprovedDiff(
                message="EventRebuildHandler for '" +
                  data_context +
                  "' returned invalid Decimal number for property '" +
                  prop_name +
                  "'",
              )
          }
          let rescaled = parsed.normalize().rescale(scale) catch {
              _ =>
                raise MigrationError::InvalidApprovedDiff(
                  message="EventRebuildHandler for '" +
                    data_context +
                    "' returned Decimal number exceeding scale for property '" +
                    prop_name +
                    "'",
                )
            }
          if !rescaled.fits_precision(precision, scale) {
            raise MigrationError::InvalidApprovedDiff(
              message="EventRebuildHandler for '" +
                data_context +
                "' returned Decimal number exceeding precision for property '" +
                prop_name +
                "'",
            )
          }
          @driver.SqlValue::Decimal(rescaled)
        }
        _ => {
          let i = n.to_int64()
          if i.to_double() == n {
            @driver.SqlValue::Int(i)
          } else {
            @driver.SqlValue::Float(n)
          }
        }
      }
    other => @driver.SqlValue::Text(other.stringify())
  }
}

///|
async fn write_migration_scalar_value_in_tx(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  target : @runtime.ComputationTarget,
  host_id : String?,
  new_val : @driver.SqlValue,
  emitted_out : Array[@storage.RecordMutationEvent],
) -> Unit raise MigrationError {
  match target {
    @runtime.ComputationTarget::Global(key) => {
      let old_val = storage.get_global_value_in_tx(tx, key) catch {
        err => raise MigrationError::Storage(err)
      }
      if old_val != Some(new_val) {
        storage.set_global_value_in_tx(@kernel.Cap::mint(), tx, key, new_val) catch {
          err => raise MigrationError::Storage(err)
        }
        let new_fields : Map[String, @driver.SqlValue] = Map([])
        new_fields.set("key", @driver.SqlValue::Text(key))
        new_fields.set("value", new_val)
        let old_rec = match old_val {
          Some(ov) => {
            let ofields : Map[String, @driver.SqlValue] = Map([])
            ofields.set("key", @driver.SqlValue::Text(key))
            ofields.set("value", ov)
            Some(@storage.Record::new(fields=ofields))
          }
          None => None
        }
        let kind = match old_val {
          None => @core.MutationEventKind::Create
          Some(_) => @core.MutationEventKind::Update
        }
        emitted_out.push(
          @storage.RecordMutationEvent::new(
            kind~,
            record_name=@storage.real_dictionary_table_name,
            record_id=key,
            record=Some(@storage.Record::new(fields=new_fields)),
            old_record=old_rec,
            changed_keys=["value"],
          ),
        )
      }
    }
    @runtime.ComputationTarget::Property(entity~, property~) =>
      match host_id {
        Some(rid) =>
          if property == @core.hard_deletion_property_name &&
            is_migration_hard_deletion_truthy(new_val) {
            if storage.table_map.is_relation_or_relation_view(entity) {
              let existing = storage.find_relation_by_id_in_tx(tx, entity, rid) catch {
                err => raise MigrationError::Storage(err)
              }
              match existing {
                None => ()
                Some(rec) =>
                  match
                    (
                      rec.get("source_id").bind(@driver.SqlValue::as_text),
                      rec.get("target_id").bind(@driver.SqlValue::as_text),
                    ) {
                    (Some(src_id), Some(tgt_id)) => {
                      let _ = storage.delete_relation_in_tx(
                        @kernel.Cap::mint(),
                        tx,
                        entity,
                        src_id,
                        tgt_id,
                        emitted_out,
                      ) catch {
                        err => raise MigrationError::Storage(err)
                      }
                    }
                    _ => ()
                  }
              }
            } else {
              let existing = storage.find_one_in_tx(
                tx,
                entity,
                @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
              ) catch {
                err => raise MigrationError::Storage(err)
              }
              match existing {
                None => ()
                Some(_) => {
                  let _ = storage.delete_in_tx(
                    @kernel.Cap::mint(),
                    tx,
                    entity,
                    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
                    emitted_out,
                  ) catch {
                    err => raise MigrationError::Storage(err)
                  }
                }
              }
            }
          } else if storage.table_map.is_relation_or_relation_view(entity) {
            let existing = storage.find_relation_by_id_in_tx(tx, entity, rid) catch {
              err => raise MigrationError::Storage(err)
            }
            match existing {
              None => ()
              Some(rec) =>
                if rec.get(property) != Some(new_val) {
                  let patch : Map[String, @driver.SqlValue] = Map([])
                  patch.set(property, new_val)
                  let _ = storage.update_relation_by_id_in_tx(
                    @kernel.Cap::mint(),
                    tx,
                    entity,
                    rid,
                    patch,
                    emitted_out,
                  ) catch {
                    err => raise MigrationError::Storage(err)
                  }
                }
            }
          } else {
            let existing = storage.find_one_in_tx(
              tx,
              entity,
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
            ) catch {
              err => raise MigrationError::Storage(err)
            }
            match existing {
              None => ()
              Some(rec) =>
                if rec.get(property) != Some(new_val) {
                  let patch : Map[String, @driver.SqlValue] = Map([])
                  patch.set(property, new_val)
                  let _ = storage.update_in_tx(
                    @kernel.Cap::mint(),
                    tx,
                    entity,
                    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
                    patch,
                    emitted_out,
                  ) catch {
                    err => raise MigrationError::Storage(err)
                  }
                }
            }
          }
        None => ()
      }
    @runtime.ComputationTarget::Properties(..)
    | @runtime.ComputationTarget::Entity(_)
    | @runtime.ComputationTarget::Relation(_) => ()
  }
}

///|
/// Writes what `output` leaves to the migration and collects into
/// `emitted_out` the events of this invocation: first those of the writes the
/// computation made through `comp_ctx`, whatever the variant is, then those of
/// the writes made here.
async fn apply_migration_computation_output_in_tx(
  comp_ctx : @runtime.ComputationContext,
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  data_context : String,
  comp_id : String,
  target : @runtime.ComputationTarget,
  host_id : String?,
  output : @runtime.ComputationOutput,
  skip_as_null : Bool,
  emitted_out : Array[@storage.RecordMutationEvent],
) -> Unit raise MigrationError {
  emitted_out.append(comp_ctx.take_recorded_events(@kernel.Cap::mint()))
  match output {
    @runtime.ComputationOutput::Skip =>
      if skip_as_null {
        match target {
          @runtime.ComputationTarget::Properties(record~, properties~) =>
            match host_id {
              Some(rid) if properties.length() > 0 => {
                let patch : Map[String, @driver.SqlValue] = Map([])
                for p in properties {
                  patch.set(p, @driver.SqlValue::Null)
                }
                if storage.table_map.is_relation_or_relation_view(record) {
                  let _ = storage.update_relation_by_id_in_tx(
                    @kernel.Cap::mint(),
                    tx,
                    record,
                    rid,
                    patch,
                    emitted_out,
                  ) catch {
                    err => raise MigrationError::Storage(err)
                  }
                } else {
                  let _ = storage.update_in_tx(
                    @kernel.Cap::mint(),
                    tx,
                    record,
                    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
                    patch,
                    emitted_out,
                  ) catch {
                    err => raise MigrationError::Storage(err)
                  }
                }
              }
              _ => ()
            }
          _ =>
            write_migration_scalar_value_in_tx(
              storage,
              tx,
              target,
              host_id,
              @driver.SqlValue::Null,
              emitted_out,
            )
        }
      }
    @runtime.ComputationOutput::FullRecomputeFallback(_) => ()
    @runtime.ComputationOutput::AsyncScheduled(_) =>
      raise MigrationError::AsyncMigrationComputation(
        data_context~,
        computation_id=comp_id,
        reason="Computation '" +
          comp_id +
          "' (" +
          data_context +
          ") returned AsyncScheduled during migration without an approved async-completion-handler",
      )
    @runtime.ComputationOutput::Mutations => ()
    @runtime.ComputationOutput::RecordPatch(patch) =>
      match (target, host_id) {
        (
          @runtime.ComputationTarget::Properties(record~, ..)
          | @runtime.ComputationTarget::Property(entity=record, ..),
          Some(rid),
        ) if patch.length() > 0 =>
          if storage.table_map.is_relation_or_relation_view(record) {
            let _ = storage.update_relation_by_id_in_tx(
              @kernel.Cap::mint(),
              tx,
              record,
              rid,
              patch,
              emitted_out,
            ) catch {
              err => raise MigrationError::Storage(err)
            }
          } else {
            let _ = storage.update_in_tx(
              @kernel.Cap::mint(),
              tx,
              record,
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
              patch,
              emitted_out,
            ) catch {
              err => raise MigrationError::Storage(err)
            }
          }
        _ => ()
      }
    @runtime.ComputationOutput::Value(new_val) =>
      write_migration_scalar_value_in_tx(
        storage, tx, target, host_id, new_val, emitted_out,
      )
  }
}

///|
/// Outcome metrics from running topological migration recomputations inside `tx`.
#derive(Eq, Debug)
pub(all) struct RecomputeExecutionOutcome {
  emitted_events : Array[@storage.RecordMutationEvent]
  invalidated_async_task_count : Int64
}

///|
/// Full-graph topological ordering over `rebuild_plan` backed exclusively by the single
/// authoritative property-level `MigrationDependencyGraph` (`dependency_graph.mbt`):
/// - Uses the exact three-channel graph (`lifecycle:<R>`, `prop:<R>.<P>` / `allprops:<R>`,
///   `dict:<D>`) + structural ownership edges (`Entity`/`Relation` before mounted `Property`);
/// - Never applies coarse runtime `ComputationSourceMap` (`sm_reaches`) hard-edge overrides;
/// - Uses `rank_by_ctx` (`topo_rank`) strictly as a deterministic tie-breaker among independent
///   zero-in-degree nodes in Kahn's algorithm.
fn sort_rebuild_plan_topologically(
  rebuild_plan : Array[ComputationRebuildItem],
  next_manifest : MigrationManifest,
  comp_by_id : Map[String, ComputationManifest],
  rank_by_ctx : Map[String, Int32],
) -> Array[ComputationRebuildItem] {
  let n = rebuild_plan.length()
  if n <= 1 {
    return rebuild_plan.copy()
  }

  let graph = MigrationDependencyGraph::from_manifest(next_manifest)
  let orig_rank : Array[Int32] = []
  let comp_opt : Array[ComputationManifest?] = []
  let reach_arr : Array[ChannelClosure] = []
  let cons_arr : Array[ComputationChannelConsumption] = []

  for item in rebuild_plan {
    orig_rank.push(rank_by_ctx.get(item.data_context).unwrap_or(1000000))
    match comp_by_id.get(item.computation_id) {
      Some(c) => {
        comp_opt.push(Some(c))
        reach_arr.push(graph.computation_output_closure(c))
        cons_arr.push(graph.consumption_of(c.id))
      }
      None => {
        comp_opt.push(None)
        reach_arr.push(ChannelClosure::new())
        cons_arr.push({ data_channels: [], host_record: None, })
      }
    }
  }

  let adj : Array[Array[Int32]] = []
  let in_deg : Array[Int32] = []
  for _i in 0..<n {
    adj.push([])
    in_deg.push(0)
  }

  for i in 0..<n {
    for j in 0..<n {
      if i == j {
        continue
      }
      let has_edge = match (comp_opt[i], comp_opt[j]) {
        (Some(ca), Some(cb)) =>
          graph.has_dependency_edge(
            ca,
            reach_arr[i],
            cons_arr[i],
            cb,
            reach_arr[j],
            cons_arr[j],
          )
        _ => false
      }
      if has_edge {
        adj[i].push(j)
        in_deg[j] = in_deg[j] + 1
      }
    }
  }

  // Deterministic Kahn's topological sort breaking ties among independent nodes by
  // (orig_rank, data_context).
  let placed : Array[Bool] = []
  for _i in 0..<n {
    placed.push(false)
  }
  let out : Array[ComputationRebuildItem] = []
  while out.length() < n {
    let mut best = -1
    for u in 0..<n {
      if placed[u] || in_deg[u] != 0 {
        continue
      }
      if best == -1 {
        best = u
      } else if orig_rank[u] < orig_rank[best] ||
        (
          orig_rank[u] == orig_rank[best] &&
          rebuild_plan[u].data_context.compare(rebuild_plan[best].data_context) <
          0
        ) {
        best = u
      }
    }
    // Defensive fallback if an explicit cycle exists in user declarations
    if best == -1 {
      for u in 0..<n {
        if placed[u] {
          continue
        }
        if best == -1 {
          best = u
        } else if orig_rank[u] < orig_rank[best] ||
          (
            orig_rank[u] == orig_rank[best] &&
            rebuild_plan[u].data_context.compare(
              rebuild_plan[best].data_context,
            ) <
            0
          ) {
          best = u
        }
      }
    }
    if best == -1 {
      break
    }
    placed[best] = true
    out.push(rebuild_plan[best])
    for v in adj[best] {
      in_deg[v] = in_deg[v] - 1
    }
  }
  out
}

///|
/// Precomputed topological plan & handle/decision lookup tables shared by atomic and batched
/// recomputation paths (single source of truth).
priv struct RecomputePlanMetadata {
  sorted_plan : Array[ComputationRebuildItem]
  handle_by_ctx : Map[String, &@runtime.ComputationHandle]
  handle_by_id : Map[String, &@runtime.ComputationHandle]
  comp_by_id : Map[String, ComputationManifest]
  prev_comp_by_ctx : Map[String, ComputationManifest]
  takeover_by_ctx : Map[String, (TakeoverTargetType, TakeoverStrategy)]
  event_handler_by_ctx : Map[String, String]
  async_handler_by_ctx : Map[String, String]
  state_graph_mapping_by_ctx : Map[String, Map[String, String?]]
  approved_destructive_ctxs : Map[String, Bool]
  deferred_identity_entities : Map[String, Bool]
  reset_for_identity_change : Map[String, Bool]
}

///|
fn prepare_recompute_plan_metadata(
  controller : @runtime.Controller,
  previous_manifest : MigrationManifest,
  next_manifest : MigrationManifest,
  approved_diff : MigrationDiff,
  rebuild_plan : Array[ComputationRebuildItem],
) -> RecomputePlanMetadata raise MigrationError {
  let resolved_handles = controller.resolved_handles() catch {
    err => raise MigrationError::Runtime(err)
  }
  let source_map = controller.build_source_map() catch {
    err => raise MigrationError::Runtime(err)
  }

  let handle_by_ctx : Map[String, &@runtime.ComputationHandle] = Map([])
  let handle_by_id : Map[String, &@runtime.ComputationHandle] = Map([])
  let rank_by_ctx : Map[String, Int32] = Map([])
  for h in resolved_handles {
    let ctx_key = h.target().source_key()
    let manifest_ctx = manifest_data_context_for_target(h.target())
    handle_by_ctx.set(ctx_key, h)
    handle_by_ctx.set(manifest_ctx, h)
    handle_by_id.set(h.id(), h)
    match source_map.node_index.get(h.id()) {
      Some(idx) => {
        rank_by_ctx.set(ctx_key, source_map.topo_rank[idx])
        rank_by_ctx.set(manifest_ctx, source_map.topo_rank[idx])
        rank_by_ctx.set(h.id(), source_map.topo_rank[idx])
      }
      None => ()
    }
  }

  let comp_by_id : Map[String, ComputationManifest] = Map([])
  for c in next_manifest.computations {
    comp_by_id.set(c.id, c)
  }
  let prev_comp_by_ctx : Map[String, ComputationManifest] = Map([])
  for c in previous_manifest.computations {
    prev_comp_by_ctx.set(c.data_context, c)
  }

  let takeover_by_ctx : Map[String, (TakeoverTargetType, TakeoverStrategy)] = Map([],
  )
  let event_handler_by_ctx : Map[String, String] = Map([])
  let async_handler_by_ctx : Map[String, String] = Map([])
  let state_graph_mapping_by_ctx : Map[String, Map[String, String?]] = Map([])
  let approved_destructive_ctxs : Map[String, Bool] = Map([])
  for dec in approved_diff.decisions {
    match dec {
      MigrationDecision::ComputationTakeover(
        data_context~,
        target_type~,
        old_data_strategy~,
        ..
      ) => {
        let strat = TakeoverStrategy::parse(old_data_strategy).unwrap_or(
          TakeoverStrategy::TakeoverWithBackfill,
        )
        takeover_by_ctx.set(data_context, (target_type, strat))
      }
      MigrationDecision::EventRebuildHandler(data_context~, handler_ref~, ..) =>
        event_handler_by_ctx.set(data_context, handler_ref)
      MigrationDecision::AsyncCompletionHandler(data_context~, handler_ref~, ..) =>
        async_handler_by_ctx.set(data_context, handler_ref)
      MigrationDecision::StateGraphMapping(data_context~, mapping~, ..) =>
        state_graph_mapping_by_ctx.set(data_context, mapping)
      MigrationDecision::DestructiveScope(data_context~, ..) =>
        approved_destructive_ctxs.set(data_context, true)
      _ => ()
    }
  }

  let sorted_plan = sort_rebuild_plan_topologically(
    rebuild_plan, next_manifest, comp_by_id, rank_by_ctx,
  )

  let prev_entity_identity_by_name : Map[String, Json?] = Map([])
  for pe in previous_manifest.entities {
    prev_entity_identity_by_name.set(pe.name, pe.identity_json)
  }
  let identity_changed_entities : Map[String, Bool] = Map([])
  for ne in next_manifest.entities {
    if ne.identity_json is Some(_) {
      let prev_id = prev_entity_identity_by_name.get(ne.name).unwrap_or(None)
      if prev_id != ne.identity_json {
        identity_changed_entities.set(
          controller.storage(@kernel.Cap::mint()).table_map.resolve_base_entity_name(
            ne.name,
          ),
          true,
        )
      }
    }
  }
  let deferred_identity_entities : Map[String, Bool] = Map([])
  let reset_for_identity_change : Map[String, Bool] = Map([])
  takeover_by_ctx.each(fn(dc, pair) {
    if pair.0 == TakeoverTargetType::Entity &&
      pair.1 == TakeoverStrategy::TakeoverWithBackfill {
      let ename = if dc.has_prefix("entity:") { dc[7:].to_owned() } else { dc }
      deferred_identity_entities.set(
        controller.storage(@kernel.Cap::mint()).table_map.resolve_base_entity_name(
          ename,
        ),
        true,
      )
    }
  })
  for item in sorted_plan {
    if !item.rebuild_output {
      continue
    }
    match comp_by_id.get(item.computation_id) {
      Some(cm) if cm.target_kind == "entity" &&
        !cm.is_async &&
        !cm.is_event_based &&
        cm.computation_type != "ScopedSequence" => {
        let base_e = controller.storage(@kernel.Cap::mint()).table_map.resolve_base_entity_name(
          cm.target_record,
        )
        if identity_changed_entities.contains(base_e) {
          deferred_identity_entities.set(base_e, true)
          reset_for_identity_change.set(item.data_context, true)
        }
      }
      Some(cm) if cm.target_kind == "property" =>
        match cm.target_property {
          Some(prop_name) => {
            let base_e = controller.storage(@kernel.Cap::mint()).table_map.resolve_base_entity_name(
              cm.target_record,
            )
            match
              controller.storage(@kernel.Cap::mint()).table_map.get_entity(
                base_e,
              ) {
              Some(em) =>
                match em.identity {
                  Some(ident) if ident.properties.contains(prop_name) =>
                    deferred_identity_entities.set(base_e, true)
                  _ => ()
                }
              None => ()
            }
          }
          None => ()
        }
      Some(cm) if cm.target_kind == "properties" => {
        let base_e = controller.storage(@kernel.Cap::mint()).table_map.resolve_base_entity_name(
          cm.target_record,
        )
        match
          controller.storage(@kernel.Cap::mint()).table_map.get_entity(base_e) {
          Some(em) =>
            match em.identity {
              Some(ident) =>
                for prop_name in cm.target_properties {
                  if ident.properties.contains(prop_name) {
                    deferred_identity_entities.set(base_e, true)
                    break
                  }
                }
              None => ()
            }
          None => ()
        }
      }
      _ => ()
    }
  }

  {
    sorted_plan,
    handle_by_ctx,
    handle_by_id,
    comp_by_id,
    prev_comp_by_ctx,
    takeover_by_ctx,
    event_handler_by_ctx,
    async_handler_by_ctx,
    state_graph_mapping_by_ctx,
    approved_destructive_ctxs,
    deferred_identity_entities,
    reset_for_identity_change,
  }
}

///|
async fn apply_async_property_row_in_tx(
  controller : @runtime.Controller,
  tx : &@driver.TransactionConn,
  data_context : String,
  target : @runtime.ComputationTarget,
  property : String,
  rec : @storage.Record,
  is_prop_takeover : Bool,
  handler_fn : async (MigrationHandlerContext) -> @driver.SqlValue? raise MigrationError,
  item_events : Array[@storage.RecordMutationEvent],
) -> Unit raise MigrationError {
  let rid = rec.id().unwrap_or("")
  if rid.length() == 0 {
    return
  }
  let handler_rec = if is_prop_takeover {
    strip_property_from_record(rec, property)
  } else {
    rec
  }
  let hctx = MigrationHandlerContext::new(
    controller,
    data_context,
    record=Some(handler_rec),
  )
  match handler_fn(hctx) {
    Some(val) =>
      write_migration_scalar_value_in_tx(
        controller.storage(@kernel.Cap::mint()),
        tx,
        target,
        Some(rid),
        val,
        item_events,
      )
    None =>
      if is_prop_takeover {
        write_migration_scalar_value_in_tx(
          controller.storage(@kernel.Cap::mint()),
          tx,
          target,
          Some(rid),
          @driver.SqlValue::Null,
          item_events,
        )
      }
  }
}

///|
async fn apply_event_rebuild_property_row_in_tx(
  controller : @runtime.Controller,
  tx : &@driver.TransactionConn,
  data_context : String,
  handle_id : String,
  target : @runtime.ComputationTarget,
  property : String,
  rec : @storage.Record,
  is_prop_takeover : Bool,
  is_backfill_takeover : Bool,
  is_state_machine : Bool,
  schema_spec_opt : @core.ComputationSpec?,
  rsm_opt : @core.RecordStateMachineSpec?,
  rsm_allowed_set : Map[String, Bool],
  rsm_allowed_states : Array[String],
  handler_fn : async (MigrationHandlerContext) -> @driver.SqlValue? raise MigrationError,
  item_events : Array[@storage.RecordMutationEvent],
) -> Unit raise MigrationError {
  let rid = rec.id().unwrap_or("")
  if rid.length() == 0 {
    return
  }
  let handler_rec = if is_prop_takeover {
    strip_property_from_record(rec, property)
  } else {
    rec
  }
  let pstate = match rsm_opt {
    Some(rsm) => read_rsm_persisted_state(rsm, rec, is_prop_takeover)
    None =>
      if is_state_machine {
        read_persisted_sm_state_in_tx(
          controller.storage(@kernel.Cap::mint()),
          tx,
          handle_id,
          Some(rid),
        )
      } else {
        None
      }
  }
  let hctx = MigrationHandlerContext::new(
    controller,
    data_context,
    record=Some(handler_rec),
    persisted_state=pstate,
  )
  match handler_fn(hctx) {
    Some(val) => {
      match rsm_opt {
        Some(rsm) if property == rsm.state_property =>
          assert_rsm_state_value_legal(
            data_context, rid, val, rsm_allowed_set, rsm_allowed_states,
          )
        _ => ()
      }
      write_migration_scalar_value_in_tx(
        controller.storage(@kernel.Cap::mint()),
        tx,
        target,
        Some(rid),
        val,
        item_events,
      )
      if is_backfill_takeover {
        match (schema_spec_opt, val) {
          (
            Some(@core.ComputationSpec::StateMachine(sm_spec)),
            @driver.SqlValue::Text(s),
          ) => {
            let mut valid = false
            for st in sm_spec.states {
              if st.name == s {
                valid = true
                break
              }
            }
            if valid {
              write_persisted_sm_state_in_tx(
                controller.storage(@kernel.Cap::mint()),
                tx,
                handle_id,
                Some(rid),
                s,
              )
            }
          }
          _ => ()
        }
      }
    }
    None =>
      if is_prop_takeover {
        let default_val = match rsm_opt {
          Some(rsm) => default_rsm_backfill_value_for_property(rsm, property)
          None => @driver.SqlValue::Null
        }
        match rsm_opt {
          Some(rsm) if property == rsm.state_property =>
            assert_rsm_state_value_legal(
              data_context, rid, default_val, rsm_allowed_set, rsm_allowed_states,
            )
          _ => ()
        }
        write_migration_scalar_value_in_tx(
          controller.storage(@kernel.Cap::mint()),
          tx,
          target,
          Some(rid),
          default_val,
          item_events,
        )
      }
  }
}

///|
async fn apply_event_rebuild_properties_row_in_tx(
  controller : @runtime.Controller,
  tx : &@driver.TransactionConn,
  data_context : String,
  record : String,
  properties : Array[String],
  col_by_prop : Map[String, @storage.ColumnMapping],
  rec : @storage.Record,
  is_prop_takeover : Bool,
  rsm_opt : @core.RecordStateMachineSpec?,
  rsm_allowed_set : Map[String, Bool],
  rsm_allowed_states : Array[String],
  handler_fn : async (MigrationHandlerContext) -> @driver.SqlValue? raise MigrationError,
  item_events : Array[@storage.RecordMutationEvent],
) -> Unit raise MigrationError {
  let rid = rec.id().unwrap_or("")
  if rid.length() == 0 {
    return
  }
  let handler_rec = if is_prop_takeover {
    strip_properties_from_record(rec, properties)
  } else {
    rec
  }
  let pstate = match rsm_opt {
    Some(rsm) => read_rsm_persisted_state(rsm, rec, is_prop_takeover)
    None => None
  }
  let hctx = MigrationHandlerContext::new(
    controller,
    data_context,
    record=Some(handler_rec),
    persisted_state=pstate,
  )
  let patch : Map[String, @driver.SqlValue] = Map([])
  match handler_fn(hctx) {
    Some(@driver.SqlValue::Text(raw)) if raw.trim().has_prefix("{") => {
      let parsed = @json.parse(raw) catch {
        _ =>
          raise MigrationError::InvalidApprovedDiff(
            message="EventRebuildHandler for '" +
              data_context +
              "' returned malformed JSON patch object: " +
              raw,
          )
      }
      match parsed {
        Json::Object(obj) => {
          let bad_keys : Array[String] = []
          obj.each(fn(k, _v) { if !properties.contains(k) { bad_keys.push(k) } })
          if bad_keys.length() > 0 {
            bad_keys.sort()
            raise MigrationError::InvalidApprovedDiff(
              message="EventRebuildHandler for '" +
                data_context +
                "' returned unowned property key(s) [" +
                bad_keys.join(", ") +
                "] outside [" +
                properties.join(", ") +
                "]",
            )
          }
          for p in properties {
            match obj.get(p) {
              Some(jv) => {
                let kind_opt = match col_by_prop.get(p) {
                  Some(cm) => Some(cm.logical_kind)
                  None => None
                }
                patch.set(
                  p,
                  decode_json_value_for_column_kind(
                    data_context, p, jv, kind_opt,
                  ),
                )
              }
              None =>
                if is_prop_takeover {
                  let def_v = match rsm_opt {
                    Some(rsm) => default_rsm_backfill_value_for_property(rsm, p)
                    None => @driver.SqlValue::Null
                  }
                  patch.set(p, def_v)
                }
            }
          }
        }
        _ =>
          raise MigrationError::InvalidApprovedDiff(
            message="EventRebuildHandler for '" +
              data_context +
              "' must return a JSON object for Properties target",
          )
      }
    }
    Some(val) =>
      match rsm_opt {
        Some(rsm) =>
          for p in properties {
            if p == rsm.state_property {
              patch.set(p, val)
            } else if rsm.version_property == Some(p) {
              patch.set(p, @driver.SqlValue::Int(0L))
            } else if is_prop_takeover {
              patch.set(p, @driver.SqlValue::Null)
            }
          }
        None =>
          if properties.length() == 1 {
            patch.set(properties[0], val)
          } else {
            raise MigrationError::InvalidApprovedDiff(
              message="EventRebuildHandler for multi-column Properties target '" +
                data_context +
                "' must return a JSON object patch",
            )
          }
      }
    None =>
      if is_prop_takeover {
        for p in properties {
          let def_v = match rsm_opt {
            Some(rsm) => default_rsm_backfill_value_for_property(rsm, p)
            None => @driver.SqlValue::Null
          }
          patch.set(p, def_v)
        }
      }
  }
  match rsm_opt {
    Some(rsm) =>
      match patch.get(rsm.state_property) {
        Some(state_val) =>
          assert_rsm_state_value_legal(
            data_context, rid, state_val, rsm_allowed_set, rsm_allowed_states,
          )
        None => ()
      }
    None => ()
  }
  if patch.length() > 0 {
    if controller.storage(@kernel.Cap::mint()).table_map.is_relation_or_relation_view(
        record,
      ) {
      let _ = controller
        .storage(@kernel.Cap::mint())
        .update_relation_by_id_in_tx(
          @kernel.Cap::mint(),
          tx,
          record,
          rid,
          patch,
          item_events,
        ) catch {
          err => raise MigrationError::Storage(err)
        }
    } else {
      let _ = controller
        .storage(@kernel.Cap::mint())
        .update_in_tx(
          @kernel.Cap::mint(),
          tx,
          record,
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
          patch,
          item_events,
        ) catch {
          err => raise MigrationError::Storage(err)
        }
    }
  }
}

///|
/// Executes affected computations in topological order (`ComputationSourceMap::topo_rank`)
/// inside `tx`, enforcing:
/// - `rebuild_output == false` (`Unchanged`/`StateOnly`) never recomputes outputs;
/// - Pre-rebuild transactional async task invalidation + `AsyncCompletionHandler`;
/// - `EventRebuildHandler` for event-based computations;
/// - Fact-to-computation takeover (`Property`, `Entity`, `Relation`) discard & rebuild;
/// - Keyset cursor pagination (`WHERE id > $last_id ORDER BY id ASC LIMIT $batch_size`) for
///   all host scans (never pulling unbounded full tables into memory);
/// - Real storage `RecordMutationEvent` emission (including filtered-view enter/leave events).
///
/// `tx_now_ms` is the `Controller` clock reading the caller took when it opened
/// `tx`. Every rebuild item's `ComputationContext` uses it, so that every row the
/// rebuild inserts in this transaction gets one value for a
/// `DefaultValueSpec::NowMs` column.
async fn run_migration_recomputations_in_tx(
  controller : @runtime.Controller,
  tx : &@driver.TransactionConn,
  tx_now_ms : Int64,
  previous_manifest : MigrationManifest,
  next_manifest : MigrationManifest,
  approved_diff : MigrationDiff,
  rebuild_plan : Array[ComputationRebuildItem],
  handlers : MigrationHandlers,
  initial_events : Array[@storage.RecordMutationEvent],
  audit~ : MigrationDeletionAudit? = None,
  stats~ : ExecutionStatsTracker? = None,
  batch_size~ : Int32 = default_migration_keyset_batch_size,
) -> RecomputeExecutionOutcome raise MigrationError {
  let emitted : Array[@storage.RecordMutationEvent] = initial_events.copy()
  let catalog_in_tx = introspect_database_catalog_in_tx(tx)
  let invalidated_tables : Map[String, Bool] = Map([])
  // Always invalidate old unapplied tasks for v1 async computations that were removed,
  // switched to synchronous, or moved to a new task_record_name — even when rebuild_plan is empty.
  let mut invalidated_async_tasks : Int64 = invalidate_retired_async_task_tables_in_tx(
    tx, previous_manifest, next_manifest, catalog_in_tx, invalidated_tables,
  )

  if rebuild_plan.length() == 0 {
    return {
      emitted_events: emitted,
      invalidated_async_task_count: invalidated_async_tasks,
    }
  }

  let meta = prepare_recompute_plan_metadata(
    controller, previous_manifest, next_manifest, approved_diff, rebuild_plan,
  )
  let handle_by_ctx = meta.handle_by_ctx
  let handle_by_id = meta.handle_by_id
  let comp_by_id = meta.comp_by_id
  let prev_comp_by_ctx = meta.prev_comp_by_ctx
  let takeover_by_ctx = meta.takeover_by_ctx
  let event_handler_by_ctx = meta.event_handler_by_ctx
  let async_handler_by_ctx = meta.async_handler_by_ctx
  let state_graph_mapping_by_ctx = meta.state_graph_mapping_by_ctx
  let approved_destructive_ctxs = meta.approved_destructive_ctxs
  let sorted_plan = meta.sorted_plan
  let deferred_identity_entities = meta.deferred_identity_entities
  let reset_for_identity_change = meta.reset_for_identity_change

  ensure_entity_identity_indexes_in_tx(
    controller.storage(@kernel.Cap::mint()),
    tx,
    skip_entities=deferred_identity_entities,
  )

  let created_in_migration : Map[String, Bool] = Map([])
  let finalize_item_events = fn(
    comp_manifest : ComputationManifest,
    item : ComputationRebuildItem,
    item_events : Array[@storage.RecordMutationEvent],
  ) -> Unit {
    match audit {
      Some(a) =>
        collect_audited_deletions(
          a,
          controller.storage(@kernel.Cap::mint()),
          comp_manifest,
          item,
          item_events,
          previous_manifest,
          created_in_migration~,
        )
      None => ()
    }
    for ev in item_events {
      if ev.kind == @core.MutationEventKind::Create && ev.record_id.length() > 0 {
        created_in_migration.set(
          created_row_key(ev.record_name, ev.record_id),
          true,
        )
      }
      emitted.push(ev)
    }
  }

  for item in sorted_plan {
    let comp_manifest = match comp_by_id.get(item.computation_id) {
      Some(c) => c
      None => continue
    }
    // ScopedSequence is initialized by seed_scoped_sequences_in_tx.
    if comp_manifest.computation_type == "ScopedSequence" {
      continue
    }

    let handle_opt : &@runtime.ComputationHandle? = match
      handle_by_ctx.get(item.data_context) {
      Some(h) => Some(h)
      None => handle_by_id.get(item.computation_id)
    }
    let target = match handle_opt {
      Some(h) => h.target()
      None => computation_target_from_manifest(comp_manifest)
    }
    let handle_id = match handle_opt {
      Some(h) => h.id()
      None => default_handle_id_for_target(target)
    }
    let schema_spec_opt = find_schema_computation_spec(
      controller.schema,
      target,
    )

    let takeover_entry_opt = takeover_by_ctx.get(item.data_context)
    let is_preserve_takeover = match takeover_entry_opt {
      Some((_, TakeoverStrategy::TakeoverPreserveExisting)) => true
      _ => false
    }
    let is_backfill_takeover = match takeover_entry_opt {
      Some((_, TakeoverStrategy::TakeoverWithBackfill)) => true
      _ => false
    }

    // TakeoverPreserveExisting: validate non-null / state-graph / version & fence / CheckConstraints,
    // sync StateMachine `__axiom_sm__` persisted state, and clear stale internal caches without
    // overwriting existing fact data.
    if is_preserve_takeover {
      validate_and_sync_takeover_preserve_existing_in_tx(
        controller,
        tx,
        item,
        target,
        handle_id,
        schema_spec_opt,
        batch_size~,
      )
      continue
    }

    if !is_backfill_takeover {
      match schema_spec_opt {
        Some(@core.ComputationSpec::StateMachine(_))
        | Some(@core.ComputationSpec::RecordStateMachine(_)) => {
          let remap_events : Array[@storage.RecordMutationEvent] = []
          match state_graph_mapping_by_ctx.get(item.data_context) {
            Some(mapping) =>
              match schema_spec_opt {
                Some(@core.ComputationSpec::StateMachine(sm_spec)) => {
                  let _ = apply_state_graph_mapping_in_tx(
                    controller,
                    tx,
                    handle_id,
                    target,
                    sm_spec,
                    mapping,
                    handlers,
                    remap_events,
                    align_output=!item.rebuild_output,
                    batch_size~,
                  )
                }
                Some(@core.ComputationSpec::RecordStateMachine(rsm_spec)) => {
                  let _ = apply_rsm_state_graph_mapping_in_tx(
                    controller,
                    tx,
                    target,
                    rsm_spec,
                    mapping,
                    handlers,
                    remap_events,
                    align_output=!item.rebuild_output,
                    batch_size~,
                  )
                }
                _ => ()
              }
            None => ()
          }
          if remap_events.length() > 0 {
            finalize_item_events(comp_manifest, item, remap_events)
          }
          if item.rebuild_state || item.rebuild_output {
            match schema_spec_opt {
              Some(@core.ComputationSpec::StateMachine(sm_spec)) =>
                assert_persisted_states_legal_in_tx(
                  controller,
                  tx,
                  item.data_context,
                  handle_id,
                  target,
                  sm_spec,
                  batch_size~,
                )
              Some(@core.ComputationSpec::RecordStateMachine(rsm_spec)) =>
                assert_rsm_persisted_states_legal_in_tx(
                  controller,
                  tx,
                  item.data_context,
                  target,
                  rsm_spec,
                  batch_size~,
                )
              _ => ()
            }
          }
        }
        _ => ()
      }
    }

    // State-only and Unchanged items MUST NOT rebuild outputs.
    if !item.rebuild_output {
      continue
    }

    // Enforce-mode existence gate for hard-deletion properties on pre-existing hosts.
    match audit {
      Some(a) if a.mode == MigrationAuditMode::Enforce =>
        if comp_manifest.target_kind == "property" &&
          comp_manifest.target_property ==
          Some(@core.hard_deletion_property_name) {
          match
            get_destructive_scope_record_name(
              comp_manifest, item, previous_manifest,
            ) {
            Some(rec_name) if !approved_destructive_ctxs.contains(
                item.data_context,
              ) =>
              raise MigrationError::DestructiveComputedOutput(
                data_context=item.data_context,
                record_name=Some(rec_name),
                unexpected_ids=[],
                missing_ids=[],
                reason="Migration refuses to recompute destructive property " +
                  item.data_context +
                  " without an approved destructive-scope decision",
              )
            _ => ()
          }
        }
      _ => ()
    }

    let is_prop_takeover = match takeover_entry_opt {
      Some((tt, TakeoverStrategy::TakeoverWithBackfill)) =>
        is_property_takeover_target(tt)
      _ => false
    }
    let item_events : Array[@storage.RecordMutationEvent] = []

    // 1. Async computations: physically invalidate unapplied old-epoch tasks inside tx,
    //    then apply the approved AsyncCompletionHandler output.
    if comp_manifest.is_async {
      let deleted_tasks = invalidate_async_tasks_for_target_in_tx(
        controller.schema,
        tx,
        target,
        catalog_in_tx,
        invalidated_tables,
      )
      invalidated_async_tasks = invalidated_async_tasks + deleted_tasks
      let handler_ref = match async_handler_by_ctx.get(item.data_context) {
        Some(r) => r
        None =>
          raise MigrationError::AsyncMigrationComputation(
            data_context=item.data_context,
            computation_id=item.computation_id,
            reason="Missing approved async-completion-handler decision for " +
              item.data_context,
          )
      }
      let handler_fn = match handlers.async_completion.get(handler_ref) {
        Some(f) => f
        None =>
          raise MigrationError::AsyncMigrationComputation(
            data_context=item.data_context,
            computation_id=item.computation_id,
            reason="Missing registered async_completion handler '" +
              handler_ref +
              "' for " +
              item.data_context,
          )
      }
      match target {
        @runtime.ComputationTarget::Property(entity~, property~) => {
          let is_rel = controller.storage(@kernel.Cap::mint()).table_map.is_relation_or_relation_view(
            entity,
          )
          let mut last_id : String? = None
          while true {
            let rows = fetch_record_keyset_batch_in_tx(
              controller.storage(@kernel.Cap::mint()),
              tx,
              entity,
              last_id,
              batch_size,
              stats~,
            )
            if rows.length() == 0 {
              break
            }
            for rec in rows {
              apply_async_property_row_in_tx(
                controller,
                tx,
                item.data_context,
                target,
                property,
                rec,
                is_prop_takeover,
                handler_fn,
                item_events,
              )
            }
            if rows.length() < batch_size {
              break
            }
            match extract_batch_last_id(rows, is_rel) {
              Some(cid) => last_id = Some(cid)
              None => break
            }
          }
        }
        @runtime.ComputationTarget::Global(_) => {
          let hctx = MigrationHandlerContext::new(
            controller,
            item.data_context,
            record=None,
          )
          match handler_fn(hctx) {
            Some(val) =>
              write_migration_scalar_value_in_tx(
                controller.storage(@kernel.Cap::mint()),
                tx,
                target,
                None,
                val,
                item_events,
              )
            None => ()
          }
        }
        @runtime.ComputationTarget::Properties(..)
        | @runtime.ComputationTarget::Entity(_)
        | @runtime.ComputationTarget::Relation(_) => {
          let hctx = MigrationHandlerContext::new(
            controller,
            item.data_context,
            record=None,
          )
          let _ = handler_fn(hctx)
        }
      }
      finalize_item_events(comp_manifest, item, item_events)
      continue
    }

    // 2. Event-based computations: invoke approved EventRebuildHandler.
    if comp_manifest.is_event_based {
      let handler_ref = match event_handler_by_ctx.get(item.data_context) {
        Some(r) => r
        None =>
          raise MigrationError::UnrebuildableComputation(
            data_context=item.data_context,
            computation_id=item.computation_id,
            reason="Missing approved event-rebuild-handler decision for " +
              item.data_context,
          )
      }
      let handler_fn = match handlers.event_rebuild.get(handler_ref) {
        Some(f) => f
        None =>
          raise MigrationError::UnrebuildableComputation(
            data_context=item.data_context,
            computation_id=item.computation_id,
            reason="Missing registered event_rebuild handler '" +
              handler_ref +
              "' for " +
              item.data_context,
          )
      }
      let is_state_machine = match schema_spec_opt {
        Some(@core.ComputationSpec::StateMachine(_)) => true
        _ => false
      }
      let rsm_opt : @core.RecordStateMachineSpec? = match schema_spec_opt {
        Some(@core.ComputationSpec::RecordStateMachine(rsm)) => Some(rsm)
        _ => None
      }
      let (rsm_allowed_set, rsm_allowed_states) : (
        Map[String, Bool],
        Array[String],
      ) = match rsm_opt {
        Some(rsm) => collect_rsm_allowed_states(rsm)
        None => (Map([]), [])
      }
      match target {
        @runtime.ComputationTarget::Property(entity~, property~) => {
          let is_rel = controller.storage(@kernel.Cap::mint()).table_map.is_relation_or_relation_view(
            entity,
          )
          let mut last_id : String? = None
          while true {
            let rows = fetch_record_keyset_batch_in_tx(
              controller.storage(@kernel.Cap::mint()),
              tx,
              entity,
              last_id,
              batch_size,
              stats~,
            )
            if rows.length() == 0 {
              break
            }
            for rec in rows {
              apply_event_rebuild_property_row_in_tx(
                controller,
                tx,
                item.data_context,
                handle_id,
                target,
                property,
                rec,
                is_prop_takeover,
                is_backfill_takeover,
                is_state_machine,
                schema_spec_opt,
                rsm_opt,
                rsm_allowed_set,
                rsm_allowed_states,
                handler_fn,
                item_events,
              )
            }
            if rows.length() < batch_size {
              break
            }
            match extract_batch_last_id(rows, is_rel) {
              Some(cid) => last_id = Some(cid)
              None => break
            }
          }
          if is_backfill_takeover {
            match schema_spec_opt {
              Some(@core.ComputationSpec::StateMachine(sm_spec)) =>
                assert_persisted_states_legal_in_tx(
                  controller,
                  tx,
                  item.data_context,
                  handle_id,
                  target,
                  sm_spec,
                  batch_size~,
                )
              Some(@core.ComputationSpec::RecordStateMachine(rsm_spec)) =>
                assert_rsm_persisted_states_legal_in_tx(
                  controller,
                  tx,
                  item.data_context,
                  target,
                  rsm_spec,
                  require_non_null=true,
                  batch_size~,
                )
              _ => ()
            }
          }
        }
        @runtime.ComputationTarget::Properties(record~, properties~) => {
          let is_rel = controller.storage(@kernel.Cap::mint()).table_map.is_relation_or_relation_view(
            record,
          )
          let col_by_prop : Map[String, @storage.ColumnMapping] = match
            resolve_host_table_and_columns(
              controller.storage(@kernel.Cap::mint()),
              record,
            ) {
            Some((_, cmap)) => cmap
            None => Map([])
          }
          let mut last_id : String? = None
          while true {
            let rows = fetch_record_keyset_batch_in_tx(
              controller.storage(@kernel.Cap::mint()),
              tx,
              record,
              last_id,
              batch_size,
              stats~,
            )
            if rows.length() == 0 {
              break
            }
            for rec in rows {
              apply_event_rebuild_properties_row_in_tx(
                controller,
                tx,
                item.data_context,
                record,
                properties,
                col_by_prop,
                rec,
                is_prop_takeover,
                rsm_opt,
                rsm_allowed_set,
                rsm_allowed_states,
                handler_fn,
                item_events,
              )
            }
            if rows.length() < batch_size {
              break
            }
            match extract_batch_last_id(rows, is_rel) {
              Some(cid) => last_id = Some(cid)
              None => break
            }
          }
          if is_backfill_takeover {
            match schema_spec_opt {
              Some(@core.ComputationSpec::RecordStateMachine(rsm_spec)) =>
                assert_rsm_persisted_states_legal_in_tx(
                  controller,
                  tx,
                  item.data_context,
                  target,
                  rsm_spec,
                  require_non_null=true,
                  batch_size~,
                )
              _ => ()
            }
          }
        }
        @runtime.ComputationTarget::Global(_) => {
          let pstate = if is_state_machine {
            read_persisted_sm_state_in_tx(
              controller.storage(@kernel.Cap::mint()),
              tx,
              handle_id,
              None,
            )
          } else {
            None
          }
          let hctx = MigrationHandlerContext::new(
            controller,
            item.data_context,
            record=None,
            persisted_state=pstate,
          )
          match handler_fn(hctx) {
            Some(val) =>
              write_migration_scalar_value_in_tx(
                controller.storage(@kernel.Cap::mint()),
                tx,
                target,
                None,
                val,
                item_events,
              )
            None => ()
          }
        }
        @runtime.ComputationTarget::Entity(_)
        | @runtime.ComputationTarget::Relation(_) => {
          let pstate = if is_state_machine {
            read_persisted_sm_state_in_tx(
              controller.storage(@kernel.Cap::mint()),
              tx,
              handle_id,
              None,
            )
          } else {
            None
          }
          let hctx = MigrationHandlerContext::new(
            controller,
            item.data_context,
            record=None,
            persisted_state=pstate,
          )
          let _ = handler_fn(hctx)
        }
      }
      finalize_item_events(comp_manifest, item, item_events)
      continue
    }

    // 3. Data-based computations: resolve handle, clear stale cache, handle takeover, run compute_full.
    let handle = match handle_opt {
      Some(h) => h
      None =>
        raise MigrationError::UnrebuildableComputation(
          data_context=item.data_context,
          computation_id=item.computation_id,
          reason="No ComputationHandle registered on Controller for " +
            item.data_context,
        )
    }
    let takeover_target_opt : TakeoverTargetType? = match takeover_entry_opt {
      Some((tt, TakeoverStrategy::TakeoverWithBackfill)) => Some(tt)
      _ => None
    }
    let is_entity_identity_reset = reset_for_identity_change.contains(
      item.data_context,
    )
    let comp_type_replaced = match prev_comp_by_ctx.get(item.data_context) {
      Some(prev_c) => prev_c.computation_type != comp_manifest.computation_type
      None => false
    }
    let clear_tf = takeover_target_opt == Some(TakeoverTargetType::Entity) ||
      takeover_target_opt == Some(TakeoverTargetType::Relation) ||
      is_entity_identity_reset ||
      (comp_type_replaced && comp_manifest.computation_type != "Transform")
    clear_computation_internal_cache_in_tx(
      tx,
      handle.id(),
      clear_transform_state=clear_tf,
    )

    // Entity/Relation takeover (or Entity recomputation whose Entity.identity changed):
    // discard pre-existing rows before creating the new EntityIdentity unique index and rebuilding.
    if takeover_target_opt == Some(TakeoverTargetType::Entity) ||
      is_entity_identity_reset {
      match target {
        @runtime.ComputationTarget::Entity(ename) => {
          let _ = controller
            .storage(@kernel.Cap::mint())
            .delete_in_tx(
              @kernel.Cap::mint(),
              tx,
              ename,
              @storage.MatchExp::All,
              item_events,
            ) catch {
              err => raise MigrationError::Storage(err)
            }
          // Now that stale/legacy rows have been discarded, ensure any newly added or
          // changed Entity.identity unique index exists before compute_full inserts rows.
          ensure_entity_identity_index_for_entity_in_tx(
            controller.storage(@kernel.Cap::mint()),
            tx,
            ename,
          )
        }
        _ => ()
      }
    } else if takeover_target_opt == Some(TakeoverTargetType::Relation) {
      match target {
        @runtime.ComputationTarget::Relation(rname) => {
          let old_links = controller
            .storage(@kernel.Cap::mint())
            .find_relations_in_tx(tx, rname) catch {
              err => raise MigrationError::Storage(err)
            }
          for link in old_links {
            match
              (
                link.get("source_id").bind(@driver.SqlValue::as_text),
                link.get("target_id").bind(@driver.SqlValue::as_text),
              ) {
              (Some(sid), Some(tid)) => {
                let _ = controller
                  .storage(@kernel.Cap::mint())
                  .delete_relation_in_tx(
                    @kernel.Cap::mint(),
                    tx,
                    rname,
                    sid,
                    tid,
                    item_events,
                  ) catch {
                    err => raise MigrationError::Storage(err)
                  }
              }
              _ => ()
            }
          }
        }
        _ => ()
      }
    }

    let comp_ctx = @runtime.ComputationContext::new(
      @kernel.Cap::mint(),
      storage=controller.storage(@kernel.Cap::mint()),
      tx~,
      now_ms=tx_now_ms,
      active_owner=Some(target),
    )

    match target {
      @runtime.ComputationTarget::Global(_)
      | @runtime.ComputationTarget::Entity(_)
      | @runtime.ComputationTarget::Relation(_) => {
        let out = handle.compute_full(comp_ctx, None) catch {
          err => raise MigrationError::Runtime(err)
        }
        apply_migration_computation_output_in_tx(
          comp_ctx,
          controller.storage(@kernel.Cap::mint()),
          tx,
          item.data_context,
          item.computation_id,
          target,
          None,
          out,
          false,
          item_events,
        )
      }
      @runtime.ComputationTarget::Property(entity~, ..)
      | @runtime.ComputationTarget::Properties(record=entity, ..) => {
        let binding_opt = find_schema_computation_binding(
          controller.schema,
          target,
        )
        if !try_recompute_computation_set_sql_in_tx(
            controller,
            tx,
            handle.id(),
            target,
            binding_opt,
            schema_spec_opt,
            stats,
          ) {
          let is_rel = controller.storage(@kernel.Cap::mint()).table_map.is_relation_or_relation_view(
            entity,
          )
          let mut last_id : String? = None
          while true {
            let rows = fetch_record_keyset_batch_in_tx(
              controller.storage(@kernel.Cap::mint()),
              tx,
              entity,
              last_id,
              batch_size,
              stats~,
            )
            if rows.length() == 0 {
              break
            }
            for rec in rows {
              let rid = rec.id().unwrap_or("")
              if rid.length() == 0 {
                continue
              }
              let out = handle.compute_full(comp_ctx, Some(rid)) catch {
                err => raise MigrationError::Runtime(err)
              }
              apply_migration_computation_output_in_tx(
                comp_ctx,
                controller.storage(@kernel.Cap::mint()),
                tx,
                item.data_context,
                item.computation_id,
                target,
                Some(rid),
                out,
                is_prop_takeover && comp_manifest.computation_type != "Lookup",
                item_events,
              )
            }
            if rows.length() < batch_size {
              break
            }
            match extract_batch_last_id(rows, is_rel) {
              Some(cid) => last_id = Some(cid)
              None => break
            }
          }
        }
      }
    }
    finalize_item_events(comp_manifest, item, item_events)
  }

  {
    emitted_events: emitted,
    invalidated_async_task_count: invalidated_async_tasks,
  }
}

///|
fn seq_lookup_override_path(
  scope_paths : Array[(String, String)],
  scope_name : String,
) -> String? {
  for pair in scope_paths {
    if pair.0 == scope_name {
      return Some(pair.1)
    }
  }
  None
}

///|
fn seq_split_path(path : String) -> Array[String] {
  let out : Array[String] = []
  for part in path.split(".") {
    let s = part.to_owned()
    if s.length() > 0 {
      out.push(s)
    }
  }
  out
}

///|
fn seq_extract_record_path(
  table_map : @storage.EntityToTableMap,
  record_name : String,
  rec : @storage.Record,
  path : String,
) -> @driver.SqlValue? {
  match rec.get(path) {
    Some(v) => return Some(v)
    None => ()
  }
  let segs = seq_split_path(path)
  if segs.length() == 1 {
    let seg = segs[0]
    match rec.get_related_one(seg) {
      Some(rr) =>
        match rr.id() {
          Some(id) => return Some(@driver.SqlValue::Text(id))
          None => ()
        }
      None => ()
    }
    match table_map.get_relation_endpoint(record_name, seg) {
      Some(ep) =>
        match table_map.get_relation(ep.relation_name) {
          Some(rm) =>
            match rm.layout {
              @storage.RelationLayout::InlineForeignKey(fk_property~, ..) =>
                return rec.get(fk_property)
              _ => ()
            }
          None => ()
        }
      None => ()
    }
    return None
  }
  if segs.length() == 2 {
    let rel_seg = segs[0]
    let leaf = segs[1]
    match rec.get_related_one(rel_seg) {
      Some(rr) =>
        match rr.get(leaf) {
          Some(v) => return Some(v)
          None => ()
        }
      None => ()
    }
    if leaf == "id" {
      match table_map.get_relation_endpoint(record_name, rel_seg) {
        Some(ep) =>
          match table_map.get_relation(ep.relation_name) {
            Some(rm) =>
              match rm.layout {
                @storage.RelationLayout::InlineForeignKey(fk_property~, ..) =>
                  return rec.get(fk_property)
                _ => ()
              }
            None => ()
          }
        None => ()
      }
    }
  }
  None
}

///|
fn seq_canonicalize_json(val : Json) -> Json {
  match val {
    Object(map) => {
      let keys : Array[String] = []
      map.each(fn(k, _v) { keys.push(k) })
      keys.sort()
      let sorted : Map[String, Json] = Map([])
      for k in keys {
        match map.get(k) {
          Some(v) => sorted.set(k, seq_canonicalize_json(v))
          None => ()
        }
      }
      Json::object(sorted)
    }
    Array(items) => Json::array(items.map(seq_canonicalize_json))
    Number(n, ..) => if n == 0.0 { Json::number(0.0) } else { Json::number(n) }
    other => other
  }
}

///|
fn seq_bytes_to_hex(bs : Bytes) -> String {
  let buf = StringBuilder()
  for b in bs {
    let iv = b.to_int()
    buf.write_char(ddl_hex_nibble((iv >> 4) & 0xf))
    buf.write_char(ddl_hex_nibble(iv & 0xf))
  }
  buf.to_string()
}

///|
fn seq_encode_scope_json_for_row(
  table_map : @storage.EntityToTableMap,
  record_name : String,
  seq_name : String,
  scope : Array[@core.ScopedSequenceScopeItem],
  scope_paths_override : Array[(String, String)],
  rec : @storage.Record,
) -> String raise MigrationError {
  let encoded : Array[Json] = []
  for item in scope {
    match item {
      @core.ScopedSequenceScopeItem::ScalarScope(name~, scalar_type~, path~) => {
        let eff_path = seq_lookup_override_path(scope_paths_override, name).unwrap_or(
          path,
        )
        let raw = seq_extract_record_path(table_map, record_name, rec, eff_path)
        let elem = match raw {
          None | Some(@driver.SqlValue::Null) =>
            raise MigrationError::InvalidApprovedDiff(
              message="ScopedSequence '" +
                seq_name +
                "' seed scalar scope '" +
                name +
                "' at path '" +
                eff_path +
                "' is missing",
            )
          Some(v) =>
            match scalar_type {
              @core.ScalarType::String =>
                match v {
                  @driver.SqlValue::Text(s) =>
                    Json::array([
                      Json::string(name),
                      Json::string("string"),
                      Json::string(s),
                    ])
                  _ =>
                    raise MigrationError::InvalidApprovedDiff(
                      message="ScopedSequence '" +
                        seq_name +
                        "' scope '" +
                        name +
                        "' must be a string",
                    )
                }
              @core.ScalarType::Id =>
                match v {
                  @driver.SqlValue::Text(s) if s.length() > 0 =>
                    Json::array([
                      Json::string(name),
                      Json::string("id"),
                      Json::string(s),
                    ])
                  @driver.SqlValue::Int(i) =>
                    Json::array([
                      Json::string(name),
                      Json::string("id"),
                      Json::string(i.to_string()),
                    ])
                  _ =>
                    raise MigrationError::InvalidApprovedDiff(
                      message="ScopedSequence '" +
                        seq_name +
                        "' scope '" +
                        name +
                        "' must be a non-empty id",
                    )
                }
              @core.ScalarType::Int | @core.ScalarType::Timestamp =>
                match v {
                  @driver.SqlValue::Int(i) =>
                    Json::array([
                      Json::string(name),
                      Json::string(scalar_type.as_str()),
                      Json::string(i.to_string()),
                    ])
                  _ =>
                    raise MigrationError::InvalidApprovedDiff(
                      message="ScopedSequence '" +
                        seq_name +
                        "' scope '" +
                        name +
                        "' must be an integer",
                    )
                }
              @core.ScalarType::Float =>
                match v {
                  @driver.SqlValue::Float(f) if !f.is_nan() && !f.is_inf() => {
                    let norm = if f == 0.0 { 0.0 } else { f }
                    Json::array([
                      Json::string(name),
                      Json::string("float"),
                      Json::number(norm),
                    ])
                  }
                  @driver.SqlValue::Int(i) => {
                    let f = i.to_double()
                    let norm = if f == 0.0 { 0.0 } else { f }
                    Json::array([
                      Json::string(name),
                      Json::string("float"),
                      Json::number(norm),
                    ])
                  }
                  _ =>
                    raise MigrationError::InvalidApprovedDiff(
                      message="ScopedSequence '" +
                        seq_name +
                        "' scope '" +
                        name +
                        "' must be a finite number",
                    )
                }
              @core.ScalarType::Boolean =>
                match v {
                  @driver.SqlValue::Bool(b) =>
                    Json::array([
                      Json::string(name),
                      Json::string("boolean"),
                      Json::boolean(b),
                    ])
                  _ =>
                    raise MigrationError::InvalidApprovedDiff(
                      message="ScopedSequence '" +
                        seq_name +
                        "' scope '" +
                        name +
                        "' must be a boolean",
                    )
                }
              @core.ScalarType::Decimal(..) =>
                match v {
                  @driver.SqlValue::Text(s) =>
                    Json::array([
                      Json::string(name),
                      Json::string("decimal"),
                      Json::string(s),
                    ])
                  @driver.SqlValue::Int(i) =>
                    Json::array([
                      Json::string(name),
                      Json::string("decimal"),
                      Json::string(i.to_string()),
                    ])
                  _ =>
                    raise MigrationError::InvalidApprovedDiff(
                      message="ScopedSequence '" +
                        seq_name +
                        "' scope '" +
                        name +
                        "' must be a decimal value",
                    )
                }
              @core.ScalarType::Json =>
                match v {
                  @driver.SqlValue::Text(raw_json) => {
                    let parsed = @json.parse(raw_json) catch {
                      _ =>
                        raise MigrationError::InvalidApprovedDiff(
                          message="ScopedSequence '" +
                            seq_name +
                            "' scope '" +
                            name +
                            "' contains invalid JSON",
                        )
                    }
                    Json::array([
                      Json::string(name),
                      Json::string("json"),
                      seq_canonicalize_json(parsed),
                    ])
                  }
                  _ =>
                    raise MigrationError::InvalidApprovedDiff(
                      message="ScopedSequence '" +
                        seq_name +
                        "' scope '" +
                        name +
                        "' must be a JSON string",
                    )
                }
              @core.ScalarType::Bytes =>
                match v {
                  @driver.SqlValue::Bytes(bs) =>
                    Json::array([
                      Json::string(name),
                      Json::string("bytes"),
                      Json::string(seq_bytes_to_hex(bs)),
                    ])
                  _ =>
                    raise MigrationError::InvalidApprovedDiff(
                      message="ScopedSequence '" +
                        seq_name +
                        "' scope '" +
                        name +
                        "' must be bytes",
                    )
                }
            }
        }
        encoded.push(elem)
      }
      @core.ScopedSequenceScopeItem::RefScope(name~, base_entity~, path~) => {
        let eff_path = seq_lookup_override_path(scope_paths_override, name).unwrap_or(
          path,
        )
        let raw = match
          seq_extract_record_path(table_map, record_name, rec, eff_path) {
          Some(v) => Some(v)
          None =>
            if !eff_path.has_suffix(".id") {
              seq_extract_record_path(
                table_map,
                record_name,
                rec,
                eff_path + ".id",
              )
            } else {
              None
            }
        }
        let id_str = match raw {
          Some(@driver.SqlValue::Text(s)) if s.length() > 0 => s
          Some(@driver.SqlValue::Int(i)) => i.to_string()
          _ =>
            raise MigrationError::InvalidApprovedDiff(
              message="ScopedSequence '" +
                seq_name +
                "' seed ref scope '" +
                name +
                "' is missing or empty",
            )
        }
        encoded.push(
          Json::array([
            Json::string(name),
            Json::string("ref"),
            Json::string(base_entity),
            Json::string(id_str),
          ]),
        )
      }
    }
  }
  Json::array(encoded).stringify()
}

///|
fn build_seq_seed_attribute_query(
  table_map : @storage.EntityToTableMap,
  record_name : String,
  scope : Array[@core.ScopedSequenceScopeItem],
  scope_paths_override : Array[(String, String)],
) -> @storage.AttributeQuery {
  let rel_fields : Map[String, Array[String]] = Map([])
  for item in scope {
    let eff_path = match item {
      @core.ScopedSequenceScopeItem::ScalarScope(name~, path~, ..) =>
        seq_lookup_override_path(scope_paths_override, name).unwrap_or(path)
      @core.ScopedSequenceScopeItem::RefScope(name~, path~, ..) =>
        seq_lookup_override_path(scope_paths_override, name).unwrap_or(path)
    }
    let segs = seq_split_path(eff_path)
    if segs.length() >= 1 &&
      table_map.get_relation_endpoint(record_name, segs[0]) is Some(_) {
      let rel_name = segs[0]
      let leaf = if segs.length() >= 2 { segs[1] } else { "id" }
      match rel_fields.get(rel_name) {
        Some(fs) => if !fs.contains(leaf) { fs.push(leaf) }
        None =>
          rel_fields.set(
            rel_name,
            if leaf == "id" {
              ["id"]
            } else {
              ["id", leaf]
            },
          )
      }
    }
  }
  if rel_fields.length() == 0 {
    return @storage.AttributeQuery::All
  }
  let rel_queries : Array[@storage.RelationQuery] = []
  rel_fields.each(fn(rel_prop, fs) {
    rel_queries.push(@storage.RelationQuery::new(rel_prop, fields=fs))
  })
  @storage.AttributeQuery::Tree(fields=["*"], relations=rel_queries)
}

///|
/// Enforces `ScopedSequenceNoSeed` zero-host assertions and executes `ScopedSequenceSeed`
/// (`Max` / `Replace`) counter seeding in `_RealDictionary_` under the exact
/// `__axiom_seq__:<seq_name>:<canonical_scope_json>` key format used by `ScopedSequenceHandle`
/// inside the active migration transaction.
async fn seed_scoped_sequences_in_tx(
  controller : @runtime.Controller,
  tx : &@driver.TransactionConn,
  approved_diff : MigrationDiff,
  batch_size~ : Int32 = default_migration_keyset_batch_size,
) -> Int32 raise MigrationError {
  let storage = controller.storage(@kernel.Cap::mint())
  let tm = storage.table_map
  let mut seeded_scopes : Int32 = 0

  // 1. Assert all ScopedSequenceNoSeed hosts are still empty inside tx
  for dec in approved_diff.decisions {
    match dec {
      MigrationDecision::ScopedSequenceNoSeed(
        sequence_name~,
        host_record~,
        expected_host_count~,
        ..
      ) => {
        if expected_host_count != 0 {
          raise MigrationError::InvalidApprovedDiff(
            message="ScopedSequenceNoSeed for '" +
              sequence_name +
              "' requires expected_host_count == 0",
          )
        }
        let live_cnt = query_record_count_in_tx(storage, tx, host_record)
        if live_cnt != 0 {
          raise MigrationError::InvalidApprovedDiff(
            message="ScopedSequenceNoSeed for '" +
              sequence_name +
              "' failed: host record '" +
              host_record +
              "' is no longer empty (live count=" +
              live_cnt.to_string() +
              ")",
          )
        }
      }
      _ => ()
    }
  }

  // 2. Seed all approved ScopedSequenceSeed decisions
  for dec in approved_diff.decisions {
    match dec {
      MigrationDecision::ScopedSequenceSeed(
        sequence_name~,
        host_record~,
        target_property~,
        value_path~,
        mode~,
        ..
      ) => {
        let target = @runtime.ComputationTarget::Property(
          entity=host_record,
          property=target_property,
        )
        let seq_spec = match
          find_schema_computation_spec(controller.schema, target) {
          Some(@core.ComputationSpec::ScopedSequence(s)) => s
          _ =>
            raise MigrationError::InvalidApprovedDiff(
              message="ScopedSequenceSeed decision references '" +
                host_record +
                "." +
                target_property +
                "' which is not a ScopedSequence in schema",
            )
        }
        let init_spec = match seq_spec.initialize_from {
          Some(init) => init
          None =>
            raise MigrationError::InvalidApprovedDiff(
              message="ScopedSequence '" +
                sequence_name +
                "' has no initialize_from declaration",
            )
        }
        if init_spec.record_name != host_record {
          raise MigrationError::InvalidApprovedDiff(
            message="ScopedSequence '" +
              sequence_name +
              "' initialize_from.record_name must match host record '" +
              host_record +
              "'",
          )
        }
        if init_spec.value_path != target_property ||
          value_path != target_property {
          raise MigrationError::InvalidApprovedDiff(
            message="ScopedSequence '" +
              sequence_name +
              "' initialize_from.value_path must match target property '" +
              target_property +
              "'",
          )
        }

        let effective_match = match init_spec.match_exp {
          Some(m) => Some(m)
          None => seq_spec.match_exp
        }
        let is_rel = tm.is_relation_or_relation_view(host_record)
        let attr_q = if is_rel {
          @storage.AttributeQuery::All
        } else {
          build_seq_seed_attribute_query(
            tm,
            host_record,
            seq_spec.scope,
            init_spec.scope_paths,
          )
        }
        let base_match = match effective_match {
          Some(be) => @storage.bool_exp_to_match_exp(be)
          None => @storage.MatchExp::All
        }

        let group_max : Map[String, Int64] = Map([])
        let group_order : Array[String] = []
        let mut last_id : String? = None
        while true {
          let rows = fetch_record_keyset_batch_in_tx(
            storage,
            tx,
            host_record,
            last_id,
            batch_size,
            base_match~,
            query=attr_q,
          )
          if rows.length() == 0 {
            break
          }
          for row in rows {
            let raw_val = seq_extract_record_path(
              tm,
              host_record,
              row,
              init_spec.value_path,
            )
            let num_val : Int64 = match raw_val {
              Some(@driver.SqlValue::Int(i)) => i
              Some(@driver.SqlValue::Float(f)) if !f.is_nan() && !f.is_inf() =>
                f.floor().to_int64()
              _ =>
                raise MigrationError::InvalidApprovedDiff(
                  message="ScopedSequence '" +
                    sequence_name +
                    "' initialize_from value_path '" +
                    init_spec.value_path +
                    "' must resolve to a finite number for every matched host row",
                )
            }
            let scope_json = seq_encode_scope_json_for_row(
              tm,
              host_record,
              seq_spec.name,
              seq_spec.scope,
              init_spec.scope_paths,
              row,
            )
            match group_max.get(scope_json) {
              None => {
                group_max.set(scope_json, num_val)
                group_order.push(scope_json)
              }
              Some(cur) =>
                if num_val > cur {
                  group_max.set(scope_json, num_val)
                }
            }
          }
          if rows.length() < batch_size {
            break
          }
          match extract_batch_last_id(rows, is_rel) {
            Some(cid) => last_id = Some(cid)
            None => break
          }
        }

        let floor_seed = seq_spec.initial_value - seq_spec.step
        for scope_json in group_order {
          let raw_max = group_max.get(scope_json).unwrap_or(floor_seed)
          let seed_val = if raw_max < floor_seed { floor_seed } else { raw_max }
          let counter_key = "__axiom_seq__:" + seq_spec.name + ":" + scope_json
          let final_val = match mode {
            ScopedSequenceSeedMode::Replace => seed_val
            ScopedSequenceSeedMode::Max => {
              let existing = storage.get_global_value_in_tx(tx, counter_key) catch {
                err => raise MigrationError::Storage(err)
              }
              match existing {
                Some(@driver.SqlValue::Int(cur)) if cur > seed_val => cur
                _ => seed_val
              }
            }
          }
          storage.set_global_value_in_tx(
            @kernel.Cap::mint(),
            tx,
            counter_key,
            @driver.SqlValue::Int(final_val),
          ) catch {
            err => raise MigrationError::Storage(err)
          }
          seeded_scopes = seeded_scopes + 1
        }
      }
      _ => ()
    }
  }

  seeded_scopes
}
