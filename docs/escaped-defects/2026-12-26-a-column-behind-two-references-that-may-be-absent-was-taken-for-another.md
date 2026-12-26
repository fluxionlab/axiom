# 沿两段都可空的引用读一列，声明没错却说「与模块里声明的不同」

```escaped-defect
issue: #23
tier: full
mechanism: compile-validation
module: check
lanes: wbtest, pg
status: closed
fix-commit: bff7fe47
```

## Escaped defect

- 症状：`up.maybe_then(up.maybe_then(title))`、`next.now_then(next.now_then(title))` 这样走两段都可空的引用去读一列，应用打不开，说 `C2 …: X.title is not as declared in its module: the type, the marks or the owner differ`。列的声明并没有不同，照这句话改不出来。能写条件或单独写一列的每个位置都是这样；`maybe_then` 还能改写成 `maybe_then_opt(…maybe_then(…))` 绕过去，`now_then` 没有别的写法。
- 证据：同样的声明只用公开接口打开，查询、策略、规则、约束、进入状态的条件、定时器、外部过程、载荷要求与登录者的 `only` 逐一拒绝；去掉这条检查以后，两种数据库查出的值都对。
- 层：新引擎的启动检查（`src/internal/check`）。
- 根因：`World::differs` 拿「这条路读出来的类型」去比「列的类型」。每过一段可空的引用，读出来的类型就多包一层可空，而比较只记「路上有没有可空的一段」，至多容许多一层。
- 基线：判断本身在这项能力写成时就错，但那时只看登录者的条件与载荷里的归属。后来这条检查看到了全部位置（见「启动检查只看得见写在交互里的」那一条），误拒随之扩大。
- 修法：由列的类型出发，按路上每一段可空的引用，算出它可以读成哪些类型，再看手里的是不是其中之一。段数不限。每一段有三种写法：再包一层；里面已经可空就不再包；里面是可空的个人数据，就把可空提到外面。路上没有记下写的是哪一种，几种都认，读出来是一样的。类型或标记真的不同的，走几段都照样拒绝。
- 最近的现有测试：`src/internal/examples/anywhere_wbtest.mbt` 的 `a column is looked for in the row that is there`，修复前是绿的。它该放行的一侧只有零段或一段不可空的引用。
- 逃逸证明：`AXIOM_LAYERS=1 bash scripts/escape-proof.sh src/internal/examples 47881a34 'a column is looked for*'` → `ESCAPE-PROOF: green`。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：引用的段数、每一段可不可空，从来没有枚举过。
- 要补的覆盖：
  - `anywhere_wbtest.mbt`：零到三段、五种走法（`then`、`maybe_then`、`maybe_then_opt`、`maybe_then_personal_opt`、`now_then`）能写出的全部 514 条路，读普通的、可空的、个人数据、可空的个人数据与引用，都放行；手里的列换成别的类型或标记，每一条路都拒绝，说出的列是对的；其中三条多段的路放进每一个能写条件或单独写一列的位置，放行与拒绝各一遍；
  - `writes/far_rows_wbtest.mbt`，只用公开接口：两种数据库上查询给出的值、查询与策略按它筛出的行、规则读到的值；14 个位置各打开一次；同名而列的类型不同的实体，每个位置都拒绝。

- 分不出、照样放行的一种：手里的列不可空而模块里的可空，或反过来，又隔着可空的引用。路上没有记下写的是 `maybe_then` 还是 `maybe_then_opt`，两种声明读成同一个类型，读出的值也一样，所以无害；修复前隔一段时就是这样。不隔可空的引用时照样拒绝。

## 类别普查

比较两个类型、或按类型决定怎么读的地方：

| 处 | 怎样比 | 状态 |
|---|---|---|
| 列与声明是否相同（`C2`，`check/calling.mbt`） | 按段数算出能读成的类型 | covered |
| 引用是否指向那个实体（同上；`check/declared.mbt` 的 `C2.not_a_reference`） | 去掉外面的标记再看指向谁，几层都一样 | 不适用 |
| 实体在手里的与声明的是否一个样子（`C2`） | 整个实体相等，不沿引用 | 不适用 |
| 同一个凭证声明了两种类型（`C2`） | 凭证的类型相等，不沿引用 | 不适用 |
| 不重叠约束的两头是否同一种类型（`C71`） | 去掉外面的标记再比 | 不适用 |
| 策略给出的列是不是查询要的那一列（`read/hidden.mbt`） | 只比沿哪些引用、哪一列，不比类型 | 不适用 |
| 个人数据没有这一行还是已擦除（`read/hidden.mbt`） | 看列自己的类型，不看路的 | covered |
| 表达式的类型（`plan/typed.mbt`） | 每个运算只去掉它自己那一层 | 不适用 |
| 载荷、答案、设置与列的读写（`land`、`words`） | 去掉外面的标记再看 | 不适用 |

## Red-first

- `AXIOM_LAYERS=1 bash scripts/escape-proof.sh src/internal/examples 47881a34 'a column is found along*'` → `ESCAPE-PROOF: red [test-failure]`。
- `AXIOM_LAYERS=1 bash scripts/escape-proof.sh src/internal/examples/writes 47881a34 'a column along*'` → `ESCAPE-PROOF: red [test-failure]`，两条都红。
- 两条命令在修复提交上 → `ESCAPE-PROOF: green`。
