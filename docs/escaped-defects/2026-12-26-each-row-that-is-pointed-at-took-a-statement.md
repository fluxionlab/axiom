# Each row that is pointed at took a statement of its own

```escaped-defect
issue: #63
tier: lightweight
mechanism: sql-pushdown
module: engine
lanes: wbtest, pg
status: closed
fix-commit: 1c7b4c969699fbcde8d0d72a8a3f0ad8342f4902
```

结果一直是对的，慢的是语句条数：决策交出的每一行若引用一条还没有读过的行，就逐条去查那一行在不在，交出四十行就多三十几条语句。现在交出的行一知道，就把它们引用的行成批读一次。

- 回归测试：`src/internal/engine/at_once_test.mbt` 的 `rows that are handed over and each point at another row: as many statements for two as for forty`，SQLite 与 PostgreSQL 都做
- red-first：新引擎的修复与别的改动在同一个提交里，修复前的样子是在修复后的代码上只退回这一处得到的（引用的行轮到时才读）→ `red [test-failure]`，两行与四十行的条数是 `14 != 52`；修复后 → `green`
- 不在这一条里：同一次派发往许多组里各加一行时，每组的单号与「最新的一条」仍是每组各发语句
