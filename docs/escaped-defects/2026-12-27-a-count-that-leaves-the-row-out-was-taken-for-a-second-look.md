# 决定看过一组行、规则又加一行以后，没有数到那一行的计数也被当成重新核对过

```escaped-defect
issue: #63
tier: full
mechanism: event-folding
module: engine
lanes: contract
status: closed
fix-commit: 147f1578ecde851844a41118aaa809ddb7a0f0db
```

- 现象：决定看过一组行，随后的规则又让这一组多出一行。只要这一组的任何一个计数在那之后被会拒绝的检查问过，派发就照常提交，哪怕那个计数按自己的筛选根本不数那一行。原有的行不合决定的筛选、被规则改得合上了，则从来不查。看过的行自己被改时也一样：换成另一个值以后，一个从来不数它的计数被问过，就算核对过。都是悄悄提交，不报错。
- 根因：「又核对过」只看问的是不是这一组的计数、问在不在后面，没有看那个计数数不数这一行；「多出一行」只看这次派发新生的行，没有看改得合上筛选的行。取最新一行、最早一行的派生列也被当成计数，它说的只是其中一行。
- 修复：记下每一行从什么时候起在那一组里、每个计数从什么时候起数到它（`Ledger::joined`、`Ledger::counts`）。只有计数与求和算数，而且问的时候已经数到那一行。看过的行被改了，问的计数还得随那一列变；改了以后数不到它、而决定时数到它的，也算，因为那个数已经因它变了。决定自己交出的行、自己给的新版本照旧不查。
- 最近的现有测试：`src/internal/engine/order_test.mbt` 的 `a decision goes by a set, and one more comes into it`：多出的都是新生的行，问的计数都数得到它。
- 把放行写成了期望的测试：`src/internal/examples/writes/said_twice_wbtest.mbt` 的 `what a decision went by is watched alike, be it a total of those who count or all of them` 对「原来不算数、被改得算数」的人写着可以不出声地进来，而同一张表里新生的人要数过才行。已改成两样都要数过。
- 逃逸类别与子类：B1 缺维度，没有枚举「问的计数数不数得到那一行」与「那一行是新生的、还是改了才合上的」。
- 类别整改：`one_more_test.mbt` 逐条写明每种情形；`one_more_random_test.mbt` 随机编三层规则、几种筛选与每层之后问或不问，该停还是该过由测试自己按每一步的状态算，并要求列出的每种情形都走到过；其中也有删掉的行、用同一个编号另做的行、一条规则做而另一条找到的行、自己又引起规则的行、一层里出去又进来的行。`src/internal/examples/situations/one_more_wbtest.mbt` 在两种数据库上写明轮到时已经不在的行与起因不在的规则。
- 逃逸证明：`bash scripts/escape-proof.sh src/internal/engine 2472751c 'one more*'` 为 red [test-failure]，8 条红 6 条，另两条守的是不许多停；`'one of them is another*'` 与 `'made up*'` 同样为 red [test-failure]。
