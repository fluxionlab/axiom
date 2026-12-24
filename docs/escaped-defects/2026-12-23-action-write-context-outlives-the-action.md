# The write context of an action wrote after the action had ended

```escaped-defect
issue: #23
tier: full
mechanism: transaction-boundary
module: runtime
lanes: contract, pg, facade-e2e
status: closed
fix-commit: 1ac06b14cea5fe33fda5c0d01caf0d4a2dc77eb2
```

本条是写面关闭任务 M-06 收尾时，逐个试「借给回调用的对象」查出的（账本 N-177 的 E）。同机制的条目共 4 条（`grep -l 'mechanism: transaction-boundary' docs/escaped-defects/*.md`）。

修复与跟踪：跟踪去向是写面关闭任务（`docs/write-surface-closure/`）的设计与评审账本，不开 issue、不在 issue 上评论（该任务价值判断 P-13）。

证据目录：`docs/write-surface-closure/evidence/cycle-55/lane-b-m06-rework/`，下文写作 `R/`。

## Escaped defect

- 症状：动作留下它的 `ActionWriteContext`，动作结束之后在同一个事务里还能用它写：在第一阶段的钩子、`after_dispatch`、`before_commit`、审计回调里，在业务事务里则一直到事务体结束。行提交了，但变更事件不进派发的结果，也不传播：依赖它的计数仍是原来的值。动作启动、没有等的任务，在动作结束时正写着，结果相同。
- 证据（测试输出）：`src/action_context_kept_test.mbt` 在 `2795fdfa` 上 4 个测试块全部失败，native 与 js 相同，例如 `SQLite, phase 1, in a business transaction false: done; rows [box,late] counted 1`（`R/tests/action-red.txt`）。
- 层：runtime（`src/runtime/controller.mbt`）。
- 根因（机制，而不是看得见的失败）：上下文的写入记进动作的事件数组，数组在动作返回时取走一次。上下文本身没有「已经结束」的状态，它能不能写只取决于事务是否还开着，而事务比动作长。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：没有测试在动作之外用过写上下文。最接近的是 `src/action_derived_guard_test.mbt`，它在动作里面经批量建行、删行、建连接、改连接写属于计算的列与行，断言都被拒绝。应负责的 lane：`facade-e2e`。
- 逃逸证明（escape-proof 命令与结果）：`bash scripts/escape-proof.sh --target native|js src 2795fdfa 'an action that writes to what belongs to a computation is refused'` → `ESCAPE-PROOF: green`（`R/tests/action-nearest.txt`）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：现有测试的维度是「哪个方法写什么」，没有「什么时候用」。
- 要补的覆盖（层、推导方法、目标文件）：根包黑盒 `src/action_context_kept_test.mbt`，两库。使用处 5 处 × 单独派发与业务事务里的派发；公开方法里除去只读时间、`reject`、`dispatch` 与隔离级的 20 个，逐个断言关闭（方法由接口文件列出，脚本核对过没有漏）；动作结束时一次写入正在运行 × 动作返回、报错、被取消 × 单独派发与业务事务；动作报错或被取消之后，在业务事务里再用。
- 类别普查（修复后）：见 `2026-12-23-business-transaction-scope-outlives-its-body.md` 的普查表。
- red-first 证明（修复后；命令与结果）：
  - `bash scripts/escape-proof.sh --target native|js src 2795fdfa 'kept action context: *'` → `Total tests: 4, passed: 0, failed: 4`，`ESCAPE-PROOF: red [test-failure]`（`R/tests/action-red.txt`）。
  - 同一命令在 `1ac06b14` 上 → `Total tests: 4, passed: 4`，`ESCAPE-PROOF: green`（`R/tests/action-green.txt`）。
  - 修复：`src/runtime/loan.mbt` 的 `Loan` 记「还开着」与「正在运行的操作数」。动作返回、报错或被取消时关闭（`defer`）；20 个方法都先经过它，关闭之后抛 `RuntimeError::Driver(DriverError::TransactionCapability(…))`，与事务已结束时驱动抛的一致。动作结束时还有操作在运行：单独派发失败并回滚；业务事务里，不论 `Abort` 还是 `Continue`，事务都不能提交，因为那次写入落在哪个保存点已不可知。
  - 接口：`ActionWriteContext::schedule_erase_subject` 现在会抛 `RuntimeError`。
  - 判别：变体 E1–E4 都变红，native 与 js（`R/tests/variants.txt`）；20 个方法逐个去掉检查，每一个都变红，native（`R/tests/methods.txt`）。
- 最小 schema 复现（下游报告时必填）：不适用（探针发现）。最小 schema 在测试文件里。
- 依赖缺陷（仅 C2）：不适用。
