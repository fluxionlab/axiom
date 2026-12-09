///|
fn resolve_idempotency_spec_participation(
  spec : @core.IdempotencySpec?,
  op_name : String,
  event_source_name : String,
  interaction_key_override : String?,
  ctx : InteractionContext,
) -> (String, String)? raise RuntimeError {
  match spec {
    None => None
    Some(idem) =>
      match extract_context_path_string(ctx, idem.key_path) {
        None => None
        Some(key) => {
          let scope_namespace = match idem.scope {
            @core.IdempotencyScope::EventSourceScope =>
              "event_source:" + event_source_name
            @core.IdempotencyScope::InteractionScope =>
              match interaction_key_override {
                Some(k) if k.length() > 0 => "interaction:" + k
                _ => "interaction:" + op_name
              }
            @core.IdempotencyScope::CustomScope(custom_ns) => {
              if custom_ns.length() == 0 {
                raise RuntimeError::Idempotency(
                  code=IdempotencyErrorCode::Conflict,
                  scope_namespace="",
                  idempotency_key=key,
                  interaction=op_name,
                  message="CustomScope idempotency namespace must not be empty",
                )
              }
              "custom:" + custom_ns
            }
          }
          Some((scope_namespace, key))
        }
      }
  }
}

///|
/// Resolves `(scope_namespace, idempotency_key)` for a dispatch if the interaction (or its matching
/// declared `EventSource`) participates in idempotency and the context carries a non-empty key.
fn resolve_idempotency_participation(
  schema : @core.Schema,
  interaction : @core.Interaction,
  ctx : InteractionContext,
) -> (String, String)? raise RuntimeError {
  let matching_es = schema.find_event_source(interaction.name)
  let spec = match interaction.idempotency {
    Some(s) => Some(s)
    None =>
      match matching_es {
        Some(es) => es.idempotency
        None => None
      }
  }
  let es_name = match matching_es {
    Some(es) => es.name
    None => interaction.name
  }
  let interaction_key_override = match matching_es {
    Some(es) => es.idempotency_interaction_key
    None => None
  }
  resolve_idempotency_spec_participation(
    spec,
    interaction.name,
    es_name,
    interaction_key_override,
    ctx,
  )
}

///|
/// Resolves `(scope_namespace, idempotency_key)` for `Controller::dispatch_event_source`.
fn resolve_event_source_idempotency_participation(
  es : @core.EventSource,
  ctx : InteractionContext,
) -> (String, String)? raise RuntimeError {
  resolve_idempotency_spec_participation(
    es.idempotency,
    es.name,
    es.name,
    es.idempotency_interaction_key,
    ctx,
  )
}

///|
fn encode_idempotency_result_json(
  event_id : String,
  interaction_name : String,
) -> String {
  let obj : Map[String, Json] = Map([])
  obj.set("event_id", Json::string(event_id))
  obj.set("interaction_name", Json::string(interaction_name))
  Json::object(obj).stringify()
}

///|
fn decode_idempotency_event_id(result_json : String?) -> String {
  match result_json {
    None => ""
    Some(raw) => {
      let parsed = @json.parse(raw) catch { _ => return "" }
      match parsed {
        Object(map) =>
          match map.get("event_id") {
            Some(String(ev_id)) => ev_id
            _ => ""
          }
        _ => ""
      }
    }
  }
}

///|
fn encode_idempotency_after_context(after_ctx : Map[String, Json]) -> String {
  Json::object(after_ctx).stringify()
}

///|
fn decode_idempotency_after_context(
  context_json : String?,
) -> Map[String, Json] {
  let out : Map[String, Json] = Map([])
  match context_json {
    None => out
    Some(raw) => {
      let parsed = @json.parse(raw) catch { _ => return out }
      match parsed {
        Object(map) => {
          map.each(fn(k, v) { out.set(k, v) })
          out
        }
        _ => out
      }
    }
  }
}

///|
/// Loads an entry from `_DispatchIdempotency_` inside an active transaction.
pub async fn Controller::load_idempotency_in_tx(
  self : Controller,
  tx : &@driver.TransactionConn,
  scope_namespace : String,
  idempotency_key : String,
) -> @storage.DispatchIdempotencyRow? raise RuntimeError {
  let use_for_update = self.driver.capabilities().supports_for_update
  self.storage.load_dispatch_idempotency_in_tx(
    tx,
    scope_namespace,
    idempotency_key,
    supports_for_update=Some(use_for_update),
  ) catch {
    err => raise RuntimeError::Storage(err)
  }
}

///|
/// Claims `(scope_namespace, idempotency_key)` as `'in_flight'` inside an active transaction.
/// Maps existing `'in_flight'` to `RuntimeError::Idempotency(code=InFlight, ...)` and
/// existing `'succeeded'` to `RuntimeError::Idempotency(code=Conflict, ...)` without
/// aborting a PostgreSQL transaction.
pub async fn Controller::claim_idempotency_in_tx(
  self : Controller,
  tx : &@driver.TransactionConn,
  scope_namespace : String,
  idempotency_key : String,
  created_at~ : Int64? = None,
) -> Unit raise RuntimeError {
  let ts = match created_at {
    Some(t) => t
    None => self.clock.now_ms()
  }
  let use_for_update = self.driver.capabilities().supports_for_update
  let outcome = self.storage.claim_dispatch_idempotency_in_tx(
    tx,
    scope_namespace,
    idempotency_key,
    ts,
    supports_for_update=Some(use_for_update),
  ) catch {
    err => raise RuntimeError::Storage(err)
  }
  match outcome {
    @storage.DispatchIdempotencyClaimOutcome::Claimed => ()
    @storage.DispatchIdempotencyClaimOutcome::AlreadyInFlight(_) =>
      raise RuntimeError::Idempotency(
        code=IdempotencyErrorCode::InFlight,
        scope_namespace~,
        idempotency_key~,
        interaction="",
        message="An attempt with the same idempotency key is already in flight (" +
          scope_namespace +
          "/" +
          idempotency_key +
          ")",
      )
    @storage.DispatchIdempotencyClaimOutcome::AlreadySucceeded(_) =>
      raise RuntimeError::Idempotency(
        code=IdempotencyErrorCode::Conflict,
        scope_namespace~,
        idempotency_key~,
        interaction="",
        message="Idempotency key already completed (" +
          scope_namespace +
          "/" +
          idempotency_key +
          ")",
      )
  }
}

///|
/// Transitions a claimed `'in_flight'` entry in `_DispatchIdempotency_` to `'succeeded'`.
/// Automatically redacts any declared `@sensitivity(Secret)` JSON keys from `result_json`
/// and `context_json` prior to persistence (`D-09`, `C03-06`).
pub async fn Controller::finish_idempotency_in_tx(
  self : Controller,
  tx : &@driver.TransactionConn,
  scope_namespace : String,
  idempotency_key : String,
  result_json~ : String? = None,
  context_json~ : String? = None,
  created_at~ : Int64? = None,
) -> Unit raise RuntimeError {
  let ts = match created_at {
    Some(t) => t
    None => self.clock.now_ms()
  }
  let secret_keys = collect_all_schema_secret_keys(self.schema)
  let clean_result_json = match result_json {
    Some(raw) => Some(redact_json_string_secrets(raw, secret_keys, []))
    None => None
  }
  let clean_context_json = match context_json {
    Some(raw) => Some(redact_json_string_secrets(raw, secret_keys, []))
    None => None
  }
  let ok = self.storage.finish_dispatch_idempotency_in_tx(
    tx, scope_namespace, idempotency_key, clean_result_json, clean_context_json,
    ts,
  ) catch {
    err => raise RuntimeError::Storage(err)
  }
  if !ok {
    raise RuntimeError::Idempotency(
      code=IdempotencyErrorCode::Conflict,
      scope_namespace~,
      idempotency_key~,
      interaction="",
      message="Cannot finish idempotency key that is not in_flight (" +
        scope_namespace +
        "/" +
        idempotency_key +
        ")",
    )
  }
}
