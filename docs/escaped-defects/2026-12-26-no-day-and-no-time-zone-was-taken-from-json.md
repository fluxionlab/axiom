# No day and no time zone was taken from JSON, however well it was written

```escaped-defect
issue: #63
tier: lightweight
mechanism: value-codec
module: given
lanes: contract
status: closed
fix-commit: 1c7b4c969699fbcde8d0d72a8a3f0ad8342f4902
```

日期与时区可以声明，但从 JSON 读载荷的一侧对这两种类型一律拒绝，写对的也拒。现在日期按 `2026-03-08` 读，不存在的日子与别的写法拒绝；时区按时区表里的名字读。

- 回归测试：`src/internal/given/given_test.mbt` 的 `a day and a time zone are taken as they are written`
- red-first：新引擎的修复与别的改动在同一个提交里，修复前的样子是在修复后的代码上只退回这一处得到的（去掉这两种的读法）→ `red [test-failure]`，`Err(("date", None)) != Ok(Int(1))`；修复后 → `green`
