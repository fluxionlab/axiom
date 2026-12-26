# 一行被删，被当成了接手它让出的键的那一行

```escaped-defect
issue: #23
tier: lightweight
mechanism: transaction-boundary
module: engine
lanes: wbtest, pg
status: closed
fix-commit: cc2b901d
```

- 根因：一行被删时，跟着走的行也让出自己的键。预见后面的规则按这个键会找到谁时，用的是「做这件事的那一行」，而那是被删的宿主，不是接手的行。
- 后果：只会多预见，不会少：后一条按编号找跟着走的行、改它的一列，被算成改了被删的宿主的同名列。读旧值的名单因此多一条，次序也可能多要。
- 修法：`Does::takes_it`：做的事里有删除的，键只是空出来，没有接手的行。
- 回归测试：`src/internal/examples/situations/folders_wbtest.mbt` 的 `a row by whose going a number comes free is not the one that has it then`
- red-first：`bash scripts/escape-proof.sh src/internal/examples/situations 1e1f05ca 'a row by whose going a number comes free*'` → `ESCAPE-PROOF: red [test-failure]`；在修复提交上 → `ESCAPE-PROOF: green`
