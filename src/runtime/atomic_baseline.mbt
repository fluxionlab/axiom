///|
fn tx_baseline_key(base_entity : String, record_id : String) -> String {
  base_entity + "\u0000" + record_id
}

///|
fn[T] truncate_array(arr : Array[T], target_len : Int32) -> Unit {
  while arr.length() > target_len {
    let _ = arr.pop()
  }
}

///|
fn clone_tx_baseline_snapshots(
  baselines : Map[String, (@storage.Record, Array[String])],
) -> Map[String, (@storage.Record, Array[String])] {
  let out : Map[String, (@storage.Record, Array[String])] = Map([])
  baselines.each(fn(k, entry) {
    let (rec, fields) = entry
    out.set(k, (rec.clone(), fields.copy()))
  })
  out
}

///|
fn restore_tx_baseline_snapshots(
  target : Map[String, (@storage.Record, Array[String])],
  saved : Map[String, (@storage.Record, Array[String])],
) -> Unit {
  target.clear()
  saved.each(fn(k, entry) {
    let (rec, fields) = entry
    target.set(k, (rec.clone(), fields.copy()))
  })
}

///|
/// Reads the full pre-mutation baseline row for `AtomicTarget::RecordField` on the first
/// `atomic_*` write to that `(base_entity, record_id)` within a transaction.
/// Acquires `FOR UPDATE` on PostgreSQL so the captured baseline cannot drift from the row
/// modified by the immediately following atomic statement under `READ COMMITTED`.
async fn pre_read_tx_baseline_if_needed(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  baselines : Map[String, (@storage.Record, Array[String])],
  target : @storage.AtomicTarget,
  supports_for_update : Bool,
) -> @storage.Record? raise RuntimeError {
  match target {
    @storage.AtomicTarget::RecordField(entity~, record_id~, ..) => {
      let base_entity = storage.table_map.resolve_base_entity_name(entity)
      if !storage.table_map.entities.contains(base_entity) {
        return None
      }
      let key = tx_baseline_key(base_entity, record_id)
      if baselines.contains(key) {
        return None
      }
      let lock_mode : @storage.RowLockMode? = if supports_for_update {
        Some(@storage.RowLockMode::ForUpdate)
      } else {
        None
      }
      storage.find_one_in_tx(
        tx,
        base_entity,
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(record_id)),
        lock_mode~,
      ) catch {
        err => raise RuntimeError::Storage(err)
      }
    }
    @storage.AtomicTarget::GlobalKey(_) => None
  }
}

///|
/// Commits a captured pre-tx baseline snapshot (only on the first successful atomic write
/// for that row) and records the atomically mutated property name (deduplicated).
fn record_tx_baseline_after_atomic(
  storage : @storage.ERStorage,
  baselines : Map[String, (@storage.Record, Array[String])],
  target : @storage.AtomicTarget,
  pre_read_opt : @storage.Record?,
) -> Unit {
  match target {
    @storage.AtomicTarget::RecordField(entity~, record_id~, property~) => {
      let base_entity = storage.table_map.resolve_base_entity_name(entity)
      let key = tx_baseline_key(base_entity, record_id)
      match baselines.get(key) {
        Some((_, fields)) =>
          if !fields.contains(property) {
            fields.push(property)
          }
        None =>
          match pre_read_opt {
            Some(rec) => baselines.set(key, (rec, [property]))
            None => ()
          }
      }
    }
    @storage.AtomicTarget::GlobalKey(_) => ()
  }
}

///|
fn has_tx_baseline_for_entity(
  storage : @storage.ERStorage,
  baselines : Map[String, (@storage.Record, Array[String])],
  entity_name : String,
) -> Bool {
  if baselines.length() == 0 {
    return false
  }
  let base_entity = storage.table_map.resolve_base_entity_name(entity_name)
  let prefix = base_entity + "\u0000"
  let mut found = false
  baselines.each(fn(k, _v) { if k.has_prefix(prefix) { found = true } })
  found
}

///|
/// Rewrites `Update` events starting at `start_index` whose `(base_entity, record_id)` has
/// a recorded pre-atomic baseline snapshot:
/// - Replaces `old_record` with the pre-atomic baseline snapshot.
/// - Merges all atomically mutated fields and all fields differing between baseline and
///   `ev.record` into `changed_keys` (deduplicated).
/// - Consumes matched baseline entries after the batch so any subsequent `update_fact` on
///   the same row in the same transaction uses the post-first-update state as `old_record`.
fn merge_tx_baseline_snapshots_into_events(
  storage : @storage.ERStorage,
  baselines : Map[String, (@storage.Record, Array[String])],
  events : Array[@storage.RecordMutationEvent],
  start_index : Int32,
) -> Unit {
  if baselines.length() == 0 || start_index >= events.length() {
    return
  }
  let consumed_keys : Array[String] = []
  for i = start_index; i < events.length(); i = i + 1 {
    let ev = events[i]
    if ev.kind != @core.MutationEventKind::Update {
      continue
    }
    let ev_base = storage.table_map.resolve_base_entity_name(ev.record_name)
    let key = tx_baseline_key(ev_base, ev.record_id)
    match baselines.get(key) {
      Some((baseline_rec, atomic_fields)) => {
        let merged_changed : Array[String] = []
        let seen : Map[String, Bool] = Map([])
        let push_unique = fn(field_name : String) -> Unit {
          if !seen.contains(field_name) {
            seen.set(field_name, true)
            merged_changed.push(field_name)
          }
        }
        for k in ev.changed_keys {
          push_unique(k)
        }
        for k in atomic_fields {
          push_unique(k)
        }
        match ev.record {
          Some(new_rec) => {
            baseline_rec.fields.each(fn(k, old_v) {
              match new_rec.fields.get(k) {
                Some(new_v) => if old_v != new_v { push_unique(k) }
                None => push_unique(k)
              }
            })
            new_rec.fields.each(fn(k, new_v) {
              match baseline_rec.fields.get(k) {
                Some(old_v) => if old_v != new_v { push_unique(k) }
                None => push_unique(k)
              }
            })
          }
          None => ()
        }
        events[i] = @storage.RecordMutationEvent::new(
          kind=ev.kind,
          record_name=ev.record_name,
          record_id=ev.record_id,
          record=ev.record,
          old_record=Some(baseline_rec.clone()),
          changed_keys=merged_changed,
        )
        if !consumed_keys.contains(key) {
          consumed_keys.push(key)
        }
      }
      None => ()
    }
  }
  for k in consumed_keys {
    baselines.remove(k)
  }
}

///|
fn clear_tx_baselines_for_deleted_events(
  storage : @storage.ERStorage,
  baselines : Map[String, (@storage.Record, Array[String])],
  events : Array[@storage.RecordMutationEvent],
  start_index : Int32,
) -> Unit {
  if baselines.length() == 0 || start_index >= events.length() {
    return
  }
  for i = start_index; i < events.length(); i = i + 1 {
    let ev = events[i]
    if ev.kind == @core.MutationEventKind::Delete {
      let ev_base = storage.table_map.resolve_base_entity_name(ev.record_name)
      baselines.remove(tx_baseline_key(ev_base, ev.record_id))
    }
  }
}
