# Half of a write whose error was handled was committed, and nothing derived of it followed

```escaped-defect
issue: #23
tier: full
mechanism: transaction-boundary
module: runtime
lanes: facade-e2e, wbtest, pg
status: closed
fix-commit: f61c84dd52af5f2edba3b75eeee3cfc667fdaaaa
```

本条是写面关闭任务第 55 圈的验收探针查出的（账本 N-193 (3)、N-216 (8)；`docs/write-surface-closure/evidence/cycle-55/lane-b-m06-rework-acceptor/acceptance.md` 的卡片 2）。同机制的条目用 `grep -l 'mechanism: transaction-boundary' docs/escaped-defects/*.md` 列出，连本条共 9 条；按缺陷协议第 5 节，合并时在 PR 描述里点出。

修复与跟踪：跟踪去向是写面关闭任务（`docs/write-surface-closure/`）的设计与评审账本，不开 issue、不在 issue 上评论（该任务价值判断 P-13）。

证据目录：`docs/write-surface-closure/evidence/cycle-55/lane-b-half-write/`，下文写作 `R/`。

## Escaped defect

- 症状：一次写发出不止一条语句，或者一条语句执行了而回应没有回来。应用接住错误、或者取消了等待，然后正常返回：派发成功，已经执行的语句留在库里并提交，它们的事件没有记下，依赖它们的派生值不变。
  1. SQLite 上动作用 `create_facts_batch` 建 20000 行，最后一行的 id 已经有了：19800 行提交，它们的计数没有动。
  2. 语句执行之后才报错或被取消：动作的 9 个写方法、计算上下文的 19 个写方法，每一个都这样，两种数据库都是；唯一的例外是 `lock_internal_state`，SQLite 上它不建行，不留下什么。
  3. PostgreSQL 上数据库自己报的错（如唯一约束）不留下一半，但整个事务已经不能用：应用接住了、改做别的事，提交时仍然失败。同一段代码在 SQLite 上成功。
- 证据（测试输出）：`src/write_takes_effect_whole_test.mbt` 与 `src/runtime/computation_write_whole_wbtest.mbt` 在 `a42cb0d7` 上、前者又在 `e225a67` 上，见「red-first 证明」。每个方法在每条语句上留下什么：`R/probes/survey.txt`。
- 层：runtime（`src/runtime/controller.mbt` 的 `ActionWriteContext`、`src/runtime/protocol.mbt` 的 `ComputationContext`）。
- 根因（机制，而不是看得见的失败）：一次写的原子性只由整个派发的事务保证，而上下文把错误交给应用，由应用决定派发提不提交。写方法之内没有自己的边界：语句逐条生效，事件在全部语句结束之后才算数，两者之间的失败没有人收拾。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：`src/computation_write_events_test.mbt` 的 `computation write events: the rows a failed write changed before its error was handled are propagated on SQLite`。它看到了一次更新留下一半，把「留下的一半要传播」写成期望，只在 SQLite 上跑。动作一侧没有。
- 逃逸证明（escape-proof 命令与结果）：该文件在 `a42cb0d7` 上 31 块全部通过，native 与 js（`R/tests/proofs.txt` 的 nearest 两段）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：现有测试枚举了写方法与它们成功时的事件；没有枚举「在第几条语句上、怎样停下」与「应用接不接住」。
- 要补的覆盖（层、推导方法、目标文件）：
  - 根包黑盒 `src/write_takes_effect_whole_test.mbt`，两库，经真实的派发：接口文件列出的 9 个写方法 × 每一条语句 × 没有执行、执行之后报错、执行之后被取消；正对照；撤不回去；另一个任务；超时；机密值；下游；保存点的名字；在开头与末尾被取消。
  - 白盒 `src/runtime/computation_write_whole_wbtest.mbt`，两库：接口文件列出的 19 个写方法，同样的三维；钩子为计时器写的；等到计算结束才轮到的写。计算的属主只能由框架给出，所以在白盒里造。
- 类别普查（修复后）：谁会接住一次写的错误，再让同一个事务提交。

  | 位置 | 做什么 | 状态 |
  |---|---|---|
  | 动作（`ActionWriteContext` 的 9 个写方法） | 由应用决定 | covered |
  | 计算、异步定义的函数、`async_return`、两种钩子（`ComputationContext` 的 19 个写方法） | 由应用决定 | covered |
  | `src/computations/keyed_projection.mbt` | 抢着建同一行失败后，改为读已有的 | covered：经上下文写，一次写整个撤回之后才读 |
  | 调度器代计算写的输出、幂等记录、事件行（`src/runtime/scheduler.mbt`、`controller.mbt`） | 错误向外抛，应用的代码不在中间 | 不适用 |
  | `src/computations/scoped_sequence.mbt`（换成冲突再抛，有测试）、`src/runtime/transaction_retry.mbt`、`src/runtime/retention.mbt` | 换一个事务重来，或换一种错误再抛 | 不适用 |
  | 主体擦除（`src/runtime/compliance.mbt`） | 没有接住写的错误的地方 | 不适用 |
  | 异步引擎：执行任务、触发计时器、外部过程、清理（`src/async_computations`） | 自己的事务回滚之后，在另一个事务里记下失败；或者再抛。外部过程的结算与 `outbox.mbt` 里接住的一处读有测试：`src/framework_handles_write_failure_test.mbt` | 不适用 |
  | 迁移（`src/migration`） | 回滚之后记下失败，再抛；只做模拟的总是回滚 | 不适用 |
  | 业务事务（`src/runtime/business_transaction.mbt`） | 派发失败回滚到它自己的保存点 | covered：以前的条目 |
  | 钩子直接收到的事务连接 `tx` | 应用自己发语句 | 不修：该任务的 OOS-03 |

  「不适用」的各行只读过码，逐处的位置在 `R/proposal.md` 第 3 节。
- red-first 证明（修复后；命令与结果）：
  - 三条命令，native 与 js 结果相同，输出 `R/tests/proofs.txt`（脚本 `R/tests/proofs.sh`）：
    - `bash scripts/escape-proof.sh --target native|js src a42cb0d7 'a write*'` → `Total tests: 12, passed: 2, failed: 10`，`ESCAPE-PROOF: red [test-failure]`；在 `8ee1e25e` 上 → `passed: 12`，`green`。
    - `bash scripts/escape-proof.sh --target native|js src/runtime a42cb0d7 "a computation's write*"` → `Total tests: 4, passed: 0, failed: 4`，`red [test-failure]`；在 `f61c84dd` 上 → `passed: 4`，`green`。
    - `bash scripts/escape-proof.sh --target native|js src a42cb0d7 '*nothing is left of a failed write*'`（改了期望的一块）→ `failed: 1`，`red [test-failure]`；在 `8ee1e25e` 上 → `green`。
    - 本来就成立的 2 块，守的是修复带来的风险：机密值、在写的开头与末尾被取消。
  - 第二条要在 `f61c84dd` 的检出里跑：`f70e0254` 起白盒文件读了一个新的私有字段，覆盖到修复前会编译不过。另两条在 `8ee1e25e`（测试的最后一次提交）的检出里跑。
  - 任务的基线 `e225a67` 上，同一个根包文件（去掉一块，它用的 `schedule_timer` 那时签名不同）11 块里 9 块失败，native 与 js，同一处输出。
  - 修复：上下文的读写只经过一处，`src/runtime/context_tx.mbt` 的 `ContextTx`。一次写是：保存点、各条语句、释放保存点，然后才记下事件。语句失败、任务被取消或超时，都回滚到保存点，什么也不记；回滚不成，这个事务不能提交，不论应用接没接住。同一个上下文的操作轮流进行，所以回滚带不走别的任务写的。`f70e0254` 补上一处机密值的登记；`dbed6b68` 让借期已经结束的上下文照旧先报「已关闭」。
  - 接住冲突：`f61c84dd` 之后，PostgreSQL 上接住并发冲突的派发也能提交了，而以前它会由内核重试。那是修复自己带来的退步，没有离开本分支。`909d8a90` 改正：内核自己会重来的错误（`is_retryable_runtime_error`、`is_require_serializable_retry`）接住了也不能提交，两种数据库都由内核重试；其余的错误接住了照常提交。四块测试先红后绿，PostgreSQL 上动作与计算各用一次真的 40001，输出 `R/tests/conflict-red.txt`。
  - 验收又查出四处（`docs/write-surface-closure/evidence/cycle-55/lane-b-half-write-acceptor/acceptance.md`，账本 N-226），都是修复自己带来的或没有收全的，没有离开本分支；`d012eb38` 改正，四块测试先红（`81d5163e` 的产品代码）后绿，两种数据库分开看，输出 `R/tests/rework-red.txt`：
    1. 钩子在计时器写里起了一次写，不等它就返回：外层撤回之后，那次写的行才写下，没有事件，照样提交。现在写里面的借出留下没有做完的操作，派发必定不能提交。
    2. 接住冲突之后抛自己的错误：派发不重来；钩子抛、计算接住的一种还会提交。现在抛什么都由内核重试，在哪一层接住都一样。
    3. 钩子用外层计算的上下文：一直等下去，事务与锁一直开着。现在立即被拒绝，先在排队的也是。第 55 圈又改准两次（`2026-12-24-the-engine-that-keeps-timers-is-taken-for-a-hook-of-the-application.md`）：内核自己的引擎运行时排队，不拒绝；应用的钩子一次都没有让出的，先在排队的也继续排队。
    4. `SAVEPOINT` 执行了却报错：留下同名的保存点，下一次回滚落到它，撤掉中间成功的写。现在开不成也照样撤掉，撤不掉就不能提交。
    - 为什么逃逸：1、3、4 是同一处生命周期没有收全，2 是里层与外层各记各的。测试枚举了一次写在哪里停下，没有枚举「写里面的人什么时候走、用谁的上下文」，也没有枚举开保存点那一句自己执行之后失败；冲突只试了「不接」与「接住后正常返回」。补的四块按这几维写，驱动会在语句中途让出、执行之后报错。
  - 判别：去掉每一条规则（R01–R36），每一个写方法不走这一处（M-*，28 个），结果见 `R/tests/variants.txt` 与 `R/proposal.md` 第 5 节。
- 最小 schema 复现（下游报告时必填）：不适用（验收探针发现）。最小 schema 在测试文件里。
- 依赖缺陷（仅 C2）：不适用。
