# 前一条把新行改成另一个键，后一条按这个键找它，派发以「没有预见到」中止

```escaped-defect
issue: #23
tier: lightweight
mechanism: transaction-boundary
module: engine
lanes: wbtest, pg, fuzz
status: closed
fix-commit: f9e2ff35
```

- 根因：`Guess::look` 收集「前面的规则给了这个键的行」时，只到库里读这一行；这一层里新生的行读不到，就跳过了。后一条做的时候找到了它，写的格不在预见之内，整次派发中止（不会写错）。
- 修法：这样的行在前面各条新生的行里找。
- 回归测试：`src/internal/examples/situations/who_has_the_key_wbtest.mbt` 的 `one looks for the number that another has given to a new row`
- red-first：`bash scripts/escape-proof.sh src/internal/examples/situations fe83715d 'one looks for the number that another has given*'` → `ESCAPE-PROOF: red [test-failure]`；在修复提交上 → `ESCAPE-PROOF: green`
