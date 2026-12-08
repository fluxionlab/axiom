# 运行记录：axiom-async-computations（跨事务异步计算任务队列引擎与生成式防线）

本任务属于队列 `/Users/camus/Work/fluxionlab/axiom/docs/axiom-roadmap/axiom-roadmap.md`。主 agent 在任何终止出口（状态头 status 为 已完成、停止尝试、不可实现 或 协议失败）向用户报告之后，使用 `prompt/skill/new-antigravity-session.md` 中的方法启动一个新的 chat，prompt 为 `Please execute /Users/camus/Work/fluxionlab/axiom/docs/axiom-roadmap/axiom-roadmap.md`，启动参数 `-w /Users/camus/Work/fluxionlab/axiom --model gemini-4-neon-high`，只要启动就可以结束，不要自己执行队列文档。主会话中断后恢复的主 agent 到终态时同样执行本条。

- 生成印记：`generated-by: orchestrated-task | template-sha256: 3fd969da1032 | generated-at: 2026-12-08`
- 任务文件：`docs/axiom-async-computations/axiom-async-computations-task.md`
- 执行环境说明：Antigravity 平台；子角色（独立评审、工作者、验收者）经原生 `invoke_subagent`（`TypeName="self"`, `Model="inherit"`）与 `send_message` 派发与续用。

---

## [Design Round 0] 主 agent — 首次立项

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：完成任务文件生成（`docs/axiom-async-computations/axiom-async-computations-task.md`，模板哈希 `3fd969da1032`，全文逐字嵌入项目画像）与七部分齐备的首次立项设计文档（`docs/axiom-async-computations/axiom-async-computations.md`）；通过 3 组真实最小验证实验退休全部 3 项立项期义务风险：
  - `R-01`（`evidence/d0/r01_monotonic_id_and_pg_for_update_probe.log`）：实测 SQLite `INTEGER PRIMARY KEY AUTOINCREMENT` 与真实 PostgreSQL（`127.0.0.1:55439`）`BIGSERIAL PRIMARY KEY` 在物理删除后均严格不复用 ID（`1, 2 -> DEL 2 -> 3`），且 PG 双连接 `SELECT id ... WHERE freshness_key = $1 ORDER BY id ASC FOR UPDATE` 实测串行等待 `92.56 ms`、零死锁、零陈旧覆写；
  - `R-02`（`evidence/d0/r02_runtime_hook_backward_compat_probe.log`）：在独立 `/tmp` 克隆实测纯增量 `AsyncTaskLifecycleHook` 与新建 `src/async_computations`（`supported_targets = "native+js"`）通过 `moon info`、`moon check --deny-warn --target native/js`，`src/runtime/pkg.generated.mbti` 既有行零删除，`check_q06_gates.mjs` `8/8` 全绿；
  - `R-03`（`evidence/d0/r03_pg_fuzz_reset_benchmark.log`）：真实 PG 单隔离库 `DROP SCHEMA public CASCADE; CREATE SCHEMA public;` 压测 40 种子 `149.54 ms`（`3.74 ms/种子`）、150 种子 `462.84 ms`（`3.09 ms/种子`），`orphanDbs = []`。
  同步建成并资格化 `reference/check_q06_gates.mjs`（基线 `8/8` + 5 类负向注入 + 正向合法包对照全命中）与 `reference/check_q06_contracts.mjs`（12 单元基线切片 `0/12`, `native 113/113`, `js 113/113`, `gatesExit = 0`, `3280.32 ms/单元` + 未知标签/失败标签/通过标签正负对照全命中）。使用 runner 初始化并验证状态头，现准备派发首次立项独立评审。
- **上一轮预期核对**：无（首次进入）。
- **本轮预期与预计投入**：预期独立评审核验四条件并给出 `通过`（或精准指出少量需修订阻塞项）；预计独立评审活动墙钟 3–5 分钟。
- **偏离说明**：无。
- **证据位置**：
  - `docs/axiom-async-computations/axiom-async-computations-task.md`
  - `docs/axiom-async-computations/axiom-async-computations.md`
  - `docs/axiom-async-computations/reference/check_q06_gates.mjs`
  - `docs/axiom-async-computations/reference/check_q06_contracts.mjs`
  - `docs/axiom-async-computations/evidence/d0/baseline_ci.log`
  - `docs/axiom-async-computations/evidence/d0/r01_monotonic_id_and_pg_for_update_probe.log`
  - `docs/axiom-async-computations/evidence/d0/r02_runtime_hook_backward_compat_probe.log`
  - `docs/axiom-async-computations/evidence/d0/r03_pg_fuzz_reset_benchmark.log`
  - `docs/axiom-async-computations/evidence/d0/check_q06_gates_controls.log`
  - `docs/axiom-async-computations/evidence/d0/check_q06_contracts_slice.log`
- **本轮用量**：无（执行环境未报告 token/费用明细）。
- **活动墙钟**：约 10 分钟（含任务文件生成、基线 CI、三组真实实验、两份判定器开发与正负对照资格化）。
- **下一步**：派发独立评审（进入方式：首次立项的评审）。


## [Design Round 0] 独立评审 — 首次立项的评审

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：`通过`（0 项阻塞问题，记录 3 项非阻塞注意事项 `N-01..N-03` 于评审账本；更新状态头 `status: 实现中`、`next-step: M-01 Step 1.1`，并初始化验收记录与 Cycle 1 预期）。
- **上一轮预期核对**：
  - 主 agent 预期 1（独立评审核验四条件并给出 `通过` 或精准指出阻塞项）：**命中**（四项评审条件全部核验成立，结论 `通过`；证据：`docs/axiom-async-computations/axiom-async-computations-review.md`）。
  - 主 agent 预期 2（预计独立评审活动墙钟 3–5 分钟）：**命中**（活动墙钟约 4.5 分钟）。
- **本轮写下的预期与预计投入**（面向 Cycle 1 `M-01 Step 1.1`）：
  - 预期 1（推进）：`Q06-C1-S1..S3` 在 `native`/`js` 双后端及 SQLite + 真实 PG 等量通过（`q06ContractCellsPassing >= 3`, `unknownCount == 0`）；
  - 预期 2（兼容与隔离）：`src/runtime/pkg.generated.mbti` 既有签名零删改，`check_q06_gates.mjs .` 退出码 `0`；
  - 预期 3（门禁）：`bash scripts/ci.sh` 退出码 `0`；
  - 预计投入：工作者 `20–25 min`，独立验收者 `7–10 min`。
- **偏离说明**：无。
- **证据位置**：
  - `docs/axiom-async-computations/axiom-async-computations-review.md`
  - `docs/axiom-async-computations/axiom-async-computations.md`（状态头已更新）
  - `docs/axiom-async-computations/axiom-async-computations-acceptance.md`
  - 本轮独立核验命令：`node docs/axiom-async-computations/reference/check_q06_gates.mjs .`（`8/8` 通过，中位单包 `7.21 ms`）、`node docs/axiom-async-computations/reference/check_q06_contracts.mjs . --contract 1 --pkg src/core`（`EXIT=1`, `failedCount=5`, `unknownCount=0`, `gatesExit=0`）及核心源码/参考实现逐项代码核验。
- **本轮用量**：无（执行环境未报告 token/费用明细）。
- **活动墙钟**：约 4.5 分钟。
- **下一步**：`M-01 Step 1.1`（由主 agent 派发工作者执行）。

---

## [Cycle 1 / M-01 Step 1.1] 主 agent — 派发工作者

- **模型与强度**：Gemini 4 Neon (High)（子 agent：`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：首次立项独立评审（d0）结论为 `通过`（`0` 阻塞项、`3` 非阻塞注意事项 `N-01..N-03`，`status: 实现中`，`next-step: M-01 Step 1.1`）；已核对状态头与验收记录「下一步要达成的结果」完全一致，现派发全新工作者执行 `M-01 Step 1.1`。
- **上一轮预期核对**：d0 独立评审首次通过且活动墙钟约 4.5 分钟（在预计 3–5 分钟内），预期命中。
- **本轮预期与预计投入**：按验收记录「下一步要达成的结果」推进 `M-01 Step 1.1`（`src/runtime/` 纯增量异步钩子与可重试框架事务暴露 + `src/async_computations/` 四作用域任务表、混合返回与基础 `handle_async_return`，达成 `Q06-C1-S1..S3` 并推送检查点至 `origin axiom-async-computations`）；预计工作者活动墙钟 20–25 分钟。
- **偏离说明**：无。
- **证据位置**：`docs/axiom-async-computations/axiom-async-computations-acceptance.md`、`docs/axiom-async-computations/axiom-async-computations-review.md`
- **本轮用量**：无。
- **活动墙钟**：< 1 分钟。
- **下一步**：等待工作者完成 `M-01 Step 1.1`、推送检查点并写入「工作者提案」。


## [Cycle 1 / M-01 Step 1.1] 工作者 — 实现与检查点提交

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：完成 `M-01 Step 1.1`（`src/runtime/` 纯增量向后兼容异步钩子与可重试框架事务辅助接口 + `src/async_computations/` 四作用域任务表、混合交错返回、基础 `handle_async_return` 与下游传播），达成 `Q06-C1-S1`、`Q06-C1-S2`、`Q06-C1-S3` 双后端双库等量通过（`q06-contract-cells-passing: 0 -> 3`），`check_q06_gates.mjs` `9/9` 通过，`bash scripts/ci.sh` 退出码 `0`（`117/117`），2 项坏真值自查双后端必红；`M-01` 保持 `开放`，提交并推送检查点至 `origin axiom-async-computations`。
- **上一轮预期核对**：本轮为工作者执行步，预期核对由 Cycle 1 独立验收者完成（自测显示 3 项预期均已达成）。
- **本轮写下的预期与预计投入**：提案下一步 `M-01 Step 1.2`（达成 `Q06-C1-S4, Q06-C1-S5`，`progress: 3 -> 5` 并标 `M-01` 为 `待审`），预计工作者 `15–20 min`、独立验收者 `7–10 min`。
- **偏离说明**：无（并已同步落实立项评审注意事项 `N-01` PG 63 字节有界索引命名、`N-02` 空 `handles` 下 `on_mutations_propagated` 与全部 17 处 `propagate` 收口、`N-03` `before_commit` 前更新任务状态为 `applied`）。
- **证据位置**：
  - `docs/axiom-async-computations/axiom-async-computations-acceptance.md`（「工作者提案」段）
  - `docs/axiom-async-computations/evidence/cycle-1/runtime_mbti_diff.log`
  - `docs/axiom-async-computations/evidence/cycle-1/self_check_bad_truth.log`
  - `docs/axiom-async-computations/evidence/cycle-1/check_q06_gates.log`
  - `docs/axiom-async-computations/evidence/cycle-1/check_q06_contracts_c1.log`
  - `docs/axiom-async-computations/evidence/cycle-1/ci.log`
- **本轮用量**：无（执行环境未报告 token/费用明细）。
- **活动墙钟**：约 19 分钟。
- **下一步**：交由 Cycle 1 独立验收者核验 `M-01 Step 1.1`。

---

## [Cycle 1 / M-01 Step 1.1] 主 agent — 派发独立验收者

- **模型与强度**：Gemini 4 Neon (High)（子 agent：`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：已核对工作者完成检查点提交（`51f2f1c`、`2341a2e`，已推送至 `origin axiom-async-computations`）并填写「工作者提案」（`M-01` 按计划保持 `开放`），现派发 Cycle 1 独立验收者在干净克隆上复验 `M-01 Step 1.1`。
- **上一轮预期核对**：工作者已按步交付并留证，具体结论与进度量待独立验收者判定。
- **本轮预期与预计投入**：独立验收者在干净克隆上复验 `Q06-C1-S1..S3`、`src/runtime/pkg.generated.mbti` 向后兼容、`check_q06_gates.mjs`、`bash scripts/ci.sh` 并开展对抗性审查；预计验收活动墙钟 7–10 分钟。
- **偏离说明**：无。
- **证据位置**：commits `51f2f1c` / `2341a2e`、`docs/axiom-async-computations/axiom-async-computations-acceptance.md`
- **本轮用量**：无。
- **活动墙钟**：< 1 分钟。
- **下一步**：等待 Cycle 1 独立验收者返回结论。


## [Cycle 1 / M-01 Step 1.1] 独立验收者 — 干净克隆复验与对抗审查

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：`接受`（在提交 `2341a2e` / 代码提交 `51f2f1c` 的干净克隆上独立复验全部预期命中，未发现阻塞性实现缺陷或验证缺口；`progress` 追加实测值 `3`，`cycle` 推进至 `1/7`，`M-01` 按计划保持 `开放`，`next-step` 推进至 `M-01 Step 1.2`）。
- **上一轮预期核对**：
  1. 推进预期（`Q06-C1-S1..S3` 在 `native`/`js` 双后端及 SQLite + 真实 PG 等量通过，`q06ContractCellsPassing >= 3`, `unknownCount == 0`）：**命中**（干净克隆 `/tmp/axiom-q06-verify-c1-60199` 实测 `q06ContractCellsPassing = 3`，`Q06-C1-S1/S2/S3` 均 `nativeOk=1, jsOk=1`，`unknownCount = 0`）。
  2. 兼容与隔离预期（`src/runtime/pkg.generated.mbti` 相对基线 `d61f6a0` 零既有签名删改，`check_q06_gates.mjs .` 退出码 `0`）：**命中**（`ZERO_EXISTING_LINES_REMOVED`；`check_q06_gates.mjs . --base-ref main` 退出码 `0`，`passedCount=9, failedCount=0, unknownCount=0, writeBoundary.violations=[], orphanDbsForWorktree=[], totalAxiomTestDbs=0`）。
  3. 门禁预期（`bash scripts/ci.sh` 退出码 `0`，既有 `113/113` 零退化 + 新增通过）：**命中**（干净克隆 `bash scripts/ci.sh` 退出码 `0`，`wasm-gc 10/10`、`native 117/117`、`js 117/117`；跑后 `check_q06_gates.mjs` 复核 `totalAxiomTestDbs=0`）。
  4. 投入预期（工作者 `20–25 min`，验收者 `7–10 min`）：**命中**（工作者约 `19 min` 且全部主要预期命中；验收者约 `4.5 min`）。
  5. 偏离与 `N-01..N-03` 核对：无偏离；代码对抗审查确认 `N-01`（PG 63 字节有界索引命名）、`N-02`（零 `handles` 仍回调 `on_mutations_propagated` 及 `src/runtime/` 全部 17 处 `propagate` 收口）与 `N-03`（`before_commit` 前更新 `status='applied'`）均已准确实现并通过测试验证。
- **本轮写下的预期与预计投入**（面向 Cycle 2 `M-01 Step 1.2`）：
  - 预期 1（推进）：`check_q06_contracts.mjs . --contract 1` 退出码 `0`，`Q06-C1-S1..S5` 全部 `5/5` 在 `native`/`js` 双后端及 SQLite + 真实 PG 等量通过（`q06ContractCellsPassing >= 5`, `unknownCount == 0`）；
  - 预期 2（坏真值敏感性与兼容隔离）：至少 2 项真实坏真值探针（上下文作废与孤儿守卫）双后端必红留证，`src/runtime/pkg.generated.mbti` 零破坏，`check_q06_gates.mjs .` 退出码 `0`（0 写边界违例、0 孤儿 PG 库）；
  - 预期 3（门禁）：`bash scripts/ci.sh` 退出码 `0`，`M-01` 标为 `待审` 并满足标 `已完成` 与退休 `R-04` 的全部条件；
  - 预计投入：工作者 `15–20 min`，独立验收者 `7–10 min`。
- **偏离说明**：无。
- **证据位置**：
  - `docs/axiom-async-computations/axiom-async-computations.md`（状态头：`cycle: 1/7`, `progress: 0, 3`, `next-step: M-01 Step 1.2`）
  - `docs/axiom-async-computations/axiom-async-computations-acceptance.md`
  - 干净克隆 `/tmp/axiom-q06-verify-c1-60199`（核验后已清理）全量执行结果：`GATES_EXIT=0 (9/9)`、`check_q06_contracts.mjs --contract 1`（`passed=3 [Q06-C1-S1, S2, S3]`, `failed=2 [S4, S5]`, `unknown=0`, `native 117/117`, `js 117/117`）、`CI_EXIT=0`、`POST_GATES_EXIT=0 (orphanDbs=0)`。
- **本轮用量**：无（执行环境未报告 token/费用明细）。
- **活动墙钟**：约 4.5 分钟。
- **下一步**：`M-01 Step 1.2`（由主 agent 派发新工作者执行）。

---

## [Cycle 2 / M-01 Step 1.2] 主 agent — 派发工作者

- **模型与强度**：Gemini 4 Neon (High)（子 agent：`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：Cycle 1 独立验收结论为 `接受`（`cycle: 1/7`、`progress: 0, 3`、`0` 缺陷、3/3 预期全命中）；核对状态头与验收记录「下一步要达成的结果」完全一致（均指向 `M-01 Step 1.2`），现派发全新工作者执行 `M-01 Step 1.2`。
- **上一轮预期核对**：Cycle 1 全部 3 条预期命中，验收墙钟约 4.5 分钟（低于预计 7–10 分钟）。
- **本轮预期与预计投入**：按验收记录「下一步要达成的结果」推进 `M-01 Step 1.2`（`Q06-C1-S4`、`Q06-C1-S5`、真实生产代码坏真值自查、推送检查点并将 `M-01` 标为 `待审`）；预计工作者活动墙钟 15–20 分钟。
- **偏离说明**：无。
- **证据位置**：`docs/axiom-async-computations/axiom-async-computations-acceptance.md`
- **本轮用量**：无。
- **活动墙钟**：< 1 分钟。
- **下一步**：等待工作者完成 `M-01 Step 1.2`、推送检查点、标 `M-01` 为 `待审` 并写入「工作者提案」。


## [Cycle 2 / M-01 Step 1.2] 工作者 — 实现、坏真值自查与标 `M-01` 为 `待审`

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：完成 `M-01 Step 1.2`（代码检查点提交 `4ea6eab`），落地覆盖 SQLite 与真实 PostgreSQL × `native`/`js` 的 `Q06-C1-S4`（新鲜度分区 vs 数据上下文物理作废解耦、等值 `Sync`/`Resolved` 物理作废、`staleBlindWrite` 零复活、全表全局 max-ID 判定与全部 5 类返回码）与 `Q06-C1-S5`（实体与关系属性 1:1 宿主持链置换、孤儿守卫优先级与 worker 复活盲写防线、`dispatch`/`delete_fact`/`delete_relation`/实体级联/`maintain_entity_retention`/`BT` 内层 `SAVEPOINT` 回滚与外层提交/中止全写路径脱链、`DeleteOnHostDelete` 边界）；完成 3 项真实生产代码坏真值自查双后端均精准变红且还原后全绿；`check_q06_contracts.mjs . --contract 1` 退出码 `0`（`5/5`, `unknownCount=0`, `gatesExit=0`），`bash scripts/ci.sh` 退出码 `0`（`119/119`），`src/runtime/pkg.generated.mbti` 既有行删除数 `0`；已在设计文档将 `M-01` 标为 `待审` 并推送至 `origin axiom-async-computations`。
- **上一轮预期核对**：本轮为工作者执行步，预期核对由 Cycle 2 独立验收者完成（自测显示全部 3 条预期均已达成）。
- **本轮写下的预期与预计投入**：提案 `M-01` 验收通过并退休 `R-04` 后进入 `M-02 Step 2.1`（达成 `Q06-C2-P1, Q06-C2-P2`，`progress: 5 -> 7`），预计工作者 `18–22 min`、独立验收者 `7–10 min`。
- **偏离说明**：无。
- **证据位置**：
  - 代码检查点提交：`4ea6eab`
  - `docs/axiom-async-computations/axiom-async-computations-acceptance.md`（「工作者提案」段）
  - `docs/axiom-async-computations/evidence/cycle-2/runtime_mbti_diff.log`
  - `docs/axiom-async-computations/evidence/cycle-2/self_check_bad_truth.log`
  - `docs/axiom-async-computations/evidence/cycle-2/check_q06_contracts_c1.log`
  - `docs/axiom-async-computations/evidence/cycle-2/ci.log`
  - `docs/axiom-async-computations/evidence/cycle-2/check_q06_gates.log`
- **本轮用量**：无（执行环境未报告 token/费用明细）。
- **活动墙钟**：约 12 分钟。
- **下一步**：交由 Cycle 2 独立验收者在干净克隆上执行完整 `M-01` 里程碑验收与 `R-04` 风险退休核验。

---

## [Cycle 2 / M-01 Step 1.2] 主 agent — 派发独立验收者

- **模型与强度**：Gemini 4 Neon (High)（子 agent：`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：已核对工作者完成检查点提交（`4ea6eab`、`61ff8c1`，已推送至 `origin axiom-async-computations`）、将 `M-01` 标为 `待审` 并填写「工作者提案」，现派发 Cycle 2 独立验收者在干净克隆上执行 `M-01` 完整待审复验与 `R-04` 风险退休判定。
- **上一轮预期核对**：工作者已按步交付并留证，具体结论、`M-01` 完成态及 `R-04` 退休待独立验收者判定。
- **本轮预期与预计投入**：独立验收者在干净克隆上执行 `M-01` 全部验收命令（`check_q06_contracts.mjs --contract 1`、`check_q06_gates.mjs`、`bash scripts/ci.sh`、`.mbti` 兼容性与坏真值对照）及对抗性审查；预计验收活动墙钟 7–10 分钟。
- **偏离说明**：无。
- **证据位置**：commits `4ea6eab` / `61ff8c1`、`docs/axiom-async-computations/axiom-async-computations-acceptance.md`
- **本轮用量**：无。
- **活动墙钟**：< 1 分钟。
- **下一步**：等待 Cycle 2 独立验收者返回结论。


## [Cycle 2 / M-01 Step 1.2] 独立验收者 — `M-01` 完整待审干净克隆复验与 `R-04` 风险退休

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：`接受`（在提交 `61ff8c1` / 代码提交 `4ea6eab` 的干净克隆上完成 `M-01` 全套验收命令、契约 1 与对抗性代码审查，全部预期命中，未发现阻塞性实现缺陷或验证缺口；`M-01` 标为 `已完成`，`milestones` 更新为 `1/3`，`R-04` 标为 `已退休`，`risks` 更新为 `4/6`，`progress` 追加实测值 `5`（`0, 3, 5`），`current-milestone` 切换至 `M-02`，`cycle` 推进至 `2/7`，`next-step` 推进至 `M-02 Step 2.1`）。
- **上一轮预期核对**：
  1. 推进预期（`check_q06_contracts.mjs . --contract 1` 退出码 `0`，`Q06-C1-S1..S5` 全部 `5/5` 在 `native`/`js` 双后端及 SQLite + 真实 PG 等量通过，`q06ContractCellsPassing >= 5`, `unknownCount == 0`）：**命中**（干净克隆 `/tmp/axiom-q06-verify-c2-77199` 实测退出码 `0`，`q06ContractCellsPassing = 5/12`，`Q06-C1-S1..S5` 均 `nativeOk=1, jsOk=1`，`unknownCount = 0`，`gatesExit = 0`）。
  2. 坏真值敏感性与兼容隔离预期（>=2 项真实坏真值探针双后端必红留证、`src/runtime/pkg.generated.mbti` 零删改、`check_q06_gates.mjs .` 退出码 `0`）：**命中**（核验工作者 3 项探针留证 `evidence/cycle-2/self_check_bad_truth.log`，且本验收者在干净克隆内独立运行第 4 项探针——禁用 `insert_pending_task_in_tx` 1:1 宿主持链置换——`native` 与 `js` 均精准变红 `exitCode=2`；`RUNTIME_MBTI_REMOVED_LINES=0`；`check_q06_gates.mjs . --base-ref d61f6a0` 退出码 `0`，`9/9` 通过，`violations = []`，`orphanDbsForWorktree = []`，`totalAxiomTestDbs = 0`）。
  3. 门禁预期（`bash scripts/ci.sh` 退出码 `0`，且 `M-01` 具备标为 `已完成` 与退休 `R-04` 的全部条件）：**命中**（干净克隆 `bash scripts/ci.sh` 退出码 `0`，`wasm-gc 10/10`、`native 119/119`、`js 119/119`；跑后 `check_q06_gates.mjs` 复核 `totalAxiomTestDbs = 0`）。
  4. 投入与估算核对（工作者 `15–20 min`、验收者 `7–10 min`；`M-01` 预计 2 圈）：**命中**（工作者约 `12 min`，验收者约 `5 min`；`M-01` 实测 2 圈完成，累计耗时优于原假设，`C = 7` 无需调整）。
  5. 偏离核对：工作者无偏离。
- **本轮写下的预期与预计投入**（面向 Cycle 3 `M-02 Step 2.1`）：
  - 预期 1（推进）：`Q06-C2-P1` 与 `Q06-C2-P2` 在 `--target native` 与 `--target js` 双后端及真实 PostgreSQL 多连接并发（`@async.with_task_group` + `max_connections >= 8`）上等量通过，`q06ContractCellsPassing >= 7` 且 `unknownCount == 0`；
  - 预期 2（兼容与隔离）：`check_q06_contracts.mjs . --contract 1` 保持 `5/5` 零退化，`check_q06_gates.mjs .` 退出码 `0`（0 写边界违例、0 孤儿 PG 库），且至少 1 项面向 `M-02 Step 2.1` 的真实坏真值探针双后端必红留证；
  - 预期 3（门禁）：`bash scripts/ci.sh` 退出码 `0`（`native >= 119`, `js >= 119` 零退化 + 新增通过）；
  - 预计投入：工作者 `18–22 min`，独立验收者 `7–10 min`。
- **偏离说明**：切换至 `M-02` 时因 `M-02` 与 `M-01` 沿用同一连续进度量 `q06-contract-cells-passing(up)`（`0 -> 5 -> 9 -> 12`），故使用 `progress append 5` 保持同口径连续序列 `0, 3, 5` 而非 `progress redefine` 跨口径分割，进度量对剩余工作的连续可见性目的完全满足。
- **证据位置**：
  - `docs/axiom-async-computations/axiom-async-computations.md`（状态头：`cycle: 2/7`, `current-milestone: M-02`, `milestones: 1/3`, `risks: 4/6`, `progress: 0, 3, 5`, `next-step: M-02 Step 2.1`；`M-01`=`已完成`、`R-04`=`已退休`）
  - `docs/axiom-async-computations/axiom-async-computations-acceptance.md`
  - 干净克隆 `/tmp/axiom-q06-verify-c2-77199`（核验与独立坏真值探针后已清理）全量实测：`RUNTIME_MBTI_REMOVED_LINES=0`、`PRE_GATES_EXIT=0 (9/9)`、`check_q06_contracts.mjs --contract 1` 退出码 `0`（`5/5`, `native 119/119`, `js 119/119`, `unknown=0`, `gatesExit=0`）、`CI_EXIT=0`、`POST_GATES_EXIT=0 (totalAxiomTestDbs=0)`、独立坏真值探针 Probe A（禁用 1:1 宿主持链置换）`native`/`js` 双红 `exitCode=2`。
- **本轮用量**：无（执行环境未报告 token/费用明细）。
- **活动墙钟**：约 5 分钟。
- **下一步**：`M-02 Step 2.1`（由主 agent 派发新工作者执行）。

---

## [Cycle 3 / M-02 Step 2.1] 主 agent — 派发工作者

- **模型与强度**：Gemini 4 Neon (High)（子 agent：`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：Cycle 2 独立验收结论为 `接受`（`M-01` 标为 `已完成`，`R-04` 标为 `已退休`，`milestones: 1/3`，`risks: 4/6`，`cycle: 2/7`，`progress: 0, 3, 5`，`C = 7` 估算核对点命中无需调整）；核对状态头与验收记录「下一步要达成的结果」完全一致（均指向 `M-02 Step 2.1`），现派发全新工作者执行 `M-02 Step 2.1`。
- **上一轮预期核对**：Cycle 2 全部预期命中且验收墙钟约 5 分钟。
- **本轮预期与预计投入**：按验收记录「下一步要达成的结果」推进 `M-02 Step 2.1`（真实 PostgreSQL 多连接并发 `handle_async_return` 防覆写零死锁、`RequireSerializableRetry` 升级与冲突重试收敛，达成 `Q06-C2-P1, Q06-C2-P2` 并推送检查点至 `origin axiom-async-computations`）；预计工作者活动墙钟 18–22 分钟。
- **偏离说明**：无。
- **证据位置**：`docs/axiom-async-computations/axiom-async-computations-acceptance.md`
- **本轮用量**：无。
- **活动墙钟**：< 1 分钟。
- **下一步**：等待工作者完成 `M-02 Step 2.1`、推送检查点并写入「工作者提案」。


## [Cycle 3 / M-02 Step 2.1] 工作者 — 真实 PG 并发投递与可重试事务验证及检查点提交

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：完成 `M-02 Step 2.1`（代码检查点提交 `91b4611`），在 `src/async_computations/async_concurrency_and_retry_test.mbt` 落地 `[Q06-C2-P1]`（真实 PG `max_connections=10` + `@async.with_task_group` 同任务 4 路竞态、同分区双序竞态含跨宿主共享自定义 `freshnessKey`、真实 TOCTOU 陈旧覆写防线、5 路逆序无死锁压测）与 `[Q06-C2-P2]`（SQLite + 真实 PG `RequireSerializableRetry` 自动升级与回滚、`RetryableWriteConflict`/`40001`/`40P01`/`55P03`/晚阶段 `before_commit` `40001` 自动重试、重试耗尽结构化报错与恢复、真实 PG 多连接 SSI `40001` 写偏斜并发重试收敛及同任务升级竞态）；完成 3 项真实生产代码坏真值探针（禁用 PG `FOR UPDATE`、移除 `RequireSerializableRetry` 透传、缩窄为单行 `WHERE id = $1 FOR UPDATE`）双后端均精准变红且还原后全绿；`check_q06_contracts.mjs . --contract 1` 退出码 `0`（`5/5` 零退化），`Q06-C2-P1` 与 `Q06-C2-P2` 双后端等量通过（`q06ContractCellsPassing = 7/12`, `unknownCount = 0`），`check_q06_gates.mjs .` 退出码 `0`（`9/9`, `0` 写边界违例, `0` 孤儿库），`bash scripts/ci.sh` 退出码 `0`（`121/121`）；`M-02` 按计划保持 `开放`，推送检查点至 `origin axiom-async-computations`。
- **上一轮预期核对**：本轮为工作者执行步，预期核对由 Cycle 3 独立验收者完成（自测显示全部 3 条预期均已达成）。
- **本轮写下的预期与预计投入**：提案下一步 `M-02 Step 2.2`（实现并验证 `cleanup_async_tasks` 达成 `Q06-C2-R1, Q06-C2-R2`，`progress: 7 -> 9`，坏真值自查后标 `M-02` 为 `待审`），预计工作者 `18–22 min`、独立验收者 `7–10 min`。
- **偏离说明**：无。
- **证据位置**：
  - 代码检查点提交：`91b4611`
  - `docs/axiom-async-computations/axiom-async-computations-acceptance.md`（「工作者提案」段）
  - `docs/axiom-async-computations/evidence/cycle-3/self_check_bad_truth.log`
  - `docs/axiom-async-computations/evidence/cycle-3/check_q06_contracts_c1.log`
  - `docs/axiom-async-computations/evidence/cycle-3/check_q06_contracts_c2.log`
  - `docs/axiom-async-computations/evidence/cycle-3/check_q06_gates.log`
  - `docs/axiom-async-computations/evidence/cycle-3/ci.log`
- **本轮用量**：无（执行环境未报告 token/费用明细）。
- **活动墙钟**：约 15 分钟。
- **下一步**：交由 Cycle 3 独立验收者在干净克隆上核验 `M-02 Step 2.1`。

---

## [Cycle 3 / M-02 Step 2.1] 主 agent — 派发独立验收者

- **模型与强度**：Gemini 4 Neon (High)（子 agent：`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：已核对工作者完成检查点提交（`91b4611`、`b7129fe`，已推送至 `origin axiom-async-computations`）并填写「工作者提案」（`M-02` 按计划保持 `开放`），现派发 Cycle 3 独立验收者在干净克隆上复验 `M-02 Step 2.1`。
- **上一轮预期核对**：工作者已按步交付并留证，具体结论与进度量待独立验收者判定。
- **本轮预期与预计投入**：独立验收者在干净克隆上复验 `Q06-C2-P1`、`Q06-C2-P2`、`Q06-C1-S1..S5` 零退化、`check_q06_gates.mjs`、`bash scripts/ci.sh` 及对抗性审查；预计验收活动墙钟 7–10 分钟。
- **偏离说明**：无。
- **证据位置**：commits `91b4611` / `b7129fe`、`docs/axiom-async-computations/axiom-async-computations-acceptance.md`
- **本轮用量**：无。
- **活动墙钟**：< 1 分钟。
- **下一步**：等待 Cycle 3 独立验收者返回结论。


## [Cycle 3 / M-02 Step 2.1] 独立验收者 — 干净克隆复验、对抗审查与独立坏真值探针

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：`接受`（在提交 `b7129fe` / 代码提交 `91b4611` 的干净克隆上独立复验全部预期命中，未发现阻塞性实现缺陷或验证缺口；`progress` 追加实测值 `7`（`0, 3, 5, 7`），`cycle` 推进至 `3/7`，`M-02` 按计划保持 `开放`，`next-step` 推进至 `M-02 Step 2.2`）。
- **上一轮预期核对**：
  1. 推进预期（`Q06-C2-P1` 与 `Q06-C2-P2` 在 `--target native` 与 `--target js` 双后端及真实 PostgreSQL 多连接并发上等量通过，`q06ContractCellsPassing >= 7`, `unknownCount == 0`）：**命中**（干净克隆 `/tmp/axiom-q06-verify-c3-98117` 实测 `q06ContractCellsPassing = 7/12`，`Q06-C2-P1` 与 `Q06-C2-P2` 均 `nativeOk=1, jsOk=1`，`unknownCount = 0`，`gatesExit = 0`）。
  2. 兼容与隔离预期（`check_q06_contracts.mjs . --contract 1` 保持 `5/5` 零退化、`check_q06_gates.mjs .` 退出码 `0`、0 写边界违例、0 孤儿 PG 库、至少 1 项真实坏真值探针双后端必红留证）：**命中**（`C1_EXIT=0` `5/5`；`RUNTIME_MBTI_REMOVED_LINES=0`；`PRE_GATES_EXIT=0` 与 `POST_GATES_EXIT=0` `9/9`, `violations=[]`, `orphanDbsForWorktree=[]`, `totalAxiomTestDbs=0`；核验工作者 3 项留证 `evidence/cycle-3/self_check_bad_truth.log`，并独立执行 2 项真实坏真值探针——Probe A 移除 `handle.mbt` `RetryableWriteConflict`/`DriverError::RetryableConflict` 透传、Probe B 将 `engine.mbt` PG 锁缩窄为单行 `WHERE id = $1 FOR UPDATE`——`native`/`js` 均精准变红 `exit=2`，跑后 `totalAxiomTestDbs=0`）。
  3. 门禁预期（`bash scripts/ci.sh` 退出码 `0`，`native >= 119`, `js >= 119` 零退化 + 新增通过）：**命中**（干净克隆 `bash scripts/ci.sh` 退出码 `0`，`wasm-gc 10/10`、`native 121/121`、`js 121/121`）。
  4. 投入预期（工作者 `18–22 min`，验收者 `7–10 min`）：**命中**（工作者约 `15 min` 且全部主要预期命中；验收者约 `4 min`）。
  5. 偏离核对：工作者无偏离。
- **本轮写下的预期与预计投入**（面向 Cycle 4 `M-02 Step 2.2`）：
  - 预期 1（推进）：`check_q06_contracts.mjs . --contract 2` 退出码 `0`，`Q06-C2-P1, Q06-C2-P2, Q06-C2-R1, Q06-C2-R2` 全部 `4/4` 在 `native`/`js` 双后端及 SQLite + 真实 PG 等量通过（`q06ContractCellsPassing >= 9`, `unknownCount == 0`）；
  - 预期 2（坏真值敏感性与兼容隔离）：至少 2 项面向 `cleanup_async_tasks` 的真实坏真值探针双后端必红留证，`check_q06_contracts.mjs . --contract 1` 保持 `5/5` 零退化，`check_q06_gates.mjs .` 退出码 `0`（0 写边界违例、0 孤儿 PG 库）；
  - 预期 3（门禁）：`bash scripts/ci.sh` 退出码 `0`（`wasm-gc 10/10`、`native >= 123`、`js >= 123`），且 `M-02` 标为 `待审` 并具备标 `已完成` 与退休 `R-05` 的全部条件；
  - 预计投入：工作者 `18–22 min`，独立验收者 `7–10 min`。
- **偏离说明**：无。
- **证据位置**：
  - `docs/axiom-async-computations/axiom-async-computations.md`（状态头：`cycle: 3/7`, `current-milestone: M-02`, `milestones: 1/3`, `risks: 4/6`, `progress: 0, 3, 5, 7`, `next-step: M-02 Step 2.2`）
  - `docs/axiom-async-computations/axiom-async-computations-acceptance.md`
  - 干净克隆 `/tmp/axiom-q06-verify-c3-98117`（核验与独立探针后已清理）全量实测：`RUNTIME_MBTI_REMOVED_LINES=0`、`PRE_GATES_EXIT=0 (9/9)`、`check_q06_contracts.mjs --contract 1` 退出码 `0`（`5/5`, `q06ContractCellsPassing=7/12`, `native 121/121`, `js 121/121`, `unknown=0`, `gatesExit=0`）、`check_q06_contracts.mjs --contract 2 --pkg src/async_computations`（`Q06-C2-P1/P2` `nativeOk=1, jsOk=1`, `unknown=0`, `gatesExit=0`）、`CI_EXIT=0`、`POST_GATES_EXIT=0 (totalAxiomTestDbs=0)`、独立坏真值探针 Probe A & Probe B 均 `native`/`js` 双红 `exit=2`。
- **本轮用量**：无（执行环境未报告 token/费用明细）。
- **活动墙钟**：约 4 分钟。
- **下一步**：`M-02 Step 2.2`（由主 agent 派发新工作者执行）。

---

## [Cycle 4 / M-02 Step 2.2] 主 agent — 派发工作者

- **模型与强度**：Gemini 4 Neon (High)（子 agent：`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：Cycle 3 独立验收结论为 `接受`（`cycle: 3/7`、`progress: 0, 3, 5, 7`、`0` 缺陷、全部预期命中）；核对状态头与验收记录「下一步要达成的结果」完全一致（均指向 `M-02 Step 2.2`），现派发全新工作者执行 `M-02 Step 2.2`。
- **上一轮预期核对**：Cycle 3 全部预期命中且验收墙钟约 4 分钟。
- **本轮预期与预计投入**：按验收记录「下一步要达成的结果」推进 `M-02 Step 2.2`（`cleanup_async_tasks` 终态过滤、活跃态 fail-fast、防陈旧复活分区保护、`SERIALIZABLE` 升级、逐表独立事务隔离与 `MaintenanceFailed` 汇总报告，达成 `Q06-C2-R1, Q06-C2-R2`，完成坏真值自查，推送检查点并将 `M-02` 标为 `待审`）；预计工作者活动墙钟 18–22 分钟。
- **偏离说明**：无。
- **证据位置**：`docs/axiom-async-computations/axiom-async-computations-acceptance.md`
- **本轮用量**：无。
- **活动墙钟**：< 1 分钟。
- **下一步**：等待工作者完成 `M-02 Step 2.2`、推送检查点、标 `M-02` 为 `待审` 并写入「工作者提案」。


## [Cycle 4 / M-02 Step 2.2] 工作者 — `cleanup_async_tasks` 实现、坏真值自查与标 `M-02` 为 `待审`

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：完成 `M-02 Step 2.2`（代码检查点提交 `c13c1a1`），在 `src/async_computations/{types.mbt,engine.mbt}` 实现 `AsyncCleanupHookContext` 与 `AsyncComputationEngine::cleanup_async_tasks`（活跃协议态与空状态列表 fail-fast `InvalidCleanupStatus`、防陈旧复活未投递分区跳过保护及 PG 升序 `FOR UPDATE` 无死锁分批删除、`on_tasks_deleted` / 下游任务表订阅计算 / `before_commit` 触发 `RequireSerializableRetry` 自动升级 `SERIALIZABLE` 与冲突重试、逐表独立可重试事务隔离及结构化 `MaintenanceFailed` 报告），并在 `src/async_computations/async_cleanup_test.mbt` 落地覆盖 SQLite 与真实 PostgreSQL × `native`/`js` 的 `[Q06-C2-R1]` 与 `[Q06-C2-R2]`；完成 3 项真实生产代码坏真值探针自查（移除 `live_keys` 分区保护、破坏逐表独立事务隔离、禁用活跃态 fail-fast）双后端均精准变红（`native_exit=2, js_exit=2`）且还原后全绿；`check_q06_contracts.mjs . --contract 1` 退出码 `0`（`5/5` 零退化），`check_q06_contracts.mjs . --contract 2` 退出码 `0`（`4/4`, `q06ContractCellsPassing = 9/12`, `unknownCount = 0`, `gatesExit = 0`），`bash scripts/ci.sh` 退出码 `0`（`wasm-gc 10/10`, `native 123/123`, `js 123/123`），`check_q06_gates.mjs .` 退出码 `0`（`9/9`, `0` 写边界违例, `0` 孤儿 PG 库），`src/runtime/pkg.generated.mbti` 相对基线 `d61f6a0` 零既有行删除；已在设计文档将 `M-02` 标为 `待审` 并推送至 `origin axiom-async-computations`。
- **上一轮预期核对**：本轮为工作者执行步，预期核对由 Cycle 4 独立验收者完成（自测显示全部 3 条预期均已达成）。
- **本轮写下的预期与预计投入**：提案 `M-02` 验收通过并退休 `R-05` 后进入 `M-03 Step 3.1`（达成 `Q06-C3-Z1..Z3`，`progress: 9 -> 12`，`AXIOM_ASYNC_FUZZ_SEEDS=150` 双后端零失败），预计工作者 `20–25 min`、独立验收者 `8–12 min`。
- **偏离说明**：无。
- **证据位置**：
  - 代码检查点提交：`c13c1a1`
  - `docs/axiom-async-computations/axiom-async-computations-acceptance.md`（「工作者提案」段）
  - `docs/axiom-async-computations/evidence/cycle-4/runtime_mbti_diff.log`
  - `docs/axiom-async-computations/evidence/cycle-4/self_check_bad_truth.log`
  - `docs/axiom-async-computations/evidence/cycle-4/check_q06_contracts_c1.log`
  - `docs/axiom-async-computations/evidence/cycle-4/check_q06_contracts_c2.log`
  - `docs/axiom-async-computations/evidence/cycle-4/check_q06_gates.log`
  - `docs/axiom-async-computations/evidence/cycle-4/ci.log`
- **本轮用量**：无（执行环境未报告 token/费用明细）。
- **活动墙钟**：约 17 分钟。
- **下一步**：交由 Cycle 4 独立验收者在干净克隆上执行完整 `M-02` 里程碑待审复验与 `R-05` 风险退休核验。
