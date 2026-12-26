# 行已经在，却因为「新生的话给什么值」算不出来而中止

```escaped-defect
issue: #63
tier: full
mechanism: event-folding
module: engine
lanes: wbtest, pg
status: closed
fix-commit: 7cef1b0f
```

- 现象：规则按键「有则取、无则生」（`or_born`），给新行的值要读另一行，而那一行已被排在前面的规则删掉。要找的行明明在，用不着新生，派发却以「读了已经没有的行」中止。没有写坏数据。
- 根因：先把新行的各列都算出来，再去找有没有这一行。
- 修复：找不到、真的要生的时候才算。同一件事的另一种写法（按键找，找不到就生）本来就是这样。
- 最近的现有测试：`src/internal/examples/situations/made_sure_wbtest.mbt` 的 `two that make sure of one row, each in its own way`，给新行的值都是常量。
- 逃逸类别与子类：B1 缺维度，给新行的值要读别的行，而那一行没有了。
- 类别整改：`shelves_wbtest.mbt`：行在的一份得到改过的行，行不在的一份仍以同样的理由中止。
- 逃逸证明：`bash scripts/escape-proof.sh src/internal/examples/situations ac041119 'what a row would be born with is asked*'` 为 red [test-failure]；在修复提交上为 green。
