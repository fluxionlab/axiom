# Mode D `FoldSortKey` 主键抢占声明序破平、`OrderSpec` 优先级反转与 `RefusalKey` 短序比较偏离 Issue `#63`

```escaped-defect
issue: #78
tier: full
mechanism: event-folding
module: engine
lanes: pg, fuzz
status: closed
fix-commit: 727a76018830e6bd0810c2d522151e0d3eac8593
```

同机制既有条目：`grep -l 'mechanism: event-folding' docs/escaped-defects/*.md` 在新增本批（`M-03-S2`）条目前共命中 4 篇既有条目（`2026-12-20-rsm-initial-state-on-insert-paths.md`、`2026-12-24-a-deletion-by-a-declaration-leaves-the-row.md`、`2026-12-24-a-sequence-gives-a-number-a-row-was-given.md`、`2026-12-25-a-computation-changes-the-rows-it-takes-in.md`），归入 `#78` / `#63` 逐条分层折叠形式语义一致性治理。

## Escaped defect

- 症状：在 `727a7601` 之前，当同一折叠碰撞组内存在多条级联规则汇聚到同一目标行，或同层存在多个声明同时触发 `Refuse` 时，引擎 Mode D 折叠器与参考裁判在三个排序维度上违背 Issue `#63` 形式语义：
  1. `FoldSortKey` 与 `NormOrderKey` 把 `(cause_pk, target_pk)` 排在 `(decl_ordinal, decl_name)` 之前，导致无 `OrderSpec`（或优先级并列）的两条 `SharedTransition` 级联按来源主键 `"src_a" < "src_z"` 而非声明次序 `decl_ordinal` 折叠，颠倒最终状态值与因果归属顺序（期望 `[("c_tie_first", "src_z"), ("c_tie_second", "src_a")]`，实际 `[("c_tie_second", "src_a"), ("c_tie_first", "src_z")]`）；
  2. `fold_sort_key` 将 `None`（未指定 `OrderSpec`）编码为 `has_prio = 0`、`Some(p)` 编码为 `has_prio = 1`（且将 `Null` 与非整型 `Text` 排序列统一压成 `Some(0L)`），导致未指定/NULL 优先级反而排在显式 `OrderSpec` 之前（与 SQL `NULLS LAST` 相反）；
  3. `RefusalKey` 派生 `#derive(Compare)` 使用了 MoonBit `String::compare`（短序：先比长度再比字符）而非规范词典序，使 `"ERR_ZETA"`（长度 8）错误击败词典序更小的 `"ERR_ALPHA_LONG"`（长度 14），同时 `RefOracleDb` 的 `ref_better_refusal` 错按 `branch_ordinal` 优先且 `on_zero_match_refuse` 提前 `raise` 短路了更早声明的拒绝。
- 证据（测试输出 / SQL 与参数 / 数据库行 / plan / 错误值）：
  - 在修复前父提交 `7c6e12c1c08d951c336bbab5b9f6ae1492d59048` 的 `src/engine/fold.mbt` 中：
    - `:304` `RefusalKey` 使用 `#derive(Eq, Compare)`（字段 `decl_name`/`code` 为 `String` 短序）；
    - `:314-336` `FoldSortKey` 字段序为 `(has_prio, prio, binding_ordinal, payload_index, cause_pk, target_pk, decl_ordinal, decl_name)`，且 `None => (0, 0L)` / `Some(p) => (1, p)`；`NormOrderKey`（`:327`）同样将 `decl_ordinal` 置于 `cause_pk`/`target_pk` 之后；
    - `:623, 627, 632` `instantiate_decl_against_s0` 对 `OrderSpec` 统一调用 `Some(sql_value_as_int64(ov).unwrap_or(0L))`，混淆 `Null`、`0L` 与非空 `Text` 排序键。
  - 在 `7c6e12c1` 上运行 `bash scripts/escape-proof.sh`（`native` 与 `js` 一致）：
    - `m02_s2_issue63_01_fold_sort_key_tied_shared_transition_and_order_spec_pg` 失败：`[("c_tie_second", "src_a"), ("c_tie_first", "src_z")] != [("c_tie_first", "src_z"), ("c_tie_second", "src_a")]`（`red [test-failure]`）；
    - `m02_s2_issue63_02_same_layer_multi_refuse_and_zero_match_arbitration_pg` 失败：`Refused code mismatch: expected=ERR_ALPHA_LONG actual=ERR_ZETA`（`red [test-failure]`）。
- 层：`engine`（`src/engine/fold.mbt` 及独立参考裁判 `src/engine/m02_s2_oracle_ref_test.mbt`）。
- 根因（机制，而不是看得见的失败）：
  1. `FoldSortKey` / `NormOrderKey` 颠倒了 Issue `#63` 第 5 条「按声明次序折叠，仅在声明次序并列时拼主键兜底」的元组主次序，并将 `OrderSpec` 缺失编码为比有值更小、将 `SqlValue` 强压为 `Int64` 丢弃了 `Null` 与 `Text` 区分；
  2. `RefusalKey`、`FoldSortKey`、`NormOrderKey` 依赖 `#derive(Compare)` 引入了 MoonBit `String::compare` 的长度优先短序，而非标准字节词典序 `lexical_compare`；
  3. 参考裁判 `RefOracleDb` 在 `ref_better_refusal` 与 `on_zero_match_refuse` 上存在独立顺序漂移，导致既有差分切片未能暴露双侧语义偏差。
  - 修复（`727a7601`）：
    1. `src/engine/fold.mbt:281, 313-415, 726-745`（`727a7601`）：`Invocation.priority` 改为 `@driver.SqlValue?` 并引入 `FoldPriority` 语义比较（`Some(non-null) < Some(Null) < None`，原生支持 `Int`/`Text`/`Decimal` 与 `NULLS LAST`）；将 `FoldSortKey` 与 `NormOrderKey` 统一调整为 `(priority, binding_ordinal, decl_ordinal, decl_name, payload_index, cause_pk, target_pk)`，所有字符串字段统一手写 `Compare` 使用 `lexical_compare`；`RefusalKey` 同样手写 `impl Compare` 使用 `(decl_ordinal, decl_name.lexical_compare, branch_ordinal, payload_index, code.lexical_compare)`；
    2. `src/engine/m02_s2_oracle_ref_test.mbt`（`727a7601`）：同步 `ref_better_refusal` 与 `RefusalKey` 全序、将 `on_zero_match_refuse` 并入同层 `layer_refusal` 裁决取代提前 `raise`，并在 `ref_rule_app_sort_compare` 补齐 `decl_name.lexical_compare` 破平。
- 最近的现有测试（路径）：
  - `src/engine/m02_s2_oracle_slice_test.mbt`（`m02_s2_02_10_seed_full_path_calibration_slice_pg`）
  - `src/engine/m02_s3_random_diff_oracle_test.mbt`（`m02_s3_01`、`m02_s3_02`）
- 逃逸证明（escape-proof 命令与结果）：
  - 在修复前父提交 `7c6e12c1` 独立检出上运行最近既有测试：
    - `moon test --target native ./src/engine -f '*m02_s2_02*'` → `Total tests: 1, passed: 1, failed: 0.`（green）
    - `AXIOM_DIFF_SEEDS=10 moon test --target native ./src/engine -f '*m02_s3*'` → `Total tests: 2, passed: 2, failed: 0.`（green）
- 逃逸类别与子类：A5 判定器缺口（叠加 B1 随机生成器未覆盖同层平局汇聚与多拒绝竞争）。
- 类别依据：修复前的随机差分生成器未构造无 `OrderSpec` 且来源主键逆序的平局 `SharedTransition` 级联汇聚，也未构造同层多声明同时 `Refuse`（含长度相异错误码与 `on_zero_match_refuse`），且参考裁判自身在 `ref_better_refusal` 与 `on_zero_match_refuse` 上存在与规范相反的实现。
- 要补的覆盖（层、推导方法、目标文件）：
  - `src/engine/m02_s2_issue63_referee_regression_test.mbt`（`m02_s2_issue63_01`、`m02_s2_issue63_02`、`m02_s2_issue63_03`，PG 18 `native` + `js`）：覆盖平局 `SharedTransition` 声明序优先与非空 `Text` / `NULLS LAST` `OrderSpec`、同层多声明同时 `Refuse`（含词典序 `ERR_ALPHA_LONG < ERR_ZETA` 与 `on_zero_match_refuse` 非短路）以及参考裁判收紧项。
  - `src/engine/m02_s3_random_diff_oracle_test.mbt`（`1..100` CI、`1..500` 及样本外 `501..550`，`native` + `js`）：扩充平局 `SharedTransition` 级联汇聚与同层多声明同时 `Refuse` 维度，并将引擎与收紧后的参考裁判绑定对账。
- 类别普查（修复后；全仓 Mode D 折叠与拒绝排序键普查）：

  | 排序键 / 仲裁入口 | 键序与字符串比较规则 | 状态 |
  |---|---|---|
  | `src/engine/fold.mbt` (`FoldSortKey`) | `(priority [Some(non-null) < Some(Null) < None], binding_ordinal, decl_ordinal, decl_name [lexical], payload_index, cause_pk [lexical], target_pk [lexical])` | covered（`m02_s2_issue63_01` + `m02_s3` 550 种子） |
  | `src/engine/fold.mbt` (`NormOrderKey`) | 与 `FoldSortKey` 100% 同构，确保 `direct_w_preds` 与 `order_indices` 零分叉 | covered（`m02_s2_issue63_01`） |
  | `src/engine/fold.mbt` (`RefusalKey`) | `(decl_ordinal, decl_name [lexical], branch_ordinal, payload_index, code [lexical])` | covered（`m02_s2_issue63_02` + `m02_s3` 550 种子） |
  | `src/engine/m02_s2_oracle_ref_test.mbt` (`ref_rule_app_sort_compare` & `ref_better_refusal` & `on_zero_match_refuse`) | 与引擎 `FoldSortKey` / `RefusalKey` 严格同构；`on_zero_match_refuse` 汇入 `layer_refusal` 统一裁决 | covered（`m02_s2_issue63_01/02` + `m02_s3` 550 种子） |

- red-first 证明（修复后；命令与结果）：
  - 修复前（`7c6e12c1`）：
    - `bash scripts/escape-proof.sh --target <native|js> engine 7c6e12c1 '*m02_s2_issue63_01*'` → 双目标均 `Total tests: 1, passed: 0, failed: 1. ESCAPE-PROOF: red [test-failure]`
    - `bash scripts/escape-proof.sh --target <native|js> engine 7c6e12c1 '*m02_s2_issue63_02*'` → 双目标均 `Total tests: 1, passed: 0, failed: 1. ESCAPE-PROOF: red [test-failure]`
  - 修复后（`HEAD`）：
    - `bash scripts/escape-proof.sh --target <native|js> engine HEAD '*m02_s2_issue63_*'` → 双目标均 `Total tests: 3, passed: 3, failed: 0. ESCAPE-PROOF: green`
- 最小 schema 复现（下游报告时必填）：不适用（`#78` 深度形式语义审查发现）。
- 依赖缺陷（仅 C2）：不适用。
