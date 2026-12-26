# 人已经擦除，之后写进他内容的行，合计与检查仍按给的内容算

```escaped-defect
issue: #63
tier: full
mechanism: admission-policy
module: engine, land
lanes: wbtest, pg
status: closed
fix-commit: f8ec8a58724dd9b2bafc287004970a3bf168db10
```

## Escaped defect

- 症状：一个人已经擦除，之后又有一次派发写下他的内容（新生一行，或改一行）。存下来的行里那一格是空的，这是对的；可是凭那份内容算出来的东西仍按给的内容算。个数、求和、最近与最早多算了他，以后把那一行改掉、删掉，合计也回不到该有的数。违反行的检查的行照样存下来，不该进的状态与已经关门的集合也进得去；反过来，存下来的样子本来合规的，也可能被拒绝。大多是悄悄写错，只有把他的内容取出来放进合计时才会中止（`not a value of the column`）。两种数据库、native 与 js 都一样。
- 层：新引擎的执行与落库之间（`src/internal/engine/step.mbt` 的收尾、`src/internal/land/forgotten.mbt`）。
- 根因：「这个人以前擦除过没有」到落库时才问，问完由落库把那几格去掉。那时合计、检查、状态与关门都已经做完。
- 最近的现有测试：`src/internal/land/forgotten_wbtest.mbt` 只看存下来的行里有没有他的内容，不看凭它算的列；`src/internal/examples/writes/taken_out_by_who_wbtest.mbt` 走到了，只看有没有留下她的内容，写明「现在以出错告终」，没有当作缺陷。
- 逃逸类别与子类：B1 缺维度（擦除与写入的先后）。
- 现在的做法：规则都做完、本次的擦除之后，引擎自己把早已擦除的人的内容去掉，合计与检查在它后面算。进入状态的条件与关门的集合，按那一行进来的那一层当时的样子、只把这几格换掉以后再判，后来的层改了什么不算。落库照引擎的答案再核一遍：该去掉而没有去掉的，或者没有问过的，整次中止。
- 不变的：派发中途别的规则看到的仍是刚给的内容。同一次派发里才擦除的人，等于先写、再擦除两次派发，进入状态与关门不重判。
- 语句条数：问的还是原来那一次，搬了地方。擦除过与没有擦除的人条数相同，与修复前相同（`src/internal/engine/changes_test.mbt`）。只有已经要拒绝的派发，才为了再判多问一次。

## 类别普查

落库以前凭行里的内容算出来的每一样。

| 凭内容算的 | 状态 | 怎么知道 |
|---|---|---|
| 个数、求和、最近与最早（值、先后、挑行条件） | covered | `src/internal/examples/writes/written_after_wbtest.mbt` 每一步都从现有的行另算一遍 |
| 行的检查 | covered | 同上，「what a check of a row asks of a name…」 |
| 进入状态的条件 | covered | 同上，「what is asked of whoever comes into a state…」 |
| 关门的集合：给的不在里面而存下来在、给的在而存下来不在、同一层里关的 | covered | 同上，「a set that nobody comes into any more…」 |
| 写在下一层的 | covered | 同上，「what is written in a layer below…」 |
| 尾几位的列 | covered | 与来源的列一起去掉；同上的行里有这一列 |
| 变更记录 | covered | 同上，记的是因擦除而空 |
| 沿引用查到的列 | 不会有 | 不存，读的时候现算 |
| 合计的合计 | 不会有 | `sum` 只收存下来的列；经条件或「谁算数」绕着读，打开时以 C8 拒绝 |
| 唯一键 | covered | 落库以后由数据库按存下来的行判，本来就对；同上，「a name that is not kept is in nobody's way…」 |
| 引用 | 不会有 | 引用不是个人数据 |

## Red-first

- `bash scripts/escape-proof.sh src/internal/examples/writes 076bda80 '*erased*'` → `ESCAPE-PROOF: red [test-failure]`；`'*kept*'` 同样为红。
- 在 `f8ec8a58` 上两条都是 `ESCAPE-PROOF: green`。
