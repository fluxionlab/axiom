```escaped-defect
issue: #63
tier: lightweight
mechanism: compile-validation
module: check
lanes: wbtest
status: closed
fix-commit: eaddf318a5dd86ee1a5b66bad7b456a9382cf70a
```

- 现象：查找得来的列，沿引用走到上一级的同一列（或者两列互相查找），声明检查放行。打开应用时栈溢出，进程直接退出。
- 根因：检查只看查找的每一步是不是引用、最后一列类型对不对，没有看它会不会绕回自己。凡是要顺着查找的来路走到底的地方因此走不完。
- 修复：`src/internal/check/silent.mbt` 从每一个查找列出发，沿它读到的列往下走；回到自己的拒绝，话里写出绕的是哪几列。
- 界线：查找到另一个查找列、查找到同一实体的另一列、查找到计数列都照旧放行。
- 回归测试：`src/internal/examples/checks/round_wbtest.mbt`
- red-first：`bash scripts/escape-proof.sh src/internal/examples/checks 2107141d` → `ESCAPE-PROOF: red [test-failure]`；在修复提交上 → `ESCAPE-PROOF: green`
