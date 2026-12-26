# 一百多行各带一个码就多问一次，一页记录多写一次，一批锁也多要一次

```escaped-defect
issue: #63
tier: full
mechanism: sql-pushdown
module: read
lanes: wbtest, pg
status: closed
fix-commit: 096edcaf0214423b22af6c5a762b7ad1f876f3a4
```

- 现象：结果都对，只是语句数随行数变，而一次派发发多少条语句只该随层数与规则数。
  1. 载荷里每一行各带一个值去对「这一行是不是他的」，每 100 个不同的值就多问一次：1 行问 4 次，150 行问 5 次。
  2. 查询把看过什么记下来，每 200 条记录多写一次。看见一行可以记好几条，所以一页 150 行就写了两次。
  3. PostgreSQL 上一批钥匙或门，有的排在已经拿住的前面、有的排在后面时，「试一次」与「等」各要一条；只有一行时只会是其中一种，所以 1 行锁 2 次，20 行锁 3 次。
- 根因：前两处一条语句装多少是按「值」和「记录」定的，没有按行数算；第三处把两种要法当成两件事，没有看到一行时只有一种。
- 修复：前两处改成 200 个值、1000 条记录一条语句。第三处在 `src/internal/hold`（词表里没有这个包），两种要法合成一条语句：先试排在前面的，都试到了才按次序等其余的；有一把没试到就不等，立刻说「再来」，与原来一样。合成时头一版会先等完再说，由 `d046f684` 改正，两条测试都先红过。
- 最近的现有测试：`src/internal/examples/counted/counted_wbtest.mbt` 的 `seats in so many lines, each with a check of what the row it names points at`（各行带的值相同）与 `a page of a list`（不记录）；`src/internal/hold/many_wbtest.mbt` 数过行锁，没有数钥匙。
- 逃逸类别与子类：B1 缺维度，没有枚举「每行带的值各不相同」「一行记好几条」「一部分试、一部分等」。
- 类别整改：把发语句的地方逐处列过，只这三处随行数变。`counted/shown_wbtest.mbt` 对三处各数 1、20、150，另数 200、400、600 行与 500、1000、1500 行，写明再多时每段多一条；`hold/many_wbtest.mbt` 两条测试写明钥匙与门哪些只试、哪些等、试不到时不等。
- 逃逸证明：`bash scripts/escape-proof.sh src/internal/examples/counted 6158d8ff` 分别加 `'lines that each*'`、`'a page of which*'`、`'rows of which no two*'`，三条都是 red [test-failure]。
