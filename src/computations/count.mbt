///|
/// Data-based `Count` computation handle supporting both `Global` entity/relation
/// counts and `Property`-level counts (entity & relation hosts; `1:1`, `1:n`, `n:1`,
/// `n:n`, self-symmetric, `Filtered*`/`Merged*` views, and nested agg-over-agg),
/// backed by the shared aggregation binding engine (`agg_common.mbt`).
pub struct CountHandle {
  priv handle_id : String
  priv target_scope : @runtime.ComputationTarget
  priv spec : @core.CountSpec
  priv binding : AggRelationBinding
  priv filter_keys : Array[String]
  priv local_filter_keys : Array[String]
  priv filter_is_local : Bool
  priv nested_filter_deps : Array[NestedDepRule]
  priv callbacks : ComputationCallbacks?
  trace : ExecutionTrace
}

///|
fn CountHandle::from_table_map(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.CountSpec,
  table_map : @storage.EntityToTableMap?,
  trace : ExecutionTrace,
  callbacks : ComputationCallbacks?,
) -> CountHandle {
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
  let (filter_keys, local_filter_keys, filter_is_local) = extract_filter_metadata(
    spec.match_exp,
  )
  let filter_base = binding_filter_base_entity(binding, spec.record_name)
  let nested_filter_deps = resolve_nested_filter_deps(
    filter_base,
    spec.match_exp,
    table_map,
  )
  {
    handle_id: id,
    target_scope: target,
    spec,
    binding,
    filter_keys,
    local_filter_keys,
    filter_is_local,
    nested_filter_deps,
    callbacks,
    trace,
  }
}

///|
pub fn CountHandle::new(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.CountSpec,
  schema~ : @core.Schema? = None,
  trace~ : ExecutionTrace? = None,
  callbacks~ : ComputationCallbacks? = None,
) -> CountHandle {
  let table_map = match schema {
    Some(s) => Some(@storage.EntityToTableMap::from_schema(s))
    None => None
  }
  let t = match trace {
    Some(existing) => existing
    None => ExecutionTrace::new()
  }
  CountHandle::from_table_map(id, target, spec, table_map, t, callbacks)
}

///|
fn CountHandle::record_plan_skip(
  self : CountHandle,
  reason : String,
) -> @runtime.IncrementalPlan {
  self.trace.record_skip()
  @runtime.IncrementalPlan::Skip(reason)
}

///|
fn CountHandle::matches_local_filter(
  self : CountHandle,
  rec : @storage.Record,
) -> Bool {
  match self.spec.match_exp {
    None => true
    Some(expr) => eval_record_bool_exp(expr, rec)
  }
}

///|
fn CountHandle::resolve_callback_predicate(
  self : CountHandle,
) -> CountPredicateFn? raise @runtime.RuntimeError {
  match self.spec.callback_name {
    None => None
    Some(cb_name) =>
      match self.callbacks {
        Some(cbs) =>
          match cbs.get_count_predicate(cb_name) {
            Some(f) => Some(f)
            None =>
              raise @runtime.RuntimeError::ComputationFailed(
                computation=self.handle_id,
                message="unregistered Count callback: " + cb_name,
              )
          }
        None =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=self.handle_id,
            message="unregistered Count callback: " + cb_name,
          )
      }
  }
}

///|
pub impl @runtime.ComputationHandle for CountHandle with fn id(self) {
  self.handle_id
}

///|
pub impl @runtime.ComputationHandle for CountHandle with fn target(self) {
  self.target_scope
}

///|
pub impl @runtime.ComputationHandle for CountHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
pub impl @runtime.ComputationHandle for CountHandle with fn data_dep_sources(
  self,
) {
  let inline_host_needs_target = self.spec.match_exp is Some(_) ||
    self.spec.callback_name is Some(_)
  collect_agg_data_dep_sources(
    self.target_scope,
    self.spec.record_name,
    self.binding,
    self.local_filter_keys,
    [],
    self.spec.attribute_query,
    self.nested_filter_deps,
    inline_host_needs_target,
  )
}

///|
pub impl @runtime.ComputationHandle for CountHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
pub impl @runtime.ComputationHandle for CountHandle with fn plan_incremental(
  self,
  event,
) {
  if nested_deps_trigger_event(self.nested_filter_deps, event) {
    return @runtime.IncrementalPlan::FullRecompute(
      "nested relation filter dependency changed",
    )
  }

  if self.spec.callback_name is Some(_) {
    let relevant = match self.binding {
      AggRelationBinding::Unbound => event.record_name == self.spec.record_name
      AggRelationBinding::InlineFkChild(child_entity~, ..) =>
        event.record_name == child_entity
      AggRelationBinding::InlineFkHost(host_entity~, target_entity~, ..) =>
        event.record_name == host_entity || event.record_name == target_entity
      AggRelationBinding::JoinTableLink(
        relation_name~,
        target_entity~,
        filter_on_target~,
        ..
      ) =>
        event.record_name == relation_name ||
        (filter_on_target && event.record_name == target_entity)
    }
    if !relevant {
      return self.record_plan_skip("unrelated record")
    }
    return @runtime.IncrementalPlan::FullRecompute(
      "custom callback count recompute",
    )
  }

  match self.binding {
    AggRelationBinding::Unbound => {
      if event.record_name != self.spec.record_name {
        return self.record_plan_skip("unrelated record")
      }
      if !self.filter_is_local {
        return match event.kind {
          @core.MutationEventKind::Update if event.changed_keys.length() > 0 &&
            !keys_intersect(event.changed_keys, self.local_filter_keys) =>
            self.record_plan_skip("update does not affect nested count filter")
          _ =>
            @runtime.IncrementalPlan::FullRecompute(
              "count filter references nested relation path",
            )
        }
      }
      match event.kind {
        @core.MutationEventKind::Create | @core.MutationEventKind::Delete =>
          @runtime.IncrementalPlan::Incremental([], true)
        @core.MutationEventKind::Update =>
          match self.spec.match_exp {
            None => self.record_plan_skip("unfiltered count ignores update")
            Some(_) =>
              if event.changed_keys.length() > 0 &&
                !keys_intersect(event.changed_keys, self.filter_keys) {
                self.record_plan_skip("update does not affect count filter")
              } else {
                @runtime.IncrementalPlan::Incremental(
                  self.filter_keys.copy(),
                  true,
                )
              }
          }
        @core.MutationEventKind::Any =>
          @runtime.IncrementalPlan::FullRecompute("generic mutation event")
      }
    }
    AggRelationBinding::InlineFkChild(child_entity~, fk_property~, ..) => {
      if event.record_name != child_entity {
        return self.record_plan_skip("unrelated record")
      }
      if !self.filter_is_local {
        return match event.kind {
          @core.MutationEventKind::Update if event.changed_keys.length() > 0 &&
            !event.changed_keys.contains(fk_property) &&
            !keys_intersect(event.changed_keys, self.local_filter_keys) =>
            self.record_plan_skip(
              "update does not affect relation fk or nested count filter",
            )
          _ =>
            @runtime.IncrementalPlan::FullRecompute(
              "count filter references nested relation path",
            )
        }
      }
      match event.kind {
        @core.MutationEventKind::Create | @core.MutationEventKind::Delete =>
          @runtime.IncrementalPlan::Incremental([fk_property], true)
        @core.MutationEventKind::Update => {
          let touches_fk = event.changed_keys.length() == 0 ||
            event.changed_keys.contains(fk_property)
          let touches_filter = match self.spec.match_exp {
            None => false
            Some(_) =>
              event.changed_keys.length() == 0 ||
              keys_intersect(event.changed_keys, self.filter_keys)
          }
          if !touches_fk && !touches_filter {
            self.record_plan_skip(
              "update does not affect relation fk or count filter",
            )
          } else {
            @runtime.IncrementalPlan::Incremental([fk_property], true)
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
    ) =>
      if self.spec.match_exp is Some(_) || target_is_view {
        if event.record_name != host_entity &&
          event.record_name != target_entity {
          self.record_plan_skip("unrelated record")
        } else {
          match event.kind {
            @core.MutationEventKind::Update if event.changed_keys.length() > 0 => {
              let touches_host_fk = event.record_name == host_entity &&
                event.changed_keys.contains(fk_property)
              let touches_target_filter = event.record_name == target_entity &&
                self.spec.match_exp is Some(_) &&
                (
                  !self.filter_is_local ||
                  keys_intersect(event.changed_keys, self.local_filter_keys)
                )
              if !touches_host_fk && !touches_target_filter {
                self.record_plan_skip(
                  "update does not affect inline host fk or target filter",
                )
              } else {
                @runtime.IncrementalPlan::FullRecompute(
                  "inline host count with target filter",
                )
              }
            }
            @core.MutationEventKind::Update if event.record_name ==
              target_entity &&
              self.spec.match_exp is None =>
              self.record_plan_skip(
                "target view update without extra filter does not change membership",
              )
            _ =>
              @runtime.IncrementalPlan::FullRecompute(
                "inline host count with target filter",
              )
          }
        }
      } else {
        if event.record_name != host_entity {
          return self.record_plan_skip("unrelated record")
        }
        match event.kind {
          @core.MutationEventKind::Create | @core.MutationEventKind::Delete =>
            @runtime.IncrementalPlan::Incremental([fk_property], true)
          @core.MutationEventKind::Update =>
            if event.changed_keys.length() > 0 &&
              !event.changed_keys.contains(fk_property) {
              self.record_plan_skip("update does not affect relation fk")
            } else {
              @runtime.IncrementalPlan::Incremental([fk_property], true)
            }
          @core.MutationEventKind::Any =>
            @runtime.IncrementalPlan::FullRecompute("generic mutation event")
        }
      }
    AggRelationBinding::JoinTableLink(
      relation_name~,
      target_entity~,
      filter_on_target~,
      ..
    ) =>
      if filter_on_target {
        if event.record_name == relation_name {
          match event.kind {
            @core.MutationEventKind::Update =>
              self.record_plan_skip(
                "join link property update does not affect target-filtered count",
              )
            _ =>
              @runtime.IncrementalPlan::FullRecompute(
                "many-to-many target-filtered link mutation",
              )
          }
        } else if event.record_name == target_entity {
          match event.kind {
            @core.MutationEventKind::Update =>
              if self.spec.match_exp is None {
                self.record_plan_skip(
                  "target view update without extra filter does not change membership",
                )
              } else if event.changed_keys.length() > 0 &&
                !keys_intersect(event.changed_keys, self.filter_keys) {
                self.record_plan_skip(
                  "target update does not affect count filter",
                )
              } else {
                @runtime.IncrementalPlan::FullRecompute(
                  "many-to-many target entity filter field changed",
                )
              }
            _ =>
              @runtime.IncrementalPlan::FullRecompute(
                "many-to-many target entity mutation",
              )
          }
        } else {
          self.record_plan_skip("unrelated record")
        }
      } else {
        if event.record_name != relation_name {
          return self.record_plan_skip("unrelated record")
        }
        if !self.filter_is_local {
          return @runtime.IncrementalPlan::FullRecompute(
            "join-table filter references nested path",
          )
        }
        match event.kind {
          @core.MutationEventKind::Create | @core.MutationEventKind::Delete =>
            @runtime.IncrementalPlan::Incremental([], true)
          @core.MutationEventKind::Update =>
            match self.spec.match_exp {
              None =>
                self.record_plan_skip(
                  "unfiltered join-table count ignores update",
                )
              Some(_) =>
                if event.changed_keys.length() > 0 &&
                  !keys_intersect(event.changed_keys, self.filter_keys) {
                  self.record_plan_skip(
                    "update does not affect join-table count filter",
                  )
                } else {
                  @runtime.IncrementalPlan::Incremental(
                    self.filter_keys.copy(),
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

///|
pub impl @runtime.ComputationHandle for CountHandle with fn resolve_target_ids(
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
fn count_matching_rows(
  rows : Array[@storage.Record],
  in_memory_filter : @core.BoolExp?,
  callback : CountPredicateFn?,
) -> Int64 {
  let mut total = 0L
  for row in rows {
    let ok_filter = match in_memory_filter {
      None => true
      Some(expr) => eval_record_bool_exp(expr, row)
    }
    if !ok_filter {
      continue
    }
    let ok_cb = match callback {
      None => true
      Some(pred) => pred(row)
    }
    if ok_cb {
      total = total + 1L
    }
  }
  total
}

///|
pub impl @runtime.ComputationHandle for CountHandle with fn compute_full(
  self,
  ctx,
  host_id,
) {
  self.trace.record_full_recompute()
  let callback = self.resolve_callback_predicate()
  let total : Int64 = match self.binding {
    AggRelationBinding::Unbound =>
      if ctx.storage.table_map.is_entity_or_entity_view(self.spec.record_name) {
        match self.spec.match_exp {
          None => {
            let rows = ctx.find_records(self.spec.record_name)
            count_matching_rows(rows, None, callback)
          }
          Some(expr) =>
            match compile_bool_exp_to_match_exp(expr) {
              Some(sql_match) => {
                let rows = ctx.find_records(
                  self.spec.record_name,
                  match_exp=sql_match,
                )
                count_matching_rows(rows, None, callback)
              }
              None => {
                let rows = ctx.find_records(self.spec.record_name)
                count_matching_rows(rows, Some(expr), callback)
              }
            }
        }
      } else if ctx.storage.table_map.is_relation_or_relation_view(
          self.spec.record_name,
        ) {
        let rows = ctx.find_relations(self.spec.record_name)
        count_matching_rows(rows, self.spec.match_exp, callback)
      } else {
        raise @runtime.RuntimeError::ComputationFailed(
          computation=self.handle_id,
          message="unknown Count source record: " + self.spec.record_name,
        )
      }
    AggRelationBinding::InlineFkChild(child_entity~, fk_property~, ..) =>
      match host_id {
        None => 0L
        Some(hid) => {
          let fk_match = @storage.MatchExp::Eq(
            fk_property,
            @driver.SqlValue::Text(hid),
          )
          match self.spec.match_exp {
            None => {
              let rows = ctx.find_records(child_entity, match_exp=fk_match)
              count_matching_rows(rows, None, callback)
            }
            Some(expr) =>
              match compile_bool_exp_to_match_exp(expr) {
                Some(sql_filter) => {
                  let rows = ctx.find_records(
                    child_entity,
                    match_exp=@storage.MatchExp::And(fk_match, sql_filter),
                  )
                  count_matching_rows(rows, None, callback)
                }
                None => {
                  let rows = ctx.find_records(child_entity, match_exp=fk_match)
                  count_matching_rows(rows, Some(expr), callback)
                }
              }
          }
        }
      }
    AggRelationBinding::InlineFkHost(
      host_entity~,
      fk_property~,
      target_entity~,
      ..
    ) =>
      match host_id {
        None => 0L
        Some(hid) =>
          match
            ctx.find_one(
              host_entity,
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(hid)),
            ) {
            None => 0L
            Some(host_rec) =>
              match record_field_id(host_rec, fk_property) {
                None => 0L
                Some(target_id) =>
                  if self.spec.match_exp is None &&
                    callback is None &&
                    !ctx.storage.table_map.views.contains(target_entity) {
                    1L
                  } else {
                    let id_match = @storage.MatchExp::Eq(
                      "id",
                      @driver.SqlValue::Text(target_id),
                    )
                    match self.spec.match_exp {
                      None => {
                        let rows = ctx.find_records(
                          target_entity,
                          match_exp=id_match,
                        )
                        count_matching_rows(rows, None, callback)
                      }
                      Some(expr) =>
                        match compile_bool_exp_to_match_exp(expr) {
                          Some(sql_filter) => {
                            let rows = ctx.find_records(
                              target_entity,
                              match_exp=@storage.MatchExp::And(
                                id_match, sql_filter,
                              ),
                            )
                            count_matching_rows(rows, None, callback)
                          }
                          None => {
                            let rows = ctx.find_records(
                              target_entity,
                              match_exp=id_match,
                            )
                            count_matching_rows(rows, Some(expr), callback)
                          }
                        }
                    }
                  }
              }
          }
      }
    AggRelationBinding::JoinTableLink(
      relation_name~,
      direction~,
      target_entity~,
      is_symmetric~,
      filter_on_target~,
      ..
    ) =>
      match host_id {
        None => 0L
        Some(hid) => {
          let links = fetch_join_links_for_host(
            ctx, relation_name, direction, is_symmetric, hid,
          )
          if !filter_on_target {
            count_matching_rows(links, self.spec.match_exp, callback)
          } else if links.length() == 0 {
            0L
          } else {
            let other_ids : Array[String] = []
            let link_other_ids : Array[String] = []
            for l in links {
              match link_other_endpoint_id(l, hid, direction, is_symmetric) {
                Some(oid) => {
                  link_other_ids.push(oid)
                  push_unique_str(other_ids, oid)
                }
                None => ()
              }
            }
            if other_ids.length() == 0 {
              0L
            } else {
              let in_vals = other_ids.map(fn(s) { @driver.SqlValue::Text(s) })
              let in_match = @storage.MatchExp::In("id", in_vals)
              let matching_targets = match self.spec.match_exp {
                None => ctx.find_records(target_entity, match_exp=in_match)
                Some(expr) =>
                  match compile_bool_exp_to_match_exp(expr) {
                    Some(sql_filter) =>
                      ctx.find_records(
                        target_entity,
                        match_exp=@storage.MatchExp::And(in_match, sql_filter),
                      )
                    None => {
                      let raw = ctx.find_records(
                        target_entity,
                        match_exp=in_match,
                      )
                      raw.filter(fn(r) { eval_record_bool_exp(expr, r) })
                    }
                  }
              }
              let matched_set : Map[String, Bool] = Map([])
              for mt in matching_targets {
                let ok_cb = match callback {
                  None => true
                  Some(pred) => pred(mt)
                }
                if ok_cb {
                  match mt.id() {
                    Some(mid) => matched_set.set(mid, true)
                    None => ()
                  }
                }
              }
              let mut c = 0L
              for oid in link_other_ids {
                if matched_set.contains(oid) {
                  c = c + 1L
                }
              }
              c
            }
          }
        }
      }
  }
  @runtime.ComputationOutput::Value(@driver.SqlValue::Int(total))
}

///|
/// Pure incremental delta update using ONLY the transactional persisted `last_value`
/// and the mutation event snapshots (`event.old_record` / `event.record`).
/// Structurally issues ZERO database queries (`_ctx` is unused).
pub impl @runtime.ComputationHandle for CountHandle with fn compute_incremental(
  self,
  _ctx,
  event,
  host_id,
  last_value,
) {
  let base = match (self.target_scope, last_value) {
    (_, Some(@driver.SqlValue::Int(v))) => v
    (@runtime.ComputationTarget::Property(..), None) => {
      // Host record no longer exists (e.g., deleted in the same transaction or outside host view).
      self.trace.record_skip()
      return @runtime.ComputationOutput::Skip
    }
    _ =>
      return @runtime.ComputationOutput::FullRecomputeFallback(
        "missing persisted integer baseline for incremental count",
      )
  }

  let (was_counted, is_counted) : (Bool, Bool) = match self.binding {
    AggRelationBinding::Unbound =>
      match event.kind {
        @core.MutationEventKind::Create => {
          let new_m = match (self.spec.match_exp, event.record) {
            (None, _) => true
            (Some(expr), Some(rec)) => eval_record_bool_exp(expr, rec)
            (Some(_), None) =>
              return @runtime.ComputationOutput::FullRecomputeFallback(
                "missing created record snapshot for filtered count",
              )
          }
          (false, new_m)
        }
        @core.MutationEventKind::Delete => {
          let old_m = match (self.spec.match_exp, event.old_record) {
            (None, _) => true
            (Some(expr), Some(rec)) => eval_record_bool_exp(expr, rec)
            (Some(_), None) =>
              return @runtime.ComputationOutput::FullRecomputeFallback(
                "missing deleted record snapshot for filtered count",
              )
          }
          (old_m, false)
        }
        @core.MutationEventKind::Update =>
          match (event.old_record, event.record) {
            (Some(old_rec), Some(new_rec)) =>
              (
                self.matches_local_filter(old_rec),
                self.matches_local_filter(new_rec),
              )
            _ =>
              return @runtime.ComputationOutput::FullRecomputeFallback(
                "missing before/after snapshots for filtered count update",
              )
          }
        @core.MutationEventKind::Any =>
          return @runtime.ComputationOutput::FullRecomputeFallback(
            "generic mutation event",
          )
      }
    AggRelationBinding::InlineFkChild(fk_property~, ..) => {
      let hid = match host_id {
        Some(h) => h
        None =>
          return @runtime.ComputationOutput::FullRecomputeFallback(
            "missing host_id for property relation count",
          )
      }
      let check_rec = fn(rec : @storage.Record) -> Bool {
        record_field_equals_id(rec, fk_property, hid) &&
        self.matches_local_filter(rec)
      }
      match event.kind {
        @core.MutationEventKind::Create =>
          match event.record {
            Some(rec) => (false, check_rec(rec))
            None =>
              return @runtime.ComputationOutput::FullRecomputeFallback(
                "missing created child snapshot",
              )
          }
        @core.MutationEventKind::Delete =>
          match event.old_record {
            Some(rec) => (check_rec(rec), false)
            None =>
              return @runtime.ComputationOutput::FullRecomputeFallback(
                "missing deleted child snapshot",
              )
          }
        @core.MutationEventKind::Update =>
          match (event.old_record, event.record) {
            (Some(old_rec), Some(new_rec)) =>
              (check_rec(old_rec), check_rec(new_rec))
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
    }
    AggRelationBinding::InlineFkHost(fk_property~, target_is_view~, ..) => {
      if target_is_view {
        return @runtime.ComputationOutput::FullRecomputeFallback(
          "inline host target is view",
        )
      }
      let has_fk = fn(rec : @storage.Record) -> Bool {
        record_field_id(rec, fk_property) is Some(_)
      }
      match event.kind {
        @core.MutationEventKind::Create =>
          match event.record {
            Some(rec) => (false, has_fk(rec))
            None =>
              return @runtime.ComputationOutput::FullRecomputeFallback(
                "missing created host snapshot",
              )
          }
        @core.MutationEventKind::Delete =>
          match event.old_record {
            Some(rec) => (has_fk(rec), false)
            None =>
              return @runtime.ComputationOutput::FullRecomputeFallback(
                "missing deleted host snapshot",
              )
          }
        @core.MutationEventKind::Update =>
          match (event.old_record, event.record) {
            (Some(old_rec), Some(new_rec)) => (has_fk(old_rec), has_fk(new_rec))
            _ =>
              return @runtime.ComputationOutput::FullRecomputeFallback(
                "missing before/after host snapshots",
              )
          }
        @core.MutationEventKind::Any =>
          return @runtime.ComputationOutput::FullRecomputeFallback(
            "generic mutation event",
          )
      }
    }
    AggRelationBinding::JoinTableLink(direction~, is_symmetric~, ..) => {
      let hid = match host_id {
        Some(h) => h
        None =>
          return @runtime.ComputationOutput::FullRecomputeFallback(
            "missing host_id for join-table relation count",
          )
      }
      let check_link = fn(rec : @storage.Record) -> Bool {
        link_belongs_to_host(rec, hid, direction, is_symmetric) &&
        self.matches_local_filter(rec)
      }
      match event.kind {
        @core.MutationEventKind::Create =>
          match event.record {
            Some(rec) => (false, check_link(rec))
            None =>
              return @runtime.ComputationOutput::FullRecomputeFallback(
                "missing created link snapshot",
              )
          }
        @core.MutationEventKind::Delete =>
          match event.old_record {
            Some(rec) => (check_link(rec), false)
            None =>
              return @runtime.ComputationOutput::FullRecomputeFallback(
                "missing deleted link snapshot",
              )
          }
        @core.MutationEventKind::Update =>
          match (event.old_record, event.record) {
            (Some(old_rec), Some(new_rec)) =>
              (check_link(old_rec), check_link(new_rec))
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
    }
  }

  let delta : Int64 = (if is_counted { 1L } else { 0L }) -
    (if was_counted { 1L } else { 0L })
  if delta == 0L {
    self.trace.record_skip()
    return @runtime.ComputationOutput::Skip
  }
  self.trace.record_incremental()
  let next = if base + delta < 0L { 0L } else { base + delta }
  @runtime.ComputationOutput::Value(@driver.SqlValue::Int(next))
}

///|
pub impl @runtime.ComputationHandle for CountHandle with fn apply_event(
  self,
  _ctx,
  _event,
  _host_id,
  _current_value,
) {
  self.trace.record_skip()
  @runtime.ComputationOutput::Skip
}
