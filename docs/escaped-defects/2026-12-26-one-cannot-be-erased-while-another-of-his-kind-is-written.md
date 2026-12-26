# 擦除一个人的同时写到另一个同类的人，整次派发中止

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: runtime
lanes: wbtest, pg
status: closed
fix-commit: c8d3858e
```

## Escaped defect

- 症状：某种人的个人数据写成「属于这一行自己」（`held_by_itself`）。一次派发里擦除其中两个，或擦除一个、同时写到另一个，就以 `Broken: Lodger has nothing in id` 中止，什么也没有办成，人擦不掉。只擦一个、不写到别人时正常。两种数据库、native 与 js 都一样。
- 层：新引擎的执行（`src/internal/engine/view.mbt`）。
- 根因：「属于自己」记成一条终点是 `id` 的路径。擦除的后半段对这次写过的每一行都沿这条路径问它是谁的，而引擎读格子时只在这一行的列里找，`id` 不在其中。只擦一个人时，他的列已经清空，问之前就跳过了，所以没有露出来。
- 最近的现有测试：`src/internal/examples/writes/library_wbtest.mbt`、`letters_wbtest.mbt` 里擦除一个人的几条，每次派发只写到一个人。
- 逃逸证明：同一个包里原有的擦除测试在修复前是绿的（见下面 red-first 的 9 条）。
- 逃逸类别与子类：B1 缺维度（同一次派发里写到几个人）。
- 现在的做法：路径的终点是 `id` 时，答这一行自己的标识。它不是表里的列，也不会变，所以不记作读过的格子。
- 补的覆盖：`src/internal/examples/writes/erased_together_wbtest.mbt`，两种数据库。一条同时擦除两个同类的人；一条在一次派发里擦除两种人各一个，同时给另一个同类的人改名、生出一个新的人，并各写一行属于被擦的人和没被擦的人的数据。两条都到实体的表、事件与变更记录里去找：被擦的一处不剩，别人的都在。

## 类别普查

沿路径读到 `id` 的每一处。「怎么知道」一栏是把那一处改坏以后变红的测试。

| 读的地方 | 状态 | 怎么知道 |
|---|---|---|
| 执行中的表达式与归属（`engine/view.mbt`） | covered（本条） | `erased_together_wbtest.mbt` |
| 写下个人数据时问是谁的：变更记录、收下的消息（`land/forgotten.mbt`） | covered | `outside/real_test.mbt`、`letters_wbtest.mbt` |
| 对外请求与答复是谁的（`outside/outgoing.mbt`） | covered | `outside/taken_out_test.mbt` |
| 查询里一列是谁的（`read/print.mbt`） | covered | `read/whose_wbtest.mbt` |
| 策略是否给看 `id`（`read/hidden.mbt`） | covered | `read/both_ways_wbtest.mbt` |
| 擦除时找他的行（`land/record.mbt` 的 `rows_of`） | 不会有 | 直接用数据库里的 `id` 列 |
| 代谁行事、合计按什么分组 | 不会有 | 声明里只收一个引用列，写不出 `id` |

## Red-first

- `AXIOM_LAYERS=1 bash scripts/escape-proof.sh src/internal/examples/writes 689c4aeb '*erased*'` → `ESCAPE-PROOF: red [test-failure]`，11 条里失败的正是新的 2 条，报 `Lodger has nothing in id`。
- 在 `c8d3858e` 上 → `ESCAPE-PROOF: green`。
- 不开分层时在 `689c4aeb` 上同样为红；更早的 `43b20121` 上也有同一个错，所以不是分层带来的。
