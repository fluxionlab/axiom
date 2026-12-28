///|
/// Compiles the `O(1)` batched `UNNEST` transactional `"_Outbox_"` enqueue SQL (D-08.1).
/// Bound params (13 total, constant for M in {1, 20, 1000}):
/// `$1::bigint` tx_id, `$2::text[]` outbox_names, `$3::text[]` topics,
/// `$4::text[]` source_entities, `$5::text[]` source_row_ids, `$6::text[]` event_kinds,
/// `$7::text[]` payload_jsons, `$8::text[]` dedup_keys, `$9::text[]` subject_ids,
/// `$10::integer[]` max_attempts, `$11::bigint[]` base_backoff_ms,
/// `$12::bigint[]` max_backoff_ms, `$13::bigint` now_ms.
pub fn compile_outbox_enqueue_batch_op() -> SqlPlanOp {
  let sql =
    #|INSERT INTO "_Outbox_" (
    #|  "tx_id", "outbox_name", "topic", "source_entity", "source_row_id",
    #|  "event_kind", "payload_json", "dedup_key", "subject_id",
    #|  "status", "attempts", "max_attempts", "base_backoff_ms", "max_backoff_ms",
    #|  "next_attempt_at_ms", "created_at_ms", "updated_at_ms"
    #|)
    #|SELECT
    #|  $1::bigint, u.outbox_name, u.topic, u.source_entity, u.source_row_id,
    #|  u.event_kind, u.payload_json, u.dedup_key, u.subject_id,
    #|  'pending', 0, u.max_attempts, u.base_backoff_ms, u.max_backoff_ms,
    #|  $13::bigint, $13::bigint, $13::bigint
    #|FROM UNNEST(
    #|  $2::text[], $3::text[], $4::text[], $5::text[],
    #|  $6::text[], $7::text[], $8::text[], $9::text[],
    #|  $10::integer[], $11::bigint[], $12::bigint[]
    #|) AS u(
    #|  outbox_name, topic, source_entity, source_row_id,
    #|  event_kind, payload_json, dedup_key, subject_id,
    #|  max_attempts, base_backoff_ms, max_backoff_ms
    #|)
    #|ON CONFLICT ("topic", "dedup_key") WHERE "dedup_key" IS NOT NULL DO NOTHING
  SqlPlanOp::OutboxEnqueueBatch(sql~)
}

///|
/// Compiles the `O(1)` PostgreSQL 18 multi-topic `FOR UPDATE SKIP LOCKED` outbox claim SQL (D-08.1).
/// Uses partial composite index `idx__Outbox__pending_claim` (`0 Seq Scan`).
/// Bound params (5 total):
/// `$1::text[]` topics, `$2::bigint` now_ms, `$3::integer` limit,
/// `$4::text` lease_owner, `$5::bigint` lease_until_ms.
pub fn compile_outbox_claim_batch_op() -> SqlPlanOp {
  let sql =
    #|WITH "picked" AS (
    #|  SELECT o."id"
    #|  FROM "_Outbox_" AS o
    #|  WHERE o."status" = 'pending'
    #|    AND o."topic" = ANY($1::text[])
    #|    AND o."next_attempt_at_ms" <= $2::bigint
    #|  ORDER BY o."topic" COLLATE "C" ASC NULLS FIRST, o."next_attempt_at_ms" ASC NULLS FIRST, o."id" COLLATE "C" ASC NULLS FIRST
    #|  LIMIT $3::integer
    #|  FOR UPDATE SKIP LOCKED
    #|)
    #|UPDATE "_Outbox_" AS target
    #|SET
    #|  "status" = 'processing',
    #|  "attempts" = target."attempts" + 1,
    #|  "lease_owner" = $4::text,
    #|  "lease_until_ms" = $5::bigint,
    #|  "updated_at_ms" = $2::bigint
    #|FROM "picked"
    #|WHERE target."id" = "picked"."id"
    #|RETURNING
    #|  target."id", target."tx_id", target."outbox_name", target."topic",
    #|  target."source_entity", target."source_row_id", target."event_kind",
    #|  target."payload_json", target."dedup_key", target."subject_id",
    #|  target."attempts", target."max_attempts", target."base_backoff_ms",
    #|  target."max_backoff_ms", target."next_attempt_at_ms",
    #|  target."lease_owner", target."lease_until_ms", target."last_error"
  SqlPlanOp::OutboxClaimBatch(sql~)
}

///|
/// Compiles the `O(1)` batched outbox acknowledgment SQL (owner-fenced).
/// Bound params (3 total): `$1::text[]` ids, `$2::text` lease_owner, `$3::bigint` now_ms.
pub fn compile_outbox_ack_batch_op() -> SqlPlanOp {
  let sql =
    #|UPDATE "_Outbox_" AS o
    #|SET
    #|  "status" = 'acked',
    #|  "lease_owner" = NULL,
    #|  "lease_until_ms" = NULL,
    #|  "updated_at_ms" = $3::bigint
    #|WHERE o."id" = ANY($1::text[])
    #|  AND o."status" = 'processing'
    #|  AND o."lease_owner" = $2::text
    #|RETURNING o."id"
  SqlPlanOp::OutboxAckBatch(sql~)
}

///|
/// Compiles the `O(1)` batched outbox failure SQL with overflow-safe exponential backoff
/// and automatic dead-letter transition once `attempts >= max_attempts`.
/// Bound params (4 total): `$1::text[]` ids, `$2::text[]` errors,
/// `$3::text` lease_owner, `$4::bigint` now_ms.
pub fn compile_outbox_fail_batch_op() -> SqlPlanOp {
  let sql =
    #|WITH "errs" AS (
    #|  SELECT u.id COLLATE "C" AS id, u.err AS err
    #|  FROM UNNEST($1::text[], $2::text[]) AS u(id, err)
    #|)
    #|UPDATE "_Outbox_" AS o
    #|SET
    #|  "status" = CASE WHEN o."attempts" >= o."max_attempts" THEN 'dead_letter' ELSE 'pending' END,
    #|  "next_attempt_at_ms" = CASE
    #|    WHEN o."attempts" >= o."max_attempts" THEN o."next_attempt_at_ms"
    #|    WHEN o."base_backoff_ms" <= 0 THEN $4::bigint
    #|    ELSE $4::bigint + LEAST(
    #|      o."max_backoff_ms"::numeric,
    #|      o."base_backoff_ms"::numeric * (1::bigint << LEAST(GREATEST(o."attempts" - 1, 0), 30))::numeric
    #|    )::bigint
    #|  END,
    #|  "lease_owner" = NULL,
    #|  "lease_until_ms" = NULL,
    #|  "last_error" = "errs".err,
    #|  "updated_at_ms" = $4::bigint
    #|FROM "errs"
    #|WHERE o."id" = "errs".id
    #|  AND o."id" = ANY($1::text[])
    #|  AND o."status" = 'processing'
    #|  AND o."lease_owner" = $3::text
    #|RETURNING o."id", o."status", o."attempts", o."next_attempt_at_ms"
  SqlPlanOp::OutboxFailBatch(sql~)
}

///|
/// Compiles the `O(1)` expired outbox lease reclamation SQL using partial index
/// `idx__Outbox__processing_lease` (`WHERE "status" = 'processing'`, `0 Seq Scan`).
/// Bound params (2 total): `$1::bigint` now_ms, `$2::integer` limit.
pub fn compile_outbox_reclaim_expired_leases_op() -> SqlPlanOp {
  let sql =
    #|WITH "expired" AS (
    #|  SELECT o."id"
    #|  FROM "_Outbox_" AS o
    #|  WHERE o."status" = 'processing'
    #|    AND o."lease_until_ms" <= $1::bigint
    #|  ORDER BY o."lease_until_ms" ASC NULLS FIRST, o."id" COLLATE "C" ASC NULLS FIRST
    #|  LIMIT $2::integer
    #|  FOR UPDATE SKIP LOCKED
    #|)
    #|UPDATE "_Outbox_" AS o
    #|SET
    #|  "status" = CASE WHEN o."attempts" >= o."max_attempts" THEN 'dead_letter' ELSE 'pending' END,
    #|  "next_attempt_at_ms" = CASE
    #|    WHEN o."attempts" >= o."max_attempts" THEN o."next_attempt_at_ms"
    #|    ELSE $1::bigint
    #|  END,
    #|  "lease_owner" = NULL,
    #|  "lease_until_ms" = NULL,
    #|  "last_error" = COALESCE(o."last_error", 'lease_expired'),
    #|  "updated_at_ms" = $1::bigint
    #|FROM "expired"
    #|WHERE o."id" = "expired"."id"
    #|RETURNING o."id", o."status", o."attempts"
  SqlPlanOp::OutboxReclaimExpiredLeases(sql~)
}

///|
/// Compiles the `O(1)` batched in-transaction timer arm / re-arm / disarm SQL for a host timer.
/// Atomically updates `due_at_col` (or clears to `NULL` to disarm) and increments `"_timer_gen_<name>"`.
/// Bound params (2 total): `$1::text[]` row_ids, `$2::bigint[]` due_at_vals (nullable elements).
pub fn compile_timer_rearm_batch_op(tm : @ontology.TimerDecl) -> SqlPlanOp {
  let tbl = quote_pg_ident(tm.host_entity)
  let due_q = quote_pg_ident(tm.due_at_col)
  let gen_q = quote_pg_ident(timer_gen_col_name(tm.name))
  let sql = "WITH \"arm\" AS (SELECT u.row_id COLLATE \"C\" AS row_id, u.due_val AS due_val FROM UNNEST($1::text[], $2::bigint[]) AS u(row_id, due_val)) UPDATE \{tbl} AS h SET \{due_q} = \"arm\".due_val, \{gen_q} = h.\{gen_q} + 1 FROM \"arm\" WHERE h.\"id\" = \"arm\".row_id AND h.\"id\" = ANY($1::text[]) RETURNING h.\"id\", h.\{due_q}, h.\{gen_q}"
  SqlPlanOp::TimerRearmBatch(entity=tm.host_entity, timer=tm.name, sql~)
}

///|
/// Compiles the `O(1)` indexed due-timer scan SQL using partial composite index
/// `idx_<host>_timer_<name>_due` (`WHERE "<due_at_col>" IS NOT NULL`, `0 Seq Scan`).
/// Bound params (2 total): `$1::bigint` now_ms, `$2::integer` limit.
pub fn compile_timer_scan_due_op(tm : @ontology.TimerDecl) -> SqlPlanOp {
  let tbl = quote_pg_ident(tm.host_entity)
  let due_q = quote_pg_ident(tm.due_at_col)
  let gen_q = quote_pg_ident(timer_gen_col_name(tm.name))
  let sql = "SELECT h.\"id\", h.\{due_q}, h.\{gen_q} FROM \{tbl} AS h WHERE h.\{due_q} IS NOT NULL AND h.\{due_q} <= $1::bigint ORDER BY h.\{due_q} ASC NULLS FIRST, h.\"id\" COLLATE \"C\" ASC NULLS FIRST LIMIT $2::integer"
  SqlPlanOp::TimerScanDue(entity=tm.host_entity, timer=tm.name, sql~)
}

///|
/// Compiles the `O(1)` atomic row-locked generation-fence check & disarm SQL executed at the
/// start of `fire_due_timer`: acquires row lock, verifies `"_timer_gen_<name>" = $2::bigint`
/// and `"<due_at_col>" IS NOT NULL AND "<due_at_col>" <= $3::bigint`, clears `"<due_at_col>" = NULL`,
/// and increments `"_timer_gen_<name>"` in one PK-indexed statement.
/// Bound params (3 total): `$1::text` host_id, `$2::bigint` expected_gen, `$3::bigint` now_ms.
pub fn compile_timer_fence_lock_check_op(tm : @ontology.TimerDecl) -> SqlPlanOp {
  let tbl = quote_pg_ident(tm.host_entity)
  let due_q = quote_pg_ident(tm.due_at_col)
  let gen_q = quote_pg_ident(timer_gen_col_name(tm.name))
  let sql = "UPDATE \{tbl} AS h SET \{due_q} = NULL, \{gen_q} = h.\{gen_q} + 1 WHERE h.\"id\" = $1::text AND h.\{gen_q} = $2::bigint AND h.\{due_q} IS NOT NULL AND h.\{due_q} <= $3::bigint RETURNING h.\"id\", h.\{gen_q}"
  SqlPlanOp::TimerFenceLockCheck(entity=tm.host_entity, timer=tm.name, sql~)
}
