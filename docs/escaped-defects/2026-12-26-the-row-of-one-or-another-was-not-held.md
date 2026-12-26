```escaped-defect
issue: #63
tier: full
mechanism: concurrency-race
module: locks
lanes: wbtest, pg, concurrency
status: closed
fix-commit: af30300f3e63fae0e67e8e5bdce66592d8dec4f5
```

# 「这一个，没有就那一个」是否还算数，问的那一行没有锁

- 现象：`who.is_live(id)` 里的 id 写成 `row[c].or(row[a])`。
  - 用在来人算不算数、能不能代谁行事、是谁的行这三处：问完到提交之间，另一个事务可以让他不再算数，这一次照样办成，不报错，也没有任何提示。
  - 用在规则、`needs`、定时器的 `while_`：测试里报「is asked for and the row is not held」；正式运行时会带上锁重来一次，结果是对的，只多一趟。定时器核对 `while_` 实测也走这一条：同样的声明，取时刻的次数是 3，锁住了的是 2，都到点办成。
- 影响面：
  - PostgreSQL 上，前三处是并发下悄悄做错：已经不算数的人，这一次仍然办成，存下的东西与任何一种先后都对不上，没有错误、没有记录可查。凡是用「这一个，没有就那一个」给出 id、再问他是否算数的声明都在内；id 只是一列的不受影响。
  - SQLite 上不出错：一次派发从头到尾占着数据库，另一个要等。
- 根因：推导锁的 `Lines::row_of` 按表达式的种类取行，列了六种，其余一律「没有行」。`or` 落在其余里。前三处由数据库的一条语句核对，不经过引擎核对锁的地方，所以没有人发现。
- 修复：一个 id 可能是哪几个，按表达式的种类逐种写出，没有「其余」，以后多一种就编译不过；`choose`、`or` 等的每一支都锁；答复、设置、凭据里给出的 id 在办事之前已知，按值锁。同一个包里猜锁与「会不会是多行」两处也改成逐种写出。
- 最近的现有测试：`src/internal/examples/writes/still_counts_wbtest.mbt`，它只比较问得的结果，id 都是一列。
- 逃逸类别与子类：B1 缺维度，id 是怎么来的。
- 类别整改：`one_or_the_other_wbtest.mbt` 把六处（定时器、`needs`、来人、代谁行事、谁的行、答复）与四种写法两两相乘，两种数据库各跑；PostgreSQL 上在决策里用另一个连接看那一行能不能被别人锁走，这样由数据库语句核对的地方也看得出来。
- 真并发的例子：同一份文件的 `whoever counts when he is asked about still does …`，三处各四种写法：第一个连接问完，第二个连接让他不再算数，第一个再提交；第二个必须等到提交以后。两种数据库各跑，修复前 PostgreSQL 上三处的 `or` 与「其中一个，没有就那一个」共 6 格是第二个先做完。
- 普查（这个包里「不锁」的分支）：
  - 不是 id 的表达式（是否、多少、时刻、金额、文字）：不会给出行。
  - 集合里的行：由它挂着的那一行守住。`has` 不说在哪个集合里、或问有几行：打开时就拒绝。
  - 载荷自己不是一行；来人没有自己的行时，没有东西可锁。
- 逃逸证明：`bash scripts/escape-proof.sh src/internal/examples/writes fe83715d 'whoever it may come to*'` 为 red [test-failure]。
- 真并发的那一条：`bash scripts/escape-proof.sh src/internal/examples/writes fe83715d 'whoever counts when*'` 为 red [test-failure]。
