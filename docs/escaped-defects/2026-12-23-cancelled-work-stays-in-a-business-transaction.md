# What was cancelled inside a business transaction stayed in it and was committed

```escaped-defect
issue: #23
tier: full
mechanism: transaction-boundary
module: runtime
lanes: contract, pg, concurrency
status: closed
fix-commit: 2795fdfab5550be3365f34de8021b20badf7cf7b
```

本条是写面关闭任务 M-06 收尾时修另一条缺陷（`2026-12-23-business-transaction-scope-outlives-its-body.md`）的途中，用探针查出的（账本 N-177 的 D，根因更正在 N-178）。同机制的条目共 4 条（`grep -l 'mechanism: transaction-boundary' docs/escaped-defects/*.md`）。

修复与跟踪：跟踪去向是写面关闭任务（`docs/write-surface-closure/`）的设计与评审账本，不开 issue、不在 issue 上评论（该任务价值判断 P-13）。

证据目录：`docs/write-surface-closure/evidence/cycle-55/lane-b-m06-rework/`，下文写作 `R/`。

## Escaped defect

- 症状：业务事务里的一次派发或一个保存点被取消（例如外面套了 `@async.with_timeout`），它已经写的行没有回滚。事务体接住超时、接着往下走，这些行随事务提交；派发的事件没有传播，`Abort` 之下事务也没有作废。同样，保存点回滚失败时，错误被忽略，事务照样提交。
- 证据（测试输出）：`src/runtime/business_transaction_cancelled_test.mbt` 在 `51ca2b1e` 上，native 5 个测试块全部失败，js 4 个失败（`R/tests/cancelled-red.txt`），例如 `SQLite: PutSlow: committed [PutBefore]; rows [PutSlow,PutBefore]`。
- 层：runtime（`src/runtime/business_transaction.mbt`）。
- 根因（机制，而不是看得见的失败）：
  - 回滚到保存点写在 `catch` 里，而 MoonBit 的 `catch` 接不到取消，只有 `defer` 与 `errdefer` 会运行。取消时回滚这一段根本没有执行。
  - 在 `errdefer` 里等待的操作，取消中会再次被取消，所以还要用 `@async.protect_from_cancel` 罩住。
  - 三处回滚各写一遍，都把回滚自己的失败丢掉。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：`src/runtime/business_transaction_scope_lifecycle_test.mbt`。它断言保存点里报错时，写入撤销，遥测不留下。
- 逃逸证明（escape-proof 命令与结果）：`bash scripts/escape-proof.sh --target native|js src/runtime 51ca2b1e 'business transaction scope: *'` → `Total tests: 2, passed: 2`，`ESCAPE-PROOF: green`（`R/tests/cancelled-nearest.txt`）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：离开一段事务的方式有三种：返回、抛错、被取消。测试只有前两种。回滚本身失败一格也没有。
- 要补的覆盖（层、推导方法、目标文件）：runtime 包黑盒 `src/runtime/business_transaction_cancelled_test.mbt`，两库。被取消的是派发、只读派发、保存点里的派发 × `Abort` 与 `Continue`；用包一层的驱动让保存点回滚失败；PostgreSQL 上语句正等锁时取消，断言「告诉调用方的」与「提交了的」一致。
- 类别普查（修复后）：业务事务里到保存点的回滚有三处（只读派发、一次派发的尝试、`with_savepoint`），现在都经 `undo_savepoint` 一处，由 `errdefer` 触发。`src/runtime` 里别的写在 `catch` 里的清理，逐处写在该任务的提案里；其中没有一处会留下未回滚的写入，读码所得。`src/computations` 里的一处另记 `2026-12-23-cancelled-sequence-reservation-leaves-its-transaction-open.md`。
- 两个目标的差别：native 上，取消遇到 PostgreSQL 还没有答复的语句，连接作废，所以 `Continue` 之下事务也不能提交。js 上这段等待不能取消，派发会一直运行到结束，`@async.with_timeout` 返回它的结果。两边告诉调用方的都与库里一致；差别写在 `BusinessTransactionScope::dispatch` 的注释里。
- red-first 证明（修复后；命令与结果）：
  - `bash scripts/escape-proof.sh --target native|js src/runtime 51ca2b1e 'cancelled in a business transaction: *'` → native `passed: 0, failed: 5`，js `passed: 1, failed: 4`，`ESCAPE-PROOF: red [test-failure]`（`R/tests/cancelled-red.txt`）。js 上通过的是等锁那一块，原因见上。
  - 同一命令在 `2795fdfa` 上 → `Total tests: 5, passed: 5`，`ESCAPE-PROOF: green`（`R/tests/cancelled-green.txt`）。
  - 修复：`undo_savepoint` 在 `errdefer` 里运行，罩住取消；回滚失败，事务作废；`Abort` 的作废也移进 `errdefer`。
  - 判别：变体 D2–D7 都变红，native 与 js；D1 去掉 `protect_from_cancel`，编译不过（Error 4227），由编译器守着（`R/tests/variants.txt`）。
- 最小 schema 复现（下游报告时必填）：不适用（探针发现）。最小 schema 在测试文件里。
- 依赖缺陷（仅 C2）：不适用。`catch` 接不到取消是 MoonBit 写明的语义（`~/.moon/lib/core/async/README.md`）。
