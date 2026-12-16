# 运行记录：Axiom v2.1 声明式准入、Mealy 状态机代数闭合与托管运行时（Q-02）

<!-- generated-by: orchestrated-task | template-sha256: 455f8a9a10ab | generated-at: 2026-12-16 -->

本任务属于队列 `/Users/camus/Work/fluxionlab/axiom-v2-1-main/docs/axiom-v2-1/axiom-v2-1.md`。主 agent 在任何终止出口（状态头 status 为 已完成、停止尝试、不可实现 或 协议失败）向用户报告之后，使用 `/Users/camus/Work/fluxionlab/axiom-v2-1-main/prompt/skill/new-antigravity-session.md` 中的方法启动一个新的 chat，prompt 为 `Please execute /Users/camus/Work/fluxionlab/axiom-v2-1-main/docs/axiom-v2-1/axiom-v2-1.md`，启动参数 `-w /Users/camus/Work/fluxionlab/axiom-v2-1-main --project 25859a38-38b0-44d6-bc87-b1ab937cd468 --model gemini-4-neon-high`，只要启动就可以结束，不要自己执行队列文档。主会话中断后恢复的主 agent 到终态时同样执行本条。

## 立项 d=0 · 主 agent

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：完成任务文件生成（`docs/axiom-v21-mealy-algebra-and-managed-runtime/axiom-v21-mealy-algebra-and-managed-runtime-task.md`）、干净基线全量门禁运行（`d7c99f55754c75939ce1340fa59e6b94f6423883`，`bash scripts/ci.sh` `2m21s` 退出 `0`：`wasm-gc` `48/48`、`native` `531/531`、`js` `530/530`）、4 项立项实证实验（`evidence/d0/exp_01..04.txt`，退休立项期风险 `R-01`、`R-02`）及七部分设计文档编写，初始化状态头（`status: 立项中`、`design-round: 0/3`、`cycle: 0/8`、`milestones: 0/4`、`risks: 2/6`、`progress: 剩余未闭合编号要求数(down): 12`、`next-step: 待评审`）。
- **上一轮预期核对**：无（首轮立项）。
- **本轮预期与预计投入**：
  - 预期 1：独立评审核验 `D-01..D-10`、`R-01..R-06`、`C-01..C-03` 与 `M-01..M-04` 计划，给出明确的 `通过` 或带具体攻击对象与后果的 `需要修订` 结论。
  - 预计投入：独立评审 `4–6` 分钟。
- **偏离说明**：无。
- **证据位置**：
  - 任务文件：`docs/axiom-v21-mealy-algebra-and-managed-runtime/axiom-v21-mealy-algebra-and-managed-runtime-task.md`
  - 设计文档：`docs/axiom-v21-mealy-algebra-and-managed-runtime/axiom-v21-mealy-algebra-and-managed-runtime.md`
  - 立项实证：`docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/d0/`（`exp_01_record_reader_signatures.txt`、`exp_02_b2_ast_population.txt`、`exp_03_moonbit_syntax_probe.txt`、`exp_04_unit_cost.txt`）
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 9 分钟（含基线 `bash scripts/ci.sh` 2m21s 与 4 项实证探测）
- **下一步**：派发独立评审执行首次立项评审（`design-round: 0/3`）。

## 派发 · 主 agent（独立评审 · 首次立项评审 d=0）

- **派发对象**：独立评审（首次立项的评审，`design-round: 0/3`）
- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **派发状态**：`status: 立项中`、`design-round: 0/3`、`cycle: 0/8`、`milestones: 0/4`、`risks: 2/6`、`next-step: 待评审`
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待独立评审完成首次立项评审并读取账本与状态头结论。


## 立项评审 d=0 · 独立评审

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：`需要修订`（`design-round: 0/3 -> 1/3`，`status: 立项中`）。检出 2 项源码实证阻塞问题（`B-01`、`B-02`）与 4 项非阻塞注意事项（`N-01..N-04`）。
- **上一轮预期核对**：
  - 预期 1（独立评审核验 `D-01..D-10`、`R-01..R-06`、`C-01..C-03` 与 `M-01..M-04` 计划，给出明确的 `通过` 或带具体攻击对象与后果的 `需要修订` 结论）：**命中**（证据：`axiom-v21-mealy-algebra-and-managed-runtime-review.md`）。
  - 预计投入（`4–6` 分钟）：**命中**（实际活动墙钟约 5 分钟）。
- **本轮预期与预计投入**：
  - 预期 1：主 agent 在 `d=1/3` 完整闭合 `B-01`（明确 `erase_subject_in_tx` 嵌入 `dispatch` 时对当前在途 `_DispatchIdempotency_` / `_InteractionEvent_` 的保护或终结顺序、单一 `before_commit` 归属，以及 `BusinessTransactionScope` 延迟提交后 Blob 回收与回滚丢弃协议）与 `B-02`（对齐 `scheduled_trigger.mbt` `before_commit` 对 `leased` 行的真实行为、延期路径跳过 `target_event_source`/`on_due_patches` 语义及 `src/runtime -> src/async_computations` 显式延期信号载体），不引入新阻塞项并在次轮复审通过。
  - 预计投入：主 agent 再设计 `3–5` 分钟，次轮独立评审 `2–4` 分钟。
- **偏离说明**：无。
- **证据位置**：
  - 评审账本：`docs/axiom-v21-mealy-algebra-and-managed-runtime/axiom-v21-mealy-algebra-and-managed-runtime-review.md`
  - 设计文档状态头：`docs/axiom-v21-mealy-algebra-and-managed-runtime/axiom-v21-mealy-algebra-and-managed-runtime.md`
  - 核查源码：`src/runtime/compliance.mbt:1140-1360,1760-1975`、`src/runtime/controller.mbt:295-380,990-1065,1490-1545,2065-2140,2750-2905`、`src/runtime/business_transaction.mbt:1-390,710-780,1580-1764`、`src/async_computations/scheduled_trigger.mbt:367-510,959-1210,2960-3340`、`src/async_computations/external_process.mbt:650-715,1260-1420`、`src/async_computations/outbox.mbt:2485-2600`、`src/computations/record_state_machine.mbt:230-480,540-830,870-1215`、`src/core/compile.mbt:2105-2260,3130-3220`、`src/core/compiler_passes.mbt:930-990,2835-2890`、`src/core/schema.mbt:300-420,2560-2645`、`src/runtime/admission_snapshot.mbt:1-180,350-504`、`src/runtime/row_locking.mbt:1-168`、`src/runtime/protocol.mbt:1580-1730`、`src/runtime/post_commit.mbt:200-595`、`src/driver/types.mbt:413-428`、`src/facade.mbt:595-740`
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 5 分钟
- **下一步**：主 agent 按「再设计」流程先 `snapshot design-d0`，闭合 `B-01` 与 `B-02` 后重新派发首次立项独立评审（`design-round: 1/3`）。

## 立项修订 d=1 · 主 agent

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：已存快照 `design-d1`，逐项实质修复并闭合 `B-01`（修订 `D-07` #2 与 `C-03`：明确 `erase_subject_in_tx` `skip_event_id` / `skip_idempotency_key` / `run_before_commit=false` 与 `BusinessTransactionScope` `pending_blobs_to_delete` `SAVEPOINT` 截断及外层 `COMMIT` 后回收）与 `B-02`（修订 `D-08` #3、`R-05` 与 `C-03`：对齐 `scheduled_trigger.mbt:1148-1166` `before_commit` upsert 机制，明确跨包延期载体 `scheduled_trigger_defer_due_at_key` 与路径 A/B 在 `target_interaction` 返回后立即短路 `save_trigger_dispatch_progress` / `target_event_source` / `on_due_patches` 并返回 `Rescheduled`，补齐宿主 `due_at_property` 未改写时的下次唤醒契约）。
- **上一轮预期核对**：上轮预期独立评审给出明确 `通过` 或带具体攻击对象与后果的 `需要修订` 结论（预计 4–6 分钟）——**命中**（独立评审检出 2 项源码实证阻塞项 `B-01`/`B-02` 并给出精准行号证据）。
- **本轮预期与预计投入**：
  - 预期 1：独立评审核验 `diff design-d1` 确认 `B-01` 与 `B-02` 均已闭合且无新阻塞问题，四项评审条件全部满足，结论为 `通过`（`status -> 实现中`，`next-step -> M-01-S1`）。
  - 预计投入：独立评审 `4–6` 分钟。
- **偏离说明**：无。
- **证据位置**：
  - 快照与差异：`docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/snapshots/design-d1/`
  - 修订后设计文档：`docs/axiom-v21-mealy-algebra-and-managed-runtime/axiom-v21-mealy-algebra-and-managed-runtime.md`
  - 评审账本：`docs/axiom-v21-mealy-algebra-and-managed-runtime/axiom-v21-mealy-algebra-and-managed-runtime-review.md`
- **用量**：无
- **活动墙钟**：约 4 分钟
- **下一步**：派发独立评审执行首次立项复审（`design-round: 1/3`）。

## 派发 · 主 agent（独立评审 · 首次立项评审 d=1）

- **派发对象**：独立评审（首次立项的评审，`design-round: 1/3`）
- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **派发状态**：`status: 立项中`、`design-round: 1/3`、`cycle: 0/8`、`milestones: 0/4`、`risks: 2/6`、`next-step: 待评审`
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待独立评审完成 `d=1` 复审并读取账本与状态头结论。

## 立项评审 d=1 · 独立评审

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：`通过`（`status: 立项中 -> 实现中`，`design-round: 1/3`，`next-step: M-01-S1`）。已基于 `diff design-d1` 与源码实证核验 `B-01`（`D-07` #2 & `C-03`）与 `B-02`（`D-08` #3、`R-05` & `C-03`）均已实质闭合且无新阻塞问题，四项评审条件全部成立。
- **上一轮预期核对**：
  - 预期 1（主 agent `d=1` 预期：独立评审核验 `diff design-d1` 确认 `B-01` 与 `B-02` 均已闭合且无新阻塞问题，四项评审条件全部满足，结论为 `通过`）：**命中**（证据：`axiom-v21-mealy-algebra-and-managed-runtime-review.md`、`axiom-v21-mealy-algebra-and-managed-runtime.md` 状态头）。
  - 预计投入（`4–6` 分钟）：**命中**（实际活动墙钟约 4 分钟）。
- **本轮预期与预计投入**：
  - 预期 1（Cycle 1 `M-01-S1`）：8 个目标类型全部在 `.mbti` 导出 `pub impl RecordReader`，且根包双库测试通过 `[R : @axiom.RecordReader]` 与 `&@axiom.RecordReader` 驱动全部 8 个类型并零破坏既有调用。
  - 预期 2（Cycle 1 `M-01-S1`）：`Condition.violation_code`、`PolicyDecision`（含 `And`/`Or`/`Not` 组合与 `register_condition` 兼容）、结构化 `AdmissionDenied` 与 `ActionRejected`（含 `@secret` 脱敏负控与 `MigrationManifest` 非默认编码 / `AXIOM_Q06_SNAPSHOT` 零哈希漂移）在 SQLite 与真实 PostgreSQL、`native` 与 `js`（`src/core` 含 `wasm-gc`）全绿。
  - 预期 3（Cycle 1 `M-01-S1`）：仅推进 `M-01-S1`，交付干净检查点提交且零删减既有断言。
  - 预计投入：工作者约 `20–25` 分钟，验收者约 `10–12` 分钟。
- **偏离说明**：无。
- **证据位置**：
  - 评审账本：`docs/axiom-v21-mealy-algebra-and-managed-runtime/axiom-v21-mealy-algebra-and-managed-runtime-review.md`
  - 设计文档状态头：`docs/axiom-v21-mealy-algebra-and-managed-runtime/axiom-v21-mealy-algebra-and-managed-runtime.md`
  - 验收记录（`M-01-S1` 下一步契约与预期）：`docs/axiom-v21-mealy-algebra-and-managed-runtime/axiom-v21-mealy-algebra-and-managed-runtime-acceptance.md`
  - 核查源码与测试：`src/runtime/compliance.mbt:1760-2010`、`src/runtime/controller.mbt:2740-2960`、`src/storage/idempotency.mbt:320-380`、`src/runtime/business_transaction.mbt:250-450,535-620,1580-1764`、`src/async_computations/scheduled_trigger.mbt:420-515,1120-1185,2990-3260`、`src/async_computations/scheduled_trigger_test.mbt:1780-1910,2365-2425,4385-4480`
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 4 分钟
- **下一步**：主 agent 核对状态头与验收记录一致后，派发工作者执行 `M-01-S1`（Cycle 1）。

## 派发 · 主 agent（工作者 · M-01-S1）

- **派发对象**：工作者（`M-01-S1`）
- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **派发状态**：`status: 实现中`、`design-round: 1/3`、`cycle: 0/8`、`current-milestone: M-01`、`milestones: 0/4`、`risks: 2/6`、`next-step: M-01-S1`
- **结论摘要（立项 d=1）**：独立评审 `通过`（`B-01`/`B-02` 均已闭合，`status -> 实现中`，`next-step -> M-01-S1`）
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待工作者完成 `M-01-S1` 并提交检查点与「工作者提案」。

## Cycle 1 · 工作者（M-01-S1）

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：完成 `M-01-S1`（`REQ-01` 与 `REQ-02`）实现、双库三目标回归与代码检查点提交 `da9b0c40f2b026b9171d51a18a956855d9e8ada1`；`M-01` 保持 `开放`（`M-01-S2` 待后续完成），交验收者独立核验。
- **上一轮预期核对**：工作者不判定自身成果，留待 Cycle 1 验收者对照立项评审 `d=1` 预期核对。
- **本轮预期与预计投入**：
  - 预期 1：验收者在 `da9b0c40f2b026b9171d51a18a956855d9e8ada1` 干净克隆上复验 `M-01-S1`（B1 8 类型 `RecordReader` + `REQ-02` `PolicyDecision`/`Condition.violation_code`/`AdmissionDenied`/`ActionRejected`/脱敏/manifest 零漂移）全绿并推进至 `M-01-S2`。
  - 预计投入：验收者约 `10–12` 分钟。
- **偏离说明**：无。
- **证据位置**：
  - 代码检查点提交：`da9b0c40f2b026b9171d51a18a956855d9e8ada1`
  - 工作者提案：`docs/axiom-v21-mealy-algebra-and-managed-runtime/axiom-v21-mealy-algebra-and-managed-runtime-acceptance.md`（末尾「工作者提案」段）
  - 验证证据：`docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-1/b1_record_reader_mbti.txt`、`docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-1/mbti_diff.txt`、`docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-1/gate_results.txt`
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 26 分钟
- **下一步**：交由 Cycle 1 独立验收者核验 `M-01-S1`。

## 派发 · 主 agent（验收者 · 圈 c=1 / M-01-S1）

- **派发对象**：验收者（圈 `c=1`，核验 `M-01-S1` 检查点 `da9b0c4`）
- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **派发状态**：`status: 实现中`、`cycle: 0/8` -> 待验收者推进至 `1/8`、`current-milestone: M-01`（`开放`）
- **结论摘要（步 M-01-S1）**：工作者已提交检查点 `da9b0c4` 与文档证据 `94b1441` 并写入「工作者提案」
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待独立验收者在干净克隆上完成 `c=1` 复验并给出结论。

## Cycle 1 · 验收者（M-01-S1）

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：`接受`（代码检查点 `da9b0c40f2b026b9171d51a18a956855d9e8ada1` 通过独立干净克隆复验与对抗审查；`REQ-01`、`REQ-02` 闭合；进度量 `剩余未闭合编号要求数(down): 12 -> 10`；`cycle: 0/8 -> 1/8`；`M-01` 维持 `开放`，`next-step` 推进至 `M-01-S2`）。
- **上一轮预期核对**（对照立项评审 `d=1` 写下的 Cycle 1 预期）：
  - 预期 1（8 个目标类型全部在 `.mbti` 导出 `pub impl RecordReader`，根包双库测试通过 `[R : @axiom.RecordReader]` 与 `&@axiom.RecordReader` 驱动全部 8 个类型并零破坏既有调用）：**命中**（干净克隆 `rg` 确认 `src/runtime/pkg.generated.mbti` 7 处 + `src/pkg.generated.mbti` 1 处共 8/8 声明；`src/v21_record_reader_and_policy_test.mbt` 在 SQLite 与 PG 上对 8 类型全部调用全部 8 个方法且 `native`/`js` 232/232 全绿；见 `evidence/cycle-1/verifier_c1_report.txt`）。
  - 预期 2（`Condition.violation_code`、`PolicyDecision` 含 `And`/`Or`/`Not` 组合与 `register_condition` 兼容、结构化 `AdmissionDenied` 与 `ActionRejected` 含 `@secret` 脱敏负控与 `MigrationManifest` 非默认编码 / `AXIOM_Q06_SNAPSHOT` 零哈希漂移在 SQLite + PG、`native` + `js`、`src/core` `wasm-gc` 全绿）：**命中**（干净克隆 `moon fmt --check`、`moon info` native/js 零分叉、`src/core` `wasm-gc` 49/49、`moon check --deny-warn` native+js、native 232/232、js 232/232 全绿，`AXIOM_Q06_SNAPSHOT` 三项哈希逐字符一致，且 2 项独立负向变异实验——关闭 `params` 脱敏与 `None` 序列化为 `null`——均被精准拦截；见 `evidence/cycle-1/verifier_c1_report.txt`）。
  - 预期 3（仅推进 `M-01-S1`，交付干净检查点提交且零删减既有断言）：**命中**（`git diff --stat` 仅改 19 个 `REQ-01`/`REQ-02` 相关文件；4 处既有单测仅将 `AdmissionDenied(...)` 适配为 `admission_denied(...)`，零删减断言；`NestedDispatch` 红线与 `is_retryable_runtime_error` 不误重试 `ActionRejected(retryable=true)` 均经源码与测试实证）。
  - 预计投入核对：工作者预计 `20–25` 分钟、实测 `26` 分钟（基本命中）；验收者预计 `10–12` 分钟、实测约 `7` 分钟（命中）。
- **本轮预期与预计投入**（Cycle 2 `M-01-S2`）：
  - 预期 1：`AdmissionLockMode::RelatedRecordLock` 在 `src/core`（编译校验与 Pass 5 索引/锁目标推导）、`src/runtime`（全局拓扑序加锁、列裁剪与外键 TOCTOU 重验）、`src/migration`（Manifest 编码与零漂移）及 `src/facade.mbt` 全仓闭合且三目标 `--deny-warn` 零警告。
  - 预期 2：SQLite 与真实 PostgreSQL（`127.0.0.1:55439`）、`native` 与 `js` 下 `RelatedRecordLock` 正负控、双连接确定性握手反序加锁零死锁（`0` 次 `40P01`）与外键漂移 TOCTOU 自动重试收敛全部通过。
  - 预期 3：完整 `bash scripts/ci.sh`（含 `AXIOM_Q06_SNAPSHOT` 哈希零漂移）退出 `0`，`M-01` 标为 `待审` 并形成干净检查点提交。
  - 预计投入：工作者约 `20–25` 分钟，验收者约 `12–15` 分钟。
- **偏离说明**：无。
- **证据位置**：
  - 验收者独立复验与变异实验报告：`docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-1/verifier_c1_report.txt`
  - 更新后的验收记录：`docs/axiom-v21-mealy-algebra-and-managed-runtime/axiom-v21-mealy-algebra-and-managed-runtime-acceptance.md`
  - 更新后的状态头：`docs/axiom-v21-mealy-algebra-and-managed-runtime/axiom-v21-mealy-algebra-and-managed-runtime.md`
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 7 分钟
- **下一步**：主 agent 核对状态头与验收记录一致后，派发新工作者执行 `M-01-S2`（Cycle 2）。

## 派发 · 主 agent（工作者 · M-01-S2）

- **派发对象**：工作者（`M-01-S2`）
- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **派发状态**：`status: 实现中`、`cycle: 1/8`、`current-milestone: M-01`（`开放`）、`milestones: 0/4`、`risks: 2/6`、`progress: 12, 10`、`next-step: M-01-S2`
- **结论摘要（上圈 c=1）**：`接受`（`REQ-01`、`REQ-02` 闭合，进度 `12 -> 10`，零阻塞缺陷）
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待新工作者完成 `M-01-S2`（`REQ-03` 与 `M-01` 完整 `bash scripts/ci.sh` 收口），标 `M-01` 为 `待审` 并提交检查点与「工作者提案」。

## Cycle 2 · 工作者（M-01-S2）

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：完成 `M-01-S2`（`REQ-03` 外键关联拓扑准入锁 `AdmissionLockMode::RelatedRecordLock`、编译校验/Pass 5/Pass 6/Manifest 闭合、无死锁全局拓扑序加锁与外键 TOCTOU 重验、SQLite + PostgreSQL 双库与确定性并发回归及完整 `bash scripts/ci.sh` 全绿），代码检查点提交 `6085cbf0d9908b1ced97dd34e18c61f04b50dd20`；已将 `M-01` 标为 `待审`，交 Cycle 2 验收者独立核验。
- **上一轮预期核对**：工作者不判定自身成果，留待 Cycle 2 验收者对照 Cycle 1 验收记录写下的预期核对。
- **本轮预期与预计投入**：
  - 预期 1：Cycle 2 验收者在 `6085cbf0d9908b1ced97dd34e18c61f04b50dd20` 干净克隆上独立复验 `M-01-S2`（`REQ-03` 与完整 `bash scripts/ci.sh` 门禁）通过，将 `M-01` 标为 `已完成` 并推进至 `M-02-S1`。
  - 预计投入：验收者约 `12–15` 分钟。
- **偏离说明**：无。
- **证据位置**：
  - 代码检查点提交：`6085cbf0d9908b1ced97dd34e18c61f04b50dd20`
  - 工作者提案：`docs/axiom-v21-mealy-algebra-and-managed-runtime/axiom-v21-mealy-algebra-and-managed-runtime-acceptance.md`（末尾「工作者提案」段）
  - 验证证据：`docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-2/worker_m01_s2_ci.txt`、`docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-2/b2_admission_lock_mode_population.txt`、`docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-2/mbti_diff.txt`
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 24 分钟
- **下一步**：交由 Cycle 2 独立验收者核验 `M-01-S2` 与 `M-01` 待审门禁。

## 派发 · 主 agent（验收者 · 圈 c=2 / M-01-S2 & M-01 待审）

- **派发对象**：验收者（圈 `c=2`，核验 `M-01-S2` 检查点 `6085cbf` 及里程碑 `M-01` 全量门禁）
- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **派发状态**：`status: 实现中`、`cycle: 1/8` -> 待验收者推进至 `2/8`、`current-milestone: M-01`（`待审`）
- **结论摘要（步 M-01-S2）**：工作者已提交检查点 `6085cbf` 与证据 `cfab814`、跑通完整 `bash scripts/ci.sh` 并将 `M-01` 标为 `待审`
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待独立验收者在干净克隆上完成 `c=2` 复验（含 `M-01` 完整门禁）并给出结论。

## Cycle 2 · 验收者（M-01-S2 & M-01 待审）

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：`接受`（代码检查点 `6085cbf0d9908b1ced97dd34e18c61f04b50dd20` 在干净克隆上通过独立全量 `bash scripts/ci.sh` 与对抗审查；`REQ-03` 闭合，里程碑 `M-01`（`REQ-01..REQ-03`、`C-01`）由 `待审` 标为 `已完成`；进度量 `剩余未闭合编号要求数(down): 12, 10 -> 9`；`milestones: 0/4 -> 1/4`；`current-milestone: M-01 -> M-02`；`cycle: 1/8 -> 2/8`；`next-step` 推进至 `M-02-S1`）。
- **上一轮预期核对**（对照 Cycle 1 验收记录写下的 Cycle 2 预期）：
  - 预期 1（`AdmissionLockMode::RelatedRecordLock` 在 `src/core`/`src/runtime`/`src/migration`/`src/facade.mbt` 全仓闭合且三目标 `--deny-warn` 零警告）：**命中**（B2 人口清查 0 遗漏；`schema.mbt` 内联外键白名单与 `storage/table_map.mbt` 规则逐项一致；`compiler_passes.mbt` 同步产出父子锁目标与 Pass 5 外键索引；`admission_snapshot.mbt` 全局锁序比较器与 `row_locking.mbt` 完全一致；三目标 `--deny-warn` 零警告；见 `evidence/cycle-2/verifier_c2_report.txt`）。
  - 预期 2（SQLite 与真实 PostgreSQL `127.0.0.1:55439`、`native` 与 `js` 下 `RelatedRecordLock` 正负控、双连接确定性握手反序加锁零死锁与外键漂移 TOCTOU 自动重试收敛全部通过）：**命中**（`v21_related_record_lock_test.mbt` 零 `@async.sleep`，采用 `@async.Mutex` 双向门控与 `ForUpdateSkipLocked` 探测，双库双目标全绿；3 项独立负向变异实验——禁用 TOCTOU 外键漂移检测、禁用临时外键列裁剪、删去 `collect_admission_locked_records_from_snapshot` 中的 `parent_record_name`——均精准击中 `EXIT=2`；见 `evidence/cycle-2/verifier_c2_report.txt`）。
  - 预期 3（完整 `bash scripts/ci.sh` 含 `AXIOM_Q06_SNAPSHOT` 哈希零漂移退出 `0`，`M-01` 标为 `待审` 并形成干净检查点提交）：**命中**（干净克隆完整 `bash scripts/ci.sh` 耗时 `2m25s` 退出 `0`：`wasm-gc` `50/50`、`native` `539/539`、`js` `538/538`，`AXIOM_Q06_SNAPSHOT` 三项哈希与基线逐字符一致，B1 8/8 `RecordReader` 回归全绿，既有测试零删减；见 `evidence/cycle-2/verifier_c2_report.txt`）。
  - 预计投入与估算核对点（`c=2`）：工作者预计 `20–25m`、实测 `~24m`（命中）；验收者预计 `12–15m`、实测 `~8m`（命中）；`M-01` 实测 `2` 圈完成与计划估算 `2` 圈吻合，`C = 8` 估算准确无需修正。
- **本轮预期与预计投入**（Cycle 3 `M-02-S1`）：
  - 预期 1：`@core.BoolExp::FieldRef` 全仓闭合（三目标 `--deny-warn` 零警告），`RecordStateTransferSpec` 多源 `from_states` 与 `host_match`（含列间 `FieldRef`、Pass 2/3/5、CAS 实态与自环锁及 Manifest 非默认编码）在 SQLite + PostgreSQL、`native` + `js` 正负控全绿。
  - 预期 2：`RecordStateMachineSpec` `initial_state_rules` 与 `create_fact`/`create_facts_batch` 插入即原子物化初始 `state_property` 与 `version_property = 0` 通过 `NOT NULL` 约束、同事务立即可见、`compute_full` 幂等跳过验证，且既有 RSM 合约/模糊测试与 `src/migration` 测试全绿（实证 `R-03`）。
  - 预期 3：受影响包双目标 + `src/core` `wasm-gc`、`moon fmt --check`、`moon info` 零分叉与 `AXIOM_Q06_SNAPSHOT` 三项哈希零漂移全部通过，形成干净检查点提交且未越界改动 `REQ-06`/`M-03`。
  - 预计投入：工作者约 `25–30` 分钟，验收者约 `10–12` 分钟。
- **偏离说明**：`M-01` 完成切换至 `M-02` 时，因全任务在设计文档第 6 节统一使用同一单调进度量 `剩余未闭合编号要求数(down)`（初值 `12`，当前实测 `9`），故使用 `progress append 9` 延续序列 `12, 10, 9` 而不重复 `progress redefine` 同名指标；剩余工作可见性与跨圈单调可比性目的完全满足。
- **证据位置**：
  - 验收者独立复验与变异实验报告：`docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-2/verifier_c2_report.txt`
  - 更新后的验收记录：`docs/axiom-v21-mealy-algebra-and-managed-runtime/axiom-v21-mealy-algebra-and-managed-runtime-acceptance.md`
  - 更新后的设计文档与状态头：`docs/axiom-v21-mealy-algebra-and-managed-runtime/axiom-v21-mealy-algebra-and-managed-runtime.md`
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 8 分钟
- **下一步**：主 agent 核对状态头与验收记录一致后，派发新工作者执行 `M-02-S1`（Cycle 3）。

## 派发 · 主 agent（工作者 · M-02-S1）

- **派发对象**：工作者（`M-02-S1`）
- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **派发状态**：`status: 实现中`、`cycle: 2/8`、`current-milestone: M-02`（`开放`）、`milestones: 1/4`（`M-01` 已完成）、`risks: 2/6`、`progress: 12, 10, 9`、`next-step: M-02-S1`
- **结论摘要（上圈 c=2）**：`接受`（`REQ-03` 闭合、`M-01` 标记 `已完成`，进度 `10 -> 9`；估算核对点 `c=2` 命中，保持 `C=8`）
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待新工作者完成 `M-02-S1`（`REQ-04`、`REQ-05` 及 `R-03` 实证），提交检查点与「工作者提案」。

## Cycle 3 · 工作者（M-02-S1）

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：完成 `M-02-S1`（`REQ-04` `@core.BoolExp::FieldRef` 全仓闭合与 Mealy `RecordStateTransferSpec` 多源 `from_states`/`host_match` + Pass 2/3/5/Manifest 闭合；`REQ-05` `RecordStateMachineSpec.initial_state_rules` 与 `create_fact`/`create_facts_batch`/`create_relation` 原子插入物化初态与版本号 `0` + `compute_full` 幂等跳过；风险 `R-03` 既有 RSM 合约/模糊测试与 `src/migration` 双库双目标实证），代码检查点提交 `423a9ee7c76b81db3428fed50aa29c4842d35812`；`M-02` 保持 `开放`（`M-02-S2` 待后续完成），交 Cycle 3 验收者独立核验。
- **上一轮预期核对**：工作者不判定自身成果，留待 Cycle 3 验收者对照 Cycle 2 验收记录写下的预期核对。
- **本轮预期与预计投入**：
  - 预期 1：Cycle 3 验收者在 `423a9ee7c76b81db3428fed50aa29c4842d35812` 干净克隆上独立复验 `M-02-S1`（`REQ-04`、`REQ-05`、`R-03`、`N-03` #1/#3、`AXIOM_Q06_SNAPSHOT` 三项哈希零漂移与三目标零警告全绿），确认接受并推进至 `M-02-S2`。
  - 预计投入：验收者约 `10–12` 分钟。
- **偏离说明**：无。
- **证据位置**：
  - 代码检查点提交：`423a9ee7c76b81db3428fed50aa29c4842d35812`
  - 工作者提案：`docs/axiom-v21-mealy-algebra-and-managed-runtime/axiom-v21-mealy-algebra-and-managed-runtime-acceptance.md`（末尾「工作者提案」段）
  - 验证证据：`docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-3/worker_m02_s1_gates.txt`、`docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-3/mbti_diff.txt`、`docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-3/b2_field_ref_and_mealy_population.txt`
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 29 分钟
- **下一步**：交由 Cycle 3 独立验收者核验 `M-02-S1`（并评估退休风险 `R-03`）。

## 派发 · 主 agent（验收者 · 圈 c=3 / M-02-S1）

- **派发对象**：验收者（圈 `c=3`，核验 `M-02-S1` 检查点 `423a9ee` 及风险 `R-03`）
- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **派发状态**：`status: 实现中`、`cycle: 2/8` -> 待验收者推进至 `3/8`、`current-milestone: M-02`（`开放`）
- **结论摘要（步 M-02-S1）**：工作者已提交检查点 `423a9ee` 与证据 `fc9c371` 并写入「工作者提案」
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待独立验收者在干净克隆上完成 `c=3` 复验并给出结论。

## Cycle 3 · 验收者（M-02-S1）

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：`不接受`（代码检查点 `423a9ee7c76b81db3428fed50aa29c4842d35812` 在干净克隆上通过 `bash scripts/ci.sh` `wasm-gc 53/53`、`native 548/548`、`js 547/547`，但独立对抗审查与变异实验检出并稳定复现 2 项阻塞实现缺陷 `DEF-01` 与 `DEF-02`；本步为 `M-02-S1` 首次退回，按「何时复评」直接退回工作者局部返工，不提请独立复评；进度量 `剩余未闭合编号要求数(down): 12, 10, 9 -> 9`；`cycle: 2/8 -> 3/8`；`M-02` 与 `R-03` 均维持 `开放`；`next-step` 维持 `M-02-S1` 局部返工）。
- **上一轮预期核对**（对照 Cycle 2 验收记录写下的 Cycle 3 预期）：
  - 预期 1（`@core.BoolExp::FieldRef` 全仓闭合三目标 `--deny-warn` 零警告，`RecordStateTransferSpec` 多源 `from_states` 与 `host_match` 在 SQLite + PostgreSQL、`native` + `js` 正负控全绿）：**未命中**（`BoolExp::FieldRef` 全仓静态闭合、编译校验、Pass 3/5、Manifest 编码、CAS 实际命中源态 [M1 击杀] 与 PG 并发自环锁均通过，但独立复现证明 `src/computations/record_state_machine.mbt:978-1035` 在多状态共享同一触发事件且当前态 `host_match` 为假而他态 `host_match` 为真时误抛 `StateCasMismatch` 而非 `Skip`——见 `DEF-01` 与 `evidence/cycle-3/verifier_c3_report.txt`）。
  - 预期 2（`RecordStateMachineSpec` `initial_state_rules` 与 `create_fact`/`create_facts_batch` 插入即原子物化初始 `state_property` 与 `version_property = 0` 通过 `NOT NULL` 约束、同事务立即可见、`compute_full` 幂等跳过验证，且既有 RSM 合约/模糊测试与 `src/migration` 测试全绿）：**未命中**（运行时 `rsm_init.mbt` 物化、同事务可见、`compute_full` 幂等跳过与既有测试均通过，但独立复现 `VERIFIER REPRO D2` 与负向变异 M3 证实 `src/storage/table_map.mbt:296` 仍将全部派生列无差别强制为 `nullable=true`，导致 `state_property`/`version_property` 声明 `nullable=false` 时物理 DB `CREATE TABLE` 根本未生成 `NOT NULL` 约束 [`PRAGMA_NOTNULL status=0 ver=0 amount=1`]——见 `DEF-02` 与 `evidence/cycle-3/verifier_c3_report.txt`）。
  - 预期 3（受影响包双目标 + `src/core` `wasm-gc`、`moon fmt --check`、`moon info` 零分叉与 `AXIOM_Q06_SNAPSHOT` 三项哈希零漂移全部通过，形成干净检查点提交且未越界改动 `REQ-06`/`M-03`）：**命中**（干净克隆 `bash scripts/ci.sh` 耗时 `2m30s` 退出 `0`，`wasm-gc 53/53`、`native 548/548`、`js 547/547`，`AXIOM_Q06_SNAPSHOT` 三项哈希逐字符一致，零删减测试、零 `REQ-06`/`M-03` 越界改动；见 `evidence/cycle-3/verifier_c3_report.txt`）。
  - 预计投入核对：工作者预计 `25–30m`、实测 `~29m`（但主要推进预期 1/2 未命中，按「可核对的预期」不计入投入准确）；验收者预计 `10–12m`、实测 `~14m`（含干净克隆全量 `ci.sh`、3 项变异实验与 2 项缺陷复现，基本命中）。
- **同类缺陷检索行**：
  - `缺陷 | REQ-04 / D-04（host_match 不满足必 Skip） | 状态模型缺维度·src/computations | 多源状态共享同一触发事件且当前态 host_match 为假而他态 host_match 为真 | DEF-01（新增·阻塞） | evidence/cycle-3/verifier_c3_report.txt`
  - `缺陷 | REQ-05 / D-05（RSM state_property/version_property 真实 DB NOT NULL） | 多副本漂移·跨模块 | storage/table_map.mbt 对插入即物化 RSM 列仍强制 is_derived->nullable=true 且测试未核对真实 DB NOT NULL 元数据与原始 INSERT NULL 拒收 | DEF-02（新增·阻塞） | evidence/cycle-3/verifier_c3_report.txt`
- **本轮预期与预计投入**（Cycle 4 `M-02-S1` 局部返工）：
  - 预期 1：`DEF-01` 闭合，多状态共享同一触发事件且当前态 `host_match` 为假而他态 `host_match` 为真时在 SQLite + PostgreSQL、`native` + `js` 稳定 `Skip`（非法态仍报 `StateCasMismatch`）。
  - 预期 2：`DEF-02` 闭合，RSM `state_property` 与 `version_property` 声明 `nullable=false` 在 SQLite（`PRAGMA table_info` `notnull=1` + 原始 SQL `INSERT NULL` 被拒）与 PostgreSQL（`information_schema.columns` `is_nullable='NO'` + 原始 SQL `INSERT NULL` 被拒）均真实生效（覆盖普通实体、关系连接表与 Merged 场景）。
  - 预期 3：全部既有 RSM 合约/模糊测试、`src/migration` 全量测试、三目标 `--deny-warn`、`moon fmt --check`、`moon info` 零分叉与 `AXIOM_Q06_SNAPSHOT` 哈希零漂移 100% 全绿（具备退休 `R-03` 与闭合 `REQ-04`/`REQ-05` 的充分证据）。
  - 预计投入：工作者局部返工约 `12–18` 分钟，验收者局部续验约 `8–10` 分钟。
- **偏离说明**：无。
- **证据位置**：
  - 验收者独立复验、变异实验与缺陷复现报告：`docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-3/verifier_c3_report.txt`
  - 更新后的验收记录（含 `DEF-01`/`DEF-02` 卡片）：`docs/axiom-v21-mealy-algebra-and-managed-runtime/axiom-v21-mealy-algebra-and-managed-runtime-acceptance.md`
  - 更新后的状态头：`docs/axiom-v21-mealy-algebra-and-managed-runtime/axiom-v21-mealy-algebra-and-managed-runtime.md`
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 14 分钟
- **下一步**：主 agent 续用 `M-02-S1` 工作者（按「验收的范围与局部保留续验」转述 `DEF-01`、`DEF-02` 与「下一步要达成的结果」），完成局部返工与检查点提交后派发 Cycle 4 验收者局部续验。

## 派发 · 主 agent（续用工作者 · M-02-S1 局部返工 #1）

- **派发对象**：续用同一工作者 `b7f0ff9a-f696-4e0e-92f2-a2b82c62438b`（`M-02-S1` 首次局部返工，闭合 `DEF-01`、`DEF-02`）
- **模型与强度**：Gemini 4 Neon (High)（`send_message` 续用原上下文）
- **派发状态**：`status: 实现中`、`cycle: 3/8`、`current-milestone: M-02`（`开放`）、`milestones: 1/4`、`risks: 2/6`、`progress: 12, 10, 9, 9`、`next-step: M-02-S1`
- **结论摘要（上圈 c=3）**：`不接受`（首次退回，不提请复评；检出 2 项阻塞实现缺陷 `DEF-01` 与 `DEF-02`，其余 `M-02-S1` 产物局部保留）
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待续用工作者完成 `DEF-01` 与 `DEF-02` 局部返工、验证 `R-03` 与受影响道并提交检查点与「工作者提案」。

## Cycle 4 · 工作者（M-02-S1 局部返工 #1）

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：完成 `M-02-S1` 局部返工，先红后绿闭合阻塞缺陷 `DEF-01`（多状态共享触发事件与 `host_match` 5 分支真值表）与 `DEF-02`（单一权威 `Schema::insert_materialized_rsm_fields` 贯通普通实体、关系连接表、`MergedEntity`/`MergedRelation` 真实 DB `NOT NULL` DDL 及 `src/migration/column_promotion.mbt` 同类副本收敛），在真实 DB `NOT NULL` 下完成 `R-03` 全量既有 RSM/迁移回归（`wasm-gc 53/53`、`native 550/550`、`js 549/549`、`AXIOM_Q06_SNAPSHOT` 三项哈希零漂移），代码检查点提交 `1d8b71ca238ba45763a5982947745f851a593533`；`M-02` 保持 `开放`，交 Cycle 4 验收者局部续验。
- **上一轮预期核对**：工作者不判定自身成果，留待 Cycle 4 验收者对照 Cycle 3 验收记录写下的预期核对。
- **本轮预期与预计投入**：
  - 预期 1：Cycle 4 验收者在 `1d8b71ca238ba45763a5982947745f851a593533` 干净克隆上复验 `DEF-01`、`DEF-02` 闭合与 `R-03` 全量零退化通过，接受 `M-02-S1` 并推进至 `M-02-S2`。
  - 预计投入：验收者局部续验约 `8–10` 分钟。
- **偏离说明**：无。
- **证据位置**：
  - 代码检查点提交：`1d8b71ca238ba45763a5982947745f851a593533`
  - 工作者提案：`docs/axiom-v21-mealy-algebra-and-managed-runtime/axiom-v21-mealy-algebra-and-managed-runtime-acceptance.md`（末尾「工作者提案」段）
  - 修复前红证据：`docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-4/red_before_fix.txt`
  - 修复后验证证据：`docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-4/worker_m02_s1_c4_gates.txt`、`docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-4/mbti_diff.txt`
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 13 分钟
- **下一步**：交由 Cycle 4 独立验收者局部续验 `M-02-S1`（闭合 `DEF-01`/`DEF-02` 并评估退休 `R-03`）。

## 派发 · 主 agent（验收者 · 圈 c=4 / M-02-S1 局部续验）

- **派发对象**：验收者（圈 `c=4`，局部续验 `M-02-S1` 检查点 `1d8b71c`、`DEF-01`/`DEF-02` 闭合及风险 `R-03`）
- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **派发状态**：`status: 实现中`、`cycle: 3/8` -> 待验收者推进至 `4/8`、`current-milestone: M-02`（`开放`）
- **结论摘要（步 M-02-S1 局部返工 #1）**：续用工作者已提交检查点 `1d8b71c` 与证据 `01cc709` 并写入「工作者提案」
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待独立验收者在干净克隆上完成 `c=4` 局部续验并给出结论。

## Cycle 4 · 验收者（M-02-S1 局部续验）

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：`接受`（代码检查点 `1d8b71ca238ba45763a5982947745f851a593533` 在干净克隆上通过完整 `bash scripts/ci.sh`、对抗性代码审查、4 项独立负向变异实验与 Probe P1 精确错误核验；阻塞缺陷 `DEF-01` 与 `DEF-02` 均已闭合，`REQ-04` 与 `REQ-05` 闭合，风险 `R-03` 标记 `已退休` [`risks: 2/6 -> 3/6`]；进度量 `剩余未闭合编号要求数(down): 12, 10, 9, 9 -> 7`；`cycle: 3/8 -> 4/8`；`M-02` 维持 `开放`，`next-step` 推进至 `M-02-S2`）。
- **上一轮预期核对**（对照 Cycle 3 验收记录写下的 Cycle 4 预期）：
  - 预期 1（`DEF-01` 闭合：多状态共享同一触发事件且当前态 `host_match` 为假而他态 `host_match` 为真时在 SQLite + PostgreSQL、`native` + `js` 稳定 `Skip`，非法态仍报 `StateCasMismatch`）：**命中**（干净克隆 `src/computations/record_state_machine.mbt:978-1051` 按 `cur_state` 先分区再求值 `host_match` 闭合全部 5 条分支，全量 `bash scripts/ci.sh` `native 550/550` / `js 549/549` 全绿，独立负向变异 M1 破坏早退 `Skip` 精准击杀 `EXIT=2`；见 `evidence/cycle-4/verifier_c4_report.txt`）。
  - 预期 2（`DEF-02` 闭合：RSM `state_property` 与 `version_property` 声明 `nullable=false` 在 SQLite `PRAGMA table_info` + 原始 `INSERT NULL` 拒收与 PostgreSQL `information_schema.columns` + 原始 `INSERT NULL` 拒收均真实生效，覆盖普通实体、关系连接表与 Merged 场景）：**命中**（单一权威 `Schema::insert_materialized_rsm_fields` / `merged_record_owners` 贯通 `table_map.mbt`、`rsm_init.mbt` 与 `migration/column_promotion.mbt`；Probe P1 实证 10/10 原始 SQL `INSERT NULL` 拒收均为精确 `@driver.DriverError::NotNullViolation`；负向变异 M2 禁用 `rsm_init.mbt` 触发真实 DB `NOT NULL` 拦截 `RuntimeError.Storage`、M3 禁用 `table_map.mbt` 排除触发 `PRAGMA table_info` 失败、M4 回退 `column_promotion.mbt` 触发 PG `migration_v2_modular_generative_fuzz` `takeoverRsmBackfill` fresh-twin 失败，均精准击杀 `EXIT=2`；见 `evidence/cycle-4/verifier_c4_report.txt`）。
  - 预期 3（全部既有 RSM 合约/模糊测试、`src/migration` 全量测试、三目标 `--deny-warn`、`moon fmt --check`、`moon info` 零分叉与 `AXIOM_Q06_SNAPSHOT` 哈希零漂移 100% 全绿，具备退休 `R-03` 与闭合 `REQ-04`/`REQ-05` 的充分证据）：**命中**（干净克隆完整 `bash scripts/ci.sh` 耗时 `2m28s` 退出 `0`：`wasm-gc 53/53`、`native 550/550`、`js 549/549`，`AXIOM_Q06_SNAPSHOT` 三项哈希与基线逐字符一致，零删减测试、零越界改动；见 `evidence/cycle-4/verifier_c4_report.txt`）。
  - 预计投入核对：工作者预计 `12–18m`、实测 `~13m`（命中）；验收者预计 `8–10m`、实测 `~10m`（命中）。
- **同类缺陷检索行**：
  - `缺陷 | REQ-04 / D-04（host_match 不满足必 Skip） | 状态模型缺维度·src/computations | 多源状态共享同一触发事件且当前态 host_match 为假而他态 host_match 为真 | DEF-01（已关闭） | 1d8b71c / evidence/cycle-4/verifier_c4_report.txt`
  - `缺陷 | REQ-05 / D-05（RSM state_property/version_property 真实 DB NOT NULL） | 多副本漂移·跨模块 | storage/table_map.mbt 与 migration/column_promotion.mbt 对插入即物化 RSM 列仍强制 nullable=true 且缺物理元数据与原始 INSERT NULL 负控 | DEF-02（已关闭） | 1d8b71c / evidence/cycle-4/verifier_c4_report.txt`
- **本轮预期与预计投入**（Cycle 5 `M-02-S2`）：
  - 预期 1：`REQ-06` 声明层（`ExternalProcessSpec.co_owned_properties` / `settle_host_match`）、编译校验（Theorem 1 与 Pass 3）、`DerivedFieldGuard` 受控协同写正负控矩阵与 `settle_host_match` 幂等返回 `SettleOutcome::HostConditionUnsatisfied`（零写库）在 SQLite + PostgreSQL、`native` + `js` 与 `src/core` `wasm-gc` 100% 通过。
  - 预期 2：`MigrationManifest` 对 `co_owned_properties` / `settle_host_match` 默认省略（`AXIOM_Q06_SNAPSHOT` 三项哈希零漂移）、非默认编码改变哈希，`src/facade.mbt` 完整重导出且 `.mbti` 三目标零分叉。
  - 预期 3：完整 `bash scripts/ci.sh` 退出 `0`，`M-02` 标为 `待审` 且未越界改动 `M-03`（`REQ-07..REQ-10`），交付干净检查点提交。
  - 预计投入：工作者约 `22–28` 分钟，验收者约 `12–15` 分钟。
- **偏离说明**：无。
- **证据位置**：
  - 验收者独立复验、变异实验与探针报告：`docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-4/verifier_c4_report.txt`
  - 更新后的验收记录：`docs/axiom-v21-mealy-algebra-and-managed-runtime/axiom-v21-mealy-algebra-and-managed-runtime-acceptance.md`
  - 更新后的设计文档与状态头：`docs/axiom-v21-mealy-algebra-and-managed-runtime/axiom-v21-mealy-algebra-and-managed-runtime.md`
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 10 分钟
- **下一步**：主 agent 核对状态头与验收记录一致后，派发新工作者执行 `M-02-S2`（Cycle 5）。

## 派发 · 主 agent（工作者 · M-02-S2）

- **派发对象**：工作者（`M-02-S2`）
- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **派发状态**：`status: 实现中`、`cycle: 4/8`、`current-milestone: M-02`（`开放`）、`milestones: 1/4`、`risks: 3/6`（`R-03` 已退休）、`progress: 12, 10, 9, 9, 7`、`next-step: M-02-S2`
- **结论摘要（上圈 c=4）**：`接受`（`DEF-01`/`DEF-02` 闭合、`REQ-04`/`REQ-05` 闭合、`R-03` 退休，进度 `9 -> 7`）
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待新工作者完成 `M-02-S2`（`REQ-06` 与 `M-02` 完整 `bash scripts/ci.sh` 待审收口），提交检查点与「工作者提案」。

## Cycle 5 · 工作者（M-02-S2）

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：完成 `M-02-S2`（`REQ-06`：`ExternalProcessSpec.co_owned_properties` 受控协同写、`ExternalProcessSpec.settle_host_match` 与 `SettleOutcome::HostConditionUnsatisfied` 零写库幂等跳过、超时触发对齐、Pass 3 活跃分析与 `MigrationManifest` 非默认编码），全量 `bash scripts/ci.sh` 通过（`wasm-gc 55/55`、`native 559/559`、`js 558/558`、`AXIOM_Q06_SNAPSHOT` 三项哈希零漂移），已将设计文档第 6 节 `M-02` 标为 `待审`，交付代码检查点 `95e5a025772a54b3a7186ff765fac3f0d2a0d6ec` 与「工作者提案」交由 Cycle 5 独立验收者判定。
- **上一轮预期核对**：不适用（由 Cycle 5 独立验收者按 Cycle 4 写下的预期逐条核对）。
- **本轮预期与预计投入**：不适用（工作者不作继续判断）。
- **偏离说明**：无。
- **证据位置**：
  - 代码检查点提交：`95e5a025772a54b3a7186ff765fac3f0d2a0d6ec`
  - 工作者提案：`docs/axiom-v21-mealy-algebra-and-managed-runtime/axiom-v21-mealy-algebra-and-managed-runtime-acceptance.md`（末尾「工作者提案」段）
  - 完整门禁与接口差异证据：`docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-5/worker_m02_s2_ci.txt`、`docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-5/mbti_diff.txt`
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 24 分钟
- **下一步**：交由 Cycle 5 独立验收者复验 `M-02-S2` 与 `M-02`（`待审`）。

## 派发 · 主 agent（验收者 · 圈 c=5 / M-02-S2 & M-02 待审）

- **派发对象**：验收者（圈 `c=5`，核验 `M-02-S2` 检查点 `95e5a02` 及里程碑 `M-02` 全量门禁）
- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **派发状态**：`status: 实现中`、`cycle: 4/8` -> 待验收者推进至 `5/8`、`current-milestone: M-02`（`待审`）
- **结论摘要（步 M-02-S2）**：工作者已提交检查点 `95e5a02` 与证据 `edda14b`、跑通完整 `bash scripts/ci.sh` 并将 `M-02` 标为 `待审`
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待独立验收者在干净克隆上完成 `c=5` 复验（含 `M-02` 完整门禁）并给出结论。

## Cycle 5 · 验收者（M-02-S2 & M-02 待审）

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：`不接受`（代码检查点 `95e5a025772a54b3a7186ff765fac3f0d2a0d6ec` 在独立干净克隆上通过完整 `bash scripts/ci.sh` [`wasm-gc 55/55`、`native 559/559`、`js 558/558`、`AXIOM_Q06_SNAPSHOT` 三项哈希零漂移] 及 5 项独立负向变异控制 M1–M5 精准击杀，但独立对抗审查与探针复现 1 项阻塞实现缺陷 `DEF-03`：`enforce_theorem_1_unique_owners` 对 `ExternalProcessSpec` 未沿 `schema.merged_record_owners(ep.host_entity)` 展开，导致跨 `MergedEntity` 宿主与具体成员双向 4 类违反 Theorem 1 的越权 `co_owned_properties` 声明同时通过 `Schema::compile` 与 `DerivedFieldGuard`，且 `DerivedFieldGuard::from_schema` 漏合并具体成员自身 RSM `version_property`；本步为 `M-02-S2` 首次退回，按「何时复评」直接退回工作者局部返工，不提请独立复评；`M-02` 从 `待审` 恢复为 `开放`；进度量 `剩余未闭合编号要求数(down): 12, 10, 9, 9, 7 -> 7`；`cycle: 4/8 -> 5/8`；`next-step` 维持 `M-02-S2`）。
- **上一轮预期核对**（对照 Cycle 4 验收记录写下的 Cycle 5 预期）：
  - 预期 1（`REQ-06` 声明层、编译校验含 Theorem 1 与 Pass 3、`DerivedFieldGuard` 受控协同写正负控矩阵与 `settle_host_match` 幂等返回 `HostConditionUnsatisfied` 零写库在 SQLite + PostgreSQL、`native` + `js` 与 `src/core` `wasm-gc` 100% 通过）：**未命中**（声明层、Pass 3 [M4]、单实体 `DerivedFieldGuard` [M1] 与 `settle_host_match` / 超时对齐 [M2/M3] 均通过，但独立探针在干净克隆上证实跨 `MergedEntity` 4 类违反 Theorem 1 的 `co_owned_properties` 组合 Case A/B/C/D 均通过 `Schema::compile` 与 `DerivedFieldGuard` 且 Case E 漏合并具体成员 RSM `version_property`——见 `DEF-03` 与 `evidence/cycle-5/verifier_c5_report.txt`）。
  - 预期 2（`MigrationManifest` 对 `co_owned_properties`/`settle_host_match` 默认省略 [`AXIOM_Q06_SNAPSHOT` 三项哈希零漂移]、非默认编码改变哈希，`src/facade.mbt` 完整重导出且 `.mbti` 三目标零分叉）：**命中**（干净克隆 `bash scripts/ci.sh` 与 M5 精准击杀实证；见 `evidence/cycle-5/verifier_c5_report.txt`）。
  - 预期 3（完整 `bash scripts/ci.sh` 退出 `0`，`M-02` 标为 `待审` 且未越界改动 `M-03`，交付干净检查点提交）：**命中**（干净克隆 `bash scripts/ci.sh` 耗时 `2m31s` 退出 `0`，零删减测试、零 `M-03` 越界改动；因检出 `DEF-03` 已将 `M-02` 恢复为 `开放`）。
  - 预计投入核对：工作者预计 `22–28m`、实测 `~24m`（但主要推进预期 1 未命中，按「可核对的预期」不计入投入准确）；验收者预计 `12–15m`、实测 `~12m`（命中）。
- **同类缺陷检索行**：
  - `缺陷 | REQ-06 / D-06（ExternalProcessSpec.co_owned_properties Theorem 1 独占围栏与纯 DataBased 禁止及守卫对称） | 多副本漂移·跨模块 | enforce_theorem_1_unique_owners 对 ExternalProcessSpec 未沿 merged_record_owners 向下展开且 DerivedFieldGuard::from_schema 未按展开成员合并 host_rsm_versions，导致 MergedEntity 与具体成员双向越权绕过 | DEF-03（新增·阻塞） | evidence/cycle-5/verifier_c5_report.txt`
- **本轮预期与预计投入**（Cycle 6 `M-02-S2` 局部返工）：
  - 预期 1：`DEF-03`（Case A/B/C/D 编译期跨 `MergedEntity` 双向拒绝与 Case E `DerivedFieldGuard` 具体成员 RSM `version_property` 守卫对称）在 `src/core` `wasm-gc`、`native` 与 `js` 100% 通过，且独立变异可被回归测试精准击杀。
  - 预期 2：完整 `bash scripts/ci.sh` 在干净克隆上退出 `0`（`AXIOM_Q06_SNAPSHOT` 三项哈希零漂移、`.mbti` 零分叉、既有测试零删减），`M-02` 具备标为 `已完成` 的充分证据。
  - 预计投入：工作者局部返工约 `10–15` 分钟，验收者局部续验约 `8–10` 分钟。
- **偏离说明**：无。
- **证据位置**：
  - 验收者独立复验、变异实验与对抗探针报告：`docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-5/verifier_c5_report.txt`
  - 更新后的验收记录（含 `DEF-03` 卡片与局部保留清单）：`docs/axiom-v21-mealy-algebra-and-managed-runtime/axiom-v21-mealy-algebra-and-managed-runtime-acceptance.md`
  - 更新后的设计文档与状态头：`docs/axiom-v21-mealy-algebra-and-managed-runtime/axiom-v21-mealy-algebra-and-managed-runtime.md`
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 12 分钟
- **下一步**：主 agent 续用 `M-02-S2` 工作者（按「验收的范围与局部保留续验」转述 `DEF-03` 与「下一步要达成的结果」），完成局部返工、全量 `bash scripts/ci.sh` 并将 `M-02` 重新标为 `待审` 后派发 Cycle 6 验收者局部续验。

## 派发 · 主 agent（续用工作者 · M-02-S2 局部返工 #1）

- **派发对象**：续用同一工作者 `78513c84-2ee8-45ba-aa3f-79d18cb6237f`（`M-02-S2` 首次局部返工，闭合 `DEF-03`）
- **模型与强度**：Gemini 4 Neon (High)（`send_message` 续用原上下文）
- **派发状态**：`status: 实现中`、`cycle: 5/8`、`current-milestone: M-02`（`开放`）、`milestones: 1/4`、`risks: 3/6`、`progress: 12, 10, 9, 9, 7, 7`、`next-step: M-02-S2`
- **结论摘要（上圈 c=5）**：`不接受`（首次退回，不提请复评；检出 1 项阻塞实现缺陷 `DEF-03`，其余已核验通过成果局部保留）
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待续用工作者闭合 `DEF-03`（Case A/B/C/D/E）、跑通完整 `bash scripts/ci.sh`、重标 `M-02` 为 `待审` 并提交检查点与「工作者提案」。

## Cycle 6 · 工作者（M-02-S2 局部返工 #1 · 闭合 DEF-03）

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：完成 `M-02-S2` 局部返工，闭合阻塞缺陷 `DEF-03`（Case A/B/C/D 跨 `MergedEntity` 双向 Theorem 1 展开与 Case E 具体成员 RSM `version_property` 守卫列对称性），先红后绿回归验证通过，完整 `bash scripts/ci.sh` 在代码检查点 `fba595009d9fc3dd140001a252317460bbdee3c3` 上退出 `0`（`wasm-gc 56/56`、`native 562/562`、`js 561/561`、`.mbti` 零漂移零分叉、`AXIOM_Q06_SNAPSHOT` 三项哈希零漂移），已将设计文档第 6 节 `M-02` 重新标为 `待审` 并提交「工作者提案」交由 Cycle 6 独立验收者局部续验。
- **上一轮预期核对**：不适用（由 Cycle 6 独立验收者按 Cycle 5 写下的预期逐条核对）。
- **本轮预期与预计投入**：不适用（工作者不作继续判断）。
- **偏离说明**：无。
- **证据位置**：
  - 代码检查点提交：`fba595009d9fc3dd140001a252317460bbdee3c3`
  - 修复前红证据：`docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-6/red_before_fix.txt`
  - 修复后全量门禁证据：`docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-6/worker_m02_s2_c6_ci.txt`
  - 工作者提案：`docs/axiom-v21-mealy-algebra-and-managed-runtime/axiom-v21-mealy-algebra-and-managed-runtime-acceptance.md`（末尾「工作者提案」段）
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 7 分钟
- **下一步**：交由 Cycle 6 独立验收者局部续验 `M-02-S2`（闭合 `DEF-03`）与 `M-02`（`待审`）。

## 派发 · 主 agent（验收者 · 圈 c=6 / M-02-S2 局部续验 & M-02 待审）

- **派发对象**：验收者（圈 `c=6`，局部续验 `M-02-S2` 检查点 `fba5950`、`DEF-03` 闭合及里程碑 `M-02` 全量门禁）
- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **派发状态**：`status: 实现中`、`cycle: 5/8` -> 待验收者推进至 `6/8`、`current-milestone: M-02`（`待审`）
- **结论摘要（步 M-02-S2 局部返工 #1）**：续用工作者已提交检查点 `fba5950` 与证据 `db1ff8f`、跑通完整 `bash scripts/ci.sh` 并重标 `M-02` 为 `待审`
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待独立验收者在干净克隆上完成 `c=6` 局部续验（含 `M-02` 完整门禁）并给出结论。

## Cycle 6 · 验收者（M-02-S2 局部续验 & M-02 待审）

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：`接受`（代码检查点 `fba595009d9fc3dd140001a252317460bbdee3c3` 在独立干净克隆上通过完整 `bash scripts/ci.sh` [`wasm-gc 56/56`、`native 562/562`、`js 561/561`、`AXIOM_Q06_SNAPSHOT` 三项哈希与基线逐字符一致、`.mbti` 零漂移零分叉、术语卫生干净、既有测试零删减]、4 项独立负向变异控制 M1–M4 全部精准击杀 [`EXIT=2`] 及独立对抗探针 P1 [反向 Case E、2 层嵌套 `MergedEntity` 中间层 RSM 兄弟隔离、`on_completed`/`ScheduledTrigger.on_due_patches` 跨 `MergedEntity` Theorem 1、双顺序重复 `attempt_fence_property`] 在 `native`/`js` 全绿；阻塞缺陷 `DEF-03` 已闭合，`REQ-06` 与契约 `C-02` 100% 闭合，里程碑 `M-02` [`REQ-04..REQ-06`、`R-03`] 由 `待审` 标为 `已完成`；`milestones: 1/4 -> 2/4`；`current-milestone: M-02 -> M-03`；进度量 `剩余未闭合编号要求数(down): 12, 10, 9, 9, 7, 7 -> 6`；`cycle: 5/8 -> 6/8`；`next-step` 推进至 `M-03-S1`）。
- **上一轮预期核对**（对照 Cycle 5 验收记录写下的 Cycle 6 预期）：
  - 预期 1（`DEF-03` Case A/B/C/D 编译期跨 `MergedEntity` 双向拒绝与 Case E `DerivedFieldGuard` 具体成员 RSM `version_property` 守卫对称在 `src/core` `wasm-gc`、`native` 与 `js` 100% 通过，且独立变异可被回归测试精准击杀）：**命中**（`fba5950` 干净克隆全量 CI 通过，4 项独立变异 M1–M4 4/4 精准击杀，独立对抗探针 P1 [P1a/P1b/P1c/P1e] 在 `native`/`js` 全通过；见 `evidence/cycle-6/verifier_c6_report.txt`）。
  - 预期 2（完整 `bash scripts/ci.sh` 在干净克隆上退出 `0`、`AXIOM_Q06_SNAPSHOT` 三项哈希零漂移、`.mbti` 零分叉、既有测试零删减，`M-02` 具备标为 `已完成` 的充分证据）：**命中**（干净克隆 `bash scripts/ci.sh` 耗时 `2m28s` 退出 `0`、`wasm-gc 56/56`、`native 562/562`、`js 561/561`、三项哈希与基线逐字符一致、`.mbti` diff 为空；见 `evidence/cycle-6/verifier_c6_report.txt`）。
  - 预计投入核对：工作者局部返工预计 `10–15m`、实测 `~7m`（命中）；验收者局部续验预计 `8–10m`、实测 `~12m`（略高于预计 `+2m`，主因完整 `ci.sh` 占 `2m28s` 叠加 M1–M4 与 P1 双目标验证）。
- **同类缺陷检索行**：
  - `缺陷 | REQ-06 / D-06（ExternalProcessSpec.co_owned_properties Theorem 1 独占围栏与纯 DataBased 禁止及守卫对称） | 多副本漂移·跨模块 | enforce_theorem_1_unique_owners 对 ExternalProcessSpec 未沿 merged_record_owners 向下展开且 DerivedFieldGuard::from_schema 未按展开成员合并 host_rsm_versions，导致 MergedEntity 与具体成员双向越权绕过 | DEF-03（已闭合） | 修复提交 fba595009d9fc3dd140001a252317460bbdee3c3 / evidence/cycle-6/verifier_c6_report.txt`
- **本轮预期与预计投入**（Cycle 7 `M-03-S1`）：
  - 预期 1：`PostCommitContext` 零环借用（含原生 Perceus 200 vs 600 轮 RSS 稳定验证）与同事务尾阶段自动 `erase_subject`（含幂等重放、`_InteractionEvent_` 保全、单次 `before_commit` 及 `dispatch`/`BusinessTransactionScope` `SAVEPOINT`/外层回滚零误删 Blob）在 SQLite + PostgreSQL、`native` + `js` 正负控 100% 通过。
  - 预期 2：`InteractionVisibility::Internal` 全仓 B2 闭合与 Fail-Closed 保护，以及 `_ScheduledTrigger_` 双路径显式延期重排短路（连续 `max_retries + 5` 次延期 `attempts == 0` 永不进 `DeadLetter`、组合 `target_event_source + on_due_patches` 中间轮次零触发、最终正常 `Fired`、既有周期任务零回归，退休 `R-05`）在 SQLite + PostgreSQL、`native` + `js` 与 `src/core` `wasm-gc` 100% 通过。
  - 预期 3：受影响包双目标测试与 `src/core` `wasm-gc` 退出 `0`、`moon fmt --check` 与 `moon info` `.mbti` 零分叉、`AXIOM_Q06_SNAPSHOT` 三项哈希零漂移、零 `NestedDispatch` 违规、零越界改动 `M-03-S2`（`REQ-09`/`REQ-10`）。
  - 预计投入：工作者约 `22–28` 分钟，验收者约 `12–15` 分钟。
- **偏离说明**：无。
- **证据位置**：
  - 验收者独立复验、变异实验与对抗探针报告：`docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-6/verifier_c6_report.txt`
  - 更新后的验收记录（含 `M-03-S1`「下一步要达成的结果」与门禁）：`docs/axiom-v21-mealy-algebra-and-managed-runtime/axiom-v21-mealy-algebra-and-managed-runtime-acceptance.md`
  - 更新后的设计文档与状态头（`M-02` `已完成`，`cycle: 6/8`，`next-step: M-03-S1`）：`docs/axiom-v21-mealy-algebra-and-managed-runtime/axiom-v21-mealy-algebra-and-managed-runtime.md`
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 12 分钟
- **下一步**：主 agent 核对状态头与验收记录一致后，新起工作者执行 `M-03-S1`（`REQ-07` + `REQ-08` + 退休 `R-05`）。

## 派发 · 主 agent（工作者 · M-03-S1）

- **派发对象**：工作者（`M-03-S1`）
- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **派发状态**：`status: 实现中`、`cycle: 6/8`、`current-milestone: M-03`（`开放`）、`milestones: 2/4`（`M-01`/`M-02` 已完成）、`risks: 3/6`、`progress: 12, 10, 9, 9, 7, 7, 6`、`next-step: M-03-S1`
- **结论摘要（上圈 c=6）**：`接受`（`DEF-03` 闭合、`REQ-06` 闭合、`M-02` 标记 `已完成`，进度 `7 -> 6`）
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待新工作者完成 `M-03-S1`（`REQ-07`、`REQ-08`、`R-05` 实证与 `R-04` 阶段 1 Perceus 压测）并提交检查点与「工作者提案」。


## Cycle 7 · 工作者（M-03-S1）

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：完成 `M-03-S1`（`REQ-07`：零环调用栈借用 `PostCommitContext` + 递归深度上限 16 + 原生 Perceus 200 vs 600 轮 RSS 压测 + 声明式 `Interaction.auto_erase_subject` / 命令式 `ActionWriteContext::schedule_erase_subject` 同事务尾阶段原子擦除与提交后 Blob 回收；`REQ-08`：`InteractionVisibility::Internal` 全仓 B2 闭合与 `InternalDispatchCredential` Fail-Closed 门控 + `_ScheduledTrigger_` 路径 A/B 双路径显式延期重排短路与 `R-05` 实证；`MigrationManifest` 非默认编码与 `@axiom` 门面同步），代码检查点提交 `1b7814074d6615a4111f8b62b9478984a782d503`，受影响 5 个子包在 `wasm-gc` / `native` / `js` 全部通过且 `AXIOM_Q06_SNAPSHOT` 三项哈希零漂移；`M-03` 维持 `开放`，交 Cycle 7 独立验收者判定。
- **上一轮预期核对**：不适用（由 Cycle 7 独立验收者按 Cycle 6 写下的预期逐条核对）。
- **本轮预期与预计投入**：不适用（工作者不作继续判断）。
- **偏离说明**：无。
- **证据位置**：
  - 代码检查点提交：`1b7814074d6615a4111f8b62b9478984a782d503`
  - 工作者提案：`docs/axiom-v21-mealy-algebra-and-managed-runtime/axiom-v21-mealy-algebra-and-managed-runtime-acceptance.md`（末尾「工作者提案」段）
  - 测试、接口差异与 Perceus RSS 证据：`docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-7/worker_m03_s1_tests.txt`、`docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-7/mbti_diff.txt`、`docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-7/perceus_post_commit_rss.txt`
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 29 分钟
- **下一步**：交由 Cycle 7 独立验收者复验 `M-03-S1`（`REQ-07`、`REQ-08`、`R-05` 与 `R-04` 阶段 1）。

## 派发 · 主 agent（验收者 · 圈 c=7 / M-03-S1）

- **派发对象**：验收者（圈 `c=7`，核验 `M-03-S1` 检查点 `1b78140`、`REQ-07`/`REQ-08`、`R-05` 及 `R-04` 阶段 1 Perceus 压测）
- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **派发状态**：`status: 实现中`、`cycle: 6/8` -> 待验收者推进至 `7/8`、`current-milestone: M-03`（`开放`）
- **结论摘要（步 M-03-S1）**：工作者已提交检查点 `1b78140` 与证据 `44b918d` 并写入「工作者提案」
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待独立验收者在干净克隆上完成 `c=7` 复验并给出结论。

## Cycle 7 · 验收者（M-03-S1）

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：`接受`（代码检查点 `1b7814074d6615a4111f8b62b9478984a782d503` 在独立干净克隆上通过全部静态/接口门禁、受影响 5 包双目标与 `src/core` `wasm-gc` 测试、原生 Perceus 200 vs 600 轮 RSS 实测、3 组独立对抗探针 P1a–P1d / P2a–P2b / P3a–P3c 与 7 项独立负向变异控制 M1–M7 精准击杀；`REQ-07` 与 `REQ-08` 闭合，风险 `R-05` 标为 `已退休` [`risks: 3/6 -> 4/6`]，`R-04` 阶段 1 已实证；进度量 `剩余未闭合编号要求数(down): 12, 10, 9, 9, 7, 7, 6 -> 4`；`cycle: 6/8 -> 7/8`；`M-03` 维持 `开放`，`next-step` 推进至 `M-03-S2`）。
- **上一轮预期核对**（对照 Cycle 6 验收记录写下的 Cycle 7 预期）：
  - 预期 1（`PostCommitContext` 零环借用含原生 Perceus 200 vs 600 轮 RSS 稳定验证，与同事务尾阶段自动 `erase_subject` 含幂等重放、`_InteractionEvent_` 保全、单次 `before_commit` 及 `dispatch`/`BusinessTransactionScope` `SAVEPOINT`/外层回滚零误删 Blob 在 SQLite + PostgreSQL、`native` + `js` 正负控 100% 通过）：**命中**（受影响 5 包 `native 306/306` / `js 306/306` 全绿；原生 Perceus 200 轮 max RSS `11,829,248 B` vs 600 轮 `11,927,552 B` [`+96 KiB`]；对抗探针 P2a [无 action + `Ephemeral` 自动擦除] / P2b [`40001` 重试零提前删 Blob + `result_ids_json` + 幂等重放] 双库双目标全绿；变异 M1/M2/M3 精准击杀 `EXIT=2`；见 `evidence/cycle-7/verifier_c7_report.txt`）。
  - 预期 2（`InteractionVisibility::Internal` 全仓 B2 闭合与 Fail-Closed 保护，以及 `_ScheduledTrigger_` 双路径显式延期重排短路退休 `R-05` 在 SQLite + PostgreSQL、`native` + `js` 与 `src/core` `wasm-gc` 100% 通过）：**命中**（B2 `InteractionVisibility` 穷尽无遗漏；`src/core` `wasm-gc 58/58`、双库双目标全绿；对抗探针 P1a–P1d [`Internal` `ActionKind::Get` `ReadOnlyQuery` 经 `Controller`/`BusinessTransactionScope`/`PostCommitContext` Fail-Closed 403 与凭证放行] 与 P3a–P3c [先失败再路径 A/B 延期重置 `attempts=0`/`last_error=None`、外部取消拦截、异记录修改不误重排、`<= 0L` 拒收] 双库双目标全绿；变异 M4/M5/M6 精准击杀；见 `evidence/cycle-7/verifier_c7_report.txt`）。
  - 预期 3（受影响包双目标测试与 `src/core` `wasm-gc` 退出 `0`、`moon fmt --check` 与 `moon info` `.mbti` 零分叉、`AXIOM_Q06_SNAPSHOT` 三项哈希零漂移、零 `NestedDispatch` 违规、零越界改动 `M-03-S2`）：**命中**（`moon fmt --check`、`moon info` native/js 零漂移零分叉、三目标 `--deny-warn` 退出 `0`、`AXIOM_Q06_SNAPSHOT` 三项哈希逐字符一致、M7 击杀 `EXIT=2`、术语与 `NestedDispatch` 红线全净、未触碰 `REQ-09`/`REQ-10`；见 `evidence/cycle-7/verifier_c7_report.txt`）。
  - 预计投入核对：工作者预计 `22–28m`、实测 `~29m`（基本命中）；验收者预计 `12–15m`、实测 `~13m`（命中）。
- **本轮预期与预计投入**（Cycle 8 `M-03-S2`）：
  - 预期 1：`REQ-09`（无损 `Int64` `ExternalProcessCommand` 含超 `2^53-1`、多 Topic 单条 SQL `WHERE topic IN (...)` 拦截断言、零环 `ManagedWorker` 含 `verify_topic_closure` 闭合自检、真实 PG Advisory Lock 双连接确定性互斥与异常释放锁、SQLite 互斥及原生 Perceus `ManagedWorker` 200 vs 600 轮 RSS 稳定）在 SQLite + PostgreSQL、`native` + `js` 正负控 100% 通过。
  - 预期 2：`REQ-10`（`TransactionalAudit` 原生事务级批次审计回调：4 类多帧合并与净消除、`@secret`/`SecretPii` 脱敏、单次 `dispatch` 与 `run_in_business_transaction` 含 `SAVEPOINT` 回滚排除、同事务写审计表无递归/无 `NestedDispatch`、回调抛错整事务回滚、非 `TransactionalAudit` 不误触发）在 SQLite + PostgreSQL、`native` + `js` 正负控 100% 通过。
  - 预期 3：完整 `bash scripts/ci.sh` 退出 `0`（`native`/`js`/`core wasm-gc` 全绿、`.mbti` 零漂移零分叉、`AXIOM_Q06_SNAPSHOT` 三项哈希零漂移、既有测试零删减），`M-03` 标为 `待审` 且具备退休 `R-04` 与 `R-06` 的充分证据。
  - 预计投入：工作者约 `28–35` 分钟，验收者约 `12–16` 分钟。
- **偏离说明**：无。
- **证据位置**：
  - 验收者独立复验、Perceus 压测、对抗探针与变异实验报告：`docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-7/verifier_c7_report.txt`
  - 更新后的验收记录（含 `M-03-S2`「下一步要达成的结果」与门禁）：`docs/axiom-v21-mealy-algebra-and-managed-runtime/axiom-v21-mealy-algebra-and-managed-runtime-acceptance.md`
  - 更新后的设计文档与状态头（`R-05` `已退休`，`risks: 4/6`，`progress: ..., 4`，`cycle: 7/8`，`next-step: M-03-S2`）：`docs/axiom-v21-mealy-algebra-and-managed-runtime/axiom-v21-mealy-algebra-and-managed-runtime.md`
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 13 分钟
- **下一步**：主 agent 核对状态头与验收记录一致后，新起工作者执行 `M-03-S2`（`REQ-09`、`REQ-10`、`R-04` 阶段 2、`R-06` 与 `M-03` 完整 `bash scripts/ci.sh` 待审收口）。

## 派发 · 主 agent（工作者 · M-03-S2）

- **派发对象**：工作者（`M-03-S2`）
- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **派发状态**：`status: 实现中`、`cycle: 7/8`、`current-milestone: M-03`（`开放`）、`milestones: 2/4`、`risks: 4/6`（`R-05` 已退休）、`progress: 12, 10, 9, 9, 7, 7, 6, 4`、`next-step: M-03-S2`
- **结论摘要（上圈 c=7）**：`接受`（`REQ-07`/`REQ-08` 闭合、`R-05` 退休、`R-04` 阶段 1 压测通过，进度 `6 -> 4`）
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待新工作者完成 `M-03-S2`（`REQ-09`、`REQ-10`、`R-04` 阶段 2 Perceus 压测、`R-06` PG Advisory Lock 互斥与 `M-03` 完整 `bash scripts/ci.sh` 待审收口），标 `M-03` 为 `待审` 并提交检查点与「工作者提案」。

## Cycle 8 · 工作者（M-03-S2）

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：完成 `M-03-S2`（`REQ-09`：无损 `Int64` `ExternalProcessCommand` 含超 `2^53 - 1` 编解码与负控、`OutboxEngine` 多 Topic 单条参数化 SQL `WHERE ... "topic" IN (...)` 拦截实证、零环 `ManagedWorker` 含 `verify_topic_closure` 闭合自检 / 4 类 `SettleOutcome` 结算 / PG Advisory Lock 双连接池确定性互斥与异常释放锁 / SQLite 互斥 / 原生 Perceus 200 vs 600 轮 RSS 压测；`REQ-10`：`EventPersistence::TransactionalAudit` 原生事务级批次审计回调含 4 类多帧合并与净消除、`@secret`/`SecretPii` 脱敏、`RecordReader` 实现、同事务写审计表无递归与 `NestedDispatch` 拒收、单次 `dispatch` 与 `run_in_business_transaction` `SAVEPOINT` 隔离与回滚安全；`@axiom` 门面同步重导出与 `ManagedRuntime::new_worker`），代码检查点提交 `881169afe3bfcf5f2b1ea88b0887aee90dddc5fc`，完整 `bash scripts/ci.sh` 退出 `0`（`wasm-gc 58/58`、`native 582/582`、`js 581/581`、`AXIOM_Q06_SNAPSHOT` 三项哈希零漂移）；已将 `M-03` 标为 `待审`，交 Cycle 8 独立验收者判定。
- **上一轮预期核对**：不适用（由 Cycle 8 独立验收者按 Cycle 7 写下的预期逐条核对）。
- **本轮预期与预计投入**：不适用（工作者不作继续判断）。
- **偏离说明**：无。
- **证据位置**：
  - 代码检查点提交：`881169afe3bfcf5f2b1ea88b0887aee90dddc5fc`
  - 工作者提案：`docs/axiom-v21-mealy-algebra-and-managed-runtime/axiom-v21-mealy-algebra-and-managed-runtime-acceptance.md`（末尾「工作者提案」段）
  - 完整 CI、Perceus RSS 与接口差异证据：`docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-8/ci_full_run.txt`、`docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-8/perceus_managed_worker_rss.txt`、`docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-8/mbti_diff.txt`
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 30 分钟
- **下一步**：交由 Cycle 8 独立验收者复验 `M-03-S2` 与 `M-03` 全量待审门禁（并评估退休风险 `R-04` 与 `R-06`）。

## 派发 · 主 agent（验收者 · 圈 c=8 / M-03-S2 & M-03 待审）

- **派发对象**：验收者（圈 `c=8`，核验 `M-03-S2` 检查点 `881169a`、`REQ-09`/`REQ-10`、退休 `R-04`/`R-06` 及里程碑 `M-03` 全量门禁）
- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **派发状态**：`status: 实现中`、`cycle: 7/8` -> 待验收者推进至 `8/8`、`current-milestone: M-03`（`待审`）
- **结论摘要（步 M-03-S2）**：工作者已提交检查点 `881169a` 与证据 `5b1f9c4`、跑通完整 `bash scripts/ci.sh` 与 Perceus `ManagedWorker` 压测并将 `M-03` 标为 `待审`
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待独立验收者在干净克隆上完成 `c=8` 复验（含 `M-03` 完整门禁）并给出结论。

## Cycle 8 · 验收者（M-03-S2 & M-03 待审）

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：`接受`（代码检查点 `881169afe3bfcf5f2b1ea88b0887aee90dddc5fc` 在独立干净克隆 `/tmp/axiom-c8-verify` 上通过完整 `bash scripts/ci.sh` [`wasm-gc 58/58`、`native 582/582`、`js 581/581`、`.mbti` 零漂移零分叉、`AXIOM_Q06_SNAPSHOT` 三项哈希零漂移、既有测试零删减]、原生 Perceus 200 vs 600 轮 RSS 压测 [`18,481,152 B -> 18,120,704 B`，`-352 KiB`]、3 项独立对抗探针 P1–P3 [`native` + `js`、SQLite + PG 3/3 全绿] 与 6 项独立负向变异控制 M1–M6 [`6/6 KILLED`]；`REQ-09` 与 `REQ-10` 闭合；风险 `R-04` 与 `R-06` 均标为 `已退休` [`risks: 4/6 -> 6/6`]；里程碑 `M-03` 标为 `已完成` [`milestones: 2/4 -> 3/4`]；进度量 `剩余未闭合编号要求数(down): 12, 10, 9, 9, 7, 7, 6, 4 -> 2`；`cycle: 7/8 -> 8/8`；`current-milestone` 推进至 `M-04`，`next-step` 推进至 `M-04-S1`）。
- **上一轮预期核对**（对照 Cycle 7 验收记录写下的 Cycle 8 预期）：
  - 预期 1（`REQ-09`：无损 `Int64` `ExternalProcessCommand` 含超 `2^53-1`、多 Topic 单条 SQL `WHERE topic IN (...)` 拦截断言、零环 `ManagedWorker` 含 `verify_topic_closure` 闭合自检、真实 PG Advisory Lock 双连接确定性互斥与异常释放锁、SQLite 互斥及原生 Perceus `ManagedWorker` 200 vs 600 轮 RSS 稳定，在 SQLite + PG、`native` + `js` 正负控 100% 通过）：**命中**（完整 CI 双库双目标全绿；独立 Perceus 200 vs 600 轮 max RSS `-352 KiB` 零线性泄漏；对抗探针 P1 [含 `Int64::{min,max}` 与溢出拒收、JS 舍入兼容] 与 P2 [共享 Topic 多 EP 闭合自检、EP 报错走 `fail_outbox`、自定义无锁驱动 fallback 互斥与错误释放] 在 `native` + `js` 全绿；变异 M1–M4 精准击杀 `rc=2`；见 `evidence/cycle-8/verifier_c8_report.txt`）。
  - 预期 2（`REQ-10`：`TransactionalAudit` 原生事务级批次审计回调含 4 类多帧合并与净消除、`@secret`/`SecretPii` 脱敏、单次 `dispatch` 与 `run_in_business_transaction` 含 `SAVEPOINT` 回滚排除、同事务写审计表无递归/无 `NestedDispatch`、回调抛错整事务回滚、非 `TransactionalAudit` 不误触发，在 SQLite + PG、`native` + `js` 正负控 100% 通过）：**命中**（完整 CI 双库双目标全绿；对抗探针 P3 在 SQLite + PG、`native` + `js` 实证派生 `Summation`/`RecordStateMachine` 自动 `FullSnapshot` 首帧完整、`Get` 审计、`auto_erase_subject` 联动、`RecordReader` 泛型/Trait 对象调用与多回调原子回滚；变异 M5–M6 精准击杀 `rc=2`；见 `evidence/cycle-8/verifier_c8_report.txt`）。
  - 预期 3（完整 `bash scripts/ci.sh` 退出 `0`、`AXIOM_Q06_SNAPSHOT` 三项哈希零漂移、既有测试零删减、`M-03` 标为 `待审` 且具备退休 `R-04` 与 `R-06` 的充分证据）：**命中**（干净克隆 `bash scripts/ci.sh` 退出 `0` [`2m31s`]，三项哈希逐字符一致，测试文件 `0 deletions`，`M-03` 标为 `已完成`，`R-04` 与 `R-06` 均已退休）。
  - 预计投入核对：工作者预计 `28–35m`、实测 `~30m`（命中）；验收者预计 `12–16m`、实测 `~10m`（命中）。
- **本轮预期与预计投入**（Cycle 9 `M-04-S1` & `M-04` 终验）：
  - 预期 1：相对基线 `d7c99f55754c75939ce1340fa59e6b94f6423883` 的 B1（8 类型 `RecordReader`）、B2（新增 AST/错误枚举与 `AXIOM_Q06_SNAPSHOT` 哈希零漂移）、B3（全部新增公开符号在 `src/facade.mbt` 重导出且 `.mbti` 零漂移零分叉）及架构红线（零 `NestedDispatch`、零 Perceus 环、术语干净、既有测试零删减）残余均为 `0`。
  - 预期 2：PR 以 `--base axiom-v2-1` 合并（`state = MERGED`），`origin/axiom-v2-1` 包含全部 Q-02 产品提交，且 `origin/main` 与主仓库目录未被触碰。
  - 预期 3：独立验收者在 `origin/axiom-v2-1` 干净克隆上运行完整 `bash scripts/ci.sh` 退出 `0`（`wasm-gc`、`native`、`js` 全绿、`AXIOM_Q06_SNAPSHOT` 三项哈希零漂移），全部核心目标 1–3 与 `REQ-01..REQ-12` 终验通过。
  - 预计投入：工作者约 `12–18` 分钟，验收者约 `8–12` 分钟。
- **偏离说明**：无。
- **证据位置**：
  - 验收者独立复验、Perceus 压测、对抗探针与变异实验报告：`docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-8/verifier_c8_report.txt`
  - 更新后的验收记录（含 `M-04-S1`「下一步要达成的结果」与门禁）：`docs/axiom-v21-mealy-algebra-and-managed-runtime/axiom-v21-mealy-algebra-and-managed-runtime-acceptance.md`
  - 更新后的设计文档与状态头（`R-04`/`R-06` `已退休`，`M-03` `已完成`，`milestones: 3/4`，`risks: 6/6`，`progress: ..., 2`，`cycle: 8/8`，`current-milestone: M-04`，`next-step: M-04-S1`）：`docs/axiom-v21-mealy-algebra-and-managed-runtime/axiom-v21-mealy-algebra-and-managed-runtime.md`
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 10 分钟
- **下一步**：主 agent 核对状态头与验收记录一致后，新起工作者执行 `M-04-S1`（`REQ-11` 全仓终检与 `REQ-12` 经 PR 合入 `origin/axiom-v2-1` 并标 `M-04` 为 `待审`）。

## 派发 · 主 agent（工作者 · M-04-S1）

- **派发对象**：工作者（`M-04-S1`）
- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **派发状态**：`status: 实现中`、`cycle: 8/8`、`current-milestone: M-04`（`开放`）、`milestones: 3/4`（`M-01`/`M-02`/`M-03` 已完成）、`risks: 6/6`（全部风险已退休）、`progress: 12, 10, 9, 9, 7, 7, 6, 4, 2`、`next-step: M-04-S1`
- **结论摘要（上圈 c=8）**：`接受`（`REQ-09`/`REQ-10` 闭合、`R-04`/`R-06` 退休、`M-03` 标记 `已完成`，进度 `4 -> 2`）
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待新工作者完成 `M-04-S1`（`REQ-11` B1/B2/B3 门面与架构红线终检、`REQ-12` 合并最新 `origin/axiom-v2-1`、完整 `bash scripts/ci.sh` 全绿并经 `--base axiom-v2-1` PR 合入 `origin/axiom-v2-1`），标 `M-04` 为 `待审` 并提交检查点与「工作者提案」。


## Cycle 9 · 工作者（M-04-S1）

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：完成 `M-04-S1`（`REQ-11` 全仓 B1/B2/B3、门面重导出、架构红线与术语卫生清查及 5 处测试名称/注释内部编号清理提交 `102a2044856e4cea078f5f9434727d5009f51a06`；`REQ-12` 合并最新 `origin/axiom-v2-1`、完整 `bash scripts/ci.sh` 全绿并经 PR #9 `--base axiom-v2-1` 合入 `origin/axiom-v2-1` [`f7b3cb666b2630f935c222eafdb0a8c5c31ecb58`]，`origin/main` 维持 `4328fb17a0809d58a42fa670c565a3cbc33bb95d` 未变动），已将 `M-04` 标为 `待审`，交由 Cycle 9 独立验收者在 `origin/axiom-v2-1` 干净克隆上终验。
- **上一轮预期核对**：不适用（由 Cycle 9 独立验收者对照 Cycle 8 写下的预期逐条核对）。
- **本轮预期与预计投入**：不适用（工作者不作继续判断）。
- **偏离说明**：无。
- **证据位置**：
  - 合入 `origin/axiom-v2-1` 的最终代码提交：`102a2044856e4cea078f5f9434727d5009f51a06`；合并提交：`f7b3cb666b2630f935c222eafdb0a8c5c31ecb58`（PR `https://github.com/fluxionlab/axiom/pull/9`）
  - 工作者提案：`docs/axiom-v21-mealy-algebra-and-managed-runtime/axiom-v21-mealy-algebra-and-managed-runtime-acceptance.md`（末尾「工作者提案」段）
  - 完整 CI、B1/B2/B3 与 PR 合入证据：`docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-9/ci_full_run.txt`、`docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-9/b1_b2_b3_and_redlines_audit.txt`、`docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-9/pr_merge_verification.txt`
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 11 分钟
- **下一步**：交由 Cycle 9 独立验收者在 `origin/axiom-v2-1`（`f7b3cb666b2630f935c222eafdb0a8c5c31ecb58`）干净克隆上执行 `M-04` 与全任务终验。

## 派发 · 主 agent（终验 · 验收者 · 圈 c=9 / M-04-S1 & M-04 待审）

- **派发对象**：验收者（圈 `c=9`，在 `origin/axiom-v2-1` 干净克隆上核验 `M-04-S1` / PR `#9` 合入 `f7b3cb6` 与全任务终验）
- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **派发状态**：`status: 实现中`、`cycle: 8/8` -> 待验收者推进至 `9/8`、`current-milestone: M-04`（`待审`）、`risks: 6/6`
- **结论摘要（步 M-04-S1）**：工作者已提交检查点 `102a204`、经 PR `#9` 合入 `origin/axiom-v2-1`（`f7b3cb6`）、记录证据 `caa5fa2` 并将 `M-04` 标为 `待审`
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待独立验收者在 `origin/axiom-v2-1` 干净克隆上完成终验并给出最终结论。

## Cycle 9 · 验收者（M-04-S1 & M-04 待审 · 全任务终验）

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：`已完成`（在 `origin/axiom-v2-1` 合并提交 `f7b3cb666b2630f935c222eafdb0a8c5c31ecb58` [PR `#9` 合入 `102a2044856e4cea078f5f9434727d5009f51a06`] 的独立干净克隆 `/tmp/axiom-c9-verify` 上一次通过完整 `bash scripts/ci.sh` [`2m31s`，`wasm-gc 58/58`、`native 582/582`、`js 581/581`、`.mbti` 零漂移零分叉、4/4 `AXIOM_Q06_SNAPSHOT` 三项哈希零漂移]；独立 B1 [8+1 `RecordReader`] / B2 [AST 与 Manifest 非默认编码] / B3 [21/21 新增顶层公开符号全量重导出] 残余均为 `0`；架构红线 [`NestedDispatch` 4 处守卫、Perceus 零环、DAG 分层与 FFI 边界、既有测试零删减、术语卫生] 与 `origin/main` / 主仓库零触碰全部实证通过；`REQ-11` 与 `REQ-12` 闭合；里程碑 `M-04` 由 `待审` 标为 `已完成` [`milestones: 3/4 -> 4/4`]；风险 `R-01..R-06` 全部 `已退休` [`6/6`]；进度量 `剩余未闭合编号要求数(down): 12, 10, 9, 9, 7, 7, 6, 4, 2 -> 0`；`cycle: 8/8 -> 9/8`；`next-step: 已完成`；`status: 实现中 -> 已完成`）。
- **上一轮预期核对**（对照 Cycle 8 验收记录写下的 Cycle 9 预期）：
  - 预期 1（相对基线 `d7c99f55754c75939ce1340fa59e6b94f6423883` 的 B1、B2、B3 及架构红线残余均为 `0`）：**命中**（独立解析 `origin/axiom-v2-1` `.mbti` 确认 B1 8+1 处 `RecordReader` 实现与 8 方法 Trait 完整、B2 全仓枚举闭合与 4/4 `AXIOM_Q06_SNAPSHOT` 三项哈希零漂移、B3 21/21 新增顶层公开符号零遗漏、4 处 `NestedDispatch` 守卫完好、0 `extern` FFI 越界、0 既有测试删除、生产代码/测试名/错误信息 0 术语违规 [另记 2 处不阻塞的 `M-01` 测试注释括号标签 `(N-01)`/`N-02:`]；见 `evidence/cycle-9/verifier_c9_report.txt`）。
  - 预期 2（PR 已以 `--base axiom-v2-1` 合并 `state = MERGED`，`origin/axiom-v2-1` 包含全部 Q-02 产品提交，且 `origin/main` 与主仓库目录未被触碰）：**命中**（`gh pr list` 确认唯一 PR `#9` `baseRefName=axiom-v2-1`、`state=MERGED`、`mergeCommit=f7b3cb666b2630f935c222eafdb0a8c5c31ecb58`；`git merge-base --is-ancestor` 证实 `d7c99f5` 与 `102a204` 均为 `origin/axiom-v2-1` 祖先；`origin/axiom-v2-1..HEAD` 仅含 `docs/axiom-v21-mealy-algebra-and-managed-runtime/`；`origin/main` 维持 `4328fb17a0809d58a42fa670c565a3cbc33bb95d` 且 `/Users/camus/Work/fluxionlab/axiom` 与 `/Users/camus/Work/fluxionlab/axiom-v2-1-main` 均干净未改；见 `evidence/cycle-9/verifier_c9_report.txt`）。
  - 预期 3（独立验收者在 `origin/axiom-v2-1` 最新提交干净克隆上运行完整 `bash scripts/ci.sh` 退出 `0`，满足全部核心目标 1–3 与 `REQ-01..REQ-12` 终验条件）：**命中**（`/tmp/axiom-c9-verify` 在 `f7b3cb666b2630f935c222eafdb0a8c5c31ecb58` 上一次跑通 `bash scripts/ci.sh` 退出 `0`，耗时 `2m31s`，`wasm-gc 58/58`、`native 582/582`、`js 581/581`，4/4 `AXIOM_Q06_SNAPSHOT` 三项哈希零漂移，后置工作树全净；见 `evidence/cycle-9/verifier_c9_report.txt`）。
  - 预计投入核对：工作者预计 `12–18m`、实测 `~11m`（命中）；验收者预计 `8–12m`、实测 `~6m`（命中）。
- **本轮预期与预计投入**：无（任务已终态 `已完成`，交由主 agent 执行终态总结、终态记录合入 `origin/axiom-v2-1`、用户报告与队列接力）。
- **偏离说明**：无。
- **证据位置**：
  - 验收者独立终验报告：`docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-9/verifier_c9_report.txt`
  - 更新后的验收记录：`docs/axiom-v21-mealy-algebra-and-managed-runtime/axiom-v21-mealy-algebra-and-managed-runtime-acceptance.md`
  - 更新后的设计文档与状态头（`status: 已完成`，`M-04: 已完成`，`milestones: 4/4`，`risks: 6/6`，`progress: ..., 0`，`cycle: 9/8`，`next-step: 已完成`）：`docs/axiom-v21-mealy-algebra-and-managed-runtime/axiom-v21-mealy-algebra-and-managed-runtime.md`
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 6 分钟
- **下一步**：主 agent 补充 `retro.md` 终止总结、提交并合入终态文档记录至 `origin/axiom-v2-1`、向用户报告并启动队列接力会话。

## 终态总结 · 主 agent

- **终止状态与原因**：`已完成` — 全部核心目标（核心目标 1、2、3）、全部编号要求（`REQ-01..REQ-12`）、全部风险（`R-01..R-06`）与全部里程碑（`M-01..M-04`）均已交付并通过 PR `#9` 合入 `origin/axiom-v2-1`（`f7b3cb666b2630f935c222eafdb0a8c5c31ecb58`），独立验收者在 `origin/axiom-v2-1` 干净克隆上终验全绿（`bash scripts/ci.sh` 退出码 `0`：`wasm-gc` `58/58`、`native` `582/582`、`js` `581/581`，4/4 `AXIOM_Q06_SNAPSHOT` 哈希零漂移，`origin/main` 与主仓库目录零触碰）。
- **立项轮数、圈数与各里程碑最终状态**：
  - 立项轮数：`design-round: 1/3`（`d=0` 独立评审检出 2 项源码实证阻塞 `B-01`、`B-02`，`d=1` 实质修订后一次通过）。
  - 执行圈数：`cycle: 9/8`（预计 `C=8`，实际 `9` 圈完成：7 个计划步 + 2 次首次退回局部返工，`M-01`/`M-03`/`M-04` 首验通过，`M-02` 两步各经 1 次局部返工闭合 3 项对抗检出缺陷）。
  - 里程碑最终状态：`M-01` `已完成`（`c=2`）、`M-02` `已完成`（`c=6`）、`M-03` `已完成`（`c=8`）、`M-04` `已完成`（`c=9`）。
- **预期核对命中情况**：
  - 立项评审预期：`2/2` 命中（`d=0`、`d=1` 均命中）。
  - 实现与验收预期：`c=1..c=9` 共 26 条可二元判定预期中 `23/26` 命中、`3/26` 未命中（`c=3` 未命中 2 条对应 `DEF-01`/`DEF-02`、`c=5` 未命中 1 条对应 `DEF-03`，均于下一圈局部续验全部命中闭合）。
- **评审账本统计**：
  - 阻塞问题：`2`（`B-01`、`B-02`，均于 `d=1` 实质修订并关闭）
  - 注意事项：`4`（`N-01..N-04`）
  - 驳回：`0`
  - 转换为风险：`0`
  - 范围外发现：`0`
- **再入次数与原因**：`reentries: 0`（无运行期独立复评或再设计）。
- **实现缺陷、验证缺口与结构性修改**：
  - 实现缺陷：`3` 项（均已闭合，残余 `0`）；验证缺口：`0` 项未闭合。
  - 逃逸类别分布：**A 验证体系缺陷** `1` 项（`DEF-02`）、**B 用例不足** `2` 项（`DEF-01`、`DEF-03`）、**C 其他** `0` 项。
  - 各「机制·模块」与完成的结构性修改：
    1. `状态模型缺维度 · src/computations`（`DEF-01`）：重构 `RecordStateMachineHandle::apply_event`（`src/computations/record_state_machine.mbt`）先按 `cur_state` 命中 `source_states()` 分区再求值 `host_match`，完整闭合 5 分支真值表（修复提交 `1d8b71c`）。
    2. `多副本漂移 · 跨模块`（`DEF-02`）：在 `src/core/{computation,schema}.mbt` 建立单一权威 `RecordStateMachineSpec::is_state_insert_materializable` / `Schema::insert_materialized_rsm_fields` / `Schema::merged_record_owners`，统一贯通 `src/storage/table_map.mbt`（普通实体/关系连接表/`MergedEntity`/`MergedRelation`）、`src/runtime/rsm_init.mbt` 与 `src/migration/column_promotion.mbt`，并补齐 SQLite `PRAGMA table_info` + PostgreSQL `information_schema.columns` + 10/10 原始 SQL `INSERT NULL` 拒收负控（修复提交 `1d8b71c`）。
    3. `多副本漂移 · 跨模块`（`DEF-03`）：统一 `enforce_theorem_1_unique_owners`（`src/core/compile.mbt`）与 `DerivedFieldGuard::from_schema`（`src/runtime/protocol.mbt`）沿 `schema.merged_record_owners` 的双向展开，闭合跨 `MergedEntity` 的独占 `attempt_fence_property` / 纯 `DataBased` / 非 RSM 独占列禁止规则及具体成员 RSM `version_property` 守卫对称性（修复提交 `fba5950`）。
- **进度量完整序列**：`剩余未闭合编号要求数(down): 12, 10, 9, 9, 7, 7, 6, 4, 2, 0`。
- **主干既有缺陷及登记**：无（基线 `d7c99f55754c75939ce1340fa59e6b94f6423883` 全绿 `531` native / `530` js / `48` wasm-gc；终态 `582` native / `581` js / `58` wasm-gc 全绿，既有测试零删减）。
- **对编号要求的全部取舍**：无任何放宽或删减；`REQ-01..REQ-12` 100% 按原契约闭合（证据：`evidence/cycle-1..9/verifier_c*_report.txt`）。
- **各角色用量合计与实测单位成本（供下游 `Q-03` 估算引用）**：
  - Token/费用报告：执行环境未报告 token 数；外部付费 `USD 0`（硬预算 `USD 0`）。
  - 立项独立评审（2 次）：`5m`、`4m` — **平均 `4.5` 分钟/次**。
  - 工作者实测单位成本（共 9 次：7 主步 + 2 局部返工）：`M-01-S1` `26m`、`M-01-S2` `24m`、`M-02-S1` `29m` + 返工 `13m`、`M-02-S2` `24m` + 返工 `7m`、`M-03-S1` `29m`、`M-03-S2` `30m`、`M-04-S1` `11m` — **全量平均 `21.4` 分钟/次、中位 `24` 分钟/次（主步平均 `24.7` 分钟、中位 `26` 分钟；局部返工平均 `10` 分钟）**。
  - 验收者实测单位成本（9 圈，含干净克隆、独立对抗探针与多组负向变异控制）：`c=1` `7m`、`c=2` `8m`、`c=3` `14m`、`c=4` `10m`、`c=5` `12m`、`c=6` `12m`、`c=7` `13m`、`c=8` `10m`、`c=9` `6m` — **平均 `10.2` 分钟/圈、中位 `10` 分钟/圈**。
  - 复评次数与圈数之比：`0 / 9 = 0.00`。
- **人工介入次数**：`0` 次（全流程自主闭环至终态）。
- **对协议的改进建议**：
  1. 对涉及 `MergedEntity` / `MergedRelation` 与多模块编译规则的新特性，建议在立项期「决定登记」或里程碑检查项中显式列出“跨 `MergedEntity` 宿主与具体成员正反双向”核对项，可提前预防类似 `DEF-02` / `DEF-03` 的多副本展开不对称（证据：`evidence/cycle-3/verifier_c3_report.txt`、`evidence/cycle-5/verifier_c5_report.txt`）。
  2. 涉及数据库物理 DDL 约束（如 `NOT NULL`、`CHECK`、索引）的任务要求，工作者自查清单中强制包含一次数据库元数据查询（SQLite `PRAGMA table_info` / PG `information_schema`）+ 原始 SQL 违例拒收负控，防止“仅验证 Schema 声明未验证物理生效”（证据：`DEF-02`、`evidence/cycle-4/verifier_c4_report.txt`）。
  3. 保持“每步首次验收 `不接受` 直接续用原工作者做局部返工”机制极为高效（两次局部返工仅耗时 `13m` 与 `7m` 即彻底闭合 `DEF-01..DEF-03` 且零引入新缺陷，证据：`evidence/cycle-4/verifier_c4_report.txt`、`evidence/cycle-6/verifier_c6_report.txt`）。
