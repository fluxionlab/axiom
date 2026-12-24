///|
/// Immutable target descriptor passed to `lock_records` for deterministic,
/// deadlock-free multi-entity row locking.
#derive(Eq, Debug)
pub(all) struct LockRecordTarget {
  entity_name : String
  record_id : String
}

///|
pub fn LockRecordTarget::new(
  entity_name : String,
  record_id : String,
) -> LockRecordTarget {
  { entity_name, record_id, }
}

///|
priv struct ResolvedLockTarget {
  topo_index : Int32
  base_entity : String
  query_entity : String
  is_view : Bool
  record_id : String
}

///|
fn resolve_lock_target_base_entity(
  storage : @storage.ERStorage,
  entity_name : String,
) -> (String, Bool) raise RuntimeError {
  match storage.table_map(@kernel.Cap::mint()).get_entity(entity_name) {
    Some(m) => (m.entity_name, false)
    None =>
      match storage.table_map(@kernel.Cap::mint()).get_view(entity_name) {
        Some(v) if v.is_entity_view() => (v.resolved_base_name, true)
        _ =>
          raise RuntimeError::Storage(
            @storage.StorageError::UnknownEntity(entity_name),
          )
      }
  }
}

///|
/// Locks the requested records in deterministic `(entity_creation_order, record_id ASC)` order
/// to eliminate PostgreSQL AB-BA deadlocks regardless of caller input order.
async fn lock_records_in_tx(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  targets : Array[LockRecordTarget],
  lock_mode : @storage.RowLockMode,
  secret_values_out~ : @secret_values.SecretValues? = None,
) -> Array[@storage.Record] raise RuntimeError {
  if targets.length() == 0 {
    return []
  }
  let creation_order = storage.entity_creation_order()
  let topo_map : Map[String, Int32] = Map([])
  for i = 0; i < creation_order.length(); i = i + 1 {
    topo_map.set(creation_order[i], i)
  }
  let resolved : Array[ResolvedLockTarget] = []
  for t in targets {
    let (base_entity, is_view) = resolve_lock_target_base_entity(
      storage,
      t.entity_name,
    )
    let topo_index = topo_map
      .get(base_entity)
      .unwrap_or(creation_order.length())
    resolved.push({
      topo_index,
      base_entity,
      query_entity: t.entity_name,
      is_view,
      record_id: t.record_id,
    })
  }
  resolved.sort_by(fn(a, b) {
    if a.topo_index != b.topo_index {
      a.topo_index.compare(b.topo_index)
    } else {
      let base_cmp = a.base_entity.lexical_compare(b.base_entity)
      if base_cmp != 0 {
        base_cmp
      } else {
        let id_cmp = a.record_id.lexical_compare(b.record_id)
        if id_cmp != 0 {
          id_cmp
        } else if a.is_view != b.is_view {
          if !a.is_view {
            -1
          } else {
            1
          }
        } else {
          a.query_entity.lexical_compare(b.query_entity)
        }
      }
    }
  })

  let deduped : Array[ResolvedLockTarget] = []
  for item in resolved {
    let mut skip = false
    if deduped.length() > 0 {
      let prev = deduped[deduped.length() - 1]
      if prev.base_entity == item.base_entity &&
        prev.record_id == item.record_id {
        if !prev.is_view || prev.query_entity == item.query_entity {
          skip = true
        }
      }
    }
    if !skip {
      deduped.push(item)
    }
  }

  let out : Array[@storage.Record] = []
  let seen_returned : Map[String, Bool] = Map([])
  let chunk_sz = 200
  let mut i = 0
  while i < deduped.length() {
    let q_ent = deduped[i].query_entity
    let base_ent = deduped[i].base_entity
    let batch_ids : Array[@driver.SqlValue] = []
    while i < deduped.length() &&
          deduped[i].query_entity == q_ent &&
          batch_ids.length() < chunk_sz {
      batch_ids.push(@driver.SqlValue::Text(deduped[i].record_id))
      i = i + 1
    }
    let locked = storage.find_in_tx(
      tx,
      q_ent,
      match_exp=@storage.MatchExp::In("id", batch_ids),
      lock_mode=Some(lock_mode),
    ) catch {
      err => raise RuntimeError::Storage(err)
    }
    for rec in locked {
      match secret_values_out {
        Some(sv_out) =>
          append_record_secret_values(
            storage.schema.plan(),
            storage.table_map(@kernel.Cap::mint()),
            q_ent,
            rec,
            sv_out,
          )
        None => ()
      }
      match rec.id() {
        Some(rid) => {
          let rk = base_ent + "\u0000" + rid
          if !seen_returned.contains(rk) {
            seen_returned.set(rk, true)
            out.push(rec)
          }
        }
        None => out.push(rec)
      }
    }
  }
  out
}
