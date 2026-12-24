# An error about a decimal that does not fit shows a value computed from what the database holds

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: storage, computations, async_computations
lanes: facade-e2e, pg, wbtest
status: closed
fix-commit: 5e6093d3a4a5a087f9d0146f89e8cd08f5f3cbb0
```

复核 `2026-12-20-action-context-atomic-writes-skip-derived-guard.md` 的修复时发现，是更早就有的缺陷，在同一个 PR 里修复。不另开 issue。

## Escaped defect

- 症状：标了 `Secret` 的十进制列，增量之后超出精度，SQLite 上的错误里带着相加的结果。减去增量就是库里的机密值。
- 证据（`0c3593a7`）：`Decimal(6, 2)` 的机密列，库里 9876.54，增量 200，错误是 `atomic_delta_in_tx result '10076.54' overflows Decimal(6, 2) on column 'held'`。对这一列求和的计算超出精度时，SQLite 与 PostgreSQL 上都报 `decimal output '10076.54' overflows Decimal(6, 2)`：新建一行 200，就得到原来的合计。
- 层：storage、computations、async_computations。
- 根因：抹去机密值靠的是「已知机密值」的名单，名单里有收到的值与读出的旧值，没有由它们算出来的值。这几处把算出来的值写进了错误。
- 最近的现有测试：`src/action_atomic_write_events_test.mbt` 的 `the secret values of an atomic write…`，只有文本列；`src/runtime/computation_step_secrets_test.mbt`，没有超出精度的情形。应负责的 lane：facade-e2e。
- 逃逸证明：两者在 `0c3593a7` 上通过（该提交的 `bash scripts/ci.sh` 退出码 0）。结论是「green：测试跑了，但看不见」。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：测试机制正常，缺的是「由机密值算出来的值」这一维。

## 修复

错误里不带值，只写精度与列名。

**测试**：`src/decimal_overflow_tells_no_value_test.mbt`（增量、求和，两种库）；`src/async_computations/field_patch_eval_wbtest.mbt` 的 `a patch whose decimal does not fit its column is refused without the value`。

**red-first 证明**（修复前 `0c3593a7`，修复后 `ac74abbd`，native 与 js）

| 命令（`bash scripts/escape-proof.sh --target <t>` 之后） | 目标 | `0c3593a7` | `ac74abbd` |
|---|---|---|---|
| `src <ref> "*a decimal that does not fit*"` | native | red（0 过 / 1 败） | green（1 过 / 0 败） |
| `src <ref> "*a decimal that does not fit*"` | js | red（0 过 / 1 败） | green（1 过 / 0 败） |
| `src/async_computations <ref> "*a patch whose decimal*"` | native | red（0 过 / 1 败） | green（1 过 / 0 败） |
| `src/async_computations <ref> "*a patch whose decimal*"` | js | red（0 过 / 1 败） | green（1 过 / 0 败） |

**类别普查。** 产品代码里关于十进制数放不下的全部报错（`grep fits_precision`，以及取整失败的报错）：

| 位置 | 值从哪里来 | 状态 |
|---|---|---|
| `src/storage/concurrency_primitives.mbt` `validate_returned_decimal_precisions` | 库里的值加增量 | covered |
| `src/computations/agg_common.mbt` `encode_decimal_output`（求和、平均、极值、查找、按键投影、补丁共用） | 计算从库里算出 | covered |
| `src/async_computations/field_patch_eval.mbt` `coerce_sql_value_for_column` | 补丁由宿主行算出 | covered |
| 同一文件，字面量两处 | schema 里写的字面量 | 不适用 |
| `src/storage/decimal_codec.mbt` `encode_decimal_for_column` 等 | 调用方给的值 | covered（既有）：收到的机密值在名单里，会抹去 |
| `src/storage/schema_codec.mbt` | 调用方给的 JSON | 不适用：不是库里读出的 |
| `src/migration/recompute_executor.mbt` | 迁移时应用的回调交回的值 | 不适用：报给执行迁移的人，不经派发 |
| `src/storage/rich_queries.mbt` `parse_int64_from_sql_value` | 聚合查询的结果不是整数 | 只读过代码：整数列的聚合不会给出小数，没有找到能触发的写法 |
| `src/computations/patch_eval.mbt` `patch_decimal_to_float` | 十进制数转浮点数失败 | 只读过代码：能打印的十进制数都能解析，没有找到能触发的写法 |

PostgreSQL 自己报的 `numeric field overflow` 不带值；驱动只取主消息，不取带整行的 `DETAIL`。
