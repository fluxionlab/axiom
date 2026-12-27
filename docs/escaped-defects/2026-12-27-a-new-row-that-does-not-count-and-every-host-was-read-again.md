# 新生的行不算数，每一家的「最近一条」也重新找一遍

```escaped-defect
issue: #23
tier: lightweight
mechanism: sql-pushdown
module: engine, derive
lanes: wbtest
status: closed
fix-commit: df79554dce6f04255d174b9d839c831060bb4789
```

- 现象：「最早一条」「最近一条」带条件，一条规则生出一行，按条件不算数；它指着的那一家照样重新找一遍，一家一家地读。4 家多 4 条读，12 家多 12 条。答话没有错。删掉一行本来就不算数的，也一样。
- 根因：上一次的修复（`2026-12-27-only-the-state-was-another-and-every-host-was-read-again.md`）只在前后都有这一行时比站位，生与灭没有比；预告那一头则是前后都不算就不预告。两头又不一样。
- 修复：不再逐种情形地判「要不要跳过」，改成只问一次「哪几家的队因此变了」（`lines_moved`）：原来站在哪一家、现在站在哪一家，站位与取到的值都没变的除外。生、灭、换家、换状态都从这一处来。
- 为什么没有测出来：上一次的例子只有「已有的行换状态」。这一处是「抄 4 份与 12 份，逐处比条数」（`src/internal/trial/copies.mbt`）在原有的随机货架上照出来的，没有为它另写例子。
- 普查：引擎里按前后比的其余几处逐个看过。合计与计数两边各算各的；键的取得与放弃各写各的；集合的门前后都问。都没有「只在前后都在时才比」。
- 回归测试：`src/internal/examples/counted/only_state_wbtest.mbt` 的 `a new row that does not count is no reason to look for the last again`，1、4、12、60、150 行，四种条件；`src/internal/derive/derive_wbtest.mbt` 把有与没有、各种前后都走一遍，与另写的一份比。
- red-first：`bash scripts/escape-proof.sh src/internal/examples/counted 2f4c3d76 'a new row that does not count*'` → `ESCAPE-PROOF: red [test-failure]`；在修复提交上 → 绿。
