# 行可以由不是那类人做出来，那时本该留空，却整次派发中止

```escaped-defect
issue: #63
tier: full
mechanism: error-classification
module: engine
lanes: wbtest, pg
status: closed
fix-commit: 78f8e7a05929ebbdcf163293d2f16a653d960687
```

- 现象：`may_caller` 声明「这一列记谁在调用，不是那一类人做的就为空」。实际只要没有那一类的人在调用，系统、另一类人、计时器、回信做出的行都以「nobody of that kind is calling」中止。启动检查 C15 还叫人改用它。
- 根因：引擎填这一列时，找不到那一类的人就一律中止，没有看这一列可不可以为空。
- 修复：找不到时，可为空的列写空，不可为空的照旧中止（那种应用启动时已被 C15 拒绝）。
- 最近的现有测试：`src/internal/examples/own_callers_wbtest.mbt` 的 `a row that a rule makes is stamped only where one of that kind calls`：只问启动检查放不放行，没有派发过。
- 逃逸类别与子类：B3 层次不对。缺的是派发这一层：用到它的四个例子文件都只看检查与清单。 声明侧按程序列出每个函数、可选参数与可选值，标出有没有派发过的例子，没有的补在 `src/internal/examples/seldom`。
- 类别整改：同上，这一处就是按程序补例子时查出来的。
- 新增测试：`src/internal/examples/writes/nobody_wbtest.mbt`：那一类人发起、她发起时规则生的行，记她；另一类人、系统、回信、计时器做出的，为空。同一行还带一项说是这一列那个人的个人数据，为空时照样写得进去，清单里写明注销够不到。
- 逃逸证明：`bash scripts/escape-proof.sh src/internal/examples/writes f263dff8 'who made a row is empty*'`，native 上 SQLite 与 PostgreSQL 各红一条，js 上 PostgreSQL 一条红，都是 red [test-failure]；修复提交上绿。
