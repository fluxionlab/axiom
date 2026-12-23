# 按行：改了什么、判断、归类

「变过的声明」取自 `carry-before.txt`（派发时主 agent 在 M4 上跑的沿用判定；HX-092、HX-115 是另核的，命令没有报）。「只有位置」一栏的行，话一字未动。

| 行 | 改了的话 | 判断 | 归类 | 变过的声明 |
|---|---|---|---|---|
| TR-007 | 只有位置 | — | 由声明驱动的框架写（不变） | `type Controller` |
| TR-008 | 只有位置 | — | 由声明驱动的框架写（不变） | `type Controller` |
| TR-009 | 只有位置 | — | 由声明驱动的框架写（不变） | `type Controller` |
| TR-010 | 只有位置 | — | 由声明驱动的框架写（不变） | `type Controller` |
| TR-013 | 只有位置 | — | 由声明驱动的框架写（不变） | `type Controller`；`Controller::new`；`ComputationContext::for_runtime_hook`；`Controller::rebuild_context`；`ComputationContext::new`；`ComputationContext::with_full_old_record_entities`；`type ComputationContext` |
| TR-016 | 只有位置 | — | 由声明驱动的框架写（不变） | `ComputationContext::for_runtime_hook` |
| TR-017 | `on_registered` 的调用处：补 `Controller::register_engine_hook`（`:1431`） | 1 | 由声明驱动的框架写（不变） | `Controller::register_hook` |
| TR-026 | `on_registered` 的调用处：补 `Controller::register_engine_hook`（`:1431`） | 1 | 由声明驱动的框架写（不变） | `Controller::register_hook` |
| TR-027 | `on_registered` 的调用处：补 `Controller::register_engine_hook`（`:1431`） | 1 | 由声明驱动的框架写（不变） | `Controller::register_hook` |
| TR-036 | 只有位置 | — | 由声明驱动的框架写（不变） | `resolve_runtime_update_policy`；`ComputationContext::schedule_timer` |
| TR-037 | `on_registered` 的调用处：补 `Controller::register_engine_hook`（`:1431`） | 1 | 由声明驱动的框架写（不变） | `type Controller`；`Controller::new`；`Controller::register_hook` |
| TR-054 | 只有位置 | — | 由声明驱动的框架写（不变） | `type ComputationContext`；`ComputationContext::new`；`Controller::rebuild_context` |
| TR-093 | 只有位置 | — | 由声明驱动的框架写（不变） | `ComputationContext::schedule_timer`；`schema_declares_async_computation_on`；`type ComputationContext`；`type ActionWriteContext` |
| TR-096 | 只有位置 | — | 由声明驱动的框架写（不变） | `Controller::new`；`type Controller` |
| TR-101 | 只有位置 | — | 交互之内的写（属第 2、3 项）（不变） | `type ActionWriteContext`；`Scheduler::propagate_with_async_hooks` |
| TR-127 | TR-167 的归类一句，与「TR-167 的签名带 `@kernel.Cap`，能力由本行铸造」一句 | 5 | 由声明驱动的框架写（不变） | `Scheduler::propagate_with_async_hooks` |
| TR-151 | 只有位置 | — | 由声明驱动的框架写（不变） | `EntityToTableMap::from_schema` |
| TR-152 | 只有位置 | — | 由声明驱动的框架写（不变） | `EntityToTableMap::from_schema` |
| TR-153 | 只有位置 | — | 由声明驱动的框架写（不变） | `EntityToTableMap::from_schema` |
| TR-165 | 「加闸由契约 1 B (3) 判定：签名带 `@kernel.Cap`」改为包内私有，由 1 B (2) 判定 | 4 | 本项关闭：加闸 → 改为私有 | `Scheduler::initialize_all_with_async_hooks` |
| TR-166 | 只有位置 | — | 本项关闭（处置：加闸）（不变） | `Scheduler::initialize_all` |
| TR-168 | 只有位置 | — | 本项关闭（处置：加闸）（不变） | `Scheduler::propagate` |
| HX-088 | 只有位置 | — | 由声明驱动的框架写（不变） | `OutboxEngine::attach` |
| HX-089 | 只有位置 | — | 由声明驱动的框架写（不变） | `ScheduledTriggerEngine::attach` |
| HX-090 | 只有位置 | — | 由声明驱动的框架写（不变） | `ExternalProcessEngine::attach`；`resolve_runtime_update_policy` |
| HX-094 | 只有位置 | — | 由声明驱动的框架写（不变） | `ExternalProcessEngine::attach`；`resolve_runtime_update_policy` |
| HX-096 | 只有位置 | — | 由声明驱动的框架写（不变） | `OutboxEngine::attach` |
| HX-097 | 只有位置 | — | 由声明驱动的框架写（不变） | `ScheduledTriggerEngine::attach`；`ExternalProcessEngine::attach` |
| HX-122 | 只有位置 | — | 由声明驱动的框架写（不变） | `Scheduler::propagate_with_async_hooks` |
| SC-001 | 删去「；公开字段 `source_map`……属主仍取自运行的那个 handle」 | 2 | 由声明驱动的框架写（不变） | `Scheduler::propagate_with_async_hooks`；`Scheduler::initialize_all_with_async_hooks`；`apply_computation_output`；`type Scheduler`；`Controller::new`；`type Controller` |
| SC-002 | 只有位置 | — | 由声明驱动的框架写（不变） | `Scheduler::initialize_all_with_async_hooks`；`Scheduler::propagate_with_async_hooks`；`apply_computation_output` |
| SC-003 | 只有位置 | — | 由声明驱动的框架写（不变） | `Scheduler::propagate_with_async_hooks`；`Scheduler::initialize_all_with_async_hooks`；`apply_computation_output` |
| SC-004 | 只有位置 | — | 由声明驱动的框架写（不变） | `Scheduler::initialize_all_with_async_hooks`；`Scheduler::propagate_with_async_hooks`；`apply_computation_output`；`type Controller` |
| SC-006 | 只有位置 | — | 由声明驱动的框架写（不变） | `ComputationContext::with_full_old_record_entities`；`type ActionWriteContext`；`ComputationContext::new`；`type ComputationContext`；`ComputationContext::schedule_timer` |
| SC-007 | 只有位置 | — | 由声明驱动的框架写（不变） | `Controller::rebuild_context`；`ComputationContext::new`；`ComputationContext::schedule_timer` |
| SC-008 | 只有位置 | — | 由声明驱动的框架写（不变） | `Controller::rebuild_context`；`ComputationContext::new`；`ComputationContext::schedule_timer` |
| SC-009 | 只有位置 | — | 由声明驱动的框架写（不变） | `Controller::rebuild_context`；`ComputationContext::new`；`ComputationContext::schedule_timer` |
| SC-010 | 只有位置 | — | 本项关闭（处置：加闸）（不变） | `ComputationContext::new` |
| SC-011 | 只有位置 | — | 由声明驱动的框架写（不变） | `ComputationContext::with_full_old_record_entities`；`Scheduler::propagate_with_async_hooks` |
| SC-012 | 只有位置 | — | 由声明驱动的框架写（不变） | `ComputationContext::for_runtime_hook` |
| SC-013 | 只有位置 | — | 由声明驱动的框架写（不变） | `Scheduler::initialize_all_with_async_hooks`；`Scheduler::propagate_with_async_hooks` |
| SC-014 | 只有位置 | — | 由声明驱动的框架写（不变） | `Scheduler::initialize_all_with_async_hooks`；`Scheduler::propagate_with_async_hooks` |
| SC-015 | 「本函数自身带 `@kernel.Cap`」改为「本函数是包内私有的」 | 3 | 由声明驱动的框架写（不变） | `Scheduler::initialize_all_with_async_hooks`；`Scheduler::propagate_with_async_hooks` |
| SC-016 | 「本函数自身带 `@kernel.Cap`」改为「本函数是包内私有的」 | 3 | 由声明驱动的框架写（不变） | `Scheduler::propagate_with_async_hooks`；`type Scheduler`；`type Controller` |
| SC-017 | 「本函数自身带 `@kernel.Cap`」改为「本函数是包内私有的」 | 3 | 由声明驱动的框架写（不变） | `Scheduler::propagate_with_async_hooks`；`type Scheduler`；`type Controller` |
| SC-018 | 只有位置 | — | 由声明驱动的框架写（不变） | `ComputationContext::with_full_old_record_entities`；`type ComputationContext`；`Scheduler::propagate_with_async_hooks`；`ComputationContext::new`；`ComputationContext::for_runtime_hook`；`Controller::rebuild_context`；`Scheduler::initialize_all_with_async_hooks`；`apply_computation_output` |
| SC-019 | 只有位置 | — | 由声明驱动的框架写（不变） | `ComputationContext::new`；`Scheduler::propagate_with_async_hooks`；`ComputationContext::with_full_old_record_entities`；`type ComputationContext`；`ComputationContext::for_runtime_hook`；`Controller::rebuild_context`；`Scheduler::initialize_all_with_async_hooks`；`apply_computation_output` |
| SC-020 | 只有位置 | — | 由声明驱动的框架写（不变） | `Scheduler::propagate_with_async_hooks`；`ComputationContext::new`；`ComputationContext::for_runtime_hook`；`Controller::rebuild_context`；`Scheduler::initialize_all_with_async_hooks`；`apply_computation_output`；`ComputationContext::with_full_old_record_entities` |
| SC-021 | 只有位置 | — | 由声明驱动的框架写（不变） | `Scheduler::propagate_with_async_hooks`；`ComputationContext::new`；`ComputationContext::for_runtime_hook`；`Controller::rebuild_context`；`Scheduler::initialize_all_with_async_hooks`；`apply_computation_output`；`ComputationContext::with_full_old_record_entities` |
| SC-022 | 只有位置 | — | 由声明驱动的框架写（不变） | `Scheduler::initialize_all_with_async_hooks`；`Scheduler::propagate_with_async_hooks`；`ComputationContext::new`；`ComputationContext::for_runtime_hook`；`Controller::rebuild_context`；`apply_computation_output`；`ComputationContext::with_full_old_record_entities` |
| SC-023 | 只有位置 | — | 由声明驱动的框架写（不变） | `Scheduler::initialize_all_with_async_hooks`；`Scheduler::propagate_with_async_hooks`；`ComputationContext::new`；`ComputationContext::for_runtime_hook`；`Controller::rebuild_context`；`apply_computation_output`；`ComputationContext::with_full_old_record_entities` |
| SC-024 | 只有位置 | — | 由声明驱动的框架写（不变） | `Scheduler::initialize_all_with_async_hooks`；`Scheduler::propagate_with_async_hooks`；`ComputationContext::new`；`ComputationContext::for_runtime_hook`；`Controller::rebuild_context`；`apply_computation_output`；`ComputationContext::with_full_old_record_entities` |
| SC-025 | 只有位置 | — | 由声明驱动的框架写（不变） | `Scheduler::initialize_all_with_async_hooks`；`Scheduler::propagate_with_async_hooks`；`ComputationContext::new`；`ComputationContext::for_runtime_hook`；`Controller::rebuild_context`；`apply_computation_output`；`ComputationContext::with_full_old_record_entities` |
| SC-027 | 只有位置 | — | 由声明驱动的框架写（不变） | `Scheduler::propagate_with_async_hooks`；`Scheduler::initialize_all_with_async_hooks`；`ComputationContext::new`；`ComputationContext::for_runtime_hook`；`Controller::rebuild_context`；`apply_computation_output`；`ComputationContext::with_full_old_record_entities` |
| SC-028 | 只有位置 | — | 由声明驱动的框架写（不变） | `Scheduler::propagate_with_async_hooks`；`ComputationContext::new`；`ComputationContext::for_runtime_hook`；`Controller::rebuild_context`；`Scheduler::initialize_all_with_async_hooks`；`apply_computation_output`；`ComputationContext::with_full_old_record_entities` |
| SC-036 | 只有位置 | — | 由声明驱动的框架写（不变） | `apply_computation_output`；`Scheduler::initialize_all_with_async_hooks`；`Scheduler::propagate_with_async_hooks`；`ComputationContext::new`；`ComputationContext::for_runtime_hook`；`Controller::rebuild_context`；`ComputationContext::with_full_old_record_entities` |
| SC-039 | 只有位置 | — | 由声明驱动的框架写（不变） | `Scheduler::propagate_with_async_hooks`；`ComputationContext::new`；`ComputationContext::for_runtime_hook`；`Controller::rebuild_context`；`Scheduler::initialize_all_with_async_hooks`；`apply_computation_output`；`ComputationContext::with_full_old_record_entities` |
| SC-040 | 只有位置 | — | 由声明驱动的框架写（不变） | `Scheduler::propagate_with_async_hooks`；`ComputationContext::new`；`ComputationContext::for_runtime_hook`；`Controller::rebuild_context`；`Scheduler::initialize_all_with_async_hooks`；`apply_computation_output`；`ComputationContext::with_full_old_record_entities` |
| SC-041 | 只有位置 | — | 由声明驱动的框架写（不变） | `Controller::new`；`type Scheduler`；`type Controller`；`Scheduler::propagate_with_async_hooks`；`Scheduler::initialize_all_with_async_hooks`；`apply_computation_output` |
| SC-042 | 只有位置 | — | 由声明驱动的框架写（不变） | `Controller::new`；`type Scheduler`；`type Controller`；`Scheduler::propagate_with_async_hooks`；`Scheduler::initialize_all_with_async_hooks`；`apply_computation_output` |
| OV-001 | 只有位置 | — | 由声明驱动的框架写（不变） | `apply_computation_output`；`Scheduler::propagate_with_async_hooks` |
| OV-002 | 只有位置 | — | 由声明驱动的框架写（不变） | `apply_computation_output`；`type ComputationContext`；`ComputationContext::new`；`Scheduler::propagate_with_async_hooks` |
| OV-004 | 只有位置 | — | 由声明驱动的框架写（不变） | `apply_computation_output` |
| OV-005 | 只有位置 | — | 由声明驱动的框架写（不变） | `apply_computation_output`；`tell_async_scheduled`；`Scheduler::propagate_with_async_hooks` |
| OV-006 | 只有位置 | — | 由声明驱动的框架写（不变） | `Scheduler::propagate_with_async_hooks`；`apply_computation_output` |
| OV-007 | 只有位置 | — | 由声明驱动的框架写（不变） | `resolve_runtime_update_policy` |
| OV-008 | 只有位置 | — | 由声明驱动的框架写（不变） | `ComputationContext::with_full_old_record_entities`；`type ComputationContext` |
| OV-009 | 只有位置 | — | 由声明驱动的框架写（不变） | `ComputationContext::with_full_old_record_entities`；`type ComputationContext` |
| OV-011 | 只有位置 | — | 由声明驱动的框架写（不变） | `resolve_runtime_update_policy` |
| OV-012 | 只有位置 | — | 由声明驱动的框架写（不变） | `resolve_runtime_update_policy` |
| OV-013 | 只有位置 | — | 由声明驱动的框架写（不变） | `resolve_runtime_update_policy` |
| OV-014 | 只有位置 | — | 由声明驱动的框架写（不变） | `ComputationContext::for_runtime_hook`；`ComputationContext::table_map` |
| OV-015 | 只有位置 | — | 由声明驱动的框架写（不变） | `ComputationContext::with_full_old_record_entities`；`type ComputationContext` |
| OV-016 | 只有位置 | — | 由声明驱动的框架写（不变） | `ComputationContext::with_full_old_record_entities`；`type ComputationContext` |
| OV-018 | 只有位置 | — | 由声明驱动的框架写（不变） | `apply_computation_output`；`Scheduler::propagate_with_async_hooks` |
| AD-010 | 只有位置 | — | 由声明驱动的框架写（不变） | `type ComputationContext`；`Scheduler::propagate_with_async_hooks`；`Scheduler::initialize_all_with_async_hooks` |
| AD-011 | 只有位置 | — | 由声明驱动的框架写（不变） | `Scheduler::propagate_with_async_hooks`；`resolve_runtime_update_policy` |
| HX-141 | 只有位置 | — | 由声明驱动的框架写（不变） | `Scheduler::initialize_all_with_async_hooks`；`Scheduler::propagate_with_async_hooks`；`apply_computation_output` |
| HX-165 | 只有位置 | — | 非人口成员（不变） | `ComputationContext::new`；`Controller::rebuild_context` |
| HX-167 | 只有位置 | — | 由声明驱动的框架写（不变） | `ComputationContext::new`；`Controller::rebuild_context`；`Scheduler::initialize_all_with_async_hooks`；`Scheduler::propagate_with_async_hooks` |
| HX-203 | 只有位置 | — | 本项关闭（处置：加闸）（不变） | `Controller::rebuild_context`；`type ComputationContext`；`ComputationContext::schedule_timer`；`ComputationContext::new` |
| HX-174 | 只有位置 | — | 由声明驱动的框架写（不变） | `type ComputationContext`；`resolve_runtime_update_policy`；`ComputationContext::schedule_timer` |
| HX-230 | 只有位置 | — | 由声明驱动的框架写（不变） | `ComputationContext::new` |
| HX-231 | 只有位置 | — | 由声明驱动的框架写（不变） | `ComputationContext::new` |
| HX-092 | 只有位置 | — | 由声明驱动的框架写（不变） | 另核 |
| HX-115 | 只有位置 | — | 由声明驱动的框架写（不变） | 另核 |
