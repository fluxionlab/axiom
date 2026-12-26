# A refused report kept personal data of nobody known, and nobody was told

```escaped-defect
issue: #63
tier: full
mechanism: admission-policy
module: outside, land, app
lanes: wbtest, pg
status: closed
fix-commit: 1c7b4c969699fbcde8d0d72a8a3f0ad8342f4902
```

## Escaped defect

- 症状：外部系统报来的事被拒绝后留在待处理里，里面的个人数据也留着。当事人注销时这些数据不会删，待处理里也看不出来。
- 证据：退回这一处以后，`("too_early", []) != ("too_early", ["name"])`；此时库里仍存着那个名字。
- 层：outside（待处理清单），land（查哪些是「不知道是谁的」），app（交给应用）。
- 根因：载荷里的个人数据没有写明是谁的，注销时按人去找就找不到它。框架知道有这样的数据，但没有告诉任何人。
- 修复：待处理的每一条写明里面哪几项是不知道是谁的个人数据（`App::unfinished` 的 `personal`）；关掉这一条就删掉它们。
- 根治要靠声明：载荷里的项现在能说出自己是谁的（`held_by`、`held_by_one`，在 `47d0dc41` 并入）。说了的，注销这个人时一并删去。没有说的仍不会随注销删去，要等有人关掉这一条；清单会把这样的项标成不属于任何人。
- 最近的现有测试：`src/internal/outside/receive_wbtest.mbt` 的 `a refusal is an end: it is left for somebody and holds nothing up`。
- 逃逸证明：新引擎的修复与别的改动在同一个提交里，修复前的样子是在修复后的代码上只退回这一处得到的（清单里不写这几项），`src/internal/outside` 122 条、`src/internal/land` 172 条全绿。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：待处理有测试，注销也有测试，没有把「被拒绝后留下」与「当事人注销」放在一起试。
- 类别普查（个人数据留在哪里，注销时怎样）：

  | 地方 | 状态 |
  |---|---|
  | 行、事件、要发的请求里，写明是谁的 | covered：注销时删，原来就有测试 |
  | 办成的外部消息 | covered：办成就删 |
  | 被拒的外部消息，不知道是谁的 | covered：清单写明，关掉即删 |

- red-first 证明（红在先跑到的那种数据库上就停；修复后两种都绿）：同一种退回，`src/internal/examples/writes` 的 `refused and left over, it says which personal data in it is of nobody known, until it is closed` → `red [test-failure]`；修复后 `green`。
- 最小 schema 复现：`src/internal/examples/writes/told_twice_wbtest.mbt`。
- 依赖缺陷（仅 C2）：不适用。
