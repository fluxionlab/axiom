# 只换了状态，每一家的「最近一条」都重新找一遍

```escaped-defect
issue: #23
tier: lightweight
mechanism: sql-pushdown
module: engine, derive
lanes: wbtest
status: closed
fix-commit: c39d0c1fdc0388f14365438885dd21db9f8ef659
```

- 现象：「最早一条」「最近一条」的条件里写着状态列，一次派发把许多行从一种状态换到另一种，前后都算数，或前后都不算。每牵到一家多两条读：各在一家的 1、4、20、150 行，读 9、15、47、307 条。答话没有错。
- 根因：预告这一层要读什么时，按条件的结果判，结果没变就不预告；真做时按「凭的那几列有没有变」判，状态列变了就去找，一家一家地读。两处问的不是一件事。
- 修复：真做时也问站位：前后在不在同一家、排在哪、取到的值，三样都没变就不找（后来并进 `lines_moved`，见 `2026-12-27-a-new-row-that-does-not-count-and-every-host-was-read-again.md`）。缺的行先读回来再判；算不出的当作变了。
- 为什么没有测出来：逐样开关的那一套里，带条件的只有合计与计数，没有「最近一条」；走的也都是进出这一列的，没有「列变了、站位没变」。这一类靠列举写法已经漏过四次，所以另加了一种不靠列举的判法，见 `src/internal/trial/copies.mbt`。
- 界线：条件问别的行的列，开不起来（`C8.not_of_the_row`），所以不会有「别的行变了、这一行没变」的漏判。
- 回归测试：`src/internal/examples/counted/only_state_wbtest.mbt` 第一条，1、4、12、60、150 行，四种条件，同在一家与各在一家；`src/internal/derive/derive_wbtest.mbt` 三条，逐种前后与另写一遍的站位比，没读到的要说没读到，算不出的不算没变。
- red-first：`bash scripts/escape-proof.sh src/internal/examples/counted e6029da9 'only the state is another*'` → `ESCAPE-PROOF: red [test-failure]`；在修复提交上 → 绿。
