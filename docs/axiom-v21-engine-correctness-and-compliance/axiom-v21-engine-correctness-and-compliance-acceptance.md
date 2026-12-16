# 验收记录：axiom-v21-engine-correctness-and-compliance

## 未闭合缺陷

无（`M-03-S1` 检查点 `d27feef` 独立复验通过：`REQ-07`、`REQ-08` 已闭合，风险 `R-05` 已实证退休，当前 `M-03` 保持 `开放` 等待 `M-03-S2` 闭合 `REQ-09` 与 `R-04`）。

## 根因与范围

- **本圈（`c=5` / `M-03-S1` 验收）独立复验结果**：`0` 实现缺陷、`0` 验证缺口；在干净克隆 `/tmp/axiom-accept-axiom-v21-engine-correctness-and-compliance-c5`（检出 `d27feef`，验后已清理）独立完成全部复验（完整日志见 `docs/axiom-v21-engine-correctness-and-compliance/evidence/cycle-5/verifier_c5.txt`）：
  - **三目标受影响包门禁一次全绿**（墙钟 `2m20s`，退出码 `0`）：
    - `[1]` `moon fmt --check` 通过；
    - `[2]` `moon info` native/js `.mbti` 零漂移零分叉通过；
    - `[3]` `moon check --deny-warn`（`native` / `js` / `core wasm-gc`）零警告通过；
    - `[4]` `moon test --target wasm-gc ./src/core` `45/45` 通过；
    - `[5]` `moon test --target native ./src/core ./src/storage ./src/runtime ./src/computations ./src/migration ./src` `445/445` 通过（含 `AXIOM_V2_PERCEUS:iters=200,dispatches=800`）；
    - `[6]` `NODE_PATH="$PWD/node_modules" moon test --target js ./src/core ./src/storage ./src/runtime ./src/computations ./src/migration ./src` `445/445` 通过；
    - `AXIOM_Q06_SNAPSHOT` `v1_model_hash=3341b4f1603726b0f30e4f005e3418138f75c0f9b0baf4f432bfd50896feea2f`、`v2_model_hash=3979ad27ff7e6dbc9194379f349431b96a15c8905c80bce41cfc1f801410c92d` 与基线完全一致（`R-04` `auto_create_host`/`allow_implicit_cas_paths` 非默认编码零漂移实证通过）。
  - **4 项独立负向变异控制实证判别力**（`evidence/cycle-5/verifier_c5.txt`）：
    - `MC1`（`scheduler.mbt` 退化 `DataBased` 非空 `default_value` 初算为仅检查 `None | Some(Null)`）：`v21_ivm_auto_host_and_rsm_cas_test.mbt` 失败 1/4（line 274 精确捕获）；
    - `MC2`（`agg_common.mbt` 禁用 `can_auto_create`）：`v21_ivm_auto_host_and_rsm_cas_test.mbt` 失败 2/4（9 算子矩阵 line 676 与 PG 双连接并发 line 1086 均精确捕获）；
    - `MC3`（`record_state_machine.mbt` 恢复缺失/`Null` 路径回退读 `host_rec.get(prop)`）：`v21_ivm_auto_host_and_rsm_cas_test.mbt` 失败 1/4（line 1279 精确捕获）；
    - `MC4`（`compile.mbt` 禁用 `enforce_explicit_rsm_cas_paths` 检查）：`v21_ivm_and_rsm_compile_test.mbt` 失败 1/3（line 549 精确捕获）。
  - **风险 `R-05` 退休独立并发稳定性复验**：在真实 PostgreSQL（`127.0.0.1:55439`）下，独立连续复跑 `v21_ivm_auto_host_and_rsm_cas_test.mbt` `native` 3 轮 + `js` 3 轮，6/6 全绿（17s，3 轮 × 6 并发双连接池写入 `Count`/`Summation`/`Average`/`Max`/`LatestBy` 零冲突失败、零计数漂移），风险 `R-05` 正式退休（`risks: 3/5 -> 4/5`）。
  - **静态与卫生审查**：`e142017..d27feef` 零测试删减（既有 RSM 并发测试与 fuzz 参考预言机正确对齐 REQ-08 Fail-Closed 语义）、零 `NestedDispatch`、零 Perceus 环、非测试生产源码术语 100% 干净；发现 3 个新增测试文件头部注释/测试标题含内部轮次/风险编号（`M-03-S1`、`R-04`、`R-05`），作为非阻塞整洁项纳入 `M-03-S2` 顺手替换为自解释专业技术术语。
  - **本圈结论**：`接受`（`REQ-07`、`REQ-08` 闭合，`progress: 11, 8, 7, 6, 5 -> 3`，`risks: 3/5 -> 4/5`，`cycle: 4/8 -> 5/8`，`M-03` 保持 `开放`，`next-step` 推进至 `M-03-S2`）。

## 下一步要达成的结果

- **目标步**：`M-03-S2`（属于里程碑 `M-03`，覆盖 `REQ-09`、风险 `R-04` 最终退休及 `M-03` 整碑收口；完成后运行完整 `bash scripts/ci.sh` 并将 `M-03` 标为 `待审`）。
- **须成立的不变量与验收判定标准**：
  1. **`Schema::compile` 编译期缓存 `derived_fields` 消除 $O(N^2)$ 热点（`REQ-09` #1 / `D-09` #1）**：
     - `Schema::is_derived_field(rec, prop)` 与 `Schema::derived_fields()` 在编译期一次性预计算缓存（无 FFI、零 Perceus 环、通过 `src/core` `--target wasm-gc`），查询复杂度 $O(1)$，语义与原实现 100% 等价（含 `Entity` / `Relation` / 多属性 `RecordStateMachine` / `Lookup` / 外部 `ComputationBinding`）。
     - 性能基准测试：构建 45+ 实体多模块 Schema，重复调用 `build_migration_manifest` 与 `EntityToTableMap::from_schema`，实测单次耗时达到毫秒级并相对未缓存基线显著消除 $O(N^2)$ 热点（记录对比实测数据至 `evidence/cycle-6/`）。
  2. **同事务批量插入 `create_facts_batch`（`REQ-09` #2 / `D-09` #2）**：
     - 在 `ERStorage`（`create_batch_in_tx`）及 `Controller` / `ActionWriteContext` / `BusinessTransactionScope` 提供同事务批量插入 `create_facts_batch`：完整保留字段校验、`CheckConstraint`、默认值、`ExternalBlobRef` 卸载、视图事件与唯一/约束错误脱敏分类，批量写入后单次统一执行 `Scheduler::propagate_with_async_hooks` 与提交前两阶段钩子（含 `OutboxSpec` / `ExternalProcessSpec` / `ScheduledTriggerSpec`），支持空输入安全无操作与事务失败整体回滚。
     - 性能基准测试：单事务批量插入 250+ 行并在单次调度中完成 IVM 收敛，实测在 SQLite 与 PostgreSQL 上均达到毫秒级且显著快于 250 次独立单行写入调度（记录对比实测数据至 `evidence/cycle-6/`）。
  3. **`ERStorage` 跨方言行解码逻辑类型归一化全路径闭合（`REQ-09` #3 / `D-09` #3 / 性质 B2）**：
     - 普查 `src/storage/*.mbt` 全部将原始 `SqlRow` 构造为 `Record` / `RelatedRecord` / `AggregateRow` 的读回与 `RETURNING` 路径（`rg "Record::new|RelatedRecord::new|tx\.query|driver\.query" src/storage/`），确认所有实体与关系记录路径均经过列逻辑类型解码（含未别名化物理列名反查兜底、SQLite 布尔列 `0L`/`非零 Int` 归一为 `SqlValue::Bool`、`Decimal` 列统一输出 `SqlValue::Decimal`）。
     - 在 SQLite 与真实 PostgreSQL 双后端上通过 `Bool` / `Decimal` / `Float` / `Int` / `Null` 全路径（`create`、`create_batch`、`find`、`find_page`、`update`、`delete`、`find_relations`、`hydrate_relation`、`aggregate`）差分测试，返回逻辑 `SqlValue` 严格一致。
  4. **跨模块结构等价 `CustomPropertyTypeDesc` 幂等去重合并（`REQ-09` #4 / `D-09` #4）**：
     - `Schema::compile` 合并多模块（或同模块重复列表）时，同名且结构完全等价（`sqlite_type`/`postgres_type`/`args` 一致）的 `CustomPropertyTypeDesc` 幂等合并保留一份；同名但结构不一致时仍明确抛出 `SchemaError::ConflictingDeclaration`。
  5. **方言不支持索引方法优雅降级开关与默认严格负控零退化（`REQ-09` #5 / `D-09` #5，最终退休风险 `R-04`）**：
     - `IndexSpec` 支持默认 `false` 的 `skip_if_unsupported : Bool`（同步传递至 `ManagedIndexSpec` 与 `MigrationManifest` 非默认编码，默认 `false` 省略序列化以确保既有 `MigrationManifest` 与 `AXIOM_Q06_SNAPSHOT` 哈希 100% 零漂移，实证退休 `R-04`）；`ERStorage` / `ControllerConfig` / `ManagedRuntime` / `MigrationEngine` 同步支持默认 `false` 的 `ignore_unsupported_index_methods : Bool`。
     - 当 `spec.skip_if_unsupported || ignore_unsupported_index_methods` 为 `true` 时，SQLite 上安全跳过 `Hnsw`/`Gin` 等不支持索引的 DDL 创建且迁移差分对比不反复报漂移；当两者均为默认 `false` 时，既有 `v2_storage_ddl_contracts_test` 与 `MigrationEngine` `Unsupported`/`DialectCapability` 负控单测 100% 原样通过。
  6. **术语整洁顺手收口**：将 `src/core/v21_ivm_and_rsm_compile_test.mbt`、`src/computations/v21_ivm_auto_host_and_rsm_cas_test.mbt`、`src/migration/v21_manifest_non_default_wbtest.mbt` 头部注释与测试标题中的内部编排代号（`M-03-S1`、`R-04`、`R-05`）替换为自解释专业技术术语。
- **完成条件**：
  - 上述 5 项 `REQ-09` 能力与负控均具备双库（SQLite + 真实 PostgreSQL `127.0.0.1:55439`）与双目标（`native` + `js`；`src/core` 含 `wasm-gc`）回归与基准测试，B2 全路径审计清单与性能基准输出存至 `evidence/cycle-6/`。
  - 执行 `moon info && moon fmt`，核对 `src/facade.mbt` / `src/facade_test.mbt` 对齐新增公开类型/函数且 `native`/`js` `.mbti` 零分叉。
  - 完整运行 `bash scripts/ci.sh` 退出 `0`（零警告、零失败、`AXIOM_Q06_SNAPSHOT` 哈希零漂移、既有测试零删减），将设计文档 `M-03` 标为 `待审`，提交代码检查点并写入客观「工作者提案」。
- **下一圈可二元判定的预期（c=6）**：
  1. `derived_fields` 编译期缓存（45+ 实体多模块基准单次毫秒级且显著快于未缓存扫描）、`create_facts_batch`（250+ 行单事务毫秒级且完整触发 IVM 与提交前钩子）及等价 `CustomPropertyTypeDesc` 幂等合并/冲突拒绝在三目标与双库下全部通过。
  2. B2 人口全路径普查确认 `src/storage/` 零绕过解码路径且 SQLite vs PostgreSQL `Bool`/`Decimal`/`Float` 全路径差分一致；`IndexSpec.skip_if_unsupported` 与 `ignore_unsupported_index_methods` 在 SQLite 上安全降级跳过 `Hnsw`/`Gin` 且默认关闭时既有严格负控 100% 原样通过，既有 `MigrationManifest` 与 `AXIOM_Q06_SNAPSHOT` 哈希零漂移（实证退休 `R-04`）。
  3. 完整 `bash scripts/ci.sh` 在干净克隆上退出 `0`，里程碑 `M-03` 全部完成条件达成并可标为 `已完成`。
- **预计投入**：工作者 20–28 分钟，验收者 7–10 分钟（含干净克隆完整 `bash scripts/ci.sh` 与 B2 审计/变异控制）。

## 门禁

- **当前应红（`M-03-S2` 先红后绿复现目标）**：
  - `CustomPropertyTypeDesc` 跨模块等价重复声明编译测试（修复前报 `DuplicateName`）；
  - `ERStorage` 跨方言 `Bool`/`Decimal` 行解码差分测试与 `create_facts_batch` 单事务批量写入测试；
  - `IndexSpec.skip_if_unsupported` / `ignore_unsupported_index_methods` SQLite 跳过 `Hnsw`/`Gin` 测试（默认关闭仍报错负控）。
- **完成应绿（`M-03` 标 `待审` 完整门禁）**：
  - `bash scripts/ci.sh`（涵 `ensure-deps.sh`、`moon fmt --check`、`moon info` `.mbti` 零漂移零分叉、三目标 `moon check --deny-warn`、`src/core` `wasm-gc` 测试、`native` 全量测试、`js` 全量测试）。
- **不得退化**：
  - 既有全部 v2 测试、模糊测试、`M-01` / `M-02` / `M-03-S1` 新增测试、`v2_storage_ddl_contracts_test` 与 `MigrationEngine` 不支持索引严格负控测试，以及 `MigrationManifest` / `AXIOM_Q06_SNAPSHOT` 哈希零删减、零漂移、零失败。

## 工作者提案

- **检查点提交**：`940b01d`（代码、测试与 `.mbti`）
- **本步修改/新增文件清单**：
  - `src/core/schema.mbt`、`src/core/compile.mbt`、`src/core/annotations.mbt`、`src/core/pkg.generated.mbti`（`Schema` 编译期预计算并缓存 `derived_fields` / `data_based_derived_fields` / `derived_entities` / `derived_relations` / `entity_index_by_name` / `relation_index_by_name`；跨模块与同模块结构等价 `CustomPropertyTypeDesc` 幂等去重合并、结构不一致报 `ConflictingDeclaration`；`IndexSpec.skip_if_unsupported : Bool = false`）
  - `src/storage/managed_indexes.mbt`、`src/storage/table_map.mbt`、`src/storage/sql_compiler.mbt`、`src/storage/atomic.mbt`、`src/storage/er_storage.mbt`、`src/storage/pkg.generated.mbti`（`ManagedIndexSpec.skip_if_unsupported`、`is_index_method_supported`、`should_skip_managed_index`、`ERStorage::new(..., ignore_unsupported_index_methods=false)` 与 `ERStorage::setup(..., ignore_unsupported_index_methods=false)`；`normalize_value_for_column` `Bool` 任意非零 `Int` 归一与 `decode_row_to_fields` 物理列名回退、`atomic.mbt` 统一走 `decode_value_for_column`；`allocate_ids_batch_in_tx`、`ERStorage::create_batch_in_tx`、`ERStorage::create_batch`）
  - `src/runtime/controller.mbt`、`src/runtime/business_transaction.mbt`、`src/runtime/protocol.mbt`、`src/runtime/scheduler.mbt`、`src/runtime/pkg.generated.mbti`（`ControllerConfig.ignore_unsupported_index_methods`、`Controller::setup_with_mode(..., ignore_unsupported_index_methods=false)`；`Controller`/`ActionWriteContext`/`BusinessTransactionScope`/`StorageTransactionScope` `create_facts_batch`；`Scheduler` `record_created` $O(1)$ 去重索引与 `ComputationHandle::compute_batch_incremental` 默认方法 `= _`）
  - `src/computations/agg_common.mbt`、`src/computations/count.mbt`、`src/computations/summation.mbt`（`try_coalesce_int_create_batch_delta` 单次批次聚合下推）
  - `src/migration/manifest.mbt`、`src/migration/ddl_executor.mbt`、`src/migration/setup_acceptance.mbt`、`src/migration/migrate.mbt`、`src/migration/recompute_executor.mbt`、`src/migration/pkg.generated.mbti`（`ManagedIndexManifest.skip_if_unsupported` 默认 `false` 省略序列化与 JSON 往返；`MigrationEngine::new(..., ignore_unsupported_index_methods=false)` 与 DDL/目录验收/能力校验同步透传）
  - `src/facade.mbt`、`src/pkg.generated.mbti`（重导出 `is_index_method_supported`、`should_skip_managed_index`）
  - 新增/更新测试文件：`src/core/v21_schema_cache_and_custom_types_test.mbt`、`src/storage/v21_decode_fallback_wbtest.mbt`、`src/storage/v21_cross_dialect_decode_and_batch_test.mbt`、`src/migration/v21_schema_perf_and_index_degradation_wbtest.mbt`、`src/v21_batch_create_and_facade_test.mbt`、`src/storage/v2_storage_ddl_contracts_test.mbt`、`src/migration/v2_modular_migration_contract_wbtest.mbt`；术语清理：`src/core/v21_ivm_and_rsm_compile_test.mbt`、`src/computations/v21_ivm_auto_host_and_rsm_cas_test.mbt`、`src/migration/v21_manifest_non_default_wbtest.mbt`
- **实际投入**：约 45 分钟（含基线基准测速、批次 IVM 合并优化与完整 `bash scripts/ci.sh`）
- **执行的验证命令与退出码**：
  - 缓存前 48 实体基准（`evidence/cycle-6/baseline_red_and_perf.txt`）：`native` `total_ms=650`（`avg_ms=65`），`js` `total_ms=494`（`avg_ms=49`），`hash=a014ef76b4c9049ff07f804a492a023807081245b2fd4914673417f56b2fe1b3`
  - 缓存后 48 实体基准（`evidence/cycle-6/after_derived_fields_cache_perf.txt` & `full_ci.txt`）：`native` `total_ms=181..197`（`avg_ms=18..19`），`js` `total_ms=128..132`（`avg_ms=12..13`），`hash` 一致
  - 260 行单事务 `create_facts_batch` 基准（`evidence/cycle-6/batch_260_perf.txt` & `full_ci.txt`）：
    - 独立运行：`native` SQLite `batch_ms=2` vs `single_260_ms=22`、PG `batch_ms=6` vs `single_260_ms=275`；`js` SQLite `batch_ms=3` vs `single_260_ms=34`、PG `batch_ms=8` vs `single_260_ms=307`
    - 并发全量 CI 运行：`native` SQLite `2ms vs 21ms`、PG `17ms vs 3716ms`；`js` SQLite `3ms vs 48ms`、PG `28ms vs 4006ms`
  - B2 全路径普查清单：`docs/axiom-v21-engine-correctness-and-compliance/evidence/cycle-6/b2_decode_audit.txt`
  - 完整门禁 `bash scripts/ci.sh`（commit `940b01d`，日志 `docs/axiom-v21-engine-correctness-and-compliance/evidence/cycle-6/full_ci.txt`）：退出码 `0`（`moon fmt --check` 通过、`.mbti` 零漂移零分叉、`moon check --deny-warn` 三目标零警告、`src/core` `wasm-gc` `48/48`、`native` `530/530`、`js` `529/529`、`AXIOM_Q06_SNAPSHOT` `v1_model_hash=3341b4f1603726b0f30e4f005e3418138f75c0f9b0baf4f432bfd50896feea2f` / `v2_model_hash=3979ad27ff7e6dbc9194379f349431b96a15c8905c80bce41cfc1f801410c92d` 零漂移）
- **进度量本步实测值及来源**：待验收者独立复验确认 `REQ-09` 闭合与 `R-04` 退休后更新（当前候选 `2`，对应 `M-04` 的 `REQ-10`、`REQ-11`）。
- **里程碑状态**：已将设计文档 `M-03` 标为 `待审`。
- **下一步/复评/换量请求**：请独立验收者执行圈 `c=6` 复验（含 `M-03` 整碑完整门禁与 `R-04` 退休核验），通过后推进至 `M-04-S1`。
- **向主 agent 提过的问题及回答**：无。
