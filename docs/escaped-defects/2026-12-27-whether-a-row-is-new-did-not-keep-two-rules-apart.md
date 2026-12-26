```escaped-defect
issue: #63
tier: lightweight
mechanism: plan-inference
module: order, engine
lanes: wbtest, pg
status: closed
fix-commit: 1e715704ddc92f871948a1605690e1e11ac562a4
```

- 现象：两条没有说先后的规则都走过一批行，一条只对这次派发里新造的行做事，另一条只对原来就在的行做事。它们碰不到同一行，派发却要求写先后并中止，什么也不做。只是多要，没有写错过数据。
- 根因：动手之前判「这一行是不是这次派发造的」时，引擎对原来就在库里的行答「说不出」，两条于是都被当成会对它做事。启动检查对同一问答得出，两边不一样。
- 修复：`src/internal/engine/ground.mbt` 答这一问：这次派发造的答是，库里已有的答否。只有认不出是哪一行时仍答说不出（`src/internal/order/may.mbt`）。
- 界线：说的是整次派发，不是这一层；上一层造的行到了这一层仍算新的。认不出是哪一行的，照旧要求写先后。
- 回归测试：`src/internal/examples/situations/foreseen_wbtest.mbt`
- red-first：`bash scripts/escape-proof.sh src/internal/examples/situations 50f5859c 'what is done to new rows alone*'` → `ESCAPE-PROOF: red [test-failure]`；在修复提交上 → `ESCAPE-PROOF: green`
