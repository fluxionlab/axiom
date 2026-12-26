# 两条规则删同一行，变更记录里只有先列出的那条

```escaped-defect
issue: #23
tier: full
mechanism: event-folding
module: runtime
lanes: contract, pg
status: closed
fix-commit: 82b07701
```

## Escaped defect

- 症状：一个动作有两条规则，都删同一个箱子。变更记录里这一行是「由第一条删除」，第二条没有；随箱子连带删掉的零件也一样。把两条规则的先后对调，记下的就换成另一条。行本身没有写错。两种数据库相同。
- 层：新引擎的派发（`src/internal/engine/layers.mbt`）。
- 根因：同一层的规则各自试跑，再逐条合起来。「由谁做的」是在合起来时记的，记的是轮到它时还剩什么可做。第二条删除轮到时行已经不在，什么也没记。
- 最近的现有测试：`src/internal/engine/changes_test.mbt` 的 `after any dispatch, what is on record is what lies between the rows before and after it`。随机派发，逐格核对改了什么、由谁改的，但它的声明里没有两条规则删同一行。
- 逃逸证明：这条测试在 `6cbebeb7` 上随该提交自己的测试跑过，通过。
- 逃逸类别与子类：B1 缺维度（几条规则碰同一行时，做的是哪种事）。
- 类别依据：两条规则写同一格早有覆盖，缺的是删除。
- 现在的做法：由谁做的，取每条规则单独试跑时改到的行与格，合在一起，与谁先列出无关。没有哪一条单独会改、合起来才改的（两条规则各删掉最后两行之一，「最后一个」于是变了），记所有改了来源行的规则。
- 补的覆盖：上面那条随机对照的声明加了两条规则同删一行、一批里各行由不同的规则删、两条相同的只做一条而第三条还要按次序；`whichever of the rules is listed first, the record says the same` 把规则颠倒列出，逐次比对记录；`what no rule has changed alone is by all that have changed it together`。都跑两种数据库。

## 类别普查

同一层里几条规则碰到同一处：

| 做的事 | 状态 |
|---|---|
| 写同一格、写同样的值 | covered（原来就对） |
| 同样的状态转移，只做一条 | covered（原来就对；补了同组还要排队的） |
| 删同一行；连带删掉的行 | covered（这次修的） |
| 一批里各行由不同的规则删 | covered |
| 算出来的列因几条规则而变 | covered（这次修的） |
| 按同一个键「有就用、没有就新建」 | 这次没有改；见 `2026-12-26-of-two-rules-that-make-one-row-only-one-is-on-record.md` |

## Red-first

以下各条在 `6cbebeb7` 上都是 `ESCAPE-PROOF: red [test-failure]`，在 `82b07701` 上全部通过。

- `AXIOM_LAYERS=1 bash scripts/escape-proof.sh src/internal/engine 6cbebeb7 'after any dispatch*'`
- `AXIOM_LAYERS=1 bash scripts/escape-proof.sh src/internal/engine 6cbebeb7 'whichever of the rules is listed first*'`
- `AXIOM_LAYERS=1 bash scripts/escape-proof.sh src/internal/engine 6cbebeb7 'what no rule has changed alone*'`
