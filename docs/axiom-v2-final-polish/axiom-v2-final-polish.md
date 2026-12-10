```text
status: 已完成
design-round: 1/3
cycle: 7/8
current-milestone: M-04
milestones: 4/4
risks: 7/7
progress: polish_contract_gaps(down): 42, 31, 27, 18, 15, 11, 2, 0
reentries: 0
next-step: 已完成（M-01..M-04 全部已完成、R-01..R-07 全部已退休、42/42 契约 polish_contract_gaps=0、Perceus 直跑 PASS、5 项扩展种子模糊套件双后端 0 失败、干净克隆 bash scripts/ci.sh 100% 全绿；交主 agent 写终止总结并执行 git push origin main）
```

# 设计文档：`axiom-v2-final-polish`（Axiom v2 重构后白盒审计 7 项一次性收口修复）

## 1. 背景与基线

- **Git 基线**：`main` 分支提交 `bc7f700`（`docs(v2): add post-refactor white-box audit and final polish spec`，紧接 `Q-01..Q-06` 队列完成提交 `e5d4077`），工作树在生成本任务文件前干净。
- **既有完整门禁基线**：`bash scripts/ci.sh` 在 `bc7f700` 上 100% 全绿，耗时 `167s`（`2m47s`）：`moon fmt --check` 通过、`moon info` 双目标 `.mbti` 零漂移零分叉、`moon check --deny-warn`（`native`/`js`）零警告、`src/core` `wasm-gc` `34/34`、`native` `444/444`、`js` `444/444`（证据：`evidence/d0/baseline_ci.txt`）。
- **Perceus 原生直跑基线**：`reference/measure_perceus_rss.mjs` 直跑 `_build/native/debug/test/axiom.blackbox_test.exe perceus_stress_test.mbt:0-1`（`200` vs `600` 迭代）实测 `Low: rss=16433152 B, peak=5751264 B`、`High: rss=16367616 B, peak=5685728 B`（双指标增量 `-65536 B`，`PASS`，证据：`evidence/d0/perceus_baseline_rss.txt`）。
- **全仓白盒现状证据（7 项需求 `d0` 实测）**：
  - `count_progress.mjs` 对 3 份可执行契约判定器（`C-01` 15 项、`C-02` 16 项、`C-03` 11 项，合计 42 项）在 `bc7f700` 上实测 `pass=0, fail=42, unknown=0, polish_contract_gaps=42`（证据：`evidence/d0/progress_slice.txt`、`c01_slice.txt`、`c02_slice.txt`、`c03_slice.txt`）。
  - 源码实测调研：全仓 210 个 `src/**/*.mbt` 文件中，56 个非测试文件含 `579` 处内部轮次/缺陷代号注释、88 个测试文件含 `894` 处注释/测试名代号（已按 `d1` 扩展权威正则重扫）；`src/runtime/` 外存在 `168` 处直接 `ctx.storage.*` / `ctx.tx.*` / `comp_ctx.storage.*` / `comp_ctx.tx.*` 访问（其中 `src/mesh_reference_archetype_test.mbt:1250` 直接 `ctx.storage.update_in_tx` 旁路写库；`src/async_computations/async_cleanup_test.mbt:1495` 的 `hctx` 属 `AsyncCleanupHookContext` 而非 `ComputationContext`）；`computed_expr` 残留在 10 个 `.mbt`/`.mbti` 文件中；`PostgresDriver::try_acquire_advisory_lock` 在 `pg_native.mbt:754` 与 `pg_js.mbt:897` 均调用 `self.acquire_conn()` 占用连接池槽位，在 `max_connections=1` 时必然导致后续迁移事务自饿死。

## 2. 目标与完成定义

| Task 目标 / 编号要求 | 承重关系 | 确立方式与证据口径 |
|---|---|---|
| 核心目标 1 | — | 契约 `C-01`（`reference/check_c01_perf_routing_locks.mjs` `15/15` 全绿、`unknown=0`）+ 大表 SQL 计数探针 + `v2_relational_ivm_generative_fuzz` `>= 150` 种子双后端零失败 + SQLite/PG 双连接并发锁测试 |
| 核心目标 2 | — | 契约 `C-02`（`reference/check_c02_ownership_encapsulation_migration.mjs` `16/16` 全绿、`unknown=0`）+ `declaration_taboo_fuzz`/`v2_record_state_machine_fuzz`/`managed_effects_generative_fuzz` `>= 150` 种子 & `migration_generative_fuzz` `>= 120` 种子双后端零失败 + 真实 PG `max_connections=1` 迁移回归 |
| 核心目标 3 | — | 契约 `C-03`（`reference/check_c03_ergonomics_chaining_hygiene.mjs` `11/11` 全绿、`unknown=0`）+ `reference/measure_perceus_rss.mjs` 直跑原生压测零泄漏 + 干净克隆 `bash scripts/ci.sh` 100% 通过 + `git push origin main` 远端同步 |
| `REQ-01` | 核心目标 1 | `C01-01..C01-04` + `core`/`runtime`/`computations` 双后端测试（精确 `EventDepSpec::for_interactions` 不置位 `event_entity_wildcards`，无关 `Auto Get` 保持 `ReadOnlyQuery` 零写库，`CompiledSchemaPlan::explain()` 汇总 `wildcard_interaction_listeners`） |
| `REQ-02` | 核心目标 1 | `C01-05..C01-07` + `>= 500` 行宿主表 SQL 计数探针（精确 `_ClockTick_` 走单主键直达，零 `find_all_host_ids` 全表扫描；保留广播 `recompute_time_dependent()` 扫描语义） |
| `REQ-03` | 核心目标 1 | `C01-08..C01-11` + SQL 计数探针（`Every`/`Any` 证人丢失与跨组迁移零源表 `find_records` 扫描）+ 迁移 `set_backfill` 字典同步 + `v2_relational_ivm_generative_fuzz` `>= 150` 种子双后端零失败 |
| `REQ-04` | 核心目标 1 | `C01-12..C01-15` + Pass 5 `parent_key` 自动索引 + `migration` 清单编解码 + `Mesh` 零硬编码 `subtree_lock_root_id` + 真实 PG 双连接动态子树并发锁测试 |
| `REQ-05` | 核心目标 2 | `C02-01..C02-12` + 同步/异步 `If`/`SubDecimal`/除零一致性测试 + 自然键定位 & `Relation` SQL `WHERE` CAS 测试 + 定理 1/`DerivedFieldGuard`/共管状态 `declaration_taboo_fuzz` `>= 150` 种子 + `ComputationContext` 封口与 `Mesh` 账本 100% 正门声明式重构 |
| `REQ-06` | 核心目标 2 | `C02-13..C02-16` + `RecordStateMachine` 单事务/Keyset `StateGraphMapping` 回归 + `"HierarchyMatch"` 清单往返回归 + 真实 PG `max_connections=1` 迁移回归 + `migration_generative_fuzz` `>= 120` 种子双后端零失败 |
| `REQ-07` | 核心目标 3 | `C03-01..C03-11` + Pass 5 零冗余 payload 索引 & `DecimalValue` payload 比较测试 + 零 `computed_expr` 全仓扫描 + 链式 `ExternalProcess A -> B` & `max_chain_depth = 8` 回归 + `@storage.DistanceMetric` 别名 + `@axiom.ManagedRuntime` / `new_managed_controller` & `README.mbt.md` & `perceus_stress_test.mbt` + 全仓 210 个 `.mbt` 零内部代号残留 |

- **完成定义**：全部 3 份核心目标契约通过（`polish_contract_gaps = 0`, `unknown = 0`）、全部 7 项风险 `已退休`、全部 4 个里程碑 `已完成`、5 项扩展模糊套件双后端 0 失败、Perceus 直跑零泄漏、干净克隆 `bash scripts/ci.sh` 全绿且 `git push origin main` 同步完成。无任何降级或放宽。

## 3. 决定登记

- **`D-01`（`EventDepSpec` 精确交互路由与通配诊断，`REQ-01`）**：
  - **结论**：在 `@core.EventDepSpec` 新增 `interaction_names : Array[String]`（`EventDepSpec::new` 默认 `[]` 保持兼容，新增 `EventDepSpec::for_interactions(alias_name, interaction_names, ...)` 固定绑定 `record_name=interaction_event_entity_name, mutation_type=Create`）；同步联动 `src/core/schema.mbt:1546`（`validate_event_deps` 校验 `interaction_names` 均指向已声明交互）、`src/migration/manifest.mbt:642`（`encode_event_dep_spec` 序列化）与 `src/computations/deps_common.mbt:1688`（`event_matches_any_dep` 运行时按交互名过滤）；Pass 2 在 `EventTrack` 与 `Custom.event_deps` 中，当 `ed.interaction_names.length() > 0` 且 `ed.record_name == interaction_event_entity_name` 时逐一登记精确 `event_entity_names`，**绝不置位 `event_entity_wildcards`**；`TransformHandle` 与 `CustomHandle` 实现 `ComputationHandle::event_interaction_names` 返回去重精确交互名列表（仅在存在无限定 `_InteractionEvent_` 依赖时返回空数组回退通配）；`CompiledSchemaPlan` 新增 `wildcard_interaction_listeners() -> Array[String]` 并在 `CompiledSchemaPlan::explain()` 输出 `wildcard_interaction_listeners: [...]` 汇总行。
  - **理由**：与 `StateMachine`、`RecordStateMachine`、`OutboxSpec`、`ExternalProcessSpec` 的现有四维路由架构完全对称；零破坏既有调用方。
  - **证据**：`src/core/computation.mbt:98-115`、`src/core/compiler_passes.mbt:749-763,841-882`、`src/core/plan.mbt:251-330`。
  - **被否替代方案**：引入新的 `EventDepKind` 枚举拆分——会破坏全部既有构造点与 `migration/manifest.mbt` 序列化。
  - **错误返工后果**：若 `TransformHandle`/`CustomHandle` 遗漏 `event_interaction_names`，运行时调度器仍会对无关交互唤醒句柄；在 `M-01.1` 双后端计数测试立即暴露。

- **`D-02`（`RealTimeHandle` 精确目标 `_ClockTick_` 单主键直达，`REQ-02`）**：
  - **结论**：在 `RealTimeHandle::resolve_target_ids` 处理 `_ClockTick_` 时，先读取 `event.record` 中的 `host_entity` 与 `record_id`（以及可选 `trigger_key`/`generation_fence`）：若两者均存在且非空，当 `host_entity != entity` 时直接返回 `[]`（零查询），当 `host_entity == entity` 时仅对单一 `[record_id]` 调用 `is_host_due(ctx, Some(rid))`（并校验当前持久化定时器代际/到期状态），**严禁调用 `find_all_host_ids`**；仅当 `_ClockTick_` 未携带目标 `record_id`（即 `Controller::recompute_time_dependent()` 全局广播）时才调用 `find_all_host_ids` 扫描到期宿主。
  - **理由**：`ScheduledTriggerEngine::execute_realtime_trigger`（`src/async_computations/scheduled_trigger.mbt:3661-3678`）已将 `host_entity`、`record_id`、`trigger_key`、`generation_fence` 完整写入合成 `_ClockTick_` 事件，仅消费端未读取。
  - **证据**：`src/async_computations/scheduled_trigger.mbt:3661-3687`、`src/computations/real_time.mbt:330-360`。
  - **被否替代方案**：另建第二套定时器分发通道——重复维护事务传播与重arm逻辑，违背单一事实源。
  - **错误返工后果**：局部在 `src/computations/real_time.mbt`，无跨里程碑接口返工。

- **`D-03`（`Every`/`Any` 持久化双计数器与迁移双点缓存失效对齐，`REQ-03`）**：
  - **结论**：参照 `AverageHandle` 的 `__axiom_avg__:<handle_id>:<host_key>` 事务内持久化模式，为 `EveryHandle` 与 `AnyHandle` 在 `_RealDictionary_` 中按 `__axiom_bool__:<handle_id>:<host_key>` 持久化 JSON 双计数器 `{"t": <total_count>, "m": <matched_count>}`（PostgreSQL `ReadCommitted` 下先经 `lock_entity_host_for_update_if_pg` 锁宿主行防丢失更新）。`compute_full` 写入该双计数器；`plan_incremental` 移除证人丢失与跨组 `KeyEquiJoin` 迁出的 `FullRecompute` 分支，一律走 `Incremental`；`compute_incremental` 按 `(delta_total, delta_matched)`（覆盖增、删、谓词翻转、关系边增删与跨组 `g1 -> g2` 迁移）$O(1)$ 更新双计数器并经 `bool_agg_eval_counts` 推导输出，仅当 `_RealDictionary_` 缺失种子（历史旧库）或计数异常 `< 0` 时执行一次性 `FullRecomputeFallback` 回填。迁移侧同步实施**双点缓存对齐**：（a）在单一权威清理入口 `src/migration/recompute_executor.mbt:1597` `clear_computation_internal_cache_in_tx` 的 `prefixes` 列表加入 `"__axiom_bool__:" + handle_id + ":"`，确保单事务重算、Keyset 分批重算与接管重算统一清除旧计数器；（b）在 `src/migration/set_backfill.mbt` 对 `Every` / `Any` 执行 SQL 集合回填时，同事务清除/写入对应 `__axiom_bool__:<handle_id>:%` 字典条目，彻底杜绝迁移后读取旧计数器漂移。
  - **理由**：彻底兑现《四大核心架构决策》§1.2 阿贝尔群 $O(1)$ 复杂度，与 `AverageHandle` 保持同一并发锁与回滚原子性模型。
  - **证据**：`src/computations/average.mbt:1-8,354-466`、`src/computations/bool_agg.mbt:15-102`、`src/computations/agg_common.mbt:4707-4738`、`src/migration/set_backfill.mbt:2434-2506`。
  - **被否替代方案**：为每个宿主实体新增物理隐藏计数列——侵入业务表 DDL 与迁移 diff，且无法覆盖全局作用域 `Every`/`Any`。
  - **错误返工后果**：若 `migration/set_backfill.mbt` 未对齐字典种子，迁移接管后首次增量删除可能基于旧计数得出错误布尔值；纳入 `C01-09` 与 `M-01.2` 迁移+增量联合测试直接锁定。

- **`D-04`（补丁 AST 扩展与同步/异步除零统一语义，`REQ-05.1`）**：
  - **结论**：在 `@core.ScalarExpr` 新增 `If(cond~ : ScalarExpr, then_expr~ : ScalarExpr, else_expr~ : ScalarExpr)`（同步补齐 `CheckConstraint` SQL DDL 编译与 `migration/manifest.mbt` 编解码），在 `@core.FieldPatchExpr` 新增 `SubDecimal(field~ : String, delta_expr~ : FieldPatchExpr)`、`AddInt(field~ : String, delta_expr~ : FieldPatchExpr)`、`SubInt(field~ : String, delta_expr~ : FieldPatchExpr)`（参数名 `field~` 与既有 `AddDecimal(field~, delta_expr~)` 保持一致）与 `If(cond~ : ScalarExpr, then_expr~ : FieldPatchExpr, else_expr~ : FieldPatchExpr)`；统一同步（`src/computations/patch_eval.mbt`，覆盖 `Decimal`/`Float`/`Int` 全部除零/取模零分支）与异步（`src/async_computations/field_patch_eval.mbt`）补丁求值器对 `Div`/`Mod` 除零行为为**统一 Fail-Fast 抛错**（同步抛 `RuntimeError::ComputationFailed`，异步抛 `AsyncError::InvalidConfiguration`），同步更新 `src/computations/patch_eval_wbtest.mbt:149` 断言并新增 `patch_eval_div_mod_zero_parity` 双边一致测试。
  - **理由**：静默返回 `Null` 在账本/配额场景会掩盖除零错误并导致余额/配额损坏，且 `src/async_computations/field_patch_eval_wbtest.mbt:251` 及 PostgreSQL（SQLSTATE `22012`）与 `DecimalError::DivisionByZero` 均采用 Fail-Fast 抛错。
  - **证据**：`src/computations/patch_eval.mbt:131-158`、`src/computations/patch_eval_wbtest.mbt:141-150`、`src/async_computations/field_patch_eval.mbt:616-677`、`src/async_computations/field_patch_eval_wbtest.mbt:251-278`。
  - **被否替代方案**：统一返回 `Null`——削弱账本算术安全性且破坏既有异步除零契约测试。
  - **错误返工后果**：局部在 AST 与两套求值器，无跨里程碑返工。

- **`D-05`（自然键定位、`Relation` SQL CAS、定理 1 闭合与 `ComputationContext` 严密封装，`REQ-05.2..05.4`）**：
  - **结论**：
    1. `RecordStateMachineSpec` 新增 `target_lookup_key : String?`（默认 `None`，保持兼容）：非空时 `Schema::compile` 校验目标列在宿主上为 `"id"` 或存在单列无条件 `UniqueConstraint` / `Entity.identity` 单键，Pass 5 确保二级/唯一索引，运行时通过该自然键唯一查出目标宿主主键 `rid` 后走统一条件 CAS 更新。
    2. 在 `src/storage/` 为 `Relation` 补齐 `compare_and_set_relation_in_tx`（执行单条参数化 `UPDATE <rel_table> SET ... WHERE id = $1 AND state = $2 [AND version = $3] [AND fence = $4] RETURNING *` 及一致的冲突分级），`RecordStateMachineHandle` 对 `Relation` 宿主直接调用该 SQL 级 CAS，彻底移除先读后无条件 `update_relation_by_id_in_tx`。
    3. `enforce_theorem_1_unique_owners` 与 `Schema::derived_fields()` 完整纳入 `ExternalProcessSpec.on_started/on_completed/on_failed/on_cancelled/on_expired` 非状态补丁目标列与 `ScheduledTriggerSpec.on_due_patches` 目标列：与无关 `Lookup`/`Summation` 等冲突报 `DuplicateDerivedOwner`，允许同宿主 `ExternalProcessSpec`、`ScheduledTriggerSpec` 与 `RecordStateMachine` 在显式声明的受管列上协同；`validate_external_process_state_coownership` 删除 `_ => ()` 通配放行，递归校验 `FieldPatchExpr::If` / `ScalarExpr::If` 所有叶子必须是属于 `rsm.states` 的静态字符串字面量，拒绝裸 `OutcomePath` / `EventPath` / 非常量表达式。
    4. **封死 `ComputationContext` 旁路后门（按执行作用域 `active_owner` 精确鉴权）**：将 `@runtime.ComputationContext` 的 `storage` 与 `tx` 字段改为 `priv`（从 `.mbti` 彻底消失），零裸 `update_in_tx`/`create_in_tx`/`delete_in_tx` 写接口，并增加内部字段 `priv active_owner : ComputationTarget?`（由 `Scheduler` / `CustomHandle` / `StateMachineHandle` / `TransformHandle` / `KeyedProjectionHandle` / `RecordStateMachineHandle` / `AsyncComputationEngine` 在调用句柄前通过 `ctx.with_owner_scope(Some(target))` 绑定，默认 `None`）：
       - **只读查询与定时方法**（始终允许）：`find_records`、`find_one`（含可选 `for_update~`）、`find_relations`、`find_relation_by_id`、`find_first_relation_by_fields_for_update(relation_name, eq_fields)`（覆盖 `src/computations/keyed_projection.mbt:1753` 关系表 `FOR UPDATE` 点查）、`count`、`aggregate`、`find_page`、`get_global_value`、`dialect()`、`tx_id()`、`schema()`、`table_map()`、`now_ms` 与 `schedule_timer`。
       - **受控内部字典方法**（`set_internal_state`、`atomic_increment_internal_state`、`atomic_cas_internal_state`）：强制要求键前缀 `"__axiom_"`，违者抛出 `RuntimeError::DerivedFieldWriteForbidden`。
       - **作用域归属受控写方法**（均严格校验 `active_owner` 且始终将变更写入 `emitted` 事件列表，越权一律抛出 `RuntimeError::DerivedFieldWriteForbidden`）：
         - `create_owned_entity` / `update_owned_entity` / `delete_owned_entity`：仅当 `active_owner == Some(ComputationTarget::Entity(entity_name))` 时放行（使 Derived `Entity` 级 `Custom`/`StateMachine`/`Transform`/`KeyedProjection`/`Async` 句柄如 `DcMirror`、`CeAudit`、`SmAlert`、`Recommendation` 合法写入自有派生实体，同时彻底封堵任何 `Property`-scoped 回调越权修改未归属列或跨实体写库）；
         - `create_owned_relation` / `update_owned_relation_by_id` / `delete_owned_relation`：仅当 `active_owner == Some(ComputationTarget::Relation(relation_name))` 时放行（使 `DcCustomLink` 等 Derived `Relation` 句柄合法工作）；
         - `atomic_delta_owned`、`compare_and_set_owned`、`compare_and_set_relation_owned`：强制校验补丁全部目标列归属 `active_owner`（`Property` 或 `Properties`）；
         - `advance_external_process_fence`：校验 `process_name` 属于已编译 `schema.external_processes` 且仅更新其声明的 `attempt_fence_property`。
       - **4 处 `async_computations` 异步回滚/SSI 测试处置**：`async_lifecycle_test.mbt:1363`（`Recommendation` 为自有派生实体）迁至 `create_owned_entity`；`async_cleanup_test.mbt:1495` 的 `hctx` 属 `AsyncCleanupHookContext` 而非 `ComputationContext`；`async_concurrency_and_retry_test.mbt:931`（`RetryAudit` 回滚探针）与 `1490`（`SharedBudget` 真实 PG SSI `40001` 写偏斜探针）迁至事务内 `_RealDictionary_` `__axiom_test_*` 键（`get_global_value` + `set_internal_state`，保持完整事务回滚与真实 PG SSI `40001` rw-antidependency 触发验证）。
       - 将 `src/mesh_reference_archetype_test.mbt` 中 `CreditBalance` 预留/实结/退费重构为 100% 正门声明式 `RecordStateMachine(target_lookup_key=Some("workspace_id"))` + `SubDecimal`/`AddDecimal`/`If`，并断言变更事件向下游派生属性/Outbox 完整传播；新增负向测试验证 `Property`-scoped `Custom` 回调尝试越权写库必抛 `RuntimeError::DerivedFieldWriteForbidden`。
  - **理由**：`d1` 完整分类确认 `src/runtime/` 外全部 `168` 处 `ctx`/`comp_ctx` 访问（含 Derived `Entity`/`Relation` `Custom`/`StateMachine`、`keyed_projection.mbt:1753` 及 `async_computations` 测试）；`priv storage`/`priv tx` + `active_owner` 作用域校验既从类型系统与运行时双层根治旁路写库，又不破坏任何合法 Derived `Entity`/`Relation` 语义或子包 DAG。
  - **证据**：`src/runtime/protocol.mbt:118-335`、`src/core/compile.mbt:1665-1808`、`src/computations/record_state_machine.mbt:953-1050`、`src/mesh_reference_archetype_test.mbt:1186-1265`。
  - **被否替代方案**：仅在 `CustomComputationHandlers` 引入第二个 `ReadOnlyComputationContext` 类型而保留 `ComputationContext.storage` 公开——仍留下外部自定义 `ComputationHandle` 或根包代码直接通过 `ctx.storage` 绕过 `DerivedFieldGuard` 的后门，不满足 `REQ-05.4` “收紧 `@runtime.ComputationContext` 底层写能力（隐藏直接裸调 `ERStorage` 写接口的公开字段）”。
  - **错误返工后果**：若某内置句柄（如 `Transform`、`KeyedProjection`、`AsyncComputationHandle`）缺少对应受控方法，会在 `M-02.2` 编译期即暴露；因在 `d0` 已全量盘点 169 处调用点，可一次完整迁移无返工。

- **`D-06`（`PostgresDriver` 池外独立物理连接 Advisory Lock 与 `migration` 补漏，`REQ-06`）**：
  - **结论**：
    1. 在 `src/driver/pg_native.mbt` 与 `src/driver/pg_js.mbt` 中，`PostgresDriver::try_acquire_advisory_lock` 不再调用 `self.acquire_conn()` 占用连接池槽位，而是直接建立一条**池外独立专用物理连接**（`native` 直接 `c_pg_connect_start(url)` + 非阻塞轮询连接；`js` 直接创建独立 `new pg.Client({ connectionString: url, types: customTypes })` 并 `client.connect()`），登记在 `self.active_advisory_locks` 中；`PostgresAdvisoryLock::release()` 执行 `pg_advisory_unlock` 后**立即销毁关闭该独立连接**（不归还池），`PostgresDriver::close()` 亦确保销毁任何未释放的专用连接。由此 `PostgresDriver::open(url, max_connections=1)` 执行在线迁移时，`max_connections=1` 的工作池仍拥有完整 1 条可用连接，彻底消除自饿死死锁且保持全语义可用。
    2. 在 `src/migration/recompute_executor.mbt`（`:3532` 与 `:3804` backfill takeover）与 `src/migration/keyset_batch.mbt`（`:856` 与 `:1252` backfill takeover）同时匹配 `StateMachine` 与 `RecordStateMachine` 执行 `StateGraphMapping` 重映射与存量状态合法性校验（提取 `RecordStateMachine` 的 `state_property`、`states`、`initial_state`，并读取宿主物理列而非 `__axiom_sm__:` 字典键）；在 `decode_bool_exp_json` 与 `extract_bool_exp_atom_keys` 完整补齐 `"HierarchyMatch"` / `BoolExp::HierarchyMatch`（提取 `parent_key`）。
  - **理由**：池外独立物理连接同时根治 `max_connections=1` 死锁与常规连接池下的长迁移槽位占用问题，且对所有用户透明可用（优于仅报错退出）。
  - **证据**：`src/driver/pg_native.mbt:26-49,749-803`、`src/driver/pg_js.mbt:53-120,892-945`、`src/migration/recompute_executor.mbt:379-447,3531-3568`、`src/migration/keyset_batch.mbt:855-926`、`src/migration/dependency_graph.mbt:122-150`。
  - **被否替代方案**：仅检测 `max_connections < 2` 快速报错——在单连接 Serverless/CLI 运维环境下可用性受限；池外专用连接在 `libpq` 与 `pg.Client` 均仅需 ~30 行代码即可根治。
  - **错误返工后果**：需确保专用连接在错误/取消/关闭路径 100% 释放不泄漏 PostgreSQL 后端进程，在 `M-03.1` 真实 PG `max_connections=1` 回归测试中同步检查 `pg_stat_activity` 连接回收。

- **`D-07`（链式外部过程有界传播、悬空字段清理、顶层 `ManagedRuntime` 工厂与全仓注释术语清零，`REQ-07`）**：
  - **结论**：
    1. Pass 5 `extract_indexes_from_conditions` 移除 `c.predicate` 索引提取分支（仅保留 `admission_snapshot`，含新增 `HierarchyLock` 的 `parent_key`）；`eval_payload_bool_exp` 补充 `DecimalValue` 与 `Int`/`Float`/`Decimal` 精确比较（复用 `@core.DecimalValue::compare`）；全仓彻底移除 `Property.computed_expr` 字段及 `core`/`migration`/测试中的死分支与旧测试。
    2. 在 `Controller` 新增 `propagate_mutations_with_phase1_in_tx(..., now_ms~, max_chain_depth~ = 8)`（默认 `max_chain_depth = 8`，`Controller.dispatch` 维持既有单波语义，而 `settle_external_process` 与 `drain_due_triggers` 调用带界循环：每波 `Scheduler::propagate` 后运行 `after_propagation_before_finalize`，若产生新事件且深度 `< max_chain_depth` 则继续传播并触发下游 `ExternalProcess` Phase 1，超过 `max_chain_depth` 则抛出结构化 `RuntimeError::ComputationFailed` 防配置死循环；每波中 `ExternalProcessEngine::before_commit` 消费合并后的全部 staged commands 一次性同事务落库 `_Outbox_` 与超时定时器）。
    3. `@storage` 将 `DistanceMetric` 改为 `pub type DistanceMetric = @core.VectorMetric` 类型别名（零破坏兼容）；在根包 `src/facade.mbt` 新增无环不可变值 `ManagedRuntime`（持有 `controller`、`outbox : OutboxEngine?`、`triggers : ScheduledTriggerEngine?`、`external_processes : ExternalProcessEngine?`，绝不向 `Controller` 反向注入持有 `ManagedRuntime` 的闭包以保证 Perceus 零环！）及 `new_managed_controller` 工厂，自动注册 `builtin_computation_registry` 并按 `CompiledSchemaPlan`/Schema 声明自动实例化并挂载三类引擎；补齐 `Property::bytes`、`ScopedSequenceInitializer::new` 等便捷构造器；同步更新 `README.mbt.md` 与 `src/perceus_stress_test.mbt`。
    4. 按 `C03-10` / `C03-11` 权威正则扫描清理全仓 210 个 `src/**/*.mbt`（56 非测试 + 88 测试）注释与测试名中的内部轮次/缺陷单编号，全部替换为自解释架构术语（保留 `N-1` 等专业架构术语）。
  - **理由**：`ManagedRuntime` 严格单向引用 `Controller` 与各引擎（与 `Controller.hooks` 仅单向引用各引擎，引擎自身不反向持有 `Controller` 或 `ManagedRuntime`），天然满足 Perceus 零环 DAG。
  - **证据**：`src/core/compiler_passes.mbt:2835-2871`、`src/runtime/controller.mbt:928-970,1847-1899`、`src/async_computations/external_process.mbt:1511-1546`、`src/async_computations/scheduled_trigger.mbt:2058-2094`、`src/storage/types.mbt:352`、`src/facade.mbt:1-200`。
  - **被否替代方案**：在 `ExternalProcessEngine` 内部直接递归调用 `settle_external_process`——容易重入事务或破坏 `pending_by_tx` 合并状态；改为由 `Controller` 统一的有界固定点波次循环更清晰可控。
  - **错误返工后果**：若 `ManagedRuntime` 或链式触发引入闭包环，将在 `M-04.1` `measure_perceus_rss.mjs` 直跑双窗口压测立即失败。

## 4. 风险清单

| 编号 | 状态 | 不确定量 | 依赖决定 | 消除方式与分支 |
|---|---|---|---|---|
| `R-01` | `已退休`（`d1`） | `src/runtime/` 外全部 `ctx.storage.*`/`ctx.tx.*`/`comp_ctx.*` 调用面（含 Derived `Entity`/`Relation` `Custom`/`StateMachine`、`keyed_projection.mbt:1753` 与 `async_computations` 回滚测试）是否可 100% 吸收而不破坏合法功能或子包 DAG | `D-05` | `d1` 逐类实测核验完成：共 `168` 处（`hctx` 属 `AsyncCleanupHookContext`），通过 `priv storage`/`priv tx` + `active_owner` 作用域受控写方法（`DerivedFieldWriteForbidden`）+ `find_first_relation_by_fields_for_update` + 2 处 `async_concurrency_and_retry_test.mbt` 迁至事务内 `_RealDictionary_` `__axiom_test_*` 键 100% 闭合，零 DAG 违规。 |
| `R-02` | `已退休`（`d0`） | `pg_native.mbt`（libpq）与 `pg_js.mbt`（`pg`）是否支持建立池外独立物理连接执行会话级 Advisory Lock | `D-06` | `d0` 源码核验完成：`pg_native.mbt` 已有 `c_pg_connect_start`/`c_pg_connect_poll`/`c_pg_finish_sync`，`pg_js.mbt` 直接使用 `require("pg").Client`，均可独立建连与显式销毁而不占用连接池槽位。 |
| `R-03` | `已退休`（`d0`） | 5 项扩展种子模糊套件（`150/150/150/150/120` 种子）在双后端上的运行墙钟是否在单圈可接受预算内 | 圈计划 / `C` | `d0` 实测 5 种子单位成本完成（`evidence/d0/unit_costs_probe.txt`）：5 套件扩展种子合计 `native ~213s`、`js ~250s`，完全可在单圈验收内完成；注意 `managed_effects_generative_fuzz` 覆盖断言需 `>= 40` 种子。 |
| `R-04` | `已退休`（`d1`） | 全仓 210 个 `.mbt` 内部代号正则扫描是否覆盖全部同类代号（含 `D-C\d+-\d+`、`BUG-[A-Z]\d+`、`DEF-C\d+`、`O-\d{2}`、`WB-\d{2}`）且不误伤合法领域术语（`N-1`、`SHA-256`、`UTF-16`、`IEEE-754`）或运行时字符串字面量 | `D-07`、`C-03` | `d1` 全仓扩展正则审计与 `evidence/d1/d1_qualification.txt` 资格化验证完成：全仓大写-数字残余扫描确认 0 漏网内部编号（捕获 `579` 非测试命中 + `894` 测试命中），合法技术术语 100% 保留，运行时非测试字符串字面量 `0` 误命中。 |
| `R-05` | `已退休`（`Cycle 2`） | `Every`/`Any` 切换为持久化双计数器后，在 `JoinTableLink` 并发边增删、`KeyEquiJoin` 跨组迁移与 SQL 集合迁移回填组合下是否出现计数器漂移或 PG 并发更新丢失 | `D-03` | `Cycle 2` 在 `f20fafc` 干净克隆独立复验退休：宿主 PG `FOR UPDATE` 行锁 + `clear_computation_internal_cache_in_tx` / `set_backfill.mbt` 双点字典同步 + `bool_agg_witness_loss_zero_source_scan` 双库 0 源表扫描探针 + PG 并发更新测试 + `v2_relational_ivm_generative_fuzz` `AXIOM_FUZZ_SEEDS=150` `native`/`js`（SQLite+PG）`150/150` 零失败 + `M1/M2/M3` 活体变异探针全捕获。 |
| `R-06` | `已退休`（`Cycle 3`） | 将 `ExternalProcessSpec.on_*` 与 `ScheduledTriggerSpec.on_due_patches` 纳入定理 1 / `DerivedFieldGuard` 并收紧 `validate_external_process_state_coownership` 后，既有测试中是否存在依赖旧宽松放行的合法用例需要同步校准 | `D-05` | `Cycle 3` 在 `15c99c8` 干净克隆独立复验退休：6 处旧测试文件均以正门声明式与静态字面量 `FieldPatchExpr::If` 完成校准（零规则放宽、零断言弱化），全仓 `bash scripts/ci.sh`（`wasm-gc 37/37`、`native 462/462`、`js 462/462`）、`AXIOM_TABOO_SEEDS=150` `declaration_taboo_fuzz`（`14850/14850` 双后端）及 `M3` 活体变异探针全部通过。 |
| `R-07` | `已退休`（`Cycle 6`） | 链式 `ExternalProcess` 有界循环与 `ManagedRuntime` 一站式装配工厂在 MoonBit `--target native` Perceus 引用计数下是否引入隐式闭包引用环导致内存泄漏 | `D-07` | `Cycle 6` 在 `b4c3aa2` 干净克隆独立复验退休：`src/perceus_stress_test.mbt` 完整覆盖 `@axiom.new_managed_controller` 与 `perceus_render_proc -> perceus_postprocess_proc` 同事务链式 `settle_external_process`，`reference/measure_perceus_rss.mjs` 直跑原生测试二进制验证 `200` iters (`rss=16596992 B, peak=5751288 B`) vs `600` iters (`rss=16465920 B, peak=5603808 B`) 双指标增量 `-131072 B` / `-147480 B` 零线性增长（`PASS`），且 `ManagedRuntime` 结构体无向 `Controller` 反向闭包引用环。 |

## 5. 验收契约

### 契约 `C-01`（核心目标 1：精确事件路由、$O(1)$ 增量复杂性与动态层级子树锁）
- **人口权威来源**：`src/core/pkg.generated.mbti`、`src/core/compiler_passes.mbt`、`src/core/plan.mbt`、`src/computations/{transform,custom,real_time,bool_agg,agg_common}.mbt`、`src/runtime/admission_snapshot.mbt`、`src/migration/{manifest,set_backfill}.mbt`、`src/mesh_reference_archetype_test.mbt` 及全仓 `src/**/*_(wb)?test.mbt` 测试集（由 `reference/check_c01_perf_routing_locks.mjs` 派生检查 15 项结构不变量，叠加双后端实时 SQL 计数探针与 `v2_relational_ivm_generative_fuzz` `>= 150` 种子实跑）。
- **信任基**：MoonBit 1.0 编译器、SQLite / PostgreSQL `127.0.0.1:55439`、`bash scripts/ci.sh` 与 Node 26 运行时。
- **未知即失败**：任何权威源码或 `.mbti` 类型/函数块缺失或无法解析时判 `unknown` 且脚本退出码 `1`。
- **残余容忍**：`0`（功能、复杂度、双数据库一致性与编译警告残余容忍度均为 `0`）。
- **资格化方式**：已运行 `d0` 及 `d1` 负向/未知/正向资格化（`evidence/d0/oracle_qualification.txt`、`evidence/d1/d1_qualification.txt`）：空目录 `unknown=15/15 (exit=1)`；仅加字段未加 `EventDepSpec::for_interactions` 判 `C01-01=fail`；仅在 `set_backfill.mbt` 处理 `__axiom_bool__:` 而遗漏 `clear_computation_internal_cache_in_tx` 判 `C01-09=fail`，两处补齐后判 `pass`。实现期叠加活体测试变异验证。
- **`d1` 真实切片运行**：`total=15 | pass=0 | fail=15 | unknown=0`（清单：`evidence/d1/c01_reslice.txt`），与 `C-02`/`C-03` 聚合脚本 5 样本中位墙钟 `0.2034s`（`evidence/d0/unit_costs_probe.txt`）；`v2_relational_ivm_generative_fuzz` 5 种子实测 `native 0.431s/seed`、`js 0.503s/seed`。

### 契约 `C-02`（核心目标 2：声明式表达力、定理 1 与封装边界严密、迁移与单连接池安全）
- **人口权威来源**：`src/core/pkg.generated.mbti`、`src/runtime/pkg.generated.mbti`、全仓 `src/**/*.mbt`（排除 `src/runtime/`，扫描零裸 `ctx.storage.*`/`ctx.tx.*` 访问）、`src/core/{compile,schema}.mbt`、`src/computations/{patch_eval,record_state_machine}.mbt`、`src/async_computations/field_patch_eval.mbt`、`src/migration/{recompute_executor,keyset_batch,dependency_graph}.mbt`、`src/driver/{pg_native,pg_js}.mbt`、`src/mesh_reference_archetype_test.mbt`、`src/declaration_taboo_fuzz_test.mbt` 及全仓测试集（`reference/check_c02_ownership_encapsulation_migration.mjs` 16 项 + `declaration_taboo_fuzz`/`v2_record_state_machine_fuzz`/`managed_effects_generative_fuzz` `>= 150` 种子 & `migration_generative_fuzz` `>= 120` 种子双后端实跑）。
- **信任基**：MoonBit 1.0 类型系统与可见性规则、`bash scripts/ci.sh`、SQLite / 真实 PostgreSQL `127.0.0.1:55439`。
- **未知即失败**：任一权威源码或 `.mbti` 声明块缺失/不可解析时判 `unknown` 且退出码 `1`。
- **残余容忍**：`0`（封装边界、定理 1、迁移分支与 PG 单连接池防死锁残余容忍度均为 `0`）。
- **资格化方式**：已运行 `d0` 资格化（`evidence/d0/oracle_qualification.txt`）：空目录 `unknown=16/16 (exit=1)`；在 `src/computations/` 注入 1 处 `ctx.storage.update_in_tx` 立即触发 `C02-11=fail`，移除后 `pass`。
- **`d0` 真实切片运行**：`total=16 | pass=0 | fail=16 | unknown=0`（清单：`evidence/d0/c02_slice.txt`）；`declaration_taboo_fuzz` `0.028s/seed (native)`/`0.078s/seed (js)`、`v2_record_state_machine_fuzz` `0.099s/seed (native)`/`0.156s/seed (js)`、`migration_generative_fuzz` `0.957s/seed (native)`（`evidence/d0/unit_costs_probe.txt`）。

### 契约 `C-03`（核心目标 3：编译索引/悬空字段清理、链式外部过程、顶层人体工学、Perceus 零环与注释术语零残留）
- **人口权威来源**：全仓全部 `src/**/*.mbt`（当前 210 个文件，含 109 个非测试与 101 个测试文件）、全仓 `src/**/pkg.generated.mbti`、`src/facade.mbt`、`README.mbt.md`、`src/perceus_stress_test.mbt`（由 `reference/check_c03_ergonomics_chaining_hygiene.mjs` 检查 11 项全仓不变量，叠加 `reference/measure_perceus_rss.mjs` 直跑原生测试二进制与干净克隆 `bash scripts/ci.sh`）。
- **信任基**：MoonBit 1.0 工具链、macOS `/usr/bin/time -l`、Node 26 与 `bash scripts/ci.sh`。
- **未知即失败**：任一权威文件或 `.mbt`/`.mbti` 人口集合为空或目标函数块不可解析时判 `unknown` 且退出码 `1`。
- **残余容忍**：`0`（悬空 `computed_expr` 为 `0`、非测试及测试 `src/**/*.mbt` 内部代号残余为 `0`、Perceus 双窗口 RSS/Peak 超线为 `0`、`bash scripts/ci.sh` 失败与警告为 `0`）。
- **资格化方式**：已运行 `d0` 与 `d1` 资格化（`evidence/d0/oracle_qualification.txt`、`evidence/d1/d1_qualification.txt`）：空目录 `unknown=11/11 (exit=1)`；含 `N-1`/`SHA-256`/`UTF-16`/`IEEE-754` 架构术语通过 `C03-10/C03-11=pass`，注入 `D-C2-01`/`D-C14-02`/`BUG-C5-01`/`DEF-C5-01`/`DEF-C5-`/`O-01`/`Q04-M02-WB-01`/`D-02`/`[Q06-C1-S1]` 全部拒收 `fail`；仅改 `controller.mbt` 未接入 `external_process.mbt`/`scheduled_trigger.mbt` 触发 `C03-04=fail`；`measure_perceus_rss.mjs` 缺失标记立即退出 `1`。
- **`d1` 真实切片运行**：`total=11 | pass=0 | fail=11 | unknown=0`（清单：`evidence/d1/c03_reslice.txt`，实测非测试 `579` 命中、测试 `894` 命中、`computed_expr` 10 文件）；`measure_perceus_rss.mjs` 基线耗时 `~3.4s`、`PASS`（`evidence/d0/perceus_baseline_rss.txt`）；`bash scripts/ci.sh` 基线耗时 `167s`、`PASS`（`evidence/d0/baseline_ci.txt`）。

## 6. 圈计划

全局进度量：`polish_contract_gaps(down)`（由 `reference/count_progress.mjs` 统计 `C-01 + C-02 + C-03` 全部 `fail + unknown` 项之和，初值 `42`，目标 `0`）。

### `M-01`（`已完成`）· 精确事件路由、$O(1)$ 增量复杂性与动态层级子树锁（竖切片，覆盖 `REQ-01..REQ-04`）
- **可观察结果**：`C-01` `15/15` 全绿；`EventDepSpec::for_interactions` 保持无关 `Auto Get` `ReadOnlyQuery` 零写库；500 行大表 `RealTime` 单行唤醒零全表扫描；`Every`/`Any` 证人丢失与跨组迁移零源表扫描且 `v2_relational_ivm_generative_fuzz` `>= 150` 种子双后端零失败；`AdmissionLockMode::HierarchyLock` 在 `Mesh` 替换硬编码并通过 PG 双连接并发锁验证。
- **前置里程碑**：无（首个竖切里程碑，贯穿 `core -> runtime -> computations -> migration -> root`）。
- **退休风险**：`R-05`。
- **验收命令**：`node docs/axiom-v2-final-polish/reference/check_c01_perf_routing_locks.mjs`、`AXIOM_FUZZ_SEEDS=150` 运行 `v2_relational_ivm_generative_fuzz`（`native` + `js`）、受影响包 `moon test`（标 `待审` 时运行全仓 `bash scripts/ci.sh`）。
- **进度量与估算**：`polish_contract_gaps: 42 -> 27`，预计 `2` 圈（依据：`M-01.1` 与 `M-01.2` 两步，各 ~15–20 min 工作者 + ~5–7 min 验收者）。
- **量反映不了的完成条件**：双后端（`native` & `js`）及双数据库（SQLite & 真实 PG）实际运行时 SQL 查询计数断言与并发锁串行化全部真实通过。
- **初始步划分**：
  - **`M-01.1`**：实现 `REQ-01`（`EventDepSpec.interaction_names` + Pass 1/2 + `explain()` 通配诊断 + `Transform`/`Custom` 精确路由与测试）、`REQ-02`（`RealTimeHandle` 单主键直达 + 500 行 SQL 计数测试与广播回归）与 `REQ-04`（`AdmissionLockMode::HierarchyLock` 全链路 + `Mesh` 去硬编码 + PG 双连接并发测试）。
  - **`M-01.2`**：实现 `REQ-03`（`Every`/`Any` `__axiom_bool__:` 持久化双计数器 + PG `FOR UPDATE` + `migration/set_backfill.mbt` 对齐 + 证人丢失零源表扫描 SQL 计数探针 + `v2_relational_ivm_generative_fuzz` `>= 150` 种子双后端验证），运行全仓 `bash scripts/ci.sh` 并标 `M-01` `待审`。

### `M-02`（`已完成`）· 声明式归约 AST、自然键定位、定理 1 闭合与 `ComputationContext` 封口（覆盖 `REQ-05`）
- **可观察结果**：`C02-01..C02-12` `12/12` 全绿；同步/异步补丁求值器支持 `If`/`SubDecimal` 且除零语义一致；`RecordStateMachine` 支持 `target_lookup_key` 与 `Relation` SQL `WHERE` CAS；定理 1 与 `DerivedFieldGuard` 完整纳管 `ExternalProcess`/`ScheduledTrigger` 补丁列且共管 `state_property` 静态枚举校验无漏洞；`ComputationContext` 隐藏 `storage`/`tx` 且 `src/runtime/` 外 `0` 裸访问、`Mesh` 账本 100% 声明式实现且事件向下游传播。
- **前置里程碑**：`M-01`。
- **退休风险**：`R-06`。
- **验收命令**：`node docs/axiom-v2-final-polish/reference/check_c02_ownership_encapsulation_migration.mjs`（核对 `C02-01..12` 全绿）、`AXIOM_TABOO_SEEDS=150` & `AXIOM_FUZZ_SEEDS=150` 运行 `declaration_taboo_fuzz` 与 `v2_record_state_machine_fuzz`（`native` + `js`）、标 `待审` 时全仓 `bash scripts/ci.sh`。
- **进度量与估算**：`polish_contract_gaps: 27 -> 15`，预计 `2` 圈（`M-02.1` 与 `M-02.2` 两步）。
- **量反映不了的完成条件**：`Mesh` 账本 4 象限闭环事件向下游完整传播且零旁路直写；`Property`-scoped `Custom` 回调尝试越权写库运行时负向测试确实抛 `RuntimeError::DerivedFieldWriteForbidden`；Derived `Entity`/`Relation` `Custom`/`StateMachine` 既有测试全绿。
- **初始步划分**：
  - **`M-02.1`**：实现 `REQ-05.1`（`If`/`SubDecimal`/`AddInt`/`SubInt` AST 含 `CheckConstraint` 与 `manifest` + 同步/异步除零统一抛错）、`REQ-05.2`（`target_lookup_key` 唯一自然键定位 + `Relation` SQL `WHERE` CAS）与 `REQ-05.3`（定理 1 + `DerivedFieldGuard` + 共管状态静态递归校验 + `declaration_taboo_fuzz` & `v2_record_state_machine_fuzz` `>= 150` 种子双后端验证）。
  - **`M-02.2`**：实现 `REQ-05.4`（`ComputationContext` 隐藏 `storage`/`tx` 为 `priv`、引入 `active_owner` 作用域受控写方法与 `find_first_relation_by_fields_for_update`、`DerivedFieldWriteForbidden` 越权阻断、全仓迁移 168 处调用点含 2 处异步重试测试迁至 `_RealDictionary_` `__axiom_test_*`、重构 `Mesh` `CreditBalance` 100% 声明式并验证事件传播），运行全仓 `bash scripts/ci.sh` 并标 `M-02` `待审`。

### `M-03`（`已完成`）· 在线迁移算子/谓词补全与单连接池 PG Advisory Lock 防饿死（覆盖 `REQ-06`）
- **可观察结果**：`C-02` `16/16` 全绿；单事务与 Keyset 迁移均支持 `RecordStateMachine` `StateGraphMapping` 重映射与合法性门禁；`decode_bool_exp_json` 与 `extract_bool_exp_atom_keys` 支持 `"HierarchyMatch"`；真实 PG `PostgresDriver::open(url, max_connections=1)` 迁移零自饿死且专用锁连接释放后回收；`migration_generative_fuzz` `>= 120` 种子双后端零失败。
- **前置里程碑**：`M-02`。
- **退休风险**：无新增未退风险。
- **验收命令**：`node docs/axiom-v2-final-polish/reference/check_c02_ownership_encapsulation_migration.mjs`（`16/16`）、`AXIOM_MIGRATION_FUZZ_SEEDS=120` 运行 `migration_generative_fuzz`（`native` + `js`）、全仓 `bash scripts/ci.sh`。
- **进度量与估算**：`polish_contract_gaps: 15 -> 11`，预计 `1` 圈（`M-03.1` 单步闭环）。
- **量反映不了的完成条件**：真实 PostgreSQL `max_connections=1` 迁移测试在 `native` 与 `js` 双后端均有限时间内完成且无后端连接泄漏。
- **初始步划分**：
  - **`M-03.1`**：完整实现 `REQ-06`（`recompute_executor`/`keyset_batch` `RecordStateMachine` `StateGraphMapping`、`"HierarchyMatch"` 反序列化与原子键提取、`pg_native.mbt`/`pg_js.mbt` 池外独立物理连接 Advisory Lock 与双后端回归测试 + `migration_generative_fuzz` `>= 120` 种子），运行全仓 `bash scripts/ci.sh` 并标 `M-03` `待审`。

### `M-04`（`已完成`）· 索引/悬空字段清理、链式外部过程、顶层人体工学与全仓注释术语清零（覆盖 `REQ-07` 与终态总验）
- **可观察结果**：`C-03` `11/11` 全绿、`count_progress.mjs` 报告 `42/42`（`polish_contract_gaps = 0`）；Pass 5 零冗余 payload 索引、`eval_payload_bool_exp` 支持 `DecimalValue`、全仓零 `computed_expr`；`ExternalProcess A -> B` 同事务链式推进 + `max_chain_depth = 8` 死循环防护（`managed_effects_generative_fuzz` `>= 150` 种子双后端零失败）；`@storage.DistanceMetric = @core.VectorMetric`、`@axiom.ManagedRuntime` / `new_managed_controller`、`Property::bytes`、`ScopedSequenceInitializer::new` 与 `README.mbt.md` / `perceus_stress_test.mbt` 覆盖且 `measure_perceus_rss.mjs` 双窗口零泄漏；全仓 210 个 `.mbt` 文件注释与测试名内部代号残余为 `0`；干净克隆 `bash scripts/ci.sh` 全绿。
- **前置里程碑**：`M-03`。
- **退休风险**：`R-07`。
- **验收命令**：`node docs/axiom-v2-final-polish/reference/count_progress.mjs`（`42/42`）、`node docs/axiom-v2-final-polish/reference/measure_perceus_rss.mjs`、`AXIOM_MANAGED_EFFECTS_FUZZ_SEEDS=150` 等 5 项扩展种子模糊套件双后端、干净克隆 `bash scripts/ci.sh`。
- **进度量与估算**：`polish_contract_gaps: 11 -> 0`，预计 `2` 圈（`M-04.1` 与 `M-04.2` 两步）。
- **量反映不了的完成条件**：所有 5 项扩展种子模糊套件与 `README.mbt.md` `mbt check` 均真实运行通过，无任何跳过或回退。
- **初始步划分**：
  - **`M-04.1`**：实现 `REQ-07.1`（Pass 5 去 payload 索引 + `DecimalValue` payload 比较 + 全仓清除 `computed_expr`）、`REQ-07.2`（有界链深 `max_chain_depth = 8` 链式 `ExternalProcess` & 定时器联动 + `managed_effects_generative_fuzz` `>= 150` 种子）与 `REQ-07.3`（`DistanceMetric` 别名、`ManagedRuntime`/`new_managed_controller`、`Property::bytes`/`ScopedSequenceInitializer::new`、`README.mbt.md` 与 `perceus_stress_test.mbt` + `measure_perceus_rss.mjs`）。
  - **`M-04.2`**：实现 `REQ-07.4`（全仓 210 个 `src/**/*.mbt` 注释与测试名内部代号清零并替换为专业架构术语），完成终态 5 项扩展模糊套件、`measure_perceus_rss.mjs`、`count_progress.mjs`（`42/42`）与全仓 `bash scripts/ci.sh` 全绿自查，标 `M-04` `待审`。

## 7. 估算与硬预算

- **预计总圈数 `C = 8`**（7 个计划工作步 `M-01.1, M-01.2, M-02.1, M-02.2, M-03.1, M-04.1, M-04.2` + `1` 圈潜在缺陷修补缓冲）。
- **估算依据（实测数据，来源 `docs/axiom-v2-mesh-archetype-and-facade/retro.md` 与 `evidence/d0/unit_costs_probe.txt`）**：
  - 历史同仓库实测：工作者步均值 `12.2 min/步`（按本任务多子包跨度按 `15–22 min/步` 估算）、验收者均值 `4.8 min/圈`（含全仓 `bash scripts/ci.sh` `~2m47s` + 扩展模糊套件 `~2–4 min` 按 `6–10 min/圈` 估算）、独立评审均值 `3.5 min/次`、运行期复评频率 `0/5`。
  - 预计总活动墙钟：`~160–210 min`；下一次核对点：`Cycle 2`（`M-01` 完成后复核剩余 5 步速率与 `C`）。
- **硬预算与约束（来自 Task `价值判断`）**：
  - **付费外部调用硬上限**：`0`（当前已用量：`0`；全程离线本机 SQLite + `axiom-pg-test` 容器）。
  - **残余容忍硬约束**：功能/双库/编译警告/非测试与测试注释内部代号残余容忍度均为 `0`，不可上调。
