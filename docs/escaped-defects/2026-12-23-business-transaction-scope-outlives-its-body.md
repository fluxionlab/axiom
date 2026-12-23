# The scope of a business transaction could be used after its body and inside its own dispatches

```escaped-defect
issue: #23
tier: full
mechanism: transaction-boundary
module: runtime
lanes: contract, pg
status: closed
fix-commit: 51ca2b1e13cf123a4970c2b2161ba2d515466a64
```

本条是写面关闭任务 M-06 收尾验收的执行结论（账本 N-176、N-177 的 A、A2、B、C）。同机制的条目，连同同一天的另两条，共 4 条（`grep -l 'mechanism: transaction-boundary' docs/escaped-defects/*.md`）；按缺陷协议第 5 节，合并时在 PR 描述里点出。

修复与跟踪：跟踪去向是写面关闭任务（`docs/write-surface-closure/`）的设计与评审账本，不开 issue、不在 issue 上评论（该任务价值判断 P-13）。

证据目录：`docs/write-surface-closure/evidence/cycle-55/lane-b-m06-rework/`，下文写作 `R/`。

## Escaped defect

- 症状：`Controller::run_in_business_transaction` 把作用域借给事务体。应用留下它，就能在事务体之外派发，写入随事务一起提交：
  1. （A）事务体返回之后，在审计回调里，或在事务体启动而没有等的异步任务里。这样的派发没有经过审计回调；`Abort` 之下它失败了，事务照样提交。
  2. （A2）事务体返回时，它启动的派发或保存点还在运行，事务照样提交，那次派发写的行有一部分在里面。
  3. （B）在同一事务的一次派发里面（动作、条件、`after_dispatch`、第一阶段的钩子、`before_commit`）再派发。外层派发随后回滚时，里层的行撤销了，它的结果、审计与提交后阶段却留下来。
  4. （C）`max_retries` 为负的派发在 `Abort` 之下失败，事务没有作废。
- 证据（测试输出）：`src/runtime/business_transaction_scope_kept_test.mbt` 在 `552a16fc` 上 5 个测试块全部失败，native 与 js 相同，例如 `SQLite, audit, dispatch, Abort: dispatched; committed [PutBox,PutLate]`（`R/tests/scope-red.txt`）。修复前逐格的样子在 `R/probes/kept-before.txt`。
- 层：runtime（`src/runtime/business_transaction.mbt`）。
- 根因（机制，而不是看得见的失败）：
  - 作用域「能不能用」只由 `active` 一个标志表示，而它到提交之后才改。借出的期限应当是事务体，代码里写的却是事务。
  - 「一次派发正在运行」没有记录，所以谁来派发都接受。派发记下的结果、审计与提交后阶段放在作用域的数组里，外层派发回滚时只截回自己开始时的长度之前没有做：它假定这段时间里没有别人往里写。
  - `Abort` 的作废写在派发主体的 `catch` 里，参数的检查在它之前。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：`src/runtime/business_transaction_scope_lifecycle_test.mbt`。它断言事务提交或失败之后，作用域拒绝派发、开保存点与读。
- 逃逸证明（escape-proof 命令与结果）：`bash scripts/escape-proof.sh --target native|js src/runtime 552a16fc 'business transaction scope: *'` → `Total tests: 2, passed: 2`，`ESCAPE-PROOF: green`（`R/tests/scope-nearest.txt`）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：现有测试只在事务结束之后用留下的作用域。「在哪里用」是一维：审计回调、第一阶段的钩子、`before_commit`、`after_commit`、派发里面的各处、另一个任务，都没有枚举。
- 要补的覆盖（层、推导方法、目标文件）：runtime 包黑盒 `src/runtime/business_transaction_scope_kept_test.mbt`，两库。使用处（审计回调、提交之后、派发里面的 5 处）× 做什么（派发、会失败的派发、保存点、读、两个 `rerun_*`）× `Abort` 与 `Continue`；事务体留下的任务 4 种（返回之后才派发、正在派发、正在派发且会失败、正在保存点里）；被回滚的派发不留下它里面的东西；参数不合法的派发。
- 类别普查（修复后）：借给回调用的对象，借期结束之后还能不能写。

  | 对象 | 状态 |
  |---|---|
  | 事务的作用域 | covered：事务体返回或抛错时关闭，被取消时也是 |
  | 保存点的作用域 | covered：本条修复时与上一行是同一个对象；`dce6fa90` 起是另一个对象，保存点结束时关闭，见 `2026-12-23-savepoint-takes-back-what-another-task-wrote.md` |
  | 动作的写上下文 | 同样有缺陷，另记 `2026-12-23-action-write-context-outlives-the-action.md` |
  | `ComputationContext` | 同样有缺陷，另记 `2026-12-23-computation-context-outlives-its-callback.md` |
  | 审计上下文、`after_dispatch`、条件与副作用的上下文 | 没有写方法，`dispatch` 只抛错。读接口文件所得 |
  | 清理回调的上下文、各钩子收到的事务连接 | 交出的就是事务连接，事务结束之前都能执行语句；结束之后驱动拒绝。见该任务的提案 |
- red-first 证明（修复后；命令与结果）：
  - `bash scripts/escape-proof.sh --target native|js src/runtime 552a16fc 'kept scope: *'` → `Total tests: 5, passed: 0, failed: 5`，`ESCAPE-PROOF: red [test-failure]`（`R/tests/scope-red.txt`）。
  - 同一命令在 `51ca2b1e` 上 → `Total tests: 5, passed: 5`，`ESCAPE-PROOF: green`（`R/tests/scope-green.txt`）。
  - 修复：作用域在事务体返回、抛错或被取消时关闭（`defer`）；那时还有派发或保存点在运行，事务回滚并抛 `Aborted`；一次派发运行期间再派发，抛 `Reentrant`，什么都不写、不进审计与结果；`Abort` 之下，任何一次没有成功的派发都使事务作废，包括参数不合法与被这样拒绝的。
  - 判别：变体 S1–S5 各去掉一条，都变红，native 与 js（`R/tests/variants.txt`）。
- 最小 schema 复现（下游报告时必填）：不适用（验收时读码与探针发现）。最小 schema 在测试文件里：一个实体，五个交互。
- 依赖缺陷（仅 C2）：不适用。
