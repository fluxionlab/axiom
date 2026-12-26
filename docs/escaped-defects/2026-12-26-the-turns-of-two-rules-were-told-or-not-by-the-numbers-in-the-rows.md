# 写明的次序分得出、分不出先后，随行里碰巧是什么数而变

```escaped-defect
issue: #63
tier: full
mechanism: plan-inference
module: engine
lanes: wbtest, pg
status: closed
fix-commit: dc89d13d
```

- 现象：规则用 `in_turn` 写了次序。两个起因的取值恰好相同，就答「要写次序」；不同就放行。同样的声明，换几行数据就从放行变成拒绝。没有写坏数据。
- 根因：比先后时逐项比值，比完还相同就答「没有写」。于是「有没有写」由值决定，不由声明决定。同一处还有三种写法也这样：两条规则同一名次而依据的长短不同、一升一降、同一个起因而各看一列。
- 修复：先比名次。同一名次的，依据的长短与升降不同，或由同一行引起，就是没有写，不看值；其余比取值，取值相同就比起因那一行的主键（`c298a002`、`dc89d13d`）。
- 最近的现有测试：`src/internal/examples/situations/in_turn_wbtest.mbt` 的 `the turns go by a column of the row a reference leads to`，两个起因的取值总是不同。随机检验里作依据的是起因的序号，也从不相同。
- 逃逸类别与子类：B1 缺维度，两个起因的取值相同。
- 类别整改：同一条规则两个起因；两条规则同名次、不同起因；同名次、同起因；长短不同；升降不同；不看任何东西。每种各配几组不同的数，正着、倒着各列一遍，两种数据库。
- 普查（还有哪里以取值相同与否决定要不要写次序）：集合的 `order_by` 并列由主键定，一直如此；「最新」「最早」并列由主键定（`ee5f8043`）；其余判断只看声明。
- 顺带查出：测试里判断结局的函数按文字找「要写次序」，「倒过来才要求写次序」这种引擎错误的文字里也有这几个字，于是被当成普通的「要写次序」。已改成先认前一种，另有一条测试。
- 逃逸证明：`bash scripts/escape-proof.sh src/internal/examples/situations 5316b314 'where the turns are the same*'` 为 red [test-failure]；在修复提交上为 green。
