///|
/// Target of a `storage.atomic` primitive (`compare_and_set` or numeric `increment`).
#derive(Eq, Debug)
pub(all) enum AtomicTarget {
  RecordField(entity~ : String, record_id~ : String, property~ : String)
  GlobalKey(String)
}

///|
fn lexical_cmp_str(a : String, b : String) -> Int32 {
  let ac = a.to_array()
  let bc = b.to_array()
  let min_len = if ac.length() < bc.length() {
    ac.length()
  } else {
    bc.length()
  }
  for i = 0; i < min_len; i = i + 1 {
    let ca = ac[i].to_int()
    let cb = bc[i].to_int()
    if ca < cb {
      return -1
    }
    if ca > cb {
      return 1
    }
  }
  if ac.length() < bc.length() {
    -1
  } else if ac.length() > bc.length() {
    1
  } else {
    0
  }
}

///|
fn canonical_json_value(j : Json) -> String {
  match j {
    Null => "null"
    True => "true"
    False => "false"
    Number(n, ..) => if n == 0.0 { "0" } else { Json::number(n).stringify() }
    String(s) => Json::string(s).stringify()
    Array(items) => {
      let parts = items.map(canonical_json_value)
      "[" + parts.join(",") + "]"
    }
    Object(map) => {
      let keys : Array[String] = []
      map.each(fn(k, _v) { keys.push(k) })
      keys.sort_by(lexical_cmp_str)
      let parts : Array[String] = []
      for k in keys {
        match map.get(k) {
          Some(v) =>
            parts.push(
              Json::string(k).stringify() + ":" + canonical_json_value(v),
            )
          None => ()
        }
      }
      "{" + parts.join(",") + "}"
    }
  }
}

///|
fn try_canonical_json_text(raw : String) -> String? {
  let parsed = @json.parse(raw) catch { _ => return None }
  Some(canonical_json_value(parsed))
}

///|
fn looks_like_json_container(s : String) -> Bool {
  let trimmed = s.trim()
  trimmed.has_prefix("{") || trimmed.has_prefix("[")
}

///|
fn values_equal_for_cas(
  a : @driver.SqlValue,
  b : @driver.SqlValue,
  is_json~ : Bool = false,
) -> Bool {
  if a == b {
    return true
  }
  match (a, b) {
    (@driver.SqlValue::Int(i), @driver.SqlValue::Float(f)) => i.to_double() == f
    (@driver.SqlValue::Float(f), @driver.SqlValue::Int(i)) => f == i.to_double()
    (@driver.SqlValue::Text(sa), @driver.SqlValue::Text(sb)) =>
      if is_json ||
        (looks_like_json_container(sa) && looks_like_json_container(sb)) {
        match (try_canonical_json_text(sa), try_canonical_json_text(sb)) {
          (Some(ca), Some(cb)) => ca == cb
          _ => false
        }
      } else {
        false
      }
    _ => false
  }
}

///|
fn validate_mutable_record_atomic_column(
  mapping : EntityMapping,
  property : String,
) -> ColumnMapping raise StorageError {
  if property == "id" {
    raise StorageError::InvalidRecord(
      "cannot perform atomic mutation on primary key 'id' on entity " +
      mapping.entity_name,
    )
  }
  if mapping.has_discriminator && property == merged_type_column_name {
    raise StorageError::InvalidRecord(
      "cannot perform atomic mutation on discriminator column '" +
      merged_type_column_name +
      "' on entity " +
      mapping.entity_name,
    )
  }
  let col = require_column(mapping, property)
  match mapping.identity {
    Some(ident) =>
      if ident.properties.contains(property) {
        raise StorageError::InvalidRecord(
          "cannot perform atomic mutation on immutable identity property '" +
          property +
          "' on entity " +
          mapping.entity_name,
        )
      }
    None => ()
  }
  col
}

///|
/// Atomically increments a numeric record field or `_RealDictionary_` global key
/// inside an active transaction, returning the new persisted value. The database
/// adds, and `events` gets the events of the change: for a record field those of
/// `atomic_delta_in_tx`, for a global key that of `change_global_value_in_tx`.
pub async fn ERStorage::atomic_increment_in_tx(
  self : ERStorage,
  cap : @kernel.Cap,
  tx : &@driver.TransactionConn,
  target : AtomicTarget,
  delta : @driver.SqlValue,
  events : Array[RecordMutationEvent],
  old_record_policy~ : UpdateOldRecordPolicy = UpdateOldRecordPolicy::FullSnapshot,
) -> @driver.SqlValue raise StorageError {
  match target {
    RecordField(entity~, record_id~, property~) => {
      let deltas = Map([(property, delta)])
      let updated = self.atomic_delta_in_tx(
        cap,
        tx,
        entity,
        Eq("id", Text(record_id)),
        deltas,
        events,
        old_record_policy~,
      ) catch {
        err => raise self.sanitize_write_error(entity, deltas, err)
      }
      guard updated is [row, ..] else {
        raise StorageError::RecordNotFound(entity~, id=record_id)
      }
      row.get(property).unwrap_or(Null)
    }
    GlobalKey(key) => self.increment_global_row(tx, key, delta, Some(events))
  }
}

///|
/// Adds `delta` to the dictionary entry `key`, which starts at zero, and gives
/// the sum. Where `events` is given, it gets the event of the change: what the
/// entry was before is read under the lock the sum is written under.
async fn ERStorage::increment_global_row(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  key : String,
  delta : @driver.SqlValue,
  events : Array[RecordMutationEvent]?,
) -> @driver.SqlValue raise StorageError {
  let d = tx.dialect()
  if key.length() == 0 {
    raise StorageError::InvalidRecord(
      "atomic_increment global key must not be empty",
    )
  }
  let older = self.admit_key(
    async fn(sql, params) raise @driver.DriverError { tx.query(sql, params) },
    d,
    key,
  )
  let key_params = [@driver.SqlValue::Text(key)]
  if older is Some(older_key) {
    key_params.push(@driver.SqlValue::Text(older_key))
  }
  let qdict = d.quote_identifier(real_dictionary_table_name)
  let qk = d.quote_identifier("key")
  let qvt = d.quote_identifier("value_type")
  let qvi = d.quote_identifier("value_int")
  let qvf = d.quote_identifier("value_float")
  let qvs = d.quote_identifier("value_text")
  let qvb = d.quote_identifier("value_bytes")
  let before = async fn(
    seeded : @driver.ExecResult,
  ) -> @driver.SqlValue? raise StorageError {
    if events is None || seeded.rows_affected > 0L {
      return None
    }
    self
    .select_global_row(
      async fn(sql, params) raise @driver.DriverError { tx.query(sql, params) },
      d,
      key,
      for_update=d == Postgres,
    )
    .map(decode_global_row)
  }
  let (old_value, new_value) = match delta {
    @driver.SqlValue::Int(n) => {
      let seed_sql = "INSERT INTO " +
        qdict +
        " (" +
        qk +
        ", " +
        qvt +
        ", " +
        qvi +
        ") SELECT " +
        d.placeholder(1) +
        ", 'int', 0 WHERE " +
        (if older is Some(_) {
          no_older_row_sql(d, d.placeholder(2))
        } else {
          "1 = 1"
        }) +
        " ON CONFLICT (" +
        qk +
        ") DO NOTHING"
      let seeded = tx.execute(seed_sql, key_params) catch {
        err => raise StorageError::Driver(err)
      }
      let old_value = before(seeded)
      let delta_expr = match d {
        @driver.Dialect::Postgres => d.placeholder(1) + "::BIGINT"
        @driver.Dialect::Sqlite => d.placeholder(1)
      }
      let upd_sql = "UPDATE " +
        qdict +
        " SET " +
        qvt +
        " = 'int', " +
        qvi +
        " = COALESCE(" +
        qvi +
        ", 0) + " +
        delta_expr +
        ", " +
        qvf +
        " = NULL, " +
        qvs +
        " = NULL, " +
        qvb +
        " = NULL WHERE " +
        qk +
        " = " +
        d.placeholder(2) +
        (if older is Some(_) {
          " AND " + no_older_row_sql(d, d.placeholder(3))
        } else {
          ""
        }) +
        " RETURNING " +
        qvi +
        " AS " +
        d.quote_identifier("value")
      let rows = tx.query(upd_sql, [@driver.SqlValue::Int(n), ..key_params]) catch {
        err => raise StorageError::Driver(err)
      }
      if rows.length() == 0 {
        // Refuses when it was the older format that kept the row out.
        let _ = self.get_global_value_in_tx(tx, key)
        raise StorageError::InvalidRecord(
          "atomic_increment failed to update global key '" + key + "'",
        )
      }
      let sum = match rows[0].get_at(0) {
        Some(@driver.SqlValue::Int(v)) => @driver.SqlValue::Int(v)
        _ =>
          raise StorageError::InvalidRecord(
            "atomic_increment returned non-integer value for global key '" +
            key +
            "'",
          )
      }
      (old_value, sum)
    }
    @driver.SqlValue::Float(f) => {
      if f.is_nan() || f.is_inf() {
        raise StorageError::InvalidRecord(
          "atomic_increment float delta must be finite",
        )
      }
      let seed_sql = "INSERT INTO " +
        qdict +
        " (" +
        qk +
        ", " +
        qvt +
        ", " +
        qvf +
        ") SELECT " +
        d.placeholder(1) +
        ", 'float', 0.0 WHERE " +
        (if older is Some(_) {
          no_older_row_sql(d, d.placeholder(2))
        } else {
          "1 = 1"
        }) +
        " ON CONFLICT (" +
        qk +
        ") DO NOTHING"
      let seeded = tx.execute(seed_sql, key_params) catch {
        err => raise StorageError::Driver(err)
      }
      let old_value = before(seeded)
      let (coalesce_expr, delta_expr) = match d {
        @driver.Dialect::Postgres =>
          (
            "COALESCE(" +
            qvf +
            ", CAST(" +
            qvi +
            " AS DOUBLE PRECISION), 0.0::DOUBLE PRECISION)",
            d.placeholder(1) + "::DOUBLE PRECISION",
          )
        @driver.Dialect::Sqlite =>
          ("COALESCE(" + qvf + ", " + qvi + ", 0.0)", d.placeholder(1))
      }
      let upd_sql = "UPDATE " +
        qdict +
        " SET " +
        qvt +
        " = 'float', " +
        qvi +
        " = NULL, " +
        qvf +
        " = " +
        coalesce_expr +
        " + " +
        delta_expr +
        ", " +
        qvs +
        " = NULL, " +
        qvb +
        " = NULL WHERE " +
        qk +
        " = " +
        d.placeholder(2) +
        (if older is Some(_) {
          " AND " + no_older_row_sql(d, d.placeholder(3))
        } else {
          ""
        }) +
        " RETURNING " +
        qvf +
        " AS " +
        d.quote_identifier("value")
      let rows = tx.query(upd_sql, [@driver.SqlValue::Float(f), ..key_params]) catch {
        err => raise StorageError::Driver(err)
      }
      if rows.length() == 0 {
        // Refuses when it was the older format that kept the row out.
        let _ = self.get_global_value_in_tx(tx, key)
        raise StorageError::InvalidRecord(
          "atomic_increment failed to update global key '" + key + "'",
        )
      }
      let sum = match rows[0].get_at(0) {
        Some(@driver.SqlValue::Float(v)) => @driver.SqlValue::Float(v)
        Some(@driver.SqlValue::Int(v)) => @driver.SqlValue::Float(v.to_double())
        _ =>
          raise StorageError::InvalidRecord(
            "atomic_increment returned non-float value for global key '" +
            key +
            "'",
          )
      }
      (old_value, sum)
    }
    _ =>
      raise StorageError::InvalidRecord(
        "atomic_increment requires Int or Float delta for global key '" +
        key +
        "'",
      )
  }
  if events is Some(events) &&
    global_change_event(key, old_value, new_value) is Some(event) {
    events.push(event)
  }
  new_value
}

///|
/// Atomically increments a numeric record field or `_RealDictionary_` global key
/// in its own standalone transaction on `driver`, returning the new persisted value.
/// The events of the change are not told.
pub async fn ERStorage::atomic_increment(
  self : ERStorage,
  _cap : @kernel.Cap,
  driver : &@driver.DatabaseDriver,
  target : AtomicTarget,
  delta : @driver.SqlValue,
) -> @driver.SqlValue raise StorageError {
  @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(tx) {
    self.atomic_increment_in_tx(@kernel.Cap::mint(), tx, target, delta, [])
  }) catch {
    err => raise lift_driver_or_storage_error(err)
  }
}

///|
/// Atomically compares and sets a record field or `_RealDictionary_` global key
/// inside an active transaction, and says whether it did. The row is locked
/// where `supports_for_update` is true and compared, a record field by the
/// database, JSON and dictionary values by canonical JSON / typed equality; the
/// lock keeps the answer true until the write. A null counts as `default_value`.
///
/// Where it sets, `events` gets the events of the change: for a record field
/// those of `update_in_tx`, which makes the write, for a global key that of
/// `change_global_value_in_tx`. Where it does not, there are none.
pub async fn ERStorage::atomic_compare_and_set_in_tx(
  self : ERStorage,
  cap : @kernel.Cap,
  tx : &@driver.TransactionConn,
  target : AtomicTarget,
  expected : @driver.SqlValue,
  next : @driver.SqlValue,
  events : Array[RecordMutationEvent],
  default_value~ : @driver.SqlValue? = None,
  supports_for_update~ : Bool? = None,
  old_record_policy~ : UpdateOldRecordPolicy = UpdateOldRecordPolicy::FullSnapshot,
) -> Bool raise StorageError {
  let for_update = supports_for_update.unwrap_or(tx.dialect() == Postgres)
  match target {
    RecordField(entity~, record_id~, property~) => {
      let (mapping, view) = self.resolve_entity_target(entity)
      let col = validate_mutable_record_atomic_column(mapping, property)
      if self.table_map.resolve_merged_entity_input(entity) is Some(input) &&
        !input.writable_properties.contains(property) {
        raise StorageError::UnknownProperty(entity~, property~)
      }
      let expected = self.encode_value_for_column(col, expected)
      let default_value = match default_value {
        Some(value) => self.encode_value_for_column(col, value)
        None => Null
      }
      // A `next` the column cannot hold is an error whether or not it is set.
      let _ = self.encode_value_for_column(col, next)
      let of_row : MatchExp = Eq("id", Text(record_id))
      // A row of the table that is not in the view, or is of another input of
      // a merged entity, is not a row of that name.
      if view is Some(_) &&
        self.find_one_in_tx(
          tx,
          entity,
          of_row,
          query=Fields(["id"]),
          for_update~,
        )
        is None {
        return false
      }
      guard self.lock_row_that_holds(
        tx,
        mapping,
        col,
        record_id,
        expected,
        default_value,
        for_update~,
      ) else {
        return false
      }
      let patch = Map([(property, next)])
      let updated = self.update_in_tx(
        cap,
        tx,
        entity,
        of_row,
        patch,
        events,
        old_record_policy~,
      )
      !updated.is_empty()
    }
    GlobalKey(key) =>
      self.compare_and_set_global_row(
        tx,
        key,
        expected,
        next,
        default_value.unwrap_or(Null),
        Some(events),
        for_update~,
      )
  }
}

///|
/// Whether the row `record_id` has `expected` in `col`, where a null counts as
/// `default_value`; both as the column encodes them. The row is locked first.
async fn ERStorage::lock_row_that_holds(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  mapping : EntityMapping,
  col : ColumnMapping,
  record_id : String,
  expected : @driver.SqlValue,
  default_value : @driver.SqlValue,
  for_update~ : Bool,
) -> Bool raise StorageError {
  let d = tx.dialect()
  let column = d.quote_identifier(col.column_name)
  let params : Array[@driver.SqlValue] = [Text(record_id)]
  let is_json = col.logical_kind == Json
  let condition = if is_json {
    ""
  } else if expected.is_null() {
    if !default_value.is_null() {
      return false
    }
    " AND " + column + " IS NULL"
  } else {
    params.push(expected)
    let equal = column + " = " + d.placeholder(2)
    if default_value == expected {
      " AND (" + equal + " OR " + column + " IS NULL)"
    } else {
      " AND " + equal
    }
  }
  let rows = tx.query(
    "SELECT " +
    column +
    " AS " +
    d.quote_identifier("value") +
    " FROM " +
    d.quote_identifier(mapping.table_name) +
    " WHERE " +
    d.quote_identifier("id") +
    " = " +
    d.placeholder(1) +
    condition +
    (if for_update { " FOR UPDATE" } else { "" }),
    params,
  ) catch {
    err => raise StorageError::Driver(err)
  }
  guard rows is [row, ..] else { return false }
  if !is_json {
    return true
  }
  let stored = self.decode_value_for_column(col, row.get_at(0).unwrap_or(Null))
  values_equal_for_cas(
    if stored.is_null() {
      default_value
    } else {
      stored
    },
    expected,
    is_json=true,
  )
}

///|
/// Gives the dictionary entry `key` the value `next`, if it has `expected`, and
/// says whether it did. An entry that is not there or is null counts as
/// `default_value`. Where `events` is given, it gets the event of the change.
async fn ERStorage::compare_and_set_global_row(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  key : String,
  expected : @driver.SqlValue,
  next : @driver.SqlValue,
  eff_default : @driver.SqlValue,
  events : Array[RecordMutationEvent]?,
  for_update~ : Bool,
) -> Bool raise StorageError {
  let d = tx.dialect()
  let changed = fn(old_value : @driver.SqlValue?) {
    if events is Some(events) &&
      global_change_event(key, old_value, next) is Some(event) {
      events.push(event)
    }
  }
  if key.length() == 0 {
    raise StorageError::InvalidRecord(
      "atomic_compare_and_set global key must not be empty",
    )
  }
  let row = self.select_global_row(
    async fn(sql, params) raise @driver.DriverError { tx.query(sql, params) },
    d,
    key,
    for_update~,
  )
  let qdict = d.quote_identifier(real_dictionary_table_name)
  let qk = d.quote_identifier("key")
  let qvt = d.quote_identifier("value_type")
  let qvi = d.quote_identifier("value_int")
  let qvf = d.quote_identifier("value_float")
  let qvs = d.quote_identifier("value_text")
  let qvb = d.quote_identifier("value_bytes")
  guard row is Some(row) else {
    if !values_equal_for_cas(eff_default, expected) {
      return false
    }
    let ins_sql = "INSERT INTO " +
      qdict +
      " (" +
      qk +
      ", " +
      qvt +
      ", " +
      qvi +
      ", " +
      qvf +
      ", " +
      qvs +
      ", " +
      qvb +
      ") VALUES (" +
      d.placeholder(1) +
      ", " +
      d.placeholder(2) +
      ", " +
      d.placeholder(3) +
      ", " +
      d.placeholder(4) +
      ", " +
      d.placeholder(5) +
      ", " +
      d.placeholder(6) +
      ") ON CONFLICT (" +
      qk +
      ") DO NOTHING RETURNING " +
      qk
    let inserted = tx.query(ins_sql, encode_global_params(key, next)) catch {
      err => raise StorageError::Driver(err)
    }
    guard !inserted.is_empty() else { return false }
    changed(None)
    return true
  }
  let cur = decode_global_row(row)
  let eff_cur = if cur.is_null() { eff_default } else { cur }
  if !values_equal_for_cas(eff_cur, expected) {
    return false
  }
  let encoded = encode_global_params(key, next)
  let upd_params : Array[@driver.SqlValue] = [
    encoded[1],
    encoded[2],
    encoded[3],
    encoded[4],
    encoded[5],
    encoded[0],
  ]
  let upd_sql = "UPDATE " +
    qdict +
    " SET " +
    qvt +
    " = " +
    d.placeholder(1) +
    ", " +
    qvi +
    " = " +
    d.placeholder(2) +
    ", " +
    qvf +
    " = " +
    d.placeholder(3) +
    ", " +
    qvs +
    " = " +
    d.placeholder(4) +
    ", " +
    qvb +
    " = " +
    d.placeholder(5) +
    " WHERE " +
    qk +
    " = " +
    d.placeholder(6) +
    " RETURNING " +
    qk
  let updated = tx.query(upd_sql, upd_params) catch {
    err => raise StorageError::Driver(err)
  }
  guard !updated.is_empty() else { return false }
  changed(Some(cur))
  true
}

///|
/// Atomically compares and sets a record field or `_RealDictionary_` global key
/// in its own standalone transaction on `driver`, honoring `DriverCapability::supports_for_update`.
/// The events of the change are not told.
pub async fn ERStorage::atomic_compare_and_set(
  self : ERStorage,
  _cap : @kernel.Cap,
  driver : &@driver.DatabaseDriver,
  target : AtomicTarget,
  expected : @driver.SqlValue,
  next : @driver.SqlValue,
  default_value~ : @driver.SqlValue? = None,
) -> Bool raise StorageError {
  let supports_for_update = Some(driver.capabilities().supports_for_update)
  @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(tx) {
    self.atomic_compare_and_set_in_tx(
      @kernel.Cap::mint(),
      tx,
      target,
      expected,
      next,
      [],
      default_value~,
      supports_for_update~,
    )
  }) catch {
    err => raise lift_driver_or_storage_error(err)
  }
}

///|
/// Adds `delta` to an entry of `_RealDictionary_` that no computation reads, such as the state a
/// computation keeps: the change has no event.
pub async fn ERStorage::atomic_increment_global_in_tx(
  self : ERStorage,
  _cap : @kernel.Cap,
  tx : &@driver.TransactionConn,
  key : String,
  delta : @driver.SqlValue,
) -> @driver.SqlValue raise StorageError {
  self.increment_global_row(tx, key, delta, None)
}

///|
/// Convenience wrapper for `atomic_increment` targeting a `_RealDictionary_` global key.
pub async fn ERStorage::atomic_increment_global(
  self : ERStorage,
  _cap : @kernel.Cap,
  driver : &@driver.DatabaseDriver,
  key : String,
  delta : @driver.SqlValue,
) -> @driver.SqlValue raise StorageError {
  self.atomic_increment(
    @kernel.Cap::mint(),
    driver,
    AtomicTarget::GlobalKey(key),
    delta,
  )
}

///|
/// Compares and sets an entry of `_RealDictionary_` that no computation reads, such as the state a
/// computation keeps: the change has no event.
pub async fn ERStorage::atomic_compare_and_set_global_in_tx(
  self : ERStorage,
  _cap : @kernel.Cap,
  tx : &@driver.TransactionConn,
  key : String,
  expected : @driver.SqlValue,
  next : @driver.SqlValue,
  default_value~ : @driver.SqlValue? = None,
  supports_for_update~ : Bool? = None,
) -> Bool raise StorageError {
  self.compare_and_set_global_row(
    tx,
    key,
    expected,
    next,
    default_value.unwrap_or(Null),
    None,
    for_update=supports_for_update.unwrap_or(tx.dialect() == Postgres),
  )
}

///|
/// Convenience wrapper for `atomic_compare_and_set` targeting a `_RealDictionary_` global key.
pub async fn ERStorage::atomic_compare_and_set_global(
  self : ERStorage,
  _cap : @kernel.Cap,
  driver : &@driver.DatabaseDriver,
  key : String,
  expected : @driver.SqlValue,
  next : @driver.SqlValue,
  default_value~ : @driver.SqlValue? = None,
) -> Bool raise StorageError {
  self.atomic_compare_and_set(
    @kernel.Cap::mint(),
    driver,
    AtomicTarget::GlobalKey(key),
    expected,
    next,
    default_value~,
  )
}
