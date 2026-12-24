# 迁移把机密列交给默认值生成器，又把错误的原文记进库里

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: migration, storage
lanes: contract, pg
status: closed
fix-commit: 77b2d319
```

## Escaped defect

- 症状：迁移给已有的行补一个新列时，默认值生成器收到整行，机密列在内。生成器报错，错误里引了那一行，原文就存进 `_MigrationRunState_.error_message`。内核自己的几句错误也引原文：不是小数的文字、不合法的状态、处理器交回的坏 JSON。
- 证据（测试输出，修复之前，SQLite，native）：生成器看到的列是 `id label pin token`；三种错误的原文都在 `error_message` 里；小数列收到文字，抛出的与存下的都是 `invalid decimal literal 'TOK-SECRET-1'`。
- 层：migration（`resolve_default_backfill_value`、`finish_migration_run`）、storage（`decimal_from_decimal_err`）。
- 根因（机制，而不是看得见的失败）：`finish_migration_run` 收一段文字，调用者把错误的文字给它；交行给应用的地方各自决定带不带机密列，迁移这一处没有人决定过。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：`src/migration/half_a_surrogate_pair_wbtest.mbt`，它断言原文记了下来；没有机密列。
- 逃逸证明（escape-proof 命令与结果）：无现有测试可运行：没有一条迁移测试声明机密列又看交给应用的行。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：迁移的测试没有把「列是不是机密」列成维度。
- 要补的覆盖（层、推导方法、目标文件）：`src/migration/migration_and_secrets_wbtest.mbt` 的前两条，两种库：生成器收到的列名；内核的、应用的、数据库的错误各一，抛出的带原文，记下的不带。
- 类别普查（修复后）：迁移交行给应用、或把错误写出去的地方。

  | 位置 | 状态 |
  |---|---|
  | 默认值生成器（单事务与分批，同一个函数） | covered |
  | `error_message`（两处记失败） | covered：参数的类型是 `StoredFailure`，给不进文字 |
  | 重算计算的处理器、计算自己的回调 | 仍收到机密列：计算本来就能依赖它们，新的声明层里要点名 |
  | 状态机与 `RecordStateMachine` 的非法状态 | 状态列是机密时写 `[REDACTED]`，没有单独的用例 |
  | 处理器交回的坏 JSON、坏小数 | 不引原文，没有单独的用例 |
  | 数据库的错误 | 抛给执行迁移的一方时照原样；值的类别先查过，见 `2026-12-25-sqlite-migration-keeps-a-value-of-another-kind.md` |

- 现在的做法：生成器的行经 `row_without_secrets`；`finish_migration_run` 只收 `StoredFailure`，与发件箱、触发器同一个类型。
- red-first 证明（修复后；命令与结果）：`bash scripts/escape-proof.sh --target native|js src/migration f80fcf20 'migration and secrets: *'` → native 与 js 都是 `ESCAPE-PROOF: red [test-failure]`，4 条全部失败（属于本条的是前两条）；修复之后两种库、native 与 js 全部通过
- 最小 schema 复现（下游报告时必填）：不适用。
- 依赖缺陷（仅 C2）：不适用。
