# 第 46 圈 B 路（M-05 第 (6) 步首批）不取单元的测试文件

主 agent 在 6194e34 上用命令列出，供 B 路取批与合并前核对。两类：

## 一、A 路分支自 ea8c3ce 以来改过或新增的测试文件（git diff --name-only ea8c3ce...claude/charming-noyce-71b73c-lane-a）

- src/async_computations/async_task_table_collision_test.mbt
- src/async_task_table_late_registration_test.mbt
- src/migration/async_task_table_collision_migration_wbtest.mbt
- src/migration/async_task_table_migration_names_wbtest.mbt
- src/migration/async_task_table_retired_name_migration_wbtest.mbt
- src/runtime/record_patch_hard_deletion_declared_test.mbt
- src/runtime/v2_properties_and_routing_test.mbt

## 二、第 (5b) 步要改的测试文件（git grep -lE 'Mutations\(|register_state_mutation|compute_batch_incremental'，测试文件）

- src/async_computations/async_declared_target_test.mbt
- src/async_computations/async_lifecycle_test.mbt
- src/async_computations/external_process_test.mbt
- src/async_computations/managed_effects_generative_fuzz_test.mbt
- src/async_computations/scheduled_trigger_test.mbt
- src/computations/realtime_dict_custom_contract_test.mbt
- src/computations/scoped_sequence_contract_test.mbt
- src/computations/state_machine_contract_test.mbt
- src/computations/v2_routing_and_realtime_perf_test.mbt
- src/event_folded_async_retention_test.mbt
- src/event_folded_erase_test.mbt
- src/event_folded_retention_test.mbt
- src/now_ms_default_insert_paths_test.mbt
- src/runtime/runtime_test.mbt
- src/v2_patch_and_rsm_contracts_test.mbt
