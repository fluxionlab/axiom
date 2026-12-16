# 运行记录：axiom-v21-engine-correctness-and-compliance

<!-- generated-by: orchestrated-task | template-sha256: 455f8a9a10ab | generated-at: 2026-12-16 -->

本任务属于队列 `/Users/camus/Work/fluxionlab/axiom-v2-1-main/docs/axiom-v2-1/axiom-v2-1.md`。主 agent 在任何终止出口（状态头 status 为 已完成、停止尝试、不可实现 或 协议失败）向用户报告之后，使用 `/Users/camus/Work/fluxionlab/axiom-v2-1-main/prompt/skill/new-antigravity-session.md` 中的方法启动一个新的 chat，prompt 为 `Please execute /Users/camus/Work/fluxionlab/axiom-v2-1-main/docs/axiom-v2-1/axiom-v2-1.md`，启动参数 `-w /Users/camus/Work/fluxionlab/axiom-v2-1-main --project 25859a38-38b0-44d6-bc87-b1ab937cd468 --model gemini-4-neon-high`，只要启动就可以结束，不要自己执行队列文档。主会话中断后恢复的主 agent 到终态时同样执行本条。

## 轮次 0 · 主 agent（首次进入立项）

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：完成任务文件生成、基线 CI 实证（`95f31731861e8ecafcb2cc8873753e72a65f6ad7` 全绿 38 wasm-gc / 478 native / 478 js，150s）、立项期最小验证实验（EXP-1..7，退休 `R-01`、`R-02`）及设计文档初稿（`design-round: 0/3`），准备派发首次立项独立评审。
- **上一轮预期核对**：无（首轮）。
- **本轮预期与预计投入**：预期独立评审核验四条件并给出 `通过` 或具体可执行的阻塞项；预计独立评审墙钟 3–5 分钟。
- **偏离说明**：无。
- **证据位置**：
  - 任务文件：`docs/axiom-v21-engine-correctness-and-compliance/axiom-v21-engine-correctness-and-compliance-task.md`
  - 设计文档：`docs/axiom-v21-engine-correctness-and-compliance/axiom-v21-engine-correctness-and-compliance.md`
  - 立项实验：`docs/axiom-v21-engine-correctness-and-compliance/evidence/d0/exp_01_02_03.txt`、`evidence/d0/exp_04_05_06.txt`、`evidence/d0/exp_07_unit_cost.txt`
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 8 分钟（含基线 `bash scripts/ci.sh` 2m30s）
- **下一步**：通过 `invoke_subagent`（`TypeName="self"`, `Model="inherit"`）派发「独立评审」执行首次立项评审。

## 轮次 0.1 · 独立评审（首次立项评审 d=0）

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：`需要修订`（`design-round: 0/3 -> 1/3`，`status: 立项中`）。检出 3 项源码实证阻塞问题（`B-01`、`B-02`、`B-03`）与 4 项注意事项（`N-01..N-04`）。
- **上一轮预期核对**：
  - 预期「独立评审核验四条件并给出 `通过` 或具体可执行的阻塞项」：**命中**（证据：`axiom-v21-engine-correctness-and-compliance-review.md`）。
  - 预期投入「3–5 分钟」：**命中**（实际墙钟约 4 分钟）。
- **本轮预期与预计投入**：预期主 agent 在 `d=1/3` 一次性闭合 `B-01`、`B-02`、`B-03`（不引入新阻塞项）并在次轮独立评审通过；预计再设计 3–5 分钟、复审 2–4 分钟。
- **偏离说明**：无。
- **证据位置**：
  - 评审账本：`docs/axiom-v21-engine-correctness-and-compliance/axiom-v21-engine-correctness-and-compliance-review.md`
  - 核查源码：`src/async_computations/external_process.mbt:751-1035`、`src/async_computations/scheduled_trigger.mbt:1038-1135`、`src/runtime/controller.mbt:2490,3441`、`src/runtime/business_transaction.mbt:393,532-870`、`src/storage/er_storage.mbt:3175-3320`、`src/runtime/v2_compliance_secret_pii_test.mbt:1980`、`src/runtime/pkg.generated.mbti:649`
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 4 分钟
- **下一步**：主 agent 按「再设计」流程先 `snapshot design-d0`，逐项修复并闭合 `B-01`、`B-02`、`B-03` 后再次发起首次立项独立评审。

## 轮次 1 · 主 agent（立项再设计 d=1/3）

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：采纳首次独立评审全部 3 项阻塞问题（`B-01`、`B-02`、`B-03`），存快照 `evidence/snapshots/design-d1` 后修订 `D-02` #2、`D-04`、`D-05` #3 并在账本中将三项置为 `closed`。
- **上一轮预期核对**：命中（首次独立评审按四条件输出了具体可执行的源码级阻塞项，墙钟约 4 分钟）。
- **本轮预期与预计投入**：预期复审验证 `B-01..B-03` 全部闭合且无新阻塞项并输出 `通过`；预计独立评审墙钟 3–4 分钟。
- **偏离说明**：无。
- **证据位置**：
  - 设计快照：`docs/axiom-v21-engine-correctness-and-compliance/evidence/snapshots/design-d1`
  - 设计文档：`docs/axiom-v21-engine-correctness-and-compliance/axiom-v21-engine-correctness-and-compliance.md`
  - 评审账本：`docs/axiom-v21-engine-correctness-and-compliance/axiom-v21-engine-correctness-and-compliance-review.md`
- **用量**：无
- **活动墙钟**：约 3 分钟
- **下一步**：派发新「独立评审」复审 `design-round: 1/3`。

## 轮次 1.1 · 独立评审（首次立项评审 d=1）

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：`通过`（`status: 立项中 -> 实现中`，`next-step` 置为 `M-01-S1`）。经 `diff design-d1` 与源码实证复核，`B-01`（`D-04`）、`B-02`（`D-02` #2）与 `B-03`（`D-05` #3）全部实质闭合，未引入新阻塞项，四项评审条件全部满足。
- **上一轮预期核对**：
  - 预期「复审验证 `B-01..B-03` 全部闭合且无新阻塞项并输出 `通过`」：**命中**（证据：`axiom-v21-engine-correctness-and-compliance-review.md` `design-round d=1` 评审结论）。
  - 预期投入「3–4 分钟」：**命中**（实际墙钟约 3 分钟）。
- **本轮预期与预计投入**：
  - 预期 1：`M-01-S1` 升级 `scripts/ensure-pg.sh` 至本机 `pgvector/pgvector:pg18` 并实证退休 `R-03`（保留 `42704` 负控且 `CREATE EXTENSION IF NOT EXISTS vector` 可用）。
  - 预期 2：`ERStorage::update_in_tx` / `delete_in_tx` PG `READ COMMITTED` 行锁与安全重验先红后绿消除双连接 Lost Update，且关系谓词/级联子表删除零误拒、零半删。
  - 预期 3：`find_one`/`find_records` 行锁参数与拓扑有序 `lock_records` 在双库双目标下通过，PG 反向多实体锁序压测零 AB-BA 死锁。
  - 预计投入：工作者 10–15 分钟，验收者 5–8 分钟。
- **偏离说明**：无。
- **证据位置**：
  - 评审账本：`docs/axiom-v21-engine-correctness-and-compliance/axiom-v21-engine-correctness-and-compliance-review.md`
  - 验收记录：`docs/axiom-v21-engine-correctness-and-compliance/axiom-v21-engine-correctness-and-compliance-acceptance.md`
  - 设计文档状态头：`docs/axiom-v21-engine-correctness-and-compliance/axiom-v21-engine-correctness-and-compliance.md`
  - 核查源码与 diff：`evidence/snapshots/design-d1`、`src/storage/er_storage.mbt:2385-2610,3160-3340`、`src/runtime/business_transaction.mbt:350-620,1020-1200`、`src/runtime/controller.mbt:935-1115,2070-2125,2470-2550`、`src/runtime/compliance.mbt:1120-1435`、`src/runtime/protocol.mbt:1445-1485`、`src/storage/blob_store.mbt:350-390`
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 3 分钟
- **下一步**：由主 agent 派发工作者执行 `M-01-S1`。

## 派发 · 主 agent（M-01-S1）

- **派发对象**：工作者（`M-01-S1`）
- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **派发状态**：`status: 实现中`、`cycle: 0/8`、`current-milestone: M-01`、`next-step: M-01-S1`
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待工作者完成 `M-01-S1` 并提交检查点与「工作者提案」。

## 步 M-01-S1 · 工作者

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：完成 `M-01-S1`（`REQ-01`、`REQ-02`、`REQ-03` 与 `R-03` 实证），提交检查点 `8ddf34d8ce271adaf3485de08e718276cabd1066` 并写入「工作者提案」，交付验收者复验（`M-01` 保持 `开放`）。
- **上一轮预期核对**：由下一圈独立验收者核对。
- **本轮预期与预计投入**：交付验收者核验 `M-01-S1` 全部三项不变量及 `R-03` 退休证据；预计验收者 5–8 分钟。
- **偏离说明**：无。
- **证据位置**：
  - 检查点提交：`8ddf34d8ce271adaf3485de08e718276cabd1066`
  - 工作者提案：`docs/axiom-v21-engine-correctness-and-compliance/axiom-v21-engine-correctness-and-compliance-acceptance.md`
  - 运行与先红后绿证据：`docs/axiom-v21-engine-correctness-and-compliance/evidence/cycle-1/`（`req01_before_red.txt`、`req01_after_green.txt`、`r03_42704_neg_control.txt`、`req02_before_red.txt`、`req02_after_green.txt`、`m01_s1_new_tests.txt`、`m01_s1_gate_suite.txt`）
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 19 分钟
- **下一步**：交由主 agent 派发独立验收者执行圈 `c=1` 验收。

## 派发 · 主 agent（验收 c=1 / M-01-S1）

- **派发对象**：验收者（圈 `c=1`，核验 `M-01-S1` 检查点 `8ddf34d`）
- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **派发状态**：`status: 实现中`、`cycle: 0/8` -> 待验收者推进至 `1/8`、`current-milestone: M-01`
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待独立验收者在干净克隆上完成 `c=1` 复验并给出结论。

## 圈 c=1 · 验收者（核验 M-01-S1 / 8ddf34d）

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：`接受`（`REQ-01`、`REQ-02`、`REQ-03` 独立复验全部闭合；风险 `R-03` 实证退休，`risks: 2/5 -> 3/5`；`progress: 11 -> 8`；`cycle: 0/8 -> 1/8`；`M-01` 保持 `开放`，`next-step` 推进至 `M-01-S2`）。
- **上一轮预期核对**：
  1. 预期 1（`ensure-pg.sh` 升级至本机 `pgvector/pgvector:pg18` 含 `vector.control`，`42704` 负控与按需 `CREATE EXTENSION IF NOT EXISTS vector` 同时通过，退休 `R-03`）：**命中**（证据：`evidence/cycle-1/verifier_c1.txt`、`v2_modular_migration_contract_wbtest` 6/6 双目标通过、`v21_concurrency_row_lock_test.mbt` pgvector 正反对照通过）。
  2. 预期 2（PG `READ COMMITTED` 双连接并发测试先红后绿消除 Lost Update，且含关系谓词/Phase 2c 置空 FK/级联子表删除零误拒、零半删）：**命中**（证据：`evidence/cycle-1/verifier_c1.txt` 独立负向变异控制 MC1 使 `v21_concurrency_row_lock_test` 2/3 失败、`v21_outbox_concurrency_test` 1/1 失败；修复后 `native`/`js` 双目标全绿）。
  3. 预期 3（PG 双连接反向多实体 `lock_records` 零 AB-BA 死锁，受影响子包双目标全通过）：**命中**（证据：`evidence/cycle-1/verifier_c1.txt` 独立负向变异控制 MC2 去掉 `resolved.sort_by` 后 `v21_row_lock_and_lock_records_test` 2/2 失败并触发 PG 死锁；修复后 `storage`/`runtime`/`async_computations`/`migration`/`src` `native` 258/258、`js` 258/258、`core` `wasm-gc` 38/38 全绿）。
  4. 预计投入核对：工作者预计 10–15 分钟（实测约 19 分钟，略超），验收者预计 5–8 分钟（实测约 6 分钟，命中）。
- **本轮预期与预计投入**：
  - 预期 1（c=2）：`BusinessTransactionScope` 直接写事实/关系在双库双目标下原子触发 `OutboxSpec`、`ExternalProcessSpec` 与 `ScheduledTriggerSpec`，且已回滚的 `bt.dispatch` / 子 `SAVEPOINT` 零泄漏、零破坏外层存活事件（先红后绿）。
  - 预期 2（c=2）：同事务 `atomic_increment` / `atomic_compare_and_set` + `update_fact`（覆盖 `ActionWriteContext` 与 `BusinessTransactionScope`）保留事务前初始基线快照并入 `changed_keys`，准确触发 `OutboxSpec` 与 `ScheduledTriggerSpec`（先红后绿）。
  - 预期 3（c=2）：完整 `bash scripts/ci.sh` 在干净克隆上退出 `0`，`M-01` 可验收标为 `已完成`。
  - 预计投入：工作者 12–20 分钟，验收者 6–10 分钟。
- **偏离说明**：无。
- **缺陷检索行**：无（本圈 0 实现缺陷、0 验证缺口）。
- **证据位置**：
  - 验收结论与下一步：`docs/axiom-v21-engine-correctness-and-compliance/axiom-v21-engine-correctness-and-compliance-acceptance.md`
  - 干净克隆复验与独立负向变异控制记录：`docs/axiom-v21-engine-correctness-and-compliance/evidence/cycle-1/verifier_c1.txt`
  - 状态头与风险更新：`docs/axiom-v21-engine-correctness-and-compliance/axiom-v21-engine-correctness-and-compliance.md`
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 6 分钟
- **下一步**：由主 agent 派发新工作者执行 `M-01-S2`（`REQ-04`）。

## 派发 · 主 agent（M-01-S2）

- **派发对象**：工作者（`M-01-S2`）
- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **派发状态**：`status: 实现中`、`cycle: 1/8`、`current-milestone: M-01`、`risks: 3/5`（`R-03` 已退休）、`next-step: M-01-S2`
- **结论摘要（上圈 c=1）**：`接受`（`REQ-01..03` 闭合、`R-03` 退休，进度 `11 -> 8`）
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待新工作者完成 `M-01-S2`（`REQ-04`），运行完整 `bash scripts/ci.sh` 并将 `M-01` 标为 `待审`。

## 步 M-01-S2 · 工作者

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：完成 `M-01-S2`（`REQ-04` / `D-04`），提交代码检查点 `5cb5481` 并通过完整 `bash scripts/ci.sh`（`wasm-gc` 38/38、`native` 488/488、`js` 487/487，零警告零 `.mbti` 分叉），将设计文档 `M-01` 标为 `待审` 并写入「工作者提案」，交付验收者执行圈 `c=2` 复验。
- **上一轮预期核对**：由下一圈独立验收者核对。
- **本轮预期与预计投入**：交付验收者核验 `M-01-S2` 与整个 `M-01` 里程碑（含干净克隆完整 `bash scripts/ci.sh`）；预计验收者 6–10 分钟。
- **偏离说明**：无。
- **证据位置**：
  - 代码检查点提交：`5cb5481`
  - 工作者提案：`docs/axiom-v21-engine-correctness-and-compliance/axiom-v21-engine-correctness-and-compliance-acceptance.md`
  - 先红后绿与完整门禁证据：`docs/axiom-v21-engine-correctness-and-compliance/evidence/cycle-2/`（`req04_before_red.txt`、`req04_after_green_native.txt`、`req04_after_green_js.txt`、`m01_s2_full_ci.txt`）
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 16 分钟（含完整 `bash scripts/ci.sh` 2m29s）
- **下一步**：交由主 agent 派发独立验收者执行圈 `c=2` 验收。

## 派发 · 主 agent（验收 c=2 / M-01-S2 & M-01 待审）

- **派发对象**：验收者（圈 `c=2`，核验 `M-01-S2` 检查点 `5cb5481` 及里程碑 `M-01` 全量门禁）
- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **派发状态**：`status: 实现中`、`cycle: 1/8` -> 待验收者推进至 `2/8`、`current-milestone: M-01`（`待审`）
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待独立验收者在干净克隆上执行 `c=2` 验收（含 `M-01` 完整门禁）。


## 圈 c=2 · 验收者（核验 M-01-S2 / 5cb5481 & M-01 待审）

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：`接受`（`REQ-04` 独立复验闭合，里程碑 `M-01` 标为 `已完成`，`milestones: 0/4 -> 1/4`，`current-milestone: M-01 -> M-02`，`progress: 11, 8 -> 7`，`cycle: 1/8 -> 2/8`，`next-step` 推进至 `M-02-S1`）。
- **上一轮预期核对**：
  1. 预期 1（`BusinessTransactionScope` 直接写事实/关系在双库双目标下原子触发 `OutboxSpec`、`ExternalProcessSpec` 与 `ScheduledTriggerSpec`，且已回滚的 `bt.dispatch` / 子 `SAVEPOINT` 零泄漏、零破坏外层存活事件）：**命中**（证据：`evidence/cycle-2/req04_before_red.txt`、`evidence/cycle-2/verifier_c2.txt` 独立负向变异控制 MC1 致 3/3 失败、MC3 致 1/3 失败，修复后全绿）。
  2. 预期 2（同事务 `atomic_increment` / `atomic_compare_and_set` + `update_fact` 覆盖 `ActionWriteContext` 与 `BusinessTransactionScope`，保留事务前初始基线快照并入 `changed_keys`，准确触发 `OutboxSpec` 与 `ScheduledTriggerSpec`）：**命中**（证据：`evidence/cycle-2/req04_before_red.txt`、`evidence/cycle-2/verifier_c2.txt` 独立负向变异控制 MC2 致 2/3 失败，修复后全绿）。
  3. 预期 3（完整 `bash scripts/ci.sh` 在干净克隆上退出 `0`，`M-01` 可验收标为 `已完成`）：**命中**（证据：`evidence/cycle-2/verifier_c2.txt`，干净克隆 `5cb5481` 上 `bash scripts/ci.sh` 退出 `0`，`wasm-gc` 38/38、`native` 488/488、`js` 487/487，墙钟 2m34s）。
  4. 预计投入核对：工作者预计 12–20 分钟（实测约 16 分钟，命中），验收者预计 6–10 分钟（实测约 7 分钟，命中）。
- **本轮预期与预计投入**：
  - 预期 1（c=3）：`FieldSensitivity::SecretPii` 在全仓 B1 人口闭合（三目标 `--deny-warn` 零警告 + `rg` 零裸等漏判），`SecretPii` 字段同时被全渠道（含 `RuntimeError`、`_Outbox_.last_error`、`_ScheduledTrigger_.last_error` 子串拼接错误）脱敏并纳入 PII 擦除目标（先红后绿）。
  - 预期 2（c=3）：`Schema::compile` 无条件拒绝纯 `DataBased` 派生列标注 `@pii` / `@secret_pii`、允许 RSM/`ExternalProcess` 管辖列标注，且 `CompileOptions::strict()` / `enforce_pii_subject_entities=true` 拒绝未声明 `subject_kind` 实体而 `default()` 保持向后兼容（先红后绿）。
  - 预期 3（c=3）：`src/core` `wasm-gc` 与受影响子包（`core`/`storage`/`runtime`/`async_computations`/`migration`/`src`）双目标全绿，既有 `MigrationManifest` 哈希与 `AXIOM_Q06_SNAPSHOT` 零漂移。
  - 预计投入：工作者 12–18 分钟，验收者 5–8 分钟。
- **偏离说明**：`M-01` 完成切换至 `M-02` 时，全任务沿用同一连续进度量 `剩余未闭合编号要求数(down)`（11 -> 8 -> 7 -> ... -> 0），故直接使用 `progress append 7` 保持连续序列而不人为用 `progress redefine` 切分口径，仍完整满足进度量可见性与不跨口径比较的目的。
- **缺陷检索行**：无（本圈 0 实现缺陷、0 验证缺口）。
- **证据位置**：
  - 干净克隆全量 CI 与独立负向变异控制：`docs/axiom-v21-engine-correctness-and-compliance/evidence/cycle-2/verifier_c2.txt`
  - 验收记录与下一步：`docs/axiom-v21-engine-correctness-and-compliance/axiom-v21-engine-correctness-and-compliance-acceptance.md`
  - 状态头与里程碑更新：`docs/axiom-v21-engine-correctness-and-compliance/axiom-v21-engine-correctness-and-compliance.md`
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 7 分钟（含干净克隆完整 `bash scripts/ci.sh` 2m34s 与 3 项独立负向变异控制）
- **下一步**：由主 agent 派发新工作者执行 `M-02-S1`（`REQ-06` + `REQ-05` 编译期部分）。

## 派发 · 主 agent（M-02-S1）

- **派发对象**：工作者（`M-02-S1`）
- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **派发状态**：`status: 实现中`、`cycle: 2/8`、`current-milestone: M-02`、`milestones: 1/4`（`M-01` 已完成）、`next-step: M-02-S1`
- **结论摘要（上圈 c=2）**：`接受`（`REQ-04` 闭合、`M-01` 标记 `已完成`，进度 `8 -> 7`）
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待新工作者完成 `M-02-S1`（`REQ-06` + `REQ-05` 编译期部分）并提交检查点与「工作者提案」。

## 步 M-02-S1 · 工作者

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：完成 `M-02-S1`（`REQ-06` 全仓 B1 闭合与全渠道子串脱敏、`MigrationManifest` 非默认敏感度编码且 `Public` 零哈希漂移，及 `REQ-05` 编译期纯 `DataBased` 派生列 `@pii`/`@secret_pii` 无条件拒绝与 `CompileOptions::strict()`），提交代码检查点 `483b26062d7b076784f53edfd2b407d9cef687d8` 并写入「工作者提案」，`M-02` 保持 `开放`，交付验收者执行圈 `c=3` 复验。
- **上一轮预期核对**：由下一圈独立验收者核对。
- **本轮预期与预计投入**：交付验收者核验 `M-02-S1` 四项不变量、B1 人口清查与三目标受影响包门禁；预计验收者 5–8 分钟。
- **偏离说明**：无。
- **证据位置**：
  - 代码检查点提交：`483b26062d7b076784f53edfd2b407d9cef687d8`
  - 工作者提案：`docs/axiom-v21-engine-correctness-and-compliance/axiom-v21-engine-correctness-and-compliance-acceptance.md`
  - 先红后绿、B1 审计与门禁证据：`docs/axiom-v21-engine-correctness-and-compliance/evidence/cycle-3/`（`m02_s1_before_red.txt`、`m02_s1_b1_audit.txt`、`m02_s1_after_green_new_tests.txt`、`m02_s1_gates.txt`）
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 20 分钟
- **下一步**：交由主 agent 派发独立验收者执行圈 `c=3` 验收。

## 派发 · 主 agent（验收 c=3 / M-02-S1）

- **派发对象**：验收者（圈 `c=3`，核验 `M-02-S1` 检查点 `483b260`）
- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **派发状态**：`status: 实现中`、`cycle: 2/8` -> 待验收者推进至 `3/8`、`current-milestone: M-02`
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待独立验收者在干净克隆上完成 `c=3` 复验并给出结论。

## 圈 c=3 · 验收者（核验 M-02-S1 / 483b260）

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：`接受`（`M-02-S1` 产品代码全部四项不变量与 B1 闭合独立复验通过，`REQ-06` 闭合，`REQ-05` 编译期部分闭合；`progress: 11, 8, 7 -> 6`；`cycle: 2/8 -> 3/8`；`M-02` 保持 `开放`，`next-step` 推进至 `M-02-S2`。同时在干净克隆首跑 `--target js` 门禁时检出 `M-01-S1` 遗留并发测试竞态 `DEF-01`，按概念 8 不重开 `M-01`，已建缺陷卡并列为 `M-02-S2` / `M-02` 完成条件）。
- **上一轮预期核对**：
  1. 预期 1（`FieldSensitivity::SecretPii` 全仓 B1 闭合，全渠道含 `RuntimeError` / `_Outbox_.last_error` / `_ScheduledTrigger_.last_error` 子串拼接错误脱敏并纳入 PII 擦除目标，先红后绿）：**命中**（证据：独立 `rg` 普查零裸等漏判、`moon check --deny-warn` 三目标零警告、`evidence/cycle-3/m02_s1_before_red.txt`、`evidence/cycle-3/verifier_c3.txt` 独立负向变异控制 `MC2`/`MC3` 均精确失败，修复后 `native`/`js` 双目标全绿）。
  2. 预期 2（`Schema::compile` 无条件拒绝纯 `DataBased` 派生列 `@pii`/`@secret_pii`、允许 RSM/`ExternalProcess` 列，且 `CompileOptions::strict()` 拒绝未声明 `subject_kind` 实体而 `default()` 向后兼容，先红后绿）：**命中**（证据：`evidence/cycle-3/m02_s1_before_red.txt`、`evidence/cycle-3/verifier_c3.txt` `MC1` 致 `v21_secret_pii_and_compile_test.mbt` 2/4 失败，修复后 `core wasm-gc` 42/42 与 `native`/`js` 全绿）。
  3. 预期 3（`src/core` `wasm-gc` 与受影响子包双目标全绿，既有 `MigrationManifest` 哈希与 `AXIOM_Q06_SNAPSHOT` 零漂移）：**部分命中（`M-02-S1` 新增测试与哈希零漂移命中；干净克隆首跑 `--target js` 命中 `M-01-S1` 测试竞态 `DEF-01`）**（证据：`evidence/cycle-3/verifier_c3.txt`，`AXIOM_Q06_SNAPSHOT` `v1_model_hash=3341b4f1...`/`v2_model_hash=3979ad27...` 与基线一致、`MC4` 精确触发失败、`native` 309/309、`core wasm-gc` 42/42；`js` 首跑 `308/309` 失败于 `v21_row_lock_and_lock_records_test.mbt:418`，单测 3/3 与全量复跑 309/309 通过，证实并发测试裸 `sleep` 竞态并登记为 `DEF-01`）。
  4. 预计投入核对：工作者预计 12–18 分钟（实测约 20 分钟，略超）；验收者预计 5–8 分钟（实测约 18 分钟，因追加排查 `DEF-01`、二次跑通 JS 全量及 4 项负向变异控制超出预期）。
- **本轮预期与预计投入**：
  - 预期 1（c=4）：`Controller::erase_subject` 在 SQLite 与真实 PostgreSQL、双目标下通过先红后绿回归——多主体行 `Pseudonymize` 按 `(record_name, subject_key_path)` 隔离不误伤对手方列；RSM 与 `ExternalProcess` 管辖列可被 `Pseudonymize` 覆写；`ExternalBlobRef` 在提交后自动回收且钩子失败回滚时完好保留；既有 5 参数 `PiiErasureHook` 与新增 `on_erase_subject_with_context` 均工作且 `SubjectErasureReport` 字段零破坏。
  - 预期 2（c=4）：`DEF-01` 闭合（`v21_row_lock_and_lock_records_test.mbt` 与 `v21_outbox_concurrency_test.mbt` 改为确定性同步握手），完整 `bash scripts/ci.sh` 在干净克隆上退出 `0`。
  - 预期 3（c=4）：里程碑 `M-02` 全部验收命令与契约 `C-02` 通过，`M-02` 标为 `已完成`。
  - 预计投入：工作者 15–22 分钟，验收者 7–10 分钟（含干净克隆完整 `bash scripts/ci.sh`）。
- **偏离说明**：无。
- **缺陷检索行**：
  - `并发测试裸 sleep 同步竞态致负载下偶发误红 | REQ-03 / 概念 8（负载交错竞态属代码缺陷） | 异步竞态·src/runtime,src/async_computations | 高并发 JS 测试负载下裸 @async.sleep(40)/(30) 未等待持锁与释放握手 | DEF-01（新增，阻塞 M-02 完成，分配至 M-02-S2，不重开 M-01） | docs/axiom-v21-engine-correctness-and-compliance/evidence/cycle-3/verifier_c3.txt`
- **证据位置**：
  - 干净克隆复验与 4 项独立负向变异控制：`docs/axiom-v21-engine-correctness-and-compliance/evidence/cycle-3/verifier_c3.txt`
  - 验收记录、缺陷卡片 `DEF-01` 与下一步：`docs/axiom-v21-engine-correctness-and-compliance/axiom-v21-engine-correctness-and-compliance-acceptance.md`
  - 状态头更新：`docs/axiom-v21-engine-correctness-and-compliance/axiom-v21-engine-correctness-and-compliance.md`
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 18 分钟（含干净克隆三目标门禁首跑、JS 全量复跑、`DEF-01` 同类普查与 MC1–MC4 独立负向变异控制）
- **下一步**：由主 agent 派发新工作者执行 `M-02-S2`（实现 `REQ-05` 运行时部分并闭合 `DEF-01`，通过完整 `bash scripts/ci.sh` 后将 `M-02` 标为 `待审`）。

## 派发 · 主 agent（M-02-S2）

- **派发对象**：工作者（`M-02-S2`）
- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **派发状态**：`status: 实现中`、`cycle: 3/8`、`current-milestone: M-02`、`milestones: 1/4`、`next-step: M-02-S2`
- **结论摘要（上圈 c=3）**：`接受`（`REQ-06` 与 `REQ-05` 编译期部分闭合，进度 `7 -> 6`；并发测试定时竞态 `DEF-01` 分配至 `M-02-S2` 闭合）
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待新工作者完成 `M-02-S2`（`REQ-05` 运行时部分 + `DEF-01` 闭合），运行完整 `bash scripts/ci.sh` 并将 `M-02` 标为 `待审`。

## 步 M-02-S2 · 工作者

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：完成 `M-02-S2`（`REQ-05` 运行时部分与 `DEF-01` 并发测试确定性握手），代码检查点提交 `e142017` 通过完整 `bash scripts/ci.sh`（`wasm-gc` 42/42、`native` 508/508、`js` 507/507，零警告、零 `.mbti` 分叉、`AXIOM_Q06_SNAPSHOT` 哈希零漂移），将设计文档 `M-02` 标为 `待审` 并写入「工作者提案」，交付独立验收者执行圈 `c=4` 复验。
- **上一轮预期核对**：由下一圈独立验收者核对。
- **本轮预期与预计投入**：交付验收者复验 `M-02-S2`、`DEF-01` 闭合及 `M-02` 全量门禁；预计验收者 7–10 分钟。
- **偏离说明**：无。
- **证据位置**：
  - 代码检查点提交：`e142017`
  - 工作者提案：`docs/axiom-v21-engine-correctness-and-compliance/axiom-v21-engine-correctness-and-compliance-acceptance.md`
  - 先红后绿、`DEF-01` 5 轮双目标稳定性与完整门禁证据：`docs/axiom-v21-engine-correctness-and-compliance/evidence/cycle-4/`（`red_before_fix.txt`、`def01_stability.txt`、`ci_full.txt`）
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 20 分钟（含完整 `bash scripts/ci.sh` 2m22s）
- **下一步**：交由主 agent 派发独立验收者执行圈 `c=4` 验收。

## 派发 · 主 agent（验收 c=4 / M-02-S2 & M-02 待审）

- **派发对象**：验收者（圈 `c=4`，核验 `M-02-S2` 检查点 `e142017`、`DEF-01` 闭合及里程碑 `M-02` 全量门禁）
- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **派发状态**：`status: 实现中`、`cycle: 3/8` -> 待验收者推进至 `4/8`、`current-milestone: M-02`（`待审`）
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待独立验收者在干净克隆上执行 `c=4` 验收（含 `M-02` 完整门禁）。

## 圈 c=4 · 验收者（核验 M-02-S2 / e142017、DEF-01 闭合 & M-02 待审）

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：`接受`（`REQ-05` 运行时部分与 `DEF-01` 独立复验全部闭合，里程碑 `M-02` 标为 `已完成`，`milestones: 1/4 -> 2/4`，`current-milestone: M-02 -> M-03`，`progress: 11, 8, 7, 6 -> 5`，`cycle: 3/8 -> 4/8`，`next-step` 推进至 `M-03-S1`）。
- **上一轮预期核对**：
  1. 预期 1（`Controller::erase_subject` 在 SQLite 与真实 PostgreSQL、双目标下通过先红后绿回归：多主体行 `Pseudonymize` 仅覆写目标主体路径列不误伤对手方列；RSM 与 `ExternalProcess` 管辖列可被 `Pseudonymize` 覆写；`ExternalBlobRef` 提交后回收且钩子失败回滚完好保留；新旧 `PiiErasureHook` 均工作且 `SubjectErasureReport` 字段零破坏）：**命中**（证据：`evidence/cycle-4/red_before_fix.txt`、`evidence/cycle-4/verifier_c4.txt`，独立负向变异控制 `MC1` 致 4/8 失败、`MC2` 致 runtime 2/8 与 E2E 2/2 失败、`MC3a` 致 3/8 失败、`MC3b` 致 2/8 失败；`SubjectErasureReport` 相对 `95f3173` 零字段变更；修复后双库双目标全绿）。
  2. 预期 2（`DEF-01` 闭合：移除裸 `sleep` 竞速，全量 `bash scripts/ci.sh` 在干净克隆上退出 `0`）：**命中**（证据：`evidence/cycle-4/verifier_c4.txt`，干净克隆 `e142017` 上完整 `bash scripts/ci.sh` 首跑 2m27s 退出 `0`，`wasm-gc` 42/42、`native` 508/508、`js` 507/507；独立 `--target js` 连续 5 轮并发压测 5/5 全绿）。
  3. 预期 3（里程碑 `M-02` 全部验收命令与契约 `C-02` 通过，`M-02` 标为 `已完成`）：**命中**（证据：`evidence/cycle-4/verifier_c4.txt`，B1 人口全检零遗漏、`AXIOM_Q06_SNAPSHOT` 哈希零漂移、`M-02` 已更新为 `已完成`）。
  4. 预计投入核对：工作者预计 15–22 分钟（实测约 20 分钟，命中）；验收者预计 7–10 分钟（实测约 6 分钟，命中）。
- **本轮预期与预计投入**：
  - 预期 1（c=5）：`DataBased` 派生属性列带非空 `default_value` 新建宿主时在双库双目标下先红后绿正确初算，且 `Keyed GroupBy` `auto_create_host=true`（覆盖阿贝尔群与 `Min`/`Max`/`LatestBy`）在 SQLite 与真实 PostgreSQL（含 PG 双连接并发建同一分组宿主）下幂等收敛无冲突、无计数漂移，实证退休 `R-05`。
  - 预期 2（c=5）：`RecordStateMachine` 在已配置 `expected_version_path`/`expected_fence_path` 但事件缺失或为 `Null` 时 Fail-Closed 拒绝（`FailWithConflict` 抛 `VersionConflict`/`FenceLost`，`IgnoreStale` 跳过），且 `CompileOptions::strict()` / `enforce_explicit_rsm_cas_paths=true` 拒绝缺路径状态机而 `allow_implicit_cas_paths=true` 与 `default()` 均通过。
  - 预期 3（c=5）：`src/core` `wasm-gc` 与受影响子包（`core`/`runtime`/`computations`/`migration`/`src`）在 `native` 与 `js` 双目标零警告全绿，`native`/`js` `.mbti` 零分叉，既有 `MigrationManifest` 与 `AXIOM_Q06_SNAPSHOT` 哈希零漂移。
  - 预计投入：工作者 16–24 分钟，验收者 6–10 分钟。
- **偏离说明**：`M-02` 完成切换至 `M-03` 时沿用全任务统一连续进度量 `剩余未闭合编号要求数(down)`（11 -> 8 -> 7 -> 6 -> 5），故使用 `progress append 5` 保持序列连续而不切分口径（与 `c=2` 一致），仍完整满足进度量可见性与不跨口径比较的目的。
- **缺陷检索行**：
  - `并发测试裸 sleep 同步竞态致负载下偶发误红 | REQ-03 / 概念 8（负载交错竞态属代码缺陷） | 异步竞态·src/runtime,src/async_computations | 高并发 JS 测试负载下裸 @async.sleep(40)/(30) 未等待持锁与释放握手 | DEF-01（已关闭：已改为确定性持锁/释放握手，干净克隆完整 ci.sh 首跑全绿且 JS 5/5 稳定） | e142017 / docs/axiom-v21-engine-correctness-and-compliance/evidence/cycle-4/verifier_c4.txt`
- **证据位置**：
  - 干净克隆全量 CI、4 项独立负向变异控制与 `DEF-01` 5 轮 JS 稳定性复验：`docs/axiom-v21-engine-correctness-and-compliance/evidence/cycle-4/verifier_c4.txt`
  - 验收记录与下一步：`docs/axiom-v21-engine-correctness-and-compliance/axiom-v21-engine-correctness-and-compliance-acceptance.md`
  - 状态头与里程碑更新：`docs/axiom-v21-engine-correctness-and-compliance/axiom-v21-engine-correctness-and-compliance.md`
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 6 分钟（含干净克隆完整 `bash scripts/ci.sh` 2m27s、MC1–MC3b 负向变异控制与 5 轮 JS 并发稳定性复验）
- **下一步**：由主 agent 派发新工作者执行 `M-03-S1`（`REQ-07` + `REQ-08` + 退休 `R-05`）。

## 派发 · 主 agent（M-03-S1）

- **派发对象**：工作者（`M-03-S1`）
- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **派发状态**：`status: 实现中`、`cycle: 4/8`、`current-milestone: M-03`、`milestones: 2/4`（`M-02` 已完成）、`next-step: M-03-S1`
- **结论摘要（上圈 c=4）**：`接受`（`REQ-05` 运行时部分与 `DEF-01` 闭合，`M-02` 标记 `已完成`，进度 `6 -> 5`）
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待新工作者完成 `M-03-S1`（`REQ-07` + `REQ-08` + 退休 `R-05`）并提交检查点与「工作者提案」。

## 步 M-03-S1 · 工作者

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：完成 `M-03-S1`（`REQ-07`、`REQ-08` 与 `R-05` PG 双连接并发实证），提交代码检查点 `d27feef`（`M-03` 保持 `开放`），通过 `moon fmt --check`、native/js `.mbti` 零分叉校验、三目标 `moon check --deny-warn`、`src/core` `wasm-gc` 45/45 及受影响子包（`core`/`storage`/`runtime`/`computations`/`migration`/`src`）`native` 445/445 与 `js` 445/445 全绿（`AXIOM_Q06_SNAPSHOT` 哈希零漂移），并写入客观「工作者提案」交付独立验收者复验。
- **上一轮预期核对**：由下一圈独立验收者核对。
- **本轮预期与预计投入**：交付独立验收者执行圈 `c=5` 复验（含 `REQ-07`、`REQ-08` 与 `R-05` 退休判定）；预计验收者 6–10 分钟。
- **偏离说明**：无。
- **证据位置**：
  - 代码检查点提交：`d27feef`
  - 工作者提案：`docs/axiom-v21-engine-correctness-and-compliance/axiom-v21-engine-correctness-and-compliance-acceptance.md`
  - 红跑复现与多目标门禁输出：`docs/axiom-v21-engine-correctness-and-compliance/evidence/cycle-5/`（`red_repro.txt`、`m03_s1_gate.txt`）
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 22 分钟
- **下一步**：交由主 agent 派发独立验收者执行圈 `c=5` 验收。

## 派发 · 主 agent（验收 c=5 / M-03-S1）

- **派发对象**：验收者（圈 `c=5`，核验 `M-03-S1` 检查点 `d27feef` 及风险 `R-05` 退休）
- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **派发状态**：`status: 实现中`、`cycle: 4/8` -> 待验收者推进至 `5/8`、`current-milestone: M-03`
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待独立验收者在干净克隆上完成 `c=5` 复验并给出结论。

## 圈 c=5 · 验收者（核验 M-03-S1 / d27feef & 风险 R-05 退休）

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：`接受`（`REQ-07`、`REQ-08` 独立复验闭合，风险 `R-05` 实证退休，`risks: 3/5 -> 4/5`，`progress: 11, 8, 7, 6, 5 -> 3`，`cycle: 4/8 -> 5/8`，`M-03` 保持 `开放`，`next-step` 推进至 `M-03-S2`）。
- **上一轮预期核对**：
  1. 预期 1（`DataBased` 派生属性列带非空 `default_value` 新建宿主时在双库双目标先红后绿正确初算，且 `Keyed GroupBy` `auto_create_host=true` 覆盖阿贝尔群与 `Min`/`Max`/`LatestBy` 在 SQLite 与真实 PostgreSQL 含双连接并发下幂等收敛无冲突、无计数漂移，实证退休 `R-05`）：**命中**（证据：`evidence/cycle-5/red_repro.txt`、`evidence/cycle-5/verifier_c5.txt`，干净克隆三目标门禁全绿，MC1/MC2 精确捕获回归，真实 PG 双连接池并发测试在 `native` 3/3 + `js` 3/3 连续复跑 6/6 全绿）。
  2. 预期 2（`RecordStateMachine` 已配置 `expected_version_path`/`expected_fence_path` 但事件缺失或为 `Null` 时 Fail-Closed 拒绝，`CompileOptions::strict()` / `enforce_explicit_rsm_cas_paths=true` 拒绝缺路径状态机而 `allow_implicit_cas_paths=true` 与 `default()` 均通过）：**命中**（证据：`evidence/cycle-5/red_repro.txt`、`evidence/cycle-5/verifier_c5.txt`，MC3/MC4 精确捕获回归，既有 RSM 并发测试与 fuzz 参考预言机对齐 Fail-Closed 语义且全绿）。
  3. 预期 3（`src/core` `wasm-gc` 与受影响子包在 `native` 与 `js` 双目标零警告全绿，`native`/`js` `.mbti` 零分叉，既有 `MigrationManifest` 与 `AXIOM_Q06_SNAPSHOT` 哈希零漂移）：**命中**（证据：`evidence/cycle-5/verifier_c5.txt`，`src/core` `wasm-gc` 45/45、`native` 445/445、`js` 445/445、`.mbti` 零分叉、`AXIOM_Q06_SNAPSHOT` `v1_model_hash=3341b4f1...`/`v2_model_hash=3979ad27...` 零漂移）。
  4. 预计投入核对：工作者预计 16–24 分钟（实测约 22 分钟，命中）；验收者预计 6–10 分钟（实测约 8 分钟，命中）。
- **本轮预期与预计投入**：
  - 预期 1（c=6）：`derived_fields` 编译期缓存（45+ 实体多模块基准单次毫秒级且显著消除 $O(N^2)$）、`create_facts_batch`（250+ 行单事务毫秒级且完整触发 IVM 与提交前钩子）及等价 `CustomPropertyTypeDesc` 幂等合并/冲突拒绝在三目标与双库下全部通过。
  - 预期 2（c=6）：B2 人口全路径普查确认 `src/storage/` 零绕过解码路径且 SQLite vs PostgreSQL `Bool`/`Decimal`/`Float` 全路径差分一致；`IndexSpec.skip_if_unsupported` 与 `ignore_unsupported_index_methods` 在 SQLite 上安全跳过 `Hnsw`/`Gin` 且默认关闭时既有严格负控 100% 原样通过，既有 `MigrationManifest` 与 `AXIOM_Q06_SNAPSHOT` 哈希零漂移（实证退休 `R-04`）。
  - 预期 3（c=6）：完整 `bash scripts/ci.sh` 在干净克隆上退出 `0`，里程碑 `M-03` 全部完成条件达成并可标为 `已完成`。
  - 预计投入：工作者 20–28 分钟，验收者 7–10 分钟。
- **偏离说明**：无（另将 3 个新增测试文件注释/标题中含内部轮次/风险编号的术语整洁项纳入 `M-03-S2` 顺手清理，非阻塞缺陷）。
- **缺陷检索行**：无（本圈 0 实现缺陷、0 验证缺口）。
- **证据位置**：
  - 干净克隆三目标门禁、MC1–MC4 负向变异控制与 `R-05` 6 轮并发稳定性复验：`docs/axiom-v21-engine-correctness-and-compliance/evidence/cycle-5/verifier_c5.txt`
  - 验收记录与下一步：`docs/axiom-v21-engine-correctness-and-compliance/axiom-v21-engine-correctness-and-compliance-acceptance.md`
  - 状态头与风险 `R-05` 退休更新：`docs/axiom-v21-engine-correctness-and-compliance/axiom-v21-engine-correctness-and-compliance.md`
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 8 分钟（含干净克隆三目标门禁 2m20s、MC1–MC4 负向变异控制 35s、6 轮 PG 并发稳定性复跑 17s 与对抗代码审查）
- **下一步**：由主 agent 派发新工作者执行 `M-03-S2`（实现 `REQ-09`、实证退休 `R-04`、运行完整 `bash scripts/ci.sh` 并将 `M-03` 标为 `待审`）。

## 派发 · 主 agent（M-03-S2）

- **派发对象**：工作者（`M-03-S2`）
- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **派发状态**：`status: 实现中`、`cycle: 5/8`、`current-milestone: M-03`、`milestones: 2/4`、`risks: 4/5`（`R-05` 已退休）、`next-step: M-03-S2`
- **结论摘要（上圈 c=5）**：`接受`（`REQ-07`、`REQ-08` 闭合，`R-05` 退休，进度 `5 -> 3`）
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待新工作者完成 `M-03-S2`（`REQ-09` + 实证退休 `R-04` + 清理 3 处测试注释内部代号 + 完整 `bash scripts/ci.sh`），并将 `M-03` 标为 `待审`。


## 步 M-03-S2 · 工作者

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：完成 `M-03-S2`（`REQ-09` 全部 5 项、3 处测试文件内部代号术语清理与风险 `R-04` 最终零漂移验证），提交代码检查点 `940b01d` 并通过完整 `bash scripts/ci.sh`（`wasm-gc` 48/48、`native` 530/530、`js` 529/529，零警告零 `.mbti` 分叉，`AXIOM_Q06_SNAPSHOT` 哈希零漂移），将设计文档 `M-03` 标为 `待审` 并写入「工作者提案」，交付独立验收者执行圈 `c=6` 复验。
- **上一轮预期核对**：由下一圈独立验收者核对。
- **本轮预期与预计投入**：交付验收者核验 `M-03-S2`、风险 `R-04` 退休与整个 `M-03` 里程碑（含干净克隆完整 `bash scripts/ci.sh`）；预计验收者 7–10 分钟。
- **偏离说明**：无（在 `create_facts_batch` 260 行基准中同步定位并消除了 `Scheduler` `record_created` 的 $O(N^2)$ `list.contains` 与 `Count`/`Summation` 批次逐行 SQL 放大，通过 `ComputationHandle::compute_batch_incremental` 可选默认方法 `= _` 使单事务 260 行批次写入在 SQLite 降至 2–3ms、PostgreSQL 降至 6–8ms，完全符合 `REQ-09` 毫秒级目标）。
- **证据位置**：
  - 代码检查点提交：`940b01d`
  - 工作者提案：`docs/axiom-v21-engine-correctness-and-compliance/axiom-v21-engine-correctness-and-compliance-acceptance.md`
  - 基准、B2 普查与全量门禁输出：`docs/axiom-v21-engine-correctness-and-compliance/evidence/cycle-6/`（`baseline_red_and_perf.txt`、`after_derived_fields_cache_perf.txt`、`batch_260_perf.txt`、`b2_decode_audit.txt`、`full_ci.txt`）
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 45 分钟（含缓存前/后 48 实体基准、260 行批次 IVM 合并与完整 `bash scripts/ci.sh` 2m37s）
- **下一步**：交由主 agent 派发独立验收者执行圈 `c=6` 验收（核验 `M-03-S2` 与 `M-03` 整碑）。

## 派发 · 主 agent（验收 c=6 / M-03-S2 & M-03 待审）

- **派发对象**：验收者（圈 `c=6`，核验 `M-03-S2` 检查点 `940b01d`、风险 `R-04` 退休及里程碑 `M-03` 全量门禁）
- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **派发状态**：`status: 实现中`、`cycle: 5/8` -> 待验收者推进至 `6/8`、`current-milestone: M-03`（`待审`）
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待独立验收者在干净克隆上执行 `c=6` 验收（含 `M-03` 完整门禁）。


## 圈 c=6 · 验收者（核验 M-03-S2 / 940b01d、风险 R-04 退休 & M-03 待审）

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：`接受`（`REQ-09` 独立复验闭合，风险 `R-04` 实证退休 `risks: 4/5 -> 5/5`，里程碑 `M-03` 标为 `已完成` `milestones: 2/4 -> 3/4`，`current-milestone: M-03 -> M-04`，`progress: 11, 8, 7, 6, 5, 3 -> 2`，`cycle: 5/8 -> 6/8`，`next-step` 推进至 `M-04-S1`）。
- **上一轮预期核对**：
  1. 预期 1（`derived_fields` 编译期缓存 45+ 实体多模块基准单次毫秒级且显著消除 $O(N^2)$、`create_facts_batch` 250+ 行单事务毫秒级且完整触发 IVM 与提交前钩子、等价 `CustomPropertyTypeDesc` 幂等合并/冲突拒绝在三目标与双库下全部通过）：**命中**（证据：`evidence/cycle-6/baseline_red_and_perf.txt`、`evidence/cycle-6/verifier_c6.txt`——干净克隆 `PERF_DERIVED_FIELDS_48_ENTITIES` `native` `203ms / avg 20ms` vs 基线 `650ms / 65ms`、`js` `139ms / avg 13ms` vs 基线 `494ms / 49ms`；`PERF_CREATE_FACTS_BATCH_260` `native` SQLite `2ms vs 26ms` / PG `28ms vs 3676ms`（独立单跑 `5ms vs 267ms`）、`js` SQLite `4ms vs 61ms` / PG `19ms vs 4506ms`；独立负向变异控制 `MC1` 捕获 `CustomPropertyTypeDesc` 合并、`MC5` 捕获 `create_facts_batch` Phase 1 + `before_commit` 钩子）。
  2. 预期 2（B2 人口全路径普查确认 `src/storage/` 零绕过解码路径且 SQLite vs PostgreSQL `Bool`/`Decimal`/`Float` 全路径差分一致；`IndexSpec.skip_if_unsupported` 与 `ignore_unsupported_index_methods` 在 SQLite 上安全跳过 `Hnsw`/`Gin` 且默认关闭时既有严格负控 100% 原样通过，既有 `MigrationManifest` 与 `AXIOM_Q06_SNAPSHOT` 哈希零漂移，实证退休 `R-04`）：**命中**（证据：独立 `rg` 普查 `src/storage/` 全部实体/关系/`AggregateRow`/`RETURNING`/水合路径零绕过；`MC2` 捕获 `Bool` 归一、`MC3` 捕获索引降级跳过、`MC4` 捕获 `skip_if_unsupported` 默认省略哈希防漂移；`AXIOM_Q06_SNAPSHOT` 4 组快照 `v1_model_hash=3341b4f1603726b0f30e4f005e3418138f75c0f9b0baf4f432bfd50896feea2f` / `v2_model_hash=3979ad27ff7e6dbc9194379f349431b96a15c8905c80bce41cfc1f801410c92d` 与基线完全一致，`R-04` 正式退休）。
  3. 预期 3（完整 `bash scripts/ci.sh` 在干净克隆上退出 `0`，里程碑 `M-03` 全部完成条件达成并可标为 `已完成`）：**命中**（证据：`evidence/cycle-6/verifier_c6.txt`，干净克隆 `940b01d` 完整 `bash scripts/ci.sh` 2m31s 退出 `0`，`wasm-gc` `48/48`、`native` `530/530`、`js` `529/529`，零警告零 `.mbti` 分叉；`M-03-S1` 3 处测试内部代号注释已清理干净）。
  4. 预计投入核对：工作者预计 20–28 分钟（实测约 45 分钟，因追加批次 IVM 合并优化超出预期）；验收者预计 7–10 分钟（实测约 9 分钟，命中）。
- **本轮预期与预计投入**：
  - 预期 1（c=7）：B3 全仓 `95f3173..HEAD` 新增公共符号在 `src/facade.mbt` 零遗漏重导出且 `src/facade_test.mbt` 通过，`moon fmt --check` 与 `moon info` native/js `.mbti` 零分叉。
  - 预期 2（c=7）：合并最新 `origin/axiom-v2-1` 后完整 `bash scripts/ci.sh` 通过，PR 经 `gh pr create --base axiom-v2-1 --fill` 与 `gh pr merge --merge` 合入 `origin/axiom-v2-1`（`main` 未被触碰）。
  - 预期 3（c=7）：独立验收者在 `origin/axiom-v2-1` 干净克隆上运行完整 `bash scripts/ci.sh` 退出 `0`，核心目标 1、2、3 与全部 `REQ-01..REQ-11` 闭合，任务判定 `已完成`。
  - 预计投入：工作者 10–16 分钟，验收者 7–10 分钟。
- **偏离说明**：`M-03` 完成切换至 `M-04` 时沿用全任务统一连续进度量 `剩余未闭合编号要求数(down)`（11 -> 8 -> 7 -> 6 -> 5 -> 3 -> 2），故使用 `progress append 2` 保持序列连续而不切分口径（与 `c=2`/`c=4` 一致），仍完整满足进度量可见性与不跨口径比较的目的。
- **缺陷检索行**：无（本圈 0 实现缺陷、0 验证缺口）。
- **证据位置**：
  - 干净克隆全量 `bash scripts/ci.sh` 与 MC1–MC5 独立负向变异控制：`docs/axiom-v21-engine-correctness-and-compliance/evidence/cycle-6/verifier_c6.txt`
  - 验收记录与下一步：`docs/axiom-v21-engine-correctness-and-compliance/axiom-v21-engine-correctness-and-compliance-acceptance.md`
  - 状态头、里程碑 `M-03` 完成与风险 `R-04` 退休更新：`docs/axiom-v21-engine-correctness-and-compliance/axiom-v21-engine-correctness-and-compliance.md`
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 9 分钟（含干净克隆完整 `bash scripts/ci.sh` 2m31s、B2 全路径独立审计与 MC1–MC5 负向变异控制）
- **下一步**：由主 agent 派发新工作者执行 `M-04-S1`（B3 `@axiom` 门面全量核对与覆盖、合并最新 `origin/axiom-v2-1`、全量 CI 通过并经 PR 合入 `origin/axiom-v2-1`，将 `M-04` 标为 `待审`）。

## 派发 · 主 agent（M-04-S1）

- **派发对象**：工作者（`M-04-S1`）
- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **派发状态**：`status: 实现中`、`cycle: 6/8`、`current-milestone: M-04`、`milestones: 3/4`（`M-03` 已完成）、`risks: 5/5`（全部风险已退休）、`next-step: M-04-S1`
- **结论摘要（上圈 c=6）**：`接受`（`REQ-09` 闭合、`R-04` 退休、`M-03` 标记 `已完成`，进度 `3 -> 2`）
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待新工作者完成 `M-04-S1`（B3 `@axiom` 门面全量核对、`REQ-10` 架构红线核验、合并最新 `origin/axiom-v2-1`、`bash scripts/ci.sh` 全绿并经 `--base axiom-v2-1` PR 合入 `origin/axiom-v2-1`），标 `M-04` 为 `待审`。

## 步 M-04-S1 · 工作者

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：完成 `M-04-S1`（`REQ-10` B3 全仓 `@axiom` 门面重导出核对与 `ManagedRuntime`/`facade_test.mbt` 补齐、架构红线与测试标题术语清理；`REQ-11` 合并 `origin/axiom-v2-1`、完整 `bash scripts/ci.sh` 退出 `0` 并经 PR `#8` 合入 `origin/axiom-v2-1` 提交 `993ce79`），将设计文档 `M-04` 标为 `待审` 并写入「工作者提案」，交付独立验收者在 `origin/axiom-v2-1` 干净克隆上执行圈 `c=7` 终验。
- **上一轮预期核对**：由下一圈独立验收者核对。
- **本轮预期与预计投入**：交付验收者在 `origin/axiom-v2-1` 干净克隆上复验完整 `bash scripts/ci.sh`、B3 门面与 PR `#8` 合并记录；预计验收者 7–10 分钟。
- **偏离说明**：无。
- **证据位置**：
  - 代码检查点提交：`c9af74d339e38550782c3e31403f2d18b2b71a4e`
  - PR 与合并提交：`#8`（`baseRefName = axiom-v2-1`，`mergeCommit = 993ce79eb949acb5cbb22a3a80d6a76a814d75f6`）
  - 工作者提案：`docs/axiom-v21-engine-correctness-and-compliance/axiom-v21-engine-correctness-and-compliance-acceptance.md`
  - 审计、全量 CI 与合并证据：`docs/axiom-v21-engine-correctness-and-compliance/evidence/cycle-7/`（`b3_facade_and_hygiene_audit.txt`、`ci_full.txt`、`pr_merge_verification.txt`）
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 13 分钟（含完整 `bash scripts/ci.sh` 2m11s 与 PR 合并验证）
- **下一步**：交由主 agent 派发独立验收者在 `origin/axiom-v2-1` 干净克隆上执行圈 `c=7` 终验。

## 派发 · 主 agent（终验 c=7 / M-04-S1 & M-04 待审）

- **派发对象**：验收者（圈 `c=7`，在 `origin/axiom-v2-1` 干净克隆上核验 `M-04` 与全任务终验）
- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **派发状态**：`status: 实现中`、`cycle: 6/8` -> 待验收者推进至 `7/8`、`current-milestone: M-04`（`待审`）、`risks: 5/5`
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待独立验收者在 `origin/axiom-v2-1` 干净克隆上完成终验并给出最终结论。

## 圈 c=7 · 验收者（终验 M-04-S1 / c9af74d、PR #8 合入 origin/axiom-v2-1 993ce79 & 全任务终验）

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：`已完成`（`REQ-10` 与 `REQ-11` 独立复验闭合，里程碑 `M-04` 标为 `已完成` `milestones: 3/4 -> 4/4`，全部风险 `5/5` 已退休，`progress: 11, 8, 7, 6, 5, 3, 2 -> 0`，`cycle: 6/8 -> 7/8`，`status: 实现中 -> 已完成`）。
- **上一轮预期核对**：
  1. 预期 1（B3 全仓 `95f3173..HEAD` 新增公共符号在 `src/facade.mbt` 零遗漏重导出且 `src/facade_test.mbt` 通过，`moon fmt --check` 与 `moon info` native/js `.mbti` 零分叉）：**命中**（证据：`evidence/cycle-7/verifier_c7.txt`，独立逐包比对 7 子包 + 根包 `.mbti` diff 确认缺失重导出 `0`，架构红线与术语/测试卫生零违规，干净克隆 CI `[1/6]`/`[2/6]`/`[3/6]` 零漂移零分叉通过）。
  2. 预期 2（目标 PR 已成功合入 `origin/axiom-v2-1`，`gh pr view` 确认 `baseRefName == "axiom-v2-1"` 且 `state == "MERGED"`，`main` 未被触碰）：**命中**（证据：`evidence/cycle-7/verifier_c7.txt`，PR `#8` `baseRefName="axiom-v2-1"`、`state="MERGED"`、`mergeCommit=993ce79eb949acb5cbb22a3a80d6a76a814d75f6`，`git merge-base --is-ancestor c9af74d origin/axiom-v2-1` 退出 `0`，`origin/axiom-v2-1..HEAD` 仅含 `docs/axiom-v21-engine-correctness-and-compliance/` 流程文件，`origin/main` 维持 `4328fb17a0809d58a42fa670c565a3cbc33bb95d` 未触碰）。
  3. 预期 3（独立验收者在 `origin/axiom-v2-1` 干净克隆上运行完整 `bash scripts/ci.sh` 退出 `0`，核心目标 1、2、3 与全部 `REQ-01..REQ-11` 闭合，任务可判定 `已完成`）：**命中**（证据：`evidence/cycle-7/verifier_c7.txt`，干净克隆 `/tmp/axiom-accept-axiom-v21-engine-correctness-and-compliance-c7`（验后已清理）完整 `bash scripts/ci.sh` 2m28s 退出 `0`，`wasm-gc` `48/48`、`native` `531/531`、`js` `530/530`，性能基准、`AXIOM_V2_PERCEUS` 与 `AXIOM_Q06_SNAPSHOT` 全绿无漂移）。
  4. 预计投入核对：工作者预计 10–16 分钟（实测约 13 分钟，命中）；验收者预计 7–10 分钟（实测约 6 分钟，命中）。
- **本轮预期与预计投入**：无（任务终验完成，交由主 agent 写终态总结、合入记录提交至 `origin/axiom-v2-1`、向用户报告并执行队列接力）。
- **偏离说明**：无。
- **缺陷检索行**：无（本圈 0 实现缺陷、0 验证缺口；全任务累计 1 项并发测试竞态 `DEF-01` 已于 `c=4` 闭合）。
- **证据位置**：
  - `origin/axiom-v2-1` 干净克隆全量 CI、B3 门面、架构红线与 PR `#8` 合并终验记录：`docs/axiom-v21-engine-correctness-and-compliance/evidence/cycle-7/verifier_c7.txt`
  - 最终验收记录：`docs/axiom-v21-engine-correctness-and-compliance/axiom-v21-engine-correctness-and-compliance-acceptance.md`
  - 终态状态头与里程碑 `4/4` 更新：`docs/axiom-v21-engine-correctness-and-compliance/axiom-v21-engine-correctness-and-compliance.md`
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 6 分钟（含 `origin/axiom-v2-1` 干净克隆完整 `bash scripts/ci.sh` 2m28s、B3 逐包 `.mbti` 核对、架构红线终检与清理）
- **下一步**：交由主 agent 按终态流程补充总结、推送终态记录提交至 `origin/axiom-v2-1`、向用户报告并执行队列接力。

## 终态总结 · 主 agent

- **终止状态与原因**：`已完成` — 全部核心目标（核心目标 1、2、3）、全部编号要求（`REQ-01..REQ-11`）、全部风险（`R-01..R-05`）与全部里程碑（`M-01..M-04`）均已交付并通过 PR `#8` 合入 `origin/axiom-v2-1`（`993ce79`），独立验收者在 `origin/axiom-v2-1` 干净克隆上终验全绿（`bash scripts/ci.sh` 退出码 `0`：`wasm-gc` `48/48`、`native` `531/531`、`js` `530/530`）。
- **立项轮数、圈数与各里程碑最终状态**：
  - 立项轮数：`design-round: 1/3`（`d=0` 检出 `B-01..B-03` 修订后 `d=1` 一次通过）。
  - 执行圈数：`cycle: 7/8`（预计 `C=8`，实际 `7` 圈完成，零返工圈）。
  - 里程碑最终状态：`M-01` `已完成`（`c=2`）、`M-02` `已完成`（`c=4`）、`M-03` `已完成`（`c=6`）、`M-04` `已完成`（`c=7`）。
- **预期核对命中情况**：
  - 立项修订预期：`1/1` 命中。
  - 实现与验收预期：`c=1..c=7` 共 7 圈 21 条可二元判定预期全部命中（21/21 命中，0 未命中）。
- **评审账本统计**：
  - 阻塞问题：`3`（`B-01`、`B-02`、`B-03`，均于 `d=1` 实质修订并关闭）
  - 注意事项：`4`（`N-01..N-04`）
  - 驳回：`0`
  - 转换为风险：`0`
  - 范围外发现：`0`
- **再入次数与原因**：`reentries: 0`（无运行期再设计或复评）。
- **实现缺陷、验证缺口与结构性修改**：
  - 实现缺陷：`0`（7 步实现均首验通过）。
  - 验证缺口：`1`（`DEF-01`：逃逸类别 `A 验证体系缺陷`，机制·模块 `异步竞态 · src/runtime & src/async_computations 并发测试` — `v21_row_lock_and_lock_records_test.mbt` 与 `v21_outbox_concurrency_test.mbt` 存在裸 `@async.sleep` 同步竞态；已于 `M-02-S2` 结构性替换为确定性持锁/释放握手，经 `native` + `js` 10/10 轮及干净克隆 `js` 5/5 轮压测全绿关闭）。
- **进度量完整序列**：`剩余未闭合编号要求数(down): 11, 8, 7, 6, 5, 3, 2, 0`。
- **主干既有缺陷及登记**：无（基线 `95f31731861e8ecafcb2cc8873753e72a65f6ad7` 全绿 478/478；终态 531 native / 530 js / 48 wasm-gc 全绿，既有测试零删减）。
- **对编号要求的取舍**：无任何放宽或删减；`REQ-01..REQ-11` 100% 按原契约闭合（证据：`evidence/cycle-1..7/verifier_c*.txt`）。
- **各角色用量合计与实测单位成本（供下游 `Q-02`/`Q-03` 估算引用）**：
  - Token/费用报告：执行环境未报告 token 数；外部付费 `USD 0`（硬预算 `USD 0`）。
  - 立项独立评审：2 次，每次约 4–6 分钟。
  - 工作者实测单位成本（7 步）：`M-01-S1` 19m、`M-01-S2` 16m、`M-02-S1` 20m、`M-02-S2` 20m、`M-03-S1` 22m、`M-03-S2` 45m、`M-04-S1` 13m — **平均约 22 分钟/步，中位约 20 分钟/步**。
  - 验收者实测单位成本（7 圈，均在干净克隆上含多目标测试与独立负向变异控制）：`c=1` ~8m、`c=2` ~8m、`c=3` ~18m、`c=4` ~8m、`c=5` ~10m、`c=6` ~15m、`c=7` ~11m — **平均约 11 分钟/圈，中位约 10 分钟/圈**。
  - 复评次数与圈数之比：`0 / 7 = 0.00`。
- **人工介入次数**：`1` 次（`M-01-S2` 期间因服务重启触发主会话恢复，用户输入 `continue` 后自动续跑至终态；零设计或技术决策介入）。
- **对协议的改进建议**：
  1. 在 `task-template.md` 提醒测试文件注释/标题术语检查可在每步工作者自查阶段即用 `rg` 扫描（本任务 `c=5` 与 `M-04-S1` 两次顺手清理测试标题中的 `M-03-S1`/`REQ-05` 代号，证据：`evidence/cycle-5/verifier_c5.txt`、`evidence/cycle-7/b3_facade_and_hygiene_audit.txt`）。
  2. 对并发测试明确禁止裸 `sleep` 时序假设、优先采用确定性通道/锁握手，可写入项目测试惯例避免负载偶发抖动（证据：`DEF-01`、`evidence/cycle-3/verifier_c3.txt`）。
  3. 终态验收者在干净克隆复验前可自动校验 `evidence/` 目录下无被 `.gitignore` 忽略的 `*.log` 文件名，防止证据漏追踪（证据：commit `ce67f37`）。
