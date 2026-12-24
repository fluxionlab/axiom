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
      match extract_context_path_string(op_name, ctx, idem.key_path) {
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
/// What a dispatch with an idempotency key is told apart by. A dispatch with the same namespace
/// and the same `stored_key` is taken for this one made again, and is this one only where
/// `payload_digest` is the same too.
priv struct IdempotentDispatch {
  scope_namespace : String
  /// The key as it was given, which errors tell.
  key : String
  /// The key together with who dispatches: `_DispatchIdempotency_.idempotency_key`.
  stored_key : String
  payload_digest : String
  /// Whether it is known who dispatches. Whoever has the key of someone who gave no name may be
  /// anybody.
  known_caller : Bool
}

///|
/// Who dispatches, as far as the keys of one are not those of another. Two that differ in any of it
/// have no key in common, even where the namespace and the key they give are the same:
///
/// - `Sender` dispatches an interaction. It is a person, a part of the system, or a part of the
///   system for a person; or, with neither, someone who has given no name, and all of those are one.
/// - `Source` is an outside system that reports, of a person or not. Sources that are declared with
///   one namespace have their keys in common.
///
/// These are all that have keys. The firing of a trigger is made under a `DispatchClaim`, and what
/// has become of an external process is settled under the fence of the attempt: each takes effect
/// once by that, neither looks for a key nor leaves one, whatever key its payload has.
priv enum KeyHolder {
  /// `system` is the caller an `InternalDispatchCredential` names.
  Sender(user~ : String?, system~ : String?)
  Source(user~ : String?)
}

///|
/// The key `key` of `holder`, as `_DispatchIdempotency_` holds it: an object with `key`, with
/// `source` for a source, and with `user` and `system` where there are any.
fn idempotency_key_of(key : String, holder : KeyHolder) -> String {
  let fields : Map[String, Json] = Map([("key", Json::string(key))])
  let (user, system) = match holder {
    Sender(user~, system~) => (user, system)
    Source(user~) => {
      fields.set("source", Json::boolean(true))
      (user, None)
    }
  }
  if user is Some(user) {
    fields.set("user", Json::string(user))
  }
  if system is Some(system) {
    fields.set("system", Json::string(system))
  }
  @core.canonical_json_stringify(Json::object(fields))
}

///|
/// The digest two dispatches with one key are compared by. An item kept secret is not in it, and
/// neither is a secret within another item: a short one could be found out from the digest. Two
/// payloads that differ in nothing else have the same. It depends on the context alone, not on
/// what secrets the caller happens to know of by now.
fn idempotency_payload_digest(
  ctx : InteractionContext,
  withheld : Map[String, Bool],
  secret_keys : Map[String, Bool],
) -> String {
  let told : Map[String, @driver.SqlValue] = Map([])
  for name, value in ctx.payload {
    if !withheld.contains(name) {
      told.set(name, value)
    }
  }
  @core.sha256_canonical_json(
    encode_idempotency_fields_map(
      told,
      secret_keys,
      collect_secret_values_from_context(ctx, secret_keys),
    ),
  )
}

///|
/// How the dispatch of `interaction` is told apart, if the interaction (or the `EventSource`
/// declared with its name) is idempotent and the context has a key.
fn Controller::idempotent_dispatch(
  self : Controller,
  interaction : @core.Interaction,
  plan_opt : @core.InteractionExecutionPlan?,
  ctx : InteractionContext,
  internal_credential : InternalDispatchCredential?,
  secret_keys : Map[String, Bool],
) -> IdempotentDispatch? raise RuntimeError {
  let matching_es = self.schema.find_event_source(interaction.name)
  let spec = match (interaction.idempotency, matching_es) {
    (Some(s), _) => Some(s)
    (None, Some(es)) => es.idempotency
    (None, None) => None
  }
  let participation = resolve_idempotency_spec_participation(
    spec,
    interaction.name,
    interaction.name,
    matching_es.bind(es => es.idempotency_interaction_key),
    ctx,
  )
  guard participation is Some((scope_namespace, key)) else { return None }
  let system = internal_credential.map(credential => credential.caller())
  Some({
    scope_namespace,
    key,
    stored_key: idempotency_key_of(key, Sender(user=ctx.user_id, system~)),
    known_caller: ctx.user_id is Some(_) || system is Some(_),
    payload_digest: idempotency_payload_digest(
      ctx,
      self.withheld_payload_items(interaction, plan_opt),
      secret_keys,
    ),
  })
}

///|
/// How the dispatch of an event source is told apart.
fn Controller::idempotent_event_source_dispatch(
  _self : Controller,
  es : @core.EventSource,
  ctx : InteractionContext,
  secret_keys : Map[String, Bool],
) -> IdempotentDispatch? raise RuntimeError {
  let participation = resolve_idempotency_spec_participation(
    es.idempotency,
    es.name,
    es.name,
    es.idempotency_interaction_key,
    ctx,
  )
  guard participation is Some((scope_namespace, key)) else { return None }
  Some({
    scope_namespace,
    key,
    stored_key: idempotency_key_of(key, Source(user=ctx.user_id)),
    known_caller: true,
    payload_digest: idempotency_payload_digest(ctx, secret_keys, secret_keys),
  })
}

///|
fn IdempotentDispatch::error(
  self : IdempotentDispatch,
  code : IdempotencyErrorCode,
  name : String,
  message : String,
) -> RuntimeError {
  RuntimeError::Idempotency(
    code~,
    scope_namespace=self.scope_namespace,
    idempotency_key=self.key,
    interaction=name,
    message=message + " (" + self.scope_namespace + "/" + self.key + ")",
  )
}

///|
fn mutation_kind_to_idempotency_str(kind : @core.MutationEventKind) -> String {
  match kind {
    @core.MutationEventKind::Create => "create"
    @core.MutationEventKind::Update => "update"
    @core.MutationEventKind::Delete => "delete"
    @core.MutationEventKind::Any => "any"
  }
}

///|
fn idempotency_str_to_mutation_kind(s : String) -> @core.MutationEventKind? {
  match s {
    "create" => Some(@core.MutationEventKind::Create)
    "update" => Some(@core.MutationEventKind::Update)
    "delete" => Some(@core.MutationEventKind::Delete)
    "any" => Some(@core.MutationEventKind::Any)
    _ => None
  }
}

///|
fn idempotency_hex_nibble(n : Int32) -> Char {
  let digits = [
    '0', '1', '2', '3', '4', '5', '6', '7', '8', '9', 'a', 'b', 'c', 'd', 'e', 'f',
  ]
  digits[n & 0x0f]
}

///|
fn idempotency_parse_hex_nibble(c : Char) -> Int32? {
  if c >= '0' && c <= '9' {
    Some(c.to_int() - '0'.to_int())
  } else if c >= 'a' && c <= 'f' {
    Some(10 + (c.to_int() - 'a'.to_int()))
  } else if c >= 'A' && c <= 'F' {
    Some(10 + (c.to_int() - 'A'.to_int()))
  } else {
    None
  }
}

///|
fn encode_idempotency_bytes_hex(bs : Bytes) -> String {
  let buf = StringBuilder()
  for i = 0; i < bs.length(); i = i + 1 {
    let b = bs[i].to_int()
    buf.write_char(idempotency_hex_nibble((b >> 4) & 0x0f))
    buf.write_char(idempotency_hex_nibble(b & 0x0f))
  }
  buf.to_string()
}

///|
fn decode_idempotency_bytes_hex(hex : String) -> Bytes? {
  let chars = hex.to_array()
  if chars.length() % 2 != 0 {
    return None
  }
  let out : Array[Byte] = []
  let mut i = 0
  while i < chars.length() {
    let hi = match idempotency_parse_hex_nibble(chars[i]) {
      Some(v) => v
      None => return None
    }
    let lo = match idempotency_parse_hex_nibble(chars[i + 1]) {
      Some(v) => v
      None => return None
    }
    out.push(((hi << 4) | lo).to_byte())
    i = i + 2
  }
  Some(Bytes::from_array(out))
}

///|
fn idempotency_json_contains_secret(
  val : Json,
  secret_keys : Map[String, Bool],
  secret_values : Array[String],
  depth : Int32,
) -> Bool {
  if depth > @text.MAX_READ_JSON_DEPTH {
    return true
  }
  match val {
    Object(map) => {
      let mut found = false
      map.each(fn(k, v) {
        if !found {
          if secret_keys.contains(k) ||
            idempotency_json_contains_secret(
              v,
              secret_keys,
              secret_values,
              depth + 1,
            ) {
            found = true
          }
        }
      })
      found
    }
    Array(items) => {
      for item in items {
        if idempotency_json_contains_secret(
            item,
            secret_keys,
            secret_values,
            depth + 1,
          ) {
          return true
        }
      }
      false
    }
    String(s) => {
      for tok in secret_values {
        if tok.length() > 0 && s.contains(tok) {
          return true
        }
      }
      if !secret_keys.is_empty() {
        let trimmed = s.trim()
        if trimmed.has_prefix("{") || trimmed.has_prefix("[") {
          let nested_opt : Json? = Some(@text.parse_json(s)) catch {
            TooDeep => return true
            NotJson(_) => None
          }
          match nested_opt {
            Some(Object(_) as nested) | Some(Array(_) as nested) =>
              if idempotency_json_contains_secret(
                  nested,
                  secret_keys,
                  secret_values,
                  depth + 1,
                ) {
                return true
              }
            _ => ()
          }
        }
      }
      false
    }
    _ => false
  }
}

///|
fn redact_idempotency_nested_json(
  val : Json,
  secret_keys : Map[String, Bool],
  secret_values : Array[String],
  depth : Int32,
) -> Json {
  if depth > @text.MAX_READ_JSON_DEPTH {
    return Json::string(@text.UNSEARCHED_JSON)
  }
  match val {
    Object(map) => {
      let clean : Map[String, Json] = Map([])
      map.each(fn(k, v) {
        if !secret_keys.contains(k) {
          clean.set(
            k,
            redact_idempotency_nested_json(
              v,
              secret_keys,
              secret_values,
              depth + 1,
            ),
          )
        }
      })
      Json::object(clean)
    }
    Array(items) =>
      Json::array(
        items.map(fn(item) {
          redact_idempotency_nested_json(
            item,
            secret_keys,
            secret_values,
            depth + 1,
          )
        }),
      )
    String(s) =>
      Json::string(
        sanitize_idempotency_text_value(
          s,
          secret_keys,
          secret_values,
          depth=depth + 1,
        ),
      )
    other => other
  }
}

///|
fn sanitize_idempotency_text_value(
  s : String,
  secret_keys : Map[String, Bool],
  secret_values : Array[String],
  depth~ : Int32 = 0,
) -> String {
  if secret_keys.is_empty() && secret_values.length() == 0 {
    return s
  }
  if !secret_keys.is_empty() {
    let trimmed = s.trim()
    if trimmed.has_prefix("{") || trimmed.has_prefix("[") {
      let parsed_opt : Json? = Some(@text.parse_json(s)) catch {
        TooDeep => return @text.UNSEARCHED_JSON
        NotJson(_) => None
      }
      match parsed_opt {
        Some(Object(_) as parsed) | Some(Array(_) as parsed) =>
          if idempotency_json_contains_secret(
              parsed, secret_keys, secret_values, depth,
            ) {
            return @text.json_text(
              redact_idempotency_nested_json(
                parsed, secret_keys, secret_values, depth,
              ),
            )
          } else {
            return s
          }
        _ => ()
      }
    }
  }
  if secret_values.length() == 0 {
    s
  } else {
    @storage.sanitize_secret_text(s, secret_values)
  }
}

///|
fn encode_idempotency_sql_value(
  val : @driver.SqlValue,
  secret_keys : Map[String, Bool],
  secret_values : Array[String],
) -> Json {
  let obj : Map[String, Json] = Map([])
  match val {
    @driver.SqlValue::Null => obj.set("$t", Json::string("null"))
    @driver.SqlValue::Bool(b) => {
      obj.set("$t", Json::string("bool"))
      obj.set("$v", Json::boolean(b))
    }
    @driver.SqlValue::Int(i) => {
      obj.set("$t", Json::string("int"))
      obj.set("$v", Json::string(i.to_string()))
    }
    @driver.SqlValue::Float(f) => {
      obj.set("$t", Json::string("float"))
      if f.is_nan() {
        obj.set("$v", Json::string("NaN"))
      } else if f.is_inf() {
        if f > 0.0 {
          obj.set("$v", Json::string("Infinity"))
        } else {
          obj.set("$v", Json::string("-Infinity"))
        }
      } else {
        obj.set("$v", Json::number(f))
      }
    }
    @driver.SqlValue::Decimal(d) => {
      obj.set("$t", Json::string("decimal"))
      obj.set("$v", Json::string(d.to_string()))
      obj.set("$scale", Json::number(d.scale.to_double()))
    }
    @driver.SqlValue::Text(s) => {
      obj.set("$t", Json::string("text"))
      obj.set(
        "$v",
        Json::string(
          sanitize_idempotency_text_value(s, secret_keys, secret_values),
        ),
      )
    }
    @driver.SqlValue::Bytes(bs) => {
      obj.set("$t", Json::string("bytes"))
      obj.set("$v", Json::string(encode_idempotency_bytes_hex(bs)))
    }
  }
  Json::object(obj)
}

///|
fn decode_idempotency_sql_value(val : Json) -> @driver.SqlValue? {
  match val {
    Object(map) =>
      match map.get("$t") {
        Some(String("null")) => Some(@driver.SqlValue::Null)
        Some(String("bool")) =>
          match map.get("$v") {
            Some(True) => Some(@driver.SqlValue::Bool(true))
            Some(False) => Some(@driver.SqlValue::Bool(false))
            _ => None
          }
        Some(String("int")) =>
          match map.get("$v") {
            Some(String(s)) =>
              match @exact_int.from_text(s) {
                Some(i) => Some(@driver.SqlValue::Int(i))
                None => None
              }
            Some(Number(n, repr~)) =>
              match @exact_int.from_json_number(n, repr) {
                Ok(i) => Some(@driver.SqlValue::Int(i))
                Err(_) => None
              }
            _ => None
          }
        Some(String("float")) =>
          match map.get("$v") {
            Some(Number(n, ..)) => Some(@driver.SqlValue::Float(n))
            Some(String("NaN")) => Some(@driver.SqlValue::Float(0.0 / 0.0))
            Some(String("Infinity")) => Some(@driver.SqlValue::Float(1.0 / 0.0))
            Some(String("-Infinity")) =>
              Some(@driver.SqlValue::Float(-1.0 / 0.0))
            _ => None
          }
        Some(String("decimal")) =>
          match map.get("$v") {
            Some(String(s)) => {
              let parsed_opt : @core.DecimalValue? = Some(
                @core.DecimalValue::from_string(s),
              ) catch {
                _ => None
              }
              match parsed_opt {
                Some(d) =>
                  match map.get("$scale") {
                    Some(Number(sc, ..)) => {
                      let target_scale = sc.to_int()
                      if target_scale >= 0 && target_scale != d.scale {
                        let rescaled_opt : @core.DecimalValue? = Some(
                          d.rescale(target_scale),
                        ) catch {
                          _ => None
                        }
                        match rescaled_opt {
                          Some(rd) => Some(@driver.SqlValue::Decimal(rd))
                          None => Some(@driver.SqlValue::Decimal(d))
                        }
                      } else {
                        Some(@driver.SqlValue::Decimal(d))
                      }
                    }
                    _ => Some(@driver.SqlValue::Decimal(d))
                  }
                None => None
              }
            }
            _ => None
          }
        Some(String("text")) =>
          match map.get("$v") {
            Some(String(s)) => Some(@driver.SqlValue::Text(s))
            _ => None
          }
        Some(String("bytes")) =>
          match map.get("$v") {
            Some(String(hex)) =>
              match decode_idempotency_bytes_hex(hex) {
                Some(bs) => Some(@driver.SqlValue::Bytes(bs))
                None => None
              }
            _ => None
          }
        _ => None
      }
    _ => None
  }
}

///|
fn encode_idempotency_fields_map(
  fields : Map[String, @driver.SqlValue],
  secret_keys : Map[String, Bool],
  secret_values : Array[String],
) -> Json {
  let obj : Map[String, Json] = Map([])
  fields.each(fn(k, v) {
    obj.set(k, encode_idempotency_sql_value(v, secret_keys, secret_values))
  })
  Json::object(obj)
}

///|
fn decode_idempotency_fields_map(val : Json) -> Map[String, @driver.SqlValue] {
  let out : Map[String, @driver.SqlValue] = Map([])
  match val {
    Object(map) =>
      map.each(fn(k, v) {
        match decode_idempotency_sql_value(v) {
          Some(sv) => out.set(k, sv)
          None => ()
        }
      })
    _ => ()
  }
  out
}

///|
fn encode_idempotency_node_links(
  links : Map[String, @storage.HydratedNodeLinks],
) -> Json {
  let obj : Map[String, Json] = Map([])
  links.each(fn(k, v) {
    let entry : Map[String, Json] = Map([])
    match v {
      @storage.HydratedNodeLinks::One(None) => {
        entry.set("$card", Json::string("one"))
        entry.set("$index", Json::null())
      }
      @storage.HydratedNodeLinks::One(Some(idx)) => {
        entry.set("$card", Json::string("one"))
        entry.set("$index", Json::number(idx.to_double()))
      }
      @storage.HydratedNodeLinks::Many(indices) => {
        entry.set("$card", Json::string("many"))
        entry.set(
          "$indices",
          Json::array(indices.map(fn(i) { Json::number(i.to_double()) })),
        )
      }
    }
    obj.set(k, Json::object(entry))
  })
  Json::object(obj)
}

///|
fn decode_idempotency_node_links(
  val : Json,
) -> Map[String, @storage.HydratedNodeLinks] {
  let out : Map[String, @storage.HydratedNodeLinks] = Map([])
  match val {
    Object(map) =>
      map.each(fn(k, v) {
        match v {
          Object(entry) =>
            match entry.get("$card") {
              Some(String("one")) =>
                match entry.get("$index") {
                  Some(Number(n, ..)) =>
                    out.set(
                      k,
                      @storage.HydratedNodeLinks::One(Some(n.to_int())),
                    )
                  _ => out.set(k, @storage.HydratedNodeLinks::One(None))
                }
              Some(String("many")) => {
                let indices : Array[Int32] = []
                match entry.get("$indices") {
                  Some(Array(arr)) =>
                    for item in arr {
                      match item {
                        Number(n, ..) => indices.push(n.to_int())
                        _ => ()
                      }
                    }
                  _ => ()
                }
                out.set(k, @storage.HydratedNodeLinks::Many(indices))
              }
              _ => ()
            }
          _ => ()
        }
      })
    _ => ()
  }
  out
}

///|
fn encode_idempotency_related_record(
  rr : @storage.RelatedRecord,
  secret_keys : Map[String, Bool],
  secret_values : Array[String],
) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set(
    "$fields",
    encode_idempotency_fields_map(rr.fields, secret_keys, secret_values),
  )
  if rr.nested_nodes.length() > 0 {
    let nodes = rr.nested_nodes.map(fn(n) {
      let nobj : Map[String, Json] = Map([])
      nobj.set(
        "$fields",
        encode_idempotency_fields_map(n.fields, secret_keys, secret_values),
      )
      if !n.links.is_empty() {
        nobj.set("$links", encode_idempotency_node_links(n.links))
      }
      Json::object(nobj)
    })
    obj.set("$nested_nodes", Json::array(nodes))
  }
  if !rr.nested_links.is_empty() {
    obj.set("$nested_links", encode_idempotency_node_links(rr.nested_links))
  }
  Json::object(obj)
}

///|
fn decode_idempotency_related_record(val : Json) -> @storage.RelatedRecord? {
  match val {
    Object(map) => {
      let fields = match map.get("$fields") {
        Some(f) => decode_idempotency_fields_map(f)
        None => Map([])
      }
      let nested_nodes : Array[@storage.HydratedNode] = []
      match map.get("$nested_nodes") {
        Some(Array(arr)) =>
          for item in arr {
            match item {
              Object(nobj) => {
                let nfields = match nobj.get("$fields") {
                  Some(f) => decode_idempotency_fields_map(f)
                  None => Map([])
                }
                let nlinks = match nobj.get("$links") {
                  Some(l) => decode_idempotency_node_links(l)
                  None => Map([])
                }
                nested_nodes.push(
                  @storage.HydratedNode::new(fields=nfields, links=nlinks),
                )
              }
              _ => ()
            }
          }
        _ => ()
      }
      let nested_links = match map.get("$nested_links") {
        Some(l) => decode_idempotency_node_links(l)
        None => Map([])
      }
      Some(@storage.RelatedRecord::new(fields~, nested_nodes~, nested_links~))
    }
    _ => None
  }
}

///|
fn encode_idempotency_record(
  rec : @storage.Record,
  secret_keys : Map[String, Bool],
  secret_values : Array[String],
) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set(
    "$fields",
    encode_idempotency_fields_map(rec.fields, secret_keys, secret_values),
  )
  if !rec.relations.is_empty() {
    let rels : Map[String, Json] = Map([])
    rec.relations.each(fn(k, hrel) {
      let entry : Map[String, Json] = Map([])
      match hrel {
        @storage.HydratedRelation::One(None) => {
          entry.set("$card", Json::string("one"))
          entry.set("$value", Json::null())
        }
        @storage.HydratedRelation::One(Some(rr)) => {
          entry.set("$card", Json::string("one"))
          entry.set(
            "$value",
            encode_idempotency_related_record(rr, secret_keys, secret_values),
          )
        }
        @storage.HydratedRelation::Many(list) => {
          entry.set("$card", Json::string("many"))
          entry.set(
            "$values",
            Json::array(
              list.map(fn(rr) {
                encode_idempotency_related_record(
                  rr, secret_keys, secret_values,
                )
              }),
            ),
          )
        }
      }
      rels.set(k, Json::object(entry))
    })
    obj.set("$relations", Json::object(rels))
  }
  Json::object(obj)
}

///|
fn decode_idempotency_record(val : Json) -> @storage.Record? {
  match val {
    Object(map) => {
      let fields = match map.get("$fields") {
        Some(f) => decode_idempotency_fields_map(f)
        None => Map([])
      }
      let relations : Map[String, @storage.HydratedRelation] = Map([])
      match map.get("$relations") {
        Some(Object(rels)) =>
          rels.each(fn(k, v) {
            match v {
              Object(entry) =>
                match entry.get("$card") {
                  Some(String("one")) =>
                    match entry.get("$value") {
                      Some(Null) | None =>
                        relations.set(k, @storage.HydratedRelation::One(None))
                      Some(rr_json) =>
                        relations.set(
                          k,
                          @storage.HydratedRelation::One(
                            decode_idempotency_related_record(rr_json),
                          ),
                        )
                    }
                  Some(String("many")) => {
                    let list : Array[@storage.RelatedRecord] = []
                    match entry.get("$values") {
                      Some(Array(arr)) =>
                        for item in arr {
                          match decode_idempotency_related_record(item) {
                            Some(rr) => list.push(rr)
                            None => ()
                          }
                        }
                      _ => ()
                    }
                    relations.set(k, @storage.HydratedRelation::Many(list))
                  }
                  _ => ()
                }
              _ => ()
            }
          })
        _ => ()
      }
      Some(@storage.Record::new(fields~, relations~))
    }
    _ => None
  }
}

///|
fn encode_idempotency_mutation_event(
  ev : @storage.RecordMutationEvent,
  secret_keys : Map[String, Bool],
  secret_values : Array[String],
) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("$kind", Json::string(mutation_kind_to_idempotency_str(ev.kind)))
  obj.set("$record_name", Json::string(ev.record_name))
  obj.set(
    "$record_id",
    Json::string(@storage.sanitize_secret_text(ev.record_id, secret_values)),
  )
  match ev.record {
    Some(rec) =>
      obj.set(
        "$record",
        encode_idempotency_record(rec, secret_keys, secret_values),
      )
    None => obj.set("$record", Json::null())
  }
  match ev.old_record {
    Some(old_rec) =>
      obj.set(
        "$old_record",
        encode_idempotency_record(old_rec, secret_keys, secret_values),
      )
    None => obj.set("$old_record", Json::null())
  }
  obj.set(
    "$changed_keys",
    Json::array(ev.changed_keys.map(fn(k) { Json::string(k) })),
  )
  Json::object(obj)
}

///|
fn decode_idempotency_mutation_event(
  val : Json,
) -> @storage.RecordMutationEvent? {
  match val {
    Object(map) => {
      let kind = match map.get("$kind") {
        Some(String(s)) =>
          match idempotency_str_to_mutation_kind(s) {
            Some(k) => k
            None => return None
          }
        _ => return None
      }
      let record_name = match map.get("$record_name") {
        Some(String(s)) => s
        _ => return None
      }
      let record_id = match map.get("$record_id") {
        Some(String(s)) => s
        _ => ""
      }
      let record = match map.get("$record") {
        Some(Null) | None => None
        Some(r) => decode_idempotency_record(r)
      }
      let old_record = match map.get("$old_record") {
        Some(Null) | None => None
        Some(r) => decode_idempotency_record(r)
      }
      let changed_keys : Array[String] = []
      match map.get("$changed_keys") {
        Some(Array(arr)) =>
          for item in arr {
            match item {
              String(k) => changed_keys.push(k)
              _ => ()
            }
          }
        _ => ()
      }
      Some(
        @storage.RecordMutationEvent::new(
          kind~,
          record_name~,
          record_id~,
          record~,
          old_record~,
          changed_keys~,
        ),
      )
    }
    _ => None
  }
}

///|
/// Where `_DispatchIdempotency_.result_json` has the digest of the payload.
let idempotency_payload_digest_key : String = "payload_sha256"

///|
fn encode_idempotency_result_json(
  event_id : String,
  interaction_name : String,
  payload_digest : String,
  mutations : Array[@storage.RecordMutationEvent],
  secret_keys : Map[String, Bool],
  secret_values : Array[String],
  deferred_to_ms? : Int64,
) -> String {
  let obj : Map[String, Json] = Map([])
  if deferred_to_ms is Some(ms) {
    obj.set("scheduled_trigger_deferred_to_ms", Json::string(ms.to_string()))
  }
  obj.set(
    "event_id",
    Json::string(@storage.sanitize_secret_text(event_id, secret_values)),
  )
  obj.set("interaction_name", Json::string(interaction_name))
  obj.set(idempotency_payload_digest_key, Json::string(payload_digest))
  let encoded_mutations = mutations.map(fn(ev) {
    encode_idempotency_mutation_event(ev, secret_keys, secret_values)
  })
  obj.set("mutations", Json::array(encoded_mutations))
  @text.json_text(Json::object(obj))
}

///|
/// What `_DispatchIdempotency_.result_json` keeps of a dispatch.
priv struct KeptDispatchResult {
  event_id : String
  mutations : Array[@storage.RecordMutationEvent]
  deferred_to_ms : Int64?
}

///|
/// Reads what `encode_idempotency_result_json` wrote. What is missing or cannot be read is empty.
fn decode_idempotency_result(result_json : String?) -> KeptDispatchResult {
  let parsed = @text.parse_json(result_json.unwrap_or("{}")) catch {
    _ => Json::object(Map([]))
  }
  let kept = match parsed {
    Object(kept) => kept
    _ => Map([])
  }
  {
    event_id: match kept.get("event_id") {
      Some(String(id)) => id
      _ => ""
    },
    mutations: match kept.get("mutations") {
      Some(Array(events)) =>
        events.filter_map(decode_idempotency_mutation_event)
      _ => []
    },
    deferred_to_ms: match kept.get("scheduled_trigger_deferred_to_ms") {
      Some(String(ms)) => @exact_int.from_text(ms)
      _ => None
    },
  }
}

///|
fn encode_idempotency_after_context(after_ctx : Map[String, Json]) -> String {
  @text.json_text(Json::object(after_ctx))
}

///|
fn decode_idempotency_after_context(
  context_json : String?,
) -> Map[String, Json] {
  let out : Map[String, Json] = Map([])
  match context_json {
    None => out
    Some(raw) => {
      let parsed = @text.parse_json(raw) catch { _ => return out }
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
/// What an earlier dispatch with the same key left for a replay.
priv struct ReplayedDispatch {
  event_id : String
  events : Array[@storage.RecordMutationEvent]
  deferred_to_ms : Int64?
  after_dispatch_context : Map[String, Json]
}

///|
/// Whether `row` is of `idem` itself and not of another dispatch with its key.
fn IdempotentDispatch::made(
  self : IdempotentDispatch,
  row : @storage.DispatchIdempotencyRow,
) -> Bool {
  guard row.result_json is Some(raw) else { return false }
  let stored = @text.parse_json(raw) catch { _ => return false }
  stored is Object(fields) &&
  fields.get(idempotency_payload_digest_key) is Some(String(digest)) &&
  digest == self.payload_digest
}

///|
/// What `row` has for `idem`, which has its key. One whose payload was another is refused, and
/// told nothing of what the first one did.
fn Controller::replay_of(
  self : Controller,
  idem : IdempotentDispatch,
  row : @storage.DispatchIdempotencyRow,
  name : String,
  secret_keys : Map[String, Bool],
  secret_values : Array[String],
) -> ReplayedDispatch raise RuntimeError {
  if row.state is InFlight {
    raise idem.error(
      InFlight,
      name,
      "An attempt with the same idempotency key is already in flight",
    )
  }
  if !idem.made(row) {
    raise idem.error(
      PayloadMismatch,
      name,
      "The idempotency key was used with another payload",
    )
  }
  let kept = decode_idempotency_result(row.result_json)
  {
    event_id: kept.event_id,
    events: self.redact_mutation_events(kept.mutations),
    deferred_to_ms: kept.deferred_to_ms,
    after_dispatch_context: redact_json_map_secrets(
      decode_idempotency_after_context(row.context_json),
      secret_keys,
      secret_values,
    ),
  }
}

///|
/// The row an earlier dispatch with the key of `idem` has left.
async fn Controller::earlier_dispatch(
  self : Controller,
  tx : &@driver.TransactionConn,
  idem : IdempotentDispatch,
) -> @storage.DispatchIdempotencyRow? raise RuntimeError {
  self.storage.load_dispatch_idempotency_in_tx(
    tx,
    idem.scope_namespace,
    idem.stored_key,
    supports_for_update=Some(self.driver.capabilities().supports_for_update),
  ) catch {
    err => raise RuntimeError::Storage(err)
  }
}

///|
/// Takes the key of `idem` for this attempt, and gives what is left for a replay where an earlier
/// dispatch has it. The attempt goes on only with `None`.
async fn Controller::replay_or_claim(
  self : Controller,
  tx : &@driver.TransactionConn,
  idem : IdempotentDispatch,
  name : String,
  now_ms : Int64,
  secret_keys : Map[String, Bool],
  secret_values : Array[String],
) -> ReplayedDispatch? raise RuntimeError {
  let replay = row => {
    self.replay_of(idem, row, name, secret_keys, secret_values)
  }
  if self.earlier_dispatch(tx, idem) is Some(row) {
    return Some(replay(row))
  }
  let claim = self.storage.claim_dispatch_idempotency_in_tx(
    @kernel.Cap::mint(),
    tx,
    idem.scope_namespace,
    idem.stored_key,
    now_ms,
    supports_for_update=Some(self.driver.capabilities().supports_for_update),
  ) catch {
    err => raise RuntimeError::Storage(err)
  }
  match claim {
    Claimed => None
    AlreadySucceeded(row) | AlreadyInFlight(row) => Some(replay(row))
  }
}

///|
/// Keeps what the attempt that has the key of `idem` did, for a replay.
async fn Controller::keep_for_replay(
  self : Controller,
  tx : &@driver.TransactionConn,
  idem : IdempotentDispatch,
  name : String,
  event_id : String,
  events : Array[@storage.RecordMutationEvent],
  after_dispatch_context : Map[String, Json],
  deferred_to_ms : Int64?,
  now_ms : Int64,
  secret_keys : Map[String, Bool],
  secret_values : Array[String],
) -> Unit raise RuntimeError {
  let kept = self.storage.finish_dispatch_idempotency_in_tx(
    @kernel.Cap::mint(),
    tx,
    idem.scope_namespace,
    idem.stored_key,
    Some(
      encode_idempotency_result_json(
        event_id,
        name,
        idem.payload_digest,
        self.redact_mutation_events(events),
        secret_keys,
        secret_values,
        deferred_to_ms?,
      ),
    ),
    Some(encode_idempotency_after_context(after_dispatch_context)),
    now_ms,
  ) catch {
    err => raise RuntimeError::Storage(err)
  }
  if !kept {
    raise idem.error(
      Conflict,
      name,
      "Failed to finalize in-flight idempotency key",
    )
  }
}

///|
/// Loads the entry of `idempotency_key` from `_DispatchIdempotency_` inside an active transaction:
/// that of the interaction `user_id` dispatched, or somebody without a name. What a part of the
/// system or an event source has dispatched is not found.
pub async fn Controller::load_idempotency_in_tx(
  self : Controller,
  tx : &@driver.TransactionConn,
  scope_namespace : String,
  idempotency_key : String,
  user_id? : String,
) -> @storage.DispatchIdempotencyRow? raise RuntimeError {
  let use_for_update = self.driver.capabilities().supports_for_update
  self.storage.load_dispatch_idempotency_in_tx(
    tx,
    scope_namespace,
    idempotency_key_of(idempotency_key, Sender(user=user_id, system=None)),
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
  _cap : @kernel.Cap,
  tx : &@driver.TransactionConn,
  scope_namespace : String,
  idempotency_key : String,
  user_id? : String,
  created_at~ : Int64? = None,
) -> Unit raise RuntimeError {
  let ts = match created_at {
    Some(t) => t
    None => self.clock.now_ms()
  }
  let use_for_update = self.driver.capabilities().supports_for_update
  let outcome = self.storage.claim_dispatch_idempotency_in_tx(
    @kernel.Cap::mint(),
    tx,
    scope_namespace,
    idempotency_key_of(idempotency_key, Sender(user=user_id, system=None)),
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
/// and `context_json` prior to persistence.
pub async fn Controller::finish_idempotency_in_tx(
  self : Controller,
  _cap : @kernel.Cap,
  tx : &@driver.TransactionConn,
  scope_namespace : String,
  idempotency_key : String,
  user_id? : String,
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
    @kernel.Cap::mint(),
    tx,
    scope_namespace,
    idempotency_key_of(idempotency_key, Sender(user=user_id, system=None)),
    clean_result_json,
    clean_context_json,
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
