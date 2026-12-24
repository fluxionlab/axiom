# 应用改它拿到的载荷与事件，内核接着照改过的做

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: runtime, async_computations
lanes: facade-e2e, pg, contract
status: closed
fix-commit: b5fc3da9
```

本条关闭写面关闭任务账本（`docs/write-surface-closure/write-surface-closure-review.md`）的 OOS-20、OOS-38、OOS-55、OOS-59，以及 OOS-41 里提交之后的部分。载荷的只读类型在 `badb1ce2`，`Receiver` 在 `9d473f79`，其余在 `fix-commit`。`2026-12-23-values-handed-over-stay-the-applications.md` 是同一机制先前的一条：那里修的是计算与动作交进来的值、交给钩子的事务内事件；这里是请求本身与提交之后交出去的值。

## Escaped defect

- 症状：没有一条报错，但同一次派发里前后几步用的不是同一份内容。
  1. 载荷：条件按旧值放行之后改它，动作照新值写入、自动擦除的也成了另一个人，事件行上记的又是一份。提交因冲突失败而重试时，后面的尝试从改过的载荷出发，必填项没有了也照样派发。
  2. 提交后的处理函数清空它拿到的事件，后面的处理函数、`after_commit` 与副作用都看不到这次写入，副作用不运行，调用者拿到的结果也是空的。
  3. 处理函数在 `after_dispatch_context` 里写一个保留键，已经触发的计时器就改了期；清掉这个键，动作要的改期就取消了。
  4. 保留期清理、任务清理与异步结果交付之后的 `after_commit`，收到的事件带着机密列。
  5. 清理任务的回调清空它拿到的列表，报告的删除数变成 0。
- 证据（测试输出，修复之前，SQLite 与 PostgreSQL、native 与 js 相同）：
  - 动作改载荷后重试：`ann.name=ann ann.title=old bob.title=<none> {"item":"bob","who":"bob"}`，应为 `bob.name=bob ann.title=new bob.title=old {"item":"ann","title":"new","who":"ann"}`；
  - PostgreSQL 自己判出的冲突（可串行化级别）之后重试，同样写到另一行；
  - 一次派发里各函数收到的事件：第一个处理函数收到两条，此后 `after_dispatch2`、`audit2`、`post_commit2`、两个 `after_commit` 与返回结果都是 0 条，副作用没有运行；
  - `maintain_entity_retention:Item1 Item+token/5`、异步交付 `Doc+token/3`：带机密列 `token`；
  - `after_dispatch` 写保留键：`Rescheduled, row pending`，应为 `Fired, row fired`。
- 层：runtime（`InteractionContext`、`Controller` 的提交后步骤、业务事务、审计、保留期、擦除）与 async_computations（计时器读改期的地方、清理的报告、交付之后的通知）。
- 根因（机制，而不是看得见的失败）：内核接着要用的 `Map` 与 `Array` 原样交给应用，没有一处规定「交出去的是哪一份」；每个交出的地方各自决定要不要取副本、去不去机密列，漏一处就是一个缺陷。改期这个信号更进一步：它本来就放在交给应用的 `Map` 里。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：`src/hook_events_changed_test.mbt`（钩子改 `before_commit` 与传播中的事件）、`src/given_values_changed_later_test.mbt`（动作改它交进来的值）。
- 逃逸证明（escape-proof 命令与结果）：`bash scripts/escape-proof.sh src be7895e3 'what a hook does to the events*'` → `ESCAPE-PROOF: green`。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：现有测试按「谁交进来」逐项列举，没有把「内核交出去的每一样」列成一张表；载荷与提交后的一段不在其中。
- 要补的覆盖（层、推导方法、目标文件）：根包黑盒，两种库，经真实的派发、到期排空、交付与清理。`src/given_to_the_application_test.mbt`、`src/given_to_the_application_engines_test.mbt`：让每个收到东西的函数都把它改掉，看后面每一个收到什么、库里写成什么。
- 类别普查（修复后）：交给应用的每一样，对照 `src/runtime/pkg.generated.mbti` 与 `src/async_computations/pkg.generated.mbti` 里的回调与特征。

  | 交给谁 | 交出的 | 状态 |
  |---|---|---|
  | 条件、策略、动作、`after_dispatch`、审计、提交后处理函数 | 载荷与 `metadata` | covered：只读类型 `InteractionFields`，没有写的方法，取副本进来，`to_map` 每次另给一份 |
  | `after_dispatch`、`before_commit`、擦除钩子 | 事件、擦除之前的行 | covered：各一份。带机密列，因为在事务之内；按列给机密是账本 OOS-40、OOS-44、OOS-61 的事 |
  | 审计回调 | 增量、交互名、事件号 | covered：各一份 |
  | `after_commit`（派发、业务事务、保留期、擦除、异步交付、任务清理、外部过程、计时器、`recompute_time_dependent`） | 提交后的事件 | covered：全部经 `Receiver::tell`，各一份，不带机密列 |
  | 提交后处理函数、副作用 | 事件与 `after_dispatch_context` | covered：各一份 |
  | 调用者 | `DispatchResult`、业务事务里 `dispatch` 的返回值 | covered：自己的一份 |
  | 计时器引擎 | 动作要的改期 | covered：由内核自己传递，不经过应用拿得到的值 |
  | `on_tasks_deleted` | 删掉的任务 | covered：删除数在交出之前数好 |
  | 动作把机密值写进不是机密的列之后，`after_commit` 与结果里的明文 | | 不在本条：账本 OOS-41 余下的一半，与按列给机密一起做 |

- 守住它的是编译器：
  - 提交后的事件在 `src/internal/kept_events` 的 `KeptEvents` 里。`after_commit`、提交后处理函数与副作用处理函数登记时就交给同一个包的 `Receiver` 保管，`runtime` 之后拿不到原来的函数。
  - `Receiver` 只能经 `tell`、`tell_one` 调用，它们只收包着的事件，由它们为每个函数另取一份、按给定的办法去掉机密列。把没有包的数组交给它、直接调用它、取出里面的函数，在 `runtime` 里都编译不过（逐一试过）。
  - `KeptEvents::for_application` 只剩一个用处：造给调用者的结果。
  - 登记进来的钩子拆成各个方法（`RegisteredHook`），`runtime` 只在登记的那一刻经手 `&RuntimeHook`。保管的函数只引用钩子自己，不引用 `Controller`，不成环。
- red-first 证明（修复后；命令与结果）：`bash scripts/escape-proof.sh --target native|js src be7895e3 'given: *'` → 两个目标都是 `Total tests: 14, passed: 0, failed: 14.`、`ESCAPE-PROOF: red [test-failure]`，失败内容即上面的证据。其中七条属于另外两条台账：`2026-12-24-an-error-after-the-commit-is-told-as-if-nothing-was-committed.md` 与 `2026-12-24-a-list-changed-during-the-call-changes-what-the-call-does.md`。修复之后全部通过。
- 最小 schema 复现（下游报告时必填）：不适用（普查发现）。最小 schema 在测试文件里。
- 依赖缺陷（仅 C2）：不适用。
