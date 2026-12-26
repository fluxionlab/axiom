# A change that is not given was written in one way and read in another

```escaped-defect
issue: #63
tier: lightweight
mechanism: value-codec
module: engine
lanes: wbtest, contract, pg
status: closed
fix-commit: 1c7b4c969699fbcde8d0d72a8a3f0ad8342f4902
```

载荷里可以说「这一列改成什么」，也可以不提。不提，声明一侧写成空记录，引擎一侧只认空值，于是正确的派发以「is not of its type」中止。现在进来时统一成一种（空记录），求键和摘要也用这一种，所以两种说法是同一个请求。

- 回归测试：`src/internal/examples/writes/edits_wbtest.mbt` 的 `a change that is not given leaves the column as it is`；`src/internal/engine/once_test.mbt` 里同一请求的两种说法
- red-first：新引擎的修复与别的改动在同一个提交里，修复前的样子是在修复后的代码上只退回这一处得到的（引擎只认空值）→ 前一个测试 `red [test-failure]`，`broken: EditPage.size is not of its type`；修复后 → `green`
