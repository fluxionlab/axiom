# 等的那个查询没有列进模块，应用照样打开，每次等都中止

```escaped-defect
issue: #63
tier: lightweight
mechanism: compile-validation
module: read
lanes: wbtest
status: closed
fix-commit: c778963fd4d150273536f257604652e8e96038dc
```

等待说的查询要自己列进模块。没有列时，打开时逐条拼语句的那一步把这个等待整个跳过，「只等得了一行」也就没有查；应用打开了，以后每次等都报「这不是应用打开时有的查询」。不会给出错的结果，只是用不了，而且要到第一次等才知道。

修复：打开时先看等的查询在不在模块里，不在就拒绝，写明把它列进去（`src/internal/read/unwritten.mbt`）。

- 回归测试：`src/internal/examples/writes/declared_wbtest.mbt` 的 `a wait that could never be waited refuses the application`（等一行与两行 × 列了与没列）
- red-first：`bash scripts/escape-proof.sh src/internal/examples/writes d71056dd 'a wait that*'` → `ESCAPE-PROOF: red [test-failure]`；在修复提交上 → `ESCAPE-PROOF: green`
