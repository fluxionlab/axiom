# A check of the payload went by a row that was not held

```escaped-defect
issue: #63
tier: full
mechanism: concurrency-race
module: engine, locks
lanes: wbtest, pg, concurrency
status: closed
fix-commit: 3bcd25bb43f49992d155b4dcfa84cbd39392a56d
```

## Escaped defect

- 症状：交互的 `checks` 可以顺着 `arg_row` 指的行读它的列，例如「这张券还没有用过」。几个调用同时来，都看到「还没有用过」，于是都办成。同一个原因还有两个不必并发就出现的错：已经办过的请求再发一次，答的是作者的拒绝，而不是当时的结果；别人的行，答的是 `checks` 的拒绝，而不是 `not_found`，等于告诉外人那一行用过没有。
- 证据：`8458df52` 上，PostgreSQL，三个调用同时用同一张券，20 轮里 20 轮三个都办成。两个调用各用一张、又各看对方那一张，20 轮里 19 轮两个都办成。
- 影响：凡是 `checks`（交互的，或载荷里记录的）读到行的声明。
- 层：engine（`src/internal/engine/step.mbt` 的 `asked`，`payload.mbt`）与锁计划（`src/internal/locks/lines.mbt`）。
- 根因：有两处，只改一处不够。一、`checks` 只在拿锁之前问一次，拿到锁之后没有再问。二、锁计划以为 `checks` 里说到的载荷叫 `Event`，其实叫 `Host`，所以它读的行没有算进去；记录里的 `checks` 完全没有算。
- 修复：全部 `checks` 都在锁内问，在发起者资格、已办过、归属之后，只有这一遍作数。锁前只问那些只看载荷的，为的是早点拒绝。它们读的行都算进锁计划，按共享锁持有。
- 最近的现有测试：`src/internal/engine/properties_rows_test.mbt` 的 `whichever lock the plan forgets, the dispatch says so and does nothing`。
- 逃逸证明：`bash scripts/escape-proof.sh src/internal/engine 8458df52 'whichever lock the plan forgets*'` → `green`。
- 逃逸类别与子类：B2 缺实例。
- 类别依据：那条测试逐条拿掉计划里的锁，办法是对的；但没有一个例子的 `checks` 读到行，计划里本来就没有这条锁，也就无从拿掉。另外，测试时「读了会变的列而没有持有这一行」的核对只看有没有锁，不看强弱；只为「不许删」而持有的行也算数。现在要求至少是共享锁。
- 类别普查（一次派发里，拿锁之前判过、又依赖会变的格的东西）：

  | 判什么 | 锁内有没有再问 | 状态 |
  |---|---|---|
  | 发起者的资格 | 有，`read.admit` 问两次 | covered：`the lock on whoever asks is missed when the plan forgets it` |
  | 是不是已经办过（`once`） | 先拿这个键的锁，再查 | covered：`the same thing asked twice at once is done once, and told twice` |
  | 归属（`mine`、`fits` 等） | 只在锁内问 | covered：锁由 `whichever lock the plan forgets*` 逐条核对 |
  | 看过的版本（`seen`） | 只在锁内比 | 原来没有例子，added：`postgres: the version he has looked at is compared with that of the row as it is held` |
  | `needs` | 只在锁内问 | 原来没有并发的例子，added：`postgres: what is needed is asked of the row as it is held` |
  | 交互的 `checks` | 没有 | added：下面四条 |
  | 记录里的 `checks` | 没有 | added：`so it is with a check in a record of the payload` |
  | 大对象是不是他交来的 | 归属不会变；是不是将被清走，写入时在锁内再问 | covered：`a large object in a payload has to be his` |
  | 外部过程的答复落在哪一组规则 | 有，不同就重来 | covered：`one answer told twice at once is done once` |
  | 收到的事是不是已经了结 | 有 | covered：`postgres: two processes that are told the same thing at once do it once` |
  | 定时器还到不到点 | 只在锁内问 | covered：`postgres: two that see the same timer: it goes off once` |

- red-first 证明（`AXIOM_LAYERS=1`）：在修复提交 `3bcd25bb` 的检出里运行 `bash scripts/escape-proof.sh src/internal/examples/writes 8458df52 '<名>'`，四条都是 `red [test-failure]`，在目标断言；修复后 native 与 js 都 `green`。之后的提交给这个包加了测试用的导入，在 `8458df52` 上编译不过，所以要在那个检出里跑。

  | 测试（`src/internal/examples/writes/check_through_wbtest.mbt`） | 修复前 | 红在 |
  |---|---|---|
  | `a check that reads the row it names is asked of the row as it is held: of three at once one goes through` | 20 轮都是 `done, done, done` | PostgreSQL |
  | `a row that is only looked at by a check stays as it was found: of two at once, each using what the other looks at, one goes through` | 19 轮 `done, done` | PostgreSQL |
  | `so it is with a check in a record of the payload` | 19 轮 `done, done` | PostgreSQL |
  | `a check that reads a row comes after whose it is and after what was done already` | `used_up`，应为已经办过 | SQLite |

  SQLite 上写事务本来就一个接一个，前三条在修复前就是绿的。另有一条不靠快慢的：`postgres: what a check has found before it could hold the row does not count`，由另一个事务先改了那一行，等派发排在它后面再提交。
- 最小 schema 复现：在测试文件里。
- 依赖缺陷（仅 C2）：不适用。
