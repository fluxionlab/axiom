```escaped-defect
issue: #63
tier: lightweight
mechanism: plan-inference
module: order
lanes: wbtest, pg
status: closed
fix-commit: 004c1a5a65bf86ba9b87fe10a3ae49014673f9ea
```

- 现象：一条规则对某一行名下的全部子行（含新造的）改一列，另一条没有和它说先后的规则推动并且要问另一行名下的合计。新造的子行归谁要看前面写了什么，动手之前说不出。派发要求给这两条写先后并中止。只是多要，没有写错过数据。
- 根因：看新造的行时，只拿写在挑行条件里的话去看，没有带上「它是这一批里的一行」。于是归谁仍是「任何一行」，推动的合计也就成了任何一行的合计。库里已有的行一向带着这一句。
- 修复：`src/internal/order/may.mbt` 在新造的行归谁说不出时，按这一批所属的那一行看。它若不属于这一批，这条规则本来就不对它做事。
- 界线：这一批属于谁也说不出时不带这一句，照旧要求写先后。
- 回归测试：`src/internal/examples/situations/foreseen_wbtest.mbt`
- red-first：`bash scripts/escape-proof.sh src/internal/examples/situations 1e715704 'a new row that is one of a set*'` → `ESCAPE-PROOF: red [test-failure]`；在修复提交上 → `ESCAPE-PROOF: green`
