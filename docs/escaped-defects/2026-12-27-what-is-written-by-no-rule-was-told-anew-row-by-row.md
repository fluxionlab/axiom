# 擦除之后的重算、连带删除与按组取号，仍是一行一行地来

```escaped-defect
issue: #23
tier: lightweight
mechanism: sql-pushdown
module: engine
lanes: wbtest
status: closed
fix-commit: 6513d1d17ce0e036e9a29e498cb7e33c066fae34
```

- 现象：答话都没有错，条数随行数涨，四种：
  1. 擦除一个人，凭他写的内容算的合计、计数、最近、最早跟着重算，上面的行逐行读，最近与最早还逐组找；
  2. 新行的条件凭自己的标识问自己时，正在生的这一行也去库里找，每生一行一条；
  3. 删掉一行，随它一起删的又各带着自己的，逐行找；
  4. 一层里许多起因各生一行，各在自己的组里取号，而哪一组要看前一条规则可能改到的东西，号一组一组取；由号拼成的键、按键认出「已经生过的那一行」也一样。
  另外，合计与计数只要那一行有改动就重算一遍，哪怕它凭的那几列都没有变，平白多读。
- 根因：「预先一次读完」只听规则的预告。擦除在所有规则之后，不归哪条规则；连带删除与取号只听说得准的那一份；正在生的行上锁时还没有记为自己生的。
- 修复：不归规则写的，先在旁边当作都写好了走一遍，把跟着重算要的一次读完，再一行一行地写（`Work::spread_ahead`，三处同走 `Work::make_gone`）。上一条台账里「当作第一个走一遍」的那一趟，也走到连带删除的行，并把它会生的行交给取号、键与「已经生过」那一处一起预备。取号的次序没有变，仍由一条语句按组排好。正在生的行不去找。凭的列都没变的，合计与计数也不重算。
- 为什么没有测出来：有擦除、也有凭内容算的列的例子都只有一行；比条数的例子里，擦除的人上面没有算出来的列，连带删除只有一层，取号的组都说得准。
- 普查：引擎里写一行、取号、上锁、按键找的地方逐个看过；落库的写都是攒齐一次发的，在循环里发语句的只按装不下一条时分段。每一种声明乘每一种改法的整张表走过，再没有随行数涨的。
- 回归测试：`src/internal/examples/counted/told_anew_wbtest.mbt` 四条，各 1、4、12、60 行。
- red-first：`bash scripts/escape-proof.sh src/internal/examples/counted 519dd53c '<名>*'`，四条（`somebody is erased, and what is told anew`、`a row that is being made is not looked for`、`what goes along with a row that goes`、`many causes in one layer`）各为 `ESCAPE-PROOF: red [test-failure]`；在修复提交上 → 绿。
