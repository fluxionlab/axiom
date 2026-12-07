///|
/// Resolved physical relation binding for a property-scoped `Count` computation.
priv enum CountRelationBinding {
  None
  InlineFkChild(
    child_entity~ : String,
    fk_property~ : String,
    relation_name~ : String,
  )
  InlineFkHost(
    host_entity~ : String,
    fk_property~ : String,
    target_entity~ : String,
    relation_name~ : String,
    target_is_view~ : Bool,
  )
  JoinTableLink(
    relation_name~ : String,
    direction~ : @storage.RelationDirection,
    target_entity~ : String,
    is_symmetric~ : Bool,
    filter_on_target~ : Bool,
  )
}

///|
/// Compares two entity/view names by their underlying physical base table name.
/// Used exclusively for physical storage layout ownership checks (e.g. inline FK owner),
/// never to collapse logical view/merged-input subscription or query targets.
fn same_physical_entity(
  tm : @storage.EntityToTableMap,
  a : String,
  b : String,
) -> Bool {
  tm.resolve_base_entity_name(a) == tm.resolve_base_entity_name(b)
}

///|
/// Resolves the logical entity/view name to subscribe to and query for a relation endpoint,
/// preserving view/merged-input specificity and never falling back to a raw physical table name.
fn choose_logical_entity(
  tm : @storage.EntityToTableMap,
  spec_record_name : String,
  endpoint_entity : String,
  physical_name : String,
) -> String {
  if same_physical_entity(tm, spec_record_name, physical_name) {
    if tm.get_view(spec_record_name) is Some(_) {
      spec_record_name
    } else if tm.get_view(endpoint_entity) is Some(_) {
      endpoint_entity
    } else {
      spec_record_name
    }
  } else {
    endpoint_entity
  }
}

///|
fn resolve_count_binding(
  target : @runtime.ComputationTarget,
  spec : @core.CountSpec,
  table_map : @storage.EntityToTableMap?,
) -> CountRelationBinding {
  match (target, spec.property_name, table_map) {
    (
      @runtime.ComputationTarget::Property(entity=host_entity, ..),
      Some(rel_prop),
      Some(tm),
    ) =>
      match tm.get_relation_endpoint(host_entity, rel_prop) {
        None => CountRelationBinding::None
        Some(ep) =>
          match tm.get_relation(ep.relation_name) {
            Some(rel_map) =>
              match rel_map.layout {
                @storage.RelationLayout::InlineForeignKey(
                  host_entity=fk_owner,
                  fk_property~,
                  target_entity=fk_target,
                  ..
                ) =>
                  if same_physical_entity(tm, fk_owner, host_entity) &&
                    fk_property == rel_prop {
                    let eff_target = choose_logical_entity(
                      tm,
                      spec.record_name,
                      ep.target_entity,
                      fk_target,
                    )
                    let target_is_view = tm.get_view(eff_target) is Some(_)
                    CountRelationBinding::InlineFkHost(
                      host_entity~,
                      fk_property~,
                      target_entity=eff_target,
                      relation_name=ep.relation_name,
                      target_is_view~,
                    )
                  } else {
                    let eff_child = choose_logical_entity(
                      tm,
                      spec.record_name,
                      ep.target_entity,
                      fk_owner,
                    )
                    CountRelationBinding::InlineFkChild(
                      child_entity=eff_child,
                      fk_property~,
                      relation_name=ep.relation_name,
                    )
                  }
                @storage.RelationLayout::JoinTable(..) => {
                  let is_sym = rel_map.is_symmetric &&
                    same_physical_entity(
                      tm,
                      rel_map.source_entity,
                      rel_map.target_entity,
                    )
                  let eff_target = choose_logical_entity(
                    tm,
                    spec.record_name,
                    ep.target_entity,
                    ep.target_entity,
                  )
                  let target_is_view = tm.get_view(eff_target) is Some(_)
                  let filter_on_target = (
                      spec.record_name == eff_target || target_is_view
                    ) &&
                    (
                      spec.match_exp is Some(_) ||
                      spec.callback_name is Some(_) ||
                      target_is_view
                    )
                  CountRelationBinding::JoinTableLink(
                    relation_name=ep.relation_name,
                    direction=ep.direction,
                    target_entity=eff_target,
                    is_symmetric=is_sym,
                    filter_on_target~,
                  )
                }
              }
            None =>
              match tm.get_view(ep.relation_name) {
                Some(rv) if rv.is_relation_view() => {
                  let same_ends = match (rv.source_entity, rv.target_entity) {
                    (Some(se), Some(te)) => same_physical_entity(tm, se, te)
                    _ => false
                  }
                  let is_sym = rv.is_symmetric && same_ends
                  let eff_target = choose_logical_entity(
                    tm,
                    spec.record_name,
                    ep.target_entity,
                    ep.target_entity,
                  )
                  let target_is_view = tm.get_view(eff_target) is Some(_)
                  let filter_on_target = (
                      spec.record_name == eff_target || target_is_view
                    ) &&
                    (
                      spec.match_exp is Some(_) ||
                      spec.callback_name is Some(_) ||
                      target_is_view
                    )
                  CountRelationBinding::JoinTableLink(
                    relation_name=ep.relation_name,
                    direction=ep.direction,
                    target_entity=eff_target,
                    is_symmetric=is_sym,
                    filter_on_target~,
                  )
                }
                _ => CountRelationBinding::None
              }
          }
      }
    _ => CountRelationBinding::None
  }
}

///|
/// Structural and leaf-field dependency rule derived from nested relation paths in `Count.match_exp`.
#derive(Eq)
priv enum NestedDepRule {
  RelationRecord(String)
  EntityField(entity~ : String, field~ : String)
}

///|
fn push_unique_nested_rule(
  rules : Array[NestedDepRule],
  rule : NestedDepRule,
) -> Unit {
  if !rules.contains(rule) {
    rules.push(rule)
  }
}

///|
fn resolve_nested_filter_deps(
  base_entity : String,
  match_exp : @core.BoolExp?,
  table_map : @storage.EntityToTableMap?,
) -> Array[NestedDepRule] {
  let out : Array[NestedDepRule] = []
  match (match_exp, table_map) {
    (Some(expr), Some(tm)) =>
      for key in expr.referenced_keys() {
        if key.contains(".") {
          let segs = split_dotted(key)
          if segs.length() >= 2 {
            let mut cur_entity = base_entity
            let mut walked_hops = 0
            for i = 0; i < segs.length() - 1; i = i + 1 {
              match tm.get_relation_endpoint(cur_entity, segs[i]) {
                Some(ep) => {
                  match tm.get_relation(ep.relation_name) {
                    Some(rel_map) =>
                      match rel_map.layout {
                        @storage.RelationLayout::JoinTable(..) =>
                          push_unique_nested_rule(
                            out,
                            NestedDepRule::RelationRecord(ep.relation_name),
                          )
                        @storage.RelationLayout::InlineForeignKey(
                          host_entity=fk_owner,
                          fk_property~,
                          ..
                        ) => {
                          let logical_fk_owner = if same_physical_entity(
                              tm, cur_entity, fk_owner,
                            ) {
                            cur_entity
                          } else {
                            ep.target_entity
                          }
                          push_unique_nested_rule(
                            out,
                            NestedDepRule::EntityField(
                              entity=logical_fk_owner,
                              field=fk_property,
                            ),
                          )
                          push_unique_nested_rule(
                            out,
                            NestedDepRule::RelationRecord(ep.relation_name),
                          )
                        }
                      }
                    None =>
                      match tm.get_view(ep.relation_name) {
                        Some(rv) if rv.is_relation_view() =>
                          push_unique_nested_rule(
                            out,
                            NestedDepRule::RelationRecord(ep.relation_name),
                          )
                        _ => ()
                      }
                  }
                  cur_entity = ep.target_entity
                  walked_hops = walked_hops + 1
                }
                None => break
              }
            }
            if walked_hops > 0 {
              let leaf = segs[segs.length() - 1]
              push_unique_nested_rule(
                out,
                NestedDepRule::EntityField(entity=cur_entity, field=leaf),
              )
            }
          }
        }
      }
    _ => ()
  }
  out
}

///|
/// Data-based `Count` computation handle supporting both `Global` entity/relation
/// counts and `Property`-level relation counts (`ManyToOne`, `OneToMany`, `OneToOne`,
/// and `ManyToMany`), with observable zero-scan `plan_incremental` execution.
pub struct CountHandle {
  priv handle_id : String
  priv target_scope : @runtime.ComputationTarget
  priv spec : @core.CountSpec
  priv binding : CountRelationBinding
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
  let binding = resolve_count_binding(target, spec, table_map)
  let (filter_keys, local_filter_keys, filter_is_local) = match spec.match_exp {
    None => ([], [], true)
    Some(expr) => {
      let all_keys = expr.referenced_keys()
      let locals : Array[String] = []
      for k in all_keys {
        if !k.contains(".") {
          locals.push(k)
        }
      }
      (all_keys, locals, bool_exp_is_local(expr))
    }
  }
  let filter_base = match binding {
    CountRelationBinding::InlineFkChild(child_entity~, ..) => child_entity
    CountRelationBinding::InlineFkHost(target_entity~, ..) => target_entity
    CountRelationBinding::JoinTableLink(
      relation_name~,
      target_entity~,
      filter_on_target~,
      ..
    ) => if filter_on_target { target_entity } else { relation_name }
    CountRelationBinding::None => spec.record_name
  }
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
fn CountHandle::is_self_target_key(self : CountHandle, key : String) -> Bool {
  match self.target_scope {
    @runtime.ComputationTarget::Property(entity~, property~) =>
      key == entity + "." + property ||
      key == "property:" + entity + "." + property
    @runtime.ComputationTarget::Global(name) =>
      key == name || key == "global:" + name || key == "dict:" + name
    @runtime.ComputationTarget::Entity(name) =>
      key == name || key == "entity:" + name
    @runtime.ComputationTarget::Relation(name) =>
      key == name || key == "relation:" + name
  }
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
fn CountHandle::nested_dep_triggers_event(
  self : CountHandle,
  event : @storage.RecordMutationEvent,
) -> Bool {
  for rule in self.nested_filter_deps {
    match rule {
      NestedDepRule::RelationRecord(rel_name) =>
        if event.record_name == rel_name {
          return true
        }
      NestedDepRule::EntityField(entity~, field~) =>
        if event.record_name == entity {
          match event.kind {
            @core.MutationEventKind::Update =>
              if event.changed_keys.length() == 0 ||
                event.changed_keys.contains(field) {
                return true
              }
            _ => return true
          }
        }
    }
  }
  false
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
  let deps : Array[String] = []
  let add_dep = fn(k : String) -> Unit {
    if !self.is_self_target_key(k) {
      push_unique_str(deps, k)
    }
  }
  match self.binding {
    CountRelationBinding::None => {
      add_dep(self.spec.record_name)
      for fk in self.filter_keys {
        if !fk.contains(".") {
          add_dep(self.spec.record_name + "." + fk)
        }
      }
    }
    CountRelationBinding::InlineFkChild(
      child_entity~,
      fk_property~,
      relation_name~,
    ) => {
      add_dep(child_entity)
      add_dep(relation_name)
      add_dep(child_entity + "." + fk_property)
      for fk in self.filter_keys {
        if !fk.contains(".") {
          add_dep(child_entity + "." + fk)
        }
      }
    }
    CountRelationBinding::InlineFkHost(
      host_entity~,
      fk_property~,
      target_entity~,
      relation_name~,
      target_is_view~,
    ) => {
      add_dep(host_entity)
      add_dep(relation_name)
      add_dep(host_entity + "." + fk_property)
      if self.spec.match_exp is Some(_) ||
        self.spec.callback_name is Some(_) ||
        target_is_view {
        add_dep(target_entity)
        for fk in self.local_filter_keys {
          add_dep(target_entity + "." + fk)
        }
      }
    }
    CountRelationBinding::JoinTableLink(
      relation_name~,
      target_entity~,
      filter_on_target~,
      ..
    ) => {
      add_dep(relation_name)
      if filter_on_target {
        add_dep(target_entity)
        for fk in self.local_filter_keys {
          add_dep(target_entity + "." + fk)
        }
      } else {
        for fk in self.local_filter_keys {
          add_dep(relation_name + "." + fk)
        }
      }
    }
  }
  for rule in self.nested_filter_deps {
    match rule {
      NestedDepRule::RelationRecord(rel_name) => add_dep(rel_name)
      NestedDepRule::EntityField(entity~, field~) => {
        add_dep(entity)
        add_dep(entity + "." + field)
      }
    }
  }
  deps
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
  if self.nested_dep_triggers_event(event) {
    return @runtime.IncrementalPlan::FullRecompute(
      "nested relation filter dependency changed",
    )
  }

  if self.spec.callback_name is Some(_) {
    let relevant = match self.binding {
      CountRelationBinding::None => event.record_name == self.spec.record_name
      CountRelationBinding::InlineFkChild(child_entity~, ..) =>
        event.record_name == child_entity
      CountRelationBinding::InlineFkHost(host_entity~, target_entity~, ..) =>
        event.record_name == host_entity || event.record_name == target_entity
      CountRelationBinding::JoinTableLink(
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
    CountRelationBinding::None => {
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
    CountRelationBinding::InlineFkChild(child_entity~, fk_property~, ..) => {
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
    CountRelationBinding::InlineFkHost(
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
    CountRelationBinding::JoinTableLink(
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
fn collect_join_link_host_ids(
  rec_opt : @storage.Record?,
  direction : @storage.RelationDirection,
  is_symmetric : Bool,
  out : Array[String],
) -> Unit {
  match rec_opt {
    None => ()
    Some(rec) =>
      if is_symmetric {
        match record_field_id(rec, "source_id") {
          Some(id) => push_unique_str(out, id)
          None => ()
        }
        match record_field_id(rec, "target_id") {
          Some(id) => push_unique_str(out, id)
          None => ()
        }
      } else {
        let field = match direction {
          @storage.RelationDirection::SourceToTarget => "source_id"
          @storage.RelationDirection::TargetToSource => "target_id"
        }
        match record_field_id(rec, field) {
          Some(id) => push_unique_str(out, id)
          None => ()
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
  let host_entity = match self.target_scope {
    @runtime.ComputationTarget::Property(entity~, ..) => entity
    _ => return []
  }

  if self.nested_dep_triggers_event(event) {
    let all_hosts = ctx.find_records(
      host_entity,
      query=@storage.AttributeQuery::Fields(["id"]),
    )
    let ids : Array[String] = []
    for row in all_hosts {
      match row.id() {
        Some(rid) => push_unique_str(ids, rid)
        None => ()
      }
    }
    return ids
  }

  match self.binding {
    CountRelationBinding::InlineFkChild(fk_property~, ..) => {
      let ids : Array[String] = []
      match event.old_record {
        Some(rec) =>
          match record_field_id(rec, fk_property) {
            Some(hid) => push_unique_str(ids, hid)
            None => ()
          }
        None => ()
      }
      match event.record {
        Some(rec) =>
          match record_field_id(rec, fk_property) {
            Some(hid) => push_unique_str(ids, hid)
            None => ()
          }
        None => ()
      }
      ids
    }
    CountRelationBinding::InlineFkHost(
      host_entity=logical_host,
      fk_property~,
      target_entity~,
      ..
    ) => {
      let ids : Array[String] = []
      if event.record_name == logical_host && event.record_id.length() > 0 {
        push_unique_str(ids, event.record_id)
      }
      if event.record_name == target_entity && event.record_id.length() > 0 {
        let rows = ctx.find_records(
          logical_host,
          match_exp=@storage.MatchExp::Eq(
            fk_property,
            @driver.SqlValue::Text(event.record_id),
          ),
          query=@storage.AttributeQuery::Fields(["id"]),
        )
        for r in rows {
          match r.id() {
            Some(rid) => push_unique_str(ids, rid)
            None => ()
          }
        }
      }
      ids
    }
    CountRelationBinding::JoinTableLink(
      relation_name~,
      direction~,
      target_entity~,
      is_symmetric~,
      ..
    ) =>
      if event.record_name == relation_name {
        let ids : Array[String] = []
        collect_join_link_host_ids(
          event.old_record,
          direction,
          is_symmetric,
          ids,
        )
        collect_join_link_host_ids(event.record, direction, is_symmetric, ids)
        ids
      } else if event.record_name == target_entity &&
        event.record_id.length() > 0 {
        let ids : Array[String] = []
        if is_symmetric {
          let fwd = ctx.find_relations(
            relation_name,
            source_id=Some(event.record_id),
          )
          for l in fwd {
            match record_field_id(l, "target_id") {
              Some(hid) => push_unique_str(ids, hid)
              None => ()
            }
          }
          let rev = ctx.find_relations(
            relation_name,
            target_id=Some(event.record_id),
          )
          for l in rev {
            match record_field_id(l, "source_id") {
              Some(hid) => push_unique_str(ids, hid)
              None => ()
            }
          }
        } else {
          match direction {
            @storage.RelationDirection::SourceToTarget => {
              let links = ctx.find_relations(
                relation_name,
                target_id=Some(event.record_id),
              )
              for l in links {
                match record_field_id(l, "source_id") {
                  Some(hid) => push_unique_str(ids, hid)
                  None => ()
                }
              }
            }
            @storage.RelationDirection::TargetToSource => {
              let links = ctx.find_relations(
                relation_name,
                source_id=Some(event.record_id),
              )
              for l in links {
                match record_field_id(l, "target_id") {
                  Some(hid) => push_unique_str(ids, hid)
                  None => ()
                }
              }
            }
          }
        }
        ids
      } else {
        []
      }
    CountRelationBinding::None =>
      if event.record_name == host_entity && event.record_id.length() > 0 {
        [event.record_id]
      } else {
        let all_hosts = ctx.find_records(
          host_entity,
          query=@storage.AttributeQuery::Fields(["id"]),
        )
        let ids : Array[String] = []
        for row in all_hosts {
          match row.id() {
            Some(rid) => push_unique_str(ids, rid)
            None => ()
          }
        }
        ids
      }
  }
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
    CountRelationBinding::None =>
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
    CountRelationBinding::InlineFkChild(child_entity~, fk_property~, ..) =>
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
    CountRelationBinding::InlineFkHost(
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
    CountRelationBinding::JoinTableLink(
      relation_name~,
      direction~,
      target_entity~,
      is_symmetric~,
      filter_on_target~,
    ) =>
      match host_id {
        None => 0L
        Some(hid) => {
          let links : Array[@storage.Record] = if is_symmetric {
            let fwd = ctx.find_relations(relation_name, source_id=Some(hid))
            let rev = ctx.find_relations(relation_name, target_id=Some(hid))
            let seen_links : Map[String, Bool] = Map([])
            let merged : Array[@storage.Record] = []
            for l in fwd {
              let lid = l.id().unwrap_or("")
              if lid.length() == 0 || !seen_links.contains(lid) {
                if lid.length() > 0 {
                  seen_links.set(lid, true)
                }
                merged.push(l)
              }
            }
            for l in rev {
              let lid = l.id().unwrap_or("")
              if lid.length() == 0 || !seen_links.contains(lid) {
                if lid.length() > 0 {
                  seen_links.set(lid, true)
                }
                merged.push(l)
              }
            }
            merged
          } else {
            match direction {
              @storage.RelationDirection::SourceToTarget =>
                ctx.find_relations(relation_name, source_id=Some(hid))
              @storage.RelationDirection::TargetToSource =>
                ctx.find_relations(relation_name, target_id=Some(hid))
            }
          }
          if !filter_on_target {
            count_matching_rows(links, self.spec.match_exp, callback)
          } else if links.length() == 0 {
            0L
          } else {
            let other_ids : Array[String] = []
            let link_other_ids : Array[String] = []
            for l in links {
              let other_id_opt = if is_symmetric {
                let s = record_field_id(l, "source_id")
                let t = record_field_id(l, "target_id")
                if s == Some(hid) {
                  t
                } else {
                  s
                }
              } else {
                match direction {
                  @storage.RelationDirection::SourceToTarget =>
                    record_field_id(l, "target_id")
                  @storage.RelationDirection::TargetToSource =>
                    record_field_id(l, "source_id")
                }
              }
              match other_id_opt {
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
      // Host record no longer exists (e.g., deleted in the same transaction alongside its relation links).
      self.trace.record_skip()
      return @runtime.ComputationOutput::Skip
    }
    _ =>
      return @runtime.ComputationOutput::FullRecomputeFallback(
        "missing persisted integer baseline for incremental count",
      )
  }

  let (was_counted, is_counted) : (Bool, Bool) = match self.binding {
    CountRelationBinding::None =>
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
    CountRelationBinding::InlineFkChild(fk_property~, ..) => {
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
    CountRelationBinding::InlineFkHost(fk_property~, target_is_view~, ..) => {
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
    CountRelationBinding::JoinTableLink(direction~, is_symmetric~, ..) => {
      let hid = match host_id {
        Some(h) => h
        None =>
          return @runtime.ComputationOutput::FullRecomputeFallback(
            "missing host_id for join-table relation count",
          )
      }
      let check_link = fn(rec : @storage.Record) -> Bool {
        let belongs = if is_symmetric {
          record_field_equals_id(rec, "source_id", hid) ||
          record_field_equals_id(rec, "target_id", hid)
        } else {
          match direction {
            @storage.RelationDirection::SourceToTarget =>
              record_field_equals_id(rec, "source_id", hid)
            @storage.RelationDirection::TargetToSource =>
              record_field_equals_id(rec, "target_id", hid)
          }
        }
        belongs && self.matches_local_filter(rec)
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
