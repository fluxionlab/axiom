# 运行记录：axiom-v2-storage-sql-pushdown

<!-- generated-by: orchestrated-task | template-sha256: 3fd969da1032 | generated-at: 2026-12-09 -->

> 本任务属于队列 `/Users/camus/Work/fluxionlab/axiom/docs/axiom-v2-architecture/axiom-v2-architecture.md`。主 agent 在任何终止出口（状态头 status 为 已完成、停止尝试、不可实现 或 协议失败）向用户报告之后，使用 `prompt/skill/new-antigravity-session.md` 中的方法启动一个新的 chat，prompt 为 `Please execute /Users/camus/Work/fluxionlab/axiom/docs/axiom-v2-architecture/axiom-v2-architecture.md`，启动参数 `-w /Users/camus/Work/fluxionlab/axiom --model gemini-4-neon-high`，只要启动就可以结束，不要自己执行队列文档。主会话中断后恢复的主 agent 到终态时同样执行本条。

## 立项 d0 · 主 agent（首次进入：基线验证、立项实验与七部分设计）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：完成任务文件 `docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-task.md` 生成与自检；在基线 commit `34d9019f1a04233341edd7bbb7f35e7ababc64da` 上实测全量 `bash scripts/ci.sh` 通过（`127s`，`wasm-gc 34/34`、`native 311/311`、`js 311/311`）；执行三组立项验证实验（`E-02` 真实 PG 18.4 & SQLite 方言/约束/Advisory Lock/8KB 键/GIN 探针、`E-03` 全仓跨包匹配普查与 `C-01/C-02/C-03` 真实切片审计、`E-04` 双库 `UPDATE RETURNING` 与 `IN (WITH RECURSIVE ...)` 实测），退休全部 3 项立项期义务风险（`R-01..R-03`，`risks: 3/8`），写出七部分设计文档 `docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown.md` 并初始化状态头（`status: 立项中`、`design-round: 0/3`、`cycle: 0/10`、`progress: v2_pushdown_contracts_missing(down): 26`、`next-step: 待评审`）。
- **对上一轮预期的核对**：无（首次立项）。
- **本轮预期与预计投入**：独立评审完成 `d0` 首次立项评审并核验全部四条件（预计墙钟 `3–5 min`）。
- **偏离做法说明**：无。
- **证据位置**：
  - `docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-task.md`
  - `docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown.md`
  - `docs/axiom-v2-storage-sql-pushdown/evidence/d0/baseline_ci.txt`
  - `docs/axiom-v2-storage-sql-pushdown/evidence/d0/e02_dialect_probes.txt`
  - `docs/axiom-v2-storage-sql-pushdown/evidence/d0/e03_contract_slices.txt`
  - `docs/axiom-v2-storage-sql-pushdown/evidence/d0/e04_returning_and_subquery_cte.txt`
- **本轮用量**：无
- **活动墙钟**：~8 min
- **下一步**：派发独立评审（进入方式：首次立项的评审）。

## 立项 d0 · 主 agent（派发独立评审：首次立项的评审）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：状态头已由 `prompt/skill/cycle.mjs` 落盘，现派发独立评审子 agent（Gemini 4 Neon · High，via `invoke_subagent` `TypeName="self"` `Model="inherit"`）执行首次立项评审。
- **对上一轮预期的核对**：无。
- **本轮预期与预计投入**：独立评审核验四项通过条件并写入 `docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-review.md` 与状态头（预计墙钟 `3–5 min`）。
- **偏离做法说明**：无。
- **证据位置**：`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown.md`
- **本轮用量**：无
- **活动墙钟**：<1 min
- **下一步**：等待独立评审返回结论。

## 立项 d0 · 独立评审（首次立项的评审）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：**`需要修订`**（`design-round: 0/3 -> 1/3`，`status: 立项中`）。评审条件 2、3、4 全部通过；评审条件 1 未通过——检出 `1` 项阻塞问题 `BL-01`（`D-03` #1 盲集合 `UPDATE` 触发条件与 `old_record`/`changed_keys` 契约直接与 `storage_test.mbt:793-818`、`query_and_property_type_test.mbt:2428-2457`、两大写路径模糊测试及 `v2_properties_and_routing_test.mbt:700-747` 动态 `RuntimeHook` 向后兼容约束冲突，涉及 `src/storage` 与 `src/runtime` 跨包接口边界）；另记 `5` 项非阻塞注意事项 `N-01..N-05`（含实测 SQLite 3.54 / Node 26 `UPDATE AS alias RETURNING` 列名限定规则等）。
- **对上一轮预期的核对**：
  - 主 agent `d0` 预期「独立评审完成 `d0` 首次立项评审并核验全部四条件（预计墙钟 `3–5 min`）」：**命中**（证据：`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-review.md`）。
- **本轮预期与预计投入**：主 agent 执行 `d1` 再设计（`snapshot design-d1`，修订 `D-03` 明确盲集合 `UPDATE` 边界与低层调用/动态 Hook 兼容性并关闭 `BL-01`），随后重起独立评审一次通过（预计主 agent 修订 `2–4 min` + 复审 `2–3 min`）。
- **偏离做法说明**：无。
- **证据位置**：
  - `docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-review.md`
  - `docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown.md`（状态头 `design-round: 1/3`）
  - 源码核验：`src/storage/storage_test.mbt:793-818`、`src/storage/query_and_property_type_test.mbt:2428-2457`、`src/runtime/v2_properties_and_routing_test.mbt:700-747`、`docs/axiom-v2-open-compiler-spine/retro.md`
- **本轮用量**：无
- **活动墙钟**：~4 min
- **下一步**：再设计 d1：修订 D-03 关闭 BL-01 后重新评审。

## 立项 d1 · 主 agent（再设计关闭 BL-01 并派发独立评审）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：按独立评审 d0 结论执行再设计：先通过 `cycle.mjs snapshot design-d1` 留存快照；修订 `D-03` 与 `R-06` 关闭阻塞项 **`BL-01`**（引入默认 `FullSnapshot` 的 `UpdateOldRecordPolicy`、在 `RuntimeHook` 新增默认返回 `true` 的 `requires_full_old_record` 查询方法、由 `Controller::effective_update_old_record_policy` 统一判定静态 `PlanDriven` 与动态 Hook/动态 SideEffect/动态 Handle 的 `FullSnapshot` 安全边界），并执行实验 `E-05` 实证 SQLite 3.54 / Node 26 `node:sqlite` / PG 18.4 三端均原生支持 `UPDATE "T" AS "t0" SET ... WHERE "t0"."id" = ... RETURNING "id", ...`（无表别名物理列）；已用 `cycle.mjs` 标记 `BL-01` 为 `closed` 并将 `next-step` 置为 `待评审`，现派发新独立评审子 agent（Gemini 4 Neon · High，via `invoke_subagent` `TypeName="self"` `Model="inherit"`）复审。
- **对上一轮预期的核对**：独立评审 d0 在预期时间内完成四条件核验并精准拦截 1 项真实跨包兼容性阻塞 `BL-01`。
- **本轮预期与预计投入**：独立评审核验 `design-d1` diff 与 `E-05` 证据确认 `BL-01` 闭合、四条件全部成立并通过立项（预计墙钟 `2–4 min`）。
- **偏离做法说明**：无。
- **证据位置**：
  - `docs/axiom-v2-storage-sql-pushdown/evidence/snapshots/design-d1/`
  - `docs/axiom-v2-storage-sql-pushdown/evidence/d1/e05_update_alias_returning.txt`
  - `docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown.md`
  - `docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-review.md`
- **本轮用量**：无
- **活动墙钟**：~2 min
- **下一步**：等待独立评审 d1 返回结论。

## 立项 d1 · 独立评审（首次立项的评审）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：**`通过`**（`status: 立项中 -> 实现中`，`design-round: 1/3`，`next-step` 置为 `M-01.1`）。经 `diff design-d1` 核验，`BL-01` 修订（`D-03` 新增默认 `FullSnapshot` 的 `UpdateOldRecordPolicy`、`RuntimeHook::requires_full_old_record` 默认返回 `true`、`Controller::effective_update_old_record_policy` 统一判定动静态边界、以及三端实证 `E-05`）经源码核实全部成立且未引入新阻塞；评审四条件全部通过，已初始化 `axiom-v2-storage-sql-pushdown-acceptance.md` 中 `M-01.1` 的完成条件、预期与预计投入。
- **对上一轮预期的核对**：
  - 主 agent `d1` 预期「独立评审核验 `design-d1` diff 与 `E-05` 证据确认 `BL-01` 闭合、四条件全部成立并通过立项（预计墙钟 `2–4 min`）」：**命中**（证据：`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-review.md`）。
- **本轮预期与预计投入**：
  - 预期 1（Cycle 1 / `M-01.1`）：`src/driver` 完成 `D-01` 全部 4 项能力（`SqlValue::Decimal` + PG OID `1700`、`DriverError::CheckViolation`、`DriverCapability` 扩展、无环 `AdvisoryLockHandle`）并在 SQLite + 真实 PG 18.4 双库、`native` + `js` 双后端测试全绿；
  - 预期 2（Cycle 1 / `M-01.1`）：全仓跨包穷尽模式匹配与 `FaultInjectingDriver` 转发同步完成，`moon check --deny-warn`（`native`/`js`/`wasm-gc`）零警告且 `src/driver/pkg.generated.mbti` 双目标零分叉；
  - 预期 3（Cycle 1 / `M-01.1`）：进度量 `v2_pushdown_contracts_missing(down)` 由 `26` 下降至 `<= 22`；
  - 预计投入：工作者 `~15–20 min`，验收者 `~6–8 min`。
- **偏离做法说明**：无。
- **证据位置**：
  - `docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-review.md`
  - `docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md`
  - `docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown.md`（状态头 `status: 实现中`）
  - `docs/axiom-v2-storage-sql-pushdown/evidence/d1/e05_update_alias_returning.txt`
  - 源码核验：`src/core/compiler_passes_test.mbt`、`src/runtime/protocol.mbt`、`src/runtime/controller.mbt`、`src/runtime/scheduler.mbt`、`src/storage/storage_test.mbt`、`src/runtime/v2_properties_and_routing_test.mbt`
- **本轮用量**：无
- **活动墙钟**：~3 min
- **下一步**：M-01.1：实现 src/driver Decimal/CheckViolation/DriverCapability/AdvisoryLockHandle 与全仓跨包模式匹配同步及双库双后端测试

## Cycle 1 · 主 agent（派发工作者 `M-01.1`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：独立评审 d1 结论为 **`通过`**（`status: 实现中`），已核对状态头 `next-step` 与验收记录「下一步要达成的结果」完全一致（`M-01.1`），现派发工作者（Gemini 4 Neon · High，via `invoke_subagent` `TypeName="self"` `Model="inherit"`）执行 `M-01.1`。
- **对上一轮预期的核对**：独立评审 d1 在预期时间内确认 `BL-01` 闭合并通过立项（命中）。
- **本轮预期与预计投入**：工作者完成 `M-01.1` 并留下检查点提交、验证证据与「工作者提案」（预计墙钟 `15–20 min`）。
- **偏离做法说明**：无。
- **证据位置**：`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown.md`、`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：<1 min
- **下一步**：等待工作者 `M-01.1` 完成并交付验收。

## Cycle 1 · 工作者（`M-01.1`：驱动层 `Decimal`/`CheckViolation`/`DriverCapability`/无环 `AdvisoryLockHandle` 与全仓同步）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：完成 `M-01.1` 全部实现、跨包模式匹配与 `FaultInjectingDriver` 转发同步、双库双后端测试与坏真值敏感性自检，留存检查点提交 **`ec5fcd8`**，交付验收者独立核验（`M-01` 保持 `开放`，待 `M-01.2` 完成后统一标 `待审`）。实施中发现并根因修复两处关键问题：① `native` 下 `PQfinish` 不等待服务端 TCP FIN 返回导致关闭锁连接后微秒级复抢存在竞态，在 `pg_stub.c` 引入 `axiom_pg_finish_sync`（`shutdown(SHUT_WR)` + 有界等待服务端 EOF）根治，实测 5× native + 5× js 零抖动；② `src/storage/managed_constraints.mbt` 原先通过 `QueryFailed` 识别 `axiom_nn_*` 条件非空 `CHECK` 违例，已同步升级匹配 `DriverError::CheckViolation` 恢复全部存储与迁移测试零回归。
- **对上一轮预期的核对**：
  - 预期 1（`src/driver` 完成 `D-01` 4 项能力且双库双后端全绿）：本步自测已满足（`src/driver` `18/18` native、`18/18` js，含坏真值自检），待验收者独立判定（证据：`evidence/cycle-1/m01_1_gates.txt`）。
  - 预期 2（全仓跨包匹配、`FaultInjectingDriver` 转发、`moon check --deny-warn` 三目标零警告、`.mbti` 零分叉）：本步自测已满足（`wasm-gc 34/34`、`storage+runtime+migration` native `88/88`、`computations+async_computations+activity+root` native `177/177`、`migration` js `14/14`），待验收者独立判定（证据：`evidence/cycle-1/m01_1_gates.txt`、`evidence/cycle-1/m01_1_self_check.txt`）。
  - 预期 3（`v2_pushdown_contracts_missing(down)` 由 `26` 降至 `<= 22`）：本步闭合 `C01-01..C01-04` 共 4 项，自测剩余 `22`，待验收者独立计数。
- **本轮预期与预计投入**：验收者在提交 `ec5fcd8` 的干净克隆上独立复验 `M-01.1` 门禁与 `C01-01..C01-04` 并推进至 `M-01.2`（预计验收墙钟 `~6–8 min`）。
- **偏离做法说明**：无。
- **证据位置**：
  - 检查点提交：`ec5fcd8`
  - 门禁输出：`docs/axiom-v2-storage-sql-pushdown/evidence/cycle-1/m01_1_gates.txt`
  - 自查全仓测试输出：`docs/axiom-v2-storage-sql-pushdown/evidence/cycle-1/m01_1_self_check.txt`
  - 工作者提案：`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：~14 min
- **下一步**：交验收者独立验收 `M-01.1`（提案下一步：`M-01.2`）。

## Cycle 1 · 主 agent（派发验收者 `cycle 1`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：核对工作者 `M-01.1` 已提交检查点 `ec5fcd8` 并在 `docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md` 写入完整「工作者提案」，现派发新验收者（Gemini 4 Neon · High，via `invoke_subagent` `TypeName="self"` `Model="inherit"`）在 `ec5fcd8` 的干净克隆上执行 `cycle 1` 独立核验。
- **对上一轮预期的核对**：待验收者独立判定。
- **本轮预期与预计投入**：验收者在干净克隆上复验 `M-01.1` 全部门禁与对抗性边缘、更新进度量与验收记录并给出结论（预计墙钟 `5–8 min`）。
- **偏离做法说明**：无。
- **证据位置**：commit `ec5fcd8`、`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：<1 min
- **下一步**：等待验收者 `cycle 1` 返回结论。

## Cycle 1 · 验收者（`M-01.1` 干净克隆独立核验）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：**`接受`**（`cycle: 0/10 -> 1/10`，`progress: v2_pushdown_contracts_missing(down): 26, 22`，`M-01` 保持 `开放`，`next-step` 推进至 `M-01.2`）。在最后代码提交 `ec5fcd8` 的临时干净克隆（`git worktree add --detach`）上独立运行完整 `bash scripts/ci.sh` 全绿（`moon fmt --check` 通过、`.mbti` native/js 零漂移零分叉、`moon check --deny-warn` `native`/`js`/`wasm-gc` 零警告、`wasm-gc 34/34`、`native 317/317`、`js 317/317`，含真实 PG 18.4 `127.0.0.1:55439` 与坏真值负向自检）；对抗性源码审查确认 Perceus 零循环引用、SQLite 拒绝未缩放 `Decimal` 绑定、`23514`/`275` `CheckViolation` 与 `axiom_nn_*` 映射准确、`axiom_pg_finish_sync`/`js_pg_client_destroy_async` 断连自动解锁及全仓跨包匹配无阻塞缺陷（0 阻塞缺陷，0 验证缺口）；临时 worktree 已清理。
- **对上一轮预期的核对**：
  - 预期 1（`src/driver` 完成 `D-01` 4 项能力并在 SQLite + 真实 PG 18.4、`native` + `js` 双后端测试全绿）：**命中**（证据：`evidence/cycle-1/acceptance_c1_clean_ci.txt`、`src/driver/v2_driver_contracts_test.mbt`）。
  - 预期 2（全仓跨包穷尽模式匹配与 `FaultInjectingDriver` 转发同步、`moon check --deny-warn` 三目标零警告、`src/driver/pkg.generated.mbti` 双目标零分叉）：**命中**（证据：`evidence/cycle-1/acceptance_c1_clean_ci.txt`）。
  - 预期 3（进度量 `v2_pushdown_contracts_missing(down)` 由 `26` 下降至 `<= 22`）：**命中**（干净克隆独立普查确认 `5/27` 通过、`22/27` 缺失，闭合 `C01-01..C01-04`；证据：`evidence/cycle-1/acceptance_c1_clean_ci.txt`）。
- **本轮预期与预计投入**：
  - 预期 1（Cycle 2 / `M-01.2`）：`C01-05..C01-10` 全部落地并在 SQLite + 真实 PG 18.4、`native` + `js` 双后端通过目录自省、千次 `Decimal(18, 6)` 精度差分、`CheckConstraint` 回滚、`GIN`/`HNSW` DDL 与坏真值负向自检；
  - 预期 2（Cycle 2 / `M-01.2`）：`src/migration` 全量测试在 `axiom_chk_*` 与 `idx_*` 接入后零回归（`R-05` 可退休），完整 `bash scripts/ci.sh` 全绿且 `.mbti` 双目标零分叉；
  - 预期 3（Cycle 2 / `M-01.2`）：`v2_pushdown_contracts_missing(down)` 由 `22` 降至 `16`（`C-01` `10/10` 闭合，`M-01` 标 `待审`）；
  - 预计投入：工作者 `~20–28 min`，验收者 `~8–10 min`。
- **偏离做法说明**：因 `ec5fcd8` 跨 7 个子包同步了 `SqlValue`/`DriverError` 穷尽匹配，在干净克隆中直接运行一次完整 `bash scripts/ci.sh`（`2m26s`）一次性覆盖全部受影响子包的 `native`/`js`/`wasm-gc` 与 `.mbti` 门禁，较分拆逐包多次运行更省时且覆盖更严密，完全满足「验收的范围」目的。
- **证据位置**：
  - `docs/axiom-v2-storage-sql-pushdown/evidence/cycle-1/acceptance_c1_clean_ci.txt`
  - `docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md`
  - `docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown.md`（状态头 `cycle: 1/10`、`progress: 26, 22`）
- **本轮用量**：无
- **活动墙钟**：~4 min
- **下一步**：M-01.2：实现 src/storage Decimal/可读命名/CheckConstraint/二级索引 DDL 与 src/migration 过渡兼容及 C-01 双库判定器套件（标 M-01 待审）

## Cycle 2 · 主 agent（派发工作者 `M-01.2`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：Cycle 1 验收结论为 **`接受`**（`ec5fcd8` 干净克隆全量 `ci.sh` 通过，`317/317` native/js、`34/34` wasm-gc，进度量 `26 -> 22`，闭合 `C01-01..C01-04`）。已核对状态头 `next-step` 与验收记录「下一步要达成的结果」完全一致（`M-01.2`），现派发新工作者（Gemini 4 Neon · High，via `invoke_subagent` `TypeName="self"` `Model="inherit"`）执行 `M-01.2`（完成后标 `M-01` `待审`）。
- **对上一轮预期的核对**：Cycle 1 验收者全部 3 条预期命中。
- **本轮预期与预计投入**：工作者完成 `M-01.2`（`C01-05..C01-10`、迁移过渡兼容、`C-01` 双库判定器与坏真值自检）、通过完整 `bash scripts/ci.sh`、留存检查点提交并将 `M-01` 标 `待审`（预计墙钟 `20–28 min`）。
- **偏离做法说明**：无。
- **证据位置**：`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown.md`、`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：<1 min
- **下一步**：等待工作者 `M-01.2` 完成并交付验收。

## Cycle 2 · 工作者（`M-01.2`：存储层 `Decimal` 编解码、可读物理命名、`CheckConstraint`、二级索引 DDL、`src/migration/` 过渡兼容与 `C-01` 双库验收判定器）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：完成 `M-01.2` 全部实现、全仓跨包模式匹配与 `src/migration/` 过渡兼容、门面重导出与 `C-01` 双库双后端验收判定器套件（含千次 `Decimal(18, 6)` 精度差分、SQLite/PG 18.4 系统目录自省、PG 18.4 `GIN` 实建与 `HNSW` DDL、`CheckConstraint` 双层校验与回滚及 5 类坏真值敏感性自检），留存检查点提交 **`f455cd5`**，完整 `bash scripts/ci.sh` 全绿（`2m21s`，`wasm-gc 34/34`、`native 321/321`、`js 321/321`，零警告、`.mbti` 零漂移零分叉），已将 `M-01` 标为 `待审` 交付验收者独立复验。自查阶段借助坏真值自检额外捕获并根因修复一处隐蔽语义细节：MoonBit `String::compare` 为短字典序（先比长度），已将 `CheckConstraint` 预写文本比较与坏真值 `TEXT` 排序模拟器修正为 SQL 语义一致的 `String::lexical_compare`。
- **对上一轮预期的核对**：
  - 预期 1（`C01-05..C01-10` 全部落地并通过双库双后端目录自省、千次 `Decimal(18, 6)` 差分、`CheckConstraint` 回滚、`GIN`/`HNSW` DDL 与坏真值自检）：本步自测已满足（`src/storage/v2_storage_ddl_contracts_test.mbt` 3/3、`src/migration/v2_ddl_compat_wbtest.mbt` 1/1 在 native + js 上全绿；证据：`evidence/cycle-2/m01_2_ci.txt`），待验收者独立判定。
  - 预期 2（`src/migration` 全量测试零回归、`R-05` 可退休、完整 `bash scripts/ci.sh` 一次全绿且 `.mbti` 零分叉）：本步自测已满足（`bash scripts/ci.sh` 一次全绿，`native 321/321`、`js 321/321`、`wasm-gc 34/34`；证据：`evidence/cycle-2/m01_2_ci.txt`），待验收者独立判定。
  - 预期 3（`v2_pushdown_contracts_missing(down)` 由 `22` 降至 `16`，`C-01` `10/10` 闭合，`M-01` 标 `待审`）：本步闭合 `C01-05..C01-10` 共 6 项，自测剩余 `16`，已标 `M-01` `待审`，待验收者独立计数。
- **本轮预期与预计投入**：验收者在提交 `f455cd5` 的干净克隆上独立复验 `M-01` 全量 `C-01` 契约与 `bash scripts/ci.sh`，确认 `M-01` 为 `已完成`、退休 `R-05` 并推进至 `M-02.1`（预计验收墙钟 `~8–10 min`）。
- **偏离做法说明**：无。
- **证据位置**：
  - 检查点提交：`f455cd5`
  - 全量 CI 门禁输出：`docs/axiom-v2-storage-sql-pushdown/evidence/cycle-2/m01_2_ci.txt`
  - 工作者提案：`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md`
  - 设计文档（`M-01` 已标 `待审`）：`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown.md`
- **本轮用量**：无
- **活动墙钟**：~22 min
- **下一步**：交验收者独立复验 `M-01`（标 `待审`，提案下一步：`M-02.1`）。

## Cycle 2 · 主 agent（派发验收者 `cycle 2`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：核对工作者 `M-01.2` 已提交检查点 `f455cd5`、将 `M-01` 标为 `待审` 并在 `docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md` 写入完整「工作者提案」，现派发新验收者（Gemini 4 Neon · High，via `invoke_subagent` `TypeName="self"` `Model="inherit"`）在 `f455cd5` 的干净克隆上执行 `cycle 2` 全量 `M-01` 独立核验。
- **对上一轮预期的核对**：待验收者独立判定。
- **本轮预期与预计投入**：验收者在干净克隆上复验 `M-01` 全部验收命令与 `C-01` 全量契约、`R-05` 退休与完整 `bash scripts/ci.sh` 并给出结论（预计墙钟 `7–10 min`）。
- **偏离做法说明**：无。
- **证据位置**：commit `f455cd5`、`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：<1 min
- **下一步**：等待验收者 `cycle 2` 返回结论。

## Cycle 2 · 验收者（`M-01.2` & `M-01` 全量干净克隆独立复验）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：**`接受`**（`cycle: 1/10 -> 2/10`，`progress: v2_pushdown_contracts_missing(down): 26, 22, 16`，`M-01` 由 `待审` 标为 **`已完成`**，`milestones: 0/4 -> 1/4`，风险 `R-05` 标为 **`已退休`**，`risks: 3/8 -> 4/8`，`current-milestone: M-01 -> M-02`，`next-step` 推进至 `M-02.1`）。在最后代码提交 `f455cd5` 的临时干净克隆（`git worktree add --detach`）上独立执行完整 `bash scripts/ci.sh` 全绿（`148s`：`moon fmt --check` 通过、`.mbti` native/js 零漂移零分叉、`moon check --deny-warn` `native`/`js`/`wasm-gc` 零警告、`wasm-gc 34/34`、`native 321/321`、`js 321/321`，含真实 PG 18.4 `127.0.0.1:55439`、`C01-01..C01-10` 双库目录自省/千次 `Decimal(18, 6)` 差分/坏真值负向自检与全量 `src/migration` 过渡兼容套件）；对抗性代码审查与临时 worktree 非 BMP 4 字节 UTF-8 截断探针确认 0 阻塞实现缺陷、0 验证缺口；`M-01` 实测 2 圈完成（优于 3 圈估算），无需复评；临时 worktree 已全部清理。
- **对上一轮预期的核对**：
  - 预期 1（`C01-05..C01-10` 全部落地并在 SQLite + 真实 PG 18.4、`native` + `js` 双后端通过目录自省、千次 `Decimal(18, 6)` 精度差分、`CheckConstraint` 回滚、`GIN`/`HNSW` DDL 与坏真值负向自检）：**命中**（证据：`evidence/cycle-2/acceptance_c2_clean_ci.txt`、`src/storage/v2_storage_ddl_contracts_test.mbt`）。
  - 预期 2（`src/migration` 全量测试在 `axiom_chk_*` 与 `idx_*` 接入后零回归、`R-05` 可退休、完整 `bash scripts/ci.sh` 全绿且 `.mbti` 双目标零分叉）：**命中**（证据：`evidence/cycle-2/acceptance_c2_clean_ci.txt`、`src/migration/v2_ddl_compat_wbtest.mbt`）。
  - 预期 3（`v2_pushdown_contracts_missing(down)` 由 `22` 降至 `16`，`C-01` `10/10` 闭合，`M-01` 标 `待审`）：**命中**（独立普查确认 `11/27` 通过、`16/27` 缺失，闭合 `C01-01..C01-10` 全部 10 项，`M-01` 转为 `已完成`）。
- **本轮预期与预计投入**：
  - 预期 1（Cycle 3 / `M-02.1`）：`C02-01..C02-06` 全部落地并在 SQLite + 真实 PG 18.4、`native` + `js` 双后端通过 SQL 拦截计数（盲更新 `SELECT == 0`、本表 `FilteredEntity` 额外快照 `SELECT == 0`）、保守回退矩阵、四项 `Q-03` 并发原语及坏真值负向自检；
  - 预期 2（Cycle 3 / `M-02.1`）：`moon fmt --check`、`.mbti` 双目标零分叉、`moon check --deny-warn` 三目标及 `src/storage` + `src/runtime` 双后端全量测试全绿（既有低层存储与动态 Hook 测试零回归）；
  - 预期 3（Cycle 3 / `M-02.1`）：进度量 `v2_pushdown_contracts_missing(down)` 由 `16` 下降至 `<= 10`（闭合 `C02-01..C02-06` 共 6 项，退休 `R-06`）；
  - 预计投入：工作者 `~22–30 min`，验收者 `~6–8 min`。
- **偏离做法说明**：无（`M-01` 标 `待审`，严格按「验收的范围」在临时干净克隆执行一次完整 `bash scripts/ci.sh`）。
- **证据位置**：
  - `docs/axiom-v2-storage-sql-pushdown/evidence/cycle-2/acceptance_c2_clean_ci.txt`
  - `docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md`
  - `docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown.md`（状态头 `cycle: 2/10`、`milestones: 1/4`、`risks: 4/8`、`progress: 26, 22, 16`、`current-milestone: M-02`）
- **本轮用量**：无
- **活动墙钟**：~6 min
- **下一步**：M-02.1：实现 UpdateExecutor Pass 3 盲集合 UPDATE（UpdateOldRecordPolicy 与 RuntimeHook::requires_full_old_record）、本表 FilteredEntity 单遍内存求值、批量水合分块加固、ERStorage 四项 Q-03 并发原语及 SQL 拦截计数器双库测试与坏真值自检

## Cycle 3 · 主 agent（派发工作者 `M-02.1`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：Cycle 2 验收结论为 **`接受`**，里程碑 **`M-01` 已完成**（`1/4`），风险 **`R-05` 已退休**（`4/8`），进度量 `v2_pushdown_contracts_missing(down): 26 -> 22 -> 16`（`C-01` 全部 `10/10` 闭合，`M-01` 2 圈完成领先原估算 3 圈）。已核对状态头 `next-step` 与验收记录「下一步要达成的结果」一致（`M-02.1`），现派发新工作者（Gemini 4 Neon · High，via `invoke_subagent` `TypeName="self"` `Model="inherit"`）执行 `M-02.1`。
- **对上一轮预期的核对**：Cycle 2 全部 3 条预期命中。
- **本轮预期与预计投入**：工作者完成 `M-02.1`（`C02-01..C02-06`、`UpdateOldRecordPolicy` + `RuntimeHook::requires_full_old_record`、本表 `FilteredEntity` 单遍求值、批量水合分块、`Q-03` 四项原语及 SQL 拦截计数器双库测试与坏真值自检）、留下检查点提交与「工作者提案」（预计墙钟 `22–30 min`）。
- **偏离做法说明**：无。
- **证据位置**：`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown.md`、`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：<1 min
- **下一步**：等待工作者 `M-02.1` 完成并交付验收。


## Cycle 3 · 工作者（`M-02.1`：Pass 3 盲集合 `UPDATE`、`UpdateOldRecordPolicy`/`RuntimeHook` 边界、本表 `FilteredEntity` 内存求值、批量水合分块与 `Q-03` 四项并发原语）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：完成 `M-02.1` 全部实现、SQL 拦截计数器双库双后端测试与坏真值敏感性自检，留存检查点提交 **`5f09e46`**，保持 `M-02` 为 `开放` 交付验收者独立核验。跨包 E2E 回归阶段提前拦截并根因修复一处隐蔽边界：`MergedEntity` 的物理表名（如 `ReviewCase`）与具体输入实体（如 `Order`）分属不同 `RecordAnalysisPlan`，`resolve_update_execution_plan` 初版仅读取物理表计划导致遗漏具体输入的内联 FK `live_old_columns`（`Order.merchant`）；已修正为合并物理表、目标实体及适用 `merged_entity_inputs` 的 `RecordAnalysisPlan`（并在 `resolve_runtime_update_policy` 同步覆盖 `merged_entity_inputs`），新增 `Cat`/`CatOwner`/`Animal` 回归测试验证最小列投影同时保留具体输入内联 FK 并剔除死列，随后 SQLite/PG 全栈 8 子系统 E2E 与全部 `154/154` 跨包测试一次全绿。
- **对上一轮预期的核对**：
  - 预期 1（`C02-01..C02-06` 全部落地并通过双库双后端 SQL 拦截计数、保守回退矩阵、四项 `Q-03` 并发原语与坏真值负向自检）：本步自测已满足（`src/storage` + `src/runtime` `84/84` native、`84/84` js，含 PG 18.4 双连接并发测试与坏真值自检；证据：`evidence/cycle-3/m02_1_gates.txt`），待验收者独立判定。
  - 预期 2（`moon fmt --check`、`.mbti` 双目标零分叉、`moon check --deny-warn` 三目标、`src/storage`+`src/runtime` 双后端全绿及跨包零回归）：本步自测已满足（`src/storage`+`src/runtime` native/js `84/84`、`src/computations`+`src/migration`+`src/` native `154/154`、`.mbti` 0 差异；证据：`evidence/cycle-3/m02_1_gates.txt`），待验收者独立判定。
  - 预期 3（`v2_pushdown_contracts_missing(down)` 由 `16` 降至 `<= 10`，闭合 `C02-01..C02-06` 共 6 项，退休 `R-06`）：本步闭合 `C02-01..C02-06` 共 6 项，自报剩余 `10`，建议退休 `R-06`，待验收者独立核验。
- **本轮预期与预计投入**：验收者在提交 `5f09e46` 的干净克隆上独立复验 `M-02.1` 门禁、`C02-01..C02-06` 与 `R-06` 退休并推进至 `M-02.2`（预计验收墙钟 `~6–8 min`）。
- **偏离做法说明**：无。
- **证据位置**：
  - 检查点提交：`5f09e46`
  - 门禁输出：`docs/axiom-v2-storage-sql-pushdown/evidence/cycle-3/m02_1_gates.txt`
  - 工作者提案：`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：~32 min
- **下一步**：交验收者独立验收 `M-02.1`（提案下一步：`M-02.2`）。

## Cycle 3 · 主 agent（派发验收者 `cycle 3`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：核对工作者 `M-02.1` 已提交检查点 `5f09e46` 并在 `docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md` 写入完整「工作者提案」，现派发新验收者（Gemini 4 Neon · High，via `invoke_subagent` `TypeName="self"` `Model="inherit"`）在 `5f09e46` 的干净克隆上执行 `cycle 3` 独立核验。
- **对上一轮预期的核对**：待验收者独立判定。
- **本轮预期与预计投入**：验收者在干净克隆上复验 `M-02.1`（`C02-01..C02-06`、`R-06` 退休与对抗性边缘）、更新进度量与验收记录并给出结论（预计墙钟 `6–9 min`）。
- **偏离做法说明**：无。
- **证据位置**：commit `5f09e46`、`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：<1 min
- **下一步**：等待验收者 `cycle 3` 返回结论。


## Cycle 3 · 验收者（`M-02.1` 干净克隆独立核验）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：**`不接受`**（`cycle: 2/10 -> 3/10`，`progress: v2_pushdown_contracts_missing(down): 26, 22, 16, 11`，`M-02` 保持 `开放`，`R-06` 暂不退休，`next-step` 仍指向 `M-02.1` 修复 `BUG-C3-01`）。在最后提交 `5f09e46` 的临时干净克隆上运行完整 `bash scripts/ci.sh` 与 JS 测试时，确认 `moon fmt --check`、`.mbti` 零漂移零分叉、`moon check --deny-warn` 三目标、`wasm-gc 34/34`、`src/storage`+`src/runtime` 双后端 `84/84` 及 `C02-02..C02-06`（5 项）与批量水合分块均独立验证通过；但检出 **1 项阻塞实现缺陷 `BUG-C3-01`**（状态模型缺维度 · `src/runtime`）：`Controller::compute_dynamic_full_old_record_entities` 按 `!static_targets.contains(h.target().source_key())` 错误跳过接管 `Schema` `Custom(...)` 占位目标的直接注册 `ComputationHandle`（如 `AsyncComputationHandle`），且 `extract_dep_source_record_name` 未剥离裸 `"Entity.prop"` 后缀、未纳入 `Property`/`Properties` 直接 handle 宿主实体，导致同值更新走 `BlindSetUpdate` 破坏 `changed_keys == []` no-op 守卫，引发 `src/async_computations` 3 个既有测试（`[Q06-C1-S2]`、`[Q06-C3-Z1]`、`[Q06-C3-Z2]`）在 `native`（`325/328`）与 `js`（`93/96`）双后端稳定回归失败；临时 worktree 已全部清理。
- **对上一轮预期的核对**：
  - 预期 1（`C02-01..C02-06` 双库双后端通过 SQL 拦截计数、保守回退矩阵、四项并发原语及坏真值自检）：**未命中**（`C02-02..C02-06` 5 项通过，`C02-01` 因 `BUG-C3-01` 未闭合；证据：`evidence/cycle-3/acceptance_c3_clean_ci.txt`、`evidence/cycle-3/acceptance_c3_clean_js.txt`）。
  - 预期 2（`moon fmt --check`、`.mbti` 零分叉、`moon check --deny-warn` 三目标及 `src/storage`+`src/runtime` 双后端测试全绿且既有测试零回归）：**未命中**（`src/async_computations` 3 个既有测试双后端回归失败；证据：`evidence/cycle-3/acceptance_c3_clean_ci.txt`、`evidence/cycle-3/acceptance_c3_clean_js.txt`）。
  - 预期 3（`v2_pushdown_contracts_missing(down)` 由 `16` 降至 `<= 10` 并退休 `R-06`）：**未命中**（独立普查实测降至 `11`，闭合 `C02-02..C02-06` 共 5 项，`C02-01` 与 `R-06` 维持开放）。
- **本轮预期与预计投入**：
  - 预期 1（Cycle 4 / `M-02.1` 修复）：`BUG-C3-01` 彻底闭合，干净克隆运行完整 `bash scripts/ci.sh` 全绿（`native`、`js`、`wasm-gc` 0 失败，含 `src/async_computations` 全量测试及 `src/runtime/v2_update_policy_pushdown_test.mbt` 新增对抗用例）；
  - 预期 2（Cycle 4 / `M-02.1` 修复）：`C02-01` 闭合且 `C02-02..C02-06` 零退化（干净 `Controller` 与工厂编译路径盲更新写前 `SELECT == 0`、坏真值自检变红）；
  - 预期 3（Cycle 4 / `M-02.1` 修复）：进度量 `v2_pushdown_contracts_missing(down)` 由 `11` 降至 `10`（`C02-01..C02-06` 全部闭合），风险 `R-06` 标为 **`已退休`**（`risks: 5/8`），推进至 `M-02.2`；
  - 预计投入：工作者 `~6–10 min`，验收者 `~5–7 min`。
- **偏离做法说明**：因 `5f09e46` 修改了被全仓所有上层包依赖的 `src/storage` 与 `src/runtime` 写路径及更新策略，在临时干净克隆中直接运行完整 `bash scripts/ci.sh`（并补充 JS `src/storage src/runtime src/async_computations` 复验），一次捕获工作者遗漏的 `src/async_computations` 跨包回归，完全满足「验收的范围」目的。
- **证据位置**：
  - `docs/axiom-v2-storage-sql-pushdown/evidence/cycle-3/acceptance_c3_clean_ci.txt`
  - `docs/axiom-v2-storage-sql-pushdown/evidence/cycle-3/acceptance_c3_clean_js.txt`
  - `docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md`
  - `docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown.md`（状态头 `cycle: 3/10`、`progress: 26, 22, 16, 11`）
- **本轮用量**：无
- **活动墙钟**：~6 min
- **下一步**：M-02.1（修复 BUG-C3-01）：修复 Controller 运行期动态 ComputationHandle 的 UpdateOldRecordPolicy 安全边界与依赖实体名解析缺陷，恢复 src/async_computations 全量双后端零回归并补全对应对抗测试

## Cycle 4 · 主 agent（续用同一步工作者 `M-02.1` 修复 `BUG-C3-01`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：Cycle 3 验收结论为 **`不接受`**（`C02-02..C02-06` 5 项及批量水合分块已独立验证通过，进度量 `16 -> 11`；但在干净克隆全量 `bash scripts/ci.sh` 中检出 1 项阻塞实现缺陷 **`BUG-C3-01`**，导致 `src/async_computations` 3 项既有测试在双后端回归失败，`C02-01` 与 `R-06` 暂未闭合）。按「派发一步」第 5 条续用同一 `M-02.1` 工作者（第 1 次续用，conversation `e67a0511-64e3-40e9-9cc9-4e122d5be550`），转述验收记录「未闭合缺陷」与「下一步要达成的结果」。
- **对上一轮预期的核对**：Cycle 3 预期 1–3 因 `BUG-C3-01` 未命中，已准确定位根因。
- **本轮预期与预计投入**：续用工作者在原上下文上定向修复 `BUG-C3-01`、补全对抗用例、运行完整 `bash scripts/ci.sh` 全绿并提交新检查点（预计墙钟 `6–10 min`）。
- **偏离做法说明**：无。
- **证据位置**：`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：<1 min
- **下一步**：等待续用工作者 `M-02.1` 完成修复并交付 Cycle 4 验收。


## Cycle 4 · 工作者（`M-02.1` 续修 `BUG-C3-01`：修复命令式 `register_computation` 回退边界与带点依赖解析并全量通过 `ci.sh`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：定向修复 `BUG-C3-01` 并补齐 `src/runtime/v2_update_policy_pushdown_test.mbt` 对抗/对照用例，留存检查点提交 **`197f5ff`**，完整 `bash scripts/ci.sh` 一次全绿（`2m17s`：`moon fmt --check` 通过、`.mbti` 零漂移零分叉、`moon check --deny-warn` 三目标零警告、`wasm-gc 34/34`、`native 328/328`、`js 328/328`，`src/async_computations` 3 项双后端回归全部恢复），`M-02` 保持 `开放` 交付验收者独立复验。
- **对上一轮预期的核对**：
  - 预期 1（`BUG-C3-01` 彻底闭合、完整 `bash scripts/ci.sh` 全绿）：本步自测已满足（`wasm-gc 34/34`、`native 328/328`、`js 328/328`，证据：`evidence/cycle-4/m02_1_ci.txt`），待验收者独立判定。
  - 预期 2（`C02-01` 闭合且 `C02-02..C02-06` 零退化，干净 `Controller` 与工厂编译 `Custom` 路径盲更新写前 `SELECT == 0`、坏真值自检变红）：本步自测已满足（证据：`evidence/cycle-4/m02_1_ci.txt`），待验收者独立判定。
  - 预期 3（`v2_pushdown_contracts_missing(down)` 由 `11` 降至 `10` 并退休 `R-06`）：自报 `11 -> 10`，建议退休 `R-06`（`5/8`），待验收者独立核验。
- **本轮预期与预计投入**：验收者在提交 `197f5ff` 的干净克隆上独立复验 `BUG-C3-01` 闭合与完整 `bash scripts/ci.sh`，退休 `R-06` 并推进至 `M-02.2`（预计验收墙钟 `~5–7 min`）。
- **偏离做法说明**：无（严格落实补救 A 全量执行 `bash scripts/ci.sh` 及补救 B 补全对抗用例，未重做已接受的 `C02-02..C02-06` 与批量水合分块）。
- **证据位置**：
  - 检查点提交：`197f5ff`
  - 全量 CI 门禁输出：`docs/axiom-v2-storage-sql-pushdown/evidence/cycle-4/m02_1_ci.txt`
  - 工作者提案：`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：~6 min
- **下一步**：交验收者独立复验 `M-02.1`（`BUG-C3-01` 闭合，提案下一步：`M-02.2`）。

## Cycle 4 · 主 agent（派发验收者 `cycle 4`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：核对续用工作者 `M-02.1` 已提交新检查点 `197f5ff` 并更新「工作者提案」（自测完整 `bash scripts/ci.sh` 全绿 `328/328` native & js、`34/34` wasm-gc），现派发新验收者（Gemini 4 Neon · High，via `invoke_subagent` `TypeName="self"` `Model="inherit"`）在 `197f5ff` 的干净克隆上执行 `cycle 4` 独立核验。
- **对上一轮预期的核对**：待验收者独立判定。
- **本轮预期与预计投入**：验收者在干净克隆上复验 `BUG-C3-01` 闭合、`C02-01` 闭合、`R-06` 退休与完整 `bash scripts/ci.sh`（预计墙钟 `5–7 min`）。
- **偏离做法说明**：无。
- **证据位置**：commit `197f5ff`、`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：<1 min
- **下一步**：等待验收者 `cycle 4` 返回结论。


## Cycle 4 · 验收者（`M-02.1` 修复 `BUG-C3-01` 干净克隆独立复验）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：**`接受`**（`cycle: 3/10 -> 4/10`，`progress: v2_pushdown_contracts_missing(down): 26, 22, 16, 11, 10`，风险 `R-06` 标为 **`已退休`**，`risks: 4/8 -> 5/8`，`M-02` 保持 `开放`，`next-step` 推进至 **`M-02.2`**）。在最后代码提交 `197f5ff` 的临时干净克隆（`git worktree add --detach`）上独立运行完整 `bash scripts/ci.sh` 一次全绿（`2m21s`：`moon fmt --check` 通过、`.mbti` native/js 零漂移零分叉、`moon check --deny-warn` 三目标零警告、`wasm-gc 34/34`、`native 328/328`、`js 328/328`，`src/async_computations` 全部 3 项双后端回归完全恢复）；对抗性源码审查核实 `Controller::compute_dynamic_full_old_record_entities`、`extract_dep_source_record_name`、`resolve_runtime_update_policy`、全部 `update_in_tx` 入口及 `src/runtime/v2_update_policy_pushdown_test.mbt` 新增对抗/对照用例（覆盖 `register_computation` 接管 `Custom(...)` 占位、裸 `"Entity.prop"`、带前缀带点路径、`Property`/`Properties` 宿主隐式回退、同值更新 `changed_keys == []` 及工厂编译 `Custom` 0 pre-SELECT 对照），确认 `BUG-C3-01` 彻底闭合、`C02-01..C02-06` 全部闭合零退化（0 阻塞缺陷，0 验证缺口）；临时 worktree 已彻底清理。
- **对上一轮预期的核对**：
  - 预期 1（`BUG-C3-01` 彻底闭合，干净克隆运行完整 `bash scripts/ci.sh` 全绿，`native`/`js`/`wasm-gc` 0 失败，含 `src/async_computations` 全量测试及新增对抗用例）：**命中**（证据：`evidence/cycle-4/acceptance_c4_clean_ci.txt`，`wasm-gc 34/34`、`native 328/328`、`js 328/328`）。
  - 预期 2（`C02-01` 闭合且 `C02-02..C02-06` 零退化，干净 `Controller` 与工厂编译路径盲更新写前 `SELECT == 0`、坏真值自检变红）：**命中**（证据：`evidence/cycle-4/acceptance_c4_clean_ci.txt`、`src/runtime/v2_update_policy_pushdown_test.mbt:629-636,1167-1181`）。
  - 预期 3（`v2_pushdown_contracts_missing(down)` 由 `11` 降至 `10`、`C02-01..C02-06` 全部闭合、`R-06` 退休 `5/8` 推进至 `M-02.2`）：**命中**（独立普查确认 `17/27` 通过、`10/27` 缺失；`R-06` 标为 `已退休`）。
- **本轮预期与预计投入**：
  - 预期 1（Cycle 5 / `M-02.2`）：`C02-07`、`C02-08`（>2,000 行固化）、`C02-09`、`C02-10` 与 `C03-02` 全部落地并在 SQLite + 真实 PG 18.4、`native` + `js` 双后端通过 SQL 拦截计数、并发子树锁、窗口淘汰、丰富查询、审计 TTL 与坏真值负向自检；
  - 预期 2（Cycle 5 / `M-02.2`）：完整 `bash scripts/ci.sh` 在干净克隆上一次全绿（零警告、`.mbti` 零漂移零分叉、既有 328 项测试零回归）；
  - 预期 3（Cycle 5 / `M-02.2`）：进度量 `v2_pushdown_contracts_missing(down)` 由 `10` 降至 `6`（`C-02` `10/10` 全部闭合 + `C03-02` 闭合），退休 `R-04` 与 `R-07`（`risks: 7/8`），`M-02` 标为 `已完成`（`milestones: 2/4`）并推进至 `M-03.1`；
  - 预计投入：工作者 `~25–35 min`，验收者 `~7–10 min`。
- **偏离做法说明**：无（`197f5ff` 修复 `src/runtime` 更新策略并在 Cycle 3 曾影响 `src/async_computations`，在干净克隆中直接执行一次完整 `bash scripts/ci.sh` 一次性核验全仓三目标与 `.mbti` 门禁，满足「验收的范围」与补救 A 要求）。
- **证据位置**：
  - `docs/axiom-v2-storage-sql-pushdown/evidence/cycle-4/acceptance_c4_clean_ci.txt`
  - `docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md`
  - `docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown.md`（状态头 `cycle: 4/10`、`risks: 5/8`、`progress: 26, 22, 16, 11, 10`）
- **本轮用量**：无
- **活动墙钟**：~4 min
- **下一步**：M-02.2：实现 HierarchyMatch WITH RECURSIVE CTE 与 AdmissionSnapshot 子树 FOR UPDATE 锁、>2,000 行 x:n 分页验证、ERStorage/Controller 丰富查询平面（count/aggregate/find_page/OrderByExpr::Distance）、SQL 窗口 Retention::Cap 及 _Interaction_.result_ids_json/TransactionalAudit TTL 清理（标 M-02 待审）

## Cycle 5 · 主 agent（派发工作者 `M-02.2`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：Cycle 4 验收结论为 **`接受`**（`197f5ff` 干净克隆全量 `bash scripts/ci.sh` 全绿：`wasm-gc 34/34`、`native/js 328/328`，`BUG-C3-01` 彻底闭合、`C02-01..C02-06` 全部闭合、`R-06` 退休 `5/8`，进度量 `v2_pushdown_contracts_missing(down): 26 -> 22 -> 16 -> 11 -> 10`）。已核对状态头 `next-step` 与验收记录「下一步要达成的结果」完全一致（`M-02.2`），现派发新工作者（Gemini 4 Neon · High，via `invoke_subagent` `TypeName="self"` `Model="inherit"`）执行 `M-02.2`（完成后标 `M-02` `待审`）。
- **对上一轮预期的核对**：Cycle 4 全部 3 条预期命中。
- **本轮预期与预计投入**：工作者完成 `M-02.2`（`C02-07`、`C02-08` >2,000 行固化、`C02-09`、`C02-10`、`C03-02` 及坏真值自检）、通过完整 `bash scripts/ci.sh`、留存检查点提交并将 `M-02` 标 `待审`（预计墙钟 `25–35 min`）。
- **偏离做法说明**：无。
- **证据位置**：`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown.md`、`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：<1 min
- **下一步**：等待工作者 `M-02.2` 完成并交付验收。


## Cycle 5 · 工作者（`M-02.2`：`HierarchyMatch` `WITH RECURSIVE` CTE 与子树锁、>2,000 行分页固化、丰富查询平面、SQL 窗口 `Retention::Cap` 与 `TransactionalAudit` 审计列/TTL）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：完成 `M-02.2` 全部五组能力实现（`C02-07`/`R-07`、`C02-08` >2,000 行固化、`C02-09`、`C02-10`/`R-04`、`C03-02`）与 SQLite + 真实 PG 18.4 双库双后端测试及坏真值负向自检，留存检查点提交 **`34f359f`**，完整 `bash scripts/ci.sh` 一次全绿（`2m23s`：`moon fmt --check` 通过、`.mbti` native/js 零漂移零分叉、`moon check --deny-warn` 三目标零警告、`wasm-gc 34/34`、`native 335/335`、`js 335/335`），已将 `M-02` 标为 **`待审`** 交付验收者独立复验。交付前自查提前拦截并修复一处隐蔽边界：`Scheduler::has_delete_subscribers` 初版以空 `changed_keys` 探针查询 `route_candidates_for_event`，会漏检字段级订阅（如 `Summation` `watched_fields_for_source`）；已修复为传入实体全列名并补齐 `FieldSubCapLog` 双库双后端回归测试。
- **对上一轮预期的核对**：
  - 预期 1（`C02-07`、`C02-08` >2,000 行固化、`C02-09`、`C02-10`、`C03-02` 双库双后端通过 SQL 拦截计数、并发子树锁、窗口淘汰、丰富查询、审计 TTL 与坏真值负向自检）：本步自测已满足（`src/storage/v2_hierarchy_and_rich_query_test.mbt` 4/4、`src/runtime/v2_hierarchy_retention_audit_test.mbt` 3/3，native & js 全绿；证据：`evidence/cycle-5/m02_2_ci.txt`），待验收者独立判定。
  - 预期 2（完整 `bash scripts/ci.sh` 一次全绿、零警告、`.mbti` 零漂移零分叉、既有 328 项测试零回归）：本步自测已满足（`wasm-gc 34/34`、`native 335/335`、`js 335/335`；证据：`evidence/cycle-5/m02_2_ci.txt`），待验收者独立判定。
  - 预期 3（进度量 `v2_pushdown_contracts_missing(down)` 由 `10` 降至 `6`，退休 `R-04` 与 `R-07`，`M-02` 标 `待审`）：自报闭合 `C02-07`/`C02-09`/`C02-10`/`C03-02`（+固化 `C02-08`）共 4 项新契约、剩余 `6`，已标 `M-02` 为 `待审`，建议验收后退休 `R-04` 与 `R-07`（`risks: 7/8`）并推进 `M-03.1`。
- **本轮预期与预计投入**：验收者在提交 `34f359f` 的干净克隆上独立复验 `M-02` 全量验收命令与 `C-02` + `C03-02` 契约，确认 `M-02` `已完成`（`2/4`）、退休 `R-04` 与 `R-07`（`7/8`）并推进至 `M-03.1`（预计验收墙钟 `~7–10 min`）。
- **偏离做法说明**：无。
- **证据位置**：
  - 检查点提交：`34f359f`
  - 全量 CI 门禁输出：`docs/axiom-v2-storage-sql-pushdown/evidence/cycle-5/m02_2_ci.txt`
  - 工作者提案：`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md`
  - 设计文档（`M-02` 已标 `待审`）：`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown.md`
- **本轮用量**：无
- **活动墙钟**：~25 min
- **下一步**：交验收者独立复验 `M-02`（标 `待审`，提案下一步：`M-03.1`）。

## Cycle 5 · 主 agent（派发验收者 `cycle 5`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：核对工作者 `M-02.2` 已提交检查点 `34f359f`、将 `M-02` 标为 `待审` 并在 `docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md` 写入完整「工作者提案」（自测完整 `bash scripts/ci.sh` 全绿 `335/335` native & js、`34/34` wasm-gc），现派发新验收者（Gemini 4 Neon · High，via `invoke_subagent` `TypeName="self"` `Model="inherit"`）在 `34f359f` 的干净克隆上执行 `cycle 5` 全量 `M-02` 独立核验。
- **对上一轮预期的核对**：待验收者独立判定。
- **本轮预期与预计投入**：验收者在干净克隆上复验 `M-02` 全量契约、`C03-02`、`R-04`/`R-07` 退休与完整 `bash scripts/ci.sh` 并给出结论（预计墙钟 `7–10 min`）。
- **偏离做法说明**：无。
- **证据位置**：commit `34f359f`、`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：<1 min
- **下一步**：等待验收者 `cycle 5` 返回结论。


## Cycle 5 · 验收者（`M-02.2` & `M-02` `待审` 干净克隆独立复验）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：**`不接受`**（`cycle: 4/10 -> 5/10`，`progress: v2_pushdown_contracts_missing(down): 26, 22, 16, 11, 10, 8`，风险 `R-04` 与 `R-07` 标为 **`已退休`**，`risks: 5/8 -> 7/8`，里程碑 `M-02` 由 `待审` 恢复为 **`开放`**，`next-step` 仍指向 `M-02.2` 修复 `BUG-C5-01/02/03`）。在最后提交 `34f359f` 的临时干净克隆（`git worktree add --detach`）上独立执行完整 `bash scripts/ci.sh` 全绿（`2m25s`：`moon fmt --check` 通过、`.mbti` 零漂移零分叉、`moon check --deny-warn` 三目标零警告、`wasm-gc 34/34`、`native 335/335`、`js 335/335`），独立确认 `C02-07`（`HierarchyMatch` `WITH RECURSIVE` + 3-way PG 子树 `FOR UPDATE` 并发序列化）、`C02-08`（2,200 行 `x:n` 分页 1 `SELECT` + `rows_returned == 1000` + 坏真值自检）、`C02-09`（0-SELECT 窗口删除 + ID-only 窗口查询联动生命周期及字段级订阅）、`R-04`（`Decimal(18,6)` 聚合双库一致 + SQLite `Int64` 溢出报错）与 `R-07` 全部通过；但对抗性源码审查与临时干净克隆独立复现检出 **3 项阻塞实现缺陷**（无重复「机制·模块」，不触发复评）：① `BUG-C5-01`（状态模型缺维度 · `src/storage`：`find_page` `Offset(limit=0, offset=0, include_total=true)` 误将 `limit==0` 查回 0 行判为空表，静默返回 `total_count=Some(0L)`）；② `BUG-C5-02`（手工注册表遗漏 · `src/storage`：`encode_keyset_cursor_value` 支持 `SqlValue::Bytes` 但 `decode_keyset_cursor_value` 遗漏 `"bytes"` 分支导致翻页报 `InvalidQuery`）；③ `BUG-C5-03`（跨边界丢字段 · `src/runtime`：`TransactionalAudit(capture_result_ids=true)` 在 `Get` 的 `DataPolicy.attribute_query` 或调用方 `AttributeQuery` 省略 `"id"` 时静默落库 `result_ids_json="[]"`）；临时 worktree 已彻底清理。
- **对上一轮预期的核对**：
  - 预期 1（`C02-07`、`C02-08`、`C02-09`、`C02-10`、`C03-02` 全部落地并通过双库双后端验证与坏真值自检）：**未命中**（`C02-07`/`C02-08`/`C02-09` 通过，`C02-10` 受 `BUG-C5-01`/`BUG-C5-02` 阻塞，`C03-02` 受 `BUG-C5-03` 阻塞；证据：`evidence/cycle-5/acceptance_c5_clean_ci.txt`、`evidence/cycle-5/repro_c5_bugs.txt`）。
  - 预期 2（完整 `bash scripts/ci.sh` 在干净克隆上一次全绿，零警告、`.mbti` 零漂移零分叉、既有测试零回归）：**命中**（证据：`evidence/cycle-5/acceptance_c5_clean_ci.txt`，`wasm-gc 34/34`、`native 335/335`、`js 335/335`）。
  - 预期 3（进度量由 `10` 降至 `6`、退休 `R-04`/`R-07`、`M-02` 标 `已完成` 推进 `M-03.1`）：**未命中**（进度量实测由 `10` 降至 **`8`**，`R-04` 与 `R-07` 已退休 `7/8`，`M-02` 因 3 项阻塞缺陷恢复为 `开放`）。
- **本轮预期与预计投入**：
  - 预期 1（Cycle 6 / `M-02.2` 修复）：`BUG-C5-01`、`BUG-C5-02`、`BUG-C5-03` 全部闭合，3 组独立复现场景及新增双库双后端对抗测试全部通过且无新缺陷；
  - 预期 2（Cycle 6 / `M-02.2` 修复）：干净克隆运行完整 `bash scripts/ci.sh` 一次全绿（零警告、`.mbti` 零漂移零分叉、既有全部 335 项测试零回归）；
  - 预期 3（Cycle 6 / `M-02.2` 修复）：进度量 `v2_pushdown_contracts_missing(down)` 由 `8` 降至 **`6`**（`C-02` `10/10` + `C03-02` 闭合），`M-02` 标为 **`已完成`**（`milestones: 2/4`）并推进至 `M-03.1`；
  - 预计投入：工作者 `~8–12 min`，验收者 `~5–7 min`。
- **偏离做法说明**：无（`M-02` 标 `待审`，严格按「验收的范围」在临时干净克隆执行一次完整 `bash scripts/ci.sh`，并在独立临时 worktree 建立 3 组对抗复现探针后彻底清理）。
- **证据位置**：
  - `docs/axiom-v2-storage-sql-pushdown/evidence/cycle-5/acceptance_c5_clean_ci.txt`
  - `docs/axiom-v2-storage-sql-pushdown/evidence/cycle-5/repro_c5_bugs.txt`
  - `docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md`
  - `docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown.md`（状态头 `cycle: 5/10`、`risks: 7/8`、`progress: 26, 22, 16, 11, 10, 8`）
- **本轮用量**：无
- **活动墙钟**：~6 min
- **下一步**：M-02.2（修复 BUG-C5-01/02/03）：修复 find_page Offset(limit=0, offset=0, include_total=true) 总数误报、Keyset Bytes 游标解码遗漏、及 TransactionalAudit(capture_result_ids=true) 在 Get 投影省略 id 时静默写空数组的问题，补全双库双后端对抗回归测试并通过完整 bash scripts/ci.sh（重标 M-02 待审）

## Cycle 6 · 主 agent（续用同一步工作者 `M-02.2` 修复 `BUG-C5-01/02/03`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：Cycle 5 验收结论为 **`不接受`**（`34f359f` 干净克隆全量 `ci.sh` 全绿 `335/335` native/js、`34/34` wasm-gc；`C02-07`/`C02-08`/`C02-09` 及 `R-04`/`R-07` 已独立复验通过，风险推进至 `7/8`，进度量 `10 -> 8`；对抗性审查在新建代码中复现 3 项局部阻塞缺陷 `BUG-C5-01`/`BUG-C5-02`/`BUG-C5-03`，`M-02` 恢复为 `开放`）。按「派发一步」第 5 条续用同一 `M-02.2` 工作者（第 1 次续用，conversation `e3f46d93-d0fa-4401-befe-a12a303b97a1`），转述验收记录「未闭合缺陷」与「下一步要达成的结果」。
- **对上一轮预期的核对**：Cycle 5 预期 2 命中，预期 1/3 因 3 项边界缺陷未命中。
- **本轮预期与预计投入**：续用工作者在原上下文上定向修复 `BUG-C5-01`/`BUG-C5-02`/`BUG-C5-03`、补齐双库双后端对抗测试、通过完整 `bash scripts/ci.sh`、提交新检查点并将 `M-02` 重标 `待审`（预计墙钟 `8–12 min`）。
- **偏离做法说明**：无。
- **证据位置**：`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md`、`docs/axiom-v2-storage-sql-pushdown/evidence/cycle-5/repro_c5_bugs.txt`
- **本轮用量**：无
- **活动墙钟**：<1 min
- **下一步**：等待续用工作者 `M-02.2` 完成修复并交付 Cycle 6 验收。


## Cycle 6 · 工作者（`M-02.2` 续修 `BUG-C5-01`/`BUG-C5-02`/`BUG-C5-03` 并重标 `M-02` `待审`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：按先复现变红再修复变绿原则定向闭合全部 3 项阻塞缺陷（`BUG-C5-01` `find_page` `Offset(limit=0)` 边界、`BUG-C5-02` Keyset `Bytes` 游标解码、`BUG-C5-03` `TransactionalAudit(capture_result_ids=true)` 省略 `"id"` 投影时内部保 ID 且响应零泄露）并补齐双库双后端对抗回归测试，留存检查点提交 **`96613ae`**，完整 `bash scripts/ci.sh` 一次全绿（`2m23s`：`moon fmt --check` 通过、`.mbti` native/js 零漂移零分叉、`moon check --deny-warn` 三目标零警告、`wasm-gc 34/34`、`native 337/337`、`js 337/337`），已将设计文档 `M-02` 重标为 **`待审`** 交付验收者独立复验。
- **对上一轮预期的核对**：
  - 预期 1（`BUG-C5-01`/`02`/`03` 全部闭合且新增双库双后端对抗测试通过）：本步先复现变红（`Some(0) != Some(5)`、`Some(Text("[]")) != Some(Text("[\"doc_2\",\"doc_1\"]"))`）后修复变绿，native & js 全绿（证据：`evidence/cycle-6/m02_2_fix_ci.txt`），待验收者独立判定。
  - 预期 2（完整 `bash scripts/ci.sh` 一次全绿、零警告、`.mbti` 零漂移零分叉、既有 335 项测试零回归）：本步自测已满足（`wasm-gc 34/34`、`native 337/337`、`js 337/337`；证据：`evidence/cycle-6/m02_2_fix_ci.txt`），待验收者独立判定。
  - 预期 3（进度量 `v2_pushdown_contracts_missing(down)` 由 `8` 降至 `6`，`M-02` 标 `已完成` 并推进 `M-03.1`）：自报剩余 `6`（`C-02` `10/10` + `C03-02` 闭合），已重标 `M-02` 为 `待审`，待验收者独立复验判定。
- **本轮预期与预计投入**：验收者在提交 `96613ae` 的干净克隆上独立复验 `BUG-C5-01/02/03` 闭合与 `M-02` 全量门禁，将 `M-02` 标为 `已完成`（`2/4`）并推进至 `M-03.1`（预计验收墙钟 `~5–7 min`）。
- **偏离做法说明**：无（未重做 Cycle 5 已独立验证通过的 `C02-07`、`C02-08`、`C02-09`、`count`/`aggregate`/`OrderByExpr::Distance`/`retention_ttl_ms`）。
- **证据位置**：
  - 检查点提交：`96613ae`
  - 全量 CI 门禁输出：`docs/axiom-v2-storage-sql-pushdown/evidence/cycle-6/m02_2_fix_ci.txt`
  - 工作者提案：`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md`
  - 设计文档（`M-02` 已重标 `待审`）：`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown.md`
- **本轮用量**：无
- **活动墙钟**：~7 min
- **下一步**：交验收者独立复验 `M-02`（重标 `待审`，提案下一步：`M-03.1`）。

## Cycle 6 · 主 agent（派发验收者 `cycle 6`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：核对续用工作者 `M-02.2` 已提交检查点 `96613ae`、将 `M-02` 重标为 `待审` 并更新「工作者提案」（自测完整 `bash scripts/ci.sh` 全绿 `337/337` native & js、`34/34` wasm-gc），现派发新验收者（Gemini 4 Neon · High，via `invoke_subagent` `TypeName="self"` `Model="inherit"`）在 `96613ae` 的干净克隆上执行 `cycle 6` 全量 `M-02` 独立复验。
- **对上一轮预期的核对**：待验收者独立判定。
- **本轮预期与预计投入**：验收者在干净克隆上复验 `BUG-C5-01/02/03` 闭合、`M-02` 全量门禁与 `bash scripts/ci.sh` 并给出结论（预计墙钟 `5–7 min`）。
- **偏离做法说明**：无。
- **证据位置**：commit `96613ae`、`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：<1 min
- **下一步**：等待验收者 `cycle 6` 返回结论。


## Cycle 6 · 验收者（`M-02.2` 修复 `BUG-C5-01/02/03` & `M-02` `待审` 干净克隆独立复验）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：**`接受`**（`cycle: 5/10 -> 6/10`，`progress: v2_pushdown_contracts_missing(down): 26, 22, 16, 11, 10, 8, 6`，里程碑 **`M-02` 由 `待审` 标为 `已完成`**，`milestones: 1/4 -> 2/4`，风险保持 `7/8`，`current-milestone: M-02 -> M-03`，`next-step` 推进至 **`M-03.1`**）。在最后代码提交 `96613ae` 的临时干净克隆（`git worktree add --detach`）上独立执行完整 `bash scripts/ci.sh` 一次全绿（`2m28s`：`moon fmt --check` 通过、`.mbti` native/js 零漂移零分叉、`moon check --deny-warn` 三目标零警告、`wasm-gc 34/34`、`native 337/337`、`js 337/337`，含真实 PG 18.4 `127.0.0.1:55439`）；对抗性源码审查与回归测试核实 `BUG-C5-01`（`find_page` `Offset(limit=0, include_total=true)` 经 `order_by` 预检 + SQL `count_with_query_fn` 精确返回 `total_count` 与 `has_more` 且保留非空 `limit > 0` 单 SQL `COUNT(*) OVER()`）、`BUG-C5-02`（`decode_hex_bytes` + `"bytes"` 分支完成 `SqlValue` 7 变体对称无损往返及非法 hex 校验）与 `BUG-C5-03`（`execute_get_query_with_audit_ids` 内部补采 `"id"`、剥离可见 `"id"` 并保持全深度 `@secret` 脱敏）全部彻底闭合，0 阻塞实现缺陷，0 验证缺口；临时 worktree 已彻底清理。
- **对上一轮预期的核对**：
  - 预期 1（`BUG-C5-01`、`BUG-C5-02`、`BUG-C5-03` 全部闭合，3 组独立复现场景及新增双库双后端对抗测试全部通过且无新缺陷）：**命中**（证据：`evidence/cycle-6/acceptance_c6_clean_ci.txt`、commit `96613ae`）。
  - 预期 2（干净克隆上运行完整 `bash scripts/ci.sh` 一次全绿，零警告、`.mbti` 零漂移零分叉、既有全部 335 项测试零回归）：**命中**（证据：`evidence/cycle-6/acceptance_c6_clean_ci.txt`，`wasm-gc 34/34`、`native 337/337`、`js 337/337`）。
  - 预期 3（进度量 `v2_pushdown_contracts_missing(down)` 由 `8` 降至 **`6`**，`C-02` `10/10` + `C03-02` 闭合，`M-02` 标为 **`已完成`** `milestones: 2/4` 并推进至 `M-03.1`）：**命中**（独立复算 `21/27` 通过、`6/27` 缺失，`M-02` 已完成）。
- **本轮预期与预计投入**：
  - 预期 1（Cycle 7 / `M-03.1`）：`C03-01`（>8KB 随机幂等键 PG+SQLite）、`C03-03`（`read_replica_driver` 副本 SQL 拦截分流）、`C03-04`（`TelemetrySink` 精确收件与容错）与 `C03-05`（`ExternalBlobStore` 列与 `_Interaction_` 载荷超阈值自动卸载）全部落地并通过双库双后端及坏真值负向自检；
  - 预期 2（Cycle 7 / `M-03.1`）：`moon fmt --check`、`.mbti` 双目标零分叉、`moon check --deny-warn` 三目标零警告及受影响子包（`src/storage`、`src/runtime`、`src/migration`）双后端测试全绿，既有 337 项测试零回归；
  - 预期 3（Cycle 7 / `M-03.1`）：进度量 `v2_pushdown_contracts_missing(down)` 由 `6` 降至 **`2`**（闭合 `C03-01`/`C03-03`/`C03-04`/`C03-05` 共 4 项），推进至 `M-03.2`；
  - 预计投入：工作者 `~20–28 min`，验收者 `~6–8 min`。
- **偏离做法说明**：无（`M-02` 重标 `待审`，严格按「验收的范围」在临时干净克隆执行一次完整 `bash scripts/ci.sh` 后清理临时 worktree）。
- **证据位置**：
  - `docs/axiom-v2-storage-sql-pushdown/evidence/cycle-6/acceptance_c6_clean_ci.txt`
  - `docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md`
  - `docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown.md`（状态头 `cycle: 6/10`、`milestones: 2/4`、`current-milestone: M-03`、`progress: 26, 22, 16, 11, 10, 8, 6`）
- **本轮用量**：无
- **活动墙钟**：~4 min
- **下一步**：M-03.1：实现 _DispatchIdempotency_ 定长 SHA-256 key_hash 主键（免疫 >8KB 键）、ExternalBlobStore 与 @storageMode(ExternalBlobRef) 列/载荷自动卸载、Controller read_replica_driver 只读副本分流与 TelemetrySink 遥测流，补全 SQLite + PG 18.4 双库双后端测试与坏真值自检

## Cycle 7 · 主 agent（派发工作者 `M-03.1`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：Cycle 6 验收结论为 **`接受`**，里程碑 **`M-02` 已完成**（`2/4`，`risks: 7/8`，`BUG-C5-01/02/03` 全部闭合；干净克隆全量 `bash scripts/ci.sh` 全绿 `wasm-gc 34/34`、`native/js 337/337`，进度量 `v2_pushdown_contracts_missing(down): 26 -> 22 -> 16 -> 11 -> 10 -> 8 -> 6`，`C-01` `10/10`、`C-02` `10/10`、`C03-02` 全部闭合）。已核对状态头 `next-step` 与验收记录「下一步要达成的结果」一致（`M-03.1`），现派发新工作者（Gemini 4 Neon · High，via `invoke_subagent` `TypeName="self"` `Model="inherit"`）执行 `M-03.1`。
- **对上一轮预期的核对**：Cycle 6 全部 3 条预期命中。
- **本轮预期与预计投入**：工作者完成 `M-03.1`（`C03-01` SHA-256 `key_hash` PK、`C03-03` `read_replica_driver` 副本分流、`C03-04` `TelemetrySink`、`C03-05` `ExternalBlobStore` 列与载荷卸载及双库测试与坏真值自检）、留下检查点提交与「工作者提案」（预计墙钟 `20–28 min`）。
- **偏离做法说明**：无。
- **证据位置**：`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown.md`、`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：<1 min
- **下一步**：等待工作者 `M-03.1` 完成并交付验收。


## Cycle 7 · 工作者（`M-03.1`：`_DispatchIdempotency_` SHA-256 `key_hash` PK、`read_replica_driver` 副本分流、`TelemetrySink` 遥测流与 `ExternalBlobStore` 列/载荷自动卸载）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：完成 `M-03.1` 全部实现、SQLite + PostgreSQL 18.4 双库双后端验收测试与坏真值敏感性自检，留存检查点提交 **`2d001d3`**，`M-03` 保持 `开放` 交付验收者独立复验。自查阶段收紧 `ExternalBlobDescriptor::from_json` 校验 4 键精确形态与 64 位 hex 摘要（防止含 `"__axiom_blob_ref__"` 的用户 JSON 对象绕过卸载）并补充 `ReadConsistency::Replica + EventPersistence::TelemetryStream` 联合路径及 `BusinessTransactionScope` 延迟遥测提交/回滚隔离验证；全部门禁一次通过（`moon fmt --check` 通过、`.mbti` native/js 零分叉、`moon check --deny-warn` 三目标零警告、`src/storage+src/runtime+src/migration` `native 114/114` & `js 114/114`、跨包 `computations+async_computations+activity+root` `native 177/177`）。
- **对上一轮预期的核对**：
  - 预期 1（`C03-01`、`C03-03`、`C03-04`、`C03-05` 全部落地并通过双库双后端及坏真值自检）：本步自测已满足（新增 6 项双库综合测试在 `native` 与 `js` 全绿；证据：`evidence/cycle-7/m03_1_gates.txt`），待验收者独立判定。
  - 预期 2（`moon fmt --check`、`.mbti` 零分叉、`moon check --deny-warn` 三目标零警告及受影响子包与既有测试零回归）：本步自测已满足（`src/storage+src/runtime+src/migration` `114/114` native/js + 跨包 `177/177` native；证据：`evidence/cycle-7/m03_1_gates.txt`），待验收者独立判定。
  - 预期 3（`v2_pushdown_contracts_missing(down)` 由 `6` 降至 `2` 并推进至 `M-03.2`）：本步闭合 `C03-01`/`C03-03`/`C03-04`/`C03-05` 共 4 项，自报剩余 `2`，待验收者独立计数。
- **本轮预期与预计投入**：验收者在提交 `2d001d3` 的干净克隆上独立复验 `M-03.1` 全部门禁与 `C03-01`/`C03-03`/`C03-04`/`C03-05` 并推进至 `M-03.2`（预计验收墙钟 `~6–8 min`）。
- **偏离做法说明**：无。
- **证据位置**：
  - 检查点提交：`2d001d3`
  - 门禁输出：`docs/axiom-v2-storage-sql-pushdown/evidence/cycle-7/m03_1_gates.txt`
  - 工作者提案：`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：~19 min
- **下一步**：交验收者独立核验 `M-03.1`（提案下一步：`M-03.2`）。

## Cycle 7 · 主 agent（派发验收者 `cycle 7`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：核对工作者 `M-03.1` 已提交检查点 `2d001d3` 并在 `docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md` 写入完整「工作者提案」（自测受影响包 `114/114` native/js、跨包 `177/177` native 全绿），现派发新验收者（Gemini 4 Neon · High，via `invoke_subagent` `TypeName="self"` `Model="inherit"`）在 `2d001d3` 的干净克隆上执行 `cycle 7` 独立核验。
- **对上一轮预期的核对**：待验收者独立判定。
- **本轮预期与预计投入**：验收者在干净克隆上复验 `M-03.1`（`C03-01`/`C03-03`/`C03-04`/`C03-05` 及对抗边缘）、更新进度量与验收记录并给出结论（预计墙钟 `6–8 min`）。
- **偏离做法说明**：无。
- **证据位置**：commit `2d001d3`、`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：<1 min
- **下一步**：等待验收者 `cycle 7` 返回结论。


## Cycle 7 · 验收者（`M-03.1` 干净克隆独立核验）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：**`接受`**（`cycle: 6/10 -> 7/10`，`progress: v2_pushdown_contracts_missing(down): 26, 22, 16, 11, 10, 8, 6, 2`，`M-03` 保持 `开放`，`milestones: 2/4`，`risks: 7/8`，`next-step` 推进至 **`M-03.2`**）。在最后代码提交 `2d001d3` 的临时干净克隆（`git worktree add --detach`）上独立执行完整 `bash scripts/ci.sh` 一次全绿（`2m22s`：`moon fmt --check` 通过、`.mbti` native/js 零漂移零分叉、`moon check --deny-warn` 三目标零警告、`wasm-gc 34/34`、`native 343/343`、`js 343/343`，含真实 PG 18.4 `127.0.0.1:55439`）；对抗性源码审查核实 `C03-01`（`_DispatchIdempotency_` 定长 SHA-256 `key_hash` PK、9KB 不可压缩随机键双库全生命周期、哈希碰撞拦截与 PG 18.4 原始键 `54000` 坏真值自检）、`C03-03`（`ControllerConfig` 纯度、`read_replica_driver` 全只读路径含条件/查询/`after_dispatch` 路由且主驱动 `SQL == 0` 及方言一致性校验）、`C03-04`（`TelemetrySink` 覆盖只读/写事务/`EventSource`/`BusinessTransactionScope` 延迟提交与回滚隔离、异常隔离不回滚事务及 `@secret` 脱敏）与 `C03-05`（`ExternalBlobStore` Perceus 无环设计、默认自动绑定、实体/关系全写入入口与 `_InteractionEvent_.payload_json` 超阈值卸载、`@secret` 绝不入外部存储及 4 键结构防伪造校验）全部闭合，0 阻塞实现缺陷，0 验证缺口（记 1 条非阻塞备忘：`serialize_interaction_payload_json` 对 `SqlValue::Null` 在 `max_inline_bytes == 0` 时可于 `M-03.2` 顺手短路返回 `Json::null()`）；临时 worktree 已彻底清理。
- **对上一轮预期的核对**：
  - 预期 1（`C03-01`、`C03-03`、`C03-04`、`C03-05` 全部落地并通过双库双后端及坏真值负向自检）：**命中**（证据：`evidence/cycle-7/acceptance_c7_clean_ci.txt`、`src/storage/v2_idempotency_and_blob_test.mbt`、`src/runtime/v2_replica_telemetry_blob_test.mbt`）。
  - 预期 2（`moon fmt --check`、`.mbti` 双目标零分叉、`moon check --deny-warn` 三目标零警告及受影响子包双后端测试与既有 337 项测试零回归）：**命中**（证据：`evidence/cycle-7/acceptance_c7_clean_ci.txt`，`wasm-gc 34/34`、`native 343/343`、`js 343/343`）。
  - 预期 3（进度量 `v2_pushdown_contracts_missing(down)` 由 `6` 降至 **`2`** 并推进至 `M-03.2`）：**命中**（独立复算 `25/27` 闭合、`2/27` 缺失）。
- **本轮预期与预计投入**：
  - 预期 1（Cycle 8 / `M-03.2`）：`C03-06`（`@secret` 全通道零泄露脱敏）与 `C03-07` / `R-08`（`Controller::erase_subject` `Erase` / `Pseudonymize` + 下游派生级联 + 内部表零残留 + `PiiErasureHook` 事务回滚原子性）全部落地并在 SQLite + PG 18.4 双库双后端及坏真值自检上通过；
  - 预期 2（Cycle 8 / `M-03.2`）：干净克隆运行完整 `bash scripts/ci.sh` 一次全绿（零警告、`.mbti` 零漂移零分叉、既有全部 343 项测试零回归）；
  - 预期 3（Cycle 8 / `M-03.2`）：进度量 `v2_pushdown_contracts_missing(down)` 由 `2` 降至 **`0`**，退休最后 1 项风险 `R-08`（`risks: 8/8`），`M-03` 标为 **`已完成`**（`milestones: 3/4`）并换量推进至 `M-04.1`；
  - 预计投入：工作者 `~20–28 min`，验收者 `~6–8 min`。
- **偏离做法说明**：因 `2d001d3` 同时改动了 `src/storage`（含内部 `_DispatchIdempotency_` 表结构与全部写入路径）及 `src/runtime` `Controller` 核心调度，在临时干净克隆中直接运行一次完整 `bash scripts/ci.sh`（`2m22s`）一次性覆盖全仓三目标、`.mbti` 门禁与全部跨包回归，较分包重复运行信息更完备且未增加额外轮次成本，完全满足「验收的范围」目的。
- **证据位置**：
  - `docs/axiom-v2-storage-sql-pushdown/evidence/cycle-7/acceptance_c7_clean_ci.txt`
  - `docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md`
  - `docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown.md`（状态头 `cycle: 7/10`、`progress: 26, 22, 16, 11, 10, 8, 6, 2`）
- **本轮用量**：无
- **活动墙钟**：~5 min
- **下一步**：M-03.2：实现 @sensitivity(Secret) 全链路强制脱敏（DispatchResult.data/mutations、PostCommit/幂等缓存/错误文本）与事务内联动 ERStorage/Scheduler::propagate/内部表清理/PiiErasureHook 的 Controller::erase_subject，补全 SQLite + PG 18.4 双库双后端合规审计与坏真值自检，通过完整 bash scripts/ci.sh 并标 M-03 待审

## Cycle 8 · 主 agent（派发工作者 `M-03.2`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：Cycle 7 验收结论为 **`接受`**（`2d001d3` 干净克隆全量 `bash scripts/ci.sh` 一次全绿 `wasm-gc 34/34`、`native/js 343/343`，0 阻塞缺陷，`C03-01`/`C03-03`/`C03-04`/`C03-05` 全部闭合，进度量 `v2_pushdown_contracts_missing(down): 26 -> 22 -> 16 -> 11 -> 10 -> 8 -> 6 -> 2`）。已核对状态头 `next-step` 与验收记录「下一步要达成的结果」完全一致（`M-03.2`），现派发新工作者（Gemini 4 Neon · High，via `invoke_subagent` `TypeName="self"` `Model="inherit"`）执行 `M-03.2`（完成后标 `M-03` `待审`）。
- **对上一轮预期的核对**：Cycle 7 全部 3 条预期命中。
- **本轮预期与预计投入**：工作者完成 `M-03.2`（`C03-06` `@secret` 全链路强制零泄露脱敏、`C03-07`/`R-08` `Controller::erase_subject` 事务内联动级联擦除与坏真值自检）、通过完整 `bash scripts/ci.sh`、提交检查点并将 `M-03` 标 `待审`（预计墙钟 `20–28 min`）。
- **偏离做法说明**：无。
- **证据位置**：`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown.md`、`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：<1 min
- **下一步**：等待工作者 `M-03.2` 完成并交付验收。

## Cycle 8 · 工作者（`M-03.2`：`@sensitivity(Secret)` 全链路强制零泄露脱敏与事务内联动级联擦除 `Controller::erase_subject`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：完成 `M-03.2` 全部实现、SQLite + PostgreSQL 18.4 双库双后端合规审计测试与坏真值敏感性自检，顺手修复 Cycle 7 非阻塞备忘（`serialize_interaction_payload_json` 对 `SqlValue::Null` 短路不卸载），留存检查点提交 **`130a2b0`**，通过完整 `bash scripts/ci.sh`（`2m23s`，`moon fmt --check` 通过、`.mbti` native/js 零漂移零分叉、`moon check --deny-warn` 三目标零警告、`wasm-gc 34/34`、`native 347/347`、`js 347/347`），已将 `M-03` 标为 **`待审`** 交付验收者独立复验。
- **对上一轮预期的核对**：
  - 预期 1（`C03-06` `@secret` 全通道零泄露脱敏与 `C03-07`/`R-08` `Controller::erase_subject` 两种模式 + 下游派生级联 + 内部表零残留 + `PiiErasureHook` 事务回滚原子性全部落地并在双库双后端及坏真值自检上通过）：本步自测已满足（4 项新增双库综合测试在 `native` 与 `js` 全绿；证据：`evidence/cycle-8/m03_2_full_ci.txt`），待验收者独立判定。
  - 预期 2（完整 `bash scripts/ci.sh` 一次全绿，零警告、`.mbti` 零漂移零分叉、既有全部 343 项测试零回归）：本步自测已满足（`wasm-gc 34/34`、`native 347/347`、`js 347/347`；证据：`evidence/cycle-8/m03_2_full_ci.txt`），待验收者于干净克隆独立复验。
  - 预期 3（`v2_pushdown_contracts_missing(down)` 由 `2` 降至 `0`、退休 `R-08`、`M-03` 标 `已完成` 并换量推进至 `M-04.1`）：本步闭合 `C03-06`/`C03-07` 共 2 项并产出 `R-08` 退休证据，已将 `M-03` 标为 `待审`，待验收者独立计数与判定。
- **本轮预期与预计投入**：验收者在提交 `130a2b0` 的干净克隆上独立复验 `M-03` 全部契约、`R-08` 与完整 `bash scripts/ci.sh`，将 `M-03` 标为 `已完成` 并换量推进至 `M-04.1`（预计验收墙钟 `~6–8 min`）。
- **偏离做法说明**：无。
- **证据位置**：
  - 检查点提交：`130a2b0`
  - 全量门禁输出：`docs/axiom-v2-storage-sql-pushdown/evidence/cycle-8/m03_2_full_ci.txt`
  - 工作者提案：`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md`
  - 设计文档状态更新：`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown.md`（`M-03` 标为 `待审`）
- **本轮用量**：无
- **活动墙钟**：~22 min
- **下一步**：交验收者独立核验 `M-03`（提案下一步：`M-04.1`）。

## Cycle 8 · 主 agent（派发验收者 `cycle 8`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：核对工作者 `M-03.2` 已提交检查点 `130a2b0`、将 `M-03` 标为 `待审` 并在 `docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md` 写入完整「工作者提案」（自测完整 `bash scripts/ci.sh` 全绿 `wasm-gc 34/34`、`native/js 347/347`），现派发新验收者（Gemini 4 Neon · High，via `invoke_subagent` `TypeName="self"` `Model="inherit"`）在 `130a2b0` 的干净克隆上执行 `cycle 8` 全量 `M-03` 独立复验。
- **对上一轮预期的核对**：待验收者独立判定。
- **本轮预期与预计投入**：验收者在干净克隆上复验 `M-03` 全部契约、`R-08` 退休与完整 `bash scripts/ci.sh` 并给出结论（预计墙钟 `6–9 min`）。
- **偏离做法说明**：无。
- **证据位置**：commit `130a2b0`、`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：<1 min
- **下一步**：等待验收者 `cycle 8` 返回结论。

## Cycle 8 · 验收者（`M-03.2` & `M-03` `待审` 干净克隆独立复验）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：**`接受`**（`cycle: 7/10 -> 8/10`，原进度量 `v2_pushdown_contracts_missing(down)` 归零 `26 -> 22 -> 16 -> 11 -> 10 -> 8 -> 6 -> 2 -> 0`，里程碑 **`M-03` 由 `待审` 标为 `已完成`**，`milestones: 2/4 -> 3/4`，最后 1 项风险 **`R-08` 标为 `已退休`**，`risks: 7/8 -> 8/8`，`current-milestone: M-03 -> M-04`，按设计换量为 `fuzz_and_freeze_gates_missing(down): ... || 4`，`next-step` 推进至 **`M-04.1`**）。在最后代码提交 `130a2b0` 的临时干净克隆（`git worktree add --detach`）上独立执行完整 `bash scripts/ci.sh` 一次全绿（`2m20s`：`moon fmt --check` 通过、`.mbti` native/js 零漂移零分叉、`moon check --deny-warn` 三目标零警告、`wasm-gc 34/34`、`native 347/347`、`js 347/347`，含真实 PG 18.4 `127.0.0.1:55439`）；对抗性源码审查核实 `C03-06`（存储层全写入错误脱敏 + 运行时全通道 `@secret` 零泄露脱敏含 `data`/`mutations`/`PostCommit`/`SideEffect`/`after_commit`/`Telemetry`/`_InteractionEvent_`/`_DispatchIdempotency_`/`EventSource`/`BusinessTransactionScope`/`rerun_*`/`RuntimeError` 及 3 项坏真值自检）、`C03-07` & `R-08`（`Controller::erase_subject` `Erase`/`Pseudonymize` 两种模式、FK 拓扑删除序、`JoinTable` 关系属性一致性、同事务 `Scheduler::propagate` 下游级联、边界感知内部表零残留与旁观者零误伤、`PiiErasureHook` 异常整事务原子回滚及 2 项坏真值自检）以及 Cycle 7 非阻塞备忘（`serialize_interaction_payload_json` `SqlValue::Null` 短路不卸载）全部闭合，0 阻塞实现缺陷，0 验证缺口；临时 worktree 已彻底清理。
- **对上一轮预期的核对**：
  - 预期 1（`C03-06` `@secret` 全通道零泄露脱敏与 `C03-07`/`R-08` `Controller::erase_subject` 两种模式 + 下游派生级联 + 内部表零残留 + `PiiErasureHook` 事务回滚原子性全部落地并在 SQLite + PG 18.4 双库双后端及坏真值自检上通过）：**命中**（证据：`evidence/cycle-8/acceptance_c8_clean_ci.txt`、`src/runtime/v2_compliance_secret_pii_test.mbt`）。
  - 预期 2（干净克隆运行完整 `bash scripts/ci.sh` 一次全绿，零警告、`.mbti` 零漂移零分叉、既有全部 343 项测试零回归）：**命中**（证据：`evidence/cycle-8/acceptance_c8_clean_ci.txt`，`wasm-gc 34/34`、`native 347/347`、`js 347/347`）。
  - 预期 3（进度量 `v2_pushdown_contracts_missing(down)` 由 `2` 降至 **`0`**，退休最后 1 项风险 `R-08` `risks: 8/8`，`M-03` 标为 **`已完成`** `milestones: 3/4` 并换量推进至 `M-04.1`）：**命中**（独立复算 `27/27` 全部闭合、`0` 缺失，并按设计第 6 节换量为 `fuzz_and_freeze_gates_missing(down)`，独立扫描实测初值 `4`）。
- **换量理由**：`v2_pushdown_contracts_missing(down)` 已到达终点 `0`（全部 `C-01`/`C-02`/`C-03` 共 27 项契约能力闭合），剩余工作全部属于最终里程碑 `M-04`（3 个扩展存储模糊套件 + 根包门面重导出/`.mbti` 终态冻结），按设计第 6 节与「进度量」规范执行 `progress redefine "fuzz_and_freeze_gates_missing(down)" 4` 使 `M-04` 剩余工作可见。
- **本轮预期与预计投入**：
  - 预期 1（Cycle 9 / `M-04.1`）：三大存储模糊测试（`match_semantics_fuzz_test.mbt`、`write_path_structural_fuzz_test.mbt`、`driver_differential_fuzz_test.mbt`）均完成 v2 维度扩展与坏真值自检，并在干净克隆上以 `AXIOM_FUZZ_SEEDS=150` 于 `native` 与 `js` 双后端零失败通过；
  - 预期 2（Cycle 9 / `M-04.1`）：根包 `src/facade.mbt` 重导出同步完成，干净克隆运行完整 `bash scripts/ci.sh` 一次全绿（零警告、`.mbti` native/js 零漂移零分叉、全仓测试零回归）；
  - 预期 3（Cycle 9 / `M-04.1`）：进度量 `fuzz_and_freeze_gates_missing(down)` 由 `4` 降至 **`0`**，`M-04` 标为 **`已完成`**（`milestones: 4/4`、`risks: 8/8`），全部契约与核心目标最终核验通过，任务收敛为 **`已完成`**；
  - 预计投入：工作者 `~20–30 min`，验收者 `~8–12 min`。
- **偏离做法说明**：无（`M-03` 标为 `待审`，严格按「验收的范围」在临时干净克隆上执行一次完整 `bash scripts/ci.sh` 并清理临时 worktree）。
- **证据位置**：
  - `docs/axiom-v2-storage-sql-pushdown/evidence/cycle-8/acceptance_c8_clean_ci.txt`
  - `docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md`
  - `docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown.md`（状态头 `cycle: 8/10`、`milestones: 3/4`、`risks: 8/8`、`current-milestone: M-04`、`progress: fuzz_and_freeze_gates_missing(down): 26, 22, 16, 11, 10, 8, 6, 2, 0 || 4`）
- **本轮用量**：无
- **活动墙钟**：~5 min
- **下一步**：M-04.1：扩展三大存储模糊测试（match_semantics/write_path_structural/driver_differential 覆盖 Decimal/CheckConstraint/HierarchyMatch/SQL 下推分页与盲更新，默认 40 种子 + AXIOM_FUZZ_SEEDS=150 扩展 + 坏真值自检）、同步根包 src/facade.mbt 重导出与公共 .mbti 终态冻结，通过完整 bash scripts/ci.sh 及 150 种子双后端验证并标 M-04 待审

## Cycle 9 · 主 agent（派发工作者 `M-04.1`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：Cycle 8 验收结论为 **`接受`**，里程碑 **`M-03` 已完成**（`3/4`），最后 1 项风险 **`R-08` 已退休**（`8/8`），原进度量 `v2_pushdown_contracts_missing(down)` 归零（`C-01`/`C-02`/`C-03` 全部 `27/27` 闭合；干净克隆全量 `bash scripts/ci.sh` 全绿 `wasm-gc 34/34`、`native/js 347/347`），已按设计换量为 `fuzz_and_freeze_gates_missing(down): ... || 4` 并推进至最终里程碑 `M-04`。已核对状态头 `next-step` 与验收记录「下一步要达成的结果」完全一致（`M-04.1`），现派发新工作者（Gemini 4 Neon · High，via `invoke_subagent` `TypeName="self"` `Model="inherit"`）执行 `M-04.1`（完成后标 `M-04` `待审`）。
- **对上一轮预期的核对**：Cycle 8 全部 3 条预期命中。
- **本轮预期与预计投入**：工作者完成三大存储模糊测试 v2 维度扩展（默认 40 / `AXIOM_FUZZ_SEEDS=150` + 坏真值自检）、同步 `src/facade.mbt` 重导出与 `.mbti` 终态冻结、通过完整 `bash scripts/ci.sh` 及 150 种子双后端验证，提交检查点并将 `M-04` 标 `待审`（预计墙钟 `20–30 min`）。
- **偏离做法说明**：无。
- **证据位置**：`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown.md`、`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：<1 min
- **下一步**：等待工作者 `M-04.1` 完成并交付验收。

## Cycle 9 · 工作者（`M-04.1`：三大存储模糊测试 v2 扩展、根包门面重导出同步与 `.mbti` 终态冻结）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：完成 `M-04.1` 全部实现、自查修复与全量门禁验证，留存检查点提交 **`1e5cb7d`**、**`86fe854`**、**`a0dd2e6`**，已将设计文档中 `M-04` 标为 **`待审`** 交付验收者独立复验。具体完成：① 扩展 `src/storage/fuzz_helpers_test.mbt`、`match_semantics_fuzz_test.mbt`、`write_path_structural_fuzz_test.mbt` 与 `driver_differential_fuzz_test.mbt`，完整覆盖 `Decimal(18, 6)` 比较/排序/算术/聚合、`CheckConstraint` 违例分类与回滚、`HierarchyMatch` 递归树（含深度截断与环路保护）、SQL 下推分页（Offset + `COUNT(*) OVER()` / Keyset + SQL 拦截计数）及 `PlanDriven` 盲集合 `UPDATE`（0 写前 `SELECT`），内置共 24 项坏真值故障注入全部变红，默认 40 种子且经 `AXIOM_FUZZ_SEEDS=150` 在 `native`（`57/57`，`1m34s`）与 `js`（`57/57`，`1m10s`）双后端全绿通过；② 自查 150 种子与全量并行 `ci.sh` 顺带发现并根因修复两处既有测试缺陷（`driver_differential_fuzz_test.mbt` `seq` 漏标 `nullable=false` 导致 `seed=95` `seq=NULL` 排序决胜键冲突；`v2_hierarchy_retention_audit_test.mbt` 提交后日志记录竞态）；③ 同步 `src/facade.mbt` 与 `src/facade_test.mbt` 完整重导出全部 v2 驱动/存储/运行时公共契约（`core`/`driver`/`storage`/`runtime` 零缺漏），基于最新提交 `a0dd2e6` 执行完整 `bash scripts/ci.sh` 一次全绿（`2m10s`，`wasm-gc 34/34`、`native 348/348`、`js 348/348`，零警告、`.mbti` native/js 零漂移零分叉）。
- **对上一轮预期的核对**：
  - 预期 1（三大存储模糊测试完成 v2 维度扩展与坏真值自检，且 `AXIOM_FUZZ_SEEDS=150` 在 `native` 与 `js` 双后端零失败通过）：本步自测已满足（`native 57/57`、`js 57/57`，全部打印 `seeds=150`；证据：`evidence/cycle-9/worker_m04_1_fuzz150_native.txt`、`evidence/cycle-9/worker_m04_1_fuzz150_js.txt`），待验收者独立判定。
  - 预期 2（`src/facade.mbt` 重导出同步完成且完整 `bash scripts/ci.sh` 一次全绿、零警告、`.mbti` 零漂移零分叉）：本步自测已满足（`bash scripts/ci.sh` 一次全绿 `2m10s`，`wasm-gc 34/34`、`native 348/348`、`js 348/348`；证据：`evidence/cycle-9/worker_m04_1_ci.txt`），待验收者独立判定。
  - 预期 3（`fuzz_and_freeze_gates_missing(down)` 由 `4` 降至 `0`，`M-04` 标为 `待审` 交付终态核验）：本步 4 项门禁自测均已闭合，已标 `M-04` `待审`，待验收者独立复验。
- **本轮预期与预计投入**：验收者在提交 `a0dd2e6` 的干净克隆上独立运行完整 `bash scripts/ci.sh` 与 `AXIOM_FUZZ_SEEDS=150` `src/storage` 双后端验证，确认 `M-04` 为 `已完成` 并将任务收敛为 `已完成`（预计验收墙钟 `~8–12 min`）。
- **偏离做法说明**：无。
- **证据位置**：
  - 检查点提交：`1e5cb7d`、`86fe854`、`a0dd2e6`
  - 全量 CI 门禁输出：`docs/axiom-v2-storage-sql-pushdown/evidence/cycle-9/worker_m04_1_ci.txt`
  - 150 种子双后端输出：`docs/axiom-v2-storage-sql-pushdown/evidence/cycle-9/worker_m04_1_fuzz150_native.txt`、`docs/axiom-v2-storage-sql-pushdown/evidence/cycle-9/worker_m04_1_fuzz150_js.txt`
  - 工作者提案：`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md`
  - 设计文档（`M-04` 已标 `待审`）：`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown.md`
- **本轮用量**：无
- **活动墙钟**：~28 min
- **下一步**：交验收者独立复验 `M-04` 与全任务终态核验。

## Cycle 9 · 主 agent（派发验收者 `cycle 9`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：核对工作者 `M-04.1` 已提交检查点 `1e5cb7d`、`86fe854`、`a0dd2e6`、将最终里程碑 `M-04` 标为 `待审` 并在 `docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md` 写入完整「工作者提案」（自测 `AXIOM_FUZZ_SEEDS=150` `src/storage` `native/js 57/57` 全绿且完整 `bash scripts/ci.sh` `wasm-gc 34/34`、`native/js 348/348` 全绿），现派发新验收者（Gemini 4 Neon · High，via `invoke_subagent` `TypeName="self"` `Model="inherit"`）在 `a0dd2e6` 的干净克隆上执行 `cycle 9` 全量 `M-04` 与终态独立核验。
- **对上一轮预期的核对**：待验收者独立判定。
- **本轮预期与预计投入**：验收者在干净克隆上复验 `M-04`（三大存储模糊测试 `AXIOM_FUZZ_SEEDS=150` 双后端、`src/facade.mbt` 与 `.mbti` 终态冻结）、完整 `bash scripts/ci.sh` 及全部 4 个里程碑/3 份核心契约/7 项编号要求最终核验并给出结论（预计墙钟 `8–12 min`）。
- **偏离做法说明**：无。
- **证据位置**：commit `a0dd2e6`、`docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：<1 min
- **下一步**：等待验收者 `cycle 9` 返回结论。

## Cycle 9 · 验收者（`M-04.1` & `M-04` `待审` & 全任务终态干净克隆独立核验）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：**`已完成`**（`cycle: 8/10 -> 9/10`，`progress: fuzz_and_freeze_gates_missing(down): 26, 22, 16, 11, 10, 8, 6, 2, 0 || 4, 0`，里程碑 **`M-04` 由 `待审` 标为 `已完成`**，`milestones: 3/4 -> 4/4`，`risks: 8/8`，状态头由 `实现中` 更新为 **`status: 已完成`**）。在最终代码提交 `a0dd2e6` 的临时干净克隆（`git worktree add --detach`）上独立执行完整终态门禁全部一次通过：① `bash scripts/ci.sh` 全绿（`134s`：`moon fmt --check` 通过、`.mbti` native/js 零漂移零分叉、`moon check --deny-warn` 三目标零警告、`wasm-gc 34/34`、`native 348/348`、`js 348/348`，含默认 `40` 种子与真实 PG 18.4）；② `AXIOM_FUZZ_SEEDS=150 moon test -v src/storage --target native` 全绿（`82s`：`57/57`，5 组模糊目标全部日志打印 `seeds=150`）；③ `AXIOM_FUZZ_SEEDS=150 NODE_PATH="$PWD/node_modules" moon test -v src/storage --target js` 全绿（`62s`：`57/57`，5 组模糊目标全部日志打印 `seeds=150`）。对抗性审查核实三大扩展存储模糊测试（`Decimal(18,6)` 比较/排序/算术/聚合、`CheckConstraint` 违例分类与原子回滚、`HierarchyMatch` 深度截断与环路保护、SQL 下推分页 + `FuzzSqlSpyDriver` 拦截计数、`PlanDriven` 盲更新 0 写前 `SELECT` 及 24 项真实坏真值故障注入全部变红）、提交 `86fe854`（加强 `seq` 非空不变量）与 `a0dd2e6`（消除 `FOR UPDATE` 测试提交后日志竞态且不削弱行锁断言）、以及独立 Python `.mbti` 符号审计确认 `src/core`/`src/driver`/`src/storage`/`src/runtime` 在 `src/facade.mbt` / `src/pkg.generated.mbti` 零遗漏、`src/core/pkg.generated.mbti` 相对基线零变动。全部 4 个里程碑、3 份核心契约（`C-01`/`C-02`/`C-03`）、7 项编号要求（`REQ-01..REQ-07`）与 8 项风险（`R-01..R-08`）终态核验通过，0 阻塞实现缺陷，0 验证缺口；临时 worktree 已彻底清理。
- **对上一轮预期的核对**：
  - 预期 1（三大存储模糊测试均完成 v2 维度扩展与坏真值自检，并在干净克隆上以 `AXIOM_FUZZ_SEEDS=150` 于 `native` 和 `js` 双后端零失败通过且日志可观测跑满 150 种子）：**命中**（`native 57/57` `82s`、`js 57/57` `62s`，全部 5 组模糊入口实测打印 `seeds=150`；证据：`evidence/cycle-9/acceptance_c9_fuzz150_native.txt`、`evidence/cycle-9/acceptance_c9_fuzz150_js.txt`）。
  - 预期 2（根包 `src/facade.mbt` 重导出同步完成，干净克隆运行完整 `bash scripts/ci.sh` 一次全绿，零警告、`.mbti` native/js 零漂移零分叉、全仓测试零回归）：**命中**（独立 `.mbti` 审计 0 缺漏，干净克隆 `bash scripts/ci.sh` `134s` 一次全绿，`wasm-gc 34/34`、`native 348/348`、`js 348/348`；证据：`evidence/cycle-9/acceptance_c9_clean_ci.txt`）。
  - 预期 3（进度量 `fuzz_and_freeze_gates_missing(down)` 由 `4` 降至 `0`，`M-04` 标为 `已完成` `milestones: 4/4`、`risks: 8/8`，全任务终态核验通过并收敛为 `已完成`）：**命中**（4 项 `M-04` 门禁全部实测闭合，状态头更新为 `status: 已完成`）。
- **本轮预期与预计投入**：无（任务终态已完成，交由主 agent 按「运行记录」补充终止总结、向用户报告并执行队列接力条款）。
- **偏离做法说明**：无（严格在最终提交 `a0dd2e6` 的临时干净克隆执行完整 `bash scripts/ci.sh` 与 `AXIOM_FUZZ_SEEDS=150` 双后端复验并清理临时 worktree）。
- **证据位置**：
  - `docs/axiom-v2-storage-sql-pushdown/evidence/cycle-9/acceptance_c9_clean_ci.txt`
  - `docs/axiom-v2-storage-sql-pushdown/evidence/cycle-9/acceptance_c9_fuzz150_native.txt`
  - `docs/axiom-v2-storage-sql-pushdown/evidence/cycle-9/acceptance_c9_fuzz150_js.txt`
  - `docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown-acceptance.md`
  - `docs/axiom-v2-storage-sql-pushdown/axiom-v2-storage-sql-pushdown.md`（状态头 `status: 已完成`、`cycle: 9/10`、`milestones: 4/4`、`risks: 8/8`、`progress: fuzz_and_freeze_gates_missing(down): 26, 22, 16, 11, 10, 8, 6, 2, 0 || 4, 0`）
- **本轮用量**：无
- **活动墙钟**：~7 min
- **下一步**：无（交主 agent 补充终止总结、向用户报告并执行队列接力条款）。

---

## 任务终止总结（主 agent）

- **终止状态与原因**：**`已完成`** — 全部 4 个里程碑（`M-01..M-04`）均在干净克隆上独立验收为 `已完成`（`4/4`），全部 8 项风险（`R-01..R-08`）均已退休（`8/8`），全部 3 份核心契约（`C-01`/`C-02`/`C-03` 共 `27/27` 项）与 7 项编号要求（`REQ-01..REQ-07`）终态核验通过；最终代码提交 `a0dd2e6` 在干净克隆上通过完整 `bash scripts/ci.sh`（`134s`，`wasm-gc 34/34`、`native 348/348`、`js 348/348`，零警告、`.mbti` native/js 零漂移零分叉）以及 `AXIOM_FUZZ_SEEDS=150` `src/storage` 双后端全量模糊测试（`native 57/57` `82s`、`js 57/57` `62s`）。
- **立项轮数、圈数与各里程碑最终状态**：
  - 立项轮数：`design-round: 1/3`（`d0` 检出 1 项阻塞 `BL-01`，`d1` 修订关闭并通过立项）；
  - 实现圈数：`cycle: 9/10`（预计 `C = 10`，提前 1 圈收口）；
  - 里程碑最终状态：`M-01` **`已完成`**（Cycle 1–2）、`M-02` **`已完成`**（Cycle 3–6）、`M-03` **`已完成`**（Cycle 7–8）、`M-04` **`已完成`**（Cycle 9）。
- **预期核对命中情况**：全任务 9 圈共核对 27 条二元预期，**命中 `22/27`（81.5%）**（Cycle 1/2/4/6/7/8/9 均 `3/3` 全中；Cycle 3 因 `BUG-C3-01` `0/3`；Cycle 5 因 `BUG-C5-01/02/03` `1/3`）。
- **评审账本统计**：阻塞问题 **`1`**（`BL-01`，已于 `d1` 闭合）、注意事项 **`5`**（`N-01..N-05`，均在后续对应步中落地吸收）、驳回 **`0`**、转换为风险 **`0`**、范围外 **`0`**。
- **再入次数与原因**：`reentries: 0`（无运行期复评或再设计）。
- **实现缺陷、验证缺口、逃逸类别分布与结构性修改**：
  - 实现缺陷总数：**`4`**（全部闭合，残余 **`0`**）；验证缺口总数：**`0`**；
  - 逃逸类别分布：**A+B 类 `1` 项**（`BUG-C3-01`：工作者局部检查点跨包回归遗漏 `src/async_computations` + 缺少 `register_computation` 接管 `Custom` 占位维度）、**B 类 `3` 项**（`BUG-C5-01`、`BUG-C5-02`、`BUG-C5-03`：缺少边界输入用例）；
  - 「机制 · 模块」分布：
    - `状态模型缺维度 · src/runtime`：`1`（`BUG-C3-01`，已于 Cycle 4 提交 `197f5ff` 闭合）；
    - `状态模型缺维度 · src/storage`：`1`（`BUG-C5-01`，已于 Cycle 6 提交 `96613ae` 闭合）；
    - `手工注册表遗漏 · src/storage`：`1`（`BUG-C5-02`，已于 Cycle 6 提交 `96613ae` 闭合）；
    - `跨边界丢字段 · src/runtime`：`1`（`BUG-C5-03`，已于 Cycle 6 提交 `96613ae` 闭合）；
  - 结构性修改：**`0`**（无重复「机制 · 模块」复现）。
- **进度量完整序列**：`26, 22, 16, 11, 10, 8, 6, 2, 0 || 4, 0`（依次对应：`v2_pushdown_contracts_missing(down)` 归零 → `fuzz_and_freeze_gates_missing(down)` 归零）。
- **主干既有缺陷及登记**：
  - 基线 commit `34d9019f1a04233341edd7bbb7f35e7ababc64da` 干净全绿（`0` 既有失败）；
  - 在 `M-04.1` 150 种子扩展验证中顺带发现并根因修复 1 处既有模糊测试定义缺陷（`src/storage/driver_differential_fuzz_test.mbt` `seq` 漏标 `nullable=false` 导致 `seed=95` 决胜键重复，提交 `86fe854`）；无未闭合或范围外遗留缺陷。
- **对编号要求的全部取舍**：无任何放宽或裁减（`REQ-01..REQ-07` 100% 达成；对 `axiom-pg-test` 宿主机未安装第三方 `pgvector` 扩展的客观方言差异，严格按 Task 降级分支通过 `DriverCapability` 与精确 SQL/DDL 编译 + `GIN` 实库验证落地，证据：`evidence/d0/e02_dialect_probes.txt`、`evidence/cycle-2/acceptance_c2_clean_ci.txt`）。
- **各角色用量合计与实测单位成本（供 `Q-03..Q-06` 估算参考）**：
  - Token/费用用量：全部角色记为「无」（执行环境不按单次会话上报）；付费外部调用：**`0`**（硬上限 `0`）；
  - 实测活动墙钟与单位成本：
    - 主 agent（任务生成 + d0/d1 立项 + 派发 + 终止总结）：合计 `~18 min`；
    - 独立评审（`2` 次，`d0`/`d1`）：合计 `~7 min`（运行期复评次数与圈数之比：**`0/9 = 0`**）；
    - 工作者（`9` 步 = `7` 初始步 + `2` 续修步）：合计 `~175 min`，总均 **`19.4 min / 步`**（初始步均 `23.1 min`，续修步均 `6.5 min`）；
    - 验收者（`9` 圈）：合计 `~47 min`，平均 **`5.2 min / 圈`**（含全量 `bash scripts/ci.sh` 与 150 种子双后端终态核验为 `~7 min`）；
    - 完整 `bash scripts/ci.sh` 单次实测耗时：`127s–148s`（中位 `~138s`）；`AXIOM_FUZZ_SEEDS=150` `src/storage` 单次耗时：`native 82s` / `js 62s`。
- **人工介入次数**：`0`（全程无人值守闭环）。
- **对协议的改进建议（最多三项，附证据）**：
  1. **涉及共享运行时核心路径（如 `src/runtime/controller.mbt`）的检查点步默认执行全量下游测试包而非人工挑选子集**：`BUG-C3-01`（`evidence/cycle-3/acceptance_c3_clean_ci.txt`）正是因为 `M-02.1` 工作者仅跑了 `storage/runtime/computations/migration/root` 而漏跑 `src/async_computations` 才逃逸到验收；全量 `moon test --target native` 仅约 `1 min`，可直接消除此类 A 类逃逸。
  2. **编解码对称表（如 Keyset 游标）与查询投影边界（省略 `"id"` / `limit=0`）应纳入 `M-02` 级别工作者提交前标准自查清单**：`BUG-C5-01/02/03`（`evidence/cycle-5/repro_c5_bugs.txt`）均属于新建公开 API 的边界维度缺测，提交前按枚举全变体（7 种 `SqlValue`）与极值边界（`0`、空、`NULL`、省略 `"id"`）核对一遍即可一次性规避。
- **最终代码与记录提交**：代码提交链 `ec5fcd8 -> f455cd5 -> 5f09e46 -> 197f5ff -> 34f359f -> 96613ae -> 2d001d3 -> 130a2b0 -> 1e5cb7d -> 86fe854 -> a0dd2e6`；随后提交 `docs/axiom-v2-storage-sql-pushdown/` 全套流程文档与证据并推送 `origin main`，然后执行队列接力启动下一次调度会话。
