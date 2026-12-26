# 合计的条件写成有名字的条件时，没有预见到它会变

```escaped-defect
issue: #23
tier: lightweight
mechanism: transaction-boundary
module: engine
lanes: wbtest, pg
status: closed
fix-commit: dd0fd335
```

- 根因：`asks_line` 判断合计的条件问不问某一列时，只找按 `Line` 写的格子；`x.holds(条件)` 里条件的内容是按 `Host` 写的，被漏过。推动这个合计的规则以「没有预见到」中止，该要求写次序的也没有要求。
- 修法：`asks_of` 走进有名字的条件，按它说的是哪一行来认；各种表达式逐一列明，新增一种不写就编译不过。
- 回归测试：`src/internal/examples/situations/removed_wbtest.mbt` 的 `two go by a total and move it, whose condition has a name`
- red-first：`bash scripts/escape-proof.sh src/internal/examples/situations ae9be032 'two go by a total and move it, whose condition has a name*'` → `ESCAPE-PROOF: red [test-failure]`；在修复提交上 → `ESCAPE-PROOF: green`
