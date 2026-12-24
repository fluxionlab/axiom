# 错误里带出小数的另一种写法，与计算分组读到的机密

```escaped-defect
issue: #23
tier: lightweight
mechanism: admission-policy
module: runtime
lanes: facade-e2e
status: closed
fix-commit: 2f337f55
```

- 症状一：机密的小数 `98765.40`，用 `@debug.to_string` 打出来是 `unscaled: 9876540, scale: 2`，错误里照样留着。修在 `fdc679de`。
- 根因一：登记小数时只登记了带小数点的写法。改为连同未缩放的整数一起登记，末尾有零与没有零的都算。
- 症状二：计算用 `ComputationContext::aggregate` 按机密列分组，或取它的最大、最小、合计、平均，再把结果写进错误，错误里是明文。修在 `2f337f55`。
- 根因二：读行的方法登记见过的机密，`aggregate` 没有。计数不登记，它不说出值。
- 没有改的：条件、策略、动作、`after_dispatch`、审计、业务事务与 `Controller` 的 `aggregate`，仍是 OOS-40、OOS-44，写在升级说明第 11 节。
- 回归测试：`src/secrets_in_errors_test.mbt` 的 `secrets in errors: what an application raises in any entry point is told without them` 与 `secrets in errors: a refused delivery and a refused settlement are told without them`，机密列里加了小数，前一条加了分组。
- red-first：`bash scripts/escape-proof.sh --target native|js src 4b369a86 'secrets in errors: what an application*'` → native 与 js 都是 `ESCAPE-PROOF: red [test-failure]`，1 条，失败；失败的文字里小数与分组两种都有（测试取自 `2f337f55`）。
