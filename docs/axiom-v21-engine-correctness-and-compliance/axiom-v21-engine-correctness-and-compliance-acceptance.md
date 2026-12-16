# 验收记录：axiom-v21-engine-correctness-and-compliance

## 未闭合缺陷

无（`M-03-S2` 检查点 `940b01d` 与里程碑 `M-03` 全量独立复验通过：`REQ-09` 已闭合，风险 `R-04` 已实证退休，`M-03` 标为 `已完成`，全部风险 `5/5` 已退休，进入最后里程碑 `M-04` / `M-04-S1`）。

## 根因与范围

- **本圈（`c=6` / `M-03-S2` & `M-03` 整碑验收）独立复验结果**：`0` 实现缺陷、`0` 验证缺口；在干净克隆 `/tmp/axiom-accept-axiom-v21-engine-correctness-and-compliance-c6`（检出 `940b01d`，验后已清理）独立完成全部复验（完整日志见 `docs/axiom-v21-engine-correctness-and-compliance/evidence/cycle-6/verifier_c6.txt`）：
  - **完整 `bash scripts/ci.sh` 一次全绿**（墙钟 `2m31s`，退出码 `0`）：
    - `[0/6]` `ensure-deps.sh` & 隔离容器 `127.0.0.1:55439` 就绪；
    - `[1/6]` `moon fmt --check` 通过；
    - `[2/6]` `moon info` native/js `.mbti` 零漂移零分叉通过；
    - `[3/6]` `moon check --deny-warn`（`native` / `js`）零警告通过；
    - `[4/6]` `src/core` `wasm-gc` `moon check --deny-warn` 与 `moon test` `48/48` 通过；
    - `[5/6]` `moon test --target native` `530/530` 通过（含 `AXIOM_V2_PERCEUS:iters=200,dispatches=800`）；
    - `[6/6]` `NODE_PATH="$PWD/node_modules" moon test --target js` `529/529` 通过（含 `AXIOM_V2_PERCEUS:iters=200,dispatches=800`）；
    - `AXIOM_Q06_SNAPSHOT`（SQLite + PostgreSQL，native + js 共 4 组快照）`v1_model_hash=3341b4f1603726b0f30e4f005e3418138f75c0f9b0baf4f432bfd50896feea2f`、`v2_model_hash=3979ad27ff7e6dbc9194379f349431b96a15c8905c80bce41cfc1f801410c92d` 与基线 100% 一致（实证退休风险 `R-04`）。
  - **独立性能基准复验实测（干净克隆 `bash scripts/ci.sh` 与独立单测）**：
    - `PERF_DERIVED_FIELDS_48_ENTITIES`（48 实体多模块 Schema 重复构建 10 轮 `EntityToTableMap::from_schema` + `build_migration_manifest`）：`native` `total_ms=203`（`avg_ms=20`，基线 `650ms / 65ms`，提速 `3.2x`）、`js` `total_ms=139`（`avg_ms=13`，基线 `494ms / 49ms`，提速 `3.5x`），`hash=a014ef76b4c9049ff07f804a492a023807081245b2fd4914673417f56b2fe1b3` 一致；
    - `PERF_CREATE_FACTS_BATCH_260`（260 行单事务批量插入 + 单次 IVM 合并传播）：并发全量 CI 下 `native` SQLite `2ms vs 26ms`、PG `28ms vs 3676ms`（独立单跑 `5ms vs 267ms`）；`js` SQLite `4ms vs 61ms`、PG `19ms vs 4506ms`，全面达成毫秒级且数量级快于逐行独立调度。
  - **独立 B2 人口全路径普查（`src/storage/` 非测试文件）**：
    - 独立运行 `rg -n "Record::new|RelatedRecord::new|tx\.query|driver\.query" src/storage/ --glob '!*_test.mbt' --glob '!*_wbtest.mbt'` 并逐文件核对 `er_storage.mbt`、`relation_writes.mbt`、`filtered_views.mbt`、`rich_queries.mbt`、`concurrency_primitives.mbt`、`atomic.mbt`、`sql_compiler.mbt`、`idempotency.mbt`、`global_state.mbt`；确认 100% 实体/关系/`AggregateRow`/`RETURNING`/水合路径均经 `decode_row_to_fields` 或 `decode_value_for_column` 解码归一化（含 `Bool` 任意非零 `Int` 归一、物理列名回退与 `Decimal` 统一解码），零绕过路径。
  - **5 项独立负向变异控制实证判别力（`evidence/cycle-6/verifier_c6.txt`）**：
    - `MC1`（`src/core/compile.mbt` 禁用等价 `CustomPropertyTypeDesc` 幂等合并）：`v21_schema_cache_and_custom_types_test.mbt:199` 失败（1/3，`SchemaError.ConflictingDeclaration`）；
    - `MC2`（`src/storage/sql_compiler.mbt` 回退 `Bool` 非零 `Int` 归一）：`v21_decode_fallback_wbtest.mbt:6` 失败（1/1，line 43 `Some(Int(2)) != Some(Bool(true))`）；
    - `MC3`（`src/storage/managed_indexes.mbt` 强制 `should_skip_managed_index` 返回 `false`）：`v21_schema_perf_and_index_degradation_wbtest.mbt:177` 失败（1/3，`MigrationError.InstallFailed`）；
    - `MC4`（`src/migration/manifest.mbt` 始终序列化 `skip_if_unsupported`）：`v21_schema_perf_and_index_degradation_wbtest.mbt` 失败 2/3（line 116 哈希漂移 + line 163 省略断言失败，实证 `R-04` 保护判别力）；
    - `MC5`（`src/runtime/controller.mbt` `Controller::create_facts_batch` 跳过 Phase 1 与 `before_commit`）：`v21_batch_create_and_facade_test.mbt:316` 失败（1/3，line 187 `0 != 3` Outbox 行数不符）。
  - **静态与卫生审查**：`d27feef..940b01d` 零测试删减（总测试数较基线 `478 -> 530` native / `529` js）、既有 `v2_storage_ddl_contracts_test.mbt` 与 `v2_modular_migration_contract_wbtest.mbt` 仅补结构体字面量字段 `skip_if_unsupported: false` 且负控断言 100% 完整、零 `NestedDispatch` 新增、零 Perceus 环、`M-03-S1` 3 处内部代号注释/标题已清理干净且 `940b01d` 全部新增代码/测试零内部编排代号。
  - **本圈结论**：`接受`（`REQ-09` 闭合，风险 `R-04` 退休 `risks: 4/5 -> 5/5`，里程碑 `M-03` 标为 `已完成` `milestones: 2/4 -> 3/4`，`current-milestone: M-03 -> M-04`，`progress: 11, 8, 7, 6, 5, 3 -> 2`，`cycle: 5/8 -> 6/8`，`next-step` 推进至 `M-04-S1`）。

## 下一步要达成的结果

- **目标步**：`M-04-S1`（属于里程碑 `M-04`，覆盖 `REQ-10` 与 `REQ-11`，完成后将 `M-04` 标为 `待审` 并交由独立验收者在 `origin/axiom-v2-1` 干净克隆上做终验）。
- **须成立的不变量与验收判定标准**：
  1. **B3 公开 API `@axiom` 门面全量重导出与 `.mbti` 零分叉（`REQ-10`）**：
     - 对照基线提交 `95f31731861e8ecafcb2cc8873753e72a65f6ad7..HEAD` 在 7 个子包 `src/*/pkg.generated.mbti` 中全部新增/扩展的公开类型、变体、构造器与函数（包括但不限于 `LockRecordTarget`、`PiiErasureHookContext`、`PiiErasureSnapshot`、`FieldSensitivity::SecretPii`、`CompileOptions::strict`、`CompileOptions::new`、`IndexSpec::new(skip_if_unsupported=...)`、`ControllerConfig::new(ignore_unsupported_index_methods=...)`、`MigrationEngine::new(ignore_unsupported_index_methods=...)`、`ComputationBinding::new(auto_create_host=...)`、`RecordStateMachineSpec::new(allow_implicit_cas_paths=...)`、`is_index_method_supported`、`should_skip_managed_index`、`create_facts_batch`、`lock_records` 等），确认所有应面向外部暴露的新增符号均已在 `src/facade.mbt` 完整重导出并在 `src/facade_test.mbt`（或根包门面测试）中得到编译与行为覆盖。
     - 执行 `moon info && moon fmt`，核验 `src/**/pkg.generated.mbti` 在 `native` 与 `js` 下零漂移、零分叉，且 `src/core` 保持零 FFI 并通过 `--target wasm-gc`。
  2. **架构红线与术语卫生终检（`REQ-10`）**：
     - 确认相对基线 `95f3173` 零新增 `NestedDispatch`、零 Perceus 引用计数环、零跨层反向依赖、零外部只读仓库修改、零既有测试删减；顺手核对测试标题/注释术语自解释性（可选清理 `M-02-S1` 遗留的少量 `REQ-05`/`REQ-06` 测试标题前缀为纯专业技术术语）。
  3. **合入集成分支 `axiom-v2-1`（`REQ-11`）**：
     - 执行 `git fetch origin && git merge --no-edit origin/axiom-v2-1`（严禁 rebase，如有冲突按仓库规则解决且共享台账/清单取并集）。
     - 在合并后的分支上运行完整 `bash scripts/ci.sh` 退出 `0`（留存完整日志与 B3 门面清查清单至 `evidence/cycle-7/`）。
     - 推送分支至 `origin axiom-v21-engine-correctness-and-compliance`，通过 `gh pr create --base axiom-v2-1 --fill` 创建指向 `axiom-v2-1` 的 PR 并经 `gh pr merge --merge` 合入 `origin/axiom-v2-1`（**严禁向 `main` 提 PR 或合并**），验证 `git fetch origin && git merge-base --is-ancestor <code_commit> origin/axiom-v2-1` 退出 `0`。
- **完成条件**：
  - B3 门面重导出与 `src/facade_test.mbt` 覆盖清单完整并存至 `evidence/cycle-7/`；
  - 合并最新 `origin/axiom-v2-1` 后完整 `bash scripts/ci.sh` 退出 `0`；
  - PR 已合并至 `origin/axiom-v2-1`（目标基分支确认为 `axiom-v2-1` 而非 `main`），记录 PR 号、合并提交 SHA 与验证输出，将设计文档 `M-04` 标为 `待审` 并写入客观「工作者提案」。
- **下一圈可二元判定的预期（c=7）**：
  1. B3 全仓 `95f3173..HEAD` 新增公共符号在 `src/facade.mbt` 零遗漏重导出且 `src/facade_test.mbt` 通过，`moon fmt --check` 与 `moon info` native/js `.mbti` 零分叉。
  2. 目标 PR 已成功合入 `origin/axiom-v2-1`（`gh pr view` 确认 `baseRefName == "axiom-v2-1"` 且 `state == "MERGED"`，`main` 未被触碰）。
  3. 独立验收者在 `origin/axiom-v2-1` 干净克隆上运行完整 `bash scripts/ci.sh` 退出 `0`，核心目标 1、2、3 与全部 `REQ-01..REQ-11` 闭合，任务可判定 `已完成`。
- **预计投入**：工作者 10–16 分钟，验收者 7–10 分钟（含 `origin/axiom-v2-1` 干净克隆完整 `bash scripts/ci.sh` 与全任务终验）。

## 门禁

- **当前应红 / 核对项（`M-04-S1`）**：
  - 逐项比对 `git diff 95f3173..HEAD -- 'src/*/pkg.generated.mbti'` 与 `src/facade.mbt` / `src/facade_test.mbt`，补齐任何遗漏的公开重导出与门面断言。
- **完成应绿（`M-04` 标 `待审` 与终验门禁）**：
  - 合并 `origin/axiom-v2-1` 后执行完整 `bash scripts/ci.sh` 退出 `0`；
  - `gh pr create --base axiom-v2-1 --fill` + `gh pr merge --merge` 成功合入 `origin/axiom-v2-1`；
  - 验收者在 `origin/axiom-v2-1` 干净克隆上运行完整 `bash scripts/ci.sh` 退出 `0`。
- **不得退化**：
  - 既有全部 v2 测试、模糊测试、`M-01`/`M-02`/`M-03` 新增测试、`AXIOM_Q06_SNAPSHOT` 哈希与三目标零警告零 `.mbti` 分叉零退化；`main` 分支零改动。

## 工作者提案

（待 `M-04-S1` 工作者完成本步后填写。）
