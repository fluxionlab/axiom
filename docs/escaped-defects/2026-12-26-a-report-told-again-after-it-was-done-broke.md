# A report that was told again after it was done broke, for what was personal in it was gone

```escaped-defect
issue: #63
tier: lightweight
mechanism: error-classification
module: engine, land
lanes: wbtest, pg
status: closed
fix-commit: 1c7b4c969699fbcde8d0d72a8a3f0ad8342f4902
```

外部系统报来的事办成之后，里面不再需要的个人数据就删掉。同一件事再报一次时，引擎先拿删剩的内容校验类型，于是中止，而不是给出当时的答复。现在先按登记号找当时的答复，找到就直接返回，不再看内容。

- 回归测试：`src/internal/examples/writes/told_twice_wbtest.mbt` 的 `told once more after it was done, it is known again, whoever was erased meanwhile`
- red-first：新引擎的修复与别的改动在同一个提交里，修复前的样子是在修复后的代码上只退回这一处得到的（先校验内容，再找答复）→ `red [test-failure]`，`broken: Named.name is not of its type`；修复后 → `green`
