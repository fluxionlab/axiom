# 写下决定给的新版本的规则顺手又改了别的列，那一行就算决定自己放进去的，不再查

```escaped-defect
issue: #63
tier: full
mechanism: event-folding
module: engine
lanes: contract, wbtest, pg
status: closed
fix-commit: f6402b7108b64a92d1218934ec908306efa8ec59
```

- 现象：决定看过「办完的一个也没有」才放行，并给出一行的新版本，只改重量。规则写下这一版，在同一条规则里又把这一行改成办完；或者规则有一支写版本、这次走的是改成办完的另一支。没有东西再数办完的，派发照常提交，存着的正是决定以为没有的那种行。分在两条规则里会中止。同一类还有两处，也是悄悄提交：规则只逐条看过那一组里的几行，就算把整组都重新看过；因为抹掉某个人而合上筛选的行，算成决定自己放进去的。
- 根因：谁把一行放进那一组，是看规则里写没写某种写法来定的：任何一支有 `Rewrite`，又有这一行的版本，就整行归决定，不看走的是哪一支、写的是哪几格。另两处一样：规则按那条引用逐条走，就当走遍了，不看走到了哪些行；没有规则在做，就当是决定在交出，不看是不是已经在收尾。
- 修复：开始做规则之前先算好，决定读到的那一行只加上版本里给的格、别的行都照它交出的样子，在不在那一组里（`versions_fit`）。在的才是决定自己的，其余按写它的规则查。逐条看过的，要那一组里还在的行每一行的那一列都在最后一次改动之后被看过才算（`gone_through`）。决定交出行时才记作它自己的（`Ledger::handing`），抹掉人而来的照样要数过。
- 最近的现有测试：`src/internal/engine/one_more_test.mbt` 的 `one more: a new version that the decision gives is its own as well`：那条规则只写版本，别的什么也不做，所以整行免查与按格判是一样的。
- 逃逸类别与子类：B1 缺维度。缺的是上一次修复自己新添的那道免查的维度：它只在「规则写下决定给的版本」时才走到，却没有枚举「同时还写了什么」「走的是哪一支」。随机编的程序里决定只看、什么也不交，规则里也没有写版本的，那道免查一次都没有走到过。
- 类别整改：`one_more_random_test.mbt` 的决定现在也给一行或两行的新版本，写它的规则有时顺手改别的列，别的规则有时带着写版本的一支而走另一支；该停还是该过仍由测试按每一步的状态自己算，并要求列出的每种情形都走到过。随后逐条看过几行与抹掉人这两处也进了随机：各自换回旧的判断，分别在第 104 个和第 1 个种子红。
- 新增测试：`src/internal/engine/given_version_test.mbt`，`src/internal/examples/situations/given_version_wbtest.mbt`（两种数据库），`src/internal/examples/counted/given_version_wbtest.mbt`（许多版本同时给，语句数不随行数涨）。
- 逃逸证明：`bash scripts/escape-proof.sh src/internal/engine e6029da9 'a version*'`、`'one of them is another: a rule*'`、`'made up*'` 均为 red [test-failure]，随机从第 117 个种子起红；`src/internal/examples/situations` 的 `'a version*'`、`'one more: a row comes in because*'` 同样。只把修好的引擎里那一处判断换回旧写法，随机也在第 117 个种子红。`'a new row*'`、`'a new crate*'` 在旧引擎上本来就绿，守的是决定交出的行被规则改过以后照查。上一次修复之前（ec290368）这三处同样不出声。
- 后来：写手成为唯一的写入口以后，决定不再能给一行的新版本（`Rewrites` 一套删去），要改别的行就交出一行答复，由那一行引起的规则去改。`versions_fit` 随之删去：规则写下的一律按规则做的查，答复写成什么样也不免。`gone_through` 与 `Ledger::handing` 留着。上面三个测试文件合成 `src/internal/engine/its_own_test.mbt` 与 `src/internal/examples/situations/its_own_wbtest.mbt`，后者改成交出答复的写法；数语句的那一个与随机里给新版本的部分没有对象了，删去。
