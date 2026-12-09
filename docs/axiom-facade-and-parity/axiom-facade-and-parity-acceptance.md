# 验收记录：axiom-facade-and-parity（Q-08）

## 未闭合缺陷

无（Cycle 3 独立复验 `M-02 Step 2.1` 提交 `0be2b0b` / `95ae5e5` 全部 3 条预期命中，无阻塞实现缺陷、验证缺口或契约定义缺陷，结论：**接受**；`M-02` 保持 `开放`，进度量 `q08-contract-cells-passing(up)` 由 `3` 升至 `4`，推进至 `M-02 Step 2.2`）。

## 根因与范围

- **Cycle 3 独立复验基线与结果**（全新干净克隆 `/tmp/axiom-q08-verify-c3`，验完已删 `CLEANUP_OK`，证据：`docs/axiom-facade-and-parity/evidence/cycle-3/verifier_c3_report.txt`）：
  - `G1=PASS`、`G2=PASS`、`G3=PASS`（8/8 子包、57/57 必需门面符号）、`G4=PASS`（全仓 8 子包 53 项公开顶层值：`0 leaked, 0 forbidden, 0 unknown`）、`G5=PASS`（82 生产文件零 FFI 泄露/外部依赖/静态环）、`G7=PASS`（测试前后 PG `127.0.0.1:55439` 零孤儿库、roadmap 未修改）；仅余 `G6=FAIL`（按计划归属 `M-03 Step 3.2`）；
  - Contract 1：`3/3 PASS`（`[Q08-C1-F1]` `native:1/1(6729ms), js:1/1(1497ms)`、`[Q08-C1-F2]=PASS`、`[Q08-C1-F3]=PASS`）；
  - Contract 2：`[Q08-C2-T1]=PASS`（`native:3/3(720ms), js:3/3(176ms), wasm-gc:3/3(32ms)`），`[Q08-C2-T2..T4]` 保持 `UNKNOWN`（归属 Step 2.2），实测进度量 `q08-contract-cells-passing(up)` 由 `3` 升至 `4`；
  - 受影响 5 包回归与全仓大纲计数：`moon test --target wasm-gc ./src/core` `13/13`；`core`/`computations`/`storage`/`runtime`/`migration` 双后端 `native 182/182`、`js 182/182` 零失败；全仓测试大纲计数 `native=259`、`js=259`（较 `M-01` 的 `256` 净增 3 项 `[Q08-C2-T1]`）；测试后 `psql` 查 `127.0.0.1:55439` `axiom_test_%` 为 `0` 行；
  - 对抗性审查与结构核验：
    - 参考判定脚本、`scripts/ci.sh` 与 `docs/axiom-roadmap/axiom-roadmap.md` 自 `d1`（`128f28b..HEAD`）零改动；全仓 9 份 `.mbti` 自 `M-01`（`f3cba7f..HEAD`）零漂移；
    - 核实 `R-05` 夹具修正（`src/migration/kill_resume_contract_wbtest.mbt:302-310`）：原 `KTag` 在同一列 `["slug"]` 上同时声明 `EntityIdentity` 与无条件 `UniqueConstraint` 确属语义违规夹具；增补 `code` 列并将 `UniqueConstraint` 迁至 `["code"]` 完整保留三类受管约束覆盖且零断言删减弱化；
    - 逐行审查 `src/core/schema.mbt` 新增 4 类守卫与 `src/core/core_test.mbt` 全部 `[Q08-C2-T1]` 具名错误断言（零通配捕获），并在干净克隆构造独立对抗边界探针 `[C3-ADVERSARIAL]`（3 列 `Null` 默认值、3 列乱序无条件唯一约束、4 跳乱序 `DeepId->DF1->DF2->DSubM->DFSub->DTopM`、合并环+identity 无死循环终止、`Entity` 挂载 `Custom` 次依赖 `Delete+keys`、`Relation` 属性挂载 `StateMachine` 次转移指向 `MergedRelation` 未知字段，以及 `FilteredRelation`/`MergedRelation` 合法键双胞胎），三目标 `wasm-gc`/`native`/`js` 全绿；守卫 1 变异注入 `[Q08-C2-T1]` 立即变红（`exit=2`）；
    - `D-03` 单一权威环检测边界与既有用例（`state_machine_contract_test.mbt:322`、`computations_test.mbt:2355-2390`）完整保留且双后端通过。
- **范围与下一阶段工作**：`M-02 Step 2.1` 已验收闭合，继续执行 `M-02 Step 2.2`，建成 `declaration_taboo_fuzz` 随机环绕模糊矩阵、坏真值敏感性自检与静态不可表达禁忌登记，退休风险 `R-05` 并推进 `M-02` 标为 `待审`。

## 下一步要达成的结果

- **目标里程碑与步**：`M-02 Step 2.2` — 按 `D-04` 在根包建成确定性 `declaration_taboo_fuzz` 模糊测试与对照套件（`src/declaration_taboo_fuzz_test.mbt`），覆盖 `[Q08-C2-T2]`、`[Q08-C2-T3]`、`[Q08-C2-T4]` 全部契约单元，通过默认与 `--taboo-seeds 8`（`>= 150` 场景）双后端压测及全量 `bash scripts/ci.sh`，将 `M-02` 标为 `待审`（准备于 Cycle 4 独立验收闭合 `M-02` 并退休 `R-05`）。
- **必须成立的不变量**：
  1. **`[Q08-C2-T2]` 随机环绕禁忌矩阵与合法双胞胎**：
     - 使用确定性 `mulberry32(seed)` 生成合法随机环绕 Schema（含随机数量的实体、标量属性、多基数关系、字典），并先验证环绕 Schema 本身合法；
     - 登记并执行 **`>= 20` 个禁忌格（Taboo Cells）**，系统覆盖保留实体/关系字段名冲突（`id`/`_rowId`/`source`/`target`/`__type`）、重复实体/关系/属性/字典/事件源/交互名、合并实体同名异型属性、合并实体跨两棵顶层合并树、`FilteredEntity`/`FilteredRelation` 谓词引用未声明属性与循环推导、`Entity.identity` 全部禁忌（未知属性、非标量类型、集合属性、计算属性、含 `default_value`、非法标识符、挂在 Filtered/Merged 上、与无条件同列集 `UniqueConstraint` 冲突、作为 `MergedEntity` 输入共享物理表）、`StateMachine` 未知状态/非法 `trigger_keys`（非 Update 或未知属性）/运行期同源歧义转移 fail-loud、`Transform` `event_deps` 非法 `keys`、悬空或循环计算依赖（由 `ComputationSourceMap::build`/`Controller::setup` 权威拒绝 `RuntimeError::CyclicComputationDependency`），以及 `Activity` 全套图禁忌（空组、跨层穿透 transfer、重复 interaction、同源多出边、图环、非法网关）；
     - 登记并执行 **`>= 6` 个合法双胞胎格（Legal Twins）**（同名同型合并实体端到端读写、合法 `StateMachine` `Update` `trigger_keys` 端到端触发、合法含分组 `Activity` 端到端派发、合法 `Entity.identity` + 独立列 `UniqueConstraint` 幂等观测、合法 `FilteredEntity` 级联、合法多级无环计算），在任意随机环绕 Schema 下 100% 端到端通过；
     - 每一禁忌格的断言均精确匹配具名结构化错误变体（`SchemaError::*` / `RuntimeError::*` / `ActivityError::*` / `StorageError::*`，严禁泛化 `catch { _ => true }`）；所有随机场景失败消息均打印精确 `seed` 与禁忌格/双胞胎名称以支持一键复现；
     - 读取环境变量 `AXIOM_TABOO_SEEDS`（默认 `3`，单次 CI 运行 `>= 26 × 3 = 78` 独立随机场景，远超 `40`；支持 `--taboo-seeds 8` 扩展至 `>= 208` 独立随机场景，远超 `150`），在 `native` 与 `js` 双后端均生效且全绿；
  2. **`[Q08-C2-T3]` 坏真值敏感性自检**：
     - 对外层预言机/评估器执行正负对照自检：在可控注入模式下故意令单格“放过应拒绝的禁忌”或“误杀合法双胞胎”或“错误错误族命中”，外层预言机必须立即返回失败（并携带对应格名与种子），证明模糊套件无静默假绿路径；
  3. **`[Q08-C2-T4]` 编译期不可表达禁忌登记与签名核验**：
     - 显式登记 `interaqt/tests/runtime/declarationTabooFuzz.spec.ts` 中被 MoonBit 强静态类型系统在编译期消灭的禁忌类（如非函数 `defaultValue` 字面量、向同步回调传 `async` 函数、事件模式外层字段 typo 如 `recrod`、非对象 `record` 模式），并通过类型化构造签名核验确保其静态不可表达事实成立；
  4. **架构与接口零退化**：
     - 不引入任何非 `driver` 包的 FFI（读取环境变量须通过已有纯测试/跨目标兼容机制或核实 `G5` 不触红）；
     - 若需在 `src/driver` 或根包辅助，须保证全仓 `.mbti` 保持 `G1`/`G3`/`G4` 零泄露零漂移零分歧、`src/core` 保持纯无 FFI 通过 `wasm-gc`、PG `127.0.0.1:55439` 零孤儿库、不改动 `docs/axiom-roadmap/axiom-roadmap.md` 或外部只读仓库。
- **输入范围**：`src/declaration_taboo_fuzz_test.mbt`（如遇真实子系统声明/构建/运行期守卫缺陷，允许在对应根因包修复并补齐回归测试）；如需读取环境变量 `AXIOM_TABOO_SEEDS`，须保持 `native`/`js` 双后端兼容且 `G4`/`G5` 全绿。
- **判定标准与完成条件**：
  - `node docs/axiom-facade-and-parity/reference/check_q08_contracts.mjs . --contract 2` 全绿（`4/4 PASS`：`[Q08-C2-T1..T4]`）；
  - `node docs/axiom-facade-and-parity/reference/check_q08_contracts.mjs . --contract 2 --taboo-seeds 8` 全绿（`4/4 PASS`，实测场景数 `>= 150`）；
  - `node docs/axiom-facade-and-parity/reference/check_q08_contracts.mjs . --contract 1` 保持 `3/3 PASS`；
  - `node docs/axiom-facade-and-parity/reference/check_q08_gates.mjs .` 保持 `G1`/`G2`/`G3`/`G4`/`G5`/`G7` 全部 `PASS`；
  - 完整 `bash scripts/ci.sh` 一次性退出码 `0`，且运行后 `G7=PASS`（PG `127.0.0.1:55439` 零孤儿库）；
  - 提交检查点，将 `M-02` 标为 `待审`，并在本文件末尾写明「工作者提案」。
- **下一圈可二元判定的预期（供 Cycle 4 验收者核对）**：
  1. `check_q08_contracts.mjs . --contract 2` 与 `--taboo-seeds 8` 均达到 `4/4 PASS`（`[Q08-C2-T1..T4]` 在 `native`/`js` 及 `T1` `wasm-gc` 全绿，进度量 `q08-contract-cells-passing(up)` 从 `4` 升至 `7`）；
  2. `src/declaration_taboo_fuzz_test.mbt` 实含 `>= 20` 个禁忌格 + `>= 6` 个合法双胞胎格，默认 CI 场景数 `>= 40`、`--taboo-seeds 8` 场景数 `>= 150`，每格精确校验具名错误变体且失败报告含 `seed` 与格名，`[Q08-C2-T3]` 坏真值自检在故意放过禁忌/误杀双胞胎时立即变红；
  3. 全量 `bash scripts/ci.sh` 在干净克隆上一次性退出码 `0`（`Contract 1` 3/3、`G1`/`G2`/`G3`/`G4`/`G5`/`G7` 全 `PASS`、运行后 PG 零孤儿库），`M-02` 满足全部完成条件可标为 `已完成` 并退休风险 `R-05`。
- **预计投入**：工作者 Step 2.2 约 `16–24 分钟`（`mulberry32` 随机环绕生成器、`>= 20` 禁忌格 + `>= 6` 合法双胞胎、坏真值自检、静态不可表达登记与 `--taboo-seeds 8` + 全量 `ci.sh`）；独立验收者 Cycle 4（含干净克隆全量 `ci.sh` 与扩展 8 种子压测）约 `8–12 分钟`。

## 门禁

- **当前应红（Step 2.2 完成后仍待 M-03 归零）**：
  - `node docs/axiom-facade-and-parity/reference/check_q08_gates.mjs .`（仅余 `G6` 待 M-03 Step 3.2）
  - `node docs/axiom-facade-and-parity/reference/check_q08_contracts.mjs . --contract 3`（待 M-03）
- **本步完成应绿**：
  - `node docs/axiom-facade-and-parity/reference/check_q08_contracts.mjs . --contract 2`（`4/4 PASS`）
  - `node docs/axiom-facade-and-parity/reference/check_q08_contracts.mjs . --contract 2 --taboo-seeds 8`（`4/4 PASS`）
  - `bash scripts/ci.sh`（全量退出码 `0`）
- **不得退化**：
  - `M-01` 已完成里程碑的全部验收命令：`check_q08_contracts.mjs . --contract 1`（`3/3 PASS`）、`G1`/`G2`/`G3`/`G4`/`G5`/`G7` 全 `PASS`
  - 全仓 `.mbti` 零漂移零分歧、`src/core` 纯无 FFI（`wasm-gc` `>= 13/13`）、既有测试（`>= 259`）零删减弱化、`docs/axiom-roadmap/axiom-roadmap.md` 未修改

## 工作者提案

（待 M-02 Step 2.2 工作者完成后填写。）
