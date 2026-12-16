# 验收记录：Axiom v2.1 Schema 驱动编解码、幂等重放保留与丰富只读查询下推（Q-03）

## 未闭合缺陷

无未闭合的范围内阻塞缺陷（第 5 圈 `M-03-S1`、里程碑 `M-03` 与全任务终验在 `origin/axiom-v2-1` 合入提交 `9a0a9ab` 的干净克隆上独立复验通过，结论：**已完成**；`REQ-08`、`REQ-09`、`REQ-10` 与 `D-C4-01` 全部闭合，契约 `C-01`、`C-02`、`C-03` 全部通过，`M-01..M-03` 全部 `已完成`（`milestones: 3/3`），`R-01..R-05` 全部 `已退休`（`risks: 5/5`），`progress` 由 `3` 降至 `0`，`status` 转为 `已完成`）。

### 本里程碑已闭合缺陷卡片

- **卡号 `D-C4-01`（实现缺陷 · 已于 `c=5` 闭合）**：
  - **原现象**：`M-02-S2` 新增的 2 个测试文件共 7 行注释与测试名称含内部需求/风险编号（`REQ-06`、`REQ-07`、`R-05`），违反 Task §5.5 与 §任务特定说明 4（术语卫生）。
  - **修复与验证证据**：提交 `4c244bd`（合入 `origin/axiom-v2-1` `9a0a9ab`）已将 `src/storage/v21_vector_distance_and_iterative_scan_test.mbt:499` 与 `src/runtime/v21_vector_and_lookup_hydration_test.mbt:3,7,183,256,837,844` 全部替换为自解释专业技术术语；第 5 圈在 `9a0a9ab` 上全仓扫描 `src/**/*.mbt` 与 `README.mbt.md` 内部编号（`REQ-*`/`R-0*`/`M-0*`/`C-0*`/`D-0*`/`D-C*`/`Q-0*`）命中 **`0`**，且相对 `fa73413` 全部新增 diff 行禁用术语命中 **`0`**，确认彻底闭合。

### 范围外主干既有缺陷登记（不阻塞交付 · 概念 8）

- **卡号 `D-C5-BASE-01`（主干既有测试脆性 · 范围外不阻塞）**：
  - **现象**：单独运行 `moon test --target native -p fluxionlab/axiom` 对本地单容器 PostgreSQL 并发执行全部 73 项根包测试时，既有性能断言测试 `src/v21_batch_create_and_facade_test.mbt:462`（`"create_facts_batch 260-row single-transaction IVM benchmark (SQLite & Postgres)"`）偶发在 `L457`（`assert_true(batch_ms < 500L)`）失败（在 `9a0a9ab` 上 3 次运行出现 2 次：`batch_ms=1238ms`、`19ms`、`1244ms`；而在完整 `bash scripts/ci.sh` 串行/正常调度下通过）。
  - **任务基线复现**：**是**（在不含本任务任何改动的干净基线 `fa73413` 上以同一机器与完全相同命令 `moon test --target native -p fluxionlab/axiom` 连续运行 3 次，第 3 次复现同一断言失败：`PERF_CREATE_FACTS_BATCH_260[postgres]: batch_ms=1210 single_260_ms=1471`，`src/v21_batch_create_and_facade_test.mbt:457` `FAILED`，详见 `evidence/cycle-5/c5_acceptance_clean_clone.txt`）。
  - **根因机制·模块**：`其它`（既有微基准测试对本地 Docker PostgreSQL 施加了 500ms 绝对墙钟硬阈值，受容器并发 DDL/checkpoint 抖动触发）· `src`（`src/v21_batch_create_and_facade_test.mbt:457`）。
  - **逃逸证明与类别**：**C 其他**（非本任务引入，属于基线既有绝对墙钟断言脆性）。
  - **不阻塞依据与登记（概念 8）**：逐条核对 Task 核心目标 1–3 与 `REQ-01..REQ-10`，本任务既未承诺也不涉及修改 `create_facts_batch` 或 `v21_batch_create_and_facade_test.mbt`，本任务相对 `fa73413` 未改动该文件，且在干净基线 `fa73413` 上 3 次内复现同一失败；同时完整门禁 `bash scripts/ci.sh` 在 `origin/axiom-v2-1`（`9a0a9ab`）干净克隆上 100% 通过（`native 611/611`、`js 610/610`）。**后续跟踪**：建议后续基础设施维护项（owner：axiom 仓库维护者，期限：v2.1 合并 `main` 前）将 `v21_batch_create_and_facade_test.mbt:457` 的绝对 `500ms` 阈值改为带 warm-up 或相对 `single_ms` 加速比断言，避免并行 PG 容器抖动误报。

## 根因与范围

- **第 5 圈终验独立复验结论与证据**（`docs/axiom-v21-schema-codec-and-rich-read/evidence/cycle-5/c5_acceptance_clean_clone.txt`）：
  - **干净克隆 `origin/axiom-v2-1`（PR `#10` 合入提交 `9a0a9abf86504153871e56da3218ec452cd647ef`）完整门禁 `bash scripts/ci.sh`**（耗时 `157s` / `2m37s`，退出 `0`）：
    - `[1/6] moon fmt --check`：退出 `0`。
    - `[2/6] moon info` + `moon info --target js` `.mbti` 校验：退出 `0`（零漂移、零目标分叉）。
    - `[3/6] moon check --deny-warn --target native` & `--target js`：均退出 `0`。
    - `[4/6] src/core --target wasm-gc`：`62/62` 通过，`0` 失败（较基线 `fa73413` `58` 净增 `4`）。
    - `[5/6] moon test --target native`：`611/611` 通过，`0` 失败（较 `c=4` `608` 净增 `3`，较基线 `fa73413` `582` 净增 `29`，既有测试 `0` 删减）。
    - `[6/6] NODE_PATH="$PWD/node_modules" moon test --target js`：`610/610` 通过，`0` 失败（较 `c=4` `607` 净增 `3`，较基线 `fa73413` `581` 净增 `29`）。
    - `README.mbt.md` 全部 **`6/6`** `mbt check` 块（含新增第 6 块 `"readme: v2.1 schema codec, idempotent replay, exists semi-join, and batch lookup hydration"`，原 5 块零删减零修改）与 `src/v21_codec_and_rich_read_facade_test.mbt` **`2/2`** 根门面测试（SQLite + 真实 PostgreSQL `pgvector 0.8.6`）在 `--target native` 与 `--target js` 上显式复验 100% 通过。
    - `AXIOM_Q06_SNAPSHOT` 4 处输出（`native`/`js` × `sqlite`/`postgres`）三项哈希 100% 匹配基线零漂移（`v1_model_hash=3341b4f1603726b0f30e4f005e3418138f75c0f9b0baf4f432bfd50896feea2f`、`v2_model_hash=3979ad27ff7e6dbc9194379f349431b96a15c8905c80bce41cfc1f801410c92d`、`diff_hash=b7123ddbea02cabf26d3afff0edf3d965b34d891a2652259fc62725cbd4e62cf`）。
    - `AXIOM_V2_PERCEUS`、`AXIOM_V21_POSTCOMMIT_PERCEUS`、`AXIOM_V21_MANAGED_WORKER_PERCEUS` 与 `AXIOM_Q08_TABOO_FUZZ`（`3960/3960`）在双目标全绿。
  - **独立全查 B1 / B2 / B3 与 Git / PR 隔离核验（基于 `fa73413..9a0a9ab` 原始结构提取）**：
    - **B1（`REQ-04`）**：`21/21` 生产文件（19 处穷尽 AST 匹配 + `dependency_graph.mbt` / `filtered_views.mbt` 2 处通配符显式分支）全部闭合，`wasm-gc 62/62`、`AXIOM_Q06_SNAPSHOT` 4/4 零漂移，残余 **`0`**。
    - **B2（`REQ-08`）**：从 7 个子包 `.mbti` 相对 `fa73413` 独立提取全部 **`11`** 个新增顶层公开符号（`@storage` 6 类型 + 3 自由函数，`@runtime` 2 自由函数），逐项核对 `src/pkg.generated.mbti` 导出 **`11/11`**（缺失 `0`）；独立提取 `Controller` 全部 **`7`** 个新增/更新公开方法签名，逐项核对 `ManagedRuntime` 全部 **`7/7`** 一对一完整转发且参数/默认值一致；`native`/`js` `.mbti` 零漂移零分叉，残余 **`0`**。
    - **B3（`REQ-09`）**：`src/driver/` 外 `extern` 扫描 **`0`** 命中；`src/**/*.mbt` 与 `README.mbt.md` 内部编号正则扫描 **`0`** 命中（`D-C4-01` 7 行清零）；`git diff fa73413..9a0a9ab -- src/ README.mbt.md` 全部新增行禁用术语扫描 **`0`** 命中；基线 `fa73413` 全部 `582` 项测试 **`0`** 删减（现 `611` 项，净增 `29` 项）；`NestedDispatch` 守卫在 `src/runtime/` 5 个生产文件中保持完整（12 处引用），残余 **`0`**。
    - **PR 与仓库安全红线（`REQ-10`）**：`gh pr list --head axiom-v21-schema-codec-and-rich-read --state all` 证实仅存在 PR `#10`（`baseRefName="axiom-v2-1"`, `state="MERGED"`, `mergeCommit="9a0a9abf86504153871e56da3218ec452cd647ef"`）；`HEAD` 与 `origin/axiom-v2-1` 非文档代码零差异；`origin/main` 哈希仍为 `4328fb17a0809d58a42fa670c565a3cbc33bb95d`；主仓库目录 `/Users/camus/Work/fluxionlab/axiom` 处于 `4328fb17a0809d58a42fa670c565a3cbc33bb95d` 且 `0` 修改文件。
  - **对抗性源码与文档审查（`5683486..9a0a9ab`）**：逐行审查 `src/facade.mbt`、`src/v21_codec_and_rich_read_facade_test.mbt`、`README.mbt.md` 及 `D-C4-01` 2 处测试文件改动，确认所有 `ManagedRuntime` 转发方法准确透传参数且零静默吞参，新增 `README.mbt.md` 第 6 块端到端真实执行并断言了 `PolicyDecision` + `RecordReader`、Mealy `RecordStateMachine`、`decode_interaction_payload_json` / `decode_entity_patch_json` / `encode_record_json` + `@secret` 剥离、写交互幂等重放非空 `mutations`、`Exists`/`NotExists` 半连接与 `hydrate_lookups`。
  - **全任务终验核对**：`C-01`（`REQ-01..03`）、`C-02`（`REQ-04..07`）、`C-03`（`REQ-08..10`）全部通过；`R-01..R-05` 全部 `已退休`；`M-01..M-03` 全部 `已完成`；全部核心目标与编号要求 100% 达成。

## 下一步要达成的结果

- **任务状态**：`已完成`（`cycle: 5/6`，`milestones: 3/3`，`risks: 5/5`，`progress: 剩余未闭合编号要求数(down): 10, 8, 7, 5, 3, 0`）。
- **交主 agent 收尾动作**：
  1. 在 `retro.md` 补充任务终止总结；
  2. 将终态文档记录提交推送/合入 `origin/axiom-v2-1`（按 Task §任务特定说明 3：`git fetch origin && git merge --no-edit origin/axiom-v2-1` 后 `git push origin HEAD:axiom-v2-1`，不重跑合入前检查）；
  3. 向用户报告并按 Task §任务特定说明 5 执行队列接力。

## 门禁

- **最终终验全部应绿（已于 `origin/axiom-v2-1` `9a0a9ab` 干净克隆实证通过）**：
  - `bash scripts/ci.sh`：退出 `0`（`wasm-gc 62/62`、`native 611/611`、`js 610/610`，耗时 `157s`）
  - `README.mbt.md` `6/6` `mbt check` 块 + `src/v21_codec_and_rich_read_facade_test.mbt` `2/2`（`native` & `js`）：通过
  - B1（`21/21` 生产文件 + `AXIOM_Q06_SNAPSHOT` 4/4 零漂移）、B2（`11/11` 顶层符号 + `7/7` `ManagedRuntime` 方法 + `.mbti` 零分叉）、B3（`extern=0`、内部编号 `=0`、禁用术语 `=0`、基线测试删减 `=0`）：残余均为 `0`
  - `gh pr list --head axiom-v21-schema-codec-and-rich-read --state all`：仅 PR `#10` 合并至 `axiom-v2-1`（`9a0a9ab`）；`origin/main`（`4328fb17a0809d58a42fa670c565a3cbc33bb95d`）与 `/Users/camus/Work/fluxionlab/axiom` 零变动。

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
