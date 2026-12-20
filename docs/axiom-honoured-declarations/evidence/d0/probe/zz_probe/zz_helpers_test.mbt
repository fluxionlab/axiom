///|
/// Shared helpers for the execution probes (issue #23 hypothesis verification).
/// Probes never assert on the interesting behaviour; they print `PROBE Hn:` lines.
fn zp_val(v : @driver.SqlValue?) -> String {
  match v {
    None => "<absent>"
    Some(@driver.SqlValue::Null) => "NULL"
    Some(@driver.SqlValue::Text(s)) => "Text(\"" + s + "\")"
    Some(@driver.SqlValue::Int(i)) => "Int(" + i.to_string() + ")"
    Some(@driver.SqlValue::Bool(b)) => "Bool(" + b.to_string() + ")"
    Some(@driver.SqlValue::Float(f)) => "Float(" + f.to_string() + ")"
    Some(_) => "<other>"
  }
}

///|
fn zp_row(rec : @storage.Record, cols : Array[String]) -> String {
  let parts : Array[String] = []
  for c in cols {
    parts.push(c + "=" + zp_val(rec.get(c)))
  }
  "{" + parts.join(", ") + "}"
}

///|
fn zp_rows(recs : Array[@storage.Record], cols : Array[String]) -> String {
  let parts : Array[String] = []
  for r in recs {
    parts.push(zp_row(r, cols))
  }
  "rows(" + recs.length().to_string() + ")=[" + parts.join("; ") + "]"
}

///|
/// Reads `key` from the `payload_json` text column of an interaction event row.
fn zp_payload_text(ev : @storage.RecordMutationEvent, key : String) -> String? {
  let rec = match ev.record {
    Some(r) => r
    None => return None
  }
  let raw = match rec.get("payload_json") {
    Some(@driver.SqlValue::Text(s)) => s
    _ => return None
  }
  let j = @json.parse(raw) catch { _ => return None }
  match j {
    Object(m) =>
      match m.get(key) {
        Some(String(s)) => Some(s)
        _ => None
      }
    _ => None
  }
}

///|
fn zp_event_names(evs : Array[@storage.RecordMutationEvent]) -> String {
  let parts : Array[String] = []
  for e in evs {
    parts.push(@debug.to_string(e.kind) + ":" + e.record_name)
  }
  "[" + parts.join(", ") + "]"
}

///|
async fn zp_dispatch(
  ctrl : @runtime.Controller,
  name : String,
  ctx : @runtime.InteractionContext,
  label : String,
) -> @runtime.DispatchResult? {
  let res = ctrl.dispatch(name, ctx) catch {
    err => {
      println(label + " dispatch(" + name + ") ERROR: " + @debug.to_string(err))
      return None
    }
  }
  println(
    label +
    " dispatch(" +
    name +
    ") OK: isolation=" +
    @debug.to_string(res.isolation) +
    " attempts=" +
    res.attempts.to_string() +
    " read_only=" +
    res.read_only.to_string() +
    " mutations=" +
    zp_event_names(res.mutations),
  )
  Some(res)
}

///|
async fn zp_all(
  ctrl : @runtime.Controller,
  entity : String,
  cols : Array[String],
  label : String,
) -> Array[@storage.Record] {
  let recs = ctrl.find_records(entity) catch {
    err => {
      println(
        label + " find_records(" + entity + ") ERROR: " + @debug.to_string(err),
      )
      return []
    }
  }
  println(label + " " + entity + " " + zp_rows(recs, cols))
  recs
}

///|
fn zp_string_item(name : String, required~ : Bool = true) -> @core.PayloadItem {
  @core.PayloadItem::new(
    name,
    @core.PayloadItemType::Scalar(@core.ScalarType::String),
    required~,
  )
}

///|
fn zp_text(s : String) -> @driver.SqlValue {
  @driver.SqlValue::Text(s)
}
