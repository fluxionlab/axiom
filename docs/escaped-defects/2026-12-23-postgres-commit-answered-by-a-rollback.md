# A PostgreSQL transaction that was rolled back at COMMIT was reported as committed

```escaped-defect
issue: #23
tier: full
mechanism: transaction-boundary
module: driver
lanes: contract, pg
status: closed
fix-commit: 7069623a04256e5825544d554af4c80cddea9cb4
```

本条是写面关闭任务 M-06 返工中工作者的探针查出的（账本 N-194 的第 (1) 项）。同机制的条目，连同同一天的 `2026-12-23-savepoint-takes-back-what-another-task-wrote.md`，共 6 条（`grep -l 'mechanism: transaction-boundary' docs/escaped-defects/*.md`）；按缺陷协议第 5 节，合并时在 PR 描述里点出。

修复与跟踪：跟踪去向是写面关闭任务（`docs/write-surface-closure/`）的设计与评审账本，不开 issue、不在 issue 上评论（该任务价值判断 P-13）。

证据目录：`docs/write-surface-closure/evidence/cycle-55/lane-b-savepoint/`，下文写作 `R/`。

## Escaped defect

- 症状：在 PostgreSQL 上，事务里有一条语句失败，应用接住错误后正常返回。`with_transaction` 报成功，`run_in_business_transaction` 交出 `dispatch_results`，提交后阶段与 `after_commit` 都运行，库里没有一行。native 与 js 相同。SQLite 没有这个问题。
- 证据（测试输出）：`src/driver/commit_answered_by_rollback_test.mbt` 与 `src/runtime/commit_answered_by_rollback_test.mbt` 在 `1a72a1b9` 上 7 块里 5 块失败，在任务的基线 `e225a67` 上同样是这 5 块，native 与 js（`R/tests/commit-red.txt`）。所以它不是本任务引入的。
- 层：driver（`src/driver/pg_native.mbt`、`src/driver/pg_js.mbt`）。
- 根因（机制，而不是看得见的失败）：语句失败之后，PostgreSQL 的事务已经作废，`COMMIT` 被当作 `ROLLBACK` 执行，协议上仍是成功，只有命令标记是 `ROLLBACK`。两个驱动的 `commit` 只看有没有报错，不看命令标记。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：`src/driver/pg_driver_test.mbt` 的 `single-process multi-task non-blocking PG lock wait (ON CONFLICT DO NOTHING) and savepoints without deadlock`。它让语句在保存点里失败，回滚到保存点再提交；没有不回滚就提交的。
- 逃逸证明（escape-proof 命令与结果）：`bash scripts/escape-proof.sh --target native|js src/driver 1a72a1b9 'single-process multi-task non-blocking PG lock wait*'` → `Total tests: 1, passed: 1`，`ESCAPE-PROOF: green`（`R/tests/commit-nearest.txt`）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：失败的语句之后怎样结束事务是一维：回滚、回滚到保存点再提交、直接提交。第三种没有枚举。
- 要补的覆盖（层、推导方法、目标文件）：
  - `src/driver/commit_answered_by_rollback_test.mbt`：失败的种类（语句写错、唯一键、冲突，以及先后两次失败）× 报出的错误、行数、连接是不是同一条、下一个事务能不能提交；回滚到保存点之后；SQLite 自己回滚之后。
  - `src/runtime/commit_answered_by_rollback_test.mbt`：业务事务（在不在保存点里）与单个派发：结果、提交后阶段、`after_commit`、同一个幂等键再来。
- 类别普查（修复后）：全仓发 `COMMIT` 的地方（`git grep -n '"COMMIT' -- src`，测试除外）。

  | 位置 | 状态 |
  |---|---|
  | `src/driver/pg_native.mbt`、`src/driver/pg_js.mbt` 的 `commit` | covered |
  | `src/driver/sqlite_native.mbt`、`src/driver/sqlite_js.mbt` 的 `commit` | 不受影响：事务已被 SQLite 自己回滚时，`COMMIT` 报错；有测试 |
  | `src/migration/fault_injector.mbt` 的 `commit` | 只转给里面的驱动 |
  | 迁移、会话、留存、异步引擎 | 没有自己发 `COMMIT` 的，都经 `with_transaction` |
- red-first 证明（修复后；命令与结果）：
  - `bash scripts/escape-proof.sh --target native|js src/driver 1a72a1b9 'commit: *'` → `Total tests: 4, passed: 1, failed: 3`，`ESCAPE-PROOF: red [test-failure]`（`R/tests/commit-red-driver.txt`）；`src/runtime` 与 `'lost commit: *'` → `Total tests: 3, passed: 1, failed: 2`，同样 red（`R/tests/commit-red-runtime.txt`）。
  - 同样两条命令在 `7069623a` 上 → 4 块与 3 块全过，`green`（`R/tests/commit-green.txt`、`R/tests/commit-green-runtime.txt`）。
  - 修复：`commit` 读命令标记，不是 `COMMIT` 就报错；连接已经干净，照常归还。错误用现有的两种：事务里第一次、没有被保存点收回的失败是冲突（40001、40P01、55P03），仍报 `RetryableConflict`，事务可以重做；别的报 `QueryFailed`，SQLSTATE 25P02，重做也会同样失败。错误文字不重复原来那条错误的内容，它可能带有应用要清除的值。
  - 判别：变体 C1–C9，结果与存活的见 `R/tests/variants.txt` 与 `R/proposal.md` 第 3 节。
- 最小 schema 复现（下游报告时必填）：不适用（探针发现）。最小 schema 在 runtime 的测试文件里：一个实体，两个交互。
- 依赖缺陷（仅 C2）：不适用。这是 PostgreSQL 写明的行为。
