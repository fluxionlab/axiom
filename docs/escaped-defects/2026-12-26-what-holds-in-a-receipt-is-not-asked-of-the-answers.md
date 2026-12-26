# 外部过程的答复不合声明里的检查，照样写库

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: runtime
lanes: wbtest, pg
status: closed
fix-commit: 2f8614a1
```

## Escaped defect

- 症状：分组写明「重量不小于 1」，放进外部过程的回执。对方答 -5，照样办成：行进入下一个状态，列写成 -5，没有人知道。回执里的记录写了检查也一样。两种数据库相同。同一个分组放进动作的载荷，-5 会被拒绝。
- 层：新引擎的声明（`src/model/outside.mbt`）与派发（`src/internal/engine/outside.mbt`）。
- 根因：`process(..)` 只取回执的列，丢掉随分组带来的检查；派发核对动作的载荷，却不核对答复。
- 最近的现有测试：`src/internal/examples/writes/groups_wbtest.mbt`，只把分组放进实体与动作的载荷，没有放进回执。
- 逃逸类别与子类：B1 缺维度（检查写在哪里 × 分组与记录放在哪里）。
- 现在的做法：每个答复在行锁住之后核对，不合的一概不写，行留在原来的状态，以检查的代码留在待处理的清单里，与规则拒绝它相同。分组或记录的检查若沿引用去看别的行，启动时拒绝（`C60.answer_checked_elsewhere`），因为核对答复时不锁别的行；记录的那一半在 `cfcfd30a` 补上。
- 没有选「启动时拒绝这样声明」：分组的说明写明检查「在行里、在载荷里都成立」，拒绝会使带检查的分组不能用在回执里。
- 补的覆盖：`src/internal/examples/writes/answers_hold_wbtest.mbt`，两种数据库；`src/internal/examples/unfit_wbtest.mbt` 的 `answer_checked_elsewhere` 与 `answer_checked_elsewhere_in_record`。

## 类别普查

答复都经过派发里的同一处（`answered`）。检查来自分组或记录，各走一遍：

| 答复从哪里来、什么时候来 | 状态 |
|---|---|
| 对方直接来答 | covered |
| 处理函数当场带回；事后查询得到 | covered（应用自己的循环） |
| 行已经走开之后才到（`late_does`） | covered |
| 与先前办成的相反（`turned_does`） | covered |
| 从待处理的清单里再试一次 | covered |
| 失败、不知道 | 没有回执的列，不涉及 |

## Red-first

- `AXIOM_LAYERS=1 bash scripts/escape-proof.sh src/internal/examples/writes d538ed30 '*held to the same'` 与同一命令换成 `'*an answer*'` → 都是 `ESCAPE-PROOF: red [test-failure]`，直接来答的红在 `"done" != "no_weight"`。（测试取自 `2f8614a1`）
- 在 `2f8614a1` 上，两条命令都是 `ESCAPE-PROOF: green`。
