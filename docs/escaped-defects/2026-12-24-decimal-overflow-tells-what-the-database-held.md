# An error about a decimal that does not fit shows a value computed from what the database holds

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: storage, computations, async_computations
lanes: facade-e2e, pg, wbtest
status: closed
fix-commit: 0a204a4bb475bac1c3be670b4c93a1ba391ab405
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

错误里不带值，只写精度与列名。前三处在 `5e6093d3`，列写入的共用编码在 `0a204a4b`。

**测试**：`src/decimal_overflow_tells_no_value_test.mbt`（增量、字典与列上的求和，两种库；列写入的共用编码，两种方言）；`src/async_computations/field_patch_eval_wbtest.mbt` 的 `a patch whose decimal does not fit its column is refused without the value`。

**red-first 证明**（修复前 `0c3593a7`，修复后 `0a204a4b`；第二组在 `ac74abbd` 上跑，之后没有改到它测的代码；native 与 js）

| 命令（`bash scripts/escape-proof.sh --target <t>` 之后） | 目标 | `0c3593a7` | 修复后 |
|---|---|---|---|
| `src <ref> "*is refused without the value*"` | native | red（0 过 / 3 败） | green（3 过 / 0 败） |
| `src <ref> "*is refused without the value*"` | js | red（0 过 / 3 败） | green（3 过 / 0 败） |
| `src/async_computations <ref> "*a patch whose decimal*"` | native | red（0 过 / 1 败） | green（1 过 / 0 败） |
| `src/async_computations <ref> "*a patch whose decimal*"` | js | red（0 过 / 1 败） | green（1 过 / 0 败） |

**类别普查。** 产品代码里关于十进制数放不下的全部报错（`grep fits_precision`，以及取整失败的报错）：

| 位置 | 值从哪里来 | 状态 |
|---|---|---|
| `src/storage/concurrency_primitives.mbt` `validate_returned_decimal_precisions` | 库里的值加增量 | covered |
| `src/computations/agg_common.mbt` `encode_decimal_output`（求和、平均、极值、查找、按键投影、补丁共用） | 计算从库里算出 | covered |
| `src/async_computations/field_patch_eval.mbt` `coerce_sql_value_for_column` | 补丁由宿主行算出 | covered |
| 同一文件，字面量两处 | schema 里写的字面量 | 不适用 |
| `src/storage/decimal_codec.mbt` `encode_decimal_for_column` | 写进列的值与条件里的值：动作给的，或自定义计算交回、写入的 | covered：动作给的机密值本来就会抹去，计算算出来的不在名单里 |
| 同一文件 `decimal_to_scaled_int64` | schema 里的字面量、查询条件的值 | 不适用：不是库里读出的 |
| 同一文件 `decimal_from_decimal_err` | 不是十进制数的文本 | 没有改：报的是格式不对，不是放不下；自定义计算把机密文本写进十进制列才会带出，只读过代码 |
| `src/computations/lookup.mbt`、`src/migration/set_backfill.mbt` | 从库里算出 | 不适用：放不下时交回空，不报错 |
| `src/storage/schema_codec.mbt` | 调用方给的 JSON | 不适用：不是库里读出的 |
| `src/migration/recompute_executor.mbt` | 迁移时应用的回调交回的值 | 不适用：报给执行迁移的人，不经派发 |
| `src/storage/rich_queries.mbt` `parse_int64_from_sql_value` | 聚合查询的结果不是整数 | 只读过代码：整数列的聚合不会给出小数，没有找到能触发的写法 |
| `src/computations/patch_eval.mbt` `patch_decimal_to_float` | 十进制数转浮点数失败 | 只读过代码：能打印的十进制数都能解析，没有找到能触发的写法 |
| `src/computations/patch_eval.mbt`，`FieldPatch` 的值写进整数列（`Int overflow from Decimal`、`expects Int, got fractional Decimal`、`expects Int, got non-integer Float`、`expects Int, got Text`，以及 `AddInt` 与 `SubInt` 的 `delta_expr expects Int, got`），写进浮点数列（`expects Float, got`） | 补丁由宿主行算出 | **没有关**：错误仍带值 |
| `src/async_computations/field_patch_eval.mbt` `parse_int64_str_checked`，十进制数或文本写进整数列（`Int64 overflow parsing`、`cannot parse … as Int64`） | 补丁由宿主行算出 | **没有关**：错误仍带值。定时触发器执行补丁时，以前还会存进 `_ScheduledTrigger_.last_error`；现在那里只存错误的类别与代码，见 `2026-12-25-a-value-that-is-also-a-secret-is-taken-out-of-what-is-worked-with.md`。`DrainTriggerOutcome` 交回的错误仍是文字，去掉了宿主行的机密值，去不掉由它们算出的值（只读过代码） |

最后两行是修复之后的复查查出的，在 `0c3593a7` 之前就有，不是放不下十进制精度的报错，所以上面的 `grep` 没有列出。另行修复，这里没有修。

PostgreSQL 自己报的 `numeric field overflow` 不带值；驱动只取主消息，不取带整行的 `DETAIL`。
