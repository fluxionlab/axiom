# A6b：每行的归类、判断的计数、引到的声明

验收者先自己裁定，再打开本文件：它写着归类。声明在 `b6663a91` 的 `src/`，表由 `rows.py` 从 `checks.txt` 得出；trait 实现的方法只写方法名。

| 行 | 归类 | 判断 | 引到的声明 |
|---|---|---|---|
| OV-005 | 由声明驱动的框架写 | 1 | `runtime/protocol.mbt`：`ComputationOutput`、`ComputationContext::lend`、`ComputationContext::write`、`ComputationRegistry::resolve_schema_handles`；`runtime/pkg.generated.mbti`：`ComputationOutput`、`ComputationRegistry::register_handle`、`Controller::register_computation`；`runtime/scheduler.mbt`：`apply_computation_output`、`tell_async_scheduled`、`Scheduler::propagate_with_async_hooks`；`runtime/write_authorization.mbt`：`authorize_computation_write`；`runtime/async_hook.mbt`：`notify_async_scheduled`；`migration/recompute_executor.mbt`：`apply_migration_computation_output_in_tx` |
| TR-093 | 由声明驱动的框架写 | 2 | `migration/migrate.mbt`：`MigrationEngine::migrate`、`MigrationEngine::migrate_with_lock`；`migration/lock.mbt`：`migration_lock_table_name`；`migration/run_state.mbt`：`migration_run_state_table_name`、`migration_op_log_table_name`；`migration/manifest.mbt`：`save_migration_manifest_in_tx`；`migration/diff.mbt`：`plan_migration_schema`；`migration/ddl_executor.mbt`：`apply_pre_recompute_ddl_with_op_log`、`apply_pre_recompute_constraint_cleanup_in_tx`、`ensure_entity_identity_indexes_in_tx`、`reconcile_post_recompute_constraints_in_tx`、`reconcile_post_recompute_managed_indexes_in_tx`、`assert_and_drop_empty_fact_tables_in_tx`；`migration/column_promotion.mbt`：`execute_sqlite_table_evolution_with_op_log`、`apply_postgres_table_evolution_in_tx`；`migration/diff_validation.mbt`：`validate_approved_diff_pure`；`migration/recompute_executor.mbt`：`apply_fact_backfill_row_in_tx`、`seed_scoped_sequences_in_tx`、`write_migration_scalar_value_in_tx`、`invalidate_async_task_table_by_name_in_tx`、`run_migration_recomputations_in_tx`、`resolve_default_backfill_value`；`migration/set_backfill.mbt`：`try_backfill_fact_property_set_sql_in_tx`、`try_recompute_lookup_set_sql_in_tx`、`try_recompute_abelian_agg_set_sql_in_tx`、`try_recompute_extremum_set_sql_in_tx`；`migration/computation_writes.mbt`：`rebuilt_computation_owner`、`authorize_rebuild_write`、`write_computation_columns_in_tx`、`delete_computation_rows_in_tx`；`runtime/write_authorization.mbt`：`authorize_computation_write`；`migration/computation_succession.mbt`：`delete_rows_of_replaced_computation_in_tx`、`clear_computation_state_in_tx`、`clear_waiting_timers_in_tx`；`migration/state_machine_migration.mbt`：`write_persisted_sm_state_in_tx`、`resolve_remapped_sm_output_value`；`migration/keyset_batch.mbt`：`run_batched_short_tx_phase2`；`runtime/protocol.mbt`：`ComputationContext::lend`、`ComputationContext::write`、`ComputationContext::schedule_timer`、`ComputationRegistry::resolve_schema_handles`；`runtime/pkg.generated.mbti`：`ComputationRegistry::register_handle`、`Controller::register_computation` |
| HX-114 | 由声明驱动的框架写 | 3 | `migration/setup_acceptance.mbt`：`MigrationEngine::as_setup_hook`、`MigrationSetupHook`、`before_setup`、`MigrationSetupHook::last_error`、`MigrationSetupHook::last_mode`；`migration/pkg.generated.mbti`：`MigrationEngine::as_setup_hook` |
| HX-115 | 由声明驱动的框架写 | 4 | `migration/setup_acceptance.mbt`：`MigrationEngine::new`、`MigrationEngine`、`MigrationEngine::build_manifest`；`migration/pkg.generated.mbti`：`MigrationEngine::new` |
| HX-198 | 非人口成员 | 5 | `runtime/protocol.mbt`：`on_registered`、`RuntimeHook`；`async_computations/outbox.mbt`：`on_registered`；`async_computations/external_process.mbt`：`on_registered`；`async_computations/scheduled_trigger.mbt`：`on_registered`；`async_computations/engine_schema.mbt`：`EngineSchema::registered_at`；`runtime/pkg.generated.mbti`：`RuntimeHook` |
| HX-199 | 非人口成员 | 5 | `runtime/protocol.mbt`：`on_registered`、`PiiErasureHook`；`async_computations/outbox.mbt`：`on_registered`；`async_computations/engine_schema.mbt`：`EngineSchema::registered_at`；`runtime/pkg.generated.mbti`：`PiiErasureHook` |
| HX-200 | 非人口成员 | 6 | `core/pkg.generated.mbti`：`ComputationBinding::computation_id`；`core/open_schema.mbt`：`ComputationBinding::computation_id` |
| HX-201 | 非人口成员 | 7 | `runtime/pkg.generated.mbti`：`is_hard_deletion_truthy`；`runtime/scheduler.mbt`：`is_hard_deletion_truthy` |
| HX-202 | 非人口成员 | 8 | `runtime/pkg.generated.mbti`：`RuntimeError`；`runtime/errors.mbt`：`RuntimeError` |
| HX-204 | 交互之内的写（属第 2、3 项） | 9 | `runtime/controller.mbt`：`ActionWriteContext::schedule_erase_subject`、`ActionWriteContext`、`Controller::execute_dispatch_attempt_in_tx_inner`；`runtime/compliance.mbt`：`Controller::erase_subject_in_tx`；`runtime/pkg.generated.mbti`：`ActionWriteContext::schedule_erase_subject` |
| HX-206 | 非人口成员 | 10 | `async_computations/ddl.mbt`：`other_event_names`、`task_table_event_name_collision`；`async_computations/pkg.generated.mbti`：`task_table_event_name_collision` |
| TR-140 | 本项关闭（处置：加闸） | 不计 | `runtime/pkg.generated.mbti`：`Controller::claim_idempotency_in_tx` |
| TR-141 | 本项关闭（处置：加闸） | 不计 | `runtime/pkg.generated.mbti`：`Controller::finish_idempotency_in_tx` |
| TR-124 | 本项关闭（处置：加闸） | 不计 | `runtime/pkg.generated.mbti`：`Controller::propagate_mutations_in_tx` |
| TR-125 | 本项关闭（处置：加闸） | 不计 | `runtime/pkg.generated.mbti`：`Controller::propagate_mutations_with_phase1_in_tx` |
| TR-126 | 本项关闭（处置：加闸） | 不计 | `runtime/pkg.generated.mbti`：`Controller::notify_before_commit_in_tx` |

判断 5 是孪生：同名同形的方法，分属两个开放 trait。「不计」的五行由契约 1 B (3) 的命令判定，D-04 点了它们的名。合计 10 个判断、16 行。

引到的位置没有一个在 `src/runtime/context_tx.mbt` 或 `src/runtime/loan.mbt` 里。

合入时要重核的行：

- OV-005、TR-093 间接靠借出的上下文成立，写了 `ComputationContext::lend` 与 `ComputationContext::write`（`src/runtime/protocol.mbt:292`、`:321`）。TR-093 另引 `ComputationContext::schedule_timer`（`:624`）。这两个声明的文字没有变、而 `Loan` 或 `ContextTx` 变了时，也请重核这两行。
- HX-115 靠 TR-086、TR-087、TR-093、TR-095、TR-096 的归类与「不带前提」，HX-114 靠 TR-097 的；所引的行重核后有变时，这两行跟着重核。
- HX-204 引到的 `Controller::execute_dispatch_attempt_in_tx_inner` 很长，文字变了时只需看造上下文与执行清单的两处（`src/runtime/controller.mbt:3642`、`:3748`）。
