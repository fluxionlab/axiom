```text
status: 已完成
design-round: 0/3
cycle: 3/3
current-milestone: M-02
milestones: 2/2
risks: 5/5
progress: M02-未闭环终验交付项(down): 6, 3, 0 || 6, 0
reentries: 0
next-step: 无（全部里程碑与终验门禁通过，交回主 agent 补充总结并报告用户）
```

# 新内核形式化语义终审 6 项局部边界收口（`F-01..F-06`）设计文档

## 1. 背景与基线

- **基线提交与工作树状态**（实测证据：`docs/new-engine-semantic-polish/evidence/d0/e1_baseline_arch.log`）：
  - `HEAD`：`59bfd281b526061363c2f0b38a30723fb554e196`（新内核步骤 0–2 及其首轮深度审查收口基线）。
  - 既有工作树保留路径（全程原样不动，严禁改动或提交）：
    - `M docs/agent-project-profile.md`
    - `?? docs/architecture/new-engine-refactor-paradigm-audit.md`
    - `?? docs/new-engine-concurrency-and-oracle/`
    - `?? docs/new-engine-review-closure/`
    - `?? docs/target-owned-sql-engine/`
- **基线门禁实测结果**（`evidence/d0/e1_baseline_arch.log`、`e2_e3_test_slices.log`、`e4_ledger_and_schema_audit.log`）：
  - `moon fmt --check`：exit `0`（`0.02s`）。
  - `bash scripts/must-not-compile.sh`：exit `0`（`0.10s`，`27 lines are refused as marked, and no other`；4 个内部包外部导入封锁 OK）。
  - `python3 scripts/every-bound-is-needed.py`：exit `0`（`2.42s`，`frozen_v2=21/21 zero-diff+zero-untracked, shared_infra=3/3 locked, driver_core_allowlist=OK, text_json_allowlist=OK, new_public_pkgs=4, bounds_verified=5, sql_plan_op_bijection=active(OK)`）。
  - PG 18 隔离测试容器 `axiom-pg-test`（`127.0.0.1:55439`）就绪，定向测试切片（`plan`/`sql_compiler`/`engine` 共 12 个用例）与 5 种子随机差分双目标（`native` `0.89s`、`js` `1.51s`，`142` 步）全绿。
- **经源码核实的 6 项局部边界漏项现状**：
  1. **`F-01`（`HIGH`）**：`src/plan/privacy_flow.mbt:3668`（`validate_is_live_in_policy_expr`）写 `let _ = live_states`，未拒绝 `(live_col=Some(_), live_states=[])` 与 `(live_col=None, live_states 非空)`；`src/sql_compiler/query_sql.mbt:2054-2065`（`compile_is_live_exists_sql`）仅在 `live_states.length() > 0` 时追加状态过滤，导致空状态列表静默 Fail-Open，而 `RefOracleDb`（`src/engine/m02_s2_oracle_ref_test.mbt:2024-2031`）返回 `TriFalse`。
  2. **`F-02`（`HIGH`）**：`src/sql_compiler/query_sql.mbt:2365-2413`（`effective_policies_for_query_slots`）仅以粗粒度布尔值 `has_visible_or` 纳入实体全部 `Allow`/`OnlyBy` 策略，即使 `build_visible_or_conds`（`:2759-2848`）对查询实际引用的列因同表兄弟 `Allow(shows_cols, AllowAll)` 化简为 `"TRUE"`（或策略根本不授予该列）而零引用该策略，仍预分配 `$k` 参数槽位，导致 PG 18 执行报 `08P01`（主表 `TargetCol`、连接表 `JoinCol`、`RelExists`/`RelCountCmp` 均受影响）。
  3. **`F-03`（`HIGH`）**：`src/engine/set_pushdown.mbt:2185` 仅在 `mode_d_ent.length() > 0 && cand_c.length() > 0` 时降级 `on_zero_match_refuse`；当全层皆 Mode C 但被 `flat_plan_has_kp_delete_risk`（`:2631`）拆为多个 `LayerExecSegment::ModeC` 段时，`src/engine/dispatch.mbt:5020` 在前段触发零匹配拒绝后跳过后续 Mode C 段，颠倒 Issue `#63` `RefusalKey` 声明序。
  4. **`F-04`（`MEDIUM`）**：`RefOracleDb::dispatch_in_tx`（`src/engine/m02_s2_oracle_ref_test.mbt:4217, 4443`）遇到 `MatchBorn` 主键冲突或同层重复出生直接 `raise`，未并入 `layer_refusal`；跨表混合层中 `G_tbl` 靠前的 Mode C `MatchBorn` 撞 PG `23505` 提前中止事务，抢占后续 Mode D 段更小 `decl_ordinal` 的 `TransitionStmt::Refuse`；`src/engine/fold.mbt:1639` 的 `unordered_dup_born_pairs` 仍用 MoonBit 默认 `String` 短序而非 `lexical_compare`。
  5. **`F-05`（`MEDIUM`）**：`src/plan/compile.mbt` 未校验单条 `OrderSpec` 为可排序标量族、未禁止同一目标实体（`target_ent`）混用异构排序类型族；`src/engine/pg_arrays.mbt:621-642`（`sql_value_compare_semantic`）跨类型退化为字符串序，产生非传递 3-环 `Int(2) < Int(10) < Text("15") < Int(2)`，且 `RefOracleDb` `ref_values_compare`（`:551`）直接抛 `EvalFailure` 崩溃。全仓源码扫描证实既有测试中仅 `src/engine/m02_s2_issue63_referee_regression_test.mbt:417-459` 将 Case C（`ConstOrder(10L)`）与 Case D（`CauseColOrder("tag")` `Text`）合并挂在 `i63_tgt`（`evidence/d0/e4_ledger_and_schema_audit.log`）。
  6. **`F-06`（`LOW-MEDIUM`）**：`RefOracleDb::query`（`src/engine/m02_s2_oracle_ref_test.mbt:5279-5283`）仅构造同名 `onlyby_map[p] = p`，未同步 `src/plan/query_plan.mbt:2048-2075`（`find_filter_bound_param_for_col`）从 `q.filter` 顶层合取等式解析 `OnlyBy` 别名参数绑定的逻辑，且 `RelExists`/`RelCountCmp` 内部 `predicate` 评估上下文 `pctx`（`:5445, 5486`）继承了根表 `onlyby_map`（而 `sql_compiler/query_sql.mbt:3014` 使用空映射）。

## 2. 目标与完成定义

| Task 目标 / 要求 | 承重 | 确立方式与证据位置 |
|---|---|---|
| 核心目标 1（6 项根因闭环与零越界） | — | 验收契约 1（A + B + C 类全部通过，零残余） |
| 核心目标 2（裁判扩展与干净克隆终验） | — | 验收契约 2（A + B 类全部通过，零失败） |
| 核心目标 3（`escaped-defect` 台账闭环） | — | 验收契约 3（B + C 类 100% 全查通过，零误差） |
| `REQ-01`（`F-01` `IsLiveEntity` 校验 + SQL `AND FALSE`） | 核心目标 1 | `D-01` + `plan`/`sql_compiler` 三目标单测 + `59bfd281` `red [test-failure]` 证明（`M-01-S1`） |
| `REQ-02`（`F-02` `VisibleOr` 槽位 1-to-1 精确匹配） | 核心目标 1 | `D-02` + `sql_compiler` 槽位单测 + PG 18 端到端查询与 `RefOracleDb` 对账 + `59bfd281` `08P01` `red [test-failure]`（`M-01-S1`） |
| `REQ-03`（`F-03` 多段 Mode C `on_zero_match_refuse`） | 核心目标 1 | `D-03` + `PROBE_4A` PG 18 回归 + `59bfd281` `red [test-failure]`（`M-01-S2`） |
| `REQ-04`（`F-04` `MatchBorn` 同层仲裁与词典序） | 核心目标 1 | `D-03`/`D-04` + `PROBE_4B1`/`PROBE_4B2` PG 18 回归 + `59bfd281` `red [test-failure]`（`M-01-S2`） |
| `REQ-05`（`F-05` `OrderSpec` 静态同族 + 全序防御） | 核心目标 1 | `D-05` + `plan` 编译期拒绝单测 + `engine` 同族 `Int+Decimal`/`Text` 与跨类型传递性回归 + `59bfd281` `red [test-failure]`（`M-01-S1`） |
| `REQ-06`（`F-06` `RefOracleDb` `OnlyBy` 别名 + 差分扩展） | 核心目标 1、2 | `D-06` + `PROBE_3` PG 18 对照回归 + `m02_s3` 扩展随机差分（`M-01-S2` & `M-02-S1`） |
| `REQ-07`（架构红线与工作树保护） | 核心目标 1 | `every-bound-is-needed.py` + `git diff src/ontology/pkg.generated.mbti scripts/` + `git status -s` 每圈核验 |
| `REQ-08`（干净隔离克隆全仓双目标终验） | 核心目标 2 | 干净隔离克隆完整 `bash scripts/ci.sh` + `AXIOM_DIFF_SEEDS=500` + `AXIOM_DIFF_SEED_START=30001 AXIOM_DIFF_SEEDS=60`（`native` + `js`）（`M-02-S1`） |
| `REQ-09`（`docs/escaped-defects/` 合规台账） | 核心目标 3 | 4 篇 `full` 级条目（`F-01`、`F-02`、`F-03`/`F-04` 含 `F-06` 说明、`F-05`）经 `README.md` 闭表校验、`git cat-file -e` 与 `git show`/`rg` 100% 全查（`M-02-S1`） |

**完成定义**：全部 3 份验收契约通过（`0` 残余、`0` 失败、`0` 未知），全部 5 条风险（`R-01..R-05`）`已退休`，全部 2 个里程碑（`M-01`、`M-02`）`已完成`。

## 3. 决定登记

- **`D-01`（`F-01`：`IsLiveEntity` 静态配对拒绝复用既有 Q5 错误变体 + SQL `AND FALSE` 纵深防御）**
  - **结论**：
    1. 在 `src/plan/privacy_flow.mbt`（`validate_is_live_in_policy_expr`）中，当 `live_col is Some(lc)` 且 `live_states.length() == 0`、或 `live_col is None` 且 `live_states.length() > 0` 时，抛出既有 Q5 变体 `PlanError::CallerNamedSubjectLivenessForbidden(context~, reason=...)`（明确说明非法配对原因）。
    2. 在 `src/sql_compiler/query_sql.mbt`（`compile_is_live_exists_sql`）中，当 `live_col is Some(_)` 且 `live_states.length() == 0` 时在 `EXISTS (...)` 子查询内追加 `" AND FALSE"`（保留外层 `CASE WHEN (<subject_id_sql>) IS NULL THEN NULL::boolean ELSE EXISTS (...) END`，保证非空主体返 `FALSE`、`NULL` 主体返 `NULL::boolean`，与 `RefOracleDb` `TriFalse`/`TriUnknown` 完全一致）。
  - **理由**：复用既有 `CallerNamedSubjectLivenessForbidden` 满足 Task 优先复用既有 Q5 变体的指引，保持 `src/plan/pkg.generated.mbti` 零变更，且确保 `scripts/escape-proof.sh` 在 `59bfd281` 上无需新符号即可直接编译并给出 `ESCAPE-PROOF: red [test-failure]`；同时 `sql_compiler` 的 `" AND FALSE"` 作为独立纵深防御，阻断直接调用编译器时的静默 Fail-Open。
  - **证据位置**：`src/plan/privacy_flow.mbt:3635-3690`、`src/plan/pkg.generated.mbti:54`、`src/sql_compiler/query_sql.mbt:2054-2065`、`evidence/d0/e4_ledger_and_schema_audit.log`（33/33 既有调用零违例）。
  - **被否替代方案**：新增 `PlanError::InvalidIsLivePolicy` 变体（会导致测试引用新变体而在 `59bfd281` 上触发 `escape-proof.sh` `compile-failure`，无额外语义收益）。
  - **返工后果**：局部仅影响 `privacy_flow.mbt` 与对应 `plan` 测试，无跨里程碑返工。

- **`D-02`（`F-02`：按实际引用列与 `build_visible_or_conds` 同构化简逻辑精确收集 `VisibleOr` 槽位）**
  - **结论**：
    1. 在 `src/sql_compiler/query_sql.mbt` 新增 `collect_visible_or_cols_from_expr`：递归遍历 `Expr`（含 `VisibleOr` 自身的 `col_expr` 与 `fallback` 嵌套），分别收集根表 `TargetCol(q.entity, col)` 列集合与各连接别名 `JoinCol(alias, col)` 列集合；在 `compile_read_query` 中对 `q.filter`、`q.computed_projections` 及所有 `RelCountCmp.rhs` 收集主表与连接表 `VisibleOr` 引用列，并对每个 `RelExists`/`RelCountCmp` 的 `predicate` 单独收集 `_rel` 目标表 `VisibleOr` 引用列。
    2. 新增 `effective_policies_for_query_slots_by_cols(policies, entity_spec, is_count_query~, visible_or_cols~)`：先取 `effective_where_policies(policies, is_count_query~)`；再对 `visible_or_cols` 中每个非 `Secret`/`SecretPersonal` 列严格复现 `build_visible_or_conds` 的判断（若存在 `shows_cols` 限制或 `CountOnly`、且无针对该列的无条件 `Allow(AllowAll)`，则仅纳入实际授予该列的 `Allow`/`OnlyBy` 策略；若存在授予该列的 `Allow(AllowAll)`，该列被化简为 `"TRUE"`/`excl_parts`，消费 0 个正向策略槽位，绝不纳入兄弟策略！）。
    3. 根表若纳入 `PolicyMode::OnlyBy(col)` 且 `onlyby_param_map` 含 `col`，分配对应用户参数槽位；连接表与 `_rel` 保持 `strict_onlyby_map=true` 空映射，仅分配实际发射的 `pol.predicate` 槽位。
  - **理由**：将槽位分配与 `build_visible_or_conds` 的化简条件绑定为精确 1-to-1 同构关系，杜绝一切多分配（PG `08P01`）与少分配（PG `42P02`），同时消除旧代码将主表 `query_has_visible_or` 误广播到未在 `VisibleOr` 中引用的 `q.joins` 连接表的潜在 `08P01` 漏项。
  - **证据位置**：`src/sql_compiler/query_sql.mbt:2365-2413, 2653-2848, 3010-3265`。
  - **被否替代方案**：在最终 SQL 生成后通过正则扫描 `$k` 重编号/裁剪参数列表（属事后补丁绕过，易受字符串字面量干扰且违背单一真相编译原则）。
  - **返工后果**：局部限于 `src/sql_compiler/query_sql.mbt`，由单测与 PG 18 回归在 `M-01-S1` 立即闭合。

- **`D-03`（`F-03` & `F-04` 引擎侧：按单层拒绝能力与 `pure_born` 跨表序逆转精确降级仲裁 + `fold.mbt` 词典序与 `s0` 已存在出生对齐）**
  - **结论**（`c=2` 经 `R-05` 实测分支演进，未触及冻结项）：
    1. 在 `src/engine/set_pushdown.mbt`（`partition_layer_mode_c_and_mode_d`）将单实体拒绝能力细分为两类：`ent_explicit_refuse[ent]`（`by_ent[ent]` 含 `stmt_contains_refuse(d.body)` 或 `d.on_zero_match_refuse is Some(_)`）与 `ent_pure_born[ent]`（含 `d.pure_born`），并令 `ent_can_refuse[ent] := ent_explicit_refuse[ent] || ent_pure_born[ent]`。统计 `explicit_refuse_ent_count`、`pure_born_ent_count` 与 `refusable_ent_count`。当且仅当满足下列两条件之一时，将所有 `ent_can_refuse[ent] == true` 的 `cand_c` 实体降级至 `mode_d_ent`：
       - **(a)** `explicit_refuse_ent_count >= 1 && refusable_ent_count >= 2`（完整覆盖纯多段 Mode C `kp_delete_risk` + `on_zero_match_refuse` 及混合 Mode C+D `Refuse`/`on_zero_match_refuse` vs `MatchBorn`）；或
       - **(b)** `explicit_refuse_ent_count == 0 && pure_born_ent_count >= 2`，且按 `ent_list`（即严格 `G_tbl.entity_lock_order` 辅以实体名 `lexical_compare`）执行序排列的所有 `pure_born` 实体（含 `cand_c` 与 `mode_d_ent`）中存在跨表声明序反序对 `(E_i, E_j)`（`i < j` 且 `max_born_key(E_i) >= min_born_key(E_j)`，键为 `(decl_ordinal, decl_name.lexical_compare)`）。
       当 `explicit_refuse_ent_count == 0` 且所有跨表 `pure_born` 实体沿 `ent_list` 严格单调递增（如 `m02_s21` `def_ctp_1` 中 `def_child (0, "act_children") < def_parent (0, "act_parent")`）时，先执行段若撞 PG `23505` 其 `RefusalKey` 数学上严格小于一切后续段，100% 保持原 Mode C `O(1)` SQL / `0 Seq Scan` 零退化；一旦存在任意跨表 `pure_born` 反序或相等声明键仍自动降级 Mode D 严格按 `RefusalKey` 仲裁。
    2. 在 `src/engine/fold.mbt:1600-1645`：① `unordered_dup_born_pairs` 仅在 `s0.get_row(da.target_ent, ia.target_pk) is None` 时将双无序重复出生收集为配对（若 `pk` 已在 `s0` 中存在，两条 `MatchBorn` 均走主循环由 `apply_validated_effect` 各自记录 `RefusalKey`，最终按最小 `decl_ordinal` 裁决，消除与 `RefOracleDb` 的边缘分叉）；② `:1639` 比较 `ia` 与 `ib` 时废除 MoonBit 默认 `String` 短序元组比较，改用显式 `decl_ordinal` -> `decl_name.lexical_compare` -> `payload_index` 词典序。
  - **理由**：`ModeD` 在 `dispatch.mbt:5460-5710` 已天然支持跨全部 `ModeD` 段收集 `layer_fold_refusals`（涵盖 `TransitionStmt::Refuse`、`on_zero_match_refuse`、`MatchBorn` `DUPLICATE_PRIMARY_KEY`）并在段末统一按最小 `RefusalKey` 裁决回滚；(a)+(b) 精确判定在数学上保持 100% 跨段 `RefusalKey` 全序等价的同时，消除纯多表顺序批量出生（`m02_s21` `def_ctp_1`）的 `Seq Scan` 退化，落实 `R-05` 预设分支与 `REQ-04` 常规 Mode C `Birth` 零退化要求。
  - **证据位置**：`src/engine/set_pushdown.mbt:2085-2205, 2631`、`src/engine/dispatch.mbt:5018-5055, 5415-5495, 5705-5710`、`src/engine/fold.mbt:1268, 1600-1645, 2256`、`src/engine/m02_s21_ivm_scalar_extremum_test.mbt:533-545`。
  - **被否替代方案**：在 `dispatch.mbt:5020` 强行继续执行后续 `ModeC` 段并用 `SAVEPOINT` 捕获 PG `23505`（引入嵌套子事务复杂度、潜在锁序违规与额外 SQL 往返，不如直接纳入已有 Mode D 预检仲裁干净可靠）。
  - **返工后果**：局部限于 `set_pushdown.mbt` 与 `fold.mbt`，在 `M-01-S2` 全量 5 包测试中立即验证。

- **`D-04`（`F-04` 裁判侧：`RefOracleDb::dispatch_in_tx` 将 `MatchBorn` 主键冲突与同层重复出生纳入 `layer_refusal` 延迟仲裁）**
  - **结论**：
    1. `src/engine/m02_s2_oracle_ref_test.mbt:4217`：遇到 `s0[tent].contains(pk)` 时不再直接 `raise`，而是构造 `RefRefusal { decl_ordinal: eval_rule.decl_ordinal, decl_name: eval_rule.name, branch_ordinal: 0, payload_index: eval_rule.payload_index, code: "DUPLICATE_PRIMARY_KEY:\{tent}" }` 并入 `layer_refusal = Some(ref_better_refusal(layer_refusal, rf))`，跳过向 `matched_targets` 追加该出生。
    2. `src/engine/m02_s2_oracle_ref_test.mbt:4443`：同层对同一尚不存在 `pk` 存在 `birth_count > 1` 时不再直接 `raise`：若存在至少一条 `MatchBorn` 无 `OrderSpec`（`order_val is None`），对其全部无序出生对按 `(decl_ordinal, decl_name [lexical], payload_index)` 取较大者（对齐 `fold.mbt:1639`）；否则按已排序的 `row_apps` 取第二条及后续 `MatchBorn`（对齐 `fold.mbt:1268, 2256`）并入 `layer_refusal`，随后 `continue` 跳过该行修改并继续评估同层其余实体与行，最终在层末统一抛出最小 `RefusalKey`。
  - **理由**：与引擎 `fold.mbt` 及 Issue `#63` 形式语义 100% 同构，确保同表/跨表早 `Refuse` 与晚 `MatchBorn` 重复 PK 在引擎与参考裁判上给出完全一致的拒绝码。
  - **证据位置**：`src/engine/m02_s2_oracle_ref_test.mbt:4210-4230, 4430-4455, 4570-4585`。
  - **被否替代方案**：无（直接 `raise` 已证实违反 Issue `#63` 同层声明序仲裁）。
  - **返工后果**：仅影响测试裁判文件 `m02_s2_oracle_ref_test.mbt`。

- **`D-05`（`F-05`：`OrderSpec` 编译期标量族校验与同目标实体同族约束 + 运行期 `type_rank` 全序纵深防御）**
  - **结论**：
    1. **编译期（`src/plan/compile.mbt`）**：定义 `OrderTypeFamily`（`Numeric` 含 `Int64`/`TimestampMs`/`Decimal(..)`；`Text` 含 `Text`；`Bool` 含 `Bool`）。复用 `infer_static_expr_type_in_plan` 并增加严格分支一致性辅助函数，校验每条声明了 `order = Some(...)` 的 `ActionDecl`（含 `TargetColOrder`、`ArgOrder`、`ConstOrder`）与 `CascadeRuleDecl`（含 `TargetColOrder`、`CauseColOrder`、`ArgOrder`、`ConstOrder`）：
       - 静态类型落入不可排序类型（`Bytes | Json | Vector(..) | TextArray | IntArray`）或 `IfElse`/`Coalesce`/`Min`/`Max` 分支间存在异构类型族时，拒绝并抛 `PlanError::CompileNeedsOrder(decls=[decl_name], reason="unsortable_or_heterogeneous_order_spec: ...")`；
       - 同一目标实体（`target_ent`）上，所有静态可判定类型族的 `order = Some(...)` 声明（跨全部 `InteractionDecl.actions` 与 `CascadeRuleDecl`）必须属于同一 `OrderTypeFamily`，否则抛 `PlanError::CompileNeedsOrder(decls=[first_decl, decl_name], reason="heterogeneous_order_spec_family_on_entity: ...")`（`LitNull` 与无类型注解批处理 `ArgField` 归为动态，不误拒合法批处理）。
    2. **既有测试实体解耦**：将全仓唯一混用测试 `src/engine/m02_s2_issue63_referee_regression_test.mbt` 中 Case D（`Text CauseColOrder("tag")`）拆到独立目标实体 `i63_tgt_txt`（保持 Case A/B/C/D 全部断言与语义覆盖 100% 不变，零删减）。
    3. **运行期全序纵深防御**：
       - `src/engine/pg_arrays.mbt`（`sql_value_compare_semantic`）：先比较固定 `type_rank`（`Int|Decimal => 0`、`Float => 1`、`Text => 2`、`Bool => 3`、`Bytes => 4`、`Null => 5`），同族内走精确全序（`Int`/`Decimal` 统一 `decimal_compare`、`Text` 走 `lexical_compare`、`Bool` 走 `Bool::compare`、`Bytes` 走 `compare_bytes_lex`），数学上严格满足反对称性与传递性，杜绝跨类型 3-环。
       - `src/engine/m02_s2_oracle_ref_test.mbt`：为 `ref_rule_app_sort_compare` 新增与 `sql_value_compare_semantic` 100% 同构的 `ref_priority_values_compare`（保持普通查询/过滤表达式的 `ref_values_compare` 严格类型检查不变）。
  - **理由**：编译期从源头阻止同一目标实体混用异构排序键并复用既有 `PlanError::CompileNeedsOrder`（零 `.mbti` 变动），运行期用固定 `type_rank` 为动态批处理 `ArgField` 与直接引擎调用提供不可绕过的严格全序防线。
  - **证据位置**：`src/plan/compile.mbt:60-200`、`src/engine/pg_arrays.mbt:621-642`、`src/engine/m02_s2_oracle_ref_test.mbt:551`、`src/engine/m02_s2_issue63_referee_regression_test.mbt:417-459`、`evidence/d0/e4_ledger_and_schema_audit.log`。
  - **被否替代方案**：仅按单个碰撞组（而非整个 `target_ent`）校验同族（不满足 Task 显式要求「同一目标实体（`target_ent`）上所有声明了 `order = Some(...)` 的 `ActionDecl` 与 `CascadeRuleDecl` 必须属于同一排序类型族」）。
  - **返工后果**：局部限于 `compile.mbt`、`pg_arrays.mbt` 与测试文件，在 `M-01-S1` 立即验证全量 5 包零误伤。

- **`D-06`（`F-06`：`RefOracleDb::query` 同步 `find_filter_bound_param_for_col` `OnlyBy` 别名绑定与 `RelFilter` 上下文隔离）**
  - **结论**：
    1. 在 `src/engine/m02_s2_oracle_ref_test.mbt`（`RefOracleDb::query:5279-5283`）精确同步 `src/plan/query_plan.mbt:2010-2100` 的解析逻辑：收集根表 `q.entity` 策略中的全部 `OnlyBy` 列（`PolicyMode::OnlyBy` + 嵌套 `PolicyExpr::OnlyBy`），判定 `has_non_onlyby_allow`，优先通过等价的 `ref_find_filter_bound_param_for_col(qf.expr(), q.entity, ob_col, allowed_params)` 解析顶层合取等式 `TargetCol == Param` / `Param == TargetCol` 别名绑定，未命中时回退同名参数。
    2. 核对并同步 `joins` 与 `rel_filters`：`join_pol_ctx` 保持空 `onlyby_param_map` + `strict_onlyby_map=true`（与 `sql_compiler/query_sql.mbt:3155, 3254` 一致）；将 `RelExists`/`RelCountCmp` 谓词求值上下文 `pctx`（`:5445, 5486`）的 `onlyby_param_map` 置为空映射（与 `sql_compiler/query_sql.mbt:3014` `rel_vo_conds` 一致）。
    3. 在 `src/engine/m02_s3_random_diff_oracle_test.mbt` 中补充上述 6 项新增边界的随机化覆盖（兄弟 `Allow(shows_cols, AllowAll)` + `VisibleOr`、`OnlyBy` 别名参数、多段跨表 `on_zero_match_refuse` / `MatchBorn` 拒绝竞争、同族 `OrderSpec`）。
  - **理由**：彻底消除裁判在别名 `OnlyBy` 查询上的假分叉，并让 `500 + 60` 种子随机差分持续看护全部 6 项边界。
  - **证据位置**：`src/plan/query_plan.mbt:1287-1315, 2010-2100`、`src/sql_compiler/query_sql.mbt:3014, 3155, 3254`、`src/engine/m02_s2_oracle_ref_test.mbt:5279-5345, 5445, 5486`。
  - **被否替代方案**：无。
  - **返工后果**：仅影响测试裁判与随机差分测试文件。

- **`D-07`（2 里程碑 3 步高效交付与分层门禁策略）**
  - **结论**：规划 2 个里程碑共 3 步（`C = 3`）：
    - `M-01`（2 步，`M-01-S1` 完成 `F-01` + `F-02` + `F-05`；`M-01-S2` 完成 `F-03` + `F-04` + `F-06` + `m02_s3` 扩展与受影响 5 包双目标全测 + 静态架构门禁）；
    - `M-02`（1 步，`M-02-S1` 完成 4 篇 `docs/escaped-defects/2026-12-31-*.md` 合规台账 + 干净隔离克隆完整 `bash scripts/ci.sh` 与 `500 + 60` 种子双目标终验）。
  - **理由**：每步承载 3 项紧密内聚的代码修复或 4 篇高核验密度台账（满足 `4–6` 条语义步上限），中间里程碑用 `every-bound-is-needed.py`（`2.4s`）+ 受影响 5 包双目标全测避免重复消耗 `25m` 冻结 `v2` 全测，终验仅在 `M-02` 跑一次完整 `ci.sh` + `500 + 60` 双目标，实现最高交付吞吐且零检出率损失。
  - **证据位置**：`docs/new-engine-review-closure/retro.md` 实测复盘、`evidence/d0/e1_baseline_arch.log`。
  - **被否替代方案**：将 6 项拆成 6 个单步并在每步跑全仓 `ci.sh`（浪费约 2 小时重复冻结包测试，无新增信号）。
  - **返工后果**：若 `M-02` 发现文档误差，按局部锁定续验可合法继承 `ci.sh` 终验结论，返工成本 `< 3m`。

- **`D-08`（纯旧接口 `red-first` 留痕守则与台账规划）**
  - **结论**：
    1. 所有 `F-01..F-06` 回归测试均只调用既有公开接口（零新公开符号），工作者在修复提交落地前先于 `59bfd281` 上运行 `bash scripts/escape-proof.sh` 记录真实 `ESCAPE-PROOF: red [test-failure]` 日志入 `evidence/cycle-<c>/`（修复后再在 `HEAD` 上运行记录 `ESCAPE-PROOF: green`）。
    2. `M-02-S1` 交付 4 篇 `full` 级 `docs/escaped-defects/2026-12-31-*.md` 条目（均为 `issue: #78`，遵循 `docs/escaped-defects/README.md` 封闭词表与新内核既有 `module` 约定）：
       - `2026-12-31-issue-78-is-live-entity-empty-states-fail-open.md`（`F-01`，`mechanism: admission-policy`，`module: plan, sql_compiler`）
       - `2026-12-31-issue-78-visible-or-unconditional-allow-08p01.md`（`F-02`，`mechanism: sql-pushdown`，`module: sql_compiler`）
       - `2026-12-31-issue-78-multi-segment-mode-c-and-matchborn-refusal-order.md`（`F-03`/`F-04`，`mechanism: event-folding`，`module: engine`，附纯测试裁判 `F-06` `OnlyBy` 别名同步说明）
       - `2026-12-31-issue-78-heterogeneous-order-spec-non-transitive-compare.md`（`F-05`，`mechanism: compile-validation`，`module: plan, engine`）
    3. 每篇台账提交前须逐条用 `git show` / `rg` 原始输出核对正文每一处源码行号、计数与失败输出，确保零偏差。
  - **理由**：严格遵循 `.agents/skills/escaped-defect/SKILL.md` 第 4–5 节与单一 `mechanism` 建档规则，避免出现上轮 `DEF-M03-S2-01`/`02` 类文档计数/行号误差。
  - **证据位置**：`.agents/skills/escaped-defect/SKILL.md`、`docs/escaped-defects/README.md`、`evidence/d0/e4_ledger_and_schema_audit.log`。
  - **被否替代方案**：把 6 项混写成 1 篇多 `mechanism` 台账（违反 `README.md` 单一 `mechanism` 词表要求）。
  - **返工后果**：仅涉及文档更新，可局部返工续验。

## 4. 风险清单

| 编号 | 状态 | 不确定的量 | 依赖它的决定 | 消除方式与分支 |
|---|---|---|---|---|
| `R-01` | **已退休**（`d0`） | 全仓既有 33 处 `IsLiveEntity` 构造调用是否含非法 `(live_col, live_states)` 配对导致 `F-01` 误伤现有测试 | `D-01` | `d0` 实验 `E4b` 已扫描全部 33 处调用，结果 `0` 处违例（`evidence/d0/e4_ledger_and_schema_audit.log`），已退休。 |
| `R-02` | **已退休**（`d0`） | `F-01`/`F-05` 是否必须新增 `PlanError` 变体引发 `.mbti` 变动或 `escape-proof.sh` `compile-failure` | `D-01`、`D-05`、`D-08` | 核实 `src/plan/pkg.generated.mbti` 已有 `CallerNamedSubjectLivenessForbidden` 与 `CompileNeedsOrder`，语义/字段完全适配且零 `.mbti` 变动（`E1`），已退休。 |
| `R-03` | **已退休**（`c1`） | `F-02` 精确按列收集 `VisibleOr` 槽位是否在 `CountOnly`/`OnlyToExclude`/嵌套 `VisibleOr`/`LEFT JOIN`/`RelExists`/`RelCountCmp` 任一路径产生少分配（`42P02`）或多分配（`08P01`） | `D-02` | `M-01-S1` 已在 `sql_compiler` 单测断言 14 组形态 `$k` 严格 1-to-1 相等，并在 PG 18 完成 6 组查询对账零 `08P01`/`42P02`（`1e10bf0e`，`c=1` 干净克隆独立复验全绿），已退休。 |
| `R-04` | **已退休**（`c1`） | 除 `m02_s2_issue63_referee_regression_test.mbt` 外，是否还有隐蔽既有测试受 `F-05` 同目标实体 `OrderSpec` 同族校验影响 | `D-05` | `M-01-S1` 已跑通受影响 5 包全量 `native`/`js`（463/463）与 `wasm-gc`（194/194）零误伤，全仓仅 `m02_s2_issue63_referee_regression_test.mbt` Case D 需解耦实体且零删减断言（`1e10bf0e`，`c=1` 干净克隆独立复验全绿），已退休。 |
| `R-05` | **已退休**（`c3`） | `F-03`/`F-04` 跨段降级 `refusable_ent_count >= 2` 是否影响任何既有 `O(1)` SQL 条数契约测试，或在新 `500+60` 种子随机差分中暴露新的裁判偏差 | `D-03`、`D-04`、`D-06` | `M-01-S2` 已按预设分支将 `D-03` 收窄为 `(a)+(b)` 并验证 `m02_s21`/`m05_s51`/`v2_comparison_test` 零退化；`M-02`（`c=3` 干净隔离克隆 @ `f3abd691`）独立跑通完整 `bash scripts/ci.sh` 与 `AXIOM_DIFF_SEEDS=500` + `AXIOM_DIFF_SEED_START=30001 AXIOM_DIFF_SEEDS=60`（`native` + `js` 共 `1120` 种子·目标运行）零失败，已退休。 |

## 5. 验收契约

### 验收契约 1（对应核心目标 1：`F-01..F-06` 根因闭环与架构红线零越界）

- **性质**：A 类（编译期/SQL 编译器/PG 18 对抗探针回归与 `escape-proof.sh` 先红后绿）+ B 类（全仓架构门禁、`src/ontology/pkg.generated.mbti` 与 `scripts/` 零 diff、工作树 5 处保留路径不动）+ C 类（6 项根因彻底性与零绕过语义审查）。
- **人口的权威来源**：
  - A/C 类：Task 明确列出的 6 项局部边界漏项（`F-01..F-06`）及其对应的全部受影响写者/校验器（`src/plan/{privacy_flow,compile,query_plan}.mbt`、`src/sql_compiler/query_sql.mbt`、`src/engine/{set_pushdown,dispatch,fold,pg_arrays,m02_s2_oracle_ref_test}.mbt`）。
  - B 类：仓库 `find src -name "moon.pkg"` 全集、`scripts/every-bound-is-needed.py` 冻结清单与 `git diff` / `git status -s` 原始输出。
- **信任基**：MoonBit 1.0 编译器/测试运行器、Node 26、Docker `axiom-pg-test` PostgreSQL 18（`127.0.0.1:55439`）、`scripts/must-not-compile.sh`、`scripts/every-bound-is-needed.py`、`scripts/escape-proof.sh` 与 `git`。
- **未知即失败**：任何未运行、被跳过（`#skip`）、`escape-proof.sh` 报 `compile-failure` 或无法确认根因的测试/检查均判失败；`every-bound-is-needed.py` 任何未识别包均失败。
- **残余容忍**：`0`（与 Task「价值判断」一致）。
- **资格化方式**：
  - A 类：全部 6 项新增回归测试在基线 `59bfd281` 上执行 `bash scripts/escape-proof.sh` 必须产出 `ESCAPE-PROOF: red [test-failure]`（负对照：复现对应缺陷如 `08P01`、Fail-Open、错误拒绝码、非传递/漏拒、裁判分叉），在修复后产出 `ESCAPE-PROOF: green`（正对照）；同时 `scripts/must-not-compile.sh` 与 `scripts/every-bound-is-needed.py` 维持 100% 绿灯。
  - C 类：独立验收者 100% 全查 6 项的完整 `git diff` 与原始实测日志，逐项裁定无容忍分支/吞错/降级绕过且常规 Mode C `Birth` 零退化（6/6 覆盖）。
- **A 类命令与预期**：
  - `bash scripts/escape-proof.sh --target <native|wasm-gc> plan 59bfd281 '<F01/F05 filter>'` → `red [test-failure]`；在修复提交上 `native`/`js`/`wasm-gc` → `green`。
  - `bash scripts/escape-proof.sh --target <native|wasm-gc> sql_compiler 59bfd281 '<F01/F02 filter>'` → `red [test-failure]`；在修复提交上 `native`/`js`/`wasm-gc` → `green`。
  - `bash scripts/escape-proof.sh --target <native|js> engine 59bfd281 '<F02/F03/F04/F05/F06 filter>'` → `red [test-failure]`；在修复提交上 `native`/`js` → `green`。
  - 受影响 5 包双目标门禁：`moon fmt --check && moon info && git diff --exit-code src/ontology/pkg.generated.mbti scripts/ && moon check --deny-warn --target native && moon check --deny-warn --target js && moon check --deny-warn --target wasm-gc ./src/ontology ./src/plan ./src/sql_compiler && moon test --target wasm-gc ./src/ontology ./src/plan ./src/sql_compiler && bash scripts/must-not-compile.sh && python3 scripts/every-bound-is-needed.py && moon test --target native ./src/ontology ./src/plan ./src/sql_compiler ./src/engine ./src/v2_comparison_test && NODE_PATH="$PWD/node_modules" moon test --target js ./src/ontology ./src/plan ./src/sql_compiler ./src/engine ./src/v2_comparison_test` → 全部 exit `0`、`0 failed`。
- **C 类策略与吞吐估算**：固定人口 = `6` 项（`F-01..F-06`），100% 全查不抽样；独立裁定依据为 Task `REQ-01..REQ-07` 与 `.agents/skills/escaped-defect/SKILL.md` 禁止绕过清单；裁定记录写入 `docs/new-engine-semantic-polish/new-engine-semantic-polish-acceptance.md`；吞吐估算：`M-01` 2 步完成代码实现（每步 ~`20m`）与 2 圈独立验收（每圈 ~`8m`）。
- **一次真实切片上的运行（`d0`，基线 `59bfd281`）**：
  - 实测清单：`evidence/d0/e1_baseline_arch.log`、`evidence/d0/e2_e3_test_slices.log`、`evidence/d0/e4_ledger_and_schema_audit.log`。
  - 计数：静态架构门禁 3/3 通过（`0` 失败、`0` 未知，合计 `2.54s`）；最邻近既有回归切片 `6` 组命令（`12` 个用例）`12/12` 通过（`0` 失败、`0` 未知）；`IsLiveEntity` 全仓扫描 `33/33` 合法（`0` 违例、`0` 未知）。
  - 单位成本：定向测试组中位墙钟 `0.31s/组`（样本量 `6 >= 5`）；静态架构门禁全套 `2.54s`。
  - 未验证部分（列为风险）：新增 `F-01..F-06` 修复后的全量受影响 5 包双目标测试与 `R-03`/`R-04`/`R-05`。

### 验收契约 2（对应核心目标 2：裁判扩展与干净隔离克隆全仓双目标终验）

- **性质**：A 类（干净隔离克隆完整 `bash scripts/ci.sh` + `AXIOM_DIFF_SEEDS=500` + `AXIOM_DIFF_SEED_START=30001 AXIOM_DIFF_SEEDS=60` 双目标）+ B 类（`frozen_v2=21/21`、`sql_plan_op_bijection=56/56`、`0 #skip`、`.mbti` 双目标零分叉）。
- **人口的权威来源**：仓库全部测试包（`moon test --outline` 核对无多条/少条/跳过）+ 确定性随机种子集合 `{1..500} ∪ {30001..30060}` × `{native, js}`（共 `1120` 种子·目标运行）。
- **信任基**：`scripts/ci.sh`、`scripts/every-bound-is-needed.py`、`RefOracleDb`（经 `F-04`/`F-05`/`F-06` 对齐并保留 `m02_s2_01` 故障注入资格化测试）与 Docker PG 18 `127.0.0.1:55439`。
- **未知即失败**：任一步骤非 0 退出、存在 `#skip`、或任意种子/步发生引擎与 `RefOracleDb` 四维状态/结果/拒绝/查询差异均判失败。
- **残余容忍**：`0`（与 Task「价值判断」一致）。
- **资格化方式**：`m02_s2_01_referee_fault_injection_qualification` 持续验证 4 维差分裁判对注入故障 100% 拒收、还原后通过；`scripts/every-bound-is-needed.py --self-test` 已为既有信任基门禁。
- **A 类命令与预期（干净隔离克隆上执行）**：
  1. `bash scripts/ci.sh` → exit `0`（0..6 全阶段通过、`0 #skip`、`frozen_v2=21/21`、`sql_plan_op_bijection=56/56`）。
  2. `AXIOM_DIFF_SEEDS=500 moon test --target native ./src/engine -f '*m02_s3*'` → `Total tests: 2, passed: 2, failed: 0.`
  3. `AXIOM_DIFF_SEEDS=500 NODE_PATH="$PWD/node_modules" moon test --target js ./src/engine -f '*m02_s3*'` → `Total tests: 2, passed: 2, failed: 0.`
  4. `AXIOM_DIFF_SEED_START=30001 AXIOM_DIFF_SEEDS=60 moon test --target native ./src/engine -f '*m02_s3*'` → `Total tests: 2, passed: 2, failed: 0.`
  5. `AXIOM_DIFF_SEED_START=30001 AXIOM_DIFF_SEEDS=60 NODE_PATH="$PWD/node_modules" moon test --target js ./src/engine -f '*m02_s3*'` → `Total tests: 2, passed: 2, failed: 0.`
- **一次真实切片上的运行（`d0`，基线 `59bfd281`）**：
  - 实测清单：`evidence/d0/e2_e3_test_slices.log`。
  - 计数：`AXIOM_DIFF_SEEDS=5` 双目标（`10` 种子·目标运行，共 `284` 步）`10/10` 通过（`0` 失败、`0` 未知）。
  - 单位成本：`native` `0.18s/种子`（`5` 种子 `0.89s`），`js` `0.30s/种子`（`5` 种子 `1.51s`）；据此推算 `500 + 60 = 560` 种子双目标约需 `100s + 168s ≈ 4.5m`；完整 `bash scripts/ci.sh` 按本仓上一任务 `c=6` 干净克隆实测为 `~25m`。
  - 未验证部分（列为风险）：新增边界合入后的全量 `560` 种子双目标运行与干净克隆完整 `ci.sh`（在 `M-02-S1` 完成）。

### 验收契约 3（对应核心目标 3：`escaped-defect` 台账规范闭环）

- **性质**：B 类（元数据块闭表字段校验 + `git cat-file -e <fix-commit>^{commit}` 可解析性）+ C 类（4 篇台账正文与 `git show` / `rg` / `escape-proof.sh` 原始输出的 100% 事实一致性全查）。
- **人口的权威来源**：本次任务新增的全部 `docs/escaped-defects/2026-12-31-*.md` 文件（`D-08` 规定 4 篇 `full` 级条目，由 `git diff --name-only 59bfd281..HEAD -- docs/escaped-defects/` 权威派生）。
- **信任基**：`docs/escaped-defects/README.md` 封闭词表、`.agents/skills/escaped-defect/SKILL.md` 第 5 节卡片字段、`git cat-file`、`git show`、`rg` 与 `evidence/` 日志。
- **未知即失败**：缺失元数据块、任一字段不在封闭词表、`fix-commit` 不可解析、缺失必需卡片字段或任一行号/计数无法从 `git show`/源码复核的均判失败。
- **残余容忍**：`0`（与 Task「价值判断」一致）。
- **资格化方式**：B 类由一次性校验命令逐文件核查全部封闭词表字段与 `git cat-file -e`（对 `d0` 6 篇真实条目已运行正对照，篡改字段/坏 sha 立即报错）；C 类由独立验收者直接对照原始 `git show`、`rg` 与 `evidence/` 逐条全查。
- **C 类策略与吞吐估算**：固定人口 = `4` 篇台账（≤ 6 篇微验收上限），100% 全查不抽样；独立裁定依据为 `docs/escaped-defects/README.md`、`.agents/skills/escaped-defect/SKILL.md` 及实际提交 `git show`；裁定记录写入 `docs/new-engine-semantic-polish/new-engine-semantic-polish-acceptance.md`；吞吐估算：4 篇台账编写 + 核对 ~`10m`，验收者人工 4 篇全查 ~`5m`（合并于 `M-02` 终验圈执行）。
- **一次真实切片上的运行（`d0`，既有 6 篇 2026-12-31 台账切片）**：
  - 实测清单：`evidence/d0/e4_ledger_and_schema_audit.log`。
  - 计数：`6/6` 通过（`0` 失败、`0` 未知）。
  - 单位成本：元数据与 `git cat-file -e` 确定性核验中位 `13.39ms/篇`（样本量 `6 >= 5`）；参考上一任务 `M-03-S1`（5 篇台账）实测，撰写约 `2m/篇`、独立验收 C 类全查约 `1m/篇`。

## 6. 圈计划

| 里程碑 | 状态 | 覆盖要求 | 前置 | 退休风险 | 进度量 | 估算圈数 |
|---|---|---|---|---|---|---|
| `M-01` | 已完成 | `REQ-01..REQ-07`（全部 6 项代码、回归与 `m02_s3` 随机差分扩展） | 无 | `R-03`、`R-04` | `未闭环核心边界项(down)`（`6 -> 3 -> 0`） | 2 圈 |
| `M-02` | 已完成 | `REQ-07..REQ-09`（4 篇台账 + 干净隔离克隆完整 `ci.sh` 与 `500+60` 双目标终验） | `M-01` | `R-05` | `M02-未闭环终验交付项(down)`（`6 -> 0`：4 篇台账 + 1 份完整 `ci.sh` + 1 份 `500+60` 双目标终验） | 1 圈 |

### `M-01` 详情（竖切片：6 项局部语义与裁判边界 100% 根因闭环）

- **可观察的结果**：`F-01..F-06` 全部在根因层修复并带 `59bfd281` `ESCAPE-PROOF: red [test-failure]` 与 `HEAD` `ESCAPE-PROOF: green` 证明，随机差分生成器 `m02_s3` 纳入新增边界，受影响 5 包双目标全测 + 纯无 FFI 包 `wasm-gc` + 静态架构门禁全绿，且所有架构与工作树红线零越界。
- **验收命令（标 `待审` 时全套执行）**：
  ```bash
  export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
  bash scripts/ensure-deps.sh
  moon fmt --check
  moon info && git diff --exit-code -- src/ontology/pkg.generated.mbti src/plan/pkg.generated.mbti src/sql_compiler/pkg.generated.mbti src/engine/pkg.generated.mbti scripts/
  moon check --deny-warn --target native
  moon check --deny-warn --target js
  moon check --deny-warn --target wasm-gc ./src/ontology ./src/plan ./src/sql_compiler
  moon test --target wasm-gc ./src/ontology ./src/plan ./src/sql_compiler
  bash scripts/must-not-compile.sh
  python3 scripts/every-bound-is-needed.py
  moon test --target native ./src/ontology ./src/plan ./src/sql_compiler ./src/engine ./src/v2_comparison_test
  NODE_PATH="$PWD/node_modules" moon test --target js ./src/ontology ./src/plan ./src/sql_compiler ./src/engine ./src/v2_comparison_test
  ```
- **进度量反映不了的完成条件**：① 6 项均为根因结构性修复且无绕过写法、常规 Mode C `Birth` 零退化（验收者 C 类全查）；② 全部 6 项在 `59bfd281` 上留存可复验 `red [test-failure]` 日志（非 `compile-failure`）；③ 工作树 5 处保留路径零改动。
- **初始步划分**：
  - **`M-01-S1`（`F-01` + `F-02` + `F-05`：静态校验、精确 `VisibleOr` 槽位与 `OrderSpec` 全序防御）**：
    - 交付内容：按 `D-01`、`D-02`、`D-05` 闭合 `F-01`、`F-02`、`F-05`（含 `m02_s2_issue63_referee_regression_test.mbt` Case D 实体解耦），先在 `59bfd281` 上执行 `escape-proof.sh` 留存 `red [test-failure]` 证据后再合入生产修复，跑通受影响包 `native`/`js`/`wasm-gc` 测试、`must-not-compile.sh`、`every-bound-is-needed.py` 并提交检查点（保持 `M-01` `开放`，预计进度量 `6 -> 3`）。
  - **`M-01-S2`（`F-03` + `F-04` + `F-06` + `m02_s3` 扩展与 `M-01` 全套 5 包门禁）**：
    - 交付内容：按 `D-03`、`D-04`、`D-06` 闭合 `F-03`、`F-04`、`F-06`，留存 `59bfd281` `red [test-failure]` 证据（`PROBE_4A`、`PROBE_4B1`、`PROBE_4B2`、`PROBE_3`），将 `F-01..F-06` 新增边界纳入 `m02_s3_random_diff_oracle_test.mbt`，运行 `M-01` 全套受影响 5 包双目标门禁与静态架构门禁，提交检查点并标 `M-01` `待审`（预计进度量 `3 -> 0`）。

### `M-02` 详情（`escaped-defect` 台账闭环与干净隔离克隆全仓双目标终验）

- **可观察的结果**：4 篇合规 `docs/escaped-defects/2026-12-31-*.md` 台账提交落地且与 `git show`/`rg`/`escape-proof.sh` 原始输出 100% 一致；干净隔离克隆上完整 `bash scripts/ci.sh` + `AXIOM_DIFF_SEEDS=500`（`native` + `js`）+ 样本外 `AXIOM_DIFF_SEED_START=30001 AXIOM_DIFF_SEEDS=60`（`native` + `js`）全部零失败。
- **验收命令（干净隔离克隆上执行）**：
  ```bash
  export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
  bash scripts/ci.sh
  AXIOM_DIFF_SEEDS=500 moon test --target native ./src/engine -f '*m02_s3*'
  AXIOM_DIFF_SEEDS=500 NODE_PATH="$PWD/node_modules" moon test --target js ./src/engine -f '*m02_s3*'
  AXIOM_DIFF_SEED_START=30001 AXIOM_DIFF_SEEDS=60 moon test --target native ./src/engine -f '*m02_s3*'
  AXIOM_DIFF_SEED_START=30001 AXIOM_DIFF_SEEDS=60 NODE_PATH="$PWD/node_modules" moon test --target js ./src/engine -f '*m02_s3*'
  ```
- **进度量反映不了的完成条件**：4 篇台账正文每一处行号、计数、命令与普查表均与 `git show`/`rg` 原始输出零误差（验收者 C 类 100% 全查）；全部工作树 5 处保留路径与 21 个冻结 `v2` 包零改动；验收者验毕彻底清理临时隔离克隆。
- **初始步划分**：
  - **`M-02-S1`（4 篇台账闭环 + 干净隔离克隆完整 `ci.sh` 与 `500+60` 双目标终验）**：按 `D-08` 撰写并核对 4 篇台账并显式路径提交，在干净隔离克隆跑通全套终验命令并保存日志入 `evidence/cycle-<c>/`，标 `M-02` `待审`（预计进度量 `6 -> 0`）。

## 7. 估算与硬预算

- **预计总圈数 `C = 3`**（`M-01` 2 圈 + `M-02` 1 圈）：
  - **单位成本来源（本仓上一任务 `docs/new-engine-review-closure/retro.md` 实测值 + 本轮 `d0` 切片实测值）**：
    - 代码实现步工作者均值 `~22m/步`（`M-01` 2 步约 `35–45m`）；
    - 中间里程碑独立验收（受影响 5 包双目标 + C 类审查）均值 `~7–9m/圈`（`M-01` 2 圈约 `15–18m`）；
    - 台账撰写（4 篇，`~2m/篇`）+ 完整干净克隆 `ci.sh`（`~25m`）+ `560` 种子双目标（`d0` `E3` 实测推算 `~4.5m`）：`M-02-S1` 工作者约 `~38m`，`M-02` 独立验收（干净克隆 `ci.sh` + `560` 种子 + 4 篇台账全查）约 `~34m`；
    - 运行期复评率历史实测 `0.00`（`0/7` 圈）。
  - **假设**：`M-01-S1` 与 `M-01-S2` 首验通过（零退回），`M-02-S1` 台账经 `git show`/`rg` 自查零行号计数误差；**下一次核对点**：`c=1` 结束（核对 `M-01-S1` 实测工作者/验收墙钟与 `R-03`/`R-04` 收敛状态）。
- **硬预算（与估算分离，严禁随估算上调）**：
  - 外部付费 API 费用上限：**`0`**（来源：Task「价值判断」；当前已用量：**`0`**）。
  - 圈数/墙钟硬上限：Task 未设置硬圈数上限（遵循模板仅立项 3 轮计数终止与无人值守闭环）。
