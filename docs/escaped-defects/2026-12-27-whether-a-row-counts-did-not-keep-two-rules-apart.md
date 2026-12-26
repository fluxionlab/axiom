```escaped-defect
issue: #63
tier: lightweight
mechanism: plan-inference
module: plan, engine
lanes: wbtest, pg
status: closed
fix-commit: 003d7d986a879d12889ddf67c7d27524129a5212
```

- 现象：两条没有说先后的规则，其中一条的条件凭一个状态或从不改的列，那时不成立。直接写列时看得出两条不会碰，照做；写成 `谁.is_live(这一行)` 时要求写先后，派发中止，什么也不做。只是多要，没有写错过数据。条件在规则的分支里、在新行的分支里、在选哪些行的条件里，或者是写下的值，都是这样。合计的条件里没有多要，只多记了一句「凭的是改之前的」。
- 根因：动手之前判「条件那时成不成立」时，`is_live` 一律当作说不出，不去看它问的那几列。预告这条规则要问哪一行时也说不出是本行，当成任何一行。
- 修复：`src/internal/plan/in_full.mbt` 把问本行的 `is_live` 写开成对本行的列的条件，再判。哪些来历能拿来排除没有变：会变的列仍不能，不论写成哪一种。
- 界线：写不开的仍说不出，照旧要求写先后：代谁行事时下面那一层（另一行）、凭来人的声称、问起因那一行（之后可能变了）、按某一列找到的行。
- 回归测试：`src/internal/examples/situations/gone_by_who_wbtest.mbt` 三条，与 `src/internal/plan/in_full_wbtest.mbt`
- red-first：`bash scripts/escape-proof.sh src/internal/examples/situations b4d1d770 '<filter>'` → `ESCAPE-PROOF: red [test-failure]`；在修复提交上 → `ESCAPE-PROOF: green`。filter 依次为：
  - `whether an order has to be said is told alike*`
  - `a total is let be alike*`
  - `a row above is asked for alike*`
