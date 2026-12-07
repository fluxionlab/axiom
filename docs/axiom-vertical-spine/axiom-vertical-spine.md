```text
status: 已完成
design-round: 1/3
cycle: 8/6
current-milestone: M-03
milestones: 3/3
risks: 5/5
progress: spine-contracts-passing(up): 0, 1, 2, 3, 3, 4, 4, 5, 6
reentries: 0
next-step: 无（任务已完成；交主 agent 补充终止总结、向用户报告并执行队列接力）
```

# Axiom 最小端到端核心竖切主干（Vertical Spine）设计文档

## 1. 背景与基线

- **仓库与基线状态**：
  - Git revision：`6f82476`（`main` 分支，干净工作树，与 `origin/main` 同步）。
  - 当前目录仅有根包占位实现（[src/axiom.mbt](file:///Users/camus/Work/fluxionlab/axiom/src/axiom.mbt)、[src/axiom_test.mbt](file:///Users/camus/Work/fluxionlab/axiom/src/axiom_test.mbt)）及基础门禁脚本（[scripts/ci.sh](file:///Users/camus/Work/fluxionlab/axiom/scripts/ci.sh)、[scripts/ensure-deps.sh](file:///Users/camus/Work/fluxionlab/axiom/scripts/ensure-deps.sh)、[scripts/ensure-pg.sh](file:///Users/camus/Work/fluxionlab/axiom/scripts/ensure-pg.sh)）。
  - 基线测试运行结果（证据：[evidence/d0/baseline_ci.log](file:///Users/camus/Work/fluxionlab/axiom/docs/axiom-vertical-spine/evidence/d0/baseline_ci.log)）：`bash scripts/ci.sh` 退出码 `0`，耗时 `0.23s`，运行根包占位测试 `1/1` 通过（`wasm-gc`、`native`、`js` 各 `1` 个测试）。
- **立项期实测发现的关键工具链事实**（证据：[evidence/d0/moonbit_ffi_async_probe.log](file:///Users/camus/Work/fluxionlab/axiom/docs/axiom-vertical-spine/evidence/d0/moonbit_ffi_async_probe.log)、[evidence/d0/moonbit_dual_backend_zero_warn.log](file:///Users/camus/Work/fluxionlab/axiom/docs/axiom-vertical-spine/evidence/d0/moonbit_dual_backend_zero_warn.log)、[evidence/d0/moon_info_preferred_backend.log](file:///Users/camus/Work/fluxionlab/axiom/docs/axiom-vertical-spine/evidence/d0/moon_info_preferred_backend.log)）：
  1. 工具链版本：`moon 0.1.20261126` / `moonc v1.0.0-rc1` / `node v26.11.1`。
  2. **既有门禁脚本缺陷**：`scripts/ci.sh` 当前对 `moon info`、`moon check`、`moon test` 传入了单包路径 `./src`，在存在子包（如 `src/core`、`src/driver`）时只会检查和测试根包 `src/` 而静默跳过全部子包。不带路径参数（全模块模式）才覆盖模块内全部子包。
  3. **多目标 `.mbti` 规范后端**：`moon info` 默认以 `wasm` 作为规范后端，会在仅支持 `native+js` 的子包上报告分歧或跳过生成；在 `moon.mod` 中设置 `preferred_target = "native"` 且在含驱动依赖的子包 `moon.pkg` 中设置 `supported_targets = "native+js"`（纯无 FFI 的 `src/core` 不限制 `supported_targets`）后，`moon info` 可为全部子包生成完整 `.mbti` 且 `moon info --target js` 零分歧。
  4. **MoonBit 1.0 `--deny-warn` 语法约束**：派生语法必须使用前置 `#derive(Eq, Debug)`（旧 `derive(..., Show)` 后缀已废弃触发警告）；对外可构造 ADT 与错误类型使用 `pub(all) enum` / `pub(all) suberror` 避免 `unused_constructor`；`pub(open) trait` 的 `async` 方法及 trait object（`&DatabaseDriver`）在 `native` 与 `js` 下零警告通过，但跨双后端实现的公开结构体内后端专用字段必须标为 `priv`。

## 2. 目标与完成定义

| Task 条目 | 承重 | 确立方式与证据位置 |
|---|---|---|
| 核心目标 1（端到端单向数据流与事务原子闭环） | 核心 | 验收契约 1：6 个子包/端到端契约测试套件在 `native` 与 `js` 全绿、坏真值自检变红、全量 `bash scripts/ci.sh` 退出码 `0`。 |
| 核心目标 2（跨目标零警告、无环内存安全与下游契约冻结） | 核心 | 验收契约 2：[reference/check_architecture.mjs](file:///Users/camus/Work/fluxionlab/axiom/docs/axiom-vertical-spine/reference/check_architecture.mjs) 零失败零未知、`src/core` 通过 `wasm-gc`、全模块 `native`/`js` `moon check --deny-warn` 与 `.mbti` 零漂移。 |
| `REQ-01`（`src/core` 纯声明层与下游完整预留） | 核心目标 2 | `src/core` 覆盖全部概念声明与校验，`moon check --deny-warn --target wasm-gc ./src/core && moon test --target wasm-gc ./src/core` 及全量 CI 通过；`check_architecture.mjs` 验证零 FFI、零可变全局。 |
| `REQ-02`（`src/driver` 异步 Trait 与双后端 SQLite） | 核心目标 1、2 | `src/driver` 公开 `DatabaseDriver`/`TransactionConn`/`SqlValue`/`SqlRow`/`Dialect`/`DriverCapability`/`DriverError` 及 `SqliteDriver`，双后端单测覆盖参数化、UTF-8、事务与 `SAVEPOINT`。 |
| `REQ-03`（`src/storage` 最小 `ERStorage` 与事件流） | 核心目标 1 | `src/storage` 单测覆盖单实体、`n:1` 内联外键、`n:n` 连接表、`DBSetup`、核心 `MatchExp`、`AttributeQuery` 水合、CRUD 及 `RecordMutationEvent` 前后快照。 |
| `REQ-04`（`src/runtime` 计算协议、无环拓扑与 `Controller`） | 核心目标 1、2 | `src/runtime` 单测覆盖 `ComputationHandle`、`plan_incremental` 四分支、无环 `ComputationSourceMap` 环路报错、可注入 `Clock`、生命周期扩展钩子、`Controller.dispatch` 单事务回滚与派生属性直写拒绝。 |
| `REQ-05`（`src/computations` `Count` 与 `StateMachine`） | 核心目标 1 | `src/computations` 单测覆盖 `Count` 全量与显式 `Incremental` 分支命中断言，以及 `StateMachine` 属性级状态转移与非法迁移拒绝/跳过。 |
| `REQ-06`（端到端业务闭环、原子回滚与坏真值自检） | 核心目标 1、2 | 根包端到端集成测试覆盖发帖/审单全链路、异常全回滚、派生直写拦截与坏真值敏感性自检日志；`bash scripts/ci.sh` 退出码 `0`。 |
| `REQ-07`（范围边界） | 范围 | 不实现 `Q-02`～`Q-07` 完整引擎功能，仅保留清晰类型、Trait 与钩子预留位；未实现方言/操作返回具名错误。 |

**完成定义**：验收契约 1 与验收契约 2 全部通过（0 失败、0 未知、0 警告、0 `.mbti` 漂移），全部 5 条风险（`R-01..R-05`）标为 `已退休`，全部 3 个里程碑（`M-01..M-03`）经独立验收者核验为 `已完成`。

## 3. 决定登记

- **D-01（多子包全模块 CI 门禁与规范后端配置）**：
  - 结论：在 `moon.mod` 增加 `preferred_target = "native"`；在含驱动依赖的子包（`src/driver`、`src/storage`、`src/runtime`、`src/computations` 与根包 `src`）的 `moon.pkg` 中设置 `supported_targets = "native+js"`；`src/core/moon.pkg` 不限制 `supported_targets` 以支持 `native`/`js`/`wasm-gc`；将 `scripts/ci.sh` 中的 `moon fmt --check`、`moon info`、`moon check --deny-warn --target native/js`、`moon test --target native/js` 修正为全模块执行（去掉单包 `./src` 参数），并补强 `.mbti` 与跨后端一致性门禁：① 用 `test -z "$(git status --porcelain -- 'src/*.mbti' 'src/**/*.mbti')"` 同时拦截已跟踪修改与未跟踪新建的 `.mbti` 文件；② 捕获 `JS_INFO_OUT=$(moon info --target js 2>&1)` 并在匹配 `has (diverging|requested) interfaces|^\+\+\+ |^--- ` 时以退出码 `1` 失败（克服单独 `moon info --target js` 在跨后端分歧时返回退出码 `0` 的行为）；同时保留 `./src/core` 的 `wasm-gc` 检查与测试。
  - 理由：立项实验证明 `./src` 参数会静默跳过所有子包，裸 `moon info --target js` 在跨后端分歧时仅打印 diff 而退出码为 `0`，且 `git diff --exit-code` 不拦截未跟踪新建 `.mbti`；补强后的门禁在正负对照中精准阻断未跟踪 `.mbti` 与 `native`/`js` 分歧。
  - 证据位置：[evidence/d0/moonbit_ffi_async_probe.log](file:///Users/camus/Work/fluxionlab/axiom/docs/axiom-vertical-spine/evidence/d0/moonbit_ffi_async_probe.log)、[evidence/d0/moon_info_preferred_backend.log](file:///Users/camus/Work/fluxionlab/axiom/docs/axiom-vertical-spine/evidence/d0/moon_info_preferred_backend.log)、[evidence/d1/b01_mbti_divergence_gate.log](file:///Users/camus/Work/fluxionlab/axiom/docs/axiom-vertical-spine/evidence/d1/b01_mbti_divergence_gate.log)。
  - 被否替代方案：在 `scripts/ci.sh` 中手工枚举每个子包路径，或仅执行裸 `moon info --target js` 与 `git diff --exit-code`（易漏新增子包、未跟踪 `.mbti` 与跨后端分歧）。
  - 错了的返工后果：子包测试、未提交 `.mbti` 或跨后端接口分歧被 CI 静默漏检，导致后续队列项合入断裂。

- **D-02（`src/core` 纯声明不可变值模型与无环命名引用）**：
  - 结论：`src/core` 全部声明类型采用不可变 `pub(all) struct` / `pub(all) enum`（前置 `#derive(Eq, Debug)`）与构造辅助函数；实体、关系、属性、事件源之间一律通过名称字符串（`String`）引用而非互相持有结构体指针，彻底杜绝 Perceus 引用环；绝不引入任何全局可变容器或单例注册表。完整预留 `Entity`（`identity: EntityIdentity?`、`retention: EntityRetention?`、`constraints: Array[UniqueConstraint]`、`filtered: FilteredEntitySpec?`、`merged: MergedEntitySpec?`）、`Property`（`PropertyKind` 含标量/JSON/自定义 `PropertyTypeDesc`、`default_value`、`computed_expr`、`computation: ComputationSpec?`）、`Relation`（`Cardinality::OneToOne`/`OneToMany`/`ManyToOne`/`ManyToMany`、`is_symmetric`、`is_target_reliance`、`properties`、`filtered: FilteredRelationSpec?`、`merged: MergedRelationSpec?`）、`RealDictionary`、`EventSource`、`BoolExp`（递归不可变值树）、`Interaction`（`Action`/`Payload`/`PayloadItem`/`ConditionSpec`/`DataSpec`/`AdmissionSnapshot`）、`RecordMutationSideEffectSpec`、以及覆盖 `Q-04` 全部 12 种同步算子与 `Q-06` 异步任务配置（`AsyncConfig`、`freshness_key_strategy`）的 `ComputationSpec` ADT；提供 `Schema::new(...) -> Schema raise SchemaError` 执行声明期基础校验（重名、悬空引用、冲突配置如同时声明 `filtered` 与 `merged`、计算属性声明默认值、非法标识符字符等快速失败）。
  - 理由：满足 `Q-01` 冻结下游声明契约的要求，确保 `Q-04`/`Q-05`/`Q-06` 并行 `worktree` 无需修改 `src/core/`；纯值与名称引用天然零环且 `wasm-gc` 兼容。
  - 证据位置：Task `REQ-01`、项目画像 §2.1/§3/§4、[evidence/d0/moonbit_ffi_async_probe.log](file:///Users/camus/Work/fluxionlab/axiom/docs/axiom-vertical-spine/evidence/d0/moonbit_ffi_async_probe.log)。
  - 被否替代方案：在 `Entity` 与 `Relation` 间直接嵌套彼此对象或使用 `Ref` 延迟回填（在 `--target native` Perceus 下制造内存泄漏环）。
  - 错了的返工后果：后续 `Q-02`～`Q-07` 全部需要修改 `src/core` 并引发跨 `worktree` 合并冲突。

- **D-03（`src/driver` 异步 Trait、结构化错误与双后端 SQLite 封装）**：
  - 结论：定义 `pub(all) enum SqlValue { Null; Int(Int64); Float(Double); Text(String); Bool(Bool); Bytes(Bytes) }`、`pub(all) struct SqlRow { columns: Array[String]; values: Array[SqlValue] }`、`pub(all) enum Dialect { Sqlite; Postgres }`、`pub(all) struct DriverCapability`、`pub(all) enum IsolationLevel { ReadCommitted; Serializable }`、`pub(all) suberror DriverError`（含 `ConnectionFailed`、`QueryFailed(sqlstate, message)`、`UniqueViolation(constraint, message)`、`RetryableConflict(sqlstate, message)`、`TransactionCapability(message)`、`Closed`、`Unsupported(String)`）；定义 `pub(open) trait TransactionConn`（`async query`、`async execute`、`async savepoint`、`async release_savepoint`、`async rollback_to_savepoint`）与 `pub(open) trait DatabaseDriver`（`dialect`、`capabilities`、`async query`、`async execute`、`async begin_transaction`、`async commit`、`async rollback`、`async close`）。`SqliteDriver` 在 `sqlite_native.mbt`（经 `sqlite_stub.c` 链接 `-lsqlite3`，UTF-8 `@utf8.encode`/`@utf8.decode` + `#borrow` + 每次调用后 `sqlite3_finalize`）与 `sqlite_js.mbt`（Node 26 `require("node:sqlite").DatabaseSync`，封装为同步桥接的异步 Trait 实现）暴露完全一致的公开签名与 `priv` 字段；提供统一 `async fn with_transaction` 辅助，确保回调抛错时必然执行 `ROLLBACK` 并原样重抛错误。
  - 理由：一套 `async fn` Trait 同时兼容 `Q-01` SQLite 与 `Q-02` PostgreSQL（JS `pg` Promise 经 `@js_async.Promise::wait` 挂接同一 Trait，零上层改动）。
  - 证据位置：[evidence/d0/moonbit_dual_backend_zero_warn.log](file:///Users/camus/Work/fluxionlab/axiom/docs/axiom-vertical-spine/evidence/d0/moonbit_dual_backend_zero_warn.log)。
  - 被否替代方案：使用同步 Trait 在 `Q-01` 实现 SQLite、待 `Q-02` 再改成异步（会导致 `storage`、`runtime`、`computations` 全部签名返工）。
  - 错了的返工后果：`Q-02` 接入 JS `pg` 时必须重写整个 `storage` 与 `runtime` 调用链。

- **D-04（`src/storage` 最小无环 `ERStorage`、参数化 SQL 编译与单写通道事件流）**：
  - 结论：`EntityToTableMap` 以不可变 `Map[String, EntityMapping]` 与 `Map[String, RelationMapping]` 表达物理映射（单实体表、基础 `n:1` 内联外键列 `fk_<sourceProperty>_id`、`n:n` 独立连接表 `rel_<relationName>`，零双向引用环）；标识符统一经 `quote_identifier(dialect, name)` 转义，所有字段值通过 `?`（SQLite）/ `$n`（预留 PG）参数绑定，禁止 SQL 字符串拼接用户输入。`MatchExp` 覆盖字段比较（`Eq`/`Ne`/`Gt`/`Gte`/`Lt`/`Lte`/`IsNull`/`IsNotNull`/`In`）、布尔组合（`And`/`Or`/`Not`）及一级关联过滤（`RelationMatch` 编译为 `EXISTS` 子查询）；`AttributeQuery` 支持 `All`（`["*"]`）、指定字段列表及一级关联嵌套水合。`ERStorage` 接收 `&DatabaseDriver`（或在活跃事务内复用 `&TransactionConn`），通过统一内部写路径执行 `create` / `find` / `find_one` / `update` / `delete`（支持逻辑 `id` 自动单调分配或显式提供），并在写操作内采集前后快照精确产出 `RecordMutationEvent`（`Create` / `Update` / `Delete`，附 `record_name`、`record_id`、`record`、`old_record`、`changed_keys`）。
  - 理由：结构清晰、无环、单写通道保证事件与物理落库不漂移，且为 `Q-03` 扩展完整关系合并矩阵、三值 `NULL` 模糊测试和 `FilteredEntity`/`MergedEntity` 留下干净的 AST 与映射入口。
  - 证据位置：Task `REQ-03`、项目画像 §2.1/§5.4。
  - 被否替代方案：把关联数据拼成 JSON 存在单列中规避外键/连接表（破坏关系型 `ERStorage` 架构，导致 `Q-03` 推倒重来）。
  - 错了的返工后果：`Q-03` 无法增量扩展 `EntityToTableMap` 与 `MatchExp` 编译器。

- **D-05（`src/runtime` 无环拓扑调度器、`ComputationHandle` 协议、扩展钩子与单事务 `Controller`）**：
  - 结论：
    - **协议与注册**：定义 `pub(all) enum IncrementalPlan { Incremental(Array[String], Bool); FullRecompute(String); Skip(String); Async(Json) }`（其中 `Incremental(dep_keys, needs_last_value)`）、`pub(all) enum ComputationOutput { Value(SqlValue); Skip; AsyncScheduled(Json); FullRecomputeFallback(String) }`、`pub(open) trait ComputationHandle`（提供 `id`、`target`、`kind`（`DataBased` / `EventBased`）、`data_dep_sources`、`event_dep_sources`、`async compute_full`、`plan_incremental`、`async compute_incremental`、`async apply_event`）及 `ComputationRegistry`（按 `ComputationSpec` 构造对应 `&ComputationHandle`）。
    - **无环依赖图**：`ComputationSourceMap` 以 `nodes: Array[ComputationNode]`、`node_index: Map[String, Int]`、`edges: Array[Array[Int]]`（Arena 整数下标 `NodeId(Int)`）表示依赖拓扑；装配期执行 Kahn 拓扑排序，检测任何环路即抛 `RuntimeError::CyclicComputationDependency(Array[String])`。
    - **扩展钩子与时钟**：定义 `pub(open) trait Clock { now_ms(Self) -> Int64 }`（提供 `SystemClock` 与 `ManualClock` 供测试注入）及 `pub(open) trait RuntimeHook`（预留 `on_setup`、`before_commit`、`after_commit`、`on_async_scheduled` 钩子）供 `Q-06`/`Q-07` 挂接。
    - **单事务 `Controller`**：`Controller::setup` 建业务表及系统事件表 `_InteractionEvent_`、初始化派生计算初值；`Controller::dispatch(interaction_name, ctx)` 在单个 `driver.with_transaction` 事务内按序执行：① 校验交互与 payload ② 执行全部 `Condition` 准入守卫（失败返回 `AdmissionDenied` 并回滚）③ 写入 `_InteractionEvent_` 与执行声明的交互事实动作并收集 `RecordMutationEvent` ④ 驱动 `Scheduler` 按拓扑序执行所有受影响 `EventBasedComputation` 与 `DataBasedComputation`（产生的派生变更事件继续沿拓扑向后传播）⑤ 任一步抛错均触发事务 `ROLLBACK`，数据库事实表、`_InteractionEvent_` 与派生列全部回到派发前快照。
  - 理由：严格对齐 `interaqt` 单向数据流与 `plan_incremental` 协议，无环 Arena 图满足 Perceus 约束，扩展钩子保证 `Q-04`/`Q-05`/`Q-06`/`Q-07` 零返工接入。
  - 证据位置：Task `REQ-04`、`/Users/camus/Work/interqat/interaqt/src/runtime/computations/README.md`。
  - 被否替代方案：在 `Controller` 内硬编码 `if Count ... else if StateMachine ...`（破坏可插拔契约，阻塞 `Q-04`/`Q-06` 独立目录开发）。
  - 错了的返工后果：`Q-04` 与 `Q-06` 并行 `worktree` 被迫修改 `src/runtime/` 导致合入冲突。

- **D-06（单向数据流与派生属性防外部直写护栏）**：
  - 结论：`Controller` 在构建时从 `Schema` 收集所有挂载了 `Computation` 的实体名与 `(entity_name, property_name)` 集合并下发为不可变 `DerivedFieldGuard`；所有外部面向用户的事实写入入口（`Controller::create_fact` / `update_fact` / `delete_fact` 以及 `Interaction` 动作执行器）统一经过该守卫检查——若写入负载包含任何派生属性或尝试直写派生实体，立即拒绝并抛出 `RuntimeError::DerivedFieldWriteForbidden(entity, field)`（且处于事务内时导致整笔事务回滚）；仅 `Scheduler` 持有的包内受控凭证（internal write path）允许写回派生列。
  - 理由：遵循「单写通道 / 唯一事实来源」原则，避免在多个地方零散判断导致护栏漏网。
  - 证据位置：Task 核心目标 1、`REQ-04`、`/Users/camus/Work/interqat/interaqt/AGENTS.md`。
  - 被否替代方案：仅靠文档约定用户不写派生列（无法满足「拒绝外部事实直写篡改」的可判定验收）。
  - 错了的返工后果：外部直写静默破坏派生不变量，核心目标 1 验收失败。

- **D-07（`src/computations` 首批代表性算子 `Count` 与 `StateMachine`）**：
  - 结论：
    - `Count`（支持 `Property` 级关联计数与 `Global` 级实体计数）：实现 `compute_full`（查询当前全部匹配记录数）与 `plan_incremental`（对主依赖的 `Create`/`Delete` 事件，在无复杂未知条件变更时显式返回 `Incremental([], true)`，在 `compute_incremental` 中严格基于 `last_value +/- 1` 计算新值并写回事务内存储，不回查全表；对无关记录/属性更新返回 `Skip`；对跨边界复杂更新返回 `FullRecompute`）。每次执行记录结构化 `ExecutionTrace`（`Incremental` / `FullRecompute` / `Skip` 计数）供测试显式断言增量路径确实被走通而非静默全量重刷。
    - `StateMachine`（`Property` 级状态转移）：持有 `states`、`initial_state`、`transfers`（每条含 `current`、`next`、`trigger` 事件模式匹配、`target_id_extractor`）；新记录创建时初始化为 `initial_state`；收到匹配事件时读取目标记录当前持久化状态，若存在 `(current, trigger)` 命中转移则推进到 `next`（支持 `compute_value` 或默认状态名）并写回事务内存储；当前状态或触发器不匹配时返回 `Skip`，确保非法状态跃迁不会静默生效。
  - 理由：直接覆盖数据驱动（含可观测 `plan_incremental` 增量分支）与事件驱动两大计算范式，构成 `Q-04` 全量算子的参考样板。
  - 证据位置：Task `REQ-05`、`/Users/camus/Work/interqat/interaqt/src/runtime/computations/Count.ts`、`StateMachine.ts`。
  - 被否替代方案：在 `Count::compute_incremental` 中重新 `SELECT COUNT(*)`（直接违反 Task 价值判断的降级红线）。
  - 错了的返工后果：核心目标 1 与 `REQ-05` 验收失败，且为 `Q-04` 树立错误范式。

- **D-08（根包 `src/` 角色定位）**：
  - 结论：在 `Q-01` 中根包 `src/` 仅保留最小必要版本导出并承载跨五子包的端到端业务闭环与原子回滚黑盒集成测试（`src/vertical_spine_e2e_test.mbt`），不提前膨胀为完整用户门面（留待 `Q-08`）。
  - 理由：保持改动面收敛，避免与后续子包演进反复变动根包 `.mbti`。
  - 证据位置：Task `REQ-06`/`REQ-07`、项目画像 §4。
  - 被否替代方案：在 `Q-01` 编写完整 Facade 重导出所有子包符号（在 `Q-02`～`Q-07` 演进中频繁返工）。
  - 错了的返工后果：根包 `.mbti` 频繁变动，拖慢后续迭代。

## 4. 风险清单

| 编号 | 状态 | 不确定的量 | 依赖它的决定 | 消除方式与分支 |
|---|---|---|---|---|
| `R-01` | 已退休 | MoonBit 1.0 原生 `async fn` Trait 对象、`async test`、`-lsqlite3` UTF-8 C-FFI 与 Node 26 `node:sqlite` 能否双后端零警告通过 | `D-03` | 立项期已通过真实最小实验验证（[evidence/d0/moonbit_ffi_async_probe.log](file:///Users/camus/Work/fluxionlab/axiom/docs/axiom-vertical-spine/evidence/d0/moonbit_ffi_async_probe.log)、[evidence/d0/moonbit_dual_backend_zero_warn.log](file:///Users/camus/Work/fluxionlab/axiom/docs/axiom-vertical-spine/evidence/d0/moonbit_dual_backend_zero_warn.log)），确认可行并确定 `#derive(Eq, Debug)`、`pub(all)` 与 `priv` 结构体字段规则。 |
| `R-02` | 已退休 | 多子包下 `scripts/ci.sh` 是否覆盖全部子包且能硬阻断未跟踪 `.mbti` 与 `native`/`js` 接口分歧 | `D-01` | 立项期实验发现 `./src` 参数跳过子包且裸 `moon info --target js` 在分歧时退出码为 `0`；已验证 `preferred_target = "native"` + `supported_targets = "native+js"` + `git status --porcelain` 检查 + 捕获 `moon info --target js` 分歧输出非零退出在正负对照（未跟踪 `.mbti`、零分歧通过、JS 泄露分歧退出 `1`）中全部成立（[evidence/d0/moon_info_preferred_backend.log](file:///Users/camus/Work/fluxionlab/axiom/docs/axiom-vertical-spine/evidence/d0/moon_info_preferred_backend.log)、[evidence/d1/b01_mbti_divergence_gate.log](file:///Users/camus/Work/fluxionlab/axiom/docs/axiom-vertical-spine/evidence/d1/b01_mbti_divergence_gate.log)）。 |
| `R-03` | 已退休 | SQLite `native`（`-lsqlite3`）与 `js`（Node 26 `node:sqlite`）在 `Int64` 边界值、`NULL`、`Bytes`、唯一冲突错误码与 `SAVEPOINT` 行为上的细微差异 | `D-03` | Cycle 2（`M-01 Step 1.2`，commit `c3cb4c2`）已在双后端共享 `async test` 套件与干净克隆独立复验中验证全类型（含 `Int64::MAX_VALUE`/`MIN_VALUE`、超 53-bit、`2^32`/`-1`、`NULL`、空与二进制 `Bytes`、UTF-8）、`UniqueViolation`/`NotNullViolation`/`ForeignKeyViolation` 分类与字段取值、`with_transaction` 自动回滚、`SAVEPOINT` 部分回滚及文件型数据库持久化完全一致；`sqlite_js.mbt` 已启用 `setReadBigInts(true)` + 32-bit 高低位无损编解码。 |
| `R-04` | 已退休 | `src/core` 与 `src/runtime` 预留协议是否足以支撑 `Q-04`/`Q-05`/`Q-06`/`Q-07` 无冲突扩展 | `D-02`, `D-05` | Cycle 4–5（`M-02 Step 2.2`，commit `09125bc` → `ab299b2`）经双后端共享测试与干净克隆独立对抗性审查验证：全部 12 类同步/异步算子声明、`ComputationRegistry` 工厂注册、`plan_incremental` 四分支（含 mock `Async` 分支）、`ComputationOutput`（含 `Mutations` 供 `Entity`/`Relation` 作用域计算回传事件与触发下游 Phase A 初始化及内联外键关系 `extra_source_keys` 路由）、`RuntimeHook` 生命周期、`ManualClock`/`SystemClock` 及 `DerivedFieldGuard`（含派生实体/关系/属性与 `OneToOne`/`ManyToOne`/`OneToMany` 内联外键）均已闭合且 `.mbti` 跨后端零分歧。 |
| `R-05` | 已退休 | `Count` 增量更新在连续增删、边界回退与事务回滚交错时是否可能与底层存储状态漂移 | `D-07` | Cycle 6–8（`M-03 Step 3.1/3.2`，commits `77aa383` → `439ed55`）经双后端共享测试与干净克隆独立对抗性审查验证：全部全局/属性级 `Count` 增量更新严格以同一数据库事务内的持久化记录值为基准（零进程内存缓存），在多步发帖/改绑/审单/点赞/打标/删帖归零、三类异常回滚后的连续增量派发、单事务批量增删（+2/-1）与失败回滚交错、以及文件型 SQLite 关闭重开并新建 `Controller` 实例后继续增量派发等场景下，均稳定命中 `Incremental`（`full_recompute_count` 零增长）且与独立 `CountHandle::compute_full` 及底层真实记录数 100% 等价；独立坏真值绕过 `plan_incremental` 增量分支在 `native`/`js` 双后端均立即变红（退出码 `2`）。 |

## 5. 验收契约

### 契约 1（对应核心目标 1：端到端单向数据流与事务原子闭环）

- **人口的权威来源**：`Q-01` 要求的 6 个核心契约测试套件（结构性映射到仓库包测试文件）：`src/core` 声明与校验套件、`src/driver` SQLite 双后端事务/SAVEPOINT 套件、`src/storage` ERStorage 关系/查询/事件套件、`src/runtime` 调度/回滚/防直写套件、`src/computations` `Count` 增量与 `StateMachine` 套件、`src/` 端到端多步业务闭环与原子回滚套件；每套件在 `--target native` 与 `--target js` 均须运行（`src/core` 另加 `--target wasm-gc`）。
- **信任基**：MoonBit 1.0 编译器与测试运行器（`moon check`/`moon test`）、macOS 系统 `libsqlite3`、Node 26 内置 `node:sqlite`、仓库既有 `scripts/ci.sh` 基础设施（含 `ensure-deps.sh`）。
- **未知即失败**：任一必需套件缺失、测试数为 0、或仅在单一后端（`native` 或 `js` 之一）运行均判失败；增量分支断言不得缺失或以全量查询冒充。
- **残余容忍**（抄录自 Task「价值判断」）：核心语义不变量（端到端单向数据流、派生属性拒绝外部直写、单事务原子回滚、`Count` 增量与全量重算等价、`StateMachine` 状态转移约束、SQLite `native`/`js` 双后端等价）残余缺陷容忍度为 **0**。
- **资格化方式**：每个核心不变量测试（事务原子回滚、`Count` 增量路径断言、派生属性直写拦截、`StateMachine` 非法迁移拒绝）在 `M-03` 完成至少一次坏真值敏感性自检（临时注入故障逻辑确认测试套件立即变红，还原后全绿，证据存入 `evidence/`）。
- **立项切片实测（commit `6f82476`）**：
  - 清单位置：[evidence/d0/baseline_ci.log](file:///Users/camus/Work/fluxionlab/axiom/docs/axiom-vertical-spine/evidence/d0/baseline_ci.log)。
  - 计数：通过 `0/6`（仅根包占位测试通过 1 个用例），失败/缺失 `6/6`，未知 `0`。
  - 实测单位成本：基线 `bash scripts/ci.sh` 墙钟 `0.23s`（单包 1 测试）；立项实验 2 包多目标构建与测试（含 C-FFI SQLite 编译链接）耗时约 `2.5s`（`[evidence/d0/moonbit_dual_backend_zero_warn.log]`），据此估算 6 个子包完整 `ci.sh` 运行耗时约 `8–15s`。

### 契约 2（对应核心目标 2：跨目标零警告、无环内存安全与下游公共契约冻结）

- **人口的权威来源**：仓库 `src/` 下通过 `find src -name moon.pkg` 结构化发现的全部 MoonBit 包，外加 `Q-01` 必需的 5 个子包集合（`src/core`、`src/driver`、`src/storage`、`src/runtime`、`src/computations`）。可执行权威判定器位于 [reference/check_architecture.mjs](file:///Users/camus/Work/fluxionlab/axiom/docs/axiom-vertical-spine/reference/check_architecture.mjs)（检查 DAG 依赖、`src/driver` 外任意语言 `extern` 与 `#external`、`src/core` 禁止 `=`/`:` 形式 `supported_targets`、顶层单/多行可变状态与 `Map`/`Array`/`Ref` 静态注册表、`src/core` 禁止 `mut` 字段与 `Ref`、跨包结构体图 Perceus 可变引用环与 `storage`/`runtime` `Ref[Struct]` 字段、`.mbti` 存在性），并与补强后的全量 `bash scripts/ci.sh`（`moon fmt --check`、`moon info` + `git status --porcelain` 零未跟踪/修改 `.mbti`、捕获 `moon info --target js` 输出零跨后端分歧、`moon check --deny-warn` 双后端与 `src/core` `wasm-gc`）联合判定。
- **信任基**：Node 26 运行时、`moon` CLI 工具链（`fmt`/`info`/`check`/`test`）与 `git status` 退出码/输出语义。
- **未知即失败**：`check_architecture.mjs` 对不在 `docs/agent-project-profile.md` §4 权威 DAG 表中的任何新建包归类为 `UNKNOWN_PKG` 并以非零退出码失败；缺少 `pkg.generated.mbti` 或生产 `.mbt` 文件均判失败。
- **残余容忍**（抄录自 Task「价值判断」）：严格 DAG 依赖、零全局可变静态注册表、无 Perceus 引用环、零 `src/driver` 外 FFI、`moon check --deny-warn` 编译警告、`.mbti` 漂移的残余容忍度均为 **0**。
- **资格化方式**：立项期已完成 1 组正向对照（6 个合规包合成树，含不可变 `BoolExp` 与 Arena ID 图，退出码 `0`）与 7 组负向对照（覆盖顶层 `Map`/`Array`/多行 `Ref` 注册表、`src/core` `mut` 字段、`src/runtime` 双向可变结构体环、`src/storage` `Ref[Struct]`、`src/core/moon.pkg` `options(supported_targets: ...)`、`extern "c"`/`"wasm-gc"`/`#external`、DAG 违例与未知包 `src/rogue`，均退出码 `1` 并精准归因），以及 CI `.mbti` 门禁 3 组正负对照，证据见 [evidence/d1/b02_arch_checker_controls.log](file:///Users/camus/Work/fluxionlab/axiom/docs/axiom-vertical-spine/evidence/d1/b02_arch_checker_controls.log) 与 [evidence/d1/b01_mbti_divergence_gate.log](file:///Users/camus/Work/fluxionlab/axiom/docs/axiom-vertical-spine/evidence/d1/b01_mbti_divergence_gate.log)。
- **立项切片实测（commit `6f82476`）**：
  - 清单位置：[evidence/d1/b02_arch_checker_controls.log](file:///Users/camus/Work/fluxionlab/axiom/docs/axiom-vertical-spine/evidence/d1/b02_arch_checker_controls.log)。
  - 计数：发现 `1` 个包（`src`），通过 `1`，失败 `5`（缺少 `src/core`、`src/driver`、`src/storage`、`src/runtime`、`src/computations`），未知 `0`。
  - 实测单位成本：升级后 `check_architecture.mjs` 检查 6 个合成包中位耗时 `1.41 ms`（`1.37–1.63 ms`）。

## 6. 圈计划

### M-01：多目标门禁修正、纯声明 `src/core`、双后端 SQLite 驱动与最小竖切贯通

- **可观察结果**：`scripts/ci.sh` 全模块覆盖生效；`src/core` 纯无 FFI 且完整预留下游声明通过三目标；`src/driver` 双后端 SQLite 异步驱动完整通过参数化/UTF-8/事务/`SAVEPOINT` 测试；`src/storage`、`src/runtime`、`src/computations` 最小竖切骨架就位并跑通首个单实体建表→`Controller.dispatch` 写入/回滚端到端冒烟测试；`check_architecture.mjs` 首次在真实仓库 6 个包上返回 `0` 失败、`0` 未知。
- **覆盖的 Task 要求**：`REQ-01`（完整）、`REQ-02`（完整）、`REQ-03`/`REQ-04`/`REQ-05`（最小竖切骨架）、`REQ-07`。
- **前置里程碑**：无（首个竖切里程碑）。
- **验收命令**：
  ```bash
  node docs/axiom-vertical-spine/reference/check_architecture.mjs .
  bash scripts/ci.sh
  ```
- **退休的风险**：`R-03`（SQLite 双后端类型与 `SAVEPOINT` 差异）。
- **进度量**：`spine-contracts-passing(up)`（当前通过的必需契约套件数，目标 `6/6`，M-01 结束预期达到 `2/6` 完整 + 竖切冒烟绿灯）。
- **估算圈数及依据**：预计 `2` 圈（Step 1.1 + Step 1.2；首次建包与 C-FFI 联调，每步 1 圈）。
- **量反映不了的完成条件**：`scripts/ci.sh` 已修复全模块子包发现且验证引入子包编译错误时会阻断 CI；`src/core` 预留字段逐项覆盖 `Q-02`～`Q-07`（含 `EntityIdentity`、`EntityRetention`、`UniqueConstraint`、`Filtered`/`Merged`、12 类同步/异步 `ComputationSpec`）。
- **初始步划分**：
  - **Step 1.1**：更新 `moon.mod`（`preferred_target = "native"`）与 `scripts/ci.sh`（全模块 `fmt`/`info`/`check`/`test` + `git status --porcelain` 零未跟踪/修改 `.mbti` 门禁 + 捕获 `moon info --target js` 输出零跨后端分歧非零退出门禁）；实现完整纯无 FFI 的 `src/core/` 全部不可变声明类型与 `Schema` 校验及三目标（`native`/`js`/`wasm-gc`）单测，生成 `src/core/pkg.generated.mbti`。
  - **Step 1.2**：实现完整 `src/driver/`（`DatabaseDriver` / `TransactionConn` 异步 Trait、`SqlValue`/`SqlRow`/`Dialect`/`DriverCapability`/`DriverError`、`native` `-lsqlite3` C stub + `js` `node:sqlite` 双后端实现与全类型/`SAVEPOINT`/回滚测试），并建立 `src/storage`、`src/runtime`、`src/computations` 最小可运行竖切骨架与首个单实体事务写入/回滚贯通测试，使 `check_architecture.mjs` 与 `bash scripts/ci.sh` 全绿。

### M-02：`ERStorage` 关系查询水合与完整 `Controller`/无环拓扑 `Scheduler`

- **可观察结果**：`src/storage` 完整支持单实体、`n:1` 内联外键、`n:n` 连接表、核心 `MatchExp`（含一级关联 `EXISTS` 过滤）、树状 `AttributeQuery` 关联水合、参数化 SQL 编译与完整前后快照 `RecordMutationEvent`；`src/runtime` 完整实现 `ComputationHandle` 插件注册协议（含 `plan_incremental` 四分支与 `EventBasedComputation`）、无环 ID 图 `ComputationSourceMap` + Kahn 拓扑排序与环路检测、可注入 `Clock`、生命周期扩展钩子（用 mock 异步句柄与 mock 钩子验证）、`Controller.dispatch` 完整准入→动作→事件→拓扑计算→异常全回滚边界，以及派生属性防外部直写统一守卫。
- **覆盖的 Task 要求**：`REQ-03`（完整）、`REQ-04`（完整）。
- **前置里程碑**：`M-01`。
- **验收命令**：
  ```bash
  node docs/axiom-vertical-spine/reference/check_architecture.mjs .
  bash scripts/ci.sh
  ```
- **退休的风险**：`R-04`（下游 `Q-04`/`Q-05`/`Q-06`/`Q-07` 扩展协议完备性）。
- **进度量**：`spine-contracts-passing(up)`（M-02 结束预期达到 `4/6`）。
- **估算圈数及依据**：预计 `2` 圈（Step 2.1 + Step 2.2）。
- **量反映不了的完成条件**：`EntityToTableMap` 与 `ComputationSourceMap` 均无任何双向引用环；SQL 编译 100% 参数化绑定且标识符转义；mock 异步计算与 mock 生命周期钩子测试通过。
- **初始步划分**：
  - **Step 2.1**：补齐 `src/storage/`（`EntityToTableMap` 支持 `n:1` 内联外键与 `n:n` 连接表、`DBSetup`、完整核心 `MatchExp` 与一级关联过滤、树状 `AttributeQuery` 关联水合、`create`/`find`/`find_one`/`update`/`delete` 与精确前后快照 `RecordMutationEvent`）及双后端测试。
  - **Step 2.2**：补齐 `src/runtime/`（`ComputationHandle` / `ComputationRegistry`、`plan_incremental` 四分支调度、无环 ID 图 `ComputationSourceMap` 与环检测、可注入 `Clock`、`RuntimeHook`、`Controller.setup`/`dispatch` 单事务全链路与 `DerivedFieldGuard` 派生直写拒绝护栏）及双后端测试（含 mock 异步句柄与钩子可扩展性测试）。

### M-03：代表性算子 `Count`/`StateMachine`、多步端到端业务闭环与契约冻结

- **可观察结果**：`src/computations` 落地 `Count`（支持全量与可观测 `plan_incremental` 增删增量更新路径，断言命中 `Incremental` 分支且与全量重算等价）与 `StateMachine`（属性级状态转移、当前状态校验、事件模式匹配与目标定位）；根包 `src/` 端到端多步业务闭环与原子回滚集成测试全绿；完成核心契约坏真值敏感性自检并留证；所有子包 `.mbti` 公共契约冻结，全量 `check_architecture.mjs` 与 `bash scripts/ci.sh` 退出码 `0`。
- **覆盖的 Task 要求**：`REQ-05`（完整）、`REQ-06`（完整）、全任务核心目标 1 与核心目标 2。
- **前置里程碑**：`M-02`。
- **验收命令**：
  ```bash
  node docs/axiom-vertical-spine/reference/check_architecture.mjs .
  bash scripts/ci.sh
  ```
- **退休的风险**：`R-05`（`Count` 增量与全量在多步操作及事务回滚下的等价性）。
- **进度量**：`spine-contracts-passing(up)`（M-03 结束达到 `6/6`）。
- **估算圈数及依据**：预计 `2` 圈（Step 3.1 + Step 3.2）。
- **量反映不了的完成条件**：坏真值敏感性自检覆盖（1）禁用事务回滚（2）绕过 `Count` `Incremental` 分支（3）放行派生属性直写，三项注入均触发测试变红且还原后全绿；证据完整存档于 `docs/axiom-vertical-spine/evidence/`。
- **初始步划分**：
  - **Step 3.1**：在 `src/computations/` 实现 `Count`（全局与属性级，含 `plan_incremental` 增量更新与执行路径统计）和 `StateMachine`（属性级状态转移与非法迁移防护），提供统一注册入口与双后端单测。
  - **Step 3.2**：在根包 `src/` 编写端到端多步业务闭环与原子回滚集成测试（如用户发帖/点赞/审单触发 `StateMachine` 流转与关联 `Count` 自动增减；准入拒绝、动作抛错、计算失败时事实表/事件表/派生计数全回滚至派发前快照；外部直写派生属性被拒绝），执行坏真值敏感性自检并归档输出，更新冻结全部 `.mbti` 并通过全量 `check_architecture.mjs` 与 `bash scripts/ci.sh`。

## 7. 估算与硬预算

- **预计总圈数 `C = 6`**（依据：3 个里程碑 × 2 步/里程碑；当前为仓库首项队列任务，尚无前序任务终止总结的实测单位成本，以下为明确标明的初始假设，将在 M-01 验收后对照实测校准）：
  - 假设单步工作者活动墙钟：`8–15 min`。
  - 假设单圈独立验收活动墙钟：`3–5 min`（含 `/tmp` 干净克隆、`ensure-deps.sh`、`check_architecture.mjs` 与全量 `scripts/ci.sh`）。
  - 假设运行期复评频率：`0–1` 次。
- **下一次核对点**：`M-01`（`cycle = 2`）验收完成时核对实际每步墙钟与 CI 耗时。
- **硬预算（与估算分离，不可上调）**：
  - 付费外部 API 调用上限：`0`（来源：Task「价值判断」），当前已用：`0`。
  - 用户未设置墙钟时间或圈数硬上限。
