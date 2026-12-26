# A plan that forgot the lock on whoever asks was not noticed

```escaped-defect
issue: #63
tier: full
mechanism: concurrency-race
module: engine
lanes: contract, pg
status: closed
fix-commit: 0ce8be02ac4cf96949cf333c7922d390c3e065f9
```

## Escaped defect

- 症状：锁计划里漏了发起者那一行的锁时，派发照常成功。发起者可能在「看他有没有资格」与提交之间被停用或注销，而事情照样以他的名义办成。
- 证据：在 `8458df52` 上，把每个交互的计划里发起者那条锁逐条拿掉，派发的结局是 `done`，不是中止。
- 影响：现有的计划都带着这条锁，没有查到真的漏掉的计划。少的是「漏了就中止」这一道核对：别的行没有锁就写会中止，唯独这一行不会。
- 层：engine（`src/internal/engine/step.mbt` 的 `asked`）。
- 根因：是否持有锁只在写一行、按一行作判断时核对；在锁内重看发起者资格时，直接读库，不核对。
- 修复：重看资格之前逐层核对发起者的行是持有的，或已知不存在；都不是就中止（`src/internal/engine/caller.mbt`）。
- 最近的现有测试：`src/internal/engine/properties_rows_test.mbt` 的 `whichever lock the plan forgets, the dispatch says so and does nothing`。它把发起者与「事关谁」两种锁排除在外。
- 逃逸证明：`bash scripts/escape-proof.sh src/internal/engine 8458df52 'whichever lock the plan forgets*'` → `green`。
- 逃逸类别与子类：B2 缺实例。
- 类别依据：测试逐条拿掉计划里的锁，是对的做法；这两种锁被明写着排除了。
- 类别普查（锁按 `LockPlan.why` 分）：

  | 为什么要锁 | 状态 |
  |---|---|
  | 发起者 | covered：`the lock on whoever asks is missed when the plan forgets it` |
  | 事关谁（注销） | covered：`the lock on whom something is about is missed when the plan forgets it`，`8458df52` 上已经是绿的 |
  | 其余各种 | covered：原来的测试 |

- red-first 证明（`AXIOM_LAYERS=1`；红在先跑到的那种数据库上就停；修复后两种都绿）：`bash scripts/escape-proof.sh src/internal/engine 8458df52 'the lock on whoever asks*'` → `red [test-failure]`，在目标断言；修复后 `green`。
- 最小 schema 复现：在测试文件里。
- 依赖缺陷（仅 C2）：不适用。
