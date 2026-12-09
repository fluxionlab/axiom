```text
status: 已完成
design-round: 0/3
cycle: 8/6
current-milestone: M-03
milestones: 3/3
risks: 8/8
progress: runtime_contracts_missing(down): 30, 6 || 7, 0 || 6, 3, 0 || 7, 5, 3, 1, 0
reentries: 0
next-step: 已完成（全部里程碑 3/3 完成、风险 8/8 退休，交由主 agent 补充终止总结、向用户报告并执行队列接力）
```

# 设计文档：Axiom v2 Open Schema 与反向推导编译器竖切主干（`axiom-v2-open-compiler-spine`）

## 1. 背景与基线

- **仓库基线**：
  - Git revision：`5630143ea57445ff46fb3d6d96c0cdd17da5939d`（分支 `main`，工作树干净）。
  - 统一门禁基线（`bash scripts/ci.sh`，耗时 `127s`）：`moon fmt --check` 通过；`moon info` native/js `.mbti` 零漂移零分叉；`moon check --deny-warn` 双目标通过；`src/core` `wasm-gc` 通过（`13/13`）；全仓 `moon test --target native` 通过（`270/270`）；`moon test --target js` 通过（`270/270`）。
- **代码人口与工具链实证基线（`docs/axiom-v2-open-compiler-spine/evidence/d0/`）**：
  - `evidence/d0/population_probe.txt`：全仓现有 `Schema::new` 调用 `352` 处、`Interaction::new` 调用 `173` 处、`ActionKind::Get` 调用 `0` 处、`EventSource::new` 调用 `15` 处、`register_action` 调用 `102` 处（仅 `src/activity/manager.mbt` 为非测试源码，其余全为测试文件）；`Property`/`Entity`/`Relation`/`Interaction`/`Schema` 均为 `0` 处裸结构体字面量，均通过 `::new` 构造；旧版聚合/计算 Spec 结构体存在 `399` 处含 `record_name:` 的结构体字面量与 `459` 处总引用；跨包穷尽匹配文件分布：`ComputationSpec`（36 文件）、`ComputationTarget`（45 文件）、`ComputationOutput`（29 文件）、`BoolExp`（11 文件）、`ScalarType`（4 文件）、`RuntimeError`（13 文件）。
  - `evidence/d0/moonbit_v1_probe.txt`：在独立 MoonBit 1.0 最小实验模块中实测验证：① `moonbitlang/core/bigint`（`@bigint.BigInt`）支持 `#derive(Eq, Debug)` 且零警告通过 `wasm-gc` / `native` / `js` 三目标编译与测试（注意避免已弃用的 `BigInt::from_string`，改用显式十进制逐位解析或 `@string.parse_bigint`）；② MoonBit 1.0 公开 Trait 支持默认方法（`fn m(Self) -> T = _` / `async fn m(Self) -> Unit = _` + `impl Trait with m(...)`），在跨包实现体与 `&Trait` 对象上三目标零警告运行通过。
  - `evidence/d0/slice_timing.txt`：5 次实测 `moon test --target wasm-gc ./src/core` 中位耗时 `60ms`（`60, 58, 60, 59, 60 ms`）；`moon test --target native ./src/core ./src/runtime` 耗时 `531ms`。
  - `evidence/d0/baseline_slice_counts.txt`：当前 `src/core` 目标 v2 核心 AST 符号（24 项）与 `src/runtime` 目标 v2 运行时契约符号（6 项）在基线上均为 `0` 命中，合计缺失 `30` 项。

## 2. 目标与完成定义

### 2.1 核心目标与编号要求映射

| 编号 | 对应要求 | 确立方式 |
|---|---|---|
| 核心目标 1 | `REQ-01`（Open Schema 与三大定理）、`REQ-02`（v2 纯 AST、`DecimalValue`、`sha256_hex`、标注）、`REQ-07`（跨包匹配与 `wasm-gc`） | 验收契约 C-01（`src/core` 三目标测试与编译期定理/纯度判定器 + 坏真值自检） |
| 核心目标 2 | `REQ-03`（`CompiledSchemaPlan` Pass 1–6 与诊断解释 API） | 验收契约 C-02（六大 Pass 快照 + 40-seed 确定性多模块不变量判定器 + 坏真值自检） |
| 核心目标 3 | `REQ-04`（`Get` 零写库分流与 `EventSource`）、`REQ-05`（`Properties` 与 `RecordPatch`）、`REQ-06`（四维 $O(1)$ 路由、静态隔离、细分并发错、两阶段 `RuntimeHook`/`on_schedule_timer`/`PiiErasureHook`）、`REQ-07`（全仓同步与 `ci.sh`） | 验收契约 C-03（运行时竖切契约套件 + 200+ 状态机 $O(1)$ 路由计数断言 + 全仓 `bash scripts/ci.sh`） |

### 2.2 完成定义

全部 3 份验收契约（`C-01`、`C-02`、`C-03`）通过且零残余缺陷、全部 8 条风险（`R-01..R-08`）已退休、全部 3 个里程碑（`M-01..M-03`）经独立验收者标记 `已完成`、全仓 `bash scripts/ci.sh` 一次性全绿。

## 3. 决定登记

- **D-01（`Schema::compile` 与 `Schema::new` 的 Fail-Closed 兼容边界）**：
  - **结论**：`Interaction::new` 新增可选参数 `visibility~ : InteractionVisibility = InteractionVisibility::Protected`、`persistence~ : EventPersistence = EventPersistence::Auto`、`read_consistency~ : ReadConsistency = ReadConsistency::Primary`，同时提供 `Interaction::public(...)` 便捷构造器（预设 `Public`）。新增权威入口 `Schema::compile(modules : Array[SchemaModule], options~ : CompileOptions = CompileOptions::default()) -> Schema raise SchemaError`，默认 `enforce_fail_closed_policies = true`（对任何 `Protected` 且合并准入条件为空的交互报 `SchemaError::UnprotectedInteraction`）。保留既有 `Schema::new(...)` 签名，内部委托 `Schema::compile` 并传入 `CompileOptions::legacy_compat()`（`enforce_fail_closed_policies = false`），使 `Schema::new` 产出的 `Schema` 同样持有完整 `CompiledSchemaPlan`。
  - **理由**：全仓有 `352` 处 `Schema::new` 与 `173` 处 `Interaction::new` 既有单测未声明准入条件（`evidence/d0/population_probe.txt`）；委托模式既让新入口严格 Fail-Closed，又保证历史 270 项测试零破坏并统一走同一条编译管线（单一事实来源）。
  - **被否方案**：强制 `Schema::new` 也默认 Fail-Closed（会破坏上百处历史单测）；维护两套独立校验路径（造成多副本漂移）。
  - **若错了的返工后果**：破坏 `Q-02..Q-06` 公共 `Schema` 构造语义。

- **D-02（既有 Spec 结构体零破坏兼容与 `JoinKeySpec` / `version` 承载方案）**：
  - **结论**：保持既有 12 个 `ComputationSpec` 内嵌 Spec 结构体公开字段完全不变，为缺少 `::new` 的 9 个 Spec（`SummationSpec`、`WeightedSummationSpec`、`AverageSpec`、`EverySpec`、`AnySpec`、`TransformSpec`、`RealTimeSpec`、`DictionaryComputationSpec`、`CustomComputationSpec`）补齐带可选参数的 `::new` 构造器。将 `join_key : JoinKeySpec?` 与 `version : String?` 作为一等字段置于 `ComputationBinding`（以及 `Property::new` 等便捷构造器的可选参数，编译期脱糖入归一化 `ComputationBinding`）；新建的 `MinSpec`、`MaxSpec`、`LatestBySpec`、`LookupSpec`、`KeyedProjectionSpec`、`RecordStateMachineSpec` 在自身结构体中直接携带 `join_key`（极值算子）与 `version`。`Schema` 公开 `resolved_bindings() -> Array[ComputationBinding]` 与 `find_computation_binding(id : String) -> ComputationBinding?`；`ComputationRegistry` 额外提供 `register_binding_factory`（优先于旧 `register_factory`）以便 `Q-03` 无缝读取 `JoinKeySpec`。
  - **理由**：实测存在 `399` 处既有聚合 Spec 裸结构体字面量（`evidence/d0/population_probe.txt`），修改旧 Spec 字段会引发大规模测试改写；放在 `ComputationBinding` + `Schema` 归一化视图与新 Spec 中，既零破坏又保持强类型无魔法字符串。
  - **被否方案**：直接修改 `CountSpec`..`AnySpec` 字段；或把 `KeyEquiJoin` 编码进 `property_name` 字符串。
  - **若错了的返工后果**：`Q-03` 无法在不改 `src/core` 的前提下拿到 `JoinKeySpec`。

- **D-03（`src/core` 纯度、`DecimalValue` 精确十进制算术与 `sha256_hex` 唯一权威）**：
  - **结论**：`src/core/moon.pkg` 仅引入标准库 `moonbitlang/core/bigint`（零 FFI，三目标验证通过见 `evidence/d0/moonbit_v1_probe.txt`）。`ScalarType` 新增 `Decimal(precision~ : Int32, scale~ : Int32)`（校验 `1 <= precision <= 38` 且 `0 <= scale <= precision`）；`DecimalValue` 以 `{ unscaled : @bigint.BigInt, scale : Int32 }` 表示，提供 `from_string`（纯字符解析，不经 `Double`）、`from_int64`、`to_string`、`rescale`、`add`/`sub`/`mul`/`div_trunc`/`compare` 与 `#derive(Eq, Debug)`。所有代数表达式（`CheckConstraint` 的 `ScalarExpr`）和外部过程补丁（`FieldPatchExpr`）一律建模为纯无环枚举 AST，严禁闭包与 `Ref`。将 `src/migration/sha256.mbt` 中的纯 MoonBit `sha256_hex`（及规范化 JSON 哈希辅助 `canonical_json_stringify` / `sha256_canonical_json`）提取为 `src/core/sha256.mbt` 公开函数，`src/migration/sha256.mbt` 改为薄委托复用 `@core.sha256_hex`。
  - **理由**：消除 `sha256_hex` 跨包副本，确保 `src/core` 严格满足 `wasm-gc` 与 Perceus 零环纪律，`DecimalValue` 零 `Int64` 溢出与零 `Double` 污染。
  - **被否方案**：用 `Int64` 存 `DecimalValue`（乘法易溢出且不支持 `precision > 18`）；保留双份 SHA-256 实现。
  - **若错了的返工后果**：`Q-02` 驱动/存储定点数编解码与幂等哈希键需返工 `src/core`。

- **D-04（`Schema` 单向持有 `CompiledSchemaPlan` 与 Perceus 零环图表示）**：
  - **结论**：`Schema` 增加公开只读访问方法（`schema.plan() -> CompiledSchemaPlan`、`schema.resolved_bindings()`、`schema.effective_conditions(interaction_name)`、`schema.outboxes()`、`schema.scheduled_triggers()`、`schema.external_processes()`、`schema.explain_plan()`），`Schema` 单向持有 `plan : CompiledSchemaPlan`（及归一化绑定与外部端口列表）；`CompiledSchemaPlan` 绝不持有指向 `Schema` 或任何 `Entity`/`Relation` 的反向引用，全部节点、边、索引、路由表均使用 `String` 名称键和 `Array` / `Int32` Arena 下标。
  - **理由**：严格满足 Perceus 原生无循环回收器要求，且 `CompiledSchemaPlan` 完整支持 `#derive(Eq, Debug)` 便于快照断言。
  - **被否方案**：`CompiledSchemaPlan` 持有 `Schema` 引用或循环指针对象。
  - **若错了的返工后果**：原生目标长跑内存泄漏（`perceus_stress_test` 退化）。

- **D-05（定理 1 唯一写者与 `ExternalProcess` + `RecordStateMachine` 受控协同特例）**：
  - **结论**：`Schema::compile` 建立派生所有权表 `owner_map : Map[String, DerivedOwnerEntry]`，覆盖：① `Entity` / `Relation` 整表计算（及 `Filtered`/`Merged`）；② 单属性 `Property` 计算与 `computed_expr`；③ `LookupSpec` 全部投影目标列；④ `RecordStateMachineSpec` 的 `state_property` 与全部 `owned_properties`；⑤ `ExternalProcessSpec` 的 `attempt_fence_property`（严格独占）。任意冲突立即抛出 `SchemaError::DuplicateDerivedOwner(target~, first_owner~, second_owner~)`。唯一受控协同特例：同一宿主实体上 `ExternalProcessSpec` 与 `RecordStateMachineSpec` 可协同管辖同一个 `state_property`，前提是编译期校验通过 `ExternalProcessSpec` 声明的触发态与所有终态目标值（若有静态字面量状态赋值）均属于该 `RecordStateMachineSpec.states` 的合法状态节点；否则抛出 `SchemaError::InvalidExternalProcess`（或 `InvalidComputation`）。同时验证 `ExternalProcessSpec.attempt_fence_property` 存在且类型为 `Int`，且不得被任何其他计算重复管辖。
  - **理由**：严格对齐架构决策文档方向二与 Q-01 边界条款。
  - **被否方案**：允许多个普通状态机共享同一列（违背单一写者定理）。
  - **若错了的返工后果**：`Q-04` `ExternalProcess` 无法合法接管状态流转。

- **D-06（`CompiledSchemaPlan` 六大反向推导 Pass 精确语义与冲突拦截）**：
  - **结论**：在 `src/core/compiler.mbt` 实现顺序执行的 6 个纯函数 Pass：
    - **Pass 1**：收集所有消费 `_InteractionEvent_` 或某具体 `interaction_name`（及 `EventSource`）的活跃消费者（`StateMachine`、`RecordStateMachine`、`Transform(EventTrack)`、`ScopedSequence`、`Custom(event_deps)`、`OutboxSpec`、`ExternalProcessSpec`、`RecordMutationSideEffect`）。若 `persistence == Ephemeral` 且存在任意活跃消费者 → 报 `SchemaError::ConflictingPersistenceAnnotation`；若 `ActionKind::Get` 携带 `AdmissionSnapshot`（含条件内嵌锁）或 `IdempotencySpec` 且 `read_consistency == Replica` → 报 `SchemaError::ConflictingReadConsistencyAnnotation`；对 `ActionKind::Get` + `Auto`：无消费者且无锁无幂等 → `ExecutionMode::ReadOnlyQuery`、`persist_interaction_event = false`、`run_retention_hook = false`；无消费者但有锁或幂等 → `TransactionalRead`（走主库 `ReadCommitted` 事务但 `persist_interaction_event = false`）；有消费者或 `TransactionalAudit` → `TransactionalWrite`、`persist_interaction_event = true`。
    - **Pass 2**：为每个绑定构建精确四维订阅描述符（交互通道 `interaction_names` + 记录变更通道 `(record_name, mutation_kind, watched_fields)`），为每个交互计算可达订阅者列表与 `skip_scheduler_wakeup`。
    - **Pass 3**：为每实体/关系反向汇总 `live_old_columns: Array[String]` 及 `requires_full_old_record_snapshot: Bool`（来自阿贝尔聚合 key/value 列、极值 group/order/value 列、`Lookup` 源指针与目标投影列、`KeyedProjection` 源属性、`FilteredEntity` 谓词列、`StateMachine`/`RecordStateMachine` 触发匹配列，以及 `Update`/`Delete` 级 `OutboxSpec` / `RecordMutationSideEffect`）。
    - **Pass 4**：提取每实体/关系的 `redacted_secret_columns`、`pii_bindings`、`external_blob_columns`，以及每交互的 `redacted_payload_items`、`external_blob_payload_items`、`retain_payload_after_commit`。
    - **Pass 5**：从 `PolicyBinding`/`Condition`/`FilteredEntity`/`FilteredRelation` 的 `BoolExp`、内联外键、`LookupSpec`（宿主指针列 + 目标匹配键）、`Keyed GroupBy` 源分组键、`Min/Max/LatestBy` 复合键 `(group_key..., order_or_value_col)`、`StateTransfer`/`RecordStateMachine` 目标匹配键、`HierarchyMatch` 父键、`EntityRetention` 分区/排序/时间列自动合成 `InferredIndexSpec`（含 `IndexSpec` 与 `reason : String`），按确定性顺序对显式 `UniqueConstraint` / `IndexSpec` 及已合成索引执行左前缀包含消重（同一表、相同 `where_clause`、相同 `method == BTree` 时，若已有索引列前缀覆盖候选索引列，则省略候选）。
    - **Pass 6**：对每个交互与事件源沿依赖图求传递闭包，计算 `ExecutionIsolation::ReadOnly | ReadCommitted | Serializable`（无锁无幂等 `ReadOnlyQuery` → `ReadOnly`；仅含原生行锁/CAS/原子增量算子 → `ReadCommitted`；含显式声明需可串行化保护的 `Custom` 或数据轨道位置 `Transform` 更新删除风险标记 → `Serializable`）与 `route_to_read_replica : Bool`（仅当 `ReadOnly` 且 `ReadConsistency::Replica`）。
  - **理由**：100% 对应《编译器黄金总纲》第 2–4 节且纯函数可自省。
  - **被否方案**：将分析散落在 `storage` 与 `runtime` 运行期临时计算（导致规则漂移且无法在 `wasm-gc` 上做静态编译期快照断言）。
  - **若错了的返工后果**：`Q-02`（盲 UPDATE、索引 DDL、副本路由）与 `Q-03`（`Min/Max/LatestBy` 索引保障）无法直接消费 `CompiledSchemaPlan`。

- **D-07（`ActionKind::Get` 执行、`ReadExecutor` 抽象与 `register_action` 严格拦截）**：
  - **结论**：`DispatchResult` 新增 `data : Array[@storage.Record]` 与 `read_only : Bool`；`DispatchOptions` 新增 `query~ : GetQueryOptions? = None`（含 `match_exp?`、`attribute_query?`、`modifier?`）。在 `src/runtime/` 内部引入 `priv enum ReadExecutor { Driver(&@driver.DatabaseDriver); Tx(&@driver.TransactionConn) }`，统一承载 `ConditionCheckContext` 与 `AfterDispatchContext` 的只读查询方法，使 `ReadOnlyQuery` 路径全程不开启 SQL 事务！对 `ActionKind::Get` 合并 `DataPolicy`（`match_exp` 按 `And` 收紧，`attribute_query` 当策略非空时取交集防越权扩列，`modifier` 合并 limit/offset/order_by）并执行查询填充 `DispatchResult.data`。`Controller::register_action` 签名改为 `-> Unit raise RuntimeError`，若目标交互为 `ActionKind::Get` 立即抛 `RuntimeError::Unsupported`（仅 `src/activity/manager.mbt` 一处非测试源码需加 `raise` 传播，其余全为测试文件）。新增 `Controller::dispatch_event_source(event_source_name, ctx, options?) -> DispatchResult raise RuntimeError`，复用事件源幂等、事件落库、拓扑传播与阶段 P 钩子。
  - **理由**：彻底打通 `Get` 读链路与无事务零写库路径，同时保证只读策略单调收紧。
  - **被否方案**：用只读空事务跑 `Get`（违背零写事务锁与无事务只读设计）。
  - **若错了的返工后果**：`Q-02` 只读副本分流（`read_replica_driver`）将难以复用同一无事务只读通道。

- **D-08（`ComputationTarget::Properties` 多列目标与 `ComputationOutput::RecordPatch` 全链路）**：
  - **结论**：`ComputationTarget` 新增 `Properties(record~ : String, properties~ : Array[String])`，`ComputationOutput` 新增 `RecordPatch(Map[String, @driver.SqlValue])`。
    - `DerivedFieldGuard::from_schema` 遍历 `schema.resolved_bindings()`，对 `Properties(record~, properties~)` 仅将 `properties` 列注册为只读派生列，绝不将 `record` 标为 `derived_entities`（同表普通事实列继续自由写入）。
    - `ComputationRegistry::resolve_schema_handles` 改为遍历 `schema.resolved_bindings()`，按目标精确管辖键去重（`Properties` 按排序后的规范列集键去重），在 `computation_spec_kind_key` 补齐 `"Min"`、`"Max"`、`"LatestBy"`、`"Lookup"`、`"KeyedProjection"`、`"RecordStateMachine"` 六个新工厂键。
    - `Scheduler`：`dep_matches_producer` 对 `Properties(record=e, properties=ps)` 仅在依赖显式命中 `e.<p>`（`p in ps`）或跨表引用 `e` 时建边（同表另一 `Property`/`Properties` 只要未引用 `ps` 中的列就不建边，彻底避免同表假环）；`initialize_all`、Phase A（新建行若 `ps` 存在缺失/空列则初始化）、`resolve_target_hosts` 均支持 `Properties`；`apply_computation_output` 处理 `RecordPatch(patch)` 时做单次原子 `update_in_tx` / `update_relation_by_id_in_tx`（若包含 `_isDeleted_` 且为真则走硬删），只发出 1 条含完整新旧快照的 `RecordMutationEvent`。
  - **理由**：一次冻结多列派生运行时协议，供 `Q-03` 的 `LookupHandle` 与 `RecordStateMachineHandle` 直接落地。
  - **被否方案**：将多列拆分为多个单列 `Property` 句柄（重现 Torn Row 中间态与 N 倍查库）。
  - **若错了的返工后果**：`Q-03` 无法在不改 `src/runtime` 的前提下实现 `Lookup` 与 `RecordStateMachine`。

- **D-09（四维 $O(1)$ 事件路由、静态隔离级别与细分并发冲突错误）**：
  - **结论**：
    - 在 `ComputationHandle` 上利用 MoonBit 1.0 默认 Trait 方法（`= _`）新增 `event_interaction_names(Self) -> Array[String] = _`（默认返回 `[]`，表示按旧 `event_dep_sources` 兼容通配）与 `watched_fields_for_source(Self, String) -> Array[String] = _`（默认返回 `[]`，表示通配该实体所有字段）；在 `StateMachineHandle`（`src/computations/state_machine.mbt`）覆写 `event_interaction_names` 与 `watched_fields_for_source`（从 `transfer.trigger_match` 提取 `interaction_name == ...` 与 `trigger_keys`）。
    - `ComputationSourceMap` 新增交互名精确索引 `interaction_event_subscribers : Map[String, Array[Int32]]`、通配交互事件订阅者 `wildcard_interaction_subscribers : Array[Int32]`、以及记录-字段级路由索引（按 `(record_name, mutation_kind, field)` 精准投递，带通配兜底）。当路由 `_InteractionEvent_` `Create` 事件时，仅查 `interaction_event_subscribers.get(interaction_name)` 与 `wildcard_interaction_subscribers`，使 200+ 无关 `StateMachine` 下唤醒候选数严格为 $O(\text{实际订阅数})$！同时暴露路由统计/诊断方法（或 `Scheduler` / `ComputationSourceMap` 查询接口）便于单元测试精确断言候选唤醒数。
    - `Controller::dispatch` 当 `DispatchOptions` 未显式指定隔离级别（`isolation : @driver.IsolationLevel?` 或保留默认 `ReadCommitted` 并新增 `use_plan_isolation : Bool = true` 标志保持现有构造器零破坏兼容）时，直接采用 Pass 6 静态推导的 `ExecutionIsolation` 开启事务。
    - `RuntimeError` 新增 `ConcurrencyConflict(kind~ : ConcurrencyConflictKind, entity~ : String, record_id~ : String, detail~ : String)`（`ConcurrencyConflictKind = StateCasMismatch | VersionConflict | FenceLost`）。
    - **动作内/业务事务内安全组合子派发**：`BusinessTransactionScope::dispatch` 已有完整的 `SAVEPOINT` 组合子派发能力；对于 `ActionWriteContext::dispatch`，检查是否已处于既有测试预期拒绝嵌套派发的契约（先核对 `runtime_test.mbt` / `pg_business_tx_and_post_commit_test.mbt` 对 `ActionWriteContext::dispatch` 的既有断言，在不违背既有 `NestedDispatch` 契约的前提下提供显式 `dispatch_sub_interaction` 或在 `BusinessTransactionScope` 明确支持安全组合子派发）。
  - **理由**：保证 `Q-01` 四维 $O(1)$ 路由与静态隔离级直达目标，同时 100% 兼容既有所有 `ComputationHandle` 实现与测试。
  - **被否方案**：移除默认 Trait 方法强改全仓所有 mock Handle；或保持全量扫描后在句柄内跳过。
  - **若错了的返工后果**：200+ 状态机性能契约失败或破坏既有 `NestedDispatch` 单元测试。

- **D-10（无递归两阶段同事务 `RuntimeHook`、`on_schedule_timer` 与 `PiiErasureHook` 冻结契约）**：
  - **结论**：在 `RuntimeHook`（使用 MoonBit 1.0 默认空实现 `= _` 保持既有全部实现零破坏）上新增两个明确阶段的同事务钩子与一个定时器桥接钩子：
    1. `async fn after_propagation_before_finalize(Self, ComputationContext, Array[@storage.RecordMutationEvent]) -> Array[@storage.RecordMutationEvent] raise RuntimeError = _`：在 `Scheduler::propagate` 收敛之后、`after_dispatch` 与幂等结果封存之前调用；若钩子返回非空受控状态推进事件（如 `Q-04` `ExternalProcess` 自增 `attempt_fence`），`Controller` 将其追加进 `events` 并执行**单次非重入** `Scheduler::propagate`（绝不再次回调 `after_propagation_before_finalize` 或 `before_commit` 递归！），从而保证 `after_dispatch` 与幂等缓存读到最新围栏值；
    2. 保留既有 `before_commit(Self, &@driver.TransactionConn, Array[@storage.RecordMutationEvent]) -> Unit raise RuntimeError` 明确作为**幂等封存后、`COMMIT` 前**的最终信箱落库阶段（供 `Q-04` 原子写入 `_Outbox_` 与 `_ScheduledTrigger_`）；
    3. `async fn on_schedule_timer(Self, ComputationContext, TimerScheduleRequest) -> Unit raise RuntimeError = _`（其中 `TimerScheduleRequest` 含 `trigger_key`、`record_name`、`record_id`、`due_at_ms`、`generation_fence`、`payload_json`、`cancel`），供 `Q-03` `RealTime` 零耦合通知 `Q-04` `_ScheduledTrigger_`（并在 `ComputationContext` 暴露 `schedule_timer` 便捷转发方法）；
    4. 新增独立 Trait `PiiErasureHook`（`async fn on_erase_subject(Self, &@driver.TransactionConn, String, String, PiiErasureMode) -> Int32 raise RuntimeError`）及 `Controller::register_pii_erasure_hook`，供 `Q-02` 主体擦除执行器与 `Q-04` `_Outbox_` 零耦合联动。
  - **理由**：一次性冻结 `Q-02`/`Q-03`/`Q-04` 所需的全部跨包运行时扩展点，且利用默认方法保持既有 `RuntimeHook` 实现零破坏。
  - **被否方案**：在 `before_commit` 里递归调用 `propagate`（会导致无限重入与幂等结果过期）。
  - **若错了的返工后果**：`Q-03` 与 `Q-04` 并行 `worktree` 被迫修改 `src/runtime/` 引发合并冲突。

- **D-11（`CompileOptions::legacy_compat` 对 `Schema::new` 历史环路测试的向后兼容开关，应工作者 `M-01.2` 提问补充）**：
  - **结论**：在 `CompileOptions` 增加 `enforce_acyclic_dependencies : Bool` 字段：`CompileOptions::default()`（`Schema::compile` 默认配置）设为 **`true`**，严格在编译期对所有单跳/多跳及关系点路径环路抛出 `SchemaError::CyclicDependency(cycle_path~)`；仅 `CompileOptions::legacy_compat()`（供历史 `Schema::new` 委托）设为 `false`，以便保留既有 `src/computations/computations_test.mbt`（L2355-2390）与 `src/declaration_taboo_fuzz_test.mbt`（L1478-1560）对运行期 `Controller::build_source_map()` 抛出 `RuntimeError::CyclicComputationDependency` 的 100% 原样覆盖；同时确保 `CompiledSchemaPlan` 及后续 Pass 1–6 的图遍历全程使用 `visited` 集合防环，即使在 `legacy_compat` 环路 Schema 下也绝不死循环。
  - **理由**：严格遵循 Task 价值判断「保持已有测试套件向后兼容全绿」与 `D-01`「`Schema::new` 通过 `CompileOptions::legacy_compat()` 零破坏兼容历史 270 项测试」，同时丝毫不放宽 `Schema::compile` 定理 2 编译期强制无环保证，且保留了运行期 `Scheduler` 环路兜底测试的真实覆盖。
  - **被否方案**：方案 A（修改上述 2 处既有测试的预期错误类型，会削弱运行期 `build_source_map` 环路检测回归测试覆盖并改动既有测试契约）。
  - **若错了的返工后果**：若某 `legacy_compat` 环路 Schema 进入 Pass 1–6 未做 `visited` 保护可能导致死循环，通过在所有图遍历强制 `visited` 集合即可根除。

## 4. 风险清单

| 编号 | 不确定的量 | 依赖它的决定 | 状态 | 消除方式与分支 |
|---|---|---|---|---|
| R-01 | `moonbitlang/core/bigint` 与纯 `sha256_hex` 在 `wasm-gc`/`native`/`js` 三目标下零 FFI、零警告、支持 `#derive(Eq, Debug)` | D-03 | **已退休** | 立项期已用独立三目标最小实验验证通过（`evidence/d0/moonbit_v1_probe.txt`）；规避已弃用的 `BigInt::from_string`。 |
| R-02 | `Interaction::new` 默认 `Protected` 与 `Schema::new` 对全仓既有 `352` 处 `Schema::new` / `173` 处 `Interaction::new` 测试的兼容性 | D-01 | **已退休** | 立项期人口扫描确认（`evidence/d0/population_probe.txt`）：采用 `Schema::compile` 默认 `enforce_fail_closed_policies=true` + `Schema::new` 走 `legacy_compat()`，零破坏既有测试。 |
| R-03 | 全仓既有 Spec 结构体字面量数量与修改字段的破坏面 | D-02 | **已退休** | 立项期人口扫描确认 `399` 处含 `record_name:` 的聚合 Spec 裸字面量，`0` 处 `Property`/`Entity`/`Relation`/`Interaction`/`Schema` 裸字面量（`evidence/d0/population_probe.txt`）；采用保留旧 Spec 字段 + `ComputationBinding.join_key` 方案。 |
| R-04 | MoonBit 1.0 默认 Trait 方法（`= _`）在跨包实现体与 `&Trait` 对象上的三目标支持情况 | D-09, D-10 | **已退休** | 立项期跨包最小实验已在 `wasm-gc`/`native`/`js` 上零警告实测通过（`evidence/d0/moonbit_v1_probe.txt`）。 |
| R-05 | 新增 `ScalarType::Decimal`、`BoolExp::HierarchyMatch` 与 6 个新 `ComputationSpec` 变体在下游 5 个子包（`storage`/`computations`/`async_computations`/`migration`/`activity`）的穷尽匹配与既有 270 项测试兼容性 | D-02, D-03 | **已退休** | M-01.1/M-01.2 已同步补齐全仓跨包模式匹配，Cycle 2 干净克隆全量 `bash scripts/ci.sh` 在 `wasm-gc`（23/23）、`native`（280/280）、`js`（280/280）全绿零警告且 `.mbti` 零分叉（证据：`evidence/cycle-2/verifier_m01_full_clean_clone.txt`）。 |
| R-06 | `CompiledSchemaPlan` 六大 Pass 在多模块边界与复合约束组合下的边角逻辑（`Get`+`AdmissionSnapshot`+`Replica`、`Min/Max/LatestBy` 左前缀消重、`ExternalProcess`+`Outbox` 活跃度传播） | D-06 | **已退休** | M-02.1 完整实现 Pass 1–Pass 6、闭合 Cycle 3 缺陷 `D-C3-01..D-C3-03` 及全部同类项；Cycle 4 干净克隆全量复验 `bash scripts/ci.sh`（`wasm-gc` `34/34`、`native` `291/291`、`js` `291/291`）、150-seed 双目标压测、5/5 独立坏真值变异与 5 项深度对抗性边缘探针（三目标 `39/39`）全部通过（证据：`evidence/cycle-4/verifier_m02_clean_clone.txt`）。 |
| R-07 | 无事务 `ReadExecutor` 与 `BusinessTransactionScope::dispatch`、`ActionWriteContext::dispatch`（既有 `NestedDispatch` 契约）以及 `Properties` 同表多算子共存的边界兼容 | D-07, D-08, D-09 | **已退休** | `M-03.1`/`M-03.2` 实证 `BusinessTransactionScope` 复用外层事务、`ActionWriteContext::dispatch` 保持 `NestedDispatch`、同表 `Properties` + 普通事实列写入无假环且守卫精准；Cycle 8 闭合 `D-C7-01` 并完成单一权威收敛与 5 项双目标对抗探针（含 SQLite/PG、`ExternalProcess`、`MergedEntity`/`MergedRelation`），全仓 `bash scripts/ci.sh`（`311/311`）通过，随 `M-03` 完成正式退休（证据：`evidence/cycle-8/verifier_m03_cycle8_clean_clone.txt`）。 |
| R-08 | 两阶段同事务 `RuntimeHook`（`after_propagation_before_finalize` + `before_commit`）绝不递归重入，且 `after_dispatch` 与幂等缓存读到最新推进值 | D-10 | **已退休** | M-03.1 已实现无递归两阶段 `RuntimeHook` 及双阶段 Spy Hook 契约测试，Cycle 5（`ADV-C5-2` 多 Phase 1 钩子无重入与失败回滚）与 Cycle 6 干净克隆双目标（`native`/`js`）独立复验零退化全通过，随 `M-03.1` 接受正式退休（证据：`evidence/cycle-5/verifier_m03_1_clean_clone.txt`、`evidence/cycle-6/verifier_m03_1_cycle6_clean_clone.txt`）。 |

## 5. 验收契约

### 契约 C-01（核心目标 1：Open Schema、v2 纯 AST 冻结与编译期三大定理）
- **人口的权威来源**：
  1. `src/core/pkg.generated.mbti` 导出的全部公开类型与函数全集（权威 AST 人口，检验无闭包、无 `Ref`、全部 `#derive(Eq, @debug.Debug)` 且 `wasm-gc`/`native`/`js` 三目标一致）；
  2. 多模块 Open Schema 测试矩阵与编译期三大定理正/负向用例全集（3+ 模块外部绑定、内联脱糖、唯一写者含 `ExternalProcess`+`RecordStateMachine` 协同特例、环路检测、准入 `AND` 合取与 `Protected` Fail-Closed、`DecimalValue` 精确十进制算术与 `sha256_hex` FIPS 向量）。
- **信任基**：MoonBit 1.0 编译器（`moonc v1.0.0-rc1` `--deny-warn` 三目标检查、`moon info` `.mbti` 生成器）与既有 `src/core/core_test.mbt`（13 项）。
- **未知即失败**：`src/core` 任一未覆盖的 `ComputationSpec` / `BoolExp` / `ScalarType` 变体或未识别的绑定目标均视为未知并直接报错失败；`moon check --deny-warn --target wasm-gc ./src/core` 任一警告或失败即判定失败。
- **残余容忍**：**0**（同 Task 价值判断：编译期三大定理、`DecimalValue` 零溢出零精度损失、Perceus 零环、`wasm-gc` 纯度与编译警告容忍度均为 0）。
- **资格化方式**：正向验证全套 24 个 v2 核心符号与多模块合法 Schema 编译通过；负向（坏真值敏感性）验证：分别注入双写者、跨模块依赖环、漏绑策略的 `Protected` 交互、非法 `ExternalProcess` 状态名、非法 `Decimal` 精度/字符串，判定器必须精确抛出对应 `SchemaError` 变体；对 `src/core` 全部公开 `.mbti` 做三目标零警告检查。
- **立项期真实切片运行**：
  - 切片：`src/core` 既有 `13` 项测试 + `24` 个目标 v2 AST 符号扫描（`evidence/d0/baseline_slice_counts.txt`、`evidence/d0/slice_timing.txt`）。
  - 计数：既有测试通过 `13`、失败 `0`；目标 v2 AST 符号已实现 `0`、缺失 `24`、未知 `0`。
  - 单位成本：5 次实测 `moon test --target wasm-gc ./src/core` 中位耗时 `60ms`（样本：`60, 58, 60, 59, 60 ms`），平均每测试 ~`4.6ms`。

### 契约 C-02（核心目标 2：`CompiledSchemaPlan` 六大反向推导 Pass 与可解释快照）
- **人口的权威来源**：
  1. 黄金总纲规定的全部 6 个编译 Pass（Pass 1–Pass 6）及可解释诊断快照接口；
  2. 40 个固定种子（`seed = 1..40`，验收可扩展至 `150` 种子）的确定性 `mulberry32` 多模块 Schema 生成器，交叉检验六大 Pass 输出不变量（如：任何有活跃订阅的交互 `persist_interaction_event` 绝不为 `false`；任何 `inferred_indexes` 无冗余左前缀重复；任何 `live_old_columns` 必覆盖所有下游聚合/查找引用列）。
- **信任基**：MoonBit 1.0 `moon test`（`wasm-gc`/`native`/`js` 三目标）与 `Schema::compile` 确定性纯函数语义。
- **未知即失败**：`CompiledSchemaPlan` 面对未知交互、未知实体或未覆盖的新算子规格时不得静默跳过，必须有明确归类或在编译期报错；40-seed 生成器任一种子违背任意 Pass 不变量即打印精确 `seed` 并失败。
- **残余容忍**：**0**（六大 Pass 零误剪枝、零漏推导、零冗余左前缀索引、零冲突标注漏拦截）。
- **资格化方式**：正向验证六大 Pass 快照断言（覆盖无消费者 `Get` 零写库、外挂绑定升格、`Get`+行锁+`Replica` 报 `ConflictingReadConsistencyAnnotation`、`Ephemeral`+订阅报 `ConflictingPersistenceAnnotation`、四维路由表、`live_old_columns`、Redacted/PII/Blob 清单、左前缀消重索引、Pass 6 静态隔离级）；负向验证：人工破坏单个 Pass（如注释掉左前缀消重或漏扫 `OutboxSpec` 活跃度）时，契约测试与 40-seed 不变量判定器必须立即变红。
- **立项期真实切片运行**：
  - 切片：6 个编译 Pass 符号与诊断 API 在当前基线核查（`evidence/d0/baseline_slice_counts.txt`）。
  - 计数：已实现 Pass `0/6`，缺失 `6`，未知 `0`。
  - 单位成本：基于 `src/core` `wasm-gc` 5 次实测中位 `60ms`（`evidence/d0/slice_timing.txt`），单轮 6 Pass + 40-seed 契约预计 `< 500ms`。

### 契约 C-03（核心目标 3：运行时竖切闭环、四维 $O(1)$ 路由与扩展契约冻结）
- **人口的权威来源**：
  1. 全仓所有子包及 `bash scripts/ci.sh`（覆盖 `src/core`、`src/driver`、`src/storage`、`src/runtime`、`src/computations`、`src/async_computations`、`src/migration`、`src/activity`、根包 `src/` 共 9 个包，native/js/wasm-gc 三目标）；
  2. 运行时 v2 专项竖切契约套件（覆盖：`Get` 返回 `DispatchResult.data` 且 `_InteractionEvent_` 行数严格为 `0` → 挂载 `ComputationBinding` 后自动落库并更新计数；200+ 无关 `StateMachine` Schema 单次交互候选唤醒句柄数严格等于实际订阅数而非 `>= 200`；独立 `EventSource` 派发；`Properties` 多列派生 + `RecordPatch` 同表共存普通事实列写入；Pass 6 静态隔离级别直达；`ConcurrencyConflict` 细分错误；两阶段同事务 `RuntimeHook` 无递归重入与 `on_schedule_timer` / `PiiErasureHook` 冒烟）。
- **信任基**：`bash scripts/ci.sh` 统一门禁脚本、本机 SQLite 与本机 Docker 隔离测试 PostgreSQL（`127.0.0.1:55439`）。
- **未知即失败**：`Controller` / `Scheduler` / `ComputationRegistry` 遇到未注册新算子（`strict=true`）、`Get` 注册写动作、`Properties` 写越权或跨目标 `.mbti` 分叉均直接失败。
- **残余容忍**：**0**（核心运行时语义、$O(\text{实际订阅数})$ 路由、既有 270 项测试向后兼容、`ci.sh` 全绿零警告均 0 残余容忍）。
- **资格化方式**：正向验证全部运行时专项契约 + `bash scripts/ci.sh`（native + js + wasm-gc）；负向验证：将四维路由退化为通配路由时 200+ 状态机测试必须因候选数 `> 实际订阅数` 立即变红，往 `Properties` 管辖列直写必须触发 `DerivedFieldWriteForbidden`，为 `ActionKind::Get` 调用 `register_action` 必须抛出 `RuntimeError::Unsupported`。
- **立项期真实切片运行**：
  - 切片：`bash scripts/ci.sh` 全量门禁 + `src/runtime` 6 项目标符号检查（`evidence/d0/baseline_slice_counts.txt`、`evidence/d0/slice_timing.txt`）。
  - 计数：既有全仓测试通过 `270/270`（native）、`270/270`（js）、`13/13`（wasm-gc）；目标 v2 运行时符号已实现 `0/6`，缺失 `6`。
  - 单位成本：`src/core + src/runtime` 单次 native 增量测试 `531ms`；完整 `bash scripts/ci.sh` 全量门禁 `127s`（作为每里程碑标 `待审` 与验收时的完整门禁成本基线）。

## 6. 圈计划

| 里程碑 | 前置 | 覆盖要求 | 退休风险 | 进度量 | 预计圈数 |
|---|---|---|---|---|---|
| **M-01**（竖切片） | 无 | `REQ-01`, `REQ-02`, `REQ-07`（core 侧） | `R-05` | `core_v2_symbols_and_contracts_missing(down)` | 2 |
| **M-02** | `M-01` | `REQ-03` | `R-06` | `compiler_passes_missing(down)` | 1–2 |
| **M-03** | `M-02` | `REQ-04`, `REQ-05`, `REQ-06`, `REQ-07`（全仓收口） | `R-07`, `R-08` | `runtime_contracts_missing(down)` | 2 |

### M-01：竖切片——全套 v2 纯无环 AST 冻结、Open Schema 三大编译期定理与跨包穷尽匹配首轮同步
- **可观察结果**：`src/core/` 完整定义全部 v2 纯无环 ADT（`Decimal`/`DecimalValue`、`CheckConstraint`/`ScalarExpr`、`IndexSpec`、`HierarchyMatch`、`JoinKeySpec`、`MinSpec`/`MaxSpec`/`LatestBySpec`/`LookupSpec`/`KeyedProjectionSpec`/`RecordStateMachineSpec`、`OutboxSpec`/`ScheduledTriggerSpec`/`ExternalProcessSpec`/`FieldPatchExpr`、四族标注、`sha256_hex`）与 `SchemaModule`/`ComputationBinding`/`PolicyBinding`/`InteractionVisibility`/`Schema::compile` 三大编译期安全定理；跨包穷尽匹配与 `sha256_hex` 复用同步完成；契约 `C-01` 全部通过且 `src/core` 三目标与全仓 `moon check --deny-warn` 全绿。
- **验收命令**：
  - `moon check --deny-warn --target wasm-gc ./src/core && moon test --target wasm-gc ./src/core`
  - `moon check --deny-warn --target native && moon check --deny-warn --target js`
  - `moon test --target native ./src/core && NODE_PATH="$PWD/node_modules" moon test --target js ./src/core`
  - 标 `待审` 时：`moon info && moon fmt && bash scripts/ci.sh`
- **进度量反映不了的完成条件**：`src/core` 全部公开类型均无闭包/无 `Ref`、全部 `#derive(Eq, @debug.Debug)`、`Schema` 绝无反向引用环、`src/migration/sha256.mbt` 已复用 `@core.sha256_hex`、契约 `C-01` 负向坏真值验证留证。
- **初始步划分**：
  - **M-01.1**：在 `src/core/` 落地全部 v2 纯 AST（含 `DecimalValue`、纯 `sha256_hex`、约束/索引/层级谓词、新计算与外部过程规格、四族标注、`CompiledSchemaPlan` 骨架与既有结构体可选字段扩展），并同步补齐下游 5 个子包穷尽匹配与 `src/migration` 复用 `@core.sha256_hex`，使 `moon check --deny-warn` 三目标全绿、`src/core` 既有测试通过。
  - **M-01.2**：在 `src/core/` 完整实现 `SchemaModule`、`ComputationBinding`、`PolicyBinding`、`Schema::compile`（含内联脱糖与定理 1/2/3 全部校验含 `ExternalProcess`+`RecordStateMachine` 协同特例），编写契约 `C-01` 专项测试（3+ 模块组装、正/负向定理矩阵、`DecimalValue` 精确算术、`sha256_hex` 向量），执行 `moon info && moon fmt && bash scripts/ci.sh` 全绿后标 `待审`。

### M-02：`CompiledSchemaPlan` 六大 `反向推导` 静态编译 Pass 与可解释诊断快照
- **可观察结果**：`Schema::compile`（及 `Schema::new`）完整运行 Pass 1–Pass 6 产出不可变、无环、可自省的 `CompiledSchemaPlan`，暴露纯函数编译诊断/解释查询 API，契约 `C-02`（全 6 Pass 正/负向快照 + 40-seed 确定性多模块不变量校验器 + 坏真值自检）在 `wasm-gc`/`native`/`js` 三目标全绿。
- **验收命令**：
  - `moon check --deny-warn --target wasm-gc ./src/core && moon test --target wasm-gc ./src/core`
  - 标 `待审` 时：`moon info && moon fmt && bash scripts/ci.sh`
- **进度量反映不了的完成条件**：六大 Pass 全部冲突错误（`ConflictingPersistenceAnnotation`、`ConflictingReadConsistencyAnnotation`）有精确负向用例；左前缀消重覆盖 `UniqueConstraint` 与显式/合成 `IndexSpec`；40-seed 确定性生成器零失败且坏真值敏感性留证。
- **初始步划分**：
  - **M-02.1**：实现 Pass 1–Pass 6 全部推导逻辑与 `CompiledSchemaPlan` 诊断解释 API，编写契约 `C-02` 测试套件（含 40-seed 确定性生成器与坏真值自检验证），`moon info && moon fmt && bash scripts/ci.sh` 全绿后标 `待审`。

### M-03：运行时竖切闭环、四维 $O(1)$ 路由、多列 `Properties` 目标、扩展契约冻结与全仓收口
- **可观察结果**：`src/runtime/`（及 `src/computations/state_machine.mbt` 路由接口覆写、跨包兼容适配与 `src/facade.mbt` 根包重导出）完整打通 `ActionKind::Get` 数据查询与 `Auto` 零写库/订阅自动升格、`Controller::dispatch_event_source`、`ComputationTarget::Properties` & `ComputationOutput::RecordPatch` 全链路、四维 $O(1)$ `ComputationSourceMap` 精准路由（200+ 无关状态机实测）、Pass 6 静态隔离级直达、`ConcurrencyConflict` 细分错误，以及冻结两阶段无递归同事务 `RuntimeHook` / `on_schedule_timer` / `PiiErasureHook` 契约；契约 `C-03` 与全仓 `bash scripts/ci.sh` 一次性全绿。
- **验收命令**：
  - 步级检查点：`moon check --deny-warn --target native && moon test --target native ./src/core ./src/runtime ./src/computations`
  - 标 `待审` 时：`moon info && moon fmt && bash scripts/ci.sh`
- **进度量反映不了的完成条件**：`src/facade.mbt` 重导出全部新增公开类型/函数/Trait；native 与 js `.mbti` 零漂移零分叉；两阶段 `RuntimeHook` 零递归重入留证；200+ 状态机路由候选唤醒数 $O(\text{实际订阅数})$ 留证。
- **初始步划分**：
  - **M-03.1**：落地 `ActionKind::Get` 数据查询（`DispatchResult.data`、`GetQueryOptions`、`DataPolicy` 合并）、`ReadExecutor`（无事务 `Driver` vs 事务 `Tx`）、`register_action` 拦截 `Get`、零写库 `ReadOnlyQuery`/订阅升格分流、`Controller::dispatch_event_source`、Pass 6 静态隔离级别直达、`ConcurrencyConflict` 细分错误，以及冻结 `RuntimeHook` 两阶段钩子 / `on_schedule_timer` / `PiiErasureHook` 契约与对应单测（退休 `R-08`）。
  - **M-03.2**：落地 `ComputationTarget::Properties` & `ComputationOutput::RecordPatch` 全链路（`DerivedFieldGuard`、`ComputationRegistry` 6 个新工厂键与归一化绑定遍历、`Scheduler` 精确列集判边与原子多列写回）、四维 $O(1)$ `ComputationSourceMap` 与 `StateMachineHandle` 精准订阅键覆写（含 200+ 无关状态机路由复杂度实测）、`src/facade.mbt` 全量重导出与全仓跨包收口，跑通契约 `C-03` 与 `moon info && moon fmt && bash scripts/ci.sh` 全绿后标 `待审`（退休 `R-07`）。

## 7. 估算与硬预算

- **预计总圈数 `C = 6`**（5 个初始实现步 + 1 圈缺陷修正/复验缓冲）：
  - **估算依据**：无本项目历史终止总结实测值，以下基于立项期实测编译/测试耗时（`evidence/d0/slice_timing.txt`：`src/core` 增量测试 `60ms`，`src/core+src/runtime` 增量测试 `531ms`，完整 `ci.sh` `127s`）与经验假设：单步工作者墙钟预计 `8–15 min`，单圈验收（含干净克隆与受影响门禁/完整 `ci.sh`）预计 `4–8 min`，复评频率假设 `<= 1` 次。
  - **下一次核对点**：`M-01` 完成验收（第 2 圈结束）后，按实测步墙钟与缺陷率核对剩余里程碑估算。
- **用户明确硬预算**：
  - 付费外部调用上限：**0**（已用量：`0`；全部离线本地 SQLite + 本机 Docker `127.0.0.1:55439`）。
  - 编译警告与核心不变量残余容忍：**0**（`moon check --deny-warn` 与三份契约均不允许放宽）。
  - 队列约束：不设外部硬圈数上限；超 `C` 不触发自动停止，按协议「复评与停止」评估。
