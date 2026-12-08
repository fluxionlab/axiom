# Activity 多步交互工作流、Gateway 编排与工作流生成式模糊测试（Q-05）— 运行记录

> `generated-by: orchestrated-task | template-sha256: 3fd969da1032 | generated-at: 2026-12-08`
>
> **队列接力条款**：本任务属于队列 `/Users/camus/Work/fluxionlab/axiom/docs/axiom-roadmap/axiom-roadmap.md`。主 agent 在任何终止出口（状态头 status 为 已完成、停止尝试、不可实现 或 协议失败）向用户报告之后，使用 `prompt/skill/new-antigravity-session.md` 中的方法启动一个新的 chat，prompt 为 `Please execute /Users/camus/Work/fluxionlab/axiom/docs/axiom-roadmap/axiom-roadmap.md`，启动参数 `-w /Users/camus/Work/fluxionlab/axiom --model gemini-4-neon-high`，只要启动就可以结束，不要自己执行队列文档。主会话中断后恢复的主 agent 到终态时同样执行本条。

---

## [Design d0] 主 agent — 首次进入立项与契约判定器建置

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：完成任务文件 `docs/axiom-activity-workflows/axiom-activity-workflows-task.md` 生成与自检、基线全量 `bash scripts/ci.sh` 验证（`2a88bf4dbef9e4ee85428bcb06c5ef9296cfc939`，`wasm-gc 10/10`、`native 113/113`、`js 113/113`）、Q-03 冻结接口源码核验（退休 `R-01`）、可执行判定器 `reference/check_q05_gates.mjs` 与 `reference/check_q05_contracts.mjs` 建置及负向资格化探针验证、8 样本实测单位成本（中位 `16.3 ms/test`），以及七部分设计文档 `docs/axiom-activity-workflows/axiom-activity-workflows.md` 起草；准备派发独立评审（首次立项的评审）。
- **上一轮预期核对**：首次进入，无上一轮预期。
- **本轮预期与预计投入**：预期独立评审核验 4 项评审条件后给出明确结论（`通过` 或具象 `open` 阻塞项），预计独立评审耗时 `4–7 分钟`（参考 Q-03 均值 `4.75 min/轮`）。
- **偏离说明**：无。
- **证据位置**：
  - 任务文件：`docs/axiom-activity-workflows/axiom-activity-workflows-task.md`
  - 设计文档：`docs/axiom-activity-workflows/axiom-activity-workflows.md`
  - 可执行判定器：`docs/axiom-activity-workflows/reference/check_q05_gates.mjs`、`docs/axiom-activity-workflows/reference/check_q05_contracts.mjs`
  - 立项切片与资格化证据：`docs/axiom-activity-workflows/evidence/d0/gates_baseline.json`、`gates_neg_selftest.json`、`contracts_baseline.json`、`contracts_neg_selftest.json`、`unit_cost_probe.json`
- **本轮用量**：无（执行环境未报告 token/费用明细）。
- **活动墙钟**：约 8 分钟。
- **下一步**：使用 runner 校验状态头落盘，派发独立评审（进入方式：首次立项的评审）。

---

## [Design d0 派发] 主 agent → 独立评审（首次立项的评审）

- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：已按状态头（`status: 立项中`、`design-round: 0/3`、`next-step: 待评审`）派发独立评审执行首次立项评审。
- **上一轮预期核对**：无。
- **本轮预期与预计投入**：等待独立评审返回并按账本与状态头结论执行；预计 4–7 分钟。
- **偏离说明**：无。
- **证据位置**：`docs/axiom-activity-workflows/axiom-activity-workflows.md`、`docs/axiom-activity-workflows/axiom-activity-workflows-review.md`
- **本轮用量**：无。
- **活动墙钟**：< 1 分钟。
- **下一步**：等待独立评审（首次立项的评审）结束。

---

## [Design d0 评审] 独立评审 — 首次立项评审

- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：**`需要修订`**（`design-round: 0/3 -> 1/3`，新增 3 项阻塞问题 `L-01`、`L-02`、`L-03` 与 1 项注意事项 `L-04`）。
- **上一轮预期核对**：
  - 预期 1（独立评审核验 4 项评审条件后给出明确结论）：**命中** — 已逐项核验 4 项评审条件并产出具象 `open` 阻塞项 `L-01..L-03`（证据：`docs/axiom-activity-workflows/axiom-activity-workflows-review.md`）。
  - 预期 2（预计耗时 `4–7 分钟`）：**未命中（略长/符合预期范围内）** — 实际活动墙钟约 8 分钟（因深入核验 `core`/`driver`/`storage`/`runtime` 源码、`interaqt` 权威参考与双判定器自测）。
- **本轮预期与预计投入**：
  - 预期 1：主 agent 在 `d1` 修订中先执行 `snapshot design-d0`，消除 `M-01 Step 1.1` 与 `check_q05_gates.mjs` (`G2`) 的 `computations` 依赖冲突（闭合 `L-01`）。
  - 预期 2：`check_q05_gates.mjs` (`G7`) 改为与 `src/driver/pg_common.mbt` 一致的 `fnv1a32_hex` 并增加 `G7`（含 `5432` 拦截）负向探针，`check_q05_contracts.mjs` 拦截 `nativeRun.ok`/`jsRun.ok` 为 `false` 或未标签测试失败，重跑负向自测与基线切片（闭合 `L-02`）。
  - 预期 3：将 `M-01` 调整为真正的端到端竖切片，并对 `R-01`（`D-04` 零侵占集成）补齐真实代码路径的最小验证实验或明确纳入 `M-01` 竖切首个风险验证（闭合 `L-03`）。
  - 预计投入：主 agent 再设计 6–10 分钟，下一轮独立评审 4–6 分钟。
- **偏离说明**：无（仅补充了账本表头以适配 `prompt/skill/cycle.mjs ledger add` 格式要求）。
- **证据位置**：
  - 评审账本：`docs/axiom-activity-workflows/axiom-activity-workflows-review.md`
  - 设计文档状态头：`docs/axiom-activity-workflows/axiom-activity-workflows.md`（`design-round: 1/3`）
  - 源码核验依据：`src/driver/pg_common.mbt:100-112,372-374`、`src/core/schema.mbt:1724,2098-2113,2435-2578`、`src/storage/table_map.mbt:445-515,1571,2176`、`src/storage/sql_compiler.mbt:556-573,1158-1171`、`src/storage/atomic.mbt:511-557`、`src/runtime/controller.mbt:940-1334`
  - 判定器复核：`docs/axiom-activity-workflows/reference/check_q05_gates.mjs`、`docs/axiom-activity-workflows/reference/check_q05_contracts.mjs`
- **本轮用量**：无（执行环境未报告 token/费用明细）。
- **活动墙钟**：约 8 分钟。
- **下一步**：交回主 agent 按「再设计」流程保存 `design-d0` 快照并逐项回应 `L-01`、`L-02`、`L-03`，修订完成后再次派发独立评审。

---

## [Design d1 再设计] 主 agent — 回应 L-01..L-03、真实 D-04 竖切实验与判定器加固

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：已完成 `snapshot design-d0` 并逐项闭合全部 3 项阻塞问题（`L-01`、`L-02`、`L-03`），同步采纳 `L-04` 提示，重新派发独立评审（`design-round: 1/3`）。
  - `L-01`（已修）：统一 `D-04` 与 `M-01`/`M-02` 移除 `src/activity/moon.pkg` 对 `computations` 的任何依赖（`REQ-07` 改用 `@runtime.ComputationHandle` 插件验证），并在 `check_q05_gates.mjs` 增补 `neg-forbidden-computations-dep` 负向探针。
  - `L-02`（已修）：`check_q05_gates.mjs` (`G7`) 改用与 `src/driver/pg_common.mbt` 完全一致的 `fnv1a32_hex`（本 worktree=`7cee2017`）、新增 `validatePgUrl` 拒绝 `5432` 与缺省端口及 3 项 `G7` 负向探针；`check_q05_contracts.mjs` 新增 `runHealth` 强制拦截非零退出与未标签测试失败及 2 项负向探针；全部 `8/8` 门禁探针与 `8/8` 契约探针通过并重跑 `d1` 基线切片。
  - `L-03`（已修）：将 `M-01` 重构为真正的端到端竖切片（Arena 基础声明/编译 → `ActivityManager` → `Controller::dispatch` → SQLite & 真实 PG 持久化/CAS/幂等重放 + `G1..G7`，进度 `0 -> 4`，在 `M-01` 即退休 `R-03`）；并在隔离克隆真实 `core`+`driver`+`storage`+`runtime` 代码路径执行了 SQLite + 真实隔离 PG（`127.0.0.1:55439`）双后端最小验证实验（`native 2/2 ok`、`js 2/2 ok`，零警告、零修改本 worktree `src/`），以实测证据退休 `R-01`，并顺带捕获并锁定 PG `JSONB` 空格规范化须始终经 `@json.parse` 解析的跨方言规则（写入 `D-03`）。
- **上一轮预期核对**：
  - 预期 1（先存 `design-d0` 并消除 `L-01`）：**命中**（`evidence/snapshots/design-d0/`、`evidence/d1/gates_neg_selftest.json`）。
  - 预期 2（修 `G7` `fnv1a32_hex` + `5432` 拦截与 `check_q05_contracts.mjs` `runHealth` 并重跑负向自测与基线切片）：**命中**（`evidence/d1/gates_neg_selftest.json`、`contracts_neg_selftest.json`、`gates_baseline.json`、`contracts_baseline.json`）。
  - 预期 3（`M-01` 改为端到端竖切片并对 `R-01`/`D-04` 完成真实代码路径最小验证实验）：**命中**（`evidence/d1/d04_vertical_experiment.log`、`axiom-activity-workflows.md` 第 1、3、4、6 节）。
- **本轮预期与预计投入**：预期独立评审核验 `L-01..L-03` 全部闭合及 4 项评审条件满足后判 `通过` 并写入 `M-01 Step 1.1` 为 `next-step`；预计独立评审耗时 `4–6 分钟`。
- **偏离说明**：无。
- **证据位置**：
  - 快照：`docs/axiom-activity-workflows/evidence/snapshots/design-d0/`
  - `d1` 实验与判定器证据：`docs/axiom-activity-workflows/evidence/d1/d04_vertical_experiment.log`、`gates_neg_selftest.json`、`contracts_neg_selftest.json`、`gates_baseline.json`、`contracts_baseline.json`
  - 账本与设计：`docs/axiom-activity-workflows/axiom-activity-workflows-review.md`、`docs/axiom-activity-workflows/axiom-activity-workflows.md`
- **本轮用量**：无。
- **活动墙钟**：约 7 分钟。
- **下一步**：派发独立评审（进入方式：首次立项的评审，`design-round: 1/3`）。

---

## [Design d1 评审] 独立评审 — 首次立项复核与立项通过

- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：**`通过`**（`status: 立项中 -> 实现中`，`L-01..L-03` 全部核验闭合，4 项评审条件全部满足；`next-step` 已设为 `M-01 Step 1.1`，验收记录初始「下一步要达成的结果」已写入）。
- **上一轮预期核对**：
  - 预期 1（独立评审核验 `L-01..L-03` 全部闭合及 4 项评审条件满足后判 `通过` 并写入 `M-01 Step 1.1` 为 `next-step`）：**命中** — 已通过 `diff design-d0`、核对 `src/driver/pg_common.mbt` 与 `src/runtime/pkg.generated.mbti` 源码，并独立复跑双判定器 `--self-test-negative`（8/8 + 8/8 全绿）及基线切片确认 `L-01..L-03` 均成立（证据：`docs/axiom-activity-workflows/axiom-activity-workflows-review.md`、`docs/axiom-activity-workflows/axiom-activity-workflows.md`）。
  - 预期 2（预计独立评审耗时 `4–6 分钟`）：**命中** — 实际活动墙钟约 3 分钟。
- **本轮预期与预计投入**：
  - 预期 1（进度推进）：M-01 Step 1.1 完成后，`check_q05_contracts.mjs . --contract all` 测得 `passedCount >= 4`（`Q05-C1-Z1`、`Q05-C2-Z1`、`Q05-C2-Z4`、`Q05-C3-Z4` 均为 `passed`）且 `runHealth.healthy == true`，进度量 `0 -> 4`。
  - 预期 2（风险退休）：`R-03` 经 SQLite 与真实 PG 双库双后端竖切测试验证通过，无未闭合阻塞缺陷。
  - 预期 3（门禁卫生）：`check_q05_gates.mjs .`（`G1..G7` 全绿）与全量 `bash scripts/ci.sh` 均以退出码 `0` 通过，零 `.mbti` 漂移、零 PG 孤儿库。
  - 预计投入：工作者 Step 1.1 约 `20–25 分钟`，验收者 Cycle 1 约 `8–10 分钟`。
- **偏离说明**：无。
- **证据位置**：
  - 评审账本：`docs/axiom-activity-workflows/axiom-activity-workflows-review.md`
  - 设计文档状态头：`docs/axiom-activity-workflows/axiom-activity-workflows.md`（`status: 实现中`、`next-step: M-01 Step 1.1`）
  - 初始验收记录：`docs/axiom-activity-workflows/axiom-activity-workflows-acceptance.md`
  - 独立复核对象：`src/driver/pg_common.mbt:100-112,177-235,372-374`、`src/runtime/pkg.generated.mbti`、`docs/axiom-activity-workflows/reference/check_q05_gates.mjs`、`docs/axiom-activity-workflows/reference/check_q05_contracts.mjs`、`docs/axiom-activity-workflows/evidence/d1/*`
- **本轮用量**：无（执行环境未报告 token/费用明细）。
- **活动墙钟**：约 3 分钟。
- **下一步**：交回主 agent 按「派发一步」派发工作者执行 `M-01 Step 1.1`。

---

## [Cycle 1 / M-01 Step 1.1 派发] 主 agent → 工作者

- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：独立评审 `d1` 结论为 **`通过`**（`status: 实现中`、`next-step: M-01 Step 1.1`），核对状态头与验收记录「下一步要达成的结果」完全一致；已派发工作者执行 `M-01 Step 1.1`。
- **上一轮预期核对**：
  - 预期（独立评审核验 `L-01..L-03` 全部闭合后判 `通过` 并写入 `M-01 Step 1.1`）：**命中**（评审耗时约 3 分钟，低于预计 4–6 分钟且主要预期全命中；见 `axiom-activity-workflows-review.md`）。
- **本轮预期与预计投入**：等待工作者完成 `M-01 Step 1.1`、提交检查点并填写「工作者提案」；预计工作者耗时 `20–25 分钟`。
- **偏离说明**：无。
- **证据位置**：`docs/axiom-activity-workflows/axiom-activity-workflows.md`、`docs/axiom-activity-workflows/axiom-activity-workflows-acceptance.md`
- **本轮用量**：无。
- **活动墙钟**：< 1 分钟。
- **下一步**：等待工作者完成 `M-01 Step 1.1` 后核对检查点提交与「工作者提案」并派发 Cycle 1 独立验收者。


---

## [Cycle 1 / M-01 Step 1.1 工作者] 工作者 — 端到端竖切片实现与自查

- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **结论**：完成 `M-01 Step 1.1` 全部实现与自查，已标 `M-01` 为 `待审` 并提交代码检查点 `d820bdb615373603a4715d34cf31a488e13c61a9`（随后提交文档与证据并推送 `origin axiom-activity-workflows`），交 Cycle 1 独立验收者复验。
- **上一轮预期核对**（自查记录，最终由独立验收者判定）：
  - 预期 1（进度推进 `passedCount >= 4` 且 `runHealth.healthy == true`）：本地复跑 `check_q05_contracts.mjs . --contract all` 实测 `passedCount = 4`（`Q05-C1-Z1`、`Q05-C2-Z1`、`Q05-C2-Z4`、`Q05-C3-Z4`），`failedCount = 0`，`runHealth.healthy = true`（`evidence/cycle-1/contracts.json`）。
  - 预期 2（`R-03` 双库双后端事件唯一绑定）：单步与多步 `BusinessTransactionScope` 均在 SQLite 与真实隔离 PG（`127.0.0.1:55439`）通过。
  - 预期 3（`check_q05_gates.mjs` `G1..G7` 全绿 + 全量 `bash scripts/ci.sh` 退出码 `0`）：实测 `7/7 passed`、`ci.sh` `0` 退出码（`wasm-gc 10/10`、`native 118/118`、`js 118/118`）。
- **本轮预期与预计投入**：预期 Cycle 1 独立验收者在干净克隆上复验 M-01 通过并退休 `R-03`，推进至 `M-02 Step 2.1`；预计验收耗时 `8–10 分钟`。
- **偏离说明**：无。
- **证据位置**：
  - 代码与接口：`src/activity/{moon.pkg,errors.mbt,types.mbt,graph.mbt,state.mbt,manager.mbt,activity_vertical_test.mbt,pkg.generated.mbti}`（commit `d820bdb615373603a4715d34cf31a488e13c61a9`）
  - 验收命令输出：`docs/axiom-activity-workflows/evidence/cycle-1/{gates.json,contracts.json,gates_neg_selftest.json,contracts_neg_selftest.json,ci.log}`
  - 工作者提案：`docs/axiom-activity-workflows/axiom-activity-workflows-acceptance.md`（「工作者提案」段）
- **本轮用量**：无（执行环境未报告 token/费用明细）。
- **活动墙钟**：约 18 分钟。
- **下一步**：交回主 agent 核对检查点提交与「工作者提案」并派发 Cycle 1 独立验收者。
