# 恰变的 120 行

由 `diff120.txt` 与两个人口文件生成。「宿主 A、B、C」照卡片 3：任务表、内部状态、计时器。归类都是「由声明驱动的框架写」，没有变。

| 行 | 符号 | 改了什么 | P2 的种类 | 另补的种类 |
|---|---|---|---|---|
| TR-020 | `impl @runtime.ComputationHandle for AsyncComputationHandle :: compute_full` | P2 一句 | `EntityRows`、`RelationLinks`、`GroupHost`、`InternalState` | 借给回调的上下文另能写的 `RecordColumns`、`GlobalValue`、`Timer` |
| TR-021 | `impl @runtime.ComputationHandle for AsyncComputationHandle :: compute_incremental` | P2 一句 | `EntityRows`、`RelationLinks`、`GroupHost`、`InternalState` | 借给回调的上下文另能写的 `RecordColumns`、`GlobalValue`、`Timer` |
| TR-043 | `impl @runtime.ComputationHandle for AverageHandle :: resolve_target_ids` | P2 一句 | `GroupHost` | — |
| TR-044 | `impl @runtime.ComputationHandle for AverageHandle :: compute_full` | P2 一句、宿主 B | `InternalState` | — |
| TR-045 | `impl @runtime.ComputationHandle for AverageHandle :: compute_incremental` | P2 一句 | `InternalState` | — |
| TR-046 | `impl @runtime.ComputationHandle for EveryHandle :: resolve_target_ids` | P2 一句 | `GroupHost` | — |
| TR-047 | `impl @runtime.ComputationHandle for EveryHandle :: compute_full` | P2 一句、宿主 B | `InternalState` | — |
| TR-048 | `impl @runtime.ComputationHandle for EveryHandle :: compute_incremental` | P2 一句 | `InternalState` | — |
| TR-049 | `impl @runtime.ComputationHandle for AnyHandle :: resolve_target_ids` | P2 一句 | `GroupHost` | — |
| TR-050 | `impl @runtime.ComputationHandle for AnyHandle :: compute_full` | P2 一句、宿主 B | `InternalState` | — |
| TR-051 | `impl @runtime.ComputationHandle for AnyHandle :: compute_incremental` | P2 一句 | `InternalState` | — |
| TR-052 | `impl @runtime.ComputationHandle for CountHandle :: resolve_target_ids` | P2 一句 | `GroupHost` | — |
| TR-053 | `impl @runtime.ComputationHandle for CountHandle :: compute_full` | P2 一句、宿主 B | `InternalState` | — |
| TR-055 | `impl @runtime.ComputationHandle for CountHandle :: compute_batch_incremental` | P2 一句 | `RecordColumns` | — |
| TR-056 | `impl @runtime.ComputationHandle for MinHandle :: resolve_target_ids` | P2 一句 | `GroupHost` | — |
| TR-057 | `impl @runtime.ComputationHandle for MinHandle :: compute_full` | P2 一句、宿主 B | `InternalState` | — |
| TR-058 | `impl @runtime.ComputationHandle for MinHandle :: compute_incremental` | P2 一句 | `InternalState` | — |
| TR-059 | `impl @runtime.ComputationHandle for MaxHandle :: resolve_target_ids` | P2 一句 | `GroupHost` | — |
| TR-060 | `impl @runtime.ComputationHandle for MaxHandle :: compute_full` | P2 一句、宿主 B | `InternalState` | — |
| TR-061 | `impl @runtime.ComputationHandle for MaxHandle :: compute_incremental` | P2 一句 | `InternalState` | — |
| TR-062 | `impl @runtime.ComputationHandle for LatestByHandle :: resolve_target_ids` | P2 一句 | `GroupHost` | — |
| TR-063 | `impl @runtime.ComputationHandle for LatestByHandle :: compute_full` | P2 一句、宿主 B | `InternalState` | — |
| TR-064 | `impl @runtime.ComputationHandle for LatestByHandle :: compute_incremental` | P2 一句 | `InternalState` | — |
| TR-065 | `impl @runtime.ComputationHandle for KeyedProjectionHandle :: compute_full` | P2 一句 | `EntityRows`、`RelationLinks`、`GroupHost`、`InternalState` | 借给回调的上下文另能写的 `RecordColumns`、`GlobalValue`、`Timer` |
| TR-066 | `impl @runtime.ComputationHandle for KeyedProjectionHandle :: compute_incremental` | P2 一句 | `EntityRows`、`RelationLinks`、`GroupHost`、`InternalState` | 借给回调的上下文另能写的 `RecordColumns`、`GlobalValue`、`Timer` |
| TR-067 | `impl @runtime.ComputationHandle for RealTimeHandle :: compute_full` | P2 一句、宿主 B、宿主 C | `GroupHost`、`InternalState`、`Timer` | 借给回调的上下文另能写的 `EntityRows`、`RelationLinks`、`RecordColumns`、`GlobalValue` |
| TR-068 | `impl @runtime.ComputationHandle for RealTimeHandle :: compute_incremental` | P2 一句 | `GroupHost`、`InternalState`、`Timer` | 借给回调的上下文另能写的 `EntityRows`、`RelationLinks`、`RecordColumns`、`GlobalValue` |
| TR-069 | `impl @runtime.ComputationHandle for RecordStateMachineHandle :: apply_event` | P2 一句 | `RecordColumns`、`GroupHost`、`InternalState` | 借给回调的上下文另能写的 `EntityRows`、`RelationLinks`、`GlobalValue`、`Timer` |
| TR-070 | `ScopedSequenceHandle::reserve_sequence_range_in_tx` | P2 一句 | `InternalState` | — |
| TR-073 | `impl @runtime.ComputationHandle for ScopedSequenceHandle :: compute_full` | P2 一句 | `InternalState` | — |
| TR-074 | `impl @runtime.ComputationHandle for StateMachineHandle :: compute_full` | P2 一句、宿主 B | `GroupHost`、`InternalState` | 借给回调的上下文另能写的 `EntityRows`、`RelationLinks`、`RecordColumns`、`GlobalValue`、`Timer` |
| TR-075 | `impl @runtime.ComputationHandle for StateMachineHandle :: apply_event` | P2 一句 | `GroupHost`、`InternalState` | 借给回调的上下文另能写的 `EntityRows`、`RelationLinks`、`RecordColumns`、`GlobalValue`、`Timer` |
| TR-076 | `impl @runtime.ComputationHandle for SummationHandle :: resolve_target_ids` | P2 一句 | `GroupHost` | — |
| TR-077 | `impl @runtime.ComputationHandle for SummationHandle :: compute_full` | P2 一句、宿主 B | `InternalState` | — |
| TR-078 | `impl @runtime.ComputationHandle for SummationHandle :: compute_incremental` | P2 一句 | `RecordColumns`、`InternalState` | — |
| TR-079 | `impl @runtime.ComputationHandle for SummationHandle :: compute_batch_incremental` | P2 一句 | `RecordColumns` | — |
| TR-080 | `impl @runtime.ComputationHandle for WeightedSummationHandle :: resolve_target_ids` | P2 一句 | `GroupHost` | — |
| TR-081 | `impl @runtime.ComputationHandle for WeightedSummationHandle :: compute_full` | P2 一句、宿主 B | `InternalState` | — |
| TR-082 | `impl @runtime.ComputationHandle for WeightedSummationHandle :: compute_incremental` | P2 一句 | `RecordColumns`、`InternalState` | — |
| TR-083 | `impl @runtime.ComputationHandle for TransformHandle :: compute_full` | P2 一句 | `EntityRows`、`RelationLinks`、`GroupHost`、`InternalState` | 借给回调的上下文另能写的 `RecordColumns`、`GlobalValue`、`Timer` |
| TR-084 | `impl @runtime.ComputationHandle for TransformHandle :: compute_incremental` | P2 一句 | `EntityRows`、`RelationLinks`、`GroupHost`、`InternalState` | 借给回调的上下文另能写的 `RecordColumns`、`GlobalValue`、`Timer` |
| TR-085 | `impl @runtime.ComputationHandle for TransformHandle :: apply_event` | P2 一句 | `EntityRows`、`RelationLinks`、`GroupHost`、`InternalState` | 借给回调的上下文另能写的 `RecordColumns`、`GlobalValue`、`Timer` |
| HX-003 | `AsyncComputationDef.resolve_target_ids` | P2 一句 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-004 | `AsyncComputationDef.compute` | P2 一句 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-006 | `AsyncReturnContext.comp_ctx` | P2 一句 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-007 | `ComputationCallbacks::register_dictionary_compute` | P2 一句 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-008 | `ComputationCallbacks::register_dictionary_incremental` | P2 一句 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-009 | `ComputationCallbacks::register_keyed_projection` | P2 一句 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-010 | `ComputationCallbacks::register_realtime_next` | P2 一句 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-011 | `ComputationCallbacks::register_realtime_value` | P2 一句 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-012 | `ComputationCallbacks::register_record_state_patch` | P2 一句 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-013 | `ComputationCallbacks::register_state_mutation` | P2 一句 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-014 | `ComputationCallbacks::register_state_target` | P2 一句 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-015 | `ComputationCallbacks::register_transform_data` | P2 一句 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-016 | `ComputationCallbacks::register_transform_event` | P2 一句 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-017 | `ComputationCallbacks::register_transform_event_property` | P2 一句 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-018 | `ComputationCallbacks::register_transform_event_target` | P2 一句 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-019 | `ComputationCallbacks::register_transform_property` | P2 一句 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-020 | `CustomComputationHandlers.compute_full` | P2 一句 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-021 | `CustomComputationHandlers.compute_incremental` | P2 一句 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-022 | `CustomComputationHandlers.apply_event` | P2 一句 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-023 | `CustomComputationHandlers.resolve_target_ids` | P2 一句 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-024 | `CustomComputationHandlers::new` | P2 一句 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-025 | `type CustomEventFn` | P2 一句 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-026 | `type CustomFullFn` | P2 一句 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-027 | `type CustomIncrementalFn` | P2 一句 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-028 | `type CustomTargetFn` | P2 一句 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-029 | `type DictionaryComputeFn` | P2 一句 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-030 | `type DictionaryIncrementalFn` | P2 一句 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-031 | `type KeyedProjectionFn` | P2 一句 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-032 | `type RealTimeNextFn` | P2 一句 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-033 | `type RealTimeValueFn` | P2 一句 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-034 | `type RecordStatePatchFn` | P2 一句 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-035 | `type StateMutationFn` | P2 一句 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-036 | `type StateTargetFn` | P2 一句 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-037 | `type TransformDataFn` | P2 一句 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-038 | `type TransformEventFn` | P2 一句 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-039 | `type TransformEventPropertyFn` | P2 一句 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-040 | `type TransformEventTargetFn` | P2 一句 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-041 | `type TransformPropertyFn` | P2 一句 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-093 | `AsyncComputationHandle::new` | P2 一句、宿主 A | `EntityRows`、`RelationLinks`、`GroupHost`、`InternalState` | 借给回调的上下文另能写的 `RecordColumns`、`GlobalValue`、`Timer` |
| HX-098 | `AnyHandle::new` | P2 一句、宿主 A、宿主 B | `GroupHost`、`InternalState` | 调度器写输出时另问的 `RecordColumns`、`GlobalValue` |
| HX-099 | `AverageHandle::new` | P2 一句、宿主 A、宿主 B | `GroupHost`、`InternalState` | 调度器写输出时另问的 `RecordColumns`、`GlobalValue` |
| HX-100 | `CountHandle::new` | P2 一句、宿主 A、宿主 B | `RecordColumns`、`GroupHost`、`InternalState` | 调度器写输出时另问的 `GlobalValue` |
| HX-101 | `EveryHandle::new` | P2 一句、宿主 A、宿主 B | `GroupHost`、`InternalState` | 调度器写输出时另问的 `RecordColumns`、`GlobalValue` |
| HX-102 | `KeyedProjectionHandle::new` | P2 一句、宿主 A | `EntityRows`、`RelationLinks`、`GroupHost`、`InternalState` | 借给回调的上下文另能写的 `RecordColumns`、`GlobalValue`、`Timer` |
| HX-103 | `LatestByHandle::new` | P2 一句、宿主 A、宿主 B | `GroupHost`、`InternalState` | 调度器写输出时另问的 `RecordColumns`、`GlobalValue` |
| HX-104 | `MaxHandle::new` | P2 一句、宿主 A、宿主 B | `GroupHost`、`InternalState` | 调度器写输出时另问的 `RecordColumns`、`GlobalValue` |
| HX-105 | `MinHandle::new` | P2 一句、宿主 A、宿主 B | `GroupHost`、`InternalState` | 调度器写输出时另问的 `RecordColumns`、`GlobalValue` |
| HX-106 | `RealTimeHandle::new` | P2 一句、宿主 A、宿主 B、宿主 C | `GroupHost`、`InternalState`、`Timer` | 借给回调的上下文另能写的 `EntityRows`、`RelationLinks`、`RecordColumns`、`GlobalValue` |
| HX-107 | `RecordStateMachineHandle::from_table_map` | P2 一句、宿主 A | `RecordColumns`、`GroupHost`、`InternalState` | 借给回调的上下文另能写的 `EntityRows`、`RelationLinks`、`GlobalValue`、`Timer` |
| HX-108 | `RecordStateMachineHandle::new` | P2 一句、宿主 A | `RecordColumns`、`GroupHost`、`InternalState` | 借给回调的上下文另能写的 `EntityRows`、`RelationLinks`、`GlobalValue`、`Timer` |
| HX-109 | `ScopedSequenceHandle::new` | P2 一句、宿主 A | `InternalState` | 调度器写输出时另问的 `RecordColumns`、`GlobalValue` |
| HX-110 | `StateMachineHandle::new` | P2 一句、宿主 A、宿主 B | `GroupHost`、`InternalState` | 借给回调的上下文另能写的 `EntityRows`、`RelationLinks`、`RecordColumns`、`GlobalValue`、`Timer` |
| HX-111 | `SummationHandle::new` | P2 一句、宿主 A、宿主 B | `RecordColumns`、`GroupHost`、`InternalState` | 调度器写输出时另问的 `GlobalValue` |
| HX-112 | `TransformHandle::new` | P2 一句、宿主 A | `EntityRows`、`RelationLinks`、`GroupHost`、`InternalState` | 借给回调的上下文另能写的 `RecordColumns`、`GlobalValue`、`Timer` |
| HX-113 | `WeightedSummationHandle::new` | P2 一句、宿主 A、宿主 B | `RecordColumns`、`GroupHost`、`InternalState` | 调度器写输出时另问的 `GlobalValue` |
| HX-150 | `StateMutationFn` | P2 一句 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-232 | `impl @runtime.ComputationHandle for CustomHandle :: resolve_target_ids` | 四样、删「只」 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-233 | `impl @runtime.ComputationHandle for TransformHandle :: resolve_target_ids` | 四样、删「只」 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-234 | `impl @runtime.ComputationHandle for CustomHandle :: compute_full` | 四样、删「只」 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-235 | `impl @runtime.ComputationHandle for CustomHandle :: compute_incremental` | 四样、删「只」 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-236 | `impl @runtime.ComputationHandle for RealDictionaryHandle :: compute_full` | 四样、删「只」 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-237 | `impl @runtime.ComputationHandle for RealDictionaryHandle :: compute_incremental` | 四样、删「只」 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-238 | `impl @runtime.ComputationHandle for RecordStateMachineHandle :: resolve_target_ids` | 四样、删「只」 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-239 | `impl @runtime.ComputationHandle for CustomHandle :: apply_event` | 四样 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-240 | `impl @runtime.ComputationHandle for StateMachineHandle :: resolve_target_ids` | 四样 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-241 | `impl ComputationHandle for PinnedHandle :: resolve_target_ids` | 四样 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-242 | `impl ComputationHandle for PinnedHandle :: compute_full` | 四样 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-243 | `impl ComputationHandle for PinnedHandle :: compute_incremental` | 四样 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-244 | `impl ComputationHandle for PinnedHandle :: compute_batch_incremental` | 四样 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-245 | `impl ComputationHandle for PinnedHandle :: apply_event` | 四样 | `EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer` | — |
| HX-248 | `impl @runtime.ComputationHandle for LookupHandle :: resolve_target_ids` | 删「只」 | — | — |
| HX-249 | `impl @runtime.ComputationHandle for RealTimeHandle :: resolve_target_ids` | 删「只」 | — | — |
| HX-250 | `impl @runtime.ComputationHandle for ScopedSequenceHandle :: apply_event` | 删「只」 | — | — |
| HX-251 | `impl @runtime.ComputationHandle for LookupHandle :: compute_full` | 删「只」 | — | — |
| HX-252 | `impl @runtime.ComputationHandle for LookupHandle :: compute_incremental` | 删「只」 | — | — |
| HX-253 | `impl @runtime.ComputationHandle for RecordStateMachineHandle :: compute_full` | 删「只」 | — | — |
| HX-254 | `impl @runtime.ComputationHandle for ScopedSequenceHandle :: resolve_target_ids` | 删「只」 | — | — |
| HX-255 | `impl @runtime.ComputationHandle for ScopedSequenceHandle :: compute_incremental` | 删「只」 | — | — |
