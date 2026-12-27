```escaped-defect
issue: #63
tier: lightweight
mechanism: compile-validation
module: plan
lanes: wbtest, pg
status: closed
fix-commit: 72824f563d444c58275d2e6b8976d42eea3d9be3
```

- 现象：同一层里两条规则按同一个键找一行，找不到就各生一行，两条都说自己凭的是以前有哪些行（`as_read`）。应用打得开，派发时以「生出的行与另一条生的同号」中止，什么也不做。
- 根因：启动检查把 `as_read` 当成两条互不相干的理由。可是找不到才生的那一行会占住这个键，别的规则刚生的不能当没看见；一句话就写成「找到或生」的（`or_born`）已经这样处理，分成「按键找」与「找不到时生」两步写的漏了。
- 修复：`src/internal/plan/touches.mbt` 对后一种写法同样不认 `as_read`，照样要求写明谁在先；写上以后第二条找到第一条生的那一行。
- 回归测试：`src/internal/examples/writes/pointed_at_wbtest.mbt`
- red-first：`bash scripts/escape-proof.sh --target js src/internal/examples/writes 80ac5f57 'whoever makes what he has not found*'` → `ESCAPE-PROOF: red [test-failure]`；在 72824f56 上 → `ESCAPE-PROOF: green`
