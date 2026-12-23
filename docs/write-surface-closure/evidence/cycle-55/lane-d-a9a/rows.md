# A9 第一部分：每行的归类、判断的计数、引到的声明

验收者先自己裁定，再打开本文件：它写着归类。声明都在 `b6663a91` 的 `src/`，`T::m` 是方法。

| 行 | 归类 | 判断 | 引到的声明（除本行自己的定义） |
|---|---|---|---|
| HX-131 | 由声明驱动的框架写 | 1 | `settle_external_process`（TR-019） |
| HX-140 | 由声明驱动的框架写 | 2 | `ComputationRegistry::register_declared_handle` |
| HX-141 | 由声明驱动的框架写 | 3 | `ComputationRegistry::resolve_schema_handles`、`ComputationOwner::of_handle`、`authorize_computation_write`、`apply_record_patch_in_tx`、`apply_computation_output`、`Scheduler::initialize_all_with_async_hooks`、`Scheduler::propagate_with_async_hooks` |
| HX-142 | 非人口成员 | 4，去留另计在 12 | `declared_async_computation` |
| HX-143 | 非人口成员 | 4 | 无 |
| HX-144 | 非人口成员 | 4，放置另计在 12 | `other_table_names`、`collision_with_tables` |
| HX-145 | 由声明驱动的框架写 | 5 | `ControllerBoundHook`、`AsyncComputationEngine::complete_task_as_worker`、`AsyncComputationEngine::bound_refusal`、`Controller::register_declared_computation` |
| HX-146 | 本项关闭（处置：删除） | 6 | `ControllerBoundHook` |
| HX-147 | 非人口成员 | 4，放置另计在 12 | 无 |
| HX-148 | 非人口成员 | 4，放置另计在 12 | 无 |
| HX-149 | 非人口成员 | 7 | 无 |
| HX-150 | 没有裁 | 0 | |
| HX-151 | 非人口成员 | 8 | 无 |
| HX-152 | 非人口成员 | 9 | 无 |
| HX-153 | 非人口成员 | 4 | 无 |
| HX-156 | 非人口成员 | 10 | 无（符号已不存在） |
| HX-157 至 HX-160 | 非人口成员 | 4 | `ERStorage::refuse_older_state`、`ERStorage::admit_key`、`ERStorage::clear_internal_state_in_tx`（说明同文件里的语句不在本行） |
| HX-161 至 HX-164 | 非人口成员 | 9 | 无 |
| HX-165 | 非人口成员 | 9 | `ComputationContext::new`、`Controller::rebuild_context`（接口行） |
| HX-166、HX-168 | 非人口成员 | 4 | 无 |
| HX-167 | 由声明驱动的框架写 | 11 | `ComputationContext::new`、`Controller::rebuild_context`（接口行）、`authorize_computation_write`，与 HX-141 相同的两个调度器方法，迁移一侧的 `run_batched_short_tx_phase2`、`run_migration_recomputations_in_tx` |

判断 4 是孪生：不发语句的公开函数，各行只差命令给出的事实。判断 9 是孪生：类型与变体。判断 12 是放置与去留（N-71 (3)、N-74、N-89 (4)）。合计 12。
