# 没人要的数大得算不出，整次派发被拒掉

```escaped-defect
issue: #23
tier: lightweight
mechanism: error-classification
module: engine
lanes: wbtest
status: closed
fix-commit: fdbb5355582fb2009f2372c96f1c1ce22d4ca3a3
```

- 现象：「最早一条」「最近一条」取的是算式。不是末位的某一行，算出来超过整数的上限，派发就以 `Broken` 中止，什么也不写。那个数没有人要：末位的取得出，列的值也对。
- 根因：记「这一层谁动了这条队」时（`place_in_line`），把每一行的站位与取值一起算，取值算不出就整个抛出去。真正取值的地方（`pick`）只取末位的，在那里算不出才是错。
- 修复：记的时候算不出就记成空，站位照旧。末位的算不出，取的时候照样报错。
- 为什么没有测出来：溢出只测过末位的与合计的。
- 回归测试：`src/internal/examples/counted/only_state_wbtest.mbt` 第二条。
- red-first：`bash scripts/escape-proof.sh src/internal/examples/counted e6029da9 'what cannot be told*'` → `ESCAPE-PROOF: red [test-failure]`；只有前一个修复时也红；在修复提交上 → 绿。
