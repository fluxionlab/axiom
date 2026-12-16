# 验收记录：Axiom v2.1 Schema 驱动编解码、幂等重放保留与丰富只读查询下推（Q-03）

## 未闭合缺陷

无（第 3 圈 `M-02-S1` 在代码提交 `79d0c80` 的干净克隆上独立复验通过，结论：**接受**；`REQ-04`、`REQ-05` 已闭合，风险 `R-03` 已退休，`progress` 由 `7` 降至 `5`，`M-02` 保持 `开放` 并推进至第二步 `M-02-S2`）。

- **非阻塞观察（供后续参考，不阻塞 `M-02-S1`）**：
  1. `src/storage/v21_exists_pushdown_test.mbt` 中 `storage.update` 覆盖默认 `UpdateOldRecordPolicy::FullSnapshot` 路径；经源码审计，`UpdateOldRecordPolicy::NoOldRecord`（`BlindSetUpdate`，`src/storage/er_storage.mbt:2831-2846`）复用同一 `UPDATE ... AS "t0" ... WHERE ...` 与 `compile_match_exp_with_alias(..., "t0", params, 1)`，双库兼容，但未单独为 `NoOldRecord` 盲集合更新增加 `Exists` 断言。
  2. `src/core/compiler_passes.mbt::resolve_physical_base_record` 遵循既有 Pass 5 架构对顶层 `MergedEntity` 返回 `None`（不直接在抽象合并实体上合成物理索引），对具体实体、`FilteredEntity`（展开至物理基表）及具体合并成员实体均正常合成目标列二级索引。

## 根因与范围

- **第 3 圈独立复验结论与证据**（`docs/axiom-v21-schema-codec-and-rich-read/evidence/cycle-3/c3_acceptance_clean_clone.txt`）：
  - 在代码提交 `79d0c80` 的干净克隆上独立执行完整门禁 `bash scripts/ci.sh` 与 `src/full_stack_parity_e2e_test.mbt`（总耗时 `2m31s`，全部退出 `0`）：
    - `[1/6] moon fmt --check`：退出 `0`。
    - `[2/6] moon info` + `moon info --target js` `.mbti` 校验：退出 `0`（零漂移、零目标分叉）。
    - `[3/6] moon check --deny-warn --target native` & `--target js`：均退出 `0`。
    - `[4/6] src/core --target wasm-gc`：`62/62` 通过，`0` 失败（较基线 `58` 净增 `4`）。
    - `[5/6] moon test --target native`：`601/601` 通过，`0` 失败（较 `c=2` `592` 净增 `9`，较基线 `fa73413` `582` 净增 `19`，既有测试零删减）。
    - `[6/6] NODE_PATH="$PWD/node_modules" moon test --target js`：`600/600` 通过，`0` 失败（较 `c=2` `591` 净增 `9`，覆盖 SQLite 与真实 PostgreSQL `127.0.0.1:55439`）。
    - `AXIOM_Q06_SNAPSHOT` 三项哈希在 SQLite 与 PostgreSQL、`native` 与 `js` 上均与基线完全一致（`v1_model_hash=3341b4f1603726b0f30e4f005e3418138f75c0f9b0baf4f432bfd50896feea2f`、`v2_model_hash=3979ad27ff7e6dbc9194379f349431b96a15c8905c80bce41cfc1f801410c92d`、`diff_hash=b7123ddbea02cabf26d3afff0edf3d965b34d891a2652259fc62725cbd4e62cf`）。
    - Perceus 内存稳定性压测、`AXIOM_Q08_TABOO_FUZZ`（`3960/3960`）与全部 7 项 PG 并发测试全绿。
  - 独立 B1/B3 与对抗性代码审计：
    - 独立 `rg` 复核全仓 `src/**`（不含测试与 `.mbti`），确认 B1 全部 `21` 个生产文件闭合（19 处穷尽 AST 匹配文件经三目标 `--deny-warn` 全绿 + 2 处 `_ =>` 通配符文件显式闭合：`src/migration/dependency_graph.mbt::extract_bool_exp_atom_keys` 显式提取 `Exists`/`NotExists` 外层 `host_property` 且不泄露目标列，`src/storage/filtered_views.mbt::compile_relation_match_exp_with_aliases` 显式抛出 `StorageError::InvalidQuery` 与 `Schema::compile` 双重 Fail-Closed），并经独立白盒单测实证。
    - 逐文件审计 `src/core/{bool_exp,schema,compile,compiler_passes}.mbt`、`src/storage/{types,table_map,sql_compiler,local_match_eval,filtered_views,schema_dialect}.mbt`、`src/runtime/{admission_snapshot,controller,rsm_init}.mbt`、`src/computations/{agg_common,expr_eval}.mbt`、`src/async_computations/{outbox,scheduled_trigger}.mbt`、`src/migration/{dependency_graph,manifest,recompute_executor,set_backfill}.mbt`：确认 `BoolExp::referenced_keys()` 仅收集外层 `host_property`；确认 `Schema::compile` 对未知 `target_entity`/空 `join_pairs`/非法两侧属性/嵌套 `filter`/非法 `HierarchyMatch.max_depth` 以及全部 6 类单行/DDL/关系边上下文（`IndexSpec.where_clause`、`UniqueConstraint.where_clause`、`RecordStateMachine.initial_state_rules`、`RecordStateTransfer.host_match`、`ExternalProcessSpec.settle_host_match`、`FilteredRelationSpec.match_exp`）均 Fail-Closed 拒收；确认 Pass 5 跨 `DataPolicy`/`FilteredEntity`/`Not`/`Or` 及嵌套 `HierarchyMatch` 合成物理目标表前导索引并执行左前缀去重；确认 `ERStorage::compile_exists_match_exp` 严格保持 `$1..$N` 参数顺序、支持 `FilteredEntity`/`MergedEntity` 视图合取、嵌套 `HierarchyMatch` 递归 CTE、多层嵌套 `Exists`/`NotExists` 与 SQLite 跨标度 `Decimal` 对齐，且 `is_local_only_match_exp == false` 杜绝内存过滤；确认 `CountingDriver` 在双库上实证 `find`/`find_page`/`count`/`aggregate`/`DataPolicy` 单条 SQL 计数 = `1` 且贯通 `update`/`delete`/`AdmissionSnapshot.MatchLock`。
    - 架构红线（B3 阶段核查）：`src/driver/` 外 `0` 处 `extern`、既有测试 `0` 删减、新增源码术语卫生干净、`origin/main` 与 `/Users/camus/Work/fluxionlab/axiom` 零触碰。
- **实现缺陷与逃逸记录**：无（`0` 阻塞缺陷）。

## 下一步要达成的结果

- **当前步骤**：`M-02-S2`（归属里程碑 `M-02`，覆盖 `REQ-06`、`REQ-07`，退休风险 `R-05`；完成全部验收命令与完整 `bash scripts/ci.sh` 后将 `M-02` 标为 `待审`，不标 `已完成`）。
- **必须成立的不变量与输入范围**：
  1. **向量距离虚拟列投影（`include_distance_as`）与 PostgreSQL `HnswIterativeScan`（`REQ-06`，退休 `R-05`）**：
     - 在 `src/storage/types.mbt` 新增 `pub(all) enum HnswIterativeScan { Off; RelaxedOrder; StrictOrder }`；以可选默认参数贯通 `ERStorage::compile_find_sql`/`find`/`find_in_tx`/`find_one`/`find_one_in_tx`/`find_page`/`find_page_in_tx`、`GetQueryOptions`、`Controller::find_records`/`find_one`/`find_page`/`dispatch`（及 `ManagedRuntime` 若在 runtime 包内定义，否则在 `M-03` 补齐；保持既有 `RecordReader` 8 方法签名与 `Modifier` 字面量 100% 向后兼容）。
     - 当 `include_distance_as = Some(alias_name)` 时：校验 `alias_name` 非空、合法标识符、不与实体已有属性冲突且 `order_by` 含 `OrderByExpr::Distance`（否则报 `StorageError::InvalidQuery`）；PostgreSQL 在 `SELECT` 直接投影距离表达式为指定虚拟列（严格满足 `validate_compiled_sql` 参数占位符 `$1..$N` 顺序递增，无需查询原向量列即可将距离解码为 `SqlValue::Float` / 空向量 `SqlValue::Null` 写入 `Record.fields[alias_name]`）；`find_page(PageRequest::Offset, include_total=true)` 精确处理 `__axiom_total_count` 与虚拟距离列偏移不发生错位；`PageRequest::Keyset` 保持既有不支持 `OrderByExpr::Distance` 的 `InvalidQuery` 契约；`Controller` 侧 `GetQueryOptions` 与受限 `DataPolicy.attribute_query`（含不含向量列的字段投影）保留该虚拟距离列不被误删，且若对应向量列为 `@secret`/`@secretPii` 时不泄露。
     - `HnswIterativeScan` 执行语义：PostgreSQL 启用 `iterative_scan = Some(mode)` 时在事务内执行 `SET LOCAL hnsw.iterative_scan = 'off' | 'relaxed_order' | 'strict_order'`（非事务 `find`/`find_page` 自动包裹短事务避免连接池状态污染；`find_in_tx`/`find_page_in_tx` 直接复用当前 `tx`）；在真实 PostgreSQL（`127.0.0.1:55439` 测试库内执行 `CREATE EXTENSION IF NOT EXISTS vector`，`native` + `js`）上实证：低选择性过滤 + HNSW 索引下 `Off` 召回暴跌 vs `RelaxedOrder`/`StrictOrder` 召回恢复，以及零原向量列回传时精确距离值与原向量手工计算误差在浮点容差内；SQLite 保持既有 `OrderBy::distance -> StorageError::Unsupported` 契约，且无 `OrderBy::distance` 时安全忽略 `iterative_scan` 不报错。
  2. **基于 `KeyEquiJoin` 的跨实体常数级批量关联水合（`REQ-07`）**：
     - 在 `src/storage/types.mbt` 定义 `EquiJoinLookupSpec`（含 `EquiJoinLookupSpec::new` 便捷构造器）；实现 `ERStorage::hydrate_equi_joins` / `ERStorage::hydrate_equi_joins_in_tx`、`Controller::hydrate_lookups` 及 runtime 各上下文读入口（`ReadExecutor` 复用）。
     - 校验与语义：即使 `records` 为空也 Fail-Fast 校验全部 `lookups`（非空唯一 `alias_name`、`target_entity` 存在、`join_pairs` 非空且两侧属性/目标列合法、`fields`/`filter`/`order_by` 合法）；任意 `host_property` 缺失或为 `SqlValue::Null` 时遵守 SQL `NULL != NULL` 不匹配语义；无有效键时执行 `0` 条 SQL；支持单列（`IN ($1..$U)`）与复合多列（`(<c1>, <c2>, ...) IN (($1, $2), ...)`）分块去重参数化查询、目标 `FilteredEntity`/`MergedEntity` 视图条件自动合取、可选 `filter`/`order_by`/`fields` 投影及 `many = false/true` 写入 `Record.relations[alias_name]`；`Controller` 与 runtime 入口自动经 Pass 4 剥离目标实体上的 `@secret` / `@secretPii` 字段。
     - 在 SQLite 与真实 PostgreSQL（`127.0.0.1:55439`）、`native` 与 `js` 上以 `CountingDriver` 实证：$N \ge 20$ 条主记录 × $K = 3$ 个目标规格严格仅执行常数 $K = 3$ 条参数化 SQL（$0$ 有效键时严格 `0` 条 SQL），同时覆盖复合键、`NULL` 不匹配、视图目标、`filter`/`order_by`/`fields` 与 `@secret`/`@secretPii` 自动剥离。
  3. **里程碑 `M-02` 收口与架构红线**：
     - 保持 `src/core` `--target wasm-gc` 全绿、零 Perceus 引用环、零 `src/driver/` 外 `extern`、既有测试零删减、术语卫生干净、`AXIOM_Q06_SNAPSHOT` 三项哈希零漂移；运行完整 `bash scripts/ci.sh` 全绿后将 `M-02` 标为 `待审` 并推送检查点提交至 `origin axiom-v21-schema-codec-and-rich-read`（严禁触碰 `main` 与 `/Users/camus/Work/fluxionlab/axiom`）。
- **判定标准与完成条件**：
  - `REQ-06` 真实 PG `pgvector`（`native` + `js`）正负控测试全绿（`include_distance_as` 零向量列回传精确距离、`find`/`find_in_tx`/`find_one`/`find_page(Offset, include_total=true/false)`/`GetQueryOptions` + 受限 `DataPolicy.attribute_query`、`Keyset` 与非法 alias 负控、`HnswIterativeScan::Off` vs `RelaxedOrder`/`StrictOrder` 召回悬崖对照、非事务短事务无连接池污染）及 SQLite 负控（`OrderBy::distance -> Unsupported` 与 `iterative_scan` 安全忽略）全绿；
  - `REQ-07` 双库双目标（SQLite + PG `55439`，`native` + `js`）回归测试全绿（$N \ge 20, K = 3$ 实证 SQL 计数 $= 3$、0 有效键 $= 0$ 条、复合键、`NULL` 不匹配、`FilteredEntity`/`MergedEntity`、`filter`/`order_by`/`fields`、`@secret`/`@secretPii` 剥离、空 `records` Fail-Fast 负控）；
  - 完整门禁 `bash scripts/ci.sh`（`moon fmt --check`、`.mbti` `native`/`js` 零分叉、`wasm-gc`、`native`、`js` 全量测试与 `AXIOM_Q06_SNAPSHOT` 三项哈希零漂移）退出 `0`；
  - 产出代码检查点提交、完整验证日志（`evidence/cycle-4/`）及客观「工作者提案」，并将 `M-02` 标为 `待审`。
- **下一圈（`c=4`）可二元判定预期**：
  1. 完整门禁 `bash scripts/ci.sh`（含 `moon fmt --check`、`.mbti` `native`/`js` 零漂移零分叉、`src/core wasm-gc`、`native` 与 `js` 全量测试及 `AXIOM_Q06_SNAPSHOT` 三项哈希零漂移）在代码检查点干净克隆上退出 `0`，且既有测试零删减。
  2. `REQ-06`（真实 PG `pgvector 0.8.6` `include_distance_as` + `find_page(Offset, include_total=true)` + `DataPolicy.attribute_query` + `HnswIterativeScan` 召回对照 + SQLite 负控）与 `REQ-07`（SQLite + PG 双库双目标 $N \ge 20, K = 3$ 实证 `3` 条 SQL、复合键、`NULL`、视图、`@secret` 剥离）全部先红后绿测试 100% 通过。
  3. `c=4` 验收通过后，`progress`（`剩余未闭合编号要求数(down)`）由 `5` 降至 `3`，`R-05` 退休（`risks: 5/5`），`M-02` 转为 `已完成`（`milestones: 2/3`），契约 `C-02` 通过并推进至 `M-03-S1`。
- **预计投入**：工作者约 `30–40` 分钟 + 验收者约 `12–18` 分钟。

## 门禁

- **当前应红（`M-02-S2` 新建先红后绿回归测试目标）**：PG `pgvector` 距离虚拟列投影与 `HnswIterativeScan`（`Off` vs `RelaxedOrder`/`StrictOrder` 召回悬崖对照、`find_page(Offset, include_total=true)`、`DataPolicy.attribute_query` 裁剪、`Keyset`/非法 alias/SQLite `Unsupported` 负控）测试，以及双库 `EquiJoinLookupSpec` / `hydrate_equi_joins` / `hydrate_lookups`（$N \ge 20, K = 3$ SQL 计数 = `3`、0 有效键 = `0`、复合键、`NULL`、视图、`@secret` 脱敏、Fail-Fast 负控）测试。
- **本步完成应绿（`M-02` `待审` 完整验收门禁）**：
  - `bash scripts/ci.sh`（`[0/6]..[6/6]` 全部退出 `0`，涵盖 `moon fmt --check`、`moon info` + `moon info --target js` `.mbti` 零分叉、`wasm-gc`/`native`/`js` 全部测试）
  - `AXIOM_Q06_SNAPSHOT` 三项哈希零漂移核对。
- **不得退化**：基线 `fa73413` 全部既有测试（`wasm-gc 58`、`native 582`、`js 581`）、`M-01`（`10` 项）与 `M-02-S1`（`9` 项）全部回归测试零删减、零新增失败；`AXIOM_Q06_SNAPSHOT` 三项哈希零漂移；`src/core` 零 FFI；`origin/main` 与 `/Users/camus/Work/fluxionlab/axiom` 零触碰。

## 工作者提案

- **本步与检查点提交**：
  - 步骤：`M-02-S2`（覆盖 `REQ-06`、`REQ-07`、`R-05`；里程碑 `M-02` 已标为 `待审`）
  - 代码检查点提交：`5683486`（分支 `axiom-v21-schema-codec-and-rich-read`，已推送 `origin`）
- **修改与新增文件清单**（`16` 个代码/接口文件）：
  - 存储层（`src/storage/`）：
    - `src/storage/types.mbt`（新增 `HnswIterativeScan`、`EquiJoinLookupSpec` 及 `EquiJoinLookupSpec::new`）
    - `src/storage/sql_compiler.mbt`（新增 `hnsw_iterative_scan_sql`、`validate_distance_alias`、`find_first_distance_order_by`、`compile_distance_select_projection`、`decode_virtual_distance_value`，更新 `build_select_sql_for_props`）
    - `src/storage/er_storage.mbt`（`find_with_query_fn` / `find_in_tx` / `find_one_in_tx` / `find` / `find_one` 支持 `include_distance_as~` 与 `iterative_scan~`）
    - `src/storage/rich_queries.mbt`（`compile_find_sql` / `find_page_with_query_fn` / `find_page_in_tx` / `find_page` 支持 `include_distance_as~` 与 `iterative_scan~` 及 `Offset` `include_total` 虚拟列偏移对齐）
    - `src/storage/equi_join_hydration.mbt`（新增 `ERStorage::hydrate_equi_joins` / `ERStorage::hydrate_equi_joins_in_tx`）
    - `src/storage/pkg.generated.mbti`（`moon info` 自动更新）
    - `src/storage/v21_vector_distance_and_iterative_scan_test.mbt`（新增 `REQ-06` / `R-05` 存储层与真实 PG `pgvector` 测试，2 测）
    - `src/storage/v21_equi_join_hydration_test.mbt`（新增 `REQ-07` SQLite + PG 双库批量水合与 SQL 计数测试，2 测）
  - 运行期层（`src/runtime/`）：
    - `src/runtime/transaction_retry.mbt`（`GetQueryOptions` 及 `GetQueryOptions::new` 新增 `include_distance_as`、`iterative_scan`）
    - `src/runtime/read_query.mbt`（`ReadExecutor::{find_records,find_one,find_page,hydrate_lookups}`、`redact_equi_join_lookups`、`is_property_path_secret`、`Controller::execute_get_query_with_audit_ids`）
    - `src/runtime/controller.mbt`（`Controller::{find_records,find_one,find_page,hydrate_lookups}`、`ConditionCheckContext::{find_page,hydrate_lookups}`、`ActionWriteContext::{find_page,hydrate_lookups}`）
    - `src/runtime/post_commit.mbt`（`AfterDispatchContext`/`PostCommitContext`/`SideEffectContext` 的 `find_page` 与 `hydrate_lookups`）
    - `src/runtime/business_transaction.mbt`（`BusinessTransactionScope`/`StorageTransactionScope` 的 `find_page` 与 `hydrate_lookups`）
    - `src/runtime/audit.mbt`（`TransactionalAuditContext::{find_page,hydrate_lookups}`）
    - `src/runtime/pkg.generated.mbti`（`moon info` 自动更新）
    - `src/runtime/v21_vector_and_lookup_hydration_test.mbt`（新增 `REQ-06` PG `GetQueryOptions`/`DataPolicy`/`TransactionalAudit`/`@secret` 向量防护 + SQLite 负控与 `REQ-07` 双库 6 个 runtime 上下文水合与脱敏测试，3 测）
- **执行的验证命令与退出码**：
  - `moon test --target native src/storage/v21_vector_distance_and_iterative_scan_test.mbt src/storage/v21_equi_join_hydration_test.mbt src/runtime/v21_vector_and_lookup_hydration_test.mbt`：退出 `0`（`7/7`）
  - `NODE_PATH="$PWD/node_modules" moon test --target js src/storage/v21_vector_distance_and_iterative_scan_test.mbt src/storage/v21_equi_join_hydration_test.mbt src/runtime/v21_vector_and_lookup_hydration_test.mbt`：退出 `0`（`7/7`）
  - `bash scripts/ci.sh`（日志 `docs/axiom-v21-schema-codec-and-rich-read/evidence/cycle-4/m02_s2_ci.txt`，在提交 `5683486` 上执行）：退出 `0`（耗时 `2m28s`）：
    - `[1/6] moon fmt --check`：退出 `0`
    - `[2/6] moon info` + `.mbti` `native`/`js` 零漂移零分叉：退出 `0`
    - `[3/6] moon check --deny-warn --target native` & `--target js`：退出 `0`
    - `[4/6] src/core --target wasm-gc`：`62/62` 通过，`0` 失败
    - `[5/6] moon test --target native`：`608/608` 通过，`0` 失败（较 `c=3` `601` 净增 `7`）
    - `[6/6] moon test --target js`：`607/607` 通过，`0` 失败（较 `c=3` `600` 净增 `7`）
    - `AXIOM_Q06_SNAPSHOT` 三项哈希（`v1_model_hash=3341b4f1603726b0f30e4f005e3418138f75c0f9b0baf4f432bfd50896feea2f`、`v2_model_hash=3979ad27ff7e6dbc9194379f349431b96a15c8905c80bce41cfc1f801410c92d`、`diff_hash=b7123ddbea02cabf26d3afff0edf3d965b34d891a2652259fc62725cbd4e62cf`）：零漂移
  - `rg -n "\bextern\b" src/ --glob '!src/driver/**' --glob '!**/*.mbti'`：0 命中
- **进度量本步自测参考值**：`剩余未闭合编号要求数(down)` 预期由 `5` 降至 `3`（剩余 `REQ-08`、`REQ-09`、`REQ-10` 归属 `M-03`；最终记账由第 4 圈验收者独立核验）。
- **实际投入**：约 `26` 分钟。
- **下一步请求**：请第 4 圈验收者在提交 `5683486` 的干净克隆上独立核验 `M-02-S2` 与里程碑 `M-02`（`待审`），核验通过后推进至 `M-03-S1`。
- **向主 agent 提过的问题及回答**：无。
