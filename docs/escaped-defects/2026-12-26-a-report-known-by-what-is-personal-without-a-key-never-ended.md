# A report known by something personal, with no key to know it by, was taken in and never done

```escaped-defect
issue: #63
tier: full
mechanism: compile-validation
module: check
lanes: wbtest
status: closed
fix-commit: 1c7b4c969699fbcde8d0d72a8a3f0ad8342f4902
```

## Escaped defect

- 症状：交互按载荷里的内容认重，其中有个人数据或机密，而应用没有声明求摘要的密钥。应用照常打开；外部系统报来的事收下、登记，然后一直办不成，要到有人去看待处理才知道。
- 证据：退回这一处以后，这个声明没有被拒绝，与例子写明的拒绝不符。
- 层：check（打开时的检查）。
- 根因：引擎在派发时才发现没有密钥并中止。这在打开时就看得出来，但没有检查。
- 修复：新增检查 `C41.known_without_a_key`，打开时拒绝，写明是哪个交互、哪一项，以及怎样声明密钥。
- 最近的现有测试：`src/internal/examples/checks` 的 `each is opened, or refused with exactly these words`。原来没有这种声明的例子。
- 逃逸证明：退回这一处（不查密钥）后，该包只有要求这条拒绝的两个测试红，别的看不出少了它。
- 逃逸类别与子类：B2 缺实例。
- 类别依据：每条检查都要有例子，有测试看住；没有检查的错只能逐个想到。
- 类别普查（要用密钥的地方）：

  | 地方 | 状态 |
  |---|---|
  | 交互按个人数据或机密认重 | covered：上面的检查 |
  | 声明了密钥而打开时没有给 | covered：打开时原来就拒绝 |

- red-first 证明：新引擎的修复与别的改动在同一个提交里，修复前的样子是在修复后的代码上只退回这一处得到的（不查密钥）→ `src/internal/examples/checks` 的 `each is opened, or refused with exactly these words` 与 `without any one of the checks some example is not refused as it should be` 都是 `red [test-failure]`，点名 `C41.known_without_a_key`；修复后 `green`。
- 最小 schema 复现：`src/internal/examples/checks/silent_wbtest.mbt` 的 `known_without_a_key`。
- 依赖缺陷（仅 C2）：不适用。
