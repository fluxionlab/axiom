# 规则凭决定看过的那个数算出新值，换一种读法就不出声

```escaped-defect
issue: #63
tier: full
mechanism: event-folding
module: engine
lanes: wbtest, pg
status: closed
fix-commit: 9e327fcbffcb355c649b2395a0ab3c72f2a8feb8
```

- 现象：决定看过水罐里还剩多少才放行，随后一条规则把这个数减掉一截，没有会拒绝的东西再看它。规则写成「宿主自己的那一格减去多少」时派发中止；沿引用读同一格、起因就是这一行、读它改动以前的值（`was`）、只在选哪一支值时看它、经一个凭它的合计读它、用 `set_if_given` 写，都照常提交，存着的数决定没有看过。
- 根因：一个新值是不是凭这一格算出来的，看的是写法：`goes_by` 只在算式里找宿主自己那一列。同一格换个地方读就认不出来，`set_if_given` 则一律当作没有凭它。
- 修复：算新值时记下真读到的每一格与它是哪一行的（`Work::worked_from`），读到了正要改的这一格，或读到了一个凭它的合计，就算（`Work::has_a_say`）。`was` 也算：它读的是同一格早先的值，新值仍来自原来的数；算值时的读从来不算「又问过一次」，那只归会拒绝的东西。没有走到的分支不算。不加语句。
- 最近的现有测试：`src/internal/engine/one_more_random_test.mbt` 的 `made up*`：规则由原来的数算新值的那几种，读的都是宿主自己那一列，正是 `goes_by` 认得的写法。
- 逃逸类别与子类：B1 缺维度。缺的是「从哪里读到这一格」。
- 类别整改：读法列成一张表，每一种都要中止；另一张表列不该中止的（直接给数、凭别的列、凭别的行、之后又问过）。随机那边的同一维另行加入。
- 新增测试：`src/internal/examples/looked_again/gone_by_wbtest.mbt`（两种数据库）。
- 逃逸证明：这个测试包修复以前没有，`escape-proof.sh` 只换测试文件，用不上；改为在新的检出里把引擎换回 b5ca999f 再跑同一个包，native 与 js 都红（`reference: done`）。只退掉这一个提交也红。ec290368 的引擎上同样红，所以早就有。
