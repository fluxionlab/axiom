# 验收记录：Axiom v2.1 Schema 驱动编解码、幂等重放保留与丰富只读查询下推（Q-03）

## 未闭合缺陷

无（第 2 圈 `M-01-S2` 与里程碑 `M-01` 全量复验在代码提交 `abcc6c8` 的干净克隆上独立通过，结论：**接受**；`REQ-01`、`REQ-02`、`REQ-03` 全部闭合，契约 `C-01` 通过，风险 `R-04` 已退休，`M-01` 已转为 `已完成`，当前进入 `M-02` 的第一步 `M-02-S1`）。

- **非阻塞观察（供后续参考，不阻塞 `M-01`）**：
  1. 沿用第 1 圈 2 条非阻塞观察（`schema_codec.mbt` 手工构造 `repr=None` 数值秘密字面量提取及视图别名 `require_non_null_fields`）。
  2. `src/runtime/idempotency.mbt` 在持久化 `result_json` 时采用 `$`-前缀线协议键与字段级 `redact_mutation_events` + `sanitize_idempotency_text_value`（深度 ≤ 8 的嵌套 JSON 秘密键/值清理），避免了外层 `redact_json_string_secrets` 与实体秘密列名（如 `t`/`v`/`fields`/`record`）冲突，且已在 `v21_idempotency_replay_test.mbt` 中通过线协议键碰撞回归测试实证。

## 根因与范围

- **第 2 圈独立复验结论与证据**（`docs/axiom-v21-schema-codec-and-rich-read/evidence/cycle-2/c2_acceptance_clean_clone.txt`）：
  - 在代码提交 `abcc6c8` 的干净克隆上独立执行 `M-01` 全量门禁 `bash scripts/ci.sh`（耗时 `2m30s`，退出 `0`）：
    - `[1/6] moon fmt --check`：退出 `0`。
    - `[2/6] moon info` + `moon info --target js` `.mbti` 校验：退出 `0`（零漂移、零目标分叉）。
    - `[3/6] moon check --deny-warn --target native` & `--target js`：均退出 `0`。
    - `[4/6] src/core --target wasm-gc`：`58/58` 通过，`0` 失败。
    - `[5/6] moon test --target native`：`592/592` 通过，`0` 失败（基线 `fa73413` 为 `582`，`c=1` 净增 `6` -> `588`，`c=2` 净增 `4` -> `592`，既有测试零删减）。
    - `[6/6] NODE_PATH="$PWD/node_modules" moon test --target js`：`591/591` 通过，`0` 失败（基线 `581`，净增 `10`，覆盖 SQLite 与真实 PostgreSQL `127.0.0.1:55439`）。
    - `AXIOM_Q06_SNAPSHOT` 三项哈希在 SQLite 与 PostgreSQL、`native` 与 `js` 上均与基线完全一致（`v1_model_hash=3341b4f1603726b0f30e4f005e3418138f75c0f9b0baf4f432bfd50896feea2f`、`v2_model_hash=3979ad27ff7e6dbc9194379f349431b96a15c8905c80bce41cfc1f801410c92d`、`diff_hash=b7123ddbea02cabf26d3afff0edf3d965b34d891a2652259fc62725cbd4e62cf`）。
    - Perceus 内存稳定性压测（`AXIOM_V2_PERCEUS`、`AXIOM_V21_POSTCOMMIT_PERCEUS`、`AXIOM_V21_MANAGED_WORKER_PERCEUS`）、`AXIOM_Q08_TABOO_FUZZ`（`3960/3960`）与全部 7 项 PG 并发测试全绿。
  - 对抗性代码与全仓同类入口核查：
    - 穷尽检索全仓 `AlreadySucceeded`、`DispatchIdempotencyState::Succeeded`、`finish_dispatch_idempotency_in_tx`，确认全部 3 条写交互派发入口（`Controller::dispatch`、`Controller::dispatch_event_source`、`BusinessTransactionScope::dispatch` 同事务与跨事务重放，以及 `Controller::dispatch_internal`）无遗漏闭合。
    - 逐行审计 `src/runtime/idempotency.mbt`、`src/runtime/controller.mbt`、`src/runtime/business_transaction.mbt`、`src/runtime/compliance.mbt` 与 `src/runtime/read_query.mbt`：确认 `parse_idempotency_int64` 全 64 位有符号边界（含 `Int64::min` / `Int64::max`）溢出安全、`Decimal` 精确值与 `scale` 无损还原、`Bytes`/`Bool`/`Float`/`Null`/`Text` 及嵌套 `relations`/`nested_nodes` 无损往返；确认重放路径不重复执行动作、`after_dispatch`、`before_commit`/`after_commit`、`post_commit`、`RecordMutationSideEffect`、telemetry、blob reclaim 或 retention；确认 `_DispatchIdempotency_.result_json` / `context_json` 落盘前对顶层字段、`old_record`、嵌套关联与嵌套 JSON 字符串均剥离/清理 `@secret` 与 `@secretPii` 明文且保留非 secret `@pii`；确认不含 `"mutations"` 键的历史旧行向后兼容返回 `mutations = []`。
    - 架构红线（B3 阶段核查）：`src/core` 零修改、全仓 `src/driver/` 外 0 `extern`、既有测试 0 删减、新增源码术语卫生干净、无 Perceus 引用环、`origin/main` 与 `/Users/camus/Work/fluxionlab/axiom` 零触碰。
- **实现缺陷与逃逸记录**：无（`0` 阻塞缺陷）。

## 下一步要达成的结果

- **当前步骤**：`M-02-S1`（归属里程碑 `M-02`，覆盖 `REQ-04`、`REQ-05`，退休风险 `R-03`；完成后 `M-02` 保持 `开放`，待 `M-02-S2` 闭合 `REQ-06`、`REQ-07`、退休 `R-05` 后再标 `待审`）。
- **必须成立的不变量与输入范围**：
  1. **`@core.BoolExp` 与 `@storage.MatchExp` 跨实体 `Exists`/`NotExists` 扩展与编译校验（`REQ-04`）**：
     - `@core.BoolExp` 与 `@storage.MatchExp` 新增 `Exists(target_entity~, join_pairs~, filter~)` 与 `NotExists(target_entity~, join_pairs~, filter~)`（复用 `@core.KeyEquiJoinPair`，`host_property` 为外层实体属性、`source_property` 为 `target_entity` 属性），提供对应便捷构造器与 `bool_exp_to_match_exp` 无损转换。
     - `BoolExp::referenced_keys()` 对 `Exists`/`NotExists` **仅收集外层实体的 `join_pairs[i].host_property`**，绝不把 `target_entity` 的列混入外层引用键。
     - `Schema::compile` 静态校验：`target_entity` 必须已声明（支持 `Entity`、`FilteredEntity`、`MergedEntity`）；`join_pairs` 必须非空；每对 `host_property`（外层实体已知时）与 `source_property` 必须在对应实体上合法存在；递归校验 `filter` 在 `target_entity` 上合法；在纯单行/DDL 及关系边作用域上下文（`IndexSpec.where_clause`、`RecordStateMachineSpec.initial_state_rules`、`RecordStateTransferSpec.host_match`、`ExternalProcessSpec.settle_host_match`、`FilteredRelationSpec.match_exp`）明确 Fail-Closed 拒收 `Exists`/`NotExists`。
  2. **Pass 5 二级索引自动合成、B1 全仓 21 生产文件闭合与 `MigrationManifest` 闭环（`REQ-04`，退休 `R-03`）**：
     - Pass 5 对 `Exists`/`NotExists`（含 `And`/`Or`/`Not` 任意嵌套）在 `target_entity`（展开至物理基表）自动合成以去重 `join_pairs` `source_property` 列为前导的缺失二级索引候选（并与内层 `filter` 过滤列协同去重），并递归提取内层 `HierarchyMatch`/`Exists`/`NotExists` 索引候选。
     - 100% 闭合全仓 7 子包 B1 人口 `21` 个生产文件：`19` 处穷尽 AST 匹配文件通过 `moon check --deny-warn`（`native` + `js` + `src/core wasm-gc`）零警告；`2` 处 `_ =>` 通配符文件显式补齐分支并附专项回归单测——① `src/migration/dependency_graph.mbt`（`extract_bool_exp_atom_keys`）显式提取 `Exists`/`NotExists` 全部 `join_pairs[i].host_property`；② `src/storage/filtered_views.mbt`（`compile_relation_match_exp_with_aliases`）显式匹配 `MatchExp::Exists`/`NotExists` 并抛出 `StorageError::InvalidQuery`（与 `Schema::compile` 双重 Fail-Closed，绝不静默编译为 `1 = 1`）。
     - `MigrationManifest` 的 `encode_bool_exp` / `decode_bool_exp_json` 完整支持 `Exists`/`NotExists` 往返及畸形 JSON 负控拒收，且不改变既有变体编码，确保 `AXIOM_Q06_SNAPSHOT` 三项哈希零漂移。
  3. **`ERStorage` 单条参数化 SQL 半连接/反连接下推（`REQ-05`）**：
     - `is_local_only_match_exp` 对 `Exists`/`NotExists` 返回 `false`，严禁退化为内存全表过滤。
     - 单条参数化 `EXISTS` / `NOT EXISTS` SQL 下推支持：`FilteredEntity`/`MergedEntity` 目标视图条件自动合取、嵌套 `HierarchyMatch`（`WITH RECURSIVE` CTE）、多层嵌套 `Exists`/`NotExists`、SQLite 跨标度 `Decimal` 连接对齐、顺序递增参数占位符（通过 `validate_compiled_sql`），统一贯通 `find`/`find_page`/`count`/`aggregate`/`update`/`delete`/`DataPolicy`/`AdmissionSnapshot.MatchLock`。
     - 在 SQLite 与真实 PostgreSQL（`127.0.0.1:55439` `@driver.with_isolated_pg_db`）、`native` 与 `js` 上以 `CountingDriver` 实证单条参数化 SQL（SQL 计数 = `1`）。
  4. **架构红线与接口卫生**：
     - `src/core` 零 FFI 通过 `--target wasm-gc`；零 Perceus 引用环；零越界 `extern`；术语卫生干净；既有测试零删减；`moon fmt --check` 与 `moon info`（`native`/`js` `.mbti` 零漂移零分叉）全绿；检查点提交推送至 `origin axiom-v21-schema-codec-and-rich-read`（严禁触碰 `main` 与 `/Users/camus/Work/fluxionlab/axiom`）。
- **判定标准与完成条件**：
  - `moon check --deny-warn --target wasm-gc ./src/core && moon test --target wasm-gc ./src/core` 退出 `0`；
  - `moon fmt --check`、`moon info`（`native`/`js` `.mbti` 零漂移零分叉）、`moon check --deny-warn --target native && moon check --deny-warn --target js` 退出 `0`；
  - `moon test --target native -p fluxionlab/axiom/core -p fluxionlab/axiom/storage -p fluxionlab/axiom/runtime -p fluxionlab/axiom/migration` 与 `NODE_PATH="$PWD/node_modules" moon test --target js -p fluxionlab/axiom/core -p fluxionlab/axiom/storage -p fluxionlab/axiom/runtime -p fluxionlab/axiom/migration` 100% 通过（覆盖先红后绿双库/三目标回归测试、Pass 5 索引实证、2 处通配符文件专项单测、`MigrationManifest` 往返+畸形 JSON 负控、`CountingDriver` SQL 计数 = `1` 实证与 `AXIOM_Q06_SNAPSHOT` 三项哈希零漂移核对）；
  - 产出代码检查点提交、验证日志（`evidence/cycle-3/`）及客观「工作者提案」，`M-02` 保持 `开放`。
- **下一圈（`c=3`）可二元判定预期**：
  1. `src/core` `--target wasm-gc`、全仓 `moon check --deny-warn --target native|js` 与 `.mbti` `native`/`js` 零分叉检查退出 `0`，B1 21 个生产文件（含 `dependency_graph.mbt` 与 `filtered_views.mbt` 专项单测）全部闭合且 `AXIOM_Q06_SNAPSHOT` 三项哈希零漂移。
  2. `REQ-04` 与 `REQ-05` 新增测试（编译校验正负控、Pass 5 目标列索引合成、`MigrationManifest` 往返、双库 `Exists`/`NotExists` 含嵌套 `HierarchyMatch`/视图/跨标度 `Decimal`/`DataPolicy`/`MatchLock` 与 `CountingDriver` SQL 计数 = `1`）在 SQLite + PostgreSQL（`55439`）、`native` + `js` 下 100% 通过且既有测试零删减。
  3. `c=3` 验收通过后，`progress`（`剩余未闭合编号要求数(down)`）由 `7` 降至 `5`，`R-03` 退休（`risks: 4/5`），`M-02` 保持 `开放` 推进至 `M-02-S2`。
- **预计投入**：工作者约 `25–35` 分钟 + 验收者约 `10–15` 分钟。

## 门禁

- **当前应红（`M-02-S1` 新建先红后绿回归测试目标）**：`BoolExp`/`MatchExp` `Exists`/`NotExists` 编译正负控与 Pass 5 目标列索引测试、`dependency_graph.mbt` 键提取与 `filtered_views.mbt` Fail-Closed 专项测试、`MigrationManifest` `Exists`/`NotExists` 往返与畸形 JSON 负控、以及 SQLite + PostgreSQL 双库 `Exists`/`NotExists` 单条参数化 SQL（`CountingDriver` 计数 = `1`，含嵌套 `HierarchyMatch`/视图/跨标度 `Decimal`/`DataPolicy`/`MatchLock`）测试。
- **本步完成应绿（`M-02-S1` 局部验收门禁）**：
  - `moon fmt --check`
  - `moon info` 与 `moon info --target js`（`.mbti` 零漂移零分叉）
  - `moon check --deny-warn --target wasm-gc ./src/core && moon test --target wasm-gc ./src/core`
  - `moon check --deny-warn --target native && moon check --deny-warn --target js`
  - `moon test --target native -p fluxionlab/axiom/core -p fluxionlab/axiom/storage -p fluxionlab/axiom/runtime -p fluxionlab/axiom/migration`
  - `NODE_PATH="$PWD/node_modules" moon test --target js -p fluxionlab/axiom/core -p fluxionlab/axiom/storage -p fluxionlab/axiom/runtime -p fluxionlab/axiom/migration`
  - `AXIOM_Q06_SNAPSHOT` 三项哈希零漂移核对（`moon test --target native -p fluxionlab/axiom` 相关快照测试或 `migration` 确定性验证）。
- **不得退化**：基线 `fa73413` 全部既有测试（`wasm-gc 58`、`native 582`、`js 581`）及 `M-01` 已闭合的 `10` 项回归测试零删减、零新增失败；`AXIOM_Q06_SNAPSHOT` 三项哈希零漂移；`src/core` 零 FFI；`origin/main` 与 `/Users/camus/Work/fluxionlab/axiom` 零触碰。

## 工作者提案

- **步编号与代码检查点**：`M-02-S1`（归属 `M-02`，当前保持 `开放`），代码提交 `79d0c80`。
- **交付与修改文件清单（共 29 个文件，覆盖 B1 全部 21 个生产文件）**：
  - `src/core/`（4 生产 + 1 `.mbti` + 1 测试）：`bool_exp.mbt`、`schema.mbt`、`compile.mbt`、`compiler_passes.mbt`、`pkg.generated.mbti`、`v21_exists_compile_and_index_test.mbt`（新增 4 测）
  - `src/storage/`（6 生产 + 1 `.mbti` + 3 测试）：`types.mbt`、`table_map.mbt`、`sql_compiler.mbt`、`local_match_eval.mbt`、`filtered_views.mbt`（通配符 #1 显式拒收）、`schema_dialect.mbt`、`pkg.generated.mbti`、`match_semantics_fuzz_test.mbt`、`v21_exists_filtered_relation_wbtest.mbt`（新增 1 测）、`v21_exists_pushdown_test.mbt`（新增 1 测）
  - `src/runtime/`（3 生产 + 1 测试）：`admission_snapshot.mbt`、`controller.mbt`、`rsm_init.mbt`、`v21_exists_policy_and_lock_test.mbt`（新增 1 测）
  - `src/computations/`（2 生产）：`agg_common.mbt`、`expr_eval.mbt`
  - `src/async_computations/`（2 生产）：`outbox.mbt`、`scheduled_trigger.mbt`
  - `src/migration/`（4 生产 + 1 测试）：`manifest.mbt`、`recompute_executor.mbt`、`dependency_graph.mbt`（通配符 #2 显式提取 `host_property`）、`set_backfill.mbt`、`v21_exists_manifest_and_dep_graph_wbtest.mbt`（新增 2 测）
- **实际投入**：约 `22` 分钟（`2026-12-16T20:30:28Z` – `2026-12-16T20:51:51Z`）。
- **执行的验证命令、退出码与证据位置**：
  - `docs/axiom-v21-schema-codec-and-rich-read/evidence/cycle-3/m02_s1_verify.txt`（全部退出 `0`）：
    - `moon fmt --check` -> `0`
    - `moon info --target js`（`.mbti` 零漂移零分叉检查）-> `0`
    - `moon check --deny-warn --target wasm-gc ./src/core && moon check --deny-warn --target native && moon check --deny-warn --target js` -> `0`
    - `moon test --target wasm-gc ./src/core` -> `0`（`62/62`，较基线 `58` 净增 `4`）
    - `moon test --target native -p fluxionlab/axiom/core -p fluxionlab/axiom/storage -p fluxionlab/axiom/runtime -p fluxionlab/axiom/migration` -> `0`（`271/271`）
    - `NODE_PATH="$PWD/node_modules" moon test --target js -p fluxionlab/axiom/core -p fluxionlab/axiom/storage -p fluxionlab/axiom/runtime -p fluxionlab/axiom/migration` -> `0`（`271/271`）
  - `docs/axiom-v21-schema-codec-and-rich-read/evidence/cycle-3/m02_s1_snapshot_and_b1_b3.txt`（全部退出 `0`）：
    - `moon test --target native src/full_stack_parity_e2e_test.mbt` & `NODE_PATH="$PWD/node_modules" moon test --target js src/full_stack_parity_e2e_test.mbt` -> `0`（`2/2`，SQLite & PG `AXIOM_Q06_SNAPSHOT` 三项哈希：`v1_model_hash=3341b4f1603726b0f30e4f005e3418138f75c0f9b0baf4f432bfd50896feea2f`、`v2_model_hash=3979ad27ff7e6dbc9194379f349431b96a15c8905c80bce41cfc1f801410c92d`、`diff_hash=b7123ddbea02cabf26d3afff0edf3d965b34d891a2652259fc62725cbd4e62cf`）
    - B1 21 个生产文件 `Exists|NotExists` 覆盖计数 -> `21/21`
    - B3 `src/driver/` 外 `extern` 检查 -> `0`
  - `docs/axiom-v21-schema-codec-and-rich-read/evidence/cycle-3/m02_s1_comp_async_native.txt`：
    - `moon test --target native -p fluxionlab/axiom/computations -p fluxionlab/axiom/async_computations` -> `0`（`240/240`）
- **进度量本步实测值及来源**：建议由验收者独立核验后更新 `剩余未闭合编号要求数(down)` 为 `5`（闭合 `REQ-04`、`REQ-05`，退休 `R-03`，来源：上述 `cycle-3` 验证日志与提交 `79d0c80`）。
- **下一步请求**：交第 3 圈验收者独立复验提交 `79d0c80`；验收通过后推进至 `M-02-S2（REQ-06、REQ-07：向量距离投影与 hnsw.iterative_scan、KeyEquiJoin 批量关联水合，退休 R-05）`；无复评或换量请求。
- **向主 agent 提过的问题及回答**：无。
