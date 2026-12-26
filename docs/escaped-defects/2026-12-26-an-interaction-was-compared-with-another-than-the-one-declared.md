# An interaction handed in was compared with something else than what was declared

```escaped-defect
issue: #63
tier: full
mechanism: compile-validation
module: app, model
lanes: wbtest, pg
status: closed
fix-commit: 21e42536ce05060e8a4ec5365e34602a99a66d1b
```

## Escaped defect

- 症状，两次，同一处：
  1. 在模块装配时用 `when_asked` 给交互绑了规则的，每次派发都被当成「应用打开时没有这个交互」而中止。
  2. 第一次修（`5f0403d6a6774c1db45696d1a54101a619e446d1`）之后，交来的声明只要比打开时的少写几条规则，就被当成同一个，并且照打开时的规则执行。
- 证据：只与绑定后的那一份比时，连正确的派发也中止；只比交来的那么多条时，`says one, is given one: says none: done` 等 12 行，SQLite 与 PostgreSQL 各 6 行。
- 层：app（`App::known`），model（模块里存什么）。
- 根因：打开以后只留下绑定过规则的计划，原来声明的样子没有了，所以没有正确的东西可比。第一次修用「截到一样长」来猜，猜错的时候就放过去了。
- 修复：模块把交互原来声明的样子也留着，交来的声明与它整份比较；执行仍用绑定后的那一份。
- 最近的现有测试：`src/internal/outside` 与 `src/internal/examples/writes` 里经 `App` 派发的测试。
- 逃逸证明：新引擎的修复与别的改动在同一个提交里，修复前的样子是在修复后的代码上只退回这一处得到的（分别退回到两种比法），两个包里除这条新测试以外全绿。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：各例子的规则都写在交互上，没有一个经 `when_asked` 绑定后再从应用派发；第一次修只加了「多写」「写别的」，没有「少写」。
- 类别普查（自己写的规则 × 绑定的规则 × 交来的与声明的差在哪里）：

  | 声明 | 交来的 | 状态 |
  |---|---|---|
  | 自己没有，绑一条 | 写绑的那一条、写别的、写两条 | covered |
  | 自己一条，没有绑 | 没有、写别的、多一条 | covered |
  | 自己一条，绑一条 | 没有、写绑的那一条、两条都写 | covered |
  | 自己两条，没有绑 | 没有、只有第一条、只有第二条、次序相反、第二条不同 | covered |

  每一格都单独派发一次、在应用的事务里派发一次。只有决策函数的函数体不同的两份声明仍算同一份：计划里没有函数体，执行的始终是打开时检查过的那一个。
- red-first 证明（第一种比法红在先跑到的那种数据库上就停；修复后两种都绿；第二种两种数据库都红过）：分别只退回到两种比法，`src/internal/examples/writes` 的 `an interaction is known by all that it says itself, whatever rules it was given` → 都是 `red [test-failure]`；修复后 `green`。
- 最小 schema 复现：`src/internal/examples/writes/when_asked_wbtest.mbt`。
- 依赖缺陷（仅 C2）：不适用。
