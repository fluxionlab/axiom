# 预告说不准的，轮到时一行一行地读

```escaped-defect
issue: #23
tier: lightweight
mechanism: sql-pushdown
module: engine
lanes: wbtest
status: closed
fix-commit: 07f3aa67afb27beb795c9e8f056e593a2f0ab57d
```

- 现象：读哪一行取决于前一条规则可能改到的东西时，同一层里每件事各读各的，4 件 4 次、12 件 12 次。最常见的写法也在内：走一个集合、给每一行各生一行，新行指着的那几行在不在，逐行问；一层里许多起因各生一行，也一样。答话没有错。另有一处：预告出来、还没有出生的行，也拿去库里找，行多到一条语句装不下时就多出几条。
- 根因：一层动手之前「预先一次读完」只读说得准的那些，说不准的不出声，留给轮到时自己读。每次照出一种就补一种来源，补不完。
- 修复：一层动手之前，把每件事当作它是第一个，从头走一遍（`as_first.mbt`）：找哪些行、问什么、写成什么、生出什么、站进哪一队。只为一次读完，不记账，不算数；轮到时照旧自己问。前一条真的改了东西的，那一件才另读。还没有出生的行不去库里找（`may.mbt` 的 `Guess::found`）。
- 为什么没有测出来：原来的例子只比答话；比条数的几十种写法是一种一种写的，这几种没有写到。
- 普查：抄 4 份与 12 份逐处比条数（`src/internal/trial/copies.mbt`），挂在随机货架上走 260 个种子，再没有别的。
- 回归测试：`src/internal/examples/situations/read_at_once_wbtest.mbt`，三个例子都是那 260 个种子里照出来、改小的。
- red-first：`bash scripts/escape-proof.sh src/internal/examples/situations aec59c1f 'what many read in their turns*'` → `ESCAPE-PROOF: red [test-failure]`；在修复提交上 → 绿。
