# A cell that only the framework writes was passed over in silence when a decision gave it

```escaped-defect
issue: #63
tier: full
mechanism: error-classification
module: engine
lanes: contract, pg
status: closed
fix-commit: cb179fe0ab49472eeab8deb29d3cc40a0e23fd34
```

## Escaped defect

- 症状：决策交出一行时，给了只有框架能写的列（发起者、派生列、单号、跟着别的列走的那一端），派发返回成功，给的值不见了，没有任何提示。测试放进去的种子行给了单号，也被换成下一个号。
- 证据：在 `8458df52` 上，三种列各试一次，派发的结局都是 `done`：`["by: done", "no: done", "of_box: done"] != []`；种子行给 5 号，库里没有 5。
- 层：engine（`src/internal/engine/rows.mbt` 的 `row_of`）。
- 根因：组成一行时，框架写的列直接由框架算，从不看交出的行里有没有给，因此丢掉的值没有人报。种子行走同一条路，它给的单号同样被丢。
- 修复：决策给了这种列就中止，写明是哪条规则、哪个实体的哪一列。种子行给的单号照写；落库时原有的 `count_on` 会把这一组的末号提到不小于它。
- 最近的现有测试：`src/internal/engine/properties_test.mbt` 的 `a row is the same whoever makes it, and what looks at it sees what the engine has put in`。它只看框架填了什么，不给这些列。
- 逃逸证明：`bash scripts/escape-proof.sh src/internal/engine 8458df52 'a row is the same whoever makes it*'` → `green`。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：测试本身有效，缺「决策给了不该由它给的列」这一维。
- 类别普查（修复后）：

  | 谁给 | 哪种列 | 状态 |
  |---|---|---|
  | 决策 | 发起者、单号、跟着别的列走的一端 | covered：中止 |
  | 决策 | 不存在的列、不能由它出生的状态 | covered：同一个测试 |
  | 决策 | 派生列 | 走同一处判断，没有单独的例子 |
  | 种子行 | 单号，比末号大、比末号小各一次，之前数过与没数过 | covered |
  | 种子行 | 派生列 | 仍不出声地丢掉：测试门面的说明写着要留空。只影响测试，不影响应用数据 |

- red-first 证明（`AXIOM_LAYERS=1`；前一条两种数据库都红，后一条红在先跑到的那种数据库上就停；修复后两种都绿）：
  - `bash scripts/escape-proof.sh src/internal/engine 8458df52 'a state nothing is born in*'` → `red [test-failure]`，`properties_test.mbt` 里列出三种列都是 `done`；
  - 同上，`'after a number a test has given*'` → `red [test-failure]`，库里没有 5 号；
  - 修复后两条都是 `green`。
- 最小 schema 复现：在测试文件里。
- 依赖缺陷（仅 C2）：不适用。
