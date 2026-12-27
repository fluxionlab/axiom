```escaped-defect
issue: #63
tier: lightweight
mechanism: compile-validation
module: plan, engine
lanes: wbtest, pg
status: closed
fix-commit: beb420acff2af843720d9e4da49f43a9ad1482a6
```

- 现象：同一层里一条规则移除一行，另一条让新的一行（或改过的引用）指向它，而那种引用不许移除。打开应用时不问谁在先。派发时两种次序都拒绝，码却不同：移除在先答 `not_found`，指向在先答 `still_referenced`；没有写错过数据。
- 根因：启动检查据以判断的那张「每条规则凭什么、改什么」的表，没有记下写引用时要看被指的那一行还在不在；派发时的核对也没有记这一次读，所以两处都没有发觉。
- 修复：`src/internal/plan/touches.mbt` 在生行与写引用列处记下被指的那一种行，由内核填上调用者的列也算，写成空的不算；`src/internal/engine/rows.mbt` 把这一次读记进核对。
- 界线：说了 `as_read` 也不算数，被指的那一行总得还在。决策自己交出的行不在此列，它们总在规则之前。
- 回归测试：`src/internal/examples/writes/pointed_at_wbtest.mbt`
- red-first：`bash scripts/escape-proof.sh --target js src/internal/examples/writes 80ac5f57 'who* a row away*'` → `ESCAPE-PROOF: red [test-failure]`；在 72824f56 上 → `ESCAPE-PROOF: green`
