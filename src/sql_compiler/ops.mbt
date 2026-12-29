///|
/// Closed algebraic data type of all physical PostgreSQL 18 SQL plan operations.
/// Every constructor is verified 1-to-1 bijective with `PlanOpTag` and
/// `all_sql_plan_op_variants_sample()` by `scripts/every-bound-is-needed.py`.
#derive(Eq, Debug)
pub(all) enum SqlPlanOp {
  AdvisorySccGate(gate_ids~ : ReadOnlyArray[Int64], sql~ : String)
  AdvisoryFairnessGate(bucket_key~ : Int64, exclusive~ : Bool, sql~ : String)
  OrderedLateralLock(
    entity~ : String,
    ref_col~ : String,
    for_share~ : Bool,
    sql~ : String,
  )
  SetBirthWithChange(entity~ : String, sql~ : String)
  SetUpdateWithChange(entity~ : String, sql~ : String)
  SetDeleteWithChange(entity~ : String, sql~ : String)
  CrossTableWarSiblingCte(entities~ : ReadOnlyArray[String], sql~ : String)
  FoldReadLocked(entity~ : String, sql~ : String)
  FoldWriteBackWithChange(entity~ : String, sql~ : String)
  FoldStageUpsert(entity~ : String, sql~ : String)
  MixedFoldSetSinglePublish(entity~ : String, sql~ : String)
  IvmCountSumDelta(
    host_entity~ : String,
    derived_col~ : String,
    source_entity~ : String,
    child_fk_col~ : String,
    parent_ref_col~ : String,
    sql~ : String,
  )
  IvmSameRowScalarRefresh(
    entity~ : String,
    derived_cols~ : ReadOnlyArray[String],
    sql~ : String,
  )
  IvmLookupTargetAnchor(
    host_entity~ : String,
    child_fk_col~ : String,
    target_entity~ : String,
    parent_ref_col~ : String,
    sql~ : String,
  )
  IvmLookupRefresh(
    host_entity~ : String,
    derived_col~ : String,
    target_entity~ : String,
    child_fk_col~ : String,
    parent_ref_col~ : String,
    sql~ : String,
  )
  IvmLookupReverseRefresh(
    host_entity~ : String,
    derived_col~ : String,
    target_entity~ : String,
    child_fk_col~ : String,
    parent_ref_col~ : String,
    sql~ : String,
  )
  IvmKeyedProjectionMerge(host_entity~ : String, sql~ : String)
  IvmKeyedProjectionDeleteZero(host_entity~ : String, sql~ : String)
  GroupAnchorUpsert(sql~ : String)
  IvmExtremumRefresh(
    host_entity~ : String,
    derived_col~ : String,
    source_entity~ : String,
    kind~ : @ontology.ExtremumKind,
    sql~ : String,
  )
  LayerEndGateCheck(
    entity~ : String,
    entered_state~ : String,
    refusal_code~ : String,
    decl_ordinal~ : Int32,
    sql~ : String,
  )
  RecordReachedCause(sql~ : String)
  CleanupDispatchReached(sql~ : String)
  EnforceDeferredConstraints(sql~ : String)
  ReadQuerySelect(query~ : String, entity~ : String, sql~ : String)
  ReadQuerySeekCursor(
    query~ : String,
    entity~ : String,
    null_mask~ : String,
    sql~ : String,
  )
  ReadQueryGroupBy(query~ : String, entity~ : String, sql~ : String)
  ReadQueryNearestExact(
    query~ : String,
    entity~ : String,
    metric~ : @ontology.VectorMetric,
    sql~ : String,
  )
  ReadQueryNearestHnsw(
    query~ : String,
    entity~ : String,
    metric~ : @ontology.VectorMetric,
    sql~ : String,
  )
  OutboxEnqueueBatch(sql~ : String)
  OutboxClaimBatch(sql~ : String)
  OutboxAckBatch(sql~ : String)
  OutboxFailBatch(sql~ : String)
  OutboxReclaimExpiredLeases(sql~ : String)
  TimerRearmBatch(entity~ : String, timer~ : String, sql~ : String)
  TimerScanDue(entity~ : String, timer~ : String, sql~ : String)
  TimerFenceLockCheck(entity~ : String, timer~ : String, sql~ : String)
  CausalRootAnchorUpsert(sql~ : String)
  ExternalReceiptIngest(sql~ : String)
  ExternalReceiptArbitrateHead(sql~ : String)
  ExternalReceiptMarkStatus(sql~ : String)
  CausalRootBlockingReceiptCheck(sql~ : String)
  CausalRootEarliestDueTimer(root_entity~ : String, sql~ : String)
  ExternalProcessBumpFenceBatch(
    entity~ : String,
    process~ : String,
    sql~ : String,
  )
  ExternalProcessEnqueueBatch(sql~ : String)
  ExternalProcessClaimBatch(sql~ : String)
  ExternalProcessReconcileClaim(sql~ : String)
  ExternalProcessMarkDispatched(sql~ : String)
  ExternalProcessReclaimExpiredLeases(sql~ : String)
  ExternalProcessFailBatch(sql~ : String)
  ExternalProcessSettleLockCheck(
    entity~ : String,
    process~ : String,
    sql~ : String,
  )
  IdempotencyLookup(sql~ : String)
  IdempotencyRecord(sql~ : String)
  SubjectTombstoneLock(entity~ : String, sql~ : String)
  SubjectEraseTable(entity~ : String, sql~ : String)
  SubjectErasedGuardCheck(entity~ : String, sql~ : String)
}

///|
/// Exhaustive 1-to-1 tag enum paired with `SqlPlanOp`.
#derive(Eq, Hash, Compare, Debug)
pub(all) enum PlanOpTag {
  AdvisorySccGateTag
  AdvisoryFairnessGateTag
  OrderedLateralLockTag
  SetBirthWithChangeTag
  SetUpdateWithChangeTag
  SetDeleteWithChangeTag
  CrossTableWarSiblingCteTag
  FoldReadLockedTag
  FoldWriteBackWithChangeTag
  FoldStageUpsertTag
  MixedFoldSetSinglePublishTag
  IvmCountSumDeltaTag
  IvmSameRowScalarRefreshTag
  IvmLookupTargetAnchorTag
  IvmLookupRefreshTag
  IvmLookupReverseRefreshTag
  IvmKeyedProjectionMergeTag
  IvmKeyedProjectionDeleteZeroTag
  GroupAnchorUpsertTag
  IvmExtremumRefreshTag
  LayerEndGateCheckTag
  RecordReachedCauseTag
  CleanupDispatchReachedTag
  EnforceDeferredConstraintsTag
  ReadQuerySelectTag
  ReadQuerySeekCursorTag
  ReadQueryGroupByTag
  ReadQueryNearestExactTag
  ReadQueryNearestHnswTag
  OutboxEnqueueBatchTag
  OutboxClaimBatchTag
  OutboxAckBatchTag
  OutboxFailBatchTag
  OutboxReclaimExpiredLeasesTag
  TimerRearmBatchTag
  TimerScanDueTag
  TimerFenceLockCheckTag
  CausalRootAnchorUpsertTag
  ExternalReceiptIngestTag
  ExternalReceiptArbitrateHeadTag
  ExternalReceiptMarkStatusTag
  CausalRootBlockingReceiptCheckTag
  CausalRootEarliestDueTimerTag
  ExternalProcessBumpFenceBatchTag
  ExternalProcessEnqueueBatchTag
  ExternalProcessClaimBatchTag
  ExternalProcessReconcileClaimTag
  ExternalProcessMarkDispatchedTag
  ExternalProcessReclaimExpiredLeasesTag
  ExternalProcessFailBatchTag
  ExternalProcessSettleLockCheckTag
  IdempotencyLookupTag
  IdempotencyRecordTag
  SubjectTombstoneLockTag
  SubjectEraseTableTag
  SubjectErasedGuardCheckTag
}

///|
/// Strict injective classifier from `SqlPlanOp` to `PlanOpTag` (zero wildcard arms).
pub fn SqlPlanOp::op_tag(self : SqlPlanOp) -> PlanOpTag {
  match self {
    SqlPlanOp::AdvisorySccGate(..) => PlanOpTag::AdvisorySccGateTag
    SqlPlanOp::AdvisoryFairnessGate(..) => PlanOpTag::AdvisoryFairnessGateTag
    SqlPlanOp::OrderedLateralLock(..) => PlanOpTag::OrderedLateralLockTag
    SqlPlanOp::SetBirthWithChange(..) => PlanOpTag::SetBirthWithChangeTag
    SqlPlanOp::SetUpdateWithChange(..) => PlanOpTag::SetUpdateWithChangeTag
    SqlPlanOp::SetDeleteWithChange(..) => PlanOpTag::SetDeleteWithChangeTag
    SqlPlanOp::CrossTableWarSiblingCte(..) =>
      PlanOpTag::CrossTableWarSiblingCteTag
    SqlPlanOp::FoldReadLocked(..) => PlanOpTag::FoldReadLockedTag
    SqlPlanOp::FoldWriteBackWithChange(..) =>
      PlanOpTag::FoldWriteBackWithChangeTag
    SqlPlanOp::FoldStageUpsert(..) => PlanOpTag::FoldStageUpsertTag
    SqlPlanOp::MixedFoldSetSinglePublish(..) =>
      PlanOpTag::MixedFoldSetSinglePublishTag
    SqlPlanOp::IvmCountSumDelta(..) => PlanOpTag::IvmCountSumDeltaTag
    SqlPlanOp::IvmSameRowScalarRefresh(..) =>
      PlanOpTag::IvmSameRowScalarRefreshTag
    SqlPlanOp::IvmLookupTargetAnchor(..) => PlanOpTag::IvmLookupTargetAnchorTag
    SqlPlanOp::IvmLookupRefresh(..) => PlanOpTag::IvmLookupRefreshTag
    SqlPlanOp::IvmLookupReverseRefresh(..) =>
      PlanOpTag::IvmLookupReverseRefreshTag
    SqlPlanOp::IvmKeyedProjectionMerge(..) =>
      PlanOpTag::IvmKeyedProjectionMergeTag
    SqlPlanOp::IvmKeyedProjectionDeleteZero(..) =>
      PlanOpTag::IvmKeyedProjectionDeleteZeroTag
    SqlPlanOp::GroupAnchorUpsert(..) => PlanOpTag::GroupAnchorUpsertTag
    SqlPlanOp::IvmExtremumRefresh(..) => PlanOpTag::IvmExtremumRefreshTag
    SqlPlanOp::LayerEndGateCheck(..) => PlanOpTag::LayerEndGateCheckTag
    SqlPlanOp::RecordReachedCause(..) => PlanOpTag::RecordReachedCauseTag
    SqlPlanOp::CleanupDispatchReached(..) =>
      PlanOpTag::CleanupDispatchReachedTag
    SqlPlanOp::EnforceDeferredConstraints(..) =>
      PlanOpTag::EnforceDeferredConstraintsTag
    SqlPlanOp::ReadQuerySelect(..) => PlanOpTag::ReadQuerySelectTag
    SqlPlanOp::ReadQuerySeekCursor(..) => PlanOpTag::ReadQuerySeekCursorTag
    SqlPlanOp::ReadQueryGroupBy(..) => PlanOpTag::ReadQueryGroupByTag
    SqlPlanOp::ReadQueryNearestExact(..) => PlanOpTag::ReadQueryNearestExactTag
    SqlPlanOp::ReadQueryNearestHnsw(..) => PlanOpTag::ReadQueryNearestHnswTag
    SqlPlanOp::OutboxEnqueueBatch(..) => PlanOpTag::OutboxEnqueueBatchTag
    SqlPlanOp::OutboxClaimBatch(..) => PlanOpTag::OutboxClaimBatchTag
    SqlPlanOp::OutboxAckBatch(..) => PlanOpTag::OutboxAckBatchTag
    SqlPlanOp::OutboxFailBatch(..) => PlanOpTag::OutboxFailBatchTag
    SqlPlanOp::OutboxReclaimExpiredLeases(..) =>
      PlanOpTag::OutboxReclaimExpiredLeasesTag
    SqlPlanOp::TimerRearmBatch(..) => PlanOpTag::TimerRearmBatchTag
    SqlPlanOp::TimerScanDue(..) => PlanOpTag::TimerScanDueTag
    SqlPlanOp::TimerFenceLockCheck(..) => PlanOpTag::TimerFenceLockCheckTag
    SqlPlanOp::CausalRootAnchorUpsert(..) =>
      PlanOpTag::CausalRootAnchorUpsertTag
    SqlPlanOp::ExternalReceiptIngest(..) => PlanOpTag::ExternalReceiptIngestTag
    SqlPlanOp::ExternalReceiptArbitrateHead(..) =>
      PlanOpTag::ExternalReceiptArbitrateHeadTag
    SqlPlanOp::ExternalReceiptMarkStatus(..) =>
      PlanOpTag::ExternalReceiptMarkStatusTag
    SqlPlanOp::CausalRootBlockingReceiptCheck(..) =>
      PlanOpTag::CausalRootBlockingReceiptCheckTag
    SqlPlanOp::CausalRootEarliestDueTimer(..) =>
      PlanOpTag::CausalRootEarliestDueTimerTag
    SqlPlanOp::ExternalProcessBumpFenceBatch(..) =>
      PlanOpTag::ExternalProcessBumpFenceBatchTag
    SqlPlanOp::ExternalProcessEnqueueBatch(..) =>
      PlanOpTag::ExternalProcessEnqueueBatchTag
    SqlPlanOp::ExternalProcessClaimBatch(..) =>
      PlanOpTag::ExternalProcessClaimBatchTag
    SqlPlanOp::ExternalProcessReconcileClaim(..) =>
      PlanOpTag::ExternalProcessReconcileClaimTag
    SqlPlanOp::ExternalProcessMarkDispatched(..) =>
      PlanOpTag::ExternalProcessMarkDispatchedTag
    SqlPlanOp::ExternalProcessReclaimExpiredLeases(..) =>
      PlanOpTag::ExternalProcessReclaimExpiredLeasesTag
    SqlPlanOp::ExternalProcessFailBatch(..) =>
      PlanOpTag::ExternalProcessFailBatchTag
    SqlPlanOp::ExternalProcessSettleLockCheck(..) =>
      PlanOpTag::ExternalProcessSettleLockCheckTag
    SqlPlanOp::IdempotencyLookup(..) => PlanOpTag::IdempotencyLookupTag
    SqlPlanOp::IdempotencyRecord(..) => PlanOpTag::IdempotencyRecordTag
    SqlPlanOp::SubjectTombstoneLock(..) => PlanOpTag::SubjectTombstoneLockTag
    SqlPlanOp::SubjectEraseTable(..) => PlanOpTag::SubjectEraseTableTag
    SqlPlanOp::SubjectErasedGuardCheck(..) =>
      PlanOpTag::SubjectErasedGuardCheckTag
  }
}

///|
/// Returns one sample instance of every constructor of `SqlPlanOp` for 1-to-1 bijection verification.
pub fn all_sql_plan_op_variants_sample() -> ReadOnlyArray[SqlPlanOp] {
  ReadOnlyArray::from_array([
    SqlPlanOp::AdvisorySccGate(
      gate_ids=ReadOnlyArray::from_array([10001L]),
      sql="SELECT pg_advisory_xact_lock(k.g) FROM (SELECT u.g FROM UNNEST($1::bigint[]) AS u(g) GROUP BY u.g ORDER BY u.g ASC) AS k",
    ),
    SqlPlanOp::AdvisoryFairnessGate(
      bucket_key=1L,
      exclusive=true,
      sql="SELECT pg_advisory_xact_lock($1::bigint)",
    ),
    SqlPlanOp::OrderedLateralLock(
      entity="sample",
      ref_col="id",
      for_share=false,
      sql="SELECT l.\"id\" FROM (SELECT u.k COLLATE \"C\" AS k FROM UNNEST($1::text[]) AS u(k) GROUP BY u.k COLLATE \"C\" ORDER BY u.k COLLATE \"C\" ASC) AS keys CROSS JOIN LATERAL (SELECT \"id\" FROM \"sample\" WHERE \"id\" = keys.k ORDER BY \"id\" COLLATE \"C\" ASC FOR NO KEY UPDATE) AS l",
    ),
    SqlPlanOp::SetBirthWithChange(
      entity="sample",
      sql="WITH ins AS (INSERT INTO \"sample\" (\"id\") VALUES ($1::text) RETURNING \"id\" AS _row_id) SELECT _row_id FROM ins",
    ),
    SqlPlanOp::SetUpdateWithChange(
      entity="sample",
      sql="WITH upd AS (UPDATE \"sample\" AS t SET \"_version\" = t.\"_version\" + 1 WHERE t.\"id\" = ANY($1::text[]) RETURNING OLD.\"id\" AS _row_id) SELECT _row_id FROM upd",
    ),
    SqlPlanOp::SetDeleteWithChange(
      entity="sample",
      sql="WITH del AS (DELETE FROM \"sample\" AS t WHERE t.\"id\" = ANY($1::text[]) RETURNING OLD.\"id\" AS _row_id, OLD.\"_version\" AS _new_ver) SELECT _row_id, _new_ver FROM del",
    ),
    SqlPlanOp::CrossTableWarSiblingCte(
      entities=ReadOnlyArray::from_array(["a", "b"]),
      sql="WITH upd_0 AS (UPDATE \"a\" SET \"_version\" = \"_version\" + 1 RETURNING OLD.\"id\"), upd_1 AS (UPDATE \"b\" SET \"_version\" = \"_version\" + 1 RETURNING OLD.\"id\") SELECT 1",
    ),
    SqlPlanOp::FoldReadLocked(
      entity="sample",
      sql="SELECT * FROM \"sample\" ORDER BY \"id\" COLLATE \"C\" ASC FOR NO KEY UPDATE",
    ),
    SqlPlanOp::FoldWriteBackWithChange(
      entity="sample",
      sql="WITH upd AS (UPDATE \"sample\" AS t SET \"_version\" = t.\"_version\" + 1 WHERE t.\"id\" = ANY($1::text[]) RETURNING OLD.\"id\" AS _row_id) SELECT _row_id FROM upd",
    ),
    SqlPlanOp::FoldStageUpsert(
      entity="sample",
      sql="INSERT INTO \"_FoldStage_sample\" (\"tx_id\", \"row_id\", \"is_born\") SELECT $1::bigint, v.row_id, v.is_born FROM UNNEST($2::text[], $3::boolean[]) AS v(row_id, is_born) ON CONFLICT (\"tx_id\", \"row_id\") DO UPDATE SET \"is_born\" = EXCLUDED.\"is_born\"",
    ),
    SqlPlanOp::MixedFoldSetSinglePublish(
      entity="sample",
      sql="WITH clean_stage AS (DELETE FROM \"_FoldStage_sample\" WHERE \"tx_id\" = $1::bigint) SELECT 1",
    ),
    SqlPlanOp::IvmCountSumDelta(
      host_entity="parent",
      derived_col="taken",
      source_entity="child",
      child_fk_col="parent_id",
      parent_ref_col="id",
      sql="UPDATE \"parent\" AS h SET \"taken\" = \"taken\" + d.delta FROM UNNEST($1::text[], $2::bigint[]) AS d(ref_k, delta) WHERE h.\"id\" = d.ref_k AND h.\"id\" = ANY($1::text[])",
    ),
    SqlPlanOp::IvmSameRowScalarRefresh(
      entity="sample",
      derived_cols=ReadOnlyArray::from_array(["avail"]),
      sql="UPDATE \"sample\" AS t SET \"avail\" = t.\"bal\" - 10 WHERE t.\"id\" = ANY($1::text[])",
    ),
    SqlPlanOp::IvmLookupTargetAnchor(
      host_entity="emp",
      child_fk_col="mgr_id",
      target_entity="emp",
      parent_ref_col="id",
      sql="WITH ptr_vals AS (SELECT DISTINCT h.\"mgr_id\" AS _ref FROM \"emp\" AS h WHERE h.\"id\" = ANY($1::text[]) AND h.\"mgr_id\" IS NOT NULL), locked_t AS (SELECT t.\"id\" FROM \"emp\" AS t WHERE t.\"id\" = ANY(ARRAY(SELECT _ref FROM ptr_vals)) ORDER BY t.\"id\" COLLATE \"C\" ASC FOR NO KEY UPDATE OF t) UPDATE \"emp\" AS t SET \"_version\" = t.\"_version\" + 1 FROM locked_t WHERE t.\"id\" = locked_t.\"id\" AND t.\"id\" = ANY(ARRAY(SELECT \"id\" FROM locked_t)) RETURNING t.\"id\" AS _row_id, t.\"_version\" AS _new_ver",
    ),
    SqlPlanOp::IvmLookupRefresh(
      host_entity="emp",
      derived_col="mgr_name",
      target_entity="emp",
      child_fk_col="mgr_id",
      parent_ref_col="id",
      sql="WITH h_rows AS (SELECT h.\"id\" AS host_id, h.\"mgr_id\" AS _ref FROM \"emp\" AS h WHERE h.\"id\" = ANY($1::text[]) ORDER BY h.\"id\" COLLATE \"C\" ASC FOR NO KEY UPDATE OF h), locked AS (SELECT hr.host_id, t_match.new_val FROM h_rows AS hr LEFT JOIN LATERAL (SELECT t.\"name\" AS new_val FROM \"emp\" AS t WHERE t.\"id\" = hr._ref LIMIT 1) AS t_match ON TRUE) UPDATE \"emp\" AS host SET \"mgr_name\" = locked.new_val FROM locked WHERE host.\"id\" = locked.host_id AND host.\"id\" = ANY(ARRAY(SELECT host_id FROM locked))",
    ),
    SqlPlanOp::IvmLookupReverseRefresh(
      host_entity="emp",
      derived_col="mgr_name",
      target_entity="emp",
      child_fk_col="mgr_id",
      parent_ref_col="id",
      sql="WITH t_rows AS (SELECT t.\"id\" AS _ref, t.\"name\" AS _val FROM \"emp\" AS t WHERE t.\"id\" = ANY($1::text[])), locked AS (SELECT h.\"id\" AS host_id, tr._val AS new_val FROM t_rows AS tr JOIN \"emp\" AS h ON h.\"mgr_id\" = tr._ref WHERE h.\"mgr_id\" = ANY(ARRAY(SELECT _ref FROM t_rows)) ORDER BY h.\"id\" COLLATE \"C\" ASC FOR NO KEY UPDATE OF h) UPDATE \"emp\" AS host SET \"_version\" = host.\"_version\" + 1, \"mgr_name\" = locked.new_val FROM locked WHERE host.\"id\" = locked.host_id AND host.\"id\" = ANY(ARRAY(SELECT host_id FROM locked)) RETURNING host.\"id\" AS _row_id, host.\"_version\" AS _new_ver",
    ),
    SqlPlanOp::IvmKeyedProjectionMerge(
      host_entity="proj",
      sql="WITH delta_rows AS (SELECT u.kp_id COLLATE \"C\" AS kp_id, u.k0 COLLATE \"C\" AS k0, u.net_mult, u.d0 FROM UNNEST($1::text[], $2::text[], $3::bigint[], $4::bigint[]) AS u(kp_id, k0, net_mult, d0) ORDER BY u.kp_id COLLATE \"C\" ASC), upserted AS (INSERT INTO \"proj\" (\"id\", \"sku\", \"_kp_multiplicity\", \"cnt\") SELECT d.kp_id, d.k0, d.net_mult, d.d0 FROM delta_rows AS d LEFT JOIN LATERAL (SELECT _p.\"id\" AS _ex_id FROM \"proj\" AS _p WHERE _p.\"sku\" = d.k0 LIMIT 1) AS _chk ON TRUE WHERE d.net_mult > 0 OR _chk._ex_id IS NOT NULL ON CONFLICT (\"sku\") DO UPDATE SET \"_version\" = \"proj\".\"_version\" + 1, \"_kp_multiplicity\" = \"proj\".\"_kp_multiplicity\" + EXCLUDED.\"_kp_multiplicity\", \"cnt\" = COALESCE(\"proj\".\"cnt\", 0) + EXCLUDED.\"cnt\" RETURNING \"id\" AS _row_id, \"_version\" AS _new_ver, \"_kp_multiplicity\" AS _kp_mult, (OLD.\"id\" IS NULL) AS _is_born) SELECT _row_id, _new_ver, _kp_mult, _is_born FROM upserted ORDER BY _row_id COLLATE \"C\" ASC",
    ),
    SqlPlanOp::IvmKeyedProjectionDeleteZero(
      host_entity="proj",
      sql="DELETE FROM \"proj\" WHERE \"id\" = ANY($1::text[]) AND \"_kp_multiplicity\" <= 0 RETURNING \"id\"",
    ),
    SqlPlanOp::GroupAnchorUpsert(
      sql="INSERT INTO \"_GroupAnchor_\" (\"agg_id\", \"group_key_hash\", \"_version\") SELECT u.agg_id COLLATE \"C\", u.group_key_hash COLLATE \"C\", 1 FROM UNNEST($1::text[], $2::text[]) AS u(agg_id, group_key_hash) GROUP BY u.agg_id COLLATE \"C\", u.group_key_hash COLLATE \"C\" ORDER BY u.agg_id COLLATE \"C\" ASC, u.group_key_hash COLLATE \"C\" ASC ON CONFLICT (\"agg_id\", \"group_key_hash\") DO UPDATE SET \"_version\" = \"_GroupAnchor_\".\"_version\" + 1",
    ),
    SqlPlanOp::IvmExtremumRefresh(
      host_entity="parent",
      derived_col="latest_val",
      source_entity="child",
      kind=@ontology.ExtremumKind::Latest,
      sql="WITH locked_hosts AS (SELECT h.\"id\" AS _hid, h.\"id\" AS _k0 FROM (SELECT u.k0 COLLATE \"C\" AS k0 FROM UNNEST($1::text[]) AS u(k0) GROUP BY u.k0 COLLATE \"C\" ORDER BY u.k0 COLLATE \"C\" ASC) AS keys CROSS JOIN LATERAL (SELECT \"id\" FROM \"parent\" WHERE \"id\" = keys.k0 ORDER BY \"id\" COLLATE \"C\" ASC FOR NO KEY UPDATE) AS h), recomputed AS (SELECT lh._hid, top_row._val FROM locked_hosts AS lh LEFT JOIN LATERAL (SELECT s.\"val\" AS _val FROM \"child\" AS s WHERE s.\"parent_id\" = lh._k0 ORDER BY s.\"ts\" DESC NULLS LAST, s.\"id\" COLLATE \"C\" ASC LIMIT 1) AS top_row ON TRUE) UPDATE \"parent\" AS h SET \"_version\" = h.\"_version\" + 1, \"latest_val\" = rec._val FROM recomputed AS rec WHERE h.\"id\" = rec._hid AND h.\"id\" = ANY(ARRAY(SELECT _hid FROM locked_hosts)) RETURNING h.\"id\" AS _row_id, h.\"_version\" AS _new_ver",
    ),
    SqlPlanOp::LayerEndGateCheck(
      entity="order",
      entered_state="settled",
      refusal_code="UNDERFUNDED",
      decl_ordinal=0,
      sql="SELECT t.\"id\" FROM \"order\" AS t WHERE t.\"id\" = ANY($1::text[]) AND (t.\"paid_sum\" >= t.\"price\") IS NOT TRUE ORDER BY t.\"id\" COLLATE \"C\" ASC LIMIT 1",
    ),
    SqlPlanOp::RecordReachedCause(
      sql="INSERT INTO \"_DispatchReached_\" (\"tx_id\", \"transition_name\", \"entity\", \"row_id\", \"target_state\") VALUES ($1::bigint, $2::text, $3::text, $4::text, $5::text) ON CONFLICT DO NOTHING",
    ),
    SqlPlanOp::CleanupDispatchReached(
      sql="DELETE FROM \"_DispatchReached_\" WHERE \"tx_id\" = $1::bigint",
    ),
    SqlPlanOp::EnforceDeferredConstraints(sql="SET CONSTRAINTS ALL IMMEDIATE"),
    SqlPlanOp::ReadQuerySelect(
      query="sample_q",
      entity="sample",
      sql="WITH \"_base\" AS (SELECT t.\"id\" AS \"id\" FROM \"sample\" AS t WHERE TRUE) SELECT \"id\" FROM \"_base\" ORDER BY \"id\" COLLATE \"C\" ASC",
    ),
    SqlPlanOp::ReadQuerySeekCursor(
      query="sample_q",
      entity="sample",
      null_mask="0",
      sql="WITH \"_seek\" AS ((SELECT t.\"id\" AS \"id\", t.\"score\" AS \"_cur_0\", t.\"id\" AS \"_cur_id\" FROM \"sample\" AS t WHERE (t.\"score\" > $1::bigint) ORDER BY t.\"score\" ASC NULLS FIRST, t.\"id\" COLLATE \"C\" ASC LIMIT $2::integer) UNION ALL (SELECT t.\"id\" AS \"id\", t.\"score\" AS \"_cur_0\", t.\"id\" AS \"_cur_id\" FROM \"sample\" AS t WHERE (t.\"score\" = $1::bigint AND t.\"id\" COLLATE \"C\" > $3::text) ORDER BY t.\"score\" ASC NULLS FIRST, t.\"id\" COLLATE \"C\" ASC LIMIT $2::integer)) SELECT \"id\", \"_cur_0\", \"_cur_id\" FROM \"_seek\" ORDER BY \"_cur_0\" ASC NULLS FIRST, \"_cur_id\" COLLATE \"C\" ASC LIMIT $2::integer",
    ),
    SqlPlanOp::ReadQueryGroupBy(
      query="sample_grp",
      entity="sample",
      sql="WITH \"_grp\" AS (SELECT t.\"dept\" AS \"dept\", COUNT(*) AS \"_a0\" FROM \"sample\" AS t WHERE TRUE GROUP BY t.\"dept\") SELECT \"_grp\".\"dept\" AS \"dept\", \"_grp\".\"_a0\" AS \"cnt\" FROM \"_grp\" ORDER BY \"_grp\".\"dept\" COLLATE \"C\" ASC NULLS FIRST",
    ),
    SqlPlanOp::ReadQueryNearestExact(
      query="sample_near_exact",
      entity="sample",
      metric=@ontology.VectorMetric::Cosine,
      sql="WITH \"auth_rows\" AS MATERIALIZED (SELECT t.\"id\" AS \"_row_id\", t.\"id\" AS \"id\", t.\"emb\" AS \"_vec\" FROM \"sample\" AS t WHERE t.\"tenant_id\" = $1::text AND t.\"emb\" IS NOT NULL) SELECT \"id\", (\"_vec\" <=> $2::vector) AS \"_dist\" FROM \"auth_rows\" ORDER BY (\"_vec\" <=> $2::vector) ASC, \"_row_id\" COLLATE \"C\" ASC LIMIT $3::integer",
    ),
    SqlPlanOp::ReadQueryNearestHnsw(
      query="sample_near_hnsw",
      entity="sample",
      metric=@ontology.VectorMetric::L2,
      sql="WITH \"_ann\" AS (SELECT t.\"id\" AS \"_row_id\", t.\"id\" AS \"id\", (t.\"emb\" <-> $1::vector) AS \"_dist\" FROM \"sample\" AS t WHERE TRUE ORDER BY t.\"emb\" <-> $1::vector ASC LIMIT $2::integer) SELECT \"id\", \"_dist\" FROM \"_ann\" ORDER BY \"_dist\" ASC, \"_row_id\" COLLATE \"C\" ASC LIMIT $3::integer",
    ),
    SqlPlanOp::OutboxEnqueueBatch(
      sql="INSERT INTO \"_Outbox_\" (\"tx_id\", \"outbox_name\", \"topic\", \"source_entity\", \"source_row_id\", \"event_kind\", \"payload_json\", \"dedup_key\", \"subject_id\", \"status\", \"attempts\", \"max_attempts\", \"base_backoff_ms\", \"max_backoff_ms\", \"next_attempt_at_ms\", \"created_at_ms\", \"updated_at_ms\") SELECT $1::bigint, u.outbox_name, u.topic, u.source_entity, u.source_row_id, u.event_kind, u.payload_json, u.dedup_key, u.subject_id, 'pending', 0, u.max_attempts, u.base_backoff_ms, u.max_backoff_ms, $13::bigint, $13::bigint, $13::bigint FROM UNNEST($2::text[], $3::text[], $4::text[], $5::text[], $6::text[], $7::text[], $8::text[], $9::text[], $10::integer[], $11::bigint[], $12::bigint[]) AS u(outbox_name, topic, source_entity, source_row_id, event_kind, payload_json, dedup_key, subject_id, max_attempts, base_backoff_ms, max_backoff_ms) ON CONFLICT (\"topic\", \"dedup_key\") WHERE \"dedup_key\" IS NOT NULL DO NOTHING",
    ),
    SqlPlanOp::OutboxClaimBatch(
      sql="WITH \"picked\" AS (SELECT o.\"id\" FROM \"_Outbox_\" AS o WHERE o.\"status\" = 'pending' AND o.\"topic\" = ANY($1::text[]) AND o.\"next_attempt_at_ms\" <= $2::bigint ORDER BY o.\"topic\" COLLATE \"C\" ASC NULLS FIRST, o.\"next_attempt_at_ms\" ASC NULLS FIRST, o.\"id\" COLLATE \"C\" ASC NULLS FIRST LIMIT $3::integer FOR UPDATE SKIP LOCKED) UPDATE \"_Outbox_\" AS target SET \"status\" = 'processing', \"attempts\" = target.\"attempts\" + 1, \"lease_owner\" = $4::text, \"lease_until_ms\" = $5::bigint, \"updated_at_ms\" = $2::bigint FROM \"picked\" WHERE target.\"id\" = \"picked\".\"id\" RETURNING target.\"id\"",
    ),
    SqlPlanOp::OutboxAckBatch(
      sql="UPDATE \"_Outbox_\" AS o SET \"status\" = 'acked', \"lease_owner\" = NULL, \"lease_until_ms\" = NULL, \"updated_at_ms\" = $3::bigint WHERE o.\"id\" = ANY($1::text[]) AND o.\"status\" = 'processing' AND o.\"lease_owner\" = $2::text RETURNING o.\"id\"",
    ),
    SqlPlanOp::OutboxFailBatch(
      sql="WITH \"errs\" AS (SELECT u.id COLLATE \"C\" AS id, u.err AS err FROM UNNEST($1::text[], $2::text[]) AS u(id, err)) UPDATE \"_Outbox_\" AS o SET \"status\" = CASE WHEN o.\"attempts\" >= o.\"max_attempts\" THEN 'dead_letter' ELSE 'pending' END, \"lease_owner\" = NULL, \"lease_until_ms\" = NULL, \"last_error\" = \"errs\".err, \"updated_at_ms\" = $4::bigint FROM \"errs\" WHERE o.\"id\" = \"errs\".id AND o.\"id\" = ANY($1::text[]) AND o.\"status\" = 'processing' AND o.\"lease_owner\" = $3::text RETURNING o.\"id\", o.\"status\", o.\"attempts\", o.\"next_attempt_at_ms\"",
    ),
    SqlPlanOp::OutboxReclaimExpiredLeases(
      sql="WITH \"expired\" AS (SELECT o.\"id\" FROM \"_Outbox_\" AS o WHERE o.\"status\" = 'processing' AND o.\"lease_until_ms\" <= $1::bigint ORDER BY o.\"lease_until_ms\" ASC NULLS FIRST, o.\"id\" COLLATE \"C\" ASC NULLS FIRST LIMIT $2::integer FOR UPDATE SKIP LOCKED) UPDATE \"_Outbox_\" AS o SET \"status\" = CASE WHEN o.\"attempts\" >= o.\"max_attempts\" THEN 'dead_letter' ELSE 'pending' END, \"lease_owner\" = NULL, \"lease_until_ms\" = NULL, \"updated_at_ms\" = $1::bigint FROM \"expired\" WHERE o.\"id\" = \"expired\".\"id\" RETURNING o.\"id\", o.\"status\", o.\"attempts\"",
    ),
    SqlPlanOp::TimerRearmBatch(
      entity="sample",
      timer="expire",
      sql="WITH \"arm\" AS (SELECT u.row_id COLLATE \"C\" AS row_id, u.due_val AS due_val FROM UNNEST($1::text[], $2::bigint[]) AS u(row_id, due_val)) UPDATE \"sample\" AS h SET \"due_at_ms\" = \"arm\".due_val, \"_timer_gen_expire\" = h.\"_timer_gen_expire\" + 1 FROM \"arm\" WHERE h.\"id\" = \"arm\".row_id AND h.\"id\" = ANY($1::text[]) RETURNING h.\"id\", h.\"due_at_ms\", h.\"_timer_gen_expire\"",
    ),
    SqlPlanOp::TimerScanDue(
      entity="sample",
      timer="expire",
      sql="SELECT h.\"id\", h.\"due_at_ms\", h.\"_timer_gen_expire\" FROM \"sample\" AS h WHERE h.\"due_at_ms\" IS NOT NULL AND h.\"due_at_ms\" <= $1::bigint ORDER BY h.\"due_at_ms\" ASC NULLS FIRST, h.\"id\" COLLATE \"C\" ASC NULLS FIRST LIMIT $2::integer",
    ),
    SqlPlanOp::TimerFenceLockCheck(
      entity="sample",
      timer="expire",
      sql="UPDATE \"sample\" AS h SET \"due_at_ms\" = NULL, \"_timer_gen_expire\" = h.\"_timer_gen_expire\" + 1 WHERE h.\"id\" = $1::text AND h.\"_timer_gen_expire\" = $2::bigint AND h.\"due_at_ms\" IS NOT NULL AND h.\"due_at_ms\" <= $3::bigint RETURNING h.\"id\", h.\"_timer_gen_expire\"",
    ),
    SqlPlanOp::CausalRootAnchorUpsert(
      sql="INSERT INTO \"_CausalRoot_\" (\"causal_root_key\", \"_version\") VALUES ($1::text, 1) ON CONFLICT (\"causal_root_key\") DO UPDATE SET \"_version\" = \"_CausalRoot_\".\"_version\" + 1",
    ),
    SqlPlanOp::ExternalReceiptIngest(
      sql="WITH \"existing\" AS (SELECT \"id\" FROM \"_ExternalReceipt_\" WHERE $6::text IS NOT NULL AND \"port_name\" = $1::text AND \"provider_receipt_id\" = $6::text LIMIT 1) SELECT \"id\" FROM \"existing\"",
    ),
    SqlPlanOp::ExternalReceiptArbitrateHead(
      sql="WITH \"target\" AS (SELECT r.\"id\" FROM \"_ExternalReceipt_\" AS r WHERE r.\"id\" = $1::text FOR UPDATE) SELECT \"id\" FROM \"target\"",
    ),
    SqlPlanOp::ExternalReceiptMarkStatus(
      sql="UPDATE \"_ExternalReceipt_\" SET \"status\" = $2::text, \"updated_at_ms\" = $3::bigint WHERE \"id\" = $1::text RETURNING \"id\"",
    ),
    SqlPlanOp::CausalRootBlockingReceiptCheck(
      sql="SELECT r.\"id\", r.\"received_at_ms\" FROM \"_ExternalReceipt_\" AS r WHERE r.\"causal_root_key\" = $1::text AND r.\"status\" = 'pending' AND r.\"received_at_ms\" <= $2::bigint ORDER BY r.\"received_at_ms\" ASC NULLS FIRST, r.\"receipt_seq\" ASC NULLS FIRST LIMIT 1",
    ),
    SqlPlanOp::CausalRootEarliestDueTimer(
      root_entity="sample",
      sql="SELECT h.\"due_at_ms\", 'sample'::text AS \"host_entity\", h.\"id\" AS \"host_id\", 'expire'::text AS \"timer_name\" FROM \"sample\" AS h WHERE h.\"id\" = $2::text AND h.\"due_at_ms\" IS NOT NULL AND h.\"due_at_ms\" <= $3::bigint ORDER BY h.\"due_at_ms\" ASC NULLS FIRST, h.\"id\" COLLATE \"C\" ASC NULLS FIRST LIMIT 1",
    ),
    SqlPlanOp::ExternalProcessBumpFenceBatch(
      entity="sample",
      process="charge",
      sql="UPDATE \"sample\" AS h SET \"_ep_fence_charge\" = h.\"_ep_fence_charge\" + 1 WHERE h.\"id\" = ANY($1::text[]) RETURNING h.\"id\", h.\"_ep_fence_charge\"",
    ),
    SqlPlanOp::ExternalProcessEnqueueBatch(
      sql="INSERT INTO \"_ExternalProcessAttempt_\" (\"tx_id\", \"process_name\", \"host_entity\", \"host_id\", \"attempt_fence\", \"op_idempotency_key\", \"idempotency_contract\", \"payload_json\", \"next_attempt_at_ms\", \"created_at_ms\", \"updated_at_ms\") SELECT $1::bigint, u.p, u.he, u.hid, u.f, u.k, u.c, u.pl, $12::bigint, $12::bigint, $12::bigint FROM UNNEST($2::text[], $3::text[], $4::text[], $5::bigint[], $6::text[], $7::text[], $8::text[]) AS u(p, he, hid, f, k, c, pl) ON CONFLICT (\"op_idempotency_key\") DO NOTHING RETURNING \"id\", \"op_idempotency_key\"",
    ),
    SqlPlanOp::ExternalProcessClaimBatch(
      sql="WITH \"picked\" AS (SELECT a.\"id\" FROM \"_ExternalProcessAttempt_\" AS a WHERE a.\"status\" = 'pending' AND a.\"process_name\" = ANY($1::text[]) AND a.\"next_attempt_at_ms\" <= $2::bigint ORDER BY a.\"process_name\" COLLATE \"C\" ASC NULLS FIRST, a.\"next_attempt_at_ms\" ASC NULLS FIRST, a.\"id\" COLLATE \"C\" ASC NULLS FIRST LIMIT $3::integer FOR UPDATE SKIP LOCKED) UPDATE \"_ExternalProcessAttempt_\" AS target SET \"status\" = 'processing', \"attempts\" = target.\"attempts\" + 1, \"claim_lease_token\" = $4::text, \"lease_owner\" = $5::text, \"lease_until_ms\" = $6::bigint, \"updated_at_ms\" = $2::bigint FROM \"picked\" WHERE target.\"id\" = \"picked\".\"id\" RETURNING target.\"id\"",
    ),
    SqlPlanOp::ExternalProcessReconcileClaim(
      sql="SELECT a.\"id\" FROM \"_ExternalProcessAttempt_\" AS a WHERE a.\"claim_lease_token\" = $1::text ORDER BY a.\"id\" COLLATE \"C\" ASC",
    ),
    SqlPlanOp::ExternalProcessMarkDispatched(
      sql="UPDATE \"_ExternalProcessAttempt_\" SET \"dispatch_started_at_ms\" = COALESCE(\"dispatch_started_at_ms\", $3::bigint), \"updated_at_ms\" = $3::bigint WHERE \"id\" = ANY($1::text[]) AND \"status\" = 'processing' AND \"lease_owner\" = $2::text RETURNING \"id\", \"dispatch_started_at_ms\"",
    ),
    SqlPlanOp::ExternalProcessReclaimExpiredLeases(
      sql="WITH \"expired\" AS (SELECT a.\"id\" FROM \"_ExternalProcessAttempt_\" AS a WHERE a.\"status\" = 'processing' AND a.\"lease_until_ms\" <= $1::bigint ORDER BY a.\"lease_until_ms\" ASC NULLS FIRST, a.\"id\" COLLATE \"C\" ASC NULLS FIRST LIMIT $2::integer FOR UPDATE SKIP LOCKED) UPDATE \"_ExternalProcessAttempt_\" AS a SET \"status\" = CASE WHEN a.\"idempotency_contract\" = 'non_idempotent' AND a.\"dispatch_started_at_ms\" IS NOT NULL THEN 'awaiting_reconciliation' WHEN a.\"attempts\" >= a.\"max_attempts\" THEN 'dead_letter' ELSE 'pending' END, \"dispatch_started_at_ms\" = CASE WHEN a.\"idempotency_contract\" = 'non_idempotent' AND a.\"dispatch_started_at_ms\" IS NOT NULL THEN a.\"dispatch_started_at_ms\" WHEN a.\"attempts\" >= a.\"max_attempts\" THEN a.\"dispatch_started_at_ms\" ELSE NULL END, \"lease_owner\" = NULL, \"lease_until_ms\" = NULL, \"claim_lease_token\" = NULL, \"updated_at_ms\" = $1::bigint FROM \"expired\" WHERE a.\"id\" = \"expired\".\"id\" RETURNING a.\"id\", a.\"status\", a.\"attempts\", a.\"op_idempotency_key\"",
    ),
    SqlPlanOp::ExternalProcessFailBatch(
      sql="WITH \"errs\" AS (SELECT u.id COLLATE \"C\" AS id, u.err AS err, u.uncertain AS uncertain FROM UNNEST($1::text[], $2::text[], $3::boolean[]) AS u(id, err, uncertain)) UPDATE \"_ExternalProcessAttempt_\" AS a SET \"status\" = CASE WHEN a.\"idempotency_contract\" = 'non_idempotent' AND a.\"dispatch_started_at_ms\" IS NOT NULL AND \"errs\".uncertain THEN 'awaiting_reconciliation' WHEN a.\"attempts\" >= a.\"max_attempts\" THEN 'dead_letter' ELSE 'pending' END, \"dispatch_started_at_ms\" = CASE WHEN a.\"idempotency_contract\" = 'non_idempotent' AND a.\"dispatch_started_at_ms\" IS NOT NULL AND \"errs\".uncertain THEN a.\"dispatch_started_at_ms\" WHEN a.\"attempts\" >= a.\"max_attempts\" THEN a.\"dispatch_started_at_ms\" ELSE NULL END, \"lease_owner\" = NULL, \"lease_until_ms\" = NULL, \"claim_lease_token\" = NULL, \"last_error\" = \"errs\".err, \"updated_at_ms\" = $5::bigint FROM \"errs\" WHERE a.\"id\" = \"errs\".id AND a.\"id\" = ANY($1::text[]) AND a.\"status\" = 'processing' AND a.\"lease_owner\" = $4::text RETURNING a.\"id\", a.\"status\", a.\"attempts\", a.\"next_attempt_at_ms\"",
    ),
    SqlPlanOp::ExternalProcessSettleLockCheck(
      entity="sample",
      process="charge",
      sql="SELECT h.\"id\", h.\"_ep_fence_charge\", a.\"id\", a.\"status\" FROM \"sample\" AS h JOIN \"_ExternalProcessAttempt_\" AS a ON a.\"process_name\" = $2::text AND a.\"host_entity\" = $3::text AND a.\"host_id\" = h.\"id\" AND a.\"attempt_fence\" = $4::bigint WHERE h.\"id\" = $1::text FOR NO KEY UPDATE OF h FOR UPDATE OF a",
    ),
    SqlPlanOp::IdempotencyLookup(
      sql="SELECT \"payload_sha256\", \"outcome_json\" FROM \"_Idempotency_\" WHERE \"interaction_name\" = $1::text AND \"idempotency_key\" = $2::text AND \"caller_id\" = $3::text FOR UPDATE",
    ),
    SqlPlanOp::IdempotencyRecord(
      sql="INSERT INTO \"_Idempotency_\" (\"interaction_name\", \"idempotency_key\", \"caller_id\", \"payload_sha256\", \"subject_id\", \"outcome_json\", \"created_at_ms\", \"subject_refs\") VALUES ($1::text, $2::text, $3::text, $4::text, $5::text, $6::text, $7::bigint, $8::text[]) ON CONFLICT (\"interaction_name\", \"idempotency_key\", \"caller_id\") DO NOTHING",
    ),
    SqlPlanOp::SubjectTombstoneLock(
      entity="user",
      sql="UPDATE \"user\" SET \"_erased\" = TRUE, \"_version\" = \"_version\" + 1 WHERE \"id\" = $1::text RETURNING \"id\", \"_erased\", \"_version\"",
    ),
    SqlPlanOp::SubjectEraseTable(
      entity="user",
      sql="UPDATE \"user\" AS t SET \"email\" = NULL WHERE t.\"id\" = $1::text",
    ),
    SqlPlanOp::SubjectErasedGuardCheck(
      entity="user",
      sql="SELECT s.\"id\", s.\"_erased\" FROM \"user\" AS s WHERE s.\"id\" = ANY($1::text[]) ORDER BY s.\"id\" COLLATE \"C\" ASC FOR SHARE",
    ),
  ])
}

///|
/// Returns all `PlanOpTag` variants in canonical order.
pub fn all_plan_op_tags() -> ReadOnlyArray[PlanOpTag] {
  ReadOnlyArray::from_array([
    PlanOpTag::AdvisorySccGateTag,
    PlanOpTag::AdvisoryFairnessGateTag,
    PlanOpTag::OrderedLateralLockTag,
    PlanOpTag::SetBirthWithChangeTag,
    PlanOpTag::SetUpdateWithChangeTag,
    PlanOpTag::SetDeleteWithChangeTag,
    PlanOpTag::CrossTableWarSiblingCteTag,
    PlanOpTag::FoldReadLockedTag,
    PlanOpTag::FoldWriteBackWithChangeTag,
    PlanOpTag::FoldStageUpsertTag,
    PlanOpTag::MixedFoldSetSinglePublishTag,
    PlanOpTag::IvmCountSumDeltaTag,
    PlanOpTag::IvmSameRowScalarRefreshTag,
    PlanOpTag::IvmLookupTargetAnchorTag,
    PlanOpTag::IvmLookupRefreshTag,
    PlanOpTag::IvmLookupReverseRefreshTag,
    PlanOpTag::IvmKeyedProjectionMergeTag,
    PlanOpTag::IvmKeyedProjectionDeleteZeroTag,
    PlanOpTag::GroupAnchorUpsertTag,
    PlanOpTag::IvmExtremumRefreshTag,
    PlanOpTag::LayerEndGateCheckTag,
    PlanOpTag::RecordReachedCauseTag,
    PlanOpTag::CleanupDispatchReachedTag,
    PlanOpTag::EnforceDeferredConstraintsTag,
    PlanOpTag::ReadQuerySelectTag,
    PlanOpTag::ReadQuerySeekCursorTag,
    PlanOpTag::ReadQueryGroupByTag,
    PlanOpTag::ReadQueryNearestExactTag,
    PlanOpTag::ReadQueryNearestHnswTag,
    PlanOpTag::OutboxEnqueueBatchTag,
    PlanOpTag::OutboxClaimBatchTag,
    PlanOpTag::OutboxAckBatchTag,
    PlanOpTag::OutboxFailBatchTag,
    PlanOpTag::OutboxReclaimExpiredLeasesTag,
    PlanOpTag::TimerRearmBatchTag,
    PlanOpTag::TimerScanDueTag,
    PlanOpTag::TimerFenceLockCheckTag,
    PlanOpTag::CausalRootAnchorUpsertTag,
    PlanOpTag::ExternalReceiptIngestTag,
    PlanOpTag::ExternalReceiptArbitrateHeadTag,
    PlanOpTag::ExternalReceiptMarkStatusTag,
    PlanOpTag::CausalRootBlockingReceiptCheckTag,
    PlanOpTag::CausalRootEarliestDueTimerTag,
    PlanOpTag::ExternalProcessBumpFenceBatchTag,
    PlanOpTag::ExternalProcessEnqueueBatchTag,
    PlanOpTag::ExternalProcessClaimBatchTag,
    PlanOpTag::ExternalProcessReconcileClaimTag,
    PlanOpTag::ExternalProcessMarkDispatchedTag,
    PlanOpTag::ExternalProcessReclaimExpiredLeasesTag,
    PlanOpTag::ExternalProcessFailBatchTag,
    PlanOpTag::ExternalProcessSettleLockCheckTag,
    PlanOpTag::IdempotencyLookupTag,
    PlanOpTag::IdempotencyRecordTag,
    PlanOpTag::SubjectTombstoneLockTag,
    PlanOpTag::SubjectEraseTableTag,
    PlanOpTag::SubjectErasedGuardCheckTag,
  ])
}

///|
/// Compiled SQL bundle for a closed-world schema plan targeting PostgreSQL 18.
#derive(Eq, Debug)
pub(all) struct CompiledSqlBundle {
  ddl_statements : ReadOnlyArray[String]
  entity_fold_writeback_ops : ReadOnlyArray[(String, SqlPlanOp)]
  entity_fold_stage_ops : ReadOnlyArray[(String, SqlPlanOp)]
  ivm_ops : ReadOnlyArray[SqlPlanOp]
  gate_ops : ReadOnlyArray[SqlPlanOp]
  interaction_ops : ReadOnlyArray[(String, ReadOnlyArray[SqlPlanOp])]
  query_ops : ReadOnlyArray[(String, SqlPlanOp)]
  outbox_ops : ReadOnlyArray[SqlPlanOp]
  timer_ops : ReadOnlyArray[SqlPlanOp]
  causal_receipt_ops : ReadOnlyArray[SqlPlanOp]
  external_process_ops : ReadOnlyArray[SqlPlanOp]
  has_deferred_constraints : Bool
  internal_seal : Int32
}

///|
/// Capability-gated constructor check ensuring downstream compiler consumers hold `@kernel.Cap`.
pub fn sql_bundle_internal_seal(
  _cap : @kernel.Cap,
  bundle : CompiledSqlBundle,
) -> Int32 {
  bundle.internal_seal
}
