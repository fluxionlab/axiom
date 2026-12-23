# A savepoint of a business transaction took back what another task had been told was done

```escaped-defect
issue: #23
tier: full
mechanism: transaction-boundary
module: runtime
lanes: contract, pg, concurrency
status: closed
fix-commit: b7c9f6cad460164f633df1fb7cd8416deeea65eb
```

本条是写面关闭任务 M-06 返工验收的执行结论（账本 N-193 的卡片 1、N-194 的第 (2) 项）。同机制的条目，连同同一天的 `2026-12-23-postgres-commit-answered-by-a-rollback.md`，共 6 条（`grep -l 'mechanism: transaction-boundary' docs/escaped-defects/*.md`）；按缺陷协议第 5 节，合并时在 PR 描述里点出。

修复与跟踪：跟踪去向是写面关闭任务（`docs/write-surface-closure/`）的设计与评审账本，不开 issue、不在 issue 上评论（该任务价值判断 P-13）。

证据目录：`docs/write-surface-closure/evidence/cycle-55/lane-b-savepoint/`，下文写作 `R/`。

## Escaped defect

- 症状：同一个业务事务里有两个任务。
  1. 一个任务开着 `with_savepoint`，另一个任务在同一个作用域上派发或开保存点，得到成功。前一个保存点随后失败，它的回滚把后一个任务的写入与结果一起去掉，事务照样提交，没有人收到错误。两个保存点交错时也一样。
  2. 一个任务的 `lock_records` 还在逐行加锁，另一个任务开保存点又回滚。保存点里加上的锁随它释放，而前一个任务被告知这些行都锁住了。只在 PostgreSQL 上有后果；普通的读同样可能读到保存点里后来被撤销的行。
- 证据（测试输出）：`src/runtime/business_transaction_savepoint_scope_test.mbt` 在 `1a72a1b9` 上 8 块里 6 块失败；`src/runtime/business_transaction_running_read_test.mbt` 在 `fd866899` 上 5 块里 4 块失败，其中说锁住 2 行而实际 1 行；native 与 js 相同（`R/tests/savepoint-red.txt`、`R/tests/read-red.txt`）。没有失败的 3 块在修复前就成立，照实留着。`src/runtime/business_transaction_running_dispatch_test.mbt` 有一块也在 `1a72a1b9` 上失败：保存点留下一次在等下一次尝试的派发，事务照样提交（`R/tests/dispatch-before.txt`）。
- 层：runtime（`src/runtime/business_transaction.mbt`）。
- 根因（机制，而不是看得见的失败）：保存点在数据库里属于整个连接，从开到放之间连接上的一切都在它里面；作用域却只记录「有一次派发在运行」。开着的保存点没有占用作用域，回调拿到的又是同一个对象，所以分不出一次使用来自保存点的回调还是别的任务。反方向也没有记录：正在运行的读不占用任何东西。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：`src/runtime/business_transaction_scope_kept_test.mbt`。它让另一个任务在一次派发运行期间使用作用域，也让保存点被事务体留下，但没有让另一个任务在保存点开着时使用它。
- 逃逸证明（escape-proof 命令与结果）：`bash scripts/escape-proof.sh --target native|js src/runtime 1a72a1b9 'kept scope: *'` → `Total tests: 5, passed: 5`，`ESCAPE-PROOF: green`（`R/tests/savepoint-nearest.txt`）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：并发交错这一维只枚举了「派发 × 别的使用」。占用连接的操作有三种（派发、保存点、读），两两交错没有列全。
- 要补的覆盖（层、推导方法、目标文件）：runtime 包黑盒，两库。
  - `business_transaction_savepoint_scope_test.mbt`：保存点开着时，另一个任务做什么（派发、保存点、读）× 保存点怎样结束（返回、失败、取消）× `Abort` 与 `Continue`；嵌套两层；作用域的每个方法；回调留下的任务。
  - `business_transaction_running_read_test.mbt`：9 个读方法 × 在不在保存点里 × 派发与保存点；读失败、被取消、被保存点留下。
- 类别普查（修复后）：两种使用同时落在一个业务事务上。行是正在运行的，列是这时开始的。

  | 正在运行 | 派发 | 保存点 | 读 |
  |---|---|---|---|
  | 派发 | 拒绝（上一条台账） | 拒绝（上一条台账） | 拒绝（上一条台账） |
  | 保存点 | 外层拒绝；回调收到的作用域可用 | 同左 | 同左 |
  | 读 | 拒绝 | 拒绝 | 允许 |

  业务事务以外，同一个连接可以被别的任务使用的地方，逐个写在该任务的提案（`R/proposal.md` 第 4 节），本条不修。
- red-first 证明（修复后；命令与结果）：
  - `bash scripts/escape-proof.sh --target native|js src/runtime 1a72a1b9 'savepoint scope: *'` → `Total tests: 8, passed: 2, failed: 6`，`ESCAPE-PROOF: red [test-failure]`（`R/tests/savepoint-red.txt`）；在 `dce6fa90` 上 → `passed: 8`，`green`（`R/tests/savepoint-green.txt`）。
  - `bash scripts/escape-proof.sh --target native|js src/runtime fd866899 'running read: *'` → `Total tests: 5, passed: 1, failed: 4`，`ESCAPE-PROOF: red [test-failure]`（`R/tests/read-red.txt`）；在 `b7c9f6ca` 上 → `passed: 5`，`green`（`R/tests/read-green.txt`）。
  - 修复：两个提交。`dce6fa90`：回调得到自己的作用域，它开着时外层都抛 `Reentrant`，它结束就关闭；事务能不能提交、有什么在运行、保存点名的序号，整个事务只有一份。`b7c9f6ca`：有读在运行时，派发与保存点抛 `Reentrant`，不等待；读结束时它的作用域已经关闭，抛 `Aborted`，不交出读到的内容。
  - 判别：变体 P1–P13 与 R1–R7，结果与存活的见 `R/tests/variants.txt` 与 `R/proposal.md` 第 3 节。
- 最小 schema 复现（下游报告时必填）：不适用（验收时读码与探针发现）。最小 schema 在测试文件里。
- 依赖缺陷（仅 C2）：不适用。
