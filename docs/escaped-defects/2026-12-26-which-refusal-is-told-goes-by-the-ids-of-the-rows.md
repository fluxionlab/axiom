# 一次派发里几行各违反一条，答哪个拒绝码随行的主键变

```escaped-defect
issue: #23
tier: full
mechanism: error-classification
module: runtime
lanes: wbtest, pg
status: closed
fix-commit: a8592a85
```

## Escaped defect

- 症状：一次派发新增两行，各撞同一实体的另一个唯一键（列可空，每行只填一个），同样的输入有时答这个键的码，有时答那个键的。两种数据库都这样。整次仍被拒绝，没有写错数据。规则对一批行各自拒绝、状态的进入条件、实体的检查也有同样的问题。
- 层：新引擎的落库（`src/internal/land/landing.mbt`）与收尾（`src/internal/engine/close.mbt`、`layers.mbt`）。
- 根因：都是「逐行走，先碰到哪条就答哪条」。行的先后按主键，或者按数据库碰巧给出的次序；新行的主键是随机的。
- 最近的现有测试：`src/internal/land/landing_wbtest.mbt` 的 `what is wrong is told and changes nothing`，每次只违反一条，或者两行违反同一条。
- 逃逸类别与子类：B1 缺维度（违反的条数 × 行的先后）。
- 现在的做法：按声明的次序走，每一条对所有的行都问过，再问下一条。规则在一层里出的错先收齐，再按「由什么引起、第几条规则、第几个分支」取最先的一个。先后依次是：规则，进入状态的条件，实体的检查，唯一键，引用，起晚于止，重叠。
- `fix-commit` 是唯一键的那一处；规则、进入条件与检查在 `91312766`。
- 补的覆盖：`src/internal/examples/writes/several_taken_wbtest.mbt`、`several_refused_wbtest.mbt`，两种数据库，每种情形十次。

## 类别普查

会给出拒绝码、而一次派发里可能有几行各违反一条的地方：

| 地方 | 状态 |
|---|---|
| 规则对一批行各自拒绝（分支、挪动状态、新行指向不存在的行、删掉还被引用的行） | fixed（`91312766`） |
| 一批行各引起自己的规则 | fixed（`91312766`） |
| 进入状态的条件 | fixed（`91312766`） |
| 关上的一批，又有行进来 | fixed（`91312766`） |
| 实体的检查 | fixed（`91312766`） |
| 唯一键：撞库里的行、撞这次派发里的行 | fixed（本条） |
| 落库时的引用 | covered（本来就按列的次序；补了例子） |
| 时段：起晚于止、重叠 | fixed（`4bd2df62`，同一步里新写的代码，没有进过主分支） |
| 决定交出的行进到关上的一批里 | exempt（按决定交出的先后，由应用的代码定） |
| 载荷的检查，列表里的记录 | exempt（按载荷里的先后，由调用方定） |

## Red-first

- `AXIOM_LAYERS=1 bash scripts/escape-proof.sh src/internal/examples/writes 91312766 'of several that are broken at once*'` → `ESCAPE-PROOF: red [test-failure]`
- `AXIOM_LAYERS=1 bash scripts/escape-proof.sh src/internal/examples/writes 810c6829 'of several rows that are refused*'` → `ESCAPE-PROOF: red [test-failure]`
- 在 `a8592a85` 上两条都是 `ESCAPE-PROOF: green`
