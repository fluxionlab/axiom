# 验收记录：axiom-facade-and-parity（Q-08）

## 未闭合缺陷

无（Cycle 2 独立复验 `M-01 Step 1.2` 提交 `fb1aaaf` / `8ddb894` 全部 3 条预期命中，无阻塞实现缺陷或契约定义缺陷，结论：**接受**；`M-01` 标为 `已完成`（`milestones: 0/3 -> 1/3`），风险 `R-04` 标为 `已退休`（`risks: 3/6 -> 4/6`），推进至 `M-02 Step 2.1`）。

## 根因与范围

- **Cycle 2 独立复验基线与结果**（全新干净克隆 `/tmp/axiom-q08-verify-c2`，验完已删，证据：`docs/axiom-facade-and-parity/evidence/cycle-2/verifier_c2_report.txt`）：
  - `G1=PASS`、`G2=PASS`、`G3=PASS`（8/8 子包、57/57 必需门面符号）、`G4=PASS`（全仓 8 子包 53 项公开顶层值：`0 leaked, 0 forbidden, 0 unknown`）、`G5=PASS`（82 生产文件零 FFI 泄露/外部依赖/静态环）、`G7=PASS`（测试前后 PG `127.0.0.1:55439` 零孤儿库、roadmap 未修改）；
  - Contract 1：`3/3 PASS`（`[Q08-C1-F1]` `native:1/1(6181ms), js:1/1(1462ms)`、`[Q08-C1-F2]=PASS`、`[Q08-C1-F3]=PASS`），实测进度量 `q08-contract-cells-passing(up)` 由 `2` 升至 `3`；
  - 全量 `bash scripts/ci.sh` 在干净克隆上一次性退出码 `0`：`moon fmt --check` 通过、`moon info` 9 包零漂移、`moon check --deny-warn` `native`/`js` 零警告、`src/core` `wasm-gc` `10/10`、`moon test --target native` `256/256`、`moon test --target js` `256/256`；测试后 `psql` 查 `axiom_test_%` 为 `0` 行；
  - 对抗性审查与结构核验：
    - 参考判定脚本、门禁脚本与 roadmap 自 `d1`（`128f28b..HEAD`）零改动；
    - 全部 10 份 `src/migration/*_test.mbt -> *_wbtest.mbt` 逐 token 比对：12/12 既有测试与 906/906 处断言（`assert_*`/`fail`/`abort`/`inspect`）零删减弱化，9/10 文件去 `@migration.` 与格式化后 token 100% 等价，第 10 份（`kill_resume_contract_wbtest.mbt`）仅移入原仅由该文件调用的 `load_migration_op_log` 后主体 100% 等价；另新增 `src/migration/public_api_test.mbt` 黑盒覆盖全部 13 项公开值与 `MigrationEngine` V1→V2 生命周期；
    - 3 个删除的死包装函数（`apply_pre_recompute_ddl`、`simulate_cascade_deletion_scope`、`ensure_migration_control_tables_in_tx`）经 `git grep be3c51e -- src/` 核实全仓零调用者；
    - 全仓 8 子包公共表面（53 公开值、315 公开类型、7 Trait、8 错误）100% 导出于根门面 `src/pkg.generated.mbti`，`src/facade.mbt` `NodeId` 消歧文档注释清晰，`src/facade_test.mbt` 零子包旁路引用；
    - 负向封装探针验证黑盒测试调用已私有化符号（`canonical_sqlite_column_type`、`fault_injected_sqlstate`、`normalize_sql_predicate`）均被编译器以 `[4021]` 拒绝。
- **范围与下一阶段工作**：`M-01` 已闭环归档，当前里程碑切入 `M-02`（声明期防御缺口补齐 + `declaration_taboo_fuzz` 矩阵，目标退休风险 `R-05`），先执行 `M-02 Step 2.1`。

## 下一步要达成的结果

- **目标里程碑与步**：`M-02 Step 2.1` — 按 `D-03` 在纯无 FFI 的 `src/core/schema.mbt` 补齐全部声明期校验缺口，并在 `src/core/core_test.mbt` 新增 `[Q08-C2-T1]` 三目标（`native`/`js`/`wasm-gc`）声明期守卫单测矩阵，同时验证新增守卫与前序 `Q-01..Q-07` 全仓既有测试零冲突（推进退休风险 `R-05`）。
- **必须成立的不变量**：
  1. `Entity.identity` 属性若声明了 `default_value` → `Schema::new` 抛出具名 `SchemaError::InvalidIdentity`；
  2. 实体若在无 `where_clause` 的 `UniqueConstraint` 上声明了与 `Entity.identity` 完全相同的属性集合（与列顺序无关）→ `Schema::new` 抛出具名 `SchemaError::InvalidIdentity`；而在带 `where_clause` 或不同属性集上的 `UniqueConstraint` 仍被允许；
  3. 若声明了 `Entity.identity` 的实体被任何 `MergedEntity`（直接或经 `FilteredEntity` 链）纳入 `input_entities` 共享物理表 → `Schema::new` 抛出具名 `SchemaError::InvalidIdentity`；
  4. `EventDepSpec.keys`（`Transform` EventTrack、`Custom`）与 `StateTransferSpec.trigger_keys`（`StateMachine`）：
     - 若 `keys` 非空但 `mutation_type`/`trigger_mutation` 不是 `MutationEventKind::Update` → `Schema::new` 抛出具名 `SchemaError::InvalidComputation`；
     - 对每个 `key` 校验 `is_valid_dotted_path(key)`，非合法点分路径抛出具名 `SchemaError`；
     - 当目标记录不是 `_InteractionEvent_` 时，按点分路径根属性（`dotted_root_segment(key)`）核对目标记录已声明属性集合（兼容 JSON 嵌套路径如 `"meta.priority"`），缺失根属性时抛出具名 `SchemaError::UnknownReference`；
  5. **依赖环检测单一权威边界（`D-03` 第 5 条）**：结构性视图推导环仍由 `Schema::new` 以 `SchemaError::ConflictingDeclaration` 拒绝；一般计算依赖图环保持由 `ComputationSourceMap::build` / `Controller::setup` 以 `RuntimeError::CyclicComputationDependency` 权威拒绝（不在 `Schema::new` 建双副本，完整保留既有测试 `src/computations/computations_test.mbt:2355-2390` 与 `src/computations/state_machine_contract_test.mbt:322`）；工作流图环由 `ActivityCall::compile` / `ActivityManager::new` 以 `ActivityError::CyclicGraph` 权威拒绝；
  6. `src/core` 保持纯无 FFI，继续通过 `--target wasm-gc` 检查与测试，且全仓 `.mbti` 保持 `G1`/`G3`/`G4` 零漂移零泄露；
  7. `[Q08-C2-T1]` 矩阵每一条拒绝断言必须精确匹配具名 `SchemaError` 变体（禁止泛化 `catch { _ => true }`），并覆盖正向合法双胞胎对照（如带 `where_clause` 的 `UniqueConstraint` + `identity`、合法 JSON 点分路径 `trigger_keys` on `Update` 等）。
- **输入范围**：`src/core/`（主要是 `schema.mbt`、`core_test.mbt`，以及必要时同步的 `src/core/pkg.generated.mbti` 与根 `src/pkg.generated.mbti`）；如在全仓回归中发现前序测试夹具确实违反新守卫（风险 `R-05`），须核实属于守卫边界偏差还是夹具违规并记录依据；严禁修改 `docs/axiom-roadmap/axiom-roadmap.md` 或外部只读仓库，严禁在 `src/core/` 引入任何 FFI。
- **判定标准与完成条件**：
  - `node docs/axiom-facade-and-parity/reference/check_q08_contracts.mjs . --contract 2` 中 `[Q08-C2-T1]` 在 `native`、`js`、`wasm-gc` 三目标全部 `PASS`（`Q08-C2-T2..T4` 保持 `UNKNOWN` 待 Step 2.2）；
  - `node docs/axiom-facade-and-parity/reference/check_q08_gates.mjs .` 中 `G1`/`G2`/`G3`/`G4`/`G5`/`G7` 全部保持 `PASS`（零退化）；
  - `node docs/axiom-facade-and-parity/reference/check_q08_contracts.mjs . --contract 1` 保持 `3/3 PASS`；
  - 全仓受影响测试与既有测试套件零冲突（运行 `moon test --target native ./src/core ./src/computations ./src/storage ./src/runtime`、`NODE_PATH="$PWD/node_modules" moon test --target js ./src/core ./src/computations ./src/storage ./src/runtime` 及 `moon test --target wasm-gc ./src/core` 全绿，若时间允许可直接确认全量回归不冲突）；
  - 保持 `M-02` 为 `开放`（Step 2.2 完成后才标 `待审`），在 `main` 分支留下检查点提交，并在本文件末尾写明「工作者提案」。
- **下一圈可二元判定的预期（供 Cycle 3 验收者核对）**：
  1. `[Q08-C2-T1]` 在 `check_q08_contracts.mjs . --contract 2` 中由 `UNKNOWN` 转为 `PASS`（`native`/`js`/`wasm-gc` 三目标全绿，进度量 `q08-contract-cells-passing(up)` 从 `3` 升至 `4`）；
  2. `D-03` 全部 4 类新增声明期守卫（`identity`+`default_value`、`identity`+无条件同列集 `UniqueConstraint`、`identity` 入 `MergedEntity` 直接与经 `FilteredEntity` 链、`EventDepSpec.keys`/`StateTransferSpec.trigger_keys` 非 Update 与未知根属性）均抛出对应具名 `SchemaError` 且合法双胞胎放行，并经负向对抗输入验证无绕过缺口；
  3. `Contract 1`（3/3）、`G1`/`G2`/`G3`/`G4`/`G5`/`G7` 与前序 `core`/`computations`/`storage`/`runtime` 双后端及 `core` `wasm-gc` 测试零退化（`state_machine_contract_test.mbt:322` 与 `computations_test.mbt:2355-2390` 全绿）。
- **预计投入**：工作者 Step 2.1 约 `12–18 分钟`（`src/core/schema.mbt` 校验补齐、`[Q08-C2-T1]` 三目标矩阵与既有回归验证）；独立验收者 Cycle 3 约 `5–8 分钟`。

## 门禁

- **当前应红（Step 2.1 完成后仍待后续步归零）**：
  - `node docs/axiom-facade-and-parity/reference/check_q08_gates.mjs .`（仅余 `G6` 待 M-03 Step 3.2）
  - `node docs/axiom-facade-and-parity/reference/check_q08_contracts.mjs . --contract 2`（`[Q08-C2-T1]` 应绿，`T2..T4` 仍 `UNKNOWN` 待 M-02 Step 2.2）
  - `node docs/axiom-facade-and-parity/reference/check_q08_contracts.mjs . --contract 3`（待 M-03）
- **本步完成应绿**：
  - `check_q08_contracts.mjs . --contract 2` 中的 `[Q08-C2-T1]` 单元（`native`/`js`/`wasm-gc` 三目标 `PASS`）
  - `moon test --target wasm-gc ./src/core`
  - `moon test --target native ./src/core ./src/computations ./src/storage ./src/runtime` 与 `NODE_PATH="$PWD/node_modules" moon test --target js ./src/core ./src/computations ./src/storage ./src/runtime`
- **不得退化**：
  - `M-01` 已完成里程碑的全部验收命令：`check_q08_contracts.mjs . --contract 1`（3/3 `PASS`）、`G1`/`G2`/`G3`/`G4`/`G5`/`G7` 全 `PASS`
  - 全仓 `.mbti` 零漂移零分歧、`src/core` 纯无 FFI、既有测试（`>= 256`）零删减弱化、`docs/axiom-roadmap/axiom-roadmap.md` 未修改

## 工作者提案

（待 M-02 Step 2.1 工作者填写）
