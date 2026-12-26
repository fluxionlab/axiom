# A batch took a statement of its own for every row with a timer and every request

```escaped-defect
issue: #63
tier: lightweight
mechanism: sql-pushdown
module: land
lanes: wbtest, pg
status: closed
fix-commit: 1c7b4c969699fbcde8d0d72a8a3f0ad8342f4902
```

结果一直是对的，慢的是语句条数：改同样几列的行本来合成一条语句，行带着计时标记时却逐行改；要发给外部系统的请求也逐条登记。一批四十行就是四十几条。现在两种都按组写，每组一条。

- 回归测试：`src/internal/land/statements_wbtest.mbt` 的 `rows with a timer take as many statements for forty as for two`、`what is to be sent takes as many statements for forty rows as for two`，SQLite 与 PostgreSQL 各一条
- red-first：新引擎的修复与别的改动在同一个提交里，修复前的样子是在修复后的代码上只退回这一处得到的（带计时标记的行不进合并；请求每批一条）→ 四条都是 `red [test-failure]`，两行与四十行的条数是 `4 != 42`、`3 != 41`（PostgreSQL 各多两条）；修复后 → `green`
