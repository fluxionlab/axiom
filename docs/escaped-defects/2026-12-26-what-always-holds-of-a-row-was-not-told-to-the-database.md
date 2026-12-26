# What always holds of a row was judged by the engine alone, and the database was not told

```escaped-defect
issue: #63
tier: full
mechanism: ddl-generation
module: land
lanes: wbtest, pg
status: closed
fix-commit: 1c7b4c969699fbcde8d0d72a8a3f0ad8342f4902
```

## Escaped defect

- 症状：实体上声明的恒定约束只由引擎拿读到的值判断，建表语句里没有。绕过引擎的写入，或引擎少锁了一行时的并发写入，都能把违反约束的行存进库里。
- 证据：退回这一处以后，在库里直接把一行改成违反约束的样子，成功：`"ok" != "CHECK_0"`。
- 层：land（建表与错误翻译）。
- 根因：约束只有一处实现，在引擎里。画像要求「约束在提交前由数据库核对」，唯一键和引用已经这样做，恒定约束没有。
- 修复：只涉及本行、两种数据库算法与引擎相同的条件，都建成 `CHECK … IS TRUE`；违反时翻译回它自己的拒绝码（`src/internal/land/row_check.mbt`）。涉及别的行，或数据库算法不同的，仍只由引擎判断。
- 最近的现有测试：`src/internal/land` 全包。
- 逃逸证明：新引擎的修复与别的改动在同一个提交里，修复前的样子是在修复后的代码上只退回这一处得到的（建表时不写这些约束），`src/internal/land` 172 条全绿，没有一条看得见。
- 逃逸类别与子类：B3 层次不对。
- 类别依据：约束有测试，但都经过引擎，引擎先拒绝了，看不出库里有没有。
- 类别普查（声明的约束在库里有没有）：

  | 约束 | 状态 |
  |---|---|
  | 唯一键、引用、不能为空 | covered：原来就由数据库核对 |
  | 恒定约束，能写成本行条件的 | covered：1500 行随机的值，引擎与数据库的结论逐条相同；直接改库被拒 |
  | 恒定约束，涉及别的行、个人数据、机密、JSON 或小数位数不同的数 | 只由引擎判断，靠锁保证 |
  | 进入某状态的条件（门） | 只由引擎判断：它说的是那一刻，不是一直成立 |

- red-first 证明（红在先跑到的那种数据库上就停；修复后两种都绿）：同一种退回，`src/internal/examples/writes` 的 `the kernel and the database say the same of what always holds of a row` → `red [test-failure]`；修复后 `green`。
- 最小 schema 复现：`src/internal/examples/writes/row_checks_wbtest.mbt`。
- 依赖缺陷（仅 C2）：不适用。
