# 运行记录：axiom-erstorage-views-and-fuzz（ERStorage 完整关系矩阵、三值逻辑、视图级联与三大存储模糊防线）

本任务属于队列 `/Users/camus/Work/fluxionlab/axiom/docs/axiom-roadmap/axiom-roadmap.md`。主 agent 在任何终止出口（状态头 status 为 已完成、停止尝试、不可实现 或 协议失败）向用户报告之后，使用 `prompt/skill/new-antigravity-session.md` 中的方法启动一个新的 chat，prompt 为 `Please execute /Users/camus/Work/fluxionlab/axiom/docs/axiom-roadmap/axiom-roadmap.md`，启动参数 `-w /Users/camus/Work/fluxionlab/axiom --model gemini-4-neon-high`，只要启动就可以结束，不要自己执行队列文档。主会话中断后恢复的主 agent 到终态时同样执行本条。

- 生成印记：`generated-by: orchestrated-task | template-sha256: 3fd969da1032 | generated-at: 2026-12-08`
- 任务文件：`docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-task.md`
- 执行环境说明：Antigravity 平台；子角色（独立评审、工作者、验收者）经原生 `invoke_subagent`（`TypeName="self"`, `Model="inherit"`）与 `send_message` 派发与续用。

---

## [Design Round 0] 主 agent — 首次立项

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：完成任务文件生成（`docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-task.md`，模板哈希 `3fd969da1032`）与七部分齐备的首次立项设计文档；通过三组真实最小验证实验退休全部 3 项立项期义务风险：`R-01`（SQLite 系统 3.54.0 + Node 26 `node:sqlite` 3.53.4 与 `axiom-pg-test` PG 18.4 在 14 组三值 `NULL`、`ORDER BY ... NULLS LAST/FIRST`、`PRAGMA case_sensitive_like = ON` + `LIKE ESCAPE` 与 `LIMIT/OFFSET` 查询上 100% 逐行一致）、`R-02`（`check_q03_gates.mjs` 负向验证直接递归 `Record <-> HydratedRelation` 触发 `PERCEUS_MUTABLE_CYCLE`，正向验证 Arena 树表达 `RelatedRecord -> HydratedNode -> HydratedNodeLinks(Int32)` 0 违例）、`R-03`（单隔离 PG 库内 `DROP SCHEMA public CASCADE; CREATE SCHEMA public;` 实测 `40` 种子 `157.5 ms`、`150` 种子 `570.8 ms` 且 `orphanDbs=[]`）；建成并资格化 `reference/check_q03_gates.mjs`（1 正 6 负 + Arena 正向对照全命中）与 `reference/check_q03_contracts.mjs`（18 单元契约矩阵基线切片留证 + 未知标签/失败单元/单单元通过正负对照）。同步核实并纳入下游 `Q-04`/`Q-05`/`Q-06` 三处跨子包冻结接口需求（`D-06`）。准备派发首次立项独立评审。
- **上一轮预期核对**：无（首次进入）。
- **本轮预期与预计投入**：预期独立评审核验四条件并给出 `通过`（或精准指出少量需修订阻塞项）；预计独立评审活动墙钟 3–5 分钟。
- **偏离说明**：无。
- **证据位置**：
  - `docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-task.md`
  - `docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz.md`
  - `docs/axiom-erstorage-views-and-fuzz/reference/check_q03_gates.mjs`
  - `docs/axiom-erstorage-views-and-fuzz/reference/check_q03_contracts.mjs`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/d0/baseline_ci.log`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/d0/r01_dialect_3vl_order_like_probe.log`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/d0/r03_pg_difffuzz_reset_benchmark.log`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/d0/check_q03_gates_controls.log`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/d0/check_q03_contracts_slice.log`
- **本轮用量**：无（执行环境未报告 token/费用明细）。
- **活动墙钟**：约 9 分钟（含任务文件生成、基线 CI、三组真实实验、两份可执行判定器开发与正负对照资格化）。
- **下一步**：派发独立评审（进入方式：首次立项的评审）。

---

## [Design Round 0 -> 1] 独立评审 — 首次立项的评审

- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：`需要修订`（`design-round` 更新为 `1/3`，`status` 保持 `立项中`）。登记 2 项阻塞问题（`B-01`、`B-02`）与 3 项非阻塞注意事项（`N-01`、`N-02`、`N-03`）。
- **上一轮预期核对**：
  - 预期 1（独立评审核验四条件并给出 `通过` 或精准指出少量需修订阻塞项）：**命中**（精准定位 2 项可立即复现的结构性阻塞问题并附源码/门禁实验证据，见 `docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-review.md`）。
  - 预期 2（预计独立评审活动墙钟 3–5 分钟）：**未命中（实测约 6.5 分钟）**（因额外对下游 `Q-04`/`Q-05`/`Q-06` 冻结面做了全量 `.mbti`/源码对照并执行临时副本门禁复现实验）。
- **本轮预期与预计投入**：
  - 预期 1：主 agent 修订 `D-02` 第 5 条使 `RelationQuery` 与全部多级查询/水合类型均满足 Perceus 无可变循环，并在临时副本或实验中经 `check_q03_gates.mjs` 实测 `0` 违例后更新 `R-02` 证据。
  - 预期 2：主 agent 修订 `D-04` 第 4 条与 `D-06` 第 2 条，补齐 `ComputationSourceMap` 对四类视图（含跨实体谓词）到基础生产者的拓扑边、`Scheduler::propagate` Phase A 对 `Relation` 目标的路由，以及 `Controller`/`ActionWriteContext`/`BusinessTransactionScope` 的 `update_relation` 事务写入口。
  - 预计投入：再设计 1 轮（约 5–8 分钟）+ 复审 1 轮（约 3 分钟）。
- **偏离说明**：无。
- **证据位置**：
  - `docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-review.md`
  - 独立评审实测 `check_q03_gates.mjs`（基线 `passed=7, failed=0, unknown=0, medianPkgMs=7.58ms`；临时副本注入 `RelationQueryTestProbe { relations: Array[RelationQueryTestProbe] }` 触发 `exit=1, PERCEUS_MUTABLE_CYCLE`）
  - 独立评审实测 `check_q03_contracts.mjs --contract all`（基线 `0/18`, `native 63/63 (1277.78ms)`, `js 63/63 (883.96ms)`, `gatesExit=0`）
  - 源码核查：`src/storage/types.mbt`、`src/runtime/scheduler.mbt`（L41–L103、L181–L230、L406–L408、L693–L736）、`src/runtime/controller.mbt`（L510–L524、L1476–L1552）
- **本轮用量**：无（执行环境未报告 token/费用明细）。
- **活动墙钟**：约 6.5 分钟。
- **下一步**：主 agent 进入「再设计」（`design-round: 1/3`），存快照 `design-d1`，处置账本 `open` 项 `B-01`、`B-02` 后再次提请首次立项独立评审。

---

## [Design Round 1] 主 agent — 再设计（响应 d0 阻塞项 B-01、B-02）

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：已存快照 `design-d1`，完整修订并闭合 `B-01` 与 `B-02`（未将非阻塞注意事项 `N-01..N-03` 写入设计）：
  - **`B-01`（`D-02` 第 5 条 & `R-02`）**：将多级 `RelationQuery` 改为与 `RelatedRecord` 一致的扁平 Arena 表达（`NestedRelationQueryNode` + `RelationQuery.sub_nodes : Array[NestedRelationQueryNode]` + `child_indices : Array[Int32]`），彻底消除 `Array[RelationQuery]` 自引用可变循环；在临时副本中注入 `D-02` 全套 14 个查询与水合类型，实测 `check_q03_gates.mjs` `exit=0`（`0` `PERCEUS_MUTABLE_CYCLE`）、负向对照直接 `Array[RelationQuery]` 命中 `PERCEUS_MUTABLE_CYCLE`、`moon check --target native ./src/storage` 对 `types.mbt` `0` 编译错误（证据：`evidence/d1/b01_all_query_hydration_types_probe.log`）。
  - **`B-02`（`D-04` 第 4 条 & `D-06` 第 2 条 & `M-02`）**：(1) 新增 `ComputationSourceMap::build_with_schema` / `Scheduler::new_with_schema`（`Controller::ensure_scheduler` 默认调用），由 `EntityToTableMap` 提取全部四类视图（`FilteredEntity`/`FilteredRelation`/`MergedEntity`/`MergedRelation`，含跨实体与嵌套链）到基础生产者的传递闭包并补齐拓扑边，避免反序声明导致 `route_event(..., rank + 1)` 丢事件，且纳入 `Q03-C2-F3` 反序测试；(2) `Scheduler` 全部 4 条 `ComputationTarget::Property` 路径（`initialize_all`、`read_target_current_value`、`apply_computation_output`、以及 `propagate` Phase A）统一对 `Relation` 目标路由至关系读写更新接口；(3) 在 `Controller`、`ActionWriteContext`、`BusinessTransactionScope` 统一补齐受 `DerivedFieldGuard` 守卫且经 `Scheduler::propagate` 传播的 `update_relation` 事务写入口。
- **上一轮预期核对**：
  - 独立评审 `d0` 指出 2 项真实阻塞问题（`B-01`、`B-02`），均已从根因彻底闭合并附真实实验证据。
- **本轮预期与预计投入**：预期独立评审复核 `diff design-d1` 与 `evidence/d1/b01_all_query_hydration_types_probe.log` 后确认四项评审条件全部满足并给出 `通过`；预计独立评审活动墙钟 3–4 分钟。
- **偏离说明**：无。
- **证据位置**：
  - `docs/axiom-erstorage-views-and-fuzz/evidence/snapshots/design-d1/`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/d1/b01_all_query_hydration_types_probe.log`
  - `docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-review.md`
  - `docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz.md`
- **本轮用量**：无（执行环境未报告 token/费用明细）。
- **活动墙钟**：约 3 分钟。
- **下一步**：重新派发独立评审（进入方式：首次立项的评审）。

---

## [Design Round 1] 独立评审 — 首次立项的评审

- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：`通过`（四项评审条件全部满足；状态头更新为 `status: 实现中`、`next-step: M-01 Step 1.1`；初始验收记录已写入）。
- **上一轮预期核对**：
  - 预期 1（独立评审复核 `diff design-d1` 与 `evidence/d1/b01_all_query_hydration_types_probe.log` 后确认四项评审条件全部满足并给出 `通过`）：**命中**（独立评审已核对 `diff design-d1`、在临时副本中独立注入 `D-02` 全套查询与水合类型复验 `check_q03_gates.mjs` `passedCount=6, failedCount=0, unknownCount=0` 与 `moon check --deny-warn --target native ./src/storage` 零警告通过，并核查 `src/runtime/scheduler.mbt` / `controller.mbt` / `protocol.mbt` 确认 `B-01`、`B-02` 均已彻底闭合）。
  - 预期 2（预计独立评审活动墙钟 3–4 分钟）：**命中**（实测约 3 分钟）。
- **本轮预期与预计投入**：
  - 预期 1（Cycle 1）：`M-01 Step 1.1` 完成后，`Q03-C1-R1` 与 `Q03-C1-R2` 在 `native` 与 `js` 双后端及 SQLite + 真实 PG 均通过（`q03-contract-cells-passing` 由 `0` 升至 `2`，`unknownCount = 0`）。
  - 预期 2（Cycle 1）：`bash scripts/ci.sh` 与 `node docs/axiom-erstorage-views-and-fuzz/reference/check_q03_gates.mjs .` 全绿（`0` 警告、`0` `.mbti` 跨后端分歧、`0` 架构/Perceus 违例、`0` `axiom_test_*` 孤儿库）。
  - 预期 3（Cycle 1）：留下包含完整改动与测试的检查点 Git 提交及 `evidence/cycle-1/` 验证日志。
  - 预计投入：工作者 1 步（约 18–25 分钟）+ 独立验收者 1 圈（约 3–5 分钟）。
- **偏离说明**：无。
- **证据位置**：
  - `docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-review.md`
  - `docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz.md`
  - `docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-acceptance.md`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/d1/b01_all_query_hydration_types_probe.log`
  - 独立评审复验：临时副本注入 `D-02` 全套查询与水合类型跑通 `check_q03_gates.mjs --skip-pg`（`passedCount=6, failedCount=0, unknownCount=0`）与 `moon check --deny-warn --target native ./src/storage`（0 错误 0 警告）；源码核对 `src/runtime/scheduler.mbt`、`src/runtime/controller.mbt`、`src/runtime/protocol.mbt`、`src/core/schema.mbt`。
- **本轮用量**：无（执行环境未报告 token/费用明细）。
- **活动墙钟**：约 3 分钟。
- **下一步**：主 agent 进入「派发一步」，派发工作者执行 `M-01 Step 1.1`（`status: 实现中`）。

---

## [Cycle 1 / M-01 Step 1.1] 主 agent — 派发工作者

- **模型与强度**：Gemini 4 Neon (High)（子 agent：`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：Design Round 1 独立评审结论为 `通过`（`B-01`、`B-02` 均已闭合，`status: 实现中`，`next-step: M-01 Step 1.1`）；核对状态头与验收记录「下一步要达成的结果」一致，现派发新工作者执行 `M-01 Step 1.1`。
- **上一轮预期核对**：Design Round 1 独立评审复核通过，预期命中。
- **本轮预期与预计投入**：按验收记录「下一步要达成的结果」执行 `M-01 Step 1.1`（`driver` `case_sensitive_like` + `get_env`、`storage` 完整关系矩阵、关系附加属性读写/更新、对称防重、嵌套写入/改绑、多跳 `is_target_reliance` 级联删除与 fail-fast 未知字段校验，`Q03-C1-R1..R2`）；预计工作者活动墙钟 18–25 分钟。
- **偏离说明**：无。
- **证据位置**：`docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-acceptance.md`
- **本轮用量**：无。
- **活动墙钟**：< 1 分钟。
- **下一步**：等待工作者完成 `M-01 Step 1.1`、提交检查点并写入「工作者提案」。

---

## [Cycle 1 / M-01 Step 1.1] 工作者 — 驱动前置、关系矩阵、附加属性更新、嵌套写入/改绑与迭代式多跳级联

- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：完成 `M-01 Step 1.1` 全部实现、双库双后端测试与坏真值自查，提交检查点 `3f49a54`，保持 `M-01` 为 `开放` 并交付独立验收者判定。
- **上一轮预期核对**：
  - 预期 1（`Q03-C1-R1`、`Q03-C1-R2` 在 `native`/`js` × SQLite/PG 均通过，`q03-contract-cells-passing` `0 -> 2`，`unknownCount = 0`）：自测通过（`contracts_c1.json`：`Q03-C1-R1` `nativeOk=2, jsOk=2`，`Q03-C1-R2` `nativeOk=2, jsOk=2`，`q03ContractCellsPassing=2`，`unknownCount=0`；待验收者独立判定）。
  - 预期 2（`bash scripts/ci.sh` 与 `check_q03_gates.mjs` 全绿，0 警告、0 `.mbti` 分歧、0 违例、0 孤儿库）：自测通过（`ci.log` `wasm-gc 7/7`、`native 68/68`、`js 68/68`，`gates.json` `passedCount=7, failedCount=0, unknownCount=0, orphanDbsForWorktree=[]`；待验收者独立判定）。
  - 预期 3（检查点 Git 提交及 `evidence/cycle-1/` 日志）：已完成（提交 `3f49a54` 及 `evidence/cycle-1/{ci.log,gates.json,contracts_c1.json,bad_truth_step1_1.log}`）。
- **本轮预期与预计投入**：交付验收者独立复验 `M-01 Step 1.1`（预计验收墙钟 3–5 分钟）；通过后进入 `M-01 Step 1.2`（`Q03-C1-Q1..Q3, P1`）。
- **偏离说明**：无。
- **证据位置**：
  - Git 提交：`3f49a54`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-1/ci.log`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-1/gates.json`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-1/contracts_c1.json`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-1/bad_truth_step1_1.log`
  - `docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-acceptance.md`（「工作者提案」段）
- **本轮用量**：无（执行环境未报告 token/费用明细）。
- **活动墙钟**：约 16 分钟。
- **下一步**：交由主 agent 派发独立验收者执行 Cycle 1 独立验收。

---

## [Cycle 1 / M-01 Step 1.1] 主 agent — 派发独立验收者

- **模型与强度**：Gemini 4 Neon (High)（子 agent：`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：已核对工作者完成检查点提交（`3f49a54`）并填写「工作者提案」（`M-01` 按计划保持 `开放`），现派发 Cycle 1 独立验收者在干净克隆上复验 `M-01 Step 1.1`。
- **上一轮预期核对**：工作者已按步交付并留证，具体结论与进度量待独立验收者判定。
- **本轮预期与预计投入**：独立验收者在干净克隆上复验 `Q03-C1-R1`、`Q03-C1-R2`、`check_q03_gates.mjs`、`scripts/ci.sh` 与对抗性审查；预计验收活动墙钟 3–5 分钟。
- **偏离说明**：无。
- **证据位置**：commit `3f49a54`、`docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-acceptance.md`
- **本轮用量**：无。
- **活动墙钟**：< 1 分钟。
- **下一步**：等待 Cycle 1 独立验收者返回结论。

---

## [Cycle 1 / M-01 Step 1.1] 独立验收者 — 干净克隆复验与对抗性审查

- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：`接受`（`cycle` 推进至 `1/8`，`progress` 追加 `2`（`0, 2`），`M-01` 按计划保持 `开放`，`next-step` 推进至 `M-01 Step 1.2`）。
- **上一轮预期核对**：
  - 预期 1（`Q03-C1-R1`、`Q03-C1-R2` 在 `native`/`js` × SQLite/PG 均通过，`progress` `0 -> 2`，`unknownCount = 0`）：**命中**（干净克隆 `3f49a54` 实测 `Q03-C1-R1` `nativeOk=2, jsOk=2`、`Q03-C1-R2` `nativeOk=2, jsOk=2`、`q03ContractCellsPassing=2`、`unknownCount=0`）。
  - 预期 2（`bash scripts/ci.sh` 与 `check_q03_gates.mjs` 全绿，0 警告、0 `.mbti` 跨后端分歧、0 架构/Perceus 违例、0 孤儿库）：**命中**（干净克隆 `3f49a54` 实测 `ci.sh` exit 0：`wasm-gc 7/7`、`native 68/68`、`js 68/68`，`moon info` vs `moon info --target js` 零分歧；`check_q03_gates.mjs` `passedCount=7, failedCount=0, unknownCount=0, orphanDbsForWorktree=[], totalAxiomTestDbs=0`）。
  - 预期 3（检查点 Git 提交及 `evidence/cycle-1/` 验证日志）：**命中**（提交 `3f49a54`；`evidence/cycle-1/{ci.log,gates.json,contracts_c1.json,bad_truth_step1_1.log}` 完整，坏真值双后端精准变红）。
  - 投入核对：工作者预计 18–25 分钟、实测约 16 分钟且主要预期全命中；验收预计 3–5 分钟、实测约 4.5 分钟（命中）。
- **本轮预期与预计投入（Cycle 2 / `M-01 Step 1.2`）**：
  - 预期 1：`check_q03_contracts.mjs . --contract 1` 退出码 `0`，`Q03-C1-R1, R2, Q1, Q2, Q3, P1` 全部 `6/6` 在 `native`/`js` × SQLite/PG 等量通过（`progress` 由 `2` 升至 `6`，`unknownCount = 0`）。
  - 预期 2：`bash scripts/ci.sh`、`check_q03_gates.mjs` 与 `moon info --target native/js` 全绿（`0` 警告、`0` `.mbti` 分歧、`0` Perceus/架构违例、`0` `axiom_test_*` 孤儿库）。
  - 预期 3：留存 `evidence/cycle-2/bad_truth_controls.log`（真实坏真值注入双后端变红、还原后全绿）、检查点 Git 提交，且 `M-01` 标为 `待审`。
  - 预计投入：工作者 1 步（约 20–28 分钟）+ 独立验收者 1 圈（约 4–6 分钟）。
- **偏离说明**：无。
- **证据位置**：
  - 干净克隆复验提交：`3f49a54`（`/tmp/axiom-accept-c1`，复验后已清理）
  - 独立对抗性探针：4 项额外边界测试（`1:1` InlineFK 目标侧嵌套创建与改绑、自对称 `ManyToMany` 自环防重/水合去重/删除、`1:n` JoinTable 附加属性 + `is_target_reliance` 级联删除、空 `patch` + 非法 `MatchExp` 调 `update_relation` fail-fast）在 SQLite + PG × `native` + `js` 全部 `16/16` 通过，且 `psql` 核实 `axiom_test_%` 为 `0`
  - `docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-acceptance.md`
  - `docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz.md`（状态头 `cycle: 1/8`、`progress: 0, 2`、`next-step: M-01 Step 1.2`）
- **本轮用量**：无（执行环境未报告 token/费用明细）。
- **活动墙钟**：约 4.5 分钟。
- **下一步**：主 agent 派发新工作者执行 `M-01 Step 1.2`（`Q03-C1-Q1..Q3, P1`，完成后标 `M-01` `待审`）。

---

## [Cycle 2 / M-01 Step 1.2] 主 agent — 派发工作者

- **模型与强度**：Gemini 4 Neon (High)（子 agent：`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：Cycle 1（`M-01 Step 1.1`）独立验收结论为 `接受`（`cycle: 1/8`，`progress: 0, 2`，零缺陷、16/16 额外对抗探针通过）；核对状态头与验收记录「下一步要达成的结果」一致，现派发新工作者执行 `M-01 Step 1.2`。
- **上一轮预期核对**：Cycle 1 全部 3 条预期命中。
- **本轮预期与预计投入**：按验收记录「下一步要达成的结果」执行 `M-01 Step 1.2`（完整 `MatchExp` Kleene 三值 `NULL` 逻辑、多跳点路径与嵌套 `RelationMatch`/`RelationLinkMatch`、多级 Perceus 无环 Arena `AttributeQuery` + `Modifier`、per-instance `PropertyTypeRegistry`，达成 `Q03-C1-Q1..Q3, P1` 并标 `M-01` 为 `待审`）；预计工作者活动墙钟 20–28 分钟。
- **偏离说明**：无。
- **证据位置**：`docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-acceptance.md`
- **本轮用量**：无。
- **活动墙钟**：< 1 分钟。
- **下一步**：等待工作者完成 `M-01 Step 1.2`、提交检查点、标 `M-01` 为 `待审` 并写入「工作者提案」。

---

## [Cycle 2 / M-01 Step 1.2] 工作者 — 完整 MatchExp 三值 NULL、多跳查询、Arena AttributeQuery/Modifier 与自定义 PropertyTypeRegistry

- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：完成 `M-01 Step 1.2` 全部实现、SQLite + 真实 PG × `native` + `js` 契约验证与 3 项真实坏真值注入自查，提交检查点 `4e8a5d2`，将设计文档中 `M-01` 标为 `待审` 并交付独立验收者判定。
- **上一轮预期核对**：
  - 预期 1（`check_q03_contracts.mjs . --contract 1` 退出码 `0`，`Q03-C1-R1, R2, Q1, Q2, Q3, P1` `6/6` 双库双后端等量通过，`progress` `2 -> 6`，`unknownCount=0`）：自测通过（`contracts_c1.json`：`6/6`，全部 `nativeOk=2, jsOk=2`，`q03ContractCellsPassing=6`，`unknownCount=0`；待验收者独立判定）。
  - 预期 2（`bash scripts/ci.sh`、`check_q03_gates.mjs` 与 `moon info --target native/js` 全绿，0 警告、0 `.mbti` 分歧、0 Perceus/架构违例、0 孤儿库）：自测通过（`ci.log` `wasm-gc 7/7`、`native 76/76`、`js 76/76`，`gates.json` `passedCount=7, failedCount=0, unknownCount=0, orphanDbsForWorktree=[], totalAxiomTestDbs=0`；待验收者独立判定）。
  - 预期 3（`evidence/cycle-2/bad_truth_controls.log`、检查点提交且 `M-01` 标为 `待审`）：已完成（提交 `4e8a5d2`；3 项生产代码坏真值探针 `P1_3VL_IN_NULL_REGRESSION`、`P2_R2_RELIANCE_CASCADE_DISABLED`、`P3_P1_CUSTOM_MATCH_ALLOW_UNREGISTERED` 双后端均精准变红、还原后 `6/6` 全绿；`M-01` 已标 `待审`）。
- **本轮预期与预计投入**：交付独立验收者在干净克隆上执行 `M-01` 完整里程碑复验（预计验收墙钟 4–6 分钟）；通过后退休 `R-04` 并进入 `M-02 Step 2.1`（`Q03-C2-F1..F3`）。
- **偏离说明**：无。
- **证据位置**：
  - Git 提交：`4e8a5d2`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-2/ci.log`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-2/gates.json`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-2/contracts_c1.json`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-2/bad_truth_controls.log`
  - `docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-acceptance.md`（「工作者提案」段）
- **本轮用量**：无（执行环境未报告 token/费用明细）。
- **活动墙钟**：约 19 分钟。
- **下一步**：交由主 agent 派发独立验收者执行 Cycle 2（`M-01` `待审`）独立验收。

---

## [Cycle 2 / M-01 Step 1.2] 主 agent — 派发独立验收者

- **模型与强度**：Gemini 4 Neon (High)（子 agent：`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：已核对工作者完成检查点提交（`4e8a5d2`）、填写「工作者提案」并将 `M-01` 标为 `待审`，现派发 Cycle 2 独立验收者在干净克隆上执行 `M-01` 全量待审复验。
- **上一轮预期核对**：工作者已按步交付并留证，具体结论、`M-01` 完成态及 `R-04` 退休待独立验收者判定。
- **本轮预期与预计投入**：独立验收者在干净克隆上复验 `check_q03_contracts.mjs --contract 1`（`6/6`）、`check_q03_gates.mjs`、`scripts/ci.sh`、`.mbti` 跨后端零分歧、坏真值对照及对抗性审查；预计验收活动墙钟 4–6 分钟。
- **偏离说明**：无。
- **证据位置**：commit `4e8a5d2`、`docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-acceptance.md`
- **本轮用量**：无。
- **活动墙钟**：< 1 分钟。
- **下一步**：等待 Cycle 2 独立验收者返回结论。

---

## [Cycle 2 / M-01 Step 1.2] 独立验收者 — M-01 待审完整复验与对抗性审查

- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：`接受`（`M-01` 标为 `已完成`，`milestones` 更新为 `1/3`，风险 `R-04` 标为 `已退休`，`risks` 更新为 `4/6`，`cycle` 推进至 `2/8`，`progress` 追加 `6`（`0, 2, 6`），`current-milestone` 切换至 `M-02`，`next-step` 推进至 `M-02 Step 2.1`）。
- **上一轮预期核对**：
  - 预期 1（`check_q03_contracts.mjs . --contract 1` 退出码 `0`，`Q03-C1-R1, R2, Q1, Q2, Q3, P1` `6/6` 在 `native`/`js` × SQLite/PG 等量通过，`progress` `2 -> 6`，`unknownCount = 0`）：**命中**（干净克隆 `4e8a5d2` 实测 `6/6`，全部 `nativeOk=2, jsOk=2`，`q03ContractCellsPassing=6`，`unknownCount=0`，`gatesExit=0`）。
  - 预期 2（`bash scripts/ci.sh`、`check_q03_gates.mjs` 与 `moon info --target native/js` 全绿，0 警告、0 `.mbti` 分歧、0 Perceus/架构违例、0 孤儿库）：**命中**（干净克隆 `4e8a5d2` 实测 `ci.sh` exit 0：`wasm-gc 7/7`、`native 76/76`、`js 76/76`；`moon info --target native` vs `moon info --target js` 零差异；`check_q03_gates.mjs` `passedCount=7, failedCount=0, unknownCount=0, orphanDbsForWorktree=[], totalAxiomTestDbs=0`）。
  - 预期 3（`evidence/cycle-2/bad_truth_controls.log`、检查点 Git 提交且 `M-01` 标为 `待审`）：**命中**（提交 `4e8a5d2`；3 项生产代码坏真值双后端精准变红、还原后 `6/6` 全绿；`M-01` 已标 `待审`）。
  - 投入与估算核对：工作者预计 20–28 分钟、实测约 19 分钟且主要预期全命中；验收预计 4–6 分钟、实测约 9 分钟（因额外执行 4 组双库双后端对抗性探针与独立坏真值注入）；`M-01` 2 圈完成（预计 2–3 圈），`C = 8` 估算保持可信。
- **本轮预期与预计投入（Cycle 3 / `M-02 Step 2.1`）**：
  - 预期 1：`Q03-C2-F1`、`Q03-C2-F2`、`Q03-C2-F3` 在 `native`/`js` × SQLite/PG 等量通过（`progress` 由 `6` 升至 `9`，`unknownCount = 0`），且 `Q03-C1-R1..P1` 保持 `6/6` 零退化。
  - 预期 2：`bash scripts/ci.sh`、`check_q03_gates.mjs`、`src/core` `wasm-gc` 与 `moon info --target native/js` 全绿（`0` 警告、`0` `.mbti` 分歧、`0` Perceus/架构违例、`0` `axiom_test_*` 孤儿库）。
  - 预期 3：留下检查点 Git 提交、`evidence/cycle-3/` 实测证据及「工作者提案」，`M-02` 保持 `开放`。
  - 预计投入：工作者 1 步（约 20–28 分钟）+ 独立验收者 1 圈（约 4–6 分钟）。
- **偏离说明**：无。
- **证据位置**：
  - 干净克隆复验提交：`4e8a5d2`（`/tmp/axiom-accept-c2`，复验后已清理）
  - 独立对抗性探针：4 组额外边界测试（Probe A 混合 `JoinTable` + 反向 `1:1` 2 跳 3VL 与 `Bool` 3VL、Probe B 多跳双侧多参数 `RelationLinkMatch` + 混合 `x:1->x:n` 点路径 + 对称自环、Probe C 0 行校验 + 纯 `offset` + 共享 L1 多父级 Arena 隔离无 `"id"` 泄漏 + 对称 `UNION ALL` 点路径 `OrderBy`、Probe D 空类型名拦截 + `create_with_relations` 嵌套自定义属性 + 自定义列 3VL）在 SQLite + PG × `native` + `js` 全部 `16/16` 通过
  - 独立坏真值注入：破坏 `NotIn([], ...)` 立即触发 `check_q03_contracts.mjs --contract 1` exit 1（`Q03-C1-Q1` `NATIVE_FAILED(2)`, `JS_FAILED(2)`），还原后 `check_q03_gates.mjs` `7/7` 且 `totalAxiomTestDbs=0`
  - `docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-acceptance.md`
  - `docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz.md`（状态头 `cycle: 2/8`、`milestones: 1/3`、`risks: 4/6`、`current-milestone: M-02`、`progress: 0, 2, 6`）
- **本轮用量**：无（执行环境未报告 token/费用明细）。
- **活动墙钟**：约 9 分钟。
- **下一步**：主 agent 派发新工作者执行 `M-02 Step 2.1`（`FilteredEntity` / `FilteredRelation` 与下游 `Computation` 视图拓扑级联，`Q03-C2-F1..F3`）。

---

## [Cycle 3 / M-02 Step 2.1] 主 agent — 派发工作者

- **模型与强度**：Gemini 4 Neon (High)（子 agent：`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：Cycle 2（`M-01 Step 1.2`）独立验收结论为 `接受`（`M-01` 标为 `已完成`，`R-04` 标为 `已退休`，`milestones: 1/3`，`risks: 4/6`，`cycle: 2/8`，`progress: 0, 2, 6`）；核对状态头与验收记录「下一步要达成的结果」一致，现派发新工作者执行 `M-02 Step 2.1`。
- **上一轮预期核对**：Cycle 2 全部 3 条预期及 `M-01` 估算核对点均命中。
- **本轮预期与预计投入**：按验收记录「下一步要达成的结果」执行 `M-02 Step 2.1`（`FilteredEntity`/`FilteredRelation` 无状态谓词重写、双快照成员差分与同批次账本去重、跨实体与多级嵌套视图、`ComputationSourceMap::build_with_schema` 视图拓扑边与 `Controller`/`Scheduler`/`CountHandle` 级联收敛，`Q03-C2-F1..F3`）；预计工作者活动墙钟 20–28 分钟。
- **偏离说明**：无。
- **证据位置**：`docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-acceptance.md`
- **本轮用量**：无。
- **活动墙钟**：< 1 分钟。
- **下一步**：等待工作者完成 `M-02 Step 2.1`、提交检查点并写入「工作者提案」。

---

## [Cycle 3 / M-02 Step 2.1] 工作者 — FilteredEntity/FilteredRelation 无状态视图差分引擎与视图拓扑级联

- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：完成 `M-02 Step 2.1` 全部实现、SQLite + 真实 PG × `native` + `js` 契约验证与 2 项真实生产坏真值自查，提交检查点 `a3b6e59`，保持 `M-02` 为 `开放` 并交付独立验收者判定。
- **上一轮预期核对**：
  - 预期 1（`Q03-C2-F1`、`Q03-C2-F2`、`Q03-C2-F3` 在 `native`/`js` × SQLite/PG 等量通过，`progress` `6 -> 9`，`unknownCount = 0`，且 `Q03-C1-R1..P1` 保持 `6/6`）：自测通过（`contracts_c2.json`：`Q03-C2-F1/F2/F3` 均 `nativeOk=2, jsOk=2`，`q03ContractCellsPassing=9`，`unknownCount=0`，`gatesExit=0`；`contracts_c1.json`：`6/6` exit 0；待验收者独立判定）。
  - 预期 2（`bash scripts/ci.sh`、`check_q03_gates.mjs`、`src/core` `wasm-gc` 与 `moon info --target native/js` 全绿，0 警告、0 `.mbti` 分歧、0 Perceus/架构违例、0 孤儿库）：自测通过（`ci.log` exit 0：`wasm-gc 8/8`、`native 83/83`、`js 83/83`；`moon info --target native` vs `js` 零差异；`gates.json` `passedCount=7, failedCount=0, unknownCount=0, orphanDbsForWorktree=[], totalAxiomTestDbs=0`；待验收者独立判定）。
  - 预期 3（检查点 Git 提交、`evidence/cycle-3/` 实测证据及「工作者提案」，`M-02` 保持 `开放`）：已完成（提交 `a3b6e59`；`evidence/cycle-3/{ci.log,gates.json,contracts_c1.json,contracts_c2.json,bad_truth_self_check.log}` 齐全；`M-02` 保持 `开放`）。
- **本轮预期与预计投入**：交付独立验收者在干净克隆上复验 `M-02 Step 2.1`（预计验收墙钟 4–6 分钟）；通过后进入 `M-02 Step 2.2`（`Q03-C2-M1, M2, D1`）。
- **偏离说明**：实现中定位并修复了一处跨方言位置参数顺序缺陷（`sql_compiler.mbt` 的 `RelationMatch`/`RelationLinkMatch` 及 `er_storage.mbt` 的 `fetch_relation_batch` 在 SQLite 位置占位符 `?` 下要求子句编译顺序与最终 SQL 文本严格一致），已在全编译路径统一对齐并通过双库双后端验证。
- **证据位置**：
  - Git 提交：`a3b6e59`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-3/ci.log`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-3/gates.json`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-3/contracts_c1.json`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-3/contracts_c2.json`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-3/bad_truth_self_check.log`
  - `docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-acceptance.md`（「工作者提案」段）
- **本轮用量**：无（执行环境未报告 token/费用明细）。
- **活动墙钟**：约 26 分钟。
- **下一步**：交由主 agent 派发独立验收者执行 Cycle 3 独立验收。

---

## [Cycle 3 / M-02 Step 2.1] 主 agent — 派发独立验收者

- **模型与强度**：Gemini 4 Neon (High)（子 agent：`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：已核对工作者完成检查点提交（`a3b6e59`）并填写「工作者提案」（`M-02` 按计划保持 `开放`），现派发 Cycle 3 独立验收者在干净克隆上复验 `M-02 Step 2.1`。
- **上一轮预期核对**：工作者已按步交付并留证，具体结论与进度量待独立验收者判定。
- **本轮预期与预计投入**：独立验收者在干净克隆上复验 `Q03-C2-F1..F3`、`Q03-C1-R1..P1` 无退化、`check_q03_gates.mjs`、`scripts/ci.sh`、`.mbti` 跨后端零分歧及对抗性审查；预计验收活动墙钟 4–6 分钟。
- **偏离说明**：无。
- **证据位置**：commit `a3b6e59`、`docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-acceptance.md`
- **本轮用量**：无。
- **活动墙钟**：< 1 分钟。
- **下一步**：等待 Cycle 3 独立验收者返回结论。

---

## [Cycle 3 / M-02 Step 2.1] 独立验收者 — 干净克隆复验与对抗性审查

- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：**`不接受`**（`cycle` 推进至 `3/8`，`progress` 追加实测值 `9`（`0, 2, 6, 9`），`M-02` 保持 `开放`，`next-step` 仍指向 `M-02 Step 2.1` 以闭合 4 项阻塞实现缺陷 `DEF-C3-01..04` 及 `跨边界丢字段 · src/storage` 结构性加固）。
- **上一轮预期核对**：
  - 预期 1（`Q03-C2-F1`、`Q03-C2-F2`、`Q03-C2-F3` 在 `native`/`js` × SQLite/PG 等量通过，`progress` `6 -> 9`，`unknownCount = 0`，且 `Q03-C1-R1..P1` 保持 `6/6`）：**契约测试命中，但核心能力对抗审查发现 4 项阻塞实现缺陷**（干净克隆 `a3b6e59` 实测 `contracts --contract 1` `6/6`、`--contract 2` `F1/F2/F3` 均 `nativeOk=2, jsOk=2`、`q03ContractCellsPassing=9`、`unknownCount=0`，但独立对抗探针 `PROBE-1/2/3/5` 在 SQLite/PG 双后端暴露 4 项阻塞缺陷）。
  - 预期 2（`bash scripts/ci.sh`、`check_q03_gates.mjs`、`src/core` `wasm-gc` 与 `moon info --target native/js` 全绿）：**命中**（干净克隆 `a3b6e59` 实测 `ci.sh` exit 0：`wasm-gc 8/8`、`native 83/83`、`js 83/83`；`moon info --target native` vs `js` 零差异；`check_q03_gates.mjs` `passedCount=7, failedCount=0, unknownCount=0, orphanDbsForWorktree=[], totalAxiomTestDbs=0`）。
  - 预期 3（检查点 Git 提交、`evidence/cycle-3/` 实测证据及「工作者提案」，`M-02` 保持 `开放`）：**命中**（提交 `a3b6e59`，证据文件齐备，`M-02` 保持 `开放`）。
  - 偏离核对：工作者在 `retro.md` 记录“定位并修复了一处跨方言位置参数顺序缺陷（`sql_compiler.mbt` / `er_storage.mbt`）”，复查发现同类问题仍残留于 `src/storage/relation_writes.mbt:215-260`（`DEF-C3-01`）与 `src/storage/sql_compiler.mbt:1152/1198`（`DEF-C3-02`），同机制（`跨边界丢字段 · src/storage`）复现并判定为结构性缺陷。
  - 投入核对：工作者预计 20–28 分钟、实测约 26 分钟；验收预计 4–6 分钟、实测约 10 分钟（因开展全量 SQL 编译点普查并编写执行 5 组 SQLite+PG × `native`+`js` 对抗探针）。
- **本轮预期与预计投入（Cycle 4 / 续做 `M-02 Step 2.1`）**：
  - 预期 1：干净克隆上覆盖 `DEF-C3-01..04` 的全部对抗性场景（`PROBE-1/2/3/5` 及同族变体）在 SQLite + 真实 PG × `native` + `js` `100%` 通过，且 `跨边界丢字段 · src/storage` 结构性加固落地。
  - 预期 2：`check_q03_contracts.mjs . --contract 1`（`6/6`）与 `--contract 2`（`F1..F3` 均 `nativeOk == jsOk >= 2`，`q03ContractCellsPassing = 9`，`unknownCount = 0`）、`bash scripts/ci.sh`、`check_q03_gates.mjs` 及 `moon info --target native/js` 全绿（`0` 警告、`0` `.mbti` 分歧、`0` 违例、`0` `axiom_test_*` 孤儿库）。
  - 预期 3：留下修复后的检查点 Git 提交、`evidence/cycle-4/` 实测证据及「工作者提案」，`M-02` 保持 `开放`。
  - 预计投入：续用工作者修复 1 步（预计活动墙钟 12–18 分钟）+ 独立验收者 1 圈（预计 4–5 分钟）。
- **偏离说明**：无。
- **证据位置**：
  - 干净克隆复验提交：`a3b6e59`（`/tmp/axiom-accept-c3`，复验后已清理，`psql` 确认 `axiom_test_%` 为 `0`）
  - 独立对抗性探针复现：`PROBE-1`（SQLite `StorageError.RecordNotFound`）、`PROBE-2`（SQLite & PG `0 != 1`）、`PROBE-3`（SQLite & PG `Some(Int(1)) != Some(Int(0))`）、`PROBE-5`（SQLite & PG `StorageError.Driver`）均在 `native` & `js` 稳定复现；`PROBE-4`（对称/嵌套 `FilteredRelation`）`4/4` 通过
  - `docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-acceptance.md`（含 `DEF-C3-01..04` 完整缺陷卡片、结构性修改判定与「下一步要达成的结果」）
  - `docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz.md`（状态头 `cycle: 3/8`、`progress: 0, 2, 6, 9`、`next-step: M-02 Step 2.1`）
- **本轮用量**：无（执行环境未报告 token/费用明细）。
- **活动墙钟**：约 10 分钟。
- **下一步**：主 agent 续用同一步工作者，按验收记录「未闭合缺陷」与「下一步要达成的结果」闭合 `DEF-C3-01..04` 及结构性加固后重新交付 Cycle 4 独立验收。

---

## [Cycle 4 / M-02 Step 2.1（第 1 次续用）] 主 agent — 续用工作者

- **模型与强度**：Gemini 4 Neon (High)（续用同一步工作者 `7cf95c1a-ae36-4605-9d66-9f25ccab1585`）
- **结论**：Cycle 3 独立验收结论为 `不接受`（检出 4 项阻塞实现缺陷 `DEF-C3-01..04` 并触发 `跨边界丢字段 · src/storage` 结构性修改条件，`cycle: 3/8`，`next-step` 保持 `M-02 Step 2.1`）。按协议续用同一工作者（第 1 次续用），转述验收记录「下一步要达成的结果」与「未闭合缺陷」。
- **上一轮预期核对**：Cycle 3 契约表面通过但独立对抗审查检出 4 项阻塞缺陷，遵照验收者结论不放行。
- **本轮预期与预计投入**：续用工作者闭合 `DEF-C3-01..04` 及参数顺序/无泄漏结构性加固、补齐双库双后端回归并留存 `evidence/cycle-4/` 与检查点提交；预计工作者活动墙钟 12–18 分钟。
- **偏离说明**：无。
- **证据位置**：`docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-acceptance.md`
- **本轮用量**：无。
- **活动墙钟**：< 1 分钟。
- **下一步**：等待续用工作者完成修复、提交检查点并填写「工作者提案」。

---

## [Cycle 4 / M-02 Step 2.1（第 1 次续用）] 工作者 — 闭合 DEF-C3-01..04 与 SQL 参数顺序/无泄漏结构性加固

- **模型与强度**：Gemini 4 Neon (High)（续用同一步工作者 `7cf95c1a-ae36-4605-9d66-9f25ccab1585`）
- **结论**：闭合全部 4 项阻塞缺陷（`DEF-C3-01..04`）并完成 `跨边界丢字段 · src/storage` 结构性加固，提交检查点 `6cf860f`，保持 `M-02` 为 `开放` 并交付独立验收者判定。
- **上一轮预期核对**：
  - 预期 1（覆盖 `DEF-C3-01..04` 的对抗性场景在 SQLite + 真实 PG × `native` + `js` `100%` 通过且结构性加固落地）：自测通过（新增 `validate_compiled_sql` 在 SQLite 校验 `?` 精确计数、在 PostgreSQL 校验 `$1..$N` 严格递增顺序与计数，经 `bad_truth_cycle4.log` 实证倒置参数顺序时 PG 与 SQLite 均即时失败；`DEF-C3-01/02/03/04` 双库双后端回归全部通过；待验收者独立判定）。
  - 预期 2（`contracts --contract 1` `6/6`、`--contract 2` `F1..F3` `3/6` `q03ContractCellsPassing=9` `unknownCount=0`、`ci.sh`、`gates.mjs` 与 `moon info --target native/js` 全绿）：自测通过（`ci.log` exit 0：`wasm-gc 8/8`、`native 87/87`、`js 87/87`；`contracts_c2.json` `F1 2/2, F2 4/4, F3 4/4`，`q03ContractCellsPassing=9`；`gates.json` `7/7, totalAxiomTestDbs=0`；`.mbti` 零变更零分歧；待验收者独立判定）。
  - 预期 3（检查点 Git 提交、`evidence/cycle-4/` 实测证据及「工作者提案」，`M-02` 保持 `开放`）：已完成（提交 `6cf860f`，证据齐全，`M-02` 保持 `开放`）。
- **本轮预期与预计投入**：交付独立验收者在干净克隆上复跑 `PROBE-1/2/3/5` 及同族变体并完成 Cycle 4 独立验收（预计验收墙钟 4–5 分钟）；接受后进入 `M-02 Step 2.2`（`Q03-C2-M1, M2, D1`）。
- **偏离说明**：无（本次按结构性修改要求用统一 `validate_compiled_sql` + `checked_query_tx` / `checked_run_query` 消除了 PG 编号占位符对位置顺序错误的掩护，并在 `table_map.mbt` / `filtered_views.mbt` / `count.mbt` 从状态模型根因闭合了组合视图与 `CountHandle` 全基数维度缺口）。
- **证据位置**：
  - Git 提交：`6cf860f`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-4/ci.log`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-4/gates.json`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-4/contracts_c1.json`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-4/contracts_c2.json`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-4/bad_truth_cycle4.log`
  - `docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-acceptance.md`（「工作者提案」段）
- **本轮用量**：无（执行环境未报告 token/费用明细）。
- **活动墙钟**：约 11 分钟。
- **下一步**：交由主 agent 派发独立验收者执行 Cycle 4 独立验收。

---

## [Cycle 4 / M-02 Step 2.1] 主 agent — 派发独立验收者

- **模型与强度**：Gemini 4 Neon (High)（子 agent：`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：已核对续用工作者完成 `DEF-C3-01..04` 修复与 `validate_compiled_sql` 结构性加固、提交检查点（`6cf860f`）并填写「工作者提案」（`M-02` 按计划保持 `开放`），现派发 Cycle 4 独立验收者在干净克隆上复验。
- **上一轮预期核对**：续用工作者已按步交付并留证，全部 4 项阻塞缺陷是否闭合与结构性修改是否达标待独立验收者判定。
- **本轮预期与预计投入**：独立验收者在干净克隆上复跑 `PROBE-1/2/3/5` 及同族变体、验证 `validate_compiled_sql` 结构性修改、`check_q03_contracts.mjs --contract 1/2`、`check_q03_gates.mjs` 与 `scripts/ci.sh`；预计验收活动墙钟 4–5 分钟。
- **偏离说明**：无。
- **证据位置**：commit `6cf860f`、`docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-acceptance.md`
- **本轮用量**：无。
- **活动墙钟**：< 1 分钟。
- **下一步**：等待 Cycle 4 独立验收者返回结论。

---

## [Cycle 4 / M-02 Step 2.1] 独立验收者 — 干净克隆复验、第二条路径结构性验证与对抗性审查

- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：**`接受`**（`cycle` 推进至 `4/8`，`progress` 追加实测值 `9`（`0, 2, 6, 9, 9`），`DEF-C3-01..04` 全部闭合且 `跨边界丢字段 · src/storage` 结构性加固达标，`M-02` 按计划保持 `开放`，`next-step` 推进至 `M-02 Step 2.2`）。
- **上一轮预期核对**：
  - 预期 1（干净克隆上覆盖 `DEF-C3-01..04` 的全部对抗性场景在 SQLite + 真实 PG × `native` + `js` `100%` 通过且 `跨边界丢字段 · src/storage` 结构性加固落地）：**命中**（干净克隆 `6cf860f` 实测独立对抗探针 `C4_ADV_123` 与 `C4_ADV_4` 在 SQLite + 真实 PG × `native` + `js` 全部 `8/8` 通过，覆盖单级/两级嵌套 `FilteredRelation` 更新与非成员保护、`find_relations(source_id=...)`、空 `In([])`/`NotIn([])` 经 `x:1` 视图点路径与 `ToManyChain` 组合、`BusyUser -> OpenMembership -> Project` 与 3 层深度组合 `GoldTeamUser -> UserActiveTeam -> ActiveTeam -> Dept.budget` 双向 `enter`/`leave` 精确事件、以及 `CountHandle` 全基数 `InlineFkHost(n:1 & 1:1)`、`JoinTableLink(n:n)`、`InlineForeignKey` 上 `FilteredRelation` 与 `BusinessTransactionScope`/`Controller` `update_relation` + `DerivedFieldGuard`；第二条路径结构性变红实验在 `er_storage.mbt` `find_relations_with_query_fn` 故意倒置 `where_sql` 与 `rv_sql` 顺序时，`validate_compiled_sql` 在 PG 立即抛 `StorageError.InvalidQuery` 且 SQLite 精准失败，还原后 `8/8` 全绿）。
  - 预期 2（`check_q03_contracts.mjs . --contract 1` `6/6`、`--contract 2` `F1..F3` `3/6` 整体 `q03ContractCellsPassing = 9` `unknownCount = 0`、`bash scripts/ci.sh`、`check_q03_gates.mjs` 及 `moon info --target native/js` 全绿）：**命中**（干净克隆 `6cf860f` 实测 `ci.sh` exit 0：`wasm-gc 8/8`、`native 87/87`、`js 87/87`；`moon info --target native` vs `js` 零差异；`check_q03_gates.mjs` `passedCount=7, failedCount=0, unknownCount=0, orphanDbsForWorktree=[], totalAxiomTestDbs=0`；`contracts --contract 1` `6/6` exit 0；`contracts --contract 2` `F1 2/2, F2 4/4, F3 4/4, q03ContractCellsPassing=9, unknownCount=0`）。
  - 预期 3（留下修复后的检查点 Git 提交、`evidence/cycle-4/` 实测证据及「工作者提案」，`M-02` 保持 `开放`）：**命中**（提交 `6cf860f`；证据文件齐备；`M-02` 保持 `开放`）。
  - 投入核对：续用工作者预计 12–18 分钟、实测约 11 分钟且主要预期全命中；独立验收者预计 4–5 分钟、实测约 9.5 分钟（因编写执行 8 组双库双后端对抗探针与第二条路径结构性变红实验）。
- **本轮预期与预计投入（Cycle 5 / `M-02 Step 2.2` 待审验收）**：
  - 预期 1：`check_q03_contracts.mjs . --contract 2` 退出码 `0`（`Q03-C2-F1, F2, F3, M1, M2, D1` `6/6`，均 `nativeOk == jsOk >= 2`，`unknownCount = 0`）且 `--contract 1` 保持 `6/6` 退出码 `0`（整体 `q03ContractCellsPassing = 12`）。
  - 预期 2：`bash scripts/ci.sh`、`check_q03_gates.mjs .`、`moon check/test --target wasm-gc ./src/core` 及 `moon info --target native/js` 在干净克隆上全部退出码 `0`（`0` 警告、`0` `.mbti` 分歧、`0` 架构/Perceus 违例、`0` `axiom_test_*` 孤儿库）。
  - 预期 3：留存 `evidence/cycle-5/bad_truth_controls.log`（双后端精准变红、还原后全绿）、检查点 Git 提交与「工作者提案」，且 `M-02` 标为 `待审`，独立对抗探针零阻塞缺陷。
  - 预计投入：工作者 1 步（预计活动墙钟 22–30 分钟）+ 独立验收者 1 圈完整里程碑复验（预计 6–9 分钟）。
- **偏离说明**：无。
- **证据位置**：
  - 干净克隆复验提交：`6cf860f`（`/tmp/axiom-accept-c4`，复验后已清理，`psql` 确认 `axiom_test_%` 为 `0`）
  - 独立对抗探针：`C4_ADV_123` + `C4_ADV_4` 在 SQLite + 真实 PG × `native` + `js` 全部 `8/8` 通过
  - 结构性修改第二条路径变红实证：`src/storage/er_storage.mbt` `find_relations_with_query_fn` 倒置子句顺序触发 SQLite `0 != 1` 与 PostgreSQL `StorageError.InvalidQuery`（`native` & `js`），还原后 `8/8` 全绿
  - `docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-acceptance.md`
  - `docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz.md`（状态头 `cycle: 4/8`、`progress: 0, 2, 6, 9, 9`、`next-step: M-02 Step 2.2`）
- **本轮用量**：无（执行环境未报告 token/费用明细）。
- **活动墙钟**：约 9.5 分钟。
- **下一步**：主 agent 派发新工作者执行 `M-02 Step 2.2`（`MergedEntity` / `MergedRelation` STI 编译与 4 类写路径回归 `Q03-C2-M1..M2` + 下游 `Q-04`/`Q-05`/`Q-06` 冻结接口 `Q03-C2-D1` + `M-02` 坏真值对照，完成后标 `M-02` 为 `待审`）。

---

## [Cycle 5 / M-02 Step 2.2] 主 agent — 派发工作者

- **模型与强度**：Gemini 4 Neon (High)（子 agent：`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：Cycle 4（`M-02 Step 2.1` 续用）独立验收结论为 `接受`（`DEF-C3-01..04` 全部闭合，`跨边界丢字段 · src/storage` 结构性加固经第二条路径变红验证达标，`cycle: 4/8`，`progress: 0, 2, 6, 9, 9`）；核对状态头与验收记录「下一步要达成的结果」一致，现派发新工作者执行 `M-02 Step 2.2`。
- **上一轮预期核对**：Cycle 4 全部 3 条预期及结构性修改验收均命中。
- **本轮预期与预计投入**：按验收记录「下一步要达成的结果」执行 `M-02 Step 2.2`（`MergedEntity` / `MergedRelation` STI 编译与 4 类写路径回归 `Q03-C2-M1..M2`、下游 `Q-04`/`Q-05`/`Q-06` 公共扩展接口完备冻结 `Q03-C2-D1` 与 `M-02` 坏真值对照，推进 `progress 9 -> 12` 并标 `M-02` 为 `待审`）；预计工作者活动墙钟 22–30 分钟。
- **偏离说明**：无。
- **证据位置**：`docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-acceptance.md`
- **本轮用量**：无。
- **活动墙钟**：< 1 分钟。
- **下一步**：等待工作者完成 `M-02 Step 2.2`、提交检查点、标 `M-02` 为 `待审` 并填写「工作者提案」。

---

## [Cycle 5 / M-02 Step 2.2] 工作者 — MergedEntity/MergedRelation STI、4 类写路径回归、下游冻结接口与坏真值对照

- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：完成 `M-02 Step 2.2` 全部实现、双库双后端测试、对抗性自查修复与 3 组真实坏真值对照，提交检查点 `485e876`，已将 `M-02` 里程碑表状态标为 `待审` 并写入「工作者提案」。
- **上一轮预期核对**：
  - 预期 1（`check_q03_contracts.mjs . --contract 2` `6/6` exit 0 且 `--contract 1` `6/6` exit 0，整体 `q03ContractCellsPassing = 12`、`unknownCount = 0`）：**命中**（实测 `--contract 2` `6/6`：`F1 2/2, F2 4/4, F3 4/4, M1 4/4, M2 4/4, D1 2/2`；`--contract 1` `6/6`；`native 99/99`、`js 99/99`；`q03ContractCellsPassing = 12/18`、`unknownCount = 0`）。
  - 预期 2（`bash scripts/ci.sh`、`check_q03_gates.mjs .`、`wasm-gc ./src/core` 及 `moon info --target native/js` 零分歧全绿）：**命中**（`ci.sh` exit 0：`wasm-gc 10/10`、`native 99/99`、`js 99/99`；`gates.json` `7/7`、`orphanDbsForWorktree=[]`、`totalAxiomTestDbs=0`；`mbti_parity.log` 6/6 子包零分歧）。
  - 预期 3（留存 `evidence/cycle-5/bad_truth_controls.log` 双后端变红与还原全绿、检查点提交、`M-02` 标 `待审` 及「工作者提案」）：**命中**（3 组生产故障注入在 `native` & `js` 均 exit 2 变红且还原全绿；提交 `485e876`；`M-02` 已标 `待审`）。
- **本轮预期与预计投入**：预期 Cycle 5 独立验收者在干净克隆上复验 `485e876`（含 `Merged*` 写路径回归、组合视图与 `D-06` 冻结接口对抗探针）后确认 `M-02` 达标完工、`R-05` 退休并推进至 `M-03 Step 3.1`；预计独立验收者活动墙钟 6–9 分钟。
- **偏离说明**：无；对抗性自查提前拦截并修复两处真实边界缺陷（`MergedEntity.common_properties` 派生字段在 `Schema::derived_fields` / `ComputationRegistry` / `DerivedFieldGuard` 漏扫，以及 `scheduler.mbt` `view_dep_matches_producer` 对 `Merged*` `prop_opt == None` 误匹配导致自循环假阳性），已一并纳入 `485e876` 并固化回归测试。
- **证据位置**：
  - Git 检查点提交：`485e876`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-5/ci.log`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-5/mbti_parity.log`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-5/gates.json`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-5/contracts_c1.json`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-5/contracts_c2.json`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-5/bad_truth_controls.log`
  - `docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-acceptance.md`
- **本轮用量**：无（执行环境未报告 token/费用明细）。
- **活动墙钟**：约 28 分钟。
- **下一步**：交由主 agent 派发 Cycle 5 独立验收者对 `M-02`（提交 `485e876`）执行完整里程碑复验。

---

## [Cycle 5 / M-02 Step 2.2] 主 agent — 派发独立验收者

- **模型与强度**：Gemini 4 Neon (High)（子 agent：`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：已核对工作者完成检查点提交（`485e876`）、填写「工作者提案」并将 `M-02` 标为 `待审`，现派发 Cycle 5 独立验收者在干净克隆上执行 `M-02` 全量待审复验。
- **上一轮预期核对**：工作者已按步交付并留证，具体结论、`M-02` 完成态及 `R-05` 退休待独立验收者判定。
- **本轮预期与预计投入**：独立验收者在干净克隆上复验 `check_q03_contracts.mjs --contract 2`（`6/6`）、`--contract 1`（`6/6`）、`check_q03_gates.mjs`、`scripts/ci.sh`、`src/core` `wasm-gc`、`.mbti` 跨后端零分歧、坏真值对照及对抗性审查；预计验收活动墙钟 6–9 分钟。
- **偏离说明**：无。
- **证据位置**：commit `485e876`、`docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-acceptance.md`
- **本轮用量**：无。
- **活动墙钟**：< 1 分钟。
- **下一步**：等待 Cycle 5 独立验收者返回结论。

---

## [Cycle 5 / M-02 Step 2.2] 独立验收者 — M-02 待审干净克隆复验与对抗性审查

- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：**`不接受`**（`cycle` 推进至 `5/8`，`progress` 追加实测值 `12`（`0, 2, 6, 9, 9, 12`），`M-02` 从 `待审` 恢复为 `开放`，`risks` 保持 `4/6`（`R-05` 仍 `开放`），`next-step` 保持 `M-02 Step 2.2` 以闭合 5 项阻塞实现缺陷 `DEF-C5-01..05` 及两项结构性修改）。
- **上一轮预期核对**：
  - 预期 1（`check_q03_contracts.mjs . --contract 2` `6/6` exit 0 且 `--contract 1` `6/6` exit 0，整体 `q03ContractCellsPassing = 12`、`unknownCount = 0`）：**契约测试命中，但独立对抗审查检出 5 项阻塞实现缺陷**（干净克隆 `485e876` 实测 `--contract 1` `6/6` exit 0、`--contract 2` `6/6` exit 0：`F1 2/2, F2 4/4, F3 4/4, M1 4/4, M2 4/4, D1 2/2`，`q03ContractCellsPassing = 12`，`unknownCount = 0`）。
  - 预期 2（`bash scripts/ci.sh`、`check_q03_gates.mjs .`、`wasm-gc ./src/core` 及 `moon info --target native/js` 在干净克隆上全部退出码 `0`）：**命中**（干净克隆 `485e876` 实测 `ci.sh` exit 0：`wasm-gc 10/10`、`native 99/99`、`js 99/99`；`moon info --target native` vs `js` 零分歧；`check_q03_gates.mjs` `passedCount=7, failedCount=0, unknownCount=0, orphanDbsForWorktree=[], totalAxiomTestDbs=0`）。
  - 预期 3（留存 `evidence/cycle-5/bad_truth_controls.log` 双后端变红与还原全绿、检查点提交与「工作者提案」、`M-02` 标为 `待审`，且独立对抗探针零阻塞缺陷）：**未命中**（交付物、3 组坏真值对照与 `485e876` 齐备，但独立对抗探针 `C5_PROBE_1..6` 在 SQLite + 真实 PG × `native` + `js` 全部 `12/12` 稳定失败，检出 `DEF-C5-01..05` 5 项阻塞缺陷，且触发 `状态模型缺维度 · src/storage` 与 `状态模型缺维度 · src/computations` 两项同机制·同模块结构性修改）。
  - 投入核对：工作者预计 22–30 分钟、实测约 28 分钟；独立验收者预计 6–9 分钟、实测约 11 分钟（因完成 `485e876` 全量 19 文件代码审查并编写执行 6 组 SQLite + 真实 PG × `native` + `js` 独立对抗探针及拆分复核）。
- **本轮预期与预计投入（Cycle 6 / 续做 `M-02 Step 2.2` 待审验收）**：
  - 预期 1：干净克隆上覆盖 `DEF-C5-01..05` 的全部 6 组对抗探针及结构性修改多级变体核验在 SQLite + 真实 PG × `native` + `js` `100%` 通过。
  - 预期 2：`check_q03_contracts.mjs . --contract 2`（`6/6` exit 0）、`--contract 1`（`6/6` exit 0，`q03ContractCellsPassing = 12`，`unknownCount = 0`）、`bash scripts/ci.sh`、`check_q03_gates.mjs .`、`src/core` `wasm-gc` 及 `moon info --target native/js` 在干净克隆上全绿（`0` 警告、`0` `.mbti` 分歧、`0` 违例、`0` `axiom_test_*` 孤儿库）。
  - 预期 3：留下修复后的检查点 Git 提交、`evidence/cycle-6/` 实测证据与「工作者提案」，且 `M-02` 重标为 `待审`，无新增阻塞缺陷。
  - 预计投入：续用同一步工作者修复 1 步（预计活动墙钟 14–20 分钟）+ 独立验收者 1 圈完整里程碑复验（预计 5–8 分钟）。
- **偏离说明**：无。
- **证据位置**：
  - 干净克隆复验提交：`485e876`（`/tmp/axiom-accept-c5`，复验后已清理，`psql` 确认 `axiom_test_%` 为 `0`）
  - 独立对抗性探针复现：`C5_PROBE_1..6` 在 SQLite + 真实 PG × `native` + `js` 全部 `12/12` 失败（加拆分 `C5_PROBE_2A/2B/2C` `3/3` 失败），精确复现 `DEF-C5-01..05`
  - `docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-acceptance.md`（含 `DEF-C5-01..05` 完整缺陷卡片、结构性修改判定与「下一步要达成的结果」）
  - `docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz.md`（状态头 `cycle: 5/8`、`progress: 0, 2, 6, 9, 9, 12`、`M-02` 恢复 `开放`、`next-step: M-02 Step 2.2`）
- **本轮用量**：无（执行环境未报告 token/费用明细）。
- **活动墙钟**：约 11 分钟。
- **下一步**：主 agent 续用同一步工作者，按验收记录「未闭合缺陷」与「下一步要达成的结果」闭合 `DEF-C5-01..05` 及两项结构性修改后重标 `M-02` `待审` 并交付 Cycle 6 独立验收。

---

## [Cycle 6 / M-02 Step 2.2（第 1 次续用）] 主 agent — 续用工作者

- **模型与强度**：Gemini 4 Neon (High)（续用同一步工作者 `873d5c5c-5890-43cb-a66d-eb172aeab6f7`）
- **结论**：Cycle 5 独立验收结论为 `不接受`（常规门禁 `12/18`、`99/99` 全绿，但独立对抗审查检出 5 项阻塞实现缺陷 `DEF-C5-01..05` 并触发 `状态模型缺维度 · src/storage` 与 `状态模型缺维度 · src/computations` 两项结构性修改，`M-02` 恢复为 `开放`，`cycle: 5/8`）。按协议续用同一工作者（第 1 次续用），转述验收记录「未闭合缺陷」与「下一步要达成的结果」。
- **上一轮预期核对**：Cycle 5 常规门禁命中但独立对抗探针检出 5 项阻塞缺陷，遵照验收者结论不放行。
- **本轮预期与预计投入**：续用工作者一次性闭合 `DEF-C5-01..05` 及两项结构性修改、补齐双库双后端回归、留存 `evidence/cycle-6/`、提交检查点并将 `M-02` 重标为 `待审`；预计工作者活动墙钟 14–20 分钟。
- **偏离说明**：无。
- **证据位置**：`docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-acceptance.md`
- **本轮用量**：无。
- **活动墙钟**：< 1 分钟。
- **下一步**：等待续用工作者完成修复、提交检查点、重标 `M-02` 为 `待审` 并填写「工作者提案」。

---

## [Cycle 6 / M-02 Step 2.2（第 1 次续用）] 工作者 — 闭合 DEF-C5-01..05 及两项结构性修改并重交 M-02 待审

- **模型与强度**：Gemini 4 Neon (High)（续用同一步工作者 `873d5c5c-5890-43cb-a66d-eb172aeab6f7`）
- **结论**：一次性闭合 `DEF-C5-01..05` 全部 5 项阻塞缺陷并完成 `状态模型缺维度 · src/storage` 与 `状态模型缺维度 · src/computations` 两项结构性修改，提交检查点 `3b9477c`，通过全部门禁与 3 组结构性坏真值对照，将 `M-02` 里程碑表状态重标为 `待审` 并填写「工作者提案」。
- **上一轮预期核对**：
  - 预期 1（覆盖 `DEF-C5-01..05` 全部场景及结构性修改多级变体在 SQLite + 真实 PG × `native` + `js` `100%` 通过）：**命中**（新增 4 组双库双后端测试、全量测试由 `99/99` 增至 `103/103`，覆盖 `MergedRelation.common_properties` 派生字段、抽象 `MergedEntity` / 2 级抽象 `VipActiveActor` 的 `JoinTable` + `InlineFK` 关系污染、直接 `create_relation` 兄弟端点污染、2/3 级嵌套 `FilteredEntity`/`FilteredRelation` 含 0 行匹配 fail-fast、`CountHandle` `InlineFkHost` 在 `MergedEntity` 具体输入与 `FilteredEntity` 宿主收敛、`MergedRelation` 逐输入 `is_target_reliance` 级联与冲突校验、以及含过滤输入 `MergedEntity`/`MergedRelation` 零 `"__*_base"` 泄漏与 `Count` 收敛）。
  - 预期 2（`check_q03_contracts.mjs --contract 2` `6/6`、`--contract 1` `6/6`、`bash scripts/ci.sh`、`check_q03_gates.mjs`、`src/core` `wasm-gc` 与 `moon info --target native/js` 全绿）：**命中**（`ci.sh` exit 0：`wasm-gc 10/10`、`native 103/103`、`js 103/103`；`gates.json` `7/7`、`orphanDbsForWorktree=[]`、`totalAxiomTestDbs=0`；`contracts_c1.json` `6/6`；`contracts_c2.json` `6/6` `q03ContractCellsPassing=12/18`、`unknownCount=0`；`mbti_parity.log` 6/6 子包零分歧）。
  - 预期 3（留下检查点提交、`evidence/cycle-6/` 实测证据、结构性坏真值日志、`M-02` 重标 `待审` 与「工作者提案」）：**命中**（提交 `3b9477c`；3 组结构性坏真值对照在 `native` & `js` 均 exit 2 变红且还原全绿；`M-02` 已重标 `待审`）。
- **本轮预期与预计投入**：预期 Cycle 6 独立验收者在干净克隆上复验 `3b9477c` 与 `C5_PROBE_1..6` 及同族变体后确认 `DEF-C5-01..05` 全部闭合、两项结构性修改达标、`M-02` 完工且 `R-05` 退休，推进至 `M-03 Step 3.1`；预计独立验收者活动墙钟 5–8 分钟。
- **偏离说明**：无；同类普查额外提前拦截两处隐蔽点（`src/core/schema.mbt` 属性计算校验漏扫 `common_properties`、`src/storage/er_storage.mbt` `create_relation` 缺失声明视图端点成员校验导致兄弟类型端点污染风险），已一并纳入 `3b9477c` 并固化回归。
- **证据位置**：
  - Git 检查点提交：`3b9477c`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-6/ci.log`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-6/mbti_parity.log`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-6/gates.json`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-6/contracts_c1.json`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-6/contracts_c2.json`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-6/bad_truth_controls.log`
  - `docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-acceptance.md`
- **本轮用量**：无（执行环境未报告 token/费用明细）。
- **活动墙钟**：约 16 分钟。
- **下一步**：交由主 agent 派发 Cycle 6 独立验收者基于检查点 `3b9477c` 执行完整 `M-02` 里程碑复验。

---

## [Cycle 6 / M-02 Step 2.2] 主 agent — 派发独立验收者

- **模型与强度**：Gemini 4 Neon (High)（子 agent：`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：已核对续用工作者闭合 `DEF-C5-01..05` 与两项结构性修改、提交检查点（`3b9477c`）、填写「工作者提案」并将 `M-02` 重标为 `待审`，现派发 Cycle 6 独立验收者在干净克隆上执行完整 `M-02` 待审复验。
- **上一轮预期核对**：续用工作者已按步交付并留证，全部 5 项缺陷与两项结构性修改是否闭合并达成 `M-02` `已完成` / `R-05` `已退休` 待独立验收者判定。
- **本轮预期与预计投入**：独立验收者在干净克隆上复跑 `C5_PROBE_1..6` 及同族多级/第二路径变体、验证 `check_q03_contracts.mjs --contract 2`（`6/6`）、`--contract 1`（`6/6`）、`check_q03_gates.mjs`、`scripts/ci.sh`、`.mbti` 跨后端零分歧及坏真值对照；预计验收活动墙钟 5–8 分钟。
- **偏离说明**：无。
- **证据位置**：commit `3b9477c`、`docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-acceptance.md`
- **本轮用量**：无。
- **活动墙钟**：< 1 分钟。
- **下一步**：等待 Cycle 6 独立验收者返回结论。

---

## [Cycle 6 / M-02 Step 2.2] 独立验收者 — M-02 待审干净克隆复验与对抗性审查

- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：**`不接受`**（`cycle` 推进至 `6/8`，`progress` 追加实测值 `12`（`0, 2, 6, 9, 9, 12, 12`），Cycle 5 全部 5 项缺陷 `DEF-C5-01..05` 及两项结构性修改全部闭合达标，但独立对抗探针 `C6_PROBE_3` 与 `C6_PROBE_6` 检出 1 项阻塞实现缺陷 `DEF-C6-01`（`状态模型缺维度 · src/runtime`）；`M-02` 从 `待审` 恢复为 `开放`，`risks` 保持 `4/6`（`R-05` 仍 `开放`），`next-step` 保持 `M-02 Step 2.2`）。
- **上一轮预期核对**：
  - 预期 1（干净克隆上覆盖 `DEF-C5-01..05` 全部对抗探针及结构性修改多级变体在 SQLite + 真实 PG × `native` + `js` `100%` 通过）：**部分命中（`DEF-C5-01..05` 全部闭合，同族视图重入变体检出 `DEF-C6-01`）**（干净克隆 `3b9477c` 实测 `C6_PROBE_1/2/4/5` 在 SQLite + 真实 PG × `native` + `js` 全部 `16/16` 通过，覆盖嵌套 `MergedRelation.common_properties` 派生字段传递传播、混合行抽象 `update_with_relations` 原子拒绝、3 级嵌套 `FilteredEntity`/`FilteredRelation` 0 行 fail-fast 与 `update_relation_by_id`、删除 `Dept` 清空合并输入 `InlineFK`、含 `FilteredRelation` 输入的 `MergedRelation` 逐输入 reliance 级联删除 `MergedEntity` 目标且零 `"__*"` 事件泄漏，以及全局 `Count` 在 `has_filtered_input = true` `MergedEntity` 上准确收敛；源码全量审计确认 `src/storage` 与 `src/computations` 两项结构性修改达标；但 `FilteredEntity`/`FilteredRelation` 离开并重入视图探针 `C6_PROBE_3` 与 `C6_PROBE_6` 在双库双后端稳定失败）。
  - 预期 2（`check_q03_contracts.mjs . --contract 2` `6/6`、`--contract 1` `6/6`、`q03ContractCellsPassing = 12`、`unknownCount = 0`、`bash scripts/ci.sh`、`check_q03_gates.mjs .`、`src/core` `wasm-gc` 与 `moon info --target native/js` 全部退出码 `0`）：**命中**（干净克隆 `3b9477c` 实测 `ci.sh` exit 0：`wasm-gc 10/10`、`native 103/103`、`js 103/103`；`moon info --target native` vs `js` 零分歧；`check_q03_gates.mjs` `passedCount=7, failedCount=0, unknownCount=0, orphanDbsForWorktree=[], totalAxiomTestDbs=0`；`contracts --contract 1` `6/6`、`--contract 2` `6/6`、`q03ContractCellsPassing=12`、`unknownCount=0`）。
  - 预期 3（检查点 Git 提交、`evidence/cycle-6/` 实测证据与「工作者提案」，`M-02` 重标为 `待审`，无新增阻塞缺陷）：**未命中**（交付物、`3b9477c` 提交、3 组结构性坏真值对照与 `M-02` `待审` 均齐备，但检出阻塞缺陷 `DEF-C6-01`）。
  - 投入核对：续用工作者预计 14–20 分钟、实测约 16 分钟且闭合了全部 5 项 Cycle 5 缺陷与两项结构性修改；独立验收者预计 5–8 分钟、实测约 8.5 分钟（含全量门禁复验、全仓结构审计与 6 组双库双后端独立对抗探针）。
- **本轮预期与预计投入（Cycle 7 / 续做 `M-02 Step 2.2` 待审验收）**：
  - 预期 1：干净克隆上覆盖 `DEF-C6-01` 的独立对抗探针（`C6_PROBE_3`、`C6_PROBE_6` 及多层嵌套视图重入变体）在 SQLite + 真实 PG × `native` + `js` `100%` 通过。
  - 预期 2：`check_q03_contracts.mjs . --contract 2`（`6/6` exit 0）、`--contract 1`（`6/6` exit 0，`q03ContractCellsPassing = 12`，`unknownCount = 0`）、`bash scripts/ci.sh`、`check_q03_gates.mjs .`、`src/core` `wasm-gc` 及 `moon info --target native/js` 在干净克隆上全绿（`0` 警告、`0` `.mbti` 分歧、`0` 违例、`0` `axiom_test_*` 孤儿库）。
  - 预期 3：留下修复后的检查点 Git 提交、`evidence/cycle-7/` 实测证据（含坏真值对照）与「工作者提案」，且 `M-02` 重标为 `待审`，无新增阻塞缺陷。
  - 预计投入：续用同一步工作者修复 1 步（预计活动墙钟 6–10 分钟）+ 独立验收者 1 圈完整里程碑复验（预计 4–6 分钟）。
- **偏离说明**：无。
- **证据位置**：
  - 干净克隆复验提交：`3b9477c`（`/tmp/axiom-accept-c6`，复验后已清理，`psql` 确认 `axiom_test_%` 为 `0`）
  - 独立对抗性探针复现：`C6_PROBE_1/2/4/5` 在 SQLite + 真实 PG × `native` + `js` `16/16` 通过；`C6_PROBE_3` 失败 `(Some(Int(2)), Some(Int(1))) != (Some(Int(1)), Some(Int(2)))`、`C6_PROBE_6` 失败 `Some(Int(10)) != Some(Int(18))`（SQLite & 真实 PG × `native` & `js` `8/8` 稳定复现 `DEF-C6-01`）
  - `docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-acceptance.md`（含 `DEF-C6-01` 完整缺陷卡片、`DEF-C5-01..05` 闭合存档与「下一步要达成的结果」）
  - `docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz.md`（状态头 `cycle: 6/8`、`progress: 0, 2, 6, 9, 9, 12, 12`、`M-02` 恢复 `开放`、`next-step: M-02 Step 2.2`）
- **本轮用量**：无（执行环境未报告 token/费用明细）。
- **活动墙钟**：约 8.5 分钟。
- **下一步**：主 agent 续用同一步工作者（第 2 次续用），按验收记录「未闭合缺陷」与「下一步要达成的结果」闭合 `DEF-C6-01` 后重标 `M-02` `待审` 并交付 Cycle 7 独立验收。

---

## [Cycle 7 / M-02 Step 2.2（第 2 次续用）] 主 agent — 续用工作者

- **模型与强度**：Gemini 4 Neon (High)（续用同一步工作者 `873d5c5c-5890-43cb-a66d-eb172aeab6f7`）
- **结论**：Cycle 6 独立验收结论为 `不接受`（Cycle 5 全部 5 项缺陷 `DEF-C5-01..05` 与两项结构性修改确认闭合，但同族视图重入探针检出 1 项新阻塞缺陷 `DEF-C6-01`：`状态模型缺维度 · src/runtime`，`M-02` 恢复为 `开放`，`cycle: 6/8`）。按协议续用同一工作者（第 2 次续用），转述验收记录「未闭合缺陷」与「下一步要达成的结果」。
- **上一轮预期核对**：Cycle 6 `DEF-C5-01..05` 与结构性修改全部闭合，但视图离开重入场景检出 `DEF-C6-01`，遵照验收者结论不放行。
- **本轮预期与预计投入**：续用工作者闭合 `DEF-C6-01`、补齐双库双后端视图重入回归与坏真值对照、留存 `evidence/cycle-7/`、提交检查点并将 `M-02` 重标为 `待审`；预计工作者活动墙钟 6–10 分钟。
- **偏离说明**：无。
- **证据位置**：`docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-acceptance.md`
- **本轮用量**：无。
- **活动墙钟**：< 1 分钟。
- **下一步**：等待续用工作者完成 `DEF-C6-01` 修复、提交检查点、重标 `M-02` 为 `待审` 并填写「工作者提案」。

---

## [Cycle 7 / M-02 Step 2.2（第 2 次续用）] 工作者 — 闭合 DEF-C6-01（视图离开/重入 Phase A 重算）并重交 M-02 待审

- **模型与强度**：Gemini 4 Neon (High)（续用同一步工作者 `873d5c5c-5890-43cb-a66d-eb172aeab6f7`）
- **结论**：闭合唯一残余阻塞缺陷 `DEF-C6-01`（`src/runtime/scheduler.mbt` Phase A 视图重入重算与防 Phase B 重复叠加），固化 `FilteredEntity` / `FilteredRelation` 离开→视图外变更→重入与 `EventBased` 保态双库双后端回归及坏真值对照，提交检查点 `7afa3d9`，将 `M-02` 里程碑表状态重标为 `待审` 并填写「工作者提案」。
- **上一轮预期核对**：
  - 预期 1（覆盖 `DEF-C6-01` 的 `FilteredEntity`/`FilteredRelation` 离开→视图外变更/清空→重入及 `EventBased` 保态在 SQLite + 真实 PG × `native` + `js` `100%` 通过）：**命中**（全量测试由 `103/103` 增至 `105/105`，涵盖 `InlineFkHost`、`JoinTableLink`、2 级下游 `FilteredEntity` / `FilteredRelation` 级联 `Count` 及 `EventBased` `StateMachine` 保态）。
  - 预期 2（`check_q03_contracts.mjs --contract 2` `6/6`、`--contract 1` `6/6`、`bash scripts/ci.sh`、`check_q03_gates.mjs`、`src/core` `wasm-gc` 与 `moon info --target native/js` 全绿）：**命中**（`ci.sh` exit 0：`wasm-gc 10/10`、`native 105/105`、`js 105/105`；`gates.json` `7/7`、`orphanDbsForWorktree=[]`、`totalAxiomTestDbs=0`；`contracts_c1.json` `6/6`；`contracts_c2.json` `6/6`：`F1 2/2, F2 4/4, F3 6/6, M1 6/6, M2 6/6, D1 2/2`、`q03ContractCellsPassing=12/18`、`unknownCount=0`；`mbti_parity.log` 6/6 子包零分歧）。
  - 预期 3（留下检查点提交、`evidence/cycle-7/` 实测证据含坏真值对照、`M-02` 重标 `待审` 与「工作者提案」）：**命中**（提交 `7afa3d9`；坏真值注入 `is_view_reentry_recompute = false` 在 `native` & `js` 均精准复现 `Some(Int(2)) != Some(Int(1))` exit 2，还原后全绿；`M-02` 已重标 `待审`）。
- **本轮预期与预计投入**：预期 Cycle 7 独立验收者在干净克隆上复验 `7afa3d9` 与 `C6_PROBE_3`、`C6_PROBE_6` 及多层嵌套视图重入变体后确认 `DEF-C6-01` 闭合、`M-02` 完工且 `R-05` 退休，推进至 `M-03 Step 3.1`；预计独立验收者活动墙钟 4–6 分钟。
- **偏离说明**：无。
- **证据位置**：
  - Git 检查点提交：`7afa3d9`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-7/ci.log`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-7/mbti_parity.log`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-7/gates.json`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-7/contracts_c1.json`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-7/contracts_c2.json`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-7/bad_truth_controls.log`
  - `docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-acceptance.md`
- **本轮用量**：无（执行环境未报告 token/费用明细）。
- **活动墙钟**：约 4 分钟。
- **下一步**：交由主 agent 派发 Cycle 7 独立验收者基于检查点 `7afa3d9` 执行完整 `M-02` 里程碑复验。

---

## [Cycle 7 / M-02 Step 2.2] 主 agent — 派发独立验收者

- **模型与强度**：Gemini 4 Neon (High)（子 agent：`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：已核对第 2 次续用工作者完成 `DEF-C6-01` 修复、提交检查点（`7afa3d9`）、填写「工作者提案」并将 `M-02` 重标为 `待审`，现派发 Cycle 7 独立验收者在干净克隆上执行完整 `M-02` 待审复验。
- **上一轮预期核对**：续用工作者已按步交付并留证，`DEF-C6-01` 闭合及 `M-02` `已完成` / `R-05` `已退休` 待独立验收者判定。
- **本轮预期与预计投入**：独立验收者在干净克隆上复跑 `C6_PROBE_3` / `C6_PROBE_6` 及多层嵌套视图重入变体、`check_q03_contracts.mjs --contract 2`（`6/6`）、`--contract 1`（`6/6`）、`check_q03_gates.mjs`、`scripts/ci.sh`、`.mbti` 跨后端零分歧及坏真值对照；预计验收活动墙钟 4–6 分钟。
- **偏离说明**：无。
- **证据位置**：commit `7afa3d9`、`docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-acceptance.md`
- **本轮用量**：无。
- **活动墙钟**：< 1 分钟。
- **下一步**：等待 Cycle 7 独立验收者返回结论。

---

## [Cycle 7 / M-02 Step 2.2] 独立验收者 — M-02 待审完整复验与深层视图重入对抗审查

- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：**`接受`**（`DEF-C6-01` 确认闭合，无新增阻塞缺陷；**`M-02` 标为 `已完成`**，`milestones` 更新为 `2/3`；风险 **`R-05` 标为 `已退休`**，`risks` 更新为 `5/6`；`cycle` 推进至 `7/8`；`progress` 追加实测值 `12`（`0, 2, 6, 9, 9, 12, 12, 12`）；`current-milestone` 切换为 `M-03`；`next-step` 推进至 `M-03 Step 3.1`）。
- **上一轮预期核对**：
  - 预期 1（干净克隆上覆盖 `DEF-C6-01` 的独立对抗探针 `C6_PROBE_3`、`C6_PROBE_6` 及多层嵌套视图重入变体在 SQLite + 真实 PG × `native` + `js` `100%` 通过）：**命中**（干净克隆 `7afa3d9` 上新增的 `[Q03-C2-F3]` 回归测试双库双后端全绿，且独立编写执行的 3 组深层变体探针 `C7_ADV_PROBE_1/2/3`——3 级嵌套 `FilteredEntity` 反序注册 + 瞬态回落 + 同事务 `BusinessTransactionScope` 重入加边、含过滤输入 `MergedEntity` `common_property` 重入、2 级嵌套 `FilteredRelation` 双 `DataBased` 属性反序注册重入——在 SQLite + 真实 PG × `native` + `js` `12/12` 全通过）。
  - 预期 2（`check_q03_contracts.mjs . --contract 2` `6/6`、`--contract 1` `6/6`、`q03ContractCellsPassing = 12`、`unknownCount = 0`、`bash scripts/ci.sh`、`check_q03_gates.mjs .`、`src/core` `wasm-gc` 及 `moon info --target native/js` 在干净克隆上全部退出码 `0`）：**命中**（干净克隆 `7afa3d9` 实测 `ci.sh` exit 0：`wasm-gc 10/10`、`native 105/105`、`js 105/105`；`moon info --target native` vs `js` 零 `.mbti` 分歧；`check_q03_gates.mjs` `passedCount=7, failedCount=0, unknownCount=0, orphanDbsForWorktree=[], totalAxiomTestDbs=0`；`contracts --contract 1` `6/6`、`--contract 2` `6/6`：`F1 2/2, F2 4/4, F3 6/6, M1 6/6, M2 6/6, D1 2/2`，`q03ContractCellsPassing=12`，`unknownCount=0`）。
  - 预期 3（留下修复后的检查点 Git 提交、`evidence/cycle-7/` 实测证据含坏真值对照与「工作者提案」，且 `M-02` 重标为 `待审`，无新增阻塞缺陷）：**命中**（提交 `7afa3d9`、`evidence/cycle-7/` 全部文件及「工作者提案」齐备；独立在干净克隆注入 `is_view_reentry_recompute = false` 触发 `check_q03_contracts.mjs --contract 2` exit 1 且 `Q03-C2-F3` 报 `NATIVE_FAILED(2)` / `JS_FAILED(2)`；零新增阻塞缺陷）。
  - 投入核对：第 2 次续用工作者预计 6–10 分钟、实测约 4 分钟且全部预期命中；独立验收者预计 4–6 分钟、实测约 8 分钟（含干净克隆全量门禁、3 组 12 次深层对抗探针及独立坏真值注入）。
- **本轮预期与预计投入（Cycle 8 / `M-03 Step 3.1`）**：
  - 预期 1：干净克隆上 `check_q03_contracts.mjs . --contract 3` 中 `Q03-C3-Z1..Z4` `4/6` 在 `native` 与 `js` 等量通过（`q03ContractCellsPassing` 由 `12` 升至 `16`，`unknownCount = 0`），且 `--contract 1`（`6/6`）与 `--contract 2`（`6/6`）零退化。
  - 预期 2：`AXIOM_FUZZ_SEEDS=150` 扩展种子运行 `match_semantics_fuzz` 与 `write_path_structural_fuzz` 在 `native` 与 `js`（SQLite + 真实 PG）均 `0` 失败，`bash scripts/ci.sh`、`check_q03_gates.mjs .` 与 `moon info --target native/js` 全绿（`0` 警告、`0` `.mbti` 分歧、`0` Perceus/架构违例、`0` `axiom_test_*` 孤儿库）。
  - 预期 3：留下检查点 Git 提交、`evidence/cycle-8/` 实测证据（含生产代码坏真值对照日志与 150 种子日志）及「工作者提案」，`M-03` 保持 `开放`。
  - 预计投入：工作者 1 步（预计活动墙钟 24–32 分钟）+ 独立验收者 1 圈（预计 6–9 分钟）。
- **偏离说明**：无。
- **证据位置**：
  - 干净克隆复验提交：`7afa3d9`（`/tmp/axiom-accept-c7`，复验后已清理，`psql` 确认 `axiom_test_%` 为 `0`）
  - 独立对抗性探针：`C7_ADV_PROBE_1/2/3` 在 SQLite + 真实 PG × `native` + `js` 全部 `12/12` 通过
  - 独立坏真值验证：干净克隆 `src/runtime/scheduler.mbt` 注入 `is_view_reentry_recompute = false` 后 `check_q03_contracts.mjs --contract 2` exit 1（`Q03-C2-F3` `NATIVE_FAILED(2)`、`JS_FAILED(2)`），还原并清理克隆目录后 `axiom_test_%` 为 `0`
  - `docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-acceptance.md`
  - `docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz.md`（状态头 `cycle: 7/8`、`milestones: 2/3`、`risks: 5/6`、`current-milestone: M-03`、`progress: 0, 2, 6, 9, 9, 12, 12, 12`、`next-step: M-03 Step 3.1`）
- **本轮用量**：无（执行环境未报告 token/费用明细）。
- **活动墙钟**：约 8 分钟。
- **下一步**：主 agent 派发新工作者执行 `M-03 Step 3.1`（`match_semantics_fuzz` + `write_path_structural_fuzz` 及坏真值验证 `Q03-C3-Z1..Z4`，150 种子扩展自查零失败）。

---

## [Cycle 8 / M-03 Step 3.1] 主 agent — 派发工作者

- **模型与强度**：Gemini 4 Neon (High)（子 agent：`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：Cycle 7（`M-02 Step 2.2`）独立验收结论为 `接受`（`DEF-C6-01` 闭合，`M-02` 标为 `已完成`，`R-05` 标为 `已退休`，`milestones: 2/3`，`risks: 5/6`，`cycle: 7/8`，`current-milestone: M-03`，`progress: 0, 2, 6, 9, 9, 12, 12, 12`）；核对状态头与验收记录「下一步要达成的结果」一致，现派发新工作者执行 `M-03 Step 3.1`。
- **上一轮预期核对**：Cycle 7 全部 3 条预期及 12/12 深层对抗探针均命中。
- **本轮预期与预计投入**：按验收记录「下一步要达成的结果」执行 `M-03 Step 3.1`（实现 `match_semantics_fuzz` 与 `write_path_structural_fuzz` 及坏真值敏感性单元 `Q03-C3-Z1..Z4`，默认 40 种子常驻 CI + 扩展 `AXIOM_FUZZ_SEEDS=150` 在 SQLite & 真实 PG × `native` & `js` 零失败，推进 `progress 12 -> 16`，`M-03` 保持 `开放`）；预计工作者活动墙钟 24–32 分钟。
- **偏离说明**：无。
- **证据位置**：`docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-acceptance.md`
- **本轮用量**：无。
- **活动墙钟**：< 1 分钟。
- **下一步**：等待工作者完成 `M-03 Step 3.1`、提交检查点并填写「工作者提案」。


---

## [Cycle 8 / M-03 Step 3.1] 工作者 — match_semantics_fuzz 与 write_path_structural_fuzz 及其坏真值敏感性（Q03-C3-Z1..Z4）

- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：完成 `M-03 Step 3.1` 全部实现、SQLite + 真实 PG × `native` + `js` 默认 40 种子与扩展 150 种子验证、两项生产代码坏真值注入自查及原生 PG 读轮询延迟优化，提交检查点 `ccac5c8`，按计划保持 `M-03` 为 `开放` 并交付独立验收者判定。
- **上一轮预期核对**：
  - 预期 1（`check_q03_contracts.mjs . --contract 3` 中 `Q03-C3-Z1..Z4` `4/6` 在 `native` 与 `js` 等量通过，`q03ContractCellsPassing` `12 -> 16`，`unknownCount = 0`，且 `--contract 1` `6/6` 与 `--contract 2` `6/6` 零退化）：自测通过（`contracts_c3.json`：`Q03-C3-Z1` `2/2`、`Z2` `1/1`、`Z3` `2/2`、`Z4` `1/1`，`q03ContractCellsPassing = 16`，`unknownCount = 0`，`gatesExit = 0`；`contracts_c1.json` `6/6`、`contracts_c2.json` `6/6`；待验收者独立判定）。
  - 预期 2（`AXIOM_FUZZ_SEEDS=150` 扩展种子运行 `match_semantics_fuzz` 与 `write_path_structural_fuzz` 在 `native` 与 `js` SQLite + 真实 PG 均 `0` 失败，`bash scripts/ci.sh`、`check_q03_gates.mjs .` 与 `moon info --target native/js` 全绿）：自测通过（`fuzz_150_seeds.log` `native 6/6`、`js 6/6`；`ci.log` exit 0：`wasm-gc 10/10`、`native 111/111`、`js 111/111`；`gates.json` `passedCount=7, failedCount=0, unknownCount=0, orphanDbsForWorktree=[], totalAxiomTestDbs=0`；`mbti_parity.log` 零分歧；待验收者独立判定）。
  - 预期 3（检查点 Git 提交、`evidence/cycle-8/` 实测证据含生产代码坏真值对照日志与 150 种子日志及「工作者提案」，`M-03` 保持 `开放`）：已完成（提交 `ccac5c8`；`evidence/cycle-8/{ci.log,gates.json,mbti_parity.log,contracts_c1.json,contracts_c2.json,contracts_c3.json,fuzz_150_seeds.log,bad_truth_controls.log}` 齐备；Probe 1 破坏 `sql_compiler.mbt` `In(NULL)` 与 Probe 2 破坏 `filtered_views.mbt` 视图 `Create` 事件在 `native` 与 `js` 均精准于同 `seed`/`step` 变红、还原后全绿；`M-03` 保持 `开放`）。
- **本轮预期与预计投入**：交付独立验收者在干净克隆上复验 `M-03 Step 3.1`（预计验收活动墙钟 6–9 分钟）；接受后进入 `M-03 Step 3.2`（`driver_differential_fuzz` `Q03-C3-Z5..Z6` + 全部三套件 `AXIOM_FUZZ_SEEDS=150` 压测 + 最终冻结）。
- **偏离说明**：无（另优化了 `src/driver/pg_stub.c` `axiom_pg_poll_read` 的 `spin == 0` 快速路径，增加上限 `400 µs` 的 `select()` 等待以避免 localhost PG 每次查询强行触发 `@async.sleep(1)`，使原生 40 种子全量测试从约 `~60s+` 降至 `13.54s` 并满足 `R-06` 秒级耗时目标，且不改变任何公共签名或并发语义，`src/driver` 12/12 并发测试全绿）。
- **证据位置**：
  - Git 提交：`ccac5c8`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-8/ci.log`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-8/gates.json`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-8/mbti_parity.log`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-8/contracts_c1.json`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-8/contracts_c2.json`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-8/contracts_c3.json`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-8/fuzz_150_seeds.log`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-8/bad_truth_controls.log`
  - `docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-acceptance.md`（「工作者提案」段）
- **本轮用量**：无（执行环境未报告 token/费用明细）。
- **活动墙钟**：约 25 分钟。
- **下一步**：交由主 agent 派发独立验收者执行 Cycle 8 独立验收。

---

## [Cycle 8 / M-03 Step 3.1] 主 agent — 派发独立验收者

- **模型与强度**：Gemini 4 Neon (High)（子 agent：`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：已核对工作者完成 `match_semantics_fuzz` 与 `write_path_structural_fuzz`（`Q03-C3-Z1..Z4`）及原生 PG 读轮询快速路径优化、提交检查点（`ccac5c8`）并填写「工作者提案」（`M-03` 按计划保持 `开放`），现派发 Cycle 8 独立验收者在干净克隆上复验。
- **上一轮预期核对**：工作者已按步交付并留证，具体结论、`Q03-C3-Z1..Z4` 与 `AXIOM_FUZZ_SEEDS=150` 复验及生产代码坏真值判别力待独立验收者判定。
- **本轮预期与预计投入**：独立验收者在干净克隆上复验 `Q03-C3-Z1..Z4`、`AXIOM_FUZZ_SEEDS=150` 双后端压测、`check_q03_gates.mjs`、`scripts/ci.sh`、原生 PG 并发锁等待无退化及独立生产坏真值注入；预计验收活动墙钟 6–9 分钟。
- **偏离说明**：无。
- **证据位置**：commit `ccac5c8`、`docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-acceptance.md`
- **本轮用量**：无。
- **活动墙钟**：< 1 分钟。
- **下一步**：等待 Cycle 8 独立验收者返回结论。


---

## [Cycle 8 / M-03 Step 3.1] 独立验收者 — 干净克隆复验、150 种子双后端压测与对抗性审查

- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：**`接受`**（`cycle` 推进至 `8/8`，`progress` 追加实测值 `16`（`0, 2, 6, 9, 9, 12, 12, 12, 16`），`M-03` 按计划保持 **`开放`**，`milestones` 保持 `2/3`，`risks` 保持 `5/6`（`R-06` 仍 `开放`），`next-step` 推进至 `M-03 Step 3.2`）。
- **上一轮预期核对**：
  - 预期 1（干净克隆上 `check_q03_contracts.mjs . --contract 3` 中 `Q03-C3-Z1..Z4` `4/6` 在 `native` 与 `js` 等量通过，`q03ContractCellsPassing` 由 `12` 升至 `16`，`unknownCount = 0`，且 `--contract 1` `6/6` 与 `--contract 2` `6/6` 零退化）：**命中**（干净克隆 `ccac5c8` 实测 `--contract 1` `6/6` exit 0、`--contract 2` `6/6` exit 0、`--contract 3` `Z1(2/2), Z2(1/1), Z3(2/2), Z4(1/1)` `4/6`、`q03ContractCellsPassing = 16/18`、`unknownCount = 0`、`native 111/111 (13.31s)`、`js 111/111 (12.66s)`）。
  - 预期 2（`AXIOM_FUZZ_SEEDS=150` 扩展种子运行 `match_semantics_fuzz` 与 `write_path_structural_fuzz` 在 `native` 与 `js` SQLite + 真实 PG 均 `0` 失败，`bash scripts/ci.sh`、`check_q03_gates.mjs .` 与 `moon info --target native/js` 全绿）：**命中**（干净克隆 `ccac5c8` 实测 `AXIOM_FUZZ_SEEDS=150` `native 6/6 (45s)`、`js 6/6 (44s)` 全部 `0` 失败；`ci.sh` exit 0：`wasm-gc 10/10`、`native 111/111`、`js 111/111`；`check_q03_gates.mjs` `passedCount=7, failedCount=0, unknownCount=0, orphanDbsForWorktree=[], totalAxiomTestDbs=0`；`moon info --target native` vs `js` 零 `.mbti` 分歧；`src/driver` 原生并发与 `SERIALIZABLE` 测试 `12/12` 全绿；`psql` 最终核查 `axiom_test_%` 为 `0`）。
  - 预期 3（检查点 Git 提交、`evidence/cycle-8/` 实测证据含生产代码坏真值对照日志与 150 种子日志及「工作者提案」，`M-03` 保持 `开放`）：**命中**（提交 `ccac5c8`、`evidence/cycle-8/` 8 份文件及「工作者提案」完整；`M-03` 保持 `开放`）。
  - 偏离/优化核对：核查工作者对 `src/driver/pg_stub.c` `axiom_pg_poll_read` 的 `400 µs` `select()` 快速路径优化（`fd < 0` 先检查、`fd < FD_SETSIZE` 守卫、`EINTR` 重试、超时立即返回 `1` 让出协程、零公共签名变更），实测 `src/driver` `native 12/12` 并发锁等待无退化且 40 种子全量原生测试 `13.3s` 与 JS `12.7s` 对齐，满足 `R-06` 秒级耗时目的。
  - 投入核对：工作者预计 24–32 分钟、实测约 25 分钟且全部预期命中；独立验收者预计 6–9 分钟、实测约 8 分钟（含干净克隆全量门禁、150 种子双后端压测、重复事件严格性探针及多组独立生产代码坏真值注入）。
- **本轮预期与预计投入（Cycle 9 / `M-03 Step 3.2` 待审终验）**：
  - 预期 1：干净克隆上 `check_q03_contracts.mjs . --contract all` 退出码 `0`（`18/18` 全部等量通过，`q03ContractCellsPassing` 由 `16` 升至 `18`，`unknownCount = 0`，`gatesExit = 0`）。
  - 预期 2：干净克隆上 `AXIOM_FUZZ_SEEDS=150` 扩展种子运行全部三大模糊测试套件（`match_semantics_fuzz`、`write_path_structural_fuzz`、`driver_differential_fuzz`）在 `--target native` 与 `--target js`（SQLite + 真实 PG）全部 `0` 失败，`bash scripts/ci.sh`、`check_q03_gates.mjs .`、`src/core` `wasm-gc` 与 `moon info --target native/js` 全绿（`0` 警告、`0` `.mbti` 跨后端分歧、`0` Perceus/架构违例、`0` `axiom_test_*` 孤儿库）。
  - 预期 3：留下检查点 Git 提交、`evidence/cycle-9/` 实测证据（含生产代码坏真值对照日志与全三套件 150 种子日志）及「工作者提案」，且 `M-03` 标为 `待审`，独立对抗审查零阻塞缺陷。
  - 预计投入：工作者 1 步（预计活动墙钟 22–30 分钟）+ 独立验收者 1 圈终态复验（预计 8–11 分钟）。
- **偏离说明**：无（`cycle` 到达估算值 `8/8`，按协议到达 `C` 不触发动作，剩余 1 步 `M-03 Step 3.2` 即可收官且进展完全符合预期，不提请复评）。
- **证据位置**：
  - 干净克隆复验提交：`ccac5c8`（`/tmp/axiom-accept-c8`，复验后已清理，`psql` 确认 `axiom_test_%` 为 `0`）
  - 干净克隆实测：`ci.sh` exit 0（`wasm-gc 10/10`、`native 111/111`、`js 111/111`）；`check_q03_gates.mjs` `7/7`（`0` 孤儿库）；`contracts --contract 1` `6/6`、`--contract 2` `6/6`、`--contract 3` `Z1..Z4` `4/6`（`q03ContractCellsPassing = 16/18`、`unknownCount = 0`）；`AXIOM_FUZZ_SEEDS=150` `native 6/6 (45s)`、`js 6/6 (44s)`；`MBTI_DIFF=0`；`src/driver` `native 12/12`
  - 独立对抗性探针与生产坏真值验证：重复事件严格性探针（禁止同步同 `(record_name, record_id)` 重复 `Create`/`Delete`）在 SQLite & PG 40 种子全绿（`3/3`）；Probe A 破坏 `src/storage/sql_compiler.mbt` 对称 `RelationMatch` -> `native`/`js` 均在 `seed=1 step=8` exit 2 捕获；Probe D 放行 `src/storage/er_storage.mbt` 抽象实体创建 -> `native`/`js` 均在 `seed=1 step=20` exit 2 捕获
  - `docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-acceptance.md`
  - `docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz.md`（状态头 `cycle: 8/8`、`progress: 0, 2, 6, 9, 9, 12, 12, 12, 16`、`next-step: M-03 Step 3.2`）
- **本轮用量**：无（执行环境未报告 token/费用明细）。
- **活动墙钟**：约 8 分钟。
- **下一步**：主 agent 派发新工作者执行 `M-03 Step 3.2`（`driver_differential_fuzz` `Q03-C3-Z5..Z6` + 全三套件 `AXIOM_FUZZ_SEEDS=150` 双后端压测 + 最终冻结核验，完成后标 `M-03` `待审`）。

---

## [Cycle 9 / M-03 Step 3.2] 主 agent — 派发工作者

- **模型与强度**：Gemini 4 Neon (High)（子 agent：`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：Cycle 8（`M-03 Step 3.1`）独立验收结论为 `接受`（`Q03-C3-Z1..Z4` 4/6 等量通过，`AXIOM_FUZZ_SEEDS=150` 双后端零失败，`cycle: 8/8`，`progress: 0, 2, 6, 9, 9, 12, 12, 12, 16`，零阻塞缺陷）；核对状态头与验收记录「下一步要达成的结果」一致，现派发新工作者执行最后一步 `M-03 Step 3.2`。
- **上一轮预期核对**：Cycle 8 全部 3 条预期及两项独立生产坏真值注入均命中。
- **本轮预期与预计投入**：按验收记录「下一步要达成的结果」执行 `M-03 Step 3.2`（实现 `driver_differential_fuzz` 及坏真值单元 `Q03-C3-Z5..Z6`、全三套件 `AXIOM_FUZZ_SEEDS=150` 双后端压测、最终 `.mbti` 跨后端冻结与根包集成核验，达成 `18/18` 并将 `M-03` 标为 `待审`）；预计工作者活动墙钟 22–30 分钟。
- **偏离说明**：无。
- **证据位置**：`docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-acceptance.md`
- **本轮用量**：无。
- **活动墙钟**：< 1 分钟。
- **下一步**：等待工作者完成 `M-03 Step 3.2`、提交检查点、标 `M-03` 为 `待审` 并填写「工作者提案」。

---

## [Cycle 9 / M-03 Step 3.2] 工作者 — 实现 `driver_differential_fuzz`（`Q03-C3-Z5..Z6`）、对齐 PG `COLLATE "C"` 文本排序语义并完成全三套件 150 种子压测与终态待审

- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：完成 `M-03 Step 3.2`，提交检查点 `f5c7b02`，将 `M-03` 标为 **`待审`**，交由独立验收者终态复验。
- **上一轮预期核对**：
  - 预期 1（`check_q03_contracts.mjs . --contract all` 退出码 `0`、`18/18` 等量通过、`unknownCount = 0`、`gatesExit = 0`）：工作者实测命中（`evidence/cycle-9/contracts_all.json`：`18/18`，Contract 1 `6/6`、Contract 2 `6/6`、Contract 3 `6/6`，`native 113/113 (20.08s)`、`js 113/113 (15.32s)`，`gatesExit = 0`）。
  - 预期 2（`AXIOM_FUZZ_SEEDS=150` 全部三大模糊套件 `native`/`js` 零失败，`ci.sh`/`gates`/`wasm-gc`/`.mbti` 零分歧/`axiom_test_% = 0`）：工作者实测命中（`evidence/cycle-9/fuzz_150_seeds.log` `native 8/8 (70.79s)`、`js 8/8 (53.62s)`；`evidence/cycle-9/ci.log` `wasm-gc 10/10`、`native 113/113`、`js 113/113`；`evidence/cycle-9/gates.json` `7/7`、`0` 孤儿库；`evidence/cycle-9/mbti_parity.log` `MBTI_PARITY_OK`；`evidence/cycle-9/pg_orphan_check.log` `0`）。
  - 预期 3（检查点提交、`evidence/cycle-9/` 全量证据含生产代码坏真值对照日志、「工作者提案」且 `M-03` 标 `待审`）：命中（commit `f5c7b02`、`evidence/cycle-9/bad_truth_controls.log` 覆盖 3 组生产代码跨方言坏真值注入且双后端均在 `seed=1` 立即失败退出码 2）。
- **本轮预期与预计投入**：独立验收者在干净克隆上完成 `M-03` 终态复验与对抗审查（预计 8–11 分钟）。
- **偏离说明**：无（首跑 `driver_differential_fuzz` 暴露真实跨方言缺陷——PostgreSQL `en_US.utf8` 文本排序/范围比较与 SQLite `BINARY` 漂移，已在 SQL 编译器层 `sql_compiler.mbt` / `filtered_views.mbt` / `er_storage.mbt` 根因附加 PG `COLLATE "C"` 对齐，零 `.mbti` 变更；自查 Probe 3 发现混合大小写 `LIKE` 采样偏稀，当轮补强专用 `like_case_escape` 探针后 `seed=1` 立即捕获）。
- **证据位置**：
  - 检查点提交：`f5c7b02`
  - `docs/axiom-erstorage-views-and-fuzz/evidence/cycle-9/{ci.log,gates.json,contracts_all.json,fuzz_150_seeds.log,bad_truth_controls.log,mbti_parity.log,pg_orphan_check.log}`
  - `docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-acceptance.md`（末尾「工作者提案」）
  - `docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz.md`（`M-03` 标 `待审`）
- **本轮用量**：无（执行环境未报告 token/费用明细）。
- **活动墙钟**：约 20 分钟。
- **下一步**：交由主 agent 派发独立验收者执行 Cycle 9 终态干净克隆验收。

---

## [Cycle 9 / M-03 Step 3.2] 主 agent — 派发独立验收者

- **模型与强度**：Gemini 4 Neon (High)（子 agent：`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：已核对工作者完成 `driver_differential_fuzz`（`Q03-C3-Z5..Z6`）及 PG `COLLATE "C"` 跨方言文本排序/比较根因对齐、提交检查点（`f5c7b02`）、填写「工作者提案」并将 `M-03` 标为 `待审`，现派发 Cycle 9 独立验收者在干净克隆上执行 `M-03` 全量待审复验与全任务最终核验。
- **上一轮预期核对**：工作者已按步交付并留证，具体结论、`R-06` 退休及是否达到全任务终态 `已完成` 待独立验收者判定。
- **本轮预期与预计投入**：独立验收者在干净克隆上复验 `check_q03_contracts.mjs --contract all`（`18/18`）、全三套件 `AXIOM_FUZZ_SEEDS=150` 双后端压测、`check_q03_gates.mjs`、`scripts/ci.sh`、`src/core` `wasm-gc`、`.mbti` 跨后端零分歧、独立生产坏真值注入及终态全量核验；预计验收活动墙钟 8–11 分钟。
- **偏离说明**：无。
- **证据位置**：commit `f5c7b02`、`docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-acceptance.md`
- **本轮用量**：无。
- **活动墙钟**：< 1 分钟。
- **下一步**：等待 Cycle 9 独立验收者返回最终结论。

---

## [Cycle 9 / M-03 Step 3.2（中断恢复）] 主 agent — 重派独立验收者

- **模型与强度**：Gemini 4 Neon (High)（子 agent：`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：前次派发的 Cycle 9 独立验收者（`6c4c5c75-8cdf-4add-981a-422f561cab4d`）在执行干净克隆复验途中被外部中断取消（未写验收结论与状态头，残留 `/tmp/axiom-accept-c9` 与 1 个临时库 `axiom_test_bd4a2f32_wp_fuzz_57691_1`）。主 agent 按「主会话中断后的恢复」核对状态头（`cycle: 8/8`、`M-03` `待审`、提交 `f5c7b02` 完好），已清理中断残留目录与该临时库（`axiom_test_%` 核实归 `0`），现重新派发全新 Cycle 9 独立验收者继续完成 `M-03` 完整复验与终态核验。
- **上一轮预期核对**：前次验收因外部中断未产出结论，不计入失败或圈数。
- **本轮预期与预计投入**：新独立验收者在干净克隆上复验 `check_q03_contracts.mjs --contract all`（`18/18`）、全三套件 `AXIOM_FUZZ_SEEDS=150` 双后端压测、`check_q03_gates.mjs`、`scripts/ci.sh`、`src/core` `wasm-gc`、`.mbti` 跨后端零分歧、独立生产坏真值注入及终态全量核验；预计验收活动墙钟 8–11 分钟。
- **偏离说明**：无。
- **证据位置**：commit `f5c7b02`、`docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-acceptance.md`
- **本轮用量**：无。
- **活动墙钟**：< 1 分钟。
- **下一步**：等待 Cycle 9 独立验收者返回最终结论。


---

## [Cycle 9 / M-03 Step 3.2] 独立验收者 — M-03 待审复验与全任务终态核验

- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：**`已完成`**（`M-03` 标为 **`已完成`**，`milestones` 更新为 `3/3`，风险 `R-06` 标为 **`已退休`**，`risks` 更新为 `6/6`，`cycle` 推进至 `9/8`，`progress` 追加实测值 `18`（`0, 2, 6, 9, 9, 12, 12, 12, 16, 18`），`status` 更新为 **`已完成`**，`next-step` 更新为 **`已完成`**）。
- **上一轮预期核对**：
  - 预期 1（干净克隆上 `check_q03_contracts.mjs . --contract all` 退出码 `0`，`18/18` 全部等量通过，`q03ContractCellsPassing` 由 `16` 升至 `18`，`unknownCount = 0`，`gatesExit = 0`）：**命中**（干净克隆 `f5c7b02` 实测 `18/18`，Contract 1 `6/6`、Contract 2 `6/6`、Contract 3 `6/6`，`unknownCount = 0`，`native 113/113 (19.61s)`、`js 113/113 (15.89s)`，`gatesExit = 0`）。
  - 预期 2（干净克隆上 `AXIOM_FUZZ_SEEDS=150` 扩展种子运行全部三大模糊测试套件在 `--target native` 与 `--target js` 全部 `0` 失败，`bash scripts/ci.sh`、`check_q03_gates.mjs .`、`src/core` `wasm-gc` 与 `moon info --target native/js` 全绿）：**命中**（干净克隆 `f5c7b02` 实测 `check_q03_contracts.mjs --contract 3 --pkg src/storage --fuzz-seeds 150` 退出码 `0`：`Q03-C3-Z1..Z6` `6/6`，`native 42/42 (78.06s)`、`js 42/42 (60.81s)`，`0` 失败；`ci.sh` exit 0：`wasm-gc 10/10`、`native 113/113`、`js 113/113`；`check_q03_gates.mjs` `passedCount=7, failedCount=0, unknownCount=0, orphanDbsForWorktree=[], totalAxiomTestDbs=0`；`MBTI_NATIVE_DIFF=0`、`MBTI_JS_DIFF=0`；`psql` 终态查验 `axiom_test_%` 为 `0`）。
  - 预期 3（检查点 Git 提交、`evidence/cycle-9/` 实测证据含生产代码坏真值对照日志与全三套件 150 种子日志、「工作者提案」，且 `M-03` 标为 `待审`，独立对抗审查零阻塞缺陷）：**命中**（提交 `f5c7b02`、`evidence/cycle-9/` 7 份证据文件与「工作者提案」齐备，`M-03` 已标 `待审`，独立对抗审查零阻塞缺陷）。
  - 投入核对：工作者预计 22–30 分钟、实测约 20 分钟且主要预期全命中；独立验收者预计 8–11 分钟、实测约 6.5 分钟（命中）。
- **本轮预期与预计投入**：任务已达终态 `已完成`，无后续实现预期；交由主 agent 补充终止总结、推送终态归档并执行队列接力。
- **偏离说明**：无。
- **证据位置**：
  - 干净克隆复验提交：`f5c7b02`（`/tmp/axiom-accept-c9`，复验后已清理，`psql` 确认 `axiom_test_%` 为 `0`）
  - 干净克隆实测：`bash scripts/ci.sh` exit 0（`wasm-gc 10/10`、`native 113/113`、`js 113/113`）；`check_q03_gates.mjs` `7/7`（`0` 孤儿库）；`check_q03_contracts.mjs --contract all` `18/18` exit 0（`native 113/113 (19.61s)`、`js 113/113 (15.89s)`，`unknownCount = 0`）；`check_q03_contracts.mjs --contract 3 --pkg src/storage --fuzz-seeds 150` `6/6` exit 0（`native 42/42 (78.06s)`、`js 42/42 (60.81s)`，`0` 失败）；`MBTI_NATIVE_DIFF=0` & `MBTI_JS_DIFF=0`
  - 独立生产代码坏真值验证：Probe A 仅移除 `src/storage/sql_compiler.mbt` `MatchExp::Between` PG `COLLATE "C"` -> `native`/`js` 均在 `seed=31 step=34 query=match#1` exit 2 捕获；Probe B 仅丢弃 `src/storage/filtered_views.mbt` PG `FilteredEntity` enter `Create` 事件 -> `native`/`js` 均在 `seed=1 step=18 op=update(DfE0#rec_5)` exit 2 捕获
  - `docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-acceptance.md`
  - `docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz.md`（状态头 `status: 已完成`、`cycle: 9/8`、`milestones: 3/3`、`risks: 6/6`、`progress: 0, 2, 6, 9, 9, 12, 12, 12, 16, 18`、`next-step: 已完成`）
- **本轮用量**：无（执行环境未报告 token/费用明细）。
- **活动墙钟**：约 6.5 分钟。
- **下一步**：交由主 agent 按「运行记录」补充终止总结、推送终态归档记录至 `origin main`、向用户报告并执行队列接力。


---

## 任务终止总结（主 agent）

- **终止状态与原因**：`status: 已完成`（`next-step: 已完成`）。全部 3 份核心目标契约（`18/18` 单元，`unknownCount = 0`，`native`/`js` × SQLite/真实 PG 等量通过）、全部 11 条编号要求（`REQ-01..REQ-11`）、全部 6 条风险（`R-01..R-06` 已退休）、全部 3 个里程碑（`M-01..M-03` 均经独立验收者在干净克隆上复验为 `已完成`）与全仓库门禁（`bash scripts/ci.sh` exit 0、`check_q03_gates.mjs` `7/7`、`.mbti` 跨后端零分歧、全三套件 `AXIOM_FUZZ_SEEDS=150` 双后端零失败、`axiom_test_% = 0`）全部满足完成定义。
- **立项轮数、圈数与各里程碑最终状态**：
  - 立项轮数：`design-round: 1/3`（`d0` 需要修订，`d1` 通过）。
  - 执行圈数：`cycle: 9/8`（估算 `C = 8`，实测 9 圈：6 圈 `接受`/`已完成`，3 圈因独立对抗审查检出阻塞缺陷判 `不接受` 后由续用工作者闭合）。
  - 里程碑最终状态（`milestones: 3/3`）：
    - `M-01`（关系矩阵、三值 `NULL`、`AttributeQuery`/`Modifier`、自定义 `PropertyTypeRegistry`）：`已完成`（Cycle 2，commit `4e8a5d2`，退休 `R-04`）。
    - `M-02`（`Filtered*`/`Merged*` 视图级联与下游 `Q-04`/`Q-05`/`Q-06` 冻结接口）：`已完成`（Cycle 7，commit `7afa3d9`，退休 `R-05`）。
    - `M-03`（三大存储模糊测试防线、150 种子压测与最终冻结）：`已完成`（Cycle 9，commit `f5c7b02`，退休 `R-06`）。
  - 风险最终状态（`risks: 6/6`）：`R-01`（d0）、`R-02`（d1 重验闭环）、`R-03`（d0）、`R-04`（Cycle 2）、`R-05`（Cycle 7）、`R-06`（Cycle 9）全部 `已退休`。
- **预期核对的命中情况**：
  - 立项评审（d0–d1，4 条）：3 条命中、1 条投入预期未命中（d0 评审预计 3–5 分钟，实测约 6.5 分钟）。
  - 实现与验收（Cycle 1–9，共 27 条核心预期）：22 条完全命中（其中门禁类预期 `9/9` 全部命中）、2 条契约/修复部分命中但独立对抗审查检出深层缺陷（Cycle 3 预期 1、Cycle 6 预期 1）、3 条未命中（Cycle 5 预期 1/3、Cycle 6 预期 3）；所有未命中均源于独立对抗性探针在常规契约之外主动暴露更深层边界缺陷并当即拦截。
- **评审账本统计**（`docs/axiom-erstorage-views-and-fuzz/axiom-erstorage-views-and-fuzz-review.md`）：
  - 阻塞问题（`blocking`）：`2` 项（`B-01`、`B-02`，均于 d1 实证 `closed`，`0` 项 `open`）。
  - 注意事项（`note`）：`3` 项（`N-01`、`N-02`、`N-03`）。
  - 驳回（`rebutted`）：`0` 项；转换为风险：`0` 项；范围外发现（`out-of-scope`）：`0` 项。
- **再入次数与原因**：`reentries: 0`（无运行期复评与再入；d0 立项评审已前置封堵 `RelationQuery` Perceus 自引用与 `ComputationSourceMap`/`Scheduler` 视图拓扑缺口，全周期零冻结项返工）。
- **实现缺陷、验证缺口与结构性修改**：
  - 验收检出阻塞实现缺陷：`10` 项（全部闭合，终态未闭合 `0` 项）：Cycle 3 `DEF-C3-01..04`（4 项，Cycle 4 闭合）、Cycle 5 `DEF-C5-01..05`（5 项，Cycle 6 闭合）、Cycle 6 `DEF-C6-01`（1 项，Cycle 7 闭合）。另 Cycle 9 工作者首跑 `driver_differential_fuzz` 自主捕获并根因修复了 PG `en_US.utf8` 文本排序/范围比较漂移（未逃逸至验收）。
  - 验证缺口：`0` 项（`check_q03_gates.mjs` 与 `check_q03_contracts.mjs` 全程无定义或机制缺陷）。
  - 逃逸类别分布：全部 `10/10` 属 **B 类（用例不足）**（`A 类: 0`、`B 类: 10`、`C 类: 0`）。
  - 「机制·模块」分布：
    - `状态模型缺维度 · src/storage`：4 项（`DEF-C3-03`、`DEF-C5-02`、`DEF-C5-04`、`DEF-C5-05`）
    - `跨边界丢字段 · src/storage`：2 项（`DEF-C3-01`、`DEF-C3-02`）
    - `状态模型缺维度 · src/computations`：2 项（`DEF-C3-04`、`DEF-C5-03`）
    - `多副本漂移 · 跨模块`：1 项（`DEF-C5-01`）
    - `状态模型缺维度 · src/runtime`：1 项（`DEF-C6-01`）
  - 完成的结构性修改（3 项，均经独立验收者第二条路径/多级变体核验达标）：
    1. `跨边界丢字段 · src/storage`（commit `6cf860f`）：新增 `validate_compiled_sql` + `checked_query_tx` / `checked_run_query`，强制 PG 编号占位符严格递增 `$1..$N` 且 SQLite `?` 数量与绑定参数一致，根除位置参数错位与空集合参数泄漏。
    2. `状态模型缺维度 · src/storage`（commit `3b9477c`）：引入 `Entity/Relation::declared_properties()` 单一来源、传递 `resolve_merged_*_input`、逐行 `__type` 标量+关系统一防污染校验、逐输入 `reliance_input_types` 与 `is_synthetic_base` + `push_mutation_event` 合成基表事件隔离。
    3. `状态模型缺维度 · src/computations`（commit `3b9477c`）：在 `src/computations/count.mbt` 引入 `same_physical_entity` / `choose_logical_entity` 与全基数 `target_is_view` 支持，根除物理表名与逻辑实体/视图名混用。
- **进度量完整序列**：`q03-contract-cells-passing(up): 0, 2, 6, 9, 9, 12, 12, 12, 16, 18`（全程未换量）。
- **主干既有缺陷及登记**：`0` 项（基线 `4a46385` `ci.sh` 全绿，全程未出现范围外主干既有失败）。
- **对编号要求的全部取舍、理由与证据位置**：`0` 项取舍降级（`REQ-01..REQ-11` 与 3 条核心目标全部按原始完整口径达成；证据见 `axiom-erstorage-views-and-fuzz-acceptance.md` 与 `evidence/cycle-9/`）。
- **各角色用量合计与实测单位成本**（供下一个任务估算引用）：
  - Token / 费用：无（执行环境未报告明细）。
  - 主 agent：立项 d0 `9 min` + 再设计 d1 `3 min` + 派发/恢复/终态归档约 `5 min` ≈ `17 min`。
  - 独立评审：2 轮合计 `9.5 min`（d0 `6.5 min` + d1 `3 min`），均值 **`4.75 min/轮`**；运行期复评 `0` 次（**复评次数 / 圈数 = `0/9 = 0.00`**）。
  - 工作者：9 步合计 **`165 min`**（C1 `16` + C2 `19` + C3 `26` + C4 `11` + C5 `28` + C6 `16` + C7 `4` + C8 `25` + C9 `20`），均值 **`18.3 min/步`**（新功能步 6 次均值 `22.3 min/步`，修复续用 3 次均值 `10.3 min/步`）。
  - 独立验收者：9 圈合计 **`75 min`**（C1 `4.5` + C2 `9` + C3 `10` + C4 `9.5` + C5 `11` + C6 `8.5` + C7 `8` + C8 `8` + C9 `6.5`；另含 1 次外部中断取消的 C9 半程未计入），均值 **`8.3 min/圈`**。
- **人工介入次数**：`1` 次操作性恢复介入（Cycle 9 验收途中因外部意外中断后用户指示恢复主会话）；`0` 次需求、设计、范围或裁定决策介入。
- **对协议的改进建议（附证据）**：
  1. **将 SQL 位置参数一致性断言前置为跨方言项目首里程碑标配**：Cycle 3 检出 `DEF-C3-01`/`DEF-C3-02`（`跨边界丢字段 · src/storage`）说明 PG 编号占位符会掩盖编译顺序错误，直至 Cycle 4 落地 `validate_compiled_sql` 才彻底根除；在涉及多 SQL 方言的后续任务中可前置引入同等运行时参数顺序校验。
  2. **将“多级组合嵌套”与“状态离开→外变→重入”纳入工作者自查标准维度**：Cycle 5–6 检出的 6 项缺陷（`DEF-C5-01..05`、`DEF-C6-01`）全部落在常规单层正向测试之外的多级组合或视图重入路径；工作者交付前主动针对这两类变体做对抗自查，可显著减少高复杂度里程碑的反复续用圈数。
  3. **为主会话中断恢复增加临时验收资源自检清理项**：Cycle 9 外部中断导致干净克隆 `/tmp/axiom-accept-c9` 与 1 个 `axiom_test_*` 库滞留；建议在「主会话中断后的恢复」明确要求恢复前核查并清理残留临时克隆目录与隔离测试库，保证恢复后环境 100% 干净。
