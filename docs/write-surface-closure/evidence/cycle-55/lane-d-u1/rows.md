# U1：每行的归类、处置、判断的计数、所依的决定、引到的声明

验收者先自己裁定，再打开本文件：它写着归类。声明在 `3292a25a` 的 `src/`，表由 `rows.py` 从 `checks.txt` 得出；trait 实现的方法只写方法名。

| 行 | 归类 | 处置 | 判断 | 所依的决定 | 引到的声明 |
|---|---|---|---|---|---|
| HX-142 | 非人口成员 | 不适用 | 1 | 账本 N-222 (3) | `runtime/pkg.generated.mbti`：`schema_declares_async_computation_on` |
| HX-155 | 内核跨包管道 | 加闸（加能力参数） | 2 | TR-163；D-19 | `runtime/pkg.generated.mbti`：`ComputationContext::advance_external_process_fence`；`runtime/protocol.mbt`：`ComputationContext::advance_external_process_fence` |
| HX-185 | 内核跨包管道 | 加闸（加能力参数） | 2 | HX-052；D-04 | `runtime/pkg.generated.mbti`：`ComputationContext::new`；`runtime/protocol.mbt`：`ComputationContext::new` |
| HX-186 | 由声明驱动的框架写 | 不关闭 | 2 | TR-145；D-19 | `runtime/pkg.generated.mbti`：`ComputationContext::schedule_timer`；`runtime/protocol.mbt`：`ComputationContext::schedule_timer` |
| HX-187 | 由声明驱动的框架写 | 不关闭 | 2 | TR-146；D-19 | `runtime/protocol.mbt`：`ComputationContext::own_state_key`、`ComputationContext::lock_internal_state`；`runtime/pkg.generated.mbti`：`ComputationContext::lock_internal_state` |
| HX-189 | 由声明驱动的框架写 | 不关闭 | 2 | TR-148；D-19 | `runtime/protocol.mbt`：`ComputationContext::own_state_key`、`ComputationContext::atomic_compare_and_set_internal_state`；`runtime/pkg.generated.mbti`：`ComputationContext::atomic_compare_and_set_internal_state` |
| HX-190 | 由声明驱动的框架写 | 不关闭 | 2 | TR-149；D-19 | `runtime/protocol.mbt`：`ComputationContext::own_state_key`、`ComputationContext::atomic_increment_internal_state`；`runtime/pkg.generated.mbti`：`ComputationContext::atomic_increment_internal_state` |
| HX-172 | 由声明驱动的框架写 | 不关闭 | 3 | 契约 1 B (7)，P-1 口径 (a) | `runtime/write_authorization.mbt`：`ComputationContext::authorize_write`；`runtime/protocol.mbt`：`ComputationContext::own_state_key`、`ComputationContext::get_internal_state`；`runtime/pkg.generated.mbti`：`ComputationContext::get_internal_state` |
| HX-205 | 内核跨包管道 | 加闸（加能力参数） | 4 | P-4 (b)，D-04；账本 N-177 (5) | `runtime/protocol.mbt`：`ComputationContext::lend`；`computations/trace_and_callbacks.mbt`：`lend_to`；`async_computations/handle.mbt`：`lend_to_definition`；`runtime/pkg.generated.mbti`：`ComputationContext::lend` |
| HX-209 | 非人口成员 | 不适用 | 5 | 契约 1 B (5) | `runtime/controller.mbt`：`Controller::register_engine_hook`；`runtime/protocol.mbt`：`ComputationContext::schedule_timer`；`runtime/pkg.generated.mbti`：`Controller::register_engine_hook` |
| HX-121 | 由声明驱动的框架写 | 不关闭 | 6 | P-1 口径 (a)，D-11 | `computations/custom.mbt`：`CustomHandle::new`；`computations/trace_and_callbacks.mbt`：`ComputationCallbacks::get_custom_handlers`、`lend_to`；`runtime/scheduler.mbt`：`apply_computation_output`、`authorize_output_write`；`runtime/write_authorization.mbt`：`authorize_computation_write`、`ComputationOwner::of_handle`；`runtime/protocol.mbt`：`ComputationContext::lend`、`ComputationRegistry::build_handle_from_binding`、`ComputationRegistry::resolve_schema_handles`；`runtime/pkg.generated.mbti`：`ComputationRegistry::register_handle`、`Controller::register_computation` |
| HX-123 | 由声明驱动的框架写 | 不关闭 | 6 | P-1 口径 (a)，D-11 | `computations/real_dictionary.mbt`：`RealDictionaryHandle::new`、`RealDictionaryHandle::from_table_map`；`computations/trace_and_callbacks.mbt`：`ComputationCallbacks::get_dictionary_compute`、`ComputationCallbacks::get_dictionary_incremental`、`lend_to`；`runtime/scheduler.mbt`：`apply_computation_output`、`authorize_output_write`；`runtime/write_authorization.mbt`：`authorize_computation_write`、`ComputationOwner::of_handle`；`runtime/protocol.mbt`：`ComputationContext::lend`、`ComputationRegistry::build_handle_from_binding`、`ComputationRegistry::resolve_schema_handles`；`runtime/pkg.generated.mbti`：`ComputationRegistry::register_handle`、`Controller::register_computation` |
| SC-029 | 由声明驱动的框架写 | 不关闭 | 7 | P-1 口径 (a)，D-11 | `runtime/scheduler.mbt`：`ComputationSourceMap::build`、`build_source_map_impl`、`ComputationNode`、`Scheduler`、`Scheduler::new`、`Scheduler::new_with_schema`、`Scheduler::initialize_all_with_async_hooks`、`Scheduler::propagate_with_async_hooks`；`runtime/pkg.generated.mbti`：`Scheduler::new`、`Scheduler::new_with_schema`；`runtime/write_authorization.mbt`：`authorize_computation_write` |
| SC-030 | 由声明驱动的框架写 | 不关闭 | 7 | P-1 口径 (a)，D-11 | `runtime/scheduler.mbt`：`ComputationSourceMap::build_with_schema`、`build_source_map_impl`、`ComputationNode`、`Scheduler`、`Scheduler::new`、`Scheduler::new_with_schema`、`Scheduler::initialize_all_with_async_hooks`、`Scheduler::propagate_with_async_hooks`；`runtime/pkg.generated.mbti`：`Scheduler::new`、`Scheduler::new_with_schema`；`runtime/write_authorization.mbt`：`authorize_computation_write` |
| HX-117 | 本项关闭（处置：保留；前提：TR-165、TR-167 改为私有，TR-166、TR-168 加闸，D-04，M-04） | 保留 | 8 | D-04；契约 1 C 类「只交出句柄」 | `runtime/controller.mbt`：`Controller::initialize_scheduler_only`、`Controller::ensure_scheduler`；`runtime/pkg.generated.mbti`：`Scheduler`、`Scheduler::new`、`Scheduler::new_with_schema`、`Scheduler::initialize_all`、`Scheduler::propagate`、`Scheduler::last_routed_candidate_count`、`Scheduler::last_routed_computation_ids` |
| HX-197 | 由声明驱动的框架写 | 不关闭 | 9 | 契约 1 B (7)，P-1 口径 (a) | `runtime/controller.mbt`：`Controller::ensure_scheduler`、`Controller::build_source_map`；`runtime/scheduler.mbt`：`Scheduler`；`runtime/pkg.generated.mbti`：`Controller::build_source_map` |
| HX-082 | 本项关闭（处置：保留；前提：TR-122–TR-126、TR-133–TR-141、HX-053–HX-055、HX-059、HX-060、HX-116、HX-125、HX-127、HX-203、SC-031 的关闭，D-05，M-04） | 保留 | 10 | P-4 (d)，补充结论四，D-05 | `facade.mbt`：`ManagedRuntime`；`pkg.generated.mbti`：`ManagedRuntime`；`runtime/controller.mbt`：`Controller` |
| HX-083 | 本项关闭（处置：保留；前提：TR-122–TR-126、TR-133–TR-141、HX-053–HX-055、HX-059、HX-060、HX-116、HX-125、HX-127、HX-203、SC-031 的关闭，D-05，M-04） | 保留 | 10 | P-4 (d)，补充结论四，D-05 | `migration/diff.mbt`：`MigrationHandlerContext`；`migration/pkg.generated.mbti`：`MigrationHandlerContext`；`runtime/controller.mbt`：`Controller` |
| HX-087 | 非人口成员 | 不适用 | 11 | 契约 1 C 类「剩下的写分属两类以上」 | `facade.mbt`：`new_managed_controller`、`ManagedRuntime`；`pkg.generated.mbti`：`new_managed_controller`、`ManagedRuntime` |
| HX-005 | 由声明驱动的框架写 | 不关闭 | 12 | P-1 口径 (a)，D-11，D-12 | `async_computations/types.mbt`：`AsyncComputationDef::new`；`async_computations/handle.mbt`：`lend_to_definition`、`resolve_target_ids`、`compute_full`、`compute_incremental`、`execute_compute_outcome_in_tx`；`async_computations/engine.mbt`：`AsyncComputationEngine::handle_async_return`；`runtime/write_authorization.mbt`：`authorize_computation_write`；`runtime/protocol.mbt`：`ComputationRegistry::resolve_schema_handles` |
| TR-147 | 本项关闭（处置：加闸） | 加闸 | 不计 | D-04 | `runtime/pkg.generated.mbti`：`ComputationContext::set_internal_state` |
| HX-188 | 本项关闭（处置：加闸） | 加闸 | 不计 | D-04（同 TR-147） | `runtime/pkg.generated.mbti`：`ComputationContext::set_internal_state`；`runtime/protocol.mbt`：`ComputationContext::set_internal_state` |
| TR-158 | 内核跨包管道 | 加闸（加能力参数） | 不计 | D-11 (iv)，D-04 | `runtime/pkg.generated.mbti`：`ComputationContext::ensure_group_host_by_key`；`runtime/protocol.mbt`：`ComputationContext::ensure_group_host_by_key`；`runtime/write_authorization.mbt`：`authorize_computation_write` |
| HX-154 | 内核跨包管道 | 加闸（加能力参数） | 不计 | D-11 (iv)（同 TR-158） | `runtime/pkg.generated.mbti`：`ComputationContext::ensure_group_host_by_key`；`runtime/protocol.mbt`：`ComputationContext::ensure_group_host_by_key` |
| TR-167 | 本项关闭（处置：改为私有） | 改为私有 | 不计 | D-04；账本 N-253 (2) | `runtime/scheduler.mbt`：`Scheduler::propagate_with_async_hooks` |
| HX-211 | 本项关闭（处置：改为私有） | 改为私有 | 不计 | 账本 N-253 (2)（同 TR-167） | `runtime/pkg.generated.mbti`：`Scheduler::propagate_with_async_hooks`；`runtime/scheduler.mbt`：`Scheduler::propagate_with_async_hooks` |
| HX-210 | 本项关闭（处置：改为私有） | 改为私有 | 不计 | 账本 N-253 (2)（同 TR-165） | `runtime/pkg.generated.mbti`：`Scheduler::initialize_all_with_async_hooks`；`runtime/scheduler.mbt`：`Scheduler::initialize_all_with_async_hooks` |
| HX-207 | 本项关闭（处置：加闸） | 加闸 | 不计 | 账本 N-195 (2) | `storage/pkg.generated.mbti`：`ERStorage::table_map`；`storage/er_storage.mbt`：`ERStorage::table_map` |
| HX-208 | 本项关闭（处置：加闸） | 加闸 | 不计 | 账本 N-195 (2) | `runtime/pkg.generated.mbti`：`ComputationContext::table_map`；`runtime/protocol.mbt`：`ComputationContext::table_map` |

「判断」一栏的数字相同的行是同一个判断；「不计」的 9 行由决定点名、由契约 1 B (2)(3) 的命令判定。合计 29 行、12 个判断。HX-198 另改了「到达」一栏的一处字，归类不变，不计。

判断 2 的六行是同一个问题：符号即原有的一行，基线之后只改了签名，改动有没有使那一行的归类不成立。

两行「保留」的前提：

- HX-117 的前提四行与 HX-082、HX-083 的前提 24 行，`closing_rows.py` 都报已关闭（`facts.txt` 第 1 节）。

附录 H 里这五行的裁定步仍是「M-04 末」，来自 `disposition.py` 的规则：

- HX-082、HX-083 由显式清单定；HX-117 归类栏带前提（L2）；HX-087 取 `ManagedRuntime` 各写方法最晚的一步（L5）。
- HX-005 的 `.mbti` 行含 `AsyncReturnContext`，照 L4 取存储消费者最晚的一步。L4 的理由「经它不剩写」与 HX-005 的依据不是一回事，请 C 路看要不要把这一行除外。
