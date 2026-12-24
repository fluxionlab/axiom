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
/// The table an atomic write to a row of `entity` goes to, and whether the row
/// is one of that name. As for an update, the name may be that of an entity, of
/// a view, or of an input of a merged entity; a row of the table that is not in
/// the view, or is of another input, is not a row of that name. Where that has
/// to be asked, the row is locked, so the answer holds until the write.
async fn ERStorage::resolve_atomic_row(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  entity : String,
  record_id : String,
) -> (EntityMapping, Bool) raise StorageError {
  let (mapping, view) = self.resolve_entity_target(entity)
  guard view is Some(_) else { return (mapping, true) }
  let row = self.find_one_in_tx(
    tx,
    entity,
    Eq("id", Text(record_id)),
    query=Fields(["id"]),
    for_update=tx.dialect() == Postgres,
  )
  (mapping, row is Some(_))
}

///|
/// Atomically increments a numeric record field or `_RealDictionary_` global key
/// inside an active transaction, returning the new persisted value.
pub async fn ERStorage::atomic_increment_in_tx(
  self : ERStorage,
  _cap : @kernel.Cap,
  tx : &@driver.TransactionConn,
  target : AtomicTarget,
  delta : @driver.SqlValue,
) -> @driver.SqlValue raise StorageError {
  let d = tx.dialect()
  match target {
    AtomicTarget::RecordField(entity~, record_id~, property~) => {
      let (mapping, found) = self.resolve_atomic_row(tx, entity, record_id)
      let col = validate_mutable_record_atomic_column(mapping, property)
      guard found else {
        raise StorageError::RecordNotFound(entity~, id=record_id)
      }
      let (delta_param, delta_expr) = match (col.logical_kind, delta) {
        (ColumnLogicalKind::Int, @driver.SqlValue::Int(n)) => {
          let ph = d.placeholder(1)
          let expr = match d {
            @driver.Dialect::Postgres => ph + "::BIGINT"
            @driver.Dialect::Sqlite => ph
          }
          (@driver.SqlValue::Int(n), expr)
        }
        (ColumnLogicalKind::Float, @driver.SqlValue::Float(f)) => {
          if f.is_nan() || f.is_inf() {
            raise StorageError::InvalidRecord(
              "atomic_increment float delta must be finite",
            )
          }
          let ph = d.placeholder(1)
          let expr = match d {
            @driver.Dialect::Postgres => ph + "::DOUBLE PRECISION"
            @driver.Dialect::Sqlite => ph
          }
          (@driver.SqlValue::Float(f), expr)
        }
        (ColumnLogicalKind::Float, @driver.SqlValue::Int(n)) => {
          let ph = d.placeholder(1)
          let expr = match d {
            @driver.Dialect::Postgres => ph + "::DOUBLE PRECISION"
            @driver.Dialect::Sqlite => ph
          }
          (@driver.SqlValue::Float(n.to_double()), expr)
        }
        (ColumnLogicalKind::Decimal(precision~, scale~), _) => {
          let encoded = encode_decimal_for_column(d, delta, precision, scale)
          let ph = d.placeholder(1)
          let expr = match d {
            @driver.Dialect::Postgres => ph + "::NUMERIC"
            @driver.Dialect::Sqlite => ph
          }
          (encoded, expr)
        }
        (ColumnLogicalKind::Int, _) | (ColumnLogicalKind::Float, _) =>
          raise StorageError::InvalidRecord(
            "atomic_increment delta type mismatch for " +
            entity +
            "." +
            property,
          )
        _ =>
          raise StorageError::InvalidRecord(
            "atomic_increment requires numeric property, got " +
            entity +
            "." +
            property,
          )
      }
      let qtable = d.quote_identifier(mapping.table_name)
      let qcol = d.quote_identifier(col.column_name)
      let qid = d.quote_identifier("id")
      let sql = "UPDATE " +
        qtable +
        " SET " +
        qcol +
        " = COALESCE(" +
        qcol +
        ", 0) + " +
        delta_expr +
        " WHERE " +
        qid +
        " = " +
        d.placeholder(2) +
        " RETURNING " +
        qcol +
        " AS " +
        d.quote_identifier("value")
      let rows = tx.query(sql, [delta_param, @driver.SqlValue::Text(record_id)]) catch {
        err =>
          raise classify_managed_write_error(
            d,
            entity,
            mapping.managed_constraints,
            err,
            Map([]),
          )
      }
      if rows.length() == 0 {
        raise StorageError::RecordNotFound(entity~, id=record_id)
      }
      let raw = rows[0].get_at(0).unwrap_or(@driver.SqlValue::Null)
      self.decode_value_for_column(col, raw)
    }
    AtomicTarget::GlobalKey(key) => {
      if key.length() == 0 {
        raise StorageError::InvalidRecord(
          "atomic_increment global key must not be empty",
        )
      }
      let older = self.admit_key(
        async fn(sql, params) raise @driver.DriverError {
          tx.query(sql, params)
        },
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
      match delta {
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
          let _ = tx.execute(seed_sql, key_params) catch {
            err => raise StorageError::Driver(err)
          }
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
          match rows[0].get_at(0) {
            Some(@driver.SqlValue::Int(v)) => @driver.SqlValue::Int(v)
            _ =>
              raise StorageError::InvalidRecord(
                "atomic_increment returned non-integer value for global key '" +
                key +
                "'",
              )
          }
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
          let _ = tx.execute(seed_sql, key_params) catch {
            err => raise StorageError::Driver(err)
          }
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
          let rows = tx.query(
            upd_sql,
            [@driver.SqlValue::Float(f), ..key_params],
          ) catch {
            err => raise StorageError::Driver(err)
          }
          if rows.length() == 0 {
            // Refuses when it was the older format that kept the row out.
            let _ = self.get_global_value_in_tx(tx, key)
            raise StorageError::InvalidRecord(
              "atomic_increment failed to update global key '" + key + "'",
            )
          }
          match rows[0].get_at(0) {
            Some(@driver.SqlValue::Float(v)) => @driver.SqlValue::Float(v)
            Some(@driver.SqlValue::Int(v)) =>
              @driver.SqlValue::Float(v.to_double())
            _ =>
              raise StorageError::InvalidRecord(
                "atomic_increment returned non-float value for global key '" +
                key +
                "'",
              )
          }
        }
        _ =>
          raise StorageError::InvalidRecord(
            "atomic_increment requires Int or Float delta for global key '" +
            key +
            "'",
          )
      }
    }
  }
}

///|
/// Atomically increments a numeric record field or `_RealDictionary_` global key
/// in its own standalone transaction on `driver`, returning the new persisted value.
pub async fn ERStorage::atomic_increment(
  self : ERStorage,
  _cap : @kernel.Cap,
  driver : &@driver.DatabaseDriver,
  target : AtomicTarget,
  delta : @driver.SqlValue,
) -> @driver.SqlValue raise StorageError {
  @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(tx) {
    self.atomic_increment_in_tx(@kernel.Cap::mint(), tx, target, delta)
  }) catch {
    err => raise lift_driver_or_storage_error(err)
  }
}

///|
/// Atomically compares and sets a record field or `_RealDictionary_` global key
/// inside an active transaction.
/// - Scalar record fields execute a single conditional `UPDATE ... RETURNING`.
/// - JSON record fields and `_RealDictionary_` global keys lock the row with
///   `SELECT ... FOR UPDATE` when `supports_for_update` is true, compare with
///   canonical JSON / typed equality, and execute conditional `UPDATE` or
///   atomic first-write `INSERT ... ON CONFLICT ("key") DO NOTHING RETURNING`.
pub async fn ERStorage::atomic_compare_and_set_in_tx(
  self : ERStorage,
  _cap : @kernel.Cap,
  tx : &@driver.TransactionConn,
  target : AtomicTarget,
  expected : @driver.SqlValue,
  next : @driver.SqlValue,
  default_value~ : @driver.SqlValue? = None,
  supports_for_update~ : Bool? = None,
) -> Bool raise StorageError {
  let d = tx.dialect()
  let use_for_update = match supports_for_update {
    Some(b) => b
    None => d == @driver.Dialect::Postgres
  }
  match target {
    AtomicTarget::RecordField(entity~, record_id~, property~) => {
      let (mapping, found) = self.resolve_atomic_row(tx, entity, record_id)
      let col = validate_mutable_record_atomic_column(mapping, property)
      guard found else { return false }
      let norm_expected = self.encode_value_for_column(col, expected)
      let norm_next = self.encode_value_for_column(col, next)
      let eff_default = match default_value {
        Some(dv) => self.encode_value_for_column(col, dv)
        None => @driver.SqlValue::Null
      }
      let qtable = d.quote_identifier(mapping.table_name)
      let qcol = d.quote_identifier(col.column_name)
      let qid = d.quote_identifier("id")
      if col.logical_kind == ColumnLogicalKind::Json {
        let sel_sql = "SELECT " +
          qcol +
          " AS " +
          d.quote_identifier("value") +
          " FROM " +
          qtable +
          " WHERE " +
          qid +
          " = " +
          d.placeholder(1) +
          (if use_for_update { " FOR UPDATE" } else { "" })
        let rows = tx.query(sel_sql, [@driver.SqlValue::Text(record_id)]) catch {
          err => raise StorageError::Driver(err)
        }
        if rows.length() == 0 {
          return false
        }
        let raw_cur = self.decode_value_for_column(
          col,
          rows[0].get_at(0).unwrap_or(@driver.SqlValue::Null),
        )
        let eff_cur = if raw_cur.is_null() { eff_default } else { raw_cur }
        if !values_equal_for_cas(eff_cur, norm_expected, is_json=true) {
          return false
        }
        let upd_sql = "UPDATE " +
          qtable +
          " SET " +
          qcol +
          " = " +
          d.placeholder(1) +
          " WHERE " +
          qid +
          " = " +
          d.placeholder(2)
        let next_fields : Map[String, @driver.SqlValue] = Map([])
        next_fields.set(property, norm_next)
        let _ = tx.execute(upd_sql, [
          norm_next,
          @driver.SqlValue::Text(record_id),
        ]) catch {
          err =>
            raise classify_managed_write_error(
              d,
              entity,
              mapping.managed_constraints,
              err,
              next_fields,
            )
        }
        true
      } else {
        let params : Array[@driver.SqlValue] = [
          norm_next,
          @driver.SqlValue::Text(record_id),
        ]
        let cond_sql = if norm_expected.is_null() {
          if !eff_default.is_null() {
            return false
          }
          qcol + " IS NULL"
        } else if !eff_default.is_null() && eff_default == norm_expected {
          params.push(norm_expected)
          "(" + qcol + " = " + d.placeholder(3) + " OR " + qcol + " IS NULL)"
        } else {
          params.push(norm_expected)
          qcol + " = " + d.placeholder(3)
        }
        let sql = "UPDATE " +
          qtable +
          " SET " +
          qcol +
          " = " +
          d.placeholder(1) +
          " WHERE " +
          qid +
          " = " +
          d.placeholder(2) +
          " AND " +
          cond_sql +
          " RETURNING " +
          qcol +
          " AS " +
          d.quote_identifier("value")
        let next_fields : Map[String, @driver.SqlValue] = Map([])
        next_fields.set(property, norm_next)
        let rows = tx.query(sql, params) catch {
          err =>
            raise classify_managed_write_error(
              d,
              entity,
              mapping.managed_constraints,
              err,
              next_fields,
            )
        }
        rows.length() > 0
      }
    }
    AtomicTarget::GlobalKey(key) => {
      if key.length() == 0 {
        raise StorageError::InvalidRecord(
          "atomic_compare_and_set global key must not be empty",
        )
      }
      let eff_default = default_value.unwrap_or(@driver.SqlValue::Null)
      let row = self.select_global_row(
        async fn(sql, params) raise @driver.DriverError {
          tx.query(sql, params)
        },
        d,
        key,
        for_update=use_for_update,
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
        return inserted.length() > 0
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
      updated.length() > 0
    }
  }
}

///|
/// Atomically compares and sets a record field or `_RealDictionary_` global key
/// in its own standalone transaction on `driver`, honoring `DriverCapability::supports_for_update`.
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
      default_value~,
      supports_for_update~,
    )
  }) catch {
    err => raise lift_driver_or_storage_error(err)
  }
}

///|
/// Convenience wrapper for `atomic_increment_in_tx` targeting a `_RealDictionary_` global key.
pub async fn ERStorage::atomic_increment_global_in_tx(
  self : ERStorage,
  _cap : @kernel.Cap,
  tx : &@driver.TransactionConn,
  key : String,
  delta : @driver.SqlValue,
) -> @driver.SqlValue raise StorageError {
  self.atomic_increment_in_tx(
    @kernel.Cap::mint(),
    tx,
    AtomicTarget::GlobalKey(key),
    delta,
  )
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
/// Convenience wrapper for `atomic_compare_and_set_in_tx` targeting a `_RealDictionary_` global key.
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
  self.atomic_compare_and_set_in_tx(
    @kernel.Cap::mint(),
    tx,
    AtomicTarget::GlobalKey(key),
    expected,
    next,
    default_value~,
    supports_for_update~,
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
