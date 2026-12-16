```text
status: 实现中
design-round: 1/3
cycle: 4/6
current-milestone: M-03
milestones: 2/3
risks: 5/5
progress: 剩余未闭合编号要求数(down): 10, 8, 7, 5, 3
reentries: 0
next-step: M-03-S1（REQ-08、REQ-09、REQ-10：@axiom 门面闭合与 ManagedRuntime 转发、README.mbt.md v2.1 示例、B1/B2/B3 与术语卫生清查含 D-C4-01、合入 origin/axiom-v2-1 并标 M-03 待审）
```

# 设计文档：Axiom v2.1 Schema 驱动编解码、幂等重放保留与丰富只读查询下推（Q-03）

## 1. 背景与基线

- **任务基线 Revision**：`fa73413`（分支 `axiom-v21-schema-codec-and-rich-read`，从 `origin/axiom-v2-1` 切出；工作树 `/Users/camus/Work/fluxionlab/axiom-v21-schema-codec-and-rich-read` 初始干净；`origin/main` 与 `/Users/camus/Work/fluxionlab/axiom` 严格不触碰）。
- **干净基线门禁实测**（`evidence/d0/exp_01_baseline_ci.txt`）：
  - `bash scripts/ci.sh` 退出 `0`（总耗时 `2m28s`）：`moon fmt --check` 通过、`.mbti` `native`/`js` 零漂移零分叉、`src/core` `--target wasm-gc` `58/58` 通过、`--target native` `582/582` 通过、`--target js` `581/581` 通过。
  - `README.mbt.md` 基线包含 `5` 个 `mbt check` 可执行测试块，全部随 `moon test` 运行通过。
  - `AXIOM_Q06_SNAPSHOT` 基线三项哈希：
    - `v1_model_hash = 3341b4f1603726b0f30e4f005e3418138f75c0f9b0baf4f432bfd50896feea2f`
    - `v2_model_hash = 3979ad27ff7e6dbc9194379f349431b96a15c8905c80bce41cfc1f801410c92d`
    - `diff_hash = b7123ddbea02cabf26d3afff0edf3d965b34d891a2652259fc62725cbd4e62cf`
- **隔离测试数据库实测**（`evidence/d0/exp_02_pgvector_hnsw_iterative_scan.txt`、`evidence/d0/exp_03_exists_recursive_and_composite_in.txt`）：
  - `127.0.0.1:55439` `axiom-pg-test` 已就绪 PostgreSQL 18 且内置 `pgvector 0.8.6`（`pg_available_extensions` `default_version = 0.8.6`）。
  - SQLite 版本：Node 26 `node:sqlite 3.53.4`、系统 `sqlite3 3.54.0`、Python `sqlite3 3.51.2`。
- **代码现状关键事实**：
  1. `src/runtime/controller.mbt:3000-3013, 3412-3422, 4019-4029, 4125-4135`：`finish_dispatch_idempotency_in_tx` 仅持久化 `{"event_id", "interaction_name"}`，`AlreadySucceeded` 重放时硬编码返回 `events: []`，导致 `DispatchResult.mutations` 在幂等重放时恒为空数组。
  2. `src/storage/sql_compiler.mbt:2758-2791, 2932-2991` 与 `src/storage/rich_queries.mbt:1295-1378`：`OrderByExpr::Distance` 仅出现在 `ORDER BY` 子句，未支持在 `SELECT` 投影虚拟距离列（`include_distance_as`），且 `validate_compiled_sql` 严格要求 PostgreSQL 参数占位符 `$1..$N` 按出现顺序递增；尚未支持 `SET LOCAL hnsw.iterative_scan`。
  3. `src/core/bool_exp.mbt` 与 `src/storage/types.mbt`：已有 `HierarchyMatch` 但缺少跨实体无物理 `Relation` 半连接/反连接 `Exists`/`NotExists`；以 `HierarchyMatch` + `FieldRef` 联合结构锚点核查，全仓 7 子包共有 `21` 个生产文件对 `BoolExp`/`MatchExp` 或其规范 JSON `"tag"` 做模式匹配（其中 `19` 处为穷尽枚举匹配，`2` 处为含 `_ =>` 通配符分支的盲区文件：`src/migration/dependency_graph.mbt:122-165` 与 `src/storage/filtered_views.mbt:167-356`，见 `evidence/d0/exp_04_b_population_and_unit_cost.txt`）。
  4. `src/core/compiler_passes.mbt:3014-3150`：Pass 5 已通过 `extract_conjunction_columns_and_hierarchy` 扫描 `AdmissionSnapshot`、`DataPolicy`、`FilteredEntity`/`FilteredRelation` 等全部 `BoolExp` 入口，可直接扩展合成 `Exists`/`NotExists` 目标列索引。

## 2. 目标与完成定义

| 编号要求 | 对应核心目标 | 性质 | 确立方式 |
|---|---|---|---|
| `REQ-01` | 核心目标 1 | A | Schema 驱动 JSON → `SqlValue` 确定性解码器（`decode_interaction_payload_json`、`decode_entity_patch_json`）在双库、双目标下通过全类型正向 + 非法精度/类型不匹配/未知字段/缺失必填负控测试 |
| `REQ-02` | 核心目标 1 | A | Schema 驱动 `Record` → JSON 确定性编码器（`encode_record_json` + `RecordJsonEncodeOptions`）在双库、双目标下验证 `@secret`/`@secretPii` 全深度剥离（含嵌套关联与视图别名）及超 `2^53-1` `Int64`/高精度 `Decimal` 无损编码 |
| `REQ-03` | 核心目标 1 | A | 写交互（`dispatch` / `dispatch_event_source` / `BusinessTransactionScope::dispatch`）`AlreadySucceeded` 幂等重放完整恢复非空 `mutations`（含 `Decimal`/`Int64`/`Bool` 精确类型）与 `after_dispatch_context`，原始 SQL 实证 `_DispatchIdempotency_.result_json` 零 `@secret`/`@secretPii` 明文且兼容旧行 |
| `REQ-04` | 核心目标 2 | B1 + A | `@core.BoolExp::{Exists, NotExists}` 与 `@storage.MatchExp::{Exists, NotExists}` 闭合 21 个生产文件（19 处穷尽匹配 + `dependency_graph.mbt`/`filtered_views.mbt` 2 处通配符显式分支与回归单测）、编译期校验、Pass 5 目标列索引合成与 `MigrationManifest` 往返，`wasm-gc`/`native`/`js` 零警告且 `AXIOM_Q06_SNAPSHOT` 三项哈希零漂移 |
| `REQ-05` | 核心目标 2 | A | `ERStorage` 单条参数化 `EXISTS`/`NOT EXISTS` SQL 下推（含嵌套 `HierarchyMatch` 递归 CTE、视图展开、`Decimal` 对齐），在 SQLite + PG、`native` + `js` 实证 SQL 计数 = 1 且严禁内存全表过滤 |
| `REQ-06` | 核心目标 2 | A | 向量距离虚拟列投影（`include_distance_as`）与 PostgreSQL `HnswIterativeScan`（`SET LOCAL hnsw.iterative_scan`）在真实 PG（`vector 0.8.6`，`native` + `js`）实证零向量列回传精确距离投影与低选择性 HNSW 召回悬崖消除；SQLite 实证 `OrderBy::distance -> Unsupported` 与 `iterative_scan` 忽略不退化 |
| `REQ-07` | 核心目标 2 | A | `EquiJoinLookupSpec` / `ERStorage::hydrate_equi_joins` / `Controller::hydrate_lookups`（单键 + 复合键 + `NULL` 不匹配 + 视图 + `filter` + `@secret` 剥离）在 SQLite + PG、`native` + `js` 实证 $N$ 条主记录 × $K$ 个目标严格执行常数 $K$ 条 SQL |
| `REQ-08` | 核心目标 3 | B2 + A | `src/facade.mbt` 全量重导出全部 Q-03 新增公开符号，`moon info && moon fmt` 验证 `native`/`js` `.mbti` 零分叉；`README.mbt.md` 新增 Axiom v2.1 `mbt check` 示例在 `native` + `js` 全绿 |
| `REQ-09` | 核心目标 1/2/3 | B3 + A | 架构红线清查（`src/core` 零 FFI 通过 `wasm-gc`、Perceus 零环、`NestedDispatch` 守卫、既有测试零删减、术语卫生）与全仓 `bash scripts/ci.sh` 全绿 |
| `REQ-10` | 核心目标 3 | A | 合并最新 `origin/axiom-v2-1`、`bash scripts/ci.sh` 通过、`gh pr create --base axiom-v2-1 --fill` 并 `gh pr merge --merge`，验收者在 `origin/axiom-v2-1` 干净克隆上终验通过（`origin/main` 与主目录零变动） |

**完成定义**：`C-01`、`C-02`、`C-03` 全部通过；`R-01..R-05` 全部 `已退休`；`M-01..M-03` 全部 `已完成`；`bash scripts/ci.sh` 在 `origin/axiom-v2-1` 干净克隆上退出 `0`。

## 3. 决定登记

### D-01：Schema 驱动 JSON ↔ `SqlValue` 编解码器分层与精确类型语义

- **结论**：
  1. 在 `src/storage/schema_codec.mbt` 实现无外部错误碰撞的核心编解码原语：
     - 类型与选项：
       - `Int64JsonMode`：`SafeOrString`（默认：`|n| <= 9007199254740991L` 输出 `Json::number`，`|n| > 9007199254740991L` 输出 `Json::string` 以防 IEEE-754 精度丢失）`| AlwaysString | LossyNumber`；
       - `DecimalJsonMode`：`AlwaysString`（默认：无损十进制字符串）`| Number`；
       - `RecordJsonEncodeOptions { int64_mode : Int64JsonMode, decimal_mode : DecimalJsonMode, include_relations : Bool, include_null_fields : Bool }`（含 `RecordJsonEncodeOptions::default()` / `new(...)`）；
       - `JsonDecodeOptions { allow_unknown_fields : Bool, require_non_null_fields : Bool, allow_id_field : Bool, accept_int64_strings : Bool }`（默认 `allow_unknown_fields = false`、`require_non_null_fields = false`、`allow_id_field = true`、`accept_int64_strings = true`）。
     - 编码函数：`pub fn encode_record_json(schema : @core.Schema, record_name : String, record : Record, options~ : RecordJsonEncodeOptions = RecordJsonEncodeOptions::default()) -> Json`。严格按 `schema.plan()`（Pass 4 `redacted_secret_columns`）及实体/关系/`FilteredEntity`/`MergedEntity` 定义递归剥离全部 `FieldSensitivity::Secret` 与 `FieldSensitivity::SecretPii` 字段（覆盖顶层 `Record.fields`、`Record.relations` 与任意深度 `RelatedRecord.nested_nodes`）；按 `PropertyKind` 与 `options` 确定性编码 `SqlValue`（`Decimal` 遵循 `decimal_mode`，`Int` 遵循 `int64_mode`，`Bool` 输出 JSON 布尔，`Bytes` 输出小写 hex 字符串，`JsonObject`/`Scalar(Json)` 在合法 JSON 文本时还原为原生 `Json` 节点或回退字符串，`Null` 遵循 `include_null_fields`）。
     - 底层存储解码函数：`pub fn decode_entity_fields_json(schema : @core.Schema, entity_name : String, raw : Json, options~ : JsonDecodeOptions = JsonDecodeOptions::default()) -> Map[String, @driver.SqlValue] raise StorageError` 与 `pub fn decode_interaction_payload_fields_json(schema : @core.Schema, interaction_name : String, raw : Json, allow_unknown_fields~ : Bool = false) -> Map[String, @driver.SqlValue] raise StorageError`。
     - 严格解码规则：
       - `Scalar(Boolean)`：仅接受 JSON `True`/`False` → `SqlValue::Bool`，拒绝 `"true"`/`1`/`0`。
       - `Scalar(Decimal(precision~, scale~))`：接受 JSON `String` 或有限 JSON `Number`（优先读取 MoonBit `Json::Number(n, repr=Some(r))` 原始文本零精度损失）；校验 `norm.scale <= scale` 且 `d.fits_precision(precision, scale)`，重标度到 `scale` 输出 `SqlValue::Decimal`；拒绝超精度、超标度、非数字字符串、NaN/Inf、布尔与对象。
       - `Scalar(Int)` / `Scalar(Timestamp)`：接受精确整数 `Json::Number`（有 `repr` 时直接十进制解析支持完整 64 位有符号范围 `[-2^63, 2^63-1]`；无 `repr` 时校验 `|n| <= 9007199254740991.0` 且为整数）以及开启 `accept_int64_strings` 时的严格十进制整数字符串（如 `"9007199254740993"`），拒绝小数、溢出、非数字字符串、布尔。
       - `Scalar(Float)`：仅接受有限 JSON `Number` → `SqlValue::Float`。
       - `Scalar(String)` / `Scalar(Id)`：仅接受 JSON `String` → `SqlValue::Text`。
       - `Scalar(Bytes)`：仅接受合法偶数位 hex JSON `String` → `SqlValue::Bytes`。
       - `Scalar(Json)` / `JsonObject`：接受任意非 `Null`（或 `nullable` 时 `Null`）JSON 值，编码为规范 JSON 文本 `SqlValue::Text(v.stringify())`。
       - `Custom(desc)`：若为向量类型（`desc.postgres_type` 以 `"vector"` 开头）同时支持有限数值数组 `[0.1, 0.2]` → `SqlValue::Text("[0.1,0.2]")` 与合法向量文本；其余自定义类型接受 JSON `String`（或结构化 JSON 序列化文本）。
       - `Property.collection == true` / `PayloadItem.is_collection == true`：要求 JSON `Array` 并逐元素按内部类型严格校验，再编码为规范 JSON 数组文本。
       - `PayloadItemType::EntityRef(ent)` / `RelationRef(rel)`：`is_ref == true` 时接受非空字符串 ID 或含字符串 `"id"` 的对象；`is_ref == false` 时按目标实体的属性定义递归校验 JSON 对象（`is_collection` 时校验对象数组）。
       - 当 `Interaction.payload` 为 `None` 且 `Interaction.data` 为 `Some(d)` 时，`decode_interaction_payload_json` 自动按 `d.record_name` 实体属性解码；若 `Interaction.idempotency` 的 `key_path` 为 `"payload.<field>"` 且未在 `Payload.items` 显式列出，允许该字段按非空 `String` 解码而不误报未知字段。
  2. 在 `src/runtime/schema_codec.mbt` 导出面向应用层的规范入口（由 `@axiom` 门面直接重导出，零同名冲突）：
     - `pub fn decode_interaction_payload_json(schema : @core.Schema, interaction_name : String, raw : Json, allow_unknown_fields~ : Bool = false) -> Map[String, @driver.SqlValue] raise RuntimeError`（错误统一映射为 `RuntimeError::InvalidPayload(interaction=interaction_name, detail~)`）；
     - `pub fn decode_entity_patch_json(schema : @core.Schema, entity_name : String, raw : Json, options~ : @storage.JsonDecodeOptions = @storage.JsonDecodeOptions::default()) -> Map[String, @driver.SqlValue] raise RuntimeError`（错误统一映射为 `RuntimeError::InvalidPayload(interaction=entity_name, detail~)`）；
     - 同时在 `Controller` 与 `ManagedRuntime` 提供便捷转发方法 `decode_interaction_payload_json`、`decode_entity_patch_json`、`encode_record_json`。
- **理由**：尊重仓库 DAG（`core` 零 `SqlValue`/`Record` 依赖，`runtime` 拥有 `RuntimeError::InvalidPayload`），避免 `storage` 与 `runtime` 同名自由函数在 `src/facade.mbt` 冲突，同时保证 `encode_record_json` 与 `decode_entity_patch_json` 对超 `2^53-1` `Int64`、`Decimal`、`Bool`、`Bytes` 100% 无损往返。
- **证据位置**：`src/core/property.mbt`、`src/core/interaction.mbt`、`src/runtime/errors.mbt`、`src/runtime/read_query.mbt:455-631`、`src/storage/decimal_codec.mbt`。
- **被否替代方案**：将编解码器塞入 `src/core`（否：会迫使 `core` 依赖 `SqlValue`/`Record` 破坏 `wasm-gc` 与 DAG）；仅返回 `StorageError` 不提供 `RuntimeError::InvalidPayload` 入口（否：不符合 Q-03 返回结构化 `InvalidPayload` 要求）。
- **返工后果**：若分层或导出签名变化，会影响 `M-01` 测试、`src/facade.mbt` 与 `README.mbt.md`。

### D-02：写交互幂等重放（`AlreadySucceeded`）的变更摘要无损持久化与脱敏恢复

- **结论**：
  1. 在 `src/storage/schema_codec.mbt`（或 `src/runtime/idempotency.mbt`）实现 `RecordMutationEvent` 的无损带类型标签 JSON 编解码器（复用 `null` / `bool` / `int`[精确字符串防 `2^53` 截断] / `float` / `decimal`[精确字符串 + `scale`] / `text` / `bytes`[hex] 标签，完整保留 `kind`、`record_name`、`record_id`、`record`、`old_record`、`changed_keys`）。
  2. 在 `Controller::dispatch_attempt`（`src/runtime/controller.mbt:3412-3422`，涵盖 `Controller::dispatch` 与 `BusinessTransactionScope::dispatch`）及 `Controller::dispatch_event_source`（`src/runtime/controller.mbt:4125-4135`）调用 `finish_dispatch_idempotency_in_tx` 之前：
     - 先调用既有 `redact_secret_columns_from_events(self.schema.plan(), self.storage.table_map, events)` 剥离全部 `@secret` 与 `@secretPii` 列；
     - 将 `event_id`、`interaction_name` 及脱敏后的 `mutations` 编码进 `result_json`（再经 `redact_json_string_secrets` 双重纵深脱敏，确保任何敏感值明文绝不写入 `_DispatchIdempotency_` 表）。
  3. 命中 `DispatchIdempotencyClaimOutcome::AlreadySucceeded(row)` 重放时：
     - 从 `row.result_json` 解码 `event_id` 与 `mutations`（若遇到历史不含 `"mutations"` 字段的旧记录，安全回退为 `[]` 保持向后兼容）；
     - 再次执行 `redact_secret_columns_from_events` 作为纵深防御；
     - 返回 `DispatchResult`：`outcome = Some(DispatchOutcome::Replayed)`、`event_id`、`mutations`（完整非空变更摘要，含精确 `SqlValue` 类型）与脱敏后的 `after_dispatch_context`，且严禁重复执行动作、触发器、Outbox、`postCommit` 或 `RecordMutationSideEffect`。
- **理由**：直接复用 `_DispatchIdempotency_.result_json` 既有列，零 DDL 破坏，单次读取即可 100% 恢复首次成功提交的 `mutations`（含记录 ID、投影数据与精确 `Decimal`/`Int64`/`Bool`）与 `after_dispatch_context`，同时满足 `@secret`/`@secretPii` 绝不落盘的安全红线。
- **证据位置**：`src/storage/idempotency.mbt:25-33, 335-397`、`src/runtime/idempotency.mbt:92-143`、`src/runtime/controller.mbt:2998-3013, 3412-3447, 4018-4029, 4125-4159`。
- **被否替代方案**：新增 `_DispatchIdempotency_` 表列存储 mutations（否：破坏既有数据库表结构与迁移兼容）；仅存 `record_id` 不存投影字段（否：不符合 Q-03 要求保留 `record_name`、`record_id` 及投影数据）。
- **返工后果**：若编码格式调整，仅影响 `M-01-S2` 与幂等回归测试。

### D-03：跨实体 `Exists` / `NotExists` AST 扩展、编译校验、Pass 5 索引推导与 `MigrationManifest` 闭合

- **结论**：
  1. 在 `src/core/bool_exp.mbt` 为 `@core.BoolExp` 新增变体及便捷构造器（复用 `@core.KeyEquiJoinPair`，其中 `host_property` 为外层实体属性、`source_property` 为 `target_entity` 属性）：
     - `Exists(target_entity~ : String, join_pairs~ : Array[KeyEquiJoinPair], filter~ : BoolExp)`
     - `NotExists(target_entity~ : String, join_pairs~ : Array[KeyEquiJoinPair], filter~ : BoolExp)`
     - `BoolExp::exists(target_entity~, join_pairs~, filter~ = BoolExp::True)`、`BoolExp::not_exists(target_entity~, join_pairs~, filter~ = BoolExp::True)`。
  2. `BoolExp::referenced_keys()` 对 `Exists`/`NotExists` **仅收集外层实体的 `join_pairs[i].host_property`**，避免将 `target_entity` 的列误判为外层实体列。
  3. `Schema::compile` 静态校验（`src/core/schema.mbt` + `src/core/compile.mbt`）：
     - 校验 `target_entity` 已在 Schema 中声明（支持实体、`FilteredEntity` 与 `MergedEntity`）、`join_pairs` 非空、每个 `pair.host_property` 合法且存在于外层实体（当外层实体已知时）、每个 `pair.source_property` 合法且存在于 `target_entity`，并递归校验 `filter` 在 `target_entity` 上合法；
     - 在单行本地/DDL 及关系边多表作用域上下文（`IndexSpec.where_clause`、`RecordStateMachineSpec.initial_state_rules`、`RecordStateTransferSpec.host_match`、`ExternalProcessSpec.settle_host_match` 与 `FilteredRelationSpec.match_exp`）明确拒绝 `Exists`/`NotExists`（Fail-Closed，避免关系边外层属性归属歧义或退化为恒真）。
  4. Pass 5 二级索引合成（`src/core/compiler_passes.mbt::extract_conjunction_columns_and_hierarchy`）：
     - 遇到 `Exists`/`NotExists`（含 `Not(...)`、`Or(...)`、`And(...)` 任意嵌套）时，在 `target_entity`（经 `resolve_physical_record` 展开至物理基表）上自动合成以 `join_pairs` 的去重 `source_property` 列为前导的二级索引候选（若 `filter` 顶层含等值/范围列则合并复合候选并保留单前导覆盖，经 Pass 5 既有左前缀去重保证无冗余），并递归对 `filter` 在 `target_entity` 上提取嵌套 `HierarchyMatch`/`Exists`/`NotExists` 索引候选。
  5. 全仓 7 子包闭合与 `MigrationManifest` / 迁移依赖图：
     - 完整闭合 `evidence/d0/exp_04_b_population_and_unit_cost.txt` 所列全部 **`21`** 个生产文件：其中 `19` 处穷尽 AST 模式匹配由编译器强制检查，另外 `2` 处含 `_ =>` 通配符分支的文件须显式补齐分支并附独立回归单测：① `src/migration/dependency_graph.mbt:122-165`（`extract_bool_exp_atom_keys`）显式处理 `"Exists"` / `"NotExists"`，提取全部 `join_pairs[i].host_property` 至依赖键列表并验证依赖图不丢列；② `src/storage/filtered_views.mbt:167-356`（`compile_relation_match_exp_with_aliases`）显式匹配 `MatchExp::Exists(..)` / `MatchExp::NotExists(..)` 并抛出 `StorageError::InvalidQuery("Exists/NotExists is not supported in FilteredRelation match_exp")`，与 `Schema::compile` 双重 Fail-Closed，彻底消除静默编译为 `1 = 1` 的风险；
     - `src/migration/manifest.mbt::encode_bool_exp` 与 `src/migration/recompute_executor.mbt::decode_bool_exp_json` 新增 `"Exists"` / `"NotExists"` 分支（`tag`, `target_entity`, `join_pairs`, `filter`），不改动既有变体编码，确保 `AXIOM_Q06_SNAPSHOT` 三项哈希零漂移。
- **理由**：与 `Keyed GroupBy` 复用同一 `KeyEquiJoinPair` 保持代数一致性；静态校验与 Pass 5 自动索引杜绝跨实体子查询退化为全表扫描。
- **证据位置**：`src/core/bool_exp.mbt`、`src/core/computation.mbt:304-315`、`src/core/compiler_passes.mbt:2754-3150`、`src/migration/manifest.mbt`、`src/migration/recompute_executor.mbt:364-525`、`evidence/d0/exp_04_b_population_and_unit_cost.txt`。
- **被否替代方案**：新建平行结构体 `SemiJoinPair`（否：与 `KeyEquiJoinPair` 语义重复且割裂 `Exists` 与 `hydrate_lookups` 的共享模型）。
- **返工后果**：枚举变体结构改动会波及 7 子包匹配分支，因此须在 `M-02-S1` 一次性按本决定闭合。

### D-04：`ERStorage` `Exists` / `NotExists` 单条参数化 SQL 下推编译

- **结论**：
  1. 在 `src/storage/types.mbt` 为 `MatchExp` 新增：
     - `Exists(target_entity~ : String, join_pairs~ : Array[@core.KeyEquiJoinPair], filter~ : MatchExp)`
     - `NotExists(target_entity~ : String, join_pairs~ : Array[@core.KeyEquiJoinPair], filter~ : MatchExp)`
     - 便捷构造器 `MatchExp::exists` / `MatchExp::not_exists`；`bool_exp_to_match_exp` 无损映射。
  2. `src/storage/local_match_eval.mbt::is_local_only_match_exp` 对 `Exists`/`NotExists` 返回 `false`，防止任何路径退化为内存过滤。
  3. `src/storage/sql_compiler.mbt::compile_match_exp_with_alias` 编译逻辑：
     - 校验 `join_pairs.length() > 0`；
     - `let (target_mapping, target_view_match_opt) = self.resolve_entity_target(target_entity)`（自动合取 `FilteredEntity` 与 `MergedEntity` 判别器条件）；
     - 分配唯一 `target_alias = "t" + next_alias.to_string()`；
     - 对每对 `KeyEquiJoinPair`，通过 `resolve_scalar_path` 解析外层 `host_property`（于 `mapping`/`alias_name`）与内层 `source_property`（于 `target_mapping`/`target_alias`），按 `FieldRef` 相同逻辑处理 SQLite 跨标度 `Decimal` 对齐，生成 `outer_expr = target_expr`；
     - 合并 `effective_filter` 后递归调用 `compile_match_exp_with_alias(target_mapping, effective_filter, target_alias, params, cur_a)`，原生支持嵌套 `HierarchyMatch`（`WITH RECURSIVE` CTE，已由 `exp_03` 在 SQLite 与 PostgreSQL 双库实证通过）、嵌套 `Exists`/`NotExists`、复合逻辑与参数顺序递增；
     - 发射 `EXISTS (SELECT 1 FROM "<target_table>" AS "<target_alias>" WHERE <join_sql> AND (<filter_sql>))`（`NotExists` 前置 `NOT `），全程仅 1 条参数化 SQL。
- **理由**：与既有 `RelationMatch` 编译模式一致且解耦物理 `Relation`，支持任意 `FilteredEntity`/`MergedEntity`/`HierarchyMatch` 组合并在 SQLite 与 PostgreSQL 产出 100% 等价语义。
- **证据位置**：`src/storage/sql_compiler.mbt:1713-1924, 2418-2660`、`evidence/d0/exp_03_exists_recursive_and_composite_in.txt`。
- **被否替代方案**：先查目标实体 ID 列表再拼 `IN (...)`（否：产生多条 SQL 且在高基数下爆参数上限，违反单条参数化 `EXISTS`/`NOT EXISTS` 要求）。
- **返工后果**：局部限于 `src/storage/sql_compiler.mbt`。

### D-05：向量距离虚拟列投影（`include_distance_as`）与 PostgreSQL `HnswIterativeScan`

- **结论**：
  1. 在 `src/storage/types.mbt` 新增 `pub(all) enum HnswIterativeScan { Off; RelaxedOrder; StrictOrder }`（重导出至 `@axiom`）。
  2. 为向后兼容既有 `Modifier` 字面量与 `RecordReader` 8 方法签名，以可选默认参数贯通全部查询入口：
     - `ERStorage::compile_find_sql` / `find` / `find_in_tx` / `find_one` / `find_one_in_tx` / `find_page` / `find_page_in_tx` 新增 `include_distance_as~ : String? = None` 与 `iterative_scan~ : HnswIterativeScan? = None`；
     - `GetQueryOptions` 新增字段 `include_distance_as : String?`、`iterative_scan : HnswIterativeScan?`（`GetQueryOptions::new` 默认均为 `None`），并贯通 `Controller::execute_get_query_with_audit_ids`（保留该虚拟距离列不被 `DataPolicy.attribute_query` 或内部 `id` 注入/剥离误删）；
     - `Controller::find_records` / `find_one` / `find_page` 及 `ManagedRuntime::find_records` / `find_one` / `find_page` 同步透传 `include_distance_as~` 与 `iterative_scan~`。
  3. 距离投影编译与校验规则：
     - 当 `include_distance_as = Some(alias_name)` 时：校验 `alias_name` 非空、合法标识符且不与 `mapping.column_by_property` 中任何物理/逻辑属性冲突，同时校验 `order_by` 中存在 `OrderByExpr::Distance`（否则报错 `StorageError::InvalidQuery`）；若实体对应的向量列被标注为 `@secret`/`@secretPii` 则在 `Controller` 响应侧拒绝或保护不泄露；
     - SQLite 遇到 `OrderByExpr::Distance`（无论是否设置 `include_distance_as` / `iterative_scan`）保持既有 `StorageError::Unsupported` 契约；
     - PostgreSQL 在 `SELECT` 列表追加 `(<expr_sql> <op> $<k>::vector) AS "<alias_name>"`（按 `SELECT -> WHERE -> ORDER BY` 顺序推入独立参数以严格满足 `validate_compiled_sql` 顺序递增 `$1..$N` 契约；`exp_02` 已实证双参数 `SELECT` + `ORDER BY` 完整触发 `Index Scan using ..._hnsw` + `Incremental Sort` 且召回 `10/10`），解码为 `SqlValue::Float`（空向量列解码为 `SqlValue::Null`）写入返回 `Record.fields[alias_name]`；在 `find_page(PageRequest::Offset, include_total=true)` 中精确调整 `__axiom_total_count` 列偏移，不与虚拟距离列错位；`PageRequest::Keyset` 保持既有不支持 `OrderByExpr::Distance` 的 `InvalidQuery` 契约。
  4. `HnswIterativeScan` 事务作用域执行策略：
     - SQLite：安全忽略 `iterative_scan`（无 `OrderByExpr::Distance` 时正常返回，有 `OrderByExpr::Distance` 时照常报 `Unsupported`）。
     - PostgreSQL：当 `iterative_scan = Some(mode)` 时，映射为 `SET LOCAL hnsw.iterative_scan = 'off' | 'relaxed_order' | 'strict_order'`；
       - 在 `find` / `find_page`（非事务 `&@driver.DatabaseDriver`）上：自动通过 `@driver.with_transaction(driver, ...)` 开启短事务，在同事务同连接上先执行 `SET LOCAL` 再执行 `SELECT`（及关联水合）后提交，确保 `SET LOCAL` 生效且零连接池状态泄漏；
       - 在 `find_in_tx` / `find_page_in_tx`（已有 `&@driver.TransactionConn`）上：直接在该 `tx` 内先执行 `SET LOCAL` 再执行 `SELECT`。
- **理由**：`exp_02` 实证证明 `SET LOCAL` 必须位于显式事务内且双参数距离投影 + `ASC NULLS LAST, id ASC` 完全命中 HNSW 索引并将 2% 选择性过滤召回从 `0/10` 提升至 `10/10`。
- **证据位置**：`src/storage/sql_compiler.mbt:2758-3095`、`src/storage/rich_queries.mbt:1275-1395`、`src/runtime/read_query.mbt:694-775`、`evidence/d0/exp_02_pgvector_hnsw_iterative_scan.txt`。
- **被否替代方案**：直接修改 `RecordReader` Trait 签名增加参数（否：MoonBit Trait 方法不支持默认参数，会破坏 Q-02 既有 `RecordReader` 调用方与实现方）；在非事务 `driver` 上直接 `driver.execute("SET LOCAL ...")` 再 `driver.query(...)`（否：autocommit 与连接池会导致设置失效或污染）。
- **返工后果**：影响 `M-02-S2` 与 `src/facade.mbt` 重导出。

### D-06：基于 `KeyEquiJoin` 的跨实体常数级批量关联水合（`hydrate_equi_joins` / `hydrate_lookups`）

- **结论**：
  1. 在 `src/storage/types.mbt` 定义：
     ```moonbit
     #derive(Eq, Debug)
     pub(all) struct EquiJoinLookupSpec {
       alias_name : String
       target_entity : String
       join_pairs : Array[@core.KeyEquiJoinPair]
       fields : Array[String]
       filter : MatchExp
       many : Bool
       order_by : Array[OrderBy]
     }
     ```
     含便捷构造器 `EquiJoinLookupSpec::new(alias_name~, target_entity~, join_pairs~, fields~ = ["*"], filter~ = MatchExp::All, many~ = false, order_by~ = [])`。
  2. 在 `src/storage/er_storage.mbt`（或 `src/storage/equi_join_hydration.mbt`）实现 `ERStorage::hydrate_equi_joins(driver, records, lookups)` 与 `ERStorage::hydrate_equi_joins_in_tx(tx, records, lookups) -> Array[Record] raise StorageError`：
     - 先行校验全部 `lookups`（非空唯一 `alias_name`、`target_entity` 存在、`join_pairs` 非空且目标列存在、`fields`/`filter`/`order_by` 合法，即便 `records` 为空也 Fail-Fast）；
     - 对每个 `lookup` 独立执行批量提取：从 `records` 收集去重非空键元组（任意 `host_property` 缺失或为 `SqlValue::Null` 的主记录跳过匹配，遵循 SQL `NULL != NULL` 语义）；无有效键时 **0 条 SQL**；
     - 分块参数化查询（单键上限 `500` 个键，复合键按 `max(1, 500 / k)` 分块确保单条 SQL 参数可控）：
       - 单键（`k == 1`）：`WHERE <t0.col> IN ($1, $2, ..., $U) AND (<effective_filter>)`；
       - 复合键（`k >= 2`）：`WHERE (<t0.c1>, <t0.c2>, ...) IN (($1, $2), ($3, $4), ...) AND (<effective_filter>)`（`exp_03` 已实证该元组语法在 SQLite `3.51/3.53/3.54` 单/多元组与 PostgreSQL 18 含 `TEXT`/`BIGINT`/`NUMERIC`/`BOOLEAN` 参数类型推导上 100% 通过，彻底避开 PG `VALUES` 报 `bigint = text` 错误）；
     - 自动将 `target_entity` 的 `FilteredEntity`/`MergedEntity` 视图条件合取进 `WHERE`，内部补充选择 `source_property` 列用于哈希分桶后按 `fields` 裁剪可见列，按 `many` 写入克隆主记录的 `Record.relations[alias_name]`（`HydratedRelation::One(RelatedRecord?)` 或 `HydratedRelation::Many(Array[RelatedRecord])`）。
  3. 在 `src/runtime` 提供 `Controller::hydrate_lookups`、`ManagedRuntime::hydrate_lookups` 及 6 个 runtime 读写上下文的 `hydrate_lookups`（经 `ReadExecutor` 复用），并统一调用 Pass 4 `collect_secret_columns` 剥离目标实体上的 `@secret` / `@secretPii` 列。
- **理由**：将 $N$ 条主记录对 $K$ 张跨模块表的 $K \cdot N$ 次点查严格压缩为常数 $K$ 条去重参数化 SQL（$0$ 有效键时 $0$ 条），原生复用 `Record.relations` 与 `RelatedRecord`，零 Perceus 环。
- **证据位置**：`src/storage/er_storage.mbt:1760-1872`、`src/runtime/read_query.mbt:455-505`、`evidence/d0/exp_03_exists_recursive_and_composite_in.txt`。
- **被否替代方案**：使用 `VALUES (?, ?)` 语法（否：`exp_03` 实证 PostgreSQL 报 `operator does not exist: bigint = text`）；为复合键拼接 `OR` 长链表（否：SQL 规划器退化且冗长，不如标准行值元组 `IN`）。
- **返工后果**：局部限于 `M-02-S2` 与门面重导出。

### D-07：`@axiom` 门面全量导出与 `README.mbt.md` v2.1 可执行文档

- **结论**：
  1. 在 `src/facade.mbt` 全量重导出本任务新增的全部顶层公开类型、枚举、结构体与函数（`Int64JsonMode`、`DecimalJsonMode`、`RecordJsonEncodeOptions`、`JsonDecodeOptions`、`HnswIterativeScan`、`EquiJoinLookupSpec`、`encode_record_json`、`decode_entity_fields_json`、`decode_interaction_payload_fields_json`、`decode_interaction_payload_json`、`decode_entity_patch_json` 等），运行 `moon info && moon fmt` 确认 `src/**/pkg.generated.mbti` `native`/`js` 零漂移零分叉。
  2. 在 `README.mbt.md` 顶部架构表与文末新增第 6 个 `mbt check` 可执行示例块（`readme: v2.1 schema codec, idempotent replay, exists semi-join, and batch lookup hydration`），端到端演示 Axiom v2.1 核心新增原语（含 `PolicyDecision`/`RecordReader`/Mealy RSM、Schema 编解码、`@secret` 剥离、写交互幂等重放非空 `mutations`、`Exists`/`NotExists` 半连接与 `hydrate_lookups`），在 `native` 与 `js` 下随 `moon test` 全绿通过。
- **理由**：保证 `@axiom` 门面单一入口零遗漏，且文档示例经编译器与测试双目标实证永不过期。
- **证据位置**：`src/facade.mbt`、`README.mbt.md`、`evidence/d0/exp_04_b_population_and_unit_cost.txt`。
- **被否替代方案**：仅写静态代码块不加 `mbt check`（否：违反 Q-03 可执行示例要求）。
- **返工后果**：局部限于 `M-03-S1`。

## 4. 风险清单

| 编号 | 状态 | 不确定的量 | 依赖决定 | 消除方式与分支 |
|---|---|---|---|---|
| `R-01` | 已退休 | PostgreSQL `pgvector` 版本是否支持 `hnsw.iterative_scan`，以及 `SELECT` 距离投影 + `ASC NULLS LAST, id ASC` 是否保持 HNSW 索引扫描并消除召回悬崖 | `D-05` | 立项期 `evidence/d0/exp_02_pgvector_hnsw_iterative_scan.txt` 已实证：`pgvector 0.8.6` 命中 `Index Scan using items_emb_hnsw` + `Incremental Sort`，2% 选择性过滤召回由 `0/10` (`off`) 提升至 `10/10` (`relaxed_order`/`strict_order`)；同时证实非事务读必须显式开短事务执行 `SET LOCAL` |
| `R-02` | 已退休 | SQLite 与 PostgreSQL 是否共同支持 `EXISTS` 内嵌 `WITH RECURSIVE` CTE，以及复合多列批量 `IN` 在 PostgreSQL 下的参数类型推导 | `D-04`, `D-06` | 立项期 `evidence/d0/exp_03_exists_recursive_and_composite_in.txt` 已实证：双库均通过 `EXISTS + WITH RECURSIVE`；PostgreSQL `VALUES` 报 `bigint = text`，改用行值元组 `(<c1>,<c2>) IN (($1,$2),...)` 在 SQLite `3.51/3.53/3.54`（1/N 元组）与 PG 18（`TEXT`/`BIGINT`/`NUMERIC`/`BOOLEAN`）全部通过 |
| `R-03` | 已退休 | `BoolExp::Exists`/`NotExists` 在 7 子包 21 个生产文件（含 `dependency_graph.mbt` 与 `filtered_views.mbt` 2 处 `_ =>` 通配符文件）展开、`MergedEntity`/`FilteredEntity` 双向校验与 `MigrationManifest` 编码是否会遗漏分支、静默放过或扰动 `AXIOM_Q06_SNAPSHOT` 三项哈希 | `D-03`, `D-04` | 已于 `c=3`（`M-02-S1`，提交 `79d0c80`）干净克隆实证退休：B1 全部 `21` 个生产文件闭合（19 处穷尽 AST 匹配经 `wasm-gc`/`native`/`js` `--deny-warn` 全绿 + `dependency_graph.mbt` 显式提取 `host_property` 与 `filtered_views.mbt` + `Schema::compile` 双重 Fail-Closed 专项白盒单测通过）、`MigrationManifest` 往返与畸形 JSON 负控通过，且 `AXIOM_Q06_SNAPSHOT` 三项哈希在 SQLite/PG、`native`/`js` 零漂移（`evidence/cycle-3/c3_acceptance_clean_clone.txt`） |
| `R-04` | 已退休 | 写交互幂等 `result_json` 持久化 `mutations` 时是否可能因嵌套字段或 `old_record` 泄露 `@secret`/`@secretPii` 明文，或破坏旧版 `_DispatchIdempotency_` 行兼容 | `D-02` | 已于 `c=2`（`M-01-S2`，提交 `abcc6c8`）干净克隆实证退休：序列化前经 `redact_mutation_events` + `sanitize_idempotency_text_value`（支持多层嵌套 JSON 秘密键/值清理），双库（SQLite + PG `55439`）原始 SQL 直查 `_DispatchIdempotency_.result_json`/`context_json` 确认零 `@secret`/`@secretPii` 明文，且手工注入无 `"mutations"` 旧行重放兼容通过（`evidence/cycle-2/c2_acceptance_clean_clone.txt`） |
| `R-05` | 已退休 | `include_distance_as` 在 `find_page(Offset, include_total=true)` 与 `DataPolicy.attribute_query` 裁剪组合下，虚拟列偏移/SQL 占位符 `$1..$N` 顺序在 PG `native` 与 `js` 驱动下是否全部一致 | `D-05` | 已于 `c=4`（`M-02-S2`，提交 `5683486`）干净克隆实证退休：真实 PostgreSQL（`127.0.0.1:55439`，`pgvector 0.8.6`）在 `native` 与 `js` 双目标下全绿覆盖 `compile_find_sql` `$1..$N` 顺序验证、`find`/`find_in_tx`/`find_one`/`find_one_in_tx`/`find_page(Offset, include_total=true/false, limit=0)`（`total_col_idx` 对齐无错位）、`GetQueryOptions`（含受限 `DataPolicy.attribute_query = ["title"]` 与 `TransactionalAudit(capture_result_ids=true)` 注入/剥离 `id` 不丢距离列）、`@secret`/`@secretPii` 向量列 `AdmissionDenied` 拒收、HNSW 2% 选择性召回悬崖对照（`Off < 10` → `RelaxedOrder = 10` / `StrictOrder = 10`）、非事务短事务无连接池 GUC 泄漏及 `Keyset`/SQLite 负控（`evidence/cycle-4/c4_acceptance_clean_clone.txt`） |

## 5. 验收契约

### C-01（对应核心目标 1：`REQ-01`、`REQ-02`、`REQ-03`）

- **性质**：A 类（具体行为与可执行门禁）。
- **人口的权威来源**：`@core.ScalarType` 全部 9 种标量、`PropertyKind` 全部 3 种形态（`Scalar`/`JsonObject`/`Custom`）、`PayloadItemType` 全部 3 种形态、`FieldSensitivity` 全部 4 种形态（`Public`/`Secret`/`Pii`/`SecretPii`），以及 3 条写交互幂等派发入口（`Controller::dispatch`、`Controller::dispatch_event_source`、`BusinessTransactionScope::dispatch`）。
- **信任基**：MoonBit 1.0 编译器、SQLite（`native` `-lsqlite3` / `js` `node:sqlite`）、PostgreSQL 18（`127.0.0.1:55439` `axiom-pg-test`）、仓库门禁 `bash scripts/ci.sh`。
- **未知即失败**：任何未识别类型、非法精度、超范围整数或未脱敏敏感列均必须显式报错或判定失败，不得静默强转或跳过。
- **残余容忍**：`0`（抄录自 Task 价值判断）。
- **资格化方式**：每项新增解码/编码/重放能力均配备“先红后绿 + 负向变异控制”双库回归测试（覆盖非法 `Decimal` 精度/标度、字符串 `"true"` 传入 `Boolean`、`|n| > 2^53 - 1` `Int64` 往返、顶层与嵌套关联 `@secret`/`@secretPii` 剥离、原始 SQL 核查 `_DispatchIdempotency_.result_json` 零敏感明文、历史无 `mutations` 行兼容与幂等重放不重复触发副作用）。
- **适用条件、应有结果与结束依据**：在 SQLite 与 PostgreSQL、`native` 与 `js` 下新增回归测试与 `bash scripts/ci.sh` 全绿且无未闭合阻塞缺陷即结束。
- **立项真实切片运行**：基线 `fa73413` 运行 `bash scripts/ci.sh`（`evidence/d0/exp_01_baseline_ci.txt`）：通过 `wasm-gc 58/58`、`native 582/582`、`js 581/581`，失败 `0`，未知 `0`；门禁单位成本 `2m28s/次`；参考 Q-02 9 圈实测单位成本（`evidence/d0/exp_04_b_population_and_unit_cost.txt`）：工作者主步中位 `26m`、局部返工 `10m`、验收者中位 `10m/圈`。

### C-02（对应核心目标 2：`REQ-04`、`REQ-05`、`REQ-06`、`REQ-07`）

- **性质**：B1 类（全仓 7 子包 AST 模式匹配与 `MigrationManifest` 闭合）+ A 类（SQL 下推、索引合成、向量距离投影、`hnsw.iterative_scan`、批量水合查询计数）。
- **人口的权威来源**：
  - B1：全仓 `src/**`（不含测试与 `.mbti`）全部处理 `BoolExp`/`MatchExp` 或其规范 JSON `"tag"` 的生产文件（立项基线由 `HierarchyMatch` + `FieldRef` 联合锚点派生 `21` 个文件：`19` 处穷尽枚举匹配 + `2` 处含 `_ =>` 通配符文件 `src/migration/dependency_graph.mbt` 与 `src/storage/filtered_views.mbt`，见 `evidence/d0/exp_04_b_population_and_unit_cost.txt`）+ `AXIOM_Q06_SNAPSHOT` 3 项确定性哈希。
  - A：`Exists`/`NotExists` 全部支持入口（`find`/`find_page`/`count`/`aggregate`/`update`/`delete`/`DataPolicy`/`AdmissionSnapshot.MatchLock` + 嵌套 `HierarchyMatch` + 视图目标）、`include_distance_as` + `HnswIterativeScan` 全部查询入口（`ERStorage` / `GetQueryOptions` / `Controller` / `ManagedRuntime`）、`hydrate_equi_joins`/`hydrate_lookups`（单键 + 复合键 + `NULL` + `many=false/true` + `filter` + `@secret` 脱敏）。
- **信任基**：MoonBit 1.0 穷尽类型检查（`native` + `js` + `core wasm-gc`）、`validate_compiled_sql` 占位符校验、SQLite + PostgreSQL 18（`pgvector 0.8.6`）、`CountingDriver` 精确 SQL 语句计数器、`bash scripts/ci.sh`。
- **未知即失败**：任何编译期遗漏分支、SQL 计数超出约定上界（`Exists`/`NotExists` > 1 条，或 $N$ 条主记录 × $K$ 个水合目标 > $K$ 条）、或 PG HNSW 召回未达标均判定失败。
- **残余容忍**：`0`（抄录自 Task 价值判断）。
- **资格化方式**：
  - B1：全仓 `moon check --deny-warn --target native|js` + `src/core --target wasm-gc`（覆盖 19 处穷尽匹配文件）+ 针对 2 处 `_ =>` 通配符文件的专项定向核验与负控单测（① `dependency_graph.mbt` `extract_bool_exp_atom_keys` 验证 `Exists`/`NotExists` `host_property` 提取；② `FilteredRelation` 含 `Exists`/`NotExists` 在 `Schema::compile` 与 `filtered_views.mbt` 双重报错拒收，严禁静默编译为 `1 = 1`）+ `MigrationManifest` `Exists`/`NotExists` 往返与畸形 JSON 拒收负控 + `AXIOM_Q06_SNAPSHOT` 三项哈希零漂移核对；
  - A：SQL 计数器验证 `Exists`/`NotExists` 单条 SQL 与 `hydrate_lookups` 常数 $K$ 条 SQL（负控验证退化前 $K \cdot N$ vs 批量 $K$）；真实 PG（`vector 0.8.6`，`native` + `js`）实证 `include_distance_as` 不查原向量列即获精确距离（精度对比原始向量计算）及 HNSW `off` 召回暴跌 vs `relaxed_order` 满召回对照；SQLite 验证 `OrderBy::distance -> StorageError::Unsupported` 与 `iterative_scan` 安全忽略。
- **适用条件、应有结果与结束依据**：B1 零残余且全部双库/PG-vector/SQLite 回归测试与 `bash scripts/ci.sh` 全绿即结束。
- **立项真实切片运行**：立项已运行 `exp_02`（PG 18 `pgvector 0.8.6` 500 行 HNSW 召回对照 `0/10 -> 10/10`）、`exp_03`（SQLite + PG 18 嵌套 `EXISTS + WITH RECURSIVE` 与复合元组 `IN` 验证）与 `exp_04`（B1 `21` 文件人口基线清点，含 19 处穷尽匹配 + 2 处通配符文件），计数全通过、未知 `0`。

### C-03（对应核心目标 3：`REQ-08`、`REQ-09`、`REQ-10`）

- **性质**：B2 类（`@axiom` 顶层门面重导出与 `.mbti` 零分叉）+ B3 类（架构红线与测试零删减）+ A 类（`README.mbt.md` `mbt check`、`bash scripts/ci.sh`、PR 合入 `origin/axiom-v2-1` 干净克隆终验）。
- **人口的权威来源**：
  - B2：相对基线 `fa73413` 在 `src/{core,driver,storage,runtime,computations,async_computations,migration}/pkg.generated.mbti` 新增的全部顶层公开符号集合，对照 `src/pkg.generated.mbti` 100% 核查。
  - B3：本分支相对 `fa73413` 的全部 `git diff`、`src/**` FFI 边界、`NestedDispatch` 守卫、测试数量与 `origin/main` 分支引用。
- **信任基**：`bash scripts/ci.sh`（含 `moon fmt --check`、`moon info` + `moon info --target js` 零分叉检查、`wasm-gc`/`native`/`js` 测试）、`gh pr` 元数据、`git` 干净克隆核验。
- **未知即失败**：任何新增顶层符号未在 `src/facade.mbt` 导出、任何 `.mbti` 目标分叉、任何既有测试删减或向 `main` 建 PR 均判定失败。
- **残余容忍**：`0`（抄录自 Task 价值判断）。
- **资格化方式**：相对 `fa73413` 全量对比各子包 `.mbti` 与 `src/pkg.generated.mbti`；验证 `README.mbt.md` 新增 `mbt check` 块在 `native` 与 `js` 均执行通过；在 `origin/axiom-v2-1` 干净克隆上执行完整 `bash scripts/ci.sh` 并核实 `gh pr list` 仅合并至 `axiom-v2-1`、`origin/main` 哈希不变。
- **立项真实切片运行**：`evidence/d0/exp_01_baseline_ci.txt` 与 `evidence/d0/exp_04_b_population_and_unit_cost.txt` 已实测基线 `README.mbt.md` `5/5` 块通过与完整门禁 `2m28s`。

## 6. 圈计划

| 里程碑 | 状态 | 覆盖要求 | 前置 | 退休风险 | 进度量 | 预计圈数 |
|---|---|---|---|---|---|---|
| `M-01` | 已完成 | `REQ-01`, `REQ-02`, `REQ-03` | 无 | `R-04` | `剩余未闭合编号要求数(down)`（10 → 7） | 2 |
| `M-02` | 已完成 | `REQ-04`, `REQ-05`, `REQ-06`, `REQ-07` | `M-01` | `R-03`, `R-05` | `剩余未闭合编号要求数(down)`（7 → 3） | 2–3 |
| `M-03` | 待审 | `REQ-08`, `REQ-09`, `REQ-10` | `M-02` | 无（全清） | `剩余未闭合编号要求数(down)`（3 → 0） | 1 |

### M-01：Schema 驱动 JSON ↔ `SqlValue` 编解码与写交互幂等重放保留（首里程碑竖切）

- **可观察结果**：开发者可通过 `@storage` / `@runtime` 零魔法名地按 `@core.Schema` 解码交互载荷与实体补丁、编码脱敏无损 `Record` JSON，并从 `IdempotencySpec` `AlreadySucceeded` 重放的 `DispatchResult.mutations` 中一致读取首次提交创建的记录 ID、脱敏投影与精确 `SqlValue` 类型。
- **验收命令**：
  - `moon check --deny-warn --target native && moon check --deny-warn --target js`
  - `moon test --target native -p fluxionlab/axiom/storage -p fluxionlab/axiom/runtime`
  - `NODE_PATH="$PWD/node_modules" moon test --target js -p fluxionlab/axiom/storage -p fluxionlab/axiom/runtime`
  - 标 `待审` 时运行完整 `bash scripts/ci.sh`。
- **量反映不了的完成条件**：`M-01` 全部先红后绿测试在 SQLite 与 PostgreSQL、`native` 与 `js` 下全绿；原始 SQL 验证 `_DispatchIdempotency_.result_json` 零 `@secret`/`@secretPii` 明文；旧版无 `mutations` 键行向后兼容。
- **初始步划分**：
  - **`M-01-S1`（`REQ-01`, `REQ-02`）**：实现 `src/storage/schema_codec.mbt`（`Int64JsonMode`、`DecimalJsonMode`、`RecordJsonEncodeOptions`、`JsonDecodeOptions`、`encode_record_json`、`decode_entity_fields_json`、`decode_interaction_payload_fields_json`）与 `src/runtime/schema_codec.mbt`（`decode_interaction_payload_json`、`decode_entity_patch_json`、`Controller` 转发方法），交付全类型正向 + 非法精度/类型不匹配/超 `2^53` `Int64`/`@secret` + `@secretPii` 全深度剥离双库双目标回归测试与检查点提交。
  - **`M-01-S2`（`REQ-03`，退休 `R-04`）**：升级 `src/runtime/idempotency.mbt` 与 `src/runtime/controller.mbt`（覆盖 `dispatch`、`dispatch_event_source`、`BusinessTransactionScope::dispatch`）持久化脱敏无损 `mutations` 摘要并在 `AlreadySucceeded` 重放完整恢复 `DispatchResult.mutations` 与 `after_dispatch_context`，交付双库双目标先红后绿测试（含原始 SQL 零明文负控与旧行兼容），执行完整 `bash scripts/ci.sh` 后标 `M-01` `待审`。

### M-02：跨实体 `Exists`/`NotExists` 半连接下推、向量距离投影 + `hnsw.iterative_scan` 与常数级批量 `KeyEquiJoin` 水合

- **可观察结果**：业务无需声明物理 `Relation` 即可在声明式 `BoolExp`/`MatchExp` 中执行单条参数化 `EXISTS`/`NOT EXISTS` 半连接（含嵌套 `HierarchyMatch` 与 Pass 5 自动索引）、在 PostgreSQL `pgvector` 上零原向量列回传获取精确距离并消除 HNSW 过滤召回悬崖、并用常数 $K$ 条 SQL 完成跨实体批量关联水合。
- **验收命令**：
  - `moon check --deny-warn --target wasm-gc ./src/core && moon test --target wasm-gc ./src/core`
  - `moon check --deny-warn --target native && moon check --deny-warn --target js`
  - `moon test --target native -p fluxionlab/axiom/core -p fluxionlab/axiom/storage -p fluxionlab/axiom/runtime -p fluxionlab/axiom/migration`
  - `NODE_PATH="$PWD/node_modules" moon test --target js -p fluxionlab/axiom/core -p fluxionlab/axiom/storage -p fluxionlab/axiom/runtime -p fluxionlab/axiom/migration`
  - 标 `待审` 时运行完整 `bash scripts/ci.sh`（核实 `AXIOM_Q06_SNAPSHOT` 三项哈希零漂移）。
- **量反映不了的完成条件**：B1 全部 `21` 个生产文件（19 处穷尽匹配 + `dependency_graph.mbt` 与 `filtered_views.mbt` 2 处通配符显式分支与回归单测）闭合零警告；`Exists`/`NotExists` 单条 SQL 实证 + Pass 5 目标列索引实证；真实 PG `pgvector` `include_distance_as` + HNSW `off` vs `relaxed_order` 召回对照实证；SQLite `OrderBy::distance -> Unsupported` 与 `iterative_scan` 安全忽略负控；`hydrate_lookups` $N \ge 20, K = 3$ 实证 SQL 计数 $= 3$ 且复合键 + `NULL` + `@secret` 脱敏全绿。
- **初始步划分**：
  - **`M-02-S1`（`REQ-04`, `REQ-05`，退休 `R-03`）**：扩展 `@core.BoolExp::{Exists, NotExists}` 与 `@storage.MatchExp::{Exists, NotExists}`，闭合 7 子包全部 `21` 个生产文件（含 `dependency_graph.mbt` 显式提取 `host_property` 与 `filtered_views.mbt` + `Schema::compile` 双重拒收 `FilteredRelation`）、`Schema::compile` 校验、Pass 5 索引自动合成、`MigrationManifest` 编解码（零 `AXIOM_Q06_SNAPSHOT` 漂移）与 `ERStorage` 单条参数化 SQL 下推（含嵌套 `HierarchyMatch`、视图目标、跨标度 `Decimal`、`DataPolicy`/`MatchLock`），交付双库三目标先红后绿、通配符文件专项单测与 SQL 计数测试及检查点提交。
  - **`M-02-S2`（`REQ-06`, `REQ-07`，退休 `R-05`）**：实现向量距离虚拟列投影（`include_distance_as`）与 `HnswIterativeScan`（贯通 `ERStorage`/`GetQueryOptions`/`Controller`），以及 `EquiJoinLookupSpec` / `ERStorage::hydrate_equi_joins` / `Controller::hydrate_lookups`（含 runtime 上下文读入口与 `@secret` 脱敏），交付真实 PG `pgvector` 召回对照 + SQLite 负控 + 双库常数 $K$ 条 SQL 水合测试，执行完整 `bash scripts/ci.sh` 后标 `M-02` `待审`。

### M-03：`@axiom` 门面闭合、`README.mbt.md` v2.1 示例、全仓红线清查与合入 `axiom-v2-1`

- **可观察结果**：全部 Q-03 新增公开符号均通过 `@axiom` 门面无分叉导出，`README.mbt.md` v2.1 `mbt check` 示例双目标运行通过，全仓红线零违规，PR 经 `--base axiom-v2-1` 干净合入 `origin/axiom-v2-1` 并在干净克隆上通过完整 `bash scripts/ci.sh`。
- **验收命令**：
  - `bash scripts/ci.sh`（在分支与 `origin/axiom-v2-1` 干净克隆上均退出 `0`）
  - `gh pr list --head axiom-v21-schema-codec-and-rich-read --state merged --json number,baseRefName,state,mergeCommit`
  - B1/B2/B3 与 `origin/main` 零变动核验命令。
- **量反映不了的完成条件**：PR `baseRefName == "axiom-v2-1"` 且 `state == "MERGED"`；`origin/main` 与 `/Users/camus/Work/fluxionlab/axiom` 零变动；B1/B2/B3 残余全为 `0`。
- **初始步划分**：
  - **`M-03-S1`（`REQ-08`, `REQ-09`, `REQ-10`）**：更新 `src/facade.mbt`（重导出全部 Q-03 新增公开符号 + `ManagedRuntime` 转发方法）并运行 `moon info && moon fmt`，更新 `README.mbt.md` 新增 Axiom v2.1 `mbt check` 可执行示例，执行全仓 B1/B2/B3 与架构红线/术语卫生清查，合并最新 `origin/axiom-v2-1`（`git fetch origin && git merge --no-edit origin/axiom-v2-1`），通过完整 `bash scripts/ci.sh` 后 `gh pr create --base axiom-v2-1 --fill` 并 `gh pr merge --merge`，提交证据并将 `M-03` 标为 `待审`。

## 7. 估算与硬预算

- **预计总圈数 `C = 6`**：
  - 依据 Q-02 终止总结实测单位成本（`evidence/d0/exp_04_b_population_and_unit_cost.txt`）：主步工作者中位 `26m`、局部返工 `10m`、验收者中位 `10m/圈`、独立评审 `4.5m/轮`、全量 `bash scripts/ci.sh` `2m28s`。
  - 本任务规划 `5` 个核心执行步（`M-01-S1`、`M-01-S2`、`M-02-S1`、`M-02-S2`、`M-03-S1`）+ 预留 `1` 圈局部返工缓冲（按 Q-02 `2/7 ≈ 28%` 首验局部返工率折算）= **`C = 6`** 圈，预计总活动墙钟约 `2.5–3.2` 小时。
  - 下一次估算核对点：`M-01` 完成后（约 `c = 2`）对照实测单步墙钟与返工率复核 `C`。
- **硬预算（来源：Task 价值判断与共同约定）**：
  - 外部付费上限：**`USD 0`**；当前已用量：**`USD 0`**。
  - 无外部时间或圈数硬上限（`C = 6` 仅为参照估算，到达不触发停止）。
