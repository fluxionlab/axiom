# 设计评审账本

跨轮追加，不覆盖。类别：blocking（阻塞）、note（注意事项）、out-of-scope（范围外）。状态：open、closed、rebutted、note。

| id | 轮次 | 类别 | 攻击对象 | 后果或内容 | 状态 | 处置说明 |
|---|---|---|---|---|---|---|
| N-01 | d0 | note | D-02 | F-02 精确按列收集 VisibleOr 槽位须注意两点实现边界（不阻塞立项，属 R-03 覆盖）：(1) 不应沿用旧代码 !is_count_query 过滤，因 build_visible_or_conds 不区分 is_count_query（CountOnly(AllowAll)+带参 Allow(shows_cols)+COUNT(*) 含 VisibleOr 仍会发射槽位）；(2) query_sql.mbt:1444-1482 单条 VisibleOr 节点若任一引用列为 FALSE/None 会触发 forced_false 整体退化为 fallback，收集器应按节点镜像该短路避免多列混合 VisibleOr 残留 08P01 未消费槽位。 | note | |
| N-02 | d0 | note | D-03 | 实现 stmt_contains_refuse(d.body) 时须递归遍历 TransitionStmt 全部复合变体（Branch、KeyOrBornBranch、Seq 等），确保嵌套于分支内的 Refuse 不漏判为不可拒绝实体。 | note | |
| N-03 | d0 | note | D-05 | F-05 校验 ArgOrder(expr~) 分支族一致性时除 IfElse/Coalesce/Min/Max 外亦应涵盖 VisibleOr(col_expr, fallback)，且 TargetColOrder/CauseColOrder 须一致识别内置列 id(Text) 与 _version(Int64)。 | note | |

## d0 独立评审结论

- **评审结论**：**`通过`**（`design-round: 0/3`，零未反驳阻塞问题，3 条非阻塞注意事项 `N-01..N-03` 已记账）。
- **四项评审条件独立核验**：
  1. **无未反驳阻塞问题（概念 6）**：逐条查核 `D-01..D-08` 对应的原始源码与门禁事实——
     - `D-01`（`F-01`）：核实 `src/plan/privacy_flow.mbt:3668`（`let _ = live_states`）、`src/sql_compiler/query_sql.mbt:2054-2065`（空 `live_states` 省略过滤）及 `src/plan/pkg.generated.mbti:54` 既有 `PlanError::CallerNamedSubjectLivenessForbidden` 可直接复用零 `.mbti` 变动。
     - `D-02`（`F-02`）：核实 `src/sql_compiler/query_sql.mbt:2365-2413, 2653-2848, 3010-3265` 槽位与 `build_visible_or_conds` 的精确 1-to-1 同构关系；将 `is_count_query=true` 与 `forced_false`（`:1444-1482`）两处实现细节记为 `N-01`（不阻塞，属 `R-03` 覆盖范围）。
     - `D-03` / `D-04`（`F-03` / `F-04`）：核实 `src/engine/set_pushdown.mbt:2185, 2631, 5461`、`src/engine/dispatch.mbt:3183-3210, 3678, 5020, 5416-5485, 5705`（Mode A/B 已排除相关拒绝路径、多段 Mode D 均以 `defer_refusals=true` 执行并在段末统一按 `RefusalKey` 裁决）、`src/engine/fold.mbt:1268, 1600-1645` 及 `src/engine/m02_s2_oracle_ref_test.mbt:4217, 4443`；记录 `stmt_contains_refuse` 递归遍历提醒 `N-02`。
     - `D-05`（`F-05`）：核实 `src/ontology/transition.mbt:484`、`src/plan/compile.mbt:60-200, 2219`、`src/plan/pkg.generated.mbti:41` 既有 `PlanError::CompileNeedsOrder`、`src/engine/pg_arrays.mbt:621-642`（全仓仅 `fold.mbt:349`、`eval.mbt:1149, 1158`、`phase3_r2_c04_wbtest.mbt` 调用，升级为 `type_rank` 全序安全无副作用）以及 `src/engine/m02_s2_issue63_referee_regression_test.mbt:417-459` 实体解耦符合 Task 降级分支 ②；记录 `N-03`。
     - `D-06`（`F-06`）：核实 `src/plan/query_plan.mbt:2010-2100`、`src/sql_compiler/query_sql.mbt:3014, 3155, 3254` 与 `src/engine/m02_s2_oracle_ref_test.mbt:5279-5345, 5445, 5486`；`D-07`/`D-08` 2 里程碑 3 步划分及 4 篇 `full` 级台账 `mechanism`/`module` 词表均与 `docs/escaped-defects/README.md` 及 Task 要求一致。
     - 独立重跑静态架构门禁：`python3 scripts/every-bound-is-needed.py`（`frozen_v2=21/21`, `sql_plan_op_bijection=active(OK)`）与 `bash scripts/must-not-compile.sh`（`27 lines are refused as marked, and no other`）全部 exit `0`；核实 `HEAD = 59bfd281b526061363c2f0b38a30723fb554e196` 与 5 处保留路径原样不动。
  2. **验收契约完整且残余容忍与 Task 一致**：3 条核心目标各有完整验收契约，人口权威来源、信任基、未知即失败、资格化方式、C 类 100% 全查策略与吞吐估算齐全，残余容忍均为 `0`（与 Task「价值判断」一致）；`REQ-01..REQ-09` 全部写明确立方式。
  3. **真实切片运行与单位成本、估算与硬预算分离**：3 份契约均已在基线 `59bfd281` 上完成真实切片运行（`E1`–`E4`，中位样本量 `>= 5`），估算 `C = 3` 显式引用实测与上轮单位成本并写明假设与下一次核对点（`c=1`），硬预算（外部付费 API 费用上限 `0`，已用量 `0`）与估算分离。
  4. **风险清单与首个竖切里程碑**：立项期义务 `R-01`（33/33 `IsLiveEntity` 合法）与 `R-02`（零 `.mbti` 变动）已用源码/实验证据退休；开放风险 `R-03..R-05` 均有明确消除方式与触发分支；`M-01` 为真实端到端竖切片（退休 `R-03`、`R-04`）。
- **状态头与快照动作**：置 `status: 实现中`、`next-step: M-01-S1：按 D-01/D-02/D-05 闭合 F-01、F-02、F-05（含 59bfd281 red-first 证据与受影响包三目标/双目标及静态架构门禁）`，写入 `approved-d0` 快照，并在 `docs/new-engine-semantic-polish/new-engine-semantic-polish-acceptance.md` 写入 `M-01-S1` 的完成条件、预期与预计投入。
