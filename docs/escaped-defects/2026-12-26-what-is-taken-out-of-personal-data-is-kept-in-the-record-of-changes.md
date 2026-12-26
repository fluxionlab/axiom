# 从个人数据取出来的值，明文留在变更记录里

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: runtime
lanes: wbtest, contract, pg
status: closed
fix-commit: 82b07701
```

## Escaped defect

- 症状：规则用 `or_erased` 取出一个人的名字，写进徽章的普通文本列。徽章若由「找不到就新建」「没有要找的就新建」「有就用、没有就新建」这几种写法造出来，之后标题一改，变更记录 `_Change_` 里就有他的名字；实体有重放键时，隐藏列 `_born_as` 里也有。擦除这个人之后，两处都还在。两种数据库相同。
- 层：新引擎的落库（`src/internal/land`）。
- 根因：列的类型看不出它装着取出来的值，所以另有一份判断，顺着规则找哪些列是这样写成的。这份判断自己列了「规则在哪些地方写一格」，只看了规则的条件分支，漏了找行时附带的三种。
- 最近的现有测试：`src/internal/engine/changes_test.mbt` 的 `what is taken out of personal data is not on record either, whatever type it has then`，只有「规则直接写列」与「取最后一个」两种写法。
- 逃逸证明：这条测试在 `6cbebeb7` 上随该提交自己的测试跑过，通过。
- 逃逸类别与子类：B2 缺实例。
- 类别依据：测试机制正常，写法这一族只覆盖了两个成员。
- 现在的做法：判断只有一处（`src/internal/plan/hidden.mbt`），遍历计划里现成的 `StepPlan::branches()`，对分支、动作、算式都是完整匹配。变更记录、`_born_as`、待发的请求与清单都问它。以后多一种找行的办法、动作或分支，编译不过；三种都临时加上试过。
- 不在内：应用自己的代码把个人数据取出来，交回给普通类型的列。声明里没有痕迹，记录照普通列写。
- 补的覆盖：`src/internal/engine/taken_out_test.mbt`，每种写法单独成一个小程序，有无重放键各一遍，两种数据库；同时核对普通列照记新旧值。公开接口的例子在 `src/internal/examples/writes/taken_out_wbtest.mbt`。

## 类别普查

写进一列、又可能带着取出来的值的写法：

| 写法 | 状态 |
|---|---|
| 分支里写列；载荷给了才写；分支里新建行 | covered |
| 按编号找不到时新建；可以没有的引用为空时新建、指向的行不在时新建 | covered（这次修的） |
| 按键找不到时新建；有就用、没有就新建 | covered（这次修的） |
| 算出来的列：最后一个、最早一个、合计 | covered |
| 查找列，再由规则写进另一列 | covered |
| 以上任一种，再经第二列转一手 | covered |
| 挪动状态、删除、计数 | 不涉及：不带取出来的值 |

## Red-first

以下各条在 `6cbebeb7` 上都是 `ESCAPE-PROOF: red [test-failure]`，失败信息是名字出现在不该有的地方；在 `82b07701` 上全部通过。

- `AXIOM_LAYERS=1 bash scripts/escape-proof.sh src/internal/engine 6cbebeb7 'whichever way it is written*'`
- `AXIOM_LAYERS=1 bash scripts/escape-proof.sh src/internal/examples/writes 6cbebeb7 'a badge has the name*'`

第一条碰到第一种漏掉的写法就停，所以另外逐种改坏过判断：拿掉分支里的新建、载荷给了才写、最早一个、合计、查找列，各使它变红。
