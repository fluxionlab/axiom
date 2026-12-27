# 计时器凭上一行才响，上一行关了又开，不再响

```escaped-defect
issue: #63
tier: full
mechanism: incremental-derivation
module: engine, locks
lanes: wbtest, pg
status: closed
fix-commit: 4341befa
```

- 现象：钟到点就响，条件是塔开着。响过一次，塔关了，又开，钟应当再响一次。条件写在钟自己的行里时是这样；写在上一行（直接写引用、经查来的列、经再上一行、经「这个人还在不在」）时不再响，没有任何提示。
- 根因：收尾时要找出「已经没有什么可等」的计时器，让它忘掉响过，只看了这次写过的行。上一行变了，有计时器的那一行没有被写，也就没有被问。检查早就往下找了，是另写的一份，计时器没有。
- 修复：一样东西凭上面哪几行的哪几列，只由一处说（`@locks.above`），检查与计时器共用；上锁和收尾都凭它往下找。有计时器的行要先锁住（新的来由 `Waits`）：两个人同时让它无可等待，一个写它自己，一个写上一行，后到的看得见先到的。忘掉响过改为一批一条语句。
- 最近的现有测试：`src/internal/outside/timers_wbtest.mbt` 的 `a timer that hangs on another row goes by what that is now`：条件凭上一行，看的是第一次响，没有看响过以后关了再开。
- 逃逸类别与子类：B1 缺维度。缺的是「响过以后」与「条件凭的是上一行」同时出现。
- 类别整改：条件的九种写法（自己、上一行、再上一行、查来的列一次与两次、带名字的条件、登录的人还在不在、两行任一个），每种都要与写在自己行里一样。凭上一行、又在收尾时才问的，另有检查一处，已经有例子。每次派发以后再从头问一遍的那一项（`src/internal/engine/anew.mbt`）加了计时器：已经响过、又没有什么可等的，不许留着。
- 新增测试：`src/internal/examples/looked_again/rung_wbtest.mbt`；`rung_at_once_wbtest.mbt`（两个连接，去掉这把锁时少响一次）；`src/internal/examples/counted/waits_wbtest.mbt`（上一行带 1、20、150 行时语句数相同）。
- 逃逸证明：`bash scripts/escape-proof.sh src/internal/examples/looked_again 6a66fec3 'a bell*'` → `ESCAPE-PROOF: red [test-failure]`。
