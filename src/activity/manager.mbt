///|
/// Framework entity name storing persisted workflow instances.
pub let activity_entity_name : String = "_Activity_"

///|
/// Framework 1:n relation name linking `_Activity_` (`interaction`) to `_InteractionEvent_` (`activity`).
pub let activity_interaction_relation_name : String = "activityInteraction"

///|
/// Returns the namespaced event source / interaction name `"<activityName>:<interactionName>"`.
pub fn scoped_interaction_name(
  activity_name : String,
  interaction_name : String,
) -> String {
  activity_name + ":" + interaction_name
}

///|
/// Returns the valid (colon-free) condition identifier for an activity interaction's
/// framework admission guard.
fn activity_condition_name(
  activity_name : String,
  interaction_name : String,
) -> String {
  "admit_" + activity_name + "_" + interaction_name
}

///|
/// Returns the declarative `_Activity_` state entity schema.
fn activity_state_entity() -> @core.Entity {
  @core.Entity::new(activity_entity_name, properties=[
    @core.Property::string("name"),
    @core.Property::string("uuid"),
    @core.Property::json("state"),
    @core.Property::int(
      "stateVersion",
      default_value=Some(@core.DefaultValueSpec::Literal(Json::number(0.0))),
    ),
  ])
}

///|
/// Returns the declarative `_InteractionEvent_` entity schema compatible with `ERStorage`.
fn interaction_event_entity() -> @core.Entity {
  @core.Entity::new(@core.interaction_event_entity_name, properties=[
    @core.Property::string("interaction_name"),
    @core.Property::string("user_id", nullable=true),
    @core.Property::string("payload_json", nullable=true),
    @core.Property::timestamp("created_at"),
  ])
}

///|
/// Returns the declarative 1:n `activityInteraction` relation (`_Activity_.interaction` ->
/// `_InteractionEvent_.activity`).
fn activity_interaction_relation() -> @core.Relation {
  @core.Relation::new(
    name=Some(activity_interaction_relation_name),
    source=activity_entity_name,
    source_property="interaction",
    target=@core.interaction_event_entity_name,
    target_property="activity",
    cardinality=@core.Cardinality::OneToMany,
  )
}

///|
/// Extracts `activityId` from an `InteractionContext` (preferring `metadata["activityId"]`,
/// falling back to `payload["activityId"]`). Empty strings are treated as absent.
pub fn extract_activity_id(ctx : @runtime.InteractionContext) -> String? {
  match ctx.metadata.get("activityId") {
    Some(@driver.SqlValue::Text(s)) if !s.is_empty() => return Some(s)
    _ => ()
  }
  match ctx.payload.get("activityId") {
    Some(@driver.SqlValue::Text(s)) if !s.is_empty() => return Some(s)
    _ => ()
  }
  None
}

///|
/// Returns a copy of `ctx` with `metadata["activityId"]` set to `activity_id`.
pub fn with_activity_id(
  ctx : @runtime.InteractionContext,
  activity_id : String,
) -> @runtime.InteractionContext {
  let meta : Map[String, @driver.SqlValue] = Map([])
  ctx.metadata.each(fn(k, v) { meta.set(k, v) })
  meta.set("activityId", @driver.SqlValue::Text(activity_id))
  @runtime.InteractionContext::new(
    user_id=ctx.user_id,
    payload=ctx.payload,
    metadata=meta,
  )
}

///|
/// Queries historical `_InteractionEvent_` records belonging to `activity_id` inside
/// a `ConditionCheckContext` (for cross-step `userRef` authorization checks).
pub async fn find_activity_events_in_condition(
  check_ctx : @runtime.ConditionCheckContext,
  activity_id : String,
  interaction_name~ : String? = None,
) -> Array[@storage.Record] raise @runtime.RuntimeError {
  let rel_match = @storage.MatchExp::RelationMatch(
    "activity",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(activity_id)),
  )
  let match_exp = match interaction_name {
    Some(iname) =>
      @storage.MatchExp::And(
        rel_match,
        @storage.MatchExp::Eq("interaction_name", @driver.SqlValue::Text(iname)),
      )
    None => rel_match
  }
  check_ctx.find_records(@core.interaction_event_entity_name, match_exp~)
}

///|
/// Queries historical `_InteractionEvent_` records belonging to `activity_id` via `Controller`.
pub async fn find_activity_events(
  controller : @runtime.Controller,
  activity_id : String,
  interaction_name~ : String? = None,
) -> Array[@storage.Record] raise @runtime.RuntimeError {
  let rel_match = @storage.MatchExp::RelationMatch(
    "activity",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(activity_id)),
  )
  let match_exp = match interaction_name {
    Some(iname) =>
      @storage.MatchExp::And(
        rel_match,
        @storage.MatchExp::Eq("interaction_name", @driver.SqlValue::Text(iname)),
      )
    None => rel_match
  }
  controller.find_records(@core.interaction_event_entity_name, match_exp~)
}

///|
/// Schema artifacts produced by `ActivityManager` for assembly into `@core.Schema`.
#derive(Eq, Debug)
pub(all) struct ActivityManagerOutput {
  entities : Array[@core.Entity]
  relations : Array[@core.Relation]
  event_sources : Array[@core.EventSource]
  interactions : Array[@core.Interaction]
}

///|
/// Declarative workflow manager that compiles `Activity` definitions, generates
/// `_Activity_` / `_InteractionEvent_` / `activityInteraction` / namespaced `EventSource` &
/// `Interaction` schema artifacts, and binds admission, transactional CAS advancement, and
/// `after_dispatch` handlers onto an existing `@runtime.Controller`.
pub struct ActivityManager {
  priv calls_by_name : Map[String, ActivityCall]
  priv calls_by_uuid : Map[String, ActivityCall]
  priv call_order : Array[ActivityCall]
  priv output_data : ActivityManagerOutput
  priv step_actions : Map[
    String,
    async (@runtime.ActionWriteContext, @runtime.InteractionContext, String) -> Unit,
  ]
  priv step_after_dispatches : Map[
    String,
    async (@runtime.AfterDispatchContext, String) -> Map[String, Json],
  ]
  priv named_guards : Map[String, (@runtime.InteractionContext) -> Bool]
}

///|
/// Compiles `activities` into Arena `ActivityCall` graphs and builds the corresponding
/// `ActivityManagerOutput`. Fails fast on duplicate activity names or invalid graphs.
pub fn ActivityManager::new(
  activities : Array[Activity],
) -> ActivityManager raise ActivityError {
  let calls_by_name : Map[String, ActivityCall] = Map([])
  let calls_by_uuid : Map[String, ActivityCall] = Map([])
  let call_order : Array[ActivityCall] = []

  for act in activities {
    if calls_by_name.contains(act.name) {
      raise ActivityError::DuplicateActivityName(act.name)
    }
    let compiled = ActivityCall::compile(act)
    calls_by_name.set(act.name, compiled)
    calls_by_uuid.set(act.uuid, compiled)
    call_order.push(compiled)
  }

  let entities : Array[@core.Entity] = []
  let relations : Array[@core.Relation] = []
  let event_sources : Array[@core.EventSource] = []
  let interactions : Array[@core.Interaction] = []

  if !call_order.is_empty() {
    entities.push(activity_state_entity())
    entities.push(interaction_event_entity())
    relations.push(activity_interaction_relation())
  }

  for call in call_order {
    let act = call.activity
    let all_inters = act.all_interactions()
    for inter in all_inters {
      let sname = scoped_interaction_name(act.name, inter.name)
      let cond_name = activity_condition_name(act.name, inter.name)
      let admit_cond = @core.Condition::new(
        cond_name,
        handler_name=Some(cond_name),
      )
      let wrapped_conditions = match inter.conditions {
        None => @core.Conditions::single(admit_cond)
        Some(user_conds) =>
          @core.Conditions::and_(
            @core.Conditions::single(admit_cond),
            user_conds,
          )
      }
      event_sources.push(
        @core.EventSource::new(
          sname,
          inter.event_entity_name,
          idempotency=inter.idempotency,
          idempotency_interaction_key=Some(sname),
        ),
      )
      interactions.push(
        @core.Interaction::new(
          name=sname,
          action=inter.action,
          payload=inter.payload,
          conditions=Some(wrapped_conditions),
          data=inter.data,
          admission_snapshot=inter.admission_snapshot,
          idempotency=inter.idempotency,
          event_entity_name=inter.event_entity_name,
        ),
      )
    }
  }

  {
    calls_by_name,
    calls_by_uuid,
    call_order,
    output_data: { entities, relations, event_sources, interactions, },
    step_actions: Map([]),
    step_after_dispatches: Map([]),
    named_guards: Map([]),
  }
}

///|
/// Returns the schema entities, relations, event sources, and interactions produced by this manager.
pub fn ActivityManager::output(self : ActivityManager) -> ActivityManagerOutput {
  self.output_data
}

///|
/// Convenience helper that merges user-declared schema elements with this manager's
/// generated workflow schema elements (deduplicating `_InteractionEvent_` if already declared).
pub fn ActivityManager::build_schema(
  self : ActivityManager,
  entities~ : Array[@core.Entity] = [],
  relations~ : Array[@core.Relation] = [],
  dictionaries~ : Array[@core.RealDictionary] = [],
  event_sources~ : Array[@core.EventSource] = [],
  interactions~ : Array[@core.Interaction] = [],
  side_effects~ : Array[@core.RecordMutationSideEffect] = [],
  custom_property_types~ : Array[@core.CustomPropertyTypeDesc] = [],
) -> @core.Schema raise @core.SchemaError {
  let merged_entities : Array[@core.Entity] = []
  let has_interaction_event = entities
    .iter()
    .any(fn(e) { e.name == @core.interaction_event_entity_name })
  for e in entities {
    merged_entities.push(e)
  }
  for e in self.output_data.entities {
    if e.name == @core.interaction_event_entity_name && has_interaction_event {
      continue
    }
    merged_entities.push(e)
  }
  let merged_relations = relations.copy()
  for r in self.output_data.relations {
    merged_relations.push(r)
  }
  let merged_es = event_sources.copy()
  for es in self.output_data.event_sources {
    merged_es.push(es)
  }
  let merged_interactions = interactions.copy()
  for it in self.output_data.interactions {
    merged_interactions.push(it)
  }
  @core.Schema::new(
    entities=merged_entities,
    relations=merged_relations,
    dictionaries~,
    event_sources=merged_es,
    interactions=merged_interactions,
    side_effects~,
    custom_property_types~,
  )
}

///|
/// Looks up a compiled `ActivityCall` by activity name.
pub fn ActivityManager::get_activity_call(
  self : ActivityManager,
  name : String,
) -> ActivityCall? {
  self.calls_by_name.get(name)
}

///|
/// Looks up a compiled `ActivityCall` by activity uuid.
pub fn ActivityManager::get_activity_call_by_uuid(
  self : ActivityManager,
  uuid : String,
) -> ActivityCall? {
  self.calls_by_uuid.get(uuid)
}

///|
/// Registers a business-logic action callback for `(activity_name, interaction_name)`.
/// The callback receives `(write_ctx, interaction_ctx, resolved_activity_id)` inside the
/// same atomic transaction, before CAS state advancement commits.
pub fn ActivityManager::register_step_action(
  self : ActivityManager,
  activity_name : String,
  interaction_name : String,
  handler : async (
    @runtime.ActionWriteContext,
    @runtime.InteractionContext,
    String,
  ) -> Unit,
) -> Unit {
  self.step_actions.set(
    scoped_interaction_name(activity_name, interaction_name),
    handler,
  )
}

///|
/// Registers an optional user `after_dispatch` callback for `(activity_name, interaction_name)`
/// whose returned JSON map is merged with the framework's `activityId`, `nextState`,
/// `stateVersion`, and `completed` fields.
pub fn ActivityManager::register_step_after_dispatch(
  self : ActivityManager,
  activity_name : String,
  interaction_name : String,
  handler : async (@runtime.AfterDispatchContext, String) -> Map[String, Json],
) -> Unit {
  self.step_after_dispatches.set(
    scoped_interaction_name(activity_name, interaction_name),
    handler,
  )
}

///|
/// Registers a named transfer guard predicate used by `TransferCondition::NamedGuard`.
pub fn ActivityManager::register_transfer_guard(
  self : ActivityManager,
  guard_name : String,
  handler : (@runtime.InteractionContext) -> Bool,
) -> Unit {
  self.named_guards.set(guard_name, handler)
}

///|
fn raise_admission_state_error(
  scoped_name : String,
  cond_name : String,
  err : ActivityStateError,
) -> Unit raise @runtime.RuntimeError {
  raise @runtime.RuntimeError::AdmissionDenied(
    interaction=scoped_name,
    condition=cond_name,
    reason=encode_activity_state_error(err),
  )
}

///|
fn raise_action_state_error(
  scoped_name : String,
  err : ActivityStateError,
) -> Unit raise @runtime.RuntimeError {
  raise @runtime.RuntimeError::ActionFailed(
    interaction=scoped_name,
    message=encode_activity_state_error(err),
  )
}

///|
fn decode_activity_record(
  call : ActivityCall,
  activity_id : String,
  rec : @storage.Record,
) -> (ActivityStateData, Int64) raise ActivityStateError {
  let rec_uuid = match rec.get("uuid") {
    Some(@driver.SqlValue::Text(u)) => u
    _ =>
      raise ActivityStateError::CorruptedState(
        activity=call.activity.name,
        activity_id~,
        detail="_Activity_ record missing string 'uuid'",
      )
  }
  let rec_name = match rec.get("name") {
    Some(@driver.SqlValue::Text(n)) => n
    _ => "(unknown)"
  }
  if rec_uuid != call.activity.uuid {
    raise ActivityStateError::ActivityInstanceMismatch(
      expected_activity=call.activity.name,
      actual_activity=rec_name,
      activity_id~,
    )
  }
  let raw_state = match rec.get("state") {
    Some(@driver.SqlValue::Text(s)) => s
    _ =>
      raise ActivityStateError::CorruptedState(
        activity=call.activity.name,
        activity_id~,
        detail="_Activity_ record missing JSON string 'state'",
      )
  }
  let parsed_state = ActivityStateData::parse_json_string(
    raw_state,
    activity=call.activity.name,
    activity_id~,
  )
  call.validate_state(parsed_state, activity_id~)
  let version = match rec.get("stateVersion") {
    Some(@driver.SqlValue::Int(v)) => v
    None | Some(@driver.SqlValue::Null) => 0L
    _ =>
      raise ActivityStateError::CorruptedState(
        activity=call.activity.name,
        activity_id~,
        detail="_Activity_ record has non-integer 'stateVersion'",
      )
  }
  (parsed_state, version)
}

///|
/// Binds all activity admission guards, transactional CAS actions, and `after_dispatch`
/// handlers onto `controller` without modifying `src/runtime/`.
pub fn ActivityManager::bind_controller(
  self : ActivityManager,
  controller : @runtime.Controller,
) -> Unit raise @runtime.RuntimeError {
  let step_actions = self.step_actions
  let step_after_dispatches = self.step_after_dispatches
  let named_guards = self.named_guards

  for call in self.call_order {
    let act_name = call.activity.name
    let all_inters = call.activity.all_interactions()
    for inter in all_inters {
      let inter_name = inter.name
      let event_entity = inter.event_entity_name
      let sname = scoped_interaction_name(act_name, inter_name)
      let cond_name = activity_condition_name(act_name, inter_name)
      let is_head = call.is_head_interaction(inter_name)

      // 1. Admission condition: validates activityId, ownership, drift, and step availability
      controller.register_condition(cond_name, async fn(check_ctx) {
        let provided_aid = extract_activity_id(check_ctx.interaction_ctx)
        match provided_aid {
          None =>
            if is_head {
              true
            } else {
              raise_admission_state_error(
                sname,
                cond_name,
                ActivityStateError::MissingActivityId(
                  activity=act_name,
                  interaction=inter_name,
                ),
              )
              false
            }
          Some(aid) => {
            let rec_opt = check_ctx.find_one(
              activity_entity_name,
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(aid)),
            )
            let rec = match rec_opt {
              Some(r) => r
              None => {
                raise_admission_state_error(
                  sname,
                  cond_name,
                  ActivityStateError::ActivityNotFound(
                    activity=act_name,
                    activity_id=aid,
                  ),
                )
                return false
              }
            }
            let (state, _) = decode_activity_record(call, aid, rec) catch {
              err => {
                raise_admission_state_error(sname, cond_name, err)
                return false
              }
            }
            if !call.is_interaction_available(state, inter_name) {
              raise_admission_state_error(
                sname,
                cond_name,
                ActivityStateError::InteractionNotAvailable(
                  activity=act_name,
                  activity_id=aid,
                  interaction=inter_name,
                ),
              )
              return false
            }
            true
          }
        }
      })

      // 2. Transactional action: create/reload _Activity_, bind _InteractionEvent_,
      //    execute user step action, advance state, and enforce CAS on stateVersion
      controller.register_action(sname, async fn(write_ctx, ctx) {
        let provided_aid = extract_activity_id(ctx)
        let (activity_id, current_state, current_version) = match provided_aid {
          None =>
            if is_head {
              let init_state = call.initial_state()
              let fields : Map[String, @driver.SqlValue] = Map([])
              fields.set("name", @driver.SqlValue::Text(call.activity.name))
              fields.set("uuid", @driver.SqlValue::Text(call.activity.uuid))
              fields.set(
                "state",
                @driver.SqlValue::Text(init_state.to_canonical_json_string()),
              )
              fields.set("stateVersion", @driver.SqlValue::Int(0L))
              let created = write_ctx.create_fact(activity_entity_name, fields)
              let created_id = match created.id() {
                Some(id) => id
                None => {
                  raise_action_state_error(
                    sname,
                    ActivityStateError::CorruptedState(
                      activity=act_name,
                      activity_id="",
                      detail="created _Activity_ record missing id",
                    ),
                  )
                  ""
                }
              }
              (created_id, init_state, 0L)
            } else {
              raise_action_state_error(
                sname,
                ActivityStateError::MissingActivityId(
                  activity=act_name,
                  interaction=inter_name,
                ),
              )
              ("", call.initial_state(), 0L)
            }
          Some(aid) => {
            let rec_opt = write_ctx.find_one(
              activity_entity_name,
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(aid)),
            )
            let rec = match rec_opt {
              Some(r) => r
              None => {
                raise_action_state_error(
                  sname,
                  ActivityStateError::ActivityNotFound(
                    activity=act_name,
                    activity_id=aid,
                  ),
                )
                return
              }
            }
            let (state, version) = decode_activity_record(call, aid, rec) catch {
              err => {
                raise_action_state_error(sname, err)
                return
              }
            }
            // Re-verify step availability inside action before executing user writes
            // (guards against concurrent commit between admission and action under READ COMMITTED).
            if !call.is_interaction_available(state, inter_name) {
              raise_action_state_error(
                sname,
                ActivityStateError::InteractionNotAvailable(
                  activity=act_name,
                  activity_id=aid,
                  interaction=inter_name,
                ),
              )
              return
            }
            (aid, state, version)
          }
        }

        // Locate the newly inserted unbound _InteractionEvent_ in this transaction and link it
        let unbound = write_ctx.find_records(
          event_entity,
          match_exp=@storage.MatchExp::And(
            @storage.MatchExp::Eq(
              "interaction_name",
              @driver.SqlValue::Text(sname),
            ),
            @storage.MatchExp::IsNull("activity"),
          ),
        )
        if unbound.length() != 1 {
          raise_action_state_error(
            sname,
            ActivityStateError::CorruptedState(
              activity=act_name,
              activity_id~,
              detail="expected exactly 1 unbound _InteractionEvent_ for '" +
                sname +
                "' in transaction, found " +
                unbound.length().to_string(),
            ),
          )
          return
        }
        let ev_id = match unbound[0].id() {
          Some(id) => id
          None => {
            raise_action_state_error(
              sname,
              ActivityStateError::CorruptedState(
                activity=act_name,
                activity_id~,
                detail="unbound _InteractionEvent_ record missing id",
              ),
            )
            return
          }
        }
        ignore(
          write_ctx.create_relation(
            activity_interaction_relation_name, activity_id, ev_id,
          ),
        )

        // Execute user step action handler if registered
        match step_actions.get(sname) {
          Some(user_action) => user_action(write_ctx, ctx, activity_id)
          None => ()
        }

        // Compute next state and advance stateVersion via atomic CAS
        let next_state = call.advance_state(
          current_state,
          inter_name,
          ctx~,
          named_guards~,
          activity_id~,
        ) catch {
          err => {
            raise_action_state_error(sname, err)
            return
          }
        }

        let cas_won = write_ctx.atomic_compare_and_set(
          @storage.AtomicTarget::RecordField(
            entity=activity_entity_name,
            record_id=activity_id,
            property="stateVersion",
          ),
          @driver.SqlValue::Int(current_version),
          @driver.SqlValue::Int(current_version + 1L),
          default_value=Some(@driver.SqlValue::Int(0L)),
        )
        if !cas_won {
          raise_action_state_error(
            sname,
            ActivityStateError::ConcurrentModification(
              activity=act_name,
              activity_id~,
              interaction=inter_name,
            ),
          )
          return
        }

        let state_patch : Map[String, @driver.SqlValue] = Map([])
        state_patch.set(
          "state",
          @driver.SqlValue::Text(next_state.to_canonical_json_string()),
        )
        ignore(
          write_ctx.update_fact(
            activity_entity_name,
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(activity_id)),
            state_patch,
          ),
        )
      })

      // 3. In-transaction after_dispatch: emits activityId, nextState, stateVersion, completed
      //    (automatically cached by Controller's _DispatchIdempotency_ for replay)
      controller.register_after_dispatch(sname, async fn(after_ctx) {
        let links = after_ctx.find_relations(
          activity_interaction_relation_name,
          target_id=Some(after_ctx.event_id),
        )
        let activity_id = if !links.is_empty() {
          match links[0].get("source_id") {
            Some(@driver.SqlValue::Text(aid)) => aid
            _ =>
              match extract_activity_id(after_ctx.interaction_ctx) {
                Some(aid) => aid
                None => ""
              }
          }
        } else {
          match extract_activity_id(after_ctx.interaction_ctx) {
            Some(aid) => aid
            None => ""
          }
        }
        let out : Map[String, Json] = Map([])
        match step_after_dispatches.get(sname) {
          Some(user_after) => {
            let extra = user_after(after_ctx, activity_id)
            extra.each(fn(k, v) { out.set(k, v) })
          }
          None => ()
        }
        let rec_opt = after_ctx.find_one(
          activity_entity_name,
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(activity_id)),
        )
        match rec_opt {
          Some(rec) => {
            let (st, ver) = decode_activity_record(call, activity_id, rec) catch {
              err => {
                raise_action_state_error(sname, err)
                return out
              }
            }
            out.set("activityId", Json::string(activity_id))
            out.set("nextState", st.to_json())
            out.set("stateVersion", Json::number(ver.to_double()))
            out.set("completed", Json::boolean(st.is_completed()))
          }
          None =>
            raise_action_state_error(
              sname,
              ActivityStateError::ActivityNotFound(
                activity=act_name,
                activity_id~,
              ),
            )
        }
        out
      })
    }
  }
}

///|
/// Convenience dispatch entry point that injects `activityId` into `ctx.metadata` when provided
/// and delegates directly to `controller.dispatch("<activityName>:<interactionName>", ...)`.
pub async fn ActivityManager::dispatch(
  self : ActivityManager,
  controller : @runtime.Controller,
  activity_name : String,
  interaction_name : String,
  ctx : @runtime.InteractionContext,
  activity_id~ : String? = None,
  options~ : @runtime.DispatchOptions = @runtime.DispatchOptions::default(),
) -> @runtime.DispatchResult raise @runtime.RuntimeError {
  ignore(self)
  let effective_ctx = match activity_id {
    Some(aid) => with_activity_id(ctx, aid)
    None => ctx
  }
  controller.dispatch(
    scoped_interaction_name(activity_name, interaction_name),
    effective_ctx,
    options~,
  )
}

///|
/// Loads, parses, and validates the persisted `(ActivityStateData, stateVersion)` of an
/// activity instance via `controller`.
pub async fn ActivityManager::get_state(
  self : ActivityManager,
  controller : @runtime.Controller,
  activity_name : String,
  activity_id : String,
) -> (ActivityStateData, Int64) raise ActivityStateError {
  let call = match self.calls_by_name.get(activity_name) {
    Some(c) => c
    None => raise ActivityStateError::UnknownActivity(activity_name)
  }
  let rec_opt = controller.find_one(
    activity_entity_name,
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(activity_id)),
  ) catch {
    err => {
      let err_val : Error = err
      raise ActivityStateError::CorruptedState(
        activity=activity_name,
        activity_id~,
        detail="storage error loading _Activity_: " + err_val.to_string(),
      )
    }
  }
  let rec = match rec_opt {
    Some(r) => r
    None =>
      raise ActivityStateError::ActivityNotFound(
        activity=activity_name,
        activity_id~,
      )
  }
  decode_activity_record(call, activity_id, rec)
}
