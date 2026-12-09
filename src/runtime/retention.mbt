///|
/// Per-entity summary produced by `Controller::maintain_entity_retention`.
#derive(Eq, Debug)
pub(all) struct RetentionEntityReport {
  entity_name : String
  removed : Int32
}

///|
/// Aggregate retention maintenance summary returned by `Controller::maintain_entity_retention`.
#derive(Eq, Debug)
pub(all) struct RetentionReport {
  entities : Array[RetentionEntityReport]
  removed : Int32
}

///|
/// Outcome of optional post-dispatch retention maintenance (`ControllerConfig::run_retention_after_dispatch`).
/// Attached to `DispatchResult.entity_retention`; failures never roll back the committed main transaction.
#derive(Eq, Debug)
pub(all) enum EntityRetentionHookOutcome {
  Complete(RetentionReport)
  Failed(error~ : RuntimeError, message~ : String)
}

///|
fn retention_bytes_hex(bs : Bytes) -> String {
  let digits = "0123456789abcdef".to_array()
  let buf = StringBuilder()
  for i = 0; i < bs.length(); i = i + 1 {
    let b = bs[i].to_int()
    buf.write_char(digits[(b >> 4) & 0x0f])
    buf.write_char(digits[b & 0x0f])
  }
  buf.to_string()
}

///|
fn stable_partition_key_part(val : @driver.SqlValue?) -> String {
  match val {
    None | Some(@driver.SqlValue::Null) => "null"
    Some(@driver.SqlValue::Int(i)) => "int:" + i.to_string()
    Some(@driver.SqlValue::Float(f)) => "float:" + f.to_string()
    Some(@driver.SqlValue::Decimal(d)) => "dec:" + d.normalize().to_string()
    Some(@driver.SqlValue::Bool(b)) =>
      if b {
        "bool:true"
      } else {
        "bool:false"
      }
    Some(@driver.SqlValue::Text(s)) =>
      "text:" + s.length().to_string() + ":" + s
    Some(@driver.SqlValue::Bytes(bs)) =>
      "bytes:" + bs.length().to_string() + ":" + retention_bytes_hex(bs)
  }
}

///|
fn stable_partition_key(
  row : @storage.Record,
  partition_by : Array[String],
) -> String {
  if partition_by.length() == 0 {
    return ""
  }
  let parts : Array[String] = []
  for prop in partition_by {
    parts.push(stable_partition_key_part(row.get(prop)))
  }
  parts.join("\u{0001}")
}

///|
fn lexical_compare_string(a : String, b : String) -> Int32 {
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
/// DESC comparator for `SqlValue`: higher / later values rank first (return -1).
/// `None` / `SqlValue::Null` sorts last (oldest for retention purposes).
fn compare_sql_value_desc(
  a : @driver.SqlValue?,
  b : @driver.SqlValue?,
) -> Int32 {
  let a_null = match a {
    None | Some(@driver.SqlValue::Null) => true
    Some(_) => false
  }
  let b_null = match b {
    None | Some(@driver.SqlValue::Null) => true
    Some(_) => false
  }
  if a_null && b_null {
    return 0
  }
  if a_null {
    return 1
  }
  if b_null {
    return -1
  }
  match (a.unwrap(), b.unwrap()) {
    (@driver.SqlValue::Int(x), @driver.SqlValue::Int(y)) =>
      if x > y {
        -1
      } else if x < y {
        1
      } else {
        0
      }
    (@driver.SqlValue::Float(x), @driver.SqlValue::Float(y)) =>
      if x > y {
        -1
      } else if x < y {
        1
      } else {
        0
      }
    (@driver.SqlValue::Decimal(x), @driver.SqlValue::Decimal(y)) =>
      -x.compare(y)
    (@driver.SqlValue::Int(x), @driver.SqlValue::Float(y)) => {
      let xd = x.to_double()
      if xd > y {
        -1
      } else if xd < y {
        1
      } else {
        0
      }
    }
    (@driver.SqlValue::Float(x), @driver.SqlValue::Int(y)) => {
      let yd = y.to_double()
      if x > yd {
        -1
      } else if x < yd {
        1
      } else {
        0
      }
    }
    (@driver.SqlValue::Text(x), @driver.SqlValue::Text(y)) => {
      let cmp = lexical_compare_string(x, y)
      if cmp > 0 {
        -1
      } else if cmp < 0 {
        1
      } else {
        0
      }
    }
    (@driver.SqlValue::Bool(x), @driver.SqlValue::Bool(y)) =>
      if x == y {
        0
      } else if x {
        -1
      } else {
        1
      }
    (@driver.SqlValue::Bytes(x), @driver.SqlValue::Bytes(y)) => {
      let min_len = if x.length() < y.length() {
        x.length()
      } else {
        y.length()
      }
      for i = 0; i < min_len; i = i + 1 {
        let bx = x[i].to_int()
        let by = y[i].to_int()
        if bx > by {
          return -1
        }
        if bx < by {
          return 1
        }
      }
      if x.length() > y.length() {
        -1
      } else if x.length() < y.length() {
        1
      } else {
        0
      }
    }
    (x, y) => {
      let sx = stable_partition_key_part(Some(x))
      let sy = stable_partition_key_part(Some(y))
      let cmp = lexical_compare_string(sx, sy)
      if cmp > 0 {
        -1
      } else if cmp < 0 {
        1
      } else {
        0
      }
    }
  }
}

///|
/// Total DESC order over `order_by` keys with deterministic `id` DESC tie-breaker.
fn compare_retention_order(
  a : @storage.Record,
  b : @storage.Record,
  order_by : Array[String],
) -> Int32 {
  for key in order_by {
    let cmp = compare_sql_value_desc(a.get(key), b.get(key))
    if cmp != 0 {
      return cmp
    }
  }
  let aid = a.id().unwrap_or("")
  let bid = b.id().unwrap_or("")
  let id_cmp = lexical_compare_string(aid, bid)
  if id_cmp > 0 {
    -1
  } else if id_cmp < 0 {
    1
  } else {
    0
  }
}

///|
fn is_retryable_retention_error(err : RuntimeError) -> Bool {
  match err {
    RuntimeError::Driver(@driver.DriverError::RetryableConflict(..)) => true
    RuntimeError::Storage(
      @storage.StorageError::Driver(@driver.DriverError::RetryableConflict(..)),
    ) => true
    _ => false
  }
}

///|
async fn[T] Controller::run_retention_batch_tx(
  self : Controller,
  op_name : String,
  f : async (&@driver.TransactionConn) -> T,
) -> T raise RuntimeError {
  let max_attempts = 5
  let mut attempt = 0
  for ;; {
    attempt = attempt + 1
    try {
      return @driver.with_transaction(self.driver, f)
    } catch {
      err => {
        let lifted = lift_runtime_error(op_name, err)
        if attempt < max_attempts && is_retryable_retention_error(lifted) {
          continue
        }
        raise lifted
      }
    }
  }
}

///|
async fn Controller::delete_expired_by_ttl(
  self : Controller,
  sched : Scheduler,
  entity_name : String,
  ttl : @core.RetentionTtl,
  now_ms : Int64,
  batch_size : Int32,
) -> Int32 raise RuntimeError {
  let cutoff = now_ms - ttl.max_age_ms
  let match_exp = @storage.MatchExp::Lte(
    ttl.timestamp_property,
    @driver.SqlValue::Int(cutoff),
  )
  let op_name = "maintain_entity_retention:" + entity_name
  let mut total_removed = 0
  for ;; {
    let (found_count, deleted_count, events) : (
      Int32,
      Int32,
      Array[@storage.RecordMutationEvent],
    ) = self.run_retention_batch_tx(op_name, async fn(tx) {
      let expired = self.storage.find_in_tx(
        tx,
        entity_name,
        match_exp~,
        query=@storage.AttributeQuery::Fields(["id"]),
        limit=Some(batch_size),
      ) catch {
        err => raise RuntimeError::Storage(err)
      }
      if expired.length() == 0 {
        return (0, 0, [])
      }
      let id_vals : Array[@driver.SqlValue] = []
      for row in expired {
        match row.id() {
          Some(rid) => id_vals.push(@driver.SqlValue::Text(rid))
          None => ()
        }
      }
      if id_vals.length() == 0 {
        return (0, 0, [])
      }
      let events : Array[@storage.RecordMutationEvent] = []
      let deleted = self.storage.delete_in_tx(
        tx,
        entity_name,
        @storage.MatchExp::In("id", id_vals),
        events,
      ) catch {
        err => raise RuntimeError::Storage(err)
      }
      sched.propagate_with_async_hooks(
        self.storage,
        tx,
        now_ms,
        events,
        self.hooks,
        self.async_hooks,
      )
      for hook in self.hooks {
        hook.before_commit(tx, events)
      }
      (expired.length(), deleted.length(), events)
    })
    if events.length() > 0 {
      for hook in self.hooks {
        hook.after_commit(op_name, events)
      }
    }
    total_removed = total_removed + deleted_count
    if found_count < batch_size || deleted_count == 0 {
      break
    }
  }
  total_removed
}

///|
async fn Controller::delete_beyond_cap(
  self : Controller,
  sched : Scheduler,
  entity_name : String,
  partition_by : Array[String],
  retain_latest : Int32,
  order_by : Array[String],
  now_ms : Int64,
  batch_size : Int32,
) -> Int32 raise RuntimeError {
  let select_fields : Array[String] = ["id"]
  for prop in partition_by {
    if !select_fields.contains(prop) {
      select_fields.push(prop)
    }
  }
  for prop in order_by {
    if !select_fields.contains(prop) {
      select_fields.push(prop)
    }
  }
  let op_name = "maintain_entity_retention:" + entity_name
  let mut total_removed = 0
  for ;; {
    let (excess_count, deleted_count, events) : (
      Int32,
      Int32,
      Array[@storage.RecordMutationEvent],
    ) = self.run_retention_batch_tx(op_name, async fn(tx) {
      let rows = self.storage.find_in_tx(
        tx,
        entity_name,
        query=@storage.AttributeQuery::Fields(select_fields),
      ) catch {
        err => raise RuntimeError::Storage(err)
      }
      if rows.length() == 0 {
        return (0, 0, [])
      }
      let groups : Map[String, Array[@storage.Record]] = Map([])
      let group_order : Array[String] = []
      for row in rows {
        let pkey = stable_partition_key(row, partition_by)
        match groups.get(pkey) {
          Some(arr) => arr.push(row)
          None => {
            groups.set(pkey, [row])
            group_order.push(pkey)
          }
        }
      }
      let excess_ids : Array[String] = []
      for pkey in group_order {
        match groups.get(pkey) {
          Some(group) if group.length() > retain_latest => {
            group.sort_by(fn(a, b) { compare_retention_order(a, b, order_by) })
            // Index 0 is newest (DESC). Keep [0, retain_latest); collect oldest first.
            let mut idx = group.length() - 1
            while idx >= retain_latest {
              match group[idx].id() {
                Some(rid) => excess_ids.push(rid)
                None => ()
              }
              idx = idx - 1
            }
          }
          _ => ()
        }
      }
      if excess_ids.length() == 0 {
        return (0, 0, [])
      }
      let take_count = if excess_ids.length() < batch_size {
        excess_ids.length()
      } else {
        batch_size
      }
      let batch_id_vals : Array[@driver.SqlValue] = []
      for i = 0; i < take_count; i = i + 1 {
        batch_id_vals.push(@driver.SqlValue::Text(excess_ids[i]))
      }
      let events : Array[@storage.RecordMutationEvent] = []
      let deleted = self.storage.delete_in_tx(
        tx,
        entity_name,
        @storage.MatchExp::In("id", batch_id_vals),
        events,
      ) catch {
        err => raise RuntimeError::Storage(err)
      }
      sched.propagate_with_async_hooks(
        self.storage,
        tx,
        now_ms,
        events,
        self.hooks,
        self.async_hooks,
      )
      for hook in self.hooks {
        hook.before_commit(tx, events)
      }
      (excess_ids.length(), deleted.length(), events)
    })
    if events.length() > 0 {
      for hook in self.hooks {
        hook.after_commit(op_name, events)
      }
    }
    total_removed = total_removed + deleted_count
    if excess_count <= batch_size || deleted_count == 0 {
      break
    }
  }
  total_removed
}

///|
/// Enforces declared `Entity.retention` policies (`Forever`, `Ttl`, `Cap` with optional `ttl`)
/// in independent batched retryable transactions per entity, propagating deletions through
/// `Scheduler::propagate` so downstream synchronous derived computations converge accurately.
pub async fn Controller::maintain_entity_retention(
  self : Controller,
  now_ms~ : Int64? = None,
  entity_names~ : Array[String]? = None,
  batch_size~ : Int32? = None,
) -> RetentionReport raise RuntimeError {
  let effective_now = match now_ms {
    Some(t) => t
    None => self.clock.now_ms()
  }
  let effective_batch_size = match batch_size {
    Some(b) => b
    None => self.config.retention_batch_size
  }
  if effective_batch_size <= 0 {
    raise RuntimeError::Storage(
      @storage.StorageError::InvalidQuery(
        "maintain_entity_retention batch_size must be positive",
      ),
    )
  }

  let filter_set : Map[String, Bool]? = match entity_names {
    None => None
    Some(names) => {
      let set : Map[String, Bool] = Map([])
      for name in names {
        if name.length() == 0 || self.schema.find_entity(name) is None {
          raise RuntimeError::Storage(
            @storage.StorageError::UnknownEntity(name),
          )
        }
        set.set(name, true)
      }
      Some(set)
    }
  }

  let sched = self.ensure_scheduler()
  let entity_reports : Array[RetentionEntityReport] = []
  let mut total_removed = 0

  for entity in self.schema.entities {
    match filter_set {
      Some(set) if !set.contains(entity.name) => continue
      _ => ()
    }
    if self.schema.is_derived_entity(entity.name) {
      continue
    }
    match entity.retention {
      None | Some(@core.EntityRetention::Forever) => continue
      Some(@core.EntityRetention::Ttl(ttl~, ..)) => {
        let removed = self.delete_expired_by_ttl(
          sched,
          entity.name,
          ttl,
          effective_now,
          effective_batch_size,
        )
        entity_reports.push({ entity_name: entity.name, removed, })
        total_removed = total_removed + removed
      }
      Some(
        @core.EntityRetention::Cap(
          partition_by~,
          retain_latest~,
          order_by~,
          ttl~,
        ),
      ) => {
        let mut removed = 0
        match ttl {
          Some(t) =>
            removed = removed +
              self.delete_expired_by_ttl(
                sched,
                entity.name,
                t,
                effective_now,
                effective_batch_size,
              )
          None => ()
        }
        removed = removed +
          self.delete_beyond_cap(
            sched,
            entity.name,
            partition_by,
            retain_latest,
            order_by,
            effective_now,
            effective_batch_size,
          )
        entity_reports.push({ entity_name: entity.name, removed, })
        total_removed = total_removed + removed
      }
    }
  }

  { entities: entity_reports, removed: total_removed, }
}
