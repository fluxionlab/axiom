# 运行记录 — `new-engine-semantic-polish`

- 生成印记：`generated-by: orchestrated-task | template-sha256: b5f663485901 | generated-at: 2026-12-31`
- 任务文件：`docs/new-engine-semantic-polish/new-engine-semantic-polish-task.md`
- 设计文档：`docs/new-engine-semantic-polish/new-engine-semantic-polish.md`
- 执行环境说明：常驻主 agent（`Gemini Neon (XHigh)`）通过 `invoke_subagent`（显式指定 `Model: "Gemini Neon (High)"`）派发独立评审、工作者与验收者，并支持 `send_message` 双工答疑与同一步内续用；执行环境不报告 token 或费用（统一记「无」，外部付费 API 费用 `0`）。

---

## d0 · 主 agent（首次立项与切片实验）

- **模型与强度**：主 agent · `Gemini Neon (XHigh)`（XHigh）
- **结论**：完成任务文件生成与自检（`0` 未替换占位符、完整嵌入 `docs/agent-project-profile.md`）、全仓源码现状核实（`F-01..F-06`）、4 项真实切片与静态普查实验（`E1..E4`），退休立项期风险 `R-01`（33/33 `IsLiveEntity` 合法配对）与 `R-02`（复用既有 `PlanError` 变体实现零 `.mbti` 变动），起草设计文档七部分并初始化状态头，准备派发首次立项独立评审。
- **对上一轮预期的逐条核对**：首轮无上一轮预期。
- **本轮写下的预期与预计投入**：
  1. 独立评审核验 `D-01..D-08`、3 份验收契约切片实测、`R-01..R-05` 及 2 里程碑 3 步圈计划后，满足评审四条件判 **`通过`** 并生成 `approved-d0` 快照、置 `next-step` 为 `M-01-S1`。
  2. 预计独立评审墙钟约 `4–6m`（参考本仓上轮 `d0` 评审实测 `4m 16s`）。
- **偏离说明**：无。
- **证据位置**：
  - `docs/new-engine-semantic-polish/new-engine-semantic-polish-task.md`
  - `docs/new-engine-semantic-polish/new-engine-semantic-polish.md`
  - `docs/new-engine-semantic-polish/evidence/d0/e1_baseline_arch.log`
  - `docs/new-engine-semantic-polish/evidence/d0/e2_e3_test_slices.log`
  - `docs/new-engine-semantic-polish/evidence/d0/e4_ledger_and_schema_audit.log`
- **本轮用量**：无（外部付费 `0`）。
- **活动墙钟**：`5m`（`2026-12-31T06:16:00Z`–`2026-12-31T06:21:00Z`）。
- **下一步**：派发独立评审（`Gemini Neon (High)`，进入方式「首次立项的评审」）。

---

## d0 · 独立评审（首次立项的评审）

- **模型与强度**：独立评审 · `Gemini Neon (High)`（High）
- **结论**：**`通过`**（`design-round: 0/3`，四项评审条件全部满足，零阻塞问题，记入 3 条非阻塞注意事项 `N-01..N-03`）。
- **对上一轮预期的逐条核对**：
  1. 「独立评审核验 `D-01..D-08`、3 份验收契约切片实测、`R-01..R-05` 及 2 里程碑 3 步圈计划后，满足评审四条件判 `通过` 并生成 `approved-d0` 快照、置 `next-step` 为 `M-01-S1`」→ **命中**（证据：`docs/new-engine-semantic-polish/new-engine-semantic-polish-review.md`、`docs/new-engine-semantic-polish/evidence/snapshots/approved-d0/`、`docs/new-engine-semantic-polish/new-engine-semantic-polish.md` 状态头）。
  2. 「预计独立评审墙钟约 `4–6m`」→ **命中**（实测 `4m 20s`，`2026-12-31T06:22:58Z`–`2026-12-31T06:27:18Z`）。
- **本轮写下的预期与预计投入**：
  1. `M-01-S1` 闭合 `F-01`、`F-02`、`F-05`，在 `59bfd281` 上留存具名 `ESCAPE-PROOF: red [test-failure]` 日志，并在修复检查点上通过受影响包 `native`/`js`（及纯无 FFI 包 `wasm-gc`）全测与静态架构门禁，进度量 `未闭环核心边界项(down)` 由 `6` 降至 `3`。
  2. 风险 `R-03` 与 `R-04` 在 `M-01-S1` 完成实测验证并达到退休条件。
  3. 4 个新内核包 `.mbti`、`scripts/`、21 个冻结 `v2` 包及 5 处工作树保留路径零改动。
  4. 预计投入：工作者 ~`20m`（`15–25m`），独立验收 ~`8m`（`6–10m`），外部付费 API 费用 `0`。
- **偏离说明**：无。
- **证据位置**：
  - 评审账本与结论：`docs/new-engine-semantic-polish/new-engine-semantic-polish-review.md`
  - 放行基线快照：`docs/new-engine-semantic-polish/evidence/snapshots/approved-d0/`
  - 验收记录（`M-01-S1` 下一步与门禁）：`docs/new-engine-semantic-polish/new-engine-semantic-polish-acceptance.md`
  - 独立查核源码与门禁：`src/plan/{privacy_flow,compile,query_plan}.mbt`、`src/plan/pkg.generated.mbti`、`src/sql_compiler/{query_sql,expr_sql}.mbt`、`src/engine/{set_pushdown,dispatch,fold,pg_arrays,m02_s2_oracle_ref_test,m02_s2_issue63_referee_regression_test,m02_s2_oracle_slice_test}.mbt`、`src/ontology/transition.mbt`、`docs/escaped-defects/README.md`；重跑 `python3 scripts/every-bound-is-needed.py` 与 `bash scripts/must-not-compile.sh` 均 exit `0`。
- **本轮用量**：无（外部付费 `0`）。
- **活动墙钟**：`4m 20s`（`2026-12-31T06:22:58Z`–`2026-12-31T06:27:18Z`）。
- **下一步**：`M-01-S1：按 D-01/D-02/D-05 闭合 F-01、F-02、F-05（含 59bfd281 red-first 证据与受影响包三目标/双目标及静态架构门禁）`。

---

## c1 · 主 agent（派发 `M-01-S1` 工作者）

- **模型与强度**：主 agent · `Gemini Neon (XHigh)` → 派发工作者 · `Gemini Neon (High)`
- **结论**：核对状态头与 `acceptance.md`「下一步要达成的结果」完全一致（均指向 `M-01-S1`）；将 `d0` 核实源码线索与评审非阻塞提示 `N-01`（`query_sql.mbt:1444-1482` `forced_false` 节点短路及 `is_count_query=true` `VisibleOr` 槽位一致性）、`N-03`（`ArgOrder` 含 `VisibleOr` 分支族校验及 `id`/`_version` 内置列识别）记入本条并随 brief 交底，派发 `M-01-S1` 工作者。
- **派发事实交底要点**：
  - `F-01`：`src/plan/privacy_flow.mbt:3635-3690`（`validate_is_live_in_policy_expr`）、`src/sql_compiler/query_sql.mbt:2054-2065`（`compile_is_live_exists_sql`）、复用 `PlanError::CallerNamedSubjectLivenessForbidden`（`src/plan/pkg.generated.mbti:54`）。
  - `F-02`：`src/sql_compiler/query_sql.mbt:1430-1505`（`collect_visible_or_refs` 与 `forced_false` 短路）、`:2365-2413`（`effective_policies_for_query_slots`）、`:2653-2848`（`build_visible_or_conds`）、`:3010-3265`（`compile_read_query`）；务必落实 `N-01`。
  - `F-05`：`src/plan/compile.mbt:60-200`（已有 `infer_static_expr_type_in_plan`）、`src/plan/pkg.generated.mbti:41`（复用 `PlanError::CompileNeedsOrder`）、`src/engine/pg_arrays.mbt:621-642`（`sql_value_compare_semantic`）、`src/engine/m02_s2_oracle_ref_test.mbt:520-560`（`ref_values_compare` / `ref_rule_app_sort_compare`）、`src/engine/m02_s2_issue63_referee_regression_test.mbt:417-459`（Case D 目标实体解耦至 `i63_tgt_txt`）；务必落实 `N-03`。
  - `red-first`：`scripts/escape-proof.sh` 覆盖整个目标包的 `*_test.mbt` 到 `59bfd281` 运行，务必先写纯旧接口测试在 `59bfd281` 跑出 `ESCAPE-PROOF: red [test-failure]` 并存日志入 `docs/new-engine-semantic-polish/evidence/cycle-1/` 再落生产修复。
- **证据位置**：`docs/new-engine-semantic-polish/new-engine-semantic-polish-acceptance.md`、`docs/new-engine-semantic-polish/new-engine-semantic-polish-review.md`
- **本轮用量**：无（外部付费 `0`）。
- **活动墙钟**：`<1m`（`2026-12-31T06:28:00Z`）。
- **下一步**：等待 `M-01-S1` 工作者完成实现、留痕与检查点提交。

---

## c1 · 工作者（`M-01-S1`：`F-01`、`F-02`、`F-05`）

- **模型与强度**：工作者 · `Gemini Neon (High)`（High）
- **结论**：完成 `M-01-S1` 全部实现、纯旧接口 `59bfd281` `red-first` 留痕（6/6 `ESCAPE-PROOF: red [test-failure]`）、检查点 `1e10bf0e` `green` 验证（8/8 `ESCAPE-PROOF: green`）与受影响 5 包三目标/双目标及静态架构门禁全绿，提交检查点 `1e10bf0e`，保持 `M-01` 为 `开放` 并提交「工作者提案」交独立验收者判定。
- **对上一轮预期的逐条核对**：由下一位独立验收者核对。
- **本轮写下的预期与预计投入**：由独立验收者写下下一圈预期；工作者提案下一步为 `M-01-S2`。
- **偏离说明**：无（严格按 `D-01`、`D-02`、`D-05` 及评审提示 `N-01`、`N-03` 执行；额外在 `F-02` 中补齐单策略 `Allow(DenyAll)` 无 `OnlyToExclude` 时 `build_visible_or_conds` 输出字面 `"FALSE"` 触发 `forced_false` 的同构分支）。
- **证据位置**：
  - 检查点提交：`1e10bf0ed5db01b3fad2067c0af8c5e65d062601`
  - 工作者提案：`docs/new-engine-semantic-polish/new-engine-semantic-polish-acceptance.md`
  - `red-first` 与门禁日志：`docs/new-engine-semantic-polish/evidence/cycle-1/{red_f01_plan,red_f05_plan,red_f01_sql,red_f02_sql,red_f02_engine,red_f05_engine,green_head_escape_proofs,gate_m01_s1}.log`
- **本轮用量**：无（外部付费 `0`）。
- **活动墙钟**：`22m 30s`（`2026-12-31T06:28:01Z`–`2026-12-31T06:50:31Z`）。
- **下一步**：交由 `c1` 独立验收者核验检查点 `1e10bf0e` 与证据目录。

---

## c1 · 主 agent（派发第 1 圈独立验收者）

- **模型与强度**：主 agent · `Gemini Neon (XHigh)` → 派发验收者 · `Gemini Neon (High)`
- **结论**：核实 `M-01-S1` 工作者已留下检查点提交 `1e10bf0e`（10 个源码/测试文件显式提交，工作树保留路径零污染）及「工作者提案」，按流程派发新起独立验收者执行第 `1` 圈（`c=1`）干净隔离克隆验收。
- **证据位置**：`1e10bf0e`、`docs/new-engine-semantic-polish/new-engine-semantic-polish-acceptance.md`、`docs/new-engine-semantic-polish/evidence/cycle-1/`
- **本轮用量**：无（外部付费 `0`）。
- **活动墙钟**：`<1m`（`2026-12-31T06:51:45Z`）。
- **下一步**：等待第 `1` 圈独立验收者裁定。

---

## c1 · 验收者（独立验收 `M-01-S1` 检查点 `1e10bf0e`）

- **模型与强度**：验收者 · `Gemini Neon (High)`（High）
- **结论**：**`接受`**（检查点 `1e10bf0ed5db01b3fad2067c0af8c5e65d062601` 独立干净克隆复验与 C 类 100% 全查全部通过；进度量 `未闭环核心边界项(down)` 由 `6` 降至 `3`；退休风险 `R-03`、`R-04`，`risks: 4/5`；`M-01` 保持 `开放`，`cycle: 1/3`，推进 `next-step` 至 `M-01-S2`）。
- **对上一轮预期的逐条核对**（核对 `d0` 独立评审预期）：
  1. 「`M-01-S1` 闭合 `F-01`、`F-02`、`F-05`，在 `59bfd281` 上留存具名 `ESCAPE-PROOF: red [test-failure]` 日志，并在修复检查点上通过受影响包 `native`/`js`（及纯无 FFI 包 `wasm-gc`）全测与静态架构门禁，进度量 `未闭环核心边界项(down)` 由 `6` 降至 `3`」→ **命中**（干净隔离克隆 `/tmp/axiom-accept-c1-642` @ `1e10bf0e` 独立复验：`red [test-failure]` 6/6、`green` 6/6、`wasm-gc` 194/194、`native` 5 包 463/463、`js` 5 包 463/463、`0 #skip`、`must-not-compile.sh` 27/27、`every-bound-is-needed.py` `frozen_v2=21/21` + `sql_plan_op_bijection=active(OK)`）。
  2. 「风险 `R-03` 与 `R-04` 在 `M-01-S1` 完成实测验证并达到退休条件」→ **命中**（`R-03`：`sql_compiler` 14 组 `VisibleOr` 形态 1-to-1 槽位全绿 + PG 18 6 组对账零 `08P01`/`42P02`；`R-04`：5 包 463/463 双目标零误伤，全仓仅 `m02_s2_issue63_referee_regression_test.mbt` Case D 实体解耦且零删减断言）。
  3. 「4 个新内核包 `.mbti`、`scripts/`、21 个冻结 `v2` 包及 5 处工作树保留路径零改动」→ **命中**（`git diff --exit-code` 零差异、`every-bound-is-needed.py` `frozen_v2=21/21 zero-diff+zero-untracked`、主工作树 `git status -s` 仅保留原 5 处路径）。
  4. 投入预期：「工作者 ~`20m`（`15–25m`），独立验收 ~`8m`（`6–10m`），外部付费 API 费用 `0`」→ **命中**（实测工作者 `22m 30s`、验收者 `6m 15s`，外部付费 `0`）。
- **本轮写下的预期与预计投入**（下一圈 `c=2`，`M-01-S2`）：
  1. `F-03`、`F-04`、`F-06`（`PROBE_4A`、`PROBE_4B1`、`PROBE_4B2`、`PROBE_3`）在 `59bfd281` 上产出具名 `ESCAPE-PROOF: red [test-failure]` 证据，修复后连同扩展后的 `m02_s3` 随机差分及受影响 5 包全套三目标/双目标门禁与静态架构门禁在干净克隆上全部通过（`0 failed`、`0 #skip`），进度量 `未闭环核心边界项(down)` 由 `3` 降至 `0`，里程碑 `M-01` 达成 `已完成`。
  2. 常规无跨表拒绝竞争的 Mode C 集合下推及 `m05_s51_sql_plan_op_o1_explain_test.mbt` / `v2_comparison_test` 的 `O(1)` SQL 条数契约零退化。
  3. 4 个新内核包 `.mbti`、`scripts/`、21 个冻结 `v2` 包与 5 处工作树保留路径零改动。
  4. 预计投入：工作者 ~`22m`（`18–28m`），独立验收 ~`7m`（`5–9m`），外部付费 API 费用 `0`。
- **偏离说明**：无（`diff approved-d0` 零差异；按「探索边界」记录一条不掩盖当前树成员的非阻塞备注：既有机理 `alloc_expr_slots` 仍无条件为 `VisibleOr` 短路分支内直接携带的 `Expr::Param`/`CallerId`/`NowMs` 分配槽位，供后续独立评审参考，不阻断本圈）。
- **同类缺陷检索行**：本圈无新增、复发或关闭的实现缺陷卡片。
- **证据位置**：
  - 验收记录：`docs/new-engine-semantic-polish/new-engine-semantic-polish-acceptance.md`
  - 设计文档与状态头：`docs/new-engine-semantic-polish/new-engine-semantic-polish.md`（`cycle: 1/3`、`risks: 4/5`、`progress: 6, 3`）
  - 检查点提交：`1e10bf0ed5db01b3fad2067c0af8c5e65d062601`
  - 工作者与独立复验参考目录：`docs/new-engine-semantic-polish/evidence/cycle-1/`（临时干净克隆 `/tmp/axiom-accept-c1-642` 验毕已清理）
- **本轮用量**：无（外部付费 `0`）。
- **活动墙钟**：`6m 15s`（`2026-12-31T06:52:01Z`–`2026-12-31T06:58:16Z`）。
- **下一步**：`M-01-S2：按 D-03/D-04/D-06 闭合 F-03、F-04、F-06 与 m02_s3 随机差分扩展（含 59bfd281 red-first 证据、M-01 全套 5 包三目标/双目标与静态架构门禁，完成后标 M-01 待审）`。

---

## c2 · 主 agent（派发 `M-01-S2` 工作者）

- **模型与强度**：主 agent · `Gemini Neon (XHigh)` → 派发工作者 · `Gemini Neon (High)`
- **结论**：核对第 `1` 圈验收结论为 **`接受`**（`cycle: 1/3`，进度量 `6 -> 3`，`R-03`/`R-04` 已退休，`M-01` 保持 `开放`），状态头与 `acceptance.md`「下一步要达成的结果」完全一致（均指向 `M-01-S2`）；追加派发事实交底并派发新起 `M-01-S2` 工作者（完成后标 `M-01` `待审`）。
- **派发事实交底要点**：
  - `F-03` & `F-04` 引擎侧：`src/engine/set_pushdown.mbt:2181-2205`（`partition_layer_mode_c_and_mode_d` 按 `refusable_ent_count >= 2` 统一降级涉拒绝 `cand_c` 实体，保持单实体与无拒绝竞争的常规批量 Mode C `Birth` 零退化）、`src/engine/set_pushdown.mbt:2631`（`flat_plan_has_kp_delete_risk`）、`src/engine/dispatch.mbt:5018-5055, 5415-5495, 5705`；按 `N-02` 穷尽匹配 `TransitionStmt` 全部变体（`Skip | Refuse | Patch | Delete | Branch | KeyOrBornBranch`，禁通配符 `_ =>`）；`src/engine/fold.mbt:1600-1645`（`unordered_dup_born_pairs` 仅在 `s0.get_row(da.target_ent, ia.target_pk) is None` 时成对收集，且 `:1639` 改用显式 `decl_ordinal` -> `decl_name.lexical_compare` -> `payload_index`）。
  - `F-04` & `F-06` 裁判侧：`src/engine/m02_s2_oracle_ref_test.mbt:4217, 4443`（`MatchBorn` 已存在 PK 与同层重复出生均并入 `layer_refusal` 按 `RefusalKey` 延迟仲裁，不再直接 `raise`）；`:5279-5345`（同步 `src/plan/query_plan.mbt:1287-1315, 2010-2100` `find_filter_bound_param_for_col` 的 `OnlyBy` 别名参数绑定解析）；`:5445, 5486`（`RelExists`/`RelCountCmp` 内部 `predicate` 求值上下文 `pctx` 使用空 `onlyby_param_map` + `strict_onlyby_map=true`，对齐 `sql_compiler/query_sql.mbt:3014`）。
  - **`escape-proof.sh` `*_test.mbt` 覆盖机制提醒（关键顺序线索）**：`scripts/escape-proof.sh` 会将工作区目标包的全部 `*_test.mbt` 覆盖到 `<pre-fix-ref>` 编译运行；因 `m02_s2_oracle_ref_test.mbt` 本身属于 `*_test.mbt`，**必须先写入 `PROBE_4A`、`PROBE_4B1`、`PROBE_4B2`、`PROBE_3` 回归测试，在改动 `m02_s2_oracle_ref_test.mbt` 与 `set_pushdown.mbt`/`fold.mbt` 之前就先于 `59bfd281` 上执行 `bash scripts/escape-proof.sh` 留存 4 项 `ESCAPE-PROOF: red [test-failure]` 原始日志入 `evidence/cycle-2/`**，之后再落生产代码与裁判修复并留存 `HEAD` `ESCAPE-PROOF: green`（注意修复后 `PROBE_4A`、`PROBE_4B2` 及 `fold.mbt:1639` 词典序在 `59bfd281` 上仍可通过 `escape-proof.sh` 独立复现引擎侧 `red [test-failure]`）。
- **证据位置**：`docs/new-engine-semantic-polish/new-engine-semantic-polish-acceptance.md`、`docs/new-engine-semantic-polish/new-engine-semantic-polish-review.md`
- **本轮用量**：无（外部付费 `0`）。
- **活动墙钟**：`<1m`（`2026-12-31T06:59:30Z`）。
- **下一步**：等待 `M-01-S2` 工作者完成实现、全套 5 包门禁、标 `M-01` `待审` 并提交检查点。

---

## c2 · 主 agent（双工答疑与局部决定 `D-03` 演进）

- **模型与强度**：主 agent · `Gemini Neon (XHigh)`
- **工作者问题**：`M-01-S2` 实测 `src/engine/m02_s21_ivm_scalar_extremum_test.mbt:533-545`（`def_ctp_1`：`def_child` + `def_parent` 同层双 `MatchBorn`、全层无显式 `Refuse`/`on_zero_match_refuse`）因初版 `D-03` `refusable_ent_count >= 2` 被降级至 Mode D 触发 `EXPLAIN Seq Scan detected on [def_ctp_1]`，命中风险 `R-05` 预设分支，请求将 `D-03` 收窄为 `(a) explicit_refuse_ent_count >= 1 && refusable_ent_count >= 2` 或 `(b) explicit_refuse_ent_count == 0 && pure_born_ent_count >= 2 && 沿 ent_list (G_tbl 序) 存在 max_born_key(E_i) >= min_born_key(E_j) 反序对`。
- **源码核查与冻结项判定**：
  - 核查 `src/engine/set_pushdown.mbt:2085-2155`：`ent_list` 按严格 `G_tbl.entity_lock_order`（实体名 `lexical_compare` 破平）排序，后续全部分段均按 `ent_list` 升序执行。
  - 核查 `src/engine/m02_s21_ivm_scalar_extremum_test.mbt:505-565`：`def_ctp_1` 中 `act_children` (`def_child`, `(0, "act_children")`) 严格早于 `act_parent` (`def_parent`, `(0, "act_parent")`)；当 `explicit_refuse_ent_count == 0` 且对全部 `i < j` 满足 `max_born_key(E_i) < min_born_key(E_j)` 时，早段 PG `23505` 对应的 `RefusalKey` 数学上严格小于一切后续段，保持 Mode C 100% 语义等价且保 `O(1)` SQL / `0 Seq Scan`。
  - 冻结项核对（固定约束 6）：不改动核心目标、价值判断、验收契约、编号要求范围（完全落实 `REQ-04` 常规批量 Mode C `Birth` 零退化与 `R-05` 预设分支）、已退休风险、里程碑划分或估算 `C`，属合法同里程碑局部决定演进。
- **主 agent 拍板与回答**：批准按 `(a)+(b)` 更新设计文档 `D-03`（强调 `(b)` 须覆盖 `ent_list` 中所有 `pure_born` 实体含 `cand_c` 与 `mode_d_ent`，并补充一条跨表 `pure_born` 声明序反序回归测试证明 `(b)` 生效），即时答复 `M-01-S2` 工作者继续执行。
- **本轮用量**：无（外部付费 `0`）。
- **活动墙钟**：`1m`（`2026-12-31T07:25:30Z`）。
- **下一步**：等待 `M-01-S2` 工作者按修订后 `D-03` 完成实现、全套 5 包门禁、标 `M-01` `待审` 并提交检查点。

---

## c2 · 工作者（`M-01-S2`：`F-03`、`F-04`、`F-06` 与 `m02_s3` 随机差分扩展）

- **模型与强度**：工作者 · `Gemini Neon (High)`（High）
- **结论**：完成 `M-01-S2` 全部实现（按修订后 `D-03`、`D-04`、`D-06` 及评审提示 `N-02` 闭合 `F-03`、`F-04`、`F-06` 并扩展 `m02_s3` 随机差分覆盖全部新增边界），先于修复落地前在 `59bfd281` 上留存 6/6 `ESCAPE-PROOF: red [test-failure]` 日志，提交检查点 `63053493`，验证 `HEAD` 双目标 `ESCAPE-PROOF: green`（`native` `6/6`、`js` `6/6`）、修复后 `59bfd281` 引擎侧 3/3 独立可复现 `red [test-failure]` 及 `M-01` 全套受影响 5 包三目标/双目标（`wasm-gc` `194/194`、`native` `469/469`、`js` `469/469`，含 `m02_s3` `100` 种子 `2971` 步与 `m02_s21` `0 Seq Scan`）与静态架构门禁全绿；将设计文档中 `M-01` 标为 `待审`，并提交「工作者提案」交 `c2` 独立验收者判定。
- **对上一轮预期的逐条核对**：由下一位独立验收者核对。
- **本轮写下的预期与预计投入**：由独立验收者写下下一圈预期；工作者提案下一步为 `M-02-S1`。
- **偏离说明**：无（运行中命中 `R-05` 预设分支后即时向主 agent 请示并获批更新局部决定 `D-03` 为 `(a)+(b)`，严格落地执行并补充跨表反序/单调 `pure_born` 正反对照）。
- **证据位置**：
  - 检查点提交：`63053493ef44754976bd012f55796c5ee366933f`
  - 工作者提案：`docs/new-engine-semantic-polish/new-engine-semantic-polish-acceptance.md`
  - `red-first`、`green` 与全套门禁日志：`docs/new-engine-semantic-polish/evidence/cycle-2/{red_f03_probe_4a,red_f04_probe_4b1,red_f04_probe_4b2,red_f04_fold_lex,red_f04_wb_fold_lex,red_f06_probe_3,green_head_escape_proofs,post_fix_59bfd281_engine_reds,gate_m01_s2}.log`
- **本轮用量**：无（外部付费 `0`）。
- **活动墙钟**：`32m`（`2026-12-31T06:59:05Z`–`2026-12-31T07:31:05Z`）。
- **下一步**：交由 `c2` 独立验收者核验检查点 `63053493` 与 `M-01` 全部验收命令及契约。

---

## c2 · 主 agent（派发第 2 圈独立验收者）

- **模型与强度**：主 agent · `Gemini Neon (XHigh)` → 派发验收者 · `Gemini Neon (High)`
- **结论**：核实 `M-01-S2` 工作者已留下检查点提交 `63053493`（6 个 `src/engine/` 文件显式提交，工作树保留路径零污染）、将设计文档 `M-01` 标为 `待审` 并写完「工作者提案」，按流程派发新起独立验收者执行第 `2` 圈（`c=2`）干净隔离克隆全套 `M-01` 验收（含核对 `diff approved-d0` 中 `D-03` 局部演进未越过冻结项）。
- **证据位置**：`63053493`、`docs/new-engine-semantic-polish/new-engine-semantic-polish-acceptance.md`、`docs/new-engine-semantic-polish/evidence/cycle-2/`
- **本轮用量**：无（外部付费 `0`）。
- **活动墙钟**：`<1m`（`2026-12-31T07:32:30Z`）。
- **下一步**：等待第 `2` 圈独立验收者裁定。


---

## c2 · 验收者（独立验收 `M-01-S2` 检查点 `63053493` 与 `M-01` 里程碑收口）

- **模型与强度**：验收者 · `Gemini Neon (High)`（High）
- **结论**：**`接受`**（检查点 `63053493ef44754976bd012f55796c5ee366933f` 干净隔离克隆独立复验、`diff approved-d0` 冻结项核对与 C 类 100% 全查全部通过；进度量 `未闭环核心边界项(down)` 由 `3` 降至 `0`；里程碑 `M-01` 由 `待审` 推进为 **`已完成`**，`milestones: 1/2`；`current-milestone` 切换至 `M-02` 并换量为 `M02-未闭环终验交付项(down): 6`，`cycle: 2/3`，推进 `next-step` 至 `M-02-S1`）。
- **对上一轮预期的逐条核对**（核对 `c=1` 验收者预期）：
  1. 「`F-03`、`F-04`、`F-06`（`PROBE_4A`、`PROBE_4B1`、`PROBE_4B2`、`PROBE_3`）在 `59bfd281` 上产出具名 `ESCAPE-PROOF: red [test-failure]` 证据，修复后连同扩展后的 `m02_s3` 随机差分及受影响 5 包全套三目标/双目标门禁与静态架构门禁在干净克隆上全部通过（`0 failed`、`0 #skip`），进度量 `未闭环核心边界项(down)` 由 `3` 降至 `0`，里程碑 `M-01` 达成 `已完成`」→ **命中**（干净隔离克隆 `/tmp/axiom-accept-c2-33335` @ `63053493` 独立复验：`59bfd281` `red [test-failure]` 6/6 全部独立复现、`HEAD` `escape-proof.sh` `native` 6/6 + `js` 6/6 `green`、`wasm-gc` 194/194、`must-not-compile.sh` 27/27 + 4 内部包封锁、`every-bound-is-needed.py` `frozen_v2=21/21` + `sql_plan_op_bijection=active(OK)`、受影响 5 包 `native` 469/469 + `js` 469/469、`0 #skip`、`m02_s3` 100 种子 2971 步 4 项新增计数全 `> 0`）。
  2. 「常规无跨表拒绝竞争的 Mode C 集合下推及 `m05_s51_sql_plan_op_o1_explain_test.mbt` / `v2_comparison_test` 的 `O(1)` SQL 条数契约零退化」→ **命中**（`m02_s21` `0 Seq Scan`、`m05_s51`、`v2_comparison_test` 全绿；`PROBE_4A` 单实体 `on_zero_match_refuse`、`PROBE_4B2` Case 5 单可拒绝实体 `MatchBorn`+普通 `Update`、Case 7 跨表单调 `pure_born` 均实测保留 Mode C 集合 SQL 下推）。
  3. 「4 个新内核包 `.mbti`、`scripts/`、21 个冻结 `v2` 包与 5 处工作树保留路径零改动」→ **命中**（`moon info && git diff --exit-code` 零差异、`every-bound-is-needed.py` `frozen_v2=21/21 zero-diff+zero-untracked`、主工作树 `git status -s` 仅保留原 5 处路径及 `docs/new-engine-semantic-polish/`）。
  4. 投入预期：「工作者 ~`22m`（`18–28m`），独立验收 ~`7m`（`5–9m`），外部付费 API 费用 `0`」→ **部分命中**（工作者实测 `32m`，超出 `18–28m` 约 `4m`，系命中风险 `R-05` 预设分支对 `m02_s21` `def_ctp_1` 发起双工答疑、细化 `D-03` `(a)+(b)` 并补写跨表反序/单调 `pure_born` 正反对照所致；独立验收实测 `7m 15s` 落在 `5–9m` 内；外部付费 `0`）。
- **本轮写下的预期与预计投入**（下一圈 `c=3`，`M-02-S1` 终验）：
  1. 4 篇 `docs/escaped-defects/2026-12-31-*.md` 条目全部通过 B 类元数据闭表 + `git cat-file -e` 核验与 C 类 100% 逐行/逐计数对照 `git show`/`rg`/`evidence/` 零误差复核。
  2. 在最终提交的独立干净隔离克隆上，完整 `bash scripts/ci.sh`（0..6 全阶段 exit `0`、`0 #skip`、`frozen_v2=21/21`、`sql_plan_op_bijection=active(OK)`）+ `AXIOM_DIFF_SEEDS=500`（`native` + `js`）+ `AXIOM_DIFF_SEED_START=30001 AXIOM_DIFF_SEEDS=60`（`native` + `js`）全部零失败，退休风险 `R-05`（`risks: 5/5`），进度量 `M02-未闭环终验交付项(down)` 由 `6` 降至 `0`，任务达成 **`已完成`**。
  3. 4 个新内核包 `.mbti`、`scripts/`、21 个冻结 `v2` 包与 5 处工作树保留路径全程零改动。
  4. 预计投入：工作者 ~`38m`（`30–45m`），独立验收 ~`34m`（`28–40m`），外部付费 API 费用 `0`。
- **偏离说明**：无（`diff approved-d0` 仅含 `c=1` 验收头更新及经主 agent 核准的 `D-03` `(a)+(b)` 局部演进，未触及任何冻结项；按「探索边界」在 `acceptance.md` 记录一条不掩盖当前树成员的非阻塞备注：`RefOracleDb::dispatch_in_tx:4576` 在同层同一新 `pk` 同时出现 `>=2` `MatchBorn` 与早 `Refuse` `MatchKeyOrBorn` 时会先 `continue`，当前树零成员命中，不阻断本圈；因 `M-01` 完成切换至 `M-02`，按设计文档第 6 节将进度量换量为 `M02-未闭环终验交付项(down): 6`）。
- **同类缺陷检索行**：本圈无新增、复发或关闭的实现缺陷卡片。
- **证据位置**：
  - 验收记录：`docs/new-engine-semantic-polish/new-engine-semantic-polish-acceptance.md`
  - 设计文档与状态头：`docs/new-engine-semantic-polish/new-engine-semantic-polish.md`（`cycle: 2/3`、`current-milestone: M-02`、`milestones: 1/2`、`risks: 4/5`、`progress: M02-未闭环终验交付项(down): 6, 3, 0 || 6`）
  - 检查点提交：`63053493ef44754976bd012f55796c5ee366933f`
  - 工作者证据目录：`docs/new-engine-semantic-polish/evidence/cycle-2/`（临时干净克隆 `/tmp/axiom-accept-c2-33335` 验毕已清理 `CLEANUP_OK`）
- **本轮用量**：无（外部付费 `0`）。
- **活动墙钟**：`7m 15s`（`2026-12-31T07:32:14Z`–`2026-12-31T07:39:29Z`）。
- **下一步**：`M-02-S1：按 D-08 交付 4 篇 docs/escaped-defects/2026-12-31-*.md 合规台账（闭表合法、fix-commit 可解析、行号计数与 git show/rg 原始输出 100% 一致），并在最终提交的干净隔离克隆上执行完整 bash scripts/ci.sh + AXIOM_DIFF_SEEDS=500 + AXIOM_DIFF_SEED_START=30001 AXIOM_DIFF_SEEDS=60（native + js）终验，完成后标 M-02 待审`。

---

## c3 · 主 agent（派发 `M-02-S1` 工作者）

- **模型与强度**：主 agent · `Gemini Neon (XHigh)` → 派发工作者 · `Gemini Neon (High)`
- **结论**：核对第 `2` 圈独立验收结论为 **`接受`**（`cycle: 2/3`，`M-01` 达成 **`已完成`**，`milestones: 1/2`，进度量已换量为 `M02-未闭环终验交付项(down): 6`，`next-step` 指向 `M-02-S1`），状态头与 `acceptance.md` 完全一致；追加已核实的提交 SHA、既有 `mechanism` 计数与核对线索并派发新起 `M-02-S1` 工作者（完成后标 `M-02` `待审`）。
- **派发事实交底要点**：
  - 修复提交完整 SHA（`git log --stat 59bfd281..HEAD`）：
    - `M-01-S1`（`F-01`/`F-02`/`F-05`）：`1e10bf0ed5db01b3fad2067c0af8c5e65d062601`（10 文件）
    - `M-01-S2`（`F-03`/`F-04`/`F-06`/`m02_s3`）：`63053493ef44754976bd012f55796c5ee366933f`（6 文件）
  - 新增本批 4 篇台账前的 `grep -l 'mechanism: <m>' docs/escaped-defects/*.md` 既有计数实测：`admission-policy = 44`、`sql-pushdown = 5`、`event-folding = 5`、`compile-validation = 20`。
  - 台账格式参考模板：`docs/escaped-defects/2026-12-31-issue-78-policy-expr-plan2a-3vl-fail-closed.md` 与 `docs/escaped-defects/2026-12-31-issue-78-mode-d-fold-sort-key-and-refusal-key-order.md`（均须严格对照 `.agents/skills/escaped-defect/SKILL.md` 第 5 节卡片字段与 `docs/escaped-defects/README.md` 封闭词表）。
  - 防文档计数/行号误差硬核查：正文引用的**每一处修复前行号（`59bfd281`）与修复后行号（`1e10bf0e`/`63053493`）、单文件命中计数、测试函数全名与 `escape-proof.sh` 输出**，均须在提交前直接通过 `git show <sha>:<path> | nl -ba`、`rg` 及 `evidence/cycle-{1,2}/` 原始日志逐条核实零误差；同时核实「逃逸证明」中最近既有测试在 `59bfd281` 独立检出上的真实 green 运行日志（可复用 `evidence/d0/e2_e3_test_slices.log` 或于 `evidence/cycle-3/` 补齐缺失的最近既有测试基线运行日志）。
  - 干净隔离克隆终验：显式路径提交 4 篇台账后，在 `/tmp` 新建针对最终 `HEAD` 的干净隔离克隆执行完整 `bash scripts/ci.sh` + `AXIOM_DIFF_SEEDS=500`（`native` + `js`）+ `AXIOM_DIFF_SEED_START=30001 AXIOM_DIFF_SEEDS=60`（`native` + `js`），日志落盘至 `docs/new-engine-semantic-polish/evidence/cycle-3/`，验毕彻底清理临时克隆并确认主工作树 5 处保留路径原样不动。
- **证据位置**：`docs/new-engine-semantic-polish/new-engine-semantic-polish-acceptance.md`、`docs/new-engine-semantic-polish/evidence/cycle-1/`、`docs/new-engine-semantic-polish/evidence/cycle-2/`
- **本轮用量**：无（外部付费 `0`）。
- **活动墙钟**：`<1m`（`2026-12-31T07:41:00Z`）。
- **下一步**：等待 `M-02-S1` 工作者完成 4 篇台账提交、干净隔离克隆全仓双目标终验、标 `M-02` `待审` 并交验收者终验。

---

## c3 · 工作者（`M-02-S1`：4 篇台账闭环与干净隔离克隆全仓双目标终验）

- **模型与强度**：工作者 · `Gemini Neon (High)`（High）
- **结论**：完成 4 篇 `docs/escaped-defects/2026-12-31-*.md` 合规台账撰写与逐行/逐计数对照 `git show`/`rg`/`evidence/` 核验并显式路径提交检查点 `f3abd691241483ac4e3dbff3ccf203ab6b7c0874`，在 `/tmp` 干净隔离克隆上跑通完整 `bash scripts/ci.sh`（0..6 全阶段 exit `0`、`wasm-gc` 407/407、`native` 2759/2759、`js` 2724/2724、`0 #skip`、`frozen_v2=21/21`、`sql_plan_op_bijection=active(OK)`）与 `500 + 60` 样本外双目标随机差分（4 组全绿、4 项新增维度命中均 `> 0`）并彻底清理临时克隆，将设计文档中 `M-02` 标为 `待审` 并提交「工作者提案」交 `c3` 独立验收者终验。
- **对上一轮预期的逐条核对**：由下一位独立验收者核对。
- **本轮写下的预期与预计投入**：由独立验收者完成最终裁定。
- **偏离说明**：无（额外在 `59bfd281` 独立检出上实测全部最近既有测试留痕于 `evidence/cycle-3/escape_proof_nearest_59bfd281.log`，并按单缺陷精确过滤器复核 `HEAD` 全目标 `escape-proof.sh` 留痕于 `evidence/cycle-3/green_head_per_defect.log`）。
- **证据位置**：
  - 检查点提交：`f3abd691241483ac4e3dbff3ccf203ab6b7c0874`
  - 4 篇台账：`docs/escaped-defects/2026-12-31-issue-78-{is-live-entity-empty-states-fail-open,visible-or-unconditional-allow-08p01,multi-segment-mode-c-and-matchborn-refusal-order,heterogeneous-order-spec-non-transitive-compare}.md`
  - 工作者提案：`docs/new-engine-semantic-polish/new-engine-semantic-polish-acceptance.md`
  - `cycle-3` 原始证据：`docs/new-engine-semantic-polish/evidence/cycle-3/{escape_proof_nearest_59bfd281,green_head_per_defect,ledger_b_check,clean_clone_ci,clean_clone_diff_500_60}.log`
- **本轮用量**：无（外部付费 `0`）。
- **活动墙钟**：`35m`（`2026-12-31T07:40:34Z`–`2026-12-31T08:16:00Z`）。
- **下一步**：交由 `c3` 独立验收者对 `f3abd691241483ac4e3dbff3ccf203ab6b7c0874` 与 `M-02` 执行独立终验。

---

## c3 · 主 agent（派发第 3 圈独立终验验收者）

- **模型与强度**：主 agent · `Gemini Neon (XHigh)` → 派发验收者 · `Gemini Neon (High)`
- **结论**：核实 `M-02-S1` 工作者已留下检查点提交 `f3abd691`（4 篇台账显式提交、`src/`/`scripts/`/`README.mbt.md` 与 5 处保留路径零改动）、将设计文档 `M-02` 标为 `待审` 并写完「工作者提案」，按流程派发新起独立验收者执行第 `3` 圈（`c=3`）独立干净隔离克隆完整终验（含 4 篇台账 B+C 类 100% 全查、完整 `bash scripts/ci.sh` 与 `500+60` 双目标随机差分复验）。
- **证据位置**：`f3abd691`、`docs/new-engine-semantic-polish/new-engine-semantic-polish-acceptance.md`、`docs/new-engine-semantic-polish/evidence/cycle-3/`
- **本轮用量**：无（外部付费 `0`）。
- **活动墙钟**：`<1m`（`2026-12-31T08:17:00Z`）。
- **下一步**：等待第 `3` 圈独立验收者最终裁定。

---

## c3 · 验收者（独立终验 `M-02-S1` 检查点 `f3abd691` 与全任务收口）

- **模型与强度**：验收者 · `Gemini Neon (High)`（High）
- **结论**：**`已完成`**（最终检查点 `f3abd691241483ac4e3dbff3ccf203ab6b7c0874` 独立干净隔离克隆全仓双目标终验、`diff approved-d0` 冻结项核对及 4 篇台账 B+C 类 100% 全查全部零误差通过；进度量 `M02-未闭环终验交付项(down)` 由 `6` 降至 `0`；退休风险 `R-05`，`risks: 5/5`；里程碑 `M-02` 由 `待审` 推进为 **`已完成`**，`milestones: 2/2`；`cycle: 3/3`；`status: 已完成`）。
- **对上一轮预期的逐条核对**（核对 `c=2` 验收者预期）：
  1. 「4 篇 `docs/escaped-defects/2026-12-31-*.md` 条目全部通过 B 类元数据闭表 + `git cat-file -e` 核验与 C 类 100% 逐行/逐计数对照 `git show`/`rg`/`evidence/` 零误差复核」→ **命中**（4/4 元数据闭表合法、`fix-commit` 全部 `git cat-file -e` 可解析、13 项 `full` 卡片字段齐全、零 `/tmp` 引用；同机制既有计数 `admission-policy=44`、`sql-pushdown=5`、`event-folding=5`、`compile-validation=20` 与 `59bfd281` 原始文件集 100% 一致；全部修复前后源码行号、10/10 最近既有测试名、回归测试组数与 `evidence/cycle-{1,2,3}/` 失败/通过输出 100% 精确一致）。
  2. 「在最终提交的独立干净隔离克隆上，完整 `bash scripts/ci.sh`（0..6 全阶段 exit `0`、`0 #skip`、`frozen_v2=21/21`、`sql_plan_op_bijection=active(OK)`）+ `AXIOM_DIFF_SEEDS=500`（`native` + `js`）+ `AXIOM_DIFF_SEED_START=30001 AXIOM_DIFF_SEEDS=60`（`native` + `js`）全部零失败，退休风险 `R-05`（`risks: 5/5`），进度量 `M02-未闭环终验交付项(down)` 由 `6` 降至 `0`，任务达成 `已完成`」→ **命中**（独立干净克隆 `/tmp/axiom-accept-c3-65931` @ `f3abd691` 耗时 `28m 58s` 全绿：`wasm-gc` `407/407`、`must-not-compile.sh` 27/27 + 4 内部包封锁、`every-bound-is-needed.py` `frozen_v2=21/21 zero-diff+zero-untracked` + `sql_plan_op_bijection=active(OK)`、`native` `2759/2759`、`js` `2724/2724`、`0 #skip`；`500` 种子 `native`/`js` 均 `2/2` `14838` 步，`30001+60` 样本外 `native`/`js` 均 `2/2` `1765` 步，4 项新增维度命中均 `> 0`；验毕已彻底清理 `CLEANUP_OK`）。
  3. 「4 个新内核包 `.mbti`、`scripts/`、21 个冻结 `v2` 包与 5 处工作树保留路径全程零改动」→ **命中**（`git diff --stat 59bfd281..HEAD -- src/{ontology,plan,sql_compiler,engine}/pkg.generated.mbti scripts/ README.mbt.md` 为空，`every-bound-is-needed.py` `frozen_v2=21/21 zero-diff+zero-untracked`，主工作树 `git status -s` 仅含原有 5 处保留路径与 `docs/new-engine-semantic-polish/`）。
  4. 投入预期：「工作者 ~`38m`（`30–45m`），独立验收 ~`34m`（`28–40m`），外部付费 API 费用 `0`」→ **命中**（实测工作者 `35m`、独立验收 `30m`，均落在预计区间内；外部付费 `0`）。
- **本轮写下的预期与预计投入**：无（任务已达成终态 **`已完成`**）。
- **偏离说明**：无（`diff approved-d0` 未越过任何冻结项；全部 3 份验收契约与 `REQ-01..REQ-09` 终验 100% 达标）。
- **同类缺陷检索行**：本圈无新增、复发或关闭的实现缺陷卡片（4 篇基线逃逸缺陷台账均已于 `f3abd691` 闭环落地：`docs/escaped-defects/2026-12-31-issue-78-{is-live-entity-empty-states-fail-open,visible-or-unconditional-allow-08p01,multi-segment-mode-c-and-matchborn-refusal-order,heterogeneous-order-spec-non-transitive-compare}.md`）。
- **证据位置**：
  - 验收记录：`docs/new-engine-semantic-polish/new-engine-semantic-polish-acceptance.md`
  - 设计文档与终态状态头：`docs/new-engine-semantic-polish/new-engine-semantic-polish.md`（`status: 已完成`、`cycle: 3/3`、`milestones: 2/2`、`risks: 5/5`、`progress: M02-未闭环终验交付项(down): 6, 3, 0 || 6, 0`）
  - 最终提交：`f3abd691241483ac4e3dbff3ccf203ab6b7c0874`（连同代码提交 `1e10bf0ed5db01b3fad2067c0af8c5e65d062601`、`63053493ef44754976bd012f55796c5ee366933f`）
  - 4 篇台账：`docs/escaped-defects/2026-12-31-issue-78-{is-live-entity-empty-states-fail-open,visible-or-unconditional-allow-08p01,multi-segment-mode-c-and-matchborn-refusal-order,heterogeneous-order-spec-non-transitive-compare}.md`
  - 工作者证据目录：`docs/new-engine-semantic-polish/evidence/cycle-3/`（独立验收干净克隆 `/tmp/axiom-accept-c3-65931` 及临时日志验毕已彻底清理 `CLEANUP_OK`）
- **本轮用量**：无（外部付费 `0`）。
- **活动墙钟**：`30m`（`2026-12-31T08:17:13Z`–`2026-12-31T08:47:15Z`）。
- **下一步**：无（交回主 agent 补充任务终止总结并向用户报告）。

---

## 任务终止总结（主 agent）

- **终止状态与原因**：**`已完成`**——全部 2 个里程碑（`M-01`、`M-02`）达 `已完成`，全部 5 条风险（`R-01..R-05`）已退休，全部 3 份验收契约与 `REQ-01..REQ-09` 在最终提交 `f3abd691241483ac4e3dbff3ccf203ab6b7c0874` 的独立干净隔离克隆上 100% 通过（0 阻塞、0 失败、0 跳过、0 越界）。
- **立项轮数、圈数与里程碑最终状态**：
  - 立项轮数：`design-round: 0/3`（`d0` 首次立项独立评审即 `通过`）；
  - 实现与验收总圈数：`cycle: 3/3`（精确命中立项估算 `C = 3`，零退回、零返工）；
  - 里程碑最终状态：`M-01` = **`已完成`**（`c=2`），`M-02` = **`已完成`**（`c=3`），合计 `milestones: 2/2`。
- **预期核对命中情况**：全流程共 14 条可核对预期——**13 条完全命中、1 条部分命中、0 条未命中**（其中全部 10 条成果与门禁类预期 10/10 命中；仅 `c=2` 投入预期因触发 `R-05` 分支双工答疑细化 `D-03` 使工作者墙钟实测 `32m` 超出 `18–28m` 区间 `4m`，同圈验收墙钟命中）。
- **评审账本统计**：`blocking` = `0`，`note` = `3`（`N-01`、`N-02`、`N-03`，均已在 `M-01-S1`/`M-01-S2` 全量落实），`rebutted` = `0`，`out-of-scope` = `0`，转为风险 = `0`。
- **再入次数与原因**：`reentries: 0`（无再设计、无运行期复评）。
- **实现缺陷、验证缺口与基线逃逸缺陷闭环**：
  - 本任务实现期新引入的实现缺陷 = `0`，验证缺口 = `0`（3/3 圈首验即过）。
  - 本任务根因闭合的 6 项基线边界漏项（`F-01..F-06`）已形成 4 篇 `full` 级台账提交（`f3abd691`，全员通过 B+C 类 100% 全查）：
    - `admission-policy · plan, sql_compiler`（`F-01`，`1e10bf0e`）：`validate_is_live_in_policy_expr` 静态配对拒绝 + `compile_is_live_exists_sql` `" AND FALSE"` 纵深防御（B1 缺维度）。
    - `sql-pushdown · sql_compiler`（`F-02`，`1e10bf0e`）：`VisibleOr` 槽位分配与 `build_visible_or_conds`/`forced_false` 1-to-1 同构精确对齐（B1 缺维度）。
    - `event-folding · engine`（`F-03`/`F-04` 及裁判 `F-06`，`63053493`）：`partition_layer_mode_c_and_mode_d` 按 `(a)+(b)` 跨表拒绝精确降级、`fold.mbt` `s0` 已存在守卫与显式 `lexical_compare`、`RefOracleDb` `MatchBorn` 延迟仲裁与 `OnlyBy` 别名 + `RelFilter` 上下文同步、扩展 `m02_s3` 4 维随机差分（A5 判定器缺口 + B1 缺维度）。
    - `compile-validation · plan, engine`（`F-05`，`1e10bf0e`）：`compile.mbt` `OrderSpec` 可排序标量族与同 `target_ent` 同族校验 + `sql_value_compare_semantic` / `ref_priority_values_compare` 固定 `type_rank` 严格全序纵深防御（B1 缺维度 + A5 裁判崩溃）。
- **进度量完整序列**：`未闭环核心边界项(down): 6, 3, 0 || M02-未闭环终验交付项(down): 6, 0`（记于状态头：`M02-未闭环终验交付项(down): 6, 3, 0 || 6, 0`）。
- **主干既有缺陷及登记**：主干 `59bfd281` 遗留的 6 项终审探针边界漏项已全部在范围内根因闭环并登记 4 篇 `status: closed` 台账；`c=1`/`c=2` 探索边界记录的两条未掩盖当前树成员的非阻塞备注（`alloc_expr_slots` 短路分支内直接参数、`RefOracleDb:4576` 同新 `pk` 叠合 `>=2 MatchBorn` 与早 `Refuse MatchKeyOrBorn`）已留存验收记录备查，无主干阻塞遗留。
- **对编号要求的全部取舍、理由与证据位置**：`REQ-01..REQ-09` 100% 全额达标无任何要求削减；仅执行了三项 Task 明确授权或风险预设的局部实现决定：
  1. `D-01` / `D-05`（依 Task 降级分支 ①）：复用既有 `PlanError::CallerNamedSubjectLivenessForbidden` 与 `PlanError::CompileNeedsOrder`，保持 4 个新内核包 `.mbti` 零改动并保证 `escape-proof.sh` 直接产出 `red [test-failure]`（证据：`1e10bf0e`、`evidence/cycle-1/`）。
  2. `D-05`（依 Task 降级分支 ②）：将全仓唯一混用异构 `OrderSpec` 的既有回归测试 `src/engine/m02_s2_issue63_referee_regression_test.mbt` Case D 拆至独立测试实体 `i63_tgt_txt`，断言 100% 保留零弱化（证据：`1e10bf0e`、`evidence/d0/e4_ledger_and_schema_audit.log`）。
  3. `D-03`（依 `R-05` 预设分支，`c=2` 双工答疑核准）：跨表降级条件细化为 `(a) explicit_refuse_ent_count >= 1 && refusable_ent_count >= 2` 或 `(b) explicit_refuse_ent_count == 0 && pure_born_ent_count >= 2 && 沿 ent_list (G_tbl) 存在反序对`，数学保持 `RefusalKey` 全序等价并保 `m02_s21` `def_ctp_1` `0 Seq Scan`（证据：`63053493`、`acceptance.md` `c=2` 冻结项核验）。
- **交付提交清单（`59bfd281..f3abd691`，共 3 个显式路径提交）**：
  1. `1e10bf0ed5db01b3fad2067c0af8c5e65d062601` — `fix(plan,sql_compiler,engine): close F-01 IsLiveEntity pairing, F-02 VisibleOr exact slots, and F-05 OrderSpec homogeneity & total order (M-01-S1)`
  2. `63053493ef44754976bd012f55796c5ee366933f` — `fix(engine): close F-03/F-04 cross-segment refusal & MatchBorn arbitration, F-06 OnlyBy alias oracle, and extend m02_s3 diff (M-01-S2)`
  3. `f3abd691241483ac4e3dbff3ccf203ab6b7c0874` — `docs(escaped-defects): M-02-S1 record 4 full #78 semantic-polish entries (F-01..F-06) with escape and red-first proofs`
- **各角色用量合计与实测单位成本（供下一任务估算引用）**：
  - Token / 外部付费费用：执行环境不报告 token（记「无」）；外部付费 API 费用 = **`0`**（硬预算上限 `0`）。
  - **主 agent（`Gemini Neon (XHigh)`）**：合计约 **`10m`**（`d0` 立项与 `E1..E4` `5m` + 3 圈派发、1 次 `c=2` 双工答疑与终结总结 `5m`）。
  - **独立评审（`Gemini Neon (High)`，1 次立项评审，0 次运行期复评）**：合计 **`4m 20s`**；**复评次数 / 总圈数 = `0 / 3 = 0.00`**。
  - **工作者（`Gemini Neon (High)`，3 步）**：合计 **`89m 30s`**（均值 **`29m 50s / 步`**）：
    - 2 个代码实现步：`22m 30s`（`M-01-S1`）、`32m 00s`（`M-01-S2`），均值 **`27m 15s / 步`**；
    - 1 个 4 篇台账 + 干净克隆 `ci.sh` + `500+60` 双目标终验步：`35m 00s`（`M-02-S1`）。
  - **验收者（`Gemini Neon (High)`，3 圈）**：合计 **`43m 30s`**（均值 **`14m 30s / 圈`**）：
    - 2 个中间里程碑受影响 5 包双目标验收圈：`6m 15s`（`c=1`）、`7m 15s`（`c=2`），均值 **`6m 45s / 圈`**；
    - 1 个干净克隆完整 `bash scripts/ci.sh` + `500+60` 双目标 + 4 篇台账 100% 全查终验圈：`30m 00s`（`c=3`）。
- **人工介入次数**：**`0` 次**（立项至终态全程无人值守闭环）。
- **对协议的改进建议（附证据）**：
  1. **提前在派发交底中标明测试替身/裁判文件被 `escape-proof.sh` 覆盖的顺序约束**：本轮在 `c=2` 派发 `M-01-S2` 时提前指明 `m02_s2_oracle_ref_test.mbt` 属于 `*_test.mbt`、须在修改裁判前先跑 `59bfd281` `escape-proof.sh` 留存红灯，避免了 `F-04`/`F-06` 裁判侧 `red-first` 证据失效或返工（证据：`retro.md` `c=2` 交底、`evidence/cycle-2/red_*.log`）。
  2. **把「台账逐行号/逐计数原始输出自查」前置写入工作者派发线索有效消除文档返工**：上轮 `M-03-S2` 曾因 2 篇文档计数/行号误差触发局部返工；本轮将 `git show <sha>:<path> | nl -ba` 与 `rg` 核对写入 `M-02-S1` 派发线索，使 4 篇 `full` 级台账在 `c=3` 100% 逐行全查中一次零误差通过，节省整轮局部返工（证据：`f3abd691`、`retro.md` `c=3` 验收核对）。
  3. **风险预设分支 + 主从双工即时拍板是守住零返工的关键**：`M-01-S2` 命中 `R-05` 预设分支（`def_ctp_1` `Seq Scan`）后无需停步或重开，通过 1 分钟双工答疑将 `D-03` 演进为 `(a)+(b)` 并在同一检查点闭环，经 `c=2`/`c=3` 独立核验零冻结项越界（证据：`retro.md` `c=2` 双工答疑、`63053493`）。
