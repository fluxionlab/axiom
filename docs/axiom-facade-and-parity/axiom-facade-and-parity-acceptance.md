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

- **本步（`M-02 Step 2.1`）做了什么**：
  1. 在纯无 FFI 的 `src/core/schema.mbt` 补齐 `D-03` 全部 4 类新增声明期校验守卫（零公共 `.mbti` 漂移、继续保持环检测单一权威边界）：
     - **守卫 1（`Entity.identity` 属性禁用 `default_value` 与 `computed_expr`）**：在 `validate_entity_identity` 中对每个 `identity` 属性拦截 `prop.default_value is Some(_)` 与 `prop.computed_expr is Some(_)`，抛出具名 `SchemaError::InvalidIdentity`；
     - **守卫 2（`Entity.identity` 与无条件同列集 `UniqueConstraint` 互斥）**：在 `validate_entity_identity` 中遍历 `entity.constraints`，对 `where_clause is None` 且属性集合与 `Entity.identity` 完全相同（忽略列顺序）的约束抛出具名 `SchemaError::InvalidIdentity`，同时放行带 `where_clause` 的部分唯一约束以及子集/超集/不相交列集的无条件唯一约束；
     - **守卫 3（声明 `Entity.identity` 的实体禁止作为 `MergedEntity` 输入共享物理表）**：在 `validate_schema` 2c 阶段对每个 `MergedEntity` 通过 `collect_concrete_entity_roots` 穿透直接输入、单/多跳 `FilteredEntity` 链、嵌套 `MergedEntity` 及 `Filtered(SubMerged)` 链检查全部具体根实体，命中 `rent.identity is Some(_)` 即抛出具名 `SchemaError::InvalidIdentity`（不依赖声明顺序，且保留 `FilteredEntity` 直接构建于 `Entity.identity` 之上而不入 `MergedEntity` 的合法能力）；
     - **守卫 4（`EventDepSpec.keys` 与 `StateTransferSpec.trigger_keys` 校验）**：抽取共享辅助 `validate_mutation_event_keys`，统一接入 `validate_event_deps`（覆盖 `Transform` EventTrack 与 `Custom`）与 `StateMachine`（覆盖 `StateTransferSpec.trigger_keys`）：当 `keys` 非空但 `mutation_type`/`trigger_mutation != MutationEventKind::Update` 抛出 `SchemaError::InvalidComputation`；对每个 `key` 校验 `is_valid_dotted_path(key)`，非法路径抛出 `SchemaError::InvalidComputation`；当目标记录不是 `_InteractionEvent_` 时按 `dotted_root_segment(key)` 核对目标实体/关系/过滤视图/合并视图已知字段集合（兼容 JSON 点分路径如 `"meta.priority"` 与关系属性路径），缺失根属性抛出具名 `SchemaError::UnknownReference`。
  2. 在 `src/core/core_test.mbt` 新增 3 组 `[Q08-C2-T1]` 三目标（`native`/`js`/`wasm-gc`）单元矩阵测试，逐条匹配精确具名 `SchemaError` 变体（零通配 `catch { _ => true }`），完整覆盖全部 4 类新增守卫、合法双胞胎对照、全局字典 `StateMachine` 与关系挂载 `Transform`、`Filtered(SubMerged(IdEnt))` 嵌套链以及既有保留字段/重复名/视图环/计算归属守卫。
  3. **风险 `R-05` 全仓回归发现与处置**：运行全量 `bash scripts/ci.sh` 时，新守卫 2 在 `src/migration/kill_resume_contract_wbtest.mbt:302-308` 精准拦截了一处既有测试夹具违规：`KTag` 实体同时在同一列 `["slug"]` 上声明了 `EntityIdentity("ktag_slug_ident", ["slug"])` 与无条件 `UniqueConstraint("ktag_slug_uq", ["slug"])`（语义矛盾）。经核查该夹具原意为在 V2 新建表上同时演练三种受管约束（`EntityIdentity` + `Unique` + `NonNull`），属于典型的测试夹具不规范而非守卫过严；因此为 `KTag` 增补可空属性 `code` 并将 `UniqueConstraint` 改为独立列 `["code"]`（`ktag_code_uq`），保留全部三种约束覆盖且零断言删减。修正后全仓 `bash scripts/ci.sh`（`wasm-gc 13/13`、`native 259/259`、`js 259/259`）一次性通过。
  4. **交验收前变异自查**：在临时目录 `/tmp/axiom-step21-selfcheck`（验完已删）逐一屏蔽 6 处守卫分支（1、2、3、4a、4b、4c），`[Q08-C2-T1]` 在 `wasm-gc` 下 6/6 立即变红（`ALL_MUTATIONS_CAUGHT=true`，证据：`docs/axiom-facade-and-parity/evidence/cycle-3/step21_selfcheck.txt`）。
- **代码检查点提交**：`0be2b0b5b2253c4fe0ac7da4480492f00929c50f`（分支 `main`）。
- **实际投入**：约 `13 分钟`（10:27–10:40 CST；符合预计 `12–18 分钟`）。
- **对照预期的完成情况**（保持 `M-02` 为 `开放`，待验收者独立复验）：
  - 预期 1（`[Q08-C2-T1]` 在 `check_q08_contracts.mjs . --contract 2` 中转 `PASS`，三目标全绿，进度量 `3 -> 4`）：工作者自测已达标（`native:3/3(39ms), js:3/3(55ms), wasm-gc:3/3(34ms)`；`T2..T4` 保持 `UNKNOWN` 待 Step 2.2，证据：`evidence/cycle-3/step21_contract2.txt` / `.json`）；
  - 预期 2（`D-03` 全部 4 类新增守卫抛出具名 `SchemaError`、合法双胞胎放行且 6/6 守卫变异自查变红）：工作者自测已达标（证据：`src/core/core_test.mbt`、`evidence/cycle-3/step21_selfcheck.txt`）；
  - 预期 3（`Contract 1` 3/3、`G1`/`G2`/`G3`/`G4`/`G5`/`G7` 与全仓测试零退化）：工作者自测已达标——不仅受影响 4 包 `169/169` 双后端全绿，全量 `bash scripts/ci.sh` 亦通过（`wasm-gc 13/13`、`native 259/259`、`js 259/259`，后置 `G7=PASS` 零孤儿 PG 库，证据：`evidence/cycle-3/step21_gates.txt`、`step21_contract1.txt`、`step21_ci.txt`、`step21_post_ci_g7.txt`）。
- **进度量的本步值及来源**：`q08-contract-cells-passing(up)` 本步工作者自测值为 `4`（Contract 1 `3/3` + Contract 2 `1/4` `[Q08-C2-T1]`），来源：`docs/axiom-facade-and-parity/evidence/cycle-3/step21_contract1.txt` 与 `step21_contract2.txt`（待 Cycle 3 独立验收者独立复跑确认并 `progress append`）。
- **下一步提案及理由**：Cycle 3 验收通过后进入 `M-02 Step 2.2`（按 `D-04` 建成 `src/declaration_taboo_fuzz_test.mbt`：`[Q08-C2-T2]` `mulberry32` 随机环绕 Schema 禁忌矩阵 `>= 20` 格 + 合法双胞胎 `>= 6` 格、`[Q08-C2-T3]` 坏真值敏感性自检、`[Q08-C2-T4]` 编译期不可表达登记，通过默认与 `--taboo-seeds 8` 压测及全量 `ci.sh`，退休风险 `R-05` 并将 `M-02` 标为 `待审`）。
- **复评或换量提案**：无（进度量 `q08-contract-cells-passing(up)` 与估算均按计划推进）。
- **向主 agent 提过的问题及得到的回答**：无（Task、设计文档 `D-03` 与验收记录已清晰界定全部规则与风险 `R-05` 夹具违规处置分支）。
