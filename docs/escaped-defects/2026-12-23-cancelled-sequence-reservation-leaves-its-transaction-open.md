# A cancelled reservation of sequence numbers left its transaction open

```escaped-defect
issue: #23
tier: full
mechanism: resource-lifecycle
module: computations
lanes: contract, pg, concurrency
status: closed
fix-commit: 235cec791763f5ca4622f6aded84f35fbbc0f5e7
```

本条由普查「写在 `catch` 里的回滚」查出（账本 N-178、N-183），起因是 `2026-12-23-cancelled-work-stays-in-a-business-transaction.md`。此前没有同机制的条目（`grep -l 'mechanism: resource-lifecycle' docs/escaped-defects/*.md`）。

修复与跟踪：跟踪去向是写面关闭任务（`docs/write-surface-closure/`）的设计与评审账本，不开 issue、不在 issue 上评论（该任务价值判断 P-13）。

证据目录：`docs/write-surface-closure/evidence/cycle-55/lane-b-m06-rework/`，下文写作 `R/`。

## Escaped defect

- 症状：`ScopedSequenceHandle::reserve_sequence_range` 运行中被取消，它开的事务既不提交也不回滚。
  - SQLite 外面包一层会挂起的驱动时：下一次派发被拒绝，报「nested transaction is already active」；此后不经事务的写入落进这个开着的事务，关闭连接时丢失（`R/probes/sequence-cancel.txt`）。随库交付的 SQLite 驱动从不挂起，没有可以取消的地方，碰不到。
  - PostgreSQL、native，语句等锁时取消：每取消一次，漏掉一个连接。连接池漏满之后新事务会等不到连接，这一句是推断，没有跑。
  - PostgreSQL、js：语句等待不能取消，预留照常完成。
- 证据（测试输出）：`src/computations/sequence_reserve_transaction_test.mbt` 在 `d88b944b` 上，native 失败 2 个，js 失败 1 个，例如 `(1, 1) != (0, 0)`，两个数是还开着的事务与占用的连接（`R/tests/sequence-red.txt`）。
- 层：computations（`src/computations/scoped_sequence.mbt`）。
- 根因（机制，而不是看得见的失败）：这个函数自己开事务，把回滚写在 `catch` 里，而取消不经过 `catch`。`@driver.with_transaction` 用 `errdefer` 加 `protect_from_cancel` 做同一件事，它没有用。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：`src/computations/v2_sequence_range_and_realtime_timer_test.mbt` 与 `v2_pg_concurrency_stress_test.mbt` 里预留区间的测试，断言号码连续、并发不重叠。
- 逃逸证明（escape-proof 命令与结果）：`bash scripts/escape-proof.sh --target native|js src/computations d88b944b '*reserve*'` → `ESCAPE-PROOF: green`（`R/tests/sequence-nearest.txt`）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：现有测试的预留都运行到结束。没有取消，也没有驱动报错的格。
- 要补的覆盖（层、推导方法、目标文件）：computations 包黑盒 `src/computations/sequence_reserve_transaction_test.mbt`。SQLite 外包会挂起的驱动，取消之后断言没有开着的事务、写入不丢、下一次预留成功；PostgreSQL 等锁时取消，断言事务数与连接数都归零；另一块记下重试的行为（开事务、语句、提交三处的冲突，次数用尽，别的错误），它在修复前后都通过。
- 类别普查（修复后）：产品代码里自己调 `begin_transaction` 的地方，由 `R/tests/begin-transaction.txt` 列出。
- red-first 证明（修复后；命令与结果）：
  - `bash scripts/escape-proof.sh --target native|js src/computations d88b944b 'sequence reservation: *'` → native `passed: 1, failed: 2`，js `passed: 2, failed: 1`，`ESCAPE-PROOF: red [test-failure]`（`R/tests/sequence-red.txt`）。
  - 同一命令在 `235cec79` 上 → `Total tests: 3, passed: 3`，`ESCAPE-PROOF: green`（`R/tests/sequence-green.txt`）。
  - 修复：每次尝试在 `@driver.with_transaction` 里运行，重试留在外面。重试的条件与次数、抛出的错误不变；第 6 次遇到冲突时抛那个冲突本身。原来循环之后的 `TransactionRetryExhausted` 走不到，去掉。
  - 判别：变体 Q1–Q4 都变红，native 与 js（`R/tests/variants-sequence.txt`）。
- 最小 schema 复现（下游报告时必填）：不适用（普查发现）。最小 schema 在测试文件里：一个有序列属性的实体。
- 依赖缺陷（仅 C2）：不适用。
