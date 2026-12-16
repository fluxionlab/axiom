# 验收记录：Axiom v2.1 Schema 驱动编解码、幂等重放保留与丰富只读查询下推（Q-03）

## 未闭合缺陷

无阻塞 `M-02` 的实现缺陷（第 4 圈 `M-02-S2` 与里程碑 `M-02` 在代码提交 `5683486` 的干净克隆上独立复验通过，结论：**接受**；`REQ-06`、`REQ-07` 已闭合，风险 `R-05` 已退休（`risks: 5/5`），契约 `C-02` 通过，`M-02` 标为 `已完成`（`milestones: 2/3`），`progress` 由 `5` 降至 `3`，推进至 `M-03-S1`）。

### 已分配至 `M-03-S1`（`REQ-09` B3 术语卫生必达项）的缺陷卡片

- **卡号 `D-C4-01`（实现缺陷 · 分配至 `M-03-S1` 阻塞 `M-03` 完成，不阻塞 `M-02`）**：
  - **现象**：`M-02-S2` 新增的 2 个测试文件共 7 行注释与测试名称中写入了任务内部编号（`REQ-06`、`REQ-07`、`R-05`），违反 Task §5.5 与 §任务特定说明 4（术语卫生：代码注释、错误信息与测试名称须使用自解释专业技术术语，禁止内部轮次/任务编号缩写）。生产源码零违规。
  - **证据**：在提交 `5683486` 上执行 `rg -n "REQ-[0-9]|R-0[1-9]|M-0[1-9]|C-0[1-9]" src/` 命中以下 7 行：
    1. `src/storage/v21_vector_distance_and_iterative_scan_test.mbt:499`（注释含 `R-05`）
    2. `src/runtime/v21_vector_and_lookup_hydration_test.mbt:3, 7, 183, 256, 837, 844`（注释含 `REQ-06`、`REQ-07`、`R-05`；3 处 `async test` 标题含 `REQ-06` / `REQ-07`）
  - **根因机制·模块**：`其它`（测试命名与注释未遵守自解释专业技术术语规范，引入任务文档内部需求/风险编号）· `跨模块`（`src/storage` + `src/runtime` 测试文件）。
  - **任务基线复现**：否（基线 `fa73413` 及全仓既有 `src/` 其他文件上述正则 0 命中，为 `5683486` 新引入）。
  - **逃逸证明**：工作者在 `M-02-S2` 运行了 `bash scripts/ci.sh` 与 `extern` 扫描，但未对新增测试文件的注释与测试标题运行内部编号术语正则核查（未执行该检查）。
  - **逃逸类别**：**A 验证体系缺陷**（缺少对 `src/` 新增 diff 的内部任务编号正则检查；`M-03-S1` 已列入 B3 门禁命令强校验）。
  - **同类普查**：全仓 `src/**` 执行 `rg -n "REQ-[0-9]|R-0[1-9]|M-0[1-9]|C-0[1-9]" src/`，仅命中上述 2 个测试文件共 7 行；`git diff fa73413..5683486 -- src/` 核查下游项目名与轮次黑话（`medeo`/`interaqt`/`mesh`/`q-03`/`m-02`/`cycle-4`）均为 0 命中（仅测试数据字面量 `"s2"` 为普通字符串值）。
  - **补救与阻塞分配依据（概念 8）**：`M-02` 全部核心功能与契约 `C-02`（`REQ-04..07`、`R-03`/`R-05`）已 100% 实证闭合，生产代码无违规；而术语卫生全仓核查归属 `REQ-09`（B3，位于 `M-03`），`M-03` 结果直接依赖 B3 术语卫生清零。依据概念 8，将 `D-C4-01` 明确分配为 `M-03-S1` 必达完成条件：将上述 7 行替换为自解释专业技术术语，并纳入 `M-03` 门禁检查确认 `0` 命中，未清零不得放行 `M-03`。

## 根因与范围

- **第 4 圈独立复验结论与证据**（`docs/axiom-v21-schema-codec-and-rich-read/evidence/cycle-4/c4_acceptance_clean_clone.txt`）：
  - 在代码提交 `5683486` 的干净克隆上独立执行完整门禁 `bash scripts/ci.sh`（总耗时 `2m33s`，退出 `0`）：
    - `[1/6] moon fmt --check`：退出 `0`。
    - `[2/6] moon info` + `moon info --target js` `.mbti` 校验：退出 `0`（零漂移、零目标分叉）。
    - `[3/6] moon check --deny-warn --target native` & `--target js`：均退出 `0`。
    - `[4/6] src/core --target wasm-gc`：`62/62` 通过，`0` 失败（较基线 `58` 净增 `4`）。
    - `[5/6] moon test --target native`：`608/608` 通过，`0` 失败（较 `c=3` `601` 净增 `7`，较基线 `fa73413` `582` 净增 `26`，既有测试 `0` 删减）。
    - `[6/6] NODE_PATH="$PWD/node_modules" moon test --target js`：`607/607` 通过，`0` 失败（较 `c=3` `600` 净增 `7`，覆盖 SQLite 与真实 PostgreSQL `127.0.0.1:55439` 及 `pgvector 0.8.6`）。
    - `AXIOM_Q06_SNAPSHOT` 三项哈希在 SQLite 与 PostgreSQL、`native` 与 `js` 上均与基线完全一致（`v1_model_hash=3341b4f1603726b0f30e4f005e3418138f75c0f9b0baf4f432bfd50896feea2f`、`v2_model_hash=3979ad27ff7e6dbc9194379f349431b96a15c8905c80bce41cfc1f801410c92d`、`diff_hash=b7123ddbea02cabf26d3afff0edf3d965b34d891a2652259fc62725cbd4e62cf`）。
    - Perceus 内存稳定性压测、`AXIOM_Q08_TABOO_FUZZ`（`3960/3960`）与全部 PG 并发测试全绿。
  - 独立对抗性源码与测试审计（`79d0c80..5683486`）：
    - **`REQ-06` / `R-05`**：逐行审查 `src/storage/{types,sql_compiler,er_storage,rich_queries}.mbt` 与 `src/runtime/{transaction_retry,read_query,controller,post_commit,business_transaction,audit}.mbt`。确认 `HnswIterativeScan` 与可选参数 `include_distance_as~`/`iterative_scan~` 贯通 `ERStorage` 7 个接口、`GetQueryOptions`、`Controller` 4 个入口及全部 8 个 runtime 上下文 `find_page`（保持 `RecordReader` 8 方法与 `Modifier` 字面量 100% 向后兼容）；确认 `validate_distance_alias` 拦截非法标识符、保留列及实体逻辑/物理列冲突；确认 `compile_distance_select_projection` 与 `build_select_sql_for_props`/`find_page` 严格保持 `$1..$N` 占位符递增、`total_col_idx` 偏移对齐与 `limit=0 && include_total=true` 前置校验；确认 PostgreSQL 非事务读自动包裹短事务执行 `SET LOCAL` 且 `SHOW hnsw.iterative_scan` 验证零连接池 GUC 泄漏；确认真实 PostgreSQL `pgvector 0.8.6`（`native` + `js`）实证 Cosine/L2/InnerProduct 精确距离、`NULL` 向量、零原向量列回传、`DataPolicy.attribute_query` + `TransactionalAudit` 保留距离列、`@secret`/`@secretPii` 向量列 `AdmissionDenied` 拒收、HNSW 2% 选择性召回悬崖恢复（`Off < 10 -> RelaxedOrder/StrictOrder = 10`）及 SQLite `Unsupported` / 安全忽略负控。
    - **`REQ-07`**：逐行审查 `src/storage/equi_join_hydration.mbt` 与 `src/runtime/read_query.mbt::redact_equi_join_lookups`。确认 `records = []` 时仍 Fail-Fast 校验全部 8 类非法规格；确认去重先于 `500` 参数分块保证跨块 `ORDER BY` 桶内序稳定；确认单列 `IN (...)` 与复合列 `(<c1>, <c2>, ...) IN ((...), ...)`、`NULL != NULL` 不匹配、0 有效键 0 SQL、`FilteredEntity`/`MergedEntity` 视图合取、跨标度 `Decimal(10,2)->Decimal(12,4)` 对齐、调用方输入 `records` 零原地篡改；确认双库 `CountingDriver` 实证 $N = 24, K = 3$ 与 runtime $N = 20, K = 3$ 严格执行 `3` 条 SQL，且 `Controller` 与 runtime 上下文自动剥离目标 `@secret`/`@secretPii` 字段。
    - **架构红线与安全性核查**：`src/driver/` 外 `0` 处 `extern`、相对基线 `fa73413` `0` 项既有测试删减、`origin/main`（`4328fb17a0809d58a42fa670c565a3cbc33bb95d`）与 `/Users/camus/Work/fluxionlab/axiom` 零触碰；检出 1 项测试注释/标题术语卫生缺陷 `D-C4-01` 并分配至 `M-03-S1`（`REQ-09` B3）。
    - **`M-02` 里程碑综合复核**：`M-02-S1`（`REQ-04`, `REQ-05`, `R-03`, B1 21 文件）与 `M-02-S2`（`REQ-06`, `REQ-07`, `R-05`）均在干净克隆全量 CI 中零退化通过，`C-02` 全部达标。

## 下一步要达成的结果

- **当前步骤**：`M-03-S1`（归属里程碑 `M-03`，覆盖 `REQ-08`、`REQ-09`、`REQ-10` 及已分配缺陷 `D-C4-01`；完成后将 `M-03` 标为 `待审`，不标 `已完成`）。
- **必须成立的不变量与输入范围**：
  1. **顶层 `@axiom` 门面全量导出与 `ManagedRuntime` 闭合（`REQ-08` / B2）**：
     - 相对基线 `fa73413`，在 `src/{core,driver,storage,runtime,computations,async_computations,migration}/pkg.generated.mbti` 新增的全部顶层公开类型、枚举、结构体与自由函数（含 `Int64JsonMode`、`DecimalJsonMode`、`RecordJsonEncodeOptions`、`JsonDecodeOptions`、`HnswIterativeScan`、`EquiJoinLookupSpec`、`encode_record_json`、`decode_entity_fields_json`、`decode_interaction_payload_fields_json`、`decode_interaction_payload_json`、`decode_entity_patch_json`）均在 `src/facade.mbt` 完整重导出，并在 `src/pkg.generated.mbti` 可见（B2 残余 = `0`）。
     - `ManagedRuntime` 补齐全部 Q-03 新增转发方法：`decode_interaction_payload_json`、`decode_entity_patch_json`、`encode_record_json`、`find_records` / `find_one` / `find_page`（透传 `include_distance_as~` 与 `iterative_scan~`）及 `hydrate_lookups`（保持既有调用向后兼容）。
     - 执行 `moon info && moon fmt`，确认全仓 `src/**/pkg.generated.mbti` 在 `native` 与 `js` 下零漂移、零目标分叉。
  2. **`README.mbt.md` v2.1 可执行文档（`REQ-08` / A）**：
     - 更新 `README.mbt.md`（含顶部能力/架构说明与新增 `mbt check` 可执行示例块），端到端展示 Axiom v2.1 新增核心原语（涵盖 `PolicyDecision` / `RecordReader` / Mealy RSM、Schema 驱动 JSON 编解码与 `@secret` 剥离、写交互幂等重放非空 `mutations`、`Exists`/`NotExists` 半连接与 `hydrate_lookups`），且原有 `5` 个 `mbt check` 块零删减零退化，全部 `mbt check` 块随 `moon test --target native` 与 `moon test --target js` 100% 通过。
  3. **全仓架构红线、B1/B2/B3 核查与 `D-C4-01` 清零（`REQ-09` / B3）**：
     - 闭合缺陷 `D-C4-01`：将 `src/storage/v21_vector_distance_and_iterative_scan_test.mbt:499` 与 `src/runtime/v21_vector_and_lookup_hydration_test.mbt:3,7,183,256,837,844` 中的内部需求/风险编号（`REQ-06`、`REQ-07`、`R-05`）替换为自解释专业技术术语；核查相对基线 `fa73413` 的全部 `src/**` 与 `README.mbt.md` 改动满足术语卫生零违规（0 内部轮次/需求/风险编号、0 下游业务项目名）。
     - 实证 B1（21 生产文件与 `MigrationManifest` 闭合、`AXIOM_Q06_SNAPSHOT` 三项哈希零漂移）、B2（新增顶层公开符号 100% 门面导出且 `.mbti` 零分叉）、B3（`src/core` 零 FFI 通过 `wasm-gc`、`src/driver/` 外 `0` 处 `extern`、Perceus 零环、`NestedDispatch` 守卫完好、相对 `fa73413` 既有测试 `0` 删减、`origin/main` 与 `/Users/camus/Work/fluxionlab/axiom` 零触碰）。
  4. **合入集成分支 `origin/axiom-v2-1`（`REQ-10` / A）**：
     - 合并最新 `origin/axiom-v2-1`（`git fetch origin && git merge --no-edit origin/axiom-v2-1`，严禁 rebase），在合入前分支提交上运行完整 `bash scripts/ci.sh` 退出 `0`；
     - 推送分支后执行 `gh pr create --base axiom-v2-1 --fill` 与 `gh pr merge --merge`（严禁向 `main` 建 PR 或合并，严禁触碰 `/Users/camus/Work/fluxionlab/axiom`）；
     - 留存 PR 合并元数据与完整门禁日志至 `evidence/cycle-5/`，将 `M-03` 标为 `待审`（不标 `已完成`），填写客观「工作者提案」供第 5 圈验收者在 `origin/axiom-v2-1` 干净克隆上完成终验。
- **判定标准与完成条件**：
  - B2 核查：相对 `fa73413` 各子包新增全部顶层公开符号 100% 出现于 `src/pkg.generated.mbti` 且 `ManagedRuntime` 转发方法齐备；
  - `README.mbt.md` 全部 `mbt check` 块（>= 6 块）在 `--target native` 与 `--target js` 100% 通过；
  - B3 核查：`D-C4-01` 7 行清零，`rg -n "REQ-[0-9]|R-0[1-9]|M-0[1-9]|C-0[1-9]" src/` 0 命中，`src/driver/` 外 `0` 处 `extern`，既有测试 `0` 删减，`AXIOM_Q06_SNAPSHOT` 三项哈希零漂移；
  - `gh pr list --head axiom-v21-schema-codec-and-rich-read --state merged --json number,baseRefName,state,mergeCommit` 证实 `baseRefName == "axiom-v2-1"` 且 `state == "MERGED"`，`origin/main` 与 `/Users/camus/Work/fluxionlab/axiom` 零变动；
  - 完整门禁 `bash scripts/ci.sh` 退出 `0`，产出 `evidence/cycle-5/` 验证证据与客观「工作者提案」，并将 `M-03` 标为 `待审`。
- **下一圈（`c=5`）可二元判定预期**：
  1. 在 `origin/axiom-v2-1` 的干净克隆上执行完整门禁 `bash scripts/ci.sh` 退出 `0`（含 `moon fmt --check`、`.mbti` `native`/`js` 零漂移零分叉、`src/core wasm-gc`、`native` 与 `js` 全量测试含 `README.mbt.md` 新增 v2.1 `mbt check` 块、以及 `AXIOM_Q06_SNAPSHOT` 三项哈希零漂移）。
  2. B1/B2/B3 全量清查残余全部为 `0`（全部 Q-03 新增顶层公开符号及 `ManagedRuntime` 方法在 `src/pkg.generated.mbti` 导出、`D-C4-01` 清零且 `src/` 术语卫生 0 命中、PR 仅合并至 `axiom-v2-1`、`origin/main` 与 `/Users/camus/Work/fluxionlab/axiom` 零变动）。
  3. `c=5` 终验通过后，`progress`（`剩余未闭合编号要求数(down)`）由 `3` 降至 `0`，`M-03` 转为 `已完成`（`milestones: 3/3`），`risks: 5/5`，`status` 转为 `已完成`。
- **预计投入**：工作者约 `20–30` 分钟 + 验收者约 `10–15` 分钟。

## 门禁

- **当前应红（`M-03-S1` 待闭合项）**：
  - B2：`src/pkg.generated.mbti` 尚未导出 Q-03 新增顶层符号及 `ManagedRuntime` 转发方法；
  - `D-C4-01`：`rg -n "REQ-[0-9]|R-0[1-9]|M-0[1-9]|C-0[1-9]" src/` 当前命中 7 行（完成应为 `0` 命中）；
  - `README.mbt.md` 尚未新增 v2.1 `mbt check` 示例块；
  - PR 尚未合入 `origin/axiom-v2-1`。
- **本步完成应绿（`M-03` `待审` 与最终终验门禁）**：
  - `bash scripts/ci.sh`（分支与 `origin/axiom-v2-1` 干净克隆均退出 `0`）
  - `rg -n "REQ-[0-9]|R-0[1-9]|M-0[1-9]|C-0[1-9]" src/`（0 命中）与 `rg -n "\bextern\b" src/ --glob '!src/driver/**' --glob '!**/*.mbti'`（0 命中）
  - `gh pr list --head axiom-v21-schema-codec-and-rich-read --state merged --json number,baseRefName,state,mergeCommit`（`baseRefName == "axiom-v2-1"`, `state == "MERGED"`）
  - `AXIOM_Q06_SNAPSHOT` 三项哈希零漂移与 `origin/main` 哈希不变（`4328fb17a0809d58a42fa670c565a3cbc33bb95d`）。
- **不得退化**：基线 `fa73413` 全部既有测试（`wasm-gc 58`、`native 582`、`js 581`）、`M-01`（`10` 项）、`M-02-S1`（`9` 项）与 `M-02-S2`（`7` 项）全部回归测试零删减、零新增失败；`AXIOM_Q06_SNAPSHOT` 三项哈希零漂移；`src/core` 零 FFI；`origin/main` 与 `/Users/camus/Work/fluxionlab/axiom` 零触碰。

## 工作者提案

- **步编号与代码检查点**：`M-03-S1`（`REQ-08`、`REQ-09`、`REQ-10`、缺陷 `D-C4-01`），代码检查点提交 `4c244bd`（已合入 `origin/axiom-v2-1` PR #10，合并提交 `9a0a9ab`），里程碑 `M-03` 已标为 `待审`。
- **交付与修改文件清单**：
  - `src/facade.mbt`：重导出全部 11 个新增顶层公开符号（`@storage`：`DecimalJsonMode`、`EquiJoinLookupSpec`、`HnswIterativeScan`、`Int64JsonMode`、`JsonDecodeOptions`、`RecordJsonEncodeOptions`、`decode_entity_fields_json`、`decode_interaction_payload_fields_json`、`encode_record_json`；`@runtime`：`decode_entity_patch_json`、`decode_interaction_payload_json`），补齐 `ManagedRuntime` 7 项转发方法（`decode_interaction_payload_json`、`decode_entity_patch_json`、`encode_record_json`、`find_one`、`find_records`、`find_page`、`hydrate_lookups`）。
  - `src/pkg.generated.mbti`：由 `moon info && moon fmt` 自动更新，与 `native`/`js` 零漂移零分叉。
  - `src/v21_codec_and_rich_read_facade_test.mbt`（新增）：覆盖全部 11 个顶层导出符号与 `ManagedRuntime` 转发方法（SQLite + 真实 PostgreSQL `pgvector 0.8.6`）。
  - `README.mbt.md`：更新顶部架构能力表并新增第 6 个 `mbt check` 可执行示例块（`readme: v2.1 schema codec, idempotent replay, exists semi-join, and batch lookup hydration`），原 5 个块零修改零删减。
  - `src/storage/v21_vector_distance_and_iterative_scan_test.mbt`（L499）与 `src/runtime/v21_vector_and_lookup_hydration_test.mbt`（L3, L7, L183, L256, L837, L844）：清除 `D-C4-01` 全部 7 处内部需求/风险编号为自解释专业技术术语。
- **实际投入**：约 11 分钟（含全量 `bash scripts/ci.sh` `2m10s` 与 PR 创建合并）。
- **执行的验证命令、退出码与证据位置**：
  - `bash scripts/ci.sh`（于提交 `4c244bd`）：退出 `0`，耗时 `2m10s`（`moon fmt --check` 通过、`.mbti` `native`/`js` 零漂移零分叉、`wasm-gc 62/62`、`native 611/611`、`js 610/610`）；日志：`docs/axiom-v21-schema-codec-and-rich-read/evidence/cycle-5/m03_s1_ci.txt`。
  - B1/B2/B3 与快照清查（`AXIOM_Q06_SNAPSHOT` 4/4 零漂移、B1 21 生产文件、B2 11/11 顶层符号 + 7/7 `ManagedRuntime` 方法、B3 `src/` & `README.mbt.md` 内部编号 0 命中、diff 术语 0 命中、`src/driver/` 外 `extern` 0 命中、基线测试 0 删减、`origin/main` `4328fb17a0809d58a42fa670c565a3cbc33bb95d` 与 `/Users/camus/Work/fluxionlab/axiom` 0 改动、`README.mbt.md` `native 6/6` & `js 6/6`）：退出 `0`；日志：`docs/axiom-v21-schema-codec-and-rich-read/evidence/cycle-5/m03_s1_b1_b2_b3_audit.txt`。
  - `git fetch origin && git merge --no-edit origin/axiom-v2-1`、`gh pr create --base axiom-v2-1 --head axiom-v21-schema-codec-and-rich-read --fill`、`gh pr merge axiom-v21-schema-codec-and-rich-read --merge`、`gh pr list --head axiom-v21-schema-codec-and-rich-read --state merged --json number,baseRefName,headRefName,state,mergeCommit,url`：退出 `0`（PR `#10`，`baseRefName: "axiom-v2-1"`，`state: "MERGED"`，`mergeCommit: "9a0a9abf86504153871e56da3218ec452cd647ef"`）；日志：`docs/axiom-v21-schema-codec-and-rich-read/evidence/cycle-5/m03_s1_pr_merge.txt`。
- **进度量本步实测值及来源**：`剩余未闭合编号要求数(down)` 工作者自测 `0`（对应 `REQ-08`、`REQ-09`、`REQ-10` 与 `D-C4-01` 已交付并合入 `origin/axiom-v2-1`），交第 5 圈验收者在 `origin/axiom-v2-1` 干净克隆上独立核验并记账。
- **下一步 / 复评 / 换量请求**：请验收者在 `origin/axiom-v2-1`（`9a0a9ab`）干净克隆上执行第 5 圈终验。
- **向主 agent 提过的问题及回答**：无。
