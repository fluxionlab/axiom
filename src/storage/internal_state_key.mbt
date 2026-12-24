// The keys under which `_RealDictionary_` holds the state computations keep
// between events, and the rule that state under the older key format is never
// taken for absent. Every key is built here; every access by key in this
// package passes through `ERStorage::admit_key`.

///|
/// The kinds of state computations keep. A kind and an owner name a namespace.
#derive(Eq, Debug)
pub(all) enum InternalStateFamily {
  JoinItem
  Sum
  Average
  BooleanCounters
  Extremum
  StateMachine
  RealTime
  ProjectionKey
  ProjectionSource
  TransformSource
  TransformIndex
  SequenceCounter
  /// What a computation of the application keeps under names it chooses.
  Application
}

///|
#derive(Eq, Debug)
pub(all) enum RealTimePart {
  LastTime
  NextTime
  Generation
}

///|
/// One piece of state inside the namespace of its owner. `host_id` is `None`
/// for a computation of the whole database.
#derive(Eq, Debug)
pub(all) enum InternalStateSlot {
  JoinItem(host_id~ : String, link_id~ : String)
  Sum(host_id~ : String?)
  Average(host_id~ : String?)
  BooleanCounters(host_id~ : String?)
  Extremum(host_id~ : String?)
  StateMachine(host_id~ : String?)
  RealTime(part~ : RealTimePart, host_id~ : String?)
  ProjectionKey(canonical_key~ : String)
  ProjectionSource(source_alias~ : String, source_id~ : String)
  TransformSource(source_id~ : String)
  TransformIndex
  SequenceCounter(scope_json~ : String)
  /// `name` is any text.
  Application(name~ : String)
}

///|
/// Marks the current key format. No key of the older format starts with it.
let internal_state_marker : String = "__axiom_state__:"

///|
fn InternalStateFamily::token(self : InternalStateFamily) -> String {
  match self {
    JoinItem => "agg_item"
    Sum => "sum"
    Average => "avg"
    BooleanCounters => "bool"
    Extremum => "ext"
    StateMachine => "sm"
    RealTime => "rt"
    ProjectionKey => "kp_key"
    ProjectionSource => "kp_src"
    TransformSource => "tf"
    TransformIndex => "tf_idx"
    SequenceCounter => "seq"
    Application => "app"
  }
}

///|
fn InternalStateFamily::from_token(token : String) -> InternalStateFamily? {
  match token {
    "agg_item" => Some(JoinItem)
    "sum" => Some(Sum)
    "avg" => Some(Average)
    "bool" => Some(BooleanCounters)
    "ext" => Some(Extremum)
    "sm" => Some(StateMachine)
    "rt" => Some(RealTime)
    "kp_key" => Some(ProjectionKey)
    "kp_src" => Some(ProjectionSource)
    "tf" => Some(TransformSource)
    "tf_idx" => Some(TransformIndex)
    "seq" => Some(SequenceCounter)
    "app" => Some(Application)
    _ => None
  }
}

///|
/// The kind of state the slot is of.
pub fn InternalStateSlot::family(
  self : InternalStateSlot,
) -> InternalStateFamily {
  match self {
    JoinItem(..) => InternalStateFamily::JoinItem
    Sum(..) => InternalStateFamily::Sum
    Average(..) => InternalStateFamily::Average
    BooleanCounters(..) => InternalStateFamily::BooleanCounters
    Extremum(..) => InternalStateFamily::Extremum
    StateMachine(..) => InternalStateFamily::StateMachine
    RealTime(..) => InternalStateFamily::RealTime
    ProjectionKey(..) => InternalStateFamily::ProjectionKey
    ProjectionSource(..) => InternalStateFamily::ProjectionSource
    TransformSource(..) => InternalStateFamily::TransformSource
    TransformIndex => InternalStateFamily::TransformIndex
    SequenceCounter(..) => InternalStateFamily::SequenceCounter
    Application(..) => InternalStateFamily::Application
  }
}

///|
fn RealTimePart::token(self : RealTimePart) -> String {
  match self {
    LastTime => "last"
    NextTime => "next"
    Generation => "gen"
  }
}

///|
/// The sub-key as a list. Within a family, lists and slots correspond one to
/// one; `from_parts` is the inverse.
fn InternalStateSlot::parts(self : InternalStateSlot) -> Array[String] {
  match self {
    JoinItem(host_id~, link_id~) => [host_id, link_id]
    Sum(host_id~)
    | Average(host_id~)
    | BooleanCounters(host_id~)
    | Extremum(host_id~)
    | StateMachine(host_id~) =>
      match host_id {
        Some(id) => [id]
        None => []
      }
    RealTime(part~, host_id=Some(id)) => [part.token(), id]
    RealTime(part~, host_id=None) => [part.token()]
    ProjectionKey(canonical_key~) => [canonical_key]
    ProjectionSource(source_alias~, source_id~) => [source_alias, source_id]
    TransformSource(source_id~) => [source_id]
    TransformIndex => []
    SequenceCounter(scope_json~) => [scope_json]
    Application(name~) => [name]
  }
}

///|
fn InternalStateSlot::from_parts(
  family : InternalStateFamily,
  parts : Array[String],
) -> InternalStateSlot? {
  let host_id : String? = parts.get(0)
  match (family, parts) {
    (JoinItem, [host_id, link_id]) => Some(JoinItem(host_id~, link_id~))
    (Sum, [] | [_]) => Some(Sum(host_id~))
    (Average, [] | [_]) => Some(Average(host_id~))
    (BooleanCounters, [] | [_]) => Some(BooleanCounters(host_id~))
    (Extremum, [] | [_]) => Some(Extremum(host_id~))
    (StateMachine, [] | [_]) => Some(StateMachine(host_id~))
    (RealTime, [token, ..] as all) if all.length() <= 2 => {
      let part = match token {
        "last" => RealTimePart::LastTime
        "next" => RealTimePart::NextTime
        "gen" => RealTimePart::Generation
        _ => return None
      }
      Some(RealTime(part~, host_id=parts.get(1)))
    }
    (ProjectionKey, [canonical_key]) => Some(ProjectionKey(canonical_key~))
    (ProjectionSource, [source_alias, source_id]) =>
      Some(ProjectionSource(source_alias~, source_id~))
    (TransformSource, [source_id]) => Some(TransformSource(source_id~))
    (TransformIndex, []) => Some(TransformIndex)
    (SequenceCounter, [scope_json]) => Some(SequenceCounter(scope_json~))
    (Application, [name]) => Some(Application(name~))
    _ => None
  }
}

///|
/// Whether the code unit at `i` is half of a surrogate pair without the other.
fn is_unpaired_surrogate(text : String, i : Int32) -> Bool {
  let is_high = fn(k : Int32) {
    k >= 0 &&
    k < text.length() &&
    text.unsafe_get(k).to_int() >= 0xD800 &&
    text.unsafe_get(k).to_int() < 0xDC00
  }
  let is_low = fn(k : Int32) {
    k < text.length() &&
    text.unsafe_get(k).to_int() >= 0xDC00 &&
    text.unsafe_get(k).to_int() < 0xE000
  }
  (is_high(i) && !is_low(i + 1)) || (is_low(i) && !is_high(i - 1))
}

///|
/// Text both databases store as it is: a NUL or an unpaired surrogate, which
/// a driver would truncate at or replace, is written out, and so is `\`.
/// Reversible, and the identity on text without the three.
fn escape_key_part(raw : String) -> String {
  let out = StringBuilder()
  let mut plain_from = 0
  for i in 0..<raw.length() {
    let unit = raw.unsafe_get(i).to_int()
    let escaped = if unit == 0 {
      "\\0"
    } else if unit == '\\' {
      "\\\\"
    } else if is_unpaired_surrogate(raw, i) {
      "\\u" + unit.to_string(radix=16)
    } else {
      continue
    }
    out.write_string(raw.unsafe_substring(start=plain_from, end=i))
    out.write_string(escaped)
    plain_from = i + 1
  }
  if plain_from == 0 {
    return raw
  }
  out.write_string(raw.unsafe_substring(start=plain_from, end=raw.length()))
  out.to_string()
}

///|
/// The namespace of the state of kind `family` that `owner` keeps: the prefix
/// all of its keys share. `owner` is the id of the computation; for
/// `SequenceCounter` it is the name of the sequence.
///
/// The length in front of `owner` makes the namespace of one owner no prefix
/// of the namespace of another, whatever characters the two contain.
pub fn internal_state_namespace(
  family : InternalStateFamily,
  owner : String,
) -> String {
  let owner = escape_key_part(owner)
  internal_state_marker +
  family.token() +
  ":" +
  owner.length().to_string() +
  ":" +
  owner +
  ":"
}

///|
/// The key of one piece of state. Different (kind, owner, slot) give different
/// keys: `decode_internal_state_key` recovers all three.
///
/// After the namespace come the number of parts of the sub-key and the parts,
/// each but the last behind its length. The last part ends the key, so the
/// keys of a slot over all hosts are one text followed by the host id.
pub fn internal_state_key(owner : String, slot : InternalStateSlot) -> String {
  let parts = slot.parts()
  let out = StringBuilder()
  out.write_string(internal_state_namespace(slot.family(), owner))
  out.write_string(parts.length().to_string())
  out.write_string(":")
  for i, part in parts {
    let part = escape_key_part(part)
    if i + 1 < parts.length() {
      out.write_string(part.length().to_string())
      out.write_string(":")
      out.write_string(part)
      out.write_string(":")
    } else {
      out.write_string(part)
    }
  }
  out.to_string()
}

///|
/// SQL for the key of a slot whose last part is the text `last_part_sql`,
/// given `prefix_sql`, the key of the same slot with an empty last part.
pub fn internal_state_key_sql(
  prefix_sql : String,
  last_part_sql : String,
) -> String {
  prefix_sql + " || REPLACE(" + last_part_sql + ", '\\', '\\\\')"
}

///|
fn unescape_key_part(text : String) -> String? {
  let out = StringBuilder()
  let n = text.length()
  let mut i = 0
  while i < n {
    let unit = text.unsafe_get(i).to_int()
    if unit != '\\' {
      out.write_string(text.unsafe_substring(start=i, end=i + 1))
      i = i + 1
      continue
    }
    if i + 1 >= n {
      return None
    }
    match text.unsafe_get(i + 1).to_int() {
      '0' => {
        out.write_string("\u{0}")
        i = i + 2
      }
      '\\' => {
        out.write_string("\\")
        i = i + 2
      }
      'u' => {
        if i + 6 > n {
          return None
        }
        let mut value = 0
        for k = i + 2; k < i + 6; k = k + 1 {
          let c = text.unsafe_get(k).to_int()
          let digit = if c >= '0' && c <= '9' {
            c - '0'
          } else if c >= 'a' && c <= 'f' {
            c - 'a' + 10
          } else {
            return None
          }
          value = value * 16 + digit
        }
        out.write_char(value.unsafe_to_char())
        i = i + 6
      }
      _ => return None
    }
  }
  Some(out.to_string())
}

///|
/// Reads the decimal number at `from` and the `:` behind it.
fn read_key_number(key : String, from : Int32) -> (Int32, Int32)? {
  let mut i = from
  let mut value = 0
  while i < key.length() && i - from < 9 {
    let c = key.unsafe_get(i).to_int()
    if c == ':' {
      return if i == from { None } else { Some((value, i + 1)) }
    }
    if c < '0' || c > '9' {
      return None
    }
    value = value * 10 + (c - '0')
    i = i + 1
  }
  None
}

///|
/// Reads the `length:text:` at `from`.
fn read_key_part(key : String, from : Int32) -> (String, Int32)? {
  guard read_key_number(key, from) is Some((length, start)) else { return None }
  let end = start + length
  guard end < key.length() && key.unsafe_get(end).to_int() == ':' else {
    return None
  }
  guard unescape_key_part(key.unsafe_substring(start~, end~)) is Some(part) else {
    return None
  }
  Some((part, end + 1))
}

///|
/// The owner and the slot `key` was built from; `None` when
/// `internal_state_key` gives no such key.
pub fn decode_internal_state_key(key : String) -> (String, InternalStateSlot)? {
  guard key.has_prefix(internal_state_marker) else { return None }
  let mut at = internal_state_marker.length()
  let token_from = at
  while at < key.length() && key.unsafe_get(at).to_int() != ':' {
    at = at + 1
  }
  guard at < key.length() else { return None }
  guard InternalStateFamily::from_token(
      key.unsafe_substring(start=token_from, end=at),
    )
    is Some(family) else {
    return None
  }
  guard read_key_part(key, at + 1) is Some((owner, after_owner)) else {
    return None
  }
  guard read_key_number(key, after_owner) is Some((arity, after_arity)) else {
    return None
  }
  let parts : Array[String] = []
  at = after_arity
  for i = 0; i + 1 < arity; i = i + 1 {
    guard read_key_part(key, at) is Some((part, next)) else { return None }
    parts.push(part)
    at = next
  }
  if arity > 0 {
    guard unescape_key_part(key.unsafe_substring(start=at, end=key.length()))
      is Some(last) else {
      return None
    }
    parts.push(last)
  }
  guard InternalStateSlot::from_parts(family, parts) is Some(slot) else {
    return None
  }
  // One spelling only: what does not encode back to `key` is not a key.
  if internal_state_key(owner, slot) == key {
    Some((owner, slot))
  } else {
    None
  }
}

///|
/// What keys of the older format begin with, by kind of state. `None` for the
/// state of an application, which chose its keys freely.
fn InternalStateFamily::older_prefix(self : InternalStateFamily) -> String? {
  match self {
    Application => None
    _ => Some("__axiom_" + self.token() + "__:")
  }
}

///|
/// The key the older format gave the same piece of state. Several pieces may
/// share one, which is why the format was replaced. `None` when the older key
/// does not follow from the slot.
fn older_internal_state_key(
  owner : String,
  slot : InternalStateSlot,
) -> String? {
  guard slot.family().older_prefix() is Some(prefix) else { return None }
  let start = prefix + owner
  let host = fn(host_id : String?) { host_id.unwrap_or("__global__") }
  match slot {
    JoinItem(host_id~, link_id~) => Some(start + ":" + host_id + ":" + link_id)
    Sum(host_id~)
    | Average(host_id~)
    | BooleanCounters(host_id~)
    | Extremum(host_id~)
    | StateMachine(host_id~) => Some(start + ":" + host(host_id))
    RealTime(part~, host_id~) =>
      Some(start + ":" + host(host_id) + ":" + part.token())
    ProjectionKey(canonical_key~) => Some(start + ":" + canonical_key)
    ProjectionSource(source_alias~, source_id~) =>
      Some(start + ":" + source_alias + ":" + source_id)
    TransformSource(source_id~) => Some(start + ":" + source_id)
    TransformIndex => Some(start)
    SequenceCounter(scope_json~) => Some(start + ":" + scope_json)
    Application(..) => None
  }
}

///|
fn older_format_error(key : String) -> StorageError {
  StorageError::OlderInternalState(
    key~,
    message="internal state is stored under an older key format; upgrade the database before running this version on it",
  )
}

///|
/// Whether the database stores `text` unchanged. A host read back under
/// another id than it was given would not find its state again.
fn stored_unchanged(d : @driver.Dialect, text : String) -> Bool {
  for i in 0..<text.length() {
    if is_unpaired_surrogate(text, i) ||
      (d is Postgres && text.unsafe_get(i).to_int() == 0) {
      return false
    }
  }
  true
}

///|
/// The key under which the older format would hold what `key` names; `None`
/// when `key` is not a key of computation state, or its older key does not
/// follow from it. Refuses a key of the older format, so that nothing reads or
/// writes one, a malformed key, and a key or sub-key the database cannot store:
/// it would be taken for another, which may be a computation's.
fn older_format_key(
  d : @driver.Dialect,
  key : String,
) -> String? raise StorageError {
  if !stored_unchanged(d, key) {
    // Without the key: an error is written out, which half a pair cannot be.
    raise StorageError::InvalidRecord(
      "a dictionary key has a NUL or half a surrogate pair, which the database cannot store",
    )
  }
  if key.has_prefix(internal_state_marker) {
    guard decode_internal_state_key(key) is Some((owner, slot)) else {
      raise StorageError::InvalidRecord(
        "malformed internal state key '" + key + "'",
      )
    }
    let older = older_internal_state_key(owner, slot)
    if older is Some(_) &&
      !slot.parts().iter().all(part => stored_unchanged(d, part)) {
      raise StorageError::InvalidRecord(
        "internal state key '" + key + "' names text the database cannot store",
      )
    }
    return older
  }
  if key.has_prefix("__axiom_") &&
    !framework_key_prefixes.iter().any(prefix => key.has_prefix(prefix)) {
    raise older_format_error(key)
  }
  None
}

///|
/// What the keys of the outcomes external processes settled with begin with.
pub let external_process_settlement_prefix : String = "__axiom_ep_settled__:"

///|
/// What the framework keeps in the dictionary beside the state of
/// computations, by what the keys begin with. Any other key that begins with
/// `__axiom_` is one of computation state, of the older format unless it
/// begins with `internal_state_marker`.
let framework_key_prefixes : Array[String] = [
  external_process_settlement_prefix,
]

///|
/// SQL that holds for the rows under the older key format. Exact in every
/// collation, unlike a range of keys.
fn older_rows_sql(d : @driver.Dialect) -> String {
  let begins_with = fn(text : String) {
    "substr(" +
    d.quote_identifier("key") +
    ", 1, " +
    text.length().to_string() +
    ") = '" +
    text +
    "'"
  }
  begins_with("__axiom_") +
  " AND NOT (" +
  [internal_state_marker, ..framework_key_prefixes]
  .map(begins_with)
  .join(" OR ") +
  ")"
}

///|
/// Raises `OlderInternalState` while the database holds any state under the
/// older key format, whoever's it is: the older key does not say for certain,
/// and the owner may have had another id. Reads the whole dictionary once and
/// remembers that there was none, never that there was one, so that an upgrade
/// takes effect at once.
async fn ERStorage::refuse_older_state(
  self : ERStorage,
  query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow] raise @driver.DriverError,
  d : @driver.Dialect,
) -> Unit raise StorageError {
  if self.no_older_state {
    return
  }
  let rows = query(
    "SELECT " +
    d.quote_identifier("key") +
    " FROM " +
    d.quote_identifier(real_dictionary_table_name) +
    " WHERE " +
    older_rows_sql(d) +
    " LIMIT 1",
    [],
  ) catch {
    err => raise StorageError::Driver(err)
  }
  for row in rows {
    raise older_format_error(
      row.get("key").bind(@driver.SqlValue::as_text).unwrap_or("(unreadable)"),
    )
  }
  self.no_older_state = true
}

///|
/// What every access to the dictionary by key does first, on the connection
/// the access uses: checks the key (`older_format_key`, whose result this
/// gives) and, for a key of computation state, the database
/// (`refuse_older_state`).
async fn ERStorage::admit_key(
  self : ERStorage,
  query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow] raise @driver.DriverError,
  d : @driver.Dialect,
  key : String,
) -> String? raise StorageError {
  let older = older_format_key(d, key)
  if key.has_prefix(internal_state_marker) {
    self.refuse_older_state(query, d)
  }
  older
}

///|
/// SQL that holds while no row is stored under the key in `placeholder`.
fn no_older_row_sql(d : @driver.Dialect, placeholder : String) -> String {
  "NOT EXISTS (SELECT 1 FROM " +
  d.quote_identifier(real_dictionary_table_name) +
  " AS older WHERE older." +
  d.quote_identifier("key") +
  " = " +
  placeholder +
  ")"
}

///|
/// Deletes the state of the given kinds that `owner` keeps, and no other.
///
/// Refuses as every access to state does (`refuse_older_state`), and while a
/// row under the older key format may belong to `owner`. Such a row need not be
/// its own: the older format does not tell `a` from `a:b`.
pub async fn ERStorage::clear_internal_state_in_tx(
  self : ERStorage,
  _cap : @kernel.Cap,
  tx : &@driver.TransactionConn,
  owner : String,
  families : Array[InternalStateFamily],
) -> Unit raise StorageError {
  if families.is_empty() {
    return
  }
  let d = tx.dialect()
  self.refuse_older_state(
    async fn(sql, params) raise @driver.DriverError { tx.query(sql, params) },
    d,
  )
  let table = d.quote_identifier(real_dictionary_table_name)
  let key = d.quote_identifier("key")
  let starts_with = fn(n : Int32) {
    match d {
      @driver.Dialect::Postgres =>
        "starts_with(" + key + ", " + d.placeholder(n) + ")"
      @driver.Dialect::Sqlite =>
        "instr(" + key + ", " + d.placeholder(n) + ") = 1"
    }
  }
  let older : Array[String] = []
  let older_params : Array[@driver.SqlValue] = []
  let own : Array[String] = []
  let own_params : Array[@driver.SqlValue] = []
  for i, family in families {
    if family.older_prefix() is Some(prefix) {
      let n = older_params.length() + 1
      // The one kind whose older key ends with the owner.
      if family is TransformIndex {
        older.push(key + " = " + d.placeholder(n))
        older_params.push(@driver.SqlValue::Text(prefix + owner))
      } else {
        older.push(starts_with(n))
        older_params.push(@driver.SqlValue::Text(prefix + owner + ":"))
      }
    }
    own.push(starts_with(i + 1))
    own_params.push(
      @driver.SqlValue::Text(internal_state_namespace(family, owner)),
    )
  }
  if !older.is_empty() {
    let rows = tx.query(
      "SELECT " +
      key +
      " FROM " +
      table +
      " WHERE " +
      older.join(" OR ") +
      " LIMIT 1",
      older_params,
    ) catch {
      err => raise StorageError::Driver(err)
    }
    for row in rows {
      raise older_format_error(
        row.get("key").bind(@driver.SqlValue::as_text).unwrap_or("(unreadable)"),
      )
    }
  }
  let _ = tx.execute(
    "DELETE FROM " + table + " WHERE " + own.join(" OR "),
    own_params,
  ) catch {
    err => raise StorageError::Driver(err)
  }
}
