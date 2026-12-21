# 写入口人口：无归类视图（REQ-01）

由 `python3 -B docs/write-surface-closure/evidence/cycle-6/derive/gen_population.py docs/write-surface-closure/evidence/cycle-6/derive --view` 生成。行、编号、位置与「到达的汇点 / 交出的句柄」与 `docs/write-surface-closure/population.md` 第 3 节相同，不含「归类」「依据」两栏；派生命令、计数与附录见 `population.md`。供验收者先写下自己的裁定。

共 422 行。

## 3. 行表

### 3.1 (i) 汇点追踪到的公开符号

| 编号 | 来源 | 符号 | 位置 | 到达的汇点 / 交出的句柄 |
|---|---|---|---|---|
| TR-001 | (i) | `ManagedRuntime::setup` | `src/facade.mbt:699` | 经调用；trait dispatch×4, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, ERStorage::delete_in_tx×1 …(+2) |
| TR-002 | (i) | `ManagedRuntime::create_fact` | `src/facade.mbt:714` | 经调用；trait dispatch×5, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, ERStorage::create_in_tx×1 …(+4) |
| TR-003 | (i) | `ManagedRuntime::create_facts_batch` | `src/facade.mbt:726` | 经调用；trait dispatch×5, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, insert_entity_rows_in_tx×2 …(+4) |
| TR-004 | (i) | `ManagedRuntime::dispatch` | `src/facade.mbt:976` | 经调用；trait dispatch×10, ERStorage::delete_in_tx×5, ERStorage::update_in_tx×4, ERStorage::update_relation_by_id_in_tx×3 …(+8) |
| TR-005 | (i) | `ManagedRuntime::dispatch_internal` | `src/facade.mbt:988` | 经调用；trait dispatch×10, ERStorage::delete_in_tx×5, ERStorage::update_in_tx×4, ERStorage::update_relation_by_id_in_tx×3 …(+8) |
| TR-006 | (i) | `ManagedRuntime::drain_due_triggers` | `src/facade.mbt:1032` | 经调用；trait dispatch×13, execute×6, ERStorage::delete_in_tx×5, ERStorage::update_in_tx×4 …(+11) |
| TR-007 | (i) | `impl @runtime.AsyncTaskLifecycleHook for AsyncComputationEngine :: on_setup` | `src/async_computations/engine.mbt:343` | 经调用；execute×4 |
| TR-008 | (i) | `impl @runtime.AsyncTaskLifecycleHook for AsyncComputationEngine :: on_sync_output_produced` | `src/async_computations/engine.mbt:371` | 经调用；execute×2 |
| TR-009 | (i) | `impl @runtime.AsyncTaskLifecycleHook for AsyncComputationEngine :: on_async_scheduled` | `src/async_computations/engine.mbt:399` | 经调用；query-DML×2, execute×1 |
| TR-010 | (i) | `impl @runtime.AsyncTaskLifecycleHook for AsyncComputationEngine :: on_mutations_propagated` | `src/async_computations/engine.mbt:423` | 经调用；execute×3 |
| TR-011 | (i) | `AsyncComputationEngine::complete_task_as_worker` | `src/async_computations/engine.mbt:528` | 直接含汇点；execute×1；(v) 异步定义的 id / 任务表名使用点：src/async_computations/engine.mbt:535 |
| TR-012 | (i) | `AsyncComputationEngine::invalidate_unapplied_tasks` | `src/async_computations/engine.mbt:564` | 经调用；execute×2；(v) 异步定义的 id / 任务表名使用点：src/async_computations/engine.mbt:571 |
| TR-013 | (i) | `AsyncComputationEngine::handle_async_return` | `src/async_computations/engine.mbt:625` | 经调用；trait dispatch×5, ERStorage::update_in_tx×3, ERStorage::update_relation_by_id_in_tx×3, ERStorage::delete_in_tx×2 …(+7)；(v) 异步定义的 id / 任务表名使用点：src/async_computations/engine.mbt:632, src/async_computations/engine.mbt:840, src/async_computations/engine.mbt:854 |
| TR-014 | (i) | `AsyncComputationEngine::cleanup_async_tasks` | `src/async_computations/engine.mbt:1237` | 经调用；trait dispatch×4, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, query-DML×2 …(+3)；交出句柄：callback-param（src/async_computations/pkg.generated.mbti:87）；(v) 异步定义的 id / 任务表名使用点：src/async_computations/engine.mbt:1286, src/async_computations/engine.mbt:1296 |
| TR-015 | (i) | `impl @runtime.RuntimeHook for ExternalProcessEngine :: on_setup` | `src/async_computations/external_process.mbt:1019` | 经调用；execute×1 |
| TR-016 | (i) | `impl @runtime.RuntimeHook for ExternalProcessEngine :: after_propagation_before_finalize` | `src/async_computations/external_process.mbt:1057` | 经调用；ERStorage::update_in_tx×1 |
| TR-017 | (i) | `impl @runtime.RuntimeHook for ExternalProcessEngine :: before_commit` | `src/async_computations/external_process.mbt:1278` | 经调用；execute×3 |
| TR-018 | (i) | `ExternalProcessEngine::settle_external_process` | `src/async_computations/external_process.mbt:1960` | 经调用；trait dispatch×4, ERStorage::set_global_value_in_tx×2, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2 …(+4) |
| TR-019 | (i) | `settle_external_process` | `src/async_computations/external_process.mbt:1981` | 经调用；trait dispatch×4, ERStorage::set_global_value_in_tx×2, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2 …(+4)；根门面重导出（src/facade.mbt:428） |
| TR-020 | (i) | `impl @runtime.ComputationHandle for AsyncComputationHandle :: compute_full` | `src/async_computations/handle.mbt:521` | 经调用；ERStorage::create_in_tx×1, ERStorage::create_relation_in_tx×1, ERStorage::delete_in_tx×1, ERStorage::delete_relation_in_tx×1 …(+5)；(v) 异步定义的 id / 任务表名使用点：src/async_computations/handle.mbt:527 |
| TR-021 | (i) | `impl @runtime.ComputationHandle for AsyncComputationHandle :: compute_incremental` | `src/async_computations/handle.mbt:533` | 经调用；ERStorage::create_in_tx×1, ERStorage::create_relation_in_tx×1, ERStorage::delete_in_tx×1, ERStorage::delete_relation_in_tx×1 …(+5)；(v) 异步定义的 id / 任务表名使用点：src/async_computations/handle.mbt:541 |
| TR-022 | (i) | `ManagedWorker::poll_outbox_once` | `src/async_computations/managed_worker.mbt:335` | 经调用；execute×5, trait dispatch×4, ERStorage::set_global_value_in_tx×2, ERStorage::update_in_tx×2 …(+5) |
| TR-023 | (i) | `ManagedWorker::poll_triggers_once` | `src/async_computations/managed_worker.mbt:520` | 经调用；trait dispatch×13, execute×6, ERStorage::delete_in_tx×5, ERStorage::update_in_tx×4 …(+11) |
| TR-024 | (i) | `ManagedWorker::tick_once` | `src/async_computations/managed_worker.mbt:636` | 经调用；trait dispatch×13, execute×11, ERStorage::delete_in_tx×5, ERStorage::compare_and_set_record_in_tx×4 …(+11) |
| TR-025 | (i) | `impl @runtime.RuntimeHook for OutboxEngine :: on_setup` | `src/async_computations/outbox.mbt:1951` | 经调用；execute×1 |
| TR-026 | (i) | `impl @runtime.RuntimeHook for OutboxEngine :: before_commit` | `src/async_computations/outbox.mbt:1983` | 经调用；execute×1 |
| TR-027 | (i) | `impl @runtime.PiiErasureHook for OutboxEngine :: on_erase_subject` | `src/async_computations/outbox.mbt:2387` | 直接含汇点；execute×2 |
| TR-028 | (i) | `OutboxEngine::claim_outbox_batch_in_tx` | `src/async_computations/outbox.mbt:2678` | 直接含汇点；query-DML×2 |
| TR-029 | (i) | `OutboxEngine::claim_outbox_batch` | `src/async_computations/outbox.mbt:3043` | 经调用；query-DML×2 |
| TR-030 | (i) | `OutboxEngine::ack_outbox` | `src/async_computations/outbox.mbt:3100` | 直接含汇点；execute×1 |
| TR-031 | (i) | `OutboxEngine::fail_outbox` | `src/async_computations/outbox.mbt:3312` | 直接含汇点；execute×2 |
| TR-032 | (i) | `OutboxEngine::reclaim_expired_leases` | `src/async_computations/outbox.mbt:3562` | 直接含汇点；execute×1 |
| TR-033 | (i) | `OutboxEngine::replay_dead_letter` | `src/async_computations/outbox.mbt:3623` | 直接含汇点；execute×1 |
| TR-034 | (i) | `OutboxEngine::cleanup_terminal_entries` | `src/async_computations/outbox.mbt:3710` | 直接含汇点；execute×1 |
| TR-035 | (i) | `impl @runtime.RuntimeHook for ScheduledTriggerEngine :: on_setup` | `src/async_computations/scheduled_trigger.mbt:964` | 经调用；execute×1 |
| TR-036 | (i) | `impl @runtime.RuntimeHook for ScheduledTriggerEngine :: on_schedule_timer` | `src/async_computations/scheduled_trigger.mbt:1006` | 经调用；execute×2 |
| TR-037 | (i) | `impl @runtime.RuntimeHook for ScheduledTriggerEngine :: before_commit` | `src/async_computations/scheduled_trigger.mbt:1042` | 经调用；execute×3 |
| TR-038 | (i) | `ScheduledTriggerEngine::drain_due_triggers` | `src/async_computations/scheduled_trigger.mbt:4623` | 经调用；trait dispatch×13, execute×6, ERStorage::delete_in_tx×5, ERStorage::update_in_tx×4 …(+11) |
| TR-039 | (i) | `drain_due_triggers` | `src/async_computations/scheduled_trigger.mbt:4757` | 经调用；trait dispatch×13, execute×6, ERStorage::delete_in_tx×5, ERStorage::update_in_tx×4 …(+11)；根门面重导出（src/facade.mbt:428） |
| TR-040 | (i) | `ScheduledTriggerEngine::reclaim_expired_leases` | `src/async_computations/scheduled_trigger.mbt:4915` | 直接含汇点；execute×1 |
| TR-041 | (i) | `ScheduledTriggerEngine::cancel_trigger` | `src/async_computations/scheduled_trigger.mbt:4960` | 直接含汇点；execute×1 |
| TR-042 | (i) | `ScheduledTriggerEngine::cleanup_terminal_triggers` | `src/async_computations/scheduled_trigger.mbt:5011` | 直接含汇点；execute×1 |
| TR-043 | (i) | `impl @runtime.ComputationHandle for AverageHandle :: resolve_target_ids` | `src/computations/average.mbt:285` | 经调用；ERStorage::ensure_record_by_key_in_tx×1, ensure_entity_row_by_key_in_tx×1 |
| TR-044 | (i) | `impl @runtime.ComputationHandle for AverageHandle :: compute_full` | `src/computations/average.mbt:300` | 经调用；ERStorage::lock_global_key_in_tx×1, ERStorage::set_global_value_in_tx×1 |
| TR-045 | (i) | `impl @runtime.ComputationHandle for AverageHandle :: compute_incremental` | `src/computations/average.mbt:373` | 经调用；ERStorage::lock_global_key_in_tx×1, ERStorage::set_global_value_in_tx×1 |
| TR-046 | (i) | `impl @runtime.ComputationHandle for EveryHandle :: resolve_target_ids` | `src/computations/bool_agg.mbt:421` | 经调用；ERStorage::ensure_record_by_key_in_tx×1, ensure_entity_row_by_key_in_tx×1 |
| TR-047 | (i) | `impl @runtime.ComputationHandle for EveryHandle :: compute_full` | `src/computations/bool_agg.mbt:436` | 经调用；ERStorage::lock_global_key_in_tx×1, ERStorage::set_global_value_in_tx×1 |
| TR-048 | (i) | `impl @runtime.ComputationHandle for EveryHandle :: compute_incremental` | `src/computations/bool_agg.mbt:471` | 经调用；ERStorage::lock_global_key_in_tx×1, ERStorage::set_global_value_in_tx×1 |
| TR-049 | (i) | `impl @runtime.ComputationHandle for AnyHandle :: resolve_target_ids` | `src/computations/bool_agg.mbt:689` | 经调用；ERStorage::ensure_record_by_key_in_tx×1, ensure_entity_row_by_key_in_tx×1 |
| TR-050 | (i) | `impl @runtime.ComputationHandle for AnyHandle :: compute_full` | `src/computations/bool_agg.mbt:704` | 经调用；ERStorage::lock_global_key_in_tx×1, ERStorage::set_global_value_in_tx×1 |
| TR-051 | (i) | `impl @runtime.ComputationHandle for AnyHandle :: compute_incremental` | `src/computations/bool_agg.mbt:739` | 经调用；ERStorage::lock_global_key_in_tx×1, ERStorage::set_global_value_in_tx×1 |
| TR-052 | (i) | `impl @runtime.ComputationHandle for CountHandle :: resolve_target_ids` | `src/computations/count.mbt:193` | 经调用；ERStorage::ensure_record_by_key_in_tx×1, ensure_entity_row_by_key_in_tx×1 |
| TR-053 | (i) | `impl @runtime.ComputationHandle for CountHandle :: compute_full` | `src/computations/count.mbt:208` | 经调用；ERStorage::set_global_value_in_tx×1 |
| TR-054 | (i) | `impl @runtime.ComputationHandle for CountHandle :: compute_incremental` | `src/computations/count.mbt:240` | 经调用；ERStorage::atomic_delta_in_tx×1, ERStorage::set_global_value_in_tx×1 |
| TR-055 | (i) | `impl @runtime.ComputationHandle for CountHandle :: compute_batch_incremental` | `src/computations/count.mbt:354` | 经调用；ERStorage::atomic_delta_in_tx×1 |
| TR-056 | (i) | `impl @runtime.ComputationHandle for MinHandle :: resolve_target_ids` | `src/computations/extremum.mbt:2372` | 经调用；ERStorage::ensure_record_by_key_in_tx×1, ensure_entity_row_by_key_in_tx×1 |
| TR-057 | (i) | `impl @runtime.ComputationHandle for MinHandle :: compute_full` | `src/computations/extremum.mbt:2381` | 经调用；ERStorage::set_global_value_in_tx×1 |
| TR-058 | (i) | `impl @runtime.ComputationHandle for MinHandle :: compute_incremental` | `src/computations/extremum.mbt:2390` | 经调用；ERStorage::set_global_value_in_tx×1 |
| TR-059 | (i) | `impl @runtime.ComputationHandle for MaxHandle :: resolve_target_ids` | `src/computations/extremum.mbt:2519` | 经调用；ERStorage::ensure_record_by_key_in_tx×1, ensure_entity_row_by_key_in_tx×1 |
| TR-060 | (i) | `impl @runtime.ComputationHandle for MaxHandle :: compute_full` | `src/computations/extremum.mbt:2528` | 经调用；ERStorage::set_global_value_in_tx×1 |
| TR-061 | (i) | `impl @runtime.ComputationHandle for MaxHandle :: compute_incremental` | `src/computations/extremum.mbt:2537` | 经调用；ERStorage::set_global_value_in_tx×1 |
| TR-062 | (i) | `impl @runtime.ComputationHandle for LatestByHandle :: resolve_target_ids` | `src/computations/extremum.mbt:2669` | 经调用；ERStorage::ensure_record_by_key_in_tx×1, ensure_entity_row_by_key_in_tx×1 |
| TR-063 | (i) | `impl @runtime.ComputationHandle for LatestByHandle :: compute_full` | `src/computations/extremum.mbt:2678` | 经调用；ERStorage::set_global_value_in_tx×1 |
| TR-064 | (i) | `impl @runtime.ComputationHandle for LatestByHandle :: compute_incremental` | `src/computations/extremum.mbt:2687` | 经调用；ERStorage::set_global_value_in_tx×1 |
| TR-065 | (i) | `impl @runtime.ComputationHandle for KeyedProjectionHandle :: compute_full` | `src/computations/keyed_projection.mbt:3102` | 经调用；ERStorage::create_relation_in_tx×1, ERStorage::delete_in_tx×1, ERStorage::delete_relation_in_tx×1, ERStorage::set_global_value_in_tx×1 …(+5) |
| TR-066 | (i) | `impl @runtime.ComputationHandle for KeyedProjectionHandle :: compute_incremental` | `src/computations/keyed_projection.mbt:3120` | 经调用；ERStorage::create_relation_in_tx×1, ERStorage::delete_in_tx×1, ERStorage::delete_relation_in_tx×1, ERStorage::set_global_value_in_tx×1 …(+5) |
| TR-067 | (i) | `impl @runtime.ComputationHandle for RealTimeHandle :: compute_full` | `src/computations/real_time.mbt:456` | 经调用；ERStorage::set_global_value_in_tx×1, trait dispatch×1 |
| TR-068 | (i) | `impl @runtime.ComputationHandle for RealTimeHandle :: compute_incremental` | `src/computations/real_time.mbt:467` | 经调用；ERStorage::set_global_value_in_tx×1, trait dispatch×1 |
| TR-069 | (i) | `impl @runtime.ComputationHandle for RecordStateMachineHandle :: apply_event` | `src/computations/record_state_machine.mbt:944` | 经调用；ERStorage::compare_and_set_record_in_tx×1, ERStorage::compare_and_set_relation_in_tx×1 |
| TR-070 | (i) | `ScopedSequenceHandle::reserve_sequence_range_in_tx` | `src/computations/scoped_sequence.mbt:2256` | 经调用；ERStorage::atomic_compare_and_set_global_in_tx×1, ERStorage::atomic_increment_global_in_tx×1 |
| TR-071 | (i) | `ScopedSequenceHandle::reserve_sequence_range` | `src/computations/scoped_sequence.mbt:2286` | 经调用；ERStorage::atomic_compare_and_set_global_in_tx×1, ERStorage::atomic_increment_global_in_tx×1 |
| TR-072 | (i) | `reserve_sequence_range` | `src/computations/scoped_sequence.mbt:2381` | 经调用；ERStorage::atomic_compare_and_set_global_in_tx×1, ERStorage::atomic_increment_global_in_tx×1；根门面重导出（src/facade.mbt:365） |
| TR-073 | (i) | `impl @runtime.ComputationHandle for ScopedSequenceHandle :: compute_full` | `src/computations/scoped_sequence.mbt:2496` | 经调用；ERStorage::atomic_compare_and_set_global_in_tx×1, ERStorage::atomic_increment_global_in_tx×1 |
| TR-074 | (i) | `impl @runtime.ComputationHandle for StateMachineHandle :: compute_full` | `src/computations/state_machine.mbt:506` | 经调用；ERStorage::set_global_value_in_tx×1 |
| TR-075 | (i) | `impl @runtime.ComputationHandle for StateMachineHandle :: apply_event` | `src/computations/state_machine.mbt:574` | 经调用；ERStorage::set_global_value_in_tx×1 |
| TR-076 | (i) | `impl @runtime.ComputationHandle for SummationHandle :: resolve_target_ids` | `src/computations/summation.mbt:890` | 经调用；ERStorage::ensure_record_by_key_in_tx×1, ensure_entity_row_by_key_in_tx×1 |
| TR-077 | (i) | `impl @runtime.ComputationHandle for SummationHandle :: compute_full` | `src/computations/summation.mbt:905` | 经调用；ERStorage::set_global_value_in_tx×1 |
| TR-078 | (i) | `impl @runtime.ComputationHandle for SummationHandle :: compute_incremental` | `src/computations/summation.mbt:931` | 经调用；ERStorage::atomic_delta_in_tx×1, ERStorage::set_global_value_in_tx×1 |
| TR-079 | (i) | `impl @runtime.ComputationHandle for SummationHandle :: compute_batch_incremental` | `src/computations/summation.mbt:960` | 经调用；ERStorage::atomic_delta_in_tx×1 |
| TR-080 | (i) | `impl @runtime.ComputationHandle for WeightedSummationHandle :: resolve_target_ids` | `src/computations/summation.mbt:1306` | 经调用；ERStorage::ensure_record_by_key_in_tx×1, ensure_entity_row_by_key_in_tx×1 |
| TR-081 | (i) | `impl @runtime.ComputationHandle for WeightedSummationHandle :: compute_full` | `src/computations/summation.mbt:1321` | 经调用；ERStorage::set_global_value_in_tx×1 |
| TR-082 | (i) | `impl @runtime.ComputationHandle for WeightedSummationHandle :: compute_incremental` | `src/computations/summation.mbt:1347` | 经调用；ERStorage::atomic_delta_in_tx×1, ERStorage::set_global_value_in_tx×1 |
| TR-083 | (i) | `impl @runtime.ComputationHandle for TransformHandle :: compute_full` | `src/computations/transform.mbt:988` | 经调用；ERStorage::create_in_tx×1, ERStorage::create_relation_in_tx×1, ERStorage::delete_in_tx×1, ERStorage::delete_relation_in_tx×1 …(+5) |
| TR-084 | (i) | `impl @runtime.ComputationHandle for TransformHandle :: compute_incremental` | `src/computations/transform.mbt:1130` | 经调用；ERStorage::create_in_tx×1, ERStorage::create_relation_in_tx×1, ERStorage::delete_in_tx×1, ERStorage::delete_relation_in_tx×1 …(+5) |
| TR-085 | (i) | `impl @runtime.ComputationHandle for TransformHandle :: apply_event` | `src/computations/transform.mbt:1247` | 经调用；ERStorage::create_in_tx×1, ERStorage::create_relation_in_tx×1, insert_entity_row_in_tx×1, insert_relation_link_in_tx×1 |
| TR-086 | (i) | `MigrationEngine::generate_migration_diff` | `src/migration/diff.mbt:3963` | 经调用；execute×30, ERStorage::update_in_tx×6, ERStorage::update_relation_by_id_in_tx×6, ERStorage::delete_in_tx×2 …(+3) |
| TR-087 | (i) | `MigrationEngine::validate_approved_diff` | `src/migration/diff_validation.mbt:1459` | 经调用；execute×30, ERStorage::update_in_tx×6, ERStorage::update_relation_by_id_in_tx×6, ERStorage::delete_in_tx×2 …(+3) |
| TR-088 | (i) | `impl @driver.TransactionConn for FaultInjectingTxConn :: query（非 pub 的 impl，经 trait 可达）` | `src/migration/fault_injector.mbt:490` | 直接含汇点；query-passthrough×1 |
| TR-089 | (i) | `impl @driver.TransactionConn for FaultInjectingTxConn :: execute（非 pub 的 impl，经 trait 可达）` | `src/migration/fault_injector.mbt:502` | 直接含汇点；execute×1 |
| TR-090 | (i) | `impl @driver.DatabaseDriver for FaultInjectingDriver :: query` | `src/migration/fault_injector.mbt:550` | 直接含汇点；query-passthrough×2 |
| TR-091 | (i) | `impl @driver.DatabaseDriver for FaultInjectingDriver :: execute` | `src/migration/fault_injector.mbt:565` | 直接含汇点；execute×2 |
| TR-092 | (i) | `save_migration_manifest` | `src/migration/manifest.mbt:4516` | 直接含汇点；execute×2；根门面重导出（src/facade.mbt:475） |
| TR-093 | (i) | `MigrationEngine::migrate` | `src/migration/migrate.mbt:389` | 经调用；execute×69, ERStorage::update_in_tx×6, ERStorage::update_relation_by_id_in_tx×6, ERStorage::set_global_value_in_tx×3 …(+3) |
| TR-094 | (i) | `discard_unfinished_migration_run` | `src/migration/run_state.mbt:1086` | 直接含汇点；execute×2；根门面重导出（src/facade.mbt:475） |
| TR-095 | (i) | `MigrationEngine::create_migration_baseline` | `src/migration/setup_acceptance.mbt:1059` | 经调用；execute×2 |
| TR-096 | (i) | `MigrationEngine::setup` | `src/migration/setup_acceptance.mbt:1153` | 经调用；execute×4, trait dispatch×3, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2 …(+3) |
| TR-097 | (i) | `impl @runtime.SetupAcceptanceHook for MigrationSetupHook :: after_setup` | `src/migration/setup_acceptance.mbt:1478` | 经调用；execute×4 |
| TR-098 | (i) | `TransactionalAuditContext::create_fact` | `src/runtime/audit.mbt:168` | 直接含汇点；ERStorage::create_in_tx×1, insert_entity_row_in_tx×1 |
| TR-099 | (i) | `TransactionalAuditContext::create_facts_batch` | `src/runtime/audit.mbt:197` | 直接含汇点；ERStorage::create_batch_in_tx×1, insert_entity_rows_in_tx×1 |
| TR-100 | (i) | `BusinessTransactionScope::dispatch_internal` | `src/runtime/business_transaction.mbt:260` | 经调用；trait dispatch×7, ERStorage::update_in_tx×4, ERStorage::update_relation_by_id_in_tx×3, ERStorage::delete_in_tx×2 …(+7) |
| TR-101 | (i) | `BusinessTransactionScope::dispatch` | `src/runtime/business_transaction.mbt:285` | 经调用；trait dispatch×7, ERStorage::update_in_tx×4, ERStorage::update_relation_by_id_in_tx×3, ERStorage::delete_in_tx×2 …(+7) |
| TR-102 | (i) | `BusinessTransactionScope::create_fact` | `src/runtime/business_transaction.mbt:681` | 直接含汇点；trait dispatch×3, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, ERStorage::create_in_tx×1 …(+4) |
| TR-103 | (i) | `BusinessTransactionScope::create_facts_batch` | `src/runtime/business_transaction.mbt:749` | 直接含汇点；trait dispatch×3, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, ERStorage::create_batch_in_tx×1 …(+4) |
| TR-104 | (i) | `BusinessTransactionScope::update_fact` | `src/runtime/business_transaction.mbt:821` | 直接含汇点；ERStorage::update_in_tx×3, trait dispatch×3, ERStorage::update_relation_by_id_in_tx×2, ERStorage::delete_in_tx×1 …(+2) |
| TR-105 | (i) | `BusinessTransactionScope::delete_fact` | `src/runtime/business_transaction.mbt:909` | 直接含汇点；trait dispatch×3, ERStorage::delete_in_tx×2, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2 …(+2) |
| TR-106 | (i) | `BusinessTransactionScope::create_relation` | `src/runtime/business_transaction.mbt:972` | 直接含汇点；trait dispatch×3, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, ERStorage::create_relation_in_tx×1 …(+4) |
| TR-107 | (i) | `BusinessTransactionScope::update_relation` | `src/runtime/business_transaction.mbt:1040` | 直接含汇点；ERStorage::update_relation_by_id_in_tx×3, trait dispatch×3, ERStorage::update_in_tx×2, ERStorage::delete_in_tx×1 …(+2) |
| TR-108 | (i) | `BusinessTransactionScope::delete_relation` | `src/runtime/business_transaction.mbt:1107` | 直接含汇点；trait dispatch×3, ERStorage::delete_relation_in_tx×2, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2 …(+2) |
| TR-109 | (i) | `StorageTransactionScope::create_fact` | `src/runtime/business_transaction.mbt:1439` | 直接含汇点；trait dispatch×3, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, ERStorage::create_in_tx×1 …(+4) |
| TR-110 | (i) | `StorageTransactionScope::create_facts_batch` | `src/runtime/business_transaction.mbt:1470` | 直接含汇点；trait dispatch×3, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, ERStorage::create_batch_in_tx×1 …(+4) |
| TR-111 | (i) | `Controller::run_in_business_transaction` | `src/runtime/business_transaction.mbt:1649` | 经调用；trait dispatch×8, ERStorage::delete_in_tx×4, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2 …(+3)；交出句柄：callback-param（src/runtime/pkg.generated.mbti:433） |
| TR-112 | (i) | `Controller::erase_subject` | `src/runtime/compliance.mbt:2286` | 经调用；trait dispatch×6, ERStorage::update_in_tx×3, ERStorage::update_relation_by_id_in_tx×3, ERStorage::delete_in_tx×2 …(+3) |
| TR-113 | (i) | `ActionWriteContext::create_fact` | `src/runtime/controller.mbt:500` | 直接含汇点；ERStorage::create_in_tx×1, insert_entity_row_in_tx×1 |
| TR-114 | (i) | `ActionWriteContext::create_facts_batch` | `src/runtime/controller.mbt:533` | 直接含汇点；ERStorage::create_batch_in_tx×1, insert_entity_rows_in_tx×1 |
| TR-115 | (i) | `ActionWriteContext::update_fact` | `src/runtime/controller.mbt:565` | 直接含汇点；ERStorage::update_in_tx×1 |
| TR-116 | (i) | `ActionWriteContext::delete_fact` | `src/runtime/controller.mbt:622` | 直接含汇点；ERStorage::delete_in_tx×1 |
| TR-117 | (i) | `ActionWriteContext::create_relation` | `src/runtime/controller.mbt:648` | 直接含汇点；ERStorage::create_relation_in_tx×1, insert_relation_link_in_tx×1 |
| TR-118 | (i) | `ActionWriteContext::update_relation` | `src/runtime/controller.mbt:678` | 直接含汇点；ERStorage::update_relation_by_id_in_tx×1 |
| TR-119 | (i) | `ActionWriteContext::delete_relation` | `src/runtime/controller.mbt:707` | 直接含汇点；ERStorage::delete_relation_in_tx×1 |
| TR-120 | (i) | `ActionWriteContext::atomic_increment` | `src/runtime/controller.mbt:915` | 直接含汇点；ERStorage::atomic_increment_in_tx×1 |
| TR-121 | (i) | `ActionWriteContext::atomic_compare_and_set` | `src/runtime/controller.mbt:946` | 直接含汇点；ERStorage::atomic_compare_and_set_in_tx×1 |
| TR-122 | (i) | `Controller::notify_pii_erasure_hooks_with_context_in_tx` | `src/runtime/controller.mbt:1446` | 经 trait 派发；trait dispatch×1 |
| TR-123 | (i) | `Controller::notify_pii_erasure_hooks_in_tx` | `src/runtime/controller.mbt:1461` | 经调用；trait dispatch×1 |
| TR-124 | (i) | `Controller::propagate_mutations_in_tx` | `src/runtime/controller.mbt:1585` | 经 trait 派发；trait dispatch×4, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, ERStorage::delete_in_tx×1 …(+2) |
| TR-125 | (i) | `Controller::propagate_mutations_with_phase1_in_tx` | `src/runtime/controller.mbt:1629` | 经 trait 派发；trait dispatch×4, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, ERStorage::delete_in_tx×1 …(+2) |
| TR-126 | (i) | `Controller::notify_before_commit_in_tx` | `src/runtime/controller.mbt:1730` | 经 trait 派发；trait dispatch×1 |
| TR-127 | (i) | `Controller::recompute_time_dependent` | `src/runtime/controller.mbt:1763` | 经 trait 派发；trait dispatch×4, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, ERStorage::delete_in_tx×1 …(+2) |
| TR-128 | (i) | `Controller::setup_with_mode` | `src/runtime/controller.mbt:2091` | 经 trait 派发；trait dispatch×3, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, ERStorage::delete_in_tx×1 …(+2) |
| TR-129 | (i) | `Controller::setup` | `src/runtime/controller.mbt:2146` | 经 trait 派发；trait dispatch×4, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, ERStorage::delete_in_tx×1 …(+2) |
| TR-130 | (i) | `Controller::dispatch_internal` | `src/runtime/controller.mbt:3829` | 经调用；trait dispatch×10, ERStorage::delete_in_tx×5, ERStorage::update_in_tx×4, ERStorage::update_relation_by_id_in_tx×3 …(+8) |
| TR-131 | (i) | `Controller::dispatch` | `src/runtime/controller.mbt:3862` | 经调用；trait dispatch×10, ERStorage::delete_in_tx×5, ERStorage::update_in_tx×4, ERStorage::update_relation_by_id_in_tx×3 …(+8) |
| TR-132 | (i) | `Controller::dispatch_event_source` | `src/runtime/controller.mbt:4214` | 经调用；trait dispatch×8, ERStorage::delete_in_tx×4, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2 …(+7) |
| TR-133 | (i) | `Controller::create_fact` | `src/runtime/controller.mbt:4656` | 直接含汇点；trait dispatch×5, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, ERStorage::create_in_tx×1 …(+4) |
| TR-134 | (i) | `Controller::create_facts_batch` | `src/runtime/controller.mbt:4723` | 直接含汇点；trait dispatch×5, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, insert_entity_rows_in_tx×2 …(+4) |
| TR-135 | (i) | `Controller::update_fact` | `src/runtime/controller.mbt:4820` | 直接含汇点；trait dispatch×5, ERStorage::update_in_tx×3, ERStorage::update_relation_by_id_in_tx×2, ERStorage::delete_in_tx×1 …(+2) |
| TR-136 | (i) | `Controller::delete_fact` | `src/runtime/controller.mbt:4891` | 直接含汇点；trait dispatch×5, ERStorage::delete_in_tx×2, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2 …(+2) |
| TR-137 | (i) | `Controller::create_relation` | `src/runtime/controller.mbt:4941` | 直接含汇点；trait dispatch×5, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, ERStorage::create_relation_in_tx×1 …(+4) |
| TR-138 | (i) | `Controller::update_relation` | `src/runtime/controller.mbt:5008` | 直接含汇点；trait dispatch×5, ERStorage::update_relation_by_id_in_tx×3, ERStorage::update_in_tx×2, ERStorage::delete_in_tx×1 …(+2) |
| TR-139 | (i) | `Controller::delete_relation` | `src/runtime/controller.mbt:5073` | 直接含汇点；trait dispatch×5, ERStorage::delete_relation_in_tx×2, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2 …(+2) |
| TR-140 | (i) | `Controller::claim_idempotency_in_tx` | `src/runtime/idempotency.mbt:983` | 直接含汇点；ERStorage::claim_dispatch_idempotency_in_tx×1 |
| TR-141 | (i) | `Controller::finish_idempotency_in_tx` | `src/runtime/idempotency.mbt:1039` | 直接含汇点；ERStorage::finish_dispatch_idempotency_in_tx×1 |
| TR-142 | (i) | `PostCommitContext::dispatch` | `src/runtime/post_commit.mbt:370` | 经调用；trait dispatch×10, ERStorage::delete_in_tx×5, ERStorage::update_in_tx×4, ERStorage::update_relation_by_id_in_tx×3 …(+8) |
| TR-143 | (i) | `PostCommitContext::dispatch_event_source` | `src/runtime/post_commit.mbt:400` | 经调用；trait dispatch×8, ERStorage::delete_in_tx×4, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2 …(+7) |
| TR-144 | (i) | `PostCommitContext::erase_subject` | `src/runtime/post_commit.mbt:429` | 经调用；trait dispatch×6, ERStorage::update_in_tx×3, ERStorage::update_relation_by_id_in_tx×3, ERStorage::delete_in_tx×2 …(+3) |
| TR-145 | (i) | `ComputationContext::schedule_timer` | `src/runtime/protocol.mbt:306` | 经 trait 派发；trait dispatch×1 |
| TR-146 | (i) | `ComputationContext::lock_internal_state` | `src/runtime/protocol.mbt:541` | 直接含汇点；ERStorage::lock_global_key_in_tx×1 |
| TR-147 | (i) | `ComputationContext::set_internal_state` | `src/runtime/protocol.mbt:554` | 直接含汇点；ERStorage::set_global_value_in_tx×1 |
| TR-148 | (i) | `ComputationContext::atomic_compare_and_set_internal_state` | `src/runtime/protocol.mbt:568` | 直接含汇点；ERStorage::atomic_compare_and_set_global_in_tx×1 |
| TR-149 | (i) | `ComputationContext::atomic_increment_internal_state` | `src/runtime/protocol.mbt:590` | 直接含汇点；ERStorage::atomic_increment_global_in_tx×1 |
| TR-150 | (i) | `ComputationContext::set_owned_global_value` | `src/runtime/protocol.mbt:609` | 直接含汇点；ERStorage::set_global_value_in_tx×1 |
| TR-151 | (i) | `ComputationContext::create_owned_entity` | `src/runtime/protocol.mbt:623` | 直接含汇点；ERStorage::create_in_tx×1, insert_entity_row_in_tx×1 |
| TR-152 | (i) | `ComputationContext::update_owned_entity` | `src/runtime/protocol.mbt:643` | 直接含汇点；ERStorage::update_in_tx×1 |
| TR-153 | (i) | `ComputationContext::upsert_owned_entity_by_key` | `src/runtime/protocol.mbt:668` | 直接含汇点；ERStorage::upsert_by_key_in_tx×1, upsert_entity_row_by_key_in_tx×1 |
| TR-154 | (i) | `ComputationContext::delete_owned_entity` | `src/runtime/protocol.mbt:690` | 直接含汇点；ERStorage::delete_in_tx×1 |
| TR-155 | (i) | `ComputationContext::create_owned_relation` | `src/runtime/protocol.mbt:711` | 直接含汇点；ERStorage::create_relation_in_tx×1, insert_relation_link_in_tx×1 |
| TR-156 | (i) | `ComputationContext::update_owned_relation_by_id` | `src/runtime/protocol.mbt:735` | 直接含汇点；ERStorage::update_relation_by_id_in_tx×1 |
| TR-157 | (i) | `ComputationContext::delete_owned_relation` | `src/runtime/protocol.mbt:758` | 直接含汇点；ERStorage::delete_relation_in_tx×1 |
| TR-158 | (i) | `ComputationContext::ensure_group_host_by_key` | `src/runtime/protocol.mbt:784` | 直接含汇点；ERStorage::ensure_record_by_key_in_tx×1, ensure_entity_row_by_key_in_tx×1 |
| TR-159 | (i) | `ComputationContext::update_owned_property` | `src/runtime/protocol.mbt:826` | 直接含汇点；ERStorage::update_in_tx×1, ERStorage::update_relation_by_id_in_tx×1 |
| TR-160 | (i) | `ComputationContext::atomic_delta_owned` | `src/runtime/protocol.mbt:865` | 直接含汇点；ERStorage::atomic_delta_in_tx×1 |
| TR-161 | (i) | `ComputationContext::compare_and_set_owned` | `src/runtime/protocol.mbt:890` | 直接含汇点；ERStorage::compare_and_set_record_in_tx×1 |
| TR-162 | (i) | `ComputationContext::compare_and_set_relation_owned` | `src/runtime/protocol.mbt:921` | 直接含汇点；ERStorage::compare_and_set_relation_in_tx×1 |
| TR-163 | (i) | `ComputationContext::advance_external_process_fence` | `src/runtime/protocol.mbt:951` | 直接含汇点；ERStorage::update_in_tx×1 |
| TR-164 | (i) | `Controller::maintain_entity_retention` | `src/runtime/retention.mbt:426` | 经调用；trait dispatch×6, ERStorage::delete_in_tx×4, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2 …(+3) |
| TR-165 | (i) | `Scheduler::initialize_all_with_async_hooks` | `src/runtime/scheduler.mbt:1717` | 经 trait 派发；ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, trait dispatch×2, ERStorage::delete_in_tx×1 …(+2)；(iii) Scheduler 的公开方法（D-11） |
| TR-166 | (i) | `Scheduler::initialize_all` | `src/runtime/scheduler.mbt:1856` | 经调用；ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, trait dispatch×2, ERStorage::delete_in_tx×1 …(+2)；(iii) Scheduler 的公开方法（D-11） |
| TR-167 | (i) | `Scheduler::propagate_with_async_hooks` | `src/runtime/scheduler.mbt:1879` | 经调用；trait dispatch×3, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, ERStorage::delete_in_tx×1 …(+2)；(iii) Scheduler 的公开方法（D-11） |
| TR-168 | (i) | `Scheduler::propagate` | `src/runtime/scheduler.mbt:2380` | 经调用；trait dispatch×3, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, ERStorage::delete_in_tx×1 …(+2)；(iii) Scheduler 的公开方法（D-11） |
| TR-169 | (i) | `TestWriter::create_fact` | `src/runtime/test_writer.mbt:26` | 经调用；trait dispatch×5, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, ERStorage::create_in_tx×1 …(+4) |
| TR-170 | (i) | `TestWriter::create_facts_batch` | `src/runtime/test_writer.mbt:37` | 经调用；trait dispatch×5, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, insert_entity_rows_in_tx×2 …(+4) |
| TR-171 | (i) | `TestWriter::update_fact` | `src/runtime/test_writer.mbt:47` | 经调用；trait dispatch×5, ERStorage::update_in_tx×3, ERStorage::update_relation_by_id_in_tx×2, ERStorage::delete_in_tx×1 …(+2) |
| TR-172 | (i) | `TestWriter::delete_fact` | `src/runtime/test_writer.mbt:58` | 经调用；trait dispatch×5, ERStorage::delete_in_tx×2, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2 …(+2) |
| TR-173 | (i) | `TestWriter::create_relation` | `src/runtime/test_writer.mbt:68` | 经调用；trait dispatch×5, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, ERStorage::create_relation_in_tx×1 …(+4) |
| TR-174 | (i) | `TestWriter::update_relation` | `src/runtime/test_writer.mbt:86` | 经调用；trait dispatch×5, ERStorage::update_relation_by_id_in_tx×3, ERStorage::update_in_tx×2, ERStorage::delete_in_tx×1 …(+2) |
| TR-175 | (i) | `TestWriter::delete_relation` | `src/runtime/test_writer.mbt:97` | 经调用；trait dispatch×5, ERStorage::delete_relation_in_tx×2, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2 …(+2) |

### 3.2 (ii) 交出句柄、且不在 3.1 的公开符号（两路差集补行）

| 编号 | 来源 | 符号 | 位置 | 到达的汇点 / 交出的句柄 |
|---|---|---|---|---|
| HX-001 | (ii) | `AsyncCleanupHookContext.storage` | `src/async_computations/pkg.generated.mbti:54` | 交出句柄：public-field |
| HX-002 | (ii) | `AsyncCleanupHookContext.tx` | `src/async_computations/pkg.generated.mbti:55` | 交出句柄：public-field |
| HX-003 | (ii) | `AsyncComputationDef.resolve_target_ids` | `src/async_computations/pkg.generated.mbti:77` | 交出句柄：field-callback-param |
| HX-004 | (ii) | `AsyncComputationDef.compute` | `src/async_computations/pkg.generated.mbti:78` | 交出句柄：field-callback-param |
| HX-005 | (ii) | `AsyncComputationDef::new` | `src/async_computations/pkg.generated.mbti:81` | 交出句柄：callback-param,callback-param,callback-param |
| HX-006 | (ii) | `AsyncReturnContext.comp_ctx` | `src/async_computations/pkg.generated.mbti:140` | 交出句柄：public-field |
| HX-007 | (ii) | `ComputationCallbacks::register_dictionary_compute` | `src/computations/pkg.generated.mbti:52` | 交出句柄：callback-param |
| HX-008 | (ii) | `ComputationCallbacks::register_dictionary_incremental` | `src/computations/pkg.generated.mbti:53` | 交出句柄：callback-param |
| HX-009 | (ii) | `ComputationCallbacks::register_keyed_projection` | `src/computations/pkg.generated.mbti:55` | 交出句柄：callback-param |
| HX-010 | (ii) | `ComputationCallbacks::register_realtime_next` | `src/computations/pkg.generated.mbti:56` | 交出句柄：callback-param |
| HX-011 | (ii) | `ComputationCallbacks::register_realtime_value` | `src/computations/pkg.generated.mbti:57` | 交出句柄：callback-param |
| HX-012 | (ii) | `ComputationCallbacks::register_record_state_patch` | `src/computations/pkg.generated.mbti:58` | 交出句柄：callback-param |
| HX-013 | (ii) | `ComputationCallbacks::register_state_mutation` | `src/computations/pkg.generated.mbti:59` | 交出句柄：callback-param |
| HX-014 | (ii) | `ComputationCallbacks::register_state_target` | `src/computations/pkg.generated.mbti:60` | 交出句柄：callback-param |
| HX-015 | (ii) | `ComputationCallbacks::register_transform_data` | `src/computations/pkg.generated.mbti:63` | 交出句柄：callback-param |
| HX-016 | (ii) | `ComputationCallbacks::register_transform_event` | `src/computations/pkg.generated.mbti:64` | 交出句柄：callback-param |
| HX-017 | (ii) | `ComputationCallbacks::register_transform_event_property` | `src/computations/pkg.generated.mbti:65` | 交出句柄：callback-param |
| HX-018 | (ii) | `ComputationCallbacks::register_transform_event_target` | `src/computations/pkg.generated.mbti:66` | 交出句柄：callback-param |
| HX-019 | (ii) | `ComputationCallbacks::register_transform_property` | `src/computations/pkg.generated.mbti:67` | 交出句柄：callback-param |
| HX-020 | (ii) | `CustomComputationHandlers.compute_full` | `src/computations/pkg.generated.mbti:79` | 交出句柄：field-callback-param |
| HX-021 | (ii) | `CustomComputationHandlers.compute_incremental` | `src/computations/pkg.generated.mbti:80` | 交出句柄：field-callback-param |
| HX-022 | (ii) | `CustomComputationHandlers.apply_event` | `src/computations/pkg.generated.mbti:81` | 交出句柄：field-callback-param |
| HX-023 | (ii) | `CustomComputationHandlers.resolve_target_ids` | `src/computations/pkg.generated.mbti:82` | 交出句柄：field-callback-param |
| HX-024 | (ii) | `CustomComputationHandlers::new` | `src/computations/pkg.generated.mbti:84` | 交出句柄：callback-param,callback-param,callback-param,callback-param |
| HX-025 | (ii) | `type CustomEventFn` | `src/computations/pkg.generated.mbti:268` | 交出句柄：callback-type-param；根门面同名重导出 src/pkg.generated.mbti:453 |
| HX-026 | (ii) | `type CustomFullFn` | `src/computations/pkg.generated.mbti:270` | 交出句柄：callback-type-param；根门面同名重导出 src/pkg.generated.mbti:455 |
| HX-027 | (ii) | `type CustomIncrementalFn` | `src/computations/pkg.generated.mbti:272` | 交出句柄：callback-type-param；根门面同名重导出 src/pkg.generated.mbti:459 |
| HX-028 | (ii) | `type CustomTargetFn` | `src/computations/pkg.generated.mbti:276` | 交出句柄：callback-type-param；根门面同名重导出 src/pkg.generated.mbti:467 |
| HX-029 | (ii) | `type DictionaryComputeFn` | `src/computations/pkg.generated.mbti:278` | 交出句柄：callback-type-param；根门面同名重导出 src/pkg.generated.mbti:497 |
| HX-030 | (ii) | `type DictionaryIncrementalFn` | `src/computations/pkg.generated.mbti:280` | 交出句柄：callback-type-param；根门面同名重导出 src/pkg.generated.mbti:499 |
| HX-031 | (ii) | `type KeyedProjectionFn` | `src/computations/pkg.generated.mbti:284` | 交出句柄：callback-type-param；根门面同名重导出 src/pkg.generated.mbti:667 |
| HX-032 | (ii) | `type RealTimeNextFn` | `src/computations/pkg.generated.mbti:286` | 交出句柄：callback-type-param；根门面同名重导出 src/pkg.generated.mbti:879 |
| HX-033 | (ii) | `type RealTimeValueFn` | `src/computations/pkg.generated.mbti:288` | 交出句柄：callback-type-param；根门面同名重导出 src/pkg.generated.mbti:883 |
| HX-034 | (ii) | `type RecordStatePatchFn` | `src/computations/pkg.generated.mbti:290` | 交出句柄：callback-type-param；根门面同名重导出 src/pkg.generated.mbti:905 |
| HX-035 | (ii) | `type StateMutationFn` | `src/computations/pkg.generated.mbti:292` | 交出句柄：callback-type-param；根门面同名重导出 src/pkg.generated.mbti:1025 |
| HX-036 | (ii) | `type StateTargetFn` | `src/computations/pkg.generated.mbti:294` | 交出句柄：callback-type-param；根门面同名重导出 src/pkg.generated.mbti:1029 |
| HX-037 | (ii) | `type TransformDataFn` | `src/computations/pkg.generated.mbti:298` | 交出句柄：callback-type-param；根门面同名重导出 src/pkg.generated.mbti:1077 |
| HX-038 | (ii) | `type TransformEventFn` | `src/computations/pkg.generated.mbti:300` | 交出句柄：callback-type-param；根门面同名重导出 src/pkg.generated.mbti:1079 |
| HX-039 | (ii) | `type TransformEventPropertyFn` | `src/computations/pkg.generated.mbti:302` | 交出句柄：callback-type-param；根门面同名重导出 src/pkg.generated.mbti:1081 |
| HX-040 | (ii) | `type TransformEventTargetFn` | `src/computations/pkg.generated.mbti:304` | 交出句柄：callback-type-param；根门面同名重导出 src/pkg.generated.mbti:1083 |
| HX-041 | (ii) | `type TransformPropertyFn` | `src/computations/pkg.generated.mbti:306` | 交出句柄：callback-type-param；根门面同名重导出 src/pkg.generated.mbti:1087 |
| HX-042 | (ii) | `with_isolated_pg_db` | `src/driver/pkg.generated.mbti:21` | 交出句柄：callback-param；根门面同名重导出 src/pkg.generated.mbti:216 |
| HX-043 | (ii) | `with_transaction` | `src/driver/pkg.generated.mbti:23` | 交出句柄：callback-param |
| HX-044 | (ii) | `PostgresDriver::open` | `src/driver/pkg.generated.mbti:94` | 交出句柄：returns |
| HX-045 | (ii) | `SqliteDriver::open` | `src/driver/pkg.generated.mbti:130` | 交出句柄：returns |
| HX-046 | (ii) | `SqliteDriver::open_memory` | `src/driver/pkg.generated.mbti:131` | 交出句柄：returns |
| HX-047 | (ii) | `trait DatabaseDriver::begin_transaction` | `src/driver/pkg.generated.mbti:148` | 交出句柄：returns |
| HX-048 | (ii) | `trait DatabaseDriver::commit` | `src/driver/pkg.generated.mbti:149` | 交出句柄：open-trait-method-param |
| HX-049 | (ii) | `trait DatabaseDriver::rollback` | `src/driver/pkg.generated.mbti:150` | 交出句柄：open-trait-method-param |
| HX-050 | (ii) | `FaultInjectingDriver::inner` | `src/migration/pkg.generated.mbti:359` | 交出句柄：returns |
| HX-051 | (ii) | `FaultInjectingDriver::wrap` | `src/migration/pkg.generated.mbti:363` | 交出句柄：returns |
| HX-052 | (ii) | `ComputationContext::new` | `src/runtime/pkg.generated.mbti:237` | 交出句柄：returns |
| HX-054 | (ii) | `Controller::driver` | `src/runtime/pkg.generated.mbti:382` | 交出句柄：returns |
| HX-055 | (ii) | `Controller::read_replica_driver` | `src/runtime/pkg.generated.mbti:409` | 交出句柄：returns |
| HX-056 | (ii) | `Controller::register_action` | `src/runtime/pkg.generated.mbti:412` | 交出句柄：callback-param |
| HX-057 | (ii) | `Controller::register_post_commit` | `src/runtime/pkg.generated.mbti:424` | 交出句柄：callback-param |
| HX-058 | (ii) | `Controller::register_transactional_audit_callback` | `src/runtime/pkg.generated.mbti:428` | 交出句柄：callback-param |
| HX-059 | (ii) | `Controller::run_in_retryable_framework_transaction` | `src/runtime/pkg.generated.mbti:434` | 交出句柄：callback-param |
| HX-060 | (ii) | `Controller::run_in_storage_transaction` | `src/runtime/pkg.generated.mbti:435` | 交出句柄：callback-param |
| HX-061 | (ii) | `StorageTransactionScope::run_in_business_transaction` | `src/runtime/pkg.generated.mbti:774` | 交出句柄：callback-param |
| HX-062 | (ii) | `trait AsyncTaskLifecycleHook::on_setup` | `src/runtime/pkg.generated.mbti:873` | 交出句柄：open-trait-method-param |
| HX-063 | (ii) | `trait AsyncTaskLifecycleHook::on_sync_output_produced` | `src/runtime/pkg.generated.mbti:875` | 交出句柄：open-trait-method-param |
| HX-064 | (ii) | `trait AsyncTaskLifecycleHook::on_async_scheduled` | `src/runtime/pkg.generated.mbti:876` | 交出句柄：open-trait-method-param |
| HX-065 | (ii) | `trait AsyncTaskLifecycleHook::on_mutations_propagated` | `src/runtime/pkg.generated.mbti:877` | 交出句柄：open-trait-method-param |
| HX-066 | (ii) | `trait ComputationHandle::resolve_target_ids` | `src/runtime/pkg.generated.mbti:893` | 交出句柄：open-trait-method-param |
| HX-067 | (ii) | `trait ComputationHandle::compute_full` | `src/runtime/pkg.generated.mbti:894` | 交出句柄：open-trait-method-param |
| HX-068 | (ii) | `trait ComputationHandle::compute_incremental` | `src/runtime/pkg.generated.mbti:895` | 交出句柄：open-trait-method-param |
| HX-069 | (ii) | `trait ComputationHandle::compute_batch_incremental` | `src/runtime/pkg.generated.mbti:896` | 交出句柄：open-trait-method-param |
| HX-070 | (ii) | `trait ComputationHandle::apply_event` | `src/runtime/pkg.generated.mbti:897` | 交出句柄：open-trait-method-param |
| HX-071 | (ii) | `trait PiiErasureHook::on_erase_subject` | `src/runtime/pkg.generated.mbti:901` | 交出句柄：open-trait-method-param |
| HX-072 | (ii) | `trait PiiErasureHook::on_erase_subject_with_context` | `src/runtime/pkg.generated.mbti:902` | 交出句柄：open-trait-method-param |
| HX-073 | (ii) | `trait RuntimeHook::on_setup` | `src/runtime/pkg.generated.mbti:917` | 交出句柄：open-trait-method-param |
| HX-074 | (ii) | `trait RuntimeHook::after_propagation_before_finalize` | `src/runtime/pkg.generated.mbti:918` | 交出句柄：open-trait-method-param |
| HX-075 | (ii) | `trait RuntimeHook::before_commit` | `src/runtime/pkg.generated.mbti:919` | 交出句柄：open-trait-method-param |
| HX-076 | (ii) | `trait RuntimeHook::on_async_scheduled` | `src/runtime/pkg.generated.mbti:921` | 交出句柄：open-trait-method-param |
| HX-077 | (ii) | `trait RuntimeHook::on_schedule_timer` | `src/runtime/pkg.generated.mbti:922` | 交出句柄：open-trait-method-param |
| HX-078 | (ii) | `trait SetupAcceptanceHook::before_setup` | `src/runtime/pkg.generated.mbti:928` | 交出句柄：open-trait-method-param |
| HX-079 | (ii) | `trait SetupAcceptanceHook::after_setup` | `src/runtime/pkg.generated.mbti:929` | 交出句柄：open-trait-method-param |
| HX-080 | (ii) | `ERStorage::new` | `src/storage/pkg.generated.mbti:299` | 交出句柄：returns |
| HX-081 | (ii) | `ERStorage::with_blob_store` | `src/storage/pkg.generated.mbti:314` | 交出句柄：returns |
| HX-082 | (ii) | `ManagedRuntime.controller` | `src/pkg.generated.mbti:222` | 交出句柄：public-field (Controller, P-4 (d)) |
| HX-083 | (ii) | `MigrationHandlerContext.controller` | `src/migration/pkg.generated.mbti:590` | 交出句柄：public-field (Controller, P-4 (d)) |
| HX-084 | (ii) | `AsyncComputationDef.async_return` | `src/async_computations/pkg.generated.mbti:79` | 交出句柄：field-callback-param |
| HX-085 | (ii) | `BusinessTransactionScope::run_in_business_transaction` | `src/runtime/pkg.generated.mbti:205` | 交出句柄：callback-param |
| HX-086 | (ii) | `BusinessTransactionScope::with_savepoint` | `src/runtime/pkg.generated.mbti:208` | 交出句柄：callback-param |
| HX-087 | (x) | `new_managed_controller` | `src/pkg.generated.mbti:148` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） |
| HX-088 | (x) | `ManagedRuntime.outbox` | `src/pkg.generated.mbti:223` | 交出句柄：public-field（按派生的句柄基础集，第 1 节 (x)） |
| HX-089 | (x) | `ManagedRuntime.triggers` | `src/pkg.generated.mbti:224` | 交出句柄：public-field（按派生的句柄基础集，第 1 节 (x)） |
| HX-090 | (x) | `ManagedRuntime.external_processes` | `src/pkg.generated.mbti:225` | 交出句柄：public-field（按派生的句柄基础集，第 1 节 (x)） |
| HX-091 | (x) | `ManagedRuntime::new_worker` | `src/pkg.generated.mbti:244` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） |
| HX-092 | (x) | `AsyncComputationEngine::new` | `src/async_computations/pkg.generated.mbti:93` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） |
| HX-093 | (x) | `AsyncComputationHandle::new` | `src/async_computations/pkg.generated.mbti:102` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） |
| HX-094 | (x) | `ExternalProcessEngine::new` | `src/async_computations/pkg.generated.mbti:212` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） |
| HX-095 | (x) | `ManagedWorker::new` | `src/async_computations/pkg.generated.mbti:232` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） |
| HX-096 | (x) | `OutboxEngine::new` | `src/async_computations/pkg.generated.mbti:282` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） |
| HX-097 | (x) | `ScheduledTriggerEngine::new` | `src/async_computations/pkg.generated.mbti:349` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） |
| HX-098 | (x) | `AnyHandle::new` | `src/computations/pkg.generated.mbti:34` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） |
| HX-099 | (x) | `AverageHandle::new` | `src/computations/pkg.generated.mbti:41` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） |
| HX-100 | (x) | `CountHandle::new` | `src/computations/pkg.generated.mbti:74` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） |
| HX-101 | (x) | `EveryHandle::new` | `src/computations/pkg.generated.mbti:97` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） |
| HX-102 | (x) | `KeyedProjectionHandle::new` | `src/computations/pkg.generated.mbti:125` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） |
| HX-103 | (x) | `LatestByHandle::new` | `src/computations/pkg.generated.mbti:132` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） |
| HX-104 | (x) | `MaxHandle::new` | `src/computations/pkg.generated.mbti:151` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） |
| HX-105 | (x) | `MinHandle::new` | `src/computations/pkg.generated.mbti:158` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） |
| HX-106 | (x) | `RealTimeHandle::new` | `src/computations/pkg.generated.mbti:172` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） |
| HX-107 | (x) | `RecordStateMachineHandle::from_table_map` | `src/computations/pkg.generated.mbti:180` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） |
| HX-108 | (x) | `RecordStateMachineHandle::new` | `src/computations/pkg.generated.mbti:182` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） |
| HX-109 | (x) | `ScopedSequenceHandle::new` | `src/computations/pkg.generated.mbti:221` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） |
| HX-110 | (x) | `StateMachineHandle::new` | `src/computations/pkg.generated.mbti:231` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） |
| HX-111 | (x) | `SummationHandle::new` | `src/computations/pkg.generated.mbti:238` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） |
| HX-112 | (x) | `TransformHandle::new` | `src/computations/pkg.generated.mbti:245` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） |
| HX-113 | (x) | `WeightedSummationHandle::new` | `src/computations/pkg.generated.mbti:260` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） |
| HX-114 | (x) | `MigrationEngine::as_setup_hook` | `src/migration/pkg.generated.mbti:539` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） |
| HX-115 | (x) | `MigrationEngine::new` | `src/migration/pkg.generated.mbti:544` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） |
| HX-116 | (x) | `Controller::blob_store` | `src/runtime/pkg.generated.mbti:365` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） |
| HX-117 | (x) | `Controller::initialize_scheduler_only` | `src/runtime/pkg.generated.mbti:394` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） |
| HX-118 | (x) | `ERStorage::blob_store` | `src/storage/pkg.generated.mbti:252` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） |
| HX-119 | (x) | `ERStorage::ensure_blob_store` | `src/storage/pkg.generated.mbti:275` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） |
| HX-120 | (x) | `InMemoryBlobStore::new` | `src/storage/pkg.generated.mbti:462` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） |
| HX-121 | (x) | `CustomHandle::new` | `src/computations/pkg.generated.mbti:90` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） |
| HX-122 | (x) | `LookupHandle::new` | `src/computations/pkg.generated.mbti:144` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） |
| HX-123 | (x) | `RealDictionaryHandle::new` | `src/computations/pkg.generated.mbti:165` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） |
| HX-124 | (xii) | `Controller::set_read_replica_driver` | `src/runtime/controller.mbt:1146` | 改绑：字段 `read_replica_driver`（`src/runtime/controller.mbt:1150`）（第 1 节 (xii)） |
| HX-127 | (ii) | `Controller::storage` | `src/runtime/pkg.generated.mbti:440` | 交出句柄：returns |
| HX-128 | (x) | `Controller::test_writer` | `src/runtime/pkg.generated.mbti:441` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） |

### 3.3 (iii) 调度器 handle 来源、定属主位置、签名含 handle 的符号与 Scheduler 公开方法中不在前两节的

| 编号 | 来源 | 符号 | 位置 | 到达的汇点 / 交出的句柄 |
|---|---|---|---|---|
| SC-001 | (iii) | `调度器构造点（Controller::ensure_scheduler 内）` | `src/runtime/controller.mbt:1828` | 调度器 handle 来源：唯一的非测试构造点，handle 列表来自 ComputationRegistry::resolve_schema_handles |
| SC-002 | (iii) | `resolve_schema_handles 第 1 个来源（self.handles）` | `src/runtime/protocol.mbt:1360` | 调度器 handle 来源：直接注册的 handle（ComputationRegistry::register_handle），属主取 handle 自报 target() |
| SC-003 | (iii) | `resolve_schema_handles 第 2 个来源（build_handle_from_binding）` | `src/runtime/protocol.mbt:1375` | 调度器 handle 来源：工厂按 schema 绑定构造，属主取 handle 自报 target() |
| SC-004 | (iii) | `AsyncComputationEngine::attach 内的注册调用` | `src/async_computations/engine.mbt:81` | 直接注册入口的非测试调用点：controller.register_computation(AsyncComputationHandle::new(entry.def)) |
| SC-005 | (iii) | `Controller::register_computation 内的注册调用` | `src/runtime/controller.mbt:1245` | 直接注册入口的非测试调用点：self.registry.register_handle(handle) |
| SC-006 | (iii) | `定属主位置（AsyncComputationEngine::handle_async_return）` | `src/async_computations/engine.mbt:831` | 给计算上下文定属主：active_owner=Some(entry.def.target), |
| SC-007 | (iii) | `定属主位置（run_batched_short_tx_phase2）` | `src/migration/keyset_batch.mbt:1594` | 给计算上下文定属主：active_owner=Some(target), |
| SC-008 | (iii) | `定属主位置（run_batched_short_tx_phase2）` | `src/migration/keyset_batch.mbt:1691` | 给计算上下文定属主：active_owner=Some(target), |
| SC-009 | (iii) | `定属主位置（run_migration_recomputations_in_tx）` | `src/migration/recompute_executor.mbt:4281` | 给计算上下文定属主：active_owner=Some(target), |
| SC-010 | (iii) | `定属主位置（ComputationContext::new）` | `src/runtime/protocol.mbt:144` | 给计算上下文定属主：active_owner~ : ComputationTarget? = None,；另含 `src/runtime/protocol.mbt:131`：私有字段 `active_owner` 的声明，不是定属主的位置；字段私有，包外不可写，包内写它的位置是本节各行；另含 `src/runtime/protocol.mbt:153`：同一声明内的另一处命中 |
| SC-011 | (iii) | `定属主位置（ComputationContext::with_full_old_record_entities）` | `src/runtime/protocol.mbt:176` | 给计算上下文定属主：active_owner: None, |
| SC-012 | (iii) | `定属主位置（ComputationContext::for_runtime_hook）` | `src/runtime/protocol.mbt:198` | 给计算上下文定属主：active_owner: None, |
| SC-013 | (iii) | `定属主位置（ComputationContext::with_owner_scope）` | `src/runtime/protocol.mbt:205` | 给计算上下文定属主：fn ComputationContext::with_owner_scope( |
| SC-014 | (iii) | `定属主位置（ComputationContext::with_owner_scope）` | `src/runtime/protocol.mbt:216` | 给计算上下文定属主：active_owner: owner, |
| SC-015 | (iii) | `定属主位置（Scheduler::initialize_all_with_async_hooks）` | `src/runtime/scheduler.mbt:1736` | 给计算上下文定属主：let handle_ctx = ctx.with_owner_scope(Some(target)) |
| SC-016 | (iii) | `定属主位置（Scheduler::propagate_with_insert_clock）` | `src/runtime/scheduler.mbt:1985` | 给计算上下文定属主：let t_ctx = ctx.with_owner_scope(Some(t_target)) |
| SC-017 | (iii) | `定属主位置（Scheduler::propagate_with_insert_clock）` | `src/runtime/scheduler.mbt:2106` | 给计算上下文定属主：let handle_ctx = ctx.with_owner_scope(Some(target)) |
| SC-018 | (iii) | `build_computation_handle` | `src/computations/pkg.generated.mbti:13` | 签名含 &ComputationHandle（D-11） |
| SC-019 | (iii) | `build_computation_handle_from_binding` | `src/computations/pkg.generated.mbti:15` | 签名含 &ComputationHandle（D-11） |
| SC-020 | (iii) | `ComputationRegistry::build_handle` | `src/runtime/pkg.generated.mbti:278` | 签名含 &ComputationHandle（D-11） |
| SC-021 | (iii) | `ComputationRegistry::build_handle_from_binding` | `src/runtime/pkg.generated.mbti:279` | 签名含 &ComputationHandle（D-11） |
| SC-022 | (iii) | `ComputationRegistry::register_binding_factory` | `src/runtime/pkg.generated.mbti:282` | 签名含 &ComputationHandle（D-11） |
| SC-023 | (iii) | `ComputationRegistry::register_custom_binding_factory` | `src/runtime/pkg.generated.mbti:283` | 签名含 &ComputationHandle（D-11） |
| SC-024 | (iii) | `ComputationRegistry::register_custom_factory` | `src/runtime/pkg.generated.mbti:284` | 签名含 &ComputationHandle（D-11） |
| SC-025 | (iii) | `ComputationRegistry::register_factory` | `src/runtime/pkg.generated.mbti:285` | 签名含 &ComputationHandle（D-11） |
| SC-026 | (iii) | `ComputationRegistry::register_handle` | `src/runtime/pkg.generated.mbti:286` | 签名含 &ComputationHandle（D-11） |
| SC-027 | (iii) | `ComputationRegistry::registered_handles` | `src/runtime/pkg.generated.mbti:287` | 签名含 &ComputationHandle（D-11） |
| SC-028 | (iii) | `ComputationRegistry::resolve_schema_handles` | `src/runtime/pkg.generated.mbti:288` | 签名含 &ComputationHandle（D-11） |
| SC-029 | (iii) | `ComputationSourceMap::build` | `src/runtime/pkg.generated.mbti:311` | 签名含 &ComputationHandle（D-11） |
| SC-030 | (iii) | `ComputationSourceMap::build_with_schema` | `src/runtime/pkg.generated.mbti:312` | 签名含 &ComputationHandle（D-11） |
| SC-031 | (iii) | `Controller::register_computation` | `src/runtime/pkg.generated.mbti:415` | 签名含 &ComputationHandle（D-11） |
| SC-032 | (iii) | `Controller::register_computation_binding_factory` | `src/runtime/pkg.generated.mbti:416` | 签名含 &ComputationHandle（D-11） |
| SC-033 | (iii) | `Controller::register_computation_factory` | `src/runtime/pkg.generated.mbti:417` | 签名含 &ComputationHandle（D-11） |
| SC-034 | (iii) | `Controller::register_custom_computation_binding_factory` | `src/runtime/pkg.generated.mbti:419` | 签名含 &ComputationHandle（D-11） |
| SC-035 | (iii) | `Controller::register_custom_computation_factory` | `src/runtime/pkg.generated.mbti:420` | 签名含 &ComputationHandle（D-11） |
| SC-036 | (iii) | `Controller::resolved_handles` | `src/runtime/pkg.generated.mbti:432` | 签名含 &ComputationHandle（D-11） |
| SC-037 | (iii) | `Scheduler::new` | `src/runtime/pkg.generated.mbti:711` | 签名含 &ComputationHandle（D-11）；Scheduler 的公开方法（D-11） |
| SC-038 | (iii) | `Scheduler::new_with_schema` | `src/runtime/pkg.generated.mbti:712` | 签名含 &ComputationHandle（D-11）；Scheduler 的公开方法（D-11） |
| SC-039 | (iii) | `type ComputationBindingBuilder` | `src/runtime/pkg.generated.mbti:867` | 签名含 &ComputationHandle（D-11） |
| SC-040 | (iii) | `type ComputationBuilder` | `src/runtime/pkg.generated.mbti:869` | 签名含 &ComputationHandle（D-11） |
| SC-041 | (iii) | `Scheduler::last_routed_candidate_count` | `src/runtime/pkg.generated.mbti:709` | Scheduler 的公开方法（D-11） |
| SC-042 | (iii) | `Scheduler::last_routed_computation_ids` | `src/runtime/pkg.generated.mbti:710` | Scheduler 的公开方法（D-11） |

### 3.4 (iv) 计算输出变体

| 编号 | 来源 | 符号 | 位置 | 到达的汇点 / 交出的句柄 |
|---|---|---|---|---|
| OV-001 | (iv) | `ComputationOutput::Value(@driver.SqlValue)` | `src/runtime/pkg.generated.mbti:267` | 计算交给内核应用的输出变体（D-13、R-10） |
| OV-002 | (iv) | `ComputationOutput::RecordPatch(Map[String, @driver.SqlValue])` | `src/runtime/pkg.generated.mbti:268` | 计算交给内核应用的输出变体（D-13、R-10） |
| OV-003 | (iv) | `ComputationOutput::Mutations(Array[@storage.RecordMutationEvent])` | `src/runtime/pkg.generated.mbti:269` | 计算交给内核应用的输出变体（D-13、R-10） |
| OV-004 | (iv) | `ComputationOutput::Skip` | `src/runtime/pkg.generated.mbti:270` | 计算交给内核应用的输出变体（D-13、R-10） |
| OV-005 | (iv) | `ComputationOutput::AsyncScheduled(@json.Json)` | `src/runtime/pkg.generated.mbti:271` | 计算交给内核应用的输出变体（D-13、R-10） |
| OV-006 | (iv) | `ComputationOutput::FullRecomputeFallback(String)` | `src/runtime/pkg.generated.mbti:272` | 计算交给内核应用的输出变体（D-13、R-10） |
| OV-007 | (iv) | `AsyncComputeOutcome::SyncValue(@driver.SqlValue)` | `src/async_computations/pkg.generated.mbti:107` | 计算交给内核应用的输出变体（D-13、R-10） |
| OV-008 | (iv) | `AsyncComputeOutcome::SyncEntityRecords(Array[Map[String, @driver.SqlValue]])` | `src/async_computations/pkg.generated.mbti:108` | 计算交给内核应用的输出变体（D-13、R-10） |
| OV-009 | (iv) | `AsyncComputeOutcome::SyncRelationLinks(Array[AsyncRelationLink])` | `src/async_computations/pkg.generated.mbti:109` | 计算交给内核应用的输出变体（D-13、R-10） |
| OV-010 | (iv) | `AsyncComputeOutcome::SyncMutations(Array[@storage.RecordMutationEvent])` | `src/async_computations/pkg.generated.mbti:110` | 计算交给内核应用的输出变体（D-13、R-10） |
| OV-011 | (iv) | `AsyncComputeOutcome::Resolved(result~ : @json.Json, args~ : @json.Json)` | `src/async_computations/pkg.generated.mbti:111` | 计算交给内核应用的输出变体（D-13、R-10） |
| OV-012 | (iv) | `AsyncComputeOutcome::Async(args~ : @json.Json, freshness_key~ : String?)` | `src/async_computations/pkg.generated.mbti:112` | 计算交给内核应用的输出变体（D-13、R-10） |
| OV-013 | (iv) | `AsyncComputeOutcome::Skip` | `src/async_computations/pkg.generated.mbti:113` | 计算交给内核应用的输出变体（D-13、R-10） |
| OV-014 | (iv) | `AsyncReturnApplyResult::Value(@driver.SqlValue)` | `src/async_computations/pkg.generated.mbti:132` | 计算交给内核应用的输出变体（D-13、R-10） |
| OV-015 | (iv) | `AsyncReturnApplyResult::EntityRecords(Array[Map[String, @driver.SqlValue]])` | `src/async_computations/pkg.generated.mbti:133` | 计算交给内核应用的输出变体（D-13、R-10） |
| OV-016 | (iv) | `AsyncReturnApplyResult::RelationLinks(Array[AsyncRelationLink])` | `src/async_computations/pkg.generated.mbti:134` | 计算交给内核应用的输出变体（D-13、R-10） |
| OV-017 | (iv) | `AsyncReturnApplyResult::Mutations(Array[@storage.RecordMutationEvent])` | `src/async_computations/pkg.generated.mbti:135` | 计算交给内核应用的输出变体（D-13、R-10） |
| OV-018 | (iv) | `AsyncReturnApplyResult::NoOp` | `src/async_computations/pkg.generated.mbti:136` | 计算交给内核应用的输出变体（D-13、R-10） |

### 3.5 (v) 异步定义的 id 与任务表名使用点中不在前几节的

| 编号 | 来源 | 符号 | 位置 | 到达的汇点 / 交出的句柄 |
|---|---|---|---|---|
| AD-001 | (v) | `resolve_task_table_name` | `src/async_computations/ddl.mbt:5` | 异步定义的 id / 任务表名使用点：src/async_computations/ddl.mbt:5 |
| AD-002 | (v) | `AsyncComputationEngine::register` | `src/async_computations/engine.mbt:33` | 异步定义的 id / 任务表名使用点：src/async_computations/engine.mbt:37, src/async_computations/engine.mbt:42, src/async_computations/engine.mbt:43, src/async_computations/engine.mbt:45, src/async_computations/engine.mbt:59, src/async_computations/engine.mbt:60 |
| AD-003 | (v) | `AsyncComputationEngine::task_table_name` | `src/async_computations/engine.mbt:98` | 异步定义的 id / 任务表名使用点：src/async_computations/engine.mbt:102 |
| AD-004 | (v) | `AsyncComputationEngine::registered_computation_ids` | `src/async_computations/engine.mbt:107` | 异步定义的 id / 任务表名使用点：src/async_computations/engine.mbt:110 |
| AD-005 | (v) | `insert_pending_task_in_tx（非 pub）` | `src/async_computations/engine.mbt:159` | 异步定义的 id / 任务表名使用点：src/async_computations/engine.mbt:226, src/async_computations/engine.mbt:234, src/async_computations/engine.mbt:275, src/async_computations/engine.mbt:283 |
| AD-006 | (v) | `AsyncComputationEngine::list_tasks` | `src/async_computations/engine.mbt:468` | 异步定义的 id / 任务表名使用点：src/async_computations/engine.mbt:473 |
| AD-007 | (v) | `AsyncComputationEngine::find_task` | `src/async_computations/engine.mbt:497` | 异步定义的 id / 任务表名使用点：src/async_computations/engine.mbt:503 |
| AD-008 | (v) | `cleanup_single_task_table_in_tx（非 pub）` | `src/async_computations/engine.mbt:933` | 异步定义的 id / 任务表名使用点：src/async_computations/engine.mbt:1131, src/async_computations/engine.mbt:1136 |
| AD-009 | (v) | `execute_compute_outcome_in_tx（非 pub）` | `src/async_computations/handle.mbt:284` | 异步定义的 id / 任务表名使用点：src/async_computations/handle.mbt:325 |
| AD-010 | (v) | `impl @runtime.ComputationHandle for AsyncComputationHandle :: id` | `src/async_computations/handle.mbt:389` | 异步定义的 id / 任务表名使用点：src/async_computations/handle.mbt:390 |
| AD-011 | (v) | `impl @runtime.ComputationHandle for AsyncComputationHandle :: resolve_target_ids` | `src/async_computations/handle.mbt:481` | 异步定义的 id / 任务表名使用点：src/async_computations/handle.mbt:489 |

### 3.6 (vi) 存储写方法（机械派生的一组）

| 编号 | 来源 | 符号 | 位置 | 到达的汇点 / 交出的句柄 |
|---|---|---|---|---|
| SW-001 | (vi) | `ERStorage::atomic_compare_and_set` | `src/storage/atomic.mbt:682` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） |
| SW-002 | (vi) | `ERStorage::atomic_compare_and_set_global` | `src/storage/atomic.mbt:766` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） |
| SW-003 | (vi) | `ERStorage::atomic_compare_and_set_global_in_tx` | `src/storage/atomic.mbt:743` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） |
| SW-004 | (vi) | `ERStorage::atomic_compare_and_set_in_tx` | `src/storage/atomic.mbt:443` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） |
| SW-005 | (vi) | `ERStorage::atomic_delta` | `src/storage/concurrency_primitives.mbt:1948` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） |
| SW-006 | (vi) | `ERStorage::atomic_delta_in_tx` | `src/storage/concurrency_primitives.mbt:1645` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） |
| SW-007 | (vi) | `ERStorage::atomic_increment` | `src/storage/atomic.mbt:421` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） |
| SW-008 | (vi) | `ERStorage::atomic_increment_global` | `src/storage/atomic.mbt:726` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） |
| SW-009 | (vi) | `ERStorage::atomic_increment_global_in_tx` | `src/storage/atomic.mbt:709` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） |
| SW-010 | (vi) | `ERStorage::atomic_increment_in_tx` | `src/storage/atomic.mbt:144` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） |
| SW-011 | (vi) | `ERStorage::claim_dispatch_idempotency_in_tx` | `src/storage/idempotency.mbt:221` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） |
| SW-012 | (vi) | `ERStorage::compare_and_set_record` | `src/storage/concurrency_primitives.mbt:459` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） |
| SW-013 | (vi) | `ERStorage::compare_and_set_record_in_tx` | `src/storage/concurrency_primitives.mbt:85` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） |
| SW-014 | (vi) | `ERStorage::compare_and_set_relation` | `src/storage/concurrency_primitives.mbt:760` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） |
| SW-015 | (vi) | `ERStorage::compare_and_set_relation_in_tx` | `src/storage/concurrency_primitives.mbt:504` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） |
| SW-016 | (vi) | `ERStorage::create` | `src/storage/er_storage.mbt:5172` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） |
| SW-017 | (vi) | `ERStorage::create_batch` | `src/storage/er_storage.mbt:5204` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） |
| SW-018 | (vi) | `ERStorage::create_batch_in_tx` | `src/storage/er_storage.mbt:965` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） |
| SW-019 | (vi) | `ERStorage::create_in_tx` | `src/storage/er_storage.mbt:628` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） |
| SW-020 | (vi) | `ERStorage::create_relation` | `src/storage/er_storage.mbt:5309` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） |
| SW-021 | (vi) | `ERStorage::create_relation_in_tx` | `src/storage/er_storage.mbt:4139` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） |
| SW-022 | (vi) | `ERStorage::create_with_relations` | `src/storage/relation_writes.mbt:1582` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） |
| SW-023 | (vi) | `ERStorage::create_with_relations_in_tx` | `src/storage/relation_writes.mbt:1547` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） |
| SW-024 | (vi) | `ERStorage::delete` | `src/storage/er_storage.mbt:5276` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） |
| SW-025 | (vi) | `ERStorage::delete_beyond_cap_window_in_tx` | `src/storage/rich_queries.mbt:1760` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） |
| SW-026 | (vi) | `ERStorage::delete_dispatch_idempotency_entries_in_tx` | `src/storage/idempotency.mbt:496` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） |
| SW-027 | (vi) | `ERStorage::delete_in_tx` | `src/storage/er_storage.mbt:3203` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） |
| SW-028 | (vi) | `ERStorage::delete_relation` | `src/storage/er_storage.mbt:5344` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） |
| SW-029 | (vi) | `ERStorage::delete_relation_in_tx` | `src/storage/er_storage.mbt:4488` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） |
| SW-030 | (vi) | `ERStorage::ensure_record_by_key_in_tx` | `src/storage/concurrency_primitives.mbt:1192` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） |
| SW-031 | (vi) | `ERStorage::finish_dispatch_idempotency_in_tx` | `src/storage/idempotency.mbt:336` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） |
| SW-032 | (vi) | `ERStorage::lock_global_key_in_tx` | `src/storage/global_state.mbt:277` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） |
| SW-033 | (vi) | `ERStorage::set_global_value` | `src/storage/global_state.mbt:360` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） |
| SW-034 | (vi) | `ERStorage::set_global_value_in_tx` | `src/storage/global_state.mbt:344` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） |
| SW-035 | (vi) | `ERStorage::update` | `src/storage/er_storage.mbt:5238` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） |
| SW-036 | (vi) | `ERStorage::update_in_tx` | `src/storage/er_storage.mbt:2753` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） |
| SW-037 | (vi) | `ERStorage::update_relation` | `src/storage/relation_writes.mbt:693` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） |
| SW-038 | (vi) | `ERStorage::update_relation_by_id` | `src/storage/relation_writes.mbt:795` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） |
| SW-039 | (vi) | `ERStorage::update_relation_by_id_in_tx` | `src/storage/relation_writes.mbt:729` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） |
| SW-040 | (vi) | `ERStorage::update_relation_in_tx` | `src/storage/relation_writes.mbt:407` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） |
| SW-041 | (vi) | `ERStorage::update_with_relations` | `src/storage/relation_writes.mbt:1877` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） |
| SW-042 | (vi) | `ERStorage::update_with_relations_in_tx` | `src/storage/relation_writes.mbt:1615` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） |
| SW-043 | (vi) | `ERStorage::upsert_by_key` | `src/storage/concurrency_primitives.mbt:1486` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） |
| SW-044 | (vi) | `ERStorage::upsert_by_key_in_tx` | `src/storage/concurrency_primitives.mbt:811` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） |

### 3.7 (vi) 旁注：storage 包内只到达非 DML execute 的公开方法

| 编号 | 来源 | 符号 | 位置 | 到达的汇点 / 交出的句柄 |
|---|---|---|---|---|
| SN-001 | (vi) 旁注 | `ERStorage::find` | `src/storage/er_storage.mbt:5100` | storage 包内只到达非 DML 的 execute（DDL 或会话设置） |
| SN-002 | (vi) 旁注 | `ERStorage::find_in_tx` | `src/storage/er_storage.mbt:2496` | storage 包内只到达非 DML 的 execute（DDL 或会话设置） |
| SN-003 | (vi) 旁注 | `ERStorage::find_one` | `src/storage/er_storage.mbt:5142` | storage 包内只到达非 DML 的 execute（DDL 或会话设置） |
| SN-004 | (vi) 旁注 | `ERStorage::find_one_in_tx` | `src/storage/er_storage.mbt:2535` | storage 包内只到达非 DML 的 execute（DDL 或会话设置） |
| SN-005 | (vi) 旁注 | `ERStorage::find_page` | `src/storage/rich_queries.mbt:1636` | storage 包内只到达非 DML 的 execute（DDL 或会话设置） |
| SN-006 | (vi) 旁注 | `ERStorage::find_page_in_tx` | `src/storage/rich_queries.mbt:1597` | storage 包内只到达非 DML 的 execute（DDL 或会话设置） |
| SN-007 | (vi) 旁注 | `ERStorage::setup` | `src/storage/er_storage.mbt:527` | storage 包内只到达非 DML 的 execute（DDL 或会话设置） |
