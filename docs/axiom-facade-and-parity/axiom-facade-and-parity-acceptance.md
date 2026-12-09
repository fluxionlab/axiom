# 验收记录：axiom-facade-and-parity（Q-08）

## 未闭合缺陷

无（首次立项 d1 评审通过，尚未进入实现验收圈）。

## 根因与范围

无（首次立项 d1 评审通过，基线 `7330a7a83c9f9df6f348c5d0ed8e0962e22633c8` 全量 `bash scripts/ci.sh` 全绿：`wasm-gc 10/10`、`native 252/252`、`js 252/252`）。

## 下一步要达成的结果

- **目标里程碑与步**：`M-01 Step 1.1` — 顶层 `@axiom` 门面 8 子包重导出、`[Q08-C1-F1]` 双后端黑盒门面测试，以及非 `migration` 的 7 个子包 `.mbti` 收紧（含删除 `open_postgres_placeholder` 与包内白盒测试迁入 `*_wbtest.mbt`）。
- **必须成立的不变量**：
  1. `src/moon.pkg` 非测试 `import` 引入全部 8 个子包，`src/facade.mbt` 按 `D-01` 经 `pub using` 重导出 `G3` 要求的全部 8 子包 57+ 公共符号，并对跨子包重名 `NodeId` 提供显式消歧别名与清晰文档注释；
  2. 仅导入 `fluxionlab/axiom` 的黑盒测试 `[Q08-C1-F1]` 在 `--target native` 与 `--target js` 上均能覆盖并真实运行 8 个子包的公共能力；
  3. 非 `migration` 的 7 个子包（`core`、`driver`、`storage`、`runtime`、`computations`、`activity`、`async_computations`）在 `G4` 审计中 `leaked = 0`、`forbidden = 0`、`unknown = 0`（含彻底清除 `driver:open_postgres_placeholder` 与其余 13 项非 `migration` 内部泄露符号），原黑盒单测中因收窄可见性需调用内部符号的用例无损迁入对应包 `*_wbtest.mbt`（零断言删减弱化）；
  4. `G1`（`moon fmt --check`、`moon info`、`moon info --target js` 零漂移零分歧）、`G2`（`native`/`js` `--deny-warn` + `src/core` `--target wasm-gc` 检查与测试）、`G3`、`G5`、`G7` 全部 `PASS`，且受影响子包双后端测试全绿；
  5. 完成后在 `main` 分支留下清晰检查点提交，并在本文件末尾写明「工作者提案」。
- **输入范围**：`src/`（根包门面与 `[Q08-C1-F1]` 黑盒测试）及 `src/{core,driver,storage,runtime,computations,activity,async_computations}/`（不含 `src/migration/`，留待 Step 1.2；严禁修改 `docs/axiom-roadmap/axiom-roadmap.md` 或外部只读仓库）。
- **判定标准与完成条件**：
  - `node docs/axiom-facade-and-parity/reference/check_q08_gates.mjs .` 中 `G1=PASS`、`G2=PASS`、`G3=PASS`、`G5=PASS`、`G7=PASS`，且 `G4` 报告中除 `migration` 外的 7 个子包 `leaked=0` 且 `forbiddenPresent` 仅剩 `migration:*` 项；
  - `node docs/axiom-facade-and-parity/reference/check_q08_contracts.mjs . --contract 1` 中 `[Q08-C1-F1]=PASS`、`[Q08-C1-F3]=PASS`；
  - 受影响包的 `moon test --target native` 与 `NODE_PATH="$PWD/node_modules" moon test --target js` 全绿；
  - 本步不将 `M-01` 标为 `待审`（待 Step 1.2 清零 `src/migration` 74 项泄露并全量跑通 `bash scripts/ci.sh` 后标 `待审`）。
- **下一圈可二元判定的预期（供验收者核对）**：
  1. `G3` 由基线 `FAIL`（缺 8 子包 57 符号）转为 `PASS`，且 `[Q08-C1-F1]` 在 `native` 与 `js` 双后端上均从 `UNKNOWN` 转为 `PASS`（进度量 `q08-contract-cells-passing` 从 `1` 升至 `2`）；
  2. `G4` 审计中非 `migration` 7 个子包的泄露符号数从 `14`（`driver` 2、`runtime` 5、`activity` 6、`async_computations` 1）归零为 `0`，且 `forbiddenPresent` 中非 `migration` 项从 `14` 归零为 `0`（含 `driver:open_postgres_placeholder` 彻底清除）；
  3. `G1`、`G2`、`G5`、`G7` 全部保持 `PASS`（零警告、零 `.mbti` 跨目标分歧、`src/core` `wasm-gc` 全绿、PG `55439` 零孤儿库），且既有测试总数不低于基线（`>= 252` + 新增 `[Q08-C1-F1]`）。
- **预计投入**：工作者 Step 1.1 约 `14–22 分钟`；独立验收者 Cycle 1 约 `5–8 分钟`。

## 门禁

- **当前应红（Step 1.1 完成后仍待后续步归零）**：
  - `node docs/axiom-facade-and-parity/reference/check_q08_gates.mjs .`（`G4` 仍余 `src/migration` 74 项待 Step 1.2、`G6` 待 M-03 Step 3.2）
- **本步完成应绿**：
  - `moon fmt --check`
  - `moon info && git diff --exit-code -- 'src/*.mbti' 'src/**/*.mbti' && moon info --target js`
  - `moon check --deny-warn --target native && moon check --deny-warn --target js`
  - `moon check --deny-warn --target wasm-gc ./src/core && moon test --target wasm-gc ./src/core`
  - `moon test --target native ./src -f "*Q08-C1-F1*" && NODE_PATH="$PWD/node_modules" moon test --target js ./src -f "*Q08-C1-F1*"`
  - 受影响子包（`./src/driver`、`./src/runtime`、`./src/activity`、`./src/async_computations`）的 `--target native` 与 `--target js` 测试
- **不得退化**：
  - `G1`、`G2`、`G5`、`G7` 与 `[Q08-C1-F3]` 全绿
  - 基线 252 个既有测试零删减弱化、`docs/axiom-roadmap/axiom-roadmap.md` 未修改

## 工作者提案

- **本步做了什么（`M-01 Step 1.1`）**：
  1. **顶层 `@axiom` 8 子包门面（`D-01`）**：
     - 更新 `src/moon.pkg` 非测试 `import` 引入全部 8 个子包（`core`、`driver`、`storage`、`runtime`、`computations`、`activity`、`async_computations`、`migration`），同时保留原有测试 `import ... for "test"` 确保既有根包测试零退化；
     - 新增 `src/facade.mbt`，通过 `pub using` 重导出全部 8 个子包的公共类型、错误、Trait、常量与函数（不重导出任何 `migration` 待收窄内部辅助符号）；对跨子包重名类型 `NodeId` 提供显式消歧类型别名 `pub type ComputationNodeId = @runtime.NodeId` 与 `pub type ActivityNodeId = @activity.NodeId`（附文档注释），并提供便捷 `pub async fn close_driver(&DatabaseDriver) -> Unit raise DriverError`；
     - 新增纯门面黑盒测试 `src/facade_test.mbt`（`[Q08-C1-F1]`），仅使用 `@axiom.*`（零子包直连旁路）端到端驱动全部 8 个子包能力（`Schema`/`Entity.identity`/`UniqueConstraint`、`SqliteDriver` + `PostgresDriver::open` 边界错误、`ERStorage`/`Modifier`/`bool_exp_to_match_exp`/`StorageError`、`Controller`/`ManualClock`/`BusinessTransaction`/条件拒绝、`Count`/`Summation`/`StateMachine`/`RealDictionary`、`Activity` 含 `ActivityGroup::every` + `Gateway::exclusive_split`/`exclusive_join` + 乱序拒绝、`AsyncComputationEngine` 调度/投递/清理、`MigrationEngine` V1→V2 默认值回填与清单核验），并在独立隔离临时包中完成仅导入 `fluxionlab/axiom` 的正/负向自查。
  2. **非 `migration` 7 子包 `.mbti` 接口收紧（`D-02`）**：
     - `src/driver`（清除 2 项）：彻底删除历史占位符 `open_postgres_placeholder`（`src/driver/traits.mbt`），并将 3 处遗留占位测试（`src/driver/driver_test.mbt`、`src/driver/pg_driver_test.mbt`、`src/vertical_spine_e2e_test.mbt`）更新为校验真实 `PostgresDriver::open` / `DriverCapability::sqlite().check_for_update()` 类型化错误契约；将 `classify_postgres_error` 收窄为包内私有（`src/driver/pg_common.mbt`），并将原 6 条直接分类器断言无损迁入 `src/driver/pg_common_wbtest.mbt`；
     - `src/runtime`（清除 5 项）：删除未使用的冗余常量重导出 `dispatch_idempotency_table_name`（`src/runtime/idempotency.mbt`，单一权威在 `storage`），并将 `is_bt_savepoint_retryable_error`、`serialize_payload_json`、`is_retryable_runtime_error`、`is_require_serializable_retry` 收窄为包内私有；
     - `src/activity`（清除 6 项）：将 `activity_condition_name`、`activity_state_entity`、`interaction_event_entity`、`activity_interaction_relation`、`encode_activity_state_error`、`decode_activity_state_error` 收窄为包内私有；将原 10 个 `ActivityStateError` 变体编解码往返断言无损迁入 `src/activity/errors_wbtest.mbt`，将 `activity_admission_matrix_test.mbt` 辅助格式化函数改为标准 `Error::to_string`；
     - `src/async_computations`（清除 1 项）：将 `resolve_freshness_key`（`src/async_computations/ddl.mbt`）收窄为包内私有；
     - 运行 `moon info && moon fmt`，核验 5 份 `.mbti` diff 精准无漂移、`native`/`js` 零分歧。
  3. **检查点提交**：代码与 `.mbti` 检查点提交 `9702cf7ea40ce09e67d2e5ff59e01a65b0883f7f`（后续紧跟本步证据与记录提交）。
- **实际投入**：约 `11 分钟`（低于预计 `14–22 分钟`）；付费外部调用 `0`。
- **对照预期的完成情况**：
  1. `G3` 由 `FAIL`（缺 8 子包 57 符号）转为 `PASS`（8/8 子包、57/57 必需符号），`[Q08-C1-F1]` 在 `native`（1/1，56ms）与 `js`（1/1，222ms）均从 `UNKNOWN` 转为 `PASS`（证据：`docs/axiom-facade-and-parity/evidence/cycle-1/step11_gates.txt`、`step11_contract1.txt`）；
  2. `G4` 审计中非 `migration` 7 个子包 `leaked` 从 `14` 归零为 `0`（`core=0`、`driver=0`、`storage=0`、`runtime=0`、`computations=0`、`activity=0`、`async_computations=0`），`forbiddenPresent` 中非 `migration` 14 项全部归零（仅余 6 项 `migration:*` 待 Step 1.2，证据：`step11_gates.json`）；
  3. `G1`、`G2`、`G5`、`G7` 全部 `PASS`；受影响 6 个包（`src`、`core`、`driver`、`runtime`、`activity`、`async_computations`）在 `native` 与 `js` 均 `102/102` 全绿，全仓测试大纲计数 `255`（基线 `252` + 3 新增/拆分白盒与门面测试，零删减弱化，证据：`step11_affected_tests.txt`）；
  4. 本步按计划保持 `M-01` 为 `开放`（未标 `待审`），待 Step 1.2 清零 `src/migration` 74 项泄露并全量跑通 `bash scripts/ci.sh`。
- **进度量的本步值及来源**：
  - `q08-contract-cells-passing(up)` 本步实测值 **`2`**（由基线 `1` 升至 `2`：`Q08-C1-F1=PASS`、`Q08-C1-F3=PASS`，来源：`docs/axiom-facade-and-parity/evidence/cycle-1/step11_contract1.json`；供验收者独立复跑确认）。
- **下一步提案及理由**：
  - 提案推进至 **`M-01 Step 1.2`**：收紧 `src/migration/` 剩余 74 个内部辅助 `.mbti` 符号（含 6 个 `forbiddenPresent` 项），将调用这些内部辅助的测试无损迁移至 `src/migration/*_wbtest.mbt`，运行 `moon info && moon fmt`，全量通过 `check_q08_contracts.mjs . --contract 1`（3/3）与完整 `bash scripts/ci.sh`，并将 `M-01` 标为 `待审`（同步准备退休 `R-04`）。
  - 理由：Step 1.1 全部不变量与预期已完成，非 `migration` 7 子包与顶层 `@axiom` 门面已经稳定，清零 `src/migration` 后即可闭环 Contract 1 与整个 `M-01` 竖切片。
- **复评或换量提案**：无（当前方案、决定、估算与进度量均正常有效）。
- **向主 agent 提过的问题及得到的回答**：无（Task、设计与项目规则均已明确覆盖本步所有细节）。
