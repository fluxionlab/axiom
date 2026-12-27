# 载荷里叫 `id` 的一项，读到的是别的编号

```escaped-defect
issue: #63
tier: full
mechanism: plan-inference
module: engine, land, outside
lanes: wbtest, pg
status: closed
fix-commit: 457864c1
```

- 现象：交互的一个参数叫 `id`。
  - 规则按它去找行（`by_id(e[i.pail], missing=skip(..))`），找不到，什么也不做，也没有人知道；同一份声明里把它改叫 `pail_id` 就对。
  - 载荷里的个人数据说成是 `id` 指的那个人的（`held_by`），落库时归不到任何人，注销那个人时抹不掉。报告留给人处理时也是这样。
  - 记录里叫 `id` 的一项，它的检查读到的是文字而不是数，整件中止。
- 根因：一行有自己的编号，没有人声明它，「这一行就是他本人」的个人数据按列名 `id` 去问它；实体不许有叫 `id` 的列，所以对行没有歧义。载荷与记录不是行，却借用了读行的同一段代码：引擎读到的是这次派发的编号，收报告的一处读到的是空字。规则问起因自己的编号另有写法（`IdOf`），没有哪一处真的在用 `id` 问载荷的编号，所以两者在声明里本来就分得开，不需要拒绝这个名字。
- 修复：三处各在「站在载荷或回答里」时按名字取那一项，站在行上时照旧：
  - `src/internal/engine/view.mbt` 的 `Eyes::read`；
  - `src/internal/land/heard.mbt` 的 `Writer::whose`，不再造一个编号为空的假行；
  - `src/internal/outside/outgoing.mbt` 的 `Desk::told_by`，回答里的一项同样处理。
- 最近的现有测试：`reported_of_guests_wbtest.mbt` 与 `letters_wbtest.mbt` 走过同样的几条路，参数都叫 `guest_id`、`visit_id` 这类名字，换成 `id` 才看得见。
- 逃逸类别与子类：B1 缺维度，作者起的名字与引擎自己用的名字相同。
- 普查（按名字取载荷、记录或回答里一项的每一处）：

| 哪里 | 叫 `id` 时 | 覆盖 |
|---|---|---|
| 规则、决策、检查读载荷的一项，并由它走到行 | 修了 | `covered` |
| 记录里一项的检查 | 修了 | `covered` |
| 规则读回答的一项（`answer`） | 本来就按名字取 | `covered` |
| 派发时，载荷里个人数据是谁的 | 修了 | `covered` |
| 收下的报告里个人数据是谁的 | 修了 | `covered` |
| 收下的回答里个人数据是谁的 | 修了 | `covered` |
| 查询的参数，与查询给出的一列 | 本来就按名字取 | `covered` |

- 回归测试：`src/internal/examples/writes/item_called_id_wbtest.mbt`，同一件事各用一个别的名字与 `id` 做一遍，两种数据库都走。
- 逃逸证明：`bash scripts/escape-proof.sh src/internal/examples/writes 0f34c0ec '*called id*'` 为 red [test-failure]；在修复提交上为 green。
- 相关：同名分不清还有另一处，过程或交互与实体同名时也按名字认错来路，见 `2026-12-27-what-another-system-tells-of-somebody-stayed-when-he-was-erased.md`。
