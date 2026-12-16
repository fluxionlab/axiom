# 验收记录：Axiom v2.1 声明式准入、Mealy 状态机代数闭合与托管运行时（Q-02）

## 未闭合缺陷

- **当前里程碑（`M-03`）未闭合阻塞缺陷数：`0`**。
- Cycle 6 独立局部续验 `M-02-S2` 与里程碑 `M-02`（`待审`）（代码检查点 `fba595009d9fc3dd140001a252317460bbdee3c3`）结论为 **`接受`**：
  - `DEF-03`（Case A/B/C/D 跨 `MergedEntity` 双向 Theorem 1 展开与 Case E 具体成员 RSM `version_property` 守卫列对称性）已**闭合**（独立干净克隆全量 `bash scripts/ci.sh` 退出 `0`、`wasm-gc 56/56`、`native 562/562`、`js 561/561`、`AXIOM_Q06_SNAPSHOT` 三项哈希零漂移；独立负向变异 M1–M4 4/4 精准击杀；独立对抗探针 P1 [P1a/P1b/P1c/P1e] 在 `native`/`js` 全绿；详见 `evidence/cycle-6/verifier_c6_report.txt`）。
  - 里程碑 `M-02`（`REQ-04`、`REQ-05`、`REQ-06`、契约 `C-02`、`R-03`）已标为 **`已完成`**（`milestones: 1/4 -> 2/4`）；进度量更新为 `剩余未闭合编号要求数(down): 12, 10, 9, 9, 7, 7, 6`；`current-milestone` 推进至 `M-03`；`cycle` 推进至 `6/8`；`next-step` 推进至 `M-03-S1`。
- `M-02` 历史缺陷卡片（`DEF-01`、`DEF-02`、`DEF-03`）均已闭合（保留记录见 `retro.md` 与 `evidence/cycle-4..6/`）。

## 根因与范围

- 基线提交：`d7c99f55754c75939ce1340fa59e6b94f6423883`（`bash scripts/ci.sh` 全绿：`wasm-gc 48/48`、`native 531/531`、`js 530/530`）。
- 已完成里程碑：
  - `M-01`（`已完成`，`REQ-01..REQ-03`、`C-01`，`evidence/cycle-1/verifier_c1_report.txt`、`evidence/cycle-2/verifier_c2_report.txt`）；
  - `M-02`（`已完成`，`REQ-04..REQ-06`、`C-02`、`R-03` 已退休，`evidence/cycle-4/verifier_c4_report.txt`、`evidence/cycle-5/verifier_c5_report.txt`、`evidence/cycle-6/verifier_c6_report.txt`）。
- 当前里程碑：`M-03`（`开放`，覆盖 `REQ-07..REQ-10`、契约 `C-03`、待退休风险 `R-04`、`R-05`、`R-06`）。
- Cycle 6 未发现新的范围内或范围外缺陷。

## 下一步要达成的结果

- **目标步**：`M-03-S1`（实现并验证 `REQ-07` 与 `REQ-08`，退休风险 `R-05` 并完成 `R-04` 中 `PostCommitContext` 零环原生压测；本步不触碰 `REQ-09`/`REQ-10`/`M-03-S2`，暂不将 `M-03` 标为 `待审`）。
- **必须成立的不变量、输入范围与完成条件**：
  1. **Perceus 零环 `PostCommitContext` 调用栈临时借用（`REQ-07` / `D-07` / `R-04` 阶段 1）**：
     - `PostCommitContext` 暴露 `dispatch(...)`、`dispatch_event_source(...)` 与 `erase_subject(...)`，通过调用栈临时借用执行，回调闭包零捕获 `Controller`/`ManagedRuntime`，并具备防自循环递归深度上限（16 层）；
     - 严守架构红线：绝不在 `ConditionCheckContext`、`ActionWriteContext` 或 `AfterDispatchContext` 开放 `NestedDispatch`；
     - 在 `src/perceus_stress_test.mbt` 增补高频 `PostCommitContext` 派发与擦除场景，在原生 `--target native` 上实测验证 200 轮与 600 轮下无引用计数环与 RSS 线性泄漏。
  2. **同事务尾阶段自动 `erase_subject` 与严格提交后外部 Blob 回收（`REQ-07` / `D-07`）**：
     - 支持声明式 `@core.Interaction.auto_erase_subject : AutoEraseSubjectSpec?`（默认 `None`，`MigrationManifest` 省略默认 `None` 保持 `AXIOM_Q06_SNAPSHOT` 哈希零漂移、非默认配置改变哈希）与命令式 `ActionWriteContext::schedule_erase_subject(...)`；
     - 同事务原子性：业务写入与主体擦除（含 `PiiErasureHook`）在同一 SQL 事务内共同提交或共同回滚（任何一步报错均原子回滚）；
     - 幂等/事件/钩子边界：嵌入 `dispatch` 尾阶段擦除时，必须保全本在途交互自身的 `_InteractionEvent_`（`capture_result_ids` 与返回 `event_id` 完整）和 `_DispatchIdempotency_` 行（确保落盘成功且后续重放返回 `Replayed`），并将擦除产生的级联变更事件并入本交互单次 `before_commit` 调用（绝不重复触发 `before_commit`）；
     - 外部 Blob 回收边界：`ExternalBlobStore::delete` 必须严格在最外层事务成功 `COMMIT` 后执行——独立 `Controller::dispatch` 重试或回滚零误删 Blob，`BusinessTransactionScope` 中 `SAVEPOINT` 回滚、`Continue` 软失败或外层回滚均零误删 Blob，仅外层成功提交后统一回收。
  3. **`InteractionVisibility::Internal` 全仓 B2 闭合与 Fail-Closed 保护（`REQ-08` / `D-08`）**：
     - `@core.InteractionVisibility` 新增 `Internal`（含便捷构造器），在 `src/core`、`src/runtime`、`src/migration`、`src/async_computations`、`src/facade.mbt` 全仓穷尽闭合（三目标 `--deny-warn` 零警告，`MigrationManifest` 编码 `"Internal"`）；
     - 编译期 Theorem 3 对 `Internal` 交互不强制外部 `conditions`（但允许可选附加）；
     - 运行时普通外部 `dispatch` 调用 `Internal` 交互一律 Fail-Closed 抛出 `RuntimeError::AdmissionDenied`（携带 `code=Some("INTERNAL_INTERACTION_FORBIDDEN")`、`status_hint=Some(403)`）；仅携带 `InternalDispatchCredential`（如 `dispatch_internal` 或 `_ScheduledTrigger_` 自动凭证）时放行；同时验证可选条件失败时仍正常拒绝。
  4. **`_ScheduledTrigger_` 显式延期重排双路径短路（`REQ-08` / `D-08` / 退休 `R-05`）**：
     - 导出跨包延期信号载体（`scheduled_trigger_defer_due_at_key`、`extract_deferred_trigger_due_at_ms` 与 `ActionWriteContext::defer_scheduled_trigger(next_due_at_ms)`，拒绝 `<= 0L`）；
     - 路径 A（`target_interaction` 调用 `defer_scheduled_trigger(next_due_at_ms)`）与路径 B（`target_interaction` 直接更新宿主 `due_at_property` 至未来 `new_due > effective_now`）在 `target_interaction` 返回后均立即短路，跳过 `save_trigger_dispatch_progress`、`target_event_source` 与 `on_due_patches`，重置 `attempts = 0`、`status = Pending` 并返回 `DrainTriggerOutcome::Rescheduled(..., next_due_at_ms~)`；
     - 在 SQLite 与真实 PostgreSQL（`127.0.0.1:55439`）、`native` 与 `js` 上实证：连续 `max_retries + 5` 次延期（覆盖纯 `target_interaction` 与组合 `target_event_source + on_due_patches` 场景）`attempts` 恒为 `0`、永不进入 `DeadLetter`、中间延期轮次零触发 `target_event_source`/`on_due_patches`，并在最终到期时正常 `Fired`（且既有 `recurring_reminder` / 纯 `on_due_patches` 周期任务零回归）。
  5. **门面同步、验证与检查点**：
     - 全部新增公共类型、Trait 与函数在 `src/facade.mbt` 同步重导出，执行 `moon info && moon fmt` 验证 `native`/`js` `.mbti` 零漂移零分叉；
     - 覆盖 `REQ-07`、`REQ-08` 全部正负控的先红后绿回归测试在 SQLite + PostgreSQL、`native` + `js` 与 `src/core` `wasm-gc` 全绿，验证 `AXIOM_Q06_SNAPSHOT` 三项哈希零漂移与专业术语规范；
     - 提交干净检查点并推送至 `origin axiom-v21-mealy-algebra-and-managed-runtime`，在验收记录末尾写入客观「工作者提案」与 `evidence/cycle-7/` 证据。
- **下一圈（Cycle 7）可二元判定的预期**：
  1. `PostCommitContext` 零环借用（含原生 Perceus 200 vs 600 轮 RSS 稳定验证）与同事务尾阶段自动 `erase_subject`（含幂等重放、`_InteractionEvent_` 保全、单次 `before_commit` 及 `dispatch`/`BusinessTransactionScope` `SAVEPOINT`/外层回滚零误删 Blob）在 SQLite + PostgreSQL、`native` + `js` 正负控 100% 通过。
  2. `InteractionVisibility::Internal` 全仓 B2 闭合与 Fail-Closed 保护，以及 `_ScheduledTrigger_` 双路径显式延期重排短路（连续 `max_retries + 5` 次延期 `attempts == 0` 永不进 `DeadLetter`、组合 `target_event_source + on_due_patches` 中间轮次零触发、最终正常 `Fired`、既有周期任务零回归，退休 `R-05`）在 SQLite + PostgreSQL、`native` + `js` 与 `src/core` `wasm-gc` 100% 通过。
  3. 受影响包双目标测试与 `src/core` `wasm-gc` 退出 `0`、`moon fmt --check` 与 `moon info` `.mbti` 零分叉、`AXIOM_Q06_SNAPSHOT` 三项哈希零漂移、零 `NestedDispatch` 违规、零越界改动 `M-03-S2`（`REQ-09`/`REQ-10`）。
- **预计投入**：工作者约 `22–28` 分钟，验收者约 `12–15` 分钟。

## 门禁

- **当前应红（完成 `M-03-S1` 应转绿）**：
  - `PostCommitContext` 借用 `dispatch`/`dispatch_event_source`/`erase_subject` 及递归深度护栏、原生 Perceus 压测零环；
  - 声明式 `Interaction.auto_erase_subject` 与 `ActionWriteContext::schedule_erase_subject` 同事务原子擦除、幂等/事件保全、单次 `before_commit` 与提交后 Blob 回收（含 `SAVEPOINT`/外层回滚负控）；
  - `InteractionVisibility::Internal` 编译/Manifest 闭合、外部 `dispatch` Fail-Closed `INTERNAL_INTERACTION_FORBIDDEN(403)` 与 `InternalDispatchCredential`/`_ScheduledTrigger_` 内部放行；
  - `_ScheduledTrigger_` 路径 A（`defer_scheduled_trigger`）与路径 B（更新宿主 `due_at_property`）短路重排（`attempts == 0`、`Rescheduled`、不进 `DeadLetter`、跳过 `target_event_source`/`on_due_patches`、下次到期正常 `Fired`）。
- **不得退化（完成 `M-03-S1` 须保持全绿）**：
  - `moon fmt --check`、`moon info` native/js `.mbti` 零漂移零分叉、三目标 `moon check --deny-warn`；
  - `moon test --target wasm-gc ./src/core` 及受影响包（`./src/core ./src/runtime ./src/async_computations ./src/migration .`）`--target native` 与 `--target js` 全部测试（含 `M-01`、`M-02` 与既有 `recurring_reminder` / `compliance` / `perceus_stress`）；
  - `AXIOM_Q06_SNAPSHOT` 三项哈希与基线（`v1=3341b4f1603726b0f30e4f005e3418138f75c0f9b0baf4f432bfd50896feea2f`、`v2=3979ad27ff7e6dbc9194379f349431b96a15c8905c80bce41cfc1f801410c92d`、`diff=b7123ddbea02cabf26d3afff0edf3d965b34d891a2652259fc62725cbd4e62cf`）逐字符一致。

## 工作者提案

- **步编号与代码检查点**：`M-03-S1`（`REQ-07`、`REQ-08`、`R-05`、`R-04` 阶段 1）；代码检查点提交 `1b7814074d6615a4111f8b62b9478984a782d503`（`M-03` 维持 `开放`，未改动 `REQ-09`/`REQ-10`）。
- **交付与修改文件清单（24 个文件）**：
  - `src/core`：`src/core/annotations.mbt`（`InteractionVisibility::Internal`）、`src/core/interaction.mbt`（`AutoEraseMode`、`AutoEraseSubjectSpec`、`Interaction.auto_erase_subject`、`Interaction::internal`）、`src/core/compile.mbt`（Theorem 3 放行 `Internal`、`auto_erase_subject` 编译校验）、`src/core/compiler_passes.mbt`（`skip_scheduler_wakeup` 考虑 `auto_erase_subject`）、`src/core/v21_internal_and_auto_erase_test.mbt`、`src/core/pkg.generated.mbti`
  - `src/runtime`：`src/runtime/protocol.mbt`（`visibility_allows_co_owned_write` 覆盖 `Internal`）、`src/runtime/transaction_retry.mbt`（`InternalDispatchCredential`、`DispatchOptions.internal_credential` / `with_internal_credential`）、`src/runtime/post_commit.mbt`（`max_post_commit_dispatch_depth = 16`、`PostCommitContext::{dispatch, dispatch_event_source, erase_subject}` 调用栈借用与递归深度传递、保留结构化错误消息）、`src/runtime/compliance.mbt`（`erase_subject_in_tx`、`reclaim_committed_external_blobs`、`auto_erase_mode_to_pii_erasure_mode`）、`src/runtime/controller.mbt`（`scheduled_trigger_defer_due_at_key`、`extract_deferred_trigger_due_at_ms`、`ActionWriteContext::{schedule_erase_subject, defer_scheduled_trigger}`、`enforce_internal_visibility_gate`、`Controller::dispatch_internal`、尾阶段同事务擦除合并与提交后 Blob 回收）、`src/runtime/business_transaction.mbt`（`BusinessTransactionScope::dispatch` / `dispatch_internal` 凭证门控、`pending_blobs_to_delete` 随 `SAVEPOINT`/外层回滚截断清零且仅外层提交后回收）、`src/runtime/v21_post_commit_auto_erase_internal_test.mbt`、`src/runtime/pkg.generated.mbti`
  - `src/async_computations`：`src/async_computations/scheduled_trigger.mbt`（`DrainTriggerOutcome::Rescheduled`、`target_interaction` 自动附带 `InternalDispatchCredential`、路径 A 与路径 B 双路径显式延期重排短路）、`src/async_computations/v21_scheduled_trigger_defer_and_internal_test.mbt`、`src/async_computations/pkg.generated.mbti`
  - `src/migration`：`src/migration/manifest.mbt`（`InteractionManifest` 非默认 `visibility == Internal` / `auto_erase_subject` 编码与默认省略）、`src/migration/v21_manifest_non_default_wbtest.mbt`、`src/migration/pkg.generated.mbti`
  - 根包：`src/facade.mbt`（新增符号重导出与 `ManagedRuntime::dispatch_internal`）、`src/perceus_stress_test.mbt`（`PostCommitContext` 零环与 `auto_erase_subject` 高频压测）、`src/v21_post_commit_internal_defer_facade_test.mbt`、`src/pkg.generated.mbti`
- **实际投入**：约 `29` 分钟。
- **执行的验证命令与退出码**：
  - `moon fmt --check` -> 退出 `0`
  - `moon info` + `native`/`js` `.mbti` 对比 `diff -u` -> 退出 `0`（零分叉，差异索引见 `evidence/cycle-7/mbti_diff.txt`）
  - `moon check --deny-warn --target native && moon check --deny-warn --target js && moon check --deny-warn --target wasm-gc ./src/core` -> 退出 `0`
  - `moon test --target wasm-gc ./src/core` -> 退出 `0`（`58/58` 通过）
  - `moon test --target native -p fluxionlab/axiom/{core,runtime,async_computations,migration}` + `-p fluxionlab/axiom` -> 退出 `0`（`core 58/58`、`runtime 66/66`、`async_computations 55/55`、`migration 59/59`、根包 `69/69`；`AXIOM_Q06_SNAPSHOT` 三项哈希与基线逐字符一致；输出见 `evidence/cycle-7/worker_m03_s1_tests.txt`）
  - `NODE_PATH="$PWD/node_modules" moon test --target js -p fluxionlab/axiom/{core,runtime,async_computations,migration}` + `-p fluxionlab/axiom` -> 退出 `0`（`core 58/58`、`runtime 66/66`、`async_computations 55/55`、`migration 59/59`、根包 `68/68`；输出见 `evidence/cycle-7/worker_m03_s1_tests.txt`）
  - 原生二进制直测 Perceus RSS（`/usr/bin/time -l ./_build/native/debug/test/axiom.blackbox_test.exe perceus_stress_test.mbt:1-2`）：`AXIOM_PERCEUS_ITERS=200`（`ops=1400`，max RSS `11,862,016 B` / peak footprint `3,555,856 B`）vs `AXIOM_PERCEUS_ITERS=600`（`ops=4200`，max RSS `12,009,472 B` / peak footprint `3,703,312 B`，增量 `+144 KB`）-> 退出 `0`（输出见 `evidence/cycle-7/perceus_post_commit_rss.txt`）
- **进度量本步实测值及来源**：待 Cycle 7 验收者核验 `REQ-07` 与 `REQ-08` 闭合后由 `6 -> 4`（并评估退休 `R-05`）。
- **下一步或复评/换量请求**：请求 Cycle 7 独立验收者核验 `M-03-S1` 检查点 `1b7814074d6615a4111f8b62b9478984a782d503`，验收通过后推进至 `M-03-S2`（`REQ-09`、`REQ-10`、`R-04` 阶段 2、`R-06` 与 `M-03` 完整门禁）。无复评或换量请求。
- **向主 agent 提过的问题及回答**：无。
