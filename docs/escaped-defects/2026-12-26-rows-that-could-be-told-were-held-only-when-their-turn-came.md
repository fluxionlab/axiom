# 事先算得出的行，轮到时才锁

```escaped-defect
issue: #63
tier: full
mechanism: plan-inference
module: engine
lanes: wbtest, fuzz
status: closed
fix-commit: 01f119fd
```

- 现象：两种写法里，动手之前就该锁住的行，轮到那条规则时才补锁。补锁时会核对先前读过的没有变，变了就从头再来，所以没有写坏数据；多一次来回，两次派发互相等的机会也多一些。
- 根因：预先锁行时要先猜每条规则会做什么，猜的办法有两处少算。
  - 只对一行、只轮到一次的规则，被算成排在它自己前面。它自己要写的格于是成了「可能先被改掉」，凭这些格算出来的值不敢用，由它引出的按键查找也就猜不出是哪一行。
  - 引出一个集合的那一行，挑行条件要读的一格还说不准时，核对出错，整个集合都没有猜。
- 修复：派发起头那一刻只有一个起因，对一行的规则在它自己之前没有轮到过，不再算进去；先生出自己那一行再接着做的，另见 [2026-12-27 的一条](2026-12-27-a-key-not-told-yet-was-taken-as-it-is-now.md)。读到说不准的格的那一条挑行条件不用来排除，集合的各行都锁。
- 最近的现有测试：`found_late_wbtest.mbt`，按键找的行由另一条规则给键的那几种。
- 逃逸类别与子类：B1 缺维度，键的值由引出它的那条规则自己写，挑行条件读起因行上说不准的格。
- 类别整改：`kept_wbtest.mbt` 的 `rows of which it can be told are held first, whatever cannot be told beside them`，以及先生出自己那一行的规则（`a rule that makes its row goes on by what that has changed`）；`found_late_wbtest.mbt` 补了键由引出它的规则写成常量、写成别处的数、写成刚被改过的数三种。哪些行可以轮到时才锁，由 `untold_wbtest.mbt` 只凭声明判，不问引擎是怎样猜的。
- 普查（猜的时候还有哪里因为一格说不准而放弃）：按键查找与按编号查找找不出时，记成轮到时再找；分支条件核对出错时当作可能成立；只有挑行条件这一处会整个放弃。
- 逃逸证明：`bash scripts/escape-proof.sh src/internal/examples/situations 5ce6734c 'rows of which it can be told are held first*'` 为 red [test-failure]；在修复提交上为 green。
