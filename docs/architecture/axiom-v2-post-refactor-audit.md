# Axiom v2 重构后白盒审计与一次性收口修复规格（`axiom-v2-final-polish`）

> [!IMPORTANT]
> **背景与定位**：`fluxionlab/axiom` 已完成 `Q-01..Q-06` Axiom v2 核心架构队列并合入 `main`（`e5d4077`，全仓 `bash scripts/ci.sh` 444/444 全绿）。经过全仓 `.mbt` 源码逐行白盒审计确认：Axiom v2 的整体架构无需任何结构变更，但存在 **7 项明确、局部的实现期漏配、复杂度回退、表达力/防旁路缺口与工程卫生项**。
> 本文档作为单任务 `orchestrated-task`（任务 slug：`axiom-v2-final-polish`）的权威需求规格，要求在不破坏任何既有架构契约的前提下一次性根因收口全部 7 项问题，为紧接着重写 40+ 模块生产系统 `Mesh` 扫清最后障碍。

---

## 一、必须一次性闭环修复的 7 项具体问题清单

### 1. 消除 `EventDepSpec` 通配污染导致的 `Auto Get` 全库退化陷阱（`src/core/` + `src/computations/`）
- **现状与源码定位**：
  - `src/core/computation.mbt:98-104` 中的 `EventDepSpec` 缺少可选 `interaction_names : Array[String]?` 过滤字段（区别于 `StateMachine`、`RecordStateMachine`、`OutboxSpec` 与 `ExternalProcessSpec`）。
  - 在 `src/core/compiler_passes.mbt:749-763`（`EventTrack Transform`）与 `841-853`（`Custom.event_deps`）中，`record_event_entity_subscription(ed.record_name, None, ...)` 将 `_InteractionEvent_` 写入 `event_entity_wildcards`，导致 `binding_subscribes_to_interaction`（`compiler_passes.mbt:871-882`）对**全库所有 `Interaction` 返回 `true`**——只要全仓存在 1 个未限定交互名的 `_InteractionEvent_` 事件依赖，全仓所有 `Auto Get` 交互都会失去 `ReadOnlyQuery` 零写库与只读副本路由能力，且所有 `Ephemeral` 交互直接编译失败。
- **收口要求**：
  1. 为 `EventDepSpec` 增加可选 `interaction_names : Array[String]`（默认空数组表示不按交互名过滤；提供便捷构造器 `EventDepSpec::for_interactions(...)`，同时保持既有构造器兼容）；
  2. 当 `interaction_names` 非空时：Pass 2（`compiler_passes.mbt`）仅登记指定的 `interaction_names`（绝不置位 `event_entity_wildcards`），Pass 1 仅升格被点名的交互，运行时 `ComputationSourceMap` 与 `Transform` / `Custom` 句柄按四维 `(_InteractionEvent_, Create, interaction_name)` $O(1)$ 精确路由，其余无关 `Auto Get` 保持 `ReadOnlyQuery` 零写库；
  3. 在 `CompiledSchemaPlan` 诊断输出中明确标注是否存在通配 `_InteractionEvent_` 监听器以便开发者自省。

### 2. 修复 `RealTimeHandle` 在定时器到期唤醒时的隐藏全表扫描（`src/computations/` + `src/async_computations/`）
- **现状与源码定位**：
  - `ScheduledTriggerEngine::execute_realtime_trigger`（`src/async_computations/scheduled_trigger.mbt:3661-3687`）在触发到期 `RealTime` 定时器时，已将精确的 `record_id`、`host_entity`、`trigger_key`、`generation_fence` 放入合成的 `_ClockTick_` 事件记录中；
  - 但 `RealTimeHandle::resolve_target_ids`（`src/computations/real_time.mbt:330-358`）在收到 `_ClockTick_` 时未读取 `event.record` 中的目标 `record_id`（与宿主匹配校验），无条件调用 `find_all_host_ids(ctx, entity)` 扫描整张宿主表并对每行发 2 次 `_RealDictionary_` 点查。
- **收口要求**：
  - 当 `_ClockTick_` 事件携带精确目标 `host_entity` / `record_id`（匹配当前 `RealTimeHandle` 宿主）时，`RealTimeHandle::resolve_target_ids` 必须走 **$O(1)$ 单主键直达定位**并校验当前定时器代际/到期条件，**严禁调用 `find_all_host_ids` 全表扫描**；
  - 仅在调用方无目标参数手动触发全局 `Controller::recompute_time_dependent()`（广播式 `_ClockTick_`）时才扫描到期宿主；补齐 SQL 查询计数测试证明大表（如 500 行）单行 `RealTime` 到期唤醒仅访问该单行。

### 3. 将 `Every` 与 `Any` 升级为真正的 $O(1)$ 双计数器增量维护（`src/computations/`）
- **现状与源码定位**：
  - `src/computations/bool_agg.mbt:35-102` 与 `src/computations/agg_common.mbt:4707-4725, 4858-4895` 中，`EveryHandle` 与 `AnyHandle` 在“证人丢失”方向（如 `Any` 删除/迁出 `true` 行或 `true -> false`，`Every` 删除/迁出 `false` 行或 `false -> true`）返回 `NeedsFullRecompute`，触发 `ctx.find_records` 拉回同组全部源记录内存重算，偏离《四大核心架构决策》§1.2 规定的阿贝尔群 $O(1)$ 计数器复杂度。
- **收口要求**：
  - 参照 `AverageHandle` 的持久化双状态模式（在 PostgreSQL `ReadCommitted` 下先对 Entity 宿主加 `FOR UPDATE` 行锁），在 `_RealDictionary_` 中按 `(computation_id, scope_or_host_id)` 维护 **`(total_count, matched_count)`** 两个 `Int64` 计数器（初始化、`setup`、迁移接管/回填同步对齐该计数器状态）：
    - 源记录增、删、谓词真值翻转及 `KeyEquiJoin` / `RelationPath` 跨组迁移（$g_1 \to g_2$）均在 $O(1)$ 时间内更新 `(total_count, matched_count)` 并直接推导布尔结果（`Any := matched_count > 0`；`Every(not_empty=false) := matched_count == total_count`；`Every(not_empty=true) := total_count > 0 && matched_count == total_count`），**零源表 `find_records` 扫描**；
    - 仅当历史库缺失字典计数器种子时才执行一次性初始化回填；通过 SQL 计数探针与差分模糊测试验证证人丢失路径零源表全组扫描。

### 4. 为 `AdmissionLockMode` 增加支持运行时动态 `root_id_path` 的层级子树行锁（`src/core/` + `src/runtime/` + `src/migration/`）
- **现状与源码定位**：
  - `src/runtime/admission_snapshot.mbt:308-322, 434-460` 中，`RecordLock` 支持通过 `id_path` 从运行时 `InteractionContext`（如 `"payload.folder_id"`）动态提取主键，但 `MatchLock` 编译 `BoolExp::HierarchyMatch` 时不接收 `InteractionContext`，只能锁编译期写死的静态 `root_id`（迫使 `src/mesh_reference_archetype_test.mbt:171, 249-260` 硬编码 `subtree_lock_root_id="node_root_a"`）。
- **收口要求**：
  1. 在 `@core.AdmissionLockMode` 新增 **`HierarchyLock(record_name~, parent_key~, root_id_path~, direction~, include_self~, max_depth~, attribute_query~)`**（并提供便捷构造器与编译期字段/路径合法性校验、Pass 5 `parent_key` 自动索引覆盖及 `migration` 清单编码）；
  2. 运行时 `acquire_admission_snapshot` 从 `InteractionContext` 按 `root_id_path` 动态提取根节点 ID，编译为参数化 `WITH RECURSIVE ... ORDER BY "id" COLLATE "C" ASC FOR UPDATE` 锁定整棵动态子树并放入密封 `AdmissionSnapshotView`；
  3. 同步更新 `src/mesh_reference_archetype_test.mbt` 中的目录树移动/加锁场景，移除硬编码 `subtree_lock_root_id`，改用运行时 `payload` 驱动的动态 `HierarchyLock` 并通过双连接 PostgreSQL 并发锁验证。

### 5. 补齐跨模块自然键归约定位、`SubDecimal`/`If` 补丁 AST、定理 1 所有权闭合与封死 `ComputationContext` 旁路直写后门
- **现状与源码定位**：
  - `src/mesh_reference_archetype_test.mbt:1186-1265` 中，`MediaJob` 终态结算联动跨模块 `CreditBalance`（通过唯一自然键 `workspace_id` 关联）时，因缺少非主键唯一键目标定位与 `SubDecimal` / `If` 表达式，退而在 `Custom` 回调中通过公开字段 `ctx.storage.update_in_tx(ctx.tx, ..., [])` 旁路直写了未被绑定声明的 `available` / `reserved` 列且丢弃了变更事件。
  - 同时：
    - `src/core/compile.mbt:1772-1807` 与 `src/core/schema.mbt:323-330` 中，`ExternalProcessSpec` 的 `on_started / on_completed / on_failed / on_cancelled / on_expired` 非状态补丁列及 `ScheduledTriggerSpec.on_due_patches` 补丁列未纳入定理 1 `DuplicateDerivedOwner` 与 `DerivedFieldGuard`；
    - `src/core/compile.mbt:1673-1691`（`validate_external_process_state_coownership`）的 `_ => ()` 通配分支放行了共管 `state_property` 上的动态 `OutcomePath` / `EventPath` 表达式；
    - 同步补丁求值器 `src/computations/patch_eval.mbt:131-157` 与异步补丁求值器 `src/async_computations/field_patch_eval.mbt:617-676` 对 `Div / Mod` 除零行为不一致（一个返回 `Null`，一个抛错）；
    - `Relation` 宿主上的 `RecordStateMachine`（`src/computations/record_state_machine.mbt:953-1030`）未走 SQL `WHERE` 级条件 CAS。
- **收口要求**：
  1. **补齐补丁与标量表达式 AST**：在 `ScalarExpr` / `FieldPatchExpr` 中支持条件分支 **`If(cond~, then_expr~, else_expr~)`**、动态定点数减法 **`SubDecimal(host_field~, delta_expr~)`**（以及动态整数加减 `AddInt` / `SubInt` 或在 `ScalarExpr` 中安全引用受控输入值），并统一同步与异步两套补丁求值器的算术/除零语义；
  2. **支持 `RecordStateMachine` 按宿主唯一自然键定位目标**：除按主键 `target_id_path` / `Relation` 定位外，允许声明按宿主唯一属性键定位（如 `target_lookup_key : String?` 配合 `target_id_path`，例如 `CreditBalance.workspace_id == event.workspace_id`，编译期校验该列在宿主上具备唯一约束或主键并由 Pass 5 确保索引），同时为 `Relation` 宿主补齐 SQL `WHERE` 条件 CAS 更新；
  3. **闭合定理 1 与共管状态静态校验**：将 `ExternalProcessSpec.on_*` 的非状态受管结果列与 `ScheduledTriggerSpec.on_due_patches` 目标列纳入定理 1 冲突检测（与无关 `Lookup`/`Summation` 冲突时报 `DuplicateDerivedOwner`，允许同宿主 `ExternalProcessSpec`、`ScheduledTriggerSpec` 与 `RecordStateMachine` 在显式声明的受管列上协同）及 `DerivedFieldGuard`；在 `validate_external_process_state_coownership` 中**严禁**对共管 `state_property` 使用非静态枚举集合的动态任意字符串路径（如裸 `OutcomePath`；使用 `If` 分支时递归校验所有叶子字面量均属于 `rsm.states`）；
  4. **封死 `ComputationContext` 旁路写库后门并重构 `Mesh` 原型账本联动**：收紧 `@runtime.ComputationContext` 的底层写能力（隐藏直接裸调 `ERStorage` 写接口的公开字段，仅保留受控只读查询与 `schedule_timer` 等合法方法，所有计算写入一律经由 `ComputationOutput` 受 `Scheduler` 与 `DerivedFieldGuard` 统一管辖和传播事件）；将 `src/mesh_reference_archetype_test.mbt` 中的 `CreditBalance` 预留/实结/退费重构为 100% 正门声明式实现（`RecordStateMachine` 自然键定位 + `SubDecimal`/`AddDecimal`/`If` 或受管 `ComputationTarget::Properties` `RecordPatch`），确保零旁路写库且变更事件完整向下游传播。

### 6. 修复 `src/migration/` 两处算子分支漏配与单连接池会话锁自饿死隐患（`src/migration/` + `src/driver/`）
- **现状与源码定位**：
  1. `src/migration/recompute_executor.mbt:3531-3568` 与 `src/migration/keyset_batch.mbt:855-926` 在执行 `StateOnly + StateGraphMapping` 状态重映射与存量状态合法性校验时，只匹配了 `Some(@core.ComputationSpec::StateMachine(sm_spec))`，**漏配了 `Some(@core.ComputationSpec::RecordStateMachine(rsm_spec))`**；
  2. `src/migration/recompute_executor.mbt:379-447` 的 `decode_bool_exp_json`（旧 `FilteredEntity` 视图谓词反序列化）与 `src/migration/dependency_graph.mbt:122-150` 的 `extract_bool_exp_atom_keys` **漏配了 `"HierarchyMatch"`**（`manifest.mbt:511` 已编码 `"HierarchyMatch"`，反序列化会抛 `ManifestCorrupted`）；
  3. 当 `PostgresDriver::open(url, max_connections=1)` 配置为单连接池时，`acquire_migration_lock`（`src/migration/lock.mbt:312-343`）独占池中唯一连接持有会话级 `pg_try_advisory_lock`，导致后续迁移查询/事务在同一 `driver` 上申请第 2 条连接时发生无限自等待死锁。
- **收口要求**：
  - 在单事务与 Keyset 分批迁移路径中完整补齐 `RecordStateMachine` 的 `StateGraphMapping` 重映射与存量状态合法性门禁；
  - 在 `decode_bool_exp_json` 与 `extract_bool_exp_atom_keys` 中完整补齐 `"HierarchyMatch"` 分支；
  - 对 `PostgresDriver(max_connections=1)` 执行需要会话锁的迁移操作时，要么为 Advisory Lock 建立池外独立专用物理连接（迁移结束立即关闭），要么在检测到 `max_connections < 2` 时立即快速失败抛出结构化配置错误（绝不允许无限挂起自锁死）；均需补充专项回归测试。

### 7. API 人体工学打磨、链式外部过程触发、悬空字段清理与源码注释卫生（全仓收口）
- **收口要求**：
  1. **修复编译期无用索引误合成与清理悬空 `Property.computed_expr`**：
     - `Condition.predicate` 仅在内存对请求 `InteractionContext.payload` 求值而不查数据库表，修正 Pass 5 `extract_indexes_from_conditions`（`src/core/compiler_passes.mbt:2845-2856`）不再把纯 payload 校验谓词误当作 `data_record` 物理列合成冗余数据库索引（数据库列过滤继续由 `DataPolicy.match_exp` 等真实表谓词合成索引）；同时增强 `eval_payload_bool_exp` 支持 `DecimalValue` 精确数值比较；
     - 移除从未实现运行时求值的悬空字段 `Property.computed_expr`（及关联死分支），避免误导业务建模者；
  2. **支持受控链式外部过程与定时器联动**：在 `settle_external_process` 与 `drain_due_triggers` 的事务内传播管线中调用非重入的 Phase 1 外部过程检查（带有界链深保护，如 `max_chain_depth = 8` 防配置死循环），使“`ExternalProcess A` 结算完成将下游作业推进至触发态 → 同事务自动递增 `ExternalProcess B` 的 `attempt_fence` 并投递 `_Outbox_`”开箱可用；
  3. **顶层 `@axiom` 人体工学优化**：
     - 统一重复的距离度量枚举：让 `@storage` 复用 `@core.VectorMetric`（保留 `pub type DistanceMetric = @core.VectorMetric` 类型别名，零破坏兼容）；
     - 在根包 `src/facade.mbt` 新增一站式运行时装配工厂（如 `@axiom.new_managed_controller` / `ManagedRuntime`），自动完成 `builtin_computation_registry` 注册并按编译后 `Schema` 声明自动实例化挂载 `OutboxEngine`、`ScheduledTriggerEngine`、`ExternalProcessEngine`（同时保留手动细粒度构造 API），并在 `README.mbt.md` 展示；
     - 补齐 `Property::bytes`、`ScopedSequenceInitializer::new` 等缺失便捷构造器及常用驱动/存储宿固有方法转发；
  4. **源码注释术语卫生（遵循 `docs/agent-project-profile.md` §5.5）**：扫描并清理 `src/**/*.mbt` 注释与测试名中残留的内部开发轮次/缺陷单编号（如 `Q-06`、`BUG-M02-*`、`DEF-C*`、`REQ-0*`、`C03-*`、`D-02` 等），全部替换为自解释的专业架构术语。

---

## 二、无人值守工程约束与价值判断基线

1. **工具链与权威门禁**：
   - Shell 环境前置：`export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"`。
   - 完整外部判定门禁：`bash scripts/ci.sh`（覆盖格式校验、`moon info` 双目标 `.mbti` 零漂移与零分叉、`native`/`js` 零警告静态检查、`src/core` `wasm-gc` 编译与测试、`native` 与 `js` 在 SQLite + 真实 PostgreSQL `127.0.0.1:55439` 上的全量测试）。
2. **数据库隔离与 Perceus 零环红线**：
   - 严禁触碰宿主机 `127.0.0.1:5432` 或非 `axiom-pg-test` 容器；PostgreSQL 测试仅通过 `@driver.with_isolated_pg_db` 在 `127.0.0.1:55439` 上创建并清理自身 `axiom_test_<wt_hash>_<seq>` 独立库；外部参考目录严格只读。
   - 新增或修改的任何数据结构、工厂与钩子在 `--target native` Perceus 引用计数下必须保持严格单向无环 DAG（同步在 `src/perceus_stress_test.mbt` 覆盖新增一站式装配工厂与链式 `ExternalProcess`）。
3. **准入分类与价值判断**：
   - **准入分类**：**B 类（判定器优先）**——凡涉及全称复杂度或全仓规范的主张（如“`RealTime` 单行触发零全表扫描”“`Every`/`Any` 证人丢失零源表全组查询”“非点名 `Auto Get` 在存在 `EventDepSpec(interaction_names=...)` 时保持零写库”“`src/**/*.mbt` 零内部轮次黑话残留”），必须先建立可执行判定器（SQL 语句计数探针、坏真值敏感性自检、全仓源码正则扫描断言）并在基线上先红后绿。
   - **残余容忍**：上述 7 项需求的功能正确性、双数据库一致性、Perceus 无环性与 `moon check --deny-warn` 编译警告残余容忍度均为 **0**；`src/` 非测试源码注释中内部轮次代号残余容忍度为 **0**。
   - **抽样策略**：受影响的生成式/差分模糊套件（`v2_relational_ivm_generative_fuzz`、`v2_record_state_machine_fuzz`、`managed_effects_generative_fuzz`、`migration_generative_fuzz`、`declaration_taboo_fuzz`）在常驻 CI 保持 `40` 固定种子全绿，并在验收阶段以 `>= 150` 种子（迁移模糊套件 `>= 120` 种子）验证零失败。
   - **付费上限**：**0 付费外部调用**（全部离线运行于本机 SQLite 与 `axiom-pg-test` Docker 容器）。
   - **范围判定**：本规格列出的 7 项及其直接触发的跨包接口/`.mbti`/`README.mbt.md` 同步均在范围内；不改动 Axiom v2 既有核心架构分层。
   - **降级分支**：不接受以跳过 PostgreSQL 验证、保留隐藏全表扫描或放宽 `DerivedFieldGuard` / `ComputationContext` 封装作为降级交付。
