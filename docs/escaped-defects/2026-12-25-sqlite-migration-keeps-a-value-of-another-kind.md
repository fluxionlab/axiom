# SQLite 上，迁移把不是这一列类别的值写进列里，报成功

```escaped-defect
issue: #23
tier: full
mechanism: dialect-divergence
module: migration
lanes: contract, pg
status: closed
fix-commit: 77b2d319
```

本条关闭写面关闭任务账本的 OOS-107。

## Escaped defect

- 症状：默认值生成器或重算的处理器给整数列一段文字。SQLite 上迁移报成功，列里是那段文字；PostgreSQL 上迁移失败，数据库的错误里引了那段文字。
- 证据（测试输出，修复之前，SQLite，native）：整数、时间、浮点、布尔、JSON 五种列，生成器与处理器两条路，都是 `done; made Text("TOK-SECRET-1")`；小数列被拒绝，但错误里带着值。
- 层：migration（`resolve_default_backfill_value`、`write_computation_columns_in_tx`）。
- 根因（机制，而不是看得见的失败）：值的类别没有人查，靠数据库拒绝；SQLite 的列不限制存什么。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：`src/migration/hard_delete_output_wbtest.mbt` 的 `a rebuild refuses a value of _isDeleted_ that is no boolean, as the scheduler does`，只查 `_isDeleted_` 一列。
- 逃逸证明（escape-proof 命令与结果）：在 `f80fcf20` 的工作树里 `bash scripts/escape-proof.sh --target native|js src/migration f80fcf20 'a rebuild refuses a value of _isDeleted_ that is no boolean, as the scheduler does'`（用当时的测试）→ native 与 js 都是 `ESCAPE-PROOF: green`，1 条通过：不涉及别的列。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：测试里的生成器与处理器交回的值都是对的类别。
- 要补的覆盖（层、推导方法、目标文件）：`src/migration/migration_and_secrets_wbtest.mbt` 的后两条，两种库：六种列乘两条路，给一段不对的文字；一条给对的。
- 类别普查（修复后）：迁移把应用给的值写进列的地方。

  | 位置 | 状态 |
  |---|---|
  | 默认值生成器 | covered |
  | 重算的处理器、异步完成的处理器、计算自己的输出（同一个写函数） | covered：用处理器测 |
  | 全局字典的值 | 不查：字典没有列的类别 |
  | 自定义类型的列 | 不查：由应用登记的编码管 |
  | 迁移以外的普通写入 | 不在本条：SQLite 上同样照收，已报给登记的一方 |

- 现在的做法：`refuse_value_of_other_kind` 在写之前查，收的是 PostgreSQL 也收的写法，错误只写列名与要的类别。
- red-first 证明（修复后；命令与结果）：`bash scripts/escape-proof.sh --target native|js src/migration f80fcf20 'migration and secrets: *'` → native 与 js 都是 `ESCAPE-PROOF: red [test-failure]`，4 条全部失败（属于本条的是后两条）；修复之后两种库、native 与 js 全部通过
- 最小 schema 复现（下游报告时必填）：不适用。
- 依赖缺陷（仅 C2）：不适用。
