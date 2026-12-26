# The same JSON written in another way was taken for something else

```escaped-defect
issue: #63
tier: full
mechanism: value-codec
module: engine, land
lanes: contract, wbtest, pg
status: closed
fix-commit: 64813f1343650767f8d5f3ccda1b2063b410e02e
```

## Escaped defect

- 症状：一份 JSON 换了键的次序，或把 `1.0` 写成 `1`，意思不变，却被当成另一份：
  - 同一个请求再发一次，得到 `replay_mismatch`，不是当时的答复；
  - 外部系统把同一个答复再说一次，被当成与先前不一致的第二个答复，待处理里多出一条。
- 证据：在 `8458df52` 上，`"replay_mismatch" != "replayed"`；答复一侧 `Some("first") != Some("no")`；答复里有个人数据时，修了前一半以后仍是 `Other("e1") != Same("e1", None)`。
- 层：engine（`payload.mbt` 求键与摘要）；land（`heard.mbt` 比较两次答复）。
- 根因：JSON 在计划的值里是一段文字，保留来时的写法。比较时按值比，没有按列的类型比，于是比的是写法。落库一侧早有带类型的比较（`src/internal/land/same.mbt`），这几处没有用。
- 修复：请求的键与摘要先把 JSON 写成同一种写法再求；答复的比较、答复里个人数据的比较都改用 `same.mbt` 的 `same(ty, a, b)`，没有另写一份。提交依次是 `0d8c8063f4e8165606185a0d9dba5d2396fb0d80`、`aadf53e58ccd73d77ec87dadbdc96fbace75c062` 与上面的一个。
- 最近的现有测试：`src/internal/engine/properties_test.mbt` 的 `asked again with JSON in which one digit of a great number is another, it is not the same`；`src/internal/land/landing_wbtest.mbt` 的 `an answer is taken back, told again, or does not agree`。
- 逃逸证明：`bash scripts/escape-proof.sh src/internal/engine 8458df52 'asked again with JSON*'` 与 `… src/internal/land 8458df52 '*an answer is taken back, told again*'` → 都是 `green`。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：测过「不同的要认出不同」，没有测「写法不同而意思相同」。
- 类别普查（比较可能含 JSON 的值的地方）：

  | 地方 | 状态 |
  |---|---|
  | 请求的键与摘要；答复；答复里的个人数据 | covered |
  | 落库时一列变没变；注销时留没留下 | covered：原来就带类型 |
  | `engine/rows.mbt` 改一行 | 不带类型；落库时会再按类型比一次，相同的不写，看不出差别 |
  | `engine/basis.mbt` 决策看过的值后来变没变 | 不带类型；只换写法时会中止，不会写错。没有改 |
  | `engine/ending.mbt` 告诉应用哪几列变了 | 不带类型；只换写法时会多报一列。没有改 |
  | 其余在引擎里比较两个值的地方 | 比的是派生列、引用、拷贝来的值，没有找到能看出差别的写法（读代码所得，没有跑） |

- red-first 证明（`AXIOM_LAYERS=1`；引擎的一条红在先跑到的那种数据库上就停；修复后两种都绿；落库的两种各一条，都红过）：
  - `bash scripts/escape-proof.sh src/internal/engine 8458df52 'the same JSON in other words*'` → `red [test-failure]`；
  - `bash scripts/escape-proof.sh src/internal/land 8458df52 '*the same answer written in another way*'` → `red [test-failure]`，SQLite 与 PostgreSQL 各一条；
  - 修复后都是 `green`。
- 最小 schema 复现：在测试文件里。
- 依赖缺陷（仅 C2）：不适用。
