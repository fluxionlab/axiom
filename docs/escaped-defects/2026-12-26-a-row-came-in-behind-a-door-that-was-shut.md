# 门关上以后，仍有一行进了组

```escaped-defect
issue: #63
tier: full
mechanism: incremental-derivation
module: engine, locks, check
lanes: wbtest, pg
status: closed
fix-commit: 827192e80b2d0de34ee29c020ce52b78df33d307
```

## Escaped defect

- 声明：`each(..)` 逐行处理一组，写 `door=closed(..)`：门关上以后不许再有行进这一组，要进来的以写明的拒绝码拒绝。选行的条件写 `谁.is_live(这一行自己的 id)`。
- 症状：门关上以后，把一行改得又算数了。
  - 在 `fcafc32d` 上悄悄办成：那一行进了组，没有人处理它，也没有提示。逐个来 20 次里 20 次。
  - 从 `c8dec925` 起（`98a84966` 也是）派发以框架错误中止：`…over is asked for and the row is not held`。
  - 同样的条件直接写列：以写明的码拒绝，两处都对。
- 另有三种凭法，两个旧提交上都打得开：凭查上来的列、凭自己的合计、凭所指的别人算不算数。它们变的时候这一行没有被写，没有人问它进没进组。凭查上来的列的那一种走到了：同样悄悄进来，或以框架错误中止。
- 层：引擎里门的判断、锁的推导、打开时的检查。
- 根因：改一列的派发要先知道这一列会不会让行进组，才去锁上面一行、问门关了没有。这个问题的回答看不进 `is_live`，见 `2026-12-26-that-a-row-still-counts-was-not-seen-to-go-by-its-columns.md`。凭别的行的那三种，是打开时没有检查「选行凭的是不是这一行自己」。
- 修复：前一种由那一处回答补上。后三种打开时拒绝，话里说出凭的是什么、什么时候会变，并让人改成凭这一行自己的列，或写明门还开着。凭时间、设置的同样拒绝。没有写关门的集合不受影响。
- 最近的现有测试：`src/internal/examples/writes/booking_wbtest.mbt` 与 `several_refused_wbtest.mbt` 里关门的集合，条件都直接写列。
- 逃逸证明：两个文件在 `98a84966` 上通过。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：关门的例子列了「怎样进来」，没有列「选行的条件怎样写」。
- 类别普查：选行的条件六种写法（自己存着的列、小组、套一层：与直接写列相同；查上来的列、自己的合计、所指的别人：打不开），见上面那一篇的表；时间、设置、摘要的键、收到的时间、是不是新的、上面一行的列，在 `src/internal/examples/checks/own_row_wbtest.mbt` 里逐个核对拒绝的话，写明门还开着的都打得开。条件里混着起因的一项另见 `2026-12-26-a-door-did-not-ask-what-had-shut-it.md`。
- 并发：关门与进组同时来，20 轮，两种数据库，没有一次「进了组而没有人处理」。
- red-first 证明：`AXIOM_LAYERS=1 bash scripts/escape-proof.sh src/internal/examples/writes 98a84966 'whether the row still counts comes to the same*'` 与 `… 'whether the row still counts is told rightly while many*'` → `red [test-failure]`，失败信息里有 `Closing by …` 各行；修复后 `green`。
- 最小 schema 复现：`src/internal/examples/writes/said_twice_wbtest.mbt`。
- 依赖缺陷（仅 C2）：不适用。
