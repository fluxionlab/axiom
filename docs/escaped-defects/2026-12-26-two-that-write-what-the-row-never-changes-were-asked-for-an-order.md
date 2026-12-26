```escaped-defect
issue: #63
tier: lightweight
mechanism: plan-inference
module: engine
lanes: wbtest, pg
status: closed
fix-commit: 0cb1e8d5
```

- 现象：两条规则把同一行自己的一个从不改的列写进同一格，值必定相同，仍要求写先后。只是多要，没有写错过数据。
- 根因：判「写的是同一个常量」时，只认载荷的值与载荷所指的行上从不改的列，不认被写的这一行自己的。
- 回归测试：`src/internal/examples/situations/unsaid_wbtest.mbt` 中的 `two that write the same, or that add`
- red-first：`bash scripts/escape-proof.sh src/internal/examples/situations d8351e31 'two that write the same, or that add'` → `ESCAPE-PROOF: red [test-failure]`；在修复提交上 → `ESCAPE-PROOF: green`
