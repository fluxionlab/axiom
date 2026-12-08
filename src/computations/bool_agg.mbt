///|
/// Shared strict short-circuit incremental & explicit `FullRecompute` engine for
/// `Every` and `Any` boolean aggregations, reusing the single authoritative
/// relation binding, field classification, filter analyzer, and target resolver
/// in `agg_common.mbt`.
priv enum BoolAggMode {
  Every(not_empty~ : Bool)
  Any
}

///|
priv enum BoolTransitionResult {
  ShortCircuitValue(Bool)
  PreserveLast
  NoOpSkip
  NeedsFullRecompute(String)
}

///|
fn bool_agg_eval_counts(
  mode : BoolAggMode,
  total : Int64,
  matched : Int64,
) -> Bool {
  match mode {
    BoolAggMode::Every(not_empty~) =>
      if total == 0L {
        !not_empty
      } else {
        matched == total
      }
    BoolAggMode::Any => matched > 0L
  }
}

///|
/// Exact single-member transition truth table for `Every(not_empty)` and `Any`.
/// Never performs any database query; irreversible transitions explicitly return
/// `NeedsFullRecompute` so the scheduler runs `compute_full`.
fn apply_bool_transition(
  mode : BoolAggMode,
  last_bool : Bool,
  old_state : Bool?,
  new_state : Bool?,
) -> BoolTransitionResult {
  match (old_state, new_state) {
    (None, None) => BoolTransitionResult::NoOpSkip
    (Some(true), Some(true)) | (Some(false), Some(false)) =>
      BoolTransitionResult::NoOpSkip
    (None, Some(false)) =>
      match mode {
        BoolAggMode::Every(_) => BoolTransitionResult::ShortCircuitValue(false)
        BoolAggMode::Any => BoolTransitionResult::NoOpSkip
      }
    (Some(true), Some(false)) =>
      match mode {
        BoolAggMode::Every(_) => BoolTransitionResult::ShortCircuitValue(false)
        BoolAggMode::Any =>
          BoolTransitionResult::NeedsFullRecompute(
            "Any: member transitioned true -> false",
          )
      }
    (None, Some(true)) =>
      match mode {
        BoolAggMode::Every(not_empty~) =>
          if !not_empty || last_bool {
            BoolTransitionResult::PreserveLast
          } else {
            BoolTransitionResult::NeedsFullRecompute(
              "Every(not_empty): added true member while last value is false",
            )
          }
        BoolAggMode::Any => BoolTransitionResult::ShortCircuitValue(true)
      }
    (Some(false), Some(true)) =>
      match mode {
        BoolAggMode::Every(_) =>
          BoolTransitionResult::NeedsFullRecompute(
            "Every: member transitioned false -> true",
          )
        BoolAggMode::Any => BoolTransitionResult::ShortCircuitValue(true)
      }
    (Some(true), None) =>
      match mode {
        BoolAggMode::Every(not_empty~) =>
          if not_empty {
            BoolTransitionResult::NeedsFullRecompute(
              "Every(not_empty): removed true member may leave empty collection",
            )
          } else {
            BoolTransitionResult::PreserveLast
          }
        BoolAggMode::Any =>
          BoolTransitionResult::NeedsFullRecompute(
            "Any: removed true member may clear match",
          )
      }
    (Some(false), None) =>
      match mode {
        BoolAggMode::Every(_) =>
          BoolTransitionResult::NeedsFullRecompute(
            "Every: removed false member may restore truth",
          )
        BoolAggMode::Any => BoolTransitionResult::NoOpSkip
      }
  }
}

///|
fn emit_bool_transition(
  result : BoolTransitionResult,
  last_bool : Bool,
  trace : ExecutionTrace,
) -> @runtime.ComputationOutput {
  match result {
    BoolTransitionResult::ShortCircuitValue(v) => {
      trace.record_incremental()
      if v == last_bool {
        @runtime.ComputationOutput::Skip
      } else {
        @runtime.ComputationOutput::Value(@driver.SqlValue::Bool(v))
      }
    }
    BoolTransitionResult::PreserveLast => {
      trace.record_incremental()
      @runtime.ComputationOutput::Skip
    }
    BoolTransitionResult::NoOpSkip => {
      trace.record_skip()
      @runtime.ComputationOutput::Skip
    }
    BoolTransitionResult::NeedsFullRecompute(reason) =>
      @runtime.ComputationOutput::FullRecomputeFallback(reason)
  }
}

///|
/// Plans a single-entity local mutation event where `event.record` / `event.old_record`
/// directly hold all fields needed to evaluate the local boolean predicate.
fn plan_single_bool_event(
  mode : BoolAggMode,
  dep_keys : Array[String],
  pred : (@storage.Record) -> Bool,
  trace : ExecutionTrace,
  event : @storage.RecordMutationEvent,
) -> @runtime.IncrementalPlan {
  let record_skip = fn(reason : String) -> @runtime.IncrementalPlan {
    trace.record_skip()
    @runtime.IncrementalPlan::Skip(reason)
  }
  match event.kind {
    @core.MutationEventKind::Create =>
      match event.record {
        None =>
          @runtime.IncrementalPlan::FullRecompute(
            "missing created record snapshot",
          )
        Some(rec) => {
          let p = pred(rec)
          match mode {
            BoolAggMode::Every(_) =>
              @runtime.IncrementalPlan::Incremental(dep_keys, true)
            BoolAggMode::Any =>
              if p {
                @runtime.IncrementalPlan::Incremental(dep_keys, true)
              } else {
                record_skip("Any: created false member cannot flip result")
              }
          }
        }
      }
    @core.MutationEventKind::Delete =>
      match event.old_record {
        None =>
          @runtime.IncrementalPlan::FullRecompute(
            "missing deleted record snapshot",
          )
        Some(rec) => {
          let p = pred(rec)
          match mode {
            BoolAggMode::Every(not_empty~) =>
              if !p {
                @runtime.IncrementalPlan::FullRecompute(
                  "Every: deleted false member may restore truth",
                )
              } else if not_empty {
                @runtime.IncrementalPlan::FullRecompute(
                  "Every(not_empty): deleted true member may empty collection",
                )
              } else {
                @runtime.IncrementalPlan::Incremental(dep_keys, true)
              }
            BoolAggMode::Any =>
              if p {
                @runtime.IncrementalPlan::FullRecompute(
                  "Any: deleted true member may clear match",
                )
              } else {
                record_skip("Any: deleted false member cannot flip result")
              }
          }
        }
      }
    @core.MutationEventKind::Update =>
      match (event.old_record, event.record) {
        (Some(old_rec), Some(new_rec)) => {
          let old_p = pred(old_rec)
          let new_p = pred(new_rec)
          match mode {
            BoolAggMode::Every(_) =>
              if old_p && !new_p {
                @runtime.IncrementalPlan::Incremental(dep_keys, true)
              } else if !old_p && new_p {
                @runtime.IncrementalPlan::FullRecompute(
                  "Every: member transitioned false -> true",
                )
              } else {
                record_skip("Every: member predicate unchanged")
              }
            BoolAggMode::Any =>
              if !old_p && new_p {
                @runtime.IncrementalPlan::Incremental(dep_keys, true)
              } else if old_p && !new_p {
                @runtime.IncrementalPlan::FullRecompute(
                  "Any: member transitioned true -> false",
                )
              } else {
                record_skip("Any: member predicate unchanged")
              }
          }
        }
        _ =>
          @runtime.IncrementalPlan::FullRecompute(
            "missing before/after snapshots for update",
          )
      }
    @core.MutationEventKind::Any =>
      @runtime.IncrementalPlan::FullRecompute("generic mutation event")
  }
}

///|
/// Single authoritative `plan_incremental` shared across `Every` and `Any`.
/// Explicitly returns `IncrementalPlan::FullRecompute(...)` on irreversible boundaries
/// whenever detectable from the event snapshot, and `Incremental` only when
/// short-circuit evaluation or single-row O(1) lookup can decide or fall back.
fn plan_bool_agg_incremental(
  mode : BoolAggMode,
  record_name : String,
  binding : AggRelationBinding,
  match_exp : @core.BoolExp?,
  local_filter_keys : Array[String],
  attribute_query : Array[String],
  has_callback : Bool,
  opt_callback : ((@storage.Record) -> Bool)?,
  filter_is_local : Bool,
  nested_filter_deps : Array[NestedDepRule],
  inline_host_needs_target : Bool,
  trace : ExecutionTrace,
  event : @storage.RecordMutationEvent,
) -> @runtime.IncrementalPlan {
  let record_skip = fn(reason : String) -> @runtime.IncrementalPlan {
    trace.record_skip()
    @runtime.IncrementalPlan::Skip(reason)
  }
  if nested_deps_trigger_event(nested_filter_deps, event) {
    return @runtime.IncrementalPlan::FullRecompute(
      "nested relation filter dependency changed",
    )
  }

  let watched_local : Array[String] = []
  for fk in local_filter_keys {
    push_unique_str(watched_local, fk)
  }
  for aq in attribute_query {
    let (_s, inner) = parse_field_prefix(aq)
    push_unique_str(watched_local, top_level_segment(inner))
  }
  let callback_unbounded_fields = has_callback && attribute_query.length() == 0

  let local_pred_opt : ((@storage.Record) -> Bool)? = if !has_callback {
    Some(fn(rec) {
      match match_exp {
        None => true
        Some(expr) => eval_record_bool_exp(expr, rec)
      }
    })
  } else {
    match opt_callback {
      Some(cb) =>
        Some(fn(rec) {
          let ok_exp = match match_exp {
            None => true
            Some(expr) => eval_record_bool_exp(expr, rec)
          }
          ok_exp && cb(rec)
        })
      None => None
    }
  }

  match binding {
    AggRelationBinding::Unbound => {
      if event.record_name != record_name {
        return record_skip("unrelated record")
      }
      if !filter_is_local {
        return match event.kind {
          @core.MutationEventKind::Update if !callback_unbounded_fields &&
            (
              watched_local.length() == 0 ||
              (
                event.changed_keys.length() > 0 &&
                !keys_intersect(event.changed_keys, watched_local)
              )
            ) =>
            record_skip(
              "update does not affect nested bool aggregate predicate",
            )
          _ =>
            @runtime.IncrementalPlan::FullRecompute(
              "bool aggregate predicate references nested relation path",
            )
        }
      }
      if event.kind == @core.MutationEventKind::Update &&
        !callback_unbounded_fields &&
        (
          watched_local.length() == 0 ||
          (
            event.changed_keys.length() > 0 &&
            !keys_intersect(event.changed_keys, watched_local)
          )
        ) {
        return record_skip("update does not affect bool aggregate predicate")
      }
      match local_pred_opt {
        None =>
          @runtime.IncrementalPlan::FullRecompute(
            "unregistered bool aggregate callback",
          )
        Some(pred) => {
          let dep_keys = if event.kind == @core.MutationEventKind::Update {
            watched_local
          } else {
            []
          }
          plan_single_bool_event(mode, dep_keys, pred, trace, event)
        }
      }
    }
    AggRelationBinding::InlineFkChild(child_entity~, fk_property~, ..) => {
      if event.record_name != child_entity {
        return record_skip("unrelated record")
      }
      if !filter_is_local {
        return match event.kind {
          @core.MutationEventKind::Update if !callback_unbounded_fields &&
            event.changed_keys.length() > 0 &&
            !event.changed_keys.contains(fk_property) &&
            !keys_intersect(event.changed_keys, watched_local) =>
            record_skip(
              "update does not affect relation fk or nested bool predicate",
            )
          _ =>
            @runtime.IncrementalPlan::FullRecompute(
              "bool aggregate predicate references nested relation path",
            )
        }
      }
      let pred = match local_pred_opt {
        Some(p) => p
        None =>
          return @runtime.IncrementalPlan::FullRecompute(
            "unregistered bool aggregate callback",
          )
      }
      match event.kind {
        @core.MutationEventKind::Create =>
          match event.record {
            None =>
              @runtime.IncrementalPlan::FullRecompute(
                "missing created child snapshot",
              )
            Some(rec) =>
              if record_field_id(rec, fk_property) is None {
                record_skip("created child has null fk")
              } else {
                plan_single_bool_event(mode, [fk_property], pred, trace, event)
              }
          }
        @core.MutationEventKind::Delete =>
          match event.old_record {
            None =>
              @runtime.IncrementalPlan::FullRecompute(
                "missing deleted child snapshot",
              )
            Some(rec) =>
              if record_field_id(rec, fk_property) is None {
                record_skip("deleted child had null fk")
              } else {
                plan_single_bool_event(mode, [fk_property], pred, trace, event)
              }
          }
        @core.MutationEventKind::Update => {
          let touches_fk = event.changed_keys.length() == 0 ||
            event.changed_keys.contains(fk_property)
          let touches_filter = callback_unbounded_fields ||
            (
              watched_local.length() > 0 &&
              (
                event.changed_keys.length() == 0 ||
                keys_intersect(event.changed_keys, watched_local)
              )
            )
          if !touches_fk && !touches_filter {
            return record_skip(
              "update does not affect relation fk or bool aggregate predicate",
            )
          }
          match (event.old_record, event.record) {
            (Some(old_rec), Some(new_rec)) => {
              let old_fk = record_field_id(old_rec, fk_property)
              let new_fk = record_field_id(new_rec, fk_property)
              if old_fk == new_fk {
                if old_fk is None {
                  record_skip("child unattached before and after update")
                } else {
                  plan_single_bool_event(
                    mode,
                    [fk_property],
                    pred,
                    trace,
                    event,
                  )
                }
              } else {
                let old_p = pred(old_rec)
                let new_p = pred(new_rec)
                match mode {
                  BoolAggMode::Every(not_empty~) =>
                    if old_fk is Some(_) && (!old_p || not_empty) {
                      @runtime.IncrementalPlan::FullRecompute(
                        "Every: fk rebind removed false member or may empty not_empty host",
                      )
                    } else {
                      @runtime.IncrementalPlan::Incremental([fk_property], true)
                    }
                  BoolAggMode::Any =>
                    if old_fk is Some(_) && old_p {
                      @runtime.IncrementalPlan::FullRecompute(
                        "Any: fk rebind removed true member from host",
                      )
                    } else if new_fk is Some(_) && new_p {
                      @runtime.IncrementalPlan::Incremental([fk_property], true)
                    } else {
                      record_skip("Any: fk rebind only moved false member")
                    }
                }
              }
            }
            _ =>
              @runtime.IncrementalPlan::FullRecompute(
                "missing before/after child snapshots",
              )
          }
        }
        @core.MutationEventKind::Any =>
          @runtime.IncrementalPlan::FullRecompute("generic mutation event")
      }
    }
    AggRelationBinding::InlineFkHost(
      host_entity~,
      fk_property~,
      target_entity~,
      target_is_view~,
      ..
    ) => {
      let needs_target = inline_host_needs_target || target_is_view
      let is_host = event.record_name == host_entity
      let is_target = needs_target && event.record_name == target_entity
      if !is_host && !is_target {
        return record_skip("unrelated record")
      }
      if !filter_is_local {
        return @runtime.IncrementalPlan::FullRecompute(
          "inline host bool aggregate predicate references nested relation path",
        )
      }
      if is_host {
        match event.kind {
          @core.MutationEventKind::Create | @core.MutationEventKind::Delete =>
            @runtime.IncrementalPlan::Incremental([fk_property], true)
          @core.MutationEventKind::Update => {
            let touches_host_fk = event.changed_keys.length() == 0 ||
              event.changed_keys.contains(fk_property)
            if !touches_host_fk {
              record_skip("update does not affect inline host fk")
            } else {
              match (event.old_record, event.record) {
                (Some(o), Some(n)) if record_field_id(o, fk_property) ==
                  record_field_id(n, fk_property) =>
                  record_skip("inline host fk unchanged")
                _ => @runtime.IncrementalPlan::Incremental([fk_property], true)
              }
            }
          }
          @core.MutationEventKind::Any =>
            @runtime.IncrementalPlan::FullRecompute("generic mutation event")
        }
      } else {
        if event.kind == @core.MutationEventKind::Update &&
          !callback_unbounded_fields &&
          (
            watched_local.length() == 0 ||
            (
              event.changed_keys.length() > 0 &&
              !keys_intersect(event.changed_keys, watched_local)
            )
          ) {
          return record_skip(
            "update does not affect inline host target bool predicate",
          )
        }
        match local_pred_opt {
          None =>
            @runtime.IncrementalPlan::FullRecompute(
              "unregistered bool aggregate callback",
            )
          Some(pred) =>
            plan_single_bool_event(mode, [fk_property], pred, trace, event)
        }
      }
    }
    AggRelationBinding::JoinTableLink(
      relation_name~,
      target_entity~,
      needs_target_record~,
      link_watched_fields~,
      target_watched_fields~,
      ..
    ) => {
      let is_rel = event.record_name == relation_name
      let is_target = needs_target_record && event.record_name == target_entity
      if !is_rel && !is_target {
        return record_skip("unrelated record")
      }
      if !filter_is_local {
        match event.kind {
          @core.MutationEventKind::Update if !callback_unbounded_fields &&
            event.changed_keys.length() > 0 => {
            let rel_hit = is_rel &&
              link_watched_fields.length() > 0 &&
              keys_intersect(event.changed_keys, link_watched_fields)
            let tgt_hit = is_target &&
              target_watched_fields.length() > 0 &&
              keys_intersect(event.changed_keys, target_watched_fields)
            if !rel_hit && !tgt_hit {
              return record_skip(
                "update does not affect nested join-table bool predicate",
              )
            }
          }
          _ => ()
        }
        return @runtime.IncrementalPlan::FullRecompute(
          "join-table bool aggregate predicate references nested relation path",
        )
      }
      if !needs_target_record {
        // Pure link-table predicate: link snapshot contains all fields needed by plan_incremental.
        let pred = match local_pred_opt {
          Some(p) => p
          None =>
            return @runtime.IncrementalPlan::FullRecompute(
              "unregistered bool aggregate callback",
            )
        }
        if event.kind == @core.MutationEventKind::Update {
          let endpoints_changed = match (event.old_record, event.record) {
            (Some(o), Some(n)) =>
              record_field_id(o, "source_id") != record_field_id(n, "source_id") ||
              record_field_id(o, "target_id") != record_field_id(n, "target_id")
            _ => false
          }
          if endpoints_changed {
            return @runtime.IncrementalPlan::FullRecompute(
              "join-table link endpoints changed",
            )
          }
          let link_relevant = callback_unbounded_fields ||
            (
              link_watched_fields.length() > 0 &&
              (
                event.changed_keys.length() == 0 ||
                keys_intersect(event.changed_keys, link_watched_fields)
              )
            )
          if !link_relevant {
            return record_skip(
              "join-table link update does not affect bool predicate",
            )
          }
        }
        plan_single_bool_event(
          mode,
          link_watched_fields.copy(),
          pred,
          trace,
          event,
        )
      } else if is_rel {
        match event.kind {
          @core.MutationEventKind::Create | @core.MutationEventKind::Delete =>
            @runtime.IncrementalPlan::Incremental([], true)
          @core.MutationEventKind::Update => {
            let endpoints_changed = match (event.old_record, event.record) {
              (Some(o), Some(n)) =>
                record_field_id(o, "source_id") !=
                record_field_id(n, "source_id") ||
                record_field_id(o, "target_id") !=
                record_field_id(n, "target_id")
              _ => false
            }
            if endpoints_changed {
              return @runtime.IncrementalPlan::FullRecompute(
                "join-table link endpoints changed",
              )
            }
            let link_relevant = callback_unbounded_fields ||
              (
                link_watched_fields.length() > 0 &&
                (
                  event.changed_keys.length() == 0 ||
                  keys_intersect(event.changed_keys, link_watched_fields)
                )
              )
            if !link_relevant {
              record_skip(
                "join-table link update does not affect bool predicate",
              )
            } else {
              @runtime.IncrementalPlan::Incremental(
                link_watched_fields.copy(),
                true,
              )
            }
          }
          @core.MutationEventKind::Any =>
            @runtime.IncrementalPlan::FullRecompute("generic mutation event")
        }
      } else {
        match event.kind {
          @core.MutationEventKind::Create | @core.MutationEventKind::Delete =>
            @runtime.IncrementalPlan::Incremental([], true)
          @core.MutationEventKind::Update => {
            let target_relevant = callback_unbounded_fields ||
              (
                target_watched_fields.length() > 0 &&
                (
                  event.changed_keys.length() == 0 ||
                  keys_intersect(event.changed_keys, target_watched_fields)
                )
              )
            if !target_relevant {
              record_skip(
                "join-table target update does not affect bool predicate",
              )
            } else {
              @runtime.IncrementalPlan::Incremental(
                target_watched_fields.copy(),
                true,
              )
            }
          }
          @core.MutationEventKind::Any =>
            @runtime.IncrementalPlan::FullRecompute("generic mutation event")
        }
      }
    }
  }
}

///|
/// Unified `compute_full` engine shared across `Every` and `Any`.
/// Always evaluates the predicate against the FULL collection membership (never
/// pushing `match_exp` as a collection pre-filter that would hide `false` members).
async fn compute_bool_agg_full(
  mode : BoolAggMode,
  handle_id : String,
  record_name : String,
  binding : AggRelationBinding,
  match_exp : @core.BoolExp?,
  filter_is_local : Bool,
  inline_host_needs_target : Bool,
  ctx : @runtime.ComputationContext,
  host_id : String?,
  item_predicate : (@storage.Record) -> Bool,
) -> Bool raise @runtime.RuntimeError {
  let eval_rows_local = fn(
    rows : Array[@storage.Record],
    expr_opt : @core.BoolExp?,
  ) -> (Int64, Int64) {
    let mut total = 0L
    let mut matched = 0L
    for row in rows {
      total = total + 1L
      let ok_exp = match expr_opt {
        None => true
        Some(expr) => eval_record_bool_exp(expr, row)
      }
      if ok_exp && item_predicate(row) {
        matched = matched + 1L
      }
    }
    (total, matched)
  }

  let eval_entity_rows = async fn(
    entity_name : String,
    scope_match : @storage.MatchExp,
  ) -> (Int64, Int64) raise @runtime.RuntimeError {
    let all_rows = ctx.find_records(entity_name, match_exp=scope_match)
    if all_rows.length() == 0 {
      return (0L, 0L)
    }
    match match_exp {
      None => eval_rows_local(all_rows, None)
      Some(expr) =>
        if filter_is_local {
          eval_rows_local(all_rows, Some(expr))
        } else {
          match compile_bool_exp_to_match_exp(expr) {
            Some(sql_filter) => {
              let combined = match scope_match {
                @storage.MatchExp::All => sql_filter
                _ => @storage.MatchExp::And(scope_match, sql_filter)
              }
              let matched_rows = ctx.find_records(
                entity_name,
                match_exp=combined,
                query=@storage.AttributeQuery::Fields(["id"]),
              )
              let matched_ids : Map[String, Bool] = Map([])
              for mr in matched_rows {
                match mr.id() {
                  Some(mid) => matched_ids.set(mid, true)
                  None => ()
                }
              }
              let mut total = 0L
              let mut matched = 0L
              for row in all_rows {
                total = total + 1L
                let ok_exp = match row.id() {
                  Some(rid) => matched_ids.contains(rid)
                  None => false
                }
                if ok_exp && item_predicate(row) {
                  matched = matched + 1L
                }
              }
              (total, matched)
            }
            None => eval_rows_local(all_rows, Some(expr))
          }
        }
    }
  }

  let (total, matched) : (Int64, Int64) = match binding {
    AggRelationBinding::Unbound =>
      if ctx.storage.table_map.is_entity_or_entity_view(record_name) {
        eval_entity_rows(record_name, @storage.MatchExp::All)
      } else if ctx.storage.table_map.is_relation_or_relation_view(record_name) {
        eval_rows_local(ctx.find_relations(record_name), match_exp)
      } else {
        raise @runtime.RuntimeError::ComputationFailed(
          computation=handle_id,
          message="unknown bool aggregation source record: " + record_name,
        )
      }
    AggRelationBinding::InlineFkChild(child_entity~, fk_property~, ..) =>
      match host_id {
        None => (0L, 0L)
        Some(hid) => {
          let fk_match = @storage.MatchExp::Eq(
            fk_property,
            @driver.SqlValue::Text(hid),
          )
          eval_entity_rows(child_entity, fk_match)
        }
      }
    AggRelationBinding::InlineFkHost(
      host_entity~,
      fk_property~,
      target_entity~,
      target_is_view~,
      ..
    ) =>
      match host_id {
        None => (0L, 0L)
        Some(hid) =>
          match
            ctx.find_one(
              host_entity,
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(hid)),
            ) {
            None => (0L, 0L)
            Some(host_rec) =>
              match record_field_id(host_rec, fk_property) {
                None => (0L, 0L)
                Some(target_id) =>
                  if !inline_host_needs_target && !target_is_view {
                    (1L, 1L)
                  } else {
                    let id_match = @storage.MatchExp::Eq(
                      "id",
                      @driver.SqlValue::Text(target_id),
                    )
                    eval_entity_rows(target_entity, id_match)
                  }
              }
          }
      }
    AggRelationBinding::JoinTableLink(
      relation_name~,
      direction~,
      target_entity~,
      is_symmetric~,
      needs_target_record~,
      prefer_target_fields~,
      ..
    ) =>
      match host_id {
        None => (0L, 0L)
        Some(hid) => {
          let links = fetch_join_links_for_host(
            ctx, relation_name, direction, is_symmetric, hid,
          )
          if !needs_target_record {
            eval_rows_local(links, match_exp)
          } else if links.length() == 0 {
            (0L, 0L)
          } else {
            let other_ids : Array[String] = []
            for l in links {
              match link_other_endpoint_id(l, hid, direction, is_symmetric) {
                Some(oid) => push_unique_str(other_ids, oid)
                None => ()
              }
            }
            let targets_by_id : Map[String, @storage.Record] = Map([])
            let mut nested_atom_sets : Array[Map[String, Bool]?] = []
            if other_ids.length() > 0 {
              let in_vals = other_ids.map(fn(s) { @driver.SqlValue::Text(s) })
              let in_match = @storage.MatchExp::In("id", in_vals)
              let fetched_targets = ctx.find_records(
                target_entity,
                match_exp=in_match,
              )
              for t in fetched_targets {
                match t.id() {
                  Some(tid) => targets_by_id.set(tid, t)
                  None => ()
                }
              }
              if !filter_is_local {
                match match_exp {
                  Some(expr) =>
                    nested_atom_sets = precompute_join_nested_atoms(
                      ctx, target_entity, other_ids, direction, is_symmetric, expr,
                    )
                  None => ()
                }
              }
            }
            let mut tot = 0L
            let mut mat = 0L
            for l in links {
              match link_other_endpoint_id(l, hid, direction, is_symmetric) {
                Some(oid) =>
                  match targets_by_id.get(oid) {
                    Some(t_rec) => {
                      tot = tot + 1L
                      let merged = merge_link_and_target_record(
                        l, t_rec, direction, is_symmetric, prefer_target_fields,
                      )
                      let ok_filter = match match_exp {
                        None => true
                        Some(expr) =>
                          if filter_is_local {
                            eval_record_bool_exp(expr, merged)
                          } else {
                            let mut idx = 0
                            eval_bool_exp_with_atom_eval(expr, fn(atom) {
                              let cur = idx
                              idx = idx + 1
                              if cur < nested_atom_sets.length() {
                                match nested_atom_sets[cur] {
                                  Some(mset) =>
                                    if mset.contains(oid) {
                                      return TriBool::True
                                    } else {
                                      return TriBool::False
                                    }
                                  None => ()
                                }
                              }
                              eval_match_op_tri(
                                extract_field_from_record(merged, atom.key),
                                atom.op,
                              )
                            })
                          }
                      }
                      if ok_filter && item_predicate(merged) {
                        mat = mat + 1L
                      }
                    }
                    None => ()
                  }
                None => ()
              }
            }
            (tot, mat)
          }
        }
      }
  }
  bool_agg_eval_counts(mode, total, matched)
}

///|
/// Unified O(1) short-circuit incremental engine shared across `Every` and `Any`.
/// Strictly forbids full table scans; irreversible boundaries return
/// `ComputationOutput::FullRecomputeFallback` so the scheduler runs `compute_full`.
async fn compute_bool_agg_incremental(
  mode : BoolAggMode,
  target_scope : @runtime.ComputationTarget,
  binding : AggRelationBinding,
  match_exp : @core.BoolExp?,
  inline_host_needs_target : Bool,
  trace : ExecutionTrace,
  ctx : @runtime.ComputationContext,
  event : @storage.RecordMutationEvent,
  host_id : String?,
  last_value : @driver.SqlValue?,
  item_predicate : (@storage.Record) -> Bool,
) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
  let last_bool = match (target_scope, last_value) {
    (_, Some(@driver.SqlValue::Bool(b))) => b
    (_, Some(@driver.SqlValue::Int(i))) => i != 0L
    (@runtime.ComputationTarget::Property(..), None) => {
      trace.record_skip()
      return @runtime.ComputationOutput::Skip
    }
    _ =>
      return @runtime.ComputationOutput::FullRecomputeFallback(
        "missing persisted boolean baseline for incremental bool aggregation",
      )
  }

  let matches_local = fn(rec : @storage.Record) -> Bool {
    let ok_filter = match match_exp {
      None => true
      Some(expr) => eval_record_bool_exp(expr, rec)
    }
    ok_filter && item_predicate(rec)
  }

  match binding {
    AggRelationBinding::Unbound => {
      let (old_state, new_state) : (Bool?, Bool?) = match event.kind {
        @core.MutationEventKind::Create =>
          match event.record {
            Some(rec) => (None, Some(matches_local(rec)))
            None =>
              return @runtime.ComputationOutput::FullRecomputeFallback(
                "missing created record snapshot",
              )
          }
        @core.MutationEventKind::Delete =>
          match event.old_record {
            Some(rec) => (Some(matches_local(rec)), None)
            None =>
              return @runtime.ComputationOutput::FullRecomputeFallback(
                "missing deleted record snapshot",
              )
          }
        @core.MutationEventKind::Update =>
          match (event.old_record, event.record) {
            (Some(old_rec), Some(new_rec)) =>
              (Some(matches_local(old_rec)), Some(matches_local(new_rec)))
            _ =>
              return @runtime.ComputationOutput::FullRecomputeFallback(
                "missing before/after snapshots for update",
              )
          }
        @core.MutationEventKind::Any =>
          return @runtime.ComputationOutput::FullRecomputeFallback(
            "generic mutation event",
          )
      }
      emit_bool_transition(
        apply_bool_transition(mode, last_bool, old_state, new_state),
        last_bool,
        trace,
      )
    }
    AggRelationBinding::InlineFkChild(fk_property~, ..) => {
      let hid = match host_id {
        Some(h) => h
        None =>
          return @runtime.ComputationOutput::FullRecomputeFallback(
            "missing host_id for InlineFkChild",
          )
      }
      let eval_for_host = fn(rec : @storage.Record) -> Bool? {
        if record_field_equals_id(rec, fk_property, hid) {
          Some(matches_local(rec))
        } else {
          None
        }
      }
      let (old_state, new_state) : (Bool?, Bool?) = match event.kind {
        @core.MutationEventKind::Create =>
          match event.record {
            Some(rec) => (None, eval_for_host(rec))
            None =>
              return @runtime.ComputationOutput::FullRecomputeFallback(
                "missing created child snapshot",
              )
          }
        @core.MutationEventKind::Delete =>
          match event.old_record {
            Some(rec) => (eval_for_host(rec), None)
            None =>
              return @runtime.ComputationOutput::FullRecomputeFallback(
                "missing deleted child snapshot",
              )
          }
        @core.MutationEventKind::Update =>
          match (event.old_record, event.record) {
            (Some(old_rec), Some(new_rec)) =>
              (eval_for_host(old_rec), eval_for_host(new_rec))
            _ =>
              return @runtime.ComputationOutput::FullRecomputeFallback(
                "missing before/after child snapshots",
              )
          }
        @core.MutationEventKind::Any =>
          return @runtime.ComputationOutput::FullRecomputeFallback(
            "generic mutation event",
          )
      }
      emit_bool_transition(
        apply_bool_transition(mode, last_bool, old_state, new_state),
        last_bool,
        trace,
      )
    }
    AggRelationBinding::InlineFkHost(
      host_entity~,
      fk_property~,
      target_entity~,
      target_is_view~,
      ..
    ) => {
      let hid = match host_id {
        Some(h) => h
        None =>
          return @runtime.ComputationOutput::FullRecomputeFallback(
            "missing host_id for InlineFkHost",
          )
      }
      if event.record_name == target_entity && event.record_id.length() > 0 {
        let (old_state, new_state) : (Bool?, Bool?) = match event.kind {
          @core.MutationEventKind::Create =>
            match event.record {
              Some(t_rec) => (None, Some(matches_local(t_rec)))
              None =>
                return @runtime.ComputationOutput::FullRecomputeFallback(
                  "missing created target snapshot",
                )
            }
          @core.MutationEventKind::Delete =>
            match event.old_record {
              Some(t_rec) => (Some(matches_local(t_rec)), None)
              None =>
                return @runtime.ComputationOutput::FullRecomputeFallback(
                  "missing deleted target snapshot",
                )
            }
          @core.MutationEventKind::Update =>
            match (event.old_record, event.record) {
              (Some(old_t), Some(new_t)) =>
                (Some(matches_local(old_t)), Some(matches_local(new_t)))
              _ =>
                return @runtime.ComputationOutput::FullRecomputeFallback(
                  "missing before/after target snapshots",
                )
            }
          @core.MutationEventKind::Any =>
            return @runtime.ComputationOutput::FullRecomputeFallback(
              "generic mutation event",
            )
        }
        return emit_bool_transition(
          apply_bool_transition(mode, last_bool, old_state, new_state),
          last_bool,
          trace,
        )
      }
      // Host record mutated: at most 1 related target exists; resolve via 1-2 O(1) PK lookups.
      let host_rec_opt = if event.record_name == host_entity &&
        event.record_id == hid {
        match event.kind {
          @core.MutationEventKind::Delete => None
          _ =>
            match event.record {
              Some(r) => Some(r)
              None =>
                ctx.find_one(
                  host_entity,
                  @storage.MatchExp::Eq("id", @driver.SqlValue::Text(hid)),
                )
            }
        }
      } else {
        ctx.find_one(
          host_entity,
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(hid)),
        )
      }
      let (total, matched) : (Int64, Int64) = match host_rec_opt {
        None => (0L, 0L)
        Some(host_rec) =>
          match record_field_id(host_rec, fk_property) {
            None => (0L, 0L)
            Some(tid) =>
              if !inline_host_needs_target && !target_is_view {
                (1L, 1L)
              } else {
                match
                  ctx.find_one(
                    target_entity,
                    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tid)),
                  ) {
                  Some(t_rec) =>
                    if matches_local(t_rec) {
                      (1L, 1L)
                    } else {
                      (1L, 0L)
                    }
                  None => (0L, 0L)
                }
              }
          }
      }
      let next_bool = bool_agg_eval_counts(mode, total, matched)
      if next_bool == last_bool {
        trace.record_skip()
        @runtime.ComputationOutput::Skip
      } else {
        trace.record_incremental()
        @runtime.ComputationOutput::Value(@driver.SqlValue::Bool(next_bool))
      }
    }
    AggRelationBinding::JoinTableLink(
      relation_name~,
      direction~,
      target_entity~,
      is_symmetric~,
      needs_target_record~,
      prefer_target_fields~,
      ..
    ) => {
      let hid = match host_id {
        Some(h) => h
        None =>
          return @runtime.ComputationOutput::FullRecomputeFallback(
            "missing host_id for JoinTableLink",
          )
      }
      if !needs_target_record {
        // Pure zero-DB-query link snapshot evaluation.
        let eval_link = fn(rec : @storage.Record) -> Bool? {
          if link_belongs_to_host(rec, hid, direction, is_symmetric) {
            Some(matches_local(rec))
          } else {
            None
          }
        }
        let (old_state, new_state) : (Bool?, Bool?) = match event.kind {
          @core.MutationEventKind::Create =>
            match event.record {
              Some(rec) => (None, eval_link(rec))
              None =>
                return @runtime.ComputationOutput::FullRecomputeFallback(
                  "missing created link snapshot",
                )
            }
          @core.MutationEventKind::Delete =>
            match event.old_record {
              Some(rec) => (eval_link(rec), None)
              None =>
                return @runtime.ComputationOutput::FullRecomputeFallback(
                  "missing deleted link snapshot",
                )
            }
          @core.MutationEventKind::Update =>
            match (event.old_record, event.record) {
              (Some(old_rec), Some(new_rec)) =>
                (eval_link(old_rec), eval_link(new_rec))
              _ =>
                return @runtime.ComputationOutput::FullRecomputeFallback(
                  "missing before/after link snapshots",
                )
            }
          @core.MutationEventKind::Any =>
            return @runtime.ComputationOutput::FullRecomputeFallback(
              "generic mutation event",
            )
        }
        emit_bool_transition(
          apply_bool_transition(mode, last_bool, old_state, new_state),
          last_bool,
          trace,
        )
      } else if event.record_name == relation_name {
        // Cross-entity JoinTableLink: link mutated -> O(1) target PK lookup.
        let eval_merged_link = async fn(
          link_rec : @storage.Record,
          allow_missing_target_as_none : Bool,
        ) -> (Bool, Bool?) raise @runtime.RuntimeError {
          if !link_belongs_to_host(link_rec, hid, direction, is_symmetric) {
            return (true, None)
          }
          match link_other_endpoint_id(link_rec, hid, direction, is_symmetric) {
            None => (true, None)
            Some(oid) =>
              match
                ctx.find_one(
                  target_entity,
                  @storage.MatchExp::Eq("id", @driver.SqlValue::Text(oid)),
                ) {
                Some(t_rec) => {
                  let merged = merge_link_and_target_record(
                    link_rec, t_rec, direction, is_symmetric, prefer_target_fields,
                  )
                  (true, Some(matches_local(merged)))
                }
                None =>
                  if allow_missing_target_as_none {
                    (true, None)
                  } else {
                    (false, None)
                  }
              }
          }
        }
        let (old_state, new_state) : (Bool?, Bool?) = match event.kind {
          @core.MutationEventKind::Create =>
            match event.record {
              Some(link_rec) => {
                let (_ok, st) = eval_merged_link(link_rec, true)
                (None, st)
              }
              None =>
                return @runtime.ComputationOutput::FullRecomputeFallback(
                  "missing created link snapshot",
                )
            }
          @core.MutationEventKind::Delete =>
            match event.old_record {
              Some(link_rec) => {
                // On link delete, if the target row is already gone (e.g. cascade delete),
                // we cannot observe its pre-delete fields: fall back explicitly to compute_full.
                let (ok, st) = eval_merged_link(link_rec, false)
                if !ok {
                  return @runtime.ComputationOutput::FullRecomputeFallback(
                    "target missing during join link delete",
                  )
                }
                (st, None)
              }
              None =>
                return @runtime.ComputationOutput::FullRecomputeFallback(
                  "missing deleted link snapshot",
                )
            }
          @core.MutationEventKind::Update =>
            match (event.old_record, event.record) {
              (Some(old_link), Some(new_link)) => {
                let (_ok1, old_st) = eval_merged_link(old_link, true)
                let (_ok2, new_st) = eval_merged_link(new_link, true)
                (old_st, new_st)
              }
              _ =>
                return @runtime.ComputationOutput::FullRecomputeFallback(
                  "missing before/after link snapshots",
                )
            }
          @core.MutationEventKind::Any =>
            return @runtime.ComputationOutput::FullRecomputeFallback(
              "generic mutation event",
            )
        }
        emit_bool_transition(
          apply_bool_transition(mode, last_bool, old_state, new_state),
          last_bool,
          trace,
        )
      } else if event.record_name == target_entity &&
        event.record_id.length() > 0 {
        // Target entity mutated: O(1) single-edge lookup between (hid, target_id).
        let edges = fetch_join_links_between(
          ctx,
          relation_name,
          direction,
          is_symmetric,
          hid,
          event.record_id,
        )
        if edges.length() == 0 {
          trace.record_skip()
          return @runtime.ComputationOutput::Skip
        }
        let mut short_circuit : Bool? = None
        let mut saw_preserve = false
        for edge in edges {
          let old_st : Bool? = match event.kind {
            @core.MutationEventKind::Create => None
            _ =>
              match event.old_record {
                Some(old_t) => {
                  let merged = merge_link_and_target_record(
                    edge, old_t, direction, is_symmetric, prefer_target_fields,
                  )
                  Some(matches_local(merged))
                }
                None =>
                  return @runtime.ComputationOutput::FullRecomputeFallback(
                    "missing old target snapshot during join target update",
                  )
              }
          }
          let new_st : Bool? = match event.kind {
            @core.MutationEventKind::Delete => None
            _ =>
              match event.record {
                Some(new_t) => {
                  let merged = merge_link_and_target_record(
                    edge, new_t, direction, is_symmetric, prefer_target_fields,
                  )
                  Some(matches_local(merged))
                }
                None =>
                  return @runtime.ComputationOutput::FullRecomputeFallback(
                    "missing new target snapshot during join target update",
                  )
              }
          }
          match apply_bool_transition(mode, last_bool, old_st, new_st) {
            BoolTransitionResult::NeedsFullRecompute(reason) =>
              return @runtime.ComputationOutput::FullRecomputeFallback(reason)
            BoolTransitionResult::ShortCircuitValue(v) =>
              short_circuit = Some(v)
            BoolTransitionResult::PreserveLast => saw_preserve = true
            BoolTransitionResult::NoOpSkip => ()
          }
        }
        let combined = match short_circuit {
          Some(v) => BoolTransitionResult::ShortCircuitValue(v)
          None =>
            if saw_preserve {
              BoolTransitionResult::PreserveLast
            } else {
              BoolTransitionResult::NoOpSkip
            }
        }
        emit_bool_transition(combined, last_bool, trace)
      } else {
        trace.record_skip()
        @runtime.ComputationOutput::Skip
      }
    }
  }
}

///|
/// Data-based `Every` computation handle supporting `Global` and `Property`
/// scopes, `not_empty = false/true` empty-set semantics, declarative 3VL
/// `match_exp`, custom predicates, short-circuit incremental updates, and
/// explicit `IncrementalPlan::FullRecompute` / `FullRecomputeFallback` on
/// irreversible boundaries.
pub struct EveryHandle {
  priv handle_id : String
  priv target_scope : @runtime.ComputationTarget
  priv spec : @core.EverySpec
  priv binding : AggRelationBinding
  priv local_filter_keys : Array[String]
  priv filter_is_local : Bool
  priv nested_filter_deps : Array[NestedDepRule]
  priv callbacks : ComputationCallbacks?
  trace : ExecutionTrace
}

///|
fn EveryHandle::from_table_map(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.EverySpec,
  table_map : @storage.EntityToTableMap?,
  trace : ExecutionTrace,
  callbacks : ComputationCallbacks?,
) -> EveryHandle {
  let binding = resolve_agg_binding(
    target,
    spec.record_name,
    spec.property_name,
    spec.match_exp,
    [],
    spec.attribute_query,
    spec.callback_name is Some(_),
    table_map,
  )
  let (local_filter_keys, filter_is_local, nested_filter_deps) = analyze_agg_filter(
    binding,
    spec.record_name,
    spec.match_exp,
    table_map,
  )
  {
    handle_id: id,
    target_scope: target,
    spec,
    binding,
    local_filter_keys,
    filter_is_local,
    nested_filter_deps,
    callbacks,
    trace,
  }
}

///|
pub fn EveryHandle::new(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.EverySpec,
  schema~ : @core.Schema? = None,
  trace~ : ExecutionTrace? = None,
  callbacks~ : ComputationCallbacks? = None,
) -> EveryHandle {
  let table_map = match schema {
    Some(s) => Some(@storage.EntityToTableMap::from_schema(s))
    None => None
  }
  let t = match trace {
    Some(existing) => existing
    None => ExecutionTrace::new()
  }
  EveryHandle::from_table_map(id, target, spec, table_map, t, callbacks)
}

///|
fn EveryHandle::inline_host_needs_target(self : EveryHandle) -> Bool {
  self.spec.match_exp is Some(_) || self.spec.callback_name is Some(_)
}

///|
fn EveryHandle::lookup_callback(
  self : EveryHandle,
) -> ((@storage.Record) -> Bool)? {
  match (self.spec.callback_name, self.callbacks) {
    (Some(cb_name), Some(cbs)) => cbs.get_every_predicate(cb_name)
    _ => None
  }
}

///|
fn EveryHandle::resolve_predicate(
  self : EveryHandle,
) -> ((@storage.Record) -> Bool) raise @runtime.RuntimeError {
  match self.spec.callback_name {
    None => fn(_rec) { true }
    Some(cb_name) =>
      match self.lookup_callback() {
        Some(f) => f
        None =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=self.handle_id,
            message="unregistered Every callback: " + cb_name,
          )
      }
  }
}

///|
pub impl @runtime.ComputationHandle for EveryHandle with fn id(self) {
  self.handle_id
}

///|
pub impl @runtime.ComputationHandle for EveryHandle with fn target(self) {
  self.target_scope
}

///|
pub impl @runtime.ComputationHandle for EveryHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
pub impl @runtime.ComputationHandle for EveryHandle with fn data_dep_sources(
  self,
) {
  collect_agg_data_dep_sources(
    self.target_scope,
    self.spec.record_name,
    self.binding,
    self.local_filter_keys,
    [],
    self.spec.attribute_query,
    self.nested_filter_deps,
    self.inline_host_needs_target(),
  )
}

///|
pub impl @runtime.ComputationHandle for EveryHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
pub impl @runtime.ComputationHandle for EveryHandle with fn plan_incremental(
  self,
  event,
) {
  plan_bool_agg_incremental(
    BoolAggMode::Every(not_empty=self.spec.not_empty),
    self.spec.record_name,
    self.binding,
    self.spec.match_exp,
    self.local_filter_keys,
    self.spec.attribute_query,
    self.spec.callback_name is Some(_),
    self.lookup_callback(),
    self.filter_is_local,
    self.nested_filter_deps,
    self.inline_host_needs_target(),
    self.trace,
    event,
  )
}

///|
pub impl @runtime.ComputationHandle for EveryHandle with fn resolve_target_ids(
  self,
  ctx,
  event,
) {
  resolve_agg_target_ids(
    self.target_scope,
    self.binding,
    self.nested_filter_deps,
    ctx,
    event,
  )
}

///|
pub impl @runtime.ComputationHandle for EveryHandle with fn compute_full(
  self,
  ctx,
  host_id,
) {
  self.trace.record_full_recompute()
  let pred = self.resolve_predicate()
  let result = compute_bool_agg_full(
    BoolAggMode::Every(not_empty=self.spec.not_empty),
    self.handle_id,
    self.spec.record_name,
    self.binding,
    self.spec.match_exp,
    self.filter_is_local,
    self.inline_host_needs_target(),
    ctx,
    host_id,
    pred,
  )
  @runtime.ComputationOutput::Value(@driver.SqlValue::Bool(result))
}

///|
pub impl @runtime.ComputationHandle for EveryHandle with fn compute_incremental(
  self,
  ctx,
  event,
  host_id,
  last_value,
) {
  let pred = self.resolve_predicate()
  compute_bool_agg_incremental(
    BoolAggMode::Every(not_empty=self.spec.not_empty),
    self.target_scope,
    self.binding,
    self.spec.match_exp,
    self.inline_host_needs_target(),
    self.trace,
    ctx,
    event,
    host_id,
    last_value,
    pred,
  )
}

///|
pub impl @runtime.ComputationHandle for EveryHandle with fn apply_event(
  self,
  _ctx,
  _event,
  _host_id,
  _current_value,
) {
  self.trace.record_skip()
  @runtime.ComputationOutput::Skip
}

///|
/// Data-based `Any` computation handle supporting `Global` and `Property`
/// scopes, declarative 3VL `match_exp`, custom predicates, short-circuit
/// incremental updates, and explicit `IncrementalPlan::FullRecompute` /
/// `FullRecomputeFallback` on irreversible boundaries.
pub struct AnyHandle {
  priv handle_id : String
  priv target_scope : @runtime.ComputationTarget
  priv spec : @core.AnySpec
  priv binding : AggRelationBinding
  priv local_filter_keys : Array[String]
  priv filter_is_local : Bool
  priv nested_filter_deps : Array[NestedDepRule]
  priv callbacks : ComputationCallbacks?
  trace : ExecutionTrace
}

///|
fn AnyHandle::from_table_map(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.AnySpec,
  table_map : @storage.EntityToTableMap?,
  trace : ExecutionTrace,
  callbacks : ComputationCallbacks?,
) -> AnyHandle {
  let binding = resolve_agg_binding(
    target,
    spec.record_name,
    spec.property_name,
    spec.match_exp,
    [],
    spec.attribute_query,
    spec.callback_name is Some(_),
    table_map,
  )
  let (local_filter_keys, filter_is_local, nested_filter_deps) = analyze_agg_filter(
    binding,
    spec.record_name,
    spec.match_exp,
    table_map,
  )
  {
    handle_id: id,
    target_scope: target,
    spec,
    binding,
    local_filter_keys,
    filter_is_local,
    nested_filter_deps,
    callbacks,
    trace,
  }
}

///|
pub fn AnyHandle::new(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.AnySpec,
  schema~ : @core.Schema? = None,
  trace~ : ExecutionTrace? = None,
  callbacks~ : ComputationCallbacks? = None,
) -> AnyHandle {
  let table_map = match schema {
    Some(s) => Some(@storage.EntityToTableMap::from_schema(s))
    None => None
  }
  let t = match trace {
    Some(existing) => existing
    None => ExecutionTrace::new()
  }
  AnyHandle::from_table_map(id, target, spec, table_map, t, callbacks)
}

///|
fn AnyHandle::inline_host_needs_target(self : AnyHandle) -> Bool {
  self.spec.match_exp is Some(_) || self.spec.callback_name is Some(_)
}

///|
fn AnyHandle::lookup_callback(self : AnyHandle) -> ((@storage.Record) -> Bool)? {
  match (self.spec.callback_name, self.callbacks) {
    (Some(cb_name), Some(cbs)) => cbs.get_any_predicate(cb_name)
    _ => None
  }
}

///|
fn AnyHandle::resolve_predicate(
  self : AnyHandle,
) -> ((@storage.Record) -> Bool) raise @runtime.RuntimeError {
  match self.spec.callback_name {
    None => fn(_rec) { true }
    Some(cb_name) =>
      match self.lookup_callback() {
        Some(f) => f
        None =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=self.handle_id,
            message="unregistered Any callback: " + cb_name,
          )
      }
  }
}

///|
pub impl @runtime.ComputationHandle for AnyHandle with fn id(self) {
  self.handle_id
}

///|
pub impl @runtime.ComputationHandle for AnyHandle with fn target(self) {
  self.target_scope
}

///|
pub impl @runtime.ComputationHandle for AnyHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
pub impl @runtime.ComputationHandle for AnyHandle with fn data_dep_sources(self) {
  collect_agg_data_dep_sources(
    self.target_scope,
    self.spec.record_name,
    self.binding,
    self.local_filter_keys,
    [],
    self.spec.attribute_query,
    self.nested_filter_deps,
    self.inline_host_needs_target(),
  )
}

///|
pub impl @runtime.ComputationHandle for AnyHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
pub impl @runtime.ComputationHandle for AnyHandle with fn plan_incremental(
  self,
  event,
) {
  plan_bool_agg_incremental(
    BoolAggMode::Any,
    self.spec.record_name,
    self.binding,
    self.spec.match_exp,
    self.local_filter_keys,
    self.spec.attribute_query,
    self.spec.callback_name is Some(_),
    self.lookup_callback(),
    self.filter_is_local,
    self.nested_filter_deps,
    self.inline_host_needs_target(),
    self.trace,
    event,
  )
}

///|
pub impl @runtime.ComputationHandle for AnyHandle with fn resolve_target_ids(
  self,
  ctx,
  event,
) {
  resolve_agg_target_ids(
    self.target_scope,
    self.binding,
    self.nested_filter_deps,
    ctx,
    event,
  )
}

///|
pub impl @runtime.ComputationHandle for AnyHandle with fn compute_full(
  self,
  ctx,
  host_id,
) {
  self.trace.record_full_recompute()
  let pred = self.resolve_predicate()
  let result = compute_bool_agg_full(
    BoolAggMode::Any,
    self.handle_id,
    self.spec.record_name,
    self.binding,
    self.spec.match_exp,
    self.filter_is_local,
    self.inline_host_needs_target(),
    ctx,
    host_id,
    pred,
  )
  @runtime.ComputationOutput::Value(@driver.SqlValue::Bool(result))
}

///|
pub impl @runtime.ComputationHandle for AnyHandle with fn compute_incremental(
  self,
  ctx,
  event,
  host_id,
  last_value,
) {
  let pred = self.resolve_predicate()
  compute_bool_agg_incremental(
    BoolAggMode::Any,
    self.target_scope,
    self.binding,
    self.spec.match_exp,
    self.inline_host_needs_target(),
    self.trace,
    ctx,
    event,
    host_id,
    last_value,
    pred,
  )
}

///|
pub impl @runtime.ComputationHandle for AnyHandle with fn apply_event(
  self,
  _ctx,
  _event,
  _host_id,
  _current_value,
) {
  self.trace.record_skip()
  @runtime.ComputationOutput::Skip
}
