```text
status: 立项中
design-round: 1/3
cycle: 0/8
current-milestone: M-01
milestones: 0/3
risks: 3/6
progress: q03-contract-cells-passing(up): 0
reentries: 0
next-step: 待评审
```

# 设计文档：axiom-erstorage-views-and-fuzz（ERStorage 完整关系矩阵、三值逻辑、视图级联与三大存储模糊防线）

## 1. 背景与基线

- **Git 基线**：`4a46385`（`main`，干净工作树；前序 `Q-01` `axiom-vertical-spine` 与 `Q-02` `axiom-pg-and-transactions` 均已合入 `main` 并标为 `已修复`）。
- **既有门禁实测基线**（证据：`docs/axiom-erstorage-views-and-fuzz/evidence/d0/baseline_ci.log`）：
  - `bash scripts/ci.sh` 退出码 `0`：`wasm-gc 7/7`、`native 63/63`、`js 63/63`，0 警告，6 包 `.mbti` 零漂移。
  - `node docs/axiom-erstorage-views-and-fuzz/reference/check_q03_gates.mjs .` 退出码 `0`：`passed=7`（6 个子包 + `pg:isolation`），`failed=0`，`unknown=0`，中位包检查耗时 `7.62 ms`，PG 隔离检查 `45.90 ms`，`orphanDbsForWorktree=[]`。
  - `node docs/axiom-erstorage-views-and-fuzz/reference/check_q03_contracts.mjs . --contract all` 基线切片：`0/18` 契约单元通过，`native 63/63 (1298.53 ms)`、`js 63/63 (914.40 ms)`，`unknownCount=0`，`gatesExit=0`。
- **源码现状核实**：
  1. `src/storage/table_map.mbt` 尚未记录 `is_target_reliance`，跳过所有 `FilteredEntity`/`FilteredRelation`/`MergedEntity`/`MergedRelation`，且对 `InlineForeignKey` 关系忽略 `rel.properties`。
  2. `src/storage/er_storage.mbt` 尚无多跳 `is_target_reliance` 级联删除、无 `update_relation_in_tx`、无嵌套关联写入/改绑；对称自关系未防 `(B, A)` 反向重复边且 `find_relations` 未双向查询。
  3. `src/storage/sql_compiler.mbt` 与 `src/storage/types.mbt` 缺少 `NotIn`、`Like`/`NotLike`/`Contains`/`StartsWith`/`EndsWith`、`Between`、列引用比较、`Modifier`（`offset` + 多列 `order_by` + `NULLS` 排序）、多级嵌套 `AttributeQuery` 与 per-instance 自定义 `PropertyType` 编解码；且 `In` 在含 `Null` 列表时错误生成 `OR col IS NULL`，偏离 SQL 三值逻辑。
  4. `src/driver/sqlite_native.mbt` / `sqlite_js.mbt` 未启用 `PRAGMA case_sensitive_like = ON`，且 `pg_getenv` 尚未对上层公开为 `get_env`。
  5. 下游 `Q-04`/`Q-05`/`Q-06` 并行 `worktree` 冻结接口缺口已核实三处：`src/core/errors.mbt` 的 `is_valid_identifier` 拒绝冒号 `:`（会阻断 `Q-05` 的 `<activityName>:<interactionName>`）；`src/runtime/scheduler.mbt` 对 `Relation` 挂载的 `Property` 计算仅查 `table_map.entities`；`src/runtime/controller.mbt` 尚无显式时间推进重算入口供 `Q-04` `RealTime` 使用。

## 2. 目标与完成定义

| Task 目标 / 要求 | 承重关系 | 确立方式（唯一权威判定器与契约单元） |
|---|---|---|
| **核心目标 1**（关系矩阵、三值 `NULL`、分页水合与自定义 `PropertyType`） | 核心目标 | 契约 1（`Q03-C1-R1, R2, Q1, Q2, Q3, P1`）在 SQLite & 真实 PG × `native` & `js` 全绿 |
| **核心目标 2**（`Filtered*` 差分级联、`Merged*` 合并视图与下游冻结） | 核心目标 | 契约 2（`Q03-C2-F1, F2, F3, M1, M2, D1`）在 SQLite & 真实 PG × `native` & `js` 全绿 + `src/core` `wasm-gc` 全绿 |
| **核心目标 3**（三大存储模糊测试防线与坏真值判别力） | 核心目标 | 契约 3（`Q03-C3-Z1..Z6`）默认 40 种子常驻 CI 双后端全绿 + 坏真值注入全变红 + `AXIOM_FUZZ_SEEDS=150` 验收零失败 |
| `REQ-01`（完整关系矩阵、附加属性、对称防重、多跳 reliance 级联、fail-fast） | 承重：核心目标 1 | `Q03-C1-R1`、`Q03-C1-R2` |
| `REQ-02`（完整 `MatchExp`、Kleene 三值 `NULL`、多跳嵌套 `exist`） | 承重：核心目标 1 | `Q03-C1-Q1`、`Q03-C1-Q2` |
| `REQ-03`（多级 Perceus 无环 `AttributeQuery` 与 `Modifier` 跨方言分页排序） | 承重：核心目标 1 | `Q03-C1-Q3` + `check_q03_gates.mjs`（零 `PERCEUS_MUTABLE_CYCLE`） |
| `REQ-04`（per-instance 自定义 `PropertyType` 编解码与显式匹配算子） | 承重：核心目标 1 | `Q03-C1-P1` + `check_q03_gates.mjs`（零 `GLOBAL_MUTABLE_REGISTRY`） |
| `REQ-05`（`FilteredEntity`/`FilteredRelation` 无状态差分与下游 `Computation` 级联） | 承重：核心目标 2 | `Q03-C2-F1`、`Q03-C2-F2`、`Q03-C2-F3` |
| `REQ-06`（`MergedEntity`/`MergedRelation` STI、`__type`、冲突校验与 4 类写路径回归） | 承重：核心目标 2 | `Q03-C2-M1`、`Q03-C2-M2` |
| `REQ-07`（`match_semantics_fuzz` 与坏真值验证） | 承重：核心目标 3 | `Q03-C3-Z1`、`Q03-C3-Z2` |
| `REQ-08`（`write_path_structural_fuzz` 与坏真值验证） | 承重：核心目标 3 | `Q03-C3-Z3`、`Q03-C3-Z4` |
| `REQ-09`（`driver_differential_fuzz` 与坏真值验证） | 承重：核心目标 3 | `Q03-C3-Z5`、`Q03-C3-Z6` |
| `REQ-10`（下游 `Q-04`/`Q-05`/`Q-06` 公共接口完备冻结） | 承重：核心目标 2 | `Q03-C2-D1` + `moon info --target native/js` 零 `.mbti` 分歧 |
| `REQ-11`（全量 CI、架构门禁、隔离库零残留与 150 种子验收） | 承重：核心目标 1、2、3 | `bash scripts/ci.sh` + `check_q03_gates.mjs` + `check_q03_contracts.mjs --fuzz-seeds 150` |

- **完成定义**：全部 3 份核心目标契约（`18/18` 单元，`unknownCount = 0`）通过，全部 6 条风险（`R-01..R-06`）标为 `已退休`，全部 3 个里程碑（`M-01..M-03`）经独立验收者在干净克隆上复验为 `已完成`，`bash scripts/ci.sh` 与 `AXIOM_FUZZ_SEEDS=150` 扩展种子压测在 `native` 与 `js` 下零失败且 `axiom_test_*` 孤儿库为 `0`。

## 3. 决定登记

- **`D-01`（关系物理布局矩阵、附加属性更新、对称防重与迭代式多跳 Reliance 级联）**
  - **结论**：
    1. `RelationMapping` 新增 `is_target_reliance : Bool`。物理布局规则：无附加属性的 `OneToOne` / `ManyToOne` / `OneToMany` 采用 `InlineForeignKey`（`1:1` 建唯一索引、`1:n`/`n:1` 建外键索引）；`ManyToMany` 以及**任何声明了 `properties`（关系附加属性）的关系**采用 `JoinTable`（`rel_<relationName>`）存储附加属性列，并按基数在排他侧建唯一索引（`1:1` 对 `source_id` 与 `target_id` 各建唯一索引；`n:1` 对 `source_id` 建唯一索引；`1:n` 对 `target_id` 建唯一索引）。
    2. 新增 `ERStorage::update_relation_in_tx` / `update_relation`（按 `relation_name` + `MatchExp` 或 `link_id` 更新关系附加属性并产出 `Update` 事件，兼容 `Relation` 挂载的 `Property` 计算写回）与 `ERStorage::find_relation_by_id_in_tx`；新增 `ERStorage::create_with_relations_in_tx` / `update_with_relations_in_tx` 支持嵌套创建、按 ID 绑定/改绑（排他侧自动解绑旧边再绑定新边）与解绑 `Null`，保留既有 `create_in_tx`/`update_in_tx` 向后兼容且对未知字段/未知关系名立即抛出 `UnknownProperty`/`UnknownRelation`。
    3. 自对称关系（`is_symmetric = true`）：创建时对 `(source_id, target_id)` 双向查重（阻止 `(B, A)` 重复边）；`find_relations`、`delete_relation`、`RelationMatch` 与 `hydrate_relation` 双向等价工作。
    4. 多跳 `is_target_reliance` 级联删除：在 `delete_in_tx` 中采用**显式迭代工作队列 + `visited : Map[String, Bool]`**（非原生深递归），先收集/删除所有从属子记录及其关联，天然保证互 reliance 环安全终止且 `>= 300` 深度链零栈溢出。
  - **理由**：将带附加属性的 `1:1`/`1:n`/`n:1` 统一走带排他唯一索引的 `JoinTable`，避免在宿主实体表上拼接易冲突的动态前缀列，同时与 `Entity.identity` 不共表不变式完全兼容；迭代队列消除原生栈深度上限。
  - **证据位置**：`src/storage/table_map.mbt`、`src/storage/er_storage.mbt`、`interaqt/tests/storage/cascadeDeletionBoundaries.spec.ts`。
  - **被否替代方案**：在宿主实体表合表内联全部 `1:1` 实体与关系属性（会引入复杂的行迁移 `flashOut` 与 `Entity.identity` 冲突面，且增加 Perceus/SQL 状态复杂度）。
  - **若错了的返工后果**：影响 `M-01..M-03` 全部关系写路径、事件流与 `write_path_structural_fuzz` 预言机。

- **`D-02`（完整 `MatchExp`、Kleene 三值 `NULL` 逻辑、跨方言 `LIKE` 与 `Modifier` / 多级 Arena `AttributeQuery`）**
  - **结论**：
    1. `src/driver/sqlite_native.mbt` 与 `src/driver/sqlite_js.mbt` 在打开 SQLite 连接时默认执行 `PRAGMA case_sensitive_like = ON;`（使 SQLite `LIKE ... ESCAPE '\'` 与 PostgreSQL 严格大小写一致），并暴露 `pub fn get_env(name : String) -> String?`（复用已有 `pg_getenv`，零新增 FFI）。
    2. `MatchExp` 补齐 `NotIn`、`Like`、`NotLike`、`Contains`、`StartsWith`、`EndsWith`、`Between`、`FieldRef(String, FieldRefOp, String)`、`RelationLinkMatch(String, MatchExp, MatchExp)` 与 `CustomOp(String, String, @driver.SqlValue)`。
    3. 严格 Kleene 三值 `NULL` 编译：修正 `In(col, vals)` 对含 `Null` 列表的编译为标准 SQL `col IN ($1, ..., NULL)`（废弃错误的 `OR col IS NULL`）；`In(col, []) -> 1 = 0`、`NotIn(col, []) -> 1 = 1`；`Between` 拒绝 `Null` 边界（`InvalidQuery`）；`Contains`/`StartsWith`/`EndsWith` 转义 `%`/`_`/`\` 并附 `ESCAPE '\'`；点路径原子（如 `dept.region`）自动拆解关系段编译为三值一致的 `LEFT JOIN`/相关子查询语义，确保根查询零重复 ID。
    4. 新增 `Modifier { order_by : Array[OrderBy], limit : Int32?, offset : Int32? }`，每条 `OrderBy` 显式输出 `NULLS LAST`（`Asc` 默认）或 `NULLS FIRST`（`Desc` 默认）并追加 `"t0"."id" ASC` 确定性决胜键；`find` / `find_in_tx` 保留 `limit~` 兼容并新增 `modifier~ : Modifier? = None`。
    5. 多级 `AttributeQuery` 保持 Perceus 零可变环：`RelationQuery` 新增 `relations~ : Array[RelationQuery] = []` 与 `modifier~ : Modifier? = None`；`RelatedRecord` 保留 `fields` 兼容并新增 Arena 树结构 `nested_nodes : Array[HydratedNode]` 与 `nested_links : Map[String, HydratedNodeLinks]`（`One(Int32?) | Many(Array[Int32])`）及读取器 `get_nested_one` / `get_nested_many`。
  - **理由**：`R-01` 实测证明 14 组三值 `NULL`、`ORDER BY ... NULLS LAST/FIRST` 与 `PRAGMA case_sensitive_like = ON` 查询在 SQLite（系统 + Node 26）与 PG 18.4 上 100% 逐行一致；`R-02` 实测证明 Arena 表达零 `PERCEUS_MUTABLE_CYCLE`。
  - **证据位置**：`docs/axiom-erstorage-views-and-fuzz/evidence/d0/r01_dialect_3vl_order_like_probe.log`、`check_q03_gates_controls.log`（N4 vs P2）。
  - **被否替代方案**：直接把 `HydratedRelation` 改为递归持有 `Record`（已由 N4 证明触发 `PERCEUS_MUTABLE_CYCLE`）；不启用 `case_sensitive_like` 而在测试中跳过 `LIKE` 差分（违反价值判断零降级原则）。
  - **若错了的返工后果**：导致 `match_semantics_fuzz` 与 `driver_differential_fuzz` 大面积跨方言分歧或原生 Perceus 泄漏。

- **`D-03`（per-instance 自定义 `PropertyTypeRegistry` 编解码与匹配算子扩展）**
  - **结论**：在 `src/storage/` 定义 `PropertyTypeCodec`（`type_name`、`to_db`、`from_db`、`match_ops`）与不可变/per-instance `PropertyTypeRegistry`，经 `ERStorage::new(schema, dialect, property_types~)` 显式注入（零全局可变容器）。注册期校验半接入编解码器（仅提供 `to_db` 或仅提供 `from_db` 立即抛 `StorageError::InvalidRecord`）；写路径统一调用 `to_db`，读路径与事件快照统一调用 `from_db`；对自定义属性列的 `MatchExp` 仅放行已注册的参数化 `match_ops`（经 `CustomOp` 或映射到 `match_ops` 的算子名），未注册算子在编译期立即抛 `StorageError::InvalidQuery`。
  - **理由**：对齐 `interaqt/src/storage/propertyTypeStorage.ts` 语义，同时严格遵守 `AGENTS.md` 无全局可变注册表红线。
  - **证据位置**：`interaqt/src/storage/propertyTypeStorage.ts`、`src/core/property.mbt`。
  - **被否替代方案**：使用模块顶层 `let registry : Map[...]` 全局注册（违反架构红线且会被 `check_q03_gates.mjs` `GLOBAL_MUTABLE_REGISTRY` 拦截）。
  - **若错了的返工后果**：阻断 `Q-07` 自定义属性类型迁移与 `check_q03_gates.mjs`。

- **`D-04`（`FilteredEntity` 与 `FilteredRelation` 无状态 SQL 谓词重写与双快照成员差分级联）**
  - **结论**：
    1. `EntityToTableMap::from_schema` 编译所有 `FilteredEntity` 与 `FilteredRelation` 为 `ViewMapping`（沿 base 链递归合并 `resolved_match_exp`，解析 `resolved_base_name` 并构建按物理 base 实体/关系名索引的跨实体依赖表，覆盖直接属性依赖、多跳关联属性依赖与沿途关系边依赖）。
    2. 查询侧：`find` / `find_relations` / `RelationMatch` / `hydrate_relation`（含经 `FilteredRelation` 属性名读取与在 `x:1` 下级嵌套读取）统一合并 `resolved_match_exp` 到单一 SQL 真相源，严禁在内存中维护第二套谓词求值器用于生产判断。
    3. 写入侧：围绕每次物理变更（`create`/`update`/`delete`/关系增删改/级联删除）在同事务内先采集受影响基础记录的 `before_members` SQL 快照，物理写入后用同一 SQL 求值 `after_members`，结合同批次局部 `MembershipLedger`（挂在当前调用栈局部状态，按 `view_name:record_id` 去重，零全局状态）精确发射：`enter -> Create`、`stay（基础记录变更）-> Update`、`leave -> Delete`。
    4. 下游计算衔接：`CountHandle` 与 `Scheduler` 识别 `FilteredEntity` / `FilteredRelation` 视图事件，支持 `Count` 直接挂载在 `FilteredEntity` / `FilteredRelation` / 多级嵌套 `FilteredEntity` 上自动收敛。
  - **理由**：无状态 SQL 单一真相源杜绝持久化成员标记漂移与并发读-改-写丢失更新，与 `interaqt` `FilteredEntityManager.ts` 一致。
  - **证据位置**：`interaqt/src/storage/erstorage/FilteredEntityManager.ts`、`src/computations/count.mbt`。
  - **被否替代方案**：增加物理布尔标记列持久化成员资格（在跨实体关联变更与并发事务下必然产生脏标记）。
  - **若错了的返工后果**：导致 `Filtered*` 查询与下游 `Computation` 状态永久脱同步，且破坏 `Q-04` 全部聚合算子在视图上的收敛性。

- **`D-05`（`MergedEntity` 与 `MergedRelation` 单表继承（STI）编译与写路径防污染）**
  - **结论**：
    1. 在 `EntityToTableMap::from_schema` 中按拓扑依赖序编译 `MergedEntity` / `MergedRelation`（纯函数）：所有输入实体共享同一物理表（表名取顶层 `MergedEntity` 名，增加非空判别列 `__type TEXT NOT NULL` 及索引）；所有输入关系共享同一连接表（同含 `__type TEXT NOT NULL` 及索引）。
    2. 校验与防污染：跨输入同名属性若逻辑类型冲突（或与 `common_properties` 冲突）立即 fail-fast（`SchemaError::ConflictingDeclaration` / `StorageError::InvalidRecord`）；抽象名（`Merged*` 及以其为传递 base 的 `Filtered*`）拒绝直接 `create`（允许 `find`/`update`/`delete`）；具体 input 写入自动打标 `__type = <root_input_name>`、拒绝显式写入/修改 `__type`、拒绝写入兄弟 input 专属字段（`input_writable_properties` 白名单校验）。
    3. 视图统一复用：具体 input 视作物理表上谓词为 `__type = '<input>'` 的视图，`Merged*` 视作各 input 成员条件 `OR` 的视图，查询与成员差分事件完全复用 `D-04` 引擎。
    4. 写路径回归全闭合：解除合并外键/关系时仅清 FK/删连接行绝不误删宿主行；所有 input 共享物理表统一序列发号防 ID 碰撞；嵌套创建事件载荷按声明 input 填充默认值与 `__type`；reliance 级联删除合并输入时，物理名（`Merged*`）与视图名（具体 input）各发出恰好 1 条 `Delete` 事件。
  - **理由**：STI 把 `Merged*` 归约到 `Filtered*` 统一查询与事件引擎，避免维护两套平行编译器并完整封堵 `mergedWritePathRegressions` 四类缺陷。
  - **证据位置**：`interaqt/src/storage/erstorage/MergedItemProcessor.ts`、`tests/storage/mergedWritePathRegressions.spec.ts`。
  - **被否替代方案**：多表 `UNION ALL` 视图（无法支持跨输入统一外键引用与统一物理 ID 约束，且 `UPDATE`/`DELETE` 路由复杂度高）。
  - **若错了的返工后果**：`MergedEntity` 作为关系端点及 `Q-07` 迁移清单映射全部返工。

- **`D-06`（面向下游 `Q-04`、`Q-05`、`Q-06` 的冻结接口补齐）**
  - **结论**：在 `M-02 Step 2.2` 一次性冻结以下跨子包公共接口并验证 `moon info --target native/js` 零分歧：
    1. `src/core`：新增 `pub fn is_valid_namespaced_identifier(String) -> Bool`（接受 `ident` 或 `ident:ident`），用于 `EventSource.name` 与 `Interaction.name` 校验（满足 `Q-05` `<activityName>:<interactionName>`）；`Entity`/`Property`/`Relation`/`RealDictionary` 维持严格 SQL 标识符校验；补充 `MergedEntity`/`MergedRelation` 属性类型冲突与 `Filtered*` 循环引用校验；确保 `src/core` 在 `--target wasm-gc` 零警告全绿。
    2. `src/runtime`：`DerivedFieldGuard` 允许经 `Controller` 写入具体 `MergedEntity` input（仍禁止写入计算派生实体/属性/关系以及 `Merged*` 抽象名创建）；`Scheduler` 在 `initialize_all` / `read_target_current_value` / `apply_computation_output` 中当 `ComputationTarget::Property(entity=name, ..)` 的 `name` 为 `Relation` 时，统一路由到 `ERStorage` 关系读写/更新接口；`Controller` 新增 `pub async fn Controller::recompute_time_dependent(self : Controller) -> Array[@storage.RecordMutationEvent] raise RuntimeError`（使用内部时钟推进事件 `record_name = "_ClockTick_"` 经 `Scheduler::propagate` 驱动订阅 `"_ClockTick_"` 的 `RealTime` 计算句柄，不破坏现有 `ComputationHandle` trait 签名）。
    3. `src/driver`：公开 `pub fn get_env(name : String) -> String?`。
  - **理由**：`Q-04` 与 `Q-05` 在后续并行 `worktree` 中禁止改动 `src/core/`、`src/driver/`、`src/storage/`、`src/runtime/`，必须在 `Q-03` 结束前把已核实的三个接口缺口一次性封口冻结。
  - **证据位置**：`src/core/errors.mbt`、`src/core/schema.mbt`、`src/runtime/scheduler.mbt`、`src/runtime/controller.mbt`、`docs/axiom-roadmap/axiom-roadmap.md`（Q-03..Q-06）。
  - **被否替代方案**：延后到 `Q-04`/`Q-05` 再补（会直接违反 `Q-04`/`Q-05` 并行独占写目录约束导致合入冲突）。
  - **若错了的返工后果**：阻塞下游 3 个并行 `worktree`（`Q-04`、`Q-05`、`Q-06`）。

- **`D-07`（三大存储模糊测试预言机与双种子池执行架构）**
  - **结论**：全部三个模糊套件（`match_semantics_fuzz`、`write_path_structural_fuzz`、`driver_differential_fuzz`）使用确定性 `mulberry32(seed)`；默认 `40` 种子（每种子 `30..60` 步）常驻 `bash scripts/ci.sh`，支持 `AXIOM_FUZZ_SEEDS` 环境变量扩至 `>= 150` 种子用于验收；`driver_differential_fuzz` 在单个 `@driver.with_isolated_pg_db` 隔离库内对每个种子执行 `DROP SCHEMA public CASCADE; CREATE SCHEMA public;` 重置（`R-03` 实测 `3.9 ms/seed`），结束时整库 `DROP DATABASE ... WITH (FORCE)`；每个套件均配备常驻坏真值敏感性断言单元（`Z2`/`Z4`/`Z6`）并在验收时额外对生产代码注入真实故障留证。
  - **理由**：兼顾 40 种子秒级 CI 速度、150 种子深度覆盖、零 PG 孤儿库与抗测试盲区能力。
  - **证据位置**：`docs/axiom-erstorage-views-and-fuzz/evidence/d0/r03_pg_difffuzz_reset_benchmark.log`。
  - **被否替代方案**：每个种子单独 `CREATE DATABASE` / `DROP DATABASE`（150 种子开销放大一个数量级且增加 PG 连接抖动）。
  - **若错了的返工后果**：CI 超时或预言机存在盲区无法捕捉真实回归。

## 4. 风险清单

| 编号 | 状态 | 不确定的量 | 依赖它的决定 | 消除方式与分支 |
|---|---|---|---|---|
| `R-01` | **已退休**（d0） | SQLite（系统 + Node 26）与 PG 18.4 在三值 `NULL`、`ORDER BY ... NULLS LAST/FIRST`、`PRAGMA case_sensitive_like = ON` + `LIKE ESCAPE` 上是否 100% 行为等价 | `D-02` | 已在 d0 实测 14 组跨方言查询 100% 逐行一致（证据：`evidence/d0/r01_dialect_3vl_order_like_probe.log`）。 |
| `R-02` | **已退休**（d0） | 多级 `AttributeQuery` 的 Arena 树表达能否既满足任意深度水合又通过 Perceus 无可变循环静态检查 | `D-02` | 已在 d0 通过 `check_q03_gates.mjs` 正负对照证实直接递归触发 `PERCEUS_MUTABLE_CYCLE` 而 Arena 表达 `0` 违例（证据：`evidence/d0/check_q03_gates_controls.log`）。 |
| `R-03` | **已退休**（d0） | `driver_differential_fuzz` 在真实 PG `127.0.0.1:55439` 上 40 / 150 种子重置的墙钟成本与孤儿库清理可靠性 | `D-07` | 已在 d0 实测 `40` 种子 `157.5 ms`（`3.94 ms/seed`）、`150` 种子 `570.8 ms`（`3.81 ms/seed`）且 `orphanDbs=[]`（证据：`evidence/d0/r03_pg_difffuzz_reset_benchmark.log`）。 |
| `R-04` | 开放 | 多跳点路径 + `NOT` + 嵌套 `RelationMatch` 与复杂分页水合在 SQLite/PG 双库及既有 63 测试上是否出现语法或性能退化 | `D-01`、`D-02`、`D-03` | 在 `M-01` 完成后经契约 1（`Q03-C1-R1..P1`）与全量 `ci.sh` 在双后端验证退休；若某路径编译出现重复根行，切入 `DISTINCT`/相关 `EXISTS` 子查询分支消除扇出。 |
| `R-05` | 开放 | `Filtered*` 跨实体谓词 + `Merged*` STI 组合下的同批次事件去重与下游 `Count` 级联是否在改绑/级联删除时漏发或重发事件 | `D-04`、`D-05`、`D-06` | 在 `M-02` 完成后经契约 2（`Q03-C2-F1..D1`）在双库双后端验证退休；若出现嵌套钩子重复发事件，统一收口到单批次 `MembershipLedger` 并补回归。 |
| `R-06` | 开放 | 三大模糊测试套件在 `40` 与 `>= 150` 种子规模下是否暴露隐蔽编译器/写路径/跨方言边缘缺陷，以及双后端总耗时是否保持在秒级 | `D-07` | 在 `M-03` 完成后经契约 3（`Q03-C3-Z1..Z6`）+ 坏真值注入 + `AXIOM_FUZZ_SEEDS=150` 验收零失败退休；任何种子暴露的真实缺陷按根因修复并保留确定性种子回归。 |

## 5. 验收契约

### 契约 1（对应核心目标 1：完整关系矩阵、三值 `NULL`、`AttributeQuery`/`Modifier` 与自定义 `PropertyType`）

- **人口的权威来源**：`reference/check_q03_contracts.mjs` 注册的 Contract 1 全部 6 个权威单元（`Q03-C1-R1, R2, Q1, Q2, Q3, P1`），映射自 `moon test -v --target native` 与 `moon test -v --target js` 的真实测试输出，结合 `reference/check_q03_gates.mjs` 扫描的全部 `src/**/moon.pkg` 与 `axiom-pg-test` 实例。
- **信任基**：MoonBit 1.0 编译器/测试运行器（`moon check --deny-warn`、`moon test`）、macOS `-lsqlite3`、Node 26 `node:sqlite` 与 `pg`、本机隔离 PostgreSQL 18.4（`127.0.0.1:55439`）及已运行的 `bash scripts/ci.sh`。
- **未知即失败**：测试输出中任何未在权威注册表登记的 `[Q03-*]` 标签或未在 DAG 表登记的 `src/**/moon.pkg` 一律判 `UNKNOWN` 并返回非零退出码；`nativeOk != jsOk` 判失败。
- **残余容忍**：`0` 残余失败、`0` 未知、`0` 警告、`0` 孤儿测试库（摘自 Task「价值判断」）。
- **资格化方式**：已于 d0 在独立临时克隆上完成 `check_q03_gates.mjs` 1 正 6 负（含 Perceus 环与真实 PG 孤儿库）与 `check_q03_contracts.mjs` 未知标签/失败单元/单单元通过正负对照（证据：`evidence/d0/check_q03_gates_controls.log`、`check_q03_contracts_slice.log`）；`M-01` 实现完成时另须留存坏真值注入日志（破坏 3VL `IN NULL` 或对称防重/reliance 级联时双后端变红）。
- **一次真实切片上的运行**（基线 `4a46385`，证据：`evidence/d0/check_q03_contracts_slice.log`）：
  - 通过：`0/6`，失败：`6/6`（尚未实现），未知：`0`；全量既有测试 `native 63/63 (1298.53 ms)`、`js 63/63 (914.40 ms)`；`gatesExit=0`（`7/7`，中位包耗时 `7.62 ms`）；实测单位成本：`122.94 ms/单元`。

### 契约 2（对应核心目标 2：`Filtered*` 差分级联、`Merged*` 合并视图与下游冻结接口）

- **人口的权威来源**：`reference/check_q03_contracts.mjs` 注册的 Contract 2 全部 6 个权威单元（`Q03-C2-F1, F2, F3, M1, M2, D1`）及 `src/core` `--target wasm-gc` 检查/测试与 `moon info --target native/js` 零分歧核验。
- **信任基**：同契约 1，另加 `moon check/test --target wasm-gc ./src/core`。
- **未知即失败**：同契约 1。
- **残余容忍**：`0` 残余失败、`0` 未知、`0` 警告、`0` `.mbti` 跨后端分歧（摘自 Task「价值判断」）。
- **资格化方式**：同契约 1；`M-02` 实现完成时另须留存坏真值注入日志（破坏 `FilteredEntity` 成员差分事件或放行 `MergedEntity` 跨视图列污染/抽象名创建时双后端变红）。
- **一次真实切片上的运行**（基线 `4a46385`，证据：`evidence/d0/check_q03_contracts_slice.log`）：
  - 通过：`0/6`，失败：`6/6`（尚未实现），未知：`0`；`gatesExit=0`；实测单位成本：`122.94 ms/单元`。

### 契约 3（对应核心目标 3：三大存储模糊测试防线与坏真值敏感性）

- **人口的权威来源**：`reference/check_q03_contracts.mjs` 注册的 Contract 3 全部 6 个权威单元（`Q03-C3-Z1..Z6`），常驻 CI 覆盖 `40` 固定确定性种子（`seed = 1..40`，每种子 `30..60` 步），扩展验收覆盖 `AXIOM_FUZZ_SEEDS=150`（`seed = 1..150`）在 `--target native` 与 `--target js` 全部通过。
- **信任基**：同契约 1；独立内存 Kleene 三值预言机、独立写路径结构/事件完备性预言机与 SQLite/PG 双路 ID 双射对账逻辑构成各自独立判定器（不复用被测 SQL 编译器推导真值）。
- **未知即失败**：同契约 1；任何未分类异常或无法解释的跨库差分均判失败并输出 `seed` 与 `step`。
- **残余容忍**：`0` 失败（40 种子 CI 与 150 种子扩展验收均为 `0` 失败）、`0` 未知、`0` 孤儿库、坏真值探针 `100%` 变红（摘自 Task「价值判断」）。
- **资格化方式**：`Z2`、`Z4`、`Z6` 为三大预言机常驻坏真值敏感性单元测试，且 `M-03` 交付前须在真实生产代码上注入典型缺陷（如破坏 `NOT` 三值编译、漏发关系/视图事件、移除跨方言 `NULLS` 排序）证明三大模糊套件在 `native` 与 `js` 均立即捕获并报告精确 `seed` + `step`。
- **一次真实切片上的运行**（基线 `4a46385`，证据：`evidence/d0/check_q03_contracts_slice.log`、`r03_pg_difffuzz_reset_benchmark.log`）：
  - 通过：`0/6`，失败：`6/6`（尚未实现），未知：`0`；PG 重置实测单位成本 `3.94 ms/seed`（40 种子）与 `3.81 ms/seed`（150 种子）；合约执行单位成本 `122.94 ms/单元`。

## 6. 圈计划

| 里程碑 | 状态 | 前置 | 可观察结果与覆盖要求 | 验收命令 | 退休风险 | 进度量与估算圈数 | 初始步划分（按一次工作会话可完成） |
|---|---|---|---|---|---|---|---|
| `M-01`（竖切片） | 开放 | 无 | 补齐完整关系布局矩阵、关系附加属性读写/更新、对称防重、嵌套写入/改绑、多跳 reliance 级联、fail-fast 未知字段校验、完整 `MatchExp` 三值 `NULL` 与多跳 `exist`、多级 Arena `AttributeQuery` + `Modifier` 及 per-instance 自定义 `PropertyType`（覆盖 `REQ-01..REQ-04`、`REQ-11`） | `node docs/axiom-erstorage-views-and-fuzz/reference/check_q03_contracts.mjs . --contract 1` + `bash scripts/ci.sh` + 坏真值对照日志 | `R-04` | `q03-contract-cells-passing(up)`: `0 -> 6`；估算 `2–3` 圈（2 步 + 1 缓冲） | **Step 1.1**：`driver`（`case_sensitive_like` + `get_env`）+ `storage` 关系矩阵、附加属性读写/更新、对称防重、嵌套写入/改绑、多跳 reliance 级联、fail-fast（`Q03-C1-R1..R2`，`0 -> 2`）。<br>**Step 1.2**：完整 `MatchExp` 三值 `NULL`、多跳点路径/`RelationMatch`、多级 Arena `AttributeQuery` + `Modifier`、per-instance `PropertyTypeRegistry`（`Q03-C1-Q1..Q3, P1`，`2 -> 6`，标 `待审`）。 |
| `M-02` | 开放 | `M-01` | 实现 `FilteredEntity` / `FilteredRelation` 无状态谓词重写与双快照成员差分级联（含跨实体与多级嵌套触发下游 `Count`）、`MergedEntity` / `MergedRelation` STI (`__type`) 与 4 类写路径回归，并冻结 `Q-04`/`Q-05`/`Q-06` 下游公共扩展接口（覆盖 `REQ-05`、`REQ-06`、`REQ-10`、`REQ-11`） | `node docs/axiom-erstorage-views-and-fuzz/reference/check_q03_contracts.mjs . --contract 2` + `--contract 1` + `bash scripts/ci.sh` + `moon info --target native/js` 零分歧 + 坏真值对照日志 | `R-05` | `q03-contract-cells-passing(up)`: `6 -> 12`；估算 `2–3` 圈（2 步 + 1 缓冲） | **Step 2.1**：`FilteredEntity` / `FilteredRelation` 映射、查询重写、双快照成员差分 + 同批次账本去重、跨实体与多级嵌套视图及 `Controller`/`Scheduler`/`CountHandle` 级联收敛（`Q03-C2-F1..F3`，`6 -> 9`）。<br>**Step 2.2**：`MergedEntity` / `MergedRelation` STI、冲突与防污染校验、4 类写路径回归 + `Q-04`/`Q-05`/`Q-06` 冻结接口补齐（`src/core` 命名空间标识、`Scheduler` 关系属性目标、`Controller::recompute_time_dependent`）（`Q03-C2-M1..M2, D1`，`9 -> 12`，标 `待审`）。 |
| `M-03` | 开放 | `M-02` | 建成三大存储生成式/差分模糊测试防线（`match_semantics_fuzz`、`write_path_structural_fuzz`、`driver_differential_fuzz`），完成坏真值注入资格化、40 种子常驻 CI 双后端全绿、`>= 150` 种子扩展验收零失败及终态冻结核验（覆盖 `REQ-07..REQ-11`） | `node docs/axiom-erstorage-views-and-fuzz/reference/check_q03_contracts.mjs . --contract all` + `--fuzz-seeds 150` + `bash scripts/ci.sh` + 坏真值对照日志 | `R-06` | `q03-contract-cells-passing(up)`: `12 -> 18`；估算 `2` 圈（2 步） | **Step 3.1**：实现 `match_semantics_fuzz`（+ `Z2` 坏真值）与 `write_path_structural_fuzz`（+ `Z4` 坏真值），常驻 40 种子双后端全绿 + 150 种子自查零失败（`Q03-C3-Z1..Z4`，`12 -> 16`）。<br>**Step 3.2**：实现 `driver_differential_fuzz`（SQLite vs 真实 PG `127.0.0.1:55439`，+ `Z6` 坏真值）+ 全三套件 `AXIOM_FUZZ_SEEDS=150` 压测 + 最终冻结 `.mbti` 与根包集成核验（`Q03-C3-Z5..Z6`，`16 -> 18`，标 `待审`）。 |

- **量反映不了的完成条件（验收者每圈核对）**：
  1. `moon info --target native ./src` 与 `moon info --target js ./src` 产出 `.mbti` 零分歧；
  2. 每里程碑对应 `evidence/cycle-<c>/bad_truth_controls.log` 记录真实坏真值注入在 `native` 与 `js` 均精准变红且还原后全绿；
  3. `M-03` 终态必须留存 `AXIOM_FUZZ_SEEDS=150` 在 `native` 与 `js` 双后端零失败日志，且 `psql` 查验 `axiom_test_%` 为 `0`。

## 7. 估算与硬预算

- **预计总圈数 `C = 8`**（下一次估算核对点：`M-01` 完成时）：
  - 参照前序任务 `Q-02`（`docs/axiom-pg-and-transactions/retro.md` 终止总结）实测单位成本：工作者均值 `20.8 min/步`（5 步共 `104 min`）、独立验收者均值 `3.2 min/圈`（5 圈共 `16 min`）、独立评审均值 `4.0 min/次`、复评率 `0.00`；`Q-03` 规划 6 个实现步（`M-01` 2 步、`M-02` 2 步、`M-03` 2 步）+ 2 圈模糊测试/边缘缺陷修复缓冲，总计 `C = 8`，预计总实现与验收活动墙钟约 `2.5–3.2` 小时。
  - 实测本任务门禁成本：`bash scripts/ci.sh` 基线 `~3s`，`check_q03_gates.mjs` `~65ms`，PG 150 种子重置 `~0.57s`（完整 40 种子 CI 预计 `< 15s`，150 种子验收预计 `< 45s`）。
- **用户硬预算（独立于估算，不可上调）**：
  - 付费外部 API 调用上限：`0`（已用量：`0`；来源：Task「价值判断」第 3 条）。
  - 宿主机 `127.0.0.1:5432` 或 `iris-wt-*` 触碰上限：`0`（已用量：`0`；来源：`AGENTS.md` 安全红线）。
  - 外部只读仓库修改上限：`0`（已用量：`0`；来源：`AGENTS.md`）。
