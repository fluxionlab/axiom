# 设计评审账本

跨轮追加，不覆盖。类别：blocking（阻塞）、note（注意事项）、out-of-scope（范围外）。状态：open、closed、rebutted、note。

| id | 轮次 | 类别 | 攻击对象 | 后果或内容 | 状态 | 处置说明 |
|---|---|---|---|---|---|---|
| N-01 | d0 | note | D-03 (M-01-S2) | src/plan/concurrency_plan.mbt Layer-1 Check (d) 中，对 OutcomeSpec::Projected 有效策略调用 check_policy_shared 须放在 for ec in ec_reads 校验循环（:2671-2694）之前，避免 Projected 策略内的 EntityCol 漏过锚点校验。 | note | |
| N-02 | d0 | note | D-04 (M-02-S2) | src/engine/m02_s2_oracle_slice_test.mbt:1487 使用 CauseColOrder(col="id")（Text 列）；fold.mbt:621-635 处理 NULL -> None (NULLS LAST) 时切勿直接用裸 sql_value_as_int64(ov) 导致非空 Text 排序键退化为 None 并误触发 unordered_dup_born_pairs / priority is Some(_) 跳过，应按 ov.is_null() 区分或直接对齐 RefOracleDb 的 SqlValue 比较。 | note | |
| N-03 | d0 | note | D-05 (M-01-S2) | src/engine/set_pushdown.mbt:7023 的 DerivedDef::Lookup 分支一并消费合并后的 scope_anchor_pks（含预求值 MatchBorn/MatchKeyOrBorn 根锚 PK），可同步避免无物理 FK 根锚新生触发反向 Lookup 时回退全表锁。 | note | |
| N-04 | d0 | note | D-08 (M-03-S2) | docs/escaped-defects/README.md 要求每篇条目仅填单一 mechanism（<下表之一>），建议将第 11 项拆为两篇独立条目（fire_due_timer 退避：concurrency-race / engine；Lookup 不动点与 unanchorable_ents：plan-inference / plan），总计 12 篇（M-03-S1 5 篇 + M-03-S2 7 篇）。 | note | |


---

## d0 首次立项评审结论

- **结论**：**`通过`**（`blocking`: `0`、`note`: `4`、`out-of-scope`: `0`）
- **四项评审条件核验**：
  1. **无未反驳阻塞问题**：逐条核对 `D-01..D-08` 与对应源码（`src/ontology/schema.mbt:1040-1110`、`src/plan/concurrency_plan.mbt:75-250, 1630-1760, 2500-2750, 3160-3623`、`src/plan/compile.mbt:3200-3350`、`src/plan/query_plan.mbt:1700-1890`、`src/sql_compiler/query_sql.mbt:320-380, 1950-2270`、`src/sql_compiler/expr_sql.mbt:373-381`、`src/engine/causal_external_process.mbt:735-1150`、`src/engine/dispatch.mbt:4580-4720, 6180-6420`、`src/engine/set_pushdown.mbt:510-575, 6860-7100, 7250-7335`、`src/engine/query.mbt:1170-1240`、`src/engine/fold.mbt:295-375, 585-655, 1500-1600`、`src/engine/outbox_timer.mbt:2640-2685`、`src/engine/m02_s2_oracle_ref_test.mbt:1765-1985, 2325-2495, 4175-4240, 5120-5165, 6055-6115`），确认方案 1A 全局锁序（`_Gate_Erasure_ < _Gate_Group_ < "_CausalRoot_" < "_ExternalReceipt_" < _Gate_Scc_ < 业务行`）严格无环、方案 2A 与全仓 4 处 `PolicyExpr` 写者及槽位分配一致、`Projected` 策略读集 / Mode D `MatchBorn` 局部作用域 / 重试退避与 `Lookup` 不动点 / 裁判收紧与台账分批校准均无架构或返工阻塞。4 项局部实现与命名细节记为非阻塞 `note`（`N-01..N-04`）。
  2. **契约与编号要求完备**：3 条核心目标各有独立验收契约，字段齐全，残余容忍与 Task「价值判断」完全一致（B-1/PG 并发/ci.sh/C-1/C-2 均为 `0`，B-2 覆盖 `1..100`、`1..500` 与样本外 `501..550` 双目标 `0` 失败）；`REQ-01..REQ-10` 全部写明性质、确立方式与归属里程碑/步。
  3. **真实切片与单位成本实测**：3 份契约均已在真实代码切片上运行并记录输出（`evidence/d0/e1..e4`），独立复跑 `python3 scripts/every-bound-is-needed.py` 与 `git rev-parse HEAD` / `git status --short` 证实基线 `340202c5`、`21/21` 冻结 v2 零 diff 与 `56/56` `SqlPlanOp` 双射均真实成立；`C = 6` 估算引用上轮与 `d0` 实测单位成本，硬预算（外部付费 `0`、模型放置）与估算分离。
  4. **风险与竖切计划合规**：立项期义务风险 `R-01`、`R-02` 已由实测普查退休（独立复核 `settle_external_receipt` 全仓 6 处 `interaction_name=Some(...)` 精确对应 `on_pay_ok`、`verify_profile_note`、`pay_order`，且 3 处交互均无 `NoGate` 回归断言）；`R-03..R-07` 各有明确消除里程碑与降级/回退分支；`M-01`（`M-01-S1` 方案 1A 端到端竖切 + `M-01-S2` 并发与静态分析闭合）为真实竖切并优先消除最高风险 `R-03`、`R-04`；`M-03` 按 5 篇微验收切片 + 6–7 篇全量终验划分符合「步的大小」。
- **放行动作**：状态置 `实现中`，`next-step` 置 `M-01-S1：方案 1A 端到端竖切（REQ-01 + REQ-02）`，留存快照 `approved-d0`，在验收记录写入 `M-01-S1` 的预期与预计投入。
