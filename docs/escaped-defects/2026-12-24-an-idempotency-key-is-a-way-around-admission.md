# An idempotency key is a way around admission

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: runtime
lanes: contract, pg, concurrency, facade-e2e
status: closed
fix-commit: 357b384d
```

写入模型评审发现，登记为 OOS-100。

## Escaped defect

- 症状：派发带的幂等键以前用过，就直接交回上次的结果。
  - 乙用了甲的键：没过准入就拿到甲的结果；自己的事没有办，返回却是成功。
  - 同一个人、同一个键，载荷不同：第二笔悄悄丢掉。
- 证据（`8efb21c1`，native 与 js，SQLite 与 PostgreSQL）：见下面的 red-first 证明。
- 层：runtime（`Controller::dispatch`、业务事务里的派发、`dispatch_event_source`）。
- 根因：幂等记录只由命名空间与键的文本认出，没有记是谁、什么载荷；查记录排在准入之前。
- 最近的现有测试：`src/runtime/pg_transaction_protocol_test.mbt`、`v2_replica_telemetry_blob_test.mbt`、`src/mesh_reference_archetype_test.mbt`。它们重发时就用了另一份载荷，并把「重放」写成预期；没有一条用两个人。
- 逃逸类别与子类：C3 需求未定义。
- 类别依据：测试走到了这条路，而重放要不要看是谁、看载荷、过准入，没有哪里写过。规则现在写在升级说明第 3.3 节。

## 修复

- **调用者并入键。** 存的键写成 JSON，所以哪两个名字与键拼起来都不会相同。它只在 `idempotency_key_of` 一处拼，占位、收尾、同一事务里擦除时要留下的那一行都用它。各种派发各占一类，两两不相撞：

  | 谁发的 | 键里除 `key` 之外 |
  |---|---|
  | 一个人发的交互 | `user` |
  | 系统的一部分（内部凭证）发的交互 | `system` |
  | 系统的一部分代一个人发的交互 | `system`、`user` |
  | 没有名字的调用者发的交互 | 什么都没有，彼此算同一个 |
  | 事件源的通知 | `source` |
  | 事件源的通知，关于一个人 | `source`、`user` |
  | 到期触发器派发的目标 | 不看键，不留记录：由租约与同一个事务里的记号保证 |
  | 外部过程的了结 | 同上：由那一次尝试的围栏保证 |

  来源总要有自己的标记：同名的交互与事件源在默认的作用域下就共用命名空间，没有标记时，调用者先占住键，真的通知就被吞掉。
- **不同的交互或来源共用一个键，仍然可以**：只有声明了同一个命名空间（`CustomScope`，或相同的 `idempotency_interaction_key`）才会，声明的意思就是它们是同一件事的几个入口。所以交互名不进摘要。
- **载荷的摘要存进结果。** 不同就报 `PayloadMismatch`，不带上次的任何内容。别人看不见没有提交的占位，所以摘要随结果一起存就够，表不用加列。
- **机密不进摘要**：声明为机密的载荷项、名字与机密列相同的项，以及别的项里带着的机密，去掉的规则与存结果时相同。同行存盐挡不住穷举，内核里也没有可用的密钥。代价是只差机密的两笔算同一笔，写进升级说明。摘要只取决于这次派发自己的上下文，不受业务事务里别的派发带来的机密影响。
- **2026-12-25 改：机密只按声明不进摘要。** 上一条把机密的值从别的项里也抹去：`text="order 1234", pin="1234"` 之后同键发 `text="order 9876", pin="9876"`，两份的摘要相同；JSON 里与机密同名的键不同，也一样，第二笔算成重放，悄悄不办。现在不进摘要的只有载荷里声明为机密的项与列，与事件行里不存的是同一份（`PayloadSecrets`）；读不懂的实体在算摘要之前就以 `InvalidPayload` 拒绝。回归测试、红证明见 `2026-12-25-a-value-that-is-also-a-secret-is-taken-out-of-what-is-worked-with.md`。
- **准入在前。** 键命中时也先过准入。准入没过，而这一笔以前办成过，报 `AlreadyDone`，不交回结果，不管条件处理函数是用 `AdmissionDenied` 还是 `ActionRejected` 说不准：第一次执行常常自己改掉了条件所看的状态，只报 `AdmissionDenied` 会让调用者以为没有办成。只对认得出的调用者这样说：什么名字都没有的，拿着键的可能是任何人，仍报原来的拒绝。准入途中出的故障（`Driver`、`Storage`、`ConcurrencyConflict`、`RetryableWriteConflict` 等）不是拒绝，原样交出：换成 `AlreadyDone` 会挡掉自动重试；PostgreSQL 上语句失败之后事务已经作废，再去查只会盖住原来的错误。动作自己的拒绝不在此列：那一次没有办成。`Internal` 的交互没有凭证就拒绝，这一道在事务之前，也不用查：它只看凭证在不在，办成过的那一笔原样重发时凭证还在，不会被它拒绝。
- **独立检查查出两处，在 `b8759641` 里改。** 第一版里，事件源的上下文带 `user_id` 时键里没有来源的标记，同名的交互仍能占住它；按「每一种派发各占一类」，系统代一个人发的与这个人自己发的也分开了，以前是同一条记录。键的主人是发起的一方：若共用，一个人先用猜到的键发一次，系统的那一笔就不办了，与事件源的通知被吞是同一种错。代价是同一件事先由一方发、再由另一方重试，会办两次。第一版只认 `AdmissionDenied`，条件处理函数用 `ActionRejected` 拒绝时，办成过的重试得不到 `AlreadyDone`。`b8759641` 又放得太宽，`Storage`、`ConcurrencyConflict` 这样的故障也换成了 `AlreadyDone`，在 `f524f243` 里收窄。
- 交互与事件源原来各有两份重放的代码，现在共用 `replay_or_claim`。
- 存的键现在是 JSON，擦除按文本找主体时，多找一次 JSON 里的写法（名字里有引号或反斜线的）。

**测试**：`src/idempotency_key_of_whom_test.mbt`，十五条，每条都在 SQLite 与 PostgreSQL 上跑：别人的键；拼起来会相同的名字与键；换了载荷；重试时准入不再成立；来源的键；机密不进摘要，native 与 js 的摘要相同；同时两次（同一笔、两个人、两份载荷）；条件看的正是动作要改的行时同时发三次（有行锁与没有）；没有名字的调用者与来源；没过准入的重试，全库每一张表的每一行都与之前相同；业务事务；擦除；八种发法两两不相撞；两种处理函数各用五种说法拒绝，各出三种故障，由认得出的与没有名字的调用者各重试一次。`src/timer_target_runs_once_test.mbt` 与 `src/settled_process_not_run_again_test.mbt` 各加一条：触发器不看键（守得住，见下表），外部过程了结之后没有记录（了结不经过派发，由构造保证，这条只是写明，没有可以改坏它的一处）。另有五处旧用例改成新规则。

**red-first 证明**

命令是 `bash scripts/escape-proof.sh --target <t> src <ref> "idempotency key:*"`，修复前 `8efb21c1`；并入 `main` 之后在 `e15253be` 上再做一次，native 与 js、连着 PostgreSQL，结果相同。每条测试先跑 SQLite 那一半，修复前红的就红在那里，PostgreSQL 那一半没有走到；只有 `of two at once…` 的第一种情形修复前就对，走过了两种库。

| 测试 | 修复前 | 修复后 |
|---|---|---|
| `a key another caller has used…` | red：`"replayed 2" != "denied"` | green |
| `no two callers have a key in common…` | red：另一个调用者得到 `replayed 1` | green |
| `a key used with another payload…` | red：`"replayed 2" != "PayloadMismatch"` | green |
| `a dispatch made again is admitted again…` | red：第二个人得到 `replayed 2` | green |
| `the key of a report belongs to its source` | red：`"replayed 1" != "PayloadMismatch"` | green |
| `a secret of the payload is not in what is kept of it` | red：没有摘要 | green |
| `of two at once with one key…` | red：两个人只办成一个 | green |
| `what a person dispatched is not kept…` | red：擦除之后那一行还在 | green |
| `a caller without a name cannot take the key of a report` | red：真的通知得到 `"replayed 1"` | green |
| `one that is not admitted leaves nothing…` | red：没过准入的得到 `replayed 2` | green |
| `a dispatch made twice at once is done once…` | red：没有 `AlreadyDone`，总是重放 | green |
| `a secret of another dispatch…` | green | green；把已知的机密都用来算摘要时是 red |

后加的五条，除注明的以外修复前是 `4ba2850d`。结果都来自 SQLite，native 与 js 相同；修复前的这一遍，在 PostgreSQL 上只有 native 的 `no two kinds…`、`in whatever words…`、`what is sent…` 用 `escape-proof.sh` 重做过，结果相同，其余在 PostgreSQL 上没有重做：

| 测试 | 修复前 | 修复后 |
|---|---|---|
| `no two kinds of dispatch have a key in common` | red：系统代 `ann` 发的（两种）、来源关于 `ann` 的，都得到 `replayed 1` | green |
| `a dispatch that is done is told so, in whatever words…` | red：以 `ActionRejected` 拒绝的，重试得到 `ActionRejected` | green |
| `a failure to find out whether a dispatch is admitted…` | red（`6a8efe2d`）：`Storage` 的故障得到 `AlreadyDone`；在 `4ba2850d` 上 green | green |
| `what is sent as the trigger would send it…` | green | green；触发器也看键时是 red |
| `settled process: it neither looks for an idempotency key…` | 没有跑 | green，由构造保证 |

两张表里，修复前是 green 的不是红证明：修复前没有它们要守的东西（载荷摘要、故障与拒绝之分），或者本来就对。能证明它们守得住的，是表里写明的改坏之后变红。

**类别普查**：「以前做过，就不再做」的地方，认不认得出是不是同一件事。

| 哪里 | 状态 |
|---|---|
| `Controller::dispatch`、`dispatch_internal` | covered |
| 业务事务里的派发 | covered，走同一个函数 |
| `dispatch_event_source` | covered |
| 到期触发器派发的目标 | 不看键，见 `2026-12-24-a-target-that-was-put-off-never-runs-again.md` |
| `settle_external_process` 重复回答 | 原来就对：按围栏认，第二次得到 `AlreadySettled`，调用者看得出 |
| `Entity.identity` 相同的建行 | 不属于：声明的意思就是看到已有的那一行 |

**没有做的**：摘要里有个人信息（PII）的载荷项，内容少的可以试出来；擦除一个人时，这个人派发的、以及键或结果里提到这个人的行整行删掉，别人派发、只在载荷里提到这个人的，摘要会留下。键取自机密的载荷项时，键的原文仍存在表里，与以前相同，另有登记。读代码看到的：带幂等键的 `Get` 重放时 `data` 是空的，也不看 `query`，与以前相同。机密的值也出现在别的文本项里时，那里的也去掉，文本不同的两份载荷可能算成同一笔：随后修。
