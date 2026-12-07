///|
/// Input payload and actor metadata passed to `Controller::dispatch`.
#derive(Eq, Debug)
pub(all) struct InteractionContext {
  user_id : String?
  payload : Map[String, @driver.SqlValue]
  metadata : Map[String, @driver.SqlValue]
}

///|
pub fn InteractionContext::new(
  user_id~ : String? = None,
  payload~ : Map[String, @driver.SqlValue] = Map([]),
  metadata~ : Map[String, @driver.SqlValue] = Map([]),
) -> InteractionContext {
  { user_id, payload, metadata, }
}

///|
/// Committed outcome returned by `Controller::dispatch`.
#derive(Eq, Debug)
pub(all) struct DispatchResult {
  event_id : String
  interaction_name : String
  mutations : Array[@storage.RecordMutationEvent]
}

///|
/// Read-only transactional context passed to interaction admission condition evaluators.
pub struct ConditionCheckContext {
  priv tx : &@driver.TransactionConn
  priv storage : @storage.ERStorage
  interaction_ctx : InteractionContext
}

///|
pub async fn ConditionCheckContext::find_records(
  self : ConditionCheckContext,
  entity_name : String,
  match_exp~ : @storage.MatchExp = @storage.MatchExp::All,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
) -> Array[@storage.Record] raise RuntimeError {
  self.storage.find_in_tx(self.tx, entity_name, match_exp~, query~) catch {
    err => raise RuntimeError::Storage(err)
  }
}

///|
/// Guarded transactional write context passed to interaction action handlers.
/// Enforces `DerivedFieldGuard` on every fact mutation.
pub struct ActionWriteContext {
  priv tx : &@driver.TransactionConn
  priv storage : @storage.ERStorage
  priv derived_guard : DerivedFieldGuard
  priv events : Array[@storage.RecordMutationEvent]
}

///|
pub async fn ActionWriteContext::create_fact(
  self : ActionWriteContext,
  entity_name : String,
  data : Map[String, @driver.SqlValue],
) -> @storage.Record raise RuntimeError {
  self.derived_guard.check_write(entity_name, data)
  self.storage.create_in_tx(self.tx, entity_name, data, self.events) catch {
    err => raise RuntimeError::Storage(err)
  }
}

///|
pub async fn ActionWriteContext::update_fact(
  self : ActionWriteContext,
  entity_name : String,
  match_exp : @storage.MatchExp,
  patch : Map[String, @driver.SqlValue],
) -> Array[@storage.Record] raise RuntimeError {
  self.derived_guard.check_write(entity_name, patch)
  self.storage.update_in_tx(self.tx, entity_name, match_exp, patch, self.events) catch {
    err => raise RuntimeError::Storage(err)
  }
}

///|
pub async fn ActionWriteContext::delete_fact(
  self : ActionWriteContext,
  entity_name : String,
  match_exp : @storage.MatchExp,
) -> Array[@storage.Record] raise RuntimeError {
  self.derived_guard.check_delete(entity_name)
  self.storage.delete_in_tx(self.tx, entity_name, match_exp, self.events) catch {
    err => raise RuntimeError::Storage(err)
  }
}

///|
pub async fn ActionWriteContext::find_records(
  self : ActionWriteContext,
  entity_name : String,
  match_exp~ : @storage.MatchExp = @storage.MatchExp::All,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
) -> Array[@storage.Record] raise RuntimeError {
  self.storage.find_in_tx(self.tx, entity_name, match_exp~, query~) catch {
    err => raise RuntimeError::Storage(err)
  }
}

///|
/// Transactional interaction controller coordinating admission, fact writes,
/// event persistence, and pluggable computation handles.
pub struct Controller {
  schema : @core.Schema
  storage : @storage.ERStorage
  derived_guard : DerivedFieldGuard
  priv driver : &@driver.DatabaseDriver
  priv clock : &Clock
  priv condition_handlers : Map[String, async (ConditionCheckContext) -> Bool]
  priv action_handlers : Map[
    String,
    async (ActionWriteContext, InteractionContext) -> Unit,
  ]
  priv computations : Array[&ComputationHandle]
  priv hooks : Array[&RuntimeHook]
}

///|
/// Constructs a new `Controller` bound to `schema` and `driver`.
pub fn Controller::new(
  schema : @core.Schema,
  driver : &@driver.DatabaseDriver,
  clock~ : &Clock = ManualClock::new(),
) -> Controller {
  let storage = @storage.ERStorage::new(schema, driver.dialect())
  let derived_guard = DerivedFieldGuard::from_schema(schema)
  {
    schema,
    storage,
    derived_guard,
    driver,
    clock,
    condition_handlers: Map([]),
    action_handlers: Map([]),
    computations: [],
    hooks: [],
  }
}

///|
pub fn Controller::register_condition(
  self : Controller,
  name : String,
  handler : async (ConditionCheckContext) -> Bool,
) -> Unit {
  self.condition_handlers.set(name, handler)
}

///|
pub fn Controller::register_action(
  self : Controller,
  interaction_name : String,
  handler : async (ActionWriteContext, InteractionContext) -> Unit,
) -> Unit {
  self.action_handlers.set(interaction_name, handler)
}

///|
pub fn Controller::register_computation(
  self : Controller,
  handle : &ComputationHandle,
) -> Unit {
  self.computations.push(handle)
}

///|
pub fn Controller::register_hook(
  self : Controller,
  hook : &RuntimeHook,
) -> Unit {
  self.hooks.push(hook)
}

///|
pub fn Controller::computation_count(self : Controller) -> Int32 {
  self.computations.length()
}

///|
/// Initializes physical storage tables and invokes registered `RuntimeHook::on_setup` hooks.
pub async fn Controller::setup(self : Controller) -> Unit raise RuntimeError {
  self.storage.setup(self.driver) catch {
    err => raise RuntimeError::Storage(err)
  }
  for hook in self.hooks {
    hook.on_setup(self.storage, self.driver)
  }
}

///|
fn validate_payload(
  interaction : @core.Interaction,
  ctx : InteractionContext,
) -> Unit raise RuntimeError {
  match interaction.payload {
    None => ()
    Some(payload_spec) =>
      for item in payload_spec.items {
        if item.required {
          match ctx.payload.get(item.name) {
            None | Some(@driver.SqlValue::Null) =>
              raise RuntimeError::InvalidPayload(
                interaction=interaction.name,
                detail="missing required payload item: " + item.name,
              )
            Some(_) => ()
          }
        }
      }
  }
}

///|
fn sql_value_equals_json(val : @driver.SqlValue?, expected : Json) -> Bool {
  match (val, expected) {
    (Some(@driver.SqlValue::Text(s)), String(e)) => s == e
    (Some(@driver.SqlValue::Int(i)), Number(n, ..)) => i.to_double() == n
    (Some(@driver.SqlValue::Float(f)), Number(n, ..)) => f == n
    (Some(@driver.SqlValue::Bool(b)), True) => b
    (Some(@driver.SqlValue::Bool(b)), False) => !b
    (Some(@driver.SqlValue::Int(1L)), True) => true
    (Some(@driver.SqlValue::Int(0L)), False) => true
    (Some(@driver.SqlValue::Null), Null) | (None, Null) => true
    _ => false
  }
}

///|
fn eval_payload_bool_exp(exp : @core.BoolExp, ctx : InteractionContext) -> Bool {
  match exp {
    @core.BoolExp::True => true
    @core.BoolExp::False => false
    @core.BoolExp::Not(inner) => !eval_payload_bool_exp(inner, ctx)
    @core.BoolExp::And(l, r) =>
      eval_payload_bool_exp(l, ctx) && eval_payload_bool_exp(r, ctx)
    @core.BoolExp::Or(l, r) =>
      eval_payload_bool_exp(l, ctx) || eval_payload_bool_exp(r, ctx)
    @core.BoolExp::Atom(atom) => {
      let lookup_key = if atom.key.has_prefix("payload.") {
        atom.key[8:].to_owned()
      } else {
        atom.key
      }
      let actual = if atom.key == "user_id" {
        match ctx.user_id {
          Some(u) => Some(@driver.SqlValue::Text(u))
          None => Some(@driver.SqlValue::Null)
        }
      } else {
        ctx.payload.get(lookup_key)
      }
      match atom.op {
        @core.MatchOp::Eq(expected) => sql_value_equals_json(actual, expected)
        @core.MatchOp::Ne(expected) => !sql_value_equals_json(actual, expected)
        @core.MatchOp::IsNull =>
          match actual {
            None | Some(@driver.SqlValue::Null) => true
            _ => false
          }
        @core.MatchOp::IsNotNull =>
          match actual {
            None | Some(@driver.SqlValue::Null) => false
            _ => true
          }
        _ => false
      }
    }
  }
}

///|
async fn Controller::evaluate_conditions(
  self : Controller,
  interaction_name : String,
  conds : @core.Conditions,
  check_ctx : ConditionCheckContext,
) -> (Bool, String) raise RuntimeError {
  match conds {
    @core.Conditions::Single(cond) => {
      match cond.predicate {
        Some(pred) =>
          if !eval_payload_bool_exp(pred, check_ctx.interaction_ctx) {
            return (false, cond.name)
          }
        None => ()
      }
      match cond.handler_name {
        Some(hname) =>
          match self.condition_handlers.get(hname) {
            Some(handler) => {
              let ok = handler(check_ctx) catch {
                RuntimeError::AdmissionDenied(interaction~, condition~, reason~) =>
                  raise RuntimeError::AdmissionDenied(
                    interaction~,
                    condition~,
                    reason~,
                  )
                other =>
                  raise RuntimeError::AdmissionDenied(
                    interaction=interaction_name,
                    condition=cond.name,
                    reason=other.to_string(),
                  )
              }
              if !ok {
                return (false, cond.name)
              }
            }
            None =>
              raise RuntimeError::AdmissionDenied(
                interaction=interaction_name,
                condition=cond.name,
                reason="unregistered condition handler: " + hname,
              )
          }
        None => ()
      }
      (true, cond.name)
    }
    @core.Conditions::And(left, right) => {
      let (ok_l, name_l) = self.evaluate_conditions(
        interaction_name, left, check_ctx,
      )
      if !ok_l {
        return (false, name_l)
      }
      self.evaluate_conditions(interaction_name, right, check_ctx)
    }
    @core.Conditions::Or(left, right) => {
      let (ok_l, _name_l) = self.evaluate_conditions(
        interaction_name, left, check_ctx,
      )
      if ok_l {
        return (true, "")
      }
      self.evaluate_conditions(interaction_name, right, check_ctx)
    }
    @core.Conditions::Not(inner) => {
      let (ok, name) = self.evaluate_conditions(
        interaction_name, inner, check_ctx,
      )
      (!ok, name)
    }
  }
}

///|
fn serialize_payload_summary(payload : Map[String, @driver.SqlValue]) -> String {
  let parts : Array[String] = []
  payload.each(fn(k, v) {
    let vs = match v {
      @driver.SqlValue::Null => "null"
      @driver.SqlValue::Int(i) => i.to_string()
      @driver.SqlValue::Float(f) => f.to_string()
      @driver.SqlValue::Text(s) => "\"" + s + "\""
      @driver.SqlValue::Bool(b) => if b { "true" } else { "false" }
      @driver.SqlValue::Bytes(b) => "<bytes:" + b.length().to_string() + ">"
    }
    parts.push("\"" + k + "\":" + vs)
  })
  "{" + parts.join(",") + "}"
}

///|
/// Dispatches an interaction inside a single atomic database transaction:
/// payload validation -> admission conditions -> `_InteractionEvent_` insert ->
/// guarded action execution -> before_commit hooks -> commit (or full rollback on any error).
pub async fn Controller::dispatch(
  self : Controller,
  interaction_name : String,
  ctx : InteractionContext,
) -> DispatchResult raise RuntimeError {
  let interaction = match self.schema.find_interaction(interaction_name) {
    Some(i) => i
    None => raise RuntimeError::UnknownInteraction(interaction_name)
  }
  validate_payload(interaction, ctx)

  let (event_id, events) : (String, Array[@storage.RecordMutationEvent]) = @driver.with_transaction(
    self.driver,
    async fn(tx) {
      let events : Array[@storage.RecordMutationEvent] = []
      match interaction.conditions {
        Some(conds) => {
          let check_ctx : ConditionCheckContext = {
            tx,
            storage: self.storage,
            interaction_ctx: ctx,
          }
          let (admitted, failed_cond) = self.evaluate_conditions(
            interaction_name, conds, check_ctx,
          )
          if !admitted {
            raise RuntimeError::AdmissionDenied(
              interaction=interaction_name,
              condition=failed_cond,
              reason="admission condition evaluated to false",
            )
          }
        }
        None => ()
      }

      let event_data : Map[String, @driver.SqlValue] = Map([])
      event_data.set(
        "interaction_name",
        @driver.SqlValue::Text(interaction_name),
      )
      event_data.set(
        "user_id",
        match ctx.user_id {
          Some(u) => @driver.SqlValue::Text(u)
          None => @driver.SqlValue::Null
        },
      )
      event_data.set(
        "payload_json",
        @driver.SqlValue::Text(serialize_payload_summary(ctx.payload)),
      )
      event_data.set("created_at", @driver.SqlValue::Int(self.clock.now_ms()))

      let event_rec = self.storage.create_in_tx(
        tx,
        interaction.event_entity_name,
        event_data,
        events,
      ) catch {
        err => raise RuntimeError::Storage(err)
      }
      let ev_id = match event_rec.id() {
        Some(id) => id
        None => ""
      }

      match self.action_handlers.get(interaction_name) {
        Some(action_fn) => {
          let write_ctx : ActionWriteContext = {
            tx,
            storage: self.storage,
            derived_guard: self.derived_guard,
            events,
          }
          action_fn(write_ctx, ctx)
        }
        None => ()
      }

      for hook in self.hooks {
        hook.before_commit(tx, events)
      }
      (ev_id, events)
    },
  ) catch {
    RuntimeError::UnknownInteraction(x) =>
      raise RuntimeError::UnknownInteraction(x)
    RuntimeError::InvalidPayload(interaction~, detail~) =>
      raise RuntimeError::InvalidPayload(interaction~, detail~)
    RuntimeError::AdmissionDenied(interaction~, condition~, reason~) =>
      raise RuntimeError::AdmissionDenied(interaction~, condition~, reason~)
    RuntimeError::ActionFailed(interaction~, message~) =>
      raise RuntimeError::ActionFailed(interaction~, message~)
    RuntimeError::DerivedFieldWriteForbidden(entity~, field~) =>
      raise RuntimeError::DerivedFieldWriteForbidden(entity~, field~)
    RuntimeError::CyclicComputationDependency(cycle) =>
      raise RuntimeError::CyclicComputationDependency(cycle)
    RuntimeError::Storage(e) => raise RuntimeError::Storage(e)
    RuntimeError::Driver(e) => raise RuntimeError::Driver(e)
    RuntimeError::ComputationFailed(computation~, message~) =>
      raise RuntimeError::ComputationFailed(computation~, message~)
    RuntimeError::Unsupported(s) => raise RuntimeError::Unsupported(s)
    @driver.DriverError::ConnectionFailed(s) =>
      raise RuntimeError::Driver(@driver.DriverError::ConnectionFailed(s))
    @driver.DriverError::QueryFailed(sqlstate~, message~) =>
      raise RuntimeError::Driver(
        @driver.DriverError::QueryFailed(sqlstate~, message~),
      )
    @driver.DriverError::UniqueViolation(constraint~, message~) =>
      raise RuntimeError::Driver(
        @driver.DriverError::UniqueViolation(constraint~, message~),
      )
    @driver.DriverError::ForeignKeyViolation(message~) =>
      raise RuntimeError::Driver(
        @driver.DriverError::ForeignKeyViolation(message~),
      )
    @driver.DriverError::NotNullViolation(column~, message~) =>
      raise RuntimeError::Driver(
        @driver.DriverError::NotNullViolation(column~, message~),
      )
    @driver.DriverError::RetryableConflict(sqlstate~, message~) =>
      raise RuntimeError::Driver(
        @driver.DriverError::RetryableConflict(sqlstate~, message~),
      )
    @driver.DriverError::TransactionCapability(s) =>
      raise RuntimeError::Driver(@driver.DriverError::TransactionCapability(s))
    @driver.DriverError::Closed =>
      raise RuntimeError::Driver(@driver.DriverError::Closed)
    @driver.DriverError::Unsupported(s) =>
      raise RuntimeError::Driver(@driver.DriverError::Unsupported(s))
    other =>
      raise RuntimeError::ActionFailed(
        interaction=interaction_name,
        message=other.to_string(),
      )
  }

  for hook in self.hooks {
    hook.after_commit(event_id, events)
  }
  { event_id, interaction_name, mutations: events, }
}

///|
/// Creates a fact record outside an interaction while strictly enforcing `DerivedFieldGuard`.
pub async fn Controller::create_fact(
  self : Controller,
  entity_name : String,
  data : Map[String, @driver.SqlValue],
) -> @storage.Record raise RuntimeError {
  self.derived_guard.check_write(entity_name, data)
  @driver.with_transaction(self.driver, async fn(tx) {
    let events : Array[@storage.RecordMutationEvent] = []
    self.storage.create_in_tx(tx, entity_name, data, events)
  }) catch {
    @storage.StorageError::UnknownEntity(e) =>
      raise RuntimeError::Storage(@storage.StorageError::UnknownEntity(e))
    @storage.StorageError::UnknownProperty(entity~, property~) =>
      raise RuntimeError::Storage(
        @storage.StorageError::UnknownProperty(entity~, property~),
      )
    @storage.StorageError::RecordNotFound(entity~, id~) =>
      raise RuntimeError::Storage(
        @storage.StorageError::RecordNotFound(entity~, id~),
      )
    @storage.StorageError::Driver(d) => raise RuntimeError::Driver(d)
    @storage.StorageError::InvalidRecord(s) =>
      raise RuntimeError::Storage(@storage.StorageError::InvalidRecord(s))
    @storage.StorageError::InvalidQuery(s) =>
      raise RuntimeError::Storage(@storage.StorageError::InvalidQuery(s))
    @storage.StorageError::Unsupported(s) =>
      raise RuntimeError::Storage(@storage.StorageError::Unsupported(s))
    other =>
      raise RuntimeError::ActionFailed(
        interaction="create_fact",
        message=other.to_string(),
      )
  }
}

///|
/// Queries records from the controller's underlying `ERStorage`.
pub async fn Controller::find_records(
  self : Controller,
  entity_name : String,
  match_exp~ : @storage.MatchExp = @storage.MatchExp::All,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
) -> Array[@storage.Record] raise RuntimeError {
  self.storage.find(self.driver, entity_name, match_exp~, query~) catch {
    err => raise RuntimeError::Storage(err)
  }
}
