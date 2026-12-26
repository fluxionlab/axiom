# A decision may say that what follows from it adds to the rows it went by

```escaped-defect
issue: #63
tier: capability
mechanism: capability-gap
module: model, engine
lanes: wbtest, pg
status: closed
fix-commit: 1c7b4c969699fbcde8d0d72a8a3f0ad8342f4902
```

决策看过一组行，随后的规则又往这一组里加一行，派发会中止：没有人再数一次，这通常是错的。但「看过没有冲突的时段，然后占下这个时段」就是要加这一行，而以前没有办法说明，正确的声明也办不成。

- 设计：在声明要看哪一组的地方写明原因，`protects_set(…, may_grow="…")`。不写时照旧中止，报错里会指出这个写法。只放过这一组多出行；看过的行自己变了照旧中止。用现有的写法组合不出来：让会拒绝的检查重新数一次，得到的数已经包含刚加的那一行。
- 新增的公开接口：`src/model` 的 `protects_set` 多一个可选参数 `may_grow`，已有的声明不用改。
- 覆盖：`src/internal/examples/writes/room_for_wbtest.mbt` 的 `what follows from a decision adds one of the rows it went by only where it is said why`。不写原因三次都中止；写明后第一次成功，时段重叠的以它自己的拒绝码拒绝，不重叠的成功（写明原因的两种数据库都跑）。
- 判别力：新引擎的修复与别的改动在同一个提交里，修复前的样子是在修复后的代码上只退回这一处得到的（不理会写明的原因）→ `red [test-failure]`，`["stopped", "stopped", "stopped"] != ["ok", "no_room", "ok"]`。
