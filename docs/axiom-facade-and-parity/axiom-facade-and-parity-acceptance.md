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

（待 M-01 Step 1.1 工作者填写）
