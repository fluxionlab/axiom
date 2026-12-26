# An error of the database, and time that was over, were told as something else

```escaped-defect
issue: #63
tier: lightweight
mechanism: error-classification
module: engine
lanes: contract, pg
status: closed
fix-commit: fd9289ef9a1781867a4252c48a2724326e14339a
```

引擎里四处把错误说成了别的：

- 事务的第一条语句（只有 PostgreSQL 有）、「这件事办完了没有」、「答复来晚了」三处的查询，没有把数据库的错误译成引擎自己的几种。后两处遇到死锁时，派发以「an error was raised by a dispatch」中止，不再重来；第一条语句失败时说不出是数据库的错。
- 应用自己的事务超过它说好的时间，而正好有一次派发在进行，报出的是「那次派发被切断」，不说超时。

修复：三处都经 `@run.stop_of` 翻译；超时用自己的错误带出来，先于被它切断的派发报告。提交依次是 `e33fbdba60320012d63d2b5658ea70560904d31d`、`bb57ad925060f4c0236cb0f25998e535affa5db5` 与上面的一个。引擎里直接发语句的地方逐个看过：另外两处，`store.mbt` 已经翻译，`rehearsal.mbt` 是试算，任何错都不外传。

- 回归测试：`src/internal/engine/outer_test.mbt` 的 `a deadlock or a lost connection at any statement: done once all the same`、`a deadlock at any statement of an answer that came too late: it is ended all the same, and what the database says is told`、`whatever the application makes of an error, nothing of that transaction stays`
- red-first（`AXIOM_LAYERS=1`；第一条语句只红在 PostgreSQL 上，那里才有它；其余红在先跑到的那种数据库上就停；修复后两种都绿）：
  - `bash scripts/escape-proof.sh src/internal/engine 8458df52 'a deadlock or a lost connection*'` 与 `'whatever the application makes*'` → `red [test-failure]`；
  - 答复来晚的两处：在修复后的代码上分别只退回一处，`a deadlock at any statement of an answer*` → `red [test-failure]`，`broken: an error was raised by a dispatch`；
  - 修复后都是 `green`。
