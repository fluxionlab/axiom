# A2b：每行的归类、判断的计数、引到的声明

验收者先自己裁定，再打开本文件：它写着归类。声明在 `b6663a91` 的 `src/`，由 `check.py` 按每个位置所在的声明得出；trait 实现的方法只写方法名。

| 行 | 归类 | 判断 | 引到的声明 |
|---|---|---|---|
| TR-036 | 由声明驱动的框架写 | 1 | `async_computations/scheduled_trigger.mbt`：`on_schedule_timer`、`cancel_scheduled_trigger_by_key_in_tx`、`upsert_scheduled_trigger_in_tx`；`async_computations/managed_effects_ddl.mbt`：`scheduled_trigger_table_name`、`compile_scheduled_trigger_ddl`；`runtime/protocol.mbt`：`ComputationContext::require_own_timer`、`ComputationContext::own_timer`；`runtime/write_authorization.mbt`：`authorize_computation_write`；`async_computations/engine_schema.mbt`：`EngineSchema::declared_for` |
| TR-038 | 由声明驱动的框架写 | 2 | `async_computations/scheduled_trigger.mbt`：`ScheduledTriggerEngine::drain_due_triggers`、`claim_due_triggers_in_tx`、`mark_trigger_status_in_tx`、`save_trigger_dispatch_progress`、`reschedule_trigger_via_defer_signal`、`ScheduledTriggerEngine::record_trigger_failure`、`ScheduledTriggerEngine::execute_spec_trigger_atomic`、`ScheduledTriggerEngine::execute_spec_trigger_with_dispatch`、`ScheduledTriggerEngine::execute_external_process_timeout_trigger`、`external_process_settled_dict_key`、`propagate_trigger_events_in_tx`；`async_computations/engine_schema.mbt`：`EngineSchema::bound_to`、`EngineSchema::require`；`async_computations/managed_effects_ddl.mbt`：`scheduled_trigger_table_name`；`async_computations/field_patch_eval.mbt`：`eval_field_patches`；`core/compile.mbt`：`validate_scheduled_triggers`、`validate_external_processes`；`storage/concurrency_primitives.mbt`：`ERStorage::compare_and_set_record_in_tx_inner` |
| TR-039 | 由声明驱动的框架写 | 3 | `async_computations/scheduled_trigger.mbt`：`drain_due_triggers` |
| TR-006 | 由声明驱动的框架写 | 4 | `facade.mbt`：`ManagedRuntime::drain_due_triggers` |
| TR-023 | 由声明驱动的框架写 | 5 | `async_computations/managed_worker.mbt`：`ManagedWorker::poll_triggers_once` |
| TR-024 | 由声明驱动的框架写 | 6 | `async_computations/managed_worker.mbt`：`ManagedWorker::tick_once` |
| TR-016 | 由声明驱动的框架写 | 7 | `async_computations/external_process.mbt`：`after_propagation_before_finalize`；`runtime/protocol.mbt`：`ComputationContext::advance_external_process_fence`、`ComputationContext::for_runtime_hook`；`runtime/write_authorization.mbt`：`authorize_computation_write`；`async_computations/engine_schema.mbt`：`EngineSchema::declared_for`；`runtime/controller.mbt`：`Controller::ask_phase1_hooks` |
| TR-014 | 由声明驱动的框架写 | 8 | `async_computations/engine.mbt`：`AsyncComputationEngine::cleanup_async_tasks`、`AsyncComputationEngine::admit_all`、`AsyncComputationEngine::register`、`admission_refusal`、`pin_refusal`、`collision_refusal`、`controller_tables` |
| AD-008 | 由声明驱动的框架写 | 9 | `async_computations/engine.mbt`：`cleanup_single_task_table_in_tx`、`AsyncComputationEngine::cleanup_async_tasks`、`AsyncComputationEngine::register`、`admission_refusal`、`pin_refusal`、`collision_refusal`、`controller_tables` |
| AD-006 | 由声明驱动的框架写 | 10 | `async_computations/engine.mbt`：`AsyncComputationEngine::list_tasks`、`AsyncComputationEngine::bound_entry`、`AsyncComputationEngine::bound_refusal`、`AsyncComputationEngine::register`、`admission_refusal`、`pin_refusal`、`collision_refusal`、`controller_tables` |
| AD-007 | 由声明驱动的框架写 | 10 | `async_computations/engine.mbt`：`AsyncComputationEngine::find_task`、`AsyncComputationEngine::bound_entry`、`AsyncComputationEngine::bound_refusal`、`AsyncComputationEngine::register`、`admission_refusal`、`pin_refusal`、`collision_refusal`、`controller_tables` |
| AD-010 | 由声明驱动的框架写 | 11 | `async_computations/handle.mbt`：`id`；`runtime/write_authorization.mbt`：`ComputationOwner::of_handle`、`authorize_computation_write`；`runtime/protocol.mbt`：`ComputationRegistry::resolve_schema_handles`、`ComputationRegistry::build_handle_from_binding`、`ComputationRegistry::register_handle` |
| AD-011 | 由声明驱动的框架写 | 12 | `async_computations/handle.mbt`：`resolve_target_ids`、`lend_to_definition`；`runtime/scheduler.mbt`：`resolve_target_hosts`、`Scheduler::propagate_with_async_hooks`；`runtime/protocol.mbt`：`ComputationRegistry::resolve_schema_handles`、`ComputationRegistry::build_handle_from_binding`；`runtime/write_authorization.mbt`：`authorize_computation_write` |

判断 10 是孪生：两个读方法，只差取全部行还是按 id 取一行。合计 12 个判断、13 行。

引到的声明没有一个在 `src/runtime/context_tx.mbt` 或 `src/runtime/loan.mbt` 里（`checks.txt` 末尾）。
