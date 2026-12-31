# 同层多段 Mode C `on_zero_match_refuse` / 跨表 `MatchBorn` `23505` 抢占声明序与 `fold.mbt` 短序残留（含裁判 `OnlyBy` 别名同步）

```escaped-defect
issue: #78
tier: full
mechanism: event-folding
module: engine
lanes: wbtest, pg, fuzz
status: closed
fix-commit: 63053493ef44754976bd012f55796c5ee366933f
```

同机制既有条目：`grep -l 'mechanism: event-folding' docs/escaped-defects/*.md` 在新增本批（`M-02-S1`）条目前共命中 5 篇既有条目（`2026-12-20-rsm-initial-state-on-insert-paths.md`、`2026-12-24-a-deletion-by-a-declaration-leaves-the-row.md`、`2026-12-24-a-sequence-gives-a-number-a-row-was-given.md`、`2026-12-25-a-computation-changes-the-rows-it-takes-in.md`、`2026-12-31-issue-78-mode-d-fold-sort-key-and-refusal-key-order.md`），归入 `#78` / `#63` 逐条分层折叠与跨段 `RefusalKey` 确定性仲裁治理。

## Escaped defect

- 症状：在 `63053493` 之前，当同一折叠层跨多个实体执行包含 `on_zero_match_refuse`、`MatchBorn` 主键冲突或无序重复出生的声明时，引擎与参考裁判在三处违背 Issue `#63` 声明全序 `RefusalKey` 仲裁（同步记录纯测试裁判 `F-06` 读查询 `OnlyBy` 别名漏同步）：
  1. **多段纯 Mode C `on_zero_match_refuse` 抢占（`F-03`）**：当全层均走 Mode C 但因 `flat_plan_has_kp_delete_risk` 被拆为多个 `LayerExecSegment::ModeC` 段时，靠前段（`G_tbl` 排名小、但 `decl_ordinal` 更大）触发 `on_zero_match_refuse` 后跳过后续 Mode C 段，返回后声明的错误码（`ERR_A_LATE_DEL_ZERO` 抢占更早的 `ERR_Z_EARLY_ZERO`）；
  2. **跨表 Mode C `MatchBorn` `23505` 抢占与裁判早抛、`fold.mbt` 短序残留（`F-04`）**：跨表混合层中 `G_tbl` 靠前的表走 Mode C `MatchBorn`（`decl_ordinal` 更大）撞上 PG `23505` 直接中止事务，抢占后续 Mode D 段更早的 `TransitionStmt::Refuse`（`DUPLICATE_PRIMARY_KEY:sp_4b2_a` 抢占 `ERR_4B2_DIRECT`）；`RefOracleDb::dispatch_in_tx` 遇 `MatchBorn` 已存在主键或同层重复出生直接 `raise` 未并入 `layer_refusal`；`fold.mbt` `unordered_dup_born_pairs` 未排除 `s0` 已存在主键且用 MoonBit 默认 `String` 短序元组比较选出错误的 `inv_hi`；
  3. **附：纯测试裁判 `RefOracleDb::query` `OnlyBy` 别名漏同步（`F-06`）**：`RefOracleDb::query` 仅构造同名 `onlyby_map[pname] = pname`，未同步 `src/plan/query_plan.mbt:2050-2080` 的 `find_filter_bound_param_for_col` 顶层合取等式别名参数绑定（导致合法别名查询出现 `eng_rows=1 oracle_rows=0` 假分叉），且 `RelExists`/`RelCountCmp` 内部谓词 `pctx` 继承了根表 `onlyby_param_map`（而 `sql_compiler/query_sql.mbt:3014` 使用空映射）。
- 证据（测试输出 / SQL 与参数 / 数据库行 / plan / 错误值）：
  - 在修复前基线 `59bfd281b526061363c2f0b38a30723fb554e196` 上：
    - `src/engine/set_pushdown.mbt:2184-2198`（`partition_layer_mode_c_and_mode_d`）：仅在 `mode_d_ent.length() > 0 && cand_c.length() > 0` 时降级带 `on_zero_match_refuse` 的 `cand_c` 实体，既遗漏被 `flat_plan_has_kp_delete_risk`（`:2631`）拆分出的多段纯 Mode C 层，也未将可触发 `23505` 的 `pure_born`（`MatchBorn`）实体纳入跨实体拒绝竞争判定；
    - `src/engine/dispatch.mbt:5020-5023`：前段产生 `layer_fold_refusals` 后直接 `continue` 跳过后续 `LayerExecSegment::ModeC` 段；
    - `src/engine/fold.mbt:1604-1611, 1638-1640`：`unordered_dup_born_pairs` 未检查 `s0.get_row(da.target_ent, ia.target_pk) is None`，且 `:1638-1640` 以 `(decl_ordinal, name, payload_index)` 元组默认比较（`String::compare` 短序而非 `lexical_compare`）选取 `inv_hi`；
    - `src/engine/m02_s2_oracle_ref_test.mbt:4216-4218, 4442-4444`：直接 `raise RefOracleError::Refused("DUPLICATE_PRIMARY_KEY:\{...}")`；`:5280-5283, 5448-5452, 5489-5493`：仅构造同名 `onlyby_map` 且在 `RelExists`/`RelCountCmp` 复用 `..row_ctx`。
  - 在 `59bfd281` 上运行 `bash scripts/escape-proof.sh`（于修复落地前留痕，其中 3 项引擎侧在修复后仍于 `59bfd281` 独立复现 `red [test-failure]`）：
    - `m01_s2_f03_probe_4a_multi_seg_mode_c_zero_match_refuse`：`[probe_4a_delete_kp_split] engine refused with code=ERR_A_LATE_DEL_ZERO, expected=ERR_Z_EARLY_ZERO`（`red [test-failure]`）；
    - `m01_s2_f04_probe_4b1_same_table_refuse_vs_matchborn_dup_pk`：`[p4b1_existing_pk_vs_early_refuse] oracle refused with code=DUPLICATE_PRIMARY_KEY:sp_4b1_t, expected=ERR_4B1_EARLY`（`red [test-failure]`）；
    - `m01_s2_f04_probe_4b2_cross_table_mode_d_refuse_vs_mode_c_matchborn`：`[p4b2_xtable_direct_refuse_vs_matchborn] engine refused with code=DUPLICATE_PRIMARY_KEY:sp_4b2_a, expected=ERR_4B2_DIRECT`（`red [test-failure]`）；
    - `m01_s2_f04_fold_unordered_dup_born_lexical_order`：`[compete_lexical_dup_born_mixed_order] oracle refused with code=DUPLICATE_PRIMARY_KEY:sp_lex_t, expected=ERR_LEX_M`（`red [test-failure]`）；
    - `m01_s2_f04_wb_fold_unordered_dup_born`：`lexical_compare must pick inv_hi='z' so 'm' beats 'z' (got DUPLICATE_PRIMARY_KEY:sp_wb_t)`（`red [test-failure]`）；
    - `m01_s2_f06_probe_3_onlyby_alias_and_rel_context_parity`：`[q_doc_by_alias_hit] engine vs oracle query mismatch: eng_rows=1 oracle_rows=0`（`red [test-failure]`）。
- 层：`engine`（`src/engine/set_pushdown.mbt`、`src/engine/fold.mbt` 及独立参考裁判 `src/engine/m02_s2_oracle_ref_test.mbt`）。
- 根因（机制，而不是看得见的失败）：Mode C 分段调度以 `G_tbl` 锁序为物理执行次序，而 Issue `#63` 要求同层所有拒绝（`TransitionStmt::Refuse`、`on_zero_match_refuse`、`MatchBorn` 主键冲突）按逻辑 `RefusalKey` 最小者裁决。当同层有多个实体具备拒绝能力且物理分段序与声明序不一致时，若未把涉竞争的 Mode C 实体降级至可延迟汇总 `layer_fold_refusals` 的 Mode D 路径，先执行的 Mode C 段（或 PG `23505` 错误）就会抢占后段更小的 `RefusalKey`；同时 `fold.mbt` 仍遗留一处未改为 `lexical_compare` 的元组比较，裁判自身也在 `MatchBorn` 与 `OnlyBy` 别名上存在实现漂移。
  - 修复（`63053493`）：
    1. `src/engine/set_pushdown.mbt:1991-2002, 2195-2305`：新增穷尽匹配 `TransitionStmt` 全部 6 变体（零通配符）的 `stmt_contains_refuse`；在 `partition_layer_mode_c_and_mode_d` 中区分显式拒绝能力（`stmt_contains_refuse` / `on_zero_match_refuse`）与 `pure_born`（`MatchBorn`），当且仅当满足 `(a) explicit_refuse_ent_count >= 1 && refusable_ent_count >= 2` 或 `(b) explicit_refuse_ent_count == 0 && pure_born_ent_count >= 2` 且沿 `ent_list`（`G_tbl` 锁序）跨全部 `cand_c`/`mode_d_ent` 存在反序对 `max_born_key(E_i) >= min_born_key(E_j)`（按 `(decl_ordinal, decl_name.lexical_compare)`）时，将对应涉拒绝 `cand_c` 实体降级至 Mode D 统一按 `RefusalKey` 仲裁；无跨表拒绝竞争的常规单实体与严格单调多表 `pure_born`（如 `m02_s21` `def_ctp_1`）100% 保持原 Mode C `O(1)` SQL / 0-Seq-Scan 下推零退化；
    2. `src/engine/fold.mbt:1608, 1639-1650`：为 `unordered_dup_born_pairs` 补齐 `s0.get_row(da.target_ent, ia.target_pk) is None` 守卫，并将 `inv_hi` 比较替换为显式 `decl_ordinal` → `decl_name.lexical_compare` → `payload_index`；
    3. `src/engine/m02_s2_oracle_ref_test.mbt:4275, 4281-4294, 4403, 4508-4577`（`F-04`）：将 `s0` 已存在主键（附 `!dup_born_in_s0` 防止误触发 `on_zero_match_refuse`）与同层重复出生统一并入 `layer_refusal` 延迟仲裁；`:5340-5546, 5715, 5758`（`F-06`）：新增 `ref_collect_onlyby_cols_from_policy_expr` 与 `ref_find_filter_bound_param_for_col` 与 `plan/query_plan.mbt` 1-to-1 对齐，并将 `joins`、`RelExists`、`RelCountCmp` 内部求值上下文的 `onlyby_param_map` 置空严格隔离。
- 最近的现有测试（路径）：
  - `src/engine/m02_s2_issue63_referee_regression_test.mbt`（`m02_s2_issue63_02_same_layer_multi_refuse_and_zero_match_arbitration_pg`）
  - `src/engine/m02_s3_random_diff_oracle_test.mbt`（`m02_s3_01`、`m02_s3_02`）
- 逃逸证明（escape-proof 命令与结果）：
  - 在修复前基线 `59bfd281` 独立检出上运行最近既有测试（完整输出落盘于 `docs/new-engine-semantic-polish/evidence/cycle-3/escape_proof_nearest_59bfd281.log`）：
    - `moon test --target native ./src/engine -f '*m02_s2_issue63_02*'` → `Total tests: 1, passed: 1, failed: 0.`（green）
    - `AXIOM_DIFF_SEEDS=5 moon test --target native ./src/engine -f '*m02_s3*'` → `Total tests: 2, passed: 2, failed: 0.`（green）
- 逃逸类别与子类：A5 判定器缺口（叠加 B1 跨段多实体拒绝与别名 `OnlyBy` 生成维度缺失）。
- 类别依据：修复前的随机差分生成器未构造跨多段 Mode C（`kp_delete_risk` 切分）`on_zero_match_refuse` 竞争、跨表 Mode C `MatchBorn` `23505` 与 Mode D `Refuse` 竞争及 `OnlyBy` 别名参数查询，且独立参考裁判自身在 `MatchBorn` 与 `OnlyBy` 别名上存在未同步缺口。
- 要补的覆盖（层、推导方法、目标文件）：
  - `src/engine/semantic_polish_f03_f04_f06_test.mbt`（PG 18 `native` + `js`，5 个黑盒回归测试）：
    - `m01_s2_f03_probe_4a_multi_seg_mode_c_zero_match_refuse`（`PROBE_4A`：多段 Mode C Delete/filtered Update `kp_delete_risk` + `on_zero_match_refuse` 与单实体保 Mode C 正对照）；
    - `m01_s2_f04_probe_4b1_same_table_refuse_vs_matchborn_dup_pk`（`PROBE_4B1`：同表早 `Refuse` vs 晚 `MatchBorn` 重复 PK）；
    - `m01_s2_f04_probe_4b2_cross_table_mode_d_refuse_vs_mode_c_matchborn`（`PROBE_4B2`：7 组用例覆盖直接/嵌套 `Branch`/`KeyOrBornBranch` `Refuse`、逆序 `MatchBorn`、单可拒绝实体保 Mode C、反序与单调 `pure_born` 正反对照）；
    - `m01_s2_f04_fold_unordered_dup_born_lexical_order`（同层无序重复出生词典序与 `s0` 已有 PK 守卫）；
    - `m01_s2_f06_probe_3_onlyby_alias_and_rel_context_parity`（`PROBE_3`：5 组用例覆盖正反 `OnlyBy` 别名绑定、嵌套 `PolicyExpr::OnlyBy` 别名及 `RelExists`/`RelCountCmp` 谓词上下文隔离）。
  - `src/engine/semantic_polish_f04_wbtest.mbt`（`m01_s2_f04_wb_fold_unordered_dup_born`，`native` + `js`）：直测 `execute_layer_fold` 的 `lexical_compare` 破平与 `s0` 已有 PK 守卫。
  - `src/engine/m02_s3_random_diff_oracle_test.mbt`（`1..100` CI、`1..500` 及样本外 `30001..30060`，`native` + `js`）：扩展 `f03_f04_xtable_refuse` 与 `f06_onlyby_alias`（及 `f02_vo_sibling`、`f05_homog_dec_order`）维度并断言 4 项计数均 `> 0`。
- 类别普查（修复后；同层拒绝仲裁、出生碰撞与 `OnlyBy` 绑定写者普查）：

  | 写者位置 | 职责 | 闭合状态 | 状态 |
  |---|---|---|---|
  | `src/engine/set_pushdown.mbt` (`stmt_contains_refuse` & `partition_layer_mode_c_and_mode_d`) | 同层 Mode C / Mode D 跨实体拒绝降级判定 | 穷尽 6 变体 `TransitionStmt`；按 `(a)+(b)` 精确降级跨表拒绝竞争与反序 `pure_born`，同时保持单实体与单调 `pure_born` 100% Mode C 零退化 | covered（`PROBE_4A`、`PROBE_4B2`、`m02_s21`、`m02_s3` 560 种子） |
  | `src/engine/fold.mbt` (`unordered_dup_born_pairs`) | Mode D 同层无序重复出生仲裁 | 增 `s0.get_row(...) is None` 守卫，改显式 `(decl_ordinal, decl_name.lexical_compare, payload_index)` | covered（`m01_s2_f04_wb_fold_unordered_dup_born`、`m01_s2_f04_fold_unordered_dup_born_lexical_order`） |
  | `src/engine/m02_s2_oracle_ref_test.mbt` (`dispatch_in_tx`) | 独立参考裁判 `MatchBorn` 拒绝仲裁 | `s0` 已有 PK（含 `!dup_born_in_s0`）与同层重复出生均并入 `layer_refusal` 延迟裁决 | covered（`PROBE_4B1`、`PROBE_4B2`、`m02_s3` 560 种子） |
  | `src/engine/m02_s2_oracle_ref_test.mbt` (`query`) | 独立参考裁判 `OnlyBy` 别名与 `RelFilter` 上下文隔离（`F-06`） | 同步 `plan/query_plan.mbt:1287, 2072` `find_filter_bound_param_for_col`；`joins`/`RelExists`/`RelCountCmp` 保持空 `onlyby_param_map` | covered（`PROBE_3`、`m02_s3` 560 种子） |

- red-first 证明（修复后；命令与结果）：
  - 修复前（`59bfd281`，于修复落地前执行；其中 3 项引擎侧在修复后仍于 `59bfd281` 独立复现 `red [test-failure]`）：
    - `bash scripts/escape-proof.sh --target native engine 59bfd281 'm01_s2_f03_probe_4a_multi_seg_mode_c_zero_match_refuse'` → `Total tests: 1, passed: 0, failed: 1. ESCAPE-PROOF: red [test-failure]`
    - `bash scripts/escape-proof.sh --target native engine 59bfd281 'm01_s2_f04_probe_4b1_same_table_refuse_vs_matchborn_dup_pk'` → `Total tests: 1, passed: 0, failed: 1. ESCAPE-PROOF: red [test-failure]`
    - `bash scripts/escape-proof.sh --target native engine 59bfd281 'm01_s2_f04_probe_4b2_cross_table_mode_d_refuse_vs_mode_c_matchborn'` → `Total tests: 1, passed: 0, failed: 1. ESCAPE-PROOF: red [test-failure]`
    - `bash scripts/escape-proof.sh --target native engine 59bfd281 'm01_s2_f04_fold_unordered_dup_born_lexical_order'` → `Total tests: 1, passed: 0, failed: 1. ESCAPE-PROOF: red [test-failure]`
    - `bash scripts/escape-proof.sh --target native engine 59bfd281 'm01_s2_f04_wb_fold_unordered_dup_born'` → `Total tests: 1, passed: 0, failed: 1. ESCAPE-PROOF: red [test-failure]`
    - `bash scripts/escape-proof.sh --target native engine 59bfd281 'm01_s2_f06_probe_3_onlyby_alias_and_rel_context_parity'` → `Total tests: 1, passed: 0, failed: 1. ESCAPE-PROOF: red [test-failure]`
  - 修复后（`HEAD`）：
    - `bash scripts/escape-proof.sh --target <native|js> engine HEAD '*m01_s2_f03*'` → 双目标均 `Total tests: 1, passed: 1, failed: 0. ESCAPE-PROOF: green`
    - `bash scripts/escape-proof.sh --target <native|js> engine HEAD '*m01_s2_f04*'` → 双目标均 `Total tests: 4, passed: 4, failed: 0. ESCAPE-PROOF: green`
    - `bash scripts/escape-proof.sh --target <native|js> engine HEAD '*m01_s2_f06*'` → 双目标均 `Total tests: 1, passed: 1, failed: 0. ESCAPE-PROOF: green`
- 最小 schema 复现（下游报告时必填）：不适用（`#78` 形式化语义终审发现）。
- 依赖缺陷（仅 C2）：不适用。
