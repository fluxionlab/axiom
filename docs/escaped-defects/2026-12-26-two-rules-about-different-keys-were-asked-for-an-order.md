# 有关不同键的两条规则也被要求写次序

```escaped-defect
issue: #23
tier: lightweight
mechanism: transaction-boundary
module: engine
lanes: wbtest, pg
status: closed
fix-commit: f9e2ff35
```

- 根因：`Guess::rekeys` 预见「这一行让出或得到哪个键」时，凡键列被写就记成任何键；库里还没有的行也一样。于是「2 号改成 3 号」与「1 号加一，没有就生一行」被要求写次序，而两者碰不上。
- 修法：按键找到的行，让出的就是那个键；改成的键按整支做完之后的各键列算，各列的值与出生的值用同一个判定（`Guess::given`）。没写先后的另一方可能写其中一列的、只做加法的，仍当作任何键。改成原来那个键的不算改。
- 回归测试：`src/internal/examples/situations/who_has_the_key_wbtest.mbt` 的 `two that have to do with different numbers do not meet`、`a key of two columns, which are written together or each by another`
- red-first：`bash scripts/escape-proof.sh src/internal/examples/situations fe83715d '<filter>'`，filter 为 `two that have to do with different numbers*` 与 `a key of two columns*` → 都是 `ESCAPE-PROOF: red [test-failure]`；在修复提交上 → `ESCAPE-PROOF: green`
