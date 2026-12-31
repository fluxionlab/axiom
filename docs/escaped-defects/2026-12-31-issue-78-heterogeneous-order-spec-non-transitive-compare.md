# 异构 `OrderSpec` 值类型编译期漏拒与运行期比较器非传递 3-环

```escaped-defect
issue: #78
tier: full
mechanism: compile-validation
module: plan, engine
lanes: compile, wbtest, pg, fuzz
status: closed
fix-commit: 1e10bf0ed5db01b3fad2067c0af8c5e65d062601
```

同机制既有条目：`grep -l 'mechanism: compile-validation' docs/escaped-defects/*.md` 在新增本批（`M-02-S1`）条目前共命中 20 篇既有条目（含新内核条目 `2026-12-30-issue-74-plan-ontology-compile-gaps.md`），归入 `#78` 静态类型完备性与全序排序不变量治理。

## Escaped defect

- 症状：在 `1e10bf0e` 之前，编译期与运行期在 `OrderSpec` 排序键类型约束上同时存在两类缺陷：
  1. `@plan.compile_modules` 未校验单条 `OrderSpec` 属于可排序标量族（数值族 `Int64`/`TimestampMs`/`Decimal`、`Text`、`Bool`），允许不可排序类型（`Json`、`Bytes`、`Vector`、`TextArray`、`IntArray`）及异构分支表达式（`IfElse`/`Coalesce`/`Min`/`Max`/`VisibleOr`），也未禁止同一目标实体（`target_ent`）混用异构排序类型族（例如同一实体既挂 `ConstOrder(10L)` 又挂 `CauseColOrder("tag")` `Text`）；
  2. 运行期 `sql_value_compare_semantic` 在跨类型比较时退化为字符串词典序，产生非传递 3-环：`Int(2) < Int(10) < Text("15") < Int(2)`（因 `"15" < "2"`），导致输入排列不同时排序结果漂移；而 `RefOracleDb` 调用严格 `ref_values_compare` 时遇到动态批处理跨类型优先级直接抛 `EvalFailure` 崩溃。
- 证据（测试输出 / SQL 与参数 / 数据库行 / plan / 错误值）：
  - 在修复前基线 `59bfd281b526061363c2f0b38a30723fb554e196` 上：
    - `src/plan/compile.mbt`：未对 `ActionDecl.order` 与 `CascadeRuleDecl.order` 执行可排序类型族校验或同 `target_ent` 排序族一致性校验；
    - `src/engine/pg_arrays.mbt:621-642`（`sql_value_compare_semantic`）：`:636-640` 在跨类型分支直接回退为 `sql_value_as_string(a).unwrap_or("").lexical_compare(sql_value_as_string(b).unwrap_or(""))`，构成 `Int(2) < Int(10) < Text("15") < Int(2)` 非传递 3-环；
    - `src/engine/m02_s2_oracle_ref_test.mbt:551-555`（`ref_values_compare`）：跨类型直接 `raise RefOracleError::EvalFailure("cannot compare values ...")`；
    - 全仓普查确认既有测试中仅 `src/engine/m02_s2_issue63_referee_regression_test.mbt:417-457` 将 Case C（`ConstOrder(10L)`）与 Case D（`CauseColOrder("tag")` `Text`）合并挂在 `i63_tgt`（见 `evidence/d0/e4_ledger_and_schema_audit.log`）。
  - 在 `59bfd281` 上运行 `bash scripts/escape-proof.sh`：
    - `plan`: `m01_s1_f05_order_spec_static_family_plan` 失败：`FAILED: TargetColOrder(meta) must be rejected as unsortable`（`red [test-failure]`）；
    - `engine`: `m01_s1_f05_order_spec_homogeneous_and_dynamic_total_order_pg` 失败：`[seed=705 step=13] [TABLE_ROWS_AND_VERSION] sp_ord_tgt(t_perm_1).winner mismatch: expected=Text(t15) actual=Text(i10)`，且 `m01_s1_f05_sql_value_compare_total_order_wbtest` 失败：`Int(2) < Text('15') by type_rank (no 3-cycle!)`（2/2 `red [test-failure]`）。
- 层：`plan`（`src/plan/compile.mbt`）与 `engine`（`src/engine/pg_arrays.mbt` 及参考裁判 `src/engine/m02_s2_oracle_ref_test.mbt`）。
- 根因（机制，而不是看得见的失败）：排序键语义依赖严格全序（反对称性与传递性），但编译期缺失 `OrderSpec` 类型族闭环校验，使异构或不可排序声明穿透到执行层；运行期比较器又用字符串化兜底跨类型比较，破坏了数学上的传递性公理。
  - 修复（`1e10bf0e`）：
    1. `src/plan/compile.mbt:190-522` 与 `compile_modules` 调用点 `:3083, 3161, 3205, 3340`：定义 `OrderTypeFamily`（`Numeric` 含 `Int64`/`TimestampMs`/`Decimal`、`Text`、`Bool`），新增 `column_value_type_to_order_family`、`check_order_branch_family_match`、`infer_strict_order_expr_family`（涵盖内置列 `id`/`_version` 及 `IfElse`/`Coalesce`/`Min`/`Max`/`VisibleOr` 严格分支同族校验）、`infer_order_spec_family` 与 `check_and_record_entity_order_family`；对所有 `ActionDecl` 与 `CascadeRuleDecl` 静态拒绝不可排序类型、异构表达式分支及同一 `target_ent` 上混用异构排序族，统一抛既有 `PlanError::CompileNeedsOrder`（零 `.mbti` 变动），同时保留无静态类型批处理 `ArgField` 与 `LitNull` 的动态灵活性；
    2. `src/engine/pg_arrays.mbt:620-659`：新增固定 `sql_value_type_rank`（`Int|Decimal => 0`、`Float => 1`、`Text => 2`、`Bool => 3`、`Bytes => 4`、`Null => 5`），在 `sql_value_compare_semantic` 先按 `type_rank` 比较再行同族精确比较，数学上严格满足反对称与传递全序，彻底消灭 3-环；
    3. `src/engine/m02_s2_oracle_ref_test.mbt:559-620, 2513`：新增与引擎 100% 同构的 `ref_priority_type_rank` 与 `ref_priority_values_compare` 专供 `ref_rule_app_sort_compare` 调用（保持查询/过滤表达式 `ref_values_compare` 严格类型校验不变）；
    4. `src/engine/m02_s2_issue63_referee_regression_test.mbt`：将 Case D（`Text CauseColOrder("tag")`）解耦至独立目标实体 `i63_tgt_txt`（`I63TgtTxt`），保留 Case A/B/C/D 全部断言零删减。
- 最近的现有测试（路径）：
  - `src/plan/plan_test.mbt`（`plan: MatchUpFk(parent_ref_col), CauseColOrder, pure blind add (S08/S16), & observed add (S23)`）
  - `src/engine/m02_s2_issue63_referee_regression_test.mbt`（`m02_s2_issue63_01_fold_sort_key_tied_shared_transition_and_order_spec_pg`）
- 逃逸证明（escape-proof 命令与结果）：
  - 在修复前基线 `59bfd281` 独立检出上运行最近既有测试（完整输出落盘于 `docs/new-engine-semantic-polish/evidence/cycle-3/escape_proof_nearest_59bfd281.log`）：
    - `moon test --target native ./src/plan -f '*MatchUpFk(parent_ref_col), CauseColOrder*'` → `Total tests: 1, passed: 1, failed: 0.`（green）
    - `moon test --target native ./src/engine -f '*m02_s2_issue63_01*'` → `Total tests: 1, passed: 1, failed: 0.`（green）
- 逃逸类别与子类：B1 缺维度。
- 类别依据：既有 `OrderSpec` 测试仅验证单调合法排序键（如整型 `ConstOrder`、整型 `CauseColOrder` 或单次独立 `Text` 排序），未测试不可排序列类型、异构表达式分支、同实体混用异构排序族以及跨类型比较器三元组传递性。
- 要补的覆盖（层、推导方法、目标文件）：
  - `src/plan/semantic_polish_f01_f05_test.mbt`（`m01_s1_f05_order_spec_static_family_plan`，`native`/`js`/`wasm-gc`）：覆盖不可排序 `TargetColOrder`/`CauseColOrder`/`ArgOrder`（`Json`/`Bytes`/`Vector`/数组）、异构分支（`IfElse`/`Coalesce`/`Min`/`Max`/`VisibleOr`）、同 `target_ent` 混用 `Numeric`+`Text` / `id`+`_version` / `Bool`+`Numeric` / Action+Cascade 异构族的编译期拒绝，以及合法同族 `Int64+Decimal`、`Text`、动态 `ArgField` 正对照。
  - `src/engine/semantic_polish_f05_wbtest.mbt`（`m01_s1_f05_sql_value_compare_total_order_wbtest`，`native` + `js`）：穷举跨类型值集合校验 `sql_value_compare_semantic` 的自反性、反对称性与全部三元组传递性（含 `[Int(2), Int(10), Text("15")]` 零 3-环）。
  - `src/engine/semantic_polish_f02_f05_test.mbt`（`m01_s1_f05_order_spec_homogeneous_and_dynamic_total_order_pg`，PG 18 `native` + `js`）：端到端验证同族 `Int64 + Decimal` 排序与动态批处理 `ArgOrder(ArgField("prio"))` 在 `[Int(2), Int(10), Text("15")]` 全部 6 种排列下与 `RefOracleDb` 产出确定一致终态。
  - `src/engine/m02_s3_random_diff_oracle_test.mbt`（随 `63053493ef44754976bd012f55796c5ee366933f` 扩展 `f05_homog_dec_order` 维度，100 种子 CI / `500+60` 种子双目标终验持续对账）。
- 类别普查（修复后；全仓 `OrderSpec` 校验与排序值比较入口普查）：

  | 入口位置 | 职责 | 闭合状态 | 状态 |
  |---|---|---|---|
  | `src/plan/compile.mbt` (`infer_order_spec_family` & `check_and_record_entity_order_family`, 调用点 `:3083, 3161, 3205, 3340`) | 全部 `ActionDecl` 与 `CascadeRuleDecl` 静态 `OrderSpec` 类型族与同 `target_ent` 同族校验 | 覆盖 `ConstOrder`、`TargetColOrder`、`CauseColOrder`、`ArgOrder` 全部 4 变体与内置列 `id`/`_version` | covered（`m01_s1_f05_order_spec_static_family_plan`） |
  | `src/engine/pg_arrays.mbt` (`sql_value_compare_semantic`, 由 `fold.mbt:349` 与 `eval.mbt:1149, 1158` 调用) | 引擎折叠优先级与极值语义比较器 | 固定 `type_rank` + 同族精确比较，严格全序零 3-环 | covered（`m01_s1_f05_sql_value_compare_total_order_wbtest`、`m01_s1_f05_order_spec_homogeneous_and_dynamic_total_order_pg`） |
  | `src/engine/m02_s2_oracle_ref_test.mbt` (`ref_priority_values_compare`, 由 `ref_rule_app_sort_compare` `:2513` 调用) | 独立参考裁判优先级比较器 | 与 `sql_value_compare_semantic` 100% 同构，查询/过滤仍保留严格 `ref_values_compare` | covered（`m01_s1_f05_order_spec_homogeneous_and_dynamic_total_order_pg` + `m02_s3` 560 种子） |

- red-first 证明（修复后；命令与结果）：
  - 修复前（`59bfd281`）：
    - `bash scripts/escape-proof.sh --target native plan 59bfd281 '*m01_s1_f05*'` → `Total tests: 1, passed: 0, failed: 1. ESCAPE-PROOF: red [test-failure]`
    - `bash scripts/escape-proof.sh --target native engine 59bfd281 '*m01_s1_f05*'` → `Total tests: 2, passed: 0, failed: 2. ESCAPE-PROOF: red [test-failure]`
  - 修复后（`HEAD`）：
    - `bash scripts/escape-proof.sh --target <native|js|wasm-gc> plan HEAD '*m01_s1_f05*'` → 三目标均 `Total tests: 1, passed: 1, failed: 0. ESCAPE-PROOF: green`
    - `bash scripts/escape-proof.sh --target <native|js> engine HEAD '*m01_s1_f05*'` → 双目标均 `Total tests: 2, passed: 2, failed: 0. ESCAPE-PROOF: green`
- 最小 schema 复现（下游报告时必填）：不适用（`#78` 形式化语义终审发现）。
- 依赖缺陷（仅 C2）：不适用。
