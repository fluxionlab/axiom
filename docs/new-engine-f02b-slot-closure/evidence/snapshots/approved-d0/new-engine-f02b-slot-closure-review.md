# 设计评审账本

跨轮追加，不覆盖。类别：blocking（阻塞）、note（注意事项）、out-of-scope（范围外）。状态：open、closed、rebutted、note。

| id | 轮次 | 类别 | 攻击对象 | 后果或内容 | 状态 | 处置说明 |
|---|---|---|---|---|---|---|
| REV-d0-N01 | d0 | note | D-01/compile_entity_policies_sql_impl | 先经 effective_where_policies 过滤再编译时，须先基于原始 policies 计算 has_positive_policy 与 has_unconditional_allow，避免纯 CountOnly 实体在 is_count_query=false 下把 Some("FALSE") 误退化为 None。 | note | |
| REV-d0-N02 | d0 | note | D-03/RefOracleDb | src/engine/m02_s2_oracle_ref_test.mbt:5909-5939 当前未对重复 out_name 做 seen_out 去重，而 build_row_projection_clauses 会跳过重复 out_alias；M-01-S1 接入重复 out_alias 遮蔽的 PG 18+RefOracleDb 对账时须同步对齐测试裁判的 seen_out 去重。 | note | |
| REV-d0-N03 | d0 | note | M-01-S1/escape-proof.sh | scripts/escape-proof.sh 将工作区 *_test.mbt 覆盖到指定 git ref（如 HEAD）的独立 worktree 运行；M-01-S1 中验证修复后 escape-proof.sh HEAD 全绿须在显式路径提交代码修复检查点之后执行（提交前 HEAD 仍为 f3abd691）。 | note | |


## d0 · 首次立项评审结论

- **结论**：**`通过`**（`blocking: 0`，`note: 3`，`out-of-scope: 0`）。
- **四项评审条件逐条核验**：
  1. **无未反驳阻塞问题**：亲自核查 `src/sql_compiler/query_sql.mbt`（`QuerySlotAlloc`、`:634-1105` `build_branch_aware_join_witness_sql` 全分支与 `wa == wb` 折叠、`:1134-1900` `compile_query_expr_3vl_sql`、`:2087-2930` 策略编译、`:3226-4369` 5 种 `SqlPlanOp` 路径）、`src/sql_compiler/expr_sql.mbt`、`src/sql_compiler/pkg.generated.mbti`、`src/engine/m02_s2_oracle_ref_test.mbt`、`src/engine/m02_s3_random_diff_oracle_test.mbt` 与 `scripts/escape-proof.sh`。结构归纳确认 `D-01` 发射即分配（单源惰性槽位分配）能从根本上保证“分配 `$k` ⇔ `$k` 出现在最终 SQL 中”（含 `build_branch_aware_join_witness_sql` `wa == wb` 字符串折叠不产生孤立槽位），保持所有公开 `.mbti` 签名零变动且无 Perceus 引用环；`D-02..D-04` 与 Task 约束及 `docs/escaped-defects/README.md` 一致。仅发现 3 条非阻塞注意事项（`REV-d0-N01..N03`），均不构成阻塞。
  2. **验收契约齐全且覆盖全体阻塞性要求**：核心目标 1..3 与 `REQ-01..REQ-07` 全部对应到 `C-01..C-03`，字段齐全；残余容忍均为 `0`，与 Task 价值判断一致；A/B/C 类分工明确（C 类单篇台账 `1/1` 100% 全查）。
  3. **真实切片试运行与估算成立**：独立复跑确认 `python3 scripts/every-bound-is-needed.py`（`frozen_v2=21/21 zero-diff+zero-untracked`, `sql_plan_op_bijection=active(OK)`）与 `moon test --target wasm-gc ./src/sql_compiler`（`55/55` 通过）与 `evidence/d0/` 实测一致；`C-01..C-03` 均在真实切片上取得通过/失败/未知计数与单位成本（`C-01` 55 样本、`C-02` 5 种子样本、`C-03` 全人口 1 篇）；估算 `C = 2` 基于实测与历史任务均值并标明假设与核对点，硬预算（外部付费 `0`）与估算分离。
  4. **风险与竖切里程碑成立**：`R-01..R-03` 均具备明确消除方式与分支，且按返工检验均属于单里程碑 `M-01` 内局部可闭环风险（不涉及跨里程碑接口重做或不可逆操作）；首且唯一里程碑 `M-01` 为完整端到端竖切，通过 `M-01-S1` 优先退休 `R-01`/`R-02`。
- **放行与交接**：置 `status: 实现中`、`next-step: M-01-S1`，保存批准快照 `approved-d0`，并将 `M-01-S1` 的完成条件、门禁与 `c=1` 预期写入 `new-engine-f02b-slot-closure-acceptance.md`。
