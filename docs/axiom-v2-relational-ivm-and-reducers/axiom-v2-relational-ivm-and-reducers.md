```text
status: 已完成
design-round: 1/3
cycle: 8/9
current-milestone: M-04
milestones: 4/4
risks: 7/7
progress: v2_ivm_contracts_missing(down): 14, 11, 10, 9, 7, 6, 4, 1, 0
reentries: 0
next-step: 已完成（全部里程碑与终态核验通过）
```

# Axiom v2 闭合关系增量代数与记录级多列原子状态机 — 设计文档

## 1. 背景与基线

- **仓库基线 Git revision**：`d3f0e71e4e1cad642c6be5576fcdc77c824fcb12`（`d3f0e71 queue(axiom-v2-architecture): dispatch Q-03 axiom-v2-relational-ivm-and-reducers`），隔离分支 `axiom-v2-relational-ivm-and-reducers`（独立 worktree `/Users/camus/Work/fluxionlab/axiom-v2-relational-ivm-and-reducers`），基于已合入 `main` 的 `Q-01`（`axiom-v2-open-compiler-spine`）与 `Q-02`（`axiom-v2-storage-sql-pushdown`）。
- **干净工作树与权威 CI 基线**（证据：`docs/axiom-v2-relational-ivm-and-reducers/evidence/d0/baseline_ci.txt`）：
  - `bash scripts/ci.sh` 全量通过，耗时 **`122s`**（`moon fmt --check` 通过、`.mbti` native/js 零漂移零分叉、`moon check --deny-warn` 三目标零警告、`wasm-gc 34/34`、`native 348/348`、`js 348/348`，含本机隔离 PostgreSQL `127.0.0.1:55439` 测试）。
  - `src/computations` 既有基线：`101/101` 全通过（`native`）；6 套代表性单包契约测试文件单次运行中位耗时 **`0.72s`**（证据：`evidence/d0/e04_unit_cost_slice.txt`）。
- **立项实测事实与冻结上游契约核验**（证据：`evidence/d0/e02_and_e03_probes.txt`）：
  1. `src/core/pkg.generated.mbti` 权威定义了 `18` 个 `ComputationSpec` 变体：既有 `12` 个已注册传统 `register_factory`（未注册 `register_binding_factory`）；新增 `6` 个（`Min`、`Max`、`LatestBy`、`Lookup`、`KeyedProjection`、`RecordStateMachine`）在 `src/computations/computations.mbt` 中全部处于 `RuntimeError::Unsupported` 占位状态。
  2. 上游全部 13 项冻结原语均已就绪并经源码核验：
     - `src/core/compile.mbt`：`Schema::compile` 已将内联 `Property.join_key` 脱糖到 `ComputationBinding.join_key`，并校验了 `KeyEquiJoin`、`Min`/`Max`/`LatestBy`/`Lookup`/`KeyedProjection`/`RecordStateMachine` 全部字段与约束；`compiler_passes.mbt` Pass 5 已自动合成 `(group_key..., order_col)`、`host(ptr_key)` 与 `KeyedProjection.key_properties` 复合/唯一索引。
     - `src/storage/table_map.mbt` 与 `concurrency_primitives.mbt`：`EntityToTableMap::from_schema` 已为 `KeyedProjection` 的实体与 `JoinTable` 关系自动注册 `idx_kp_*` 物理唯一索引；`ERStorage` 已冻结 `atomic_delta_in_tx`（支持 `Int`/`Float`/`Decimal` 并返回 `Update` 事件）、`compare_and_set_record_in_tx`（实体条件 CAS 并精确区分 `Applied`/`NotFound`/`StateMismatch`/`VersionMismatch`/`FenceMismatch`）、`upsert_by_key_in_tx`（实体自然键 `ON CONFLICT DO NOTHING` + `FOR UPDATE` 回查原地更新保 `id` 稳定）以及 `find_in_tx`/`find_one_in_tx(..., lock_mode=Some(ForUpdate | ForShare))`。
     - `src/runtime/protocol.mbt` 与 `scheduler.mbt`：`ComputationRegistry::resolve_schema_handles` 优先调用 `register_binding_factory`（传入完整 `@core.ComputationBinding`）；`Scheduler::apply_computation_output` 对任意目标（含 `Property` 与 `Properties`）均原生透传 `ComputationOutput::Mutations(events)` 并向 `rank + 1` 下游路由；`ComputationContext::schedule_timer` 直接转发至 `RuntimeHook::on_schedule_timer`；`RuntimeError::ConcurrencyConflict(kind=StateCasMismatch | VersionConflict | FenceLost, ...)` 已冻结。
  3. 基线 Q-03 能力切片计数（`evidence/d0/e02_and_e03_probes.txt`）：`14` 项 Q-03 验收门禁中当前已达成 **`0`** 项，待实现 **`14`** 项（`unknown = 0`）。
  4. 并行 `worktree` 独占写边界硬约束：所有源码、测试与 `.mbti` 改动严格限定在 `src/computations/**`（流程文档限定在 `docs/axiom-v2-relational-ivm-and-reducers/**`），绝不改动 `src/core/`、`src/driver/`、`src/storage/`、`src/runtime/`、`src/async_computations/`、`src/migration/`、`src/activity/` 或根包 `src/`。

## 2. 目标与完成定义

| Task 目标 / 编号要求 | 承重关系 | 确立方式与对应决策/里程碑 |
|---|---|---|
| **核心目标 1**（闭合关系型数据衍生代数：`Keyed GroupBy`、`Min/Max/LatestBy`、`Lookup`、`KeyedProjection`） | 核心目标 | 契约 **C-01**（白盒 SQL/追踪计数判定器 + `v2_relational_ivm_generative_fuzz` 独立全量关系预言机 + 坏真值自检 + SQLite/PG `native`/`js`）；`D-01`、`D-02`、`D-03`、`D-04`、`M-01`、`M-02`、`M-04` |
| **核心目标 2**（`RecordStateMachine`、`ScopedSequence` 区间预留、`RealTime` 定时钩子与 PG `READ COMMITTED` 并发安全） | 核心目标 | 契约 **C-02**（`v2_record_state_machine_fuzz` + 坏真值自检 + 真实 PG `READ COMMITTED` 五大双连接并发竞争测试 + `RealTime` 定时钩子契约）；`D-05`、`D-06`、`D-07`、`M-03`、`M-04` |
| **核心目标 3**（并行 `worktree` 独占写边界、全仓零回归与经 PR 合入 `main` 干净复验） | 核心目标 | 契约 **C-03**（`git diff --name-only` 独占目录机检 + `bash scripts/ci.sh` + PR 合入 `main` + `origin/main` 干净克隆复验 `bash scripts/ci.sh` 与 `AXIOM_FUZZ_SEEDS=150`）；`D-08`、`M-04` |
| **REQ-01**（绑定感知工厂 + `Keyed GroupBy` 阿贝尔群聚合 + `Decimal` + SQL 差值下推 + 宿主 `FOR UPDATE`） | 承重：核心目标 1 | `D-01`、`D-02`；`M-01.1` 实现、`C-01` 验收 |
| **REQ-02**（半格极值算子 `MinHandle`/`MaxHandle`/`LatestByHandle`，$O(1)$ 优向 + 非极值 0 查库 + `LIMIT 1` 回退） | 承重：核心目标 1 | `D-03`；`M-01.2` 实现、`C-01` 验收 |
| **REQ-03**（`LookupHandle` 双边连接导数、`FOR SHARE`+`FOR UPDATE`、空/缺失置空、历史目标 0 写入） | 承重：核心目标 1 | `D-04`；`M-02.1` 实现、`C-01` 验收 |
| **REQ-04**（`KeyedProjectionHandle` 多源合流、`upsert_by_key_in_tx` 主键稳定、锁行重数安全撤回） | 承重：核心目标 1 | `D-05`；`M-02.2` 实现、`C-01` 验收 |
| **REQ-05**（`RecordStateMachineHandle` CAS 单事件无撕裂、`ScopedSequence::reserve_sequence_range`、`RealTimeHandle` `schedule_timer`） | 承重：核心目标 2 | `D-06`、`D-07`；`M-03.1`/`M-03.2` 实现、`C-02` 验收 |
| **REQ-06**（`v2_relational_ivm_generative_fuzz`、`v2_record_state_machine_fuzz`、PG `READ COMMITTED` 五大双连接并发测试与坏真值自检） | 承重：核心目标 1、2 | `D-08`；`M-01.1` 先建竖切预言机、`M-04.1` 全面收口 40/150 种子 |
| **REQ-07**（独占写目录 `src/computations/**` 零越界、全仓零退化、`origin/main` 合并 + PR 合入 + 干净克隆复验） | 承重：核心目标 3 | `D-08`；每圈机检目录边界、`M-04.2` 完成合并与 PR 合入 |

**完成定义**：全部 3 份验收契约（`C-01`、`C-02`、`C-03`）通过且残余为 0，全部风险 `R-01..R-07` 退休，全部 4 个里程碑 `M-01..M-04` 状态为 `已完成`，且在 `origin/main` 干净克隆上 `bash scripts/ci.sh` 与 `AXIOM_FUZZ_SEEDS=150` 双后端全绿。

## 3. 决定登记

### D-01：绑定感知工厂注册架构与 `ComputationCallbacks` 扩展（零破坏既有 `.mbti`）
- **结论**：
  1. 在 `src/computations/computations.mbt` 新增公开入口 `build_computation_handle_from_binding(id, target, binding : @core.ComputationBinding, schema?, tracer?, callbacks?) -> &@runtime.ComputationHandle raise @runtime.RuntimeError`，并保持既有 `build_computation_handle(id, target, spec, ...)` 签名完全兼容（内部封装为无额外 `join_key` 的绑定委托）。
  2. `register_builtin_computations` 与 `register_builtin_computations_on_controller` 对全部 18 种内置算子同时注册**绑定感知工厂**（`register_binding_factory` / `register_computation_binding_factory`，优先获取 `binding.join_key` 与 `binding.spec`）以及传统 `register_factory`（对旧的 12 种 + 新增 6 种全部覆盖），补齐 `"Min"`、`"Max"`、`"LatestBy"`、`"Lookup"`、`"KeyedProjection"`、`"RecordStateMachine"` 六大工厂键。
  3. 扩充 `ComputationCallbacks`（仅新增注册/查询方法，零修改既有方法签名）：
     - `register_keyed_projection(name, fn)`：签名 `async (@runtime.ComputationContext, String /* source_alias */, @storage.Record, ResolvedDataDeps) -> Array[TransformRowOutput] raise @runtime.RuntimeError`（单源/多源统一按 `(source_alias, source_record, deps)` 产出零到多条带自然键的 `TransformRowOutput`）；
     - `register_record_state_patch(name, fn)`：签名 `async (@runtime.ComputationContext, @storage.Record /* host */, @storage.RecordMutationEvent) -> Map[String, @driver.SqlValue] raise @runtime.RuntimeError`（支持 `RecordStateTransferSpec.compute_patch_name`）；
     - 复用既有 `register_state_target` / `register_count_predicate` / `register_summation_callback` 等。
- **理由**：`src/runtime/protocol.mbt:562-658` 优先查 `binding_factories`，注册绑定感知工厂才能将 `Schema::compile` 脱糖出的 `ComputationBinding.join_key` 零损耗传入 `Count`/`Summation`/`WeightedSummation`/`Average`/`Every`/`Any`/`Min`/`Max`/`LatestBy`/`Lookup`。
- **证据位置**：`src/runtime/protocol.mbt:562-723`、`evidence/d0/e02_and_e03_probes.txt`。
- **被否替代方案**：仅扩展 `register_factory` 并重新扫描 `schema.resolved_bindings()` 反查 `join_key`（冗余且在多绑定同目标形态下脆弱）。
- **错了的返工后果**：所有基于 `ComputationBinding.join_key` 的 `KeyEquiJoin` 聚合与极值算子无法解析连接键，导致 M-01 阻塞。

### D-02：`Keyed GroupBy` 阿贝尔群增量聚合引擎（`KeyEquiJoin`、跨组迁移 $O(1)$、精确 `Decimal` 与 SQL 差值下推）
- **结论**：
  1. 扩展 `agg_common.mbt` 的 `AggRelationBinding` 新增 `KeyEquiJoin(host_entity~ : String, source_entity~ : String, pairs~ : Array[@core.KeyEquiJoinPair])` 分支，并与 `JoinKeySpec::RelationPath`（按 `relation_name` + `direction` 解析为既有 `InlineFkChild`/`InlineFkHost`/`JoinTableLink`）统一入口。
  2. **跨组迁移与双向解析（$O(1)$）**：
     - `KeyEquiJoin` 同时监听源实体的 `Create`/`Delete`/`Update`（监听 `source_property` 键列 + 过滤列 + 数值列）以及宿主实体的 `Update`（当宿主 `host_property` 变更时对该宿主触发 `FullRecompute`）。
     - 源记录更新且至少一个 `source_property` 发生变化（组键由 $g_1 \to g_2$）时，`resolve_target_ids` 按 `old_record` 定位旧组宿主（$g_1$）且按 `record` 定位新组宿主（$g_2$）；在 `compute_incremental` 中分别判定该宿主是否匹配旧组/新组：对仅匹配旧组的宿主贡献 $-\Delta_{\text{old}}$，对仅匹配新组的宿主贡献 $+\Delta_{\text{new}}$，若两键仍命中同一宿主则贡献 $\Delta_{\text{new}} - \Delta_{\text{old}}$；若源记录任一 `source_property` 为 `Null` 则不匹配任何宿主（SQL `NULL != NULL` 语义）。
     - 实现 `watched_fields_for_source` 与 `data_dep_sources`，使 `ComputationSourceMap` 精准路由，修改无关列时严格 `Skip`。
  3. **精确 `Decimal` 与数值精度策略**：
     - 扩展目标列逻辑类型判定 `AggNumericOutputKind`（`Int | Float | Decimal(precision~, scale~)`）：当目标列为 `Decimal(p, s)` 时，全部加减乘除使用 `@core.DecimalValue`（`@bigint.BigInt` 精确十进制中间态，绝不经由 `Double` 截断！），并在空集合时输出 `DecimalValue::zero(scale=s)`。
     - 对 `Average` 在 `Decimal(p, s)` 目标列上以精确 `(sum_decimal, count)` 持久化到 `_RealDictionary_`（JSON 存十进制字符串与整数计数）并通过 `DecimalValue::div_trunc(sum, DecimalValue::from_int64(count), s)` 计算结果；对 `Int`/`Float` 目标列保持 100% 兼容既有 `numeric_agg_contract_test.mbt` 语义。
  4. **SQL 原子差值下推与 `READ COMMITTED` 并发安全**：
     - **单列阿贝尔增量下推**（`Count` 全部实体宿主；`Summation` / `WeightedSummation` 在非 `Int` 截断型实数/整数/`Decimal` 实体宿主且返回纯差值 `delta != 0` 时）：直接调用 `ctx.storage.atomic_delta_in_tx(ctx.tx, host_entity, MatchExp::Eq("id", Text(rid)), Map([(prop, delta_sql_val)]), events, old_record_policy=@storage.UpdateOldRecordPolicy::PlanDriven)`，返回 `ComputationOutput::Mutations(events)`——单条 SQL `SET col = COALESCE(col, 0) + $delta` 原子并发安全，零先读后写丢失更新，且 `ERStorage` 自动依据 `schema.plan()` Pass 3 静态活跃旧值列判定盲更新快路径或 `FOR UPDATE` 最小旧值捕获，事件由 `Scheduler` 精确路由至下游！
     - **复合状态算子宿主行锁**（`Average`、`Every`、`Any` 及 `Int`-shadow `Summation`）：在实体宿主上进入 `compute_incremental` / `compute_full` 读取或更新 `_RealDictionary_` 内部状态及宿主值之前，当 `ctx.storage.dialect == Postgres` 时先执行 `ctx.storage.find_one_in_tx(ctx.tx, host_entity, MatchExp::Eq("id", Text(rid)), lock_mode=Some(@storage.RowLockMode::ForUpdate))` 对宿主行加排他锁（序列化同一宿主的所有并发增量与内部状态读写，彻底消除 PG `READ COMMITTED` 丢失更新）；`Relation` 宿主沿用 `find_relation_by_id_in_tx` 与 `ComputationOutput::Value`。
- **理由**：`ERStorage::atomic_delta_in_tx` 与 `find_one_in_tx(..., lock_mode=Some(ForUpdate))` 均已由 Q-02 冻结并在双库验证；分流实体单列差值与复合状态 `FOR UPDATE` 兼顾 $O(1)$ 单 SQL 下推与 PG `READ COMMITTED` 零丢失更新。
- **证据位置**：`src/storage/concurrency_primitives.mbt:978-1255`、`src/runtime/scheduler.mbt:1528-1535`。
- **被否替代方案**：在内存计算 `last_value + delta` 后返回 `ComputationOutput::Value`（在 PG `READ COMMITTED` 下两个并发事务读到同一旧值会导致丢失更新）；把 `Decimal` 转成 `Double` 算术（违反零精度损失红线）。
- **错了的返工后果**：并发压测丢更新或 `Decimal` 对账出现尾数偏差，导致 M-01 与 M-04 返工。

### D-03：半格极值增量算子 `MinHandle`、`MaxHandle`、`LatestByHandle`
- **结论**：
  1. 新建 `src/computations/extremum.mbt` 共享半格极值引擎，支撑 `MinHandle`、`MaxHandle`、`LatestByHandle`（支持 `JoinKeySpec::KeyEquiJoin`、`JoinKeySpec::RelationPath`、`property_name` 与 `Global` 范围）。
  2. **统一全序比较与 `NULL` 语义**：
     - 忽略 `order_field`（对 `Min`/`Max` 即 `value_field`）为 `Null` 的源记录（与 SQL `MIN`/`MAX` 一致）；支持 `Int`、`Float`、`Decimal`（`DecimalValue::compare`）、`Text`（字典序）、`Bool` 精确比较。
     - `LatestBy` 以 `(order_field DESC, tie_breaker_field DESC?, id DESC)` 作为严格确定性全序（当 `order_field` 并列时先比 `tie_breaker_field` 再比主键 `id`），返回胜出行的 `value_field`（支持 `value_field` 为任意标量含 `Decimal`/`Text`/`Int`/`Float`/`Bool`/`Null`）。
  3. **宿主 `FOR UPDATE` 行锁 + $O(1)$ 优向更新 + 严格 $O(\log N)$ `LIMIT 1` 删除回退**：
     - 对实体宿主更新前，若 `ctx.storage.dialect == Postgres`，先对宿主行加 `RowLockMode::ForUpdate` 锁（若宿主已不存在则 `Skip`），确保并发极值删除与新极值插入严格串行化。
     - **事务内胜出者元数据**：在 `_RealDictionary_` 记录每个 `(handle_id, host_key)` 当前极值快照（对 `Min`/`Max` 记录 `(winner_id, winner_order_val)`，对 `LatestBy` 记录 `(winner_id, winner_order_val, winner_tie_val, winner_output_val)`）——与主事务原子提交/回滚。
     - **严格增量分支**（在非复杂跨表关联过滤且 `source` 为直接实体/内联 FK/`KeyEquiJoin` 时）：
       - **源记录插入 / 移入当前分组**：仅比较新行与当前胜出者——若严格更优（或当前为空），直接 $O(1)$ 更新胜出者元数据与宿主目标列（**0 次源表 SQL 查询**！）；否则 `Skip`（0 查库、0 写入）。
       - **源记录删除 / 移出当前分组 / 不再满足 `match_exp`**：检查被删/移出记录的 `record_id` 是否等于 `winner_id`（以及若元数据未命中时回退比对值）——**若不是当前极值行，严格 0 查库直接 `Skip`！** 当且仅当是当前极值行时，执行 **1 次带 `ORDER BY` + `LIMIT 1` 的 SQL 点查**（`ERStorage::find_in_tx` 传入 `group_key` 精确等值条件 + `match_exp` + `IsNotNull(order_field)` + `Modifier::new(order_by=[...], limit=Some(1))`），直接命中 Pass 5 自动合成的 `(group_key..., order_col)` 复合索引选出新极值；若返回空集则精确回置为列声明 `default_value`（若有）或 `SqlValue::Null`。
       - **源记录同组原地修改**：若新值严格优于当前胜出者（即便不是原胜出者），直接 $O(1)$ 替换为新胜出者（0 查库）；若原记录就是当前胜出者且向劣向修改（或 `LatestBy` 胜出者的 `value_field` 被修改），对劣向修改执行 1 次 `ORDER BY ... LIMIT 1` 重选，对仅 `LatestBy.value_field` 变更直接 $O(1)$ 覆写新值（0 查库）；若既非原胜出者又不优于当前胜出者，严格 0 查库 `Skip`。
     - 对 `JoinTableLink` 关系绑定：同样维护胜出者元数据，删除非极值边 0 查库，删除极值边时查询该宿主关联集合选出新极值（复用批量查询不扫全表）。
- **理由**：保存 `winner_id`（而非只比值）使 `LatestBy` 与并列极值（如两条记录同为 `max = 100`，删除非胜出者或删掉其中一条）的判定精确且可验证：删除非 `winner_id` 行时连 1 次 `LIMIT 1` 都无需发；删 `winner_id` 行时精确发 1 次 `ORDER BY ... LIMIT 1` 点查；在 PG 上先锁宿主 `FOR UPDATE` 彻底封堵“Tx A 删除旧 Max 后重选与 Tx B 插入新 Max”的 `READ COMMITTED` 交叉覆盖竞态！
- **证据位置**：`src/core/compiler_passes.mbt:3275-3386`（Pass 5 复合索引合成）、`src/storage/pkg.generated.mbti:260`（`find_in_tx` 支持 `Modifier(order_by, limit)` 与 `lock_mode`）。
- **被否替代方案**：每次变更调用 `ERStorage::aggregate(MAX)` 或拉全组排序（违反非极值删除 0 查库且 `LatestBy` 无法单靠 `MAX` 拿回 `value_field`）；不锁宿主行（在 PG `READ COMMITTED` 下删除旧 Max 与并发插入新 Max 必然竞态覆盖）。
- **错了的返工后果**：白盒 SQL 计数测试失败或 PG 并发极值测试丢失新插入极值。

### D-04：双边增量导数与 `READ COMMITTED` 并发安全 `LookupHandle`
- **结论**：
  1. 新建 `src/computations/lookup.mbt` 实现 `LookupHandle`，挂载于 `ComputationTarget::Properties(record~, properties~)` 或单列 `ComputationTarget::Property(entity~, property~)`。
  2. **依赖与 4D 路由声明**：
     - `data_dep_sources` 包含宿主实体（及 `pointer_property` / `join_key` 宿主列）与 `target_entity`（及 `target_key` + 全部 `projections[*].target_property`）。
     - `watched_fields_for_source(src)`：对宿主仅监听 `pointer_property`（及 `KeyEquiJoin` 宿主列）；对目标仅监听 `target_key` 及 `projections[*].target_property`（修改目标的无关列时直接被 4D 路由剪枝）。
  3. **严格双边连接增量导数 $\Delta(A \bowtie B) = (\Delta A \bowtie B) \oplus (A_{\text{after}} \bowtie \Delta B)$ 与锁序协议**：
     - **正向腿（宿主创建 Phase A `compute_full`、宿主指针变更 $v_1 \to v_2$ 或置 `Null`）**：
       1. 若 `ctx.storage.dialect == Postgres`，先对宿主行加 `RowLockMode::ForUpdate` 读取最新宿主行（获取当前 `ptr_val`），再按 `target_key == ptr_val` 对目标行加 **`RowLockMode::ForShare`** 读取（若 `ptr_val` 为 `Null` 或不存在则跳过目标查询）。
       2. 为 `projections` 中**每一个** `host_property` 构造原子多列 `patch`：目标命中且 `target_property` 非 `Null` 时填入该值；若 `ptr_val` 为 `Null`、目标不存在、或目标对应列为 `Null` 时，**必须显式填入**该投影项声明的 `default_value`（转为 `SqlValue`）或 `SqlValue::Null`，彻底根除旧版本字段残留！
       3. 返回 `ComputationOutput::RecordPatch(patch)`（由 `Scheduler` 经 `apply_record_patch_in_tx` 原子写回并仅发 1 条多列 `Update` 事件）。
     - **反向腿（目标创建、被投影列更新、目标删除、目标 `target_key` 变更）**：
       1. `resolve_target_ids` 按 `host(pointer_property == target_key_val)`（利用 Pass 5 自动合成的 `host(ptr_key)` 索引；当目标 `target_key` 从 `k_old -> k_new` 变更时同时定位 `k_old` 与 `k_new` 两侧宿主）精准查出**当前正指向该目标**的宿主 ID 集；若没有宿主指向该目标（例如更新历史 V1 版本记录），返回空数组 `[]`，**严格零宿主写入、零宿主锁！**
       2. 在 `compute_incremental` 中，对每个命中宿主先锁定宿主行（`ForUpdate`）再以 `ForShare` 复查其当前指针指向的目标行（防止在等待锁期间宿主已切换指针指向另一目标！），构造完整多列 `RecordPatch` 原子刷新（目标被删除或 `target_key` 移走时自动回落 `default_value` / `Null`）。
  4. **防死锁锁序证明**：正向腿中宿主已被写事务持有 `UPDATE` 排他锁，再拿目标 `FOR SHARE`；反向腿中目标已被写事务持有 `UPDATE` 排他锁，再拿宿主 `FOR UPDATE`——若两并发事务恰好交叉操作同一 `(host, target)` 对，PostgreSQL 死锁检测（`40P01`）触发 `RetryableConflict`，`Controller::dispatch` 内置可重试事务协议自动回滚退避重试，最终严格串行收敛至完全一致的 `(host, target)` 终态，绝不出现“宿主读到目标旧值同时目标读到宿主旧指针”的交叉漏同步！
- **理由**：实证解决 `Mesh` 生产中最经典的网盘版本指针残留与并发漏同步 Bug；正向 `FOR SHARE` + 反向 `FOR UPDATE` + 锁后复读指针的组合在 PG `READ COMMITTED` 下数学上杜绝交叉漏写。
- **证据位置**：`docs/architecture/axiom-v2-architectural-decisions.md:52-56`、`src/core/compiler_passes.mbt:651-698,3387-3427`。
- **被否替代方案**：正向腿普通无锁 `SELECT`（在 PG `READ COMMITTED` 下与反向腿并发更新目标会产生不可检测的读-写偏斜，导致宿主永久保留目标旧值！）。
- **错了的返工后果**：PG `READ COMMITTED` 双连接 `Lookup` 并发交叉压测直接失败。

### D-05：多源合流与重数安全自然键视图 `KeyedProjectionHandle`
- **结论**：
  1. 新建 `src/computations/keyed_projection.mbt` 实现 `KeyedProjectionHandle`，支持 `ComputationTarget::Entity(name)` 与 `ComputationTarget::Relation(name)`。
  2. **多源驱动与 `data_deps` 支持**：
     - 对 `spec.sources` 中的每一个 `KeyedProjectionSourceSpec(alias_name~, record_name~, attribute_query~, match_exp~)` 订阅 `Create`/`Update`/`Delete`；同时支持可选 `spec.data_deps`（变更时可精准重对齐关联派生行）。
     - 通过 `ComputationCallbacks::register_keyed_projection(spec.callback_name, fn)` 回调在事务内接收 `(ctx, source_alias, source_record, resolved_deps)` 并返回该源记录当前应贡献的 `Array[TransformRowOutput]`（每条输出必须包含 `spec.key_properties` 中声明的全部非空自然键列）。
  3. **事务内贡献者索引 + 目标行 `FOR UPDATE` 并发串行协议（零 `RequireSerializableRetry`）**：
     - 持久化两类细粒度状态于 `_RealDictionary_`（与 `ctx.tx` 原子提交/回滚）：
       - 源贡献清单：`__axiom_kp_src__:<handle_id>:<source_alias>:<source_id>` -> JSON 数组，记录该源上次贡献的所有规范自然键（`canonical_key_hash` + `key_fields`）。
       - 自然键贡献者集合：`__axiom_kp_key__:<handle_id>:<canonical_key_hash>` -> JSON 数组，记录当前贡献该自然键 `k` 的全部源标识 `["<source_alias>:<source_id>", ...]`。
     - **新增/更新路径（Upsert）**：
       - 对实体目标，按输出自然键通过有界重试包装调用 `ctx.storage.upsert_by_key_in_tx(ctx.tx, target_entity, spec.key_properties, fields, events)`：
         - 全新自然键 → `INSERT ... ON CONFLICT (<key_cols>) DO NOTHING RETURNING *`（并发同键连接在 PG 唯一索引上自动阻塞等待首写提交）；
         - 既有自然键 → `upsert_by_key_in_tx` 自动执行 `SELECT ... FOR UPDATE` 锁定派生行，**严格保持主键 `id` 不变**，仅字段变化时原地 `UPDATE`（字段未变返回 `Unchanged` 零多余事件）；
         - **并发删除竞态兜底（PG `READ COMMITTED`）**：由于冻结的 `ERStorage::upsert_by_key_in_tx`（`src/storage/concurrency_primitives.mbt:778-782`）在并发事务恰于 `INSERT ... ON CONFLICT DO NOTHING` 与 `SELECT ... FOR UPDATE` 之间删除冲突行时会抛出 `StorageError::InvalidRecord("upsert_by_key_in_tx conflict did not find existing record ...")`（且 `transaction_retry.mbt` 不自动重试 `InvalidRecord`），`KeyedProjectionHandle` 在不改动 `src/storage/` 的前提下显式捕获该特定 `InvalidRecord` 竞态并在同一事务内执行最多 `4` 次立即重试（因冲突行已被并发删除，下一次 `INSERT` 立即成功）；若仍未收敛则转为 `@runtime.RuntimeError::RetryableWriteConflict` 交由 `Controller::dispatch` 自动重试事务。
       - 在已持有目标派生行锁（Insert 锁或 `FOR UPDATE` 锁）的临界区内，向 `__axiom_kp_key__:<handle_id>:<key_hash>` 幂等登记当前 `<source_alias>:<source_id>`！因此并发插入同一自然键的两条事务在 PG `READ COMMITTED` 下严格串行读写贡献者集合，绝不丢失任一贡献者！
     - **撤回与重数安全路径（Multiplicity Check）**：
       - 当源 `(source_alias, source_id)` 被删除、不再满足 `src.match_exp`、或更新后产出集合不再包含旧键 `k_old` 时：
         1. 首先按 `k_old` 精确条件对派生表执行 `find_one_in_tx(..., lock_mode=Some(RowLockMode::ForUpdate))` 锁定目标派生行（与并发同键 Upsert 严格串行化）。
         2. 读取 `__axiom_kp_key__:<handle_id>:<k_old_hash>`，移除当前源 `<source_alias>:<source_id>`。
         3. **重数判定**：若剩余贡献者非空，逐一核验存活源记录是否仍在数据库且仍满足 `src.match_exp` 并仍产出 `k_old`——只要找到存活贡献者（重数 $> 0$），写回更新后的存活贡献者集合并用其最新投影字段**原地刷新**派生行（严禁删除，主键 `id` 保持不变！）；**仅当核验后的存活贡献者集合完全为空（重数归零）时，才执行 `delete_in_tx` 删除派生行**并清空 `__axiom_kp_key__`。
     - **关系目标支持**：当目标为 `ComputationTarget::Relation(rel_name)` 时，对 `JoinTable` 利用已建 `idx_kp_*` 唯一索引/按 `key_properties` 查找既有关系行执行原地 `update_relation_by_id_in_tx`（保 `link_id` 稳定）或 `create_relation_in_tx` / `delete_relation_in_tx`，并复用同一贡献者重数核验协议。
  4. **全量初始化 `compute_full`**：遍历全部 `sources` 存活匹配记录，按自然键合并贡献者集合并通过 `upsert_by_key_in_tx` 收敛，清理历史孤儿派生行，保证 `setup()` 幂等且与增量演进 100% 等价。
- **理由**：无需 `RequireSerializableRetry`，在 `ReadCommitted` 下天然串行化同自然键并发合流与撤回，主键 `id` 永不断链，多对一单源删除绝不误删。
- **证据位置**：`src/storage/table_map.mbt:2939-3056`、`src/storage/concurrency_primitives.mbt:500-830`。
- **被否替代方案**：每次撤回扫全表重算所有源记录（性能放大，违反增量要求）；不锁目标行直接改 `_RealDictionary_` 贡献者表（在 PG `READ COMMITTED` 下双连接同键并发会丢失一个贡献者导致后续误删）。
- **错了的返工后果**：多对一重数测试误删派生行，或 PG 并发合流测试出现主键变化 / 贡献者丢失。

### D-06：`RecordStateMachineHandle` 与纯表达式求值器（多列原子 CAS、零半更新中间态）
- **结论**：
  1. 在 `src/computations/expr_eval.mbt`（或新建 `src/computations/patch_eval.mbt`）实现纯白盒 `ScalarExpr` 与 `FieldPatchExpr` 求值器：
     - 完整支持 `ScalarExpr` 全部 17 个变体（`Column`、`IntLit`、`FloatLit`、`DecimalLit`、`StringLit`、`BoolLit`、`NullLit`、`Neg`、`Abs`、`Binary(Add/Sub/Mul/Div/Mod)`、`Coalesce`、`Compare(Eq/Ne/Gt/Gte/Lt/Lte)`、`And`/`Or`/`Not`/`IsNull`/`IsNotNull`），在涉及 `Decimal` 时全程走 `@core.DecimalValue` 精确算术（不经 `Double`）。
     - 完整支持 `FieldPatchExpr` 全部 10 个变体（`Literal`、`DecimalLiteral`、`Null`、`NowMs`、`OutcomePath`、`HostField`、`EventPath`、`IncrementInt`、`AddDecimal`、`Scalar`），并在写出目标列前按列 `ColumnLogicalKind`（含 `Decimal(precision, scale)` 缩放校验）规范化类型。
  2. 新建 `src/computations/record_state_machine.mbt` 实现 `RecordStateMachineHandle`（`ComputationKind::EventBased`，挂载于 `ComputationTarget::Properties` 或单列 `Property`）：
     - **4D 路由精准暴露**：实现 `event_dep_sources`、`event_interaction_names`（按 `trigger_match` 中的 `interaction_name` 精确提取，复用 `state_machine.mbt` 的 4D 提取逻辑）与 `watched_fields_for_source`，享受 $O(1)$ 事件路由。
     - **Phase A / `initialize_all`（`compute_full`）**：写入列严格受限于句柄 `target` 的 `allowed_properties`（`src/core/computation.mbt:890-910` 定义 `RecordStateMachineSpec::all_owned_properties()` 仅包含 `state_property`、`owned_properties` 与 `version_property`，刻意不含 `fence_property`，后者为只读 CAS 守卫列并可由 `ExternalProcess` 独占）。当新宿主行创建且 `state_property` 为空时，构造初始化多列 `RecordPatch`（`state_property = Text(spec.initial_state)`；仅当声明了 `version_property`、其属于 `allowed_properties` 且为空时置 `Int(0)`；严禁在 `compute_full` 或 `apply_event` 中写入 `fence_property` 或任何非 `allowed_properties` 列），结合节点 `compute_value_name` 或列默认值，以单次多列补丁原子初始化。
     - **Phase B（`resolve_target_ids` + `apply_event`）**：
       1. `resolve_target_ids` 对匹配当前事件的转移规则仅执行 **1 次**目标宿主 ID 解析（支持 `target_id_path` 与可选 `compute_target_name` 回调）。
       2. `apply_event` 对每个目标宿主：读取宿主当前行（获取当前状态与字段用于表达式求值），筛选匹配 `(event, current_state)` 的转移规则（若多条规则指向不同 `next` 状态报 `ComputationFailed`；若无匹配状态但事件命中了其它 `current` 状态的规则且请求明确携带了不匹配的期望状态/版本/围栏，按下面 CAS 规则处理；若事件与当前状态无合法转移边且不涉及期望版本/围栏冲突，校验 `cas_conflict_policy`：详见 `R-04` 语义约定）。
       3. 构造完整多列补丁 `patch`：`state_property = Text(tr.next)` + `tr.patch_fields` 声明式求值 + 可选 `tr.compute_patch_name` 回调补丁 + 若声明了 `version_property`、其属于 `allowed_properties` 且补丁未显式覆写则自动递增 `current_version + 1`（严格校验所有写入列均属于当前 `target` 的 `allowed_properties`，越界即报 `ComputationFailed`，绝不写入 `fence_property`）。
       4. 提取期望 CAS 守卫：`expected_state = Some((spec.state_property, Text(tr.current)))`；若声明了 `version_property` + `expected_version_path` 则从事件提取 `expected_version`（若事件未提供则回退为当前读取到的版本确保并发 CAS）；若声明了 `fence_property` + `expected_fence_path` 则从事件提取 `expected_fence`（只读校验，不写入）。
       5. **单 SQL 原子条件 CAS 写入**：
          - 对实体宿主调用 `ctx.storage.compare_and_set_record_in_tx(ctx.tx, host_entity, rid, patch, events, expected_state~, expected_version~, expected_fence~, old_record_policy=@storage.UpdateOldRecordPolicy::PlanDriven)`：
            - `Applied(_)` → 返回 `ComputationOutput::Mutations(events)`（**严格仅 1 条完整多列 `Update` 事件**，下游永不观测到半更新中间态！）；
            - `StateMismatch(actual~)` / `VersionMismatch(actual~)` / `FenceMismatch(actual~)` → 当 `spec.cas_conflict_policy == FailWithConflict` 时精确抛出 `RuntimeError::ConcurrencyConflict(kind=StateCasMismatch | VersionConflict | FenceLost, entity=host_entity, record_id=rid, detail=...)`；当 `IgnoreStale` 时记录 `trace.record_skip()` 并返回 `ComputationOutput::Skip`；
            - `NotFound` → 返回 `Skip`。
          - 对关系宿主（`is_relation_or_relation_view`）：在事务内读取关系行校验 `expected_state`/`expected_version`/`expected_fence`（不匹配按同一策略抛 `ConcurrencyConflict` 或 `Skip`），匹配时调用 `update_relation_by_id_in_tx` 产出 1 条多列 `Update` 事件。
  3. 既有单属性 `StateMachineHandle` 原样保留，100% 向后兼容。
- **理由**：直接消费 Q-02 `compare_and_set_record_in_tx` 避免重复拼 SQL，确保状态+多列+版本号在单条 SQL `UPDATE ... WHERE ... RETURNING ...` 中原子提交且发出唯一事件。
- **证据位置**：`src/storage/concurrency_primitives.mbt:85-454`、`src/core/compile.mbt:979-1110`、`src/runtime/pkg.generated.mbti:37,261-265`。
- **被否替代方案**：先读后用 `ComputationOutput::RecordPatch` 无条件写（缺少数据库级 `WHERE state/version/fence` 并发 CAS，PG `READ COMMITTED` 下双连接并发抢占会双双成功导致状态覆盖！）。
- **错了的返工后果**：PG `READ COMMITTED` 双连接 CAS/版本/围栏抢占测试双成功或报错类型不是 `ConcurrencyConflict`。

### D-07：`ScopedSequence` 连续区间预留与 `RealTimeHandle` 定时器钩子对接
- **结论**：
  1. **`ScopedSequence` 批量连续区间预留**（`src/computations/scoped_sequence.mbt`）：
     - 新增公开结果值 `#derive(Eq, @debug.Debug) pub(all) struct ReservedSequenceRange { sequence_name : String; scope_key : String; start : Int64; end : Int64; step : Int64; count : Int32 }`（及辅助方法 `values(Self) -> Array[Int64]`）。
     - **统一规范化作用域键（与单条分配 100% 共享同一计数器键与 `initialize_from` 播种）**：
       - 公开作用域规范化构造辅助 `pub fn ScopedSequenceHandle::encode_scope_key(self, scope_values : Map[String, @driver.SqlValue]) -> String raise @runtime.RuntimeError` 及包级函数 `pub fn encode_scoped_sequence_key(spec : @core.ScopedSequenceSpec, scope_values : Map[String, @driver.SqlValue]) -> String raise @runtime.RuntimeError`，复用既有 `resolve_canonical_scope_json` 生成完全一致的类型化规范 JSON 数组（如 `[["merchant_id","string","M1"]]`、`[["org","ref","Org","org-1"]]`）。
       - 在 `reserve_sequence_range*` 内部通过唯一权威解析函数 `normalize_scope_key_for_spec(handle_id, spec.scope, scope_key) -> String` 将输入 `scope_key` 规范化为 `canonical_scope_json`：① 若 `scope_key` 已是与 `spec.scope` 维度及类型标签完全合法匹配的规范 JSON 数组（由 `encode_scope_key` 产出），直接采用；② 若 `spec.scope.length() == 0` 且 `scope_key == ""` 或 `"[]"`，规范化为 `"[]"`；③ 若 `spec.scope.length() == 1` 且 `scope_key` 为标量/ID 原始文本（非规范 JSON 数组），按 `spec.scope[0]` 的声明类型（`ScalarScope` / `RefScope`）编码为与 `resolve_canonical_scope_json` 逐字节一致的规范 JSON 数组；④ 若 `scope_key` 为 JSON 对象 `{"scope_name": value, ...}`，按 `spec.scope` 各维度顺序与类型编码为规范 JSON 数组；其余不合法或维度缺失的 `scope_key` 立即抛出 `RuntimeError::ComputationFailed`。
     - 在 `ScopedSequenceHandle` 上新增公开方法：
       - `pub async fn ScopedSequenceHandle::reserve_sequence_range_in_tx(self, ctx : @runtime.ComputationContext, scope_key : String, count : Int32) -> ReservedSequenceRange raise @runtime.RuntimeError`
       - `pub async fn ScopedSequenceHandle::reserve_sequence_range(self, storage : @storage.ERStorage, driver : &@driver.DatabaseDriver, scope_key : String, count : Int32) -> ReservedSequenceRange raise @runtime.RuntimeError`（在事务内执行并兼容可重试冲突）
       - 同时提供包级便捷函数 `pub async fn reserve_sequence_range(controller : @runtime.Controller, spec : @core.ScopedSequenceSpec, scope_key : String, count : Int32) -> ReservedSequenceRange raise @runtime.RuntimeError`。
     - **共享播种与原子区间分配算法**：将既有 `allocate_next_in_tx` 抽取为共享事务辅助 `allocate_steps_in_tx(ctx, canonical_scope_json, count : Int32) -> (Int64, Int64)`（校验 `count > 0` 且 `step * count` 不溢出 `Int64`；使用统一的 `seq_counter_key(self.spec.name, canonical_scope_json)`、执行 `initialize_from` 首次播种与 `atomic_compare_and_set_global_in_tx`，再以单次行锁原子递增 `atomic_increment_global_in_tx(ctx.tx, counter_key, Int(self.spec.step * count.to_int64()))` 得到 `end_val`，反推 `start_val = end_val - self.spec.step * (count.to_int64() - 1L)`）。单条创建（`count = 1`）与批量预留（`count >= 1`）共用完全相同的规范化计数器键、播种逻辑与原子递增路径，保证同作用域混用单条创建与批量预留 100% 连续无重叠，且在 M-03.2 专项单测中实证验证！
  2. **`RealTimeHandle` 定时器钩子对接**（`src/computations/real_time.mbt`）：
     - 在 `RealTimeHandle::evaluate_and_persist` 写入 `rt_last_time_key` 和 `rt_next_time_key` 之后，单调递增该 `(handle_id, host_key)` 的代际围栏（存 `__axiom_rt__:<handle_id>:<host_key>:gen` 或采用 `ctx.now_ms` / 递增 `Int64`）：
       - 当 `next_ms_opt == Some(due_at_ms)` 时，调用 `ctx.schedule_timer(@runtime.TimerScheduleRequest::new(trigger_key="realtime:" + self.handle_id + ":" + rt_host_key(host_id), record_name=target_record_name, record_id=rt_host_key(host_id), due_at_ms~, generation_fence=gen, cancel=false))`；
       - 当 `next_ms_opt == None` 且此前登记过有限 `prev_next_ms`（从 `rt_next_time_key` 读到非空 `Int`）时，调用 `ctx.schedule_timer(@runtime.TimerScheduleRequest::new(..., due_at_ms=ctx.now_ms, generation_fence=gen, cancel=true))` 自动撤销过期定时器。
     - 当 `Controller` 未注册任何实现 `on_schedule_timer` 的 Hook 时，`ctx.schedule_timer` 为零开销空操作，100% 兼容既有 `realtime_dict_custom_contract_test.mbt`！
- **理由**：单次原子 `step * count` 增量在 SQLite 与 PostgreSQL 上均与单条记录分配共用同一 `_RealDictionary_` 计数器键，保证单条分配与批量预留混用也绝不撞号；`RealTimeHandle` 通过已冻结的 `ctx.schedule_timer` 零耦合对接 `Q-04` `_ScheduledTrigger_`。
- **证据位置**：`src/computations/scoped_sequence.mbt:844-915`、`src/computations/real_time.mbt:152-187`、`src/runtime/protocol.mbt:212-219`。
- **被否替代方案**：循环调用 `count` 次单号递增（非连续且 $O(\text{count})$ 往返，高并发下区间会被打散交错）；不发 `cancel=true` 导致不再需要定时重算的宿主残留僵尸触发器。
- **错了的返工后果**：并发区间预留测试出现号段交错/重叠或 `RealTime` 定时器契约失败。

### D-08：判定器优先策略、白盒 SQL 计数拦截器、两大生成式预言机与 PG `READ COMMITTED` 并发压测架构
- **结论**：
  1. **共享测试判定器底座（仅位于 `src/computations/*_test.mbt`）**：
     - 实现轻量只读 SQL 拦截包装驱动 `CompSqlSpyDriver`（包装 `&@driver.DatabaseDriver` 与 `&@driver.TransactionConn`，透明转发全部 SQL 并按 `SELECT`/`UPDATE`/`INSERT`/`DELETE`/`LIMIT 1`/`FOR UPDATE`/`FOR SHARE`/目标表名精准计数，支持 SQLite 与 PG 双驱动）。用于硬断言：① `Keyed GroupBy` 跨组迁移走 `atomic_delta_in_tx` 单 SQL 差值（0 全组扫描）；② `Min/Max/LatestBy` 非极值删除 0 次源表 `SELECT`、极值删除仅发 1 次带 `LIMIT 1` 的源表 `SELECT`；③ `Lookup` 历史非当前目标更新严格 0 次宿主 `UPDATE`；④ `KeyedProjection` 多对一重数 $>0$ 单源删除 0 次目标 `DELETE`；⑤ `RecordStateMachine` 转移仅发 1 次条件 `UPDATE` 且仅产出 1 条 `Update` 事件。
     - 升级 `fuzz_common_test.mbt` 的 `comp_fuzz_sql_eq` 增加 `Decimal` 精确数值等价比对（`a.numeric_eq(b)`），确保模糊测试对 `Decimal` 零精度容差。
  2. **独立全新库全量关系求值预言机 + 坏真值敏感性自检**：
     - **`v2_relational_ivm_generative_fuzz_test.mbt`**：使用确定性 `mulberry32(seed)`（常驻 CI `40` 种子、经 `AXIOM_FUZZ_SEEDS=150` 扩展至 `150` 种子，每种子 `35..50` 步），在统一多模块 Schema 上同时运行 `Keyed GroupBy`（`Count`/`Summation` 含 `Decimal`/`Average`/`Every`/`Any` 跨组迁移）、`Min`/`Max`/`LatestBy`（含并列值与极值删除回退）、`Lookup`（指针切换、置空、目标字段更新、历史版本更新与目标删除）、`KeyedProjection`（双源多对一合流、同键更新保 `id` 稳定与重数归零撤回）以及多级拓扑级联（例如 `Lookup` 输出喂入下游 `Keyed GroupBy` / `Max`）。每一步将增量运行库的全部派生表/列与**独立纯内存全量关系求值参考函数（以及周期性全新空库从零全量初始化对账）**做逐表逐列比对，同时内置 6 类典型坏真值注入测试（漏减旧组、极值删除不重选、Lookup 残留旧值、KeyedProjection 忽略重数误删、Decimal 浮点截断、丢弃级联更新）断言预言机 100% 立即变红！
     - **`v2_record_state_machine_fuzz_test.mbt`**：使用确定性 `mulberry32(seed)`（常驻 CI `40` 种子、扩展 `150` 种子，每种子 `40..50` 步），随机交错合法/非法状态转移、多列声明式 `FieldPatchExpr`（含 `Decimal` 加减与 `IncrementInt`）、正确/过期 `expected_version` 与 `expected_fence`、`FailWithConflict` vs `IgnoreStale` 冲突策略、多目标转移，每步断言：① 单次转移仅产生 1 条完整 `Update` 事件且下游观察者永不看到半更新行；② 全字段与独立指称状态机模型逐列一致；③ 冲突错误精确落入 `ConcurrencyConflict(StateCasMismatch | VersionConflict | FenceLost)`；并内置坏真值注入自检。
  3. **真实 PostgreSQL `READ COMMITTED` 双连接并发压力测试（`v2_pg_concurrency_stress_test.mbt`）**：
     - 使用 `@driver.with_isolated_pg_db` 创建隔离测试库，对同一测试库打开 2 个独立 `PostgresDriver`（独立连接池，确保真实数据库级双会话并发，而非单连接串行！），借助 `@async.with_task_group` 真正并发执行 5 大竞争场景（在 `--target native` 与 `--target js` 双后端均运行）：
       1. `Lookup` 并发交叉：连接 A 将宿主指针由 V1 切换至 V2，连接 B 并发更新 V2 被投影列（以及 V1 历史列），并发轮次结束后断言宿主全部投影列 100% 等于其当前指向版本的最新列（零旧值残留、零漏同步）；
       2. `Max` 并发交叉：连接 A 删除当前最大值记录，连接 B 并发插入更高（或次高）新记录，并发轮次结束后断言宿主 `max` 列严格等于最终全表 `MAX`；
       3. `KeyedProjection` 双连接同自然键并发合流：连接 A 与连接 B 并发插入/更新/删除贡献同一自然键 `(k1, k2)` 的不同源行，断言零 `UniqueViolation`、派生表恰有预期行数、持续存活键主键 `id` 不变、且多对一单源删除后重数 $>0$ 绝不误删；
       4. `RecordStateMachine` 双连接 CAS/版本/围栏抢占：连接 A 与连接 B 携带同一期望 `(state, version, fence)` 并发发起竞争转移，断言严格 **1 胜 1 败**（败者精准收到 `ConcurrencyConflict` 对应 `StateCasMismatch`/`VersionConflict`/`FenceLost`，绝不双双成功覆盖状态）；
       5. `reserve_sequence_range` 并发批量取号：多并发任务对同一 `scope_key` 并发调用 `reserve_sequence_range(scope_key, count)`，断言所有返回区间长度精确、内部连续、两两**严格零重叠**且并集恰好覆盖完整连续号段。
- **理由**：直接命中 Q-03 所有验收约束，且在 `M-01.1` 先行落地 `CompSqlSpyDriver` + 竖切预言机与坏真值自检，严格贯彻 B 类判定器优先原则。
- **证据位置**：`docs/axiom-v2-architecture/axiom-v2-architecture.md:233-238`、`src/computations/fuzz_common_test.mbt`。
- **被否替代方案**：仅在 SQLite 上模拟并发（SQLite 单写锁无法真实触发 PostgreSQL `READ COMMITTED` 交叉快照竞态）；仅测顺序单步不测坏真值自检（无法证明预言机判别力）。
- **错了的返工后果**：无法发现 PG `READ COMMITTED` 真实并发竞态漏洞，导致 M-04 验收不通过。

## 4. 风险清单

| 编号 | 不确定的量 | 依赖它的决定 | 消除方式与分支 | 状态 |
|---|---|---|---|---|
| **R-01** | 上游冻结 API（`register_binding_factory`、`atomic_delta_in_tx`、`compare_and_set_record_in_tx`、`upsert_by_key_in_tx`、`lock_mode`、`schedule_timer`）是否完整存在且可零改动上游直接复用 | `D-01..D-07` | 立项期源码与 `.mbti` 实测核验（`evidence/d0/e02_and_e03_probes.txt`）：13/13 全部就绪 | **已退休** |
| **R-02** | 基线全仓 CI 与隔离 PostgreSQL（`127.0.0.1:55439`）在当前 worktree 下是否干净全绿 | 全任务基线 | 立项期运行完整 `bash scripts/ci.sh`（`evidence/d0/baseline_ci.txt`：`122s` 全绿，`34/34`、`348/348`、`348/348`） | **已退休** |
| **R-03** | `ERStorage::atomic_delta_in_tx` 在 `UpdateOldRecordPolicy::PlanDriven` 下对 `Decimal(18, 6)` 与 `Int`/`Float` 执行跨组迁移双组差值时，当宿主初始列为 `NULL`、跨组减至 `0`、或存在动态注册（未编译进 Pass 3）下游计算订阅该宿主列时，在 SQLite 缩放整数与 PG `NUMERIC` 上是否逐位一致且正确触发下游级联 | `D-02` | **M-01.1** 已在 SQLite + PG 双库双后端（`native` + `js`）实测闭合（`evidence/cycle-1/acceptor_c1_gates.txt`）：叶子宿主 `BlindSetUpdate` 0 pre-SELECT 且正确处理初始 `NULL`、归零 `0.000000` 与 `Decimal(18, 6)` 精度；Schema 声明下游触发 Pass 3 走严格 $O(1)$ 增量级联；动态注册下游接收 `old_record=None` 安全触发 `FullRecomputeFallback` 精准收敛 | **已退休**（Cycle 1） |
| **R-04** | `RecordStateMachine` 在事件匹配某 `trigger_record` 但当前宿主状态与所有转移规则 `current` 不匹配时的冲突判定边界（何时返回 `Skip` vs 抛出 `ConcurrencyConflict(StateCasMismatch)`） | `D-06` | **M-03.1** 已在 SQLite + PG 双库双后端（`native` + `js`）实测闭合（`evidence/cycle-5/acceptor_c5_gates.txt`）：不匹配任何转移触发条件（`trigger_record` + `trigger_mutation` + `trigger_match` + `trigger_keys`）一律返回 `Skip`；匹配触发条件但当前宿主状态不属于任何匹配规则的 `current` 状态，或 `expected_version` / `expected_fence` 失配时，按 `cas_conflict_policy` 分别精确抛出 `RuntimeError::ConcurrencyConflict(StateCasMismatch | VersionConflict | FenceLost)` 并干净回滚事务（`FailWithConflict`）或记录跳过返回 `Skip`（`IgnoreStale`）；多条出边指向不同 `next` 状态抛出 `ComputationFailed` | **已退休**（Cycle 5） |
| **R-05** | `Lookup` 正向 `FOR SHARE` 与反向 `FOR UPDATE` 在真实 PG `READ COMMITTED` 高频双连接交叉压测下，可能触发 PG 死锁检测 `40P01`——验证 `Controller::dispatch` 的重试机制能否 100% 透明吸收并最终收敛一致 | `D-04`、`D-08` | **M-04.1** 已在真实 PG `127.0.0.1:55439` 双独立 `PostgresDriver` 连接池高频并发交叉压测（18 轮 × 5 派发 = 90 次派发，`native` + `js`）实测闭合（`evidence/cycle-7/acceptor_c7_gates.txt`）：全部派发均处于 `IsolationLevel::ReadCommitted`，`js` 侧实测触发并透明吸收 `absorbed_retries=2`（40 种子运行）与 `absorbed_retries=3`（150 种子运行）次真实 PG 死锁重试，每轮静默对账全部宿主投影列 100% 一致零残留 | **已退休**（Cycle 7） |
| **R-06** | `KeyedProjection` 多源合流在 PG `READ COMMITTED` 下双连接并发插入/删除同一自然键时，`upsert_by_key_in_tx` 的 `ON CONFLICT DO NOTHING` + `FOR UPDATE` 并发删除竞态（`InvalidRecord` 捕获与有界重试）及 `_RealDictionary_` 贡献者表同步是否存在极端交错窗口 | `D-05`、`D-08` | **M-02.2** 单元测试与 **M-04.1** 真实 PG `127.0.0.1:55439` 双独立 `PostgresDriver` 连接池三阶段压测（Phase A 8 并发同键合流 + Phase B 并发撤回与存活更新保 PK `id` 稳定 + Phase C 12 轮同热键最后贡献者删除竞速双新鲜插入，`native` + `js`）实测闭合（`evidence/cycle-7/acceptor_c7_gates.txt`）：零 `UniqueViolation`、零主键漂移、每轮全量对账 100% 一致 | **已退休**（Cycle 7） |
| **R-07** | 并行任务 `Q-04` 可能在 `Q-03` 结束前已合入 `main`：合并最新 `origin/main` 后双包共同运行 `bash scripts/ci.sh` 时的集成兼容性（尤其 `RealTimeHandle::schedule_timer` 与 `Q-04` 的 `on_schedule_timer` 实现） | `D-07`、`D-08` | **M-04.2** 零冲突合并含 `Q-04`（PR #5 `5971989` 与归档 `18d6d02`）的最新 `origin/main`，经源码级核验 `RealTimeHandle::evaluate_and_persist` 与 `ScheduledTriggerEngine::on_schedule_timer` / `execute_realtime_trigger` 在 `trigger_key`、`record_name`/`record_id`（含 `"__global__"`）、单调 `generation_fence`、`due_at_ms`、`cancel=true/false` 及 `Fired`-before-rearm 语义上 100% 契合；Cycle 8 独立验收者在 `origin/main`（`1981103`）干净克隆上跑通全仓 `bash scripts/ci.sh`（`wasm-gc 34/34`、`native 438/438`、`js 438/438`，`165s`）与 `AXIOM_FUZZ_SEEDS=150` 双后端（`160/160`）（证据：`evidence/cycle-8/acceptor_c8_gates.txt`） | **已退休**（Cycle 8） |

## 5. 验收契约

### 契约 C-01（对应核心目标 1：闭合关系型数据衍生代数）
- **人口的权威来源**：
  1. `src/core/pkg.generated.mbti` 中全部数据衍生类 `ComputationSpec` 变体（`Count`、`Summation`、`WeightedSummation`、`Average`、`Every`、`Any`、`Min`、`Max`、`LatestBy`、`Lookup`、`KeyedProjection`）及其 `JoinKeySpec` 变体（`RelationPath`、`KeyEquiJoin`）；
  2. `v2_relational_ivm_generative_fuzz` 确定性 `mulberry32` 种子空间（常驻 CI `seed = 1..40`，开发与验收扩展 `seed = 1..150`，每种子 `35..50` 步合法随机操作）× 双数据库（SQLite + PG `127.0.0.1:55439`）× 双后端（`native` + `js`）。
- **信任基**：MoonBit 1.0 编译器、SQLite 3.54 / Node 26 `node:sqlite`、PostgreSQL 18.4（`axiom-pg-test`）、已冻结并通过 `bash scripts/ci.sh` 的 `src/core` / `src/driver` / `src/storage` / `src/runtime`。
- **未知即失败**：任何未识别的 `ComputationSpec` / `JoinKeySpec` / `SqlValue` 变体、未匹配的派生行/列或超出白盒 SQL 计数上限的查询一律判失败。
- **残余容忍**：**0**（增量与全量预言机逐表逐列零差异、定点 `Decimal` 零精度损失、白盒下推计数 100% 命中、坏真值注入 100% 变红、编译警告与 `.mbti` 分叉为 0）。
- **资格化方式**：`v2_relational_ivm_generative_fuzz` 与 M-01 竖切预言机各自内置坏真值注入自检（注入遗漏旧组减量、极值删除未重选、Lookup 未置空旧值、KeyedProjection 忽略兄弟重数误删、Decimal 浮点截断、伪全表重算等 6 类典型错误，逐一断言预言机立即变红），还原后全绿。
- **立项真实切片运行**（证据：`evidence/d0/e02_and_e03_probes.txt`、`evidence/d0/e04_unit_cost_slice.txt`）：
  - 人口切片计数（覆盖本契约 7 项核心门禁能力）：**通过 `0`、失败 `7`、未知 `0`**；
  - 实测单位成本（6 套既有 `src/computations` 契约测试文件样本）：中位 **`0.72s / 契约套件`**（增量 `native`），`src/computations` 全包 `101` 测试运行 `~82s`（含既有 40 种子模糊测试与 PG）。

### 契约 C-02（对应核心目标 2：`RecordStateMachine`、`ScopedSequence` 区间预留、`RealTime` 定时钩子与 PG `READ COMMITTED` 并发安全）
- **人口的权威来源**：
  1. `RecordStateMachineSpec` / `FieldPatchExpr`（10 变体）/ `ScalarExpr`（17 变体）/ `CasConflictPolicy`（2 变体）/ `ConcurrencyConflictKind`（3 变体）全集；
  2. `v2_record_state_machine_fuzz` 确定性 `mulberry32` 种子空间（常驻 CI `40` 种子、扩展 `150` 种子）× 双数据库 × 双后端；
  3. 真实 PostgreSQL `READ COMMITTED` 五大双连接并发竞争场景（`Lookup`、`Max`、`KeyedProjection`、`RecordStateMachine`、`reserve_sequence_range`）× 双后端（`native` + `js`）；
  4. `RealTimeHandle` 有限/空 `next_recompute_time` 定时调度与取消全路径。
- **信任基**：同 C-01，外加 PostgreSQL 18.4 MVCC `READ COMMITTED` 行锁（`FOR UPDATE` / `FOR SHARE`）与原子 `ON CONFLICT` 语义。
- **未知即失败**：任何未处理的 `FieldPatchExpr` / `ScalarExpr` 变体、未分类冲突错误、并发下丢失更新/双胜出/号段重叠、或单次转移产出 `!= 1` 条 `Update` 事件一律判失败。
- **残余容忍**：**0**。
- **资格化方式**：`v2_record_state_machine_fuzz` 内置坏真值注入自检（漏检版本/围栏、拆分多条更新制造半更新行、错误分类冲突为 `AdmissionDenied`），断言预言机立即变红；并发压测使用真实双 `PostgresDriver` 并发任务验证真实锁争用。
- **立项真实切片运行**（证据：`evidence/d0/e02_and_e03_probes.txt`、`evidence/d0/e04_unit_cost_slice.txt`）：
  - 人口切片计数（覆盖本契约 6 项核心门禁能力）：**通过 `0`、失败 `6`、未知 `0`**；
  - 实测单位成本：`state_machine_contract_test.mbt` `0.31s`、`scoped_sequence_contract_test.mbt` `0.60s`、`realtime_dict_custom_contract_test.mbt` `0.71s`（增量 `native`）。

### 契约 C-03（对应核心目标 3：并行 `worktree` 独占边界、全仓回归与 PR 合入 `main`）
- **人口的权威来源**：`git diff --name-only <merge-base>..HEAD` 全量变更文件集 + 全仓门禁 `bash scripts/ci.sh`（全部子包 `wasm-gc` / `native` / `js` 与 `.mbti` 校验）+ `origin/main` PR 合并状态与干净克隆核验。
- **信任基**：`git`、GitHub CLI (`gh`)、`scripts/ci.sh`。
- **未知即失败**：任何位于 `src/computations/**` 与 `docs/axiom-v2-relational-ivm-and-reducers/**` 之外的代码改动、任意编译警告、`.mbti` 漂移或分叉、或 `origin/main` 干净克隆任一失败均判失败。
- **残余容忍**：**0**。
- **资格化方式**：正负例机检（`git diff --name-only` 过滤非白名单路径必须为空输出；存在越界文件即返回非 0 退出码）。
- **立项真实切片运行**（证据：`evidence/d0/baseline_ci.txt`）：
  - 基线目录越界 `0` 项，基线 `bash scripts/ci.sh` 通过（`122s`，`wasm-gc 34/34`、`native 348/348`、`js 348/348`），PR 合入 `main` 门禁待完成（**通过 `0`、失败 `1`、未知 `0`**）。

## 6. 圈计划

全局进度量：`v2_ivm_contracts_missing(down)`，初值 **`14`**（`M-01` 4 项、`M-02` 3 项、`M-03` 3 项、`M-04` 4 项，详见各里程碑完成条件）。

### M-01（竖切片 + 判定器底座：绑定工厂、`Keyed GroupBy` 含 `Decimal`/SQL 差值下推、半格极值 `Min/Max/LatestBy`）
- **状态**：`已完成`（Cycle 2 独立验收通过，证据：`evidence/cycle-1/acceptor_c1_gates.txt`、`evidence/cycle-2/acceptor_c2_gates.txt`）
- **可观察结果**：绑定感知工厂接入全部 18 种算子；六大聚合算子完整支持 `KeyEquiJoin`、`Decimal`、跨组迁移 $O(1)$ 双组差值、实体单列 `atomic_delta_in_tx` 下推与复合状态 `FOR UPDATE`；`MinHandle`/`MaxHandle`/`LatestByHandle` 完整落地（$O(1)$ 优向、非极值删除 0 查库、极值删除 1 次 `LIMIT 1`）；可复用白盒 `CompSqlSpyDriver` + 竖切独立全量关系求值预言机及坏真值自检在 SQLite 与 PG 双后端跑通。
- **覆盖 Task 要求**：`REQ-01`、`REQ-02`、`REQ-06`（竖切判定器与坏真值自检）、`REQ-07`（目录边界）。
- **前置里程碑**：无。
- **退休风险**：`R-03`。
- **进度量**：`v2_ivm_contracts_missing(down)` 由 `14` 降至 `10`（关闭 4 项：`binding_factory_and_key_equijoin_agg`、`agg_sql_delta_pushdown_and_for_update`、`min_max_latest_by_handles`、`m01_oracle_and_bad_truth_slice`）。
- **验收命令**：
  - `moon info && moon fmt --check`
  - `moon check --deny-warn --target native && moon check --deny-warn --target js`
  - `moon test src/computations --target native && NODE_PATH="$PWD/node_modules" moon test src/computations --target js`
  - `git diff --name-only $(git merge-base origin/main HEAD)..HEAD | rg -v '^(src/computations/|docs/axiom-v2-relational-ivm-and-reducers/)' && exit 1 || true`
- **估算圈数及依据**：`2` 圈（2 步，参考 Q-02 实测 19.4 min/步，单圈含 1 步编码 + 1 圈验收）。
- **量反映不了的完成条件**：既有 `101` 个 `src/computations` 测试零退化；`Decimal` 算术全链路零 `Double` 降级；白盒 SQL 计数断言覆盖 `Keyed GroupBy` 跨组差值、非极值删除 0 查库与极值删除仅 1 次 `LIMIT 1`。
- **初始步划分**：
  - **`M-01.1`**：升级 `computations.mbt` 绑定感知工厂与 `agg_common.mbt` + 六大聚合句柄支持 `KeyEquiJoin`、跨组迁移 $O(1)$、`Decimal`、`atomic_delta_in_tx` 下推与 `FOR UPDATE` 行锁；建立 `CompSqlSpyDriver` 与 M-01 竖切全量预言机 + 坏真值自检（SQLite + PG，`native` + `js`）。
  - **`M-01.2`**：实现 `MinHandle`/`MaxHandle`/`LatestByHandle`（`extremum.mbt`）并接入注册表工厂，补齐 SQLite + PG 双后端白盒 SQL 计数与坏真值自检契约测试，确认 `M-01` 全部门禁全绿并标 `待审`。

### M-02（双边连接导数 `LookupHandle` 与多源重数安全自然键视图 `KeyedProjectionHandle`）
- **状态**：`已完成`（Cycle 4 独立验收通过，证据：`evidence/cycle-3/acceptor_c3_gates.txt`、`evidence/cycle-4/acceptor_c4_gates.txt`）
- **可观察结果**：`LookupHandle` 完整实现双边增量导数（正向 `FOR SHARE`+`FOR UPDATE`+多列 `RecordPatch` 置空/默认值，反向按 `host(ptr_key)` 精确刷新且历史非当前目标 0 宿主写入）；`KeyedProjectionHandle` 完整实现单/多源自然键合流、`upsert_by_key_in_tx` 主键 `id` 稳定以及锁行重数安全撤回（重数 $>0$ 保留刷新、归零才 `DELETE`）。
- **覆盖 Task 要求**：`REQ-03`、`REQ-04`、`REQ-07`（目录边界）。
- **前置里程碑**：`M-01`。
- **退休风险**：无（`R-05`/`R-06` 留至 `M-04` 真 PG 并发压测最终退休）。
- **进度量**：`v2_ivm_contracts_missing(down)` 由 `10` 降至 `7`（关闭 3 项：`lookup_handle_bilateral_ivm`、`keyed_projection_handle_multiplicity`、`m02_bilateral_and_multiplicity_contracts`）。
- **验收命令**：同 `M-01`（覆盖新增 `lookup` 与 `keyed_projection` 契约测试及全部 `src/computations` 双后端测试 + 独占目录机检）。
- **估算圈数及依据**：`2` 圈（2 步，每步独立聚焦 1 个复杂关系算子）。
- **量反映不了的完成条件**：`Lookup` 更新历史非当前目标经 `CompSqlSpyDriver` 断言严格 `0` 宿主 `UPDATE`；`KeyedProjection` 多对一单源删除在重数 $>0$ 时派生行 `id` 与行数不变、经 `CompSqlSpyDriver` 断言 `0` `DELETE`。
- **初始步划分**：
  - **`M-02.1`**：实现 `LookupHandle`（`lookup.mbt`）并接入注册表工厂，完成正向切换/置空/默认值与反向精确推送/历史目标 0 写入的 SQLite + PG 双后端契约测试。
  - **`M-02.2`**：实现 `KeyedProjectionHandle`（`keyed_projection.mbt`）及 `ComputationCallbacks::register_keyed_projection`，接入注册表工厂，完成单/多源合流、主键稳定与重数安全撤回的 SQLite + PG 双后端契约测试并标 `M-02` `待审`。

### M-03（记录级多列原子状态机、`ScopedSequence` 连续区间预留与 `RealTime` 定时器钩子）
- **状态**：`已完成`（Cycle 6 独立验收通过，证据：`evidence/cycle-5/acceptor_c5_gates.txt`、`evidence/cycle-6/acceptor_c6_gates.txt`）
- **可观察结果**：`RecordStateMachineHandle` 完整落地（纯表达式 `ScalarExpr`/`FieldPatchExpr` 求值 + 单次目标解析 + `compare_and_set_record_in_tx` 状态/版本/围栏 CAS + 单条完整 `Update` 事件无半更新中间态 + `ConcurrencyConflict` 精准分类，兼容单列 `StateMachine`）；`ScopedSequence` 公开 `reserve_sequence_range` 连续区间原子预留；`RealTimeHandle` 有限 `next_recompute_time` 自动经 `ctx.schedule_timer` 登记定时器（无有限下次时间时取消）。
- **覆盖 Task 要求**：`REQ-05`、`REQ-07`（目录边界）。
- **前置里程碑**：`M-02`。
- **退休风险**：`R-04`。
- **进度量**：`v2_ivm_contracts_missing(down)` 由 `7` 降至 `4`（关闭 3 项：`record_state_machine_handle_cas`、`scoped_sequence_range_reservation`、`realtime_schedule_timer_hook`）。
- **验收命令**：同 `M-01`（覆盖 `RecordStateMachine`、`reserve_sequence_range`、`RealTime` `schedule_timer` 契约测试及全部 `src/computations` 双后端测试 + 独占目录机检）。
- **估算圈数及依据**：`2` 圈（2 步）。
- **量反映不了的完成条件**：下游观测器/事件日志断言每次多列状态转移严格产出 `1` 条 `Update` 事件且从未出现半更新行；`reserve_sequence_range` 拒绝 `count <= 0`；`RealTime` 无 Hook 时零回归。
- **初始步划分**：
  - **`M-03.1`**：实现 `ScalarExpr`/`FieldPatchExpr` 求值器与 `RecordStateMachineHandle`（`patch_eval.mbt`、`record_state_machine.mbt`）并接入注册表工厂，完成 Entity + Relation 宿主、单事件无撕裂与 CAS/版本/围栏冲突分类的 SQLite + PG 双后端契约测试。
  - **`M-03.2`**：补齐 `ScopedSequence` `reserve_sequence_range` / `reserve_sequence_range_in_tx` 区间预留与 `RealTimeHandle` `schedule_timer` 定时/取消闭环，完成双库双后端契约测试并标 `M-03` `待审`。

### M-04（生成式差分模糊测试、PG `READ COMMITTED` 双连接并发压测、150 种子收敛与 PR 合入 `main`）
- **状态**：`已完成`（Cycle 8 独立验收通过，证据：`evidence/cycle-7/acceptor_c7_gates.txt`、`evidence/cycle-8/acceptor_c8_gates.txt`）
- **可观察结果**：`v2_relational_ivm_generative_fuzz`、`v2_record_state_machine_fuzz`（均含坏真值注入自检，常驻 40 种子、扩展 150 种子双库双后端零失败）与真实 PG `READ COMMITTED` 五大双连接并发竞争压测（`native` + `js` 全绿）全部落地；合并最新 `origin/main`、独占写目录 0 越界、`bash scripts/ci.sh` 全绿、经 `gh pr create --fill` + `gh pr merge --merge` 合入 `main`，并在 `origin/main` 干净克隆复验通过。
- **覆盖 Task 要求**：`REQ-06`、`REQ-07`。
- **前置里程碑**：`M-03`。
- **退休风险**：`R-05`、`R-06`、`R-07`。
- **进度量**：`v2_ivm_contracts_missing(down)` 由 `4` 降至 `0`（关闭 4 项：`v2_relational_ivm_generative_fuzz_150`、`v2_record_state_machine_fuzz_150`、`v2_pg_read_committed_concurrency_5`、`exclusive_dir_and_pr_merged_main`）。
- **验收命令**：
  - `bash scripts/ci.sh`
  - `AXIOM_FUZZ_SEEDS=150 moon test -v src/computations --target native`
  - `AXIOM_FUZZ_SEEDS=150 NODE_PATH="$PWD/node_modules" moon test -v src/computations --target js`
  - `git diff --name-only <merge-base>..HEAD` 独占目录边界机检
  - 验收者在 `origin/main` 临时干净克隆上复跑上述全部门禁并确认 PR 已 `MERGED`
- **估算圈数及依据**：`2–3` 圈（2 步 + 预留 1 圈并发/合入修复缓冲）。
- **量反映不了的完成条件**：全部新增预言机均通过坏真值注入自检；日志实测打印 `seeds=150`；真实双连接 PG 并发压测在 `native` 与 `js` 均运行通过；PR 在 GitHub 上处于 `MERGED` 状态且 `origin/main` 干净克隆全绿。
- **初始步划分**：
  - **`M-04.1`**：编写并收口 `v2_relational_ivm_generative_fuzz_test.mbt`、`v2_record_state_machine_fuzz_test.mbt` 与 `v2_pg_concurrency_stress_test.mbt`（含全部坏真值注入自检），跑通默认 40 种子与扩展 `AXIOM_FUZZ_SEEDS=150` 双后端全绿。
  - **`M-04.2`**：`git fetch origin && git merge origin/main`（不用 rebase），核验独占写目录边界、`moon info && moon fmt`、完整 `bash scripts/ci.sh` 与 `AXIOM_FUZZ_SEEDS=150` 双后端全绿，推送分支并执行 `gh pr create --fill` 与 `gh pr merge --merge` 合入 `main`，标 `M-04` `待审`。

## 7. 估算与硬预算

- **预计总圈数 `C = 9`**（8 步基准实现与合并 + 1 圈并发/边界缺陷续修缓冲）：
  - 估算依据（采用本仓库 `Q-02` 终止总结实测单位成本 `docs/axiom-v2-storage-sql-pushdown/retro.md`）：
    - 工作者均耗 `19.4 min / 步`（初始步 `~23 min`、续修步 `~6.5 min`）；
    - 验收者均耗 `5.2 min / 圈`（终态完整干净克隆含 `bash scripts/ci.sh` + `150` 种子约 `~7 min`）；
    - 本任务实测基线：`bash scripts/ci.sh` `122s`，单套 `src/computations` 契约文件 `0.72s`，运行期复评历史频率 `0`；
    - 预计总活动墙钟：`~210–240 min`。
  - 下一次估算核对点：`M-01` 验收完成后（Cycle 2），按前两步实测工作者/验收者墙钟核对 `C` 是否需要调整。
- **硬预算与约束**：
  - **付费外部调用硬上限：`0`**（来源：Task 价值判断；已用量：`0`）。
  - **目录写边界硬约束**：仅 `src/computations/**` 与 `docs/axiom-v2-relational-ivm-and-reducers/**`（来源：Task 范围判定；当前越界：`0`）。
  - **首次立项修订次数上限：`3` 轮**（来源：共享规范固定约束；当前：`0/3`）。
