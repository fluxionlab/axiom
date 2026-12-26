# 内核自己的表被整张读

```escaped-defect
issue: #23
tier: lightweight
mechanism: plan-inference
module: runtime
lanes: wbtest, pg
status: closed
fix-commit: 16fa1867
```

- 症状：有三处语句没有索引可走。每个到点的定时器要问「这一行有没有没了结的事」，把 `_Trouble_` 整张读一遍；同一个请求先前收到过什么，把 `_Received_` 整张读一遍；擦除一个人时，删 `_Personal_` 的那条在 PostgreSQL 上整张走一遍。表小的时候看不出来。
- 根因：两处没有建索引；擦除那条写成了相关的 `EXISTS`，数据库从外层整张表开始。
- 现在的做法：`_Trouble_` 加 `row_id, at, due` 的索引，`_Received_` 加 `host_id, name, at, id` 的索引（只收有主的）；删除改成先找出他的那几项，再按主键删。
- 为什么没有测出来：先前查过一次「有没有整张读」，在 PostgreSQL 上是把参数当作空值交给 `EXPLAIN`，数据库把等于空值的条件直接算成不成立，什么也不扫，所以什么都没报。
- 补的覆盖：`src/internal/trial/paths.mbt` 收下一个测试里发出的每一种语句，用通用计划去问数据库会不会整张读；`src/internal/examples/counted` 的每条测试结束时都查，新增一种语句自动进去。这一查本身有一条测试：七种写法，有索引可走的不报，没有的都报。
- Red-first：去掉 `_Trouble_` 的那个索引，`each timer that goes off` 变红，报出整张读的表与语句。
