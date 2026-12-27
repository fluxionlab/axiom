# The last in a line was told from all that stand in it

```escaped-defect
issue: #63
tier: lightweight
mechanism: sql-pushdown
module: engine, land
lanes: wbtest, pg
status: closed
fix-commit: 1c7b4c969699fbcde8d0d72a8a3f0ad8342f4902
```

结果一直是对的，慢的是读多少：「最新的一条」「最早的一条」每次都把同一组的行整组读进来再挑，一组有一万行就读一万行。现在次序是行自己的整数列或时刻、条件只看行自己的几个状态时，由数据库按索引从一端取，只取够用的几行；这次派发里动过的行照旧在内存里比。条件再复杂的，仍整组读。

- 回归测试：`src/internal/engine/at_once_test.mbt` 的 `the last in a line of three hundred is found without reading them all`，SQLite 与 PostgreSQL 都做。结果对不对由 `src/internal/engine/properties_sums_test.mbt`（每次派发后与重新算的比）与 `src/internal/examples/writes/latest_wbtest.mbt`（十六个同时增、隐、显）看住
- red-first：新引擎的修复与别的改动在同一个提交里，修复前的样子是在修复后的代码上只退回这一处得到的（一律整组读）→ `red [test-failure]`，一组三行与三百行时读回的行数是 `11 != 308`；修复后 → `green`
