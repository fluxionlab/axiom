# Rows inserted by a transactional audit callback never reach dependent computations or the dispatch result

```escaped-defect
issue: #23
tier: full
mechanism: incremental-derivation
module: runtime
lanes: facade-e2e, pg
status: closed
fix-commit: 29a0dd0d59ba9ba289e468d469ec5906f24c02c7
```

本条是写面关闭任务（`docs/write-surface-closure/`，下称「该任务」）的一条执行结论，对应候选 H-4：「`TransactionalAuditContext::create_fact` 丢弃变更事件」。四格都在基线上复现：{`TransactionalAuditContext::create_fact`、`create_facts_batch`} × {SQLite、PostgreSQL}。

所在写面要删除，修复的形态就是删除这两个方法。依据是该任务设计的决定 D-06（交互之外的直写入口删除清单），它来自价值判断 P-3 及其立项期补充结论：审计回调改为只读观察者。按该任务价值判断 P-13 与任务特定说明第 5 条，证明采用删除型形态：

- 基线上复现该行为的测试及其输出，存在 `evidence/`，不进入 `src/`；
- 加上这两个符号从 `src/runtime/pkg.generated.mbti` 消失的差异。

原因是修复之后被测的方法不再存在，回归测试无法引用它；`scripts/escape-proof.sh` 对引用已删除符号的测试只能给出 `red [compile-failure]`，那不构成证明。删除由该任务里程碑 M-06 第 (1) 步交付，删除提交是 `29a0dd0`；本条随之 `closed`，`.mbti` 差异的位置见下文「red-first 证明」。按 P-13，跟踪去向是该任务的设计与评审账本，不开 issue。

## 逐格结论

| 格 | 结论 | 失败位置 | 证据 |
|---|---|---|---|
| H-4 × `create_fact` × SQLite | 复现 | 目标断言 `assert_eq(violations, [])`，两条违约都出现 | `docs/write-surface-closure/evidence/cycle-1/h4-native-output.txt`、`h4-js-output.txt` |
| H-4 × `create_fact` × PostgreSQL | 复现 | 同上 | 同上 |
| H-4 × `create_facts_batch` × SQLite | 复现 | 同上 | 同上 |
| H-4 × `create_facts_batch` × PostgreSQL | 复现 | 同上 | 同上 |

- 探针源码：`docs/write-surface-closure/evidence/cycle-1/audit_callback_write_propagation_probe_test.mbt.txt`。
- 复跑：在产品代码与 `e225a67` 相同的检出上，从仓库根目录运行。本分支在该任务 M-01 第 4 步（首次改动产品代码）之前的提交都满足这一条；也可以直接用 `e225a67` 的检出，从本分支拷入探针文件，见 `evidence/cycle-1/00-baseline-equivalence.txt`。前两行是前置步骤：工具链路径，以及 js 所需的 `node_modules` 和隔离 PostgreSQL 容器（`127.0.0.1:55439`）。

  ```bash
  export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
  bash scripts/ensure-deps.sh
  cp docs/write-surface-closure/evidence/cycle-1/audit_callback_write_propagation_probe_test.mbt.txt src/audit_callback_write_propagation_probe_test.mbt
  NODE_PATH="$PWD/node_modules" moon test --target native ./src/audit_callback_write_propagation_probe_test.mbt   # 也可用 --target js
  rm src/audit_callback_write_propagation_probe_test.mbt
  ```

  预期结果：`Total tests: 4, passed: 0, failed: 4`，四个失败都落在目标断言上，且每格都列出两条违约：
  - `declared count does not match stored rows after commit`；
  - `DispatchResult.mutations omits the committed audit rows`。

## Escaped defect

- 症状：一个 `TransactionalAudit` 交互提交时，注册的审计回调用 `create_fact` 或 `create_facts_batch` 写入实体 `TapAuditRow` 的行。这些行落库并随事务提交，但：
  - 以该实体为源的 `Count` 绑定没有更新；
  - `DispatchResult.mutations` 里没有这些行的事件。

  之后经交互写入同一实体时，计数只按新事件增量累加，差值一直保留。各格实测：

  | 格 | 回调写入后 | 再经处理器写一行后 |
  |---|---|---|
  | `create_fact` | 行数 2，声明的计数 1 | 行数 3，计数 2 |
  | `create_facts_batch` | 行数 3，计数 1 | 行数 4，计数 2 |

  两个方言、native 与 js 结果相同。
- 证据：对照在同一 schema 上成立，探针才算结论。经交互处理器 `wctx.create_fact` 写入同一实体后，行数 1、计数 1，`DispatchResult.mutations` 中有 1 个该实体的事件。探针一行的输出为 `rows=2, tap_audit_row_count=Some(1), TapAuditRow events in DispatchResult.mutations=0`（`create_facts_batch` 为 `rows=3`）。
- 同族检索：按 `mechanism: incremental-derivation` 检索，没有更早的条目。
- 层：runtime。
- 根因（机制，而不是看得见的失败）：`TransactionalAuditContext::create_fact` 与 `create_facts_batch`（`src/runtime/audit.mbt`）把插入产生的变更事件收进一个局部数组 `local_events`，之后不再使用：不交给调度器传播，不并入派发的事件，也不进入 `DispatchResult.mutations`。另外，回调的调用点在传播与 `after_dispatch` 之后、提交之前：
  - `Controller::dispatch` 一路在 `execute_dispatch_attempt_in_tx_inner` 里调用 `run_transactional_audit_callbacks_in_tx`；
  - 业务事务一路在 `Controller::run_in_business_transaction` 的提交前段调用。

  即使收集了这些事件，这一时点也已没有传播步骤可以消费它们。结果是一条基础事实写入绕过了「Interaction → Event → Computation → Data」的事件流（`AGENTS.md` 核心契约第 5 条），派生值与事实不一致。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：`src/runtime/v21_transactional_audit_test.mbt`。它的回调用 `create_fact` 与 `create_facts_batch` 写 `AuditBatchLog`，但所在 schema 没有任何计算绑定，也不断言 `DispatchResult.mutations` 是否包含这些行；只断言行已写入、不递归触发回调。应负责的 lane：facade-e2e + pg。
- 逃逸证明（escape-proof 命令与结果）：最近的现有测试在基线上通过。`1ad923a` 的完整 `bash scripts/ci.sh` 退出码 0（wasm-gc 82、native 839、js 806），`1ad923a` 与 `e225a67` 的产品代码相同（`docs/write-surface-closure/evidence/d0/baseline/ci-summary.txt`）。结论是「green：测试跑了，但看不见」，因为没有以审计行为源的计算可以观察。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：测试机制正常，断言的是写入的值。缺的是「回调写入的实体是某个计算的源」这一维度，以及「写入的行是否出现在派发结果的变更里」这一观察量。
- 要补的覆盖（层、推导方法、目标文件）：不补回归测试。修复是删除这两个写方法（D-06），删除后没有可被测试引用的对象。审计回调保留为只读观察者（P-3 补充结论）；按事件的审计行改用 `Transform`，它的写入经调度器传播，由既有的 `Transform` 契约测试覆盖。
- 类别普查（修复后；B）：权威登记处是删除提交上非内部 `pkg.generated.mbti` 里各持有者的建行、改行、删行方法（`docs/write-surface-closure/evidence/cycle-53/lane-b-m06/m06/h4-deletion.txt`）。问的是「写入产生的事件是否交给传播」。

  | 持有者 | 写入的事件去哪里 | 覆盖 |
  |---|---|---|
  | `TransactionalAuditContext` | 没有写方法了；余下的公开方法只读，`dispatch` 报 `NestedDispatch` | covered（本条，删除） |
  | `ActionWriteContext` | 进派发的事件，由调度器传播，并入 `DispatchResult.mutations`；两个原子写方法例外，不传播 | debt → `2026-12-20-action-context-atomic-writes-skip-downstream-propagation.md`（`open`） |
  | `BusinessTransactionScope`、`TestWriter` | 每次写入之后就地传播 | 不属本条；前一个的写方法由该任务 M-06 的后续步删除 |
  | `StorageTransactionScope` | 类型已删除（同一任务 M-06 第 (2) 步，`1c2326a`） | 不适用 |
  | `ComputationContext` | 进计算的输出事件，或由调度器收集 | 不属本条 |
  | `ERStorage` | 交给调用者给的数组；调用要持有内核的能力 | 不属本条 |
- red-first 证明（修复后；命令与结果）：删除型形态（见上）。修复提交 `29a0dd0d59ba9ba289e468d469ec5906f24c02c7` 删除这两个方法；`src/runtime/pkg.generated.mbti` 的差异是删除这两行（父提交 `5264e96` 上第 888、889 行），没有新增行，其余 `.mbti` 没有变化（`docs/write-surface-closure/evidence/cycle-53/lane-b-m06/m06/h4-deletion.txt`）。基线上的复现是本文件「逐格结论」所列的探针与输出（`evidence/cycle-1/`）。在修复提交上，探针编译失败，错误只有对这两个方法的 2 处 `[4015]`，native 与 js 相同，另有 1 处警告是包住它们的 `async fn` 不再挂起；这是删除型证明的预期形态，不是 `red [test-failure]`。受删除影响的既有测试的逐单元裁定见 `docs/write-surface-closure/test-changes.md`「M-06 第 (1) 步」。
- 最小 schema 复现（下游报告时必填）：不适用。候选来自 issue #23 最后一条评论的读码推断，复现用的是本仓库的最小 schema：两个实体、一个 `Count` 绑定、两个交互、一个审计回调。
- 依赖缺陷（仅 C2）：不适用。

## 未探测的观察量

候选表还提到 Outbox 与留存策略是否看得见这些行。本次没有探测：本步的验收要求只覆盖下游计算与 `DispatchResult.mutations`，写面删除之后这一问题不再存在。
