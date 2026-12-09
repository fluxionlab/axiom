# 验收记录：`axiom-v2-open-compiler-spine`

## 未闭合缺陷

当前未闭合阻塞缺陷：**0**（Cycle 8 在提交 `c4d7beb5dda63a9239bc47690553eeed2c193a07` 的干净克隆上完成 `D-C7-01` 结构性修改复验、里程碑 `M-03` 待审全量复验、风险 `R-07` 退休核准以及全部 3 个里程碑/3 份契约/7 项编号要求的终态核验，判定为 **`已完成`**；全仓 `bash scripts/ci.sh`（耗时 `143s`，`wasm-gc` `34/34`、`native` `311/311`、`js` `311/311`）、结构性单一权威机检与跨文件负向自检、4/4 独立坏真值变异、5 项双目标对抗性边缘探针（7 测试含 SQLite & PostgreSQL）、`src/core` `114/114` 公开类型纯度与无环审计及根包 `src/pkg.generated.mbti` 全量重导出（`core` `124/124`、`runtime` `61/61`）全部通过；进度量 `runtime_contracts_missing` 实测降至 **`0`**，里程碑 **`M-03` 标为 `已完成`**（`3/3`），风险 **`R-07` 标为 `已退休`**（`8/8`），状态头已更新为 `status: 已完成`）。

本里程碑（`M-03`）全部缺陷卡片归档（**3/3 均已闭合**）：

### 缺陷卡片 `D-C7-01`（原阻塞 · 触发结构性修改 · **已闭合 · Cycle 8 独立复验通过**）
- **原现象**（3 条路径同根因）：① 外部 `ComputationBinding(Relation)` 的 `ManyToOne`/`OneToMany`/`OneToOne` 内联 FK 绕过 `DerivedFieldGuard`；② 外部 `ComputationBinding(Entity)` 声明的派生实体被 `Controller::maintain_entity_retention` 误删；③ 外部 `ComputationBinding(Property/Properties)` 绑定 `nullable=false` 属性（含 `MergedEntity`/`MergedRelation`）在 `EntityToTableMap` 仍生成物理 `NOT NULL` / `required_properties` 形成死锁。
- **根因机制与模块**：`多副本漂移` · `跨模块`（`src/runtime` 与 `src/storage` 残留内联 `.is_derived()` 判断，与本里程碑 `D-C5-02` 构成结构性复现）。
- **结构性修改与闭合证据**：
  - 单一权威收敛：`src/core/schema.mbt` 将 `Schema::derived_fields()` 升级为传递覆盖 `MergedEntity`/`MergedRelation`/`Filtered*` 的单一权威入口，并新增 `Schema::is_derived_entity` / `is_derived_relation` / `is_derived_field`；`src/runtime/protocol.mbt`、`src/runtime/retention.mbt` 与 `src/storage/table_map.mbt` 全部 9 处内联 `.is_derived()` 已彻底移除并收敛至 `@core.Schema` 权威接口。
  - 结构性机检与负向核验：干净克隆扫描 `src/runtime/` + `src/storage/` 全部 `26` 个非测试 `.mbt` 文件（及 `src/computations/` + `src/async_computations/` + `src/activity/` `24` 个非测试文件）`.is_derived(` 违例数严格为 **`0`**；在未改动文件 `src/runtime/controller.mbt` 与 `src/storage/er_storage.mbt`（不在工作者提交 diff 内）注入 `.is_derived()` 均立即触发 `violations=1` 变红。
  - 行为复验与对抗探针：4/4 独立坏真值变异（`MUT-C8-V1..MUT-C8-V4`）同时触发结构性机检与行为测试 `exit=2` 变红；5 项独立对抗性边缘探针（`ADV-C8-1` 外部派生实体 `EntityRetention::Cap` 豁免、`ADV-C8-2` `ExternalProcess` `attempt_fence` + `state_property` `nullable=false` SQLite/PG 无死锁与写拦截、`ADV-C8-3` 两层嵌套 `MergedEntity` 传递 FK 守卫 + `Properties` `nullable=false` + 非派生 `nullable=false` 仍强制 SQLite/PG、`ADV-C8-4` `MergedEntity` 兄弟部分派生隔离、`ADV-C8-5` `MergedRelation` `common_properties` `nullable=false` 传播）在 `native` 与 `js` 上均 `39/39` 全绿（证据：`docs/axiom-v2-open-compiler-spine/evidence/cycle-8/verifier_m03_cycle8_clean_clone.txt`）。
- **阻塞判断与依据**：已结构性闭合，不再阻塞。

### 缺陷卡片 `D-C5-01`（原阻塞 · **已闭合 · Cycle 6/7/8 零退化通过**）
- **原现象**：`ActionKind::Get` 使用 `AttributeQuery::Tree` 水合关联实体时，`Record.relations`（`One`/`Many`）及任意深度 `RelatedRecord.nested_nodes` 泄露 `@secret` 列明文。
- **闭合证据**：Cycle 6 闭合，Cycle 8 干净克隆全量 `bash scripts/ci.sh`（`311/311`）零退化（`evidence/cycle-8/verifier_m03_cycle8_clean_clone.txt`）。
- **根因机制与模块**：`跨边界丢字段` · `src/runtime`。
- **阻塞判断与依据**：已闭合，不再阻塞。

### 缺陷卡片 `D-C5-02`（原阻塞 · **已闭合 · Cycle 6/7/8 零退化通过**）
- **原现象**：`Controller::dispatch_event_source` 允许 `ctx.payload` 覆写 `_InteractionEvent_` / 自定义事件实体的框架系统列，且未调用 `DerivedFieldGuard::check_write`。
- **闭合证据**：Cycle 6 闭合，Cycle 8 干净克隆全量 `bash scripts/ci.sh`（`311/311`）零退化（`evidence/cycle-8/verifier_m03_cycle8_clean_clone.txt`）。
- **根因机制与模块**：`多副本漂移` · `src/runtime`。
- **阻塞判断与依据**：已闭合，不再阻塞。

## 根因与范围

- **Cycle 8 终态全量核验摘要（提交 `c4d7beb5dda63a9239bc47690553eeed2c193a07` 干净克隆）**：
  - **全仓统一门禁 `bash scripts/ci.sh`**：耗时 `143s`（`2m23s`），退出码 `0`；`moon fmt --check` 通过、`.mbti` native/js 零漂移零分叉、`moon check --deny-warn` native/js 双目标零警告、`src/core` `wasm-gc` `34/34` 全绿、`moon test --target native` `311/311` 全绿、`moon test --target js` `311/311` 全绿（既有 270 项测试零退化 + 新增 41 项 v2 契约与回归测试全通）。
  - **核心目标 1 & 契约 `C-01`（`M-01` `已完成`，`R-01..R-05` `已退休`）**：`src/core/pkg.generated.mbti` 全部 `114/114` 公开类型零闭包/零 `Ref`/零 `mut`/零 FFI/全量 `#derive(Eq, @debug.Debug)`，`CompiledSchemaPlan` 24 个可达类型零反向引用，`src/migration/sha256.mbt` 唯一委托 `@core.sha256_hex`，`wasm-gc` `34/34` 零警告。
  - **核心目标 2 & 契约 `C-02`（`M-02` `已完成`，`R-06` `已退休`）**：Pass 1–Pass 6 全量推导与 40-seed（及 Cycle 4 独立 150-seed）不变量判定器三目标全绿，零回归。
  - **核心目标 3 & 契约 `C-03`（`M-03` `已完成`，`R-07`/`R-08` `已退休`）**：7/7 项运行时与门面契约全部闭合（`runtime_contracts_missing(down) = 0`）：
    1. `ActionKind::Get` 数据查询、零写库分流、订阅升格与全层级 `@secret` 脱敏：**已闭合**；
    2. `Controller::dispatch_event_source`（防系统列伪造 + `DerivedFieldGuard`）：**已闭合**；
    3. `ComputationTarget::Properties` 与 `ComputationOutput::RecordPatch` 全链路 + `D-C7-01` 单一权威结构收敛 + `R-07`：**已闭合**；
    4. 四维 $O(1)$ `ComputationSourceMap` 与 `StateMachineHandle` 覆写（200+ 状态机实测）：**已闭合**；
    5. Pass 6 静态隔离级别直达与 `ConcurrencyConflict` 细分错误：**已闭合**；
    6. 两阶段无递归同事务 `RuntimeHook`、`on_schedule_timer` 与 `PiiErasureHook`（`R-08`）：**已闭合**；
    7. 根包 `src/facade.mbt` / `src/pkg.generated.mbti` 重导出（`core` `124/124`、`runtime` `61/61`，缺失 `0`）：**已闭合**。
- **范围外登记（不阻塞 `Q-01`）**：
  - `src/migration/manifest.mbt:772, 1312, 1319, 1946, 2002` 仍使用内联 `.is_derived()` 构建 v1 `_MigrationManifest_`，按 Task「范围判定」归属后续队列项 `Q-05`（迁移引擎全面纳管 v2 绑定与元数据），不阻塞本任务。
- **证据位置**：`docs/axiom-v2-open-compiler-spine/evidence/cycle-8/verifier_m03_cycle8_clean_clone.txt`。

## 下一步要达成的结果

- **任务状态**：**`已完成`**（全部 `3/3` 里程碑已完成，全部 `8/8` 风险已退休，全部 `3/3` 验收契约与 `REQ-01..REQ-07` 全部通过，0 未闭合阻塞缺陷）。
- **后续动作**：无剩余实现步；交由主 agent 按协议「运行记录」补充终止总结、向用户报告并执行 Task「队列接力条款」启动队列后续会话。

## 门禁

- **终态全绿门禁（已在提交 `c4d7beb5dda63a9239bc47690553eeed2c193a07` 干净克隆独立验证通过）**：
  - `bash scripts/ci.sh`（退出码 `0`，耗时 `143s`：`moon fmt --check` 通过、`.mbti` native/js 零漂移零分叉、`moon check --deny-warn` 双目标零警告、`src/core` `wasm-gc` `34/34`、`moon test --target native` `311/311`、`moon test --target js` `311/311`）
  - 结构性单一权威机检：`src/runtime/` + `src/storage/`（26 文件）与 `src/computations/` + `src/async_computations/` + `src/activity/`（24 文件）非测试源码 `.is_derived(` 计数严格为 `0`，跨文件负向注入即时变红
  - `src/core` `114/114` 公开类型纯度与无环审计零违例、根包 `src/pkg.generated.mbti` 重导出 `core` `124/124` + `runtime` `61/61` 零缺失

## 工作者提案

（任务已终态 `已完成`，无待审提案。）
