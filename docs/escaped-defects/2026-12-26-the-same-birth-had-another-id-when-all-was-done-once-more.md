```escaped-defect
issue: #63
tier: lightweight
mechanism: plan-inference
module: engine
lanes: wbtest, pg
status: closed
fix-commit: 9cb42455
```

- 现象：测试里倒过来再做一遍时，两条规则让同一行进入某状态并附带生一行，由另一条先做到，新行的 id 就是另一个；「最新」「最早」所依据的列并列时按 id 取，两遍取到的不同，误报 ORDER-SHOWS。按同一个键保证有一行的两条规则也这样。
- 根因：一次出生的名字里写着是哪条规则生的。
- 回归测试：`src/internal/examples/situations/newest_wbtest.mbt` 中的 `of those that are alike the last is told by the ids, and that shows no order` 与 `a row that two rules make sure of has the same id whichever makes it`
- red-first：`bash scripts/escape-proof.sh src/internal/examples/situations b74d2750 'a row that two rules make sure of*'` → `ESCAPE-PROOF: red [test-failure]`；在修复提交上 → `ESCAPE-PROOF: green`
