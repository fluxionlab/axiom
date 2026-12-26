# 顺着引用查到自己的列照常打开，读它的人把整个进程带走

```escaped-defect
issue: #63
tier: lightweight
mechanism: compile-validation
module: check
lanes: wbtest
status: closed
fix-commit: 7118345f1e4eebb4c58a580ff505e625597e6335
```

- 现象：一列写成「沿引用取上面那一行的同一列」，而上面那一行是同一种行；或者两列互相取对方。应用照常打开，第一次有人读它就一直转下去，直到栈满，进程退出。
- 根因：取来的列不存在本行，读的时候顺着它找到真正存着的那一列（`@locks.stored`）。打开时只查一列有没有算两次，没有问过这条路会不会回到自己。
- 修复：新检查 `C8.goes_round`，绕回自己的每一列各报一条。`@locks.stored` 遇到走过的列就停下，检查自己因此不会转不出来。
- 回归测试：`src/internal/examples/checks/silent_wbtest.mbt` 的 `goes_round`（取自己、互相取）与 `goes_up`（取上面写着的列、取上面再往上取来的列，照常打开）。
- red-first：`bash scripts/escape-proof.sh src/internal/examples/checks ad9b8c49 'each is opened*'` → `ESCAPE-PROOF: red [test-failure]`；在修复提交上 → `ESCAPE-PROOF: green`
