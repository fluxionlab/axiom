# 验收记录：axiom-facade-and-parity（Q-08）

## 未闭合缺陷

无（Cycle 4 独立复验 `M-02 Step 2.2` / `M-02` 闭环提交 `c671b94` / `5869a98` 全部 3 条预期命中，无阻塞实现缺陷、验证缺口或契约定义缺陷，结论：**接受**；`M-02` 标为 **已完成**，`milestones: 1/3 -> 2/3`，风险 `R-05` 标为 **已退休**，`risks: 4/6 -> 5/6`，进度量 `q08-contract-cells-passing(up)` 由 `4` 升至 `7`，切换至 `M-03 Step 3.1`）。

## 根因与范围

- **Cycle 4 独立复验基线与结果**（全新干净克隆 `/tmp/axiom-q08-verify-c4`，提交 `5869a98` 含代码检查点 `c671b94`，验完已删 `CLEANUP_OK`，证据：`docs/axiom-facade-and-parity/evidence/cycle-4/verifier_c4_report.txt`）：
  - **门禁核验（`check_q08_gates.mjs .`）**：`G1=PASS`、`G2=PASS`、`G3=PASS`（8/8 子包、57/57 必需门面符号）、`G4=PASS`（全仓 8 子包 53 公开顶层值：`0 leaked, 0 forbidden, 0 unknown`）、`G5=PASS`（82 生产文件零 FFI 泄露/外部依赖/静态环）、`G7=PASS`（PG `127.0.0.1:55439` 零孤儿库、无 5432/iris-wt-、roadmap 未修改）；仅余 `G6=FAIL`（按计划归属 `M-03 Step 3.2`）；
  - **Contract 1 非退化（`check_q08_contracts.mjs . --contract 1`）**：`3/3 PASS`（`[Q08-C1-F1]` `native:1/1(7947ms), js:1/1(1529ms)`、`[Q08-C1-F2]=PASS`、`[Q08-C1-F3]=PASS`）；
  - **Contract 2 闭环（`check_q08_contracts.mjs . --contract 2` 与 `--taboo-seeds 8`）**：均达到 **`4/4 PASS`**（`[Q08-C2-T1]` 三目标 `native:3/3, js:3/3, wasm-gc:3/3`、`[Q08-C2-T2]` 默认与 8 种子双后端全绿、`[Q08-C2-T3]` 与 `[Q08-C2-T4]` 双后端全绿）；verbose 回显核实 `@axiom.get_env("AXIOM_TABOO_SEEDS")` 在 `native` 与 `js` 双后端均真实生效（默认 `seeds=3` → `144/144`、`seeds=8` → `384/384`、`seeds=20` → `960/960`）；实测进度量 `q08-contract-cells-passing(up)` 由 `4` 升至 `7`；
  - **全量 CI 与 PG 隔离（`bash scripts/ci.sh`）**：在干净克隆上一次性退出码 `0`（`wasm-gc 13/13`、`native 262/262`、`js 262/262`，较 `M-02 Step 2.1` 净增 3 项 `[Q08-C2-T2..T4]`）；测试后 `G7=PASS` 且直连 `127.0.0.1:55439` `psql` 查 `axiom_test_%` 为 `0` 行；
  - **对抗性审查与独立跨包守卫变异**：
    - `docs/axiom-facade-and-parity/reference/`、`scripts/ci.sh` 与 `docs/axiom-roadmap/axiom-roadmap.md` 自 `d1`（`128f28b..HEAD`）零改动；全仓 9 份 `.mbti` 自 `M-01`（`f3cba7f..HEAD`）零漂移；代码改动仅限 `src/declaration_taboo_fuzz_test.mbt` 与 `src/moon.pkg`（`for "test"` 增 `moonbitlang/core/debug`）；
    - 逐行审计 `src/declaration_taboo_fuzz_test.mbt`（对照 `D-04` 与只读参考 `interaqt/tests/runtime/declarationTabooFuzz.spec.ts`）：确认 42 个禁忌格全部精确匹配具名结构化错误变体（零通配 `catch { _ => true }`）、失败报告含 `[taboo|legal_twin]`、精确格名与 `seed`；6 个合法双胞胎全部基于真实内存 SQLite + `Controller::setup()` 端到端写入/派发/查询校验；`[Q08-C2-T3]` 通过同一真实评估引擎覆盖 4 项故障注入 + 3 项无注入负向探针；`[Q08-C2-T4]` 登记 6 项编译期不可表达禁忌并完成无通配穷尽 `match` 与类型绑定审计；
    - 独立运行 `AXIOM_TABOO_SEEDS=20`（960 场景）双后端全绿，并在干净克隆上对与工作者自查不同的 3 处跨包真实守卫做变异注入：（1）`src/activity/graph.mbt` 将 `CrossLevelTransfer` 降级为 `UnknownTransferEndpoint` → 立即以 `exit=2` 拒收并打印 `cell='activity_cross_level_transfer' seed=1`（验证无错误变体错配放行）；（2）`src/runtime/scheduler.mbt` 绕过 `CyclicComputationDependency` → 立即以 `exit=2` 拒收并打印 `cell='cyclic_computation_dependency' seed=1`；（3）`src/core/schema.mbt` 绕过 `EventDepSpec.keys` 校验 → 立即以 `exit=2` 拒收并同时报错 `transform_event_dep_keys_non_update` 与 `transform_event_dep_keys_unknown_property`；还原后 `48/48` 全绿。
- **范围与下一阶段工作**：`M-01` 与 `M-02` 已闭环（`2/3` 里程碑完成，`5/6` 风险退休）。进入最终里程碑 `M-03` 的第一步 `M-03 Step 3.1`，按 `D-05` 建成经顶层 `@axiom` 门面串联全部 8 个子系统的四象限（SQLite / 真实 PostgreSQL `127.0.0.1:55439` × `native` / `js`）全栈领域应用端到端对账套件。

## 下一步要达成的结果

- **目标里程碑与步**：`M-03 Step 3.1` — 按 `D-05` 在 `src/full_stack_parity_e2e_test.mbt` 经由顶层 `@axiom` 门面实现全部 8 子系统融合的完整领域应用端到端测试（`[Q08-C3-E1]` SQLite 与 `[Q08-C3-E2]` PostgreSQL），通过四象限逐字节规范化快照机检对账（`sqlite_native === sqlite_js === pg_native === pg_js`），暴露并根因修复任何跨子系统集成缺陷，保持 `M-03` 为 `开放` 交 Cycle 5 独立验收。
- **必须成立的不变量**：
  1. **纯顶层 `@axiom` 门面调用**：`src/full_stack_parity_e2e_test.mbt` 的领域建模、驱动管理、交互派发、同步计算、工作流、异步计算与在线迁移调用均通过顶层 `@axiom` 门面完成（不绕回直接导入子包生产 API）。
  2. **单一内聚领域应用串联全部 8 个子系统（按 `D-05` 与 `REQ-05`）**：
     - **多基数关系矩阵**：在同一领域模型中覆盖 `1:n`、`n:n`（带关系扩展属性）、`1:1`（`is_target_reliance=true` 从属级联删除）及 `n:n` 自对称关系（`is_symmetric=true`）；
     - **自然键幂等集合观测**：`Entity.identity` 重复观测收敛至同一记录且保留既有字段；
     - **复合派生视图**：`FilteredEntity` 与 `MergedEntity` 写入/更新后成员投影与读取一致；
     - **全套同步计算**：`Count`、`Summation`、`WeightedSummation`、`Average`、`Every`、`Any`、`StateMachine`、`ScopedSequence`（分区单调序号）、`RealTime`（经注入 `ManualClock` 推进时间边界重算）以及全局 `RealDictionary`；
     - **多角色并发工作流（`Activity`）**：包含顺序步骤、并发分组（`ActivityGroup::every` 双签）与条件网关（`Gateway::exclusive_split`）的真实 `ActivityManager` 派发与完结；
     - **跨事务异步计算（`AsyncComputationEngine`）**：在同一业务模型上经历 `Sync` → `Async` → 陈旧任务跳过（`stale-task`）+ 最新任务 `Applied` → `cleanup_async_tasks` 终态清理；
     - **在线 Schema 迁移与回填（`MigrationEngine` V1→V2）**：V1 基线清单写入 → V2 新增带默认值回填的事实属性及新增派生汇总计算 → `generate_migration_diff` → `approve_migration_diff` → `migrate` → V2 下继续派发交互并验证全量状态收敛。
  3. **四象限逐字节规范化快照对账（按 `D-05` 与 `check_q08_contracts.mjs` 契约）**：
     - `[Q08-C3-E1]`（SQLite）在 `native` 与 `js` 下均向 stdout 输出且仅输出一行 `AXIOM_Q08_SNAPSHOT:sqlite=<canonical_json>`；
     - `[Q08-C3-E2]`（真实 PostgreSQL，经 `@axiom.with_isolated_pg_db` 连接 `127.0.0.1:55439` 独立临时库并自动清理）在 `native` 与 `js` 下均向 stdout 输出且仅输出一行 `AXIOM_Q08_SNAPSHOT:postgres=<canonical_json>`；
     - 快照必须为按键序规范化的合法 JSON，覆盖所有领域表记录、派生聚合值、序列号、工作流状态、异步任务表、迁移清单哈希及 V2 派发后状态（不得为规避差异而抹除业务字段；随机/非确定性物理主键或时间戳如出现须以确定性逻辑键/注入时钟归一化）；
     - 经 `check_q08_contracts.mjs . --contract 3 --skip-ci` 机检满足 `sqlite_native === sqlite_js === pg_native === pg_js`，`[Q08-C3-E1]` 与 `[Q08-C3-E2]` 均达到 `PASS`。
  4. **架构、安全红线与既有能力零退化**：
     - 若跨子系统组合暴露真实生产 bug，必须在根因所在子包修复并补回归测试，同时保持全仓 `.mbti` 满足 `G1`/`G3`/`G4` 零泄露零漂移零分歧、`src/core` 保持纯无 FFI 通过 `wasm-gc`；
     - PostgreSQL 测试严格仅连 `127.0.0.1:55439` 并通过隔离库自动清理，运行后 `G7=PASS`（零孤儿库、无 5432/iris-wt-、roadmap 未修改）；
     - 不得删减弱化任何既有测试（全仓测试数 `>= 264`）。
- **输入范围**：`src/full_stack_parity_e2e_test.mbt`（如跨子系统集成暴露真实缺陷，允许修复对应根因生产包并补充回归测试，须同步更新并核对 `.mbti` 与门禁）。
- **判定标准与完成条件**：
  - `node docs/axiom-facade-and-parity/reference/check_q08_contracts.mjs . --contract 3 --skip-ci` 中 `[Q08-C3-E1]` 与 `[Q08-C3-E2]` 均为 `PASS`（4 象限逐字节 `4-quadrant-parity=EQUAL`）；
  - `node docs/axiom-facade-and-parity/reference/check_q08_contracts.mjs . --contract 1` 保持 `3/3 PASS`；
  - `node docs/axiom-facade-and-parity/reference/check_q08_contracts.mjs . --contract 2` 保持 `4/4 PASS`；
  - `node docs/axiom-facade-and-parity/reference/check_q08_gates.mjs .` 保持 `G1`/`G2`/`G3`/`G4`/`G5`/`G7` 全部 `PASS`（测试后 PG `127.0.0.1:55439` 零孤儿库）；
  - 完成交给验收前的自查（例如在临时副本中破坏某个跨子系统派生值或仅在单个方言改动字段，确认四象限判定器立即 `FAIL`，还原后恢复全绿）；
  - 提交检查点，保持 `M-03` 为 `开放`（留待 Step 3.2 完成 `[Q08-C3-P1]`、`[Q08-C3-R1]` 与全量 `ci.sh` 后再标 `待审`），并在本文件末尾写明「工作者提案」。
- **下一圈可二元判定的预期（供 Cycle 5 验收者核对）**：
  1. `check_q08_contracts.mjs . --contract 3 --skip-ci` 中 `[Q08-C3-E1]` 与 `[Q08-C3-E2]` 从 `UNKNOWN` 转为 `PASS` 且机检 `4-quadrant-parity=EQUAL`（进度量 `q08-contract-cells-passing(up)` 从 `7` 升至 `9`）；
  2. `src/full_stack_parity_e2e_test.mbt` 经顶层 `@axiom` 门面完整覆盖 `D-05` 全部 8 个子系统能力（4 类关系、`Entity.identity`、`FilteredEntity` + `MergedEntity`、全套同步算子含 `StateMachine`/`ScopedSequence`/`RealTime`/`RealDictionary`、`Activity` 并发组+网关、`AsyncComputationEngine` 含陈旧跳过+清理、`MigrationEngine` V1→V2 迁移回填与 V2 派发），规范化快照包含上述全部领域状态且无字段省略伪装；
  3. `Contract 1`（3/3）、`Contract 2`（4/4）与 `G1`/`G2`/`G3`/`G4`/`G5`/`G7` 零退化，测试后 PG `127.0.0.1:55439` 零孤儿库。
- **预计投入**：工作者 Step 3.1 约 `18–26 分钟`（8 子系统融合建模、规范化快照序列化与四象限 SQLite/PG × `native`/`js` 联调）；独立验收者 Cycle 5 约 `6–10 分钟`（干净克隆复验 `E1/E2` 四象限对账、快照内容审计、分歧注入对抗与回归核验）。

## 门禁

- **当前应红（Step 3.1 完成后仍待 Step 3.2 归零）**：
  - `node docs/axiom-facade-and-parity/reference/check_q08_gates.mjs .`（仅余 `G6` 待 Step 3.2）
  - `node docs/axiom-facade-and-parity/reference/check_q08_contracts.mjs . --contract 3 --skip-ci`（`[Q08-C3-P1]` 仍 `UNKNOWN`、`[Q08-C3-R1]` 仍 `FAIL`，归属 Step 3.2）
- **本步完成应绿**：
  - `[Q08-C3-E1]` 与 `[Q08-C3-E2]` 在 `check_q08_contracts.mjs . --contract 3 --skip-ci` 中均为 `PASS`（`4-quadrant-parity=EQUAL`）
- **不得退化**：
  - 已完成里程碑 `M-01`、`M-02` 的全部验收命令：`check_q08_contracts.mjs . --contract 1`（`3/3 PASS`）、`check_q08_contracts.mjs . --contract 2`（`4/4 PASS`）、`G1`/`G2`/`G3`/`G4`/`G5`/`G7` 全 `PASS`
  - 全仓 `.mbti` 零漂移零分歧、`src/core` 纯无 FFI（`wasm-gc` `>= 13/13`）、既有测试（`>= 262`）零删减弱化、PG `127.0.0.1:55439` 零孤儿库、`docs/axiom-roadmap/axiom-roadmap.md` 未修改

## 工作者提案

- **本步做了什么**（代码检查点提交：`a8cc84502cac5e626f7a0b1f34bbfd955d87c565`）：
  1. 在 `src/full_stack_parity_e2e_test.mbt` 中**完全经由顶层 `@axiom` 门面**（零 `@core`/`@driver`/`@storage`/`@runtime`/`@computations`/`@activity`/`@async_computations`/`@migration` 直接引用）实现了 `D-05` 规定的单一内聚 8 子系统综合领域应用——**多商户订单履约与风控审批系统（Multi-Merchant Order Fulfillment & Risk Approval）**，封装为参数化核心场景 `run_fulfillment_parity_scenario(driver)` 并提供 `[Q08-C3-E1]`（SQLite）与 `[Q08-C3-E2]`（真实 PostgreSQL `127.0.0.1:55439`，经 `@axiom.with_isolated_pg_db` 自动创建并清理隔离临时库）两个黑盒端到端测试：
     - **多基数关系矩阵**：`MerchantOrders`（`1:n`）、`OrderRiskTags`（`n:n` + 关系扩展属性 `priority`）、`OrderShipment`（`1:1` + `is_target_reliance=true`，经 `rejectOrder` → `deleteOrder(ORD-A3)` 实测级联删除 `Shipment TRK-A3`）、`MerchantPartners`（`n:n` `is_symmetric=true` + 属性 `tier`，双侧水合对称查询核验）；
     - **自然键幂等集合观测**：`PaymentReceipt`（`Entity.identity` on `["merchant_code", "external_tx_id"]`）重复观测收敛至同一记录并保留初始 `paid_amount=400`，不同自然键创建独立第二条记录；
     - **复合视图**：`HighValueOrder`（`FilteredEntity` on `Order`，`amount >= 1000`）与 `ReviewCase`（`MergedEntity` 合并 `Order` 与 `Dispute`，包含 5 条 `Order` 与 1 条 `Dispute`）；
     - **全套同步计算 + 业务事务与钩子**：`Merchant.order_count`（`Count`）、`total_amount`（`Summation`）、`weighted_risk`（`WeightedSummation`）、`avg_amount`（`Average`）、`all_settled`（`Every`，同时覆盖 `true` 与 `false` 分支）、`has_high_value`（`Any`，同时覆盖 `true` 与 `false` 分支）、`Order.status`（`StateMachine`：`pending -> approved -> settled` / `rejected`）、`Order.invoice_no`（`ScopedSequence` 按 `merchant_code` 分区单调分配并跨 V1→V2 延续）、`Order.sla_state`（`RealTime` + 注入 `ManualClock` 两次时间边界推进重算）、全局 `RealDictionary`（`platform_gmv`）、`createOrder` 条件准入拒绝（`AdmissionDenied`）、`post_commit` 钩子与 `run_in_business_transaction` 批量原子结算；
     - **多角色并发工作流（`Activity`）**：`RiskApprovalFlow`（`submit_review` → 并发双签 `ActivityGroup::every("dual_signoff")` → 条件排他网关 `Gateway::exclusive_split("risk_gate")` → `finalize_approve` / `finalize_reject` → `exclusive_join`），实测越序调用触发 `ActivityStateError::InteractionNotAvailable`，并端到端跑完**放行**与**驳回**两条网关分支（含持久化 `_Activity_` 状态与 `@axiom.find_activity_events` 事件核验）；
     - **跨事务异步计算（`AsyncComputationEngine`）**：`Order.external_credit_score` 串联同步快路径 `SyncValue`（`ORD-A1=740`, `ORD-G1=725`）→ 共享 `freshness_key="credit:batch-v1"` 跨记录陈旧任务跳过 `Skipped(StaleTask)`（`ORD-A2` `T1`）+ 最新任务 `Applied`（`ORD-B1=880`）→ `updateOrderAmount` 更新后单记录 `Applied`（`ORD-A2=895`）→ `cleanup_async_tasks` 终态清理（移除全部 3 条终态任务、任务表归零）→ V2 下新订单异步投递 `Applied`（`ORD-B2=915`）；
     - **在线 Schema 迁移（V1→V2）与回填**：`MigrationEngine::setup(..., install())` 写入 V1 基线清单 → V2 为作为 `MergedEntity` 输入的 `Order` 新增带默认值 `"USD"` 回填的事实属性 `currency`、为 `Merchant` 新增派生聚合 `high_value_order_count`、新增全局字典 `v2_high_value_count` → `generate_migration_diff` → `approve_migration_diff` → `migrate`（`fact_backfill_count=1`, `rebuild_count=2`）→ V2 下继续派发 `ORD-B2`（显式 `currency="EUR"`）并验证全部派生值、视图、序号与迁移清单哈希完全收敛；
     - **按键序规范化 JSON 快照（`5603` 字节）**：使用严格词典序 `e2e_lex_compare` 对全部对象键与数组排序、对所有记录物理 ID 映射为确定性逻辑键，覆盖全部实体、派生值、视图、4 类关系、字典、工作流状态与事件、异步任务生命周期及 V1→V2 迁移运行记录，按契约向 stdout 输出唯一 `AXIOM_Q08_SNAPSHOT:{sqlite,postgres}=<canonical_json>`。
  2. 交付前在隔离副本 `/tmp/axiom-q08-selfcheck-s31`（验完已删除）执行两项对抗自查：
     - **单方言字段分歧注入**（仅在 PostgreSQL 输出中将 `platform_gmv` `4850 -> 4851`）→ `[Q08-C3-E2]` 立即 `FAIL` 并精准定位 `4-quadrant divergence ... diff@1078`；
     - **跨包真实生产缺陷注入**（破坏 `src/computations/summation.mbt` 中 `WeightedSummation` `w * v -> w * v + 1.0`）→ `[Q08-C3-E1]` 与 `[Q08-C3-E2]` 均立即 `FAIL`（`2602 != 2600`）；
     - 还原后全部恢复 `PASS`（`4-quadrant-parity=EQUAL(sha256=fd0dc6d53a312893)`）。
- **实际投入**：活动墙钟约 `12 分钟`（11:08–11:20 CST，优于预计 `18–26 分钟`）；付费外部调用 `0`。
- **对照预期的完成情况**（工作者自测，待 Cycle 5 独立验收者复验）：
  1. `check_q08_contracts.mjs . --contract 3 --skip-ci` 中 `[Q08-C3-E1]` 与 `[Q08-C3-E2]` 均转为 `PASS`，四象限（SQLite/PG × `native`/`js`）规范化快照 `5603` 字节逐字节一致（`sha256=fd0dc6d53a312893`，`4-quadrant-parity=EQUAL`）；
  2. `src/full_stack_parity_e2e_test.mbt` 经顶层 `@axiom` 门面完整覆盖 `D-05` 全部 8 子系统能力（0 处子包直接引用），快照完整涵盖全部领域记录、派生值、工作流、异步任务与迁移状态；
  3. `Contract 1`（`3/3 PASS`）、`Contract 2`（`4/4 PASS`）与 `G1`/`G2`/`G3`/`G4`/`G5`/`G7` 全 `PASS`（测试后 PG `127.0.0.1:55439` 零孤儿库、无 5432/iris-wt-、roadmap 未改动），根包测试数由 `29` 增至 `31`（全仓 `264`）。
- **进度量的本步值及来源**：`q08-contract-cells-passing(up) = 9`（Contract 1 `3/3` + Contract 2 `4/4` + Contract 3 `2/5` `[Q08-C3-E1/E2]`；证据：`docs/axiom-facade-and-parity/evidence/cycle-5/worker_s31_gates_and_contracts.txt`；待验收者独立复跑确认）。
- **里程碑状态**：保持 `M-03` 为 `开放`（`[Q08-C3-P1]`、`[Q08-C3-R1]` 与全量 `[Q08-C3-CI]` 归属 `M-03 Step 3.2`）。
- **下一步提案及理由**：建议 Cycle 5 独立验收通过后推进 **`M-03 Step 3.2`**（编写 `src/perceus_stress_test.mbt` `[Q08-C3-P1]` 并验证 6 点等步长 RSS 曲线，建立 `src/README.mbt.md -> ../README.mbt.md` 并完善含 `>= 5` 个 `@axiom` 门面 `mbt check` 块的 `README.mbt.md` `[Q08-C3-R1]`，跑通全仓 12/12 契约、扩展 `--taboo-seeds 8` 与完整 `bash scripts/ci.sh` 后将 `M-03` 标为 `待审`）。
- **复评或换量提案**：无（进度量单调推进 `7 -> 9`，跨 8 子系统集成未暴露阻塞性生产 bug，无须复评或换量）。
- **向主 agent 提过的问题及得到的回答**：无。
- **证据位置**：
  - `src/full_stack_parity_e2e_test.mbt`（检查点提交 `a8cc84502cac5e626f7a0b1f34bbfd955d87c565`）
  - `docs/axiom-facade-and-parity/evidence/cycle-5/worker_s31_gates_and_contracts.txt`
  - `docs/axiom-facade-and-parity/evidence/cycle-5/worker_s31_selfcheck.txt`
