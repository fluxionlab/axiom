# 写明先后又写同一个常量的两条规则，有第三条等它们时只记了前一条

```escaped-defect
issue: #63
tier: lightweight
mechanism: event-folding
module: engine
lanes: wbtest, pg
status: closed
fix-commit: aa699f277bed0bd9d9f78ef602563feec0a93ffe
```

- 现象：两条规则写明了先后，把同一格写成同一个常量。没有别人要等它们时，变更记录里两条都在；有第三条读这一格、排在它们后面时，只记了前一条。行里的数没有错，错的是「谁改的」。
- 根因：有人等时两条一前一后做，后一条看到的已经是它要写的值，没有改动，也就没有留下归属；没人等时两条各从层初做，都有改动。
- 修复：后一条写的是写明的常量或转到的状态，看到的已经是这个值，而层初不是，就照它也做过来记。层初已经是这个值的，仍不记。
- 回归测试：`src/internal/examples/writes/by_whom_wbtest.mbt`；`src/internal/engine/changes_test.mbt` 的随机派发按同一条规矩核对。
- red-first：`bash scripts/escape-proof.sh src/internal/examples/writes f8ec8a58 'of two that write the same in turn*'` → `ESCAPE-PROOF: red [test-failure]`；在修复提交上 → `ESCAPE-PROOF: green`
