# 两条规则各删自己宿主下的行，也被要求写次序

```escaped-defect
issue: #23
tier: lightweight
mechanism: transaction-boundary
module: engine
lanes: wbtest, pg
status: closed
fix-commit: 44e39b55
```

- 根因：`Work::foresee` 把删一行算作写它的每一列，连从不改的引用列也记进「别人可能改的列」。于是「这一行推动哪个宿主的合计」成了未知，两个不同的宿主也被当作可能相碰。而这一行要么没了，不再推动任何合计；要么还在，从不改的列就还是那样。
- 修法：从不改的列不记进去。两条删的是同一行时，由那一行本身判。
- 回归测试：`src/internal/examples/situations/removed_wbtest.mbt` 的 `two remove the rows of two hosts, going by a total of the host`，同一个宿主的仍要求写次序。
- red-first：`bash scripts/escape-proof.sh src/internal/examples/situations 44e39b55~1 'two remove the rows of two hosts*'` → `ESCAPE-PROOF: red [test-failure]`；在修复提交上 → `ESCAPE-PROOF: green`
