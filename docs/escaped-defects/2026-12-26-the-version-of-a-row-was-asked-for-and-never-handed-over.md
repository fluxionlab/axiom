# The version of a row was asked for and never handed over

```escaped-defect
issue: #63
tier: capability
mechanism: capability-gap
module: model, plan, read, engine, app
lanes: wbtest, compile, pg
status: closed
fix-commit: 23b941628ddb6d2dedc415f9afcab17a76de5607
```

载荷里的一项写了 `seen=true`，调用者就必须说明看过的是哪个版本。可是查询与派发的答复都不交出版本，调用者只能自己数，或者另存一列。

- 设计：版本是一个不透明的值 `Version[E]`，带着它属于哪一行。在 `id()` 能写的地方都能写 `version()`；引用指向的那一行用 `version_of(..)`，引用可以为空时用 `version_of_opt(..)`。派发的答复用 `version(实体, id)` 取，只有这次造出的行与这次比较过版本的行才有，所以调用者不会经它得知别的行变没变；重发得到的答复没有版本。给回去时写 `seen=[i.order.looked_at(version)]`，代替原来的 `Map[String, Int32]`。
- 拿错了会怎样：另一个实体的版本编译不过；同一实体另一行的版本以 `bad_value` 拒绝，规则是 `version_of_the_row`；不成样子的文本也是 `bad_value`，规则是 `version`；版本旧了照旧是 `stale_version`。
- 版本什么时候变：派发写了这一行自己的列就变。框架算出来的列变了不算新版本，`Version[E]` 的说明里写着。
- 新增的公开接口：`src/model` 的 `Version[E]`、`Looked[I]`、`looked_at`、三个查询写法；`src/app` 的 `Done::version`，`dispatch` 的 `seen` 换了类型。`src/trial` 的 `Trial::version` 是随后加的，让例子说得出旧的一版与还没有的一版。
- 覆盖：`src/internal/examples/writes/looked_at_wbtest.mbt` 的五条，两种数据库都跑：查询交出的版本给派发、派发交出的给下一次；看过同一版的两人只成一个；引用指向的行；不成样子的与另一行的版本；派发只说造出的与比较过的。编译不过的写法在 `scripts/must-not-compile/src/refused/rows.mbt`。
- 判别力：在修复后的代码上去掉「版本属于这一行」那一处核对，`text that is no version, and the version of another row, are refused…` 变红，另外 7 条名字里带 version 的测试仍绿；放回后全绿。
