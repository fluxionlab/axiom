# 两条规则按同一个键新建一行，变更记录里只有先列出的那条

```escaped-defect
issue: #23
tier: full
mechanism: event-folding
module: runtime
lanes: contract, pg
status: closed
fix-commit: fb6c6475
```

## Escaped defect

- 症状：一个动作有两条规则，都按「箱子加名字」取标签，没有就新建，再给它的数加一。没有写先后。原来没有这张标签时，变更记录里写「由第一条新建」，第二条没有；两条都给新标签打上同一个记号的，记号也只归第一条；箱子上的标签张数同样。把两条规则的先后对调，记下的就换成另一条。
- 同一处的另一面：写明了先后、但后做的列在前面时，后做的先做，记成由它新建。
- 行和各列的值没有写错。两种数据库相同。
- 层：新引擎的派发（`src/internal/engine/layers.mbt`）。
- 根因：这样的两条要逐条重做，第一条新建，第二条找到它。由谁做的，取的是重做时改到的行与格，所以只有轮到第一的那条有「新建」。轮次又照列出的先后，没有看写明的先后，因为值不受影响。
- 最近的现有测试：`src/internal/engine/changes_test.mbt` 的 `whichever of the rules is listed first, the record says the same`。它把规则颠倒列出、逐次比对记录，但声明里没有两条规则按同一个键新建。
- 逃逸证明：这条测试在 `3909a878` 上随该提交自己的测试跑过，通过。
- 逃逸类别与子类：B1 缺维度（几条规则碰同一行时，做的是哪种事）。
- 类别依据：同一格、同一个转移、同一次删除已有覆盖，缺的是按键新建。上一篇（`2026-12-26-of-two-rules-that-remove-one-row-only-one-is-on-record.md`）的普查列出了它，没有改。
- 现在的做法：没有写明排在别人后面的，都可能是第一条，所以记它单独试跑时（那时还没有这一行）做的事；写明排在后面的，记它轮到时做的事，即找到了那一行。轮次照写明的先后，没写的才照列出的。各自另外新建的行仍归各自。
- 补的覆盖：`src/internal/engine/only_once_test.mbt`。每种「谁先都一样、只做一次」一条例子，规则正着、倒着列出，两种数据库，记录逐条相同；另有随机派发，逐格核对由谁做的。

## 类别普查

没写先后也可以、只做一次的几种：

| 做的事 | 记录 | 状态 |
|---|---|---|
| 写同一个常量；都只做加法 | 都记 | covered（原来就对） |
| 同一条规则因两个起因做两次 | 这条规则记一次；另有一条规则也这样做的，两条都记 | covered（原来就对） |
| 同一个状态转移；同删一行，连带删掉的行 | 都记 | covered（原来就对） |
| 按同一个键「有就用、没有就新建」：两条、三条、各有两个起因 | 都记，包括新行上又改的列和由它算出来的列 | covered（这次修的） |
| 同上，写明了先后 | 新建只记前一条；没写先后的第三条仍记 | covered（这次修的） |
| 一条让出键、另一条占用它 | 各记各的 | covered（原来就对） |
| 两条都占同一个键 | 整单拒绝，没有记录 | covered（原来就对） |

为重发比对而存在行上的出生值只有值，不带由谁做的；两条给的出生值本来就要求相同，不受影响。

## Red-first

以下各条在 `3909a878` 上都是 `ESCAPE-PROOF: red [test-failure]`，在 `fb6c6475` 上通过。

- `AXIOM_LAYERS=1 bash scripts/escape-proof.sh src/internal/engine 3909a878 'a row that two rules make or take by one key*'`
- `AXIOM_LAYERS=1 bash scripts/escape-proof.sh src/internal/engine 3909a878 'where it is said which comes first*'`
- `AXIOM_LAYERS=1 bash scripts/escape-proof.sh src/internal/engine 3909a878 'after any dispatch, whoever might have made a tag*'`
