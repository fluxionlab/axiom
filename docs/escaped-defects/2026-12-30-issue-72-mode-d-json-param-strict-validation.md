# Mode D `Expr::JsonObject` 静默降级非法 JSON 为字符串且参数入口漏检标量 `ColumnValueType::Json`

```escaped-defect
issue: #72
tier: full
mechanism: error-classification
module: engine
lanes: pg
status: closed
fix-commit: 83e1168e45558661d600373d0210af590ae14360
```

同机制既有条目：`grep -l 'mechanism: error-classification' docs/escaped-defects/*.md` 命中 9 条（含 `2026-12-25-what-a-telemetry-sink-fails-with-is-dropped.md`、`2026-12-24-outputs-dropped-without-a-word.md`、`2026-12-24-state-of-an-undeclared-computation-cleared-without-a-word.md` 等），将在 PR 描述中点出。

## Escaped defect

- 症状：
  1. 当写交互声明 `ParamDecl("meta", ColumnValueType::Json)` 并将 `Expr::Param("meta")` 嵌入 `Expr::JsonObject([("meta", Expr::Param("meta"))])` 时，传入畸形 JSON（`"{bad"`）、孤立 UTF-16 代理项（`"\"\\uD800\""` 或原始未配对代理码元）、超深 JSON（257 层嵌套）、含 NUL 字节 JSON（原始或 `\u0000` 转义）、重复键 JSON 或超 PG numeric 边界的数字，Mode D（`src/engine/eval.mbt`）会静默成功并把坏 JSON 文本包成带引号的 JSON 字符串（如 `{"meta": "{bad"}`）持久化到 `jsonb` 列，而不是与 Mode C 一致拒绝；
  2. 同时，`validate_declared_params_and_arrays`（`src/engine/query.mbt`）对标量 `ColumnValueType::Json` 参数与读查询 `optional_filters` 中的 `Json` 列未做入口严格校验，导致 Mode C 直到下发 SQL 后才抛 `DriverFailure(22P02)` 而非在事务/SQL 执行前统一抛 `EngineError::InvalidParam`，且对 257 层超深 JSON / 重复键 / 非 `Text` 载荷在 Mode C / Mode D / 读查询间行为分叉。
- 证据（测试输出 / SQL 与参数 / 数据库行 / plan / 错误值）：
  - 在基线 `f1d5642d` 上运行 `bash scripts/escape-proof.sh engine f1d5642d 'issue_72_pg*'`：
    - `issue_72_pg: Mode C, Mode D, and read queries identically reject ...` 失败：`case 'malformed_obj': expected Mode D InvalidParam(meta), got Ok`
    - `issue_72_pg: Mode D sql_value_to_expr_json rejects malformed JSON fallback in Coalesce without silent string coercion` 失败：`expected Mode D sql_value_to_expr_json InvalidParam on malformed Coalesce fallback, got Ok`
- 层：`engine`（`src/engine/query.mbt` 的 `validate_declared_params_and_arrays` 与 `compile_and_bind_query`，以及 `src/engine/eval.mbt` 的 `sql_value_to_expr_json`）。
- 根因（机制，而不是看得见的失败）：
  1. `src/engine/query.mbt` 的 `validate_declared_params_and_arrays` 仅对 `TextArray` / `IntArray` 做内容校验，标量 `ColumnValueType::Json` 落入默认 `_` 分支，漏掉了严格 JSON 校验（RFC 8259、深度 `<= @text.MAX_JSON_DEPTH` (256)、原始及转义 NUL 字节与孤立 UTF-16 代理项、重复键、PG 18 numeric 边界、禁止非 `Text`/`Null` 载荷）；`compile_and_bind_query` 的 `optional_filters` 亦缺少对 `ColumnValueType::Json` 过滤值的同等入口校验；
  2. `src/engine/eval.mbt` 的 `sql_value_to_expr_json` 在 `is_json_expr == true` 时使用了 `@text.parse_json_strict(s, preserve_number_repr=true) catch { _ => @json.Json::string(s) }` 静默降级，把任何解析错误吞掉并改写为普通 JSON 字符串，而非向上传播 `EngineError::InvalidParam`。
- 最近的现有测试（路径）：
  - `src/engine/phase3_f01_f05_f09_pg_test.mbt`（`phase3_f09_pg`）
  - `src/engine/phase4_s12_r3_a02_b02_b03_b05_pg_test.mbt`（`r3_b05_pg`）
- 逃逸证明（escape-proof 命令与结果）：
  - `bash scripts/escape-proof.sh engine f1d5642d 'r3_b05_pg*'` → `Total tests: 1, passed: 1, failed: 0. ESCAPE-PROOF: green`
  - `bash scripts/escape-proof.sh engine f1d5642d 'phase3_f09_pg*'` → `Total tests: 1, passed: 1, failed: 0. ESCAPE-PROOF: green`
- 逃逸类别与子类：B1 缺维度
- 类别依据：现有 `Expr::JsonObject` 契约与对账测试（`phase3_f09_pg`、`r3_b05_pg`）仅覆盖合法 JSON 参数与嵌套数字尾部零，完全缺少负向 JSON 输入维度（畸形 JSON、原始/转义孤立 UTF-16 代理项、原始/转义 NUL 字节、257 层超深 JSON、重复键、PG numeric 越界、非 `Text`/`Null` 载荷）以及 `Coalesce` JSON fallback 在 Mode C / Mode D / 读查询间的拒绝对账。
- 要补的覆盖（层、推导方法、目标文件）：
  - `src/engine/issue_72_json_param_parity_pg_test.mbt`（PG 18.7 `native` + `js`）：
    1. 16 类非法 `ColumnValueType::Json` 载荷在 Mode C、Mode D、`Engine::query`、`Engine::compile_query_sql`、`optional_filters` 五个入口上一致抛 `EngineError::InvalidParam(name="meta")` 且零表行篡改；
    2. 12 类合法 JSON（嵌套对象/数组/尾零、顶层数组/整数/小数/布尔/null/字符串、有效代理对、恰好 256 层深度、SQL `Null`、省略可选参数，以及普通 `Text` 参数含 `"{bad"` 仍编码为字符串）在 Mode C 与 Mode D 产出字节一致的 `jsonb` 结果；
    3. `Expr::JsonObject` 内含 `Coalesce(Param("opt_meta"), LitString("{bad"))` 在 `opt_meta = Null` 时直接验证 `sql_value_to_expr_json` 不再静默降级。
- 类别普查（修复后；B 类 `src/engine` 全部 `ColumnValueType::Json` 参数入口与 `Expr::JsonObject` 求值路径普查）：

  | 路径 / 写者 | 位置 | 校验机制 | 状态 |
  |---|---|---|---|
  | 写交互参数入口（Mode A/B/C/D 共享） | `src/engine/dispatch.mbt` → `validate_declared_params_and_arrays` (`src/engine/query.mbt`) | `validate_json_sql_value_strict` → `parse_and_validate_json_param_strict` | covered |
  | 读查询声明参数入口（`query` / `compile_query_sql`） | `src/engine/query.mbt` (`compile_and_bind_query`) → `validate_declared_params_and_arrays` | `validate_json_sql_value_strict` → `parse_and_validate_json_param_strict` | covered |
  | 读查询 `optional_filters` `Json` 列 | `src/engine/query.mbt` (`compile_and_bind_query`) | 授权通过后调用 `validate_json_sql_value_strict` | covered |
  | 读查询 Keyset Cursor `Json` 排序列 | `src/engine/query.mbt` (`validate_cursor_value_matches_type`) | `string_has_invalid_pg_text` + `parse_json_strict` + `json_has_invalid_pg_jsonb` + `json_text_has_invalid_pg_numeric` → `InvalidCursor` | covered |
  | Mode D `Expr::JsonObject`（事务求值 `eval_expr_checked`） | `src/engine/eval.mbt` → `sql_value_to_expr_json` | `parse_and_validate_json_param_strict`（传播 `InvalidParam`，无静默降级） | covered |
  | Mode D `Expr::JsonObject`（单态衍生列 `eval_expr_on_single_state`） | `src/engine/eval.mbt` → `sql_value_to_expr_json` | 同上单一真相源 `parse_and_validate_json_param_strict` | covered |
  | Outbox 载荷读取已存 JSON 列 | `src/engine/outbox_timer.mbt` (`sql_value_to_outbox_json`) | 读取 PG 已持久化列值（范围外，属 G4 关注文件，已记入报告范围外发现） | out-of-scope |

- red-first 证明（修复后；命令与结果）：
  - `bash scripts/escape-proof.sh engine f1d5642d 'issue_72_pg*'` → `Total tests: 3, passed: 1, failed: 2. ESCAPE-PROOF: red [test-failure]`
  - `bash scripts/escape-proof.sh --target js engine f1d5642d 'issue_72_pg*'` → `Total tests: 3, passed: 1, failed: 2. ESCAPE-PROOF: red [test-failure]`
  - `bash scripts/escape-proof.sh --target native engine HEAD 'issue_72_pg*'` → `Total tests: 3, passed: 3, failed: 0. ESCAPE-PROOF: green`
  - `bash scripts/escape-proof.sh --target js engine HEAD 'issue_72_pg*'` → `Total tests: 3, passed: 3, failed: 0. ESCAPE-PROOF: green`
- 最小 schema 复现（下游报告时必填）：不适用（Round-4 内部对抗审计发现）。
- 依赖缺陷（仅 C2）：不适用。
