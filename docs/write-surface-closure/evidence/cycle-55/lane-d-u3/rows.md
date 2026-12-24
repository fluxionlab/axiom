# 补四样的 79 行与改一句的 3 行：归类、处置与判断怎样计

由 `rows.py` 得出。归类与处置都不变。判断的编号见 `proposal.md` 第 6 节；TR-013 传播的一句与 TR-093 都计在判断 1。返工的 8 行不计判断，不在表里；其中 HX-005、HX-084、HX-121、HX-123 在这一个提交里又补了写声明一句，计在判断 1。

| 行 | 符号 | 归类 | 处置 | 判断 |
|---|---|---|---|---|
| TR-001 | `ManagedRuntime::setup` | 由声明驱动的框架写 | 不关闭 | 2 |
| TR-013 | `AsyncComputationEngine::handle_async_return` | 由声明驱动的框架写 | 不关闭 | 1 |
| TR-014 | `AsyncComputationEngine::cleanup_async_tasks` | 由声明驱动的框架写 | 不关闭 | 2 |
| TR-018 | `ExternalProcessEngine::settle_external_process` | 由声明驱动的框架写 | 不关闭 | 2 |
| TR-019 | `settle_external_process` | 由声明驱动的框架写 | 不关闭 | 2 |
| TR-036 | `impl @runtime.RuntimeHook for ScheduledTriggerEngine :: on_schedule_timer` | 由声明驱动的框架写 | 不关闭 | 1 |
| TR-038 | `ScheduledTriggerEngine::drain_due_triggers` | 由声明驱动的框架写 | 不关闭 | 2 |
| TR-086 | `MigrationEngine::generate_migration_diff` | 由声明驱动的框架写 | 不关闭 | 2 |
| TR-087 | `MigrationEngine::validate_approved_diff` | 由声明驱动的框架写 | 不关闭 | 2 |
| TR-093 | `MigrationEngine::migrate` | 由声明驱动的框架写 | 不关闭 | 1 |
| TR-096 | `MigrationEngine::setup` | 由声明驱动的框架写 | 不关闭 | 2 |
| TR-112 | `Controller::erase_subject` | 由声明驱动的框架写 | 不关闭 | 2 |
| TR-127 | `Controller::recompute_time_dependent` | 由声明驱动的框架写 | 不关闭 | 2 |
| TR-128 | `Controller::setup_with_mode` | 由声明驱动的框架写 | 不关闭 | 2 |
| TR-129 | `Controller::setup` | 由声明驱动的框架写 | 不关闭 | 2 |
| TR-132 | `Controller::dispatch_event_source` | 由声明驱动的框架写 | 不关闭 | 2 |
| TR-143 | `PostCommitContext::dispatch_event_source` | 由声明驱动的框架写 | 不关闭 | 2 |
| TR-145 | `ComputationContext::schedule_timer` | 由声明驱动的框架写 | 不关闭 | 1 |
| TR-164 | `Controller::maintain_entity_retention` | 由声明驱动的框架写 | 不关闭 | 2 |
| HX-005 | `AsyncComputationDef::new` | 由声明驱动的框架写 | 不关闭 | 1 |
| HX-062 | `trait AsyncTaskLifecycleHook::on_setup` | 范围外并已登记 | 不关闭 | 3 |
| HX-073 | `trait RuntimeHook::on_setup` | 范围外并已登记 | 不关闭 | 3 |
| HX-079 | `trait SetupAcceptanceHook::after_setup` | 范围外并已登记 | 不关闭 | 3 |
| HX-084 | `AsyncComputationDef.async_return` | 由声明驱动的框架写 | 不关闭 | 1 |
| HX-121 | `CustomHandle::new` | 由声明驱动的框架写 | 不关闭 | 1 |
| HX-122 | `LookupHandle::new` | 由声明驱动的框架写 | 不关闭 | 1 |
| HX-123 | `RealDictionaryHandle::new` | 由声明驱动的框架写 | 不关闭 | 1 |
| SC-001 | `调度器构造点（Controller::ensure_scheduler 内）` | 由声明驱动的框架写 | 不关闭 | 1 |
| SC-003 | `resolve_schema_handles 第 2 个来源（build_handle_from_binding）` | 由声明驱动的框架写 | 不关闭 | 1 |
| SC-004 | `AsyncComputationEngine::attach 内的注册调用` | 由声明驱动的框架写 | 不关闭 | 1 |
| SC-007 | `定属主位置（run_batched_short_tx_phase2）` | 由声明驱动的框架写 | 不关闭 | 1 |
| SC-008 | `定属主位置（run_batched_short_tx_phase2）` | 由声明驱动的框架写 | 不关闭 | 1 |
| SC-009 | `定属主位置（run_migration_recomputations_in_tx）` | 由声明驱动的框架写 | 不关闭 | 1 |
| SC-013 | `定属主位置（ComputationContext::with_owner_scope）` | 由声明驱动的框架写 | 不关闭 | 1 |
| SC-014 | `定属主位置（ComputationContext::with_owner_scope）` | 由声明驱动的框架写 | 不关闭 | 1 |
| SC-015 | `定属主位置（Scheduler::initialize_all_with_async_hooks）` | 由声明驱动的框架写 | 不关闭 | 1 |
| SC-016 | `定属主位置（Scheduler::propagate_with_insert_clock）` | 由声明驱动的框架写 | 不关闭 | 1 |
| SC-017 | `定属主位置（Scheduler::propagate_with_insert_clock）` | 由声明驱动的框架写 | 不关闭 | 1 |
| SC-018 | `build_computation_handle` | 由声明驱动的框架写 | 不关闭 | 1 |
| SC-019 | `build_computation_handle_from_binding` | 由声明驱动的框架写 | 不关闭 | 1 |
| SC-020 | `ComputationRegistry::build_handle` | 由声明驱动的框架写 | 不关闭 | 1 |
| SC-021 | `ComputationRegistry::build_handle_from_binding` | 由声明驱动的框架写 | 不关闭 | 1 |
| SC-022 | `ComputationRegistry::register_binding_factory` | 由声明驱动的框架写 | 不关闭 | 1 |
| SC-023 | `ComputationRegistry::register_custom_binding_factory` | 由声明驱动的框架写 | 不关闭 | 1 |
| SC-024 | `ComputationRegistry::register_custom_factory` | 由声明驱动的框架写 | 不关闭 | 1 |
| SC-025 | `ComputationRegistry::register_factory` | 由声明驱动的框架写 | 不关闭 | 1 |
| SC-027 | `ComputationRegistry::registered_handles` | 由声明驱动的框架写 | 不关闭 | 1 |
| SC-028 | `ComputationRegistry::resolve_schema_handles` | 由声明驱动的框架写 | 不关闭 | 1 |
| SC-029 | `ComputationSourceMap::build` | 由声明驱动的框架写 | 不关闭 | 1 |
| SC-030 | `ComputationSourceMap::build_with_schema` | 由声明驱动的框架写 | 不关闭 | 1 |
| SC-032 | `Controller::register_computation_binding_factory` | 由声明驱动的框架写 | 不关闭 | 1 |
| SC-033 | `Controller::register_computation_factory` | 由声明驱动的框架写 | 不关闭 | 1 |
| SC-034 | `Controller::register_custom_computation_binding_factory` | 由声明驱动的框架写 | 不关闭 | 1 |
| SC-035 | `Controller::register_custom_computation_factory` | 由声明驱动的框架写 | 不关闭 | 1 |
| SC-036 | `Controller::resolved_handles` | 由声明驱动的框架写 | 不关闭 | 1 |
| SC-039 | `type ComputationBindingBuilder` | 由声明驱动的框架写 | 不关闭 | 1 |
| SC-040 | `type ComputationBuilder` | 由声明驱动的框架写 | 不关闭 | 1 |
| SC-041 | `Scheduler::last_routed_candidate_count` | 由声明驱动的框架写 | 不关闭 | 1 |
| SC-042 | `Scheduler::last_routed_computation_ids` | 由声明驱动的框架写 | 不关闭 | 1 |
| OV-001 | `ComputationOutput::Value(@driver.SqlValue)` | 由声明驱动的框架写 | 不关闭 | 1 |
| OV-002 | `ComputationOutput::RecordPatch(Map[String, @driver.SqlValue])` | 由声明驱动的框架写 | 不关闭 | 1 |
| OV-004 | `ComputationOutput::Skip` | 由声明驱动的框架写 | 不关闭 | 1 |
| OV-006 | `ComputationOutput::FullRecomputeFallback(String)` | 由声明驱动的框架写 | 不关闭 | 1 |
| OV-007 | `AsyncComputeOutcome::SyncValue(@driver.SqlValue)` | 由声明驱动的框架写 | 不关闭 | 1 |
| OV-008 | `AsyncComputeOutcome::SyncEntityRecords(Array[Map[String, @driver.SqlValue]])` | 由声明驱动的框架写 | 不关闭 | 1 |
| OV-009 | `AsyncComputeOutcome::SyncRelationLinks(Array[AsyncRelationLink])` | 由声明驱动的框架写 | 不关闭 | 1 |
| OV-011 | `AsyncComputeOutcome::Resolved(result~ : @json.Json, args~ : @json.Json)` | 由声明驱动的框架写 | 不关闭 | 1 |
| OV-012 | `AsyncComputeOutcome::Async(args~ : @json.Json, freshness_key~ : String?)` | 由声明驱动的框架写 | 不关闭 | 1 |
| OV-013 | `AsyncComputeOutcome::Skip` | 由声明驱动的框架写 | 不关闭 | 1 |
| OV-014 | `AsyncReturnApplyResult::Value(@driver.SqlValue)` | 由声明驱动的框架写 | 不关闭 | 1 |
| OV-015 | `AsyncReturnApplyResult::EntityRecords(Array[Map[String, @driver.SqlValue]])` | 由声明驱动的框架写 | 不关闭 | 1 |
| OV-016 | `AsyncReturnApplyResult::RelationLinks(Array[AsyncRelationLink])` | 由声明驱动的框架写 | 不关闭 | 1 |
| AD-008 | `cleanup_single_task_table_in_tx（非 pub）` | 由声明驱动的框架写 | 不关闭 | 2 |
| AD-010 | `impl @runtime.ComputationHandle for AsyncComputationHandle :: id` | 由声明驱动的框架写 | 不关闭 | 1 |
| AD-011 | `impl @runtime.ComputationHandle for AsyncComputationHandle :: resolve_target_ids` | 由声明驱动的框架写 | 不关闭 | 1 |
| HX-140 | `Controller::register_declared_computation` | 由声明驱动的框架写 | 不关闭 | 1 |
| HX-141 | `ComputationRegistry::register_declared_handle` | 由声明驱动的框架写 | 不关闭 | 1 |
| HX-145 | `AsyncComputationEngine::attach` | 由声明驱动的框架写 | 不关闭 | 1 |
| HX-167 | `ComputationOwner::of_handle` | 由声明驱动的框架写 | 不关闭 | 1 |
| HX-174 | `ComputationContext::require_own_timer` | 由声明驱动的框架写 | 不关闭 | 1 |
| HX-230 | `定属主位置（ScopedSequenceHandle::reserve_sequence_range）` | 由声明驱动的框架写 | 不关闭 | 1 |
| HX-231 | `定属主位置（reserve_sequence_range）` | 由声明驱动的框架写 | 不关闭 | 1 |
