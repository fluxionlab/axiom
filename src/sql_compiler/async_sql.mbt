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

///|
/// Compiles the standalone first-statement `"_CausalRoot_"` version-anchor UPSERT (`D-08.2`).
/// MUST be executed as its own standalone first SQL statement (NEVER merged into a `WITH` CTE)
/// so PostgreSQL `SERIALIZABLE` triggers `40001` snapshot refresh on concurrent receipt ingest
/// vs timer firing and `READ COMMITTED` establishes a fresh post-commit statement snapshot.
/// Bound params (1 total): `$1::text` causal_root_key.
pub fn compile_causal_root_anchor_upsert_op() -> SqlPlanOp {
  let sql =
    #|INSERT INTO "_CausalRoot_" ("causal_root_key", "_version")
    #|VALUES ($1::text, 1)
    #|ON CONFLICT ("causal_root_key") DO UPDATE
    #|SET "_version" = "_CausalRoot_"."_version" + 1
  SqlPlanOp::CausalRootAnchorUpsert(sql~)
}

///|
/// Compiles the `O(1)` inbound `"_ExternalReceipt_"` ingestion SQL (`D-08.2`, `D-09.3`):
/// - Deduplicates by `(port_name, provider_receipt_id)` via `idx__ExternalReceipt__provider_dedup`
/// - Allocates monotonic `receipt_seq` per `(port_name, correlation_key)` via `_ext_receipt_port_corr_seq_uq`
/// - Preserves verbatim `received_at_ms` and M-04 erasure metadata (`subject_entity`, `subject_id`, `unattributed_personal_fields`).
/// Bound params (12 total):
/// `$1::text` port_name, `$2::text` correlation_key, `$3::text` causal_root_key,
/// `$4::bigint` received_at_ms, `$5::text` payload_json, `$6::text` provider_receipt_id (nullable),
/// `$7::text` initial_status, `$8::text` subject_entity (nullable), `$9::text` subject_id (nullable),
/// `$10::text` unattributed_personal_fields_json (nullable), `$11::text` last_error (nullable),
/// `$12::bigint` created_at_ms.
pub fn compile_external_receipt_ingest_op() -> SqlPlanOp {
  let sql =
    #|WITH "existing" AS (
    #|  SELECT
    #|    "id", "port_name", "correlation_key", "causal_root_key", "receipt_seq",
    #|    "provider_receipt_id", "received_at_ms", "status", "payload_json",
    #|    "subject_entity", "subject_id", "unattributed_personal_fields",
    #|    "last_error", "created_at_ms", "updated_at_ms"
    #|  FROM "_ExternalReceipt_"
    #|  WHERE $6::text IS NOT NULL
    #|    AND "port_name" = $1::text
    #|    AND "provider_receipt_id" = $6::text
    #|  LIMIT 1
    #|),
    #|"next_seq" AS (
    #|  SELECT COALESCE(MAX("receipt_seq"), 0) + 1 AS seq
    #|  FROM "_ExternalReceipt_"
    #|  WHERE "port_name" = $1::text
    #|    AND "correlation_key" = $2::text
    #|),
    #|"ins" AS (
    #|  INSERT INTO "_ExternalReceipt_" (
    #|    "port_name", "correlation_key", "causal_root_key", "receipt_seq",
    #|    "provider_receipt_id", "received_at_ms", "status", "payload_json",
    #|    "subject_entity", "subject_id", "unattributed_personal_fields",
    #|    "last_error", "created_at_ms", "updated_at_ms"
    #|  )
    #|  SELECT
    #|    $1::text, $2::text, $3::text, ns.seq,
    #|    $6::text, $4::bigint, $7::text, $5::text,
    #|    $8::text, $9::text, $10::text,
    #|    $11::text, $12::bigint, $12::bigint
    #|  FROM "next_seq" AS ns
    #|  WHERE NOT EXISTS (SELECT 1 FROM "existing")
    #|  RETURNING
    #|    "id", "port_name", "correlation_key", "causal_root_key", "receipt_seq",
    #|    "provider_receipt_id", "received_at_ms", "status", "payload_json",
    #|    "subject_entity", "subject_id", "unattributed_personal_fields",
    #|    "last_error", "created_at_ms", "updated_at_ms"
    #|)
    #|SELECT * FROM "ins"
    #|UNION ALL
    #|SELECT * FROM "existing"
    #|LIMIT 1
  SqlPlanOp::ExternalReceiptIngest(sql~)
}

///|
/// Compiles the `O(1)` indexed `"_ExternalReceipt_"` head arbitration SQL (`D-08.2`):
/// - Row-locks the target receipt by PK
/// - Checks for any earlier open (`pending` | `failed_manual_review`) `receipt_seq` on the same `(port_name, correlation_key)`
/// - Computes the borrowed `effective_at_ms = MIN(received_at_ms)` across all open receipts on the same
///   `(port_name, correlation_key)` within `causal_root_key` via `_ext_receipt_port_corr_seq_uq` (`0 Seq Scan`),
///   preventing both same-stream triangular inversion AND cross-stream false borrowing.
/// Bound params (2 total): `$1::text` receipt_id, `$2::text` causal_root_key.
pub fn compile_external_receipt_arbitrate_head_op() -> SqlPlanOp {
  let sql =
    #|WITH "target" AS (
    #|  SELECT
    #|    r."id", r."port_name", r."correlation_key", r."causal_root_key",
    #|    r."receipt_seq", r."received_at_ms", r."status", r."provider_receipt_id",
    #|    r."payload_json", r."unattributed_personal_fields"
    #|  FROM "_ExternalReceipt_" AS r
    #|  WHERE r."id" = $1::text
    #|  FOR UPDATE
    #|),
    #|"earlier_seq" AS (
    #|  SELECT e."id" AS blocking_id, e."receipt_seq" AS blocking_seq
    #|  FROM "_ExternalReceipt_" AS e
    #|  JOIN "target" AS t
    #|    ON e."port_name" = t."port_name"
    #|   AND e."correlation_key" = t."correlation_key"
    #|  WHERE e."receipt_seq" < t."receipt_seq"
    #|    AND e."status" IN ('pending', 'failed_manual_review')
    #|  ORDER BY e."receipt_seq" ASC
    #|  LIMIT 1
    #|),
    #|"stream_min" AS (
    #|  SELECT MIN(o."received_at_ms") AS effective_at_ms
    #|  FROM "_ExternalReceipt_" AS o
    #|  JOIN "target" AS t
    #|    ON o."port_name" = t."port_name"
    #|   AND o."correlation_key" = t."correlation_key"
    #|  WHERE o."causal_root_key" = $2::text
    #|    AND o."status" IN ('pending', 'failed_manual_review')
    #|)
    #|SELECT
    #|  t."id", t."status", t."causal_root_key", t."receipt_seq", t."received_at_ms",
    #|  t."provider_receipt_id", t."payload_json", t."unattributed_personal_fields",
    #|  es.blocking_id, es.blocking_seq,
    #|  sm.effective_at_ms
    #|FROM "target" AS t
    #|LEFT JOIN "earlier_seq" AS es ON TRUE
    #|LEFT JOIN "stream_min" AS sm ON TRUE
  SqlPlanOp::ExternalReceiptArbitrateHead(sql~)
}

///|
/// Compiles the `O(1)` PK-indexed `"_ExternalReceipt_"` status update SQL (`D-08.2`, `D-09.3`).
/// Bound params (6 total):
/// `$1::text` receipt_id, `$2::text` new_status, `$3::text` payload_json (nullable -> keep existing),
/// `$4::text` unattributed_personal_fields (nullable), `$5::text` last_error (nullable),
/// `$6::bigint` updated_at_ms.
pub fn compile_external_receipt_mark_status_op() -> SqlPlanOp {
  let sql =
    #|UPDATE "_ExternalReceipt_"
    #|SET
    #|  "status" = $2::text,
    #|  "payload_json" = COALESCE($3::text, "payload_json"),
    #|  "unattributed_personal_fields" = $4::text,
    #|  "last_error" = $5::text,
    #|  "updated_at_ms" = $6::bigint
    #|WHERE "id" = $1::text
    #|RETURNING "id", "status"
  SqlPlanOp::ExternalReceiptMarkStatus(sql~)
}

///|
/// Compiles the `O(1)` indexed blocking-receipt probe for `fire_due_timer` (`D-08.2`):
/// finds whether any open (`pending` | `failed_manual_review`) receipt on `causal_root_key`
/// has `received_at_ms <= due_at_ms`, via two `LIMIT 1` branches on `idx__ExternalReceipt__root_status_recv` (`0 Seq Scan`).
/// Bound params (2 total): `$1::text` causal_root_key, `$2::bigint` timer_due_at_ms.
pub fn compile_causal_root_blocking_receipt_check_op() -> SqlPlanOp {
  let sql =
    #|WITH "open_rcpt" AS (
    #|  (SELECT r."id", r."received_at_ms"
    #|   FROM "_ExternalReceipt_" AS r
    #|   WHERE r."causal_root_key" = $1::text
    #|     AND r."status" = 'pending'
    #|     AND r."received_at_ms" <= $2::bigint
    #|   ORDER BY r."received_at_ms" ASC NULLS FIRST, r."receipt_seq" ASC NULLS FIRST
    #|   LIMIT 1)
    #|  UNION ALL
    #|  (SELECT r."id", r."received_at_ms"
    #|   FROM "_ExternalReceipt_" AS r
    #|   WHERE r."causal_root_key" = $1::text
    #|     AND r."status" = 'failed_manual_review'
    #|     AND r."received_at_ms" <= $2::bigint
    #|   ORDER BY r."received_at_ms" ASC NULLS FIRST, r."receipt_seq" ASC NULLS FIRST
    #|   LIMIT 1)
    #|)
    #|SELECT "id", "received_at_ms"
    #|FROM "open_rcpt"
    #|ORDER BY "received_at_ms" ASC NULLS FIRST, "id" COLLATE "C" ASC
    #|LIMIT 1
  SqlPlanOp::CausalRootBlockingReceiptCheck(sql~)
}

///|
/// Compiles the single-statement `O(1)` 5-tuple symmetric arbitration probe across ALL
/// armed due timers (`due_at_ms <= now_ms`) associated with `causal_root_key` (`D-08.2`, `codex-review-r4 #7`).
/// Each branch uses either the host PK `"id"` or its synthesized partial composite index
/// `idx_<host>_timer_<name>_root_due` (`0 Seq Scan`) and orders by
/// `(due_at_ms ASC, host_entity COLLATE "C" ASC, host_id COLLATE "C" ASC, timer_name COLLATE "C" ASC) LIMIT 1`.
/// Bound params (3 total): `$1::text` causal_root_key, `$2::text` root_id, `$3::bigint` now_ms.
pub fn compile_causal_root_earliest_due_timer_op(
  root_entity : String,
  timers : ReadOnlyArray[@ontology.TimerDecl],
) -> SqlPlanOp {
  let branches : Array[String] = []
  for tm in timers {
    let matches_root = match (tm.causal_root_entity, tm.causal_root_col) {
      (Some(re), _) => root_entity.length() > 0 && re == root_entity
      (None, Some(c)) =>
        if c == "id" {
          root_entity.length() > 0 && tm.host_entity == root_entity
        } else {
          // Direct full causal_root_key column can match any causal_root_key (with or without ':')
          true
        }
      (None, None) => root_entity.length() > 0 && tm.host_entity == root_entity
    }
    if !matches_root {
      continue
    }
    let tbl = quote_pg_ident(tm.host_entity)
    let due_q = quote_pg_ident(tm.due_at_col)
    let ent_lit = quote_pg_literal(tm.host_entity)
    let tm_lit = quote_pg_literal(tm.name)
    let (match_col_q, param_slot, extra_not_null) = match
      (tm.causal_root_entity, tm.causal_root_col) {
      (Some(_), Some(c)) =>
        if c == "id" {
          ("\"id\"", "$2::text", "")
        } else {
          let cq = quote_pg_ident(c)
          (cq, "$2::text", " AND h.\{cq} IS NOT NULL")
        }
      (Some(_), None) => ("\"id\"", "$2::text", "")
      (None, Some(c)) =>
        if c == "id" {
          ("\"id\"", "$2::text", "")
        } else {
          let cq = quote_pg_ident(c)
          (cq, "$1::text", " AND h.\{cq} IS NOT NULL")
        }
      (None, None) => ("\"id\"", "$2::text", "")
    }
    let br = "(SELECT h.\{due_q} AS \"due_at_ms\", \{ent_lit}::text AS \"host_entity\", h.\"id\" AS \"host_id\", \{tm_lit}::text AS \"timer_name\" FROM \{tbl} AS h WHERE h.\{match_col_q} = \{param_slot}\{extra_not_null} AND h.\{due_q} IS NOT NULL AND h.\{due_q} <= $3::bigint ORDER BY h.\{due_q} ASC NULLS FIRST, h.\"id\" COLLATE \"C\" ASC NULLS FIRST LIMIT 1)"
    branches.push(br)
  }
  let sql = if branches.length() == 0 {
    "SELECT NULL::bigint AS \"due_at_ms\", NULL::text AS \"host_entity\", NULL::text AS \"host_id\", NULL::text AS \"timer_name\" WHERE $1::text IS NOT NULL AND $2::text IS NOT NULL AND $3::bigint IS NOT NULL AND FALSE"
  } else {
    let buf = StringBuilder()
    buf.write_string("WITH \"_timers\" AS (")
    for i = 0; i < branches.length(); i = i + 1 {
      if i > 0 {
        buf.write_string(" UNION ALL ")
      }
      buf.write_string(branches[i])
    }
    buf.write_string(
      ") SELECT \"due_at_ms\", \"host_entity\", \"host_id\", \"timer_name\" FROM \"_timers\" WHERE $1::text IS NOT NULL AND $2::text IS NOT NULL ORDER BY \"due_at_ms\" ASC NULLS FIRST, \"host_entity\" COLLATE \"C\" ASC, \"host_id\" COLLATE \"C\" ASC, \"timer_name\" COLLATE \"C\" ASC LIMIT 1",
    )
    buf.to_string()
  }
  SqlPlanOp::CausalRootEarliestDueTimer(root_entity~, sql~)
}

///|
/// Compiles the `O(1)` batched atomic host `"_ep_fence_<process>"` increment SQL (`D-08.3`).
/// Advances monotonically above both the live host row fence AND any historical
/// `"_ExternalProcessAttempt_"."attempt_fence"` for `(process_name, host_entity, host_id)`
/// via the 3-column leading prefix + trailing fence order of
/// `idx__ExternalProcessAttempt__host_fence` (`0 Seq Scan`), so physically deleted and
/// same-PK recreated host rows never reset `0 -> 1` and collide on `op_idempotency_key`.
/// Bound params (1 total): `$1::text[]` host_ids.
pub fn compile_external_process_bump_fence_batch_op(
  ep : @ontology.ExternalProcessDecl,
) -> SqlPlanOp {
  let tbl = quote_pg_ident(ep.host_entity)
  let fence_q = quote_pg_ident(ep_fence_col_name(ep.name))
  let proc_lit = quote_pg_literal(ep.name)
  let ent_lit = quote_pg_literal(ep.host_entity)
  let sql = "UPDATE \{tbl} AS h SET \{fence_q} = GREATEST(h.\{fence_q}, COALESCE((SELECT a.\"attempt_fence\" FROM \"_ExternalProcessAttempt_\" AS a WHERE a.\"process_name\" = \{proc_lit} AND a.\"host_entity\" = \{ent_lit} AND a.\"host_id\" = h.\"id\" ORDER BY a.\"attempt_fence\" DESC NULLS LAST LIMIT 1), 0)) + 1 WHERE h.\"id\" = ANY($1::text[]) RETURNING h.\"id\", h.\{fence_q}"
  SqlPlanOp::ExternalProcessBumpFenceBatch(
    entity=ep.host_entity,
    process=ep.name,
    sql~,
  )
}

///|
/// Compiles the `O(1)` batched `UNNEST` `ExternalProcess` attempt enqueue SQL (`D-08.3`, `R-06`).
/// Deduplicates deterministically via `ON CONFLICT ("op_idempotency_key") DO NOTHING` so duplicate
/// compensation notifications with distinct `provider_receipt_id`s arm at most 1 compensation attempt.
/// Bound params (19 total, strictly constant for M in {1, 20, 1000}):
/// `$1::bigint` tx_id, `$2::text[]` process_names, `$3::text[]` host_entities,
/// `$4::text[]` host_ids, `$5::bigint[]` attempt_fences, `$6::text[]` op_idempotency_keys,
/// `$7::text[]` compensation_kinds (nullable), `$8::text[]` source_process_names (nullable),
/// `$9::bigint[]` matched_attempt_fences (nullable), `$10::text[]` causal_root_keys (nullable),
/// `$11::text[]` subject_ids (nullable), `$12::text[]` idempotency_contracts,
/// `$13::text[]` payload_jsons, `$14::integer[]` max_attempts,
/// `$15::bigint[]` base_backoff_ms, `$16::bigint[]` max_backoff_ms,
/// `$17::bigint[]` timeout_ms, `$18::bigint` now_ms.
pub fn compile_external_process_enqueue_batch_op() -> SqlPlanOp {
  let sql =
    #|INSERT INTO "_ExternalProcessAttempt_" (
    #|  "tx_id", "process_name", "host_entity", "host_id", "attempt_fence",
    #|  "op_idempotency_key", "compensation_kind", "source_process_name",
    #|  "matched_attempt_fence", "causal_root_key", "subject_id",
    #|  "idempotency_contract", "payload_json", "status", "attempts",
    #|  "max_attempts", "base_backoff_ms", "max_backoff_ms", "timeout_ms",
    #|  "next_attempt_at_ms", "created_at_ms", "updated_at_ms"
    #|)
    #|SELECT
    #|  $1::bigint, u.process_name, u.host_entity, u.host_id, u.attempt_fence,
    #|  u.op_idempotency_key, u.compensation_kind, u.source_process_name,
    #|  u.matched_attempt_fence, u.causal_root_key, u.subject_id,
    #|  u.idempotency_contract, u.payload_json, 'pending', 0,
    #|  u.max_attempts, u.base_backoff_ms, u.max_backoff_ms, u.timeout_ms,
    #|  $18::bigint, $18::bigint, $18::bigint
    #|FROM UNNEST(
    #|  $2::text[], $3::text[], $4::text[], $5::bigint[],
    #|  $6::text[], $7::text[], $8::text[], $9::bigint[],
    #|  $10::text[], $11::text[], $12::text[], $13::text[],
    #|  $14::integer[], $15::bigint[], $16::bigint[], $17::bigint[]
    #|) AS u(
    #|  process_name, host_entity, host_id, attempt_fence,
    #|  op_idempotency_key, compensation_kind, source_process_name, matched_attempt_fence,
    #|  causal_root_key, subject_id, idempotency_contract, payload_json,
    #|  max_attempts, base_backoff_ms, max_backoff_ms, timeout_ms
    #|)
    #|ON CONFLICT ("op_idempotency_key") DO NOTHING
    #|RETURNING "id", "op_idempotency_key"
  SqlPlanOp::ExternalProcessEnqueueBatch(sql~)
}

///|
/// Compiles the `O(1)` PostgreSQL 18 `FOR UPDATE SKIP LOCKED` external process attempt claim SQL (`D-08.3`).
/// Persists unique `claim_lease_token` for Fault Domain A (`IndeterminateCommit`) reconciliation.
/// Uses `idx__ExternalProcessAttempt__pending_claim` (`0 Seq Scan`).
/// Bound params (6 total):
/// `$1::text[]` process_names, `$2::bigint` now_ms, `$3::integer` limit,
/// `$4::text` claim_lease_token, `$5::text` lease_owner, `$6::bigint` lease_until_ms.
pub fn compile_external_process_claim_batch_op() -> SqlPlanOp {
  let sql =
    #|WITH "picked" AS (
    #|  SELECT a."id"
    #|  FROM "_ExternalProcessAttempt_" AS a
    #|  WHERE a."status" = 'pending'
    #|    AND a."process_name" = ANY($1::text[])
    #|    AND a."next_attempt_at_ms" <= $2::bigint
    #|  ORDER BY a."process_name" COLLATE "C" ASC NULLS FIRST, a."next_attempt_at_ms" ASC NULLS FIRST, a."id" COLLATE "C" ASC NULLS FIRST
    #|  LIMIT $3::integer
    #|  FOR UPDATE SKIP LOCKED
    #|)
    #|UPDATE "_ExternalProcessAttempt_" AS target
    #|SET
    #|  "status" = 'processing',
    #|  "attempts" = target."attempts" + 1,
    #|  "claim_lease_token" = $4::text,
    #|  "lease_owner" = $5::text,
    #|  "lease_until_ms" = $6::bigint,
    #|  "updated_at_ms" = $2::bigint
    #|FROM "picked"
    #|WHERE target."id" = "picked"."id"
    #|RETURNING
    #|  target."id", target."tx_id", target."process_name", target."host_entity",
    #|  target."host_id", target."attempt_fence", target."op_idempotency_key",
    #|  target."compensation_kind", target."source_process_name",
    #|  target."matched_attempt_fence", target."causal_root_key",
    #|  target."subject_id", target."idempotency_contract", target."payload_json",
    #|  target."status", target."attempts", target."max_attempts",
    #|  target."base_backoff_ms", target."max_backoff_ms", target."timeout_ms",
    #|  target."next_attempt_at_ms", target."claim_lease_token",
    #|  target."lease_owner", target."lease_until_ms",
    #|  target."dispatch_started_at_ms", target."settled_outcome",
    #|  target."provider_receipt_id", target."last_error"
  SqlPlanOp::ExternalProcessClaimBatch(sql~)
}

///|
/// Compiles the `O(1)` Fault Domain A (`IndeterminateCommit`) reconciliation lookup SQL (`D-08.3`, `R-06`).
/// Uses partial index `idx__ExternalProcessAttempt__claim_token` (`0 Seq Scan`).
/// Bound params (1 total): `$1::text` claim_lease_token.
pub fn compile_external_process_reconcile_claim_op() -> SqlPlanOp {
  let sql =
    #|SELECT
    #|  a."id", a."tx_id", a."process_name", a."host_entity",
    #|  a."host_id", a."attempt_fence", a."op_idempotency_key",
    #|  a."compensation_kind", a."source_process_name",
    #|  a."matched_attempt_fence", a."causal_root_key",
    #|  a."subject_id", a."idempotency_contract", a."payload_json",
    #|  a."status", a."attempts", a."max_attempts",
    #|  a."base_backoff_ms", a."max_backoff_ms", a."timeout_ms",
    #|  a."next_attempt_at_ms", a."claim_lease_token",
    #|  a."lease_owner", a."lease_until_ms",
    #|  a."dispatch_started_at_ms", a."settled_outcome",
    #|  a."provider_receipt_id", a."last_error"
    #|FROM "_ExternalProcessAttempt_" AS a
    #|WHERE a."claim_lease_token" = $1::text
    #|ORDER BY a."id" COLLATE "C" ASC
  SqlPlanOp::ExternalProcessReconcileClaim(sql~)
}

///|
/// Compiles the `O(1)` batched Fault Domain B dispatch-start durability marker SQL (`D-08.3`).
/// Records `dispatch_started_at_ms` BEFORE issuing the remote network call.
/// Bound params (3 total): `$1::text[]` ids, `$2::text` lease_owner, `$3::bigint` now_ms.
pub fn compile_external_process_mark_dispatched_op() -> SqlPlanOp {
  let sql =
    #|UPDATE "_ExternalProcessAttempt_" AS a
    #|SET
    #|  "dispatch_started_at_ms" = COALESCE(a."dispatch_started_at_ms", $3::bigint),
    #|  "updated_at_ms" = $3::bigint
    #|WHERE a."id" = ANY($1::text[])
    #|  AND a."status" = 'processing'
    #|  AND a."lease_owner" = $2::text
    #|RETURNING a."id", a."dispatch_started_at_ms"
  SqlPlanOp::ExternalProcessMarkDispatched(sql~)
}

///|
/// Compiles the `O(1)` Fault Domain B expired-lease reclamation SQL (`D-08.3`, `R-06`).
/// Uses partial index `idx__ExternalProcessAttempt__processing_lease` (`0 Seq Scan`):
/// - `AtomicIdempotent` returns to `'pending'` preserving the exact same `op_idempotency_key`
/// - `NonIdempotent` with `dispatch_started_at_ms IS NOT NULL` transitions deterministically to `'awaiting_reconciliation'`
///   (NEVER blindly re-dispatched).
/// Bound params (2 total): `$1::bigint` now_ms, `$2::integer` limit.
pub fn compile_external_process_reclaim_expired_leases_op() -> SqlPlanOp {
  let sql =
    #|WITH "expired" AS (
    #|  SELECT a."id"
    #|  FROM "_ExternalProcessAttempt_" AS a
    #|  WHERE a."status" = 'processing'
    #|    AND a."lease_until_ms" <= $1::bigint
    #|  ORDER BY a."lease_until_ms" ASC NULLS FIRST, a."id" COLLATE "C" ASC NULLS FIRST
    #|  LIMIT $2::integer
    #|  FOR UPDATE SKIP LOCKED
    #|)
    #|UPDATE "_ExternalProcessAttempt_" AS a
    #|SET
    #|  "status" = CASE
    #|    WHEN a."idempotency_contract" = 'non_idempotent'
    #|      AND a."dispatch_started_at_ms" IS NOT NULL
    #|      THEN 'awaiting_reconciliation'
    #|    WHEN a."attempts" >= a."max_attempts"
    #|      THEN 'dead_letter'
    #|    ELSE 'pending'
    #|  END,
    #|  "next_attempt_at_ms" = CASE
    #|    WHEN a."idempotency_contract" = 'non_idempotent'
    #|      AND a."dispatch_started_at_ms" IS NOT NULL
    #|      THEN a."next_attempt_at_ms"
    #|    WHEN a."attempts" >= a."max_attempts"
    #|      THEN a."next_attempt_at_ms"
    #|    ELSE $1::bigint
    #|  END,
    #|  "dispatch_started_at_ms" = CASE
    #|    WHEN a."idempotency_contract" = 'non_idempotent'
    #|      AND a."dispatch_started_at_ms" IS NOT NULL
    #|      THEN a."dispatch_started_at_ms"
    #|    WHEN a."attempts" >= a."max_attempts"
    #|      THEN a."dispatch_started_at_ms"
    #|    ELSE NULL
    #|  END,
    #|  "lease_owner" = NULL,
    #|  "lease_until_ms" = NULL,
    #|  "claim_lease_token" = NULL,
    #|  "last_error" = CASE
    #|    WHEN a."idempotency_contract" = 'non_idempotent'
    #|      AND a."dispatch_started_at_ms" IS NOT NULL
    #|      THEN COALESCE(a."last_error", 'in_flight_non_idempotent_lease_expired')
    #|    ELSE COALESCE(a."last_error", 'lease_expired')
    #|  END,
    #|  "updated_at_ms" = $1::bigint
    #|FROM "expired"
    #|WHERE a."id" = "expired"."id"
    #|RETURNING a."id", a."status", a."attempts", a."op_idempotency_key"
  SqlPlanOp::ExternalProcessReclaimExpiredLeases(sql~)
}

///|
/// Compiles the `O(1)` batched external process attempt failure SQL (`D-08.3`, `R-06`).
/// Respects `AdapterIdempotencyContract::NonIdempotent` when `dispatch_started_at_ms IS NOT NULL`
/// and `uncertain_remote_outcome = true` by transitioning deterministically to `'awaiting_reconciliation'`.
/// Bound params (5 total):
/// `$1::text[]` ids, `$2::text[]` errors, `$3::boolean[]` uncertain_remote_outcomes,
/// `$4::text` lease_owner, `$5::bigint` now_ms.
pub fn compile_external_process_fail_batch_op() -> SqlPlanOp {
  let sql =
    #|WITH "errs" AS (
    #|  SELECT u.id COLLATE "C" AS id, u.err AS err, u.uncertain AS uncertain
    #|  FROM UNNEST($1::text[], $2::text[], $3::boolean[]) AS u(id, err, uncertain)
    #|)
    #|UPDATE "_ExternalProcessAttempt_" AS a
    #|SET
    #|  "status" = CASE
    #|    WHEN a."idempotency_contract" = 'non_idempotent'
    #|      AND a."dispatch_started_at_ms" IS NOT NULL
    #|      AND "errs".uncertain
    #|      THEN 'awaiting_reconciliation'
    #|    WHEN a."attempts" >= a."max_attempts"
    #|      THEN 'dead_letter'
    #|    ELSE 'pending'
    #|  END,
    #|  "next_attempt_at_ms" = CASE
    #|    WHEN a."idempotency_contract" = 'non_idempotent'
    #|      AND a."dispatch_started_at_ms" IS NOT NULL
    #|      AND "errs".uncertain
    #|      THEN a."next_attempt_at_ms"
    #|    WHEN a."attempts" >= a."max_attempts"
    #|      THEN a."next_attempt_at_ms"
    #|    WHEN a."base_backoff_ms" <= 0 THEN $5::bigint
    #|    ELSE $5::bigint + LEAST(
    #|      a."max_backoff_ms"::numeric,
    #|      a."base_backoff_ms"::numeric * (1::bigint << LEAST(GREATEST(a."attempts" - 1, 0), 30))::numeric
    #|    )::bigint
    #|  END,
    #|  "dispatch_started_at_ms" = CASE
    #|    WHEN a."idempotency_contract" = 'non_idempotent'
    #|      AND a."dispatch_started_at_ms" IS NOT NULL
    #|      AND "errs".uncertain
    #|      THEN a."dispatch_started_at_ms"
    #|    WHEN a."attempts" >= a."max_attempts"
    #|      THEN a."dispatch_started_at_ms"
    #|    ELSE NULL
    #|  END,
    #|  "lease_owner" = NULL,
    #|  "lease_until_ms" = NULL,
    #|  "claim_lease_token" = NULL,
    #|  "last_error" = "errs".err,
    #|  "updated_at_ms" = $5::bigint
    #|FROM "errs"
    #|WHERE a."id" = "errs".id
    #|  AND a."id" = ANY($1::text[])
    #|  AND a."status" = 'processing'
    #|  AND a."lease_owner" = $4::text
    #|RETURNING a."id", a."status", a."attempts", a."next_attempt_at_ms"
  SqlPlanOp::ExternalProcessFailBatch(sql~)
}

///|
/// Compiles the `O(1)` atomic host-row + attempt-row lock & fence verification query for
/// `settle_external_process` (`D-08.3`, `0 Seq Scan` via host PK + `idx__ExternalProcessAttempt__host_fence`).
/// Bound params (4 total): `$1::text` host_id, `$2::text` process_name, `$3::text` host_entity, `$4::bigint` attempt_fence.
pub fn compile_external_process_settle_lock_check_op(
  ep : @ontology.ExternalProcessDecl,
  state_col~ : String? = None,
) -> SqlPlanOp {
  let tbl = quote_pg_ident(ep.host_entity)
  let fence_q = quote_pg_ident(ep_fence_col_name(ep.name))
  let state_expr = match state_col {
    Some(sc) => "h.\{quote_pg_ident(sc)}::text"
    None => "NULL::text"
  }
  let sql = "SELECT h.\"id\", h.\{fence_q}, \{state_expr} AS \"host_state\", a.\"id\" AS \"attempt_id\", a.\"status\", a.\"settled_outcome\", a.\"payload_json\", a.\"causal_root_key\", a.\"subject_id\" FROM \{tbl} AS h JOIN \"_ExternalProcessAttempt_\" AS a ON a.\"process_name\" = $2::text AND a.\"host_entity\" = $3::text AND a.\"host_id\" = h.\"id\" AND a.\"attempt_fence\" = $4::bigint WHERE h.\"id\" = $1::text FOR NO KEY UPDATE OF h FOR UPDATE OF a"
  SqlPlanOp::ExternalProcessSettleLockCheck(
    entity=ep.host_entity,
    process=ep.name,
    sql~,
  )
}
